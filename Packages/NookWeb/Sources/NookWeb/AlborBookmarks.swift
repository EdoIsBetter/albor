// Licensed under GPL-3.0. See LICENSE.
//
//  AlborBookmarks.swift
//  Albor
//
//  Real bookmarks (docs/albor/bookmarks-spec.md): links and folders kept apart from tabs, per
//  space, in a file of their own that folder sync carries. Every record keeps the time it last
//  changed, and a deletion stays as a tombstone, so two Macs merge record by record with the
//  newest winning, as the tab sync does.
//

import Foundation
import Observation

/// One bookmark or folder. `url` is nil for a folder.
public struct AlborBookmark: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var spaceID: UUID
    /// The folder holding it; nil at the space's top level.
    public var parentID: UUID?
    public var title: String
    public var url: URL?
    /// Position among its siblings (fractional, so a move rewrites one record).
    public var order: Double
    public var modifiedAt: Date
    public var deleted: Bool

    public var isFolder: Bool { url == nil }

    public init(id: UUID = UUID(), spaceID: UUID, parentID: UUID?, title: String, url: URL?,
                order: Double, modifiedAt: Date = Date(), deleted: Bool = false) {
        self.id = id; self.spaceID = spaceID; self.parentID = parentID; self.title = title
        self.url = url; self.order = order; self.modifiedAt = modifiedAt; self.deleted = deleted
    }
}

@MainActor
@Observable
public final class AlborBookmarkStore {
    public static let shared = AlborBookmarkStore()

    /// Settings › General: show every space's bookmarks together, one folder per space.
    public static let mergedKey = "albor.bookmarks.merged"
    public static var isMerged: Bool { UserDefaults.standard.bool(forKey: mergedKey) }

    /// All records, tombstones included (sync needs them). Read through the accessors below.
    public private(set) var records: [UUID: AlborBookmark] = [:]
    private let fileURL: URL?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(fileURL: URL? = AlborBookmarkStore.defaultFileURL()) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([AlborBookmark].self, from: data) {
            records = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0) })
        }
    }

    nonisolated private static func defaultFileURL() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Nook", isDirectory: true)
            .appendingPathComponent("AlborBookmarks.json")
    }

    // MARK: - Reading

    /// The live children of a folder (or of the space's top level), in order.
    public func children(of parentID: UUID?, in spaceID: UUID) -> [AlborBookmark] {
        records.values
            .filter { !$0.deleted && $0.spaceID == spaceID && $0.parentID == parentID }
            .sorted { $0.order == $1.order ? $0.title < $1.title : $0.order < $1.order }
    }

    /// Every live link in a space (or in all spaces), for search and suggestions.
    public func links(in spaceID: UUID?) -> [AlborBookmark] {
        records.values.filter { !$0.deleted && !$0.isFolder && (spaceID == nil || $0.spaceID == spaceID) }
    }

    /// The bookmark for this page in the space (any space when merged), if there is one.
    public func bookmark(for url: URL, in spaceID: UUID?) -> AlborBookmark? {
        let key = Self.pageKey(url)
        let scope = Self.isMerged ? nil : spaceID
        return links(in: scope).first { $0.url.map(Self.pageKey) == key }
    }

    /// Links whose title or address holds every word of `query`, best first.
    public func search(_ query: String, in spaceID: UUID?, limit: Int = 50) -> [AlborBookmark] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard limit > 0, !words.isEmpty else { return [] }
        let scope = Self.isMerged ? nil : spaceID
        // Suggestions need only three or four results. Compute each rank once and
        // keep ties in the same traversal order as the stable full-list sort.
        typealias Hit = (mark: AlborBookmark, rank: (urlOnly: Int, length: Int))
        var hits: [Hit] = []
        let suggestions = limit <= 4
        for mark in records.values {
            guard !mark.deleted, let url = mark.url, scope == nil || mark.spaceID == scope else { continue }
            // Once the shortlist is all title matches, no URL-only hit can displace one.
            if suggestions, hits.count == limit, let worst = hits.last,
               worst.rank.urlOnly == 0, mark.title.count >= worst.rank.length { continue }
            let title = mark.title.lowercased()
            let haystack = title + " " + url.absoluteString.lowercased()
            guard words.allSatisfy(haystack.contains) else { continue }
            let hit: Hit = (mark, (words.allSatisfy(title.contains) ? 0 : 1, mark.title.count))
            if suggestions {
                if hits.count == limit {
                    guard hit.rank < hits[limit - 1].rank else { continue }
                    hits.removeLast()
                }
                let index = hits.firstIndex { hit.rank < $0.rank } ?? hits.endIndex
                hits.insert(hit, at: index)
            } else {
                hits.append(hit)
            }
        }
        if !suggestions { hits.sort { $0.rank < $1.rank } }
        return hits.prefix(limit).map { $0.mark }
    }

    /// The folder path of a record ("Work › Recipes"), for display.
    public func path(of id: UUID) -> [AlborBookmark] {
        var out: [AlborBookmark] = []
        var current = records[id]?.parentID
        while let id = current, let folder = records[id], !folder.deleted {
            out.insert(folder, at: 0)
            current = folder.parentID
        }
        return out
    }

    // MARK: - Changing

    @discardableResult
    public func addLink(title: String, url: URL, in spaceID: UUID, folder: UUID? = nil, at index: Int? = nil) -> AlborBookmark {
        insert(AlborBookmark(spaceID: spaceID, parentID: folder, title: title.isEmpty ? (url.host ?? url.absoluteString) : title,
                             url: url, order: 0), at: index)
    }

    @discardableResult
    public func addFolder(title: String, in spaceID: UUID, folder: UUID? = nil, at index: Int? = nil) -> AlborBookmark {
        insert(AlborBookmark(spaceID: spaceID, parentID: folder, title: title, url: nil, order: 0), at: index)
    }

    public func rename(_ id: UUID, to title: String) {
        update(id) { $0.title = title }
    }

    public func setURL(_ id: UUID, to url: URL) {
        update(id) { $0.url = url }
    }

    /// Moves a record into `folder` (nil: the space's top level) at `index` (nil: the end).
    public func move(_ id: UUID, to folder: UUID?, in spaceID: UUID, at index: Int? = nil) {
        guard var mark = records[id], folder != id, !(folder.map { isDescendant($0, of: id) } ?? false) else { return }
        mark.spaceID = spaceID
        mark.parentID = folder
        mark.order = order(at: index, among: children(of: folder, in: spaceID).filter { $0.id != id })
        mark.modifiedAt = Date()
        records[id] = mark
        if mark.isFolder { moveDescendants(of: id, to: spaceID) }
        save()
    }

    /// Deletes a record and everything inside it (kept as tombstones for sync). Returns the ids it deleted,
    /// so a caller can put them back with `restore`.
    @discardableResult
    public func delete(_ id: UUID) -> [UUID] {
        let now = Date()
        let targets = [id] + descendants(of: id)
        for target in targets {
            guard var mark = records[target] else { continue }
            mark.deleted = true
            mark.modifiedAt = now
            records[target] = mark
        }
        save()
        return targets
    }

    /// Puts back records `delete` removed (the tombstone is lifted; a newer change wins on the other Mac).
    public func restore(_ ids: [UUID]) {
        let now = Date()
        for id in ids {
            guard var mark = records[id], mark.deleted else { continue }
            mark.deleted = false
            mark.modifiedAt = now
            records[id] = mark
        }
        save()
    }

    /// How many live links and folders sit inside a folder, at any depth.
    public func contentCount(of id: UUID) -> (links: Int, folders: Int) {
        let inside = descendants(of: id).compactMap { records[$0] }
        return (inside.filter { !$0.isFolder }.count, inside.filter(\.isFolder).count)
    }

    // MARK: - Sync

    /// Every record, tombstones included, for this Mac's sync file.
    public func syncRecords() -> [AlborBookmark] { Array(records.values) }

    /// Folds in another Mac's records: per record, the newer change wins.
    public func merge(_ remote: [AlborBookmark]) {
        var changed = false
        for mark in remote where (records[mark.id]?.modifiedAt ?? .distantPast) < mark.modifiedAt {
            records[mark.id] = mark
            changed = true
        }
        if changed { save() }
    }

    // MARK: - Internals

    private func insert(_ mark: AlborBookmark, at index: Int?) -> AlborBookmark {
        var mark = mark
        mark.order = order(at: index, among: children(of: mark.parentID, in: mark.spaceID))
        records[mark.id] = mark
        save()
        return mark
    }

    private func update(_ id: UUID, _ change: (inout AlborBookmark) -> Void) {
        guard var mark = records[id] else { return }
        change(&mark)
        mark.modifiedAt = Date()
        records[id] = mark
        save()
    }

    /// A position between the neighbours at `index` (the end when nil or past it).
    private func order(at index: Int?, among siblings: [AlborBookmark]) -> Double {
        guard let index, index < siblings.count else { return (siblings.last?.order ?? 0) + 1 }
        let next = siblings[max(index, 0)].order
        let previous = index > 0 ? siblings[index - 1].order : next - 2
        return (previous + next) / 2
    }

    private func descendants(of id: UUID) -> [UUID] {
        let kids = records.values.filter { $0.parentID == id && !$0.deleted }.map(\.id)
        return kids + kids.flatMap(descendants)
    }

    private func isDescendant(_ candidate: UUID, of id: UUID) -> Bool {
        candidate == id || descendants(of: id).contains(candidate)
    }

    private func moveDescendants(of id: UUID, to spaceID: UUID) {
        for child in descendants(of: id) {
            guard var mark = records[child], mark.spaceID != spaceID else { continue }
            mark.spaceID = spaceID
            mark.modifiedAt = Date()
            records[child] = mark
        }
    }

    /// One key for a page however its URL was written: no scheme, `www.` or trailing slash.
    public static func pageKey(_ url: URL) -> String {
        var key = (url.host ?? "") + url.path + (url.query.map { "?" + $0 } ?? "")
        if key.hasPrefix("www.") { key.removeFirst(4) }
        if key.hasSuffix("/") { key.removeLast() }
        return key.lowercased()
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(Array(records.values)) else { return }
        // Chained, so an older snapshot never lands after a newer one.
        let previous = saveTask
        saveTask = Task.detached(priority: .utility) {
            await previous?.value
            try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
