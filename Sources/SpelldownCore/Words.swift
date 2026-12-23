import Foundation

/// How likely a word is to be the answer. These constants are a judgement call.
enum Likelihood {
    static let answerFactor = 1.0
    static let otherFactor = 0.05
    /// A word the game has really used counts as an answer, times min(1 + times seen, maxBoost).
    static let maxBoost = 4.0
    static func weight(score: Double, isAnswer: Bool) -> Double {
        pow(10, score / 2) * (isAnswer ? answerFactor : otherFactor)
    }
}

/// A five-letter word as letter indices, A = 0 ... Z = 25.
typealias Letters = (Int, Int, Int, Int, Int)

func letterIndex(_ c: Character) -> Int? {
    guard let a = c.asciiValue else { return nil }
    let upper = a >= 97 && a <= 122 ? a - 32 : a
    return upper >= 65 && upper <= 90 ? Int(upper) - 65 : nil
}

func letters(_ word: some StringProtocol) -> Letters? {
    let v = word.compactMap(letterIndex)
    guard v.count == 5, word.count == 5 else { return nil }
    return (v[0], v[1], v[2], v[3], v[4])
}

struct Word: Sendable {
    let text: String   // uppercase
    let letters: Letters
    let score: Double
    let isAnswer: Bool   // on the original Wordle answer list
    var weight: Double
    var isLearned = false

    init(text: String, letters: Letters, score: Double, isAnswer: Bool) {
        self.text = text
        self.letters = letters
        self.score = score
        self.isAnswer = isAnswer
        weight = Likelihood.weight(score: score, isAnswer: isAnswer)
    }

    /// `seen` is how many times the game has used this word.
    mutating func learn(seen: Int) {
        isLearned = seen > 0
        weight = Likelihood.weight(score: score, isAnswer: isAnswer || isLearned)
        if isLearned { weight *= min(1 + Double(seen), Likelihood.maxBoost) }
    }
}

/// Reads `word<TAB>score<TAB>isAnswer` lines.
func loadWords(_ url: URL) throws -> [Word] {
    let content = try String(contentsOf: url, encoding: .utf8)
    let words: [Word] = content.split(whereSeparator: \.isNewline).compactMap { line in
        let f = line.split(separator: "\t")
        guard f.count == 3, let score = Double(f[1]), let l = letters(f[0]) else { return nil }
        return Word(text: f[0].uppercased(), letters: l, score: score, isAnswer: f[2] == "1")
    }
    guard !words.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
    return words
}
