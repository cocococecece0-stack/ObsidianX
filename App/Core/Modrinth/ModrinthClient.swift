import Foundation
import CryptoKit

struct ModHit: Decodable, Identifiable, Sendable {
    let project_id: String
    let title: String
    let description: String
    let author: String
    let downloads: Int
    let icon_url: URL?
    var id: String { project_id }
}

struct ModFile: Sendable {
    let project: String
    let bytes: Data
    var filename: String { "modrinth-\(project).jar" }
}

struct ModrinthClient: Sendable {
    enum Failure: LocalizedError {
        case vanilla, missing(String), invalidFile, response(Int), changed
        var errorDescription: String? {
            switch self {
            case .vanilla: return "Для модов нужен загрузчик. Выберите его в библиотеке."
            case .missing(let id): return "Нет совместимого стабильного JAR для \(id)."
            case .invalidFile: return "Файл не прошёл проверку источника, размера или SHA-512."
            case .response(let code): return "Modrinth вернул HTTP \(code). Повторите запрос позже."
            case .changed: return "Инстанс изменился во время загрузки. Повторите поиск."
            }
        }
    }
    private struct Search: Decodable { let hits: [ModHit] }
    struct Release: Decodable {
        struct File: Decodable {
            let hashes: [String: String]
            let url: URL
            let filename: String
            let primary: Bool
            let size: Int
        }
        let project_id: String
        let version_type: String
        let game_versions: [String]
        let loaders: [String]
        let files: [File]
    }

    static let pack = [("AANobbMI", "Sodium"), ("gvQqBUqZ", "Lithium"), ("uXXizFIs", "FerriteCore")]
    private let agent = "ObsidianX/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev") (github.com/cocococecece0-stack/ObsidianX)"
    private func json<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    func searchURL(_ query: String, instance: GameInstance, offset: Int) throws -> URL {
        guard instance.loader != .vanilla else { throw Failure.vanilla }
        let filters = [["project_type:mod"], ["versions:" + instance.version],
                       ["categories:" + instance.loader.rawValue], ["client_side!=unsupported"]]
        var url = URLComponents(string: "https://api.modrinth.com/v2/search")!
        url.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "facets", value: try json(filters)),
            URLQueryItem(name: "limit", value: "20"),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        guard let endpoint = url.url else { throw URLError(.badURL) }
        return endpoint
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        var request = URLRequest(url: url)
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == "api.modrinth.com", http.url?.scheme == "https"
        else { throw Failure.response((response as? HTTPURLResponse)?.statusCode ?? 0) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func search(_ query: String, instance: GameInstance, offset: Int = 0) async throws -> [ModHit] {
        let result: Search = try await get(searchURL(query, instance: instance, offset: offset))
        return result.hits
    }

    static func verify(_ data: Data, file: Release.File) throws {
        guard data.count == file.size, data.starts(with: [80,75,3,4]),
              SHA512.hash(data: data).map({ String(format: "%02x", $0) }).joined() == file.hashes["sha512"]
        else { throw Failure.invalidFile }
    }

    func download(_ id: String, for instance: GameInstance,
                  progress: @escaping @Sendable (Double) -> Void) async throws -> ModFile {
        guard instance.loader != .vanilla else { throw Failure.vanilla }
        guard !id.isEmpty, id.utf8.count <= 64, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
        else { throw Failure.invalidFile }
        let loader = instance.loader.rawValue
        var url = URLComponents(string: "https://api.modrinth.com/v2/project/\(id)/version")!
        url.queryItems = [URLQueryItem(name: "loaders", value: try json([loader])),
                          URLQueryItem(name: "game_versions", value: try json([instance.version]))]
        guard let endpoint = url.url else { throw URLError(.badURL) }
        let versions: [Release] = try await get(endpoint)
        guard let release = versions.first(where: {
            $0.project_id == id && $0.version_type == "release" &&
            $0.game_versions.contains(instance.version) && $0.loaders.contains(loader)
        }), let file = release.files.first(where: { $0.primary && $0.filename.lowercased().hasSuffix(".jar") })
        else { throw Failure.missing(id) }
        guard file.url.scheme == "https", file.url.host == "cdn.modrinth.com",
              (1...134_217_728).contains(file.size) else { throw Failure.invalidFile }
        var request = URLRequest(url: file.url)
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        let data = try await Transfer.read(request, limit: file.size, progress: progress)
        try Self.verify(data, file: file)
        return ModFile(project: id, bytes: data)
    }
}

// URLSession owns the temporary file. Report only real byte counts.
final class Transfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress: @Sendable (Double) -> Void
    private let limit: Int
    private init(limit: Int, progress: @escaping @Sendable (Double) -> Void) {
        self.limit = limit
        self.progress = progress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // The async download API delivers the file URL to read(_:limit:progress:).
        progress(1)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite total: Int64) {
        if totalBytesWritten > Int64(limit) { downloadTask.cancel(); return }
        if total > 0 { progress(min(1, Double(totalBytesWritten) / Double(total))) }
    }

    static func read(_ request: URLRequest, limit: Int,
                     progress: @escaping @Sendable (Double) -> Void) async throws -> Data {
        let delegate = Transfer(limit: limit, progress: progress)
        let (url, response) = try await URLSession.shared.download(for: request, delegate: delegate)
        defer { try? FileManager.default.removeItem(at: url) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == request.url?.host, http.url?.scheme == "https",
              let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit
        else { throw URLError(.badServerResponse) }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }
}
