// Licensed under the Apache License, Version 2.0 (the Yab notice in this package applies).
//
//  AlborOrb.swift
//  Albor's orb (21 Dec 2026): the mark that stands in the AI panel's header in place of Yab's face. A ball
//  of matte soft metal with Albor's mark inside it, seen through two drifting layers of mist. The mark's
//  window is an eye: it looks about, blinks, looks up to think, and looks at you when it asks.
//
//  A port of docs/albor/design/header-obsidian.html (the CSS layers, colours, timings and keyframes of that
//  sheet), drawn with one Canvas so it costs one view and one draw closure per frame. Five states, no "done":
//  idle, thinking, step, asking you, stuck. A change of state eases for a second; nothing snaps.
//
//  Layers, bottom to top: base colour; the light rig (key light, fill, a dark lobe) that turns as one; slow
//  liquid noise (soft light); brushed grain at -28 degrees (overlay); the chrome band that sweeps while it
//  thinks (multiply); the mark with its window (blurred, multiply, normal or screen by state); two mist layers
//  drifting against each other; film grain (overlay); and a shade towards the rim. It has no edge (owner, 23 Dec
//  2026): the ball is a mist, thick behind the mark and thinning all the way out (`OrbMist`). The noise is made
//  once, on first use.
//
//  Units: 1em is a tenth of the orb's width, as in the sheet.

import AppKit
import Combine
import SwiftUI

// MARK: states

enum AlborOrb {
    enum State: String, CaseIterable {
        case idle, think, step, ask, stuck

        /// The words of the debug command (yab-orb:<word>).
        init?(word: String) {
            switch word {
            case "idle": self = .idle
            case "think", "thinking": self = .think
            case "step": self = .step
            case "ask", "asking": self = .ask
            case "stuck": self = .stuck
            default: return nil
            }
        }
    }
}

/// A state forced from the debug command, per panel (its `Browser`), so every state can be looked at without
/// sending a message. "auto" clears it.
@MainActor
final class AlborOrbForce: ObservableObject {
    static let shared = AlborOrbForce()
    @Published private(set) var forced: [ObjectIdentifier: AlborOrb.State] = [:]
    /// yab-info: opens and closes the chat's own screen without a click (test).
    @Published private(set) var infoTicks: [ObjectIdentifier: Int] = [:]
    func toggleInfo(for browser: AnyObject) { infoTicks[ObjectIdentifier(browser), default: 0] += 1 }
    func infoTick(for browser: AnyObject) -> Int { infoTicks[ObjectIdentifier(browser)] ?? 0 }

    func set(_ word: String, for browser: AnyObject) -> String {
        let key = ObjectIdentifier(browser)
        if let state = AlborOrb.State(word: word) {
            forced[key] = state
            return "orb \(state.rawValue)"
        }
        forced[key] = nil
        return word == "auto" ? "orb auto" : "orb: idle|think|step|ask|stuck|auto"
    }

    func state(for browser: AnyObject) -> AlborOrb.State? { forced[ObjectIdentifier(browser)] }
}

// MARK: the view

struct AlborOrbView: View {
    let state: AlborOrb.State
    /// The orb's width and height.
    var size: CGFloat = 88
    /// Orbs with the same key share one simulation, so one that takes another's place (the flyer, the orb at the
    /// end of the conversation) carries on from the same frame.
    var key: String? = nil
    /// False when it cannot be seen (under another screen): no frames are drawn.
    var running = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // Wider than its own place: the mist thins out over what is round it.
        OrbHosted(core: OrbCore(state: state, size: size, key: key, running: running, inverted: scheme == .light))
            .frame(width: size * OrbMist.spread, height: size * OrbMist.spread)
            .allowsHitTesting(false)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The animated part in a view of its own (a nested hosting view, so its own layer): a frame of the orb then
/// redraws only that layer, not the panel around it, which cost most of the CPU when it was drawn in place.
private struct OrbHosted: NSViewRepresentable {
    let core: OrbCore
    func makeNSView(context: Context) -> OrbHost {
        let view = OrbHost(rootView: core)
        view.sizingOptions = []
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ view: OrbHost, context: Context) { view.rootView = core }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: OrbHost, context: Context) -> CGSize? {
        CGSize(width: core.size * OrbMist.spread, height: core.size * OrbMist.spread)
    }
}

/// The orb's size is fixed (`sizeThatFits`), so a frame of it never asks what is round it to lay out again. With a plain
/// hosting view each of its 12 frames a second laid out the whole chat: 30 to 90 % of a core with nothing going on.
private final class OrbHost: NSHostingView<OrbCore> {
    override var needsUpdateConstraints: Bool {
        get { super.needsUpdateConstraints }
        set {}
    }
    override func invalidateIntrinsicContentSize() {}
}

private struct OrbCore: View {
    let state: AlborOrb.State
    let size: CGFloat
    var key: String? = nil
    var running = true
    var inverted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sim: OrbSim
    @State private var settled = false
    @State private var hidden = false

    init(state: AlborOrb.State, size: CGFloat, key: String? = nil, running: Bool = true, inverted: Bool = false) {
        self.state = state; self.size = size; self.key = key; self.running = running; self.inverted = inverted
        _sim = State(initialValue: key.map(OrbSim.named) ?? OrbSim())
    }

    var body: some View {
        TimelineView(OrbSchedule(sim: sim, paused: !running || hidden || (reduceMotion && settled))) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, canvas in
                sim.draw(&context, size: canvas, state: state, now: now, still: reduceMotion, inverted: inverted)
            }
        }
        .modifier(OrbInverted(on: inverted))
        .frame(width: size * OrbMist.spread, height: size * OrbMist.spread)
        .background(OrbWindowWatcher(hidden: $hidden))
        .task(id: state) {
            settled = false
            try? await Task.sleep(for: .seconds(1.3))
            settled = true
        }
    }
}

/// The orb in a light space (owner, 22 Dec 2026): blacks and whites turned round, so it lies as flat on the light as
/// it does on the dark, its hues kept (the blue that asks stays blue). The lift from black to a cool slate is in the drawing (`render`).
private struct OrbInverted: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content.colorInvert().hueRotation(.degrees(180))
                .compositingGroup()
        } else {
            content
        }
    }
}

/// Tells the orb when its window cannot be seen, so it stops drawing.
private struct OrbWindowWatcher: NSViewRepresentable {
    @Binding var hidden: Bool

    func makeNSView(context: Context) -> WatchView {
        let view = WatchView()
        view.onChange = { hidden = $0 }
        return view
    }
    func updateNSView(_ view: WatchView, context: Context) { view.onChange = { hidden = $0 } }

    final class WatchView: NSView {
        var onChange: (Bool) -> Void = { _ in }
        private var tokens: [NSObjectProtocol] = []
        override func viewDidMoveToWindow() {
            tokens.forEach { NotificationCenter.default.removeObserver($0) }
            tokens = []
            guard let window else { return }
            let report = { [weak self, weak window] (_: Notification?) in
                guard let window else { return }
                let seen = window.occlusionState.contains(.visible) && !window.isMiniaturized
                DispatchQueue.main.async { self?.onChange(!seen) }
            }
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
                tokens.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main, using: report))
            }
            report(nil)   // it may be covered already
        }
        deinit { tokens.forEach { NotificationCenter.default.removeObserver($0) } }
    }
}


// MARK: frame rate

/// The orb's frames: as often as its motion needs and no oftener (the panel can stay open all day). Idle is
/// nearly still, so a few frames a second, and more for the glance; the other states move all the time.
private struct OrbSchedule: TimelineSchedule {
    let sim: OrbSim
    let paused: Bool

    struct Entries: Sequence, IteratorProtocol {
        let sim: OrbSim
        var last: Date
        mutating func next() -> Date? {
            last = last.addingTimeInterval(sim.interval)
            return last
        }
    }

    func entries(from start: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(sim: sim, last: paused ? .distantFuture : start)
    }
}

// MARK: easing and keyframes

private struct OrbBezier {
    let x1, y1, x2, y2: Double
    static let inOut = OrbBezier(x1: 0.45, y1: 0, x2: 0.55, y2: 1)
    static let look = OrbBezier(x1: 0.4, y1: 0, x2: 0.2, y2: 1)
    static let spring = OrbBezier(x1: 0.2, y1: 0.8, x2: 0.2, y2: 1)
    static let cssEase = OrbBezier(x1: 0.42, y1: 0, x2: 0.58, y2: 1)
    static let shrug = OrbBezier(x1: 0.3, y1: 0.7, x2: 0.3, y2: 1)

    func callAsFunction(_ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        func at(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let s = 1 - t
            return 3 * s * s * t * a + 3 * s * t * t * b + t * t * t
        }
        var t = x
        for _ in 0..<8 {
            let d = at(t, x1, x2) - x
            let slope = (at(t + 1e-4, x1, x2) - at(t - 1e-4, x1, x2)) / 2e-4
            if abs(d) < 1e-6 || abs(slope) < 1e-6 { break }
            t = min(1, max(0, t - d / slope))
        }
        return at(t, y1, y2)
    }
}

/// A keyframe list as CSS reads it: the same easing between every pair of neighbours.
private struct OrbKeys {
    var list: [(at: Double, v: [Double])] = []
    let ease: OrbBezier
    init(_ ease: OrbBezier, _ build: (inout OrbKeys) -> Void) { self.ease = ease; build(&self) }
    /// Keyframes "from%, to%" with the same values.
    mutating func at(_ percents: [Double], _ v: [Double]) { for p in percents { list.append((p / 100, v)) } }

    func value(_ phase: Double) -> [Double] {
        let p = phase - floor(phase)
        guard var prev = list.first else { return [] }
        for key in list.dropFirst() {
            if p <= key.at {
                let span = key.at - prev.at
                let u = span <= 0 ? 1 : (p - prev.at) / span
                let e = ease(u)
                return zip(prev.v, key.v).map { $0 + ($1 - $0) * e }
            }
            prev = key
        }
        return prev.v
    }
}

// The sheet's keyframes. An eye is (translate x %, translate y %, scale x, scale y).
private enum OrbMove {
    static let idleLook = OrbKeys(.look) { k in
        k.at([0, 60], [0, 0, 1, 1]); k.at([63, 70], [-13, 2, 1, 1]); k.at([72], [-13, 2, 1, 0.12]); k.at([74, 80], [-13, 2, 1, 1])
        k.at([84, 88], [12, -2, 1, 1]); k.at([92, 100], [0, 0, 1, 1])
    }
    static let ponder = OrbKeys(.inOut) { k in k.at([0, 100], [10, -20, 0.96, 0.96]); k.at([50], [-6, -24, 0.96, 0.96]) }
    static let dart = OrbKeys(.spring) { k in
        k.at([0, 100], [0, 0, 1, 1]); k.at([8, 40], [-12, 1, 1, 1]); k.at([50], [0, 0, 1, 1]); k.at([58, 90], [12, -1, 1, 1])
    }
    static let meet = OrbKeys(.cssEase) { k in k.at([0, 86, 100], [0, 0, 1.08, 1.08]); k.at([92], [0, 0, 1.08, 0.12]) }
    static let puzzle = OrbKeys(.look) { k in
        k.at([0, 26], [0, 16, 1, -0.6]); k.at([32, 44], [-15, 16, 1, -0.6]); k.at([50, 62], [15, 16, 1, -0.6])
        k.at([66], [15, 16, 1, -0.06]); k.at([70, 100], [0, 16, 1, -0.6])
    }
    /// Light angle in degrees.
    static let idleLight = OrbKeys(.inOut) { k in k.at([0, 58, 100], [0]); k.at([66, 80], [28]); k.at([90], [0]) }
    static let swing = OrbKeys(.inOut) { k in k.at([0, 100], [-40]); k.at([50], [70]) }
    static let flick = OrbKeys(.spring) { k in k.at([0, 50, 100], [0]); k.at([10, 42], [-30]); k.at([60, 92], [30]) }
    /// The band's position, in percent of its own box.
    static let sweep = OrbKeys(.inOut) { k in k.at([0, 100], [-30, -17]); k.at([50], [28, 16]) }
    /// The mark's blur in em and opacity.
    static let focus = OrbKeys(.inOut) { k in k.at([0, 100], [0.3, 0.7]); k.at([50], [0.14, 0.88]) }
    /// Opacity and scale.
    static let beckon = OrbKeys(.cssEase) { k in k.at([0, 100], [0.78, 1]); k.at([50], [1, 1.035]) }
    /// Rotation in degrees and translate y in percent.
    static let shrug = OrbKeys(.shrug) { k in
        k.at([0, 60, 100], [0, 3]); k.at([66], [-5, 1]); k.at([74], [4, 1]); k.at([82], [-2, 2.5]); k.at([88], [0, 3])
    }
    static let press = OrbKeys(.spring) { k in k.at([0, 20, 50, 70, 100], [1]); k.at([5, 55], [0.96]) }
    static let drift = OrbBezier.cssEase
}

// MARK: a look: everything that changes between states

private struct OrbLook {
    // colours (r, g, b, a)
    var base, light, light2, dark, bandc, markc, cloudc: SIMD4<Double>
    // numbers
    var liq = 0.7, fog = 0.85, flow = 20.0, cloudt = 16.0
    var rigRot = 0.0, rigTy = 0.0
    var eyeTx = 0.0, eyeTy = 0.0, eyeSx = 1.0, eyeSy = 1.0
    var bandOp = 0.0, bandX = -30.0, bandY = -17.0
    var markBlur = 0.17, markOp = 0.8, markScale = 1.0, markRot = 0.0, markTy = 0.0, markOy = 0.5
    var orbScale = 1.0
    /// The ball's own mist: seconds to a turn of its edge, and how stirred up it is (0 calm, 1 wild).
    var mistt = 40.0, stir = 0.0
    /// How much of the mark is drawn multiplied, normal, screen.
    var wMul = 1.0, wNormal = 0.0, wScreen = 0.0

    static func hex(_ v: Int, _ a: Double = 1) -> SIMD4<Double> {
        SIMD4(Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255, a)
    }

    private static let rest = OrbLook(base: hex(0xbfbfc3), light: hex(0xffffff), light2: hex(0xf1f1f3), dark: hex(0x616166),
                                   bandc: hex(0x8a8a8f), markc: hex(0x4e4e53), cloudc: hex(0xffffff))

    /// The state's look `t` seconds after it began.
    static func of(_ state: AlborOrb.State, t: Double) -> OrbLook {
        var l = rest
        switch state {
        case .idle:
            l.cloudt = 12; l.flow = 30
            l.rigRot = OrbMove.idleLight.value(t / 16)[0]
            setEye(&l, OrbMove.idleLook.value(t / 16))
        case .think:
            l.flow = 9; l.cloudt = 4.5; l.mistt = 11; l.stir = 0.85
            l.rigRot = OrbMove.swing.value(t / 2.8)[0]
            l.bandOp = 0.6; (l.bandX, l.bandY) = pair(OrbMove.sweep.value(t / 2.8))
            let f = OrbMove.focus.value(t / 2.8); l.markBlur = f[0]; l.markOp = f[1]
            setEye(&l, OrbMove.ponder.value(t / 2.8))
        case .step:
            l.base = hex(0xc6c6ca); l.flow = 12; l.cloudt = 7; l.mistt = 15; l.stir = 0.6
            l.orbScale = OrbMove.press.value(t / 2.4)[0]
            l.rigRot = OrbMove.flick.value(t / 2.4)[0]
            let f = OrbMove.focus.value(t / 3.6); l.markBlur = f[0]; l.markOp = f[1]
            setEye(&l, OrbMove.dart.value(t / 2.4))
        case .ask:
            l.markc = hex(0x2a66ff); l.wMul = 0; l.wNormal = 1; l.markBlur = 0.12; l.fog = 0.78
            l.cloudc = hex(0xeef3ff); l.light2 = hex(0xd9e4ff); l.base = hex(0xb3b8c6); l.dark = hex(0x4f5878)
            l.cloudt = 12; l.mistt = 28; l.stir = 0.2
            l.rigRot = OrbMove.swing.value(t / 8)[0]
            l.bandOp = 0.3; (l.bandX, l.bandY) = pair(OrbMove.sweep.value(t / 8))
            let b = OrbMove.beckon.value(t / 2); l.markOp = b[0]; l.markScale = b[1]
            setEye(&l, OrbMove.meet.value(t / 4))
        case .stuck:
            l.base = hex(0x353538); l.light = hex(0x606064); l.light2 = hex(0x4a4a4e); l.dark = hex(0x0f0f11)
            l.flow = 90; l.liq = 0.4; l.markc = hex(0xa4a4aa); l.markBlur = 0.2; l.wMul = 0; l.wScreen = 1
            l.fog = 0.6; l.cloudc = hex(0x5a5a5e); l.cloudt = 50; l.mistt = 120
            l.rigRot = 180; l.rigTy = -6; l.markOy = 0.9
            let s = OrbMove.shrug.value(t / 3.6); l.markRot = s[0]; l.markTy = s[1]
            setEye(&l, OrbMove.puzzle.value(t / 3.6))
        }
        return l
    }

    /// The look that is turned round for a light space (OrbInverted): a clearer mark under a little less mist,
    /// which else goes to grey on grey.
    static func of(_ state: AlborOrb.State, t: Double, inverted: Bool) -> OrbLook {
        var l = of(state, t: t)
        guard inverted else { return l }
        l.markBlur *= 0.7; l.fog *= 0.8; l.liq *= 0.8
        if state == .stuck { l.markOp = 1; return l }
        l.markOp = min(1, l.markOp * 1.25)
        l.dark = hex(0x8c8c92); l.cloudc = hex(0xffffff)
        if state != .ask { l.markc = hex(0x0e0e11) }
        return l
    }

    private static func setEye(_ l: inout OrbLook, _ v: [Double]) { l.eyeTx = v[0]; l.eyeTy = v[1]; l.eyeSx = v[2]; l.eyeSy = v[3] }
    private static func pair(_ v: [Double]) -> (Double, Double) { (v[0], v[1]) }

    static func mix(_ a: OrbLook, _ b: OrbLook, _ t: Double) -> OrbLook {
        func n(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        func c(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> SIMD4<Double> { x + (y - x) * t }
        var l = b
        l.base = c(a.base, b.base); l.light = c(a.light, b.light); l.light2 = c(a.light2, b.light2); l.dark = c(a.dark, b.dark)
        l.bandc = c(a.bandc, b.bandc); l.markc = c(a.markc, b.markc); l.cloudc = c(a.cloudc, b.cloudc)
        l.liq = n(a.liq, b.liq); l.fog = n(a.fog, b.fog); l.flow = n(a.flow, b.flow); l.cloudt = n(a.cloudt, b.cloudt)
        l.rigRot = n(a.rigRot, b.rigRot); l.rigTy = n(a.rigTy, b.rigTy)
        l.eyeTx = n(a.eyeTx, b.eyeTx); l.eyeTy = n(a.eyeTy, b.eyeTy); l.eyeSx = n(a.eyeSx, b.eyeSx); l.eyeSy = n(a.eyeSy, b.eyeSy)
        l.bandOp = n(a.bandOp, b.bandOp); l.bandX = n(a.bandX, b.bandX); l.bandY = n(a.bandY, b.bandY)
        l.markBlur = n(a.markBlur, b.markBlur); l.markOp = n(a.markOp, b.markOp); l.markScale = n(a.markScale, b.markScale)
        l.markRot = n(a.markRot, b.markRot); l.markTy = n(a.markTy, b.markTy); l.markOy = n(a.markOy, b.markOy)
        l.orbScale = n(a.orbScale, b.orbScale); l.mistt = n(a.mistt, b.mistt); l.stir = n(a.stir, b.stir)
        l.wMul = n(a.wMul, b.wMul); l.wNormal = n(a.wNormal, b.wNormal); l.wScreen = n(a.wScreen, b.wScreen)
        return l
    }
}

// MARK: the simulation: time, state changes, and the drawing

/// Holds what carries from frame to frame (the state it is easing from, how far the mist and the metal have
/// drifted) and draws one frame. Only the Canvas's closure touches it, on the main thread.
private final class OrbSim: @unchecked Sendable {
    private var state: AlborOrb.State?
    private var since = 0.0
    private var from: OrbLook?
    private var blendStart = 0.0
    private var last = 0.0
    private var cloud1 = 0.0, cloud2 = 0.0, flow = 0.0, mist = 0.0
    private var current = OrbLook.of(.idle, t: 0)
    /// Seconds to the next frame: set as each frame is drawn.
    var interval = 1.0 / 24.0
    nonisolated(unsafe) private static var registry: [String: OrbSim] = [:]
    static func named(_ key: String) -> OrbSim {
        if let found = registry[key] { return found }
        let made = OrbSim()
        registry[key] = made
        return made
    }
    private static let ease = OrbBezier(x1: 0.25, y1: 0.8, x2: 0.25, y2: 1)
    private static let blendTime = 1.0

    func draw(_ context: inout GraphicsContext, size: CGSize, state target: AlborOrb.State, now: Double, still: Bool, inverted: Bool) {
        let dt = last == 0 ? 0 : min(0.25, max(0, now - last))
        last = now
        if state != target {
            // Ease from what is on screen now, to the new state.
            from = state == nil ? nil : current
            state = target; since = now; blendStart = now
        }
        let t = still ? 0 : now - since
        var look = OrbLook.of(target, t: t, inverted: inverted)
        if let from {
            let u = (now - blendStart) / Self.blendTime
            if u >= 1 { self.from = nil } else { look = OrbLook.mix(from, look, Self.ease(u)) }
        }
        current = look
        // Idle at rest changes slowly (12 a second since its edge moves: at 5 it stepped); the glance (and any change of state) needs more frames.
        let glancing = target == .idle && (t / 16).truncatingRemainder(dividingBy: 1) > 0.55 && (t / 16).truncatingRemainder(dividingBy: 1) < 0.97
        interval = from != nil || glancing ? 1.0 / 24.0 : target == .idle ? 1.0 / 12.0 : target == .stuck ? 1.0 / 20.0 : 1.0 / 24.0
        if !still {
            cloud1 += dt / max(1, look.cloudt)
            cloud2 += dt / max(1, look.cloudt * 1.45)
            flow += dt / max(1, look.flow)
            mist += dt / max(1, look.mistt)
        }
        render(&context, size: size, look: look, rim: !inverted)
    }

    // MARK: drawing

    private func render(_ context: inout GraphicsContext, size: CGSize, look l: OrbLook, rim: Bool) {
        let whole = min(size.width, size.height)
        let s = whole / OrbMist.spread
        let em = s / 10
        let pad = (whole - s) / 2
        /// All of the picture, in the orb's own units.
        let all = CGRect(x: -pad, y: -pad, width: whole, height: whole)
        var o = context
        o.translateBy(x: whole / 2, y: whole / 2)
        o.scaleBy(x: l.orbScale, y: l.orbScale)
        o.translateBy(x: -s / 2, y: -s / 2)
        // The mist is laid on the finished picture, once: layer by layer it would thicken.
        o.clipToLayer { drawMist($0, s, all, l) }
        o.drawLayer { c in
            c.fill(Path(all), with: .color(Self.color(l.base)))
            drawRig(c, s, l)
            drawLiquid(c, s, em, l, over: all)
            drawBrush(c, s, over: all)
            if l.bandOp > 0.003 { drawBand(c, s, l) }
            // The mist is whole behind the mark and only a thin veil in front of it, so it never hides it (owner, 23 Dec 2026).
            drawMist(over: c, s, l, strength: 1)
            drawMark(c, s, em, l)
            drawMist(over: c, s, l, strength: OrbMist.veil)
            var g = c
            g.blendMode = .overlay
            g.opacity = 0.14
            g.draw(g.resolve(Image(decorative: OrbTextures.shared.grain, scale: 1)), in: all)
            // For OrbInverted, here so it takes the moving edge: this darkens to what comes out lifted to slate.
            if !rim {
                var k = c
                k.blendMode = .multiply
                k.fill(Path(all), with: .color(Color(.sRGB, red: 0.759, green: 0.784, blue: 0.843)))
            }
            if rim {
                c.fill(Path(all), with: .radialGradient(Gradient(colors: [.black.opacity(0), .black.opacity(0.12)]),
                                                        center: CGPoint(x: s / 2, y: s / 2), startRadius: s * 0.3, endRadius: s * 0.5))
            }
        }
    }

    /// The ball's thickness, moving (owner, 23 Dec 2026: "a little bit more motion", and more of it while it thinks).
    /// Two mists turn against each other, half and half, so the edge billows and never seems to spin; stirred up,
    /// two with bigger puffs take over and the whole swells. All are whole behind the mark, so it is never touched.
    private func drawMist(_ c: GraphicsContext, _ s: CGFloat, _ all: CGRect, _ l: OrbLook) {
        let swell = 1 + 0.04 * l.stir + 0.025 * (1 + l.stir) * sin(mist * 3 * 2 * .pi)
        let t = OrbTextures.shared
        for (texture, turn, weight) in [(t.mist, mist, 1 - l.stir), (t.mist2, -0.7 * mist, 1 - l.stir),
                                        (t.wild, 0.8 * mist, l.stir), (t.wild2, -mist, l.stir)] where weight > 0.004 {
            var m = c
            m.blendMode = .plusLighter
            m.opacity = weight / 2
            m.translateBy(x: s / 2, y: s / 2)
            m.rotate(by: .degrees(turn * 360))
            m.scaleBy(x: swell, y: swell)
            m.translateBy(x: -s / 2, y: -s / 2)
            m.draw(m.resolve(Image(decorative: texture, scale: 1)), in: all)
        }
    }

    private static func color(_ v: SIMD4<Double>) -> Color { Color(.sRGB, red: v.x, green: v.y, blue: v.z, opacity: v.w) }

    /// A soft blob of light: a radial gradient to nothing on an ellipse of the given centre and size (in orbs).
    private func blob(_ c: GraphicsContext, _ s: CGFloat, cx: Double, cy: Double, w: Double, h: Double, color: SIMD4<Double>, opacity: Double) {
        var b = c
        b.opacity = opacity
        b.translateBy(x: cx * s, y: cy * s)
        b.scaleBy(x: 1, y: h / w)
        let r = w * s / 2
        let ink = Self.color(color)
        b.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)),
               with: .radialGradient(Gradient(colors: [ink, ink.opacity(0)]), center: .zero, startRadius: 0, endRadius: r))
    }

    private func drawRig(_ c: GraphicsContext, _ s: CGFloat, _ l: OrbLook) {
        var r = c
        r.translateBy(x: s / 2, y: s / 2)
        r.rotate(by: .degrees(l.rigRot))
        r.translateBy(x: 0, y: l.rigTy / 100 * s)
        r.translateBy(x: -s / 2, y: -s / 2)
        // key: 90% at left -20%, top -24%; fill: 60% at 55%, 48%; dark: 70 by 55 at 40%, 48%
        blob(r, s, cx: 0.25, cy: 0.21, w: 0.9, h: 0.9, color: l.light, opacity: 1)
        blob(r, s, cx: 0.85, cy: 0.78, w: 0.6, h: 0.6, color: l.light2, opacity: 0.7)
        blob(r, s, cx: 0.75, cy: 0.755, w: 0.7, h: 0.55, color: l.dark, opacity: 0.55)
    }

    private func drawLiquid(_ c: GraphicsContext, _ s: CGFloat, _ em: CGFloat, _ l: OrbLook, over all: CGRect) {
        var q = c
        q.blendMode = .softLight
        q.opacity = l.liq
        let image = q.resolve(Image(decorative: OrbTextures.shared.liquid, scale: 1))
        let tile = 14 * em
        let off = (flow - floor(flow)) * tile
        var x = (-s / 2 + off).truncatingRemainder(dividingBy: tile) - tile
        while x < all.maxX {
            var y = (-s / 2 + off).truncatingRemainder(dividingBy: tile) - tile
            while y < all.maxY {
                q.draw(image, in: CGRect(x: x, y: y, width: tile, height: tile))
                y += tile
            }
            x += tile
        }
    }

    private func drawBrush(_ c: GraphicsContext, _ s: CGFloat, over all: CGRect) {
        var q = c
        q.blendMode = .overlay
        q.opacity = 0.16
        q.translateBy(x: s / 2, y: s / 2)
        q.rotate(by: .degrees(-28))
        q.translateBy(x: -s / 2, y: -s / 2)
        // Turned, it still covers the corners.
        let layer = all.insetBy(dx: -0.2 * all.width, dy: -0.2 * all.height)
        q.clip(to: Path(layer))
        let image = q.resolve(Image(decorative: OrbTextures.shared.brush, scale: 1))
        let tile = 0.9 * s
        // The tiles start where they always did (-0.2), and one or more before it.
        let first = -0.2 * s - tile * ((-0.2 * s - layer.minX) / tile).rounded(.up)
        var x = first
        while x < layer.maxX {
            var y = first
            while y < layer.maxY {
                q.draw(image, in: CGRect(x: x, y: y, width: tile, height: tile))
                y += tile
            }
            x += tile
        }
    }

    /// The chrome reflection: a diagonal band (118 degrees) in a box 180% of the orb, sliding across.
    private func drawBand(_ c: GraphicsContext, _ s: CGFloat, _ l: OrbLook) {
        var b = c
        b.blendMode = .multiply
        b.opacity = l.bandOp
        let side = 1.8 * s
        let box = CGRect(x: -0.4 * s + l.bandX / 100 * side, y: -0.4 * s + l.bandY / 100 * side, width: side, height: side)
        let angle = 118.0 * .pi / 180
        let d = CGPoint(x: sin(angle), y: -cos(angle))
        let half = side * (abs(sin(angle)) + abs(cos(angle))) / 2
        let mid = CGPoint(x: box.midX, y: box.midY)
        let ink = Self.color(l.bandc)
        let clear = ink.opacity(0)
        b.fill(Path(box), with: .linearGradient(
            Gradient(stops: [.init(color: clear, location: 0.32), .init(color: ink, location: 0.45),
                             .init(color: ink, location: 0.50), .init(color: clear, location: 0.63)]),
            startPoint: CGPoint(x: mid.x - d.x * half, y: mid.y - d.y * half),
            endPoint: CGPoint(x: mid.x + d.x * half, y: mid.y + d.y * half)))
    }

    /// The mark at 86% of the orb, left 7%, top 3%: the arch with its window cut out, the window moved like an eye.
    private func drawMark(_ c: GraphicsContext, _ s: CGFloat, _ em: CGFloat, _ l: OrbLook) {
        let box = 0.86 * s
        let k = box / 120
        let window = AlborOrbMark.windowBounds
        let ink = Self.color(l.markc)
        for (blend, weight) in [(GraphicsContext.BlendMode.multiply, l.wMul), (.normal, l.wNormal), (.screen, l.wScreen)] where weight > 0.004 {
            var m = c
            m.blendMode = blend
            m.opacity = l.markOp * weight
            let ox = box / 2, oy = box * l.markOy
            m.translateBy(x: 0.07 * s + ox, y: 0.03 * s + oy)
            m.translateBy(x: 0, y: l.markTy / 100 * box)
            m.rotate(by: .degrees(l.markRot))
            m.scaleBy(x: l.markScale, y: l.markScale)
            m.translateBy(x: -ox, y: -oy)
            m.drawLayer { layer in
                layer.addFilter(.blur(radius: l.markBlur * em))
                layer.scaleBy(x: k, y: k)
                layer.fill(Path(AlborOrbMark.arch), with: .color(ink))
                // The window, moved about its own middle (translate in percent of its own size, then scale).
                layer.blendMode = .destinationOut
                layer.translateBy(x: window.midX + l.eyeTx / 100 * window.width, y: window.midY + l.eyeTy / 100 * window.height)
                layer.scaleBy(x: l.eyeSx, y: l.eyeSy)
                layer.translateBy(x: -window.midX, y: -window.midY)
                layer.fill(Path(AlborOrbMark.window), with: .color(.black))
            }
        }
    }

    /// The two drifting mists.
    private func drawMist(over c: GraphicsContext, _ s: CGFloat, _ l: OrbLook, strength: Double) {
        let t = OrbTextures.shared
        drawCloud(c, s, texture: t.cloud2, phase: cloud2, from: (6, 4), to: (-7, -3), color: l.cloudc, opacity: l.fog * 0.8 * strength)
        drawCloud(c, s, texture: t.cloud1, phase: cloud1, from: (-6, -3), to: (7, 4), color: l.cloudc, opacity: l.fog * strength)
    }

    /// A mist layer: 220% of the orb, drifting between two offsets (in percent of itself) and back, eased.
    private func drawCloud(_ c: GraphicsContext, _ s: CGFloat, texture: CGImage, phase: Double,
                           from: (Double, Double), to: (Double, Double), color: SIMD4<Double>, opacity: Double) {
        let p = phase - 2 * floor(phase / 2)
        let u = OrbMove.drift(p < 1 ? p : 2 - p)
        let side = 2.2 * s
        let dx = (from.0 + (to.0 - from.0) * u) / 100 * side
        let dy = (from.1 + (to.1 - from.1) * u) / 100 * side
        var q = c
        q.opacity = opacity
        var image = q.resolve(Image(decorative: texture, scale: 1).renderingMode(.template))
        image.shading = .color(Self.color(color))
        q.draw(image, in: CGRect(x: -0.6 * s + dx, y: -0.6 * s + dy, width: side, height: side))
    }
}

extension AlborOrbMark {
    /// The window's own bounds, the box its eye moves and scales about.
    static let windowBounds = window.boundingBoxOfPath
}

// MARK: the noise, made once

/// Seamless fractal gradient noise like the sheet's feTurbulence, as images: the liquid in the metal, the
/// brushed grain, the film grain, two mist layers (alpha from 2.6 R - 1.05), and the mist the ball itself is made of.
private final class OrbTextures: @unchecked Sendable {
    static let shared = OrbTextures()

    let liquid: CGImage
    let brush: CGImage
    let grain: CGImage
    let cloud1: CGImage
    let cloud2: CGImage
    let mist: CGImage
    let mist2: CGImage
    let wild: CGImage
    let wild2: CGImage

    private init() {
        liquid = Self.liquidImage()
        brush = Self.brushImage()
        grain = Self.grainImage()
        cloud1 = Self.cloudImage(cycles: 4.8, seed: 4)
        cloud2 = Self.cloudImage(cycles: 3.3, seed: 11)
        mist = Self.mistImage(seed: 0, uneven: OrbMist.uneven)
        mist2 = Self.mistImage(seed: 17, uneven: OrbMist.uneven)
        wild = Self.mistImage(seed: 31, uneven: OrbMist.wild)
        wild2 = Self.mistImage(seed: 44, uneven: OrbMist.wild)
    }

    // MARK: noise

    private static func hash(_ x: Int, _ y: Int, _ seed: Int) -> UInt32 {
        var h = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ seed &* 1442695041)
        h = (h ^ (h >> 13)) &* 1274126177
        h = (h ^ (h >> 16)) &* 2246822519
        return h ^ (h >> 15)
    }
    private static func unit(_ x: Int, _ y: Int, _ seed: Int) -> Double { Double(hash(x, y, seed)) / 4294967296.0 }

    /// Perlin gradient noise (about -0.7...0.7); `period` > 0 repeats it every that many cells.
    private static func perlin(_ x: Double, _ y: Double, period: Int, seed: Int) -> Double {
        let x0 = Int(floor(x)), y0 = Int(floor(y))
        let fx = x - Double(x0), fy = y - Double(y0)
        func wrap(_ i: Int) -> Int { period > 0 ? ((i % period) + period) % period : i }
        func dot(_ ix: Int, _ iy: Int, _ dx: Double, _ dy: Double) -> Double {
            let a = unit(wrap(ix), wrap(iy), seed) * 2 * .pi
            return cos(a) * dx + sin(a) * dy
        }
        func fade(_ t: Double) -> Double { t * t * t * (t * (t * 6 - 15) + 10) }
        let u = fade(fx), v = fade(fy)
        let n00 = dot(x0, y0, fx, fy), n10 = dot(x0 + 1, y0, fx - 1, fy)
        let n01 = dot(x0, y0 + 1, fx, fy - 1), n11 = dot(x0 + 1, y0 + 1, fx - 1, fy - 1)
        let a = n00 + (n10 - n00) * u, b = n01 + (n11 - n01) * u
        return a + (b - a) * v
    }

    /// feTurbulence fractalNoise: four octaves, (sum + 1) / 2.
    private static func fractal(_ u: Double, _ v: Double, cycles: Int, seed: Int, periodic: Bool) -> Double {
        var sum = 0.0, f = 1.0
        for o in 0..<4 {
            sum += perlin(u * Double(cycles) * f, v * Double(cycles) * f, period: periodic ? cycles * Int(f) : 0, seed: seed &+ o * 31) / f
            f *= 2
        }
        return min(1, max(0, (sum + 1) / 2))
    }

    private static func image(_ w: Int, _ h: Int, _ pixel: (Int, Int) -> (r: Double, g: Double, b: Double, a: Double)) -> CGImage {
        var data = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let p = pixel(x, y)
                let a = min(1, max(0, p.a))
                let i = (y * w + x) * 4
                data[i] = UInt8(min(1, max(0, p.r)) * a * 255 + 0.5)
                data[i + 1] = UInt8(min(1, max(0, p.g)) * a * 255 + 0.5)
                data[i + 2] = UInt8(min(1, max(0, p.b)) * a * 255 + 0.5)
                data[i + 3] = UInt8(a * 255 + 0.5)
            }
        }
        let provider = CGDataProvider(data: Data(data) as CFData)!
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }

    /// Greyscale as saturate(0) makes it, then to the screen's curve from the filter's linear light.
    private static func toScreen(_ linear: Double) -> Double { pow(min(1, max(0, linear)), 1 / 2.2) }
    private static func luma(_ r: Double, _ g: Double, _ b: Double) -> Double { 0.213 * r + 0.715 * g + 0.072 * b }

    // MARK: the images

    /// Slow low-frequency noise, gamma 1.6, with its own noise in the alpha. Tiles seamlessly (14em).
    private static func liquidImage() -> CGImage {
        let n = 256
        return image(n, n) { x, y in
            let u = Double(x) / Double(n), v = Double(y) / Double(n)
            let r = fractal(u, v, cycles: 4, seed: 7, periodic: true)
            let g = fractal(u, v, cycles: 4, seed: 17, periodic: true)
            let b = fractal(u, v, cycles: 4, seed: 27, periodic: true)
            let a = fractal(u, v, cycles: 4, seed: 37, periodic: true)
            let grey = toScreen(pow(luma(r, g, b), 1.6))
            return (grey, grey, grey, a)
        }
    }

    /// Streaks: fine across, long along (the sheet's .9 by .02 base frequency), seamless (9em).
    private static func brushImage() -> CGImage {
        let n = 256
        func column(_ x: Int, _ v: Double, _ seed: Int) -> Double {
            var sum = 0.0, amp = 1.0
            for o in 0..<2 {
                let cells = 4 << o
                let fy = v * Double(cells)
                let y0 = Int(floor(fy)), t = fy - Double(y0)
                let s = t * t * (3 - 2 * t)
                let a = unit(x, y0 % cells, seed + o * 7) * 2 - 1, b = unit(x, (y0 + 1) % cells, seed + o * 7) * 2 - 1
                sum += (a + (b - a) * s) * amp
                amp *= 0.5
            }
            return min(1, max(0, 0.5 + sum * 0.2))
        }
        return image(n, n) { x, y in
            let v = Double(y) / Double(n)
            let grey = toScreen(luma(column(x, v, 3), column(x, v, 13), column(x, v, 23)))
            return (grey, grey, grey, column(x, v, 33))
        }
    }

    /// Fine film grain.
    private static func grainImage() -> CGImage {
        let n = 192
        func noise(_ x: Int, _ y: Int, _ seed: Int) -> Double { 0.5 + (unit(x, y, seed) + unit(x, y, seed + 1) - 1) * 0.3 }
        return image(n, n) { x, y in
            let grey = toScreen(luma(noise(x, y, 5), noise(x, y, 15), noise(x, y, 25)))
            return (grey, grey, grey, noise(x, y, 35))
        }
    }

    /// Mist: alpha = 2.6 R - 1.05 of fractal noise, white, softened a little (the sheet blurs it .18em).
    private static func cloudImage(cycles: Double, seed: Int) -> CGImage {
        let n = 256
        let whole = Int(cycles.rounded(.up)) + 1
        var alpha = [Double](repeating: 0, count: n * n)
        for y in 0..<n {
            for x in 0..<n {
                let u = Double(x) / Double(n) * cycles / Double(whole), v = Double(y) / Double(n) * cycles / Double(whole)
                let r = fractal(u, v, cycles: whole, seed: seed, periodic: false)
                alpha[y * n + x] = min(1, max(0, 2.6 * r - 1.05))
            }
        }
        // three box passes each way: close to a gaussian of about 2 px
        var tmp = alpha
        for _ in 0..<3 {
            for y in 0..<n {
                for x in 0..<n {
                    var s = 0.0
                    for d in -1...1 { s += alpha[y * n + min(n - 1, max(0, x + d))] }
                    tmp[y * n + x] = s / 3
                }
            }
            for y in 0..<n {
                for x in 0..<n {
                    var s = 0.0
                    for d in -1...1 { s += tmp[min(n - 1, max(0, y + d)) * n + x] }
                    alpha[y * n + x] = s / 3
                }
            }
        }
        return image(n, n) { x, y in (1, 1, 1, alpha[y * n + x]) }
    }

    /// The ball's own thickness: whole behind the mark, then one long uneven fade to nothing (`OrbMist`).
    private static func mistImage(seed: Double, uneven: Double) -> CGImage {
        let n = 256
        return image(n, n) { x, y in
            let u = ((Double(x) + 0.5) / Double(n) * 2 - 1) * OrbMist.spread, v = ((Double(y) + 0.5) / Double(n) * 2 - 1) * OrbMist.spread
            return (1, 1, 1, OrbMist.alpha(u, v, seed: seed, uneven: uneven))
        }
    }
}

/// How thick the orb is at a point, in orb radii from its middle (owner, 23 Dec 2026: no sharp circle, "fades into
/// mist", round, clear of the mark, "the mist edge fades nicely into the body, which is thicker").
private enum OrbMist {
    /// The picture's width in orbs: the last of the mist is at 1.63 radii, further when stirred up.
    static let spread = 1.84
    /// Whole to here (the mark ends at 0.72), nothing from `gone`; `thin` pulls the thickness in towards the body.
    static let solid = 0.76, gone = 1.46, thin = 1.9
    /// How strong the drifting mist is in front of the mark, of what it is behind it.
    static let veil = 0.4
    /// How far the noise moves the fade in and out: more, and it is less round.
    static let uneven = 0.42, wild = 0.72

    static func alpha(_ x: Double, _ y: Double, seed: Double, uneven: Double) -> Double {
        let r = (x * x + y * y).squareRoot()
        // The wild ones are big soft puffs, with none of the finest noise: that frayed the edge.
        let fine = uneven > Self.uneven ? 0.0 : 0.15
        let m = noise(x * 1.7 + 8 + seed, y * 1.7 + 5 + seed, fine: fine)
        return pow(1 - ease(solid, gone, r + (m - 0.5) * uneven * ease(0.7, 1.1, r)), thin)
    }

    private static func ease(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }
    private static func cell(_ x: Int, _ y: Int) -> Double {
        let i = Double((x & 63) + (y & 63) * 64)
        return abs((sin(i * 127.1 + 311.7) * 43758.5453).truncatingRemainder(dividingBy: 1))
    }
    private static func value(_ x: Double, _ y: Double) -> Double {
        let i = Int(floor(x)), j = Int(floor(y))
        let u = ease(0, 1, x - floor(x)), v = ease(0, 1, y - floor(y))
        let top = cell(i, j) * (1 - u) + cell(i + 1, j) * u, foot = cell(i, j + 1) * (1 - u) + cell(i + 1, j + 1) * u
        return top * (1 - v) + foot * v
    }
    private static func noise(_ x: Double, _ y: Double, fine: Double) -> Double {
        value(x, y) * (0.7 - fine) + value(x * 2 + 9, y * 2 + 4) * 0.3 + value(x * 4 + 3, y * 4 + 7) * fine
    }
}
