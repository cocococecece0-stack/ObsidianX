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
private final class DownloadMeter:NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private var observation:NSKeyValueObservation?
    let report:@Sendable (Double)->Void
    init(_ report:@escaping @Sendable (Double)->Void) { self.report = report }
    func urlSession(_ session:URLSession,didCreateTask task:URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted,options:.new) { [report] value,_ in
            guard value.totalUnitCount > 0 else { return }
            report(min(0.99,max(0,value.fractionCompleted)))
        }
    }
}
enum PackHTTP {
    @TaskLocal static var report:(@Sendable (Double)->Void)?
    static func hash(_ data:Data) -> String { SHA512.hash(data:data).map{String(format:"%02x",$0)}.joined() }
    static func get(_ path:String, size:Int? = nil, sha:String? = nil, max:Int = 64<<20) async throws -> Data {
        guard !UserDefaults.standard.bool(forKey:"ox.cacheOnly"),
              let url = URL(string:path), url.scheme == "https",url.host != nil,url.user == nil,url.password == nil else { throw URLError(.badURL) }
        var request = URLRequest(url:url,timeoutInterval:30)
        request.allowsCellularAccess = !UserDefaults.standard.bool(forKey:"ox.wifi")
        request.setValue("cocococecece0-stack/ObsidianX/Play",forHTTPHeaderField:"User-Agent")
        let (file,response) = try await URLSession.shared.download(for:request,delegate:size == nil ? nil : report.map(DownloadMeter.init))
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
    var versions:[String]?
    var client_side,server_side:String?
    var both:Bool { [client_side,server_side].allSatisfy { ["required","optional"].contains($0 ?? "") } }
    var compatible:PackVersion?
    var slug,author:String?
    var downloads:Int?
    var id:String { project_id }
    var source:String {
        if id.hasPrefix("ftb:") { return "FTB" }
        if id.hasPrefix("atl:") { return "ATLauncher" }
        if id.hasPrefix("sp:") { return "Spigot" }
        if id.hasPrefix("cf:") { return "CurseForge" }
        if id.hasPrefix("hg:") { return "Hangar" }
        if id.hasPrefix("gh:") { return "GitHub" }
        return "Modrinth"
    }
    var external:URL? {
        if id.hasPrefix("ftb:") { return URL(string:"https://www.feed-the-beast.com/modpacks/"+id.dropFirst(4)) }
        if id.hasPrefix("atl:") { return URL(string:"https://atlauncher.com/pack/"+id.dropFirst(4)) }
        if id.hasPrefix("sp:") { return URL(string:"https://www.spigotmc.org/resources/"+id.dropFirst(3)+"/") }
        guard id.hasPrefix("hg:") || id.hasPrefix("gh:") else { return nil }
        let base = id.hasPrefix("hg:") ? "https://hangar.papermc.io/" : "https://github.com/"
        return URL(string:base+id.dropFirst(3))
    }
}
struct PackVersion:Decodable,Identifiable {
    struct Asset:Decodable {
        let filename,url:String
        let primary:Bool
        let size:Int
        let hashes:[String:String]
        var curseDigest:String? {
            guard let link = URL(string:url),link.scheme == "https",
                  link.host?.lowercased().hasSuffix(".forgecdn.net") == true,
                  let digest = hashes["sha1"],digest.count == 40,digest.allSatisfy({$0.isHexDigit}) else { return nil }
            return digest.lowercased()
        }
        func bytes() async throws -> Data {
            if hashes["sha512"] == nil,let expected = curseDigest,(1...67108864).contains(size) {
                let data = try await PackHTTP.get(url,size:size)
                let digest = Insecure.SHA1.hash(data:data).map{String(format:"%02x",$0)}.joined()
                guard digest == expected else { throw PackError("Checksum mismatch") }
                return data
            }
            guard size > 0,size <= 64<<20,let sha = hashes["sha512"],sha.count == 128 else { throw StorageFailure.invalid }
            return try await PackHTTP.get(url,size:size,sha:sha)
        }
    }
    struct Dependency:Decodable { let project_id,version_id:String?;let dependency_type:String }
    let id,project_id,version_number:String
    let loaders,game_versions:[String]
    let files:[Asset]
    let dependencies:[Dependency]
    var changelog:String?
    var date_published:String?
    var file:Asset? { files.first(where:{$0.primary}) ?? files.first }
    static func nameMatches(_ filename:String,game:String) -> Bool {
        // Reject explicit Minecraft version markers, not unrelated release numbers such as 0.5.8.
        let name = filename.lowercased()
        let pattern = #"(?<![a-z0-9.])(?:minecraft[-_]?|mc[-_]?)?(1\.(?:[12][0-9])(?:\.\d+)?)(?!\d|\.[0-9])"#
        guard let regex = try? NSRegularExpression(pattern:pattern) else { return false }
        let source = name as NSString
        let tags = regex.matches(in:name,range:NSRange(location:0,length:source.length)).map { source.substring(with:$0.range(at:1)) }
        return tags.isEmpty || tags.contains(game)
    }
    func supports(_ target:GameInstance,_ folder:String) -> Bool {
        guard game_versions.contains(target.release),let file,PackArchive.safe(file.filename),
              !file.filename.contains("/"),file.size > 0,
              file.hashes["sha512"]?.count == 128 || (project_id.hasPrefix("cf:") && file.curseDigest != nil) else { return false }
        let loader = target.loader.lowercased()
        if folder == "modpacks" { return loaders.contains(loader) && file.filename.hasSuffix(".mrpack") && file.size <= 512<<20 }
        guard file.size <= 64<<20 else { return false }
        if folder == "mods" {
            return loaders.contains(loader) && file.filename.hasSuffix(".jar") && Self.nameMatches(file.filename,game:target.release)
        }
        guard file.filename.hasSuffix(".zip") else { return false }
        if folder == "shaderpacks" { return !Set(loaders).isDisjoint(with:["iris","optifine"]) }
        return folder == "resourcepacks" && loaders.contains("minecraft")
    }
}
protocol CatalogSearchSource {
    func search(_ text:String,kind:String) async throws -> [ProjectHit]
}
protocol ModCatalogProvider:CatalogSearchSource {
    func version(_ project:String,pin:String?,folder:String) async throws -> PackVersion?
    func identify(_ file:URL) async throws -> String?
}
struct ModrinthProvider:ModCatalogProvider {
    let target:GameInstance
    let base = "https://api.modrinth.com/v2/"
    func search(_ text:String,kind:String = "mod") async throws -> [ProjectHit] {
        struct Page:Decodable { let hits:[ProjectHit] }
        let filter = Self.filter(text,kind:kind)
        var facets = [["project_type:"+kind],["versions:"+target.release]]
        if kind == "mod" || kind == "modpack" { facets.append(["categories:"+target.loader.lowercased()]) }
        if !filter.tags.isEmpty { facets.append(filter.tags.map{"categories:"+$0}) }
        var url = URLComponents(string:base+"search")!
        url.queryItems = [.init(name:"query",value:filter.term),.init(name:"facets",value:String(decoding:try JSONEncoder().encode(facets),as:UTF8.self)),.init(name:"limit",value:"12")]
        let page:Page = try await PackHTTP.json(url.string!)
        let folder = ["shader":"shaderpacks","resourcepack":"resourcepacks","modpack":"modpacks"][kind] ?? "mods"
        let hits = page.hits.filter { $0.versions?.contains(target.release) != false }
        // Project-level facets can match a different release or loader. Verify before display.
        var matched = [ProjectHit]()
        for offset in stride(from:0,to:hits.count,by:3) {
            try Task.checkCancellation()
            let group = try await withThrowingTaskGroup(of:ProjectHit?.self) { group in
                for hit in hits.dropFirst(offset).prefix(3) {
                    group.addTask {
                        guard let v = try? await self.version(hit.id,folder:folder),v.project_id == hit.id else { return nil }
                        var result = hit;result.compatible = v;return result
                    }
                }
                var rows = [ProjectHit]()
                for try await result in group { if let result { rows.append(result) } }
                return rows
            }
            matched += group
        }
        return matched.sorted { a,b in (hits.firstIndex{$0.id == a.id} ?? 0) < (hits.firstIndex{$0.id == b.id} ?? 0) }
    }
    static func filter(_ text:String,kind:String) -> (term:String,tags:[String]) {
        let words = text.lowercased().split(whereSeparator:{$0.isWhitespace})
        let query = words.filter{!["сборка","сборки","для","modpack"].contains(String($0))}.joined(separator:" ")
        switch query {
        case "оптимизация","оптимизации":
            if kind == "shader" { return ("",["low","potato"]) }
            return ("",kind == "resourcepack" ? ["simplistic","8x-"] : ["optimization"])
        case "пвп","pvp":
            if kind == "shader" { return ("",["low"]) }
            return (kind == "mod" ? "pvp" : "",kind == "mod" ? ["equipment","utility","game-mechanics"] : ["combat"])
        case "пве","pve":
            if kind == "shader" { return ("",["realistic"]) }
            if kind == "resourcepack" { return ("",["environment","entities"]) }
            return ("",kind == "modpack" ? ["adventure","quests"] : ["adventure","mobs"])
        case "фэнтези","фентези": return ("",[kind == "shader" ? "fantasy" : kind == "resourcepack" ? "themed" : "magic"])
        default: return (query,[])
        }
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
            return versions.first { $0.supports(target,folder) }
        } catch URLError.fileDoesNotExist { return nil }
    }
    func identify(_ file:URL) async throws -> String? { try await installed(file)?.project_id }
    func installed(_ file:URL) async throws -> PackVersion? {
        guard let size = try InstanceFiles.checked(file).resourceValues(forKeys:[.fileSizeKey]).fileSize,size <= 67108864 else { return nil }
        let data = try Data(contentsOf:file,options:.mappedIfSafe)
        do {
            let match:PackVersion = try await PackHTTP.json(base+"version_file/"+PackHTTP.hash(data)+"?algorithm=sha512")
            return match
        } catch URLError.fileDoesNotExist { return nil }
    }
}
struct PackPlan {
    var entries = [String:PackVersion]()
    var missing = [String]()
    var bytes:Int { entries.values.reduce(0){$0+($1.file?.size ?? 0)} }
    mutating func resolve(_ seeds:[String],provider:ModCatalogProvider,weight:BuildWeight?,disabled:Bool = false,folder:String = "mods",pins:[String:String] = [:]) async throws {
        var queue = seeds.map{($0,pins[$0],disabled)}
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
            guard let file = version.file else { continue }
            let url = root.appendingPathComponent(path)
            guard let hash = file.hashes["sha512"] ?? (try? Data(contentsOf:url,options:.mappedIfSafe)).map(PackHTTP.hash) else { continue }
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

struct ModMetadata {
    var file:String
    var id:String?
    var loaders = Set<String>()
    var java = 0
    var russian = false
    static func inspect(_ file:URL) throws -> Self {
        let jar = try PackArchive(file)
        var result = Self(file:file.lastPathComponent)
        let paths = jar.paths
        result.russian = paths.contains { $0.lowercased().hasSuffix("/lang/ru_ru.json") }
        for (descriptor,loader) in [("fabric.mod.json","Fabric"),("quilt.mod.json","Quilt")] where paths.contains(descriptor) {
            let data = try jar.small(descriptor)
            guard let json = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw StorageFailure.invalid }
            let meta = json["quilt_loader"] as? [String:Any] ?? json
            result.id = meta["id"] as? String
            result.loaders.insert(loader)
            if let depends = meta["depends"] as? [String:Any],let rule = depends["java"] as? String,
               let range = rule.range(of:"^(?:>=\\s*|~|\\^)?[0-9]+",options:.regularExpression) {
                result.java = Int(rule[range].filter(\.isNumber)) ?? 0
            }
        }
        for (descriptor,loader) in [("META-INF/mods.toml","Forge"),("META-INF/neoforge.mods.toml","NeoForge")] where paths.contains(descriptor) {
            let text = String(decoding:try jar.small(descriptor),as:UTF8.self)
            result.loaders.insert(loader)
            if loader=="Forge" && text.contains("neoforge") { result.loaders.insert("NeoForge") }
            if let range = text.range(of:#"(?m)^\s*modId\s*=\s*["'][a-zA-Z0-9_-]+"#,options:.regularExpression) {
                result.id = String(text[range].split(whereSeparator:{$0 == "\"" || $0 == "'"}).last ?? "")
            }
        }
        if let path = paths.first(where:{$0.hasSuffix(".class") && !$0.hasPrefix("META-INF/") && $0 != "module-info.class"}),
           let data = try? jar.small(path),data.count>=8,data.prefix(4).elementsEqual([202,254,186,190]) {
            result.java = max(result.java,Int(data[6])*256+Int(data[7])-44)
        }
        return result
    }
    static func issues(_ rows:[Self],loader:String,java:Int) -> [String] {
        var seen = [String:String](), warnings = [String]()
        for row in rows {
            if let id = row.id,let previous = seen.updateValue(row.file,forKey:id) {
                warnings.append(oxText("Duplicate mod")+" · "+previous+" / "+row.file)
            }
            if !row.loaders.isEmpty && !row.loaders.contains(loader) && !(loader == "Quilt" && row.loaders.contains("Fabric")) {
                warnings.append(row.file+" · "+row.loaders.sorted().joined(separator:"/")+" ≠ "+loader)
            }
            if java>0 && row.java>java { warnings.append(row.file+" · Java \(row.java) > \(java)") }
        }
        return warnings
    }
    static func scan(_ root:URL,loader:String,java:Int) throws -> [String] {
        var rows = [Self](), problems = [String]()
        for url in try InstanceFiles.list(root,"mods",extensions:["jar"]) {
            do { rows.append(try autoreleasepool { try inspect(url) }) }
            catch { problems.append(oxText("Unverified")+" · "+url.lastPathComponent) }
        }
        return problems+issues(rows,loader:loader,java:java)
    }
}
struct ModUpdate:Identifiable {
    let old:URL,installed:PackVersion,new:PackVersion
    var id:String { old.lastPathComponent }
    static func newer(_ a:PackVersion,_ b:PackVersion) -> Bool {
        guard a.project_id == b.project_id,a.id != b.id,let next = b.file,let digest = next.hashes["sha512"],
              !a.files.contains(where:{$0.hashes["sha512"] == digest}),
              let start = a.date_published,let end = b.date_published else { return false }
        let iso = ISO8601DateFormatter()
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        guard let from = precise.date(from:start) ?? iso.date(from:start),let to = precise.date(from:end) ?? iso.date(from:end) else { return false }
        return to > from
    }
    static func find(_ root:URL,_ target:GameInstance) async throws -> ([Self],[String]) {
        let provider = ModrinthProvider(target:target)
        var rows = [Self](), unknown = [String]()
        for url in try InstanceFiles.list(root,"mods",extensions:["jar"]) {
            try Task.checkCancellation()
            guard let installed = try await provider.installed(url),let candidate = try await provider.version(installed.project_id) else {
                unknown.append(url.lastPathComponent);continue
            }
            if newer(installed,candidate) { rows.append(Self(old:url,installed:installed,new:candidate)) }
        }
        return (rows,unknown)
    }
    static func apply(_ selected:[Self],root:URL,target:GameInstance) async throws {
        let provider = ModrinthProvider(target:target)
        var plan = PackPlan(), pins = [String:String]()
        for row in selected {
            guard pins[row.new.project_id] == nil else { throw PackError("Duplicate mod") }
            pins[row.new.project_id] = row.new.id
        }
        guard !pins.isEmpty else { return }
        try await plan.resolve(Array(pins.keys),provider:provider,weight:nil,pins:pins)
        let fm = FileManager.default
        let stage = root.appendingPathComponent(".update-"+UUID().uuidString)
        defer { try? fm.removeItem(at:stage) }
        try await plan.stage(stage)
        let mods = try ShelfStorage.child(root,"mods")
        let staged = try ShelfStorage.child(stage,"mods")
        let previous = stage.appendingPathComponent("old")
        try fm.createDirectory(at:previous,withIntermediateDirectories:false)
        for row in selected {
            let bytes = try Data(contentsOf:InstanceFiles.checked(row.old),options:.mappedIfSafe)
            let hash = PackHTTP.hash(bytes)
            guard row.installed.files.contains(where:{$0.hashes["sha512"] == hash}) else { throw StorageFailure.changed }
        }
        for local in try InstanceFiles.list(root,"mods",extensions:["jar"]) where !selected.contains(where:{$0.old.path == local.path}) {
            let dest = try ShelfStorage.child(staged,local.lastPathComponent)
            if fm.fileExists(atPath:dest.path) {
                guard fm.contentsEqual(atPath:local.path,andPath:dest.path) else { throw StorageFailure.changed }
            } else { try fm.copyItem(at:local,to:dest) }
        }
        let scanned = try InstanceFiles.list(stage,"mods",extensions:["jar"]).map{try ModMetadata.inspect($0)}
        guard Set(scanned.compactMap(\.id)).count == scanned.compactMap(\.id).count else { throw PackError("Dependency conflict") }
        for off in try InstanceFiles.list(root,"mods",extensions:["disabled"]) {
            guard !fm.fileExists(atPath:staged.appendingPathComponent(off.deletingPathExtension().lastPathComponent).path) else { throw StorageFailure.changed }
        }
        // Keep all non-JAR files in place, only exchange the selected and missing JARs.
        try InstanceFiles.beforeMods(root)
        var moved = [(URL,URL)](), added = [URL]()
        do {
            for row in selected {
                let dest = previous.appendingPathComponent(row.id)
                try fm.moveItem(at:row.old,to:dest);moved.append((dest,row.old))
            }
            for key in plan.entries.keys {
                let src = try InstanceFiles.checked(stage.appendingPathComponent(key))
                let dest = try ShelfStorage.child(mods,src.lastPathComponent)
                if fm.fileExists(atPath:dest.path) {
                    guard fm.contentsEqual(atPath:src.path,andPath:dest.path) else { throw StorageFailure.changed }
                    continue
                }
                try fm.moveItem(at:src,to:dest);added.append(dest)
            }
        } catch {
            for url in added { try? fm.removeItem(at:url) }
            for (src,dst) in moved { try? fm.moveItem(at:src,to:dst) }
            throw error
        }
        plan.record(root,game:target)
    }
}
