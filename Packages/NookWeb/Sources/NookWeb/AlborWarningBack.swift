// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWarningBack.swift
//  NookWeb
//
//  WebKit's own warning over a page ("This Connection Is Not Secure", shown for any HTTPS site that
//  fails, or a fraud warning) holds the load open with its own Go Back. Back in Albor's toolbar does
//  the same there (owner, 2026-12-18): it presses that button, so WebKit takes its own way back.
//

#if os(macOS)
import AppKit
import WebKit

extension PageSession {
    /// The warning WebKit shows over `view`, if any. WebKit SPI (`_safeBrowsingWarning`), checked first.
    static func warningView(in view: WKWebView?) -> NSView? {
        let getter = NSSelectorFromString("_safeBrowsingWarning")
        guard let view, view.responds(to: getter) else { return nil }
        return view.perform(getter)?.takeUnretainedValue() as? NSView
    }

    /// Presses the warning's Go Back, so WebKit leaves it its own way. False when there is no warning.
    @discardableResult
    func pressWarningBack(in view: WKWebView?) -> Bool {
        guard let warning = Self.warningView(in: view ?? primaryWebView) else { return false }
        func find(_ v: NSView) -> NSButton? {
            if let button = v as? NSButton, button.title == "Go Back" || button.title == Self.warningGoBackTitle { return button }
            for sub in v.subviews { if let found = find(sub) { return found } }
            return nil
        }
        guard let button = find(warning) else { return false }
        leftWarning = true
        button.performClick(nil)
        refreshWarningState()
        return true
    }

    /// WebKit's own button title, localized with the system.
    private static let warningGoBackTitle = Bundle(for: WKWebView.self)
        .localizedString(forKey: "Go Back", value: "Go Back", table: "Localizable")

    /// Notes whether a warning shows, now and again shortly (WebKit adds it after the load fails).
    func refreshWarningState() {
        let check = { [weak self] in
            guard let self else { return }
            let shows = Self.warningView(in: self.primaryWebView) != nil
            if shows != self.isShowingWarning { self.isShowingWarning = shows }
        }
        check()
        for delay in [0.3, 1.0, 2.5, 5, 10] { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: check) }
    }
}
#endif
