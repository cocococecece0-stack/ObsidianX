import SwiftUI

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
        preset = ThemePreset(rawValue: defaults.string(forKey: Self.key) ?? "") ?? .crimson
        if let data = defaults.data(forKey: "ox.customTheme") { try? install(data) }
    }
}
