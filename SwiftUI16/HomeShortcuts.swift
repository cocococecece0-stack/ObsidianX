// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct HomeShortcuts: View {
    @ObservedObject var model: LauncherModel
    let palette: OXPalette
    let streamer: Bool
    @State private var connecting = false
    @State private var address = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("News & Shortcuts").bold()
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Link(destination: URL(string: "https://github.com/cocococecece0-stack/ObsidianX/releases")!) {
                    card("OXShard", "Release notes")
                }
                Button {
                    address = ""
                    connecting = true
                } label: {
                    card("OXSunset", "Direct Connect")
                }
                .disabled(model.busy || !model.ready)
                .accessibilityIdentifier("ox.direct")
                if !streamer {
                    ForEach(model.servers) { server in
                        Button { model.connect(server.id) } label: {
                            card("OXFortress", server.name).lineLimit(1)
                        }
                        .disabled(model.busy || !model.ready)
                        .contextMenu {
                            Text(server.address)
                            Button("Удалить", role: .destructive) { model.removeServer(server.id) }
                        }
                    }
                }
            }.padding(.horizontal, 1)
            }
        }
        .padding(9).tile(palette)
        .alert("Direct Connect", isPresented: $connecting) {
            if streamer {
                SecureField("Server address", text: $address)
            } else {
                TextField("play.example.org:25565", text: $address)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .privacySensitive()
            }
            Button("Cancel", role: .cancel) { address = "" }
            if !streamer {
                Button("В избранное") {
                    let value = address.trimmingCharacters(in: .whitespacesAndNewlines)
                    address = ""
                    DispatchQueue.main.async { model.addServer(name: value, address: value) }
                }
            }
            Button("Connect") {
                let target = address.trimmingCharacters(in: .whitespacesAndNewlines)
                address = ""
                // Keep the address out of preferences, profile JSON and JVM flags.
                DispatchQueue.main.async {
                    model.send("direct", ["address": target])
                }
            }
        } message: {
            Text("Minecraft 1.20–1.21.x · Enter a host or IP with optional port. Servers requiring online authentication need a compatible account.")
        }
        .onDisappear { address = "" }
    }

    private func card(_ image: String, _ title: String) -> some View {
        VStack(spacing: 0) {
            model.artwork(image, small: true).resizable().scaledToFill()
                .frame(width: 79, height: 33).clipped()
            Text(title).font(.system(size: 9, weight: .semibold))
                .frame(width: 79, height: 21)
        }.tile(palette)
    }
}
