// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAITools.swift
//  Albor
//
//  Albor AI as the browser assistant (step 5 of docs/albor/ai-sidebar-port-plan.md, 20 Dec 2026):
//  findSettings shows the real setting under the reply (AlborSettingsIndex, AlborSettingCard),
//  findTabs finds a tab in every space and in history, findEmails searches the person's webmail.
//  The person, not the model, switches a tab or changes a setting.
//

import AppKit
import SwiftUI
import WebKit
import NookDesign
import NookTabsCore
import NookWeb

/// A tab findTabs found: open in some space, or only in history.
struct AlborFoundTab: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let url: URL?
    /// Open tab: its item and space. Nil for one found in history.
    let itemID: UUID?
    let spaceID: UUID?
    let spaceName: String?
}

/// Which webmail findEmails searches (owner, 20 Dec 2026: Gmail, iCloud Mail, or the person's own).
enum AlborEmailSearch {
    static let key = "albor.ai.emailService"
    static let customKey = "albor.ai.emailSearchURL"
    static let options: [(String, String)] = [("gmail", "Gmail"), ("icloud", "iCloud Mail"), ("custom", "Other")]

    /// The search page for `query`, and the site's name for the reply.
    static func page(for query: String) -> (url: URL, name: String, searched: Bool)? {
        let words = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(["&", "#", "+", "?", "/"])) ?? query
        switch UserDefaults.standard.string(forKey: key) ?? "gmail" {
        case "icloud":
            // iCloud Mail has no search address: Albor opens it and the reply says to type in its search box.
            return URL(string: "https://www.icloud.com/mail/").map { ($0, "iCloud Mail", false) }
        case "custom":
            let template = UserDefaults.standard.string(forKey: customKey) ?? ""
            guard template.contains("%s"), let url = URL(string: template.replacingOccurrences(of: "%s", with: words)),
                  url.scheme == "https" else { return nil }
            return (url, url.host ?? "your mail", true)
        default:
            return URL(string: "https://mail.google.com/mail/u/0/#search/" + words).map { ($0, "Gmail", true) }
        }
    }
}

extension BrowserToolExecutor {
    func alborFindSettings(_ args: [String: Any]) -> String {
        let query = (args["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return "Say what the setting is about." }
        let found = AlborSettingsIndex.search(query)
        guard !found.isEmpty else { return "No Albor setting matches “\(query)”. Say so, and suggest opening Settings." }
        lastSettingIDs = found.map(\.id)
        let lines = found.map { "- \($0.title) (Settings › \($0.section.name))" + ($0.detail.map { ": \($0)" } ?? "") }
        return "Shown under your reply as live settings the person can change there:\n" + lines.joined(separator: "\n")
    }

    func alborFindTabs(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async -> String {
        let query = (args["query"] as? String ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let words = query.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !words.isEmpty else { return "Say what the tab is about." }
        guard !windowState.isIncognito else { return "This is a private window; Albor AI doesn't search tabs from here." }
        let tabs = browserManager.tabs
        var found: [AlborFoundTab] = []
        var openURLs = Set<String>()
        for space in tabs.orderedSpaces {
            for item in tabs.items(inSpace: space.id) where !item.isFolder {
                let session = tabs.session(for: item.id)
                let url = session?.url ?? item.url
                if let url { openURLs.insert(url.absoluteString) }
                let title = session?.title ?? item.displayTitle
                let text = (title + " " + (url?.host ?? "") + " " + (url?.path ?? "")).lowercased()
                guard words.allSatisfy(text.contains) else { continue }
                found.append(AlborFoundTab(title: title, url: url, itemID: item.id, spaceID: space.id, spaceName: space.name))
            }
        }
        if found.count < 6 {
            let history = await browserManager.historyManager.searchHistory(query: query, offset: 0, limit: 10).entries
            var seen = Set(found.map { $0.title.lowercased() + "|" + ($0.url?.host ?? "") })
            for entry in history where !openURLs.contains(entry.url.absoluteString) && found.count < 6 {
                openURLs.insert(entry.url.absoluteString)
                // One per page name and site: history holds every visit.
                guard seen.insert(entry.displayTitle.lowercased() + "|" + (entry.url.host ?? "")).inserted else { continue }
                found.append(AlborFoundTab(title: entry.displayTitle, url: entry.url, itemID: nil, spaceID: nil, spaceName: nil))
            }
        }
        found = Array(found.prefix(6))
        lastFoundTabs = found
        guard !found.isEmpty else { return "No open tab or recent page matches “\(query)”." }
        let current = windowState.spaceID
        let lines = found.map { tab -> String in
            let place = tab.itemID == nil ? "in history" : (tab.spaceID == current ? "open in this space" : "open in the space “\(tab.spaceName ?? "")”")
            return "- \(tab.title) (\(tab.url?.host ?? "")), \(place)"
        }
        return "Shown under your reply as buttons; the person clicks one to go there:\n" + lines.joined(separator: "\n")
    }

    func alborFindEmails(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async -> String {
        let query = (args["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return "Say what to search the mailbox for." }
        guard !windowState.isIncognito else { return "This is a private window; Albor AI doesn't open mail from here." }
        guard let page = AlborEmailSearch.page(for: query) else {
            return "No mail search is set up. Tell the person to choose their webmail in Settings › AI."
        }
        let tabs = browserManager.tabs
        // The open mail tab in this space if there is one, else a new tab.
        var itemID: UUID?
        if let space = windowState.spaceID,
           let open = tabs.items(inSpace: space).first(where: { (tabs.session(for: $0.id)?.url ?? $0.url)?.host == page.url.host }) {
            itemID = open.id
            tabs.select(open.id, in: windowState)
            tabs.session(for: open.id)?.load(page.url)
        } else {
            itemID = tabs.open(url: page.url, in: windowState, placement: .newTab)
        }
        guard page.searched else {
            return "Opened \(page.name). It has no search link, so tell the person to type “\(query)” in its search box."
        }
        // Wait for the results to draw (webmail lists arrive after the page loads).
        var text = ""
        for _ in 0..<24 {
            try? await Task.sleep(for: .milliseconds(500))
            guard let id = itemID, let session = tabs.session(for: id), !session.isLoading, let view = session.webView else { continue }
            let read = try? await view.evaluateJavaScript("(document.querySelector('[role=main]') || document.body).innerText") as? String
            if let read, read.count > 200 { text = read; break }
        }
        guard !text.isEmpty else { return "Opened the \(page.name) search for “\(query)”; the results are on screen. If it asks to sign in, the person signs in themselves." }
        return "The \(page.name) search for “\(query)” is open. Its result list (sender, subject, date) reads:\n" + String(text.prefix(4000))
    }
}

/// The cards under an Albor AI reply: live settings, then found tabs.
struct AlborReplyCards: View {
    let settingIDs: [String]
    let foundTabs: [AlborFoundTab]
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs

    var body: some View {
        if !settingIDs.isEmpty || !foundTabs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(settingIDs, id: \.self) { AlborSettingCard(id: $0) }
                ForEach(foundTabs) { tab in
                    Button { go(to: tab) } label: { row(tab) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(label(tab))
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
    }

    private func row(_ tab: AlborFoundTab) -> some View {
        HStack(spacing: 8) {
            Image(systemName: tab.itemID == nil ? "clock.arrow.circlepath" : "square.on.square")
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.title).font(NookDesign.Font.label).lineLimit(1)
                Text(place(tab)).font(NookDesign.Font.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
    }

    private func place(_ tab: AlborFoundTab) -> String {
        let host = tab.url?.host ?? ""
        if tab.itemID == nil { return "History · \(host)" }
        if tab.spaceID != windowState.spaceID { return "\(tab.spaceName ?? "Another space") · \(host)" }
        return host
    }

    private func label(_ tab: AlborFoundTab) -> String { "Go to \(tab.title), \(place(tab))" }

    /// An open tab in this space: go. In another space: ask first (owner, 20 Dec 2026). History: reopen.
    private func go(to tab: AlborFoundTab) {
        if let itemID = tab.itemID, let space = tab.spaceID {
            if space != windowState.spaceID {
                let alert = NSAlert()
                alert.messageText = "Switch to the space “\(tab.spaceName ?? "")”?"
                alert.informativeText = "“\(tab.title)” is open there."
                alert.addButton(withTitle: "Switch")
                alert.addButton(withTitle: "Cancel")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                tabs.setSpace(space, in: windowState)
            }
            tabs.select(itemID, in: windowState)
        } else if let url = tab.url {
            _ = tabs.open(url: url, in: windowState, placement: .newTab)
        }
    }
}

// MARK: - Looking ahead

/// The on-device model often answers from the page instead of calling a tool (20 Dec 2026 test:
/// "How do I put my tabs in the sidebar?" got "The page does not mention…"). So Albor spots the
/// plain cases itself, runs the lookup first, and the model only explains what it found.
extension BrowserToolExecutor {
    private static let filler: Set<String> = [
        "a", "an", "the", "my", "me", "i", "is", "are", "it", "to", "of", "in", "on", "for", "and", "or", "do", "can",
        "how", "where", "what", "which", "please", "find", "show", "look", "search", "go", "switch", "open", "get",
        "tab", "tabs", "email", "emails", "mail", "mails", "inbox", "any", "there", "way", "albor", "setting", "settings",
        "would", "could", "you", "with", "that", "this", "about", "up", "have", "has", "got",
    ]

    /// Words that name what a setting is about, so a settings search keeps them.
    private static let settingWords: Set<String> = ["tab", "tabs", "email", "mail", "show", "open", "switch", "search"]

    /// The words that carry the meaning.
    static func keywords(_ request: String, forSettings: Bool = false) -> String {
        request.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .filter { !filler.contains($0) || (forSettings && settingWords.contains($0)) }.joined(separator: " ")
    }

    /// A request with where it is asked from taken out: "in chat", "in the chat", "right here".
    static func settingTopic(_ request: String) -> String {
        var text = " " + request.lowercased() + " "
        for place in ["right here", "in this chat", "in the chat", "in chat", "into the chat", "in here", "here"] {
            text = text.replacingOccurrences(of: " " + place + " ", with: " ")
            text = text.replacingOccurrences(of: " " + place + ".", with: " ")
            text = text.replacingOccurrences(of: " " + place + "?", with: " ")
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// What a look-ahead found: the lookup's text for the model, or Albor's own reply when the cards
    /// say it all (settings, tabs), so the small model can't contradict them.
    enum LookAhead {
        case forModel(String)
        case reply(String)
    }

    /// The lookup for a request that plainly asks for one, nil otherwise.
    func alborLookAhead(_ request: String, previous: String? = nil, browserManager: BrowserManager, windowState: BrowserWindowState) async -> LookAhead? {
        let lower = " " + request.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        func has(_ any: [String]) -> Bool { any.contains { lower.contains(" \($0) ") } }
        let asks = has(["find", "search", "look", "show", "where", "where's", "go", "switch", "open", "any", "get"])
        let words = Self.keywords(request)
        guard !words.isEmpty else { return nil }
        if has(["email", "emails", "mail", "inbox", "gmail"]), asks {
            return .forModel(await alborFindEmails(["query": words], browserManager: browserManager, windowState: windowState))
        }
        if has(["tab", "tabs"]), asks, !has(["setting", "settings", "how"]) {
            _ = await alborFindTabs(["query": words], browserManager: browserManager, windowState: windowState)
            guard !lastFoundTabs.isEmpty else { return nil }
            let open = lastFoundTabs.filter { $0.itemID != nil }
            let elsewhere = Set(open.compactMap { $0.spaceID == windowState.spaceID ? nil : $0.spaceName })
            var reply = open.isEmpty
                ? "It isn't open, but you visited it recently. Pick one to open it again."
                : (open.count == 1 ? "Found it. Click it below to go there." : "Found \(open.count) open tabs. Pick one below.")
            if !elsewhere.isEmpty {
                reply += " " + (elsewhere.count == 1 ? "It's in the space “\(elsewhere.first!)”; Albor asks before switching." : "Some are in other spaces; Albor asks before switching.")
            }
            return .reply(reply)
        }
        // Where the person is asking ("in chat", "right here") is not what the setting is about.
        var topic = Self.settingTopic(request)
        // "…switch it in chat" after "switch my sidebar to the right": "it" is the earlier message's subject.
        if let previous, has(["it", "that", "this", "them"]) { topic = Self.settingTopic(previous) + " " + topic }
        let named = has(["setting", "settings", "how do i", "how can i", "how to", "turn on", "turn off", "enable", "disable",
                         "change", "can i", "is there a way", "make", "put", "hide", "show"])
        // A plain "do it" request ("switch my sidebar to the right") counts when a setting clearly fits.
        let doing = has(["switch", "move", "set", "use", "turn", "stop", "start", "let", "want", "flip", "go"])
            && AlborSettingsIndex.clearMatch(topic) != nil
        if named || doing {
            _ = alborFindSettings(["query": Self.keywords(topic, forSettings: true)])
            // One setting plainly named: only it, no loosely related runner-up under it.
            if let clear = AlborSettingsIndex.clearMatch(topic), lastSettingIDs.first == clear.id { lastSettingIDs = [clear.id] }
            guard let first = lastSettingIDs.first.flatMap(AlborSettingsIndex.entry) else { return nil }
            let named = first.title == first.section.name ? "It's in **Settings › \(first.section.name)**" : "It's **\(first.title)** in Settings › \(first.section.name)"
            var reply = named + (first.detail.map { ": \($0.prefix(1).lowercased() + $0.dropFirst())" } ?? "") + "."
            if case .link = first.control { reply += " Open it below." } else { reply += " You can change it right here." }
            if lastSettingIDs.count > 1 { reply += " A related setting is below it." }
            return .reply(reply)
        }
        return nil
    }
}
