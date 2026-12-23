import Foundation

// CONTRACT: public signatures used by the app.
public struct RankedWord: Sendable, Equatable {
    public var word: String        // uppercase
    public var probability: Double // among this box's remaining words
}

public struct ScoredGuess: Sendable, Equatable {
    public var word: String        // uppercase
    public var expectedPoints: Double
}

/// A first guess that narrows the answers down the most, whatever colors come back.
public struct Opener: Sendable, Equatable {
    public var word: String         // uppercase
    public var averageLeft: Double  // answers still possible after it, averaged over all answers
}

/// The guess that best splits the words still possible, whether or not it can be the answer.
public struct NarrowingGuess: Sendable, Equatable {
    public var word: String         // uppercase
    public var averageLeft: Double  // words still possible after it, weighted by likelihood
}

public struct BoardAdvice: Sendable, Equatable {
    public enum Status: Sendable, Equatable { case open, solved, checkTiles, outOfTries }
    public var status: Status
    public var remaining: Int
    public var topAnswers: [RankedWord]   // at most 5
    public var bestGuess: ScoredGuess?
    public var openers: [Opener] = []     // at most 5, only for a box with no guesses
    public var narrowing: NarrowingGuess? // only for an open box with a guess
}

public struct Advice: Sendable, Equatable {
    public var boards: [BoardAdvice]  // 4
    public var bestBox: Int?          // box worth playing now
}

public struct Solver: Sendable {
    static let maxRows = 6
    /// Narrowing looks only at this many of the likeliest fitting words, to stay fast.
    static let narrowingLimit = 2000
    private var words: [Word]
    private let openers = OpenerCache()

    public init(wordsURL: URL) throws {
        words = try loadWords(wordsURL)
    }

    public func knows(_ word: String) -> Bool {
        index(of: word) != nil
    }

    private func index(of word: String) -> Int? {
        words.firstIndex { $0.text == word }
    }

    /// Ranks words the game has used higher. Replaces what was learned before.
    public mutating func learn(_ counts: [String: Int]) {
        for i in words.indices {
            let seen = counts[words[i].text] ?? 0
            if seen > 0 || words[i].isLearned { words[i].learn(seen: seen) }
        }
    }

    public func advise(_ boards: Boards) -> Advice {
        let advice = boards.map(advise(board:))
        // Most expected points now; on a tie the box closer to solved, then the earlier one.
        let best = advice.indices
            .filter { advice[$0].bestGuess != nil }
            .min { a, b in
                let x = advice[a], y = advice[b]
                let p = x.bestGuess!.expectedPoints, q = y.bestGuess!.expectedPoints
                return p != q ? p > q : x.remaining < y.remaining
            }
        return Advice(boards: advice, bestBox: best)
    }

    /// Indices of the words that would have produced every row's colors.
    private func candidates(_ rows: [GuessRow]) -> [Int] {
        var constraints: [(Letters, Pattern)] = []
        for row in rows {
            guard row.tiles.count == 5, let g = letters(row.word) else { return [] }
            constraints.append((g, pattern(row.colors)))
        }
        return words.indices.filter { i in
            constraints.allSatisfy { pattern(guess: $0.0, answer: words[i].letters) == $0.1 }
        }
    }

    private func advise(board: BoardState) -> BoardAdvice {
        if let row = board.rows.first(where: \.isSolved) {
            return BoardAdvice(status: .solved, remaining: 1,
                               topAnswers: [RankedWord(word: row.word, probability: 1)], bestGuess: nil)
        }
        let fits = candidates(board.rows)
        guard !fits.isEmpty else {
            return BoardAdvice(status: .checkTiles, remaining: 0, topAnswers: [], bestGuess: nil)
        }
        let total = fits.reduce(0) { $0 + words[$1].weight }
        let top = fits.sorted {
            words[$0].weight != words[$1].weight ? words[$0].weight > words[$1].weight : words[$0].text < words[$1].text
        }.prefix(5).map { RankedWord(word: words[$0].text, probability: words[$0].weight / total) }
        let out = board.rows.count >= Self.maxRows
        return BoardAdvice(status: out ? .outOfTries : .open, remaining: fits.count, topAnswers: Array(top),
                           bestGuess: out ? nil : bestGuess(fits: fits, total: total, rows: board.rows),
                           openers: board.rows.isEmpty ? openers.get(words) : [],
                           narrowing: out || board.rows.isEmpty ? nil : narrowing(fits: fits, total: total))
    }

    /// Lowest sum of (likelihood of each color pattern)^2, less half the chance of solving outright.
    /// Ties go to the likelier answer, then the earlier word.
    private func narrowing(fits: [Int], total: Double) -> NarrowingGuess {
        let likeliest = fits.sorted {
            words[$0].weight != words[$1].weight ? words[$0].weight > words[$1].weight : words[$0].text < words[$1].text
        }
        var best = likeliest[0]
        if fits.count > 2 {
            let pool = Array(likeliest.prefix(Self.narrowingLimit))
            var chance = [Double](repeating: 0, count: words.count)  // of being the answer
            for w in pool { chance[w] = words[w].weight / total }
            let guesses = words.indices.filter { words[$0].isAnswer || words[$0].isLearned || chance[$0] > 0 }

            var scores = [Double](repeating: 0, count: guesses.count)
            let chunks = min(64, guesses.count)
            scores.withUnsafeMutableBufferPointer { buffer in
                nonisolated(unsafe) let out = buffer  // each chunk writes its own slots
                DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
                    var mass = [Double](repeating: 0, count: solvedPattern + 1)
                    for g in stride(from: chunk, to: guesses.count, by: chunks) {
                        let guess = words[guesses[g]].letters
                        for w in pool { mass[pattern(guess: guess, answer: words[w].letters)] += chance[w] }
                        var squares = 0.0
                        for i in mass.indices {
                            squares += mass[i] * mass[i]
                            mass[i] = 0
                        }
                        out[g] = squares - 0.5 * chance[guesses[g]]
                    }
                }
            }
            var bestScore = Double.infinity
            for (g, w) in guesses.enumerated() {
                let score = scores[g]
                let tie = abs(score - bestScore) <= 1e-12
                if (!tie && score < bestScore)
                    || (tie && (chance[w] > chance[best] || (chance[w] == chance[best] && words[w].text < words[best].text))) {
                    best = w
                    bestScore = score
                }
            }
        }

        var mass = [Double](repeating: 0, count: solvedPattern + 1)
        var count = [Int](repeating: 0, count: solvedPattern + 1)
        for w in fits {
            let p = pattern(guess: words[best].letters, answer: words[w].letters)
            mass[p] += words[w].weight / total
            count[p] += 1
        }
        let left = mass.indices.reduce(0.0) { $0 + mass[$1] * Double(count[$1]) }
        return NarrowingGuess(word: words[best].text, averageLeft: left)
    }

    /// The word, answer or not, with the most expected points (see `Scoring`).
    private func bestGuess(fits: [Int], total: Double, rows: [GuessRow]) -> ScoredGuess {
        let known = Revealed(rows)
        // position[i * 26 + c]: chance the answer has c at i.
        var position = [Double](repeating: 0, count: 5 * 26)
        // atLeast[c * 6 + n]: chance the answer has n or more copies of c.
        var atLeast = [Double](repeating: 0, count: 26 * 6)
        var chance = [Double](repeating: 0, count: words.count)  // of being the answer
        var copies = [Int](repeating: 0, count: 26)
        for w in fits {
            let p = words[w].weight / total
            chance[w] = p
            let l = array(words[w].letters)
            for (i, c) in l.enumerated() {
                position[i * 26 + c] += p
                copies[c] += 1
                atLeast[c * 6 + copies[c]] += p
            }
            for c in l { copies[c] = 0 }
        }
        for i in 0..<5 {
            if let c = known.green[i] { position[i * 26 + c] = 0 }  // already placed: no points
        }
        // Copies of c that earn nothing before any green position in the guess is counted.
        let unplaced = (0..<26).map { known.counted($0, in: [-1, -1, -1, -1, -1]) }

        var bestIndex = 0
        var bestPoints = -1.0
        var guess = [Int](repeating: 0, count: 5)
        for w in words.indices {
            (guess[0], guess[1], guess[2], guess[3], guess[4]) = words[w].letters
            var points = Scoring.solve * chance[w]
            for i in 0..<5 {
                let c = guess[i]
                points += Scoring.placed * position[i * 26 + c]
                // This is the nth copy of c in the guess; it is new if n exceeds what is counted.
                var n = 1
                for j in 0..<i where guess[j] == c { n += 1 }
                var counted = unplaced[c]
                for j in 0..<5 where guess[j] == c && known.green[j] == c { counted += 1 }
                if n > counted { points += Scoring.newLetter * atLeast[c * 6 + n] }
            }
            // Ties (within rounding) go to the likelier answer, then the earlier word.
            if points > bestPoints + 1e-9 || (points > bestPoints - 1e-9 && chance[w] > chance[bestIndex]) {
                bestIndex = w
                bestPoints = points
            }
        }
        return ScoredGuess(word: words[bestIndex].text, expectedPoints: bestPoints)
    }
}

/// The openers depend only on the word list, so they are worked out once, when first needed.
private final class OpenerCache: @unchecked Sendable {
    private let lock = NSLock()
    private var cached: [Opener]?

    func get(_ words: [Word]) -> [Opener] {
        lock.lock()
        defer { lock.unlock() }
        if let cached { return cached }
        let result = Self.rank(words)
        cached = result
        return result
    }

    /// Tries every answer as a first guess against every answer. A guess splits the answers into
    /// groups by the colors shown; the average number left is sum(group size^2) / answers.
    private static func rank(_ words: [Word]) -> [Opener] {
        let answers = words.filter(\.isAnswer)
        var groups = [Int](repeating: 0, count: solvedPattern + 1)
        let scored = answers.map { guess in
            for answer in answers { groups[pattern(guess: guess.letters, answer: answer.letters)] += 1 }
            var squares = 0
            for i in groups.indices {
                squares += groups[i] * groups[i]
                groups[i] = 0
            }
            return (word: guess.text, squares: squares)
        }
        return scored
            .sorted { $0.squares != $1.squares ? $0.squares < $1.squares : $0.word < $1.word }
            .prefix(5)
            .map { Opener(word: $0.word, averageLeft: Double($0.squares) / Double(answers.count)) }
    }
}

/// Frame agreement: feed every frame's reading (nil = nothing usable).
///
/// A new row is accepted once it reads the same in 3 of the last 5 usable frames. An accepted row
/// is only dropped after the box has contradicted it the same way for `resetFrames` usable frames.
public struct Stabilizer: Sendable {
    static let window = 5
    static let agreement = 3
    static let resetFrames = 12

    public private(set) var boards: Boards = Array(repeating: BoardState(), count: 4)
    /// Goes up when a new game is detected, so the app can drop its corrections.
    public private(set) var gameID = 0

    private var history: [Boards] = []
    private var conflicts: [[GuessRow]] = Array(repeating: [], count: 4)
    private var streaks = [Int](repeating: 0, count: 4)

    public init() {}

    public mutating func ingest(_ frame: Boards?) {
        guard let frame, frame.count == 4 else { return }
        history.append(frame)
        if history.count > Self.window { history.removeFirst() }

        for box in 0..<4 {
            let accepted = boards[box].rows
            let seen = Array(frame[box].rows.prefix(accepted.count))
            if seen == accepted {
                streaks[box] = 0
            } else {
                streaks[box] = streaks[box] > 0 && conflicts[box] == seen ? streaks[box] + 1 : 1
                conflicts[box] = seen
            }
        }
        for box in 0..<4 where streaks[box] >= Self.resetFrames {
            // Rows gone from this box and every other box with rows disagrees too: a new game.
            let newGame = frame[box].rows.count < boards[box].rows.count
                && (0..<4).allSatisfy { boards[$0].rows.isEmpty || streaks[$0] > 0 }
            for b in newGame ? Array(0..<4) : [box] {
                boards[b] = BoardState()
                streaks[b] = 0
            }
            if newGame { gameID += 1 }
        }
        for box in 0..<4 { extend(box) }
    }

    /// Appends rows that enough recent frames agree on.
    private mutating func extend(_ box: Int) {
        while boards[box].rows.count < Solver.maxRows {
            let accepted = boards[box].rows
            let next: [GuessRow] = history.compactMap { frame in
                let rows = frame[box].rows
                guard rows.count > accepted.count, Array(rows.prefix(accepted.count)) == accepted else { return nil }
                return rows[accepted.count]
            }
            guard let row = next.first(where: { row in next.filter { $0 == row }.count >= Self.agreement })
            else { return }
            boards[box].rows.append(row)
        }
    }

    public mutating func reset() {
        boards = Array(repeating: BoardState(), count: 4)
        history = []
        streaks = [0, 0, 0, 0]
    }
}

/// User edits, which win over the camera until a new game.
public struct Corrections: Sendable {
    private struct Position: Hashable, Sendable {
        var box: Int, row: Int, column: Int
    }
    private var tiles: [Position: Tile] = [:]

    public init() {}

    public mutating func set(box: Int, row: Int, column: Int, tile: Tile) {
        tiles[Position(box: box, row: row, column: column)] = tile
    }

    /// Edits to rows that are not on the boards are kept but not shown.
    public func apply(to boards: Boards) -> Boards {
        var result = boards
        for (at, tile) in tiles {
            guard result.indices.contains(at.box), result[at.box].rows.indices.contains(at.row),
                  result[at.box].rows[at.row].tiles.indices.contains(at.column) else { continue }
            result[at.box].rows[at.row].tiles[at.column] = tile
        }
        return result
    }

    public mutating func clear() { tiles = [:] }
}
