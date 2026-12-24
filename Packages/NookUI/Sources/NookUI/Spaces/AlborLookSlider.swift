// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLookSlider.swift
//  NookUI
//
//  The space picker's two sliders, from Yab's LookSlider.swift (Copyright 2026 Serafim Korablev, Apache-2.0):
//  transparency as a wave that flattens past the pill, and texture. The pill is taken
//  where it's held, a press on the track glides it there, ⌥ slows a drag to a quarter, a sideways scroll moves it,
//  and a double click puts it back. Changed: each has its name and value over it, in place of a label over the
//  pill; the texture's track wears the texture (owner, 22 Dec 2026), where Yab's is a scatter of dots; Yab's glass step past the wave's end is left out (Glass is in the picker's ⋯ menu); the trackpad's knock
//  uses the public haptics; and the mouse is taken by AlborPadInput.
//

#if os(macOS)
import AppKit
import SwiftUI
import NookDesign
import NookTabsCore

/// The space picker's transparency, for another place that wears a colour: split view's panel.
public struct AlborTransparencySlider: View {
    /// How much of the colour there is, 0 to 1.
    @Binding var strength: Double
    let reset: Double

    public init(strength: Binding<Double>, reset: Double) {
        _strength = strength
        self.reset = reset
    }

    public var body: some View {
        AlborLookSlider(track: .wave, value: 1 - strength, step: 0.2, reset: 1 - reset,
                        name: "Transparency", says: { "\(Int(($0 * 100).rounded()))%" }) { strength = 1 - Double($0) }
    }
}

struct AlborLookSlider: View {
    enum Track { case wave, texture(AlborWornTexture) }
    /// What the track is showing, with a step to the one before or after it.
    struct Kind { let name: String; let turn: (Int) -> Void }

    let track: Track
    let value: CGFloat
    /// The trackpad ticks every this much.
    let step: Double
    /// Where a double click puts it back.
    let reset: CGFloat
    /// The stops it rounds to, if any.
    var stops: Int?
    let name: String
    var kind: Kind?
    /// The value in words, at the end of the name's line.
    let says: (CGFloat) -> String
    let change: (CGFloat) -> Void

    @State private var hand = AlborSliderHand()
    @State private var hover = false
    @State private var held = false

    static let thumb = CGSize(width: 10, height: 26)

    var body: some View {
        VStack(spacing: NookDesign.Spacing.xs) {
            HStack(spacing: NookDesign.Spacing.md) {
                Text(name)
                if let kind { AlborKindStepper(name: kind.name, turn: kind.turn) }
                Spacer(minLength: 0)
                Text(says(value)).monospacedDigit().foregroundStyle(.secondary)
            }
            .font(NookDesign.Font.label)
            .lineLimit(1)
            slider
                .accessibilityElement()
                .accessibilityLabel(name)
                .accessibilityValue(says(value))
                .accessibilityAdjustableAction { direction in
                    sync()
                    hand.put(hand.current + (direction == .increment ? 0.1 : -0.1))
                }
        }
    }

    private var slider: some View {
        GeometryReader { geo in
            let travel = max(1, geo.size.width - Self.thumb.width)
            let x = Self.thumb.width / 2 + value * travel
            let lifted = hover || held
            // Taller than the textured track, so it stands out of it at both ends.
            let onTrack = if case .texture = track { true } else { false }
            ZStack {
                Group {
                    switch track {
                    case .wave: WaveTrack(value: value).padding(.horizontal, Self.thumb.width / 2)
                    case .texture(let worn): TextureTrack(worn: worn)
                    }
                }
                Capsule()
                    .fill(.white)
                    .overlay(Capsule().strokeBorder(.black.opacity(0.22), lineWidth: 0.5))
                    .frame(width: Self.thumb.width, height: Self.thumb.height + (onTrack ? 4 : 0) + (lifted ? 4 : 0))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .animation(NookDesign.Motion.quick, value: lifted)
                    .position(x: x, y: geo.size.height / 2)
            }
            .overlay {
                AlborPadInput(
                    began: { at, clicks in
                        held = true
                        sync()
                        hand.travel = travel
                        hand.begin(at: at.x, thumb: x, travel: travel, twice: clicks > 1, reset: reset)
                    },
                    moved: { hand.move(to: $0.x, travel: travel) },
                    ended: { held = false },
                    hovered: { at in
                        if (at != nil) != hover { hover = at != nil; hand.rest() }
                    },
                    scrolled: { event in
                        sync()
                        hand.travel = travel
                        return hand.scrolled(event)
                    })
            }
        }
        .frame(height: 32)
        .onChange(of: value) { _, value in hand.current = value }
        .onDisappear { hand.stop() }
    }

    private func sync() {
        hand.current = value
        hand.step = step
        hand.stops = stops
        hand.change = change
    }
}

/// What a slider's pill does between renders: held, gliding, scrolled. Kept apart from the view so a glide's
/// frames and a scroll's events each start from the value last put, not from the render they began in.
@MainActor
private final class AlborSliderHand {
    var current: CGFloat = 0
    var step = 0.1
    var stops: Int?
    var change: (CGFloat) -> Void = { _ in }
    var travel: CGFloat = 1

    private var offset: CGFloat = 0
    private var raw: CGFloat = 0
    private var lastX: CGFloat = 0
    private var moved = false
    private var dead = false
    private var glider: Timer?
    private var wheel: CGFloat?

    private static let half = AlborLookSlider.thumb.width / 2
    private static func clamp(_ v: CGFloat) -> CGFloat { min(1, max(0, v)) }

    func begin(at start: CGFloat, thumb: CGFloat, travel: CGFloat, twice: Bool, reset: CGFloat) {
        moved = false
        dead = twice
        lastX = start
        raw = current
        if twice { glide(to: reset); return }
        // On the pill (and a little round it) it's taken where it's held; on the track it glides to the press.
        if abs(start - thumb) <= Self.half + 6 {
            offset = start - thumb
            stop()
        } else {
            offset = 0
            glide(to: (start - Self.half) / travel)
        }
    }

    func move(to x: CGFloat, travel: CGFloat) {
        guard !dead else { return }
        if !moved {
            guard abs(x - lastX) > 3 else { return }
            moved = true
            stop()
            raw = current
        }
        if NSEvent.modifierFlags.contains(.option) {
            raw = Self.clamp(raw + (x - lastX) * 0.25 / travel)
            offset = x - (Self.half + raw * travel)
        } else {
            raw = Self.clamp((x - offset - Self.half) / travel)
        }
        lastX = x
        put(raw)
    }

    func put(_ raw: CGFloat) {
        let clamped = Self.clamp(raw)
        let value = stops.map { (clamped * CGFloat($0)).rounded() / CGFloat($0) } ?? clamped
        guard value != current else { return }
        feel(Double(current), Double(value))
        current = value
        change(value)
    }

    /// A firmer tap at either end, a tick at each mark on the way.
    private func feel(_ old: Double, _ new: Double) {
        let lo = min(old, new) / step, hi = max(old, new) / step
        if new == 0 || new == 1 {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        } else if (lo - 1e-9).rounded(.up) <= (hi + 1e-9).rounded(.down) {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
    }

    func glide(to target: CGFloat) {
        stop()
        let from = current, to = Self.clamp(target), began = CACurrentMediaTime()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, !NookDesign.Motion.isReduced else { put(to); return }
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let p = min(1, (CACurrentMediaTime() - began) / 0.16)
                self.put(from + (to - from) * CGFloat(1 - pow(1 - p, 3)))
                if p >= 1 { self.stop() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        glider = timer
    }

    func stop() {
        glider?.invalidate()
        glider = nil
    }

    /// The next scroll starts from the value as it is then.
    func rest() { wheel = nil }

    /// A scroll that goes more sideways than up or down moves the pill.
    func scrolled(_ event: NSEvent) -> Bool {
        let dx = event.scrollingDeltaX
        guard abs(dx) > abs(event.scrollingDeltaY) else { return false }
        stop()
        if event.phase == .began || wheel == nil { wheel = current }
        // With natural scrolling the delta goes the fingers' way.
        let fingers = (event.isDirectionInvertedFromDevice ? dx : -dx) * (event.hasPreciseScrollingDeltas ? 1 : 8)
        let next = Self.clamp((wheel ?? current) + fingers / travel)
        wheel = next
        put(next)
        return true
    }
}

/// A wave at full height up to the pill, dying away past it.
private struct WaveTrack: View {
    let value: CGFloat

    var body: some View {
        Canvas { context, size in
            let cut = value * size.width, mid = size.height / 2
            var path = Path()
            var t: CGFloat = 0
            while t <= size.width {
                let amp: CGFloat = t < cut ? 5 : 5 * CGFloat(exp(-Double(t - cut) / 10))
                // Once it has died away, one straight line: point by point it printed specks where the points met.
                if t > cut, amp < 0.05 { path.addLine(to: CGPoint(x: size.width, y: mid)); break }
                let p = CGPoint(x: t, y: mid - amp * sin(t / size.width * 5 * 2 * .pi))
                if t == 0 { path.move(to: p) } else { path.addLine(to: p) }
                t += 1
            }
            context.stroke(path, with: .color(.primary.opacity(0.55)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// What a texture track is made of: the space's colour, and its texture at its strongest.
struct AlborWornTexture: Equatable {
    let colors: [Color]
    let overlay: SpaceTheme.Overlay
    let opacity: Double
}

/// The space's own colour wearing the texture: bare at the left, at its strongest on the right, so each place on
/// the track looks as the space would with the pill there.
private struct TextureTrack: View {
    let worn: AlborWornTexture

    var body: some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.sm)
        shape
            .fill(LinearGradient(colors: worn.colors, startPoint: .top, endPoint: .bottom))
            .overlay {
                FilmGrain(opacity: worn.opacity, overlay: worn.overlay, blend: .normal)
                    .id(worn.overlay)   // the last texture's tile must not stay a moment longer
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing))
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
            .frame(height: NookDesign.Spacing.xxxl)
            .accessibilityHidden(true)
    }
}
#endif
