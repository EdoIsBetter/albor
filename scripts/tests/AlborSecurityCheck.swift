// Licensed under GPL-3.0. See LICENSE.
// Linked to Albor Debug by check-browser-windows.py. Never uses the user's passwords.
import AppKit
import WebKit
import NookSettings
@testable import NookWeb
@testable import Nook

@main @MainActor
struct AlborSecurityCheck {
    static func main() async throws {
        requireDebugProfile()
        AlborKeychainGate.isHeld = true
        _ = NSApplication.shared
        let settings = NookSettingsService()
        let manager = BrowserManager(settings: settings, windowRegistry: WindowRegistry())
        try await browserControl(manager: manager, settings: settings)
        try webCryptoKeys()
        try await extensionIsolation(manager: manager)
        try formAndFilePolicy()
        try await isolatedForm()
        try await strictReload(tabs: manager.tabs)
        try downloadSafety()
        permissions(settings: settings, tabs: manager.tabs)
        await verifyAuthentication()
        browsing(settings: settings, tabs: manager.tabs)
        try syncSettings(tabs: manager.tabs)
        await storage()
        print("PASS Albor Debug security checks")
    }

    @MainActor static func extensionIsolation(manager: BrowserManager) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let manifest = #"{"manifest_version":3,"name":"Isolation fixture","version":"1.0"}"#
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        let fixture = try await WKWebExtension(resourceBaseURL: folder)
        let context = WKWebExtensionContext(for: fixture)
        let url = URL(string: "https://private.invalid/path")!
        let page = PageSession(itemID: UUID(), url: url, title: "Test", isPrivate: true, controller: manager.tabs)
        page.detachedProfile = .createEphemeral()
        let tab = ExtensionTabAdapter(itemID: page.itemID, browserManager: manager, manager: .shared, detachedPage: page)
        let state = BrowserWindowState()
        state.isIncognito = true
        let window = ExtensionWindowAdapter(window: state, browserManager: manager, manager: .shared)
        context.hasAccessToPrivateData = true
        precondition(tab.url(for: context) == url && tab.shouldGrantPermissionsOnUserGesture(for: context))
        context.hasAccessToPrivateData = false
        precondition(tab.url(for: context) == nil && tab.title(for: context) == nil)
        precondition(!tab.shouldGrantPermissionsOnUserGesture(for: context))
        precondition(window.tabs(for: context).isEmpty && window.screenFrame(for: context) == .zero)
        var denied = 0
        tab.activate(for: context) { if $0 != nil { denied += 1 } }
        tab.setMuted(true, for: context) { if $0 != nil { denied += 1 } }
        tab.close(for: context) { if $0 != nil { denied += 1 } }
        precondition(denied == 3)
        context.hasAccessToPrivateData = true
        page.isQuiet = true
        precondition(tab.url(for: context) == nil && !tab.shouldGrantPermissionsOnUserGesture(for: context))
        print("PASS extension adapter private access, revocation and quiet pages")
    }

    static func browserControl(manager: BrowserManager, settings: NookSettingsService) async throws {
        precondition(!settings.browserControlServerEnabled)
        let server = DevMCPServer.shared
        let port = DevMCPServer.port
        guard case let .hostPort(.ipv4(address), boundPort)? = DevMCPServer.localParameters().requiredLocalEndpoint else {
            fatalError("Missing IPv4 binding")
        }
        precondition(address == .loopback && boundPort == port && port.rawValue != 47823)
        let file = DevMCPServer.tokenFile
        precondition(file.deletingLastPathComponent().lastPathComponent == Bundle.main.bundleIdentifier)
        let status = AlborBrowserControlStatus.shared
        server.configure(browserManager: manager, enabled: false)
        precondition(!status.running && !FileManager.default.fileExists(atPath: file.path))
        defer { server.stop() }
        precondition(DevMCPServer.localParameters().allowLocalEndpointReuse)
        var previous: String?
        var stopped: ContinuousClock.Instant?
        for _ in 0..<2 {
            server.applyEnabledSetting(true)
            for _ in 0..<100 where !status.running { try await Task.sleep(nanoseconds: 30_000_000) }
            precondition(status.running && !status.failed)
            if let stopped {
                let elapsed = stopped.duration(to: .now)
                precondition(elapsed < .seconds(5))
                print("PASS loopback restart reached ready in", elapsed)
            }
            let token = try String(contentsOf: file, encoding: .utf8)
            precondition(!token.isEmpty && token != previous)
            previous = token
            let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
            precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
            var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port.rawValue)/mcp")!)
            request.httpMethod = "DELETE"
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            let client = URLSession(configuration: .ephemeral)
            defer { client.invalidateAndCancel() }
            let (_, response) = try await client.data(for: request)
            precondition((response as? HTTPURLResponse)?.statusCode == 200)
            stopped = .now
            server.applyEnabledSetting(false)
            precondition(!status.running && !FileManager.default.fileExists(atPath: file.path))
        }
        // A directory in place of the token file forces a startup failure.
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        server.applyEnabledSetting(true)
        precondition(status.failed && !status.running)
        server.applyEnabledSetting(false)
        precondition(!status.failed)
        try FileManager.default.removeItem(at: file)
        let testFile = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var access = try AlborControlAccess(file: testFile, port: 47823)
        defer { try? access.invalidate() }
        let token = try String(contentsOf: testFile, encoding: .utf8)
        let now = ContinuousClock.now
        func check(_ fields: String, seconds: Int = 0) -> Int? {
            let buffer = Data("GET /mcp HTTP/1.1\r\n\(fields)\r\n\r\n".utf8)
            let req = AlborControlRequest(buffer)!
            return access.rejection(headers: req.headers, now: now.advanced(by: .seconds(seconds)))
        }
        let auth = "Authorization: Bearer " + token
        let good = "Host: localhost:47823\r\n" + auth
        precondition(check(good) == nil && check("Host: 127.0.0.1:47823\r\n" + auth) == nil)
        precondition(check(auth) == 403)
        for host in ["other.invalid:47823", "localhost:443", "127.0.0.1", "[::1]:47823"] {
            precondition(check("Host: " + host + "\r\n" + auth) == 403)
        }
        for origin in ["", "null", "http://localhost", "https://example.invalid"] {
            precondition(check(good + "\r\nOrIgIn: " + origin) == 403)
        }
        precondition(check(good + "\r\nHost: localhost:47823") == 403)
        for _ in 0..<10 { precondition(check(good + "x") == 401) }
        precondition(check(good, seconds: 59) == 429)
        precondition(check(good, seconds: 60) == nil)
        print("PASS loopback, Host and Origin policy, CryptoKit auth, token rotation, file removal and rate limit")
    }

    static func webCryptoKeys() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("key")
        let fixture = Data(repeating: 0x37, count: 16)
        func existing(_ path: URL) -> Data? {
            AlborWebCryptoKey.loadOrCreate(at: path) { fatalError("must not replace existing key") }
        }
        precondition(AlborWebCryptoKey.loadOrCreate(at: file, candidate: { nil }) == nil)
        precondition(!fm.fileExists(atPath: file.path))
        precondition(AlborWebCryptoKey.loadOrCreate(at: file, candidate: { fixture }) == fixture)
        precondition(existing(file) == fixture)
        let alias = root.appendingPathComponent("link")
        try fm.createSymbolicLink(at: alias, withDestinationURL: file)
        precondition(existing(alias) == nil)
        try fm.removeItem(at: alias)
        try fm.linkItem(at: file, to: alias)
        precondition(existing(file) == nil)
        try fm.removeItem(at: alias)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        precondition(existing(file) == nil)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try Data([1]).write(to: file)
        precondition(existing(file) == nil)
        let unchanged = try Data(contentsOf: file)
        precondition(unchanged == Data([1]))
        let race = root.appendingPathComponent("concurrent")
        let loser = AlborWebCryptoKey.loadOrCreate(at: race) {
            precondition(AlborWebCryptoKey.loadOrCreate(at: race, candidate: { fixture }) == fixture)
            return Data(repeating: 0x53, count: 16)
        }
        precondition(loser == nil && existing(race) == fixture)
        let a = WKWebsiteDataStore.nonPersistent()
        let b = WKWebsiteDataStore.nonPersistent()
        let first = AlborWebCryptoKey.masterKey(for: a)
        let second = AlborWebCryptoKey.masterKey(for: b)
        precondition(first?.count == 16 && second?.count == 16 && first != second)
        precondition(AlborWebCryptoKey.masterKey(for: a) == first)
        print("PASS WebCrypto key persistence, no replacement, link and mode rejection, private stores")
    }

    @MainActor final class FocusReceiver: NSObject, WKScriptMessageHandler {
        var token: String?
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], body["kind"] as? String == "focus" else { return }
            token = body["token"] as? String
        }
    }

    static func strictReload(tabs: TabsController) async throws {
        let space = UUID(), other = UUID()
        let html = """
        <!doctype html><title>Protection test</title>
        <input id="field"><iframe srcdoc="<textarea></textarea>"></iframe>
        <script>window.loadID = Math.random().toString();</script>
        """
        let fixture = URL(string: "data:text/html;base64," + Data(html.utf8).base64EncodedString())!

        let page = PageSession(itemID: UUID(), url: fixture, title: "", isPrivate: true, controller: tabs)
        let outside = PageSession(itemID: UUID(), url: fixture, title: "", isPrivate: true, controller: tabs)
        page.inheritedProtectionSpace = space
        page.detachedProfile = .createEphemeral()
        outside.inheritedProtectionSpace = other
        func make(_ session: PageSession) -> WKWebView {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 440, height: 280), configuration: config)
            view.navigationDelegate = session
            session.configure(view)
            view.load(URLRequest(url: fixture))
            return view
        }
        let clean = make(page), edited = make(page), child = make(page), untouched = make(outside)
        let popupConfig = WKWebViewConfiguration()
        popupConfig.websiteDataStore = .nonPersistent()
        guard let popup = tabs.openDetachedPopup(configuration: popupConfig, url: fixture, opener: page),
              let popupView = popup.webView else { fatalError("Missing popup") }
        precondition(popup.protectionSpace == space)
        popupView.load(URLRequest(url: fixture))
        let views = [clean, edited, child, untouched, popupView]
        defer {
            for view in views { (view.navigationDelegate as? PageSession)?.cleanupClone(view) }
            AlborNavigationPolicy.setStrict(false, for: space)
        }
        func loaded(_ view: WKWebView, replacing old: String? = nil, line: Int = #line) async throws -> String {
            for _ in 0..<160 {
                try await Task.sleep(nanoseconds: 50_000_000)
                if !view.isLoading, let id = try? await view.evaluateJavaScript("window.loadID") as? String,
                   id != old { return id }
            }
            let state = try? await view.evaluateJavaScript("JSON.stringify([document.readyState,document.title,window.loadID])")
            fatalError("Timed out at line \(line), loading \(view.isLoading), \(String(describing: state)), replacement \(old != nil)")
        }
        let before = try await loaded(clean)
        let typed = try await loaded(edited)
        let embedded = try await loaded(child)
        let otherID = try await loaded(untouched)
        let popupID = try await loaded(popupView)
        let invisible = try await clean.evaluateJavaScript("typeof window.webkit?.messageHandlers?.alborEditedField")
        precondition(invisible as? String == "undefined")
        let manual = try await edited.evaluateJavaScript("""
            document.getElementById('field').focus();
            document.execCommand('insertText', false, 'test')
            """)
        precondition(manual as? Bool == true)
        let frameEdit = try await child.evaluateJavaScript("""
            const editor = document.querySelector('iframe').contentDocument;
            editor.querySelector('textarea').focus();
            editor.execCommand('insertText', false, 'test')
            """)
        precondition(frameEdit as? Bool == true)
        try await Task.sleep(nanoseconds: 250_000_000)
        AlborNavigationPolicy.setStrict(true, for: space)
        if WKWebpagePreferences().isLockdownModeEnabled {
            precondition(!AlborStrictReload.shared.needsReload(edited))
            return
        }
        let after = try await loaded(clean, replacing: before)
        let popupAfter = try await loaded(popupView, replacing: popupID)
        for view in [clean, popupView] {
            let strict = try await view.evaluateJavaScript("""
                typeof WebAssembly === 'undefined' && !document.createElement('canvas').getContext('webgl')
                """)
            precondition(strict as? Bool == true)
        }
        for (view, id) in [(edited, typed), (child, embedded), (untouched, otherID)] {
            let kept = try await loaded(view)
            precondition(kept == id && AlborStrictReload.shared.needsReload(view) == (view !== untouched))
        }
        AlborNavigationPolicy.setStrict(false, for: space)
        _ = try await loaded(clean, replacing: after)
        _ = try await loaded(popupView, replacing: popupAfter)
        let restored = try await popupView.evaluateJavaScript("typeof WebAssembly === 'object'")
        precondition(restored as? Bool == true)
        precondition(!AlborStrictReload.shared.needsReload(edited) && !AlborStrictReload.shared.needsReload(child))
        let preserved = try await edited.evaluateJavaScript("document.getElementById('field').value === 'test'")
        precondition(preserved as? Bool == true)
        print("PASS strict reload, popup, detached views, independent edits, embedded editors and space isolation")
    }

    static func isolatedForm() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let receiver = FocusReceiver()
        let world = AlborFormsBridge.world
        let controller = config.userContentController
        controller.add(receiver, contentWorld: world, name: "alborForms")
        controller.addUserScript(WKUserScript(source: AlborFormsBridge.script, injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: true, in: world))
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 300), configuration: config)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        view.loadHTMLString("""
            <title>Form fixture</title><form action="/signin">
            <input id="user" autocomplete="username"><input id="pass" type="password"></form>
            """, baseURL: URL(string: "https://login.invalid/")!)
        for _ in 0..<100 {
            try await Task.sleep(nanoseconds: 50_000_000)
            if !view.isLoading && view.title == "Form fixture" { break }
        }
        let hidden = try await view.evaluateJavaScript("typeof window.__alborFill === 'undefined'")
        precondition(hidden as? Bool == true)
        _ = try await view.evaluateJavaScript("document.getElementById('user').focus()")
        for _ in 0..<60 where receiver.token == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        guard let token = receiver.token else { throw CocoaError(.coderValueNotFound) }
        func fill(_ value: String) async throws -> Bool {
            let result = try await view.callAsyncJavaScript("return window.__alborFill('test','synthetic',token)",
                arguments: ["token": value], in: nil, contentWorld: world)
            return result as? Bool == true
        }
        let stale = try await fill("old")
        _ = try await view.evaluateJavaScript("document.forms[0].action='https://other.invalid/'")
        let foreign = try await fill(token)
        _ = try await view.evaluateJavaScript("document.forms[0].action='/signin'")
        let allowed = try await fill(token)
        let replay = try await fill(token)
        let value = try await view.evaluateJavaScript("document.getElementById('pass').value")
        precondition(!stale && !foreign && allowed && !replay && value as? String == "synthetic")
        print("PASS isolated WebKit form, stale focus, external form action, successful fill and replay rejection")
    }

    static func formAndFilePolicy() throws {
        for value in ["https://www.example.invalid/path", "https://WWW.example.invalid:443/"] {
            precondition(AlborPasswordStore.secureHost(URL(string: value)) == "www.example.invalid")
        }
        for value in ["http://example.invalid", "https://name@example.invalid", "https://example.invalid:8443", "file:///test"] {
            precondition(AlborPasswordStore.secureHost(URL(string: value)) == nil)
        }
        precondition(AlborPasswordStore.site("www.example.invalid") != AlborPasswordStore.site("example.invalid"))
        let old = AlborLogin(host: "example.invalid", account: "fixture", modified: nil)
        precondition(!old.exactOrigin)
        let controller = WKUserContentController()
        AlborFormsBridge.install(on: controller)
        precondition(controller.userScripts.count == 1 && controller.userScripts[0].isForMainFrameOnly)
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let doc = folder.appendingPathComponent("document.html")
        let alias = folder.appendingPathComponent("alias.html")
        try Data("<p>Test</p>".utf8).write(to: doc)
        try fm.createSymbolicLink(at: alias, withDestinationURL: doc)
        precondition(PageSession.localDocument(doc) == doc)
        precondition(PageSession.localDocument(alias) == nil)
        precondition(PageSession.localDocument(folder) == nil)
        print("PASS exact login scope, isolated main frame script, single file and symlink rejection")
    }

    static func downloadSafety() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let file = folder.appendingPathComponent("sample.txt")
        let alias = folder.appendingPathComponent("alias")
        precondition(!DownloadManager.setQuarantineAttribute(on: folder))
        precondition(!DownloadManager.setQuarantineAttribute(on: file))
        try Data("fixture".utf8).write(to: file)
        try fm.createSymbolicLink(at: alias, withDestinationURL: file)
        precondition(!DownloadManager.setQuarantineAttribute(on: alias))
        precondition(getxattr(file.path, "com.apple.quarantine", nil, 0, 0, 0) < 0)
        precondition(DownloadManager.setQuarantineAttribute(on: file))
        let moved = folder.appendingPathComponent("moved.txt")
        try fm.moveItem(at: file, to: moved)
        precondition(getxattr(moved.path, "com.apple.quarantine", nil, 0, 0, 0) > 0)
        let site = URL(string: "https://media.invalid/photo")!
        precondition(DownloadManager.sameMediaOrigin(site, URL(string: "https://media.invalid:443/other")))
        for other in ["http://media.invalid", "https://media.invalid:8080", "https://cdn.media.invalid"] {
            precondition(!DownloadManager.sameMediaOrigin(site, URL(string: other)))
        }
        for address in ["https://account.invalid@site.invalid", "http://name:pass@site.invalid"] {
            precondition(PageSession.hasEmbeddedWebCredentials(URL(string: address)!))
        }
        for address in ["https://site.invalid/@name", "https://site.invalid/?q=name@host", "mailto:a@site.invalid"] {
            precondition(!PageSession.hasEmbeddedWebCredentials(URL(string: address)!))
        }
        print("PASS quarantine readback, file move, symlink rejection, media origin and URL credentials")
    }

    static func permissions(settings: NookSettingsService, tabs: TabsController) {
        let host = "meet.invalid"
        let url = URL(string: "https://meet.invalid/")!
        let previous = settings.sitePermissions
        defer { settings.sitePermissions = previous }
        settings.sitePermissions.update(host) { $0.policies[.camera] = .allow }
        precondition(settings.permission(.camera, for: host) == .ask)
        settings.setPermission(.camera, to: .allow, for: host)
        precondition(settings.permission(.camera, for: "www.meet.invalid") == .ask)
        let base = WKWebViewConfiguration()
        base.preferences.isFraudulentWebsiteWarningEnabled = false
        let config = BrowserConfiguration.shared.webViewConfiguration(for: .createEphemeral(), base: base)
        precondition(config.preferences.isFraudulentWebsiteWarningEnabled)
        for isPrivate in [false, true] {
            let session = PageSession(itemID: UUID(), url: url, title: "", isPrivate: isPrivate, controller: tabs)
            let view = WKWebView(frame: .zero, configuration: config)
            session.installPopupWebView(view)
            let selector = NSSelectorFromString("webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:")
            precondition(view.uiDelegate === session && session.responds(to: selector))
            func decision(_ type: WKMediaCaptureType, frame: Bool = true, port: Int = 0,
                          address: String = "https://meet.invalid/") -> WKPermissionDecision {
                session.captureDecision(type, host: host, scheme: "https", port: port,
                                        mainFrame: frame, page: URL(string: address))
            }
            settings.setPermission(.microphone, to: .ask, for: host)
            precondition(decision(.camera) == (isPrivate ? .prompt : .grant))
            precondition(decision(.cameraAndMicrophone) == .prompt)
            precondition(decision(.camera, frame: false) == .deny)
            precondition(decision(.camera, address: "https://other.invalid") == .deny)
            precondition(decision(.camera, address: "http://meet.invalid") == .deny)
            precondition(decision(.camera, port: 8443, address: "https://meet.invalid:8443") == .prompt)
            settings.setPermission(.microphone, to: .block, for: host)
            precondition(decision(.cameraAndMicrophone) == .deny)
            settings.setPermission(.microphone, to: .allow, for: host)
            precondition(decision(.cameraAndMicrophone) == (isPrivate ? .prompt : .grant))
            var answers = [Bool]()
            session.allowDownload(clicked: true, in: view) { answers.append($0) }
            session.downloadDecisionsWaiting.append { answers.append($0) }
            session.clickedRequestURLs = [url]
            session.moreDownloadsAllowed = true
            let old = session.downloadPageID
            session.resetDownloadPermissions()
            precondition(session.downloadPageID != old && session.moreDownloadsAllowed == nil)
            precondition(session.clickedRequestURLs.isEmpty && answers == [true, false])
            session.isQuiet = true
            precondition(decision(.camera) == .deny)
            session.allowDownload(clicked: true, in: view) { answers.append($0) }
            precondition(answers == [true, false, false])
        }
        settings.setPermission(.camera, to: .ask, for: host)
        precondition(settings.permission(.camera, for: host) == .ask)
        print("PASS capture callback, exact grants, private prompts, automatic download reset and fraud warnings")
    }

    static func verifyAuthentication() async {
        let unavailable = await AlborFormsState.verifyOwner(available: false) { fatalError("unexpected prompt") }
        let cancelled = await AlborFormsState.verifyOwner(available: true) { throw CancellationError() }
        let error = await AlborFormsState.verifyOwner(available: true) { throw CocoaError(.fileReadUnknown) }
        let failed = await AlborFormsState.verifyOwner(available: true) { false }
        let success = await AlborFormsState.verifyOwner(available: true) { true }
        precondition(!unavailable && !cancelled && !error && !failed && success)
        print("PASS authentication unavailable, cancelled, error, denied and successful")
    }

    static func syncSettings(tabs: TabsController) throws {
        let defaults = UserDefaults.standard
        let folder = TabsController.defaultDirectory.appendingPathComponent("sync")
        precondition(AlborFolderSync.allowedSettings.count == 38, "Review changes to the sync allowlist")
        let safe = AlborPrefs.Key.showNotesButton
        let local = [AlborPrefs.Key.touchIDBeforeFilling, AlborPrefs.Key.fillSignIns,
                     "albor.storageAccess.files.invalid|class.invalid", "albor.storageAccess.v2.default",
                     "albor.futureSetting", "settings.warnBeforeHTTP", "settings.developerMode",
                     "settings.browserControlServer", "settings.sitePermissions", "settings.certificateExceptions",
                     "settings.extensions", "settings.camera", "settings.microphone", "settings.notifications"]
        for key in local + [safe] { defaults.set(true, forKey: key) }
        defaults.set(folder.path, forKey: AlborFolderSync.Key.folder)
        defaults.set(true, forKey: AlborFolderSync.Key.enabled)
        defer { defaults.removeObject(forKey: AlborFolderSync.Key.enabled) }
        let sync = AlborFolderSync.shared
        var fixtureKey: AlborSyncSeal?
        sync.vault = AlborSyncVault(load: { id in
            guard let fixtureKey, fixtureKey.identifier == id else { throw AlborSyncSeal.Failure.locked }
            return fixtureKey
        }, save: { fixtureKey = $0 })
        let id = UUID().uuidString
        defaults.set(id, forKey: AlborFolderSync.Key.deviceID)
        sync.start(tabs: tabs)
        precondition(fixtureKey == nil && AlborKeychainGate.isHeld)
        AlborKeychainGate.isHeld = false
        defer { AlborKeychainGate.isHeld = true }
        sync.syncNow()
        guard let key = fixtureKey else { fatalError("Missing test key") }
        let wrapper = try Data(contentsOf: folder.appendingPathComponent("Albor.key-v2"))
        let joined = try AlborSyncSeal.join(wrapper, code: key.displayCode)
        precondition(joined.identifier == key.identifier && key.code.count == 24)
        precondition((try? AlborSyncSeal.join(wrapper, code: AlborSyncSeal.generate().code)) == nil)
        var damaged = wrapper
        damaged[10] ^= 1
        precondition((try? AlborSyncSeal.join(damaged, code: key.code)) == nil)
        let url = folder.appendingPathComponent(id + ".v2.albor-sync")
        let bytes = try Data(contentsOf: url)
        let (plain, n) = try joined.open(bytes, mac: id, after: 0)
        precondition((try? joined.open(bytes, mac: id, after: n).1) == n)
        precondition((try? joined.open(bytes, mac: id, after: n + 1)) == nil)
        precondition((try? joined.open(bytes, mac: UUID().uuidString, after: 0)) == nil)
        precondition((try? joined.open(bytes, mac: id, after: 0, kind: "settings")) == nil)
        for offset in [0, 5, 15, bytes.count - 1] {
            var changed = bytes
            changed[offset] ^= 1
            precondition((try? key.open(changed, mac: id, after: 0)) == nil)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var file = try decoder.decode(AlborFolderSync.SyncFile.self, from: plain)
        precondition(file.settings[safe] != nil && local.allSatisfy { file.settings[$0] == nil })
        let off = try PropertyListSerialization.data(fromPropertyList: false, format: .binary, options: 0)
        let badType = try PropertyListSerialization.data(fromPropertyList: "true", format: .binary, options: 0)
        for key in local + [safe] { file.settings[key] = .init(value: off, changedAt: Date().addingTimeInterval(60)) }
        file.settings[AlborPrefs.Key.showLoadingLine] = .init(value: badType, changedAt: Date())
        file.device = UUID().uuidString
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let peer = file.device
        let legacy = folder.appendingPathComponent(peer + ".albor-sync")
        let remote = folder.appendingPathComponent(peer + ".v2.albor-sync")
        let oldBytes = try encoder.encode(file)
        try oldBytes.write(to: legacy)
        sync.syncNow()
        precondition(sync.oldFiles && defaults.bool(forKey: safe))
        try key.seal(oldBytes, mac: peer, counter: 2).write(to: remote)
        sync.syncNow()
        precondition(sync.problem == nil && !defaults.bool(forKey: safe))
        defaults.set(true, forKey: safe)
        sync.resetSession(choosing: false)
        sync.syncNow()
        precondition(defaults.bool(forKey: safe) && sync.otherMacs == 1)
        file.settings[safe] = .init(value: off, changedAt: Date().addingTimeInterval(3600))
        try key.seal(encoder.encode(file), mac: peer, counter: 1).write(to: remote)
        sync.syncNow()
        precondition(defaults.bool(forKey: safe) && sync.otherMacs == 0)

        // A second v1 installation has only its own plaintext and no local key yet.
        let second = UUID().uuidString
        defaults.set(second, forKey: AlborFolderSync.Key.deviceID)
        defaults.removeObject(forKey: AlborFolderSync.Key.identity)
        file.device = second
        let own = folder.appendingPathComponent(second + ".albor-sync")
        let sealed = folder.appendingPathComponent(second + ".v2.albor-sync")
        try encoder.encode(file).write(to: own)
        sync.resetSession(choosing: false)
        sync.syncNow()
        precondition(sync.needsCode && !sync.ready)
        sync.connect(code: "wrong")
        precondition(!sync.ready)
        try FileManager.default.createDirectory(at: sealed, withIntermediateDirectories: false)
        sync.connect(code: key.displayCode)
        precondition(sync.problem != nil && FileManager.default.fileExists(atPath: own.path))
        try FileManager.default.removeItem(at: sealed)
        sync.syncNow()
        let preserved = try Data(contentsOf: legacy)
        precondition(sync.ready && preserved == oldBytes && !FileManager.default.fileExists(atPath: own.path))
        precondition(defaults.bool(forKey: safe))
        let migrated = try key.open(Data(contentsOf: sealed), mac: second, after: 0)
        let snapshot = try decoder.decode(AlborFolderSync.SyncFile.self, from: migrated.0)
        precondition(snapshot.settings[safe]?.value != off)
        print("PASS authenticated sync, paired keys, failed write, migration, tampering, identity and replay")
        precondition(local.allSatisfy { defaults.bool(forKey: $0) })
        precondition(!(defaults.object(forKey: AlborPrefs.Key.showLoadingLine) is String))
        precondition(!AlborFolderSync.accepts(1, for: safe) && !AlborFolderSync.accepts(5000, for: AlborPrefs.Key.addressWidth))
        print("PASS sync export, restricted import, type checks and safe preference propagation")
    }

    static func storage() async {
        let a = NookWeb.Profile(), b = NookWeb.Profile()
        let p = NookWeb.Profile.createEphemeral(), q = NookWeb.Profile.createEphemeral()
        let defaults = UserDefaults.standard
        let legacy = "albor.storageAccess.files.invalid|class.invalid"
        defaults.set(true, forKey: legacy)
        func answer(_ profile: NookWeb.Profile) -> Bool? {
            AlborStorageAccess.remembered("files.invalid", under: "class.invalid", in: profile.dataStore)
        }
        precondition(answer(a) == nil)
        AlborStorageAccess.remember(true, "Files.invalid", under: "class.invalid", in: a.dataStore)
        precondition(answer(a) == true && answer(b) == nil && answer(p) == nil)
        precondition(AlborStorageAccess.remembered("class.invalid", under: "files.invalid", in: a.dataStore) == nil)
        AlborStorageAccess.remember(false, "files.invalid", under: "class.invalid", in: b.dataStore)
        let before = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("albor.storageAccess.") }
        AlborStorageAccess.remember(true, "files.invalid", under: "class.invalid", in: p.dataStore)
        precondition(answer(p) == true && answer(q) == nil && answer(b) == false)
        let after = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("albor.storageAccess.") }
        precondition(NSDictionary(dictionary: before).isEqual(to: after))
        await withCheckedContinuation { done in p.destroyEphemeralDataStore { done.resume() } }
        precondition(answer(p) == nil)
        await CacheManager.clearSiteData(host: "www.files.invalid", in: a.dataStore)
        precondition(answer(a) == nil && answer(b) == false)
        AlborStorageAccess.remember(true, "files.invalid", under: "class.invalid", in: a.dataStore)
        AlborStorageAccess.clear(in: a.dataStore, domain: "class.invalid")
        precondition(answer(a) == nil)
        await b.clearAllData()
        precondition(answer(b) == nil)
        AlborStorageAccess.remember(true, "files.invalid", under: "class.invalid", in: a.dataStore)
        AlborStorageAccess.clearAll()
        precondition(answer(a) == nil && defaults.object(forKey: legacy) == nil)
        print("PASS isolated stores, private lifetime, legacy decisions and data clearing")
    }

    static func browsing(settings: NookSettingsService, tabs: TabsController) {
        precondition(settings.warnBeforeHTTP && !settings.developerModeEnabled)
        for isPrivate in [false, true] {
            let url = URL(string: "http://example.invalid/")!
            let session = PageSession(itemID: UUID(), url: url, title: "", isPrivate: isPrivate, controller: tabs)
            let config = BrowserConfiguration.shared.webViewConfiguration(for: .createEphemeral())
            let view = WKWebView(frame: .zero, configuration: config)
            session.configure(view)
            let preferences = WKWebpagePreferences()
            session.applyProtection(to: preferences, for: url)
            // Albor's own page asks, so WebKit must hand the failure over, never show its warning.
            precondition(preferences.preferredHTTPSNavigationPolicy == .errorOnFailure)
            session.applyProtection(to: preferences, for: URL(string: "https://example.invalid/")!)
            precondition(preferences.preferredHTTPSNavigationPolicy == .errorOnFailure)
            session.rememberUpgrade(URLRequest(url: url))
            session.loadError = PageLoadError(error: URLError(.cannotConnectToHost), attempted: URL(string: "https://example.invalid/")!)
            precondition(session.httpWarningHost == url.host)
            settings.warnBeforeHTTP = false
            precondition(session.httpWarningHost == nil)
            session.applyProtection(to: preferences, for: url)
            precondition(preferences.preferredHTTPSNavigationPolicy == .automaticFallbackToHTTP)
            settings.warnBeforeHTTP = true
            session.loadError = nil
            session.applyProtection(to: preferences, for: URL(string: "http://localhost/")!)
            precondition(preferences.preferredHTTPSNavigationPolicy == .userMediatedFallbackToHTTP)
            precondition(config.upgradeKnownHostsToHTTPS)
            precondition(!view.isInspectable && view.configuration.preferences.isFraudulentWebsiteWarningEnabled)
            tabs.setDeveloperMode(true)
            precondition(view.isInspectable)
            let popup = WKWebView(frame: .zero, configuration: config)
            AlborInspection.register(popup)
            precondition(popup.isInspectable)
            tabs.setDeveloperMode(false)
            precondition(!view.isInspectable && !popup.isInspectable)
        }
        let a = UUID(), b = UUID()
        let url = URL(string: "http://example.invalid/path")!
        let protected = PageSession(itemID: UUID(), url: url, title: "", isPrivate: false, controller: tabs)
        protected.inheritedProtectionSpace = a
        AlborNavigationPolicy.setStrict(true, for: a)
        UserDefaults.standard.set(true, forKey: AlborNavigationPolicy.httpsKey)
        let prefs = WKWebpagePreferences()
        protected.applyProtection(to: prefs, for: url)
        precondition(prefs.isLockdownModeEnabled && prefs.preferredHTTPSNavigationPolicy == .errorOnFailure)
        protected.inheritedProtectionSpace = b
        precondition(!protected.strictProtection)
        for host in ["localhost", "127.0.0.1", "printer.local", "10.1.1.2", "172.16.0.1", "172.31.0.1", "192.168.1.1"] {
            precondition(!AlborNavigationPolicy.needsHTTPS(URL(string: "http://" + host)!))
        }
        for host in ["172.15.0.1", "172.32.0.1", "10.1.2.3.invalid", "router.local.invalid"] {
            precondition(AlborNavigationPolicy.needsHTTPS(URL(string: "http://" + host)!))
        }
        protected.rememberUpgrade(URLRequest(url: URL(string: "https://example.invalid/")!), direct: true)
        precondition(protected.pendingHTTP?.scheme == "http")
        let untrusted = URLError(.serverCertificateUntrusted)
        let secure = URL(string: "https://example.invalid/")!
        protected.loadError = PageLoadError(error: untrusted, attempted: secure)
        precondition(protected.httpWarningHost == nil)
        var form = URLRequest(url: url)
        form.httpMethod = "POST"
        protected.rememberUpgrade(form)
        precondition(protected.pendingHTTP == nil)
        protected.rememberUpgrade(URLRequest(url: url))
        let upgraded = URL(string: "https://example.invalid/path")!
        protected.loadError = PageLoadError(error: untrusted, attempted: upgraded)
        precondition(protected.loadError?.kind == .certificate && protected.httpWarningHost == url.host)
        precondition(protected.pendingHTTP == url && AlborNavigationPolicy.needsHTTPS(url))
        protected.loadError = PageLoadError(error: untrusted, attempted: URL(string: "https://other.invalid/")!)
        precondition(protected.httpWarningHost == nil)
        protected.loadError = PageLoadError(error: URLError(.notConnectedToInternet), attempted: upgraded)
        precondition(protected.httpWarningHost == nil)
        print("PASS HTTPS certificate warning only for an explicit HTTP request to the same host")
        protected.loadError = PageLoadError(error: URLError(.cannotConnectToHost), attempted: url)
        precondition(protected.httpWarningHost == url.host)
        AlborNavigationPolicy.allow(url.host!)
        protected.applyProtection(to: prefs, for: url)
        precondition(prefs.preferredHTTPSNavigationPolicy == .keepAsRequested)
        precondition(AlborNavigationPolicy.needsHTTPS(URL(string: "http://other.example.invalid")!))
        UserDefaults.standard.removeObject(forKey: AlborNavigationPolicy.httpsKey)
        print("PASS HTTPS only, exact exceptions, private addresses and per-space WebKit preferences")
        let local = URL(string: "https://router.local:8443/")!
        let device = URLProtectionSpace(host: "router.local", port: 8443, protocol: "https",
                                        realm: nil, authenticationMethod: NSURLAuthenticationMethodServerTrust)
        precondition(AuthenticationManager.isLocalEndpoint(device, page: local))
        for other in ["https://router.local/", "https://other.local:8443/", "http://router.local:8443/"] {
            precondition(!AuthenticationManager.isLocalEndpoint(device, page: URL(string: other)))
        }
        let remote = URLProtectionSpace(host: "remote.invalid", port: 443, protocol: "https",
                                        realm: nil, authenticationMethod: NSURLAuthenticationMethodServerTrust)
        precondition(!AuthenticationManager.isLocalEndpoint(remote, page: URL(string: "https://remote.invalid/")))
        for value in ["http://[::1]/", "http://router.home.arpa/", "http://169.254.1.1/"] {
            precondition(PageSession.requiresLocalHTTPPrompt(URL(string: value)!))
        }
        precondition(!PageSession.requiresLocalHTTPPrompt(local))
        precondition(!PageSession.requiresLocalHTTPPrompt(URL(string: "http://example.invalid/")!))
        precondition(LocalNetworkHost.isLoopback("127.0.0.1") && LocalNetworkHost.isLoopback("localhost"))
        precondition(!LocalNetworkHost.isLoopback("192.168.1.1") && !LocalNetworkHost.isLoopback("router.local"))
        precondition(!LocalNetworkHost.isLoopback("localhost.example.invalid"))

        // Google / OAuth loopback callback binding: exact (host, port) only, GET only, never reserved ports.
        let googleAuth = URL(string: "https://accounts.google.com/o/oauth2/v2/auth?client_id=test&redirect_uri=http%3A%2F%2F127.0.0.1%3A54321%2Fcallback&response_type=code")!
        let oauthSession = PageSession(itemID: UUID(), url: googleAuth, title: "", isPrivate: false, controller: tabs)
        let exactCallback = URL(string: "http://127.0.0.1:54321/callback?code=abc&state=xyz")!
        let wrongPort = URL(string: "http://127.0.0.1:54322/callback?code=abc")!
        let wrongHost = URL(string: "http://localhost:54321/callback?code=abc")!
        let controlPort = URL(string: "http://127.0.0.1:47823/mcp")!
        precondition(oauthSession.shouldAllowLoopbackHTTPWithoutPrompt(exactCallback, method: "GET", navigationType: .other, currentURL: googleAuth))
        precondition(!oauthSession.shouldAllowLoopbackHTTPWithoutPrompt(exactCallback, method: "POST", navigationType: .formSubmitted, currentURL: googleAuth))
        precondition(!oauthSession.shouldAllowLoopbackHTTPWithoutPrompt(wrongPort, method: "GET", navigationType: .other, currentURL: googleAuth))
        precondition(!oauthSession.shouldAllowLoopbackHTTPWithoutPrompt(wrongHost, method: "GET", navigationType: .other, currentURL: googleAuth))
        precondition(!oauthSession.shouldAllowLoopbackHTTPWithoutPrompt(controlPort, method: "GET", navigationType: .other, currentURL: googleAuth))
        // Wrapped continue= URL from Google Sign-In also binds the callback.
        let wrappedAuth = URL(string: "https://accounts.google.com/v3/signin/identifier?continue=https%3A%2F%2Faccounts.google.com%2Fsignin%2Foauth%2Fconsent%3Fredirect_uri%3Dhttp%253A%252F%252Flocalhost%253A8085%252F%26client_id%3Dabc")!
        let wrappedSession = PageSession(itemID: UUID(), url: wrappedAuth, title: "", isPrivate: false, controller: tabs)
        precondition(wrappedSession.shouldAllowLoopbackHTTPWithoutPrompt(URL(string: "http://localhost:8085/?code=ok")!, method: "GET", navigationType: .other, currentURL: wrappedAuth))
        // Non-OAuth or spoofed http:// auth URLs never bind a loopback callback, and leaving OAuth clears it.
        let spoofedHTTP = URL(string: "http://accounts.google.com/o/oauth2/v2/auth?redirect_uri=http%3A%2F%2F127.0.0.1%3A54321%2F")!
        let nonOAuth = URL(string: "https://evil.invalid/?redirect_uri=http%3A%2F%2F127.0.0.1%3A54321%2F")!
        let spoofedProviderPath = URL(string: "https://evil.invalid/oauth2/authorize?client_id=1&response_type=code&redirect_uri=http%3A%2F%2F127.0.0.1%3A54321%2F")!
        precondition(PageSession.oauthLoopbackTarget(from: spoofedHTTP) == nil)
        precondition(PageSession.oauthLoopbackTarget(from: nonOAuth) == nil)
        precondition(PageSession.oauthLoopbackTarget(from: spoofedProviderPath) == nil)
        let reservedAuth = URL(string: "https://accounts.google.com/o/oauth2/v2/auth?redirect_uri=http%3A%2F%2F127.0.0.1%3A47823%2Fmcp")!
        precondition(PageSession.oauthLoopbackTarget(from: reservedAuth) == nil)
        oauthSession.updateLoopbackStateOnCommit(URL(string: "https://unrelated.invalid/page")!)
        precondition(!oauthSession.shouldAllowLoopbackHTTPWithoutPrompt(exactCallback, method: "GET", navigationType: .other, currentURL: URL(string: "https://unrelated.invalid/page")!))
        // Agent pages never silently hit loopback; direct browser load & same-origin loopback work.
        let agentSession = PageSession(itemID: UUID(), url: googleAuth, title: "", isPrivate: false, controller: tabs)
        agentSession.isQuiet = true
        precondition(agentSession.isAgentPage)
        precondition(!agentSession.shouldAllowLoopbackHTTPWithoutPrompt(exactCallback, method: "GET", navigationType: .other, currentURL: googleAuth))
        let devSession = PageSession(itemID: UUID(), url: URL(string: "about:blank")!, title: "", isPrivate: false, controller: tabs)
        devSession.updateLoopbackStateForDirectLoad(URL(string: "http://localhost:3000")!)
        precondition(devSession.shouldAllowLoopbackHTTPWithoutPrompt(URL(string: "http://localhost:3000/")!, method: "GET", navigationType: .other, currentURL: nil))
        precondition(!devSession.shouldAllowLoopbackHTTPWithoutPrompt(URL(string: "http://192.168.1.10/")!, method: "GET", navigationType: .other, currentURL: nil))
        print("PASS loopback OAuth callback binding, control-port guard, and LAN prompt isolation")
        let session = PageSession(itemID: UUID(), url: local, title: "", isPrivate: false, controller: tabs)
        let view = WKWebView(frame: .zero, configuration: BrowserConfiguration.shared.webViewConfiguration(for: .createEphemeral()))
        view.navigationDelegate = session
        precondition(session.canCompleteHandoff(from: view.url, in: view))
        precondition(!session.canCompleteHandoff(from: local, in: view))
        view.navigationDelegate = nil
        precondition(!session.canCompleteHandoff(from: view.url, in: view))
        view.navigationDelegate = session
        session.isQuiet = true
        precondition(!session.canCompleteHandoff(from: view.url, in: view))
        let preferences = WKWebpagePreferences()
        for warn in [false, true] {
            settings.warnBeforeHTTP = warn
            session.applyProtection(to: preferences, for: local)
            precondition(preferences.preferredHTTPSNavigationPolicy == .errorOnFailure)
        }
        print("PASS local endpoint scope, private addresses, stale handoffs and automated HTTPS policy")
        settings.warnBeforeHTTP = false
        precondition(!NookSettingsService().warnBeforeHTTP)
        settings.warnBeforeHTTP = true
        print("PASS HTTP warning policy, fraud warnings and live Developer Mode transitions")
    }
}
