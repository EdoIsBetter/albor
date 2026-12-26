// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarUpdateNotification.swift
//  Nook
//
//  Created by Jonathan Caudill on 27/09/2025.
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

struct SidebarUpdateNotification: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) var settingsManager
    @Environment(\.alborSpaceAccent) private var spaceAccent
    let downloadsMenuVisible: Bool
    @State private var isVisible: Bool = false
    @State private var isExpanded: Bool = false
    @State private var isHovering: Bool = false
    @State private var gradientPhase: Double = 0.0

    // continuous motion, not a state transition
    private let gradientAnimationDuration: Double = 2.0

    private var availability: BrowserManager.UpdateAvailability? {
        if let update = browserManager.updateAvailability {
            return update
        }
        if settingsManager.debugToggleUpdateNotification {
            return BrowserManager.UpdateAvailability(
                version: "9999.0",
                shortVersion: "Preview Build",
                releaseNotesURL: URL(string: "https://github.com/EdoIsBetter/albor/releases"),
                isDownloaded: true
            )
        }
        return nil
    }

    private var shouldShowNotification: Bool {
        availability != nil
    }

    private var notificationOffset: CGFloat {
        downloadsMenuVisible ? -80 : 0
    }

    var body: some View {
        if let availability, shouldShowNotification {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    ZStack {
                        // Albor (owner, 12 Dec 2026): a little info in the title's slot once it
                        // slides away: the version, and the release notes.
                        HStack(spacing: 6) {
                            Text("Albor \(availability.shortVersion)")
                                .foregroundStyle(NookDesign.Surface.glassSecondaryText)
                            if let notes = availability.releaseNotesURL {
                                Text("·").foregroundStyle(.tertiary)
                                Button("What's new") {
                                    browserManager.tabs.open(url: notes, in: windowState, placement: .newTab)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.primary)
                                .underline()
                            }
                        }
                        .font(NookDesign.Font.caption)
                        .lineLimit(1)
                        .opacity(isExpanded ? 1 : 0)
                        .padding(.bottom, 6)

                        Text("New version of Albor available")
                            .font(NookDesign.Font.secondary)
                            .foregroundStyle(.primary)
                            .offset(y: isExpanded ? -25 : 0)
                    }
                    .zIndex(2)

                    if isExpanded {
                        Button(action: {
                            installUpdate(wasDownloaded: availability.isDownloaded)
                        }) {
                            // Albor: the toolbar chip's colour fix kept (owner, 3 Dec 2026): the space
                            // colour with soft bands that repeat seamlessly, and text that reads on it.
                            Text("Restart and Update")
                                .font(NookDesign.Font.secondary.weight(.semibold))
                                .foregroundColor(NookDesign.Surface.onAction(accent: spaceAccent))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity)
                                .background(
                                    NookDesign.Radius.shape(NookDesign.Radius.md)
                                        .fill(
                                            LinearGradient(
                                                gradient: stripes,
                                                startPoint: UnitPoint(x: stripeStart, y: stripeStart),
                                                endPoint: UnitPoint(x: stripeStart + span, y: stripeStart + span)
                                            )
                                        )
                                )
                        }
                        .buttonStyle(PlainButtonStyle())
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.8).combined(with: .opacity),
                            removal: .scale(scale: 0.8).combined(with: .opacity)
                        ))
                        .zIndex(1)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                // Albor (owner, 24 Dec 2026): frosted glass, as the empty favourites above it.
                .nookFrostedControl(onChrome: true, in: NookDesign.Radius.shape(NookDesign.Radius.lg))
                .frame(maxWidth: .infinity)
                .onHoverTracking { hovering in
                    isHovering = hovering
                    withAnimation(NookDesign.Motion.spring) {
                        isExpanded = hovering
                    }
                }
            }
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible ? notificationOffset : 50)
            .animation(NookDesign.Motion.standard, value: isVisible)
            .animation(NookDesign.Motion.standard, value: notificationOffset)
            .animation(NookDesign.Motion.standard, value: isExpanded)
            .onAppear {
                showNotification()
                guard !NookDesign.Motion.isReduced else { return }   // Albor: the stripes stand still
                withAnimation(.linear(duration: gradientAnimationDuration).repeatForever(autoreverses: false)) {
                    gradientPhase = 1.0
                }
            }
            .onChange(of: shouldShowNotification) { _, newValue in
                if newValue {
                    showNotification()
                } else {
                    hideNotification()
                }
            }
        }
    }

    // MARK: - Stripes (from AlborUpdateChip)

    /// Nook's density: two band pairs per diagonal of the button.
    private let step: CGFloat = 0.5
    private let pairs = 8
    private var span: CGFloat { step * CGFloat(pairs) }
    /// Moves exactly one band pair per loop, so each loop ends on the picture it started with.
    private var stripeStart: CGFloat { -2 + CGFloat(gradientPhase) * step }

    private var stripes: Gradient {
        let base = NookDesign.Surface.action(accent: spaceAccent)
        let light = base.mix(with: .white, by: 0.18)
        var stops: [Gradient.Stop] = []
        for i in 0..<pairs {
            stops.append(.init(color: base, location: CGFloat(i) / CGFloat(pairs)))
            stops.append(.init(color: light, location: (CGFloat(i) + 0.5) / CGFloat(pairs)))
        }
        stops.append(.init(color: base, location: 1))
        return Gradient(stops: stops)
    }

    private func showNotification() {
        isVisible = true
    }

    private func hideNotification() {
        isVisible = false
    }

    private func installUpdate(wasDownloaded: Bool) {
        browserManager.installPendingUpdateIfAvailable()
    }
}
