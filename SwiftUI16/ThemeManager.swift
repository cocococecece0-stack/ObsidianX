import SwiftUI
import UIKit
import Combine

extension Font {
    static func uiText(_ size:CGFloat, bold:Bool = false) -> Font {
        .system(size:size,weight:bold ? .semibold : .regular,design:.rounded).monospacedDigit()
    }
    static func brandPixel(_ size:CGFloat, bold:Bool = false) -> Font {
        .custom(bold ? "Monocraft-Bold" : "Monocraft", fixedSize:size)
    }
}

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
        case .unavailable: return oxText("This iOS version or signature does not support alternate icons.")
        case .busy: return oxText("Wait for the icon change to finish.")
        }
    }
}

extension Color {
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
    case space = "Deep Space"
    var id: Self { self }

    var palette: OXPalette {
        switch self {
        case .crimson: return OXPalette(0x21142F, 0xD51B33, 0x8314BE, 0xC17AFF)
        case .purple: return OXPalette(0x150F24, 0xE11D48, 0x7C3AED, 0x7C3AED)
        case .amethyst: return OXPalette(0x2D193E, 0xB242AF, 0x7436DB, 0xE5A3FF)
        case .space: return OXPalette(0x0D162A,0x2753C9,0x672BC6,0x479DF9)
        case .velvet: return OXPalette(0x301524, 0xE32F49, 0x8C104D, 0xFF809C)
        }
    }
}

struct OXPalette {
    let background = Color(rgb: 0x0F0B18)
    let ink = Color(rgb: 0x090612)
    let text = Color(rgb: 0xFFFFFF)
    let secondary = Color(rgb: 0x9B92B3)
    let track = Color(rgb: 0x483B59)
    let avatarColors: [Color] = [.brown.opacity(0.65), .orange.opacity(0.72), .white, .indigo, .brown, .pink]
    let pink = Color(rgb: 0xF15491)
    let colors: [Int]
    let rail, start, end, accent: Color
    var line: Color { Color(rgb: 0x352754) }
    var panel: Color { Color(rgb: 0x1B142B).opacity(0.85) }
    var action: LinearGradient {
        LinearGradient(colors: [start, end], startPoint: .leading, endPoint: .trailing)
    }
    var highlight: LinearGradient {
        LinearGradient(colors: [accent,Color(rgb: 0xC026D3)], startPoint:.leading, endPoint:.trailing)
    }
    var brand: LinearGradient {
        LinearGradient(colors: [Color(rgb:0xA78BFA), accent], startPoint: .leading, endPoint: .trailing)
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
        streamerMode ? oxText("Player") : name
    }

    func serverLabel(_ server: DirectServer) -> String {
        streamerMode ? oxText("Server") : server.address
    }

    // Never pass raw authentication data to the view or the support report.
    func diagnosticLabel(_ value: String) -> String {
        guard !streamerMode else { return oxText("Hidden in streamer mode") }
        return value.components(separatedBy: .newlines).map { line in
            let secrets = ["token", "authorization", "bearer", "sessionid", "password", "cookie"]
            return secrets.contains(where: { line.localizedCaseInsensitiveContains($0) }) ? oxText("[hidden]") : line
        }.joined(separator: "\n")
    }
    private static let key = "ObsidianX.home.theme"
    @Published var preset: ThemePreset {
        didSet { custom = nil; defaults.removeObject(forKey: "ox.customTheme"); defaults.set(preset.rawValue, forKey: Self.key); publishPalette() }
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
        publishPalette()
    }

    private func publishPalette() {
        defaults.set(palette.colors, forKey:"ox.palette")
    }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        streamerMode = defaults.bool(forKey: Self.privacyKey)
        preset = ThemePreset(rawValue: defaults.string(forKey: Self.key) ?? "") ?? .purple
        if let data = defaults.data(forKey: "ox.customTheme") { try? install(data) }
        publishPalette()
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

func oxText(_ key:String, _ value:String? = nil) -> String {
    let code = UserDefaults.standard.string(forKey:"ox.ui.language") ?? ""
    var bundle = Bundle.main
    if ["en","ru","uk"].contains(code),let path = bundle.path(forResource:code,ofType:"lproj") {
        bundle = Bundle(path:path) ?? bundle
    }
    let message = bundle.localizedString(forKey:key,value:key,table:"OXPlay")
    guard let value else { return message }
    return message.replacingOccurrences(of:"%@",with:value)
}

extension GameInstance {
    var displayName: String {
        if name == "(Default)" { return oxText("Default") }
        if name == "OX "+version || (name.hasPrefix(String(version.prefix(20))+" · ") && name.suffix(8).allSatisfy({ $0.isHexDigit })) {
            return loader+" "+release
        }
        return name
    }
}
