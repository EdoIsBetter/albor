// Licensed under GPL-3.0. See LICENSE.
//
//  AlborDocumentText.swift
//  Albor
//
//  The text of the Google document, spreadsheet or presentation in a tab, for every way an AI reads a page:
//  Docs draws it on a canvas, so the page itself holds only the menus. It is the document's own export,
//  asked natively with that tab's google.com cookies (the export redirects to googleusercontent.com, which
//  a fetch from inside the page is not allowed to follow). Nothing is stored, cached or logged.
//

import Foundation
import WebKit

@MainActor
enum AlborDocumentText {
    /// What a reader says beside the page's own words when the export is refused (downloads off, offline).
    static let unreadable = "The document's text couldn't be read; if you can take a screenshot, do that instead."
    private static let empty = "The document is empty."

    /// The words a reader of `webView`'s page takes: `page` (what the page holds) as it is, unless it is one of
    /// these documents. `most` cuts the document's text.
    static func words(_ webView: WKWebView, page: String, most: Int) async -> (text: String, cut: Bool) {
        guard let url = webView.url, AlborDocumentRules.export(url) != nil else { return (page, false) }
        guard let text = await read(webView) else { return (page.isEmpty ? unreadable : unreadable + "\n\n" + page, false) }
        if text.isEmpty { return (empty, false) }
        return text.count > most ? (String(text.prefix(most)) + "...", true) : (text, false)
    }

    /// The document's text, or nil when it can't be read or the tab moved on.
    static func read(_ webView: WKWebView, within seconds: Double = 10) async -> String? {
        guard let url = webView.url, let address = AlborDocumentRules.export(url) else { return nil }
        let store = webView.configuration.websiteDataStore
        let cookies = await store.httpCookieStore.allCookies()
        let agent = (try? await webView.evaluateJavaScript("navigator.userAgent")) as? String

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.proxyConfigurations = store.proxyConfigurations
        configuration.timeoutIntervalForRequest = seconds
        configuration.timeoutIntervalForResource = seconds
        let fetch = Fetch(cookies: cookies, agent: agent)
        let session = URLSession(configuration: configuration, delegate: fetch, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let data: Data? = await withCheckedContinuation { done in
            fetch.done = done
            session.dataTask(with: fetch.request(address)).resume()
        }
        // Another document opened meanwhile: these words aren't the page's.
        guard let data, webView.url.flatMap(AlborDocumentRules.export) == address else { return nil }
        return AlborDocumentRules.text(data)
    }

    /// One request: redirects only where the rules allow, each with its own host's cookies, the body capped.
    /// Its callbacks come one at a time on the session's own queue.
    private final class Fetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let cookies: [HTTPCookie]
        private let agent: String?
        private var body = Data()
        private var good = false
        var done: CheckedContinuation<Data?, Never>?

        init(cookies: [HTTPCookie], agent: String?) {
            self.cookies = cookies
            self.agent = agent
        }

        func request(_ url: URL) -> URLRequest {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
            request.httpShouldHandleCookies = false
            for (name, value) in HTTPCookie.requestHeaderFields(with: AlborDocumentRules.cookies(cookies, for: url)) {
                request.setValue(value, forHTTPHeaderField: name)
            }
            if let agent { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
            return request
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            guard let url = newRequest.url, AlborDocumentRules.mayFetch(url) else { return completionHandler(nil) }
            completionHandler(request(url))
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            let http = response as? HTTPURLResponse
            good = AlborDocumentRules.isExport(status: http?.statusCode ?? 0, type: http?.mimeType)
            completionHandler(good ? .allow : .cancel)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            body.append(data.prefix(AlborDocumentRules.mostBytes - body.count))
            if body.count >= AlborDocumentRules.mostBytes { dataTask.cancel() }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let whole = good && (error == nil || body.count >= AlborDocumentRules.mostBytes)
            done?.resume(returning: whole ? body : nil)
            done = nil
        }
    }
}
