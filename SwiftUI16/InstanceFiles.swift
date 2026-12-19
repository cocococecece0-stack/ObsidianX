import SwiftUI
import ImageIO

enum StorageFailure: LocalizedError {
    case invalid, changed
    var errorDescription: String? {
        switch self {
        case .invalid: return oxText("Check folder, format and file size. Links are unsupported.")
        case .changed: return oxText("File changed on disk. Reopen it.")
        }
    }
}

@objc(OXBackup) final class InstanceFiles: NSObject {
    static let fm = FileManager.default

    static func checked(_ url: URL) throws -> URL {
        let path = url.standardizedFileURL
        guard path.path == path.resolvingSymlinksInPath().path else { throw StorageFailure.invalid }
        return path
    }

    // Each completed snapshot contains both trees. Publish only after both copies succeed.
    static func backup(_ base: URL) throws {
        let root = try checked(base.appendingPathComponent("ObsidianX-Backups"))
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let prior = try history(root).first
        let token = UUID().uuidString
        let scratch = root.appendingPathComponent(".pending-" + token)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: scratch) }
        for folder in ["config","mods"] {
            let source = try checked(base.appendingPathComponent(folder))
            let destination = scratch.appendingPathComponent(folder)
            if fm.fileExists(atPath: source.path) {
                guard try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw StorageFailure.invalid }
                try incremental(source,prior?.appendingPathComponent(folder),destination)
            } else { try fm.createDirectory(at: destination, withIntermediateDirectories: false) }
        }
        let name = "OX-" + String(Int(Date().timeIntervalSince1970 * 1000)) + "-" + token
        try fm.moveItem(at: scratch, to: root.appendingPathComponent(name))
        let saved = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.range(of: "^OX-[0-9]{13}-[A-F0-9-]{36}$", options: .regularExpression) != nil }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        let pinned = UserDefaults.standard.string(forKey:"trial.base."+base.path)
        let keep = saved.contains(where:{$0.lastPathComponent == pinned}) ? 4 : 5
        for previous in saved.filter({$0.lastPathComponent != pinned}).dropFirst(keep) {
            if (try? checked(previous)) != nil { try? fm.removeItem(at: previous) }
        }
    }

    @objc(snapshot:) static func snapshot(_ folder: String) -> String? {
        do {
            try backup(checked(URL(fileURLWithPath: folder)))
            return nil
        } catch { return error.localizedDescription }
    }

    static func list(_ base: URL, _ folder: String, extensions allowed: Set<String>) throws -> [URL] {
        let dir = try checked(base.appendingPathComponent(folder))
        guard fm.fileExists(atPath: dir.path) else { return [] }
        return try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
            .filter { file in
                allowed.contains(file.pathExtension.lowercased()) &&
                (try? checked(file).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func contents(_ file: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: checked(file))
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: 524289) ?? Data()
        guard bytes.count <= 524288 else { throw StorageFailure.invalid }
        return bytes
    }

    static func copyMod(_ source: URL, to base: URL) throws {
        let dir = try checked(base.appendingPathComponent("mods"))
        let file = try checked(source)
        let target = try checked(dir.appendingPathComponent(file.lastPathComponent))
        guard file.pathExtension.lowercased() == "jar",
              try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
              !fm.fileExists(atPath: target.path),
              !fm.fileExists(atPath: target.path + ".disabled") else { throw StorageFailure.invalid }
        try beforeMods(base)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let temp = dir.appendingPathComponent("." + UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        try fm.copyItem(at: file, to: temp)
        try fm.moveItem(at: temp, to: target)
    }

    static func compare(_ a: URL, _ b: URL) throws -> String {
        func manifest(_ url: URL) throws -> Set<String> {
            var result = Set<String>()
            for (dir, extensions) in [("mods", ["jar","disabled"]), ("resourcepacks", ["zip","disabled"])] {
                for item in try list(url, dir, extensions: Set(extensions)) {
                    result.insert(dir + "/" + item.lastPathComponent)
                }
            }
            return result
        }
        let first = try manifest(a), second = try manifest(b)
        return (first.subtracting(second).sorted().map { "− " + $0 } +
                second.subtracting(first).sorted().map { "+ " + $0 }).joined(separator: "\n")
    }
}

struct FilesView: View {
    @ObservedObject var model: LauncherModel
    let root: URL
    @State private var mode = 0
    @State private var reset = false
    @State private var revisions = [URL]()
    @State private var restoring = false
    @State private var files = [URL]()
    @State private var original = Data()
    @State private var text = ""
    @State private var current: URL?
    @State private var preview: UIImage?
    @State private var message = ""
    @State private var writing = false
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack {
            HStack {
                Button(oxText("Close")) { dismiss() }
                Picker(oxText("Files"), selection: $mode) {
                    Text(oxText("Configs")).tag(0)
                    Text(oxText("Screenshots")).tag(1)
                    Text(oxText("Backups")).tag(2)
                }.pickerStyle(.segmented)
                if mode == 2 { Button(oxText("Restore")) { restoring = true } }
                if let current { ShareLink(item: current) }
                if mode == 0, current != nil {
                    Menu {
                        ForEach(revisions,id:\.self) { version in
                            Button(revisionTitle(version)) {
                                do { text = String(decoding:try InstanceFiles.contents(version),as:UTF8.self) }
                                catch { message = error.localizedDescription }
                            }
                        }
                        Button(oxText("Reset this config"),role:.destructive) { reset = true }
                    } label: { Image(systemName:"clock.arrow.circlepath") }.accessibilityLabel(oxText("History"))
                    Button(oxText("Save")) { save() }
                }
            }
            if !message.isEmpty { Text(message).font(.caption) }
            HStack {
                ScrollView {
                    LazyVStack(alignment: .leading) {
                        if files.isEmpty { Text(oxText("Empty folder")) }
                        ForEach(files, id: \.self) { file in
                            Button(file.lastPathComponent) { open(file) }.padding(6)
                        }
                    }
                }.frame(width: 215)
                if mode == 0 {
                    ConfigTextView(text:$text)
                        .disabled(current == nil)
                } else if let preview {
                    Image(uiImage: preview).resizable().scaledToFit()
                } else {
                    Text(mode == 2 ? oxText("The last five config and mods snapshots are retained. Select a folder to export.") : oxText("Select snapshot")).frame(maxWidth: .infinity)
                }
            }
        }.padding().disabled(writing).interactiveDismissDisabled(writing)
            .confirmationDialog(oxText("Archive and remove this file? The mod can regenerate it at launch."),isPresented:$reset,titleVisibility:.visible) {
                Button(oxText("Reset this config"),role:.destructive) { save(remove:true) }
            }
            .sheet(isPresented:$restoring,onDismiss:{ reload(); model.reloadMods() }) { SnapshotBrowser(root:root) }
            .onAppear { reload() }.onChange(of: mode) { _ in reload() }
    }
    func reload() {
        current = nil; preview = nil; text = ""; message = ""; files = []
        do {
            if mode == 2 {
                let path = try InstanceFiles.checked(root.appendingPathComponent("ObsidianX-Backups"))
                if FileManager.default.fileExists(atPath: path.path) {
                    files = try FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: nil)
                        .filter { $0.lastPathComponent.hasPrefix("OX-") && (try? InstanceFiles.checked($0)) != nil }
                        .sorted { $0.path > $1.path }
                }
            } else {
                files = try InstanceFiles.list(root, mode == 0 ? "config" : "screenshots",
                    extensions: mode == 0 ? ["json","toml","properties"] : ["png","jpg","jpeg"])
            }
        } catch { message = error.localizedDescription }
    }
    func open(_ file: URL) {
        current = nil; preview = nil; message = ""; text = ""
        do {
            if mode == 0 {
                original = try InstanceFiles.contents(file)
                revisions = try ConfigDocument.revisions(file)
                guard let string = String(data: original, encoding: .utf8) else { throw StorageFailure.invalid }
                text = string
            } else if mode == 1 {
                let opts: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:1280]
                guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                      let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else { throw StorageFailure.invalid }
                preview = UIImage(cgImage: cg)
            }
            current = file
        } catch { message = error.localizedDescription }
    }
    private func revisionTitle(_ url:URL) -> String {
        let t = Double(url.lastPathComponent.prefix(while:{ $0.isNumber })) ?? 0
        return Date(timeIntervalSince1970:t/1_000_000).formatted(date:.numeric,time:.standard)
    }
    func save(remove:Bool = false) {
        guard let current else { return }
        writing = true
        let bytes = Data(text.utf8), before = original
        Task {
            defer { writing = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try ConfigDocument.store(current,before:before,after:remove ? nil : bytes)
                }.value
                if remove { reload() }
                else { original = bytes;revisions = try ConfigDocument.revisions(current) }
                message = oxText("Saved with backup")
            } catch { message = error.localizedDescription }
        }
    }
}

extension InstanceFiles {
    // Link only immutable snapshot files. Live files and restored trees are independent copies.
    static func incremental(_ source:URL, _ previous:URL?, _ target:URL) throws {
        let keys:Set<URLResourceKey> = [.isRegularFileKey,.isSymbolicLinkKey,.isDirectoryKey,.fileSizeKey,.contentModificationDateKey]
        let v = try source.resourceValues(forKeys:keys)
        guard v.isSymbolicLink != true else { throw StorageFailure.invalid }
        if v.isDirectory == true {
            try fm.createDirectory(at:target,withIntermediateDirectories:false)
            for item in try fm.contentsOfDirectory(at:source,includingPropertiesForKeys:Array(keys)) {
                let name = item.lastPathComponent
                try incremental(item,previous?.appendingPathComponent(name),target.appendingPathComponent(name))
            }
        } else if v.isRegularFile == true {
            if let previous, (try? checked(previous)) != nil,
               let prior = try? previous.resourceValues(forKeys:keys), prior.isRegularFile == true,
               prior.fileSize == v.fileSize, prior.contentModificationDate == v.contentModificationDate,
               fm.contentsEqual(atPath:previous.path,andPath:source.path),
               (try? fm.linkItem(at:previous,to:target)) != nil { return }
            try fm.copyItem(at:source,to:target)
        } else { throw StorageFailure.invalid }
    }

    static func history(_ root:URL) throws -> [URL] {
        guard fm.fileExists(atPath:root.path) else { return [] }
        return try fm.contentsOfDirectory(at:checked(root),includingPropertiesForKeys:nil)
            .filter { $0.lastPathComponent.range(of:"^OX-[0-9]{10,13}-[A-F0-9-]{36}$",options:.regularExpression) != nil && (try? checked($0)) != nil }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    static func worlds(_ base:URL) throws {
        let from = try ShelfStorage.child(base,"saves")
        let root = try ShelfStorage.child(base,"World-Auto")
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        let prior = try history(root)
        let stage = root.appendingPathComponent(".pending-"+UUID().uuidString)
        defer { try? fm.removeItem(at:stage) }
        if fm.fileExists(atPath:from.path) {
            try incremental(from,prior.first,stage)
        } else { try fm.createDirectory(at:stage,withIntermediateDirectories:false) }
        let name = "OX-\(Int(Date().timeIntervalSince1970*1000))-"+UUID().uuidString
        try fm.moveItem(at:stage,to:root.appendingPathComponent(name))
        for stale in prior.dropFirst(2) { try? fm.removeItem(at:stale) }
    }

    struct Snapshot: Identifiable {
        let id:URL
        var singleWorld:Bool { id.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "World-Backups" && parts.count == 1 && parts.first == id.lastPathComponent }
        let parts:[String]
        let details:String
        let date:Date
        func source(_ part:String) -> URL { singleWorld || part == "saves" ? id : id.appendingPathComponent(part) }
    }
    static func snapshots(_ root:URL) throws -> [Snapshot] {
        var items = [Snapshot]()
        for dir in ["World-Auto","ObsidianX-Backups"] {
            for entry in try history(root.appendingPathComponent(dir)) {
                let parts = dir == "World-Auto" ? ["saves"] : ["config","mods"]
                let summary = try parts.map { part -> String in
                    let url = part == "saves" ? entry : entry.appendingPathComponent(part)
                    let children = try fm.contentsOfDirectory(at:checked(url),includingPropertiesForKeys:nil)
                    let size = try ShelfStorage.size(url)
                    return "\(part) · \(children.count) · " + ByteCountFormatter.string(fromByteCount:size,countStyle:.file)
                        + "\n" + children.prefix(5).map(\.lastPathComponent).joined(separator:", ")
                }
                let date = try entry.resourceValues(forKeys:[.creationDateKey]).creationDate ?? .distantPast
                items.append(Snapshot(id:entry,parts:parts,details:summary.joined(separator:"\n"),date:date))
            }
        }
        let folder = try ShelfStorage.child(root,"World-Backups")
        if fm.fileExists(atPath:folder.path) {
            for group in try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) where UUID(uuidString:group.lastPathComponent) != nil {
                for world in try fm.contentsOfDirectory(at:checked(group),includingPropertiesForKeys:nil) {
                    guard (try? ShelfStorage.validate(checked(world))) != nil else { continue }
                    let size = try ShelfStorage.size(world)
                    let date = try group.resourceValues(forKeys:[.creationDateKey]).creationDate ?? .distantPast
                    let details = "saves/" + world.lastPathComponent + " · " + ByteCountFormatter.string(fromByteCount:size,countStyle:.file)
                    items.append(Snapshot(id:world,parts:[world.lastPathComponent],details:details,date:date))
                }
            }
        }
        return items.sorted { $0.date > $1.date }
    }
    static func restore(_ item:Snapshot, root:URL) throws {
        let category = item.parts == ["saves"] ? "World-Auto" : "ObsidianX-Backups"
        var target = root
        if item.singleWorld {
            let group = item.id.deletingLastPathComponent()
            guard group.deletingLastPathComponent().path == root.appendingPathComponent("World-Backups").path,
                  UUID(uuidString:group.lastPathComponent) != nil else { throw StorageFailure.invalid }
            try ShelfStorage.validate(checked(item.id))
            target = try ShelfStorage.child(root,"saves")
            try fm.createDirectory(at:target,withIntermediateDirectories:true)
            _ = try ShelfStorage.child(target,item.id.lastPathComponent)
        } else {
            guard item.parts == ["saves"] || item.parts == ["config","mods"],
                  try history(root.appendingPathComponent(category)).contains(where:{$0.path == item.id.path}) else { throw StorageFailure.changed }
        }
        let stage = root.appendingPathComponent(".restore-"+UUID().uuidString)
        try fm.createDirectory(at:stage,withIntermediateDirectories:false)
        var clean = true
        defer { if clean { try? fm.removeItem(at:stage) } }
        for name in item.parts {
            let src = try checked(item.source(name))
            try ShelfStorage.copyTree(src,stage.appendingPathComponent(name))
        }
        // Stage before rotation, since the selected snapshot may be the oldest.
        if item.singleWorld {
            let name = item.id.lastPathComponent
            if fm.fileExists(atPath:target.appendingPathComponent(name).path) {
                try ShelfStorage.worldCopy(root,name,remove:false)
            }
        } else if category == "World-Auto" { try worlds(root) } else { try backup(root) }
        var committed = [(URL,URL,Bool)]()
        func swap(_ a:URL,_ b:URL) throws {
            guard renamex_np(a.path,b.path,UInt32(RENAME_SWAP)) == 0 else { throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO) }
        }
        do {
            for part in item.parts {
                let live = try ShelfStorage.child(target,part)
                let ready = stage.appendingPathComponent(part)
                let exists = fm.fileExists(atPath:live.path)
                if exists { try swap(ready,live) }
                else { try fm.moveItem(at:ready,to:live) }
                committed.append((live,ready,exists))
            }
        } catch {
            for (live,ready,exists) in committed.reversed() {
                do {
                    if exists { try swap(live,ready) }
                    else { try fm.moveItem(at:live,to:ready) }
                } catch { clean = false; throw error }
            }
            throw error
        }
    }
}

struct SnapshotBrowser:View {
    let root:URL
    @Environment(\.dismiss) private var dismiss
    @State private var items = [InstanceFiles.Snapshot]()
    @State private var picked:InstanceFiles.Snapshot?
    @State private var loading = true
    @State private var message = ""
    var body:some View {
        NavigationStack {
            List {
                if loading { ProgressView() }
                else if items.isEmpty { Text(oxText("No backups")) }
                if !message.isEmpty { Text(message) }
                ForEach(items) { item in
                    Button { picked = item } label: {
                        VStack(alignment:.leading) {
                            Text(item.date.formatted()).bold()
                            Text(item.details).font(.caption.monospacedDigit())
                        }
                    }.disabled(loading)
                }
            }.navigationTitle(oxText("Backups")).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(oxText("Close")) { dismiss() }.disabled(loading) }
        }.interactiveDismissDisabled(loading)
        .task {
            do { items = try await Task.detached(priority:.utility) { try InstanceFiles.snapshots(root) }.value }
            catch { message = error.localizedDescription }
            loading = false
        }.alert(oxText("Restore backup?"), isPresented:Binding(get:{picked != nil},set:{if !$0 { picked = nil }}),presenting:picked) { item in
            Button(oxText("Cancel"),role:.cancel) {}
            Button(oxText("Restore"),role:.destructive) {
                loading = true
                Task {
                    do { try await Task.detached(priority:.utility) { try InstanceFiles.restore(item,root:root) }.value; dismiss() }
                    catch { items = []; message = error.localizedDescription; loading = false }
                }
            }
        } message: { item in Text(item.details + "\n" + oxText("Current files will be backed up first.")) }
    }
}

extension InstanceFiles {
    static func beforeMods(_ root:URL) throws {
        let key = "trial.base."+root.path
        try backup(root)
        let saved = try history(root.appendingPathComponent("ObsidianX-Backups"))
        let defaults = UserDefaults.standard
        if !saved.contains(where:{$0.lastPathComponent == defaults.string(forKey:key)}) {
            defaults.set(saved.first?.lastPathComponent,forKey:key)
        }
    }
    static func mergeMods(_ stage:URL,_ root:URL) throws {
        let files = try list(stage,"mods",extensions:["jar"])
        guard !files.isEmpty else { throw StorageFailure.invalid }
        let dir = try checked(root.appendingPathComponent("mods"))
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        var moves = [(URL,URL)]()
        for file in files {
            let dest = try checked(dir.appendingPathComponent(file.lastPathComponent))
            if fm.fileExists(atPath:dest.path) && fm.contentsEqual(atPath:file.path,andPath:dest.path) { continue }
            guard !fm.fileExists(atPath:dest.path),!fm.fileExists(atPath:dest.path+".disabled") else { throw StorageFailure.changed }
            moves.append((file,dest))
        }
        guard !moves.isEmpty else { return }
        try beforeMods(root)
        var added = [URL]()
        do { for (src,dst) in moves { try fm.moveItem(at:src,to:dst);added.append(dst) } }
        catch { for path in added { try? fm.removeItem(at:path) };throw error }
    }
    static func trialFailed(_ root:URL) -> Bool {
        let defaults = UserDefaults.standard
        guard let trial = defaults.object(forKey:"trial.start."+root.path) as? Date else { return false }
        if let reports = try? list(root,"crash-reports",extensions:["txt"]),
           reports.contains(where:{ ((try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast) >= trial }) { return true }
        guard let path = fm.urls(for:.cachesDirectory,in:.userDomainMask).first?.appendingPathComponent("ox-session.plist"),
              let record = NSDictionary(contentsOf:path), let relative = record["relative"] as? String,!relative.isEmpty,
              root.path.hasSuffix("/instances/"+relative),let started = record["start"] as? Date,started >= trial,
              let code = record["exit"] as? Int else { return false }
        return code != 0
    }
    static func rollbackTrial(_ root:URL) throws {
        let id = UserDefaults.standard.string(forKey:"trial.base."+root.path)
        guard trialFailed(root),let saved = try history(root.appendingPathComponent("ObsidianX-Backups")).first(where:{$0.lastPathComponent == id}) else { throw StorageFailure.changed }
        try restore(Snapshot(id:saved,parts:["config","mods"],details:"",date:Date()),root:root)
        clearTrial(root)
    }
    static func clearTrial(_ root:URL) {
        for key in ["trial.base.","trial.start."] { UserDefaults.standard.removeObject(forKey:key+root.path) }
    }
}

struct DiskReport {
    static let labels = ["Asset cache","Unused bundled Java","Old world backups","Duplicate JARs","Logs"]
    var totals = [Int64](repeating:0,count:labels.count)
    var junk = [URL:Date]()
    var reclaimable:Int64 = 0
    var partial = false

    func clean() -> Bool {
        var success = true
        for (file,stamp) in junk {
            do {
                let fresh = try InstanceFiles.checked(URL(fileURLWithPath:file.path))
                let v = try fresh.resourceValues(forKeys:[.isRegularFileKey,.contentModificationDateKey])
                guard v.isRegularFile == true,v.contentModificationDate == stamp else { throw StorageFailure.changed }
                try FileManager.default.removeItem(at:fresh)
            } catch { success = false }
        }
        return success
    }

    static func scan(_ game:URL?,_ roots:Set<URL>,_ used:Set<Int>) -> Self {
        var result = Self()
        let fm = FileManager.default, cutoff = Date().addingTimeInterval(-7*86400)
        let keys:Set<URLResourceKey> = [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey,.contentModificationDateKey]
        func walk(_ dir:URL,_ index:Int) {
            guard fm.fileExists(atPath:dir.path) else { return }
            var failed = false
            guard let safe = try? InstanceFiles.checked(dir),
                  let it = fm.enumerator(at:safe,includingPropertiesForKeys:Array(keys),errorHandler:{_,_ in failed = true; return true})
            else { result.partial = true; return }
            for case let file as URL in it {
                guard let v = try? file.resourceValues(forKeys:keys) else { failed = true;continue }
                if v.isSymbolicLink == true { it.skipDescendants();continue }
                guard v.isRegularFile == true else { continue }
                let n = Int64(v.fileSize ?? 0)
                result.totals[index] += n
                let archived = index == 4 && file.lastPathComponent.range(of:#"^\d{4}-\d{2}-\d{2}-\d+\.log(?:\.gz)?$"#,options:.regularExpression) != nil
                let partial = index == 0 && ["tmp","part"].contains(file.pathExtension)
                if (archived || partial),let stamp = v.contentModificationDate,stamp < cutoff {
                    result.junk[file] = stamp
                    result.reclaimable += n
                }
            }
            if failed { result.partial = true }
        }
        if let game { walk(game.appendingPathComponent("assets"),0) }
        for major in [8,17,21] where !used.contains(major) {
            walk(Bundle.main.bundleURL.appendingPathComponent("java_runtimes/java-\(major)-openjdk"),1)
        }
        var candidates = [Int:[URL]]()
        for dir in roots {
            walk(dir.appendingPathComponent("logs"),4)
            for category in ["World-Auto","World-Backups"] {
                do {
                    let parent = try ShelfStorage.child(dir,category)
                    guard fm.fileExists(atPath:parent.path) else { continue }
                    for item in try fm.contentsOfDirectory(at:parent,includingPropertiesForKeys:[.contentModificationDateKey]) {
                        if let stamp = try item.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,stamp < cutoff { walk(item,2) }
                    }
                } catch { result.partial = true }
            }
            do {
                for jar in try InstanceFiles.list(dir,"mods",extensions:["jar","disabled"])
                    where jar.lastPathComponent.hasSuffix(".jar.disabled") || jar.pathExtension == "jar" {
                    let n = try jar.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                    if n > 0 { candidates[n,default:[]].append(jar) }
                }
            } catch { result.partial = true }
        }
        for (n,files) in candidates where files.count > 1 {
            var seen = Set<String>()
            for file in files {
                guard let hash = try? autoreleasepool(invoking:{ try PackHTTP.hash(Data(contentsOf:file,options:.alwaysMapped)) })
                else { result.partial = true;continue }
                if !seen.insert(hash).inserted { result.totals[3] += Int64(n) }
            }
        }
        return result
    }
}

enum ConfigDocument {
    static func revisions(_ file:URL) throws -> [URL] {
        let root = file.deletingLastPathComponent().deletingLastPathComponent()
        return try InstanceFiles.list(root,"ObsidianX-History/"+PackHTTP.hash(Data(file.lastPathComponent.utf8)),extensions:["bak"]).reversed()
    }

    static func store(_ file:URL,before:Data,after:Data?) throws {
        if let after { try validate(after,file.pathExtension.lowercased()) }
        let base = file.deletingLastPathComponent().deletingLastPathComponent()
        let history = try InstanceFiles.checked(base.appendingPathComponent("ObsidianX-History/"+PackHTTP.hash(Data(file.lastPathComponent.utf8))))
        guard try InstanceFiles.contents(file) == before else { throw StorageFailure.changed }
        try InstanceFiles.backup(base)
        try InstanceFiles.fm.createDirectory(at:history,withIntermediateDirectories:true)
        let version = String(Int64(Date().timeIntervalSince1970*1_000_000))+"-"+UUID().uuidString+".bak"
        try before.write(to:history.appendingPathComponent(version),options:.atomic)
        guard try InstanceFiles.contents(file) == before else { throw StorageFailure.changed }
        if let after { try after.write(to:file,options:.atomic) }
        else { try InstanceFiles.fm.removeItem(at:file) }
        for old in try revisions(file).dropFirst(3) { try? InstanceFiles.fm.removeItem(at:old) }
    }

    static func validate(_ data:Data,_ kind:String) throws {
        guard data.count <= 524288,let s = String(data:data,encoding:.utf8),!s.contains("\0") else { throw StorageFailure.invalid }
        if kind == "json" { _ = try JSONSerialization.jsonObject(with:data,options:.fragmentsAllowed);return }
        if kind == "properties" {
            for line in s.components(separatedBy:.newlines) {
                let clean = line.trimmingCharacters(in:.whitespaces)
                if clean.hasPrefix("#") || clean.hasPrefix("!") { continue }
                var chars = line.makeIterator()
                while let c = chars.next() {
                    if c == "\\",chars.next() == "u" {
                        for _ in 0..<4 where chars.next()?.isHexDigit != true { throw PackError("Invalid Unicode escape") }
                    }
                }
            }
            return
        }
        guard kind == "toml" else { throw StorageFailure.invalid }
        var parser = ConfigTOML(s)
        try parser.check()
    }
}

// Conservative TOML subset for game configs. Reject unsupported constructs before writing.
private struct ConfigTOML {
    let input:[Character]
    var pos = 0
    init(_ source:String) { input = Array(source.replacingOccurrences(of:"\r\n",with:"\n")) }
    var c:Character? { pos < input.count ? input[pos] : nil }
    var invalid:PackError { PackError("Invalid or unsupported TOML") }
    mutating func accept(_ ch:Character) -> Bool {
        guard c == ch else { return false }
        pos += 1;return true
    }
    mutating func spaces() { while accept(" ") || accept("\t") {} }
    mutating func skip() {
        repeat {
            spaces()
            if accept("#") { while c != nil && c != "\n" { pos += 1 } }
        } while accept("\n")
    }
    mutating func quoted() throws {
        guard let q = c else { throw invalid }
        pos += 1
        while let ch = c {
            pos += 1
            if ch == q { return }
            if ch == "\n" { throw invalid }
            if q == "\"",ch == "\\" {
                guard let e = c,"\"\\btnfruU".contains(e) else { throw invalid }
                pos += 1
                if e == "u" || e == "U" {
                    let n = e == "u" ? 4 : 8
                    guard pos+n <= input.count,let hex = UInt32(String(input[pos..<pos+n]),radix:16),UnicodeScalar(hex) != nil else { throw invalid }
                    pos += n
                }
            }
        }
        throw invalid
    }
    mutating func key() throws -> String {
        var parts = [String]()
        repeat {
            spaces()
            let start = pos
            if c == "\"" || c == "'" { try quoted() }
            else {
                while let ch = c,ch.isASCII && (ch.isLetter || ch.isNumber || ch == "_" || ch == "-") { pos += 1 }
            }
            guard start < pos else { throw invalid }
            parts.append(String(input[start..<pos]))
            spaces()
        } while accept(".")
        return parts.joined(separator:".")
    }
    mutating func value(_ depth:Int = 0) throws {
        guard depth < 32 else { throw invalid }
        spaces()
        if c == "\"" || c == "'" { try quoted();return }
        if accept("[") {
            skip()
            while !accept("]") {
                try value(depth+1);skip()
                if accept("]") { return }
                guard accept(",") else { throw invalid }
                skip()
            }
            return
        }
        if accept("{") {
            var keys = Set<String>()
            spaces()
            if accept("}") { return }
            repeat {
                guard keys.insert(try key()).inserted,accept("=") else { throw invalid }
                try value(depth+1);spaces()
            } while accept(",")
            guard accept("}") else { throw invalid }
            return
        }
        let start = pos
        while let ch = c,!ch.isWhitespace,!",]}#".contains(ch) { pos += 1 }
        let raw = String(input[start..<pos])
        guard raw.range(of:#"^(?:true|false|0x[\da-fA-F](?:_?[\da-fA-F])*|0o[0-7](?:_?[0-7])*|0b[01](?:_?[01])*|[+-]?(?:inf|nan|(?:0|[1-9](?:_?\d)*)(?:\.\d(?:_?\d)*)?(?:[Ee][+-]?\d(?:_?\d)*)?)|\d{4}-\d\d-\d\d(?:[Tt]\d\d:\d\d:\d\d(?:\.\d+)?(?:[Zz]|[+-]\d\d:\d\d)?)?)$"#,options:.regularExpression) != nil else { throw invalid }
    }
    mutating func check() throws {
        var table = "", seen = Set<String>(), tables = Set<String>()
        skip()
        while c != nil {
            if accept("[") {
                let list = accept("[")
                table = try key()
                guard accept("]") else { throw invalid }
                if list { guard accept("]") else { throw invalid }; table += "@\(pos)" }
                guard tables.insert(table).inserted else { throw invalid }
            } else {
                let name = try key()
                guard seen.insert(table+"="+name).inserted,accept("=") else { throw invalid }
                try value()
            }
            spaces()
            guard c == nil || c == "#" || c == "\n" else { throw invalid }
            skip()
        }
    }
}

private struct ConfigTextView:UIViewRepresentable {
    @Binding var text:String
    func makeCoordinator() -> Coordinator { Coordinator($text) }
    func makeUIView(context:Context) -> UITextView {
        let view = UITextView()
        view.autocorrectionType = .no;view.autocapitalizationType = .none
        view.smartQuotesType = .no;view.smartDashesType = .no;view.smartInsertDeleteType = .no
        view.font = .monospacedSystemFont(ofSize:13,weight:.regular)
        view.delegate = context.coordinator
        return view
    }
    func updateUIView(_ view:UITextView,context:Context) {
        if view.text != text { view.text = text;context.coordinator.highlight(view) }
    }
    final class Coordinator:NSObject,UITextViewDelegate {
        let binding:Binding<String>
        init(_ binding:Binding<String>) { self.binding = binding }
        private let tokens = try? NSRegularExpression(pattern:#"(?m)("(?:[^"\\\n]|\\.)*"|'[^'\n]*')|(#.*$|^!.*$)|(\b(?:true|false|null|\d+(?:\.\d+)?)\b)|(^\s*[\w.-]+(?=\s*[=:]))"#)
        func textViewDidChange(_ view:UITextView) {
            binding.wrappedValue = view.text
            if view.markedTextRange == nil { highlight(view) }
        }
        func highlight(_ view:UITextView) {
            let s = view.textStorage.string as NSString
            // Limit highlighting to the edited paragraph in large files.
            let range = s.length < 16000 ? NSRange(location:0,length:s.length) : s.paragraphRange(for:view.selectedRange)
            let manager = view.textStorage
            manager.beginEditing();defer { manager.endEditing() }
            manager.addAttribute(.foregroundColor,value:UIColor.label,range:range)
            guard range.length < 32000 else { return }
            tokens?.enumerateMatches(in:s as String,range:range) { match,_,_ in
                guard let match else { return }
                let color:UIColor = match.range(at:1).location != NSNotFound ? .systemMint :
                    match.range(at:2).location != NSNotFound ? .secondaryLabel :
                    match.range(at:3).location != NSNotFound ? .systemOrange : .systemPurple
                manager.addAttribute(.foregroundColor,value:color,range:match.range)
            }
        }
    }
}
