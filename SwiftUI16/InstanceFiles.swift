import SwiftUI
import ImageIO

enum StorageFailure: LocalizedError {
    case invalid, changed
    var errorDescription: String? {
        switch self {
        case .invalid: return "Проверьте папку, формат и размер файла. Ссылки не поддерживаются."
        case .changed: return "Файл изменился на диске. Откройте его заново."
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
        let token = UUID().uuidString
        let scratch = root.appendingPathComponent(".pending-" + token)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: scratch) }
        for folder in ["config","mods"] {
            let source = try checked(base.appendingPathComponent(folder))
            let destination = scratch.appendingPathComponent(folder)
            if fm.fileExists(atPath: source.path) {
                guard try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw StorageFailure.invalid }
                try fm.copyItem(at: source, to: destination)
            } else { try fm.createDirectory(at: destination, withIntermediateDirectories: false) }
        }
        let name = "OX-" + String(Int(Date().timeIntervalSince1970 * 1000)) + "-" + token
        try fm.moveItem(at: scratch, to: root.appendingPathComponent(name))
        let saved = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.range(of: "^OX-[0-9]{13}-[A-F0-9-]{36}$", options: .regularExpression) != nil }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for previous in saved.dropFirst(5) {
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
        try backup(base)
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
                Button("Закрыть") { dismiss() }
                Picker("Файлы", selection: $mode) {
                    Text("Конфиги").tag(0)
                    Text("Снимки экрана").tag(1)
                    Text("Бэкапы").tag(2)
                }.pickerStyle(.segmented)
                if let current { ShareLink(item: current) }
                if mode == 0, current != nil { Button("Сохранить") { save() } }
            }
            if !message.isEmpty { Text(message).font(.caption) }
            HStack {
                ScrollView {
                    LazyVStack(alignment: .leading) {
                        if files.isEmpty { Text("Папка пуста") }
                        ForEach(files, id: \.self) { file in
                            Button(file.lastPathComponent) { open(file) }.padding(6)
                        }
                    }
                }.frame(width: 215)
                if mode == 0 {
                    TextEditor(text: $text).font(.system(.caption, design: .monospaced))
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .disabled(current == nil)
                } else if let preview {
                    Image(uiImage: preview).resizable().scaledToFit()
                } else {
                    Text(mode == 2 ? "Хранятся пять последних снимков config/ и mods/. Выберите папку для экспорта." : "Выберите снимок").frame(maxWidth: .infinity)
                }
            }
        }.padding().disabled(writing).interactiveDismissDisabled(writing)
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
    func save() {
        guard let current else { return }
        writing = true
        let bytes = Data(text.utf8), before = original, base = root
        Task {
            defer { writing = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    guard bytes.count <= 524288 else { throw StorageFailure.invalid }
                    if current.pathExtension.lowercased() == "json" { _ = try JSONSerialization.jsonObject(with: bytes, options: .fragmentsAllowed) }
                    try InstanceFiles.backup(base)
                    guard try InstanceFiles.contents(current) == before else { throw StorageFailure.changed }
                    try bytes.write(to: current, options: .atomic)
                }.value
                original = bytes; message = "Сохранено с резервной копией"
            } catch { message = error.localizedDescription }
        }
    }
}
