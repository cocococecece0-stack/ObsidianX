import Foundation
import Darwin

enum LauncherRoute: String, Identifiable, CaseIterable {
    case play = "Play"
    case instances = "Instances & Versions"
    case mods = "Mods & Packs"
    case servers = "Servers"
    case controls = "Controls & Layout"
    case worlds = "Saves & Worlds"
    case theme = "Custom Theme"
    case settings = "Settings"
    var id: Self { self }
    var icon: String {
        switch self {
        case .play: return "play.fill"
        case .instances: return "square.3.layers.3d"
        case .mods: return "puzzlepiece.fill"
        case .servers: return "network"
        case .controls: return "gamecontroller.fill"
        case .worlds: return "folder.fill"
        case .theme: return "paintbrush.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum InputPreset: String, CaseIterable {
    case fast = "Quick", classic = "Classic", large = "Large"
    var symbol: String {
        switch self {
        case .fast: return "bolt.fill"
        case .classic: return "dpad.fill"
        case .large: return "plus.magnifyingglass"
        }
    }
}

struct GameInstance: Identifiable, Codable, Equatable {
    var id: String { name }
    let name, version: String
    var loader: String {
        let key = version.lowercased()
        if key.contains("neoforge") { return "NeoForge" }
        if key.contains("forge") { return "Forge" }
        if key.contains("fabric-loader") { return "Fabric" }
        if key.contains("quilt-loader") { return "Quilt" }
        return "Vanilla"
    }
    var symbol: String { loader == "Fabric" ? "scroll.fill" : "cube.fill" }
    var release: String {
        if loader == "Fabric" || loader == "Quilt" { return String(version.split(separator:"-").last ?? "") }
        if loader == "Forge" { return String(version.prefix(while: { $0 != "-" })) }
        if loader == "NeoForge" {
            let n = version.dropFirst(9).split(separator:".")
            if n.count >= 2 { return "1."+String(n[0])+(n[1] == "0" ? "" : "."+String(n[1])) }
        }
        return version
    }
}

struct DirectServer: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    let address: String
    var modes: [String]?
    var offline: Bool?
    var favorite: Bool
    var lastPlayed: Date?

    init?(name: String, address: String, favorite: Bool = true) {
        let value = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.valid(value) else { return nil }
        self.id = UUID()
        self.name = name
        self.address = value
        self.favorite = favorite
    }

    static func valid(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 259,
              value.utf8.allSatisfy({ (33...126).contains($0) }) else { return false }
        let suffix: String
        if value.hasPrefix("["), let end = value.firstIndex(of: "]") {
            var ip = in6_addr()
            let literal = String(value[value.index(after: value.startIndex)..<end])
            guard inet_pton(AF_INET6, literal, &ip) == 1 else { return false }
            suffix = String(value[value.index(after: end)...])
        } else {
            let host = String(value.prefix { $0 != ":" })
            guard !host.isEmpty, host.count <= 253 else { return false }
            if host.allSatisfy({ $0.isNumber || $0 == "." }) {
                var ip = in_addr()
                guard inet_pton(AF_INET, host, &ip) == 1 else { return false }
            } else {
                for label in host.split(separator: ".", omittingEmptySubsequences: false) {
                    guard (1...63).contains(label.count), label.first != "-", label.last != "-",
                          label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return false }
                }
            }
            suffix = String(value.dropFirst(host.count))
        }
        if suffix.isEmpty { return true }
        let port = suffix.dropFirst()
        return suffix.first == ":" && port.count <= 5 && port.allSatisfy(\.isNumber) && (UInt16(port) ?? 0) > 0
    }
}

struct InstalledMod: Identifiable, Codable, Equatable {
    var id: String { filename }
    let filename: String
    var enabled: Bool
}

// Reuse StudioPad's IDs, codec, groups and native key mapping.
typealias ControlButtonModel = StudioPad

struct LauncherConfiguration: Codable, Equatable {
    var java = "0"
    var arguments = ""
    var renderer = "auto"
    var automaticMemory = true
    var memoryMiB = 1024
    var fpsOverlay = true
    var consoleLogs = false
}

// Compatibility for existing Home, Studio, Library, Settings and the hosting bridge.
typealias LauncherModel = LauncherViewModel
