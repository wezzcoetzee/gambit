import Foundation

/// Review state for one move the learner has to know.
public struct Card: Codable, Hashable, Sendable {
    /// How many spaced reviews in a row were answered correctly. Zero means it was just missed.
    public var streak: Int
    public var due: Date
}

public enum Scheduler {
    /// Days until the next review after each correct answer in a row.
    static let intervals = [1, 3, 7, 14, 30, 60]

    public static func grade(_ card: Card?, correct: Bool, now: Date) -> Card {
        guard correct else { return Card(streak: 0, due: now) }
        // Answering early proves nothing about memory, so it does not lengthen the interval.
        if let card, card.due > now { return card }

        let streak = min((card?.streak ?? 0) + 1, intervals.count)
        let days = intervals[streak - 1]
        return Card(streak: streak, due: now.addingTimeInterval(Double(days) * 86_400))
    }
}
