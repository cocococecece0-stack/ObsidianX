import SwiftUI
import UniformTypeIdentifiers

struct CollectionPage: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var theme: ThemeManager
    var p: OXPalette { theme.palette }
    var body: some View {
        Group {
            switch model.route {
            case .instances: BuildShelf(model:model,p:p)
            case .servers: ServersView(model:model,p:p)
            case .mods: PackShelf(model:model,p:p)
            case .controls: TouchShelf(model:model,p:p)
            case .worlds: WorldShelf(model:model,p:p)
            case .theme: StyleShelf(model:model,theme:theme)
            case .settings: PreferenceShelf(model:model,theme:theme)
            case .play: EmptyView()
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .toggleStyle(CompactSwitch(p:p))
        .buttonStyle(.plain)
        .font(.system(size:11.5,weight:.medium))
        .tint(p.accent)
        .disabled(model.busy)
    }
}

struct ShelfHeader<Actions:View>: View {
    let page: LauncherRoute
    let actions: Actions
    init(_ page: LauncherRoute,@ViewBuilder actions:()->Actions) {
        self.page = page
        self.actions = actions()
    }
    var body: some View {
        HStack(spacing:8) {
            Text(oxText(page.rawValue)).font(.brandPixel(15,bold:true)).layoutPriority(1)
            Spacer(minLength:2)
            actions
        }.frame(height:32)
    }
}

struct ShelfTabs: View {
    let labels: [String]
    @Binding var index: Int
    let p: OXPalette
    var body: some View {
        HStack(spacing:3) {
            ForEach(labels.indices,id:\.self) { n in
                Button { index = n } label: {
                    Text(labels[n]).font(.uiText(10)).frame(maxWidth:.infinity).frame(height:25)
                        .background(p.highlight.opacity(n == index ? 0.55 : 0),in:RoundedRectangle(cornerRadius:6))
                        .contentShape(Rectangle())
                }.accessibilityAddTraits(n == index ? .isSelected : [])
            }
        }.padding(3).tile(p)
    }
}

struct ShelfButton: View {
    let name: String
    let icon: String
    let p: OXPalette
    var primary = false
    let action: ()->Void
    var body: some View {
        Button(action:action) {
            HStack(spacing:5) {
                Image(systemName:icon)
                if !name.isEmpty { Text(name).font(.uiText(10)) }
            }.font(.system(size:11,weight:.semibold)).padding(.horizontal,9).frame(height:28)
             .background(p.highlight.opacity(primary ? 1 : 0)).tile(p)
        }.accessibilityLabel(name.isEmpty ? oxText("More") : name)
    }
}

struct ShelfCard: ViewModifier {
    @AppStorage("ox.radius") var radius = 16.0
    @AppStorage("ox.glow") var glow = 60.0
    let p: OXPalette
    var active: Bool
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:CGFloat(radius),style:.continuous)
        content.modifier(WallpaperCard(shape:shape,p:p))
            .background(p.accent.opacity(active ? glow/500 : 0),in:shape)
            .overlay(shape.strokeBorder(active ? p.accent : p.line,lineWidth:active ? 1.5 : 0.5))
            .shadow(color:p.accent.opacity(active ? glow/350 : 0),radius:6)
    }
}
extension View {
    func shelf(_ p: OXPalette,_ active:Bool = false) -> some View {
        modifier(ShelfCard(p:p,active:active))
    }
}

struct CurrentMenu: View {
    @ObservedObject var model:LauncherModel
    @AppStorage("ox.streamer") var hidden = false
    let p:OXPalette
    var body: some View {
        Menu {
            ForEach(Array(model.instances.enumerated()),id:\.element.id) { i,game in
                Button(hidden ? oxText("Instance %@", String(i+1)) : game.displayName) { model.select(game.id) }
            }
        } label: {
            HStack {
                Image(systemName:model.current.symbol)
                Text(hidden ? model.current.loader : model.current.displayName).frame(maxWidth:140)
                Image(systemName:"chevron.down")
            }.padding(7).tile(p)
        }
    }
}

struct BuildShelf: View {
    @ObservedObject var model: LauncherModel
    let p: OXPalette
    @State private var search = ""
    @State private var filter = 0
    @AppStorage("ox.streamer") var hidden = false
    @State private var card:GameInstance?
    @State private var favorite = ""
    @State private var stats = [String:String]()
    private var matches: [GameInstance] {
        model.instances.filter { item in
            let snapshot = item.version.contains("snapshot") || item.version.range(of:"[0-9]{2}w[0-9]{2}",options:.regularExpression) != nil
            let label = (hidden ? "" : item.displayName) + " " + item.loader + " " + item.version
            return (search.isEmpty || label.localizedCaseInsensitiveContains(search)) &&
                [true,item.loader != "Vanilla",item.loader == "Vanilla" && !snapshot,snapshot][filter]
        }
    }
    var body: some View {
        VStack(spacing:9) {
            ShelfHeader(.instances) {
                HStack {
                    Image(systemName:"magnifyingglass")
                    TextField(oxText("Search instances..."),text:$search).autocorrectionDisabled()
                }.padding(7).frame(width:166).tile(p)
                ShelfButton(name:oxText("New Instance"),icon:"plus",p:p,primary:true) { model.send("instances") }
                    .disabled(hidden)
            }
            HStack(spacing:6) {
                ForEach(Array([oxText("All"),oxText("Modded"),"Vanilla",oxText("Snapshots")].enumerated()),id:\.offset) { i,title in
                    Button(title) { filter = i }.padding(.horizontal,12).frame(height:25)
                        .background(p.highlight.opacity(filter == i ? 1 : 0)).background(p.panel).clipShape(Capsule())
                }
                Spacer()
                Menu { Button(oxText("Build workshop")) { model.workshop = .packs }; Button(oxText("Migrate mods")) { model.workshop = .migrate } } label: { Image(systemName:"shippingbox.fill").padding(6).tile(p) }.disabled(hidden || model.busy)
                Button(oxText("Versions")) { model.send("versions") }.padding(6).tile(p)
                Button(oxText("Diff & Files")) { model.detail = .library }.padding(6).tile(p)
            }
            ScrollView {
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
                    ForEach(matches) { item in build(item) }
                }.padding(2)
                if matches.isEmpty { Text(oxText("No matching instances")).foregroundColor(p.secondary).padding() }
            }.scrollDismissesKeyboard(.interactively)
        }.sheet(item:$card) { item in
            if let root = model.directory(item.id) { InstanceCard(model:model,item:item,root:root,p:p) }
        }.task(id:model.instances) {
            let played = model.instances.compactMap { item -> (String,Double)? in
                guard let root = model.directory(item.id) else { return nil }
                return (item.id,SessionBook.total(root))
            }
            if let best = played.max(by:{$0.1 < $1.1}),best.1>0 { favorite = best.0 }
        }
    }

    func build(_ item:GameInstance) -> some View {
        let active = model.current.id == item.id
        let block = ["Fabric":0,"Vanilla":1,"Forge":3,"NeoForge":3][item.loader] ?? 2
        return VStack(spacing:9) {
            HStack {
                Button { model.select(item.id) } label: {
                    HStack(spacing:10) {
                        model.artwork("OXUIBlock\(block)",small:true).resizable().scaledToFit().frame(width:42,height:42)
                        VStack(alignment:.leading,spacing:5) {
                            Text(hidden ? item.loader : (favorite == item.id ? "★ " : "")+item.displayName).font(.uiText(12,bold:true))
                            Text(item.loader + " · " + item.release).foregroundColor(p.secondary)
                            if !hidden, let root = model.directory(item.id),let date = SessionBook.rows(root).first?["start"] as? Date {
                                Text(date.formatted(date:.numeric,time:.shortened)).font(.caption2)
                            }
                        }
                        Spacer()
                    }.contentShape(Rectangle())
                }
                Menu {
                    ForEach(GraphicsProfile.allCases,id:\.self) { preset in
                        Button(oxText(preset.rawValue)) {
                            guard let root = model.directory(item.id) else { return }
                            do { try preset.apply(root) } catch { model.error = error.localizedDescription }
                        }
                    }
                    LayoutPicker(model:model,instance:item.id)
                    Button(oxText("Share build card")) { card = item }.disabled(hidden)
                    Button(oxText("Select")) { model.select(item.id) }
                    Button(oxText("Mods & Packs")) { if model.send("select",["name":item.id]) { model.open(.mods) } }
                    Button(oxText("Saves & Worlds")) { if model.send("select",["name":item.id]) { model.open(.worlds) } }
                    Button(oxText("Versions")) { if model.send("select",["name":item.id]) { model.send("versions") } }
                } label: { Image(systemName:"ellipsis").padding(7) }
            }
            Rectangle().fill(p.line).frame(height:1)
            HStack {
                Image(systemName:"externaldrive")
                Text(stats[item.id] ?? "…").monospacedDigit().foregroundColor(p.secondary)
                Spacer()
                ShelfButton(name:oxText("Play"),icon:"play.fill",p:p,primary:active) {
                    guard active || model.send("select",["name":item.id]) else { return }
                    model.open(.play)
                    model.send("launch")
                }.buttonStyle(OXPress()).disabled(!model.ready)
            }
        }.padding(13).frame(height:117).shelf(p,active)
        .task(id:item.id) {
            guard let root = model.directory(item.id) else { stats[item.id] = "—"; return }
            let label = await Task.detached(priority:.utility) {
                let mods = (try? InstanceFiles.list(root,"mods",extensions:["jar"])) ?? []
                let bytes = mods.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0) }
                let count = oxText("Mods")+" "+String(mods.count)
                return count + " · " + (bytes == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file))
            }.value
            let time = SessionBook.duration(SessionBook.total(root))
            if !Task.isCancelled { stats[item.id] = label+" · "+time }
        }
    }
}

struct PackShelf: View {
    @ObservedObject var model:LauncherModel
    let p:OXPalette
    @State var tab = 0
    @AppStorage("ox.streamer") private var hideNames = false
    @State var picking = false
    @State var files = [String:Bool]()
    @State var search = ""
    @State private var browser:ImportPage?
    @State private var findPacks = false
    @State private var maintenance = false
    @State var metadata = [String:String]()
    @State var incoming:URL?
    var category:String { tab < 0 ? "modpacks" : ["mods","resourcepacks","shaderpacks"][tab] }

    func reload() {
        guard tab >= 0 else { files = [:];return }
        let result = model.call("list",["kind":category])
        files = result["files"] as? [String:Bool] ?? [:]
        metadata = [:]
        if let root = model.directory(model.selectedID) {
            let snapshot = files,kind = category,game = model.current
            Task {
                let info = await Task.detached(priority:.utility) {
                    var rows = [String:String]()
                    for (name,on) in snapshot {
                        let file = root.appendingPathComponent(kind+"/"+name+(on ? "" : ".disabled"))
                        guard let size = try? InstanceFiles.checked(file).resourceValues(forKeys:[.fileSizeKey]).fileSize else { continue }
                        var detail = ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file)
                        if kind == "mods" {
                            let key = "ox.checked."+file.path
                            let other = on ? key+".disabled" : String(key.dropLast(9))
                            if let record = UserDefaults.standard.stringArray(forKey:key) ?? UserDefaults.standard.stringArray(forKey:other),
                               record.count == 4,record[0] == game.release,record[1] == game.loader,size <= 67108864,
                               let data = try? Data(contentsOf:file,options:.mappedIfSafe),PackHTTP.hash(data) == record[3] {
                                detail += " · "+record[2]+" · "+oxText("Compatible")
                            } else { detail += " · "+oxText("Unverified") }
                        }
                        rows[name] = detail
                    }
                    return rows
                }.value
                if model.current == game && kind == category && files == snapshot { metadata = info }
            }
        }
        if let reason = result["error"] as? String { model.error = reason }
    }
    var body:some View {
        VStack(spacing:9) {
            ShelfHeader(.mods) { ShelfButton(name:oxText("Updates and translations"),icon:"arrow.triangle.2.circlepath",p:p) { maintenance = true }; CurrentMenu(model:model,p:p) }
            ShelfTabs(labels:[oxText("Modpacks"),oxText("Mods"),oxText("Texture packs"),oxText("Shaders")],index:Binding(get:{ tab+1 },set:{ tab = $0-1 }),p:p)
            HStack {
                TextField(oxText("Search"),text:$search).padding(8).tile(p).autocorrectionDisabled()
                Button(oxText("Browser")) { browser = ImportPage() }.padding(8).tile(p)
                Button(oxText("Search online")) {
                    if tab < 0 { model.catalogQuery = search; model.workshop = .packs }
                    else if tab == 0 { model.catalogQuery = search; model.send("catalog") }
                    else { findPacks = true }
                }.padding(8).tile(p).disabled(tab == 0 && model.current.loader == "Vanilla")
            }
            Group {
                ScrollView {
                    LazyVStack(spacing:6) {
                        let names = files.keys.sorted().filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
                        if tab < 0 {
                            ForEach(model.instances.filter { search.isEmpty || (hideNames ? $0.release : $0.displayName).localizedCaseInsensitiveContains(search) }) { game in
                                Button { model.select(game.id) } label: { HStack { Text(hideNames ? oxText("Private") : game.displayName);Spacer();Text(game.release+" · "+game.loader);Text(oxText("Installed")) }.padding(10).tile(p) }.buttonStyle(OXPress())
                            }
                        } else if names.isEmpty {
                            Text(oxText("No matching files in %@/", String(category))).foregroundColor(p.secondary).padding(.top,44)
                        }
                        ForEach(names,id:\.self) { file in pack(file) }
                    }
                }
                if tab > 0 { Text(oxText("Make a ZIP available here, then activate it in the game.")).foregroundColor(p.secondary) }
                HStack {
                    if tab == 0 { Button(oxText("Trial launch")) { model.send("launch",["trial":true]) }.padding(6).tile(p) }
                    ShelfButton(name:oxText("Diff & QR"),icon:"square.on.square",p:p) { model.detail = .library }
                    if tab < 0 { Button(oxText("Build workshop")) { model.workshop = .packs } } else { ShelfButton(name:tab == 0 ? oxText("Import (.jar)") : oxText("Import (.zip)"),icon:"plus",p:p,primary:true) { picking = true } }
                }
            }
        }
        .fullScreenCover(item:$browser,onDismiss:{ reload();model.reloadMods() }) { page in
            WebImportView(model:model,page:page,target:PackTarget(model.current.release,model.current.loader))
        }
        .sheet(isPresented:$findPacks,onDismiss:{reload()}) {
            if let root = model.directory(model.selectedID) { PackSearch(root:root,target:model.current,folder:category,initial:search) }
        }
        .sheet(isPresented:$maintenance,onDismiss:{reload();model.reloadMods()}) {
            if let root = model.directory(model.selectedID) { ModMaintenance(root:root,target:model.current) }
        }
        .onChange(of:model.workshop) { _ in reload() }.onAppear { reload() }
        .onChange(of:model.selectedID) { _ in reload() }
        .onChange(of:tab) { _ in reload() }
        .fileImporter(isPresented:$picking,allowedContentTypes:[.data]) { result in
            if case .success(let file) = result { incoming = file }
        }
        .alert(oxText("Import into selected instance?"),isPresented:Binding(get:{ incoming != nil },set:{ if !$0 { incoming = nil } }),presenting:incoming) { file in
            Button(oxText("Cancel"),role:.cancel) {}
            Button(oxText("Import")) { install(file) }
        } message: { file in Text(file.lastPathComponent + oxText("\nOnly install files from trusted authors.")) }
    }

    func pack(_ file:String) -> some View {
        let key = file.lowercased()
        let icon = key.contains("sodium") ? "bolt.fill" : key.contains("iris") ? "camera.aperture" : key.contains("lithium") ? "leaf.fill" : tab == 2 ? "sun.max.fill" : "shippingbox.fill"
        return HStack(spacing:10) {
            Image(systemName:icon).frame(width:30,height:30).background(key.contains("sodium") ? Color.green : p.accent,in:RoundedRectangle(cornerRadius:8))
            VStack(alignment:.leading,spacing:3) {
                Text((file as NSString).deletingPathExtension).font(.uiText(11,bold:true)).truncationMode(.middle)
                Text(metadata[file] ?? "").font(.system(size:10).monospacedDigit()).foregroundColor(p.secondary)
            }
            Spacer()
            Text(model.current.release).font(.system(size:10,design:.monospaced)).foregroundColor(p.secondary).frame(maxWidth:100)
            Toggle(file,isOn:Binding(get:{files[file] == true},set:{ value in
                if model.send("toggle",["kind":category,"file":file,"enabled":value,"name":model.selectedID]) { reload() }
            })).labelsHidden().frame(width:36)
        }.padding(.horizontal,13).frame(height:48).shelf(p)
    }

    func install(_ file:URL) {
        guard let root = model.directory(model.selectedID) else { model.error = oxText("Missing instance"); return }
        let folder = category
        model.working = true
        Task { @MainActor in
            defer { model.working = false; reload() }
            do { try await Task.detached { try ShelfStorage.install(file,root,folder) }.value }
            catch { model.error = error.localizedDescription }
        }
    }
}

enum GraphicsProfile:String,CaseIterable {
    case pvp = "PvP / Max FPS", balanced = "Balanced", quality = "Quality / Shaders", restore = "Restore options"
    func apply(_ root:URL) throws {
        let file = try ShelfStorage.child(root,"options.txt")
        let backup = try ShelfStorage.child(root,"options.txt.pre-obsidian")
        let marker = try ShelfStorage.child(root,"options.txt.ox-graphics")
        let fm = FileManager.default
        if self == .restore {
            let bytes = try InstanceFiles.contents(backup)
            try bytes.write(to:file,options:.atomic)
            if fm.fileExists(atPath:marker.path) { try fm.removeItem(at:marker) }
            return
        }
        let original = fm.fileExists(atPath:file.path) ? try InstanceFiles.contents(file) : Data()
        guard let source = String(data:original,encoding:.utf8) else { throw StorageFailure.invalid }
        if !fm.fileExists(atPath:backup.path) { try original.write(to:backup,options:.atomic) }
        let i = self == .pvp ? 0 : self == .balanced ? 1 : 2
        let values = ["graphicsMode":["0","1","1"],"fancyGraphics":["false","true","true"],
                      "particles":["2","1","0"],"renderDistance":["4","8","12"],"simulationDistance":["5","5","8"],
                      "entityShadows":["false","false","true"],"mipmapLevels":["0","2","4"],
                      "biomeBlendRadius":["0","2","4"],"renderClouds":["false","fast","true"]]
        var lines = source.components(separatedBy:.newlines).filter { !($0.isEmpty || values[$0.components(separatedBy:":")[0]] != nil) }
        lines += values.keys.sorted().map { $0+":"+values[$0]![i] }
        try Data((lines.joined(separator:"\n")+"\n").utf8).write(to:file,options:.atomic)
        try Data(rawValue.utf8).write(to:marker,options:.atomic)
    }
}
