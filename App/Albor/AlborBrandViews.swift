// Licensed under GPL-3.0. See LICENSE.
//
//  AlborBrandViews.swift
//  Albor
//
//  The brand where it shows (brand system: "light, not paint"): the wordmark, the first-run
//  hello and the About window. Working UI stays clean.
//

import AppKit
import SwiftUI
import NookDesign

/// "albor" in Comfortaa (the brand system's wordmark direction D, OFL; bundled in Nook/Fonts).
struct AlborWordmark: View {
    var size: CGFloat = 28
    var body: some View {
        Text("albor")
            .font(.custom("Comfortaa", size: size).weight(.bold))
            .kerning(-0.01 * size)
            .accessibilityLabel("Albor")
    }
}

/// The Dawn mark at a visible glyph width (the SVG box is 120/92 of the glyph).
struct AlborMark: View {
    var glyph: CGFloat
    var color: Color = AlborNewTab.gold
    var body: some View {
        Image("AlborMark")
            .resizable()
            .renderingMode(.template)
            .foregroundStyle(color)
            .frame(width: glyph * AlborNewTab.boxPerGlyph, height: glyph * AlborNewTab.boxPerGlyph)
            .accessibilityHidden(true)
    }
}

/// First run: the mark as morning light, the wordmark, one line. (Replaces Nook's hello.)
struct AlborHello: View {
    var body: some View {
        VStack(spacing: 0) {
            AlborMark(glyph: 96)
            AlborWordmark(size: 40)
                .foregroundStyle(.white)
                .padding(.top, 8)
            Text("A calm, open-source browser.")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.top, 12)
        }
    }
}

/// About Albor: mark, wordmark, version, credit. Opened from the app menu.
struct AlborAboutView: View {
    @Environment(\.colorScheme) private var scheme
    private var version: String {
        let info = Bundle.main.infoDictionary
        return "Version \(info?["CFBundleShortVersionString"] as? String ?? "–") (\(info?["CFBundleVersion"] as? String ?? "–"))"
    }

    var body: some View {
        VStack(spacing: 0) {
            AlborMark(glyph: 64)
            AlborWordmark(size: 30).padding(.top, 6)
            Text(version)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 10)
            Text("Free and open source under GPL-3.0.\nBuilt on Nook, with thanks to its makers.")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
        }
        .padding(32)
        .frame(width: 320)
        .background {
            ZStack {
                Color(nsColor: NookDesign.Surface.alborWin)
                Image("AlborPaper").resizable(resizingMode: .tile).opacity(scheme == .dark ? 0.16 : 0.3)   // as the new tab page
            }
            .ignoresSafeArea()
        }
    }
}

@MainActor
enum AlborAbout {
    private static var window: NSWindow?

    static func show() {
        if let window { window.makeKeyAndOrderFront(nil); return }
        let window = NSWindow(contentViewController: NSHostingController(rootView: AlborAboutView()))
        window.title = "About Albor"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }
}
