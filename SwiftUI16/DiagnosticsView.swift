import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var model: LauncherModel
    @State private var cause = ""
    @State private var jar = ""
    @State private var result = ""
    private var diagnosis: String {
        switch cause {
        case "memory": return "Java ran out of memory"
        case "java": return "Incompatible Java version"
        case "dependency": return "Missing dependency"
        case "mod": return "Mod conflict"
        default: return "Renderer error"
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
                Button("RAM Auto") { if model.send("auto",["value":true]) { dismiss() } }
            } else if cause == "java" {
                Menu("Change Java") {
                    ForEach(["8","17","21","25"],id:\.self) { v in
                        Button("Java " + v) { apply(java:v,renderer:model.renderer) }
                    }
                }
            } else if cause == "renderer" {
                Menu("Change renderer") {
                    ForEach(model.renderers.keys.sorted(),id:\.self) { key in
                        Button(model.renderers[key] ?? key) { apply(java:model.java,renderer:key) }
                    }
                }
            } else if cause == "mod" && !jar.isEmpty {
                Button("Disable " + jar) {
                    if model.send("toggle",["name":model.selectedID,"kind":"mods","file":jar,"enabled":false]) {
                        model.reloadMods()
                        dismiss()
                    } else { result = model.error ?? "" }
                }
            } else {
                Button("Mods & Packs") { model.open(.mods); dismiss() }
            }
        }.padding(8).background(Color.secondary.opacity(0.15),in:RoundedRectangle(cornerRadius:10))
    }
    @State private var text = ""
    @State private var query = ""
    @State private var filter = 0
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
                Button("Назад") { dismiss() }
                Text("Диагностика · очищенный журнал").bold()
                Spacer()
                Button(copied ? "Скопировано" : "Копировать") {
                    UIPasteboard.general.string = filtered
                    copied = true
                }.disabled(filtered.isEmpty)
            }
            if !cause.isEmpty { doctor }
            if !result.isEmpty { Text(result).foregroundColor(.orange) }
            Picker("Фильтр", selection: $filter) {
                ForEach(["Все","Errors","Render","JVM"].indices, id: \.self) { i in
                    Text(["Все","Errors","Render","JVM"][i]).tag(i)
                }
            }.pickerStyle(.segmented)
            TextField("Поиск в журнале", text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                Text(filtered.isEmpty || filtered == "—" ? "Нет совпадений" : filtered)
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding().onAppear {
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
                Button("Импорт") {
                    do {
                        let data = Data(json.utf8)
                        try theme.install(data)
                        message = "Тема применена"
                    } catch { message = "Проверьте четыре HEX-цвета" }
                }
                Spacer()
                Button("QR") { sharing = true }
                Button("Копия") { UIPasteboard.general.string = json; message = "JSON скопирован" }
            }
            Text(message).font(.caption)
        }.sheet(isPresented: $sharing) {
            ExchangeView(kind: "theme", content: Data(json.utf8)) { data in
                try theme.install(data)
                json = theme.source
                message = "Тема применена"
            }
        }.onAppear { json = theme.source }.onChange(of: theme.preset) { _ in json = theme.source }
    }
}
