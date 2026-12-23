import Foundation
import Observation
import OpeningKit

/// The game after the opening: the learner plays on from the end of a line against the engine.
@MainActor
@Observable
final class GameModel {
    struct Ply: Identifiable {
        let id: Int
        let move: Move
        let san: String
        let position: Position
    }

    enum Result: Equatable {
        case won, lost, resigned
        case drawn(String)
    }

    /// A blunder the coach caught before the opponent could use it.
    struct Warning: Equatable {
        let san: String
        let critique: Critique
    }

    let opening: Opening
    let line: [MoveNode]
    let strength: Engine.Strength
    private let progress: ProgressStore

    private(set) var plies: [Ply] = []
    private(set) var thinking = false
    private(set) var result: Result?
    private(set) var warning: Warning?
    private(set) var hint: Move?
    /// The engine's view of the game for the learner, in hundredths of a pawn.
    private(set) var balance = 0
    private var work: Task<Void, Never>?

    /// The learner loses at least this much before the coach steps in.
    nonisolated private static let blunder = 170

    var position: Position { plies.last?.position ?? start }
    var lastMove: Move? { plies.last?.move ?? line.last?.move }
    var yourTurn: Bool { result == nil && !thinking && warning == nil && position.sideToMove == opening.side }
    /// Strong plays without a safety net.
    var isCoached: Bool { strength != .strong }
    var canTakeBack: Bool { result != .won && !thinking && plies.contains { $0.position.sideToMove != opening.side } }

    private var start: Position { line.last?.position ?? .start }
    private var history: [Position] { [.start] + line.map(\.position) + plies.map(\.position) }

    init(opening: Opening, line: [MoveNode], strength: Engine.Strength, progress: ProgressStore) {
        self.opening = opening
        self.line = line
        self.strength = strength
        self.progress = progress
        if position.sideToMove != opening.side { reply() }
    }

    func attempt(_ move: Move) {
        guard yourTurn else { return }
        hint = nil
        let before = position
        play(move)
        guard result == nil else { return }
        guard isCoached else { return reply() }
        thinking = true
        work = Task { [weak self] in
            let critique = await Self.blunder(move, in: before)
            guard !Task.isCancelled, let self else { return }
            thinking = false
            if let critique {
                warning = Warning(san: before.san(for: move), critique: critique)
            } else {
                reply()
            }
        }
    }

    func playAnyway() {
        guard warning != nil else { return }
        warning = nil
        reply()
    }

    /// Back to the learner's last decision.
    func takeBack() {
        guard canTakeBack else { return }
        work?.cancel()
        warning = nil
        hint = nil
        result = nil
        while let last = plies.popLast(), last.position.sideToMove == opening.side {}
    }

    func showHint() {
        guard yourTurn, hint == nil else { return }
        work = Task { [weak self, position] in
            let best = await Self.best(in: position)
            guard !Task.isCancelled, let self, self.position == position else { return }
            hint = best?.move
        }
    }

    func resign() {
        guard result == nil else { return }
        stop()
        warning = nil
        result = .resigned
    }

    /// Ends any search still running, when the learner leaves.
    func stop() {
        work?.cancel()
        thinking = false
    }

    private func reply() {
        thinking = true
        work = Task { [weak self, position, history, strength] in
            // The search is often instant. A pause lets the learner see their own move land.
            async let pause: ()? = try? Task.sleep(for: .milliseconds(500))
            let answer = await Self.move(in: position, history: history, strength: strength)
            _ = await pause
            guard !Task.isCancelled, let self, let answer else { return }
            thinking = false
            play(answer)
            guard result == nil else { return }
            let now = self.position
            let best = await Self.best(in: now)
            guard !Task.isCancelled, self.position == now, let best else { return }
            balance = best.score
        }
    }

    private func play(_ move: Move) {
        let san = position.san(for: move)
        plies.append(Ply(id: plies.count, move: move, san: san, position: position.applying(move)))
        result = ending()
        if result == .won { progress.recordWin(against: strength, with: opening) }
    }

    private func ending() -> Result? {
        switch position.outcome {
        case .checkmate(let winner): return winner == opening.side ? .won : .lost
        case .stalemate: return .drawn("Stalemate")
        case .insufficientMaterial: return .drawn("Not enough pieces left to mate")
        case nil: break
        }
        if history.filter({ $0 == position }).count >= 3 { return .drawn("The same position came up three times") }
        if quietPlies >= 100 { return .drawn("Fifty moves without a capture or pawn move") }
        return nil
    }

    /// Moves by either side since the last capture or pawn move.
    private var quietPlies: Int {
        let positions = [start] + plies.map(\.position)
        var count = 0
        for (before, ply) in zip(positions, plies).reversed() {
            if before[ply.move.from]?.kind == .pawn || before[ply.move.to] != nil { break }
            count += 1
        }
        return count
    }

    @concurrent
    private static func move(in position: Position, history: [Position], strength: Engine.Strength) async -> Move? {
        Engine.move(in: position, history: history, strength: strength)
    }

    @concurrent
    private static func best(in position: Position) async -> (move: Move, score: Int)? {
        Engine.best(in: position)
    }

    @concurrent
    private static func blunder(_ move: Move, in position: Position) async -> Critique? {
        guard let best = Engine.best(in: position), best.move != move else { return nil }
        let results = Engine.assess([move, best.move], in: position)
        guard results[1].score - results[0].score >= blunder, results[0].score < 600 else { return nil }
        return await Coach.critique(of: move, insteadOf: [best.move], in: position)
    }
}
