import Foundation
import CryptoKit

for java in JavaMajor.allCases {
    for profile in PowerProfile.allCases {
        for available in stride(from: 0, through: 12000, by: 64) {
            let plan = LaunchPolicy.calculate(physical: 8192, available: available, java: java,
                                              profile: profile, heat: .nominal, mode: .interpreterTest)
            if available < 1536 { precondition(plan == nil); continue }
            let value = plan!
            precondition(value.heapMiB <= min(available - 1024, available / 2, 8192 / 3))
            precondition(value.arguments.contains("-Xint"))
            precondition(value.arguments.contains("-XX:+UseSerialGC"))
            if java == .eight { precondition(!value.arguments.joined().contains("ProcessorCount")) }
        }
    }
}
let full = LaunchPolicy.calculate(physical: 8192, available: 6144, java: .twentyOne,
                                  profile: .maximum, heat: .nominal, mode: .verifiedJIT)!
precondition(full.arguments.contains("-XX:+UseG1GC") && !full.arguments.contains("-Xint"))
precondition(LaunchPolicy.calculate(physical: 8192, available: 6144, java: .seventeen,
                                    profile: .maximum, heat: .critical, mode: .verifiedJIT) == nil)
precondition(Heat.fair.recommendation(for: .maximum) == .balanced)
precondition(Heat.fair.recommendation(for: .battery) == .battery)
precondition(Heat.serious.recommendation(for: .maximum) == .battery)
precondition(Heat.nominal.recommendation(for: .maximum) == .maximum)
let link = JITProvider.stikdebug.link(bundleID: "dev.test", pid: 42, useUniversalScript: true)
precondition(link?.absoluteString == "stikdebug://enable-jit?bundle-id=dev.test&pid=42&script-name=universal.js")
precondition(JITProvider.stikdebug.link(bundleID: "", pid: 42, useUniversalScript: false) == nil)
print("Launch policy checks passed")

func check(_ value: Bool, line: UInt = #line) {
    precondition(value, "Failed at line \(line)")
}

func document(_ major: Int) throws -> VersionDocument {
    let bytes = Data("{\"id\":\"test\",\"javaVersion\":{\"majorVersion\":\(major)}}".utf8)
    let digest = Insecure.SHA1.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    return try VersionDocument(data: bytes, id: "test", sha1: digest)
}

func libraryTests() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    let java = JavaRuntimeStore(cacheRoot: root, bundleRoot: root)
    let library = try LauncherLibrary(root: root, runtimes: java)
    let profiles = library.accounts
    let steve = try await profiles.create("Steve")
    check(steve.id.uuidString.lowercased() == "5627dd98-e6be-3c21-b8a8-e92344183641")
    check(try await profiles.active() == steve)
    do { try await profiles.create("steve"); fatalError() } catch ProfileStore.Failure.duplicate {}
    do { try await profiles.create("../"); fatalError() } catch ProfileStore.Failure.invalidName {}
    let alex = try await profiles.create("Alex")
    try await profiles.select(alex.id)
    let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAEAAAAAgCAYAAACinX6EAAAAH0lEQVR4nO3BAQ0AAADCoPdPbQ8HFAAAAAAAAADQuQEgIAABfEJkPgAAAABJRU5ErkJggg==")!
    try await profiles.setTexture(.skin, png: png, for: alex.id)
    try await profiles.setTexture(.cape, png: png, for: alex.id)
    do {
        try await profiles.setTexture(.skin, png: Data([1]), for: alex.id)
        fatalError()
    } catch ProfileStore.Failure.invalidPNG {}
    let reopened = try ProfileStore(root: root.appendingPathComponent("Accounts"))
    let active = try await reopened.active()
    check(active?.id == alex.id && active?.skin == png && active?.cape == png)
    try await profiles.remove(alex.id)
    check(try await profiles.active() == steve)

    for (number, expected) in [(8, JavaMajor.eight), (16, .seventeen), (17, .seventeen), (21, .twentyOne)] {
        check(try document(number).metadata.requiredJava() == expected)
    }
    do { _ = try document(25).metadata.requiredJava(); fatalError() }
    catch VersionManager.Failure.unsupportedJava(25) {}
    do { _ = try VersionMetadata(id: "old", javaVersion: nil).requiredJava(); fatalError() }
    catch VersionManager.Failure.missingRequirement {}
    do { _ = try VersionDocument(data: Data(), id: "test", sha1: "bad"); fatalError() }
    catch VersionManager.Failure.digestMismatch {}
    do { _ = try await java.select(for: document(21).metadata); fatalError() }
    catch JavaRuntimeStore.Failure.incompleteBundle {}

    let instances = library.instances
    let a = try await instances.create(name: "A", version: document(8), loader: .fabric)
    let b = try await instances.create(name: "B", version: document(17))
    let searchURL = try ModrinthClient().searchURL("A & B", instance: a, offset: 20)
    let items = URLComponents(url: searchURL, resolvingAgainstBaseURL: false)!.queryItems!
    check(items.first { $0.name == "query" }?.value == "A & B")
    let facets = items.first { $0.name == "facets" }!.value!
    check(facets.contains("categories:fabric") && facets.contains("versions:test"))
    do { _ = try ModrinthClient().searchURL("", instance: b, offset: 0); fatalError() }
    catch ModrinthClient.Failure.vanilla {}
    let sample = Data([80, 75, 3, 4, 1])
    let hash = SHA512.hash(data: sample).map { String(format: "%02x", $0) }.joined()
    let expected = ModrinthClient.Release.File(hashes: ["sha512": hash], url: root,
                                               filename: "test.jar", primary: true, size: sample.count)
    try ModrinthClient.verify(sample, file: expected)
    do { try ModrinthClient.verify(Data([80,75,3,4,2]), file: expected); fatalError() }
    catch ModrinthClient.Failure.invalidFile {}
    let c = try await instances.create(name: "Pack", version: document(17), loader: .fabric)
    let files = ModrinthClient.pack.map { ModFile(project: $0.0, bytes: sample) }
    try await instances.install(files, into: c)
    check(try await instances.snapshots(c.id).count == 1)
    let checkSession = try await instances.beginSession(c.id)
    for file in files {
        check(try Data(contentsOf: checkSession.game.appendingPathComponent("mods/" + file.filename)) == sample)
    }
    try await instances.endSession(c.id, token: checkSession.token)
    try await instances.changeLoader(c.id, to: .quilt)
    do { try await instances.install(files, into: c); fatalError() }
    catch ModrinthClient.Failure.changed {}
    guard case .requiresDownload(.eight) = try await library.runtime(for: a.id),
          case .requiresDownload(.seventeen) = try await library.runtime(for: b.id) else { fatalError() }
    let session = try await instances.beginSession(a.id)
    do { _ = try await instances.snapshot(a.id); fatalError() } catch InstanceStore.Failure.busy {}
    let world = session.game.appendingPathComponent("saves/World")
    let file = world.appendingPathComponent("level.dat")
    let config = session.game.appendingPathComponent("config/test.json")
    try fm.createDirectory(at: world, withIntermediateDirectories: false)
    try Data([1]).write(to: file)
    try Data("{}".utf8).write(to: config)
    try await instances.endSession(a.id, token: session.token)
    let other = try await instances.beginSession(b.id)
    check(!fm.fileExists(atPath: other.game.appendingPathComponent("saves/World").path))
    try await instances.endSession(b.id, token: other.token)
    let original = try await instances.changeLoader(a.id, to: .quilt)
    guard let original else { fatalError() }
    check(original.reason == .loaderChange && original.loader == .fabric)
    check(try await instances.changeLoader(a.id, to: .quilt) == nil)
    let mod = try await instances.updateMod(a.id, filename: "test.jar", jar: Data([80, 75, 3, 4, 1]))
    check(mod.reason == .modUpdate)
    check(try await instances.snapshots(a.id).count == 2)
    do {
        try await instances.updateMod(a.id, filename: "../evil.jar", jar: Data([80, 75, 3, 4]))
        fatalError()
    } catch InstanceStore.Failure.invalidInput {}
    try Data([2]).write(to: file)
    try Data("[]".utf8).write(to: config)
    do { try await instances.restore(original.id, in: a.id); fatalError() }
    catch QuickSnapshotManager.Failure.conflict {}
    check(try Data(contentsOf: file) == Data([2]))
    let safety = try await instances.restore(original.id, in: a.id, policy: .replaceWithBackup)
    check(safety?.reason == .beforeRestore)
    check(try Data(contentsOf: file) == Data([1]))
    check(try Data(contentsOf: config) == Data("{}".utf8))
    check(try await instances.restore(original.id, in: a.id) == nil)
    try await instances.restore(safety!.id, in: a.id, policy: .replaceWithBackup)
    check(try Data(contentsOf: file) == Data([2]))
    let snapshots = root.appendingPathComponent("Instances/\(a.id.uuidString)/snapshots")
    let saved = snapshots.appendingPathComponent("\(original.id.uuidString)/saves/World/level.dat")
    try Data([9]).write(to: saved)
    do { try await instances.restore(original.id, in: a.id, policy: .replaceWithBackup); fatalError() }
    catch QuickSnapshotManager.Failure.damaged {}
    check(try Data(contentsOf: file) == Data([2]))
    let work = snapshots.appendingPathComponent(".restore")
    try fm.createDirectory(at: work, withIntermediateDirectories: false)
    try fm.moveItem(at: session.game.appendingPathComponent("saves"), to: work.appendingPathComponent("old-saves"))
    _ = try await instances.snapshots(a.id)
    check(try Data(contentsOf: file) == Data([2]))
    let link = world.appendingPathComponent("escape")
    try fm.createSymbolicLink(at: link, withDestinationURL: root)
    do { _ = try await instances.snapshot(a.id); fatalError() }
    catch QuickSnapshotManager.Failure.unsafeEntry {}
    check(try await instances.snapshots(b.id).isEmpty)
    let diagnostic = try await instances.create(name: "Doctor", version: document(21), loader: .fabric)
    let game = try await instances.beginSession(diagnostic.id)
    let log = game.game.appendingPathComponent("logs/latest.log")
    let jar = game.game.appendingPathComponent("mods/test.jar")
    try fm.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: false)
    try Data("Incompatible mods: test.jar conflicts with core".utf8).write(to: log)
    try sample.write(to: jar)
    try await instances.endSession(diagnostic.id, token: game.token)
    guard let finding = try await instances.diagnose(diagnostic.id) else { fatalError() }
    check(finding.jar == "test.jar")
    try Data("No crash".utf8).write(to: log)
    do { try await instances.disable(finding, in: diagnostic.id); fatalError() }
    catch InstanceStore.Failure.invalidInput {}
    check(fm.fileExists(atPath: jar.path))
    let report = game.game.appendingPathComponent("crash-reports/crash.txt")
    try fm.createDirectory(at: report.deletingLastPathComponent(), withIntermediateDirectories: false)
    try Data("Incompatible mods: test.jar conflicts with core".utf8).write(to: report)
    guard let latest = try await instances.diagnose(diagnostic.id) else { fatalError() }
    check(latest.source == "crash.txt")
    try await instances.disable(latest, in: diagnostic.id)
    check(try await instances.snapshots(diagnostic.id).count == 1)
    check(!fm.fileExists(atPath: jar.path))
    check(try Data(contentsOf: jar.appendingPathExtension("disabled")) == sample)
}

let logs: [(String, CrashDoctor.Cause)] = [
    ("java.lang.OutOfMemoryError: Java heap space", .heap),
    ("OutOfMemoryError: Direct buffer memory", .memory),
    ("killed (OOM)", .memory), ("Incompatible mods found", .conflict),
    ("Mod foo requires mod bar, which is missing!", .dependency),
    ("UnsupportedClassVersionError", .java), ("EGL_BAD_SURFACE", .graphics),
    ("OpenGL error 1282", .graphics), ("GL4ES error", .graphics), ("JIT not enabled", .jit)
]
for (line, expected) in logs { check(CrashDoctor.diagnose(line)?.cause == expected) }
check(CrashDoctor.diagnose("OpenGL 4.1 · GL4ES initialized · JIT enabled · zoom") == nil)
check(CrashDoctor.diagnose("a.jar conflicts with b.jar", mods: ["a.jar", "b.jar"])?.jar == nil)
check(CrashDoctor.diagnose("other-a.jar conflicts with core", mods: ["a.jar"])?.jar == nil)
check(!CrashDoctor.safeJar("../unsafe.jar"))
check(CrashDoctor.lowerLimit(512) == nil && CrashDoctor.lowerLimit(2048) == 1536)
for base64 in [true, false] {
    let code = try HUDLayout.standard.code(base64: base64)
    check(try HUDLayout.parse(code) == HUDLayout.standard)
}
for malformed in ["", "invalid base64!", "{}", String(repeating: "A", count: 17000)] {
    check((try? HUDLayout.parse(malformed)) == nil)
}
var invalidLayout = HUDLayout.standard
invalidLayout.keys.append(invalidLayout.keys[0])
check((try? invalidLayout.code(base64: true)) == nil)
invalidLayout = .standard
invalidLayout.keys[0].x = -1
check((try? invalidLayout.code(base64: false)) == nil)
invalidLayout.keys[0].x = 1
invalidLayout.keys[0].opacity = 1.1
check((try? invalidLayout.code(base64: false)) == nil)
print("Crash Doctor and HUD layout checks passed")

try await libraryTests()
check(full.capped(at: 768).arguments.contains("-Xmx768m"))
check(full.capped(at: 768).arguments.contains("-XX:+UseSerialGC"))
check(full.capped(at: 4096).heapMiB == full.heapMiB)
print("Accounts, runtime selection, isolation and snapshot checks passed")


func testMinecraft() throws {
    let decoder = JSONDecoder()
    let rules = try decoder.decode([MojangRule].self, from: Data(#"[{"action":"allow"},{"action":"disallow","os":{"name":"windows"}}]"#.utf8))
    check(MojangRule.permits(rules))
    check(!MojangRule.permits(rules, system: "windows"))
    check((try? MinecraftDownloader.safe("../escape.jar")) == nil)
    let json = #"""
    {"id":"1.20.5","type":"release","mainClass":"net.minecraft.client.main.Main",
     "downloads":{"client":{"url":"https://piston-data.mojang.com/client.jar","size":1,"sha1":"a"}},
     "assetIndex":{"url":"https://piston-meta.mojang.com/index","id":"16","size":1,"sha1":"b"},
     "libraries":[{"name":"org.lwjgl:lwjgl:3.3.3","downloads":{}},
                  {"name":"org.example:test:1:natives-macos-arm64","downloads":{}},
                  {"name":"org.example:test:1","downloads":{}}],
     "arguments":{"jvm":[],"game":["--username","${auth_player_name}","--uuid","${auth_uuid}","--version","${version_name}","--gameDir","${game_directory}","--assetIndex","${assets_index_name}","--assetsDir","${assets_root}","--accessToken","${auth_access_token}","--userType","${user_type}",{"rules":[{"action":"allow","features":{"is_demo_user":true}}],"value":"--demo"}]}}
    """#
    let manifest = try decoder.decode(MinecraftManifest.self, from: Data(json.utf8))
    check(manifest.libraries.map { $0.needed } == [false,false,true])
    let base = URL(fileURLWithPath: "/game")
    let install = MinecraftDownloader.Installation(manifest: manifest, game: base, assets: base,
        libraries: [base.appendingPathComponent("lib.jar")], client: base.appendingPathComponent("client.jar"), logConfig: nil)
    check(install.classpath(stack: base.appendingPathComponent("stack.jar")) == "/game/stack.jar:/game/lib.jar:/game/client.jar")
    let args = try install.arguments(bundle: base, username: "Alex", uuid: UUID(), width: 960, height: 540,
        fps: 60, renderer: "MobileGLUES", flags: ["-Xint"])
    check(args[args.firstIndex(of: "-cp")! + 2] == manifest.mainClass)
    check(args[args.firstIndex(of: "--username")! + 1] == "Alex")
    check(args[args.firstIndex(of: "--accessToken")! + 1] == "0")
    check(args.last == "legacy" && !args.contains("--demo"))
    print("Mojang rules, classpath, Main arguments passed")
}
try testMinecraft()
