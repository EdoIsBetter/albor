// Licensed under GPL-3.0. See LICENSE.
//
//  SpacesListItem.swift
//  Nook
//
//  Created by Maciek Bagiński on 04/08/2025.
//  Refactored by Aether on 15/11/2025.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb

struct SpacesListItem: View {
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState

    let space: SpaceRecord
    let isActive: Bool
    let selection: Double
    let isFaded: Bool
    /// Draw a plain dot whatever the icon; the Agent space keeps its mark.
    let forceDot: Bool

    @State private var showThemePicker = false
    @State private var showsIconPicker = false
    @State private var hovering = false
    @Environment(\.tabActions) private var actions
    @Environment(\.alborSpaceTint) private var spaceTint   // Albor: the active space's colour

    private let dotSize: CGFloat = NookDesign.Spacing.sm
    private let activeDotSize: CGFloat = NookDesign.Spacing.md
    private let buttonSize: CGFloat
    /// Albor (Zen): another space in the bar is under the pointer.
    let otherHovered: Bool
    let onHoverChange: (Bool) -> Void

    init(
        space: SpaceRecord,
        isActive: Bool,
        selection: Double? = nil,
        isFaded: Bool,
        buttonSize: CGFloat = NookDesign.Spacing.xxl,
        forceDot: Bool = false,
        otherHovered: Bool = false,
        onHoverChange: @escaping (Bool) -> Void = { _ in }
    ) {
        self.forceDot = forceDot
        self.otherHovered = otherHovered
        self.onHoverChange = onHoverChange
        self.space = space
        self.isActive = isActive
        self.selection = selection ?? (isActive ? 1 : 0)
        self.isFaded = isFaded
        self.buttonSize = buttonSize
    }

    var body: some View {
        Button {
            guard windowState.spaceID != space.id else { return }
            // Albor (5 Dec 2026): no haptic here. The trackpad's own click is the feedback; a
            // second one on release felt like a double click. Swipes keep theirs.
            withAnimation(NookDesign.Motion.standard) {
                tabs.setSpace(space.id, in: windowState)
            }
        } label: {
            if forceDot {
                // Albor (owner, 12 Dec 2026, after Zen): a dot; the icon on the current space
                // and on the one under the pointer.
                AlborZenSpaceMark(icon: space.isAgent ? "sparkles" : space.icon, isActive: isActive,
                                  hovering: hovering, otherHovered: otherHovered, agent: space.isAgent)
                    .frame(width: buttonSize, height: buttonSize)
                    .contentShape(Rectangle())
            } else {
                spaceDot
            }
        }
        .labelStyle(.iconOnly)
        .alborSpaceMarkButtonStyle(plain: forceDot, size: buttonSize)
        .onHover { hovering = $0; onHoverChange($0) }
        .layoutPriority(isActive ? 1 : 0)
        .opacity(isFaded ? 0.3 : 1.0)
        .accessibilityLabel(space.name)
        .popover(isPresented: $showThemePicker, arrowEdge: .top) {
            SpaceThemeEditor(space: space)
                .environment(tabs)
        }
        .popover(isPresented: $showsIconPicker) {
            SpaceIconPicker(icon: Binding(
                get: { tabs.space(space.id)?.icon ?? space.icon },
                set: { tabs.updateSpace(space.id, name: nil, icon: $0, accentHex: nil) }
            ), onSelect: { showsIconPicker = false })
        }
        .contextMenu {
            if !space.isAgent {
                Button("Change Icon or Emoji…", systemImage: "face.smiling") {
                    DispatchQueue.main.async { showsIconPicker = true }
                }
                Divider()
            }
            SpaceContextMenu(
                space: space,
                onEditThemeColor: { showThemePicker = true },
                canDelete: tabs.switchableSpaces(for: windowState).count > 1,
                onOpenSettings: { actions?.openSpaceSettings() },
                onDeleteSpace: { tabs.deleteSpace(space.id) }
            )
            .environment(tabs)
            .environment(\.tabActions, actions)
        }
    }

    // MARK: - Dot

    @ViewBuilder
    private var spaceDot: some View {
        if space.isAgent {
            Image(systemName: "sparkles")
                .font(.system(size: NookDesign.Size.spaceIcon, weight: .semibold))
                .foregroundStyle(NookDesign.Surface.agentGradient)
                .opacity(NookDesign.Surface.agentIconInactiveOpacity + (1 - NookDesign.Surface.agentIconInactiveOpacity) * selection)
                .animation(NookDesign.Motion.standard, value: isActive)
        } else if forceDot || SpaceIcon.isDot(space.icon) {
            plainDot
        } else {
            SpaceIcon(space.icon)
                .foregroundStyle(isActive ? NookDesign.Surface.readable(spaceTint ?? NookDesign.Surface.dawn) : Color.secondary)   // Albor: the space colour on the active space
        }
    }

    private var plainDot: some View {
        let size = dotSize + (activeDotSize - dotSize) * selection
        return Circle()
            .fill(.tertiary)
            .overlay(Circle().fill(NookDesign.Surface.readable(spaceTint ?? NookDesign.Surface.dawn)).opacity(selection))   // Albor: the space colour on the active space
            .frame(width: size, height: size)
            .animation(NookDesign.Motion.standard, value: isActive)
    }
}
