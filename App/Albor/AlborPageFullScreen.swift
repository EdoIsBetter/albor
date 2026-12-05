// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageFullScreen.swift
//  Albor
//
//  A page's full screen inside Albor's window, as in Chrome and Dia (owner, 5 Dec 2026). When a
//  page asks (AlborFullScreenBridge), its live web view moves into a black cover over the whole
//  window, the window goes full screen if it wasn't, and "Press Esc" shows for a moment. Leaving
//  hands the view back to the compositor and returns the window to how it was.
//  The compositor leaves a held view alone (WebsiteView.updateCompositor).
//

import AppKit
import SwiftUI
import WebKit
import NookUI
import NookWeb

@MainActor
enum AlborPageFullScreen {
    private final class Entry {
        weak var webView: WKWebView?
        let cover: NSView
        /// The window went full screen for the page, so it leaves full screen with it.
        let tookWindowFullScreen: Bool
        init(webView: WKWebView, cover: NSView, tookWindowFullScreen: Bool) {
            self.webView = webView
            self.cover = cover
            self.tookWindowFullScreen = tookWindowFullScreen
        }
    }

    /// One per window, keyed by the window.
    private static var entries: [ObjectIdentifier: Entry] = [:]
    private static var observers: [NSObjectProtocol] = []
    private static let toastSeconds: TimeInterval = 3

    /// Called once at launch.
    static func install() {
        guard observers.isEmpty else { return }
        AlborFullScreenBridge.shared.onRequest = { webView, entering in
            if entering { enter(webView) } else { exit(webView, tellPage: false) }
        }
        let center = NotificationCenter.default
        // The person left the window's full screen (green button, ⌃⌘F): the page leaves too.
        observers.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow else { return }
                exit(window: window, tellPage: true, restoreWindow: false)
            }
        })
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow else { return }
                entries.removeValue(forKey: ObjectIdentifier(window))?.cover.removeFromSuperview()
            }
        })
    }

    /// The web view a window shows full screen, if any.
    static func webView(in window: NSWindow?) -> WKWebView? {
        window.flatMap { entries[ObjectIdentifier($0)]?.webView }
    }

    static func enter(_ webView: WKWebView) {
        guard let window = webView.window, let content = window.contentView,
              (webView as? FocusableWKWebView)?.owningSession?.isAgentPage != true else { return }
        let key = ObjectIdentifier(window)
        if let entry = entries[key] {
            if entry.webView === webView { return }
            exit(window: window, tellPage: true, restoreWindow: false)
        }
        // In the window's frame view, above the SwiftUI content view: a view added inside the
        // hosting view sits under SwiftUI's own drawing, so the chrome showed over the page.
        let host = content.superview ?? content
        let cover = NSView(frame: host === content ? content.bounds : content.frame)
        cover.wantsLayer = true
        cover.layer?.backgroundColor = NSColor.black.cgColor
        cover.autoresizingMask = [.width, .height]
        host.addSubview(cover, positioned: .above, relativeTo: host === content ? nil : content)
        webView.removeFromSuperview()
        webView.frame = cover.bounds
        webView.autoresizingMask = [.width, .height]
        cover.addSubview(webView)
        window.makeFirstResponder(webView)

        let take = !window.styleMask.contains(.fullScreen)
        entries[key] = Entry(webView: webView, cover: cover, tookWindowFullScreen: take)
        if take { window.toggleFullScreen(nil) }
        // After the window's own animation, so the notice lands on the full-screen page.
        DispatchQueue.main.asyncAfter(deadline: .now() + (take ? 0.8 : 0.1)) { showToast(on: cover) }
    }

    /// The page left full screen (exitFullscreen, Esc in the page) or the app is ending it.
    static func exit(_ webView: WKWebView, tellPage: Bool) {
        guard let window = entries.first(where: { $0.value.webView === webView }).map({ $0.value.cover.window }) ?? webView.window
        else { return }
        exit(window: window, tellPage: tellPage, restoreWindow: true)
    }

    static func exit(window: NSWindow, tellPage: Bool, restoreWindow: Bool) {
        guard let entry = entries.removeValue(forKey: ObjectIdentifier(window)) else { return }
        let webView = entry.webView
        webView?.removeFromSuperview()
        entry.cover.removeFromSuperview()
        if tellPage { webView?.evaluateJavaScript(AlborFullScreenBridge.exitScript, in: nil, in: .page) { _ in } }
        // The compositor puts the view back where the tab shows.
        if let session = (webView as? FocusableWKWebView)?.owningSession {
            session.controller?.refreshWindows(showing: session.itemID)
        }
        if restoreWindow, entry.tookWindowFullScreen, window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
        if let webView { window.makeFirstResponder(webView) }
    }

    /// "Press Esc to exit full screen" at the top centre, fading after a few seconds.
    private static func showToast(on cover: NSView) {
        guard cover.superview != nil else { return }
        let toast = NSHostingView(rootView: FullScreenExitToast())
        toast.frame.size = toast.fittingSize
        let inset: CGFloat = 24
        toast.frame.origin = NSPoint(x: (cover.bounds.width - toast.frame.width) / 2,
                                     y: cover.bounds.height - toast.frame.height - inset)
        toast.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        toast.alphaValue = 0
        cover.addSubview(toast)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; toast.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + toastSeconds) {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; toast.animator().alphaValue = 0 },
                                                 completionHandler: { toast.removeFromSuperview() })
        }
    }
}
