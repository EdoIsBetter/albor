// Licensed under GPL-3.0. See LICENSE.
//
//  WebsiteView.swift
//  Nook
//
//  Created by Maciek Bagiński on 28/07/2025.
//

import SwiftUI
import WebKit
import AppKit
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

// MARK: - Status Bar View
struct LinkStatusBar: View {
    let hoveredLink: String?
    let isCommandPressed: Bool
    let accentColor: Color
    @Environment(\.colorScheme) var colorScheme
    @State private var shouldShow: Bool = false
    @State private var hoverTask: Task<Void, Never>?
    @State private var displayedLink: String? = nil
    
    var body: some View {
        // Show the view if we have a link to display (current or last shown)
        if let link = displayedLink, !link.isEmpty {
            Text(displayText(for: link))
                .font(NookDesign.Font.secondary)
                .foregroundColor(textColor)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(.ultraThickMaterial)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(borderColor, lineWidth: 1)
                )
                .opacity(shouldShow ? 1 : 0)
                .animation(NookDesign.Motion.standard, value: shouldShow)
                .onChange(of: hoveredLink) {_,  newLink in
                    handleHoverChange(newLink: newLink)
                }
                .onAppear {
                    handleHoverChange(newLink: hoveredLink)
                }
                .onDisappear {
                    hoverTask?.cancel()
                    hoverTask = nil
                    shouldShow = false
                    displayedLink = nil
                }
        } else {
            Color.clear
                .onChange(of: hoveredLink) {_,  newLink in
                    handleHoverChange(newLink: newLink)
                }
        }
    }
    
    private func displayText(for link: String) -> String {
        let truncatedLink = truncateLink(link)
        if isCommandPressed {
            return "Open \(truncatedLink) in a new tab and focus it"
        } else {
            return truncatedLink
        }
    }
    
    private func handleHoverChange(newLink: String?) {
        // Cancel any existing task
        hoverTask?.cancel()
        hoverTask = nil
        
        if let link = newLink, !link.isEmpty {
            // New link - update displayed link immediately
            displayedLink = link
            
            // Wait then show if not already showing
            if !shouldShow {
                hoverTask = Task {
                    try? await Task.sleep(nanoseconds: 500_000_000) // 500ms
                    if !Task.isCancelled {
                        await MainActor.run { shouldShow = true }
                    }
                }
            }
        } else {
            // Link cleared - wait then hide
            hoverTask = Task {
                try? await Task.sleep(nanoseconds: 250_000_000) // 0.25s delay
                if !Task.isCancelled {
                    await MainActor.run {
                        shouldShow = false
                    }
                    // Clear displayed link after fade out animation completes
                    try? await Task.sleep(nanoseconds: 250_000_000) // 0.25s for fade out
                    if !Task.isCancelled {
                        await MainActor.run {
                            displayedLink = nil
                        }
                    }
                }
            }
        }
    }
    
    private func truncateLink(_ link: String) -> String {
        if link.count > 60 {
            let firstPart = String(link.prefix(30))
            let lastPart = String(link.suffix(30))
            return "\(firstPart)...\(lastPart)"
        }
        return link
    }
    
    private var backgroundColor: some View {
        Group {
            if colorScheme == .dark {
                // Dark mode: gradient background using accent color
                LinearGradient(
                    gradient: Gradient(colors: [
                        accentColor,
                        lighterAccentColor
                    ]),
                    startPoint: .leading,
                    endPoint: .trailing
                )
            } else {
                // Light mode: white background
                Color.white
            }
        }
    }
    
    private var lighterAccentColor: Color {
        #if os(macOS)
        // Blend the accent color with white for lighter variant
        let nsColor = NSColor(accentColor)
        if let blended = nsColor.blended(withFraction: 0.35, of: .white) {
            return Color(nsColor: blended)
        } else {
            return accentColor
        }
        #else
        return accentColor
        #endif
    }
    
    private var textColor: Color {
        if colorScheme == .dark {
            return Color.white
        } else {
            // Light mode: colored text using accent color
            return accentColor
        }
    }
    
    private var borderColor: Color {
        if colorScheme == .dark {
            return .white.opacity(0.2)
        } else {
            return accentColor.opacity(0.3)
        }
    }
}

struct WebsiteView: View {
    @EnvironmentObject private var hoverManager: HoverSidebarManager
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @EnvironmentObject var splitManager: SplitViewManager
    @Environment(\.nookSettings) var nookSettings
    @Environment(\.alborPageUnderToolbar) private var pageUnderToolbar
    @State private var hoveredLink: String?
    @State private var isCommandPressed: Bool = false
    @State private var isDropTargeted: Bool = false
    
    private let dragCoordinateSpace = "splitPreview"

    @Environment(\.alborPageRadius) private var cornerRadius

    private var webViewClipShape: AnyShape {
        // Albor: square at the top when the page sits flush under the toolbar or the developer bar.
        let hasTopBar = browserManager.showsDeveloperBar(in: windowState) || pageUnderToolbar

        if hasTopBar {
            return AnyShape(UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: cornerRadius,
                bottomTrailingRadius: cornerRadius,
                topTrailingRadius: 0,
                style: .continuous
            ))
        } else {
            return AnyShape(NookDesign.Radius.shape(cornerRadius))
        }
    }

    var body: some View {
        // Read observable properties directly so SwiftUI tracks changes
        let _ = windowState.compositorVersion
        ZStack() {
            Group {
                if browserManager.tabs.selectedSession(in: windowState) != nil {
                    GeometryReader { proxy in
                        // A page on its own has a place too, all of it, to make room from when a split opens.
                        let alone = windowState.selectedItemID.map { [$0: SplitRecord.Frame(x: 0, width: proxy.size.width)] }
                        AlborSplitMotion(frames: AlborSplitFrames(panes: windowState.shownSplit?.frames(in: proxy.size.width) ?? alone ?? [:])) { frames in
                          TabCompositorWrapper(
                            browserManager: browserManager,
                            hoverManager: hoverManager,
                            hoveredLink: $hoveredLink,
                            isCommandPressed: $isCommandPressed,
                            split: windowState.shownSplit,
                            frames: frames,
                            covered: AlborSplitFlight.of(windowState.id).covered,
                            windowState: windowState,
                            compositorVersion: windowState.compositorVersion,
                            selectedItemID: windowState.selectedItemID,
                            cornerRadius: cornerRadius,
                            squareTopCorners: browserManager.showsDeveloperBar(in: windowState) || pageUnderToolbar  // Albor
                          )
                        }
                        .coordinateSpace(name: dragCoordinateSpace)
                        // The page-frame shadow is drawn separately by WindowView, and the
                        // corners come from the container layer's cornerRadius. A clipShape mask,
                        // shadow or compositingGroup on this branch recomposites the
                        // WKWebView's live video layer and flashes it black one frame at a
                        // time during playback.
                        .background(
                            webViewClipShape
                                .fill(shouldShowSplit ? Color.clear : Color(nsColor: NookDesign.Surface.alborWin))
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        // Critical: Use allowsHitTesting to prevent SwiftUI from intercepting mouse events
                        // This allows right-clicks to pass through to the underlying NSView (WKWebView)
                        .allowsHitTesting(!browserManager.dialogManager.isVisible)
                        .contentShape(Rectangle())
                    }
                    // Removed SwiftUI contextMenu - it intercepts ALL right-clicks
                    // WKWebView's willOpenMenu will handle context menus for images
                } else {
                    EmptyWebsiteView()
                }
            }
            VStack {
                Spacer()
                if nookSettings.showLinkStatusBar {
                    HStack {
                        LinkStatusBar(
                            hoveredLink: hoveredLink,
                            isCommandPressed: isCommandPressed,
                            accentColor: browserManager.gradientColorManager.accentColor
                        )
                        .padding(10)
                        Spacer()
                    }
                }
                
            }
            
            // WebKit's PDF bar is off (BrowserConfiguration.applyPlatformPreferences); these replace it.
            if !shouldShowSplit,
               let session = browserManager.tabs.controllableSession(in: windowState),
               session.isDisplayingPDF,
               let webView = browserManager.getWebView(for: session.itemID, in: windowState.id) {
                VStack {
                    Spacer()
                    PDFControlsView(session: session, webView: webView)
                        .padding(.bottom, NookDesign.Spacing.xxxl)
                }
            }

            if !shouldShowSplit, let session = browserManager.tabs.controllableSession(in: windowState) {
                LoadErrorView(session: session)
                    .clipShape(webViewClipShape)
                BlockedPageView(session: session)
                LookupProgressView(session: session)
                    .clipShape(webViewClipShape)
                    .environment(browserManager.lookupManager)
            }

            // Link Previews: Shift held over a link in the page.
            if nookSettings.linkPreviews, !shouldShowSplit,
               let session = browserManager.tabs.controllableSession(in: windowState),
               !session.isPrivate, !session.isAgentPage {
                LinkPreviewHost(
                    session: session,
                    zoom: browserManager.getWebView(for: session.itemID, in: windowState.id)?.pageZoom ?? 1,
                    blocker: browserManager.contentBlockerManager)
                    .id(session.itemID)
            }

            // The unselected split panes can be translated from their context menus too.
            ForEach(splitManager.shownPanes(for: windowState.id).filter { $0 != windowState.selectedItemID }, id: \.self) { other in
                if let session = browserManager.tabs.session(for: other) { TranslationTaskHost(session: session) }
            }

            if let session = browserManager.tabs.controllableSession(in: windowState) {
                TranslationTaskHost(session: session)
            }

            // Albor: the result card of a selection command, near the selection.
            if !shouldShowSplit, let session = browserManager.tabs.controllableSession(in: windowState) {
                AlborSelectionCardHost(session: session, window: windowState.id)
                    .id(session.itemID)
            }

            // History, as a page over the web content (Cmd-Y).
            if windowState.isHistoryPageVisible {
                HistoryPageView()
                    .environmentObject(browserManager)
                    .environment(windowState)
                    // Albor: square at the top, where it meets the toolbar in the same card (rounded
                    // top corners left dark wedges there).
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: cornerRadius,
                                                      bottomTrailingRadius: cornerRadius, topTrailingRadius: 0, style: .continuous))
                    .transition(.opacity.combined(with: .scale(scale: 0.99)))
            }

            // Split preview overlay - shows cards during drag operations
            if splitManager.getSplitState(for: windowState.id).isPreviewActive {
                SplitPreviewOverlay()
                    .environmentObject(splitManager)
                    .environmentObject(browserManager)
                    .environment(windowState)
                    .coordinateSpace(name: dragCoordinateSpace)
                    .animation(
                        NookDesign.Motion.spring,
                        value: splitManager.getSplitState(for: windowState.id).isPreviewActive
                    )
            }

            // A glance or a screenshot of the window shows that an agent drives this page.
            if windowState.spaceID != nil, windowState.spaceID == browserManager.tabs.agentSpaceID {
                AgentFrame(shape: webViewClipShape, busy: browserManager.tabs.agentCallsInFlight > 0)
            }
        }
    }

}

/// The Agent space's frame and label over its page. Never takes a click.
private struct AgentFrame: View {
    let shape: AnyShape
    let busy: Bool

    var body: some View {
        AgentFrameStroke(shape: shape)
            .overlay(alignment: .top) {
                Label {
                    Text("Agent")
                } icon: {
                    // Styled here: the pulse hosts its view outside this one's environment.
                    AlborIcon(.sparkle, size: 13)
                        .foregroundStyle(.white)
                        .nookPulse(while: busy)
                }
                    .font(NookDesign.Font.captionStrong)
                    .foregroundStyle(.white)
                    .padding(.horizontal, NookDesign.Spacing.md)
                    .padding(.vertical, NookDesign.Spacing.xs)
                    .background(NookDesign.Surface.agentGradient, in: Capsule())
                    .padding(.top, NookDesign.Spacing.md)
            }
            .allowsHitTesting(false)
    }
}

/// The frame's stroke as Core Animation layers, a gradient masked to the outline. As a SwiftUI
/// shape it was shaded into a page-sized bitmap on the main thread, about 50 ms a tool call.
private struct AgentFrameStroke: NSViewRepresentable {
    let shape: AnyShape

    func makeNSView(context: Context) -> StrokeView { StrokeView() }

    func updateNSView(_ view: StrokeView, context: Context) {
        view.shape = shape
        view.needsLayout = true
    }

    final class StrokeView: NSView {
        var shape = AnyShape(Rectangle())
        private let gradient = CAGradientLayer()
        private let outline = CAShapeLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            gradient.colors = NookDesign.Surface.agentColors.map { NSColor($0).cgColor }
            gradient.startPoint = CGPoint(x: 0, y: 0)
            gradient.endPoint = CGPoint(x: 1, y: 1)
            outline.fillColor = nil
            outline.strokeColor = NSColor.black.cgColor
            outline.lineWidth = NookDesign.Surface.agentFrameWidth
            gradient.mask = outline
            layer?.addSublayer(gradient)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        // Top-left origin, as the SwiftUI shape and gradient have.
        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            // The stroke straddles the page's edge, so the layers reach half its width past it.
            let reach = outline.lineWidth / 2
            let frame = bounds.insetBy(dx: -reach, dy: -reach)
            let path = shape.path(in: CGRect(origin: CGPoint(x: reach, y: reach), size: bounds.size)).cgPath
            guard gradient.frame != frame || outline.path != path else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gradient.frame = frame
            outline.frame = gradient.bounds
            outline.path = path
            CATransaction.commit()
        }
    }
}

// MARK: - Split Preview Overlay
private struct SplitPreviewOverlay: View {
    @EnvironmentObject var splitManager: SplitViewManager
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    
    var body: some View {
        GeometryReader { geometry in
            let splitState = splitManager.getSplitState(for: windowState.id)
            let previewSide = splitState.previewSide
            let dragLocation = splitState.dragLocation
            let cardPadding: CGFloat = 20
            let cardWidth: CGFloat = 315
            let cardHeight: CGFloat = 522
            
            HStack(spacing: 0) {
                // Left card - vertically centered with magnetic effect
                VStack {
                    Spacer()
                    MagneticCardView(
                        side: .left,
                        icon: "rectangle.lefthalf.filled",
                        text: splitState.isSplit ? "Add at the left" : "Add left split",
                        isTabHovered: previewSide == .left,
                        dragLocation: dragLocation,
                        cardFrame: CGRect(
                            x: cardPadding,
                            y: (geometry.size.height - cardHeight) / 2,
                            width: cardWidth,
                            height: cardHeight
                        ),
                        geometry: geometry,
                        accentColor: browserManager.gradientColorManager.accentColor
                    )
                    Spacer()
                }
                .padding(.leading, cardPadding)
                
                Spacer()
                
                // Right card - vertically centered with magnetic effect
                VStack {
                    Spacer()
                    MagneticCardView(
                        side: .right,
                        icon: "rectangle.righthalf.filled",
                        text: splitState.isSplit ? "Add at the right" : "Add right split",
                        isTabHovered: previewSide == .right,
                        dragLocation: dragLocation,
                        cardFrame: CGRect(
                            x: geometry.size.width - cardPadding - cardWidth,
                            y: (geometry.size.height - cardHeight) / 2,
                            width: cardWidth,
                            height: cardHeight
                        ),
                        geometry: geometry,
                        accentColor: browserManager.gradientColorManager.accentColor
                    )
                    Spacer()
                }
                .padding(.trailing, cardPadding)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false) // Don't intercept mouse events - let drag handling work
        }
    }
}

// MARK: - Magnetic Card View
private struct MagneticCardView: View {
    let side: SplitViewManager.Side
    let icon: String
    let text: String
    let isTabHovered: Bool
    let dragLocation: CGPoint?
    let cardFrame: CGRect
    let geometry: GeometryProxy
    let accentColor: Color
    
    @EnvironmentObject var splitManager: SplitViewManager
    @Environment(BrowserWindowState.self) private var windowState
    
    @State private var offset: CGSize = .zero
    @State private var isMagneticallyActive: Bool = false
    
    // Computed property: card is hovered if previewSide matches OR if magnetically active
    private var cardIsHovered: Bool {
        let splitState = splitManager.getSplitState(for: windowState.id)
        return splitState.previewSide == side || isMagneticallyActive
    }
    
    var body: some View {
        SplitCardView(
            icon: icon,
            text: text,
            isTabHovered: cardIsHovered,
            accentColor: accentColor
        )
        .offset(offset)
        .scaleEffect(1.0) // Cards appear at full size
        .animation(
            NookDesign.Motion.spring,
            value: offset
        )
        .transition(.asymmetric(
            insertion: .scale(scale: 0.7, anchor: .center),
            removal: .scale(scale: 0.5, anchor: .center).combined(with: .opacity)
        ))
        .onChange(of: dragLocation) { _, location in
            guard let location = location else {
                if isMagneticallyActive {
                    isMagneticallyActive = false
                    offset = .zero
                    // Clear preview side when drag ends
                    splitManager.updatePreviewSide(nil, for: windowState.id)
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
                return
            }
            
            // dragLocation is in NSView coordinates (relative to container view, bottom-left origin)
            // cardFrame is in GeometryReader coordinates (top-left origin)
            // Convert NSView Y coordinate to SwiftUI coordinate space
            let geometryHeight = geometry.size.height
            let convertedLocation = CGPoint(x: location.x, y: geometryHeight - location.y)
            
            let cardCenter = CGPoint(x: cardFrame.midX, y: cardFrame.midY)
            
            // Check if drag is within card bounds (with some margin for magnetic effect)
            let margin: CGFloat = 50
            let expandedFrame = cardFrame.insetBy(dx: -margin, dy: -margin)
            
            if expandedFrame.contains(convertedLocation) {
                // Calculate magnetic offset (45% of distance to center)
                let dx = (convertedLocation.x - cardCenter.x) * 0.45
                let dy = (convertedLocation.y - cardCenter.y) * 0.45
                offset = CGSize(width: dx, height: dy)
                
                if !isMagneticallyActive {
                    isMagneticallyActive = true
                    // Update preview side to indicate this card is hovered
                    splitManager.updatePreviewSide(side, for: windowState.id)
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
            } else {
                if isMagneticallyActive {
                    isMagneticallyActive = false
                    offset = .zero
                    // Clear preview side when leaving card
                    splitManager.updatePreviewSide(nil, for: windowState.id)
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
            }
        }
    }
}

// MARK: - Tab Compositor Wrapper
struct TabCompositorWrapper: NSViewRepresentable {
    let browserManager: BrowserManager
    let hoverManager: HoverSidebarManager
    @Binding var hoveredLink: String?
    @Binding var isCommandPressed: Bool
    /// The split on screen, if any.
    var split: SplitRecord?
    /// Its panes' places, moving with the toolbars above them (AlborSplitView).
    var frames: AlborSplitFrames
    /// Panes a picture stands in for while they move between the split and the row (AlborSplitFlight).
    var covered: Set<UUID>
    let windowState: BrowserWindowState
    var compositorVersion: Int
    var selectedItemID: UUID?
    var cornerRadius: CGFloat
    var squareTopCorners: Bool

    /// Rounds the container's own layer instead of masking the SwiftUI branch:
    /// CALayer.cornerRadius composites directly, while a shape mask over the
    /// hosted WKWebView flashed its video layer black during playback.
    private func applyCornerRadius(to containerView: NSView) {
        guard let layer = containerView.layer else { return }
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        let bottom: CACornerMask = containerView.isFlipped
            ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        let top: CACornerMask = containerView.isFlipped
            ? [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            : [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        layer.maskedCorners = squareTopCorners ? bottom : bottom.union(top)
    }

    class Coordinator {
        weak var browserManager: BrowserManager?
        let windowState: BrowserWindowState
        var lastPanes: [UUID] = []
        var lastCurrentId: UUID? = nil
        var lastSize: CGSize = .zero
        var lastVersion: Int = -1
        var frameObserver: NSObjectProtocol? = nil
        init(browserManager: BrowserManager?, windowState: BrowserWindowState) {
            self.browserManager = browserManager
            self.windowState = windowState
        }
        deinit {
            if let token = frameObserver {
                NotificationCenter.default.removeObserver(token)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(browserManager: browserManager, windowState: windowState) }

    func makeNSView(context: Context) -> NSView {
        let containerView = ContainerView()
        containerView.wantsLayer = true
        // Use windowBackgroundColor instead of clear to prevent black flashes during
        // video playback when the WKWebView's GPU compositing layer briefly shows through.
        containerView.viewDidChangeEffectiveAppearance()
        applyCornerRadius(to: containerView)
        containerView.postsFrameChangedNotifications = true

        // Store reference to container view in WebViewCoordinator
        browserManager.webViewCoordinator?.setCompositorContainerView(containerView, for: windowState.id)
        
        // Install AppKit drag-capture overlay above all webviews
        let overlay = SplitDropCaptureView(frame: containerView.bounds)
        overlay.autoresizingMask = [NSView.AutoresizingMask.width, NSView.AutoresizingMask.height]
        overlay.browserManager = browserManager
        overlay.splitManager = browserManager.splitManager
        overlay.layer?.zPosition = 10_000
        containerView.addSubview(overlay)

        // Observe size changes to recompute pane layout when available width changes
        let coord = context.coordinator
        // MEMORY LEAK FIX: Capture coord weakly to break potential retain cycle
        // Coordinator → frameObserver token → closure → Coordinator
        coord.frameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification,
            object: containerView,
            queue: .main
        ) { [weak containerView, weak coord] _ in
            guard let cv = containerView else { return }
            // Only rebuild when bounds size actually changed — spurious frame
            // notifications (e.g. from SwiftUI layout passes) should not trigger
            // a compositor rebuild that could interrupt video playback.
            let newSize = cv.bounds.size
            guard coord?.lastSize != newSize else { return }
            if cv.showsSplit { cv.layoutPanes() } else { updateCompositor(cv) }
            coord?.lastSize = newSize
        }

        // Set up link hover callbacks for the selected page
        if let session = browserManager.tabs.selectedSession(in: windowState) {
            setupHoverCallbacks(for: session)
        }
        
        return containerView
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        applyCornerRadius(to: nsView)
        // Only rebuild compositor when meaningful inputs change
        let size = nsView.bounds.size
        let currentId = windowState.selectedItemID
        let compositorVersion = windowState.compositorVersion
        let panes = split?.shown.map(\.itemID) ?? []
        if let container = nsView as? ContainerView {
            container.split = split
            container.places = frames.panes
            container.covered = covered
            container.still = { [id = windowState.id] in AlborSplitFlight.of(id).takeStill($0) }
            container.radius = AlborSplitMetrics.radius(split, in: windowState.id, settings: browserManager.nookSettings)
        }
        let needsRebuild =
            context.coordinator.lastPanes != panes ||
            context.coordinator.lastCurrentId != currentId ||
            (context.coordinator.lastSize != size && split == nil) ||
            context.coordinator.lastVersion != compositorVersion

        if needsRebuild {
            let previousCurrentId = context.coordinator.lastCurrentId
            updateCompositor(nsView)
            context.coordinator.lastPanes = panes
            context.coordinator.lastCurrentId = currentId
            context.coordinator.lastSize = size
            context.coordinator.lastVersion = compositorVersion

            // Restore focus when tab changed (webview is now in hierarchy)
            if previousCurrentId != currentId {
                windowState.endTabSwitch()
                DispatchQueue.main.async {
                    guard let window = nsView.window else { return }
                    for subview in nsView.subviews.reversed() {
                        if subview is SplitDropCaptureView { continue }
                        if let webView = subview as? WKWebView, !webView.isHidden {
                            window.makeFirstResponder(webView)
                            return
                        }
                        // Split view: the selected pane's page
                        if let pane = subview as? SplitPaneView, pane.itemID == currentId,
                           let webView = pane.content.subviews.first(where: { $0 is WKWebView }) {
                            window.makeFirstResponder(webView)
                            return
                        }
                    }
                }
            }
        }
        
        (nsView as? ContainerView)?.layoutPanes()

        // Mark the selected page as accessed (resets its unload timer)
        if let session = browserManager.tabs.selectedSession(in: windowState) {
            browserManager.compositorManager.markTabAccessed(session.itemID)
            setupHoverCallbacks(for: session)
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.browserManager?.webViewCoordinator?.removeCompositorContainerView(for: coordinator.windowState.id)
    }

    private func updateCompositor(_ containerView: NSView) {
        // Non-destructive compositor: avoid removing/re-adding WKWebViews that are
        // already correctly positioned. Removing a WKWebView from its superview
        // disconnects its GPU video surface, causing black flashes during playback.

        let tabs = browserManager.tabs
        let selected = tabs.selectedSession(in: windowState)
        let split = browserManager.splitManager

        // While fullscreen, WebKit's window holds the page and leaves a placeholder here. Moving
        // either strands the page off screen when fullscreen ends, still playing.
        let pages = [selected] + split.shownPanes(for: windowState.id).map(tabs.session(for:))
        if pages.contains(where: { ($0?.webView?.fullscreenState ?? .notInFullscreen) != .notInFullscreen }) { return }

        // Identify overlay (always preserved)
        let overlay = containerView.subviews.compactMap { $0 as? SplitDropCaptureView }.first
        // Keep the drop overlay and resize divider separate from page content.
        let contentSubviews = containerView.subviews.filter {
            !($0 is SplitDropCaptureView) && !($0 is SplitDividerView)
        }

        // A drag preview leaves the panes alone; the drop cards draw over them.
        let paneIDs = split.shownPanes(for: windowState.id)

        if !paneIDs.isEmpty, let container = containerView as? ContainerView {
            container.showsSplit = true
            container.split = windowState.shownSplit
            // A pane stays while it is shown: taking a WKWebView out of its superview drops its
            // video surface, so adding, moving or closing one leaves the others where they are.
            var panes: [UUID: SplitPaneView] = [:]
            for view in contentSubviews {
                if let pane = view as? SplitPaneView, paneIDs.contains(pane.itemID), panes[pane.itemID] == nil {
                    panes[pane.itemID] = pane
                } else {
                    view.removeFromSuperview()
                }
            }
            for id in paneIDs {
                guard let session = tabs.ensureSession(for: id) else { continue }
                let pane = panes[id] ?? {
                    let pane = SplitPaneView(itemID: id, browserManager: browserManager, windowState: windowState)
                    containerView.addSubview(pane)
                    return pane
                }()
                pane.show(pageView(for: session, reusing: pane.content.subviews))
            }

            var dividers = containerView.subviews.compactMap { $0 as? SplitDividerView }
            while dividers.count > paneIDs.count - 1 { dividers.removeLast().removeFromSuperview() }
            while dividers.count < paneIDs.count - 1 {
                let divider = SplitDividerView()
                containerView.addSubview(divider)
                dividers.append(divider)
            }
            for (divider, id) in zip(dividers, paneIDs) {
                divider.itemID = id
                divider.onResize = { [weak windowState] share, minimum in
                    windowState?.split?.resize(id, share: share, minimum: minimum)
                }
                divider.onResizeEnded = { [weak browserManager, weak windowState] in
                    guard let windowState else { return }
                    browserManager?.tabs.mirror(windowState)
                }
            }
            container.layoutPanes()
        } else {
            (containerView as? ContainerView)?.showsSplit = false
            containerView.subviews.compactMap { $0 as? SplitDividerView }.forEach { $0.removeFromSuperview() }
            // Single tab (most common path during video playback)
            if let session = selected, !session.isUnloaded {
                setSingleWebView(pageView(for: session, reusing: contentSubviews), in: containerView, replacing: contentSubviews)
            } else {
                removeContentViews(contentSubviews)
            }
        }

        // Ensure overlay is on top
        if let overlay = overlay {
            overlay.frame = containerView.bounds
            overlay.autoresizingMask = [NSView.AutoresizingMask.width, NSView.AutoresizingMask.height]
            overlay.browserManager = browserManager
            overlay.splitManager = browserManager.splitManager
            overlay.windowId = windowState.id
            // Re-order to top if needed
            if overlay !== containerView.subviews.last {
                overlay.removeFromSuperview()
                containerView.addSubview(overlay)
            }
            overlay.layer?.zPosition = 10_000
        } else {
            let newOverlay = SplitDropCaptureView(frame: containerView.bounds)
            newOverlay.autoresizingMask = [NSView.AutoresizingMask.width, NSView.AutoresizingMask.height]
            newOverlay.browserManager = browserManager
            newOverlay.splitManager = browserManager.splitManager
            newOverlay.windowId = windowState.id
            newOverlay.layer?.zPosition = 10_000
            containerView.addSubview(newOverlay)
        }
    }

    /// Sets a single webview as the only content in the container without removing it
    /// if it's already the sole content subview. This prevents GPU video surface
    /// disconnection that causes black flashes during playback.
    private func setSingleWebView(_ desired: NSView, in containerView: NSView, replacing contentSubviews: [NSView]) {
        let isAlreadyCorrect = contentSubviews.count == 1 && contentSubviews.first === desired

        if !isAlreadyCorrect {
            // Remove stale content views
            for subview in contentSubviews where subview !== desired {
                subview.removeFromSuperview()
            }
            // Add the desired webview if not already a direct child
            if desired.superview !== containerView {
                containerView.addSubview(desired)
            }
        }

        desired.frame = containerView.bounds
        desired.autoresizingMask = [NSView.AutoresizingMask.width, NSView.AutoresizingMask.height]
        desired.isHidden = false
    }

    /// Removes all non-overlay content subviews
    private func removeContentViews(_ contentSubviews: [NSView]) {
        for subview in contentSubviews {
            subview.removeFromSuperview()
        }
    }

    /// Albor (owner, 19 Dec 2026): continuous (G2) corners like every other card edge, not circular
    /// arcs, so a split pane's corner nests in the window's as the single page does. `rect` is in an
    /// unflipped layer (maxY is the top), so SwiftUI's top corners (minY) take the bottom radii.
    static func createUnevenRoundedRectPath(
        rect: CGRect,
        topLeadingRadius: CGFloat,
        bottomLeadingRadius: CGFloat,
        bottomTrailingRadius: CGFloat,
        topTrailingRadius: CGFloat
    ) -> CGPath {
        UnevenRoundedRectangle(topLeadingRadius: bottomLeadingRadius, bottomLeadingRadius: topLeadingRadius,
                               bottomTrailingRadius: topTrailingRadius, topTrailingRadius: bottomTrailingRadius,
                               style: .continuous)
            .path(in: rect).cgPath
    }

    private func setupHoverCallbacks(for session: PageSession) {
        // Set up link hover callback
        session.onLinkHover = { [self] href in
            DispatchQueue.main.async {
                self.hoveredLink = href
                if let href = href {
                }
            }
        }
        
        // Set up command hover callback
        session.onCommandHover = { [self] href in
            DispatchQueue.main.async {
                self.isCommandPressed = href != nil
            }
        }
    }

    /// The session's live view when this window holds it, else the "Open in another window"
    /// placeholder (reused from `existing` when it already stands in for this item).
    private func pageView(for session: PageSession, reusing existing: [NSView]) -> NSView {
        let tabs = browserManager.tabs
        guard tabs.isPageShownElsewhere(session.itemID, from: windowState) else {
            return webView(for: session, windowId: windowState.id)
        }
        if let host = existing.compactMap({ $0 as? PageElsewhereHostView }).first(where: { $0.itemID == session.itemID }) {
            return host
        }
        let itemID = session.itemID
        let window = windowState
        return PageElsewhereHostView(itemID: itemID, rootView: PageElsewhereView(
            title: session.title,
            onShowHere: { tabs.takeControl(itemID, in: window) },
            onGoToWindow: { tabs.showOwnerWindow(of: itemID) }
        ))
    }

    private func webView(for session: PageSession, windowId: UUID) -> WKWebView {
        // One view per window: the session's primary in the first window, clones elsewhere.
        guard let coordinator = browserManager.webViewCoordinator else { return session.activeWebView }
        return coordinator.createWebView(for: session, in: windowId)
    }


}

// MARK: - WebsiteView Extensions

private extension WebsiteView {
    var shouldShowSplit: Bool { windowState.shownSplit != nil }
}

// MARK: - Container View that forwards right-clicks to webviews

/// Native events keep the drag captured when the pointer moves over either web page.
private final class SplitDividerView: NSView {
    /// The pane on its left.
    var itemID: UUID?
    /// That pane's share of the width, and the least either may have.
    var onResize: ((Double, Double) -> Void)?
    var onResizeEnded: (() -> Void)?
    private var dragStartX: CGFloat?
    private var dragStartShare: Double = 0.5

    override var mouseDownCanMoveWindow: Bool { false }

    override func resetCursorRects() {
        if !isHidden { addCursorRect(bounds, cursor: .resizeLeftRight) }
    }

    override func mouseDown(with event: NSEvent) {
        guard let parent = superview as? ContainerView,
              let pane = parent.split?.shown.first(where: { $0.itemID == itemID }) else { return }
        dragStartX = parent.convert(event.locationInWindow, from: nil).x
        dragStartShare = pane.share
    }

    override func mouseDragged(with event: NSEvent) {
        guard let parent = superview as? ContainerView, let dragStartX, let split = parent.split else { return }
        let usable = Double(parent.bounds.width - NookDesign.Chrome.splitGap * CGFloat(split.shown.count - 1))
        guard usable > 0 else { return }
        let x = parent.convert(event.locationInWindow, from: nil).x
        onResize?(dragStartShare + Double(x - dragStartX) / usable, Double(SplitViewManager.paneMinimum) / usable)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStartX != nil else { return }
        mouseDragged(with: event)
        dragStartX = nil
        onResizeEnded?()
    }
}

private class ContainerView: NSView {
    var split: SplitRecord?
    /// Where the panes are now: on their way while SwiftUI animates.
    var places: [UUID: SplitRecord.Frame] = [:]
    var covered = Set<UUID>()
    var still: ((UUID) -> CGImage?)?
    var radius = NookDesign.Radius.card

    /// Puts the panes and the dividers in their places, over the whole height.
    func layoutPanes() {
        guard showsSplit, let split else { return }
        let targets = split.frames(in: bounds.width)
        let order = split.shown.map(\.itemID)
        var placed: [UUID: SplitRecord.Frame] = [:]
        for pane in subviews.compactMap({ $0 as? SplitPaneView }) {
            guard let target = targets[pane.itemID] else { continue }
            let place = places[pane.itemID] ?? target
            placed[pane.itemID] = place
            pane.alphaValue = covered.contains(pane.itemID) ? 0 : 1
            pane.radius = radius
            pane.ends = (pane.itemID == order.first, pane.itemID == order.last)
            // On whole pixels, as SwiftUI puts the card's edge: between two, a light line showed along the page.
            let frame = backingAlignedRect(NSRect(x: place.x, y: 0, width: max(1, place.width), height: bounds.height), options: .alignAllEdgesNearest)
            if pane.frame != frame { pane.frame = frame }
            pane.settle(at: backingAlignedRect(NSRect(x: target.x, y: 0, width: max(1, target.width), height: bounds.height), options: .alignAllEdgesNearest).width) { still?(pane.itemID) }
            if abs(place.width - target.width) < 0.25 { pane.rest() }
        }
        for divider in subviews.compactMap({ $0 as? SplitDividerView }) {
            guard let id = divider.itemID, let place = placed[id] else { continue }
            let frame = NSRect(x: place.x + place.width, y: 0, width: NookDesign.Chrome.splitGap, height: bounds.height)
            if divider.frame != frame {
                divider.frame = frame
                window?.invalidateCursorRects(for: divider)
            }
        }
    }

    var showsSplit = false {
        didSet { if showsSplit != oldValue { updateBackground() } }
    }

    // Only the actual pages need the opaque video fallback. The split gutter must show
    // the single window-coordinate theme underneath, including its gradient and grain.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBackground()
    }

    private func updateBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = showsSplit ? NSColor.clear.cgColor : NookDesign.Surface.alborWin.cgColor
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let target = super.hitTest(point)
        // Exposed gutter belongs to the window frame; panes and their controls still
        // receive their own clicks, context menus and page selection normally.
        return target === self ? nil : target
    }

    // Don't intercept events - let them pass through to webviews
    override var acceptsFirstResponder: Bool { false }

    override func resetCursorRects() {
        // Empty: prevents NSHostingView and other ancestors from registering
        // arrow cursor rects over the webview. WKWebView uses NSCursor.set()
        // internally, which works correctly when cursor rects don't override it.
    }

    // Forward right-clicks to the webview below so context menus work
    override func rightMouseDown(with event: NSEvent) {
        // Find the webview at this point and forward the event
        let point = convert(event.locationInWindow, from: nil)
        // Use hitTest to find the actual view at this point (will skip overlay if hitTest returns nil)
        if let hitView = hitTest(point) {
            if let webView = hitView as? WKWebView {
                webView.rightMouseDown(with: event)
                return
            }
            // Check if hitView contains a webview
            if let webView = findWebView(in: hitView, at: point) {
                webView.rightMouseDown(with: event)
                return
            }
        }
        // Fallback: search all subviews
        for subview in subviews.reversed() {
            if let webView = findWebView(in: subview, at: point) {
                webView.rightMouseDown(with: event)
                return
            }
        }
        super.rightMouseDown(with: event)
    }
    
    private func findWebView(in view: NSView, at point: NSPoint) -> WKWebView? {
        let pointInView = view.convert(point, from: self)
        if view.bounds.contains(pointInView) {
            if let webView = view as? WKWebView {
                return webView
            }
            for subview in view.subviews {
                if let webView = findWebView(in: subview, at: point) {
                    return webView
                }
            }
        }
        return nil
    }
}
