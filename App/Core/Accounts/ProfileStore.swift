import Foundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

// An OAuth implementation owns its tokens. Local storage never receives credentials.
protocol MicrosoftOAuthProvider: Sendable {
    func signIn() async throws -> (minecraftID: UUID, name: String)
    func signOut() async throws
}

struct LocalProfile: Codable, Identifiable, Equatable, Sendable {
    let name: String
    var skin: Data?
    var cape: Data?
    var id: UUID { Self.offlineID(name) }

    static func offlineID(_ name: String) -> UUID {
        var b = Array(Insecure.MD5.hash(data: Data("OfflinePlayer:\(name)".utf8)))
        b[6] = (b[6] & 0x0f) | 0x30
        b[8] = (b[8] & 0x3f) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                           b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}

actor ProfileStore {
    enum Failure: Error { case invalidName, duplicate, missing, invalidPNG, invalidSelection }
    enum Texture { case skin, cape }
    private struct State: Codable {
        var profiles: [LocalProfile] = []
        var active: UUID?
    }
    private let file: URL

    init(root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        file = root.appendingPathComponent("profiles.json")
    }

    private func load() throws -> State {
        guard FileManager.default.fileExists(atPath: file.path) else { return State() }
        let state = try JSONDecoder().decode(State.self, from: Data(contentsOf: file))
        let valid = state.profiles.isEmpty
            ? state.active == nil
            : state.profiles.contains(where: { $0.id == state.active })
        guard valid else { throw Failure.invalidSelection }
        return state
    }

    private func save(_ state: State) throws {
        try JSONEncoder().encode(state).write(to: file, options: .atomic)
    }

    func list() throws -> [LocalProfile] { try load().profiles }

    func active() throws -> LocalProfile? {
        let state = try load()
        return state.profiles.first { $0.id == state.active }
    }

    @discardableResult
    func create(_ name: String) throws -> LocalProfile {
        guard (3...16).contains(name.utf8.count),
              name.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 95 }) else { throw Failure.invalidName }
        var state = try load()
        guard !state.profiles.contains(where: { $0.name.lowercased() == name.lowercased() })
        else { throw Failure.duplicate }
        let profile = LocalProfile(name: name)
        state.profiles.append(profile)
        if state.active == nil { state.active = profile.id }
        try save(state)
        return profile
    }

    func select(_ id: UUID) throws {
        var state = try load()
        guard state.profiles.contains(where: { $0.id == id }) else { throw Failure.missing }
        state.active = id
        try save(state)
    }

    func remove(_ id: UUID) throws {
        var state = try load()
        guard let index = state.profiles.firstIndex(where: { $0.id == id }) else { throw Failure.missing }
        state.profiles.remove(at: index)
        if state.active == id { state.active = state.profiles.first?.id }
        try save(state)
    }

    func setTexture(_ kind: Texture, png: Data?, for id: UUID) throws {
        var state = try load()
        guard let index = state.profiles.firstIndex(where: { $0.id == id }) else { throw Failure.missing }
        if let png {
            guard png.count <= 2_097_152,
                  let source = CGImageSourceCreateWithData(png as CFData, nil),
                  CGImageSourceGetType(source) as String? == UTType.png.identifier,
                  CGImageSourceGetCount(source) == 1,
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
                  let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
                  width == 64, height == 32 || (kind == .skin && height == 64),
                  CGImageSourceCreateImageAtIndex(source, 0, nil) != nil,
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
            else { throw Failure.invalidPNG }
        }
        switch kind {
        case .skin: state.profiles[index].skin = png
        case .cape: state.profiles[index].cape = png
        }
        try save(state)
    }
}
