// Licensed under GPL-3.0. See LICENSE.
import AppKit
import SwiftUI

/// An event surface placed only over decorative window chrome, behind the browser's controls.
/// It owns no event monitor, so page and control events never travel through this handler.
@MainActor
final class WindowFrameInteractionView: NSView {
    var beginDrag: (() -> String?)?
    var endDrag: ((String) -> Void)?
    var clickAction: (() -> Void)?
    private var press: NSEvent?
    private var didDrag = false
    var doubleClickActionProvider: () -> String = { WindowFrameInteractionView.doubleClickAction() }
    private static let framesBeforeFill = NSMapTable<NSWindow, NSValue>.weakToStrongObjects()

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        press = event
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press, let window, event.window === window, !didDrag,
              hypot(event.locationInWindow.x - press.locationInWindow.x,
                    event.locationInWindow.y - press.locationInWindow.y) >= 3 else { return }
        // Once movement exceeds the threshold this press is no longer a click, even if
        // another drag owns the lock and prevents us from moving the window.
        didDrag = true
        let owner: String?
        if let beginDrag {
            guard let acquired = beginDrag() else { return }
            owner = acquired
        } else { owner = nil }
        defer { if let owner { endDrag?(owner) } }
        // A drag of a full-screen window moves it off its space and blanks the display it left.
        guard !window.styleMask.contains(.fullScreen) else { return }
        window.performDrag(with: press)
    }

    override func mouseUp(with event: NSEvent) {
        defer { press = nil; didDrag = false }
        guard press != nil, !didDrag,
              let window, event.window === window else { return }
        if event.clickCount == 2 {
            performDoubleClick(in: window, action: doubleClickActionProvider())
        } else {
            clickAction?()
        }
    }

    static func doubleClickAction(defaults: UserDefaults = .standard) -> String {
        if let action = defaults.string(forKey: "AppleActionOnDoubleClick") { return action }
        return defaults.bool(forKey: "AppleMiniaturizeOnDoubleClick") ? "Minimize" : "Zoom"
    }

    func performDoubleClick(in window: NSWindow, action: String) {
        guard !window.styleMask.contains(.fullScreen) else { return }
        switch action.lowercased() {
        case "minimize", "miniaturize": window.performMiniaturize(nil)
        case "none": break
        case "fill":
            guard window.styleMask.contains(.resizable), let screen = window.screen else { return }
            if let previous = Self.framesBeforeFill.object(forKey: window), window.frame == screen.visibleFrame {
                window.setFrame(previous.rectValue, display: true, animate: true)
                Self.framesBeforeFill.removeObject(forKey: window)
            } else {
                Self.framesBeforeFill.setObject(NSValue(rect: window.frame), forKey: window)
                window.setFrame(screen.visibleFrame, display: true, animate: true)
            }
        case "zoom", "maximize": window.performZoom(nil)
        default: break
        }
    }
}

/// An AppKit corner target above the page so WebKit cannot take over the resize cursor.
struct WindowResizeGrip: NSViewRepresentable {
    static let size: CGFloat = 18

    func makeNSView(context: Context) -> NSView { GripView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class GripView: NSView {
        private var tracking: NSTrackingArea?
        private var dragStart: (pointer: NSPoint, frame: NSRect)?
        private var resizeCursor: NSCursor { .frameResize(position: .bottomRight, directions: .all) }

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited, .mouseMoved, .cursorUpdate], owner: self)
            tracking = area
            addTrackingArea(area)
        }

        override func resetCursorRects() { addCursorRect(bounds, cursor: resizeCursor) }
        override func cursorUpdate(with event: NSEvent) { resizeCursor.set() }
        override func mouseEntered(with event: NSEvent) { resizeCursor.set() }
        override func mouseMoved(with event: NSEvent) { resizeCursor.set() }

        override func mouseDown(with event: NSEvent) {
            guard let window, window.styleMask.contains(.resizable), !window.styleMask.contains(.fullScreen) else { return }
            dragStart = (window.convertPoint(toScreen: event.locationInWindow), window.frame)
            resizeCursor.set()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let window, let dragStart else { return }
            let pointer = window.convertPoint(toScreen: event.locationInWindow)
            let width = max(window.minSize.width, dragStart.frame.width + pointer.x - dragStart.pointer.x)
            let height = max(window.minSize.height, dragStart.frame.height + dragStart.pointer.y - pointer.y)
            window.setBrowserFrame(NSRect(x: dragStart.frame.minX, y: dragStart.frame.maxY - height,
                                          width: width, height: height), display: true)
            resizeCursor.set()
        }

        override func mouseUp(with event: NSEvent) {
            dragStart = nil
            if bounds.contains(convert(event.locationInWindow, from: nil)) { resizeCursor.set() }
        }
    }
}
