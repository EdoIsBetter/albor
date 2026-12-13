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

@MainActor
public enum AlborStorageAccess {
    // v1 answers had no space identity. Never reuse them in a different context.
    private static let prefix = "albor.storageAccess.v2."
    private static let temporary = NSMapTable<WKWebsiteDataStore, NSMutableDictionary>.weakToStrongObjects()
    fileprivate static var revision: UInt = 0

    private static func key(_ store: WKWebsiteDataStore) -> String {
        prefix + (store.identifier?.uuidString ?? "default")
    }

    private static func answers(in store: WKWebsiteDataStore) -> [String: Bool] {
        if store.isPersistent { return UserDefaults.standard.dictionary(forKey: key(store)) as? [String: Bool] ?? [:] }
        return temporary.object(forKey: store) as? [String: Bool] ?? [:]
    }

    private static func save(_ answers: [String: Bool], in store: WKWebsiteDataStore) {
        if store.isPersistent {
            if answers.isEmpty { UserDefaults.standard.removeObject(forKey: key(store)) }
            else { UserDefaults.standard.set(answers, forKey: key(store)) }
        } else if answers.isEmpty {
            temporary.removeObject(forKey: store)
        } else {
            temporary.setObject(NSMutableDictionary(dictionary: answers), forKey: store)
        }
    }

    static func remembered(_ requesting: String, under current: String, in store: WKWebsiteDataStore) -> Bool? {
        answers(in: store)["\(requesting.lowercased())|\(current.lowercased())"]
    }

    static func remember(_ allowed: Bool, _ requesting: String, under current: String, in store: WKWebsiteDataStore) {
        var values = answers(in: store)
        values["\(requesting.lowercased())|\(current.lowercased())"] = allowed
        save(values, in: store)
    }

    /// Clearing either side of the site pair revokes the decision, including a remembered denial.
    public static func clear(in store: WKWebsiteDataStore, domain: String? = nil) {
        revision &+= 1
        guard let domain else { save([:], in: store); return }
        let host = domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let kept = answers(in: store).filter { pair, _ in
            !pair.components(separatedBy: "|").contains { site in
                site == host || host.hasSuffix("." + site) || site.hasSuffix("." + host)
            }
        }
        save(kept, in: store)
    }

    public static func clearAll() {
        revision &+= 1
        temporary.removeAllObjects()
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("albor.storageAccess.") {
            defaults.removeObject(forKey: key)
        }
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
        let store = webView.configuration.websiteDataStore
        guard !requesting.isEmpty, !current.isEmpty, !requesting.contains("|"), !current.contains("|"),
              !isPrivate || !store.isPersistent else { completion(false); return }
        if let answer = AlborStorageAccess.remembered(requesting, under: current, in: store) {
            completion(answer)
            return
        }
        let revision = AlborStorageAccess.revision
        let page = webView.url
        let alert = NSAlert()
        alert.messageText = "Let “\(requesting)” use your sign-in on “\(current)”?"
        alert.informativeText = "This lets \(requesting) see that you’re signed in while you use \(current), for example to pick a file from your account."
        alert.informativeText += store.isPersistent
            ? " Albor remembers your choice in this space."
            : " This choice lasts only for this private session."
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Don’t Allow")
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard revision == AlborStorageAccess.revision, page == webView.url,
                  response == .alertFirstButtonReturn || response == .alertSecondButtonReturn
            else { completion(false); return }
            let allowed = response == .alertFirstButtonReturn
            AlborStorageAccess.remember(allowed, requesting, under: current, in: store)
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
