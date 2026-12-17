import SwiftUI
import UIKit

extension GameAction {
    var symbol: String {
        switch self {
        case .forward: return "arrow.up"
        case .back: return "arrow.down"
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        case .jump: return "arrow.up.to.line"
        case .attack: return "scope"
        case .use: return "hand.tap"
        case .sneak: return "figure.walk"
        case .pause: return "pause.fill"
        case .inventory: return "backpack"
        }
    }
}

struct KeyFace: View {
    let key: HUDKey
    let selected: Bool
    var body: some View {
        Image(systemName: key.action.symbol)
            .font(.system(size: key.size * 0.38, weight: .semibold))
            .foregroundStyle(selected ? OX.ink : Color.white)
            .frame(width: key.size, height: key.size)
            .background(selected ? OX.iris : Color(white: 0.16), in: Circle())
            .overlay { Circle().stroke(.white.opacity(0.5)) }
            .opacity(selected ? 1 : key.opacity)
            .contentShape(Circle()).accessibilityLabel(key.action.label)
    }
}

extension HUDKey {
    func center(in space: CGSize) -> CGPoint {
        CGPoint(x: size / 2 + max(0, space.width - size) * x,
                y: size / 2 + max(0, space.height - size) * y)
    }
}

struct HUDEditor: View {
    @AppStorage("hudLayout") private var stored = ""
    @AppStorage("hapticControls") private var haptics = true
    @State private var layout = HUDLayout.standard
    @State private var selected = GameAction.jump
    @State private var inspector = false
    @State private var code = ""
    @State private var status = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                OX.ink
                Image(systemName: "plus").foregroundStyle(.secondary)
                ForEach($layout.keys) { $key in
                    KeyFace(key: key, selected: key.action == selected)
                        .position(key.center(in: proxy.size))
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("hud"))
                            .onChanged { value in
                                selected = key.action
                                key.x = min(1, max(0, (value.location.x - key.size / 2) / max(1, proxy.size.width - key.size)))
                                key.y = min(1, max(0, (value.location.y - key.size / 2) / max(1, proxy.size.height - key.size)))
                            })
                        .accessibilityAction { selected = key.action; inspector = true }
                }
            }.coordinateSpace(name: "hud")
        }
        .navigationTitle("Раскладка").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Изменить") { inspector = true }
            }
            ToolbarItem(placement: .bottomBar) {
                Button("Сохранить") {
                    if let json = try? layout.code(base64: false) { stored = json; dismiss() }
                }.buttonStyle(ObsidianButton())
            }
        }
        .onAppear {
            if let saved = try? HUDLayout.parse(stored) {
                layout = saved
                selected = saved.keys[0].action
            }
        }
        .sensoryFeedback(.selection, trigger: selected) { _, _ in haptics }
        .sheet(isPresented: $inspector) {
            NavigationStack {
                Form {
                    Picker("Действие", selection: $selected) {
                        ForEach(layout.keys) { key in Text(key.action.label).tag(key.action) }
                    }
                    if let index = layout.keys.firstIndex(where: { $0.action == selected }) {
                        Section("Размер · \(Int(layout.keys[index].size)) pt") {
                            Slider(value: $layout.keys[index].size, in: 44...120, step: 2)
                                .accessibilityLabel("Размер")
                        }
                        Section("Непрозрачность · \(Int(layout.keys[index].opacity * 100))%") {
                            Slider(value: $layout.keys[index].opacity, in: 0.2...1, step: 0.05)
                                .accessibilityLabel("Непрозрачность")
                        }
                        Button("Убрать кнопку", role: .destructive) {
                            guard layout.keys.count > 1 else { return }
                            layout.keys.remove(at: index)
                            selected = layout.keys[0].action
                        }.disabled(layout.keys.count == 1)
                    }
                    if layout.keys.count < GameAction.allCases.count {
                        Menu("Добавить кнопку") {
                            ForEach(GameAction.allCases.filter { action in
                                !layout.keys.contains { $0.action == action }
                            }) { action in
                                Button(action.label) {
                                    layout.keys.append(HUDKey(action: action, x: 0.5, y: 0.5))
                                    selected = action
                                    inspector = false
                                }
                            }
                        }
                    }
                    Toggle("Виброотклик", isOn: $haptics)
                    Section("JSON или Base64") {
                        TextEditor(text: $code).font(OX.token).frame(height: 96)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                        Button("Копировать JSON") { export(false) }
                        Button("Копировать Base64") { export(true) }
                        Button("Импортировать из поля") {
                            do {
                                layout = try HUDLayout.parse(code)
                                selected = layout.keys[0].action
                                status = "Импортировано. Сохраните изменения."
                            } catch { status = error.localizedDescription }
                        }
                        if !status.isEmpty { Text(status).font(.footnote) }
                    }
                    Button("Вернуть стандартную") { layout = .standard; selected = .jump }
                }.navigationTitle("Кнопки").toolbar { Button("Готово") { inspector = false } }
            }
        }
    }

    private func export(_ base64: Bool) {
        do {
            code = try layout.code(base64: base64)
            UIPasteboard.general.string = code
            status = "Скопировано"
        } catch { status = error.localizedDescription }
    }
}
