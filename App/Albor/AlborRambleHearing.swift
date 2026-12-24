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

    private init(transcriber: SpeechTranscriber, second: DictationTranscriber?, format: AVAudioFormat) {
        self.transcriber = transcriber
        self.second = second
        self.format = format
        // Kept in memory for a while, so the next Ramble starts at once.
        analyzer = SpeechAnalyzer(modules: [transcriber] + (second.map { [$0] } ?? []), options: .init(priority: .userInitiated, modelRetention: .lingering))
        (input, feed) = AsyncStream<AnalyzerInput>.makeStream()
        // A moment of silence first: the model tends to miss a word that starts right at the beginning.
        let frames = AVAudioFrameCount(format.sampleRate * 0.4)
        if let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) {
            silence.frameLength = frames
            for part in UnsafeMutableAudioBufferListPointer(silence.mutableAudioBufferList) { part.mData.map { _ = memset($0, 0, Int(part.mDataByteSize)) } }
            feed.yield(AnalyzerInput(buffer: silence))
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
            return AlborRambleHearing(transcriber: transcriber, second: second, format: format)
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return nil }
        return AlborRambleHearing(transcriber: transcriber, second: nil, format: format)
    }

    /// The dictation model, only in English: settling what the two heard differently hasn't been measured in other languages.
    private static func alongside(_ locale: Locale) async -> DictationTranscriber? {
        guard locale.language.languageCode == .english, let known = await DictationTranscriber.supportedLocale(equivalentTo: locale) else { return nil }
        let second = DictationTranscriber(locale: known, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [], attributeOptions: [])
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
        listening = Task { [transcriber] in
            var settled = ""
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                if result.isFinal {
                    settled += Self.currency(text, others: result.alternatives.map { String($0.characters) })
                    heard(settled)
                } else { heard(settled + text) }
            }
            return settled
        }
        if let second {
            AlborRambleMerge.warm()
            listeningAlong = Task {
                var settled = ""
                do { for try await result in second.results where result.isFinal { settled += String(result.text.characters) } } catch {}
                return settled
            }
        }
        try await analyzer.start(inputSequence: input)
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
    }

    /// No more audio: everything that was said, with the words the second model heard better.
    func finish() async throws -> String {
        feed.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        let heard = try await listening?.value ?? ""
        guard let other = await listeningAlong?.value, !other.isEmpty else { return heard }
        return await AlborRambleMerge.merged(heard, with: other)
    }

    /// Stops and drops the rest.
    func cancel() {
        feed.finish()
        listening?.cancel()
        listeningAlong?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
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
