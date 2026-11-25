import Foundation
import Observation
import OpeningKit

/// Review cards for every move the learner has attempted, saved on the device.
@MainActor
@Observable
final class ProgressStore {
    enum Status {
        case new, due, learned
    }

    private static let storageKey = "cards"

    private var cards: [String: Card]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        cards = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode([String: Card].self, from: $0) } ?? [:]
    }

    func status(of node: MoveNode) -> Status {
        guard let card = cards[node.id] else { return .new }
        return card.due <= .now ? .due : .learned
    }

    func record(_ node: MoveNode, correct: Bool) {
        cards[node.id] = Scheduler.grade(cards[node.id], correct: correct, now: .now)
        defaults.set(try? JSONEncoder().encode(cards), forKey: Self.storageKey)
    }
}
