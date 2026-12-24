import Foundation
import Observation
import OpeningKit

/// One run through an opening against a scripted opponent.
///
/// The opponent follows `script` while the game stays on it, then picks replies at random,
/// weighted by how common they are. Sparring passes the branch to practise, review passes
/// the line down to the move that is due. A drill can start part way down the script: those
/// moves are already on the board and are not asked.
@MainActor
@Observable
final class DrillModel {
    enum Phase {
        case opponentToMove, yourMove, explaining, finished
    }

    /// Help on the move being asked, from least to most.
    enum Hint: Int, CaseIterable {
        case idea, piece, move
    }

    struct Question {
        let node: MoveNode
        let choices: [String]
        var picked: String?

        var answer: String? { node.quiz?.answer }
    }

    let opening: Opening
    /// The line the opponent follows. A finished spar's path, to replay the same line.
    let script: [MoveNode]
    /// How many moves of the script were already on the board when the drill began.
    let start: Int
    private let endsWithScript: Bool
    /// The moves whose answers count towards progress. Nil grades every move. Review grades only
    /// the moves that are due, so a slip on the run-up doesn't undo a move that is not up yet.
    private let graded: Set<String>?
    private let progress: ProgressStore
    /// The pause before the opponent replies, so the learner sees each move land.
    private let opponentDelay: Duration

    private(set) var path: [MoveNode] = []
    private(set) var phase = Phase.opponentToMove
    /// Wrong tries on the move being asked.
    private(set) var misses = 0
    /// The learner's moves played in this drill, how many of the graded ones needed a retry or a
    /// hint, and how many of all of them did.
    private(set) var movesPlayed = 0
    private(set) var missedMoves = 0
    private(set) var slippedMoves = 0
    /// Where in the path the first move that needed a retry or hint was played.
    private(set) var firstSlip: Int?
    /// The learner's moves that became learned during this drill.
    private(set) var newlyLearned = 0
    /// Reasons picked wrongly in this drill.
    private(set) var missedIdeas = 0
    /// Why the move just played is right, asked before the opponent replies.
    private(set) var question: Question?
    private(set) var hint: Hint?
    /// A hint was asked for while the opponent was replying; it applies once it's the learner's turn.
    private var hintWhenReady = false
    /// The learner's first wrong try on the move being asked.
    private var firstTry: String?
    /// Whether the learner's latest accepted move was right first time.
    private(set) var lastClean = false
    /// The answer, once the learner has used every hint or missed twice.
    var revealed: MoveNode? { hint == .move ? asked : nil }
    /// The learner's last try is in the opening, but review is following a different line.
    private(set) var offLine: Move?
    /// The learner's last wrong move, until they try again or move on.
    private(set) var wrongTry: Move?
    /// What is wrong with it, once the engine has looked.
    private(set) var critique: Critique?
    private var critic: Task<Void, Never>?
    /// Goes up on every change the learner should hear about, so the same message twice in a row
    /// is still announced.
    private(set) var updates = 0

    /// Nothing slipped, neither a move nor a reason.
    var isClean: Bool { slippedMoves == 0 && missedIdeas == 0 }

    /// The move that hints lead to.
    var asked: MoveNode? { phase == .yourMove ? scripted ?? options.first : nil }

    var position: Position { path.last?.position ?? .start }

    /// The learner's moves the script asks, after the moves already on the board.
    var scriptedMoves: Int { script.dropFirst(start).filter { $0.mover == opening.side }.count }

    /// The name of the line this drill follows, from its deepest named move.
    var lineName: String? { script.last(where: { $0.name != nil })?.name }

    private var options: [MoveNode] { path.last?.children ?? opening.roots }

    /// The moves accepted from the learner. While the game is on the script only the script's move
    /// counts: review has to reach the move that is due, and a replayed line should stay that line.
    /// Past the script, sparring takes any move in the opening.
    private var expected: [MoveNode] {
        if let scripted { [scripted] } else { options }
    }

    private var scripted: MoveNode? {
        guard path.count < script.count, zip(path, script).allSatisfy({ $0.id == $1.id }) else { return nil }
        return script[path.count]
    }

    init(
        opening: Opening,
        script: [MoveNode],
        startingAfter start: Int = 0,
        endsWithScript: Bool,
        gradesOnlyDue: Bool = false,
        progress: ProgressStore,
        opponentDelay: Duration = .milliseconds(550)
    ) {
        self.opening = opening
        self.script = script
        self.start = start
        self.endsWithScript = endsWithScript
        graded = gradesOnlyDue ? Set(script.dropFirst(start).filter(progress.isDue).map(\.id)) : nil
        self.progress = progress
        self.opponentDelay = opponentDelay
        path = Array(script.prefix(start))
        advance()
    }

    func attempt(_ move: Move) {
        guard phase == .yourMove else { return }
        clearTry()
        if let node = expected.first(where: { $0.move == move }) {
            // The idea still leaves the learner to find the move, so it is free.
            let clean = misses == 0 && (hint == nil || hint == .idea)
            let asksWhy = switch progress.ideaStatus(of: node) {
            case .due: true
            case .new: clean && hint == nil
            case .learned, nil: false
            }
            let counts = graded?.contains(node.id) ?? true
            if counts {
                let wasLearned = progress.isLearned(node)
                progress.record(node, correct: clean, tried: firstTry)
                if !wasLearned, progress.isLearned(node) { newlyLearned += 1 }
            }
            movesPlayed += 1
            lastClean = clean
            if !clean {
                slippedMoves += 1
                if firstSlip == nil { firstSlip = path.count }
            }
            if !clean, counts { missedMoves += 1 }
            play(node, thenAsk: asksWhy)
        } else if options.contains(where: { $0.move == move }) {
            // Not a mistake: the learner can't tell which branch is being reviewed.
            offLine = move
        } else {
            misses += 1
            if firstTry == nil { firstTry = position.san(for: move) }
            if misses >= 2 { reveal() }
            // After reveal, so the ✕ stays beside the answer and the status can name the move.
            wrongTry = move
            critic = Task { [weak self, position, book = options.map(\.move)] in
                let critique = await Coach.critique(of: move, insteadOf: book, in: position)
                guard !Task.isCancelled, let self, let critique else { return }
                self.critique = critique
                updates += 1
            }
        }
        updates += 1
    }

    private func clearTry() {
        critic?.cancel()
        critique = nil
        wrongTry = nil
        offLine = nil
    }

    /// One step more help: the idea, then the piece, then the move.
    func showHint() {
        if phase == .opponentToMove {
            hintWhenReady = true
            return
        }
        guard phase == .yourMove, let next = Hint(rawValue: (hint?.rawValue ?? -1) + 1) else { return }
        show(next)
    }

    func reveal() {
        guard phase == .yourMove, hint != .move else { return }
        show(.move)
    }

    private func show(_ next: Hint) {
        // The hint replaces the wrong try on the board.
        clearTry()
        hint = next
        updates += 1
    }

    func answer(_ choice: String) {
        guard let question, question.picked == nil else { return }
        self.question?.picked = choice
        let correct = choice == question.answer
        progress.recordIdea(question.node, correct: correct)
        if !correct { missedIdeas += 1 }
        updates += 1
    }

    /// Carries on once the reason has been picked.
    func resume() {
        guard question?.picked != nil else { return }
        question = nil
        advance()
        updates += 1
    }

    private func play(_ node: MoveNode, thenAsk asksWhy: Bool = false) {
        path.append(node)
        misses = 0
        hint = nil
        firstTry = nil
        clearTry()
        if asksWhy, let quiz = node.quiz {
            question = Question(node: node, choices: (quiz.wrong + [quiz.answer]).shuffled())
            phase = .explaining
        } else {
            advance()
        }
        updates += 1
    }

    private func advance() {
        if options.isEmpty || (endsWithScript && path.count >= script.count) {
            phase = .finished
        } else if position.sideToMove == opening.side {
            phase = .yourMove
            if hintWhenReady {
                hintWhenReady = false
                showHint()
            }
        } else {
            phase = .opponentToMove
            // Weak, so a drill the learner has left is not kept alive to play its reply.
            Task { [weak self, opponentDelay] in
                try? await Task.sleep(for: opponentDelay)
                guard let self, let reply = scripted ?? weightedReply() else { return }
                play(reply)
            }
        }
    }

    /// A reply at random, weighted by how common it is. Replies leading to moves the learner has
    /// never played go first, so rare branches get their turn instead of waiting on luck.
    private func weightedReply() -> MoveNode? {
        let fresh = options.filter { $0.decisions(for: opening.side).contains { progress.status(of: $0) == .new } }
        let pool = fresh.isEmpty ? options : fresh
        var roll = Int.random(in: 0..<max(pool.reduce(0) { $0 + $1.weight }, 1))
        return pool.first { option in
            roll -= option.weight
            return roll < 0
        }
    }
}
