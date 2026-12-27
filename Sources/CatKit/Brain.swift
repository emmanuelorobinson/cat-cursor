import CoreGraphics
import Foundation

/// Everything she can sense in one frame. Points, seconds, y up.
public struct Senses {
    public var pointer = CGPoint.zero
    public var screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    public var held = false
    /// Presses since the last frame.
    public var left = 0, right = 0, middle = 0
    public var scroll = 0.0
    public var volumeChanged = false
    public var busy = false
    public init() {}
}

public struct Frame {
    public var pose = Pose()
    /// Where the floor between her feet is, in screen points.
    public var at = CGPoint.zero
    /// The ball of yarn, while there is one: how far it has rolled, which side she is on
    /// (−1...1, easing across as she turns), and how grown it is, 0...1.
    public var yarn: (turn: Double, side: Double, size: Double)?
    public var motion = Motion.sit
    /// Hitting the dot.
    public var striking: Bool { motion.swats }
    /// Asleep or just breathing: the host may draw less often.
    public var resting = false
    public init() {}
}

/// A critically damped spring: gets there quickly, never overshoots, and keeps its speed
/// when the goal moves.
struct Spring {
    var value: Double, speed = 0.0
    init(_ value: Double) { self.value = value }
    mutating func reach(_ goal: Double, _ stiffness: Double, _ dt: Double) {
        let x = value - goal, k = (speed + stiffness * x) * dt, e = exp(-stiffness * dt)
        value = goal + (x + k) * e
        speed = (speed - stiffness * k) * e
    }
    /// Undo whatever part of the last reach was faster than `limit`.
    mutating func hold(from old: Double, to limit: Double, _ dt: Double) {
        value = old + max(-limit * dt, min(limit * dt, value - old))
        speed = max(-limit, min(limit, speed))
    }
}

/// Which way she faces for a movement on screen. Any angle: there are no steps between.
enum Heading {
    /// The `Pose.turn` that lays her along a line on screen, given its angle from left, by way
    /// of down. Seen from above, a slanting path is steeper on the floor than it looks.
    static func turn(_ angle: Double) -> Double {
        let t = atan2(sin(angle) / Pose.slope, cos(angle))
        return t < -1e-9 ? t + 2 * .pi : max(0, t)
    }
    static func turn(along v: Vec) -> Double { turn(atan2(-v.y, -v.x)) }
}

/// Decides where she goes and what she does. Pure: no clock, no screen, no dice.
public struct Brain {
    /// Points per cat unit.
    public var scale = 0.62
    public var sleepAfter = 30.0

    private var clock = 0.0
    /// The length of this frame. A press is shown from the frame it arrives in, not the next.
    private var now = 0.0
    private var animator = Animator()
    private var drive = Drive()
    private var at: CGPoint?
    private var pointer = CGPoint.zero
    private var screen = CGRect.zero
    /// Radians, as `Pose.turn`: 0 faces left, π faces right.
    /// Her body follows her head round, and her tail follows her body.
    private var facing = Spring(0), head = Spring(0), tail = Spring(0)
    /// Where that is going, the way round already chosen.
    private var aim = 0.0
    /// The way she is travelling, smoothed, and when she last was.
    private var course: (way: Vec, at: Double)?
    /// How far from a walk to a run she is, and how long her steps are, 0...1.
    private var pace = Spring(0), step = Spring(0)
    private var x = Spring(0), y = Spring(0)
    /// Which way her feet go, −1 backwards to 1.
    private var tread = Spring(1)
    /// The pointer without the jitter of whole pixels: closer behind it the faster it goes.
    private var leadX = Spring(0), leadY = Spring(0)
    /// Taking a few steps backwards before turning round: since when, and whether she has
    /// already done it for this change of direction.
    private var backing: Double?
    private var backed = false
    private var recoil = Spring(0)
    /// How fast the pointer is going, points a second, over the last few frames.
    private var rush = 0.0
    /// How hard she is going: as fast as the pointer or as fast as herself, whichever is more.
    /// Her legs answer to this, so they are off as soon as your hand is.
    private var effort = 0.0
    /// The same, letting go slowly: a hand never moves evenly, and she shouldn't drop out of a
    /// run at every dip.
    private var vigour = 0.0
    /// The fastest she turns, radians a second: half way round in about a fifth of a second.
    static let quickest = 17.0
    /// How near she is to flat out, and the top of her speed just lately, for stopping from.
    private var dash = Spring(0), peak = 0.0
    private var skid: (at: Double, hard: Double)?
    /// How far she has come to a stop out of a run, and when she last had altogether.
    private var halt = Spring(0), haltedAt = -10.0
    /// When she last had something to do: until a while after, she stays at the angle she did it.
    private var busyAt = -10.0
    /// The far end of a short string tied to the pointer. The line it makes is the way the
    /// pointer is going, however slowly, without the jitter of whole-pixel steps.
    private var tow = CGPoint.zero
    /// The way she is being led, never turning on the spot.
    private var led = Vec(0, 0)
    /// Where the pointer was when it last clearly moved, and when that was.
    private var mark = CGPoint.zero
    private var markedAt = -10.0
    private var rollGoal = 0.0
    private var yarn = Spring(0)
    private var speed = 0.0
    private var idle = 0.0
    /// Hitting the dot, on top of everything else.
    private var smack = Smack(), struckAt = -10.0
    /// How much of her weight is behind it. On the move that comes on over a few frames, so she
    /// hits in her stride instead of falling out of it.
    private var weight = 0.0
    private var action: (motion: Motion, until: Double)?
    private var pressedAt = CGPoint.zero
    private var dragging = false
    private var yarnTurn = 0.0
    private var scrolledAt = -10.0
    private var stretched = false
    private var shake = Shake()

    public init() {}

    /// Ask for a motion directly, as the settings window does.
    public mutating func perform(_ m: Motion) { if m.swats { strike(m) } else { act(m, for: m.duration ?? 3) } }

    private mutating func strike(_ m: Motion) {
        if action?.motion == .stretch { action = nil }
        // Still running, or only just pulling up from it.
        smack.start(m, running: max(span(speed, 60 * scale, 400 * scale), span(vigour, 120, 340))); struckAt = clock
        stay()
    }

    /// Awake, but no reason to get up if she is sitting.
    private mutating func stay() { idle = idle < Self.rest ? 0 : Self.rest + 0.1 }
    /// How long after the last thing happened she sits down: once she has settled side-on.
    private static let rest = 1.35

    private mutating func act(_ m: Motion, for seconds: Double) {
        action = (m, clock + seconds)
        animator.play(m, clock: clock, restart: true)
        idle = 0
    }

    public mutating func step(_ s: Senses, dt: Double) -> Frame {
        let dt = min(max(dt, 0.0001), 0.1)
        clock += dt; now = dt
        let first = at == nil
        if first { pointer = s.pointer; tow = pointer; mark = pointer }
        let dx = s.pointer.x - pointer.x, dy = s.pointer.y - pointer.y
        let moved = hypot(dx, dy)
        pointer = s.pointer; screen = s.screen
        // Judged by ground covered, not by the frame: slow movement is still movement.
        let crept = hypot(pointer.x - mark.x, pointer.y - mark.y) > 1.4
        if crept { mark = pointer; markedAt = clock }
        rush += (moved / dt - rush) * (1 - exp(-dt * 45))
        if crept || s.held || s.left + s.right + s.middle > 0 || !smack.isOver { busyAt = clock }
        if crept { idle = 0 } else if s.held { stay() } else { idle += dt }
        let string = 8.0, taut = hypot(pointer.x - tow.x, pointer.y - tow.y)
        if taut > string {
            tow.x = pointer.x + (tow.x - pointer.x) * string / taut
            tow.y = pointer.y + (tow.y - pointer.y) * string / taut
        }
        if idle == 0 { stretched = false }
        if let a = action, clock >= a.until { action = nil }

        sense(s, dx: dx, dt: dt, moved: moved)
        let gap = travel(s, dt: dt, snap: first)
        let motion = choose(s, gap: gap)
        animator.play(motion, clock: clock)

        // Asked to walk or roll on the spot, she still has to move her feet.
        if let a = action {
            if a.motion == .walk { drive.gait += dt * 8.5; pace.value = 0; step.value = 1 }
            if a.motion == .run { drive.gait += dt * 14; pace.value = 1; step.value = 1 }
            if a.motion == .roll { rollGoal += dt * 6; scrolledAt = clock }
        }

        drive.roll += (rollGoal - drive.roll) * (1 - exp(-dt * 20))
        recoil.reach(backing == nil ? 0 : 1, 24, dt)
        drive.back = recoil.value
        drive.pace = pace.value; drive.step = step.value
        drive.dash = clamp01(dash.value); drive.halt = clamp01(halt.value)
        drive.brake = skid.map { $0.hard * (span(clock, $0.at, $0.at + 0.05) - span(clock, $0.at + 0.13, $0.at + 0.42)) } ?? 0
        let goal = face(motion, dt: dt)
        smack.advance(dt)
        // Her head goes first and quickly; the rest comes round after it. Settling, all in good time.
        let hurry = span(rush, 400, 1500), calm = clock - busyAt > 1
        // Thrown across the screen, she whips round and is gone.
        let whip = max(span(rush, 700, 2400), clamp01(dash.value))
        let was = (head: head.value, facing: facing.value)
        head.reach(goal, calm ? 17 : lerp(lerp(26, 34, hurry), 60, whip), dt)
        facing.reach(head.value, calm ? 13 : lerp(lerp(15, 20, hurry), 46, whip), dt)
        // At an even rate, or the angles half way round would flash by unseen.
        // Only thrown right across the screen does she have to whip round quicker.
        let most = Self.quickest * lerp(1, 2, span(rush, 2200, 4500))
        head.hold(from: was.head, to: most * 1.25, dt)
        facing.hold(from: was.facing, to: most, dt)
        tail.reach(facing.value, lerp(14, 28, whip), dt)
        yarn.reach(motion == .drag ? 1 : 0, 18, dt)
        let side = cos(facing.value)
        let settled = abs(facing.value - goal) < 0.01 && abs(tail.value - goal) < 0.01

        let here = at!
        let toward = Vec((s.pointer.x - here.x) / (60 * scale) * side, (s.pointer.y - here.y) / (60 * scale) - 0.6)
        drive.look = pointwiseMax(Vec(-1, -1), pointwiseMin(Vec(1, 1), toward))
        let dot = Vec((s.pointer.x - here.x) / scale, (s.pointer.y - here.y) / scale)
        // A click is aimed exactly. After it her paw follows the dot, but does not jump with it.
        drive.dot += (dot - drive.dot) * (smack.paws.max() > 0.1 && struckAt != clock ? 1 - exp(-dt * 300) : 1)
        var f = Frame()
        f.at = here
        f.pose = animator.pose(clock: clock, drive: drive)
        f.pose.turn += facing.value
        f.pose.crane = 1.1 * tanh((head.value - facing.value) / 1.1)
        f.pose.trail = tanh(facing.value - tail.value)
        // She sinks into a turn, hips first.
        let low = span(abs(facing.speed), 1.5, 9)
        f.pose.hip.y -= 3 * low; f.pose.chest.y -= 1.5 * low; f.pose.head.y -= 2.5 * low
        if smack.isOver { weight = 0 } else {
            let moving = span(speed, 60 * scale, 400 * scale)
            weight += (smack.hit - weight) * lerp(1, 1 - exp(-dt * 160), moving)
            var hit = smack
            hit.hit = weight; hit.jolt *= 1 - 0.5 * moving
            // She goes to it with all of her and comes back, but not off the top of the screen.
            var lunge = f.pose.lunge(hit, dot: drive.dot)
            lunge.y = min(lunge.y, max(0, (screen.maxY - here.y) / scale - 84))
            f.pose = f.pose.smacking(hit, dot: drive.dot - lunge)
            f.at.x += lunge.x * scale; f.at.y += lunge.y * scale
        }
        f.motion = smack.isOver ? motion : smack.motion
        if yarn.value > 0.02 { f.yarn = (yarnTurn, side, yarn.value) }
        f.resting = [.sit, .bored, .sleep, .stand].contains(motion) && animator.elapsed(clock) > 0.8 && settled && f.yarn == nil && smack.isOver
        return f
    }

    /// The pointer turned back and then stopped before it was clear of her, so it is not in
    /// front of her. She turns to it at once instead of waiting.
    private var passed: Bool {
        guard let at, clock - markedAt > 0.5, smack.isOver else { return false }
        let dot = Vec(pointer.x - at.x, pointer.y - at.y) / scale - Self.ahead(aim)
        return (dot * Self.unit(Vec(-cos(aim), -sin(aim) * Pose.slope))).sum() < -14
    }

    /// Coming round, on the spot or not: that takes steps.
    private var turning: Bool { abs(aim - facing.value) > 0.12 && abs(facing.speed) > 0.3 }

    /// The pointer is on the move, if only just.
    private var creeping: Bool { clock - markedAt < 0.5 }

    private static func unit(_ v: Vec) -> Vec { v / max(1e-6, (v * v).sum().squareRoot()) }

    /// The turn to head for: along her path while she travels, side-on once she has stopped.
    private mutating func face(_ motion: Motion, dt: Double) -> Double {
        // The pointer's path, never her own: she also moves when she only swings round it.
        let stopping = clock - markedAt > 0.35 && course.map { cos(Heading.turn(along: $0.way) - facing.value) < 0 } ?? true
        if [.walk, .run, .drag].contains(motion), creeping, !stopping {
            // Slowly, along the string; fast, along the smoothed path.
            let slow = Vec(pointer.x - tow.x, pointer.y - tow.y)
            let led = span(hypot(leadX.speed, leadY.speed), 90 * scale, 300 * scale)
            let v = Self.unit(lerp(Self.unit(slow), Self.unit(Vec(leadX.speed, leadY.speed)), led))
            var way = course?.way ?? v
            way += (v - way) * (1 - exp(-dt * lerp(30, 90, span(rush, 1200, 3000))))
            // Half way through a reversal there is no direction left; take the new one.
            course = ((way * way).sum() < 0.01 ? v : way, clock)
        } else if let c = course, cos(Heading.turn(along: c.way) - facing.value) < 0 {
            // She only backed away a little; that is no reason to turn round.
            course = nil
        }
        // Between two flicks of the wrist she keeps looking where she was going.
        if let c = course, clock - c.at > 0.9 || action != nil || passed { course = nil }
        if backing != nil { return aim }
        // Clicking away on one spot, she stays as she is. Only a real pause settles her side-on.
        if course == nil, action == nil, clock - busyAt < 1.2, fitting(aim) == aim, !passed { return aim }
        let goal = fitting(course.map { Heading.turn(along: $0.way) } ?? side)

        let full = 2 * Double.pi
        // On the move, no turning right round until she has stepped back.
        if !backed, smack.isOver, motion == .walk || motion == .run, abs(remainder(goal - facing.value, full)) > 0.8 * .pi,
           abs(remainder(aim - facing.value, full)) < 0.5 * .pi { return aim }
        let drift = remainder(goal - aim, full)
        if abs(drift) < 0.5 * .pi {
            // Follow every bend. A hair of slack keeps a trembling hand from showing.
            let slack = course == nil ? 0 : 0.015
            aim += drift - max(-slack, min(slack, drift))
        } else {
            // Choose which way round once per change of mind, or half a turn could dither for ever.
            aim = facing.value + remainder(goal - facing.value, full)
            // About to turn right round: come by way of the front, so she shows her face.
            let way = aim - facing.value
            if abs(way) > 0.8 * .pi, sin(facing.value + way / 2) < 0 { aim -= way < 0 ? -full : full }
        }
        // Whole turns cannot be seen; don't let them pile up.
        let spare = facing.value > 1.25 * full ? full : facing.value < -0.75 * full ? -full : 0
        facing.value -= spare; head.value -= spare; tail.value -= spare; aim -= spare
        return aim
    }

    private mutating func sense(_ s: Senses, dx: Double, dt: Double, moved: Double) {
        let reeling = action?.motion == .dizzy || action?.motion == .purr
        if s.left + s.right + s.middle > 0 {
            pressedAt = s.pointer
            strike(s.middle > 0 || s.left > 0 && s.right > 0 ? .pawBoth : s.left > 0 ? .pawLeft : .pawRight)
        }
        if !s.held { dragging = false }
        // A click on the move is no drag, however far the pointer gets meanwhile.
        else if clock - struckAt > 0.18, hypot(s.pointer.x - pressedAt.x, s.pointer.y - pressedAt.y) > 8 { dragging = true }
        if dragging { yarnTurn -= dx / (9 * scale / 0.62) }

        if s.scroll != 0 {
            scrolledAt = clock
            rollGoal += max(-0.5, min(0.5, s.scroll * 0.022))
            idle = 0
        } else if clock - scrolledAt > 0.12 {
            // Settle on the nearest upright.
            rollGoal = (rollGoal / (2 * .pi)).rounded() * 2 * .pi
        }
        if s.volumeChanged, !reeling { act(.meow, for: Motion.meow.duration!) }

        switch shake.feel(dx: dx, dt: dt, clock: clock) {
        case .hard where action?.motion != .dizzy: act(.dizzy, for: Motion.dizzy.duration!)
        case .gentle where !reeling: act(.purr, for: Motion.purr.duration!)
        default: break
        }
    }

    /// Sent back the way she came at an easy pace, she steps backwards first and only then
    /// comes round. In a hurry there is no time for that: she turns as she goes.
    private mutating func backUp(toward to: CGVector?, dt: Double) {
        let busy = action != nil || !smack.isOver || dragging || clock - scrolledAt < 0.35
        guard let to, !busy else { backing = nil; backed = false; return }
        let off = abs(remainder(atan2(-to.dy / Pose.slope, -to.dx) - facing.value, 2 * .pi))
        if off < 0.5 * .pi { backing = nil; backed = false }
        else if rush > 240 { backing = nil; backed = true }
        else if off > 0.7 * .pi, !backed, backing == nil { backing = clock }
        // Creeping along, her steps are slower too, so give them time to show.
        if let since = backing, clock - since > lerp(0.6, 0.32, span(speed, 20 * scale, 90 * scale)) { backing = nil; backed = true }
    }

    /// Where the pointer belongs, from between her feet in cat units, when she is turned by
    /// `turn`: just in front of her, clear of her outline from every side. Walking away that is
    /// above her ears.
    static func ahead(_ turn: Double) -> Vec {
        // Smooth all the way round: any corner in this line would be a jerk on screen.
        let c = cos(turn), s = sin(turn), up = (1 - s) / 2
        return Vec(-c * (20 + 56 * up * up), -3 - 71 * s + 44 * s * s)
    }

    /// Side-on, toward the pointer, or the way she is more or less facing, unless the screen ends there.
    private var side: Double {
        let room = 65 * scale, dx = pointer.x - (at?.x ?? pointer.x)
        if pointer.x + room > screen.maxX { return .pi }
        if pointer.x - room < screen.minX { return 0 }
        if abs(dx) > 8 * scale { return dx > 0 ? .pi : 0 }
        return cos(facing.value) < -1e-6 ? .pi : 0
    }

    /// `turn`, or side-on where the edge of the screen leaves no room for her to stand like that.
    private func fitting(_ turn: Double) -> Double {
        let feet = pointer.y - Self.ahead(turn).y * scale
        return feet + 60 * scale > screen.maxY && sin(turn) > 0.2 || feet < screen.minY - 6 * scale && sin(turn) < -0.2 ? side : turn
    }

    /// Follows the pointer as if towed. Returns the distance left.
    ///
    /// Her place is behind the pointer, on the line it is taking. She only ever goes the way it
    /// goes: when it doubles back she stays put and turns on the spot while it passes her, and
    /// sets off again once it is out in front. Turning by itself never moves her.
    private mutating func travel(_ s: Senses, dt: Double, snap: Bool) -> Double {
        let to = Vec(s.pointer.x, s.pointer.y)
        let front = Self.ahead(aim)
        var goal = to - front * scale
        // Under the top of the screen the pointer is up by her face: a little further off.
        let low = max(0, goal.y - (s.screen.maxY - 98 * scale))
        goal.y -= low
        goal.x += cos(aim) * 10 * scale * span(low, 0, 40 * scale)

        let here = at.map { Vec($0.x, $0.y) } ?? goal
        var left = goal - here
        let gap = (left * left).sum().squareRoot()
        let locked = action.map { [.dizzy, .purr].contains($0.motion) } ?? false
        if locked, !snap {
            // Too dizzy to follow, unless the pointer has really gone.
            if gap > 260 { action = nil } else {
                x.speed = 0; y.speed = 0; leadX = Spring(to.x); leadY = Spring(to.y)
                return 0
            }
        }
        if snap || gap > 4000 {
            at = CGPoint(x: goal.x, y: goal.y); x = Spring(goal.x); y = Spring(goal.y); speed = 0
            leadX = Spring(to.x); leadY = Spring(to.y)
            return 0
        }
        leadX.reach(to.x, 45 + rush * 0.35, dt); leadY.reach(to.y, 45 + rush * 0.35, dt)
        let lead = Vec(leadX.speed, leadY.speed), string = Vec(pointer.x - tow.x, pointer.y - tow.y)
        let brisk = (lead * lead).sum().squareRoot() > 60 * scale
        backUp(toward: brisk ? CGVector(dx: lead.x, dy: lead.y)
            : creeping && (string * string).sum() > 16 ? CGVector(dx: string.x, dy: string.y) : nil, dt: dt)

        // Quick to follow, quicker the faster it goes; clicked before she is there, she springs.
        let rolling = clock - scrolledAt < 0.35
        var eager = rolling ? 26.0 : 25 + 26 * span(rush, 100, 1200) + 34 * span(rush, 1200, 4000)
        if !smack.isOver { eager = max(60, eager) }
        if clock - markedAt < 0.45 {
            let heed = span((lead * lead).sum().squareRoot(), 15 * scale, 110 * scale)
            led += (lerp(Self.unit(string), Self.unit(lead), heed) - led) * (1 - exp(-dt * 50))
            let way = Self.unit(led), side = Vec(-way.y, way.x)
            let on = (left * way).sum(), off = (left * side).sum(), soft = 8 * scale
            // Never against the pointer, and into line behind it only as fast as she is led.
            // Creeping along, it would take for ever to pass her: a few small steps put her right.
            let steps = 7 * (1 - span((lead * lead).sum().squareRoot(), 60, 220)) + 0.001, fall = span(speed, 60 * scale, 260 * scale)
            let ahead = on > 0 ? on * on / (on + soft) : steps * tanh(on / steps)
            left = way * ahead + side * lerp(steps * tanh(off / steps), off, fall)
            // Gently off the mark as it passes her, or she has to snatch at it later.
            if smack.isOver { eager = lerp(30, eager, span(on, 0, 30 * scale)) }
        } else if smack.isOver {
            // It has stopped: the last step or two into place, at her leisure.
            eager = 10
        }
        // Clicked with the dot out of reach she does not run up to it first: she pounces, as far as
        // it takes for her paw to be on it, straight at it whichever way she is facing.
        if clock - struckAt < Smack.contact {
            let off = to - here, way = atan2(-off.y / Pose.slope, -off.x), near = Self.ahead(way) * scale
            let far = (off * off).sum().squareRoot(), behind = (far - (near * near).sum().squareRoot()) / scale
            // Side-on she has arm to spare; on a slant her shoulders are further from it. Where she
            // belongs already, she stays put.
            let pounce = (behind - lerp(30, 4 - 14 * span(behind, 4, 18), min(1, 2.4 * abs(sin(way))))) * scale
            // Only ever further than she would have got anyway.
            if pounce > (left * left).sum().squareRoot() { left = off * (pounce / far); eager = max(75, eager) }
        }
        goal = here + left
        x.reach(goal.x, eager, dt); y.reach(goal.y, eager, dt)
        at = CGPoint(x: x.value, y: y.value)

        let going = Vec(x.speed, y.speed), covered = hypot(x.value - here.x, y.value - here.y)
        speed += (covered / dt - speed) * min(1, dt * 12)
        // Going up or down the screen each step covers less of it.
        let reachSeen = hypot(cos(facing.value), Pose.slope * sin(facing.value))
        // One gait that grows with her speed: short steps, long steps, a gallop, and then leaps.
        effort = max(speed, min(rush, (lead * lead).sum().squareRoot()))
        let fast = backing == nil ? effort / legs : 0, setOff = pace.value < 0.05 && dash.value < 0.05
        vigour = max(min(fast, 800), vigour * exp(-dt * (fast > 120 ? 2.5 : 7)))
        if backing != nil { vigour = 0 }
        // Turning round in a hurry is done at a gallop too.
        let pivot = span(abs(facing.speed), 4, 9) * span(vigour, 150, 320)
        pace.reach(max(span(vigour, 320, 400), pivot), 30, dt)
        dash.reach(span(fast, 1900, 4200), 45, dt)
        // She runs on through the dips of an uneven hand, but when both of them really slow down
        // the bound folds up as she does, unless she needs her feet to turn on.
        // Her speed this very moment: the smoothed one is a tenth of a second behind a stop.
        let instant = max((going * going).sum().squareRoot(), min(rush, (lead * lead).sum().squareRoot())) / legs
        let spent = 1 - max(span(instant, 60, 260), span(abs(facing.speed), 1, 4))
        halt.reach(spent * clamp01(pace.value), 45, dt)
        if halt.value > 0.8 { haltedAt = clock }
        // From standing, the first thing she does is leap.
        if setOff, dash.value > 0.05 { drive.gait = -0.8 }
        // Out of a real sprint she has to dig her heels in.
        peak = max(speed, peak * exp(-dt * 3))
        if skid == nil, peak > 900, rush < min(speed * 0.8, peak * 0.45) { skid = (clock, span(peak, 700, 2200)) }
        if rush > max(700, speed) || skid.map({ clock - $0.at > 0.5 && speed < 200 }) ?? false { skid = nil; peak = speed }
        step.reach(max(0.55, span(effort, 0, 130 * scale)), 24, dt)
        // Feet go backwards only when she backs away; coming round they never change their mind.
        let nose = Self.unit(Vec(-cos(facing.value), -sin(facing.value) * Pose.slope))
        let away = backing != nil || tread.value < 0 && (going * nose).sum() < -0.3 * (going * going).sum().squareRoot()
        tread.reach(away ? -1 : 1, 90, dt)
        let stride = lerp(lerp((away ? 40 : 34) * max(0.55, step.value), 105, clamp01(pace.value)), 420, clamp01(dash.value)) * scale * reachSeen
        let strides = min(covered / stride, dt * (away ? 11 : lerp(3.6, 5, clamp01(dash.value)))) * 2 * .pi * tread.value
        // Turning on the spot is done with her feet too: about one round of all four for half a turn.
        drive.gait += abs(strides) > abs(facing.speed) * dt * 2 ? strides : abs(facing.speed) * dt * 2
        return gap
    }

    /// What counts as fast for her. A bigger cat takes longer steps, but not so much longer that
    /// she strolls along while your hand hurries.
    private var legs: Double { (scale * 0.62).squareRoot() }

    private mutating func choose(_ s: Senses, gap: Double) -> Motion {
        if let a = action, !(dragging && clock > a.until - 0.2) { return a.motion }
        if dragging { return .drag }
        if clock - scrolledAt < 0.35 { return .roll }
        // Fresh out of a run, what little is left to go is a slide to a stop, not a walk.
        if clock - haltedAt < 0.8, clock - markedAt > 0.12, speed < 90 * legs, !turning, animator.motion != .walk { return idle > Self.rest ? .sit : .stand }
        if speed > 14 && gap > 1.5 || creeping && (speed > 0.8 || clock - markedAt < 0.35 && hypot(pointer.x - tow.x, pointer.y - tow.y) > 6) || turning {
            // A little stickiness, so she doesn't flicker between gaits.
            let speed = max(speed, effort)
            let running = animator.motion == .run
            return backing == nil && max(speed, vigour * legs) > (running ? 330 : 350) * legs ? .run : .walk
        }
        if s.busy, idle > 1 { return .loading }
        if idle > sleepAfter { return .sleep }
        if idle > sleepAfter * 0.7 { return .bored }
        if idle > sleepAfter * 0.35, !stretched {
            stretched = true
            action = (.stretch, clock + Motion.stretch.duration!)
            return .stretch
        }
        return idle > Self.rest ? .sit : .stand
    }
}

/// Tells a shaken pointer from a busy one by how often it changes its mind.
struct Shake {
    enum Kind { case gentle, hard }
    private var dir = 0.0, swing = 0.0
    private var turns: [(at: Double, speed: Double)] = []
    private var swingTime = 0.0
    private var quietUntil = 0.0

    mutating func feel(dx: Double, dt: Double, clock: Double) -> Kind? {
        turns.removeAll { clock - $0.at > 0.95 }
        guard abs(dx) > 0.5 else { swingTime += dt; return nil }
        let d = dx < 0 ? -1.0 : 1.0
        if d == dir { swing += abs(dx); swingTime += dt; return nil }
        if swing > 35 { turns.append((clock, swing / max(swingTime, 0.008))) }
        dir = d; swing = abs(dx); swingTime = dt
        guard turns.count >= 5, clock > quietUntil else { return nil }
        let pace = turns.map(\.speed).reduce(0, +) / Double(turns.count)
        turns.removeAll()
        quietUntil = clock + 1
        return pace > 2300 ? .hard : .gentle
    }
}
