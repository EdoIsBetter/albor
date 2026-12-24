// Licensed under GPL-3.0. See LICENSE.
//
//  MediaControlsView.swift
//  Nook
//
//  Created by apelreflex on 13/10/2025.
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

/// Reactive title display that re-renders when the tab's name changes.
/// Observation tracks the session's title.
private struct MediaControlsTabTitle: View {
    let tab: PageSession

    var body: some View {
        Text(tab.title)
            .font(NookDesign.Font.secondary)
            .foregroundStyle(Color.white)
            .padding(.top, 4)
            .lineLimit(1)
            .truncationMode(.tail)
            .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .leading)))
    }
}

struct MediaControlsView: View {
    /// Albor: the card in the sidebar, or, with tabs across the top, a toolbar button that opens it.
    enum Presentation {
        case sidebar
        case toolbar(Color)
    }

    private let presentation: Presentation
    @State private var showsCard = false

    init(presentation: Presentation = .sidebar) {
        self.presentation = presentation
    }

    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(WindowRegistry.self) private var windowRegistry
    @Environment(\.scenePhase) private var scenePhase
    @State private var hasActiveMedia: Bool = false
    @State private var activeMediaTab: PageSession?
    @State private var isHovering: Bool = false
    @State private var overrideIsPlaying: Bool? = nil
    @State private var overrideIsMuted: Bool? = nil
    @State private var mediaControlsManager: MediaControlsManager?
    @State private var updateTask: Task<Void, Never>?
    @State private var nowPlaying: MediaControlsManager.NowPlaying?

    private func run(_ action: @escaping (MediaControlsManager) async -> Void) {
        Task {
            guard let manager = mediaControlsManager else { return }
            await action(manager)
            await MainActor.run { updateMediaState() }
        }
    }

    // Width thresholds for collapsing behavior
    private var effectiveWidth: CGFloat {
        windowState.sidebarWidth - 16 // Account for horizontal padding
    }

    private var shouldShowFavicon: Bool {
        effectiveWidth >= 200
    }

    private var shouldShowPreviousButton: Bool {
        effectiveWidth >= 150
    }

    // Check if media is currently playing (derived from Tab state)
    private var isPlaying: Bool {
        if let overrideIsPlaying {
            return overrideIsPlaying
        }
        return activeMediaTab?.hasPlayingAudio == true || activeMediaTab?.hasPlayingVideo == true
    }

    private var isMuted: Bool {
        if let overrideIsMuted {
            return overrideIsMuted
        }
        return activeMediaTab?.isAudioMuted == true
    }

    /// The video showing above carries its own controls, so the bar stands down while it is up.
    /// Read here rather than by the sidebar so this view's own body tracks the change.
    private var isVideoShowing: Bool {
        windowState.sidebarPiPController?.isShowing == true
    }

    /// The tab the card is about, or nil while there is no card.
    private var cardTab: PageSession? {
        // The tab just returned to is in view; its bar would pop back for one debounce.
        guard hasActiveMedia, !isVideoShowing, let tab = activeMediaTab, tab.itemID != windowState.selectedItemID else { return nil }
        return tab
    }

    /// Albor (28 Nov 2026): the What's playing card. The artwork, blurred, lights the
    /// card from behind; equaliser bars move while it plays; a thin line shows how far in.
    private func card(_ tab: PageSession) -> some View {
        AlborNowPlayingCard(
            tab: tab,
            info: nowPlaying,
            isPlaying: isPlaying,
            isMuted: isMuted,
            isHovering: isHovering,
            canMaximize: tab.hasVideoContent || tab.hasPlayingVideo,
            maximizeLabel: AlborTabLayout.isTop ? "Show video in picture in picture" : "Show video in the sidebar",
            onPrevious: { run { await $0.previous(tab: tab) } },
            onPlayPause: {
                Task {
                    guard let manager = mediaControlsManager else { return }
                    let newState = await manager.playPause(tab: tab)
                    await MainActor.run {
                        if let newState { overrideIsPlaying = newState }
                        updateMediaState()
                    }
                }
            },
            onNext: { run { await $0.next(tab: tab) } },
            onReturn: {
                showsCard = false
                browserManager.tabs.select(tab.itemID, in: windowState)
            },
            onMute: {
                Task {
                    guard let manager = mediaControlsManager else { return }
                    let newMuted = await manager.toggleMute(tab: tab)
                    await MainActor.run {
                        if let newMuted { overrideIsMuted = newMuted }
                        updateMediaState()
                    }
                }
            },
            onMaximize: { maximize(tab) }
        )
    }

    /// Hover, and the poll for the page's title, artwork and position while the card shows.
    private func live(_ card: some View, for tab: PageSession) -> some View {
        card
            .onHoverTracking { hovering in
                withAnimation(NookDesign.Motion.quick) { isHovering = hovering }
            }
            .task(id: tab.itemID) {
                while !Task.isCancelled {
                    if let manager = mediaControlsManager, let info = await manager.nowPlaying(for: tab) {
                        if info != nowPlaying { nowPlaying = info }
                    }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
    }

    @ViewBuilder
    private var presented: some View {
        switch presentation {
        case .sidebar:
            Group {
                if let tab = cardTab {
                    live(card(tab).padding(.horizontal, 8).frame(maxWidth: .infinity), for: tab)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .animation(NookDesign.Motion.standard, value: hasActiveMedia)
            .animation(NookDesign.Motion.standard, value: shouldShowFavicon)
            .animation(NookDesign.Motion.standard, value: shouldShowPreviousButton)
        case .toolbar(let color):
            // A stack, not a Group: it stays in the window while empty, so what watches for
            // media keeps running. The tools row gives an empty one no gap.
            ZStack {
                if let tab = cardTab {
                    AlborMediaToolbarButton(color: color, playing: isPlaying, isOpen: $showsCard) {
                        live(card(tab), for: tab)
                    }
                }
            }
            .animation(NookDesign.Motion.spring, value: cardTab != nil)
            .onChange(of: cardTab == nil) { _, gone in
                if gone { showsCard = false }
            }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
                if note.object as? String == "media-card" { showsCard.toggle() }
            }
            #endif
            // This button arrives with the top layout: a video still docked has lost its sidebar.
            .onAppear { browserManager.sidebarPiPSidebarHidden(in: windowState) }
        }
    }

    var body: some View {
        presented
        .onAppear {
            if mediaControlsManager == nil {
                let manager = MediaControlsManager(browserManager: browserManager, windowState: windowState)
                manager.windowRegistry = windowRegistry
                mediaControlsManager = manager
            }
            updateMediaState()
        }
        // Trigger when pages open or close, or any page starts or stops playing
        .onChange(of: browserManager.tabs.sessions.count) { _, _ in
            updateMediaState()
        }
        .onChange(of: browserManager.tabs.sessions.contains { $0.hasPlayingAudio || $0.hasPlayingVideo }) { _, _ in
            updateMediaState()
        }
        // Trigger when user switches tabs
        .onChange(of: windowState.selectedItemID) { _, _ in
            updateMediaState()
        }
        // Minimising hands the bar a different page than it was last showing.
        .onChange(of: windowState.sidebarPiPController?.itemID) { _, _ in
            updateMediaState()
        }
        // Trigger when app becomes active (user switches back to app)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                updateMediaState()
            }
        }
        // Trigger when sidebar width changes to update collapsing behavior
        .onChange(of: windowState.sidebarWidth) { _, _ in
            // SwiftUI automatically recomputes shouldShowFavicon and shouldShowPreviousButton
            // when windowState.sidebarWidth changes, so no explicit update needed
        }
    }

    /// The counterpart of the video's minimise button. Falls back to system picture-in-picture
    /// when the video cannot be isolated, or the sidebar is only the hover overlay.
    private func maximize(_ tab: PageSession) {
        // Private tabs never report leaving, and another window's tab or PiP would lose its view.
        guard let controller = windowState.sidebarPiPController, !tab.isPrivate,
            !browserManager.tabs.isOnScreen(tab.itemID),
            let webView = browserManager.getWebView(for: tab.itemID, in: windowState.id) ?? tab.assignedWebView
        else { return }
        guard windowState.sidebarShown else { return PiPManager.shared.setPiP(true, for: tab, webView: webView) }
        if tab.hasPiPActive { PiPManager.shared.setPiP(false, for: tab, webView: webView) }
        controller.enter(session: tab, webView: webView, automatic: false) {
            PiPManager.shared.setPiP(true, for: tab, webView: webView)
        }
    }

    private func updateMediaState() {
        // Cancel any previous update task to debounce rapid calls
        updateTask?.cancel()

        updateTask = Task { @MainActor in
            // Small delay to debounce rapid successive calls
            try? await Task.sleep(nanoseconds: 50_000_000) // 50ms

            // Check if cancelled during sleep
            if Task.isCancelled { return }

            // Lazy initialization - create manager if it doesn't exist
            if mediaControlsManager == nil {
                let manager = MediaControlsManager(browserManager: browserManager, windowState: windowState)
                manager.windowRegistry = windowRegistry
                mediaControlsManager = manager
            }

            guard let manager = mediaControlsManager else {
                return
            }
            // A page the sidebar video was just minimised from wins over the manager's own
            // search, which matches on "is playing" and so skips a paused video and leaves the
            // previously played one showing.
            let foundTab = windowState.sidebarPiPController?.barSession ?? manager.findActiveMediaTab()

            var resolvedTab: PageSession? = foundTab

            if resolvedTab == nil, let current = activeMediaTab,
               let refreshed = browserManager.tabs.session(for: current.itemID) {
                let isCurrentWindowTab = windowState.selectedItemID == refreshed.itemID
                if !isCurrentWindowTab {
                    resolvedTab = refreshed
                }
            }

            // IMPORTANT: Media controls only show for BACKGROUND tabs with playing media
            // This is by design - if the user can see the video/player, they don't need sidebar controls
            if let candidate = resolvedTab,
               windowState.selectedItemID == candidate.itemID {
                resolvedTab = nil
            }

            let hasMedia = resolvedTab != nil

            if hasActiveMedia != hasMedia {
                hasActiveMedia = hasMedia
            }

            if activeMediaTab?.itemID != resolvedTab?.itemID {
                activeMediaTab = resolvedTab
            }

            // Actively sync title from the webview to catch YouTube SPA title changes
            // that KVO may have missed or that happened after the last state update
            if let resolvedTab {
                await manager.refreshTitle(for: resolvedTab)
            }

            if let resolvedTab {
                let liveState = resolvedTab.hasPlayingAudio || resolvedTab.hasPlayingVideo
                if let override = overrideIsPlaying, override == liveState {
                    overrideIsPlaying = nil
                }
                let liveMute = resolvedTab.isAudioMuted
                if let overrideMute = overrideIsMuted, overrideMute == liveMute {
                    overrideIsMuted = nil
                }
            } else {
                overrideIsPlaying = nil
                overrideIsMuted = nil
            }
        }
    }
}

/// Albor: the What's playing card.
private struct AlborNowPlayingCard: View {
    let tab: PageSession
    let info: MediaControlsManager.NowPlaying?
    let isPlaying: Bool
    let isMuted: Bool
    let isHovering: Bool
    let canMaximize: Bool
    let maximizeLabel: String
    let onPrevious: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void
    let onReturn: () -> Void
    let onMute: () -> Void
    let onMaximize: () -> Void

    private var title: String {
        let t = info?.title ?? ""
        return t.isEmpty ? tab.title : t
    }
    private var subtitle: String {
        if let a = info?.artist, !a.isEmpty { return a }
        return tab.url.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? ""
    }

    var body: some View {
        let shape = NookDesign.Radius.shape(16)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                artwork
                    .frame(width: 42, height: 42)
                    .clipShape(NookDesign.Radius.shape(4))   // concentric: the card's 16 less its 12 padding
                    .overlay(alignment: .bottomTrailing) {
                        AlborEqualizer(playing: isPlaying)
                            .frame(width: 14, height: 11)
                            .padding(3)
                            .background(.black.opacity(0.45), in: NookDesign.Radius.shape(5))
                            .offset(x: 4, y: 4)
                    }
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                    .onTapGesture(perform: onReturn)
                    .help("Go to this tab")
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                Spacer(minLength: 0)
            }

            if let info, info.duration > 1 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(.white.opacity(0.9))
                            .frame(width: geo.size.width * min(1, info.position / info.duration))
                    }
                }
                .frame(height: 3)
                .animation(.linear(duration: 1), value: info.position)
            }

            HStack(spacing: 0) {
                control("backward.fill", "Previous", action: onPrevious)
                Spacer(minLength: 0)
                Button(action: onPlayPause) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 34, height: 34)
                        .background(.white, in: Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .help(isPlaying ? "Pause" : "Play")
                Spacer(minLength: 0)
                control("forward.fill", "Next", action: onNext)
                Spacer(minLength: 0)
                control(isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", isMuted ? "Unmute" : "Mute", action: onMute)
                if canMaximize {
                    Spacer(minLength: 0)
                    control("pip.exit", maximizeLabel, action: onMaximize)
                }
            }
        }
        .padding(12)
        .background {
            ZStack {
                // Inside a clear layer, so the filled artwork can't grow the card.
                Color.clear.overlay {
                    artwork
                        .scaleEffect(2.4)
                        .blur(radius: 26)
                        .saturation(1.6)
                }
                Color.black.opacity(0.38)
                LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: .bottom)
            }
            .clipShape(shape)
        }
        .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        .scaleEffect(isHovering ? 1.01 : 1)
        .animation(NookDesign.Motion.quick, value: isHovering)
    }

    @ViewBuilder
    private var artwork: some View {
        if let url = info?.artwork {
            AsyncImage(url: url) { phase in
                if let image = phase.image { image.resizable().scaledToFill() } else { fallbackArt }
            }
        } else {
            fallbackArt
        }
    }

    private var fallbackArt: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.95, green: 0.55, blue: 0.3), Color(red: 0.55, green: 0.25, blue: 0.6)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            tab.favicon.resizable().scaledToFit().padding(10)
        }
    }

    private func control(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
    }
}

/// Three bars that dance while something plays and rest when paused.
struct AlborEqualizer: View {
    let playing: Bool
    var color: Color = .white

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !playing)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(0..<3, id: \.self) { i in
                    let phase = sin(t * (5.5 + Double(i) * 1.7) + Double(i) * 1.3)
                    Capsule().fill(color)
                        .frame(height: playing ? 3 + 8 * (0.5 + 0.5 * phase) : 3)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}
