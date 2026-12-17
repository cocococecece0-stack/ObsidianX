import Foundation

enum GameAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case forward, back, left, right, jump, sneak, attack, use, inventory, pause
    var id: String { rawValue }
    var label: String {
        switch self {
        case .forward: return "Вперёд"
        case .back: return "Назад"
        case .left: return "Влево"
        case .right: return "Вправо"
        case .jump: return "Прыжок"
        case .sneak: return "Красться"
        case .attack: return "Удар"
        case .use: return "Использовать"
        case .inventory: return "Инвентарь"
        case .pause: return "Пауза"
        }
    }
}

struct HUDKey: Codable, Equatable, Identifiable, Sendable {
    let action: GameAction
    var id: GameAction { action }
    var x: Double
    var y: Double
    var size: Double = 52
    var opacity: Double = 0.68
}

struct HUDLayout: Codable, Equatable, Sendable {
    enum Invalid: LocalizedError {
        case layout
        var errorDescription: String? { "Некорректная раскладка. Проверьте версию, координаты и повторяющиеся действия." }
    }
    let version: Int
    var keys: [HUDKey]
    static let standard = Self(version: 1, keys: [
        HUDKey(action: .forward, x: 0.14, y: 0.57),
        HUDKey(action: .left, x: 0.02, y: 0.77),
        HUDKey(action: .back, x: 0.14, y: 0.94),
        HUDKey(action: .right, x: 0.26, y: 0.77),
        HUDKey(action: .jump, x: 0.94, y: 0.84, size: 68),
        HUDKey(action: .attack, x: 0.77, y: 0.81),
        HUDKey(action: .use, x: 0.91, y: 0.52),
        HUDKey(action: .inventory, x: 0.5, y: 0.94)
    ])

    func validate() throws {
        guard version == 1, !keys.isEmpty, keys.count <= GameAction.allCases.count,
              Set(keys.map(\.action)).count == keys.count,
              keys.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y)
                  && (44...120).contains($0.size) && (0.2...1).contains($0.opacity) })
        else { throw Invalid.layout }
    }

    func code(base64: Bool) throws -> String {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(self)
        return base64 ? bytes.base64EncodedString() : String(decoding: bytes, as: UTF8.self)
    }

    static func parse(_ input: String) throws -> Self {
        guard input.utf8.count <= 16384 else { throw Invalid.layout }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let decoded: Data? = text.first == "{" ? Data(text.utf8) : Data(base64Encoded: text)
        guard let bytes = decoded,
              let layout = try? JSONDecoder().decode(Self.self, from: bytes) else { throw Invalid.layout }
        try layout.validate()
        return layout
    }
}
