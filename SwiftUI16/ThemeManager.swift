import SwiftUI
import UIKit
import Combine

enum LauncherIcon: String, CaseIterable, Identifiable {
    case original = "ObsidianX", crimson = "Crimson", sunset = "Sunset"
    var id: Self { self }
    var bundleName: String? {
        switch self {
        case .original: return nil
        case .crimson: return "AppIcon-Dark"
        case .sunset: return "AppIcon-Development"
        }
    }
}

enum IconChangeFailure: LocalizedError {
    case unavailable, busy
    var errorDescription: String? {
        switch self {
        case .unavailable: return "iOS или текущая подпись не поддерживает смену иконки."
        case .busy: return "Дождитесь завершения смены иконки."
        }
    }
}

private extension Color {
    init(rgb: Int) {
        self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255,
                  green: Double(rgb >> 8 & 255) / 255,
                  blue: Double(rgb & 255) / 255, opacity: 1)
    }
}

enum ThemePreset: String, CaseIterable, Identifiable {
    case crimson = "Deep Crimson"
    case purple = "Obsidian Purple"
    case amethyst = "Amethyst"
    case velvet = "Velvet Red"
    var id: Self { self }

    var palette: OXPalette {
        switch self {
        case .crimson: return OXPalette(0x21142F, 0xD51B33, 0x8314BE, 0xC17AFF)
        case .purple: return OXPalette(0x1F1938, 0x9438DE, 0x4923BC, 0xB692FF)
        case .amethyst: return OXPalette(0x2D193E, 0xB242AF, 0x7436DB, 0xE5A3FF)
        case .velvet: return OXPalette(0x301524, 0xE32F49, 0x8C104D, 0xFF809C)
        }
    }
}

struct OXPalette {
    let background = Color(rgb: 0x100B1D)
    let ink = Color(rgb: 0x090612)
    let text = Color(rgb: 0xFAF8FF)
    let secondary = Color(rgb: 0xC1B4D2)
    let track = Color(rgb: 0x483B59)
    let avatarColors: [Color] = [.brown.opacity(0.65), .orange.opacity(0.72), .white, .indigo, .brown, .pink]
    let pink = Color(rgb: 0xF15491)
    let colors: [Int]
    let rail, start, end, accent: Color
    var line: Color { text.opacity(0.12) }
    var panel: Color { text.opacity(0.055) }
    var action: LinearGradient {
        LinearGradient(colors: [start, end], startPoint: .leading, endPoint: .trailing)
    }
    var brand: LinearGradient {
        LinearGradient(colors: [accent, pink], startPoint: .leading, endPoint: .trailing)
    }

    fileprivate init(_ rail: Int, _ start: Int, _ end: Int, _ accent: Int) {
        colors = [rail,start,end,accent]
        self.rail = Color(rgb: rail)
        self.start = Color(rgb: start)
        self.end = Color(rgb: end)
        self.accent = Color(rgb: accent)
    }
}

final class ThemeManager: ObservableObject {
    private let defaults: UserDefaults
    static let privacyKey = "ox.streamer"
    private var observer: AnyCancellable?
    @Published private(set) var changingIcon = false
    @Published var streamerMode: Bool {
        didSet {
            if defaults.bool(forKey: Self.privacyKey) != streamerMode {
                defaults.set(streamerMode, forKey: Self.privacyKey)
            }
        }
    }

    @MainActor var icon: LauncherIcon? {
        let name = UIApplication.shared.alternateIconName
        return LauncherIcon.allCases.first { $0.bundleName == name }
    }

    @MainActor func setIcon(_ choice: LauncherIcon) async throws {
        guard !changingIcon else { throw IconChangeFailure.busy }
        guard icon != choice else { return }
        let app = UIApplication.shared
        guard app.supportsAlternateIcons else { throw IconChangeFailure.unavailable }
        changingIcon = true
        defer { changingIcon = false }
        try await app.setAlternateIconName(choice.bundleName)
    }

    func playerLabel(_ name: String) -> String {
        streamerMode ? "Player" : name
    }

    func serverLabel(_ server: DirectServer) -> String {
        streamerMode ? "Server" : server.address
    }

    // Never pass raw authentication data to the view or the support report.
    func diagnosticLabel(_ value: String) -> String {
        guard !streamerMode else { return "Скрыто в режиме стримера" }
        return value.components(separatedBy: .newlines).map { line in
            let secrets = ["token", "authorization", "bearer", "sessionid", "password", "cookie"]
            return secrets.contains(where: { line.localizedCaseInsensitiveContains($0) }) ? "[скрыто]" : line
        }.joined(separator: "\n")
    }
    private static let key = "ObsidianX.home.theme"
    @Published var preset: ThemePreset {
        didSet { custom = nil; defaults.removeObject(forKey: "ox.customTheme"); defaults.set(preset.rawValue, forKey: Self.key) }
    }
    @Published private(set) var custom: OXPalette?
    var palette: OXPalette { custom ?? preset.palette }
    var source: String {
        let names = ["rail","start","end","accent"]
        return "{\n" + zip(names, palette.colors).map { key, value in
            String(format: "\"%@\":\"#%06X\"", key, value)
        }.joined(separator: ",\n") + "\n}"
    }
    func install(_ data: Data) throws {
        guard data.count < 1024 else { throw StorageFailure.invalid }
        let dict = try JSONDecoder().decode([String:String].self, from: data)
        let colors = ["rail","start","end","accent"].compactMap { name -> Int? in
            guard let v = dict[name], v.count == 7, v.first == "#", v.dropFirst().allSatisfy({ $0.isHexDigit }) else { return nil }
            return Int(v.dropFirst(), radix: 16)
        }
        guard colors.count == 4 else { throw StorageFailure.invalid }
        custom = OXPalette(colors[0], colors[1], colors[2], colors[3])
        defaults.set(data, forKey: "ox.customTheme")
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        streamerMode = defaults.bool(forKey: Self.privacyKey)
        preset = ThemePreset(rawValue: defaults.string(forKey: Self.key) ?? "") ?? .crimson
        if let data = defaults.data(forKey: "ox.customTheme") { try? install(data) }
        // Existing @AppStorage switches and the Objective-C HUD use the same key.
        observer = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification, object: defaults)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let value = self.defaults.bool(forKey: Self.privacyKey)
                if self.streamerMode != value { self.streamerMode = value }
            }
    }
}
