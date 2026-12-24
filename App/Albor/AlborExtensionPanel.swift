// Licensed under GPL-3.0. See LICENSE.
//
//  AlborExtensionPanel.swift
//  Albor
//
//  Extension popups in a panel of Albor's own, as in Dia (owner, 19 Dec 2026), in place of NSPopover:
//  the extension's page runs edge to edge in a card shaped like the page card (R = 20, continuous, a
//  hairline edge and a soft shadow), with no glass margin around it. It opens beside the button that was
//  clicked, kept inside the window, morphing out of that button (the page's blur clearing as it grows).
//  It closes as the popover did: a click elsewhere, Esc, another app.
//
//  WebKit still makes the popup (its popover holds the page and its preferred size); the popover is
//  never shown. Closing the panel tells WebKit the popup closed (`closePopup`), so the next click opens
//  a fresh one.

import AppKit
import NookDesign
import OSLog
import QuartzCore
import WebKit

@MainActor
final class AlborExtensionPanel: NSPanel {
    private static let logger = Logger(subsystem: "org.alborbrowser.albor", category: "ExtensionPanel")

    /// The panel that is open, if any (one at a time, as with popovers).
    private(set) static var current: AlborExtensionPanel?

    static let radius: CGFloat = 20        // NookDesign.Radius.page
    static let gap: CGFloat = 8            // from the button that opened it
    static let windowInset: CGFloat = 8    // kept this far inside the browser window
    static let shadowMargin: CGFloat = 48  // room around the card for its shadow: it blurs out ~2 × 18, plus the 6 drop

    let popover: NSPopover
    private let webView: NSView
    private weak var anchorWindow: NSWindow?
    private let anchorRect: NSRect?        // the button, in screen coordinates
    private let onClose: () -> Void
    private let ownsWindow: (NSWindow) -> Bool   // windows the extension opened, which may take the keyboard

    private let shadowView = NSView()      // carries the shadow and the motion
    private let card = NSView()            // the rounded clip, its fill and the hairline; this is what morphs
    private let host = NSView()            // holds the page, which fades and un-blurs in as the card grows
    private var sizeObservation: NSKeyValueObservation?
    private var closing = false
    private var monitors: [Any] = []

    static func isShowing(_ popover: NSPopover?) -> Bool {
        guard let popover, let current else { return false }
        return current.popover === popover && current.isVisible
    }

    /// Shows `popover`'s page in a panel beside `anchor` (or near the top right of `window` without one).
    @discardableResult
    static func show(_ popover: NSPopover, anchor: NSView?, in window: NSWindow?, ownsWindow: @escaping (NSWindow) -> Bool, onClose: @escaping () -> Void) -> AlborExtensionPanel? {
        guard let page = popover.contentViewController?.view, let window = anchor?.window ?? window else { return nil }
        current?.dismiss(animated: false)
        let anchorRect = anchor.map { $0.window!.convertToScreen($0.convert($0.bounds, to: nil)) }
        let panel = AlborExtensionPanel(popover: popover, page: page, window: window, anchorRect: anchorRect, ownsWindow: ownsWindow, onClose: onClose)
        current = panel
        panel.present()
        return panel
    }

    private init(popover: NSPopover, page: NSView, window: NSWindow, anchorRect: NSRect?, ownsWindow: @escaping (NSWindow) -> Bool, onClose: @escaping () -> Void) {
        self.popover = popover
        self.webView = page
        self.anchorWindow = window
        self.anchorRect = anchorRect
        self.onClose = onClose
        self.ownsWindow = ownsWindow
        super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = window.level
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        appearance = window.effectiveAppearance

        let root = NSView()
        root.wantsLayer = true
        root.layer?.masksToBounds = false
        contentView = root

        shadowView.wantsLayer = true
        shadowView.layerUsesCoreImageFilters = true
        shadowView.layer?.masksToBounds = false
        root.addSubview(shadowView)

        // The card's own border is the hairline: a layer draws its border above its sublayers, so it sits
        // over the page's edge and follows the card's size and corners while it morphs.
        card.wantsLayer = true
        card.layer?.cornerRadius = Self.radius
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        card.layer?.borderWidth = 0.5
        shadowView.addSubview(card)

        host.wantsLayer = true
        card.addSubview(host)

        page.removeFromSuperview()
        page.translatesAutoresizingMaskIntoConstraints = true
        page.autoresizingMask = [.width, .height]
        host.addSubview(page)

        // WebKit gives the page's size as the popup's preferred size; the panel follows it.
        sizeObservation = popover.contentViewController?.observe(\.preferredContentSize, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.layoutPanel() }
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { dismiss(animated: true) }

    /// Keys the page let through (a game's arrow keys, say) end here; take them quietly, as the popover's
    /// window did, instead of AppKit's "nothing handled this" beep.
    override func noResponder(for eventSelector: Selector) {}

    override func resignKey() {
        super.resignKey()
        // A window the extension opened (a sign-in, say) may take the keyboard without closing the popup.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closing, !self.isKeyWindow else { return }
            if let key = NSApp.keyWindow, self.ownsWindow(key) { return }
            self.dismiss(animated: true)
        }
    }

    // MARK: - Size and place

    private var pageSize: NSSize {
        var size = popover.contentViewController?.preferredContentSize ?? .zero
        if size.width < 1 || size.height < 1 { size = webView.intrinsicContentSize }
        return NSSize(width: max(size.width, 40), height: max(size.height, 40))
    }

    /// Beside the button: to its left when it sits at the window's right edge (the edge chip), otherwise
    /// below it with right edges lined up; then kept inside the window.
    private func cardFrame() -> NSRect {
        let size = pageSize
        let bounds = (anchorWindow?.frame ?? NSScreen.main?.visibleFrame ?? .zero).insetBy(dx: Self.windowInset, dy: Self.windowInset)
        var origin: NSPoint
        if let a = anchorRect {
            if bounds.maxX - a.maxX < 60 {
                origin = NSPoint(x: a.minX - Self.gap - size.width, y: a.maxY - size.height)
            } else {
                origin = NSPoint(x: a.maxX - size.width, y: a.minY - Self.gap - size.height)
            }
        } else {
            origin = NSPoint(x: bounds.maxX - size.width, y: bounds.maxY - 44 - size.height)
        }
        origin.x = min(max(origin.x, bounds.minX), bounds.maxX - size.width)
        origin.y = min(max(origin.y, bounds.minY), bounds.maxY - size.height)
        return NSRect(origin: origin, size: size)
    }

    private func layoutPanel() {
        let cardRect = cardFrame()
        let m = Self.shadowMargin
        setFrame(cardRect.insetBy(dx: -m, dy: -m), display: true)
        shadowView.frame = NSRect(x: m, y: m, width: cardRect.width, height: cardRect.height)
        card.frame = shadowView.bounds
        host.frame = card.bounds
        webView.frame = host.bounds
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        card.layer?.borderColor = (dark ? NSColor.white : NSColor.black).withAlphaComponent(0.12).cgColor
        if let layer = shadowView.layer {
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowOpacity = dark ? 0.45 : 0.18
            layer.shadowRadius = 18
            layer.shadowOffset = CGSize(width: 0, height: -6)
            layer.shadowPath = CGPath(roundedRect: shadowView.bounds, cornerWidth: Self.radius, cornerHeight: Self.radius, transform: nil)
        }
        Self.logger.notice("Panel at \(NSStringFromRect(cardRect), privacy: .public)")
    }

    // MARK: - Motion

    /// The button, in the shadow view's coordinates (where the card's frame is (0, 0, W, H)).
    private func buttonRect() -> CGRect? {
        guard let a = anchorRect else { return nil }
        let origin = NSPoint(x: frame.minX + Self.shadowMargin, y: frame.minY + Self.shadowMargin)
        return CGRect(x: a.minX - origin.x, y: a.minY - origin.y, width: a.width, height: a.height)
    }

    private func present() {
        layoutPanel()
        anchorWindow?.addChildWindow(self, ordered: .above)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(webView)
        installMonitors()
        animate(opening: true)
    }

    func dismiss(animated: Bool) {
        guard !closing else { return }
        closing = true
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        sizeObservation = nil
        if Self.current === self { Self.current = nil }
        let finish = { [weak self] in
            guard let self else { return }
            self.anchorWindow?.removeChildWindow(self)
            self.orderOut(nil)
            self.onClose()
        }
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            animate(opening: false, completion: finish)
        } else {
            finish()
        }
    }

    /// Apple's zoom morph (owner, 19 Dec 2026): the button and the panel are one object. The panel, page
    /// and all, starts scaled down onto the button, cropped to the button's shape and corners, and springs
    /// out to full size, its crop opening to the whole card and its corners to 20 pt. Motion blur follows
    /// the speed: none at rest, strongest mid-flight. Closing zooms it back into the button.
    private func animate(opening: Bool, completion: (() -> Void)? = nil) {
        guard let cardLayer = card.layer, let shadowLayer = shadowView.layer else { completion?(); return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, opening { return }
        let full = CGRect(origin: .zero, size: shadowView.bounds.size)
        guard full.width > 0, full.height > 0 else { completion?(); return }
        let button = buttonRect() ?? CGRect(x: full.midX - 14, y: full.maxY - 28, width: 28, height: 28)

        // At the start the panel is scaled so the button's size fits inside it, and cropped to the
        // button's aspect at the corner nearest the button (the page's top corner on that side).
        let scale = max(button.width / full.width, button.height / full.height)
        let ax: CGFloat = button.midX >= full.midX ? 1 : 0, ay: CGFloat = button.midY >= full.midY ? 1 : 0
        let cropSize = CGSize(width: button.width / scale, height: button.height / scale)
        let crop = CGRect(x: (full.width - cropSize.width) * ax, y: (full.height - cropSize.height) * ay,
                          width: cropSize.width, height: cropSize.height)
        // Scale about the layer's origin, then move the crop's centre onto the button's centre.
        let shift = CGPoint(x: button.midX - scale * crop.midX, y: button.midY - scale * crop.midY)
        var small = CATransform3DMakeTranslation(shift.x, shift.y, 0)
        small = CATransform3DScale(small, scale, scale, 1)
        let smallRadius = min(NookDesign.Radius.sm, button.height / 2) / scale

        let shut = MorphState(transform: small, crop: crop, radius: smallRadius)
        let open = MorphState(transform: CATransform3DIdentity, crop: full, radius: Self.radius)
        let (from, to) = opening ? (shut, open) : (open, shut)

        // SwiftUI's .smooth spring (0.5 s) with a little bounce opening, none closing.
        let spring = CASpringAnimation(perceptualDuration: opening ? 0.5 : 0.38, bounce: opening ? 0.12 : 0)
        let duration = spring.settlingDuration
        func springy(_ key: String, _ a: Any, _ b: Any) -> CASpringAnimation {
            let anim = spring.copy() as! CASpringAnimation
            anim.keyPath = key
            anim.fromValue = a
            anim.toValue = b
            anim.duration = duration
            anim.fillMode = .both
            anim.isRemovedOnCompletion = false
            return anim
        }
        func keyframes(_ key: String, _ values: [Any], _ times: [NSNumber], length: CFTimeInterval) -> CAKeyframeAnimation {
            let anim = CAKeyframeAnimation(keyPath: key)
            anim.values = values
            anim.keyTimes = times
            anim.duration = length
            anim.calculationMode = .linear
            anim.fillMode = .both
            anim.isRemovedOnCompletion = false
            return anim
        }

        let blur = CIFilter(name: "CIGaussianBlur")!
        blur.name = "blur"
        blur.setValue(0, forKey: kCIInputRadiusKey)
        shadowLayer.filters = [blur]

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak cardLayer, weak shadowLayer] in
            if opening {
                cardLayer?.removeAllAnimations(); shadowLayer?.removeAllAnimations()
                shadowLayer?.filters = nil
            }
            completion?()
        }
        shadowLayer.add(springy("transform", from.transform, to.transform), forKey: "zoom.transform")
        // The crop: the card's bounds and lower-left corner move together, so the page stays in place
        // (view layers anchor at their lower-left corner).
        cardLayer.add(springy("bounds", from.crop, to.crop), forKey: "zoom.bounds")
        cardLayer.add(springy("position", from.crop.origin, to.crop.origin), forKey: "zoom.position")
        cardLayer.add(springy("cornerRadius", from.radius, to.radius), forKey: "zoom.radius")
        shadowLayer.add(springy("shadowPath", CGPath(roundedRect: from.crop, cornerWidth: from.radius, cornerHeight: from.radius, transform: nil),
                                CGPath(roundedRect: to.crop, cornerWidth: to.radius, cornerHeight: to.radius, transform: nil)), forKey: "zoom.shadow")

        // Motion blur: a spring is fastest early on, so the blur peaks there and is gone well before rest.
        let travel = opening ? duration * 0.55 : duration * 0.6
        shadowLayer.add(keyframes("filters.blur.inputRadius", [0, 9, 3, 0], [0, 0.22, 0.6, 1], length: travel), forKey: "zoom.blur")
        // It appears out of the button and, closing, melts into it.
        let target = shadowLayer.opacity
        if opening {
            shadowLayer.add(keyframes("opacity", [0, target, target], [0, 0.12, 1], length: duration), forKey: "zoom.fade")
        } else {
            shadowLayer.add(keyframes("opacity", [target, target, 0], [0, 0.55, 0.85], length: duration), forKey: "zoom.fade")
        }
        CATransaction.commit()
    }

    // MARK: - Closing as a transient popover does

    private func installMonitors() {
        // A click in another of Albor's windows closes the panel; the click still lands there.
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window !== self, !(event.window.map(self.ownsWindow) ?? false) {
                    self.dismiss(animated: true)
                }
            }
            return event
        }) { monitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss(animated: true) }
        }) { monitors.append(global) }
    }
}

/// One end of the panel's zoom: the panel's transform, the card's crop (in its own unscaled points) and corners.
private struct MorphState {
    var transform: CATransform3D
    var crop: CGRect
    var radius: CGFloat
}
