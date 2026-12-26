import AppKit

public struct Coat: Equatable, Sendable {
    public let name: String
    let fur: UInt32, line: UInt32, eye: UInt32
    public static let all = [
        Coat(name: "Black", fur: 0x050505, line: 0x4A4A4A, eye: 0xE9B53F),
        Coat(name: "Ginger", fur: 0xE08A3C, line: 0xA85A1C, eye: 0x2B1A0E),
        Coat(name: "Smoke", fur: 0x7E8794, line: 0x59616D, eye: 0xFFE08A),
        Coat(name: "Cream", fur: 0xEBD3B0, line: 0xB99A70, eye: 0x4A3420),
    ]
    public static func named(_ name: String) -> Coat { all.first { $0.name == name } ?? all[0] }
    public var swatch: NSColor { NSColor(cgColor: hex(fur))! }
}

func hex(_ v: UInt32, _ alpha: Double = 1) -> CGColor {
    CGColor(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: alpha)
}

/// Paints her at the origin of a y-up context, one unit per cat unit.
public enum Painter {
    static let paper = hex(0xF7F7F3)
    public static let mustard = hex(0xE1B650)
    static let edge = 3.1

    /// What a frame can cover, including the speech bubble and a full reach.
    public static let bounds = CGRect(x: -84, y: -40, width: 168, height: 190)

    /// The same with room for a flying smack at a dot she has not caught up with.
    public static let window = CGRect(x: -104, y: -74, width: 208, height: 232)

    /// The part of that she needs side-on, for stills and previews.
    public static let sideOn = CGRect(x: -84, y: -16, width: 168, height: 156)

    /// `cell` is the outline's resolution in cat units: smaller is finer.
    public static func draw(_ p: Pose, coat: Coat, clock: Double, in c: CGContext, cell: Double = 1.7) {
        c.setLineCap(.round)
        c.setLineJoin(.round)
        shadow(p, c)

        // The whole cat turns about her middle, so a roll stays on the floor.
        let pivot = 22.0
        let place = CGAffineTransform(translationX: p.shift, y: p.lift + pivot * p.squash)
            .scaledBy(x: 1, y: p.squash)
            .rotated(by: p.spin)
            .translatedBy(x: 0, y: -pivot)
        let local = Silhouette.path(p.bones, cell: cell)
        var t = place
        let body = local.copy(using: &t) ?? local

        c.addPath(body)
        c.setStrokeColor(paper); c.setFillColor(paper); c.setLineWidth(edge * 2)
        c.drawPath(using: .fillStroke)
        c.addPath(body)
        c.setFillColor(hex(coat.fur))
        c.fillPath()

        c.saveGState()
        c.addPath(body); c.clip()
        c.concatenate(place)
        pencil(p, coat, c)
        face(p, coat, c)
        c.restoreGState()

        let at = p.onHead(0, 0)
        effects(p, head: Vec(at.x + p.shift, at.y * p.squash + p.lift), clock, coat, c)
    }

    private static func shadow(_ p: Pose, _ c: CGContext) {
        let near = 1 - min(0.5, p.lift / 40)
        let grad = CGGradient(colorsSpace: nil, colors: [hex(0, 0.26), hex(0, 0.13), hex(0, 0)] as CFArray, locations: [0, 0.5, 1])!
        c.saveGState()
        c.translateBy(x: 8, y: 0.5)
        // Side-on it is a long ellipse; end-on she reaches up and down the floor instead.
        let along = abs(cos(p.turn)), away = 1 - along
        c.scaleBy(x: lerp(min(p.shadow, 26), p.shadow, along) * near, y: (7.5 + away * p.shadow * 0.28) * near)
        c.drawRadialGradient(grad, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        c.restoreGState()
    }

    private static func pt(_ v: Vec) -> CGPoint { CGPoint(x: v.x, y: v.y) }

    /// Faint lines where one part of her passes in front of another.
    private static func pencil(_ p: Pose, _ coat: Coat, _ c: CGContext) {
        // Side-on only: they fade as she turns through the front.
        let side = cos(p.turn), show = side * side
        let m = side < 0 ? -1.0 : 1.0
        if p.crease * show > 0.02 {
            c.setStrokeColor(hex(coat.line, min(1, p.crease * show))); c.setLineWidth(0.9)
            c.move(to: pt(p.onHead(20.5 * m, 9)))
            c.addCurve(to: pt(p.onHead(7 * m, -17)), control1: pt(p.onHead(26.5 * m, -1)), control2: pt(p.onHead(18 * m, -14)))
            c.strokePath()
        }
        // Coming toward you, her chin passes in front of her chest.
        let chin = p.crease * p.coming
        if chin > 0.02 {
            c.setStrokeColor(hex(coat.line, min(1, chin))); c.setLineWidth(0.9)
            c.move(to: pt(p.onHead(-14, -13.8)))
            c.addQuadCurve(to: pt(p.onHead(14, -13.8)), control: pt(p.onHead(0, -20.5)))
            c.strokePath()
        }
        // Walking away, her tail passes in front of everything.
        let tail = min(1, p.leaving * 3)
        if tail > 0.02 {
            let n = 16
            for (grow, ink) in [(0.9, hex(coat.line, tail)), (0, hex(coat.fur))] {
                c.setStrokeColor(ink)
                // Start past the root, so it grows out of her instead of sitting on her.
                for i in (grow > 0 ? 3 : 0)..<n {
                    let t0 = Double(i) / Double(n), t1 = Double(i + 1) / Double(n)
                    c.setLineWidth(2 * (Pose.tailRadius((t0 + t1) / 2) + grow))
                    c.move(to: pt(p.alongTail(t0))); c.addLine(to: pt(p.alongTail(t1)))
                    c.strokePath()
                }
            }
        }
        if p.shins * show > 0.02 {
            c.setStrokeColor(hex(coat.line, min(1, p.shins * show) * 0.9)); c.setLineWidth(1.1)
            for (i, x) in [-9.5, 2.5].enumerated() {
                let top = p.seen(p.chest + Vec(x, i == 0 ? -4 : -8))
                c.move(to: pt(top))
                c.addQuadCurve(to: CGPoint(x: top.x - (i == 0 ? 3.5 : 1.6) * side, y: 9), control: CGPoint(x: top.x - 0.4 * side, y: 17))
                c.strokePath()
            }
        }
    }

    private static func face(_ p: Pose, _ coat: Coat, _ c: CGContext) {
        let side = cos(p.turn), tilt = p.tilt * side
        // Eyes sit on a ball: turning slides them across it, narrows them, and hides them behind.
        for angle in [p.yaw - 0.38, p.yaw + 0.38] {
            let front = cos(angle)
            guard front > 0.12 else { continue }
            let rx = 4.8 * front, ry = 4.8
            c.saveGState()
            let at = p.onHead(21 * sin(angle) + p.look.x * side * 1.8, -4.8 + p.look.y * 1.8)
            c.translateBy(x: at.x, y: at.y)
            c.rotate(by: tilt)
            let spiral = span(p.dizzy, 0.25, 0.75)
            if spiral > 0.01 {
                c.setStrokeColor(hex(coat.eye, spiral)); c.setLineWidth(1.25)
                for i in 0...26 {
                    let a = Double(i) * 0.48, r = (0.4 + Double(i) * 0.175) * lerp(0.5, 1, spiral)
                    let q = CGPoint(x: cos(a) * r * front, y: sin(a) * r)
                    if i == 0 { c.move(to: q) } else { c.addLine(to: q) }
                }
                c.strokePath()
            }
            c.setStrokeColor(hex(coat.eye, 1 - spiral)); c.setLineWidth(1.75)
            let shut = 0.22
            if p.open < shut {
                // The lid starts flat, where the closing ring left it, then takes its curve.
                let h = p.smile * 3.6 * span(shut - p.open, 0, shut), w = max(rx, 3.9 * min(1, front * 1.4))
                c.move(to: CGPoint(x: -w, y: -h * 0.4))
                c.addQuadCurve(to: CGPoint(x: w, y: -h * 0.4), control: CGPoint(x: 0, y: h * 1.25))
            } else {
                // Unimpressed: keep the lower part of the ring and close it with a flat lid.
                let tall = ry * span(p.open, shut * 0.6, 1)
                let half = acos(max(-1, min(1, 1 - clamp01(p.bored) * 0.95)))
                c.saveGState()
                c.scaleBy(x: rx, y: max(tall, 0.05))
                c.addArc(center: .zero, radius: 1, startAngle: .pi / 2 - half, endAngle: .pi / 2 + half - (half < 0.001 ? 2 * .pi : 0), clockwise: true)
                c.closePath()
                c.restoreGState()
            }
            c.strokePath()
            c.restoreGState()
        }
        if p.mouth > 0.05, cos(p.yaw) > 0.2 {
            let at = p.onHead(20 * sin(p.yaw), -11.5 - p.mouth)
            c.saveGState()
            c.translateBy(x: at.x, y: at.y); c.rotate(by: tilt)
            c.setFillColor(hex(0xD8394A)); c.setStrokeColor(paper); c.setLineWidth(0.8)
            let k = span(p.mouth, 0, 0.4)
            c.addEllipse(in: CGRect(x: -2.9 * k, y: -3.9 * p.mouth, width: 5.8 * k, height: 7.8 * p.mouth))
            c.drawPath(using: .fillStroke)
            c.restoreGState()
        }
    }

    // MARK: Effects. Never mirrored with her, so letters stay readable.

    private static func effects(_ p: Pose, head: Vec, _ clock: Double, _ coat: Coat, _ c: CGContext) {
        if p.zees > 0.02 {
            for i in 0..<3 {
                let u = (clock / 3.2 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let s = lerp(5, 10, u), x = head.x + 20 + u * 14 + sin(u * 7) * 2, y = head.y + 27 + u * 30
                let a = p.zees * min(1, 4 * u) * (1 - span(u, 0.6, 1))
                c.move(to: CGPoint(x: x, y: y + s)); c.addLine(to: CGPoint(x: x + s, y: y + s + 1))
                c.addLine(to: CGPoint(x: x + 0.5, y: y)); c.addLine(to: CGPoint(x: x + s + 0.5, y: y + 0.6))
                outlined(c, hex(0x3A3A3A, a), 1.7, a)
            }
        }
        if p.stars > 0.02 {
            for i in 0..<5 {
                let a = clock * 3.2 + Double(i) * 2 * .pi / 5
                star(CGPoint(x: head.x + cos(a) * 21, y: head.y + 32 + sin(a) * 7), 3.4 * p.stars, a, c)
            }
        }
        if p.hearts > 0.02 {
            for i in 0..<4 {
                let u = (clock / 1.7 + Double(i) / 4).truncatingRemainder(dividingBy: 1)
                let x = head.x + (i % 2 == 0 ? -1 : 1) * (24 + Double(i) * 3) + sin(u * 6 + Double(i)) * 2.5
                heart(CGPoint(x: x, y: head.y + 2 + u * 34), 4.4 * p.hearts * sin(.pi * min(1, u * 1.1 + 0.05)), c)
            }
        }
        if p.buzz > 0.02 {
            for side in [-1.0, 1.0] {
                for ring in 0..<2 {
                    let x = side * (30 + Double(ring) * 5 + sin(clock * 34) * 0.9)
                    let h = 8 + Double(ring) * 3
                    c.move(to: CGPoint(x: x, y: 32 + h))
                    c.addQuadCurve(to: CGPoint(x: x, y: 32 - h), control: CGPoint(x: x + side * 5, y: 32))
                    outlined(c, hex(0x6A6A6A, p.buzz * 0.8), 1.2, p.buzz * 0.7)
                }
            }
        }
        if p.spinner > 0.02 {
            for i in 0..<8 {
                let a = Double(i) * .pi / 4
                let lag = (clock * 1.3 + Double(i) / 8).truncatingRemainder(dividingBy: 1)
                c.setStrokeColor(hex(coat.name == "Black" ? 0xFFFFFF : 0x2A2A2A, p.spinner * lerp(0.15, 1, lag)))
                c.setLineWidth(1.5)
                c.move(to: CGPoint(x: head.x - 3 + cos(a) * 2.6, y: head.y + 8 + sin(a) * 2.6))
                c.addLine(to: CGPoint(x: head.x - 3 + cos(a) * 4.8, y: head.y + 8 + sin(a) * 4.8))
                c.strokePath()
            }
        }
        if p.smack > 0.02 {
            // Away from her arm, all round the rest of the dot.
            let side = p.struck.x < 0 ? 1.0 : -1.0
            for (i, degrees) in [146.0, 182, 218, 254, 290].enumerated() {
                let a = degrees * .pi / 180, near = 10 + 10 * p.burst, long = (i % 2 == 0 ? 11 : 7.5) * (1 - 0.75 * p.burst)
                let d = Vec(cos(a) * side, sin(a))
                c.move(to: pt(p.struck + d * near)); c.addLine(to: pt(p.struck + d * (near + long)))
                outlined(c, hex(0x111111, p.smack), 2.6, p.smack)
            }
        }
        if p.bubble > 0.02 { bubble(CGPoint(x: head.x + 2, y: head.y + 55), p.bubble, c) }
    }

    private static func outlined(_ c: CGContext, _ ink: CGColor, _ width: Double, _ alpha: Double) {
        let path = c.path
        c.setStrokeColor(paper.copy(alpha: alpha)!); c.setLineWidth(width + 2.4); c.strokePath()
        if let path { c.addPath(path) }
        c.setStrokeColor(ink); c.setLineWidth(width); c.strokePath()
    }

    private static func sticker(_ c: CGContext, _ fill: CGColor) {
        let path = c.path!
        c.setStrokeColor(paper); c.setLineWidth(2.2); c.strokePath()
        c.addPath(path); c.setFillColor(fill); c.fillPath()
    }

    private static func star(_ at: CGPoint, _ r: Double, _ turn: Double, _ c: CGContext) {
        for i in 0..<10 {
            let a = turn * 0.4 + Double(i) * .pi / 5, d = i % 2 == 0 ? r : r * 0.48
            let q = CGPoint(x: at.x + cos(a) * d, y: at.y + sin(a) * d)
            if i == 0 { c.move(to: q) } else { c.addLine(to: q) }
        }
        c.closePath()
        sticker(c, mustard)
    }

    private static func heart(_ at: CGPoint, _ s: Double, _ c: CGContext) {
        guard s > 0.4 else { return }
        func q(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: at.x + x * s, y: at.y + y * s) }
        c.move(to: q(0, -0.9))
        c.addCurve(to: q(0, 0.45), control1: q(-1.7, 0.2), control2: q(-0.8, 1.35))
        c.addCurve(to: q(0, -0.9), control1: q(0.8, 1.35), control2: q(1.7, 0.2))
        c.closePath()
        sticker(c, hex(0xE56B7C))
    }

    private static func bubble(_ at: CGPoint, _ k: Double, _ c: CGContext) {
        c.saveGState()
        c.translateBy(x: at.x, y: at.y); c.scaleBy(x: k, y: k); c.rotate(by: 0.05)
        c.setFillColor(hex(0xFFFFFF)); c.setStrokeColor(hex(0x111111)); c.setLineWidth(1.4)
        c.addEllipse(in: CGRect(x: -2, y: -17.5, width: 4.4, height: 3.6)); c.drawPath(using: .fillStroke)
        c.addEllipse(in: CGRect(x: -23, y: -11.5, width: 46, height: 22)); c.drawPath(using: .fillStroke)
        let font = NSFont(name: "ChalkboardSE-Bold", size: 11.5) ?? .boldSystemFont(ofSize: 11)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "MEOW!", attributes: [
            .font: font, .foregroundColor: NSColor.black,
        ]))
        let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        c.textMatrix = .identity
        c.textPosition = CGPoint(x: -box.midX, y: -0.5 - box.midY)
        CTLineDraw(line, c)
        c.restoreGState()
    }

    /// The exact spot you click. `jolt` flattens it like jelly about that spot.
    public static func dot(in c: CGContext, at p: CGPoint, radius r: Double, coat: Coat, jolt: Double = 0) {
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: p.x, y: p.y); c.scaleBy(x: 1 + 0.55 * jolt, y: 1 - 0.45 * jolt); c.translateBy(x: -p.x, y: -p.y)
        c.setFillColor(paper)
        c.fillEllipse(in: CGRect(x: p.x - r - 1.4, y: p.y - r - 1.4, width: 2 * r + 2.8, height: 2 * r + 2.8))
        c.setFillColor(hex(0x050505))
        c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    }

    /// A ball of yarn, `turn` radians rolled, its loose end trailing toward `side`.
    public static func yarn(in c: CGContext, at p: CGPoint, radius r: Double, turn: Double, side: Double) {
        guard r > 0.3 else { return }
        c.saveGState()
        c.setLineCap(.round)
        c.translateBy(x: p.x, y: p.y); c.scaleBy(x: r / 10, y: r / 10)
        c.move(to: CGPoint(x: 0, y: -9))
        c.addCurve(to: CGPoint(x: side * 25, y: -9), control1: CGPoint(x: side * 9, y: -14), control2: CGPoint(x: side * 15, y: -3))
        outlined(c, mustard, 1.8, 1)
        c.setFillColor(paper); c.fillEllipse(in: CGRect(x: -11.8, y: -11.8, width: 23.6, height: 23.6))
        c.addEllipse(in: CGRect(x: -10, y: -10, width: 20, height: 20)); c.clip()
        c.setFillColor(mustard); c.fill(CGRect(x: -10, y: -10, width: 20, height: 20))
        c.rotate(by: turn)
        c.setStrokeColor(hex(0xA9802A)); c.setLineWidth(1)
        for i in -1...1 {
            let o = Double(i) * 3.4
            c.move(to: CGPoint(x: -11, y: 2 + o)); c.addQuadCurve(to: CGPoint(x: 3, y: 11), control: CGPoint(x: -3 + o, y: 3 + o))
            c.move(to: CGPoint(x: -4 + o, y: -11)); c.addQuadCurve(to: CGPoint(x: 11, y: 3 + o), control: CGPoint(x: 4, y: -3 + o))
        }
        c.strokePath()
        c.restoreGState()
    }
}
