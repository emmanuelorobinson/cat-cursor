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
    /// Towards a goal that moved steadily at `pace` to get where it is now. Exact, so it follows
    /// the same however stiff it is and however long a frame takes.
    mutating func follow(_ goal: Double, moving pace: Double, _ stiffness: Double, _ dt: Double) {
        let behind = 2 * pace / stiffness
        value += pace * dt + behind; speed -= pace
        reach(goal, stiffness, dt)
        value -= behind; speed += pace
    }

    mutating func reach(_ goal: Double, _ stiffness: Double, _ dt: Double) {
        let x = value - goal, k = (speed + stiffness * x) * dt, e = exp(-stiffness * dt)
        value = goal + (x + k) * e
        speed = (speed - stiffness * k) * e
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
    /// The spot she keeps in front of her: the pointer, or on its heels when it runs away.
    private var spot = Vec(0, 0), spotSpeed = Vec(0, 0), spotted = Vec(0, 0)
    /// How far she has had to duck to fit under the top of the screen.
    private var duck = Spring(0)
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
    /// When the pointer last jumped without crossing the space between: something moved it for you.
    private var leapt = -10.0
    /// When she last had something to do: until a while after, she stays at the angle she did it.
    private var busyAt = -10.0
    /// The far end of a short string tied to the pointer. The line it makes is the way the
    /// pointer is going, however slowly, without the jitter of whole-pixel steps.
    private var tow = CGPoint.zero
    /// Where the pointer was when it last clearly moved, and when that was.
    private var mark = CGPoint.zero
    private var markedAt = -10.0
    private var rollGoal = 0.0
    private var yarn = Spring(0)
    private var speed = 0.0
    private var idle = 0.0
    /// Hitting the dot, on top of everything else.
    private var smack = Smack()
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
        smack.start(m, clock: clock - now)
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
        if moved > 100, rush < 1000 { leapt = clock }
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
        let goal = face(motion, dt: dt)
        smack.advance(clock: clock)
        // Her head goes first and quickly; the rest comes round after it. Settling, all in good time.
        let hurry = span(rush, 400, 1500), calm = clock - busyAt > 1
        head.reach(goal, calm ? 17 : lerp(26, 34, hurry), dt)
        facing.reach(head.value, calm ? 13 : lerp(15, 20, hurry), dt)
        tail.reach(facing.value, 14, dt)
        yarn.reach(motion == .drag ? 1 : 0, 18, dt)
        let side = cos(facing.value)
        let settled = abs(facing.value - goal) < 0.01 && abs(tail.value - goal) < 0.01

        let here = at!
        let toward = Vec((s.pointer.x - here.x) / (60 * scale) * side, (s.pointer.y - here.y) / (60 * scale) - 0.6)
        drive.look = pointwiseMax(Vec(-1, -1), pointwiseMin(Vec(1, 1), toward))
        let dot = Vec((s.pointer.x - here.x) / scale, (s.pointer.y - here.y) / scale)
        // Her paw follows the dot, but does not jump with it.
        drive.dot += (dot - drive.dot) * (smack.paws.max() > 0.1 ? 1 - exp(-dt * 120) : 1)
        var f = Frame()
        f.pose = animator.pose(clock: clock, drive: drive)
        f.pose.turn += facing.value
        f.pose.crane = 1.1 * tanh((head.value - facing.value) / 1.1)
        f.pose.trail = tanh(facing.value - tail.value)
        // She sinks into a turn, hips first.
        let low = span(abs(facing.speed), 1.5, 9)
        f.pose.hip.y -= 3 * low; f.pose.chest.y -= 1.5 * low; f.pose.head.y -= 2.5 * low
        if !smack.isOver { f.pose = f.pose.smacking(smack, dot: drive.dot) }
        f.at = here
        f.motion = smack.isOver ? motion : smack.motion
        if yarn.value > 0.02 { f.yarn = (yarnTurn, side, yarn.value) }
        f.resting = [.sit, .bored, .sleep, .stand].contains(motion) && animator.elapsed(clock) > 0.8 && settled && f.yarn == nil && smack.isOver
        return f
    }

    /// Coming round, on the spot or not: that takes steps.
    private var turning: Bool { abs(aim - facing.value) > 0.12 && abs(facing.speed) > 0.3 }

    /// The pointer is on the move, if only just.
    private var creeping: Bool { clock - markedAt < 0.5 }

    private static func unit(_ v: Vec) -> Vec { v / max(1e-6, (v * v).sum().squareRoot()) }

    /// The turn to head for: along her path while she travels, side-on once she has stopped.
    private mutating func face(_ motion: Motion, dt: Double) -> Double {
        // The pointer's path, never her own: she also moves when she only swings round it.
        if [.walk, .run, .drag].contains(motion), creeping {
            // Slowly, along the string; fast, along the smoothed path.
            let slow = Vec(pointer.x - tow.x, pointer.y - tow.y)
            let led = span(hypot(leadX.speed, leadY.speed), 90 * scale, 300 * scale)
            let v = Self.unit(lerp(Self.unit(slow), Self.unit(Vec(leadX.speed, leadY.speed)), led))
            var way = course?.way ?? v
            way += (v - way) * (1 - exp(-dt * 30))
            // Half way through a reversal there is no direction left; take the new one.
            course = ((way * way).sum() < 0.01 ? v : way, clock)
        } else if let c = course, cos(Heading.turn(along: c.way) - facing.value) < 0 {
            // She only backed away a little; that is no reason to turn round.
            course = nil
        }
        // Between two flicks of the wrist she keeps looking where she was going.
        if let c = course, clock - c.at > 0.9 || action != nil { course = nil }
        if backing != nil { return aim }
        // Clicking away on one spot, she stays as she is. Only a real pause settles her side-on.
        if course == nil, action == nil, clock - busyAt < 1.2, fitting(aim) == aim { return aim }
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
        if s.left + s.right + s.middle > 0, !reeling {
            pressedAt = s.pointer
            strike(s.middle > 0 ? .pawBoth : s.left > 0 ? .pawLeft : .pawRight)
        }
        if !s.held { dragging = false }
        else if hypot(s.pointer.x - pressedAt.x, s.pointer.y - pressedAt.y) > 8 { dragging = true }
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

    /// Side-on, the way she is already more or less facing, unless the screen ends there.
    private var side: Double {
        let room = 65 * scale
        if pointer.x + room > screen.maxX { return .pi }
        if pointer.x - room < screen.minX { return 0 }
        return cos(facing.value) < -1e-6 ? .pi : 0
    }

    /// `turn`, or side-on where the edge of the screen leaves no room for her to stand like that.
    private func fitting(_ turn: Double) -> Double {
        let feet = pointer.y - Self.ahead(turn).y * scale
        return feet + 60 * scale > screen.maxY && sin(turn) > 0.2 || feet < screen.minY - 6 * scale && sin(turn) < -0.2 ? side : turn
    }

    /// Follows the pointer so that it is always just in front of her, whichever way she faces.
    /// Returns the distance left.
    ///
    /// Where she is comes from two things only, both smooth: the spot she follows, and the way
    /// she faces. So doubling back she walks a curve round the pointer.
    private mutating func travel(_ s: Senses, dt: Double, snap: Bool) -> Double {
        let to = Vec(s.pointer.x, s.pointer.y)
        let rolling = clock - scrolledAt < 0.35
        let locked = action.map { [.dizzy, .purr].contains($0.motion) } ?? false
        // How fast the pointer went to get here, this very frame.
        let went = snap ? Vec(0, 0) : (to - spotted) / dt
        spotted = to
        var lag = to - spot
        var gap = (lag * lag).sum().squareRoot()
        if locked, !snap {
            // Too dizzy to follow, unless the pointer has really gone.
            if gap > 260 { action = nil } else {
                spotSpeed = Vec(0, 0); leadX = Spring(to.x); leadY = Spring(to.y)
                return 0
            }
        }
        let snap = snap || gap > 4000
        if snap {
            spot = to; spotSpeed = Vec(0, 0); lag = Vec(0, 0); speed = 0
            leadX = Spring(to.x); leadY = Spring(to.y)
        }
        let sharp = 45 + rush * 0.35
        leadX.reach(to.x, sharp, dt); leadY.reach(to.y, sharp, dt)

        // Straight ahead the pointer may run off and she chases. Any other way would put it
        // beside or behind her, so there she keeps right up with it.
        let nose = Self.unit(Vec(-cos(facing.value), -sin(facing.value) * Pose.slope)), flank = Vec(-nose.y, nose.x)
        // Clicked before she has caught up, she springs the rest of the way.
        let near = lerp(18, 45, span(rush, 0, 250)) + rush * 0.13
        let eager = !smack.isOver ? 160 : rolling ? 26.0 : lerp(20, 36, span(rush, 250, 1500))
        let close = lerp(eager, smack.isOver ? near : max(near, 160), span(clock - leapt, 0.3, 0.9))
        let ahead = (lag * nose).sum()
        var on = Spring(-ahead), off = Spring(-(lag * flank).sum())
        on.speed = (spotSpeed * nose).sum(); off.speed = (spotSpeed * flank).sum()
        // Everything here is measured from where the pointer is now.
        let run = snap ? Vec(0, 0) : went
        on.follow(0, moving: (run * nose).sum(), lerp(close, eager, span(ahead, 0, 140 * scale)), dt)
        off.follow(0, moving: (run * flank).sum(), close, dt)
        spot = to + nose * on.value + flank * off.value
        spotSpeed = nose * on.speed + flank * off.speed

        let string = CGVector(dx: pointer.x - tow.x, dy: pointer.y - tow.y)
        backUp(toward: hypot(leadX.speed, leadY.speed) > 60 * scale ? CGVector(dx: leadX.speed, dy: leadY.speed)
            : creeping && hypot(string.dx, string.dy) > 4 ? string : nil, dt: dt)

        // However hard it is thrown about, the pointer never gets past her nose or far to her side.
        func atMost(_ v: Double, _ most: Double) -> Double { most * tanh(v / most) }
        let slip = nose * (on.value > 0 ? atMost(on.value, 16 * scale) : on.value) + flank * atMost(off.value, 18 * scale)
        var feet = to + slip - Self.ahead(facing.value) * scale
        // Under the top of the screen the pointer is up by her face: a little further off.
        let low = max(0, feet.y - (s.screen.maxY - 98 * scale))
        if snap { duck = Spring(low) } else { duck.reach(low, 40, dt) }
        feet.y -= duck.value
        feet.x += cos(facing.value) * 10 * scale * span(duck.value, 0, 40 * scale)

        let here = at ?? CGPoint(x: feet.x, y: feet.y)
        at = CGPoint(x: feet.x, y: feet.y)
        let covered = snap ? 0 : hypot(feet.x - here.x, feet.y - here.y)
        // Her pace is the pointer's. Swinging round it takes steps, but is no reason to gallop.
        speed += ((spotSpeed * spotSpeed).sum().squareRoot() - speed) * min(1, dt * 12)
        // Going up or down the screen each step covers less of it.
        let reachSeen = hypot(cos(facing.value), Pose.slope * sin(facing.value))
        // One gait that grows with her speed: short steps, long steps, then a gallop.
        pace.reach(backing == nil ? span(speed, 260 * scale, 640 * scale) : 0, 14, dt)
        step.reach(max(0.55, span((spotSpeed * spotSpeed).sum().squareRoot(), 0, 130 * scale)), 30, dt)
        let away = backing != nil || tread.value < 0 && (spotSpeed * nose).sum() < -0.3 * (spotSpeed * spotSpeed).sum().squareRoot()
        let stride = lerp((away ? 40 : 34) * max(0.55, step.value), 105, clamp01(pace.value)) * scale * reachSeen
        // Feet go backwards only when she backs away; coming round they never change their mind.
        tread.reach(away ? -1 : 1, 90, dt)
        drive.gait += min(covered / stride, dt * (away ? 11 : 3.4)) * 2 * .pi * tread.value
        lag = to - spot
        gap = (lag * lag).sum().squareRoot()
        return gap
    }

    private mutating func choose(_ s: Senses, gap: Double) -> Motion {
        if let a = action, !(dragging && clock > a.until - 0.2) { return a.motion }
        if dragging { return .drag }
        if clock - scrolledAt < 0.35 { return .roll }
        if speed > 14 && gap > 1.5 || creeping && speed > 0.8 || turning {
            // A little stickiness, so she doesn't flicker between gaits.
            let running = animator.motion == .run
            return backing == nil && speed > (running ? 380 : 520) * scale ? .run : .walk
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
