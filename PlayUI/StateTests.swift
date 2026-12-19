import Foundation

// Compiled only into the simulator smoke app.
@_cdecl("OXCheckState")
public func checkLauncherState() -> Int32 {
    do {
        guard DirectServer.valid("[::1]:25565"), DirectServer.valid("play.example.org"),
              !DirectServer.valid("host:65536"), !DirectServer.valid("test/path"),
              !DirectServer.valid("example.org\n--demo") else { return 1 }
        let launcher = LauncherViewModel.mock()
        launcher.toggleMod("Lithium.jar", enabled: true)
        guard launcher.mods.contains(where: { $0.filename == "Lithium.jar" && $0.enabled }) else { return 2 }
        launcher.select("Creative")
        launcher.reloadMods()
        guard launcher.mods.isEmpty, launcher.java == "17" else { return 3 }
        launcher.select("Survival")
        launcher.reloadMods()
        guard launcher.java == "21", launcher.mods.contains(where: { $0.filename == "Lithium.jar" && $0.enabled }) else { return 4 }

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
