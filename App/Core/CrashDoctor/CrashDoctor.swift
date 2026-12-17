import Foundation
import CryptoKit

struct CrashDoctor {
    enum Cause: String, Sendable {
        case memory = "Не хватает памяти процессу"
        case heap = "Переполнена куча Java"
        case conflict = "Конфликт модов"
        case dependency = "Не хватает зависимости"
        case java = "Несовместимая версия Java"
        case graphics = "Ошибка графического драйвера"
        case jit = "JIT недоступен"
    }

    struct Finding: Equatable, Sendable {
        let cause: Cause
        let source: String
        let digest: String
        let jar: String?
        var explanation: String {
            switch cause {
            case .memory: return "Уменьшите Xmx, чтобы оставить больше памяти для нативных библиотек."
            case .heap: return "Проверьте тяжёлые моды и ручной лимит Xmx. Уменьшение кучи может усилить сбой."
            case .conflict, .dependency:
                if let jar { return "Сохранить снимок и отключить \(jar). Сам JAR останется в mods." }
                return "Проверьте версии модов и зависимости. Однозначно определить виновный JAR не удалось."
            case .java: return "Сверьте версию Java с требованиями клиента, загрузчика и модов."
            case .graphics: return "Для следующего запуска можно сменить графический драйвер."
            case .jit: return "Проверьте подпись и подключение отладчика."
            }
        }
    }

    static func diagnose(_ text: String, source: String = "latest.log", mods: [String] = []) -> Finding? {
        let lower = text.lowercased()
        func contains(_ keys: [String]) -> Bool { keys.contains { lower.contains($0) } }
        let cause: Cause
        if contains(["unsupportedclassversionerror", "unsupported class file major version",
                     "requires java ", "compiled by a more recent version", "incompatible java"]) { cause = .java }
        else if contains(["java heap space", "gc overhead limit exceeded", "requested array size exceeds"]) { cause = .heap }
        else if contains(["outofmemoryerror", "out of memory", "native memory allocation", "jetsam",
                          "cannot allocate memory", "insufficient memory for the java runtime"]) ||
                    lower.range(of: #"\boom\b"#, options: .regularExpression) != nil { cause = .memory }
        else if contains(["jit unavailable", "jit not enabled", "jit is not enabled", "jit disabled",
                          "jit is not available", "jit is unavailable", "jit required", "no jit",
                          "jit is disabled", "failed to enable jit", "map_jit failed", "jit not available"]) { cause = .jit }
        else if contains(["missing dependency", "missing dependencies", "missing or unsupported mandatory dependencies",
                          "which is missing", "is not installed", "requires mod", "missing mandatory dependencies"]) { cause = .dependency }
        else if contains(["incompatible mods", "incompatible mod set", "mod resolution encountered",
                          "duplicate mods", "duplicate mod", "conflicts with", "modresolutionexception",
                          "mod conflict", "incompatible with mod"]) { cause = .conflict }
        else if contains(["egl_bad_", "egl_not_initialized", "failed to create egl", "eglinitialize failed",
                          "glfw error 65542", "glfw error 65543", "failed to create window", "gl_invalid_",
                          "failed to create opengl", "opengl error", "egl error", "gl4es error", "gl4es failed",
                          "could not create gl context", "egl_context_lost", "gl4es: error"]) { cause = .graphics }
        else { return nil }

        var suspect: String?
        if cause == .conflict || cause == .dependency {
            // Never turn a path from an untrusted log into an operation on disk.
            let lines = lower.split(separator: "\n").filter { line in
                ["conflict", "incompatible", "missing", "requires", "duplicate", "caused by", "mod file:"]
                    .contains { line.contains($0) }
            }
            let names = mods.filter { name in
                guard safeJar(name) else { return false }
                let pattern = #"(?<![a-z0-9_.+-])"# + NSRegularExpression.escapedPattern(for: name.lowercased()) + #"(?![a-z0-9_.+-])"#
                return lines.contains { $0.range(of: pattern, options: .regularExpression) != nil }
            }
            let listed = lines.flatMap { line in
                line.split { !$0.isLetter && !$0.isNumber && !"._+-".contains($0) }
                    .filter { $0.hasSuffix(".jar") }
            }
            if names.count == 1 && Set(listed).count == 1 { suspect = names.first }
        }
        return Finding(cause: cause, source: source,
                       digest: Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString(), jar: suspect)
    }

    static func safeJar(_ name: String) -> Bool {
        name.hasSuffix(".jar") && !name.hasPrefix(".") &&
        name.allSatisfy { $0.isLetter || $0.isNumber || "._+-".contains($0) }
    }

    static func lowerLimit(_ current: Int) -> Int? {
        guard current > 512 else { return nil }
        return max(512, current * 3 / 4 / 64 * 64)
    }

    static func scan(_ game: URL) throws -> Finding? {
        let fm = FileManager.default
        let mods = game.appendingPathComponent("mods")
        try QuickSnapshotManager.requireDirectory(mods)
        let names = try fm.contentsOfDirectory(atPath: mods.path)
        var candidates: [(URL, Date)] = []
        for dir in ["logs", "crash-reports"] {
            let folder = game.appendingPathComponent(dir)
            guard fm.fileExists(atPath: folder.path) else { continue }
            try QuickSnapshotManager.requireDirectory(folder)
            for name in try fm.contentsOfDirectory(atPath: folder.path) {
                guard dir == "logs" ? ["latest.log", "obsidian-jvm.log"].contains(name) : name.hasSuffix(".txt")
                else { continue }
                let url = folder.appendingPathComponent(name)
                let attrs = try fm.attributesOfItem(atPath: url.path)
                guard attrs[.type] as? FileAttributeType == .typeRegular else { continue }
                candidates.append((url, attrs[.modificationDate] as? Date ?? .distantPast))
            }
        }
        for (url, _) in candidates.sorted(by: { $0.1 > $1.1 }).prefix(8) {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let length = try handle.seekToEnd()
            let half: UInt64 = 524288
            try handle.seek(toOffset: 0)
            var bytes = try handle.read(upToCount: Int(half)) ?? Data()
            if length > half {
                try handle.seek(toOffset: max(half, length - half))
                bytes.append(10)
                bytes.append(try handle.read(upToCount: Int(half)) ?? Data())
            }
            if let issue = diagnose(String(decoding: bytes, as: UTF8.self), source: url.lastPathComponent, mods: names) {
                return issue
            }
        }
        return nil
    }
}
