import SwiftUI
import SceneKit
import UniformTypeIdentifiers
import ImageIO

struct SkinStudioView:View {
    let root:URL
    @Environment(\.dismiss) private var dismiss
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
    private var image:UIImage? { editingCape ? cape : skin }
    private var library:URL { FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("OXSkinLibrary") }
    private var local:URL { root.appendingPathComponent("ObsidianX-Skin") }
    private func decode(_ file:URL,cape:Bool) throws -> UIImage {
        let data = try InstanceFiles.contents(file)
        guard data.starts(with:[137,80,78,71,13,10,26,10]),let src = CGImageSourceCreateWithData(data as CFData,nil),
              let info = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              info[kCGImagePropertyPixelWidth] as? Int == 64,info[kCGImagePropertyPixelHeight] as? Int == (cape ? 32 : 64),
              let cg = CGImageSourceCreateImageAtIndex(src,0,nil) else { throw PackError("Use a 64×64 skin or 64×32 cape PNG") }
        return UIImage(cgImage:cg)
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
            for (key,picture) in [("skin",skin),("cape",cape)] {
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
    var body:some View {
        HStack {
            VStack {
                HStack { Button(oxText("Back")) { dismiss() };Text(oxText("Skin studio")).bold() }
                SceneView(scene:scene,pointOfView:scene.rootNode.childNode(withName:"camera",recursively:false),options:[.allowsCameraControl],preferredFramesPerSecond:30)
                Picker("",selection:$slim) { Text("Steve").tag(false);Text("Alex").tag(true) }.pickerStyle(.segmented)
            }
            ScrollView {
                VStack(spacing:10) {
                    Picker("",selection:$editingCape) { Text(oxText("Skin")).tag(false);Text(oxText("Cape")).tag(true) }.pickerStyle(.segmented)
                    HStack {
                        Button(oxText("Import")) { picking = true }
                        Menu(oxText("Library")) {
                            ForEach(files.filter{$0.lastPathComponent.hasPrefix(editingCape ? "cape-" : "skin-")},id:\.self) { url in
                                Button(url.lastPathComponent) {
                                    do { assign(try decode(url,cape:editingCape)) } catch { issue = error.localizedDescription }
                                }
                            }
                        }
                        Button(oxText("Link to instance")) { bind() }.disabled(skin == nil && cape == nil)
                    }.buttonStyle(.bordered)
                    Text(issue.isEmpty ? oxText("Local preview only · no account upload") : issue).font(.caption)
                    if let image {
                        HStack {
                            ColorPicker(oxText("Paint"),selection:$paint)
                            Toggle(oxText("Eraser"),isOn:$erase)
                            if editingCape { Button(oxText("Remove cape")) { cape = nil;rebuild() } }
                        }
                        GeometryReader { geo in
                            Image(uiImage:image).interpolation(.none).resizable().background(Color.secondary.opacity(0.15))
                                .gesture(DragGesture(minimumDistance:0).onEnded { pixel($0.location,geo.size,image) })
                        }.aspectRatio(image.size.width/image.size.height,contentMode:.fit)
                    }
                }
            }.frame(maxWidth:370)
        }.padding().onAppear {
            skin = try? decode(local.appendingPathComponent("skin.png"),cape:false)
            cape = try? decode(local.appendingPathComponent("cape.png"),cape:true)
            slim = (try? InstanceFiles.contents(local.appendingPathComponent("model.txt"))) == Data("Alex".utf8)
            refresh();rebuild()
        }.onChange(of:slim) { _ in rebuild() }
        .fileImporter(isPresented:$picking,allowedContentTypes:[.png]) { result in
            guard case .success(let url) = result else { return }
            let scope = url.startAccessingSecurityScopedResource()
            defer { if scope { url.stopAccessingSecurityScopedResource() } }
            do { assign(try decode(url,cape:editingCape));issue = "" } catch { issue = error.localizedDescription }
        }
    }
    private func rebuild() {
        let world = SCNScene()
        world.background.contents = UIColor(red:0.08,green:0.06,blue:0.13,alpha:1)
        let camera = SCNNode()
        camera.name = "camera";camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 20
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
        scene = world
    }
}
