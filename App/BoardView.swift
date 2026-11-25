import OpeningKit
import SwiftUI

/// A chess board. Tap a piece, then tap a square to move it. Works the same with a mouse.
struct BoardView: View {
    let position: Position
    /// The colour shown at the bottom.
    let perspective: Side
    /// Squares outlined in the accent colour, used for the last move or a revealed answer.
    var marked: Set<Square> = []
    /// Squares carrying a dot, used for the moves the opening continues with.
    var dots: Set<Square> = []
    /// Called with a legal move. Leave nil for a board that cannot be played on.
    var onMove: ((Move) -> Void)?

    @State private var selected: Square?

    var body: some View {
        let targets = Set(position.legalMoves().filter { $0.from == selected }.map(\.to))
        let ranks = perspective == .white ? Array((0..<8).reversed()) : Array(0..<8)
        let files = perspective == .white ? Array(0..<8) : Array((0..<8).reversed())

        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height) / 8
            VStack(spacing: 0) {
                ForEach(ranks, id: \.self) { rank in
                    HStack(spacing: 0) {
                        ForEach(files, id: \.self) { file in
                            if let square = Square(file: file, rank: rank) {
                                cell(square, size: size, dotted: targets.contains(square) || dots.contains(square))
                            }
                        }
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: position) { selected = nil }
    }

    private func cell(_ square: Square, size: CGFloat, dotted: Bool) -> some View {
        ZStack {
            (square.file + square.rank).isMultiple(of: 2) ? Theme.darkSquare : Theme.lightSquare
            if marked.contains(square) || selected == square {
                Rectangle().strokeBorder(Theme.accent, lineWidth: 3)
            }
            if let piece = position[square] {
                Text(piece.kind.glyph)
                    .font(.system(size: size * 0.78))
                    .foregroundStyle(piece.side == .white ? .white : .black)
                    .shadow(color: piece.side == .white ? .black : .white.opacity(0.45), radius: 0.6)
            }
            if dotted {
                Circle().fill(Theme.accent).frame(width: size * 0.26, height: size * 0.26)
            }
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onTapGesture { tap(square) }
        .accessibilityLabel(square.name)
    }

    private func tap(_ square: Square) {
        guard let onMove else { return }
        // Pawns reaching the last rank become queens. No opening line needs anything else.
        let move = position.legalMoves().first {
            $0.from == selected && $0.to == square && ($0.promotion ?? .queen) == .queen
        }
        if let move {
            selected = nil
            onMove(move)
        } else {
            selected = position[square]?.side == position.sideToMove ? square : nil
        }
    }
}

private extension PieceKind {
    /// The solid chess symbol, forced to text style so it takes the foreground colour.
    var glyph: String {
        let symbol = switch self {
        case .king: "\u{265A}"
        case .queen: "\u{265B}"
        case .rook: "\u{265C}"
        case .bishop: "\u{265D}"
        case .knight: "\u{265E}"
        case .pawn: "\u{265F}"
        }
        return symbol + "\u{FE0E}"
    }
}
