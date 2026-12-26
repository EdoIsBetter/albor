// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLectures.swift
//  Albor
//
//  Lecture notes (owner, 24 Dec 2026): recorded into the note you are in, for as long as it takes. The words go into the
//  note's transcript as they are heard, apart from your own, each paragraph with its time. When it is over you are asked
//  whether you want a summary, study notes or both. The audio stays on this Mac for seven days, or for good when you say so.
//
//  A lecture belongs to its note: same id, `Lectures/<id>.json` beside the notes, and its audio next to it.

import AppKit
import AVFoundation
import Observation
import UniformTypeIdentifiers

struct AlborLecture: Codable, Equatable {
    enum Source: String, Codable { case microphone, tabs, call }
    var id: String
    var source: Source
    var language: String
    var started = Date()
    var seconds = 0.0
    /// Everything before this is in the note.
    var heardTo = 0.0
    var ended: Date?
    /// The audio stays until it is deleted by hand.
    var keep = false
    /// The question at the end was answered.
    var asked = false
    /// The app of a call (AlborCalls); nil in a tab.
    var app: String?
    /// What to call it in a sentence.
    var thing: String { source == .call ? "call" : "lecture" }
    /// The name the lecture gave a note that had neither name nor words.
    var named: String?
}

@MainActor @Observable
final class AlborLectures {
    static let shared = AlborLectures()

    enum Phase: Equatable { case preparing, listening, paused, finishing }
    static let keepsFor: TimeInterval = 7 * 24 * 3600
    /// Nobody has spoken for this long: it was forgotten. Longer than a break.
    static let silence: TimeInterval = 30 * 60
    static let longest: Double = 8 * 3600
    static let languageKey = "albor.lecture.language"

    private(set) var lectures: [String: AlborLecture] = [:]
    /// The one being recorded, or written out after a crash.
    private(set) var current: String?
    private(set) var phase: Phase = .preparing
    private(set) var seconds = 0.0
    /// What is being said right now, not in the note yet.
    private(set) var live = ""
    /// The AI at work on one: how far it is.
    private(set) var writing: (id: String, done: Double)?
    /// The last one written into its note; the count tells of the next.
    private(set) var written = (id: "", count: 0)
    private(set) var playing: String?
    private(set) var playedTo = 0.0

    /// Goes up when an audio file comes or goes, which nothing else tells.
    private var files = 0

    /// Listening to the tabs, but they have been silent since the start.
    private(set) var waitsForTabs = false

    @ObservationIgnored var ai: AIService?
    @ObservationIgnored private var recorder: Recorder?
    @ObservationIgnored private var paragraphs = AlborLectureParagraphs()
    /// How the note ended after the last words, to see whether someone typed there since.
    @ObservationIgnored private var tail = ""
    @ObservationIgnored private var lastWords = Date()
    @ObservationIgnored private var warnedOfQuiet = false
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var saving: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var awake: (any NSObjectProtocol)?
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var tabProcess: (() -> pid_t?)?
    @ObservationIgnored private var hush: AlborTabHush?
    @ObservationIgnored private var opened = false

    static var available: Bool { if #available(macOS 26, *) { true } else { false } }

    private static let directory: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.alborbrowser.albor", isDirectory: true)
            .appendingPathComponent("Lectures", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    /// While it is recorded, and once it is done.
    private static func raw(_ id: String) -> URL { directory.appendingPathComponent(id + ".aac") }
    private static func audio(_ id: String) -> URL { directory.appendingPathComponent(id + ".m4a") }
    private static func card(_ id: String) -> URL { directory.appendingPathComponent(id + ".json") }

    // MARK: - Starting up

    /// Once, when the first window is there: clears audio whose week is over, and finishes a lecture a crash cut off.
    func open() {
        guard !opened, Self.available else { return }
        opened = true
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file), let lecture = try? JSONDecoder().decode(AlborLecture.self, from: data) else { continue }
            lectures[lecture.id] = lecture
        }
        expire()
        // Audio whose note is gone. Not when there are no notes at all: then they may just not have been readable.
        let store = AlborNotesStore.shared
        if !store.notes.isEmpty { for id in lectures.keys where store.note(id) == nil { forget(id) } }
        if let cut = lectures.values.filter({ $0.ended == nil }).max(by: { $0.started < $1.started }) { Task { await recover(cut) } }
    }

    private func expire() {
        for lecture in lectures.values where !lecture.keep && hasAudio(lecture.id) {
            if let ended = lecture.ended, Date().timeIntervalSince(ended) > Self.keepsFor { deleteAudio(lecture.id) }
        }
    }

    func hasAudio(_ id: String) -> Bool { _ = files; return FileManager.default.fileExists(atPath: Self.audio(id).path) }

    private func change(_ id: String, now: Bool = false, _ edit: (inout AlborLecture) -> Void) {
        guard var lecture = lectures[id] else { return }
        edit(&lecture)
        guard lecture != lectures[id] else { return }
        lectures[id] = lecture
        saving[id]?.cancel()
        func write() { try? JSONEncoder().encode(lecture).write(to: Self.card(id), options: .atomic) }
        if now { write(); return }
        // After the note, which is saved within half a second: a crash in between may write some words twice, never lose them.
        saving[id] = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { write() }
        }
    }

    // MARK: - Recording

    /// One lecture to a note.
    private func takes(_ id: String) -> Bool { current == nil && lectures[id] == nil && AlborNotesStore.shared.note(id)?.transcript == nil }

    /// Records into that note, written or not yet. False when something is missing; a notice says what.
    @discardableResult
    func start(_ source: AlborLecture.Source, into id: String, place: String?, folder: String? = nil, hush: AlborTabHush? = nil, tabs: @escaping () -> pid_t?) async -> Bool {
        guard takes(id) else { return false }
        if source == .microphone, await !allowed() { return false }
        guard takes(id) else { return false }
        tabProcess = tabs
        self.hush = hush
        if source == .tabs, tabs() == nil { say("Play the lecture first", "Then start recording its tab."); return false }
        let language = UserDefaults.standard.string(forKey: Self.languageKey) ?? Locale.current.identifier(.bcp47)
        return await begin(AlborLecture(id: id, source: source, language: language), place: place, folder: folder, sound: sound(for: source))
    }

    /// Both sides of the call going on.
    func start(call app: String?, into id: String) async -> Bool {
        guard takes(id), await allowed(), takes(id) else { return false }
        let language = UserDefaults.standard.string(forKey: Self.languageKey) ?? Locale.current.identifier(.bcp47)
        return await begin(AlborLecture(id: id, source: .call, language: language, app: app), place: nil, folder: nil, sound: sound(for: .call))
    }

    /// The call plays through other processes now.
    func listenAgain() { recorder?.listenAgain() }

    private func sound(for source: AlborLecture.Source) -> (() -> AlborLectureSound?) {
        switch source {
        case .call: {
            guard let call = AlborCalls.shared.call else { return nil }
            #if DEBUG
            if let voice = AlborCalls.shared.debugVoice { return AlborCallSound(you: AlborLectureFileSound(URL(fileURLWithPath: voice)), objects: call.objects) }
            #endif
            return AlborCallSound(objects: call.objects)
        }
        case .microphone: { AlborLectureMicrophone() }
        case .tabs: { [weak self] in self?.tabProcess?().map { AlborTabSound(process: $0) } }
        }
    }

    /// The note is only touched once it records, so a start that fails leaves it exactly as it was.
    private func begin(_ lecture: AlborLecture, place: String?, folder: String?, sound: @escaping () -> AlborLectureSound?) async -> Bool {
        guard #available(macOS 26, *) else { return false }
        let store = AlborNotesStore.shared, existed = store.note(lecture.id) != nil
        current = lecture.id
        (phase, seconds, live, paragraphs, tail, lastWords, warnedOfQuiet) = (.preparing, 0, "", AlborLectureParagraphs(), "", Date(), false)
        lectures[lecture.id] = lecture
        do {
            let ears = try await ears(for: lecture)
            let recorder = try Recorder(file: Self.raw(lecture.id), ears: ears)
            hush?.begin()
            try recorder.listen(to: sound)
            self.recorder = recorder
        } catch {
            quietNoMore()
            current = nil
            lectures[lecture.id] = nil
            try? FileManager.default.removeItem(at: Self.raw(lecture.id))
            explain(error, lecture)
            return false
        }
        // The note was deleted while this got ready.
        if existed, store.note(lecture.id) == nil { discard(); return false }
        var named: String?
        if store.note(lecture.id)?.isBlank ?? true {
            named = (lecture.source == .call ? lecture.app.map { "\($0) call" } ?? "Call" : "Lecture") + ", " + Date().formatted(.dateTime.day().month(.abbreviated).hour().minute())
            store.name(lecture.id, named!, place: place, folder: folder)
        }
        store.setTranscript(lecture.id, "")
        change(lecture.id, now: true) { $0.started = Date(); $0.named = named }
        phase = .listening
        waitsForTabs = false
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Writing down a \(lecture.thing)")
        tick()
        AlborCoach.shared.used(lecture.source == .call ? .call : .lecture)   // Albor: first recording
        return true
    }

    @available(macOS 26, *)
    private func ears(for lecture: AlborLecture) async throws -> AlborLectureEars {
        let id = lecture.id
        return try await AlborLectureEars.ready(for: Locale(identifier: lecture.language), from: lecture.heardTo,
            heard: { piece in DispatchQueue.main.async { MainActor.assumeIsolated { AlborLectures.shared.heard(piece, in: id) } } },
            live: { words in DispatchQueue.main.async { MainActor.assumeIsolated { AlborLectures.shared.hearing(words, in: id) } } })
    }

    private func hearing(_ words: String, in id: String) {
        guard current == id else { return }
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if live != words { live = words }
        if !words.isEmpty { lastWords = Date(); warnedOfQuiet = false }
    }

    private func heard(_ piece: AlborLecturePiece, in id: String) {
        let store = AlborNotesStore.shared
        guard let note = store.note(id) else { return }
        let own = note.transcript ?? ""
        let joined = !tail.isEmpty && own.hasSuffix(tail)
        if let more = paragraphs.add(piece, joined: joined) {
            if more.hasPrefix("\n**"), let close = more.range(of: "** ") {
                // The first line of a transcript needs no line before it.
                let time = more[more.index(more.startIndex, offsetBy: 3)..<close.lowerBound], start = own.isEmpty || own.hasSuffix("\n") ? "" : "\n"
                store.extendTranscript(id, with: start + time + " " + more[close.upperBound...], bold: NSRange(location: start.utf16.count, length: time.utf16.count))
                tail = String((start + time + " " + more[close.upperBound...]).suffix(60))
            } else {
                store.extendTranscript(id, with: more)
                tail = String((tail + more).suffix(60))
            }
        }
        lastWords = Date()
        warnedOfQuiet = false
        change(id) { $0.heardTo = max($0.heardTo, piece.end) }
    }

    private func tick() {
        clock?.cancel()
        clock = Task {
            var beats = 0
            while !Task.isCancelled, let recorder, let id = current {
                seconds = recorder.seconds
                if waitsForTabs != recorder.silentTabs { waitsForTabs = recorder.silentTabs }
                beats += 1
                if beats % 10 == 0 { change(id) { $0.seconds = self.seconds } }
                if AlborNotesStore.shared.note(id) == nil { discard(); return }   // the note was deleted
                if phase == .listening { recorder.keepAlive(); hush?.keep() }
                if let hush, !hush.isOpen {
                    say("Recording stopped", "The lecture's tab was closed. Everything so far is saved.")
                    stop(); return
                }
                if beats % 30 == 0, let free = try? Self.directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, free < 300_000_000 {
                    say("Recording stopped", "Your Mac is almost full. Everything so far is saved.")
                    stop(); return
                }
                if recorder.silentTabs, beats == 12 { say("No sound from the tab", "Press play, or allow Albor under Screen & System Audio Recording.", settings: "Privacy_ScreenCapture") }
                let quiet = Date().timeIntervalSince(lastWords)
                if phase == .listening, quiet > Self.silence - 120, !warnedOfQuiet {
                    warnedOfQuiet = true
                    say("Still recording your \(lectures[id]?.thing ?? "lecture")", "It stops in 2 minutes unless someone talks.")
                }
                if phase == .listening, quiet > Self.silence || seconds > Self.longest { stop(); return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func pause() { guard phase == .listening else { return }; recorder?.paused = true; phase = .paused; live = ""; hush?.lift() }
    func resume() { guard phase == .paused else { return }; hush?.begin(); recorder?.paused = false; lastWords = Date(); phase = .listening }

    func stop() {
        guard let recorder, let id = current, phase != .finishing else { return }
        phase = .finishing
        clock?.cancel()
        Task {
            await recorder.stop()
            self.recorder = nil
            quietNoMore()
            await finish(id, seconds: recorder.seconds)
        }
    }

    private func finish(_ id: String, seconds: Double) async {
        // The last words reach the note through the main queue.
        await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
        if seconds == 0 {
            end()   // first: `forget` leaves alone what is still recording
            nothing(id)
            say("No sound came in", "So there was nothing to save. Check that the lecture is playing, or your microphone.")
            return
        }
        let from = Self.raw(id), to = Self.audio(id)
        let saved = await Task.detached { (try? AlborLectureFile.export(from, to: to)) != nil }.value
        if saved { try? FileManager.default.removeItem(at: from); files += 1 }
        change(id, now: true) { $0.seconds = seconds; $0.ended = Date() }
        let blank = Self.blank(AlborNotesStore.shared.note(id)?.transcript)
        if blank { change(id, now: true) { $0.asked = true }; say("No speech in this \(lectures[id]?.thing ?? "lecture")", "Its audio is in the note.") }
        end()
    }

    private static func blank(_ words: String?) -> Bool { words?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true }

    /// A recording without a second of sound leaves nothing behind. Its note goes only if the lecture named it and nothing
    /// is in it; any other just loses the empty transcript.
    private func nothing(_ id: String) {
        let store = AlborNotesStore.shared
        if let note = store.note(id), Self.blank(note.transcript) {
            if let named = lectures[id]?.named, note.name == named, Self.blank(note.text) { store.delete(id) } else { store.setTranscript(id, nil) }
        }
        forget(id)
    }

    /// The other tabs may be heard again.
    private func quietNoMore() { hush?.lift(); hush = nil }

    private func end() {
        quietNoMore()
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        (awake, current, live) = (nil, nil, "")
        clock?.cancel()
    }

    private func discard() {
        guard let recorder, let id = current else { return }
        self.recorder = nil
        end()
        Task { await recorder.stop(); forget(id) }
    }

    /// Writes down what was recorded before Albor stopped but isn't in the note yet.
    private func recover(_ lecture: AlborLecture) async {
        guard #available(macOS 26, *), current == nil else { return }
        guard AlborNotesStore.shared.note(lecture.id) != nil, let file = try? AVAudioFile(forReading: Self.raw(lecture.id)), file.length > 0 else {
            nothing(lecture.id)
            return
        }
        (current, phase, live, paragraphs, tail) = (lecture.id, .finishing, "", AlborLectureParagraphs(), "")
        let rate = file.processingFormat.sampleRate, length = Double(file.length) / rate
        if let ears = try? await ears(for: lecture), lecture.heardTo < length {
            file.framePosition = AVAudioFramePosition(lecture.heardTo * rate)
            struct Boxed: @unchecked Sendable { let file: AVAudioFile }
            let box = Boxed(file: file)
            await Task.detached {
                while box.file.framePosition < box.file.length, let buffer = AVAudioPCMBuffer(pcmFormat: box.file.processingFormat, frameCapacity: 48_000) {
                    guard (try? box.file.read(into: buffer)) != nil, buffer.frameLength > 0 else { break }
                    ears.append(buffer)
                    try? await Task.sleep(for: .milliseconds(25))   // so an hour doesn't sit in memory
                }
                await ears.finish()
            }.value
        }
        await finish(lecture.id, seconds: length)
        say("Your \(lecture.thing) is saved", "Albor closed while recording. The words up to then are in its transcript.")
    }

    // MARK: - Permission and notices

    private func allowed() async -> Bool {
        var status = AVCaptureDevice.authorizationStatus(for: .audio)
        if status == .notDetermined { status = await AVCaptureDevice.requestAccess(for: .audio) ? .authorized : .denied }
        if status == .authorized { return true }
        say("Recording needs the Microphone", "Switch on Albor there.", settings: "Privacy_Microphone")
        return false
    }

    private func explain(_ error: any Error, _ lecture: AlborLecture) {
        switch error {
        case AlborLectureSoundError.noMicrophone: say("No microphone found", "Connect one and try again.")
        case AlborLectureSoundError.noTabSound: say("Play the lecture first", "Then start recording its tab.")
        case AlborLectureSoundError.core where lecture.source == .call: say("Couldn't hear the call", "Allow Albor under Screen & System Audio Recording.", settings: "Privacy_ScreenCapture")
        case AlborLectureSoundError.core: say("Couldn't hear the tab", "Allow Albor under Screen & System Audio Recording.", settings: "Privacy_ScreenCapture")
        default:
            let name = Locale.current.localizedString(forIdentifier: lecture.language) ?? lecture.language
            say("Can't write down \(name) yet", "Pick another language, or check your internet the first time.")
        }
    }

    private func say(_ title: String, _ detail: String, settings: String? = nil) {
        AlborToastCenter.shared.post(AlborToast(
            key: "lecture", windowID: nil, leading: .icon(.mic), title: title, detail: detail, wraps: true,
            action: settings.map { pane in .init(label: "Open Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
            } },
            duration: 8))
    }

    // MARK: - The question at the end

    /// Who would write it: the AI connected in Albor, else Apple's on this Mac; nil when there is neither.
    var writerName: String? { ai?.plainProviderName ?? (AlborLectureWriter.appleReady ? "Apple's AI on this Mac" : nil) }
    var writerIsLocal: Bool { ai?.hasPlainProvider != true }

    func write(_ wish: AlborLectureWriter.Wish, for id: String) {
        guard writing == nil, let note = AlborNotesStore.shared.note(id) else { return }
        // Older lectures wrote into the note itself: not what was written from it before.
        let old = note.text.range(of: "\nTranscript\n").map { String(note.text[$0.upperBound...]) } ?? note.text
        let apart = note.transcript != nil, transcript = note.transcript ?? old
        guard AlborLectureWriter.enough(transcript) else { say("Too short to sum up", "There are only a few words in it."); return }
        writing = (id, 0)
        let ai = ai?.hasPlainProvider == true ? ai : nil, thing = lectures[id]?.thing ?? "lecture"
        writer = Task {
            let progress: @Sendable (Double) -> Void = { done in Task { @MainActor in if self.writing?.id == id { self.writing?.done = done } } }
            let text: String?
            if let ai {
                text = await AlborLectureWriter.write(wish, from: transcript, thing: thing, letters: 12_000, ask: { rules, words, _ in await ai.oneShot(system: rules, user: words, timeout: .seconds(90)) }, progress: progress)
            } else {
                text = await AlborLectureWriter.write(wish, from: transcript, thing: thing, ask: AlborLectureWriter.apple, progress: progress)
            }
            writing = nil
            guard !Task.isCancelled else { return }
            guard let text, let now = AlborNotesStore.shared.markdown(of: id) else { say("Couldn't write it", "Your transcript is still there. Try again in a moment."); return }
            // Above the person's own words.
            let heading = apart || now.contains("## Transcript\n") ? "" : "## Transcript\n"
            AlborNotesStore.shared.setMarkdown(apart && now.isEmpty ? text : text + "\n\n" + heading + now, of: id)
            written = (id, written.count + 1)
            change(id, now: true) { $0.asked = true }
        }
    }

    func stopWriting() { writer?.cancel(); writing = nil }
    func dismissQuestion(_ id: String) { change(id, now: true) { $0.asked = true } }
    func askAgain(_ id: String) { change(id, now: true) { $0.asked = false } }

    // MARK: - The audio

    @discardableResult
    func play(_ id: String, from: Double? = nil) -> Bool {
        if playing != id || player == nil {
            player?.stop()
            guard current != id, let fresh = try? AVAudioPlayer(contentsOf: Self.audio(id)) else { return false }
            (player, playing) = (fresh, id)
        }
        if let from, let player { player.currentTime = min(from, player.duration) }
        player?.play()
        Task {
            while let player, player.isPlaying, playing == id { playedTo = player.currentTime; try? await Task.sleep(for: .milliseconds(250)) }
            if playing == id, let player, !player.isPlaying, player.currentTime == 0 || player.currentTime >= player.duration { playing = nil; playedTo = 0 }
        }
        return true
    }
    func pausePlaying() { player?.pause(); playing = nil }
    func resumePlaying(_ id: String) { play(id, from: playedTo > 0 ? playedTo : nil) }

    func keep(_ id: String, _ on: Bool) {
        // Switched off after its week: it has a week from now, so it never disappears at once.
        change(id, now: true) { $0.keep = on; if !on { $0.ended = Date() } }
    }
    func goesOn(_ id: String) -> Date? { lectures[id].flatMap { $0.keep ? nil : $0.ended?.addingTimeInterval(Self.keepsFor) } }

    /// Asks where, and saves an ordinary audio file there.
    func saveAudio(_ id: String, in window: NSWindow?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Audio]
        panel.nameFieldStringValue = (AlborNotesStore.shared.note(id)?.title ?? "Lecture").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".") + ".m4a"
        let done: (NSApplication.ModalResponse) -> Void = { answer in
            guard answer == .OK, let url = panel.url else { return }
            let from = Self.audio(id)
            Task {
                let saved = await Task.detached { () -> Bool in
                    let files = FileManager.default, partial = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).m4a")
                    defer { try? files.removeItem(at: partial) }
                    do {
                        try files.copyItem(at: from, to: partial)
                        if files.fileExists(atPath: url.path) { _ = try files.replaceItemAt(url, withItemAt: partial) } else { try files.moveItem(at: partial, to: url) }
                        return true
                    } catch { return false }
                }.value
                if saved {
                    AlborToastCenter.shared.post(AlborToast(key: "lecture", windowID: nil, leading: .icon(.mic), title: "Audio saved", detail: url.lastPathComponent,
                        action: .init(label: "Show") { NSWorkspace.shared.activateFileViewerSelecting([url]) }, duration: AlborToastCenter.actionSeconds))
                } else { self.say("Couldn't save the audio", "Try another folder.") }
            }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: done) } else { panel.begin(completionHandler: done) }
    }

    func deleteAudio(_ id: String) {
        if playing == id { player?.stop(); (player, playing, playedTo) = (nil, nil, 0) }
        try? FileManager.default.removeItem(at: Self.audio(id))
        files += 1
    }

    /// The note is gone, so its audio goes too.
    func forget(_ id: String) {
        if current == id { discard(); return }
        guard lectures[id] != nil else { return }
        deleteAudio(id)
        saving[id]?.cancel()
        lectures[id] = nil
        for file in [Self.raw(id), Self.card(id)] { try? FileManager.default.removeItem(at: file) }
    }

    #if DEBUG
    /// `notes-audio:<play|stop|keep|pause|resume>`, and what came of it.
    func debugAudio(_ word: String, _ id: String) -> String {
        switch word {
        case "play": play(id, from: 5)
        case "stop": pausePlaying()
        case "keep": keep(id, lectures[id]?.keep != true)
        case "pause": pause()
        case "resume": resume()
        default: break
        }
        return "phase=\(phase) seconds=\(Int(seconds)) playing=\(playing == id) at=\(player?.currentTime ?? -1) of=\(player?.duration ?? -1) keep=\(lectures[id]?.keep ?? false) until=\(goesOn(id).map { "\($0)" } ?? "for good")"
    }

    /// A recording in place of a microphone (`lecture-file:<path>`), so it can be tried without anyone's voice.
    func debugStart(file: String, into id: String, place: String?, folder: String?) async -> Bool {
        guard takes(id) else { return false }
        // `nothing`: a source that never gives any sound.
        final class Mute: AlborLectureSound { func start(_ heard: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {}; func stop() {} }
        let mute = file == "nothing"
        guard mute || FileManager.default.fileExists(atPath: file) else { return false }
        return await begin(AlborLecture(id: id, source: .microphone, language: "en-US"), place: place, folder: folder,
                           sound: { () -> AlborLectureSound? in mute ? Mute() as AlborLectureSound : AlborLectureFileSound(URL(fileURLWithPath: file)) })
    }
    #endif
}

// MARK: - The recorder

/// Sound in, file and ears out. Everything happens on its own queue.
@available(macOS 26, *)
private final class EarsBox: @unchecked Sendable { let ears: AlborLectureEars; init(_ ears: AlborLectureEars) { self.ears = ears } }

private final class Recorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "albor.lecture", qos: .userInitiated)
    private let file: AlborLectureFile
    private let convert = AlborLectureConverter(to: AlborLectureFile.format)
    private let hear: @Sendable (AVAudioPCMBuffer) -> Void, finish: @Sendable () async -> Void
    private let lock = NSLock()
    private var _paused = false, _seconds = 0.0, lastSound = Date(), loud = false, tabs = false
    /// Main thread only.
    private var source: AlborLectureSound?, make: (() -> AlborLectureSound?)?

    @available(macOS 26, *)
    init(file url: URL, ears: AlborLectureEars) throws {
        file = try AlborLectureFile(url: url)
        let box = EarsBox(ears)
        hear = { box.ears.append($0) }
        finish = { await box.ears.finish(within: 20) }
    }

    var paused: Bool { get { lock.withLock { _paused } } set { lock.withLock { _paused = newValue; lastSound = Date() } } }
    var seconds: Double { lock.withLock { _seconds } }
    /// Listening to the tabs, and nothing but silence has come.
    var silentTabs: Bool { lock.withLock { tabs && !loud } }

    func listen(to make: @escaping () -> AlborLectureSound?) throws {
        self.make = make
        guard let source = make() else { throw AlborLectureSoundError.noTabSound }
        lock.withLock { tabs = source is AlborTabSound; lastSound = Date() }
        try source.start { [weak self] buffer in
            guard let self else { return }
            struct Boxed: @unchecked Sendable { let buffer: AVAudioPCMBuffer }
            let box = Boxed(buffer: buffer)
            queue.async { self.take(box.buffer) }
        }
        self.source = source
    }

    private func take(_ buffer: AVAudioPCMBuffer) {
        guard !lock.withLock({ lastSound = Date(); return _paused }), let sound = convert.convert(buffer) else { return }
        try? file.write(sound)
        let at = file.seconds, data = sound.floatChannelData![0]
        if !lock.withLock({ _seconds = at; return loud }), (0..<Int(sound.frameLength)).contains(where: { abs(data[$0]) > 0.0005 }) { lock.withLock { loud = true } }
        hear(sound)
    }

    /// The microphone was unplugged, the Mac woke up, the tabs' process began again: no sound comes, so it starts over.
    func keepAlive() {
        guard lock.withLock({ Date().timeIntervalSince(lastSound) > 3 }), let make else { return }
        source?.stop()
        source = nil
        try? listen(to: make)
        lock.withLock { lastSound = Date() }
    }

    /// From where it is now, at once.
    func listenAgain() {
        guard let make else { return }
        source?.stop()
        source = nil
        try? listen(to: make)
    }

    func stop() async {
        source?.stop()
        source = nil
        await withCheckedContinuation { c in queue.async { self.file.close(); c.resume() } }
        await finish()
    }
}

#if DEBUG
/// A file played into the recorder at its own speed.
private final class AlborLectureFileSound: AlborLectureSound {
    private let url: URL
    private var task: Task<Void, Never>?
    init(_ url: URL) { self.url = url }
    func start(_ heard: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let url = url
        task = Task.detached {
            guard let file = try? AVAudioFile(forReading: url) else { return }
            let began = Date(); var done = 0.0
            while !Task.isCancelled {
                let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)!
                if file.framePosition < file.length { try? file.read(into: buffer) } else { buffer.frameLength = 4096; memset(buffer.floatChannelData![0], 0, 4096 * 4) }
                done += Double(buffer.frameLength) / file.processingFormat.sampleRate
                heard(buffer)
                try? await Task.sleep(for: .seconds(max(0, done + began.timeIntervalSinceNow)))
            }
        }
    }
    func stop() { task?.cancel() }
}
#endif
