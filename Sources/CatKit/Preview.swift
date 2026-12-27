import AppKit

/// Stills of every motion on one image, to judge the drawing without running the app.
public enum Sheet {
    public static func png(scale: Double = 1.6, coat: Coat = .all[0], only: [Motion] = Motion.allCases) -> Data {
        let cols = 6, rows = only.count
        let b = Painter.sideOn, cw = b.width * scale, ch = b.height * scale
        let W = Int(cw) * cols, H = Int(ch) * rows
        let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(hex(0xE9E9E9)); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
        for (r, m) in only.enumerated() {
            for i in 0..<cols {
                let u = Double(i) / Double(cols)
                let t = m.duration.map { $0 * (u + 0.5 / Double(cols)) } ?? (2.5 + u * 1.5)
                var d = Drive()
                d.gait = u * 2 * .pi; d.roll = u * 2 * .pi
                c.saveGState()
                c.translateBy(x: Double(i) * cw - b.minX * scale, y: Double(H) - Double(r + 1) * ch - b.minY * scale)
                c.scaleBy(x: scale, y: scale)
                if m.swats { Painter.target(in: c, coat: coat) }
                Painter.draw(.at(m, t: t, clock: t, drive: d), coat: coat, clock: t, in: c, cell: 1.2)
                c.restoreGState()
            }
        }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }
}

public extension Painter {
    /// One motion on repeat, for the settings window and stills.
    static func loop(_ m: Motion, coat: Coat, clock: Double, in c: CGContext, cell: Double) {
        let t = m.duration.map { min($0, clock.truncatingRemainder(dividingBy: $0 + 0.9)) } ?? 10 + clock
        var d = Drive()
        d.gait = clock * (m == .run ? 14 : 8.5)
        d.roll = clock * 5
        draw(.at(m, t: t, clock: clock, drive: d), coat: coat, clock: clock, in: c, cell: cell)
    }

    /// The dot where she finds it when she is standing by it, for showing her hitting it.
    internal static func target(in c: CGContext, coat: Coat, at p: Vec = Drive().dot, jolt: Double = 0) {
        c.saveGState()
        c.translateBy(x: p.x, y: p.y); c.scaleBy(x: 1 / 0.62, y: 1 / 0.62)
        dot(in: c, at: .zero, radius: 3.3, coat: coat, jolt: jolt)
        c.restoreGState()
    }

    /// Her head alone, eyes cut out, as a menu bar template.
    static func menuIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            var p = Pose.sit
            p.head = Vec(0, 0)
            c.translateBy(x: 10, y: 6.6); c.scaleBy(x: 0.36, y: 0.36)
            c.addPath(Silhouette.path(Array(p.bones[2...4]), cell: 1))
            c.fillPath()
            c.setBlendMode(.clear); c.setLineWidth(3)
            c.strokeEllipse(in: CGRect(x: -14, y: -10, width: 10, height: 11))
            c.strokeEllipse(in: CGRect(x: 1, y: -10, width: 11, height: 11))
            return true
        }
        image.isTemplate = true
        return image
    }

    static func appIcon(_ side: Int) -> Data {
        let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: Double(side) / 1024, y: Double(side) / 1024)
        c.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil))
        c.setFillColor(mustard); c.fillPath()
        c.translateBy(x: 455, y: 215); c.scaleBy(x: 6.1, y: 6.1)
        loop(.sit, coat: .all[0], clock: 2.5, in: c, cell: 0.8)
        dot(in: c, at: CGPoint(x: -32, y: 2), radius: 4.6, coat: .all[0])
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }
}

/// Plays motions on repeat with the same easing the cursor uses, for the settings window.
public final class Performer {
    private var animator = Animator()
    private var begun: Double?
    private var resting = false
    private var playing: Motion?

    public init() {}

    public func draw(_ m: Motion, coat: Coat, clock: Double, in c: CGContext, cell: Double) {
        if let length = m.duration {
            let t = clock - (begun ?? -100)
            if begun == nil || t > length + 0.9 || playing != m {
                playing = m
                begun = clock; resting = false
                animator.play(m, clock: clock, restart: true)
            } else if t > length, !resting {
                resting = true
                animator.play(m == .dizzy ? .sit : .stand, clock: clock)
            }
        } else {
            begun = nil; resting = false; playing = m
            animator.play(m, clock: clock)
        }
        var d = Drive()
        d.gait = clock * (m == .run ? 14 : 8.5)
        d.roll = clock * 5
        let p = animator.pose(clock: clock, drive: d)
        if m.swats { Painter.target(in: c, coat: coat, jolt: p.jolt) }
        Painter.draw(p, coat: coat, clock: clock, in: c, cell: cell)
    }
}

public extension Sheet {
    /// All the way round at a walk, a trot and a run, thirty-two stills of a turn with no steps.
    static func headings(scale: Double = 1.1) -> Data {
        let b = Painter.bounds, cols = 16, count = 32, cw = b.width * scale * 0.74, ch = b.height * scale * 0.82
        let moments: [(gait: Double, step: Double, pace: Double)] = [(0.9, 1, 0), (3.6, 1, 0), (2.6, 1, 0.5), (0, 1, 1), (2.6, 1, 1)]
        let rows = moments.count * 2
        let c = CGContext(data: nil, width: Int(cw) * cols, height: Int(ch) * rows, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(hex(0xE9E9E9)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        for (m, moment) in moments.enumerated() {
            for i in 0..<count {
                var d = Drive()
                d.gait = moment.gait; d.step = moment.step; d.pace = moment.pace
                var p = Pose.at(.walk, t: 1, clock: 1, drive: d)
                p.turn = Heading.turn(Double(i) * 2 * .pi / Double(count))
                c.saveGState()
                let row = m * 2 + i / cols
                c.translateBy(x: (Double(i % cols) + 0.5) * cw, y: Double(c.height) - Double(row + 1) * ch + 40 * scale)
                c.scaleBy(x: scale, y: scale)
                Painter.draw(p, coat: .all[0], clock: 1, in: c, cell: 1.2)
                c.restoreGState()
            }
        }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }

    /// A click, 1/60 s apart, a row each: moving in eight directions, then sitting on either
    /// side, running, both paws, and at the top of the screen.
    static func hitting(scale: Double = 1.15) -> Data {
        let b = Painter.bounds, cols = 9, rows = 14, cw = b.width * scale * 0.8, ch = b.height * scale * 0.84
        let c = CGContext(data: nil, width: Int(cw) * cols * 2, height: Int(ch) * rows / 2, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(hex(0xE9E9E9)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        for row in 0..<rows {
            var brain = Brain(), s = Senses()
            s.pointer = CGPoint(x: 700, y: row == 13 ? 890 : 450)
            for _ in 0..<(row == 11 ? 40 : 150) { _ = brain.step(s, dt: 1 / 60) }
            let a = row < 8 ? Double(row) * .pi / 4 : row == 9 ? .pi : 0, pace = row < 8 ? 240.0 : row == 10 ? 1000 : row == 9 ? 100 : 0
            for _ in 0..<60 { s.pointer.x -= cos(a) * pace / 60; s.pointer.y -= sin(a) * pace / 60; _ = brain.step(s, dt: 1 / 60) }
            if row == 9 { for _ in 0..<150 { _ = brain.step(s, dt: 1 / 60) } }
            if row == 12 { s.middle = 1 } else if row % 2 == 0 { s.left = 1 } else { s.right = 1 }
            for n in 0..<cols {
                // Row by row, the frame before the click comes first.
                var now = s
                if n == 0 { now.left = 0; now.right = 0; now.middle = 0 } else { s.left = 0; s.right = 0; s.middle = 0 }
                if row < 8 || row == 10 { s.pointer.x -= cos(a) * pace / 60; s.pointer.y -= sin(a) * pace / 60; now.pointer = s.pointer }
                let f = brain.step(now, dt: 1 / 60)
                c.saveGState()
                c.translateBy(x: (Double(n + row % 2 * cols) + 0.5) * cw, y: Double(c.height) - Double(row / 2 + 1) * ch + 36 * scale)
                c.scaleBy(x: scale, y: scale)
                Painter.target(in: c, coat: .all[0], at: Vec(s.pointer.x - f.at.x, s.pointer.y - f.at.y) / brain.scale, jolt: f.pose.jolt)
                Painter.draw(f.pose, coat: .all[0], clock: 1, in: c, cell: 1.2)
                c.restoreGState()
            }
        }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }

    /// Doubling back, two rows each: up then down, down then up, right then left, and a corner.
    /// Every other frame at 60 a second. The camera never moves, so this is what the screen shows.
    static func following(scale: Double = 0.5) -> Data {
        let cols = 18, cell = 340 * scale
        let ways: [(Double, Double)] = [(1.5 * .pi, 0.5 * .pi), (0.5 * .pi, 1.5 * .pi), (.pi, 0), (.pi, 0.5 * .pi)]
        let c = CGContext(data: nil, width: Int(cell) * cols, height: Int(cell) * ways.count * 2, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(hex(0xE9E9E9)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        for (row, way) in ways.enumerated() {
            var brain = Brain(), s = Senses()
            s.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
            // Out and back in two strokes of a hand, easing in and out of each.
            let far = 200.0, time = 0.45
            for n in 0..<(60 + cols * 4) {
                let t = Double(n) / 60 - 1 + 0.2
                func eased(_ t: Double) -> Double { let u = clamp01(t / time); return far * u * u * u * (10 - 15 * u + 6 * u * u) }
                let out = eased(t), back = eased(t - time)
                s.pointer = CGPoint(x: -cos(way.0) * out - cos(way.1) * back, y: -sin(way.0) * out - sin(way.1) * back)
                let f = brain.step(s, dt: 1 / 60), k = (n - 60) / 2
                guard n >= 60, n % 2 == 0 else { continue }
                let left = Double(k % cols) * cell, bottom = Double(c.height) - Double(row * 2 + k / cols + 1) * cell
                c.saveGState()
                c.clip(to: CGRect(x: left + 1, y: bottom + 1, width: cell - 2, height: cell - 2))
                c.setFillColor(hex(0xDFDFDF)); c.fill(CGRect(x: left + 1, y: bottom + 1, width: cell - 2, height: cell - 2))
                c.translateBy(x: left + cell / 2 + cos(way.0) * far / 2 * scale, y: bottom + cell / 2 + sin(way.0) * far / 2 * scale)
                c.scaleBy(x: scale, y: scale)
                c.translateBy(x: f.at.x, y: f.at.y)
                c.scaleBy(x: brain.scale, y: brain.scale)
                Painter.draw(f.pose, coat: .all[0], clock: 1, in: c, cell: 1.2)
                Painter.target(in: c, coat: .all[0], at: Vec(s.pointer.x - f.at.x, s.pointer.y - f.at.y) / brain.scale)
                c.restoreGState()
            }
        }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }

    /// Steady movement at six paces, slowest first, thirty frames a second; and a dash there and
    /// back along each diagonal. The camera goes with the pointer for the paces, and with
    /// her for the diagonals.
    static func pacing() -> Data {
        let cols = 12, w = 195.0, h = 150.0, r = 0.5.squareRoot(), rows = 10
        let c = CGContext(data: nil, width: Int(w) * cols, height: Int(h) * rows, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(hex(0xE9E9E9)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        func film(_ row: Int, from: Int, scale: Double, camera: (CGPoint, CGPoint) -> CGPoint, _ path: (Double) -> CGPoint) {
            var brain = Brain(), s = Senses()
            s.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
            for n in -180..<((from + cols * (row < 6 ? 1 : 2)) * 4) {
                s.pointer = path(max(0, Double(n) / 120))
                let f = brain.step(s, dt: 1 / 120), k = n / 4 - from
                guard n % 4 == 0, k >= 0 else { continue }
                let left = Double(k % cols) * w, bottom = Double(rows - 1 - row - k / cols) * h, mid = camera(s.pointer, CGPoint(x: f.at.x, y: f.at.y + 22))
                c.saveGState()
                c.clip(to: CGRect(x: left, y: bottom, width: w - 1, height: h - 1))
                c.translateBy(x: left + w / 2, y: bottom + h / 2); c.scaleBy(x: scale, y: scale)
                c.translateBy(x: f.at.x - mid.x, y: f.at.y - mid.y); c.scaleBy(x: brain.scale, y: brain.scale)
                Painter.draw(f.pose, coat: .all[0], clock: 1, in: c, cell: 1.2)
                Painter.target(in: c, coat: .all[0], at: Vec(s.pointer.x - f.at.x, s.pointer.y - f.at.y) / brain.scale)
                c.restoreGState()
            }
        }
        for (row, pace) in [100.0, 200, 300, 450, 700, 1100].enumerated() {
            film(row, from: 30, scale: 1.1, camera: { p, _ in CGPoint(x: p.x - 20, y: p.y + 20) }) { CGPoint(x: pace * $0, y: 0) }
        }
        for (i, way) in [CGPoint(x: r, y: -r), CGPoint(x: -r, y: -r)].enumerated() {
            film(6 + 2 * i, from: 11, scale: 0.8, camera: { $1 }) { t in
                func eased(_ t: Double) -> Double { let u = clamp01(t / 0.45); return 420 * u * u * u * (10 - 15 * u + 6 * u * u) }
                let k = eased(t) - eased(t - 0.45)
                return CGPoint(x: way.x * k, y: way.y * k)
            }
        }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }

    /// The mouse thrown from one edge of the screen to the other, from standing: right, then
    /// back again. A row for every other frame at 60 a second, two throws side by side.
    static func dashing(scale: Double = 0.62) -> Data {
        let rows = 17, far = 1500.0, time = 0.3, w = (far + 220) * scale, h = 100 * scale
        let c = CGContext(data: nil, width: Int(w) * 2, height: Int(h) * rows, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(hex(0xE9E9E9)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        var brain = Brain(), s = Senses()
        s.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
        for n in 0..<180 {
            func eased(_ t: Double) -> Double { let u = clamp01(t / time); return far * u * u * u * (10 - 15 * u + 6 * u * u) }
            let t = Double(n - 60) / 60
            s.pointer = CGPoint(x: eased(t) - eased(t - 1), y: 0)
            let f = brain.step(s, dt: 1 / 60), k = n - 60 - (n >= 120 ? 60 : 0)
            guard n >= 60, k % 2 == 0, k / 2 < rows else { continue }
            c.saveGState()
            c.translateBy(x: (n >= 120 ? w : 0) + 110 * scale, y: Double(c.height) - Double(k / 2 + 1) * h + 22 * scale)
            c.scaleBy(x: scale, y: scale)
            c.translateBy(x: f.at.x, y: f.at.y); c.scaleBy(x: brain.scale, y: brain.scale)
            Painter.draw(f.pose, coat: .all[0], clock: 1, in: c, cell: 1.2)
            Painter.target(in: c, coat: .all[0], at: Vec(s.pointer.x - f.at.x, s.pointer.y - f.at.y) / brain.scale)
            c.restoreGState()
        }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }

    /// The mouse creeping along four diagonals in whole pixels, a row each, from standing.
    static func creeping(pace: Double = 14, scale: Double = 1.3) -> Data {
        let b = Painter.bounds, cols = 12, cw = b.width * scale * 0.72, ch = b.height * scale * 0.82
        let c = CGContext(data: nil, width: Int(cw) * cols, height: Int(ch) * 4, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(hex(0xE9E9E9)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        for (row, way) in [Vec(-1, -1), Vec(1, -1), Vec(1, 1), Vec(-1, 1)].enumerated() {
            var brain = Brain(), s = Senses()
            s.pointer = CGPoint(x: 700, y: 400)
            for _ in 0..<240 { _ = brain.step(s, dt: 1 / 120) }
            for n in 0..<(cols * 30) {
                let far = pace * Double(n) / 120 / 2.0.squareRoot()
                s.pointer = CGPoint(x: (700 + way.x * far).rounded(), y: (400 + way.y * far).rounded())
                let f = brain.step(s, dt: 1 / 120)
                guard n % 30 == 0 else { continue }
                c.saveGState()
                c.translateBy(x: (Double(n / 30) + 0.5) * cw, y: Double(c.height) - Double(row + 1) * ch + 40 * scale)
                c.scaleBy(x: scale, y: scale)
                Painter.draw(f.pose, coat: .all[0], clock: 1, in: c, cell: 1.2)
                c.restoreGState()
            }
        }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }

    /// She stands, then the pointer crosses to her other side: every `every`th frame of the turn.
    static func turning(scale: Double = 1.7, count: Int = 28, every: Int = 2) -> Data {
        var brain = Brain(), s = Senses()
        s.pointer = CGPoint(x: 700, y: 400)
        for _ in 0..<30 { _ = brain.step(s, dt: 1 / 60) }
        s.pointer.x = 860
        let b = Painter.bounds, cw = b.width * scale * 0.8, ch = b.height * scale * 0.8, cols = 7
        let rows = (count + cols - 1) / cols
        let c = CGContext(data: nil, width: Int(cw) * cols, height: Int(ch) * rows, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(hex(0xE9E9E9)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        for i in 0..<count {
            var f = Frame()
            for _ in 0..<every { f = brain.step(s, dt: 1 / 60) }
            c.saveGState()
            c.translateBy(x: (Double(i % cols) + 0.5) * cw, y: Double(c.height) - Double(i / cols + 1) * ch + 16 * scale)
            c.scaleBy(x: scale, y: scale)
            Painter.draw(f.pose, coat: .all[0], clock: 1, in: c, cell: 1.2)
            c.restoreGState()
        }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }
}
