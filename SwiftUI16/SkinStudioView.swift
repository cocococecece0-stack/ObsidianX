import SwiftUI
import SceneKit
import UniformTypeIdentifiers
import ImageIO

struct SkinStudioView:View {
    let root:URL
    let gameRoot:URL?
    let release:String
    var profile = ""
    @State private var fitting = false
    @State private var accessory = "None"
    @State private var defaults = [Bool:UIImage]()
    @Environment(\.dismiss) private var dismiss
    @State private var loaded = Set<Bool>()
    @State private var preview3D = false
    @State private var skin:UIImage?
    @State private var cape:UIImage?
    @State private var slim = false
    @State private var editingCape = false
    @State private var picking = false
    @State private var paint = Color.purple
    @State private var erase = false
    @State private var issue = ""
    @State private var files = [URL]()
    @State private var scene = SCNScene()
    private var activeSkin:UIImage? { skin ?? defaults[slim] }
    private var image:UIImage? { editingCape ? cape : activeSkin }
    private var library:URL { FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("OXSkinLibrary") }
    private var local:URL { root.appendingPathComponent("ObsidianX-Skin") }
    private func decode(_ file:URL,cape:Bool) throws -> UIImage {
        return try Self.texture(InstanceFiles.contents(file),cape:cape)
    }
    private static func texture(_ data:Data,cape:Bool) throws -> UIImage {
        guard data.starts(with:[137,80,78,71,13,10,26,10]),let src = CGImageSourceCreateWithData(data as CFData,nil),
              let info = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              info[kCGImagePropertyPixelWidth] as? Int == 64,info[kCGImagePropertyPixelHeight] as? Int == (cape ? 32 : 64),
              let cg = CGImageSourceCreateImageAtIndex(src,0,nil) else { throw PackError("Use a 64×64 skin or 64×32 cape PNG") }
        return UIImage(cgImage:cg)
    }
    // Read the player's local client JAR. Never bundle or upload its textures.
    private static func clientSkins(_ game:URL,_ version:String) -> [Bool:Data] {
        guard !version.isEmpty,!version.contains("/"),version != "..",version != "." else { return [:] }
        let path = game.appendingPathComponent("versions/\(version)/\(version).jar")
        let base = "assets/minecraft/textures/entity/"
        let selected = Set(["player/wide/steve.png","player/slim/alex.png","steve.png","alex.png"].map { base+$0 })
        guard let file = try? InstanceFiles.checked(path),let jar = try? PackArchive(file,onlyTextures:selected) else { return [:] }
        var result = [Bool:Data]()
        for (slim,name) in [(false,"steve"),(true,"alex")] {
            let shape = slim ? "slim" : "wide"
            for suffix in ["player/\(shape)/\(name).png",name+".png"] {
                if let data = try? jar.small(base+suffix) { result[slim] = data;break }
            }
        }
        return result
    }

    // Original editable UV starter for devices without an installed client.
    private static func starter(_ slim:Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat();format.scale = 1
        return UIGraphicsImageRenderer(size:CGSize(width:64,height:64),format:format).image { c in
            func fill(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ rgb:Int) {
                UIColor(Color(rgb:rgb)).setFill()
                c.fill(CGRect(x:x,y:y,width:w,height:h))
            }
            let face = slim ? 0xF2BB93 : 0xB87859, hair = slim ? 0xA74F28 : 0x34232A
            let shirt = slim ? 0x508557 : 0x238B98, pants = slim ? 0x46354E : 0x383D76
            fill(0,0,32,16,hair);fill(8,10,8,6,face)
            fill(9,12,6,1,0xFFF2E7);fill(11,12,2,1,face)
            for x in [10,13] { fill(x,12,1,1,0x3C315F) }
            fill(11,14,2,1,0x864238)
            fill(16,16,24,16,shirt);fill(23,20,2,1,face)
            fill(20,25,8,1,0x9240C8);fill(23,24,2,3,0xE7A3FB)
            for (x,y) in [(40,16),(32,48)] {
                fill(x,y,16,16,face);fill(x,y,16,9,shirt)
            }
            for (x,y) in [(0,16),(16,48)] {
                fill(x,y,16,16,pants);fill(x,y+13,16,3,0x231F33)
            }
        }
    }

    private func assign(_ value:UIImage) {
        if editingCape { cape = value } else { skin = value }
        rebuild()
    }
    private func refresh() {
        files = (try? InstanceFiles.list(library.deletingLastPathComponent(),library.lastPathComponent,extensions:["png"])) ?? []
    }
    private func bind() {
        do {
            let fm = FileManager.default
            let folder = try InstanceFiles.checked(local)
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            for (key,picture) in [("skin",activeSkin),("cape",cape)] {
                let file = try ShelfStorage.child(folder,key+".png")
                if let data = picture?.pngData() {
                    try data.write(to:file,options:.atomic)
                    let name = key+"-"+String(PackHTTP.hash(data).prefix(12))+".png"
                    let target = try ShelfStorage.child(library,String(name))
                    if !fm.fileExists(atPath:target.path) { try PackHTTP.save(data,target) }
                } else if fm.fileExists(atPath:file.path) { try fm.removeItem(at:file) }
            }
            try Data((slim ? "Alex" : "Steve").utf8).write(to:ShelfStorage.child(folder,"model.txt"),options:.atomic)
            refresh();issue = oxText("Saved locally")
        } catch { issue = error.localizedDescription }
    }
    private func pixel(_ point:CGPoint,_ size:CGSize,_ original:UIImage) {
        let fmt = UIGraphicsImageRendererFormat();fmt.scale = 1
        let x = floor(point.x*original.size.width/size.width),y = floor(point.y*original.size.height/size.height)
        let rendered = UIGraphicsImageRenderer(size:original.size,format:fmt).image { ctx in
            original.draw(at:.zero)
            let rect = CGRect(x:x,y:y,width:1,height:1)
            if erase { ctx.cgContext.clear(rect) } else { UIColor(paint).setFill();ctx.fill(rect) }
        }
        assign(rendered)
    }
    private func pill(_ title:String,_ icon:String) -> some View {
        HStack(spacing:4) { Image(systemName:icon); Text(oxText(title)) }
            .font(.system(size:12,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.72)
            .padding(.horizontal,8).frame(minHeight:34).background(Color.primary.opacity(0.1),in:Capsule())
    }
    private func flat(_ image:UIImage,back:Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size:CGSize(width:16,height:32),format:format).image { c in
            c.cgContext.interpolationQuality = .none
            func draw(_ u:Int,_ v:Int,_ w:Int,_ h:Int,_ x:Int,_ y:Int) {
                guard let crop = image.cgImage?.cropping(to:CGRect(x:u,y:v,width:w,height:h)) else { return }
                UIImage(cgImage:crop).draw(at:CGPoint(x:x,y:y))
            }
            draw(back ? 24 : 8,8,8,8,4,0)
            draw(back ? 32 : 20,20,8,12,4,8)
            let w = slim ? 3 : 4, shift = back ? w+4 : 0
            draw(44+shift,20,w,12,back ? 12 : 4-w,8)
            draw(36+shift,52,w,12,back ? 4-w : 12,8)
            draw(back ? 12 : 4,20,4,12,back ? 8 : 4,20)
            draw(back ? 28 : 20,52,4,12,back ? 4 : 8,20)
        }
    }
    var body:some View {
        HStack {
            VStack {
                HStack { Button(oxText("Back")) { dismiss() };Text(oxText("Skin studio")).bold() }
                if let activeSkin, skin == nil && !loaded.contains(slim) && !preview3D {
                    HStack {
                        ForEach([false,true],id:\.self) { back in
                            Image(uiImage:flat(activeSkin,back:back)).interpolation(.none).resizable().scaledToFit()
                        }
                    }.frame(maxHeight:.infinity)
                    Button("3D") { preview3D = true }
                } else {
                    SceneView(scene:scene,pointOfView:scene.rootNode.childNode(withName:"camera",recursively:false),options:[.allowsCameraControl],preferredFramesPerSecond:30)
                }
                Picker("",selection:$slim) { Text("Steve").tag(false);Text("Alex").tag(true) }.pickerStyle(.segmented)
            }
            ScrollView {
                VStack(spacing:10) {
                    Picker("",selection:Binding(get:{ fitting ? 2 : (editingCape ? 1 : 0) },set:{ index in
                        fitting = index == 2;editingCape = index == 1
                        if fitting { preview3D = true;rebuild() }
                    })) {
                        Text(oxText("Skin")).tag(0);Text(oxText("Cape")).tag(1);Text(oxText("Cosmetics")).tag(2)
                    }.pickerStyle(.segmented)
                    if fitting {
                        ForEach(["None","Cap","Crown","Wings","Crystal"],id:\.self) { item in
                            Button {
                                accessory = item
                                UserDefaults.standard.set(item,forKey:"ox.cosmetic."+profile)
                                preview3D = true;rebuild()
                            } label: { pill(item,accessory == item ? "checkmark.circle.fill" : "circle") }
                        }
                        Text(oxText("Local preview only · no account upload")).font(.caption)
                    } else {
                    ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:5) {
                        Button { picking = true } label: { pill("Import","square.and.arrow.down") }
                        Menu {
                            ForEach(files.filter{$0.lastPathComponent.hasPrefix(editingCape ? "cape-" : "skin-")},id:\.self) { url in
                                Button(url.lastPathComponent) {
                                    do { assign(try decode(url,cape:editingCape)) } catch { issue = error.localizedDescription }
                                }
                            }
                        } label: { pill("Library","books.vertical") }
                        Button { bind() } label: { pill("Link to instance","link") }.disabled(activeSkin == nil)
                    }.buttonStyle(.plain).menuIndicator(.hidden).fixedSize(horizontal:true,vertical:false)
                    }
                    Text(issue.isEmpty ? oxText("Local preview only · no account upload") : issue).font(.caption)
                    if let image {
                        HStack(spacing:12) {
                            ColorPicker(oxText("Paint"),selection:$paint).fixedSize()
                            Toggle(oxText("Eraser"),isOn:$erase).fixedSize()
                        }.lineLimit(1).font(.subheadline)
                        if editingCape { Button(oxText("Remove cape")) { cape = nil;rebuild() } }
                        GeometryReader { geo in
                            Image(uiImage:image).interpolation(.none).resizable().background(Color.secondary.opacity(0.15))
                                .gesture(DragGesture(minimumDistance:0).onEnded { pixel($0.location,geo.size,image) })
                        }.aspectRatio(image.size.width/image.size.height,contentMode:.fit)
                    }
                    }
                }
            }.frame(maxWidth:400)
        }.padding().onAppear {
            defaults = [false:Self.starter(false),true:Self.starter(true)]
            skin = try? decode(local.appendingPathComponent("skin.png"),cape:false)
            cape = try? decode(local.appendingPathComponent("cape.png"),cape:true)
            slim = (try? InstanceFiles.contents(local.appendingPathComponent("model.txt"))) == Data("Alex".utf8)
            accessory = UserDefaults.standard.string(forKey:"ox.cosmetic."+profile) ?? "None"
            refresh();rebuild()
        }.task(id:release) {
            guard let gameRoot else { return }
            let version = release
            let textures = await Task.detached(priority:.utility) { Self.clientSkins(gameRoot,version) }.value
            guard !Task.isCancelled else { return }
            for (key,data) in textures {
                if let texture = try? Self.texture(data,cape:false) { defaults[key] = texture; loaded.insert(key) }
            }
            if skin == nil { rebuild() }
        }.onChange(of:slim) { _ in rebuild() }
        .fileImporter(isPresented:$picking,allowedContentTypes:[.png]) { result in
            guard case .success(let url) = result else { return }
            guard url.pathExtension.lowercased() == "png" else { issue = oxText("Use a 64×64 skin or 64×32 cape PNG");return }
            let scope = url.startAccessingSecurityScopedResource()
            defer { if scope { url.stopAccessingSecurityScopedResource() } }
            do { assign(try decode(url,cape:editingCape));issue = "" } catch { issue = error.localizedDescription }
        }
    }
    private func rebuild() {
        let skin = activeSkin
        let world = SCNScene()
        world.background.contents = UIColor(red:0.08,green:0.06,blue:0.13,alpha:1)
        let camera = SCNNode()
        camera.name = "camera";camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 21
        camera.position = SCNVector3(0,0,60)
        world.rootNode.addChildNode(camera)
        let body = SCNNode();body.eulerAngles.y = -0.35
        world.rootNode.addChildNode(body)
        func box(_ x:Float,_ y:Float,_ z:Float,_ w:Int,_ h:Int,_ d:Int,_ u:Int,_ v:Int,_ atlas:UIImage?,_ expand:CGFloat = 0) {
            let geometry = SCNBox(width:CGFloat(w)+expand,height:CGFloat(h)+expand,length:CGFloat(d)+expand,chamferRadius:0)
            let tiles = [(u+d,v+d,w,h),(u+d+w,v+d,d,h),(u+2*d+w,v+d,w,h),(u,v+d,d,h),(u+d,v,w,d),(u+d+w,v,w,d)]
            geometry.materials = tiles.map { tile in
                let mat = SCNMaterial()
                let rect = CGRect(x:tile.0,y:tile.1,width:tile.2,height:tile.3)
                if let cut = atlas?.cgImage?.cropping(to:rect) { mat.diffuse.contents = UIImage(cgImage:cut) }
                else { mat.diffuse.contents = UIColor.systemIndigo }
                mat.diffuse.magnificationFilter = .nearest;mat.diffuse.minificationFilter = .nearest
                mat.lightingModel = .constant
                return mat
            }
            let part = SCNNode(geometry:geometry);part.position = SCNVector3(x,y,z);body.addChildNode(part)
        }
        let arm = slim ? 3 : 4, offset = Float(4)+Float(arm)/2
        box(0,12,0,8,8,8,0,0,skin);box(0,2,0,8,12,4,16,16,skin)
        box(-offset,2,0,arm,12,4,40,16,skin);box(offset,2,0,arm,12,4,32,48,skin)
        box(-2,-10,0,4,12,4,0,16,skin);box(2,-10,0,4,12,4,16,48,skin)
        if let skin {
            box(0,12,0,8,8,8,32,0,skin,0.8);box(0,2,0,8,12,4,16,32,skin,0.4)
            box(-offset,2,0,arm,12,4,40,32,skin,0.4);box(offset,2,0,arm,12,4,48,48,skin,0.4)
            box(-2,-10,0,4,12,4,0,32,skin,0.4);box(2,-10,0,4,12,4,0,48,skin,0.4)
        }
        if let cape { box(0,0,-3,10,16,1,0,0,cape) }
        func piece(_ x:Float,_ y:Float,_ z:Float,_ w:CGFloat,_ h:CGFloat,_ d:CGFloat,_ color:UIColor) {
            let cube = SCNBox(width:w,height:h,length:d,chamferRadius:0.1)
            let material = SCNMaterial();material.diffuse.contents = color;material.lightingModel = .constant
            cube.materials = [material]
            let part = SCNNode(geometry:cube);part.position = SCNVector3(x,y,z);body.addChildNode(part)
        }
        switch accessory {
        case "Cap":
            piece(0,16.5,0,10,3,10,.systemPurple);piece(0,15.5,6,8,1,4,.systemPink)
        case "Crown":
            piece(0,16,0,10,2,10,.systemYellow)
            for x:Float in [-4,0,4] { piece(x,18,4,2,2,2,.systemOrange) }
        case "Wings":
            for i in 0..<4 {
                for sign:Float in [-1,1] {
                    piece(sign*Float(5+2*i),Float(2*i),-4,2,CGFloat(12-2*i),2,i%2 == 0 ? .systemPurple : .systemPink)
                }
            }
        case "Crystal":
            camera.camera?.orthographicScale = 25
            piece(0,21,0,4,3,4,.systemCyan);piece(0,19,0,2,1,2,.systemPurple)
        default: break
        }
        scene = world
    }
}
