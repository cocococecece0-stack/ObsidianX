import SwiftUI
import GameController
import QuartzCore
import UIKit

@MainActor
final class GameInput: ObservableObject {
    @Published var touch: Set<GameAction> = []
    @Published private(set) var pad: Set<GameAction> = []
    @Published private(set) var controller = ""
    @Published var fps = 0
    @Published var used = 0
    @Published var budget = 0
    @Published var failure: String?
    var point = CGPoint(x: 0.5, y: 0.5)

    var active: Set<GameAction> { touch.union(pad) }

    private var sent = Set<GameAction>()
    func syncKeys() {
        let codes: [GameAction: Int32] = [.forward:87,.back:83,.left:65,.right:68,.jump:32,
                                        .sneak:340,.inventory:69,.pause:256,.attack:0,.use:1]
        for action in sent.symmetricDifference(active) {
            guard let code = codes[action] else { continue }
            OXEvent(code < 2 ? 2 : 1, code, active.contains(action) ? 1 : 0, 0)
        }
        sent = active
    }
    func step(_ dt: Double, playing: Bool) {
        var keys = Set<GameAction>()
        var dx = 0.0, dy = 0.0
        let devices = GCController.controllers()
        let name = devices.compactMap(\.vendorName).first ?? ""
        if controller != name { controller = name }
        for device in devices {
            guard let g = device.extendedGamepad else { continue }
            if g.buttonA.isPressed { keys.insert(.jump) }
            if g.buttonB.isPressed { keys.insert(.sneak) }
            if g.buttonX.isPressed || g.rightTrigger.isPressed { keys.insert(.attack) }
            if g.buttonY.isPressed { keys.insert(.inventory) }
            if g.leftTrigger.isPressed { keys.insert(.use) }
            if g.buttonMenu.isPressed { keys.insert(.pause) }
            if g.dpad.up.isPressed || g.leftThumbstick.up.value > 0.25 { keys.insert(.forward) }
            if g.dpad.down.isPressed || g.leftThumbstick.down.value > 0.25 { keys.insert(.back) }
            if g.dpad.left.isPressed || g.leftThumbstick.left.value > 0.25 { keys.insert(.left) }
            if g.dpad.right.isPressed || g.leftThumbstick.right.value > 0.25 { keys.insert(.right) }
            let x = Double(g.rightThumbstick.xAxis.value), y = Double(g.rightThumbstick.yAxis.value)
            if abs(x) > 0.15 { dx += x }
            if abs(y) > 0.15 { dy -= y }
        }
        if keys != pad { pad = keys }
        if playing {
            syncKeys()
            if dx != 0 || dy != 0 { OXEvent(3, 0, dx * 550 * dt, dy * 550 * dt) }
            return
        }
        if active.contains(.forward) { dy -= 1 }
        if active.contains(.back) { dy += 1 }
        if active.contains(.left) { dx -= 1 }
        if active.contains(.right) { dx += 1 }
        let speed = active.contains(.sneak) ? 0.18 : 0.55
        point.x = min(0.98, max(0.02, point.x + dx * speed * dt))
        point.y = min(0.98, max(0.02, point.y + dy * speed * dt))
    }

    func reset() { touch.removeAll(); pad.removeAll(); fps = 0 }
}

private struct TouchKey: View {
    let key: HUDKey
    @ObservedObject var input: GameInput
    @GestureState private var held = false
    @AppStorage("hapticControls") private var haptics = true
    var body: some View {
        KeyFace(key: key, selected: held || input.pad.contains(key.action))
            .gesture(DragGesture(minimumDistance: 0).updating($held) { _, value, _ in value = true })
            .onChange(of: held) { _, down in
                if down { input.touch.insert(key.action) } else { input.touch.remove(key.action) }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: held) { _, down in down && haptics }
            .onDisappear { input.touch.remove(key.action) }
    }
}

private final class MetalView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    let surface = OXSurface()
    private var link: CADisplayLink?
    weak var input: GameInput?
    var session: GameSession?
    var backend = ""
    var cap = 60 { didSet { link?.preferredFramesPerSecond = cap } }
    private var last = 0.0
    private var sample = 0.0
    private var swaps: UInt64 = 0
    private var opened = false

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let metal = layer as? CAMetalLayer, bounds.width > 0, bounds.height > 0 else { return }
        metal.contentsScale = window?.screen.scale ?? traitCollection.displayScale
        metal.drawableSize = CGSize(width: bounds.width * metal.contentsScale, height: bounds.height * metal.contentsScale)
    }

    func run() {
        guard link == nil else { return }
        let timer = CADisplayLink(target: self, selector: #selector(tick(_:)))
        timer.preferredFramesPerSecond = cap
        timer.add(to: .main, forMode: .common)
        link = timer
    }

    func stop() {
        link?.invalidate()
        link = nil
        if let session { session.close() } else { surface.stop() }
        opened = false
    }

    private func fail(_ message: String) {
        session?.close(message)
        stop()
        input?.reset()
        input?.failure = message
    }

    @objc private func tick(_ timer: CADisplayLink) {
        guard let input, let metal = layer as? CAMetalLayer, window != nil,
              metal.drawableSize.width > 0, metal.drawableSize.height > 0 else { return }
        if ProcessInfo.processInfo.thermalState == .critical { fail("Критический нагрев"); return }
        if !opened {
            guard DeviceProfiler.current().availableMiB >= 192 else { fail("Недостаточно памяти"); return }
            if let message = surface.start(metal, backend: backend) { fail(message); return }
            if let session { session.launch(surface, size: metal.drawableSize) }
            opened = true
            last = timer.timestamp
            sample = last
            swaps = surface.swaps
        }
        input.step(min(0.05, max(0, timer.timestamp - last)), playing: session != nil)
        last = timer.timestamp
        if session != nil { OXFrameLimit(Int32(cap)) }
        else if !surface.draw(x: Float(input.point.x), y: Float(input.point.y),
                           action: !input.active.isEmpty) { fail("Ошибка OpenGL или eglSwapBuffers"); return }
        if last - sample >= 1 {
            let remaining = DeviceProfiler.current().availableMiB
            input.used = Int(OXFootprint() / 1_048_576)
            input.budget = input.used + remaining
            input.fps = Int((Double(surface.swaps - swaps) / (last - sample)).rounded())
            swaps = surface.swaps
            sample = last
            if remaining < 128 { fail("Мало доступной памяти") }
        }
    }
}

private struct NativeViewport: UIViewRepresentable {
    let input: GameInput
    let backend: String
    let cap: Int
    let session: GameSession?
    func makeUIView(context: Context) -> MetalView {
        let view = MetalView()
        view.session = session
        view.backend = backend
        view.input = input
        view.cap = cap
        view.run()
        return view
    }
    func updateUIView(_ view: MetalView, context: Context) {
        if view.cap != cap { view.cap = cap }
    }
    static func dismantleUIView(_ uiView: MetalView, coordinator: ()) { uiView.stop() }
}

struct MiniHUD: View {
    @ObservedObject var input: GameInput
    let heat: Heat
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(input.fps) FPS · \(["Норма","Тепло","Жарко","Критично"][heat.rawValue])")
            Text(input.used == 0 ? "RAM —" : "RAM \(input.used)/\(input.budget) МиБ")
        }.font(OX.token).monospacedDigit().foregroundStyle(.white)
            .padding(8).background(.black.opacity(0.6), in: .rect(cornerRadius: 10))
            .allowsHitTesting(false)
    }
}

struct GameSurface: View {
    var run: GameSession? = nil
    @State private var previous = CGSize.zero
    @EnvironmentObject private var thermal: ThermalGuardService
    @Environment(\.scenePhase) private var phase
    @AppStorage("renderer") private var renderer = "ANGLE-Metal"
    @AppStorage("miniHUD") private var hud = true
    @AppStorage("hudLayout") private var stored = ""
    @StateObject private var input = GameInput()
    @State private var layout = HUDLayout.standard

    var body: some View {
        ZStack(alignment: .topLeading) {
            OX.ink.ignoresSafeArea()
            if thermal.sustained == .critical || (run == nil && phase != .active) {
                Text("Графика приостановлена").padding()
            } else if let reason = input.failure {
                VStack(alignment: .leading, spacing: 12) {
                    Text(reason)
                    Button("Повторить") { input.failure = nil }
                }.padding()
            } else {
                NativeViewport(input: input, backend: run?.backend ?? renderer, cap: thermal.effective.fps, session: run)
                    .id(renderer)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        if run != nil {
                            if OXGrabbed() {
                                OXEvent(3, 0, Double(value.translation.width - previous.width) * 2,
                                        Double(value.translation.height - previous.height) * 2)
                            } else {
                                let scale = UIScreen.main.scale
                                OXEvent(4, 0, Double(value.location.x * scale), Double(value.location.y * scale))
                            }
                            previous = value.translation
                            return
                        }
                        let area = value.location
                        input.point = CGPoint(x: min(1, max(0, area.x / max(1, viewport.width))),
                                              y: min(1, max(0, area.y / max(1, viewport.height))))
                    }.onEnded { value in
                        if run != nil && !OXGrabbed() && abs(value.translation.width)+abs(value.translation.height) < 8 {
                            OXEvent(2,0,1,0); OXEvent(2,0,0,0)
                        }
                        previous = .zero
                    })
                    .background(GeometryReader { geo in
                        Color.clear.onChange(of: geo.size, initial: true) { _, size in viewport = size }
                    })
                GeometryReader { proxy in
                    ForEach(layout.keys) { key in
                        TouchKey(key: key, input: input).position(key.center(in: proxy.size))
                    }
                }
                VStack(alignment: .leading) {
                    if hud { MiniHUD(input: input, heat: thermal.heat) }
                    if !input.controller.isEmpty { Text(input.controller).font(.caption) }
                    Text(input.active.map(\.label).sorted().joined(separator: " · ")).font(.caption)
                }.padding(8).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let run {
                Button { run.close() } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("Закрыть игру")
            }
        }
        .onChange(of: input.touch) { _, _ in if run != nil { input.syncKeys() } }
        .navigationTitle("Проверка управления").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Toggle("Mini-HUD", isOn: $hud)
                Picker("Рендерер", selection: $renderer) {
                    ForEach(["GL4ES","ANGLE-Metal","MobileGLUES"], id: \.self) { Text($0).tag($0) }
                }
            } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Рендерер и HUD")
        }
        .onAppear { layout = (try? HUDLayout.parse(stored)) ?? .standard }
        .onChange(of: phase) { _, value in if value != .active { input.reset(); input.syncKeys() }; if value == .background { run?.close() } }
        .onChange(of: renderer) { _, _ in input.reset(); input.failure = nil }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            input.reset()
            input.failure = "iOS запросила освобождение памяти."
        }
    }
    @State private var viewport: CGSize = .zero
}
