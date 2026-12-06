// Licensed under GPL-3.0. See LICENSE.
//
//  AlborHelp.swift
//  Albor
//
//  Tooltips (owner, 5–6 Dec 2026): Dia-style labels under the control after a short hover,
//  "Site menu", plus the shortcut from the person's own settings ("Go back  ⌘["). System `.help`
//  tooltips didn't show in the toolbar, so these draw in a small child window of their own: no
//  clip shape, card or web view can cut them off.
//
//  Timing: 0.8 s the first time; while one was just shown, the next appears at once (as macOS
//  and Dia do). A click, or the pointer leaving, hides it.
//

import AppKit
import SwiftUI
import NookDesign

extension View {
    /// A tooltip under this view, plus the shortcut when `action` has an enabled one.
    func alborHelp(_ text: String, _ action: ShortcutAction? = nil) -> some View {
        modifier(AlborHelp(text: text, action: action))
    }
}

private struct AlborHelp: ViewModifier {
    let text: String
    let action: ShortcutAction?
    @Environment(KeyboardShortcutManager.self) private var shortcuts: KeyboardShortcutManager?
    @State private var anchor = AlborTooltipAnchor.Box()

    func body(content: Content) -> some View {
        let keys = action.flatMap { shortcuts?.shortcut(for: $0)?.keyCombination.displayString }
        content
            .background(AlborTooltipAnchor(box: anchor))
            .onHover { hovering in
                if hovering { AlborTooltip.shared.request(text, keys: keys, from: anchor) }
                else { AlborTooltip.shared.leave(anchor) }
            }
            .onDisappear { AlborTooltip.shared.leave(anchor) }
            #if DEBUG
            // `scripts/albor/cmd tooltip:<text>` shows the tooltip whose text matches.
            .onReceive(NotificationCenter.default.publisher(for: .alborDebugTooltip)) { note in
                if (note.object as? String) == text { AlborTooltip.shared.request(text, keys: keys, from: anchor) }
            }
            #endif
            .accessibilityHint(text)
    }
}

/// Gives the tooltip the AppKit view under the control, to find its window and screen frame.
private struct AlborTooltipAnchor: NSViewRepresentable {
    final class Box { weak var view: NSView? }
    let box: Box

    func makeNSView(context: Context) -> NSView {
        let view = PassThroughView()
        box.view = view
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) { box.view = nsView }

    private final class PassThroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

#if DEBUG
extension Notification.Name {
    static let alborDebugTooltip = Notification.Name("alborDebugTooltip")
}
#endif

// MARK: - Controller

@MainActor
private final class AlborTooltip {
    static let shared = AlborTooltip()

    private var panel: NSPanel?
    private var host: NSHostingView<AlborTooltipLabel>?
    private weak var current: AlborTooltipAnchor.Box?
    private var pending: DispatchWorkItem?
    private var lastHidden = Date.distantPast
    private var clickMonitor: Any?

    /// Owner, 6 Dec 2026: 0.5 s felt too quick; guides say 0.3–0.5 s, macOS about 1 s.
    private let delay: TimeInterval = 0.8
    private let warm: TimeInterval = 0.8
    private let gap: CGFloat = NookDesign.Spacing.sm   // 6 below the control

    func request(_ text: String, keys: String?, from box: AlborTooltipAnchor.Box) {
        pending?.cancel()
        let wasShowing = panel?.isVisible == true
        current = box
        let show = DispatchWorkItem { [weak self, weak box] in
            guard let self, let box, self.current === box else { return }
            self.show(text, keys: keys, at: box)
        }
        pending = show
        let warmNow = wasShowing || Date().timeIntervalSince(lastHidden) < warm
        DispatchQueue.main.asyncAfter(deadline: .now() + (warmNow ? 0 : delay), execute: show)
    }

    func leave(_ box: AlborTooltipAnchor.Box) {
        guard current === box else { return }
        hide()
    }

    private func hide() {
        pending?.cancel()
        current = nil
        if panel?.isVisible == true { lastHidden = Date() }
        panel?.parent?.removeChildWindow(panel!)
        panel?.orderOut(nil)
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    private func show(_ text: String, keys: String?, at box: AlborTooltipAnchor.Box) {
        guard let view = box.view, let window = view.window, window.isVisible else { return }
        let label = AlborTooltipLabel(text: text, keys: keys)
        let panel = self.panel ?? makePanel()
        if let host { host.rootView = label } else {
            let host = NSHostingView(rootView: label)
            panel.contentView = host
            self.host = host
        }
        guard let host else { return }
        let size = host.fittingSize
        let anchor = window.convertToScreen(view.convert(view.bounds, to: nil))
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? .infinite
        let inset = AlborTooltipLabel.shadowRoom   // the panel is larger than the label by this
        var origin = NSPoint(x: anchor.midX - size.width / 2, y: anchor.minY - gap - size.height + inset)
        if origin.y < screen.minY { origin.y = anchor.maxY + gap - inset }   // no room below: above
        origin.x = min(max(origin.x, screen.minX + 4), screen.maxX - size.width - 4)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.invalidateShadow()   // the shadow follows the label's rounded shape

        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        panel.appearance = window.effectiveAppearance
        let appearing = !panel.isVisible
        if appearing { panel.alphaValue = 0 }
        panel.orderFront(nil)
        if appearing {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        if clickMonitor == nil {
            clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { [weak self] event in
                self?.hide()
                return event
            }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true   // the system's window shadow, as menus and native tooltips have
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        self.panel = panel
        return panel
    }
}

// MARK: - Look

/// Dia's tooltip: a small rounded label, body text, the shortcut quieter beside it.
private struct AlborTooltipLabel: View {
    let text: String
    let keys: String?
    static let shadowRoom: CGFloat = 0

    var body: some View {
        let shape = NookDesign.Radius.shape(8)
        HStack(spacing: NookDesign.Spacing.sm) {
            Text(text)
                .foregroundStyle(Color.primary)
            if let keys, !keys.isEmpty {
                Text(keys)
                    .foregroundStyle(Color.primary.opacity(0.6))
            }
        }
        .font(NookDesign.Font.secondary)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, NookDesign.Spacing.md)
        .frame(height: 26)
        // The floating surface's own shadow (radius 32) was cut off by this small window and
        // showed as a grey box; the window's shadow draws outside it instead.
        .clipShape(shape)
        .background(Material.thickMaterial, in: shape)
        .overlay(shape.strokeBorder(NookDesign.Surface.glassEdge, lineWidth: NookDesign.Size.hairlineWidth))
    }
}
