import SwiftUI
import UIKit

struct PreferenceShelf:View {
    @ObservedObject var model:LauncherModel
    @ObservedObject var theme:ThemeManager
    @AppStorage("ox.video.fps") var fps = 0.0
    @AppStorage("ox.video.volume") var volume = -1.0
    @AppStorage("ox.video.lang") var language = ""
    @AppStorage("ox.updates") var checks = false
    @AppStorage("ox.power") var power = 0
    @AppStorage("ox.thermalFPS") var cap = 0
    @State private var tools = false
    @State private var diagnostics = false
    @State private var confirmation = false
    @State private var disk = false
    @State private var cleared = false
    let languages = ["":oxText("Game default"),"en_us":"English","ru_ru":"Русский","uk_ua":"Українська","es_es":"Español","de_de":"Deutsch"]
    var p:OXPalette { theme.palette }
    func section<Content:View>(_ title:String,_ icon:String,@ViewBuilder content:()->Content) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Label(title,systemImage:icon).font(.brandPixel(11,bold:true))
            content()
            Spacer(minLength:0)
        }.padding(.horizontal,12).padding(.vertical,8).frame(maxWidth:.infinity,maxHeight:.infinity).shelf(p)
    }
    private var fpsLimit:Double { power == 1 ? 45 : (power == 2 && (ProcessInfo.processInfo.physicalMemory >> 20) > 4096 ? 120 : 60) }
    var general:some View {
        section(oxText("General"),"slider.horizontal.3") {
            LauncherLanguagePicker()
            HStack {
                Text(oxText("Game language"))
                Spacer()
                Menu {
                    ForEach(languages.keys.sorted(),id:\.self) { key in
                        Button(languages[key] ?? key) { language = key }
                    }
                } label: { Label(languages[language] ?? language,systemImage:"chevron.down").padding(5).tile(p) }
            }
            Toggle(oxText("Check for Updates"),isOn:$checks)
            Toggle(oxText("Streamer Mode"),isOn:$theme.streamerMode)
            Button(oxText("Tools")) { tools = true }.padding(6).frame(maxWidth:.infinity).tile(p)
        }
    }
    var performance:some View {
        section(oxText("Performance"),"cpu") {
            HStack {
                Text(oxText("Allocated RAM"))
                Spacer()
                Text((model.autoRAM ? oxText("Auto · ") : "") + "\(model.ram) / \(model.ramLimit) MiB")
                    .monospacedDigit().foregroundColor(p.secondary)
            }
            MemorySlider(value:model.memory,limit:model.ramLimit,p:p).frame(height:18)
            HStack {
                Text(oxText("Java Runtime"))
                Spacer()
                Menu {
                    ForEach(["0","8","17","21","25"],id:\.self) { key in
                        Button(key == "0" ? oxText("Auto") : "Java "+key) { apply(key,model.renderer) }
                    }
                } label: {
                    Text(model.java == "0" ? oxText("Auto ▾") : "Java \(model.java) ▾").padding(5).tile(p)
                }
            }
            Toggle(oxText("Auto RAM"),isOn:model.flag("auto",\.autoRAM))
            Picker(oxText("Power"),selection:$power) {
                Text(oxText("Cool")).tag(1)
                Text(oxText("Balanced")).tag(0)
                Text(oxText("Maximum")).tag(2)
            }.pickerStyle(.segmented).onChange(of:power) { value in
                UserDefaults.standard.set(value == 1 ? 1 : 0,forKey:"ox.background")
                UserDefaults.standard.set(0,forKey:"ox.workers")
                if value == 2 { model.send("auto",["value":true]) }
            }
            if !theme.streamerMode { JVMEditor(model:model,p:p) }
        }
    }
    func apply(_ java:String,_ renderer:String) {
        model.send("settings",["java":java,"renderer":renderer,"name":model.selectedID,"args":model.arguments])
    }
    var video:some View {
        section(oxText("Video & Audio"),"display") {
            HStack {
                Text(oxText("Renderer"))
                Spacer()
                Menu {
                    ForEach(model.renderers.keys.sorted(),id:\.self) { key in
                        Button(model.renderers[key] ?? key) { apply(model.java,key) }
                    }
                } label: { Text((model.renderers[model.renderer] ?? model.renderer)+" ▾").padding(4).tile(p) }
            }
            ShelfSlider(title:oxText("Max FPS"),value:Binding(get:{fps == 0 ? fpsLimit : min(fpsLimit,max(10,fps))},set:{fps = $0}),range:10...fpsLimit,suffix:"",automatic:false)
            Toggle(oxText("FPS Overlay"),isOn:model.flag("hud",\.fpsOverlay))
            Text(oxText("Thermal FPS limit"))
            Picker(oxText("Thermal FPS limit"),selection:$cap) {
                Text(oxText("Off")).tag(0)
                Text("30").tag(30)
                Text("45").tag(45)
            }.pickerStyle(.segmented)
            ShelfSlider(title:oxText("Volume"),value:Binding(get:{volume < 0 ? 100 : volume},set:{volume = $0}),automatic:volume < 0)
        }
    }
    var account:some View {
        section(oxText("Diagnostics & Account"),"person.crop.circle") {
            Button { model.send("player") } label: {
                HStack {
                    Avatar(colors:p.avatarColors).frame(width:30,height:30)
                    VStack(alignment:.leading) {
                        Text(theme.playerLabel(model.username.isEmpty ? oxText("Choose player") : model.username)).font(.uiText(11,bold:true))
                        Text(oxText("Local profile")).foregroundColor(p.secondary)
                    }
                }
            }.disabled(theme.streamerMode)
            Toggle(oxText("Console Logs"),isOn:model.flag("logs",\.consoleLogs))
            Button(oxText("View Crash Logs")) { diagnostics = true }.disabled(theme.streamerMode)
            Button(oxText("Share diagnostics")) { model.send("diagnostics") }
            Button { model.send("logout") } label: {
                Label(oxText("Sign Out"),systemImage:"rectangle.portrait.and.arrow.right")
                    .frame(maxWidth:.infinity).padding(6).foregroundColor(p.pink).tile(p)
            }.disabled(model.username.isEmpty)
        }
    }
    var body:some View {
        VStack(spacing:8) {
            ShelfHeader(.settings) {
                CurrentMenu(model:model,p:p)
            }
            ScrollViewReader { proxy in
              ScrollView {
                VStack(spacing:10) {
                    HStack(alignment:.top,spacing:10) { general; performance }
                    HStack(alignment:.top,spacing:10) { video; account }
                    SettingsView(model:model,p:p)
                }
              }.scrollDismissesKeyboard(.interactively)
              .task(id:model.settingsAnchor) {
                  let anchor = model.settingsAnchor
                  guard anchor >= 0 else { return }
                  await Task.yield()
                  proxy.scrollTo(anchor,anchor:.top)
                  model.settingsAnchor = -1
              }
            }
            HStack(spacing:10) {
                Button(oxText("Storage Doctor")) { disk = true }.frame(maxWidth:.infinity).padding(7).tile(p)
                Button(cleared ? oxText("Web Cache Cleared") : oxText("Clear Web Cache")) {
                    URLCache.shared.removeAllCachedResponses()
                    cleared = true
                }.frame(maxWidth:.infinity).padding(7).tile(p)
                Button(oxText("Reset Defaults")) { confirmation = true }.frame(maxWidth:.infinity).padding(7).tile(p)
            }
        }.sheet(isPresented:$diagnostics) { DiagnosticsView(model:model) }
        .sheet(isPresented:$disk) { StorageDoctor(model:model) }
        .sheet(isPresented:$tools) { ToolsView(model:model) }
        .alert(oxText("Reset launcher preferences?"),isPresented:$confirmation) {
            Button(oxText("Cancel"),role:.cancel) {}
            Button(oxText("Reset"),role:.destructive) {
                UserDefaults.standard.removeObject(forKey:"ox.ui.language")
                power = 0; cap = 0; fps = 0; volume = -1; language = ""; checks = false
                theme.preset = .purple
                for key in ["ox.wallpaper","ox.radius","ox.blur","ox.glow"] { UserDefaults.standard.removeObject(forKey:key) }
                if model.send("auto",["value":true]) { model.autoRAM = true }
            }
        } message: { Text(oxText("Reset theme, memory mode and launch overrides. Existing game files, accounts and worlds stay intact.")) }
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
            Button(oxText("Later"),role:.cancel) {}
            Button(oxText("View release")) { UIApplication.shared.open(URL(string:"https://github.com/cocococecece0-stack/ObsidianX/releases")!) }
        }
    }
}
