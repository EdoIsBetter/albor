// Licensed under GPL-3.0. See LICENSE.
//
//  AlborRambleHearing.swift
//  Albor
//
//  Ramble's ears (24 Dec 2026): Apple's newer on-device speech model (SpeechAnalyzer, macOS 26 and later), which
//  makes far fewer mistakes than SFSpeechRecognizer and doesn't begin again after a pause. A language it
//  doesn't know, or an older macOS, still goes through SFSpeechRecognizer in AlborRamble.
//  In English the model behind the Mac's own dictation listens along, and AlborRambleMerge takes the words it heard better.
//
//  The set-up and BufferConverter are ported from FluidVoice's AppleSpeechAnalyzerProvider.swift
//  (github.com/altic-dev/FluidVoice, GPL-3.0). Changed: the audio streams in as it is spoken, and what is heard
//  is reported while you talk. See THIRD_PARTY_NOTICES.md.

import AVFoundation
import Speech

@available(macOS 26, *)
final class AlborRambleHearing: @unchecked Sendable {
    private let analyzer: SpeechAnalyzer
    private let transcriber: SpeechTranscriber
    /// The model behind the Mac's own dictation, as a second pair of ears.
    private let second: DictationTranscriber?
    private let format: AVAudioFormat
    private let input: AsyncStream<AnalyzerInput>
    private let feed: AsyncStream<AnalyzerInput>.Continuation
    /// Used only by `append`, which one audio thread calls.
    private let converter = BufferConverter()
    private var listening: Task<String, any Error>?
    private var listeningAlong: Task<String, Never>?
    private let ahead: Ahead

    /// What is done with the words once you stop. It is done with the words so far whenever you pause for breath, so
    /// most of Apple's model's answers are there by then.
    var prepare: (@Sendable (String) async -> Void)? { didSet { ahead.prepare = prepare } }

    private init(locale: Locale, transcriber: SpeechTranscriber, second: DictationTranscriber?, format: AVAudioFormat) {
        self.transcriber = transcriber
        self.second = second
        self.format = format
        ahead = Ahead(locale: locale)
        // Kept in memory for a while, so the next Ramble starts at once.
        analyzer = SpeechAnalyzer(modules: [transcriber] + (second.map { [$0] } ?? []), options: .init(priority: .userInitiated, modelRetention: .lingering))
        (input, feed) = AsyncStream<AnalyzerInput>.makeStream()
        // A moment of silence first: the model tends to miss a word that starts right at the beginning.
        if let silence = Self.silence(0.4, format) {
            feed.yield(AnalyzerInput(buffer: silence))
            ahead.sound(silence)
        }
    }

    /// Ready to listen in `locale`, or nil when this Mac or language has no such model. One that is supported but
    /// not on this Mac yet is fetched from Apple in the background, for next time.
    static func ready(for locale: Locale) async -> AlborRambleHearing? {
        guard SpeechTranscriber.isAvailable, let known = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return nil }
        let transcriber = SpeechTranscriber(locale: known, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults, .alternativeTranscriptions], attributeOptions: [])
        let installed = await SpeechTranscriber.installedLocales.map { $0.identifier(.bcp47) }
        guard installed.contains(known.identifier(.bcp47)) else {
            Task.detached(priority: .utility) {
                try? await AssetInventory.assetInstallationRequest(supporting: [transcriber])?.downloadAndInstall()
            }
            return nil
        }
        let second = await alongside(known)
        if let second, let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber, second]) {
            return AlborRambleHearing(locale: known, transcriber: transcriber, second: second, format: format)
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return nil }
        return AlborRambleHearing(locale: known, transcriber: transcriber, second: nil, format: format)
    }

    /// The dictation model, only in English: settling what the two heard differently hasn't been measured in other languages.
    private static func alongside(_ locale: Locale) async -> DictationTranscriber? {
        guard locale.language.languageCode == .english, let known = await DictationTranscriber.supportedLocale(equivalentTo: locale) else { return nil }
        let second = DictationTranscriber(locale: known, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: [])
        guard await DictationTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == known.identifier(.bcp47) }) else {
            Task.detached(priority: .utility) {
                try? await AssetInventory.assetInstallationRequest(supporting: [second])?.downloadAndInstall()
            }
            return nil
        }
        return second
    }

    /// Starts listening. `heard` gets everything said so far, each time it changes. Audio appended before
    /// this has finished waits in line, so the first words aren't lost.
    func start(heard: @escaping @Sendable (String) -> Void) async throws {
        ahead.show = heard
        listening = Task { [transcriber, ahead] in
            var settled = ""
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                if result.isFinal {
                    settled += Self.currency(text, others: result.alternatives.map { String($0.characters) })
                    ahead.shown(settled)
                } else { ahead.shown(settled + text) }
            }
            return settled
        }
        if let second {
            AlborRambleMerge.warm()
            listeningAlong = Task { [ahead] in
                var settled = ""
                do {
                    for try await result in second.results {
                        let text = String(result.text.characters)
                        if result.isFinal { settled += text; ahead.heard(other: settled) } else { ahead.heard(other: settled + text) }
                    }
                } catch {}
                return settled
            }
        }
        try await analyzer.start(inputSequence: input)
    }

    fileprivate static func silence(_ seconds: Double, _ format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(format.sampleRate * seconds)
        guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        silence.frameLength = frames
        for part in UnsafeMutableAudioBufferListPointer(silence.mutableAudioBufferList) { part.mData.map { _ = memset($0, 0, Int(part.mDataByteSize)) } }
        return silence
    }

    /// The same for a copy that hears it all at once.
    fileprivate static func settled(_ transcriber: SpeechTranscriber) async -> String {
        var settled = ""
        do {
            for try await result in transcriber.results where result.isFinal {
                settled += currency(String(result.text.characters), others: result.alternatives.map { String($0.characters) })
            }
        } catch {}
        return settled
    }

    /// The model likes to write "$" for euros and pounds. When its other readings name one of those and none says
    /// dollars, that is what was said.
    private static func currency(_ text: String, others: [String]) -> String {
        let all = others.joined(separator: " ").lowercased()
        guard text.contains("$"), !all.contains("dollar") else { return text }
        if all.contains("€") || all.contains("euro") { return text.replacingOccurrences(of: "$", with: "€") }
        if all.contains("£") || all.contains("pound") { return text.replacingOccurrences(of: "$", with: "£") }
        return text
    }

    /// A stretch of audio from the microphone.
    func append(_ buffer: AVAudioPCMBuffer) {
        guard let converted = try? converter.convertBuffer(AlborRambleSound.mono(buffer), to: format) else { return }
        feed.yield(AnalyzerInput(buffer: converted))
        ahead.sound(converted)
    }

    /// No more audio: everything that was said, with the words the second model heard better.
    func finish() async throws -> String {
        feed.finish()
        ahead.close()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        let heard = try await listening?.value ?? ""
        guard let other = await listeningAlong?.value, !other.isEmpty else { ahead.settled(heard, nil); return heard }
        ahead.settled(heard, other)
        return await AlborRambleMerge.merged(heard, with: other)
    }

    /// Stops and drops the rest.
    func cancel() {
        feed.finish()
        ahead.stop()
        listening?.cancel()
        listeningAlong?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}

// MARK: - Ahead of time

/// Asks Apple's model about the words so far as soon as they stand still for a moment. Its answers are kept
/// (AlborRambleAnswers), so when those turn out to be all the words, there is little left to wait for.
///
/// The speech model holds its last words back, up to four seconds, until it knows whether more is coming. So whenever
/// your voice drops, and twice a second otherwise (a room can be too loud to tell), a second copy hears everything so far as if you had stopped there: 0.1 s for ten seconds of
/// talking. What it hears is only used to ask ahead; the words typed are always the first copy's.
@available(macOS 26, *)
private final class Ahead: @unchecked Sendable {
    private let locale: Locale
    init(locale: Locale) { self.locale = locale }

    private var sounds: [AVAudioPCMBuffer] = [], floor: Float = 0.01, quiet = 0.0, spoke = false
    private var again: Task<Void, Never>?, rest = Date.distantPast, last = Date.distantPast

    func sound(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard !over else { return }
        sounds.append(buffer)
        let level = Self.level(buffer), length = Double(buffer.frameLength) / buffer.format.sampleRate
        // What counts as a voice follows how quiet the room is.
        floor = level < floor ? max(level, 0.0005) : floor * 1.003
        if level > max(floor * 2.5, 0.002) { quiet = 0; spoke = true } else { quiet += length }
        guard spoke, again == nil, Date() >= rest, quiet >= 0.15 || Date().timeIntervalSince(last) >= 0.5 else { return }
        last = Date()
        spoke = false
        let sounds = sounds
        again = Task {
            let began = Date(), text = await hear(sounds)
            lock.withLock {
                again = nil
                // A quarter of the time at most, however long you talk.
                rest = Date().addingTimeInterval(Date().timeIntervalSince(began) * 3)
            }
            if !text.isEmpty { change { words = text }; shown(text, copy: true) }
        }
    }

    private func hear(_ sounds: [AVAudioPCMBuffer]) async -> String {
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .alternativeTranscriptions], attributeOptions: [])
        let analyzer = SpeechAnalyzer(modules: [transcriber], options: .init(priority: .userInitiated, modelRetention: .lingering))
        let (input, feed) = AsyncStream<AnalyzerInput>.makeStream()
        for sound in sounds { feed.yield(AnalyzerInput(buffer: sound)) }
        // You rarely stop the moment you fall silent; the ending is heard more alike with some of that after it.
        if let format = sounds.first?.format, let silence = AlborRambleHearing.silence(0.35, format) { feed.yield(AnalyzerInput(buffer: silence)) }
        feed.finish()
        async let text = AlborRambleHearing.settled(transcriber)
        do {
            try await analyzer.start(inputSequence: input)
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        } catch { await analyzer.cancelAndFinishNow() }
        return await text
    }

    /// What to show while you talk: whichever copy has heard further, and only when it says something new.
    var show: (@Sendable (String) -> Void)?
    private var first = "", copied = "", showing = ""

    func shown(_ text: String, copy: Bool = false) {
        lock.lock(); defer { lock.unlock() }
        if copy { copied = text } else { first = text }
        let best = copied.count > first.count ? copied : first
        guard best != showing, !over else { return }
        showing = best
        show?(best)
    }

    private static func level(_ buffer: AVAudioPCMBuffer) -> Float {
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum: Float = 0
        if let samples = buffer.int16ChannelData?[0] { for i in 0..<count { let x = Float(samples[i]) / 32768; sum += x * x } }
        else if let samples = buffer.floatChannelData?[0] { for i in 0..<count { sum += samples[i] * samples[i] } }
        return sqrt(sum / Float(count))
    }

    /// You stopped: no more new copies.
    func close() { lock.withLock { sounds = [] ; again?.cancel(); closed = true } }
    private var closed = false

    var prepare: (@Sendable (String) async -> Void)?
    private let lock = NSLock()
    private var words = "", others = "", asked: (String, String)?, work: Task<Void, Never>?, over = false

    func heard(other text: String) { change { others = text } }

    private func change(_ update: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        let before = (words, others)
        update()
        guard !over, !closed, before != (words, others), !words.isEmpty else { return }
        work?.cancel()
        let text = words, other = others, prepare = prepare
        asked = (text, other)
        work = Task {
            let merged = other.isEmpty ? text : await AlborRambleMerge.merged(text, with: other)
            guard !Task.isCancelled else { return }
            await prepare?(merged)
        }
    }

    /// Everything is heard: work on other words than these would only be in the way.
    func settled(_ text: String, _ other: String?) {
        lock.lock(); defer { lock.unlock() }
        over = true
        if asked.map({ $0 != (text, other ?? "") }) ?? true { work?.cancel() }
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        over = true
        sounds = []
        again?.cancel()
        work?.cancel()
    }
}

// MARK: - One channel

enum AlborRambleSound {
    /// All of a buffer's channels mixed into one. A MacBook's microphone can arrive as three (24 Dec 2026), which
    /// AVAudioConverter turns into silence, so nothing at all was heard.
    static func mono(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        let channels = Int(buffer.format.channelCount), frames = Int(buffer.frameLength)
        guard channels > 1, let from = buffer.floatChannelData,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: buffer.format.sampleRate, channels: 1, interleaved: false),
              let mixed = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(buffer.frameLength, 1)), let to = mixed.floatChannelData?[0]
        else { return buffer }
        mixed.frameLength = buffer.frameLength
        let step = buffer.stride, share = 1 / Float(channels)
        for frame in 0..<frames {
            var sum: Float = 0
            // Interleaved, each channel's pointer starts at its own sample, `stride` apart.
            for channel in 0..<channels { sum += from[channel][frame * step] }
            to[frame] = sum * share
        }
        return mixed
    }
}

// MARK: - Buffer converter (Apple's sample, as FluidVoice has it)

@available(macOS 26, *)
private final class BufferConverter {
    enum Error: Swift.Error {
        case failedToCreateConverter
        case failedToCreateConversionBuffer
        case conversionFailed(NSError?)
    }

    private var converter: AVAudioConverter?

    func convertBuffer(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let inputFormat = buffer.format
        guard inputFormat != format else { return buffer }

        if converter == nil || converter?.outputFormat != format || converter?.inputFormat != inputFormat {
            converter = AVAudioConverter(from: inputFormat, to: format)
            converter?.primeMethod = .none
        }
        guard let converter else { throw Error.failedToCreateConverter }

        let sampleRateRatio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        let frameCapacity = AVAudioFrameCount((Double(buffer.frameLength) * sampleRateRatio).rounded(.up))
        guard let conversionBuffer = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: frameCapacity) else {
            throw Error.failedToCreateConversionBuffer
        }

        var nsError: NSError?
        var bufferProcessed = false
        let status = converter.convert(to: conversionBuffer, error: &nsError) { _, inputStatusPointer in
            defer { bufferProcessed = true }
            inputStatusPointer.pointee = bufferProcessed ? .noDataNow : .haveData
            return bufferProcessed ? nil : buffer
        }
        guard status != .error else { throw Error.conversionFailed(nsError) }
        return conversionBuffer
    }
}
