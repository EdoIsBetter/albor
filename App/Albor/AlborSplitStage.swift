// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSplitStage.swift
//  Albor
//
//  Draws the panes on their way (AlborSplitFlight) over the row and the cards, on a thread of its own.
//  Every split change lays pages and toolbars out again on the main thread, which held up a flight drawn
//  there and bunched its pace into a few jumps. Here each frame asks the clock where everything is.
//

import AppKit
import Metal
import QuartzCore

/// A value on its way: worked out from the time, so a late frame is in the right place.
nonisolated struct AlborSpring {
    struct Pace {
        var response = 0.3, damping = 1.0, delay = 0.0

        /// How long it takes to come within `part` of the way.
        func settles(within part: Double = 0.001) -> Double {
            let one = AlborSpring(from: 0, to: 1, speed: 0, start: 0, pace: self)
            var t = delay + response * 3
            while t > delay, abs(one.at(t).value - 1) < part { t -= 0.004 }
            return t + 0.004
        }
    }

    var from: Double, to: Double, speed = 0.0, start = 0.0, pace = Pace()

    init(_ value: Double) { from = value; to = value }
    init(from: Double, to: Double, speed: Double, start: Double, pace: Pace) {
        (self.from, self.to, self.speed, self.start, self.pace) = (from, to, speed, start, pace)
    }

    func at(_ time: Double) -> (value: Double, speed: Double) {
        let t = time - start - pace.delay
        guard t > 0 else { return (from, from == to ? 0 : speed) }
        let w = 2 * .pi / pace.response, x = from - to
        if pace.damping >= 1 {
            let b = speed + w * x, e = exp(-w * t)
            return (to + (x + b * t) * e, (b - w * (x + b * t)) * e)
        }
        let d = pace.damping * w, wd = w * (1 - pace.damping * pace.damping).squareRoot()
        let b = (speed + d * x) / wd, e = exp(-d * t)
        let value = e * (x * cos(wd * t) + b * sin(wd * t))
        return (to + value, -d * value + e * wd * (b * cos(wd * t) - x * sin(wd * t)))
    }

    /// From where it is, at the speed it has.
    mutating func go(to target: Double, _ pace: Pace, now: Double) {
        guard target != to else { return }
        let here = at(now)
        self = AlborSpring(from: here.value, to: target, speed: here.speed, start: now, pace: pace)
    }
}

final class AlborSplitStage: NSView {
    /// What a flight looks like: its toolbar over its page.
    struct Look {
        var page: CGImage?
        var bar: CGImage?
        var icon: CGImage?
        var barHeight: CGFloat = 0
        /// Only its top is there, at its width (after a relaunch).
        var isSmall = false
        var ground = NSColor.black
        var edge: NSColor?
        var radii: (small: CGFloat, card: CGFloat) = (0, 0)
        var isNew = false
    }

    private let drawing = AlborSplitDrawing()

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func makeBackingLayer() -> CALayer { drawing.layer }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        fit()
        if window == nil { drawing.clear() }
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); fit() }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); fit() }

    private func fit() {
        guard let window, bounds.width > 0 else { return }
        drawing.fit(bounds.size, scale: window.backingScaleFactor, space: window.colorSpace?.cgColorSpace)
    }

    var isReady: Bool { drawing.isReady && window != nil && bounds.width > 0 }

    /// Puts one up, still; `shown` once all that are up are on screen.
    func put(_ id: UUID, _ look: Look, card: CGRect, small: CGRect, open: Double, bends: Bool) {
        let space = window?.colorSpace
        func rgba(_ color: NSColor?) -> SIMD4<Float> {
            guard let color else { return .zero }
            var found = SIMD4<Float>.zero
            effectiveAppearance.performAsCurrentDrawingAppearance {
                guard let c = color.usingColorSpace(space ?? .sRGB) else { return }
                let a = Float(c.alphaComponent)
                found = SIMD4(Float(c.redComponent) * a, Float(c.greenComponent) * a, Float(c.blueComponent) * a, a)
            }
            return found
        }
        drawing.put(id, look, ground: rgba(look.ground), edge: rgba(look.edge), card: card, small: small, open: open, bends: bends)
    }
    func whenShown(_ ids: [UUID], then: @escaping @MainActor () -> Void) { drawing.whenShown(ids, then: then) }
    /// Sends it on; without a pace it is there at once.
    func send(_ id: UUID, card: CGRect? = nil, small: CGRect? = nil, open: Double? = nil, bends: Bool? = nil, held: Bool? = nil, _ pace: AlborSpring.Pace? = nil) {
        drawing.send(id, card: card, small: small, open: open, bends: bends, held: held, pace)
    }
    func fade(_ id: UUID, after delay: Double = 0, over duration: Double) { drawing.fade(id, delay: delay, duration: duration) }
}

/// The drawing itself. Its state is behind a lock: told from the main thread, read on its own.
nonisolated private final class AlborSplitDrawing: NSObject, CAMetalDisplayLinkDelegate, @unchecked Sendable {
    /// As in AlborGenie.metal.
    private struct Sheet {
        var card = SIMD4<Float>.zero, small = SIMD4<Float>.zero, shape = SIMD4<Float>.zero, look = SIMD4<Float>.zero, page = SIMD4<Float>.zero
        var ground = SIMD4<Float>.zero, edge = SIMD4<Float>.zero, more = SIMD4<Float>.zero, view = SIMD4<Float>.zero, quad = SIMD4<Float>.zero
    }

    private struct Flight {
        var look: AlborSplitStage.Look
        var ground: SIMD4<Float>, edge: SIMD4<Float>
        var card: [AlborSpring], small: [AlborSpring], open: AlborSpring
        var held = AlborSpring(0)
        var bends: Bool
        var textures: (page: MTLTexture?, bar: MTLTexture?, icon: MTLTexture?)?
        var isShown = false
        var fades: (start: Double, duration: Double)?
        let order: Int
    }

    private struct Kit {
        let device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState, blank: MTLTexture

        init?() {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else { return nil }
            let look = MTLRenderPipelineDescriptor()
            look.vertexFunction = library.makeFunction(name: "alborSheetVertex")
            look.fragmentFunction = library.makeFunction(name: "alborSheetFragment")
            let target = look.colorAttachments[0]!
            target.pixelFormat = .bgra8Unorm
            target.isBlendingEnabled = true
            target.sourceRGBBlendFactor = .one
            target.sourceAlphaBlendFactor = .one
            target.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            guard let pipeline = try? device.makeRenderPipelineState(descriptor: look),
                  let blank = device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)) else { return nil }
            (self.device, self.queue, self.pipeline, self.blank) = (device, queue, pipeline, blank)
        }
    }

    // Made once for all windows, ahead of the first flight.
    private static let kit = Kit()
    private static let work = DispatchQueue(label: "org.alborbrowser.split-pictures", qos: .userInteractive)
    private static let loop: RunLoop = {
        final class Box: @unchecked Sendable { var loop: RunLoop! }
        let box = Box(), ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            box.loop = RunLoop.current
            box.loop.add(NSMachPort(), forMode: .common)
            ready.signal()
            while true { RunLoop.current.run(mode: .default, before: .distantFuture) }
        }
        thread.name = "Albor split flights"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return box.loop
    }()

    let layer = CAMetalLayer()
    private let lock = NSRecursiveLock()
    private var flights: [UUID: Flight] = [:]
    private var waiting: [(ids: Set<UUID>, then: @MainActor () -> Void)] = []
    private var link: CAMetalDisplayLink?
    private var size = CGSize.zero
    private var scale: CGFloat = 2
    private var space = CGColorSpace(name: CGColorSpace.sRGB)!
    private var count = 0
    #if DEBUG
    private var frames: [Double] = []
    #endif

    override init() {
        super.init()
        layer.isOpaque = false
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        layer.maximumDrawableCount = 3
        Self.work.async { _ = Self.kit; _ = Self.loop }
    }

    var isReady: Bool { Self.kit != nil }

    func fit(_ size: CGSize, scale: CGFloat, space: CGColorSpace?) {
        lock.withLock {
            self.size = size
            self.scale = scale
            if let space { self.space = space }
        }
        layer.contentsScale = scale
        layer.colorspace = space
        layer.device = Self.kit?.device
        layer.drawableSize = CGSize(width: size.width * scale, height: size.height * scale)
    }

    func clear() {
        lock.withLock {
            flights = [:]
            waiting = []
            stop()
        }
    }

    func put(_ id: UUID, _ look: AlborSplitStage.Look, ground: SIMD4<Float>, edge: SIMD4<Float>, card: CGRect, small: CGRect, open: Double, bends: Bool) {
        let space = lock.withLock {
            count += 1
            flights[id] = Flight(look: look, ground: ground, edge: edge, card: Self.springs(card), small: Self.springs(small), open: AlborSpring(open), bends: bends, order: count)
            return self.space
        }
        let turn = lock.withLock { count }
        // The pictures go to the graphics card away from the main thread; until then it isn't drawn.
        Self.work.async { [weak self] in
            let textures = (Self.texture(look.page, space), Self.texture(look.bar, space), Self.texture(look.icon, space))
            guard let self else { return }
            self.lock.withLock {
                guard self.flights[id]?.order == turn else { return }
                self.flights[id]?.textures = textures
                self.start()
            }
        }
    }

    func whenShown(_ ids: [UUID], then: @escaping @MainActor () -> Void) {
        let isShown = lock.withLock {
            let left = Set(ids.filter { flights[$0].map { !$0.isShown } ?? false })
            if !left.isEmpty { waiting.append((left, then)) }
            return left.isEmpty
        }
        if isShown { DispatchQueue.main.async(execute: then) }
        // Off screen nothing is drawn, and it goes on all the same.
        else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.shown(ids) } }
    }

    private func shown(_ ids: [UUID]) {
        let ready: [@MainActor () -> Void] = lock.withLock {
            for id in ids { flights[id]?.isShown = true }
            for index in waiting.indices { waiting[index].ids.subtract(ids) }
            let done = waiting.filter(\.ids.isEmpty).map(\.then)
            waiting.removeAll(where: \.ids.isEmpty)
            return done
        }
        if !ready.isEmpty { DispatchQueue.main.async { ready.forEach { $0() } } }
    }

    func send(_ id: UUID, card: CGRect?, small: CGRect?, open: Double?, bends: Bool?, held: Bool?, _ pace: AlborSpring.Pace?) {
        lock.withLock {
            guard var flight = flights[id] else { return }
            let now = CACurrentMediaTime()
            func move(_ springs: inout [AlborSpring], _ rect: CGRect) {
                let to = Self.springs(rect)
                for index in springs.indices { if let pace { springs[index].go(to: to[index].to, pace, now: now) } else { springs[index] = to[index] } }
            }
            if let card { move(&flight.card, card) }
            if let small { move(&flight.small, small) }
            if let open { if let pace { flight.open.go(to: open, pace, now: now) } else { flight.open = AlborSpring(open) } }
            if let held { flight.held.go(to: held ? 1 : 0, pace ?? .init(), now: now) }
            if let bends { flight.bends = bends }
            flight.fades = nil
            flights[id] = flight
            start()
        }
    }

    func fade(_ id: UUID, delay: Double, duration: Double) {
        lock.withLock {
            flights[id]?.fades = (CACurrentMediaTime() + delay, duration)
            start()
        }
    }

    // MARK: Each frame

    private func start() {
        guard link == nil, size.width > 0 else { return }
        let link = CAMetalDisplayLink(metalLayer: layer)
        link.delegate = self
        link.preferredFrameLatency = 1
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        self.link = link
        nonisolated(unsafe) let new = link
        Self.loop.perform { new.add(to: .current, forMode: .default) }
        CFRunLoopWakeUp(Self.loop.getCFRunLoop())
        #if DEBUG
        frames = []
        #endif
    }

    private func stop() {
        guard let old = link else { return }
        link = nil
        nonisolated(unsafe) let last = old
        Self.loop.perform { last.invalidate() }
        CFRunLoopWakeUp(Self.loop.getCFRunLoop())
        #if DEBUG
        let gaps = zip(frames.dropFirst(), frames).map { ($0 - $1) * 1000 }
        if let worst = gaps.max() { NSLog("ALBOR flight: %d frames, mean %.1f ms, worst %.1f ms, over 20 ms: %d", frames.count, gaps.reduce(0, +) / Double(gaps.count), worst, gaps.filter { $0 > 20 }.count) }
        #endif
    }

    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        guard let kit = Self.kit, let buffer = kit.queue.makeCommandBuffer() else { return }
        let time = update.targetPresentationTimestamp
        var sheets: [(Sheet, Flight)] = [], ids: [UUID] = []
        let isLast: Bool = lock.withLock {
            guard link === self.link else { return false }
            for (id, flight) in flights { if let fades = flight.fades, time >= fades.start + fades.duration { flights[id] = nil } }
            for (id, flight) in flights.sorted(by: { $0.value.order < $1.value.order }) where flight.textures != nil {
                sheets.append((sheet(flight, time), flight))
                if !flight.isShown { ids.append(id) }
            }
            #if DEBUG
            frames.append(time)
            #endif
            return flights.isEmpty
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = update.drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(kit.pipeline)
        for (sheet, flight) in sheets {
            var sheet = sheet
            encoder.setVertexBytes(&sheet, length: MemoryLayout<Sheet>.stride, index: 0)
            encoder.setFragmentBytes(&sheet, length: MemoryLayout<Sheet>.stride, index: 0)
            encoder.setFragmentTexture(flight.textures?.page ?? kit.blank, index: 0)
            encoder.setFragmentTexture(flight.textures?.bar ?? kit.blank, index: 1)
            encoder.setFragmentTexture(flight.textures?.icon ?? kit.blank, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        encoder.endEncoding()
        if !ids.isEmpty {
            let new = ids
            update.drawable.addPresentedHandler { [weak self] _ in self?.shown(new) }
        }
        buffer.present(update.drawable)
        buffer.commit()
        // The empty frame just drawn stays; nothing runs until the next flight.
        if isLast { lock.withLock { if flights.isEmpty { stop() } } }
    }

    private func sheet(_ flight: Flight, _ time: Double) -> Sheet {
        func now(_ springs: [AlborSpring]) -> SIMD4<Float> {
            SIMD4(Float(springs[0].at(time).value), Float(springs[1].at(time).value), Float(springs[2].at(time).value), Float(springs[3].at(time).value))
        }
        let look = flight.look
        let card = now(flight.card), small = now(flight.small)
        let s = Float(min(1, max(0, flight.open.at(time).value))), held = Float(min(1, max(0, flight.held.at(time).value)))
        let bar = min(Float(look.barHeight), card.w), from = bar / max(1, card.w)
        // A thumbnail is the top of the page, without its toolbar.
        let crop = min(1 - from, card.z * small.w / max(1, small.z) / max(1, card.w))
        var alpha: Float = look.isNew ? min(1, s * 12) : 1
        if let fades = flight.fades { alpha *= Float(1 - min(1, max(0, (time - fades.start) / max(0.001, fades.duration)))) }
        var sheet = Sheet()
        sheet.card = card
        sheet.small = small
        sheet.shape = SIMD4(s, flight.bends ? 1 : 0, from, crop)
        sheet.look = SIMD4(Float(look.radii.small) * (1 - held) + Float(look.radii.card) * held, Float(look.radii.card), bar, alpha)
        if let page = look.page {
            let width = Float(page.width), height = Float(page.height)
            let k = look.isSmall ? card.z / width : max(card.z / width, (card.w - bar) / height)
            sheet.page = SIMD4((card.z - width * k) / 2, width * k, height * k, 1)
        }
        sheet.ground = flight.ground
        sheet.edge = look.page == nil ? flight.edge : .zero
        // Lifted on the way and in hand, flat at either end.
        sheet.more = SIMD4(min(0.28, 4 * s * (1 - s)) + 0.28 * held * (1 - s), look.bar == nil ? 0 : 1, look.icon == nil ? 0 : 1, Float(scale))
        sheet.view = SIMD4(Float(size.width), Float(size.height), 0, 0)
        let low = SIMD2(min(card.x, small.x), min(card.y, small.y)) - 40
        let high = SIMD2(max(card.x + card.z, small.x + small.z), max(card.y + card.w, small.y + small.w)) + 40
        sheet.quad = SIMD4(low.x, low.y, high.x - low.x, high.y - low.y)
        return sheet
    }

    private static func springs(_ rect: CGRect) -> [AlborSpring] {
        [rect.minX, rect.minY, rect.width, rect.height].map { AlborSpring(Double($0)) }
    }

    /// With smaller copies of itself, so it stays clean while it shrinks.
    private static func texture(_ image: CGImage?, _ space: CGColorSpace) -> MTLTexture? {
        guard let image, let kit, image.width > 0, image.height > 0 else { return nil }
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: true)
        guard let data = context.data, let texture = kit.device.makeTexture(descriptor: about) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: width * 4)
        if texture.mipmapLevelCount > 1, let buffer = kit.queue.makeCommandBuffer(), let encoder = buffer.makeBlitCommandEncoder() {
            encoder.generateMipmaps(for: texture)
            encoder.endEncoding()
            buffer.commit()
        }
        return texture
    }
}
