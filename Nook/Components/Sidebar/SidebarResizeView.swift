// Licensed under GPL-3.0. See LICENSE.
import AppKit
import SwiftUI
import NookDesign
import NookWeb
import NookUI

/// Native cursor ownership keeps the resize cursor stable over the sidebar edge.
struct SidebarResizeView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var settings
    @Environment(\.nookUsesDefaultSpaceTheme) private var usesDefaultTheme
    @State private var startingWidth: CGFloat = 0
    @State private var drag = SidebarDrag(startingWidth: 0)
    @State private var didHide = false
    @State private var sessionID = UUID().uuidString
    /// Albor: the handle on the auto-hide card. It resizes the card and never hides the sidebar.
    var floating = false
    /// The floating card's grip: this much of the card's edge, plus `floatingOutset` beyond it.
    static let floatingWidth: CGFloat = 16
    static let floatingOutset: CGFloat = 4
    /// The pinned sidebar's grip, on the column's page-side edge; the line's centre sits this far from the page.
    /// Below 0 it lies on the edge itself: over the page's own hairline (its first point) and half a point of the
    /// sidebar, so the two never read as a double line (owner, 23 Dec 2026).
    static let pinnedWidth: CGFloat = 8
    static let pinnedEdgeGap: CGFloat = -0.25

    private var indicatorColor: NSColor {
        // A space without a colour: the chrome's own neutral (gold is kept for the brand).
        if usesDefaultTheme { return NookDesign.Surface.alborNeutralTint.withAlphaComponent(0.8) }
        return NSColor(browserManager.accentColor).withAlphaComponent(0.8)
    }

    var body: some View {
        SidebarResizeHandle(
            color: indicatorColor,
            // Albor (owner, 18 Dec 2026): on the floating card the line lies on the card's edge itself.
            // On the pinned sidebar it lies on the page's edge (owner, 23 Dec 2026; it was 1 pt off it).
            floatingEdgeX: floating
                ? (settings.sidebarPosition == .right ? Self.floatingOutset : Self.floatingWidth - Self.floatingOutset)
                : (settings.sidebarPosition == .right ? Self.pinnedEdgeGap : Self.pinnedWidth - Self.pinnedEdgeGap),
            onHover: { windowState.isSidebarResizeHovered = $0 },
            onStart: {
                guard windowState.isSidebarVisible || floating,
                      DragLockManager.shared.startDrag(ownerID: sessionID) else { return false }
                startingWidth = windowState.sidebarWidth
                drag = SidebarDrag(startingWidth: startingWidth)
                didHide = false
                return true
            },
            onDrag: { delta, velocity in
                guard !didHide else { return }
                let direction: CGFloat = settings.sidebarPosition == .right ? -1 : 1
                let step = drag.update(
                    raw: startingWidth + delta * direction,
                    velocity: velocity * direction,
                    now: ProcessInfo.processInfo.systemUptime
                )
                if step.haptic { Haptics.alignment() }
                if step.width == 0, floating {
                    // Albor: dragged shut on the card: stop at the narrowest width instead.
                    windowState.sidebarWidth = SidebarWidth.min
                    windowState.sidebarContentWidth = max(SidebarWidth.min - 16, 0)
                    return
                }
                if step.width == 0 {
                    // Dragged shut: keep the old width for the next time it opens. The handle goes
                    // away before mouseUp, so release the drag here.
                    didHide = true
                    DragLockManager.shared.endDrag(ownerID: sessionID)
                    windowState.isSidebarResizeHovered = false
                    browserManager.updateSidebarWidth(
                        min(max(startingWidth, SidebarWidth.min), SidebarWidth.max), for: windowState)
                    browserManager.saveSidebarWidthToDefaults()
                    browserManager.toggleSidebar(for: windowState)
                    return
                }
                guard step.width != windowState.sidebarWidth else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    // Do not broadcast BrowserManager.objectWillChange on every mouse event.
                    windowState.sidebarWidth = step.width
                    windowState.sidebarContentWidth = max(step.width - 16, 0)
                }
            },
            onEnd: {
                if !didHide {
                    browserManager.updateSidebarWidth(windowState.sidebarWidth, for: windowState)
                    browserManager.saveSidebarWidthToDefaults()
                }
                DragLockManager.shared.endDrag(ownerID: sessionID)
            },
            onReset: {
                browserManager.updateSidebarWidth(SidebarWidth.standard, for: windowState)
                browserManager.saveSidebarWidthToDefaults()
            }
        )
        // Albor (owner, 16 Dec 2026): the floating card's grip is wider; 8 was hard to catch over a page.
        .frame(width: floating ? Self.floatingWidth : Self.pinnedWidth)
        .padding(.vertical, 10)
        .onDisappear {
            windowState.isSidebarResizeHovered = false
            DragLockManager.shared.endDrag(ownerID: sessionID)
        }
    }
}

/// Albor's width line for the AI panels (owner, 23 Dec 2026): the sidebar's own handle, line and colour.
struct AlborWidthLine: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(\.nookUsesDefaultSpaceTheme) private var usesDefaultTheme
    @State private var starting: CGFloat = 0
    @State private var owner = UUID().uuidString
    /// The grip's width, and where in it the line's centre lies.
    let grip: CGFloat
    let lineX: CGFloat
    @Binding var width: CGFloat
    let widths: ClosedRange<CGFloat>
    /// Whether dragging left makes it wider (it stands right of the line).
    let growsLeft: Bool
    /// A double click goes back to this.
    var normal: CGFloat = AlborAIColumn.normalWidth

    private var color: NSColor {
        (usesDefaultTheme ? NookDesign.Surface.alborNeutralTint : NSColor(browserManager.accentColor)).withAlphaComponent(0.8)
    }

    var body: some View {
        SidebarResizeHandle(
            color: color,
            floatingEdgeX: lineX,
            onHover: { _ in },
            onStart: {
                guard DragLockManager.shared.startDrag(ownerID: owner) else { return false }
                starting = width
                return true
            },
            onDrag: { delta, _ in
                let new = min(max(starting + (growsLeft ? -delta : delta), widths.lowerBound), widths.upperBound)
                guard new != width else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { width = new }
            },
            onEnd: { DragLockManager.shared.endDrag(ownerID: owner) },
            onReset: { width = min(max(normal, widths.lowerBound), widths.upperBound) }
        )
        .frame(width: grip)
        .padding(.vertical, 10)
        .accessibilityHidden(true)
        .onDisappear { DragLockManager.shared.endDrag(ownerID: owner) }
    }
}

private struct SidebarResizeHandle: NSViewRepresentable {
    var color: NSColor
    var floatingEdgeX: CGFloat?
    var onHover: (Bool) -> Void
    var onStart: () -> Bool
    var onDrag: (CGFloat, CGFloat) -> Void
    var onEnd: () -> Void
    var onReset: () -> Void

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {
        view.callbacks = self
        view.updateIndicator()
    }

    final class Handle: NSView {
        var callbacks: SidebarResizeHandle?
        private var tracking: NSTrackingArea?
        private var hovered = false
        private var dragging = false
        private var startX: CGFloat = 0
        private var velocity = DragVelocity(startTime: 0)
        private var waitsForPointerMovement = false
        private var pendingAppearance: DispatchWorkItem?
        private let indicator = CALayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            indicator.cornerRadius = 2
            indicator.opacity = 0
            layer?.addSublayer(indicator)
            #if DEBUG
            // `width-lines`: every width line shown, for a picture; `width-lines-off` hides them.
            NotificationCenter.default.addObserver(self, selector: #selector(debugShow(_:)), name: .alborDebugCommand, object: nil)
            #endif
        }

        #if DEBUG
        @objc private func debugShow(_ note: Notification) {
            guard let word = note.object as? String, word.hasPrefix("width-lines") else { return }
            setIndicatorVisible(word == "width-lines", duration: 0)
        }
        #endif

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layout() {
            super.layout()
            updateIndicator()
        }

        func updateIndicator() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // Albor (owner, 18 Dec 2026): the same line on the pinned sidebar, on the page's edge.
            drawEdgeLine(at: callbacks?.floatingEdgeX ?? bounds.midX)
            CATransaction.commit()
        }

        /// Albor (owner, 18 Dec 2026): a thin line on the edge itself, along the straight run (the handle is inset 10; the cards' corners are
        /// R = page). 1.5 wide for most of its length, narrowing and fading to nothing over the last
        /// stretch at each end.
        private func drawEdgeLine(at edgeX: CGFloat) {
            let width: CGFloat = 1.5
            let cornerInset = max(0, NookDesign.Radius.card - 10)
            let rect = CGRect(x: edgeX - width / 2, y: cornerInset, width: width, height: max(0, bounds.height - cornerInset * 2))
            indicator.cornerRadius = 0
            indicator.backgroundColor = callbacks?.color.cgColor
            indicator.frame = rect
            // The taper: full width through the middle, curving to a point over the last 18% at each end
            // (owner: it held its width too briefly as a lens)...
            let h = rect.height, w = rect.width
            let t = h * 0.18
            let lens = CGMutablePath()
            lens.move(to: CGPoint(x: w / 2, y: 0))
            lens.addQuadCurve(to: CGPoint(x: w, y: t), control: CGPoint(x: w, y: t * 0.35))
            lens.addLine(to: CGPoint(x: w, y: h - t))
            lens.addQuadCurve(to: CGPoint(x: w / 2, y: h), control: CGPoint(x: w, y: h - t * 0.35))
            lens.addQuadCurve(to: CGPoint(x: 0, y: h - t), control: CGPoint(x: 0, y: h - t * 0.35))
            lens.addLine(to: CGPoint(x: 0, y: t))
            lens.addQuadCurve(to: CGPoint(x: w / 2, y: 0), control: CGPoint(x: 0, y: t * 0.35))
            lens.closeSubpath()
            let shape = CAShapeLayer()
            shape.frame = CGRect(origin: .zero, size: rect.size)
            shape.path = lens
            // ...and a fade over its last quarter at each end.
            let fade = CAGradientLayer()
            fade.frame = shape.frame
            fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
            fade.locations = [0, 0.12, 0.88, 1]
            fade.mask = shape
            indicator.mask = fade
        }

        override var mouseDownCanMoveWindow: Bool { false }

        private func containsPointer(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, window.isKeyWindow else { return false }
            return bounds.intersection(visibleRect).contains(convert(event.locationInWindow, from: nil))
        }

        private func setHovered(_ inside: Bool) {
            guard inside != hovered else { return }
            hovered = inside
            callbacks?.onHover(inside || dragging)
            (inside || dragging ? NSCursor.resizeLeftRight : NSCursor.arrow).set()
            pendingAppearance?.cancel()
            pendingAppearance = nil
            if dragging {
                setIndicatorVisible(true, duration: 0)
            } else if inside {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.hovered, !self.dragging else { return }
                    self.setIndicatorVisible(true, duration: 0.20)
                }
                pendingAppearance = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20, execute: work)
            } else {
                setIndicatorVisible(false, duration: 0.18)
            }
        }

        private func setIndicatorVisible(_ visible: Bool, duration: CFTimeInterval) {
            let target: Float = visible ? 1 : 0
            let current = indicator.presentation()?.opacity ?? indicator.opacity
            indicator.removeAnimation(forKey: "hoverFade")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            indicator.opacity = target
            CATransaction.commit()
            if duration > 0, current != target {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = current
                fade.toValue = target
                fade.duration = duration
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                indicator.add(fade, forKey: "hoverFade")
            }
        }

        deinit {
            pendingAppearance?.cancel()
        }

        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect, .enabledDuringMouseDrag], owner: self, userInfo: nil)
            addTrackingArea(area)
            tracking = area
        }
        override func cursorUpdate(with event: NSEvent) {
            if dragging || containsPointer(event) { NSCursor.resizeLeftRight.set() }
        }
        override func mouseEntered(with event: NSEvent) {
            guard !dragging, !waitsForPointerMovement else { return }
            setHovered(containsPointer(event))
        }
        override func mouseExited(with event: NSEvent) { setHovered(false) }
        override func mouseMoved(with event: NSEvent) {
            guard !dragging else { return }
            waitsForPointerMovement = false
            setHovered(containsPointer(event))
            // Albor: the page and the card below set their own cursor as the pointer moves; take it back each
            // time, and once more after they have had their turn.
            guard hovered else { return }
            NSCursor.resizeLeftRight.set()
            DispatchQueue.main.async { [weak self] in
                if self?.hovered == true { NSCursor.resizeLeftRight.set() }
            }
        }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { callbacks?.onReset(); return }
            dragging = callbacks?.onStart() ?? false
            startX = NSEvent.mouseLocation.x
            velocity = DragVelocity(startTime: event.timestamp)
            if dragging {
                pendingAppearance?.cancel()
                pendingAppearance = nil
                callbacks?.onHover(true)
                setIndicatorVisible(true, duration: 0)
            }
            updateIndicator()
        }
        override func mouseDragged(with event: NSEvent) {
            guard dragging else { return }
            NSCursor.resizeLeftRight.set()
            let x = NSEvent.mouseLocation.x
            let speed = velocity.add(dx: event.deltaX, time: event.timestamp)
            callbacks?.onDrag(x - startX, speed)
        }
        override func mouseUp(with event: NSEvent) {
            guard dragging else { return }
            dragging = false
            waitsForPointerMovement = true
            hovered = false
            pendingAppearance?.cancel()
            pendingAppearance = nil
            callbacks?.onHover(false)
            NSCursor.arrow.set()
            setIndicatorVisible(false, duration: 0.18)
            updateIndicator()
            callbacks?.onEnd()
            // Layout and tracking-area updates cannot re-show the handle after release.
            // Only a subsequent physical mouse movement may activate hover again.
        }

    }
}
