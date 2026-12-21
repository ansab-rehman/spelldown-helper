import CoreGraphics
import Foundation

/// Samples the fitted cells: which are filled, their colors, and their letter ink.
struct ReaderCells {
    static let patch = 48
    let picture: ReaderImage
    let fit: ReaderLatticeFit
    /// nil for an empty (or half-typed) tile.
    private(set) var colors: [[TileColor?]]
    private var patches: [[[Float]]]   // luma, patch x patch, filled cells only

    init(picture: ReaderImage, fit: ReaderLatticeFit) {
        self.picture = picture
        self.fit = fit
        colors = [[TileColor?]](repeating: [TileColor?](repeating: nil, count: 30), count: 4)
        patches = [[[Float]]](repeating: [[Float]](repeating: [], count: 30), count: 4)

        var background = [[SIMD3<Float>]](), surface = [[SIMD3<Float>]]()
        var outlineSamples: [SIMD3<Float>] = []
        for box in 0..<4 {
            let map = fit.boxes[box]
            var backgrounds: [SIMD3<Float>] = [], surfaces: [SIMD3<Float>] = []
            let left = box % 2 == 0 ? 157.0 : 573.0
            for row in 0..<6 {
                // Box background beside the row; the darker side avoids the player bars.
                let y = ReaderGeometry.center(box: box, row: row, column: 0).y
                let sides = [left + 7, left + 386].map { x in
                    Self.median([-18.0, -9, 0, 9, 18].map { dy in
                        let p = map.apply(SIMD2(x, y + dy))
                        return picture.sample(p.x, p.y)
                    })
                }
                let bg = readerLuma(sides[0]) < readerLuma(sides[1]) ? sides[0] : sides[1]
                backgrounds.append(bg)
                for column in 0..<5 {
                    let center = ReaderGeometry.center(box: box, row: row, column: column)
                    var ring: [SIMD3<Float>] = []
                    // Inside the tile but outside the letter.
                    for t in stride(from: -0.72, through: 0.72, by: 0.18) {
                        for edge in [-0.78, 0.78] {
                            for offset in [SIMD2(t, edge), SIMD2(edge, t)] {
                                let p = map.apply(center + offset * (ReaderGeometry.tileSide / 2))
                                ring.append(picture.sample(p.x, p.y))
                            }
                        }
                    }
                    surfaces.append(Self.median(ring))
                }
            }
            background.append(backgrounds)
            surface.append(surfaces)
        }
        // Empty tiles' outlines are a near-neutral reference for the camera's color cast and contrast.
        for box in 0..<4 {
            let map = fit.boxes[box]
            for cell in 0..<30 where fit.matched[box][cell]
                && readerLuma(surface[box][cell]) - readerLuma(background[box][cell / 5]) < 15 {
                let center = ReaderGeometry.center(box: box, row: cell / 5, column: cell % 5)
                for direction in [SIMD2(1.0, 0), SIMD2(-1.0, 0), SIMD2(0, 1.0), SIMD2(0, -1.0)] {
                    var brightest = SIMD3<Float>()
                    for r in stride(from: 0.84, through: 1.08, by: 0.03) {
                        let p = map.apply(center + direction * (r * ReaderGeometry.tileSide / 2))
                        let c = picture.sample(p.x, p.y)
                        if readerLuma(c) > readerLuma(brightest) { brightest = c }
                    }
                    outlineSamples.append(brightest - background[box][cell / 5])
                }
            }
        }
        var cast = SIMD2<Float>()
        var threshold: Float = 28
        if outlineSamples.count >= 16 {
            let outline = Self.median(outlineSamples)
            let observed = Self.chroma(outline), nominal = Self.chroma(SIMD3(93, 99, 96))
            cast = (observed - nominal).clamped(lowerBound: SIMD2(repeating: -0.6), upperBound: SIMD2(repeating: 0.6))
            threshold = min(max(0.3 * readerLuma(outline), 16), 34)
        }
        let prototypes: [(TileColor, SIMD2<Float>)] = [
            (.gray, Self.chroma(SIMD3(73, 74, 89))),
            (.yellow, Self.chroma(SIMD3(217, 167, 71))),
            (.green, Self.chroma(SIMD3(65, 142, 112))),
        ]
        for box in 0..<4 {
            for cell in 0..<30 {
                let difference = surface[box][cell] - background[box][cell / 5]
                guard readerLuma(difference) > threshold else { continue }
                let c = Self.chroma(difference) - cast
                let nearest = prototypes.min { a, b in
                    ((c - a.1) * (c - a.1)).sum() < ((c - b.1) * (c - b.1)).sum()
                }!
                colors[box][cell] = nearest.0
                patches[box][cell] = lumaPatch(box: box, cell: cell)
            }
        }
    }

    private func lumaPatch(box: Int, cell: Int) -> [Float] {
        let n = Self.patch
        let center = ReaderGeometry.center(box: box, row: cell / 5, column: cell % 5)
        var out = [Float](repeating: 0, count: n * n)
        for y in 0..<n {
            for x in 0..<n {
                let offset = SIMD2((Double(x) + 0.5) / Double(n) - 0.5, (Double(y) + 0.5) / Double(n) - 0.5)
                let p = fit.boxes[box].apply(center + offset * ReaderGeometry.tileSide)
                out[y * n + x] = readerLuma(picture.sample(p.x, p.y))
            }
        }
        return out
    }

    /// The letter's ink, fitted a few slightly different ways.
    func glyphs(box: Int, cell: Int, color: TileColor, mirrored: Bool) -> [[Float]] {
        let n = Self.patch
        var luma = patches[box][cell]
        if mirrored {
            for y in 0..<n { luma[(y * n)..<((y + 1) * n)].reverse() }
        }
        let inset = n / 9
        var inside: [Float] = []
        for y in inset..<(n - inset) { inside += luma[(y * n + inset)..<(y * n + n - inset)] }
        inside.sort()
        // Letters cover well under half of the tile, so the median is the tile itself.
        let tile = inside[inside.count / 2]
        let sign: Float = color == .gray ? 1 : -1
        let extreme = sign > 0 ? inside[inside.count * 98 / 100] : inside[inside.count * 2 / 100]
        let range = max((extreme - tile) * sign, 8)
        var ink = [Float](repeating: 0, count: n * n)
        for y in inset..<(n - inset) {
            for x in inset..<(n - inset) {
                ink[y * n + x] = min(max((luma[y * n + x] - tile) * sign / range, 0), 1)
            }
        }
        return [0.95, 1.0, 1.05].compactMap { ReaderGlyph.normalize(ink, size: n, scale: $0) }
    }

    private static func chroma(_ c: SIMD3<Float>) -> SIMD2<Float> {
        let r = max(c.x, 4), g = max(c.y, 4), b = max(c.z, 4)
        return SIMD2(log(r / g), log(b / g))
    }

    private static func median(_ values: [SIMD3<Float>]) -> SIMD3<Float> {
        var out = SIMD3<Float>()
        for channel in 0..<3 {
            let sorted = values.map { $0[channel] }.sorted()
            out[channel] = sorted[sorted.count / 2]
        }
        return out
    }
}
