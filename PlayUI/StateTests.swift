import Foundation

// Compiled only into the simulator smoke app.
@_cdecl("OXCheckState")
public func checkLauncherState() -> Int32 {
    do {
        guard DirectServer.valid("[::1]:25565"), DirectServer.valid("play.example.org"),
              !DirectServer.valid("host:65536"), !DirectServer.valid("test/path"),
              !DirectServer.valid("example.org\n--demo") else { return 1 }
        guard StudioPad.keyTitle(87) == "W", StudioPad.keyTitle(32) == oxText("Space"),
              GameInstance(name:"OX fabric-loader-0.20.1-1.20.5",version:"fabric-loader-0.20.1-1.20.5").displayName == "Fabric 1.20.5"
        else { return 151 }
        let launcher = LauncherViewModel.mock()
        launcher.toggleMod("Lithium.jar", enabled: true)
        guard launcher.mods.contains(where: { $0.filename == "Lithium.jar" && $0.enabled }) else { return 2 }
        launcher.select("Creative")
        launcher.reloadMods()
        guard launcher.mods.isEmpty, launcher.java == "17" else { return 3 }
        launcher.select("Survival")
        launcher.reloadMods()
        guard launcher.java == "21", launcher.mods.contains(where: { $0.filename == "Lithium.jar" && $0.enabled }) else { return 4 }

        guard checkWebCatalog() else { return 61 }
        guard checkPhoneFixes() else { return 32 }
        guard checkMigration() else { return 28 }
        let menu = StudioPad(key: 19)
        var macro = StudioPad(key:0)
        macro.command = "/tp Steve";macro.cooldown = 1;macro.icon = "⌂"
        guard try StudioPad.decode(LayoutDocument([menu,macro]).data,count:20) == [menu,macro],
              !StudioPad.validCommand("/home\n/spawn"), !StudioPad.validCommand("/tp @a") else { return 29 }
        let bytes = try LayoutDocument([menu]).data
        let encoded = try ExchangeCodec.convert(bytes, encode: true)
        let decoded = try ExchangeCodec.convert(encoded, encode: false)
        let invalid = try LayoutDocument([menu, menu]).data
        guard decoded == bytes, try StudioPad.decode(decoded, count: 20) == [menu],
              (try? StudioPad.decode(invalid, count: 20)) == nil,
              (try? ExchangeCodec.convert(Data(count: 1600), encode: false)) == nil else { return 5 }

        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        guard try checkPlayTools(root) else { return 31 }
        let file = root.appendingPathComponent("test.jar")
        let destination = root.appendingPathComponent("instance")
        try bytes.write(to: file)
        try InstanceFiles.copyMod(file, to: destination)
        try encoded.write(to: file)
        if (try? InstanceFiles.copyMod(file, to: destination)) != nil { return 6 }
        let copy = try Data(contentsOf: destination.appendingPathComponent("mods/test.jar"))
        let archive = try PackArchive.save(destination,version:"fabric-loader-0.16.0-1.20.5",layout:bytes)
        defer { try? fm.removeItem(at:archive);InstanceFiles.clearTrial(destination) }
        let zip = try PackArchive(archive)
        let fileHash = PackHTTP.hash(bytes)
        let record = PackIndex.File(path:"mods/test.jar",fileSize:bytes.count,hashes:["sha512":fileHash],downloads:["https://cdn.modrinth.com/test"],env:nil)
        let index = PackIndex(formatVersion:1,game:"minecraft",name:"Test",dependencies:["minecraft":"1.20.5","fabric-loader":"0.16.0"],files:[record])
        let parsed = try PackIndex.parse(JSONEncoder().encode(index))
        let bad = PackIndex(formatVersion:1,game:"minecraft",name:"Test",dependencies:index.dependencies,files:[record,record])
        guard try zip.read("mods/test.jar") == bytes,zip.paths.contains(where:{$0.hasPrefix("OX-")}),
              (try? PackIndex.parse(JSONEncoder().encode(bad))) == nil,
              try PackTarget(parsed.dependencies).instance.release == "1.20.5",
              !PackArchive.allowed("mods/../saves/x.jar"),BuildWeight.light.accepts(6,32<<20),
              !BuildWeight.light.accepts(7,1),!BuildWeight.medium.accepts(4,161<<20),
              BuildWeight.heavy.accepts(40,161<<20) else { return 27 }
        guard copy == bytes else { return 7 }
        for _ in 0..<6 { try InstanceFiles.backup(destination) }
        let history = destination.appendingPathComponent("ObsidianX-Backups")
        guard try fm.contentsOfDirectory(atPath: history.path).count == 5 else { return 8 }
        let link = root.appendingPathComponent("link.jar")
        try fm.createSymbolicLink(at: link, withDestinationURL: file)
        if (try? InstanceFiles.copyMod(link, to: destination)) != nil { return 9 }
        let world = root.appendingPathComponent("Sample")
        try fm.createDirectory(at:world,withIntermediateDirectories:false)
        try bytes.write(to:world.appendingPathComponent("level.dat"))
        try ShelfStorage.importWorld(world,destination)
        try ShelfStorage.worldCopy(destination,"Sample",remove:false)
        if (try? ShelfStorage.importWorld(world,destination)) != nil { return 11 }
        var nbt = Data([10,0,0,10,0,4])
        nbt.append(contentsOf:"Data".utf8)
        nbt.append(contentsOf:[3,0,8])
        nbt.append(contentsOf:"GameType".utf8)
        nbt.append(contentsOf:[0,0,0,1])
        nbt.append(contentsOf:[8,0,9])
        nbt.append(contentsOf:"LevelName".utf8)
        nbt.append(contentsOf:[0,1,65,0,0])
        let meta = try WorldNBT(WorldNBT.gzip(nbt,encode:true))
        let changed = try meta.renamed("Тест")
        guard try WorldNBT(changed).mode == 1, (try? WorldNBT(Data([1,2]))) == nil else { return 20 }
        try InstanceFiles.worlds(destination)
        let saved = destination.appendingPathComponent("saves/Sample/level.dat")
        try changed.write(to:saved,options:.atomic)
        let backups = try InstanceFiles.snapshots(destination)
        guard let prior = backups.first(where:{$0.parts == ["saves"]}) else { return 21 }
        try InstanceFiles.restore(prior,root:destination)
        guard try Data(contentsOf:saved) == bytes else { return 22 }
        guard let single = backups.first(where: { $0.singleWorld }) else { return 25 }
        try changed.write(to:saved,options:.atomic)
        try InstanceFiles.restore(single,root:destination)
        guard try Data(contentsOf:saved) == bytes else { return 26 }
        var mapped = menu
        mapped.hardware = ["L":20,"RX":-2,"k87":32,"g1":-1]
        guard try StudioPad.decode(LayoutDocument([mapped]).data,count:20) == [mapped] else { return 23 }
        mapped.hardware = ["L":80]
        if (try? StudioPad.decode(LayoutDocument([mapped]).data,count:20)) != nil { return 24 }
        try ShelfStorage.worldCopy(destination,"Sample",remove:true)
        guard !fm.fileExists(atPath:destination.appendingPathComponent("saves/Sample").path),
              (try? ShelfStorage.child(root,"../unsafe")) == nil else { return 12 }
        let report = destination.appendingPathComponent("crash-reports/fixture.txt")
        UserDefaults.standard.set(Date().addingTimeInterval(-5),forKey:"trial.start."+destination.path)
        try PackHTTP.save(bytes,report)
        try InstanceFiles.rollbackTrial(destination)
        guard !fm.fileExists(atPath:destination.appendingPathComponent("mods/test.jar").path) else { return 30 }
        return 0
    } catch {
        print("State checks failed", error)
        return 10
    }
}

@_cdecl("OXCreateLevelFixture")
public func createLevelFixture(_ path:UnsafePointer<CChar>,_ mode:UInt8) -> Int32 {
    do {
        var data = Data([10,0,0,10,0,4])
        data.append(contentsOf:"Data".utf8)
        data.append(contentsOf:[3,0,8])
        data.append(contentsOf:"GameType".utf8)
        data.append(contentsOf:[0,0,0,mode,8,0,9])
        data.append(contentsOf:"LevelName".utf8)
        data.append(contentsOf:[0,1,65,0,0])
        try WorldNBT.gzip(data,encode:true).write(to:URL(fileURLWithPath:String(cString:path)),options:.atomic)
        return 0
    } catch { return 1 }
}

private struct MigrationFixture:ModCatalogProvider {
    func identify(_ file:URL) async throws -> String? { file.lastPathComponent == "missing.jar" ? nil : "a" }
    func search(_ text:String,kind:String) async throws -> [ProjectHit] { [] }
    func version(_ project:String,pin:String?,folder:String) async throws -> PackVersion? {
        let file = PackVersion.Asset(filename:project+".jar",url:"",primary:true,size:512,hashes:[:])
        return PackVersion(id:project,project_id:project,version_number:"1",loaders:["fabric"],game_versions:["1.20.5"],files:[file],
                           dependencies:project == "a" ? [.init(project_id:"b",version_id:nil,dependency_type:"required")] : [])
    }
}
private func checkMigration() -> Bool {
    final class ResultBox:@unchecked Sendable { var passed = false }
    let box = ResultBox(), done = DispatchSemaphore(value:0)
    Task.detached {
        defer { done.signal() }
        let sources = ["missing.jar","original.jar.disabled"].map{URL(fileURLWithPath:$0)}
        guard let result = try? await PackPlan.migrate(sources,provider:MigrationFixture()) else { return }
        box.passed = result.entries.keys.sorted() == ["mods/a.jar.disabled","mods/b.jar"] && result.missing == ["missing.jar"]
    }
    return done.wait(timeout:.now()+4) == .success && box.passed
}

private func checkPlayTools(_ base:URL) throws -> Bool {
    let root = base.appendingPathComponent("Tools"), fm = FileManager.default
    let world = root.appendingPathComponent("saves/Rescue")
    try fm.createDirectory(at:world,withIntermediateDirectories:true)
    var nbt = Data([10,0,0,10,0,4]);nbt.append(Data("Data".utf8))
    nbt.append(contentsOf:[4,0,10]);nbt.append(Data("RandomSeed".utf8))
    nbt.append(contentsOf:[0,0,0,0,0,0,0,7])
    guard try WorldNBT(WorldNBT.gzip(nbt+Data([0,0]),encode:true)).seed == 7 else { return false }
    nbt.append(contentsOf:[10,0,16]);nbt.append(Data("WorldGenSettings".utf8))
    nbt.append(contentsOf:[4,0,4]);nbt.append(Data("seed".utf8))
    nbt.append(contentsOf:[255,255,255,255,255,255,255,254,0,0,0])
    let old = try WorldNBT.gzip(nbt,encode:true)
    try Data([1]).write(to:world.appendingPathComponent("level.dat"))
    guard (try? WorldFixer.repair(root,"Rescue")) == nil else { return false }
    try old.write(to:world.appendingPathComponent("level.dat_old"))
    try WorldFixer.repair(root,"Rescue")
    let backups = try fm.contentsOfDirectory(at:root.appendingPathComponent("World-Backups"),includingPropertiesForKeys:nil)
    guard try WorldNBT(WorldNBT.read(world)).seed == -2,backups.count == 1,
          try WorldNBT.read(backups[0].appendingPathComponent("Rescue")) == Data([1]) else { return false }

    let logs = root.appendingPathComponent("logs")
    try fm.createDirectory(at:logs,withIntermediateDirectories:true)
    try Data("[ERROR] Failed to read saves/Rescue/level.dat".utf8).write(to:logs.appendingPathComponent("latest.log"))
    guard WorldFixer.failedWorlds(root,["Rescue","Other"]) == ["Rescue"] else { return false }
    let reports = root.appendingPathComponent("crash-reports")
    try fm.createDirectory(at:reports,withIntermediateDirectories:true)
    let date = Date().addingTimeInterval(1)
    let initial = SessionBook.crashes([root],now:date)
    try Data().write(to:reports.appendingPathComponent("crash-check.txt"))
    guard SessionBook.crashes([root],now:date) == initial+1 else { return false }
    let layout = root.appendingPathComponent("OX-"+UUID().uuidString+".json")
    let json = try JSONSerialization.jsonObject(with:LayoutDocument([StudioPad(key:19)]).data)
    try JSONSerialization.data(withJSONObject:["oxPads":json,"mControlDataList":[[String:Any]()]]).write(to:layout)
    try LayoutBinding.verify(layout)
    guard !LayoutBinding.valid("../"+layout.lastPathComponent),!LayoutBinding.valid("OX-no.json") else { return false }
    try Data("{}".utf8).write(to:layout)
    guard (try? LayoutBinding.verify(layout)) == nil else { return false }
    let jar = root.appendingPathComponent("spark.jar")
    // Two uncompressed entries: fabric.mod.json with java >=21 and assets/spark/lang/ru_ru.json.
    try Data(base64Encoded:"UEsDBBQAAAAAAKawk127wsVVLAAAACwAAAAPAAAAZmFicmljLm1vZC5qc29ueyJpZCI6ICJzcGFyayIsICJkZXBlbmRzIjogeyJqYXZhIjogIj49MjEifX1QSwMEFAAAAAAAprCTXUO/pqMCAAAAAgAAABwAAABhc3NldHMvc3BhcmsvbGFuZy9ydV9ydS5qc29ue31QSwECFAAUAAAAAACmsJNdu8LFVSwAAAAsAAAADwAAAAAAAAAAAAAAgAEAAAAAZmFicmljLm1vZC5qc29uUEsBAhQAFAAAAAAAprCTXUO/pqMCAAAAAgAAABwAAAAAAAAAAAAAAIABWQAAAGFzc2V0cy9zcGFyay9sYW5nL3J1X3J1Lmpzb25QSwUGAAAAAAIAAgCHAAAAlQAAAAAA")!.write(to:jar)
    let meta = try ModMetadata.inspect(jar)
    let duplicate = ModMetadata(file:"old.jar",id:"spark",loaders:["Forge"])
    guard meta.russian,meta.id == "spark",meta.java == 21,
          ModMetadata.issues([meta,duplicate],loader:"Fabric",java:17).count == 3,
          ModMetadata.issues([meta],loader:"Quilt",java:21).isEmpty else { return false }
    func version(_ id:String,_ project:String = "spark") -> PackVersion {
        let asset = PackVersion.Asset(filename:"spark.jar",url:"",primary:true,size:1,hashes:["sha512":PackHTTP.hash(Data(id.utf8))])
        return PackVersion(id:id,project_id:project,version_number:id,loaders:["fabric"],game_versions:["1.20.5"],files:[asset],dependencies:[],date_published:"2025-01-0"+id+"T00:00:00Z")
    }
    guard ModUpdate.newer(version("1"),version("2")),!ModUpdate.newer(version("2"),version("1")),
          !ModUpdate.newer(version("1"),version("2","other")),!ModUpdate.newer(version("1"),version("1")) else { return false }

    let options = root.appendingPathComponent("options.txt"), source = Data("maxFps:93\nrenderDistance:7\n".utf8)
    try source.write(to:options)
    try GraphicsProfile.pvp.apply(root);try GraphicsProfile.quality.apply(root)
    guard try String(contentsOf:options,encoding:.utf8).contains("maxFps:93") else { return false }
    try GraphicsProfile.restore.apply(root)
    var cursor = 0
    guard try Data(contentsOf:options) == source,try StatusClient.number(StatusClient.varint(766),&cursor) == 766 else { return false }
    let config = root.appendingPathComponent("config/test.toml")
    try fm.createDirectory(at:config.deletingLastPathComponent(),withIntermediateDirectories:true)
    try Data().write(to:config)
    for n in 1...4 {
        try ConfigDocument.store(config,before:InstanceFiles.contents(config),after:Data("[test]\nkey = [true, \(n)] # note".utf8))
    }
    guard try ConfigDocument.revisions(config).count == 3,
          (try? ConfigDocument.validate(Data("a = [1".utf8),"toml")) == nil,
          (try? ConfigDocument.validate(Data("a=\\uXY12".utf8),"properties")) == nil,
          (try? ConfigDocument.validate(Data("{x".utf8),"json")) == nil else { return false }
    return true
}

private func checkPhoneFixes() -> Bool {
    guard StudioPad.validCommand("/rtp"),StudioPad.validCommand("/home"),
          StudioPad.macroKeys(command:"/rtp",codes:"87 32") == [],
          StudioPad.macroKeys(command:"/home",codes:"invalid") == [],
          StudioPad.macroKeys(command:"",codes:"87 32") == [87,32],
          StudioPad.macroKeys(command:"",codes:"349") == nil else { return false }
    let raw:[UInt8] = [0,1,0,2,99,221,3,115,114,118,3,110,101,116,0]
    guard let srv = MinecraftSRV(raw),srv.host == "srv.net",srv.port == 25565,
          MinecraftSRV(Array(raw.dropLast())) == nil,MinecraftSRV([0,1,0,0,99,221,64,0]) == nil,
          let other = MinecraftSRV([0,2]+Array(raw.dropFirst(2))),
          MinecraftSRV.choose([other,srv])?.priority == 1 else { return false }
    let target = GameInstance(name:"Test",version:"fabric-loader-0.16.0-1.20.5")
    func candidate(_ filename:String,_ game:String) -> PackVersion {
        let asset = PackVersion.Asset(filename:filename,url:"",primary:true,size:500,hashes:["sha512":String(repeating:"a",count:128)])
        return PackVersion(id:"v",project_id:"m",version_number:"1",loaders:["fabric"],game_versions:[game],files:[asset],dependencies:[])
    }
    let first = ProjectHit(project_id:"mod",title:"Example (Fabric)",compatible:candidate("one.jar","1.20.5"),downloads:2)
    let newer = ProjectHit(project_id:"cf:1",title:"Example",compatible:candidate("two.jar","1.20.5"),downloads:9)
    let wrong = ProjectHit(project_id:"bad",title:"Example",compatible:candidate("bad.jar","1.21"),downloads:100)
    let link = ProjectHit(project_id:"gh:team/example",title:"example",author:"team",downloads:999)
    let distinct = ProjectHit(project_id:"hg:team/distinct",title:"Distinct",author:"team")
    let merged = CombinedCatalog.merge([link,first,wrong,newer,distinct],target:target,folder:"mods")
    guard merged.map(\.id) == ["cf:1","hg:team/distinct"] else { return false }
    return !candidate("meg-client-mod-fabric-1.21-1.0-SNAPSHOT.jar","1.20.5").supports(target,"mods")
        && !candidate("mod.jar","1.21").supports(target,"mods")
        && candidate("sodium-fabric-0.5.8+mc1.20.5.jar","1.20.5").supports(target,"mods")
        && ModrinthProvider.filter("Сборка ПВП",kind:"modpack").tags == ["combat"]
        && ModrinthProvider.filter("для оптимизации",kind:"mod").tags == ["optimization"]
        && ModrinthProvider.filter("фэнтези",kind:"shader").tags == ["fantasy"]
}

private func checkWebCatalog() -> Bool {
    let decoder = JSONDecoder()
    let index = Data(#"{"packs":[100],"curseforge":[42]}"#.utf8)
    let pack = Data(#"{"id":100,"name":"FTB StoneBlock 3","versions":[{"targets":[{"name":"forge","version":"40.1.84"},{"name":"minecraft","version":"1.18.2"}]}]}"#.utf8)
    let spigot = Data(#"[{"name":"LuckPerms","id":28140,"downloads":200,"testedVersions":["1.20"]}]"#.utf8)
    let atl = Data(#"{"data":[{"name":"MoonQuest","safeName":"MoonQuest","versions":[{"minecraft":"1.6.4"}]}]}"#.utf8)
    guard let list = try? decoder.decode(FTBSource.Page.self,from:index),list.packs == [100],
          let ftb = try? decoder.decode(FTBSource.Pack.self,from:pack).hit,
          ftb.source == "FTB",ftb.versions == ["1.18.2"],ftb.external?.lastPathComponent == "100",
          let resources = try? decoder.decode([SpigetSource.Resource].self,from:spigot),
          resources.first?.hit.source == "Spigot",resources.first?.hit.external?.lastPathComponent == "28140",
          let packs = try? decoder.decode(ATLauncherSource.Page.self,from:atl),
          packs.data.first?.versions.first?.minecraft == "1.6.4",
          WebFile.ext("Test.JAR") == "jar",WebFile.ext("A.X.zip") == "zip",
          WebFile.ext("Pack.MrPack") == "mrpack" else { return false }
    return ["../a.jar","a.jar.exe","a.png","a.zip ",".jar","a\\b.zip","a\u{202E}.jar","a.jar?x=2","a%2Fz.jar"].allSatisfy {
        WebFile.ext($0) == nil
    }
}
