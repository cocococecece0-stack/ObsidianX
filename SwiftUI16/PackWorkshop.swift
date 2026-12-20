import SwiftUI
import UniformTypeIdentifiers

enum WorkshopMode:String,Identifiable {
    case browse = "Browse compatible mods", optimize = "Optimize", packs = "Build workshop", migrate = "Migrate mods"
    var id:String { rawValue }
}
struct PackWorkshop:View {
    @ObservedObject var model:LauncherModel
    let p:OXPalette
    let mode:WorkshopMode
    @Environment(\.dismiss) var dismiss
    @State private var game = ""
    @State private var loader = "Fabric"
    @State private var query = ""
    @State private var link = ""
    @State private var digest = ""
    @State private var showDigest = false
    @State private var includeLayout = false
    @State private var all = false
    @State private var picking = false
    @State private var browser:ImportPage?
    @State private var scope = "auto"
    private var queryKind:String {
        if scope != "auto" { return scope }
        return (mode == .packs || PackQuery.term(query) != query.split(whereSeparator:\.isWhitespace).joined(separator:" ")) ? "modpack" : "mod"
    }
    @StateObject private var meter = TransferMeter()
    @State private var active:String?
    @State private var completed = Set<String>()
    @State private var running = false
    @State private var weight = BuildWeight.light
    @State private var message = ""
    @State private var results = [ProjectHit]()
    @State private var packHit:ProjectHit?
    private var packsQuery:Bool { queryKind == "modpack" }
    @State private var plan:PackPlan?
    @State private var prepared:PackTarget?
    @State private var share:URL?
    @State private var installer:URL?
    private var fresh:Bool { mode == .packs || mode == .migrate }
    private var target:PackTarget { PackTarget(game,loader) }
    private var provider:CombinedCatalog { CombinedCatalog(target:fresh ? target.instance : model.current) }
    private var fm:FileManager { .default }
    @MainActor private func run(_ operation:@escaping @MainActor () async throws -> Void) {
        running = true;message = ""
        Task {
            defer { running = false;NotificationCenter.default.post(name:.init("OXModStage"),object:-1) }
            do { try await meter.track(operation) }
            catch { message = error.localizedDescription }
        }
    }
    private func directory() throws -> URL {
        guard let root = model.directory(model.selectedID) else { throw StorageFailure.invalid }
        return root
    }
    private func build(_ seeds:[String]) async throws {
        NotificationCenter.default.post(name:.init("OXModStage"),object:0)
        var next = PackPlan()
        for id in seeds {
            var trial = next
            do {
                try await trial.resolve([id],provider:provider,weight:fresh ? weight : nil)
                next = trial
            } catch is PackError where fresh && seeds.count > 1 { next.missing.append(id) }
        }
        guard !next.entries.isEmpty else { throw PackError("Incompatible project or dependency") }
        if all && fresh { try await next.extras(provider,weight:weight) }
        prepared = target; plan = next
    }
    private func install(_ plan:PackPlan) async throws {
        let root = try directory()
        let stage = root.appendingPathComponent(".pack-"+UUID().uuidString)
        defer { try? fm.removeItem(at:stage) }
        try await plan.stage(stage)
        try await Task.detached { try InstanceFiles.mergeMods(stage,root) }.value
        plan.record(root,game:model.current)
        if let active { completed.insert(active) };active = nil
        model.reloadMods();self.plan = nil;message = oxText("Installation complete")
    }
    private func create(archive:URL? = nil,remote:Bool = false,catalog:PackVersion.Asset? = nil) async throws {
        let result = try await Self.createInstance(model:model,target:prepared ?? target,archive:archive,
            remote:remote ? link : nil,digest:digest,catalog:catalog,plan:plan,includeLayout:includeLayout)
        if let active { completed.insert(active) };active = nil
        self.plan = nil;prepared = nil;installer = result.1
        message = oxText("Installation complete")+" · "+result.0
    }
    @MainActor static func createInstance(model:LauncherModel,target:PackTarget,archive:URL?,
        remote:String? = nil,digest:String = "",catalog:PackVersion.Asset? = nil,
        plan:PackPlan? = nil,includeLayout:Bool = false) async throws -> (String,URL?) {
        let fm = FileManager.default
        guard let path = model.call("instances",["root":true])["path"] as? String else { throw StorageFailure.invalid }
        let base = URL(fileURLWithPath:path), uid = UUID().uuidString
        let root = base.appendingPathComponent("ox-"+uid)
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        var committed = false
        defer { if !committed { try? fm.removeItem(at:root) } }
        for dir in PackArchive.folders+["saves","logs","screenshots"] {
            try fm.createDirectory(at:root.appendingPathComponent(dir),withIntermediateDirectories:false)
        }
        defer { if !committed { InstanceFiles.clearTrial(root) } }
        try await Task.detached { try InstanceFiles.beforeMods(root) }.value
        var build = target, pads:Data?
        if archive != nil || remote != nil || catalog != nil {
            let local = root.appendingPathComponent(".download")
            if let catalog {
                guard let hash = catalog.hashes["sha512"],hash.count == 128 else { throw StorageFailure.invalid }
                let data = try await PackHTTP.get(catalog.url,size:catalog.size,sha:hash,max:512<<20)
                try await Task.detached { try data.write(to:local) }.value
            } else if let link = remote {
                let data = try await PackHTTP.get(link,sha:digest.isEmpty ? nil : digest,max:512<<20)
                try await Task.detached { try data.write(to:local) }.value
            }
            let url = archive ?? local
            let scope = url.startAccessingSecurityScopedResource()
            defer { if scope { url.stopAccessingSecurityScopedResource() };if remote != nil || catalog != nil { try? fm.removeItem(at:local) } }
            let zip = try await Task.detached { try PackArchive(url) }.value
            if catalog != nil {
                let meta = try PackIndex.parse(zip.read("modrinth.index.json"))
                let actual = try PackTarget(meta.dependencies)
                guard actual.game == target.game,actual.loader == target.loader else { throw PackError("Incompatible project or dependency") }
            }
            (build,pads) = try await zip.unpack(root,fallback:target,includeLayout:includeLayout)
        } else if let plan { try await plan.stage(root) }
        let (id,jar) = try await build.prepare(base)
        guard model.send("instances",["adopt":uid,"version":id]) else { throw PackError("Cannot save instance") }
        committed = true
        plan?.record(root,game:model.current)

        if let pads,!model.send("save",["name":model.selectedID,"pads":pads]) { throw PackError("Layout not applied") }
        return (id,jar)
    }
    private func pills<T:Hashable>(_ choices:[T], selection:Binding<T>, label:@escaping (T)->String) -> some View {
        HStack(spacing:3) {
            ForEach(choices,id:\.self) { choice in
                let selected = selection.wrappedValue == choice
                Button { selection.wrappedValue = choice } label: {
                    Text(label(choice)).font(.uiText(10)).lineLimit(1).minimumScaleFactor(0.85)
                        .frame(maxWidth:.infinity).frame(minHeight:28)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius:6).fill(p.highlight).opacity(0.72)
                                    .shadow(color:p.accent.opacity(0.26),radius:4)
                            }
                        }
                        .contentShape(Rectangle())
                }.accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.buttonStyle(.plain).padding(3).tile(p)
    }
    private var source:some View {
        VStack(spacing:6) {
            urlRow
            if !fresh || showDigest {
                TextField(oxText(fresh ? "SHA-512 (optional)" : "SHA-512 (required)"),text:$digest)
                    .textFieldStyle(.plain).font(.system(.caption,design:.monospaced))
                    .padding(.horizontal,9).padding(.vertical,6).tile(p)
            }
        }
    }
    private var urlRow:some View {
        HStack {
            TextField("https://",text:$link).keyboardType(.URL)
            if fresh {
                Button { showDigest.toggle() } label: {
                    Label(oxText("Check SHA-512"),systemImage:showDigest ? "chevron.up" : "chevron.down")
                        .fixedSize().foregroundColor(digest.isEmpty ? p.secondary : p.text)
                }
            }
            Button(oxText("Import")) {
                run {
                    if fresh { try await create(remote:true) }
                    else {
                        guard let name = URL(string:link)?.lastPathComponent,PackArchive.safe(name),name.hasSuffix(".jar"),PackVersion.nameMatches(name,game:game),!name.contains("/"),digest.count == 128 else { throw StorageFailure.invalid }
                        let data = try await PackHTTP.get(link,sha:digest)
                        let root = try directory()
                        try await Task.detached {
                            let stage = root.appendingPathComponent(".pack-"+UUID().uuidString)
                            defer { try? FileManager.default.removeItem(at:stage) }
                            try PackHTTP.save(data,stage.appendingPathComponent("mods/"+name))
                            try InstanceFiles.mergeMods(stage,root)
                        }.value
                        message = oxText("Installation complete");model.reloadMods()
                    }
                }
            }.disabled(link.isEmpty)
        }.textFieldStyle(.plain).padding(9).tile(p)
    }
    @ViewBuilder private var tools:some View {
        if fresh {
            HStack {
                TextField("Minecraft",text:$game).textFieldStyle(.plain).padding(8).tile(p).frame(width:125)
                let loaders = ["Fabric","Quilt","Forge","NeoForge"]+(mode == .packs ? ["Vanilla"] : [])
                pills(loaders,selection:$loader) { $0 }
            }
        }
        if mode == .migrate {
            Button(oxText("Migrate mods")) {
                run {
                    let files = try InstanceFiles.list(directory(),"mods",extensions:["jar","disabled"]).filter{$0.lastPathComponent.hasSuffix(".jar") || $0.lastPathComponent.hasSuffix(".jar.disabled")}
                    plan = try await PackPlan.migrate(files,provider:provider);prepared = target
                    if plan?.entries.isEmpty == true { message = oxText("No compatible mods found") }
                }
            }.buttonStyle(.borderedProminent)
        } else {
            if fresh {
                HStack {
                    Toggle(oxText("Include controls"),isOn:$includeLayout).fixedSize()
                    Spacer()
                    ShelfButton(name:"ZIP / MRPACK",icon:"square.and.arrow.down",p:p,primary:true) { picking = true }.buttonStyle(.plain)
                    Button(oxText("Export")) {
                        run {
                            let root = try directory(),id = model.current.version
                            let data = includeLayout ? model.call("layout",[:])["pads"] as? Data : nil
                            share = try await Task.detached { try PackArchive.save(root,version:id,layout:data) }.value
                        }
                    }
                    if let share { ShareLink(item:share) }
                }
                HStack {
                    pills(BuildWeight.allCases,selection:$weight) { oxText($0.rawValue) }
                    Toggle(oxText("All in one"),isOn:$all).fixedSize()
                }
            }
            Text(oxText("Install only trusted archives and JAR files.")).foregroundColor(p.secondary)
            if all { Text(oxText("Requires Iris or Oculus and Heavy weight for shaders.")).font(.caption) }
            source
            if loader != "Vanilla" || mode == .packs {
                HStack {
                    Menu {
                        Button(oxText("Auto")) { scope = "auto" }
                        if loader != "Vanilla" { Button(oxText("Mods")) { scope = "mod" } }
                        Button(oxText("Modpacks")) { scope = "modpack" }
                        Button(oxText("Server plugins")) { scope = "plugin" }
                        Button("GitHub") { scope = "github" }
                    } label: {
                        let title = ["auto":"Auto","mod":"Mods","modpack":"Modpacks","plugin":"Server plugins","github":"GitHub"][scope] ?? "Auto"
                        Label(oxText(title),systemImage:"line.3.horizontal.decrease.circle")
                    }
                    TextField(oxText("Search mods & modpacks…"),text:$query).textFieldStyle(.plain).padding(8).tile(p)
                    Button(oxText("Search")) { run { results = []; results = try await provider.search(query,kind:queryKind);if results.isEmpty { message = oxText("No matches") } } }
                    if fresh && queryKind == "mod" {
                        Button(oxText("Build selection")) { run { try await build(results.filter { $0.compatible != nil }.prefix(weight.limit).map(\.id)) } }.disabled(!results.contains { $0.compatible != nil })
                    }
                }
                .padding(.top,7)
                ForEach(results) { item in
                    if let link = item.external {
                        Button { browser = ImportPage(url:link) } label: {
                            HStack {
                                Text(item.title)
                                SourceBadge(hit:item)
                                Spacer()
                                if let versions = item.versions,let latest = versions.first {
                                    Text("MC "+(versions.contains(game) ? game : latest)).font(.caption.monospacedDigit())
                                }
                                if ["Spigot","Hangar"].contains(item.source) { Text(oxText("Server plugin")) }
                                if item.source == "GitHub" { Text(oxText("Repository")) }
                                Image(systemName:"arrow.up.right")
                            }.padding(10).tile(p)
                        }
                    } else {
                    HStack {
                        Text(item.title);SourceBadge(hit:item);Spacer()
                        if packsQuery && item.both { Text(oxText("Client and server")).font(.caption).padding(4).tile(p) }
                        Text(game+" · "+loader)
                        TransferButton(title:packsQuery ? "Install" : "+ Add to instance",value:running && active == item.id ? meter.fraction : nil,done:completed.contains(item.id)) {
                            if packsQuery { packHit = item }
                            else { active = item.id;run { try await build([item.id]) } }
                        }
                    }.padding(10).tile(p)
                    }
                }
            }
        }
    }
    @ViewBuilder private func review(_ value:PackPlan) -> some View {
        HStack {
            Text(oxText("Compatible")+" · "+game+" · "+loader).bold()
            Spacer()
            Text(ByteCountFormatter.string(fromByteCount:Int64(value.bytes),countStyle:.file))
            Button(oxText("Cancel")) { active = nil;plan = nil; prepared = nil }
            TransferButton(title:fresh ? "New Instance" : "+ Add to instance",value:running ? meter.fraction : nil) { run { if fresh { try await create() } else { try await install(value) } } }
                .buttonStyle(.borderedProminent).disabled(value.entries.isEmpty)
        }
        if !value.missing.isEmpty { Text(oxText("Not migrated or skipped")+"\n"+value.missing.joined(separator:"\n")).foregroundColor(p.secondary) }
        ForEach(value.entries.keys.sorted(),id:\.self) { name in
            if let version = value.entries[name],let asset = version.file {
                HStack {
                    Image(systemName:"checkmark.circle.fill").foregroundColor(p.accent)
                    Text(name);Spacer();Text(version.version_number)
                    Text(ByteCountFormatter.string(fromByteCount:Int64(asset.size),countStyle:.file))
                }.padding(9).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:10))
            }
        }
    }
    var body:some View {
        VStack {
            HStack {
                Button { dismiss() } label: {
                    Label(oxText("Back"),systemImage:"chevron.left").frame(minHeight:28)
                }
                Spacer();Text(oxText(fresh ? mode.rawValue : "Mods")).font(.brandPixel(15,bold:true));Spacer()
                if mode != .migrate && plan == nil && installer == nil {
                    Button(oxText("Browser")) { browser = ImportPage() }
                }
                if loader == "Fabric" && mode != .migrate {
                    Menu {
                        Button(oxText("Fabric optimization")) { run { try await build(["sodium","lithium","ferrite-core"]) } }
                    } label: { Image(systemName:"ellipsis.circle").padding(5) }
                }
                if !fresh { Text(game+" · "+loader).font(.caption.monospacedDigit()).foregroundColor(p.secondary) }
                if running { ProgressView() }
            }
            Rectangle().fill(p.line).frame(height:0.5)
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if !message.isEmpty { Text(message).textSelection(.enabled) }
                    if let installer {
                        Text(oxText("Loader setup requires restarting the launcher."))
                        Button(oxText("Finish loader installation")) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline:.now()+0.6) { model.send("instances",["installer":installer.path]) }
                        }.buttonStyle(.borderedProminent)
                    } else if let plan { review(plan) } else { tools }
                }.padding(8)
            }
        }
        .padding(.horizontal,18).padding(.vertical,8)
        .background(p.background.ignoresSafeArea()).tint(p.accent).foregroundColor(p.text)
        .font(.system(size:13,weight:.medium)).buttonStyle(.bordered).controlSize(.small)
        .toggleStyle(CompactSwitch(p:p)).autocorrectionDisabled().textInputAutocapitalization(.never)
        .disabled(running).interactiveDismissDisabled(running)
        .onAppear {
            guard game.isEmpty else { return }
            game = model.current.release
            if !fresh { loader = model.current.loader }
            if mode == .browse || mode == .packs {
                query = model.catalogQuery
                model.catalogQuery = ""
                if !query.isEmpty { run { results = try await provider.search(query,kind:queryKind);if results.isEmpty { message = oxText("No matches") } } }
            }
        }
        .confirmationDialog(oxText("Install modpack in a new instance?"),isPresented:Binding(get:{packHit != nil},set:{if !$0 { packHit = nil }}),titleVisibility:.visible,presenting:packHit) { hit in
            Button(oxText("New Instance")) { run {
                guard let version = hit.compatible,version.supports(provider.target,"modpacks"),let asset = version.file else { throw StorageFailure.invalid }
                active = hit.id;defer { active = nil }
                try await create(catalog:asset)
            } }
        } message: { hit in Text(hit.title+" · "+game+" · "+loader) }
        .fullScreenCover(item:$browser) { page in
            WebImportView(model:model,page:page,target:target) { jar in installer = jar }
        }
        .onChange(of:scope) { _ in results = [] }
        .onChange(of:query) { _ in results = [] }
        .onChange(of:game) { _ in results = [];completed = [] }.onChange(of:loader) { _ in results = [];completed = [];scope = "auto" }
        .fileImporter(isPresented:$picking,allowedContentTypes:[.data]) { result in
            if case .success(let url) = result { run { try await create(archive:url) } }
        }
    }
}
