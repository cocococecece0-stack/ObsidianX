import SwiftUI

struct CrashCard: View {
    let instance: GameInstance
    @EnvironmentObject private var model: LauncherModel
    @EnvironmentObject private var thermal: ThermalGuardService
    @EnvironmentObject private var jit: JITManager
    @AppStorage("renderer") private var renderer = "MobileGLUES"
    @State private var finding: CrashDoctor.Finding?
    @State private var note: String?
    @State private var repairing = false

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Crash Doctor", systemImage: "stethoscope").font(.headline)
                    Spacer()
                    Button { Task { await scan() } } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                    }.accessibilityLabel("Обновить диагностику")
                }
                if let issue = finding {
                    Text(issue.cause.rawValue).font(.headline).foregroundStyle(.orange)
                    Text(issue.source).font(OX.token)
                    Text(issue.explanation).font(.subheadline)
                    if let action = fix(issue) {
                        Text(action).font(.caption).foregroundStyle(.secondary)
                        Button("Починить в 1 тап") {
                            repairing = true
                            model.perform {
                                defer { repairing = false }
                                try await repair(issue)
                            }
                        }.buttonStyle(ObsidianButton()).disabled(repairing || model.busy != nil)
                    } else if issue.cause == .jit {
                        Button("Запросить JIT") { Task { await model.activate(.stikdebug) } }
                    } else {
                        Button(issue.cause == .dependency || issue.cause == .conflict ? "Открыть моды" : "Настройки") {
                            model.tab = issue.cause == .dependency || issue.cause == .conflict ? 2 : 3
                        }
                    }
                }
                if let note { Text(note).font(.subheadline).foregroundStyle(.secondary) }
            }
        }.task(id: instance.id) { await scan() }
    }

    private var newLimit: Int? {
        guard let plan = DeviceProfiler.current().plan(java: .twentyOne, profile: thermal.effective,
                    heat: thermal.sustained, mode: jit.interpreterTest ? .interpreterTest : .verifiedJIT)
        else { return nil }
        return CrashDoctor.lowerLimit(plan.capped(at: model.limit).heapMiB)
    }
    private var alternative: String { renderer == "ANGLE-Metal" ? "GL4ES" : "ANGLE-Metal" }
    private var receipt: String { "repair." + instance.id.uuidString }

    private func fix(_ issue: CrashDoctor.Finding) -> String? {
        switch issue.cause {
        case .memory: return newLimit.map { "Общий предел Xmx → \($0) МиБ" }
        case .graphics: return "Общий рендерер → \(alternative)"
        case .conflict, .dependency: return issue.jar.map { "\($0) → .disabled" }
        default: return nil
        }
    }

    private func scan() async {
        do {
            let last = try await model.library.instances.diagnose(instance.id)
            guard !Task.isCancelled else { return }
            if let last, last.digest == UserDefaults.standard.string(forKey: receipt) {
                finding = nil
                note = "Для этого отчёта исправление уже применено."
            } else {
                finding = last
                note = last == nil ? "В доступных журналах известных ошибок нет." : nil
            }
        } catch { finding = nil; note = LauncherModel.describe(error) }
    }

    private func repair(_ issue: CrashDoctor.Finding) async throws {
        guard try await model.library.instances.diagnose(instance.id) == issue,
              model.current?.id == instance.id else { await scan(); return }
        switch issue.cause {
        case .memory:
            guard let value = newLimit else { await scan(); return }
            model.limit = value
        case .graphics: renderer = alternative
        case .conflict, .dependency: try await model.library.instances.disable(issue, in: instance.id)
        default: return
        }
        UserDefaults.standard.set(issue.digest, forKey: receipt)
        finding = nil
        note = "Изменение сохранено. Проверьте результат при следующем запуске."
    }
}
