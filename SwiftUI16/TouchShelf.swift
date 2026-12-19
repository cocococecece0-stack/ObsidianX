import SwiftUI
import GameController

struct ShelfSlider: View {
    let title:String
    @Binding var value: Double
    var range:ClosedRange<Double> = 0...100
    var suffix = "%"
    var automatic = false
    var finish:()->Void = {}
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text(title)
                Spacer()
                Text(automatic ? oxText("Game default") : String(Int(value.rounded()))+suffix).monospacedDigit().font(.caption2)
            }
            GeometryReader { g in
                let track = max(1,g.size.width - 12)
                let distance = range.upperBound - range.lowerBound
                let x = CGFloat(min(1,max(0,(value-range.lowerBound)/distance))) * track
                ZStack(alignment:.leading) {
                    Capsule().fill(.white.opacity(0.12)).frame(height:4)
                    Capsule().fill(.tint).frame(width:x+6,height:4)
                    Circle().fill(.white).frame(width:12,height:12).offset(x:x)
                }.frame(height:20).contentShape(Rectangle())
                 .gesture(DragGesture(minimumDistance:0).onChanged { event in
                     let fraction = Double(min(1,max(0,(event.location.x-6)/track)))
                     value = (range.lowerBound+distance*fraction).rounded()
                 }.onEnded { _ in finish() })
            }.frame(height:20).accessibilityElement().accessibilityLabel(title)
                .accessibilityValue(String(Int(value))+suffix)
                .accessibilityAdjustableAction { adjustment in
                    value = min(range.upperBound,max(range.lowerBound,value + (adjustment == .increment ? 1.0 : -1.0)))
                    finish()
                }
        }
    }
}

struct TouchShelf: View {
    @ObservedObject var model:LauncherModel
    let p:OXPalette
    @State private var hardware = [String:Int]()
    @State private var tab = 0
    @State private var pads = [StudioPad]()
    @State private var labels = [String]()
    @State private var speed = 100.0
    @State private var alpha = 78.0
    @State private var vibration = true
    @State private var hide = false
    @State private var screenshot:UIImage?
    @AppStorage("ox.streamer") var hidden = false
    var body: some View {
        VStack(spacing:9) {
            ShelfHeader(.controls) {
                LayoutPicker(model:model,instance:model.selectedID,changed:load)
                CurrentMenu(model:model,p:p) }
            ShelfTabs(labels:[oxText("Onscreen Touch"),oxText("Gamepad"),oxText("Keyboard & Mouse")],index:$tab,p:p)
            GeometryReader { area in
                ZStack {
                    Group {
                        if let screenshot, !hidden { Image(uiImage:screenshot).resizable() }
                        else { model.artwork("OXUIWorld").resizable() }
                    }.scaledToFill().frame(width:area.size.width,height:area.size.height).clipped()
                    if tab == 0 {
                        ForEach(pads) { pad in padView(pad,area.size) }
                    } else {
                        HardwareMap(bindings:$hardware,gamepad:tab == 1).background(p.ink.opacity(0.94))
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius:13))
            VStack(spacing:9) {
                HStack(spacing:24) {
                    if tab == 0 {
                        ShelfSlider(title:oxText("Button Opacity"),value:$alpha,range:15...100,finish:saveOpacity).disabled(pads.isEmpty)
                    } else {
                        Toggle(oxText("Hide with controller"),isOn:$hide).onChange(of:hide) { value in model.send("touch",["hide":value]) }
                    }
                    ShelfSlider(title:oxText("Touch Sensitivity"),value:$speed,range:10...200) { model.send("touch",["speed":speed]) }
                }
                HStack {
                    Toggle(oxText("Haptic Feedback"),isOn:$vibration).frame(width:160)
                        .onChange(of:vibration) { value in model.send("touch",["haptic":value]) }
                    Spacer()
                    if tab != 0 {
                        Button(oxText("Reset")) { hardware = [:] }
                        Button(oxText("Apply")) {
                            guard let index = pads.firstIndex(where: \.isMenu) else { return }
                            var next = pads
                            next[index].hardware = hardware
                            if let data = try? JSONEncoder().encode(next),model.send("save",["pads":data,"name":model.selectedID]) { pads = next }
                        }.disabled(pads.isEmpty)
                    }
                    ShelfButton(name:oxText("Input settings"),icon:"slider.horizontal.3",p:p) { model.send("inputSettings") }.disabled(hidden)
                    ShelfButton(name:oxText("Edit Layout"),icon:"pencil",p:p,primary:true) { model.detail = .editor }
                }
            }.padding(11).shelf(p)
        }.onAppear { load() }.onChange(of:model.selectedID) { _ in load() }
    }
    func padView(_ pad:StudioPad,_ size:CGSize) -> some View {
        let width = min(size.width,CGFloat(pad.size)*0.52)
        let height = min(size.height,CGFloat(pad.h)*0.52)
        let shape = StudioShape(kind:pad.kind)
        let glyphs = [0:"↑",1:"⚔",2:"◇",3:"↓",4:"⇧",5:"▣",6:"T",11:"Esc",13:"⌨",14:"↖",19:"☰"]
        let symbol = pad.caption ?? glyphs[pad.key] ?? pad.name(labels)
        return Text(symbol).font(.system(size:symbol.count == 1 ? 14 : 9,weight:.bold)).minimumScaleFactor(0.45).padding(2)
            .frame(width:width,height:height)
            .background(p.rail.opacity(pad.alpha),in:shape)
            .overlay(shape.stroke(p.accent,lineWidth:1))
            .rotationEffect(.degrees(pad.degrees))
            .position(x:width/2+CGFloat(pad.x)*(size.width-width),y:height/2+CGFloat(pad.y)*(size.height-height))
    }
    func saveOpacity() {
        var new = pads
        for i in new.indices where new[i].alpha > 0 { new[i].alpha = alpha/100 }
        if let data = try? JSONEncoder().encode(new), model.send("save",["pads":data,"name":model.selectedID]) { pads = new }
    }
    func load() {
        screenshot = hidden ? nil : model.call("preview",[:])["image"] as? UIImage
        let info = model.call("layout",["reset":false])
        labels = info["labels"] as? [String] ?? []
        pads = (try? StudioPad.decode(info["pads"] as? Data ?? Data(),count:labels.count)) ?? []
        hardware = pads.first(where: \.isMenu)?.hardware ?? [:]
        alpha = max(15,(pads.first?.alpha ?? 0.78)*100)
        let options = model.call("touch",[:])
        speed = max(10,min(200,options["speed"] as? Double ?? 100))
        vibration = options["haptic"] as? Bool ?? true
        hide = options["hide"] as? Bool ?? false
    }
}

struct HardwareMap: View {
    @Binding var bindings:[String:Int]
    let gamepad:Bool
    private var keys:[Int] { Array(65...90) + Array(48...57) + [32,256,257,258,340,341,342] + Array(262...265) + Array(290...301) }
    private func keyName(_ key:Int) -> String {
        if (48...90).contains(key), let scalar = UnicodeScalar(key) { return String(scalar) }
        if (290...301).contains(key) { return "F" + String(key-289) }
        return [32:oxText("Space"),256:"Esc",257:oxText("Enter"),258:"Tab",340:"Shift",341:"Ctrl",342:"Alt",262:"→",263:"←",264:"↓",265:"↑"][key] ?? "—"
    }
    private var sources:[(String,String)] {
        if gamepad {
            let names = ["A","B","X","Y","LB","RB",oxText("Back"),oxText("Start"),oxText("Guide"),"L3","R3","↑","→","↓","←"]
            return names.indices.map { ("g\($0)",names[$0]) } + [("g349","LT"),("g350","RT")]
        }
        return (0..<8).map { ("m\($0)",oxText("Mouse %@", String($0+1))) } + keys.map { ("k\($0)",keyName($0)) }
    }
    private func value(_ key:String) -> Binding<Int> {
        Binding(get:{bindings[key] ?? 0},set:{bindings[key] = $0 == 0 ? nil : $0})
    }
    var body:some View {
        ScrollView {
            VStack {
                if gamepad {
                    Toggle(oxText("Swap sticks"),isOn:Binding(get:{bindings["swap"] == 1},set:{bindings["swap"] = $0 ? 1 : 0}))
                }
                ForEach(gamepad ? ["L","R"] : ["M"],id:\.self) { axis in
                    if gamepad {
                        ShelfSlider(title:axis+oxText(" · Dead zone"),value:Binding(get:{Double(bindings[axis] ?? 0)},set:{bindings[axis] = Int($0)}),range:0...50)
                    }
                    HStack {
                        Text(axis)
                        ForEach(["X","Y"],id:\.self) { component in
                            Picker(component,selection:value(axis+component)) {
                                Text(component).tag(0)
                                ForEach([1,-1,2,-2],id:\.self) { i in
                                    Text((i<0 ? "−" : "+") + (abs(i)==1 ? "X" : "Y")).tag(i)
                                }
                            }.pickerStyle(.menu)
                        }
                    }
                }
                let options = sources
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())]) {
                    ForEach(options.indices,id:\.self) { i in
                        HStack {
                            Text(options[i].1)
                            Spacer()
                            Picker(options[i].1,selection:value(options[i].0)) {
                                Text(oxText("Default")).tag(0)
                                ForEach(keys,id:\.self) { key in Text(keyName(key)).tag(key) }
                                ForEach(1...3,id:\.self) { j in Text(oxText("Mouse %@", String(j))).tag(-j) }
                            }.labelsHidden().pickerStyle(.menu)
                        }.padding(.horizontal,8)
                    }
                }
            }.padding(10)
        }
    }
}

enum LayoutBinding {
    static func valid(_ name:String) -> Bool {
        name.count == 44 && name.hasPrefix("OX-") && name.hasSuffix(".json") && UUID(uuidString:String(name.dropFirst(3).dropLast(5))) != nil
    }
    static func verify(_ url:URL) throws {
        guard valid(url.lastPathComponent),
              let obj = try JSONSerialization.jsonObject(with:InstanceFiles.contents(url)) as? [String:Any],
              let pads = obj["oxPads"] as? [[String:Any]],let buttons = obj["mControlDataList"] as? [Any],
              buttons.count == pads.count else { throw StorageFailure.invalid }
        _ = try StudioPad.decode(JSONSerialization.data(withJSONObject:pads),count:20)
    }
}
struct LayoutPicker:View {
    @ObservedObject var model:LauncherModel
    let instance:String
    var changed:()->Void = {}
    @State private var files = [URL]()
    @State private var current = ""
    var body:some View {
        Menu(oxText("Link layout")) {
            if files.isEmpty { Text(oxText("Save a layout first")) }
            ForEach(files,id:\.self) { url in
                Button {
                    do {
                        try LayoutBinding.verify(url)
                        guard model.selectedID == instance || model.send("select",["name":instance]) else { return }
                        if model.send("save",["binding":url.lastPathComponent,"name":instance]) {
                            current = url.lastPathComponent;changed()
                        }
                    } catch { model.error = error.localizedDescription }
                } label: {
                    Label(String(url.lastPathComponent.prefix(12)),systemImage:instance == model.selectedID && current == url.lastPathComponent ? "checkmark" : "gamecontroller")
                }
            }
        }.task(id:model.selectedID) {
            let info = model.call("layout",["choices":true])
            guard let path = info["path"] as? String,let dir = try? InstanceFiles.checked(URL(fileURLWithPath:path)) else { return }
            current = info["active"] as? String ?? ""
            files = ((try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)) ?? []).filter { LayoutBinding.valid($0.lastPathComponent) }.sorted { $0.path < $1.path }
        }
    }
}
