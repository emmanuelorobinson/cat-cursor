import Foundation

public enum Motion: String, CaseIterable, Sendable {
    // Looping
    case stand, sit, bored, sleep, loading, walk, run, drag, roll
    // Played once
    case pawLeft, pawRight, pawBoth, meow, purr, dizzy, stretch

    /// Seconds, for the motions that end by themselves.
    public var duration: Double? {
        switch self {
        case .pawLeft, .pawRight, .pawBoth: Smack.over
        case .meow: 1.15
        case .purr: 2.6
        case .dizzy: 3.6
        case .stretch: 2.4
        default: nil
        }
    }

    /// Hitting the dot.
    var swats: Bool { [.pawLeft, .pawRight, .pawBoth].contains(self) }

    /// How long she takes to ease into it from whatever she was doing.
    var blend: Double {
        switch self {
        case .pawLeft, .pawRight, .pawBoth: 0.035
        case .meow, .roll, .drag: 0.22
        case .walk, .run: 0.26
        case .sleep: 0.7
        default: 0.36
        }
    }
}

/// What a motion needs to know beyond how long it has been running.
public struct Drive {
    /// Radians of stride, advanced by the distance she covers so feet never skate.
    public var gait = 0.0
    /// Radians she has been rolled by scrolling.
    public var roll = 0.0
    /// How far she is from a walk (0) to a run (1), and how long her steps are. Left out,
    /// each motion shows itself at full stretch.
    public var pace: Double?, step: Double?
    /// Flat out, 0...1: a run becomes leaps. And digging her heels in to stop.
    public var dash = 0.0, brake = 0.0
    /// 1 once she has run out of speed. Her stride stops with the ground she covers, so whatever
    /// part of a bound she was in must be put away, not held.
    public var halt = 0.0
    /// 1 while she steps backwards to get out of her own way.
    public var back = 0.0
    /// Where the pointer is from her head, −1...1.
    public var look = Vec(0, 0)
    /// Where the dot is on screen from between her feet, in cat units: what her paws aim at.
    public var dot = Vec(-34, -3)
    public init() {}
}

/// A stable pseudo-random 0..<1 per index, so idle life never looks timed.
private func dice(_ n: Double) -> Double {
    let x = sin(n * 12.9898 + 4.1414) * 43758.5453
    return x - floor(x)
}

private func moment(_ clock: Double, every: Double, lasting: Double, seed: Double) -> Double {
    let i = floor(clock / every)
    let at = i * every + dice(i + seed) * (every - lasting)
    return bump(clock, at, at + lasting)
}

extension Pose {
    /// `t` seconds into `motion`; `clock` runs freely and drives idle life.
    static func at(_ motion: Motion, t: Double, clock: Double, drive: Drive = Drive()) -> Pose {
        var p: Pose
        switch motion {
        case .stand:
            p = .mix(.stand, .skid, drive.brake)
            p.look = drive.look
        case .sit:
            p = .sit
            p.look = drive.look
        case .bored:
            p = .sit
            p.bored = span(t, 0, 0.4)
        case .sleep:
            p = .lie
            p.open = 0
            let breath = (1 - cos(clock * 2 * .pi / 3.6)) / 2
            p.hip.y += breath * 1.6; p.hipR += breath * 0.9
            p.head.y -= span(t, 0.2, 1.4) * 3.5
            p.tilt = 0.1 * span(t, 0.2, 1.4)
            p.zees = span(t, 1.4, 2.2)
        case .loading:
            p = .sit
            p.look = Vec(0, 0.7)
            p.spinner = span(t, 0, 0.3)
        case .walk, .run:
            // Standing, walking and running are one movement, mixed by how fast she goes.
            p = .mix(.mix(.stand, .walk(drive.gait), clamp01(drive.step ?? 1)), .run(drive.gait), clamp01(drive.pace ?? (motion == .run ? 1 : 0)))
            p = .mix(.mix(.mix(p, .leap(drive.gait), drive.dash), .stand, drive.halt), .skid, drive.brake)
            // Backing up she sits into it, head drawn in and tail down for balance, eyes on you.
            let k = drive.back
            p.hip += Vec(1.5, -4.5) * k; p.chest += Vec(1.5, 1) * k
            p.head += Vec(5, 1.5) * k; p.tilt -= 0.1 * k
            p.tail[2] += Vec(4, -12) * k; p.tail[3] += Vec(12, -24) * k
            p.ears -= 0.1 * k
            p.look = drive.look * k
        case .drag:
            // Low and wiggling, eyes locked on the yarn.
            p = .bow
            let w = sin(clock * 15)
            p.hip.x += w * 1.6; p.tail[2].x += w * 3; p.tail[3].x += w * 6
            p.look = Vec(-0.8, -0.6)
        case .roll:
            p = .ball
            p.spin = drive.roll
            p.lift = (1 - cos(drive.roll)) * 4
        case .pawLeft, .pawRight, .pawBoth:
            p = Pose.stand.smacking(.at(motion, t), dot: drive.dot)
        case .meow:
            let k = span(t, 0.05, 0.2) - span(t, 0.9, 1.12)
            p = .stand
            p.head += Vec(1, 2.5 * k); p.tilt = -0.16 * k
            p.open = 1 - k; p.smile = 1
            p.mouth = k * (0.85 + 0.15 * sin(t * 24))
            p.bubble = k
        case .purr:
            p = .purring(t)
        case .dizzy:
            p = .spinning(t, clock)
        case .stretch:
            let k = span(t, 0.15, 0.7) - span(t, 1.8, 2.35)
            p = .mix(.stand, .bow, k)
            p.open = 1 - k; p.smile = -1
            p.mouth = 0.9 * bump(t, 0.6, 1.6)
            p.legs[0].foot.x -= 4 * k; p.legs[1].foot.x -= 4 * k
        }
        return p.breathing(motion, clock)
    }

    private static func purring(_ t: Double) -> Pose {
        let calm = span(t, 0, 0.25) - span(t, 2.3, 2.6)
        var p = Pose.upright
        let step = sin(t * 9)
        p.legs[2].foot.y += max(0, step) * 5; p.legs[3].foot.y += max(0, -step) * 5
        p.head.x += step * 1.4; p.tilt = step * 0.05
        p.shift = sin(t * 70) * 0.5 * calm
        p.open = 1 - calm; p.smile = 1
        p.turn = 2 * .pi * span(t, 0.6, 2.0)
        p.hearts = calm; p.buzz = calm
        return p
    }

    private static func spinning(_ t: Double, _ clock: Double) -> Pose {
        // Twice round with her arms out, over onto her back, then up and shake it off.
        var whirl = Pose.upright
        whirl.legs[0].foot = Vec(-28, 42); whirl.legs[1].foot = Vec(28, 44)
        var down = Pose.toppled
        let kick = span(t, 1.3, 1.7) - span(t, 2.6, 3.0)
        for i in 0..<4 { down.legs[i].foot.x += sin(clock * 7 + Double(i) * 1.7) * 1.8 * kick }

        var p = Pose.mix(.mix(whirl, down, span(t, 1.05, 1.4)), .sit, span(t, 2.95, 3.4))
        p.turn = 4 * .pi * span(t, 0, 1.15)
        p.lift = 6 * bump(t, 0, 1.15)
        p.squash = 1 - 0.14 * bump(t, 1.32, 1.6)
        p.dizzy = span(t, 0.2, 0.6) - span(t, 2.9, 3.2)
        p.stars = span(t, 1.35, 1.6) - span(t, 2.9, 3.2)
        p.tilt += sin((t - 3.2) * 32) * 0.12 * bump(t, 3.2, 3.6)
        return p
    }

    /// Breath, blinks, a lazy tail and the odd ear twitch.
    private func breathing(_ motion: Motion, _ clock: Double) -> Pose {
        guard [.stand, .sit, .bored, .loading].contains(motion) else { return self }
        var p = self
        let breath = (1 - cos(clock * 2 * .pi / 3.2)) / 2
        p.chest.y += breath * 0.7; p.chestR += breath * 0.5; p.head.y += breath * 1.1
        let sway = sin(clock * 1.5)
        p.tail[2].y += sway * 2; p.tail[3] += motion == .stand ? Vec(sway * 4, 0) : Vec(0, max(0, sway) * 6)
        p.open *= 1 - moment(clock, every: 4.6, lasting: 0.17, seed: 0)
        p.earTwitch = moment(clock, every: 7.3, lasting: 0.26, seed: 9)
        return p
    }
}

/// Carries her from whatever is on screen into whatever comes next.
///
/// The new motion plays at full speed from its first frame. What she was doing survives as
/// an offset on top, which keeps the speed she had and dies away like a damped spring, so
/// neither her position nor her momentum ever jumps, even when interrupted mid-swat.
public struct Animator {
    public private(set) var motion: Motion = .sit
    private var since = 0.0
    private var last: (clock: Double, pose: Pose, numbers: [Double])?
    private var speed: [Double] = []
    private var offset: [Double] = []
    private var drift: [Double] = []
    private var stiffness = 0.0
    private var restarted = false

    public init() {}

    public mutating func play(_ next: Motion, clock: Double, restart: Bool = false) {
        guard next != motion || restart else { return }
        motion = next
        since = clock
        restarted = true
    }

    public func elapsed(_ clock: Double) -> Double { clock - since }

    public mutating func pose(clock: Double, drive: Drive) -> Pose {
        let t = clock - since
        var p = Pose.at(motion, t: t, clock: clock, drive: drive)
        var target = p.numbers

        if restarted, let l = last {
            restarted = false
            var from = l.pose
            from.unwind()
            let was = from.numbers
            // Where the new motion is heading by itself; only the difference needs to fade.
            let h = 1.0 / 240
            let ahead = Pose.at(motion, t: t + h, clock: clock + h, drive: drive).numbers
            stiffness = 5.5 / motion.blend
            offset = zip(was, target).map { $0 - $1 }
            drift = target.indices.map { i in
                let v = speed.isEmpty ? 0 : speed[i] - (ahead[i] - target[i]) / h
                // Enough to carry momentum, not enough to swing past the pose.
                let cap = abs(offset[i]) * stiffness + 40
                return max(-cap, min(cap, v))
            }
            decayFrom = l.clock
        }
        if !offset.isEmpty {
            let u = clock - decayFrom, e = exp(-stiffness * u)
            if e < 0.0005 { offset = [] } else {
                for i in target.indices { target[i] += (offset[i] + (drift[i] + stiffness * offset[i]) * u) * e }
                p.numbers = target
            }
        }
        if let l = last, clock > l.clock {
            // A whole turn dropped by unwinding is not speed.
            speed = zip(target, l.numbers).map { let d = $0 - $1; return abs(d) > 5 && abs(abs(d) - 2 * .pi) < 0.6 ? 0 : d / (clock - l.clock) }
        }
        last = (clock, p, target)
        return p
    }
    private var decayFrom = 0.0
}

/// A smack on the dot. Not a motion of its own but a layer over whatever she is doing, so she
/// need not stand up, stop or turn first: she hits from any pose, facing any way.
struct Smack {
    /// She swings her arm out, slams it down, and leans on it. It starts in the very frame of the
    /// click, `lead` in, but takes its time: a swing too quick to see looks like none at all.
    static let lead = 0.0085, thrown = 0.083, slams = 0.1, contact = 0.15
    /// When her paw comes off the dot again, and when it is all over.
    static let letGo = contact + 0.055, over = contact + 0.18
    /// How much quicker she goes when clicks come faster than that, at most.
    private static let flurry = 2.7

    /// How far each front paw has left its own place for the dot, 0...1: her right, her left.
    /// Drawn facing left, it is her left side that is nearer.
    var paws = Vec(0, 0)
    /// 1 with her arm thrown out, 0 with the paw on the dot, and how far her body has gone after it.
    var raised = 1.0, near = 0.0
    /// Her weight behind it, below 0 as she draws back for it, the knock running through her, and the burst.
    var hit = 0.0, jolt = 0.0, flash = 0.0, burst = 0.0

    private(set) var motion = Motion.pawLeft
    /// How far in she is, how fast that goes, and how long since the last click.
    private var phase = 0.0, rate = 1.0, quiet = 10.0
    private var fresh = false
    /// How much of a hurry the swing itself is in, from 1. On the run her arms are swinging already,
    /// and a slow one would pass for another stride: there she is half way into it at once.
    private var dash = 1.0
    private var from: [Double] = []
    /// Clicked again before the paw was down: each still gets a hit of its own.
    private var waiting: [Motion] = []

    var isOver: Bool { from.isEmpty }

    private var numbers: [Double] {
        get { [paws.x, paws.y, raised, near, hit, jolt, flash, burst] }
        set { paws = Vec(newValue[0], newValue[1]); raised = newValue[2]; near = newValue[3]
            hit = newValue[4]; jolt = newValue[5]; flash = newValue[6]; burst = newValue[7] }
    }

    /// Clicked: at once, or as soon as the paw already on its way is down.
    mutating func start(_ m: Motion, running: Double) {
        let gap = quiet
        quiet = 0
        if isOver || phase >= Self.contact { begin(m, hurry: isOver ? 0 : Self.contact * 1.15 / max(gap, 0.01), running: running) }
        else { rate = Self.flurry; if waiting.count < 3 { waiting.append(m) } }
    }

    /// Begin, from wherever the last one had got to.
    private mutating func begin(_ m: Motion, hurry: Double, running: Double = 0) {
        if max(paws.x, paws.y) < 0.01 { raised = 1 }
        motion = m; phase = lerp(Self.lead, 0.036, running); fresh = true
        dash = lerp(1, 1.55, running)
        // Both arms at once is a bigger swing.
        rate = max(m == .pawBoth ? 0.75 : 1, min(Self.flurry, hurry))
        from = numbers
    }

    mutating func advance(_ dt: Double) {
        quiet += dt
        guard !from.isEmpty else { return }
        // Not before the last hit has been seen to land.
        if phase >= Self.contact, !waiting.isEmpty { begin(waiting.removeFirst(), hurry: Self.flurry) }
        if fresh { fresh = false } else { phase += dt * (phase < Self.contact ? min(Self.flurry, rate * dash) : rate) }
        let t = phase, now = Smack.at(motion, t), was = Smack.at(motion, 0).numbers
        var n = now.numbers
        func left(_ quick: Double) -> Double { (1 + quick * t) * exp(-quick * t) }
        for i in n.indices {
            switch i {
            case 0, 1:
                // A paw no longer wanted goes home in its own time; one that is, is out already.
                if i == 0 ? motion == .pawLeft : motion == .pawRight { n[i] += from[i] * left(45) }
                else if t < Self.contact { n[i] = max(n[i], from[i]) }
            // Clicking away, she stays by the dot instead of rocking to and fro.
            case 3: n[i] = 1 - (1 - n[i]) * (1 - from[i] * left(25))
            default: n[i] += (from[i] - was[i]) * left(i < 6 ? 45 : 700)
            }
        }
        numbers = n
        if t >= Self.over { from = []; numbers = Smack().numbers }
    }

    /// Out, down, hold, home. The swing is what you see of it from every side.
    static func at(_ m: Motion, _ t: Double) -> Smack {
        var s = Smack()
        let end = over, fall = clamp01((t - slams) / (contact - slams)), slam = fall * fall, home = span(t, letGo, end)
        let out = span(t, 0, thrown), on = out - home
        s.paws = Vec(m == .pawLeft ? 0 : on, m == .pawRight ? 0 : on)
        s.raised = 1 - slam
        s.near = span(t, slams, contact) - home
        s.hit = slam - home - 0.7 * out * (1 - slam)
        // Rings out like a struck spring.
        let since = max(0, t - contact)
        s.jolt = clamp01((t - contact + 0.004) / 0.004) * exp(-since * 20) * cos(since * 42) * (1 - span(t, end - 0.08, end))
        s.flash = span(t, contact - 0.003, contact) - span(t, contact + 0.06, contact + 0.13)
        s.burst = 1 - pow(1 - clamp01((t - contact) / 0.17), 3)
        return s
    }
}

extension Pose {
    /// Her, hitting `dot`, which is on screen from between her feet in cat units.
    func smacking(_ s: Smack, dot: Vec) -> Pose {
        let on = max(s.paws.x, s.paws.y)
        // The dot is at her feet, except at the top of the screen, where she stands up for it,
        // and hops when even that is not enough.
        let high = span(dot.y, 44, 84), way = max(-1, min(1, -dot.x / 14))
        var p = self
        if high > 0 {
            var up = Pose.upright
            up.turn = turn; up.crane = crane; up.trail = trail; up.spin = spin; up.look = look
            p = .mix(self, up, high * on)
        }
        p.lift += max(0, min(26, dot.y - 74)) * on
        p.squash *= 1 - 0.14 * s.jolt * (1 - high)

        // All her weight goes in behind the paw. In screen terms, so it works from every side.
        let both = min(s.paws.x, s.paws.y)
        // Never down and away from a dot she has to stretch up for.
        // Drawing back, she rears right up for it.
        let lean = lerp(s.hit < 0 ? Vec(-13, -15) : Vec(-10, -7), Vec(4, s.hit < 0 ? -4 : 1), min(1, high * 1.8)) * s.hit * (1 + 0.3 * both)
        p.sway = Vec(lean.x * way, lean.y)
        p.nod = way * (0.19 * s.hit + 0.13 * s.jolt) * (1 - 0.8 * high)
        p.head.y -= 5 * s.jolt
        p.hip.y += 3 * s.hit * (1 - high)
        p.ears -= 0.12 * s.hit + 0.2 * max(0, s.jolt)
        p.tail[2] += Vec(3, 2) * s.jolt
        p.tail[3] += Vec(7, -5) * s.hit + Vec(-12, 8) * s.jolt

        // Drawing back for it she leans away from her arm; with both out, neither way.
        let facing = span(abs(sin(turn)), 0.2, 0.6), apart = p.shoulder(0).x - p.shoulder(1).x
        func side(_ i: Int) -> Double { tanh((i == 0 ? apart : -apart) / 3) * facing }
        let off = (side(0) * s.paws.x + side(1) * s.paws.y) * s.raised
        p.sway.x -= 8 * off; p.nod += 0.17 * off

        // Pad and white edge together reach down to the middle of the dot, so half of it still shows.
        let pad = Vec(0, legR - 0.3 + Painter.edge)
        // Thrown out to its own side at the height of her shoulder. Side-on that would not show, so
        // there it goes up in front of her.
        func thrown(_ i: Int) -> Vec {
            p.shoulder(i) * Vec(1, p.squash) + Vec(p.shift, p.lift) + Vec(31 * side(i) - 42 * cos(turn) * (1 - facing), lerp(17, 21, facing))
        }
        p.reach = s.paws
        p.pawA = p.within(lerp(dot + pad + Vec(-3.5 * both, 0), thrown(0), s.raised), arm: 0)
        p.pawB = p.within(lerp(dot + pad + Vec(3.5 * both, 0), thrown(1), s.raised), arm: 1)
        p.struck = dot; p.smack = s.flash; p.burst = s.burst; p.jolt = s.jolt
        return p
    }

    /// How far all of her has to go for `dot`, so that her arm need not stretch to it.
    func lunge(_ s: Smack, dot: Vec) -> Vec {
        let way = max(-1, min(1, -dot.x / 14)), on = max(0.001, s.paws.x + s.paws.y)
        let top = (shoulder(0) * s.paws.x + shoulder(1) * s.paws.y) / on + Vec(shift - 10 * way, lift - 7)
        let arm = dot + Vec(0, legR + Painter.edge) - top, length = (arm * arm).sum().squareRoot()
        // With her back to you she would cover it with her head, so there she reaches up over it.
        let reach = lerp(31, 57, span(-sin(turn), 0.1, 0.7)) + 13 * span(-sin(turn), 0.75, 1)
        return arm * (max(0, length - reach) / max(1, length)) * s.near
    }

    /// A point on screen, in the space her bones are in, or as near to it as arm `i` goes.
    private func within(_ v: Vec, arm i: Int) -> Vec {
        let pivot = 22.0
        let q = Vec(v.x - shift, (v.y - lift - pivot * squash) / squash)
        let c = cos(spin), s = sin(spin)
        let to = Vec(q.x * c + q.y * s, q.y * c - q.x * s + pivot)
        let top = shoulder(i), arm = to - top, length = (arm * arm).sum().squareRoot()
        // Upside down in a roll she has further to go.
        return top + arm * min(1, (78 + 26 * (1 - cos(spin)) / 2) / max(1, length))
    }
}
