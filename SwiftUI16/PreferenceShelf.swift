import SwiftUI
import UIKit

struct PreferenceShelf:View {
    @ObservedObject var model:LauncherModel
    @ObservedObject var theme:ThemeManager
    @AppStorage("ox.video.fps") var fps = 0.0
    @AppStorage("ox.video.volume") var volume = -1.0
    @AppStorage("ox.video.lang") var language = ""
    @AppStorage("ox.updates") var checks = false
    @State private var diagnostics = false
    @State private var confirmation = false
    @State private var cleared = false
    let languages = ["":"Game default","en_us":"English","ru_ru":"Русский","uk_ua":"Українська","es_es":"Español","de_de":"Deutsch"]
    var p:OXPalette { theme.palette }
    func section<Content:View>(_ title:String,_ icon:String,@ViewBuilder content:()->Content) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Label(title,systemImage:icon).font(.voxel(11,bold:true))
            Spacer(minLength:0)
            content()
        }.padding(.horizontal,12).padding(.vertical,8).frame(maxWidth:.infinity,maxHeight:.infinity).shelf(p)
    }
    var general:some View {
        section("General","slider.horizontal.3") {
            HStack {
                Text("Game language")
                Spacer()
                Menu {
                    ForEach(languages.keys.sorted(),id:\.self) { key in
                        Button(languages[key] ?? key) { language = key }
                    }
                } label: { Label(languages[language] ?? language,systemImage:"chevron.down").padding(5).tile(p) }
            }
            Toggle("Check for Updates",isOn:$checks)
            Toggle("Streamer Mode",isOn:$theme.streamerMode)
        }
    }
    var performance:some View {
        section("Performance","cpu") {
            HStack {
                Text("Allocated RAM")
                Spacer()
                Text((model.autoRAM ? "Auto · " : "") + "\(model.ram) / \(model.ramLimit) MiB")
                    .monospacedDigit().foregroundColor(p.secondary)
            }
            MemorySlider(value:model.memory,limit:model.ramLimit,p:p).frame(height:18)
            HStack {
                Text("Java Runtime")
                Spacer()
                Menu {
                    ForEach(["0","8","17","21","25"],id:\.self) { key in
                        Button(key == "0" ? "Auto" : "Java "+key) { apply(key,model.renderer) }
                    }
                } label: {
                    Text(model.java == "0" ? "Auto ▾" : "Java \(model.java) ▾").padding(5).tile(p)
                }
            }
            Button { model.detail = .preferences } label: {
                Label("JVM Arguments",systemImage:"terminal").frame(maxWidth:.infinity).frame(height:21).tile(p)
            }
        }
    }
    func apply(_ java:String,_ renderer:String) {
        model.send("settings",["java":java,"renderer":renderer,"name":model.selectedID,"args":model.arguments])
    }
    var video:some View {
        section("Video & Audio","display") {
            HStack {
                Text("Renderer")
                Spacer()
                Menu {
                    ForEach(model.renderers.keys.sorted(),id:\.self) { key in
                        Button(model.renderers[key] ?? key) { apply(model.java,key) }
                    }
                } label: { Text((model.renderers[model.renderer] ?? model.renderer)+" ▾").padding(4).tile(p) }
            }
            ShelfSlider(title:fps == 0 ? "Max FPS · Game default" : "Max FPS",value:Binding(get:{fps == 0 ? 120 : fps},set:{fps = $0}),range:10...260,suffix:"")
            ShelfSlider(title:volume < 0 ? "Volume · Game" : "Volume",value:Binding(get:{volume < 0 ? 100 : volume},set:{volume = $0}))
        }
    }
    var account:some View {
        section("Account","person.crop.circle") {
            Button { model.send("player") } label: {
                HStack {
                    Avatar(colors:p.avatarColors).frame(width:30,height:30)
                    VStack(alignment:.leading) {
                        Text(theme.playerLabel(model.username.isEmpty ? "Choose player" : model.username)).font(.voxel(11,bold:true))
                        Text("Local profile").foregroundColor(p.secondary)
                    }
                }
            }.disabled(theme.streamerMode)
            Spacer(minLength:0)
            Button { model.send("logout") } label: {
                Label("Sign Out",systemImage:"rectangle.portrait.and.arrow.right")
                    .frame(maxWidth:.infinity).padding(6).foregroundColor(p.pink).tile(p)
            }.disabled(model.username.isEmpty)
        }
    }
    var body:some View {
        VStack(spacing:8) {
            ShelfHeader(.settings) {
                CurrentMenu(model:model,p:p)
                ShelfButton(name:"Advanced",icon:"gearshape",p:p) { model.detail = .preferences }
            }
            HStack(spacing:10) { general; performance }.frame(height:120)
            HStack(spacing:10) { video; account }.frame(height:123)
            HStack(spacing:10) {
                Button(cleared ? "Web Cache Cleared" : "Clear Web Cache") {
                    URLCache.shared.removeAllCachedResponses()
                    cleared = true
                }.frame(maxWidth:.infinity).padding(7).tile(p)
                Button("View Crash Logs") { diagnostics = true }.frame(maxWidth:.infinity).padding(7).tile(p).disabled(theme.streamerMode)
                Button("Reset Defaults") { confirmation = true }.frame(maxWidth:.infinity).padding(7).tile(p)
            }
        }.sheet(isPresented:$diagnostics) { DiagnosticsView(model:model) }
        .alert("Reset launcher preferences?",isPresented:$confirmation) {
            Button("Cancel",role:.cancel) {}
            Button("Reset",role:.destructive) {
                fps = 0; volume = -1; language = ""; checks = false
                theme.preset = .purple
                for key in ["ox.wallpaper","ox.radius","ox.blur","ox.glow"] { UserDefaults.standard.removeObject(forKey:key) }
                if model.send("auto",["value":true]) { model.autoRAM = true }
            }
        } message: { Text("Reset theme, memory mode and launch overrides. Existing game files, accounts and worlds stay intact.") }
    }
}

struct ReleaseCheck:ViewModifier {
    @AppStorage("ox.updates") var enabled = false
    @AppStorage("ox.lastCheck") var last = 0.0
    @State private var available = ""
    func body(content:Content) -> some View {
        content.task(id:enabled) {
            guard enabled, Date().timeIntervalSince1970-last > 86400,
                  let url = URL(string:"https://api.github.com/repos/cocococecece0-stack/ObsidianX/releases?per_page=10"),
                  let current = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String else { return }
            do {
                let (data,response) = try await URLSession.shared.data(from:url)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let rows = try JSONSerialization.jsonObject(with:data) as? [[String:Any]],!Task.isCancelled else { return }
                last = Date().timeIntervalSince1970
                for row in rows {
                    guard let tag = row["tag_name"] as? String,
                          tag.range(of:"^v[0-9]+[.][0-9]+(-pre)?$",options:.regularExpression) != nil else { continue }
                    let number = String(tag.dropFirst().prefix { $0 != "-" })
                    if number.compare(current,options:.numeric) == .orderedDescending { available = tag }
                    break
                }
            } catch { return }
        }.alert("ObsidianX " + available,isPresented:Binding(get:{ !available.isEmpty },set:{ if !$0 { available = "" } })) {
            Button("Later",role:.cancel) {}
            Button("View release") { UIApplication.shared.open(URL(string:"https://github.com/cocococecece0-stack/ObsidianX/releases")!) }
        }
    }
}
