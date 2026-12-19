import Foundation
import CryptoKit

struct PackTarget {
    var game,loader:String
    var pin:String?
    var instance:GameInstance {
        GameInstance(name:"",version:loader == "Vanilla" ? game : loader == "NeoForge" ? "neoforge-"+String(game.dropFirst(2))+".0" :
                     loader == "Forge" ? game+"-forge-pending" : loader.lowercased()+"-loader-pending-"+game)
    }
    init(_ game:String,_ loader:String,_ pin:String? = nil) {
        self.game = game; self.loader = loader; self.pin = pin
    }
    init(_ deps:[String:String]) throws {
        let loaders = ["fabric-loader":"Fabric","quilt-loader":"Quilt","forge":"Forge","neoforge":"NeoForge"]
        guard let game = deps["minecraft"],deps.count <= 2 else { throw StorageFailure.invalid }
        if let key = deps.keys.first(where:{$0 != "minecraft"}) {
            guard let loader = loaders[key] else { throw StorageFailure.invalid }
            self.init(game,loader,deps[key])
        } else { self.init(game,"Vanilla") }
    }
    static func valid(_ s:String) -> Bool { s.range(of:"^[0-9A-Za-z][0-9A-Za-z+_.-]{0,100}$",options:.regularExpression) != nil && !s.contains("..") }
    private func forge() async throws -> URL {
        var version = pin
        if loader == "Forge" {
            if version == nil {
                struct Promos:Decodable { let promos:[String:String] }
                let response:Promos = try await PackHTTP.json("https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json")
                version = response.promos[game+"-recommended"] ?? response.promos[game+"-latest"]
            }
        } else if version == nil {
            let bytes = try await PackHTTP.get("https://maven.neoforged.net/releases/net/neoforged/neoforge/maven-metadata.xml",max:2<<20)
            let parts = game.components(separatedBy:".")
            guard parts.count >= 2 else { throw StorageFailure.invalid }
            let prefix = parts[1]+"."+(parts.count > 2 ? parts[2] : "0")+"."
            version = String(decoding:bytes,as:UTF8.self).components(separatedBy:"<version>").dropFirst()
                .map{String($0.prefix(while:{$0 != "<"}))}.filter{$0.hasPrefix(prefix) && !$0.contains("-")}
                .max{$0.compare($1,options:.numeric) == .orderedAscending}
        }
        guard let version,Self.valid(version) else { throw PackError("Loader unavailable") }
        let path = loader == "Forge" ? "https://maven.minecraftforge.net/net/minecraftforge/forge/"+game+"-"+version+"/forge-"+game+"-"+version :
            "https://maven.neoforged.net/releases/net/neoforged/neoforge/"+version+"/neoforge-"+version
        let url = path+"-installer.jar"
        let sum = try await PackHTTP.get(url+".sha1",max:512)
        let data = try await PackHTTP.get(url)
        guard String(decoding:sum,as:UTF8.self).lowercased().hasPrefix(Insecure.SHA1.hash(data:data).map{String(format:"%02x",$0)}.joined()) else { throw PackError("Checksum mismatch") }
        let file = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString+"/installer.jar")
        try PackHTTP.save(data,file)
        return file
    }
    func prepare(_ base:URL) async throws -> (String,URL?) {
        struct Manifest:Decodable {
            struct Release:Decodable { let id,url,sha1:String }
            let versions:[Release]
        }
        struct Profile:Decodable { let id:String;let inheritsFrom:String? }
        func store(_ data:Data,_ id:String) throws {
            let file = try InstanceFiles.checked(base.appendingPathComponent("versions/"+id+"/"+id+".json"))
            if (try? Data(contentsOf:file)) == data { return }
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try data.write(to:file,options:.atomic)
        }
        guard Self.valid(game),Self.valid(pin ?? "auto") else { throw StorageFailure.invalid }
        let manifest:Manifest = try await PackHTTP.json("https://piston-meta.mojang.com/mc/game/version_manifest_v2.json")
        guard let entry = manifest.versions.first(where:{$0.id == game}) else { throw PackError("Loader unavailable") }
        let baseJSON = try await PackHTTP.get(entry.url)
        guard Insecure.SHA1.hash(data:baseJSON).map({String(format:"%02x",$0)}).joined() == entry.sha1 else { throw PackError("Checksum mismatch") }
        try store(baseJSON,game)
        if loader == "Vanilla" { return (game,nil) }
        var installer:URL?
        let data:Data
        if loader == "Forge" || loader == "NeoForge" {
            let jar = try await forge()
            data = try PackArchive(jar).read("version.json")
            installer = jar
        } else {
            struct Row:Decodable { struct Item:Decodable { let version:String;let stable:Bool? };let loader:Item }
            let baseURL = (loader == "Quilt" ? "https://meta.quiltmc.org/v3" : "https://meta.fabricmc.net/v2")+"/versions/loader/"+game
            let rows:[Row] = try await PackHTTP.json(baseURL)
            guard let chosen = rows.first(where:{pin != nil ? $0.loader.version == pin : $0.loader.stable != false && !$0.loader.version.contains("beta")}),Self.valid(chosen.loader.version) else { throw PackError("Loader unavailable") }
            data = try await PackHTTP.get(baseURL+"/"+chosen.loader.version+"/profile/json")
        }
        let profile = try JSONDecoder().decode(Profile.self,from:data)
        guard profile.inheritsFrom == game,Self.valid(profile.id),profile.id.lowercased().contains(loader.lowercased()) else { throw PackError("Loader unavailable") }
        if installer == nil { try store(data,profile.id) }
        return (profile.id,installer)
    }
}

extension PackArchive {
    func unpack(_ root:URL,fallback:PackTarget,includeLayout:Bool) async throws -> (PackTarget,Data?) {
        var target = fallback, layout:Data?
        let mr = paths.contains("modrinth.index.json")
        if mr {
            let index = try PackIndex.parse(read("modrinth.index.json"))
            target = try PackTarget(index.dependencies)
            let required = index.files.filter { $0.env?["client"] != "unsupported" }
            let start = ProcessInfo.processInfo.systemUptime
            var count = 0
            for (i,item) in required.enumerated() {
                var bytes:Data?
                for link in item.downloads.prefix(4) {
                    guard let host = URL(string:link)?.host,["cdn.modrinth.com","github.com","raw.githubusercontent.com","gitlab.com","cdn-raw.modrinth.com"].contains(host) else { continue }
                    if let data = try? await PackHTTP.get(link,size:item.fileSize,sha:item.hashes["sha512"]) { bytes = data;break }
                }
                guard let bytes else { throw PackError("Pack download failed") }
                try PackHTTP.save(bytes,root.appendingPathComponent(item.path))
                count += bytes.count
                let rate = Double(count)/1048576/max(0.01,ProcessInfo.processInfo.systemUptime-start)
                await MainActor.run { NotificationCenter.default.post(name:.init("OXModStage"),object:1,userInfo:["done":i+1,"total":required.count,"rate":rate,"files":true]) }
            }
        } else if paths.contains("obsidianx.json") {
            let meta = try JSONDecoder().decode([String:String].self,from:read("obsidianx.json"))
            guard let version = meta["version"],PackTarget.valid(version) else { throw StorageFailure.invalid }
            let build = GameInstance(name:"",version:version)
            let pin:String?
            switch build.loader {
            case "Fabric","Quilt":
                pin = String(version.dropFirst((build.loader.lowercased()+"-loader-").count).dropLast(build.release.count+1))
            case "Forge": pin = String(version.dropFirst((build.release+"-forge-").count))
            case "NeoForge": pin = String(version.dropFirst("neoforge-".count))
            default: pin = nil
            }
            target = PackTarget(build.release,build.loader,pin)
        } else if !paths.contains(where:Self.allowed) { throw StorageFailure.invalid }
        for prefix in (mr ? ["overrides/","client-overrides/"] : [""]) {
            for path in paths where path.hasPrefix(prefix) {
                let rel = String(path.dropFirst(prefix.count))
                if Self.allowed(rel) {
                    let dest = root.appendingPathComponent(rel)
                    if prefix == "client-overrides/" && FileManager.default.fileExists(atPath:dest.path) && rel.hasPrefix("config/") {
                        try read(path).write(to:InstanceFiles.checked(dest),options:.atomic)
                    } else { try PackHTTP.save(read(path),dest) }
                } else if includeLayout && !mr && rel.range(of:"^OX-[A-Fa-f0-9-]{36}\\.json$",options:.regularExpression) != nil {
                    let bytes = try read(path)
                    let pads = try StudioPad.decode(bytes,count:20)
                    layout = try JSONEncoder().encode(pads)
                }
            }
        }
        return (target,layout)
    }
}
