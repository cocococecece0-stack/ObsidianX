import SwiftUI
import ActivityKit

struct SettingsScreen: View {
    @EnvironmentObject private var model: LauncherModel
    @EnvironmentObject private var thermal: ThermalGuardService
    @EnvironmentObject private var jit: JITManager
    @AppStorage("renderer") private var renderer = "MobileGLUES"
    @State private var device = DeviceProfiler.current()
    @State private var statuses: [JavaMajor: String] = [:]
    @State private var major: JavaMajor?
    @State private var downloading: JavaMajor?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Form {
            Section("Устройство") {
                Text("\(device.model) · \(device.chip)")
                LabeledContent("ОЗУ", value: "\(device.physicalMiB) МиБ")
                LabeledContent("Запас процесса", value: "\(device.availableMiB) МиБ")
                Button("Обновить") { Task { await refresh() } }
            }
            Section {
                Picker("Предел Xmx", selection: $model.limit) {
                    Text("Авто").tag(0)
                    ForEach(Array(stride(from: 512, through: 4096, by: 64)), id: \.self) { Text("\($0) МиБ").tag($0) }
                }
                if let major, let plan = device.plan(java: major, profile: thermal.effective,
                    heat: thermal.sustained, mode: jit.interpreterTest ? .interpreterTest : .verifiedJIT) {
                    Text("Java \(major.rawValue) · прогноз")
                    Text(plan.capped(at: model.limit).arguments.joined(separator: " ")).font(OX.token)
                } else { Text(major == nil ? "Выберите инстанс для расчёта." : "Запуск ограничен нагревом или памятью.") }
                Toggle("Тестовый интерпретатор", isOn: $jit.interpreterTest)
                if jit.interpreterTest { Text(JITManager.warning).foregroundStyle(.orange) }
            } header: { Text("JVM") } footer: { Text("Ручной предел может только уменьшить безопасный бюджет.") }
            Section("Java") {
                ForEach(JavaMajor.allCases, id: \.self) { version in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("OpenJDK \(version.rawValue)").font(.headline)
                        Text(statuses[version] ?? "Проверка…").font(.caption)
                        if downloading == version { ProgressView() }
                        else if version != .twentyOne {
                            Button("Получить архив") { download(version) }.disabled(downloading != nil)
                        }
                    }
                }
            }
            Section {
                Picker("Рендерер", selection: $renderer) {
                    ForEach(["GL4ES", "ANGLE-Metal", "MobileGLUES"], id: \.self) { Text($0).tag($0) }
                }
                Toggle("Mini-HUD", isOn: $miniHUD)
                NavigationLink("Редактор HUD") { HUDEditor() }.accessibilityIdentifier("open-hud-editor")
                NavigationLink("Графика и управление") { GameSurface() }
            } footer: { Text("Проверка рендерера и ввода работает отдельно от клиента Minecraft.") }
            Section("Thermal Guard") {
                Toggle("Автоснижение нагрузки", isOn: $thermal.automatic)
                Text(thermal.warning ?? "Температура в норме")
            }
            Section("Live Activities") {
                Text(ActivityAuthorizationInfo().areActivitiesEnabled ? "Разрешены системой" : "Отключены системой")
                if let error = model.liveError { Text(error).foregroundStyle(.orange) }
            }
        }.obsidianList().navigationTitle("Настройки")
        .task(id: model.current?.id) { await refresh() }
        .onChange(of: phase) { _, value in if value == .active { Task { await refresh() } } }
    }

    @AppStorage("miniHUD") private var miniHUD = true

    private func download(_ version: JavaMajor) {
        downloading = version
        model.perform {
            defer { downloading = nil }
            _ = try await model.library.runtimes.resolve(version)
            await refresh()
        }
    }

    private func refresh() async {
        device = .current()
        if let id = model.current?.id {
            let metadata = try? await model.library.instances.metadata(id)
            major = try? metadata?.requiredJava()
        } else { major = nil }
        for version in JavaMajor.allCases {
            do {
                if version == .twentyOne {
                    _ = try await model.library.runtimes.resolve(version)
                    statuses[version] = "Встроена в IPA"
                } else {
                    let cached = try await model.library.runtimes.cachedArchive(version)
                    statuses[version] = cached == nil ? "Нет в кэше" : "Архив проверен · JVM не установлена"
                }
            } catch { statuses[version] = LauncherModel.describe(error) }
        }
    }
}
