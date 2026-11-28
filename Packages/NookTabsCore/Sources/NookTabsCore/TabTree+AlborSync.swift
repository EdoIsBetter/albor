// Licensed under GPL-3.0. See LICENSE.
//
//  TabTree+AlborSync.swift
//  Albor
//
//  Folder sync's merge (Settings › General › Sync, the Search benchmark's "Sync Macs through a
//  folder"). What syncs is what Nook already calls synced: spaces, and the favorites and pinned
//  sections with their folders. Open tabs stay on each Mac. Every record carries `modifiedAt`
//  and, once deleted, `deletedAt`, so a merge is per record: the newer one wins, a deletion
//  included, and records only one side has are added. Nothing is removed outright.
//

import Foundation

/// The synced part of a tree, deleted records included, as one Mac writes it.
public struct AlborSyncSnapshot: Codable, Equatable, Sendable {
    public var spaces: [SpaceRecord]
    public var items: [Item]

    public init(spaces: [SpaceRecord], items: [Item]) {
        self.spaces = spaces
        self.items = items
    }
}

extension TabTree {
    /// The section an item belongs to, walking up through folders (deleted ones too).
    func alborRootSection(of id: UUID) -> Parent? {
        var current = items[id]
        var hops = 0
        while let item = current, hops <= Self.maxFolderDepth + 2 {
            guard case .folder(let folderID) = item.parent else { return item.parent }
            current = items[folderID]
            hops += 1
        }
        return nil
    }

    private func alborIsSynced(_ id: UUID) -> Bool {
        switch alborRootSection(of: id) {
        case .favorites?, .pinned?: return true
        default: return false
        }
    }

    /// Spaces and the favorites and pinned sections, deletions included, in a stable order.
    public func alborSyncSnapshot() -> AlborSyncSnapshot {
        AlborSyncSnapshot(
            spaces: spaces.values.sorted { $0.id.uuidString < $1.id.uuidString },
            items: items.values.filter { alborIsSynced($0.id) }.sorted { $0.id.uuidString < $1.id.uuidString })
    }

    /// Takes every remote record that is new here or changed later than ours. Returns the change
    /// (the values before), empty when nothing was newer.
    public mutating func alborMerge(_ remote: AlborSyncSnapshot) -> Change {
        var change = Change()
        for space in remote.spaces {
            if let local = spaces[space.id] {
                guard space.modifiedAt > local.modifiedAt else { continue }
                change.spaces[space.id] = local
            } else {
                change.spaces.updateValue(nil, forKey: space.id)
            }
            spaces[space.id] = space
        }
        for item in remote.items {
            if let local = items[item.id] {
                guard item.modifiedAt > local.modifiedAt else { continue }
                change.items[item.id] = local
            } else {
                change.items.updateValue(nil, forKey: item.id)
            }
            items[item.id] = item
        }
        return change
    }
}
