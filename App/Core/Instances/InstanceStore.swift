import Foundation

enum Loader: String, Codable, CaseIterable, Sendable {
    case vanilla, fabric, forge, neoForge = "neoforge", quilt
}

struct GameInstance: Codable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let version: String
    let versionDigest: String
    var loader: Loader
    var loaderVersion: String?
}

actor InstanceStore {
    enum Failure: Error { case invalidInput, busy, wrongIdentity }
    private let root: URL
    private let fm = FileManager.default
    private var sessions: [UUID: UUID] = [:]

    init(root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func directory(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString) }

    private func save(_ instance: GameInstance, at path: URL) throws {
        try JSONEncoder().encode(instance).write(to: path.appendingPathComponent("instance.json"), options: .atomic)
    }

    private func read(_ id: UUID) throws -> GameInstance {
        let path = directory(id)
        try QuickSnapshotManager.requireDirectory(path)
        let data = try Data(contentsOf: path.appendingPathComponent("instance.json"))
        let instance = try JSONDecoder().decode(GameInstance.self, from: data)
        guard instance.id == id else { throw Failure.wrongIdentity }
        return instance
    }

    private func manager(_ id: UUID) throws -> QuickSnapshotManager {
        guard sessions[id] == nil else { throw Failure.busy }
        return try QuickSnapshotManager(instance: read(id), directory: directory(id))
    }

    private func validate(_ loader: Loader, _ version: String?) throws {
        if let version {
            guard loader != .vanilla, !version.isEmpty, version.count <= 128,
                  version.allSatisfy({ $0.isLetter || $0.isNumber || ".-_+".contains($0) })
            else { throw Failure.invalidInput }
        }
    }

    func create(name: String, version: VersionDocument, loader: Loader = .vanilla,
                loaderVersion: String? = nil) throws -> GameInstance {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 80 else { throw Failure.invalidInput }
        try validate(loader, loaderVersion)
        _ = try version.metadata.requiredJava()
        let instance = GameInstance(id: UUID(), name: trimmed, version: version.metadata.id,
                                    versionDigest: version.sha1, loader: loader, loaderVersion: loaderVersion)
        let temp = root.appendingPathComponent(".new-" + instance.id.uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: temp) }
        for folder in ["versions", "game/mods", "game/config", "game/saves", "snapshots"] {
            try fm.createDirectory(at: temp.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try version.data.write(to: temp.appendingPathComponent("versions/version.json"), options: .atomic)
        try save(instance, at: temp)
        try fm.moveItem(at: temp, to: directory(instance.id))
        return instance
    }

    func list() throws -> [GameInstance] {
        try fm.contentsOfDirectory(atPath: root.path).compactMap { UUID(uuidString: $0) }
            .map { try read($0) }.sorted { $0.name < $1.name }
    }

    func manifest(_ id: UUID) throws -> MinecraftManifest {
        let instance = try read(id)
        let folder = directory(id).appendingPathComponent("versions")
        try QuickSnapshotManager.requireDirectory(folder)
        let doc = try VersionDocument(data: Data(contentsOf: folder.appendingPathComponent("version.json")),
                                      id: instance.version, sha1: instance.versionDigest)
        return try JSONDecoder().decode(MinecraftManifest.self, from: doc.data)
    }

    func metadata(_ id: UUID) throws -> VersionMetadata {
        let instance = try read(id)
        let path = directory(id).appendingPathComponent("versions")
        try QuickSnapshotManager.requireDirectory(path)
        return try VersionDocument(data: Data(contentsOf: path.appendingPathComponent("version.json")),
                                   id: instance.version, sha1: instance.versionDigest).metadata
    }

    func beginSession(_ id: UUID) throws -> (token: UUID, game: URL) {
        let storage = try manager(id)
        _ = try metadata(id)
        for name in ["mods", "saves", "config"] {
            try QuickSnapshotManager.requireDirectory(storage.game.appendingPathComponent(name))
        }
        let token = UUID()
        sessions[id] = token
        return (token, storage.game)
    }

    func endSession(_ id: UUID, token: UUID) throws {
        guard sessions[id] == token else { throw Failure.busy }
        sessions[id] = nil
    }

    func snapshot(_ id: UUID) throws -> QuickSnapshot {
        try manager(id).capture(.manual)
    }

    func snapshots(_ id: UUID) throws -> [QuickSnapshot] { try manager(id).list() }

    func diagnose(_ id: UUID) throws -> CrashDoctor.Finding? {
        try CrashDoctor.scan(manager(id).game)
    }

    func disable(_ finding: CrashDoctor.Finding, in id: UUID) throws {
        let storage = try manager(id)
        guard let file = finding.jar, CrashDoctor.safeJar(file),
              try CrashDoctor.scan(storage.game) == finding else { throw Failure.invalidInput }
        let original = storage.game.appendingPathComponent("mods").appendingPathComponent(file)
        let disabled = original.appendingPathExtension("disabled")
        let attrs = try fm.attributesOfItem(atPath: original.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              !fm.fileExists(atPath: disabled.path) else { throw Failure.invalidInput }
        _ = try storage.capture(.modUpdate)
        try fm.moveItem(at: original, to: disabled)
    }

    @discardableResult
    func restore(_ snapshot: UUID, in id: UUID,
                 policy: QuickSnapshotManager.Policy = .rejectConflicts) throws -> QuickSnapshot? {
        try manager(id).restore(snapshot, policy: policy)
    }

    @discardableResult
    func changeLoader(_ id: UUID, to loader: Loader, version: String? = nil) throws -> QuickSnapshot? {
        try validate(loader, version)
        let storage = try manager(id)
        var instance = storage.instance
        guard instance.loader != loader || instance.loaderVersion != version else { return nil }
        let backup = try storage.capture(.loaderChange)
        instance.loader = loader
        instance.loaderVersion = version
        try save(instance, at: directory(id))
        return backup
    }

    // Use a stable filename per mod, independent of the upstream version string.
    func install(_ files: [ModFile], into expected: GameInstance) throws {
        let storage = try manager(expected.id)
        guard storage.instance.loader == expected.loader, expected.loader != .vanilla,
              storage.instance.loaderVersion == expected.loaderVersion,
              storage.instance.versionDigest == expected.versionDigest else { throw ModrinthClient.Failure.changed }
        guard !files.isEmpty, Set(files.map(\.filename)).count == files.count,
              files.allSatisfy({ file in
                  !file.project.isEmpty && file.project.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
                  && file.bytes.starts(with: [80,75,3,4])
              }) else { throw Failure.invalidInput }
        let mods = storage.game.appendingPathComponent("mods")
        try QuickSnapshotManager.requireDirectory(mods)
        _ = try storage.capture(.modUpdate)
        let work = storage.game.appendingPathComponent(".mods-" + UUID().uuidString)
        defer { try? fm.removeItem(at: work) }
        try fm.copyItem(at: mods, to: work)
        for file in files {
            try file.bytes.write(to: work.appendingPathComponent(file.filename), options: .atomic)
        }
        _ = try fm.replaceItemAt(mods, withItemAt: work)
    }

    @discardableResult
    func updateMod(_ id: UUID, filename: String, jar: Data) throws -> QuickSnapshot {
        guard filename.hasSuffix(".jar"), !filename.hasPrefix("."), filename.utf8.count <= 200,
              filename.allSatisfy({ $0.isLetter || $0.isNumber || ".-_+".contains($0) }),
              jar.starts(with: [0x50, 0x4b, 0x03, 0x04]) else { throw Failure.invalidInput }
        let storage = try manager(id)
        let mods = storage.game.appendingPathComponent("mods")
        try QuickSnapshotManager.requireDirectory(mods)
        let backup = try storage.capture(.modUpdate)
        try jar.write(to: mods.appendingPathComponent(filename), options: .atomic)
        return backup
    }
}
