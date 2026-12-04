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
    /// The close button's corner: 8 inside the tray.
    static func lightsOrigin(inCard: Bool, onBar: Bool = false) -> CGFloat { trayOrigin(inCard: inCard, onBar: onBar) + clearance }
    static func lightsTop(inCard: Bool) -> CGFloat { trayTop(inCard: inCard) + clearance }       // 25 or 28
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
    @State private var fullScreen = false

    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        AlborWell(shape: Capsule(style: .continuous))
            .allowsHitTesting(false)
            .overlay {
                if fullScreen {
                    AlborFullScreenLights(window: windowState.window)
                        .frame(width: 23 * 2 + AlborTray.light, height: AlborTray.light)
                }
            }
            .frame(width: AlborTray.width, height: AlborTray.height)
            .padding(.leading, AlborTray.trayOrigin(inCard: inCard, onBar: onBar))
            .padding(.top, AlborTray.trayTop(inCard: inCard))
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(visible && fullScreen)
            .background(AlborWindowButtons(lightsOrigin: AlborTray.lightsOrigin(inCard: inCard, onBar: onBar), lightsTop: AlborTray.lightsTop(inCard: inCard),
                                           windowID: windowState.id, fullScreen: $fullScreen))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Keeps the standard window buttons at `AlborTray.lightsOrigin`, and reports full screen.
struct AlborWindowButtons: NSViewRepresentable {
    let lightsOrigin: CGFloat
    let lightsTop: CGFloat
    var windowID: UUID?
    @Binding var fullScreen: Bool

    func makeNSView(context: Context) -> AlborWindowButtonsView {
        let view = AlborWindowButtonsView()
        view.onFullScreen = { value in DispatchQueue.main.async {
            fullScreen = value
            if let id = windowID { AlborWindowUI.of(id).fullScreen = value }
        } }
        return view
    }

    func updateNSView(_ view: AlborWindowButtonsView, context: Context) {
        view.lightsTop = lightsTop
        view.lightsOrigin = lightsOrigin
    }
}

final class AlborWindowButtonsView: NSView {
    var onFullScreen: (Bool) -> Void = { _ in }
    var lightsOrigin: CGFloat = AlborTray.lightsOrigin(inCard: false) {
        didSet { if lightsOrigin != oldValue { apply() } }
    }
    var lightsTop: CGFloat = AlborTray.lightsTop(inCard: false) {
        didSet { if lightsTop != oldValue { apply() } }
    }
    private var observers: [any NSObjectProtocol] = []
    private var applying = false
    /// A frame change that arrived while `apply` was moving the buttons. It used to be dropped,
    /// which left a button AppKit reset at that moment where AppKit put it (the green one
    /// jumping up when the library opened).
    private var missedChange = false
    private var retries = 0

    private static let types: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        guard let window else { return }
        let center = NotificationCenter.default
        let reapply: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.applying { self.missedChange = true } else { self.apply() }
            }
        }
        for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                     NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didExitFullScreenNotification] {
            observers.append(center.addObserver(forName: name, object: window, queue: .main, using: reapply))
        }
        observers.append(center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onFullScreen(true) }
        })
        observers.append(center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onFullScreen(false) }
        })
        // AppKit puts the buttons back on its own layout passes: catch every frame change.
        for type in Self.types {
            guard let button = window.standardWindowButton(type) else { continue }
            button.postsFrameChangedNotifications = true
            observers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: button, queue: nil, using: reapply))
        }
        // The buttons' container can move without the buttons' own frames changing: watch it too.
        for container in Set(Self.types.compactMap { window.standardWindowButton($0)?.superview }) {
            container.postsFrameChangedNotifications = true
            observers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: container, queue: nil, using: reapply))
        }
        onFullScreen(window.styleMask.contains(.fullScreen))
        apply()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// Never takes a click: it sits over the window's corner, where the toolbar's sidebar toggle
    /// lands when the sidebar is hidden.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// AppKit's own distance between neighbouring buttons (23 on macOS 27), read before any move.
    private var stride: CGFloat?

    private func apply() {
        guard !applying, let window, !window.styleMask.contains(.fullScreen) else { return }
        let buttons = Self.types.compactMap { window.standardWindowButton($0) }
        guard buttons.count == Self.types.count, buttons.allSatisfy({ $0.superview != nil }) else { return }
        if stride == nil {
            let first = buttons[0].frame.minX, last = buttons[2].frame.minX
            guard last > first else { return }
            stride = (last - first) / 2
        }
        applying = true
        missedChange = false
        defer {
            applying = false
            // Something moved a button while these were being placed: look again next turn of
            // the run loop. Bounded, so two layouts fighting can never spin.
            if missedChange, retries < 4 {
                retries += 1
                DispatchQueue.main.async { [weak self] in self?.apply() }
            } else {
                retries = 0
            }
        }
        // Each button separately: AppKit lays them out one by one, so any of them can be reset alone.
        for (index, button) in buttons.enumerated() {
            guard let parent = button.superview else { continue }
            let inWindow = button.convert(button.bounds, to: nil)
            let dx = lightsOrigin + CGFloat(index) * (stride ?? 0) - inWindow.minX
            let dy = lightsTop - (window.frame.height - inWindow.maxY)   // + is down
            guard abs(dx) > 0.01 || abs(dy) > 0.01 else { continue }
            var origin = button.frame.origin
            origin.x += dx
            origin.y += parent.isFlipped ? dy : -dy
            button.setFrameOrigin(origin)
        }
    }
}

/// The window buttons, drawn, for full screen. Same size, spacing and colours as macOS 27's.
/// In full screen AppKit moves the window's own buttons into its hover band, so the tray hosts a
/// second set of Apple's real buttons (`standardWindowButton(_:for:)`), drawn and animated by
/// AppKit: close, minimise (disabled, as AppKit has it in full screen) and green to leave.
struct AlborFullScreenLights: NSViewRepresentable {
    weak var window: NSWindow?

    func makeNSView(context: Context) -> AlborLightsGroup { AlborLightsGroup() }
    func updateNSView(_ view: AlborLightsGroup, context: Context) { view.window_ = window }
}

final class AlborLightsGroup: NSView {
    private static let stride: CGFloat = 23   // AppKit's distance between neighbouring buttons
    weak var window_: NSWindow? { didSet { wire() } }
    private var buttons: [NSButton] = []
    private var hovering = false { didSet { buttons.forEach { $0.needsDisplay = true } } }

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
        buttons[1].isEnabled = false
        buttons[2].target = window_; buttons[2].action = #selector(NSWindow.toggleFullScreen(_:))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    /// AppKit asks the buttons' superview this to decide whether to show their symbols.
    @objc func _mouseInGroup(_ button: NSButton) -> Bool { hovering }
}
