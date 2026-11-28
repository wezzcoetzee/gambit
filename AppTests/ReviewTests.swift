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

    /// Waits for the scripted opponent to reply.
    private func yourMove(in drill: DrillModel) async throws {
        for _ in 0..<100 where drill.phase != .yourMove {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(drill.phase == .yourMove)
    }
}
