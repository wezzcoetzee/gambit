import Foundation
import Observation
import OpeningKit

/// One run through an opening against a scripted opponent.
///
/// The opponent follows `script` while the game stays on it, then picks replies at random,
/// weighted by how common they are. Sparring passes the branch to practise, review passes
/// the line down to the move that is due.
@MainActor
@Observable
final class DrillModel {
    enum Phase {
        case opponentToMove, yourMove, finished
    }

    let opening: Opening
    private let script: [MoveNode]
    private let endsWithScript: Bool
    private let progress: ProgressStore

    private(set) var path: [MoveNode] = []
    private(set) var phase = Phase.opponentToMove
    /// Wrong tries on the move being asked.
    private(set) var misses = 0
    private(set) var totalMisses = 0
    /// The answer, once the learner asks for it or misses twice.
    private(set) var revealed: MoveNode?

    var position: Position { path.last?.position ?? .start }

    private var options: [MoveNode] { path.last?.children ?? opening.roots }

    private var scripted: MoveNode? {
        guard path.count < script.count, zip(path, script).allSatisfy({ $0.id == $1.id }) else { return nil }
        return script[path.count]
    }

    init(opening: Opening, script: [MoveNode], endsWithScript: Bool, progress: ProgressStore) {
        self.opening = opening
        self.script = script
        self.endsWithScript = endsWithScript
        self.progress = progress
        advance()
    }

    func attempt(_ move: Move) {
        guard phase == .yourMove else { return }
        guard let node = options.first(where: { $0.move == move }) else {
            miss()
            if misses >= 2 { revealed = scripted ?? options.first }
            return
        }
        progress.record(node, correct: misses == 0)
        play(node)
    }

    func reveal() {
        guard phase == .yourMove, revealed == nil else { return }
        miss()
        revealed = scripted ?? options.first
    }

    private func miss() {
        misses += 1
        totalMisses += 1
    }

    private func play(_ node: MoveNode) {
        path.append(node)
        misses = 0
        revealed = nil
        advance()
    }

    private func advance() {
        if options.isEmpty || (endsWithScript && path.count >= script.count) {
            phase = .finished
        } else if position.sideToMove == opening.side {
            phase = .yourMove
        } else {
            phase = .opponentToMove
            Task {
                try? await Task.sleep(for: .milliseconds(550))
                if let reply = scripted ?? weightedReply() { play(reply) }
            }
        }
    }

    private func weightedReply() -> MoveNode? {
        var roll = Int.random(in: 0..<max(options.reduce(0) { $0 + $1.weight }, 1))
        return options.first { option in
            roll -= option.weight
            return roll < 0
        }
    }
}
