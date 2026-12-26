// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceCreationSidebar.swift
//  Nook
//
//  Create a Space, in the sidebar: name, profile and theme, with the window already showing
//  the theme. Open while `BrowserWindowState.spaceDraftTheme` is set.
//

import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookWeb
import NookUI

struct SpaceCreationSidebar: View {
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var settings
    @Environment(\.tabActions) private var actions
    @Environment(\.alborSpaceTint) private var spaceTint   // Albor

    @State private var name = ""
    @State private var icon = ""
    @State private var iconHover = false
    @State private var showIconPicker = false
    /// The space whose logins the new one shares; nil is a new profile.
    @State private var loginsFrom: UUID?
    /// For a new profile: the extension set it syncs with; nil is Separate.
    @State private var extensionsFrom: UUID?
    @State private var showThemeEditor = false
    /// Albor (owner, 26 Dec 2026): the icon and colour the name suggested. Once the person picks their own of
    /// either, that one stays theirs.
    @State private var suggestedIcon: String?
    @State private var suggestedTheme: SpaceTheme?
    @FocusState private var nameFocused: Bool

    private let cardSize = CGSize(width: 44, height: 56)

    private var theme: SpaceTheme { windowState.spaceDraftTheme ?? SpaceTheme(points: [.center]) }

    private var draftTheme: Binding<SpaceTheme> {
        Binding(get: { theme }, set: { windowState.spaceDraftTheme = $0 })
    }

    var body: some View {
        VStack(spacing: NookDesign.Spacing.lg) {
            header
                .padding(.top, NookDesign.Spacing.xxxl)
                .padding(.bottom, NookDesign.Spacing.md)

            nameField
            profileRow
            if loginsFrom == nil, tabs.profiles.count > 0 { extensionsRow }
            themeRow

            Spacer(minLength: 0)

            VStack(spacing: NookDesign.Spacing.sm) {
                Button(action: create) {
                    Text("Create space")
                        .font(NookDesign.Font.body)
                        .frame(maxWidth: .infinity)
                        .frame(height: NookDesign.Size.panelRow)
                }
                // Albor brand v2: the main action in the space colour, muted, white text.
                .buttonStyle(CreateButtonStyle(fill: NookDesign.Surface.action(accent: .alborAction(theme.points[0])), darkText: false))
                .keyboardShortcut(.defaultAction)

                Button("Not now", action: cancel)
                    .buttonStyle(.plain)
                    .font(NookDesign.Font.body)
                    .foregroundStyle(.secondary)
                    .frame(height: NookDesign.Size.row)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, NookDesign.Spacing.sidebarInset)
        .padding(.bottom, NookDesign.Spacing.lg)
        .onAppear {
            loginsFrom = windowState.spaceID.flatMap { tabs.space($0) }.flatMap { $0.isAgent ? nil : $0.id }
            extensionsFrom = ExtensionSetRegistry.shared.setID(for: windowState)
            nameFocused = true
            suggestedTheme = windowState.spaceDraftTheme   // the one it opened with was nobody's choice
        }
        .onChange(of: name) { _, name in suggest(for: name) }
        .onExitCommand(perform: cancel)
    }

    // MARK: - Header

    /// Three cards fanned out in the theme's colors, the way spaces stack in the switcher.
    private var header: some View {
        VStack(spacing: NookDesign.Spacing.md) {
            ZStack {
                // Albor brand v2: back cards in the space colour, softened; the front card holds
                // the gold Dawn mark (the screen's one brand moment).
                let cards = [theme.points[0], .center, theme.points[theme.points.count - 1]]
                ForEach(0..<3, id: \.self) { index in
                    let card = NookDesign.Radius.shape(16)
                    Group {
                        if index == 1 {
                            card.fill(NookDesign.Surface.raised)
                                .overlay {
                                    Image("AlborMark").resizable().renderingMode(.template)
                                        .foregroundStyle(NookDesign.Surface.readable(spaceTint ?? NookDesign.Surface.dawn))
                                        .frame(width: cardSize.width * 0.62, height: cardSize.width * 0.62)
                                }
                        } else {
                            card.fill(Color(hex: SpaceTheme.swatchColor(cards[index]).hex).opacity(0.55))
                        }
                    }
                    .overlay(card.strokeBorder(NookDesign.Surface.hairline))
                        .frame(width: cardSize.width, height: cardSize.height)
                        .rotationEffect(.degrees(Double(index - 1) * 12))
                        .offset(x: CGFloat(index - 1) * NookDesign.Spacing.xl, y: index == 1 ? -NookDesign.Spacing.xs : 0)
                        .zIndex(index == 1 ? 1 : 0)
                        .nookElevation(.raised)
                }
            }
            .frame(height: cardSize.height + NookDesign.Spacing.lg)
            .animation(NookDesign.Motion.standard, value: theme.points)

            Text("Make a new space")
                .font(NookDesign.Font.titleLarge)
                .lineLimit(1)
                .minimumScaleFactor(0.75)   // one centred line, even in a narrow sidebar
            Text("A place for one part of your life, with its own tabs and colour.")
                .font(NookDesign.Font.bodyRegular)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Fields

    private var nameField: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            // Albor: reads as a button: a 28 tile with an "add a face" icon until one is chosen
            // (was a bare coloured dot nobody knew to click). Corner 8: the row's 14 less its 6 inset.
            Button { showIconPicker = true } label: {
                Group {
                    if icon.isEmpty || SpaceIcon.isDot(icon) {
                        AlborIcon(.smilePlus).environment(\.alborIconHover, iconHover)
                    } else {
                        SpaceIcon(icon).foregroundStyle(.primary)
                    }
                }
                .foregroundStyle(.secondary)
                .frame(width: NookDesign.Size.iconButton, height: NookDesign.Size.iconButton)
                .background(NookDesign.Radius.shape(8).fill(iconHover ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill))
                .contentShape(NookDesign.Radius.shape(8))
            }
            .buttonStyle(.plain)
            .onHover { iconHover = $0 }
            .help("Choose an icon")
            .accessibilityLabel("Choose an icon")
            .popover(isPresented: $showIconPicker) {
                SpaceIconPicker(icon: $icon, onSelect: { showIconPicker = false })
            }
            TextField("Name it", text: $name)
                .textFieldStyle(.plain)
                .focused($nameFocused)
                .onSubmit(create)
        }
        .font(NookDesign.Font.body)
        .padding(.leading, 6)   // the tile sits 6 in, matching its 8 corner to the row's 14
        .padding(.trailing, NookDesign.Spacing.rowPadding)
        .frame(height: NookDesign.Size.panelRow)
        .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.control))
    }

    private var profileRow: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            AlborIcon(.users)
                .foregroundStyle(.secondary)
            // Albor: the label steps aside when there is no room (the icon still names the row).
            ViewThatFits(in: .horizontal) { Text("Profile").lineLimit(1).fixedSize(); Color.clear.frame(width: 0) }
            Spacer(minLength: 0)
            Menu {
                ForEach(tabs.profiles) { profile in
                    Button(profile.name) { loginsFrom = profile.spaceIDs.first }
                }
                Divider()
                Button("New Profile") { loginsFrom = nil }
            } label: {
                Text(profileName)
            }
            .menuStyle(.button)
            .buttonStyle(RectNavButtonStyle())
            .fixedSize()
        }
        .font(NookDesign.Font.body)
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .frame(height: NookDesign.Size.panelRow)
        .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.control))
    }

    private var extensionOptions: [ExtensionSetOption] {
        ExtensionSetOptions.options(for: nil, profiles: tabs.profiles, sets: settings.extensionSets,
                                    defaultSet: ExtensionSetRegistry.shared.defaultSetID)
    }

    private var extensionsRow: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            AlborIcon(.ext)
                .foregroundStyle(.secondary)
            // Albor: the label steps aside when there is no room (the icon still names the row).
            ViewThatFits(in: .horizontal) { Text("Extensions").lineLimit(1).fixedSize(); Color.clear.frame(width: 0) }
            Spacer(minLength: 0)
            Menu {
                ForEach(extensionOptions) { option in
                    Button(option.label) { extensionsFrom = option.set }
                }
            } label: {
                Text(extensionOptions.first { $0.set == extensionsFrom }?.label ?? "Separate")
            }
            .menuStyle(.button)
            .buttonStyle(RectNavButtonStyle())
            .fixedSize()
        }
        .font(NookDesign.Font.body)
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .frame(height: NookDesign.Size.panelRow)
        .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.control))
    }

    private var profileName: String {
        guard let loginsFrom else { return "New Profile" }
        return tabs.profiles.first { $0.spaceIDs.contains(loginsFrom) }?.name ?? "New Profile"
    }

    private var themeRow: some View {
        Button {
            showThemeEditor = true
        } label: {
            HStack(spacing: NookDesign.Spacing.sm) {
                AlborIcon(.palette)
                    .foregroundStyle(.secondary)
                Text("Colour").lineLimit(1)   // Albor: short, one line
                Spacer(minLength: 0)
                Circle()
                    .fill(accent)
                    .frame(width: NookDesign.Spacing.lg, height: NookDesign.Spacing.lg)
            }
            .font(NookDesign.Font.body)
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Size.panelRow)
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.control))
        }
        .buttonStyle(.plain)
        .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.control))
        .popover(isPresented: $showThemeEditor, arrowEdge: .trailing) {
            SpaceThemePanel(theme: draftTheme)
        }
    }

    private var accentRGB: ThemeRGB { SpaceTheme.accentColor(theme.points[0]) }
    private var accent: Color { Color(hex: accentRGB.hex) }

    // MARK: - Actions

    private func suggest(for name: String) {
        guard let look = AlborSpaceLook.suggested(for: name) else { return }
        withAnimation(NookDesign.Motion.standard) {
            if icon.isEmpty || icon == suggestedIcon { icon = look.icon; suggestedIcon = look.icon }
            let worn = tabs.orderedSpaces.compactMap { $0.theme?.colorway }
            if theme == suggestedTheme, let next = AlborSpaceLook.theme(for: name, worn: worn) {
                windowState.spaceDraftTheme = next
                suggestedTheme = next
            }
        }
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let theme = self.theme
        guard let spaceID = tabs.createSpace(
            name: trimmed.isEmpty ? "New Space" : trimmed,
            icon: icon,
            accentHex: SpaceTheme.accentColor(theme.points[0]).hex,
            after: tabs.orderedSpaces.last { !$0.isAgent }?.id,
            sharingLoginsWith: loginsFrom
        ) else { return }
        AlborCoach.shared.madeSpace(in: windowState)   // Albor: first second space
        tabs.setTheme(theme, forSpace: spaceID)
        if loginsFrom == nil, let profile = tabs.tree.dataStoreID(for: spaceID),
           extensionsFrom != ExtensionSetRegistry.shared.defaultSetID {
            actions?.setExtensionSet(ofProfile: profile, to: extensionsFrom)
        }
        withAnimation(NookDesign.Motion.standard) {
            windowState.spaceDraftTheme = nil
            tabs.setSpace(spaceID, in: windowState)
        }
    }

    private func cancel() {
        withAnimation(NookDesign.Motion.standard) { windowState.spaceDraftTheme = nil }
    }
}

private struct CreateButtonStyle: ButtonStyle {
    let fill: Color
    let darkText: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(darkText ? Color.black : Color.white)
            .background(fill.opacity(configuration.isPressed ? 0.85 : 1), in: NookDesign.Radius.shape(NookDesign.Radius.control))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
    }
}
