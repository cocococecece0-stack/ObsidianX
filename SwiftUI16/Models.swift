import SwiftUI

enum LauncherRoute: String, Identifiable, CaseIterable {
    case play = "Play"
    case instances = "Instances & Versions"
    case mods = "Mods & Packs"
    case controls = "Controls & Layout"
    case worlds = "Saves & Worlds"
    case theme = "Custom Theme"
    case settings = "Settings"
    var id: Self { self }
    var icon: String {
        switch self {
        case .play: return "play.fill"
        case .instances: return "square.3.layers.3d"
        case .mods: return "puzzlepiece.fill"
        case .controls: return "gamecontroller.fill"
        case .worlds: return "folder.fill"
        case .theme: return "paintbrush.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum InputPreset: String, CaseIterable {
    case fast = "Quick", classic = "Classic", large = "Large"
    var symbol: String {
        switch self {
        case .fast: return "bolt.fill"
        case .classic: return "dpad.fill"
        case .large: return "plus.magnifyingglass"
        }
    }
}

struct GameInstance: Identifiable {
    var id: String { name }
    let name, version: String
    var loader: String { version.hasPrefix("fabric-loader-") ? "Fabric" : "Java Edition" }
    var symbol: String { loader == "Fabric" ? "scroll.fill" : "cube.fill" }
    var release: String { loader == "Fabric" ? String(version.split(separator: "-").last ?? "") : version }
}

typealias CoreCall = (String, NSDictionary) -> NSDictionary

final class LauncherModel: ObservableObject {
    @Published var route = LauncherRoute.play
    @Published var error: String?
    @Published var instances = [GameInstance]()
    @Published var selectedID = ""
    @Published var username = ""
    @Published var cover = "OXFortress"
    @Published var compact = false
    @Published var hideStats = false
    @Published var status = ""
    @Published var busy = false
    @Published var ready = false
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
        instances.first { $0.id == selectedID } ?? GameInstance(name: "Choose version", version: "—")
    }

    init(call: @escaping CoreCall) { self.call = call }

    func update(_ d: NSDictionary) {
        if #available(iOS 16.2, *) { DownloadDisplay.shared.refresh(d) }
        if let text = d["status"] as? String, status != text { status = text }
        if let flag = d["busy"] as? Bool, busy != flag { busy = flag }
        if let flag = d["ready"] as? Bool, ready != flag { ready = flag }
        guard let names = d["names"] as? [String], let versions = d["versions"] as? [String:String] else { return }
        cover = d["cover"] as? String ?? "OXFortress"
        compact = d["compact"] as? Bool ?? false
        hideStats = d["hideStats"] as? Bool ?? false
        instances = names.map { GameInstance(name: $0, version: versions[$0] ?? "—") }
        selectedID = d["selected"] as? String ?? ""
        username = d["user"] as? String ?? ""
        input = InputPreset(rawValue: d["input"] as? String ?? "")
        fpsOverlay = d["hud"] as? Bool ?? false
        consoleLogs = d["logs"] as? Bool ?? false
        ramLimit = d["limit"] as? Int ?? 2048
        autoRAM = d["auto"] as? Bool ?? true
        ram = min(ramLimit, max(512, d["ram"] as? Int ?? 1024))
        java = d["java"] as? String ?? "0"
        arguments = d["args"] as? String ?? ""
        renderer = d["renderer"] as? String ?? ""
        renderers = d["renderers"] as? [String:String] ?? [:]
    }

    @discardableResult func send(_ command: String, _ data: NSDictionary = [:]) -> Bool {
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
        model = LauncherModel(call: call)
        super.init()
    }
    @objc func controller() -> UIViewController {
        UIHostingController(rootView: MainView(model: model, theme: theme))
    }
    @objc func update(_ data: NSDictionary) { model.update(data) }
    @objc func show(_ route: String) {
        if let page = LauncherRoute(rawValue: route) { model.route = page }
    }
}
