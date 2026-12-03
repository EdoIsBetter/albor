// Licensed under GPL-3.0. See LICENSE.
//
//  AlborQueryMemory.swift
//  Albor
//
//  What the person searched for and which sites they typed, ranked by frecency: every use adds 1
//  to a score that halves every two weeks. So a search made daily outranks one made ten times last
//  year, and the omnibox learns without any setting. Local only (a file in Application Support),
//  never written from a private window, and cleared along with history.
//

import Foundation

@MainActor
public final class AlborQueryMemory {
    public static let shared = AlborQueryMemory()

    public enum Kind: String, Codable, Sendable { case search, host }

    struct Entry: Codable {
        var text: String        // as last typed (searches) or a bare host
        var kind: Kind
        var score: Double       // frecency at `last`
        var uses: Int
        var last: Date
    }

    /// A score halves over this long without use.
    static let halfLife: TimeInterval = 14 * 86_400
    /// Kept entries; the lowest scores go first.
    static let capacity = 500

    private var entries: [String: Entry] = [:]
    private let fileURL: URL?
    private var saveTask: Task<Void, Never>?

    init(fileURL: URL? = AlborQueryMemory.defaultFileURL()) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = saved
        }
    }

    nonisolated private static func defaultFileURL() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Nook", isDirectory: true)
            .appendingPathComponent("AlborQueryMemory.json")
    }

    // MARK: - Learning

    /// A search the person ran from the address field.
    public func recordSearch(_ query: String) {
        let text = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty, text.count <= 200 else { return }
        bump(key: "s:" + text.lowercased(), text: text, kind: .search)
    }

    /// A site the person typed or picked as an address (not a history row they clicked).
    public func recordHost(of url: URL) {
        guard url.scheme == "http" || url.scheme == "https",
              let host = AutofillRanking.host(for: url.absoluteString) else { return }
        bump(key: "h:" + host, text: host, kind: .host)
    }

    private func bump(key: String, text: String, kind: Kind, now: Date = Date()) {
        var entry = entries[key] ?? Entry(text: text, kind: kind, score: 0, uses: 0, last: now)
        entry.score = Self.decayed(entry.score, from: entry.last, to: now) + 1
        entry.uses += 1
        entry.last = now
        entry.text = text
        entries[key] = entry
        trim(now: now)
        save()
    }

    // MARK: - Recall

    /// Past searches matching `query` (at the start, or at the start of a later word), best first.
    /// The exact text typed is left out: the palette already shows it as its own row.
    public func searches(matching query: String, limit: Int, now: Date = Date()) -> [String] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return [] }
        return entries.values
            .filter { entry in
                guard entry.kind == .search else { return false }
                let text = entry.text.lowercased()
                return text != needle && (text.hasPrefix(needle) || text.contains(" " + needle))
            }
            .sorted { lhs, rhs in
                // A match at the very start beats one inside, then frecency.
                let l = lhs.text.lowercased().hasPrefix(needle), r = rhs.text.lowercased().hasPrefix(needle)
                if l != r { return l }
                return Self.decayed(lhs.score, from: lhs.last, to: now) > Self.decayed(rhs.score, from: rhs.last, to: now)
            }
            .prefix(limit)
            .map(\.text)
    }

    /// The typed host starting with `prefix` with the highest frecency.
    public func bestHost(prefix: String, now: Date = Date()) -> String? {
        guard AutofillRanking.isUsable(prefix: prefix) else { return nil }
        let needle = prefix.lowercased()
        return entries.values
            .filter { $0.kind == .host && $0.text.hasPrefix(needle) }
            .max { Self.decayed($0.score, from: $0.last, to: now) < Self.decayed($1.score, from: $1.last, to: now) }?
            .text
    }

    // MARK: - Forgetting

    /// Drops one past search (Shift-Delete on its row).
    public func forgetSearch(_ query: String) {
        let text = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard entries.removeValue(forKey: "s:" + text.lowercased()) != nil else { return }
        save()
    }

    /// Drops everything last used before `cutoff`, the way Clear History drops its rows.
    public func clear(before cutoff: Date) {
        let count = entries.count
        entries = entries.filter { $0.value.last >= cutoff }
        if entries.count != count { save() }
    }

    // MARK: - Internals

    static func decayed(_ score: Double, from: Date, to: Date) -> Double {
        let elapsed = max(0, to.timeIntervalSince(from))
        return score * pow(0.5, elapsed / halfLife)
    }

    private func trim(now: Date) {
        guard entries.count > Self.capacity else { return }
        let keep = entries.sorted {
            Self.decayed($0.value.score, from: $0.value.last, to: now) > Self.decayed($1.value.score, from: $1.value.last, to: now)
        }.prefix(Self.capacity)
        entries = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(entries) else { return }
        // Chained, so an older snapshot never lands after a newer one.
        let previous = saveTask
        saveTask = Task.detached(priority: .utility) {
            await previous?.value
            try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
