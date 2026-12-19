// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import UniformTypeIdentifiers
import ImageIO

struct ControlsEditorView: View {
    @ObservedObject var model: LauncherModel
    let p: OXPalette
    @StateObject private var studio = Studio()
    @State private var background = 0
    @State private var image: UIImage?
    @State private var preview: UIImage?
    @State private var sharing = false
    @State private var picking = false
    @State private var exporting = false
    @State private var document: LayoutDocument?
    @State private var showPanel = true
    @State private var expanded = true
    @State private var discard = false

    var body: some View {
        VStack(spacing: 6) {
            toolbar
            HStack(spacing: 8) {
                ControlCanvas(studio: studio, p: p, background: backdrop)
                if showPanel {
                    ControlInspector(studio: studio, p: p)
                        .frame(width: min(210, UIScreen.main.bounds.width * 0.28))
                }
            }
            if expanded { tray }
        }
        .padding(.horizontal, 12).padding(.vertical, 5)
        .font(.system(size: 12, weight: .medium)).buttonStyle(.plain)
        .onAppear {
            guard studio.owner.isEmpty else { return }
            studio.owner = model.selectedID
            preview = model.call("preview", [:])["image"] as? UIImage
            let info = model.call("layout", ["reset": false])
            studio.labels = info["labels"] as? [String] ?? []
            studio.scale = max(0.5, min(2, (info["scale"] as? NSNumber)?.doubleValue ?? 1))
            if let data = info["pads"] as? Data { load(data, initial: true) }
            else { model.error = oxText("Could not read layout.") }
        }
        .sheet(isPresented: $sharing) {
            ExchangeView(kind: "layout", content: (try? LayoutDocument(studio.pads).data) ?? Data()) { bytes in
                _ = try StudioPad.decode(bytes, count: studio.labels.count)
                load(bytes, initial: false)
            }
        }
        .confirmationDialog(oxText("Discard changes?"), isPresented: $discard) {
            Button(oxText("Exit"), role: .destructive) { model.open(.controls) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .image]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if url.pathExtension.lowercased() == "json" {
                    let file = try FileHandle(forReadingFrom: url)
                    defer { try? file.close() }
                    load(try file.read(upToCount: 262145) ?? Data(), initial: false)
                } else {
                    image = try thumbnail(url)
                    background = 2
                }
            } catch { model.error = error.localizedDescription }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "ObsidianX-Layout") { result in
            if case .failure(let error) = result { model.error = error.localizedDescription }
        }
    }

    private func thumbnail(_ url: URL) throws -> UIImage {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 1280]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return UIImage(cgImage: cg)
    }

    private var backdrop: Image? {
        if background == 1 { return nil }
        if background == 2, let image { return Image(uiImage: image) }
        if let image = preview { return Image(uiImage: image) }
        return model.artwork(model.cover)
    }

    private func load(_ data: Data, initial: Bool) {
        do {
            let pads = try StudioPad.decode(data, count: studio.labels.count)
            if !initial { studio.mark() }
            studio.pads = pads
            studio.selection = [pads[min(6, pads.count - 1)].id]
        } catch { model.error = oxText("Check the layout JSON, element count and Menu button.") }
    }

    private func save(export: Bool) {
        do {
            var pads = studio.pads
            // Keep one authoritative binding map when duplicating or reordering menu controls.
            let map = pads.compactMap(\.hardware).first
            for i in pads.indices { pads[i].hardware = nil }
            if let index = pads.firstIndex(where: \.isMenu) { pads[index].hardware = map }
            let doc = try LayoutDocument(pads)
            _ = try StudioPad.decode(doc.data, count: studio.labels.count)
            if export { document = doc; exporting = true; return }
            if model.send("save", ["pads": doc.data, "name": studio.owner]) { model.open(.controls) }
        } catch { model.error = oxText("Keep a Menu button and check layout values.") }
    }

    private var toolbar: some View {
        HStack(spacing: 9) {
            Button {
                if studio.history.isEmpty { model.open(.controls) } else { discard = true }
            } label: { Image(systemName: "chevron.left").padding(8) }
            Text(oxText("Control Studio")).font(.uiText(12,bold:true)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Button { studio.restore(false) } label: { Image(systemName: "arrow.uturn.backward") }.disabled(studio.history.isEmpty)
            Button { studio.restore(true) } label: { Image(systemName: "arrow.uturn.forward") }.disabled(studio.future.isEmpty)
            Button(studio.snap ? oxText("12 pt grid") : oxText("Free")) { studio.snap.toggle() }.padding(7).tile(p, selected: studio.snap)
            Button { studio.multi.toggle() } label: {
                Image(systemName: "square.on.square").padding(7).tile(p, selected: studio.multi)
            }.accessibilityLabel(oxText("Multi-select"))
            Menu {
                Toggle(oxText("Send chat commands"),isOn:$allowCommands)
                if let index = studio.pads.firstIndex(where:{$0.isMenu}) {
                    Toggle(oxText("Quick command bar"),isOn:Binding(get:{ studio.pads.first(where:{$0.isMenu})?.panel == true },set:{ flag in
                        guard studio.pads.indices.contains(index) else { return }
                        studio.mark(); studio.pads[index].panel = flag
                    }))
                }
                Button(preview == nil ? oxText("Cover · no screenshots") : oxText("Screenshot preview")) { background = 0 }
                Button(oxText("Grid only")) { background = 1 }
                Button(oxText("Wallpaper or JSON import")) { picking = true }
                Button(oxText("Layout QR")) { sharing = true }
                Button(oxText("Export JSON")) { save(export: true) }
                Button(oxText("Clear canvas"), role: .destructive) {
                    studio.mark()
                    var menu = StudioPad(key: 19)
                    menu.x = 0.02; menu.y = 0.02; menu.size = 44
                    studio.pads = [menu]; studio.selection = [menu.id]
                }
            } label: { Label("JSON", systemImage: "square.and.arrow.up") }
            Button { showPanel.toggle() } label: { Image(systemName: "sidebar.right") }
            Button { expanded.toggle() } label: { Image(systemName: "plus.circle") }
            Button { save(export: false) } label: { Text(oxText("Save")).bold().padding(9).background(p.action).cornerRadius(7) }
        }.padding(5).tile(p)
    }

    @AppStorage("ox.sendCommand") private var allowCommands = false
    private var tray: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach([0,1,2,3,4,6,10,11,19], id: \.self) { key in
                    if studio.labels.indices.contains(key) {
                        Button("+ " + studio.labels[key]) { studio.add([StudioPad(key: key)]) }.padding(8).tile(p).disabled(studio.pads.count >= 40)
                    }
                }
                Button("+ XYZ") {
                    var pad = StudioPad(key: 10)
                    pad.codes = [292,67]; pad.caption = "F3+C"
                    studio.add([pad])
                }.padding(8).tile(p).disabled(studio.pads.count >= 40)
                Button(oxText("+ Macro")) {
                    var pad = StudioPad(key: 0)
                    pad.codes = [87,32]; pad.sequence = true
                    studio.add([pad])
                }.padding(8).tile(p).disabled(studio.pads.count >= 40)
                Button(oxText("+ Hotbar")) { studio.hotbar() }.padding(8).tile(p).disabled(studio.pads.count > 31)
                Button(oxText("Collapse")) { expanded = false }.padding(8)
            }
        }.frame(height: 36)
    }
}
