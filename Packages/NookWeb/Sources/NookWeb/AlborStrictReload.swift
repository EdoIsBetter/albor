// Licensed under GPL-3.0. See LICENSE.
// Uses an isolated content world and WebKit's native reload.
import WebKit

/// The app presents this on the individual view, including a detached window.
@MainActor
public protocol AlborStrictReloadPresenting: AnyObject {
    func showStrictReloadNotice(_ visible: Bool)
}

/// Track documents, not just tab IDs. Clones and pop-ups have independent forms.
@MainActor
final class AlborStrictReload: NSObject, WKScriptMessageHandler {
    static let shared = AlborStrictReload()
    private static let world = WKContentWorld.world(name: "AlborEditedFields")
    private static let name = "alborEditedField"
    private static let script = """
    // Nook (Albor) edited-field flag. No field name, value or keystroke leaves the frame.
    (() => {
        let sent = false;
        function edited(event) {
            if (sent || !event.isTrusted) return;
            const field = event.composedPath()[0];
            if (!(field instanceof HTMLInputElement || field instanceof HTMLTextAreaElement ||
                  field instanceof HTMLSelectElement || field?.isContentEditable ||
                  event instanceof InputEvent)) return;
            window.webkit.messageHandlers.alborEditedField.postMessage("edited");
            sent = true;
        }
        window.addEventListener("input", edited, true);
        window.addEventListener("change", edited, true);
        window.addEventListener("pageshow", event => {
            if (event.persisted && sent) window.webkit.messageHandlers.alborEditedField.postMessage("edited");
        });
    })();
    """

    private final class Document {
        weak var session: PageSession?
        var applied: Bool?
        var requested: Bool?
        var edited = false
        var leftEditedPage = false
        var waiting = false
    }

    private let documents = NSMapTable<WKWebView, Document>.weakToStrongObjects()

    func install(_ view: WKWebView, session: PageSession) {
        let controller = view.configuration.userContentController
        if documents.object(forKey: view)?.session !== session {
            let state = Document()
            state.session = session
            documents.setObject(state, forKey: view)
        }
        controller.removeScriptMessageHandler(forName: Self.name, contentWorld: Self.world)
        controller.add(self, contentWorld: Self.world, name: Self.name)
        if !controller.userScripts.contains(where: { $0.source == Self.script }) {
            controller.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentStart,
                                                 forMainFrameOnly: false, in: Self.world))
        }
    }

    func remove(_ view: WKWebView) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: Self.name, contentWorld: Self.world)
        documents.removeObject(forKey: view)
        (view as? AlborStrictReloadPresenting)?.showStrictReloadNotice(false)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Embedded editors can be cross-origin. Any frame can only mark its own view as edited.
        guard message.world === Self.world, message.name == Self.name, message.body as? String == "edited",
              let view = message.webView, let state = documents.object(forKey: view),
              let session = state.session, view.navigationDelegate === session,
              controller === view.configuration.userContentController else { return }
        state.edited = true
    }

    func willNavigate(_ view: WKWebView, strict: Bool) {
        documents.object(forKey: view)?.requested = strict
    }

    func committed(_ view: WKWebView) {
        guard let state = documents.object(forKey: view), let session = state.session else { return }
        state.applied = state.requested ?? session.strictProtection
        state.requested = nil
        // Preserve the previous document's edit bit for one navigation only.
        // Never keep a field value or a reference to the document.
        state.leftEditedPage = state.edited
        state.edited = false
        setWaiting(false, for: view, state: state)
        if state.applied != session.strictProtection && !WKWebpagePreferences().isLockdownModeEnabled {
            // The setting changed while this navigation was in flight.
            DispatchQueue.main.async { [weak view] in
                if let view { self.update(view) }
            }
        }
    }

    func changed(space: UUID) {
        for view in documents.keyEnumerator().allObjects.compactMap({ $0 as? WKWebView })
            where documents.object(forKey: view)?.session?.protectionSpace == space {
            update(view)
        }
    }

    func hasEditedBackPage(_ view: WKWebView) -> Bool {
        documents.object(forKey: view)?.leftEditedPage == true && view.backForwardList.backItem != nil
    }

    func needsReload(_ view: WKWebView) -> Bool { documents.object(forKey: view)?.waiting == true }

    private func update(_ view: WKWebView) {
        guard let state = documents.object(forKey: view), let session = state.session,
              view.navigationDelegate === session, let applied = state.applied else { return }
        let desired = session.strictProtection || WKWebpagePreferences().isLockdownModeEnabled
        if applied == desired {
            setWaiting(false, for: view, state: state)
        } else if state.edited || view.reload() == nil {
            setWaiting(true, for: view, state: state)
        }
    }

    private func setWaiting(_ waiting: Bool, for view: WKWebView, state: Document) {
        guard waiting != state.waiting else { return }
        state.waiting = waiting
        (view as? AlborStrictReloadPresenting)?.showStrictReloadNotice(waiting)
    }
}

extension PageSession {
    public var hasEditedBackPage: Bool {
        guard let webView else { return false }
        return AlborStrictReload.shared.hasEditedBackPage(webView)
    }
}
