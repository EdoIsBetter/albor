// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAICursor.swift
//  Albor
//
//  Where the AI clicks and types, shown on the page: the tutorials' arrow with the AI's name, and on arrival their
//  light in that AI's own colour (owner, 26 Dec 2026). The motion is Yab's AgentPointer (Apache-2.0): it glides,
//  presses and steps off. It lies over the page; the page can't see it.
//

import NookSettings
import SwiftUI
import WebKit

enum AlborAICursor {
    /// Glides to `point` (the page's own coordinates) and returns as it presses, so the real click lands with it.
    /// Returns at once when the page isn't on screen.
    @MainActor
    static func press(_ point: CGPoint, on webView: WKWebView, name: String) async {
        await press(point, on: webView, name: name, source: AlborAIBrand.shared.source(name: name))
    }

    @MainActor
    private static func press(_ point: CGPoint, on webView: WKWebView, name: String, source: AlborAIBrand.Source) async {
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
        layer.model.show(at, name: AlborAIBrand.shared.title(name, source), source: source, darkPage: isDark(webView.underPageBackgroundColor))
        // The page's own answer comes a moment later, while the arrow is still on its way: WebKit's goes stale when
        // light turns to dark, and a dark card on a white page is dark.
        let count = layer.model.count, model = layer.model
        webView.callAsyncJavaScript(underTip, arguments: ["x": point.x, "y": point.y], in: nil, in: .defaultClient) { answer in
            guard model.count == count, case .success(let value) = answer, let light = (value as? NSNumber)?.doubleValue else { return }
            model.darkPage = light < 0.5
        }
        // The press begins 0.4 s in; with Reduce Motion there is nothing to wait for.
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { try? await Task.sleep(for: .seconds(0.44)) }
    }

    #if DEBUG
    /// "ai-cursor:<name>", or "ai-cursor:own=<provider type>|<base URL>|<model id>" for Albor AI on a made-up
    /// provider, with the saved settings left alone. Three presses down the page.
    @MainActor
    static func debug(_ word: String, on webView: WKWebView) {
        guard word.hasPrefix("ai-cursor:") else { return }
        var name = String(word.dropFirst("ai-cursor:".count))
        var own: (provider: AIProviderConfig, model: String?)?
        let listed = !name.hasPrefix("fetch=")   // "fetch=" is "own=" with the table left out
        if name.hasPrefix("own=") || !listed {
            let parts = name.drop { $0 != "=" }.dropFirst().split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, let type = AIProviderType(rawValue: parts[0]) else { return }
            own = (AIProviderConfig(displayName: URL(string: parts[1])?.host ?? "Own AI", providerType: type, baseURL: parts[1]), parts[2])
            name = "Albor AI"
        }
        Task { @MainActor in
            for (x, y) in [(0.3, 0.35), (0.6, 0.55), (0.45, 0.75)] {
                let scale = webView.pageZoom * webView.magnification
                await press(CGPoint(x: webView.bounds.width * x / scale, y: webView.bounds.height * y / scale),
                            on: webView, name: name, source: AlborAIBrand.shared.source(name: name, own: own, listed: listed))
                try? await Task.sleep(for: .seconds(1.3))
            }
        }
    }
    #endif

    /// How light it is under the tip, 0 to 1: the first thing there with a colour behind it, else the page's canvas.
    private static let underTip = """
    const pen = Object.assign(document.createElement('canvas'), { width: 1, height: 1 }).getContext('2d');
    for (let part = document.elementFromPoint(x, y); part; part = part.parentElement) {
      pen.clearRect(0, 0, 1, 1);
      pen.fillStyle = getComputedStyle(part).backgroundColor;
      pen.fillRect(0, 0, 1, 1);
      const [r, g, b, a] = pen.getImageData(0, 0, 1, 1).data;
      if (a > 127) return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
    }
    const scheme = getComputedStyle(document.documentElement).colorScheme;
    return scheme.includes('dark') && (!scheme.includes('light') || matchMedia('(prefers-color-scheme: dark)').matches) ? 0 : 1;
    """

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
    var source = AlborAIBrand.Source.dawn
    var darkPage = false

    func show(_ point: CGPoint, name: String, source: AlborAIBrand.Source, darkPage: Bool) {
        self.name = name
        self.source = source
        self.darkPage = darkPage
        at = point
        count += 1
    }
}

private struct AlborAICursorView: View {
    let model: AlborAICursorModel
    @State private var arrived = false
    @State private var down = false
    @State private var spread: CGFloat = 1
    @State private var off = false
    /// Faded right out: the glow's timeline can stop.
    @State private var rest = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { page in
            ZStack(alignment: .topLeading) {
                if let at = model.at {
                    // A colour read from a site may come while it is on screen: one light fades into the other.
                    let light = AlborAIBrand.shared.light(model.source)
                    ZStack(alignment: .topLeading) {
                        cursor(at, in: page.size, light: light)
                            .id(light.label)
                            .transition(.opacity)
                    }
                    .animation(.easeInOut(duration: 0.35), value: light)
                    .offset(x: at.x, y: at.y)   // the tip is the spot it clicks
                    .animation(still ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.45), value: at)
                    .opacity(off ? 0 : 1)
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(.easeOut(duration: 0.15), value: model.at == nil)
        }
        .environment(\.colorScheme, model.darkPage ? .dark : .light)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: model.count, initial: true) { _, count in if count > 0 { press(count) } }
    }

    private func cursor(_ at: CGPoint, in page: CGSize, light: AlborAILight) -> some View {
        // Below and right of the arrow; on the other side near the page's edges, so it is never cut.
        let wide = AlborGuideMark.width(model.name), tall = AlborGuideMark.height
        let label = CGRect(x: at.x + 17 + wide > page.width - 4 ? -wide - 2 : 17,
                           y: at.y + 18 + tall > page.height - 4 ? -tall - 6 : 18,
                           width: wide, height: tall)
        let glow = AlborCoachStage.glowSize
        return ZStack(alignment: .topLeading) {
            // The tutorials' own glow: as wide, and soft enough that a word under it stays readable.
            AlborDawnLight(size: glow, light: light, strength: 0.42, still: still || !arrived || rest)
                .opacity(arrived ? 1 : 0)
                .offset(x: -glow.width / 2, y: -glow.height / 2)
            // The press: a little more of the same light, spreading.
            AlborDawnLight(size: CGSize(width: 96, height: 96), light: light, strength: 0.8, still: true)
                .scaleEffect(0.4 + 0.8 * spread)
                .opacity(1 - spread)
                .offset(x: -48, y: -48)
            AlborGuideMark(word: model.name, label: label, light: light, down: down,
                           turned: CGSize(width: at.x + 24 > page.width ? -1 : 1, height: at.y + 26 > page.height ? -1 : 1))
        }
        .frame(width: 20, height: 20, alignment: .topLeading)
    }

    private func press(_ count: Int) {
        var now = Transaction()
        now.disablesAnimations = true
        withTransaction(now) { off = false; rest = false; arrived = still; down = false; spread = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(still ? 1.6 : 1.9))
            guard model.count == count else { return }
            if still { off = true } else { withAnimation(.easeOut(duration: 0.25)) { off = true } }
            try? await Task.sleep(for: .seconds(0.25))
            if model.count == count { rest = true }
        }
        guard !still else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.4))   // it has arrived
            guard model.count == count else { return }
            withAnimation(.easeOut(duration: 0.25)) { arrived = true }
            withAnimation(.smooth(duration: 0.1)) { down = true }
            withTransaction(now) { spread = 0 }
            withAnimation(.easeOut(duration: 0.6)) { spread = 1 }
            try? await Task.sleep(for: .seconds(0.11))
            withAnimation(.spring(duration: 0.35, bounce: 0.35)) { down = false }
        }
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
