import OpeningKit
import XCTest

/// Walks the app with seeded progress and writes the App Store screenshots to $SHOTS_DIR, one
/// PNG per screen, named `<nn>-<screen>.png`. iPhone runs in portrait, iPad in landscape.
/// The board is played by tapping squares found through their accessibility labels.
@MainActor
final class StoreShots: XCTestCase {
    enum Seed { case mixed, oneDue }

    let out = ProcessInfo.processInfo.environment["SHOTS_DIR"] ?? NSTemporaryDirectory()
    var app = XCUIApplication()
    /// Board geometry, measured from the a1 and h8 squares.
    var origin = CGPoint.zero
    var step = CGVector.zero

    override func setUp() {
        continueAfterFailure = false
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
    }

    func test1Home() {
        launch(.mixed)
        shot("01-home")
    }

    func test2Learn() {
        launch(.mixed)
        open("Italian")
        play("e2e4 e7e5 g1f3 b8c6 f1c4")
        shot("02-learn")
    }

    func test3LearnBlack() {
        launch(.mixed)
        app.swipeUp(velocity: .fast)
        open("Caro-Kann Defence")
        play("e2e4")
        shot("03-learn-black")
    }

    func test4Spar() {
        launch(.mixed)
        open("Italian")
        button("Spar")
        wait(1.2)
        play("e2e4")
        wait(1.5)
        play("g1f3")
        wait(1.5)
        shot("04-spar")
    }

    func test5Review() {
        launch(.oneDue)
        button("Review")
        wait(1.2)
        play("e2e4")
        wait(1)
        shot("05-review")
    }

    func test6Coach() {
        launch(.mixed)
        open("Italian")
        play("e2e4 e7e5 g1f3 b8c6 f1c4 g8f6")
        button("Spar")
        wait(1.2)
        play("f3e5")
        wait(3)
        shot("06-coach")
    }

    func test7PlayOn() {
        launch(.mixed)
        open("Italian")
        play("e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 d2d3 f8c5 c2c3 d7d6 e1g1")
        button("Play on")
        shot("07-play-on")
        button("Casual")
        wait(3)
        play("f3e5")
        wait(4)
        shot("08-game")
    }

    func test8Rush() {
        launch(.mixed)
        button("Rush")
        wait(1)
        shot("09-rush")
    }

    func test9Hint() {
        launch(.mixed)
        open("Italian")
        play("e2e4 e7e5 g1f3 b8c6 f1c4 f8c5")
        button("Spar")
        wait(1.2)
        button("Hint")
        wait(0.6)
        shot("10-hint")
    }

    func test10Why() {
        launch(.mixed)
        open("Italian")
        play("e2e4 e7e5 g1f3 b8c6 f1c4 f8c5")
        button("Spar")
        wait(1.2)
        play("c2c3")
        wait(0.6)
        button("It prepares d4")
        shot("11-why")
    }

    func test11WeakSpots() {
        launch(.mixed)
        button("What to work on")
        wait(1)
        shot("12-weak-spots")
        button("Practise my weakest line")
        button("Hint")
    }

    // MARK: Helpers

    func launch(_ seed: Seed) {
        app.terminate()
        app = XCUIApplication()
        // Seeded progress, and every opening starts at the start position in Learn.
        app.launchArguments = [
            "-cards", plist(cards(seed)), "-recentAnswers", plist(answers(seed)),
            "-slips", "{\"italian:e4 e5 Nf3 Nc6 Bc4 Nf6 d3\"=Nxe5;}", "-learnLine", "{}", "-rushBest", "14",
            "-wins", "{italian=(casual,club);qgd=(casual,club,strong);london=(casual);}",
            "-activeDays", "(" + recentDays(5).joined(separator: ",") + ")",
        ]
        app.launch()
        wait(1)
    }

    func open(_ prefix: String) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        XCTAssert(row.waitForExistence(timeout: 20), "no row \(prefix)")
        row.tap()
        wait(1)
    }

    func button(_ prefix: String) {
        let match = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", prefix)).firstMatch
        XCTAssert(match.waitForExistence(timeout: 20), "no button \(prefix)")
        match.tap()
        wait(0.6)
        step = .zero
    }

    func measureBoard() {
        guard let a1 = square("a1"), let h8 = square("h8") else { return XCTFail("board not found") }
        origin = a1
        step = CGVector(dx: (h8.x - a1.x) / 7, dy: (h8.y - a1.y) / 7)
    }

    func square(_ name: String) -> CGPoint? {
        let element = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + ","))
            .firstMatch
        guard element.waitForExistence(timeout: 20) else { return nil }
        return CGPoint(x: element.frame.midX, y: element.frame.midY)
    }

    /// Plays "e2e4"-style moves by tapping the from square, then the to square.
    func play(_ moves: String) {
        if step == .zero { measureBoard() }
        for move in moves.split(separator: " ") {
            tap(String(move.prefix(2)))
            tap(String(move.dropFirst(2)))
            wait(0.4)
        }
    }

    func tap(_ name: String) {
        let file = CGFloat(name.unicodeScalars.first!.value - 97)
        let rank = CGFloat(Int(String(name.last!))! - 1)
        let point = CGPoint(x: origin.x + step.dx * file, y: origin.y + step.dy * rank)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
    }

    func shot(_ name: String) {
        wait(0.8)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? png.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
    }

    func wait(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    // MARK: Seed

    /// Progress that looks lived in: some moves learned, some due, some new, one opening finished.
    func cards(_ seed: Seed) -> [String: [String: Double]] {
        let openings = (try? Library.load()) ?? []
        let now = Date().timeIntervalSinceReferenceDate
        let day = 86_400.0
        var cards: [String: [String: Double]] = [:]
        func card(_ node: MoveNode, streak: Int, days: Double) {
            cards[node.id] = ["streak": Double(streak), "due": now + days * day]
            // Reasons already known, so only the hint and why shots stop to ask one.
            if node.quiz != nil, node.id != "italian:e4 e5 Nf3 Nc6 Bc4 Bc5 c3" {
                cards["idea:\(node.id)"] = ["streak": Double(streak), "due": now + max(days, 3) * day]
            }
        }
        for opening in openings {
            let moves = opening.decisions
            switch (seed, opening.id) {
            case (.mixed, "italian"):
                for (index, node) in moves.enumerated() {
                    if index < 7 { card(node, streak: 2, days: 3) } else if index < 10 { card(node, streak: 1, days: -1) }
                }
            case (.mixed, "london"):
                for (index, node) in moves.prefix(6).enumerated() { card(node, streak: 1, days: index == 5 ? -2 : 5) }
            case (.mixed, "qgd"):
                moves.forEach { card($0, streak: 4, days: 20) }
            case (.oneDue, "italian"):
                for (index, node) in moves.enumerated() where index < 6 { card(node, streak: 2, days: index == 0 ? -1 : 4) }
            default:
                break
            }
        }
        return cards
    }

    /// Recent answers that leave some lines weak and others solid.
    func answers(_ seed: Seed) -> [String: [Bool]] {
        guard seed == .mixed else { return [:] }
        return [
            "italian:e4": [true, true, true, true],
            "italian:e4 e5 Nf3 Nc6 Bc4 Nf6 d3": [false, true, false, false, true],
            "london:d4": [true, true, true],
            "london:d4 d5 Bf4": [true, true, false, true],
            "caro-kann:e4 c6": [true, true, true, true, true],
            "caro-kann:e4 c6 d4 d5": [true, true, true, false],
        ]
    }

    /// The last `count` days, today included, as the app stores them.
    func recentDays(_ count: Int) -> [String] {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return (0..<count).map { "\"" + format.string(from: Date(timeIntervalSinceNow: -86_400 * Double($0))) + "\"" }
    }

    /// An old-style plist data literal, which UserDefaults reads from the launch arguments.
    func plist(_ values: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: values)) ?? Data("{}".utf8)
        return "<" + data.map { String(format: "%02x", $0) }.joined() + ">"
    }
}
