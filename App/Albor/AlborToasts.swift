// Licensed under GPL-3.0. See LICENSE.
//
//  AlborToasts.swift
//  Albor
//
//  Toasts at the top centre of the page (owner, 5 Dec 2026; since 24 Dec across the toolbar's lower edge): what just happened out of sight,
//  and a click to act on it. One queue for the window: hovering pauses the timer, a repeat of
//  the same kind updates the toast in place (with a count), at most three show at once.
//  The look and motion are `alborToastSurface` / `.alborToast` (NookUI, AlborToastStyle.swift),
//  which the older Nook toasts (copy, Tidy Downloads, shortcut conflict) share.
//
//  Kinds: a link opened in a background tab (⌘-click) → Switch; tab closed → Undo; download
//  started (sidebar hidden) → Downloads; download finished → Open; failed → Downloads;
//  link copied; tab moved to another space → Go; tab pinned or unpinned with the sidebar hidden.
//

import SwiftUI
import AppKit
import NookDesign
import NookUI
import NookWeb
import NookTabsCore

// MARK: - Model

struct AlborToast: Identifiable {
    enum Leading {
        case icon(AlborIconName)
        /// A tab's favicon, live while the page loads.
        case item(UUID)
        case image(NSImage)
    }

    enum Tone { case neutral, bad }

    struct Action {
        let label: String
        let run: () -> Void
    }

    fileprivate(set) var id = UUID()
    /// Same key in the same window: the toast updates in place instead of stacking.
    var key: String
    /// nil: shows in the active window.
    var windowID: UUID?
    var leading: Leading
    var title: String
    /// With a count above one, the title becomes "<count> <plural>".
    var plural: String?
    var detail: String?
    /// The detail follows this tab's title while its page loads.
    var detailItem: UUID?
    /// Sentences to read whole: the detail goes over up to three lines.
    var wraps = false
    var tone: Tone = .neutral
    var action: Action?
    /// 0...1: a thin line under the title that fills as the work goes (a language download).
    var progress: Double?
    /// Runs when the toast's time runs out without the person acting on it or closing it.
    var onExpire: (() -> Void)?
    /// A click anywhere on the toast; defaults to the action, then to dismissing.
    var onTap: (() -> Void)?
    var duration: TimeInterval = AlborToastCenter.infoSeconds
    fileprivate(set) var count = 1

    var shownTitle: String {
        if count > 1, let plural { return "\(count) \(plural)" }
        return title
    }
}

// MARK: - Queue

@MainActor @Observable
final class AlborToastCenter {
    static let shared = AlborToastCenter()

    /// Owner's timing: things to act on stay 4 s, plain notices 2.5 s; hovering pauses both.
    static let actionSeconds: TimeInterval = 4
    static let infoSeconds: TimeInterval = 2.5
    static let maxShown = 3

    /// Newest first.
    private(set) var toasts: [AlborToast] = []
    @ObservationIgnored private var timers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var deadlines: [UUID: Date] = [:]
    @ObservationIgnored private var paused: [UUID: TimeInterval] = [:]
    /// What holds each paused toast. It goes on when nothing does.
    private enum Hold { case pointer, drag }
    @ObservationIgnored private var holds: [UUID: Set<Hold>] = [:]

    /// Shows `toast`, or updates the one with its key; `counting` adds one to its count.
    func post(_ toast: AlborToast, counting: Bool = false) {
        var toast = toast
        if let index = toasts.firstIndex(where: { $0.key == toast.key && $0.windowID == toast.windowID }) {
            toast.id = toasts[index].id
            toast.count = counting ? toasts[index].count + 1 : 1
            toasts[index] = toast
        } else {
            toasts.insert(toast, at: 0)
            while toasts.count > Self.maxShown, let last = toasts.last { dismiss(last.id) }
        }
        if paused[toast.id] != nil { paused[toast.id] = toast.duration } else { schedule(toast.id, after: toast.duration) }
    }

    func dismiss(_ id: UUID) {
        timers.removeValue(forKey: id)?.cancel()
        deadlines[id] = nil
        paused[id] = nil
        holds[id] = nil
        toasts.removeAll { $0.id == id }
    }

    func dismiss(key: String, windowID: UUID?) {
        for toast in toasts where toast.key == key && toast.windowID == windowID { dismiss(toast.id) }
    }

    func toast(key: String, windowID: UUID?) -> AlborToast? {
        toasts.first { $0.key == key && $0.windowID == windowID }
    }

    /// Hovering holds a toast; leaving gives it what it had left, and at least a second.
    func hover(_ id: UUID, _ isHovering: Bool) { hold(id, .pointer, isHovering) }
    /// So does a drag (AlborToastSwipe), also once the pointer has slipped off the toast.
    func drag(_ id: UUID, _ isDragging: Bool) { hold(id, .drag, isDragging) }

    private func hold(_ id: UUID, _ reason: Hold, _ on: Bool) {
        var reasons = holds[id] ?? []
        let wasHeld = !reasons.isEmpty
        if on { reasons.insert(reason) } else { reasons.remove(reason) }
        holds[id] = reasons
        guard wasHeld == reasons.isEmpty else { return }
        if on {
            guard let deadline = deadlines[id] else { return }
            timers.removeValue(forKey: id)?.cancel()
            paused[id] = max(deadline.timeIntervalSinceNow, 0)
        } else if let left = paused.removeValue(forKey: id) {
            schedule(id, after: max(left, 1))
        }
    }

    private func schedule(_ id: UUID, after seconds: TimeInterval) {
        timers[id]?.cancel()
        deadlines[id] = Date().addingTimeInterval(seconds)
        timers[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.toasts.first { $0.id == id }?.onExpire?()
            self?.dismiss(id)
        }
    }
}

// MARK: - Posting

extension BrowserManager {
    /// A link opened in a background tab: "New tab · <title>", Switch selects it. Repeats count up
    /// and Switch goes to the newest.
    func alborToastBackgroundTab(_ itemID: UUID, in window: BrowserWindowState) {
        AlborToastCenter.shared.post(AlborToast(
            key: "background-tab", windowID: window.id, leading: .item(itemID),
            title: "New tab", plural: "new tabs", detailItem: itemID,
            action: .init(label: "Switch") { [weak self, weak window] in
                guard let self, let window, self.tabs.item(itemID) != nil else { return }
                self.tabs.select(itemID, in: window)
                window.backgroundOpened = []
            },
            duration: AlborToastCenter.actionSeconds
        ), counting: true)
    }

    /// A tab closed by the person: Undo reopens as many as the toast counted.
    func alborToastTabClosed(_ entry: ClosedEntry, in window: BrowserWindowState) {
        let title = entry.endedPage?.title ?? entry.items.first.map { tabs.title(for: $0) }
        let previous = AlborToastCenter.shared.toast(key: "tab-closed", windowID: window.id)?.count ?? 0
        let count = previous + 1
        AlborToastCenter.shared.post(AlborToast(
            key: "tab-closed", windowID: window.id, leading: .icon(.close),
            title: "Tab closed", plural: "tabs closed", detail: count > 1 ? nil : title,
            action: .init(label: "Undo") { [weak self, weak window] in
                guard let self, let window else { return }
                for _ in 0 ..< count { self.tabs.reopenLastClosed(in: window) }
            },
            duration: AlborToastCenter.actionSeconds
        ), counting: true)
    }

    /// "Link copied". The address bar's own copy keeps its older toast.
    func alborToastLinkCopied(in window: BrowserWindowState? = nil) {
        AlborToastCenter.shared.post(AlborToast(
            key: "copied", windowID: (window ?? windowRegistry?.activeWindow)?.id,
            leading: .icon(.link), title: "Link copied"
        ))
    }

    /// A tab sent to another space from its menu: Go switches to that space and the tab.
    func alborToastMoved(_ itemID: UUID, toSpace spaceID: UUID) {
        guard let window = windowRegistry?.activeWindow else { return }
        let name = tabs.tree.space(spaceID)?.name ?? "space"
        AlborToastCenter.shared.post(AlborToast(
            key: "moved", windowID: window.id, leading: .item(itemID),
            title: "Moved to \(name)", detailItem: itemID,
            action: .init(label: "Go") { [weak self, weak window] in
                guard let self, let window else { return }
                self.tabs.setSpace(spaceID, in: window)
                if self.tabs.item(itemID) != nil { self.tabs.select(itemID, in: window) }
            },
            duration: AlborToastCenter.actionSeconds
        ))
    }

    /// Pin or unpin with the sidebar hidden, where the tab's move can't be seen.
    func alborToastPinned(_ itemID: UUID, pinned: Bool, in window: BrowserWindowState) {
        guard !window.isSidebarVisible else { return }
        AlborToastCenter.shared.post(AlborToast(
            key: "pinned", windowID: window.id, leading: .item(itemID),
            title: pinned ? "Pinned" : "Unpinned", detailItem: itemID
        ))
    }

    /// Download started, only with the sidebar hidden: otherwise its icon flies into the Library button.
    func alborToastDownloadStarted(_ download: Download, in window: BrowserWindowState) {
        guard !window.isSidebarVisible else { return }
        AlborToastCenter.shared.post(AlborToast(
            key: "download-\(download.id)", windowID: window.id, leading: .icon(.download),
            title: "Downloading", detail: download.displayName,
            onTap: { [weak self] in self?.showDownloads() },
            duration: AlborToastCenter.actionSeconds
        ))
    }

    /// Download finished (Open, or a click opens the file) or failed (in the bad colour; a click
    /// opens Downloads). Left out when Tidy Downloads renamed it: its own toast offers Undo.
    func alborToastDownloadEnded(_ download: Download, in window: BrowserWindowState) {
        let key = "download-\(download.id)"
        switch download.state {
        case .completed:
            if download.renamedFrom != nil {   // Tidy Downloads renamed it and shows its own toast
                AlborToastCenter.shared.dismiss(key: key, windowID: window.id); return }
            guard let url = download.destinationURL else { return }
            AlborToastCenter.shared.post(AlborToast(
                key: key, windowID: window.id, leading: .image(download.icon),
                title: "Downloaded", detail: download.displayName,
                action: .init(label: "Open") { NSWorkspace.shared.open(url) },
                duration: AlborToastCenter.actionSeconds
            ))
        case .failed:
            AlborToastCenter.shared.post(AlborToast(
                key: key, windowID: window.id, leading: .icon(.download),
                title: "Download failed", detail: download.displayName, tone: .bad,
                onTap: { [weak self] in self?.showDownloads() },
                duration: AlborToastCenter.actionSeconds
            ))
        default:
            AlborToastCenter.shared.dismiss(key: key, windowID: window.id)
        }
    }
}

extension Notification.Name {
    /// Posted by DownloadManager when a download completes or fails; the object is the `Download`.
    static let alborDownloadDidEnd = Notification.Name("alborDownloadDidEnd")
}

// MARK: - Watchers

/// Turns window events into toasts: background tabs, closed tabs, downloads.
struct AlborToastWatchers: ViewModifier {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(WindowRegistry.self) private var windowRegistry

    private var isActive: Bool { windowRegistry.activeWindowId == windowState.id }

    func body(content: Content) -> some View {
        content
            .onChange(of: windowState.backgroundOpened) { old, new in
                guard let id = new.last, !old.contains(id) else { return }
                browserManager.alborToastBackgroundTab(id, in: windowState)
            }
            // The newest entry in Reopen Closed Tab: a new one is a tab the person closed (the
            // automatic archive and the agent's tabs stay out of it). ⌘⇧T clears the toast.
            .onChange(of: browserManager.tabs.device.closed.last?.closedAt) { old, new in
                guard isActive, windowState.privateTree == nil else { return }
                guard let new, new != old, let entry = browserManager.tabs.device.closed.last,
                      Date().timeIntervalSince(new) < 2 else {
                    AlborToastCenter.shared.dismiss(key: "tab-closed", windowID: windowState.id)
                    return
                }
                if let space = windowState.spaceID, entry.section.spaceID != space { return }
                browserManager.alborToastTabClosed(entry, in: windowState)
            }
            // Foreign-language page: offer to translate; while a language downloads, show how far.
            .onChange(of: translateToastState) { _, _ in postTranslateToast() }
            .onReceive(NotificationCenter.default.publisher(for: .downloadDidStart)) { note in
                guard let download = note.object as? Download, owns(download) else { return }
                browserManager.alborToastDownloadStarted(download, in: windowState)
            }
            .onReceive(NotificationCenter.default.publisher(for: .alborDownloadDidEnd)) { note in
                guard let download = note.object as? Download, owns(download) else { return }
                browserManager.alborToastDownloadEnded(download, in: windowState)
            }
    }

    private struct TranslateToastState: Equatable {
        var offer: String?
        var download: Int?       // percent
        var translated: Bool
    }

    private var translateSession: PageSession? { browserManager.tabs.controllableSession(in: windowState) }

    private var translateToastState: TranslateToastState {
        let session = translateSession
        return TranslateToastState(
            offer: session?.translationOffer?.minimalIdentifier,
            download: session?.translationDownload.map { Int(($0 * 100).rounded()) },
            translated: session?.isTranslated ?? false
        )
    }

    private func languageName(_ language: Locale.Language) -> String {
        let code = language.languageCode?.identifier ?? language.minimalIdentifier
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    private func postTranslateToast() {
        let center = AlborToastCenter.shared
        guard let session = translateSession else { return center.dismiss(key: "translate", windowID: windowState.id) }
        if let fraction = session.translationDownload, let language = session.translationDownloadLanguage {
            // One toast for the whole download, updated in place; it goes when translating starts.
            center.post(AlborToast(
                key: "translate", windowID: windowState.id, leading: .icon(.translate),
                title: "Downloading \(languageName(language)) for translation", progress: fraction,
                duration: 600
            ))
        } else if let language = session.translationOffer, !session.isTranslated {
            center.post(AlborToast(
                key: "translate", windowID: windowState.id, leading: .icon(.translate),
                title: "Translate from \(languageName(language))?",
                action: .init(label: "Translate") { [weak session] in session?.toggleTranslation() },
                onExpire: { [weak session] in session?.declineTranslationOffer() },
                duration: AlborToastCenter.actionSeconds
            ))
        } else {
            center.dismiss(key: "translate", windowID: windowState.id)
        }
    }

    /// The window a download started from, else the active one.
    private func owns(_ download: Download) -> Bool {
        if let source = download.sourceWindow { return source === windowState.window }
        return isActive
    }
}

// MARK: - Views

/// Where the page is, for the toasts: they lie over the toolbar too, so they can't be the page's own overlay.
struct AlborToastAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// The toasts, placed as Chrome places its own (owner, 24 Dec 2026): centred across the edge between the
/// toolbar and the page, half over each. With no toolbar above, a small gap into the page. In split view,
/// over the pane in use.
struct AlborToastLayer: View {
    let page: CGRect
    let hasToolbar: Bool
    let split: SplitRecord?
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        let pane = windowState.selectedItemID.flatMap { split?.frames(in: page.width)[$0] }
        let width = pane.map { CGFloat($0.width) } ?? page.width
        AlborToastStack()
            .environment(\.alborToastRoom, width - 2 * AlborToastMetrics.side)
            .frame(width: max(width, 0))
            .offset(x: page.minX + CGFloat(pane?.x ?? 0),
                    y: page.minY + (hasToolbar ? -AlborToastMetrics.overlap : AlborToastMetrics.top))
    }
}

extension EnvironmentValues {
    /// The width a toast may take: its page's, less the gaps beside it.
    @Entry var alborToastRoom: CGFloat = .infinity
}

/// The window's toasts, top centre of the page: Albor's queue, then Nook's older ones.
struct AlborToastStack: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(WindowRegistry.self) private var windowRegistry
    private let center = AlborToastCenter.shared

    var body: some View {
        let isActive = windowRegistry.activeWindowId == windowState.id
        let mine = center.toasts.filter { $0.windowID == windowState.id || ($0.windowID == nil && isActive) }
        VStack(spacing: AlborToastMetrics.gap) {
            ForEach(mine) { toast in
                AlborToastRow(toast: toast)
                    .alborToastSwipe(held: { center.drag(toast.id, $0) }) { center.dismiss(toast.id) }
                    .transition(.alborToast)
            }

            if browserManager.showTabClosureToast && browserManager.tabClosureToastCount > 0 {
                TabClosureToast()
                    .alborToastSwipe { browserManager.hideTabClosureToast() }
                    .transition(.alborToast)
            }
            // Tidy Downloads rename, in the window it started from
            if let tidied = browserManager.downloadManager.lastTidied, isActive {
                TidyDownloadToast(download: tidied, downloads: browserManager.downloadManager)
                    .alborToastSwipe { browserManager.downloadManager.dismissTidyToast() }
                    .transition(.alborToast)
            }
            if windowState.isShowingCopyURLToast {
                CopyURLToast(title: windowState.copyToastText)
                    .environment(windowState)
                    .alborToastSwipe { windowState.isShowingCopyURLToast = false }
                    .transition(.alborToast)
            }
            if windowState.isShowingShortcutConflictToast, let conflictInfo = windowState.shortcutConflictInfo {
                ShortcutConflictToast(
                    shortcut: conflictInfo.keyCombination.displayString,
                    websiteName: conflictInfo.websiteName,
                    nookActionName: conflictInfo.nookActionName
                )
                .environment(windowState)
                .alborToastSwipe { windowState.isShowingShortcutConflictToast = false }
                .transition(.alborToast)
            }
        }
        .padding(.horizontal, AlborToastMetrics.side)
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(NookDesign.Motion.panel, value: mine.map(\.id))
        .animation(NookDesign.Motion.standard, value: browserManager.showTabClosureToast)
        .animation(NookDesign.Motion.standard, value: windowState.isShowingCopyURLToast)
        .animation(NookDesign.Motion.standard, value: browserManager.downloadManager.lastTidied?.id)
        .animation(NookDesign.Motion.standard, value: windowState.isShowingShortcutConflictToast)
    }
}

/// One toast: a 16 pt icon or favicon, a title and a detail line, and at most one action.
/// 44 tall; the action sits 8 from the edges so its 8 pt corners are concentric with the 16.
struct AlborToastRow: View {
    let toast: AlborToast
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(\.alborSpaceAccent) private var accent
    @Environment(\.alborToastRoom) private var room
    @State private var hovering = false

    private var detail: String? {
        if let id = toast.detailItem, toast.count == 1, let item = browserManager.tabs.item(id) {
            return browserManager.tabs.title(for: item)
        }
        return toast.detail
    }

    private var maxWidth: CGFloat { max(0, min(AlborToastMetrics.maxWidth, room)) }

    private var tap: (() -> Void)? { toast.onTap ?? toast.action?.run }

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            leading
                .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
            VStack(alignment: .leading, spacing: 0) {
                // Words stay primary: `bad` on the scrim falls to about 1.8:1 over a dark page.
                // The icon carries the colour.
                Text(toast.shownTitle)
                    .font(NookDesign.Font.body)
                    .foregroundStyle(.primary)
                if let progress = toast.progress {
                    AlborToastProgressLine(fraction: progress)
                        .padding(.top, NookDesign.Spacing.xs)
                }
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.primary.opacity(AlborToastMetrics.detailOpacity))
                        .truncationMode(.middle)
                        .lineLimit(toast.wraps ? 3 : 1)
                }
            }
            .lineLimit(1)
            .contentTransition(.numericText())
            if let action = toast.action {
                Button(action.label) { run(action.run) }
                    .buttonStyle(AlborToastActionStyle(accent: accent))
            }
        }
        .padding(.leading, AlborToastMetrics.leading)
        .padding(.trailing, toast.action == nil ? AlborToastMetrics.leading : AlborToastMetrics.actionInset)
        .padding(.vertical, AlborToastMetrics.actionInset)
        .frame(minHeight: AlborToastMetrics.minHeight)
        .frame(idealWidth: toast.wraps ? maxWidth : nil, maxWidth: maxWidth)
        .fixedSize(horizontal: true, vertical: false)
        .overlay(NookDesign.Radius.shape(AlborToastMetrics.radius)
            .fill(Color.primary.opacity(hovering && tap != nil ? 0.05 : 0)))
        .alborToastSurface()
        .onHover { isHovering in
            hovering = isHovering
            AlborToastCenter.shared.hover(toast.id, isHovering)
        }
        .onTapGesture { run(tap ?? {}) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(tap != nil ? .isButton : [])
    }

    @ViewBuilder private var leading: some View {
        switch toast.leading {
        case .icon(let name):
            AlborIcon(name, size: NookDesign.Size.favicon)
                .foregroundStyle(toast.tone == .bad ? NookDesign.Surface.bad : Color.primary)
        case .item(let id):
            if let item = browserManager.tabs.item(id) {
                ItemFavicon(item: item, session: browserManager.tabs.session(for: id))
            } else {
                AlborIcon(.link, size: NookDesign.Size.favicon)
            }
        case .image(let image):
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
        }
    }

    private func run(_ work: () -> Void) {
        work()
        AlborToastCenter.shared.dismiss(toast.id)
    }
}

/// A thin line that fills from the left, as wide as the title above it. The fill is an overlay so
/// the line never asks for more width than the words.
struct AlborToastProgressLine: View {
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(Color.primary.opacity(0.14))
            .frame(height: 3)
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(Color.primary.opacity(0.6))
                        .frame(width: geometry.size.width * min(1, max(0.03, fraction)))
                }
            }
            .animation(NookDesign.Motion.quick, value: fraction)
    }
}

/// The toast's one action: the space colour, muted (the main action), white text, 28 tall.
/// The toast's action (owner, 6 Dec 2026): a very light grey container, a little darker on hover,
/// nowhere near the solid main-action fill. Label in primary so it reads on the scrim.
struct AlborToastActionStyle: ButtonStyle {
    let accent: Color?

    func makeBody(configuration: Configuration) -> some View {
        AlborToastActionLabel(configuration: configuration)
    }
}

private struct AlborToastActionLabel: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false

    var body: some View {
        let shape = NookDesign.Radius.shape(AlborToastMetrics.actionRadius)
        configuration.label
            .font(NookDesign.Font.secondary.weight(.semibold))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, NookDesign.Spacing.lg)
            .frame(height: AlborToastMetrics.actionHeight)
            .background(shape.fill(Color.primary.opacity(configuration.isPressed ? 0.16 : hovering ? 0.12 : 0.07)))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .onHover { hovering = $0 }
            .animation(NookDesign.Motion.quick, value: hovering)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
    }
}

#if DEBUG
// MARK: - Debug

/// `scripts/albor/cmd toast:<kind>`: bg (opens example.com in a background tab), close (opens and
/// closes a test tab), copy, move, pin, download (saves a small file into Downloads), fail, all,
/// switch / undo (run that toast's action, as its button does).
@MainActor
enum AlborToastDebug {
    static var lastSaved: URL?

    static func run(_ kind: String, browserManager: BrowserManager, window: BrowserWindowState) {
        let tabs = browserManager.tabs
        let selected = window.selectedItemID
        switch kind {
        case "bg":
            _ = tabs.open(url: URL(string: "https://example.com/")!, in: window, placement: .background, from: selected)
        case "close":
            if let id = tabs.open(url: URL(string: "https://example.org/")!, in: window, placement: .newTab) {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1))
                    tabs.close(id)
                }
            }
        case "copy":
            browserManager.alborToastLinkCopied(in: window)
        case "move":
            if let id = selected, let other = tabs.tree.orderedSpaces.first(where: { $0.id != window.spaceID && !$0.isAgent }) {
                browserManager.alborToastMoved(id, toSpace: other.id)
            }
        case "pin":
            if let id = selected {
                AlborToastCenter.shared.post(AlborToast(key: "pinned", windowID: window.id, leading: .item(id), title: "Pinned", detailItem: id))
            }
        case "download":
            let saved = browserManager.downloadManager.saveCompletedFile(
                Data("Albor toast test\n".utf8), suggestedFilename: "albor-toast-test.txt",
                originalURL: URL(string: "https://example.com/albor-toast-test.txt")!, from: window.window, origin: .unknown)
            lastSaved = saved?.destinationURL
        case "fail":
            AlborToastCenter.shared.post(AlborToast(
                key: "download-test", windowID: window.id, leading: .icon(.download),
                title: "Download failed", detail: "report-2026.pdf", tone: .bad,
                onTap: {}, duration: AlborToastCenter.actionSeconds))
        case "switch":   // runs the New tab toast's own action, as its Switch button does
            if let toast = AlborToastCenter.shared.toast(key: "background-tab", windowID: window.id) {
                toast.action?.run()
                AlborToastCenter.shared.dismiss(toast.id)
            }
        case "undo":
            if let toast = AlborToastCenter.shared.toast(key: "tab-closed", windowID: window.id) {
                toast.action?.run()
                AlborToastCenter.shared.dismiss(toast.id)
            }
        case "all":
            run("fail", browserManager: browserManager, window: window)
            run("copy", browserManager: browserManager, window: window)
            run("bg", browserManager: browserManager, window: window)
        default:
            break
        }
    }
}
#endif

extension AlborToastCenter {
    /// "Copied" with what was copied: a Smart Search answer (AlborQuickAnswer).
    func postCopied(_ text: String, windowID: UUID?) {
        post(AlborToast(
            key: "copied", windowID: windowID,
            leading: .icon(.copy),
            title: "Copied", detail: text
        ))
    }
}
