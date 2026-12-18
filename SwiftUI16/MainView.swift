import SwiftUI

struct MainView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var theme: ThemeManager
    private var p: OXPalette { theme.palette }

    var body: some View {
        Group {
            switch model.route {
            case .controls: ControlsEditorView(model: model, p: p)
            case .instances, .mods, .worlds: ModsView(model: model, p: p)
            case .settings, .theme: SettingsView(model: model, theme: theme)
            case .play: home
            }
        }
        .foregroundColor(p.text)
        .tint(p.accent)
        .background(p.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .alert("ObsidianX", isPresented: Binding(get: { model.error != nil },
            set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var home: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / 746, geo.size.height / 342)
            HStack(spacing: 12) {
                sidebar.frame(width: 166, height: 342)
                VStack(spacing: 10) {
                    banner
                    play
                    installed
                }.frame(width: 362)
                VStack(spacing: 10) {
                    presets
                    news
                    system
                }.frame(width: 182)
            }
            .padding(.trailing, 12)
            .frame(width: 746, height: 342)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(p.text)
            .buttonStyle(.plain)
            .lineLimit(1)
            .minimumScaleFactor(0.78)
            .scaleEffect(scale)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(LinearGradient(colors: [p.rail, p.background, p.ink],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func route(_ item: LauncherRoute) {
        guard !model.busy else { return }
        model.route = item
    }

    private func launch() { model.send("launch") }

    private var sidebar: some View {
        VStack(spacing: 0) {
            model.artwork("OXShard", small: true).resizable().scaledToFill()
                .frame(width: 48, height: 42).clipped()
                .mask(RoundedRectangle(cornerRadius: 12))
            Text("ObsidianX").font(.system(size: 19, weight: .bold))
                .foregroundStyle(p.brand).padding(.bottom, 9)
            HStack(spacing: 7) {
                Avatar(colors: p.avatarColors).frame(width: 23, height: 23)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.username.isEmpty ? "Choose player" : model.username).bold()
                    Text("Offline profile").font(.system(size: 9)).foregroundColor(p.secondary)
                }
                Spacer()
            }.padding(6).tile(p).padding(.bottom, 8)
            .contentShape(Rectangle()).onTapGesture { model.send("player") }
            ForEach(LauncherRoute.allCases) { item in
                if item == .theme {
                    Menu {
                        Picker("Theme", selection: $theme.preset) {
                            ForEach(ThemePreset.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: { row(item) }
                } else {
                    Button { route(item) } label: { row(item) }
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .background(p.rail)
        .overlay(alignment: .trailing) { Rectangle().fill(p.line).frame(width: 1) }
    }

    private func row(_ item: LauncherRoute) -> some View {
        HStack(spacing: 6) {
            Image(systemName: item.icon).frame(width: 15)
                .foregroundColor(item == .play ? p.pink : p.secondary)
            Text(item.rawValue)
            Spacer(minLength: 0)
            if item == .instances { Image(systemName: "chevron.right.circle").font(.caption2) }
        }.padding(.horizontal, 7).frame(height: 29)
            .background {
                RoundedRectangle(cornerRadius: 6).fill(p.action).opacity(item == .play ? 0.4 : 0)
            }
            .contentShape(Rectangle())
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 5) {
            Spacer()
            Text("Minecraft: Java Edition").font(.system(size: 18, weight: .bold))
            Menu {
                Button("Browse versions") { model.send("versions") }
                ForEach(model.instances) { game in
                    Button { model.select(game.id) } label: {
                        if game.id == model.selectedID { Label(game.name, systemImage: "checkmark") }
                        else { Text(game.name) }
                    }
                }
            } label: {
                HStack {
                    Text("Release \(model.current.release) · \(model.current.loader)")
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                }.padding(.horizontal, 8).frame(height: 25).background(p.rail.opacity(0.9)).tile(p)
            }
            Button { model.send("versions") } label: {
                Text("Snapshots  /  Modded  /  Other Versions").font(.system(size: 10)).foregroundColor(p.secondary)
            }
        }
        .padding(10).frame(height: 142)
        .background {
            GeometryReader { geo in
                model.artwork(model.cover).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .overlay(LinearGradient(colors: [p.ink.opacity(0.05), p.ink.opacity(0.38), p.background],
                                            startPoint: .top, endPoint: .bottom))
            }
        }.tile(p)
    }

    private var play: some View {
        Button(action: launch) {
            VStack(spacing: 1) {
                Text(model.busy ? "DETAILS" : "PLAY").font(.system(size: 21, weight: .black, design: .rounded))
                Text(model.status)
                    .font(.system(size: 10))
            }
            .frame(maxWidth: .infinity).frame(height: model.compact ? 42 : 52)
            .background(p.action)
            .overlay(LinearGradient(colors: [p.text.opacity(0.16), p.ink.opacity(0.16)],
                                    startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.text.opacity(0.32)).padding(2))
        }.disabled(!model.ready && !model.busy)
    }

    private var installed: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Installed Instances").font(.system(size: 12, weight: .semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.instances) { game in
                        let active = game.id == model.selectedID
                        Button { model.select(game.id) } label: {
                            VStack(spacing: 7) {
                                HStack(spacing: 4) {
                                    Image(systemName: game.symbol).font(.system(size: 16))
                                    VStack(alignment: .leading) {
                                        Text(game.name).bold()
                                        Text(game.loader).foregroundColor(p.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                HStack {
                                    Text(game.release)
                                    Spacer()
                                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                }.foregroundColor(active ? p.accent : p.secondary)
                            }.font(.system(size: 10)).padding(7)
                                .frame(width: 115, height: 64)
                                .background(p.accent.opacity(active ? 0.16 : 0))
                                .tile(p, selected: active)
                        }.accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
            }.frame(height: 64)
        }
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Touch Controls Preset").bold()
            HStack(spacing: 4) {
                ForEach(InputPreset.allCases, id: \.self) { mode in
                    Button { if model.send("preset", ["value": mode.rawValue]) { model.input = mode } } label: {
                        VStack(spacing: 4) {
                            Image(systemName: mode.symbol).font(.system(size: 16))
                                .frame(maxWidth: .infinity).frame(height: 28)
                                .tile(p, selected: model.input == mode)
                            Text(mode.rawValue).font(.system(size: 9))
                        }
                    }.accessibilityAddTraits(model.input == mode ? .isSelected : [])
                }
            }
        }.padding(9).tile(p)
    }

    private var news: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ObsidianX News").bold()
            HStack(spacing: 6) {
                article("OXSunset", "Explore worlds")
                article("OXShard", "Custom themes")
            }
        }.padding(9).tile(p)
    }

    private func article(_ asset: String, _ title: String) -> some View {
        Button { route(asset == "OXSunset" ? .worlds : .theme) } label: {
            VStack(spacing: 0) {
                model.artwork(asset, small: true).resizable().scaledToFill().frame(width: 79, height: 41).clipped()
                Text(title).font(.system(size: 9)).frame(width: 79, height: 22)
            }.tile(p)
        }
    }

    private var system: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("System & Customization").bold()
            if !model.hideStats {
                Text("RAM \(model.autoRAM ? "Auto" : "Manual") · \(model.ram) / \(model.ramLimit) MiB")
                    .font(.system(size: 10)).foregroundColor(p.secondary)
                MemorySlider(value: model.memory, limit: model.ramLimit, p: p)
            }
            option("FPS Overlay", "speedometer", model.flag("hud", \.fpsOverlay))
            option("Console Logs", "terminal", model.flag("logs", \.consoleLogs))
        }.padding(9).tile(p)
    }

    private func option(_ label: String, _ icon: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            Label(label, systemImage: icon).font(.system(size: 10))
        }.toggleStyle(CompactSwitch(p: p))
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
        .accessibilityLabel("Allocated RAM")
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

private struct CompactSwitch: ToggleStyle {
    let p: OXPalette
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule().fill(configuration.isOn ? p.pink : p.track)
                    .frame(width: 28, height: 15)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(p.text).frame(width: 11, height: 11).padding(2)
                    }
            }.frame(height: 21).contentShape(Rectangle())
        }.accessibilityValue(configuration.isOn ? "On" : "Off")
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

private struct Avatar: View {
    let colors: [Color]
    var body: some View {
        Canvas { context, size in
            let pixels = ["00000000", "00000000", "00111100", "01111110",
                          "12311321", "11144111", "11055011", "11000011"]
            let unit = size.width / 8
            for (y, row) in pixels.enumerated() {
                for (x, pixel) in row.enumerated() {
                    let rect = CGRect(x: CGFloat(x) * unit, y: CGFloat(y) * unit,
                                      width: unit, height: unit)
                    context.fill(Path(rect), with: .color(colors[pixel.wholeNumberValue ?? 0]))
                }
            }
        }.accessibilityHidden(true)
    }
}
