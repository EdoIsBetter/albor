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

print(failures == 0 ? "ramble-check: all passed" : "ramble-check: \(failures) failed")
exit(failures == 0 ? 0 : 1)
