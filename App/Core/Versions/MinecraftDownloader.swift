import Foundation
import CryptoKit

struct MojangRule: Decodable, Sendable {
    struct OS: Decodable, Sendable { let name: String?; let arch: String?; let version: String? }
    let action: String
    let os: OS?
    let features: [String: Bool]?

    // Host Java reports Darwin. Native artifacts are filtered separately.
    static func permits(_ rules: [Self]?, system: String = "osx", arch: String = "aarch64",
                        version: String = ProcessInfo.processInfo.operatingSystemVersionString,
                        features: [String: Bool] = ["has_custom_resolution": true]) -> Bool {
        guard let rules else { return true }
        var allowed = false
        for rule in rules {
            if let name = rule.os?.name, name != system { continue }
            if let pattern = rule.os?.arch, arch.range(of: pattern, options: .regularExpression) == nil { continue }
            if let pattern = rule.os?.version, version.range(of: pattern, options: .regularExpression) == nil { continue }
            if let flags = rule.features, !flags.allSatisfy({ features[$0.key, default: false] == $0.value }) { continue }
            allowed = rule.action == "allow"
        }
        return allowed
    }
}

struct MinecraftManifest: Decodable, Sendable {
    struct File: Decodable, Sendable {
        let url: URL
        let size: Int
        let sha1: String
        let path: String?
        let id: String?
    }
    struct Downloads: Decodable, Sendable { let client: File }
    struct Logging: Decodable, Sendable {
        struct Client: Decodable, Sendable { let file: File; let argument: String }
        let client: Client?
    }
    struct Library: Decodable, Sendable {
        struct Downloads: Decodable, Sendable { let artifact: File? }
        let name: String
        let rules: [MojangRule]?
        let downloads: Downloads
        var needed: Bool {
            let parts = name.split(separator: ":")
            if parts.first == "org.lwjgl" || parts.first == "org.lwjgl.lwjgl" { return false }
            if parts.dropFirst(3).contains(where: { $0.hasPrefix("natives-") }) { return false }
            return MojangRule.permits(rules)
        }
    }
    struct Argument: Decodable, Sendable {
        enum Keys: CodingKey { case rules, value }
        let words: [String]
        init(from decoder: Decoder) throws {
            if let word = try? decoder.singleValueContainer().decode(String.self) { words = [word]; return }
            let object = try decoder.container(keyedBy: Keys.self)
            let rules = try object.decodeIfPresent([MojangRule].self, forKey: .rules)
            guard MojangRule.permits(rules) else { words = []; return }
            if let word = try? object.decode(String.self, forKey: .value) { words = [word] }
            else { words = try object.decode([String].self, forKey: .value) }
        }
    }
    struct Arguments: Decodable, Sendable { let game: [Argument]; let jvm: [Argument] }
    let id: String
    let type: String
    let mainClass: String
    let assetIndex: File
    let downloads: Downloads
    let libraries: [Library]
    let arguments: Arguments
    let logging: Logging?
}

struct MinecraftDownloader: Sendable {
    enum Failure: LocalizedError {
        case invalid(String), integrity(String), unavailable(String), missing(String)
        var errorDescription: String? {
            switch self {
            case .invalid(let s): return "Недопустимые метаданные Minecraft · \(s)"
            case .integrity(let s): return "Размер или SHA-1 не совпадает · \(s)"
            case .unavailable(let s): return "Не удалось загрузить \(s). Проверьте подключение."
            case .missing(let s): return "В сборке отсутствует \(s)."
            }
        }
    }

    struct AssetIndex: Decodable {
        struct Entry: Decodable { let hash: String; let size: Int }
        let objects: [String: Entry]
    }

    struct Job: Sendable {
        let file: MinecraftManifest.File
        let target: URL
    }

    struct Installation: Sendable {
        let manifest: MinecraftManifest
        let game: URL
        let assets: URL
        let libraries: [URL]
        let client: URL
        let logConfig: URL?
        func classpath(stack: URL) -> String {
            ([stack] + libraries + [client]).map(\.path).joined(separator: ":")
        }
    }

    let cache: URL
    typealias Progress = @Sendable (String, Int, Int) async -> Void

    static func safe(_ path: String) throws -> String {
        guard !path.isEmpty, path.utf8.count < 1024,
              path.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "/_-+.".contains($0)) }),
              path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
        else { throw Failure.invalid("path") }
        return path
    }

    static func validHash(_ value: String) -> Bool {
        value.utf8.count == 40 && value.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    static func matches(_ url: URL, _ file: MinecraftManifest.File) throws -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return false }
        let attr = try fm.attributesOfItem(atPath: url.path)
        guard attr[.type] as? FileAttributeType == .typeRegular,
              (attr[.size] as? NSNumber)?.intValue == file.size else { return false }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var sum = Insecure.SHA1()
        while let data = try handle.read(upToCount: 524288), !data.isEmpty {
            try Task.checkCancellation()
            sum.update(data: data)
        }
        return sum.finalize().map { String(format: "%02x", $0) }.joined() == file.sha1
    }

    private func fetch(_ job: Job) async throws {
        let file = job.file, target = job.target, fm = FileManager.default
        let trusted = ["piston-data.mojang.com", "piston-meta.mojang.com", "launcher.mojang.com",
                       "launchermeta.mojang.com", "libraries.minecraft.net", "resources.download.minecraft.net"]
        guard file.url.scheme == "https", trusted.contains(file.url.host ?? ""),
              file.size >= 0, file.size <= 536870912, Self.validHash(file.sha1) else { throw Failure.invalid("URL/SHA-1") }
        try Task.checkCancellation()
        if try Self.matches(target, file) { return }
        let parent = target.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        for attempt in 0...2 {
            do {
                let (tmp, response) = try await URLSession.shared.download(from: file.url)
                defer { try? fm.removeItem(at: tmp) }
                guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https",
                      trusted.contains(response.url?.host ?? "") else { throw Failure.unavailable(target.lastPathComponent) }
                guard try Self.matches(tmp, file) else { throw Failure.integrity(target.lastPathComponent) }
                if fm.fileExists(atPath: target.path) { _ = try fm.replaceItemAt(target, withItemAt: tmp) }
                else { try fm.moveItem(at: tmp, to: target) }
                return
            } catch {
                try Task.checkCancellation()
                if attempt == 2 { throw error }
                try await Task.sleep(for: .milliseconds(400 * (attempt + 1)))
            }
        }
    }

    private func batch(_ jobs: [Job], title: String, progress: Progress) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            var pending = jobs.makeIterator()
            var completed = 0
            await progress(title, 0, jobs.count)
            for _ in 0..<min(6, jobs.count) {
                if let job = pending.next() { group.addTask { try await fetch(job) } }
            }
            while let _ = try await group.next() {
                completed += 1
                if completed % max(1, jobs.count / 100) == 0 || completed == jobs.count {
                    await progress(title, completed, jobs.count)
                }
                if let job = pending.next() { group.addTask { try await fetch(job) } }
            }
        }
    }

    func prepare(_ manifest: MinecraftManifest, game: URL, progress: Progress) async throws -> Installation {
        guard manifest.mainClass == "net.minecraft.client.main.Main",
              let id = manifest.assetIndex.id, !id.contains("/") else { throw Failure.invalid("mainClass/assetIndex") }
        let versions = game.deletingLastPathComponent().appendingPathComponent("versions")
        try QuickSnapshotManager.requireDirectory(versions)
        let client = versions.appendingPathComponent("client.jar")
        let assets = cache.appendingPathComponent("assets")
        let index = assets.appendingPathComponent("indexes").appendingPathComponent(try Self.safe(id) + ".json")
        var jobs = [Job(file: manifest.downloads.client, target: client), Job(file: manifest.assetIndex, target: index)]
        var jars = [URL]()
        var seen = [String: String]()
        for lib in manifest.libraries where lib.needed {
            guard let file = lib.downloads.artifact else { continue }
            guard let name = file.path, name.hasSuffix(".jar") else { throw Failure.invalid(lib.name) }
            let path = try Self.safe(name)
            if let previous = seen[path] {
                guard previous == file.sha1 else { throw Failure.invalid(path) }
                continue
            }
            seen[path] = file.sha1
            let target = cache.appendingPathComponent("libraries").appendingPathComponent(path)
            jobs.append(Job(file: file, target: target))
            jars.append(target)
        }
        var config: URL?
        if let log = manifest.logging?.client {
            let dest = versions.appendingPathComponent("log4j.xml")
            jobs.append(Job(file: log.file, target: dest))
            config = dest
        }
        try await batch(jobs, title: "Клиент и библиотеки", progress: progress)
        let objects = try JSONDecoder().decode(AssetIndex.self, from: Data(contentsOf: index)).objects
        var unique = Set<String>()
        var resources = [Job]()
        for item in objects.values where unique.insert(item.hash).inserted {
            guard Self.validHash(item.hash) else { throw Failure.invalid("asset hash") }
            let path = "\(item.hash.prefix(2))/\(item.hash)"
            let url = URL(string: "https://resources.download.minecraft.net/" + path)!
            let file = MinecraftManifest.File(url: url, size: item.size, sha1: item.hash, path: nil, id: nil)
            resources.append(Job(file: file, target: assets.appendingPathComponent("objects/" + path)))
        }
        try await batch(resources, title: "Ресурсы", progress: progress)
        return Installation(manifest: manifest, game: game, assets: assets, libraries: jars, client: client, logConfig: config)
    }
}
