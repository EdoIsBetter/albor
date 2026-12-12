// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+AlborStorageAccess+macOS.swift
//  Albor
//
//  Albor (owner, 12 Dec 2026): a site shown inside another (Google's Drive picker inside Toddle,
//  say) asks through document.requestStorageAccess() to use its own sign-in there. WebKit hands
//  that question to the browser through these private hooks; with no answer it refuses, and
//  Google's picker shows only its logo and "Learn more". Albor asks once, as Safari does, and
//  remembers the answer for that pair of sites.
//

#if os(macOS)
import AppKit
import WebKit

enum AlborStorageAccess {
    private static func key(_ requesting: String, _ current: String) -> String {
        "albor.storageAccess.\(requesting.lowercased())|\(current.lowercased())"
    }

    static func remembered(_ requesting: String, under current: String) -> Bool? {
        UserDefaults.standard.object(forKey: key(requesting, current)) as? Bool
    }

    static func remember(_ allowed: Bool, _ requesting: String, under current: String) {
        UserDefaults.standard.set(allowed, forKey: key(requesting, current))
    }
}

extension PageSession {
    @objc(_webView:requestStorageAccessPanelForDomain:underCurrentDomain:completionHandler:)
    func webView(_ webView: WKWebView, requestStorageAccessPanelForDomain requesting: String,
                 underCurrentDomain current: String, completionHandler: @escaping (Bool) -> Void) {
        askStorageAccess(webView, requesting: requesting, current: current, completion: completionHandler)
    }

    @objc(_webView:requestStorageAccessPanelForDomain:underCurrentDomain:forQuirkDomains:completionHandler:)
    func webView(_ webView: WKWebView, requestStorageAccessPanelForDomain requesting: String,
                 underCurrentDomain current: String, forQuirkDomains quirkDomains: NSDictionary,
                 completionHandler: @escaping (Bool) -> Void) {
        askStorageAccess(webView, requesting: requesting, current: current, completion: completionHandler)
    }

    private func askStorageAccess(_ webView: WKWebView, requesting: String, current: String,
                                  completion: @escaping (Bool) -> Void) {
        if let answer = AlborStorageAccess.remembered(requesting, under: current) {
            completion(answer)
            return
        }
        let alert = NSAlert()
        alert.messageText = "Let “\(requesting)” use your sign-in on “\(current)”?"
        alert.informativeText = "This lets \(requesting) see that you’re signed in while you use \(current), for example to pick a file from your account. Albor remembers your choice."
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Don’t Allow")
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            let allowed = response == .alertFirstButtonReturn
            AlborStorageAccess.remember(allowed, requesting, under: current)
            completion(allowed)
        }
        if let window = webView.window {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }
}
#endif
