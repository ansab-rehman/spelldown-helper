import CoreGraphics
import Foundation
import SpelldownCore
import os

/// What the window shows. Produced on the pipeline queue, consumed on the main thread.
struct Snapshot: Sendable {
    enum Tracking: Sendable { case waiting, reading, lost, still, noBoardInImage }
    var boards: Boards = Array(repeating: BoardState(), count: 4)
    var advice: Advice?
    var tracking: Tracking = .waiting
    var mirrored = false
    var outlines: [[CGPoint]] = []
    var showingStill = false
}

/// Reading, stabilizing and solving. All mutable state is confined to `queue`.
final class Pipeline: @unchecked Sendable {
    var onSnapshot: (@Sendable (Snapshot) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    private let queue = DispatchQueue(label: "spelldown.pipeline", qos: .userInitiated)
    private let busy = OSAllocatedUnfairLock(initialState: false)

    private var reader: BoardReader?
    private var solver: Solver?
    private var stabilizer = Stabilizer()
    private var corrections = Corrections()
    private var mirror = MirrorMode.auto
    private var snapshot = Snapshot()
    private var advisedBoards: Boards?
    private var learned: LearnedWords?
    private var game = 0  // goes up whenever the boards are cleared for another game

    // Still-image mode: held until the camera repeatedly reads something else.
    private var still: CGImage?
    private var stillBoards: Boards?
    private var differingFrames: [Boards] = []

    func load() {
        queue.async { [self] in
            do {
                reader = try BoardReader(fontURL: Self.resource("OpenSans", "ttf"))
                solver = try Solver(wordsURL: Self.resource("words", "tsv"))
                learned = LearnedWords(directory: Self.learnedDirectory)
                solver?.learn(learned?.counts ?? [:])
                publish()
            } catch {
                onError?("Could not load resources: \(error.localizedDescription)")
            }
        }
    }

    private static var learnedDirectory: URL {
        #if DEBUG
        // Screenshot and trial runs can be pointed away from the real file.
        if let path = ProcessInfo.processInfo.environment["SPELLDOWN_LEARNED_DIR"] {
            return URL(fileURLWithPath: path)
        }
        #endif
        return URL.applicationSupportDirectory.appendingPathComponent("Spelldown Helper")
    }

    func learnedCount(_ reply: @escaping @Sendable (Int) -> Void) {
        queue.async { [self] in reply(learned?.entries.count ?? 0) }
    }

    func forgetLearned() {
        queue.async { [self] in
            learned?.forget()
            if let problem = learned?.saveError { onError?(problem) }
            solver?.learn([:])
            advisedBoards = nil
            publish()
        }
    }

    private static func resource(_ name: String, _ ext: String) -> URL {
        // The fallback is only for `swift run` from the package folder.
        Bundle.main.url(forResource: name, withExtension: ext)
            ?? URL(fileURLWithPath: "Resources/\(name).\(ext)")
    }

    /// Called for every camera frame; frames that arrive while one is in progress are dropped.
    /// `wanted` turns false if the camera was stopped while the frame was waiting or being read.
    func submit(_ image: CGImage, wanted: @escaping @Sendable () -> Bool) {
        let free = busy.withLock { isBusy in
            if isBusy { return false }
            isBusy = true
            return true
        }
        guard free else { return }
        queue.async { [self] in
            process(image, wanted: wanted)
            busy.withLock { $0 = false }
        }
    }

    /// Keeps the boards, but drops what only described the live picture.
    func cameraStopped() {
        queue.async { [self] in
            differingFrames = []
            guard still == nil else { return }
            snapshot.tracking = .waiting
            snapshot.outlines = []
            publish()
        }
    }

    func open(_ image: CGImage) {
        queue.async { [self] in readStill(image) }
    }

    func setMirror(_ mode: MirrorMode) {
        queue.async { [self] in
            mirror = mode
            if let still { readStill(still) }
        }
    }

    func newGame() {
        queue.async { [self] in
            resetGame()
            leaveStill()
            snapshot.tracking = .waiting
            snapshot.outlines = []
            publish()
        }
    }

    func correct(box: Int, row: Int, column: Int, tile: Tile) {
        queue.async { [self] in
            corrections.set(box: box, row: row, column: column, tile: tile)
            publish(corrected: box)
        }
    }

    // MARK: - On the queue

    private func resetGame() {
        stabilizer.reset()
        corrections.clear()
        game += 1
    }

    private func leaveStill() {
        still = nil
        stillBoards = nil
        differingFrames = []
        snapshot.showingStill = false
    }

    private func readStill(_ image: CGImage) {
        guard let reading = reader?.read(image, mirror: mirror) else {
            snapshot.tracking = .noBoardInImage
            snapshot.outlines = []
            // Show the picture anyway so it is clear what was tried.
            still = image
            stillBoards = nil
            differingFrames = []
            snapshot.showingStill = true
            publish()
            return
        }
        resetGame()
        for _ in 0..<3 { stabilizer.ingest(reading.boards) }
        still = image
        stillBoards = reading.boards
        differingFrames = []
        snapshot.showingStill = true
        snapshot.tracking = .still
        snapshot.mirrored = reading.mirrored
        snapshot.outlines = reading.outlines
        publish()
    }

    private func process(_ image: CGImage, wanted: () -> Bool) {
        let reading = reader?.read(image, mirror: mirror)
        guard wanted() else { return }

        if still != nil {
            // Leave the still result only after three reads of a different, non-empty game.
            guard let reading, reading.boards != stillBoards,
                  reading.boards.contains(where: { !$0.rows.isEmpty }) else { return }
            differingFrames.append(reading.boards)
            guard differingFrames.count >= 3 else { return }
            let frames = differingFrames
            resetGame()
            leaveStill()
            frames.dropLast().forEach { stabilizer.ingest($0) }
        }

        let gameID = stabilizer.gameID
        stabilizer.ingest(reading?.boards)
        // A new game, so old corrections no longer apply.
        if stabilizer.gameID != gameID {
            corrections.clear()
            game += 1
        }

        if let reading {
            snapshot.tracking = .reading
            snapshot.mirrored = reading.mirrored
            snapshot.outlines = reading.outlines
        } else {
            if snapshot.tracking != .waiting { snapshot.tracking = .lost }
            snapshot.outlines = []
        }
        publish()
    }

    private func publish(corrected: Int? = nil) {
        let boards = corrections.apply(to: stabilizer.boards)
        snapshot.boards = boards
        // Only the live camera teaches; an opened image never does.
        if still == nil, let solver,
           learned?.observe(boards, game: game, corrected: corrected, knows: solver.knows) == true {
            self.solver?.learn(learned?.counts ?? [:])
            advisedBoards = nil
            if let problem = learned?.saveError { onError?(problem) }
        }
        if boards != advisedBoards, let solver {
            // Show the tiles at once, then the suggestions when they are ready.
            snapshot.advice = nil
            onSnapshot?(snapshot)
            snapshot.advice = solver.advise(boards)
            advisedBoards = boards
        }
        onSnapshot?(snapshot)
    }
}
