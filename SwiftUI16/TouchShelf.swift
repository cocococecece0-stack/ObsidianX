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
                Text(automatic ? "Game default" : String(Int(value.rounded()))+suffix).monospacedDigit().font(.caption2)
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
            ShelfHeader(.controls) { CurrentMenu(model:model,p:p) }
            ShelfTabs(labels:["Onscreen Touch","Gamepad","Keyboard & Mouse"],index:$tab,p:p)
            GeometryReader { area in
                ZStack {
                    Group {
                        if let screenshot, !hidden { Image(uiImage:screenshot).resizable() }
                        else { model.artwork("OXUIWorld").resizable() }
                    }.scaledToFill().frame(width:area.size.width,height:area.size.height).clipped()
                    if tab == 0 {
                        ForEach(pads) { pad in padView(pad,area.size) }
                    } else {
                        VStack(spacing:10) {
                            Image(systemName:tab == 1 ? "gamecontroller.fill" : "keyboard").font(.largeTitle)
                            if tab == 1 {
                                Text(GCController.controllers().first?.vendorName ?? "No controller connected")
                            } else {
                                Text(GCKeyboard.coalesced == nil ? "No keyboard" : "Keyboard connected")
                                Text(GCMouse.current == nil ? "No mouse" : "Mouse connected")
                            }
                        }.padding(14).background(p.ink.opacity(0.82),in:RoundedRectangle(cornerRadius:14))
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius:13))
            VStack(spacing:9) {
                HStack(spacing:24) {
                    if tab == 0 {
                        ShelfSlider(title:"Button Opacity",value:$alpha,range:15...100,finish:saveOpacity).disabled(pads.isEmpty)
                    } else {
                        Toggle("Hide with controller",isOn:$hide).onChange(of:hide) { value in model.send("touch",["hide":value]) }
                    }
                    ShelfSlider(title:"Touch Sensitivity",value:$speed,range:10...200) { model.send("touch",["speed":speed]) }
                }
                HStack {
                    Toggle("Haptic Feedback",isOn:$vibration).frame(width:160)
                        .onChange(of:vibration) { value in model.send("touch",["haptic":value]) }
                    Spacer()
                    ShelfButton(name:"Input settings",icon:"slider.horizontal.3",p:p) { model.send("inputSettings") }.disabled(hidden)
                    ShelfButton(name:"Edit Layout",icon:"pencil",p:p,primary:true) { model.detail = .editor }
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
        alpha = max(15,(pads.first?.alpha ?? 0.78)*100)
        let options = model.call("touch",[:])
        speed = max(10,min(200,options["speed"] as? Double ?? 100))
        vibration = options["haptic"] as? Bool ?? true
        hide = options["hide"] as? Bool ?? false
    }
}
