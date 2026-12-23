import Foundation
import Testing
import SpelldownCore

private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

private func solved(_ answer: String, after guesses: [String] = ["FUZZY"]) -> BoardState {
    BoardState(rows: (guesses + [answer]).map { guess in
        GuessRow(tiles: zip(guess, feedback(guess: guess, answer: answer)).map { Tile(letter: $0.0, color: $0.1) })
    })
}

private func four(_ first: BoardState, _ second: BoardState = BoardState()) -> Boards {
    [first, second, BoardState(), BoardState()]
}

private func temporaryFolder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("spelldown-test-\(UUID().uuidString)")
}

private func observe(_ learned: inout LearnedWords, _ boards: Boards, game: Int, corrected: Int? = nil) -> Bool {
    learned.observe(boards, game: game, corrected: corrected, knows: { _ in true })
}

@Suite struct LearnedTests {
    @Test func countsOncePerBoxPerGame() {
        var learned = LearnedWords(directory: temporaryFolder())
        do { let changed = observe(&learned, four(solved("CRANE")), game: 0); #expect(changed) }
        for _ in 0..<20 { let changed = observe(&learned, four(solved("CRANE")), game: 0); #expect(!changed) }
        // Cleared and read again (New game pressed, camera restarted): the same board.
        do { let changed = observe(&learned, four(BoardState()), game: 1); #expect(!changed) }
        do { let changed = observe(&learned, four(solved("CRANE")), game: 1); #expect(!changed) }
        #expect(learned.counts == ["CRANE": 1])
        // Another game, another box.
        do { let changed = observe(&learned, four(solved("CRANE", after: ["MOIST"]), solved("SLATE")), game: 2); #expect(changed) }
        #expect(learned.counts == ["CRANE": 2, "SLATE": 1])
    }

    @Test func correctionReplacesTheMisreadWord() {
        var learned = LearnedWords(directory: temporaryFolder())
        _ = observe(&learned, four(solved("CRANE")), game: 0)
        do { let changed = observe(&learned, four(solved("CRATE")), game: 0, corrected: 0); #expect(changed) }
        #expect(learned.counts == ["CRATE": 1])
        // Edited so that it is no longer solved.
        do { let changed = observe(&learned, four(BoardState()), game: 0, corrected: 0); #expect(changed) }
        #expect(learned.counts.isEmpty)
    }

    @Test func rejectsUnknownAndInconsistentWords() throws {
        let solver = try Solver(wordsURL: root.appendingPathComponent("Resources/words.tsv"))
        var learned = LearnedWords(directory: temporaryFolder())
        var wrong = solved("CRANE")
        wrong.rows[0] = GuessRow(word: "FUZZY", colors: "ggggx")
        for board in [solved("QZXVK"), wrong] {
            let changed = learned.observe(four(board), game: 0, knows: solver.knows)
            #expect(!changed)
        }
        #expect(learned.counts.isEmpty)
    }

    @Test func reloadsAndForgets() {
        let folder = temporaryFolder()
        var learned = LearnedWords(directory: folder)
        _ = observe(&learned, four(solved("CRANE")), game: 0)
        var again = LearnedWords(directory: folder)
        #expect(again.counts == ["CRANE": 1])
        do { let changed = observe(&again, four(solved("CRANE")), game: 0); #expect(!changed) }  // same board after a relaunch
        again.forget()
        do { let changed = observe(&again, four(solved("CRANE")), game: 0); #expect(!changed) }
        #expect(LearnedWords(directory: folder).counts.isEmpty)
    }

    @Test func damagedFileIsKeptAside() throws {
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: folder.appendingPathComponent(LearnedWords.fileName))
        var learned = LearnedWords(directory: folder)
        #expect(learned.counts.isEmpty)
        do { let changed = observe(&learned, four(solved("CRANE")), game: 0); #expect(changed) }
        let aside = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.contains("damaged") }
        #expect(aside.count == 1)
        #expect(try String(contentsOf: folder.appendingPathComponent(aside[0]), encoding: .utf8) == "not json")
    }

    @Test func learnedWordsRankHigherWithoutHidingOthers() throws {
        var solver = try Solver(wordsURL: root.appendingPathComponent("Resources/words.tsv"))
        // CACHE, CAFFE and CAVIE are left.
        let board = four(BoardState(rows: [("BORES", "xxxyx"), ("DEALT", "xyyxx"), ("CAUSE", "ggxxg")]
            .map { GuessRow(word: $0.0, colors: $0.1) }))
        let before = solver.advise(board).boards[0]
        solver.learn(["CAVIE": 3])
        let after = solver.advise(board).boards[0]
        #expect(after.remaining == before.remaining)
        #expect(Set(after.topAnswers.map(\.word)) == Set(before.topAnswers.map(\.word)))
        func chance(_ a: BoardAdvice) -> Double { a.topAnswers.first { $0.word == "CAVIE" }!.probability }
        #expect(chance(after) > chance(before))
        solver.learn(["CAVIE": 50])
        let capped = solver.advise(board).boards[0]
        #expect(chance(capped) == chance(after))
        solver.learn([:])
        #expect(solver.advise(board).boards[0] == before)
    }
}
