// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFocusPanels.swift
//  Albor
//
//  The focus timer outside Albor's windows:
//   - the floating timer (picture in picture): a small glass panel above every app, on every
//     desktop, that snaps to the nearest screen corner when you let go of it;
//   - the edge glow: when a phase ends, light rises from the screen's edges, breathes twice and
//     fades (the space colour when focus ends, a lighter shade of it when a break ends). Clicks pass through it. "Window" keeps it
//     to Albor's front window. Under Reduce Motion it is one slow fade.
//

import AppKit
import NookDesign
import SwiftUI

// MARK: - Floating timer

@MainActor
final class AlborFocusFloat: NSObject, NSWindowDelegate {
    static let shared = AlborFocusFloat()
    private var panel: NSPanel?
    private var snapWork: DispatchWorkItem?
    private static let size = NSSize(width: 248, height: 72)
    private static let margin: CGFloat = 16
    private static let cornerKey = "albor.focus.floatCorner"

    func update(open: Bool) {
        if open { show() } else { panel?.orderOut(nil); panel = nil }
    }

    private func show() {
        if let panel { panel.orderFrontRegardless(); return }
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isMovableByWindowBackground = true
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.delegate = self
        let host = NSHostingView(rootView: AlborFocusFloatView())
        host.frame = NSRect(origin: .zero, size: Self.size)
        p.contentView = host
        p.setFrameOrigin(origin(for: UserDefaults.standard.integer(forKey: Self.cornerKey), on: NSScreen.main))
        p.orderFrontRegardless()
        panel = p
    }

    /// Corners: 0 bottom right, 1 bottom left, 2 top right, 3 top left.
    private func origin(for corner: Int, on screen: NSScreen?) -> NSPoint {
        let f = (screen ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let right = corner % 2 == 0, top = corner >= 2
        return NSPoint(x: right ? f.maxX - Self.size.width - Self.margin : f.minX + Self.margin,
                       y: top ? f.maxY - Self.size.height - Self.margin : f.minY + Self.margin)
    }

    func windowDidMove(_ notification: Notification) {
        snapWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.snap() } }
        snapWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// After a drag, glide to the nearest corner of the screen it was dropped on.
    private func snap() {
        guard let panel, NSEvent.pressedMouseButtons == 0 else { return }
        let screen = panel.screen ?? NSScreen.main
        let f = screen?.visibleFrame ?? .zero, mid = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        let corner = (mid.x >= f.midX ? 0 : 1) + (mid.y >= f.midY ? 2 : 0)
        UserDefaults.standard.set(corner, forKey: Self.cornerKey)
        let target = origin(for: corner, on: screen)
        guard target != panel.frame.origin else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = NookDesign.Motion.isReduced ? 0 : 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrameOrigin(target)
        }
    }
}

private struct AlborFocusFloatView: View {
    @State private var hovering = false

    var body: some View {
        let focus = AlborFocus.shared
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        HStack(spacing: 12) {
            ZStack {
                AlborFocusRing(fraction: focus.isWaiting ? 1 : focus.fraction, isBreak: focus.phase.isBreak,
                               isPaused: focus.isPaused && !focus.isWaiting, lineWidth: 4)
                Image(systemName: "timer")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(focus.phase.isBreak ? AlborFocusColor.blue : AlborFocusColor.coral)
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(focus.phase.isBreak ? focus.phaseTitle : "Focus · \(focus.session) of \(AlborFocus.sessionsPerSet)")
                    .font(NookDesign.Font.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(focus.timeLabel)
                    .font(.system(size: 28, weight: .light, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(countsDown: true))
            }
            Spacer(minLength: 0)
            Button { focus.toggle() } label: {
                Image(systemName: focus.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(focus.isPaused ? "Resume" : "Pause")
        }
        .padding(.leading, 12)
        .padding(.trailing, 12)
        .frame(width: 248, height: 72)
        .background { AlborFloatSurface(shape: shape) }
        .overlay(alignment: .topLeading) {
            if hovering {
                Button { focus.isFloating = false } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(.regularMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(NookDesign.Surface.hairline))
                }
                .buttonStyle(.plain)
                .padding(6)
                .help("Close")
                .transition(.opacity)
            }
        }
        .onHover { h in withAnimation(NookDesign.Motion.quick) { hovering = h } }
        .environment(\.colorScheme, .dark)
    }
}

/// Liquid Glass on macOS 26, a dark material before it.
private struct AlborFloatSurface: View {
    let shape: RoundedRectangle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if #available(macOS 26.0, *), !reduceTransparency {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(.ultraThickMaterial).overlay(shape.strokeBorder(NookDesign.Surface.glassEdge))
        }
    }
}

// MARK: - Edge glow

@MainActor
enum AlborEdgeGlow {
    private static var windows: [NSWindow] = []
    static let duration: TimeInterval = 4.4

    static func flash(breakOver: Bool, mode: AlborFocusGlowMode) {
        windows.forEach { $0.orderOut(nil) }
        windows = []
        let frames: [NSRect]
        switch mode {
        case .off: return
        case .screen: frames = NSScreen.screens.map(\.frame)
        case .window:
            guard let w = NSApp.windows.first(where: { $0.isVisible && $0.isMainWindow }) ?? NSApp.mainWindow else { return }
            frames = [w.frame]
        }
        let color = breakOver ? AlborFocusColor.blue : AlborFocusColor.coral
        let accent = breakOver ? AlborAccent.lighter(color, by: 0.3) : AlborFocusColor.gold
        for frame in frames {
            let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.ignoresMouseEvents = true
            w.backgroundColor = .clear
            w.isOpaque = false
            w.hasShadow = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: AlborEdgeGlowView(color: color, accent: accent, rounded: mode == .window))
            w.setFrame(frame, display: false)
            w.orderFrontRegardless()
            windows.append(w)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.2) {
            MainActor.assumeIsolated {
                windows.forEach { $0.orderOut(nil) }
                windows = []
            }
        }
    }
}

/// Two breaths of 1.6 s, then a 1.2 s fade. Under Reduce Motion: one slow fade in and out.
private struct AlborEdgeGlowView: View {
    let color: Color
    let accent: Color
    let rounded: Bool
    @State private var level: Double = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: rounded ? 12 : 0, style: .continuous)
        ZStack {
            shape.strokeBorder(color.opacity(0.22), lineWidth: 120).blur(radius: 60)
            shape.strokeBorder(color.opacity(0.55), lineWidth: 36).blur(radius: 24)
            shape.strokeBorder(accent.opacity(0.6), lineWidth: 3).blur(radius: 1.5)
        }
        .opacity(level)
        .ignoresSafeArea()
        .task { await run() }
    }

    private func run() async {
        if NookDesign.Motion.isReduced {
            withAnimation(.easeInOut(duration: 1.4)) { level = 0.8 }
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.easeInOut(duration: 1.4)) { level = 0 }
            return
        }
        for _ in 0..<2 {
            withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.72)) { level = 1 }
            try? await Task.sleep(for: .seconds(0.72))
            withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.88)) { level = 0.15 }
            try? await Task.sleep(for: .seconds(0.88))
        }
        withAnimation(.easeOut(duration: 1.2)) { level = 0 }
    }
}
