import OpeningKit
import SwiftUI

struct HomeView: View {
    let openings: [Opening]
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    ReviewView(openings: openings)
                } label: {
                    row("Review", detail: dueCount == 0 ? "nothing due" : "\(dueCount) due", highlight: dueCount > 0)
                }
                .listRowBackground(Color.black)

                ForEach(Level.allCases, id: \.self) { level in
                    let group = openings.filter { $0.level == level }
                    if !group.isEmpty {
                        Section(level.rawValue.capitalized) {
                            ForEach(group) { opening in
                                NavigationLink {
                                    OpeningView(opening: opening)
                                } label: {
                                    row(opening.name, detail: "\(opening.side.rawValue.capitalized) · \(learned(in: opening))")
                                }
                            }
                            .listRowBackground(Color.black)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(.black)
            .navigationTitle("Openings")
        }
    }

    private var dueCount: Int {
        openings.flatMap(\.decisions).filter { progress.status(of: $0) == .due }.count
    }

    private func learned(in opening: Opening) -> String {
        let moves = opening.decisions
        return "\(moves.filter { progress.status(of: $0) == .learned }.count) of \(moves.count) moves"
    }

    private func row(_ title: String, detail: String, highlight: Bool = false) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(detail).font(.subheadline).foregroundStyle(highlight ? Theme.accent : Theme.dim)
        }
    }
}

/// Replays the lines that lead to every move that is due, one after another.
struct ReviewView: View {
    let openings: [Opening]
    @Environment(ProgressStore.self) private var progress
    @State private var asked: Set<String> = []

    var body: some View {
        DrillHost(nextLabel: "Next") {
            for opening in openings {
                for node in opening.decisions where progress.status(of: node) == .due && !asked.contains(node.id) {
                    guard let line = opening.path(to: node.id) else { continue }
                    // Everything on the way gets asked too, so it does not need its own run.
                    asked.formUnion(line.map(\.id))
                    return DrillModel(opening: opening, script: line, endsWithScript: true, progress: progress)
                }
            }
            return nil
        }
        .navigationTitle("Review")
    }
}
