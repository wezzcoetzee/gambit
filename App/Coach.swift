import OpeningKit

/// Why a move that isn't in the opening falls short, in a sentence.
struct Critique: Equatable, Sendable {
    let text: String
    /// The opponent's answer that shows the problem. Nil when the move is playable.
    let reply: Move?
}

enum Coach {
    /// Below this loss, in hundredths of a pawn, the engine can't tell a mistake from taste.
    private static let playable = 70

    /// Compares `move` with the opening's own moves. Nil when the search was cancelled.
    @concurrent
    static func critique(of move: Move, insteadOf book: [Move], in position: Position) async -> Critique? {
        let results = Engine.assess([move] + book, in: position)
        guard !Task.isCancelled, let played = results.first, let best = results.dropFirst().map(\.score).max() else { return nil }
        let loss = best - played.score
        guard loss >= playable, let reply = played.reply else {
            return Critique(text: "No quick punishment, but it isn't the move this opening is built on.", reply: nil)
        }
        let opponent = position.sideToMove.opponent.rawValue.capitalized
        let answer = "\(opponent) answers \(position.applying(move).san(for: reply))"
        if played.score <= -Engine.mate { return Critique(text: "\(answer) and mates by force.", reply: reply) }
        return Critique(text: "\(answer), and you are \(amount(loss)) worse off.", reply: reply)
    }

    static func amount(_ loss: Int) -> String {
        switch loss {
        case ..<170: "about a pawn"
        case ..<270: "about two pawns"
        case ..<430: "about a piece"
        case ..<750: "about a rook"
        default: "about a queen"
        }
    }
}
