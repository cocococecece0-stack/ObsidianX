import UIKit
import Combine
import Darwin

@MainActor
final class JITManager: ObservableObject {
    enum Status: String {
        case unknown = "Статус процесса недоступен"
        case unsignedForDebug = "Подпись не разрешает отладку"
        case inactive = "Ожидание отладчика"
        case attached = "Флаг отладки установлен. JIT ещё не подтверждён"
        case executablePages = "Доступны исполняемые страницы. Ожидание проверки JVM"
        case ready = "JIT подтверждён"
    }

    @Published private(set) var status: Status = .unknown
    @Published private(set) var message: String?
    @Published var interpreterTest = false
    static let warning = "Только для тестов. С -Xint возможны 5–10 FPS или ниже."

    // Only a successful backend check for this process may authorize compiled mode.
    private let verifyBackend: (() -> Bool)?
    private var recheck: Task<Void, Never>?

    init(verifyBackend: (() -> Bool)? = nil) {
        self.verifyBackend = verifyBackend
        refresh()
    }

    func modeForLaunch() -> ExecutionMode? {
        refresh()
        if interpreterTest { return .interpreterTest }
        return status == .ready ? .verifiedJIT : nil
    }

    func refresh() {
        guard let flags = Self.signingFlags() else { status = .unknown; return }
        if flags & 0x10000000 != 0 { // CS_DEBUGGED can remain set after detach.
            if verifyBackend?() == true {
                status = .ready
            } else {
                status = Self.canProtectPage() ? .executablePages : .attached
            }
        } else {
            status = flags & 0x4 == 0 ? .unsignedForDebug : .inactive
        }
    }

    func foreground() {
        recheck?.cancel()
        refresh()
        recheck = Task { [weak self] in
            for _ in 0..<10 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, self.status != .ready else { return }
                self.refresh()
            }
        }
    }

    func open(_ provider: JITProvider) async {
        refresh()
        message = nil
        guard status != .ready else { return }
        guard status != .unsignedForDebug else {
            message = "Проверьте get-task-allow в фактической подписи."
            return
        }
        let device = DeviceProfiler.current()
        // A15 and later use SPTM/TXM. Unknown chips use the modern request.
        let modernChip = !["A12 Bionic", "A13 Bionic", "A14 Bionic"].contains(device.chip)
        let script = modernChip && ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
        guard let id = Bundle.main.bundleIdentifier,
              let url = provider.link(bundleID: id, pid: getpid(), useUniversalScript: script),
              UIApplication.shared.canOpenURL(url) else {
            message = "Приложение \(provider.rawValue) недоступно."
            return
        }
        if provider != .stikdebug {
            message = "В My Apps удерживайте ObsidianX и выберите Enable JIT, если эта функция доступна."
        }
        if !(await UIApplication.shared.open(url, options: [:])) {
            message = "Не удалось открыть \(provider.rawValue)."
        }
    }

    // Probe a single empty page. Never request RWX or execute generated code.
    // Success does not validate HotSpot or the TXM protocol.
    private static func canProtectPage() -> Bool {
        let size = Int(getpagesize())
        guard let page = mmap(nil, size, PROT_READ | PROT_WRITE,
                              MAP_PRIVATE | MAP_ANON, -1, 0), page != MAP_FAILED else { return false }
        defer { _ = munmap(page, size) }
        return mprotect(page, size, PROT_READ | PROT_EXEC) == 0
    }

    // Read-only Darwin CS_OPS_STATUS. This symbol is outside the public SDK.
    private static func signingFlags() -> UInt32? {
        typealias CSOps = @convention(c) (pid_t, UInt32, UnsafeMutableRawPointer, Int) -> Int32
        guard let handle = dlopen(nil, RTLD_NOW) else { return nil }
        defer { dlclose(handle) }
        guard let symbol = dlsym(handle, "csops") else { return nil }
        let read = unsafeBitCast(symbol, to: CSOps.self)
        var flags: UInt32 = 0
        guard read(getpid(), 0, &flags, MemoryLayout<UInt32>.size) == 0 else { return nil }
        return flags
    }
}
