import SwiftUI
import CryptoKit
import UniformTypeIdentifiers

struct MainView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var theme: ThemeManager
    private var p: OXPalette { theme.palette }

    @AppStorage("ox.ui.language") private var languageCode = ""
    @AppStorage("ox.splash") private var splash = true
    @State private var missing:[String:String] = [:]
    @State private var pickingJar = false
    @State private var repair = false
    private var pages: some View {
        Group {
            switch model.detail {
            case .editor: ControlsEditorView(model: model, p: p)
            case .library: ModsView(model: model, p: p)
            case .preferences: ThemeSettingsView(model: model, theme: theme)
            case nil: HomeView(model: model, theme: theme)
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .id(languageCode)
        .environment(\.locale,languageCode.isEmpty ? Locale.autoupdatingCurrent : Locale(identifier:languageCode))
        .disabled(model.working || model.preparing)
        .overlay { if model.working { ProgressView().padding().tile(p) } }
        .foregroundColor(p.text)
        .tint(p.accent)
        .monospacedDigit()
        .background(p.background.ignoresSafeArea(.all))
        .preferredColorScheme(.dark)
        .modifier(ReleaseCheck())
        .onChange(of:theme.streamerMode) { _ in model.syncWidgets() }
        .sheet(isPresented:$model.trialReport) { DiagnosticsView(model:model).preferredColorScheme(.dark) }
        .sheet(item:$model.workshop) { mode in PackWorkshop(model:model,p:p,mode:mode).preferredColorScheme(.dark) }
    }
    private var libraryRepair:some View {
        pages.onReceive(NotificationCenter.default.publisher(for:Notification.Name("OXLibraryMissing"))) { note in
            missing = note.object as? [String:String] ?? [:]
            repair = true
        }
        .alert(missing["error"] ?? "JAR",isPresented:$repair) {
            Button(oxText("Retry")) { model.send("launch") }
            if missing["hash"] != nil { Button(oxText("Import verified JAR")) { pickingJar = true } }
            Button(oxText("Cancel"),role:.cancel) {}
        } message: { Text(missing["file"] ?? "") }
        .fileImporter(isPresented:$pickingJar,allowedContentTypes:[.data]) { result in
            guard let url = try? result.get(),let path = missing["path"],let expected = missing["hash"] else { return }
            Task {
                do {
                    try await Task.detached {
                        let scope = url.startAccessingSecurityScopedResource()
                        defer { if scope { url.stopAccessingSecurityScopedResource() } }
                        let file = try InstanceFiles.checked(URL(fileURLWithPath:path))
                        let data = try Data(contentsOf:url,options:.mappedIfSafe)
                        guard data.count <= 67108864,Insecure.SHA1.hash(data:data).map({ String(format:"%02x",$0) }).joined() == expected else { throw StorageFailure.invalid }
                        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
                        try data.write(to:file,options:.atomic)
                    }.value
                    model.send("launch")
                } catch { model.error = error.localizedDescription }
            }
        }
    }
    var body:some View {
        libraryRepair.overlay {
            if model.preparing || (model.launching && splash) {
                ZStack {
                    p.background.ignoresSafeArea(.all)
                    VStack {
                        model.artwork(model.cover).resizable().scaledToFill().frame(width: 282, height: 108).clipped().cornerRadius(16)
                        Text("ObsidianX").font(.brandPixel(30,bold:true)).foregroundStyle(p.brand)
                        Text(model.preparing ? oxText("Backing up…") : (theme.streamerMode ? oxText("Launching…") : model.status)).foregroundStyle(p.secondary)
                    }
                }
            }
        }
        .alert(oxText("Review mods before launch"),isPresented:Binding(get:{ !model.warnings.isEmpty },set:{ _ in })) {
            Button(oxText("Cancel"),role:.cancel) { model.continueLaunch(false) }
            Button(oxText("Launch anyway")) { model.continueLaunch(true) }
        } message: { Text(theme.streamerMode ? oxText("Details hidden in streamer mode") : model.warnings.prefix(8).joined(separator:"\n")) }
        .alert("ObsidianX", isPresented: Binding(get: { model.error != nil },
            set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(theme.streamerMode ? oxText("Details hidden in streamer mode") : model.error ?? "") }
    }
}

struct MemorySlider: View {
    @Binding var value: Int
    let limit: Int
    let p: OXPalette

    private func assign(_ amount: Int) {
        let next = min(limit, max(512, amount))
        if next != value { value = next }
    }

    var body: some View {
        GeometryReader { geo in
            let travel = max(1, geo.size.width - 14)
            let offset = travel * CGFloat(value - 512) / CGFloat(max(1, limit - 512))
            ZStack(alignment: .leading) {
                Capsule().fill(p.track).frame(height: 5)
                Capsule().fill(p.brand).frame(width: offset + 7, height: 5)
                Circle().fill(p.pink).frame(width: 14, height: 14).offset(x: offset)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let fraction = min(1, max(0, (drag.location.x - 7) / travel))
                let steps = (fraction * CGFloat(limit - 512) / 128).rounded()
                assign(fraction >= 1 ? limit : 512 + Int(steps) * 128)
            })
        }
        .frame(height: 30)
        .accessibilityElement()
        .accessibilityLabel(oxText("Allocated RAM"))
        .accessibilityValue("\(value) MiB")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: assign(value + 128)
            case .decrement: assign(value - 128)
            @unknown default: break
            }
        }
    }
}

extension View {
    func tile(_ palette: OXPalette, selected: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return background(palette.panel).clipShape(shape)
            .overlay(shape.strokeBorder(selected ? palette.accent : palette.line,
                                        lineWidth: selected ? 1.4 : 0.7))
    }
}
