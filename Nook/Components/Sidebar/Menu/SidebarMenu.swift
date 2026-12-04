// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarMenu.swift
//  Nook
//
//  Created by Maciek Bagiński on 23/09/2025.
//

import AppKit
import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

struct SidebarMenu: View {
    @Environment(BrowserWindowState.self) private var windowState
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(\.nookSettings) var nookSettings

    var body: some View {
        // Albor (wireframe sketch B): back + "Library" beside the window buttons, the four sections
        // in one segmented well under it, and the section's list at the panel's full width.
        // Geometry (pt): header row 12–42 starting right of the tray (12 + 76 + 8 = 96); well
        // 54–90 (36 r16, segments r14 at 2 in); the list starts at 90, its own 8 above its search.
        VStack(alignment: .leading, spacing: 0) {
            header
                .frame(height: AlborTray.height)
                .padding(.top, AlborTray.trayTop(inCard: false))
                .padding(.leading, nookSettings.sidebarPosition == .left ? AlborTray.origin + AlborTray.width + 8 : AlborTray.origin)
            AlborLibrarySegments()
                .frame(maxWidth: AlborLibraryMetrics.maxWellWidth, alignment: .leading)
                .padding(.top, 12)
                .padding(.horizontal, AlborTray.origin)
            Group {
                switch windowState.sidebarMenuSelectedTab {
                case .history:
                    SidebarMenuHistoryTab().padding(.horizontal, AlborLibraryMetrics.listInset)
                case .downloads:
                    SidebarMenuDownloadsTab().padding(.horizontal, AlborLibraryMetrics.listInset)
                case .spaces:
                    // Its cards carry 12 of their own (card edge lands at 14): pull up 6 to meet the 8 gap.
                    SidebarMenuSpacesTab(onOpenSpace: openSpace, onNewSpace: newSpace).padding(.top, -6)
                case .archive:
                    SidebarMenuArchiveTab(onRestore: close).padding(.horizontal, AlborLibraryMetrics.listInset)
                case .bookmarks:
                    SidebarMenuBookmarksTab(onOpen: close).padding(.horizontal, AlborLibraryMetrics.listInset)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 2) {
            Button(action: close) { Label { Text("Back") } icon: { AlborIcon(.back) } }
                .labelStyle(.iconOnly)
                .buttonStyle(NookIconButtonStyleAlbor())
                .help("Back to tabs")
            Text("Library")
                .font(NookDesign.Font.label)
        }
    }

    private func close() {
        LibraryMotion.close(windowState)
    }

    private func openSpace(_ id: UUID) {
        close()
        withAnimation(NookDesign.Motion.standard) {
            browserManager.tabs.setSpace(id, in: windowState)
        }
    }

    private func newSpace() {
        close()
        withAnimation(NookDesign.Motion.standard) {
            windowState.spaceDraftTheme = .randomPreset()
        }
    }

}

enum AlborLibraryMetrics {
    static let well: CGFloat = 36
    static let wellRadius: CGFloat = 16
    static let wellInset: CGFloat = 2
    /// The width the well has in the narrowest library (417 − 12 × 2), kept in wider ones (Spaces is
    /// 840), so the open section never stretches.
    static let maxWellWidth: CGFloat = 393
    /// The lists pad their search 8 in; 4 more puts it on the well's edges (12 from the panel).
    static let listInset: CGFloat = 4
    /// Option A: a section shown as its icon alone, 40 × 32 (r14 in the r16 well, 2 in).
    static let iconSegment: CGFloat = 40
    /// Between segments: the same 2 as the well's inset, for an even rhythm.
    static let segmentGap: CGFloat = 2
}

/// The library's sections in one well (brand: a fixed group of 2+ controls), the chosen one raised.
private struct AlborLibrarySegments: View {
    @Environment(BrowserWindowState.self) private var windowState
    /// The raised pill glides from section to section (owner's pick, sketch library-nav-2 option A).
    @Namespace private var pill

    private var sections: [(NookWeb.SidebarMenuTab, String, AlborIconName)] {
        var all: [(NookWeb.SidebarMenuTab, String, AlborIconName)] = [(.bookmarks, "Bookmarks", .bookmark), (.history, "History", .clock)]
        if !windowState.isIncognito { all.append((.archive, "Archive", .archive)) }
        all += [(.spaces, "Spaces", .spaces), (.downloads, "Downloads", .download)]
        return all
    }

    var body: some View {
        // Icon sections at a fixed 40; the open one takes the rest of the well, its name centred.
        HStack(spacing: AlborLibraryMetrics.segmentGap) {
            ForEach(sections, id: \.0) { tab, title, icon in
                AlborLibrarySegment(tab: tab, title: title, icon: icon, pill: pill)
            }
        }
        .padding(AlborLibraryMetrics.wellInset)
        .frame(height: AlborLibraryMetrics.well)
        .background(AlborWell(shape: NookDesign.Radius.shape(AlborLibraryMetrics.wellRadius)))
    }
}

private struct AlborLibrarySegment: View {
    @Environment(BrowserWindowState.self) private var windowState
    let tab: NookWeb.SidebarMenuTab
    let title: String
    let icon: AlborIconName
    let pill: Namespace.ID
    @State private var isHovering = false

    private var isActive: Bool { windowState.sidebarMenuSelectedTab == tab }

    var body: some View {
        let shape = NookDesign.Radius.shape(AlborLibraryMetrics.wellRadius - AlborLibraryMetrics.wellInset)
        Button {
            withAnimation(NookDesign.Motion.standard) { windowState.sidebarMenuSelectedTab = tab }
        } label: {
            // Albor (option A): only the open section shows its name; the rest are icons, named
            // on hover. Five sections never squeeze, and the open one's pill is the widest.
            HStack(spacing: 6) {
                glyph
                if isActive { Text(title).lineLimit(1).fixedSize().transition(.opacity) }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isActive ? .primary : .secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        // The fill is the slot's, outside the button, so the chosen one reaches its slot's edges
        // (2 from the well all round at the ends).
        .frame(width: isActive ? nil : AlborLibraryMetrics.iconSegment)
        .frame(maxWidth: isActive ? .infinity : nil, maxHeight: .infinity)
        .background {
            if isActive {
                // Active is shown by raising, never by colour.
                shape.fill(NookDesign.Surface.raised)
                    .overlay(shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                    .matchedGeometryEffect(id: "pill", in: pill)
            } else if isHovering {
                shape.fill(NookDesign.Surface.fill)
            }
        }
        .help(title)
        .onHoverTracking { isHovering = $0 }
        .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
    }

    private var glyph: some View {
        AlborIcon(icon, filled: isActive).environment(\.alborIconHover, isHovering)
    }
}

