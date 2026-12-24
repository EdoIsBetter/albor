// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAICursor.swift
//  Albor
//
//  Where the AI clicks and types, shown on the page: an arrow in the space's colour with the AI's name (owner,
//  23 Dec 2026: one radius on every corner, slightly curved sides, no outline). The motion is Yab's AgentPointer
//  (Apache-2.0): it glides, presses, rings once and steps off. It lies over the page; the page can't see it.
//

import NookDesign
import NookWeb
import SwiftUI
import WebKit

enum AlborAICursor {
    /// Glides to `point` (the page's own coordinates) and returns as it presses, so the real click lands with it.
    /// Returns at once when the page isn't on screen.
    @MainActor
    static func press(_ point: CGPoint, on webView: WKWebView, name: String, accent: Color?) async {
        guard let window = webView.window, window.isVisible, !webView.isHiddenOrHasHiddenAncestor,
              webView.bounds.width > 1, webView.bounds.height > 1 else { return }
        let scale = webView.pageZoom * webView.magnification
        var top: CGFloat = 0
        if #available(macOS 26, *) { top = webView.obscuredContentInsets.top }
        let at = CGPoint(x: min(max(0, point.x * scale), webView.bounds.width),
                         y: min(max(0, point.y * scale + top), webView.bounds.height))
        let layer = webView.subviews.compactMap { $0 as? AlborAICursorLayer }.first ?? {
            let new = AlborAICursorLayer(frame: webView.bounds)
            webView.addSubview(new)
            return new
        }()
        layer.frame = webView.bounds
        layer.model.show(at, name: name, accent: accent, darkPage: isDark(webView.underPageBackgroundColor))
        // The press begins 0.4 s in; with Reduce Motion there is nothing to wait for.
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { try? await Task.sleep(for: .seconds(0.44)) }
    }

    /// The space's main colour in this window; nil (neutral grey) without one.
    @MainActor
    static func accent(_ state: BrowserWindowState, _ tabs: TabsController) -> Color? {
        guard !state.isIncognito, let id = state.spaceID, let space = tabs.space(id) else { return nil }
        return space.alborKeyPoint(draft: state.spaceDraftTheme).map { .alborAction($0) }
    }

    private static func isDark(_ color: NSColor?) -> Bool {
        guard let c = color?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { return false }
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent < 0.5
    }
}

/// Lies over the page and lets every click through.
private final class AlborAICursorLayer: NSView {
    let model = AlborAICursorModel()

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        clipsToBounds = true
        let host = NSHostingView(rootView: AlborAICursorView(model: model))
        host.sizingOptions = []
        host.safeAreaRegions = []   // else the hidden title bar pushes the arrow below what it presses
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }
}

@MainActor @Observable
private final class AlborAICursorModel {
    var at: CGPoint?
    var count = 0
    var name = ""
    var accent: Color?
    var darkPage = false

    func show(_ point: CGPoint, name: String, accent: Color?, darkPage: Bool) {
        self.name = name
        self.accent = accent
        self.darkPage = darkPage
        at = point
        count += 1
    }
}

private struct AlborAICursorView: View {
    let model: AlborAICursorModel
    @State private var pressed = false
    @State private var ring: CGFloat = 1
    @State private var ringing: Double = 0
    @State private var off = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { page in
            ZStack(alignment: .topLeading) {
                if let at = model.at {
                    ZStack(alignment: .topLeading) {
                        Circle()
                            .stroke((model.darkPage ? Color.white : .black).opacity(0.35), lineWidth: 1)
                            .frame(width: 24, height: 24)
                            .scaleEffect(ring)
                            .opacity(ringing)
                            .offset(x: -12, y: -12)
                        AlborCursorMark(name: model.name, accent: model.accent, tag: tag(at, in: page.size))
                            .scaleEffect(pressed ? 0.8 : 1, anchor: .topLeading)
                    }
                    .offset(x: at.x, y: at.y)   // the tip is the spot it clicks
                    .animation(still ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.45), value: at)
                    .opacity(off ? 0 : 1)
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(.easeOut(duration: 0.15), value: model.at == nil)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: model.count, initial: true) { _, count in if count > 0 { press(count) } }
    }

    /// Below and right of the arrow; on the other side near the page's edges, so the name is never cut.
    private func tag(_ at: CGPoint, in page: CGSize) -> CGSize {
        let width = AlborCursorMark.tagWidth(model.name)
        return CGSize(width: at.x + 15 + width > page.width - 4 ? -(width + 4) : 15,
                      height: at.y + 16 + 19 > page.height - 4 ? -23 : 16)
    }

    private func press(_ count: Int) {
        var now = Transaction()
        now.disablesAnimations = true
        withTransaction(now) { off = false }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(still ? 1.0 : 1.15))
            guard model.count == count else { return }
            if still { off = true } else { withAnimation(.easeOut(duration: 0.25)) { off = true } }
        }
        guard !still else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.4))   // it has arrived
            withAnimation(.linear(duration: 0.06)) { pressed = true }
            try? await Task.sleep(for: .seconds(0.07))
            withAnimation(.spring(response: 0.28, dampingFraction: 0.55)) { pressed = false }
            withTransaction(now) { ring = 1.2; ringing = 1 }
            withAnimation(.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.34)) { ring = 2; ringing = 0 }
        }
    }
}

/// The arrow, its tip at the top left, and the name beside it.
struct AlborCursorMark: View {
    let name: String
    let accent: Color?
    var tag = CGSize(width: 15, height: 16)

    static func tagWidth(_ name: String) -> CGFloat {
        ceil((name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium)]).width) + 16
    }

    var body: some View {
        let fill = NookDesign.Surface.action(accent: accent)
        ZStack(alignment: .topLeading) {
            AlborCursorArrow().fill(fill)
            AlborCursorArrow().stroke(fill, style: StrokeStyle(lineWidth: 2 * AlborCursorArrow.radius, lineJoin: .round))
            Text(name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NookDesign.Surface.onAction(accent: accent))
                .lineLimit(1)
                .fixedSize()
                .frame(width: Self.tagWidth(name), height: 19)
                .background(fill, in: Capsule())
                .offset(tag)
        }
        .frame(width: 20, height: 20, alignment: .topLeading)
        .compositingGroup()
    }
}

/// The arrow's inner line; the round stroke around it gives every corner the same radius.
struct AlborCursorArrow: Shape {
    static let radius: CGFloat = 2.9

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: .zero)
        path.addQuadCurve(to: CGPoint(x: 5.8, y: 12.4), control: CGPoint(x: 3.44, y: 5.95))
        path.addQuadCurve(to: CGPoint(x: -5.8, y: 12.4), control: CGPoint(x: 0, y: 9.3))
        path.addQuadCurve(to: .zero, control: CGPoint(x: -3.44, y: 5.95))
        path.closeSubpath()
        return path.applying(CGAffineTransform(rotationAngle: -42 * .pi / 180).translatedBy(x: 0, y: Self.radius))
    }
}
