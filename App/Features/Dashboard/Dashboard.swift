import SwiftUI

struct Dashboard: View {
    @EnvironmentObject private var model: LauncherModel
    @EnvironmentObject private var jit: JITManager
    @EnvironmentObject private var heat: ThermalGuardService
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 0) {
                    Text("Obsidian") + Text("X").foregroundColor(OX.iris)
                    Spacer()
                    Text("JAVA").font(OX.token).foregroundStyle(OX.iris)
                }.font(OX.display)
                NavigationLink { ProfilesScreen() } label: {
                    HStack(spacing: 12) {
                        Avatar(profile: model.profile)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.profile?.name ?? "Создать профиль").font(.headline)
                            Text("Локальный профиль").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
                .accessibilityIdentifier("dashboard-profile")
                Panel {
                    VStack(spacing: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("ИНСТАНС").tracking(1.6).font(OX.token).foregroundStyle(OX.iris)
                                Text(model.current?.name ?? "Новый мир").font(.title.bold())
                                if let item = model.current {
                                    InstancePicker()
                                    Text("\(item.version) · \(item.loader.title)").font(.subheadline)
                                } else {
                                    Text("Выберите версию и загрузчик в библиотеке.")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                            if !size.isAccessibilitySize { Crystal().frame(width: 84, height: 110) }
                        }
                        Button {
                            model.perform { try await model.play() }
                        } label: {
                            if model.current == nil || model.profile == nil {
                                Label("К библиотеке", systemImage: "plus")
                            } else { Label("Играть", systemImage: "play.fill") }
                        }.buttonStyle(ObsidianButton()).disabled(model.busy != nil)
                    }
                }
                Panel {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("JIT", systemImage: "cpu").font(.headline)
                            Spacer()
                            Menu("Активация") {
                                ForEach(JITProvider.allCases, id: \.self) { p in
                                    Button(p.rawValue) { Task { await model.activate(p) } }
                                }
                            }.frame(minHeight: 44).disabled(model.busy != nil)
                        }
                        Text(jit.interpreterTest ? JITManager.warning : jit.status.rawValue)
                            .font(.subheadline).foregroundStyle(jit.status == .ready ? OX.mint : .orange)
                    }
                }
                Text("Профиль питания").font(.headline)
                Group {
                    if size.isAccessibilitySize {
                        powerPicker.pickerStyle(.menu)
                    } else {
                        powerPicker.pickerStyle(.segmented)
                    }
                }.sensoryFeedback(.selection, trigger: heat.selected)
                Panel {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Thermal Guard", systemImage: "thermometer.medium").font(.headline)
                        HStack(spacing: 5) {
                            ForEach(0..<4) { i in
                                Capsule().fill(i <= heat.heat.rawValue ? color : Color.white.opacity(0.12))
                                    .frame(height: 5)
                            }
                        }.accessibilityHidden(true)
                        Text(heat.warning ?? "Температура в норме").foregroundStyle(color)
                        Text("\(heat.effective.rawValue) · цель до \(heat.effective.fps) FPS")
                            .foregroundStyle(.secondary)
                    }.font(.subheadline).animation(reduce ? nil : .spring(duration: 0.35), value: heat.heat)
                }
                if let instance = model.current { CrashCard(instance: instance).id(instance.id) }
                Panel {
                    VStack(alignment: .leading, spacing: 10) {
                        NavigationLink { GameSurface() } label: {
                            Label("Графика и управление", systemImage: "gamecontroller").frame(minHeight: 44)
                        }
                        NavigationLink { HUDEditor() } label: {
                            Label("Редактор HUD", systemImage: "rectangle.and.hand.point.up.left").frame(minHeight: 44)
                        }
                        if model.current != nil {
                            Button("Проверить JVM 21") { confirmProbe = true }.frame(minHeight: 44)
                                .disabled(model.busy != nil || model.probing)
                            if model.probing { ProgressView("Запуск HotSpot") }
                        }
                    }
                }
            }.padding(20).frame(maxWidth: 640)
        }.background(OX.ink.ignoresSafeArea()).toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Запустить диагностику Java 21? HotSpot можно вызвать один раз за сеанс. При ошибке JVM приложение может закрыться. На время теста stdout и stderr записываются в журнал инстанса.",
                            isPresented: $confirmProbe, titleVisibility: .visible) {
            Button("Запустить тест") { model.perform { try await model.probeJava() } }
        }
    }

    @State private var confirmProbe = false

    private var powerPicker: some View {
        Picker("Профиль питания", selection: $heat.selected) {
            ForEach(PowerProfile.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
    }

    private var color: Color {
        switch heat.heat {
        case .nominal: return OX.mint
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        }
    }
}

struct InstancePicker: View {
    @EnvironmentObject private var model: LauncherModel
    var body: some View {
        Menu {
            ForEach(model.instances) { item in
                Button("\(item.name) · \(item.version) · \(item.loader.title)") { model.select(item) }
            }
        } label: {
            Label("Сменить", systemImage: "chevron.up.chevron.down").font(.subheadline).frame(minHeight: 44)
        }
    }
}

struct Avatar: View {
    let profile: LocalProfile?
    var body: some View {
        Group {
            if let data = profile?.skin, let image = UIImage(data: data)?.cgImage,
               let head = image.cropping(to: CGRect(x: 8, y: 8, width: 8, height: 8)) {
                Image(decorative: head, scale: 1).interpolation(.none).resizable()
            } else {
                Text(String(profile?.name.prefix(1) ?? "+")).font(.title2.bold()).foregroundStyle(OX.iris)
            }
        }
        .frame(width: 46, height: 46).background(OX.iris.opacity(0.16))
        .clipShape(.rect(cornerRadius: 13)).accessibilityHidden(true)
    }
}
