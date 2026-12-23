public enum Side: String, Codable, Sendable {
    case white, black

    public var opponent: Side { self == .white ? .black : .white }
}

public enum PieceKind: Character, Sendable {
    case pawn = "p", knight = "n", bishop = "b", rook = "r", queen = "q", king = "k"

    var code: UInt8 {
        switch self {
        case .pawn: 1
        case .knight: 2
        case .bishop: 3
        case .rook: 4
        case .queen: 5
        case .king: 6
        }
    }

    init?(code: UInt8) {
        switch code {
        case 1: self = .pawn
        case 2: self = .knight
        case 3: self = .bishop
        case 4: self = .rook
        case 5: self = .queen
        case 6: self = .king
        default: return nil
        }
    }
}

public struct Piece: Hashable, Sendable {
    public let side: Side
    public let kind: PieceKind

    public init(side: Side, kind: PieceKind) {
        self.side = side
        self.kind = kind
    }

    /// The piece in one byte: 1 to 6 for the kind, plus 8 for Black. Zero is an empty square.
    var code: UInt8 { kind.code | (side == .black ? 8 : 0) }

    init?(code: UInt8) {
        guard let kind = PieceKind(code: code & 7) else { return nil }
        self.init(side: code & 8 == 0 ? .white : .black, kind: kind)
    }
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

    public static let all = (0..<64).compactMap { Square(file: $0 % 8, rank: $0 / 8) }
    private static let fileLetters = Array("abcdefgh")

    var fileLetter: Character { Self.fileLetters[file] }
    /// 0 is a1, 7 is h1, 63 is h8.
    public var index: Int { rank * 8 + file }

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
