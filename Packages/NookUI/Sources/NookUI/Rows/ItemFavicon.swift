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

/// A row or tile favicon: the live page's, else the cached one for the item's page (else its
/// host's), else a globe.
/// Albor (owner, 19 Dec 2026): drawn from a bitmap resampled once to the exact pixels of its
/// frame on this screen, so a 16 pt row and a 20 pt tile are both sharp.
public struct ItemFavicon: View {
    let item: Item
    let session: PageSession?
    @State private var cached: PlatformImage?
    @Environment(\.displayScale) private var displayScale
    /// Albor: Settings › Appearance › Tabs show › A letter.
    @AppStorage("albor.tabs.letter") private var showLetter = false

    public init(item: Item, session: PageSession?) {
        self.item = item
        self.session = session
    }

    public var body: some View {
        Group {
            // Albor: the Settings tab shows a gear.
            if (session?.url ?? item.url).map(AlborPageMarker.restored)?.absoluteString.hasPrefix("about:blank#albor-settings") == true {
                Image(systemName: "gearshape").resizable().scaledToFit().padding(1).foregroundStyle(.secondary)
            } else
            if (session?.url ?? item.url).map(AlborPageMarker.restored)?.absoluteString.hasPrefix("about:blank#albor-artifact-") == true {
                Image(systemName: "chart.bar.doc.horizontal").resizable().scaledToFit().padding(1).foregroundStyle(.secondary)
            } else
            // A new tab shows the Albor mark, not whatever blank-page icon WebKit reports.
            if !showLetter, (session?.url ?? item.url)?.absoluteString.hasPrefix("about:blank") != true,
               // A session's placeholder globe is not an icon: only a real one shows, else the
               // brand fallback (initial tile or mark).
               let bitmap = (session?.hasFavicon == true ? session?.faviconBitmap : nil) ?? cached {
                AlborSharpFavicon(bitmap: bitmap, scale: displayScale)
            } else {
                AlborFaviconFallback(url: session?.url ?? item.url)
            }
        }
            // Keyed on the session too: closing a pinned tab or favorite ends its page but keeps
            // the row, and the cached icon must be loaded then.
            .task(id: "\(item.url.flatMap(FaviconCache.pageKey) ?? "")|\(session == nil)") {
                session?.ensureFaviconLoaded()
                guard let url = item.url, let image = await FaviconCache.shared.cachedImage(forPage: url) else { return }
                cached = image
            }
    }
}

/// Albor (19 Dec 2026): a site icon at exactly its frame's pixels (points × the screen's scale).
public struct AlborSharpFavicon: View {
    let bitmap: PlatformImage
    let scale: CGFloat
    public init(bitmap: PlatformImage, scale: CGFloat) { self.bitmap = bitmap; self.scale = scale }
    @Environment(\.colorScheme) private var colorScheme

    public var body: some View {
        GeometryReader { geo in
            let pixels = Int((min(geo.size.width, geo.size.height) * scale).rounded())
            Image(platformImage: AlborFaviconPixels.exact(bitmap, pixels: pixels))
                .resizable()
                // Albor (owner, 22 Dec 2026): a black glyph can't be seen on a dark space, so there it is drawn light.
                .renderingMode(colorScheme == .dark && AlborFaviconPixels.isDarkGlyph(bitmap) ? .template : .original)
                .interpolation(.high)
                .foregroundStyle(Color.white.opacity(0.85))
                .scaledToFit()
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Albor: what a tab shows before (or without) a favicon, in place of a grey globe. A new tab
/// shows the Albor mark; a site shows its initial on a warm neutral tile, so rows stay telling
/// apart at a glance.
public struct AlborFaviconFallback: View {
    @Environment(\.colorScheme) private var colorScheme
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
                    .foregroundStyle(colorScheme == .dark ? AnyShapeStyle(Color.white.opacity(0.85)) : AnyShapeStyle(.secondary))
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
