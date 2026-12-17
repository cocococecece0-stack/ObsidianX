import Foundation
import CryptoKit

struct VersionMetadata: Decodable, Sendable {
    struct Requirement: Decodable, Sendable { let majorVersion: Int }
    let id: String
    let javaVersion: Requirement?

    func requiredJava() throws -> JavaMajor {
        guard let major = javaVersion?.majorVersion else { throw VersionManager.Failure.missingRequirement }
        switch major {
        case 8: return .eight
        case 16, 17: return .seventeen // 1.17.x requested Java 16; 17 is the next available runtime.
        case 21: return .twentyOne
        default: throw VersionManager.Failure.unsupportedJava(major)
        }
    }
}

struct VersionDocument: Sendable {
    let metadata: VersionMetadata
    let data: Data
    let sha1: String

    init(data: Data, id: String, sha1: String) throws {
        // Mojang publishes SHA-1 for these documents. Trust only the HTTPS catalog.
        let actual = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard actual == sha1 else { throw VersionManager.Failure.digestMismatch }
        metadata = try JSONDecoder().decode(VersionMetadata.self, from: data)
        guard metadata.id == id else { throw VersionManager.Failure.wrongVersion }
        self.data = data
        self.sha1 = sha1
    }
}

actor VersionManager {
    enum Failure: Error {
        case invalidResponse, missingRequirement, unsupportedJava(Int), digestMismatch, wrongVersion, unavailable
    }
    struct Entry: Codable, Identifiable, Sendable {
        let id: String
        let type: String
        let url: URL
        let sha1: String
    }
    private struct Manifest: Codable { let versions: [Entry] }
    private let cache: URL
    private let session: URLSession
    private let catalogURL = URL(string: "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json")!

    init(root: URL, session: URLSession = .shared) throws {
        cache = root.appendingPathComponent("manifest.json")
        self.session = session
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func fetch(_ url: URL) async throws -> Data {
        guard url.scheme == "https", url.host == catalogURL.host else { throw Failure.invalidResponse }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme == "https", http.url?.host == catalogURL.host,
              data.count <= 8_388_608 else { throw Failure.invalidResponse }
        return data
    }

    func versions(refresh: Bool = false, offline: Bool = false) async throws -> [Entry] {
        if offline || (!refresh && FileManager.default.fileExists(atPath: cache.path)) {
            return try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: cache)).versions
        }
        let data = try await fetch(catalogURL)
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard !manifest.versions.isEmpty else { throw Failure.invalidResponse }
        try data.write(to: cache, options: .atomic)
        return manifest.versions
    }

    func download(_ id: String, progress: (@Sendable (Double) -> Void)? = nil) async throws -> VersionDocument {
        let catalog = try await versions()
        guard let entry = catalog.first(where: { $0.id == id }) else { throw Failure.unavailable }
        guard entry.url.scheme == "https", entry.url.host == catalogURL.host else { throw Failure.invalidResponse }
        let bytes: Data
        if let progress {
            bytes = try await Transfer.read(URLRequest(url: entry.url), limit: 8_388_608, progress: progress)
        } else { bytes = try await fetch(entry.url) }
        return try VersionDocument(data: bytes, id: id, sha1: entry.sha1)
    }
}

enum RuntimeSelection: Sendable {
    case ready(JavaMajor, home: URL)
    case requiresInstallation(JavaMajor, archive: URL)
    case requiresDownload(JavaMajor)
}

extension JavaRuntimeStore {
    func select(for metadata: VersionMetadata, allowDownload: Bool = false) async throws -> RuntimeSelection {
        let major = try metadata.requiredJava()
        if major != .twentyOne && !allowDownload {
            guard let url = try cachedArchive(major) else { return .requiresDownload(major) }
            return .requiresInstallation(major, archive: url)
        }
        switch try await resolve(major) {
        case .bundledHome(let url): return .ready(major, home: url)
        case .verifiedArchive(let url): return .requiresInstallation(major, archive: url)
        }
    }
}
