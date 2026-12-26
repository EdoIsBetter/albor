// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+SwitcherSnapshot.swift
//  NookWeb
//
//  The picture the Control-Tab switcher shows for a tab: taken as the window moves off it, while
//  the page is still on screen and drawn, at thumbnail size so it costs little to keep.
//

import WebKit

/// Set by the system's memory-pressure events; capture pauses for a minute after one.
@MainActor private enum SwitcherPressure {
    static var last: Date?
    static let source: DispatchSourceMemoryPressure = {
        let s = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        s.setEventHandler { MainActor.assumeIsolated { last = Date() } }
        s.resume()
        return s
    }()
    static var isUnderPressure: Bool {
        _ = source
        return last.map { Date().timeIntervalSince($0) < 60 } ?? false
    }
}

extension PageSession {
    private static let switcherSnapshotWidth: CGFloat = 400

    /// `then` runs once the picture is taken, or at once when there is none to take: a view that has
    /// left the window by then gives a blank one.
    public func captureSwitcherSnapshot(then: (@MainActor () -> Void)? = nil) {
        captureSwitcherSnapshot(while: { true }, then: then)
    }

    /// The window can leave the tab's space or evict its thumbnail while WebKit is drawing it.
    func captureSwitcherSnapshot(while wanted: @escaping @MainActor () -> Bool, then: (@MainActor () -> Void)? = nil) {
        guard wanted(), !SwitcherPressure.isUnderPressure, let webView, webView.window != nil, webView.bounds.width > 0 else { then?(); return }
        // Albor: the new tab page is drawn over an empty web view, whose picture would be a white sheet.
        guard url.scheme != "about" else {
            switcherSnapshot = nil
            then?()
            return
        }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = NSNumber(value: Double(Self.switcherSnapshotWidth))
        configuration.afterScreenUpdates = false
        webView.takeSnapshot(with: configuration) { [weak self, weak webView] image, _ in
            if let self, let webView, self.primaryWebView === webView, let image,
               !SwitcherPressure.isUnderPressure, wanted() {
                self.switcherSnapshot = image
            }
            then?()
        }
    }
}
