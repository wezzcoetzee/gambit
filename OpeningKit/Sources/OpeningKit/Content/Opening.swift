import Foundation

public enum Level: String, Codable, CaseIterable, Sendable {
    case beginner, intermediate
}

/// Shown when a line ends: the setup you reached and what to do with it.
public struct Plan: Codable, Hashable, Sendable {
    public let title: String
    public let ideas: [String]
}

/// Asks why a move is played, once the learner has found it.
public struct Quiz: Codable, Hashable, Sendable {
    public let answer: String
    public let wrong: [String]
}

/// One move in an opening tree, with the position it leads to.
public struct MoveNode: Identifiable, Hashable, Sendable {
    /// Opening id plus the moves played so far without check or annotation marks, stable across
    /// content edits that keep the line.
    public let id: String
    public let move: Move
    public let san: String
    public let why: String
    /// Variation name, set on the move that enters it.
    public let name: String?
    /// Relative frequency among sibling replies.
    public let weight: Int
    public let trap: String?
    public let plan: Plan?
    /// The idea behind the move, worded so it doesn't give the move away.
    public let hint: String
    /// What the move does, drawn on the position after it. Each arrow runs from one of the mover's
    /// pieces to a square that piece attacks or defends.
    public let arrows: [Move]
    public let quiz: Quiz?
    /// The position after this move.
    public let position: Position
    public let children: [MoveNode]

    public var mover: Side { position.sideToMove.opponent }

    /// This move and every move below it played by `side`.
    public func decisions(for side: Side) -> [MoveNode] {
        (mover == side ? [self] : []) + children.flatMap { $0.decisions(for: side) }
    }

    fileprivate func path(to id: String) -> [MoveNode]? {
        if self.id == id { return [self] }
        for child in children {
            if let rest = child.path(to: id) { return [self] + rest }
        }
        return nil
    }
}

public struct Opening: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let level: Level
    /// The colour the learner plays.
    public let side: Side
    public let summary: String
    /// The opening's own colour, as a hue from 0 to 1. Its cards and board carry it.
    public let hue: Double
    /// The possible first moves.
    public let roots: [MoveNode]

    /// Every move the learner has to know.
    public var decisions: [MoveNode] { roots.flatMap { $0.decisions(for: side) } }

    /// The position the opening is known by: the one after its first named move.
    public var signature: Position {
        var node = roots.first
        while let current = node {
            if current.name != nil, current.mover == side { return current.position }
            node = current.children.first
        }
        return roots.first?.position ?? .start
    }

    /// The moves from the start position down to the node with `id`.
    public func path(to id: String) -> [MoveNode]? {
        roots.lazy.compactMap { $0.path(to: id) }.first
    }
}

extension Array where Element == MoveNode {
    /// A line written out, such as "1.e4 e5 2.Nf3". The line must start at move one.
    public var notation: String {
        enumerated()
            .map { ply, node in ply.isMultiple(of: 2) ? "\(ply / 2 + 1).\(node.san)" : node.san }
            .joined(separator: " ")
    }
}

public enum Library {
    /// Loads every bundled opening, in file name order.
    public static func load() throws -> [Opening] {
        let files = Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        return try files
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { try Opening(json: Data(contentsOf: $0)) }
    }
}

public enum ContentError: Error, CustomStringConvertible {
    case illegalMove(opening: String, line: String)
    case unknownPrefix(opening: String, prefix: String)
    case duplicateMove(opening: String, san: String, prefix: String)
    case nonPositiveWeight(opening: String, line: String)
    case wrongArrow(opening: String, line: String, arrow: String)

    public var description: String {
        switch self {
        case let .illegalMove(opening, line): "\(opening): illegal move at the end of \"\(line)\""
        case let .nonPositiveWeight(opening, line): "\(opening): weight must be above zero at the end of \"\(line)\""
        case let .wrongArrow(opening, line, arrow): "\(opening): nothing reaches along the arrow \(arrow) after \"\(line)\""
        case let .unknownPrefix(opening, prefix): "\(opening): no earlier line reaches \"\(prefix)\""
        case let .duplicateMove(opening, san, prefix): "\(opening): \(san) is defined twice after \"\(prefix)\""
        }
    }
}

// MARK: File format

/// An opening file is a flat list of lines. Each line continues from `from`, the moves of an
/// earlier line, so shared moves are written once and the lines merge into a tree.
private struct OpeningFile: Decodable {
    let id: String
    let name: String
    let level: Level
    let side: Side
    let summary: String
    let hue: Double
    let lines: [LineSpec]
}

private struct LineSpec: Decodable {
    let from: String
    let moves: [MoveSpec]
    let plan: Plan?
}

private struct MoveSpec: Decodable {
    let san: String
    let why: String
    var name: String?
    var weight: Int?
    var trap: String?
    var hint: String?
    /// Squares in pairs, such as "c3b4 c3d4".
    var arrows: String?
    var quiz: Quiz?
}

private final class Draft {
    let spec: MoveSpec
    /// The move as matched and used in ids, so "Bb5" and "Bb5+" are the same move.
    let key: String
    var plan: Plan?
    var children: [Draft] = []

    init(_ spec: MoveSpec) {
        self.spec = spec
        key = Position.bare(spec.san)
    }
}

extension Opening {
    static let defaultWeight = 10

    public init(json: Data) throws {
        let file = try JSONDecoder().decode(OpeningFile.self, from: json)
        let root = Draft(MoveSpec(san: "", why: ""))

        for line in file.lines {
            var cursor = root
            for san in line.from.split(separator: " ") {
                let key = Position.bare(String(san))
                guard let next = cursor.children.first(where: { $0.key == key }) else {
                    throw ContentError.unknownPrefix(opening: file.id, prefix: line.from)
                }
                cursor = next
            }
            for spec in line.moves {
                let next = Draft(spec)
                guard !cursor.children.contains(where: { $0.key == next.key }) else {
                    throw ContentError.duplicateMove(opening: file.id, san: spec.san, prefix: line.from)
                }
                cursor.children.append(next)
                cursor = next
            }
            cursor.plan = line.plan
        }

        func resolve(_ draft: Draft, after position: Position, trail: [String]) throws -> MoveNode {
            let trail = trail + [draft.key]
            guard let move = position.move(san: draft.spec.san) else {
                throw ContentError.illegalMove(opening: file.id, line: trail.joined(separator: " "))
            }
            // The opponent picks replies by weight, so a reply that can never be picked is a mistake.
            let weight = draft.spec.weight ?? Self.defaultWeight
            guard weight > 0 else {
                throw ContentError.nonPositiveWeight(opening: file.id, line: trail.joined(separator: " "))
            }
            let next = position.applying(move)
            let arrows = try (draft.spec.arrows ?? "").split(separator: " ").map { arrow in
                guard let from = Square(String(arrow.prefix(2))), let to = Square(String(arrow.dropFirst(2))),
                      next[from]?.side == next.sideToMove.opponent, next.reaches(to, from: from)
                else { throw ContentError.wrongArrow(opening: file.id, line: trail.joined(separator: " "), arrow: String(arrow)) }
                return Move(from: from, to: to)
            }
            let castles = draft.key.hasPrefix("O-O")
            let children = try draft.children.map { try resolve($0, after: next, trail: trail) }
            return MoveNode(
                id: "\(file.id):\(trail.joined(separator: " "))",
                move: move,
                san: draft.spec.san,
                why: draft.spec.why,
                name: draft.spec.name,
                weight: weight,
                trap: draft.spec.trap,
                plan: draft.plan,
                hint: draft.spec.hint ?? (castles ? "Your king is still in the middle of the board." : draft.spec.why),
                arrows: arrows,
                quiz: draft.spec.quiz,
                position: next,
                // The opponent's commonest reply comes first. The learner's moves keep the file's order,
                // which puts the recommended one first.
                children: next.sideToMove == file.side ? children : children.sorted { $0.weight > $1.weight }
            )
        }

        self.init(
            id: file.id,
            name: file.name,
            level: file.level,
            side: file.side,
            summary: file.summary,
            hue: file.hue,
            roots: try root.children.map { try resolve($0, after: .start, trail: []) }
        )
    }
}
