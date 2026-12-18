import SwiftUI

private struct KeyPad: Codable, Identifiable {
    var id = UUID()
    var key: Int
    var x = 0.5, y = 0.5, size = 64.0, alpha = 0.8
    enum CodingKeys: String, CodingKey { case key, x, y, size, alpha }
}

struct ControlsEditorView: View {
    @ObservedObject var model: LauncherModel
    let p: OXPalette
    @State private var pads: [KeyPad] = []
    @State private var undo: [[KeyPad]] = []
    @State private var selected = 0
    @State private var original: KeyPad?
    @State private var labels: [String] = []
    @State private var owner = ""

    private func load(reset: Bool) {
        let info = model.call("layout", ["reset": reset])
        labels = info["labels"] as? [String] ?? []
        guard let json = info["pads"] as? Data,
              let keys = try? JSONDecoder().decode([KeyPad].self, from: json),
              !keys.isEmpty, keys.allSatisfy({ labels.indices.contains($0.key) }) else {
            model.error = "Could not read layout"
            return
        }
        pads = keys
        selected = min(6, keys.count - 1)
        owner = model.selectedID
    }

    private func remember() {
        if undo.count >= 40 { undo.removeFirst() }
        undo.append(pads)
    }

    private func add() {
        guard pads.count < 40 else { return }
        remember()
        selected = pads.count
        pads.append(KeyPad(key: 0))
    }

    private func apply() {
        do {
            let json = try JSONEncoder().encode(pads)
            if model.send("save", ["pads": json, "name": owner]) { model.route = .play }
        } catch { model.error = error.localizedDescription }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 20) {
                Button { model.route = .play } label: { Image(systemName: "chevron.left").padding(10).tile(p) }
                Spacer()
                Text("Раскладка управления").bold()
                Spacer()
                Button {
                    if let previous = undo.popLast() { pads = previous; selected = min(previous.count - 1, selected) }
                } label: { Image(systemName: "arrow.uturn.backward") }.disabled(undo.isEmpty)
                Button(action: add) { Image(systemName: "plus") }.disabled(pads.count >= 40)
                Button(action: apply) { Text("Применить").bold().padding(10).background(p.action, in: Capsule()) }
                    .disabled(pads.isEmpty)
            }
            HStack(spacing: 14) {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        model.artwork("OXSunset").resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                        ForEach(Array(pads.enumerated()), id: \.element.id) { index, pad in
                            key(index, pad, geo.size)
                        }
                    }.coordinateSpace(name: "layout").clipShape(RoundedRectangle(cornerRadius: 14))
                }
                ScrollView {
                    if pads.indices.contains(selected) { inspector }
                }.frame(width: 210)
            }
        }.padding(12).font(.system(size: 13, weight: .medium)).buttonStyle(.plain)
            .onAppear { if pads.isEmpty { load(reset: false) } }
    }

    private func key(_ index: Int, _ pad: KeyPad, _ area: CGSize) -> some View {
        let scale = min(area.width / UIScreen.main.bounds.width, area.height / UIScreen.main.bounds.height)
        let side = min(min(area.width, area.height), pad.size * scale)
        let dx = max(1, area.width - side), dy = max(1, area.height - side)
        return Text(labels[pad.key]).font(.system(size: min(15, side / 2))).lineLimit(1).minimumScaleFactor(0.4)
            .frame(width: side, height: side)
            .background((index == selected ? p.start : p.ink).opacity(pad.alpha))
            .clipShape(RoundedRectangle(cornerRadius: side * 0.32))
            .overlay(RoundedRectangle(cornerRadius: side * 0.32).stroke(index == selected ? p.text : p.secondary))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("layout")).onChanged { drag in
                guard pads.indices.contains(index) else { return }
                if original == nil { selected = index; original = pad; remember() }
                guard let start = original, start.id == pad.id else { return }
                pads[index].x = min(1, max(0, start.x + drag.translation.width / dx))
                pads[index].y = min(1, max(0, start.y + drag.translation.height / dy))
            }.onEnded { _ in original = nil })
            .position(x: side / 2 + dx * pad.x, y: side / 2 + dy * pad.y)
            .zIndex(index == selected ? 1 : 0)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 7) {
            Menu {
                ForEach(labels.indices, id: \.self) { i in
                    Button(labels[i]) { remember(); pads[selected].key = i }
                }
            } label: {
                Label(labels[pads[selected].key], systemImage: "chevron.down").frame(maxWidth: .infinity).padding(8).tile(p)
            }
            Text("Размер: \(Int(pads[selected].size)) pt · \(Int(pads[selected].size * 100 / 64)) %")
            Slider(value: $pads[selected].size, in: 32...150, step: 1, onEditingChanged: { if $0 { remember() } })
            Text("Видимость: \(Int(pads[selected].alpha * 100)) %")
            Slider(value: $pads[selected].alpha, in: 0.05...1, onEditingChanged: { if $0 { remember() } })
            tool("Отразить для левши") {
                remember()
                for i in pads.indices { pads[i].x = 1 - pads[i].x }
            }
            tool("Убрать кнопку") {
                remember()
                pads.remove(at: selected)
                selected = min(selected, pads.count - 1)
            }.disabled(pads.count == 1)
            tool("Начать заново") { remember(); load(reset: true) }
            tool("+ Добавить кнопку", add).disabled(pads.count >= 40)
        }
    }

    private func tool(_ text: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(text).frame(maxWidth: .infinity).padding(9).tile(p) }
    }
}
