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
    /// Where the words go when the cursor isn't in a text field.
    let insert: (String) -> Void

    var body: some View {
        let ramble = AlborRamble.shared
        let listening = ramble.phase == .listening
        if AlborRamble.enabled {
            HStack(spacing: 6) {
                // The sound being picked up, beside the mic: it slides in when you start and out when you stop.
                if listening { VoiceMeter(level: ramble.level).transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .trailing))) }
                else if ramble.phase == .tidying { TidyingDots().transition(.opacity) }

                Button {
                    ramble.toggle(surface: surface, insert: insert)
                } label: {
                    Label { Text("Ramble") } icon: {
                        AlborIcon(.mic, filled: listening, animated: false)
                            .foregroundStyle(listening ? rambleAccent : color)
                    }
                    .labelStyle(.iconOnly)
                }
                .buttonStyle(NookIconButtonStyleAlbor(on: false, radius: 10))
                .focusable(false)
                .disabled(ramble.phase == .preparing || ramble.phase == .tidying)
                .alborHelp(listening ? "Stop and type what you said" : "Ramble: talk instead of typing")
                .accessibilityLabel(listening ? "Stop Ramble" : "Start Ramble")
            }
            .animation(NookDesign.Motion.quick, value: ramble.phase)
        }
    }
}

/// A live meter: thirteen bars in the space's color that rise and fall with the voice, tallest in the middle and
/// fading toward the ends. Each has its own rhythm, so a steady voice still ripples, and in a pause they breathe.
private struct VoiceMeter: View {
    let level: Float
    private let count = 13
    private let barWidth: CGFloat = 3.5
    private let gap: CGFloat = 3
    private let maxHeight: CGFloat = 30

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
