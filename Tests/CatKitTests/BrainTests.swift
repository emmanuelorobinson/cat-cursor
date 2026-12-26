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
        for size in [0.4, 0.62, 1.1] {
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
                        XCTAssertLessThan(miss(Array(hit.prefix(1)), paws: paws), button == 2 ? 5 * size : 2, "\(name): late")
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
                let hit = run(0.2) { s, t in
                    if t == 0 { s.left = button == 0 ? 1 : 0; s.right = button == 1 ? 1 : 0; s.middle = button == 2 ? 1 : 0 }
                    s.pointer.x -= cos(a) * pace * self.dt; s.pointer.y -= sin(a) * pace * self.dt
                }
                for f in hit { XCTAssertLessThan(apart(f.pose.turn, before), 0.25, "\(i) at \(pace): turned to hit") }
                let paws = hit[0].motion == .pawBoth ? [0, 1] : hit[0].motion == .pawLeft ? [1] : [0]
                // The pointer is still moving, so compare with where it was in that frame.
                var best = Double.infinity
                for (n, f) in hit.prefix(5).enumerated() {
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
            XCTAssertGreaterThan(gone(0.1), 45, "\(out) → \(home): slow off the mark")
            XCTAssertGreaterThan(gone(0.28), 270, "\(out) → \(home): left behind")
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

    func testThePointerIsAlwaysInFrontOfHer() {
        var frames = 0, behind = 0, under = 0, worst = 0.0
        for seed in 1...6 {
            setUp()
            strokes(seed: UInt64(seed), count: 40) { f, p in
                frames += 1
                let dot = Vec(p.x - f.at.x, p.y - f.at.y) / brain.scale, turn = f.pose.turn
                // Which way her nose points on screen.
                let nose = Vec(-cos(turn), -sin(turn) * Pose.slope), length = (nose * nose).sum().squareRoot()
                let ahead = (dot * nose).sum() / length
                if ahead < 8 { behind += 1; worst = min(worst, ahead) }
                if frames % 4 == 0, Silhouette.path(f.pose.bones, cell: 3).contains(CGPoint(x: dot.x, y: dot.y - f.pose.lift)) { under += 4 }
            }
        }
        print("BEHIND \(behind) UNDER \(under) of \(frames), worst \(worst)")
        XCTAssertLessThan(Double(behind) / Double(frames), 0.002, "the pointer got behind her, by up to \(worst)")
        XCTAssertLessThan(Double(under) / Double(frames), 0.004, "she stood on the pointer")
    }

    /// Two strokes of a hand, `out` and `home` as sixteenths of a turn, `time` seconds each: her
    /// top speed, the most it changes in a frame, how fast she turns, and for how many frames
    /// the pointer was behind her nose.
    private func doubling(_ out: Double, _ home: Double, _ time: Double) -> (fastest: Double, jolt: Double, twist: Double, behind: Int) {
        setUp()
        senses.screen = CGRect(x: -9000, y: -9000, width: 18000, height: 18000)
        let start = Vec(senses.pointer.x, senses.pointer.y)
        func way(_ i: Double) -> Vec { Vec(-cos(i * .pi / 8), -sin(i * .pi / 8)) }
        func eased(_ t: Double) -> Double { let u = clamp01(t / time); return 260 * u * u * u * (10 - 15 * u + 6 * u * u) }
        var last: Frame?, was = Vec(0, 0), fastest = 0.0, jolt = 0.0, twist = 0.0, behind = 0
        for n in 0..<Int((2 * time + 1) * 120) {
            let t = Double(n) / 120, p = start + way(out) * eased(t) + way(home) * eased(t - time)
            senses.pointer = CGPoint(x: p.x, y: p.y)
            let f = brain.step(senses, dt: 1 / 120)
            if let l = last {
                let v = Vec(f.at.x - l.at.x, f.at.y - l.at.y) * 120, d = v - was
                was = v
                if t > time * 0.8 {
                    fastest = max(fastest, (v * v).sum().squareRoot())
                    jolt = max(jolt, (d * d).sum().squareRoot())
                    twist = max(twist, abs(remainder(f.pose.turn - l.pose.turn, 2 * .pi)) * 120)
                    let dot = (p - Vec(f.at.x, f.at.y)) / brain.scale, nose = Vec(-cos(f.pose.turn), -sin(f.pose.turn) * Pose.slope)
                    if (dot * nose).sum() < 0 { behind += 1 }
                }
            }
            last = f
        }
        return (fastest, jolt, twist, behind)
    }

    func testDoublingBackIsFluid() {
        // Up and down, side to side, diagonals and corners, slow and fast.
        for (out, home) in [(12.0, 4.0), (4, 12), (8, 0), (0, 8), (10, 2), (2, 10), (8, 4), (12, 0)] {
            for time in [0.25, 0.45, 0.9] {
                let hand = 260 / time * 1.875, d = doubling(out, home, time)
                XCTAssertLessThan(d.jolt, 40 + 0.15 * hand, "\(out) → \(home) in \(time): she hops")
                XCTAssertLessThan(d.fastest, 250 + 1.2 * hand, "\(out) → \(home) in \(time): she leaps")
                XCTAssertLessThan(d.twist, 20, "\(out) → \(home) in \(time): too quick to see her turn")
                XCTAssertLessThan(d.behind, 3, "\(out) → \(home) in \(time): the pointer got behind her")
            }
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
        // A press part way through the last smack: finer frames must mean smaller steps.
        func worst(_ dt: Double, _ gap: Double, _ second: Int) -> Double {
            var brain = Brain(), s = Senses(), last: [Vec]?, worst = 0.0
            s.pointer = CGPoint(x: 700, y: 400)
            for _ in 0..<60 { _ = brain.step(s, dt: 1 / 60) }
            for n in 0..<Int(0.5 / dt) {
                s.left = n == 0 ? 1 : 0; s.right = 0
                if n == Int(gap / dt) { if second == 0 { s.left = 1 } else { s.right = 1 } }
                let now = seen(brain.step(s, dt: dt).pose)
                if let l = last { for (a, b) in zip(l, now) { let d = b - a; worst = max(worst, (d * d).sum().squareRoot()) } }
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
        for f in run(5, { s, t in s.pointer = CGPoint(x: 700 + 200 * cos(t * 3.1), y: 450 + 200 * sin(t * 3.1)) }) {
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

    func testSpeedingUpGrowsOneGaitIntoAnother() {
        senses.screen = CGRect(x: -20000, y: -9000, width: 40000, height: 18000)
        // From nothing to a sprint and back: how far she stretches must follow without a jump.
        let f = run(5) { s, t in s.pointer.x -= 900 * sin(.pi * t / 5) * self.dt }
        XCTAssertTrue(f.contains { $0.motion == .run })
        var last: [Vec]?
        for p in f.map(\.pose) {
            let now = seen(p)
            if let l = last {
                for (a, b) in zip(l, now) { let d = b - a; XCTAssertLessThan((d * d).sum().squareRoot(), 9) }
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
