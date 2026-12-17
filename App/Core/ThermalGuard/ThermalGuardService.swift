import Foundation
import Combine

@MainActor
final class ThermalGuardService: ObservableObject {
    @Published var selected: PowerProfile = .balanced
    @Published var automatic = true
    @Published private(set) var heat: Heat = .nominal
    @Published private(set) var sustained: Heat = .nominal
    private var observer: AnyCancellable?
    private var recovery: Task<Void, Never>?

    var recommended: PowerProfile { sustained.recommendation(for: selected) }
    var effective: PowerProfile { automatic ? recommended : selected }
    var warning: String? {
        switch heat {
        case .nominal: return sustained == .nominal ? nil : "Ожидание стабильного охлаждения"
        case .fair: return "Устройство нагревается. Рекомендуется \(recommended.rawValue)."
        case .serious: return "Сильный нагрев. Снизьте нагрузку или сделайте перерыв."
        case .critical: return "Критический нагрев. Приостановите игру и дайте устройству остыть."
        }
    }

    init() {
        refresh()
        observer = NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    private static func sample() -> Heat {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .serious
        }
    }

    func refresh() {
        let next = Self.sample()
        guard next != heat || next != sustained else { return }
        recovery?.cancel()
        heat = next
        if next >= sustained {
            sustained = next
            return
        }
        recovery = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            if Self.sample() == next { self.sustained = next }
            else { self.refresh() }
        }
    }
}
