import SwiftUI

struct StudioShape: Shape {
    let kind: PadShape
    func path(in rect: CGRect) -> Path {
        switch kind {
        case .circle: return Path(ellipseIn: rect)
        case .rounded: return Path(roundedRect: rect, cornerRadius: min(rect.width, rect.height) * 0.3)
        case .rectangle: return Path(rect)
        case .polygon:
            var path = Path()
            for i in 0..<6 {
                let a = Double(i) * .pi / 3
                let point = CGPoint(x: rect.midX + rect.width * cos(a) / 2, y: rect.midY + rect.height * sin(a) / 2)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            return path
        }
    }
}

struct ControlCanvas: View {
    @ObservedObject var studio: Studio
    let p: OXPalette
    let background: Image?
    @State private var origin: [StudioPad] = []
    @State private var moving: UUID?

    var body: some View {
        GeometryReader { geo in
            let screen = UIScreen.main.bounds
            let scale = min(geo.size.width / max(screen.width, screen.height),
                            geo.size.height / min(screen.width, screen.height))
            let area = CGSize(width: max(screen.width, screen.height) * scale,
                              height: min(screen.width, screen.height) * scale)
            ZStack(alignment: .topLeading) {
                p.ink
                if let background {
                    background.resizable().scaledToFill().frame(width: area.width, height: area.height)
                        .clipped().opacity(0.55)
                }
                if studio.snap || background == nil {
                    Canvas { ctx, size in
                        let step = max(2, scale * 12)
                        var path = Path()
                        for x in stride(from: 0.0, through: Double(size.width), by: Double(step)) {
                            path.move(to: CGPoint(x: x, y: 0))
                            path.addLine(to: CGPoint(x: x, y: size.height))
                        }
                        for y in stride(from: 0.0, through: Double(size.height), by: Double(step)) {
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        ctx.stroke(path, with: .color(p.line), lineWidth: 0.6)
                    }
                }
                Color.clear.contentShape(Rectangle()).onTapGesture { studio.selection.removeAll() }
                ForEach(studio.pads) { item in
                    button(item, area, scale)
                }
            }.frame(width: area.width, height: area.height)
                .coordinateSpace(name: "studio").clipped()
                .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func button(_ pad: StudioPad, _ area: CGSize, _ scale: CGFloat) -> some View {
        let factor = scale * CGFloat(studio.scale)
        let w = CGFloat(pad.size) * factor, h = CGFloat(pad.h) * factor
        let selected = studio.selection.contains(pad.id)
        let shape = StudioShape(kind: pad.kind)
        return Text(pad.name(studio.labels)).font(.system(size: 12, weight: .semibold))
            .minimumScaleFactor(0.4).lineLimit(1).padding(2)
            .frame(width: w, height: h)
            .background((selected ? p.end : [p.ink,p.accent,p.pink,p.end][pad.tint ?? 0]).opacity(pad.alpha), in: shape)
            .overlay(shape.stroke(selected ? p.accent : p.secondary, lineWidth: selected ? 2 : 0.7))
            .contentShape(shape)
            .rotationEffect(.degrees(pad.degrees))
            .gesture(move(pad, area, scale))
            .position(x: w / 2 + (area.width - w) * CGFloat(pad.x),
                      y: h / 2 + (area.height - h) * CGFloat(pad.y))
    }

    private func move(_ pad: StudioPad, _ area: CGSize, _ scale: CGFloat) -> some Gesture {
        let factor = scale * CGFloat(studio.scale)
        let w = CGFloat(pad.size) * factor
        let h = CGFloat(pad.h) * factor
        let selected = studio.selection.contains(pad.id)
        return DragGesture(minimumDistance: 0, coordinateSpace: .named("studio"))
                .onChanged { event in
                    let t = event.translation
                    if moving == nil {
                        guard abs(t.width) + abs(t.height) > 2 else { return }
                        if !selected { studio.select(pad) }
                        moving = pad.id
                        origin = studio.pads
                        studio.mark()
                    }
                    guard moving == pad.id else { return }
                    let step = max(1, scale * 12)
                    func delta(_ value: CGFloat, _ base: CGFloat) -> CGFloat {
                        studio.snap ? ((base + value) / step).rounded() * step - base : value
                    }
                    guard let first = origin.first(where: { $0.id == pad.id }) else { return }
                    var dx = delta(t.width, CGFloat(first.x) * (area.width - w))
                    var dy = delta(t.height, CGFloat(first.y) * (area.height - h))
                    let indices = origin.indices.filter { studio.selection.contains(origin[$0].id) }
                    var next = origin
                    for i in indices {
                        let item = origin[i]
                        let a = max(1, area.width - CGFloat(item.size) * factor)
                        let b = max(1, area.height - CGFloat(item.h) * factor)
                        dx = min((1 - CGFloat(item.x)) * a, max(-CGFloat(item.x) * a, dx))
                        dy = min((1 - CGFloat(item.y)) * b, max(-CGFloat(item.y) * b, dy))
                    }
                    for i in indices {
                        next[i].x += Double(dx / max(1, area.width - CGFloat(origin[i].size) * factor))
                        next[i].y += Double(dy / max(1, area.height - CGFloat(origin[i].h) * factor))
                        next[i].x = min(1, max(0, next[i].x))
                        next[i].y = min(1, max(0, next[i].y))
                    }
                    studio.pads = next
                }.onEnded { _ in
                    if moving == nil { studio.select(pad) }
                    if moving == pad.id { moving = nil; origin = [] }
                }
    }
}
