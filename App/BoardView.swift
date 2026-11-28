import OpeningKit
import SwiftUI

/// A chess board. Tap a piece, then tap a square to move it. Works the same with a mouse, and
/// every square is a button, so a keyboard can play it too.
///
/// Each marker means one thing: gold for the last move, a stronger gold with a dark inner border
/// for the selected piece, green with a dark border for a revealed answer, red with a ✕ for a
/// wrong try, and slate dots for where a move can go. Markers are solid colours, one per square
/// shade, so they read the same on both. Only the pieces fade when the position changes.
struct BoardView: View {
    let position: Position
    /// The colour shown at the bottom.
    let perspective: Side
    var lastMove: Move?
    var answer: Move?
    var wrong: Move?
    /// The moves the opening continues with. When set, only these get dots (none at the end of a
    /// line), and tapping a dotted square plays the move to it without selecting the piece first.
    /// When nil, a selected piece shows all its legal moves.
    var book: [Move]?
    /// Called with a legal move. Leave nil for a board that cannot be played on.
    var onMove: ((Move) -> Void)?

    @State private var selected: Square?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var rotor
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorSchemeContrast) private var contrast

    /// How far down the board (0 top, 1 bottom) the topmost square of `moves` sits, less half a
    /// row of margin: the point to scroll to so those moves stay in view.
    static func focus(on moves: [Move], perspective: Side) -> CGFloat {
        let rows = moves.flatMap { [$0.from, $0.to] }.map { perspective == .white ? 7 - $0.rank : $0.rank }
        guard let top = rows.min() else { return 0 }
        return max(0, (CGFloat(top) - 0.5) / 8)
    }

    var body: some View {
        let targets = self.targets
        let ranks = perspective == .white ? Array((0..<8).reversed()) : Array(0..<8)
        let files = perspective == .white ? Array(0..<8) : Array((0..<8).reversed())

        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height) / 8
            VStack(spacing: 0) {
                ForEach(ranks, id: \.self) { rank in
                    HStack(spacing: 0) {
                        ForEach(files, id: \.self) { file in
                            if let square = Square(file: file, rank: rank) {
                                cell(
                                    square,
                                    size: size,
                                    target: targets.contains(square),
                                    fileLabel: rank == ranks.last,
                                    rankLabel: file == files.first
                                )
                            }
                        }
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Board, \(perspective.rawValue) at the bottom")
        // Jump straight to a piece or a destination instead of stepping through 64 squares.
        .accessibilityRotor("Pieces to move") {
            ForEach(squares(ranks, files).filter { onMove != nil && position[$0]?.side == position.sideToMove }, id: \.self) { square in
                AccessibilityRotorEntry(Text(spokenLabel(square)), id: square, in: rotor)
            }
        }
        .accessibilityRotor("Moves") {
            ForEach(squares(ranks, files).filter(targets.contains), id: \.self) { square in
                AccessibilityRotorEntry(Text(spokenLabel(square)), id: square, in: rotor)
            }
        }
        .onChange(of: position) { selected = nil }
    }

    /// Book moves when the opening lists them (narrowed to the selected piece), otherwise the
    /// selected piece's legal moves.
    private var targets: Set<Square> {
        if let book {
            return Set(book.filter { selected == nil || $0.from == selected }.map(\.to))
        }
        guard let selected else { return [] }
        return Set(position.legalMoves().filter { $0.from == selected }.map(\.to))
    }

    private func squares(_ ranks: [Int], _ files: [Int]) -> [Square] {
        ranks.flatMap { rank in files.compactMap { Square(file: $0, rank: rank) } }
    }

    private func spokenLabel(_ square: Square) -> String {
        "\(square.name), \(position[square].map(\.spokenName) ?? "empty")"
    }

    private func cell(_ square: Square, size: CGFloat, target: Bool, fileLabel: Bool, rankLabel: Bool) -> some View {
        let light = !(square.file + square.rank).isMultiple(of: 2)
        let piece = position[square]
        return Button { tap(square) } label: {
            ZStack {
                fill(square, light: light)
                if answer?.from == square || answer?.to == square {
                    Rectangle().strokeBorder(Marker.answerBorder, lineWidth: max(size * 0.04, 2))
                } else if selected == square {
                    Rectangle().strokeBorder(.black.opacity(0.6), lineWidth: max(size * 0.04, 2))
                } else if withoutColor || contrast == .increased, lastMove?.from == square || lastMove?.to == square {
                    Rectangle().strokeBorder(.black.opacity(0.5), style: StrokeStyle(lineWidth: max(size * 0.03, 1.5), dash: [4, 3]))
                }
                coordinates(square, size: size, light: light, file: fileLabel, rank: rankLabel)
                if wrong?.to == square {
                    // Large in the middle of an empty square, small in the corner over a piece.
                    Image(systemName: "xmark")
                        .font(.system(size: piece == nil ? size * 0.35 : max(size * 0.18, 8), weight: .heavy))
                        .foregroundStyle(Marker.wrongMark)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: piece == nil ? .center : .topTrailing)
                        .padding(size * 0.07)
                }
                ZStack {
                    if let piece { PieceGlyph(piece: piece, size: size).transition(.opacity) }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: piece)
                if target {
                    let dot = light ? Marker.dot.light : Marker.dot.dark
                    if piece == nil {
                        Circle().fill(dot).frame(width: size * 0.3, height: size * 0.3)
                    } else {
                        Circle().strokeBorder(dot, lineWidth: size * 0.08).padding(size * 0.03)
                    }
                }
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // No pointer feedback while the board can't be played.
        .hoverHighlight(onMove != nil)
        .accessibilityLabel(spokenLabel(square))
        .accessibilityValue(state(of: square, target: target))
        .accessibilityRotorEntry(id: square, in: rotor)
        .accessibilityRemoveTraits(onMove == nil ? .isButton : [])
    }

    private func fill(_ square: Square, light: Bool) -> Color {
        let marker: Marker? =
            if answer?.from == square || answer?.to == square { .answer }
            else if selected == square { .selected }
            else if wrong?.from == square || wrong?.to == square { .wrong }
            else if lastMove?.from == square || lastMove?.to == square { .lastMove }
            else { nil }
        guard let marker else { return light ? Theme.lightSquare : Theme.darkSquare }
        return light ? marker.light : marker.dark
    }

    @ViewBuilder
    private func coordinates(_ square: Square, size: CGFloat, light: Bool, file: Bool, rank: Bool) -> some View {
        // Dark on both shades: above 4.5:1 on every square and marker colour, and never below 10pt (11 on Mac).
        let color = light ? Color(red: 0.20, green: 0.22, blue: 0.27) : Color(red: 0.10, green: 0.11, blue: 0.13)
        let font = Font.system(size: max(size * 0.2, Self.minCoordinate), weight: .semibold)
        if file {
            Text(String(square.name.prefix(1)))
                .font(font).foregroundStyle(color)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(size * 0.05)
        }
        if rank {
            Text(String(square.name.suffix(1)))
                .font(font).foregroundStyle(color)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(size * 0.05)
        }
    }

    /// Mac has no Dynamic Type, so its floor is a point higher.
    #if os(macOS)
    private static let minCoordinate: CGFloat = 11
    #else
    private static let minCoordinate: CGFloat = 10
    #endif

    private func state(of square: Square, target: Bool) -> String {
        var state: [String] = []
        if selected == square { state.append("selected") }
        if answer?.from == square { state.append("answer, move from here") }
        if answer?.to == square { state.append("answer, move here") }
        if wrong?.from == square { state.append("wrong try, from here") }
        if wrong?.to == square { state.append("wrong try") }
        if lastMove?.from == square { state.append("last move, from here") }
        if lastMove?.to == square { state.append("last move") }
        if target { state.append(book == nil ? "can move here" : "opening move") }
        return state.joined(separator: ", ")
    }

    private func tap(_ square: Square) {
        guard let onMove else { return }
        // Pawns reaching the last rank become queens. No opening line needs anything else.
        let legal = position.legalMoves().filter { ($0.promotion ?? .queen) == .queen }
        let bookMovesHere = (book ?? []).filter { $0.to == square }
        if let move = legal.first(where: { $0.from == selected && $0.to == square }) {
            selected = nil
            onMove(move)
        } else if position[square]?.side == position.sideToMove, square != selected {
            selected = square
            let moves = book.map { $0.filter { $0.from == square }.count } ?? legal.filter { $0.from == square }.count
            AccessibilityNotification.Announcement("\(spokenLabel(square)) selected, \(moves == 1 ? "1 move" : "\(moves) moves")").post()
        } else if selected == nil, bookMovesHere.count == 1 {
            onMove(bookMovesHere[0])
        } else {
            selected = nil
        }
    }
}

/// A square marker's colour on light and on dark squares.
private struct Marker {
    let light: Color
    let dark: Color

    static let lastMove = Marker(light: Color(red: 0.89, green: 0.84, blue: 0.62), dark: Color(red: 0.76, green: 0.65, blue: 0.33))
    /// Brighter than the last move on dark squares, where the two would otherwise match.
    static let selected = Marker(light: Color(red: 0.96, green: 0.80, blue: 0.40), dark: Color(red: 0.93, green: 0.75, blue: 0.30))
    static let wrong = Marker(light: Color(red: 0.93, green: 0.62, blue: 0.60), dark: Color(red: 0.80, green: 0.44, blue: 0.43))
    static let answer = Marker(light: Color(red: 0.64, green: 0.86, blue: 0.62), dark: Color(red: 0.42, green: 0.68, blue: 0.45))
    /// Dark enough to stand out against both square shades and the green fill.
    static let answerBorder = Color(red: 0.04, green: 0.28, blue: 0.10)
    static let wrongMark = Color(red: 0.42, green: 0.06, blue: 0.06)
    /// Move dots: slate on both shades, each above 3:1 against its square.
    static let dot = Marker(light: Color(red: 0.40, green: 0.44, blue: 0.50), dark: Color(red: 0.20, green: 0.23, blue: 0.28))
}

/// A chess symbol. Both sides use the solid glyph, so they are the same weight. White's is drawn
/// in white over black copies nudged eight ways around it, which gives it an outline, and its
/// inner cut-outs (the bands across a rook or a crown) show as black lines. Black pieces are solid
/// black, which already stands well clear of both square shades.
private struct PieceGlyph: View {
    let piece: Piece
    let size: CGFloat

    var body: some View {
        let glyph = Text(piece.kind.glyph)
        ZStack {
            if piece.side == .white {
                // Outline weight as a share of the square, tuned by eye against both shades.
                let offset = size * 0.026
                ForEach(0..<8, id: \.self) { step in
                    let angle = Double(step) * .pi / 4
                    glyph.foregroundStyle(.black).offset(x: offset * cos(angle), y: offset * sin(angle))
                }
                glyph.foregroundStyle(.white)
            } else {
                glyph.foregroundStyle(.black)
            }
        }
        .font(.system(size: size * 0.9))
        .fixedSize()
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private extension PieceKind {
    /// The solid chess symbol, forced to text style so it takes the foreground colour.
    var glyph: String {
        let scalar: UInt32 = switch self {
        case .king: 0x265A
        case .queen: 0x265B
        case .rook: 0x265C
        case .bishop: 0x265D
        case .knight: 0x265E
        case .pawn: 0x265F
        }
        return String(UnicodeScalar(scalar)!) + "\u{FE0E}"
    }

    var name: String {
        switch self {
        case .king: "king"
        case .queen: "queen"
        case .rook: "rook"
        case .bishop: "bishop"
        case .knight: "knight"
        case .pawn: "pawn"
        }
    }
}

private extension Piece {
    var spokenName: String { "\(side.rawValue) \(kind.name)" }
}
