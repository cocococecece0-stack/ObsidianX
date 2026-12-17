import SwiftUI
import ActivityKit

@MainActor
final class LauncherModel: ObservableObject {
    let library: LauncherLibrary
    let jit = JITManager()
    let thermal = ThermalGuardService()
    @Published var tab = 0
    @Published var profiles: [LocalProfile] = []
    @Published var profile: LocalProfile?
    @Published var instances: [GameInstance] = []
    @Published var current: GameInstance?
    @Published var notice: String?
    @Published var busy: String?
    @Published var fraction: Double?
    @Published var liveError: String?
    @Published var probing = false
    @Published var limit: Int { didSet { UserDefaults.standard.set(limit, forKey: "heap") } }
    private var live: Activity<LauncherActivity>?
    private var operation = UUID()
    private var jitTimeout: Task<Void, Never>?

    init(_ library: LauncherLibrary) {
        self.library = library
        let defaults = UserDefaults.standard
        limit = defaults.integer(forKey: "heap")
        thermal.automatic = defaults.object(forKey: "auto") as? Bool ?? true
        thermal.selected = PowerProfile(rawValue: defaults.string(forKey: "power") ?? "") ?? .balanced
    }

    func select(_ instance: GameInstance) {
        current = instance
        UserDefaults.standard.set(instance.id.uuidString, forKey: "instance")
    }

    func reload() async throws {
        profiles = try await library.accounts.list()
        profile = try await library.accounts.active()
        instances = try await library.instances.list()
        let id = UserDefaults.standard.string(forKey: "instance")
        current = instances.first { $0.id.uuidString == id } ?? instances.first
    }

    func perform(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await action() }
            catch { notice = Self.describe(error) }
        }
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case ProfileStore.Failure.duplicate: return "Этот ник уже используется."
        case ProfileStore.Failure.invalidName: return "Ник содержит от 3 до 16 латинских букв, цифр или знаков _."
        case ProfileStore.Failure.invalidPNG: return "Нужен PNG 64×64 или 64×32 до 2 МБ."
        case QuickSnapshotManager.Failure.damaged: return "Снимок повреждён. Восстановление остановлено."
        case QuickSnapshotManager.Failure.conflict: return "Есть изменения. Выберите восстановление с резервной копией."
        case InstanceStore.Failure.busy: return "Сначала закройте игру."
        case VersionManager.Failure.unsupportedJava(let v): return "Для этой версии требуется Java \(v)."
        case VersionManager.Failure.missingRequirement: return "В метаданных нет версии Java."
        case JavaRuntimeStore.Failure.digestMismatch: return "Контрольная сумма Java не совпадает."
        case JavaRuntimeStore.Failure.incompleteBundle: return "Java 21 отсутствует или повреждена."
        default: return error.localizedDescription
        }
    }

    private func content(_ detail: String, _ progress: Double?) -> ActivityContent<LauncherActivity.ContentState> {
        ActivityContent(state: .init(detail: detail, progress: progress, jit: jit.status.rawValue),
                        staleDate: Date().addingTimeInterval(180))
    }

    private func start(_ title: String, progress: Double?) async {
        jitTimeout?.cancel()
        for old in Activity<LauncherActivity>.activities { await old.end(nil, dismissalPolicy: .immediate) }
        live = nil
        liveError = nil
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            liveError = "Live Activities отключены в iOS."
            return
        }
        do {
            live = try Activity.request(attributes: LauncherActivity(title: "ObsidianX · " + title),
                                        content: content(title, progress), pushType: nil)
        } catch { liveError = error.localizedDescription }
    }

    func updateStatus() async {
        guard let live else { return }
        await live.update(content(busy ?? "Проверка JIT", fraction))
    }

    func activate(_ provider: JITProvider) async {
        guard busy == nil else { return }
        await start("JIT", progress: nil)
        let captured = live
        await jit.open(provider)
        if let message = jit.message { notice = message }
        guard captured?.id == live?.id else { return }
        await updateStatus()
        jitTimeout = Task {
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            await captured?.end(nil, dismissalPolicy: .immediate)
            if self.live?.id == captured?.id { self.live = nil }
        }
    }

    func transfer(_ title: String, action: () async throws -> Void) async throws {
        guard busy == nil else { throw InstanceStore.Failure.busy }
        operation = UUID()
        busy = title
        fraction = 0
        await start(title, progress: 0)
        do {
            try await action()
            await live?.end(content("Готово", 1), dismissalPolicy: .after(Date().addingTimeInterval(4)))
        } catch {
            await live?.end(content("Операция прервана", fraction), dismissalPolicy: .immediate)
            reset()
            throw error
        }
        reset()
    }

    private func reset() {
        live = nil
        operation = UUID()
        busy = nil
        fraction = nil
    }

    func progress(_ name: String, index: Int, count: Int) -> @Sendable (Double) -> Void {
        let token = operation
        busy = name
        fraction = Double(index) / Double(count)
        return { [weak self] portion in
            Task { @MainActor in
                guard let self, self.operation == token, self.busy == name else { return }
                let value = (Double(index) + portion) / Double(count)
                guard value >= (self.fraction ?? 0) + 0.04 || portion == 1 else { return }
                self.fraction = value
                await self.updateStatus()
            }
        }
    }

    func install(_ projects: [(String, String)], into instance: GameInstance, offset: Int = 0) async throws {
        var files = [ModFile]()
        for (index, project) in projects.enumerated() {
            let callback = progress(project.1, index: offset + index, count: offset + projects.count)
            await updateStatus()
            let file = try await ModrinthClient().download(project.0, for: instance, progress: callback)
            files.append(file)
        }
        try Task.checkCancellation()
        busy = "Снимок и установка"
        await updateStatus()
        try await library.instances.install(files, into: instance)
    }

    func probeJava() async throws {
        guard !probing, let instance = current else { return }
        probing = true
        defer { probing = false }
        guard case .bundledHome(let home) = try await library.runtimes.resolve(.twentyOne) else { return }
        guard let mode = jit.modeForLaunch() else {
            notice = "JIT не подтверждён. Для проверки включите тестовый интерпретатор в настройках."
            return
        }
        thermal.refresh()
        guard let plan = DeviceProfiler.current().plan(java: .twentyOne, profile: thermal.effective,
                heat: thermal.sustained, mode: mode)?.capped(at: limit) else {
            notice = "Запуск ограничен нагревом или памятью."
            return
        }
        let classes = Bundle.main.bundleURL.appendingPathComponent("Probe")
        guard FileManager.default.isReadableFile(atPath: classes.appendingPathComponent("ObsidianProbe.class").path)
        else { notice = "В сборке нет диагностического класса."; return }
        let session = try await library.instances.beginSession(instance.id)
        let args = plan.arguments + ["-cp", classes.path, "ObsidianProbe"]
        let message = await Task.detached(priority: .userInitiated) { () -> String in
            if let error = OXLaunchJava(home, session.game, args) { return error }
            let log = session.game.appendingPathComponent("logs/obsidian-jvm.log")
            guard let text = try? String(contentsOf: log, encoding: .utf8),
                  text.contains("ObsidianX main OK"), text.contains("ObsidianX stderr OK")
            else { return "JLI вернулся без подтверждения из main. Проверьте logs/obsidian-jvm.log." }
            return "Java 21 завершила проверку main, stdout и stderr."
        }.value
        try await library.instances.endSession(instance.id, token: session.token)
        notice = message
    }

    func checkLaunch() async throws {
        guard let current, profile != nil else { tab = 1; return }
        thermal.refresh()
        guard thermal.sustained != .critical else { notice = "Дождитесь охлаждения."; return }
        let meta = try await library.instances.metadata(current.id)
        let major = try meta.requiredJava()
        switch try await library.runtime(for: current.id) {
        case .requiresDownload:
            notice = "Скачайте Java \(major.rawValue) в настройках."
        case .requiresInstallation:
            notice = "Архив Java \(major.rawValue) проверен. Установка нативной JVM пока недоступна."
        case .ready:
            guard let mode = jit.modeForLaunch() else { notice = jit.status.rawValue; return }
            guard let plan = DeviceProfiler.current().plan(java: major, profile: thermal.effective,
                heat: thermal.sustained, mode: mode)?.capped(at: limit) else {
                notice = "Недостаточно памяти для запуска."
                return
            }
            notice = "Java \(major.rawValue) · \(plan.heapMiB) МиБ. Нужны клиент Minecraft и совместимый с iOS LWJGL. JVM и графику можно проверить отдельно."
        }
    }
}
