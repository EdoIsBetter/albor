// Licensed under GPL-3.0. See LICENSE.
//
//  ForceArrowCursorView.swift
//  Nook
//
//  Created by Jonathan Caudill on 2025-09-15.
//

import AppKit
import SwiftUI

private final class ForceArrowCursorNSView: NSView {
    private var trackingArea: NSTrackingArea?
    /// Albor: a strip along one side left alone, where a resize grip sets its own cursor. This view's tracking
    /// area ignores what is stacked above it, so without the hole it took the cursor back on every move.
    var freeEdge: HorizontalEdge? { didSet { window?.invalidateCursorRects(for: self) } }
    var freeWidth: CGFloat = 0

    private var arrowRect: NSRect {
        guard let freeEdge, freeWidth > 0 else { return bounds }
        var rect = bounds
        rect.size.width = max(0, rect.width - freeWidth)
        if freeEdge == .leading { rect.origin.x += freeWidth }
        return rect
    }

    private func setArrow(for event: NSEvent) {
        if arrowRect.contains(convert(event.locationInWindow, from: nil)) { NSCursor.arrow.set() }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let options: NSTrackingArea.Options = [
            .activeAlways,
            .mouseEnteredAndExited,
            .mouseMoved,
            .inVisibleRect
        ]
        trackingArea = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(trackingArea!)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(arrowRect, cursor: .arrow)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        setArrow(for: event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        setArrow(for: event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        // Do not change cursor here; let underlying views manage it.
    }
}

struct ForceArrowCursorView: NSViewRepresentable {
    var freeEdge: HorizontalEdge? = nil
    var freeWidth: CGFloat = 0

    func makeNSView(context: Context) -> NSView {
        let v = ForceArrowCursorNSView(frame: .zero)
        v.freeEdge = freeEdge
        v.freeWidth = freeWidth
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.clear.cgColor
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? ForceArrowCursorNSView else { return }
        view.freeWidth = freeWidth
        view.freeEdge = freeEdge
    }
}

extension View {
    /// Ensures the arrow cursor while hovering this view's visual bounds without affecting hit testing.
    /// `except` leaves a strip of that width on one side to whatever sets its own cursor there.
    func alwaysArrowCursor(except edge: HorizontalEdge? = nil, width: CGFloat = 0) -> some View {
        self.overlay(ForceArrowCursorView(freeEdge: edge, freeWidth: width).allowsHitTesting(false))
    }
}
