import OpeningKit
import SwiftUI

enum DrillMode {
    case spar, review
}

/// Runs drills back to back. `next` gets the drill just finished (nil for the first) and returns
/// the next one, or nil when there are none left.
struct DrillHost: View {
    let mode: DrillMode
    /// How many reviews are left, shown above the moves.
    var remaining: Int?
    /// An opening to keep learning, offered once there is nothing left.
    var suggestion: Opening?
    /// The finish button's label for a finished drill, when the caller decides what follows.
    var nextTitle: ((DrillModel) -> String)?
    /// Called with the drill on screen when the learner leaves.
    var onLeave: ((DrillModel) -> Void)?
    let next: (DrillModel?) -> DrillModel?

    @State private var model: DrillModel?
    @State private var started = false
    /// The learner's moves across every drill so far, and how many were right first time.
    @State private var played = 0
    @State private var clean = 0
    /// The last review's result, carried into the next drill when it moved on by itself.
    @State private var carried: String?
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router: Router?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // The backdrop is always present so onAppear fires before the first drill exists.
        ZStack {
            Color.black.ignoresSafeArea()
            if let model {
                DrillView(model: model, mode: mode, remaining: remaining, carried: carried, nextTitle: nextTitle?(model)) { advance(from: model) }
                    // A fresh view per drill, so each one starts at the top and announces its first move.
                    .id(ObjectIdentifier(model))
                    .environment(\.openingHue, model.opening.hue)
            } else if started {
                caughtUpView
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            model = next(nil)
        }
        .onDisappear { if let model { onLeave?(model) } }
        .onChange(of: model == nil) { _, done in
            if done { AccessibilityNotification.Announcement("All caught up. " + caughtUp).post() }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func advance(from finished: DrillModel) {
        // A double tap or a tap as the drill moves on by itself must not skip a drill.
        guard finished === model else { return }
        played += finished.movesPlayed
        clean += finished.movesPlayed - finished.missedMoves
        carried = nil
        if mode == .review, finished.missedMoves == 0, finished.missedIdeas == 0, let node = finished.script.last {
            carried = node.san + (progress.due(of: node).map { " · back \($0.fromNow)" } ?? "")
        }
        model = next(finished)
    }

    private var caughtUpView: some View {
        ContentUnavailableView {
            Label {
                Text("All caught up")
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
            }
        } description: {
            Text(caughtUp)
        } actions: {
            VStack(spacing: 10) {
                if let suggestion, let router {
                    // Replaces this finished review, so Back goes Home.
                    Button("Keep learning: \(suggestion.name)") { router.path = [.opening(id: suggestion.id)] }
                        .buttonStyle(BoxButtonStyle(primary: true))
                        .keyboardShortcut(.defaultAction)
                    Button("Done") { dismiss() }
                        .buttonStyle(BoxButtonStyle())
                } else {
                    Button("Done") { dismiss() }
                        .buttonStyle(BoxButtonStyle(primary: true))
                        .keyboardShortcut(.defaultAction)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: 360)
        }
        .frame(maxWidth: 420)
    }

    private var caughtUp: String {
        let next = progress.nextDue.map(\.fromNow)
        guard played > 0 else { return next.map { "The next review is due \($0)." } ?? "Nothing is due." }
        let result = "You played \(played == 1 ? "1 move" : "\(played) moves"), \(clean) right first time."
        return result + (next.map { " Your other moves come due \($0)." } ?? "")
    }

    private var title: String {
        let kind = mode == .spar ? "Spar" : "Review"
        guard let name = model?.opening.name else { return kind }
        return "\(kind) · \(name)"
    }
}

struct DrillView: View {
    let model: DrillModel
    let mode: DrillMode
    var remaining: Int?
    /// The previous review's result, when this drill followed it without a tap.
    var carried: String?
    var nextTitle: String?
    let onNext: () -> Void
    @Environment(ProgressStore.self) private var progress
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    /// How much of the line VoiceOver has heard about, so each announcement says only what's new.
    @State private var heard = 0
    /// Hint sits where the last drill's Next was, so it ignores taps for a moment at first.
    @State private var armed = false

    private var opponent: String { model.opening.side.opponent.rawValue.capitalized }

    /// A clean review with more to come moves on by itself, while the app is in front. Any slip,
    /// the last review, and anyone who needs longer to read or reach the screen get the finish
    /// card and a button.
    private var autoAdvances: Bool {
        let paced = voiceOver || switchControl || typeSize.isAccessibilitySize
        return mode == .review && model.phase == .finished && model.isClean && (remaining ?? 0) > 0
            && !paced && scenePhase == .active
    }

    var body: some View {
        BoardScreen(scrollKey: "\(model.path.count)-\(model.updates)", focus: BoardView.focus(on: [model.path.last?.move].compactMap { $0 }, perspective: model.opening.side)) {
            BoardView(
                position: model.position,
                perspective: model.opening.side,
                lastMove: model.path.last?.move,
                answer: model.revealed?.move,
                wrong: model.wrongTry,
                threat: model.critique?.reply,
                ideas: model.question?.picked == nil ? [] : model.question?.node.arrows ?? [],
                hints: hintSquares,
                onMove: model.phase == .yourMove ? { model.attempt($0) } : nil
            )
        } content: {
            contextRow
            if let carried, model.movesPlayed == 0 {
                Label(carried, systemImage: "checkmark.circle.fill")
                    .font(.panelSmall)
                    .foregroundStyle(Theme.good)
            }
            if model.phase == .finished {
                finishCard
            } else {
                if let hint = model.hint { HintSteps(current: hint) }
                StatusView(status: status)
            }
            if let question = model.question { WhyChoices(question: question, onPick: model.answer) }
            // Up to two moves would only repeat the notes below.
            if model.path.count > 2 { MoveList(path: model.path) }
            // The notes give the reason, so they wait until it has been picked.
            if model.question == nil || model.question?.picked != nil {
                // Newest first, so the reply just played sits under the status.
                ForEach(Array(model.path.enumerated().suffix(2).reversed()), id: \.element.id) { ply, node in
                    MoveNote(label: node.mover == model.opening.side ? "You played" : "They played", ply: ply, node: node, opening: model.opening.name)
                }
            }
            if mode == .spar, model.phase == .finished, let plan = model.path.last?.plan { PlanCard(plan: plan) }
        } actions: {
            if model.phase == .finished {
                if mode == .spar {
                    NavigationLink("Play on") { GameHost(opening: model.opening, line: model.path) }
                        .buttonStyle(BoxButtonStyle())
                        .accessibilityLabel("Play on from here against the engine")
                }
                Button(nextLabel, action: onNext)
                    .buttonStyle(BoxButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
                    .shortcutHelp("\(nextLabel) (Return)")
            } else if model.phase == .explaining {
                Button("Continue") { model.resume() }
                    .buttonStyle(BoxButtonStyle(primary: true))
                    .disabled(model.question?.picked == nil)
                    .keyboardShortcut(.defaultAction)
                    .shortcutHelp("Continue (Return)")
            } else {
                Button(hintLabel) { if armed { model.showHint() } }
                    .buttonStyle(BoxButtonStyle())
                    // Not disabled while the opponent replies, so it doesn't flicker; the hint waits its turn.
                    .disabled(model.revealed != nil)
                    .keyboardShortcut("h", modifiers: [])
                    .shortcutHelp("\(hintLabel) (H)")
            }
        }
        .sensoryFeedback(.error, trigger: model.misses) { old, new in new > old }
        .sensoryFeedback(.impact(weight: .light), trigger: model.movesPlayed) { _, _ in model.lastClean }
        .sensoryFeedback(.error, trigger: model.missedIdeas)
        .sensoryFeedback(.success, trigger: model.phase) { _, phase in phase == .finished && model.missedMoves == 0 && model.missedIdeas == 0 }
        // On every off-line try, even the same move twice.
        .sensoryFeedback(.warning, trigger: model.updates) { _, _ in model.offLine != nil }
        .onChange(of: model.misses) { old, new in if new > old { Sound.wrong.play() } }
        .onChange(of: model.missedIdeas) { Sound.wrong.play() }
        .onChange(of: model.phase) { _, phase in
            guard phase == .finished, model.isClean else { return }
            (mode == .spar ? Sound.win : .correct).play()
        }
        .onAppear(perform: announce)
        .onChange(of: model.updates, announce)
        .task {
            try? await Task.sleep(for: .seconds(0.6))
            armed = true
        }
        .task(id: autoAdvances) {
            guard autoAdvances else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { onNext() }
        }
    }

    /// Which side the learner plays, and how far along: reviews left, or the move in a known line.
    private var contextRow: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("You play \(model.opening.side.rawValue.capitalized)").foregroundStyle(Theme.dim)
            Spacer()
            if let remaining {
                Text("\(remaining) left")
                    .accessibilityLabel(remaining == 1 ? "1 review left" : "\(remaining) reviews left")
                    // Gold and bold while there is more to do.
                    .fontWeight(remaining > 0 ? .semibold : .regular)
                    .foregroundStyle(remaining > 0 ? Theme.accent : Theme.dim)
            } else if model.phase != .finished {
                let known = model.script.count > model.start
                Text(known ? "Move \(min(model.movesPlayed + 1, model.scriptedMoves)) of \(model.scriptedMoves)" : "Move \(model.movesPlayed + 1)")
                    .foregroundStyle(Theme.dim)
                    .monospacedDigit()
            }
        }
        .font(.panelSmall)
        .accessibilityElement(children: .combine)
    }

    /// The result, and where the opening stands now.
    private var finishCard: some View {
        let moves = model.opening.decisions
        return VStack(alignment: .leading, spacing: 10) {
            StatusView(status: status)
            VStack(alignment: .leading, spacing: 6) {
                Text("\(model.opening.name) · \(progress.learned(in: moves)) of \(moves.count) learned"
                    + (model.newlyLearned > 0 ? " · \(model.newlyLearned) new" : ""))
                    .font(.panelSmall)
                    .foregroundStyle(Theme.dim)
                ProgressBar(moves: moves, hue: model.opening.hue)
            }
        }
        .padding(14)
        .background(Theme.card(model.opening.hue), in: .rect(cornerRadius: 12))
        .overlay { if mode == .spar, model.isClean { Burst(hue: model.opening.hue) } }
    }

    private var hintLabel: String {
        switch model.hint {
        case nil: "Hint"
        case .idea: "Another hint: which piece"
        case .piece: "Show me the move"
        case .move: "Shown"
        }
    }

    private var hintSquares: Set<Square> {
        guard let asked = model.asked else { return [] }
        return switch model.hint {
        case .idea: Set(asked.arrows.map(\.to))
        case .piece: [asked.move.from]
        case .move, nil: []
        }
    }

    private var nextLabel: String {
        if let nextTitle { return nextTitle }
        return switch mode {
        case .review: remaining == 0 ? "Finish" : "Next"
        case .spar: model.missedMoves > 0 ? "Retry line" : "Again"
        }
    }

    private var status: Status {
        switch model.phase {
        case .opponentToMove:
            // Only a move the learner just made, not one already on the board when the drill began.
            if model.movesPlayed > 0, let mine = model.path.last, mine.mover == model.opening.side {
                let verdict = model.lastClean ? "is right" : "played"
                return Status(
                    icon: model.lastClean ? "checkmark.circle.fill" : "ellipsis.circle.fill",
                    title: "\(mine.san) \(verdict)",
                    detail: "\(opponent) is replying…",
                    tone: model.lastClean ? .good : .neutral,
                    spokenTitle: "\(spokenMove(mine.san)) \(verdict)"
                )
            }
            return Status(icon: "ellipsis.circle.fill", title: "\(opponent) is replying…", tone: .waiting)
        case .yourMove:
            if let answer = model.revealed {
                // A wrong try after the answer is shown is named, so the tap doesn't seem lost.
                let wrong = model.wrongTry.map { "Not \(model.position.san(for: $0)). \(model.critique?.text ?? "")\n" } ?? ""
                // White, not green: the learner needed help. The green squares mark the answer.
                return Status(icon: "lightbulb.circle.fill", title: "Play \(answer.san)", detail: wrong + answer.why, spokenTitle: "Play \(spokenMove(answer.san))")
            } else if let move = model.offLine {
                let san = model.position.san(for: move)
                return Status(
                    icon: "arrow.triangle.turn.up.right.circle.fill",
                    title: "\(san) is another line",
                    detail: "It is in the opening, but this \(mode == .review ? "review" : "run") follows \(lineName ?? "a different line"). Try another move.",
                    tone: .attention,
                    spokenTitle: "\(spokenMove(san)) is another line"
                )
            } else if let wrong = model.wrongTry {
                let san = model.position.san(for: wrong)
                return Status(
                    icon: "xmark.circle.fill",
                    title: "\(san) is not in this opening",
                    detail: (model.critique.map { $0.text + " " } ?? "") + "Try again, or tap Hint.",
                    tone: .bad,
                    spokenTitle: "\(spokenMove(san)) is not in this opening"
                )
            } else if let hint = model.hint, let asked = model.asked {
                let piece = model.position[asked.move.from]?.kind.name ?? "piece"
                return hint == .idea
                    ? Status(icon: "lightbulb.circle.fill", title: asked.arrows.isEmpty ? "The idea" : "Look at the yellow squares", detail: asked.hint)
                    : Status(icon: "lightbulb.circle.fill", title: "Move the \(piece) on \(asked.move.from.name)", detail: asked.hint)
            } else {
                return Status(icon: "arrow.forward.circle.fill", title: "Your move", detail: model.movesPlayed == 0 ? goal : nil)
            }
        case .explaining:
            guard let question = model.question else { return Status(title: "") }
            let move = moveNumber(ply: model.path.count - 1) + question.node.san
            let spoken = spokenMove(question.node.san)
            return switch question.picked {
            case nil: Status(icon: "questionmark.circle.fill", title: "\(move) is right. Why?", tone: .good, spokenTitle: "\(spoken) is right. Why?")
            case question.answer: Status(icon: "checkmark.circle.fill", title: "Yes, that's why", tone: .good)
            default: Status(icon: "xmark.circle.fill", title: "Not quite", detail: "This one comes back in Review.", tone: .bad, spokenTitle: "Not quite. \(question.answer ?? "")")
            }
        case .finished:
            return finished
        }
    }

    /// "the Two Knights", for copy that names the line being drilled.
    private var lineName: String? { model.lineName.map { "the \($0)" } }

    /// What this drill asks, said once on the first move.
    private var goal: String {
        switch mode {
        case .spar where model.script.count > model.start:
            return "Play this line's moves. \(opponent) follows it to the end."
        case .spar where model.start > 0:
            let from = model.script[model.start - 1]
            return "Starts after \(moveNumber(ply: model.start - 1))\(from.san). Play on until the line ends. \(replies)"
        case .spar:
            return "Play the opening's moves until the line ends. \(replies)"
        case .review:
            let line = " in " + (lineName ?? "the \(model.opening.name)")
            return model.scriptedMoves <= 1
                ? "Play the move that is due\(line)."
                : "Play \(model.scriptedMoves) moves\(line). The last one is due."
        }
    }

    /// How the opponent picks when no line is set (`DrillModel.weightedReply`).
    private var replies: String { "\(opponent) tries replies you haven't played yet, then the common ones." }

    private var finished: Status {
        let played = model.movesPlayed == 1 ? "1 move" : "\(model.movesPlayed) moves"
        if model.missedMoves == 0, model.missedIdeas > 0 {
            let detail = mode == .review ? "It comes round again before this review ends." : "It is now due in Review."
            return Status(icon: "lightbulb.circle.fill", title: "Right moves, \(model.missedIdeas == 1 ? "one reason" : "\(model.missedIdeas) reasons") missed", detail: detail, tone: .attention)
        }
        if model.missedMoves == 0 {
            switch mode {
            case .review:
                let due = model.script.last.flatMap(progress.due(of:))
                let back = due.map { "\(model.script.last?.san ?? "It") comes back \($0.fromNow)." }
                let warmUp = model.slippedMoves > 0 ? "The warm-up move doesn't count. " : ""
                let detail = warmUp + (back ?? "")
                return Status(icon: "checkmark.circle.fill", title: "Right first time", detail: detail.isEmpty ? nil : detail, tone: .good)
            case .spar:
                let detail = model.movesPlayed == 1 ? "1 move, right first time." : "\(played), every one right first time."
                return Status(icon: "checkmark.circle.fill", title: "Clean run", detail: detail, tone: .good)
            }
        }
        let detail = switch mode {
        case .review: "Missed moves come round again before this review ends."
        case .spar: "Those moves are now due in Review. Retry line plays this line again from just before the first miss."
        }
        return Status(icon: "arrow.counterclockwise.circle.fill", title: "\(model.missedMoves) of \(played) missed", detail: detail, tone: .attention)
    }

    /// Tells VoiceOver what just happened, in one announcement so nothing cuts it off: the
    /// learner's move and whether it was right, the opponent's reply, then the status. While the
    /// opponent thinks it waits, and says the learner's move with the reply.
    private func announce() {
        guard model.phase != .opponentToMove else { return }
        let new = model.path.dropFirst(heard)
        heard = model.path.count
        var parts: [String] = []
        if model.movesPlayed > 0, let mine = new.last(where: { $0.mover == model.opening.side }) {
            parts.append("\(spokenMove(mine.san)) \(model.lastClean ? "is right" : "played").")
        }
        if let reply = new.last, reply.mover != model.opening.side {
            parts.append("They played \(spokenMove(reply.san)).")
        }
        if model.phase == .finished { parts.append("Line finished.") }
        parts.append(status.spoken)
        AccessibilityNotification.Announcement(parts.joined(separator: " ")).post()
    }
}

/// How far up the hint ladder the learner is.
private struct HintSteps: View {
    let current: DrillModel.Hint

    var body: some View {
        HStack(spacing: 6) {
            ForEach(DrillModel.Hint.allCases, id: \.self) { step in
                let on = step == current
                Text("\(step.rawValue + 1) \(step.name)")
                    .font(.panelSmall.weight(on ? .bold : .regular))
                    .foregroundStyle(on ? .black : Theme.dim)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(on ? Theme.accent : Theme.surface, in: .rect(cornerRadius: 10))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hint \(current.rawValue + 1) of \(DrillModel.Hint.allCases.count), \(current.name)")
    }
}

private extension DrillModel.Hint {
    var name: String {
        switch self {
        case .idea: "Idea"
        case .piece: "Piece"
        case .move: "Move"
        }
    }
}

/// The reasons to pick from. Once one is picked, the right one turns green.
private struct WhyChoices: View {
    let question: DrillModel.Question
    let onPick: (String) -> Void

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(question.choices.enumerated()), id: \.element) { index, choice in
                let color = color(of: choice)
                Button { onPick(choice) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let icon = icon(of: choice) { Image(systemName: icon).foregroundStyle(color) }
                        Text(choice).fontWeight(icon(of: choice) == nil ? .regular : .semibold)
                        Spacer(minLength: 0)
                    }
                    .font(.panel)
                    .multilineTextAlignment(.leading)
                    .padding(12)
                    .frame(minHeight: 44)
                    .background(color.opacity(0.16), in: .rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(color) }
                    .contentShape(.rect(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                // Not disabled, which would dim the right answer.
                .allowsHitTesting(question.picked == nil)
                .hoverHighlight(question.picked == nil)
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
                .shortcutHelp("Press \(index + 1)")
                .accessibilityValue(value(of: choice))
            }
        }
    }

    private func icon(of choice: String) -> String? {
        guard let picked = question.picked else { return nil }
        return choice == question.answer ? "checkmark" : choice == picked ? "xmark" : nil
    }

    private func color(of choice: String) -> Color {
        guard let picked = question.picked else { return Color(white: 0.45) }
        return choice == question.answer ? Theme.good : choice == picked ? Theme.bad : Color(white: 0.3)
    }

    private func value(of choice: String) -> String {
        guard let picked = question.picked else { return "" }
        return choice == question.answer ? "Right answer" : choice == picked ? "Your answer, wrong" : ""
    }
}
