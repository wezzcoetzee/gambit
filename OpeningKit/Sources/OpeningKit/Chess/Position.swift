/// A chess position with full move legality: castling, en passant, promotion and checks.
public struct Position: Hashable, Sendable {
    /// One piece code per square, zero when empty. A vector rather than an array, so the engine can
    /// copy positions by the hundred thousand without allocating.
    private var board: SIMD64<UInt8>
    public private(set) var sideToMove: Side
    private var castling: Castling
    private var enPassant: Square?

    public static let start = Position(fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -")!

    /// Reads the first four FEN fields. Move counters are ignored.
    public init?(fen: String) {
        let fields = fen.split(separator: " ")
        let rows = fields.first?.split(separator: "/") ?? []
        guard fields.count >= 2, rows.count == 8 else { return nil }

        var board = SIMD64<UInt8>()
        for (row, contents) in rows.enumerated() {
            var file = 0
            for character in contents {
                if let empty = character.wholeNumberValue {
                    file += empty
                    continue
                }
                guard let kind = PieceKind(rawValue: Character(character.lowercased())),
                      let square = Square(file: file, rank: 7 - row)
                else { return nil }
                board[square.index] = Piece(side: character.isUppercase ? .white : .black, kind: kind).code
                file += 1
            }
            guard file == 8 else { return nil }
        }

        self.board = board
        sideToMove = fields[1] == "w" ? .white : .black
        castling = fields.count > 2 ? Castling(fen: fields[2]) : []
        enPassant = fields.count > 3 ? Square(String(fields[3])) : nil
    }

    public subscript(square: Square) -> Piece? { Piece(code: board[square.index]) }

    public var isInCheck: Bool { isKingAttacked(sideToMove) }

    public func legalMoves() -> [Move] {
        pseudoLegalMoves().filter { !applying($0).isKingAttacked(sideToMove) }
    }

    /// Legal moves that take a piece or promote to a queen.
    func captures() -> [Move] {
        pseudoLegalMoves().filter { move in
            (self[move.to] != nil || move.promotion == .queen) && !applying(move).isKingAttacked(sideToMove)
        }
    }

    /// The position after `move`. The move must come from `legalMoves()`.
    public func applying(_ move: Move) -> Position {
        guard let piece = self[move.from] else { return self }
        var next = self
        next.board[move.from.index] = 0

        if piece.kind == .pawn, move.to == enPassant, let captured = Square(file: move.to.file, rank: move.from.rank) {
            next.board[captured.index] = 0
        }
        if piece.kind == .king, abs(move.to.file - move.from.file) == 2 {
            let kingside = move.to.file > move.from.file
            if let rookFrom = Square(file: kingside ? 7 : 0, rank: move.from.rank),
               let rookTo = Square(file: kingside ? 5 : 3, rank: move.from.rank) {
                next.board[rookTo.index] = next.board[rookFrom.index]
                next.board[rookFrom.index] = 0
            }
        }

        next.board[move.to.index] = Piece(side: piece.side, kind: move.promotion ?? piece.kind).code
        next.castling.subtract(Castling.lost(at: move.from).union(.lost(at: move.to)))
        // Only kept when a pawn stands ready to capture, so positions that play the same are equal.
        let pawnToCapture = Piece(side: piece.side.opponent, kind: .pawn)
        let capturable = piece.kind == .pawn && abs(move.to.rank - move.from.rank) == 2
            && [-1, 1].contains { move.to.offset($0, 0).map { next[$0] == pawnToCapture } ?? false }
        next.enPassant = capturable
            ? Square(file: move.from.file, rank: (move.from.rank + move.to.rank) / 2)
            : nil
        next.sideToMove = sideToMove.opponent
        return next
    }

    /// How the game has ended, or nil while it goes on. Repetition needs the game's history, so it is
    /// not covered here.
    public var outcome: Outcome? {
        if legalMoves().isEmpty { return isInCheck ? .checkmate(winner: sideToMove.opponent) : .stalemate }
        let others = Square.all.compactMap { self[$0]?.kind }.filter { $0 != .king }
        let bare = others.isEmpty || others == [.knight] || others == [.bishop]
        return bare ? .insufficientMaterial : nil
    }

    // MARK: Attacks

    private static let knightSteps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    private static let straightSteps = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    private static let diagonalSteps = [(1, 1), (1, -1), (-1, 1), (-1, -1)]
    private static let kingSteps = straightSteps + diagonalSteps

    private func isKingAttacked(_ side: Side) -> Bool {
        let code = Piece(side: side, kind: .king).code
        guard let king = Square.all.first(where: { board[$0.index] == code }) else { return false }
        return isAttacked(king, by: side.opponent)
    }

    private func isAttacked(_ square: Square, by attacker: Side) -> Bool {
        func holds(_ target: Square?, _ kind: PieceKind, _ other: PieceKind? = nil) -> Bool {
            guard let target, let piece = self[target], piece.side == attacker else { return false }
            return piece.kind == kind || piece.kind == other
        }
        let pawnRank = attacker == .white ? -1 : 1
        if holds(square.offset(-1, pawnRank), .pawn) || holds(square.offset(1, pawnRank), .pawn) { return true }
        if Self.knightSteps.contains(where: { holds(square.offset($0.0, $0.1), .knight) }) { return true }
        if Self.kingSteps.contains(where: { holds(square.offset($0.0, $0.1), .king) }) { return true }
        if Self.straightSteps.contains(where: { holds(firstPiece(from: square, step: $0), .rook, .queen) }) { return true }
        return Self.diagonalSteps.contains { holds(firstPiece(from: square, step: $0), .bishop, .queen) }
    }

    /// Whether the piece on `from` attacks `to`, or defends it when its own side stands there.
    func reaches(_ to: Square, from: Square) -> Bool {
        guard let piece = self[from], from != to else { return false }
        let files = to.file - from.file, ranks = to.rank - from.rank
        func slides(_ steps: [(Int, Int)]) -> Bool {
            steps.contains { step in
                var current = from.offset(step.0, step.1)
                while let square = current, square != to, board[square.index] == 0 {
                    current = square.offset(step.0, step.1)
                }
                return current == to
            }
        }
        return switch piece.kind {
        case .pawn: abs(files) == 1 && ranks == (piece.side == .white ? 1 : -1)
        case .knight: abs(files * ranks) == 2
        case .king: max(abs(files), abs(ranks)) == 1
        case .bishop: slides(Self.diagonalSteps)
        case .rook: slides(Self.straightSteps)
        case .queen: slides(Self.kingSteps)
        }
    }

    private func firstPiece(from square: Square, step: (Int, Int)) -> Square? {
        var current = square.offset(step.0, step.1)
        while let candidate = current, board[candidate.index] == 0 {
            current = candidate.offset(step.0, step.1)
        }
        return current
    }

    // MARK: Move generation

    private func pseudoLegalMoves() -> [Move] {
        var moves: [Move] = []
        for from in Square.all {
            guard let piece = self[from], piece.side == sideToMove else { continue }
            switch piece.kind {
            case .pawn: moves += pawnMoves(from: from)
            case .knight: moves += stepMoves(from: from, steps: Self.knightSteps)
            case .king: moves += stepMoves(from: from, steps: Self.kingSteps) + castlingMoves(from: from)
            case .bishop: moves += slideMoves(from: from, steps: Self.diagonalSteps)
            case .rook: moves += slideMoves(from: from, steps: Self.straightSteps)
            case .queen: moves += slideMoves(from: from, steps: Self.kingSteps)
            }
        }
        return moves
    }

    private func pawnMoves(from: Square) -> [Move] {
        let forward = sideToMove == .white ? 1 : -1
        let homeRank = sideToMove == .white ? 1 : 6
        var targets: [Square] = []

        if let one = from.offset(0, forward), self[one] == nil {
            targets.append(one)
            if from.rank == homeRank, let two = one.offset(0, forward), self[two] == nil {
                targets.append(two)
            }
        }
        for side in [-1, 1] {
            guard let target = from.offset(side, forward) else { continue }
            if self[target]?.side == sideToMove.opponent || target == enPassant {
                targets.append(target)
            }
        }

        return targets.flatMap { to -> [Move] in
            guard to.rank == 0 || to.rank == 7 else { return [Move(from: from, to: to)] }
            return [.queen, .rook, .bishop, .knight].map { Move(from: from, to: to, promotion: $0) }
        }
    }

    private func stepMoves(from: Square, steps: [(Int, Int)]) -> [Move] {
        steps.compactMap { step in
            guard let to = from.offset(step.0, step.1), self[to]?.side != sideToMove else { return nil }
            return Move(from: from, to: to)
        }
    }

    private func slideMoves(from: Square, steps: [(Int, Int)]) -> [Move] {
        var moves: [Move] = []
        for step in steps {
            var current = from.offset(step.0, step.1)
            while let to = current {
                if self[to]?.side != sideToMove { moves.append(Move(from: from, to: to)) }
                if self[to] != nil { break }
                current = to.offset(step.0, step.1)
            }
        }
        return moves
    }

    private func castlingMoves(from king: Square) -> [Move] {
        let white = sideToMove == .white
        // Each entry: the right needed, files that must be empty, files the king crosses.
        let options: [(Castling, [Int], [Int])] = [
            (white ? .whiteKingside : .blackKingside, [5, 6], [4, 5, 6]),
            (white ? .whiteQueenside : .blackQueenside, [1, 2, 3], [4, 3, 2]),
        ]
        return options.compactMap { right, emptyFiles, kingFiles in
            guard castling.contains(right),
                  let to = Square(file: kingFiles[2], rank: king.rank),
                  emptyFiles.allSatisfy({ Square(file: $0, rank: king.rank).map { self[$0] == nil } ?? false }),
                  kingFiles.allSatisfy({ Square(file: $0, rank: king.rank).map { !isAttacked($0, by: sideToMove.opponent) } ?? false })
            else { return nil }
            return Move(from: king, to: to)
        }
    }
}

public enum Outcome: Hashable, Sendable {
    case checkmate(winner: Side)
    case stalemate, insufficientMaterial
}

private struct Castling: OptionSet, Hashable, Sendable {
    let rawValue: Int

    static let whiteKingside = Castling(rawValue: 1)
    static let whiteQueenside = Castling(rawValue: 2)
    static let blackKingside = Castling(rawValue: 4)
    static let blackQueenside = Castling(rawValue: 8)

    init(rawValue: Int) { self.rawValue = rawValue }

    init(fen: Substring) {
        self = []
        if fen.contains("K") { insert(.whiteKingside) }
        if fen.contains("Q") { insert(.whiteQueenside) }
        if fen.contains("k") { insert(.blackKingside) }
        if fen.contains("q") { insert(.blackQueenside) }
    }

    /// Rights that end when a piece leaves or is captured on `square`.
    static func lost(at square: Square) -> Castling {
        switch square.index {
        case 4: [.whiteKingside, .whiteQueenside]
        case 7: .whiteKingside
        case 0: .whiteQueenside
        case 60: [.blackKingside, .blackQueenside]
        case 63: .blackKingside
        case 56: .blackQueenside
        default: []
        }
    }
}
