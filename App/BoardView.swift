import OpeningKit
import SwiftUI

/// A chess board. Drag a piece, or tap it and then a square. Works the same with a mouse, and every
/// square is a button, so a keyboard can play it too.
///
/// Each marker means one thing: gold for the last move, a stronger gold with a dark inner border
/// for the selected piece, green with a dark border for a revealed answer, red with a ✕ for a
/// wrong try, and slate dots for where a move can go. Markers are solid colours, one per square
/// shade, so they read the same on both. Arrows show a revealed answer (green) and the reply that
/// punishes a wrong try (red), or what the last move does (green). Bright yellow squares are a hint. Pieces slide to their squares when the position changes.
struct BoardView: View {
    let position: Position
    /// The colour shown at the bottom.
    let perspective: Side
    var lastMove: Move?
    var answer: Move?
    var wrong: Move?
    /// The opponent's reply that punishes `wrong`.
    var threat: Move?
    /// What the last move does, as arrows.
    var ideas: [Move] = []
    /// Squares a hint points at.
    var hints: Set<Square> = []
    /// The moves the opening continues with. When set, only these get dots (none at the end of a
    /// line), and tapping a dotted square plays the move to it without selecting the piece first.
    /// When nil, a selected piece shows all its legal moves.
    var book: [Move]?
    /// Called with a legal move. Leave nil for a board that cannot be played on.
    var onMove: ((Move) -> Void)?

    @State private var selected: Square?
    @State private var pieces: [PlacedPiece] = []
    /// Resets by itself, animated, so a piece dropped somewhere illegal glides home.
    @GestureState(resetTransaction: Transaction(animation: .easeOut(duration: 0.16))) private var drag: Drag?
    @AppStorage(BoardTheme.settingKey) private var theme = BoardTheme.opening
    @Environment(\.openingHue) private var hue
    @Environment(\.dynamicTypeSize) private var typeSize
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

    private struct Drag {
        let from: Square
        var location: CGPoint
    }

    var body: some View {
        let targets = self.targets
        let colors = theme.colors(hue: hue)
        let checked = position.isInCheck ? Square.all.first { position[$0] == king } : nil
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
                                    colors: colors,
                                    checked: checked == square,
                                    target: targets.contains(square),
                                    fileLabel: rank == ranks.last,
                                    rankLabel: file == files.first
                                )
                            }
                        }
                    }
                }
            }
            .overlay { pieceLayer(size: size) }
            .overlay { arrows(size: size) }
            // Wins over the squares' buttons once the finger moves. At accessibility sizes the board
            // sits in a scroll view, where a drag has to scroll.
            .highPriorityGesture(dragging(size: size), including: onMove == nil || typeSize.isAccessibilitySize ? .subviews : .all)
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
        .onChange(of: position, initial: true) { old, new in
            selected = nil
            pieces = PlacedPiece.follow(pieces, to: new)
            guard old != new, lastMove != nil else { return }
            let captured = Square.all.count { old[$0] != nil } > Square.all.count { new[$0] != nil }
            (captured ? Sound.capture : .move).play()
        }
    }

    private var king: Piece { Piece(side: position.sideToMove, kind: .king) }

    private func center(of square: Square, size: CGFloat) -> CGPoint {
        let column = perspective == .white ? square.file : 7 - square.file
        let row = perspective == .white ? 7 - square.rank : square.rank
        return CGPoint(x: (CGFloat(column) + 0.5) * size, y: (CGFloat(row) + 0.5) * size)
    }

    private func square(at point: CGPoint, size: CGFloat) -> Square? {
        let column = Int((point.x / size).rounded(.down)), row = Int((point.y / size).rounded(.down))
        return Square(file: perspective == .white ? column : 7 - column, rank: perspective == .white ? 7 - row : row)
    }

    private func dragging(size: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($drag) { value, state, _ in
                guard let from = square(at: value.startLocation, size: size), position[from]?.side == position.sideToMove else { return }
                state = Drag(from: from, location: value.location)
            }
            .onEnded { value in
                guard let from = square(at: value.startLocation, size: size), let to = square(at: value.location, size: size),
                      let move = playable.first(where: { $0.from == from && $0.to == to }) else { return }
                selected = nil
                onMove?(move)
            }
    }

    private func pieceLayer(size: CGFloat) -> some View {
        ZStack {
            if let drag, let over = square(at: drag.location, size: size) {
                Rectangle()
                    .strokeBorder(.white, lineWidth: max(size * 0.06, 2))
                    .frame(width: size, height: size)
                    .position(center(of: over, size: size))
            }
            ForEach(pieces) { placed in
                let held = drag?.from == placed.square
                PieceGlyph(piece: placed.piece, size: size)
                    .scaleEffect(held ? 1.5 : 1)
                    .position(held ? drag?.location ?? .zero : center(of: placed.square, size: size))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: placed.square)
                    .zIndex(held ? 1 : 0)
                    .transition(.opacity.animation(reduceMotion ? nil : .easeOut(duration: 0.15)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func arrows(size: CGFloat) -> some View {
        ZStack {
            ForEach(ideas, id: \.self) { arrow($0, color: Marker.answerArrow, size: size) }
            if let answer { arrow(answer, color: Marker.answerArrow, size: size) }
            if let threat { arrow(threat, color: Marker.threatArrow, size: size) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func arrow(_ move: Move, color: Color, size: CGFloat) -> some View {
        Arrow(from: center(of: move.from, size: size), to: center(of: move.to, size: size), width: size * 0.16)
            .fill(color.opacity(0.85))
    }

    /// Pawns reaching the last rank become queens. No opening line needs anything else.
    private var playable: [Move] {
        position.legalMoves().filter { ($0.promotion ?? .queen) == .queen }
    }

    /// Book moves when the opening lists them (narrowed to the piece in hand), otherwise that piece's
    /// legal moves.
    private var targets: Set<Square> {
        let selected = drag?.from ?? selected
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

    private func cell(_ square: Square, size: CGFloat, colors: BoardTheme.Colors, checked: Bool, target: Bool, fileLabel: Bool, rankLabel: Bool) -> some View {
        let light = !(square.file + square.rank).isMultiple(of: 2)
        let piece = position[square]
        return Button { tap(square) } label: {
            ZStack {
                fill(square, light: light, colors: colors)
                if checked {
                    Rectangle().fill(RadialGradient(colors: [Marker.check, Marker.check.opacity(0)], center: .center, startRadius: size * 0.15, endRadius: size * 0.65))
                }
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

    private func fill(_ square: Square, light: Bool, colors: BoardTheme.Colors) -> Color {
        let marker: Marker? =
            if answer?.from == square || answer?.to == square { .answer }
            else if selected == square { .selected }
            else if hints.contains(square) { .hint }
            else if wrong?.from == square || wrong?.to == square { .wrong }
            else if lastMove?.from == square || lastMove?.to == square { .lastMove }
            else { nil }
        guard let marker else { return light ? colors.light : colors.dark }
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
        if hints.contains(square) { state.append("hint") }
        if wrong?.from == square { state.append("wrong try, from here") }
        if wrong?.to == square { state.append("wrong try") }
        if lastMove?.from == square { state.append("last move, from here") }
        if lastMove?.to == square { state.append("last move") }
        if target { state.append(book == nil ? "can move here" : "opening move") }
        return state.joined(separator: ", ")
    }

    private func tap(_ square: Square) {
        guard let onMove else { return }
        let legal = playable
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
    static let hint = Marker(light: Color(red: 1, green: 0.88, blue: 0.22), dark: Color(red: 0.98, green: 0.80, blue: 0.10))
    static let wrong = Marker(light: Color(red: 0.93, green: 0.62, blue: 0.60), dark: Color(red: 0.80, green: 0.44, blue: 0.43))
    static let answer = Marker(light: Color(red: 0.64, green: 0.86, blue: 0.62), dark: Color(red: 0.42, green: 0.68, blue: 0.45))
    /// Dark enough to stand out against both square shades and the green fill.
    static let answerBorder = Color(red: 0.04, green: 0.28, blue: 0.10)
    static let answerArrow = Color(red: 0.08, green: 0.50, blue: 0.22)
    static let threatArrow = Color(red: 0.78, green: 0.12, blue: 0.14)
    static let check = Color(red: 0.92, green: 0.10, blue: 0.10)
    static let wrongMark = Color(red: 0.42, green: 0.06, blue: 0.06)
    /// Move dots: slate on both shades, each above 3:1 against its square.
    static let dot = Marker(light: Color(red: 0.40, green: 0.44, blue: 0.50), dark: Color(red: 0.20, green: 0.23, blue: 0.28))
}

/// A piece that keeps its identity from move to move, so the board can slide it.
private struct PlacedPiece: Identifiable {
    let id: Int
    let piece: Piece
    var square: Square

    /// Carries `old` over to `position`: pieces that stayed keep their place, and one that left a
    /// square goes to where the same kind of piece appeared.
    static func follow(_ old: [PlacedPiece], to position: Position) -> [PlacedPiece] {
        var moved = old.filter { position[$0.square] != $0.piece }
        let stayed = old.filter { position[$0.square] == $0.piece }
        let taken = Set(stayed.map(\.square))
        var nextID = (old.map(\.id).max() ?? -1) + 1
        let arrived = Square.all.compactMap { square -> PlacedPiece? in
            guard let piece = position[square], !taken.contains(square) else { return nil }
            if let index = moved.firstIndex(where: { $0.piece == piece }) {
                var placed = moved.remove(at: index)
                placed.square = square
                return placed
            }
            defer { nextID += 1 }
            return PlacedPiece(id: nextID, piece: piece, square: square)
        }
        return stayed + arrived
    }
}

private struct Arrow: Shape {
    let from: CGPoint
    let to: CGPoint
    let width: CGFloat

    func path(in rect: CGRect) -> Path {
        let length = hypot(to.x - from.x, to.y - from.y)
        let head = width * 2.4
        var path = Path()
        path.addLines([
            CGPoint(x: width, y: -width / 2), CGPoint(x: length - head, y: -width / 2),
            CGPoint(x: length - head, y: -width * 1.4), CGPoint(x: length, y: 0),
            CGPoint(x: length - head, y: width * 1.4), CGPoint(x: length - head, y: width / 2),
            CGPoint(x: width, y: width / 2),
        ])
        path.closeSubpath()
        let turn = CGAffineTransform(translationX: from.x, y: from.y).rotated(by: atan2(to.y - from.y, to.x - from.x))
        return path.applying(turn)
    }
}

/// A small picture of a position, drawn in one pass so a screen of them stays light.
struct MiniBoard: View {
    let position: Position
    let perspective: Side
    let hue: Double
    @AppStorage(BoardTheme.settingKey) private var theme = BoardTheme.opening

    var body: some View {
        let colors = theme.colors(hue: hue)
        Canvas { context, canvas in
            let size = canvas.width / 8
            for square in Square.all {
                let column = perspective == .white ? square.file : 7 - square.file
                let row = perspective == .white ? 7 - square.rank : square.rank
                let rect = CGRect(x: CGFloat(column) * size, y: CGFloat(row) * size, width: size, height: size)
                context.fill(Path(rect), with: .color((square.file + square.rank).isMultiple(of: 2) ? colors.dark : colors.light))
                guard let piece = position[square] else { continue }
                let glyph = Text(piece.kind.glyph).font(.system(size: size * 0.95))
                let center = CGPoint(x: rect.midX, y: rect.midY)
                let ink = context.resolve(glyph.foregroundStyle(.black))
                if piece.side == .white {
                    for (x, y) in [(-1.0, 0.0), (1, 0), (0, -1), (0, 1)] {
                        context.draw(ink, at: CGPoint(x: center.x + x * size * 0.05, y: center.y + y * size * 0.05))
                    }
                    context.draw(context.resolve(glyph.foregroundStyle(.white)), at: center)
                } else {
                    context.draw(ink, at: center)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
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

extension PieceKind {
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
