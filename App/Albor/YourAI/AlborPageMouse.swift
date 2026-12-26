// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageMouse.swift
//  Albor
//
//  Real mouse events handed straight to the web view, so the page sees them as a hand's (event.isTrusted),
//  menus open and canvases react, and the person's pointer and keyboard are never touched. The way of
//  making them is Yab's WebKitPage.agentClick / agentHover / agentDrag (Apache-2.0). Added: WKWebView's
//  own handlers are called, past the app's (a press must not move the window or wake the tab's menus),
//  and a watch for the person using the page themselves.
//

import AppKit
import WebKit

@MainActor
enum AlborPageMouse {

    /// Whether real events can reach this page: it is showing in a window.
    static func reaches(_ webView: WKWebView) -> Bool {
        webView.window != nil && !webView.isHiddenOrHasHiddenAncestor && webView.bounds.width > 1 && webView.bounds.height > 1
    }

    static func scale(_ webView: WKWebView) -> CGFloat { webView.pageZoom * webView.magnification }

    static func insets(_ webView: WKWebView) -> NSEdgeInsets {
        if #available(macOS 26, *) { return webView.obscuredContentInsets }
        return NSEdgeInsets()
    }

    /// A point of the page's viewport (CSS pixels) in the web view's points.
    static func inView(_ point: CGPoint, _ webView: WKWebView) -> CGPoint {
        let zoom = scale(webView), inset = insets(webView)
        let y = point.y * zoom + inset.top
        return CGPoint(x: point.x * zoom + inset.left, y: webView.isFlipped ? y : webView.bounds.height - y)
    }

    private static func event(_ type: NSEvent.EventType, _ point: CGPoint, _ webView: WKWebView, clicks: Int) -> NSEvent? {
        guard let window = webView.window else { return nil }
        return NSEvent.mouseEvent(
            with: type, location: webView.convert(inView(point, webView), to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseDown || type == .leftMouseDragged ? 1 : 0)
    }

    /// WKWebView's own handler, not a subclass's: Albor's would activate the tab, close its cards or drag the window.
    private static func hand(_ name: String, _ event: NSEvent, to webView: WKWebView) {
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(WKWebView.self, selector) else { return }
        typealias Send = @convention(c) (AnyObject, Selector, NSEvent) -> Void
        unsafeBitCast(method_getImplementation(method), to: Send.self)(webView, selector, event)
    }

    /// The pointer brought to a point. WebKit ignores it when the window isn't in front: the caller checks.
    static func move(to point: CGPoint, in webView: WKWebView) {
        guard let moved = event(.mouseMoved, point, webView, clicks: 0) else { return }
        let simulate = NSSelectorFromString("_simulateMouseMove:")
        if webView.responds(to: simulate) { webView.perform(simulate, with: moved) } else { webView.mouseMoved(with: moved) }
    }

    static func down(_ point: CGPoint, in webView: WKWebView, count: Int = 1) {
        if let e = event(.leftMouseDown, point, webView, clicks: count) { hand("mouseDown:", e, to: webView) }
    }

    static func up(_ point: CGPoint, in webView: WKWebView, count: Int = 1) {
        if let e = event(.leftMouseUp, point, webView, clicks: count) { hand("mouseUp:", e, to: webView) }
    }

    static func dragged(_ point: CGPoint, in webView: WKWebView) {
        if let e = event(.leftMouseDragged, point, webView, clicks: 1) { hand("mouseDragged:", e, to: webView) }
    }

    /// A press and release, or two for a double click. The keyboard stays with whatever had it.
    static func click(_ point: CGPoint, in webView: WKWebView, double: Bool) async {
        await keepingKeyboard(webView) {
            move(to: point, in: webView)
            for count in double ? [1, 2] : [1] {
                down(point, in: webView, count: count)
                up(point, in: webView, count: count)
            }
            await landed(webView)
        }
    }

    /// Down at one point, carried to the other in steps and let go, over a quarter of a second so a page that
    /// waits for movement sees some.
    static func drag(from: CGPoint, to: CGPoint, in webView: WKWebView, stop: @MainActor () -> String?) async -> String? {
        await keepingKeyboard(webView) {
            move(to: from, in: webView)
            down(from, in: webView)
            try? await Task.sleep(for: .milliseconds(50))
            let steps = 12
            for step in 1...steps {
                if let why = stop() { up(from, in: webView); await landed(webView); return why }
                let t = Double(step) / Double(steps)
                dragged(CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t), in: webView)
                try? await Task.sleep(for: .milliseconds(20))
            }
            up(to, in: webView)
            await landed(webView)
            return nil
        }
    }

    private static func keepingKeyboard<T>(_ webView: WKWebView, _ work: () async -> T) async -> T {
        let had = webView.window?.firstResponder
        let back: NSResponder? = (had as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : nil } ?? had
        let result = await work()
        if let window = webView.window, back !== webView, window.firstResponder === webView, back != nil {
            window.makeFirstResponder(back)
        }
        return result
    }

    /// Returns once the page has had every mouse event sent so far, or after a few seconds (a page showing a
    /// dialog answers nothing).
    static func landed(_ webView: WKWebView) async {
        let selector = NSSelectorFromString("_doAfterProcessingAllPendingMouseEvents:")
        guard webView.responds(to: selector) else { try? await Task.sleep(for: .milliseconds(200)); return }
        let once = Once()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let block: @convention(block) () -> Void = { MainActor.assumeIsolated { once.resume(done) } }
            webView.perform(selector, with: block)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                once.resume(done)
            }
        }
    }

    @MainActor private final class Once {
        private var done = false
        func resume(_ continuation: CheckedContinuation<Void, Never>) {
            guard !done else { return }
            done = true
            continuation.resume()
        }
    }
}

/// The person's own use of the page wins. Our events go straight to the web view and never pass here, so
/// whatever this sees in the page is theirs.
@MainActor
final class AlborPersonWatch {
    private(set) var acted = false
    private var monitor: Any?

    init(_ webView: WKWebView) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]) { [weak self, weak webView] event in
            if let webView, let window = webView.window, event.window === window {
                let inPage: Bool
                if event.type == .keyDown {
                    inPage = (window.firstResponder as? NSView)?.isDescendant(of: webView) == true
                } else if let content = window.contentView, let above = content.superview {
                    inPage = content.hitTest(above.convert(event.locationInWindow, from: nil))?.isDescendant(of: webView) == true
                } else {
                    inPage = false
                }
                if inPage { MainActor.assumeIsolated { self?.acted = true } }
            }
            return event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
