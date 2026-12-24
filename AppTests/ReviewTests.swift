import Foundation
import OpeningKit
import Testing
@testable import Openings

@MainActor
struct ReviewTests {
    /// Italian: after 1.e4 e5 2.Nf3 Nc6 3.Bc4 Nf6 the learner can play d3 or Ng5. Reviewing Ng5
    /// must not let d3 end the run, or the due move is never asked.
    @Test func reviewOnlyAcceptsTheLineThatIsDue() async throws {
        let italian = try #require(try Library.load().first { $0.id == "italian" })
        let due = try #require(italian.decisions.first { $0.san == "Ng5" })
        let line = try #require(italian.path(to: due.id))
        let sibling = try #require(line.dropLast().last?.children.first { $0.san == "d3" })

        let defaults = try #require(UserDefaults(suiteName: "OpeningsTests"))
        defaults.removePersistentDomain(forName: "OpeningsTests")
        let progress = ProgressStore(defaults: defaults)
        let drill = DrillModel(opening: italian, script: line, endsWithScript: true, progress: progress, opponentDelay: .zero)

        for node in line.dropLast() where node.mover == italian.side {
            try await yourMove(in: drill)
            drill.attempt(node.move)
        }
        try await yourMove(in: drill)

        drill.attempt(sibling.move)
        #expect(drill.phase == .yourMove)
        #expect(drill.offLine == sibling.move)
        #expect(drill.misses == 0)

        drill.attempt(due.move)
        drill.answer(try #require(due.quiz?.answer))
        drill.resume()
        #expect(drill.phase == .finished)
        #expect(drill.missedMoves == 0)
        #expect(progress.status(of: due) == .learned)
    }

    /// A wrong try followed by Show me is one missed move, not two.
    @Test func missesCountMovesNotTries() async throws {
        let italian = try #require(try Library.load().first { $0.id == "italian" })
        let first = try #require(italian.roots.first)
        let defaults = try #require(UserDefaults(suiteName: "OpeningsMisses"))
        defaults.removePersistentDomain(forName: "OpeningsMisses")
        let drill = DrillModel(opening: italian, script: [first], endsWithScript: true, progress: ProgressStore(defaults: defaults), opponentDelay: .zero)

        let wrong = try #require(Position.start.legalMoves().first { $0 != first.move })
        drill.attempt(wrong)
        drill.reveal()
        drill.attempt(first.move)
        #expect(drill.phase == .finished)
        #expect(drill.movesPlayed == 1)
        #expect(drill.missedMoves == 1)
    }

    /// Review's run-up move is asked but not graded: a slip on it leaves a learned move learned.
    @Test func reviewDoesNotGradeTheRunUp() async throws {
        let italian = try #require(try Library.load().first { $0.id == "italian" })
        let first = try #require(italian.roots.first)
        let defaults = try #require(UserDefaults(suiteName: "OpeningsRunUp"))
        defaults.removePersistentDomain(forName: "OpeningsRunUp")
        let progress = ProgressStore(defaults: defaults)
        progress.record(first, correct: true)
        let drill = DrillModel(opening: italian, script: [first], endsWithScript: true, gradesOnlyDue: true, progress: progress, opponentDelay: .zero)

        drill.reveal()
        drill.attempt(first.move)
        #expect(drill.missedMoves == 0)
        #expect(progress.isLearned(first))
    }

    /// A wrong reason is due at once, even though the move itself was right, and the opponent waits
    /// until it has been answered.
    @Test func aWrongReasonComesBackInReview() throws {
        let italian = try #require(try Library.load().first { $0.id == "italian" })
        let line = try #require(italian.path(to: "italian:e4 e5 Nf3"))
        let node = try #require(line.last)
        let defaults = try #require(UserDefaults(suiteName: "OpeningsReasons"))
        defaults.removePersistentDomain(forName: "OpeningsReasons")
        let progress = ProgressStore(defaults: defaults)
        func drill(gradesOnlyDue: Bool) -> DrillModel {
            DrillModel(opening: italian, script: line, startingAfter: 2, endsWithScript: true, gradesOnlyDue: gradesOnlyDue, progress: progress)
        }

        let first = drill(gradesOnlyDue: false)
        first.attempt(node.move)
        #expect(first.phase == .explaining)
        first.resume()
        #expect(first.phase == .explaining)
        first.answer(try #require(node.quiz?.wrong.first))
        first.resume()
        #expect(first.phase == .finished)
        #expect(first.missedMoves == 0)
        #expect(progress.status(of: node) == .learned)
        #expect(progress.isDue(node))

        let review = drill(gradesOnlyDue: true)
        review.attempt(node.move)
        review.answer(try #require(node.quiz?.answer))
        #expect(!progress.isDue(node))
    }

    /// The idea is free. Naming the piece is help, so the move counts as missed.
    @Test(arguments: [(1, 0), (2, 1), (3, 1)])
    func onlyHintsPastTheIdeaCountAsAMiss(hints: Int, missed: Int) throws {
        let italian = try #require(try Library.load().first { $0.id == "italian" })
        let first = try #require(italian.roots.first)
        let defaults = try #require(UserDefaults(suiteName: "OpeningsHints\(hints)"))
        defaults.removePersistentDomain(forName: "OpeningsHints\(hints)")
        let drill = DrillModel(opening: italian, script: [first], endsWithScript: true, progress: ProgressStore(defaults: defaults))
        for _ in 0..<hints { drill.showHint() }
        #expect((drill.revealed != nil) == (hints == 3))
        drill.attempt(first.move)
        #expect(drill.missedMoves == missed)
    }

    @Test func weakSpotsRankTheWorstLineFirstAndRecoverWithPractice() throws {
        let italian = try #require(try Library.load().first { $0.id == "italian" })
        let knights = try #require(italian.path(to: "italian:e4 e5 Nf3 Nc6 Bc4 Nf6 d3")?.last)
        let opener = try #require(italian.roots.first)
        let defaults = try #require(UserDefaults(suiteName: "OpeningsWeak"))
        defaults.removePersistentDomain(forName: "OpeningsWeak")
        let progress = ProgressStore(defaults: defaults)

        for _ in 0..<2 { progress.record(opener, correct: true) }
        progress.record(knights, correct: false, tried: "Nxe5")
        #expect(WeakSpot.ranked(in: [italian], progress: progress).isEmpty)

        progress.record(opener, correct: true)
        for _ in 0..<2 { progress.record(knights, correct: true) }
        let spots = WeakSpot.ranked(in: [italian], progress: ProgressStore(defaults: defaults))
        #expect(spots.map(\.percent) == [67, 100])
        #expect(spots.first?.worst == knights)
        #expect(spots.first?.title == "Two Knights, 4.d3")
        #expect(progress.slip(on: knights) == "Nxe5")

        for _ in 0..<8 { progress.record(knights, correct: true) }
        #expect(WeakSpot.ranked(in: [italian], progress: progress).allSatisfy { $0.percent == 100 })
        #expect(progress.slip(on: knights) == nil)
    }

    /// Waits for the scripted opponent to reply, giving the right reason when asked for one.
    private func yourMove(in drill: DrillModel) async throws {
        if let answer = drill.question?.answer {
            drill.answer(answer)
            drill.resume()
        }
        for _ in 0..<100 where drill.phase != .yourMove {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(drill.phase == .yourMove)
    }
}
