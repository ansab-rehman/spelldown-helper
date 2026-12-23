import Foundation
import Testing
import SpelldownCore

private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let wordsURL = root.appendingPathComponent("Resources/words.tsv")

private func fixtureBoards() throws -> Boards {
    struct Row: Decodable { let word: String; let colors: String }
    struct File: Decodable { let boards: [[Row]] }
    let data = try Data(contentsOf: root.appendingPathComponent("fixtures/expected.json"))
    return try JSONDecoder().decode(File.self, from: data).boards.map {
        BoardState(rows: $0.map { GuessRow(word: $0.word, colors: $0.colors) })
    }
}

private func colors(_ guess: String, _ answer: String) -> String {
    feedback(guess: guess, answer: answer)
        .map { $0 == .green ? "g" : $0 == .yellow ? "y" : "x" }.joined()
}

private func row(_ word: String, _ answer: String) -> GuessRow {
    GuessRow(word: word, colors: colors(word, answer))
}

private func board(_ rows: (String, String)...) -> BoardState {
    BoardState(rows: rows.map { GuessRow(word: $0.0, colors: $0.1) })
}

private func boards(_ first: BoardState, _ second: BoardState = BoardState()) -> Boards {
    [first, second, BoardState(), BoardState()]
}

@Suite struct EngineTests {
    let solver: Solver

    init() throws { solver = try Solver(wordsURL: wordsURL) }

    @Test(arguments: [
        ("CRANE", "CRANE", "ggggg"),
        ("SPEED", "ABIDE", "xxyxy"),   // one E in the answer: only the first E is yellow
        ("SPEED", "ERASE", "yxyyx"),   // two Es
        ("EERIE", "THEME", "yxxxg"),   // green is taken before yellow
        ("ALLOY", "LOCAL", "yyyyx"),
        ("LLAMA", "HELLO", "yyxxx"),
        ("BOBBY", "ABBEY", "yxgxg"),
    ])
    func feedbackWithRepeats(guess: String, answer: String, expected: String) {
        #expect(colors(guess, answer) == expected)
    }

    @Test func scoring() {
        func points(_ g: String, _ a: String, _ rows: [GuessRow] = []) -> Int {
            Scoring.points(guess: g, answer: a, after: rows)
        }
        #expect(points("CRANE", "CRANE") == 5 * 15 + 20)
        #expect(points("NACRE", "CRANE") == 4 * 5 + 15)
        // A letter known from a yellow is worth 10 when placed, nothing when still misplaced.
        let yellowA = [row("ABOUT", "CRANE")]
        #expect(points("PLANT", "CRANE", yellowA) == 10 + 15)  // A was known, N is new
        #expect(points("SALSA", "CRANE", yellowA) == 0)
        // FLANK +0: the green A was already known.
        let topRight = [row("CORES", "HAIRY"), GuessRow(word: "BRAIN", colors: "xygxx")]
        #expect(points("FLANK", "CHAIR", topRight) == 0)
        // A second copy of a known letter is new.
        #expect(points("GEESE", "THEME", [GuessRow(word: "BEACH", colors: "xyxxx")]) == 10 + 15)
        // Solving after everything is known.
        #expect(points("CRANE", "CRANE", [row("NACRE", "CRANE")]) == 4 * 10 + 20)
    }

    @Test func expectedPointsMatchDirectScoring() throws {
        // Every answer left on these boards is listed in topAnswers, so the mean can be recomputed.
        let fixtures = try fixtureBoards()
        for i in [2, 3] {
            let advice = solver.advise(fixtures).boards[i]
            try #require(advice.remaining == advice.topAnswers.count)
            let best = try #require(advice.bestGuess)
            func expected(_ guess: String) -> Double {
                advice.topAnswers.reduce(0) {
                    $0 + $1.probability * Double(Scoring.points(guess: guess, answer: $1.word, after: fixtures[i].rows))
                }
            }
            #expect(abs(expected(best.word) - best.expectedPoints) < 1e-9)
            for word in advice.topAnswers.map(\.word) + ["CRANE", "SLATE", "EERIE", "CHASE"] {
                #expect(expected(word) <= best.expectedPoints + 1e-9)
            }
        }
    }

    @Test func fixtureCounts() throws {
        let advice = solver.advise(try fixtureBoards())
        #expect(advice.boards.map(\.remaining) == [255, 8, 1, 3])
        #expect(advice.boards.map(\.status) == [.open, .open, .open, .open])
        #expect(advice.boards[2].topAnswers.map(\.word) == ["SWISH"])
        #expect(advice.boards[2].bestGuess?.word == "SWISH")
        #expect(advice.boards[3].topAnswers.first?.word == "CACHE")
        #expect(advice.boards.allSatisfy { $0.topAnswers.count <= 5 && $0.bestGuess != nil })
        let points = advice.boards.map { $0.bestGuess!.expectedPoints }
        #expect(points[advice.bestBox!] == points.max())
    }

    @Test func openersOnEmptyBoxes() {
        let empty = solver.advise(boards(BoardState())).boards[0]
        #expect(empty.openers.map(\.word).prefix(3) == ["RAISE", "ARISE", "IRATE"])
        #expect(empty.openers.prefix(3).map { ($0.averageLeft * 10).rounded() / 10 } == [60.7, 63.5, 63.5])
        #expect(empty.openers.count == 5)
        #expect(empty.openers.map(\.averageLeft) == empty.openers.map(\.averageLeft).sorted())
    }

    @Test func noOpenersOnceABoxHasAGuess() throws {
        var input = try fixtureBoards()
        let before = solver.advise(input)
        #expect(before.boards.allSatisfy { $0.openers.isEmpty })
        // An empty box beside them does not change what they get.
        input[0] = BoardState()
        let after = solver.advise(input)
        #expect(after.boards[0].openers.count == 5)
        #expect(Array(after.boards[1...]) == Array(before.boards[1...]))
    }

    @Test func narrowingWithTwoWordsOrFewerIsTheLikeliest() throws {
        let advice = solver.advise(try fixtureBoards()).boards[2]
        #expect(advice.narrowing?.word == "SWISH")
        #expect(advice.narrowing?.averageLeft == 1)
    }

    @Test func narrowingOnFixtureBoards() throws {
        let advice = solver.advise(try fixtureBoards())
        for board in advice.boards {
            let narrowing = try #require(board.narrowing)
            #expect(narrowing.averageLeft >= 1 && narrowing.averageLeft < Double(max(2, board.remaining)))
        }
        // CACHE (99%), CAFFE and CAVIE: guessing CACHE solves it or leaves one.
        #expect(advice.boards[3].narrowing?.word == "CACHE")
        #expect(abs(advice.boards[3].narrowing!.averageLeft - 1) < 0.05)
    }

    @Test func noNarrowingOnEmptySolvedOrFinishedBoxes() {
        let out = BoardState(rows: Array(repeating: row("FUZZY", "CRANE"), count: 6))
        let advice = solver.advise([board(("CRANE", "ggggg")), out, BoardState(), board(("CRANE", "xxxxx"))])
        #expect(advice.boards.map { $0.narrowing == nil } == [true, true, true, false])
    }

    @Test func caresFleet() {
        let advice = solver.advise(boards(board(("CARES", "xxxgx"), ("FLEET", "xyygx"))))
        #expect(advice.boards[0].remaining == 28)
    }

    @Test func statuses() {
        let solved = board(("CRANE", "ggggg"))
        let impossible = board(("CRANE", "xxxxx"), ("CRANE", "gxxxx"))
        let out = BoardState(rows: Array(repeating: row("FUZZY", "CRANE"), count: 6))
        let advice = solver.advise([solved, impossible, out, BoardState()])
        #expect(advice.boards.map(\.status) == [.solved, .checkTiles, .outOfTries, .open])
        #expect(advice.boards[0].topAnswers.first?.word == "CRANE")
        #expect(advice.boards[1].remaining == 0)
        #expect(advice.boards[2].remaining > 0 && advice.boards[2].bestGuess == nil)
        #expect(advice.bestBox == 3)
        #expect(solver.advise([solved, solved, solved, solved]).bestBox == nil)
    }

    @Test func stabilizerNeedsThreeOfFive() {
        let good = boards(board(("WHALE", "xxyxx")))
        let bad = boards(board(("WHALE", "xxxxx")))
        var s = Stabilizer()
        s.ingest(good)
        s.ingest(nil)
        s.ingest(bad)
        s.ingest(good)
        #expect(s.boards[0].rows.isEmpty)
        s.ingest(nil)
        s.ingest(good)
        #expect(s.boards == good)
        for _ in 0..<50 { s.ingest(nil) }
        #expect(s.boards == good)
    }

    @Test func stabilizerIgnoresFlickerAndAddsRows() {
        let one = boards(board(("WHALE", "xxyxx")))
        let two = boards(board(("WHALE", "xxyxx"), ("FARMS", "xgxxx")))
        let empty = boards(BoardState())
        var s = Stabilizer()
        for _ in 0..<3 { s.ingest(one) }
        for _ in 0..<5 { s.ingest(empty) }
        #expect(s.boards == one)
        for _ in 0..<3 { s.ingest(two) }
        #expect(s.boards == two)
        #expect(s.gameID == 0)
    }

    @Test func stabilizerStartsNewGame() {
        let old = boards(board(("WHALE", "xxyxx"), ("FARMS", "xgxxx")), board(("CORES", "xxyxx")))
        let fresh = boards(BoardState(), board(("CRANE", "xxxxx")))
        var s = Stabilizer()
        for _ in 0..<5 { s.ingest(old) }
        for _ in 0..<30 { s.ingest(fresh) }
        #expect(s.boards == fresh)
        #expect(s.gameID == 1)
        s.reset()
        #expect(s.boards.allSatisfy { $0.rows.isEmpty })
    }

    @Test func stabilizerReplacesOneMisreadBoxWithoutNewGame() {
        let wrong = boards(board(("WHALE", "xxxxx")), board(("CORES", "xxyxx")))
        let right = boards(board(("WHALE", "xxyxx")), board(("CORES", "xxyxx")))
        var s = Stabilizer()
        for _ in 0..<3 { s.ingest(wrong) }
        for _ in 0..<20 { s.ingest(right) }
        #expect(s.boards == right)
        #expect(s.gameID == 0)
    }

    @Test func corrections() {
        let read = boards(board(("WHALE", "xxxxx")))
        var c = Corrections()
        c.set(box: 0, row: 0, column: 2, tile: Tile(letter: "A", color: .yellow))
        c.set(box: 1, row: 3, column: 0, tile: Tile(letter: "Z", color: .green))  // no such row
        #expect(c.apply(to: read) == boards(board(("WHALE", "xxyxx"))))
        c.clear()
        #expect(c.apply(to: read) == read)
    }

    @Test func timing() throws {
        let clock = ContinuousClock()
        // Gray rows with rare letters leave the most words; also empty boards.
        let cases: [(String, Boards)] = [
            ("fixtures", try fixtureBoards()),
            ("empty", Array(repeating: BoardState(), count: 4)),
            ("one rare row", ["FUZZY", "JIMPY", "VOZHD", "QAJAQ"].map { BoardState(rows: [GuessRow(word: $0, colors: "xxxxx")]) }),
            ("one common row", ["CRANE", "SLATE", "MOIST", "PUDGY"].map { BoardState(rows: [GuessRow(word: $0, colors: "xxxxx")]) }),
        ]
        for (name, input) in cases {
            var worst = Duration.zero
            var advice: Advice?
            for _ in 0..<5 {
                let t = clock.measure { advice = solver.advise(input) }
                worst = max(worst, t)
            }
            print("TIMING advise \(name): worst of 5 \(worst), remaining \(advice!.boards.map(\.remaining))")
            #if !DEBUG
            #expect(worst < .milliseconds(200))
            #endif
        }
        let load = try clock.measure { _ = try Solver(wordsURL: wordsURL) }
        print("TIMING load words: \(load)")
    }
}
