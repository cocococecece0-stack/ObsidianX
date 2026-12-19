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

struct LauncherLanguagePicker:View {
    @AppStorage("ox.ui.language") private var code = ""
    var body:some View {
        HStack {
            Text(oxText("Interface language"))
            Spacer()
            Menu {
                Button(oxText("System")) { code = "" }
                ForEach(["ru","en","uk"],id:\.self) { value in
                    Button(value.uppercased()) { code = value }
                }
            } label: { Label(code.isEmpty ? oxText("System") : code.uppercased(),systemImage:"globe").padding(5) }
        }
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
            LauncherLanguagePicker()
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

struct StorageDoctor:View {
    @ObservedObject var model:LauncherModel
    @Environment(\.dismiss) private var dismiss
    @State private var report = DiskReport()
    @State private var busy = true
    @State private var error = ""
    private func size(_ value:Int64) -> String {
        ByteCountFormatter.string(fromByteCount:value,countStyle:.file)
    }
    var body:some View {
        VStack {
            HStack {
                Text(oxText("Storage Doctor")).font(.headline)
                Spacer()
                Button(oxText("Close")) { dismiss() }
            }
            if busy { ProgressView() }
            ScrollView {
                ForEach(DiskReport.labels.indices,id:\.self) { i in
                    HStack {
                        Text(oxText(DiskReport.labels[i]))
                        Spacer()
                        Text(size(report.totals[i])).monospacedDigit()
                    }.padding(7).background(.thinMaterial,in:RoundedRectangle(cornerRadius:10))
                }
                Text(oxText("Only unfinished downloads and archived logs older than seven days are removed.")).font(.caption)
                if !error.isEmpty { Text(error).foregroundColor(.orange) }
            }
            Button(oxText("Clean up")+" · "+size(report.reclaimable)) { refresh(clean:true) }
                .buttonStyle(.borderedProminent).disabled(busy || report.junk.isEmpty)
        }.padding().onAppear { refresh(clean:false) }
    }
    private func refresh(clean:Bool) {
        busy = true
        let old = report
        let folders = model.instances.map { model.call("folder",["name":$0.id]) }
        let roots = Set(folders.compactMap { ($0["path"] as? String).map { URL(fileURLWithPath:$0) } })
        var used = Set(folders.compactMap { $0["major"] as? Int })
        if let major = Int(model.java) { used.insert(major) }
        let versions = used
        let game = (model.call("instances",["root":true])["path"] as? String).map { URL(fileURLWithPath:$0) }
        Task {
            let updated = await Task.detached(priority:.utility) {
                let failed = clean && !old.clean()
                return (DiskReport.scan(game,roots,versions),failed)
            }.value
            report = updated.0
            error = updated.1 || report.partial ? oxText("Some files could not be checked or changed.") : ""
            busy = false
        }
    }
}
