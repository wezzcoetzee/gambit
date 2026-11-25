import OpeningKit
import SwiftUI

enum Theme {
    static let accent = Color(red: 0.90, green: 0.76, blue: 0.35)
    static let dim = Color(white: 0.62)
    static let line = Color(white: 0.17)
    static let good = Color(red: 0.50, green: 0.82, blue: 0.55)
    static let bad = Color(red: 0.88, green: 0.45, blue: 0.42)
    static let lightSquare = Color(white: 0.56)
    static let darkSquare = Color(white: 0.28)
}

/// Board beside the panel when the window is wide, board above it when it is tall.
struct AdaptiveSplit<Board: View, Panel: View>: View {
    @ViewBuilder let board: Board
    @ViewBuilder let panel: Panel

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            let layout = wide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                : AnyLayout(VStackLayout(spacing: 14))
            layout {
                board.frame(
                    maxWidth: wide ? min(geometry.size.height, geometry.size.width * 0.6) : .infinity,
                    maxHeight: wide ? .infinity : geometry.size.height * 0.52,
                    alignment: .top
                )
                panel.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(16)
        .background(.black)
    }
}

/// A move with its explanation, as shown under the board.
struct MoveNote: View {
    let label: String
    let node: MoveNode

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label).foregroundStyle(Theme.dim)
                Text(node.san).fontWeight(.semibold)
                if let name = node.name { Text(name).foregroundStyle(Theme.accent) }
            }
            Text(node.why)
            if let trap = node.trap {
                Text("Trap: \(trap)").foregroundStyle(Theme.bad)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PlanCard: View {
    let plan: Plan

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(plan.title).font(.headline).foregroundStyle(Theme.accent)
            ForEach(plan.ideas, id: \.self) { idea in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").foregroundStyle(Theme.dim)
                    Text(idea)
                }
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MoveList: View {
    let path: [MoveNode]

    var body: some View {
        Text(path.isEmpty ? "Start position" : path.notation)
            .font(.footnote.monospaced())
            .foregroundStyle(Theme.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BoxButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .foregroundStyle(primary ? .black : .white)
            .background(primary ? Color.white : Color.clear)
            .overlay(Rectangle().strokeBorder(primary ? Color.white : Color(white: 0.35)))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
            .contentShape(Rectangle())
    }
}
