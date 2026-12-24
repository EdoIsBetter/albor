// Licensed under GPL-3.0. See LICENSE.
//
//  SplitHalfLabel.swift
//  NookUI
//
//  One half of the sidebar's split row: everything but the drag source, which is an
//  AppKit view the app wraps around this.
//

import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookWeb

public struct SplitHalfLabel: View {
    let item: Item
    /// False leaves the icon alone, in a sidebar row of three or more.
    let showsTitle: Bool

    @State private var isHovering: Bool = false
    @State private var isCloseHovering: Bool = false
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.tabActions) private var actions
    @Environment(\.alborTabsAcross) private var across
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AlborPrefs.Key.highContrastTabTitles) private var highContrastTitles = false

    public init(item: Item, showsTitle: Bool = true) {
        self.item = item
        self.showsTitle = showsTitle
    }

    public var body: some View {
        let title = tabs.title(for: item)
        let session = tabs.session(for: item.id)
        Button(action: { tabs.select(item.id, in: windowState) }) {
            HStack(spacing: NookDesign.Spacing.md) {
                ItemFavicon(item: item, session: session)
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                if !showsTitle {
                    EmptyView()
                } else if across {
                    acrossTitle(title)
                } else {
                    Text(title)
                        .font(NookDesign.Tab.font)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: NookDesign.Spacing.xs)
                }
                if isHovering, showsTitle {
                    Button(action: { tabs.close(item.id) }) {
                        AlborIcon(.close, size: 13)
                            .foregroundStyle(.primary)
                            .frame(width: NookDesign.Size.rowButton, height: NookDesign.Size.rowButton)
                            .background(isCloseHovering ? NookDesign.Surface.fillPressed : Color.clear)
                            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                            .contentShape(AlborHitArea())
                    }
                    .buttonStyle(PlainButtonStyle())
                    .onHoverTracking { state in
                        isCloseHovering = state
                    }
                }
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .help(showsTitle ? "" : title)
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovering = hovering
            }
        }
        .contextMenu {
            TabContextMenu(itemID: item.id, context: .split)
                .environment(windowState)
                .environment(tabs)
                .environment(\.tabActions, actions)
        }
        .background(isHovering ? NookDesign.Surface.fill : Color.clear)
    }

    /// Albor: across the top the name looks like its neighbours' (`SpaceTab`): regular, and faded
    /// at the end instead of cut with dots.
    private func acrossTitle(_ title: String) -> some View {
        let ink = AlborInk.title(space: windowState.isIncognito ? nil : windowState.spaceID.flatMap { tabs.space($0) },
                                 draft: windowState.spaceDraftTheme, dark: colorScheme == .dark, selected: false, overPage: false)
        return Text(title)
            .font(NookDesign.Tab.font)
            .lineLimit(1)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                Text(title)
                    .font(NookDesign.Tab.font)
                    .fontWeight(highContrastTitles ? nil : .regular)
                    .foregroundStyle(highContrastTitles ? (colorScheme == .dark ? Color.white : Color.black) : ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .nookTrailingFade(reserving: 0)
    }
}
