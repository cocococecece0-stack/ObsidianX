import Foundation


struct CombinedCatalog: ModCatalogProvider {
    let target:GameInstance
    private var primary:ModrinthProvider { ModrinthProvider(target:target) }
    private var curse:CurseSource? {
        guard let key = ProcessInfo.processInfo.environment["CURSEFORGE_API_KEY"]?.trimmingCharacters(in:.whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return CurseSource(target:target,key:key)
    }

    func identify(_ file:URL) async throws -> String? { try await primary.identify(file) }

    func version(_ project:String,pin:String? = nil,folder:String = "mods") async throws -> PackVersion? {
        if project.hasPrefix("cf:") {
            guard let curse,let id = Int(project.dropFirst(3)),id > 0 else { return nil }
            return try await curse.release(id,folder:folder,pin:pin)
        }
        return try await primary.version(project,pin:pin,folder:folder)
    }

    func search(_ text:String,kind:String) async throws -> [ProjectHit] {
        var sources:[any CatalogSearchSource] = [primary]
        if kind != "modpack",let curse { sources.append(curse) }
        if kind == "mod" {
            sources += [PublicIndex.hangar,PublicIndex.github]
        }
        let batches = await withTaskGroup(of:(Int,[ProjectHit]?).self) { group in
            for (index,source) in sources.enumerated() {
                group.addTask { (index,try? await source.search(text,kind:kind)) }
            }
            var output = [Int:[ProjectHit]]()
            for await (i,rows) in group { output[i] = rows }
            return output
        }
        try Task.checkCancellation()
        guard !batches.isEmpty else { throw PackError("Sources unavailable") }
        let folder = ["shader":"shaderpacks","resourcepack":"resourcepacks","modpack":"modpacks"][kind] ?? "mods"
        return Self.merge(batches.keys.sorted().flatMap{batches[$0] ?? []},target:target,folder:folder)
    }

    static func merge(_ hits:[ProjectHit],target:GameInstance,folder:String) -> [ProjectHit] {
        func normalize(_ text:String) -> String {
            let base = text.lowercased().replacingOccurrences(of:#"(?:[\s._\-\[(]+(?:neo)?forge|[\s._\-\[(]+(?:fabric|quilt))[\])]*$"#,with:"",options:.regularExpression)
            return base.filter { $0.isLetter || $0.isNumber }
        }
        let iso = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        func rank(_ h:ProjectHit) -> (Int,Int,TimeInterval,Int) {
            let stamp = h.compatible?.date_published ?? ""
            let date = fractional.date(from:stamp) ?? iso.date(from:stamp)
            let hashes = h.compatible?.file?.hashes ?? [:]
            return (h.compatible != nil ? 1 : 0, hashes["sha512"] != nil || hashes["sha1"] != nil ? 1 : 0,
                    date?.timeIntervalSince1970 ?? 0,h.downloads ?? 0)
        }
        var groups:[(keys:Set<String>,best:ProjectHit)] = []
        for hit in hits {
            guard hit.external != nil || hit.compatible?.supports(target,folder) == true else { continue }
            var keys:Set<String> = ["id:"+hit.id]
            for s in [hit.title,hit.slug ?? ""] {
                let name = normalize(s)
                if !name.isEmpty { keys.insert("name:"+name) }
            }
            if let file = hit.compatible?.file {
                for (algo,n) in [("sha512",128),("sha1",40)] {
                    if let hash = file.hashes[algo],hash.count == n { keys.insert(algo+":"+hash.lowercased()) }
                }
                keys.insert("artifact:"+file.filename.lowercased()+":"+String(file.size))
                if let author = hit.author,!author.isEmpty {
                    let base = file.filename.replacingOccurrences(of:#"[-_]\d.*"#,with:"",options:.regularExpression)
                    keys.insert("by:"+normalize(author)+":"+normalize(base))
                }
            }
            var best = hit
            var slot = groups.count
            for i in groups.indices.reversed() where !groups[i].keys.isDisjoint(with:keys) {
                let old = groups.remove(at:i)
                keys.formUnion(old.keys)
                if rank(old.best) >= rank(best) { best = old.best }
                slot = i
            }
            groups.insert((keys,best),at:slot)
        }
        return groups.map(\.best)
    }
}

// Public indexes do not attest to client loader compatibility. Keep their links out of install plans.
private enum PublicIndex:CatalogSearchSource {
    case hangar, github
    struct HangarPage:Decodable {
        struct Project:Decodable {
            struct Namespace:Decodable { let owner,slug:String }
            struct Stats:Decodable { let downloads:Int? }
            let namespace:Namespace
            let name:String
            let stats:Stats?
        }
        let result:[Project]
    }
    struct Repositories:Decodable {
        struct Repo:Decodable { let full_name,name:String }
        let items:[Repo]
    }
    func search(_ text:String,kind:String) async throws -> [ProjectHit] {
        var url = URLComponents(string:self == .hangar ? "https://hangar.papermc.io/api/v1/projects" : "https://api.github.com/search/repositories")!
        let query = text.trimmingCharacters(in:.whitespacesAndNewlines)
        url.queryItems = [.init(name:"q",value:self == .hangar ? query : "topic:minecraft-mod "+query),
                          .init(name:self == .hangar ? "limit":"per_page",value:"6")]
        if self == .hangar {
            let page:HangarPage = try await PackHTTP.json(url.string!)
            return page.result.map { item in
                let ns = item.namespace
                return ProjectHit(project_id:"hg:"+ns.owner+"/"+ns.slug,title:item.name,slug:ns.slug,author:ns.owner,downloads:item.stats?.downloads)
            }
        }
        let page:Repositories = try await PackHTTP.json(url.string!)
        return page.items.map { ProjectHit(project_id:"gh:"+$0.full_name,title:$0.name,slug:$0.name,author:$0.full_name.components(separatedBy:"/").first) }
    }
}

private final class NoKeyRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct CurseSource:CatalogSearchSource {
    let target:GameInstance
    let key:String
    private var loader:Int? { ["forge":1,"fabric":4,"quilt":5,"neoforge":6][target.loader.lowercased()] }
    struct Page<T:Decodable>:Decodable { let data:[T] }
    struct Project:Decodable {
        struct Author:Decodable { let name:String }
        let id:Int
        let name,slug:String
        let authors:[Author]
        let downloadCount:Double
    }
    struct File:Decodable {
        struct Hash:Decodable { let algo:Int;let value:String }
        struct Dependency:Decodable { let modId,relationType:Int }
        let id,modId,fileLength:Int
        let fileName,fileDate,displayName:String
        let downloadUrl:String?
        let gameVersions:[String]
        let hashes:[Hash]
        let dependencies:[Dependency]
    }
    private func get<T:Decodable>(_ path:String,_ filters:[String:String]) async throws -> [T] {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey:"ox.cacheOnly") else { throw URLError(.notConnectedToInternet) }
        var url = URLComponents(string:"https://api.curseforge.com/v1/mods/"+path)!
        url.queryItems = filters.map { URLQueryItem(name:$0.key,value:$0.value) }
        var request = URLRequest(url:url.url!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:9)
        request.allowsCellularAccess = !defaults.bool(forKey:"ox.wifi")
        request.setValue(key,forHTTPHeaderField:"x-api-key")
        let (data,response) = try await URLSession.shared.data(for:request,delegate:NoKeyRedirect())
        guard (response as? HTTPURLResponse)?.statusCode == 200,data.count <= 12<<20 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Page<T>.self,from:data).data
    }
    func search(_ text:String,kind:String) async throws -> [ProjectHit] {
        guard let category = ["mod":"6","shader":"6552","resourcepack":"12"][kind] else { return [] }
        var filters = ["gameId":"432","gameVersion":target.release,"classId":category,"searchFilter":text,"pageSize":"9"]
        if kind == "mod" {
            guard let loader else { return [] }
            filters["modLoaderType"] = String(loader)
        }
        let projects:[Project] = try await get("search",filters)
        let folder = kind == "mod" ? "mods" : (kind == "shader" ? "shaderpacks" : "resourcepacks")
        return await withTaskGroup(of:ProjectHit?.self) { group in
            for project in projects {
                group.addTask {
                    guard let version = try? await release(project.id,folder:folder,pin:nil) else { return nil }
                    return ProjectHit(project_id:version.project_id,title:project.name,compatible:version,
                                      slug:project.slug,author:project.authors.first?.name,downloads:Int(exactly:project.downloadCount))
                }
            }
            var rows = [ProjectHit]()
            for await row in group { if let row { rows.append(row) } }
            return rows.sorted { ($0.downloads ?? 0) > ($1.downloads ?? 0) }
        }
    }
    func release(_ id:Int,folder:String,pin:String?) async throws -> PackVersion? {
        var filters = ["gameVersion":target.release,"pageSize":"30"]
        if folder == "mods" {
            guard let loader else { return nil }
            filters["modLoaderType"] = String(loader)
        }
        let files:[File] = try await get("\(id)/files",filters)
        for f in files.sorted(by:{$0.fileDate > $1.fileDate}) where f.modId == id && (pin == nil || pin == String(f.id)) {
            guard let url = f.downloadUrl,let sha = f.hashes.first(where:{$0.algo == 1})?.value else { continue }
            let tags = f.gameVersions.map{$0.lowercased()}
            let loaders = folder == "resourcepacks" ? ["minecraft"] : tags
            let asset = PackVersion.Asset(filename:f.fileName,url:url,primary:true,size:f.fileLength,hashes:["sha1":sha])
            let deps = f.dependencies.filter{$0.relationType == 3}.map {
                PackVersion.Dependency(project_id:"cf:"+String($0.modId),version_id:nil,dependency_type:"required")
            }
            let result = PackVersion(id:String(f.id),project_id:"cf:"+String(id),version_number:f.displayName,
                                     loaders:loaders,game_versions:f.gameVersions,files:[asset],dependencies:deps,date_published:f.fileDate)
            if result.supports(target,folder) { return result }
        }
        return nil
    }
}
