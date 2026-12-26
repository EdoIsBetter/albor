// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLectureSound.swift
//  Albor
//
//  Where a lecture's sound comes from (24 Dec 2026): the microphone, what Albor's own tabs play, or both sides of a call.
//
//  Pages play their sound in WebKit's GPU process, one for all of Albor's tabs, and Core Audio lets an app listen in on a
//  process (macOS 14.4). So for a lecture it is only ever Albor's own sound, but it can't be told apart by tab. Another app's is heard only when you
//  chose to record a call in it.
//  The steps follow AudioCap (github.com/insidegui/AudioCap, BSD 2-Clause). See THIRD_PARTY_NOTICES.md.

import AVFoundation
import CoreAudio

protocol AlborLectureSound: AnyObject {
    /// `heard` is called on an audio thread, with a buffer that is its own.
    func start(_ heard: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws
    func stop()
}

enum AlborLectureSoundError: Error { case noMicrophone, noTabSound, core(OSStatus) }

final class AlborLectureMicrophone: AlborLectureSound {
    private var engine: AVAudioEngine?

    func start(_ heard: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let engine = AVAudioEngine(), format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AlborLectureSoundError.noMicrophone }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in heard(buffer) }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
}

/// You and the others: the microphone sets the pace, what the call plays goes on top.
final class AlborCallSound: AlborLectureSound {
    private let you: AlborLectureSound, others: AlborTabSound
    private let lock = NSLock(), mixer = AlborSoundMixer(rate: AlborLectureFile.format.sampleRate)

    init(you: AlborLectureSound = AlborLectureMicrophone(), objects: [AudioObjectID]) { (self.you, others) = (you, AlborTabSound(objects: objects)) }

    func start(_ heard: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let yours = AlborLectureConverter(to: AlborLectureFile.format), theirs = AlborLectureConverter(to: AlborLectureFile.format)
        do {
            try others.start { [lock, mixer] buffer in
                guard let sound = theirs.convert(buffer), let data = sound.floatChannelData else { return }
                lock.withLock { mixer.add(second: UnsafeBufferPointer(start: data[0], count: Int(sound.frameLength))) }
            }
            try you.start { [lock, mixer] buffer in
                guard let sound = yours.convert(buffer), let data = sound.floatChannelData else { return }
                lock.withLock { mixer.mix(into: UnsafeMutableBufferPointer(start: data[0], count: Int(sound.frameLength))) }
                heard(sound)
            }
        } catch { stop(); throw error }
    }

    func stop() { you.stop(); others.stop() }
}

final class AlborTabSound: AlborLectureSound {
    private let find: () throws -> [AudioObjectID]
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown), io: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "albor.lecture.tabs", qos: .userInitiated)

    /// The process that plays Albor's pages (`WKWebView._gpuProcessIdentifier`).
    init(process: pid_t) {
        find = {
            var pid = process, object = AudioObjectID(kAudioObjectUnknown)
            try Self.read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyTranslatePIDToProcessObject, into: &object, for: &pid)
            // It is only there once a page has played something.
            guard object != kAudioObjectUnknown else { throw AlborLectureSoundError.noTabSound }
            return [object]
        }
    }

    /// The processes of a call's app.
    init(objects: [AudioObjectID]) { find = { objects } }

    func start(_ heard: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        do { try begin(heard) } catch { stop(); throw error }
    }

    private func begin(_ heard: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let description = CATapDescription(stereoMixdownOfProcesses: try find())
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try Self.check(AudioHardwareCreateProcessTap(description, &tap))
        var stream = AudioStreamBasicDescription()
        try Self.read(tap, kAudioTapPropertyFormat, into: &stream)
        guard let format = AVAudioFormat(streamDescription: &stream) else { throw AlborLectureSoundError.noTabSound }

        // The tap needs a device to keep time by: the one you are listening on.
        var output = AudioObjectID(kAudioObjectUnknown), name: CFString = "" as CFString
        try Self.read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, into: &output)
        try withUnsafeMutablePointer(to: &name) { try Self.read(output, kAudioDevicePropertyDeviceUID, raw: $0, size: UInt32(MemoryLayout<CFString>.size)) }
        let parts: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Albor Lecture",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: name,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            // AudioCap waits for the process to begin playing. Here silence must come too: the time runs from the click, and the
            // recorder can tell a quiet tab from a broken one.
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: name]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        try Self.check(AudioHardwareCreateAggregateDevice(parts as CFDictionary, &device))
        try Self.check(AudioDeviceCreateIOProcIDWithBlock(&io, device, queue) { _, input, _, _, _ in
            guard let shared = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil),
                  let own = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(1, shared.frameLength)) else { return }
            own.frameLength = shared.frameLength
            let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)), to = UnsafeMutableAudioBufferListPointer(own.mutableAudioBufferList)
            for (a, b) in zip(from, to) { if let a = a.mData, let target = b.mData { memcpy(target, a, Int(min(b.mDataByteSize, from[0].mDataByteSize))) } }
            heard(own)
        })
        try Self.check(AudioDeviceStart(device, io))
    }

    func stop() {
        if device != kAudioObjectUnknown {
            if let io { AudioDeviceStop(device, io); AudioDeviceDestroyIOProcID(device, io) }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        (io, device, tap) = (nil, AudioObjectID(kAudioObjectUnknown), AudioObjectID(kAudioObjectUnknown))
    }

    deinit { stop() }

    private static func check(_ status: OSStatus) throws { if status != noErr { throw AlborLectureSoundError.core(status) } }

    private static func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, into value: inout T) throws {
        try withUnsafeMutablePointer(to: &value) { try read(object, property, raw: $0, size: UInt32(MemoryLayout<T>.size)) }
    }
    private static func read<T: BitwiseCopyable, Q: BitwiseCopyable>(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, into value: inout T, for qualifier: inout Q) throws {
        var address = AudioObjectPropertyAddress(mSelector: property, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        try check(AudioObjectGetPropertyData(object, &address, UInt32(MemoryLayout<Q>.size), &qualifier, &size, &value))
    }
    private static func read(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, raw: UnsafeMutableRawPointer, size: UInt32) throws {
        var address = AudioObjectPropertyAddress(mSelector: property, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), size = size
        try check(AudioObjectGetPropertyData(object, &address, 0, nil, &size, raw))
    }
}
