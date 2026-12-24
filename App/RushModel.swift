import Foundation
import Observation
import OpeningKit

/// Rush: as many positions as you can from the openings you know, before the clock or three
/// misses end it.
@MainActor
@Observable
final class RushModel {
    struct Question: Identifiable {
        let opening: Opening
        /// The moves that led here. The last one is the opponent's, or there are none.
        let line: [MoveNode]
        let answers: [MoveNode]

        var id: String { line.last?.id ?? opening.id }
        var position: Position { line.last?.position ?? .start }
    }

    enum Feedback: Equatable {
        case right, wrong(Move)
    }

    static let seconds = 90.0
    static let lives = 3
    /// Fewer positions than this and the same ones would keep coming round.
    static let needed = 6

    let deadline: Date
    private(set) var question: Question
    private(set) var score = 0
    private(set) var lives = RushModel.lives
    private(set) var feedback: Feedback?
    private(set) var isOver = false
    private(set) var isBest = false
    /// The positions missed, to look at afterwards.
    private(set) var missed: [Question] = []

    private let pool: [Question]
    private var queue: [Question]
    private let progress: ProgressStore
    private var clock: Task<Void, Never>?

    /// Every position in `openings` where the learner has played the answer before.
    static func pool(from openings: [Opening], progress: ProgressStore) -> [Question] {
        var found: [Question] = []
        func visit(_ options: [MoveNode], after line: [MoveNode], in opening: Opening) {
            if options.first?.mover == opening.side, options.contains(where: { progress.status(of: $0) != .new }) {
                found.append(Question(opening: opening, line: line, answers: options))
            }
            for node in options { visit(node.children, after: line + [node], in: opening) }
        }
        for opening in openings { visit(opening.roots, after: [], in: opening) }
        return found
    }

    init?(pool: [Question], progress: ProgressStore, seconds: Double = RushModel.seconds) {
        var queue = pool.shuffled()
        guard let first = queue.popLast() else { return nil }
        self.pool = pool
        self.queue = queue
        self.progress = progress
        question = first
        deadline = .now.addingTimeInterval(seconds)
        clock = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.finish() }
        }
    }

    func attempt(_ move: Move) {
        guard !isOver, feedback == nil else { return }
        if let answer = question.answers.first(where: { $0.move == move }) {
            progress.record(answer, correct: true)
            score += 1
            feedback = .right
            next(after: .milliseconds(350))
        } else {
            // The move the learner has played before is the one that slipped.
            let known = question.answers.first { progress.status(of: $0) != .new }
            if let known { progress.record(known, correct: false, tried: question.position.san(for: move)) }
            lives -= 1
            missed.append(question)
            feedback = .wrong(move)
            next(after: .milliseconds(1_500))
        }
    }

    func stop() { clock?.cancel() }

    private func next(after pause: Duration) {
        Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard let self, !isOver else { return }
            guard lives > 0 else { return finish() }
            if queue.isEmpty { queue = pool.filter { $0.id != question.id }.shuffled() }
            question = queue.popLast() ?? question
            feedback = nil
        }
    }

    func finish() {
        guard !isOver else { return }
        stop()
        isOver = true
        isBest = score > progress.rushBest
        progress.recordRush(score)
    }
}
