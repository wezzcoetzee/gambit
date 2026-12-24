import OpeningKit

/// A stretch of an opening between two forks, with how the learner's recent answers on it went.
struct WeakSpot: Identifiable {
    let opening: Opening
    /// The move that enters the line. Nil for the opening's first moves.
    let entry: MoveNode?
    let moves: [MoveNode]
    let right: Int
    let asked: Int
    /// The move missed most often. Nil when none was missed.
    let worst: MoveNode?

    /// Fewer answers than this say more about luck than about the line.
    private static let needed = 3

    var id: String { entry?.id ?? opening.id }
    var share: Double { Double(right) / Double(asked) }
    var percent: Int { Int((share * 100).rounded()) }

    @MainActor
    var title: String {
        guard let entry else { return opening.name }
        if let name = entry.name { return name }
        let parent = opening.path(to: entry.id)?.last { $0.name != nil }?.name
        return "\(parent ?? opening.name), \(opening.numbered(entry))"
    }

    /// Every line with enough recent answers, weakest first.
    @MainActor
    static func ranked(in openings: [Opening], progress: ProgressStore) -> [WeakSpot] {
        openings.flatMap { opening in
            lines(in: opening).compactMap { line in WeakSpot(opening: opening, entry: line.entry, moves: line.moves, progress: progress) }
        }
        .sorted { $0.share < $1.share }
    }

    @MainActor
    private init?(opening: Opening, entry: MoveNode?, moves: [MoveNode], progress: ProgressStore) {
        let results = moves.map { (node: $0, answers: progress.recentAnswers(on: $0)) }.filter { !$0.answers.isEmpty }
        let answers = results.flatMap(\.answers)
        guard answers.count >= Self.needed else { return nil }
        self.opening = opening
        self.entry = entry
        self.moves = moves
        right = answers.count { $0 }
        asked = answers.count
        worst = results
            .filter { $0.answers.contains(false) }
            .min { Self.share($0.answers) < Self.share($1.answers) }?
            .node
    }

    private static func share(_ answers: [Bool]) -> Double { Double(answers.count { $0 }) / Double(answers.count) }

    /// The learner's moves, split wherever the opening forks.
    private static func lines(in opening: Opening) -> [(entry: MoveNode?, moves: [MoveNode])] {
        var lines: [(entry: MoveNode?, moves: [MoveNode])] = []
        func walk(_ options: [MoveNode], entry: MoveNode?) {
            var options = options, moves = entry.map { $0.mover == opening.side ? [$0] : [] } ?? []
            while options.count == 1 {
                if options[0].mover == opening.side { moves.append(options[0]) }
                options = options[0].children
            }
            lines.append((entry, moves))
            for node in options { walk(node.children, entry: node) }
        }
        walk(opening.roots, entry: nil)
        return lines
    }
}

extension Opening {
    /// A move with its number, such as "4.d3".
    @MainActor
    func numbered(_ node: MoveNode) -> String {
        moveNumber(ply: (path(to: node.id)?.count ?? 1) - 1) + node.san
    }
}
