import AppKit
import QuartzCore
import SwiftUI
import SyncKit

// A step's mark: one small drawing for each kind of work an agent does,
// the lens for a search, the open book for a file it reads, the pencil on
// its pad for an edit, the cord and plug for another server's tool. While
// the step runs, the mark makes one gesture of that work on the Glint's
// beat (0.6 s into every 4), so the light over the verb and the mark move
// together; a step done stands still; a tick is written once as it lands,
// a failure shakes once, a request to you waves once and waits.
//
// Drawn the way Codex draws its Lottie icons, on Lucide's shapes (Albor:
// Yab's are on Central's, whose licence doesn't allow use outside Yab) in our
// 2 pt weight: every frame is geometry. A turn or a move is baked into the
// path, and what grows or shrinks (the lens turning edge-on, a folder's
// front falling open, a page turning over) moves its points, so the stroke
// never thins. The keyframes and curves of the marks Codex has too (its
// Search, Tasks, New chat, More, Library, Plugins, Projects, Memory and
// Thinking) are theirs, frame for frame at 60 fps; the rest keep its clock
// and curves. Each kind is sampled once into keyframes that Core Animation
// plays on the render server, so a running step costs the main thread
// nothing, as the face's poses do (FaceLayer).

/// A cubic Bézier timing curve, solved for x, as CSS's and Lottie's are.
struct StepCurve: Equatable {
    let x1: Double, y1: Double, x2: Double, y2: Double

    init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        self.x1 = x1; self.y1 = y1; self.x2 = x2; self.y2 = y2
    }

    func callAsFunction(_ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        let cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx
        let cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by
        func sx(_ t: Double) -> Double { ((ax * t + bx) * t + cx) * t }
        func sy(_ t: Double) -> Double { ((ay * t + by) * t + cy) * t }
        func dx(_ t: Double) -> Double { (3 * ax * t + 2 * bx) * t + cx }
        var t = x
        for _ in 0..<8 {
            let error = sx(t) - x
            if abs(error) < 1e-6 { return sy(t) }
            let slope = dx(t)
            if abs(slope) < 1e-6 { break }
            t -= error / slope
        }
        var low = 0.0, high = 1.0
        t = x
        for _ in 0..<40 {
            let value = sx(t)
            if abs(value - x) < 1e-6 { break }
            if x > value { low = t } else { high = t }
            t = (low + high) / 2
        }
        return sy(t)
    }

    /// Codex's own: in and out, out hard, in hard, a tick's, nearly even.
    static let both = StepCurve(0.33, 0, 0.67, 1)
    static let out = StepCurve(0.33, 0, 0, 1)
    static let inward = StepCurve(1, 0, 0.67, 1)
    static let tick = StepCurve(0.75, 0, 0.25, 1)
    static let even = StepCurve(0.17, 0.17, 0.83, 0.83)
    /// The lens turning edge-on, and back.
    static let flipIn = StepCurve(1, 0, 1, 1)
    static let flipOut = StepCurve(0, 0, 0, 1)
    /// A page lifting, and settling.
    static let lift = StepCurve(0.51, 0, 1, 1)
    static let soft = StepCurve(0.17, 0, 0.83, 1)
    static let settle = StepCurve(0, 0, 0.49, 1)
}

/// The value at frame `f` of keys (frame, value, the curve of the part
/// that starts there); before the first and after the last, held.
func stepKey(_ f: Double, _ keys: [(Double, [Double], StepCurve?)]) -> [Double] {
    guard let first = keys.first else { return [] }
    if f <= first.0 { return first.1 }
    for index in 0..<(keys.count - 1) {
        let (f0, v0, curve) = keys[index]
        let (f1, v1, _) = keys[index + 1]
        if f <= f1 {
            let p = f1 > f0 ? (f - f0) / (f1 - f0) : 1
            let q = curve.map { $0(p) } ?? p
            return zip(v0, v1).map { $0 + ($1 - $0) * q }
        }
    }
    return keys[keys.count - 1].1
}

func stepKey(_ f: Double, _ keys: [(Double, Double, StepCurve?)]) -> Double {
    stepKey(f, keys.map { ($0.0, [$0.1], $0.2) }).first ?? 0
}

// MARK: - geometry

/// Path data as the icons' SVGs have it (M L H V C A Z, either case), made
/// a CGPath; kept, since the same few are asked for again and again.
enum StepPaths {
    @MainActor private static var made: [String: CGPath] = [:]

    @MainActor static func svg(_ d: String) -> CGPath {
        if let hit = made[d] { return hit }
        let path = parse(d)
        made[d] = path
        return path
    }

    static func parse(_ d: String) -> CGPath {
        let path = CGMutablePath()
        var tokens: [String] = []
        var number = ""
        func flush() { if !number.isEmpty { tokens.append(number); number = "" } }
        for character in d {
            if character.isLetter, character != "e", character != "E" {
                flush(); tokens.append(String(character))
            } else if character == "-" {
                if let last = number.last, last == "e" || last == "E" { number.append(character) } else { flush(); number.append(character) }
            } else if character == "." {
                if number.contains(".") && !number.contains("e") { flush() }
                number.append(character)
            } else if character.isNumber || character == "e" || character == "E" {
                number.append(character)
            } else {
                flush()
            }
        }
        flush()
        var index = 0
        var command: Character = "M"
        var current = CGPoint.zero, start = CGPoint.zero
        func next() -> CGFloat { defer { index += 1 }; return CGFloat(Double(tokens[index]) ?? 0) }
        func hasNumber() -> Bool { index < tokens.count && !(tokens[index].first?.isLetter ?? false) }
        while index < tokens.count {
            if let letter = tokens[index].first, letter.isLetter { command = letter; index += 1 }
            let relative = command.isLowercase
            let base = relative ? current : .zero
            switch command.uppercased() {
            case "M":
                guard hasNumber() else { break }
                let point = CGPoint(x: base.x + next(), y: base.y + next())
                path.move(to: point); current = point; start = point
                command = relative ? "l" : "L"
            case "L":
                guard hasNumber() else { break }
                let point = CGPoint(x: base.x + next(), y: base.y + next())
                path.addLine(to: point); current = point
            case "H":
                guard hasNumber() else { break }
                let x = (relative ? current.x : 0) + next()
                current = CGPoint(x: x, y: current.y); path.addLine(to: current)
            case "V":
                guard hasNumber() else { break }
                let y = (relative ? current.y : 0) + next()
                current = CGPoint(x: current.x, y: y); path.addLine(to: current)
            case "C":
                guard hasNumber() else { break }
                let c1 = CGPoint(x: base.x + next(), y: base.y + next())
                let c2 = CGPoint(x: base.x + next(), y: base.y + next())
                let end = CGPoint(x: base.x + next(), y: base.y + next())
                path.addCurve(to: end, control1: c1, control2: c2); current = end
            case "A":
                guard hasNumber() else { break }
                let rx = next(), ry = next(), tilt = next(), large = next() != 0, sweep = next() != 0
                let end = CGPoint(x: base.x + next(), y: base.y + next())
                arc(path, from: current, to: end, rx: rx, ry: ry, tilt: tilt, large: large, sweep: sweep); current = end
            case "Z":
                path.closeSubpath(); current = start
                if hasNumber() { command = "L" }
            default:
                index += 1
            }
        }
        return path
    }

    /// An SVG arc (Lucide's paths are mostly arcs), as cubic curves of a
    /// quarter turn at most (the SVG spec's F.6.5, end points to centre).
    private static func arc(_ path: CGMutablePath, from a: CGPoint, to b: CGPoint, rx: CGFloat, ry: CGFloat, tilt: CGFloat, large: Bool, sweep: Bool) {
        guard a != b else { return }
        guard rx != 0, ry != 0 else { path.addLine(to: b); return }
        var rx = abs(rx), ry = abs(ry)
        let phi = tilt * .pi / 180, c = cos(phi), s = sin(phi)
        let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
        let x = c * dx + s * dy, y = -s * dx + c * dy
        let over = x * x / (rx * rx) + y * y / (ry * ry)
        if over > 1 { rx *= over.squareRoot(); ry *= over.squareRoot() }
        let under = rx * rx * y * y + ry * ry * x * x
        let k = max(0, (rx * rx * ry * ry - under) / under).squareRoot() * (large == sweep ? -1 : 1)
        let cx = k * rx * y / ry, cy = -k * ry * x / rx
        let middle = CGPoint(x: c * cx - s * cy + (a.x + b.x) / 2, y: s * cx + c * cy + (a.y + b.y) / 2)
        let first = atan2((y - cy) / ry, (x - cx) / rx)
        var sweepBy = atan2((-y - cy) / ry, (-x - cx) / rx) - first
        if sweep, sweepBy < 0 { sweepBy += 2 * .pi }
        if !sweep, sweepBy > 0 { sweepBy -= 2 * .pi }
        let parts = max(1, Int((abs(sweepBy) / (.pi / 2) - 1e-4).rounded(.up)))
        let step = sweepBy / CGFloat(parts), h = 4 / 3 * tan(step / 4)
        func at(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            CGPoint(x: middle.x + c * rx * u - s * ry * v, y: middle.y + s * rx * u + c * ry * v)
        }
        for i in 0..<parts {
            let p = first + step * CGFloat(i), q = p + step
            path.addCurve(to: i == parts - 1 ? b : at(cos(q), sin(q)),
                          control1: at(cos(p) - h * sin(p), sin(p) + h * cos(p)),
                          control2: at(cos(q) + h * sin(q), sin(q) - h * cos(q)))
        }
    }

    /// A turn by `degrees` about a point, clockwise as the grid is drawn.
    static func turn(_ degrees: Double, _ x: Double, _ y: Double) -> CGAffineTransform {
        CGAffineTransform(translationX: -x, y: -y)
            .concatenating(CGAffineTransform(rotationAngle: degrees * .pi / 180))
            .concatenating(CGAffineTransform(translationX: x, y: y))
    }

    static func move(_ x: Double, _ y: Double) -> CGAffineTransform { CGAffineTransform(translationX: x, y: y) }

    static func moved(_ path: CGPath, _ transform: CGAffineTransform) -> CGPath {
        var transform = transform
        return path.copy(using: &transform) ?? path
    }

    /// A polygon's corners rounded, Lottie's way: each cut back its radius
    /// (at most half each side) and joined by a quarter circle's curve.
    static func rounded(_ points: [CGPoint], _ radii: [CGFloat], closed: Bool) -> CGPath {
        let path = CGMutablePath()
        let n = points.count
        guard n > 1 else { return path }
        let k: CGFloat = 0.5523
        func corner(_ i: Int) -> (CGPoint, CGPoint, CGPoint, CGPoint) {
            let v = points[i], a = points[(i - 1 + n) % n], b = points[(i + 1) % n]
            let da = CGPoint(x: a.x - v.x, y: a.y - v.y), db = CGPoint(x: b.x - v.x, y: b.y - v.y)
            let la = max(1e-6, hypot(da.x, da.y)), lb = max(1e-6, hypot(db.x, db.y))
            let c = min(radii[i % radii.count], la / 2, lb / 2)
            let ua = CGPoint(x: da.x / la, y: da.y / la), ub = CGPoint(x: db.x / lb, y: db.y / lb)
            func at(_ u: CGPoint, _ s: CGFloat) -> CGPoint { CGPoint(x: v.x + u.x * s, y: v.y + u.y * s) }
            return (at(ua, c), at(ua, c * (1 - k)), at(ub, c * (1 - k)), at(ub, c))
        }
        if closed {
            path.move(to: corner(0).3)
            for i in 1...n {
                let c = corner(i % n)
                path.addLine(to: c.0)
                path.addCurve(to: c.3, control1: c.1, control2: c.2)
            }
            path.closeSubpath()
        } else {
            path.move(to: points[0])
            for i in 1..<(n - 1) {
                let c = corner(i)
                path.addLine(to: c.0)
                path.addCurve(to: c.3, control1: c.1, control2: c.2)
            }
            path.addLine(to: points[n - 1])
        }
        return path
    }

    /// The first `g` (0...1) of a polyline: a tick being written. Always
    /// as many segments, the ones not reached yet folded onto its tip, so
    /// one frame's path eases into the next's.
    static func partial(_ points: [CGPoint], _ g: Double) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        let lengths = zip(points, points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        var left = lengths.reduce(0, +) * CGFloat(max(0, min(1, g)))
        var tip = first
        for (i, length) in lengths.enumerated() {
            if left > 0 {
                let q = min(1, left / max(length, 1e-6))
                let a = points[i], b = points[i + 1]
                tip = CGPoint(x: a.x + (b.x - a.x) * q, y: a.y + (b.y - a.y) * q)
                left -= length
            }
            path.addLine(to: tip)
        }
        return path
    }

    static func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, turned degrees: Double = 0) -> CGPath {
        let path = CGPath(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2), transform: nil)
        return degrees == 0 ? path : moved(path, turn(degrees, cx, cy))
    }

    static func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x1, y: y1))
        path.addLine(to: CGPoint(x: x2, y: y2))
        return path
    }
}

/// One stroke of a mark at one frame, on the 24-point grid.
struct StepStroke: Equatable {
    var path: CGPath
    var opacity: Double = 1
    /// Filled rather than stroked: the face's eyes.
    var fill = false
    /// A square cap.
    var square = false
}

// MARK: - the marks

// The marks themselves are SyncKit's (StepArt), the iPhone's too; how each
// moves and is drawn is the Mac's.
extension StepArt {
    /// The gesture's length, in frames at 60 a second.
    var frames: Double {
        switch self {
        case .readFile: return 90
        case .command: return 160
        case .wait: return 180
        case .memory: return 70
        case .hand: return 54
        case .key, .eye: return 46
        case .dialog: return 38
        case .plan, .close: return 34
        case .download, .upload, .code, .fill: return 30
        case .fail: return 24
        case .done: return 22
        case .think: return 12
        default: return 40
        }
    }

    /// Plays once, as it lands, rather than on every beat: a tick, a
    /// failure, a request to you.
    var once: Bool { self == .done || self == .fail || self == .hand }

    /// Where it rests: the start of its gesture, or the end of one that
    /// plays once (a tick written).
    var rest: Double { self == .done || self == .fail ? frames : 0 }

    @MainActor func draw(_ f: Double) -> [StepStroke] {
        typealias P = StepPaths
        func svg(_ d: String) -> CGPath { P.svg(d) }
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> CGPath {
            CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
        }
        let file = "M6 22a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h8a2.4 2.4 0 0 1 1.704.706l3.588 3.588A2.4 2.4 0 0 1 20 8v12a2 2 0 0 1-2 2z", fold = "M14 2v5a1 1 0 0 0 1 1h5"
        let q = StepCurve.both, out = StepCurve.out, inward = StepCurve.inward
        switch self {
        case .search:
            let s = stepKey(f, [(0, 100, StepCurve.flipIn), (10.256, 1, StepCurve.flipOut), (20, 100, nil)])
            return [StepStroke(path: P.ellipse(11, 11, max(0.08, 8 * s / 100), 8, turned: -45)),
                    StepStroke(path: svg("m21 21-4.34-4.34"))]
        case .history:
            let a = stepKey(f, [(0, 0, out), (40, 360, nil)])
            return [StepStroke(path: svg("M3 3v5h5")),
                    StepStroke(path: svg("M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8")),
                    StepStroke(path: svg("M12 12l4 2")),
                    StepStroke(path: P.moved(svg("M12 12V7"), P.turn(a, 12, 12)))]
        case .edit:
            let r = stepKey(f, [(0, 0, q), (14, 6, q), (26, -6, q), (39, 0, nil)])
            let i = max(0, min(38.999, f)), a = Int(i), t = i - Double(a)
            let d = (StepArt.drift[a].0 + (StepArt.drift[a + 1].0 - StepArt.drift[a].0) * t,
                     StepArt.drift[a].1 + (StepArt.drift[a + 1].1 - StepArt.drift[a].1) * t)
            let pencil = svg("M18.375 2.625a1 1 0 0 1 3 3l-9.013 9.014a2 2 0 0 1-.853.505l-2.873.84a.5.5 0 0 1-.62-.62l.84-2.873a2 2 0 0 1 .506-.852z")
            return [StepStroke(path: svg("M12 3H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7")),
                    StepStroke(path: P.moved(pencil, P.turn(r, 8, 16).concatenating(P.move(d.0, d.1))))]
        case .type:
            return [(0.0, 13.0, 27.0, 5.0), (7, 20, 34, 12), (13, 26, 40, 19)].map { a, b, c, x in
                let y = stepKey(f, [(a, 0, out), (b, -3.64, inward), (c, 0, nil)])
                return StepStroke(path: P.ellipse(x, 12 + y, 1, 1))
            }
        case .skill:
            let r = stepKey(f, [(0, 0, inward), (14, 10, out), (26, 19.47, q), (39, 0, nil)])
            let x = stepKey(f, [(0, 0, inward), (14, -1.46, out), (26, 0.6, q), (39, 0, nil)])
            let leaning = svg("M20.4 18.9c.2.5-.1 1.1-.6 1.3l-1.9.7c-.5.2-1.1-.1-1.3-.6L11.1 5.1c-.2-.5.1-1.1.6-1.3l1.9-.7c.5-.2 1.1.1 1.3.6Z")
            return [StepStroke(path: box(3, 3, 8, 18, 1)), StepStroke(path: svg("M7 3v18")),
                    StepStroke(path: P.moved(leaning, P.turn(r, 15.75, 12).concatenating(P.move(x, 0))))]
        case .mcp:
            // The plug rocks in its place; its cord, held at the foot, bends after it.
            let r = stepKey(f, [(0, 0, out), (20, -20, out), (30, 5, out), (39, 0, nil)])
            let y = stepKey(f, [(0, 0, out), (20, -1.2, out), (30, 0.4, out), (39, 0, nil)])
            let held = P.turn(r, 12, 17).concatenating(P.move(0, y))
            let foot = pt(12, 17).applying(held), bend = pt(12, 19).applying(held)
            let cord = CGMutablePath()
            cord.move(to: foot)
            cord.addCurve(to: pt(12, 22), control1: bend, control2: pt(12, 20.5))
            return [StepStroke(path: cord),
                    StepStroke(path: P.moved(svg("M17 8a1 1 0 0 1 1 1v4a4 4 0 0 1-4 4h-4a4 4 0 0 1-4-4V9a1 1 0 0 1 1-1z"), held)),
                    StepStroke(path: P.moved(svg("M15 8V2M9 8V2"), held))]
        case .folder:
            let u = stepKey(f, [(0, 0, out), (20, 1, out), (39, 0, nil)])
            func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * u }
            let x = mix(22, 20)
            return [StepStroke(path: P.rounded([pt(x, 10), pt(x, 6), pt(10.9, 6), pt(9, 3), pt(2, 3), pt(2, 20), pt(4, 20)], [0, 2, 1.2, 1.2, 2, 2, 0], closed: false)),
                    StepStroke(path: P.rounded([pt(mix(2, 7.9), 10), pt(mix(22, 22.6), 10), pt(mix(22, 20), 20), pt(mix(2, 3.2), 20)], [0.6, 1.6, 2, 2], closed: true))]
        case .readFile:
            var strokes = [
                StepStroke(path: svg("M3 18a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h5a4 4 0 0 1 4 4 4 4 0 0 1 4-4h5a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1h-6a3 3 0 0 0-3 3 3 3 0 0 0-3-3z")),
                StepStroke(path: svg("M12 7v14")),
            ]
            // Three pages over: each lifts slowly, crosses the spine fast and
            // settles; the third lands quicker, as in Codex's Memory.
            for (a, c, e) in [(0.0, 20.0, 45.0), (25, 45, 70), (41, 61, 79)] {
                let k = (e - c) / 25
                // Out of its turn it lies flat on one side, unseen, in the
                // same shape, so the next frame eases from it.
                let s = f < a ? [1.0, 0, 0] : f > e ? [-1.0, 0, 0] : f <= c
                    ? stepKey(f, [(a, [1, 0, 0], StepCurve.lift), (a + (c - a) * 0.8, [0.64, 3, 2.3], StepCurve.even), (a + (c - a) * 0.933, [0.2, 4.4, 2.2], StepCurve.even), (c, [0.04, 4.5, 2.4], nil)])
                    : stepKey(f, [(c, [-0.04, 4.5, 2.4], StepCurve.even), (c + 1.67 * k, [-0.2, 4.4, 2.2], StepCurve.soft), (c + 5 * k, [-0.64, 3, 2.3], StepCurve.settle), (e, [-1, 0, 0], nil)])
                // The book's own right half, narrowed to the spine, over and out, its edge lifted.
                let turn = CGAffineTransform(a: s[0], b: -s[1] / 20, c: 0, d: 1, tx: 12 - 12 * s[0], ty: 12 * s[1] / 20)
                strokes.append(StepStroke(path: P.moved(svg("M12 21a3 3 0 0 1 3-3h6a1 1 0 0 0 1-1V4a1 1 0 0 0-1-1h-5a4 4 0 0 0-4 4"), turn),
                                          opacity: f < a || f > e ? 0 : 1))
            }
            return strokes
        case .command:
            let keys = (0...8).map { (Double($0) * 20, $0 % 2 == 0 ? 1.0 : 0.0, Optional(StepCurve.even)) }
            return [StepStroke(path: svg("m4 17 6-6-6-6")),
                    StepStroke(path: svg("M12 19h8"), opacity: stepKey(f, keys))]
        case .wait:
            let a = stepKey(f, [(0, 0, StepCurve.tick), (180, -180, nil)])
            return [StepStroke(path: P.moved(svg("M5 22h14M5 2h14M17 22v-4.172a2 2 0 0 0-.586-1.414L12 12l-4.414 4.414A2 2 0 0 0 7 17.828V22M7 2v4.172a2 2 0 0 0 .586 1.414L12 12l4.414-4.414A2 2 0 0 0 17 6.172V2"), P.turn(a, 12, 12)))]
        case .readPage, .pdf:
            let isPage = self == .readPage
            let sheet = isPage
                ? [StepStroke(path: box(4, 2, 16, 20, 2))]
                : [StepStroke(path: svg(file)), StepStroke(path: svg(fold))]
            let lines: [(Double, Double, Double)] = isPage ? [(7, 16, 0), (12, 16, 4), (17, 12, 8)] : [(13, 16, 0), (17, 16, 5)]
            return sheet + lines.map { y, x2, o in
                // Taken back, then written again, one after another.
                let g = stepKey(f, [(0, 1, inward), (8, 0, nil), (8 + o, 0, out), (24 + o + (isPage ? 0 : 2), 1, nil)])
                return StepStroke(path: P.line(8, y, 8 + (x2 - 8) * g, y), opacity: g > 0.04 ? 1 : 0)
            }
        case .open:
            let s = stepKey(f, [(0, 1, q), (13, 0, q), (26, 1, nil)])
            let lens = CGAffineTransform(translationX: -12, y: 0).concatenating(CGAffineTransform(scaleX: max(0.015, s), y: 1)).concatenating(P.move(12, 0))
            return [StepStroke(path: P.ellipse(12, 12, 10, 10)),
                    StepStroke(path: svg("M2 12h20")),
                    StepStroke(path: P.moved(svg("M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20"), lens))]
        case .click:
            let t = stepKey(f, [(0, 0, q), (6, 1, q), (16, 0, nil)])
            var strokes = [StepStroke(path: P.moved(svg("M9.037 9.69a.498.498 0 0 1 .653-.653l11 4.5a.5.5 0 0 1-.074.949l-4.349 1.041a1 1 0 0 0-.74.739l-1.04 4.35a.5.5 0 0 1-.95.074z"), P.move(-0.9 * t, -0.9 * t)))]
            let rays = [((12.0, 6.0), (14.0, 4.1)), ((8.0, 5.1), (7.2, 2.2)), ((5.1, 8.0), (2.2, 7.2)), ((6.0, 12.0), (4.1, 14.0))]
            for (i, ray) in rays.enumerated() {
                let d = Double(i)
                let g = stepKey(f, [(0, 1, inward), (6, 0, nil), (6 + d, 0, out), (20 + d, 1.2, q), (32 + d, 1, nil)])
                let (inner, outer) = ray
                func along(_ s: Double) -> (Double, Double) { (inner.0 + (outer.0 - inner.0) * s, inner.1 + (outer.1 - inner.1) * s) }
                let a = along(max(0, g - 1)), b = along(g)
                strokes.append(StepStroke(path: P.line(a.0, a.1, b.0, b.1), opacity: min(1, g * 4)))
            }
            return strokes
        case .point:
            let v = stepKey(f, [(0, 0, q), (10, 1, out), (34, 0, nil)])
            return [StepStroke(path: P.moved(svg("M4.037 4.688a.495.495 0 0 1 .651-.651l16 6.5a.5.5 0 0 1-.063.947l-6.124 1.58a2 2 0 0 0-1.438 1.435l-1.579 6.126a.5.5 0 0 1-.947.063z"), P.move(1.6 * v, 1.6 * v)))]
        case .scroll:
            let w = stepKey(f, [(0, 0, out), (13, 2.4, inward), (27, 0, nil)])
            let o = stepKey(f, [(0, 1, out), (13, 0.3, inward), (27, 1, nil)])
            return [StepStroke(path: box(5, 2, 14, 20, 7)),
                    StepStroke(path: P.line(12, 6 + w, 12, 10 + w), opacity: o)]
        case .shot:
            let v = stepKey(f, [(0, 0, q), (12, 1, out), (30, 0, nil)])
            let corners = [("M3 7V5a2 2 0 0 1 2-2h2", 1.0, 1.0), ("M17 3h2a2 2 0 0 1 2 2v2", -1, 1), ("M21 17v2a2 2 0 0 1-2 2h-2", -1, -1), ("M7 21H5a2 2 0 0 1-2-2v-2", 1, -1)]
            return corners.map { d, x, y in StepStroke(path: P.moved(svg(d), P.move(x * v, y * v))) }
                + [StepStroke(path: P.ellipse(12, 12, 3, 3), opacity: stepKey(f, [(8, 1, q), (12, 0.1, q), (18, 1, nil)]))]
        case .mail:
            let y = stepKey(f, [(0, 0, q), (12, -1.5, q), (28, 0.18, q), (39, 0, nil)])
            let r = stepKey(f, [(0, 0, q), (12, -5, q), (28, 1, q), (39, 0, nil)])
            let m = stepKey(f, [(0, 13.4, q), (12, 11.4, q), (28, 13.6, q), (39, 13.4, nil)])
            let carry = P.turn(r, 12, 12).concatenating(P.move(0, y))
            return [StepStroke(path: P.moved(box(2, 4, 20, 16, 2), carry)),
                    StepStroke(path: P.moved(P.rounded([pt(2, 7), pt(12, m), pt(22, 7)], [0, 2, 0], closed: false), carry))]
        case .send:
            let d = f < 18 ? stepKey(f, [(0, 0, inward), (18, 9, nil)]) : stepKey(f, [(18, -9, out), (40, 0, nil)])
            let o = f < 18 ? stepKey(f, [(0, 1, inward), (18, 0, nil)]) : stepKey(f, [(18, 0, out), (40, 1, nil)])
            return [StepStroke(path: P.moved(svg("M14.536 21.686a.5.5 0 0 0 .937-.024l6.5-19a.496.496 0 0 0-.635-.635l-19 6.5a.5.5 0 0 0-.024.937l7.93 3.18a2 2 0 0 1 1.112 1.11zM21.854 2.147l-10.94 10.939"), P.move(d, -d)), opacity: o)]
        case .hand:
            let a = stepKey(f, [(0, 0, q), (13, -18, q), (27, 14, q), (40, -8, q), (54, 0, nil)])
            return [StepStroke(path: P.moved(svg("M18 11V6a2 2 0 0 0-2-2a2 2 0 0 0-2 2M14 10V4a2 2 0 0 0-2-2a2 2 0 0 0-2 2v2M10 10.5V6a2 2 0 0 0-2-2a2 2 0 0 0-2 2v8M18 8a2 2 0 1 1 4 0v6a8 8 0 0 1-8 8h-2c-2.8 0-4.5-.86-5.99-2.34l-3.6-3.6a2 2 0 0 1 2.83-2.82L7 15"), P.turn(a, 12, 21)))]
        case .key:
            let a = stepKey(f, [(0, 0, StepCurve.tick), (20, -35, nil), (28, -35, StepCurve.tick), (46, 0, nil)])
            let turned = P.turn(a, 15.5, 8.5)
            return [StepStroke(path: P.moved(P.ellipse(16.5, 7.5, 0.5, 0.5), turned)),
                    StepStroke(path: P.moved(svg("M2.586 17.414A2 2 0 0 0 2 18.828V21a1 1 0 0 0 1 1h3a1 1 0 0 0 1-1v-1a1 1 0 0 1 1-1h1a1 1 0 0 0 1-1v-1a1 1 0 0 1 1-1h.172a2 2 0 0 0 1.414-.586l.814-.814a6.5 6.5 0 1 0-4-4z"), turned))]
        case .eye:
            let c = stepKey(f, [(0, 0, nil), (34, 0, q), (39, 1, q), (46, 0, nil)])
            // Lucide's lids are arcs of 10.75; as one curve each, so they can fall.
            let up = 2.76 + (17.5 - 2.76) * c, low = 21.24 + (19 - 21.24) * c
            let lid = CGMutablePath()
            lid.move(to: pt(2.062, 11.652))
            lid.addCurve(to: pt(21.938, 11.652), control1: pt(5.71, up), control2: pt(18.29, up))
            lid.addCurve(to: pt(21.938, 12.348), control1: pt(22.02, 11.876), control2: pt(22.02, 12.124))
            lid.addCurve(to: pt(2.062, 12.348), control1: pt(18.29, low), control2: pt(5.71, low))
            lid.addCurve(to: pt(2.062, 11.652), control1: pt(1.98, 12.124), control2: pt(1.98, 11.876))
            lid.closeSubpath()
            let look = stepKey(f, [(0, 0, q), (12, 1.6, q), (24, -1.2, q), (34, 0, nil)])
            return [StepStroke(path: lid), StepStroke(path: P.ellipse(12 + look, 12, 3, 3), opacity: 1 - c)]
        case .robot:
            let a = stepKey(f, [(0, 0, q), (14, -7, q), (28, 4, q), (40, 0, nil)])
            let ry = stepKey(f, [(0, 1, nil), (18, 1, q), (21, 0.02, q), (25, 1, nil)])
            let tilt = P.turn(a, 12, 20)
            return [StepStroke(path: P.moved(box(4, 8, 16, 12, 2), tilt)),
                    StepStroke(path: P.moved(svg("M12 8V4H8M2 14h2M20 14h2"), tilt)),
                    StepStroke(path: P.moved(P.line(9, 14 - ry, 9, 14 + ry), tilt)),
                    StepStroke(path: P.moved(P.line(15, 14 - ry, 15, 14 + ry), tilt))]
        case .memory:
            // The folds light up in turn, left and right, on the stagger of
            // Codex's Memory pages.
            let order = [2, 0, 1, 3, 4, 5, 6, 7]
            return StepArt.brain.enumerated().map { index, d in
                let d0 = Double(order.firstIndex(of: index) ?? 0) * 6
                return StepStroke(path: svg(d), opacity: stepKey(f, [(d0, 1, q), (d0 + 8, 0.25, q), (d0 + 22, 1, nil)]))
            }
        case .download:
            let y = stepKey(f, [(0, 0, out), (13, 2.2, inward), (27, 0, nil)])
            return [StepStroke(path: svg("M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4")),
                    StepStroke(path: P.moved(svg("M12 15V3M7 10l5 5 5-5"), P.move(0, y)))]
        case .upload:
            let y = stepKey(f, [(0, 0, out), (13, -2.4, inward), (27, 0, nil)])
            return [StepStroke(path: svg("M4 14.899A7 7 0 1 1 15.71 8h1.79a4.5 4.5 0 0 1 2.5 8.242")),
                    StepStroke(path: P.moved(svg("M12 13v8M8 17l4-4 4 4"), P.move(0, y)))]
        case .code:
            let v = 1.8 * stepKey(f, [(0, 0, out), (14, 1, inward), (30, 0, nil)])
            return [StepStroke(path: P.moved(svg("m18 16 4-4-4-4"), P.move(-v, 0))),
                    StepStroke(path: P.moved(svg("m6 8-4 4 4 4"), P.move(v, 0))),
                    StepStroke(path: svg("m14.5 4-5 16"))]
        case .fill:
            let g = stepKey(f, [(0, 1, inward), (8, 0, nil), (10, 0, out), (30, 1, nil)])
            return [StepStroke(path: svg(file)), StepStroke(path: svg(fold)),
                    StepStroke(path: P.partial([pt(9, 15), pt(11, 17), pt(15, 13)], g), opacity: g > 0.02 ? 1 : 0)]
        case .plan:
            return [StepStroke(path: svg("M13 5h8M13 12h8M13 19h8"))] + [[pt(3, 7), pt(5, 9), pt(9, 5)], [pt(3, 17), pt(5, 19), pt(9, 15)]].enumerated().map { i, points in
                let o = Double(i) * 8
                let g = stepKey(f, [(o, 1, inward), (o + 7, 0, nil), (o + 8, 0, out), (o + 26, 1, nil)])
                return StepStroke(path: P.partial(points, g), opacity: g > 0.02 ? 1 : 0)
            }
        case .dialog:
            let y = stepKey(f, [(0, 0, q), (12, -1, q), (26, 0.2, q), (38, 0, nil)])
            let r = stepKey(f, [(0, 0, q), (12, -5, q), (26, 1.5, q), (38, 0, nil)])
            return [StepStroke(path: P.moved(svg("M2.992 16.342a2 2 0 0 1 .094 1.167l-1.065 3.29a1 1 0 0 0 1.236 1.168l3.413-.998a2 2 0 0 1 1.099.092 10 10 0 1 0-4.777-4.719"), P.turn(r, 4, 20).concatenating(P.move(0, y))))]
        case .close:
            let g = stepKey(f, [(0, 1, inward), (10, 0, nil), (16, 0, out), (32, 1, nil)])
            let d = -4 * stepKey(f, [(0, 0, inward), (10, 1, nil), (16, 1, out), (32, 0, nil)])
            // The first tab goes, the others close up, and all come back.
            return [StepStroke(path: box(2, 4, 20, 16, 2)),
                    StepStroke(path: svg("M6 8h.01"), opacity: g),
                    StepStroke(path: P.moved(svg("M10 8h.01M14 8h.01"), P.move(d, 0)), opacity: 1)]
        case .think:
            let h = stepKey(f, [(0, 4.5, q), (5, 0.8, q), (10, 4.5, nil)])
            func eye(_ x: Double) -> CGPath { CGPath(roundedRect: CGRect(x: x, y: 11 - h / 2, width: 2, height: h), cornerWidth: min(1, h / 2), cornerHeight: min(1, h / 2), transform: nil) }
            return [StepStroke(path: P.ellipse(12, 12, 9, 9)), StepStroke(path: eye(8.5), fill: true), StepStroke(path: eye(13.5), fill: true)]
        case .done:
            let g = stepKey(f, [(0, 0, out), (22, 1, nil)])
            return [StepStroke(path: P.partial([pt(4, 12), pt(9, 17), pt(20, 6)], g), opacity: g > 0.02 ? 1 : 0)]
        case .fail:
            let x = stepKey(f, [(0, 0, nil), (4, -1.8, nil), (8, 1.6, nil), (12, -1, nil), (16, 0.6, nil), (20, 0, nil)])
            let a = stepKey(f, [(4, 0, out), (16, 1, nil)]), b = stepKey(f, [(8, 0, out), (20, 1, nil)])
            let shake = P.move(x, 0)
            return [StepStroke(path: P.moved(P.ellipse(12, 12, 10, 10), shake)),
                    StepStroke(path: P.moved(P.partial([pt(15, 9), pt(9, 15)], a), shake), opacity: a > 0.02 ? 1 : 0),
                    StepStroke(path: P.moved(P.partial([pt(9, 9), pt(15, 15)], b), shake), opacity: b > 0.02 ? 1 : 0)]
        }
    }

    /// Lucide's brain, fold by fold.
    static let brain = [
        "M12 18V5",
        "M15 13a4.17 4.17 0 0 1-3-4 4.17 4.17 0 0 1-3 4",
        "M17.598 6.5A3 3 0 1 0 12 5a3 3 0 1 0-5.598 1.5",
        "M17.997 5.125a4 4 0 0 1 2.526 5.77",
        "M6.003 5.125a4 4 0 0 0-2.526 5.77",
        "M18 18a4 4 0 0 0 2-7.464",
        "M6 18a4 4 0 0 1-2-7.464",
        "M19.967 17.483A4 4 0 1 1 12 18a4 4 0 1 1-7.967-.517",
    ]

    /// The pencil's drift in Codex's New chat, frame by frame, on our grid:
    /// a small loop, up and to the right and back.
    static let drift: [(Double, Double)] = [
        (0, 0), (-0.006, -0.011), (-0.028, -0.044), (-0.06, -0.102), (-0.102, -0.184), (-0.15, -0.292), (-0.2, -0.425), (-0.247, -0.589),
        (-0.281, -0.779), (-0.292, -0.991), (-0.265, -1.223), (-0.192, -1.462), (-0.066, -1.694), (0.112, -1.908), (0.328, -2.093), (0.64, -2.273),
        (0.986, -2.363), (1.339, -2.35), (1.678, -2.238), (1.979, -2.044), (2.231, -1.787), (2.424, -1.483), (2.549, -1.142), (2.591, -0.785),
        (2.539, -0.431), (2.394, -0.106), (2.167, 0.172), (1.979, 0.3), (1.745, 0.418), (1.492, 0.498), (1.234, 0.529), (0.988, 0.516),
        (0.762, 0.464), (0.563, 0.39), (0.395, 0.304), (0.256, 0.215), (0.15, 0.136), (0.072, 0.07), (0.022, 0.022), (0, 0),
    ]

    /// Every frame of its gesture, drawn once: per stroke, its paths and
    /// opacities frame by frame, and whether it moves at all.
    struct Sampled {
        let rest: [StepStroke]
        let paths: [[CGPath]]
        let opacities: [[Double]]
        let moves: [Bool]
        let fades: [Bool]
    }

    @MainActor private static var sampled: [StepArt: Sampled] = [:]

    @MainActor var frames60: Sampled {
        if let hit = StepArt.sampled[self] { return hit }
        let count = Int(frames.rounded(.up))
        let all = (0...count).map { draw(Double($0)) }
        let rest = draw(self.rest)
        let strokes = rest.count
        let paths = (0..<strokes).map { i in all.map { i < $0.count ? $0[i].path : rest[i].path } }
        let opacities = (0..<strokes).map { i in all.map { i < $0.count ? $0[i].opacity : rest[i].opacity } }
        let made = Sampled(rest: rest, paths: paths, opacities: opacities,
                           moves: paths.map { list in list.contains { $0 != list[0] } },
                           fades: opacities.map { list in list.contains { $0 != list[0] } })
        StepArt.sampled[self] = made
        return made
    }
}

// MARK: - on screen

/// When the beat began for a step: its gesture and the light over its verb
/// both count from here, 0.6 s in and every 4 s after.
enum StepBeat {
    static let period: CFTimeInterval = 4
    static let offset: CFTimeInterval = 0.6

    /// A layer's time as if it had started at `anchor`.
    static func begin(_ layer: CALayer, anchor: Date?) -> CFTimeInterval {
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        guard let anchor else { return now }
        return now - max(0, Date().timeIntervalSince(anchor))
    }
}

/// A step's mark: still, or making its gesture while its step runs.
struct StepMark: NSViewRepresentable {
    let art: StepArt
    var size: CGFloat = 14
    var tint: Color = Palette.muted
    /// Its step is running: the gesture on every beat.
    var live = false
    /// When the step began, which the beat counts from.
    var anchor: Date? = nil
    /// A mark that plays once (a tick, a failure, a request to you) and
    /// has just landed: it plays now. Otherwise it rests.
    var fresh = false

    @Environment(\.accessibilityReduceMotion) private var still

    func makeNSView(context: Context) -> StepMarkView { StepMarkView() }

    func updateNSView(_ view: StepMarkView, context: Context) {
        view.update(art: art, side: size, ink: tint.resolve(in: context.environment).cgColor,
                    live: live && !still, anchor: anchor, fresh: fresh && !still)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: StepMarkView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

final class StepMarkView: NSView {
    private let canvas = CALayer()
    private var shapes: [CAShapeLayer] = []
    private var art: StepArt?
    private var live = false
    private var played = false
    private var anchor: Date?
    private var side: CGFloat = 14

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        // Drawn top down, as the grid is.
        canvas.isGeometryFlipped = true
        layer?.addSublayer(canvas)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        place()
    }

    /// The 24-point grid scaled to the mark's box, a little over it, as a
    /// Symbol draws its art (Glyphs.scale), and centered.
    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.frame = bounds
        canvas.sublayerTransform = StepMarkView.grid(side, in: bounds.size)
        CATransaction.commit()
    }

    /// The grid's transform for a box of `size`. Core Animation hangs a
    /// sublayer transform from the layer's anchor, its middle, not its
    /// corner: the grid's middle is moved onto it. Taken from the corner,
    /// every mark sat 2.5 points right of and under its box's middle, off
    /// the words beside it.
    static func grid(_ side: CGFloat, in size: CGSize) -> CATransform3D {
        let scale = side * 1.1 / 24
        return CATransform3DConcat(
            CATransform3DMakeScale(scale, scale, 1),
            CATransform3DMakeTranslation(scale * (size.width / 2 - 12), scale * (size.height / 2 - 12), 0))
    }

    @MainActor func update(art: StepArt, side: CGFloat, ink: CGColor, live: Bool, anchor: Date?, fresh: Bool) {
        let sampled = art.frames60
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let changed = art != self.art
        if changed {
            shapes.forEach { $0.removeFromSuperlayer() }
            shapes = sampled.rest.map { _ in
                let shape = CAShapeLayer()
                shape.lineWidth = 2
                shape.lineJoin = .round
                canvas.addSublayer(shape)
                return shape
            }
            self.art = art
            played = false
        }
        for (shape, stroke) in zip(shapes, sampled.rest) {
            shape.path = stroke.path
            shape.opacity = Float(stroke.opacity)
            shape.lineCap = stroke.square ? .square : .round
            shape.fillColor = stroke.fill ? ink : nil
            shape.strokeColor = stroke.fill ? nil : ink
        }
        if self.side != side { self.side = side; place() }
        CATransaction.commit()

        if art.once {
            // Played once as it lands, never again as the row is drawn anew.
            if fresh, !played { played = true; play(sampled, repeating: false) }
            return
        }
        guard changed || live != self.live || anchor != self.anchor else { return }
        self.live = live
        self.anchor = anchor
        shapes.forEach { $0.removeAnimation(forKey: "gesture") }
        if live { play(sampled, repeating: true) }
    }

    private func play(_ sampled: StepArt.Sampled, repeating: Bool) {
        let length = CFTimeInterval((sampled.paths.first?.count ?? 1) - 1) / 60
        let begin = StepBeat.begin(canvas, anchor: repeating ? anchor : nil)
        for (i, shape) in shapes.enumerated() {
            var parts: [CAAnimation] = []
            if sampled.moves[i] {
                let move = CAKeyframeAnimation(keyPath: "path")
                move.values = sampled.paths[i]
                move.calculationMode = .linear
                parts.append(move)
            }
            if sampled.fades[i] {
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = sampled.opacities[i].map { NSNumber(value: $0) }
                fade.calculationMode = .linear
                parts.append(fade)
            }
            guard !parts.isEmpty else { continue }
            for part in parts {
                part.duration = length
                part.beginTime = repeating ? StepBeat.offset : 0
            }
            let group = CAAnimationGroup()
            group.animations = parts
            group.duration = repeating ? max(StepBeat.period, StepBeat.offset + length) : length
            group.repeatCount = repeating ? .infinity : 1
            group.beginTime = begin
            group.fillMode = .both
            group.isRemovedOnCompletion = true
            shape.add(group, forKey: "gesture")
        }
    }
}
