import SpelldownCore
import SwiftUI

struct BoardPanel: View {
    let title: String
    let board: BoardState
    let advice: BoardAdvice?
    let isBest: Bool
    let correct: (_ row: Int, _ column: Int, _ tile: Tile) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            HStack(alignment: .top, spacing: 16) {
                tiles
                suggestions
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isBest ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isBest ? 3 : 1)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3).foregroundStyle(.secondary)
            if isBest {
                Text("PLAY THIS")
                    .font(.callout.bold())
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Color.accentColor, in: Capsule())
                    .foregroundStyle(.white)
            }
            Spacer()
            if let advice {
                switch advice.status {
                case .open:
                    Text("\(advice.remaining)").font(.system(size: 28, weight: .bold)).monospacedDigit()
                    Text(advice.remaining == 1 ? "word" : "words").foregroundStyle(.secondary)
                case .solved:
                    Text("Solved").font(.title2.bold()).foregroundStyle(.green)
                case .outOfTries:
                    Text("Out of tries").font(.title2.bold()).foregroundStyle(.secondary)
                case .checkTiles:
                    Text("Check the tiles").font(.title2.bold()).foregroundStyle(.orange)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(height: 32)
    }

    private var tiles: some View {
        VStack(spacing: 3) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 4) {
                    ForEach(0..<5, id: \.self) { column in
                        if row < board.rows.count, column < board.rows[row].tiles.count {
                            TileButton(tile: board.rows[row].tiles[column]) { correct(row, column, $0) }
                        } else {
                            RoundedRectangle(cornerRadius: 5)
                                .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1.5)
                                .frame(width: TileButton.side, height: TileButton.side)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var suggestions: some View {
        if let advice, advice.status == .open {
            VStack(alignment: .leading, spacing: 4) {
                if advice.openers.isEmpty {
                    ForEach(Array(advice.topAnswers.enumerated()), id: \.element.word) { index, ranked in
                        suggestion(ranked.word, note: Self.percent(ranked.probability), first: index == 0)
                    }
                } else {
                    Text("Best first words").font(.callout).foregroundStyle(.secondary)
                    ForEach(Array(advice.openers.enumerated()), id: \.element.word) { index, opener in
                        suggestion(opener.word, note: "~\(Int(opener.averageLeft.rounded())) left", first: index == 0)
                    }
                }
            }
        }
    }

    private func suggestion(_ word: String, note: String, first: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(word)
                .font(.system(size: first ? 28 : 22, weight: first ? .bold : .medium, design: .monospaced))
            Spacer(minLength: 4)
            Text(note).font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var footer: some View {
        if let advice, advice.status == .open {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 2) {
                if let narrowing = advice.narrowing {
                    pick("Best for narrowing", narrowing.word,
                         note: "~\(Int(narrowing.averageLeft.rounded())) left")
                }
                if let guess = advice.bestGuess {
                    pick("Best for points", guess.word, note: "\(Int(guess.expectedPoints.rounded())) pts")
                }
            }
        } else if advice?.status == .checkTiles {
            Text("No word fits these colors. Click a wrong tile to fix it.")
                .foregroundStyle(.secondary)
        }
    }

    private func pick(_ label: String, _ word: String, note: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(word).font(.system(size: 20, weight: .bold, design: .monospaced))
            Text(note).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .lineLimit(1)
    }

    private static func percent(_ p: Double) -> String {
        p < 0.01 ? "<1%" : "\(Int((p * 100).rounded()))%"
    }
}

/// A read tile; click to correct its letter or color.
struct TileButton: View {
    static let side: CGFloat = 30

    let tile: Tile
    let save: (Tile) -> Void

    @State private var editing = false

    var body: some View {
        Button {
            editing = true
        } label: {
            Text(String(tile.letter))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(tile.color == .gray ? Color.white : Color.black.opacity(0.85))
                .frame(width: Self.side, height: Self.side)
                .background(Self.fill(tile.color), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help("Click to correct")
        .popover(isPresented: $editing) {
            TileEditor(tile: tile) {
                save($0)
                editing = false
            }
        }
    }

    private static func fill(_ color: TileColor) -> Color {
        switch color {
        case .gray: Color(red: 103 / 255, green: 111 / 255, blue: 133 / 255)
        case .yellow: Color(red: 247 / 255, green: 204 / 255, blue: 115 / 255)
        case .green: Color(red: 95 / 255, green: 179 / 255, blue: 156 / 255)
        }
    }
}

/// The correction popover. Its own view, so it starts from the tile that was clicked.
private struct TileEditor: View {
    let save: (Tile) -> Void

    @State private var letter: String
    @State private var color: TileColor

    init(tile: Tile, save: @escaping (Tile) -> Void) {
        self.save = save
        _letter = State(initialValue: String(tile.letter))
        _color = State(initialValue: tile.color)
    }

    var body: some View {
        VStack(spacing: 10) {
            TextField("Letter", text: $letter)
                .font(.title.bold())
                .multilineTextAlignment(.center)
                .frame(width: 60)
                .onChange(of: letter) { _, new in
                    // Keep only the last A-Z typed.
                    let last = new.uppercased().last { $0.isASCII && $0.isLetter }
                    let cleaned = last.map { String($0) } ?? ""
                    if cleaned != new { letter = cleaned }
                }
                .onSubmit(commit)
            Picker("Color", selection: $color) {
                ForEach(TileColor.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Button("Apply", action: commit)
                .keyboardShortcut(.defaultAction)
                .disabled(letter.isEmpty)
        }
        .padding(14)
        .frame(width: 220)
    }

    private func commit() {
        guard let character = letter.first else { return }
        save(Tile(letter: character, color: color))
    }
}
