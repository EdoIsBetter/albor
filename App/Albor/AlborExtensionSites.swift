// Licensed under GPL-3.0. See LICENSE.
//
//  AlborExtensionSites.swift
//  Albor
//
//  Grants an extension its sites without overlaps. WebKit adds one copy of an extension's content
//  scripts per granted site pattern that covers a page, so "*.google.com" beside "docs.google.com"
//  ran every script twice on Google Docs (Revision History drew its bar twice).
//
//  `covers` and the first half of `fewest` are from Search, https://github.com/driceroland/Search
//  (Sources/Search/Extensions.swift), MIT License, Copyright (c) 2026 Office Commun:
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy of this software
//  and associated documentation files (the "Software"), to deal in the Software without
//  restriction, including without limitation the rights to use, copy, modify, merge, publish,
//  distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the
//  Software is furnished to do so, subject to the following conditions: The above copyright notice
//  and this permission notice shall be included in all copies or substantial portions of the
//  Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
//  INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR
//  PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR
//  ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
//  ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import WebKit

@MainActor
enum AlborExtensionSites {
    typealias Pattern = WKWebExtension.MatchPattern

    /// Grants `patterns` in as few, non-overlapping patterns as reach the same sites.
    static func grant(_ patterns: some Sequence<Pattern>, to context: WKWebExtensionContext) {
        for pattern in fewest(Array(patterns)) { context.setPermissionStatus(.grantedExplicitly, for: pattern) }
    }

    /// Keeps the sites of a running extension free of overlaps. Called with the new sites just
    /// before they are granted, so a narrower one goes first and an open page gets no extra copy.
    static func settle(_ context: WKWebExtensionContext, adding new: some Collection<Pattern> = []) {
        let held = Array(context.grantedPermissionMatchPatterns.keys)
        let target = fewest(held + Array(new))
        let wanted = Set(target.map(\.string))
        let extra = held.filter { !wanted.contains($0.string) }
        guard !extra.isEmpty else { return }
        for pattern in extra { context.setPermissionStatus(.unknown, for: pattern) }
        // Taking back example.com also takes back *.example.com: WebKit compares hosts without "*.".
        let left = Set(context.grantedPermissionMatchPatterns.keys.map(\.string))
        for pattern in target where !left.contains(pattern.string) {
            context.setPermissionStatus(.grantedExplicitly, for: pattern)
        }
    }

    /// One overlap is left alone: "https://*.example.com" beside "*://example.com". Neither covers
    /// the other, and only reaching more than the extension asked for would join them.
    static func fewest(_ patterns: [Pattern]) -> [Pattern] {
        let kept = uncovered(patterns)
        // WebKit ignores paths when it adds the copies, so two paths on one site still give two.
        // The wider host then takes the whole site, as Chrome reads any host permission. Never for
        // a pattern on every host.
        return uncovered(kept.map { pattern in
            guard isWeb(pattern), let host = pattern.host, host != "*", pattern.path != "/*",
                  let whole = make(pattern.scheme, host),
                  kept.contains(where: { other in
                      guard other.string != pattern.string, isWeb(other), let otherHost = other.host,
                            let otherWhole = make(other.scheme, otherHost) else { return false }
                      return covers(whole, otherWhole)
                  })
            else { return pattern }
            return whole
        })
    }

    private static func isWeb(_ pattern: Pattern) -> Bool {
        !pattern.matchesAllURLs && ["http", "https", "*"].contains(pattern.scheme?.lowercased() ?? "")
    }

    private static func make(_ scheme: String?, _ host: String) -> Pattern? {
        scheme.flatMap { try? Pattern(scheme: $0, host: host, path: "/*") }
    }

    /// Without repeats, and without any pattern another one fully covers.
    private static func uncovered(_ patterns: [Pattern]) -> [Pattern] {
        var seen = Set<String>()
        let unique = patterns.filter { seen.insert($0.string).inserted }
        return unique.filter { pattern in
            !unique.contains { other in
                other.string != pattern.string && covers(other, pattern)
                    && (!covers(pattern, other) || other.string < pattern.string)
            }
        }
    }

    /// Whether every address `inner` reaches, `outer` reaches too. WebKit's own `matches` is used
    /// for the path but not the host: it compares hosts without their "*.", so to it
    /// https://example.com/* covers https://*.example.com/*.
    static func covers(_ outer: Pattern, _ inner: Pattern) -> Bool {
        if outer.string == inner.string { return true }
        guard !inner.matchesAllURLs, let innerScheme = inner.scheme?.lowercased() else { return false }
        if outer.matchesAllURLs {
            return innerScheme == "http" || innerScheme == "https" || innerScheme == "*"
        }
        guard let scheme = outer.scheme?.lowercased(),
              scheme == innerScheme || (scheme == "*" && (innerScheme == "http" || innerScheme == "https")),
              let host = outer.host?.lowercased(), let other = inner.host?.lowercased()
        else { return false }
        let hostCovered: Bool
        if host == "*" {
            hostCovered = true
        } else if host.hasPrefix("*.") {
            let base = host.dropFirst(2)
            let under = other.hasPrefix("*.") ? other.dropFirst(2) : Substring(other)
            hostCovered = other != "*" && (under == base || under.hasSuffix("." + base))
        } else {
            hostCovered = other == host
        }
        return hostCovered && outer.matches(inner)
    }
}
