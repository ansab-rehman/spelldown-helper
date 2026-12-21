import CoreGraphics
import Foundation

/// A square-looking bright blob: a filled tile or the ring of an empty one.
struct ReaderSquare {
    var center: SIMD2<Double>
    /// Edge vectors: toward the next column and toward the next row.
    var u: SIMD2<Double>
    var v: SIMD2<Double>
    var side: Double
    var quality: Double
}

/// Finds square blobs that are brighter than their surroundings, at several contrast levels.
struct ReaderSquareFinder {
    let width: Int
    let height: Int
    private var luma: [UInt8]
    /// Local dark level, and local average over about one tile.
    private var floor: [UInt8]
    private var average: [UInt8] = []

    init(_ image: ReaderImage) {
        let w = image.width, h = image.height
        width = w
        height = h
        var y = [UInt8](repeating: 0, count: w * h)
        image.pixels.withUnsafeBufferPointer { p in
            y.withUnsafeMutableBufferPointer { out in
                for i in 0..<(w * h) {
                    let k = i * 4
                    let r: Int = Int(p[k]) &* 77
                    let g: Int = Int(p[k &+ 1]) &* 150
                    let b: Int = Int(p[k &+ 2]) &* 29
                    out[i] = UInt8(truncatingIfNeeded: (r &+ g &+ b) >> 8)
                }
            }
        }
        luma = y
        // Local dark level: minimum of 4x4 block means over a neighborhood wider than a tile.
        let cell = 4, radius = 14
        let bw = w / cell, bh = h / cell
        var means = [UInt8](repeating: 0, count: bw * bh)
        for by in 0..<bh {
            for bx in 0..<bw {
                var sum = 0
                for dy in 0..<cell {
                    let row = (by * cell + dy) * w + bx * cell
                    for dx in 0..<cell { sum += Int(y[row + dx]) }
                }
                means[by * bw + bx] = UInt8(sum / (cell * cell))
            }
        }
        var rowMin = means
        for by in 0..<bh {
            for bx in 0..<bw {
                var m: UInt8 = 255
                for x in max(0, bx - radius)...min(bw - 1, bx + radius) { m = min(m, means[by * bw + x]) }
                rowMin[by * bw + bx] = m
            }
        }
        var mins = rowMin
        for by in 0..<bh {
            for bx in 0..<bw {
                var m: UInt8 = 255
                for yy in max(0, by - radius)...min(bh - 1, by + radius) { m = min(m, rowMin[yy * bw + bx]) }
                mins[by * bw + bx] = m
            }
        }
        var f = [UInt8](repeating: 0, count: w * h)
        for py in 0..<h {
            let by = min(py / cell, bh - 1)
            for px in 0..<w { f[py * w + px] = mins[by * bw + min(px / cell, bw - 1)] }
        }
        floor = f
        average = Self.boxMean(y, width: w, height: h, radius: 9)
    }

    private static func boxMean(_ y: [UInt8], width w: Int, height h: Int, radius: Int) -> [UInt8] {
        var sums = [Int32](repeating: 0, count: (w + 1) * (h + 1))
        var out = [UInt8](repeating: 0, count: w * h)
        sums.withUnsafeMutableBufferPointer { s in
            for py in 0..<h {
                var row: Int32 = 0
                for px in 0..<w {
                    row &+= Int32(y[py * w + px])
                    s[(py + 1) * (w + 1) + px + 1] = s[py * (w + 1) + px + 1] &+ row
                }
            }
            for py in 0..<h {
                let y0 = max(0, py - radius), y1 = min(h, py + radius + 1)
                for px in 0..<w {
                    let x0 = max(0, px - radius), x1 = min(w, px + radius + 1)
                    let top: Int32 = s[y0 * (w + 1) + x1] &- s[y0 * (w + 1) + x0]
                    let bottom: Int32 = s[y1 * (w + 1) + x1] &- s[y1 * (w + 1) + x0]
                    out[py * w + px] = UInt8(truncatingIfNeeded: Int(bottom &- top) / ((x1 - x0) * (y1 - y0)))
                }
            }
        }
        return out
    }

    /// `holes` looks for the dark inside of a ring instead: neighboring rings blur into one another
    /// on a small picture, but their insides stay apart.
    func squares(contrast: Int, againstAverage: Bool = false, holes: Bool = false) -> [ReaderSquare] {
        let reach = holes ? 0 : 1
        let level = againstAverage ? average : floor
        // Run-length connected components (8-connected).
        struct Run { var x0: Int32; var x1: Int32; var y: Int32 }
        var runs: [Run] = []
        runs.reserveCapacity(20000)
        var parent: [Int32] = []
        parent.reserveCapacity(20000)
        func find(_ i: Int32) -> Int32 {
            var i = i
            while parent[Int(i)] != i {
                parent[Int(i)] = parent[Int(parent[Int(i)])]
                i = parent[Int(i)]
            }
            return i
        }
        var previous = 0..<0
        luma.withUnsafeBufferPointer { l in
            level.withUnsafeBufferPointer { f in
                for y in 0..<height {
                    let start = runs.count
                    var j = previous.lowerBound
                    var x = 0
                    let base = y * width
                    while x < width {
                        if (Int(l[base + x]) > Int(f[base + x]) + contrast) == holes { x += 1; continue }
                        let x0 = x
                        while x < width && (Int(l[base + x]) > Int(f[base + x]) + contrast) != holes { x += 1 }
                        let index = Int32(runs.count)
                        runs.append(Run(x0: Int32(x0), x1: Int32(x - 1), y: Int32(y)))
                        parent.append(index)
                        while j < previous.upperBound && Int(runs[j].x1) < x0 - reach { j += 1 }
                        var k = j
                        while k < previous.upperBound && Int(runs[k].x0) < x + reach {
                            let a = find(Int32(k)), b = find(index)
                            if a != b { parent[Int(max(a, b))] = min(a, b) }
                            k += 1
                        }
                    }
                    previous = start..<runs.count
                }
            }
        }
        struct Blob {
            var minX = Int32.max, maxX = Int32.min, minY = Int32.max, maxY = Int32.min
            var members: [Int32] = []
        }
        var slot = [Int32](repeating: -1, count: runs.count)
        var blobs: [Blob] = []
        for i in 0..<runs.count {
            let root = Int(find(Int32(i)))
            if slot[root] < 0 { slot[root] = Int32(blobs.count); blobs.append(Blob()) }
            let s = Int(slot[root])
            let r = runs[i]
            blobs[s].minX = min(blobs[s].minX, r.x0)
            blobs[s].maxX = max(blobs[s].maxX, r.x1)
            blobs[s].minY = min(blobs[s].minY, r.y)
            blobs[s].maxY = max(blobs[s].maxY, r.y)
            blobs[s].members.append(Int32(i))
        }
        let maxSize = Int32(min(width, height) / 6)
        var out: [ReaderSquare] = []
        for blob in blobs {
            let bw = blob.maxX - blob.minX + 1, bh = blob.maxY - blob.minY + 1
            guard bw >= 9, bh >= 9, bw <= maxSize, bh <= maxSize,
                  bw * 5 >= bh * 3, bh * 5 >= bw * 3 else { continue }
            // Corners: extremes along the two diagonals (valid for any roll under 45 degrees).
            var tl = SIMD2<Double>(), tr = SIMD2<Double>(), br = SIMD2<Double>(), bl = SIMD2<Double>()
            var tlKey = Double.infinity, brKey = -Double.infinity, trKey = -Double.infinity, blKey = Double.infinity
            for m in blob.members {
                let r = runs[Int(m)]
                let top = Double(r.y), bottom = Double(r.y) + 1
                let left = Double(r.x0), right = Double(r.x1) + 1
                if left + top < tlKey { tlKey = left + top; tl = SIMD2(left, top) }
                if right + bottom > brKey { brKey = right + bottom; br = SIMD2(right, bottom) }
                if right - top > trKey { trKey = right - top; tr = SIMD2(right, top) }
                if left - bottom < blKey { blKey = left - bottom; bl = SIMD2(left, bottom) }
            }
            let u = ((tr - tl) + (br - bl)) * 0.5
            let v = ((bl - tl) + (br - tr)) * 0.5
            let lu = (u * u).sum().squareRoot(), lv = (v * v).sum().squareRoot()
            let area = abs(u.x * v.y - u.y * v.x)
            guard lu > 7, lv > 7, lu < lv * 1.6, lv < lu * 1.6,
                  area >= 0.48 * Double(bw * bh), u.x > abs(u.y), v.y > abs(v.x) else { continue }
            // The outline of the quad must be mostly inside the blob (rejects letters and odd shapes).
            let corners = [tl, tr, br, bl]
            let center = SIMD2(Double(blob.minX + blob.maxX + 1) / 2, Double(blob.minY + blob.maxY + 1) / 2)
            var hits = 0, total = 0
            for e in 0..<4 {
                for step in 1..<10 {
                    let t = Double(step) / 10
                    let p = corners[e] * (1 - t) + corners[(e + 1) % 4] * t
                    var hit = false
                    for inset in [0.06, 0.13] where !hit {
                        let q = p + (center - p) * inset
                        let x = min(max(Int(q.x), 0), width - 1), y = min(max(Int(q.y), 0), height - 1)
                        hit = (Int(luma[y * width + x]) > Int(level[y * width + x]) + contrast) != holes
                    }
                    total += 1
                    if hit { hits += 1 }
                }
            }
            let quality = Double(hits) / Double(total)
            guard quality >= 0.75 else { continue }
            // A ring's inside is smaller than the tile it belongs to.
            let grow = holes ? 1.12 : 1
            out.append(ReaderSquare(center: center, u: u * grow, v: v * grow, side: (lu + lv) / 2 * grow,
                                    quality: holes ? quality * 0.9 : quality))
        }
        return out
    }

    /// Union of several contrast levels, one square per place.
    func allSquares() -> [ReaderSquare] {
        // Against the local average for thin, dim outlines; against the dark level for solid tiles.
        let passes: [(contrast: Int, average: Bool, holes: Bool)] = [
            (10, true, false), (4, true, true), (14, true, true),
            (32, false, false), (58, false, false), (28, false, true),
        ]
        var results = [[ReaderSquare]](repeating: [], count: passes.count)
        results.withUnsafeMutableBufferPointer { out in
            let out = out
            DispatchQueue.concurrentPerform(iterations: passes.count) { i in
                out[i] = squares(contrast: passes[i].contrast, againstAverage: passes[i].average,
                                 holes: passes[i].holes)
            }
        }
        var found = results.flatMap { $0 }
        found.sort { $0.quality > $1.quality }
        var kept: [ReaderSquare] = []
        var buckets: [Int: [Int]] = [:]
        let size = 64.0
        for s in found {
            let bx = Int(s.center.x / size), by = Int(s.center.y / size)
            var duplicate = false
            for dy in -1...1 {
                for dx in -1...1 {
                    for i in buckets[(by + dy) * 4096 + bx + dx] ?? [] {
                        let d = kept[i].center - s.center
                        if (d * d).sum().squareRoot() < 0.55 * max(kept[i].side, s.side) { duplicate = true }
                    }
                }
            }
            if duplicate { continue }
            buckets[by * 4096 + bx, default: []].append(kept.count)
            kept.append(s)
            if kept.count >= 1500 { break }
        }
        return kept
    }
}
