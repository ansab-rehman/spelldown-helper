import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
@testable import SpelldownCore

private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

private let fixtureNames = [
    "clean.png", "cam_straight.jpg", "cam_tilted.jpg", "cam_glare.jpg",
    "cam_far_blurry.jpg", "cam_mirrored.jpg", "cam_warm_mirrored.jpg",
]

private func load(_ name: String) throws -> CGImage {
    let url = root.appendingPathComponent("fixtures/\(name)")
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
}

private func expectedBoards() throws -> Boards {
    struct File: Decodable {
        struct Row: Decodable { let word: String; let colors: String }
        let boards: [[Row]]
    }
    let data = try Data(contentsOf: root.appendingPathComponent("fixtures/expected.json"))
    return try JSONDecoder().decode(File.self, from: data).boards.map { rows in
        BoardState(rows: rows.map { GuessRow(word: $0.word, colors: $0.colors) })
    }
}

private func makeReader() throws -> BoardReader {
    try BoardReader(fontURL: root.appendingPathComponent("Resources/OpenSans.ttf"))
}

private func canvas(width: Int, height: Int, _ draw: (CGContext) -> Void) throws -> CGImage {
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                         bytesPerRow: 0, space: space,
                                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    draw(context)
    return try #require(context.makeImage())
}

private func color(_ r: Int, _ g: Int, _ b: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
}

@Suite(.serialized) struct ReaderTests {
    @Test func fixtures() throws {
        let reader = try makeReader()
        let expected = try expectedBoards()
        for name in fixtureNames {
            let image = try load(name)
            _ = reader.read(image, mirror: .auto)
            let runs = 5
            let start = Date()
            var reading: BoardReading?
            for _ in 0..<runs { reading = reader.read(image, mirror: .auto) }
            let milliseconds = Date().timeIntervalSince(start) * 1000 / Double(runs)

            var letters = 0, colors = 0, total = 0
            for box in 0..<4 {
                for (r, row) in expected[box].rows.enumerated() {
                    for (c, tile) in row.tiles.enumerated() {
                        total += 1
                        guard let rows = reading?.boards[box].rows, r < rows.count else { continue }
                        if rows[r].tiles[c].letter == tile.letter { letters += 1 }
                        if rows[r].tiles[c].color == tile.color { colors += 1 }
                    }
                }
            }
            print("\(name): letters \(letters)/\(total), colors \(colors)/\(total), "
                  + String(format: "score %.3f, %.1f ms", reading?.score ?? 0, milliseconds)
                  + ", mirrored \(reading?.mirrored == true)")
            #expect(reading?.boards == expected, "\(name)")
            // The far, blurry picture is a flipped one too, despite its name.
            #expect(reading?.mirrored == (name.contains("mirrored") || name.contains("far_blurry")), "\(name)")
            #expect(reading?.outlines.count == 4)
            #if !DEBUG
            #expect(milliseconds < 100, "\(name)")
            #endif
        }
    }

    @Test func outlinesAreInSourceCoordinates() throws {
        let reader = try makeReader()
        for (name, flipped) in [("clean.png", false), ("cam_mirrored.jpg", true)] {
            let reading = try #require(reader.read(try load(name), mirror: .auto))
            let centers = reading.outlines.map { quad in
                CGPoint(x: quad.map(\.x).reduce(0, +) / 4, y: quad.map(\.y).reduce(0, +) / 4)
            }
            // The game's top-left box appears on the right of a flipped picture.
            #expect((centers[0].x > centers[1].x) == flipped)
            #expect(centers[0].y < centers[2].y)
            #expect(reading.outlines.joined().allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
        }
    }

    @Test func forcedMirrorModes() throws {
        let reader = try makeReader()
        let expected = try expectedBoards()
        #expect(reader.read(try load("cam_mirrored.jpg"), mirror: .flipped)?.boards == expected)
        #expect(reader.read(try load("clean.png"), mirror: .normal)?.boards == expected)
        #expect(reader.read(try load("clean.png"), mirror: .flipped)?.boards != expected)
    }

    /// Letters typed on empty tiles, and a row with only some tiles colored, are not guesses.
    @Test func unfinishedRowsAreIgnored() throws {
        let reader = try makeReader()
        let clean = try load("clean.png")
        let provider = try #require(CGDataProvider(url: root.appendingPathComponent("Resources/OpenSans.ttf") as CFURL))
        let font = CTFontCreateWithGraphicsFont(try #require(CGFont(provider)), 40, nil, nil)
        let edited = try canvas(width: clean.width, height: clean.height) { context in
            context.draw(clean, in: CGRect(x: 0, y: 0, width: clean.width, height: clean.height))
            func y(_ top: Double) -> Double { Double(clean.height) - top }
            // Top-left box, third row: three typed letters.
            for (column, letter) in ["S", "T", "O"].enumerated() {
                let text = NSAttributedString(string: letter, attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(255, 255, 255),
                ])
                let line = CTLineCreateWithAttributedString(text)
                let width = CTLineGetTypographicBounds(line, nil, nil, nil)
                context.textPosition = CGPoint(x: 207 + 73.5 * Double(column) - width / 2, y: y(766 + 73.3 * 2 + 14))
                CTLineDraw(line, context)
            }
            // Bottom-right box, fourth row: four colored tiles.
            context.setFillColor(color(103, 111, 133))
            for column in 0..<4 {
                context.fill(CGRect(x: 623 + 73.5 * Double(column) - 33.5, y: y(1335 + 73.3 * 3 + 33.5),
                                    width: 67, height: 67))
            }
        }
        #expect(reader.read(edited, mirror: .auto)?.boards == (try expectedBoards()))
    }

    @Test func picturesWithoutTheGame() throws {
        let reader = try makeReader()
        let flat = try canvas(width: 1920, height: 1080) { context in
            context.setFillColor(color(128, 118, 108))
            context.fill(CGRect(x: 0, y: 0, width: 1920, height: 1080))
        }
        #expect(reader.read(flat, mirror: .auto) == nil)
        // A uniform grid of squares (keyboard, calendar, window panes) is not the game.
        let grid = try canvas(width: 1920, height: 1080) { context in
            context.setFillColor(color(20, 26, 31))
            context.fill(CGRect(x: 0, y: 0, width: 1920, height: 1080))
            context.setFillColor(color(103, 111, 133))
            for row in 0..<14 {
                for column in 0..<24 {
                    context.fill(CGRect(x: 100 + column * 70, y: 40 + row * 70, width: 62, height: 62))
                }
            }
        }
        #expect(reader.read(grid, mirror: .auto) == nil)
        // The game's screen with the boards cropped away (LAST MOVE still visible).
        let lower = try #require(try load("clean.png").cropping(to: CGRect(x: 0, y: 1780, width: 1125, height: 656)))
        #expect(reader.read(lower, mirror: .auto) == nil)
    }
}
