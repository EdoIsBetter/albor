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
/// While the intro plays it holds its mark and words back and tells the intro where its mark is;
/// at the hand-off the mark is simply there (the intro's mark lands exactly on it) and the
/// wordmark and the line quietly fade into place.
struct AlborHello: View {
    var onStart: () -> Void
    // Albor: hold back only while the intro plays or is still to play. It plays once ever now, so
    // "not played this launch" no longer means it will (that left the mark hidden on a reset).
    @State private var waiting = AlborIntro.isPlaying || AlborIntro.shouldPlay
    @State private var risen = !(AlborIntro.isPlaying || AlborIntro.shouldPlay)

    var body: some View {
        VStack(spacing: 0) {
            AlborMark(glyph: 96)
                .background {
                    GeometryReader { geometry in
                        AlborHelloMarkProbe(size: geometry.size)
                    }
                }
                .opacity(waiting ? 0 : 1)
            strip(delay: 0) {
                AlborWordmark(size: 52)
                    .foregroundStyle(AlborFirst.ink)
            }
            .padding(.top, 6)
            strip(delay: 0.12) {
                Text("A calm browser that feels like yours.")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(AlborFirst.soft)
            }
            .padding(.top, 18)
            strip(delay: 0.24) {
                Button("Get started", action: onStart)
                    .buttonStyle(AlborFirstButtonStyle()).keyboardShortcut(.defaultAction)
                    .disabled(!risen)
            }
            .padding(.top, 32)
        }
        .onReceive(NotificationCenter.default.publisher(for: .alborIntroWillPlay)) { _ in
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) { waiting = true; risen = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .alborIntroHandoff)) { _ in
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) { waiting = false }
            withAnimation(NookDesign.Motion.isReduced ? nil : .easeInOut(duration: 0.85)) { risen = true }
        }
        .onAppear {
            // No intro coming (it already played, or there's no film): show everything now.
            if !AlborIntro.isPlaying && AlborIntro.played { waiting = false; risen = true }
        }
    }

    /// The welcome copy fades in after the sun has settled, without moving.
    private func strip<Content: View>(delay: Double, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .opacity(risen ? 1 : 0)
            .animation(.easeInOut(duration: 0.85).delay(delay), value: risen)
    }
}

/// Report the actual screen rectangle; SwiftUI global coordinates can include safe-area offsets.
private struct AlborHelloMarkProbe: NSViewRepresentable {
    let size: CGSize
    func makeNSView(context: Context) -> AlborHelloMarkProbeView { AlborHelloMarkProbeView() }
    func updateNSView(_ view: AlborHelloMarkProbeView, context: Context) {
        view.logicalSize = size
        DispatchQueue.main.async { view.report() }
    }
}

private final class AlborHelloMarkProbeView: NSView {
    var logicalSize: CGSize = .zero
    override func layout() { super.layout(); report() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); report() }
    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); report() }
    func report() {
        guard let window, bounds.width > 0, bounds.height > 0 else { return }
        let pixelFrame = window.convertToScreen(convert(bounds, to: nil))
        let size = logicalSize.width > 0 && logicalSize.height > 0 ? logicalSize : bounds.size
        AlborIntro.helloMarkScreenFrame = CGRect(x: pixelFrame.midX - size.width / 2,
            y: pixelFrame.midY - size.height / 2, width: size.width, height: size.height)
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
            Text("Free and open source under GPL-3.0.")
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
