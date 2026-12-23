import Foundation

/// The answers the game has really used, kept in a small local JSON file.
///
/// A solved box counts once per game. `game` must change whenever a new game starts.
public struct LearnedWords: Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var count: Int
        public var lastSeen: Date
    }
    private struct Saved: Codable {
        var words: [String: Entry] = [:]
        /// The solved rows last counted in each box, so the same board is never counted twice.
        var lastBoards = [String](repeating: "", count: 4)
    }
    private struct Record: Sendable {
        var game: Int
        var word: String
        var rows: [GuessRow]
    }

    public static let fileName = "learned-words.json"

    private let url: URL
    private var saved = Saved()
    private var records = [Record?](repeating: nil, count: 4)
    /// False when a file is there that could be neither read nor moved aside.
    private var writable = true
    public private(set) var saveError: String?

    public var entries: [String: Entry] { saved.words }
    public var counts: [String: Int] { saved.words.mapValues(\.count) }

    public init(directory: URL) {
        url = directory.appendingPathComponent(Self.fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: url), let read = try? decoder.decode(Saved.self, from: data),
           read.lastBoards.count == 4 {
            saved = read
            saved.words = saved.words.filter { $0.value.count > 0 }
        } else {
            // Keep the damaged file for a person to look at.
            let aside = directory.appendingPathComponent("learned-words.damaged-\(UUID().uuidString).json")
            writable = (try? FileManager.default.moveItem(at: url, to: aside)) != nil
        }
    }

    /// Looks at the boards read from the live camera, after corrections. `corrected` is the box the
    /// user has just edited. Returns true if the learned words changed.
    public mutating func observe(_ boards: Boards, game: Int, corrected: Int? = nil,
                                 now: Date = Date(), knows: (String) -> Bool) -> Bool {
        let before = saved
        for (box, board) in boards.enumerated() where box < records.count {
            let record = records[box]?.game == game ? records[box] : nil
            if let word = Self.answer(of: board, knows: knows) {
                if record?.word == word {
                    records[box]?.rows = board.rows
                    continue
                }
                // The same board read again differently replaces what it taught.
                if let record, corrected == box || Self.nearlySame(record.rows, board.rows) {
                    remove(record.word)
                }
                let fingerprint = Self.fingerprint(board.rows)
                if saved.lastBoards[box] != fingerprint {
                    saved.words[word] = Entry(count: (saved.words[word]?.count ?? 0) + 1, lastSeen: now)
                    saved.lastBoards[box] = fingerprint
                }
                records[box] = Record(game: game, word: word, rows: board.rows)
            } else if let record, corrected == box {
                remove(record.word)
                records[box] = nil
                saved.lastBoards[box] = ""
            }
        }
        guard saved.words != before.words || saved.lastBoards != before.lastBoards else { return false }
        save()
        return saved.words != before.words
    }

    /// Boards already solved on screen stay counted as seen, so they are not learned again.
    public mutating func forget() {
        saved.words = [:]
        save()
    }

    private mutating func remove(_ word: String) {
        guard var entry = saved.words[word] else { return }
        entry.count -= 1
        saved.words[word] = entry.count > 0 ? entry : nil
    }

    /// The solved word, if it is a real word that agrees with every other row.
    private static func answer(of board: BoardState, knows: (String) -> Bool) -> String? {
        guard let word = board.rows.first(where: \.isSolved)?.word, knows(word),
              board.rows.allSatisfy({ feedback(guess: $0.word, answer: word) == $0.colors }) else { return nil }
        return word
    }

    /// A misread differs from the true board in a tile or two; another game differs in many.
    private static func nearlySame(_ a: [GuessRow], _ b: [GuessRow]) -> Bool {
        a.count == b.count && zip(a, b).reduce(0) { $0 + zip($1.0.tiles, $1.1.tiles).filter { $0 != $1 }.count } <= 2
    }

    private static func fingerprint(_ rows: [GuessRow]) -> String {
        rows.map { $0.word + $0.colors.map { String($0.rawValue.prefix(2)) }.joined() }.joined(separator: " ")
    }

    private mutating func save() {
        guard writable else {
            saveError = "Could not save learned words: \(url.path) cannot be read."
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(saved).write(to: url, options: .atomic)
            saveError = nil
        } catch {
            saveError = "Could not save learned words: \(error.localizedDescription)"
        }
    }
}
