import Foundation
import Testing
@testable import OpeningKit

/// Counts the positions reachable in `depth` moves. Matching the published counts proves the
/// rules are right, including castling, en passant, promotion and pins.
private func perft(_ position: Position, _ depth: Int) -> Int {
    depth == 0 ? 1 : position.legalMoves().reduce(0) { $0 + perft(position.applying($1), depth - 1) }
}

@Test(arguments: [
    ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -", 3, 8_902),
    ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq -", 2, 2_039),
    ("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - -", 3, 2_812),
    ("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ -", 2, 1_486),
])
func moveGenerationMatchesPublishedCounts(fen: String, depth: Int, expected: Int) throws {
    #expect(perft(try #require(Position(fen: fen)), depth) == expected)
}

@Test func notationNamesTheKnightWhenTwoCanReachTheSquare() throws {
    let position = try #require(Position(fen: "rnbqkb1r/ppp2ppp/4pn2/3p4/2PP4/2N5/PP2PPPP/R1BQKBNR b KQkq -"))
    let move = try #require(position.move(san: "Nbd7"))
    #expect(move.from.name == "b8")
    #expect(position.move(san: "Nd7") == nil)
}

@Test func everyBundledLineIsLegalAndEndsOnTheLearnersMoveWithAPlan() throws {
    let openings = try Library.load()
    #expect(!openings.isEmpty)

    func leaves(_ node: MoveNode) -> [MoveNode] {
        node.children.isEmpty ? [node] : node.children.flatMap(leaves)
    }
    for opening in openings {
        for leaf in opening.roots.flatMap(leaves) {
            #expect(leaf.mover == opening.side, "\(leaf.id) ends on the opponent's move")
            #expect(leaf.plan != nil, "\(leaf.id) has no plan")
        }
    }
}

@Test func checkMarksDoNotMakeADifferentMove() throws {
    func opening(_ lines: String) throws -> Opening {
        try Opening(json: Data(#"{"id":"t","name":"T","level":"beginner","side":"white","summary":"","hue":0,"lines":[\#(lines)]}"#.utf8))
    }
    let mainLine = #"{"from":"","moves":[{"san":"e4","why":""},{"san":"f5","why":""},{"san":"Qh5+","why":""}]}"#

    let continued = try opening(mainLine + #",{"from":"e4 f5 Qh5","moves":[{"san":"g6","why":""}]}"#)
    #expect(continued.roots[0].children[0].children[0].children[0].id == "t:e4 f5 Qh5 g6")

    #expect(throws: ContentError.self) {
        try opening(mainLine + #",{"from":"e4 f5","moves":[{"san":"Qh5","why":""}]}"#)
    }
}

@Test func schedulerSpacesCorrectAnswersAndResetsOnAMiss() {
    let now = Date(timeIntervalSince1970: 0)
    let day = 86_400.0

    let first = Scheduler.grade(nil, correct: true, now: now)
    #expect(first == Card(streak: 1, due: now + day))

    #expect(Scheduler.grade(first, correct: true, now: now) == first)

    let second = Scheduler.grade(first, correct: true, now: now + day)
    #expect(second == Card(streak: 2, due: now + 4 * day))

    #expect(Scheduler.grade(second, correct: false, now: now + day) == Card(streak: 0, due: now + day))
}

@Test func gamesEndByMateStalemateAndBareKings() throws {
    func outcome(_ fen: String) throws -> Outcome? { try #require(Position(fen: fen)).outcome }
    #expect(try outcome("rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq -") == .checkmate(winner: .black))
    #expect(try outcome("7k/5Q2/6K1/8/8/8/8/8 b - -") == .stalemate)
    #expect(try outcome("8/8/4k3/8/8/3NK3/8/8 w - -") == .insufficientMaterial)
    #expect(Position.start.outcome == nil)
}

/// Positions reached by different move orders must be equal, or repetition would be missed.
@Test func aDoublePawnPushOnlyMattersWhenItCanBeCaptured() throws {
    func after(_ line: String) throws -> Position {
        try line.split(separator: " ").reduce(.start) { $0.applying(try #require($0.move(san: String($1)))) }
    }
    #expect(try after("e4 e5 Nf3") == after("Nf3 e5 e4"))
    #expect(try after("e4 a6 e5 d5").move(san: "exd6") != nil)
}

@Test func engineFindsMateAndPunishesABlunder() throws {
    let backRank = try #require(Position(fen: "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - -"))
    #expect(Engine.best(in: backRank, depth: 3).map { backRank.san(for: $0.move) } == "Rd8#")

    // Two Knights: Nxe5 gives a knight for a pawn, d3 holds everything.
    let line = "e4 e5 Nf3 Nc6 Bc4 Nf6".split(separator: " ")
    let position = try line.reduce(Position.start) { $0.applying(try #require($0.move(san: String($1)))) }
    let moves = try ["Nxe5", "d3"].map { try #require(position.move(san: $0)) }
    let results = Engine.assess(moves, in: position, depth: 3)
    #expect(results[0].reply.map { position.applying(moves[0]).san(for: $0) } == "Nxe5")
    #expect(results[0].score < results[1].score - 150)
}

@Test func hintsDoNotGiveTheMoveAway() throws {
    for node in try Library.load().flatMap(\.decisions) {
        #expect(!node.hint.contains(node.move.to.name) && !node.hint.contains(Position.bare(node.san)), "\(node.id): \(node.hint)")
    }
}

/// A wrong reason must really be wrong: the moved piece can't reach what it claims to attack or defend.
@Test func wrongReasonsAreFalse() throws {
    for node in try Library.load().flatMap(\.decisions) {
        guard let quiz = node.quiz else { continue }
        #expect(quiz.wrong.count == 2 && Set(quiz.wrong + [quiz.answer]).count == 3, "\(node.id)")
        for reason in quiz.wrong where reason.contains("attacks the") || reason.contains("defends the") {
            guard let square = reason.split(separator: " ").compactMap({ Square(String($0)) }).first else { continue }
            #expect(node.position[square] != nil, "\(node.id): nothing on \(square.name)")
            #expect(!node.position.reaches(square, from: node.move.to), "\(node.id): \(reason)")
        }
    }
}
