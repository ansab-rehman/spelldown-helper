import CoreGraphics

public enum TileColor: String, Equatable, Sendable, CaseIterable {
    case gray, yellow, green
}

public struct Tile: Equatable, Sendable {
    public var letter: Character   // uppercase A-Z
    public var color: TileColor
    public init(letter: Character, color: TileColor) {
        self.letter = letter
        self.color = color
    }
}

/// One complete (all five colored) guess.
public struct GuessRow: Equatable, Sendable {
    public var tiles: [Tile]   // always 5
    public init(tiles: [Tile]) { self.tiles = tiles }
    /// "WHALE", "xxyxx" (g green, y yellow, x gray).
    public init(word: String, colors: String) {
        tiles = zip(word.uppercased(), colors).map { letter, c in
            Tile(letter: letter, color: c == "g" ? .green : c == "y" ? .yellow : .gray)
        }
    }
    public var word: String { String(tiles.map(\.letter)) }
    public var colors: [TileColor] { tiles.map(\.color) }
    public var isSolved: Bool { tiles.allSatisfy { $0.color == .green } }
}

public struct BoardState: Equatable, Sendable {
    public var rows: [GuessRow]   // top to bottom, at most 6
    public init(rows: [GuessRow] = []) { self.rows = rows }
    public var isSolved: Bool { rows.contains { $0.isSolved } }
}

/// Always four, in the game's order: top-left, top-right, bottom-left, bottom-right.
public typealias Boards = [BoardState]

public enum MirrorMode: String, CaseIterable, Sendable {
    case auto, normal, flipped
}

/// What one frame read.
public struct BoardReading: Sendable {
    public var boards: Boards
    /// True when the source picture had to be flipped left to right.
    public var mirrored: Bool
    /// Four box outlines (same order as boards), each 4 corners (any consistent winding), normalized 0...1
    /// in SOURCE image coordinates (as given, not un-flipped), origin top-left.
    public var outlines: [[CGPoint]]
    /// Mean letter-match correlation, 0...1.
    public var score: Double
    public init(boards: Boards, mirrored: Bool, outlines: [[CGPoint]], score: Double) {
        self.boards = boards
        self.mirrored = mirrored
        self.outlines = outlines
        self.score = score
    }
}
