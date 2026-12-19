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
            Text(oxText("News & Shortcuts")).font(.uiText(10,bold:true))
            ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 6) {
                Link(destination: URL(string: "https://github.com/cocococecece0-stack/ObsidianX/releases")!) {
                    card("OXShard", oxText("Release notes"))
                }
                Button {
                    address = ""
                    connecting = true
                } label: {
                    card("OXSunset", oxText("Direct Connect"))
                }
                .disabled(model.busy || !model.ready)
                .accessibilityIdentifier("ox.direct")
                if !streamer {
                    ForEach(model.servers) { server in
                        Button { model.connect(server.id) } label: {
                            FavoriteTile(model: model, palette: palette, server: server)
                        }
                        .disabled(model.busy || !model.ready)
                        .contextMenu {
                            Text(server.address)
                            Button(oxText("Delete"), role: .destructive) { model.removeServer(server.id) }
                        }
                    }
                }
            }.padding(.horizontal, 1)
            }.frame(height: 56)
        }
        .padding(9).tile(palette)
        .alert(oxText("Direct Connect"), isPresented: $connecting) {
            if streamer {
                SecureField(oxText("Server address"), text: $address)
            } else {
                TextField("play.example.org:25565", text: $address)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .privacySensitive()
            }
            Button(oxText("Cancel"), role: .cancel) { address = "" }
            if !streamer {
                Button(oxText("Add favorite")) {
                    let value = address.trimmingCharacters(in: .whitespacesAndNewlines)
                    address = ""
                    DispatchQueue.main.async { model.addServer(name: value, address: value) }
                }
            }
            Button(oxText("Connect")) {
                let target = address.trimmingCharacters(in: .whitespacesAndNewlines)
                address = ""
                // Keep the address out of preferences, profile JSON and JVM flags.
                DispatchQueue.main.async {
                    model.send("direct", ["address": target])
                }
            }
        } message: {
            Text(oxText("Minecraft 1.20–1.21.x · Enter a host or IP with optional port. Servers requiring online authentication need a compatible account."))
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

private struct FavoriteTile: View {
    let model: LauncherModel
    let palette: OXPalette
    let server: DirectServer
    @AppStorage("ox.monitor") var monitor = false
    @Environment(\.scenePhase) private var phase
    @StateObject private var probe = ServerProbe()

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "server.rack")
            Text(server.name).lineLimit(1)
            if monitor { Text(probe.status).lineLimit(1) }
        }.font(.system(size: 9)).frame(width: 85,height: 54).tile(palette)
        .task(id: monitor && phase == .active && !model.busy) {
            guard monitor, phase == .active, !model.busy,
                  let url = URLComponents(string: "tcp://" + server.address),
                  let host = url.host, let port = UInt16(exactly: url.port ?? 25565) else { return }
            defer { probe.stop() }
            while !Task.isCancelled {
                probe.test(host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")), port: port)
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }
}
