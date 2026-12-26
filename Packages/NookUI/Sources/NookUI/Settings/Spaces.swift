// Licensed under GPL-3.0. See LICENSE.
//
//  Spaces.swift
//  Nook
//
//  Spaces and profiles. A profile is the spaces sharing one login context (cookies, site data,
//  history), so its data is inspected and cleared here too.
//

import NookTabsCore
import SwiftUI
import NookDesign
import NookWeb

public struct SpacesSettingsView: View {
    @Environment(TabsController.self) private var tabs
    @Environment(\.tabActions) private var actions

    /// Data size per profile, filled in as each store answers.
    @State private var stats: [UUID: String] = [:]
    @State private var showAccentPickerFor: UUID?
    @State private var showIconPickerFor: UUID?
    /// A move that would leave its profile empty, waiting on confirmation.
    @State private var pendingMove: (space: UUID, to: UUID?, profile: String)?

    public init() {}

    private var spaces: [SpaceRecord] { tabs.orderedSpaces.filter { !$0.isAgent } }

    public var body: some View {
        Form {
            Section {
                // The Agent space keeps its look and borrows another space's data, so it has no row.
                ForEach(spaces) { space in
                    row(space)
                        .containerValue(\.alborSetting, space.name)
                        .containerValue(\.alborSettingFind, "space rename colour color icon move delete")
                }
                AlborPrefButton("Another space", "New space\u{2026}", action: showCreateDialog)
            } header: {
                Text("Your spaces")
            } footer: {
                Text("Click a space's colour, icon or name to change it.")
            }

            Section {
                ForEach(tabs.profiles) { profile in
                    profileRow(profile)
                        .containerValue(\.alborSetting, profile.name)
                        .containerValue(\.alborSettingFind, "profile sign-ins logins cookies separate accounts clear data")
                    // A row of its own: beside the name it squeezed the field into a column.
                    if tabs.profiles.count > 1 { ExtensionSetPicker(profile: profile.id) }
                }
            } header: {
                Text("Sign-ins")
            } footer: {
                Text("Spaces that share a sign-in use the same logins, cookies and history. Give a space its own to keep work and home apart. Synced ones share their extensions; a Separate one has its own.")
            }
        }
        .alborSettingsForm()
        .task(id: tabs.profiles.map(\.id)) { await refreshStats() }
        .alert(
            "Delete the \u{201C}\(pendingMove?.profile ?? "")\u{201D} sign-in?",
            isPresented: Binding(get: { pendingMove != nil }, set: { if !$0 { pendingMove = nil } })
        ) {
            Button("Move and Delete", role: .destructive) {
                if let move = pendingMove { tabs.setProfile(move.space, to: move.to) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("No other space uses it. Its logins, cookies and history will be deleted.")
        }
    }

    @ViewBuilder
    private func profileRow(_ profile: ProfileSummary) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                TextField("Sign-in name", text: Binding(
                    get: { profile.name },
                    set: { tabs.renameProfile(profile.id, to: $0) }
                ))
                .textFieldStyle(.plain)
                Text(([profile.spaceIDs.compactMap { tabs.space($0)?.name }.joined(separator: ", ")]
                      + [stats[profile.id] ?? "Checking…"]).joined(separator: " · "))
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button("Clear Website Data", systemImage: "trash") {
                    Task { await clearData(profile) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private func profilePicker(_ space: SpaceRecord) -> some View {
        let current = tabs.profiles.first { $0.spaceIDs.contains(space.id) }
        // A nil selection is "Its own (new)"; every space is always in some profile.
        return AlborSettingsPopup("Sign-in", tabs.profiles.map { (UUID?.some($0.id), $0.name) } + [(UUID?.none, "Its own (new)")],
                                  selection: Binding<UUID?>(
            get: { current?.id },
            set: { move(space.id, to: $0, from: current) }
        ))
    }

    private func move(_ spaceID: UUID, to storeID: UUID?, from current: ProfileSummary?) {
        guard storeID != current?.id else { return }
        if let current, current.spaceIDs == [spaceID] {
            pendingMove = (spaceID, storeID, current.name)
        } else {
            tabs.setProfile(spaceID, to: storeID)
        }
    }

    @ViewBuilder
    private func row(_ space: SpaceRecord) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Button {
                showAccentPickerFor = space.id
            } label: {
                Circle()
                    .fill(space.accentColor)
                    .frame(width: NookDesign.Size.iconButton, height: NookDesign.Size.iconButton)
                    .overlay(Circle().strokeBorder(NookDesign.Surface.hairline))
            }
            .buttonStyle(.plain)
            .help("Edit Theme Colour…")
            .popover(isPresented: Binding(
                get: { showAccentPickerFor == space.id },
                set: { if !$0 { showAccentPickerFor = nil } }
            )) {
                // Albor: the same theme editor as the space's pop-up everywhere else.
                SpaceThemeEditor(space: space)
                    .environment(tabs)
            }

            Button { showIconPickerFor = space.id } label: {
                SpaceIcon(space.icon)
                    .frame(width: NookDesign.Size.spaceTarget, height: NookDesign.Size.spaceTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Change Icon or Emoji…")
            .accessibilityLabel("Space icon for \(space.name)")
            .popover(isPresented: Binding(
                get: { showIconPickerFor == space.id },
                set: { if !$0 { showIconPickerFor = nil } }
            )) {
                SpaceIconPicker(icon: Binding(
                    get: { tabs.space(space.id)?.icon ?? space.icon },
                    set: { tabs.updateSpace(space.id, name: nil, icon: $0, accentHex: nil) }
                ), onSelect: { showIconPickerFor = nil })
            }

            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                // No label: a grouped form puts it beside the field, and here it wrapped a letter a line.
                TextField("Space name", text: Binding(
                    get: { space.name },
                    set: { tabs.updateSpace(space.id, name: $0, icon: nil, accentHex: nil) }
                ))
                .textFieldStyle(.plain)
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // The picker's own label stretched across the row and left the name a few letters wide.
            Text("Sign-in").foregroundStyle(.secondary)
            profilePicker(space)
            if spaces.count > 1 {
                Menu {
                    // Albor (owner, 12 Dec 2026): ordering moved here from the Library's Spaces page.
                    if let i = spaces.firstIndex(where: { $0.id == space.id }) {
                        Button("Move Up", systemImage: "arrow.up") {
                            tabs.moveSpace(space.id, after: i >= 2 ? spaces[i - 2].id : nil)
                        }
                        .disabled(i == 0)
                        Button("Move Down", systemImage: "arrow.down") {
                            tabs.moveSpace(space.id, after: spaces[i + 1].id)
                        }
                        .disabled(i == spaces.count - 1)
                        Divider()
                    }
                    Button("Delete Space…", systemImage: "trash", role: .destructive) {
                        showDeleteDialog(space)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
    }

    // MARK: - Data

    private func refreshStats() async {
        for summary in tabs.profiles {
            guard let space = summary.spaceIDs.first, let profile = tabs.profile(forSpace: space) else { continue }
            await profile.refreshDataStoreStats()
            stats[summary.id] = profile.estimatedDataSize
        }
    }

    private func clearData(_ summary: ProfileSummary) async {
        guard let space = summary.spaceIDs.first, let profile = tabs.profile(forSpace: space) else { return }
        await profile.clearAllData()
        stats[summary.id] = profile.estimatedDataSize
    }

    // MARK: - Dialogs

    private func showCreateDialog() {
        actions?.presentSpaceCreation { name, accentHex in
            tabs.createSpace(
                name: name.isEmpty ? "New Space" : name,
                icon: AlborSpaceLook.suggested(for: name)?.icon ?? "",   // Albor
                accentHex: accentHex,
                after: tabs.orderedSpaces.last?.id,
                sharingLoginsWith: tabs.windowRegistry.activeWindow?.spaceID ?? tabs.regularWindows.first?.spaceID
            )
        }
    }

    private func showDeleteDialog(_ space: SpaceRecord) {
        actions?.confirmSpaceDeletion(
            spaceName: space.name,
            tabCount: tabs.tabCount(inSpace: space.id),
            isLastSpace: spaces.count <= 1,
            onDelete: { tabs.deleteSpace(space.id) }
        )
    }
}
