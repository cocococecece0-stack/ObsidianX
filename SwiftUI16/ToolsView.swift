import SwiftUI
import Network
import CoreImage.CIFilterBuiltins

struct ToolsView: View {
    @ObservedObject var model: LauncherModel
    @Environment(\.dismiss) var dismiss
    @AppStorage("ox.streamer") var streamer = false
    @AppStorage("ox.sendCommand") var sending = false
    @AppStorage("ox.monitor") var monitor = false
    @AppStorage("ox.command") var command = "/help"
    @AppStorage("ox.note") var note = ""
    @AppStorage("ox.floating") var floating = false
    @AppStorage("ox.splash") var splash = true
    @AppStorage("ox.live") var live = true
    @AppStorage("ox.recent") var recent = ""
    @StateObject private var probe = ServerProbe()
    @State private var host = ""
    @State private var port = "25565"
    @State private var qr: UIImage?

    var body: some View {
        VStack {
            HStack {
                Text(oxText("Tools")).font(.headline)
                Spacer()
                Button(oxText("Done")) { dismiss() }
            }
            HStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(oxText("Launch splash"), isOn: $splash)
                        if #available(iOS 16.2, *) { Toggle(oxText("Live Activity"), isOn: $live) }
                        if !streamer {
                            Text(oxText("Recent session") + " · " + (recent.isEmpty ? "—" : recent))
                            Toggle(oxText("In-game window"), isOn: $floating)
                            TextField(oxText("Manual XYZ label"), text: $note)
                            TextField(oxText("Quick command"), text: $command)
                            Button(oxText("Copy command")) { UIPasteboard.general.string = command }
                            let valid = command.range(of: "^/(spawn|home|help|tp [A-Za-z0-9_]{1,16})$", options: .regularExpression) != nil
                            Toggle(oxText("Send when tapping label"), isOn: $sending).disabled(!valid && !sending)
                            Text(oxText("F3+C updates XYZ and direction. Tap to copy when sending is off. Sending requires T for chat and supports /spawn, /home, /help and /tp Name.")).font(.caption)
                            Toggle(oxText("Refresh server status every 30s"), isOn: $monitor)
                        }
                    }.padding(10)
                }.frame(maxWidth: .infinity)
                ScrollView {
                    if streamer { Text(oxText("Addresses hidden in streamer mode")) }
                    else {
                        VStack(spacing: 10) {
                            TextField(oxText("Server · DNS or IPv4"), text: $host).textInputAutocapitalization(.never).autocorrectionDisabled()
                            TextField(oxText("Port"), text: $port).keyboardType(.numberPad)
                            Button(oxText("Check server and show QR")) {
                                guard let number = UInt16(port), number > 0 else { return }
                                probe.test(host, port: number,game:model.current.release)
                                let filter = CIFilter.qrCodeGenerator()
                                filter.message = Data((host + ":" + port).utf8)
                                if let output = filter.outputImage, let cg = CIContext().createCGImage(output, from: output.extent) {
                                    qr = UIImage(cgImage: cg)
                                }
                            }.disabled((UInt16(port) ?? 0) == 0 || host.isEmpty || host.count > 253 ||
                                host.range(of: "^[a-zA-Z0-9.-]+$", options: .regularExpression) == nil)
                            ServerSummary(probe:probe,game:model.current.release)
                            if let qr { Image(uiImage: qr).interpolation(.none).resizable().frame(width: 125,height: 125).padding(12).background(Color.white) }
                        }.padding(10)
                    }
                }.frame(maxWidth: .infinity)
            }
        }.padding().textFieldStyle(.roundedBorder)
            .onChange(of: command) { _ in sending = false }
            .onDisappear { probe.stop() }
            .onChange(of: host + ":" + port) { _ in probe.stop(); probe.status = ""; qr = nil }
    }
}
