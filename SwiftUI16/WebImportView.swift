import SwiftUI
import WebKit
import Network

struct ImportPage:Identifiable {
    let id = UUID()
    var url:URL? = nil
}

enum WebFile {
    static func ext(_ name:String) -> String? {
        guard PackArchive.safe(name),!name.contains("/"),!name.contains("%"),
              name == name.trimmingCharacters(in:.whitespacesAndNewlines),
              !name.unicodeScalars.contains(where:{ $0.properties.generalCategory == .format }) else { return nil }
        let suffix = (name as NSString).pathExtension.lowercased()
        return ["jar","zip","mrpack"].contains(suffix) ? suffix : nil
    }
    static func limit(_ ext:String) -> Int64 { (ext == "jar" ? 64 : 512) << 20 }

    enum Destination:String {
        case mods = "Mods", resources = "Resource Packs", shaders = "Shaders"
        case plugins = "Server plugins", pack = "New Instance"
        var folder:String {
            switch self {
            case .mods: return "mods"
            case .resources: return "resourcepacks"
            case .shaders: return "shaderpacks"
            case .plugins: return "plugins"
            case .pack: return ""
            }
        }
    }
    static func inspect(_ url:URL) throws -> [Destination] {
        guard let suffix = ext(url.lastPathComponent),
              let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,
              size > 0,size <= limit(suffix) else { throw StorageFailure.invalid }
        let archive = try PackArchive(url)
        let names = Set(archive.paths)
        if suffix == "jar" {
            if !names.isDisjoint(with:["plugin.yml","paper-plugin.yml","bungee.yml","velocity-plugin.json"]) {
                return [.plugins]
            }
            guard !names.isDisjoint(with:["fabric.mod.json","quilt.mod.json","META-INF/mods.toml","META-INF/neoforge.mods.toml","mcmod.info"]) else { throw StorageFailure.invalid }
            return [.mods]
        }
        if names.contains("modrinth.index.json") {
            _ = try PackIndex.parse(archive.read("modrinth.index.json"))
            return [.pack]
        }
        guard suffix == "zip" else { throw StorageFailure.invalid }
        var options:[Destination] = []
        if names.contains("pack.mcmeta") { options.append(.resources) }
        if names.contains(where:{$0.hasPrefix("shaders/")}) { options.append(.shaders) }
        if names.contains("obsidianx.json") || names.contains(where:PackArchive.allowed) { options.append(.pack) }
        guard !options.isEmpty else { throw StorageFailure.invalid }
        return options
    }

    static func install(_ file:URL,in root:URL,game:String,to destination:Destination) throws {
        guard destination != .pack,try inspect(file).contains(destination) else { throw StorageFailure.invalid }
        if destination == .mods {
            guard PackVersion.nameMatches(file.lastPathComponent,game:game) else { throw PackError("Incompatible project or dependency") }
            try InstanceFiles.copyMod(file,to:root)
            return
        }
        let folder = try ShelfStorage.child(root,destination.folder)
        let target = try ShelfStorage.child(folder,file.lastPathComponent)
        let fm = FileManager.default
        guard !fm.fileExists(atPath:target.path),!fm.fileExists(atPath:target.path+".disabled") else { throw StorageFailure.changed }
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        let temp = folder.appendingPathComponent(".web-"+UUID().uuidString)
        defer { try? fm.removeItem(at:temp) }
        try fm.copyItem(at:file,to:temp)
        try fm.moveItem(at:temp,to:target)
    }
}

@MainActor private final class ImportBrowser:NSObject,ObservableObject,WKNavigationDelegate,WKDownloadDelegate {
    let web:WKWebView
    @Published var address = ""
    @Published var message = ""
    @Published var options:[WebFile.Destination] = []
    @Published var receiving = false
    private(set) var file:URL?
    private(set) var host = ""
    private var active:WKDownload?
    private var observation:NSKeyValueObservation?
    private var monitor:NWPathMonitor?
    private var available = false
    private var started = false
    private var temporary:URL?
    private var wifiOnly:Bool { UserDefaults.standard.bool(forKey:"ox.wifi") }

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        web = WKWebView(frame:.zero,configuration:config)
        super.init()
        web.navigationDelegate = self
        web.allowsBackForwardNavigationGestures = true
    }

    func start(_ initial:URL?) {
        guard !started else { return }
        started = true
        guard !UserDefaults.standard.bool(forKey:"ox.cacheOnly") else { message = oxText("Cache only");return }
        if wifiOnly {
            let path = NWPathMonitor()
            monitor = path
            path.pathUpdateHandler = { [weak self] status in
                let ok = status.status == .satisfied && !status.usesInterfaceType(.cellular)
                Task { @MainActor in
                    guard let self,self.started else { return }
                    self.available = ok
                    if !ok {
                        self.web.stopLoading()
                        if self.active != nil { self.clear() }
                        self.message = oxText("Wi-Fi downloads")
                    } else if self.web.url == nil,let initial { self.open(initial) }
                    else if self.message == oxText("Wi-Fi downloads") { self.message = "" }
                }
            }
            path.start(queue:.main)
        } else {
            available = true
            if let initial { open(initial) }
        }
    }
    func open(_ url:URL) {
        guard available,!receiving,options.isEmpty else { return }
        guard Self.secure(url) else { message = oxText("Use an HTTPS address");return }
        message = ""
        var request = URLRequest(url:url)
        request.allowsCellularAccess = !wifiOnly
        web.load(request)
    }
    private static func secure(_ url:URL?) -> Bool {
        guard let url else { return false }
        return url.scheme?.lowercased() == "https" && url.host != nil && url.user == nil && url.password == nil
    }
    func clear() {
        observation = nil
        let old = active
        active = nil
        old?.cancel(nil)
        if let temporary { try? FileManager.default.removeItem(at:temporary) }
        temporary = nil;file = nil;options = [];receiving = false
    }
    func close() {
        started = false;available = false
        monitor?.cancel();monitor = nil
        web.stopLoading()
        clear()
    }
    func webView(_ webView:WKWebView,didCommit navigation:WKNavigation!) {
        address = webView.url?.absoluteString ?? ""
    }
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) {
        let e = error as NSError
        if e.code != NSURLErrorCancelled && e.code != 102 && !receiving { message = error.localizedDescription }
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,
                 decisionHandler:@escaping (WKNavigationActionPolicy) -> Void) {
        guard available,Self.secure(action.request.url) else { decisionHandler(.cancel);return }
        if action.shouldPerformDownload {
            decisionHandler(active == nil && file == nil ? .download : .cancel)
        } else if action.targetFrame == nil {
            decisionHandler(.cancel)
            if let url = action.request.url { open(url) }
        } else { decisionHandler(.allow) }
    }
    func webView(_ webView:WKWebView,decidePolicyFor response:WKNavigationResponse,
                 decisionHandler:@escaping (WKNavigationResponsePolicy) -> Void) {
        guard available,Self.secure(response.response.url) else { decisionHandler(.cancel);return }
        let r = response.response
        let attachment = (r as? HTTPURLResponse)?.value(forHTTPHeaderField:"Content-Disposition")?.lowercased().hasPrefix("attachment") == true
        let candidate = WebFile.ext(r.suggestedFilename ?? "") ?? WebFile.ext(r.url?.lastPathComponent ?? "")
        if attachment || !response.canShowMIMEType || (candidate != nil && r.mimeType != "text/html") {
            decisionHandler(active == nil && file == nil ? .download : .cancel)
        } else { decisionHandler(.allow) }
    }
    func webView(_ webView:WKWebView,navigationAction:WKNavigationAction,didBecome download:WKDownload) { begin(download) }
    func webView(_ webView:WKWebView,navigationResponse:WKNavigationResponse,didBecome download:WKDownload) { begin(download) }
    private func begin(_ download:WKDownload) {
        guard available,active == nil,file == nil else { download.cancel(nil);return }
        active = download;download.delegate = self;receiving = true;message = ""
    }
    func download(_ download:WKDownload,decideDestinationUsing response:URLResponse,suggestedFilename name:String,
                  completionHandler:@escaping (URL?) -> Void) {
        guard download === active else { completionHandler(nil);return }
        guard available,Self.secure(response.url),let origin = response.url?.host,
              let suffix = WebFile.ext(name),response.expectedContentLength <= WebFile.limit(suffix),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            active = nil;receiving = false;message = oxText("Unsupported or oversized download")
            completionHandler(nil);return
        }
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("OXWeb-"+UUID().uuidString)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            temporary = folder
            let normalized = (name as NSString).deletingPathExtension+"."+suffix
            let output = folder.appendingPathComponent(normalized)
            host = origin;file = output
            observation = download.progress.observe(\.completedUnitCount,options:[.new]) { [weak self] progress,_ in
                guard progress.completedUnitCount > WebFile.limit(suffix) else { return }
                Task { @MainActor in
                    guard let self,self.file == output else { return }
                    self.clear();self.message = oxText("Unsupported or oversized download")
                }
            }
            completionHandler(output)
        } catch {
            active = nil;receiving = false;message = error.localizedDescription;completionHandler(nil)
        }
    }
    func downloadDidFinish(_ download:WKDownload) {
        guard active === download,let file else { return }
        active = nil;observation = nil
        Task {
            let result = try? await Task.detached { try WebFile.inspect(file) }.value
            guard self.file == file else { return }
            receiving = false
            if let result { options = result }
            else { clear();message = oxText("Unsupported or oversized download") }
        }
    }
    func download(_ download:WKDownload,didFailWithError error:Error,resumeData:Data?) {
        guard active === download else { return }
        active = nil;clear();message = error.localizedDescription
    }
}

private struct WebCanvas:UIViewRepresentable {
    let view:WKWebView
    func makeUIView(context:Context) -> WKWebView { view }
    func updateUIView(_ uiView:WKWebView,context:Context) {}
}

struct WebImportView:View {
    @ObservedObject var model:LauncherModel
    let page:ImportPage
    let target:PackTarget
    var onInstaller:((URL)->Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @AppStorage("ox.streamer") private var streamer = false
    @StateObject private var browser = ImportBrowser()
    @State private var installing = false
    @State private var installer:URL?
    private let bookmarks = [
        ("Planet Minecraft","https://www.planetminecraft.com/"),
        ("Minecraft-Inside","https://minecraft-inside.ru/"),
        ("Minecraft Forum","https://www.minecraftforum.net/"),
        ("Technic","https://www.technicpack.net/modpacks"),
        ("FTB","https://www.feed-the-beast.com/modpacks")
    ]

    private func navigate() {
        let input = browser.address.trimmingCharacters(in:.whitespacesAndNewlines)
        if let url = URL(string:input.contains("://") ? input : "https://"+input) { browser.open(url) }
        else { browser.message = oxText("Use an HTTPS address") }
    }

    private func install(_ destination:WebFile.Destination) {
        guard !installing,!model.busy,let file = browser.file else { return }
        let root = model.directory(model.selectedID)
        let release = model.current.release
        installing = true;browser.message = ""
        Task { @MainActor in
            defer {
                installing = false
                NotificationCenter.default.post(name:.init("OXModStage"),object:-1)
            }
            do {
                if destination == .pack {
                    let result = try await PackWorkshop.createInstance(model:model,target:target,archive:file)
                    installer = result.1
                } else {
                    guard let root else { throw PackError("Folder unavailable") }
                    try await Task.detached { try WebFile.install(file,in:root,game:release,to:destination) }.value
                    model.reloadMods()
                }
                browser.clear()
                browser.message = oxText("Installation complete")
            } catch { browser.message = error.localizedDescription }
        }
    }

    private var toolbar:some View {
        VStack(spacing:4) {
            HStack {
                Button { dismiss() } label: { Label(oxText("Close"),systemImage:"xmark") }
                Button { browser.web.goBack() } label: { Image(systemName:"chevron.left") }
                Button { browser.web.goForward() } label: { Image(systemName:"chevron.right") }
                TextField("https://",text:$browser.address).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().keyboardType(.URL).textFieldStyle(.roundedBorder)
                    .submitLabel(.go).onSubmit { navigate() }
                Button { navigate() } label: { Image(systemName:"arrow.right.circle.fill") }
            }
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(bookmarks.indices,id:\.self) { i in
                        Button(bookmarks[i].0) { if let url = URL(string:bookmarks[i].1) { browser.open(url) } }
                    }
                }
            }
        }.padding(.horizontal,8)
    }
    private func review(_ file:URL) -> some View {
        ScrollView {
            VStack(spacing:10) {
                Label(oxText("Install only trusted archives and JAR files."),systemImage:"exclamationmark.shield")
                    .foregroundColor(.orange)
                Text(browser.host).bold()
                Text(file.lastPathComponent).font(.body.monospaced()).textSelection(.enabled)
                if browser.options.contains(.plugins) { Text(oxText("Server only · saved in plugins/")) }
                if !streamer && browser.options != [.pack] { Text(model.current.displayName) }
                HStack {
                    Button(oxText("Cancel")) { browser.clear();browser.message = "" }
                    ForEach(browser.options,id:\.rawValue) { option in
                        Button(oxText(option.rawValue)) { install(option) }.buttonStyle(.borderedProminent)
                            .disabled(model.busy || (option == .mods && model.current.loader == "Vanilla"))
                    }
                    if installing { ProgressView() }
                }
            }.padding()
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    var body:some View {
        VStack(spacing:5) {
            toolbar.disabled(installing)
            if !browser.message.isEmpty { Text(browser.message).font(.caption).lineLimit(2) }
            if let installer {
                Button(oxText("Finish loader installation")) {
                    dismiss()
                    if let onInstaller { onInstaller(installer) }
                    else { DispatchQueue.main.asyncAfter(deadline:.now()+0.6) { model.send("instances",["installer":installer.path]) } }
                }
            }
            ZStack {
                WebCanvas(view:browser.web)
                    .opacity(browser.file == nil && !browser.receiving ? 1 : 0)
                    .allowsHitTesting(browser.file == nil && !browser.receiving)
                if browser.receiving {
                    HStack { ProgressView();Button(oxText("Cancel")) { browser.clear() } }
                } else if let file = browser.file { review(file).disabled(installing) }
            }
        }.buttonStyle(.bordered).controlSize(.small).font(.subheadline)
            .preferredColorScheme(.dark).interactiveDismissDisabled(installing)
            .onAppear { browser.start(page.url) }.onDisappear { browser.close() }
    }
}
