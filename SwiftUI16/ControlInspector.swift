import SwiftUI

struct ControlInspector: View {
    @ObservedObject var studio: Studio
    let p: OXPalette
    @State private var editing = false
    @State private var caption = ""
    @State private var codes = ""
    @State private var sequence = false
    @State private var invalid = false

    private func tool(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).frame(maxWidth: .infinity).padding(8).tile(p)
        }
    }

    private func slider(_ name: String, _ value: Double, _ range: ClosedRange<Double>,
                        _ update: @escaping (inout StudioPad, Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(name) · \(Int(value.rounded()))").foregroundColor(p.secondary)
            Slider(value: Binding(get: { value }, set: { v in studio.change { update(&$0, v) } }),
                   in: range, step: 1, onEditingChanged: { if $0 { studio.mark() } })
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let item = studio.current {
                    Text(studio.selection.count > 1 ? oxText("Selected · %@", String(studio.selection.count)) : item.name(studio.labels)).bold()
                    Menu {
                        ForEach(PadShape.allCases, id: \.self) { shape in
                            Button(shape.title) { studio.mark(); studio.change { $0.shape = shape } }
                        }
                    } label: { Label(item.kind.title, systemImage: "square.on.circle") }
                    slider(oxText("Width, pt"), item.size, 32...240) { $0.size = $1 }
                    if item.kind == .rectangle {
                        slider(oxText("Height, pt"), item.h, 32...240) { $0.height = $1 }
                    }
                    slider(oxText("Opacity, %"), item.alpha * 100, 0...100) { $0.alpha = $1 / 100 }
                    slider(oxText("Rotation, °"), item.degrees, -180...180) { $0.angle = $1 }
                    Toggle(oxText("Haptics"), isOn: Binding(get: { item.haptic ?? true }, set: { flag in
                        studio.mark(); studio.change { $0.haptic = flag }
                    }))
                    if studio.selection.count == 1 {
                        Menu(oxText("Assign action")) {
                            ForEach(studio.labels.indices, id: \.self) { key in
                                Button(studio.labels[key]) {
                                    studio.mark()
                                    studio.change { $0.key = key; $0.codes = nil; $0.caption = nil; $0.sequence = nil }
                                }
                            }
                        }
                        tool(oxText("Label and macro")) {
                            invalid = false
                            caption = item.caption ?? ""
                            codes = (item.codes ?? []).map { String($0) }.joined(separator: " ")
                            sequence = item.sequence == true
                            editing = true
                        }
                    }
                    tool(oxText("Duplicate")) { studio.duplicate() }
                        .disabled(studio.pads.count + studio.selection.count > 40)
                    if studio.selection.count > 1 {
                        tool(oxText("Create cluster")) {
                            let id = UUID()
                            studio.mark(); studio.change { $0.group = id }
                        }
                    }
                    tool(oxText("Ungroup")) { studio.mark(); studio.change { $0.group = nil } }
                    tool(oxText("Bring to front")) { studio.moveLayer(front: true) }
                    tool(oxText("Send to back")) { studio.moveLayer(front: false) }
                    tool(oxText("Delete selection")) {
                        studio.mark()
                        let ids = studio.selection
                        studio.pads.removeAll { ids.contains($0.id) }
                        studio.selection.removeAll()
                    }.disabled(!studio.pads.contains { $0.isMenu && !studio.selection.contains($0.id) })
                }
                tool(oxText("Mirror for left hand")) {
                    studio.mark()
                    studio.pads = studio.pads.map { pad in
                        var result = pad
                        result.x = 1 - pad.x
                        result.angle = -pad.degrees
                        return result
                    }
                }
                Text(oxText("Layers · %@/40", String(studio.pads.count))).bold()
                ForEach(studio.pads.reversed()) { pad in
                    Button { studio.select(pad) } label: {
                        Label(pad.name(studio.labels), systemImage: studio.selection.contains(pad.id) ? "checkmark.circle.fill" : "circle")
                            .padding(5)
                    }
                }
            }.padding(9)
        }.tile(p)
        .sheet(isPresented: $editing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(oxText("Button action")).font(.headline)
                    TextField(oxText("Label"), text: $caption).textFieldStyle(.roundedBorder)
                    TextField(oxText("Space-separated GLFW codes"), text: $codes).textFieldStyle(.roundedBorder)
                    Text(oxText("Up to 4 keys. Use 87 32 for W and space. Leave empty to restore the primary action."))
                    Picker(oxText("Mode"), selection: $sequence) {
                        Text(oxText("Together")).tag(false)
                        Text(oxText("In sequence")).tag(true)
                    }.pickerStyle(.segmented)
                    if invalid { Text(oxText("Check key codes (32–348) and label length (up to 32).")).foregroundColor(p.pink) }
                    Button(oxText("Apply")) {
                        let tokens = codes.split(whereSeparator: { $0.isWhitespace })
                        let keys = tokens.compactMap { Int($0) }
                        guard caption.utf16.count <= 32, keys.count == tokens.count, keys.count <= 4,
                              keys.allSatisfy({ (32...348).contains($0) }) else { invalid = true; return }
                        studio.mark()
                        studio.change {
                            $0.caption = caption
                            $0.codes = keys.isEmpty ? nil : keys
                            if !keys.isEmpty && $0.key == 19 { $0.key = 0 }
                            $0.sequence = sequence
                        }
                        invalid = false
                        editing = false
                    }.buttonStyle(.borderedProminent)
                }.padding()
            }
        }
    }
}
