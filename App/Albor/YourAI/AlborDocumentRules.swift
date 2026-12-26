// Licensed under GPL-3.0. See LICENSE.
//
//  AlborDocumentRules.swift
//  Albor
//
//  The parts of reading a Google document that need no page: its export address, where the request and
//  its redirects may go, which cookies go with it, and what counts as an answer. Foundation only, so it
//  can be checked on its own (scripts/albor/check-reading).
//

import Foundation

enum AlborDocumentRules {
    /// The most of an export that is read.
    static let mostBytes = 2_000_000

    /// The export of the document, spreadsheet or presentation open at `url`: the same account and, for a
    /// document, the same tab; for a spreadsheet, the sheet in the address (else the first). Nil for any other page.
    static func export(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == "docs.google.com",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var path = url.pathComponents.filter { $0 != "/" }
        var account: [String] = []
        if path.count > 3, path[1] == "u", !path[2].isEmpty, path[2].allSatisfy(\.isNumber) {
            account = ["u", path[2]]
            path.removeSubrange(1...2)
        }
        // "d/e/…" is a published copy.
        guard path.count >= 3, ["document", "spreadsheets", "presentation"].contains(path[0]), path[1] == "d",
              path[2] != "e", path[2].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              !["pub", "pubhtml", "preview", "embed"].contains(path.last ?? "") else { return nil }
        let items = parts.queryItems ?? []
        let fragment = URLComponents(string: "?" + (parts.fragment ?? ""))?.queryItems ?? []
        func value(_ name: String) -> String? {
            (fragment + items).first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        var tail = ["export"], query: [URLQueryItem] = []
        switch path[0] {
        case "document":
            query = [URLQueryItem(name: "format", value: "txt")]
            if let tab = value("tab") { query.append(URLQueryItem(name: "tab", value: tab)) }
        case "spreadsheets":
            query = [URLQueryItem(name: "format", value: "csv")]
            if let gid = value("gid"), gid.allSatisfy(\.isNumber) { query.append(URLQueryItem(name: "gid", value: gid)) }
        default:
            tail.append("txt")
        }
        for name in ["resourcekey", "authuser"] {
            if let kept = value(name) { query.append(URLQueryItem(name: name, value: kept)) }
        }
        var out = URLComponents()
        out.scheme = "https"
        out.host = "docs.google.com"
        out.path = "/" + ([path[0]] + account + ["d", path[2]] + tail).joined(separator: "/")
        out.queryItems = query
        return out.url
    }

    /// Where the request and its redirects may go: https, Google's own hosts, never a sign-in page.
    static func mayFetch(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), url.user == nil,
              url.port == nil || url.port == 443,
              ["google.com", "googleusercontent.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return false }
        let path = url.path.lowercased()
        return !host.hasPrefix("accounts.") && !path.contains("servicelogin") && !path.contains("/signin")
            && !AlborTypingRules.signsIn(url)
    }

    /// The tab's cookies that go with a request to `url`: google.com's own only, so none reach googleusercontent.com.
    static func cookies(_ all: [HTTPCookie], for url: URL, now: Date = Date()) -> [HTTPCookie] {
        func google(_ host: String) -> Bool { host == "google.com" || host.hasSuffix(".google.com") }
        guard mayFetch(url), let host = url.host?.lowercased(), google(host) else { return [] }
        let path = url.path.isEmpty ? "/" : url.path
        return all.filter { cookie in
            let domain = cookie.domain.lowercased()
            let base = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
            guard google(base), host == base || (domain.hasPrefix(".") && host.hasSuffix(domain)),
                  cookie.expiresDate.map({ $0 > now }) ?? true else { return false }
            let under = cookie.path
            return path == under || (path.hasPrefix(under) && (under.hasSuffix("/") || path.dropFirst(under.count).hasPrefix("/")))
        }
    }

    /// Whether the answer is the export: a sign-in or "you can't download this" page is HTML, not this.
    static func isExport(status: Int, type: String?) -> Bool {
        status == 200 && ["text/plain", "text/csv"].contains((type ?? "").lowercased())
    }

    /// The export's words, lines kept. A cut at `mostBytes` may split a character, so it never fails to decode.
    static func text(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\u{FEFF}", with: "").replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether what was typed shows in the export now: there more often than before, or, when the old
    /// text was replaced, there in a document that changed.
    static func typed(_ words: String, before: String, after: String, replaced: Bool) -> Bool {
        func flat(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let needle = flat(words), old = flat(before), new = flat(after)
        guard !needle.isEmpty, old != new, new.contains(needle) else { return false }
        return replaced || new.components(separatedBy: needle).count > old.components(separatedBy: needle).count
    }
}
