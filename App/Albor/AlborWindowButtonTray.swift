// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWindowButtonTray.swift
//  Albor
//
//  The window buttons in their well, as in the EBrowse wireframe: lights at (20, 20), a 76 × 30
//  capsule tray at (12, 12), 8 clear on every side. While the auto-hide card is out the tray sits
//  inside it, 8 from the card's corner, so tray and lights move 8 in. See spacing plan §3–4.
//
//  Moving the lights: the method Electron (`trafficLightPosition`) and Tauri use. The standard
//  buttons stay in AppKit's own title bar view (never reparented: that froze EBrowse's window);
//  only their frames are shifted, and shifted again whenever AppKit lays them out (resize, key
//  change, toolbar layout). In full screen AppKit moves the real buttons into its own hover
//  band, so the tray draws its own (EBrowse's original plan): close, a disabled minimise, and
//  green to leave full screen.
//

import AppKit
import SwiftUI
import NookDesign
import NookWeb
import NookUI
import NookSettings

enum AlborTray {
    static let origin: CGFloat = 12   // the window gap before plan §9; the tray keeps it
    static let clearance: CGFloat = 8
    static let light: CGFloat = 14
    static let width: CGFloat = 76
    static let height: CGFloat = light + clearance * 2         // 30
    /// The tray's left edge: the window gap, plus the card inset while the auto-hide card is out.
    static func trayOrigin(inCard: Bool, onBar: Bool = false) -> CGFloat {
        // On the toolbar it measures from the bar's own edge (the window gap, 6 since plan §9), so
        // its room on the left matches above and below: 6 + 7 = 13, and 8 clear of the nav well.
        if onBar { return AlborLayout.toolbarTop + barInset }
        // In the auto-hide card: 8 inside its corner. The card sits the window gap (6) from the edge.
        return inCard ? NookDesign.Chrome.pageInset + clearance : origin   // 12, or 14 in the card
    }
    /// On the toolbar the well keeps the same room on its left as above and below it (44 − 30) / 2 = 7.
    static let barInset: CGFloat = (TopBarMetrics.height - height) / 2
    /// The tray's top: centred on the toolbar (6 + (44 − 30) / 2 = 13), or 8 inside the
    /// auto-hide card's corner (20), concentric with it.
    static func trayTop(inCard: Bool) -> CGFloat {
        inCard ? NookDesign.Chrome.pageInset + clearance : AlborLayout.toolbarTop + (TopBarMetrics.height - height) / 2
    }
    /// Albor (owner, 12 Dec 2026, after Dia): in the sidebar the lights sit 18 from the left. Their
    /// top is 19, so their centre (26) meets the toolbar's (6 + 40 / 2) on one line, as in Dia and Zen.
    static let sidebarLights: CGFloat = 19   // top; centre 26 = the toolbar's
    static let sidebarLightsLeading: CGFloat = 18   // Dia: 18, measured (Zen's 11 before)
    /// The close button's corner: 8 inside the tray, or `sidebarLights` in the sidebar.
    static func lightsOrigin(inCard: Bool, onBar: Bool = false) -> CGFloat {
        if !inCard && !onBar { return sidebarLightsLeading }
        return trayOrigin(inCard: inCard, onBar: onBar) + clearance
    }
    static func lightsTop(inCard: Bool, onBar: Bool = false) -> CGFloat {
        if !inCard && !onBar { return sidebarLights }
        return trayTop(inCard: inCard) + clearance       // 21 on the bar, 22 in the card
    }
}

extension EnvironmentValues {
    /// True for the sidebar inside the auto-hide card, so it can lay out from the card's edges.
    @Entry var alborFloatingSidebar = false
}

/// The tray, drawn once per window at window level so it never moves with a card or a swipe.
struct AlborWindowButtonTray: View {
    let visible: Bool
    /// The auto-hide card is out: the tray and lights sit inside it.
    let inCard: Bool
    /// Albor: the well sits on the toolbar (sidebar closed, or tabs across the top).
    var onBar = false
    /// The sidebar toggle beside the lights (sidebar docked open), as Zen has it.
    var sidebarButton = false
    /// Full screen: Albor's own buttons do the job, so AppKit's title bar stays away (see `hidesBand`).
    var ownsTop = false
    /// Edge to edge the toolbar's line is higher (`AlborLayout.lineLift`). Not in the card.
    var lift: CGFloat = 0
    var toggleSidebar: () -> Void = {}
    @AppStorage(AlborPrefs.Key.showSidebarButton) private var showSidebarButton = true
    @State private var fullScreen = false
    @State private var fullScreenHover = false

    @Environment(BrowserWindowState.self) private var windowState
    private var rise: CGFloat { inCard ? 0 : lift }

    var body: some View {
        // Albor (owner, 12 Dec 2026, after Zen): the lights are Apple's own buttons hosted here
        // (as in full screen), not the window's moved ones: moved buttons kept AppKit's old hover
        // place, so their symbols never showed and they flashed the inactive grey. At rest they
        // are plain dots; over them, the real colours and symbols.
        ZStack(alignment: .topLeading) {
            AlborWell(shape: Capsule(style: .continuous))
                .opacity(onBar ? 1 : 0)
                .allowsHitTesting(false)
                .frame(width: AlborTray.width, height: AlborTray.height)
                .padding(.leading, AlborTray.trayOrigin(inCard: inCard, onBar: onBar))
                .padding(.top, AlborTray.trayTop(inCard: inCard) - rise)
            Group {
                if fullScreen {
                    // The same dots at rest, and Apple's buttons under the pointer.
                    ZStack {
                        AlborQuietLights(hovering: fullScreenHover)
                        AlborFullScreenLights(window: windowState.window, hovering: $fullScreenHover)
                    }
                    .onDisappear { fullScreenHover = false }
                } else {
                    AlborQuietLights(hovering: AlborWindowUI.of(windowState.id).lightsHover)
                }
            }
                .frame(width: 23 * 2 + AlborTray.light, height: AlborTray.light)
                .padding(.leading, AlborTray.lightsOrigin(inCard: inCard, onBar: onBar))
                .padding(.top, AlborTray.lightsTop(inCard: inCard, onBar: onBar) - rise)
            if sidebarButton && showSidebarButton {
                // Dia: the glyph starts 20 after the last light, centred on the lights' line.
                // The 28 pt button puts its 16 pt glyph 6 in from its edge.
                Button(action: toggleSidebar) {
                    Label { Text("Hide Sidebar") } icon: { AlborIcon(.sidebar).alborSpot("sidebar-button") }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(NookIconButtonStyleAlbor())
                .foregroundStyle(.secondary)
                .alborHelp("Hide sidebar", .toggleSidebar)
                .padding(.leading, AlborTray.sidebarLightsLeading + 23 * 2 + AlborTray.light + 20 - 6)
                .padding(.top, AlborTray.sidebarLights + AlborTray.light / 2 - 14 - rise)
            }
        }
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(visible)
        .background(AlborWindowButtons(windowID: windowState.id, fullScreen: $fullScreen,
                                       origin: CGPoint(x: AlborTray.lightsOrigin(inCard: inCard, onBar: onBar),
                                                       y: AlborTray.lightsTop(inCard: inCard, onBar: onBar) - rise),
                                       active: visible, ownsTop: ownsTop || visible))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Zen's resting look: three plain dots where the lights are (drawn under the real buttons,
/// which Electron's proxy keeps hidden until the pointer is over them).
struct AlborQuietLights: View {
    let hovering: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 23 - AlborTray.light) {
            ForEach(0..<3, id: \.self) { _ in
                Circle().fill(Color.primary.opacity(scheme == .dark ? 0.15 : 0.10))   // Zen: 15% / 8–10%
                    .frame(width: AlborTray.light, height: AlborTray.light)
            }
        }
        .opacity(hovering ? 0 : 1)
        .allowsHitTesting(false)
    }
}

/// Places the window's own buttons and shows them only on hover, through `AlborWindowButtonsProxy`
/// (Electron's), and reports full screen.
struct AlborWindowButtons: NSViewRepresentable {
    var windowID: UUID?
    @Binding var fullScreen: Bool
    /// Where the lights' circles go: left and top, from the window's corner.
    var origin: CGPoint
    /// Albor: the lights belong on screen here. When not (sidebar closed, its card away), the
    /// window's buttons stay hidden and hovering their old place shows nothing.
    var active: Bool
    var ownsTop: Bool

    func makeNSView(context: Context) -> AlborWindowButtonsView {
        let view = AlborWindowButtonsView()
        view.onFullScreen = { value in DispatchQueue.main.async {
            fullScreen = value
            if let id = windowID { AlborWindowUI.of(id).fullScreen = value }
        } }
        view.onHover = { value in
            if let id = windowID { AlborWindowUI.of(id).lightsHover = value }
        }
        return view
    }

    func updateNSView(_ view: AlborWindowButtonsView, context: Context) {
        view.circleOrigin = origin
        view.active = active
        view.ownsTop = ownsTop
    }
}

final class AlborWindowButtonsView: NSView {
    var onFullScreen: (Bool) -> Void = { _ in }
    var onHover: (Bool) -> Void = { _ in }
    var circleOrigin: CGPoint = .zero {
        didSet { if circleOrigin != oldValue { proxy?.setCircleOrigin(circleOrigin) } }
    }
    var active = true {
        didSet { if active != oldValue { proxy?.setSuppressed(!active) } }
    }
    var ownsTop = false {
        didSet { if ownsTop != oldValue { proxy?.setHidesBand(ownsTop) } }
    }
    private var proxy: AlborWindowButtonsProxy?
    private var observers: [any NSObjectProtocol] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        proxy?.detach()
        proxy = nil
        guard let window else { return }
        let proxy = AlborWindowButtonsProxy(window: window)
        proxy.onHover = { [weak self] in self?.onHover($0) }
        proxy.setCircleOrigin(circleOrigin)
        proxy.setShowOnHover(true)
        proxy.setSuppressed(!active)
        proxy.setHidesBand(ownsTop)
        self.proxy = proxy
        let center = NotificationCenter.default
        // Electron redraws when AppKit may have laid the title bar out again.
        let redraw: (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.proxy?.redraw() } }
        for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                     NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didExitFullScreenNotification] {
            observers.append(center.addObserver(forName: name, object: window, queue: .main, using: redraw))
        }
        observers.append(center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onFullScreen(true)
                self?.proxy?.updateButtonsVisibility()
            }
        })
        observers.append(center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.proxy?.restoreBand()   // the buttons travel back in it
                self?.onFullScreen(false)
            }
        })
        // AppKit makes the band during the entry, and may remake it: seen each time it comes or goes.
        observers.append(center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.proxy?.updateBand() }
        })
        observers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.proxy?.updateBand() }
        })
        observers.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.proxy?.updateButtonsVisibility() }
        })
        onFullScreen(window.styleMask.contains(.fullScreen))
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - Electron's window buttons proxy, ported
//
// A Swift port of Electron's `WindowButtonsProxy` and `ButtonsAreaHoverView`
// (shell/browser/ui/cocoa/window_buttons_proxy.mm, main branch, 12 Dec 2026).
// Copyright (c) 2021 Microsoft, Inc. Licensed under the MIT license:
//   Permission is hereby granted, free of charge, to any person obtaining a copy of this software
//   and associated documentation files (the "Software"), to deal in the Software without
//   restriction, including without limitation the rights to use, copy, modify, merge, publish,
//   distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the
//   Software is furnished to do so, subject to the following conditions: The above copyright
//   notice and this permission notice shall be included in all copies or substantial portions of
//   the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//   IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A
//   PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
//   LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
//   OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
//   DEALINGS IN THE SOFTWARE.
// Albor's changes: left-to-right only; the margin is given as where the circles should sit
// (Zen's 11 / 14 in the sidebar); the hover state is reported so Zen's dots can hide.

/// A helper view that floats above the window buttons.
final class AlborButtonsAreaHoverView: NSView {
    weak var proxy: AlborWindowButtonsProxy?

    // Ignore all mouse events.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        proxy?.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { proxy?.mouseEntered() }
    override func mouseExited(with event: NSEvent) { proxy?.mouseExited() }
}

/// Manipulating the window buttons.
@MainActor
final class AlborWindowButtonsProxy {
    private weak var window: NSWindow?
    /// Current left-top margin of the buttons' frames.
    private var margin: CGPoint = .zero
    private var showOnHover = false
    /// Albor: the lights aren't meant to be on screen at all right now.
    private var suppressed = false
    private var mouseInside = false
    private var trackingArea: NSTrackingArea?
    private var hoverView: AlborButtonsAreaHoverView?
    var onHover: (Bool) -> Void = { _ in }

    init(window: NSWindow) {
        self.window = window
    }

    func detach() {
        restoreBand()
        hoverView?.removeFromSuperview()
        hoverView = nil
        for button in buttons { button?.isHidden = false }
    }

    /// In full screen AppKit moves the title bar to a window of its own, which slides down with the menu bar:
    /// an empty band with a second set of buttons, over the top 32 pt of Albor's tabs or toolbar (measured
    /// 23 Dec 2026). While Albor shows its own buttons there, the band is left empty and lets clicks through.
    private var hidesBand = false
    private var leaving = false
    private weak var hiddenBand: NSWindow?

    func setHidesBand(_ yes: Bool) {
        hidesBand = yes
        updateBand()
    }

    func updateBand() {
        guard let window, window.styleMask.contains(.fullScreen) else { leaving = false; return }
        guard !leaving, let band = leftButton?.window, band !== window else { return }
        if hidesBand {
            hiddenBand = band
            band.contentView?.superview?.isHidden = true
            band.isOpaque = false
            band.backgroundColor = .clear
            band.hasShadow = false
            band.ignoresMouseEvents = true
        } else {
            showBand()
        }
    }

    func restoreBand() {
        leaving = window?.styleMask.contains(.fullScreen) == true
        showBand()
    }

    private func showBand() {
        guard let band = hiddenBand else { return }
        band.contentView?.superview?.isHidden = false
        band.ignoresMouseEvents = false
        hiddenBand = nil
    }

    /// Albor: from where the circles go to the buttons' frames (a button's frame is a little
    /// larger than its circle).
    func setCircleOrigin(_ origin: CGPoint) {
        guard let left = leftButton else { margin = origin; return }
        let inset = CGPoint(x: (left.frame.width - AlborTray.light) / 2, y: (left.frame.height - AlborTray.light) / 2)
        margin = CGPoint(x: origin.x - inset.x, y: origin.y - inset.y)
        redraw()
    }

    /// Albor: hide the buttons whatever the pointer does, and stop tracking it.
    func setSuppressed(_ yes: Bool) {
        suppressed = yes
        hoverView?.isHidden = yes
        if yes { mouseInside = false }
        updateButtonsVisibility()
    }

    func setShowOnHover(_ yes: Bool) {
        guard let titleBarContainer else { return }
        showOnHover = yes
        // Put a transparent view above the window buttons so we can track mouse events when
        // the mouse enters or leaves the window buttons.
        if showOnHover {
            let view = AlborButtonsAreaHoverView()
            view.proxy = self
            view.frame = buttonsBounds
            titleBarContainer.addSubview(view)
            hoverView = view
        } else {
            hoverView?.removeFromSuperview()
            hoverView = nil
        }
        updateButtonsVisibility()
    }

    func redraw() {
        guard let window, let titleBarContainer, let left = leftButton, let middle = middleButton,
              let right = rightButton else { return }
        let buttonWidth = left.frame.width
        let buttonHeight = left.frame.height
        let padding = middle.frame.minX - left.frame.maxX
        var start = margin.x

        var cbounds = titleBarContainer.frame
        cbounds.size.height = buttonHeight + 2 * margin.y
        cbounds.origin.y = window.frame.height - cbounds.height
        titleBarContainer.frame = cbounds

        let y = (cbounds.height - buttonHeight) / 2   // Electron's getCurrentMargin().y
        left.setFrameOrigin(NSPoint(x: start, y: y))
        start += buttonWidth + padding
        middle.setFrameOrigin(NSPoint(x: start, y: y))
        start += buttonWidth + padding
        right.setFrameOrigin(NSPoint(x: start, y: y))

        hoverView?.frame = buttonsBounds
    }

    func updateTrackingAreas() {
        guard let hoverView else { return }
        // Albor: one area for the view's life; `.inVisibleRect` keeps it on the view. Showing the buttons
        // lays the title bar out again, and a new area each time made AppKit report the old one as left,
        // so the lights went on and off every frame (see `HoverTrackingNSView`).
        if let trackingArea, hoverView.trackingAreas.contains(trackingArea) { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: hoverView, userInfo: nil)
        hoverView.addTrackingArea(area)
        trackingArea = area
    }

    func mouseEntered() {
        mouseInside = true
        updateButtonsVisibility()
    }

    func mouseExited() {
        mouseInside = false
        updateButtonsVisibility()
    }

    func updateButtonsVisibility() {
        // Show buttons when mouse hovers above them.
        var hidden = suppressed || (showOnHover && !mouseInside)
        // Always show buttons under fullscreen.
        if window?.styleMask.contains(.fullScreen) == true { hidden = false }
        for button in buttons {
            guard let button else { continue }
            button.isHidden = hidden
            button.needsDisplay = true
        }
        onHover(!hidden)
        // On macOS 26, toggling the hidden state of the standard window buttons can cause AppKit
        // to re-layout the title bar container and reset its frame, which loses the custom margin
        // adjustments. Re-apply the calculated geometry after visibility changes.
        if window?.styleMask.contains(.fullScreen) != true { redraw() }
    }

    /// The bounds of all 3 buttons.
    private var buttonsBounds: NSRect {
        guard let left = leftButton, let right = rightButton else { return .zero }
        return NSRect(x: left.frame.minX, y: left.frame.minY, width: right.frame.maxX - left.frame.minX,
                      height: left.frame.height)
    }

    /// The title bar container, which might be nil if the window is not titled.
    private var titleBarContainer: NSView? { leftButton?.superview?.superview }

    // The window buttons; they might be removed and re-added on the fly, so never cached.
    private var leftButton: NSButton? { window?.standardWindowButton(.closeButton) }
    private var middleButton: NSButton? { window?.standardWindowButton(.miniaturizeButton) }
    private var rightButton: NSButton? { window?.standardWindowButton(.zoomButton) }
    private var buttons: [NSButton?] { [leftButton, middleButton, rightButton] }
}

/// The window buttons, drawn, for full screen. Same size, spacing and colours as macOS 27's.
/// In full screen AppKit moves the window's own buttons into its hover band, so the tray hosts a
/// second set of Apple's real buttons (`standardWindowButton(_:for:)`), drawn and animated by
/// AppKit: close, minimise (disabled, as AppKit has it in full screen) and green to leave.
/// They show only under the pointer, as in a window; `AlborQuietLights` draws the dots at rest.
struct AlborFullScreenLights: NSViewRepresentable {
    weak var window: NSWindow?
    @Binding var hovering: Bool

    func makeNSView(context: Context) -> AlborLightsGroup { AlborLightsGroup() }
    func updateNSView(_ view: AlborLightsGroup, context: Context) {
        view.window_ = window
        view.onHover = { hovering = $0 }
    }
}

final class AlborLightsGroup: NSView {
    private static let stride: CGFloat = 23   // AppKit's distance between neighbouring buttons
    weak var window_: NSWindow? { didSet { wire() } }
    private var buttons: [NSButton] = []
    private var hovering = false { didSet { if hovering != oldValue { refresh() } } }
    var onHover: (Bool) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        let mask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullScreen]
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = NSWindow.standardWindowButton(type, for: mask) else { continue }
            addSubview(button)
            buttons.append(button)
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.stride * 2 + AlborTray.light, height: AlborTray.light)
    }

    override func layout() {
        super.layout()
        for (index, button) in buttons.enumerated() {
            let size = button.frame.size
            button.setFrameOrigin(NSPoint(x: CGFloat(index) * Self.stride + (AlborTray.light - size.width) / 2,
                                          y: (bounds.height - size.height) / 2))
        }
    }

    private func wire() {
        guard buttons.count == 3 else { return }
        buttons[0].target = window_; buttons[0].action = #selector(NSWindow.performClose(_:))
        buttons[1].isEnabled = false   // AppKit disables minimise in full screen
        buttons[1].target = window_; buttons[1].action = #selector(NSWindow.performMiniaturize(_:))
        buttons[2].target = window_; buttons[2].action = #selector(NSWindow.toggleFullScreen(_:))
    }

    /// Zen swaps instantly (no fade, measured at 42 fps); AppKit fades the symbols in itself.
    private func refresh() {
        for button in buttons {
            button.alphaValue = hovering ? 1 : 0
            button.needsDisplay = true
        }
    }

    /// Clicks only on the buttons; the gaps between them still drag the window.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseEntered(with event: NSEvent) { hovering = true; onHover(true) }
    override func mouseExited(with event: NSEvent) { hovering = false; onHover(false) }
    /// AppKit asks the buttons' superview this to decide whether to show their symbols.
    @objc func _mouseInGroup(_ button: NSButton) -> Bool { hovering }
}
