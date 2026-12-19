import SwiftUI

struct ControlInspector: View {
    @ObservedObject var studio: Studio
    let p: OXPalette
    @State private var editing = false
    @State private var command = ""
    @State private var icon = ""
    @State private var cooldown = 1.0
    @State private var tint = 0
    @State private var caption = ""
    @State private var codes = ""
    @State private var sequence = false
    @FocusState private var chatFocused:Bool
    @State private var isChat = false
    private func setMode(_ chatMode:Bool) {
        isChat = chatMode
        if chatMode { codes = "";sequence = false } else { command = "" }
    }
    private var chat:String { command.trimmingCharacters(in:.whitespaces) }
    private var badChat:Bool { isChat && (chat.isEmpty || studio.current?.key == 19 || !StudioPad.validCommand(chat)) }
    private var keys:[Int]? { StudioPad.macroKeys(command:chat,codes:codes) }
    private func outline(_ failed:Bool) -> some View {
        RoundedRectangle(cornerRadius:6).stroke(failed ? p.pink : Color.clear,lineWidth:1).allowsHitTesting(false)
    }
    private func validation(_ failed:Bool,_ reason:String) -> some View {
        Group { if failed { Text(oxText(reason)).font(.caption).foregroundColor(p.pink) } }
    }

    private func tool(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).frame(maxWidth: .infinity).padding(8).tile(p)
        }
    }

    private func slider(_ name: String, _ value: Double, _ range: ClosedRange<Double>,
                        _ update: @escaping (inout StudioPad, Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(name) · \(Int(value.rounded()))").foregroundColor(p.secondary)
            Slider(value: Binding(get: { value }, set: { v in studio.change { update(&$0, v) } }),
                   in: range, step: 1, onEditingChanged: { if $0 { studio.mark() } })
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let item = studio.current {
                    Text(studio.selection.count > 1 ? oxText("Selected · %@", String(studio.selection.count)) : item.name(studio.labels)).bold()
                    Menu {
                        ForEach(PadShape.allCases, id: \.self) { shape in
                            Button(shape.title) { studio.mark(); studio.change { $0.shape = shape } }
                        }
                    } label: { Label(item.kind.title, systemImage: "square.on.circle") }
                    slider(oxText("Width, pt"), item.size, 32...240) { $0.size = $1 }
                    if item.kind == .rectangle {
                        slider(oxText("Height, pt"), item.h, 32...240) { $0.height = $1 }
                    }
                    slider(oxText("Opacity, %"), item.alpha * 100, 0...100) { $0.alpha = $1 / 100 }
                    slider(oxText("Rotation, °"), item.degrees, -180...180) { $0.angle = $1 }
                    Toggle(oxText("Haptics"), isOn: Binding(get: { item.haptic ?? true }, set: { flag in
                        studio.mark(); studio.change { $0.haptic = flag }
                    }))
                    if studio.selection.count == 1 {
                        Menu {
                            ForEach(studio.labels.indices, id: \.self) { key in
                                Button(studio.labels[key]) {
                                    studio.mark()
                                    studio.change { $0.key = key; $0.codes = nil; $0.caption = nil; $0.sequence = nil; $0.command = nil }
                                }
                            }
                        } label: {
                            Text(oxText("Assign action")).lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth:.infinity).padding(6).tile(p)
                        }
                        tool(oxText("Label and macro")) {
                            command = item.command ?? ""; icon = item.icon ?? ""; tint = item.tint ?? 0; cooldown = item.cooldown ?? 1
                            caption = item.caption ?? ""
                            codes = (item.codes ?? []).map { String($0) }.joined(separator: " ")
                            sequence = item.sequence == true
                            setMode(!command.isEmpty)
                            editing = true
                        }
                    }
                    tool(oxText("Duplicate")) { studio.duplicate() }
                        .disabled(studio.pads.count + studio.selection.count > 40)
                    if studio.selection.count > 1 {
                        tool(oxText("Create cluster")) {
                            let id = UUID()
                            studio.mark(); studio.change { $0.group = id }
                        }
                    }
                    tool(oxText("Ungroup")) { studio.mark(); studio.change { $0.group = nil } }
                    tool(oxText("Bring to front")) { studio.moveLayer(front: true) }
                    tool(oxText("Send to back")) { studio.moveLayer(front: false) }
                    tool(oxText("Delete selection")) {
                        studio.mark()
                        let ids = studio.selection
                        studio.pads.removeAll { ids.contains($0.id) }
                        studio.selection.removeAll()
                    }.disabled(!studio.pads.contains { $0.isMenu && !studio.selection.contains($0.id) })
                }
                tool(oxText("Mirror for left hand")) {
                    studio.mark()
                    studio.pads = studio.pads.map { pad in
                        var result = pad
                        result.x = 1 - pad.x
                        result.angle = -pad.degrees
                        return result
                    }
                }
                Text(oxText("Layers · %@/40", String(studio.pads.count))).bold()
                ForEach(studio.pads.reversed()) { pad in
                    Button { studio.select(pad) } label: {
                        Label(pad.name(studio.labels), systemImage: studio.selection.contains(pad.id) ? "checkmark.circle.fill" : "circle")
                            .padding(5)
                    }
                }
            }.padding(9)
        }.tile(p)
        .sheet(isPresented: $editing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(oxText("Button action")).font(.headline)
                    Picker(oxText("Mode"),selection:Binding(get:{isChat},set:setMode)) {
                        Text(oxText("Key mode")).tag(false)
                        Text(oxText("Chat command")).tag(true)
                    }.pickerStyle(.segmented)
                    if isChat {
                        TextField("/rtp · /home · /spawn · /back · /tp Steve",text:$command)
                            .focused($chatFocused)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder).overlay(outline(badChat))
                        validation(badChat,studio.current?.key == 19 ? "Menu cannot send commands" : "Use /rtp, /home, /spawn, /back, /help or /tp Name")
                        Stepper(oxText("Command cooldown")+" · "+String(format:"%.1f s",cooldown),value:$cooldown,in:0.5...60,step:0.5)
                    } else {
                        TextField(oxText("Space-separated GLFW codes"), text: $codes).textFieldStyle(.roundedBorder).overlay(outline(keys == nil))
                        if let keys, !keys.isEmpty {
                            Text(keys.map(StudioPad.keyTitle).joined(separator:sequence ? " → " : " + ")).font(.headline)
                    }
                        validation(keys == nil,"Key codes must be 32–348, up to four")
                        Text(oxText("Up to 4 keys. Use 87 32 for W and space. Leave empty to restore the primary action."))
                        Picker(oxText("Mode"), selection: $sequence) {
                            Text(oxText("Together")).tag(false)
                            Text(oxText("In sequence")).tag(true)
                        }.pickerStyle(.segmented)
                    }
                    TextField(oxText("Label"), text: $caption).textFieldStyle(.roundedBorder).overlay(outline(caption.utf16.count > 32))
                    validation(caption.utf16.count > 32,"Label exceeds 32 characters")
                    Picker(oxText("Icon"),selection:$icon) {
                        ForEach(StudioPad.icons,id:\.self) { Text($0.isEmpty ? "—" : $0) }
                    }.pickerStyle(.segmented)
                    HStack {
                        Text(oxText("Button color"))
                        ForEach(0..<4,id:\.self) { i in
                            Button { tint = i } label: { Circle().fill([p.ink,p.accent,p.pink,p.end][i]).frame(width:32,height:32).overlay { if tint == i { Image(systemName:"checkmark").foregroundColor(p.text) } } }
                        }
                    }
                }.padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge:.bottom,spacing:0) {
                HStack {
                    Button(oxText("Cancel")) { editing = false }
                    Spacer()
                    Button(oxText("Apply")) {
                        guard !badChat,caption.utf16.count <= 32,let keys else { return }
                        studio.mark()
                        studio.change {
                            $0.command = chat.isEmpty ? nil : chat; $0.icon = icon; $0.tint = tint; $0.cooldown = cooldown
                            $0.caption = caption
                            $0.codes = keys.isEmpty ? nil : keys
                            if !keys.isEmpty && $0.key == 19 { $0.key = 0 }
                            $0.sequence = keys.isEmpty ? nil : sequence
                        }
                        editing = false
                    }.buttonStyle(.borderedProminent).disabled(badChat || caption.utf16.count > 32 || keys == nil)
                }.padding(.horizontal).padding(.vertical,6).background(p.background)
            }
        }
        #if targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("OXInspect"))) { note in
            guard let mode = note.object as? String else { return }
            if mode == "focus" { chatFocused = true; return }
            if mode == "close" { editing = false; return }
            if let pad = studio.pads.first(where:{ !$0.isMenu }) { studio.select(pad) }
            setMode(mode == "chat")
            if isChat { command = "/rtp"; precondition(codes.isEmpty && !sequence) } else { codes = "87 32" }
            editing = true
        }
        #endif
    }
}
