// Licensed under GPL-3.0. See LICENSE.
//
//  AlborUpdateChip.swift
//  Albor
//
//  Nook's update card (Nook/Components/Sidebar/UpdateNotification/SidebarUpdateNotification.swift),
//  moved to the right of the toolbar in both layouts. Its motion is reused as it was: the same
//  text, slide-up appear, hover spring, title sliding up 25 pt, button scaling in from 0.8, and the
//  2 s linear stripe loop. Changed on purpose, nothing else:
//   - colour: the space colour (brand v2 main action) with soft light bands, not green and white;
//   - the stripes repeat, so the end of each 2 s loop is the same picture as its start (Nook's one
//     stretched gradient snapped back every loop, which read as a jump);
//   - size: the toolbar's button height (28, concentric r12 in the 40 / r18 bar), so the button
//     fills the chip and no empty band is left above it.
//

import NookDesign
import NookUI
import NookWeb
import SwiftUI

struct AlborUpdateChip: View {
    var height: CGFloat = TopBarMetrics.buttonHeight

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(\.nookSettings) private var settingsManager
    @Environment(\.alborSpaceTint) private var spaceTint
    @Environment(\.alborSpaceAccent) private var spaceAccent
    @State private var isVisible: Bool = false
    @State private var isExpanded: Bool = false
    @State private var gradientPhase: Double = 0.0
    #if DEBUG
    /// Holds the chip open for snapshots: defaults write org.alborbrowser.albor.debug albor.debug.updateChipOpen -bool true
    @AppStorage("albor.debug.updateChipOpen") private var debugOpen = false
    #endif

    // continuous motion, not a state transition (Nook's value)
    private let gradientAnimationDuration: Double = 2.0

    private var shouldShowNotification: Bool {
        browserManager.updateAvailability != nil || settingsManager.debugToggleUpdateNotification
    }

    private var expanded: Bool {
        #if DEBUG
        if debugOpen { return true }
        #endif
        return isExpanded
    }

    var body: some View {
        if shouldShowNotification {
            ZStack {
                Text("New version of Albor available")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .offset(y: expanded ? -25 : 0)
                    .zIndex(2)

                if expanded {
                    Button(action: {
                        browserManager.installPendingUpdateIfAvailable()
                    }) {
                        Text("Restart and Update")
                            .font(NookDesign.Font.secondary.weight(.semibold))
                            .foregroundColor(NookDesign.Surface.onAction(accent: spaceAccent))   // readable on any space colour
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(
                                shape.fill(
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
            // As wide as the title, as Nook's card was; the button fills that and no more.
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: height)
            .background(shape.fill(NookDesign.Surface.control(tint: spaceTint)))
            .overlay(shape.strokeBorder(NookDesign.Surface.controlEdge(tint: spaceTint), lineWidth: NookDesign.Size.hairlineWidth))
            .clipShape(shape)
            .onHoverTracking { hovering in
                withAnimation(NookDesign.Motion.spring) {
                    isExpanded = hovering
                }
            }
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible ? 0 : 50)
            .animation(NookDesign.Motion.standard, value: isVisible)
            .animation(NookDesign.Motion.standard, value: expanded)
            .onAppear {
                isVisible = true
                withAnimation(.linear(duration: gradientAnimationDuration).repeatForever(autoreverses: false)) {
                    gradientPhase = 1.0
                }
            }
            .help("A new version of Albor is ready")
        }
    }

    private var shape: RoundedRectangle { NookDesign.Radius.shape(height / 2 - 2) }

    // MARK: - Stripes

    /// Nook's density: two band pairs per diagonal of the button.
    private let step: CGFloat = 0.5
    private let pairs = 8
    private var span: CGFloat { step * CGFloat(pairs) }
    /// Moves exactly one band pair per loop, toward the bottom right as Nook's did.
    private var stripeStart: CGFloat { -2 + CGFloat(gradientPhase) * step }

    private var stripes: Gradient {
        let base = NookDesign.Surface.action(accent: spaceAccent)
        let light = base.mix(with: .white, by: 0.18)   // soft: a gentle sheen, not white
        var stops: [Gradient.Stop] = []
        for i in 0..<pairs {
            stops.append(.init(color: base, location: CGFloat(i) / CGFloat(pairs)))
            stops.append(.init(color: light, location: (CGFloat(i) + 0.5) / CGFloat(pairs)))
        }
        stops.append(.init(color: base, location: 1))
        return Gradient(stops: stops)
    }
}
