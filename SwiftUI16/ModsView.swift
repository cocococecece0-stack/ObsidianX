import SwiftUI

struct ModsView: View {
    @ObservedObject var model: LauncherModel
    let p: OXPalette
    @AppStorage("ox.streamer") private var streamer = false
    @State private var browser:ImportPage?
    @State private var findPacks = false
    @State private var maintenance = false
    @State private var sharing = false
    @State private var candidates = [URL]()
    @State private var copying = false
    @State private var tools = false
    @State private var diff: String?
    @State private var tab = 0
    @State private var query = ""
    @State private var files = [String:Bool]()
    private var category: String { ["mods","resourcepacks","shaderpacks"][tab] }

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
                    Button { model.open(.instances) } label: { Label(oxText("Library"), systemImage: "chevron.left").font(.headline) }
                    Spacer()
                    Button(oxText("Browser")) { browser = ImportPage() }.disabled(model.busy)
                    Button(oxText("Versions")) { model.send("versions") }
                    Button { model.send("instances") } label: { Image(systemName: "plus.circle.fill").font(.title2) }.disabled(streamer)
                }
                HStack {
                    Button { maintenance = true } label: { Image(systemName:"arrow.triangle.2.circlepath").padding(6).tile(p) }.accessibilityLabel(oxText("Updates and translations"))
                    Button(oxText("Files and backups")) { tools = true }
                    Spacer()
                    if tab == 0 {
                        Button("QR") { sharing = true }.disabled(streamer)
                    }
                    Menu(oxText("Diff")) {
                        ForEach(model.instances.filter { $0.id != model.selectedID }) { other in
                            Button(other.displayName) {
                                guard let a = model.directory(model.selectedID), let b = model.directory(other.id)
                                else { model.error = oxText("Folder unavailable"); return }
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
                                        (result.isEmpty ? oxText("Mod and pack filenames match") : result)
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
                                        Text(streamer ? item.loader : item.displayName).bold()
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
                    Text(oxText("Mod Manager")).font(.headline)
                    Spacer()
                    if tab > 0 { Button(oxText("Search online")) { findPacks = true } }
                    if tab == 0 && model.current.loader != "Vanilla" {
                        Button(oxText("Trial launch")) { model.send("launch",["trial":true]) }
                        Button(oxText("Search online")) { model.catalogQuery = query; model.send("catalog") }
                    }
                }
                Picker(oxText("Files"), selection: $tab) {
                    Text(oxText("Mods")).tag(0)
                    Text(oxText("Resource Packs")).tag(1)
                    Text(oxText("Shaders")).tag(2)
                }.pickerStyle(.segmented)
                if tab > 0 {
                    Text(oxText("Enable ZIP availability here, then select packs in Minecraft."))
                        .font(.caption2).foregroundColor(p.secondary)
                }
                TextField(oxText("Search"), text: $query).padding(8).tile(p)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        let names = files.keys.sorted().filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
                        if names.isEmpty { Text(oxText("No matching files in %@/", String(category))).foregroundColor(p.secondary).padding() }
                        ForEach(names, id: \.self) { file in
                            HStack {
                                Image(systemName: tab == 2 ? "sun.max.fill" : "shippingbox.fill").foregroundColor(p.accent)
                                Text(file).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Group {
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
                    Text(oxText("Launch selected instance")).bold().frame(maxWidth: .infinity)
                        .padding(11).background(p.action).cornerRadius(8)
                }.disabled(!model.ready || model.busy)
            }.frame(maxWidth: .infinity)
        }.padding(15).font(.system(size: 13)).buttonStyle(.plain)
        .fullScreenCover(item:$browser,onDismiss:{ reload();model.reloadMods() }) { page in
            WebImportView(model:model,page:page,target:PackTarget(model.current.release,model.current.loader))
        }
        .sheet(isPresented:$findPacks,onDismiss:{reload()}) {
            if let root = model.directory(model.selectedID) { PackSearch(root:root,target:model.current,folder:category,initial:query) }
        }
        .sheet(isPresented:$maintenance,onDismiss:{reload();model.reloadMods()}) {
            if let root = model.directory(model.selectedID) { ModMaintenance(root:root,target:model.current) }
        }
        .sheet(isPresented: $sharing) {
            ExchangeView(kind: "mods", content: (try? JSONEncoder().encode(files)) ?? Data()) { data in
                let incoming = try JSONDecoder().decode([String:Bool].self, from: data)
                guard incoming.count <= 1024, incoming.keys.allSatisfy({ $0.utf8.count <= 255 && !$0.contains("/") }) else { throw StorageFailure.invalid }
                let keys = Set(files.keys).union(incoming.keys).sorted()
                let lines = keys.filter { files[$0] != incoming[$0] }.map { name in
                    (incoming[name].map { $0 ? "+ " : oxText("off ") } ?? "− ") + name
                }
                candidates = []
                DispatchQueue.main.asyncAfter(deadline: .now()+0.5) {
                    diff = lines.isEmpty ? oxText("Lists match") : oxText("QR · compare only\n") + lines.joined(separator: "\n")
                }
            }
        }
        .sheet(isPresented: $tools) {
            if let root = model.directory(model.selectedID) { FilesView(model: model, root: root) }
            else { Text(oxText("Folder unavailable")) }
        }
        .sheet(isPresented: Binding(get: { diff != nil }, set: { if !$0 { diff = nil } })) {
            VStack {
                Button(oxText("Close")) { diff = nil }.disabled(copying)
                if !candidates.isEmpty {
                    Menu(copying ? oxText("Copying…") : oxText("Copy JAR into this instance with backup")) {
                        ForEach(candidates, id: \.self) { file in
                            Button(file.lastPathComponent) { transfer(file) }
                        }
                    }.disabled(copying || model.busy)
                }
                ScrollView { Text(diff ?? "").font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
            }.padding().interactiveDismissDisabled(copying)
        }
        .onAppear { reload() }
        .onChange(of: tab) { _ in query = ""; reload() }
        .onChange(of: model.selectedID) { _ in reload() }
        .onChange(of: model.instances.map(\.version)) { _ in reload() }
    }
}

struct ModMaintenance:View {
    let root:URL,target:GameInstance
    @Environment(\.dismiss) var dismiss
    @State private var updates = [ModUpdate]()
    @State private var checked = Set<String>()
    @State private var untranslated = [String]()
    @State private var results = [ProjectHit]()
    @State private var query = ""
    @State private var working = false
    @State private var message = ""
    @State private var russian = false
    private var provider:CombinedCatalog { CombinedCatalog(target:target) }
    private func run(_ work:@escaping @MainActor () async throws -> Void) {
        working = true;message = ""
        Task { @MainActor in
            defer { working = false;NotificationCenter.default.post(name:.init("OXModStage"),object:-1) }
            do { try await work() } catch { message = error.localizedDescription }
        }
    }
    private func translations() {
        run {
            results = []
            untranslated = try await Task.detached {
                try InstanceFiles.list(root,"mods",extensions:["jar"]).compactMap { url -> String? in
                    guard let meta = try? ModMetadata.inspect(url) else { return nil }
                    return meta.russian ? nil : meta.id ?? url.deletingPathExtension().lastPathComponent
                }
            }.value
            if untranslated.isEmpty { message = oxText("No matches") }
        }
    }
    private func search(_ text:String) {
        query = text
        run {
            results = try await provider.search(text,kind:"resourcepack")
            if results.isEmpty { message = oxText("No matches") }
        }
    }
    private func install(_ hit:ProjectHit) {
        run {
            guard let v = try await provider.version(hit.id,folder:"resourcepacks"),let file = v.file,
                  file.filename.hasSuffix(".zip"),PackArchive.safe(file.filename),!file.filename.contains("/") else { throw StorageFailure.invalid }
            let temp = root.appendingPathComponent(".lang-"+UUID().uuidString)
            defer { try? FileManager.default.removeItem(at:temp) }
            let bytes = try await file.bytes()
            try PackHTTP.save(bytes,temp)
            let archive = try PackArchive(temp)
            guard archive.paths.contains("pack.mcmeta"),archive.paths.contains(where:{$0.hasSuffix("/lang/ru_ru.json")}) else { throw PackError("No Russian translation in pack") }
            try PackHTTP.save(bytes,ShelfStorage.child(root.appendingPathComponent("resourcepacks"),file.filename))
            message = oxText("Enable ZIP availability here, then select packs in Minecraft.")
        }
    }
    var body:some View {
        VStack {
            HStack {
                Button(oxText("Back")) { dismiss() }
                Picker("",selection:$russian) {
                    Text(oxText("Updates")).tag(false)
                    Text(oxText("Russian translations")).tag(true)
                }.pickerStyle(.segmented)
                if working { ProgressView() }
            }
            if !message.isEmpty { Text(message).font(.caption).lineLimit(3) }
            ScrollView {
                if russian {
                    HStack {
                        TextField(oxText("Search"),text:$query).textFieldStyle(.roundedBorder)
                        Button(oxText("Search")) { search(query) }
                    }
                    ForEach(results) { hit in
                        HStack { Text(hit.title);SourceBadge(hit:hit);Spacer();Button(oxText("Install")) { install(hit) } }
                    }
                    Text(oxText("Missing ru_ru.json")).bold()
                    ForEach(untranslated,id:\.self) { name in
                        Button { search(name+" Russian") } label: { Label(name,systemImage:"magnifyingglass") }
                    }
                } else {
                    Text(target.loader+" · "+target.release)
                    Button(oxText("Update all mods")) {
                        run {
                            updates = [];checked = []
                            let (rows,unknown) = try await ModUpdate.find(root,target)
                            updates = rows;checked = Set(rows.map(\.id))
                            if rows.isEmpty { message = oxText("No updates found") }
                            if !unknown.isEmpty { message += " "+oxText("Unverified")+" · "+unknown.joined(separator:", ") }
                        }
                    }
                    ForEach(updates) { row in
                        VStack(alignment:.leading) {
                            Toggle(isOn:Binding(get:{checked.contains(row.id)},set:{ flag in
                                if flag { checked.insert(row.id) } else { checked.remove(row.id) }
                            })) {
                                Text(row.id+" · "+row.installed.version_number+" → "+row.new.version_number)
                            }
                            Text(oxText("Compatible")+" · "+target.loader+" "+target.release).foregroundColor(.green)
                            Text(String((row.new.changelog ?? "—").prefix(500))).font(.caption)
                        }.padding(8)
                    }
                }
            }
            if !russian && !updates.isEmpty {
                Button(oxText("Apply selected updates")) {
                    run {
                        try await ModUpdate.apply(updates.filter{checked.contains($0.id)},root:root,target:target)
                        updates = [];checked = [];message = oxText("Installation complete")
                    }
                }.buttonStyle(.borderedProminent).disabled(checked.isEmpty)
            }
        }.onChange(of:russian){ value in message = "";if value { translations() } }
        .padding().buttonStyle(.bordered).disabled(working).interactiveDismissDisabled(working)
    }
}

struct PackSearch:View {
    let root:URL,target:GameInstance,folder:String,initial:String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits = [ProjectHit]()
    @State private var message = ""
    @State private var busy = false
    @State private var active:String?
    @State private var completed = Set<String>()
    @StateObject private var meter = TransferMeter()
    private var shaders:Bool { folder == "shaderpacks" }
    private func run(_ action:@escaping @MainActor () async throws -> Void) {
        busy = true;message = ""
        Task { @MainActor in
            defer { busy = false }
            do { try await action() } catch { message = error.localizedDescription }
        }
    }
    private func search() {
        hits = []
        run {
            hits = try await CombinedCatalog(target:target).search(query,kind:shaders ? "shader" : "resourcepack")
            if hits.isEmpty { message = oxText("No matches") }
        }
    }
    private func install(_ hit:ProjectHit) {
        run {
            guard let version = hit.compatible,version.supports(target,folder),let file = version.file else { throw StorageFailure.invalid }
            active = hit.id
            defer { active = nil }
            let data = try await meter.track { try await file.bytes() }
            let dir = try ShelfStorage.child(root,folder)
            let dest = try ShelfStorage.child(dir,file.filename)
            try await Task.detached {
                let temp = root.appendingPathComponent(".check-"+UUID().uuidString)
                defer { try? FileManager.default.removeItem(at:temp) }
                try PackHTTP.save(data,temp)
                let archive = try PackArchive(temp)
                guard folder == "shaderpacks" ? archive.paths.contains(where:{$0.hasPrefix("shaders/")}) : archive.paths.contains("pack.mcmeta")
                else { throw StorageFailure.invalid }
                guard !FileManager.default.fileExists(atPath:dest.path+".disabled") else { throw StorageFailure.changed }
                try PackHTTP.save(data,dest)
            }.value
            message = oxText("Installation complete")+" · "+file.filename
            completed.insert(hit.id)
        }
    }
    var body:some View {
        VStack {
            HStack {
                Button(oxText("Back")) { dismiss() }
                Text(oxText(shaders ? "Shaders" : "Resource Packs")+" · "+target.release).bold()
                Spacer()
                if busy { ProgressView() }
            }
            HStack {
                TextField(oxText("Search"),text:$query).textFieldStyle(.roundedBorder).onSubmit { search() }
                Button(oxText("Search")) { search() }.buttonStyle(.borderedProminent)
            }
            if !message.isEmpty { Text(message).font(.caption) }
            ScrollView {
                ForEach(hits) { hit in
                    HStack {
                        Text(hit.title);SourceBadge(hit:hit)
                        Spacer()
                        Text(hit.compatible?.version_number ?? "").font(.caption.monospacedDigit())
                        TransferButton(title:"+ Add to instance",value:active == hit.id ? meter.fraction : nil,done:completed.contains(hit.id)) { install(hit) }
                    }.padding(8).background(.thinMaterial,in:RoundedRectangle(cornerRadius:10))
                }
            }
        }.padding().disabled(busy).interactiveDismissDisabled(busy).preferredColorScheme(.dark)
            .onAppear { query = initial;search() }
    }
}

struct SourceBadge:View {
    let hit:ProjectHit
    var body:some View {
        Text(hit.source).font(.caption2.bold()).lineLimit(1).fixedSize()
            .padding(.horizontal,7).padding(.vertical,3)
            .background(.purple.opacity(0.23),in:Capsule())
    }
}

struct OXPress:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response:0.24,dampingFraction:0.8),value:configuration.isPressed)
    }
}
struct TransferFill:View {
    let value:Double
    var body:some View {
        GeometryReader { geo in
            Color.white.opacity(0.21).frame(width:geo.size.width*CGFloat(value))
                .animation(.easeOut(duration:0.16),value:value)
        }.allowsHitTesting(false)
    }
}
struct TransferButton:View {
    let title:String
    var value:Double?
    var done = false
    let action:()->Void
    var body:some View {
        Button(action:action) {
            Text(done ? oxText("Installed") : value.map { oxText("Downloading…")+" "+String(Int($0*100))+"%" } ?? oxText(title))
                .font(.caption.bold()).monospacedDigit().padding(8)
                .background { TransferFill(value:value ?? 0) }
                .background(Color.accentColor.opacity(done ? 0.28 : 0.78),in:Capsule()).clipShape(Capsule())
        }.buttonStyle(OXPress()).disabled(done || value != nil).animation(.easeOut(duration:0.2),value:done)
    }
}
@MainActor final class TransferMeter:ObservableObject {
    @Published private(set) var fraction = 0.0
    private var token:UUID?
    func track<T>(_ operation:@MainActor () async throws -> T) async rethrows -> T {
        let id = UUID()
        token = id;fraction = 0
        defer { token = nil;fraction = 0 }
        return try await PackHTTP.$report.withValue({ [weak self] value in
            Task { @MainActor in if self?.token == id { self?.fraction = value } }
        }) { try await operation() }
    }
}
