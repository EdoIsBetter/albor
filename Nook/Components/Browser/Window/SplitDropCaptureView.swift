// Licensed under GPL-3.0. See LICENSE.
import AppKit
import NookTabsCore

/// Over the page and its toolbar: takes tabs dragged there for split view (AlborSplitRoom). It never
/// moves as the page makes way, and passes every click through.
final class SplitDropCaptureView: NSView {
    weak var browserManager: BrowserManager?
    var windowId: UUID?
    /// How far inside it the pages lie, in a coloured split.
    var inset: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Tab drags only; page text drags must fall through to the web view
        registerForDraggedTypes([.nookTabItem])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var acceptsFirstResponder: Bool { false }

    // MARK: - Dragging

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }

    /// What the source allows inside Albor; nothing for a tab that can't join, such as the page itself.
    private func update(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let splits = browserManager?.splitManager, let window, let windowId, let id = item(sender),
              splits.canJoin(id, in: windowId) else { return [] }
        let x = convert(sender.draggingLocation, from: nil).x
        splits.keepRoom(for: id, at: x, of: bounds.width, inset: inset, in: windowId)
        return window.isVisible ? .move : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { leave() }

    // Every drag ends here, including rejected drops.
    override func draggingEnded(_ sender: NSDraggingInfo) { leave() }

    private func leave() {
        if let windowId { browserManager?.splitManager.closeRoom(in: windowId) }
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let splits = browserManager?.splitManager, let windowId, let id = item(sender), splits.canJoin(id, in: windowId) else {
            leave()
            return false
        }
        let at = sender.draggingLocation
        let point = window?.contentView.map { CGPoint(x: at.x, y: $0.bounds.height - at.y) }
        splits.fillRoom(with: id, at: convert(at, from: nil).x, of: bounds.width, from: point, in: windowId)
        // Cancel any in-progress sidebar/tab drag to prevent unintended reorder/removal
        DispatchQueue.main.async { NookDragSessionManager.shared.cancelDrag() }
        return true
    }

    private func item(_ sender: NSDraggingInfo) -> UUID? { NookDragItem.fromPasteboard(sender.draggingPasteboard)?.tabId }
}
