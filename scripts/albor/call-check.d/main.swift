// Checks how a call is spotted and how its two sides become one sound (App/Albor/AlborCallSound.swift). No microphone.
import AVFoundation
import CoreAudio

var failed = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failed += 1 } }
func user(_ o: UInt32, _ pid: Int32, _ bundle: String, _ hears: Bool, _ plays: Bool) -> AlborAudioUser { .init(object: o, pid: pid, bundle: bundle, hears: hears, plays: plays) }
func call(_ users: [AlborAudioUser], tabs: pid_t? = 9) -> String { AlborCallApps.call(in: users, tabs: tabs).map { "\($0.name ?? "tab") \($0.objects)" } ?? "none" }

check(call([]) == "none", "nobody uses sound")
check(call([user(1, 5, "us.zoom.xos", true, true)]) == "Zoom [1]", "Zoom in a call")
check(call([user(1, 5, "us.zoom.xos", false, true)]) == "none", "Zoom only plays a sound")
check(call([user(1, 5, "us.zoom.xos", true, false)]) == "none", "Zoom only tries the microphone")
check(call([user(1, 5, "com.hnc.Discord.helper.Renderer", true, false), user(2, 6, "com.hnc.Discord.helper", false, true)]) == "Discord [1, 2]", "hears in one process, plays in another")
check(call([user(1, 5, "com.microsoft.teams2.modulehost", true, true)]) == "Teams [1]", "Teams' helper")
check(call([user(1, 9, "com.apple.WebKit.GPU", true, true)]) == "tab [1]", "a call in one of Albor's tabs")
check(call([user(1, 8, "com.apple.WebKit.GPU", true, true)]) == "none", "a call in another WebKit app is not Albor's")
check(call([user(1, 5, "com.electron.wispr-flow", true, true)]) == "none", "dictation is not a call")
check(call([user(1, 5, "com.spotify.client", false, true), user(2, 6, "com.apple.VoiceMemos", true, false)]) == "none", "music and a voice memo are not a call")

let mixer = AlborSoundMixer(rate: 1000)
func add(_ s: [Float]) { s.withUnsafeBufferPointer { mixer.add(second: $0) } }
func mix(_ s: [Float]) -> [Float] { var s = s; s.withUnsafeMutableBufferPointer { mixer.mix(into: $0) }; return s }
check(mix([0.1, 0.2]) == [0.1, 0.2], "only you talk")
add([0.5, 0.5, 0.5]); check(mix([0, 0.25]) == [0.5, 0.75], "both at once")
check(mix([0, 0]) == [0.5, 0], "the rest comes next, once")
add([0.9]); check(mix([0.9]) == [1], "loud on both sides stays in range")
add((0..<1000).map { Float($0) / 1000 }); check(abs(mix([0])[0] - 0.6) < 0.001, "too far ahead: the oldest goes")

let real = AlborAudioUsers.all()
check(!real.isEmpty && real.contains { $0.pid > 0 && !$0.bundle.isEmpty }, "macOS says who uses sound (\(real.count) processes)")
print("in a call right now:", call(real, tabs: nil))

// The watch has to notice a new process that uses sound.
var told = 0
let watch = AlborMicrophoneWatch { told += 1 }
let player = Process(); player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay"); player.arguments = ["-v", "0", "/System/Library/Sounds/Glass.aiff"]
try player.run()
RunLoop.main.run(until: Date() + 4)
watch.stop()
check(told > 0, "notices a process that begins to use sound (\(told))")
print(failed == 0 ? "all passed" : "\(failed) FAILED"); exit(failed == 0 ? 0 : 1)
