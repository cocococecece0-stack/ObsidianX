import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var model: LauncherModel
    @State private var profiling = false
    @State private var cause = ""
    @State private var jar = ""
    @State private var result = ""
    private var diagnosis: String {
        switch cause {
        case "memory": return oxText("Java ran out of memory")
        case "java": return oxText("Incompatible Java version")
        case "dependency": return oxText("Missing dependency")
        case "mod": return oxText("Mod conflict")
        default: return oxText("Renderer error")
        }
    }
    private func apply(java:String,renderer:String) {
        if model.send("settings",["name":model.selectedID,"java":java,"renderer":renderer,"args":model.arguments]) { dismiss() }
        else { result = model.error ?? "" }
    }
    private var doctor: some View {
        HStack {
            Label(diagnosis,systemImage:"stethoscope").bold()
            Spacer()
            if cause == "memory" {
                Button(oxText("RAM Auto")) { if model.send("auto",["value":true]) { dismiss() } }
            } else if cause == "java" {
                Menu(oxText("Change Java")) {
                    ForEach(["8","17","21","25"],id:\.self) { v in
                        Button("Java " + v) { apply(java:v,renderer:model.renderer) }
                    }
                }
            } else if cause == "renderer" {
                Menu(oxText("Change renderer")) {
                    ForEach(model.renderers.keys.sorted(),id:\.self) { key in
                        Button(model.renderers[key] ?? key) { apply(java:model.java,renderer:key) }
                    }
                }
            } else if cause == "mod" && !jar.isEmpty {
                Button(oxText("Disable ") + jar) {
                    if model.send("toggle",["name":model.selectedID,"kind":"mods","file":jar,"enabled":false]) {
                        model.reloadMods()
                        dismiss()
                    } else { result = model.error ?? "" }
                }
            } else {
                Button(oxText("Mods & Packs")) { model.open(.mods); dismiss() }
            }
        }.padding(8).background(Color.secondary.opacity(0.15),in:RoundedRectangle(cornerRadius:10))
    }
    @State private var text = ""
    @State private var query = ""
    @State private var filter = 0
    @State private var trial:URL?
    @State private var rolling = false
    @State private var copied = false
    @Environment(\.dismiss) var dismiss
    var filtered: String {
        let lists = [[], ["error","exception","failed","sig","warning","incompatible"],
                     ["render","gl","metal","lwjgl","surface"], ["java","jit","heap","jli","gc","thread","class"]]
        return text.components(separatedBy: .newlines).filter { line in
            (query.isEmpty || line.localizedCaseInsensitiveContains(query)) &&
            (filter == 0 || lists[filter].contains { line.localizedCaseInsensitiveContains($0) })
        }.joined(separator: "\n")
    }
    var body: some View {
        VStack {
            HStack {
                Button(oxText("Back")) { dismiss() }
                Text(oxText("Diagnostics · filtered log")).bold()
                Spacer()
                Button(oxText("Performance history")) { profiling = true }
                Button(copied ? oxText("Copied") : oxText("Copy")) {
                    UIPasteboard.general.string = filtered
                    copied = true
                }.disabled(filtered.isEmpty)
            }
            if let trial {
                Button(oxText("Roll back recently added mods")) {
                    rolling = true
                    Task {
                        defer { rolling = false }
                        do {
                            try await Task.detached { try InstanceFiles.rollbackTrial(trial) }.value
                            model.reloadMods();self.trial = nil;dismiss()
                        } catch { result = error.localizedDescription }
                    }
                }.buttonStyle(.borderedProminent).disabled(rolling)
            }
            if !cause.isEmpty { doctor }
            if !result.isEmpty { Text(result).foregroundColor(.orange) }
            Picker(oxText("Filter"), selection: $filter) {
                ForEach([oxText("All"),oxText("Errors"),oxText("Render"),"JVM"].indices, id: \.self) { i in
                    Text([oxText("All"),oxText("Errors"),oxText("Render"),"JVM"][i]).tag(i)
                }
            }.pickerStyle(.segmented)
            TextField(oxText("Search log"), text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                Text(filtered.isEmpty || filtered == "—" ? oxText("No matches") : filtered)
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding().sheet(isPresented:$profiling) { SessionGraph(root:model.directory(model.selectedID),roots:Set(model.instances.compactMap { model.directory($0.id) })) }.onAppear {
            if let root = model.directory(model.selectedID),InstanceFiles.trialFailed(root) { trial = root }
            let reply = model.call("signals", ["name":model.selectedID])
            text = reply["text"] as? String ?? ""
            let data = reply["doctor"] as? [String:String] ?? [:]
            cause = data["cause"] ?? ""
            if let file = data["jar"] {
                model.reloadMods()
                if model.mods.contains(where: { $0.enabled && $0.filename == file }) { jar = file }
            }
        }.onChange(of: filtered) { _ in copied = false }
    }
}

struct ThemeTools: View {
    @ObservedObject var theme: ThemeManager
    @State private var sharing = false
    @State private var json = ""
    @State private var message = ""
    var body: some View {
        VStack(alignment: .leading) {
            Text("JSON · #RRGGBB").bold()
            TextEditor(text: $json).font(.system(size: 11, design: .monospaced))
                .autocorrectionDisabled().textInputAutocapitalization(.never).frame(height: 82)
            HStack {
                Button(oxText("Import")) {
                    do {
                        let data = Data(json.utf8)
                        try theme.install(data)
                        message = oxText("Theme applied")
                    } catch { message = oxText("Check four hex colors") }
                }
                Spacer()
                Button("QR") { sharing = true }
                Button(oxText("Copy")) { UIPasteboard.general.string = json; message = oxText("JSON copied") }
            }
            Text(message).font(.caption)
        }.sheet(isPresented: $sharing) {
            ExchangeView(kind: "theme", content: Data(json.utf8)) { data in
                try theme.install(data)
                json = theme.source
                message = oxText("Theme applied")
            }
        }.onAppear { json = theme.source }.onChange(of: theme.preset) { _ in json = theme.source }
    }
}

struct SessionTrace {
    struct Point { let fps,heat,stalls:Double }
    let date:Date
    let samples:[Point]
    var average:Double { samples.reduce(0){$0+$1.fps}/Double(max(1,samples.count)) }
    var peak:Double { samples.map(\.heat).max() ?? 0 }
    var stalls:Double { samples.reduce(0){$0+$1.stalls} }
    static func load() -> [SessionTrace] {
        guard let dir = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first,
              let files = try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil) else { return [] }
        var traces = [SessionTrace]()
        for url in files.sorted(by:{$0.lastPathComponent > $1.lastPathComponent}) where url.lastPathComponent.range(of:"^ObsidianX-[0-9]+\\.csv$",options:.regularExpression) != nil {
            guard let seconds = Double(url.deletingPathExtension().lastPathComponent.dropFirst(10)),
                  let size = try? InstanceFiles.checked(url).resourceValues(forKeys:[.fileSizeKey]).fileSize,size < 16<<20,
                  let data = try? String(contentsOf:url,encoding:.utf8) else { continue }
            let points:[Point] = data.split(separator:"\n").dropFirst().compactMap { line in
                let c = line.split(separator:",",omittingEmptySubsequences:false)
                guard c.count == 17,let fps = Double(c[1]),let heat = Double(c[3]),let stalls = Double(c[15]),
                      (0...10000).contains(fps),(0...3).contains(heat),(0...1e6).contains(stalls) else { return nil }
                return Point(fps:fps,heat:heat,stalls:stalls)
            }
            if !points.isEmpty { traces.append(.init(date:Date(timeIntervalSince1970:seconds),samples:points)) }
            if traces.count == 2 { break }
        }
        return traces
    }
}
private struct SessionGraph:View {
    let root:URL?
    let roots:Set<URL>
    @State private var crashCount:Int?
    @State private var traces = [SessionTrace]()
    @Environment(\.dismiss) var dismiss
    @AppStorage("ox.trace") var record = false
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Button(oxText("Back")) { dismiss() }
                    Spacer()
                    Text(oxText("Crashes · 7 days")+" · "+(crashCount.map { String($0) } ?? "—"))
                    Toggle("CSV",isOn:$record).fixedSize()
                }
                Text(oxText("Latest recordings · all builds")).bold()
                if traces.isEmpty { Text(oxText("No CSV recordings")) }
                ForEach(traces.indices,id:\.self) { index in
                    let trace = traces[index]
                    let points = trace.samples
                    HStack {
                        Text(trace.date.formatted(date:.numeric,time:.shortened))
                        Text(String(format:"%.1f FPS",trace.average)).foregroundColor(.purple)
                        Text(oxText("Heat")+" \(Int(trace.peak))/3").foregroundColor(.orange)
                        Text("≥100 ms × \(Int(trace.stalls))").foregroundColor(.red)
                    }.font(.caption.monospacedDigit())
                    Canvas { ctx,size in
                        let high = max(1,points.map(\.fps).max() ?? 0)
                        var fps = Path(),thermal = Path(),stutters = Path()
                        let step = max(1,points.count/400)
                        for i in stride(from:0,to:points.count,by:step) {
                            let x = CGFloat(i)/CGFloat(max(1,points.count-1))*size.width
                            let slice = points[i..<min(i+step,points.count)]
                            let a = CGPoint(x:x,y:size.height*(1-CGFloat((slice.map(\.fps).min() ?? 0)/high)))
                            let b = CGPoint(x:x,y:size.height*(1-CGFloat((slice.map(\.heat).max() ?? 0)/3)))
                            if i == 0 { fps.move(to:a);thermal.move(to:b) } else { fps.addLine(to:a);thermal.addLine(to:b) }
                            if slice.contains(where:{$0.stalls>0}) { stutters.move(to:CGPoint(x:x,y:size.height));stutters.addLine(to:CGPoint(x:x,y:size.height-10)) }
                        }
                        ctx.stroke(fps,with:.color(.purple),lineWidth:2)
                        ctx.stroke(thermal,with:.color(.orange),lineWidth:1)
                        ctx.stroke(stutters,with:.color(.red),lineWidth:2)
                    }.frame(height:62).background(Color.secondary.opacity(0.08))
                }
                if let root {
                    let rows = SessionBook.rows(root)
                    Text(oxText("Current build · first frame / sampled peak RAM")).bold()
                    ForEach(Array(rows.prefix(2).indices),id:\.self) { i in
                        let r = rows[i]
                        let mods = String(r["mods"] as? Int ?? 0)
                        let seconds = (r["first"] as? Double).map{String(format:"%.1f s",$0)} ?? "—"
                        let ram = (r["ram"] as? Double).map{String(format:"%.0f MiB",$0)} ?? "—"
                        Text(oxText("Mods")+" "+mods+" · "+seconds+" · "+ram)
                    }
                    if rows.count>1 {
                        HStack {
                            ForEach(["mods","first","ram"],id:\.self) { key in
                                if let a = rows[0][key] as? NSNumber,let b = rows[1][key] as? NSNumber {
                                    let delta = a.doubleValue-b.doubleValue
                                    Text(String(format:"%+.1f ",delta)+(key == "mods" ? oxText("Mods") : key == "first" ? "s" : "MiB"))
                                        .foregroundColor(delta > 0 ? .orange : .green)
                                }
                            }
                        }.monospacedDigit()
                    }
                }
            }.padding()
        }.task {
            let dirs = roots
            let result = await Task.detached(priority:.utility) { (SessionTrace.load(),SessionBook.crashes(dirs)) }.value
            traces = result.0;crashCount = result.1
        }
    }
}
