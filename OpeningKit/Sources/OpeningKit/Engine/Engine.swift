import Foundation

/// A small chess engine: good enough to punish a wrong opening move and to play the game on after
/// the book ends. Searches run on the calling thread and stop early when their task is cancelled.
public enum Engine {
    public enum Strength: String, Codable, CaseIterable, Sendable {
        case casual, club, strong
    }

    /// A score worth at least this much is a forced mate.
    public static let mate = 90_000

    /// What a move comes to once the opponent has answered it.
    public struct Assessment: Sendable {
        /// Hundredths of a pawn, for the side that made the move.
        public let score: Int
        /// The opponent's best answer. Nil when the move ends the game.
        public let reply: Move?
    }

    /// A move for the side to move, or nil when the game is over. `history` holds the game's earlier
    /// positions, so a side that is winning doesn't repeat them.
    public static func move(in position: Position, history: [Position] = [], strength: Strength) -> Move? {
        switch strength {
        case .strong:
            let search = Search(history: history, seconds: 1.2)
            return search.deepen(position, to: 20)?.move
        case .club:
            return varied(in: position, history: history, depth: 3, spread: 20)
        case .casual:
            return varied(in: position, history: history, depth: 1, spread: 70)
        }
    }

    /// The best move and its score for the side to move.
    public static func best(in position: Position, depth: Int = 4) -> (move: Move, score: Int)? {
        Search(history: [], seconds: 3).deepen(position, to: depth)
    }

    /// Judges `moves` against each other: all are searched to the same depth, so scores compare.
    public static func assess(_ moves: [Move], in position: Position, depth: Int = 4) -> [Assessment] {
        let search = Search(history: [], seconds: 6)
        return moves.map { move in
            let next = position.applying(move)
            switch next.outcome {
            case .checkmate: return Assessment(score: mate + depth, reply: nil)
            case .stalemate, .insufficientMaterial: return Assessment(score: 0, reply: nil)
            case nil:
                let answer = search.deepen(next, to: depth)
                return Assessment(score: -(answer?.score ?? 0), reply: answer?.move)
            }
        }
    }

    /// Picks among the good moves at random, the better ones more often. A wider `spread` lets
    /// weaker moves through.
    private static func varied(in position: Position, history: [Position], depth: Int, spread: Double) -> Move? {
        let search = Search(history: history, seconds: 3)
        let scored = search.scores(position, depth: depth)
        guard let top = scored.map(\.score).max() else { return nil }
        let weights = scored.map { exp(Double($0.score - top) / spread) }
        var roll = Double.random(in: 0..<weights.reduce(0, +))
        for (choice, weight) in zip(scored, weights) {
            roll -= weight
            if roll < 0 { return choice.move }
        }
        return scored.last?.move
    }
}

/// Alpha-beta search with a transposition table, killer moves and a capture search at the leaves.
private final class Search {
    private struct Entry {
        enum Bound { case exact, lower, upper }
        var position: Position
        var depth: Int
        var score: Int
        var bound: Bound
        var move: Move
    }

    private static let infinity = 1_000_000
    private static let maxPly = 64

    private var table: [Int: Entry] = [:]
    private var killers = [Move?](repeating: nil, count: maxPly)
    private let history: Set<Position>
    private let deadline: ContinuousClock.Instant
    private var nodes = 0
    private var stopped = false

    init(history: [Position], seconds: Double) {
        self.history = Set(history)
        deadline = .now + .seconds(seconds)
    }

    /// Searches one ply deeper at a time and returns the last depth that finished.
    func deepen(_ position: Position, to depth: Int) -> (move: Move, score: Int)? {
        var best: (move: Move, score: Int)?
        for depth in 1...depth {
            guard let found = root(position, depth: depth, first: best?.move), !stopped else { break }
            best = found
            if abs(found.score) >= Engine.mate { break }
        }
        return best ?? position.legalMoves().first.map { ($0, 0) }
    }

    /// Every legal move with its exact score.
    func scores(_ position: Position, depth: Int) -> [(move: Move, score: Int)] {
        position.legalMoves().map { move in
            (move, -negamax(position.applying(move), depth: depth, alpha: -Self.infinity, beta: Self.infinity, ply: 1))
        }
    }

    private func root(_ position: Position, depth: Int, first: Move?) -> (move: Move, score: Int)? {
        var best: (move: Move, score: Int)?
        var alpha = -Self.infinity
        for move in ordered(position.legalMoves(), in: position, first: first, ply: 0) {
            let score = -negamax(position.applying(move), depth: depth - 1, alpha: -Self.infinity, beta: -alpha, ply: 1)
            if stopped { return nil }
            if score > alpha {
                alpha = score
                best = (move, score)
            }
        }
        return best
    }

    private func negamax(_ position: Position, depth: Int, alpha: Int, beta: Int, ply: Int) -> Int {
        if shouldStop() { return 0 }
        if history.contains(position) { return 0 }
        let inCheck = position.isInCheck
        let depth = inCheck ? depth + 1 : depth
        if depth <= 0 || ply >= Self.maxPly { return quiet(position, alpha: alpha, beta: beta) }

        let key = position.hashValue
        let known = table[key].flatMap { $0.position == position ? $0 : nil }
        if let known, known.depth >= depth, abs(known.score) < Engine.mate {
            switch known.bound {
            case .exact: return known.score
            case .lower where known.score >= beta: return known.score
            case .upper where known.score <= alpha: return known.score
            default: break
            }
        }

        let moves = position.legalMoves()
        // A nearer mate scores higher, so the engine finishes the game.
        if moves.isEmpty { return inCheck ? -(Engine.mate + Self.maxPly - ply) : 0 }

        var low = alpha
        var best = -Self.infinity
        var bestMove = moves[0]
        for move in ordered(moves, in: position, first: known?.move, ply: ply) {
            let score = -negamax(position.applying(move), depth: depth - 1, alpha: -beta, beta: -low, ply: ply + 1)
            if stopped { return 0 }
            if score > best {
                best = score
                bestMove = move
            }
            low = max(low, score)
            if low >= beta {
                if position[move.to] == nil { killers[ply] = move }
                break
            }
        }
        let bound: Entry.Bound = best >= beta ? .lower : best > alpha ? .exact : .upper
        table[key] = Entry(position: position, depth: depth, score: best, bound: bound, move: bestMove)
        return best
    }

    /// Plays captures out, so a position is never judged in the middle of a trade.
    private func quiet(_ position: Position, alpha: Int, beta: Int) -> Int {
        if shouldStop() { return 0 }
        let standing = Evaluation.score(position)
        if standing >= beta { return standing }
        var low = max(alpha, standing)
        var best = standing
        for move in ordered(position.captures(), in: position, first: nil, ply: Self.maxPly) {
            let score = -quiet(position.applying(move), alpha: -beta, beta: -low)
            if stopped { return 0 }
            best = max(best, score)
            low = max(low, score)
            if low >= beta { break }
        }
        return best
    }

    /// The table's move, then captures (biggest victim, smallest attacker), then the killer.
    private func ordered(_ moves: [Move], in position: Position, first: Move?, ply: Int) -> [Move] {
        let killer = ply < Self.maxPly ? killers[ply] : nil
        return moves
            .map { move -> (move: Move, rank: Int) in
                if move == first { return (move, 100_000) }
                var rank = move.promotion.map(Evaluation.value) ?? 0
                if let victim = position[move.to], let attacker = position[move.from] {
                    rank += 10_000 + Evaluation.value(of: victim.kind) * 10 - Evaluation.value(of: attacker.kind)
                } else if move == killer {
                    rank += 5_000
                }
                return (move, rank)
            }
            .sorted { $0.rank > $1.rank }
            .map(\.move)
    }

    private func shouldStop() -> Bool {
        nodes += 1
        if !stopped, nodes.isMultiple(of: 512) { stopped = Task.isCancelled || ContinuousClock.now >= deadline }
        return stopped
    }
}
