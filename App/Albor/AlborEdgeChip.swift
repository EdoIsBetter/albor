// Licensed under GPL-3.0. See LICENSE.
//
//  AlborEdgeChip.swift
//  Albor
//
//  Owner, 15 Dec 2026: Notes and Ask Albor left the toolbar. Moving the pointer to the page's right
//  edge floats a small chip there with the extensions, Notes and Ask Albor.

import SwiftUI
import AppKit
import NookDesign
import NookSettings
import NookWeb
import NookUI

struct AlborEdgeChip: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    @State private var shown = false
    @State private var overChip = false
    @State private var frame: CGRect = .zero
    @State private var monitor: Any?
    @State private var hideTask: Task<Void, Never>?
    @State private var showTask: Task<Void, Never>?

    /// How close to the page's right edge the pointer must be, in points: the full width low on the page,
    /// narrowing toward the top, where the way to the application menu runs (a wedge, not a wall).
    private static let triggerFull: CGFloat = 22
    private static let triggerThin: CGFloat = 3
    /// The top of the edge, in points, where it doesn't trigger at all.
    private static let deadTop: CGFloat = 40
    /// How far down the edge the width takes to grow from thin to full.
    private static let taper: CGFloat = 320

    /// The trigger's width at `depth` points below the page's top.
    static func triggerWidth(atDepth depth: CGFloat) -> CGFloat {
        guard depth > deadTop else { return 0 }
        let t = min(1, (depth - deadTop) / taper)
        return triggerThin + (triggerFull - triggerThin) * t
    }

    /// The chip is a 16 rectangle round 6 of padding, so its buttons are 10 (concentric).
    private static let corner: CGFloat = 16
    private static let buttonRadius: CGFloat = 10

    /// How long the chip stays after the pointer leaves it.
    private static let linger: Duration = .milliseconds(100)
    /// How long the pointer rests at the edge before the chip comes out, so passing by doesn't bring it.
    private static let dwell: Duration = .milliseconds(180)
    private var extensions: [InstalledExtension] {
        browserManager.extensionManager(for: windowState)?.installedExtensions.filter { $0.isEnabled } ?? []
    }

    private var showsAsk: Bool {
        (browserManager.nookSettings?.showAIAssistant ?? false) && !windowState.isSidebarAIChatVisible
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            // Never hit-tested: the page's own scroll bar lives on this edge.
            Color.clear.allowsHitTesting(false)
            if shown {
                chip
                    .padding(.trailing, NookDesign.Spacing.sm)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .animation(NookDesign.Motion.quick, value: shown)
        .onAppear(perform: start)
        .onDisappear(perform: stop)
    }

    private var chip: some View {
        VStack(spacing: NookDesign.Spacing.xs) {
            ForEach(extensions, id: \.id) { ext in
                ExtensionActionButton(ext: ext)
                    .environmentObject(browserManager)
                    .frame(width: 28, height: 28)
            }
            if !extensions.isEmpty { Divider().frame(width: 18).padding(.vertical, 2) }
            AlborNotesButton(color: .primary, radius: Self.buttonRadius)
            if showsAsk { ChatButton(navButtonColor: .primary, buttonRadius: Self.buttonRadius) }
        }
        .environment(\.alborIconStroke, 1.5)   // Notes' stroke, as it was on the toolbar
        .padding(6)
        .modifier(ChipGlass(shape: RoundedRectangle(cornerRadius: Self.corner, style: .continuous)))
        .onHover { inside in
            overChip = inside
            if inside { hideTask?.cancel() } else { scheduleHide() }
        }
    }

    // MARK: - Pointer

    private func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { event in
            Task { @MainActor in pointerMoved() }
            return event
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        hideTask?.cancel()
        showTask?.cancel()
    }

    @MainActor
    private func pointerMoved() {
        guard let window = NSApp.keyWindow else { return }
        let p = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let point = CGPoint(x: p.x, y: (window.contentView?.bounds.height ?? 0) - p.y)
        let width = Self.triggerWidth(atDepth: point.y - frame.minY)
        // Out to the window's own edge: the strip of space color beside the page counts too, which is where the
        // pointer lands when it is pushed right.
        let atEdge = width > 0 && point.x >= frame.maxX - width && point.y <= frame.maxY
        if atEdge {
            hideTask?.cancel()
            guard !shown, showTask == nil else { return }
            // Only once the pointer has rested there.
            showTask = Task { @MainActor in
                try? await Task.sleep(for: Self.dwell)
                showTask = nil
                if !Task.isCancelled { shown = true }
            }
        } else {
            showTask?.cancel()
            showTask = nil
            if shown && !overChip { scheduleHide() }
        }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: Self.linger)
            if !Task.isCancelled && !overChip { shown = false }
        }
    }
}

/// The chip: one pane of Liquid Glass in a rectangle with continuous (G2) corners.
private struct ChipGlass: ViewModifier {
    let shape: RoundedRectangle

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.nookFloatingSurface(in: shape)
        }
    }
}
