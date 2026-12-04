// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSiteSearchLearner.swift
//  Albor
//
//  Safari-style quick website search (docs/albor/bookmarks-spec.md): when you search on a site
//  (a results page whose address carries your words, e.g. en.wikipedia.org/w/index.php?search=cats),
//  Albor remembers how that site searches. Later "wiki cats" in the address field offers
//  "Search Wikipedia for cats". The big search engines are left out: they're the default search.
//  Local only, never from private windows (history isn't recorded there), cleared with history.
//

import Foundation

public struct AlborLearnedSiteSearch: Codable, Hashable, Sendable {
    public var host: String        // bare host, "en.wikipedia.org"
    public var name: String        // "Wikipedia"
    public var template: String    // the results address with {query} for the words
    public var lastUsed: Date

    public func url(for query: String) -> URL? {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))) else { return nil }
        return URL(string: template.replacingOccurrences(of: "{query}", with: encoded))
    }
}

@MainActor
public enum AlborSiteSearchLearner {
    static let key = "albor.siteSearch.learned"
    /// Query names sites use for the words searched.
    static let queryNames = ["q", "query", "search", "search_query", "searchTerm", "term", "keyword", "keywords", "k", "s", "text"]
    /// Already the default search, or not "a site": never learned.
    static let engines = ["google.", "bing.com", "duckduckgo.com", "search.brave.com", "ecosia.org", "yahoo.com",
                          "kagi.com", "perplexity.ai", "baidu.com", "yandex.", "startpage.com", "unduck.link"]

    public static var all: [AlborLearnedSiteSearch] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([AlborLearnedSiteSearch].self, from: data) else { return [] }
        return list
    }

    private static func save(_ list: [AlborLearnedSiteSearch]) {
        if let data = try? JSONEncoder().encode(Array(list.sorted { $0.lastUsed > $1.lastUsed }.prefix(60))) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// Looks at a page that was visited: a site's results page teaches how that site searches.
    public static func observe(_ url: URL) {
        guard url.scheme == "https" || url.scheme == "http",
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawHost = components.host?.lowercased(),
              !engines.contains(where: { rawHost.contains($0) }),
              let items = components.queryItems,
              let hit = items.first(where: { item in
                  queryNames.contains(item.name) && !(item.value ?? "").trimmingCharacters(in: .whitespaces).isEmpty
              }) else { return }
        // Keep only the words, so the template doesn't carry this one search's filters.
        components.queryItems = [URLQueryItem(name: hit.name, value: "QUERYSLOT")]
        components.fragment = nil
        guard let template = components.url?.absoluteString.replacingOccurrences(of: "QUERYSLOT", with: "{query}") else { return }
        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        var list = all.filter { $0.host != host }
        list.append(AlborLearnedSiteSearch(host: host, name: displayName(for: host), template: template, lastUsed: Date()))
        save(list)
    }

    /// The site whose name or host starts with `word` (2+ letters), most recently searched first.
    public static func match(_ word: String) -> AlborLearnedSiteSearch? {
        let needle = word.lowercased()
        guard needle.count >= 2 else { return nil }
        return all.sorted { $0.lastUsed > $1.lastUsed }.first {
            $0.name.lowercased().hasPrefix(needle) || $0.host.hasPrefix(needle)
                || $0.host.split(separator: ".").contains { $0.hasPrefix(needle) }
        }
    }

    public static func forgetAll() { UserDefaults.standard.removeObject(forKey: key) }

    /// "en.wikipedia.org" → "Wikipedia", "youtube.com" → "YouTube"-ish ("Youtube").
    static func displayName(for host: String) -> String {
        let parts = host.split(separator: ".").map(String.init)
        let skip: Set<String> = ["www", "m", "en", "app", "web", "search", "com", "org", "net", "co", "uk", "io", "nl", "de", "it", "fr"]
        let core = parts.reversed().first { !skip.contains($0) } ?? parts.first ?? host
        return core.prefix(1).uppercased() + core.dropFirst()
    }
}
