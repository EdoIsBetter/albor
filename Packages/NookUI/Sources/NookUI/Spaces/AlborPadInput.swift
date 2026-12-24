// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPadInput.swift
//  NookUI
//
//  The mouse, taken natively, for the space picker's field and sliders. A SwiftUI drag inside a window that moves by
//  its background can move the window instead, and a hand cursor pushed from SwiftUI can be left behind; here the
//  view keeps the press, sets its own cursor and takes sideways scrolls.
//

#if os(macOS)
import AppKit
import SwiftUI

/// Laid over what it moves. Points are the view's own, from its top left.
struct AlborPadInput: NSViewRepresentable {
    /// The press, and how many clicks it makes.
    var began: (CGPoint, Int) -> Void
    /// The pointer moved with the button down, at least 2 points from the press.
    var moved: (CGPoint) -> Void
    var ended: () -> Void
    /// Where the pointer is, nil once it leaves.
    var hovered: (CGPoint?) -> Void = { _ in }
    /// Whether what's at this point can be taken, for the open hand.
    var grabs: (CGPoint) -> Bool = { _ in false }
    /// A mostly sideways scroll; true when it was used.
    var scrolled: ((NSEvent) -> Bool)?

    func makeNSView(context: Context) -> PadView { PadView(self) }
    func updateNSView(_ view: PadView, context: Context) { view.input = self }

    final class PadView: NSView {
        var input: AlborPadInput
        private var press: CGPoint?
        private var dragging = false

        init(_ input: AlborPadInput) {
            self.input = input
            super.init(frame: .zero)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        private func place(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

        override func mouseDown(with event: NSEvent) {
            let at = place(event)
            press = at
            dragging = false
            input.began(at, event.clickCount)
            point(at)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let press else { return }
            let at = place(event)
            if !dragging {
                guard hypot(at.x - press.x, at.y - press.y) >= 2 else { return }
                dragging = true
            }
            input.moved(at)
        }

        override func mouseUp(with event: NSEvent) {
            guard press != nil else { return }
            press = nil
            dragging = false
            input.ended()
            let at = place(event)
            if bounds.contains(at) { point(at) } else { leave() }
        }

        override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

        override func mouseMoved(with event: NSEvent) {
            guard press == nil else { return }
            let at = place(event)
            input.hovered(at)
            point(at)
        }

        override func mouseExited(with event: NSEvent) { if press == nil { leave() } }

        override func scrollWheel(with event: NSEvent) {
            if input.scrolled?(event) != true { super.scrollWheel(with: event) }
        }

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            guard window == nil, press != nil else { return }
            press = nil
            NSCursor.arrow.set()
        }

        private func leave() {
            input.hovered(nil)
            NSCursor.arrow.set()
        }

        private func point(_ at: CGPoint) {
            let hand = input.grabs(at)
            (press != nil && hand ? NSCursor.closedHand : hand ? .openHand : .arrow).set()
        }
    }
}
#endif
