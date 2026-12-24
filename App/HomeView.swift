import OpeningKit
import SwiftUI

/// Where Home's navigation stack is. Screens deeper in can replace it, so "Keep learning" at the
/// end of Review leads straight to the opening with Home behind it.
@MainActor
@Observable
final class Router {
    enum Route: Hashable {
        case review, rush, weakSpots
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
    @AppStorage(Sound.settingKey) private var sound = true
    @AppStorage(BoardTheme.settingKey) private var boardTheme = BoardTheme.opening

    var body: some View {
        NavigationStack(path: $router.path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    let stacked = typeSize.isAccessibilitySize
                    let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                    VStack(spacing: 12) {
                        today
                        layout {
                            reviewTile
                            rushTile
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        weakSpotRow
                    }
                    section("Play White", side: .white)
                    section("Play Black", side: .black)
                }
                .padding(16)
                .frame(maxWidth: 1_000)
                .frame(maxWidth: .infinity)
            }
            .background(.black)
            .navigationTitle("Openings")
            #if os(iOS)
            // A large title sits at the screen's edge, away from the width-capped content on iPad.
            .navigationBarTitleDisplayMode(sizeClass == .regular ? .inline : .automatic)
            #endif
            .toolbar { ToolbarItem(placement: .primaryAction) { settings } }
            .navigationDestination(for: Router.Route.self) { route in
                switch route {
                case .review:
                    ReviewView(openings: openings)
                case .rush:
                    RushView(openings: openings)
                case .weakSpots:
                    WeakSpotsView(openings: openings)
                case .opening(let id):
                    if let opening = openings.first(where: { $0.id == id }) { OpeningView(opening: opening) }
                }
            }
        }
        .environment(router)
    }

    private var settings: some View {
        Menu {
            Toggle("Sounds", isOn: $sound)
            Picker("Board", selection: $boardTheme) {
                ForEach(BoardTheme.allCases, id: \.self) { Text($0.name).tag($0) }
            }
        } label: {
            Label("Settings", systemImage: "slider.horizontal.3")
        }
    }

    // MARK: Today

    private var due: Int { progress.due(in: openings.flatMap(\.decisions)) }

    /// What to learn next, and the streak it keeps going.
    private var today: some View {
        let next = progress.isFresh ? openings.first : progress.suggestion(in: openings)
        let hue = next?.hue ?? 0.35
        return VStack(alignment: .leading, spacing: 14) {
            streak
            if let next {
                NavigationLink(value: Router.Route.opening(id: next.id)) {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(progress.isFresh ? "Start here" : "Learn next")
                                .font(.control.weight(.semibold))
                                .foregroundStyle(Theme.tint(next.hue))
                            Text(next.name).font(.title2.bold())
                            Text(progress.isFresh ? "Walk the moves in Learn, play them in Spar, then beat the engine from there." : next.summary)
                                .font(.panelSmall)
                                .foregroundStyle(.white.opacity(0.8))
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if !typeSize.isAccessibilitySize {
                            MiniBoard(position: next.signature, perspective: next.side, hue: next.hue).frame(width: 112)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverHighlight()
                .accessibilityElement(children: .combine)
            } else {
                Text("You know every opening here. Keep them sharp with Review and Rush, and go for the crowns.").font(.panel)
            }
        }
        .padding(16)
        .background(Theme.card(hue), in: .rect(cornerRadius: 20))
    }

    private var streak: some View {
        let length = progress.streak()
        let week = (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: .now) }
        return HStack(spacing: 6) {
            Image(systemName: length > 0 ? "flame.fill" : "flame").foregroundStyle(.orange)
            Text(length == 0 ? "Start a streak" : length == 1 ? "1 day streak" : "\(length) day streak")
                .font(.control.weight(.semibold))
            Spacer()
            ForEach(week, id: \.self) { day in
                Circle()
                    .fill(progress.isActive(on: day) ? .orange : .white.opacity(0.18))
                    .frame(width: 9, height: 9)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var reviewTile: some View {
        if due > 0 {
            NavigationLink(value: Router.Route.review) {
                // About 15 seconds a move, so the learner knows it's quick.
                tile("Review", detail: (due == 1 ? "1 move due" : "\(due) moves due") + " · \(max(1, (due * 15 + 30) / 60)) min", icon: "arrow.counterclockwise", color: Theme.accent)
            }
            .buttonStyle(.plain)
            .hoverHighlight()
        } else {
            tile("Review", detail: progress.nextDue.map { "Next \($0.fromNow)" } ?? "Nothing due yet", icon: "arrow.counterclockwise", color: Theme.dim)
        }
    }

    @ViewBuilder
    private var rushTile: some View {
        let missing = RushModel.needed - RushModel.pool(from: openings, progress: progress).count
        if missing <= 0 {
            NavigationLink(value: Router.Route.rush) {
                tile("Rush", detail: progress.rushBest > 0 ? "Best \(progress.rushBest)" : "90 seconds, 3 lives", icon: "bolt.fill", color: Color(hue: 0.88, saturation: 0.5, brightness: 1))
            }
            .buttonStyle(.plain)
            .hoverHighlight()
        } else {
            tile("Rush", detail: "Play \(missing) more \(missing == 1 ? "move" : "moves") to unlock", icon: "lock.fill", color: Theme.dim)
        }
    }

    @ViewBuilder
    private var weakSpotRow: some View {
        if let weakest = WeakSpot.ranked(in: openings, progress: progress).first {
            NavigationLink(value: Router.Route.weakSpots) {
                HStack(spacing: 14) {
                    Image(systemName: "scope").font(.title2.weight(.semibold)).foregroundStyle(weakest.color).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("What to work on").font(.headline)
                        Text("\(weakest.title) · \(weakest.percent)% right").font(.panelSmall).foregroundStyle(weakest.color)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.dim).accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .padding(14)
                .background(Color(white: 0.11), in: .rect(cornerRadius: 16))
                .contentShape(.rect(cornerRadius: 16))
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .hoverHighlight()
        }
    }

    private func tile(_ title: String, detail: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.title2.weight(.semibold)).foregroundStyle(color).accessibilityHidden(true)
            Text(title).font(.headline)
            Text(detail).font(.panelSmall).foregroundStyle(color)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .background(Color(white: 0.11), in: .rect(cornerRadius: 16))
        .contentShape(.rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    // MARK: Openings

    private func section(_ title: String, side: Side) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                ForEach(openings.filter { $0.side == side }) { card($0) }
            }
        }
    }

    private func card(_ opening: Opening) -> some View {
        let moves = opening.decisions
        let learned = progress.learned(in: moves)
        let due = progress.due(in: moves)
        let spoken = "\(opening.name), you play \(opening.side.rawValue.capitalized), \(learned) of \(moves.count) moves learned"
            + (due > 0 ? ", \(due) due" : "")

        return NavigationLink(value: Router.Route.opening(id: opening.id)) {
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    MiniBoard(position: opening.signature, perspective: opening.side, hue: opening.hue).frame(width: 88)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(opening.name).font(.headline)
                    Text(due > 0 ? "\(due) due" : learned == moves.count ? "Learned" : "\(opening.level.rawValue.capitalized) · \(learned)/\(moves.count)")
                        .font(.panelSmall)
                        .foregroundStyle(due > 0 ? Theme.accent : learned == moves.count ? Theme.good : .white.opacity(0.75))
                    Crowns(opening: opening)
                    ProgressBar(moves: moves, hue: opening.hue)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(Theme.card(opening.hue), in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
        }
        .buttonStyle(.plain)
        .hoverHighlight()
    }
}
