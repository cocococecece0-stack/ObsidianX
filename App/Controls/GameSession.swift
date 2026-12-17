import SwiftUI
import QuartzCore

@MainActor
final class GameSession: Identifiable {
    let id = UUID()
    let home: URL
    let files: MinecraftDownloader.Installation
    let instance: GameInstance
    let profile: LocalProfile
    let token: UUID
    let flags: [String]
    let backend: String
    let started = Date()
    private let model: LauncherModel
    private var launching = false
    private var done = false
    private var retainedSurface: OXSurface?

    init(model: LauncherModel, files: MinecraftDownloader.Installation, home: URL,
         instance: GameInstance, profile: LocalProfile, token: UUID, flags: [String]) {
        self.model = model
        self.files = files
        self.home = home
        self.instance = instance
        self.profile = profile
        self.token = token
        self.flags = flags
        backend = UserDefaults.standard.string(forKey: "renderer") ?? "MobileGLUES"
    }

    func launch(_ surface: OXSurface, size: CGSize) {
        guard !launching, !done else { return }
        retainedSurface = surface
        if let message = surface.bindGame() { finish(message); return }
        do {
            let args = try files.arguments(bundle: Bundle.main.bundleURL, username: profile.name, uuid: profile.id,
                width: Int(size.width), height: Int(size.height), fps: model.thermal.effective.fps,
                renderer: backend, flags: flags)
            launching = true
            UserDefaults.standard.set(instance.id.uuidString, forKey: "pendingGame")
            let runtime = home, directory = files.game
            Task {
                let result = await Task.detached(priority: .userInitiated) {
                    OXLaunchJava(runtime, directory, args)
                }.value
                finish(result)
            }
        } catch { finish(error.localizedDescription) }
    }

    func close(_ message: String? = nil) {
        if launching { OXClose() }
        else { finish(message) }
    }

    private func finish(_ message: String?) {
        guard !done else { return }
        done = true
        retainedSurface?.stop()
        retainedSurface = nil
        UserDefaults.standard.removeObject(forKey: "pendingGame")
        Task {
            do {
                try await model.library.instances.endSession(instance.id, token: token)
                let reports = files.game.appendingPathComponent("crash-reports")
                let urls = (try? FileManager.default.contentsOfDirectory(at: reports, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
                let crashed = urls.contains { file in
                    file.pathExtension == "txt" && ((try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) >= started
                }
                model.game = nil
                if crashed || message != nil { model.doctor = instance }
                if let message { model.gameError = message }
            } catch { model.game = nil; model.notice = error.localizedDescription }
        }
    }
}

extension LauncherModel {
    func play() async throws {
        guard let item = current, let user = profile else { tab = 1; return }
        guard !probing, busy == nil, game == nil else { return }
        guard item.loader == .vanilla else { notice = "Первый запуск поддерживает только Vanilla."; return }
        guard try await library.instances.metadata(item.id).requiredJava() == .twentyOne else {
            notice = "Игровой мост рассчитан на Java 21. Для первого запуска выберите 1.20.5."
            return
        }
        let doc = try await library.instances.manifest(item.id)
        guard case .bundledHome(let home) = try await library.runtimes.resolve(.twentyOne) else { return }
        for name in ["Stack/lwjgl-ios.jar", "Frameworks/liboxglfw.dylib", "Frameworks/liblwjgl.dylib", "Frameworks/libopenal.dylib"] {
            guard Bundle.main.url(forResource: name, withExtension: nil) != nil ||
                    FileManager.default.isReadableFile(atPath: Bundle.main.bundleURL.appendingPathComponent(name).path)
            else { throw MinecraftDownloader.Failure.missing(name) }
        }
        let session = try await library.instances.beginSession(item.id)
        do {
            let root = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
            let downloader = MinecraftDownloader(cache: root.appendingPathComponent("Minecraft"))
            var ready: MinecraftDownloader.Installation?
            try await transfer("Minecraft \(item.version)") {
                ready = try await downloader.prepare(doc, game: session.game) { [weak self] title, done, total in
                    await self?.reportDownload(title, done, total)
                }
            }
            guard let files = ready, current?.id == item.id, profile?.id == user.id else {
                throw ModrinthClient.Failure.changed
            }
            thermal.refresh()
            guard let mode = jit.modeForLaunch() else {
                try await library.instances.endSession(item.id, token: session.token)
                notice = "Файлы проверены. \(jit.status.rawValue). Для диагностики доступен явный режим -Xint."
                return
            }
            guard let plan = DeviceProfiler.current().plan(java: .twentyOne, profile: thermal.effective,
                    heat: thermal.sustained, mode: mode)?.capped(at: limit) else {
                try await library.instances.endSession(item.id, token: session.token)
                notice = "Проверьте нагрев и доступную память."
                return
            }
            tab = 0
            gameError = nil
            game = GameSession(model: self, files: files, home: home, instance: item, profile: user,
                               token: session.token, flags: plan.arguments)
        } catch {
            try await library.instances.endSession(item.id, token: session.token)
            throw error
        }
    }

    private func reportDownload(_ title: String, _ done: Int, _ total: Int) async {
        busy = "\(title) · \(done)/\(total)"
        let part = Double(done) / Double(max(total, 1))
        let value = title == "Ресурсы" ? 0.25 + part * 0.75 : part * 0.25
        let refresh = Int(value * 25) > Int((fraction ?? 0) * 25) || done == total || done == 0
        fraction = value
        if refresh { await updateStatus() }
    }
}
