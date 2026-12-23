import Foundation
import OpeningKit
import Testing
@testable import Openings

@MainActor
struct PlayTests {
    private func store(_ name: String) throws -> ProgressStore {
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return ProgressStore(defaults: defaults)
    }

    private func italian() throws -> Opening { try #require(try Library.load().first { $0.id == "italian" }) }

    private func wait(until done: () -> Bool) async throws {
        for _ in 0..<1_500 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(done())
    }

    @Test func aStreakSurvivesTodayStillToComeAndBreaksOnAGap() throws {
        let progress = try store("OpeningsStreak")
        let move = try #require(italian().roots.first)
        let today = Date(timeIntervalSince1970: 1_790_000_000)
        func day(_ offset: Int) throws -> Date { try #require(Calendar.current.date(byAdding: .day, value: offset, to: today)) }

        for offset in [-4, -2, -1] { progress.record(move, correct: true, at: try day(offset)) }
        #expect(progress.streak(on: today) == 2)
        progress.record(move, correct: true, at: today)
        #expect(progress.streak(on: today) == 3)
        #expect(progress.streak(on: try day(2)) == 0)
    }

    @Test func coachNamesTheReplyThatPunishesABlunder() async throws {
        let line = try #require(italian().path(to: "italian:e4 e5 Nf3 Nc6 Bc4 Nf6"))
        let position = try #require(line.last?.position)
        let blunder = try #require(position.move(san: "Nxe5"))
        let critique = await Coach.critique(of: blunder, insteadOf: line.last?.children.map(\.move) ?? [], in: position)
        #expect(critique?.reply.map { position.applying(blunder).san(for: $0) } == "Nxe5")
        #expect(critique?.text.contains("Black answers Nxe5") == true)
    }

    /// The coach stops a blunder before the opponent replies, and taking it back restores the position.
    @Test func theCoachCatchesABlunderAndTakingItBackUndoesIt() async throws {
        let opening = try italian()
        let line = try #require(opening.path(to: "italian:e4 e5 Nf3 Nc6 Bc4 Nf6"))
        let game = GameModel(opening: opening, line: line, strength: .casual, progress: try store("OpeningsGame"))
        let before = game.position

        game.attempt(try #require(before.move(san: "Nxe5")))
        try await wait { !game.thinking }
        #expect(game.warning?.san == "Nxe5")
        #expect(game.plies.count == 1)

        game.takeBack()
        #expect(game.position == before)
        #expect(game.yourTurn)

        game.attempt(try #require(before.move(san: "d3")))
        try await wait { game.plies.count == 2 }
        #expect(game.yourTurn)
        game.stop()
    }

    @Test func rushEndsAfterThreeMissesAndMakesThemDue() async throws {
        let opening = try italian()
        let progress = try store("OpeningsRush")
        #expect(RushModel.pool(from: [opening], progress: progress).isEmpty)
        for node in opening.decisions.prefix(6) { progress.record(node, correct: true) }

        let rush = try #require(RushModel(pool: RushModel.pool(from: [opening], progress: progress), progress: progress))
        for _ in 0..<RushModel.lives {
            try await wait { rush.feedback == nil }
            let answers = rush.question.answers.map(\.move)
            rush.attempt(try #require(rush.question.position.legalMoves().first { !answers.contains($0) }))
        }
        try await wait { rush.isOver }
        #expect(rush.score == 0)
        #expect(rush.missed.count == 3)
        #expect(progress.count(.due, in: opening.decisions) == Set(rush.missed.map(\.id)).count)
    }
}
