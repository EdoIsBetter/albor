// Licensed under GPL-3.0. See LICENSE.
import AppKit
import OSLog
import WebKit
import NookSettings
import NookTabsCore
import NookWeb

// MARK: - Tab Compositor Manager

/// Unloads pages no window shows: idle timeout, loaded-page budget, memory pressure and app
/// backgrounding, per the tab management mode. Visible panes, audible media, picture-in-picture,
/// capture, pinned tabs and favorites are exempt. A hidden page gives up its back/forward page
/// cache first, pinned or not.
@MainActor
class TabCompositorManager: ObservableObject {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "TabCompositor")

    /// Why a page was unloaded. Logged so the unload policy is observable in a running build:
    /// without it there is no way to tell "the budget never fired" from "it fired and did nothing".
    enum EvictionReason: String {
        case timeout, budget, memoryPressure, background
    }

    /// Pages currently holding a web view.
    var loadedCount: Int { tabs?.sessions.filter { !$0.isUnloaded }.count ?? 0 }

    private var unloadTimers: [UUID: Timer] = [:]
    private var lastAccessTimes: [UUID: Date] = [:]
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var appResignObserver: Any?
    private var lastMemoryPressureTime: Date?
    private var lastMemoryPressureWasCritical = false
    private var budgetRetryTimer: Timer?
    private weak var deferredTrim: PageSession?

    weak var browserManager: BrowserManager?

    var allowsBackgroundWarming: Bool {
        !ProcessInfo.processInfo.isLowPowerModeEnabled
            && (lastMemoryPressureTime.map { Date().timeIntervalSince($0) >= 60 } ?? true)
    }

    private(set) var mode: TabManagementMode = .standard

    /// How long a page stays off screen before its back/forward page cache goes. Measured at
    /// 3.5 GB across six tabs after three navigations each, none of it freed by WebKit.
    private static let pageCacheTrimDelay: TimeInterval = 300

    /// First timer stage: the page cache trim, or the unload when that comes sooner.
    private var firstStageDelay: TimeInterval { min(Self.pageCacheTrimDelay, mode.unloadTimeout) }

    private var tabs: TabsController? { browserManager?.tabs }

    init() {
        setupMemoryPressureMonitoring()
    }

    deinit {
        memoryPressureSource?.cancel()
        budgetRetryTimer?.invalidate()
        unloadTimers.values.forEach { $0.invalidate() }
        if let observer = appResignObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Mode Configuration

    func setMode(_ newMode: TabManagementMode) {
        mode = newMode
        restartAllTimers()
        if newMode.unloadsOnBackground {
            setupBackgroundMonitoring()
        } else {
            teardownBackgroundMonitoring()
        }
        enforceMaxLoadedTabs()
    }

    // MARK: - Access & Loading

    func markTabAccessed(_ itemID: UUID) {
        if deferredTrim?.itemID == itemID { deferredTrim = nil }
        lastAccessTimes[itemID] = Date()
        // The compositor marks the selected page on every SwiftUI update (hover, resize).
        // A timer rescheduled within the last minute is close enough; handleTimeout re-arms
        // for any remaining time.
        if let timer = unloadTimers[itemID], timer.isValid,
           timer.fireDate.timeIntervalSinceNow > firstStageDelay - 60,
           timer.fireDate.timeIntervalSinceNow <= firstStageDelay {
            return
        }
        restartTimer(for: itemID)
    }

    /// A page became active through normal selection.
    ///
    /// Deliberately does not load the view: the caller is already loading it, and routing through
    /// `load` would re-enter `setupWebView` before its notify-once guard is set. Only the budget
    /// work happens here, which is what selection used to skip entirely.
    func pageActivated(_ itemID: UUID) {
        markTabAccessed(itemID)
        if mode.maxLoadedTabs != nil {
            enforceMaxLoadedTabs()
        }
    }

    func load(_ session: PageSession) {
        markTabAccessed(session.itemID)
        session.loadWebViewIfNeeded()
        if mode.maxLoadedTabs != nil {
            enforceMaxLoadedTabs()
        }
    }

    /// Automatic eviction of a page no window shows.
    private func evict(_ session: PageSession, reason: EvictionReason) {
        forget(session.itemID)
        session.unload()
        Self.log.notice(
            "evicted: \(reason.rawValue, privacy: .public), loaded now \(self.loadedCount, privacy: .public)")
    }

    func forget(_ itemID: UUID) {
        if deferredTrim?.itemID == itemID { deferredTrim = nil }
        unloadTimers[itemID]?.invalidate()
        unloadTimers.removeValue(forKey: itemID)
        lastAccessTimes.removeValue(forKey: itemID)
    }

    // MARK: - Timer Management

    private func restartTimer(for itemID: UUID, after interval: TimeInterval? = nil) {
        unloadTimers[itemID]?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: interval ?? firstStageDelay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.handleTimeout(itemID)
            }
        }
        // Idle unloads can run late; the slack lets macOS batch the wakeups.
        timer.tolerance = 60
        unloadTimers[itemID] = timer
    }

    private func restartAllTimers() {
        unloadTimers.values.forEach { $0.invalidate() }
        unloadTimers.removeAll()
        for itemID in lastAccessTimes.keys {
            restartTimer(for: itemID)
        }
    }

    private func handleTimeout(_ itemID: UUID) {
        unloadTimers.removeValue(forKey: itemID)
        // Closed or already unloaded: nothing to time out until the page is accessed again.
        guard let session = tabs?.session(for: itemID), !session.isUnloaded else {
            lastAccessTimes.removeValue(forKey: itemID)
            return
        }
        let idle = lastAccessTimes[itemID].map { Date().timeIntervalSince($0) } ?? mode.unloadTimeout
        if idle < firstStageDelay - 1 {
            restartTimer(for: itemID, after: firstStageDelay - idle)
            return
        }
        // Still on screen: look again after another stage, since nothing reports a page leaving.
        guard tabs?.isOnScreen(itemID) != true else {
            restartTimer(for: itemID)
            return
        }
        // A routine cache trim can erase a draft on Back. Give one hidden tab
        // until the standard idle timeout at most. Sleep and pressure still win.
        let grace = min(mode.unloadTimeout, TabManagementMode.standard.unloadTimeout) - idle
        if grace > 1, deferredTrim == nil || deferredTrim === session, session.hasEditedBackPage {
            deferredTrim = session
            restartTimer(for: itemID, after: grace)
            return
        }
        if deferredTrim === session { deferredTrim = nil }
        session.clearPageCache()
        // Pinned tabs and favorites are never unloaded automatically, so re-arming would only
        // wake the app.
        if isPinned(itemID) || mode == .never { return }

        let remaining = mode.unloadTimeout - idle
        if remaining > 1 {
            restartTimer(for: itemID, after: remaining)
            return
        }
        guard canUnloadInactive(session) else {
            restartTimer(for: itemID, after: mode.unloadTimeout)
            return
        }
        evict(session, reason: .timeout)
    }

    // MARK: - Exemptions

    /// Pinned tabs and favorites (the synced sections).
    private func isPinned(_ itemID: UUID) -> Bool {
        switch tabs?.section(of: itemID) {
        case .pinned, .favorites: return true
        default: return false
        }
    }

    /// Shared eligibility for automatic eviction and bulk hidden-page unloading. A user
    /// unloading one page deliberately bypasses this policy.
    func canUnloadInactive(_ session: PageSession) -> Bool {
        guard let tabs, !session.isUnloaded, !tabs.isOnScreen(session.itemID) else { return false }
        // A silent video nobody can see is not a reason to keep a page: news sites loop muted
        // clips forever. Audible media and picture-in-picture are.
        if session.hasPiPActive || session.hasPlayingAudio || session.hasAudioContent {
            return false
        }
        var views = browserManager?.webViewCoordinator?.getAllWebViews(for: session.itemID) ?? []
        if let primary = session.webView { views.append(primary) }
        if views.contains(where: { $0.cameraCaptureState != .none || $0.microphoneCaptureState != .none }) {
            return false
        }
        return !isPinned(session.itemID)
    }

    /// Higher keeps the page longer.
    private func importance(_ session: PageSession) -> Int {
        var score = 0
        if tabs?.isOnScreen(session.itemID) == true { score += 1000 }
        if session.hasPlayingVideo || session.hasPlayingAudio || session.hasAudioContent { score += 500 }
        if isPinned(session.itemID) { score += 200 }
        if let lastAccess = lastAccessTimes[session.itemID] {
            let minutesAgo = Date().timeIntervalSince(lastAccess) / 60
            score += max(0, 100 - Int(minutesAgo))
        }
        return score
    }

    // MARK: - Memory Pressure

    private func setupMemoryPressureMonitoring() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            // The level is only readable inside the handler.
            let critical = source?.data.contains(.critical) ?? true
            Task { @MainActor in
                self?.handleMemoryPressure(critical: critical)
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    // Only sample on a pressure event. A process footprint is a hint, not a tab's byte
    // count. Leave shared, unavailable and unreadable processes in their original slots.
    private func pressureOrder(_ candidates: [PageSession], sessions: [PageSession]) -> [PageSession] {
        let ranked = candidates.map { (page: $0, score: importance($0)) }
            .sorted { $0.score < $1.score }
        var result = ranked.map(\.page)
        guard ranked.count > 1 else { return result }
        var pids: [UUID: Int32] = [:]
        var seen = Set<Int32>()
        var shared = Set<Int32>()
        for page in sessions where !page.isUnloaded {
            let pid = page.webProcessID
            guard pid > 0 else { continue }
            pids[page.itemID] = pid
            if !seen.insert(pid).inserted { shared.insert(pid) }
        }
        var start = 0
        while start < ranked.count {
            var end = start + 1
            while end < ranked.count && ranked[end].score == ranked[start].score { end += 1 }
            defer { start = end }
            guard end - start > 1 else { continue }
            var measured: [(index: Int, bytes: UInt64)] = []
            for index in start..<end {
                guard let pid = pids[ranked[index].page.itemID], !shared.contains(pid) else { continue }
                var usage = rusage_info_v6()
                let status = withUnsafeMutablePointer(to: &usage) {
                    $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                        proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
                    }
                }
                if status == 0, usage.ri_phys_footprint > 0 {
                    measured.append((index, usage.ri_phys_footprint))
                }
            }
            for (slot, choice) in zip(measured, measured.sorted { $0.bytes > $1.bytes }) {
                result[slot.index] = ranked[choice.index].page
            }
        }
        return result
    }

    private func handleMemoryPressure(critical: Bool) {
        // Act at most once per 30 seconds, except that a critical event right after a warning
        // still gets its full response.
        let now = Date()
        if let lastTime = lastMemoryPressureTime, now.timeIntervalSince(lastTime) < 30,
           !critical || lastMemoryPressureWasCritical {
            return
        }
        lastMemoryPressureTime = now
        lastMemoryPressureWasCritical = critical

        guard let tabs else { return }
        let sessions = tabs.sessions
        // Reclaim hidden caches before unloading any pages, including a deferred trim.
        deferredTrim = nil
        for page in sessions where !page.isUnloaded && !tabs.isOnScreen(page.itemID) {
            if page.switcherSnapshot != nil { page.switcherSnapshot = nil }
            page.clearPageCache()
        }
        let candidates = sessions.filter(canUnloadInactive)
        guard !candidates.isEmpty else { return }

        let count: Int
        if !critical, mode == .never { return }   // Albor: Off holds until the Mac is truly out of memory
        if !critical, mode.memoryPressureKeepCount == nil {
            // A warning asks for room, so the least important page goes and the rest stay.
            // Power Saving keeps its keep count at every level.
            count = 1
        } else if let keepCount = mode.memoryPressureKeepCount {
            // Power Saving: unload all but the selected page and keepCount most recent.
            let loaded = sessions.filter { !$0.isUnloaded }.count
            count = max(0, loaded - 1 - keepCount)
        } else {
            count = Int(ceil(Double(candidates.count) * mode.memoryPressureUnloadFraction))
        }
        Self.log.notice(
            "memory pressure (\(critical ? "critical" : "warning", privacy: .public)): loaded \(self.loadedCount, privacy: .public), evicting \(count, privacy: .public)")
        guard count > 0 else { return }
        let ordered = count < candidates.count ? pressureOrder(candidates, sessions: sessions) : candidates
        ordered.prefix(count).forEach { evict($0, reason: .memoryPressure) }
    }

    // MARK: - Background Unloading

    private func setupBackgroundMonitoring() {
        teardownBackgroundMonitoring()
        appResignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleAppDidResignActive()
            }
        }
    }

    private func teardownBackgroundMonitoring() {
        if let observer = appResignObserver {
            NotificationCenter.default.removeObserver(observer)
            appResignObserver = nil
        }
    }

    private func handleAppDidResignActive() {
        guard mode.unloadsOnBackground, let sessions = tabs?.sessions else { return }
        sessions.filter(canUnloadInactive).forEach { evict($0, reason: .background) }
    }

    // MARK: - Loaded Page Budget

    private func enforceMaxLoadedTabs() {
        budgetRetryTimer?.invalidate()
        budgetRetryTimer = nil
        guard let maxTabs = mode.maxLoadedTabs, let sessions = tabs?.sessions else { return }

        // canUnloadInactive already leaves pinned tabs and favorites out of the count.
        let loaded = sessions.filter(canUnloadInactive)
        // Logged either way: silence here would be ambiguous between a cap that never binds and
        // code that never runs, which is exactly what made an earlier measurement useless.
        Self.log.notice(
            "budget check: cap \(maxTabs, privacy: .public), unloadable \(loaded.count, privacy: .public), loaded \(self.loadedCount, privacy: .public)")
        guard loaded.count > maxTabs else { return }

        // Grace period: pages accessed within the last 30 seconds stay.
        let gracePeriod: TimeInterval = 30
        let now = Date()
        let eligible = loaded.filter { session in
            guard let lastAccess = lastAccessTimes[session.itemID] else { return true }
            return now.timeIntervalSince(lastAccess) > gracePeriod
        }
        let toUnload = eligible.sorted { importance($0) < importance($1) }.prefix(max(0, loaded.count - maxTabs))
        Self.log.notice(
            "budget: cap \(maxTabs, privacy: .public), unloadable \(loaded.count, privacy: .public), evicting \(toUnload.count, privacy: .public)")
        toUnload.forEach { evict($0, reason: .budget) }

        // A burst can exceed the budget while every page is inside its grace period. Retry once
        // at the next expiry rather than waiting for another user action.
        if loaded.count - toUnload.count > maxTabs,
           let nextExpiry = loaded.compactMap({ session -> Date? in
               guard let accessed = lastAccessTimes[session.itemID] else { return nil }
               let expiry = accessed.addingTimeInterval(gracePeriod)
               return expiry > now ? expiry : nil
           }).min() {
            budgetRetryTimer = Timer.scheduledTimer(
                withTimeInterval: max(0.05, nextExpiry.timeIntervalSinceNow), repeats: false
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.enforceMaxLoadedTabs() }
            }
        }
    }
}
