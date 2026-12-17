import SwiftUI
import Combine

@main
struct ObsidianXApp: App {
    private let library = Result { try LauncherLibrary.open() }
    var body: some Scene {
        WindowGroup {
            switch library {
            case .success(let library): LauncherRoot(library: library)
            case .failure(let error):
                ContentUnavailableView("Хранилище недоступно", systemImage: "externaldrive.badge.xmark",
                                       description: Text(error.localizedDescription))
            }
        }
    }
}

@MainActor
struct LauncherRoot: View {
    @StateObject private var model: LauncherModel
    @Environment(\.scenePhase) private var phase
    init(library: LauncherLibrary) { _model = StateObject(wrappedValue: LauncherModel(library)) }

    var body: some View {
        TabView(selection: $model.tab) {
            NavigationStack { Dashboard() }.tag(0).tabItem { Label("Главная", systemImage: "diamond.fill") }
            NavigationStack { LibraryScreen() }.tag(1).tabItem { Label("Библиотека", systemImage: "square.stack.3d.up") }
            NavigationStack { ModBrowser() }.tag(2).tabItem { Label("Моды", systemImage: "shippingbox") }
            NavigationStack { SettingsScreen() }.tag(3).tabItem { Label("Настройки", systemImage: "slider.horizontal.3") }
        }
        .environmentObject(model).environmentObject(model.jit).environmentObject(model.thermal)
        .preferredColorScheme(.dark).tint(OX.iris)
        .safeAreaInset(edge: .top) {
            if let name = model.busy {
                ProgressView(value: model.fraction) { Text(name).font(.caption) }
                    .padding().background(.regularMaterial)
            }
        }
        .task {
            do { try await model.reload() } catch { model.notice = LauncherModel.describe(error) }
        }
        .onChange(of: phase, initial: true) { _, value in
            if value == .active { model.jit.foreground(); model.thermal.refresh() }
        }
        .onReceive(model.jit.$status.removeDuplicates()) { _ in Task { await model.updateStatus() } }
        .onReceive(model.thermal.$selected) { UserDefaults.standard.set($0.rawValue, forKey: "power") }
        .onReceive(model.thermal.$automatic) { UserDefaults.standard.set($0, forKey: "auto") }
        .alert("ObsidianX", isPresented: Binding(get: { model.notice != nil },
                                                 set: { if !$0 { model.notice = nil } })) {
            Button("ОК") { model.notice = nil }
        } message: { Text(model.notice ?? "") }
    }
}
