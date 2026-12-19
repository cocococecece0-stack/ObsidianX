import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var model: LauncherModel
    @State private var cause = ""
    @State private var jar = ""
    @State private var result = ""
    private var diagnosis: String {
        switch cause {
        case "memory": return oxText("Java ran out of memory")
        case "java": return oxText("Incompatible Java version")
        case "dependency": return oxText("Missing dependency")
        case "mod": return oxText("Mod conflict")
        default: return oxText("Renderer error")
        }
    }
    private func apply(java:String,renderer:String) {
        if model.send("settings",["name":model.selectedID,"java":java,"renderer":renderer,"args":model.arguments]) { dismiss() }
        else { result = model.error ?? "" }
    }
    private var doctor: some View {
        HStack {
            Label(diagnosis,systemImage:"stethoscope").bold()
            Spacer()
            if cause == "memory" {
                Button(oxText("RAM Auto")) { if model.send("auto",["value":true]) { dismiss() } }
            } else if cause == "java" {
                Menu(oxText("Change Java")) {
                    ForEach(["8","17","21","25"],id:\.self) { v in
                        Button("Java " + v) { apply(java:v,renderer:model.renderer) }
                    }
                }
            } else if cause == "renderer" {
                Menu(oxText("Change renderer")) {
                    ForEach(model.renderers.keys.sorted(),id:\.self) { key in
                        Button(model.renderers[key] ?? key) { apply(java:model.java,renderer:key) }
                    }
                }
            } else if cause == "mod" && !jar.isEmpty {
                Button(oxText("Disable ") + jar) {
                    if model.send("toggle",["name":model.selectedID,"kind":"mods","file":jar,"enabled":false]) {
                        model.reloadMods()
                        dismiss()
                    } else { result = model.error ?? "" }
                }
            } else {
                Button(oxText("Mods & Packs")) { model.open(.mods); dismiss() }
            }
        }.padding(8).background(Color.secondary.opacity(0.15),in:RoundedRectangle(cornerRadius:10))
    }
    @State private var text = ""
    @State private var query = ""
    @State private var filter = 0
    @State private var trial:URL?
    @State private var rolling = false
    @State private var copied = false
    @Environment(\.dismiss) var dismiss
    var filtered: String {
        let lists = [[], ["error","exception","failed","sig","warning","incompatible"],
                     ["render","gl","metal","lwjgl","surface"], ["java","jit","heap","jli","gc","thread","class"]]
        return text.components(separatedBy: .newlines).filter { line in
            (query.isEmpty || line.localizedCaseInsensitiveContains(query)) &&
            (filter == 0 || lists[filter].contains { line.localizedCaseInsensitiveContains($0) })
        }.joined(separator: "\n")
    }
    var body: some View {
        VStack {
            HStack {
                Button(oxText("Back")) { dismiss() }
                Text(oxText("Diagnostics · filtered log")).bold()
                Spacer()
                Button(copied ? oxText("Copied") : oxText("Copy")) {
                    UIPasteboard.general.string = filtered
                    copied = true
                }.disabled(filtered.isEmpty)
            }
            if let trial {
                Button(oxText("Roll back recently added mods")) {
                    rolling = true
                    Task {
                        defer { rolling = false }
                        do {
                            try await Task.detached { try InstanceFiles.rollbackTrial(trial) }.value
                            model.reloadMods();self.trial = nil;dismiss()
                        } catch { result = error.localizedDescription }
                    }
                }.buttonStyle(.borderedProminent).disabled(rolling)
            }
            if !cause.isEmpty { doctor }
            if !result.isEmpty { Text(result).foregroundColor(.orange) }
            Picker(oxText("Filter"), selection: $filter) {
                ForEach([oxText("All"),oxText("Errors"),oxText("Render"),"JVM"].indices, id: \.self) { i in
                    Text([oxText("All"),oxText("Errors"),oxText("Render"),"JVM"][i]).tag(i)
                }
            }.pickerStyle(.segmented)
            TextField(oxText("Search log"), text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                Text(filtered.isEmpty || filtered == "—" ? oxText("No matches") : filtered)
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding().onAppear {
            if let root = model.directory(model.selectedID),InstanceFiles.trialFailed(root) { trial = root }
            let reply = model.call("signals", ["name":model.selectedID])
            text = reply["text"] as? String ?? ""
            let data = reply["doctor"] as? [String:String] ?? [:]
            cause = data["cause"] ?? ""
            if let file = data["jar"] {
                model.reloadMods()
                if model.mods.contains(where: { $0.enabled && $0.filename == file }) { jar = file }
            }
        }.onChange(of: filtered) { _ in copied = false }
    }
}

struct ThemeTools: View {
    @ObservedObject var theme: ThemeManager
    @State private var sharing = false
    @State private var json = ""
    @State private var message = ""
    var body: some View {
        VStack(alignment: .leading) {
            Text("JSON · #RRGGBB").bold()
            TextEditor(text: $json).font(.system(size: 11, design: .monospaced))
                .autocorrectionDisabled().textInputAutocapitalization(.never).frame(height: 82)
            HStack {
                Button(oxText("Import")) {
                    do {
                        let data = Data(json.utf8)
                        try theme.install(data)
                        message = oxText("Theme applied")
                    } catch { message = oxText("Check four hex colors") }
                }
                Spacer()
                Button("QR") { sharing = true }
                Button(oxText("Copy")) { UIPasteboard.general.string = json; message = oxText("JSON copied") }
            }
            Text(message).font(.caption)
        }.sheet(isPresented: $sharing) {
            ExchangeView(kind: "theme", content: Data(json.utf8)) { data in
                try theme.install(data)
                json = theme.source
                message = oxText("Theme applied")
            }
        }.onAppear { json = theme.source }.onChange(of: theme.preset) { _ in json = theme.source }
    }
}
