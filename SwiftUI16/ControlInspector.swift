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
                    Text(studio.selection.count > 1 ? "Выбрано · \(studio.selection.count)" : item.name(studio.labels)).bold()
                    Menu {
                        ForEach(PadShape.allCases, id: \.self) { shape in
                            Button(shape.title) { studio.mark(); studio.change { $0.shape = shape } }
                        }
                    } label: { Label(item.kind.title, systemImage: "square.on.circle") }
                    slider("Ширина, pt", item.size, 32...240) { $0.size = $1 }
                    if item.kind == .rectangle {
                        slider("Высота, pt", item.h, 32...240) { $0.height = $1 }
                    }
                    slider("Видимость, %", item.alpha * 100, 0...100) { $0.alpha = $1 / 100 }
                    slider("Поворот, °", item.degrees, -180...180) { $0.angle = $1 }
                    Toggle("Вибрация", isOn: Binding(get: { item.haptic ?? true }, set: { flag in
                        studio.mark(); studio.change { $0.haptic = flag }
                    }))
                    if studio.selection.count == 1 {
                        Menu("Назначить действие") {
                            ForEach(studio.labels.indices, id: \.self) { key in
                                Button(studio.labels[key]) {
                                    studio.mark()
                                    studio.change { $0.key = key; $0.codes = nil; $0.caption = nil; $0.sequence = nil }
                                }
                            }
                        }
                        tool("Подпись и макрос") {
                            invalid = false
                            caption = item.caption ?? ""
                            codes = (item.codes ?? []).map { String($0) }.joined(separator: " ")
                            sequence = item.sequence == true
                            editing = true
                        }
                    }
                    tool("Дублировать") { studio.duplicate() }
                        .disabled(studio.pads.count + studio.selection.count > 40)
                    if studio.selection.count > 1 {
                        tool("Создать кластер") {
                            let id = UUID()
                            studio.mark(); studio.change { $0.group = id }
                        }
                    }
                    tool("Разгруппировать") { studio.mark(); studio.change { $0.group = nil } }
                    tool("На передний план") { studio.moveLayer(front: true) }
                    tool("На задний план") { studio.moveLayer(front: false) }
                    tool("Удалить выбранное") {
                        studio.mark()
                        let ids = studio.selection
                        studio.pads.removeAll { ids.contains($0.id) }
                        studio.selection.removeAll()
                    }.disabled(!studio.pads.contains { $0.isMenu && !studio.selection.contains($0.id) })
                }
                tool("Отразить для левши") {
                    studio.mark()
                    studio.pads = studio.pads.map { pad in
                        var result = pad
                        result.x = 1 - pad.x
                        result.angle = -pad.degrees
                        return result
                    }
                }
                Text("Слои · \(studio.pads.count)/40").bold()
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
                    Text("Действие кнопки").font(.headline)
                    TextField("Подпись", text: $caption).textFieldStyle(.roundedBorder)
                    TextField("Коды GLFW через пробел", text: $codes).textFieldStyle(.roundedBorder)
                    Text("До 4 клавиш. Например, 87 32 для W и пробела. Пустое поле возвращает основное действие.")
                    Picker("Режим", selection: $sequence) {
                        Text("Одновременно").tag(false)
                        Text("По очереди").tag(true)
                    }.pickerStyle(.segmented)
                    if invalid { Text("Проверьте коды (32–348) и длину подписи (до 32).").foregroundColor(p.pink) }
                    Button("Применить") {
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
