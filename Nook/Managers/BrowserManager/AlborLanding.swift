// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLanding.swift
//  Albor
//
//  Places what another browser held, by one set of rules for all of them (owner, 26 Dec 2026):
//  a profile, space or container becomes a space with its name, icon and colours; pinned tabs become favourites
//  or pins, groups become folders, bookmarks stay bookmarks, and history goes with its own space.
//  Bringing the same things again finds the same spaces and adds only what is new.
//

import Foundation
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

/// Where one place goes, worked out before anything changes, so the list can show it.
struct AlborLandingStep: Identifiable {
    enum Target: Equatable { case existing(UUID), new(String) }
    let place: AlborPlace
    let target: Target
    let icon: String
    let theme: SpaceTheme
    var id: String { place.id }
}

/// What came over, counted.
struct AlborLanded {
    var spaces: [String: UUID] = [:]   // by place
    var made = 0, joined = 0, favorites = 0, folders = 0, tabs = 0, bookmarks = 0, pages = 0, rules = 0, archived = 0

    var isEmpty: Bool { made + favorites + folders + tabs + bookmarks + pages + rules + archived == 0 }

    var text: String {
        func count(_ n: Int, _ one: String, _ many: String? = nil) -> String? {
            n == 0 ? nil : n.formatted() + " " + (n == 1 ? one : many ?? one + "s")
        }
        let parts = [count(made, "space"), count(favorites, "favourite"), count(folders, "folder"), count(tabs, "tab"),
                     count(bookmarks, "bookmark"), count(pages, "page of history", "pages of history"),
                     count(rules, "link rule"), count(archived, "archived tab")].compactMap { $0 }
        return parts.isEmpty ? "" : "Brought over " + ListFormatter.localizedString(byJoining: parts) + "."
    }
}

/// Which space each place became, kept so a second import finds it whatever it is called by then.
private enum AlborLandingMemory {
    private static let spacesKey = "albor.import.spaces", historyKey = "albor.import.history"
    static func space(_ id: String) -> UUID? {
        (UserDefaults.standard.dictionary(forKey: spacesKey)?[id] as? String).flatMap(UUID.init)
    }
    static func remember(_ id: String, _ space: UUID) { set(spacesKey, id, space.uuidString) }
    /// The newest visit already brought into that space.
    static func history(_ id: String, _ space: UUID) -> Date? { UserDefaults.standard.dictionary(forKey: historyKey)?[id + "|" + space.uuidString] as? Date }
    static func rememberHistory(_ id: String, _ space: UUID, _ date: Date) { set(historyKey, id + "|" + space.uuidString, date) }
    private static func set(_ key: String, _ id: String, _ value: Any) {
        var all = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        all[id] = value
        UserDefaults.standard.set(all, forKey: key)
    }
}

extension BrowserManager {
    /// The space setup starts with, holding nothing but a start page: an import takes its place.
    private var landingStarters: [UUID] {
        guard nookSettings?.didFinishOnboarding == false else { return [] }
        return tabs.orderedSpaces.filter { space in
            !space.isAgent && tabs.items(inSpace: space.id).allSatisfy {
                $0.parent == .tabs(spaceID: space.id) && $0.url?.host == TabsController.homeURL.host
            }
        }.map(\.id)
    }

    /// Where each of `places` would go. `alone` is a browser with a single profile: its things go into the space the
    /// person is in, with no space made for it.
    func landingPlan(_ places: [AlborPlace], alone: Bool) -> [AlborLandingStep] {
        let starters = landingStarters
        let spaces = tabs.orderedSpaces.filter { !$0.isAgent }
        var taken = Set<UUID>(), names = Set<String>()
        var worn = spaces.filter { !starters.contains($0.id) }.compactMap { $0.theme?.colorway }
        // The spaces places already became come first, so a namesake can't claim one of them.
        let known = Dictionary(places.compactMap { place in
            AlborLandingMemory.space(place.id).flatMap { id in spaces.contains { $0.id == id } ? (place.id, id) : nil }
        }, uniquingKeysWith: { a, _ in a })
        taken.formUnion(known.values)
        return places.map { place in
            let suggested = AlborSpaceLook.suggested(for: place.name)
            let theme = SpaceTheme(brought: place.look.colors, grain: place.look.grain, texture: place.look.texture)
                ?? AlborSpaceLook.theme(for: place.name, worn: worn) ?? SpaceTheme(points: [.center])
            func step(_ target: AlborLandingStep.Target) -> AlborLandingStep {
                AlborLandingStep(place: place, target: target, icon: place.icon ?? suggested?.icon ?? "", theme: theme)
            }
            if let id = known[place.id] { return step(.existing(id)) }
            if alone, place.isProfile, let id = importWindow.flatMap(importSpaceID), spaces.contains(where: { $0.id == id }) { return step(.existing(id)) }
            if let same = spaces.first(where: {
                !starters.contains($0.id) && !taken.contains($0.id) && $0.name.caseInsensitiveCompare(place.name) == .orderedSame
            }) {
                taken.insert(same.id)
                return step(.existing(same.id))
            }
            if let look = theme.colorway { worn.append(look) }
            var name = place.name
            if names.contains(name.lowercased()), let profile = place.profileName { name += " (\(profile))" }
            names.insert(name.lowercased())
            return step(.new(name))
        }
    }

    /// Carries the plan out. Nil when there is no window to put things in.
    func land(_ plan: [AlborLandingStep]) -> AlborLanded? {
        guard let window = importWindow else { return nil }
        let starters = landingStarters
        let starting = nookSettings?.didFinishOnboarding == false
        var out = AlborLanded(), logins: [String: UUID] = [:], used = Set<UUID>()
        var last = tabs.orderedSpaces.last { !$0.isAgent }?.id
        let oldest = Date().addingTimeInterval(-Double(HistoryManager.retentionDays) * 86_400)

        for step in plan {
            let place = step.place, spaceID: UUID
            switch step.target {
            case let .existing(id):
                spaceID = id
                out.joined += 1
                // The space setup made takes the look of the one profile that moves in; any other keeps its own.
                if starting, starters.contains(id) {
                    if !place.look.colors.isEmpty { tabs.setTheme(step.theme, forSpace: id) }
                    if let icon = place.icon { tabs.updateSpace(id, name: nil, icon: icon, accentHex: nil) }
                }
            case let .new(name):
                guard let id = tabs.createSpace(name: name, icon: step.icon, accentHex: SpaceTheme.accentColor(step.theme.points[0]).hex,
                                                after: last, sharingLoginsWith: logins[place.logins],
                                                profileName: place.profileName ?? place.name) else { continue }
                tabs.setTheme(step.theme, forSpace: id)
                spaceID = id
                last = id
                out.made += 1
            }
            logins[place.logins] = logins[place.logins] ?? spaceID
            used.insert(spaceID)
            out.spaces[place.id] = spaceID
            AlborLandingMemory.remember(place.id, spaceID)

            // Compared with what was there before, so a page the other browser had open twice still comes twice.
            let have = Set(tabs.items(inSpace: spaceID).compactMap { $0.url.map(Self.landingKey) })
            let folders = out.folders
            add(place.open, into: .tabs(spaceID: spaceID), have: have, window: window, out: &out)
            add(place.pinned, into: .pinned(spaceID: spaceID), have: have, window: window, out: &out)
            add(place.favorites, into: .favorites(spaceID: spaceID), have: have, window: window, out: &out)
            if out.folders > folders { tabs.setAllFolders(open: false, space: spaceID) }
            out.bookmarks += importBookmarks(place.bookmarks, into: spaceID)

            let since = max(oldest, AlborLandingMemory.history(place.id, spaceID) ?? oldest)
            let visits = place.history.filter { $0.date > since }
            if let newest = visits.map(\.date).max(), let store = tabs.tree.dataStoreID(for: spaceID) {
                historyManager.importVisits(visits.compactMap { visit in
                    URL(string: visit.url).map { HistoryVisit(url: $0, title: visit.title, timestamp: visit.date, tabId: nil, profileId: store) }
                })
                AlborLandingMemory.rememberHistory(place.id, spaceID, newest)
                out.pages += visits.count
            }
        }

        let spare = starters.filter { !used.contains($0) }
        if let first = plan.lazy.compactMap({ out.spaces[$0.id] }).first, !spare.isEmpty {
            if window.spaceID.map(spare.contains) ?? true { tabs.setSpace(first, in: window) }
            spare.forEach { tabs.deleteSpace($0) }
        }
        return out
    }

    /// Adds `nodes` in order (`open` puts each on top, so last first). A folder already there is filled up rather than
    /// doubled, and where one can't go, its tabs go in its place.
    private func add(_ nodes: [AlborPlaceNode], into parent: Parent, have: Set<String>, window: BrowserWindowState, out: inout AlborLanded) {
        for node in nodes.reversed() {
            switch node {
            case let .tab(address, title, name):
                guard let url = URL(string: address), !have.contains(Self.landingKey(url)),
                      let id = tabs.open(url: url, in: window, placement: .background, parent: parent, title: title) else { continue }
                if case .favorites = parent { out.favorites += 1 } else { out.tabs += 1 }
                if let name { tabs.rename(id, name) }
            case let .folder(title, color, children):
                guard children.contains(where: { Self.isNew($0, have) }) else { continue }
                if let same = tabs.children(of: parent).first(where: { $0.isFolder && $0.live == nil && $0.displayTitle == title }) {
                    add(children, into: .folder(itemID: same.id), have: have, window: window, out: &out)
                } else if let id = tabs.createFolder(title: title, in: parent, after: nil) {
                    out.folders += 1
                    if let color = color.flatMap(AlborFolderColor.nearest) { AlborFolderColors.shared.set(color, for: id) }
                    add(children, into: .folder(itemID: id), have: have, window: window, out: &out)
                } else {
                    add(children, into: parent, have: have, window: window, out: &out)
                }
            }
        }
    }

    private static func isNew(_ node: AlborPlaceNode, _ have: Set<String>) -> Bool {
        switch node {
        case let .tab(url, _, _): URL(string: url).map { !have.contains(landingKey($0)) } ?? false
        case let .folder(_, _, children): children.contains { isNew($0, have) }
        }
    }

    /// One key for a page: no scheme, `www.` or closing slash. The path keeps its capitals, which tell pages apart.
    private static func landingKey(_ url: URL) -> String {
        var host = (url.host ?? "").lowercased(), path = url.path
        if host.hasPrefix("www.") { host.removeFirst(4) }
        while path.hasSuffix("/") { path.removeLast() }
        return host + (url.port.map { ":\($0)" } ?? "") + path + (url.query.map { "?" + $0 } ?? "") + (url.fragment.map { "#" + $0 } ?? "")
    }

    /// Bookmarks into Albor's own for a space, folder paths ("A › B") rebuilt, pages the space already has skipped.
    /// Returns how many were added.
    @discardableResult
    func importBookmarks(_ marks: [ChromeBookmark], into spaceID: UUID) -> Int {
        let store = AlborBookmarkStore.shared
        var have = Set(store.links(in: spaceID).compactMap { $0.url.map(AlborBookmarkStore.pageKey) })
        var folders: [String: UUID] = [:]
        func folder(for path: String?) -> UUID? {
            guard let path, !path.isEmpty else { return nil }
            if let id = folders[path] { return id }
            let names = path.components(separatedBy: " › ")
            let parent = folder(for: names.dropLast().joined(separator: " › "))
            let name = names.last ?? path
            let id = store.children(of: parent, in: spaceID).first { $0.isFolder && $0.title == name }?.id
                ?? store.addFolder(title: name, in: spaceID, folder: parent).id
            folders[path] = id
            return id
        }
        var added = 0
        for mark in marks {
            guard let url = URL(string: mark.url) else { continue }
            let key = AlborBookmarkStore.pageKey(url)
            guard !have.contains(key) else { continue }
            store.addLink(title: mark.title, url: url, in: spaceID, folder: folder(for: mark.folder))
            have.insert(key)
            added += 1
        }
        return added
    }
}
