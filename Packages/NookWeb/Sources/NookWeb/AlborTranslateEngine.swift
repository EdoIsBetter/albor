// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTranslateEngine.swift
//  Nook
//
//  Runs Mozilla's Bergamot translator (MPL-2.0, WebAssembly) in a hidden web view that Albor
//  owns, so pages never see it. A custom scheme serves the engine from the app bundle and the
//  language models from Application Support. The web view is dropped after a while without use
//  to give its memory back.
//

import Foundation
import WebKit

@MainActor
final class AlborTranslateEngine {
    static let shared = AlborTranslateEngine()

    private static let scheme = "albor-translate"
    private static let idleSeconds = 180.0

    private var webView: WKWebView?
    private var starting: Task<WKWebView, Error>?
    private var loaded: Set<String> = []
    private var busy = 0
    private var idleTask: Task<Void, Never>?

    // MARK: - Use

    /// Loads the plan's models into the engine (a no-op when they already are).
    func load(_ plan: AlborTranslatePlan) async throws {
        let view = try await ensureView()
        beginUse()
        defer { endUse() }
        do {
            _ = try await view.callAsyncJavaScript(
                "await window.albor.load(id, steps)",
                arguments: ["id": plan.id, "steps": plan.engineSteps],
                in: nil, contentWorld: .page
            )
            loaded.insert(plan.id)
        } catch {
            throw AlborTranslateError.engineFailed(Self.describe(error))
        }
    }

    /// items: [{ id, text, html }]. Returns [id, translated] pairs.
    func translate(_ plan: AlborTranslatePlan, items: [[String: Any]]) async throws -> [[String]] {
        let view = try await ensureView()
        beginUse()
        defer { endUse() }
        do {
            let result = try await view.callAsyncJavaScript(
                "return await window.albor.translate(id, items)",
                arguments: ["id": plan.id, "items": items],
                in: nil, contentWorld: .page
            )
            guard let rows = result as? [[Any]] else { throw AlborTranslateError.engineFailed("unreadable answer") }
            return rows.compactMap { row in
                guard row.count == 2, let id = row[0] as? String, let text = row[1] as? String else { return nil }
                return [id, text]
            }
        } catch let error as AlborTranslateError {
            throw error
        } catch {
            throw AlborTranslateError.engineFailed(Self.describe(error))
        }
    }

    /// WebKit hides a script's own message in the error's user info.
    private static func describe(_ error: Error) -> String {
        let info = (error as NSError).userInfo
        let message = info["WKJavaScriptExceptionMessage"] as? String
        let line = info["WKJavaScriptExceptionLineNumber"].map { " (line \($0))" } ?? ""
        return message.map { $0 + line } ?? error.localizedDescription
    }

    // MARK: - The hidden page

    private func ensureView() async throws -> WKWebView {
        if let webView { return webView }
        if let starting { return try await starting.value }
        let task = Task<WKWebView, Error> {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            configuration.setURLSchemeHandler(AlborTranslateSchemeHandler(), forURLScheme: Self.scheme)
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
            #if DEBUG
            if #available(macOS 13.3, iOS 16.4, *) { view.isInspectable = true }
            #endif
            let loader = LoadWaiter()
            view.navigationDelegate = loader
            view.load(URLRequest(url: URL(string: "\(Self.scheme)://app/engine/engine.html")!))
            try await loader.finished()
            do {
                _ = try await view.callAsyncJavaScript("await window.albor.ready", arguments: [:], in: nil, contentWorld: .page)
            } catch {
                throw AlborTranslateError.engineFailed(Self.describe(error))
            }
            return view
        }
        starting = task
        defer { starting = nil }
        let view = try await task.value
        webView = view
        return view
    }

    private func beginUse() {
        busy += 1
        idleTask?.cancel()
        idleTask = nil
    }

    private func endUse() {
        busy -= 1
        guard busy == 0 else { return }
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.idleSeconds))
            guard !Task.isCancelled else { return }
            self?.shutDown()
        }
    }

    private func shutDown() {
        guard busy == 0 else { return }
        webView?.stopLoading()
        webView = nil
        loaded = []
    }
}

/// Resolves when the engine page has finished loading.
@MainActor
private final class LoadWaiter: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, Error>?
    private var result: Result<Void, Error>?

    func finished() async throws {
        if let result { return try result.get() }
        try await withCheckedThrowingContinuation { continuation = $0 }
    }

    private func complete(_ outcome: Result<Void, Error>) {
        guard result == nil else { return }
        result = outcome
        continuation?.resume(with: outcome)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { complete(.success(())) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { complete(.failure(error)) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { complete(.failure(error)) }
}

/// Serves `albor-translate://app/engine/…` from the bundle and `…/models/…` from Application Support.
@MainActor
private final class AlborTranslateSchemeHandler: NSObject, WKURLSchemeHandler {
    private var stopped: Set<ObjectIdentifier> = []

    private static var engineFolder: URL? {
        Bundle.module.resourceURL?.appendingPathComponent("Resources/bergamot", isDirectory: true)
    }

    private static func file(for url: URL) -> URL? {
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2, !parts.contains(".."), !parts.contains(".") else { return nil }
        let root: URL?
        switch parts[0] {
        case "engine": root = engineFolder
        case "models": root = AlborTranslateModels.modelsFolder
        default: root = nil
        }
        guard let root else { return nil }
        let file = parts.dropFirst().reduce(root) { $0.appendingPathComponent($1) }.standardizedFileURL
        return file.path.hasPrefix(root.standardizedFileURL.path + "/") ? file : nil
    }

    private static func mimeType(for url: URL) -> String {
        switch url.pathExtension {
        case "html": "text/html; charset=utf-8"
        case "js": "text/javascript; charset=utf-8"
        case "wasm": "application/wasm"
        default: "application/octet-stream"
        }
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let key = ObjectIdentifier(urlSchemeTask)
        guard let url = urlSchemeTask.request.url, let file = Self.file(for: url) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        Task {
            let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: file, options: .mappedIfSafe) }.value
            guard !self.stopped.remove(key).isSome else { return }
            guard let data else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                "Content-Type": Self.mimeType(for: file),
                "Content-Length": String(data.count),
                "Cache-Control": "no-store"
            ])!
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        stopped.insert(ObjectIdentifier(urlSchemeTask))
    }
}

private extension Optional {
    var isSome: Bool { self != nil }
}

/// DEBUG: breadcrumbs for the translation path, in the snapshot folder.
enum AlborTranslateTrace {
    static func note(_ text: @autoclosure () -> String) {
        #if DEBUG
        guard let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent("translate-trace.txt")
        let line = "\(Date().formatted(date: .omitted, time: .standard)) \(text())\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
        #endif
    }
}
