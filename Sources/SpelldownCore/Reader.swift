import CoreGraphics
import Foundation

// CONTRACT: public signatures used by the app.
public final class BoardReader: @unchecked Sendable {
    private let alphabet: ReaderAlphabet

    public init(fontURL: URL) throws {
        alphabet = try ReaderAlphabet(fontURL: fontURL)
    }

    /// nil when no usable board lattice is found. Thread safe for one caller at a time.
    public func read(_ image: CGImage, mirror: MirrorMode) -> BoardReading? {
        guard let picture = ReaderImage(image),
              let fit = ReaderLattice.find(ReaderSquareFinder(picture).allSquares()) else { return nil }
        let size = SIMD2(Double(picture.width), Double(picture.height))
        // Every box must be (nearly) inside the picture.
        for box in 0..<4 {
            for corner in ReaderGeometry.outline(box: box) {
                let p = fit.boxes[box].apply(corner) / size
                if p.x < -0.03 || p.x > 1.03 || p.y < -0.03 || p.y > 1.03 { return nil }
            }
        }
        // Below this tile size letters cannot be told apart reliably.
        let step = fit.boxes[0].apply(ReaderGeometry.center(box: 0, row: 2, column: 3))
            - fit.boxes[0].apply(ReaderGeometry.center(box: 0, row: 2, column: 2))
        if (step * step).sum().squareRoot() * ReaderGeometry.tileSide / ReaderGeometry.pitch.x < 14.5 { return nil }
        let cells = ReaderCells(picture: picture, fit: fit)
        var readings: [BoardReading] = []
        if mirror != .flipped { readings.append(assemble(cells, mirrored: false, size: size)) }
        if mirror != .normal { readings.append(assemble(cells, mirrored: true, size: size)) }
        // Ties (empty boards) keep the first, unflipped reading.
        var best = readings[0]
        if readings.count == 2 && readings[1].score > best.score + 1e-9 { best = readings[1] }
        return best.score >= 0.45 ? best : nil
    }

    /// The layout is left-right symmetric, so a flipped picture only swaps boxes, columns and letter shapes.
    private func assemble(_ cells: ReaderCells, mirrored: Bool, size: SIMD2<Double>) -> BoardReading {
        var boards = Boards(repeating: BoardState(), count: 4)
        var outlines: [[CGPoint]] = []
        for box in 0..<4 {
            let source = mirrored ? box ^ 1 : box
            outlines.append(ReaderGeometry.outline(box: source).map {
                let p = cells.fit.boxes[source].apply($0) / size
                return CGPoint(x: p.x, y: p.y)
            })
        }
        // Letters of all filled rows, matched on every core.
        var filled: [(box: Int, source: Int, row: Int, column: Int, cell: Int, color: TileColor)] = []
        for box in 0..<4 {
            let source = mirrored ? box ^ 1 : box
            for row in 0..<6 {
                let cellsInRow = (0..<5).map { row * 5 + (mirrored ? 4 - $0 : $0) }
                let colors = cellsInRow.compactMap { cells.colors[source][$0] }
                guard colors.count == 5 else { continue }
                for column in 0..<5 {
                    filled.append((box, source, row, column, cellsInRow[column], colors[column]))
                }
            }
        }
        var matches = [(Character, Double)](repeating: ("A", 0), count: filled.count)
        matches.withUnsafeMutableBufferPointer { out in
            let out = out
            DispatchQueue.concurrentPerform(iterations: filled.count) { i in
                let t = filled[i]
                out[i] = alphabet.match(cells.glyphs(box: t.source, cell: t.cell, color: t.color, mirrored: mirrored))
            }
        }
        var tiles: [Tile] = []
        var total = 0.0
        for (t, match) in zip(filled, matches) {
            total += match.1
            tiles.append(Tile(letter: match.0, color: t.color))
            if t.column == 4 {
                boards[t.box].rows.append(GuessRow(tiles: tiles))
                tiles = []
            }
        }
        let count = filled.count
        return BoardReading(boards: boards, mirrored: mirrored, outlines: outlines,
                            score: count == 0 ? 1 : total / Double(count))
    }
}
