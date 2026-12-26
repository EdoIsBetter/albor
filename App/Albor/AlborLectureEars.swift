// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLectureEars.swift
//  Albor
//
//  Writes down a lecture as it is spoken, for hours (owner, 24 Dec 2026). Ramble's ears are made for a few sentences: they
//  keep everything in memory and hear it all again at each pause. These keep only what isn't written down yet, and hand
//  over each finished piece with its time. Apple's on-device speech model does the hearing; nothing leaves this Mac.
//
//  Nothing here knows about the app, so scripts/albor/lecture-check can run it on a file.

import AVFoundation
import Speech

/// A few words that won't change any more, and where they are in the recording, in seconds.
struct AlborLecturePiece: Equatable, Sendable {
    var text: String
    var start: Double
    var end: Double
}

// MARK: - Paragraphs

/// Puts the pieces into paragraphs, each with its time in front.
struct AlborLectureParagraphs {
    /// A silence this long begins a new paragraph.
    static let pause = 2.5
    static let enough = 60, most = 130

    private var words = 0, lastEnd = -Double.infinity, endsSentence = true

    /// What to add to the note's end, as markdown. `joined`: the note still ends with the last piece (nobody typed after it).
    mutating func add(_ piece: AlborLecturePiece, joined: Bool) -> String? {
        let text = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let new = !joined || words == 0 || piece.start - lastEnd >= Self.pause && endsSentence
            || words >= Self.enough && endsSentence || words >= Self.most
        words = (new ? 0 : words) + text.split(whereSeparator: \.isWhitespace).count
        lastEnd = piece.end
        endsSentence = text.last.map { ".?!…".contains($0) } ?? true
        return new ? "\n**\(Self.time(piece.start))** \(text)" : " " + text
    }

    /// 4:07, 1:04:07.
    static func time(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// The seconds a line begins with, or nil.
    static func seconds(at line: String) -> Double? {
        let parts = line.prefix { $0.isNumber || $0 == ":" }.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), parts.dropFirst().allSatisfy({ $0.count == 2 }) else { return nil }
        let numbers = parts.compactMap { Double($0) }
        return numbers.count == parts.count ? numbers.reduce(0) { $0 * 60 + $1 } : nil
    }
}

// MARK: - The audio file

/// The recording on disk. ADTS, so that a crash loses at most the last moments: an m4a is unreadable until it is closed.
final class AlborLectureFile: @unchecked Sendable {
    static let rate = 24_000.0
    /// What everything is turned into first: one channel, 24 kHz.
    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!

    private var file: AVAudioFile?
    private(set) var seconds = 0.0

    init(url: URL) throws {
        file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.rate,
                                                          AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000],
                               commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    func write(_ buffer: AVAudioPCMBuffer) throws {
        try file?.write(from: buffer)
        seconds += Double(buffer.frameLength) / Self.rate
    }

    func close() { file = nil }

    /// An ordinary audio file anyone can open (m4a).
    static func export(_ source: URL, to target: URL) throws {
        let from = try AVAudioFile(forReading: source)
        let partial = target.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: partial) }
        do {
            let to = try AVAudioFile(forWriting: partial, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: from.processingFormat.sampleRate,
                                                                     AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000])
            let buffer = AVAudioPCMBuffer(pcmFormat: from.processingFormat, frameCapacity: 65_536)!
            while from.framePosition < from.length {
                try from.read(into: buffer)
                if buffer.frameLength == 0 { break }
                try to.write(from: buffer)
            }
        }
        if FileManager.default.fileExists(atPath: target.path) { _ = try FileManager.default.replaceItemAt(target, withItemAt: partial) }
        else { try FileManager.default.moveItem(at: partial, to: target) }
    }
}

/// Turns sound of any kind into one kind, piece after piece without a click between them.
final class AlborLectureConverter {
    private let target: AVAudioFormat
    private var converter: AVAudioConverter?

    init(to target: AVAudioFormat) { self.target = target }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0 else { return nil }
        if buffer.format == target { return buffer }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converter?.primeMethod = .none
            converter?.downmix = true
        }
        let frames = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 64
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: frames) else { return nil }
        var given = false
        converter.convert(to: out, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : buffer
        }
        return out.frameLength > 0 ? out : nil
    }
}

// MARK: - The ears

/// One lecture's hearing. Every call comes from the recorder's own queue; `heard` and `live` come from anywhere.
@available(macOS 26, *)
final class AlborLectureEars: @unchecked Sendable {
    enum Failure: Error { case language }

    private let locale: Locale
    private let heard: @Sendable (AlborLecturePiece) -> Void
    private let live: @Sendable (String) -> Void
    private let lock = NSLock()

    private struct Turn { let analyzer: SpeechAnalyzer, feed: AsyncStream<AnalyzerInput>.Continuation, results: Task<Void, Never>, start: Task<Void, Never> }
    private var turn: Turn?
    private let format: AVAudioFormat
    private let converter: AlborLectureConverter
    /// Sound not written down yet, with its place in the recording: heard again if the model gives up half-way.
    private var waiting: [(at: Double, sound: AVAudioPCMBuffer)] = []
    private var at: Double, failures = 0, closing = false, fed = false
    private static let keeps = 120.0

    /// The languages Apple's model knows, by name.
    static func languages() async -> [Locale] { await SpeechTranscriber.supportedLocales }

    /// Ready to write in `locale`. A language that isn't on this Mac yet is fetched from Apple first.
    static func ready(for locale: Locale, from start: Double = 0, heard: @escaping @Sendable (AlborLecturePiece) -> Void,
                      live: @escaping @Sendable (String) -> Void) async throws -> AlborLectureEars {
        guard SpeechTranscriber.isAvailable, let known = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { throw Failure.language }
        let model = transcriber(known)
        let there = await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == known.identifier(.bcp47) }
        if !there { try await AssetInventory.assetInstallationRequest(supporting: [model])?.downloadAndInstall() }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [model]) else { throw Failure.language }
        return AlborLectureEars(locale: known, format: format, start: start, heard: heard, live: live)
    }

    private static func transcriber(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
    }

    private init(locale: Locale, format: AVAudioFormat, start: Double, heard: @escaping @Sendable (AlborLecturePiece) -> Void, live: @escaping @Sendable (String) -> Void) {
        (self.locale, self.format, self.heard, self.live) = (locale, format, heard, live)
        converter = AlborLectureConverter(to: format)
        at = start
        turn = begin(from: start)
    }

    private func begin(from offset: Double) -> Turn {
        let model = Self.transcriber(locale)
        let analyzer = SpeechAnalyzer(modules: [model], options: .init(priority: .userInitiated, modelRetention: .lingering))
        let (input, feed) = AsyncStream<AnalyzerInput>.makeStream()
        let results = Task { [weak self] in
            do {
                for try await result in model.results {
                    guard let self else { return }
                    let text = String(result.text.characters)
                    guard result.isFinal else { live(text); continue }
                    let start = offset + result.range.start.seconds, end = offset + result.range.end.seconds
                    lock.withLock {
                        self.waiting.removeAll { $0.at + Self.length($0.sound) <= end }
                        self.failures = 0
                    }
                    live("")
                    heard(AlborLecturePiece(text: text, start: start, end: end))
                }
            } catch { self?.failed() }
        }
        let start = Task { [weak self] in
            do { try await analyzer.start(inputSequence: input) } catch { self?.failed() }
        }
        return Turn(analyzer: analyzer, feed: feed, results: results, start: start)
    }

    private static func length(_ buffer: AVAudioPCMBuffer) -> Double { Double(buffer.frameLength) / buffer.format.sampleRate }

    /// The model stopped by itself: a new one takes over from the last words that were written down.
    private func failed() {
        lock.withLock {
            guard !closing, failures < 5 else { return }
            failures += 1
            turn?.feed.finish()
            let fresh = begin(from: waiting.first?.at ?? at)
            fed = !waiting.isEmpty
            for (_, sound) in waiting { fresh.feed.yield(AnalyzerInput(buffer: sound)) }
            turn = fresh
        }
    }

    #if DEBUG
    /// As if the model had stopped by itself.
    func breakNow() { let old = lock.withLock { turn }; failed(); Task { await old?.analyzer.cancelAndFinishNow() } }
    #endif

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let sound = converter.convert(buffer) else { return }
        lock.withLock {
            waiting.append((at, sound))
            at += Self.length(sound)
            // A long silence gives no words, so it would pile up.
            while let first = waiting.first, first.at < at - Self.keeps { waiting.removeFirst() }
            fed = true
            turn?.feed.yield(AnalyzerInput(buffer: sound))
        }
    }

    /// Writes down what is still waiting, then stops: within `limit` seconds, whatever the model does.
    func finish(within limit: Double = .infinity) async {
        guard limit < .infinity else { await wind(); return }
        let (ends, end) = AsyncStream<Void>.makeStream()
        Task { await self.wind(); end.finish() }
        let late = Task { try? await Task.sleep(for: .seconds(limit)); end.finish() }
        for await _ in ends {}
        late.cancel()
    }

    private func wind() async {
        guard let (turn, fed) = lock.withLock({ closing = true; return self.turn.map { ($0, fed) } }) else { return }
        // A model that never got any sound doesn't end by itself, it waits for some (24 Dec 2026: a lecture that couldn't be stopped).
        guard fed else {
            turn.feed.finish()
            turn.results.cancel()
            turn.start.cancel()
            Task { await turn.analyzer.cancelAndFinishNow() }
            return
        }
        await turn.start.value
        turn.feed.finish()
        do { try await turn.analyzer.finalizeAndFinishThroughEndOfInput() } catch { await turn.analyzer.cancelAndFinishNow() }
        await turn.results.value
    }
}
