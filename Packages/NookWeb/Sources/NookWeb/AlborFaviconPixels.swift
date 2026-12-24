// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFaviconPixels.swift
//  NookWeb
//
//  Albor (owner, 19 Dec 2026): site icons sharp at the size they're drawn. Chromium's rule
//  (components/favicon_base/select_favicon_frames.cc, BSD-3): pick the source closest to the
//  pixels needed, shrink rather than stretch, and resample once to the exact pixel size
//  instead of leaving the GPU to scale the image every frame.
//

import AppKit

public enum AlborFaviconPixels {
    /// The saved copy's ceiling: enough for the largest place an icon is drawn (new tab
    /// shortcut tiles) on a Retina screen, so every smaller size is a shrink.
    public static let masterPixels = 128
    /// The size a declared icon should reach to stay sharp at 20 pt (favourite tiles) and the
    /// new tab's tiles on a 2× screen; the selection target.
    public static let targetPixels = 64

    /// One clean bitmap from a downloaded icon file: every image inside an .ico is looked at
    /// and the largest kept (a 16 px first frame is common); a vector icon (SVG, PDF) is drawn
    /// at `masterPixels`; anything over `masterPixels` is shrunk with high-quality resampling.
    /// Returns the image and its source size in pixels (`Int.max` for a vector).
    public static func master(from data: Data) -> (image: NSImage, pixels: Int)? {
        guard let source = NSImage(data: data), !source.representations.isEmpty else { return nil }
        let bitmaps = source.representations.compactMap { $0 as? NSBitmapImageRep }
        if bitmaps.isEmpty {
            // Vector: draw at the master size.
            guard let cg = draw(pixels: masterPixels, { rect in source.draw(in: rect) }) else { return nil }
            return (wrap(cg), Int.max)
        }
        guard let largest = bitmaps.max(by: { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }),
              let cg = largest.cgImage else { return nil }
        let pixels = max(largest.pixelsWide, largest.pixelsHigh)
        if pixels <= masterPixels { return (wrap(cg), pixels) }
        guard let shrunk = resample(cg, to: masterPixels) else { return nil }
        return (wrap(shrunk), pixels)
    }

    /// The icon resampled once to exactly `pixels` × `pixels` (aspect kept, centred), cached.
    /// Never enlarges past the source: a small source is returned as is and drawn with the
    /// view's own scaling.
    public static func exact(_ image: NSImage, pixels: Int) -> NSImage {
        guard pixels > 0 else { return image }
        let key = "\(ObjectIdentifier(image).hashValue)-\(pixels)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return image }
        let source = max(cg.width, cg.height)
        guard source > pixels, let out = resample(cg, to: pixels) else { return image }
        let result = wrap(out)
        cache.setObject(result, forKey: key)
        return result
    }

    /// Whether an icon is a near-black shape on nothing (a black glyph, no light or coloured part,
    /// see-through around it), so it can't be seen on a dark space. A black tile with a light glyph
    /// in it is not: that one reads as it is. Kept per image.
    public static func isDarkGlyph(_ image: NSImage) -> Bool {
        if let known = darkGlyphs.object(forKey: image) { return known.boolValue }
        let answer = measureDarkGlyph(image)
        darkGlyphs.setObject(NSNumber(value: answer), forKey: image)
        return answer
    }

    nonisolated(unsafe) private static let darkGlyphs = NSMapTable<NSImage, NSNumber>.weakToStrongObjects()

    private static func measureDarkGlyph(_ image: NSImage) -> Bool {
        let side = 24
        var rect = CGRect(origin: .zero, size: image.size)
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        var solid = 0, dark = 0
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 127 {
            solid += 1
            let alpha = Double(pixels[i + 3])
            // The brightest channel: a deep but coloured icon keeps its colour.
            if Double(max(pixels[i], pixels[i + 1], pixels[i + 2])) / alpha < 0.27 { dark += 1 }
        }
        guard solid > 0, solid < side * side * 95 / 100 else { return false }
        return Double(dark) / Double(solid) > 0.95
    }

    // MARK: - Private

    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 600
        return c
    }()

    private static func wrap(_ cg: CGImage) -> NSImage {
        let rep = NSBitmapImageRep(cgImage: cg)
        let image = NSImage(size: NSSize(width: cg.width, height: cg.height))
        image.addRepresentation(rep)
        return image
    }

    private static func resample(_ cg: CGImage, to pixels: Int) -> CGImage? {
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let scale = CGFloat(pixels) / max(w, h)
        let size = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
        return draw(pixels: pixels) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.interpolationQuality = .high
            let r = CGRect(x: (rect.width - size.width) / 2, y: (rect.height - size.height) / 2,
                           width: size.width, height: size.height)
            ctx.draw(cg, in: r)
        }
    }

    /// Draws into a square sRGB bitmap of `pixels` with a transparent background.
    private static func draw(pixels: Int, _ body: (CGRect) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        body(CGRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}
