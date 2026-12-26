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
    /// 1 when she stands right of the pointer, facing left as drawn.
    private var heading = 1.0
    /// Radians, as `Pose.turn`: 0 faces left, π faces right.
    private var facing = Spring(0)
    /// Where that is going, the way round already chosen.
    private var aim = 0.0
    /// The way she is travelling, smoothed, and when she last was.
    private var course: (way: Vec, at: Double)?
    /// How far from a walk to a run she is, and how long her steps are, 0...1.
    private var pace = Spring(0), step = Spring(0)
    private var x = Spring(0), y = Spring(0)
    /// Where the pointer is leading her, leaving out which side of it she stands on: crossing
    /// over must not bend her off course.
    private var leadX = Spring(0), leadY = Spring(0)
    /// Taking a few steps backwards before turning round: since when, and whether she has
    /// already done it for this change of direction.
    private var backing: Double?
    private var backed = false
    private var recoil = Spring(0)
    /// How fast the pointer is going, points a second, over the last few frames.
    private var rush = 0.0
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
    private mutating func stay() { idle = idle < 1.1 ? 0 : 1.2 }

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
        pointer = s.pointer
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
        let goal = face(motion, dt: dt)
        smack.advance(clock: clock)
        // She hits from any side, but not behind her own back: only then does she whip round.
        let behind = !smack.isOver && cos(facing.value) * (s.pointer.x < at!.x ? 1 : -1) < -0.2
        facing.reach(goal, behind ? 34 : lerp(15, 19, span(rush, 400, 1500)), dt)
        yarn.reach(motion == .drag ? 1 : 0, 18, dt)
        let side = cos(facing.value)
        let settled = abs(facing.value - goal) < 0.01

        let here = at!
        let toward = Vec((s.pointer.x - here.x) / (60 * scale) * side, (s.pointer.y - here.y) / (60 * scale) - 0.6)
        drive.look = pointwiseMax(Vec(-1, -1), pointwiseMin(Vec(1, 1), toward))
        let dot = Vec((s.pointer.x - here.x) / scale, (s.pointer.y - here.y) / scale)
        // Her paw follows the dot, but does not jump with it.
        drive.dot += (dot - drive.dot) * (smack.paws.max() > 0.1 ? 1 - exp(-dt * 120) : 1)
        var f = Frame()
        f.pose = animator.pose(clock: clock, drive: drive)
        f.pose.turn += facing.value
        if !smack.isOver { f.pose = f.pose.smacking(smack, dot: drive.dot) }
        f.at = here
        f.motion = smack.isOver ? motion : smack.motion
        if yarn.value > 0.02 { f.yarn = (yarnTurn, side, yarn.value) }
        f.resting = [.sit, .bored, .sleep, .stand].contains(motion) && animator.elapsed(clock) > 0.8 && settled && f.yarn == nil && smack.isOver
        return f
    }

    /// The pointer is on the move, if only just.
    private var creeping: Bool { clock - markedAt < 0.5 }

    private static func unit(_ v: Vec) -> Vec { v / max(1e-6, (v * v).sum().squareRoot()) }

    /// The turn to head for: along her path while she travels, side-on once she has stopped.
    private mutating func face(_ motion: Motion, dt: Double) -> Double {
        if [.walk, .run, .drag].contains(motion), creeping || hypot(x.speed, y.speed) > 60 * scale {
            // Slowly, along the string; fast, along the smoothed path she is actually following.
            let slow = creeping ? Vec(pointer.x - tow.x, pointer.y - tow.y) : Vec(x.speed, y.speed)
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
        if course == nil, action == nil, clock - busyAt < 1.2 { return aim }
        let goal = course.map { Heading.turn(along: $0.way) } ?? (heading > 0 ? 0 : .pi)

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
        facing.value -= spare; aim -= spare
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

    /// Follows the pointer, stopping just short so the dot is at her feet. Returns the distance left.
    private mutating func travel(_ s: Senses, dt: Double, snap: Bool) -> Double {
        let reach = 34 * scale, tall = 98 * scale
        let here = at ?? CGPoint(x: s.pointer.x + reach, y: s.pointer.y)
        let rolling = clock - scrolledAt < 0.35
        let locked = action.map { [.dizzy, .purr].contains($0.motion) } ?? false
        if !locked {
            let off = s.pointer.x - here.x
            if off < -10 * scale { heading = 1 } else if off > 10 * scale { heading = -1 }
        }
        // Keep all of her on this screen.
        if s.pointer.x + heading * reach * 1.9 > s.screen.maxX { heading = -1 }
        if s.pointer.x + heading * reach * 1.9 < s.screen.minX { heading = 1 }
        var goal = CGPoint(x: s.pointer.x + heading * reach, y: s.pointer.y + 3 * scale)
        goal.y = min(goal.y, s.screen.maxY - tall)

        var gap = hypot(goal.x - here.x, goal.y - here.y)
        if locked {
            // Too dizzy to follow, unless the pointer has really gone.
            if gap > 260 { action = nil } else { x.speed = 0; y.speed = 0; return 0 }
        }
        if snap || gap > 4000 { 
            at = goal; x = Spring(goal.x); y = Spring(goal.y); speed = 0
            leadX = Spring(s.pointer.x); leadY = Spring(s.pointer.y)
            return 0
        }
        // Clicked before she has caught up, she springs the rest of the way.
        let eager = !smack.isOver ? 160 : rolling ? 26.0 : lerp(20, 36, span(rush, 250, 1500))
        leadX.reach(s.pointer.x, eager, dt); leadY.reach(s.pointer.y, eager, dt)
        let going = hypot(x.speed, y.speed) > 60 * scale
        let string = CGVector(dx: pointer.x - tow.x, dy: pointer.y - tow.y)
        backUp(toward: gap > 8 * scale ? CGVector(dx: goal.x - here.x, dy: goal.y - here.y)
            : going ? CGVector(dx: x.speed, dy: y.speed)
            : creeping && hypot(string.dx, string.dy) > 4 ? string : nil, dt: dt)
        x.reach(goal.x, eager, dt); y.reach(goal.y, eager, dt)
        let to = CGPoint(x: x.value, y: y.value)
        let went = hypot(to.x - here.x, to.y - here.y)
        at = to
        speed += (went / dt - speed) * min(1, dt * 12)
        // Going up or down the screen each step covers less of it.
        let reachSeen = hypot(cos(facing.value), Pose.slope * sin(facing.value))
        // One gait that grows with her speed: short steps, long steps, then a gallop.
        pace.reach(backing == nil ? span(speed, 260 * scale, 640 * scale) : 0, 14, dt)
        step.reach(max(0.55, span(speed, 0, 130 * scale)), 20, dt)
        let stride = lerp(34 * max(0.55, step.value), 105, clamp01(pace.value)) * scale * reachSeen
        // Feet go the way she does: backwards while she still faces the old way.
        let along = went < 1e-9 ? 1 : cos(atan2(-(to.y - here.y) / Pose.slope, -(to.x - here.x)) - facing.value)
        drive.gait += min(went / stride, dt * (backing == nil ? 3.4 : 7)) * 2 * .pi * (along < 0 ? min(along, -0.5) : max(along, 0.5))
        gap = hypot(goal.x - to.x, goal.y - to.y)
        return gap
    }

    private mutating func choose(_ s: Senses, gap: Double) -> Motion {
        if let a = action, !(dragging && clock > a.until - 0.2) { return a.motion }
        if dragging { return .drag }
        if clock - scrolledAt < 0.35 { return .roll }
        if speed > 14 && gap > 1.5 || creeping && speed > 2 {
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
        return idle > 1.1 ? .sit : .stand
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
