// Licensed under GPL-3.0. See LICENSE.
//
//  AlborCallSound.swift
//  Albor
//
//  Both sides of a call (owner, 25 Dec 2026): your microphone and what the call's app plays, as one sound. And which app
//  has a call: macOS tells which processes use the microphone and the speakers; one of the apps people call with that uses
//  both is in a call. The list of apps follows side-huddle (docs.rs/crate/side-huddle, MIT). See THIRD_PARTY_NOTICES.md.
//
//  Nothing here knows about the app, so scripts/albor/call-check can run it.

import AVFoundation
import CoreAudio

// MARK: - Mixing

/// Two sounds with clocks of their own into one. The first sets the pace; the second fills in what it has.
final class AlborSoundMixer {
    /// More of the second than this is waiting: its clock runs ahead, and the oldest goes.
    static let most = 0.4
    private var waiting: [Float] = []
    private let limit: Int

    init(rate: Double) { limit = Int(rate * Self.most) }

    func add(second: UnsafeBufferPointer<Float>) {
        waiting.append(contentsOf: second)
        if waiting.count > limit { waiting.removeFirst(waiting.count - limit) }
    }

    /// Adds what is waiting to `first`, in place.
    func mix(into first: UnsafeMutableBufferPointer<Float>) {
        let count = min(first.count, waiting.count)
        for i in 0..<count { first[i] = max(-1, min(1, first[i] + waiting[i])) }
        waiting.removeFirst(count)
    }
}

// MARK: - Who is in a call

struct AlborAudioUser: Equatable {
    var object: AudioObjectID
    var pid: pid_t
    var bundle: String
    var hears: Bool
    var plays: Bool
}

enum AlborCallApps {
    /// Part of the bundle id, and what people call it. Helpers carry their app's id ("com.hnc.Discord.helper").
    static let known: [(id: String, name: String)] = [
        ("us.zoom.xos", "Zoom"), ("com.microsoft.teams", "Teams"), ("com.apple.facetime", "FaceTime"), ("com.apple.avconferenced", "FaceTime"),
        ("cisco.webex", "Webex"), ("webexmeetings", "Webex"), ("com.tinyspeck.slackmacgap", "Slack"), ("com.hnc.discord", "Discord"),
        ("net.whatsapp", "WhatsApp"), ("org.whispersystems.signal", "Signal"), ("ru.keepcoder.telegram", "Telegram"), ("com.skype", "Skype"),
    ]

    static func name(_ bundle: String) -> String? {
        let bundle = bundle.lowercased()
        return known.first { bundle.contains($0.id) }?.name
    }

    /// A call that began goes on while its app still uses sound: with your microphone off it only plays.
    static func goesOn(_ app: String, in users: [AlborAudioUser]) -> [AudioObjectID]? {
        let its = users.filter { name($0.bundle) == app }
        return its.contains { $0.hears || $0.plays } ? its.map(\.object) : nil
    }

    /// The call going on, if any: an app that hears and plays, in one process or several. `tabs` is what plays Albor's own pages.
    static func call(in users: [AlborAudioUser], tabs: pid_t?) -> (name: String?, objects: [AudioObjectID])? {
        if let tabs, let user = users.first(where: { $0.pid == tabs }), user.hears, user.plays { return (nil, [user.object]) }
        for app in Set(users.compactMap { $0.hears ? name($0.bundle) : nil }).sorted() {
            let its = users.filter { name($0.bundle) == app }
            if its.contains(where: \.plays) { return (app, its.map(\.object)) }
        }
        return nil
    }
}

/// The pages people meet on (owner, 25 Dec 2026: "the same way Whisper does"): there the microphone alone is a call, so
/// nobody else has to talk first.
enum AlborMeetingSites {
    struct Meeting: Equatable {
        /// One meeting. Another link is another call.
        var id: String
        /// The address is that of a meeting, not just of a site that has them: there, sound alone is a call too, for who joins muted.
        var sure: Bool
    }

    static func meeting(_ url: URL?) -> Meeting? {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return nil }
        let path = url.path(), parts = path.split(separator: "/").map(String.init)
        func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        func sure(_ yes: Bool) -> Meeting? { yes ? Meeting(id: host + path, sure: true) : nil }
        if host == "meet.google.com" {
            return sure(parts.first?.wholeMatch(of: #/[a-z]{3,4}-[a-z]{4}-[a-z]{3,4}/#) != nil || parts.first == "lookup")
        }
        if on("zoom.us") || on("zoom.com") { return sure(parts.contains("wc")) }
        if host == "meet.jit.si" || on("whereby.com") { return sure(parts.count == 1) }
        if host == "facetime.apple.com" { return sure(parts.first == "join") }
        for site in ["teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft", "webex.com", "app.slack.com", "discord.com"] where on(site) {
            return Meeting(id: site, sure: false)
        }
        return nil
    }
}

enum AlborAudioUsers {
    static func all() -> [AlborAudioUser] {
        objects().map { o in
            AlborAudioUser(object: o, pid: number(o, kAudioProcessPropertyPID, pid_t(-1)), bundle: bundle(o),
                           hears: number(o, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 0, plays: number(o, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0)
        }
    }

    static func objects() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyProcessObjectList), size = UInt32(0)
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return [] }
        return Array(list.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static func address(_ property: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: property, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func number<T: BitwiseCopyable>(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, _ none: T) -> T {
        var address = address(property), value = none, size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) } == noErr ? value : none
    }

    private static func bundle(_ object: AudioObjectID) -> String {
        var address = address(kAudioProcessPropertyBundleID), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<CFString?>.size)
        guard withUnsafeMutablePointer(to: &value, { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }
}

// MARK: - Watching

/// Says when who uses the microphone may have changed. Asks nothing of the Mac while nobody does.
final class AlborMicrophoneWatch {
    private let changed: () -> Void, played: () -> Void
    private var watched: Set<AudioObjectID> = []
    private lazy var heard: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.changed() }
    private lazy var sounded: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.played() }
    private lazy var listed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.look(); self?.changed() }

    /// Both come on the main queue; `played` when a process begins or stops to play.
    init(played: @escaping () -> Void = {}, _ changed: @escaping () -> Void) {
        (self.changed, self.played) = (changed, played)
        var address = AlborAudioUsers.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listed)
        look()
    }

    private func look() {
        let now = Set(AlborAudioUsers.objects())
        var address = AlborAudioUsers.address(kAudioProcessPropertyIsRunningInput)
        for object in now.subtracting(watched) { AudioObjectAddPropertyListenerBlock(object, &address, .main, heard) }
        for object in watched.subtracting(now) { AudioObjectRemovePropertyListenerBlock(object, &address, .main, heard) }
        address = AlborAudioUsers.address(kAudioProcessPropertyIsRunningOutput)
        for object in now.subtracting(watched) { AudioObjectAddPropertyListenerBlock(object, &address, .main, sounded) }
        for object in watched.subtracting(now) { AudioObjectRemovePropertyListenerBlock(object, &address, .main, sounded) }
        watched = now
    }

    func stop() {
        var address = AlborAudioUsers.address(kAudioProcessPropertyIsRunningInput)
        for object in watched { AudioObjectRemovePropertyListenerBlock(object, &address, .main, heard) }
        address = AlborAudioUsers.address(kAudioProcessPropertyIsRunningOutput)
        for object in watched { AudioObjectRemovePropertyListenerBlock(object, &address, .main, sounded) }
        address = AlborAudioUsers.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listed)
        watched = []
    }
}
