// Licensed under GPL-3.0. See LICENSE.
//
//  FilmGrain.swift
//  NookUI
//
//  The four noise textures of a space theme (grain, sand, denim, tweed): each made once with
//  Core Image as black and white specks of varying alpha, so tiling it over a color adds texture
//  without graying the color, and drawn one texture pixel to one screen pixel.
//

import CoreImage
#if os(macOS)
import AppKit
#endif
import Foundation
import SwiftUI
import NookTabsCore

extension SpaceTheme.Overlay {
    /// The colourways' own materials (AlborTexture-weave, twill, wool, paper).
    var isAlborMaterial: Bool {
        switch self {
        case .weave, .twill, .wool, .paper: true
        case .grain, .sand, .denim, .tweed, .diamond, .linen: false
        }
    }
}

public struct FilmGrain: View {
    let opacity: Double
    let overlay: SpaceTheme.Overlay
    let blend: BlendMode
    let scale: CGFloat?
    @Environment(\.displayScale) private var displayScale
    @State private var tile: CGImage?

    /// `scale` overrides the display's backing scale, so a noise pixel lands on a screen pixel;
    /// an export rendered at 2x passes 2. A theme's chrome passes `.normal`.
    public init(opacity: Double, overlay: SpaceTheme.Overlay = .grain, blend: BlendMode = .softLight, scale: CGFloat? = nil) {
        self.opacity = opacity
        self.overlay = overlay
        self.blend = blend
        self.scale = scale
    }

    public var body: some View {
        Group {
            // Albor (15 Dec 2026, after Zigzag): the tile is made on first use, where it is drawn, not by a
            // `.task`: the window chrome never ran the task, so its grain never appeared.
            if let tile = tile ?? Self.cache.tileNow(overlay) {
                // Albor: one texture pixel to two screen pixels on a Retina display. At one to one
                // the four textures were the same faint fuzz, and picking one seemed to do nothing.
                Image(decorative: tile, scale: scale ?? (overlay == .grain || overlay.isAlborMaterial ? displayScale : max(1, displayScale / 2)))
                    .resizable(resizingMode: .tile)
                    .blendMode(blend)
                    .opacity(opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: overlay) { tile = await Self.cache.load(overlay) }
    }

    /// Textures are made off the main thread, once each; nothing draws until one is ready.
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var tiles: [SpaceTheme.Overlay: CGImage] = [:]

        func tile(_ overlay: SpaceTheme.Overlay) -> CGImage? {
            lock.lock(); defer { lock.unlock() }
            return tiles[overlay]
        }

        /// The tile, made right here when it is not made yet (they are small, and made once).
        func tileNow(_ overlay: SpaceTheme.Overlay) -> CGImage? {
            if let cached = tile(overlay) { return cached }
            guard let made = FilmGrain.make(overlay) else { return nil }
            lock.lock(); tiles[overlay] = made; lock.unlock()
            return made
        }

        func load(_ overlay: SpaceTheme.Overlay) async -> CGImage? {
            if let cached = tile(overlay) { return cached }
            let made = await Task.detached(priority: .utility) { FilmGrain.make(overlay) }.value
            if let made { lock.lock(); tiles[overlay] = made; lock.unlock() }
            return made
        }
    }

    private static let cache = Cache()

    /// Makes a texture ahead of drawing (debug renders, which run no `.task`). True when it exists.
    /// The tile itself, for a swatch.
    static func image(_ overlay: SpaceTheme.Overlay) -> CGImage? { cache.tileNow(overlay) }

    public static func prepare(_ overlay: SpaceTheme.Overlay) async -> Bool { await cache.load(overlay) != nil }
    public static func isReady(_ overlay: SpaceTheme.Overlay) -> Bool { cache.tile(overlay) != nil }

    // Texture sizes follow Arc's assets (grain 155, sand 96, denim 300, tweed 128) at 2x.
    nonisolated fileprivate static func make(_ overlay: SpaceTheme.Overlay) -> CGImage? {
        // Albor (15 Dec 2026, owner): the grain is Zigzag's (Spaces/Zigzag), in place of Arc's tile.
        #if os(macOS)
        if overlay == .grain, let tile = MaterialImages.grainImage { return tile }
        #endif
        if let tile = fromAsset(overlay) { return tile }
        return generate(overlay)
    }

    /// Albor (28 Nov 2026): the textures are tiles in the app's assets (AlborTexture-<name>).
    /// Each is turned into light and dark specks around its own average brightness, so it adds
    /// texture without greying the space colour; the grain tile is already specks.
    nonisolated private static func fromAsset(_ overlay: SpaceTheme.Overlay) -> CGImage? {
        #if os(macOS)
        guard let image = NSImage(named: "AlborTexture-\(overlay.rawValue)"),
              let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        // The materials are already specks around a middle grey, drawn at two pixels a point.
        if overlay == .grain || overlay.isAlborMaterial { return source }
        let w = source.width, h = source.height, rowBytes = w * 4
        var px = [UInt8](repeating: 0, count: rowBytes * h)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: rowBytes,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Brightness over a neutral mid grey where the tile is see-through.
        var lum = [Double](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            let a = Double(px[i * 4 + 3]) / 255
            let l = (0.299 * Double(px[i * 4]) + 0.587 * Double(px[i * 4 + 1]) + 0.114 * Double(px[i * 4 + 2])) / 255
            lum[i] = l + (1 - a) * 0.5   // premultiplied: add the grey behind
        }
        let mean = lum.reduce(0, +) / Double(lum.count)
        let spread = lum.map { abs($0 - mean) }.sorted()[Int(Double(lum.count - 1) * 0.98)]
        guard spread > 0.001 else { return nil }
        for i in 0..<(w * h) {
            let d = (lum[i] - mean) / spread
            let alpha = min(1, abs(d))
            let v = d > 0 ? alpha : 0
            px[i * 4] = UInt8(v * 255); px[i * 4 + 1] = px[i * 4]; px[i * 4 + 2] = px[i * 4]
            px[i * 4 + 3] = UInt8(alpha * 255)
        }
        return ctx.makeImage()
        #else
        return nil
        #endif
    }

    nonisolated private static func generate(_ overlay: SpaceTheme.Overlay) -> CGImage? {
        let size: Int
        let gray: CIImage
        guard let infinite = CIFilter(name: "CIRandomGenerator")?.outputImage else { return nil }
        // One tile of noise repeated forever: a blur of it is periodic, so the cropped center tiles seamlessly.
        func wrapped(_ size: Int) -> CIImage {
            infinite.cropped(to: CGRect(x: 0, y: 0, width: size, height: size)).applyingFilter("CIAffineTile")
        }
        let random = infinite
        switch overlay {
        case .grain:
            size = 256
            gray = random.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.35])
        case .sand, .weave, .twill, .wool, .paper:
            // Clumped speckle: noise blurred a little, then pushed back to full contrast.
            size = 192
            gray = wrapped(size)
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 0.8])
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 3])
        case .denim:
            // A diagonal twill: noise smeared along 45 degrees.
            size = 300
            gray = wrapped(size)
                .applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: 5, kCIInputAngleKey: Double.pi / 4])
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 3.5])
        case .diamond, .linen:
            size = 128
            gray = random.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.2])
        case .tweed:
            // A woven check: two stripe sets crossed, roughened by noise. 4 px stripes divide the tile.
            size = 128
            let stripes = CIFilter(name: "CIStripesGenerator", parameters: [
                "inputWidth": 4, "inputSharpness": 0.8,
                "inputColor0": CIColor(red: 1, green: 1, blue: 1), "inputColor1": CIColor(red: 0, green: 0, blue: 0),
            ])?.outputImage ?? random
            let across = stripes.transformed(by: CGAffineTransform(rotationAngle: .pi / 2))
            let weave = stripes.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: across])
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.4])
            let rough = random.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.2])
            gray = weave.applyingFilter("CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: rough])
                .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: 0.35, kCIInputContrastKey: 1.5])
        }
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        let rowBytes = size * 4
        var pixels = [UInt8](repeating: 0, count: rowBytes * size)
        CIContext(options: [.useSoftwareRenderer: false]).render(
            gray.cropped(to: rect).settingAlphaOne(in: rect), toBitmap: &pixels, rowBytes: rowBytes, bounds: rect,
            format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        // Above middle gray becomes white, below black, with alpha growing away from the middle.
        for i in stride(from: 0, to: pixels.count, by: 4) {
            var g = Double(pixels[i]) / 255
            if overlay == .denim {
                // Albor: a 45° twill, 6 px a repeat (300 divides by 6, so it tiles), under the streaks.
                let x = (i / 4) % size, y = (i / 4) / size
                let twill: Double = (x + y) % 6 < 2 ? 0.95 : ((x + y) % 6 < 3 ? 0.6 : 0.2)
                g = g * 0.45 + twill * 0.55
            }
            let alpha = min(1, abs(g - 0.5) * 2)
            let value = g > 0.5 ? alpha : 0
            pixels[i] = UInt8(value * 255); pixels[i + 1] = pixels[i]; pixels[i + 2] = pixels[i]
            pixels[i + 3] = UInt8(alpha * 255)
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)
        return provider.flatMap {
            CGImage(
                width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }
}
