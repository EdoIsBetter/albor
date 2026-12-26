// Licensed under GPL-3.0. See LICENSE.
//
//  Arc.swift
//  Nook
//
//  Created by Maciek Bagiński on 29/09/2025.
//

import Foundation
#if canImport(NookSettings)
import NookSettings
#endif
#if canImport(NookTabsCore)
import NookTabsCore
#endif

// MARK: - Arc Models
struct ArcImportResult {
    var spaces: [ArcSpace] = []
    /// Favorites by Arc profile: "default" or the profile's directory name ("Profile 1").
    var favorites: [String: [ArcNode]] = [:]
    /// Profile names the person gave in Arc, by the same keys.
    var profileNames: [String: String] = [:]
    var routing = ArcRouting()
    var archive: [ArcArchivedItem] = []
}

/// A rule from `StorableLinkRouting.json` that Nook could express: a URL fragment sent to an Arc space.
struct ArcRoute: Equatable {
    let pattern: String
    let spaceID: String
}

struct ArcRouting {
    var routes: [ArcRoute] = []
    /// Rules of a shape Nook cannot hold: `matches`, profile or Little Arc targets, several conditions.
    var skipped = 0
}

struct ArcSpace {
    let id: String
    let title: String
    /// An emoji, or a symbol from Albor's icon picker.
    let emoji: String?
    let accentHex: String?
    /// Albor: the colours picked in Arc's theme editor, the space's own first, and the texture over them.
    var colors: [String] = []
    var grain: Double = 0
    var texture: String?
    let profile: String
    let pinned: [ArcNode]
    let unpinned: [ArcNode]
}

indirect enum ArcNode: Equatable {
    /// `customTitle` is a name the person (or Arc's tidy titles) gave the tab.
    case tab(url: String, title: String?, customTitle: String?)
    case folder(title: String, children: [ArcNode])
}

// MARK: - Parser

/// Reads `StorableSidebar.json` in sidebar order. Items, spaces and favorites containers are
/// flat `[key, value, key, value]` arrays; the tree comes from each item's `childrenIds`.
func parseArcSidebarData(_ data: Data) throws -> ArcImportResult {
    let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let containers = (root?["sidebar"] as? [String: Any])?["containers"] as? [[String: Any]] ?? []
    // Albor: the fullest, since an odd window can have a container of its own ahead of the sidebar's.
    guard let container = containers.filter({ $0["spaces"] != nil }).reversed().max(by: { list($0["spaces"]).count < list($1["spaces"]).count }) else { return ArcImportResult() }

    var items: [String: [String: Any]] = [:]
    var inside: [String: [String]] = [:]   // Albor: some files name only an item's parent, and leave the parent out
    for case let item as [String: Any] in list(container["items"]) {
        guard let id = item["id"] as? String else { continue }
        items[id] = item
        if let parent = item["parentID"] as? String { inside[parent, default: []].append(id) }
    }

    var visited = Set<String>()
    func nodes(_ ids: [String]) -> [ArcNode] {
        ids.flatMap { id -> [ArcNode] in
            guard visited.insert(id).inserted, let item = items[id],
                  let data = item["data"] as? [String: Any] else { return [] }
            let name = (item["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let children = nodes(item["childrenIds"] as? [String] ?? [])
            if let tab = data["tab"] as? [String: Any] {
                let url = [tab["savedURL"], tab["currentURL"]].lazy.compactMap { $0 as? String }.first { !$0.isEmpty }
                guard let url else { return children }
                let saved = tab["savedTitle"] as? String
                // A tab's own children follow it.
                return [.tab(url: url, title: saved, customTitle: name == saved ? nil : name)] + children
            }
            if data["list"] != nil { return [.folder(title: name ?? "", children: children)] }
            // Split views and any grouping Nook has no counterpart for keep their tabs in place.
            return children
        }
    }
    func contents(_ containerID: String?) -> [ArcNode] {
        guard let containerID else { return [] }
        return nodes(items[containerID]?["childrenIds"] as? [String] ?? inside[containerID] ?? [])
    }

    var result = ArcImportResult()
    // Some files keep favorites only in the sync mirror.
    let mirror = (((root?["sidebarSyncState"] as? [String: Any])?["container"] as? [String: Any])?["value"] as? [String: Any])
    let favorites = pairs(container["topAppsContainerIDs"])
    for (profile, containerID) in favorites.isEmpty ? pairs(mirror?["topAppsContainerIDs"]) : favorites {
        result.favorites[profile, default: []] += contents(containerID)
    }
    // Albor: a profile the list leaves out can still have its favourites' container among the items.
    for case let item as [String: Any] in list(container["items"]) {
        guard let kind = ((item["data"] as? [String: Any])?["itemContainer"] as? [String: Any])?["containerType"] as? [String: Any],
              let top = kind["topApps"] as? [String: Any], let profile = top["_0"].flatMap(key),
              result.favorites[profile] == nil else { continue }
        result.favorites[profile] = contents(item["id"] as? String)
    }
    for case let space as [String: Any] in list(container["spaces"]) {
        let sections = Dictionary(pairs(space["containerIDs"] ?? space["newContainerIDs"]), uniquingKeysWith: { a, _ in a })
        let custom = space["customInfo"] as? [String: Any]
        let midTone = ((custom?["windowTheme"] as? [String: Any])?["primaryColorPalette"] as? [String: Any])?["midTone"]
        let look = arcTheme(custom?["windowTheme"])
        result.spaces.append(ArcSpace(
            id: space["id"] as? String ?? "",
            title: space["title"] as? String ?? "",
            emoji: arcIcon(custom?["iconType"] as? [String: Any]),
            accentHex: look.colors.first ?? hex(midTone as? [String: Any]),
            colors: look.colors, grain: look.grain, texture: look.texture,
            profile: space["profile"].flatMap(key) ?? "default",
            pinned: contents(sections["pinned"]),
            unpinned: contents(sections["unpinned"])
        ))
    }
    return result
}

/// Objects from an `[id, object, id, object]` array, or from an object keyed by id.
private func list(_ value: Any?) -> [Any] {
    (value as? [Any]) ?? (value as? [String: Any]).map { Array($0.values) } ?? []
}

/// Chrome Web Store ids of the extensions a Chromium profile has enabled, from its
/// `Preferences` and `Secure Preferences` files. Arc's own and Chromium's built-in ones are left out.
func parseChromiumExtensionIDs(_ preferenceFiles: [Data]) -> [String] {
    var ids: [String] = []
    for data in preferenceFiles {
        let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let settings = (root?["extensions"] as? [String: Any])?["settings"] as? [String: Any] ?? [:]
        for (id, value) in settings.sorted(by: { $0.key < $1.key }) {
            guard let entry = value as? [String: Any], entry["from_webstore"] as? Bool == true,
                  (entry["disable_reasons"] as? [Any] ?? []).isEmpty, entry["state"] as? Int != 0,
                  !ids.contains(id) else { continue }
            ids.append(id)
        }
    }
    return ids
}

/// `[key, id, key, id]`, as in a space's `containerIDs` or `topAppsContainerIDs`.
private func pairs(_ value: Any?) -> [(String, String)] {
    let array = value as? [Any] ?? []
    return stride(from: 0, to: array.count - 1, by: 2).compactMap { i in
        guard let key = key(array[i]), let id = array[i + 1] as? String else { return nil }
        return (key, id)
    }
}

/// A string (`"pinned"`), a tagged object (`{"pinned": {}}`, `{"default": true}`), or a custom
/// profile, keyed by its directory (`{"custom": {"_0": {"directoryBasename": "Profile 1"}}}`).
private func key(_ value: Any) -> String? {
    if let string = value as? String { return string }
    guard let tagged = value as? [String: Any], let tag = tagged.keys.first else { return nil }
    let profile = (tagged["custom"] as? [String: Any])?["_0"] as? [String: Any]
    return profile?["directoryBasename"] as? String ?? tag
}

/// Arc stores extended sRGB, so components can fall outside 0...1.
private func hex(_ color: [String: Any]?) -> String? {
    guard let color, let r = color["red"] as? Double, let g = color["green"] as? Double,
          let b = color["blue"] as? Double else { return nil }
    let byte = { (v: Double) in Int((min(max(v, 0), 1) * 255).rounded()) }
    return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
}

/// Albor: a space's icon: an emoji, or one of the 56 on Arc's Icon tab as the picker's own symbol for the same thing
/// (the matching emoji where it has none). Nil where there is none, or one this can't read.
/// Arc's names come from Cra (ArcSpaceIcon.swift), MIT License, Copyright (c) 2026 Victor Kildahl.
func arcIcon(_ type: [String: Any]?) -> String? {
    if let emoji = type?["emoji_v2"] as? String, !emoji.isEmpty { return emoji }
    if let code = type?["emoji"] as? Int, let scalar = Unicode.Scalar(UInt32(clamping: code)) { return String(Character(scalar)) }
    return (type?["icon"] as? String).flatMap { arcIcons[$0] }
}

let arcIcons = [
    "star": "star", "bookmark": "bookmark", "heart": "heart", "flag": "flag", "flash": "bolt", "triangle": "🔺", "medical": "cross.case",
    "notifications": "bell", "bulb": "lightbulb", "shapes": "scribble", "grid": "square.grid.3x3", "apps": "square.grid.3x3",
    "layers": "books.vertical", "server": "cpu", "albums": "books.vertical", "copy": "doc.text", "folder": "folder",
    "fileTrayFull": "tray.full", "calendar": "calendar", "mail": "envelope", "checkbox": "checklist", "document": "doc.text",
    "book": "book", "chatBubbleEllipses": "bubble.left", "people": "person.2", "terminal": "terminal",
    "construction": "wrench.and.screwdriver", "square": "⬜", "egg": "🥚", "moon": "moon", "sunny": "sun.max", "planet": "🪐",
    "leaf": "leaf", "cloud": "cloud", "paw": "pawprint", "bag": "bag", "gift": "gift", "bed": "🛏️", "restaurant": "fork.knife",
    "barbell": "dumbbell", "airplane": "airplane", "musicalNote": "music.note", "colorPallete": "paintpalette", "video": "video",
    "bandage": "bandage", "code": "chevron.left.forwardslash.chevron.right", "baseball": "⚾", "cloudOutline": "cloud", "map": "map",
    "bonfire": "flame", "pizza": "🍕", "skull": "💀", "receipt": "📜", "thumbsUp": "hand.thumbsup", "train": "tram",
    "rss": "newspaper", "search": "binoculars", "github": "chevron.left.forwardslash.chevron.right",
]

/// Albor: a space's colours as Arc's theme editor holds them, under background.single._0.style.color._0: one
/// colour, or a gradient of two or three. Arc's own shades of them (overlayColors, the palettes) are left out.
/// The rule comes from Yab (TabImport.swift), Apache License 2.0, Copyright 2026 Serafim Korablev.
func arcTheme(_ raw: Any?) -> (colors: [String], grain: Double, texture: String?) {
    let style = ["background", "single", "_0", "style", "color", "_0"].reduce(raw as? [String: Any]) { $0?[$1] as? [String: Any] }
    func part(_ name: String) -> [String: Any]? { (style?[name] as? [String: Any])?["_0"] as? [String: Any] }
    let single = part("blendedSingleColor"), gradient = part("blendedGradient")
    let found = single.map { [$0["color"]] } ?? (gradient?["baseColors"] as? [Any] ?? []).map { Optional($0) }
    var colors: [String] = []
    for case let color as [String: Any] in found where (color["alpha"] as? Double ?? 1) > 0 {
        if let one = hex(color), !colors.contains(one), colors.count < 3 { colors.append(one) }
    }
    let modifiers = (single ?? gradient)?["modifiers"] as? [String: Any]
    let texture = modifiers?["overlay"] as? String ?? "grain", grain = min(1, max(0, modifiers?["noiseFactor"] as? Double ?? 0))
    guard !colors.isEmpty, grain > 0, texture != "none" else { return (colors, 0, nil) }
    return (colors, grain, texture)
}

// MARK: - Air Traffic Control

func parseArcLinkRouting(_ data: Data) -> ArcRouting {
    let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    var routing = ArcRouting()
    for case let rule as [String: Any] in root?["rules"] as? [Any] ?? [] {
        let parts = rule["sourceComponents"] as? [[String: Any]] ?? []
        let match = (parts.first?["componentType"] as? [String: Any])?["urlMatch"] as? [String: Any]
        let target = (((rule["destination"] as? [String: Any])?["space"] as? [String: Any])?["_0"] as? [String: Any])?["space"] as? [String: Any]
        guard parts.count == 1, (match?["_0"] as? [String: Any])?.keys.first == "contains",
              let pattern = match?["_1"] as? String, let spaceID = target?["_0"] as? String
        else { routing.skipped += 1; continue }
        routing.routes.append(ArcRoute(pattern: pattern, spaceID: spaceID))
    }
    return routing
}

/// Nook rules for the routes whose pattern is a host with an optional path and whose space came in.
/// A rule with the same domain and path as one in `existing` or earlier in the list is dropped, whatever its space.
func arcSiteRules(_ routing: ArcRouting, spaceIDs: [String: UUID], existing: [SiteRoutingRule])
    -> (rules: [SiteRoutingRule], skipped: Int) {
    var all = existing, added: [SiteRoutingRule] = [], skipped = routing.skipped
    for route in routing.routes {
        var text = route.pattern.trimmingCharacters(in: .whitespaces)
        for scheme in ["https://", "http://"] where text.lowercased().hasPrefix(scheme) { text.removeFirst(scheme.count) }
        let (rawHost, path) = text.firstIndex(of: "/").map { (String(text[..<$0]), String(text[$0...])) } ?? (text, "")
        let host = rawHost.lowercased()
        let hostOK = host.range(of: #"^([a-z0-9-]+\.)+[a-z0-9-]+$"#, options: .regularExpression) != nil
        let pathOK = path.range(of: #"^(/[A-Za-z0-9._~%/-]*)?$"#, options: .regularExpression) != nil
        guard hostOK, pathOK, let space = spaceIDs[route.spaceID] else { skipped += 1; continue }
        let rule = SiteRoutingRule(domain: host, pathPrefix: path.count > 1 ? path : nil, targetSpaceId: space)
        if all.contains(where: { $0.domain == rule.domain && $0.pathPrefix == rule.pathPrefix }) { continue }
        all.append(rule)
        added.append(rule)
    }
    return (added, skipped)
}

// MARK: - Archive

/// A tab from `StorableArchiveItems.json` that Arc closed out of a space.
struct ArcArchivedItem: Equatable {
    let spaceID: String
    let url: String
    let title: String
    let archivedAt: Date
    let auto: Bool
}

/// Archived tabs from `StorableArchiveItems.json`. Only items from a space are kept; Little Arc,
/// standalone sidebar and unknown sources are dropped.
func parseArcArchive(_ data: Data) -> [ArcArchivedItem] {
    let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    return list(root?["items"]).compactMap { value in
        guard let item = value as? [String: Any],
              let spaceID = (((item["source"] as? [String: Any])?["space"] as? [String: Any])?["_0"]) as? String,
              let seconds = item["archivedAt"] as? Double,
              let sidebar = item["sidebarItem"] as? [String: Any],
              let tab = (sidebar["data"] as? [String: Any])?["tab"] as? [String: Any],
              let url = [tab["savedURL"], tab["currentURL"]].lazy.compactMap({ $0 as? String }).first(where: { !$0.isEmpty })
        else { return nil }
        let saved = tab["savedTitle"] as? String
        let name = (sidebar["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return ArcArchivedItem(spaceID: spaceID, url: url, title: name ?? saved ?? "",
                               archivedAt: Date(timeIntervalSinceReferenceDate: seconds),
                               auto: item["reason"].flatMap(key) == "auto")
    }
}

/// Archive entries for items from imported spaces, within the Archive's retention, with an http(s)
/// URL and not already in `existing` (same URL and time).
func arcArchiveEntries(_ items: [ArcArchivedItem], spaceIDs: [String: UUID], existing: [ArchiveEntry], now: Date = Date()) -> [ArchiveEntry] {
    let cutoff = now.addingTimeInterval(-Double(Archive.retentionDays) * 86_400)
    return items.compactMap { item in
        guard item.archivedAt >= cutoff, let space = spaceIDs[item.spaceID],
              let url = URL(string: item.url), ["http", "https"].contains(url.scheme?.lowercased()),
              !existing.contains(where: { $0.url == url && $0.archivedAt == item.archivedAt })
        else { return nil }
        return ArchiveEntry(spaceID: space, title: item.title, url: url, archivedAt: item.archivedAt, reason: item.auto ? .auto : .closed)
    }
}

/// "4 spaces, 87 tabs, 12 folders, 3 Air Traffic Control rules and 14 archived tabs.", leaving out zero counts.
func arcImportSummary(spaces: Int, tabs: Int, folders: Int, rules: Int, archived: Int) -> String {
    let parts = [(spaces, "space"), (tabs, "tab"), (folders, "folder"), (rules, "Air Traffic Control rule"), (archived, "archived tab")]
        .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
    guard let last = parts.last else { return "" }
    return (parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " : "") + last + "."
}
