// Licensed under GPL-3.0. See LICENSE.
//
//  HoverSidebarManager.swift
//  Nook
//
//  Created by Jonathan Caudill on 2025-09-13.
//

import SwiftUI
import AppKit
import NookDesign
import NookSettings
import NookWeb

/// Manages reveal/hide of the overlay sidebar when the real sidebar is collapsed.
/// Uses a global mouse-move monitor to handle edge hover, including slight overshoot
/// beyond the window's left boundary.
final class HoverSidebarManager: ObservableObject {
    // MARK: - Published State
    @Published var isOverlayVisible: Bool = false

    // MARK: - Configuration
    /// Width inside the window that triggers reveal when hovered.
    var triggerWidth: CGFloat = 6
    /// Horizontal slack to the left of the window to catch slight overshoot.
    var overshootSlack: CGFloat = 12
    /// Extra horizontal margin past the overlay to keep it open while interacting.
    var keepOpenHysteresis: CGFloat = 52
    /// Vertical slack to allow small overshoot above/below the window frame.
    var verticalSlack: CGFloat = 24

    // MARK: - Dependencies
    weak var browserManager: BrowserManager?
    weak var windowRegistry: WindowRegistry?
    weak var nookSettings: NookSettingsService?

    // MARK: - Monitors
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var isActive: Bool = false
    private var cardObserver: NSObjectProtocol?
    private var addressEditingWindows = Set<UUID>()

    func setAddressEditing(_ editing: Bool, in windowID: UUID) {
        if editing { addressEditingWindows.insert(windowID) }
        else {
            addressEditingWindows.remove(windowID)
            if isActive { scheduleHandleMouseMovement() }
        }
    }

    private var siteSettingsWindows = Set<UUID>()

    /// Keeps the overlay (and the URL bar's Site Settings popover and alert) up while open.
    func setSiteSettingsOpen(_ open: Bool, in windowID: UUID) {
        if open { siteSettingsWindows.insert(windowID) }
        else {
            siteSettingsWindows.remove(windowID)
            if isActive { scheduleHandleMouseMovement() }
        }
    }

    /// Albor: the cards close themselves shortly after the pointer leaves both them and their row.
    @MainActor
    private func holdsHoverCard(in windowID: UUID) -> Bool {
        guard !NookDragSessionManager.shared.isDragging else { return false }
        return AlborTabCard.shared.windowID == windowID || FavoritePreview.shared.windowID == windowID
    }

    // MARK: - Lifecycle
    func attach(browserManager: BrowserManager) {
        self.browserManager = browserManager
    }

    func start() {
        guard !isActive else { return }
        isActive = true

        // Local monitor for responsive updates while the app is active
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] event in
            self?.scheduleHandleMouseMovement()
            return event
        }

        // Albor: a card that closes under a still pointer moves no mouse, so look again then.
        cardObserver = NotificationCenter.default.addObserver(forName: .alborHoverCardClosed, object: nil, queue: .main) { [weak self] _ in
            self?.scheduleHandleMouseMovement()
        }

        // Global monitor to detect near-edge hovers even when cursor overshoots beyond window bounds
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] _ in
            self?.scheduleHandleMouseMovement()
        }
    }

    func stop() {
        isActive = false
        if let token = cardObserver { NotificationCenter.default.removeObserver(token); cardObserver = nil }
        if let token = localMonitor { NSEvent.removeMonitor(token); localMonitor = nil }
        if let token = globalMonitor { NSEvent.removeMonitor(token); globalMonitor = nil }
        DispatchQueue.main.async { [weak self] in self?.isOverlayVisible = false }
    }

    deinit { stop() }

    // MARK: - Mouse Logic
    private func scheduleHandleMouseMovement() {
        // Ensure main-actor work since we touch NSApp/window and main-actor BrowserManager
        DispatchQueue.main.async { [weak self] in
            self?.handleMouseMovementOnMain()
        }
    }

    @MainActor
    private func handleMouseMovementOnMain() {
        guard browserManager != nil,
              let registry = windowRegistry,
              let activeState = registry.activeWindow else { return }

        // Albor: with tabs across the top it is the row that hides, and the top edge that brings it out.
        if AlborTabLayout.isTop { return handleTopRow(activeState) }

        // Never show overlay while the real sidebar is visible
        if activeState.isSidebarVisible {
            if isOverlayVisible {
                isOverlayVisible = false
            }
            return
        }

        guard let window = NSApp.keyWindow else {
            if isOverlayVisible {
                isOverlayVisible = false
            }
            return
        }

        // The expanded address panel extends beyond the sidebar. Keep its host alive
        // until the editor dismisses through Escape, navigation, or an outside click.
        if isOverlayVisible, addressEditingWindows.contains(activeState.id) || siteSettingsWindows.contains(activeState.id) { return }
        // Albor: nor while the card beside a tab or favourite is up: it reaches past the keep-open zone,
        // and hiding the sidebar takes the card's row, and so the card, away from under the pointer.
        if isOverlayVisible, holdsHoverCard(in: activeState.id) { return }

        // Mouse and window frames are in screen coordinates
        let mouse = NSEvent.mouseLocation
        let frame = window.frame

        // Allow slight vertical overshoot
        let verticalOK = mouse.y >= frame.minY - verticalSlack && mouse.y <= frame.maxY + verticalSlack
        if !verticalOK {
            if isOverlayVisible {
                isOverlayVisible = false
            }
            return
        }

        // Use saved width when sidebar is collapsed to size the overlay and sticky zone
        let overlayWidth = max(activeState.sidebarWidth, activeState.savedSidebarWidth)

        // Edge zone calculation
        var inTriggerZone = false
        var inKeepOpenZone = false
        var inSidebarContentZone = false

        // Right Side Calculations (if flag is true)
        if nookSettings?.sidebarPosition == .left {
            inTriggerZone = (mouse.x >= frame.minX - overshootSlack) && (mouse.x <= frame.minX + triggerWidth)
            // Keep-open zone: extends past the sidebar to allow moving cursor slightly into browser page
            inKeepOpenZone = (mouse.x >= frame.minX) && (mouse.x <= frame.minX + overlayWidth + keepOpenHysteresis)
            // Sidebar content zone: cursor is actually over the sidebar itself
            inSidebarContentZone = (mouse.x >= frame.minX) && (mouse.x <= frame.minX + overlayWidth)
        } else {
            let rightEdge = frame.maxX
            inTriggerZone = (mouse.x >= rightEdge - triggerWidth - overshootSlack) && (mouse.x <= rightEdge + overshootSlack)
            // Keep-open zone: extends past the sidebar to allow moving cursor slightly into browser page
            inKeepOpenZone = (mouse.x >= rightEdge - overlayWidth - keepOpenHysteresis) && (mouse.x <= rightEdge)
            // Sidebar content zone: cursor is actually over the sidebar itself
            inSidebarContentZone = (mouse.x >= rightEdge - overlayWidth) && (mouse.x <= rightEdge)
        }
        
        // Show sidebar if: in trigger zone, OR (sidebar visible AND (in keep-open zone OR over sidebar content))
        let shouldShow = inTriggerZone || (isOverlayVisible && (inKeepOpenZone || inSidebarContentZone))
        if shouldShow != isOverlayVisible {
            withAnimation(NookDesign.Motion.standard) {
                isOverlayVisible = shouldShow
            }
        }
    }

    /// Albor: the sidebar's rules turned a quarter: out from the window's top edge, and in again once
    /// the pointer is well below the card.
    @MainActor
    private func handleTopRow(_ state: BrowserWindowState) {
        let ui = AlborWindowUI.of(state.id)
        if isOverlayVisible, ui.rowHidden {
            // An open panel or a dragged tab belongs to the card.
            if ui.rowHeldOpen || NookDragSessionManager.shared.isDragging || holdsHoverCard(in: state.id) { return }
        }
        let place = ui.rowHidden ? rowPointer(state) : .away
        if isOverlayVisible {
            guard place == .away else { return }
            rowOpening?.cancel()
            rowOpening = nil
            withAnimation(NookDesign.Motion.standard) { isOverlayVisible = false }
        } else if place != .edge || NSEvent.pressedMouseButtons != 0 {
            rowOpening?.cancel()
            rowOpening = nil
        } else if rowOpening == nil {
            // A short rest, so passing through on the way to a menu doesn't bring it out.
            let opening = DispatchWorkItem { [weak self, weak state] in
                guard let self, let state else { return }
                self.rowOpening = nil
                guard AlborWindowUI.of(state.id).rowHidden, self.rowPointer(state) == .edge else { return }
                withAnimation(NookDesign.Motion.standard) { self.isOverlayVisible = true }
            }
            rowOpening = opening
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.rowRest, execute: opening)
        }
    }

    private enum RowPointer { case edge, near, away }

    /// Where the pointer is for the hidden row: at the window's top edge, near its card, or elsewhere.
    @MainActor
    private func rowPointer(_ state: BrowserWindowState) -> RowPointer {
        guard let window = NSApp.keyWindow, window === state.window else { return .away }
        let mouse = NSEvent.mouseLocation
        let frame = window.frame
        guard mouse.x >= frame.minX, mouse.x <= frame.maxX else { return .away }
        // Nothing stops the pointer at the window's top, as the screen's side does for the sidebar: it
        // slips on into the menu bar (owner, 23 Dec 2026). So when that is what lies above, it counts too.
        var above = overshootSlack
        if let screen = window.screen, frame.maxY >= screen.visibleFrame.maxY - 1 { above = max(above, screen.frame.maxY - frame.maxY) }
        let below = frame.maxY - mouse.y
        if below >= -above - 1, below <= Self.rowEdge { return .edge }
        let end = NookDesign.Chrome.pageInset + AlborTopTabsMetrics.cardHeight + Self.rowKeepOpen
            + AlborLayout.menuBarDrop(in: window)
        return below > 0 && below <= end ? .near : .away
    }

    private var rowOpening: DispatchWorkItem?
    /// Down to where the toolbar's controls start: the window gap (6) and the bar's padding (4).
    private static let rowEdge: CGFloat = NookDesign.Chrome.pageInset + TopBarMetrics.verticalPadding
    private static let rowRest: TimeInterval = 0.1
    /// How far below the row's card the pointer may stray.
    private static let rowKeepOpen: CGFloat = 24
}
