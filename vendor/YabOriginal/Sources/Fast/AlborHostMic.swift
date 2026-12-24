// Licensed under the Apache License, Version 2.0 (the Yab notice in this package applies).
//
//  AlborHostMic.swift
//  Albor host bridge, the mic (21 Dec 2026): a slot in the composer's row just left of Send where Albor puts
//  its Ramble button. Yab cannot import Albor, so the slot asks for it ("AlborPanel.mic": the panel, an
//  `insert` closure that puts dictated words in this composer's draft, a `resize` closure the button reports
//  its size through, and a `reply` closure taking the NSView). The slot is as tall as Send (a small button, 24)
//  and as wide as the button says: nothing while Ramble is off.

import AppKit
import SwiftUI

struct AlborMicSlot: View {
    let browser: Browser
    @Binding var width: CGFloat
    @Environment(\.panelSizing) private var sizing // Albor host hook

    var body: some View {
        AlborSlot(browser: browser, message: "AlborPanel.mic") { width = $0.width }
            .frame(width: width, height: sizing?.height(.small) ?? ButtonSize.small.height)
            // The row's own gap, only while the button is there.
            .padding(.trailing, width > 0 ? 6 : 0)
    }
}

/// Under the words, as long as the field: Albor's voice strip while Ramble hears this panel ("AlborPanel.voice"), as under
/// its search field. No room at all otherwise.
struct AlborVoiceSlot: View {
    let browser: Browser
    /// The field's two shapes (ChatComposer.field), whose insets and gaps differ.
    let long: Bool
    /// The words as they are heard, for the field to show faintly.
    @Binding var heard: String
    @State private var height: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        AlborSlot(browser: browser, message: "AlborPanel.voice", hear: { heard = $0 }) { height = $0.height }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .padding(.top, height > 0 ? long ? 10 : 8 : 0)
            // 16 from the field's edges in both shapes, and 14 from its foot when nothing stands under it.
            .padding(.leading, long ? 0 : 8)
            .padding(.trailing, 8)
            .padding(.bottom, height > 0 && !long ? 6 : 0)
            .animation(still ? nil : Motion.chatQuick, value: height)
            .allowsHitTesting(false)
    }
}

extension View {
    /// The field's words and then, faintly, those Ramble is hearing, in the field's own place and type. The field stays
    /// under them with its cursor; the tidied words go into it at the end.
    func alborHeard(_ heard: String, after typed: String, font: Font) -> some View {
        ZStack(alignment: .topLeading) {
            opacity(heard.isEmpty ? 1 : 0.001)
            if !heard.isEmpty {
                (Text(typed.isEmpty || typed.last?.isWhitespace == true ? typed : typed + " ").foregroundStyle(Palette.ink)
                    + Text(heard).foregroundStyle(Palette.ink.opacity(0.5)))
                    .font(font)
                    .lineLimit(8)
                    .truncationMode(.head)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct AlborSlot: NSViewRepresentable {
    let browser: Browser
    let message: String
    var hear: (String) -> Void = { _ in }
    let resized: (CGSize) -> Void

    func makeNSView(context: Context) -> Slot {
        let slot = Slot()
        slot.browser = browser
        slot.message = message
        slot.hear = hear
        slot.resized = resized
        return slot
    }

    func updateNSView(_ slot: Slot, context: Context) {
        slot.resized = resized
    }

    /// The container Albor's view hangs in; it asks for it once it is in a window.
    final class Slot: NSView {
        weak var browser: Browser?
        var message = ""
        var hear: (String) -> Void = { _ in }
        var resized: (CGSize) -> Void = { _ in }
        private var hosted: NSView?
        private var ready: NSObjectProtocol?

        override var isFlipped: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let ready { NotificationCenter.default.removeObserver(ready) }
            ready = nil
            guard let window, hosted == nil else { return }
            ask()
            guard hosted == nil else { return }
            // Drawn before Albor listens (the panel was open as the window came up): Albor sends its models as
            // soon as it does, so ask again then. Without this the button never came.
            ready = NotificationCenter.default.addObserver(forName: Notification.Name("AlborPanel.models"), object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.ask() }
            }
        }

        private func ask() {
            guard window != nil, hosted == nil, let browser else { return }
            let isMic = message == "AlborPanel.mic"
            let insert: @MainActor (String) -> Void = { [weak browser] words in
                guard let browser else { return }
                AlborHost.insert(words, in: browser)
            }
            let resize: @MainActor (CGSize) -> Void = { [weak self, weak browser] size in
                guard let self, let browser else { return }
                if isMic { AlborHost.mount(of: browser)?.micWidth = size.width }
                // Not inside the pass that is placing this view.
                DispatchQueue.main.async { self.resized(size) }
            }
            let hear: @MainActor (String) -> Void = { [weak self] words in
                DispatchQueue.main.async { self?.hear(words) }
            }
            let reply: @MainActor (NSView?) -> Void = { [weak self, weak browser] view in
                guard let self, let browser, let view else { return }
                self.hosted?.removeFromSuperview()
                view.frame = self.bounds
                view.autoresizingMask = [.width, .height]
                self.addSubview(view)
                self.hosted = view
                if let ready = self.ready { NotificationCenter.default.removeObserver(ready) }
                self.ready = nil
                if isMic { AlborHost.mount(of: browser)?.mic = self }
            }
            AlborHost.tell(browser, message, ["insert": insert, "resize": resize, "hear": hear, "reply": reply])
        }
    }
}
