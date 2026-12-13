// Licensed under GPL-3.0. See LICENSE.
//
//  AlborForms.swift
//  Albor
//
//  Passwords in pages (Settings › Passwords, the Search benchmark's "Your passwords"). A script in
//  its own content world (pages can't read it or post as it) finds sign-in fields, says when one
//  is focused, and reports the username and password when a sign-in is sent. The app offers to
//  save it, and hangs the site's saved accounts under a focused field; picking one fills it,
//  after Touch ID if Settings asks for it.
//

import AppKit
import LocalAuthentication
import WebKit
import NookSettings

// MARK: - What the window shows

@MainActor @Observable
public final class AlborFormsState {
    public static let shared = AlborFormsState()

    public struct PendingSave: Equatable {
        public let host: String
        public let account: String
        public let password: String
        public let isUpdate: Bool
        public weak var window: NSWindow?
        public static func == (a: Self, b: Self) -> Bool {
            a.host == b.host && a.account == b.account && a.password == b.password && a.window === b.window
        }
    }

    public struct Picker: Equatable {
        public let host: String
        public let logins: [AlborLogin]
        /// The field's bottom-left and width, in the window's content coordinates (top-left origin).
        public let anchor: CGRect
        public weak var window: NSWindow?
        weak var webView: WKWebView?
        let frame: WKFrameInfo
        let token: String
        public static func == (a: Self, b: Self) -> Bool { a.token == b.token && a.host == b.host && a.anchor == b.anchor && a.logins == b.logins }
    }

    public var pendingSave: PendingSave?
    public var picker: Picker?
    /// The pointer is on the account list: a field losing focus to a click on it keeps it up.
    public var pickerHovered = false

    // MARK: Actions from the window

    public func save() {
        guard let p = pendingSave else { return }
        AlborPasswordStore.save(host: p.host, account: p.account, password: p.password)
        pendingSave = nil
    }

    public func neverForSite() {
        guard let p = pendingSave else { return }
        var never = AlborPrefs.neverSaveSites
        let site = AlborPasswordStore.site(p.host)
        if !never.contains(site) { never.append(site) }
        AlborPrefs.neverSaveSites = never
        pendingSave = nil
    }

    public func dismissSave() { pendingSave = nil }

    public func dismissPicker() { picker = nil; pickerHovered = false }

    /// Fills the focused sign-in form with a saved login.
    public func fill(_ login: AlborLogin) {
        guard let picker, let webView = picker.webView, picker.logins.contains(login),
              login.exactOrigin, login.host == picker.host else { return }
        dismissPicker()
        Task { @MainActor in
            if AlborPrefs.touchIDBeforeFilling {
                guard await Self.authenticate(reason: "fill your password for \(login.host)") else { return }
            }
            guard AlborPrefs.fillSignIns, let window = picker.window, webView.window === window,
                  window.isKeyWindow, !webView.isHiddenOrHasHiddenAncestor,
                  AlborFormsBridge.eligibleHost(in: webView, frame: picker.frame) == login.host else { return }
            guard let password = AlborPasswordStore.password(for: login) else { NSSound.beep(); return }
            _ = try? await webView.callAsyncJavaScript(
                "return window.__alborFill ? window.__alborFill(u, p, token) : false",
                arguments: ["u": login.account, "p": password, "token": picker.token],
                in: picker.frame, contentWorld: AlborFormsBridge.world)
        }
    }

    /// Only a successful Touch ID or Mac password check authorizes access.
    public static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        return await verifyOwner(available: context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)) {
            try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        }
    }

    static func verifyOwner(available: Bool, evaluate: () async throws -> Bool) async -> Bool {
        guard available, !Task.isCancelled else { return false }
        let verified = (try? await evaluate()) == true
        return verified && !Task.isCancelled
    }
}

// MARK: - Page bridge

public final class AlborFormsBridge: NSObject, WKScriptMessageHandler {
    public static let shared = AlborFormsBridge()
    public static let world = WKContentWorld.world(name: "AlborForms")
    static let handlerName = "alborForms"

    /// Adds the script and its handler to a tab's controller.
    @MainActor public static func install(on controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: handlerName, contentWorld: world)
        controller.add(shared, contentWorld: world, name: handlerName)
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
    }

    @MainActor private var lastSubmit: (key: String, at: Date)?

    public func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated { handle(message) }
    }

    @MainActor static func eligibleHost(in view: WKWebView, frame: WKFrameInfo) -> String? {
        guard let session = view.navigationDelegate as? PageSession, !session.isPrivate, !session.isAgentPage,
              view.configuration.websiteDataStore.isPersistent, frame.webView === view, frame.isMainFrame,
              let host = AlborPasswordStore.secureHost(view.url) else { return nil }
        let origin = frame.securityOrigin
        guard origin.protocol == "https", origin.host.lowercased() == host,
              origin.port == 0 || origin.port == 443 else { return nil }
        return host
    }

    @MainActor private func handle(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let kind = body["kind"] as? String,
              let webView = message.webView else { return }
        guard let host = Self.eligibleHost(in: webView, frame: message.frameInfo),
              let token = body["token"] as? String, !token.isEmpty else { return }
        let state = AlborFormsState.shared
        switch kind {
        case "submit":
            let account = (body["user"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let password = body["pass"] as? String ?? ""
            guard AlborPrefs.offerToSavePasswords, !password.isEmpty,
                  webView.configuration.websiteDataStore.isPersistent,   // never from a private window
                  !AlborPrefs.neverSaveSites.contains(host),
                  !(host.hasPrefix("www.") && AlborPrefs.neverSaveSites.contains(String(host.dropFirst(4)))),
                  !AlborPasswordStore.isSaved(host: host, account: account, password: password) else { return }
            // A click and the form's submit report the same sign-in twice.
            let key = "\(host)|\(account)|\(password.hashValue)"
            if let last = lastSubmit, last.key == key, Date().timeIntervalSince(last.at) < 5 { return }
            lastSubmit = (key, Date())
            state.pendingSave = .init(host: AlborPasswordStore.site(host), account: account, password: password,
                                      isUpdate: AlborPasswordStore.hasAccount(host: host, account: account),
                                      window: webView.window)
        case "focus":
            guard AlborPrefs.fillSignIns, let window = webView.window,
                  let content = window.contentView else { return }
            let logins = AlborPasswordStore.logins(for: host)
            guard !logins.isEmpty else { return }
            let zoom = webView.pageZoom * webView.magnification
            let r = CGRect(x: (body["x"] as? Double ?? 0) * zoom, y: (body["y"] as? Double ?? 0) * zoom,
                           width: (body["w"] as? Double ?? 0) * zoom, height: (body["h"] as? Double ?? 0) * zoom)
            // WKWebView is flipped: its own coordinates already run top-down like the page's.
            let inWindow = webView.convert(r, to: nil)
            let top = content.bounds.height - inWindow.maxY
            state.picker = .init(host: host, logins: logins,
                                 anchor: CGRect(x: inWindow.minX, y: top, width: inWindow.width, height: inWindow.height),
                                 window: window, webView: webView, frame: message.frameInfo, token: token)
        case "blur":
            // A click on the list blurs the field first; let the click land.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                if state.picker?.token == token && !state.pickerHovered { state.dismissPicker() }
            }
        default:
            break
        }
    }

    // "// Nook" first: Nook keeps only scripts marked as its own on each tab.
    static let script = #"""
    // Nook (Albor) forms: sign-in fields, submits, filling. Runs in its own content world.
    (function () {
      if (window.__alborForms) return; window.__alborForms = true;
      if (location.protocol !== 'https:' || location.port || window !== window.top) return;
      var token = crypto.randomUUID(), target = null;
      function safeForm(el, submitter) {
        try {
          var action = submitter && submitter.hasAttribute('formaction') ? submitter.formAction :
            (el && el.form ? el.form.action : location.href);
          var url = new URL(action, location.href);
          return url.protocol === 'https:' && url.origin === location.origin && !url.username && !url.password;
        } catch (_) { return false; }
      }
      function post(m) { try { m.token = token; webkit.messageHandlers.alborForms.postMessage(m); } catch (e) {} }
      function visible(el) {
        var r = el.getBoundingClientRect();
        return r.width > 0 && r.height > 0 && getComputedStyle(el).visibility !== 'hidden';
      }
      function isPass(el) { return el && el.tagName === 'INPUT' && el.type === 'password'; }
      function texty(el) { return el && el.tagName === 'INPUT' && /^(text|email|tel|)$/.test(el.type); }
      function hint(el) {
        return [el.name, el.id, el.autocomplete, el.placeholder, el.getAttribute('aria-label')].join(' ');
      }
      function scope(el) { return el.form || document; }
      function passIn(root) {
        return Array.prototype.filter.call(root.querySelectorAll('input[type=password]'), visible);
      }
      function userFor(pass) {
        var root = scope(pass);
        var inputs = Array.prototype.filter.call(root.querySelectorAll('input'), visible);
        for (var j = inputs.indexOf(pass) - 1; j >= 0; j--) { if (texty(inputs[j])) return inputs[j]; }
        return Array.prototype.filter.call(
          root.querySelectorAll('input[autocomplete=username],input[type=email]'), visible)[0] || null;
      }
      function field(el) {
        if (isPass(el)) return 'pass';
        if (!texty(el)) return null;
        var named = el.autocomplete === 'username' || el.type === 'email' || /user|e-?mail|login|account/i.test(hint(el));
        return named && (passIn(scope(el)).length || el.autocomplete === 'username' || el.type === 'email') ? 'user' : null;
      }
      // Never write login identifiers to page-readable sessionStorage.
      var lastUser = '';
      function rememberUser(v) { if (v) lastUser = v; }
      function recalledUser() { return lastUser; }

      document.addEventListener('focusin', function (e) {
        token = crypto.randomUUID();
        target = null;
        var kind = field(e.target); if (!kind || !safeForm(e.target) || !visible(e.target)) return;
        target = e.target;
        var r = e.target.getBoundingClientRect();
        post({ kind: 'focus', field: kind, x: r.left, y: r.top, w: r.width, h: r.height });
      }, true);
      document.addEventListener('focusout', function (e) { if (field(e.target)) post({ kind: 'blur' }); }, true);
      document.addEventListener('change', function (e) { if (field(e.target) === 'user') rememberUser(e.target.value); }, true);

      function capture(root, button) {
        var ps = passIn(root || document).filter(function (p) { return p.value; });
        if (!ps.length) return;
        // A sign-up or change form repeats the new password last.
        var p = ps[ps.length - 1];
        if (!safeForm(p, button)) return;
        var u = userFor(p);
        var user = (u && u.value) || recalledUser();
        post({ kind: 'submit', user: user, pass: p.value });
      }
      document.addEventListener('submit', function (e) { capture(e.target, e.submitter); }, true);
      document.addEventListener('click', function (e) {
        var b = e.target.closest && e.target.closest('button,input[type=submit],[role=button]');
        if (!b) return;
        var f = b.form || b.closest('form');
        if (passIn(f || document).some(function (p) { return p.value; })) capture(f || document, b);
        else { var u = (f || document).querySelector('input[autocomplete=username],input[type=email]'); if (u) rememberUser(u.value); }
      }, true);
      document.addEventListener('keydown', function (e) {
        if (e.key !== 'Enter') return;
        if (isPass(e.target) && e.target.value) capture(scope(e.target));
        else if (field(e.target) === 'user') rememberUser(e.target.value);
      }, true);

      window.addEventListener('pagehide', function () { token = crypto.randomUUID(); target = null; lastUser = ''; });
      window.__alborFill = function (u, p, expected) {
        if (token !== expected || !target || !target.isConnected || !visible(target) ||
            document.activeElement !== target || !safeForm(target) || !field(target)) return false;
        target = null;
        function set(el, v) {
          if (!el || v == null) return;
          var d = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
          d.set.call(el, v);
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
        }
        var active = document.activeElement;
        var pass = isPass(active) ? active : (active.form ? passIn(active.form)[0] : null);
        var user = field(active) === 'user' ? active : (pass ? userFor(pass) : null);
        if (user && scope(user) === scope(active)) set(user, u);
        if (pass && token === expected && isPass(pass) && pass.isConnected && visible(pass) &&
            scope(pass) === scope(active) && document.activeElement === active && safeForm(pass)) set(pass, p);
        return !!(user || pass);
      };
    })();
    """#
}
