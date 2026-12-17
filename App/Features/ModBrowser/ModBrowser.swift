import SwiftUI

struct ModBrowser: View {
    @EnvironmentObject private var model: LauncherModel
    @State private var query = ""
    @State private var hits: [ModHit] = []
    @State private var loading = false
    @State private var failure: String?
    @State private var page = 0
    @State private var retry = 0
    @State private var selection: ModHit?
    @State private var resultKey = ""

    private var key: String {
        [model.current?.id.uuidString ?? "", model.current?.loader.rawValue ?? "",
         query, String(page), String(retry)].joined(separator: "|")
    }

    var body: some View {
        List {
            if let instance = model.current {
                Section {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(instance.name).font(.headline)
                            Text("\(instance.version) · \(instance.loader.title)").font(OX.token)
                        }
                        Spacer()
                        InstancePicker()
                    }
                    if instance.loader == .fabric {
                        Button("Установить пак оптимизации") {
                            install(ModrinthClient.pack, in: instance)
                        }.disabled(model.busy != nil)
                    }
                } footer: {
                    Text("Фильтры берутся из инстанса. Зависимости модов устанавливайте отдельно.")
                }
                if instance.loader == .vanilla {
                    Text("Для установки модов выберите загрузчик в библиотеке.")
                } else if loading || key != resultKey {
                    ProgressView("Поиск на Modrinth")
                } else if let failure {
                    Text(failure)
                    Button("Повторить") { retry += 1 }
                } else {
                    if hits.isEmpty { Text("Нет совместимых результатов") }
                    ForEach(hits) { hit in
                        Button { selection = hit } label: {
                            HStack(alignment: .top, spacing: 12) {
                                AsyncImage(url: hit.icon_url) { image in
                                    image.resizable().scaledToFit()
                                } placeholder: { Image(systemName: "shippingbox.fill") }
                                .frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(hit.title).font(.headline)
                                    Text(hit.description).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                                    Text("\(hit.author) · ↓ \(hit.downloads.formatted())").font(.caption)
                                }
                                Spacer()
                                Image(systemName: "arrow.down.circle").foregroundStyle(OX.iris)
                            }
                        }.buttonStyle(.plain).disabled(model.busy != nil)
                    }
                    if page > 0 { Button("Предыдущие") { page -= 1 } }
                    if hits.count == 20 { Button("Следующие") { page += 1 } }
                }
            } else {
                Button("Создать инстанс в библиотеке") { model.tab = 1 }.accessibilityIdentifier("mods-create")
            }
        }.obsidianList().navigationTitle("Modrinth")
        .searchable(text: $query, prompt: "Название мода")
        .onChange(of: query) { _, _ in page = 0 }
        .onChange(of: model.current?.id) { _, _ in page = 0; selection = nil }
        .task(id: key) { await search(key) }
        .confirmationDialog("Установить в \(model.current?.name ?? "")? Перед записью будет создан снимок.",
                            isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } }),
                            titleVisibility: .visible, presenting: selection) { hit in
            Button("Установить \(hit.title)") {
                if let item = model.current { install([(hit.id, hit.title)], in: item) }
            }
        }
    }

    private func search(_ token: String) async {
        guard let item = model.current, item.loader != .vanilla else { return }
        loading = true
        failure = nil
        do {
            try await Task.sleep(for: .milliseconds(400))
            let result = try await ModrinthClient().search(query, instance: item, offset: page * 20)
            try Task.checkCancellation()
            guard key == token else { return }
            hits = result
        } catch {
            guard !Task.isCancelled, key == token else { return }
            failure = LauncherModel.describe(error)
        }
        resultKey = token
        loading = false
    }

    private func install(_ projects: [(String, String)], in item: GameInstance) {
        model.perform {
            try await model.transfer("Моды · \(item.name)") { try await model.install(projects, into: item) }
            model.notice = "Установлено в \(item.name) · \(projects.map { $0.1 }.joined(separator: ", "))"
        }
    }
}
