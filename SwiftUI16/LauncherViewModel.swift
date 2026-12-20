import SwiftUI

typealias CoreCall = (String, NSDictionary) -> NSDictionary

final class LauncherViewModel: ObservableObject {
    @Published var trialReport = false
    var catalogQuery = ""
    @Published var workshop:WorkshopMode?
    @Published var route = LauncherRoute.play
    @Published var detail: Detail?
    @Published var working = false
    enum Detail { case library, editor, preferences }
    func open(_ page: LauncherRoute) { detail = nil; route = page }
    @Published var error: String?
    @Published var instances = [GameInstance]()
    @Published var selectedID = ""
    @Published var username = ""
    @Published var cover = "OXFortress"
    @Published var compact = false
    @Published var hideStats = false
    @Published var status = ""
    @Published var busy = false
    @Published var fraction = 0.0
    @Published private(set) var preparing = false
    @Published private(set) var launching = false
    private var splashTask: Task<Void,Never>?

    @Published var warnings = [String]()
    private var pendingLaunch:(String,NSDictionary,String)?
    func continueLaunch(_ allow:Bool) {
        let pending = pendingLaunch
        pendingLaunch = nil;warnings = []
        if allow,let pending,pending.2 == selectedID { start(pending.0,pending.1,reviewed:true) }
    }
    private func start(_ command: String, _ data: NSDictionary,reviewed:Bool = false) {
        guard !preparing, ready, !busy else { return }
        if username.isEmpty { send("player"); return }
        let instance = selectedID
        guard let root = directory(instance) else { error = oxText("Instance folder unavailable"); return }
        let trial = data["trial"] as? Bool == true
        if trial && UserDefaults.standard.string(forKey:"trial.base."+root.path) == nil {
            error = oxText("Add mods before a trial");return
        }
        let loader = current.loader
        let runtime = max(call("folder",["name":instance])["major"] as? Int ?? 0,Int(java) ?? 0)
        preparing = true
        Task { @MainActor in
            defer { preparing = false }
            do {
                if !reviewed {
                    let issues = try await Task.detached { try ModMetadata.scan(root,loader:loader,java:runtime) }.value
                    if !issues.isEmpty {
                        pendingLaunch = (command,data,instance);warnings = issues;return
                    }
                }
                try await Task.detached(priority: .userInitiated) { try InstanceFiles.backup(root); try ShelfStorage.beforeLaunch(root) }.value
                guard instance == selectedID, ready, !busy else { return }
                let started = Date()
                let response = call(command, data)
                if let reason = response["error"] as? String { error = reason; return }
                update(response)
                if busy {
                    if trial { UserDefaults.standard.set(started,forKey:"trial.start."+root.path) }
                    else { InstanceFiles.clearTrial(root) }
                    launching = true
                    splashTask?.cancel()
                    splashTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        if !Task.isCancelled { self.launching = false }
                    }
                }
            } catch { self.error = oxText("Backup failed. ") + error.localizedDescription }
        }
    }
    @Published var ready = false
    @Published var settingsAnchor = -1
    @Published var input: InputPreset?
    @Published var fpsOverlay = false
    @Published var consoleLogs = false
    @Published var ram = 1024
    @Published var autoRAM = true
    @Published var ramLimit = 2048
    @Published var java = "0"
    @Published var arguments = ""
    @Published var renderer = ""
    @Published var renderers = [String:String]()
    // Cache only downsampled artwork. UIKit evicts it under memory pressure.
    private let images = NSCache<NSString, UIImage>()
    func artwork(_ asset: String, small: Bool = false) -> Image {
        let key = (asset + (small ? ".thumb" : ".banner")) as NSString
        if let image = images.object(forKey: key) { return Image(uiImage: image) }
        let result = call("art", ["asset": asset, "small": small])
        guard let image = result["image"] as? UIImage else { return Image(systemName: "cube.fill") }
        images.setObject(image, forKey: key)
        return Image(uiImage: image)
    }

    let call: CoreCall
    var current: GameInstance {
        instances.first { $0.id == selectedID } ?? GameInstance(name: oxText("Choose version"), version: "—")
    }

    @Published private(set) var servers: [DirectServer] = []
    @Published private(set) var mods: [InstalledMod] = []
    @Published private(set) var previewAction: String?
    private let storage: UserDefaults?
    private static let serverKey = "ox.servers.v1"

    var configuration: LauncherConfiguration {
        LauncherConfiguration(java: java, arguments: arguments, renderer: renderer,
                              automaticMemory: autoRAM, memoryMiB: ram,
                              fpsOverlay: fpsOverlay, consoleLogs: consoleLogs)
    }

    private var recentObserver:NSObjectProtocol?
    deinit { if let recentObserver { NotificationCenter.default.removeObserver(recentObserver) } }

    init(defaults: UserDefaults? = .standard, call: @escaping CoreCall) {
        self.call = call
        storage = defaults
        images.countLimit = 14
        if defaults != nil {
            recentObserver = NotificationCenter.default.addObserver(forName:Notification.Name("OXDidPlay"),object:nil,queue:.main) { [weak self] _ in self?.syncWidgets() }
        }
        if let bytes = defaults?.data(forKey: Self.serverKey), bytes.count <= 65536,
           let saved = try? JSONDecoder().decode([DirectServer].self, from: bytes) {
            var ids = Set<UUID>()
            servers = Array(saved.filter { DirectServer.valid($0.address) && ids.insert($0.id).inserted }.prefix(64))
        }
    }

    @discardableResult func addServer(name: String, address: String, mode:String? = nil, offline:Bool = false) -> Bool {
        guard var server = DirectServer(name: String(name.prefix(48)), address: address),
              servers.count < 64, !servers.contains(where: { $0.address.caseInsensitiveCompare(server.address) == .orderedSame })
        else { error = oxText("Check address, port and favorites."); return false }
        server.modes = mode.map { [$0] };server.offline = offline
        servers.append(server)
        persistServers()
        return true
    }

    func removeServer(_ id: UUID) {
        servers.removeAll { $0.id == id }
        persistServers()
    }

    func syncWidgets() {
        if let storage { PlayWidgets.sync(servers,hidden:storage.bool(forKey:"ox.streamer")) }
    }
    private func handleWidget() {
        guard let storage,let request = storage.dictionary(forKey:"ox.widget.request"),let date = request["time"] as? Date else { return }
        if abs(date.timeIntervalSinceNow)>90 { storage.removeObject(forKey:"ox.widget.request");return }
        guard ready,!busy,!preparing,!instances.isEmpty,UIApplication.shared.applicationState == .active else { return }
        storage.removeObject(forKey:"ox.widget.request")
        guard !storage.bool(forKey:"ox.streamer") else { return }
        if request["last"] as? Bool == true {
            guard let id = storage.string(forKey:"ox.recent"),instances.contains(where:{$0.id == id}) else { open(.instances);return }
            if send("select",["name":id]) { send("launch") }
        } else {
            let id = storage.string(forKey:"ox.widget.favorite")
            if let server = servers.first(where:{$0.id.uuidString == id}) ?? servers.first { connect(server.id) }
        }
    }
    private func persistServers() {
        syncWidgets()
        if let data = try? JSONEncoder().encode(servers) { storage?.set(data, forKey: Self.serverKey) }
    }

    func connect(_ id: UUID) {
        guard let server = servers.first(where: { $0.id == id }), ready, !busy else { return }
        send("direct", ["address": server.address])
        // A request alone is not proof that the server accepted the player.
    }

    func reloadMods() {
        let reply = call("list", ["kind": "mods"])
        if let reason = reply["error"] as? String { error = reason; return }
        let files = reply["files"] as? [String:Bool] ?? [:]
        mods = files.map { InstalledMod(filename: $0.key, enabled: $0.value) }
            .sorted { $0.filename.localizedStandardCompare($1.filename) == .orderedAscending }
    }

    func toggleMod(_ file: String, enabled: Bool) {
        guard mods.contains(where: { $0.filename == file }), !busy else { return }
        if send("toggle", ["name": selectedID, "kind": "mods", "file": file, "enabled": enabled]) {
            reloadMods()
        }
    }

    @discardableResult func apply(_ config: LauncherConfiguration) -> Bool {
        guard !busy, ["0","8","17","21","25"].contains(config.java),
              renderers[config.renderer] != nil, (512...ramLimit).contains(config.memoryMiB),
              config.arguments.utf16.count <= 1024, !config.arguments.contains("\n") else {
            error = oxText("Check Java, memory, renderer and JVM arguments.")
            return false
        }
        guard send("settings", ["name": selectedID, "java": config.java,
                                "args": config.arguments, "renderer": config.renderer]) else { return false }
        if !config.automaticMemory {
            guard send("ram", ["value": config.memoryMiB]) else { return false }
            ram = config.memoryMiB
            autoRAM = false
        } else {
            guard send("auto", ["value": true]) else { return false }
            autoRAM = true
        }
        guard send("hud", ["value": config.fpsOverlay]) else { return false }
        fpsOverlay = config.fpsOverlay
        guard send("logs", ["value": config.consoleLogs]) else { return false }
        consoleLogs = config.consoleLogs
        return true
    }

    /// Isolated in-memory data. Never starts Java, accesses the network or writes user settings.
    static func mock() -> LauncherViewModel {
        let preview = PreviewCore()
        let model = LauncherViewModel(defaults: nil, call: preview.handle)
        model.update(preview.snapshot)
        model.addServer(name: "Demo", address: "play.example.org:25565")
        model.reloadMods()
        return model
    }

    func update(_ d: NSDictionary) {
        if let action = d["previewAction"] as? String { previewAction = action }
        if #available(iOS 16.2, *), storage != nil { DownloadDisplay.shared.refresh(d) }
        if let text = d["status"] as? String, status != text { status = text }
        if let n = d["progress"] as? NSNumber { fraction = max(0,min(1,n.doubleValue)) }
        if let flag = d["busy"] as? Bool, busy != flag { busy = flag }
        if let flag = d["ready"] as? Bool, ready != flag { ready = flag }
        defer { handleWidget() }
        guard let names = d["names"] as? [String], let versions = d["versions"] as? [String:String] else { return }
        cover = d["cover"] as? String ?? "OXFortress"
        compact = d["compact"] as? Bool ?? false
        hideStats = d["hideStats"] as? Bool ?? false
        instances = names.map { GameInstance(name: $0, version: versions[$0] ?? "—") }
        let selection = d["selected"] as? String ?? ""
        if selectedID != selection {
            mods = []
            if storage != nil,let root = directory(selection) { trialReport = InstanceFiles.trialFailed(root) }
        }
        selectedID = selection
        syncWidgets()
        username = d["user"] as? String ?? ""
        input = InputPreset(rawValue: d["input"] as? String ?? "")
        fpsOverlay = d["hud"] as? Bool ?? false
        consoleLogs = d["logs"] as? Bool ?? false
        ramLimit = max(512, d["limit"] as? Int ?? 2048)
        autoRAM = d["auto"] as? Bool ?? true
        ram = min(ramLimit, max(512, d["ram"] as? Int ?? 1024))
        java = d["java"] as? String ?? "0"
        arguments = d["args"] as? String ?? ""
        renderer = d["renderer"] as? String ?? ""
        renderers = d["renderers"] as? [String:String] ?? [:]
        if renderers["auto"] != nil { renderers["auto"] = oxText("Auto") }
    }

    @discardableResult func send(_ command: String, _ data: NSDictionary = [:]) -> Bool {
        if command == "direct" {
            guard let address = data["address"] as? String, DirectServer.valid(address) else {
                error = oxText("Check server address and port.")
                return false
            }
        }
        if storage != nil && !busy && data["stop"] as? Bool != true && (command == "launch" || command == "direct") {
            start(command, data)
            return true
        }
        let reply = call(command, data)
        if let reason = reply["error"] as? String { error = reason; return false }
        update(reply)
        return true
    }

    func directory(_ name: String) -> URL? {
        guard let path = call("folder", ["name": name])["path"] as? String else { return nil }
        return URL(fileURLWithPath: path)
    }

    func select(_ id: String) { send("select", ["name": id]) }
    func flag(_ key: String, _ path: ReferenceWritableKeyPath<LauncherModel,Bool>) -> Binding<Bool> {
        Binding(get: { self[keyPath: path] }, set: { value in
            if self.send(key, ["value": value]) { self[keyPath: path] = value }
        })
    }

    var memory: Binding<Int> {
        Binding(get: { self.ram }, set: { value in
            if self.send("ram", ["value": value]) { self.autoRAM = false; self.ram = value }
        })
    }
}

@objc(OXShell) final class Shell: NSObject {
    private let model: LauncherModel
    private let theme = ThemeManager()
    @objc(initWithCall:) init(call: @escaping CoreCall) {
        // TODO: connect to Amethyst core — expose typed callbacks through the Play bridging header.
        // The production host still injects the existing Objective-C command block.
        model = LauncherViewModel(call: call)
        super.init()
    }
    @objc func controller() -> UIViewController {
        UIHostingController(rootView: MainView(model: model, theme: theme))
    }
    @objc func update(_ data: NSDictionary) { model.update(data) }
    @objc func show(_ route: String) {
        if route == "InputOptions" || route == "PerformanceOptions" {
            model.settingsAnchor = route == "InputOptions" ? 2 : 1
            model.open(.settings)
            return
        }
        if route == "Workshop" { model.workshop = .packs; return }
        if route == "Catalog" || route == "Optimize" { model.workshop = route == "Optimize" ? .optimize : .browse; return }
        if route == "Studio" { model.detail = .editor; return }
        if let page = LauncherRoute(rawValue: route) { model.workshop = nil;model.open(page) }
    }
}

private final class PreviewCore {
    private let names = ["Survival", "Creative"]
    private var selected = "Survival"
    private var files = ["Survival": ["Sodium.jar": true, "Lithium.jar": false],
                         "Creative": [String:Bool]()]
    private var configs = ["Survival": LauncherConfiguration(java: "21"),
                           "Creative": LauncherConfiguration(java: "17")]
    private var layouts: [String:Data] = [:]
    private var preset = "Classic"
    private let labels = [oxText("Jump"),oxText("Attack"),oxText("Block"),oxText("Sneak"),oxText("Sprint"),oxText("Inventory"),oxText("Chat"),oxText("Drop"),oxText("Swap"),
                          oxText("Camera"),"F3","Esc",oxText("Enter"),oxText("Keys"),oxText("Mouse"),"↑","←","↓","→",oxText("Menu")]

    var snapshot: NSDictionary {
        let config = configs[selected] ?? LauncherConfiguration()
        return ["names": names, "selected": selected, "user": "Alex", "ready": true, "busy": false,
                "versions": ["Survival":"fabric-loader-0.16.4-1.21.1","Creative":"1.20.4"],
                "status": oxText("Preview · Java ") + config.java, "input": preset, "java": config.java,
                "renderer": config.renderer, "args": config.arguments, "ram": config.memoryMiB,
                "limit": 2048, "auto": config.automaticMemory, "hud": config.fpsOverlay,
                "logs": config.consoleLogs, "renderers": ["auto":oxText("Auto"),"gl4es":"GL4ES","angle":"MetalANGLE"]]
    }

    func handle(_ command: String, _ data: NSDictionary) -> NSDictionary {
        let name = data["name"] as? String
        if command != "select", let name, name != selected { return ["error":oxText("Instance changed")] }
        switch command {
        case "select":
            guard let name, names.contains(name) else { return ["error":oxText("Unknown instance")] }
            selected = name
        case "list":
            let items: [String:Bool] = (data["kind"] as? String) == "mods" ? (files[selected] ?? [:]) : [:]
            return ["files": items]
        case "toggle":
            guard let file = data["file"] as? String, files[selected]?[file] != nil,
                  let flag = data["enabled"] as? Bool else { return ["error":oxText("Unknown mod")] }
            files[selected]?[file] = flag
            return [:]
        case "layout":
            let pads = [StudioPad(key: 19, x: 0.05, y: 0.05), StudioPad(key: 0, x: 0.9, y: 0.8)]
            let encoded = (try? JSONEncoder().encode(pads)) ?? Data()
            return ["labels":labels,"pads":layouts[selected] ?? encoded,"scale":1.0]
        case "save":
            guard let bytes = data["pads"] as? Data,
                  (try? StudioPad.decode(bytes, count: labels.count)) != nil else { return ["error":oxText("Invalid layout")] }
            layouts[selected] = bytes
        case "settings":
            configs[selected]?.java = data["java"] as? String ?? "0"
            configs[selected]?.arguments = data["args"] as? String ?? ""
            configs[selected]?.renderer = data["renderer"] as? String ?? "auto"
        case "hud","logs","ram","auto":
            for key in names {
                let flag = data["value"] as? Bool ?? false
                switch command {
                case "hud": configs[key]?.fpsOverlay = flag
                case "logs": configs[key]?.consoleLogs = flag
                case "auto": configs[key]?.automaticMemory = flag
                default:
                    configs[key]?.memoryMiB = data["value"] as? Int ?? 1024
                    configs[key]?.automaticMemory = false
                }
            }
            return [:]
        case "preset": preset = data["value"] as? String ?? "Classic"
        case "art","preview","folder": return [:]
        default: return ["previewAction": command]
        }
        return snapshot
    }
}

enum SessionBook {
    static var history:[[String:Any]] { UserDefaults.standard.array(forKey:"ox.sessions") as? [[String:Any]] ?? [] }
    static func rows(_ root:URL) -> [[String:Any]] { history.filter { $0["key"] as? String == root.lastPathComponent } }
    static func total(_ root:URL) -> Double { UserDefaults.standard.double(forKey:"ox.time."+root.lastPathComponent) }
    static func duration(_ time:Double) -> String {
        let minutes = Int(max(0,time)/60)
        return String(format:"%d:%02d",minutes/60,minutes%60)
    }
    // Match the report to its launch interval so a non-zero exit and its report count once.
    static func crashes(_ roots:Set<URL>,now:Date = Date()) -> Int {
        let since = now.addingTimeInterval(-604800)
        let sessions = history
        var launches = Set<Date>(),unattributed = 0
        for row in sessions {
            if let date = row["start"] as? Date,date >= since,date <= now,(row["exit"] as? Int ?? 0) != 0 { launches.insert(date) }
        }
        for root in roots {
            let local = sessions.filter { $0["key"] as? String == root.lastPathComponent }
            let reports = (try? InstanceFiles.list(root,"crash-reports",extensions:["txt"])) ?? []
            for file in reports where file.lastPathComponent.hasPrefix("crash-") {
                guard let time = try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
                      time >= since,time <= now else { continue }
                if let row = local.first(where:{ ($0["start"] as? Date ?? .distantFuture) <= time }),
                   let start = row["start"] as? Date,time.timeIntervalSince(start) <= (row["duration"] as? Double ?? 0)+120 {
                    launches.insert(start)
                } else { unattributed += 1 }
            }
        }
        return launches.count+unattributed
    }
}
