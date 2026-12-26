// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFrost.swift
//  NookUI
//
//  Frosted glass behind the window's chrome (owner, 22 Dec 2026: Yab's looked cleaner than ours). The recipe is
//  Yab's (WindowBackdropView and BackdropVeil, Copyright 2026 Serafim Korablev, Apache-2.0; changed: SwiftUI, and
//  the side comes from the space's look): the system's floating-panel blur, kept live in windows you've clicked
//  away from, and a black or white veil over it. The veil holds the frost on the words' side, #090909 to #393939
//  under light words and #CCCCCC to #F5F5F5 under dark ones, whatever the wallpaper, so a thin coat of the
//  space's colour is enough on top.
//

#if os(macOS)
import AppKit
import SwiftUI

public struct AlborFrost: View {
    let isDark: Bool
    var veil = Self.veil

    /// Yab's: how much of the black or white lies on the blur.
    public static let veil = 0.6
    /// On the row of tabs' floating card (owner, 23 Dec 2026: "more like frosted glass"): thinner, so the
    /// blur shows and the card stands off the plain toolbar under it.
    public static let cardVeil = 0.35

    public init(isDark: Bool, veil: Double = Self.veil) {
        self.isDark = isDark
        self.veil = veil
    }

    public var body: some View {
        FrostBlur(isDark: isDark)
            .overlay((isDark ? Color.black : .white).opacity(veil))
    }
}

private struct FrostBlur: NSViewRepresentable {
    let isDark: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        // A theme's forced light or dark mode has to reach the material too.
        let name: NSAppearance.Name = isDark ? .darkAqua : .aqua
        if view.appearance?.name != name { view.appearance = NSAppearance(named: name) }
    }
}
#endif
