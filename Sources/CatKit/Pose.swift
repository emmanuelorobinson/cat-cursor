import Foundation

/// Cat units: the floor is y = 0, up is positive, x = 0 is between her feet.
/// She is about 90 units tall and is drawn facing left.
public typealias Vec = SIMD2<Double>

@inline(__always) func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
@inline(__always) func lerp(_ a: Vec, _ b: Vec, _ t: Double) -> Vec { a + (b - a) * t }
@inline(__always) func clamp01(_ t: Double) -> Double { min(1, max(0, t)) }

/// Smooth 0 → 1 across `from`..`to`.
func span(_ t: Double, _ from: Double, _ to: Double) -> Double {
    let u = clamp01((t - from) / (to - from))
    return u * u * (3 - 2 * u)
}

/// 0 → 1 → 0 across `from`..`to`.
func bump(_ t: Double, _ from: Double, _ to: Double) -> Double {
    t <= from || t >= to ? 0 : sin(.pi * (t - from) / (to - from))
}

public struct Leg: Equatable {
    var top: Vec
    var foot: Vec
    init(_ tx: Double, _ ty: Double, _ fx: Double, _ fy: Double) {
        top = Vec(tx, ty)
        foot = Vec(fx, fy)
    }
}

/// One drawn moment of her. Only numbers, so any pose can ease into any other.
public struct Pose: Equatable {
    // Skeleton
    var hip = Vec(17, 28), hipR = 12.5
    var chest = Vec(-5, 29), chestR = 13.0
    var head = Vec(-14, 57), tilt = 0.0
    /// Front far, front near, back far, back near.
    var legs = [Leg(-9, 24, -13, 5), Leg(0, 24, 0, 5), Leg(13, 24, 13, 5), Leg(22, 24, 24, 5)]
    var legR = 5.4
    /// One cubic from her rump to the tip.
    var tail = [Vec(25, 34), Vec(34, 42), Vec(39, 58), Vec(34, 77)]
    /// How far the tip swings toward her near side.
    var curl = 13.0
    /// 1 = tall ears, less folds them down.
    var ears = 1.0
    var earTwitch = 0.0

    // Face
    var open = 1.0
    /// Shape of a closed eye: 1 a happy arch, −1 a sleeping curve.
    var smile = -1.0
    /// Unimpressed: the top half of each ring is cut flat.
    var bored = 0.0
    var dizzy = 0.0
    var look = Vec(0, 0)
    var mouth = 0.0

    // Hitting: these are places on screen, whichever way she faces.
    /// How far each front paw has gone from its own place to `pawA` and `pawB`, 0...1.
    var reach = Vec(0, 0), pawA = Vec(0, 0), pawB = Vec(0, 0)
    /// Her front half leaning, and her head tipping, anticlockwise.
    var sway = Vec(0, 0), nod = 0.0

    // Light pencil lines on the coat
    var crease = 1.0
    var shins = 0.0

    // The whole cat
    /// Which way she faces, in radians: 0 is left as drawn, π/2 toward you, π right, 3π/2 away.
    public var turn = 0.0
    /// Mid-turn she is not one stiff piece. How far her head has gone ahead of her hips, and how
    /// far the tip of her tail is still behind them, in the same radians.
    public var crane = 0.0, trail = 0.0
    public var spin = 0.0
    public var lift = 0.0
    public var shift = 0.0
    public var squash = 1.0
    var shadow = 34.0

    // Effects, 0...1
    var zees = 0.0, stars = 0.0, hearts = 0.0, bubble = 0.0, buzz = 0.0, spinner = 0.0
    /// The burst where a paw lands: how strong, how far it has spread, and where on screen.
    var smack = 0.0, burst = 0.0, struck = Vec(-34, -3)
    /// The knock of landing, 1 at impact and then ringing either side of 0.
    public var jolt = 0.0

    static func mix(_ a: Pose, _ b: Pose, _ t: Double) -> Pose {
        if t <= 0 { return a }
        if t >= 1 { return b }
        var p = b
        p.numbers = zip(a.numbers, b.numbers).map { lerp($0, $1, t) }
        return p
    }

    private static let scalars: [WritableKeyPath<Pose, Double>] = [
        \.hipR, \.chestR, \.tilt, \.legR, \.curl, \.ears, \.earTwitch, \.open, \.smile, \.bored, \.dizzy, \.mouth, \.crease, \.shins,
        \.turn, \.spin, \.lift, \.shift, \.squash, \.shadow,
        \.zees, \.stars, \.hearts, \.bubble, \.buzz, \.spinner, \.smack, \.burst, \.jolt, \.nod,
    ]
    private static let points: [WritableKeyPath<Pose, Vec>] = [\.hip, \.chest, \.head, \.look, \.struck, \.reach, \.pawA, \.pawB, \.sway]

    /// Everything about her as one list, for easing.
    var numbers: [Double] {
        get {
            var n: [Double] = []
            n.reserveCapacity(72)
            for k in Self.scalars { n.append(self[keyPath: k]) }
            for k in Self.points { let v = self[keyPath: k]; n.append(v.x); n.append(v.y) }
            for l in legs { n.append(l.top.x); n.append(l.top.y); n.append(l.foot.x); n.append(l.foot.y) }
            for v in tail { n.append(v.x); n.append(v.y) }
            return n
        }
        set {
            var i = 0
            func next() -> Double { i += 1; return newValue[i - 1] }
            for k in Self.scalars { self[keyPath: k] = next() }
            for k in Self.points { self[keyPath: k] = Vec(next(), next()) }
            for l in legs.indices { legs[l].top = Vec(next(), next()); legs[l].foot = Vec(next(), next()) }
            for t in tail.indices { tail[t] = Vec(next(), next()) }
        }
    }

    /// The nearest whole turns are invisible; drop them so nothing ever unwinds.
    mutating func unwind() {
        turn -= 2 * .pi * (turn / (2 * .pi)).rounded()
        spin -= 2 * .pi * (spin / (2 * .pi)).rounded()
    }
}

// MARK: - The poses she can hold

extension Pose {
    static let stand = Pose()

    static let sit: Pose = {
        var p = Pose()
        p.hip = Vec(9, 16); p.hipR = 17.5
        p.chest = Vec(-1, 31); p.chestR = 14
        p.head = Vec(-6, 62)
        p.legs = [Leg(-7, 27, -10, 6), Leg(1, 26, -1, 6), Leg(10, 12, 10, 6), Leg(14, 12, 17, 6)]
        p.legR = 6
        p.tail = [Vec(18, 7), Vec(32, 1), Vec(42, 9), Vec(56, 7)]
        p.crease = 0; p.shins = 1
        return p
    }()

    static let lie: Pose = {
        var p = Pose()
        p.hip = Vec(22, 15.5); p.hipR = 15.5
        p.chest = Vec(0, 14.5); p.chestR = 14.5
        p.head = Vec(-14, 22)
        p.legs = [Leg(-6, 10, -10, 6), Leg(2, 10, 0, 6), Leg(18, 10, 16, 6), Leg(26, 10, 28, 6)]
        p.tail = [Vec(35, 9), Vec(42, 1), Vec(26, 1), Vec(8, 4)]
        p.ears = 0.86
        p.shadow = 44
        return p
    }()

    /// Chest down, rump up, paws forward: a stretch, or about to pounce.
    static let bow: Pose = {
        var p = Pose()
        p.hip = Vec(18, 30); p.hipR = 11.5
        p.chest = Vec(-5, 17); p.chestR = 11.5
        p.head = Vec(-15, 33)
        p.legs = [Leg(-8, 13, -33, 6), Leg(-2, 11, -26, 4.8), Leg(14, 24, 14, 5), Leg(23, 24, 25, 5)]
        p.tail = [Vec(25, 36), Vec(33, 48), Vec(34, 64), Vec(31, 82)]
        p.shadow = 42
        return p
    }()

    /// Up on her back feet, front paws free.
    static let upright: Pose = {
        var p = Pose()
        p.hip = Vec(3, 21); p.hipR = 14.5
        p.chest = Vec(0, 36); p.chestR = 13
        p.head = Vec(-3, 65)
        p.legs = [Leg(-7, 41, -11, 29), Leg(8, 41, 11, 29), Leg(-3, 16, -7, 5), Leg(9, 16, 13, 5)]
        p.tail = [Vec(14, 14), Vec(27, 9), Vec(38, 14), Vec(43, 28)]
        p.crease = 0; p.shadow = 26
        return p
    }()

    static let ball: Pose = {
        var p = Pose()
        p.hip = Vec(4, 21); p.hipR = 20
        p.chest = Vec(-3, 22); p.chestR = 19
        p.head = Vec(-6, 29)
        p.legs = [Leg(-6, 18, -8, 14), Leg(2, 18, 0, 12), Leg(8, 18, 8, 12), Leg(12, 18, 12, 14)]
        p.tail = [Vec(18, 14), Vec(16, 4), Vec(4, 3), Vec(-6, 6)]
        p.ears = 0.62; p.shadow = 25
        return p
    }()

    /// Flat on her back with her feet in the air.
    static let toppled: Pose = {
        var p = Pose()
        p.hip = Vec(23, 13); p.hipR = 12.5
        p.chest = Vec(1, 13.5); p.chestR = 12.5
        p.head = Vec(-20, 17); p.tilt = 1.28
        p.legs = [Leg(2, 19, 1, 46), Leg(7, 18, 9, 43), Leg(23, 18, 24, 46), Leg(28, 17, 33, 42)]
        p.tail = [Vec(33, 9), Vec(45, 2), Vec(55, 7), Vec(68, 11)]
        p.crease = 0; p.dizzy = 1; p.shadow = 48
        return p
    }()

    /// `phase` in radians; one turn is one stride of all four feet.
    static func walk(_ phase: Double) -> Pose {
        var p = Pose()
        let home = [-11.0, 1.0, 13.0, 23.0]
        let beat = [0.0, .pi, .pi, 0.0]
        for i in 0..<4 {
            let a = phase + beat[i]
            p.legs[i].foot = Vec(home[i] + 7.5 * cos(a), 5 + max(0, sin(a)) * 6)
        }
        let bob = sin(2 * phase)
        p.hip.y += bob * 0.9; p.chest.y -= bob * 0.9
        p.head += Vec(0, bob * 1.5)
        p.tail[2].x += sin(phase) * 3; p.tail[3].x += sin(phase) * 7
        p.curl += sin(phase) * 7
        return p
    }

    /// A gallop with her whole body: long and low, reaching, then gathered up under herself with
    /// her back arched, her head rising and dipping and her tail streaming out behind.
    static func run(_ phase: Double) -> Pose {
        let u = (1 - cos(phase)) / 2, far = (1 - cos(phase - 0.6)) / 2, after = (1 - cos(phase - 1.1)) / 2
        var p = Pose()
        p.hip = lerp(Vec(27, 27), Vec(13, 35), u); p.hipR = lerp(10, 12, u)
        p.chest = lerp(Vec(-13, 32), Vec(-5, 26), u); p.chestR = lerp(11, 12, u)
        p.head = lerp(Vec(-29, 53), Vec(-19, 46), u); p.tilt = lerp(-0.06, 0.1, u)
        let out = [Leg(-17, 25, -46, 17), Leg(-11, 24, -39, 9), Leg(26, 22, 48, 8), Leg(31, 23, 55, 14)]
        let tuck = [Leg(-10, 21, 6, 9), Leg(-4, 21, 12, 6), Leg(10, 27, -9, 6), Leg(16, 27, -2, 9)]
        for i in 0..<4 {
            let k = i % 2 == 0 ? far : u
            p.legs[i].top = lerp(out[i].top, tuck[i].top, k)
            p.legs[i].foot = lerp(out[i].foot, tuck[i].foot, k)
        }
        // From her rump, wherever that has got to, and a little behind it in time.
        let rump = p.hip + Vec(p.hipR - 4, 3)
        p.tail = [rump, rump + Vec(12, 4), rump + Vec(23, lerp(12, 3, after)), rump + Vec(35, lerp(27, 1, after))]
        p.ears = 0.86; p.curl = 5
        p.lift = max(0, cos(phase - 0.5)) * 8
        p.shadow = lerp(46, 36, u)
        return p
    }

    /// Flat out: she flies stretched right out, gathers her feet under her, and is off again.
    static func leap(_ phase: Double) -> Pose {
        let u = (1 - cos(phase)) / 2
        var p = Pose()
        p.hip = lerp(Vec(29, 29), Vec(15, 33), u); p.hipR = lerp(9.5, 12, u)
        p.chest = lerp(Vec(-15, 29), Vec(-5, 27), u); p.chestR = lerp(10.5, 12, u)
        p.head = lerp(Vec(-33, 44), Vec(-20, 48), u); p.tilt = lerp(0.08, -0.04, u)
        let out = [Leg(-19, 24, -52, 23), Leg(-14, 22, -46, 15), Leg(29, 24, 60, 17), Leg(34, 25, 66, 25)]
        let tuck = [Leg(-9, 21, 9, 9), Leg(-3, 21, 15, 6), Leg(12, 26, -12, 6), Leg(18, 26, -5, 10)]
        for i in 0..<4 {
            p.legs[i].top = lerp(out[i].top, tuck[i].top, u)
            p.legs[i].foot = lerp(out[i].foot, tuck[i].foot, u)
        }
        // It starts at her rump, wherever that has got to.
        let rump = p.hip + Vec(p.hipR - 4, 3)
        p.tail = [rump, rump + Vec(14, 3), rump + Vec(26, lerp(6, 14, u)), rump + Vec(40, lerp(6, 24, u))]
        // Ears back in the wind.
        p.ears = 0.72; p.curl = 4; p.crease = 0.4
        p.lift = 13 * (1 - u); p.shadow = lerp(46, 34, u)
        return p
    }

    /// Heels dug in: front legs braced, sitting back against her own speed, tail thrown forward.
    static let skid: Pose = {
        var p = Pose()
        p.hip = Vec(17, 19); p.hipR = 14
        p.chest = Vec(-2, 27); p.chestR = 13
        p.head = Vec(-8, 54); p.tilt = -0.16
        p.legs = [Leg(-7, 22, -29, 6), Leg(1, 21, -22, 5), Leg(14, 15, 1, 5), Leg(22, 15, 9, 5)]
        p.tail = [Vec(27, 25), Vec(39, 38), Vec(37, 62), Vec(20, 80)]
        p.ears = 0.88; p.shadow = 42
        return p
    }()
}
