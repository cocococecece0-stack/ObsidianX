import Foundation
import CryptoKit

actor JavaRuntimeStore {
    enum Source: Sendable {
        case bundledHome(URL)
        case verifiedArchive(URL)
    }

    enum Failure: Error {
        case incompleteBundle, invalidResponse, digestMismatch
    }

    private var pending: [JavaMajor: Task<Source, Error>] = [:]
    private let cacheRoot: URL?
    private let bundleRoot: URL

    init(cacheRoot: URL? = nil, bundleRoot: URL = Bundle.main.bundleURL) {
        self.cacheRoot = cacheRoot
        self.bundleRoot = bundleRoot
    }

    func resolve(_ major: JavaMajor) async throws -> Source {
        if major == .twentyOne {
            let home = bundleRoot.appendingPathComponent("java_runtimes/java-21-openjdk")
            for file in ["release", "lib/modules", "lib/server/libjvm.dylib", "lib/libjli.dylib"] {
                guard FileManager.default.isReadableFile(atPath: home.appendingPathComponent(file).path)
                else { throw Failure.incompleteBundle }
            }
            return .bundledHome(home)
        }
        if let task = pending[major] { return try await task.value }
        let task = Task { try await self.archive(major) }
        pending[major] = task
        defer { pending[major] = nil }
        return try await task.value
    }

    private func location(_ major: JavaMajor) throws -> (URL, String) {
        guard major != .twentyOne else { throw Failure.incompleteBundle }
        let digest = major == .eight
            ? "d39b627dfd96ef0224da3f36641c127da875c801a06ad4beceef02bd38807c59"
            : "75e19f724afb6ffc86635fcbccc43e1e8b7345f0794261c745b16678561fe76f"
        let fm = FileManager.default
        let root = try cacheRoot ?? fm.url(for: .cachesDirectory, in: .userDomainMask,
                                          appropriateFor: nil, create: true)
        let cache = root.appendingPathComponent("JavaArchives", isDirectory: true)
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        let target = cache.appendingPathComponent("\(digest).zip")
        return (target, digest)
    }

    func cachedArchive(_ major: JavaMajor) throws -> URL? {
        let (target, digest) = try location(major)
        guard FileManager.default.fileExists(atPath: target.path) else { return nil }
        if try Self.sha256(target) == digest { return target }
        try FileManager.default.removeItem(at: target)
        return nil
    }

    private func archive(_ major: JavaMajor) async throws -> Source {
        if let target = try cachedArchive(major) { return .verifiedArchive(target) }
        let (target, digest) = try location(major)
        let fm = FileManager.default
        let name = "jre\(major.rawValue)-ios-aarch64.zip"
        let url = URL(string: "https://assets.angelauramc.dev/openjdk/ios-arm64/")!.appendingPathComponent(name)
        let (file, response) = try await URLSession.shared.download(from: url)
        defer { try? fm.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme == "https" else { throw Failure.invalidResponse }
        guard try Self.sha256(file) == digest else { throw Failure.digestMismatch }
        try fm.moveItem(at: file, to: target)
        return .verifiedArchive(target)
    }

    private static func sha256(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let data = try file.read(upToCount: 1_048_576), !data.isEmpty {
            hash.update(data: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
