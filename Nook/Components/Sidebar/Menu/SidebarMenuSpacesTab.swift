// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarMenuSpacesTab.swift
//  Nook
//
//  The library's Spaces page: every space side by side on its own theme, with its profile,
//  its pinned folders and tabs, and a way into the theme editor. A click opens the space.
//

import SwiftUI
import UniformTypeIdentifiers
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

struct SidebarMenuSpacesTab: View {
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState

    let onOpenSpace: (UUID) -> Void
    let onNewSpace: () -> Void

    private let columnWidth: CGFloat = 300
    private let addSize: CGFloat = 32
    /// Albor: how far the columns fade at an edge with more beyond it (the page's own padding).
    private let edgeFade: CGFloat = NookDesign.Spacing.lg * 3
    @State private var moreBefore = false
    @State private var moreAfter = false

    var body: some View {
        // Arc's layout: each space as a full-height column of its own sidebar, side by side,
        // with a round add button after the last.
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .center, spacing: NookDesign.Spacing.lg) {
                ForEach(tabs.switchableSpaces(for: windowState).filter { !$0.isAgent }) { space in
                    SpaceColumn(space: space, isCurrent: space.id == windowState.spaceID) {
                        onOpenSpace(space.id)
                    }
                    .frame(width: columnWidth)
                    .frame(maxHeight: .infinity)
                }
                Button(action: onNewSpace) {
                    // Albor: a raised neutral circle like the cards it sits beside (gold read as
                    // too loud next to the spaces' own colours).
                    AlborIcon(.plus)
                        .foregroundStyle(.primary)
                        .frame(width: addSize, height: addSize)
                        .background(Color(nsColor: NookDesign.Surface.alborSurface), in: Circle())
                        .overlay(Circle().strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
                        .contentShape(Circle())
                }
                .buttonStyle(PressScale())
                .help("New Space")
                .accessibilityLabel("New Space")
            }
            .padding(NookDesign.Spacing.lg)
        }
        // Albor: a column cut by the library's edge fades out instead, hinting there is more.
        .onScrollGeometryChange(for: [Bool].self) { geo in
            [geo.contentOffset.x > 1,
             geo.contentOffset.x + geo.containerSize.width < geo.contentSize.width - 1]
        } action: { _, edges in
            withAnimation(NookDesign.Motion.quick) {
                moreBefore = edges[0]
                moreAfter = edges[1]
            }
        }
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: edgeFade)
                    .opacity(moreBefore ? 1 : 0)
                    .background(moreBefore ? Color.clear : Color.black)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: edgeFade)
                    .opacity(moreAfter ? 1 : 0)
                    .background(moreAfter ? Color.clear : Color.black)
            }
        }
    }
}

private struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
    }
}

private struct SpaceColumn: View {
    @Environment(TabsController.self) private var tabs

    let space: SpaceRecord
    let isCurrent: Bool
    let onOpen: () -> Void

    @State private var isHovering = false
    @State private var showThemeEditor = false
    @State private var renaming = false
    @State private var draftName = ""
    @State private var confirmDelete = false
    @State private var showIconPicker = false
    @State private var draftIcon = ""
    @State private var dropTargeted = false

    /// The spaces in the order the page shows them.
    private var order: [UUID] { tabs.orderedSpaces.filter { !$0.isAgent }.map(\.id) }
    private var index: Int { order.firstIndex(of: space.id) ?? 0 }

    private func move(by step: Int) { move(to: index + step) }

    /// Puts this space at `position` in the order (`moveSpace` places it after another).
    private func move(to position: Int) {
        var rest = order.filter { $0 != space.id }
        let target = min(max(position, 0), rest.count)
        let after: UUID? = target == 0 ? nil : rest[target - 1]
        rest.insert(space.id, at: target)
        withAnimation(NookDesign.Motion.standard) { tabs.moveSpace(space.id, after: after) }
    }
    @Environment(\.colorScheme) private var scheme

    /// The space's colour for the glow: its theme's first stop, else its accent.
    private var glowColor: Color {
        if let theme = space.theme, let first = theme.resolve(systemDark: scheme == .dark, dimmed: false).stops.first {
            return Color(.sRGB, red: first.r, green: first.g, blue: first.b)
        }
        return space.accentColor
    }

    var body: some View {
        let pinned = tabs.children(of: .pinned(spaceID: space.id))
        let open = tabs.children(of: .tabs(spaceID: space.id))
        VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) {
            header
                .padding(.bottom, NookDesign.Spacing.md)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) {
                    ForEach(pinned) { item in row(item) }
                    if !pinned.isEmpty && !open.isEmpty {
                        Rectangle()
                            .fill(NookDesign.Surface.hairline)
                            .frame(height: 1)
                            .padding(.vertical, NookDesign.Spacing.sm)
                    }
                    ForEach(open) { item in row(item) }
                }
            }
            Spacer(minLength: 0)
            // Albor (28 Nov 2026): these were drawings; now they work. Move reorders the space
            // (or drag its card onto another); ⋯ holds what you can do with it.
            HStack {
                Menu {
                    Button("Move Left") { move(by: -1) }.disabled(index == 0)
                    Button("Move Right") { move(by: 1) }.disabled(index >= order.count - 1)
                    Divider()
                    Button("Move to Start") { move(to: 0) }.disabled(index == 0)
                    Button("Move to End") { move(to: order.count - 1) }.disabled(index >= order.count - 1)
                } label: {
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Move this space")
                Spacer()
                Menu {
                    Button("Open") { onOpen() }
                    Button("Rename…") { draftName = space.name; renaming = true }
                    Button("Edit Theme Colour…") { showThemeEditor = true }
                    Button("Change Icon…") { draftIcon = space.icon; showIconPicker = true }
                    Divider()
                    Button("Delete Space…", role: .destructive) { confirmDelete = true }
                        .disabled(order.count <= 1)
                } label: {
                    AlborIcon(.more)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("More for this space")
                .popover(isPresented: $showIconPicker) {
                    SpaceIconPicker(icon: $draftIcon) {
                        showIconPicker = false
                        tabs.updateSpace(space.id, name: nil, icon: draftIcon, accentHex: nil)
                    }
                }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, NookDesign.Spacing.xs)
            .alert("Rename Space", isPresented: $renaming) {
                TextField("Name", text: $draftName)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    let name = draftName.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { tabs.updateSpace(space.id, name: name, icon: nil, accentHex: nil) }
                }
            }
            .confirmationDialog("Delete “\(space.name)”?", isPresented: $confirmDelete) {
                Button("Delete Space", role: .destructive) { tabs.deleteSpace(space.id) }
            } message: {
                Text("Its tabs, pinned tabs, favorites and folders close with it.")
            }
        }
        .padding(NookDesign.Spacing.lg)
        .frame(maxHeight: .infinity, alignment: .top)
        // Albor: a flat warm card like the page card (r20); the space's colour only as morning
        // light at the top (brand: tints only as glow, up to 35%). The current space is the one
        // raised card, the rest sit flat.
        .background {
            let shape = NookDesign.Radius.shape(NookDesign.Radius.page)
            ZStack(alignment: .top) {
                Color(nsColor: NookDesign.Surface.alborSurface)
                LinearGradient(colors: [glowColor.opacity(scheme == .dark ? 0.35 : 0.28), glowColor.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 160)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
            .shadow(color: .black.opacity(isCurrent ? (scheme == .dark ? 0.45 : 0.16) : 0.05),
                    radius: isCurrent ? 16 : 1, y: isCurrent ? 6 : 0.5)
        }
        .scaleEffect(isHovering ? 1.005 : 1)
        .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.page))
        .onTapGesture(perform: onOpen)
        // Drag a space's card onto another to put it there.
        .onDrag { NSItemProvider(object: "albor-space:\(space.id.uuidString)" as NSString) }
        .onDrop(of: [.text], isTargeted: $dropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let text = object as? String, text.hasPrefix("albor-space:"),
                      let dragged = UUID(uuidString: String(text.dropFirst(12))), dragged != space.id else { return }
                DispatchQueue.main.async {
                    let rest = order.filter { $0 != dragged }
                    let at = rest.firstIndex(of: space.id) ?? 0
                    let draggedWasBefore = (order.firstIndex(of: dragged) ?? 0) < (order.firstIndex(of: space.id) ?? 0)
                    // Dropped on a space: take its place (after it when coming from its left).
                    let after: UUID? = draggedWasBefore ? space.id : (at == 0 ? nil : rest[at - 1])
                    withAnimation(NookDesign.Motion.standard) { tabs.moveSpace(dragged, after: after) }
                }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                NookDesign.Radius.shape(NookDesign.Radius.page).strokeBorder(Color.primary.opacity(0.35), lineWidth: 2)
            }
        }
        .onHoverTracking { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(space.name)
    }

    private var header: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            Circle()
                .fill(space.accentColor)
                .frame(width: NookDesign.Spacing.md, height: NookDesign.Spacing.md)
            Text(space.name)
                .font(NookDesign.Font.title)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let profile = tabs.profiles.first(where: { $0.spaceIDs.contains(space.id) }) {
                Text(profile.name)
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Button("Edit Theme Color…", systemImage: "paintbrush.pointed") { showThemeEditor = true }
                .labelStyle(.iconOnly)
                .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.rowButton))
                .foregroundStyle(.secondary)
                .help("Edit Theme Color…")
                .popover(isPresented: $showThemeEditor, arrowEdge: .bottom) {
                    SpaceThemeEditor(space: space)
                        .environment(tabs)
                }
        }
    }

    private func row(_ item: Item) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            if isFolder(item) {
                Image("AlborIcons/folder")
                    .renderingMode(.template)
                    .foregroundStyle(AlborFolderColors.shared.color(for: item.id)?.color ?? .secondary)
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
            } else {
                ItemFavicon(item: item, session: tabs.session(for: item.id))
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
            }
            Text(tabs.title(for: item))
                .font(NookDesign.Font.body)
                .fontWeight(isFolder(item) ? .semibold : .regular)
                .lineLimit(1)
        }
        .frame(height: NookDesign.Size.row)
    }

    private func isFolder(_ item: Item) -> Bool {
        if case .folder = item.kind { return true }
        return false
    }
}
