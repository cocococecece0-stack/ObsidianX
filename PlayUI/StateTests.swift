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

        let menu = StudioPad(key: 19)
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
        try ShelfStorage.worldCopy(destination,"Sample",remove:true)
        guard !fm.fileExists(atPath:destination.appendingPathComponent("saves/Sample").path),
              (try? ShelfStorage.child(root,"../unsafe")) == nil else { return 12 }
        return 0
    } catch {
        print("State checks failed", error)
        return 10
    }
}
