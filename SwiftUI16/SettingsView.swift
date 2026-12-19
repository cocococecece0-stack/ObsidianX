import SwiftUI

// Inline argument editor shared with the performance card.
struct JVMEditor: View {
    @ObservedObject var model: LauncherModel
    let p: OXPalette
    var body: some View {
        DisclosureGroup(oxText("JVM Arguments")) {
            TextField(oxText("JVM arguments"),text:$model.arguments)
                .autocorrectionDisabled().textInputAutocapitalization(.never).textFieldStyle(.roundedBorder)
                ForEach(["-XX:+UseStringDeduplication","-XX:+DisableExplicitGC","-Dfile.encoding=UTF-8","-XX:ActiveProcessorCount=2","-XX:ActiveProcessorCount=4"], id: \.self) { flag in
                    Toggle(flag, isOn: argument(flag))
                }
            Button(oxText("Apply to instance")) {
                model.send("settings",["args":model.arguments,"java":model.java,"renderer":model.renderer,"name":model.selectedID])
            }.padding(8).tile(p)
        }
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
}

struct SettingsView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var theme: ThemeManager
    var p: OXPalette { theme.palette }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                Button(oxText("Back")) { model.open(.theme) }
            ThemeTools(theme: theme)
            Menu(oxText("App icon")) {
                Button("ObsidianX") { icon(nil) }
                Button(oxText("Crimson")) { icon("AppIcon-Dark") }
                Button(oxText("Sunset")) { icon("AppIcon-Development") }
            }.disabled(!UIApplication.shared.supportsAlternateIcons)
            }.padding().tile(p)
        }.padding()
    }
    private func icon(_ name: String?) {
        guard let icon = LauncherIcon.allCases.first(where: { $0.bundleName == name }) else { return }
        Task { @MainActor in
            do { try await theme.setIcon(icon) } catch { model.error = error.localizedDescription }
        }
    }
}
