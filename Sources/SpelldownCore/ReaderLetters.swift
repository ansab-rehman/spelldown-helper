import Accelerate
import CoreGraphics
import CoreText
import Foundation

/// A letter's ink, fitted to a fixed height and centered, zero mean and unit length.
struct ReaderGlyph {
    static let width = 32, height = 28
    static let letterHeight = 20.0

    /// `ink` is a size x size map, 0 background to 1 letter.
    static func normalize(_ ink: [Float], size: Int, scale: Double = 1) -> [Float]? {
        var rowCount = [Int](repeating: 0, count: size), columnCount = [Int](repeating: 0, count: size)
        for y in 0..<size {
            for x in 0..<size where ink[y * size + x] > 0.5 {
                rowCount[y] += 1
                columnCount[x] += 1
            }
        }
        guard let y0 = rowCount.firstIndex(where: { $0 >= 2 }), let y1 = rowCount.lastIndex(where: { $0 >= 2 }),
              let x0 = columnCount.firstIndex(where: { $0 >= 2 }), let x1 = columnCount.lastIndex(where: { $0 >= 2 }),
              y1 - y0 >= size / 8 else { return nil }
        let step = Double(y1 - y0 + 1) / (letterHeight * scale)
        let cx = Double(x0 + x1 + 1) / 2, cy = Double(y0 + y1 + 1) / 2
        var out = [Float](repeating: 0, count: width * height)
        // Keep ink near the letter only, so neighbors and tile edges do not count.
        let margin = 2
        for j in 0..<height {
            for i in 0..<width {
                var sum: Float = 0
                for sj in 0..<2 {
                    for si in 0..<2 {
                        let x = cx + (Double(i) + 0.25 + 0.5 * Double(si) - Double(width) / 2) * step - 0.5
                        let y = cy + (Double(j) + 0.25 + 0.5 * Double(sj) - Double(height) / 2) * step - 0.5
                        guard x >= Double(max(0, x0 - margin)), y >= Double(max(0, y0 - margin)),
                              x < Double(min(size - 1, x1 + margin)), y < Double(min(size - 1, y1 + margin))
                        else { continue }
                        let ix = Int(x), iy = Int(y)
                        let ax = Float(x - Double(ix)), ay = Float(y - Double(iy))
                        let k = iy * size + ix
                        sum += (ink[k] * (1 - ax) + ink[k + 1] * ax) * (1 - ay)
                            + (ink[k + size] * (1 - ax) + ink[k + size + 1] * ax) * ay
                    }
                }
                out[j * width + i] = sum / 4
            }
        }
        let mean = out.reduce(0, +) / Float(out.count)
        var norm: Float = 0
        for i in out.indices {
            out[i] -= mean
            norm += out[i] * out[i]
        }
        guard norm > 1e-6 else { return nil }
        let inverse = 1 / norm.squareRoot()
        for i in out.indices { out[i] *= inverse }
        return out
    }

    static func blur(_ map: [Float], size: Int, passes: Int) -> [Float] {
        var a = map
        for _ in 0..<passes {
            var b = a
            for y in 0..<size {
                for x in 1..<(size - 1) {
                    let i = y * size + x
                    b[i] = 0.25 * a[i - 1] + 0.5 * a[i] + 0.25 * a[i + 1]
                }
            }
            a = b
            for y in 1..<(size - 1) {
                for x in 0..<size {
                    let i = y * size + x
                    a[i] = 0.25 * b[i - size] + 0.5 * b[i] + 0.25 * b[i + size]
                }
            }
        }
        return a
    }
}

struct ReaderAlphabet {
    enum Failure: Error { case fontUnavailable }
    /// Several blur levels per letter, to match sharp and soft pictures.
    private let templates: [(letter: Character, glyph: [Float])]

    init(fontURL: URL) throws {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as? [CTFontDescriptor],
              let base = descriptors.first else { throw Failure.fontUnavailable }
        let weightAxis = 0x77676874   // 'wght'
        let bold = CTFontDescriptorCreateCopyWithVariation(base, weightAxis as CFNumber, 700)
        let size = 64
        let font = CTFontCreateWithFontDescriptor(bold, 40, nil)
        var made: [(Character, [Float])] = []
        for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ" {
            var character = Array(String(letter).utf16)
            var glyph = [CGGlyph](repeating: 0, count: 1)
            guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1) else { throw Failure.fontUnavailable }
            let box = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1)
            var data = [UInt8](repeating: 0, count: size * size)
            data.withUnsafeMutableBytes { raw in
                guard let ctx = CGContext(data: raw.baseAddress, width: size, height: size, bitsPerComponent: 8,
                                          bytesPerRow: size, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
                ctx.setFillColor(gray: 1, alpha: 1)
                var position = CGPoint(x: CGFloat(size) / 2 - box.midX, y: CGFloat(size) / 2 - box.midY)
                CTFontDrawGlyphs(font, &glyph, &position, 1, ctx)
            }
            let ink = data.map { Float($0) / 255 }
            for passes in [0, 3, 8, 20] {
                if let g = ReaderGlyph.normalize(ReaderGlyph.blur(ink, size: size, passes: passes), size: size) {
                    made.append((letter, g))
                }
            }
        }
        guard made.count == 104 else { throw Failure.fontUnavailable }
        templates = made
    }

    /// Best letter and its correlation; `glyphs` are alternative fittings of the same tile.
    func match(_ glyphs: [[Float]]) -> (Character, Double) {
        let w = ReaderGlyph.width, h = ReaderGlyph.height
        var best: (Character, Float) = ("A", -1)
        for glyph in glyphs {
            for dy in -1...1 {
                for dx in -1...1 {
                    var moved = [Float](repeating: 0, count: w * h)
                    for y in max(0, dy)..<min(h, h + dy) {
                        for x in max(0, dx)..<min(w, w + dx) { moved[y * w + x] = glyph[(y - dy) * w + x - dx] }
                    }
                    for template in templates {
                        var sum: Float = 0
                        vDSP_dotpr(moved, 1, template.glyph, 1, &sum, vDSP_Length(w * h))
                        if sum > best.1 { best = (template.letter, sum) }
                    }
                }
            }
        }
        return (best.0, Double(max(best.1, 0)))
    }
}
