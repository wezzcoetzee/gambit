/// Standard algebraic notation, the format opening content is written in.
extension Position {
    /// Finds the legal move written as `san`. Check and annotation marks are optional.
    public func move(san: String) -> Move? {
        let wanted = Self.bare(san)
        // Writing SAN is costly, and every SAN but castling names its target square, so that
        // rules out most moves first.
        let castling = wanted.hasPrefix("O-O")
        return legalMoves()
            .filter { castling || wanted.contains($0.to.name) }
            .first { Self.bare(self.san(for: $0)) == wanted }
    }

    /// Notation for a move from `legalMoves()`.
    public func san(for move: Move) -> String {
        guard let piece = self[move.from] else { return "" }
        let next = applying(move)
        let suffix = next.isInCheck ? (next.legalMoves().isEmpty ? "#" : "+") : ""

        if piece.kind == .king, abs(move.to.file - move.from.file) == 2 {
            return (move.to.file > move.from.file ? "O-O" : "O-O-O") + suffix
        }

        let captures = self[move.to] != nil || (piece.kind == .pawn && move.from.file != move.to.file)
        var text = ""
        if piece.kind == .pawn {
            if captures { text.append(move.from.fileLetter) }
        } else {
            text += piece.kind.rawValue.uppercased() + disambiguation(for: move, piece: piece)
        }
        if captures { text += "x" }
        text += move.to.name
        if let promotion = move.promotion { text += "=" + promotion.rawValue.uppercased() }
        return text + suffix
    }

    /// The file, rank or both needed to tell this move from another piece of the same kind.
    private func disambiguation(for move: Move, piece: Piece) -> String {
        let rivals = legalMoves()
            .filter { $0.to == move.to && $0.from != move.from && self[$0.from] == piece }
            .map(\.from)
        if rivals.isEmpty { return "" }
        if !rivals.contains(where: { $0.file == move.from.file }) { return String(move.from.fileLetter) }
        if !rivals.contains(where: { $0.rank == move.from.rank }) { return String(move.from.rank + 1) }
        return move.from.name
    }

    /// `san` without check and annotation marks, so "Bb5+" and "Bb5" read as the same move.
    public static func bare(_ san: String) -> String {
        san.filter { !"+#!?".contains($0) }
    }
}
