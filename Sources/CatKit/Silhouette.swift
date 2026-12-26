import CoreGraphics
import Foundation

/// Two circles and the skin stretched between them.
struct Bone {
    var a: Vec, b: Vec
    var ra: Double, rb: Double
    /// How far it melts into what is already there.
    var melt: Double
}

/// Melts bones into one outline: a distance field on a coarse grid, traced and smoothed.
/// This is what makes her read as one brushed ink shape instead of stacked parts.
enum Silhouette {
    static func path(_ bones: [Bone], cell: Double) -> CGPath {
        let out = CGMutablePath()
        guard !bones.isEmpty else { return out }
        var lo = Vec(repeating: .infinity), hi = Vec(repeating: -.infinity)
        for b in bones {
            let r = max(b.ra, b.rb) + b.melt
            lo = pointwiseMin(lo, pointwiseMin(b.a, b.b) - r)
            hi = pointwiseMax(hi, pointwiseMax(b.a, b.b) + r)
        }
        lo -= 2 * cell; hi += 2 * cell
        let w = Int((hi.x - lo.x) / cell) + 2, h = Int((hi.y - lo.y) / cell) + 2
        var field = [Double](repeating: 1e3, count: w * h)
        for b in bones { stamp(b, into: &field, w, h, lo, cell) }
        trace(field, w, h, lo, cell, into: out)
        return out
    }

    private static func stamp(_ b: Bone, into field: inout [Double], _ w: Int, _ h: Int, _ lo: Vec, _ cell: Double) {
        let reach = max(b.ra, b.rb) + b.melt + 2 * cell
        let from = (pointwiseMin(b.a, b.b) - reach - lo) / cell, to = (pointwiseMax(b.a, b.b) + reach - lo) / cell
        let x0 = max(0, Int(from.x)), x1 = min(w - 1, Int(to.x) + 1)
        let y0 = max(0, Int(from.y)), y1 = min(h - 1, Int(to.y) + 1)
        guard x0 <= x1, y0 <= y1 else { return }
        let ab = b.b - b.a
        let len = (ab * ab).sum().squareRoot()
        let u = len > 1e-6 ? ab / len : Vec(0, 1)
        let slope = len > 1e-6 ? (b.ra - b.rb) / len : 2
        let nested = abs(slope) >= 1
        let across = nested ? 0 : (1 - slope * slope).squareRoot()
        let (big, bigR) = b.ra >= b.rb ? (b.a, b.ra) : (b.b, b.rb)
        field.withUnsafeMutableBufferPointer { f in
            for j in y0...y1 {
                for i in x0...x1 {
                    let p = lo + Vec(Double(i), Double(j)) * cell
                    let d: Double
                    if nested {
                        let q = p - big
                        d = (q * q).sum().squareRoot() - bigR
                    } else {
                        let q = p - b.a
                        let y = (q * u).sum(), x = abs(q.x * u.y - q.y * u.x)
                        let k = y * across - x * slope
                        if k < 0 { d = (x * x + y * y).squareRoot() - b.ra }
                        else if k > across * len { d = (x * x + (y - len) * (y - len)).squareRoot() - b.rb }
                        else { d = x * across + y * slope - b.ra }
                    }
                    let old = f[j * w + i]
                    let m = max(b.melt - abs(old - d), 0)
                    f[j * w + i] = min(old, d) - (b.melt > 0 ? m * m / (4 * b.melt) : 0)
                }
            }
        }
    }

    /// Marching squares with the inside kept on the left, so every edge has one successor.
    private static func trace(_ f: [Double], _ w: Int, _ h: Int, _ lo: Vec, _ cell: Double, into out: CGMutablePath) {
        // Edge ids: 2n runs right from node n, 2n + 1 runs up from it.
        var next = [Int32](repeating: -1, count: 2 * w * h)
        var starts: [Int] = []
        for j in 0..<(h - 1) {
            for i in 0..<(w - 1) {
                let n = j * w + i
                let code = (f[n] < 0 ? 1 : 0) | (f[n + 1] < 0 ? 2 : 0) | (f[n + w + 1] < 0 ? 4 : 0) | (f[n + w] < 0 ? 8 : 0)
                if code == 0 || code == 15 { continue }
                let B = 2 * n, L = 2 * n + 1, T = 2 * (n + w), R = 2 * (n + 1) + 1
                func link(_ a: Int, _ b: Int) { next[a] = Int32(b); starts.append(a) }
                switch code {
                case 1: link(B, L)
                case 2: link(R, B)
                case 3: link(R, L)
                case 4: link(T, R)
                case 5: link(B, L); link(T, R)
                case 6: link(T, B)
                case 7: link(T, L)
                case 8: link(L, T)
                case 9: link(B, T)
                case 10: link(R, B); link(L, T)
                case 11: link(R, T)
                case 12: link(L, R)
                case 13: link(B, R)
                default: link(L, B)
                }
            }
        }
        func point(_ e: Int) -> Vec {
            let n = e / 2, up = e % 2 == 1, m = up ? n + w : n + 1
            let t = f[n] / (f[n] - f[m])
            return lo + (Vec(Double(n % w), Double(n / w)) + (up ? Vec(0, t) : Vec(t, 0))) * cell
        }
        for s in starts where next[s] >= 0 {
            var loop: [Vec] = []
            var e = s
            while next[e] >= 0 {
                loop.append(point(e))
                let to = Int(next[e])
                next[e] = -1
                e = to
            }
            guard loop.count > 3 else { continue }
            func mid(_ i: Int) -> CGPoint {
                let m = (loop[i % loop.count] + loop[(i + 1) % loop.count]) / 2
                return CGPoint(x: m.x, y: m.y)
            }
            out.move(to: mid(0))
            for i in 1...loop.count {
                let c = loop[i % loop.count]
                out.addQuadCurve(to: mid(i), control: CGPoint(x: c.x, y: c.y))
            }
            out.closeSubpath()
        }
    }
}

// Turning. The body swings around its own middle and is seen from a little above, so what is
// nearer sits lower: walking toward you her head leads and her rump rises behind it, walking
// away it is the other way about. The head is a ball: she is drawn three-quarter on
// (21° short of facing you), and eyes and ears sit at angles on it, so they travel across
// her face instead of being mirrored.
extension Pose {
    private static let threeQuarter = 21.0 * .pi / 180

    /// How much a step toward you moves down the screen: the sine of the camera's height.
    static let slope = 0.56

    /// How far along her a bend has got: her shoulders go a little of the way with her head.
    static let shoulders = 0.35, neck = 0.7
    /// The way her face points.
    var gaze: Double { turn + crane }

    /// A body point, `depth` toward you when she faces left. Side-on this is the flat drawing.
    /// `bend` is how much of the crane of her neck it follows.
    func seen(_ v: Vec, depth: Double = 0, bend: Double = 0) -> Vec { seen(v, depth: depth, at: turn + crane * bend) }

    private func seen(_ v: Vec, depth: Double, at turn: Double) -> Vec {
        let c = cos(turn), s = sin(turn)
        let near = -v.x * s + depth * c * s * s
        return Vec(v.x * c + depth * s, v.y - near * Self.slope)
    }

    /// The head's own angle: 0 looks at you.
    var yaw: Double {
        let full = 2 * Double.pi, q = Self.threeQuarter
        let a = gaze - full * floor(gaze / full)
        return a <= .pi ? -q + 2 * q * a / .pi : q + (full - 2 * q) * (a - .pi) / .pi
    }

    /// 1 with her back to you, easing to 0 by the time she is side-on.
    var leaving: Double { let s = max(0, -sin(turn)); return s * s }
    /// 1 facing you, easing to 0 by the time she is side-on.
    var coming: Double { let s = max(0, sin(turn)); return s * s }

    /// Head-local to body space, as seen. Walking away, her shoulders hide some of her neck.
    func onHead(_ x: Double, _ y: Double) -> Vec {
        let a = tilt * cos(gaze) + nod, c = cos(a), s = sin(a)
        let hidden = max(0, -sin(turn + crane * Self.neck))
        return seen(head, bend: Self.neck) + sway * 1.4 + Vec(x * c - y * s, x * s + y * c - 11 * hidden * hidden)
    }

    /// The middle of her tail, 0 at the rump to 1 at the tip. It curls to one side, which
    /// only shows from in front or behind.
    func alongTail(_ t: Double) -> Vec {
        let u = 1 - t
        // From behind, a tail held flat would only be a stub: she carries it up.
        let up = Vec(0, leaving * t * max(0, 74 - tail[3].y))
        return up + seen(tail[0] * (u * u * u) + tail[1] * (3 * u * u * t) + tail[2] * (3 * u * t * t) + tail[3] * (t * t * t),
                    depth: curl * t * t, at: turn - trail * t * t)
    }
    static func tailRadius(_ t: Double) -> Double { lerp(4.8, 2.6, t) }

    /// Where front leg `i` leaves her body, as seen.
    func shoulder(_ i: Int) -> Vec { seen(legs[i].top, depth: i == 0 ? -6.5 : 6.5, bend: Self.shoulders) + sway }

    var bones: [Bone] {
        var out: [Bone] = []
        let hip = seen(self.hip), chest = seen(self.chest, bend: Self.shoulders) + sway
        // End-on you see how round she is, haunches most of all.
        let end = sin(turn) * sin(turn), hipR = self.hipR * (1 + 0.22 * end), chestR = self.chestR * (1 + 0.08 * end)
        out.append(Bone(a: hip, b: chest, ra: hipR, rb: chestR, melt: 0))
        out.append(Bone(a: chest, b: onHead(cos(gaze), -6), ra: chestR * 0.86, rb: 10.5, melt: 9))
        out.append(Bone(a: onHead(-6.4, 0.2), b: onHead(6.4, 0.2), ra: 16.3, rb: 16.3, melt: 7))
        let fold = 1 - ears, across = cos(yaw), slide = sin(yaw)
        for side in [-1.0, 1.0] {
            let twitch = side < 0 ? earTwitch : 0
            let base = onHead(side * 11.8 * across + 1.4 * slide, 7.2)
            let tip = onHead(side * (14.4 + 8 * fold + 5 * twitch) * across + 8.4 * slide, 31 - 17 * fold - 3 * twitch)
            out.append(Bone(a: base, b: tip, ra: 10.5, rb: 2.1, melt: 3.5))
        }
        for (i, leg) in legs.enumerated() {
            let depth = (i % 2 == 0 ? -1 : 1) * (6.5 + (i < 2 ? 0 : 2.2) * end)
            let bend = i < 2 ? Self.shoulders : 0
            var top = seen(leg.top, depth: depth, bend: bend), foot = seen(leg.foot, depth: depth, bend: bend)
            if i < 2 { top += sway; foot = lerp(foot, i == 0 ? pawA : pawB, i == 0 ? reach.x : reach.y) }
            out.append(Bone(a: top, b: foot, ra: legR + 1.6, rb: legR - 0.3, melt: 2.5))
        }
        let n = 14
        for i in 0..<n {
            let t0 = Double(i) / Double(n), t1 = Double(i + 1) / Double(n)
            out.append(Bone(a: alongTail(t0), b: alongTail(t1), ra: Self.tailRadius(t0), rb: Self.tailRadius(t1), melt: i == 0 ? 6 : 1))
        }
        return out
    }
}
