import OpeningKit
import SwiftUI

/// The opening as a tree you walk: every position lists the moves that follow and why.
/// It reopens where the learner left it.
struct OpeningView: View {
    let opening: Opening
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var path: [MoveNode] = []
    /// The learned column's width, growing with the text.
    @ScaledMetric(relativeTo: .footnote) private var learnedColumn: CGFloat = 52
    /// A legal move the learner played on the board that the opening does not cover.
    @State private var offBook: OffBook?
    /// Counts off-book tries, so the same wrong move twice still gets its haptic.
    @State private var offBookTries = 0

    private struct OffBook: Equatable {
        let move: Move
        let san: String
        /// Tells two tries of the same move apart.
        let attempt: Int
        var critique: Critique?
    }

    /// Where each opening was left in Learn: opening id to the id of the last move.
    private static let savedLinesKey = "learnLine"

    private var position: Position { path.last?.position ?? .start }
    private var options: [MoveNode] { options(after: path.count, in: path) }
    private var yourTurn: Bool { position.sideToMove == opening.side }
    private var atEnd: Bool { !path.isEmpty && options.isEmpty }
    private var note: MoveNote? {
        path.last.map { MoveNote(label: $0.mover == opening.side ? "You played" : "They played", ply: path.count - 1, node: $0, opening: opening.name) }
    }

    /// The moves that follow the first `plies` moves of `line`.
    private func options(after plies: Int, in line: [MoveNode]) -> [MoveNode] {
        plies == 0 ? opening.roots : line[plies - 1].children
    }

    /// Whether every one of the learner's moves on the current line is learned.
    private var lineLearned: Bool {
        progress.learned(in: path.filter { $0.mover == opening.side }) == path.filter { $0.mover == opening.side }.count
    }

    /// The deepest point on `line`, from `start` on, where the opening offers more than one move.
    private func lastFork(in line: [MoveNode], from start: Int = 0) -> Int? {
        (start..<line.count).last { options(after: $0, in: line).count > 1 }
    }

    var body: some View {
        let focusMoves = [path.last?.move].compactMap { $0 } + options.map(\.move)
        BoardScreen(scrollKey: (path.last?.id ?? "") + (offBook?.san ?? ""), focus: BoardView.focus(on: focusMoves, perspective: opening.side)) {
            BoardView(
                position: position,
                perspective: opening.side,
                lastMove: path.last?.move,
                wrong: offBook?.move,
                threat: offBook?.critique?.reply,
                ideas: offBook == nil ? path.last?.arrows ?? [] : [],
                book: options.map(\.move)
            ) { move in
                if let node = options.first(where: { $0.move == move }) {
                    go(to: path + [node])
                } else {
                    let san = position.san(for: move)
                    offBookTries += 1
                    offBook = OffBook(move: move, san: san, attempt: offBookTries)
                    AccessibilityNotification.Announcement("\(spokenMove(san)) is not in this opening.").post()
                }
            }
        } content: {
            MoveList(path: path) { go(to: Array(path.prefix($0))) }
            if let offBook {
                StatusView(status: Status(
                    icon: "questionmark.circle.fill",
                    title: "\(offBook.san) is not in this opening",
                    detail: offBook.critique?.text ?? "Play a dotted square or pick a move below.",
                    tone: .attention,
                    spokenTitle: "\(spokenMove(offBook.san)) is not in this opening"
                ))
            }
            if let note {
                note
            } else {
                Text(opening.summary).font(.panel)
                openingProgress
            }
            // Above the plan card, so the way on is in view without scrolling.
            if atEnd {
                VStack(alignment: .leading, spacing: 0) {
                    Text(lineLearned ? "End of the line. You've learned every move on it." : "End of the line. Spar it to learn these moves.")
                        .font(.panelSmall)
                        .foregroundStyle(Theme.dim)
                    if let fork = lastFork(in: path) { otherLines(at: fork) }
                }
            }
            if let plan = path.last?.plan { PlanCard(plan: plan) }
            if !options.isEmpty { branches }
        } actions: {
            // Short at accessibility sizes, so it shares a row with Next.
            Button(typeSize.isAccessibilitySize ? "Back" : "Back a move") { go(to: path.dropLast()) }
                .buttonStyle(BoxButtonStyle())
                .accessibilityLabel("Back a move")
                .disabled(path.isEmpty)
                .keyboardShortcut(.leftArrow, modifiers: [])
                .shortcutHelp("Back a move (←)")
            if let main = options.first {
                Button("Next: \(moveNumber(ply: path.count))\(main.san)") { go(to: path + [main]) }
                    .buttonStyle(BoxButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
                    .accessibilityLabel("Next: \(spokenMove(main.san))")
                    // Voice Control matches what's on screen as well as the spoken label.
                    .accessibilityInputLabels(["Next", "Next move", "Next \(moveNumber(ply: path.count))\(main.san)"])
                    .shortcutHelp("Next move (Return or →)")
            } else {
                // ⌘Return, not Return: pressing Return through a line shouldn't start a drill.
                spar("Spar this line")
                    .buttonStyle(BoxButtonStyle(primary: true))
                    .keyboardShortcut(.return, modifiers: .command)
                    .shortcutHelp("Spar this line (⌘Return)")
            }
        }
        .background {
            // → also follows the main line, like the Next button.
            Button("Next move") { if let main = options.first { go(to: path + [main]) } }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(options.isEmpty)
                .opacity(0)
                .focusable(false)
                .accessibilityHidden(true)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if atEnd {
                    NavigationLink("Play on") { GameHost(opening: opening, line: path) }
                        .accessibilityLabel("Play on from here against the engine")
                } else {
                    spar(sparLabel)
                        .keyboardShortcut(.return, modifiers: .command)
                        .accessibilityLabel("Spar from here")
                        .shortcutHelp("Spar from here (⌘Return)")
                }
            }
        }
        .sensoryFeedback(.warning, trigger: offBookTries)
        .environment(\.openingHue, opening.hue)
        .task(id: offBook?.attempt) {
            guard let tried = offBook, let critique = await Coach.critique(of: tried.move, insteadOf: options.map(\.move), in: position),
                  offBook == tried else { return }
            offBook?.critique = critique
            AccessibilityNotification.Announcement(critique.text).post()
        }
        .navigationTitle(opening.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear(perform: restore)
        .onChange(of: path, save)
    }

    /// Short on iPhone, so the title stays centred.
    private var sparLabel: String {
        #if os(iOS)
        sizeClass == .compact ? "Spar" : "Spar from here"
        #else
        "Spar from here"
        #endif
    }

    /// The whole opening's progress, on the start screen where the rows below only cover one move.
    private var openingProgress: some View {
        let moves = opening.decisions
        let learned = progress.learned(in: moves)
        let due = progress.due(in: moves)
        return VStack(alignment: .leading, spacing: 6) {
            Text("\(learned) of \(moves.count) moves learned" + (due > 0 ? " · \(due) due" : ""))
                .font(.panelSmall)
                .foregroundStyle(Theme.dim)
            ProgressBar(moves: moves, hue: opening.hue)
            HStack(spacing: 8) {
                Crowns(opening: opening)
                Text("Finish a line, then play on to win crowns.").foregroundStyle(Theme.dim)
            }
            .font(.panelSmall)
            if learned == 0 {
                // Walking moves here doesn't count; say so before the learner wonders why.
                Text("Tap a dotted square or Next to walk the moves. They count as learned once you play them in Spar.")
                    .font(.panelSmall)
                    .foregroundStyle(Theme.dim)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// A way back to the other moves at the last fork, from the end of a line.
    private func otherLines(at fork: Int) -> some View {
        let others = options(after: fork, in: path).count - 1
        let theirs = options(after: fork, in: path).first?.mover != opening.side
        let kind = theirs ? (others == 1 ? "reply" : "replies") : (others == 1 ? "move" : "moves")
        let after = fork == 0 ? "at the start" : "after \(moveNumber(ply: fork - 1))\(path[fork - 1].san)"
        return Button { go(to: path.prefix(fork)) } label: {
            HStack(spacing: 6) {
                Label {
                    Text("Other lines: \(others) more \(kind) \(after)")
                } icon: {
                    Image(systemName: "arrow.triangle.branch").foregroundStyle(Theme.dim)
                }
                // Marks the line as a link, like the rows on Home.
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.dim)
            }
            .font(.panel)
            .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverHighlight()
        .accessibilityLabel("Other lines: \(others) more \(kind) " + (fork == 0 ? "at the start" : "after \(spokenMove(path[fork - 1].san))"))
    }

    /// A drill from here, or of the whole line at its end.
    private func spar(_ title: String) -> some View {
        let line = path
        let start = atEnd ? 0 : path.count
        return NavigationLink(title) {
            DrillHost(mode: .spar, nextTitle: { followUp(after: $0).title }, onLeave: { run in
                // Learn picks up where the spar ended, so the line just played is on the board. A
                // spar left before any move keeps Learn where it was.
                guard run.movesPlayed > 0 else { return }
                path = run.path
                offBook = nil
            }) { previous in
                previous.map { followUp(after: $0).drill() } ?? drill(line, from: start)
            }
        }
    }

    /// What follows a finished spar, and its button's label. After a slip: the same moves again,
    /// from the learner's move before the first slip. After a clean run of a set line: a new line
    /// from its last fork. Otherwise the same start again, with fresh replies on a free run.
    private func followUp(after run: DrillModel) -> (title: String, drill: () -> DrillModel) {
        let scripted = run.script.count > run.start
        if let slip = run.firstSlip {
            return ("Retry line", { drill(run.path, from: max(run.start, slip - 2)) })
        }
        if scripted, let fork = lastFork(in: run.path, from: run.start) {
            return ("Another line", { drill(Array(run.path.prefix(fork)), from: fork) })
        }
        return (scripted ? "Again" : "New replies", { drill(run.script, from: run.start) })
    }

    private func drill(_ script: [MoveNode], from start: Int) -> DrillModel {
        DrillModel(opening: opening, script: script, startingAfter: start, endsWithScript: false, progress: progress)
    }

    /// Every move the learner makes in Learn comes through here, and is announced.
    private func go<Line: Collection<MoveNode>>(to line: Line) {
        path = Array(line)
        offBook = nil
        AccessibilityNotification.Announcement(note?.spoken ?? "Start position. \(opening.summary)").post()
    }

    /// Reopens where the learner left off. A line walked to its end with every move played reopens
    /// at its last fork instead, where there is still something to see.
    private func restore() {
        guard path.isEmpty,
              let id = UserDefaults.standard.dictionary(forKey: Self.savedLinesKey)?[opening.id] as? String,
              let line = opening.path(to: id) else { return }
        path = line
        let played = line.filter { $0.mover == opening.side }.allSatisfy { progress.status(of: $0) != .new }
        if atEnd, played { path = Array(line.prefix(lastFork(in: line) ?? 0)) }
    }

    private func save() {
        var saved = UserDefaults.standard.dictionary(forKey: Self.savedLinesKey) ?? [:]
        saved[opening.id] = path.last?.id
        UserDefaults.standard.set(saved, forKey: Self.savedLinesKey)
    }

    private var branches: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The count says how many rows to expect when some sit below the fold.
            let count = options.count > 1 ? " · \(options.count)" : ""
            SectionLabel((yourTurn ? "Your move" : "What \(opening.side.opponent.rawValue.capitalized) plays here") + count)
                .padding(.bottom, 4)
            // At accessibility sizes the name drops to its own line; the figures stay with the move.
            let stacked = typeSize.isAccessibilitySize
            ForEach(Array(options.enumerated()), id: \.element.id) { index, node in
                Button {
                    go(to: path + [node])
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(moveNumber(ply: path.count) + node.san).fontWeight(.semibold)
                            if !stacked, let name = node.name { Text(name).foregroundStyle(Theme.dim) }
                            Spacer(minLength: 8)
                            // A lone reply is always 100%, which says nothing.
                            if !yourTurn, options.count > 1 { Text("\(share(of: node))%").foregroundStyle(Theme.dim).monospacedDigit() }
                            // A lone first move would repeat the opening's progress line above.
                            if !(path.isEmpty && options.count == 1) { learnedLabel(below: node) }
                        }
                        if stacked, let name = node.name { Text(name).foregroundStyle(Theme.dim) }
                    }
                    .font(.panel)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
                .accessibilityLabel(spoken(node))
                .accessibilityHint("Plays this move")
                .accessibilityInputLabels([node.san, moveNumber(ply: path.count) + node.san] + (node.name.map { [$0] } ?? []))
                .hoverHighlight()
                // 1–9 pick a row from the keyboard.
                .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: []) : nil)
                .shortcutHelp(index < 9 ? "Press \(index + 1)" : "")
            }
        }
    }

    /// How often this reply is played, as a percentage of all replies listed here.
    private func share(of node: MoveNode) -> Int {
        node.weight * 100 / max(options.reduce(0) { $0 + $1.weight }, 1)
    }

    /// Progress on the learner's moves below `node`: due first, since that needs doing. A fixed
    /// column, even when empty, so the percentages beside it line up.
    private func learnedLabel(below node: MoveNode) -> some View {
        let moves = node.decisions(for: opening.side)
        let learned = progress.learned(in: moves)
        let due = progress.due(in: moves)
        return ZStack(alignment: .trailing) {
            Color.clear.frame(width: learnedColumn, height: 1)
            if due > 0 {
                Text("\(due) due").foregroundStyle(Theme.accent)
            } else if !moves.isEmpty, learned == moves.count {
                LearnedBadge(compact: true)
            } else if learned > 0 {
                Text("\(learned)/\(moves.count)").foregroundStyle(Theme.dim)
            }
        }
        .font(.panelSmall)
    }

    private func spoken(_ node: MoveNode) -> String {
        let moves = node.decisions(for: opening.side)
        var parts = [spokenMove(node.san)]
        if let name = node.name { parts.append(name) }
        if !yourTurn, options.count > 1 { parts.append("played \(share(of: node)) percent of the time") }
        if !moves.isEmpty { parts.append("\(progress.learned(in: moves)) of \(moves.count) of your moves learned") }
        let due = progress.due(in: moves)
        if due > 0 { parts.append("\(due) due") }
        return parts.joined(separator: ", ")
    }
}
