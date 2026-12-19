import SwiftUI
import Network
import CoreImage.CIFilterBuiltins

final class ServerProbe: ObservableObject {
    @Published var status = ""
    private var active: NWConnection?
    func stop() { active?.cancel(); active = nil }
    func test(_ host: String, port: UInt16) {
        stop()
        guard let port = NWEndpoint.Port(rawValue: port) else { return }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        active = connection
        status = oxText("Checking TCP…")
        let start = Date()
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, self.active === connection else { return }
            switch state {
            case .ready: self.status = oxText("TCP · %@ ms", String(Int(Date().timeIntervalSince(start)*1000)))
            case .failed: self.status = oxText("Offline")
            default: return
            }
            self.stop()
        }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self, weak connection] in
            guard let self, let connection, self.active === connection else { return }
            self.status = oxText("Timed out")
            self.stop()
        }
    }
}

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
                            Toggle(oxText("Check TCP every 30s on Home"), isOn: $monitor)
                        }
                    }.padding(10)
                }.frame(maxWidth: .infinity)
                ScrollView {
                    if streamer { Text(oxText("Addresses hidden in streamer mode")) }
                    else {
                        VStack(spacing: 10) {
                            TextField(oxText("Server · DNS or IPv4"), text: $host).textInputAutocapitalization(.never).autocorrectionDisabled()
                            TextField(oxText("Port"), text: $port).keyboardType(.numberPad)
                            Button(oxText("Check TCP and show QR")) {
                                guard let number = UInt16(port), number > 0 else { return }
                                probe.test(host, port: number)
                                let filter = CIFilter.qrCodeGenerator()
                                filter.message = Data((host + ":" + port).utf8)
                                if let output = filter.outputImage, let cg = CIContext().createCGImage(output, from: output.extent) {
                                    qr = UIImage(cgImage: cg)
                                }
                            }.disabled((UInt16(port) ?? 0) == 0 || host.isEmpty || host.count > 253 ||
                                host.range(of: "^[a-zA-Z0-9.-]+$", options: .regularExpression) == nil)
                            Text(probe.status)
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
