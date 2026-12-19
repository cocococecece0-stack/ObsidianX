import SwiftUI

struct MainView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var theme: ThemeManager
    private var p: OXPalette { theme.palette }

    @AppStorage("ox.splash") private var splash = true
    var body: some View {
        Group {
            switch model.detail {
            case .editor: ControlsEditorView(model: model, p: p)
            case .library: ModsView(model: model, p: p)
            case .preferences: SettingsView(model: model, theme: theme)
            case nil: HomeView(model: model, theme: theme)
            }
        }
        .disabled(model.working || model.preparing)
        .overlay { if model.working { ProgressView().padding().tile(p) } }
        .foregroundColor(p.text)
        .tint(p.accent)
        .monospacedDigit()
        .background(p.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .modifier(ReleaseCheck())
        .overlay {
            if model.preparing || (model.launching && splash) {
                ZStack {
                    p.background.ignoresSafeArea()
                    VStack {
                        model.artwork(model.cover).resizable().scaledToFill().frame(width: 282, height: 108).clipped().cornerRadius(16)
                        Text("ObsidianX").font(.brandPixel(30,bold:true)).foregroundStyle(p.brand)
                        Text(model.preparing ? oxText("Backing up…") : (theme.streamerMode ? oxText("Launching…") : model.status)).foregroundStyle(p.secondary)
                    }
                }
            }
        }
        .alert("ObsidianX", isPresented: Binding(get: { model.error != nil },
            set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(theme.streamerMode ? oxText("Details hidden in streamer mode") : model.error ?? "") }
    }
}

struct MemorySlider: View {
    @Binding var value: Int
    let limit: Int
    let p: OXPalette

    private func assign(_ amount: Int) {
        let next = min(limit, max(512, amount))
        if next != value { value = next }
    }

    var body: some View {
        GeometryReader { geo in
            let travel = max(1, geo.size.width - 14)
            let offset = travel * CGFloat(value - 512) / CGFloat(max(1, limit - 512))
            ZStack(alignment: .leading) {
                Capsule().fill(p.track).frame(height: 5)
                Capsule().fill(p.brand).frame(width: offset + 7, height: 5)
                Circle().fill(p.pink).frame(width: 14, height: 14).offset(x: offset)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let fraction = min(1, max(0, (drag.location.x - 7) / travel))
                let steps = (fraction * CGFloat(limit - 512) / 128).rounded()
                assign(fraction >= 1 ? limit : 512 + Int(steps) * 128)
            })
        }
        .frame(height: 30)
        .accessibilityElement()
        .accessibilityLabel(oxText("Allocated RAM"))
        .accessibilityValue("\(value) MiB")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: assign(value + 128)
            case .decrement: assign(value - 128)
            @unknown default: break
            }
        }
    }
}

extension View {
    func tile(_ palette: OXPalette, selected: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return background(palette.panel).clipShape(shape)
            .overlay(shape.strokeBorder(selected ? palette.accent : palette.line,
                                        lineWidth: selected ? 1.4 : 0.7))
    }
}
