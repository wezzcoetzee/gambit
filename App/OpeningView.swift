import OpeningKit
import SwiftUI

/// The opening as a tree you walk: every position lists the moves that follow and why.
struct OpeningView: View {
    let opening: Opening
    @Environment(ProgressStore.self) private var progress
    @State private var path: [MoveNode] = []

    private var position: Position { path.last?.position ?? .start }
    private var options: [MoveNode] { path.last?.children ?? opening.roots }
    private var yourTurn: Bool { position.sideToMove == opening.side }

    var body: some View {
        AdaptiveSplit {
            BoardView(
                position: position,
                perspective: opening.side,
                marked: path.last.map { [$0.move.from, $0.move.to] } ?? [],
                dots: Set(options.map(\.move.to))
            ) { move in
                if let node = options.first(where: { $0.move == move }) { path.append(node) }
            }
        } panel: {
            VStack(spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        MoveList(path: path)
                        if let last = path.last {
                            MoveNote(label: last.mover == opening.side ? "You" : "They", node: last)
                        } else {
                            Text(opening.summary).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let plan = path.last?.plan { PlanCard(plan: plan) }
                        if !options.isEmpty { branches }
                    }
                }
                HStack(spacing: 8) {
                    Button("Back a move") { path.removeLast() }
                        .disabled(path.isEmpty)
                    NavigationLink("Spar from here") {
                        DrillHost(nextLabel: "Again") {
                            DrillModel(opening: opening, script: path, endsWithScript: false, progress: progress)
                        }
                        .navigationTitle(opening.name)
                    }
                    .buttonStyle(BoxButtonStyle(primary: true))
                }
                .buttonStyle(BoxButtonStyle())
            }
        }
        .navigationTitle(opening.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var branches: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(yourTurn ? "Your move" : "What they play here")
                .font(.footnote)
                .foregroundStyle(Theme.dim)
                .padding(.bottom, 4)
            ForEach(options) { node in
                Button {
                    path.append(node)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(moveNumber + node.san).fontWeight(.semibold)
                        if let name = node.name { Text(name).foregroundStyle(Theme.accent) }
                        Spacer()
                        if !yourTurn { Text("\(share(of: node))%").foregroundStyle(Theme.dim) }
                        learnedLabel(below: node)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
            }
        }
    }

    private var moveNumber: String {
        "\(path.count / 2 + 1)" + (path.count.isMultiple(of: 2) ? "." : "...")
    }

    /// How often this reply is played, as a percentage of all replies listed here.
    private func share(of node: MoveNode) -> Int {
        node.weight * 100 / max(options.reduce(0) { $0 + $1.weight }, 1)
    }

    private func learnedLabel(below node: MoveNode) -> some View {
        let moves = node.decisions(for: opening.side)
        let learned = moves.filter { progress.status(of: $0) == .learned }.count
        return Text(learned == moves.count ? "learned" : learned == 0 ? "new" : "\(learned) of \(moves.count)")
            .foregroundStyle(learned == moves.count ? Theme.good : Theme.dim)
            .frame(minWidth: 58, alignment: .trailing)
    }
}
