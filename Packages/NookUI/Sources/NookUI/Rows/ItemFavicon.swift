// Licensed under GPL-3.0. See LICENSE.
//
//  ItemFavicon.swift
//  NookUI
//
//  The favicon every row and tile draws, and the inline-rename state the rows and the
//  context menu share.
//

import SwiftUI
import NookTabsCore
import NookWeb

// MARK: - Rename State

/// The row being renamed inline. Shared so a context menu can start a rename on its row.
@MainActor
@Observable
final class SidebarRenameState {
    static let shared = SidebarRenameState()
    var itemID: UUID?
}

extension TabsController {
    /// Creates a "New Folder" under `parent` after `after` and starts renaming it inline.
    public func createFolderForRename(in parent: Parent, after: UUID?) {
        guard let folderID = createFolder(title: "New Folder", in: parent, after: after) else { return }
        if case .folder(let outer) = parent { openFolder(outer) }
        SidebarRenameState.shared.itemID = folderID
    }
}

// MARK: - Favicon

/// A row or tile favicon: the live page's, else the cached one for the item's host, else a globe.
public struct ItemFavicon: View {
    let item: Item
    let session: PageSession?
    @State private var cached: Image?
    /// Albor: Settings › Appearance › Tabs show › A letter.
    @AppStorage("albor.tabs.letter") private var showLetter = false

    public init(item: Item, session: PageSession?) {
        self.item = item
        self.session = session
    }

    public var body: some View {
        Group {
            // Albor: the Settings tab shows a gear.
            if (session?.url ?? item.url)?.absoluteString.hasPrefix("about:blank#albor-settings") == true {
                Image(systemName: "gearshape").resizable().scaledToFit().padding(1).foregroundStyle(.secondary)
            } else
            // A new tab shows the Albor mark, not whatever blank-page icon WebKit reports.
            if !showLetter, (session?.url ?? item.url)?.absoluteString.hasPrefix("about:blank") != true,
               // A session's placeholder globe is not an icon: only a real one shows, else the
               // brand fallback (initial tile or mark).
               let image = (session?.hasFavicon == true ? session?.favicon : nil) ?? cached {
                image.resizable().scaledToFit()
            } else {
                AlborFaviconFallback(url: session?.url ?? item.url)
            }
        }
            // Keyed on the session too: closing a pinned tab or favorite ends its page but keeps
            // the row, and the cached icon must be loaded then.
            .task(id: "\(item.url.flatMap(FaviconCache.key) ?? "")|\(session == nil)") {
                session?.ensureFaviconLoaded()
                guard let host = item.url.flatMap(FaviconCache.key),
                      let image = await FaviconCache.shared.cachedImage(for: host) else { return }
                cached = Image(platformImage: image)
            }
    }
}

/// Albor: what a tab shows before (or without) a favicon, in place of a grey globe. A new tab
/// shows the Albor mark; a site shows its initial on a warm neutral tile, so rows stay telling
/// apart at a glance.
public struct AlborFaviconFallback: View {
    let url: URL?
    public init(url: URL?) { self.url = url }

    public var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            if url == nil || url?.absoluteString.hasPrefix("about:blank") == true {
                Image("AlborMark")
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .foregroundStyle(.secondary)
                    .frame(width: side, height: side)
            } else {
                let shape = RoundedRectangle(cornerRadius: side * 0.25, style: .continuous)
                Text(initial)
                    .font(.system(size: side * 0.62, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(width: side, height: side)
                    .background(shape.fill(Color.primary.opacity(0.08)))
                    .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var initial: String {
        var host = url?.host() ?? url?.scheme ?? "?"
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host.first.map { String($0).uppercased() } ?? "?"
    }
}
