// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import UniformTypeIdentifiers

enum PadShape: String, Codable, CaseIterable {
    case circle, rounded, rectangle, polygon
    var title: String {
        switch self {
        case .circle: return oxText("Circle")
        case .rounded: return oxText("Rounded")
        case .rectangle: return oxText("Rectangle")
        case .polygon: return oxText("Hexagon")
        }
    }
}

struct StudioPad: Codable, Identifiable, Equatable {
    var id = UUID()
    var key: Int
    var x = 0.5, y = 0.5, size = 64.0, alpha = 0.8
    var height: Double?
    var shape: PadShape?
    var angle: Double?
    var group: UUID?
    var caption: String?
    var command:String?, icon:String?
    var tint:Int?, cooldown:Double?
    var panel:Bool?, panelX:Double?, panelY:Double?
    static let icons = ["","⌂","⚡","★","⚔","↩"]
    static func validCommand(_ text:String) -> Bool {
        text.range(of:"^/(rtp|home|spawn|back|help|tp [A-Za-z0-9_]{1,16})$",options:.regularExpression) != nil && !text.contains(where:{$0.isNewline})
    }
    static func macroKeys(command:String,codes:String) -> [Int]? {
        if command.hasPrefix("/") { return [] }
        let tokens = codes.split(whereSeparator: { $0.isWhitespace })
        let keys = tokens.compactMap { Int($0) }
        guard tokens.count == keys.count,keys.count <= 4,keys.allSatisfy({ (32...348).contains($0) }) else { return nil }
        return keys
    }
    var haptic: Bool?
    var codes: [Int]?
    var sequence: Bool?
    // The required menu pad carries optional hardware settings in legacy array documents.
    var hardware: [String:Int]?
    var kind: PadShape { shape ?? .rounded }
    var h: Double { kind == .rectangle ? height ?? size : size }
    var degrees: Double { angle ?? 0 }
    var isMenu: Bool { key == 19 && codes == nil }

    // Original OX files have no UUID. The array order is the game layer order.
    static func decode(_ data: Data, count: Int) throws -> [Self] {
        guard data.count <= 262144,
              var rows = try JSONSerialization.jsonObject(with: data) as? [[String:Any]],
              (1...40).contains(rows.count) else { throw CocoaError(.fileReadCorruptFile) }
        for i in rows.indices where rows[i]["id"] == nil { rows[i]["id"] = UUID().uuidString }
        let pads = try JSONDecoder().decode([Self].self, from: JSONSerialization.data(withJSONObject: rows))
        guard Set(pads.map(\.id)).count == pads.count, pads.contains(where: \.isMenu) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for pad in pads {
            guard (0..<count).contains(pad.key), (0...1).contains(pad.x), (0...1).contains(pad.y),
                  (0...1).contains(pad.alpha), (32...240).contains(pad.size),
                  (32...240).contains(pad.height ?? 64), (-180...180).contains(pad.degrees),
                  (pad.caption ?? "").utf16.count <= 32, pad.key != 19 || pad.codes == nil
            else { throw CocoaError(.fileReadCorruptFile) }
            guard (0...3).contains(pad.tint ?? 0), icons.contains(pad.icon ?? ""),
                  (0.5...60).contains(pad.cooldown ?? 1),(0...1).contains(pad.panelX ?? 0),(0...1).contains(pad.panelY ?? 0),
                  pad.command == nil || (!pad.isMenu && pad.codes == nil && validCommand(pad.command ?? "")) else { throw StorageFailure.invalid }
            if let map = pad.hardware {
                guard pad.isMenu, map.count <= 400, map.allSatisfy({ key, v in
                    if key == "L" || key == "R" { return (0...50).contains(v) }
                    if key == "swap" { return (0...1).contains(v) }
                    if ["LX","LY","RX","RY","MX","MY"].contains(key) { return (-2...2).contains(v) }
                    return key.range(of:"^[gkm][0-9]{1,3}$",options:.regularExpression) != nil &&
                        ((32...348).contains(v) || (-3 ... -1).contains(v))
                }) else { throw StorageFailure.invalid }
            }
            if let keys = pad.codes {
                guard (1...4).contains(keys.count), keys.allSatisfy({ (32...348).contains($0) })
                else { throw CocoaError(.fileReadCorruptFile) }
            }
        }
        return pads
    }

    static func keyTitle(_ code:Int) -> String {
        if (65...90).contains(code) || (48...57).contains(code) { return String(UnicodeScalar(code)!) }
        if (290...314).contains(code) { return "F"+String(code-289) }
        return [32:oxText("Space"),256:"Esc",257:"Enter",258:"Tab",340:"Shift",341:"Ctrl",342:"Alt"][code] ?? "Key "+String(code)
    }

    func name(_ names: [String]) -> String {
        let prefix = (icon ?? "").isEmpty ? "" : (icon ?? "")+" "
        if let caption, !caption.isEmpty { return prefix+caption }
        if let command { return prefix+command }
        if !prefix.isEmpty { return prefix }
        if let codes { return codes.map(Self.keyTitle).joined(separator: sequence == true ? "→" : "+") }
        return names.indices.contains(key) ? names[key] : "?"
    }
}

struct LayoutDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(_ pads: [StudioPad]) throws { data = try JSONEncoder().encode(pads) }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

final class Studio: ObservableObject {
    @Published var pads = [StudioPad]()
    @Published var selection = Set<UUID>()
    @Published var multi = false
    @Published var snap = true
    @Published var history = [[StudioPad]]()
    @Published var future = [[StudioPad]]()
    var labels = [String]()
    var owner = ""
    var scale = 1.0
    var current: StudioPad? { pads.last { selection.contains($0.id) } }

    func mark() {
        if history.count >= 50 { history.removeFirst() }
        history.append(pads)
        future.removeAll()
    }

    func restore(_ redo: Bool) {
        if redo, let next = future.popLast() { history.append(pads); pads = next }
        if !redo, let previous = history.popLast() { future.append(pads); pads = previous }
        selection.formIntersection(pads.map(\.id))
    }

    func select(_ item: StudioPad) {
        let ids = Set(pads.filter { $0.id == item.id || (item.group != nil && item.group == $0.group) }.map(\.id))
        if multi { selection.formSymmetricDifference(ids) } else { selection = ids }
    }

    func change(_ block: (inout StudioPad) -> Void) {
        var copy = pads
        for i in copy.indices where selection.contains(copy[i].id) { block(&copy[i]) }
        pads = copy
    }

    func add(_ items: [StudioPad]) {
        guard pads.count + items.count <= 40 else { return }
        mark()
        pads += items
        selection = Set(items.map(\.id))
    }

    // TODO: connect to Amethyst/Obj-C launcher core — live item icons for the nine hotbar slots.
    func hotbar() {
        let group = UUID()
        let row = (0..<9).map { slot -> StudioPad in
            var pad = StudioPad(key: 0)
            pad.size = 36
            pad.x = 0.24 + Double(slot) * 0.065
            pad.y = 0.94
            pad.group = group
            pad.codes = [49 + slot]
            pad.caption = String(slot + 1)
            return pad
        }
        add(row)
    }

    func duplicate() {
        var copy = pads.filter { selection.contains($0.id) }
        let group = copy.count > 1 ? UUID() : nil
        for i in copy.indices {
            copy[i].id = UUID()
            copy[i].group = group
            copy[i].x += copy[i].x > 0.85 ? -0.08 : 0.08
        }
        add(copy)
    }

    func moveLayer(front: Bool) {
        mark()
        let picked = pads.filter { selection.contains($0.id) }
        let others = pads.filter { !selection.contains($0.id) }
        pads = front ? others + picked : picked + others
    }
}
