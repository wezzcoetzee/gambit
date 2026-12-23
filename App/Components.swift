import OpeningKit
import SwiftUI

enum Theme {
    /// Gold means "needs you": due moves, Review, and the board's highlights.
    static let accent = Color(red: 0.90, green: 0.76, blue: 0.35)
    static let dim = Color(white: 0.62)
    static let line = Color(white: 0.17)
    /// Raised panels such as the plan card, one step up from the black background.
    static let surface = Color(white: 0.09)
    static let good = Color(red: 0.50, green: 0.82, blue: 0.55)
    static let bad = Color(red: 0.88, green: 0.45, blue: 0.42)

    /// An opening's colour for bars, icons and outlines on dark backgrounds.
    static func tint(_ hue: Double) -> Color { Color(hue: hue, saturation: 0.5, brightness: 0.95) }

    /// The card behind an opening: its colour, dark enough for white text.
    static func card(_ hue: Double) -> LinearGradient {
        LinearGradient(
            colors: [Color(hue: hue, saturation: 0.6, brightness: 0.30), Color(hue: hue, saturation: 0.55, brightness: 0.15)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }
}

/// The board's squares. Dark squares stay light enough for black pieces to keep 3:1 on them.
enum BoardTheme: String, CaseIterable {
    /// Every opening gets its own colour, which helps tell them apart from memory.
    case opening, slate, forest, walnut

    struct Colors {
        let light: Color
        let dark: Color
    }

    static let settingKey = "boardTheme"

    var name: String { self == .opening ? "Opening's colour" : rawValue.capitalized }

    func colors(hue: Double) -> Colors {
        switch self {
        case .opening: Colors(light: Color(hue: hue, saturation: 0.09, brightness: 0.93), dark: Color(hue: hue, saturation: 0.34, brightness: 0.70))
        case .slate: Colors(light: Color(red: 0.80, green: 0.82, blue: 0.85), dark: Color(red: 0.50, green: 0.55, blue: 0.61))
        case .forest: Colors(light: Color(red: 0.93, green: 0.93, blue: 0.82), dark: Color(red: 0.46, green: 0.59, blue: 0.34))
        case .walnut: Colors(light: Color(red: 0.94, green: 0.85, blue: 0.71), dark: Color(red: 0.71, green: 0.53, blue: 0.39))
        }
    }
}

extension Font {
    /// Explanations and status detail. Mac text styles run a size smaller, so it uses body there.
    static var panel: Font {
        #if os(macOS)
        .body
        #else
        .callout
        #endif
    }

    /// Buttons, move chips and row details. Mac has no Dynamic Type and its subheadline is 11pt, so
    /// it uses body there.
    static var control: Font {
        #if os(macOS)
        .body
        #else
        .subheadline
        #endif
    }

    /// Small print under the panel's text.
    static var panelSmall: Font {
        #if os(macOS)
        .callout
        #else
        .footnote
        #endif
    }
}

/// "3." before White's move and "3..." before Black's, for the move at index `ply` of a line.
func moveNumber(ply: Int) -> String {
    "\(ply / 2 + 1)" + (ply.isMultiple(of: 2) ? "." : "...")
}

/// A move in words for VoiceOver, which would otherwise spell out the notation: "Nxe5+" becomes
/// "knight takes e5, check", "O-O" becomes "castles kingside".
func spokenMove(_ san: String) -> String {
    let pieces: [Character: String] = ["K": "king", "Q": "queen", "R": "rook", "B": "bishop", "N": "knight"]
    let check = san.hasSuffix("#") ? ", checkmate" : san.hasSuffix("+") ? ", check" : ""
    var text = san.trimmingCharacters(in: CharacterSet(charactersIn: "+#!?"))
    switch text {
    case "O-O-O": return "castles queenside" + check
    case "O-O": return "castles kingside" + check
    default: break
    }
    if let equals = text.firstIndex(of: "="), let piece = text[equals...].dropFirst().first.flatMap({ pieces[$0] }) {
        text = String(text[..<equals]) + " promotes to " + piece
    }
    if let first = text.first, let piece = pieces[first] {
        text = piece + " " + text.dropFirst()
    }
    return text.replacingOccurrences(of: "x", with: " takes ").split(separator: " ").joined(separator: " ") + check
}

/// The board with a panel of scrolling content and a row of actions.
///
/// Wide: board and panel side by side, grouped and centred, the panel as tall as the board so its
/// actions line up with the board's bottom edge, whenever that gives a bigger board than stacking.
/// Tall: board above the panel, the same width. At accessibility text sizes the board scrolls with the
/// content instead of sharing the screen, so the text stays readable and the board stays playable.
struct BoardScreen<Board: View, Content: View, Actions: View>: View {
    /// Changes with the position, which scrolls back to the top of the content.
    let scrollKey: String
    /// At accessibility sizes, how far down the board (0 top, 1 bottom) a move scrolls to: the top
    /// of the rows worth keeping in view, such as the last move's.
    var focus: CGFloat = 0
    @ViewBuilder let board: Board
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    @Environment(\.dynamicTypeSize) private var typeSize
    private let spacing: CGFloat = 28
    private let panelWidth: ClosedRange<CGFloat> = 300...460

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let wideSide = max(min(size.height, size.width - spacing - panelWidth.lowerBound), 0)
            let tallSide = min(size.width, size.height * 0.52)
            if typeSize.isAccessibilitySize {
                // In landscape the board leaves room to see that text follows.
                let side = min(size.width, size.height * (size.width > size.height ? 0.7 : 1))
                panel(above: board
                    .frame(width: side, height: side)
                    // A move scrolls here, keeping the focus rows in view above the explanation.
                    .overlay(alignment: .top) {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: side * focus)
                            Color.clear.frame(height: 1).id(Self.peek)
                        }
                    }
                    .frame(maxWidth: .infinity))
            } else {
                // One layout that switches, so a rotation or resize keeps the board and panel state.
                let wide = size.width > size.height && wideSide > tallSide
                let side = wide ? wideSide : tallSide
                let layout = wide
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
                    : AnyLayout(VStackLayout(spacing: 14))
                layout {
                    board.frame(width: side, height: side)
                    panel(above: EmptyView())
                        .frame(width: wide ? min(panelWidth.upperBound, size.width - side - spacing) : side, height: wide ? side : nil)
                }
                .frame(width: size.width, height: size.height, alignment: wide ? .center : .top)
            }
        }
        .padding(16)
        .background(.black)
    }

    /// The scrolling content and the actions. `header` scrolls above the content; a position
    /// change scrolls to the header's peek point if it has one, otherwise to the content.
    private func panel(above header: some View) -> some View {
        VStack(spacing: 12) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 16) {
                        header
                        VStack(alignment: .leading, spacing: 16) { content }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(Self.top)
                    }
                }
                .scrollIndicators(.visible)
                .scrollIndicatorsFlash(onAppear: true)
                .scrollIndicatorsFlash(trigger: scrollKey)
                // Room under the last line, so the fade never covers it once scrolled to the end.
                .contentMargins(.bottom, Self.fade, for: .scrollContent)
                .mask {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.fade)
                    }
                }
                .onChange(of: scrollKey) {
                    proxy.scrollTo(typeSize.isAccessibilitySize ? Self.peek : Self.top, anchor: .top)
                }
            }
            ActionRow { actions }
        }
    }

    private static var top: String { "top" }
    private static var peek: String { "peek" }
    private static var fade: CGFloat { 20 }
}

/// A small uppercase label that opens a section of the panel.
struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .textCase(.uppercase)
            .font(Self.font)
            .tracking(0.8)
            .foregroundStyle(Theme.dim)
            // Labels guide the eye; past this size they would compete with the content.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityAddTraits(.isHeader)
    }

    /// Caption on iOS. Mac has no Dynamic Type and its caption is 10pt, so callout there.
    private static var font: Font {
        #if os(macOS)
        .callout.weight(.semibold)
        #else
        .caption.weight(.semibold)
        #endif
    }
}

/// A move with its explanation, as shown under the board: "They played 1...e5", then why.
struct MoveNote: View {
    /// Who played it, such as "You played".
    let label: String
    /// The move's index in the line, for its move number.
    let ply: Int
    let node: MoveNode
    /// The opening's name, left out when the move carries the same one.
    var opening: String?

    private var name: String? { node.name == opening ? nil : node.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(Text(label).foregroundStyle(Theme.dim)) \(Text(moveNumber(ply: ply) + node.san).fontWeight(.semibold))\(Text(name.map { "  \($0)" } ?? "").foregroundStyle(Theme.dim))")
            Text(node.why)
            if let trap = node.trap {
                Text("Trap: \(trap)").foregroundStyle(Theme.bad)
            }
        }
        .font(.panel)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    /// What VoiceOver reads for this note, and announces when the move is played.
    var spoken: String {
        ["\(label) \(spokenMove(node.san))", name, node.why, node.trap.map { "Trap: \($0)" }].compactMap { $0 }.joined(separator: ". ")
    }
}

struct PlanCard: View {
    let plan: Plan

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("The plan")
            Text(plan.title).font(.headline)
            ForEach(plan.ideas, id: \.self) { idea in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").foregroundStyle(Theme.dim).accessibilityHidden(true)
                    Text(idea)
                }
            }
        }
        .font(.panel)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: .rect(cornerRadius: 12))
    }
}

/// An opening's progress: settled moves in its colour (green once the whole opening is learned and
/// nothing is due), moves due for review as a gold segment after them.
struct ProgressBar: View {
    let moves: [MoveNode]
    let hue: Double
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        let due = progress.count(.due, in: moves)
        let settled = moves.filter { progress.isLearned($0) && progress.status(of: $0) != .due }.count
        let complete = !moves.isEmpty && settled == moves.count
        GeometryReader { geometry in
            let unit = geometry.size.width / CGFloat(max(moves.count, 1))
            HStack(spacing: 0) {
                Rectangle().fill(complete ? Theme.good : Theme.tint(hue)).frame(width: unit * CGFloat(settled))
                Rectangle().fill(Theme.accent).frame(width: unit * CGFloat(due))
                Spacer(minLength: 0)
            }
            .background(.white.opacity(0.14))
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// "Learned" with a check, the same wherever a line or opening is finished. Compact shows the
/// check alone, for tight columns. Never wraps.
struct LearnedBadge: View {
    var compact = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.circle.fill")
            if !compact { Text("Learned") }
        }
        .foregroundStyle(Theme.good)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Learned")
    }
}

/// The line so far, in one row that scrolls sideways and keeps the latest move in view. With
/// `onSelect`, "Start" and every move are buttons that go back to that position; `onSelect` gets
/// the number of moves to keep.
struct MoveList: View {
    let path: [MoveNode]
    var onSelect: ((Int) -> Void)?

    var body: some View {
        if path.isEmpty {
            EmptyView()
        } else if let onSelect {
            // Chips bring their own side padding.
            row(leading: 0) {
                chip("Start", spoken: "Start position", current: false) { onSelect(0) }.id(0)
                ForEach(Array(path.enumerated()), id: \.element.id) { ply, node in
                    chip(label(ply, node), spoken: spoken(ply, node), current: ply == path.count - 1) { onSelect(ply + 1) }
                        .padding(.leading, ply.isMultiple(of: 2) ? 8 : 0)
                        .id(ply + 1)
                }
            }
            // The chips' tap area is taller than they look; this keeps it from spacing out the panel.
            .padding(.vertical, -6)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Moves")
        } else {
            row(leading: Self.inset) {
                ForEach(Array(path.enumerated()), id: \.element.id) { ply, node in
                    Text(label(ply, node))
                        .font(.control.monospacedDigit())
                        .foregroundStyle(ply == path.count - 1 ? .white : Theme.dim)
                        .padding(.leading, ply == 0 ? 0 : ply.isMultiple(of: 2) ? 8 : 4)
                        .id(ply + 1)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Moves: " + path.enumerated().map { spoken($0, $1) }.joined(separator: ", "))
        }
    }

    /// The row reaches `inset` past the panel's edges, and the end fades sit in that overhang, so
    /// at rest they cover only padding. `leading` puts the first move on the panel's edge; the
    /// row scrolls to a spacer after the last move, so the current one clears the fade.
    private func row(leading: CGFloat, @ViewBuilder _ items: () -> some View) -> some View {
        let items = items()
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    items
                    Color.clear.frame(width: Self.inset, height: 1).id(Self.end)
                }
                .padding(.leading, leading)
            }
            .scrollIndicators(.hidden)
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: Self.inset)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Self.inset)
                }
            }
            .padding(.horizontal, -Self.inset)
            .onAppear { proxy.scrollTo(Self.end, anchor: .trailing) }
            .onChange(of: path) { proxy.scrollTo(Self.end, anchor: .trailing) }
        }
    }

    private static var inset: CGFloat { 7 }
    private static var end: String { "end" }

    /// "1.e4" for White's moves; Black's follow without a number, as in a score sheet.
    private func label(_ ply: Int, _ node: MoveNode) -> String {
        ply.isMultiple(of: 2) ? moveNumber(ply: ply) + node.san : node.san
    }

    private func spoken(_ ply: Int, _ node: MoveNode) -> String {
        "move \(ply / 2 + 1), \(node.mover.rawValue) \(spokenMove(node.san))"
    }

    /// A move to go back to. Only the current move is outlined; the rest read as plain text.
    private func chip(_ text: String, spoken: String, current: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return Button(action: action) {
            Text(text)
                .font(.control.monospacedDigit().weight(current ? .semibold : .regular))
                .foregroundStyle(current ? .white : Color(white: 0.8))
                .padding(.horizontal, 7)
                .padding(.vertical, 6)
                .background(current ? Theme.surface : .clear, in: shape)
                .overlay { if current { shape.strokeBorder(Color(white: 0.4)) } }
                // The chip is drawn smaller than it can be tapped.
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverHighlight()
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityHint(current ? "" : "Goes back to this position")
    }
}

/// What a drill tells the learner now: a short headline with an icon, then a plain explanation.
struct Status: Equatable {
    enum Tone { case neutral, waiting, good, bad, attention }

    var icon: String?
    var title: String
    var detail: String?
    var tone: Tone = .neutral
    /// The title for VoiceOver, when it has a move in it to say in words.
    var spokenTitle: String?

    var spoken: String { [spokenTitle ?? title, detail].compactMap { $0 }.joined(separator: ". ") }
}

struct StatusView: View {
    let status: Status

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let icon = status.icon { Image(systemName: icon) }
                Text(status.title)
            }
            .font(.headline)
            .foregroundStyle(color)
            if let detail = status.detail { Text(detail).font(.panel) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.spoken)
    }

    private var color: Color {
        switch status.tone {
        case .neutral: .white
        case .waiting: Theme.dim
        case .good: Theme.good
        case .bad: Theme.bad
        case .attention: Theme.accent
        }
    }
}

/// Buttons side by side while their labels fit on one line each, otherwise stacked. Always the
/// same height.
struct ActionRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }
            VStack(spacing: 8) { content }
        }
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.fillsRowHeight, true)
    }
}

extension EnvironmentValues {
    /// Set inside an ActionRow, so its buttons all grow to the tallest one.
    @Entry var fillsRowHeight = false
    /// The colour of the opening on screen, which its board takes on.
    @Entry var openingHue = 0.6
}

struct BoxButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.fillsRowHeight) private var fillsRowHeight

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .font(.control.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: fillsRowHeight ? .infinity : nil)
            .foregroundStyle(primary ? .black : .white)
            .background(primary ? Color.white : Theme.surface, in: shape)
            .overlay(shape.strokeBorder(primary ? Color.white : Color(white: 0.45)))
            // 0.55 keeps a disabled label such as "Shown" readable.
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.55)
            .contentShape(shape)
            .hoverHighlight()
    }
}

extension View {
    /// Pointer feedback: the system highlight on iPad, a slight brightening on Mac.
    func hoverHighlight(_ enabled: Bool = true) -> some View { modifier(HoverHighlight(enabled: enabled)) }

    /// A tooltip naming the keyboard shortcut, on Mac only. Elsewhere help text becomes the
    /// VoiceOver hint, which shouldn't read out keys.
    @ViewBuilder
    func shortcutHelp(_ text: String) -> some View {
        #if os(macOS)
        help(text)
        #else
        self
        #endif
    }
}

private struct HoverHighlight: ViewModifier {
    let enabled: Bool
    @State private var hovering = false

    func body(content: Content) -> some View {
        #if os(iOS)
        content.hoverEffect(.highlight, isEnabled: enabled)
        #else
        content.brightness(enabled && hovering ? 0.06 : 0).onHover { hovering = $0 }
        #endif
    }
}

/// Sparks that fly out once and are gone, for a clean run or a win.
struct Burst: View {
    let hue: Double
    @State private var flown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if !reduceMotion {
                ForEach(0..<22, id: \.self) { index in
                    let angle = Double(index) / 22 * 2 * .pi
                    let reach = 90 + Double(index * 37 % 60)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(hue: (hue + Double(index % 4) * 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 1))
                        .frame(width: 7, height: 12)
                        .rotationEffect(.degrees(flown ? Double(index * 71) : 0))
                        .offset(x: flown ? cos(angle) * reach * 1.6 : 0, y: flown ? sin(angle) * reach + 40 : 0)
                        .opacity(flown ? 0 : 1)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { withAnimation(.easeOut(duration: 1.1)) { flown = true } }
    }
}

/// The engine strengths beaten from an opening, as crowns.
struct Crowns: View {
    let opening: Opening
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        let beaten = Engine.Strength.allCases.filter { progress.hasBeaten($0, with: opening) }
        HStack(spacing: 3) {
            ForEach(Engine.Strength.allCases, id: \.self) { strength in
                Image(systemName: beaten.contains(strength) ? "crown.fill" : "crown")
                    .foregroundStyle(beaten.contains(strength) ? Theme.accent : .white.opacity(0.35))
            }
        }
        .font(.caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beaten.isEmpty ? "No engine beaten yet" : "Beaten: " + beaten.map(\.name).joined(separator: ", "))
    }
}

extension Engine.Strength {
    var name: String { rawValue.capitalized }

    var blurb: String {
        switch self {
        case .casual: "Makes human mistakes. The coach warns you before a blunder."
        case .club: "Sees simple tactics. The coach still has your back."
        case .strong: "Thinks as hard as it can. No warnings."
        }
    }
}
