// Licensed under GPL-3.0. See LICENSE.
//
//  AlborDebugFilm.swift
//  Albor
//
//  Debug builds only. Films the app's own window, so motion and Liquid Glass can be looked at
//  without Screen Recording permission. scripts/albor/cmd "film:<seconds>:<path>.mov" starts it;
//  <path>.mov.done appears when the file is closed, with the number of pictures taken.
//

#if DEBUG && os(macOS)
import AppKit
import AVFoundation

final class AlborDebugFilm: @unchecked Sendable {
    private typealias Take = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    /// Only ever asked for a window of this app: that needs no permission.
    private static let take: Take? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")
        .map { unsafeBitCast($0, to: Take.self) }

    /// Behind the lock screen WebKit takes its pages for hidden and stops drawing them.
    static let keepsPagesDrawn = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] != nil

    @MainActor static func handle(_ word: String) {
        let parts = word.split(separator: ":", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "film", let seconds = Double(parts[1]),
              let window = NSApp.windows.filter({ $0.isVisible && !($0 is NSPanel) }).max(by: { $0.frame.width < $1.frame.width })
        else {
            if parts.first == "film" { 
                let all = NSApp.windows.map { "\(type(of: $0)) \($0.frame) visible=\($0.isVisible) mini=\($0.isMiniaturized)" }
                try? ("no window; hidden=\(NSApp.isHidden)\n" + all.joined(separator: "\n")).write(toFile: String(parts.last ?? "") + ".done", atomically: true, encoding: .utf8)
            }
            return
        }
        let id = UInt32(window.windowNumber), size = window.frame.size
        let url = URL(fileURLWithPath: parts[2])
        DispatchQueue.global(qos: .userInitiated).async { film(id, size: size, seconds: seconds, to: url) }
    }

    private static func film(_ id: UInt32, size: CGSize, seconds: Double, to url: URL) {
        let done = URL(fileURLWithPath: url.path + ".done")
        try? FileManager.default.removeItem(at: url); try? FileManager.default.removeItem(at: done)
        let w = Int(size.width) / 2 * 2, h = Int(size.height) / 2 * 2
        guard let take, let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else {
            try? "failed: \(take == nil ? "no capture call" : "no writer")".write(to: done, atomically: true, encoding: .utf8); return
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 9_000_000],
        ])
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
        ])
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        let start = CACurrentMediaTime()
        var count = 0, missed = 0, next = 0.0
        while true {
            let now = CACurrentMediaTime() - start
            if now >= seconds { break }
            if now < next { Thread.sleep(forTimeInterval: next - now) }
            next += 1.0 / 30
            autoreleasepool {
                // This window alone (8), without its shadow (1).
                guard let picture = take(.null, 8, id, 1)?.takeRetainedValue(), picture.width > 1,
                      input.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { missed += 1; return }
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
                guard let buffer else { missed += 1; return }
                CVPixelBufferLockBaseAddress(buffer, [])
                let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: w, height: h, bitsPerComponent: 8,
                                        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                context?.interpolationQuality = .high
                context?.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
                CVPixelBufferUnlockBaseAddress(buffer, [])
                let time = CMTime(seconds: CACurrentMediaTime() - start, preferredTimescale: 600)
                if adaptor.append(buffer, withPresentationTime: time) { count += 1 } else { missed += 1 }
            }
        }
        input.markAsFinished()
        let closed = DispatchSemaphore(value: 0)
        writer.finishWriting { closed.signal() }
        closed.wait()
        try? "\(count) pictures, \(missed) missed, \(w)x\(h)".write(to: done, atomically: true, encoding: .utf8)
    }
}
#endif
