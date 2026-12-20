import SwiftUI

private let modes = ["Anarchy","Mini-games","PvP","BedWars","Murder","SkyBlock"]
private let networks:[DirectServer] = [
    ("Hypixel","mc.hypixel.net",Array(modes.dropFirst())),
    ("2b2t","2b2t.org",["Anarchy","PvP"]),
    ("CubeCraft","play.cubecraft.net",["Mini-games","PvP"])
].compactMap { entry in
    var server = DirectServer(name:entry.0,address:entry.1)
    server?.modes = entry.2
    return server
}

struct ServersView:View {
    @ObservedObject var model:LauncherModel
    let p:OXPalette
    @State private var selected = ""
    @State private var editing = false
    @State private var host = ""
    @State private var title = ""
    @State private var tag = modes[0]
    @State private var offline = false
    @State private var online = [UUID:Int]()
    @AppStorage("ox.streamer") private var hidden = false
    @AppStorage("ox.cacheOnly") private var cache = false
    private var entries:[DirectServer] {
        model.servers + networks.filter { net in !model.servers.contains { $0.address.lowercased() == net.address } }
    }
    private func total(_ key:String)->String {
        let values = entries.filter { $0.modes?.contains(key) == true }.compactMap { online[$0.id] }
        return cache || values.isEmpty ? "—" : String(values.reduce(0,+))
    }
    var body:some View {
        VStack(spacing:8) {
            ShelfHeader(.servers) {
                Text(oxText("Server totals")).foregroundColor(p.secondary)
                Button(oxText("Add server")) { editing = true }.padding(7).tile(p)
            }
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    Text(oxText("Server modes")).bold()
                    ForEach([""]+modes,id:\.self) { key in
                        Button { selected = selected == key ? "" : key } label: {
                            Text(key.isEmpty ? oxText("All") : oxText(key)+" · "+total(key)).padding(8).shelf(p,selected == key)
                        }
                    }
                }
            }.fixedSize(horizontal:false,vertical:true)
            ScrollView {
                VStack(spacing:6) {
                    ForEach(entries) { item in
                        NetworkCard(item:item,model:model,p:p,hidden:hidden,cache:cache,online:$online,
                                    visible:selected.isEmpty || item.modes?.contains(selected) == true)
                    }
                }
            }
        }.buttonStyle(OXPress())
        .sheet(isPresented:$editing) {
            ScrollView {
                VStack(spacing:12) {
                    TextField(oxText("Name"),text:$title).padding(9).tile(p)
                    TextField(oxText("Server address"),text:$host).textInputAutocapitalization(.never).autocorrectionDisabled().padding(9).tile(p)
                    Picker(oxText("Server modes"),selection:$tag) {
                        ForEach(modes,id:\.self) { Text(oxText($0)).tag($0) }
                    }.pickerStyle(.segmented)
                    Toggle(oxText("Offline accounts (manual label)"),isOn:$offline)
                    Button(oxText("Save")) {
                        if model.addServer(name:title.isEmpty ? host : title,address:host,mode:tag,offline:offline) {
                            editing = false;host = "";title = "";offline = false
                        }
                    }.disabled(!DirectServer.valid(host))
                }.padding()
            }.background(p.background.ignoresSafeArea()).preferredColorScheme(.dark)
        }
    }
}

private struct NetworkCard:View {
    let item:DirectServer
    @ObservedObject var model:LauncherModel
    let p:OXPalette
    let hidden,cache:Bool
    @Binding var online:[UUID:Int]
    let visible:Bool
    @StateObject private var probe = ServerProbe()
    private var count:String {
        guard let players = probe.server?.players else { return "—" }
        return players.max >= players.online && players.max > 0 ? "\(players.online) / \(players.max)" : String(players.online)
    }
    var body:some View {
        VStack {
            if visible {
                HStack {
                    if let icon = probe.icon,!hidden { Image(uiImage:icon).resizable().frame(width:32,height:32) }
                    else { Image(systemName:"network").foregroundColor(p.accent) }
                    VStack(alignment:.leading) {
                        Text(hidden ? oxText("Servers") : item.name).bold()
                        HStack {
                            if !hidden,let server = probe.server { Text(server.version.name.replacingOccurrences(of:"§[0-9a-fk-orx]",with:"",options:[.regularExpression,.caseInsensitive])).lineLimit(1) }
                            if !cache { Text(count) }
                            Text(cache ? oxText("Cache only") : probe.status)
                        }.monospacedDigit().foregroundColor(p.secondary)
                    }
                    Spacer()
                    if item.offline == true { Text(oxText("Offline accounts")).padding(5).tile(p) }
                    if model.servers.contains(where:{$0.id == item.id}) {
                        Button { model.removeServer(item.id) } label: { Image(systemName:"trash").padding(7) }
                    }
                    Button(oxText("Join")) {
                        model.open(.play);model.send("direct",["address":item.address])
                    }.padding(9).background(p.action,in:Capsule()).disabled(!model.ready)
                }.padding(9).tile(p)
            }
        }
        .onReceive(probe.$server) { online[item.id] = $0?.players?.online }
        .task(id:cache) {
            guard !cache,let url = URLComponents(string:"tcp://"+item.address),let host = url.host,
                  let port = UInt16(exactly:url.port ?? 25565) else { return }
            while !Task.isCancelled {
                probe.test(host.trimmingCharacters(in:CharacterSet(charactersIn:"[]")),port:port,game:model.current.release,resolveSRV:url.port == nil)
                try? await Task.sleep(nanoseconds:60_000_000_000)
            }
        }.onDisappear { probe.stop() }
    }
}
