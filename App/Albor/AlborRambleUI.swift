// Licensed under GPL-3.0. See LICENSE.
//
//  AlborRambleUI.swift
//  Albor
//
//  Ramble's face (16 Dec 2026): the mic button the search bar, the notes and Ask Albor carry, the chip
//  that shows while you talk, and the hold-to-talk key. Open: hold the key and talk; let go and it's
//  typed where the cursor is.

import SwiftUI
import AppKit
import NookDesign
import NookUI

// MARK: - Mic button

/// The space's own color, as the rest of the chrome takes it (gold before one is set).
@MainActor private var rambleAccent: Color {
    NookDesign.Surface.readable(AlborAccent.shared.color ?? NookDesign.Surface.dawn)
}

struct AlborMicButton: View {
    let surface: AlborRambleSurface
    var color: Color = .secondary
    var radius: CGFloat = 10
    /// Where the words go when the cursor isn't in a text field.
    let insert: (String) -> Void
    /// In the Yab panel's composer: a quiet round button of Yab's small size (24), its ink and hover wash.
    var yab = false
    /// Its size there, when not the composer's: 36 in the Notes head, on the glass with its neighbours.
    var side: CGFloat?
    /// Larger buttons, for the panel's (yab) button: 36, as its Send.
    @AppStorage(AlborAIAccess.largeButtonsKey) private var largeButtons = false

    var body: some View {
        let ramble = AlborRamble.shared
        let listening = ramble.phase == .listening
        if AlborRamble.enabled {
            HStack(spacing: 6) {
                // The sound being picked up, beside the mic: it slides in when you start and out when you stop.
                if listening { VoiceMeter(level: ramble.level, maxHeight: yab ? 22 : 30).transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .trailing))) }
                else if ramble.phase == .tidying { TidyingDots().transition(.opacity) }

                micButton(ramble: ramble, listening: listening)
                .focusable(false)
                .disabled(ramble.phase == .preparing || ramble.phase == .tidying)
                .alborHelp(listening ? "Stop and type what you said" : "Ramble: talk instead of typing")
                .accessibilityLabel(listening ? "Stop Ramble" : "Start Ramble")
            }
            .animation(NookDesign.Motion.quick, value: ramble.phase)
        }
    }
}

extension AlborMicButton {
    @ViewBuilder fileprivate func micButton(ramble: AlborRamble, listening: Bool) -> some View {
        let button = Button {
            ramble.toggle(surface: surface, insert: insert)
        } label: {
            Label { Text("Ramble") } icon: {
                if yab {
                    YabMicGlyph(listening: listening, filled: listening, inHead: side != nil,
                                size: side != nil ? 20 : largeButtons ? 17.5 : 14)
                } else {
                    AlborIcon(.mic, filled: listening, animated: false)
                        .foregroundStyle(listening ? rambleAccent : color)
                }
            }
            .labelStyle(.iconOnly)
        }
        if yab {
            button.buttonStyle(AlborYabQuietRoundStyle(side: side ?? (largeButtons ? 36 : 24)))
        } else {
            button.buttonStyle(NookIconButtonStyleAlbor(on: false, radius: radius))
        }
    }
}

/// Yab's ink and muted words, as its panel draws them (YabDesign Palette: neutral 0.09 / 0.93, muted 0.28 / 0.82).
private enum YabInk {
    static let ink = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.93, alpha: 1) : NSColor(white: 0.09, alpha: 1) })
    static let muted = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.82, alpha: 1) : NSColor(white: 0.28, alpha: 1) })
}

private struct YabMicGlyph: View {
    let listening: Bool
    let filled: Bool
    /// Among the Notes head's buttons: their size (Yab's 15 is drawn in a box of 20) and their full ink.
    var inHead = false
    var size: CGFloat = 14
    @Environment(\.alborIconHover) private var hovering

    var body: some View {
        AlborIcon(.mic, size: size, filled: filled, animated: false)
            .foregroundStyle(listening ? rambleAccent : hovering || inHead ? YabInk.ink : YabInk.muted)
    }
}

/// Yab's `.yab(.quiet, .small, icon: .round)`: a 24 circle, a wash of the ink on hover (6%) and press (10%).
private struct AlborYabQuietRoundStyle: ButtonStyle {
    var side: CGFloat = 24
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.alborIconHover, hovering)
            .frame(minWidth: side, minHeight: side)
            .background(Circle().fill(YabInk.ink.opacity(configuration.isPressed ? 0.1 : hovering ? 0.06 : 0)))
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(configuration.isPressed ? .spring(duration: 0.16, bounce: 0) : .spring(duration: 0.28, bounce: 0), value: configuration.isPressed)
            .opacity(enabled ? 1 : 0.72)
            .onHover { hovering = $0 && enabled }
            .animation(NookDesign.Motion.quick, value: hovering)
    }
}

/// A live meter: thirteen bars in the space's color that rise and fall with the voice, tallest in the middle and
/// fading toward the ends. Each has its own rhythm, so a steady voice still ripples, and in a pause they breathe.
private struct VoiceMeter: View {
    let level: Float
    private let count = 13
    private let barWidth: CGFloat = 3.5
    private let gap: CGFloat = 3
    var maxHeight: CGFloat = 30

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: gap) {
                ForEach(0..<count, id: \.self) { i in
                    let from = abs(Double(i) - Double(count - 1) / 2) / (Double(count - 1) / 2)   // 0 middle ... 1 ends
                    let reach = 1 - 0.62 * from * from
                    let wave = 0.5 + 0.5 * sin(t * (7.5 + Double(i % 3) * 1.7) + Double(i) * 0.85)
                    let breathe = 0.09 + 0.07 * (0.5 + 0.5 * sin(t * 2.3 + Double(i) * 0.55))
                    // Quiet speech should still move: the level is lifted before it is used.
                    let lifted = pow(Double(level), 0.7)
                    let amount = min(1, (breathe + lifted * (0.4 + 0.6 * wave)) * reach)
                    Capsule(style: .continuous)
                        .fill(rambleAccent.opacity(1 - 0.5 * from))
                        .frame(width: barWidth, height: 4 + (maxHeight - 4) * amount)
                }
            }
            .frame(width: CGFloat(count) * barWidth + CGFloat(count - 1) * gap, height: maxHeight)
        }
        .accessibilityHidden(true)
    }
}

/// Three dots that rise one after another while what was said is tidied.
private struct TidyingDots: View {
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3.5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(rambleAccent.opacity(0.9))
                        .frame(width: 4, height: 4)
                        .offset(y: -3 * max(0, sin(t * 6.5 - Double(i) * 0.9)))
                }
            }
            .frame(width: 20, height: 20)
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// Tells Ramble where the words from the hold-to-talk key go while this is showing.
    func rambleSurface(_ surface: AlborRambleSurface) -> some View {
        onAppear { AlborRamble.shared.surface = surface }
            .onDisappear { if AlborRamble.shared.surface == surface { AlborRamble.shared.surface = nil } }
    }
}

// MARK: - Hold to talk

extension AlborRamble {
    /// Which key is held to talk. Right-hand modifiers, so the left ones keep their shortcuts.
    enum HoldKey: String, CaseIterable, Identifiable {
        case rightOption, rightCommand, function, off
        var id: String { rawValue }
        var title: String {
            switch self {
            case .rightOption: "Right Option ⌥"
            case .rightCommand: "Right Command ⌘"
            case .function: "Fn"
            case .off: "Off"
            }
        }
        var keyCode: UInt16? {
            switch self {
            case .rightOption: 61
            case .rightCommand: 54
            case .function: 63
            case .off: nil
            }
        }
        var flag: NSEvent.ModifierFlags {
            switch self {
            case .rightOption: .option
            case .rightCommand: .command
            case .function: .function
            case .off: []
            }
        }
    }

    static var holdKey: HoldKey {
        HoldKey(rawValue: UserDefaults.standard.string(forKey: Keys.holdKey) ?? "") ?? .rightOption
    }

    /// Watches the key inside Albor (no system-wide tap, so nothing to grant): hold it for a moment and
    /// Ramble listens; let go and it types. Any other key pressed meanwhile means it was a shortcut, not a
    /// press to talk. Esc throws away what was said. Call once.
    static func installHoldKey() {
        guard Hold.monitor == nil else { return }
        Hold.monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            MainActor.assumeIsolated { Hold.handle(event) }
            return event
        }
    }

    @MainActor
    private enum Hold {
        nonisolated(unsafe) static var monitor: Any?
        static var pending: Task<Void, Never>?
        static var startedByKey = false

        static func handle(_ event: NSEvent) {
            let ramble = AlborRamble.shared
            if event.type == .keyDown {
                // Some other key: this was a chord, not a press to talk.
                pending?.cancel(); pending = nil
                if event.keyCode == 53, ramble.isActive { ramble.cancel(); startedByKey = false }
                return
            }
            let key = AlborRamble.holdKey
            guard AlborRamble.enabled, let code = key.keyCode, event.keyCode == code else { return }
            if event.modifierFlags.contains(key.flag) {
                guard ramble.phase == .idle, NSApp.keyWindow?.firstResponder is NSTextView else { return }
                pending?.cancel()
                pending = Task { @MainActor in
                    // A beat, so a stray touch of the key does nothing.
                    try? await Task.sleep(for: .milliseconds(220))
                    guard !Task.isCancelled else { return }
                    startedByKey = true
                    ramble.start(surface: ramble.surface ?? .search, insert: { _ in })
                }
            } else {
                pending?.cancel(); pending = nil
                guard startedByKey else { return }
                startedByKey = false
                if ramble.phase == .listening { ramble.finish() } else { ramble.cancel() }
            }
        }
    }
}
