import SwiftUI

struct DiagnosticsView: View {
    let model: LauncherModel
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
            text = model.call("signals", [:])["text"] as? String ?? ""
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
