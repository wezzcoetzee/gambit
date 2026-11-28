import OpeningKit
import SwiftUI

/// Asks every move that is due, one after another. Each drill starts one of the learner's moves
/// before the due one, so there is a little run-up without replaying the whole line.
///
/// Only due moves are graded; the rest of the run-up is context. A move missed during the session
/// falls due again at once. Once everything else has been asked, those come round again, so the
/// session ends only when nothing is due.
struct ReviewView: View {
    let openings: [Opening]
    @Environment(ProgressStore.self) private var progress
    @State private var asked: Set<String> = []

    var body: some View {
        let due = progress.count(.due, in: openings.flatMap(\.decisions))
        DrillHost(mode: .review, remaining: due, suggestion: progress.suggestion(in: openings)) { _ in
            drill(skippingAsked: true) ?? drill(skippingAsked: false)
        }
    }

    private func drill(skippingAsked: Bool) -> DrillModel? {
        for opening in openings {
            for node in opening.decisions where progress.status(of: node) == .due {
                if skippingAsked, asked.contains(node.id) { continue }
                guard let line = opening.path(to: node.id) else { continue }
                // The due move is last; three plies back is the learner's previous move.
                let start = max(0, line.count - 3)
                // The moves asked on the way don't need their own run.
                asked.formUnion(line.dropFirst(start).map(\.id))
                return DrillModel(opening: opening, script: line, startingAfter: start, endsWithScript: true, gradesOnlyDue: true, progress: progress)
            }
        }
        return nil
    }
}
