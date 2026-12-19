import SwiftUI
import UniformTypeIdentifiers

enum ShelfStorage {
    static let fm = FileManager.default
    static func child(_ dir: URL,_ name:String) throws -> URL {
        guard !name.isEmpty, name.utf16.count <= 180, !name.hasPrefix("."),
              !name.contains(".."), !name.contains("/"), !name.contains("\\"),
              !name.contains(":") else { throw StorageFailure.invalid }
        return try InstanceFiles.checked(dir.appendingPathComponent(name))
    }

    static func install(_ file:URL,_ root:URL,_ folder:String) throws {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let jar = folder == "mods"
        guard ["mods","resourcepacks","shaderpacks"].contains(folder),
              file.pathExtension.lowercased() == (jar ? "jar" : "zip"),
              file.lastPathComponent.utf16.count <= 171,
              try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]).isRegularFile == true else { throw StorageFailure.invalid }
        let dir = try child(root,folder)
        let target = try child(dir,file.lastPathComponent)
        guard try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else { throw StorageFailure.invalid }
        guard !fm.fileExists(atPath:target.path), !fm.fileExists(atPath:target.path + ".disabled") else { throw StorageFailure.changed }
        if jar { try InstanceFiles.beforeMods(root) }
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        let scratch = dir.appendingPathComponent("." + UUID().uuidString)
        defer { try? fm.removeItem(at:scratch) }
        try fm.copyItem(at:file,to:scratch)
        _ = try InstanceFiles.checked(scratch)
        let handle = try FileHandle(forReadingFrom:scratch)
        defer { try? handle.close() }
        guard try handle.read(upToCount:4) == Data([80,75,3,4]) else { throw StorageFailure.invalid }
        try fm.moveItem(at:scratch,to:target)
    }

    static func size(_ dir:URL) throws -> Int64 {
        var failure:Error?
        let keys:Set<URLResourceKey> = [.isSymbolicLinkKey,.isRegularFileKey,.isDirectoryKey,.fileSizeKey]
        guard let items = fm.enumerator(at:dir,includingPropertiesForKeys:Array(keys),errorHandler:{ _,err in failure = err; return false }) else { throw StorageFailure.invalid }
        var total:Int64 = 0
        for case let url as URL in items {
            let v = try url.resourceValues(forKeys:keys)
            guard v.isSymbolicLink != true, v.isDirectory == true || v.isRegularFile == true else { throw StorageFailure.invalid }
            total += Int64(v.fileSize ?? 0)
        }
        if let failure { throw failure }
        return total
    }

    static func validate(_ dir:URL) throws {
        let v = try dir.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard v.isDirectory == true, v.isSymbolicLink != true,
              try dir.appendingPathComponent("level.dat").resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true else { throw StorageFailure.invalid }
    }

    static func copyTree(_ source:URL,_ destination:URL) throws {
        let from = source.resolvingSymlinksInPath().path + "/"
        guard !destination.resolvingSymlinksInPath().path.hasPrefix(from),
              !fm.fileExists(atPath:destination.path) else { throw StorageFailure.changed }
        _ = try size(source)
        let parent = destination.deletingLastPathComponent()
        try fm.createDirectory(at:parent,withIntermediateDirectories:true)
        let scratch = parent.appendingPathComponent(".pending-" + UUID().uuidString)
        defer { try? fm.removeItem(at:scratch) }
        try fm.copyItem(at:source,to:scratch)
        _ = try size(scratch)
        try fm.moveItem(at:scratch,to:destination)
    }

    static func importWorld(_ file:URL,_ root:URL) throws {
        let scope = file.startAccessingSecurityScopedResource()
        defer { if scope { file.stopAccessingSecurityScopedResource() } }
        try validate(file)
        try copyTree(file,child(child(root,"saves"),file.lastPathComponent))
    }
    static func worldCopy(_ root:URL,_ name:String,remove:Bool) throws {
        let from = try child(child(root,"saves"),name)
        try validate(from)
        let base = try child(root,remove ? "ObsidianX-Trash" : "World-Backups")
        let dir = base.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        let to = try child(dir,name)
        if remove { try fm.moveItem(at:from,to:to) }
        else { try copyTree(from,to) }
    }

    // One-way snapshots only. Never merge two live save trees.
    static func beforeLaunch(_ root:URL) throws {
        let prefs = UserDefaults.standard
        let local = prefs.bool(forKey:"ox.world.auto")
        let bookmark = prefs.data(forKey:"ox.world.export")
        guard local || bookmark != nil else { return }
        let from = try child(root,"saves")
        guard fm.fileExists(atPath:from.path) else { return }
        let stamp = "OX-" + String(Int(Date().timeIntervalSince1970)) + "-" + UUID().uuidString
        if local { try InstanceFiles.worlds(root) }
        if let bookmark {
            var stale = false
            let folder = try URL(resolvingBookmarkData:bookmark,options:[],relativeTo:nil,bookmarkDataIsStale:&stale)
            guard !stale, folder.startAccessingSecurityScopedResource() else { throw StorageFailure.invalid }
            defer { folder.stopAccessingSecurityScopedResource() }
            try copyTree(from,folder.appendingPathComponent(stamp))
        }
    }
}

struct WorldShelf: View {
    @ObservedObject var model:LauncherModel
    let p:OXPalette
    @AppStorage("ox.world.auto") var automatic = false
    @AppStorage("ox.streamer") var hidden = false
    @State private var cloud = UserDefaults.standard.data(forKey:"ox.world.export") != nil
    @State private var chooseCloud = false
    @State private var picking = false
    @State private var names = [String]()
    @State private var target = ""
    @State private var replacement = ""
    @State private var rename = false
    @State private var internalName = false
    @State private var details = false
    @State private var failed = Set<String>()
    @State private var backups = false
    @State private var revision = UUID()
    @State private var deleting = false
    @State private var info = ""
    func reload() {
        let reply = model.call("list",["kind":"saves"])
        names = (reply["files"] as? [String:Bool] ?? [:]).keys.sorted()
        if let reason = reply["error"] as? String { model.error = reason }
    }

    func run(_ message:String,_ work:@escaping(URL)throws->Void) {
        guard let root = model.directory(model.selectedID) else { model.error = oxText("No instance"); return }
        model.working = true
        Task { @MainActor in
            defer { model.working = false; reload() }
            do { try await Task.detached(priority:.utility) { try work(root) }.value; info = message }
            catch { model.error = error.localizedDescription }
        }
    }

    var body: some View {
        VStack(spacing:10) {
            ShelfHeader(.worlds) {
                CurrentMenu(model:model,p:p)
                Button(oxText("Backups")) { backups = true }.disabled(hidden)
                ShelfButton(name:oxText("Import World"),icon:"plus",p:p,primary:true) { chooseCloud = false; picking = true }.disabled(hidden)
            }
            ScrollView {
                LazyVStack(spacing:8) {
                    if names.isEmpty { Text(oxText("Select a world folder containing level.dat to import.")).padding(.top,35).foregroundColor(p.secondary) }
                    ForEach(names,id:\.self) { name in
                        HStack(spacing:8) {
                            WorldLabel(fallback:model.artwork("OXUIBlock1",small:true),root:model.directory(model.selectedID),name:name,hidden:hidden,p:p)
                            Spacer()
                            Button { target = name;details = true } label: {
                                Image(systemName:failed.contains(name) ? "wrench.and.screwdriver.fill" : "note.text").foregroundColor(failed.contains(name) ? .orange : p.text).padding(8).tile(p)
                            }.accessibilityLabel(oxText(failed.contains(name) ? "Check level.dat" : "World details"))
                            ShelfButton(name:oxText("Backup"),icon:"archivebox",p:p) { run(oxText("Saved to World-Backups")) { try ShelfStorage.worldCopy($0,name,remove:false) } }
                            ShelfButton(name:oxText("Rename"),icon:"pencil",p:p) { target = name; replacement = name; internalName = false; rename = true }
                            ShelfButton(name:oxText("Delete"),icon:"trash",p:p) { target = name; deleting = true }.foregroundColor(p.pink)
                        }.padding(9).frame(height:68).shelf(p).disabled(hidden)
                    }
                }.id(model.selectedID + revision.uuidString)
            }
            HStack(spacing:20) {
                Toggle(oxText("Auto-Backup"),isOn:$automatic)
                Toggle(oxText("Cloud Sync · export"),isOn:Binding(get:{cloud},set:{ value in
                    if value { chooseCloud = true; picking = true }
                    else { UserDefaults.standard.removeObject(forKey:"ox.world.export"); cloud = false }
                })).disabled(hidden)
            }.padding(11).shelf(p)
            Text(info.isEmpty ? oxText("Before launch · 3 local copies · Cloud exports to a chosen folder without pruning") : info)
                .foregroundColor(p.secondary).font(.system(size:10))
        }.onAppear { reload() }.onChange(of:model.selectedID) { _ in info = ""; reload() }
        .task(id:[model.selectedID] + names) {
            failed = []
            guard let root = model.directory(model.selectedID) else { return }
            let list = names
            let issues = await Task.detached(priority:.utility) { WorldFixer.failedWorlds(root,list) }.value
            if !Task.isCancelled { failed = issues }
        }
        .fileImporter(isPresented:$picking,allowedContentTypes:[.folder]) { result in
            guard case .success(let url) = result else { return }
            if !chooseCloud { run(oxText("World imported")) { try ShelfStorage.importWorld(url,$0) }; return }
            guard url.startAccessingSecurityScopedResource() else { model.error = oxText("Folder access denied"); return }
            defer { url.stopAccessingSecurityScopedResource() }
            do {
                let data = try url.bookmarkData(options:.minimalBookmark,includingResourceValuesForKeys:nil,relativeTo:nil)
                UserDefaults.standard.set(data,forKey:"ox.world.export")
                cloud = true
            } catch { model.error = error.localizedDescription }
        }
        .sheet(isPresented:$backups,onDismiss:{ revision = UUID(); reload(); model.reloadMods() }) {
            if let root = model.directory(model.selectedID) { SnapshotBrowser(root:root) }
        }
        .sheet(isPresented:$details,onDismiss:{ revision = UUID();reload() }) {
            if let root = model.directory(model.selectedID) { WorldDetails(root:root,name:target) }
        }
        .sheet(isPresented:$rename) {
            ScrollView {
                VStack(spacing:14) {
                    Text(oxText("Rename save folder")).bold()
                    TextField(oxText("Folder"),text:$replacement).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                    Toggle(oxText("Update title in level.dat"),isOn:$internalName)
                    HStack {
                        Button(oxText("Cancel")) { rename = false }
                        Spacer()
                        Button(oxText("Rename")) {
                            let old = target, new = replacement, update = internalName
                            rename = false
                            run(oxText("Save folder renamed")) { root in
                                let saves = try ShelfStorage.child(root,"saves")
                                let source = try ShelfStorage.child(saves,old)
                                let dest = try ShelfStorage.child(saves,new)
                                try ShelfStorage.validate(source)
                                if old != new && FileManager.default.fileExists(atPath:dest.path) { throw StorageFailure.changed }
                                let original = update ? try WorldNBT.read(source) : Data()
                                let bytes = update ? try WorldNBT(original).renamed(new) : Data()
                                if update { try ShelfStorage.worldCopy(root,old,remove:false) }
                                if old != new { try FileManager.default.moveItem(at:source,to:dest) }
                                do {
                                    if update {
                                        guard try WorldNBT.read(dest) == original else { throw StorageFailure.changed }
                                        try bytes.write(to:ShelfStorage.child(dest,"level.dat"),options:.atomic)
                                    }
                                } catch {
                                    if old != new { try FileManager.default.moveItem(at:dest,to:source) }
                                    throw error
                                }
                            }
                        }.disabled(replacement.isEmpty || (target == replacement && !internalName))
                    }
                }.padding()
            }
        }
        .alert(oxText("Move %@ to ObsidianX-Trash?", String(target)),isPresented:$deleting) {
            Button(oxText("Cancel"),role:.cancel) {}
            Button(oxText("Move to Trash"),role:.destructive) {
                let old = target
                run(oxText("Moved to ObsidianX-Trash")) { try ShelfStorage.worldCopy($0,old,remove:true) }
            }
        }
    }
}

private struct WorldLabel: View {
    let fallback:Image
    let root:URL?
    let name:String
    let hidden:Bool
    let p:OXPalette
    @State private var bytes = "…"
    @State private var metadata = ""
    @State private var image:UIImage?
    var body:some View {
        HStack {
            if let image, !hidden {
                Image(uiImage:image).resizable().scaledToFill().frame(width:72,height:48).clipShape(RoundedRectangle(cornerRadius:7))
            } else { fallback.resizable().scaledToFit().frame(width:58,height:42) }
            VStack(alignment:.leading,spacing:5) {
                Text(hidden ? oxText("World") : name).font(.uiText(11,bold:true)).truncationMode(.middle)
                if !hidden { Text(metadata).font(.caption2) }
                Text(bytes).monospacedDigit().foregroundColor(p.secondary)
            }
        }.task(id:name) {
            guard let root, let folder = try? ShelfStorage.child(root.appendingPathComponent("saves"),name) else { return }
            let result = await Task.detached(priority:.utility) {
                let meta = try? WorldNBT(WorldNBT.read(folder))
                let date = try? folder.appendingPathComponent("level.dat").resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
                return (try? ShelfStorage.size(folder),try? InstanceFiles.contents(folder.appendingPathComponent("icon.png")),meta?.mode,date)
            }.value
            let modes = [0:oxText("Survival"),1:oxText("Creative"),2:oxText("Adventure"),3:oxText("Spectator")]
            metadata = result.2 == nil ? oxText("Check level.dat") : (modes[result.2 ?? -1] ?? "—") + " · " + (result.3?.formatted(date:.numeric,time:.omitted) ?? "—")
            bytes = result.0.map { ByteCountFormatter.string(fromByteCount:$0,countStyle:.file) } ?? "—"
            if let data = result.1, let icon = UIImage(data:data), icon.size.width <= 512, icon.size.height <= 512 { image = icon }
        }
    }
}

private struct WorldDetails:View {
    let root:URL, name:String
    @Environment(\.dismiss) private var dismiss
    @State private var notes = ""
    @State private var status = ""
    @State private var canFix = false
    @State private var loaded = false
    @State private var working = false
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                HStack { Text(name).bold();Spacer();Button(oxText("Back")) { dismiss() } }
                Text(status).monospacedDigit().textSelection(.enabled)
                if canFix {
                    Button(oxText("Back up and repair world")) {
                        working = true
                        Task {
                            defer { working = false }
                            do {
                                try await Task.detached { try WorldFixer.repair(root,name) }.value
                                status = oxText("Saved to World-Backups");canFix = false
                            } catch { status = error.localizedDescription }
                        }
                    }.buttonStyle(.borderedProminent)
                }
                Text(oxText("Local notes")).bold()
                TextEditor(text:$notes).frame(height:80).disabled(!loaded)
                Button(oxText("Save")) {
                    do {
                        let url = try ShelfStorage.child(root.appendingPathComponent("saves"),name)
                        guard notes.utf8.count <= 65536 else { throw StorageFailure.invalid }
                        try Data(notes.utf8).write(to:InstanceFiles.checked(url.appendingPathComponent(".ox-notes.txt")),options:.atomic)
                        dismiss()
                    } catch { status = error.localizedDescription }
                }.disabled(!loaded)
            }.padding()
        }.disabled(working).interactiveDismissDisabled(working).task {
            do {
                let dir = try ShelfStorage.child(root.appendingPathComponent("saves"),name)
                let result = try await Task.detached {
                    let nbt = try? WorldNBT(WorldNBT.read(dir))
                    let valid = WorldFixer.usable(dir,"level.dat")
                    let old = WorldFixer.usable(dir,"level.dat_old")
                    let lock = FileManager.default.fileExists(atPath:try ShelfStorage.child(dir,"session.lock").path)
                    let file = try InstanceFiles.checked(dir.appendingPathComponent(".ox-notes.txt"))
                    let note = FileManager.default.fileExists(atPath:file.path) ? String(decoding:try InstanceFiles.contents(file),as:UTF8.self) : ""
                    var ticks = 0.0
                    for item in (try? InstanceFiles.list(dir,"stats",extensions:["json"])) ?? [] {
                        if let bytes = try? InstanceFiles.contents(item),
                           let obj = try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
                           let stats = obj["stats"] as? [String:Any],let custom = stats["minecraft:custom"] as? [String:NSNumber] {
                            ticks += (custom["minecraft:play_time"] ?? custom["minecraft:play_one_minute"])?.doubleValue ?? 0
                        }
                    }
                    let label = oxText("Seed")+" · "+(nbt?.seed.map{String($0)} ?? "—")
                    let last = nbt?.lastPlayed?.formatted(date:.abbreviated,time:.shortened) ?? "—"
                    let play = ticks > 0 ? SessionBook.duration(ticks/20) : "—"
                    let state = "level.dat \(valid ? "✓" : "×")   level.dat_old \(old ? "✓" : "×")   session.lock \(lock ? "✓" : "—")"
                    return (note,label+"\n"+oxText("Last played")+" · "+last+"   "+oxText("All players")+" · "+play+"\n"+state,valid ? lock : old)
                }.value
                (notes,status,canFix) = result
                loaded = true
            } catch { status = error.localizedDescription }
        }
    }
}
