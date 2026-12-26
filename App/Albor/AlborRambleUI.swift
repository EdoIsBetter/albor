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
import NookWeb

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
    /// The voice shows under the typing area (AlborVoiceRow) instead of beside the mic.
    var voiceBelow = false
    /// Which AI panel it stands in, when two are open.
    var panel: Int?
    @Environment(BrowserWindowState.self) private var windowState: BrowserWindowState?
    /// Larger buttons, for the panel's (yab) button: 36, as its Send.
    @AppStorage(AlborAIAccess.largeButtonsKey) private var largeButtons = false

    var body: some View {
        let ramble = AlborRamble.shared
        // Only the mic of the place you are talking to shows it.
        let here = ramble.isAt(surface, in: windowState?.window, panel: panel), listening = here && ramble.phase == .listening
        if AlborRamble.enabled {
            HStack(spacing: 6) {
                // The sound being picked up, beside the mic: it slides in when you start and out when you stop.
                if listening, !voiceBelow { VoiceMeter(meter: ramble.meter, maxHeight: yab ? 22 : 30).transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .trailing))) }
                else if here, ramble.phase == .tidying { TidyingDots().transition(.opacity) }

                micButton(ramble: ramble, listening: listening)
                .alborSpot("mic")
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
            ramble.toggle(surface: surface, panel: panel, insert: insert)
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

/// A live strip of thick round bars in the space's color: your voice springs up out of a row of faint dots at the right and
/// slides off to the left. In a pause the bars are flat pills.
private struct VoiceMeter: View {
    let meter: AlborRambleMeter
    var maxHeight: CGFloat = 30
    var width: CGFloat = 80
    /// Dots still to come at the right.
    var ahead = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { context in
            let now = ProcessInfo.processInfo.systemUptime + context.date.timeIntervalSinceNow
            VoiceStrip(bars: AlborRambleStrip.bars(meter, now: now, count: VoiceStrip.count(maxHeight, in: width), ahead: ahead, bounce: !reduceMotion),
                       color: rambleAccent, maxHeight: maxHeight)
        }
        .frame(width: width)
        .accessibilityHidden(true)
    }
}

/// The voice under a typing area, as wide as it (owner, 24 Dec 2026). While the words are tidied it dims and goes quiet.
struct AlborVoiceRow: View {
    static let height: CGFloat = 28
    var body: some View {
        let ramble = AlborRamble.shared
        GeometryReader { geo in
            VoiceMeter(meter: ramble.meter, maxHeight: Self.height, width: geo.size.width, ahead: 4)
        }
        .frame(height: Self.height)
        .opacity(ramble.phase == .tidying ? 0.45 : 1)
        .animation(NookDesign.Motion.quick, value: ramble.phase)
        .allowsHitTesting(false)
    }
}

extension View {
    /// On a one-line search field: while you talk, what is typed and then, faintly, the words as they are heard. The
    /// newest stay in view. The field keeps the cursor under it and gets the tidied words at the end.
    func alborHeard(after typed: String, font: Font, color: Color, window: NSWindow?) -> some View {
        let heard = AlborRamble.shared.heard(in: .search, window: window), typed = AlborRamble.shared.replacesAll ? "" : typed
        return opacity(heard.isEmpty ? 1 : 0.001).overlay(alignment: .leading) {
            if !heard.isEmpty {
                (Text(typed.isEmpty || typed.last?.isWhitespace == true ? typed : typed + " ").foregroundStyle(color)
                    + Text(heard).foregroundStyle(color.opacity(0.5)))
                    .font(font)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// Hands a note's editor the words as they are heard.
struct AlborNoteHeard: View {
    let editor: AlborNoteEditor
    @Environment(BrowserWindowState.self) private var windowState: BrowserWindowState?

    var body: some View {
        let heard = AlborRamble.shared.heard(in: .notes, window: windowState?.window)
        Color.clear.onChange(of: heard, initial: true) { editor.view?.heard = heard }
    }
}

/// The same in the AI panel, whose message box makes room for it by the height told to `resize`.
struct AlborPanelVoice: View {
    let panel: Int
    let resize: (CGSize) -> Void
    /// The words so far, for the message box to show faintly.
    let hear: (String) -> Void
    @Environment(BrowserWindowState.self) private var windowState: BrowserWindowState?

    var body: some View {
        let heard = AlborRamble.shared.heard(in: .ask, window: windowState?.window, panel: panel)
        let shows = AlborRamble.shared.showsVoice(in: .ask, window: windowState?.window, panel: panel)
        Color.clear
            .overlay(alignment: .top) { if shows { AlborVoiceRow().transition(.opacity) } }
            .animation(NookDesign.Motion.quick, value: shows)
            .onChange(of: shows, initial: true) { resize(CGSize(width: 0, height: shows ? AlborVoiceRow.height : 0)) }
            .onChange(of: heard, initial: true) { hear(heard) }
    }
}

/// One moment of the strip.
struct VoiceStrip: View {
    let bars: [AlborRambleStrip.Bar]
    let color: Color
    var maxHeight: CGFloat = 30
    @Environment(\.self) private var environment

    // Google's proportions: the tallest bar about three times its width, the gap a quarter of it. Beside the mic there is
    // little length, so no bar is thicker than 7 there.
    private static func barWidth(_ maxHeight: CGFloat) -> CGFloat { maxHeight >= 30 ? 7 : maxHeight * 0.3 }
    private static func pitch(_ maxHeight: CGFloat) -> CGFloat { barWidth(maxHeight) * 1.25 }
    /// As many places as fit in a width.
    static func count(_ maxHeight: CGFloat, in width: CGFloat = 80) -> Int {
        max(4, Int(((width + pitch(maxHeight) - barWidth(maxHeight)) / pitch(maxHeight)).rounded()))
    }

    var body: some View {
        let full = Self.barWidth(maxHeight), pitch = Self.pitch(maxHeight), rim = lighter
        Canvas { canvas, size in
            var cores: [(path: Path, strength: Double)] = []
            func capsule(_ rect: CGRect) -> Path { Path(roundedRect: rect, cornerRadius: min(rect.width, rect.height) / 2, style: .circular) }
            for bar in bars {
                let middle = CGPoint(x: size.width - full / 2 - (bar.place - 0.5) * pitch, y: size.height / 2)
                var width = full * 0.42, height = full * 0.42
                if bar.lit {
                    let rest = full * (0.5 + 0.17 * bar.grown)
                    width = full * (0.5 + 0.5 * bar.grown)
                    height = rest + (maxHeight - rest) * bar.height
                }
                let shape = CGRect(x: middle.x - width / 2, y: middle.y - height / 2, width: width, height: height)
                canvas.opacity = bar.strength * (bar.lit ? 1 : 0.28)
                canvas.fill(capsule(shape), with: .color(color))
                // The louder, the more its light rim shows around the deep core.
                guard bar.lit, bar.height > 0.02 else { continue }
                let glow = bar.strength * min(1, bar.height * 2.5)
                canvas.opacity = glow
                canvas.fill(capsule(shape), with: .color(rim))
                cores.append((capsule(shape.insetBy(dx: width * 0.2, dy: width * 0.24)), glow))
            }
            // Every core in one softened layer: one blur a frame however long the strip is.
            canvas.opacity = 1
            canvas.drawLayer { layer in
                layer.addFilter(.blur(radius: full * 0.13))
                for core in cores {
                    layer.opacity = core.strength
                    layer.fill(core.path, with: .color(color))
                }
            }
        }
        .frame(height: maxHeight)
    }

    /// The space's color with some white in it.
    private var lighter: Color {
        let c = color.resolve(in: environment), white: Float = 0.45
        return Color(Color.Resolved(red: c.red + (1 - c.red) * white, green: c.green + (1 - c.green) * white, blue: c.blue + (1 - c.blue) * white, opacity: c.opacity))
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
                guard ramble.phase == .idle, let field = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
                pending?.cancel()
                pending = Task { @MainActor in
                    // A beat, so a stray touch of the key does nothing.
                    try? await Task.sleep(for: .milliseconds(220))
                    guard !Task.isCancelled else { return }
                    startedByKey = true
                    ramble.start(surface: field.window == nil ? ramble.surface ?? .search : ramble.surface(at: field), insert: { _ in })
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
