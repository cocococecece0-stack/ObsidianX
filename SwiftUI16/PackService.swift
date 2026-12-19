import Foundation
import CryptoKit

enum BuildWeight:String,CaseIterable {
    case light = "Light · 4 GB", medium = "Medium", heavy = "Heavy · shaders"
    var limit:Int { self == .light ? 6 : self == .medium ? 24 : 80 }
    func accepts(_ count:Int,_ bytes:Int) -> Bool {
        count <= limit && bytes <= (self == .light ? 32 : self == .medium ? 160 : 512) << 20
    }
}
struct PackError:LocalizedError {
    let key:String
    init(_ key:String) { self.key = key }
    var errorDescription:String? { oxText(key) }
}
enum PackHTTP {
    static func hash(_ data:Data) -> String { SHA512.hash(data:data).map{String(format:"%02x",$0)}.joined() }
    static func get(_ path:String, size:Int? = nil, sha:String? = nil, max:Int = 64<<20) async throws -> Data {
        guard !UserDefaults.standard.bool(forKey:"ox.cacheOnly"),
              let url = URL(string:path), url.scheme == "https",url.host != nil,url.user == nil,url.password == nil else { throw URLError(.badURL) }
        var request = URLRequest(url:url,timeoutInterval:30)
        request.allowsCellularAccess = !UserDefaults.standard.bool(forKey:"ox.wifi")
        request.setValue("cocococecece0-stack/ObsidianX/Play",forHTTPHeaderField:"User-Agent")
        let (file,response) = try await URLSession.shared.download(for:request)
        defer { try? FileManager.default.removeItem(at:file) }
        guard let http = response as? HTTPURLResponse,http.url?.scheme == "https" else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 { throw URLError(.fileDoesNotExist) }
        guard http.statusCode == 200,let bytes = try file.resourceValues(forKeys:[.fileSizeKey]).fileSize,bytes <= max,
              size == nil || size == bytes else { throw URLError(.badServerResponse) }
        let data = try Data(contentsOf:file,options:.alwaysMapped)
        if let sha,hash(data) != sha.lowercased() { throw PackError("Checksum mismatch") }
        return data
    }
    static func json<T:Decodable>(_ path:String) async throws -> T {
        try JSONDecoder().decode(T.self,from:await get(path,max:12<<20))
    }
    static func save(_ data:Data,_ file:URL) throws {
        _ = try InstanceFiles.checked(file)
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try data.write(to:file,options:.withoutOverwriting)
    }
}
struct ProjectHit:Decodable,Identifiable {
    let project_id,title:String
    var id:String { project_id }
}
struct PackVersion:Decodable,Identifiable {
    struct Asset:Decodable {
        let filename,url:String
        let primary:Bool
        let size:Int
        let hashes:[String:String]
        func bytes() async throws -> Data {
            guard size > 0,size <= 64<<20,let sha = hashes["sha512"],sha.count == 128 else { throw StorageFailure.invalid }
            return try await PackHTTP.get(url,size:size,sha:sha)
        }
    }
    struct Dependency:Decodable { let project_id,version_id:String?;let dependency_type:String }
    let id,project_id,version_number:String
    let loaders,game_versions:[String]
    let files:[Asset]
    let dependencies:[Dependency]
    var file:Asset? { files.first(where:{$0.primary}) ?? files.first }
    func supports(_ target:GameInstance,_ folder:String) -> Bool {
        game_versions.contains(target.release) && (folder == "mods" ? loaders.contains(target.loader.lowercased()) :
            folder == "shaderpacks" ? !Set(loaders).isDisjoint(with:["iris","optifine"]) : loaders.contains("minecraft"))
    }
}
protocol ModCatalogProvider {
    func search(_ text:String,kind:String) async throws -> [ProjectHit]
    func version(_ project:String,pin:String?,folder:String) async throws -> PackVersion?
    func identify(_ file:URL) async throws -> String?
}
struct ModrinthProvider:ModCatalogProvider {
    let target:GameInstance
    let base = "https://api.modrinth.com/v2/"
    func search(_ text:String,kind:String = "mod") async throws -> [ProjectHit] {
        struct Page:Decodable { let hits:[ProjectHit] }
        let tags = ["для оптимизации":"optimization","оптимизация":"optimization","пвп":"equipment","pvp":"equipment","пве":"adventure","фэнтези":"magic"]
        let tag = tags[text.lowercased()]
        var facets = [["project_type:"+kind],["versions:"+target.release]]
        if kind == "mod" { facets.append(["categories:"+target.loader.lowercased()]);if let tag { facets.append(tag == "equipment" ? ["categories:equipment","categories:utility","categories:game-mechanics"] : ["categories:"+tag]) } }
        var url = URLComponents(string:base+"search")!
        url.queryItems = [.init(name:"query",value:tag == "equipment" ? "pvp" : tag == nil ? text : ""),.init(name:"facets",value:String(decoding:try JSONEncoder().encode(facets),as:UTF8.self)),.init(name:"limit",value:"12")]
        let page:Page = try await PackHTTP.json(url.string!)
        return page.hits
    }
    func version(_ project:String,pin:String? = nil,folder:String = "mods") async throws -> PackVersion? {
        guard [project,pin ?? "x"].allSatisfy({ $0.range(of:"^[a-zA-Z0-9_-]+$",options:.regularExpression) != nil }) else { throw StorageFailure.invalid }
        do {
            if let pin {
                let v:PackVersion = try await PackHTTP.json(base+"version/"+pin)
                return v.supports(target,folder) && (project == "_" || project == v.project_id) ? v : nil
            }
            var c = URLComponents(string:base+"project/"+project+"/version")!
            c.queryItems = [.init(name:"game_versions",value:String(decoding:try JSONEncoder().encode([target.release]),as:UTF8.self))]
            let versions:[PackVersion] = try await PackHTTP.json(c.string!)
            return versions.first { $0.supports(target,folder) && $0.file != nil }
        } catch URLError.fileDoesNotExist { return nil }
    }
    func identify(_ file:URL) async throws -> String? {
        guard let size = try InstanceFiles.checked(file).resourceValues(forKeys:[.fileSizeKey]).fileSize,size <= 67108864 else { return nil }
        let data = try Data(contentsOf:file,options:.mappedIfSafe)
        do {
            let match:PackVersion = try await PackHTTP.json(base+"version_file/"+PackHTTP.hash(data)+"?algorithm=sha512")
            return match.project_id
        } catch URLError.fileDoesNotExist { return nil }
    }
}
struct PackPlan {
    var entries = [String:PackVersion]()
    var missing = [String]()
    var bytes:Int { entries.values.reduce(0){$0+($1.file?.size ?? 0)} }
    mutating func resolve(_ seeds:[String],provider:ModCatalogProvider,weight:BuildWeight?,disabled:Bool = false,folder:String = "mods") async throws {
        var queue = seeds.map{($0,nil as String?,disabled)}
        while !queue.isEmpty {
            let (id,pin,off) = queue.removeFirst()
            guard entries.count < 512,let v = try await provider.version(id,pin:pin,folder:folder),let f = v.file,
                  PackArchive.safe(f.filename),!f.filename.contains("/"),f.filename.hasSuffix(folder == "mods" ? ".jar" : ".zip"),
                  (1...67108864).contains(f.size) else { throw PackError("Incompatible project or dependency") }
            if let old = entries.first(where:{$0.value.project_id == v.project_id}) {
                guard pin == nil || old.value.id == pin else { throw PackError("Dependency conflict") }
                if !off && old.key.hasSuffix(".disabled") { throw PackError("Dependency conflict") }
                continue
            }
            let path = folder+"/"+f.filename+(off ? ".disabled" : "")
            guard entries[path] == nil,bytes+f.size <= 1<<30,weight?.accepts(entries.count+1,bytes+f.size) != false else { throw PackError("Build limit exceeded") }
            entries[path] = v
            for d in v.dependencies where d.dependency_type == "required" {
                guard d.project_id != nil || d.version_id != nil else { throw PackError("Missing dependency") }
                queue.append((d.project_id ?? "_",d.version_id,false))
            }
        }
    }
    static func migrate(_ files:[URL],provider:ModCatalogProvider) async throws -> Self {
        var plan = Self()
        for file in files.sorted(by:{$0.pathExtension > $1.pathExtension}) {
            do {
                guard let id = try await provider.identify(file) else { throw PackError("Unknown project") }
                var candidate = plan
                try await candidate.resolve([id],provider:provider,weight:nil,disabled:file.pathExtension == "disabled")
                plan = candidate
            } catch is PackError { plan.missing.append(file.lastPathComponent) }
        }
        return plan
    }
    mutating func extras(_ provider:ModCatalogProvider,weight:BuildWeight) async throws {
        var kinds = ["resourcepack"]
        if weight == .heavy && entries.values.contains(where:{["YL57xq9U","GchcoXML"].contains($0.project_id)}) { kinds.append("shader") }
        for kind in kinds {
            let hits = try await provider.search("",kind:kind)
            let count = entries.count
            for hit in hits.prefix(5) {
                var copy = self
                do { try await copy.resolve([hit.id],provider:provider,weight:weight,folder:kind == "shader" ? "shaderpacks" : "resourcepacks") }
                catch is PackError { continue }
                self = copy; break
            }
            if count == entries.count { missing.append(oxText(kind == "shader" ? "Shader" : "Resource pack")) }
        }
    }
    func record(_ root:URL,game:GameInstance) {
        for (path,version) in entries where path.hasPrefix("mods/") {
            guard let file = version.file,let hash = file.hashes["sha512"] else { continue }
            UserDefaults.standard.set([game.release,game.loader,version.version_number,hash],forKey:"ox.checked."+root.appendingPathComponent(path).path)
        }
    }
    func stage(_ root:URL) async throws {
        await MainActor.run { NotificationCenter.default.post(name:.init("OXModStage"),object:1) }
        let start = ProcessInfo.processInfo.systemUptime
        var downloaded = 0
        for (i,entry) in entries.enumerated() {
            let (path,v) = entry
            guard let file = v.file else { throw StorageFailure.invalid }
            try await PackHTTP.save(file.bytes(),root.appendingPathComponent(path))
            downloaded += file.size
            let rate = Double(downloaded)/1048576/max(0.01,ProcessInfo.processInfo.systemUptime-start)
            await MainActor.run { NotificationCenter.default.post(name:.init("OXModStage"),object:1,userInfo:["done":i+1,"total":entries.count,"rate":rate]) }

        }
        await MainActor.run { NotificationCenter.default.post(name:.init("OXModStage"),object:2) }
        if let pack = entries.keys.first(where:{$0.hasPrefix("resourcepacks/")}) {
            let names = try JSONEncoder().encode(["vanilla","file/"+String(pack.dropFirst(14))])
            try PackHTTP.save(Data(("resourcePacks:"+String(decoding:names,as:UTF8.self)+"\n").utf8),root.appendingPathComponent("options.txt"))
        }
        if let pack = entries.keys.first(where:{$0.hasPrefix("shaderpacks/")}) {
            let key = entries.values.contains(where:{$0.project_id == "YL57xq9U"}) ? "iris" : "oculus"
            try PackHTTP.save(Data(("enableShaders=true\nshaderPack="+String(pack.dropFirst(12))+"\n").utf8),root.appendingPathComponent("config/"+key+".properties"))
        }
    }
}
