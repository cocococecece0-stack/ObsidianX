import Foundation
import CryptoKit

struct QuickSnapshot: Codable, Identifiable, Sendable {
    enum Reason: String, Codable, Sendable { case manual, loaderChange, modUpdate, beforeRestore }
    let id: UUID
    let instance: UUID
    let created: Date
    let reason: Reason
    let loader: Loader
    let version: String
    fileprivate let inventory: [String: String]
}

// All calls run inside InstanceStore, without suspension between capture and mutation.
struct QuickSnapshotManager {
    enum Failure: Error { case unsafeEntry, damaged, conflict, changedDuringCopy }
    enum Policy: Sendable { case rejectConflicts, replaceWithBackup }
    private let fm = FileManager.default
    private let folders = ["saves", "config"]
    let instance: GameInstance
    let game: URL
    let root: URL

    init(instance: GameInstance, directory: URL) throws {
        self.instance = instance
        game = directory.appendingPathComponent("game")
        root = directory.appendingPathComponent("snapshots")
        try Self.requireDirectory(game)
        try Self.requireDirectory(root)
        try recover()
    }

    static func requireDirectory(_ url: URL) throws {
        let type = try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        guard type == .typeDirectory else { throw Failure.unsafeEntry }
    }

    private func inventory(_ directory: URL) throws -> [String: String] {
        var result = [String: String]()
        func scan(_ item: URL, _ path: String) throws {
            let attrs = try fm.attributesOfItem(atPath: item.path)
            guard let type = attrs[.type] as? FileAttributeType else { throw Failure.unsafeEntry }
            switch type {
            case .typeDirectory:
                result[path] = "directory"
                for name in try fm.contentsOfDirectory(atPath: item.path) {
                    try scan(item.appendingPathComponent(name), path + "/" + name)
                }
            case .typeRegular:
                let file = try FileHandle(forReadingFrom: item)
                defer { try? file.close() }
                var hash = SHA256()
                while let block = try file.read(upToCount: 1_048_576), !block.isEmpty {
                    hash.update(data: block)
                }
                result[path] = Data(hash.finalize()).base64EncodedString()
            default: throw Failure.unsafeEntry
            }
        }
        for name in folders {
            let folder = directory.appendingPathComponent(name)
            try Self.requireDirectory(folder)
            try scan(folder, name)
        }
        return result
    }

    private func copy(_ from: URL, to: URL, expected: [String: String]) throws {
        for name in folders {
            try fm.copyItem(at: from.appendingPathComponent(name), to: to.appendingPathComponent(name))
        }
        guard try inventory(to) == expected else { throw Failure.changedDuringCopy }
    }

    func capture(_ reason: QuickSnapshot.Reason) throws -> QuickSnapshot {
        let id = UUID()
        let staging = root.appendingPathComponent(".partial-" + id.uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        let files = try inventory(game)
        try copy(game, to: staging, expected: files)
        let record = QuickSnapshot(id: id, instance: instance.id, created: Date(), reason: reason,
                                   loader: instance.loader, version: instance.version, inventory: files)
        try JSONEncoder().encode(record).write(to: staging.appendingPathComponent("snapshot.json"), options: .atomic)
        try fm.moveItem(at: staging, to: root.appendingPathComponent(id.uuidString))
        return record
    }

    private func read(_ id: UUID) throws -> QuickSnapshot {
        let folder = root.appendingPathComponent(id.uuidString)
        try Self.requireDirectory(folder)
        let file = folder.appendingPathComponent("snapshot.json")
        let record = try JSONDecoder().decode(QuickSnapshot.self, from: Data(contentsOf: file))
        guard record.instance == instance.id, record.id == id else { throw Failure.damaged }
        return record
    }

    func list() throws -> [QuickSnapshot] {
        try fm.contentsOfDirectory(atPath: root.path).compactMap { UUID(uuidString: $0) }
            .map { try read($0) }.sorted { $0.created > $1.created }
    }

    private var transaction: URL { root.appendingPathComponent(".restore") }

    // Until the commit rename, an old directory always takes precedence on restart.
    private func recover() throws {
        let work = transaction
        guard fm.fileExists(atPath: work.path) else { return }
        try Self.requireDirectory(work)
        for name in folders {
            let old = work.appendingPathComponent("old-" + name)
            guard fm.fileExists(atPath: old.path) else { continue }
            try Self.requireDirectory(old)
            let live = game.appendingPathComponent(name)
            if fm.fileExists(atPath: live.path) {
                try fm.moveItem(at: live, to: work.appendingPathComponent(UUID().uuidString))
            }
            try fm.moveItem(at: old, to: live)
        }
        try fm.removeItem(at: work)
    }

    func restore(_ id: UUID, policy: Policy) throws -> QuickSnapshot? {
        let record = try read(id)
        let source = root.appendingPathComponent(id.uuidString)
        guard try inventory(source) == record.inventory else { throw Failure.damaged }
        let current = try inventory(game)
        if current == record.inventory { return nil }
        let occupied = current.count > folders.count
        if occupied && policy == .rejectConflicts { throw Failure.conflict }
        let backup = occupied ? try capture(.beforeRestore) : nil
        let work = transaction
        try fm.createDirectory(at: work, withIntermediateDirectories: false)
        do {
            try copy(source, to: work, expected: record.inventory)
            guard try inventory(game) == current else { throw Failure.changedDuringCopy }
            for name in folders {
                let live = game.appendingPathComponent(name)
                try fm.moveItem(at: live, to: work.appendingPathComponent("old-" + name))
                try fm.moveItem(at: work.appendingPathComponent(name), to: live)
            }
            let committed = root.appendingPathComponent(".done-" + UUID().uuidString)
            try fm.moveItem(at: work, to: committed)
            try? fm.removeItem(at: committed)
            return backup
        } catch {
            try recover()
            throw error
        }
    }
}
