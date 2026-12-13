// Licensed under GPL-3.0. See LICENSE.
//
//  AuthenticationManager.swift
//  Nook
//
//  Created by Jonathan Caudill on 01/09/2025.
//

import AppKit
import CryptoKit
import Foundation
import WebKit
import NookBlocker
import NookWeb

@MainActor
final class AuthenticationManager: NSObject {
    private weak var browserManager: BrowserManager?
    private let credentialStore = BasicAuthCredentialStore()

    // A local device exception belongs to the requesting view only. Ignore legacy
    // global exceptions, including when a private window opens the same device.
    private final class DeviceTrust {
        var endpoint: String?
        var fingerprint: String?
        var expires = ContinuousClock.now
        var waiting: [String: [(Bool) -> Void]] = [:]
    }
    private let deviceTrust = NSMapTable<WKWebView, DeviceTrust>.weakToStrongObjects()

    func attach(browserManager: BrowserManager) {
        self.browserManager = browserManager
    }

    func handleAuthenticationChallenge(
        _ challenge: URLAuthenticationChallenge,
        for tab: PageSession,
        in webView: WKWebView,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) -> Bool {
        switch challenge.protectionSpace.authenticationMethod {
        case NSURLAuthenticationMethodDefault, NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest:
            let space = challenge.protectionSpace

            // Without a host the prompt could only show text the server chose.
            guard !space.host.isEmpty else {
                completionHandler(.cancelAuthenticationChallenge, nil)
                return true
            }

            // An image or frame from another host must not raise a prompt over this page or
            // draw out a saved password. Rejecting the space lets the 401 stand without any
            // credential storage being consulted, which default handling would do. A proxy
            // is set by the system, not the page, and its host never matches.
            guard space.isProxy() || Self.isPageHost(space.host, of: tab) else {
                completionHandler(.rejectProtectionSpace, nil)
                return true
            }

            if challenge.previousFailureCount == 0,
               let account = credentialAccount(for: space, tab: tab),
               let stored = credentialStore.credential(for: account) {
                completionHandler(.useCredential, stored.asURLCredential)
                return true
            }

            presentBasicCredentialPrompt(for: challenge, tab: tab) { credential in
                if let credential {
                    completionHandler(.useCredential, credential)
                } else {
                    // A cancelled prompt must not trigger a retry with system credentials.
                    completionHandler(.rejectProtectionSpace, nil)
                }
            }
            return true
        case NSURLAuthenticationMethodServerTrust:
            if let trust = challenge.protectionSpace.serverTrust {
                var error: CFError?
                if SecTrustEvaluateWithError(trust, &error) {
                    completionHandler(.useCredential, URLCredential(trust: trust))
                } else if LocalNetworkHost.contains(challenge.protectionSpace.host) {
                    // Local network hosts (routers, NAS devices, IoT, etc.) are usually
                    // self-signed: accept once the user has confirmed this certificate
                    confirmUntrustedCertificate(trust, for: challenge.protectionSpace, tab: tab, in: webView) { accepted in
                        if accepted {
                            completionHandler(.useCredential, URLCredential(trust: trust))
                        } else {
                            completionHandler(.performDefaultHandling, nil)
                        }
                    }
                } else {
                    // Default handling rejects the trust as a certificate error, which lets WebKit
                    // fall back to HTTP on an upgraded load. Cancelling (-999) leaves the tab stuck.
                    completionHandler(.performDefaultHandling, nil)
                }
            } else {
                completionHandler(.performDefaultHandling, nil)
            }
            return true
        case NSURLAuthenticationMethodClientCertificate:
            completionHandler(.performDefaultHandling, nil)
            return true
        default:
            return false
        }
    }

    /// True when `host` serves the page in `tab`: the committed one, or the one a main-frame
    /// navigation is loading (the web view's url moves as soon as that starts).
    private static func isPageHost(_ host: String, of tab: PageSession) -> Bool {
        let host = host.lowercased()
        return tab.url.host?.lowercased() == host || tab.activeWebView.url?.host?.lowercased() == host
    }

    /// Keychain account for this challenge, or nil when nothing may be read or saved: private
    /// sessions leave no trace, and a proxy's password is never replayed without asking.
    private func credentialAccount(for space: URLProtectionSpace, tab: PageSession) -> String? {
        guard !tab.isPrivate, !space.isProxy(), space.protocol?.lowercased() == "https",
              let scope = tab.profile?.id else { return nil }
        return BasicAuthCredentialStore.account(for: space, scope: scope)
    }

    // MARK: - Untrusted Certificates

    static func isLocalEndpoint(_ space: URLProtectionSpace, page: URL?) -> Bool {
        guard !space.isProxy(), LocalNetworkHost.contains(space.host),
              let page, page.scheme?.lowercased() == "https", let host = page.host else { return false }
        let brackets = CharacterSet(charactersIn: "[]")
        return host.lowercased().trimmingCharacters(in: brackets) == space.host.lowercased().trimmingCharacters(in: brackets)
            && (page.port ?? 443) == space.port
    }

    private func confirmUntrustedCertificate(
        _ trust: SecTrust,
        for space: URLProtectionSpace,
        tab: PageSession,
        in view: WKWebView,
        completion: @escaping (Bool) -> Void
    ) {
        let page = view.url ?? tab.url
        guard !tab.isAgentPage, Self.isLocalEndpoint(space, page: page),
              let window = view.window else { return completion(false) }
        guard let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            return completion(false)
        }
        let fingerprint = SHA256.hash(data: SecCertificateCopyData(leaf) as Data)
            .map { String(format: "%02x", $0) }.joined()
        let key = "\(space.host.lowercased()):\(space.port)"
        let state = deviceTrust.object(forKey: view) ?? DeviceTrust()
        deviceTrust.setObject(state, forKey: view)
        let known = state.endpoint == key ? state.fingerprint : nil
        if known == fingerprint && ContinuousClock.now < state.expires { return completion(true) }

        let pendingKey = "\(key) \(fingerprint)"
        if state.waiting[pendingKey] != nil {
            state.waiting[pendingKey]?.append(completion)
            return
        }
        guard window.attachedSheet == nil else { return completion(false) }
        state.waiting[pendingKey] = [completion]

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "The certificate for \(key) cannot be verified"
        alert.informativeText = known == nil || known == fingerprint
            ? "Albor cannot confirm that this is really \(space.host). Someone on your network could be answering in its place. Continue only if you expect this device to use a self-signed certificate."
            : "The certificate has CHANGED since it was last accepted. A reset or replaced device does that, and so does someone intercepting the connection."
        alert.informativeText += " Continuing trusts this certificate in this tab for 10 minutes."
        // Cancel first, so Return takes the safe choice.
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Continue")

        alert.beginSheetModal(for: window) { [weak view, weak tab] response in
            let callbacks = state.waiting.removeValue(forKey: pendingKey) ?? []
            guard response == .alertSecondButtonReturn, let view, let tab,
                  view.window === window, !tab.isAgentPage, (view.url ?? tab.url) == page else {
                callbacks.forEach { $0(false) }
                return
            }
            state.endpoint = key
            state.fingerprint = fingerprint
            state.expires = ContinuousClock.now.advanced(by: .seconds(600))
            callbacks.forEach { $0(true) }
        }
    }

    // MARK: - Basic Auth Prompt

    private func presentBasicCredentialPrompt(
        for challenge: URLAuthenticationChallenge,
        tab: PageSession,
        completion: @escaping (URLCredential?) -> Void
    ) {
        guard let manager = browserManager else {
            completion(nil)
            return
        }

        let space = challenge.protectionSpace
        let host = space.host
        let scheme = space.protocol ?? "http"
        let isDefaultPort = space.port == 0 || (scheme == "http" && space.port == 80) || (scheme == "https" && space.port == 443)
        let displayHost = host.contains(":") ? "[\(host)]" : host
        let origin = "\(scheme)://\(displayHost)" + (isDefaultPort ? "" : ":\(space.port)")

        // The realm is the server's own text: drop control and bidi characters and keep it short.
        let unprintable = CharacterSet.controlCharacters.union(.newlines)
        let realmScalars = (space.realm ?? "").unicodeScalars.filter { !unprintable.contains($0) }
        let realm = String(String(String.UnicodeScalarView(realmScalars)).prefix(64))

        let account = credentialAccount(for: space, tab: tab)
        let prefilledCredential = account.flatMap { credentialStore.credential(for: $0) }
        let model = BasicAuthDialogModel(
            origin: origin,
            realm: realm,
            isProxy: space.isProxy(),
            isInsecure: scheme == "http" || !space.receivesCredentialSecurely,
            canRemember: account != nil,
            username: prefilledCredential?.username ?? "",
            password: prefilledCredential?.password ?? "",
            rememberCredential: prefilledCredential != nil
        )

        var didComplete = false
        func finish(with credential: URLCredential?) {
            guard didComplete == false else { return }
            didComplete = true
            completion(credential)
        }

        let dialog = BasicAuthDialog(
            model: model,
            onSubmit: { [weak self] username, password, remember in
                guard let self else { return }
                NSApp.mainWindow?.makeFirstResponder(nil)

                if let account {
                    if remember {
                        self.credentialStore.saveCredential(.init(username: username, password: password), for: account)
                    } else {
                        self.credentialStore.deleteCredential(for: account)
                    }
                    // Entries from before accounts carried scheme, port and realm were keyed
                    // by bare host. Nothing reads them any more; do not leave the secret behind.
                    self.credentialStore.deleteCredential(for: host)
                }

                manager.dialogManager.closeDialog()
                finish(with: URLCredential(user: username, password: password, persistence: .forSession))
            },
            onCancel: {
                NSApp.mainWindow?.makeFirstResponder(nil)
                manager.dialogManager.closeDialog()
                finish(with: nil)
            }
        )

        manager.dialogManager.showDialog(dialog)
    }
}
