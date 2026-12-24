// Adapted from Yab (Apache-2.0), Sources/Fast/ChatZoom.swift, a9cdf04. See ../NOTICE.
//
// A chat flying out of its card on the AI panel's list and back into it, for any list of
// cards and what one opens: Albor's Notes. The flight itself (the spring, the looks, the
// layers and their timing) is Yab's as it was; what the browser and its chats supplied is
// supplied by the view. Without Yab's build under a held press and its two-finger pull.

import AppKit
import SwiftUI
import YabDesign

/// One spring, critically damped, sampled a hundred and twenty times a
/// second: the same numbers for every layer that moves with it, and for
/// where it is when it is turned back.
private enum YabZoomSpring {
    static let rate: Double = 120

    static func samples(from start: CGFloat, velocity: CGFloat, to end: CGFloat, response: Double) -> [CGFloat] {
        let omega = 2 * Double.pi / response
        let stiffness = omega * omega, damping = 2 * omega
        var x = Double(start), v = Double(velocity)
        var out = [start]
        let steps = 10, h = 1 / (rate * Double(steps))
        for _ in 0..<Int(rate * 2) {
            for _ in 0..<steps {
                let a = -stiffness * (x - Double(end)) - damping * v
                v += a * h
                x += v * h
            }
            out.append(CGFloat(x))
            // Half a point of the flight from its end: at rest.
            if abs(x - Double(end)) < 0.003, abs(v) < 0.05 { break }
        }
        out[out.count - 1] = end
        return out
    }

    /// Even, over `seconds`: with less motion the chat only fades.
    static func even(from start: CGFloat, to end: CGFloat, seconds: Double) -> [CGFloat] {
        let n = max(2, Int(seconds * rate))
        return (0...n).map { start + (end - start) * CGFloat($0) / CGFloat(n) }
    }
}

/// The list and what a card opens trading places: which is up, and the flight between them.
@MainActor
public final class YabZoom: ObservableObject {
    @Published fileprivate(set) var listShown: Bool
    @Published fileprivate(set) var paneShown: Bool
    /// The words in flight are hidden in both places while they fly: the card whose title is away, and the head's.
    @Published fileprivate var awayCard: String?
    @Published fileprivate var awayHead = false
    fileprivate weak var stage: YabZoomStage?

    fileprivate static let space = "yab.zoom", paneSpace = "yab.zoom.pane"
    /// The button a new one comes out of, and goes back into while it has no card.
    fileprivate static let newButton = "yab.zoom.new"
    nonisolated static let cardType: CGFloat = 13.5, headType: CGFloat = 16

    fileprivate var frames: [String: CGRect] = [:]
    /// Which view told each frame: one going away leaves alone what the view in its place has said since.
    fileprivate var tellers: [String: UUID] = [:]
    fileprivate var titles: [String: CGRect] = [:]
    fileprivate var head: CGRect?
    /// The list's top and foot: a card scrolled out of them has nowhere to zoom from.
    fileprivate var shown: ClosedRange<CGFloat> = 0...0

    private var progress: CGFloat
    fileprivate private(set) var target: CGFloat
    private var samples: [CGFloat] = []
    private var run = 0
    /// A flight asked for before the stage could take it.
    private var waiting = false
    private var source = Source(card: nil, title: nil, words: "")
    fileprivate var id = "", words = "", isNew = false

    struct Source {
        /// The card and its title, in the column's space; nil when it isn't in sight.
        let card: CGRect?
        let title: CGRect?
        let words: String
        var headWords: String { words }
        var radius: CGFloat = Radius.card
        var type: CGFloat { YabZoom.cardType }
    }

    init(list: Bool) {
        listShown = list
        paneShown = !list
        progress = list ? 0 : 1
        target = progress
    }

    private static func quietly(_ change: () -> Void) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still, change)
    }

    fileprivate func trade(toList: Bool) {
        guard target != (toList ? 0 : 1) else { return }
        // A list coming up under the pane is laid out a turn after it is put there: the pane waits for it,
        // still over the column, and only then looks for its card.
        let late = toList && !listShown
        if !late { find() }
        if toList { stage?.holdGround() }
        Self.quietly {
            if toList { listShown = true } else { paneShown = true }
        }
        target = toList ? 0 : 1
        run += 1
        waiting = !late
        stage?.needsLayout = true
        if late {
            let run = run
            DispatchQueue.main.async { [weak self] in
                guard let self, self.run == run, self.target == 0 else { return }
                self.find()
                self.waiting = true
                self.start()
            }
        } else {
            start()
        }
    }

    private func find() {
        func card(_ id: String) -> CGRect? {
            guard let frame = frames[id], frame.minY >= shown.lowerBound - 1, frame.maxY <= shown.upperBound + 1 else { return nil }
            return frame
        }
        if let card = card(id) {
            source = Source(card: card, title: titles[id], words: words)
        } else if isNew, let button = frames[Self.newButton] {
            source = Source(card: button, title: nil, words: words, radius: button.height / 2)
        } else {
            source = Source(card: nil, title: nil, words: words)
        }
    }

    /// The flight asked for, once the stage is there and laid out.
    fileprivate func start() {
        guard waiting, let stage, stage.bounds.width > 0, stage.bounds.height > 0 else { return }
        waiting = false
        let (from, velocity) = now()
        let mode: YabZoomStage.Mode = YabPanelMotion.still ? .fade : source.card == nil ? .push : .zoom
        samples = mode == .fade
            ? YabZoomSpring.even(from: from, to: target, seconds: 0.15)
            : YabZoomSpring.samples(from: from, velocity: velocity, to: target, response: target == 1 ? 0.42 : 0.38)
        run += 1
        let mine = run
        let head = mode == .zoom && source.title != nil ? head : nil
        if head != nil {
            awayCard = id
            awayHead = true
        }
        stage.fly(samples, mode: mode, source: source, head: head) { [weak self] in self?.landed(mine) }
    }

    /// Where the flight is now, and how fast it goes.
    private func now() -> (CGFloat, CGFloat) {
        guard let stage, let at = stage.elapsed(), samples.count > 1 else { return (progress, 0) }
        let i = min(samples.count - 1, max(0, Int(at * YabZoomSpring.rate)))
        let j = min(samples.count - 1, i + 1)
        return (samples[i], (samples[j] - samples[i]) * CGFloat(YabZoomSpring.rate))
    }

    private func landed(_ mine: Int) {
        guard mine == run else { return }
        progress = target
        samples = []
        // The real titles back first; the flown ones go a turn later, so no frame has neither.
        awayCard = nil
        awayHead = false
        let open = target == 1
        if open { Self.quietly { listShown = false } }
        DispatchQueue.main.async { [weak self] in
            guard let self, mine == self.run else { return }
            if open {
                self.stage?.rest()
            } else {
                self.stage?.alphaValue = 0
                Self.quietly { self.paneShown = false }
            }
        }
    }
}

/// `list` or `pane`, whichever `showsList` says, and the flight between them.
public struct YabCardZoom<List: View, Pane: View>: View {
    let showsList: Bool
    let id: String
    let isNew: Bool
    let title: String
    let list: List
    let pane: Pane
    @StateObject private var zoom: YabZoom

    /// `id` and `title` are the open one's; `isNew` one has no card yet and comes out of the New button.
    public init(showsList: Bool, id: String, isNew: Bool, title: String,
                @ViewBuilder list: () -> List, @ViewBuilder pane: () -> Pane) {
        self.showsList = showsList
        self.id = id
        self.title = title
        self.isNew = isNew
        self.list = list()
        self.pane = pane()
        _zoom = StateObject(wrappedValue: YabZoom(list: showsList))
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if zoom.listShown { list.zIndex(0) }
            if zoom.paneShown {
                StageView(zoom: zoom, pane: pane).zIndex(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named(YabZoom.space))
        .clipShape(RoundedRectangle(cornerRadius: Radius.surface, style: .continuous))
        .environment(\.yabZoom, zoom)
        .onChange(of: showsList) { _, on in
            zoom.id = id
            zoom.words = title
            zoom.isNew = isNew
            zoom.trade(toList: on)
        }
    }
}

private struct YabZoomKey: EnvironmentKey { static let defaultValue: YabZoom? = nil }
private extension EnvironmentValues {
    var yabZoom: YabZoom? {
        get { self[YabZoomKey.self] }
        set { self[YabZoomKey.self] = newValue }
    }
}

public enum YabZoomPart {
    /// A card in the list, its title, the button a new one comes from, the list's scroll view, the open one's title.
    case card(String), title(String), newButton, list, head
}

public extension View {
    func yabZoom(_ part: YabZoomPart) -> some View { modifier(Part(part: part)) }
}

private struct Part: ViewModifier {
    let part: YabZoomPart
    @Environment(\.yabZoom) private var zoom
    @State private var teller = UUID()

    func body(content: Content) -> some View {
        let space = if case .head = part { YabZoom.paneSpace } else { YabZoom.space }
        Group {
            if let zoom { Veiled(zoom: zoom, part: part, content: content) } else { content }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { frame in
            guard let zoom else { return }
            switch part {
            case .card(let id): zoom.frames[id] = frame; zoom.tellers[id] = teller
            case .title(let id): zoom.titles[id] = frame
            case .newButton: zoom.frames[YabZoom.newButton] = frame
            case .list: zoom.shown = frame.minY...max(frame.minY, frame.maxY)
            case .head: zoom.head = frame
            }
        }
        .onDisappear {
            guard let zoom, case .card(let id) = part, zoom.tellers[id] == teller else { return }
            zoom.frames[id] = nil
            zoom.titles[id] = nil
        }
    }

    private struct Veiled<C: View>: View {
        @ObservedObject var zoom: YabZoom
        let part: YabZoomPart
        let content: C

        var body: some View {
            let away = switch part {
            case .title(let id): zoom.awayCard == id
            case .head: zoom.awayHead
            default: false
            }
            content.opacity(away ? 0 : 1)
        }
    }
}

// MARK: - the stage

/// The pane's own hosting view, inside a clip that flies from the card's rectangle to the column's, under the
/// flown title and over a veil that darkens the list.
final class YabZoomStage: NSView {
    enum Mode { case zoom, push, fade }

    let host: NSHostingView<AnyView>
    var ground = Palette.NS.ground
    private weak var zoom: YabZoom?
    private let clip = Flipped()
    private let scaler = Flipped()
    private let veil = Flipped()
    private let under = Layers()
    private let over = Layers()
    private let cast = CALayer()
    private let titleA = CALayer()
    private let titleB = CALayer()
    private var flying = false

    override var isFlipped: Bool { true }

    init(root: AnyView, zoom: YabZoom) {
        host = NSHostingView(rootView: root)
        self.zoom = zoom
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        host.sizingOptions = []
        // A hosting view of its own is told the title bar's height as safe
        // area: the turns' scroll stood that far down, its fade and blur
        // with it, and the words above them went by under the head untouched.
        host.safeAreaRegions = []
        veil.wantsLayer = true
        veil.layer?.backgroundColor = NSColor.black.cgColor
        veil.alphaValue = 0
        clip.wantsLayer = true
        // AppKit keeps the layer's own clipping to this (macOS 14 on).
        clip.clipsToBounds = true
        scaler.wantsLayer = true
        scaler.addSubview(host)
        clip.addSubview(scaler)
        for view in [veil, under, clip, over] { addSubview(view) }
        cast.shadowColor = NSColor.black.cgColor
        cast.shadowRadius = 17
        cast.shadowOffset = CGSize(width: 0, height: 14)
        cast.shadowOpacity = 0
        under.layer?.addSublayer(cast)
        for title in [titleA, titleB] {
            title.anchorPoint = .zero
            title.opacity = 0
            title.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "opacity": NSNull(), "transform": NSNull()]
            over.layer?.addSublayer(title)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        for view in [veil, under, clip, over] { view.frame = bounds }
        scaler.frame = clip.bounds
        host.frame = scaler.bounds
        cast.frame = under.bounds
        zoom?.start()
    }

    /// While it flies it takes the clicks, which would land where the pane was laid out, not where it is drawn.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard alphaValue > 0.01 else { return nil }
        if flying { return frame.contains(point) ? self : nil }
        return super.hitTest(point)
    }

    struct Look {
        var rect: CGRect
        var scale: CGFloat
        var radius: CGFloat
        var opacity: Float
        var slide: CGFloat
        var dim: Float
        var shadow: Float
        var a: Title
        var b: Title
    }

    struct Title {
        var origin: CGPoint = .zero
        var scale: CGFloat = 1
        var opacity: Float = 0
    }

    /// Where everything stands at `p` of the way from the card (0) to the
    /// column (`full`, the whole of it unless let go of mid-pull).
    private func look(_ p: CGFloat, mode: Mode, source: YabZoom.Source, head: CGRect?, full: CGRect, dim: CGFloat) -> Look {
        let column = bounds
        func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        switch mode {
        case .fade:
            return Look(rect: column, scale: 1, radius: Radius.surface, opacity: Float(p), slide: 0, dim: 0, shadow: 0, a: Title(), b: Title())
        case .push:
            // The chat, its ground and all, comes in from the right and goes
            // back there: moved whole, never its words off its ground.
            let shown = max(0, min(1, p))
            return Look(rect: full.offsetBy(dx: (1 - p) * column.width, dy: 0), scale: full.width / column.width, radius: Radius.surface,
                        opacity: 1, slide: 0, dim: Float(dim * shown), shadow: Float(0.3 * shown), a: Title(), b: Title())
        case .zoom:
            guard let card = source.card else { return look(p, mode: .push, source: source, head: head, full: full, dim: dim) }
            let rect = CGRect(x: mix(card.minX, full.minX, p), y: mix(card.minY, full.minY, p),
                              width: mix(card.width, full.width, p), height: mix(card.height, full.height, p))
            let scale = rect.width / column.width
            var out = Look(rect: rect, scale: scale, radius: mix(source.radius, Radius.surface, min(1, max(0, p))),
                           opacity: Float(Self.smooth((p - 0.05) / 0.2)), slide: 0, dim: Float(dim * max(0, p)),
                           shadow: Float(0.45 * sin(Double.pi * Double(min(1, max(0, p))))), a: Title(), b: Title())
            if let head, let title = source.title {
                // In the flight's own frame, so the words keep with the head
                // and never lag behind it: from the card's title to the
                // head's name, into its size and place early, then riding.
                let q = Self.ease(min(1, max(0, p)))
                let local = CGPoint(x: mix(title.minX - card.minX, head.minX * scale, q),
                                    y: mix(title.minY - card.minY, head.minY * scale, q))
                let origin = CGPoint(x: rect.minX + local.x, y: rect.minY + local.y)
                let b = mix(source.type / YabZoom.headType, scale, q)
                // Handed over quickly: the two copies break their lines
                // differently, so they are never long seen together.
                let hand = Float(Self.smooth((q - 0.35) / 0.2))
                out.a = Title(origin: origin, scale: b * YabZoom.headType / source.type, opacity: 1 - hand)
                out.b = Title(origin: origin, scale: b, opacity: hand)
            }
            return out
        }
    }

    /// 0 to 1 over 0...1, eased at both ends.
    private static func smooth(_ t: CGFloat) -> CGFloat {
        let x = min(1, max(0, t))
        return x * x * (3 - 2 * x)
    }

    /// Fast out of the card and slow into the head: (0.25, 0.8, 0.3, 1).
    private static func ease(_ t: CGFloat) -> CGFloat {
        let x1 = 0.25, y1 = 0.8, x2 = 0.3, y2 = 1.0
        let cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx
        let cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by
        var u = Double(t)
        for _ in 0..<8 {
            let x = ((ax * u + bx) * u + cx) * u - Double(t)
            let dx = (3 * ax * u + 2 * bx) * u + cx
            if abs(x) < 1e-5 || abs(dx) < 1e-6 { break }
            u -= x / dx
        }
        u = min(1, max(0, u))
        return CGFloat(((ay * u + by) * u + cy) * u)
    }

    /// The titles as pictures, in the column's ink.
    private func picture(_ words: String, type: CGFloat, width: CGFloat, lines: Int) -> (CGImage, CGSize)? {
        let scale = window?.backingScaleFactor ?? 2
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        var made: (CGImage, CGSize)?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let text = Text(words)
                .font(.system(size: type, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(lines)
                .multilineTextAlignment(.leading)
                .frame(width: width, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.colorScheme, dark ? .dark : .light)
            let renderer = ImageRenderer(content: text)
            renderer.scale = scale
            if let image = renderer.cgImage {
                made = (image, CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale))
            }
        }
        return made
    }

    /// The run's samples played on the render server, every layer from the
    /// same numbers; `done` once the last frame is drawn.
    func fly(_ samples: [CGFloat], mode: Mode, source: YabZoom.Source, head: CGRect?, done: @escaping () -> Void) {
        let full = bounds, dimTop: CGFloat = 0.3
        let looks = samples.map { look($0, mode: mode, source: source, head: head, full: full, dim: dimTop) }
        flying = true
        if let head, let title = source.title {
            if let (image, size) = picture(source.words, type: source.type, width: title.width, lines: 2) {
                titleA.contents = image
                titleA.contentsScale = window?.backingScaleFactor ?? 2
                titleA.bounds = CGRect(origin: .zero, size: size)
            }
            if let (image, size) = picture(source.headWords, type: YabZoom.headType, width: head.width, lines: 1) {
                titleB.contents = image
                titleB.contentsScale = window?.backingScaleFactor ?? 2
                titleB.bounds = CGRect(origin: .zero, size: size)
            }
        }
        let count = looks.count
        let duration = Double(count - 1) / YabZoomSpring.rate
        let times = (0..<count).map { NSNumber(value: Double($0) / Double(max(1, count - 1))) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Set first: it covers only what is added after it.
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done() } }
        func key(_ layer: CALayer?, _ path: String, _ values: [Any]) {
            guard let layer else { return }
            let move = CAKeyframeAnimation(keyPath: path)
            move.values = values
            move.keyTimes = times
            move.duration = max(duration, 1 / YabZoomSpring.rate)
            move.calculationMode = .linear
            move.fillMode = .both
            move.isRemovedOnCompletion = false
            layer.add(move, forKey: "zoom." + path)
        }
        // Its own ground while it flies, so the list doesn't show through its words.
        grounded()
        key(clip.layer, "position", looks.map { NSValue(point: $0.rect.origin) })
        key(clip.layer, "bounds", looks.map { NSValue(rect: CGRect(origin: .zero, size: $0.rect.size)) })
        key(clip.layer, "cornerRadius", looks.map { $0.radius })
        key(clip.layer, "opacity", looks.map { $0.opacity })
        key(scaler.layer, "transform", looks.map {
            NSValue(caTransform3D: CATransform3DConcat(CATransform3DMakeScale($0.scale, $0.scale, 1), CATransform3DMakeTranslation($0.slide, 0, 0)))
        })
        key(veil.layer, "opacity", looks.map { $0.dim })
        key(cast, "shadowPath", looks.map { CGPath.rounded($0.rect.offsetBy(dx: $0.slide, dy: 0), corner: $0.radius) })
        key(cast, "shadowOpacity", looks.map { $0.shadow })
        if head != nil {
            key(titleA, "position", looks.map { NSValue(point: $0.a.origin) })
            key(titleA, "transform", looks.map { NSValue(caTransform3D: CATransform3DMakeScale($0.a.scale, $0.a.scale, 1)) })
            key(titleA, "opacity", looks.map { $0.a.opacity })
            key(titleB, "position", looks.map { NSValue(point: $0.b.origin) })
            key(titleB, "transform", looks.map { NSValue(caTransform3D: CATransform3DMakeScale($0.b.scale, $0.b.scale, 1)) })
            key(titleB, "opacity", looks.map { $0.b.opacity })
        } else {
            for title in [titleA, titleB] { Self.drop(title) }
        }
        CATransaction.commit()
    }

    /// How long the flight under way has run, by the render server's clock.
    func elapsed() -> Double? {
        guard flying, let layer = clip.layer, let move = layer.animation(forKey: "zoom.position") else { return nil }
        // Not drawn yet: it begins when this turn's changes are committed.
        guard move.beginTime > 0 else { return 0 }
        return max(0, layer.convertTime(CACurrentMediaTime(), from: nil) - move.beginTime)
    }

    /// Landed over the column: the flight's layers let go, at rest as AppKit lays them.
    func rest() {
        flying = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [clip.layer, scaler.layer, veil.layer, cast, titleA, titleB] as [CALayer?] {
            if let layer { Self.drop(layer) }
        }
        titleA.opacity = 0
        titleB.opacity = 0
        CATransaction.commit()
        unground()
    }

    /// At rest the column's own plate shows under the chat, its glass not
    /// the same as the flight's ground: crossed over, not swapped.
    private func unground() {
        CATransaction.begin()
        let fade = CABasicAnimation(keyPath: "backgroundColor")
        fade.fromValue = clip.layer?.backgroundColor
        fade.toValue = nil
        fade.duration = 0.15
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        clip.layer?.add(fade, forKey: "zoom.ground")
        clip.layer?.backgroundColor = nil
        CATransaction.commit()
    }

    /// The flight's ground under the chat before it moves.
    func holdGround() { grounded() }

    /// The flight's own ground, the column's color, under the chat: at
    /// once, as faded in the list showed through the words.
    private func grounded() {
        guard let layer = clip.layer else { return }
        var ground: CGColor?
        effectiveAppearance.performAsCurrentDrawingAppearance { ground = self.ground.cgColor }
        layer.removeAnimation(forKey: "zoom.ground")
        layer.backgroundColor = ground
    }

    private static func drop(_ layer: CALayer) {
        for key in layer.animationKeys() ?? [] where key.hasPrefix("zoom.") { layer.removeAnimation(forKey: key) }
    }
}

/// Yab's CGPath.rounded (RoundedPath.swift): the corner, or as much of it as fits.
private extension CGPath {
    static func rounded(_ rect: CGRect, corner: CGFloat) -> CGPath {
        guard !rect.isNull else { return CGMutablePath() }
        let corner = max(0, min(corner, rect.width / 2, rect.height / 2))
        return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    }
}

/// A plain view whose layer's origin is its top left, for the flight's transforms and positions.
private final class Flipped: NSView {
    override var isFlipped: Bool { true }
}

/// Layers of the flight's own, over or under the chat: nothing to click.
private final class Layers: NSView {
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        let root = CALayer()
        root.isGeometryFlipped = true
        layer = root
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct StageView<Pane: View>: NSViewRepresentable {
    let zoom: YabZoom
    let pane: Pane

    /// Another hosting view: it is told everything the column's own has.
    private func root(_ context: Context) -> AnyView {
        AnyView(pane
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .coordinateSpace(.named(YabZoom.paneSpace))
            .ignoresSafeArea()
            .environment(\.self, context.environment))
    }

    func makeNSView(context: Context) -> YabZoomStage {
        let stage = YabZoomStage(root: root(context), zoom: zoom)
        zoom.stage = stage
        dress(stage, context)
        return stage
    }

    func updateNSView(_ stage: YabZoomStage, context: Context) {
        zoom.stage = stage
        stage.host.rootView = root(context)
        dress(stage, context)
    }

    private func dress(_ stage: YabZoomStage, _ context: Context) {
        stage.ground = context.environment.yabGround ?? Palette.NS.ground
        let name: NSAppearance.Name = context.environment.colorScheme == .dark ? .darkAqua : .aqua
        if stage.appearance?.name != name { stage.appearance = NSAppearance(named: name) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: YabZoomStage, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}
