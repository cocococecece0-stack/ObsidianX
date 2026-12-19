import SwiftUI
import ImageIO
import UniformTypeIdentifiers

enum Wallpaper {
    static var file:URL { FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("OXWallpaper.jpg") }
    static func thumbnail(_ url:URL,width:Int) throws -> UIImage {
        let opts = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                    kCGImageSourceCreateThumbnailWithTransform:true,
                    kCGImageSourceThumbnailMaxPixelSize:width] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL,nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src,0,opts) else { throw StorageFailure.invalid }
        return UIImage(cgImage:cg)
    }
    static func install(_ url:URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let bytes = try thumbnail(url,width:1600).jpegData(compressionQuality:0.90) else { throw StorageFailure.invalid }
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try bytes.write(to:file,options:.atomic)
    }
}

struct LauncherBackdrop:View {
    let p:OXPalette
    @AppStorage("ox.wallpaper") var enabled = false
    @AppStorage("ox.artRevision") var revision = ""

    var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @AppStorage("ox.ambient") private var ambient = false
    @AppStorage("ox.power") private var power = 0
    @State private var saving = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var image:UIImage?
    var body:some View {
        GeometryReader { g in
            ZStack {
                RadialGradient(colors:[Color(rgb:0x1A102E),p.background],center:.topTrailing,startRadius:0,endRadius:g.size.width*0.67)
                if enabled,let image {
                    Image(uiImage:image).resizable().interpolation(.high).scaledToFill()
                        .frame(width:g.size.width,height:g.size.height).clipped().opacity(0.38)
                }
                if ambient && visible && phase == .active && !reduceMotion && !saving && power != 1 {
                    AmbientLight(p:p).allowsHitTesting(false)
                }
            }.clipped()
        }.onReceive(NotificationCenter.default.publisher(for:.NSProcessInfoPowerStateDidChange)) { _ in
            saving = ProcessInfo.processInfo.isLowPowerModeEnabled
        }.task(id:revision + String(enabled)) {
            guard enabled else { image = nil; return }
            try? await Task.sleep(nanoseconds:100_000_000)
            guard !Task.isCancelled else { return }
            let width = 1600
            let thumb = await Task.detached(priority:.utility) { try? Wallpaper.thumbnail(Wallpaper.file,width:width) }.value
            if !Task.isCancelled { image = thumb }
        }
    }
}

private struct AmbientLight:View {
    let p:OXPalette
    @State private var high = false
    var body:some View {
        RadialGradient(colors:[p.accent,.clear],center:.topTrailing,startRadius:0,endRadius:380)
            .opacity(high ? 0.14 : 0.04).offset(x:high ? -12 : 0)
            .onAppear { withAnimation(.easeInOut(duration:12).repeatForever(autoreverses:true)) { high = true } }
    }
}

struct StyleShelf:View {
    @AppStorage("ox.ambient") private var ambient = false
    @ObservedObject var model:LauncherModel
    @ObservedObject var theme:ThemeManager
    @AppStorage("ox.radius") var radius = 16.0
    @AppStorage("ox.glow") var glow = 60.0
    @AppStorage("ox.wallpaper") var enabled = false
    @AppStorage("ox.blur") var blur = 75.0
    @AppStorage("ox.artRevision") var revision = ""
    @State private var importing = false
    @State private var hex = ""
    @State private var editing = false
    let presets:[ThemePreset] = [.purple,.amethyst,.crimson,.space]
    let names = [oxText("Obsidian Purple"),oxText("Ender Amethyst"),oxText("Nether Crimson"),oxText("Deep Space")]
    var p:OXPalette { theme.palette }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            ShelfHeader(.theme) {
                ShelfButton(name:oxText("Icon · JSON · QR"),icon:"square.and.arrow.up",p:p) { model.detail = .preferences }
            }
            Text(oxText("Color Presets")).font(.uiText(12,bold:true))
            HStack(spacing:10) {
                ForEach(presets.indices,id:\.self) { i in
                    Button { theme.preset = presets[i] } label: {
                        let active = theme.custom == nil && theme.preset == presets[i]
                        VStack {
                            model.artwork("OXUIPreset\(i)",small:true).resizable().scaledToFill().frame(width:118,height:70)
                                .clipShape(RoundedRectangle(cornerRadius:9))
                                .overlay(alignment:.topTrailing) {
                                    if active { Image(systemName:"checkmark.circle.fill").font(.body).padding(5) }
                                }
                            Text(names[i]).font(.uiText(10))
                        }.padding(6).frame(maxWidth:.infinity).shelf(p,active)
                    }
                }
            }
            VStack(spacing:9) {
                HStack(spacing:22) {
                    HStack {
                        Text(oxText("Accent Color"))
                        Spacer()
                        Button {
                            hex = String(format:"#%06X",p.colors[3])
                            editing = true
                        } label: {
                            HStack {
                                RoundedRectangle(cornerRadius:4).fill(p.accent).frame(width:14,height:14)
                                Text(String(format:"#%06X",p.colors[3])).monospaced()
                            }.padding(6).tile(p)
                        }
                    }
                    Picker(oxText("Background Blur"),selection:$blur) {
                        Text(oxText("Off")).tag(0.0)
                        Text(oxText("Light")).tag(35.0)
                        Text(oxText("Regular")).tag(75.0)
                    }.pickerStyle(.segmented).disabled(!enabled)
                    .onAppear { blur = blur <= 0 ? 0 : blur < 55 ? 35 : 75 }
                }
                HStack(spacing:22) {
                    ShelfSlider(title:oxText("Glow Intensity"),value:$glow)
                    ShelfSlider(title:oxText("Corner Radius"),value:$radius,range:0...24,suffix:"px")
                }
            }.padding(12).shelf(p)
            HStack {
                Toggle(oxText("Custom Wallpaper"),isOn:Binding(get:{enabled},set:{ value in
                    if value && !FileManager.default.fileExists(atPath:Wallpaper.file.path) { importing = true }
                    else { enabled = value }
                })).frame(width:168)
                Toggle(oxText("Ambient"),isOn:$ambient).frame(width:122)
                Spacer()
                ShelfButton(name:oxText("Upload Wallpaper"),icon:"square.and.arrow.up",p:p,primary:true) { importing = true }
            }.padding(10).shelf(p)
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.image]) { result in
            guard case .success(let url) = result else { return }
            model.working = true
            Task { @MainActor in
                defer { model.working = false }
                do {
                    try await Task.detached { try Wallpaper.install(url) }.value
                    revision = UUID().uuidString
                    enabled = true
                } catch { model.error = error.localizedDescription }
            }
        }
        .alert(oxText("Accent Color"),isPresented:$editing) {
            TextField("#RRGGBB",text:$hex).autocorrectionDisabled()
            Button(oxText("Cancel"),role:.cancel) {}
            Button(oxText("Apply")) {
                do {
                    var json = try JSONDecoder().decode([String:String].self,from:Data(theme.source.utf8))
                    json["accent"] = hex
                    try theme.install(JSONEncoder().encode(json))
                } catch { model.error = oxText("Enter #RRGGBB") }
            }
        }
    }
}

struct WallpaperCard: ViewModifier {
    @AppStorage("ox.wallpaper") var wallpaper = false
    @AppStorage("ox.blur") var strength = 75.0
    @Environment(\.accessibilityReduceTransparency) var reduce
    let shape: RoundedRectangle
    let p: OXPalette
    func body(content: Content) -> some View {
        if wallpaper && strength > 0 && !reduce {
            content.background(p.rail.opacity(0.45),in:shape)
                .background(strength < 55 ? Material.ultraThin : Material.regular,in:shape)
        } else { content.background(p.panel,in:shape) }
    }
}
