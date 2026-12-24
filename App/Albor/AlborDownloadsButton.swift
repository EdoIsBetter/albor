// Licensed under GPL-3.0. See LICENSE.
//
//  AlborDownloadsButton.swift
//  Albor
//
//  Owner, 12 Dec 2026: the Library panel is gone, so downloads get a toolbar button, as in
//  Safari and Dia. It shows while something downloads (with Nook's progress ring) and for ten
//  minutes after the last one finishes. A click opens a small list of recent files (Nook's own
//  hover-card rows); "Show All Downloads" opens the Library page on Downloads.
//

import NookDesign
import NookUI
import NookWeb
import SwiftUI

struct AlborDownloadsButton: View {
    let color: Color

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var recentlyFinished = false
    @State private var showsList = false

    /// How long the button stays after the last download finishes.
    private static let linger: Duration = .seconds(10 * 60)

    private var downloads: DownloadManager { browserManager.downloadManager }
    private var current: Download? { downloads.activeDownloads.max { $0.startDate < $1.startDate } }

    var body: some View {
        Group {
            if current != nil || recentlyFinished || showsList {
                Button { showsList.toggle() } label: {
                    Label { Text("Downloads") } icon: {
                        if let current {
                            CircularProgressView(progress: current.progress)
                                .scaleEffect(0.8)
                        } else {
                            AlborIcon(.download)
                        }
                    }
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(color)
                .buttonStyle(NookIconButtonStyleAlbor(on: showsList, radius: TopBarMetrics.buttonRadius, side: TopBarMetrics.control))
                .alborHelp("Downloads")
                .anchorPreference(key: DownloadsButtonAnchorKey.self, value: .bounds) { $0 }   // where a new one flies to
                .popover(isPresented: $showsList, arrowEdge: .bottom) { list }
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(NookDesign.Motion.spring, value: current != nil || recentlyFinished)
        // Each finished download restarts the ten minutes.
        .task(id: downloads.completedCount) {
            guard downloads.completedCount > 0 else { return }
            recentlyFinished = true
            try? await Task.sleep(for: Self.linger)
            if !Task.isCancelled { recentlyFinished = false }
        }
    }

    private var list: some View {
        let recent = downloads.recentDownloads
        return VStack(alignment: .leading, spacing: NookDesign.Spacing.sm) {
            Text("Downloads")
                .font(NookDesign.Font.label)
                .foregroundStyle(.secondary)
                .padding(.horizontal, NookDesign.Spacing.xs)
            if recent.isEmpty {
                Text("No downloads yet")
                    .font(NookDesign.Font.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                VStack(spacing: NookDesign.Spacing.rowGap) {
                    ForEach(recent, id: \.id) { download in
                        SidebarMenuHoverDownloadItem(download: download)
                    }
                }
            }
            Button {
                showsList = false
                windowState.sidebarMenuSelectedTab = .downloads
                withAnimation(NookDesign.Motion.standard) { windowState.isHistoryPageVisible = true }
            } label: {
                Text("Show All Downloads")
                    .font(NookDesign.Font.body)
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectNavButtonStyle())
        }
        .padding(NookDesign.Spacing.md)
        .frame(width: 320)
        .environmentObject(browserManager)
    }
}
