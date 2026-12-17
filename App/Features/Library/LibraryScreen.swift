import SwiftUI
import UniformTypeIdentifiers

struct LibraryScreen: View {
    @EnvironmentObject private var model: LauncherModel
    var body: some View {
        List {
            NavigationLink { ProfilesScreen() } label: {
                Label(model.profile?.name ?? "Создать профиль", systemImage: "person.crop.circle")
            }.accessibilityIdentifier("profiles-link")
            Section("Инстансы") {
                NavigationLink { CreateInstance() } label: {
                    Label("Новый инстанс", systemImage: "plus.circle.fill").foregroundStyle(OX.iris)
                }
                ForEach(model.instances) { item in
                    NavigationLink { InstanceDetail(id: item.id) } label: {
                        HStack {
                            Image(systemName: model.current?.id == item.id ? "checkmark.diamond.fill" : "diamond")
                                .foregroundStyle(OX.iris)
                            VStack(alignment: .leading) {
                                Text(item.name).font(.headline)
                                Text("\(item.version) · \(item.loader.title)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }.obsidianList().navigationTitle("Библиотека")
    }
}

struct ProfilesScreen: View {
    @EnvironmentObject private var model: LauncherModel
    @FocusState private var editingName: Bool
    @State private var name = ""
    @State private var importing = false
    @State private var target: UUID?
    @State private var texture = ProfileStore.Texture.skin
    var body: some View {
        Form {
            Section("Оффлайн-профили") {
                ForEach(model.profiles) { profile in
                    Button {
                        editingName = false
                        model.perform {
                            try await model.library.accounts.select(profile.id)
                            try await model.reload()
                        }
                    } label: {
                        HStack {
                            Avatar(profile: profile)
                            Text(profile.name)
                            Spacer()
                            if model.profile?.id == profile.id { Image(systemName: "checkmark") }
                        }
                    }.accessibilityValue(model.profile?.id == profile.id ? "Активный" : "")
                }
                TextField("Ник, 3–16 символов", text: $name)
                    .focused($editingName)
                    .accessibilityIdentifier("profile-name")
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Создать и выбрать") {
                    editingName = false
                    let input = name
                    model.perform {
                        let created = try await model.library.accounts.create(input)
                        try await model.library.accounts.select(created.id)
                        name = ""
                        try await model.reload()
                    }
                }.disabled(name.isEmpty)
            }
            if let profile = model.profile {
                Section("Внешность · \(profile.name)") {
                    Button("Импорт скина PNG") { pick(.skin, profile.id) }
                    Button("Импорт плаща PNG") { pick(.cape, profile.id) }
                    if profile.skin != nil || profile.cape != nil {
                        Text("Скин \(profile.skin == nil ? "—" : "✓")   Плащ \(profile.cape == nil ? "—" : "✓")")
                    }
                }
            }
        }.obsidianList().navigationTitle("Профили")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.png]) { result in
            guard let target else { return }
            let kind = texture
            model.perform {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let png = try file.read(upToCount: 2_097_153) ?? Data()
                try await model.library.accounts.setTexture(kind, png: png, for: target)
                try await model.reload()
            }
        }
    }
    private func pick(_ kind: ProfileStore.Texture, _ id: UUID) {
        target = id
        texture = kind
        importing = true
    }
}

struct CreateInstance: View {
    @EnvironmentObject private var model: LauncherModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var version = ""
    @State private var loader = Loader.vanilla
    @State private var pack = false
    @State private var catalog: [String] = []
    @State private var loading = false
    @State private var failure: String?

    var body: some View {
        Form {
            Section {
                TextField("Название инстанса", text: $name)
                if loading { ProgressView("Каталог Mojang") }
                if let failure { Text(failure).foregroundStyle(.orange) }
                if !catalog.isEmpty {
                    Picker("Minecraft", selection: $version) {
                        ForEach(catalog, id: \.self) { Text($0).tag($0) }
                    }.pickerStyle(.navigationLink)
                }
                Button("Обновить версии") { Task { await load(true) } }.disabled(loading)
                Picker("Загрузчик", selection: $loader) {
                    ForEach(Loader.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } footer: { Text("Загружаются метаданные версии. Для Vanilla файлы игры загрузятся при первом запуске. Модовые загрузчики пока не запускаются.") }
            if loader == .fabric {
                Section {
                    Button { pack.toggle() } label: {
                        Label("One-Tap iOS Optimization Pack", systemImage: pack ? "checkmark.square.fill" : "square")
                    }.accessibilityValue(pack ? "Выбрано" : "Выключено")
                } footer: { Text("Sodium, Lithium и FerriteCore. Совместимость с графикой iOS пока не проверена.") }
            }
            Button("Создать инстанс") {
                let title = name, release = version, selected = loader
                let withPack = selected == .fabric && pack
                model.perform {
                    try await model.transfer("Minecraft \(release)") {
                        let doc = try await model.library.versions.download(release,
                            progress: model.progress("Minecraft \(release)", index: 0, count: withPack ? 4 : 1))
                        let item = try await model.library.instances.create(name: title, version: doc, loader: selected)
                        model.select(item)
                        try await model.reload()
                        dismiss()
                        if withPack {
                            do { try await model.install(ModrinthClient.pack, into: item, offset: 1) }
                            catch {
                                throw PackError(reason: LauncherModel.describe(error))
                            }
                        }
                    }
                }
            }.buttonStyle(ObsidianButton()).listRowBackground(Color.clear)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || version.isEmpty || loading)
        }.disabled(model.busy != nil).obsidianList().navigationTitle("Новый инстанс")
        .task { if catalog.isEmpty { await load(false) } }
    }

    private func load(_ refresh: Bool) async {
        loading = true
        defer { loading = false }
        do {
            let entries = try await model.library.versions.versions(refresh: refresh)
            catalog = entries.filter { $0.type == "release" }.map(\.id)
            if !catalog.contains(version) { version = catalog.contains("1.20.5") ? "1.20.5" : catalog.first ?? "" }
            failure = nil
        } catch { failure = LauncherModel.describe(error) }
    }

    private struct PackError: LocalizedError {
        let reason: String
        var errorDescription: String? { "Инстанс создан без пака. \(reason) Повторите установку в разделе «Моды»." }
    }
}

struct InstanceDetail: View {
    @EnvironmentObject private var model: LauncherModel
    let id: UUID
    @State private var records: [QuickSnapshot] = []
    @State private var restoring: QuickSnapshot?
    @State private var pendingLoader: Loader?

    var body: some View {
        Form {
            if let item = model.instances.first(where: { $0.id == id }) {
                Section(item.version) {
                    Button(model.current?.id == id ? "Выбран" : "Выбрать инстанс") { model.select(item) }
                        .disabled(model.current?.id == id)
                    Menu("Загрузчик · \(item.loader.title)") {
                        ForEach(Loader.allCases, id: \.self) { loader in
                            Button(loader.title) { pendingLoader = loader }.disabled(loader == item.loader)
                        }
                    }
                }
            }
            Section("Снимки миров и конфигурации") {
                Button("Создать снимок") {
                    model.perform { _ = try await model.library.instances.snapshot(id); try await load() }
                }
                ForEach(records) { record in
                    Button { restoring = record } label: {
                        VStack(alignment: .leading) {
                            Text(record.created.formatted(date: .abbreviated, time: .standard))
                            Text("\(record.loader.title) · \(record.version) · \(reason(record.reason))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.obsidianList().navigationTitle("Инстанс").disabled(model.busy != nil)
        .task { do { try await load() } catch { model.notice = LauncherModel.describe(error) } }
        .onChange(of: model.busy) { _, work in if work == nil { model.perform { try await load() } } }
        .confirmationDialog("Заменить saves и config? Текущие данные будут сохранены в отдельном снимке. Моды и загрузчик не изменятся.",
                            isPresented: showing($restoring), titleVisibility: .visible, presenting: restoring) { record in
            Button("Восстановить с копией", role: .destructive) {
                model.perform {
                    try await model.library.instances.restore(record.id, in: id, policy: .replaceWithBackup)
                    try await load()
                }
            }
        }
        .confirmationDialog("Сменить загрузчик? Будет создан снимок. Проверьте совместимость существующих модов.",
                            isPresented: showing($pendingLoader), titleVisibility: .visible, presenting: pendingLoader) { loader in
            Button("Выбрать \(loader.title)") {
                model.perform {
                    try await model.library.instances.changeLoader(id, to: loader)
                    try await model.reload()
                    try await load()
                }
            }
        }
    }
    private func load() async throws { records = try await model.library.instances.snapshots(id) }
    private func showing<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
    private func reason(_ reason: QuickSnapshot.Reason) -> String {
        switch reason {
        case .manual: return "Вручную"
        case .loaderChange: return "Смена загрузчика"
        case .modUpdate: return "Установка модов"
        case .beforeRestore: return "До восстановления"
        }
    }
}
