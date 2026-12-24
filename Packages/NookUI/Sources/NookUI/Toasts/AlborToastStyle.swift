// Licensed under GPL-3.0. See LICENSE.
//
//  AlborToastStyle.swift
//  Albor
//
//  The toast look (owner, 5 Dec 2026): clear Liquid Glass with a soft scrim under the words so
//  they stay readable over any page, a G2 (continuous) rounded rectangle rather than a pill,
//  top centre, across the toolbar's lower edge. Motion follows the Library button's download list: rise, un-blur
//  and fade on a small spring; leaving is quicker and calmer (docs/albor/motion.md).
//

import SwiftUI
import NookDesign

public enum AlborToastMetrics {
    /// Concentric: an action inset `actionInset` from the edge has radius `radius − actionInset`.
    public static let radius: CGFloat = NookDesign.Radius.xl            // 16
    public static let actionInset: CGFloat = NookDesign.Spacing.md      // 8
    public static let actionHeight: CGFloat = 28
    public static let actionRadius: CGFloat = radius - actionInset      // 8
    public static let minHeight: CGFloat = actionHeight + 2 * actionInset // 44
    public static let leading: CGFloat = NookDesign.Spacing.lg          // 12
    public static let maxWidth: CGFloat = 380
    /// Between stacked toasts.
    public static let gap: CGFloat = NookDesign.Spacing.sm              // 6
    /// Over the toolbar's lower edge, as Chrome's toast: half its height above, half on the page.
    public static let overlap: CGFloat = minHeight / 2                  // 22
    /// From the page's top when no toolbar is above it, and at least this from its sides.
    public static let top: CGFloat = NookDesign.Spacing.md              // 8
    public static let side: CGFloat = NookDesign.Spacing.md             // 8

    /// Scrim strength under the words. Worst case (a black page in Light, a white page in Dark,
    /// glass ignored) still gives primary text ≥ 4.5:1; see docs/albor/spacing-plan.md §toasts.
    public static func scrim(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.black.opacity(0.6) : Color.white.opacity(0.62)
    }
    /// The second line: primary, a little quieter (system `.secondary` fails on the worst case).
    public static let detailOpacity: Double = 0.85
}

public extension View {
    /// Clear Liquid Glass with a soft scrim, in a continuous rounded rectangle. With Reduce
    /// Transparency on it falls back to the solid floating surface.
    func alborToastSurface() -> some View {
        modifier(AlborToastSurface())
    }
}

private struct AlborToastSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = NookDesign.Radius.shape(AlborToastMetrics.radius)
        if #available(macOS 26.0, iOS 26.0, *), !reduceTransparency {
            // The glass is a layer behind the words, not their container: content inside a glass
            // effect gets vibrant styles that follow the page behind, not the scrim, and could
            // turn dark text onto the dark scrim. Here `.primary` is the plain appearance colour.
            content
                .background {
                    shape.fill(AlborToastMetrics.scrim(scheme))
                        .glassEffect(.clear, in: shape)
                }
                .clipShape(shape)
                .contentShape(shape)
        } else {
            content.nookFloatingSurface(in: shape, thick: true)
        }
    }
}

// MARK: - Motion

public extension AnyTransition {
    /// From the top edge: rises out of the toolbar, sharpens and fades in with a small spring
    /// (`Motion.panel`, shared with every small panel). Leaving: 0.8× and calmer.
    static var alborToast: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: AlborToastMotion(progress: 0), identity: AlborToastMotion(progress: 1))
                .animation(NookDesign.Motion.panel),
            removal: .modifier(active: AlborToastMotion(progress: 0), identity: AlborToastMotion(progress: 1))
                .animation(.interpolatingSpring(Spring(response: 0.26, dampingRatio: 0.96)))
        )
    }
}

private struct AlborToastMotion: ViewModifier {
    let progress: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: (1 - progress) * 6)
            .scaleEffect(0.96 + 0.04 * progress, anchor: .top)
            .offset(y: (1 - progress) * -14)
    }
}
