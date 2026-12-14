// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageFullScreen.swift
//  Albor
//
//  A page's own full screen (YouTube's player, with YouTube's controls) inside Albor's window
//  (owner, 12 Dec 2026). The page script (NookWeb/AlborFullScreen.swift) answers the Fullscreen
//  API and stretches the element over the page; here the window hides everything but the page
//  (`AlborWindowUI.pageFullScreen`) and goes full screen. The web view never moves: the 5 Dec
//  version lifted it into a cover view, and the page lost its mouse moves (no hover controls).
//

import AppKit
import WebKit
import NookWeb
import NookUI
import SwiftUI

@MainActor
enum AlborPageFullScreen {
    /// Windows this put into macOS full screen, so leaving puts them back.
    private static var tookFullScreen = Set<ObjectIdentifier>()
    private static weak var registry: WindowRegistry?
    private static var started = false

    static func start(registry: WindowRegistry) {
        self.registry = registry
        guard !started else { return }
        started = true
        AlborFullScreenBridge.shared.onRequest = { webView, entering in
            guard let state = state(for: webView.window) else { return }
            entering ? enter(state) : exit(state, tellPage: false)
        }
        // The notice waits for the window to land in full screen, so it shows at the screen's top.
        NotificationCenter.default.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow, let state = state(for: window),
                      AlborWindowUI.of(state.id).pageFullScreen else { return }
                showNotice(in: window)
            }
        }
        // Leaving macOS full screen (green button, ⌃⌘F) leaves the page's full screen too.
        NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow, let state = state(for: window) else { return }
                tookFullScreen.remove(ObjectIdentifier(window))
                if AlborWindowUI.of(state.id).pageFullScreen { exit(state, tellPage: true) }
            }
        }
    }

    /// New Tab / ⌘T: the page leaves full screen and the window comes back.
    static func leave(_ state: BrowserWindowState) {
        if AlborWindowUI.of(state.id).pageFullScreen { exit(state, tellPage: true) }
    }

    static func windowUI(for window: NSWindow?) -> AlborWindowUI? {
        state(for: window).map { AlborWindowUI.of($0.id) }
    }

    private static func state(for window: NSWindow?) -> BrowserWindowState? {
        guard let window else { return nil }
        return registry?.windows.values.first { $0.window === window }
    }

    private static func enter(_ state: BrowserWindowState) {
        AlborWindowUI.of(state.id).pageFullScreen = true
        guard let window = state.window else { return }
        // Already full screen: no move to wait for.
        if window.styleMask.contains(.fullScreen) { showNotice(in: window); return }
        tookFullScreen.insert(ObjectIdentifier(window))
        window.toggleFullScreen(nil)
    }

    private static func exit(_ state: BrowserWindowState, tellPage: Bool) {
        if tellPage { AlborFullScreenBridge.leaveAll() }
        AlborWindowUI.of(state.id).pageFullScreen = false
        state.window?.contentView?.superview?.subviews.filter { $0 is NoticeView }.forEach { $0.removeFromSuperview() }
        guard let window = state.window, tookFullScreen.remove(ObjectIdentifier(window)) != nil,
              window.styleMask.contains(.fullScreen) else { return }
        window.toggleFullScreen(nil)
    }

    // MARK: The exit notice

    /// Albor (owner, 13 Dec 2026): "Press Esc to exit full screen" for a moment, as Chrome and
    /// Safari show, so a page that hid all of Albor can't pass itself off as the browser or the
    /// system. The 5 Dec notice (FullScreenExitToast), on the window's top layer: top centre, 24
    /// from the top, 3 seconds. It never takes the mouse.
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
