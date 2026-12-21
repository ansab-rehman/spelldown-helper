/// Points: new letter in the right place 15, known (yellow) letter placed 10, new letter in the
/// wrong place 5, nothing for repeats, solving +20.
///
/// For each letter of a guess this equals `10 * newGreens + 5 * max(0, matched - alreadyCounted)`,
/// where `matched = min(copies in guess, copies in answer)` and `alreadyCounted` is the number of
/// guess copies on already-green positions plus the known but unplaced copies. Both terms are
/// independent per position / per letter, so the expected value over many answers is exact and cheap.
public enum Scoring {
    static let placed = 10.0
    static let newLetter = 5.0
    static let solve = 20.0

    /// Points `guess` would earn on a box showing `rows`, if the answer is `answer`.
    public static func points(guess: String, answer: String, after rows: [GuessRow]) -> Int {
        guard let g = letters(guess), let a = letters(answer) else { return 0 }
        let known = Revealed(rows)
        let gl = array(g), al = array(a)
        var total = 0.0
        for i in 0..<5 where gl[i] == al[i] && known.green[i] == nil { total += placed }
        for c in Set(gl) {
            let inGuess = gl.filter { $0 == c }.count
            let matched = min(inGuess, al.filter { $0 == c }.count)
            total += newLetter * Double(max(0, matched - known.counted(c, in: gl)))
        }
        if gl == al { total += solve }
        return Int(total)
    }
}

func array(_ l: Letters) -> [Int] { [l.0, l.1, l.2, l.3, l.4] }

/// What a box has already shown.
struct Revealed {
    var green: [Int?] = Array(repeating: nil, count: 5)
    private var unplaced = [Int](repeating: 0, count: 26)

    init(_ rows: [GuessRow]) {
        var known = [Int](repeating: 0, count: 26)
        for row in rows where row.tiles.count == 5 {
            var inRow = [Int](repeating: 0, count: 26)
            for (i, tile) in row.tiles.enumerated() where tile.color != .gray {
                guard let c = letterIndex(tile.letter) else { continue }
                inRow[c] += 1
                if tile.color == .green { green[i] = c }
            }
            for c in 0..<26 { known[c] = max(known[c], inRow[c]) }
        }
        for c in 0..<26 {
            unplaced[c] = max(0, known[c] - green.filter { $0 == c }.count)
        }
    }

    /// Copies of `c` in `guess` that can earn no "new letter" points.
    func counted(_ c: Int, in guess: [Int]) -> Int {
        var n = unplaced[c]
        for i in 0..<5 where guess[i] == c && green[i] == c { n += 1 }
        return n
    }
}
