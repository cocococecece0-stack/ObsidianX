import SwiftUI

struct ModsView: View {
    @ObservedObject var model: LauncherModel
    let p: OXPalette
    @AppStorage("ox.streamer") private var streamer = false
    @State private var sharing = false
    @State private var candidates = [URL]()
    @State private var copying = false
    @State private var tools = false
    @State private var diff: String?
    @State private var tab = 0
    @State private var query = ""
    @State private var files = [String:Bool]()
    private var category: String { ["mods","resourcepacks","saves"][tab] }

    private func transfer(_ file: URL) {
        guard !copying, !model.busy, let root = model.directory(model.selectedID) else { return }
        copying = true
        Task { @MainActor in
            defer { copying = false; diff = nil; reload() }
            do { try await Task.detached { try InstanceFiles.copyMod(file, to: root) }.value }
            catch { model.error = error.localizedDescription }
        }
    }

    private func reload() {
        let reply = model.call("list", ["kind": category])
        files = reply["files"] as? [String:Bool] ?? [:]
        if let reason = reply["error"] as? String { model.error = reason }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button { model.open(.instances) } label: { Label("Library", systemImage: "chevron.left").font(.headline) }
                    Spacer()
                    Button("Versions") { model.send("versions") }
                    Button { model.send("instances") } label: { Image(systemName: "plus.circle.fill").font(.title2) }.disabled(streamer)
                }
                HStack {
                    Button("Файлы и бэкапы") { tools = true }
                    Spacer()
                    if tab == 0 {
                        Button("QR") { sharing = true }.disabled(streamer)
                    }
                    Menu("Diff") {
                        ForEach(model.instances.filter { $0.id != model.selectedID }) { other in
                            Button(other.name) {
                                guard let a = model.directory(model.selectedID), let b = model.directory(other.id)
                                else { model.error = "Папка недоступна"; return }
                                do {
                                    let result = try InstanceFiles.compare(a,b)
                                    candidates = []
                                    if model.current.version == other.version && model.current.loader == other.loader {
                                        let existing = try InstanceFiles.list(a, "mods", extensions: ["jar","disabled"])
                                        let names = Set(existing.map { $0.lastPathComponent.lowercased() })
                                        candidates = try InstanceFiles.list(b, "mods", extensions: ["jar"]).filter {
                                            let name = $0.lastPathComponent.lowercased()
                                            return !names.contains(name) && !names.contains(name + ".disabled")
                                        }
                                    }
                                    diff = "− " + model.current.version + "\n+ " + other.version + "\n\n" +
                                        (result.isEmpty ? "Совпадают имена модов и паков" : result)
                                } catch { model.error = error.localizedDescription }
                            }
                        }
                    }.disabled(model.instances.count < 2)
                }.foregroundColor(p.accent).disabled(streamer || model.busy)
                ScrollView {
                    LazyVStack {
                        ForEach(model.instances) { item in
                            Button { model.select(item.id) } label: {
                                HStack {
                                    VStack { Image(systemName: item.symbol); Text(item.loader).font(.caption2) }.padding(5).tile(p)
                                    VStack(alignment: .leading) {
                                        Text(streamer ? item.loader : item.name).bold()
                                        Text(item.version).foregroundColor(p.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                }.padding(12).tile(p, selected: model.selectedID == item.id)
                            }
                        }
                    }
                }
            }.frame(maxWidth: .infinity)
            VStack(spacing: 7) {
                HStack {
                    Text(tab == 2 ? "Saves & Worlds" : "Mod Manager").font(.headline)
                    Spacer()
                    if tab == 0 && model.current.loader == "Fabric" {
                        Button("Optimize") { model.send("catalog",["optimize":true]) }
                        Button("Modrinth +") { model.send("catalog") }
                    }
                }
                Picker("Files", selection: $tab) {
                    Text("Mods").tag(0)
                    Text("Resource Packs").tag(1)
                    Text("Worlds").tag(2)
                }.pickerStyle(.segmented)
                if tab == 1 {
                    Text("Enable ZIP availability here, then select packs in Minecraft.")
                        .font(.caption2).foregroundColor(p.secondary)
                }
                TextField("Search", text: $query).padding(8).tile(p)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        let names = files.keys.sorted().filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
                        if names.isEmpty { Text("No matching files in \(category)/").foregroundColor(p.secondary).padding() }
                        ForEach(names, id: \.self) { file in
                            HStack {
                                Image(systemName: tab == 2 ? "globe" : "shippingbox.fill").foregroundColor(p.accent)
                                Text(streamer && tab == 2 ? "World" : file).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                if tab != 2 {
                                    Toggle(file, isOn: Binding(get: { files[file] == true }, set: { value in
                                        if model.send("toggle", ["kind": category, "file": file,
                                                                  "enabled": value, "name": model.selectedID]) { reload() }
                                    })).labelsHidden().tint(p.start)
                                }
                            }.padding(6).tile(p)
                        }
                    }
                }.scrollDismissesKeyboard(.interactively)
                Button {
                    model.open(.play)
                    model.send("launch")
                } label: {
                    Text("Launch selected instance").bold().frame(maxWidth: .infinity)
                        .padding(11).background(p.action).cornerRadius(8)
                }.disabled(!model.ready || model.busy)
            }.frame(maxWidth: .infinity)
        }.padding(15).font(.system(size: 13)).buttonStyle(.plain)
        .sheet(isPresented: $sharing) {
            ExchangeView(kind: "mods", content: (try? JSONEncoder().encode(files)) ?? Data()) { data in
                let incoming = try JSONDecoder().decode([String:Bool].self, from: data)
                guard incoming.count <= 1024, incoming.keys.allSatisfy({ $0.utf8.count <= 255 && !$0.contains("/") }) else { throw StorageFailure.invalid }
                let keys = Set(files.keys).union(incoming.keys).sorted()
                let lines = keys.filter { files[$0] != incoming[$0] }.map { name in
                    (incoming[name].map { $0 ? "+ " : "off " } ?? "− ") + name
                }
                candidates = []
                DispatchQueue.main.asyncAfter(deadline: .now()+0.5) {
                    diff = lines.isEmpty ? "Списки совпадают" : "QR · только сравнение\n" + lines.joined(separator: "\n")
                }
            }
        }
        .sheet(isPresented: $tools) {
            if let root = model.directory(model.selectedID) { FilesView(model: model, root: root) }
            else { Text("Папка недоступна") }
        }
        .sheet(isPresented: Binding(get: { diff != nil }, set: { if !$0 { diff = nil } })) {
            VStack {
                Button("Закрыть") { diff = nil }.disabled(copying)
                if !candidates.isEmpty {
                    Menu(copying ? "Копирование…" : "Скопировать JAR в текущую сборку с бэкапом") {
                        ForEach(candidates, id: \.self) { file in
                            Button(file.lastPathComponent) { transfer(file) }
                        }
                    }.disabled(copying || model.busy)
                }
                ScrollView { Text(diff ?? "").font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
            }.padding().interactiveDismissDisabled(copying)
        }
        .onAppear { tab = model.route == .worlds ? 2 : 0; reload() }
        .onChange(of: tab) { _ in query = ""; reload() }
        .onChange(of: model.selectedID) { _ in reload() }
        .onChange(of: model.instances.map(\.version)) { _ in reload() }
    }
}
