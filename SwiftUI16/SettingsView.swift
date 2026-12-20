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

struct ThemeSettingsView: View {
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

// Extra sections share the same scroll view and switch style as the primary cards.
struct SettingsView: View {
    @ObservedObject var model: LauncherModel
    let p: OXPalette
    @State private var pages = [[Any]]()
    @State private var values = [String:Int]()
    private let links = ["author":"https://t.me/vadimkapipirka",
                         "repo":"https://github.com/cocococecece0-stack/ObsidianX",
                         "license":"https://github.com/cocococecece0-stack/ObsidianX/blob/main/THIRD_PARTY.md"]

    private func refresh(_ key:String = "", _ value:Int = 0) {
        var request:[String:Any] = ["preferences":true]
        if !key.isEmpty { request["key"] = key; request["value"] = value }
        let response = model.call("advanced",request as NSDictionary)
        if let data = response["pages"] as? [[Any]] { pages = data }
        if let data = response["values"] as? [String:Int] { values = data }
    }

    var body:some View {
        VStack(spacing:10) {
            HStack(alignment:.top,spacing:10) { card(0); card(1) }.id(1)
            HStack(alignment:.top,spacing:10) {
                card(2)
                VStack(spacing:10) { card(3); card(4) }
            }.id(2)
        }.onAppear { refresh() }
    }

    @ViewBuilder private func card(_ index:Int) -> some View {
        if pages.indices.contains(index), pages[index].count == 3,
           let rows = pages[index][2] as? [[Any]] {
            VStack(alignment:.leading,spacing:6) {
                Label(pages[index][0] as? String ?? "",systemImage:pages[index][1] as? String ?? "gear")
                    .font(.brandPixel(11,bold:true))
                ForEach(rows.indices,id:\.self) { i in
                    row(rows[i]).frame(minHeight:26)
                }
            }.padding(10).frame(maxWidth:.infinity,alignment:.leading).shelf(p)
        }
    }

    @ViewBuilder private func row(_ data:[Any]) -> some View {
        let key = data[0] as? String ?? ""
        let title = data[1] as? String ?? ""
        let current = values[key] ?? 0
        if let address = links[key],let url = URL(string:address) {
            Link(destination:url) { Label(title,systemImage:"arrow.up.right") }
        } else if key == "info" {
            Text(title).monospacedDigit().foregroundColor(p.secondary)
        } else if key == "studio" {
            Button(title) { model.detail = .editor }
        } else if key == "touch" {
            Menu(title) {
                ForEach(InputPreset.allCases,id:\.rawValue) { mode in
                    Button(oxText(mode.rawValue)) {
                        if model.send("preset",["value":mode.rawValue]) { model.input = mode; refresh() }
                    }
                }
            }
        } else if key == "cool" || key == "resetHUD" {
            Button(title) { refresh(key,1) }.padding(6).frame(maxWidth:.infinity).tile(p)
        } else if data.count > 2,let options = data[2] as? [Int] {
            let labels = data.count > 3 ? (data[3] as? [String] ?? []) : []
            HStack {
                Text(title)
                Spacer()
                Menu {
                    ForEach(options,id:\.self) { n in
                        Button(labels.indices.contains(n) ? labels[n] : String(n)) { refresh(key,n) }
                    }
                } label: {
                    Text((labels.indices.contains(current) ? labels[current] : String(current))+" ▾")
                        .monospacedDigit().padding(5).tile(p)
                }
            }
        } else {
            Toggle(title,isOn:Binding(get:{ current != 0 },set:{ refresh(key,$0 ? 1 : 0) }))
        }
    }
}
