import Foundation

var failures = 0
func check(_ raw: String, _ surface: AlborRambleSurface, _ expected: String, line: Int = #line) {
    let got = AlborRambleRules.clean(raw, surface: surface)
    if got != expected {
        failures += 1
        print("FAIL line \(line): \(surface)\n  in:  \(raw)\n  got: \(got)\n  want: \(expected)")
    }
}

// Fillers and stutters.
check("um so i think we should uh go to the the store", .notes, "So I think we should go to the store.")
check("I I want to book a flight", .ask, "I want to book a flight.")
check("what's the weather like in amsterdam", .ask, "What's the weather like in amsterdam?")
check("how do i reset my password", .ask, "How do I reset my password?")
// Pairs English really has.
check("he said that that was fine", .notes, "He said that that was fine.")
check("she had had enough", .notes, "She had had enough.")
// Self-correction.
check("Book it for friday. Scratch that, book it for monday", .notes, "Book it for monday.")
check("meet at noon scratch that meet at one", .notes, "Meet at one.")
// Spoken formatting.
check("buy milk new line buy eggs new line buy bread", .notes, "Buy milk\nBuy eggs\nBuy bread.")
check("first part new paragraph second part", .notes, "First part\n\nSecond part.")
// Search: one line, no closing stop.
check("best pizza in rotterdam.", .search, "Best pizza in rotterdam")
check("um cheap flights to lisbon", .search, "Cheap flights to lisbon")
check("what is the capital of france?", .search, "What is the capital of france?")
// Spacing and commas.
check("well , uh , i guess so", .notes, "Well, I guess so.")
// Empty stays empty.
check("   ", .notes, "")
check("um uh", .search, "")

// Long notes split into paragraphs.
let long = Array(repeating: "This is a sentence with several words in it.", count: 9).joined(separator: " ")
let split = AlborRambleRules.clean(long, surface: .notes)
if !split.contains("\n\n") { failures += 1; print("FAIL: a long note was not split into paragraphs") }

// A pause that restarts the recogniser's transcript keeps what came before.
func transcript(_ updates: [String], commitAfter: Set<Int> = [], line: Int = #line) -> String {
    var t = AlborRambleTranscript()
    for (i, u) in updates.enumerated() { t.update(u); if commitAfter.contains(i) { t.commitCurrent() } }
    return t.text
}
func expect(_ got: String, _ want: String, line: Int = #line) {
    if got != want { failures += 1; print("FAIL line \(line): transcript\n  got:  \(got)\n  want: \(want)") }
}
// Ordinary growth and a revised tail do not restart.
expect(transcript(["I think", "I think we should", "I think we should go to the store"]), "I think we should go to the store")
expect(transcript(["recognise speech today and", "recognise speech today and then"]), "recognise speech today and then")
// A pause: the next partial is a fresh short transcript.
expect(transcript(["I think we should go to the store", "and buy", "and buy some milk"]), "I think we should go to the store and buy some milk")
// Two pauses.
expect(transcript(["first part of the thing", "second part", "second part of it", "third", "third bit"]), "first part of the thing second part of it third bit")
// The recogniser says an utterance is final, then goes on.
expect(transcript(["hello there my friend", "how are you"], commitAfter: [0]), "hello there my friend how are you")
// Short ones are revisions, not restarts.
expect(transcript(["two", "to"]), "to")
// The owner's sentence (23 Dec 2026): a capital left by a pause goes, one that may be a name stays.
expect(transcript(["Is there a formula behind the naming system of elements?", "Using this formula you could", "Then name any element from its name"], commitAfter: [0, 1]),
       "Is there a formula behind the naming system of elements? Using this formula you could then name any element from its name")
expect(transcript(["I had lunch with", "Sam on Friday"], commitAfter: [0]), "I had lunch with Sam on Friday")
expect(transcript(["yesterday", "I went home"], commitAfter: [0]), "yesterday I went home")
check("using this you could Then name IT and Sam", .notes, "Using this you could then name IT and Sam.")
// A question earlier on doesn't make the last sentence one.
check("Is it open? We could go tomorrow", .ask, "Is it open? We could go tomorrow.")
// A second Ramble in the same field.
expect(AlborRambleRules.fitted("Then name it", after: "the elements"), " then name it")
expect(AlborRambleRules.fitted("Meaning, using this", after: "the elements"), " Meaning, using this")
expect(AlborRambleRules.fitted("Then name it", after: "Done."), " Then name it")
expect(AlborRambleRules.fitted("Then name it", after: "Done.\n"), "Then name it")
expect(AlborRambleRules.fitted("Hello", after: ""), "Hello")
expect(AlborRambleRules.fitted("new", after: "a ", before: "word"), "new ")
print(failures == 0 ? "ramble-check: all passed" : "ramble-check: \(failures) failed")
exit(failures == 0 ? 0 : 1)
