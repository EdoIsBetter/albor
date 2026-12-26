// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTyping.swift
//  Albor
//
//  Typing into the page at its cursor with real key events, so canvas editors and contenteditable
//  both take it. The way in (key events handed straight to the web view, which must be first
//  responder) is Yab's WebKitPage.sendAgentKeys (Apache-2.0). Added: a key the page leaves alone is
//  never passed on to Albor's menu or shortcuts; a look at the focused field before and between
//  keys; reading back what can be read. AppKit and WebKit only, so it can be checked on its own.
//

import AppKit
import WebKit

@MainActor
enum AlborTyping {

    // MARK: - Keys that stay in the page

    /// WebKit gives a key the page didn't take back to the app (`NSApp.sendEvent`), where the menu and
    /// Albor's shortcuts would act on it. Ours stop there. An event monitor can't do this: monitors
    /// added earlier (the shortcuts') would see the key first.
    private static var ours: [NSEvent] = []
    private static var oursIDs: Set<ObjectIdentifier> = []
    private static var givenBack: Set<ObjectIdentifier> = []
    private static var guarded = false
    /// The windows being typed in now: one writer at a time.
    private static var busy: Set<ObjectIdentifier> = []

    private static func guardTheApp() {
        guard !guarded else { return }
        let selector = #selector(NSApplication.sendEvent(_:))
        guard let method = class_getInstanceMethod(NSApplication.self, selector) else { return }
        typealias Send = @convention(c) (NSApplication, Selector, NSEvent) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Send.self)
        let block: @convention(block) (NSApplication, NSEvent) -> Void = { app, event in
            let mine = MainActor.assumeIsolated { () -> Bool in
                guard oursIDs.contains(ObjectIdentifier(event)) else { return false }
                givenBack.insert(ObjectIdentifier(event))
                return true
            }
            if !mine { original(app, selector, event) }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
        guarded = true
    }

    /// Returns once the page has had every key sent so far. False when it didn't answer in time.
    private static func landed(_ webView: WKWebView) async -> Bool {
        let selector = NSSelectorFromString("_doAfterProcessingAllPendingKeyEvents:")
        guard webView.responds(to: selector) else {
            try? await Task.sleep(for: .seconds(1))
            return true
        }
        let once = Once()
        return await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            let block: @convention(block) () -> Void = { MainActor.assumeIsolated { once.resume(done, true) } }
            webView.perform(selector, with: block)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(15))
                once.resume(done, false)
            }
        }
    }

    @MainActor private final class Once {
        private var done = false
        func resume(_ continuation: CheckedContinuation<Bool, Never>, _ value: Bool) {
            guard !done else { return }
            done = true
            continuation.resume(returning: value)
        }
    }

    private static func send(_ stroke: AlborStroke, to webView: WKWebView, window: NSWindow) -> NSEvent? {
        var flags: NSEvent.ModifierFlags = []
        if stroke.command { flags.insert(.command) }
        if stroke.shift { flags.insert(.shift) }
        if stroke.functionKey { flags.formUnion([.function, .numericPad]) }
        var down: NSEvent?
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                               context: nil, characters: stroke.characters,
                                               charactersIgnoringModifiers: stroke.characters, isARepeat: false,
                                               keyCode: stroke.code) else { continue }
            ours.append(event)
            oursIDs.insert(ObjectIdentifier(event))
            if type == .keyDown { down = event; webView.keyDown(with: event) } else { webView.keyUp(with: event) }
        }
        return down
    }

    private static func run(_ command: String, in webView: WKWebView) {
        let selector = NSSelectorFromString("_executeEditCommand:argument:completion:")
        guard webView.responds(to: selector) else { return }
        typealias Run = @convention(c) (AnyObject, Selector, NSString, NSString?, Any?) -> Void
        unsafeBitCast(webView.method(for: selector), to: Run.self)(webView, selector, command as NSString, nil, nil)
    }

    // MARK: - Looking at the page

    /// The page's frames, the main one first. Editors such as Word's sit in another site's frame.
    static func frames(_ webView: WKWebView) async -> [(info: WKFrameInfo?, depth: Int)] {
        let selector = NSSelectorFromString("_frames:")
        guard webView.responds(to: selector) else { return [(nil, 0)] }
        let root: NSObject? = await withCheckedContinuation { done in
            let block: @convention(block) (NSObject?) -> Void = { done.resume(returning: $0) }
            webView.perform(selector, with: block)
        }
        var out: [(WKFrameInfo?, Int)] = []
        func walk(_ node: NSObject, _ depth: Int) {
            out.append((node.value(forKey: "info") as? WKFrameInfo, depth))
            for child in (node.value(forKey: "childFrames") as? [NSObject]) ?? [] { walk(child, depth + 1) }
        }
        if let root { walk(root, 0) }
        return out.isEmpty ? [(nil, 0)] : out
    }

    private static func evaluate(_ script: String, _ webView: WKWebView, _ frame: WKFrameInfo?) async -> [String: Any]? {
        (try? await webView.evaluateJavaScript(script, in: frame, contentWorld: .defaultClient)) as? [String: Any]
    }

    /// What has the cursor, and what on the page stands against typing.
    struct Page {
        /// Why nothing may be typed now; nil when it may.
        var refusal: String?
        /// Words go somewhere: a field, or an editable part of the page.
        var editable = false
        /// A button, link or other control has the focus: keys would press it.
        var control = false
        /// The field is a hidden one an editor listens through: what is in it says nothing about the document.
        var hidden = false
        /// The field's text, when it can be read.
        var value: String?
        /// Where the cursor's field is, in the page's own points.
        var spot: CGPoint?
        /// The frame that has the cursor (nil: the main one).
        var frame: WKFrameInfo?
    }

    static let lookScript = #"""
    (() => {
        const seen = el => {
            if (!el.getClientRects().length) return false;
            const s = el.ownerDocument.defaultView.getComputedStyle(el);
            return s.visibility !== 'hidden' && s.display !== 'none';
        };
        const nameOf = el => [el.getAttribute('aria-label'), el.getAttribute('aria-placeholder'), el.getAttribute('placeholder'),
            el.getAttribute('name'), el.id, el.labels && el.labels[0] && el.labels[0].innerText,
            ...(el.getAttribute('aria-labelledby') || '').split(/\s+/).map(id => (id && el.ownerDocument.getElementById(id) || {}).textContent)]
            .filter(t => typeof t === 'string' && t.trim()).join(' ').replace(/\s+/g, ' ').toLowerCase().slice(0, 300);
        let dialog = false, password = false;
        const sharing = /\b(share|sharing|invite|send|condividi|condivisione|invita|invia|compartir|invitar|enviar|partager|inviter|envoyer|teilen|freigeben|einladen|senden|delen|uitnodigen|verzenden)\b/i;
        const scan = doc => {
            for (const el of doc.querySelectorAll('input[type=password]')) if (seen(el)) password = true;
            for (const el of doc.querySelectorAll('dialog, [role=dialog], [role=alertdialog], [aria-modal=true]')) {
                const box = el.getBoundingClientRect();
                if (!seen(el) || box.width < 40 || box.height < 40 || box.right <= 0 || box.bottom <= 0) continue;
                const words = [nameOf(el), ...[...el.querySelectorAll('h1, h2, h3, [role=heading], button, [role=button], input[type=submit]')]
                    .slice(0, 80).map(e => (e.innerText || e.value || e.getAttribute('aria-label') || '').slice(0, 80)),
                    ...[...el.querySelectorAll('iframe')].map(f => (f.title || '') + ' ' + (f.getAttribute('src') || '').slice(0, 200))].join(' · ');
                if (sharing.test(words)) dialog = true;
            }
            for (const f of doc.querySelectorAll('iframe')) {
                if (seen(f) && f.getBoundingClientRect().height > 60 && /driveshare|sharingdialog|\/sharing\//i.test(f.getAttribute('src') || '')) dialog = true;
                try { if (f.contentDocument) scan(f.contentDocument); } catch (e) {}
            }
        };
        scan(document);

        // AlborPage asks about a field of its own choosing; otherwise the one with the cursor.
        let el = globalThis.__alborAim || document.activeElement, x = 0, y = 0, offscreen = false, away = false;
        for (let hop = 0; el && hop < 20; hop++) {
            if (el.shadowRoot && el.shadowRoot.activeElement) { el = el.shadowRoot.activeElement; continue; }
            if (el.tagName !== 'IFRAME' && el.tagName !== 'FRAME') break;
            let inner = null;
            try { inner = el.contentDocument; } catch (e) {}
            if (!inner) { away = true; break; }
            const box = el.getBoundingClientRect();
            x += box.left; y += box.top;
            if (box.width < 8 || box.height < 8 || box.bottom <= 0 || box.right <= 0 || box.top >= innerHeight || box.left >= innerWidth) offscreen = true;
            el = inner.activeElement || inner.body;
        }
        const out = { password: password, dialog: dialog };
        if (away) { const b = el.getBoundingClientRect(); return Object.assign(out, { away: true, src: el.src || '', x: x + b.left + b.width / 2, y: y + b.top + b.height / 2 }); }
        if (!el) return out;
        const tag = el.tagName, type = (el.getAttribute('type') || '').toLowerCase();
        const field = tag === 'TEXTAREA' || (tag === 'INPUT' && ['', 'text', 'search', 'email', 'url', 'tel', 'number', 'password'].includes(type));
        out.editable = (field && !el.disabled && !el.readOnly) || el.isContentEditable === true;
        out.control = !out.editable && !!el.closest('button, a[href], input, select, summary, [role=button], [role=link], [role=menuitem], [role=tab], [role=checkbox], [role=switch], [role=option], [role=radio]');
        const box = el.getBoundingClientRect();
        out.x = x + box.left + Math.min(box.width / 2, 200); out.y = y + box.top + Math.min(box.height / 2, 200);
        out.hidden = offscreen || box.width < 8 || box.height < 8 || box.right + x <= 0 || box.bottom + y <= 0 || el.ownerDocument.defaultView.getComputedStyle(el).opacity === '0';
        if (!out.editable) return out;
        const name = nameOf(el), auto = (el.getAttribute('autocomplete') || '').toLowerCase();
        const form = el.closest('form');
        if (type === 'password' || /password|one-time-code|\bcc-/.test(auto)
            || /card.?(num|no\b)|cardnumber|\bcvv\b|\bcvc\b|\bcsc\b|security.?code|one.?time|verification.?code|\botp\b|passcode|password|\b2fa\b|\biban\b/.test(field ? name : ''))
            out.secret = 'a password, code or card field';
        else if (form && form.querySelector('[autocomplete^="cc-"], iframe[src*="stripe.com"], iframe[src*="adyen"], iframe[src*="braintree"]'))
            out.secret = 'a payment form';
        else if (auto === 'username' || auto.startsWith('username ')) out.secret = 'a sign-in field';
        else if (field ? (type === 'email' || type === 'url' || /e-?mail|recipient|add people|add name|people.{0,12}groups|^(to|cc|bcc)\b(?![- ]do)|web address|\burl\b|enter a link|paste.{0,8}link/.test(name))
                       : /^(to|cc|bcc)\b|recipients?\b|add people|e-?mail address/.test(name))
            out.secret = 'a field for an address or for who gets something';
        const text = field ? el.value : el.innerText;
        if (typeof text === 'string') out.value = text.slice(0, 400000);
        return out;
    })()
    """#

    /// Looks at every frame: what has the cursor, and whether anything on the page forbids typing.
    /// `filling`: one named field of a form is replaced (`type`), not the cursor followed: names, e-mail and web
    /// addresses may be filled in, also beside a password field; sending still asks.
    static func look(_ webView: WKWebView, filling: Bool = false) async -> Page {
        var page = Page()
        let all = await frames(webView)
        var looked: [(info: WKFrameInfo?, depth: Int, found: [String: Any])] = []
        for frame in all {
            if let found = await evaluate(lookScript, webView, frame.info) { looked.append((frame.info, frame.depth, found)) }
            else if frame.depth == 0 { page.refusal = "This page can't be looked at, so nothing was typed."; return page }
        }
        func flag(_ d: [String: Any], _ key: String) -> Bool { (d[key] as? NSNumber)?.boolValue ?? false }
        guard !looked.isEmpty else { page.refusal = "This page can't be looked at, so nothing was typed."; return page }
        if !filling, looked.contains(where: { flag($0.found, "password") }) { page.refusal = "This page has a password field, so it is a sign-in page: nothing is typed there."; return page }
        if looked.contains(where: { flag($0.found, "dialog") }) { page.refusal = "A share, invite or send dialog is open. Typing there could send something to someone; the person does that."; return page }
        // Down from the main frame to the one that has the cursor.
        var at = looked[0]
        var spot = CGPoint.zero
        while flag(at.found, "away") {
            let src = at.found["src"] as? String ?? ""
            spot = CGPoint(x: at.found["x"] as? Double ?? 0, y: at.found["y"] as? Double ?? 0)
            let below = looked.filter { $0.depth > at.depth }
            let children = below.filter { $0.depth == at.depth + 1 }
            guard let next = below.first(where: { $0.info?.request.url?.absoluteString == src })
                ?? below.first(where: { flag($0.found, "editable") }) ?? (children.count == 1 ? children.first : nil) else {
                page.refusal = "The cursor is in a part of the page Albor can't look into, so nothing was typed."
                return page
            }
            at = next
        }
        if let secret = at.found["secret"] as? String, !(filling && mayFill(secret)) { page.refusal = "The cursor is in \(secret): nothing is typed there."; return page }
        page.editable = flag(at.found, "editable")
        page.control = flag(at.found, "control")
        page.hidden = flag(at.found, "hidden")
        page.value = at.found["value"] as? String
        page.frame = at.depth == 0 ? nil : at.info
        if at.depth > 0 { page.spot = spot }
        else if let x = at.found["x"] as? Double, let y = at.found["y"] as? Double { page.spot = CGPoint(x: x, y: y) }
        return page
    }

    /// Of the fields `look` names, those a form's filling may still go into.
    static func mayFill(_ secret: String) -> Bool { secret == "a sign-in field" || secret == "a field for an address or for who gets something" }

    /// Puts the cursor in the document: Google Docs' own key target, else the largest editable part.
    private static let focusScript = #"""
    (() => {
        const docs = document.querySelector('iframe.docs-texteventtarget-iframe');
        if (docs && docs.contentDocument) {
            const target = docs.contentDocument.querySelector('[contenteditable]:not([contenteditable=false])') || docs.contentDocument.body;
            docs.contentWindow.focus(); target.focus();
            return { done: true };
        }
        let best = null, area = 0;
        const visit = doc => {
            for (const el of doc.querySelectorAll('textarea, [contenteditable=""], [contenteditable=true], [contenteditable=plaintext-only]')) {
                const b = el.getBoundingClientRect();
                if (el.disabled || el.readOnly || !el.getClientRects().length || b.width * b.height <= area) continue;
                best = el; area = b.width * b.height;
            }
            for (const f of doc.querySelectorAll('iframe')) { try { if (f.contentDocument) visit(f.contentDocument); } catch (e) {} }
        };
        visit(document);
        if (!best) return { done: false };
        best.ownerDocument.defaultView.focus();
        best.focus();
        if (best.isContentEditable) {
            const doc = best.ownerDocument, selection = doc.getSelection();
            if (selection && !(selection.rangeCount && best.contains(selection.anchorNode))) {
                selection.selectAllChildren(best); selection.collapseToEnd();
            }
        }
        return { done: true };
    })()
    """#

    private static func focusBody(_ webView: WKWebView) async {
        for frame in await frames(webView) {
            if (await evaluate(focusScript, webView, frame.info)?["done"] as? NSNumber)?.boolValue == true { return }
        }
    }

    // MARK: - Typing

    enum Verdict: Equatable { case checked, unchecked, nothing }

    struct Report {
        /// Keys sent; 0 when nothing was typed.
        var sent = 0
        /// Why it stopped early or never started; nil when every key went.
        var stopped: String?
        var verdict = Verdict.unchecked
    }

    /// Types `strokes` at the cursor of `webView`'s page. `editor`: a known online editor, whose canvas takes
    /// keys without a field having the focus. `stop` is asked between pieces and ends it with its words.
    static func type(_ strokes: [AlborStroke], into webView: WKWebView, editor: Bool, stop: @MainActor () -> String?) async -> Report {
        var report = Report()
        func refuse(_ why: String) -> Report { report.stopped = why; return report }
        guard let window = webView.window, !webView.isHiddenOrHasHiddenAncestor else {
            return refuse("The tab isn't the one showing in its window, so nothing was typed. Switch to it first.")
        }
        guardTheApp()
        // Kept until the next write, not dropped at the end of this one: a key can come back late.
        if busy.isEmpty { ours = []; oursIDs = []; givenBack = [] }
        guard busy.insert(ObjectIdentifier(window)).inserted else { return refuse("Something is already being typed in this window.") }
        defer { busy.remove(ObjectIdentifier(window)) }
        var page = await look(webView)
        if let why = page.refusal { return refuse(why) }

        // The web view must have the keyboard while keys go in; what had it gets it back.
        let had = window.firstResponder
        let back: NSResponder? = (had as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : nil } ?? had
        guard window.makeFirstResponder(webView) else { return refuse("The page couldn't take the keyboard, so nothing was typed.") }
        defer {
            if back !== webView, window.firstResponder === webView { window.makeFirstResponder(back) }
        }

        if !page.editable {
            await focusBody(webView)
            page = await look(webView)
            if let why = page.refusal { return refuse(why) }
        }
        let nowhere = "Nothing on this page takes text where the cursor is. Click into the field or the document first."
        if !page.editable && (!editor || page.control) { return refuse(nowhere) }
        let before = page
        let url = webView.url

        var at = 0
        while at < strokes.count {
            // A piece ends after a key that can move the cursor, and every 100 characters.
            var end = at
            while end < strokes.count, end - at < 100 {
                end += 1
                if !strokes[end - 1].isText { break }
            }
            if at > 0 {
                if let why = stop() { return refuse(why) }
                if webView.url?.host != url?.host || webView.url?.path != url?.path { return refuse("The page changed while typing, so it stopped.") }
                guard webView.window === window, !webView.isHiddenOrHasHiddenAncestor, window.firstResponder === webView else {
                    return refuse("The cursor left the page's text, or the person moved to something else, so it stopped.")
                }
                if !strokes[at - 1].isText {
                    page = await look(webView)
                    if let why = page.refusal { return refuse(why) }
                    if page.control || (!editor && !page.editable) { return refuse("The cursor left the text, so it stopped before pressing anything else.") }
                }
            }
            var commands: [(NSEvent, String)] = []
            for stroke in strokes[at..<end] {
                if let event = send(stroke, to: webView, window: window), let edit = stroke.edit { commands.append((event, edit)) }
                report.sent += 1
            }
            guard await landed(webView) else { return refuse("The page stopped answering while typing.") }
            // A ⌘ key the page didn't take does what it does in a text field.
            for (event, edit) in commands where givenBack.contains(ObjectIdentifier(event)) { run(edit, in: webView) }
            at = end
        }

        let after = await look(webView)
        report.verdict = verdict(strokes, before: before, after: after)
        return report
    }

    /// Only what was read is claimed: a visible field holding the words, or one that didn't change at all.
    private static func verdict(_ strokes: [AlborStroke], before: Page, after: Page) -> Verdict {
        func bare(_ s: String) -> String { String(s.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && $0 != "\u{200B}" }) }
        guard !before.hidden, !after.hidden, after.editable, before.editable, let old = before.value, let new = after.value,
              before.frame?.request.url == after.frame?.request.url else { return .unchecked }
        let typed = bare(strokes.filter(\.isText).map(\.characters).joined())
        // Keys other than new lines and tabs move and delete, so the words may not stand as one piece.
        guard !typed.isEmpty, strokes.allSatisfy({ $0.isText || (($0.isReturn || $0.isTab) && !$0.command) }) else { return .unchecked }
        if bare(new).components(separatedBy: typed).count > bare(old).components(separatedBy: typed).count { return .checked }
        return new == old ? .nothing : .unchecked
    }

    // MARK: - The document's part of the page

    private static let documentScript = #"""
    (() => {
        let best = null, area = 0;
        for (const el of document.querySelectorAll('canvas, main, [role=main], iframe, textarea, [contenteditable=""], [contenteditable=true]')) {
            const b = el.getBoundingClientRect();
            const w = Math.min(b.right, innerWidth) - Math.max(b.left, 0), h = Math.min(b.bottom, innerHeight) - Math.max(b.top, 0);
            if (w < innerWidth * 0.4 || h < innerHeight * 0.3 || w * h <= area) continue;
            area = w * h; best = { x: Math.max(b.left, 0), y: Math.max(b.top, 0), w: w, h: h };
        }
        return best || {};
    })()
    """#

    /// Where the document is in the view (not the editor's toolbars), for its picture; nil when it can't be told.
    static func documentRect(_ webView: WKWebView) async -> CGRect? {
        guard let found = await evaluate(documentScript, webView, nil), let x = found["x"] as? Double, let y = found["y"] as? Double,
              let w = found["w"] as? Double, let h = found["h"] as? Double else { return nil }
        let scale = webView.pageZoom * webView.magnification
        var top: CGFloat = 0
        if #available(macOS 26, *) { top = webView.obscuredContentInsets.top }
        let rect = CGRect(x: x * scale, y: y * scale + top, width: w * scale, height: h * scale).intersection(webView.bounds)
        return rect.width > 100 && rect.height > 100 ? rect : nil
    }
}
