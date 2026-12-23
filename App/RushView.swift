import OpeningKit
import SwiftUI

struct RushView: View {
    let openings: [Opening]
    @State private var model: RushModel?
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let model {
                if model.isOver { results(model) } else { round(model) }
            }
        }
        .navigationTitle("Rush")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear { if model == nil { start() } }
        .onDisappear { model?.stop() }
    }

    private func start() {
        model = RushModel(pool: RushModel.pool(from: openings, progress: progress), progress: progress)
    }

    private func round(_ model: RushModel) -> some View {
        let question = model.question
        let wrong: Move? = if case .wrong(let move) = model.feedback { move } else { nil }
        return BoardScreen(scrollKey: question.id) {
            BoardView(
                position: question.position,
                perspective: question.opening.side,
                lastMove: question.line.last?.move,
                answer: wrong == nil ? nil : question.answers.first?.move,
                wrong: wrong,
                onMove: model.feedback == nil ? { model.attempt($0) } : nil
            )
            // A new board per question, so pieces don't fly across from the last one.
            .id(question.id)
        } content: {
            HStack(alignment: .firstTextBaseline) {
                Text("\(model.score)")
                    .font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.2), value: model.score)
                    .accessibilityLabel("Score \(model.score)")
                Spacer()
                HStack(spacing: 4) {
                    ForEach(0..<RushModel.lives, id: \.self) { index in
                        Image(systemName: index < model.lives ? "heart.fill" : "heart").foregroundStyle(Theme.bad)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(model.lives) lives left")
                Spacer()
                Text(timerInterval: .now...max(model.deadline, .now), countsDown: true)
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(Theme.accent)
            }
            StatusView(status: status(model))
            if question.line.count > 0 { MoveList(path: question.line) }
        } actions: {
            Button("End run") { model.finish() }.buttonStyle(BoxButtonStyle())
        }
        .environment(\.openingHue, question.opening.hue)
        .sensoryFeedback(.impact(weight: .light), trigger: model.score)
        .sensoryFeedback(.error, trigger: model.lives)
        .onChange(of: model.score) { Sound.correct.play() }
        .onChange(of: model.lives) { Sound.wrong.play() }
        .onChange(of: question.id, initial: true) {
            let last = question.line.last.map { "They played \(spokenMove($0.san)). " } ?? ""
            AccessibilityNotification.Announcement("\(question.opening.name). \(last)Your move.").post()
        }
    }

    private func status(_ model: RushModel) -> Status {
        let answer = model.question.answers.first?.san ?? ""
        return switch model.feedback {
        case .right: Status(icon: "checkmark.circle.fill", title: "Yes!", tone: .good)
        case .wrong: Status(icon: "xmark.circle.fill", title: "It's \(answer)", detail: model.question.answers.first?.why, tone: .bad, spokenTitle: "It's \(spokenMove(answer))")
        case nil: Status(icon: "bolt.circle.fill", title: model.question.opening.name, detail: "You play \(model.question.opening.side.rawValue.capitalized). What's the move?")
        }
    }

    private func results(_ model: RushModel) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 4) {
                    Text("\(model.score)")
                        .font(.system(size: 96, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.accent)
                        .overlay { if model.isBest { Burst(hue: 0.12) } }
                    Text(model.isBest ? "New best!" : "Best \(progress.rushBest)").font(.title3.bold())
                }
                .accessibilityElement(children: .combine)
                if !model.missed.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Missed. These are now due in Review")
                        ForEach(Array(model.missed.enumerated()), id: \.offset) { _, question in
                            HStack(alignment: .top, spacing: 12) {
                                MiniBoard(position: question.position, perspective: question.opening.side, hue: question.opening.hue)
                                    .frame(width: 84)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(moveNumber(ply: question.line.count))\(question.answers.first?.san ?? "")").font(.headline)
                                    Text(question.answers.first?.why ?? "").font(.panelSmall).foregroundStyle(.white.opacity(0.8))
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .background(Theme.card(question.opening.hue), in: .rect(cornerRadius: 14))
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                HStack(spacing: 8) {
                    Button("Done") { dismiss() }.buttonStyle(BoxButtonStyle())
                    Button("Go again", action: start)
                        .buttonStyle(BoxButtonStyle(primary: true))
                        .keyboardShortcut(.defaultAction)
                }
            }
            .frame(maxWidth: 480)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .onAppear { if model.isBest { Sound.win.play() } }
    }
}
