/// A feedback pattern packed in base 3, first tile most significant: 0 gray, 1 yellow, 2 green.
typealias Pattern = Int

let solvedPattern: Pattern = 242

private func code(_ color: TileColor) -> Int {
    color == .green ? 2 : color == .yellow ? 1 : 0
}

func pattern(_ colors: [TileColor]) -> Pattern {
    colors.reduce(0) { $0 * 3 + code($1) }
}

/// Greens first, then yellows left to right, limited by the answer's remaining letter count.
func pattern(guess g: Letters, answer a: Letters) -> Pattern {
    var guess = g, answer = a
    return withUnsafeBytes(of: &guess) { gb in
        withUnsafeBytes(of: &answer) { ab in
            let g = gb.bindMemory(to: Int.self), a = ab.bindMemory(to: Int.self)
            var used = 0   // answer positions already matched, as bits
            var green = 0  // guess positions that are green, as bits
            for i in 0..<5 where g[i] == a[i] {
                used |= 1 << i
                green |= 1 << i
            }
            var result = 0
            for i in 0..<5 {
                var c = 0
                if green & (1 << i) != 0 {
                    c = 2
                } else {
                    for j in 0..<5 where used & (1 << j) == 0 && a[j] == g[i] {
                        used |= 1 << j
                        c = 1
                        break
                    }
                }
                result = result * 3 + c
            }
            return result
        }
    }
}

/// The colors the game would show. Empty if either word is not five letters A-Z.
public func feedback(guess: String, answer: String) -> [TileColor] {
    guard let g = letters(guess), let a = letters(answer) else { return [] }
    var p = pattern(guess: g, answer: a)
    var colors = [TileColor](repeating: .gray, count: 5)
    for i in stride(from: 4, through: 0, by: -1) {
        colors[i] = p % 3 == 2 ? .green : p % 3 == 1 ? .yellow : .gray
        p /= 3
    }
    return colors
}
