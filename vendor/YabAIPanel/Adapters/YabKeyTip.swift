// Adapted from Yab (Apache-2.0), Sources/Fast/Hotkeys.swift (KeyTip) and
// Awake.swift, a9cdf04. See ../NOTICE.
//
// The AI panel's tooltip, for all of Albor (owner, 24 Dec 2026): the same dark glass,
// type, key plates, place and motion. Changed: Albor passes the keys itself, one line
// form only, Albor's own wait, a scroll puts it away, and `yabTip` places a wide
// view's tip under the pointer.

import AppKit
import SwiftUI
import YabDesign


/// A tooltip for a button that has a shortcut: its name, and its keys drawn
/// as a button draws them, glyphs in the line rather than caps on plates. A
/// window of its own over everything, so no view clips it, shown after a
/// moment's rest on the button, and at once while the pointer goes from one
/// such button to the next. A click or a key press puts it away, and it
/// stays away until the pointer leaves the button: what was pressed answers.
/// Every tooltip in yab is one of these, on the corner's glass: a row's or
/// a line's (pointerTip), an AppKit view's (NSView.keyTip), so no system
/// tooltip stands beside them looking otherwise; a page's own too
/// (PageTip). The menus' own are the system's, as the menus are.
@MainActor
public final class YabKeyTip {
    public static let shared = YabKeyTip()

    /// Where the tip stands: beside the button, or, for a row or a line of
    /// words, under the pointer, where the system puts its tooltips.
    public enum Side: Sendable { case left, below, above, right, pointer }

    private var panel: NSPanel?
    /// How many times the pointer came onto a tipped view, for the bench.
    private(set) var heard = 0
    var showing: Bool { (panel?.isVisible ?? false) && (panel?.alphaValue ?? 0) > 0 }

    private init() {
        // yab behind another app: no tip left standing over it.
        watch = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.coming?.cancel()
                self?.panel?.orderOut(nil)
                self?.owner = nil
            }
        }
        // A press, of the button or anything else, and the tip has had its
        // say: gone at once, and not back on this button until the pointer
        // leaves it, as a system tooltip does.
        press = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated { self?.hush() }
            return event
        }
    }
    private var watch: Any?
    private var press: Any?
    /// The owner the pointer pressed on; no tip for it until it's left.
    private weak var hushed: AnyObject?
    private var host: NSHostingView<YabKeyTipView>?
    private var owner: AnyObject?
    private var coming: DispatchWorkItem?
    /// Until when the next tip comes without the wait.
    private var warm = Date.distantPast
    /// Albor (owner, 6 Dec 2026): 0.8, where Yab has 0.35; 0.5 felt too quick.
    nonisolated static let dwell: TimeInterval = 0.8

    /// The pointer came onto `owner`, a view at `rect` in screen points.
    /// `shortcut` is a menu item's title, looked up as it is now; `keys`,
    /// keys written out, for one that has no item (a small window's own).
    /// `.pointer` needs no rect: the tip goes where the pointer is when it
    /// comes, not where it came in. `wait`: the rest before a first tip.
    /// `view`: the tipped view, for no tip while something of another
    /// host stands over it under the pointer (`covered`).
    func hover(_ owner: AnyObject, title: String, keys: String? = nil, at rect: NSRect = .zero, side: Side = .left, wait: TimeInterval = YabKeyTip.dwell, view: NSView? = nil, surface: HUD.Surface = .dark, position: (() -> NSRect?)? = nil) {
        heard += 1
        self.owner = owner
        coming?.cancel()
        guard hushed !== owner else { return }
        hushed = nil
        let work = DispatchWorkItem { [weak self, weak view] in
            if let view, YabKeyTip.covered(view) { return }
            // Resolve moving anchors after the dwell, not when hover began.
            let at: NSRect
            if let position {
                guard let resolved = position() else { return }
                at = resolved
            } else {
                at = side == .pointer ? YabKeyTip.pointer() : rect
            }
            self?.show(title: title, keys: keys, at: at, side: side, surface: surface)
        }
        coming = work
        if Date() < warm || panel?.alphaValue ?? 0 > 0 {
            work.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
        }
    }

    /// A view of another host is over `view` where the pointer is: SwiftUI
    /// hears the hover through a view on top of its own, and the column
    /// brought out over the page as a card had a Split View half's Back
    /// named over the card's own close light (#136). A press there is the
    /// card's, so the tip is too: none. The hosts are each one's nearest,
    /// the column's being inside the window's; nothing on top, or a host
    /// `view`'s is inside, leaves the tip be.
    static func covered(_ view: NSView) -> Bool {
        guard let window = view.window, let content = window.contentView, let host = host(of: view) else { return false }
        let at = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        guard let hit = content.hitTest(content.superview?.convert(at, from: nil) ?? at),
              let over = self.host(of: hit) else { return false }
        return over !== host && !host.isDescendant(of: over)
    }

    /// The nearest SwiftUI host `view` is in, of any root, a subclass's too.
    private static func host(of view: NSView) -> NSView? {
        sequence(first: view, next: \.superview).first { view in
            sequence(first: type(of: view) as AnyClass, next: { class_getSuperclass($0) })
                .contains { NSStringFromClass($0).contains("NSHostingView") }
        }
    }

    /// The pointer went off `owner`: the tip goes, and the next one comes at
    /// once for a moment.
    func leave(_ owner: AnyObject) {
        if hushed === owner { hushed = nil }
        guard self.owner === owner else { return }
        self.owner = nil
        coming?.cancel()
        guard let panel, panel.alphaValue > 0 else { return }
        warm = Date().addingTimeInterval(0.8) // Albor: as long as the wait
        // Faded in the render server, as it came: a window's own alpha is
        // stepped from the main thread, and stalls with it.
        guard let layer = host?.layer else {
            panel.alphaValue = 0
            panel.orderOut(nil)
            return
        }
        fading += 1
        let now = fading
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak panel] in
            MainActor.assumeIsolated {
                guard let self, self.fading == now else { return }
                panel?.alphaValue = 0
                panel?.orderOut(nil)
            }
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? 1
        fade.toValue = 0
        fade.duration = 0.1
        layer.opacity = 0
        layer.add(fade, forKey: "tip")
        CATransaction.commit()
    }

    /// Counts the fades out, so one that a new tip overtook doesn't put
    /// that tip away when it ends.
    private var fading = 0

    /// Put away without the fade and without warming the next one: the
    /// press is the answer, and the tip shouldn't linger over what it opened.
    /// Also for a press a watcher took before this one heard it (a bookmark's
    /// right-click, `Presses`).
    func hush() {
        coming?.cancel()
        coming = nil
        hushed = owner
        warm = .distantPast
        guard let panel, panel.isVisible else { return }
        panel.alphaValue = 0
        panel.orderOut(nil)
    }

    /// Where the last tip was asked for and put, for the bench.
    private(set) var lastRect: NSRect = .zero
    private(set) var lastFrame: NSRect = .zero
    /// What the last tip said, for the bench.
    private(set) var lastTitle = ""
    private(set) var lastKeys: String?

    /// The tip up now drawn to a PNG, as its own layers draw it (the bench).
    func snapshot(to url: URL) -> Bool {
        guard showing, let host, let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: rep)
        return (try? rep.representation(using: .png, properties: [:])?.write(to: url)) != nil
    }

    /// Room round the tip inside its window, for the plate's shadow, which
    /// SwiftUI draws only inside the view: the window's own shadow would
    /// be a second one, round the glass's.
    static let room: CGFloat = 12

    /// The pointer as a box as tall as the arrow below its tip, so a tip
    /// put under it clears the cursor, as the system's tooltips do. A point
    /// wide: a box of no width is on no screen.
    static func pointer() -> NSRect {
        let at = NSEvent.mouseLocation
        return NSRect(x: at.x, y: at.y - 16, width: 1, height: 16)
    }

    /// Where a tip of `size` goes by `rect`, and the side it ended up on: on
    /// the other side when its own has no room on the screen, as the
    /// system's tooltips do, then kept on the screen. Only kept on it, a tip
    /// under the column's foot at the screen's bottom was pushed up over the
    /// very dot or door it named.
    static func place(_ size: NSSize, by rect: NSRect, side: Side, on screen: NSRect?) -> (NSPoint, Side) {
        let gap: CGFloat = 8
        let edge: CGFloat = 4
        func origin(_ side: Side) -> NSPoint {
            switch side {
            case .left: NSPoint(x: rect.minX - gap - size.width, y: rect.midY - size.height / 2)
            case .right: NSPoint(x: rect.maxX + gap, y: rect.midY - size.height / 2)
            case .below: NSPoint(x: rect.midX - size.width / 2, y: rect.minY - gap - size.height)
            case .above: NSPoint(x: rect.midX - size.width / 2, y: rect.maxY + gap)
            case .pointer: NSPoint(x: rect.minX, y: rect.minY - gap - size.height)
            }
        }
        guard let screen else { return (origin(side), side) }
        func fits(_ side: Side) -> Bool {
            let at = origin(side)
            switch side {
            case .left: return at.x >= screen.minX + edge
            case .right: return at.x + size.width <= screen.maxX - edge
            case .below, .pointer: return at.y >= screen.minY + edge
            case .above: return at.y + size.height <= screen.maxY - edge
            }
        }
        var side = side
        if !fits(side) {
            let other: Side = switch side {
            case .left: .right
            case .right: .left
            case .below: .above
            case .above: .below
            // Over the pointer: the box is the arrow's height under its tip.
            case .pointer: .above
            }
            if fits(other) { side = other }
        }
        var at = origin(side)
        at.x = min(max(at.x, screen.minX + edge), screen.maxX - size.width - edge)
        at.y = min(max(at.y, screen.minY + edge), screen.maxY - size.height - edge)
        return (at, side)
    }

    private func show(title: String, keys: String?, at rect: NSRect, side: Side, surface: HUD.Surface) {
        lastRect = rect
        lastTitle = title
        lastKeys = keys
        let view = YabKeyTipView(title: title, keys: keys, room: YabKeyTip.room, surface: surface)
        if host == nil {
            let panel = YabTipPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.level = .popUpMenu
            panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
            // Never key, so its glass would go flat and gray: lit as the
            // browser's windows are, see Awake.swift.
            panel.keepGlassLit()
            let host = NSHostingView(rootView: view)
            // Its size known to AppKit, so the tip is measured off the view
            // already there (fittingSize) rather than a controller made anew.
            host.sizingOptions = [.intrinsicContentSize]
            host.wantsLayer = true
            // In a plain view, so the host never sizes the window itself (WindowHosting.measured).
            let content = NSView()
            host.autoresizingMask = [.width, .height]
            content.addSubview(host)
            panel.contentView = content
            self.panel = panel
            self.host = host
        }
        guard let panel, let host else { return }
        host.rootView = view
        // Measured, not read off the view's frame: a borderless panel's host
        // has no size of its own yet, and a tip placed as a point grows away
        // from the button it names. Asked of the host already there, which
        // has the tip laid out: a controller made for every tip built the
        // whole view again first, on the frame the pointer arrived. The tip
        // is placed by its plate, the room round it left out.
        let whole = host.fittingSize
        let size = NSSize(width: whole.width - 2 * YabKeyTip.room, height: whole.height - 2 * YabKeyTip.room)
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(rect) })?.visibleFrame
        let (origin, side) = YabKeyTip.place(size, by: rect, side: side, on: screen)
        let shown = panel.alphaValue > 0 && panel.isVisible
        // The window goes straight to its place, and the tip comes in from a
        // touch towards the button in Core Animation, in the render server:
        // a window's frame and alpha animated by AppKit are stepped from the
        // main thread, and the tip stalled with whatever else it was doing.
        // Straight to its new place when one tip hands over to the next.
        fading += 1
        panel.setFrame(NSRect(origin: origin, size: size).insetBy(dx: -YabKeyTip.room, dy: -YabKeyTip.room), display: false)
        host.frame = host.superview?.bounds ?? host.frame
        panel.alphaValue = 1
        panel.orderFront(nil)
        if let layer = host.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let was = layer.presentation()?.opacity ?? layer.opacity
            layer.removeAnimation(forKey: "tip")
            layer.opacity = 1
            if !shown || was < 1 {
                let step: CGFloat = shown ? 0 : 4
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = shown ? was : 0
                fade.toValue = 1
                let move = CABasicAnimation(keyPath: "transform.translation")
                // Layer points run up, as the screen's do.
                move.fromValue = NSValue(size: NSSize(width: side == .left ? -step : side == .right ? step : 0,
                                                      height: side == .below || side == .pointer ? -step : side == .above ? step : 0))
                move.toValue = NSValue(size: .zero)
                let both = CAAnimationGroup()
                both.animations = [fade, move]
                both.duration = 0.12
                both.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
                layer.add(both, forKey: "tip")
            }
            CATransaction.commit()
        }
        lastFrame = NSRect(origin: origin, size: size)
    }
}

/// The window a tip is shown in, a class of its own so Awake can keep its
/// glass lit without reaching every panel in the app.
final class YabTipPanel: NSPanel {
    private static var lit = false
    /// Awake.keep, for this class alone: glass asks its window whether it is active.
    func keepGlassLit() {
        guard !Self.lit else { return }
        Self.lit = true
        let yes: @convention(block) (NSWindow) -> Bool = { _ in true }
        class_replaceMethod(YabTipPanel.self, NSSelectorFromString("_hasActiveAppearance"), imp_implementationWithBlock(yes), "B@:")
    }
}

/// The tip itself: on the corner's dark glass, as every notice over a page
/// is (HUD.plate), the name in its ink and the keys after it, quieter, set
/// as buttons set theirs: a tip with keys is a regular button's height, its
/// last plate as far in from the trailing edge as from the top and bottom,
/// and the words in the middle of the room left of the plates (KeyPlate).
struct YabKeyTipView: View {
    let title: String
    let keys: String?
    /// Room round the plate for its shadow, in the tip's own window.
    var room: CGFloat = 0
    /// The glass of what it names: light beside Peek's buttons over a
    /// dark page (HUD.surface(over:)), the corner's dark everywhere else.
    var surface: HUD.Surface = .dark
    /// Its keys' ink.
    private var keyInk: Color { surface == .light ? HUD.ink(on: .light).opacity(0.6) : .white.opacity(0.6) }

    private var keyed: Bool { !(keys ?? "").isEmpty }

    var body: some View {
        line
        .environment(\.keyPlate, YabKeyTipView.plate)
        .padding(.trailing, Self.side)
        .modifier(LeadingRoom(padding: Self.side))
        .padding(.vertical, keyed ? ButtonSize.regular.keyInset : 6)
        .frame(minHeight: keyed ? ButtonSize.regular.height : nil)
        .background { HUD.plate(Radius.control, surface: surface) }
        .fixedSize()
        .padding(room)
        .environment(\.colorScheme, surface == .light ? .light : .dark)
    }

    /// The room at the tip's sides, and its keys' plates as a regular
    /// button's: the plate inset all round, the gap before them a
    /// button's 6 with the words' share of the leading room moved into it.
    static let side: CGFloat = 10
    static let plate = KeyPlate(height: ButtonSize.regular.height - 2 * ButtonSize.regular.keyInset,
                                pull: side - ButtonSize.regular.keyInset, lead: (side - 6) / 2)

    private var line: some View {
        HStack(spacing: 6) {
            // One line while it fits, wrapped past a reading width: a
            // warning's words run longer than a button's name. A line of
            // its own each, set apart, for a tip that lists several.
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(title.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(HUD.ink(on: surface))
            .frame(width: YabKeyTipView.width(title), alignment: .leading)
            if let keys, !keys.isEmpty {
                KeyGlyphs(keys: keys, size: 12, tint: keyInk)
            }
        }
    }

    static let widest: CGFloat = 320

    /// The words' own width, up to `widest`, the longest of their lines.
    static func width(_ title: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let longest = title.split(separator: "\n").map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return min(widest, ceil(longest) + 1)
    }
}


public extension View {
    /// A tooltip with its keys beside it. Under the view, or under the pointer when the view is a row,
    /// a line or a card, where one is looking. No words, no tip.
    func yabTip(_ title: String, keys: String? = nil) -> some View {
        modifier(YabTipped(title: title, keys: keys))
    }
}

/// Every plain `.help` in this module.
extension View {
    func help(_ title: String) -> some View { yabTip(title) }
}

private struct YabTipped: ViewModifier {
    let title: String
    let keys: String?
    @State private var anchor = YabKeyTipAnchor()
    /// The AppKit view the tip is placed by, made at the first hover, not with the view.
    @State private var placed = false

    /// Larger than a button: its middle can be far from the pointer.
    private static let button = CGSize(width: 140, height: 60)

    func body(content: Content) -> some View {
        content
            .background { if placed { YabKeyTipFrame(anchor: anchor) } }
            .onHover { on in
                anchor.hovered = on
                guard on, !title.isEmpty else { return YabKeyTip.shared.leave(anchor) }
                placed = true
                tip()
            }
            // The words changed under the pointer (Pause, Resume): no old ones left standing.
            .onChange(of: title) { _, _ in
                if anchor.hovered { YabKeyTip.shared.leave(anchor) }
            }
            .onDisappear { YabKeyTip.shared.leave(anchor) }
            #if DEBUG
            // `scripts/albor/cmd tooltip:<text>` shows the tooltip whose text matches.
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("alborDebugTooltip"))) { note in
                guard (note.object as? String) == title else { return }
                placed = true
                tip(test: true)
            }
            #endif
            .accessibilityHint([title, keys].compactMap { $0 }.joined(separator: ", "))
    }

    /// Once the view has its place, if the pointer stayed. Albor: Yab looks once, in the next pass; here the
    /// view was often not in the window by then, and a button's first hover showed nothing.
    private func tip(test: Bool = false, tries: Int = 12) {
        guard test || anchor.hovered else { return }
        guard let rect = anchor.screenRect, rect.width > 0 else {
            if tries > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { tip(test: test, tries: tries - 1) } }
            return
        }
        let wide = !test && (rect.width > Self.button.width || rect.height > Self.button.height)
        YabKeyTip.shared.hover(anchor, title: title, keys: keys, side: wide ? .pointer : .below, view: test ? nil : anchor.view,
                               position: { [anchor] in wide ? YabKeyTip.pointer() : anchor.screenRect })
    }
}

/// Where the tipped view is on screen, read from AppKit when the pointer
/// arrives rather than published on every move of the layout.
private final class YabKeyTipAnchor {
    weak var view: NSView?
    /// The pointer is over it now.
    var hovered = false
    var screenRect: NSRect? {
        guard let view, let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }
}

private struct YabKeyTipFrame: NSViewRepresentable {
    let anchor: YabKeyTipAnchor
    func makeNSView(context: Context) -> NSView {
        let view = Transparent()
        anchor.view = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }

    private final class Transparent: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

public extension NSView {
    /// An AppKit view's tooltip, drawn as every tip in yab is (YabKeyTip);
    /// in place of `toolTip`, which the system would draw its own way.
    /// Set again as the words change; nil or none, no tip.
    func yabTip(_ title: String?, side: YabKeyTip.Side = .below) {
        let tracker = objc_getAssociatedObject(self, &YabKeyTipTracker.key) as? YabKeyTipTracker ?? {
            let made = YabKeyTipTracker(view: self)
            objc_setAssociatedObject(self, &YabKeyTipTracker.key, made, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            return made
        }()
        tracker.title = title ?? ""
        tracker.side = side
    }
}

/// The hover of an AppKit view with a tip: a tracking area of its own, the
/// view's bounds wherever they are.
@MainActor
private final class YabKeyTipTracker: NSObject {
    nonisolated(unsafe) static var key: UInt8 = 0

    weak var view: NSView?
    var title = ""
    var side = YabKeyTip.Side.below

    init(view: NSView) {
        self.view = view
        super.init()
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    // Named for AppKit: a plain object's `mouseEntered(with:)` is
    // `mouseEnteredWith:` to the runtime, which AppKit never sends; it sends
    // `mouseEntered:`, threw "unrecognized selector", and while the spelling
    // panel held the events that ended Yab (crash 108).
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) {
        guard !title.isEmpty, let view, let window = view.window else { return }
        let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
        YabKeyTip.shared.hover(self, title: title, at: rect, side: side)
    }

    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        YabKeyTip.shared.leave(self)
    }
}
