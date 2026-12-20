// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct HomeShortcuts: View {
    @ObservedObject var model: LauncherModel
    let palette: OXPalette
    let streamer: Bool
    @StateObject private var probe = ServerProbe()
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
                            Button(oxText("Favorite server")) {
                                UserDefaults.standard.set(server.id.uuidString,forKey:"ox.widget.favorite")
                                model.syncWidgets()
                            }
                            Button(oxText("Delete"), role: .destructive) { model.removeServer(server.id) }
                        }
                    }
                }
            }.padding(.horizontal, 1)
            }.frame(height: 56)
        }
        .padding(9).tile(palette)
        .sheet(isPresented:$connecting,onDismiss:{probe.stop();probe.reset()}) {
            ScrollView {
            VStack(alignment:.leading,spacing:14) {
            Text(oxText("Direct Connect")).font(.headline)
            Group {
            if streamer {
                SecureField(oxText("Server address"), text: $address)
            } else {
                TextField("play.example.org:25565", text: $address)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .privacySensitive()
            }
            }.textFieldStyle(.roundedBorder)
            if !streamer && !probe.checking { ServerSummary(probe:probe,game:model.current.release).fixedSize(horizontal:false,vertical:true) }
            HStack {
            Button(oxText("Cancel"), role: .cancel) { address = "";connecting = false }
            if !streamer {
                Button {
                    if let url = URLComponents(string:"tcp://"+address),let host = url.host,let port = UInt16(exactly:url.port ?? 25565) {
                        probe.test(host.trimmingCharacters(in:CharacterSet(charactersIn:"[]")),port:port,game:model.current.release,resolveSRV:url.port == nil)
                    }
                } label: {
                    Text(oxText("Check server")).opacity(probe.checking ? 0 : 1)
                        .overlay { if probe.checking { ProgressView().controlSize(.small).accessibilityLabel(oxText("Checking…")) } }
                }.disabled(probe.checking || !DirectServer.valid(address))
            }
            if !streamer {
                Button(oxText("Add favorite")) {
                    connecting = false
                    let value = address.trimmingCharacters(in: .whitespacesAndNewlines)
                    address = ""
                    DispatchQueue.main.async { model.addServer(name: value, address: value) }
                }
            }
            Button(oxText("Connect")) {
                connecting = false
                let target = address.trimmingCharacters(in: .whitespacesAndNewlines)
                address = ""
                // Keep the address out of preferences, profile JSON and JVM flags.
                DispatchQueue.main.async {
                    model.send("direct", ["address": target])
                }
            }
            }.buttonStyle(.bordered).fixedSize(horizontal:false,vertical:true)
            Text(oxText("Minecraft 1.20–1.21.x · Enter a host or IP with optional port. Servers requiring online authentication need a compatible account."))
            }.padding().onChange(of:address){ _ in probe.stop();probe.reset() }
            }.preferredColorScheme(.dark)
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
            if let icon = probe.icon,monitor { Image(uiImage:icon).resizable().frame(width:14,height:14) }
            else { Image(systemName: "server.rack") }
            Text(server.name).lineLimit(1)
            if monitor { Text((probe.server?.count ?? "")+" "+probe.status).lineLimit(1).minimumScaleFactor(0.65) }
        }.font(.system(size: 9)).frame(width: 85,height: 54).tile(palette)
        .task(id: monitor && phase == .active && !model.busy) {
            guard monitor, phase == .active, !model.busy,
                  let url = URLComponents(string: "tcp://" + server.address),
                  let host = url.host, let port = UInt16(exactly: url.port ?? 25565) else { return }
            defer { probe.stop() }
            while !Task.isCancelled {
                probe.test(host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")), port: port,game:model.current.release,resolveSRV:url.port == nil)
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }
}

final class ServerProbe:ObservableObject {
    @Published var status = ""
    @Published var server:JavaStatus?
    @Published var icon:UIImage?
    private var active:StatusClient?
    var checking:Bool { active != nil }
    func stop() { active?.cancel();active = nil }
    func reset() { server = nil;icon = nil;status = "" }
    func test(_ host:String,port:UInt16,game:String,resolveSRV:Bool = true) {
        stop();reset()
        let client = StatusClient();active = client;status = oxText("Checking…")
        client.start(host:host,port:port,game:game,resolveSRV:resolveSRV) { [weak self,weak client] result,ms in
            guard let self,let client,self.active === client else { return }
            self.active = nil;self.server = result
            self.status = result == nil ? oxText("Offline") : (ms < 0 ? "— ms" : "\(ms) ms")
            if let png = result?.favicon,png.hasPrefix("data:image/png;base64,"),
               let bytes = Data(base64Encoded:String(png.dropFirst(22))),let image = UIImage(data:bytes),image.size == CGSize(width:64,height:64) { self.icon = image }
        }
    }
}
struct ServerSummary:View {
    @ObservedObject var probe:ServerProbe
    let game:String
    private func render(_ component:JavaStatus.Message,_ inherited:Color = .white,depth:Int = 0) -> Text {
        guard depth<8 else { return Text("") }
        let names = ["black","dark_blue","dark_green","dark_aqua","dark_red","dark_purple","gold","gray","dark_gray","blue","green","aqua","red","light_purple","yellow","white"]
        let colors = [0,0x0000aa,0x00aa00,0x00aaaa,0xaa0000,0xaa00aa,0xffaa00,0xaaaaaa,0x555555,0x5555ff,0x55ff55,0x55ffff,0xff5555,0xff55ff,0xffff55,0xffffff]
        let token = component.color ?? ""
        var color = names.firstIndex(of:token).map{Color(rgb:colors[$0])} ?? inherited
        if token.hasPrefix("#"),let hex = Int(token.dropFirst(),radix:16),token.count == 7 { color = Color(rgb:hex) }
        var text = Text("")
        for (i,piece) in component.text.prefix(512).components(separatedBy:"§").prefix(48).enumerated() {
            if i>0,let c = piece.first { color = c.hexDigitValue.map{ Color(rgb:colors[$0]) } ?? inherited }
            text = text + Text(String(piece.dropFirst(i>0 ? 1 : 0))).foregroundColor(color)
        }
        for part in component.extra.prefix(24) { text = text + render(part,color,depth:depth+1) }
        return text
    }
    var body:some View {
        HStack {
            if let icon = probe.icon { Image(uiImage:icon).interpolation(.none).resizable().frame(width:46,height:46) }
            VStack(alignment:.leading) {
                if let server = probe.server {
                    if let message = server.description { render(message).lineLimit(3) }
                    Text(server.version.name+" · "+server.count+" · "+probe.status).monospacedDigit()
                    if let protocolID = JavaStatus.protocolFor(game) {
                        let match = server.version.protocolID == protocolID
                        Text(oxText(match ? "Protocol matches" : "Different protocol")).foregroundColor(match ? .green : .orange)
                    }
                } else { Text(probe.status) }
            }
        }.font(.caption)
    }
}
