import OpeningKit
import SwiftUI

/// Runs drills back to back. `next` supplies each one and returns nil when there are none left.
struct DrillHost: View {
    let nextLabel: String
    let next: () -> DrillModel?

    @State private var model: DrillModel?
    @State private var started = false

    var body: some View {
        // The backdrop is always present so onAppear fires before the first drill exists.
        ZStack {
            Color.black.ignoresSafeArea()
            if let model {
                DrillView(model: model, nextLabel: nextLabel) { self.model = next() }
            } else if started {
                Text("All caught up. Nothing is due.").foregroundStyle(Theme.dim)
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            model = next()
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

struct DrillView: View {
    let model: DrillModel
    let nextLabel: String
    let onNext: () -> Void

    var body: some View {
        AdaptiveSplit {
            BoardView(
                position: model.position,
                perspective: model.opening.side,
                marked: marked,
                onMove: model.phase == .yourMove ? { model.attempt($0) } : nil
            )
        } panel: {
            VStack(spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        MoveList(path: model.path)
                        ForEach(model.path.suffix(2)) { node in
                            MoveNote(label: node.mover == model.opening.side ? "You" : "They", node: node)
                        }
                        status
                    }
                }
                switch model.phase {
                case .finished:
                    Button(nextLabel, action: onNext).buttonStyle(BoxButtonStyle(primary: true))
                case .yourMove, .opponentToMove:
                    Button("Show me") { model.reveal() }
                        .buttonStyle(BoxButtonStyle())
                        .disabled(model.phase != .yourMove || model.revealed != nil)
                }
            }
        }
    }

    private var marked: Set<Square> {
        guard let move = (model.revealed ?? model.path.last)?.move else { return [] }
        return [move.from, move.to]
    }

    @ViewBuilder private var status: some View {
        switch model.phase {
        case .opponentToMove:
            EmptyView()
        case .yourMove:
            if let answer = model.revealed {
                Text("Play \(answer.san). \(answer.why)").foregroundStyle(Theme.accent)
            } else if model.misses > 0 {
                Text("Not the move. Try again.").foregroundStyle(Theme.bad)
            } else {
                Text("Your move.").fontWeight(.semibold)
            }
        case .finished:
            if let plan = model.path.last?.plan { PlanCard(plan: plan) }
            Text(model.totalMisses == 0
                ? "Clean run."
                : "\(model.totalMisses) missed. Those moves are back in your review queue.")
                .foregroundStyle(model.totalMisses == 0 ? Theme.good : Theme.dim)
        }
    }
}
