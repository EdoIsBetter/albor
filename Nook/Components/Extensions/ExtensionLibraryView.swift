// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionLibraryView.swift
//  Nook
//

import AppKit
import os
import SwiftUI
import WebKit

import NookDesign
import NookSettings
import NookWeb
import NookUI

struct ExtensionLibraryView: View {
    let browserManager: BrowserManager
    let windowState: BrowserWindowState
    let settings: NookSettingsService
    let onDismiss: () -> Void

    private let logger = Logger(subsystem: "com.nook.browser", category: "ExtensionLibrary")

    private var currentTab: PageSession? {
        browserManager.tabs.selectedSession(in: windowState)
    }

    private var currentHost: String? {
        currentTab?.url.host
    }

    /// Only web pages can be Boosted.
    private var boostHost: String? {
        guard let url = currentTab?.url, url.scheme == "http" || url.scheme == "https" else { return nil }
        let host = Boost.normalizeHost(url.host ?? "")
        return host.isEmpty ? nil : host
    }

    private let width: CGFloat = 300
    private let columns = Array(repeating: GridItem(.flexible(), spacing: NookDesign.Spacing.sm), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            actionTiles
            extensionsSection
            if currentHost != nil { settingsSection }
            Rectangle().fill(NookDesign.Surface.hairline).frame(height: 1)
            footer
        }
        .padding(NookDesign.Spacing.lg)
        .frame(width: width)
    }

    // MARK: - Actions

    /// Arc's top row: share, Boost, capture, sound.
    private var actionTiles: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            Menu {
                Button("Copy Link", systemImage: "link") {
                    guard let url = currentTab?.url.absoluteString else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url, forType: .string)
                    onDismiss()
                }
                if let url = currentTab?.url {
                    ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                }
            } label: {
                ActionTileLabel(icon: .share)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(ActionTileStyle())
            .alborHelp("Share")
            .disabled(currentTab == nil)

            Button {
                browserManager.openBoostPanel(in: windowState)
                onDismiss()
            } label: {
                ActionTileLabel(icon: .paintbrush)
            }
            .buttonStyle(ActionTileStyle())
            .alborHelp("Boost")
            .disabled(boostHost == nil)

            Button {
                onDismiss()
                withAnimation(NookDesign.Motion.spring) { windowState.isPortraitCaptureVisible = true }
            } label: {
                ActionTileLabel(icon: .camera)
            }
            .buttonStyle(ActionTileStyle())
            .alborHelp("Capture")
            .disabled(currentTab == nil)

            MuteButton(tab: currentTab)
        }
    }

    // MARK: - Extensions

    private var extensionsSection: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.sm) {
            // Albor (owner, 15 Dec 2026, after Zen): "Manage" appears when the pointer is over the section.
            HoverRevealHeader(title: "Extensions", action: "Manage", shown: hoverExtensions) {
                browserManager.openSettings(tab: .extensions)
                onDismiss()
            }

            let extensions = browserManager.extensionManager(for: windowState)?.installedExtensions.filter { $0.isEnabled } ?? []
            LazyVGrid(columns: columns, spacing: NookDesign.Spacing.sm) {
                ForEach(extensions, id: \.id) { ext in
                    ExtensionGridItem(
                        ext: ext,
                        isPinned: settings.pinnedExtensionIDs.contains(ext.id),
                        browserManager: browserManager,
                        windowState: windowState,
                        settings: settings
                    )
                }
                Button(action: openWebStore) {
                    ActionTileLabel(icon: .plus, compact: true)
                }
                .buttonStyle(ActionTileStyle())
                .alborHelp("Add Extension…")
            }
        }
        .contentShape(Rectangle())
        .onHover { hoverExtensions = $0 }
    }

    // MARK: - Developer Mode

    @State private var hoverExtensions = false

    @ViewBuilder private var settingsSection: some View {
        if let host = currentHost {
            let developer = settings.isDeveloperSite(host)
            SiteSettingRow(
                icon: .hammer,
                title: "Developer Mode",
                subtitle: developer ? "On" : "Off",
                isOn: developer
            ) {
                withAnimation(NookDesign.Motion.spring) { settings.setDeveloperSite(host, on: !developer) }
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Spacer()

            Menu {
                Button("Manage Boosts…") {
                    browserManager.openSettings(tab: .tweaks)
                    onDismiss()
                }
                Button("New Boost…") {
                    browserManager.openBoostPanel(in: windowState)
                    onDismiss()
                }
                .disabled(boostHost == nil)
                Divider()
                Button("Manage Extensions…") {
                    browserManager.openSettings(tab: .extensions)
                    onDismiss()
                }
                Button("Add Extension…", action: openWebStore)
            } label: {
                Color.clear.frame(width: NookDesign.Size.spaceIcon, height: NookDesign.Size.spaceIcon)
                    .frame(width: NookDesign.Size.iconButton + NookDesign.Spacing.xs,
                           height: NookDesign.Size.iconButton + NookDesign.Spacing.xs)
                    .background(NookDesign.Surface.fillPressed, in: Circle())
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            // Albor: live icon over the Menu (its label is drawn as a still image)
            .alborMenuIcon { AlborIcon(.more, size: NookDesign.Size.spaceIcon) }
            .alborHelp("More")
        }
    }

    /// Extensions come from the Chrome Web Store, whose pages get Nook's install button.
    private func openWebStore() {
        browserManager.tabs.open(url: ExtensionStore.chromeWebStoreURL, in: windowState, placement: .newTab)
        onDismiss()
    }
}

// MARK: - Tiles

/// Arc's square action tile: a raised dark key with a soft top light, pressing in a touch.
private struct ActionTileStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .background {
                NookDesign.Radius.shape(NookDesign.Radius.lg)
                    .fill(configuration.isPressed ? NookDesign.Surface.fillPressed
                          : isHovering && isEnabled ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill)
                    .overlay(alignment: .top) {
                        // The light catching the key's top edge.
                        NookDesign.Radius.shape(NookDesign.Radius.lg)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.12), .clear], startPoint: .top, endPoint: .center))
                    }
            }
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
            .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
            .onHoverTracking { isHovering = $0 }
    }
}

private struct ActionTileLabel: View {
    let icon: AlborIconName
    var compact = false

    var body: some View {
        AlborIcon(icon, size: compact ? NookDesign.Size.spaceIcon : NookDesign.Size.spaceIcon + 4)
            .frame(maxWidth: .infinity)
            .frame(height: NookDesign.Size.essentialsTile)
    }
}

// MARK: - Mute Button (reactive to tab state)

private struct MuteButton: View {
    let tab: PageSession?

    var body: some View {
        let muted = tab?.isAudioMuted ?? false
        Button {
            tab?.toggleMute()
        } label: {
            ActionTileLabel(icon: muted ? .volumeOff : .volume)
        }
        .buttonStyle(ActionTileStyle())
        .alborHelp(muted ? "Unmute" : "Mute")
        .disabled(tab == nil)
    }
}

// MARK: - Extension Grid Item

private struct ExtensionGridItem: View {
    let ext: InstalledExtension
    let isPinned: Bool
    let browserManager: BrowserManager
    let windowState: BrowserWindowState
    let settings: NookSettingsService

    @State private var isHovering = false
    @State private var badgeText: String?

    private var currentTab: PageSession? {
        browserManager.tabs.selectedSession(in: windowState)
    }

    var body: some View {
        Button {
            triggerExtensionAction()
        } label: {
            Group {
                if let iconPath = ext.iconPath, let nsImage = NSImage(contentsOfFile: iconPath) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: NookDesign.Size.essentialsFavicon + 2, height: NookDesign.Size.essentialsFavicon + 2)
                } else {
                    Image(systemName: "puzzlepiece.extension")
                        .font(NookDesign.Font.title)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: NookDesign.Size.essentialsTile)
            .overlay(alignment: .topTrailing) {
                if let badge = badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(NookDesign.Font.micro)
                        .foregroundStyle(.white)
                        .padding(.horizontal, NookDesign.Spacing.xs)
                        .padding(.vertical, 1)
                        .background(Color.red, in: Capsule())
                        .padding(NookDesign.Spacing.xs)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isPinned {
                    AlborIcon(.pin, size: 10, filled: true)
                        .foregroundStyle(.secondary)
                        .padding(NookDesign.Spacing.xs)
                }
            }
        }
        .buttonStyle(ActionTileStyle())
        .alborHelp(ext.name)
        .onHoverTracking { isHovering = $0 }
        .onAppear { refreshBadge() }
        .contextMenu {
            if isPinned {
                Button("Unpin from URL Bar") {
                    settings.pinnedExtensionIDs.removeAll { $0 == ext.id }
                }
            } else {
                Button("Pin to URL Bar") {
                    settings.pinnedExtensionIDs.append(ext.id)
                }
            }
        }
        .accessibilityLabel(ext.name)
        .accessibilityHint("Extension. Double-tap to activate.")
        .accessibilityAddTraits(.isButton)
    }

    private func triggerExtensionAction() {
        guard let ctx = ExtensionSetRegistry.shared.manager(for: windowState).getExtensionContext(for: ext.id) else { return }

        if ctx.webExtension.hasBackgroundContent {
            ctx.loadBackgroundContent { error in
                if let error { Logger(subsystem: "com.nook.browser", category: "ExtensionLibrary").error("Background wake failed: \(error.localizedDescription, privacy: .public)") }
            }
        }

        let adapter = ExtensionSetRegistry.shared.manager(for: windowState).actionAdapter(in: windowState)
        ExtensionSetRegistry.shared.manager(for: windowState).performAction(ctx, for: adapter)
    }

    private func refreshBadge() {
        guard let ctx = ExtensionSetRegistry.shared.manager(for: windowState).getExtensionContext(for: ext.id) else {
            badgeText = nil
            return
        }
        let adapter = ExtensionSetRegistry.shared.manager(for: windowState).actionAdapter(in: windowState)
        badgeText = ctx.action(for: adapter)?.badgeText
    }
}

// MARK: - Site Setting Row

/// Arc's settings row: a round icon, white when the setting is on, a title and its state.
/// Tapping the row flips it.
private struct SiteSettingRow: View {
    let icon: AlborIconName
    let title: String
    let subtitle: String
    let isOn: Bool
    let action: () -> Void

    @State private var isHovering = false
    private let iconSize: CGFloat = 32

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            AlborIcon(icon, size: NookDesign.Size.spaceIcon)
                // On reads as a filled key in either appearance: primary fill, glyph knocked out.
                .foregroundStyle(isOn ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                .frame(width: iconSize, height: iconSize)
                .background(isOn ? Color.primary : Color.primary.opacity(0.16), in: Circle())
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(NookDesign.Font.label)
                    .lineLimit(1)
                Text(subtitle)
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NookDesign.Spacing.xs)
        .padding(.vertical, NookDesign.Spacing.xs)
        .background(isHovering ? NookDesign.Surface.fill : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.md))
        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        .onHoverTracking { isHovering = $0 }
        .onTapGesture { withAnimation(NookDesign.Motion.quick) { action() } }
        .animation(NookDesign.Motion.quick, value: isOn)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}


/// A section title that shows a quiet button on its right while the pointer is over the section (Zen).
private struct HoverRevealHeader: View {
    let title: String
    let action: String
    let shown: Bool
    let onAction: () -> Void

    var body: some View {
        HStack {
            Text(title).font(NookDesign.Font.title)
            Spacer(minLength: 0)
            Button(action, action: onAction)
                .buttonStyle(.plain)
                .font(NookDesign.Font.body)
                .foregroundStyle(.secondary)
                .opacity(shown ? 1 : 0)
                .allowsHitTesting(shown)
        }
        .animation(NookDesign.Motion.hover(shown), value: shown)
    }
}
