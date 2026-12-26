// Licensed under GPL-3.0. See LICENSE.
//
//  AlborEdgeChip.swift
//  Albor
//
//  Owner, 15 Dec 2026: Notes and Ask Albor left the toolbar. Moving the pointer to the page's right
//  edge floats a small chip there with the extensions, Notes and Ask Albor. 21 Dec 2026: only the
//  middle of the edge, after a short rest.

import SwiftUI
import AppKit
import NookDesign
import NookSettings
import NookWeb
import NookUI

struct AlborEdgeChip: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    @AppStorage(AlborPrefs.Key.showNotesButton) private var notesButton = true
    @AppStorage(AlborPrefs.Key.showChatButton) private var chatButton = true

    @State private var shown = false
    @State private var frame: CGRect = .zero
    @State private var monitors: [Any] = []
    /// The wait before the chip comes out, while the pointer rests in the trigger.
    @State private var dwell: Task<Void, Never>?

    // Owner, 21 Dec 2026: it came out too easily. Only the middle of the edge triggers (level with the
    // chip), the pointer has to rest there a moment, and never while a mouse button is held.
    /// How close to the page's right edge the pointer must be, in points.
    private static let triggerWidth: CGFloat = 6
    /// How far above and below the chip the trigger reaches (owner, 21 Dec 2026: 24 was a little too hard to hit).
    private static let triggerMargin: CGFloat = 48
    /// How long the pointer must stay in the trigger.
    private static let dwellTime: Duration = .milliseconds(120)

    /// The chip is a 16 rectangle round 6 of padding, so its buttons are 10 (concentric).
    private static let corner: CGFloat = 16
    private static let buttonRadius: CGFloat = 10

    // Owner, 18 Dec 2026: kept while the pointer is over it or near it, gone the moment it leaves, all
    // from where the pointer is (no hover events to flicker as it slides).
    /// Past the window's right edge, still the edge (the pointer overshoots when pushed right).
    private static let overshootSlack: CGFloat = 12
    /// How far left of, above and below the chip the pointer can stray and keep it out.
    private static let keepOpenMargin: CGFloat = 16
    /// Above and below the window, still inside it.
    private static let verticalSlack: CGFloat = 24
    private var extensions: [InstalledExtension] {
        browserManager.extensionManager(for: windowState)?.installedExtensions.filter { $0.isEnabled } ?? []
    }

    private var showsAsk: Bool {
        chatButton && browserManager.nookSettings?.showAIAssistant ?? false   // stays while the panel is open (owner, 21 Dec 2026)
    }

    /// Settings can leave the chip with nothing in it; then it never comes out.
    private var isEmpty: Bool { extensions.isEmpty && !notesButton && !showsAsk }

    private var staysStill: Bool {
        NookDesign.Motion.isReduced || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Where the chip sits (or will, while hidden): centred on the edge, its height worked out from
    /// what it holds, so it needn't be on screen to be measured.
    private var chipRect: CGRect {
        let button = NookDesign.Size.iconButton
        let count = extensions.count
        var heights = Array(repeating: button, count: count)
        if count > 0, notesButton || showsAsk { heights.append(5) }   // the divider: 1 and 2 above and below
        if notesButton { heights.append(button) }
        if showsAsk { heights.append(button) }
        let height = heights.reduce(0, +) + NookDesign.Spacing.xs * CGFloat(heights.count - 1) + 2 * 6
        let width = button + 2 * 6
        return CGRect(x: frame.maxX - NookDesign.Spacing.sm - width, y: frame.midY - height / 2,
                      width: width, height: height)
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            // Never hit-tested: the page's own scroll bar lives on this edge.
            Color.clear.allowsHitTesting(false)
            if shown, !isEmpty {
                chip
                    .padding(.trailing, NookDesign.Spacing.sm)
                    .transition(staysStill ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .onAppear(perform: start)
        .onDisappear(perform: stop)
    }

    private var chip: some View {
        VStack(spacing: NookDesign.Spacing.xs) {
            ForEach(extensions, id: \.id) { ext in
                // Owner, 18 Dec 2026: the topmost one's top corners are concentric with the chip.
                ExtensionActionButton(ext: ext, topRadius: ext.id == extensions.first?.id ? Self.corner - 6 : nil)
                    .environmentObject(browserManager)
                    .frame(width: 28, height: 28)
            }
            if !extensions.isEmpty, notesButton || showsAsk { Divider().frame(width: 18).padding(.vertical, 2) }
            if notesButton { AlborNotesButton(color: .primary, radius: Self.buttonRadius) }
            if showsAsk { ChatButton(navButtonColor: .primary, buttonRadius: Self.buttonRadius) }
        }
        .environment(\.alborIconStroke, 1.5)   // Notes' stroke, as it was on the toolbar
        .padding(6)
        .modifier(ChipGlass(shape: RoundedRectangle(cornerRadius: Self.corner, style: .continuous)))
    }

    // MARK: - Pointer

    private func start() {
        guard monitors.isEmpty else { return }
        // Presses cancel the wait; a release in the trigger starts it again (no move may follow).
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged,
                                             .leftMouseDown, .rightMouseDown, .otherMouseDown,
                                             .leftMouseUp, .rightMouseUp, .otherMouseUp]
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { event in
            Task { @MainActor in pointerMoved() }
            return event
        }) { monitors.append(local) }
        // Outside the window too, to catch the overshoot past its edge.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { _ in
            Task { @MainActor in pointerMoved() }
        }) { monitors.append(global) }
    }

    private func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        cancelDwell()
        shown = false
    }

    @MainActor
    private func pointerMoved() {
        // Owner, 18 Dec 2026: kept while one of its extensions' popups is open, so the pointer can go
        // into the popup (a window of its own) and use it.
        if shown, AlborExtensionPanel.current?.isVisible == true { return }
        let zone = pointerZone()
        if shown { return setShown(zone.trigger || zone.keepOpen) }
        guard zone.trigger, NSEvent.pressedMouseButtons == 0 else { return cancelDwell() }
        guard dwell == nil else { return }
        dwell = Task { @MainActor in
            try? await Task.sleep(for: Self.dwellTime)
            guard !Task.isCancelled else { return }
            dwell = nil
            // The pointer may have stopped or left without an event: look again.
            if NSEvent.pressedMouseButtons == 0, pointerZone().trigger { setShown(true) }
        }
    }

    private func cancelDwell() {
        dwell?.cancel()
        dwell = nil
    }

    /// Where the pointer is now: in the trigger, and/or close enough to the open chip to keep it.
    @MainActor
    private func pointerZone() -> (trigger: Bool, keepOpen: Bool) {
        guard !isEmpty, let window = NSApp.keyWindow, let bounds = window.contentView?.bounds else { return (false, false) }
        let p = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let point = CGPoint(x: p.x, y: bounds.height - p.y)
        guard point.y >= -Self.verticalSlack, point.y <= bounds.height + Self.verticalSlack,
              point.x <= bounds.width + Self.overshootSlack else { return (false, false) }
        let chip = chipRect
        // The trigger: a thin strip at the edge, level with the chip.
        let level = point.y >= chip.minY - Self.triggerMargin && point.y <= chip.maxY + Self.triggerMargin
        let trigger = level && point.x >= frame.maxX - Self.triggerWidth
        // Kept while over the chip or close round it, or above and below it as far as the trigger
        // reaches, so the way from the trigger to the chip never closes it.
        let near = chip.insetBy(dx: -Self.keepOpenMargin, dy: -Self.keepOpenMargin)
        let keepOpen = (point.x >= near.minX && point.y >= near.minY && point.y <= near.maxY)
            || (level && point.x >= chip.minX)
        return (trigger, keepOpen)
    }

    private func setShown(_ value: Bool) {
        guard value != shown else { return }
        if value { AlborCoach.shared.tried(.pillTip) }   // Albor: no side pill tip, or its tick
        withAnimation(.easeInOut(duration: 0.15)) { shown = value }
    }
}

/// The chip: one pane of Liquid Glass in a rectangle with continuous (G2) corners.
private struct ChipGlass: ViewModifier {
    let shape: RoundedRectangle

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.background { Color.clear.alborGlass(.regular, in: shape) }   // behind, as AlborTabSurface
        } else {
            content.nookFloatingSurface(in: shape)
        }
    }
}
