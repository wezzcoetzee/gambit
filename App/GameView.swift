import OpeningKit
import SwiftUI

/// Picks an opponent, then plays the game on from the end of `line`.
struct GameHost: View {
    let opening: Opening
    let line: [MoveNode]
    @State private var model: GameModel?
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        Group {
            if let model {
                GameView(model: model, rematch: { start(model.strength) }, changeOpponent: { self.model = nil })
                    .id(ObjectIdentifier(model))
            } else {
                picker
            }
        }
        .environment(\.openingHue, opening.hue)
        .navigationTitle(model.map { "\($0.strength.name) · \(opening.name)" } ?? "Play on")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onDisappear { model?.stop() }
    }

    private func start(_ strength: Engine.Strength) {
        model = GameModel(opening: opening, line: line, strength: strength, progress: progress)
    }

    private var picker: some View {
        ScrollView {
            VStack(spacing: 16) {
                MiniBoard(position: line.last?.position ?? .start, perspective: opening.side, hue: opening.hue)
                    .frame(maxWidth: 260)
                VStack(spacing: 6) {
                    Text("Now win it").font(.title2.bold())
                    Text(line.last?.plan?.ideas.first ?? "Use the plan you just learned.")
                        .font(.panel)
                        .foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.center)
                }
                ForEach(Engine.Strength.allCases, id: \.self) { strength in
                    let beaten = progress.hasBeaten(strength, with: opening)
                    Button { start(strength) } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(strength.name).font(.headline)
                                Text(strength.blurb).font(.panelSmall).foregroundStyle(.white.opacity(0.75))
                            }
                            Spacer(minLength: 8)
                            Image(systemName: beaten ? "crown.fill" : "crown")
                                .foregroundStyle(beaten ? Theme.accent : .white.opacity(0.35))
                                .accessibilityLabel(beaten ? "Beaten" : "Not beaten yet")
                        }
                        .multilineTextAlignment(.leading)
                        .padding(14)
                        .background(Theme.card(opening.hue), in: .rect(cornerRadius: 14))
                        .contentShape(.rect(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .hoverHighlight()
                }
            }
            .frame(maxWidth: 440)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(.black)
    }
}

private struct GameView: View {
    let model: GameModel
    let rematch: () -> Void
    let changeOpponent: () -> Void

    private var opponent: String { model.opening.side.opponent.rawValue.capitalized }

    var body: some View {
        BoardScreen(scrollKey: "\(model.plies.count)-\(model.warning != nil)-\(model.result != nil)", focus: BoardView.focus(on: [model.lastMove].compactMap { $0 }, perspective: model.opening.side)) {
            BoardView(
                position: model.position,
                perspective: model.opening.side,
                lastMove: model.lastMove,
                answer: model.hint,
                threat: model.warning?.critique.reply,
                onMove: model.yourTurn ? { model.attempt($0) } : nil
            )
        } content: {
            BalanceBar(balance: model.balance, hue: model.opening.hue)
            VStack { StatusView(status: status) }
                .overlay { if model.result == .won { Burst(hue: model.opening.hue) } }
            if !model.plies.isEmpty {
                Text(score).font(.control.monospacedDigit()).foregroundStyle(Theme.dim)
            }
            if let plan = model.line.last?.plan { PlanCard(plan: plan) }
        } actions: {
            if model.warning != nil {
                Button("Play anyway") { model.playAnyway() }.buttonStyle(BoxButtonStyle())
                Button("Take it back") { model.takeBack() }
                    .buttonStyle(BoxButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
            } else if model.result != nil {
                if model.canTakeBack { Button("Take back") { model.takeBack() }.buttonStyle(BoxButtonStyle()) }
                Button("Play again", action: rematch)
                    .buttonStyle(BoxButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Take back") { model.takeBack() }
                    .buttonStyle(BoxButtonStyle())
                    .disabled(!model.canTakeBack)
                    .keyboardShortcut("z", modifiers: .command)
                    .shortcutHelp("Take back (⌘Z)")
                Button("Hint") { model.showHint() }
                    .buttonStyle(BoxButtonStyle())
                    .disabled(!model.yourTurn || model.hint != nil)
                    .keyboardShortcut("h", modifiers: [])
                    .shortcutHelp("Hint (H)")
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if model.result == nil {
                    Button("Resign", role: .destructive) { model.resign() }
                } else {
                    Button("Opponent", action: changeOpponent).accessibilityLabel("Change opponent")
                }
            }
        }
        .sensoryFeedback(.warning, trigger: model.warning) { _, new in new != nil }
        .sensoryFeedback(.success, trigger: model.result) { _, new in new == .won }
        .onChange(of: model.result) { _, result in
            if result == .won { Sound.win.play() } else if result == .lost { Sound.wrong.play() }
        }
        .onChange(of: model.warning) { _, warning in if warning != nil { Sound.wrong.play() } }
        .onChange(of: status) { _, status in
            if !model.thinking { AccessibilityNotification.Announcement(status.spoken).post() }
        }
    }

    /// The moves since the book ended, numbered on from it.
    private var score: String {
        let first = model.line.count
        return model.plies.map { ply in
            let index = first + ply.id
            return index.isMultiple(of: 2) || ply.id == 0 ? moveNumber(ply: index) + ply.san : ply.san
        }
        .joined(separator: " ")
    }

    private var status: Status {
        if let warning = model.warning {
            return Status(icon: "exclamationmark.triangle.fill", title: "Careful with \(warning.san)", detail: warning.critique.text, tone: .attention, spokenTitle: "Careful with \(spokenMove(warning.san))")
        }
        switch model.result {
        case .won:
            return Status(icon: "crown.fill", title: "Checkmate. You win!", detail: "That's the crown for beating \(model.strength.name) in this opening.", tone: .good)
        case .lost:
            return Status(icon: "flag.checkered", title: "Checkmate. \(opponent) wins.", detail: "Take back to try the last moves again, or start over from the end of the opening.", tone: .bad)
        case .resigned:
            return Status(icon: "flag.fill", title: "You resigned", detail: "Take back to carry on, or play it again from the end of the opening.", tone: .neutral)
        case .drawn(let reason):
            return Status(icon: "equal.circle.fill", title: "Draw", detail: reason + ".", tone: .neutral)
        case nil:
            break
        }
        if model.thinking { return Status(icon: "ellipsis.circle.fill", title: "\(opponent) is thinking…", tone: .waiting) }
        if let hint = model.hint {
            let san = model.position.san(for: hint)
            return Status(icon: "lightbulb.circle.fill", title: "Try \(san)", spokenTitle: "Try \(spokenMove(san))")
        }
        let reply = model.plies.last.map { "\(opponent) played \($0.san)." }
        return Status(icon: "arrow.forward.circle.fill", title: model.position.isInCheck ? "Your move. You're in check." : "Your move", detail: reply)
    }
}

/// Who is ahead, by the engine's count. The learner's share fills from the left.
private struct BalanceBar: View {
    let balance: Int
    let hue: Double

    /// Squashed, so the bar moves most around an even game.
    private var share: Double { 1 / (1 + exp(-Double(balance) / 250)) }

    private var words: String {
        switch balance {
        case ..<(-400): "You are losing"
        case ..<(-120): "They are better"
        case ...120: "About even"
        case ...400: "You are better"
        default: "You are winning"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geometry in
                Capsule().fill(.white.opacity(0.14))
                Capsule().fill(Theme.tint(hue)).frame(width: geometry.size.width * share)
                    .animation(.easeOut(duration: 0.3), value: share)
            }
            .frame(height: 6)
            Text(words).font(.panelSmall).foregroundStyle(Theme.dim)
        }
        .accessibilityElement(children: .combine)
    }
}
