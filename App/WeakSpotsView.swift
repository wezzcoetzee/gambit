import OpeningKit
import SwiftUI

/// The learner's lines ranked by recent accuracy, weakest first. Any of them can be practised.
struct WeakSpotsView: View {
    let openings: [Opening]
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        let spots = WeakSpot.ranked(in: openings, progress: progress)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if spots.isEmpty {
                    ContentUnavailableView("Nothing to show yet", systemImage: "scope", description: Text("Spar a few lines and the ones you miss most show up here."))
                } else {
                    NavigationLink("Practise my weakest line") { WeakSpotDrill(spots: spots) }
                        .buttonStyle(BoxButtonStyle(primary: true))
                        .keyboardShortcut(.defaultAction)
                    ForEach(Array(spots.enumerated()), id: \.element.id) { index, spot in
                        NavigationLink { WeakSpotDrill(spots: Array(spots[index...])) } label: { WeakSpotRow(spot: spot) }
                            .buttonStyle(.plain)
                            .hoverHighlight()
                            .accessibilityHint("Practises this line")
                    }
                    Text("From your last eight answers on each move.")
                        .font(.panelSmall)
                        .foregroundStyle(Theme.dim)
                }
            }
            .frame(maxWidth: 560)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(.black)
        .navigationTitle("What to work on")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct WeakSpotRow: View {
    let spot: WeakSpot
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(spot.title).font(.headline)
                    if !spot.title.hasPrefix(spot.opening.name) { Text(spot.opening.name).font(.panelSmall).foregroundStyle(.white.opacity(0.75)) }
                }
                Spacer(minLength: 8)
                Text("\(spot.percent)% right").font(.control.weight(.semibold).monospacedDigit()).foregroundStyle(spot.color)
            }
            GeometryReader { geometry in
                Capsule().fill(.white.opacity(0.14))
                Capsule().fill(spot.color).frame(width: geometry.size.width * spot.share)
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            Text(advice).font(.panelSmall).foregroundStyle(.white.opacity(0.85))
        }
        .multilineTextAlignment(.leading)
        .padding(14)
        .background(Theme.card(spot.opening.hue), in: .rect(cornerRadius: 16))
        .contentShape(.rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var advice: String {
        guard let worst = spot.worst else { return "Solid. Every recent answer was right." }
        let move = spot.opening.numbered(worst)
        if let slip = progress.slip(on: worst) { return "You played \(slip). The opening plays \(move)." }
        return progress.ideaSlipped(on: worst) ? "You mixed up why \(move) is played." : "\(move) slips your mind."
    }
}

extension WeakSpot {
    var color: Color {
        switch share {
        case ..<0.6: Theme.bad
        case ..<0.85: Theme.accent
        default: Theme.good
        }
    }
}

/// Spars `spots` in order, each from just before the move missed most.
private struct WeakSpotDrill: View {
    let spots: [WeakSpot]
    @State private var index = 0
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        DrillHost(mode: .spar, nextTitle: { run in
            run.firstSlip != nil ? "Retry line" : index + 1 < spots.count ? "Next line" : "Finish"
        }) { previous in
            if let previous {
                if let slip = previous.firstSlip { return drill(previous.opening, previous.path, from: max(previous.start, slip - 2)) }
                index += 1
            }
            guard index < spots.count else { return nil }
            let spot = spots[index]
            guard let target = spot.worst ?? spot.moves.first, let line = spot.opening.path(to: target.id) else { return nil }
            return drill(spot.opening, line, from: max(0, line.count - 3))
        }
    }

    private func drill(_ opening: Opening, _ script: [MoveNode], from start: Int) -> DrillModel {
        DrillModel(opening: opening, script: script, startingAfter: start, endsWithScript: false, progress: progress)
    }
}
