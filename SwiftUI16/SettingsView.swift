import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var theme: ThemeManager
    private var streamer: Bool { theme.streamerMode }
    @State private var diagnostics = false
    @State private var utilities = false
    @State private var page = 1
    private var p: OXPalette { theme.palette }
    private let sections = ["General", "Java Runtime", "Graphics", "Custom Theme"]

    var body: some View {
        GeometryReader { g in
            HStack(alignment: .top, spacing: 14) {
                ScrollView { VStack(alignment: .leading, spacing: 6) {
                    Button { model.open(.settings) } label: { Label("Settings", systemImage: "chevron.left").font(.headline) }
                    ForEach(sections.indices, id: \.self) { i in
                        Button { page = i } label: {
                            Text(sections[i]).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(9).tile(p, selected: page == i)
                        }
                    }
                    Button("Диагностика") { diagnostics = true }.disabled(streamer).padding(5)
                    Button("Инструменты") { utilities = true }.padding(5)
                    Button("Advanced…") { model.send("advanced") }.disabled(streamer).padding(8)
                }.frame(maxWidth: .infinity, alignment: .leading) }.frame(width: g.size.width * 0.22)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(streamer ? "Instance" : model.current.name).font(.headline)
                        if page == 0 {
                            Toggle("Streamer Mode", isOn: $theme.streamerMode)
                            Toggle("FPS Overlay", isOn: model.flag("hud", \.fpsOverlay))
                            Toggle("Console Logs", isOn: model.flag("logs", \.consoleLogs))
                            Button("Choose player") { model.send("player") }.disabled(streamer)
                            Button("Share diagnostics") { model.send("diagnostics") }.disabled(streamer)
                        } else if page == 1 {
                            Picker("Java", selection: $model.java) {
                                ForEach(["0","8","17","21","25"], id: \.self) { Text($0 == "0" ? "Auto" : $0).tag($0) }
                            }.pickerStyle(.segmented)
                            Text("The version minimum takes priority.").foregroundColor(p.secondary)
                            Group { if streamer { Text("Аргументы скрыты") } else { TextField("JVM arguments", text: $model.arguments) } }
                                .autocorrectionDisabled().textInputAutocapitalization(.never)
                                .padding(9).tile(p)
                            Toggle("Auto RAM", isOn: model.flag("auto", \.autoRAM))
                            DisclosureGroup("JVM Arguments Builder") {
                                ForEach(["-XX:+UseStringDeduplication","-XX:+DisableExplicitGC","-Dfile.encoding=UTF-8","-XX:ActiveProcessorCount=2","-XX:ActiveProcessorCount=4"], id: \.self) { flag in
                                    Toggle(flag, isOn: argument(flag))
                                }
                            }.disabled(streamer)
                            Text("Manual limit · \(model.ram) MiB")
                            MemorySlider(value: model.memory, limit: model.ramLimit, p: p)
                        } else if page == 2 {
                            Text("Renderer")
                            Picker("Renderer", selection: $model.renderer) {
                                ForEach(model.renderers.keys.sorted(), id: \.self) { key in
                                    Text(model.renderers[key] ?? key).tag(key)
                                }
                            }
                            Button("Resolution & performance") { model.send("performance") }.disabled(streamer)
                        } else {
                            ThemeTools(theme: theme)
                            Menu("Иконка приложения") {
                                Button("ObsidianX") { icon(nil) }
                                Button("Crimson") { icon("AppIcon-Dark") }
                                Button("Sunset") { icon("AppIcon-Development") }
                            }.disabled(!UIApplication.shared.supportsAlternateIcons)
                            Text("Theme preview").foregroundColor(p.secondary)
                            Text("ObsidianX").font(.title.bold()).foregroundStyle(p.brand)
                            Text("PLAY").bold().frame(maxWidth: .infinity).padding().background(p.action).cornerRadius(8)
                        }
                        if page == 1 || page == 2 {
                            Button("Apply to instance") {
                                if model.send("settings", ["args": model.arguments, "java": model.java,
                                                           "renderer": model.renderer, "name": model.selectedID]) {
                                    model.open(.settings)
                                }
                            }.buttonStyle(.borderedProminent)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(12).tile(p)
                }.scrollDismissesKeyboard(.interactively)
                VStack(alignment: .leading, spacing: 7) {
                    Text("Theme Customization").bold()
                    ForEach(ThemePreset.allCases) { preset in
                        Button { theme.preset = preset } label: {
                            HStack {
                                RoundedRectangle(cornerRadius: 5).fill(preset.palette.action).frame(width: 25, height: 25)
                                Text(preset.rawValue)
                                Spacer()
                                if theme.custom == nil && preset == theme.preset { Image(systemName: "checkmark") }
                            }.padding(4)
                        }
                    }
                }.frame(width: g.size.width * 0.25).padding(10).tile(p)
            }.padding(12).font(.system(size: 13)).buttonStyle(.plain)
        }.onAppear { if model.route == .theme { page = 3 } }
        .sheet(isPresented: $diagnostics) { DiagnosticsView(model: model) }
        .sheet(isPresented: $utilities) { ToolsView(model: model) }
    }
    private func argument(_ flag: String) -> Binding<Bool> {
        Binding(get: { model.arguments.split(separator: " ").contains(Substring(flag)) }, set: { enabled in
            let prefix = flag.components(separatedBy: "=")[0]
            var flags = model.arguments.split(separator: " ").map(String.init)
            flags.removeAll { $0 == prefix || $0.hasPrefix(prefix + "=") }
            if enabled { flags.append(flag) }
            model.arguments = flags.joined(separator: " ")
        })
    }

    private func icon(_ name: String?) {
        guard let icon = LauncherIcon.allCases.first(where: { $0.bundleName == name }) else { return }
        Task { @MainActor in
            do { try await theme.setIcon(icon) } catch { model.error = error.localizedDescription }
        }
    }
}
