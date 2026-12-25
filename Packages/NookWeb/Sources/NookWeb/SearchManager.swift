// Licensed under GPL-3.0. See LICENSE.
//
//  SearchManager.swift
//  Alto
//
//  Created by Maciek Bagiński on 31/07/2025.
//

import Foundation
import NookSettings
import Observation
import SwiftUI

@MainActor
@Observable
public class SearchManager {
    public var suggestions: [SearchSuggestion] = []
    public var isLoading: Bool = false
    /// Bare host the omnibox completes to inline, e.g. `facebook.com`. Only set when history has one
    /// worth offering; the palette re-checks that it still prefixes the typed text before showing it.
    public var autofillHost: String?
    
    public init() {}

    private let session = URLSession.shared
    private var searchTask: Task<Void, Never>?
    private var historyTask: Task<Void, Never>?
    private var autofillTask: Task<Void, Never>?
    /// The last results each leg produced. Held rather than re-derived from `suggestions`, and
    /// kept across a keystroke so a leg that is still running does not blank its own rows.
    private var historyRows: [SearchSuggestion] = []
    private var webRows: [SearchSuggestion] = []
    private var textRows: [SearchSuggestion] = []
    /// Albor: past searches matching this keystroke, best first.
    private var pastRows: [SearchSuggestion] = []
    /// Albor: bookmarks matching this keystroke (this space's, or all when merged).
    private var bookmarkRows: [SearchSuggestion] = []
    private var searchGeneration = UUID()
    private weak var tabs: TabsController?
    private weak var window: BrowserWindowState?
    private weak var historyManager: HistoryManager?
    private var currentSpaceId: UUID?
    
    /// An open tab the palette can switch to, captured when the query ran.
    public struct TabMatch {
        public let itemID: UUID
        public let title: String
        public let url: URL
        public let favicon: SwiftUI.Image
        /// Albor: the same icon as a bitmap (AlborSharpFavicon); nil for the globe.
        public let faviconBitmap: PlatformImage?

        public init(itemID: UUID, title: String, url: URL, favicon: SwiftUI.Image, faviconBitmap: PlatformImage? = nil) {
            self.itemID = itemID
            self.title = title
            self.url = url
            self.favicon = favicon
            self.faviconBitmap = faviconBitmap
        }
    }

    public struct SearchSuggestion: Identifiable, Equatable {
        public let id = UUID()
        public let text: String
        public let type: SuggestionType
        /// Albor: a search the person ran before (AlborQueryMemory), drawn with a clock.
        public let isPast: Bool
        /// Albor: what the row shows instead of `text` (a bookmark's name, "Search Wikipedia for …"),
        /// with its SF Symbol. `text` stays what Return opens.
        public let label: String?
        public let icon: String?
        /// Albor: a bookmark row (Smart Search ranks these above history).
        public var isBookmark: Bool { icon == "star.fill" }

        public init(text: String, type: SuggestionType, isPast: Bool = false, label: String? = nil, icon: String? = nil) {
            self.text = text
            self.type = type
            self.isPast = isPast
            self.label = label
            self.icon = icon
        }
        
        public enum SuggestionType {
            case search
            case url
            case tab(TabMatch)
            case history(HistoryEntry)
        }
        
        public static func == (lhs: SearchSuggestion, rhs: SearchSuggestion) -> Bool {
            switch (lhs.type, rhs.type) {
            case (.search, .search), (.url, .url):
                return lhs.text == rhs.text
            case (.tab(let lhsTab), .tab(let rhsTab)):
                return lhs.text == rhs.text && lhsTab.itemID == rhsTab.itemID
            case (.history(let lhsHistory), .history(let rhsHistory)):
                return lhs.text == rhs.text && lhsHistory.id == rhsHistory.id
            default:
                return false
            }
        }
    }
    
    /// The controller and window whose space's tabs the palette searches.
    public func setTabs(_ tabs: TabsController?, window: BrowserWindowState?) {
        self.tabs = tabs
        self.window = window
        updateSpaceContext()
    }
    
    public func setHistoryManager(_ historyManager: HistoryManager?) {
        self.historyManager = historyManager
    }

    @MainActor public func updateSpaceContext() {
        currentSpaceId = window?.spaceID
    }
    
    @MainActor public func searchSuggestions(for query: String, includeWebSuggestions: Bool = true) {
        searchTask?.cancel()
        historyTask?.cancel()
        let generation = UUID()
        searchGeneration = generation
        isLoading = false
        if !includeWebSuggestions { webRows = [] }
        updateSpaceContext()
        let space = currentSpaceId
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            autofillTask?.cancel()
            autofillHost = nil
            historyRows = []
            textRows = []
            webRows = []
            pastRows = []
            bookmarkRows = []
            updateSuggestionsIfNeeded([])
            return
        }

        // Runs outside searchTask's debounce: the inline completion has to keep pace with typing.
        autofillTask?.cancel()
        autofillTask = Task { [weak self] in
            guard let self, let historyManager = self.historyManager else { return }
            let prefix = query.trimmingCharacters(in: .whitespacesAndNewlines)
            // Albor: history first (hosts visited twice or more in this space), then sites the
            // person typed before (any space), then well-known sites, so "you" reaches
            // youtube.com even before there is any history.
            let host = await historyManager.autofillHost(prefix: prefix)
                ?? AlborQueryMemory.shared.bestHost(prefix: prefix)
                ?? AlborPopularSites.bestHost(prefix: prefix)
            guard !Task.isCancelled, self.searchGeneration == generation,
                  self.window?.spaceID == space else { return }
            self.autofillHost = host
        }

        let tabs = Array(searchTabs(for: query).prefix(3))
        // Albor: a local lookup, so on this keystroke.
        pastRows = AlborQueryMemory.shared.searches(matching: query, limit: 2).map {
            SearchSuggestion(text: $0, type: .search, isPast: true)
        }
        bookmarkRows = AlborBookmarkStore.shared.search(query, in: window?.bookmarkSpaceID, limit: 3).compactMap { mark in
            mark.url.map { SearchSuggestion(text: $0.absoluteString, type: .url, label: mark.title, icon: "star.fill") }
        }
        // Paint what is already known for this keystroke, carrying each leg's last rows. The
        // palette puts its own row for the typed text above these.
        compose(tabs: tabs)

        // History is a local lookup, so it runs on this keystroke rather than waiting for a pause
        // in typing. Only the network request is debounced.
        // ponytail: the scan is bounded at 5k rows; move it behind an index if a large history drags.
        historyTask = Task { [weak self] in
            guard let self else { return }
            // Two spare rows, for when the first three turn out to be open tabs.
            let history = Array(await self.searchHistory(for: query).prefix(5))
            guard !Task.isCancelled, self.searchGeneration == generation,
                  self.window?.spaceID == space else { return }
            self.historyRows = history
            self.compose(tabs: tabs)
            // Page text second, so title and URL matches paint without waiting on it.
            let text = await self.searchPageText(for: query)
            guard !Task.isCancelled, self.searchGeneration == generation,
                  self.window?.spaceID == space else { return }
            self.textRows = text
            self.compose(tabs: tabs)
        }

        // Inline address editing may request local history only. In particular, a
        // complete URL must not be sent to the remote suggestion provider.
        guard includeWebSuggestions else { return }
        isLoading = true
        searchTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(125)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            let webSuggestions = await self.fetchWebSuggestions(for: query)
            guard !Task.isCancelled, self.searchGeneration == generation,
                  self.window?.spaceID == space else { return }
            self.webRows = webSuggestions
            self.compose(tabs: tabs)
            self.isLoading = false
        }
    }

    /// Rebuilds the visible list from the query's local rows plus whatever each leg last returned.
    @MainActor private func compose(tabs: [SearchSuggestion]) {
        // A page that is already an open tab shows once, as the tab.
        let open = Set(tabs.compactMap { row -> String? in
            if case .tab(let match) = row.type { return Self.pageKey(match.url) }
            return nil
        })
        // Albor Smart Search: bookmarks first in Bookmarks & History; a page shown as a bookmark
        // isn't repeated as history.
        let marked = Set(bookmarkRows.compactMap { URL(string: $0.text).map(Self.pageKey) })
        let bookmarks = bookmarkRows.filter { row in URL(string: row.text).map { !open.contains(Self.pageKey($0)) } ?? false }
        let history = Array(historyRows.filter { row in
            if case .history(let entry) = row.type {
                let key = Self.pageKey(entry.url)
                return !open.contains(key) && !marked.contains(key)
            }
            return true
        }.prefix(3))
        // Page text matches come after, minus any page already shown above.
        let shown = open.union(history.compactMap { row -> String? in
            if case .history(let entry) = row.type { return Self.pageKey(entry.url) }
            return nil
        })
        let text = textRows.filter { row in
            if case .history(let entry) = row.type { return !shown.contains(Self.pageKey(entry.url)) }
            return false
        }
        // Albor: past searches above history, and the engine's rows minus any already shown as past.
        let past = Set(pastRows.map { $0.text.lowercased() })
        let web = webRows.filter { !past.contains($0.text.lowercased()) }
        updateSuggestionsIfNeeded(Array((tabs + bookmarks + pastRows + history + Array(text.prefix(3)) + web).prefix(7)))
    }

    /// History rows found by words in the page's text, when that setting is on.
    @MainActor private func searchPageText(for query: String) async -> [SearchSuggestion] {
        guard let historyManager, tabs?.settings.searchPageTextInHistory == true,
              query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 else { return [] }
        // Spare rows for the ones the dedupe in compose drops.
        return await historyManager.searchPageText(query: query, limit: 8).map {
            SearchSuggestion(text: $0.displayTitle, type: .history($0))
        }
    }

    /// One key for a page however its URL was written: no scheme, `www.` or trailing slash.
    private static func pageKey(_ url: URL) -> String {
        var key = (url.host ?? "") + url.path + (url.query.map { "?" + $0 } ?? "")
        if key.hasPrefix("www.") { key.removeFirst(4) }
        if key.hasSuffix("/") { key.removeLast() }
        return key.lowercased()
    }

    /// The words of a query. A row matches when every word is in its title or URL, in any order.
    static func words(of query: String) -> [String] {
        query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// The open tabs for an empty field, most recently used first.
    @MainActor public func showOpenTabs(limit: Int = 5) {
        searchTask?.cancel()
        historyTask?.cancel()
        autofillTask?.cancel()
        searchGeneration = UUID()
        isLoading = false
        autofillHost = nil
        historyRows = []
        textRows = []
        webRows = []
        pastRows = []
        bookmarkRows = []
        updateSpaceContext()
        updateSuggestionsIfNeeded(searchTabs(for: "", limit: limit))
    }

    @MainActor private func searchTabs(for query: String, limit: Int = 3) -> [SearchSuggestion] {
        guard let tabs, let window, let spaceID = window.spaceID else { return [] }
        let words = Self.words(of: query)
        // This space's tabs first, then the other spaces'. The page being looked at is not a
        // tab to switch to.
        let spaces = [spaceID] + tabs.spaces(visibleIn: window).map(\.id).filter { $0 != spaceID }
        // The agent's tabs are not the person's to switch to.
        let items = spaces.filter { $0 != tabs.agentSpaceID }.flatMap { tabs.items(inSpace: $0) }
            .filter { $0.id != window.selectedItemID }
        let here = Set(tabs.items(inSpace: spaceID).map(\.id))
        let matches: [TabMatch] = items.compactMap { item in
            let session = tabs.session(for: item.id)
            guard let url = session?.url ?? tabs.device.openPages[item.id]?.url ?? item.url else { return nil }
            let title = item.customTitle.flatMap { $0.isEmpty ? nil : $0 } ?? session?.title ?? item.displayTitle
            let haystack = title.lowercased() + " " + url.absoluteString.lowercased()
            guard words.allSatisfy(haystack.contains) else { return nil }
            let favicon = session?.favicon
                ?? FaviconCache.shared.swiftUIImage(forPage: url)
                ?? SwiftUI.Image(systemName: "globe")
            return TabMatch(itemID: item.id, title: title, url: url, favicon: favicon,
                            faviconBitmap: session?.faviconBitmap ?? FaviconCache.shared.image(forPage: url))
        }
        // Nothing typed: most recently used first, like Cmd-Tab, so the top row is the tab you
        // were on before this one. This window's own recent list decides first (it also covers
        // private windows, which are not stamped), then the device's last-active times; tabs
        // never selected keep sidebar order at the end.
        guard !words.isEmpty else {
            let recent = Dictionary(tabs.recentItems(in: window).enumerated().map { ($1, $0) }, uniquingKeysWith: min)
            let stamps = tabs.device.lastActive ?? [:]
            let ranked = matches.enumerated().sorted { lhs, rhs in
                let l = lhs.element.itemID, r = rhs.element.itemID
                switch (recent[l], recent[r]) {
                case let (li?, ri?): return li < ri
                case (.some, nil): return true
                case (nil, .some): return false
                case (nil, nil): break
                }
                let ld = stamps[l] ?? .distantPast, rd = stamps[r] ?? .distantPast
                if ld != rd { return ld > rd }
                return lhs.offset < rhs.offset
            }
            return ranked.prefix(limit).map { SearchSuggestion(text: $0.element.title, type: .tab($0.element)) }
        }
        // Title matches first, then shorter titles.
        let sorted = matches.sorted { lhs, rhs in
            let lhsTitle = words.allSatisfy(lhs.title.lowercased().contains)
            let rhsTitle = words.allSatisfy(rhs.title.lowercased().contains)
            if lhsTitle != rhsTitle { return lhsTitle }
            let lhsHere = here.contains(lhs.itemID), rhsHere = here.contains(rhs.itemID)
            if lhsHere != rhsHere { return lhsHere }
            return lhs.title.count < rhs.title.count
        }
        return sorted.prefix(limit).map { SearchSuggestion(text: $0.title, type: .tab($0)) }
    }

    @MainActor private func searchHistory(for query: String) async -> [SearchSuggestion] {
        guard let historyManager = historyManager else { return [] }
        
        let words = Self.words(of: query)
        // Enough matches that the sort below, not recency alone, picks the rows shown.
        let historyEntries = await historyManager.searchHistory(query: query, offset: 0, limit: 100)
        
        let matchingHistory = historyEntries.entries.map {
            SearchSuggestion(text: $0.displayTitle, type: .history($0))
        }

        // Sort by relevance (title matches first, then URL matches, then by visit count and recency)
        let sortedHistory = matchingHistory.sorted { (lhs: SearchSuggestion, rhs: SearchSuggestion) -> Bool in
            if case .history(let lhsHistory) = lhs.type, case .history(let rhsHistory) = rhs.type {
                let lhsTitleMatch = words.allSatisfy(lhsHistory.title.lowercased().contains)
                let rhsTitleMatch = words.allSatisfy(rhsHistory.title.lowercased().contains)
                
                // First prioritize title matches
                if lhsTitleMatch && !rhsTitleMatch {
                    return true
                } else if !lhsTitleMatch && rhsTitleMatch {
                    return false
                } else {
                    // Then prioritize by visit count and recency
                    if lhsHistory.visitCount != rhsHistory.visitCount {
                        return lhsHistory.visitCount > rhsHistory.visitCount
                    } else {
                        return lhsHistory.lastVisited > rhsHistory.lastVisited
                    }
                }
            }
            return false
        }
        
        return sortedHistory
    }
    
    private func fetchWebSuggestions(for query: String) async -> [SearchSuggestion] {
        // Every keystroke goes to the endpoint, so a private window sends none, and each engine
        // only hears from people who chose it. Unknown window or settings: send nothing.
        guard let window, !window.isIncognito,
              let engine = tabs?.settings.searchEngineId,
              let url = Self.suggestURL(engine: engine, query: query) else { return [] }
        do {
            let (data, _) = try await session.data(from: url)
            try Task.checkCancellation()
            guard let jsonArray = try JSONSerialization.jsonObject(with: data) as? [Any],
                  jsonArray.count >= 2, let strings = jsonArray[1] as? [String] else { return [] }
            // Albor (owner, 6 Dec 2026): Google's richer answer marks direct site links
            // ("youtu" → youtube.com) as NAVIGATION; they show as a site row, not a search.
            let types = (jsonArray.count >= 5 ? (jsonArray[4] as? [String: Any])?["google:suggesttype"] as? [String] : nil) ?? []
            let titles = jsonArray.count >= 3 ? jsonArray[2] as? [String] ?? [] : []
            return strings.prefix(5).enumerated().map { index, text in
                if index < types.count, types[index] == "NAVIGATION", let url = URL(string: text), let host = url.host {
                    let title = index < titles.count ? titles[index].trimmingCharacters(in: .whitespaces) : ""
                    // No title: the address itself, without its scheme (the row adds the host only
                    // when it says something the label doesn't).
                    var site = host.replacingOccurrences(of: "www.", with: "") + url.path
                    if site.hasSuffix("/") { site.removeLast() }
                    return SearchSuggestion(text: text, type: .url, label: title.isEmpty ? site : title, icon: "globe")
                }
                return SearchSuggestion(text: text, type: isLikelyURL(text) ? .url : .search)
            }
        } catch { return [] }
    }

    /// The chosen engine's suggestion endpoint. All answer `[query, [suggestions], ...]`.
    /// Engines without a public one (Bing retired its endpoint; Kagi needs a token; Perplexity,
    /// Unduck and custom engines have none) get local rows only.
    static func suggestURL(engine: String, query: String) -> URL? {
        let base: String, items: [URLQueryItem]
        switch SearchProvider(rawValue: engine) {
        case .google:
            base = "https://suggestqueries.google.com/complete/search"
            // "chrome" adds each row's kind, so direct site links can be told apart; UTF-8 asked for
            // explicitly, as that client otherwise answers in Latin-1 for some languages.
            items = [URLQueryItem(name: "client", value: "chrome"), URLQueryItem(name: "ie", value: "UTF-8"),
                     URLQueryItem(name: "oe", value: "UTF-8"), URLQueryItem(name: "q", value: query)]
        case .duckDuckGo:
            base = "https://duckduckgo.com/ac/"
            items = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "type", value: "list")]
        case .brave:
            base = "https://search.brave.com/api/suggest"
            items = [URLQueryItem(name: "q", value: query)]
        case .ecosia:
            base = "https://ac.ecosia.org/autocomplete"
            items = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "type", value: "list")]
        case .yahoo:
            base = "https://search.yahoo.com/sugg/os"
            items = [URLQueryItem(name: "command", value: query), URLQueryItem(name: "output", value: "fxjson")]
        default:
            return nil
        }
        var components = URLComponents(string: base)
        components?.queryItems = items
        return components?.url
    }

    private func updateSuggestionsIfNeeded(_ newSuggestions: [SearchSuggestion]) {
        let shouldAnimate = shouldAnimateChange(from: suggestions, to: newSuggestions)
        
        if shouldAnimate {
            withAnimation(.easeInOut(duration: 0.25)) {
                suggestions = newSuggestions
            }
        } else {
            suggestions = newSuggestions
        }
    }
    
    private func shouldAnimateChange(from oldSuggestions: [SearchSuggestion], to newSuggestions: [SearchSuggestion]) -> Bool {
        if oldSuggestions.isEmpty != newSuggestions.isEmpty {
            return true
        }
        
        // Always animate if count changes significantly
        if abs(oldSuggestions.count - newSuggestions.count) > 2 {
            return true
        }
        
        // Compare suggestion texts to see if there are significant changes
        let oldTexts = Set(oldSuggestions.map { $0.text })
        let newTexts = Set(newSuggestions.map { $0.text })
        
        // Calculate how many suggestions are different
        let intersection = oldTexts.intersection(newTexts)
        let totalUnique = oldTexts.union(newTexts).count
        let similarityRatio = Double(intersection.count) / Double(max(totalUnique, 1))
        
        // Only animate if less than 60% of suggestions are the same
        return similarityRatio < 0.6
    }
    
    
    public func clearSuggestions() {
        searchTask?.cancel()
        historyTask?.cancel()
        autofillTask?.cancel()
        autofillHost = nil
        historyRows = []
        textRows = []
        webRows = []
        pastRows = []
        bookmarkRows = []
        searchGeneration = UUID()
        if !suggestions.isEmpty {
            withAnimation(.easeInOut(duration: 0.2)) {
                suggestions = []
            }
        }
        isLoading = false
    }
}
