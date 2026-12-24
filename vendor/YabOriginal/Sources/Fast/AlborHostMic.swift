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
        MicHost(browser: browser, width: $width)
            .frame(width: width, height: sizing?.height(.small) ?? ButtonSize.small.height)
            // The row's own gap, only while the button is there.
            .padding(.trailing, width > 0 ? 6 : 0)
    }
}

private struct MicHost: NSViewRepresentable {
    let browser: Browser
    @Binding var width: CGFloat

    func makeNSView(context: Context) -> Slot {
        let slot = Slot()
        slot.browser = browser
        slot.resized = { size in width = size.width }
        return slot
    }

    func updateNSView(_ slot: Slot, context: Context) {
        slot.resized = { size in width = size.width }
    }

    /// The container Albor's button hangs in; it asks for the button once it is in a window.
    final class Slot: NSView {
        weak var browser: Browser?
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
            let insert: @MainActor (String) -> Void = { [weak browser] words in
                guard let browser else { return }
                AlborHost.insert(words, in: browser)
            }
            let resize: @MainActor (CGSize) -> Void = { [weak self, weak browser] size in
                guard let self, let browser else { return }
                AlborHost.mount(of: browser)?.micWidth = size.width
                // Not inside the pass that is placing this view.
                DispatchQueue.main.async { self.resized(size) }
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
                AlborHost.mount(of: browser)?.mic = self
            }
            AlborHost.tell(browser, "AlborPanel.mic", ["insert": insert, "resize": resize, "reply": reply])
        }
    }
}
