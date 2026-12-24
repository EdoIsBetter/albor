// Licensed under GPL-3.0. See LICENSE.
//
//  AlborRambleMeter.swift
//  Albor
//
//  How loud the voice is, moment by moment, for Ramble's bars (24 Dec 2026). The microphone hands over a tenth of a
//  second at a time, so each piece is cut in slices of a fiftieth and played out at the speed it was spoken: every
//  syllable shows. It finds its own range between the room's hush and your voice, so a soft voice moves the bars as
//  far as a loud one.

import AVFoundation

final class AlborRambleMeter: @unchecked Sendable {
    static let slice = 0.02
    private let lock = NSLock()
    private var slices: [(time: Double, height: Double)] = []
    /// The room without a voice, and the loudest of late, in decibels.
    private var hush = -60.0, loud = -40.0
    private var start: Double?
    /// When the first sound came in, or nil before it.
    var began: Double? { lock.lock(); defer { lock.unlock() }; return start }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        slices = []; hush = -60; loud = -40; start = nil
    }

    /// One channel of sound that has just arrived.
    func add(_ buffer: AVAudioPCMBuffer, now: Double = ProcessInfo.processInfo.systemUptime) {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        let size = max(1, Int(buffer.format.sampleRate * Self.slice)), frames = Int(buffer.frameLength)
        var found: [Double] = []
        for start in stride(from: 0, to: frames, by: size) {
            let end = min(frames, start + size)
            var sum: Float = 0
            for i in start..<end { sum += data[i] * data[i] }
            found.append(20 * log10(Double((sum / Float(end - start)).squareRoot()) + 1e-7))
        }
        lock.lock(); defer { lock.unlock() }
        // Right after the piece before it, unless there was a gap.
        var time = slices.last.map { $0.time + Self.slice } ?? now
        if time < now - 0.15 || time > now + 0.3 { time = now }
        if start == nil { start = time }
        for level in found {
            // The hush drops to a quieter room soon and rises slowly; the loudest is taken at once and fades slowly.
            hush = max(-75, level < hush ? hush + (level - hush) * 0.2 : hush + 0.03)
            loud = max(level, loud - 0.04, hush + 22)
            let floor = hush + 7
            slices.append((time, min(1, max(0, (level - floor) / (loud - floor)))))
            time += Self.slice
        }
        // Twenty seconds: more than the longest strip shows.
        if slices.count > 1200 { slices.removeFirst(slices.count - 1000) }
    }

    /// The bars' height at a moment, 0...1, eased between slices; 0 when nothing was heard then.
    func height(at time: Double) -> Double {
        lock.lock(); defer { lock.unlock() }
        var sum = 0.0, weight = 0.0
        // The first slice near enough, by halving: the long strip asks this hundreds of times a frame.
        var low = 0, high = slices.count
        while low < high { let mid = (low + high) / 2; if slices[mid].time <= time - 0.04 { low = mid + 1 } else { high = mid } }
        while low < slices.count, slices[low].time < time + 0.04 {
            let near = 0.04 - abs(slices[low].time - time)
            sum += slices[low].height * near; weight += near
            low += 1
        }
        return weight > 0 ? sum / weight : 0
    }
}

/// The strip of bars Ramble shows while you talk, after Google's voice search (measured from a recording, 24 Dec 2026): a
/// row of faint dots slides to the left, and at the right each one in turn takes up a moment of your voice: it springs up
/// into a bar, a little too high, and settles. Worked out from the sound and the time alone, so it can be checked frame
/// by frame.
enum AlborRambleStrip {
    /// How long one bar listens, and so how long the strip takes to move by one. Google's is 0.12, on a far longer strip.
    static let beat = 0.15

    struct Bar: Equatable {
        /// Places from the right edge.
        var place: Double
        /// Holds a moment of voice; otherwise a faint dot.
        var lit: Bool
        /// 0...1 of the room there is above the resting pill.
        var height: Double
        /// 0 a dot, 1 its full width.
        var grown: Double
        /// 0...1, fading at both ends.
        var strength: Double
    }

    /// `count` places are in view: `ahead` dots still to come at the right, then the bars.
    static func bars(_ meter: AlborRambleMeter, now: Double, count: Int, ahead: Int = 1, bounce: Bool = true) -> [Bar] {
        let newest = (now / beat).rounded(.down), moved = now / beat - newest, began = meter.began ?? .infinity
        let fade = max(2.5, Double(count) * 0.15)
        return (-ahead..<(count - ahead + 1)).map { i in
            let born = (newest - Double(i)) * beat, age = now - born, place = Double(i + ahead) + moved
            let strength = min(1, place / (Double(ahead) - 0.2)) * min(1, max(0, (Double(count) - place) / fade))
            guard age >= 0, born >= began else { return Bar(place: place, lit: false, height: 0, grown: 0, strength: strength) }
            // It starts to rise on the first half of its sound and takes in the rest on the way up.
            let voice = loudness(meter, from: born - beat / 2, to: max(born - beat / 2 + 0.02, min(now, born + beat / 2)))
            let left = 1 - min(1, age / 0.27)
            return Bar(place: place, lit: true, height: min(1, max(0, voice * 0.82 * (bounce ? spring(age) : min(1, age / 0.15)))),
                       grown: 1 - left * left, strength: strength)
        }
    }

    /// From 0 to 1 as a spring let go: a quarter too high after a fifth of a second, a little too low, then still.
    static func spring(_ age: Double) -> Double {
        guard age > 0 else { return 0 }
        let speed = 15.6, damping = 0.4, swing = speed * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * speed * age) * (cos(swing * age) + damping * speed / swing * sin(swing * age))
    }

    /// Between the middle and the loudest of a stretch: a short syllable still shows, a click doesn't fill the bar.
    private static func loudness(_ meter: AlborRambleMeter, from: Double, to: Double) -> Double {
        let heights = (0..<5).map { meter.height(at: from + (to - from) * (Double($0) + 0.5) / 5) }
        return (heights.reduce(0, +) / 5 + (heights.max() ?? 0)) / 2
    }
}
