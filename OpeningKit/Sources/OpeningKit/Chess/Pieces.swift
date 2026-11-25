public enum Side: String, Codable, Sendable {
    case white, black

    public var opponent: Side { self == .white ? .black : .white }
}

public enum PieceKind: Character, Sendable {
    case pawn = "p", knight = "n", bishop = "b", rook = "r", queen = "q", king = "k"
}

public struct Piece: Hashable, Sendable {
    public let side: Side
    public let kind: PieceKind
}

public struct Square: Hashable, Sendable {
    /// 0 is the a-file, 7 is the h-file.
    public let file: Int
    /// 0 is the first rank, 7 is the eighth.
    public let rank: Int

    public init?(file: Int, rank: Int) {
        guard (0..<8).contains(file), (0..<8).contains(rank) else { return nil }
        self.file = file
        self.rank = rank
    }

    /// Algebraic name such as "e4".
    public init?(_ name: String) {
        let characters = Array(name)
        guard characters.count == 2,
              let file = Self.fileLetters.firstIndex(of: characters[0]),
              let rank = characters[1].wholeNumberValue
        else { return nil }
        self.init(file: file, rank: rank - 1)
    }

    public var name: String { "\(fileLetter)\(rank + 1)" }

    static let all = (0..<64).compactMap { Square(file: $0 % 8, rank: $0 / 8) }
    private static let fileLetters = Array("abcdefgh")

    var fileLetter: Character { Self.fileLetters[file] }
    var index: Int { rank * 8 + file }

    func offset(_ files: Int, _ ranks: Int) -> Square? {
        Square(file: file + files, rank: rank + ranks)
    }
}

public struct Move: Hashable, Sendable {
    public let from: Square
    public let to: Square
    public let promotion: PieceKind?

    init(from: Square, to: Square, promotion: PieceKind? = nil) {
        self.from = from
        self.to = to
        self.promotion = promotion
    }
}
