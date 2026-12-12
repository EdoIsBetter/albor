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

    private static func state(for window: NSWindow?) -> BrowserWindowState? {
        guard let window else { return nil }
        return registry?.windows.values.first { $0.window === window }
    }

    private static func enter(_ state: BrowserWindowState) {
        AlborWindowUI.of(state.id).pageFullScreen = true
        guard let window = state.window, !window.styleMask.contains(.fullScreen) else { return }
        tookFullScreen.insert(ObjectIdentifier(window))
        window.toggleFullScreen(nil)
    }

    private static func exit(_ state: BrowserWindowState, tellPage: Bool) {
        if tellPage { AlborFullScreenBridge.leaveAll() }
        AlborWindowUI.of(state.id).pageFullScreen = false
        guard let window = state.window, tookFullScreen.remove(ObjectIdentifier(window)) != nil,
              window.styleMask.contains(.fullScreen) else { return }
        window.toggleFullScreen(nil)
    }
}
