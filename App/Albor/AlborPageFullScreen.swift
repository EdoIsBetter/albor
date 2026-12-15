// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageFullScreen.swift
//  Albor
//
//  A page's own full screen is WebKit's (owner, 14 Dec 2026): WebKit moves the page into a
//  full-screen window of its own, in a new Space, as Safari and other WebKit browsers do, and
//  handles Esc. Albor adds the "Press Esc" notice on that window and lets ⌘T leave it.
//  Albor's in-window versions came first: the 5 Dec one lifted the web view into a cover view and
//  the page lost its mouse moves; the 12 Dec one (a page script answering the Fullscreen API)
//  broke on players and games inside iframes (CrazyGames, a video in Google Slides).
//

import AppKit
import WebKit
import NookWeb
import NookUI
import SwiftUI

@MainActor
enum AlborPageFullScreen {
    private static var started = false

    static func start(registry: WindowRegistry) {
        guard !started else { return }
        started = true
        // The notice waits for WebKit's window to land in full screen, so it shows at the screen's top.
        NotificationCenter.default.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow, isPageFullScreen(window) else { return }
                showNotice(in: window)
            }
        }
    }

    /// New Tab / ⌘T: a page in full screen leaves it, so the new tab shows.
    static func leave(_ state: BrowserWindowState) {
        for window in NSApp.windows where isPageFullScreen(window) {
            webView(in: window.contentView)?.closeAllMediaPresentations {}
        }
    }

    /// Notices drawn on a page stay out of its full screen.
    static func hidesPageNotices(in window: NSWindow?) -> Bool {
        window.map { NSStringFromClass(type(of: $0)).contains("FullScreen") } ?? false
    }

    /// WebKit's full-screen window for a page: not a browser window, and holding a web view.
    private static func isPageFullScreen(_ window: NSWindow) -> Bool {
        NSStringFromClass(type(of: window)).contains("FullScreen") && webView(in: window.contentView) != nil
    }

    private static func webView(in view: NSView?) -> WKWebView? {
        guard let view else { return nil }
        if let web = view as? WKWebView { return web }
        for sub in view.subviews { if let web = webView(in: sub) { return web } }
        return nil
    }

    // MARK: The exit notice

    /// Albor (owner, 13 Dec 2026): "Press Esc to exit full screen" for a moment, as Chrome and
    /// Safari show, so a full-screen page can't pass itself off as the browser or the system. The
    /// 5 Dec notice (FullScreenExitToast), on the window's top layer: top centre, 24 from the top,
    /// 3 seconds. It never takes the mouse. Kept for WebKit's full screen (owner, 14 Dec 2026).
    private static let noticeSeconds: TimeInterval = 3

    private final class NoticeView: NSHostingView<FullScreenExitToast> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    private static func showNotice(in window: NSWindow) {
        guard let layer = window.contentView?.superview else { return }
        layer.subviews.filter { $0 is NoticeView }.forEach { $0.removeFromSuperview() }
        let notice = NoticeView(rootView: FullScreenExitToast())
        notice.frame.size = notice.fittingSize
        let inset: CGFloat = 24
        notice.frame.origin = NSPoint(x: (layer.bounds.width - notice.frame.width) / 2,
                                      y: layer.bounds.height - notice.frame.height - inset)
        notice.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        notice.alphaValue = 0
        layer.addSubview(notice, positioned: .above, relativeTo: nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; notice.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + noticeSeconds) {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; notice.animator().alphaValue = 0 },
                                                 completionHandler: { notice.removeFromSuperview() })
        }
    }
}
