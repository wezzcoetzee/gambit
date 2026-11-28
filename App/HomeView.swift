import OpeningKit
import SwiftUI

/// Where Home's navigation stack is. Screens deeper in can replace it, so "Keep learning" at the
/// end of Review leads straight to the opening with Home behind it.
@MainActor
@Observable
final class Router {
    enum Route: Hashable {
        case review
        case opening(id: String)
    }

    var path: [Route] = []
}

struct HomeView: View {
    let openings: [Opening]
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var router = Router()

    /// Rows stay within this width on iPad landscape and Mac, while the list scrolls full width.
    private static let readableWidth: CGFloat = 680
    @State private var width: CGFloat = 0

    private var levels: [Level] { Level.allCases.filter { level in openings.contains { $0.level == level } } }
    /// The system's list row inset, which the Review card lines up with.
    private var rowInset: CGFloat {
        #if os(iOS)
        sizeClass == .compact ? 16 : 20
        #else
        20
        #endif
    }

    var body: some View {
        NavigationStack(path: $router.path) {
            List {
                // The intro explains Review, so a first launch skips the empty Review row.
                if progress.isFresh {
                    Text(intro)
                        .font(.control)
                        .foregroundStyle(Theme.dim)
                        .listRowBackground(Color.black)
                        .listRowSeparator(.hidden)
                } else {
                    reviewRow
                }

                ForEach(levels, id: \.self) { level in
                    Section {
                        ForEach(openings.filter { $0.level == level }) { opening in
                            openingRow(opening, tag: opening.id == upNext?.id ? tag : nil)
                        }
                        .listRowBackground(Color.black)
                    } header: {
                        // One level would only label the obvious.
                        if levels.count > 1 { Text(level.rawValue.capitalized) }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(.black)
            .contentMargins(.horizontal, max(0, (width - Self.readableWidth) / 2), for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle("Openings")
            #if os(iOS)
            // A large title sits at the screen's edge, away from the width-capped list on iPad.
            .navigationBarTitleDisplayMode(sizeClass == .regular ? .inline : .automatic)
            #endif
            .navigationDestination(for: Router.Route.self) { route in
                switch route {
                case .review:
                    ReviewView(openings: openings)
                case .opening(let id):
                    if let opening = openings.first(where: { $0.id == id }) { OpeningView(opening: opening) }
                }
            }
        }
        .environment(router)
    }

    /// The opening to point at: the first one at first launch, otherwise the next one to learn
    /// while nothing is due. Review leads when something is.
    private var upNext: Opening? {
        if progress.isFresh { return openings.first }
        return progress.count(.due, in: openings.flatMap(\.decisions)) == 0 ? progress.suggestion(in: openings) : nil
    }

    private var tag: String { progress.isFresh ? "Start here" : "Up next" }

    private var intro: String {
        let first = openings.first.map { "New here? Start with the \($0.name). " } ?? ""
        return first + "Walk an opening's moves in Learn, then play them in Spar. The moves you miss come back here for review."
    }

    /// A card that opens Review when moves are due, otherwise a plain line saying when they will be.
    @ViewBuilder
    private var reviewRow: some View {
        let due = progress.count(.due, in: openings.flatMap(\.decisions))
        if due > 0 {
            NavigationLink(value: Router.Route.review) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.title3)
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Review").font(.headline)
                        // About 15 seconds a move, so the learner knows it's quick.
                        Text((due == 1 ? "1 move due" : "\(due) moves due") + " · about \(max(1, (due * 15 + 30) / 60)) min")
                            .font(.control)
                            .foregroundStyle(Theme.accent)
                    }
                }
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            // The card's edges line up with the rows and separators below it.
            .listRowInsets(EdgeInsets(top: 10, leading: rowInset + 12, bottom: 10, trailing: rowInset + 12))
            .listRowBackground(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.surface)
                    .padding(.horizontal, rowInset)
                    .padding(.vertical, 2)
            )
            .listRowSeparator(.hidden)
        } else {
            HStack(spacing: 12) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.title3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review").font(.headline)
                    Text(progress.nextDue.map { "Nothing due · next \($0.fromNow)" } ?? "Nothing due yet")
                        .font(.control)
                }
            }
            .foregroundStyle(Theme.dim)
            .frame(minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .combine)
            .listRowBackground(Color.black)
            .listRowSeparator(.hidden)
        }
    }

    private func openingRow(_ opening: Opening, tag: String?) -> some View {
        let moves = opening.decisions
        let learned = progress.learned(in: moves)
        let due = progress.count(.due, in: moves)
        let complete = !moves.isEmpty && learned == moves.count
        let side = opening.side.rawValue.capitalized
        let spoken = "\(opening.name), you play \(side), \(learned) of \(moves.count) moves learned"
            + (due > 0 ? ", \(due) due" : "") + (tag.map { ", \($0.lowercased())" } ?? "")

        return NavigationLink(value: Router.Route.opening(id: opening.id)) {
            VStack(alignment: .leading, spacing: 6) {
                // Name and status side by side. When the text is too big to share a line, the
                // status moves below the details so the name and its subtitle stay together.
                let stacked = typeSize.isAccessibilitySize
                let status = Group {
                    // Due first: a learned opening can still have moves to review.
                    if due > 0 {
                        Text("\(due) due").font(.control).foregroundStyle(Theme.accent)
                    } else if complete {
                        LearnedBadge().font(.control)
                    } else if let tag {
                        Text(tag).font(.control.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                }
                HStack {
                    Text(opening.name).font(.body.weight(.medium))
                    if !stacked {
                        Spacer()
                        status
                    }
                }
                Group {
                    if stacked {
                        Text("Plays \(side)")
                        Text("\(learned)/\(moves.count) learned")
                    } else {
                        Text("Plays \(side) · \(learned)/\(moves.count) learned")
                    }
                }
                .font(.control)
                .foregroundStyle(Theme.dim)
                if stacked { status }
                ProgressBar(moves: moves)
            }
            .padding(.vertical, 4)
            .frame(minHeight: 44, alignment: .leading)
            // Separators start at the row's edge, not at whichever text or icon comes first.
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(spoken)
        }
    }
}
