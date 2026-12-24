import Foundation
import Observation
import OpeningKit

/// Review cards for every move and idea the learner has attempted, with how recent answers went,
/// their streak, wins and best Rush.
/// Saved on the device.
@MainActor
@Observable
final class ProgressStore {
    enum Status {
        case new, due, learned
    }

    private static let storageKey = "cards"
    private static let daysKey = "activeDays"
    private static let winsKey = "wins"
    private static let rushKey = "rushBest"
    private static let recentKey = "recentAnswers"
    private static let slipsKey = "slips"
    /// How many answers per move count towards accuracy. Few, so practice soon shows.
    private static let remembered = 8

    private var cards: [String: Card]
    /// Days with at least one move played, as "2026-12-23" in the learner's own calendar.
    private var activeDays: Set<String>
    /// Opening id to the engine strengths beaten from it.
    private var wins: [String: [String]]
    private(set) var rushBest: Int
    /// The latest answers for each move and idea, oldest first.
    private var recent: [String: [Bool]]
    /// The wrong move last played instead of each move.
    private var slips: [String: String]
    /// The time statuses are judged against. It moves forward when a card falls due, so views
    /// that show statuses redraw while the app stays open.
    private var now = Date.now
    @ObservationIgnored private var wake: Task<Void, Never>?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        cards = Self.load(from: defaults)
        activeDays = Set(defaults.stringArray(forKey: Self.daysKey) ?? [])
        wins = defaults.dictionary(forKey: Self.winsKey) as? [String: [String]] ?? [:]
        rushBest = defaults.integer(forKey: Self.rushKey)
        recent = defaults.data(forKey: Self.recentKey).flatMap { try? JSONDecoder().decode([String: [Bool]].self, from: $0) } ?? [:]
        slips = defaults.dictionary(forKey: Self.slipsKey) as? [String: String] ?? [:]
        refresh()
    }

    func status(of node: MoveNode) -> Status { status(node.id) }

    /// How well the learner knows why `node` is played. Nil when the opening doesn't ask.
    func ideaStatus(of node: MoveNode) -> Status? { node.quiz == nil ? nil : status(Self.idea(node)) }

    /// The move or the idea behind it is up for review.
    func isDue(_ node: MoveNode) -> Bool { status(of: node) == .due || ideaStatus(of: node) == .due }

    func due(in moves: [MoveNode]) -> Int { moves.filter(isDue).count }

    private func status(_ key: String) -> Status {
        guard let card = cards[key] else { return .new }
        return card.due <= now ? .due : .learned
    }

    private static func idea(_ node: MoveNode) -> String { "idea:\(node.id)" }

    func count(_ status: Status, in moves: [MoveNode]) -> Int {
        moves.filter { self.status(of: $0) == status }.count
    }

    /// Answered correctly at least once since the last miss. A learned move that falls due stays
    /// learned, so progress does not shrink overnight; it shows as due as well.
    func isLearned(_ node: MoveNode) -> Bool { (cards[node.id]?.streak ?? 0) > 0 }

    func learned(in moves: [MoveNode]) -> Int { moves.filter(isLearned).count }

    /// When a move the learner has played, or its idea, comes up for review next.
    func due(of node: MoveNode) -> Date? {
        [cards[node.id], node.quiz == nil ? nil : cards[Self.idea(node)]].compactMap { $0?.due }.min()
    }

    /// The latest answers on `node`, counting the move and its idea alike.
    func recentAnswers(on node: MoveNode) -> [Bool] {
        (recent[node.id] ?? []) + (node.quiz == nil ? [] : recent[Self.idea(node)] ?? [])
    }

    func ideaSlipped(on node: MoveNode) -> Bool { recent[Self.idea(node)]?.contains(false) ?? false }

    /// The wrong move last played instead of `node`, while that miss still counts.
    func slip(on node: MoveNode) -> String? {
        recent[node.id]?.contains(false) == true ? slips[node.id] : nil
    }

    /// True until the learner has played a move in Spar or Review.
    var isFresh: Bool { cards.isEmpty }

    /// When the next card that is not due yet falls due.
    var nextDue: Date? { cards.values.map(\.due).filter { $0 > now }.min() }

    /// The opening to learn next: one with moves never played, preferring one already under way.
    func suggestion(in openings: [Opening]) -> Opening? {
        let open = openings.filter { count(.new, in: $0.decisions) > 0 }
        return open.first { learned(in: $0.decisions) > 0 } ?? open.first
    }

    /// `tried` is the wrong move played first, when there was one.
    func record(_ node: MoveNode, correct: Bool, tried: String? = nil, at date: Date = .now) {
        if let tried {
            slips[node.id] = tried
            defaults.set(slips, forKey: Self.slipsKey)
        }
        record(node.id, correct: correct, at: date)
    }

    func recordIdea(_ node: MoveNode, correct: Bool, at date: Date = .now) {
        record(Self.idea(node), correct: correct, at: date)
    }

    private func record(_ key: String, correct: Bool, at date: Date) {
        cards[key] = Scheduler.grade(cards[key], correct: correct, now: date)
        recent[key] = ((recent[key] ?? []) + [correct]).suffix(Self.remembered)
        defaults.set(try? JSONEncoder().encode(recent), forKey: Self.recentKey)
        defaults.set(try? JSONEncoder().encode(cards), forKey: Self.storageKey)
        if activeDays.insert(Self.day(date)).inserted {
            defaults.set(activeDays.sorted(), forKey: Self.daysKey)
        }
        refresh()
    }

    /// Days played in a row up to today. Today still to come doesn't break it.
    func streak(on date: Date = .now) -> Int {
        var day = isActive(on: date) ? date : Self.previous(date)
        var length = 0
        while isActive(on: day) {
            length += 1
            day = Self.previous(day)
        }
        return length
    }

    func isActive(on date: Date) -> Bool { activeDays.contains(Self.day(date)) }

    func hasBeaten(_ strength: Engine.Strength, with opening: Opening) -> Bool {
        wins[opening.id]?.contains(strength.rawValue) ?? false
    }

    func recordWin(against strength: Engine.Strength, with opening: Opening) {
        guard !hasBeaten(strength, with: opening) else { return }
        wins[opening.id, default: []].append(strength.rawValue)
        defaults.set(wins, forKey: Self.winsKey)
    }

    func recordRush(_ score: Int) {
        guard score > rushBest else { return }
        rushBest = score
        defaults.set(score, forKey: Self.rushKey)
    }

    private static func day(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func previous(_ date: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: -1, to: date) ?? date.addingTimeInterval(-86_400)
    }

    /// Moves `now` to the present and sleeps until the next card falls due.
    private func refresh() {
        now = .now
        wake?.cancel()
        guard let next = nextDue else { return }
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(next.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    /// Saved cards that no longer decode are moved aside rather than dropped, so the next save
    /// cannot overwrite them and they can still be migrated by hand.
    private static func load(from defaults: UserDefaults) -> [String: Card] {
        guard let data = defaults.data(forKey: storageKey) else { return [:] }
        do {
            let cards = try JSONDecoder().decode([String: Card].self, from: data)
            // Ids used to keep check marks ("…Bb5+"). Strip them so cards saved then still match.
            return Dictionary(cards.map { (Position.bare($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        } catch {
            defaults.set(data, forKey: "\(storageKey).unreadable-\(Int(Date.now.timeIntervalSince1970))")
            defaults.removeObject(forKey: storageKey)
            return [:]
        }
    }
}

extension Date {
    /// "in 3 hours", "tomorrow". Formatted once per redraw, so it never ticks on its own.
    var fromNow: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: self, relativeTo: .now)
    }
}
