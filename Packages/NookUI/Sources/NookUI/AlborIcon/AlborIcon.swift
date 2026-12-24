// Licensed under GPL-3.0. See LICENSE.
//
//  AlborIcon.swift
//  Albor
//
//  Albor's icons: Lucide shapes (ISC / MIT, see AlborIconSpecs.swift) with the hover animations of
//  lucide-animated (MIT, pqoqubbw/icons), redone natively. lucide-animated is React + Motion, so
//  this file reproduces the parts of Motion those icons use: keyframes with per-segment easing,
//  physical springs (stiffness / damping / mass), tweens, line draw-on (pathLength / pathOffset),
//  shape morphs between paths of the same structure, and per-element transform origins.
//
//  An icon plays when the button it sits in is hovered (`alborIconHover`, set by the button
//  styles) or when the pointer is on the icon itself, and settles back when hover ends. It only
//  redraws per frame while moving.
//

import SwiftUI
import AppKit

// MARK: - Timing

public enum AlborEase: Sendable {
    case linear, easeIn, easeOut, easeInOut
    case bezier(Double, Double, Double, Double)

    func callAsFunction(_ t: Double) -> Double {
        switch self {
        case .linear: t
        case .easeIn: Self.cubic(0.42, 0, 1, 1, t)
        case .easeOut: Self.cubic(0, 0, 0.58, 1, t)
        case .easeInOut: Self.cubic(0.42, 0, 0.58, 1, t)
        case let .bezier(a, b, c, d): Self.cubic(a, b, c, d, t)
        }
    }

    /// CSS cubic-bezier: solve x(s) = t for s, return y(s).
    private static func cubic(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ t: Double) -> Double {
        if t <= 0 { return 0 }
        if t >= 1 { return 1 }
        func bez(_ a: Double, _ b: Double, _ s: Double) -> Double {
            3 * a * s * (1 - s) * (1 - s) + 3 * b * s * s * (1 - s) + s * s * s
        }
        var lo = 0.0, hi = 1.0, s = t
        for _ in 0..<24 {
            let x = bez(x1, x2, s)
            if abs(x - t) < 1e-5 { break }
            if x < t { lo = s } else { hi = s }
            s = (lo + hi) / 2
        }
        return bez(y1, y2, s)
    }
}

/// How one property moves while hovered.
public enum AlborCurve: Sendable {
    /// Motion keyframes: values (the first is usually the rest value), optional times 0…1.
    case keys([Double], times: [Double]? = nil, duration: Double, ease: AlborEase = .easeInOut,
              delay: Double = 0, repeats: Bool = false)
    /// Motion's physical spring from the rest value to `to`.
    case spring(to: Double, stiffness: Double = 100, damping: Double = 10, mass: Double = 1, delay: Double = 0)
    /// A timed move from the rest value to `to`.
    case tween(to: Double, duration: Double, ease: AlborEase = .easeInOut, delay: Double = 0)

    /// The value `t` seconds after hover began.
    func value(at t: Double, rest: Double) -> Double {
        switch self {
        case let .keys(values, times, duration, ease, delay, repeats):
            guard t >= delay, values.count > 1 else { return rest }
            var p = (t - delay) / max(duration, 0.0001)
            p = repeats ? p.truncatingRemainder(dividingBy: 1) : min(p, 1)
            let stops = times ?? (0..<values.count).map { Double($0) / Double(values.count - 1) }
            for i in 1..<values.count where p <= stops[i] || i == values.count - 1 {
                let span = max(stops[i] - stops[i - 1], 0.0001)
                let local = min(max((p - stops[i - 1]) / span, 0), 1)
                return values[i - 1] + (values[i] - values[i - 1]) * ease(local)
            }
            return values.last ?? rest
        case let .spring(to, k, c, m, delay):
            guard t >= delay else { return rest }
            return AlborSpring(stiffness: k, damping: c, mass: m).value(from: rest, to: to, at: t - delay)
        case let .tween(to, duration, ease, delay):
            guard t >= delay else { return rest }
            return rest + (to - rest) * ease(min((t - delay) / max(duration, 0.0001), 1))
        }
    }

    /// Seconds until it stops moving (nil: keeps moving while hovered).
    var settleTime: Double? {
        switch self {
        case let .keys(_, _, duration, _, delay, repeats): repeats ? nil : delay + duration
        case let .spring(_, k, c, m, delay): delay + AlborSpring(stiffness: k, damping: c, mass: m).settleTime
        case let .tween(_, duration, _, delay): delay + duration
        }
    }

    /// Leaving hover: springs spring back with their own physics, the rest ease back.
    var exit: AlborSpring? {
        if case let .spring(_, k, c, m, _) = self { return AlborSpring(stiffness: k, damping: c, mass: m) }
        return nil
    }
}

public struct AlborSpring: Sendable {
    var stiffness: Double, damping: Double, mass: Double

    /// Damped harmonic motion from `from` to `to`, starting at rest (Motion's spring).
    func value(from: Double, to: Double, at t: Double) -> Double {
        let w0 = (stiffness / mass).squareRoot()
        let zeta = damping / (2 * (stiffness * mass).squareRoot())
        let x0 = from - to
        let envelope: Double
        if zeta < 1 {
            let wd = w0 * (1 - zeta * zeta).squareRoot()
            envelope = exp(-zeta * w0 * t) * (cos(wd * t) + zeta * w0 / wd * sin(wd * t))
        } else if zeta == 1 {
            envelope = exp(-w0 * t) * (1 + w0 * t)
        } else {
            let r1 = -w0 * (zeta - (zeta * zeta - 1).squareRoot())
            let r2 = -w0 * (zeta + (zeta * zeta - 1).squareRoot())
            envelope = (r2 * exp(r1 * t) - r1 * exp(r2 * t)) / (r2 - r1)
        }
        return to + x0 * envelope
    }

    var settleTime: Double {
        let w0 = (stiffness / mass).squareRoot()
        let zeta = damping / (2 * (stiffness * mass).squareRoot())
        // Amplitude below 0.2% of the move.
        return min(log(500) / max(min(zeta, 1) * w0, 0.0001), 3)
    }
}

// MARK: - Spec

public enum AlborChannel: Hashable, Sendable {
    case x, y, rotate, scale, scaleY, opacity, pathLength, pathOffset, fill, morph
    case x1, y1, x2, y2   // a line's ends
}

public struct AlborIconPart: Sendable {
    public var d: String
    /// The shape `morph` moves toward (same commands as `d`).
    public var morphTo: String?
    /// A line's ends, when the part is a line whose ends move.
    public var line: (Double, Double, Double, Double)?
    /// Transform origin, as a fraction of the part's box (Motion's default is its centre).
    public var origin: UnitPoint = .center
    public var anim: [AlborChannel: AlborCurve] = [:]
    /// In the filled (selected) icon: filled solid, cut out as a hole, or drawn as usual.
    public var role: AlborFillRole = .line

    public init(_ d: String, morphTo: String? = nil, line: (Double, Double, Double, Double)? = nil,
                origin: UnitPoint = .center, anim: [AlborChannel: AlborCurve] = [:], role: AlborFillRole = .line) {
        self.d = d; self.morphTo = morphTo; self.line = line; self.origin = origin; self.anim = anim; self.role = role
    }
}

/// How a part looks in the filled version of an icon, Apple-style: the outer shape solid, the
/// details inside it cut out as holes.
public enum AlborFillRole: Sendable {
    case line, solid, hole
}

public struct AlborIconSpec: Sendable {
    public var parts: [AlborIconPart]
    /// Moves the whole icon about the grid's centre (12, 12), like a `motion.svg`.
    public var whole: [AlborChannel: AlborCurve] = [:]
    /// Albor (owner, 19 Dec 2026): the click motion ends on a pose that looks the same as rest (a
    /// plus turned 180°, a reload turned 360°), so it turns once and never turns back.
    public var oneWay = false
    /// Albor (owner, 19 Dec 2026, as Dia's navigation buttons): a small cue held while the pointer
    /// is over the control, on top of which the click plays the full motion. Empty: no hover motion.
    public var hint: [AlborChannel: AlborCurve] = [:]

    public init(parts: [AlborIconPart], whole: [AlborChannel: AlborCurve] = [:], oneWay: Bool = false,
                hint: [AlborChannel: AlborCurve] = [:]) {
        self.parts = parts; self.whole = whole; self.oneWay = oneWay; self.hint = hint
    }

    var settleTime: Double? {
        let curves = whole.values + parts.flatMap(\.anim.values)
        var longest = 0.0
        for curve in curves {
            guard let t = curve.settleTime else { return nil }
            longest = max(longest, t)
        }
        return longest
    }
}

// MARK: - View

extension EnvironmentValues {
    /// True while the control holding an icon is hovered: the icon plays its animation.
    @Entry public var alborIconHover = false
    /// Line width on Lucide's 24-unit grid. 2 is Lucide's own (1.33 pt at 16 pt); the toolbar uses
    /// 1.5 (1.0 pt), owner 12 Dec 2026.
    @Entry public var alborIconStroke: CGFloat = 2
    /// The line's width in points instead, whatever the icon's size: for icons of several sizes that
    /// should read as one set. nil leaves `alborIconStroke` to it.
    @Entry public var alborIconLine: CGFloat?
}

public struct AlborIcon: View {
    let spec: AlborIconSpec
    let size: CGFloat
    let filled: Bool
    /// False keeps the icon still on hover (owner, 12 Dec 2026: the toolbar's Notes button).
    let animated: Bool
    /// Plays the spec's hover cue: only the toolbar's navigation buttons (owner, 19 Dec 2026).
    let hoverCue: Bool
    @Environment(\.alborIconHover) private var controlHover
    @Environment(\.alborIconStroke) private var gridStroke
    @Environment(\.alborIconLine) private var line
    private var stroke: CGFloat { line.map { $0 * 24 / size } ?? gridStroke }
    @State private var selfHover = false
    @State private var model = AlborIconModel()

    /// `filled`: the selected look (outer shape solid, details cut out), as SF Symbols' `.fill`.
    public init(_ name: AlborIconName, size: CGFloat = 16, filled: Bool = false, animated: Bool = true,
                hoverCue: Bool = false) {
        self.hoverCue = hoverCue
        self.spec = name.spec
        self.size = size
        self.filled = filled
        self.animated = animated
    }

    public var body: some View {
        let hovering = animated && (controlHover || selfHover)
        TimelineView(.animation(paused: !model.running)) { context in
            let sample = model.sampler(at: context.date)
            let hint = model.hintSampler(at: context.date, spec: spec)
            Image(size: CGSize(width: size, height: size)) { gc in
                AlborIcon.draw(spec, in: &gc, size: CGSize(width: size, height: size), filled: filled, stroke: stroke, sample: sample, hint: hint)
            }
            .renderingMode(.template)
        }
        .frame(width: size, height: size)
        .onHover { selfHover = $0 }
        // Albor (owner, 19 Dec 2026, Apple: no motion on interactions that happen all the time):
        // hovering only arms the icon; its motion plays once when the control is clicked. The
        // hover itself shows as the control's fill.
        .onChange(of: hovering, initial: true) { _, now in
            model.arm(now, spec: spec)
            if hoverCue, !spec.hint.isEmpty { model.setHint(now, spec: spec) }
        }
        .onDisappear { model.arm(false, spec: spec) }
        .accessibilityHidden(true)
    }

    private func draw(in gc: inout GraphicsContext, size canvasSize: CGSize,
                      sample: @escaping (AlborCurve?, Double) -> Double) {
        AlborIcon.draw(spec, in: &gc, size: canvasSize, filled: filled, stroke: stroke, sample: sample)
    }

    /// One frame of an icon `t` seconds into its hover animation; a negative `t` is the icon at
    /// rest (DEBUG sheets, previews).
    public static func still(_ name: AlborIconName, at t: Double, size: CGFloat = 16, filled: Bool = false) -> some View {
        Image(size: CGSize(width: size, height: size)) { gc in
            draw(name.spec, in: &gc, size: CGSize(width: size, height: size), filled: filled) { curve, rest in t < 0 ? rest : curve?.value(at: t, rest: rest) ?? rest }
        }
        .renderingMode(.template)
        .frame(width: size, height: size)
    }

    static func draw(_ spec: AlborIconSpec, in gc: inout GraphicsContext, size canvasSize: CGSize,
                     filled: Bool = false, stroke: CGFloat = 2, sample: @escaping (AlborCurve?, Double) -> Double,
                     hint: @escaping (AlborChannel) -> Double = { _ in 0 }) {
        // Albor (owner, 12 Dec 2026): the shape is drawn solid in one layer, then coloured once as a template,
        // so where lines cross a see-through colour isn't laid twice (no darker spots). The
        // layer also lets a filled icon's holes cut through the solid beneath them.
        // A template image, as Apple's symbols are (22 Dec 2026): in a popover `.secondary` is vibrant, and
        // filled in here it escaped the shape and showed as a pale square behind the icon.
        gc.drawLayer { layer in
            drawParts(spec, in: &layer, size: canvasSize, filled: filled, stroke: stroke, sample: sample, hint: hint)
        }
    }

    private static func drawParts(_ spec: AlborIconSpec, in gc: inout GraphicsContext, size canvasSize: CGSize,
                                  filled: Bool, stroke: CGFloat, sample: @escaping (AlborCurve?, Double) -> Double,
                                  hint: @escaping (AlborChannel) -> Double) {
        let k = canvasSize.width / 24
        var base = gc
        base.scaleBy(x: k, y: k)
        let style = StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round)

        // The whole icon about (12, 12).
        let w = { (c: AlborChannel, rest: Double) in sample(spec.whole[c], rest) + hint(c) }
        base.translateBy(x: 12 + w(.x, 0), y: 12 + w(.y, 0))
        base.rotate(by: .degrees(w(.rotate, 0)))
        base.scaleBy(x: w(.scale, 1), y: w(.scale, 1) * w(.scaleY, 1))
        base.translateBy(x: -12, y: -12)
        base.opacity = w(.opacity, 1)

        // Holes last, so they cut whatever solid lies under them.
        let ordered = filled ? spec.parts.filter { $0.role != .hole } + spec.parts.filter { $0.role == .hole } : spec.parts
        for part in ordered {
            let v = { (c: AlborChannel, rest: Double) in sample(part.anim[c], rest) }
            var path = AlborSVGPath.path(for: part, morph: v(.morph, 0), ends: part.line.map {
                (v(.x1, $0.0), v(.y1, $0.1), v(.x2, $0.2), v(.y2, $0.3))
            })
            let box = path.boundingRect
            let ox = box.minX + box.width * part.origin.x, oy = box.minY + box.height * part.origin.y
            var ctx = base
            ctx.translateBy(x: ox + v(.x, 0), y: oy + v(.y, 0))
            ctx.rotate(by: .degrees(v(.rotate, 0)))
            ctx.scaleBy(x: v(.scale, 1), y: v(.scale, 1) * v(.scaleY, 1))
            ctx.translateBy(x: -ox, y: -oy)
            ctx.opacity = base.opacity * min(max(v(.opacity, 1), 0), 1)
            let length = min(max(v(.pathLength, 1), 0), 1), offset = v(.pathOffset, 0)
            if length < 0.999 || offset > 0.001 {
                path = path.trimmedPath(from: offset, to: min(offset + length, 1))
            }
            if filled && part.role == .hole {
                // Cut the detail out of the solid, a little wider than the line so it reads.
                var cut = ctx
                cut.blendMode = .destinationOut
                cut.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
                continue
            }
            let fill = filled && part.role == .solid ? 1 : v(.fill, 0)
            if fill > 0.001 {
                var filled = ctx
                filled.opacity *= min(fill, 1)
                filled.fill(path, with: .color(.black))
            }
            ctx.stroke(path, with: .color(.black), style: style)
        }
    }
}

/// Hover timing for one icon: when it started or ended, and the values to settle back from.
@MainActor @Observable
final class AlborIconModel {
    private(set) var clickRunning = false
    private(set) var hintRunning = false
    var running: Bool { clickRunning || hintRunning }
    @ObservationIgnored private var hover = false
    @ObservationIgnored private var start = Date.distantPast
    @ObservationIgnored private var end = Date.distantPast
    @ObservationIgnored private var token = 0

    func set(hover now: Bool, spec: AlborIconSpec) {
        guard now != hover else { return }
        let date = Date()
        if now { start = date } else { end = date }
        hover = now
        clickRunning = true
        token &+= 1
        let mine = token
        // Stop redrawing once everything has settled (never while a repeating curve plays).
        let settle = now ? spec.settleTime : AlborIconModel.exitDuration
        guard let settle else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + settle + 0.05) { [weak self] in
            guard let self, self.token == mine else { return }
            self.clickRunning = false
        }
    }

    static let exitDuration = 0.6

    // MARK: Play on click (Albor, 19 Dec 2026)

    @ObservationIgnored private var monitor: Any?

    /// While the pointer is over the icon's control, a click there plays the motion once.
    func arm(_ on: Bool, spec: AlborIconSpec) {
        if on, monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                self?.play(spec)
                return event
            }
        } else if !on, let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }

    /// The hover motion played once: forward, then back to rest.
    func play(_ spec: AlborIconSpec) {
        set(hover: false, spec: spec)
        set(hover: true, spec: spec)
        let length = spec.oneWay ? (spec.settleTime ?? 0.6) : min(spec.settleTime ?? 0.6, 0.8)
        let mine = token
        DispatchQueue.main.asyncAfter(deadline: .now() + length) { [weak self] in
            guard let self, self.token == mine else { return }
            if spec.oneWay { self.rest(spec) } else { self.set(hover: false, spec: spec) }
        }
    }

    /// Straight back to rest with no motion: the end pose already looks the same.
    private func rest(_ spec: AlborIconSpec) {
        hover = false
        start = .distantPast
        end = .distantPast
        token &+= 1
        let mine = token
        // One more frame so the icon is drawn at rest, then stop.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, self.token == mine else { return }
            self.clickRunning = false
        }
    }

    // MARK: Hover cue

    @ObservationIgnored private var hintOn = false
    @ObservationIgnored private var hintStart = Date.distantPast
    @ObservationIgnored private var hintEnd = Date.distantPast
    @ObservationIgnored private var hintToken = 0

    func setHint(_ now: Bool, spec: AlborIconSpec) {
        guard now != hintOn else { return }
        if now { hintStart = Date() } else { hintEnd = Date() }
        hintOn = now
        hintRunning = true
        hintToken &+= 1
        let mine = hintToken
        let settle = spec.hint.values.compactMap(\.settleTime).max() ?? 0.4
        DispatchQueue.main.asyncAfter(deadline: .now() + max(settle, AlborIconModel.exitDuration) + 0.05) { [weak self] in
            guard let self, self.hintToken == mine else { return }
            self.hintRunning = false
        }
    }

    /// Each whole-icon channel's hover offset now (0 at rest).
    func hintSampler(at now: Date, spec: AlborIconSpec) -> (AlborChannel) -> Double {
        let on = hintOn, start = hintStart, end = hintEnd, curves = spec.hint
        return { channel in
            guard let curve = curves[channel] else { return 0 }
            if on { return curve.value(at: now.timeIntervalSince(start), rest: 0) }
            let held = curve.value(at: max(end.timeIntervalSince(start), 0), rest: 0)
            let t = now.timeIntervalSince(end)
            if let spring = curve.exit { return spring.value(from: held, to: 0, at: t) }
            return held * (1 - AlborEase.easeOut(min(t / 0.25, 1)))
        }
    }

    /// A function giving each property's value now.
    func sampler(at now: Date) -> (AlborCurve?, Double) -> Double {
        let hover = hover, start = start, end = end
        return { curve, rest in
            guard let curve else { return rest }
            if hover { return curve.value(at: now.timeIntervalSince(start), rest: rest) }
            // Settling: from wherever it was when hover ended, back to rest.
            let held = curve.value(at: max(end.timeIntervalSince(start), 0), rest: rest)
            let t = now.timeIntervalSince(end)
            if let spring = curve.exit { return spring.value(from: held, to: rest, at: t) }
            let p = min(t / 0.25, 1)
            return held + (rest - held) * AlborEase.easeOut(p)
        }
    }
}

// MARK: - SVG paths

enum AlborSVGPath {
    private static var cache: [String: [(Character, [Double])]] = [:]
    private static let lock = NSLock()

    static func path(for part: AlborIconPart, morph: Double, ends: (Double, Double, Double, Double)?) -> Path {
        if let (x1, y1, x2, y2) = ends {
            var p = Path()
            p.move(to: CGPoint(x: x1, y: y1))
            p.addLine(to: CGPoint(x: x2, y: y2))
            return p
        }
        let a = tokens(part.d)
        guard morph > 0.0001, let target = part.morphTo else { return build(a) }
        let b = tokens(target)
        guard a.count == b.count else { return build(morph < 0.5 ? a : b) }
        let mixed = zip(a, b).map { lhs, rhs in
            (lhs.0, zip(lhs.1, rhs.1).map { $0 + ($1 - $0) * morph })
        }
        return build(mixed)
    }

    static func tokens(_ d: String) -> [(Character, [Double])] {
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[d] { return hit }
        var out: [(Character, [Double])] = []
        var cmd: Character?
        var nums: [Double] = []
        var number = ""
        func flushNumber() {
            if !number.isEmpty, let n = Double(number) { nums.append(n) }
            number = ""
        }
        func flushCommand() {
            flushNumber()
            if let c = cmd { out.append((c, nums)) }
            nums = []
        }
        for ch in d {
            if ch.isLetter && ch != "e" {
                flushCommand(); cmd = ch
            } else if ch == "-" {
                if number.last == "e" { number.append(ch) } else { flushNumber(); number = "-" }
            } else if ch == "." {
                if number.contains(".") { flushNumber(); number = "." } else { number.append(ch) }
            } else if ch.isNumber || ch == "e" {
                number.append(ch)
            } else {
                flushNumber()
            }
        }
        flushCommand()
        cache[d] = out
        return out
    }

    static func build(_ tokens: [(Character, [Double])]) -> Path {
        var p = Path()
        var cur = CGPoint.zero, start = CGPoint.zero, lastControl: CGPoint?
        for (cmd, args) in tokens {
            let rel = cmd.isLowercase
            let base = rel ? cur : .zero
            func pt(_ i: Int) -> CGPoint { CGPoint(x: base.x + args[i], y: base.y + args[i + 1]) }
            switch cmd.uppercased().first! {
            case "M":
                var i = 0
                while i + 1 < args.count {
                    let q = CGPoint(x: (rel ? cur.x : 0) + args[i], y: (rel ? cur.y : 0) + args[i + 1])
                    if i == 0 { p.move(to: q); start = q } else { p.addLine(to: q) }
                    cur = q; i += 2
                }
                lastControl = nil
            case "L":
                var i = 0
                while i + 1 < args.count {
                    let q = CGPoint(x: (rel ? cur.x : 0) + args[i], y: (rel ? cur.y : 0) + args[i + 1])
                    p.addLine(to: q); cur = q; i += 2
                }
                lastControl = nil
            case "H":
                for a in args { cur = CGPoint(x: rel ? cur.x + a : a, y: cur.y); p.addLine(to: cur) }
                lastControl = nil
            case "V":
                for a in args { cur = CGPoint(x: cur.x, y: rel ? cur.y + a : a); p.addLine(to: cur) }
                lastControl = nil
            case "C":
                var i = 0
                while i + 5 < args.count {
                    let o = rel ? cur : .zero
                    let c1 = CGPoint(x: o.x + args[i], y: o.y + args[i + 1])
                    let c2 = CGPoint(x: o.x + args[i + 2], y: o.y + args[i + 3])
                    let e = CGPoint(x: o.x + args[i + 4], y: o.y + args[i + 5])
                    p.addCurve(to: e, control1: c1, control2: c2); lastControl = c2; cur = e; i += 6
                }
            case "S":
                var i = 0
                while i + 3 < args.count {
                    let o = rel ? cur : .zero
                    let c1 = lastControl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                    let c2 = CGPoint(x: o.x + args[i], y: o.y + args[i + 1])
                    let e = CGPoint(x: o.x + args[i + 2], y: o.y + args[i + 3])
                    p.addCurve(to: e, control1: c1, control2: c2); lastControl = c2; cur = e; i += 4
                }
            case "Q":
                var i = 0
                while i + 3 < args.count {
                    let o = rel ? cur : .zero
                    let c = CGPoint(x: o.x + args[i], y: o.y + args[i + 1])
                    let e = CGPoint(x: o.x + args[i + 2], y: o.y + args[i + 3])
                    p.addQuadCurve(to: e, control: c); lastControl = c; cur = e; i += 4
                }
            case "A":
                var i = 0
                while i + 6 < args.count {
                    let o = rel ? cur : .zero
                    let e = CGPoint(x: o.x + args[i + 5], y: o.y + args[i + 6])
                    arc(&p, from: cur, to: e, rx: args[i], ry: args[i + 1], angle: args[i + 2],
                        large: args[i + 3] != 0, sweep: args[i + 4] != 0)
                    cur = e; i += 7
                }
                lastControl = nil
            case "Z":
                p.closeSubpath(); cur = start; lastControl = nil
            default: break
            }
            _ = pt
        }
        return p
    }

    /// SVG's endpoint arc, converted to centre form (SVG spec F.6.5) and drawn as an arc.
    private static func arc(_ p: inout Path, from a: CGPoint, to b: CGPoint, rx: Double, ry: Double,
                            angle: Double, large: Bool, sweep: Bool) {
        var rx = abs(rx), ry = abs(ry)
        guard rx > 0, ry > 0, a != b else { p.addLine(to: b); return }
        let phi = angle * .pi / 180, c = cos(phi), s = sin(phi)
        let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
        let x1 = c * dx + s * dy, y1 = -s * dx + c * dy
        let lambda = x1 * x1 / (rx * rx) + y1 * y1 / (ry * ry)
        if lambda > 1 { rx *= lambda.squareRoot(); ry *= lambda.squareRoot() }
        let num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let den = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var coef = (max(num, 0) / den).squareRoot()
        if large == sweep { coef = -coef }
        let cx1 = coef * rx * y1 / ry, cy1 = -coef * ry * x1 / rx
        let cx = c * cx1 - s * cy1 + (a.x + b.x) / 2
        let cy = s * cx1 + c * cy1 + (a.y + b.y) / 2
        func ang(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            let dot = ux * vx + uy * vy, len = (ux * ux + uy * uy).squareRoot() * (vx * vx + vy * vy).squareRoot()
            var r = acos(min(max(dot / len, -1), 1))
            if ux * vy - uy * vx < 0 { r = -r }
            return r
        }
        let t1 = ang(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var dt = ang((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep && dt > 0 { dt -= 2 * .pi } else if sweep && dt < 0 { dt += 2 * .pi }
        // Unit circle arc, scaled and rotated into place.
        let transform = CGAffineTransform(translationX: cx, y: cy).rotated(by: phi).scaledBy(x: rx, y: ry)
        p.addRelativeArc(center: .zero, radius: 1, startAngle: .radians(t1), delta: .radians(dt), transform: transform)
    }
}


// MARK: - In a Menu's label (Albor, 19 Dec 2026)

extension View {
    /// macOS draws a `Menu`'s label once, as a still image, so an icon inside it can't move. Give
    /// the Menu an empty label of the icon's size and put the live icon on top with this.
    public func alborMenuIcon<Icon: View>(@ViewBuilder _ icon: () -> Icon) -> some View {
        modifier(AlborMenuIconOverlay(icon: icon()))
    }
}

private struct AlborMenuIconOverlay<Icon: View>: ViewModifier {
    let icon: Icon
    @State private var hover = false

    func body(content: Content) -> some View {
        content
            .overlay { icon.environment(\.alborIconHover, hover).allowsHitTesting(false) }
            .onHover { hover = $0 }
    }
}

// MARK: - Reload / stop (Albor, 19 Dec 2026)

/// The toolbar's reload button icon. A load started by clicking it keeps the reload icon for its
/// one turn, then shows stop if the page is still loading; any other load shows stop at once.
public struct AlborReloadIcon: View {
    let isLoading: Bool
    var size: CGFloat = 16
    @State private var showStop = false
    @State private var pointerOver = false

    public init(isLoading: Bool, size: CGFloat = 16) {
        self.isLoading = isLoading
        self.size = size
    }

    public var body: some View {
        AlborIcon(showStop ? .close : .reload, size: size, hoverCue: true)
            .id(showStop)
            .onHover { pointerOver = $0 }
            .onAppear { showStop = isLoading }
            .onChange(of: isLoading) { _, loading in
                guard loading else { showStop = false; return }
                guard pointerOver else { showStop = true; return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { showStop = isLoading }
            }
    }
}
