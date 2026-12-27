import XCTest
@testable import CatKit

final class BrainTests: XCTestCase {
    private var brain = Brain()
    private var senses = Senses()
    private let dt = 1.0 / 60

    override func setUp() {
        brain = Brain()
        senses = Senses()
        senses.pointer = CGPoint(x: 700, y: 400)
        run(0.5)
    }

    @discardableResult
    private func run(_ seconds: Double, _ change: (inout Senses, Double) -> Void = { _, _ in }) -> [Frame] {
        var frames: [Frame] = []
        for i in 0..<Int(seconds / dt) {
            change(&senses, Double(i) * dt)
            frames.append(brain.step(senses, dt: dt))
            senses.left = 0; senses.right = 0; senses.middle = 0
            senses.scroll = 0; senses.volumeChanged = false
        }
        return frames
    }

    private func shake(_ speed: Double) -> [Frame] {
        run(1.2) { s, t in
            // A triangle wave 120 points wide.
            let u = (t * speed / 120).truncatingRemainder(dividingBy: 2)
            s.pointer.x = 700 + 120 * (u < 1 ? u : 2 - u)
        }
    }

    func testArrivesBesideThePointerAndFacesIt() {
        senses.pointer = CGPoint(x: 1000, y: 300)
        let f = run(2).last!
        XCTAssertEqual(f.at.x, 1000 - 34 * 0.62, accuracy: 1)
        XCTAssertLessThan(cos(f.pose.turn), -0.99, "she came from the left, so she faces right")
        XCTAssertEqual(f.motion, .sit)
    }

    func testRunsFarAndWalksNear() {
        XCTAssertTrue(run(0.6) { s, t in if t == 0 { s.pointer.x += 700 } }.contains { $0.motion == .run })
        run(0.6)
        let near = run(1) { s, _ in s.pointer.x += 1 }
        XCTAssertTrue(near.contains { $0.motion == .walk })
        XCTAssertFalse(near.contains { $0.motion == .run })
    }

    func testEachButtonAlwaysMovesHerSamePaw() {
        XCTAssertEqual(run(0.1) { s, t in if t == 0 { s.left = 1 } }.last!.motion, .pawLeft)
        run(1)
        XCTAssertEqual(run(0.1) { s, t in if t == 0 { s.right = 1 } }.last!.motion, .pawRight)
        run(1)
        XCTAssertEqual(run(0.1) { s, t in if t == 0 { s.middle = 1 } }.last!.motion, .pawBoth)
        // Hers, not the screen's: turning round changes nothing.
        senses.pointer.x = 1000
        run(2)
        XCTAssertEqual(run(0.1) { s, t in if t == 0 { s.left = 1 } }.last!.motion, .pawLeft)
    }

    /// How close the pads of the paws she is hitting with come to the pointer, in points.
    private func miss(_ frames: [Frame], paws: [Int]) -> Double {
        frames.flatMap { f in paws.map { i in
            let foot = f.pose.bones[5 + i], scale = self.brain.scale
            let pad = Vec(foot.b.x + f.pose.shift, foot.b.y * f.pose.squash + f.pose.lift - foot.rb - Painter.edge)
            return hypot(f.at.x + pad.x * scale - self.senses.pointer.x, f.at.y + pad.y * scale - self.senses.pointer.y)
        } }.min()!
    }

    func testHerPawLandsOnThePointer() {
        for size in [0.31, 0.62, 1.86] {
            for (name, start, flick) in [
                ("beside her", CGPoint(x: 700, y: 400), CGVector.zero),
                ("after moving left", CGPoint(x: 700, y: 400), CGVector(dx: -12, dy: 0)),
                ("after moving right", CGPoint(x: 700, y: 400), CGVector(dx: 12, dy: 0)),
                ("after moving down", CGPoint(x: 700, y: 600), CGVector(dx: 0, dy: -12)),
                ("after moving up", CGPoint(x: 700, y: 300), CGVector(dx: 0, dy: 12)),
                ("after a diagonal", CGPoint(x: 700, y: 400), CGVector(dx: 9, dy: -9)),
                ("in the menu bar", CGPoint(x: 700, y: 888), CGVector.zero),
                ("at the very top", CGPoint(x: 700, y: 899), CGVector.zero),
                ("at the bottom", CGPoint(x: 700, y: 3), CGVector.zero),
                ("at the left edge", CGPoint(x: 2, y: 400), CGVector.zero),
                ("at the right edge", CGPoint(x: 1438, y: 400), CGVector.zero),
            ] {
                for button in 0..<3 {
                    brain = Brain(); brain.scale = size
                    senses = Senses(); senses.pointer = start
                    run(1.5)
                    if flick != .zero { run(0.35) { s, _ in s.pointer.x += flick.dx; s.pointer.y += flick.dy } }
                    let hit = run(0.3) { s, t in
                        if t == 0 { s.left = button == 0 ? 1 : 0; s.right = button == 1 ? 1 : 0; s.middle = button == 2 ? 1 : 0 }
                    }
                    let paws = hit[0].motion == .pawBoth ? [0, 1] : hit[0].motion == .pawLeft ? [1] : [0]
                    XCTAssertLessThan(miss(hit, paws: paws), button == 2 ? 5 * size : 2, "\(name), button \(button), size \(size)")
                    if flick == .zero {
                        XCTAssertLessThan(miss(Array(hit.prefix(Int((0.2 / dt).rounded()) + 1)), paws: paws), button == 2 ? 5 * size : 2, "\(name): late")
                    }
                    for f in hit {
                        let box = Silhouette.path(f.pose.bones, cell: 1.7).boundingBoxOfPath.offsetBy(dx: 0, dy: f.pose.lift).insetBy(dx: -3.1, dy: -3.1)
                        XCTAssertTrue(Painter.window.contains(box), "\(name): \(box)")
                    }
                }
            }
        }
    }

    func testSmacksFromEveryHeadingWithoutTurningFirst() {
        for i in stride(from: 0.0, to: 16, by: 0.5) {
            for (pace, button) in [(150.0, 0), (150, 1), (700, 0), (700, 2)] {
                setUp()
                senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
                travel(i, pace: pace, for: 1.8)
                let before = travel(i, pace: pace, for: 0.02).last!.pose.turn, a = i * .pi / 8
                let hit = run(0.24) { s, t in
                    if t == 0 { s.left = button == 0 ? 1 : 0; s.right = button == 1 ? 1 : 0; s.middle = button == 2 ? 1 : 0 }
                    s.pointer.x -= cos(a) * pace * self.dt; s.pointer.y -= sin(a) * pace * self.dt
                }
                for f in hit { XCTAssertLessThan(apart(f.pose.turn, before), 0.25, "\(i) at \(pace): turned to hit") }
                let paws = hit[0].motion == .pawBoth ? [0, 1] : hit[0].motion == .pawLeft ? [1] : [0]
                // The pointer is still moving, so compare with where it was in that frame.
                var best = Double.infinity
                for (n, f) in hit.enumerated() {
                    let left = Double(hit.count - 1 - n) * pace * dt
                    let p = CGPoint(x: senses.pointer.x + cos(a) * left, y: senses.pointer.y + sin(a) * left)
                    for paw in paws {
                        let foot = f.pose.bones[5 + paw]
                        best = min(best, hypot(f.at.x + (foot.b.x + f.pose.shift) * brain.scale - p.x,
                                               f.at.y + (foot.b.y * f.pose.squash + f.pose.lift - foot.rb - Painter.edge) * brain.scale - p.y))
                    }
                }
                XCTAssertLessThan(best, 4, "\(i) at \(pace), button \(button)")
            }
        }
    }

    func testEveryRapidClickIsSeenToLand() {
        // From as fast as a finger goes to a leisurely double click, at both kinds of display.
        for rate in [60.0, 120] {
            for gap in [0.067, 0.083, 0.1, 0.125, 0.16, 0.2, 0.3] {
                for button in 0..<2 {
                    setUp()
                    let paw = button == 0 ? 1 : 0, every = Int((gap * rate).rounded()), clicks = 12
                    var landed = 0, up = false, last = 0
                    for n in 0..<(every * clicks + Int(0.6 * rate)) {
                        let click = n % every == 0 && n / every < clicks
                        senses.left = click && button == 0 ? 1 : 0; senses.right = click && button == 1 ? 1 : 0
                        let off = miss([brain.step(senses, dt: 1 / rate)], paws: [paw]) / brain.scale
                        if off > 18 { up = true } else if off < 3, up { up = false; landed += 1; last = n }
                    }
                    XCTAssertEqual(landed, clicks, "\(gap) s apart at \(rate) Hz: hits for \(clicks) clicks")
                    XCTAssertLessThan(Double(last - every * (clicks - 1)) / rate, 0.3, "\(gap) s apart at \(rate) Hz: still hitting long after")
                }
            }
        }
    }

    func testASmackIsPlainFromEverySideAndSoonOver() {
        for i in 0..<16 {
            for button in 0..<3 {
                setUp()
                senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
                travel(Double(i), pace: 700, for: 0.6)
                run(0.7)
                let before = seen(brain.step(senses, dt: dt).pose)
                let f = run(0.5) { s, t in
                    if t == 0 { s.left = button == 0 ? 1 : 0; s.right = button == 1 ? 1 : 0; s.middle = button == 2 ? 1 : 0 }
                }
                let moved = f.map { zip(before, seen($0.pose)).map { a, b in let d = b - a; return (d * d).sum().squareRoot() }.max()! }
                XCTAssertGreaterThan(moved[0], 0.5, "heading \(i), button \(button): not under way at once")
                XCTAssertGreaterThan(moved[3], 18, "heading \(i), button \(button): slow to start")
                // Seen to swing: the arm takes a good few frames to get out, never just one or two.
                let out = moved.prefix(6).max()!, half = moved.firstIndex { $0 > out * 0.9 }!
                XCTAssertGreaterThanOrEqual(half, 2, "heading \(i), button \(button): too quick to see")
                let lands = f.firstIndex { $0.pose.smack > 0.5 } ?? 0
                XCTAssertTrue((8...12).contains(lands), "heading \(i), button \(button): lands in frame \(lands)")
                let last = f.lastIndex { $0.striking } ?? 0
                XCTAssertLessThan(Double(last + 1) * dt, 0.46, "heading \(i), button \(button): dawdles")
            }
        }
    }

    func testSmacksWhateverElseSheIsDoing() {
        for m in Motion.allCases where !m.swats {
            setUp()
            brain.perform(m)
            run(0.3)
            XCTAssertTrue(run(0.02) { s, t in if t == 0 { s.left = 1 } }[0].striking, "\(m): ignores a click")
        }
        setUp()
        XCTAssertEqual(run(0.02) { s, t in if t == 0 { s.left = 1; s.right = 1 } }[0].motion, .pawBoth)
    }

    /// Where the pad of her front paw `i` is from between her feet, in cat units, rolling or not.
    private func pad(_ p: Pose, _ i: Int) -> Vec {
        let f = p.bones[5 + i], c = cos(p.spin), s = sin(p.spin), y = f.b.y - 22
        return Vec(f.b.x * c - y * s + p.shift, (f.b.x * s + y * c + 22) * p.squash + p.lift - f.rb - Painter.edge)
    }

    func testHitsAtOnceInTheMiddleOfAnything() {
        func to(_ x: Double, _ y: Double = 0) -> CGPoint { CGPoint(x: 700 + x, y: 450 + y) }
        let scenes: [(String, ClosedRange<Double>, Motion?, (inout Senses, Double) -> Void)] = [
            ("creeping", 0.8...1.2, nil, { s, t in s.pointer = to(25 * t) }),
            ("walking", 0.6...1.1, nil, { s, t in s.pointer = to(130 * t) }),
            ("running", 0.5...0.9, nil, { s, t in s.pointer = to(600 * t) }),
            ("running up", 0.5...0.9, nil, { s, t in s.pointer = to(0, 600 * t) }),
            ("running down", 0.5...0.9, nil, { s, t in s.pointer = to(0, -600 * t) }),
            ("running on a slant", 0.5...0.9, nil, { s, t in s.pointer = to(900 * t, 370 * t) }),
            ("racing", 0.4...0.8, nil, { s, t in s.pointer = to(1600 * t) }),
            ("leaping", 0.25...0.55, nil, { s, t in s.pointer = to(3500 * t) }),
            ("stopping", 0.4...0.7, nil, { s, t in s.pointer = to(1100 * min(t, 0.4)) }),
            ("skidding", 0.3...0.6, nil, { s, t in s.pointer = to(3500 * min(t, 0.3)) }),
            ("turning", 0.5...0.8, nil, { s, t in s.pointer = to(500 * (t < 0.5 ? t : 1 - t)) }),
            ("whipping round", 0.3...0.55, nil, { s, t in s.pointer = to(1800 * (t < 0.3 ? t : 0.6 - t)) }),
            ("backing up", 0.65...0.95, nil, { s, t in s.pointer = to(t < 0.6 ? 150 * t : 90 - 110 * (t - 0.6)) }),
            ("rolling", 0.15...0.5, nil, { s, _ in s.scroll = 9 }),
            ("meowing", 0.2...1, .meow, { _, _ in }), ("purring", 0.2...2, .purr, { _, _ in }),
            ("reeling", 0.2...3, .dizzy, { _, _ in }), ("stretching", 0.2...2, .stretch, { _, _ in }),
        ]
        for rate in [60.0, 120] {
            for (name, when, asked, hand) in scenes {
                for k in 0..<8 {
                    let from = Int(lerp(when.lowerBound, when.upperBound, Double(k) / 7) * rate)
                    setUp()
                    senses.screen = CGRect(x: -90000, y: -90000, width: 180000, height: 180000)
                    if let asked { brain.perform(asked) }
                    var landed: Double?
                    for n in 0..<(from + Int(0.2 * rate)) {
                        hand(&senses, Double(n) / rate)
                        // An ordinary click: a tenth of a second with the button down.
                        senses.left = n == from ? 1 : 0
                        senses.held = n >= from && Double(n - from) / rate < 0.1
                        let f = brain.step(senses, dt: 1 / rate), what = "\(name) at \(rate) Hz, try \(k), frame \(n - from)"
                        guard n >= from else { continue }
                        XCTAssertNil(f.yarn, "\(what): takes a click for a drag")
                        let off = pad(f.pose, 1) - Vec(senses.pointer.x - f.at.x, senses.pointer.y - f.at.y) / brain.scale
                        if landed == nil, f.pose.smack > 0.5, (off * off).sum().squareRoot() < 8 { landed = Double(n - from) / rate }
                    }
                    let quick = ["running", "running up", "running down", "running on a slant", "racing", "leaping"].contains(name)
                    XCTAssertLessThan(landed ?? 9, quick ? 0.085 : 0.16, "\(name) at \(rate) Hz, try \(k): paw is late on the dot")
                }
            }
        }
    }

    func testGoesBackToHerPlaceAfterEveryClick() {
        for i in 0..<16 {
            setUp()
            senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
            travel(Double(i), pace: 400, for: 0.6)
            let from = run(0.7).last!.at
            // Down on the dot with all of her, but never a step further than that, nor away from it.
            for f in run(0.6, { s, t in s.left = Int((t / self.dt).rounded()) % 8 == 0 ? 1 : 0 }) {
                XCTAssertLessThan(hypot(f.at.x - from.x, f.at.y - from.y), 40 * brain.scale, "heading \(i): leaps about while clicking")
            }
            let after = run(0.4) { s, _ in s.left = 0 }.last!.at
            XCTAssertLessThan(hypot(after.x - from.x, after.y - from.y), 2.5, "heading \(i): does not go back to her place")
        }
    }

    func testHitsWithAShortArmAndNeverHidesTheDot() {
        for i in 0..<16 {
            for pace in [150.0, 700, 1600] {
                for button in 0..<3 {
                    setUp()
                    senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
                    travel(Double(i), pace: pace, for: 0.6)
                    run(0.5)
                    let f = run(button == 2 ? 0.21 : 0.18) { s, t in
                        if t == 0 { s.left = button == 0 ? 1 : 0; s.right = button == 1 ? 1 : 0; s.middle = button == 2 ? 1 : 0 }
                    }.last!
                    for paw in button == 0 ? [1] : button == 1 ? [0] : [0, 1] {
                        let arm = f.pose.bones[5 + paw].b - f.pose.shoulder(paw), up = max(0, -sin(f.pose.turn))
                        XCTAssertLessThan((arm * arm).sum().squareRoot(), 42 + 38 * up, "heading \(i) at \(pace), button \(button): arm like a stick")
                    }
                    let dot = CGPoint(x: (senses.pointer.x - f.at.x) / brain.scale, y: (senses.pointer.y - f.at.y) / brain.scale)
                    let head = f.pose.bones[1].b
                    XCTAssertGreaterThan(hypot(dot.x - head.x, dot.y - head.y), 14, "heading \(i) at \(pace), button \(button): her head is on the dot")
                }
            }
        }
    }

    func testAHitOnTheRunIsNotTakenForAStride() {
        for i in stride(from: 0, to: 16, by: 2) {
            for k in 0..<8 {
                setUp()
                senses.screen = CGRect(x: -90000, y: -90000, width: 180000, height: 180000)
                let a = Double(i) * .pi / 8, from = 30 + k
                var other = brain
                for n in 0..<(from + 3) {
                    senses.pointer.x += cos(a) * 700 * dt; senses.pointer.y += sin(a) * 700 * dt
                    senses.left = 0
                    let plain = other.step(senses, dt: dt).pose
                    senses.left = n == from ? 1 : 0
                    let hit = brain.step(senses, dt: dt).pose
                    // Against her own body, so that merely getting ahead does not count.
                    let d = (hit.bones[6].b - hit.bones[0].a) - (plain.bones[6].b - plain.bones[0].a), far = (d * d).sum().squareRoot()
                    if n == from { XCTAssertGreaterThan(far, 6, "heading \(i), try \(k): nothing to see in the first frame") }
                    if n == from + 2 { XCTAssertGreaterThan(far, 16, "heading \(i), try \(k): looks like a stride") }
                }
            }
        }
    }

    func testKeepsUpWhileSheHits() {
        for pace in [150.0, 600, 1600, 3500] {
            for i in stride(from: 0, to: 16, by: 2) {
                func gap(_ click: Bool) -> Double {
                    setUp()
                    senses.screen = CGRect(x: -90000, y: -90000, width: 180000, height: 180000)
                    let a = Double(i) * .pi / 8
                    var worst = 0.0
                    for n in 0..<60 {
                        senses.pointer.x += cos(a) * pace * dt; senses.pointer.y += sin(a) * pace * dt
                        senses.left = click && n == 30 ? 1 : 0
                        let f = brain.step(senses, dt: dt)
                        if n >= 30 { worst = max(worst, hypot(senses.pointer.x - f.at.x, senses.pointer.y - f.at.y)) }
                    }
                    return worst
                }
                XCTAssertLessThan(gap(true), gap(false) + 6, "heading \(i) at \(pace): falls behind to hit")
            }
        }
    }

    func testKeepsHerAngleWhileClicking() {
        for i in stride(from: 1.0, to: 16, by: 1) where i != 8 {
            setUp()
            senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
            travel(i, pace: 400, for: 1.2)
            let angle = i * .pi / 8
            // Five seconds of a click every half second on one spot, with a hand that shakes a little.
            for n in 0..<10 {
                for f in run(0.5, { s, t in if t == 0 { s.left = 1; s.pointer.x += n % 2 == 0 ? 1 : -1 } }) {
                    XCTAssertLessThan(apart(lie(f.pose), angle), 0.25, "\(i): turned away while clicking")
                }
            }
            XCTAssertGreaterThan(abs(cos(run(2.5).last!.pose.turn)), 0.99, "\(i): never settled")
        }
    }

    func testFastMovesStartAtOnce() {
        // Flicked back the way she came, she must be off within a few frames and keep up.
        for (out, home) in [(0.0, 8.0), (8, 0), (4, 12), (2, 10)] {
            setUp()
            senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
            travel(out, pace: 400, for: 1)
            let from = run(0.3).last!.at, chase = travel(home, pace: 1500, for: 0.3)
            func gone(_ t: Double) -> Double { let p = chase[Int(t / dt)].at; return hypot(p.x - from.x, p.y - from.y) }
            // Going up or down it has all of her to pass first.
            XCTAssertGreaterThan(gone(0.1), out == 4 ? 30 : 45, "\(out) → \(home): slow off the mark")
            XCTAssertGreaterThan(gone(0.28), out == 4 ? 240 : 270, "\(out) → \(home): left behind")
        }
    }

    /// Strokes of a hand: each eases in and out, some long and quick, some short and slow, some
    /// straight back again, with a pause now and then.
    private func strokes(seed: UInt64, count: Int, _ each: (Frame, CGPoint) -> Void) {
        var n = seed
        func dice() -> Double { n = n &* 6364136223846793005 &+ 1442695040888963407; return Double(n >> 33) / Double(1 << 31) }
        senses.screen = CGRect(x: -90000, y: -90000, width: 180000, height: 180000)
        var way = 0.0
        for _ in 0..<count {
            way = dice() < 0.35 ? way + .pi + dice() * 0.4 : dice() * 2 * .pi
            let far = 15 * pow(50, dice()), time = 0.15 + dice() * 0.5, from = senses.pointer
            let frames = Int(time * 120)
            for i in 1...frames {
                let u = Double(i) / Double(frames), e = u * u * u * (10 - 15 * u + 6 * u * u)
                senses.pointer = CGPoint(x: (from.x + cos(way) * far * e).rounded(), y: (from.y + sin(way) * far * e).rounded())
                each(brain.step(senses, dt: 1 / 120), senses.pointer)
            }
            if dice() < 0.4 { for _ in 0..<Int(dice() * 200) { each(brain.step(senses, dt: 1 / 120), senses.pointer) } }
        }
    }

    func testHerPlaceBehindThePointerIsClearOfHerFromEverySide() {
        for n in 0..<64 {
            let turn = Double(n) * .pi / 32, dot = Brain.ahead(turn)
            for g in 0..<8 {
                var d = Drive(); d.gait = Double(g) * .pi / 4
                var p = Pose.at(.walk, t: 1, clock: 1, drive: d); p.turn = turn
                let body = Silhouette.path(p.bones, cell: 1.7)
                // The dot is about 5 across the middle to its edge.
                for k in 0..<12 {
                    let a = Double(k) * .pi / 6
                    XCTAssertFalse(body.contains(CGPoint(x: dot.x + 5 * cos(a), y: dot.y + 5 * sin(a))), "turned \(turn)")
                }
            }
        }
    }

    /// How far the pointer is in front of her feet along the way her nose points, in cat units.
    private func ahead(_ f: Frame) -> Double {
        let dot = Vec(senses.pointer.x - f.at.x, senses.pointer.y - f.at.y) / brain.scale
        let nose = Vec(-cos(f.pose.turn), -sin(f.pose.turn) * Pose.slope)
        return (dot * nose).sum() / (nose * nose).sum().squareRoot()
    }

    func testThePointerIsInFrontOfHerWhereverSheIsGoing() {
        for i in 0..<16 { for pace in [60.0, 250, 900] {
            setUp()
            senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
            travel(Double(i), pace: pace, for: 1)
            // On the way, stopping, and at rest.
            for f in travel(Double(i), pace: pace, for: 0.5) + run(2.5) {
                XCTAssertGreaterThan(ahead(f), 8, "heading \(i) at \(pace)")
            }
        } }
    }

    func testAfterAnyMovementThePointerEndsUpInFrontOfHer() {
        for seed in 1...40 {
            setUp()
            strokes(seed: UInt64(seed), count: 6) { _, _ in }
            let f = run(2.5).last!
            XCTAssertGreaterThan(ahead(f), 20, "seed \(seed)")
            XCTAssertGreaterThan(abs(cos(f.pose.turn)), 0.99, "seed \(seed)")
        }
    }

    /// Two strokes of a hand, `out` and `home` as sixteenths of a turn, `time` seconds each. For
    /// the second: how far she goes against it, how far to the side of it, the most her speed
    /// changes in a frame, and how fast she turns.
    private func doubling(_ out: Double, _ home: Double, _ time: Double) -> (against: Double, aside: Double, jolt: Double, twist: Double) {
        setUp()
        senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
        let start = Vec(senses.pointer.x, senses.pointer.y)
        func way(_ i: Double) -> Vec { Vec(-cos(i * .pi / 8), -sin(i * .pi / 8)) }
        func eased(_ t: Double) -> Double { let u = clamp01(t / time); return 260 * u * u * u * (10 - 15 * u + 6 * u * u) }
        var last: Frame?, was = Vec(0, 0), jolt = 0.0, twist = 0.0, against = 0.0, aside = 0.0
        var from: Vec?
        for n in 0..<Int((2 * time + 0.8) * 120) {
            let t = Double(n) / 120, p = start + way(out) * eased(t) + way(home) * eased(t - time)
            senses.pointer = CGPoint(x: p.x, y: p.y)
            let f = brain.step(senses, dt: 1 / 120), here = Vec(f.at.x, f.at.y)
            if let l = last {
                let v = (here - Vec(l.at.x, l.at.y)) * 120, d = v - was
                was = v
                if t > time * 0.8 {
                    jolt = max(jolt, (d * d).sum().squareRoot())
                    twist = max(twist, abs(remainder(f.pose.turn - l.pose.turn, 2 * .pi)) * 120)
                }
            }
            // By now the pointer is clearly on its way back.
            if t > time * 1.35 {
                let from0 = from ?? here; from = from0
                let gone = here - from0, w = way(home)
                against = max(against, -(gone * w).sum())
                aside = max(aside, abs(gone.x * w.y - gone.y * w.x))
            }
            last = f
        }
        return (against, aside, jolt, twist)
    }

    func testDoublingBackSheTurnsOnTheSpotAndFollows() {
        // Up and down, side to side, diagonals, slow and fast.
        for (out, home) in [(12.0, 4.0), (4, 12), (8, 0), (0, 8), (10, 2), (2, 10), (14, 6), (6, 14)] {
            for time in [0.25, 0.45, 0.9] {
                let hand = 260 / time * 1.875, d = doubling(out, home, time), name = "\(out) → \(home) in \(time)"
                XCTAssertLessThan(d.against, 6, "\(name): she goes the other way")
                // On a slant her place in line is a little to one side, and she drifts into it.
                XCTAssertLessThan(d.aside, [2, 6, 10, 14].contains(out) ? 38 : 6, "\(name): she swings round the pointer")
                XCTAssertLessThan(d.jolt, 45 + 0.15 * hand, "\(name): she jerks")
                XCTAssertLessThan(d.twist, 17.5, "\(name): too quick to see her turn")
            }
        }
    }

    func testTurningNeverMovesHer() {
        // A stroke that doubles back a little way and stops: she may take a step or two, no more.
        for (out, home) in [(12.0, 4.0), (4, 12), (8, 0), (0, 8)] {
            setUp()
            senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
            travel(out, pace: 500, for: 0.6)
            let from = run(0.3).last!.at
            let far = (travel(home, pace: 300, for: 0.1) + run(2.5)).map { hypot($0.at.x - from.x, $0.at.y - from.y) }.max()!
            XCTAssertLessThan(far, 75, "\(out) → \(home)")
        }
    }

    func testRunsAsSoonAsTheHandDoesAndStaysClose() {
        for i in stride(from: 0.0, to: 16, by: 2) {
            for (pace, room) in [(350.0, 32.0), (500, 36), (800, 40), (1500, 52), (3000, 65)] {
                setUp()
                senses.screen = CGRect(x: -90000, y: -90000, width: 180000, height: 180000)
                travel(i, pace: 120, for: 0.8)
                let f = travel(i, pace: pace, for: 0.8), name = "heading \(i) at \(pace)"
                XCTAssertLessThan(Double(f.firstIndex { $0.motion == .run } ?? 999) * dt, 0.12, "\(name): still walking")
                // How much further off than when she stands still.
                let place = Brain.ahead(f.last!.pose.turn) * brain.scale
                XCTAssertLessThan(hypot(senses.pointer.x - f.last!.at.x - place.x, senses.pointer.y - f.last!.at.y - place.y), room, "\(name): left behind")
            }
        }
    }

    func testThrownAcrossTheScreenSheTurnsAndLeapsAndSkids() {
        for (way, far) in [(8.0, 1500.0), (0, 1500), (4, 800), (12, 800)] {
            setUp()
            senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
            let from = senses.pointer, a = way * .pi / 8
            let f = run(1) { s, t in
                let u = clamp01(t / 0.3), e = far * u * u * u * (10 - 15 * u + 6 * u * u)
                s.pointer = CGPoint(x: from.x - cos(a) * e, y: from.y - sin(a) * e)
            }
            // Facing the way she goes for well over half the way.
            let start = run(0).last?.at ?? f[0].at
            let turned = f.firstIndex { apart(lie($0.pose), a) < 0.5 }!
            XCTAssertLessThan(hypot(f[turned].at.x - start.x, f[turned].at.y - start.y), far * 0.4, "\(way): slides along unturned")
            XCTAssertGreaterThan(f.map(\.pose.lift).max()!, 5, "\(way): never leaves the ground")
            // Braced while she is still sliding, then up again.
            let brakes = f.firstIndex { $0.pose.tilt < -0.08 } ?? f.count - 1, end = f.last!.at
            XCTAssertGreaterThan(hypot(f[brakes].at.x - end.x, f[brakes].at.y - end.y), 8, "\(way): brakes after she has stopped")
            XCTAssertTrue(f.contains { $0.pose.tilt < -0.1 }, "\(way): never brakes")
            XCTAssertGreaterThan(f.last!.pose.tilt, -0.05, "\(way): stuck braking")
        }
    }

    func testKeepsSittingToSmack() {
        let sitting = run(2.5).last!
        XCTAssertEqual(sitting.motion, .sit)
        for f in run(0.6, { s, t in if t == 0 { s.left = 1 } }) {
            XCTAssertLessThan(abs(f.pose.hip.y - sitting.pose.hip.y), 6, "got up to hit")
        }
    }

    func testHurriedClicksNeverCut() {
        // A press part way through the last smack: the hit itself lands at once, and from there
        // on finer frames must mean smaller steps.
        func worst(_ dt: Double, _ gap: Double, _ second: Int) -> Double {
            var brain = Brain(), s = Senses(), last: [Vec]?, worst = 0.0
            s.pointer = CGPoint(x: 700, y: 400)
            for _ in 0..<60 { _ = brain.step(s, dt: 1 / 60) }
            for n in 0..<Int(0.5 / dt) {
                s.left = n == 0 ? 1 : 0; s.right = 0
                if n == Int(gap / dt) { if second == 0 { s.left = 1 } else { s.right = 1 } }
                let now = seen(brain.step(s, dt: dt).pose)
                if let l = last, s.left + s.right == 0 { for (a, b) in zip(l, now) { let d = b - a; worst = max(worst, (d * d).sum().squareRoot()) } }
                last = now
            }
            return worst
        }
        for gap in [0.02, 0.05, 0.12, 0.25] {
            for second in 0..<2 {
                let coarse = worst(1 / 480, gap, second), fine = worst(1 / 1920, gap, second)
                XCTAssertLessThan(fine, coarse * 0.5, "\(gap) s apart: \(coarse) → \(fine)")
            }
        }
    }

    func testDraggingBringsYarnAndLettingGoDropsIt() {
        let f = run(1) { s, t in
            if t == 0 { s.left = 1 }
            s.held = true
            s.pointer.x += 3
        }.last!
        XCTAssertEqual(f.motion, .drag)
        XCTAssertNotNil(f.yarn)
        senses.held = false
        let after = run(0.6)
        XCTAssertLessThan(after[6].yarn!.size, after[1].yarn!.size, "it shrinks away")
        XCTAssertNil(after.last!.yarn)
    }

    func testScrollRollsThenSettlesUpright() {
        XCTAssertEqual(run(0.3) { s, _ in s.scroll = 8 }.last!.motion, .roll)
        let f = run(2).last!
        XCTAssertNotEqual(f.motion, .roll)
        XCTAssertEqual(f.pose.spin, 0, accuracy: 0.01)
    }

    func testGentleShakePurrsAndHardShakeTopples() {
        XCTAssertTrue(shake(1200).contains { $0.motion == .purr })
        setUp()
        XCTAssertTrue(shake(4000).contains { $0.motion == .dizzy })
    }

    func testOrdinaryMovementIsNotAShake() {
        let f = run(3) { s, t in s.pointer.x = 700 + 300 * sin(t * 4) }
        XCTAssertFalse(f.contains { $0.motion == .purr || $0.motion == .dizzy })
    }

    func testFallsAsleepAndWakes() {
        let f = run(35)
        XCTAssertEqual(f.last!.motion, .sleep)
        XCTAssertTrue(f.contains { $0.motion == .stretch })
        XCTAssertTrue(f.contains { $0.motion == .bored })
        senses.pointer.x += 200
        XCTAssertNotEqual(run(0.1).last!.motion, .sleep)
    }

    func testMeowsAndLoads() {
        XCTAssertEqual(run(0.1) { s, t in s.volumeChanged = t == 0 }.last!.motion, .meow)
        senses.busy = true
        XCTAssertEqual(run(4).last!.motion, .loading)
    }

    func testStaysOnScreen() {
        for x in [0.0, 1439] {
            for y in [0.0, 899] {
                senses.pointer = CGPoint(x: x, y: y)
                let f = run(3).last!
                XCTAssertTrue(senses.screen.insetBy(dx: 15, dy: 0).contains(CGPoint(x: f.at.x, y: f.at.y + 1)), "\(x),\(y) → \(f.at)")
                XCTAssertLessThanOrEqual(f.at.y + 95 * 0.62, senses.screen.maxY)
            }
        }
    }

    /// Everything visible about a pose, as positions.
    private func seen(_ p: Pose) -> [Vec] {
        p.bones.flatMap { [$0.a, $0.b] }.map { Vec($0.x + p.shift, $0.y * p.squash + p.lift) }
            + [Vec(p.open * 10, p.dizzy * 10), Vec(p.mouth * 10, p.smile * 5), Vec(p.stars * 10, p.bubble * 10)]
    }

    private func largestStep(_ step: Double, from start: Double = 0, over seconds: Double, _ pose: (Double) -> Pose) -> Double {
        // Arrive at `start` at an ordinary frame rate; only what follows needs fine steps.
        for i in 0..<Int(start * 60) { _ = pose(Double(i) / 60) }
        var last = seen(pose(start)), worst = 0.0
        for i in 1...Int(seconds / step) {
            let now = seen(pose(start + Double(i) * step))
            for (a, b) in zip(last, now) { let d = b - a; worst = max(worst, (d * d).sum().squareRoot()) }
            last = now
        }
        return worst
    }

    /// Quartering the time step must shrink every movement with it. A cut stays the same size.
    private func assertSmooth(_ name: String, from start: Double = 0, over seconds: Double, _ pose: (Double) -> () -> (Double) -> Pose) {
        let coarse = largestStep(1 / 240, from: start, over: seconds, pose(1 / 240)()), fine = largestStep(1 / 960, from: start, over: seconds, pose(1 / 960)())
        XCTAssertLessThan(fine, max(0.4, coarse * 0.45), "\(name) cuts: \(coarse) → \(fine)")
    }

    func testNoMotionCuts() {
        for m in Motion.allCases {
            assertSmooth("\(m)", over: m.duration ?? 5) { _ in { { t in
                var d = Drive()
                d.gait = t * 8; d.roll = t * 5
                return Pose.at(m, t: t, clock: t, drive: d)
            } } }
        }
    }

    func testNoTransitionCuts() {
        // Interrupt everything with everything, part way through.
        for a in Motion.allCases {
            for b in Motion.allCases {
                for cutAt in [0.1, 0.2, 0.55, 1.2] {
                    assertSmooth("\(a) → \(b) at \(cutAt)", from: cutAt - 0.02, over: 0.1) { _ in {
                        var anim = Animator(), switched = false
                        anim.play(a, clock: 0, restart: true)
                        return { t in
                            if t >= cutAt, !switched { switched = true; anim.play(b, clock: t, restart: true) }
                            var d = Drive()
                            d.gait = t * 8
                            return anim.pose(clock: t, drive: d)
                        }
                    } }
                }
            }
        }
    }

    func testTurnsAroundThroughTheFrontWithoutCuttingOrPausing() {
        senses.pointer.x += 160
        let turns = run(0.8).map(\.pose.turn)
        XCTAssertEqual(turns.last!, .pi, accuracy: 0.05)
        XCTAssertGreaterThanOrEqual(turns.filter { $0 > 0.5 && $0 < .pi - 0.5 }.count, 6, "too fast to read as a turn")
        for (a, b) in zip(turns, turns.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b, a - 0.001)
            XCTAssertLessThan(b - a, 0.45)
        }
    }

    /// Moves the pointer steadily along heading `i` (0 left, 4 down, 8 right, 12 up).
    private func travel(_ i: Double, pace: Double, for seconds: Double) -> [Frame] {
        let a = i * .pi / 8
        return run(seconds) { s, _ in
            s.pointer.x -= cos(a) * pace * self.dt
            s.pointer.y -= sin(a) * pace * self.dt
        }
    }

    /// The line from her tail end to her head end on screen, as an angle like `Heading`'s.
    private func lie(_ p: Pose) -> Double {
        let d = p.seen(Vec(-20, 0)) - p.seen(Vec(20, 0))
        return atan2(-d.y, -d.x)
    }

    private func apart(_ a: Double, _ b: Double) -> Double { abs(remainder(a - b, 2 * .pi)) }

    func testFacesExactlyTheWaySheTravels() {
        for (pace, gait) in [(200.0, Motion.walk), (700, .run)] {
            var seenTurns: [Double] = []
            for i in stride(from: 0.0, to: 16, by: 0.25) {
                setUp()
                senses.screen = CGRect(x: -5000, y: -5000, width: 10000, height: 10000)
                // Long enough to back up, come all the way round, and settle on the line.
                let f = travel(i, pace: pace, for: 1.4).last!
                XCTAssertEqual(f.motion, gait, "heading \(i)")
                XCTAssertLessThan(apart(lie(f.pose), i * .pi / 8), 0.06, "heading \(i) at \(pace)")
                XCTAssertTrue(seenTurns.allSatisfy { apart($0, f.pose.turn) > 0.01 }, "heading \(i) looks like another")
                seenTurns.append(f.pose.turn)
            }
        }
    }

    func testShowsHerFaceComingAndHerBackLeaving() {
        senses.screen = CGRect(x: -5000, y: -5000, width: 10000, height: 10000)
        func eyes(_ p: Pose) -> Int { [-0.38, 0.38].filter { cos(p.yaw + $0) > 0.12 }.count }
        XCTAssertEqual(eyes(travel(4, pace: 300, for: 1).last!.pose), 2)
        XCTAssertEqual(eyes(travel(12, pace: 300, for: 1).last!.pose), 0)
    }

    func testReversesFromEveryHeading() {
        senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
        for i in stride(from: 0.0, to: 16, by: 0.5) {
            travel(i, pace: 400, for: 0.8)
            let back = (i + 8).truncatingRemainder(dividingBy: 16)
            XCTAssertLessThan(apart(lie(travel(back, pace: 400, for: 1).last!.pose), back * .pi / 8), 0.06, "\(i) → \(back)")
        }
    }

    func testStepsBackwardsBeforeTurningRound() {
        // She sits right of the pointer, facing left; it sets off to the right.
        senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
        let start = run(0.1).last!
        let f = travel(8, pace: 170, for: 1.2)
        let turned = f.firstIndex { cos($0.pose.turn) < 0.9 }!
        let back = Array(f[..<turned])
        XCTAssertGreaterThan(back.count, 14, "she turned at once")
        XCTAssertGreaterThan(back.last!.at.x, start.at.x + 12, "she must give ground")
        XCTAssertTrue(back.contains { $0.motion == .walk })
        XCTAssertFalse(back.contains { $0.motion == .run }, "nobody runs backwards")
        // A planted foot stays put on screen, or near enough, while she moves over it.
        var planted = 0, slid = 0.0
        for (a, b) in zip(back.dropFirst(6), back.dropFirst(7)) {
            for i in 0..<4 where a.pose.legs[i].foot.y < 5.01 && b.pose.legs[i].foot.y < 5.01 {
                planted += 1
                slid += abs((b.at.x - a.at.x) / 0.62 + b.pose.legs[i].foot.x - a.pose.legs[i].foot.x)
            }
        }
        XCTAssertGreaterThan(planted, 8)
        XCTAssertLessThan(slid / Double(planted), 1.6, "her feet skate")
        XCTAssertLessThan(cos(f.last!.pose.turn), -0.99)
    }

    func testSmallNudgeOnlyBacksHerUp() {
        let f = run(1) { s, t in if t < 0.12 { s.pointer.x += 2 } }
        XCTAssertGreaterThan(f.map { cos($0.pose.turn) }.min()!, 0.99)
    }

    func testReversingNeverJerks() {
        senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
        for (out, home) in [(0.0, 8.0), (8, 0), (4, 12), (2, 10)] {
            let before = travel(out, pace: 900, for: 0.7).suffix(2)
            var last = before.last!, pace = hypot(last.at.x - before.first!.at.x, last.at.y - before.first!.at.y)
            for f in travel(home, pace: 900, for: 1) {
                let now = hypot(f.at.x - last.at.x, f.at.y - last.at.y)
                // The pointer itself changes by 30 in one frame here; she must take several.
                XCTAssertLessThan(abs(now - pace), 10, "\(out) → \(home)")
                last = f; pace = now
            }
        }
    }

    func testATremblingHandDoesNotShow() {
        senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
        let turns = run(3) { s, t in
            let a = 2.5 * .pi / 8 + 0.03 * sin(t * 40)
            s.pointer.x -= cos(a) * 400 * self.dt; s.pointer.y -= sin(a) * 400 * self.dt
        }.dropFirst(60).map(\.pose.turn)
        XCTAssertLessThan(turns.max()! - turns.min()!, 0.02)
    }

    func testCirclingComesRoundSmoothlyAndStoppingSettlesSideOn() {
        var last: Double?
        // Two and a half circles: far enough to cross every heading and the full-turn seam.
        func circle(_ from: Double) -> (inout Senses, Double) -> Void {
            { s, t in s.pointer = CGPoint(x: 700 + 200 * cos((t + from) * 3.1), y: 450 + 200 * sin((t + from) * 3.1)) }
        }
        // It jumps to the circle first; that is not what is being looked at.
        run(0.4, circle(0))
        for f in run(5, circle(0.4)) {
            if let l = last { XCTAssertLessThan(apart(f.pose.turn, l), 0.45) }
            last = f.pose.turn
        }
        XCTAssertEqual(abs(cos(run(2).last!.pose.turn)), 1, accuracy: 0.001)
    }

    func testWalksProperlyHoweverSlowlyTheMouseMoves() {
        // A real mouse moves in whole pixels, and is looked at 120 times a second.
        for pace in [6.0, 12, 25, 50, 90] {
            for i in stride(from: 0.0, to: 16, by: 1) {
                var brain = Brain(), s = Senses()
                s.screen = CGRect(x: -5000, y: -5000, width: 10000, height: 10000)
                s.pointer = CGPoint(x: 700, y: 400)
                for _ in 0..<240 { _ = brain.step(s, dt: 1 / 120) }
                let a = i * .pi / 8
                var walking = 0, facing = 0, stepped = 0.0, total = 0
                var last: Frame?, twitch = 0.0
                for n in 0..<600 {
                    let far = pace * Double(n) / 120
                    s.pointer = CGPoint(x: (700 - cos(a) * far).rounded(), y: (400 - sin(a) * far).rounded())
                    let f = brain.step(s, dt: 1 / 120)
                    // Time to notice, back up and come round.
                    if n > 300 {
                        total += 1
                        if f.motion == .walk { walking += 1 }
                        if apart(lie(f.pose), a) < 0.35 { facing += 1 }
                        if let l = last { twitch = max(twitch, abs(f.pose.turn - l.pose.turn)) }
                        if let l = last { stepped += abs(f.pose.legs[1].foot.x - l.pose.legs[1].foot.x) }
                    }
                    last = f
                }
                XCTAssertEqual(walking, total, "heading \(i) at \(pace) points a second: sits")
                XCTAssertGreaterThan(Double(facing) / Double(total), 0.95, "heading \(i) at \(pace): faces elsewhere")
                XCTAssertLessThan(twitch, 0.02, "heading \(i) at \(pace): twitches")
                XCTAssertGreaterThan(stepped, 8, "heading \(i) at \(pace): feet still")
            }
        }
    }

    func testCurvesBendHerWithoutSteps() {
        senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
        // A slow, even curve must turn her a little on every frame: no sticking, no snapping.
        let turns = run(3) { s, t in
            let a = t * 0.9
            s.pointer.x -= cos(a) * 400 * self.dt; s.pointer.y -= sin(a) * 400 * self.dt
        }.dropFirst(40).map(\.pose.turn)
        for (a, b) in zip(turns, turns.dropFirst()) {
            XCTAssertGreaterThan(b - a, 0.004)
            XCTAssertLessThan(b - a, 0.04)
        }
    }

    func testRunsWithHerWholeBodyAtAnyOrdinarySpeedAndKeepsItUp() {
        for size in [0.31, 0.62, 1.86] {
            for pace in [260.0, 350, 500, 800] {
                setUp(); brain.scale = size
                senses.screen = CGRect(x: -90000, y: -90000, width: 180000, height: 180000)
                // Bigger cats run a little later, but nowhere near three times later.
                let pace = pace * (size / 0.62).squareRoot()
                // A real hand: a quarter faster and slower several times a second.
                let f = run(2) { s, t in s.pointer.x += pace * (1 + 0.25 * sin(t * 14)) * self.dt }.dropFirst(40)
                XCTAssertTrue(f.allSatisfy { $0.motion == .run }, "size \(size) at \(pace): drops out of her run")
                let hips = f.map { $0.pose.hip.y }, heads = f.map { $0.pose.head.y + $0.pose.lift }, lift = f.map(\.pose.lift)
                XCTAssertGreaterThan(hips.max()! - hips.min()!, 5, "size \(size) at \(pace): stiff back")
                XCTAssertGreaterThan(heads.max()! - heads.min()!, 8, "size \(size) at \(pace): stiff head")
                XCTAssertGreaterThan(lift.max()!, 5, "size \(size) at \(pace): never off the ground")
            }
        }
    }

    func testStoppingOutOfARunFoldsUpInsteadOfFreezingStretchedOut() {
        // The hand can stop at any point of her stride, going any way.
        for size in [0.31, 0.62, 1.86] {
            for way in stride(from: 0.0, to: 16, by: 2) {
                for pace in [400.0, 1100, 1800] {
                    var worst = 0.0
                    for k in 0..<8 {
                        setUp(); brain.scale = size
                        senses.screen = CGRect(x: -90000, y: -90000, width: 180000, height: 180000)
                        travel(way, pace: pace * (size / 0.62).squareRoot(), for: 0.35 + Double(k) * 0.035)
                        var last = brain.step(senses, dt: dt), frozen = 0.0
                        for f in run(0.8) {
                            let feet = f.pose.legs.map(\.foot.x), stretched = feet.max()! - feet.min()! > 62
                            let stirring = zip(f.pose.legs, last.pose.legs).map { abs($0.foot.x - $1.foot.x) / self.dt }.max()!
                            if stretched, stirring < 150 { frozen += dt }
                            last = f
                        }
                        worst = max(worst, frozen)
                        XCTAssertNotEqual(last.motion, .run)
                    }
                    XCTAssertLessThan(worst, 0.06, "size \(size) heading \(way) at \(pace): held in mid-bound")
                }
            }
        }
    }

    func testReversingShowsEveryAngleBetweenAndGallopsThroughThem() {
        for way in stride(from: 0.0, to: 16, by: 1) {
            setUp()
            senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
            travel(way, pace: 600, for: 0.6)
            let from = brain.step(senses, dt: dt).pose.turn
            let f = travel(way + 8, pace: 600, for: 0.6)
            let turning = f.filter { apart($0.pose.turn, from) > 0.3 && apart($0.pose.turn, from) < .pi - 0.3 }
            XCTAssertGreaterThanOrEqual(turning.count, Int(0.13 / dt), "heading \(way): too few angles between")
            XCTAssertGreaterThan(turning.map { $0.pose.hip.x - $0.pose.legs[2].foot.x }.map(abs).max()!, 12, "heading \(way): feet together while she turns")
        }
    }

    func testSpeedingUpGrowsOneGaitIntoAnother() {
        senses.screen = CGRect(x: -20000, y: -9000, width: 40000, height: 18000)
        // From nothing to a sprint and back: how far she stretches must follow without a jump.
        let f = run(5) { s, t in s.pointer.x -= 900 * sin(.pi * t / 5) * self.dt }
        XCTAssertTrue(f.contains { $0.motion == .run })
        var last: [Vec]?
        for p in f.map(\.pose) {
            let now = seen(p)
            if let l = last {
                for (a, b) in zip(l, now) { let d = b - a; XCTAssertLessThan((d * d).sum().squareRoot(), 12) }
            }
            last = now
        }
    }

    func testEveryHeadingFitsItsWindow() {
        for m in [Motion.stand, .walk, .run, .drag] {
            for i in 0..<16 {
                for g in 0..<8 {
                    var d = Drive()
                    d.gait = Double(g) * .pi / 4
                    var p = Pose.at(m, t: 1, clock: 1, drive: d)
                    p.turn = Heading.turn(Double(i) * .pi / 8)
                    // The white edge is 3.1 wide.
                    let box = Silhouette.path(p.bones, cell: 1.7).boundingBoxOfPath.offsetBy(dx: 0, dy: p.lift).insetBy(dx: -3.1, dy: -3.1)
                    XCTAssertTrue(Painter.bounds.contains(box), "\(m) heading \(i): \(box)")
                }
            }
        }
    }

    func testQuickBackAndForthStaysSmooth() {
        var last: Frame?
        for f in run(4, { s, t in s.pointer.x = 700 + 90 * sin(t * 5) }) {
            if let l = last {
                XCTAssertLessThan(abs(f.pose.turn - l.pose.turn), 0.45)
                XCTAssertLessThan(abs(f.at.x - l.at.x), 14)
            }
            last = f
        }
    }

    func testSilhouetteIsOneClosedShape() {
        for m in Motion.allCases {
            let path = Silhouette.path(Pose.at(m, t: 1.5, clock: 1.5).bones, cell: 1.7)
            var moves = 0, closes = 0
            path.applyWithBlock { e in
                if e.pointee.type == .moveToPoint { moves += 1 }
                if e.pointee.type == .closeSubpath { closes += 1 }
            }
            XCTAssertEqual(moves, closes, "\(m)")
            XCTAssertGreaterThan(moves, 0, "\(m)")
        }
    }
}
