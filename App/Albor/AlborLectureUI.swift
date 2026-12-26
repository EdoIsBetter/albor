// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLectureUI.swift
//  Albor
//
//  What you see of a lecture (24 Dec 2026): the card at the foot of a note that starts one, the one that follows it
//  (recording, the question at the end, the audio), and the small red dot with the time in the toolbar while you browse.

import SwiftUI
import AppKit
import NookDesign
import NookUI
import NookWeb
import YabDesign
import AlborYabPanel
import WebKit

/// The Mac's own red for recording; Albor's `bad` means something went wrong.
private let recordingRed = Color(nsColor: .systemRed)

// MARK: - Start

/// The card that starts a lecture in this note: where it is heard, in what language, and Start.
struct AlborLectureSetup: View {
    /// The tab to listen to; nil for the room.
    let start: (AlborLecture.Source, UUID?) -> Void
    let close: () -> Void
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var tab: UUID?
    @AppStorage("albor.lecture.source") private var source = AlborLecture.Source.microphone
    @AppStorage(AlborLectures.languageKey) private var language = Locale.current.identifier(.bcp47)
    @State private var languages: [(id: String, name: String)] = []
    @State private var keys: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Record a lecture").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                Button(action: close) { AlborNotesSymbol("xmark", size: 11) }
                    .buttonStyle(.yab(.quiet, .small, icon: .round))
                    .accessibilityLabel("Close")
            }
            HStack(spacing: 6) {
                Menu {
                    Picker("Sound From", selection: Binding(get: { source == .tabs ? chosen?.id : nil }, set: { pick($0) })) {
                        Label("This Room", systemImage: "mic").tag(UUID?.none)
                        Section(tabs.isEmpty ? "Play the lecture in a tab to pick it" : "Tabs") {
                            ForEach(tabs) { Label(Self.short($0.title, 48), systemImage: "macwindow").tag(Optional($0.id)) }
                        }
                    }
                    .pickerStyle(.inline).labelsHidden()
                } label: {
                    choice(chosen != nil ? "macwindow" : "mic", chosen.map { Self.short($0.title, 20) } ?? "This room")
                }
                .help(chosen?.title ?? "This room")
                .fixedSize()
                .accessibilityLabel("Sound from")
                Menu {
                    Picker("Language", selection: $language) { ForEach(languages, id: \.id) { Text($0.name).tag($0.id) } }.pickerStyle(.inline).labelsHidden()
                } label: {
                    choice("globe", Locale.current.localizedString(forLanguageCode: language) ?? name(language))
                }
                .accessibilityLabel("Language")
            }
            .menuStyle(.button)
            .buttonStyle(.yab(.secondary, .regular, capsule: true))
            .menuIndicator(.hidden)
            HStack(spacing: 8) {
                Text(chosen == nil ? "Ask before you record someone." : "Other tabs stay muted while it records.").font(.system(size: 13)).foregroundStyle(YabDesign.Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Start") { start(chosen == nil ? .microphone : .tabs, chosen?.id) }
                    .buttonStyle(.yab(.secondary, .regular, capsule: true))
                    .disabled(AlborLectures.shared.current != nil)
            }
        }
        .focusable(false)
        .modifier(AlborLectureCardFrame())
        .task { await load() }
        .onAppear {
            // Esc closes it, unless it is the title's.
            keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard event.keyCode == 53, event.window === windowState.window,
                      (event.window?.firstResponder as? NSTextView)?.isFieldEditor != true else { return event }
                close()
                return nil
            }
        }
        .onDisappear { if let keys { NSEvent.removeMonitor(keys) }; keys = nil }
    }

    private struct Tab: Identifiable { let id: UUID; let title: String }

    /// The tab you are on, then the others that play.
    private var tabs: [Tab] {
        let all = browserManager.tabs.sessions.filter { ["http", "https", "file"].contains($0.url.scheme ?? "") }, here = windowState.selectedItemID
        let playing = all.filter { $0.itemID != here && browserManager.alborPlaysSound($0) }
        return (all.filter { $0.itemID == here } + playing).map { Tab(id: $0.itemID, title: $0.title.isEmpty ? $0.url.host() ?? "Tab" : $0.title) }
    }

    /// The tab to listen to: the one picked, or the one you are on.
    private var chosen: Tab? {
        guard source == .tabs else { return nil }
        let tabs = tabs
        return tabs.first { $0.id == tab } ?? tabs.first
    }

    private func pick(_ id: UUID?) {
        source = id == nil ? .microphone : .tabs
        tab = id
    }

    private static func short(_ words: String, _ most: Int) -> String {
        words.count <= most ? words : words.prefix(most - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    private func choice(_ symbol: String, _ words: String) -> some View {
        HStack(spacing: 6) {
            AlborNotesSymbol(symbol, size: 12)
            Text(words).lineLimit(1)
        }
    }

    private func name(_ id: String) -> String { Locale.current.localizedString(forIdentifier: id) ?? id }

    private func load() async {
        guard languages.isEmpty, #available(macOS 26, *) else { return }
        let known = await AlborLectureEars.languages().map { $0.identifier(.bcp47) }
        languages = known.map { ($0, name($0)) }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        // The Mac's own language can be one the model writes under another region ("en-NL").
        if !known.contains(language) {
            let code = Locale(identifier: language).language.languageCode?.identifier ?? "en"
            language = known.first { $0 == "\(code)-\(code.uppercased())" } ?? known.first { $0 == "en-US" && code == "en" } ?? known.first { $0.hasPrefix(code + "-") } ?? "en-US"
        }
    }
}

/// The glass card at the foot of a note.
private struct AlborLectureCardFrame: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid

    func body(content: Content) -> some View {
        content
            .padding(.vertical, 12)
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                // Concentric: a 28 capsule's 14 and the 12 around it. One row is then a capsule itself.
                let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
                if #available(macOS 26, *), !solid { Color.clear.yabGlass(.regular, role: .head, in: shape) } else { shape.fill(YabDesign.Palette.ink.opacity(0.06)) }
            }
            .padding([.horizontal, .bottom], 12)
            .transition(.opacity)
    }
}

extension BrowserManager {
    /// The process that plays what Albor's pages play.
    var alborTabSoundProcess: pid_t? {
        let ask = NSSelectorFromString("_gpuProcessIdentifier")
        for session in tabs.sessions {
            for web in webViewCoordinator?.getAllWebViews(for: session.itemID) ?? [] where web.responds(to: ask) {
                if let pid = web.value(forKey: "_gpuProcessIdentifier") as? Int32, pid > 0 { return pid }
            }
        }
        return nil
    }
}

extension WKWebView {
    /// The page plays something you could hear, a call's voices too.
    var alborPlaysSound: Bool {
        responds(to: NSSelectorFromString("_isPlayingAudio")) && value(forKey: "_isPlayingAudio") as? Bool == true
    }
}

extension BrowserManager {
    func alborPlaysSound(_ session: PageSession) -> Bool {
        session.hasPlayingAudio || (webViewCoordinator?.getAllWebViews(for: session.itemID) ?? []).contains(where: \.alborPlaysSound)
    }
}

/// Keeps every tab but one quiet while a lecture is recorded from it (owner, 25 Dec 2026). All of Albor's tabs play through
/// one process, so this is the only way to hear just one.
@MainActor
final class AlborTabHush {
    private let chosen: UUID, browserManager: BrowserManager
    private var tabs: TabsController { browserManager.tabs }
    private var muted: Set<UUID> = [], leave: Set<UUID> = []

    init(_ chosen: UUID, in browserManager: BrowserManager) { (self.chosen, self.browserManager) = (chosen, browserManager) }

    var isOpen: Bool { tabs.session(for: chosen) != nil }

    /// Again every second: tabs come and go. A silent one is muted out of sight, so it can't start in the middle of the
    /// lecture; one that plays shows that it is. One you unmute yourself stays so.
    func keep() {
        for session in tabs.sessions where session.itemID != chosen && !session.isQuiet && !session.isAudioMuted && !leave.contains(session.itemID) {
            if muted.contains(session.itemID) {
                leave.insert(session.itemID)
            } else if browserManager.alborPlaysSound(session) {
                muted.insert(session.itemID)
                session.setMuted(true)
            } else {
                pages(session).forEach { if !$0.isMuted { $0.isMuted = true } }
            }
        }
    }

    /// A muted tab gives no sound, so the lecture's own can't be.
    func begin() {
        if let session = tabs.session(for: chosen), session.isAudioMuted { session.setMuted(false) }
        keep()
    }

    func lift() {
        for session in tabs.sessions where session.itemID != chosen && !session.isQuiet {
            if session.isAudioMuted { if muted.contains(session.itemID) { session.setMuted(false) } } else { pages(session).forEach { if $0.isMuted { $0.isMuted = false } } }
        }
        (muted, leave) = ([], [])
    }

    private func pages(_ session: PageSession) -> [WKWebView] { browserManager.webViewCoordinator?.getAllWebViews(for: session.itemID) ?? [] }
}

// MARK: - The card in its note

struct AlborLectureCard: View {
    let id: String
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        let lectures = AlborLectures.shared
        if let lecture = lectures.lectures[id] {
            let recording = lectures.current == id, writing = lectures.writing?.id == id, asks = !recording && !writing && !lecture.asked && lecture.ended != nil
            let audio = !recording && lecture.ended != nil && lectures.hasAudio(id)
            if recording || writing || asks || audio {
                VStack(alignment: .leading, spacing: 12) {
                    // 28 whether or not it has buttons, so the card keeps its height when you press Stop.
                    if recording { recordingRow(lectures) }
                    if writing { writingRow(lectures) }
                    if asks { question(lectures) }
                    if audio { audioRow(lectures, lecture) }
                }
                .modifier(AlborLectureCardFrame())
            }
        }
    }

    private func words(_ text: String, muted: Bool = false) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(muted ? YabDesign.Palette.muted : YabDesign.Palette.ink)
    }

    private func state(_ phase: AlborLectures.Phase) -> String {
        switch phase {
        case .preparing: "Getting ready…"
        case .listening: "Recording"
        case .paused: "Paused"
        case .finishing: "Saving…"
        }
    }

    private func recordingRow(_ lectures: AlborLectures) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                AlborLectureDot(on: lectures.phase == .listening)
                Text(AlborLectureParagraphs.time(lectures.seconds)).font(.system(size: 13, weight: .semibold).monospacedDigit())
                words(lectures.phase == .listening && lectures.waitsForTabs ? "Press play" : state(lectures.phase), muted: true).lineLimit(1)
                Spacer(minLength: 0)
                if lectures.phase == .listening || lectures.phase == .paused {
                    let paused = lectures.phase == .paused
                    Button { paused ? lectures.resume() : lectures.pause() } label: { AlborPlayPause(playing: !paused) }
                        .buttonStyle(AlborPlayPauseStyle(filled: false))
                        .accessibilityLabel(paused ? "Continue" : "Pause")
                    Button("Stop") { lectures.stop() }.buttonStyle(.yab(.secondary, .regular, capsule: true)).alborSpot("lecture-stop")
                }
            }
            .frame(height: 28)
            if !lectures.live.isEmpty {
                Text(lectures.live).font(.system(size: 13)).foregroundStyle(YabDesign.Palette.ink.opacity(0.5))
                    .lineLimit(2).truncationMode(.head).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .focusable(false)
    }

    private func question(_ lectures: AlborLectures) -> some View {
        let call = lectures.lectures[id]?.source == .call   // nobody studies for one
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(call ? "Want a summary?" : "Want a summary or study notes?").font(.system(size: 13, weight: .semibold))
                    words(lectures.writerName.map { lectures.writerIsLocal ? "Written by \($0)." : "The transcript goes to \($0)." }
                          ?? "Turn on Apple Intelligence or connect an AI in Settings.", muted: true)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button { lectures.dismissQuestion(id) } label: { AlborNotesSymbol("xmark", size: 11) }
                    .buttonStyle(.yab(.quiet, .small, icon: .round))
                    .accessibilityLabel("No thanks")
            }
            HStack(spacing: 6) {
                Button("Summary") { lectures.write(.summary, for: id) }
                if !call {
                    Button("Study Notes") { lectures.write(.study, for: id) }
                    Button("Both") { lectures.write([.summary, .study], for: id) }
                }
            }
            .buttonStyle(.yab(.secondary, .regular, capsule: true))
            .disabled(lectures.writerName == nil || lectures.writing != nil)
        }
        .focusable(false)
    }

    private func writingRow(_ lectures: AlborLectures) -> some View {
        HStack(spacing: 8) {
            ProgressView(value: lectures.writing?.done ?? 0).progressViewStyle(.circular).controlSize(.small)
            words("Reading the \(lectures.lectures[id]?.thing ?? "lecture")… \(Int((lectures.writing?.done ?? 0) * 100))%", muted: true).monospacedDigit()
            Spacer(minLength: 0)
            Button("Cancel") { lectures.stopWriting() }.buttonStyle(.yab(.secondary, .regular, capsule: true)).focusable(false)
        }
    }

    private func audioRow(_ lectures: AlborLectures, _ lecture: AlborLecture) -> some View {
        let playing = lectures.playing == id
        return HStack(spacing: 8) {
            Button { playing ? lectures.pausePlaying() : lectures.resumePlaying(id) } label: { AlborPlayPause(playing: playing) }
                .buttonStyle(AlborPlayPauseStyle(filled: true))
                .accessibilityLabel(playing ? "Pause" : "Play")
            VStack(alignment: .leading, spacing: 1) {
                Text(playing ? "\(AlborLectureParagraphs.time(lectures.playedTo)) of \(AlborLectureParagraphs.time(lecture.seconds))" : AlborLectureParagraphs.time(lecture.seconds))
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                Text(lectures.goesOn(id).map { "Audio kept until \($0.formatted(.dateTime.day().month(.abbreviated)))" } ?? "Audio kept until you delete it")
                    .font(.system(size: 11.5)).foregroundStyle(YabDesign.Palette.muted).lineLimit(1)
            }
            .contentTransition(.numericText())
            .alborHelp("Click a time in the transcript to hear it from there")
            Spacer(minLength: 0)
            // The sidebar player's own bars.
            if playing {
                AlborEqualizer(playing: !NookDesign.Motion.isReduced && !YabPanelMotion.still, color: YabDesign.Palette.ink)
                    .frame(width: 14, height: 11)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .accessibilityHidden(true)
            }
            Menu {
                Toggle("Keep Audio for Good", isOn: Binding(get: { lecture.keep }, set: { lectures.keep(id, $0) }))
                Button("Save Audio As…", systemImage: "square.and.arrow.down") { lectures.saveAudio(id, in: windowState.window) }
                if lecture.asked, lectures.writing == nil { Button("Summary or Study Notes…", systemImage: "text.alignleft") { lectures.askAgain(id) } }
                Divider()
                Button("Delete Audio", systemImage: "trash", role: .destructive) { lectures.deleteAudio(id) }
            } label: { AlborNotesSymbol("ellipsis", size: 13).frame(width: 28, height: 28).contentShape(Circle()) }
                .menuStyle(.button)
                .buttonStyle(.yab(.quiet, .regular, tint: YabDesign.Palette.ink, icon: .round))
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Audio options")
        }
        .focusable(false)
        .animation(NookDesign.Motion.quick, value: playing)
    }
}

/// Play turns into pause and back, as in the sidebar's player (owner, 24 Dec 2026).
struct AlborPlayPause: View {
    let playing: Bool
    var body: some View {
        Image(systemName: playing ? "pause.fill" : "play.fill")
            .font(.system(size: 12, weight: .bold))
            .contentTransition(.symbolEffect(.replace))
            .animation(NookDesign.Motion.quick, value: playing)
    }
}

/// 28 round. It gives under the finger and springs back.
struct AlborPlayPauseStyle: ButtonStyle {
    let filled: Bool
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let base = filled ? 0.1 : 0
        configuration.label
            .foregroundStyle(YabDesign.Palette.ink)
            .frame(width: 28, height: 28)
            .background(Circle().fill(Color.primary.opacity(base + (configuration.isPressed ? 0.1 : hovering ? 0.06 : 0))))
            .contentShape(Circle())
            .scaleEffect(YabPanelMotion.still ? 1 : configuration.isPressed ? 0.86 : hovering ? 1.06 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.45), value: configuration.isPressed)
            .animation(NookDesign.Motion.quick, value: hovering)
            .onHover { hovering = $0 }
    }
}

/// Red while it listens, grey when it doesn't. It doesn't blink: it is there for hours.
struct AlborLectureDot: View {
    let on: Bool
    var body: some View { Circle().fill(on ? recordingRed : Color.secondary.opacity(0.6)).frame(width: 8, height: 8).accessibilityHidden(true) }
}

// MARK: - In the toolbar

struct AlborLectureChip: View {
    var height: CGFloat = 28
    /// Light or dark as the bar it sits on; nil follows the window.
    var barScheme: ColorScheme?
    @Environment(\.colorScheme) private var windowScheme
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        let lectures = AlborLectures.shared
        if let id = lectures.current, lectures.phase != .preparing {
            Button {
                let ui = AlborWindowUI.of(windowState.id)
                withAnimation(YabPanelMotion.panel(open: true)) { ui.notesOpen = true }
                ui.notesListOpen = false
                ui.show(id)
            } label: {
                HStack(spacing: NookDesign.Spacing.sm) {
                    AlborLectureDot(on: lectures.phase == .listening)
                    Text(AlborLectureParagraphs.time(lectures.seconds)).font(NookDesign.Font.secondary.weight(.semibold).monospacedDigit())
                }
                .padding(.horizontal, 8)
                .frame(height: height)
            }
            .buttonStyle(AlborFocusChipStyle())
            .environment(\.colorScheme, barScheme ?? windowScheme)
            .alborHelp(lectures.phase == .paused ? "Lecture paused. Click for its note" : "Recording a lecture. Click for its note")
            .accessibilityLabel("Lecture, \(AlborLectureParagraphs.time(lectures.seconds))")
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }
}
