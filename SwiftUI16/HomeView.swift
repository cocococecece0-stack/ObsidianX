// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct HomeView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var theme: ThemeManager
    @State private var skins = false
    private var streamer: Bool { theme.streamerMode }
    private var p: OXPalette { theme.palette }

    private func title(for game: GameInstance) -> String {
        guard streamer else { return game.displayName }
        let index = model.instances.firstIndex(where: { $0.id == game.id }) ?? 0
        return oxText("Instance ") + String(index + 1)
    }

    var body: some View {
        GeometryReader { geo in
            // The host proposes the safe rectangle. Expand only decorative layers under the cutout.
            let scale = max(0.1,min(geo.size.width / 740,geo.size.height / 344))
            let width = geo.size.width / scale
            let height = geo.size.height / scale
            let rail = min(180,166+(width-740)*0.15)
            let right = min(210,182+(width-740)*0.25)
            HStack(spacing: 8) {
                sidebar.frame(width:rail,height:height)
                    .background(alignment:.trailing) {
                        p.rail.frame(width:rail+geo.safeAreaInsets.leading/scale,
                                     height:height+2*max(geo.safeAreaInsets.top,geo.safeAreaInsets.bottom)/scale)
                            .allowsHitTesting(false)
                    }
                if model.route == .play {
                VStack(spacing: 10) {
                    banner
                    play
                    installed
                }.frame(maxWidth:.infinity)
                VStack(spacing: 10) {
                    presets
                    HomeShortcuts(model: model, palette: p, streamer: streamer)
                    system
                }.frame(width:right)
                } else {
                    CollectionPage(model: model, theme: theme)
                        .frame(maxWidth:.infinity,maxHeight:.infinity).padding(.vertical,4)
                }
            }
            .padding(.trailing,4)
            .frame(width:width,height:height)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(p.text)
            .buttonStyle(.plain)
            .lineLimit(1)
            .minimumScaleFactor(0.78)
            .scaleEffect(scale)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background { LauncherBackdrop(p: p,visible:model.route == .play && !model.busy && !model.launching).ignoresSafeArea(.all) }
        #if targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("OXSkinPreview"))) { skins = ($0.object as? String) == "open" }
        #endif
        .sheet(isPresented:$skins) {
            if let root = model.directory(model.selectedID) { SkinStudioView(root:root,gameRoot:(model.call("instances",["root":true])["path"] as? String).map { URL(fileURLWithPath:$0) },release:model.current.release,profile:model.username) }
        }
        .preferredColorScheme(.dark)
    }

    private func route(_ item: LauncherRoute) {
        guard !model.busy else { return }
        model.open(item)
    }

    private func launch() { model.send("launch",["stop":model.busy]) }

    private var sidebar: some View {
        VStack(spacing: 0) {
            model.artwork("OXUILogo",small:true).resizable().scaledToFit().frame(width: 44,height: 44)
                .shadow(color:p.accent.opacity(0.55),radius:6)
            Text("ObsidianX").font(.brandPixel(18,bold:true))
                .foregroundStyle(p.brand).padding(.bottom, 9)
            HStack(spacing:4) {
            Button {
                if streamer { model.error = oxText("Turn off Streamer Mode to show player names.") }
                else { model.send("player") }
            } label: {
                HStack(spacing: 7) {
                    Avatar(colors: p.avatarColors).frame(width: 23, height: 23)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(streamer ? oxText("Player") : (model.username.isEmpty ? oxText("Choose player") : model.username)).font(.uiText(10,bold:true))
                        ViewThatFits(in:.horizontal) {
                            Text(streamer ? oxText("Streamer Mode") : oxText("Offline profile")).fixedSize()
                            Text(streamer ? oxText("Private") : oxText("Local")).minimumScaleFactor(0.85)
                        }.font(.system(size:9)).foregroundColor(p.secondary).lineLimit(1)
                    }
                    Spacer(minLength:0)
                }.padding(6).tile(p).padding(.bottom, 8)
            }
            .accessibilityIdentifier("ox.player")
            Button { skins = true } label: {
                Image(systemName:"tshirt.fill").padding(6).tile(p).padding(.bottom,8)
            }.accessibilityLabel(oxText("Skin studio")).disabled(streamer || model.busy || model.selectedID.isEmpty)
            }
            ForEach(LauncherRoute.allCases) { item in
                Button { route(item) } label: { row(item) }
            }
        }
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity)
        .background(p.rail)
        .overlay(alignment: .trailing) { Rectangle().fill(p.line).frame(width: 1) }
    }

    private func row(_ item: LauncherRoute) -> some View {
        HStack(spacing: item == .instances ? 3 : 6) {
            Image(systemName: item.icon).frame(width: 15)
                .foregroundColor(item == model.route ? p.pink : p.secondary)
            Text(oxText(item.rawValue)).font(.uiText(item == .instances ? 10 : 11))
                .minimumScaleFactor(0.62).allowsTightening(true)
            Spacer(minLength: 0)
            if item == .instances {
                Text(String(model.instances.count)).font(.system(size:9,design:.monospaced)).fixedSize().padding(3).background(p.line,in:Capsule())
            }
        }.padding(.horizontal, item == .instances ? 5 : 7).frame(height: 25)
            .background {
                RoundedRectangle(cornerRadius: 6).fill(p.action).opacity(item == model.route ? 0.57 : 0)
            }
            .contentShape(Rectangle())
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 5) {
            Spacer()
            Text("Minecraft: Java Edition").font(.uiText(16,bold:true))
            Menu {
                Button(oxText("Browse versions")) { model.send("versions") }
                ForEach(model.instances) { game in
                    Button { model.select(game.id) } label: {
                        if game.id == model.current.id { Label(title(for: game), systemImage: "checkmark") }
                        else { Text(title(for: game)) }
                    }
                }
            } label: {
                HStack {
                    Text(streamer ? model.current.loader : "\(model.current.release) · \(model.current.loader)")
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                }.padding(.horizontal, 8).frame(height: 25).background(p.rail.opacity(0.9)).tile(p)
            }
            Button { model.send("versions") } label: {
                Text(oxText("Snapshots  /  Modded  /  Other Versions")).font(.system(size: 10)).foregroundColor(p.secondary)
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

    private var launchTitle:String {
        guard model.busy else { return oxText("PLAY") }
        return oxText(model.launching ? "Launching…" : "Stop")
    }

    private var launchCaption:String {
        guard model.busy else { return streamer ? "ObsidianX" : model.status }
        let percentage = Int(model.fraction * 100.0)
        return "\(oxText("Downloading…")) \(percentage)%"
    }

    private var play: some View {
        Button(action: launch) {
            VStack(spacing: 1) {
                Text(launchTitle).font(model.busy ? .uiText(20,bold:true) : .brandPixel(20,bold:true))
                Text(launchCaption)
                    .font(.system(size: 10))
            }
            .frame(maxWidth: .infinity).frame(height: model.compact ? 42 : 52)
            .background { TransferFill(value:model.busy ? model.fraction : 0) }
            .background(p.action)
            .overlay(LinearGradient(colors: [p.text.opacity(0.16), p.ink.opacity(0.16)],
                                    startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.text.opacity(0.32)).padding(2))
        }.buttonStyle(OXPress()).animation(.easeOut(duration:0.18),value:model.busy).disabled(!model.ready && !model.busy)
    }

    private var installed: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(oxText("Instances")).font(.brandPixel(11,bold:true))
                Spacer()
                Menu(oxText("Recent")) {
                    let recent = UserDefaults.standard.stringArray(forKey: "ox.history") ?? []
                    let items = recent.compactMap { id in model.instances.first { $0.id == id } }
                    if items.isEmpty { Text(oxText("No sessions yet")) }
                    ForEach(items) { game in
                        Button { model.select(game.id) } label: {
                            if game.id == model.current.id { Label(title(for:game),systemImage:"checkmark") }
                            else { Text(title(for:game)) }
                        }
                    }
                }
            }
            ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.instances) { game in
                        let active = game.id == model.current.id
                        Button { model.select(game.id) } label: {
                            VStack(spacing: 7) {
                                HStack(spacing: 4) {
                                    model.artwork(game.loader == "Vanilla" ? "OXUIBlock1" : game.loader == "Fabric" ? "OXUIBlock0" : "OXUIBlock2",small:true)
                                        .resizable().scaledToFit().frame(width:18,height:18)
                                    VStack(alignment: .leading) {
                                        Text(title(for: game)).font(.uiText(10))
                                        Text(game.loader).foregroundColor(p.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                HStack {
                                    Text(streamer ? "•••" : game.release)
                                    Spacer()
                                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                }.foregroundColor(active ? p.accent : p.secondary)
                            }.font(.system(size: 10)).padding(7)
                                .frame(width: 115, height: 64)
                                .background(p.accent.opacity(active ? 0.16 : 0))
                                .tile(p, selected: active)
                        }.id(game.id).accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
            }.frame(height: 64)
            .onAppear { proxy.scrollTo(model.current.id,anchor:.center) }
            .onChange(of:model.current.id) { proxy.scrollTo($0,anchor:.center) }
            }
        }
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(oxText("Touch Controls")).font(.brandPixel(10,bold:true))
            HStack(spacing: 4) {
                ForEach(InputPreset.allCases, id: \.self) { mode in
                    Button { if model.send("preset", ["value": mode.rawValue]) { model.input = mode } } label: {
                        VStack(spacing: 4) {
                            Image(systemName: mode.symbol).font(.system(size: 16))
                                .frame(maxWidth: .infinity).frame(height: 28)
                                .tile(p, selected: model.input == mode)
                            Text(oxText(mode.rawValue)).font(.system(size: 9))
                        }
                    }.accessibilityAddTraits(model.input == mode ? .isSelected : [])
                }
            }
        }.padding(9).tile(p)
    }

    private var system: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(oxText("System & Privacy")).font(.brandPixel(10,bold:true))
            if !model.hideStats {
                Text(model.autoRAM ? oxText("RAM · Auto at launch") : oxText("RAM") + " · \(model.ram) / \(model.ramLimit) MiB")
                    .font(.system(size: 10)).foregroundColor(p.secondary)
                MemorySlider(value: model.memory, limit: model.ramLimit, p: p)
                    .accessibilityHint(oxText("Changing RAM turns off automatic allocation."))
            }
            option(oxText("Streamer Mode"), "eye.slash", $theme.streamerMode)
            option(oxText("FPS Overlay"), "speedometer", model.flag("hud", \.fpsOverlay))
            option(oxText("Console Logs"), "terminal", model.flag("logs", \.consoleLogs))
        }.padding(9).tile(p)
    }

    private func option(_ label: String, _ icon: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            Label(label, systemImage: icon).font(.system(size: 10))
        }.toggleStyle(CompactSwitch(p: p))
    }
}

struct CompactSwitch: ToggleStyle {
    let p: OXPalette
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule().fill(p.track).overlay { if configuration.isOn { Capsule().fill(p.highlight) } }
                    .frame(width: 28, height: 15)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(p.text).frame(width: 11, height: 11).padding(2)
                    }
            }.frame(height: 21).contentShape(Rectangle())
        }.accessibilityValue(configuration.isOn ? oxText("On") : oxText("Off"))
    }
}

struct Avatar: View {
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
