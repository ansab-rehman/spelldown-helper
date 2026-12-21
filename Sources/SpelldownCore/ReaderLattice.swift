import CoreGraphics
import Foundation

/// Board geometry in the units of a 1125 x 2436 screenshot.
enum ReaderGeometry {
    static let tileSide = 67.0
    static let pitch = SIMD2(73.5, 73.3)
    static let columns = 5, rows = 6
    /// Center of the first tile of box 0...3 (TL, TR, BL, BR).
    static func origin(_ box: Int) -> SIMD2<Double> {
        SIMD2(box % 2 == 0 ? 207 : 623, box < 2 ? 766 : 1335)
    }
    static func center(box: Int, row: Int, column: Int) -> SIMD2<Double> {
        origin(box) + pitch * SIMD2(Double(column), Double(row))
    }
    static func outline(box: Int) -> [SIMD2<Double>] {
        let x0 = box % 2 == 0 ? 157.0 : 573.0, y0 = box < 2 ? 648.0 : 1218.0
        let x1 = x0 + 394, y1 = y0 + 547
        return [SIMD2(x0, y0), SIMD2(x1, y0), SIMD2(x1, y1), SIMD2(x0, y1)]
    }
}

struct ReaderHomography {
    var h: [Double]   // 9, row major

    @inline(__always)
    func apply(_ p: SIMD2<Double>) -> SIMD2<Double> {
        let w = h[6] * p.x + h[7] * p.y + h[8]
        return SIMD2((h[0] * p.x + h[1] * p.y + h[2]) / w, (h[3] * p.x + h[4] * p.y + h[5]) / w)
    }

    /// Least squares fit; affine when `affine` or too few points for perspective.
    static func fit(_ from: [SIMD2<Double>], _ to: [SIMD2<Double>], affine: Bool = false) -> ReaderHomography? {
        let n = from.count
        guard n >= 4, n == to.count else { return nil }
        func normalization(_ p: [SIMD2<Double>]) -> (SIMD2<Double>, Double) {
            let mean = p.reduce(SIMD2<Double>(), +) / Double(p.count)
            let spread = p.reduce(0.0) { $0 + (($1 - mean) * ($1 - mean)).sum().squareRoot() } / Double(p.count)
            return (mean, spread > 1e-9 ? 1 / spread : 1)
        }
        let (mf, sf) = normalization(from)
        let (mt, st) = normalization(to)
        let unknowns = (affine || n < 8) ? 6 : 8
        var a = [[Double]](repeating: [Double](repeating: 0, count: unknowns + 1), count: unknowns)
        func add(_ row: [Double], _ value: Double) {
            for i in 0..<unknowns {
                for j in 0..<unknowns { a[i][j] += row[i] * row[j] }
                a[i][unknowns] += row[i] * value
            }
        }
        for k in 0..<n {
            let p = (from[k] - mf) * sf, q = (to[k] - mt) * st
            add([p.x, p.y, 1, 0, 0, 0, -p.x * q.x, -p.y * q.x], q.x)
            add([0, 0, 0, p.x, p.y, 1, -p.x * q.y, -p.y * q.y], q.y)
        }
        for col in 0..<unknowns {
            var pivot = col
            for r in (col + 1)..<max(col + 1, unknowns) where abs(a[r][col]) > abs(a[pivot][col]) { pivot = r }
            guard abs(a[pivot][col]) > 1e-9 else { return nil }
            a.swapAt(col, pivot)
            for r in 0..<unknowns where r != col {
                let f = a[r][col] / a[col][col]
                for c in col...unknowns { a[r][c] -= f * a[col][c] }
            }
        }
        var x = (0..<unknowns).map { a[$0][unknowns] / a[$0][$0] }
        if unknowns == 6 { x += [0, 0] }
        let hn = x + [1]
        // Undo normalization: T_to^-1 * hn * T_from
        let tf = [sf, 0, -sf * mf.x, 0, sf, -sf * mf.y, 0, 0, 1]
        let ti = [1 / st, 0, mt.x, 0, 1 / st, mt.y, 0, 0, 1]
        func mul(_ a: [Double], _ b: [Double]) -> [Double] {
            var m = [Double](repeating: 0, count: 9)
            for r in 0..<3 { for c in 0..<3 { for k in 0..<3 { m[r * 3 + c] += a[r * 3 + k] * b[k * 3 + c] } } }
            return m
        }
        return ReaderHomography(h: mul(ti, mul(hn, tf)))
    }
}

struct ReaderLatticeFit {
    /// One map from screenshot units to picture pixels per box.
    var boxes: [ReaderHomography]
    /// matched[box][row * 5 + column]
    var matched: [[Bool]]
    var count: Int
}

enum ReaderLattice {
    private struct Node { var square: Int; var column: Int; var row: Int }

    /// Groups squares that sit one tile pitch apart into small grids.
    private static func clusters(_ squares: [ReaderSquare]) -> [[Node]] {
        let n = squares.count
        var links = [[(Int, Int, Int)]](repeating: [], count: n)
        for i in 0..<n {
            let a = squares[i]
            let det = a.u.x * a.v.y - a.u.y * a.v.x
            var best: [Int: (Double, Int)] = [:]   // direction -> (error, index)
            for j in 0..<n where j != i {
                let b = squares[j]
                let d = b.center - a.center
                if abs(d.x) > 1.8 * a.side || abs(d.y) > 1.8 * a.side { continue }
                if b.side > a.side * 1.35 || a.side > b.side * 1.35 { continue }
                let p = (d.x * a.v.y - d.y * a.v.x) / det
                let q = (a.u.x * d.y - a.u.y * d.x) / det
                for (dir, along, across) in [(0, p, q), (1, -p, q), (2, q, p), (3, -q, p)]
                where along > 0.82 && along < 1.4 && abs(across) < 0.3 {
                    let error = abs(along - 1.1) + abs(across)
                    if error < best[dir]?.0 ?? .infinity { best[dir] = (error, j) }
                }
            }
            for (dir, value) in best {
                let step = [(1, 0), (-1, 0), (0, 1), (0, -1)][dir]
                links[i].append((value.1, step.0, step.1))
                links[value.1].append((i, -step.0, -step.1))
            }
        }
        var seen = [Bool](repeating: false, count: n)
        var out: [[Node]] = []
        for start in 0..<n where !seen[start] {
            seen[start] = true
            var queue = [Node(square: start, column: 0, row: 0)]
            var taken: Set<Int> = [0]
            var k = 0
            while k < queue.count {
                let node = queue[k]
                k += 1
                for (j, dc, dr) in links[node.square] where !seen[j] {
                    let c = node.column + dc, r = node.row + dr
                    if abs(c) > 20 || abs(r) > 20 || taken.contains(r * 100 + c) { continue }
                    seen[j] = true
                    taken.insert(r * 100 + c)
                    queue.append(Node(square: j, column: c, row: r))
                }
            }
            if queue.count >= 6 { out.append(queue) }
        }
        return out.sorted { $0.count > $1.count }
    }

    /// Predicts all 120 cells with `map`, matches squares, and refits, tightening each time.
    private static func refine(_ map: ReaderHomography, _ squares: [ReaderSquare])
        -> (ReaderHomography, [(box: Int, cell: Int, square: Int)])? {
        var map = map
        var matches: [(box: Int, cell: Int, square: Int)] = []
        for tolerance in [0.42, 0.34, 0.24, 0.2] {
            matches.removeAll(keepingCapacity: true)
            var from: [SIMD2<Double>] = [], to: [SIMD2<Double>] = []
            for box in 0..<4 {
                for row in 0..<6 {
                    for column in 0..<5 {
                        let unit = ReaderGeometry.center(box: box, row: row, column: column)
                        let p = map.apply(unit)
                        let d = map.apply(unit + SIMD2(ReaderGeometry.pitch.x, 0)) - p
                        let limit = tolerance * tolerance * (d * d).sum()
                        let size = (d * d).sum().squareRoot() * ReaderGeometry.tileSide / ReaderGeometry.pitch.x
                        var best = -1
                        var bestDistance = limit
                        for (i, s) in squares.enumerated() {
                            let e = s.center - p
                            let dist = (e * e).sum()
                            if dist < bestDistance && s.side > size * 0.65 && s.side < size * 1.4 {
                                bestDistance = dist
                                best = i
                            }
                        }
                        if best >= 0 {
                            matches.append((box, row * 5 + column, best))
                            from.append(unit)
                            to.append(squares[best].center)
                        }
                    }
                }
            }
            // A right placement reaches well past its own box at once; drop wrong ones early.
            guard matches.count >= (tolerance == 0.42 ? 34 : 40), let next = ReaderHomography.fit(from, to) else { return nil }
            map = next
        }
        return (map, matches)
    }

    static func find(_ squares: [ReaderSquare]) -> ReaderLatticeFit? {
        var best: (ReaderHomography, [(box: Int, cell: Int, square: Int)])?
        search: for cluster in clusters(squares).prefix(8) {
            let minC = cluster.map(\.column).min()!, maxC = cluster.map(\.column).max()!
            let minR = cluster.map(\.row).min()!, maxR = cluster.map(\.row).max()!
            let w = maxC - minC + 1, h = maxR - minR + 1
            guard w >= 3, w <= 5, h >= 2, h <= 6 else { continue }
            for shiftC in 0...(5 - w) {
                for shiftR in 0...(6 - h) {
                    for box in 0..<4 {
                        let from = cluster.map {
                            ReaderGeometry.center(box: box, row: $0.row - minR + shiftR,
                                                  column: $0.column - minC + shiftC)
                        }
                        let to = cluster.map { squares[$0.square].center }
                        guard let seed = ReaderHomography.fit(from, to, affine: cluster.count < 14),
                              let result = refine(seed, squares) else { continue }
                        if result.1.count > best?.1.count ?? 0 { best = result }
                        if result.1.count >= 114 { break search }
                    }
                }
            }
            // Every placement of this cluster has been tried; a good one needs no second opinion.
            if best?.1.count ?? 0 >= 84 { break }
        }
        guard let (global, matches) = best, matches.count >= 70 else { return nil }
        var matched = [[Bool]](repeating: [Bool](repeating: false, count: 30), count: 4)
        for m in matches { matched[m.box][m.cell] = true }
        guard matched.allSatisfy({ $0.filter { $0 }.count >= 10 }) else { return nil }
        // A separate fit per box absorbs lens distortion and a slightly different phone layout.
        let boxes: [ReaderHomography] = (0..<4).map { box in
            let own = matches.filter { $0.box == box }
            let from = own.map { ReaderGeometry.center(box: box, row: $0.cell / 5, column: $0.cell % 5) }
            let rows = Set(own.map { $0.cell / 5 }), columns = Set(own.map { $0.cell % 5 })
            guard own.count >= 18, rows.count >= 4, columns.count >= 4,
                  let fit = ReaderHomography.fit(from, own.map { squares[$0.square].center }) else { return global }
            return fit
        }
        return ReaderLatticeFit(boxes: boxes, matched: matched, count: matches.count)
    }
}
