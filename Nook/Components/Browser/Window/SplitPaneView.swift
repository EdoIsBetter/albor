// Licensed under GPL-3.0. See LICENSE.
//
//  SplitPaneView.swift
//  Nook
//
//  One pane's page in the split view, under its own toolbar (AlborSplitView). The compositor keeps
//  panes across refreshes so a web view never leaves its superview while its pane is shown.
//

import AppKit
import SwiftUI
import NookDesign
import NookSettings
import NookUI
import NookWeb

/// How a page was, over it while it is laid out at another width.
@MainActor
final class SplitStill {
    private weak var veil: CALayer?
    private let edge = CALayer()

    /// `size` is the picture's, from the top; it fades `after` a moment for the page to be ready under it.
    func show(_ still: CGImage, in layer: CALayer, size: CGSize, height: CGFloat, width: CGFloat, after: Double) {
        veil?.removeFromSuperlayer()
        let veil = CALayer()
        veil.contents = still
        veil.contentsGravity = .resize
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        veil.frame = CGRect(origin: CGPoint(x: 0, y: height - size.height), size: size)
        veil.zPosition = 1
        layer.addSublayer(veil)
        // Past the page while the edge is on its way, its last column goes on, whatever colours it has.
        edge.contents = still
        edge.contentsGravity = .resize
        edge.contentsRect = CGRect(x: 1 - 1 / CGFloat(still.width), y: 0, width: 1 / CGFloat(still.width), height: 1)
        edge.frame = CGRect(x: 0, y: 0, width: max(size.width, width), height: height)
        edge.zPosition = -1
        extend(in: layer)
        veil.opacity = 0
        CATransaction.setCompletionBlock { [weak veil] in veil?.removeFromSuperlayer() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.beginTime = CACurrentMediaTime() + after
        fade.duration = 0.18
        fade.fillMode = .backwards
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        veil.add(fade, forKey: "opacity")
        CATransaction.commit()
        self.veil = veil
    }

    func extend(in layer: CALayer) { if edge.contents != nil, edge.superlayer == nil { layer.addSublayer(edge) } }
    func rest() { if edge.superlayer != nil { edge.removeFromSuperlayer() } }
}

final class SplitPaneView: NSView {
    // A CGColor is frozen at creation; re-resolve it when light/dark changes.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        fill()
    }

    /// The page's own colour: a page growing with its pane draws a moment after it.
    private func fill() {
        let page = tabs?.session(for: itemID)
        let color = page?.pageBackgroundColor ?? page?.topBarBackgroundColor ?? NookDesign.Surface.alborWin
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = color.cgColor
        }
        if color != ground, let view = page?.webView {
            ground = color
            view.setGround(color)
        }
    }
    private weak var tabs: TabsController?
    private var ground: NSColor?

    let itemID: UUID
    /// The page view's parent.
    let content = NSView()
    /// The first and the last pane have a corner on the window's edge.
    var ends: (first: Bool, last: Bool) = (false, false) {
        didSet { if ends != oldValue { updateMask() } }
    }
    /// Less inside a coloured split (AlborSplitMetrics.radius).
    var radius = NookDesign.Radius.card {
        didSet { if radius != oldValue { updateMask() } }
    }
    private let maskLayer = CAShapeLayer()
    private weak var settings: NookSettingsService?
    private let windowID: UUID

    init(itemID: UUID, browserManager: BrowserManager, windowState: BrowserWindowState) {
        self.itemID = itemID
        self.settings = browserManager.nookSettings
        self.windowID = windowState.id
        self.tabs = browserManager.tabs
        super.init(frame: .zero)
        wantsLayer = true
        layer?.mask = maskLayer
        viewDidChangeEffectiveAppearance()
        content.frame = bounds
        content.autoresizingMask = [.height]
        addSubview(content)

        // The error page and the blocked-page card, over the page.
        let cover = SplitCoverHostingView(rootView: SplitPaneCover(itemID: itemID)
            .environment(browserManager.tabs)
            .environment(browserManager.lookupManager)
            .environmentObject(browserManager.gradientColorManager))
        cover.covers = { [weak browserManager] in
            guard let page = browserManager?.tabs.session(for: itemID) else { return false }
            return page.loadError != nil || page.blockedURL != nil || browserManager?.lookupManager.stage(forPage: page.url) != nil
        }
        cover.sizingOptions = []
        cover.safeAreaRegions = []
        cover.frame = bounds
        cover.autoresizingMask = [.width, .height]
        addSubview(cover)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Puts `view` in the pane, leaving it alone when it is already there.
    func show(_ view: NSView) {
        if view.superview !== content {
            content.subviews.forEach { $0.removeFromSuperview() }
            content.addSubview(view)
        }
        view.frame = content.bounds
        view.autoresizingMask = [.width, .height]
        view.isHidden = false
    }

    /// The page has the width its pane is going to at once, and the pane's edge uncovers it: laid out again
    /// on every step, it fell behind and left a blank strip. `still` is how it was, fading over the change.
    func settle(at width: CGFloat, still: () -> CGImage?) {
        guard abs(content.frame.width - width) > 0.25 || content.frame.height != bounds.height else { return }
        let old = content.frame.size, isNew = old.width < 2 || abs(old.width - width) < 40 || old.height != bounds.height
        // A page that was on its own shows nothing for a moment in its new place: its picture is there meanwhile.
        let isEntering = old.width < 2
        if !isNew || isEntering, window != nil, let still = still() {
            let size = isEntering ? CGSize(width: width, height: width * CGFloat(still.height) / CGFloat(max(1, still.width))) : old
            if let layer { picture.show(still, in: layer, size: size, height: bounds.height, width: width, after: isEntering ? 0.2 : 0.05) }
        } else if !isNew, let layer {
            picture.extend(in: layer)
        }
        content.frame = NSRect(x: 0, y: 0, width: width, height: bounds.height)
    }
    private let picture = SplitStill()

    /// It has arrived: nothing is past the page any more.
    func rest() { picture.rest() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateMask()
        fill()
    }

    private func updateMask() {
        let radius = self.radius
        // Toggling the border resizes the pane, so this reruns through setFrameSize.
        let outer = AlborLayout.pageIsCard(in: windowID, settings: settings) ? radius : 0
        // Square at the top, where the page meets its toolbar.
        maskLayer.path = TabCompositorWrapper.createUnevenRoundedRectPath(
            rect: bounds,
            topLeadingRadius: 0,
            bottomLeadingRadius: ends.first ? outer : radius,
            bottomTrailingRadius: ends.last ? outer : radius,
            topTrailingRadius: 0
        )
    }
}

/// What a tab shows over a page that failed to load, that the ad blocker stopped, or that Look It
/// Up is still writing.
private struct SplitPaneCover: View {
    let itemID: UUID

    @Environment(TabsController.self) private var tabs

    var body: some View {
        if let session = tabs.session(for: itemID) {
            ZStack {
                LoadErrorView(session: session)
                BlockedPageView(session: session)
                LookupProgressView(session: session)
            }
        }
    }
}

/// Fills the pane, and passes clicks to the page while it has nothing to show.
private final class SplitCoverHostingView<Content: View>: NSHostingView<Content> {
    var covers: () -> Bool = { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        covers() ? super.hitTest(point) : nil
    }
}
