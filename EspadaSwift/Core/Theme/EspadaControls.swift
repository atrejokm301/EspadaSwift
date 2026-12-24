import SwiftUI

/// Where a small control takes taps: at least 44 pt tall whatever its drawing's height, and
/// `sides` past its left and right edges (half of the gap to its neighbour, at most).
struct ComfortableHitArea: Shape {
    var sides: CGFloat = 0
    /// Also at least 44 pt wide, for a lone icon.
    var square = false

    private static let least: CGFloat = 44

    func path(in rect: CGRect) -> Path {
        let up = max(0, (Self.least - rect.height) / 2)
        let across = square ? max(sides, (Self.least - rect.width) / 2) : sides
        return Path(rect.insetBy(dx: -across, dy: -up))
    }
}

/// A solid accent button, a pill: the one thing to do in its place («Buscar», «Ir al pasaje»).
///
/// The system's prominent style always writes in white, which on True Dark's light blue is
/// 2.3:1 and on Pastel Yellow 3.7:1; this one takes the theme's own ink (`AppTheme.onAccent`).
struct EspadaSolidButtonStyle: ButtonStyle {
    /// Beside a search field: as tall as the field's text needs, and touched over 44 pt.
    var small = false

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, small: small)
    }

    private struct Label: View {
        let configuration: Configuration
        let small: Bool
        @Environment(ThemeManager.self) private var themes
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font((small ? Font.subheadline : .body).weight(.semibold))
                .foregroundStyle(themes.theme.onAccent)
                // At the largest text sizes a long label takes a second line, then shrinks:
                // «Abrir comentario» was cut short.
                .lineLimit(small ? 1 : 2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
                // Smaller for want of width only. Under a line of two rows rounding left it a hair less
                // height than it asked for, and «Buscar» shrank as far as it may.
                .fixedSize(horizontal: false, vertical: true)
                // Beside a search field, no wider than the system's small button was: the field
                // needs the room.
                .padding(.horizontal, small ? 9 : 18)
                .padding(.vertical, small ? 6 : 11)
                .background(themes.theme.accentFill, in: Capsule(style: .continuous))
                .opacity(configuration.isPressed ? 0.75 : (isEnabled ? 1 : 0.45))
                .comfortableTaps(sides: small ? 4 : 0)
        }
    }
}

extension ButtonStyle where Self == EspadaSolidButtonStyle {
    static var espadaSolid: EspadaSolidButtonStyle { EspadaSolidButtonStyle() }
    static var espadaSolidSmall: EspadaSolidButtonStyle { EspadaSolidButtonStyle(small: true) }
}

extension AppTheme {
    /// A search field's hint, in an ink that reads: the system's own grey is 1.7:1 on these
    /// themes, and «H3068 / G25…» is the only word on what the field takes.
    func prompt(_ text: String) -> Text { Text(text).foregroundStyle(secondaryText) }
}

/// The search field of a panel (the books, the versions): a capsule, as tall as a circle beside it.
struct PanelSearchField: View {
    @Environment(ThemeManager.self) private var themes
    @Binding var text: String
    let prompt: String
    /// On a panel of glass (`espadaGlassPanel`).
    var glass = false
    /// Whether it is being written in, for a panel that goes on to something else.
    var focus: FocusState<Bool>.Binding?

    @FocusState private var ownFocus: Bool

    var body: some View {
        let shape = Capsule(style: .continuous)
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(themes.theme.secondaryText)
            TextField("Buscar", text: $text, prompt: themes.theme.prompt(prompt))
                .focused(focus ?? $ownFocus)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(themes.theme.primaryText)
            if !text.isEmpty {
                ClearFieldButton { text = "" }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .background {
            if glass {
                Color.clear.espadaGlassChoice(shape, isField: true)
            } else {
                shape.fill(themes.theme.card).strokeBorder(themes.theme.hairline, lineWidth: 1)
            }
        }
    }
}

/// ⓧ at the end of a search field. The bare symbol was a 20 pt target and had no name.
struct ClearFieldButton: View {
    @Environment(ThemeManager.self) private var themes
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(themes.theme.secondaryText)
                .comfortableTaps(square: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Borrar búsqueda")
    }
}

/// Equal columns side by side, or one under the other as soon as a column could not hold its
/// content on one line: a word is never broken in half to keep the columns.
struct ColumnsOrStack: Layout {
    var spacing: CGFloat = 12
    /// Between them when stacked.
    var stackedSpacing: CGFloat = 12

    /// The width of each column, or nil when they have to stand one under the other.
    func columnWidth(for width: CGFloat, ideals: [CGFloat]) -> CGFloat? {
        guard !ideals.isEmpty, width.isFinite else { return nil }
        let column = (width - spacing * CGFloat(ideals.count - 1)) / CGFloat(ideals.count)
        return ideals.allSatisfy { $0 <= column + 0.5 } ? column : nil
    }

    /// What a phrase in a headline (bold, serif) asks of its column: its longest word, for it wraps
    /// there. nil for a word alone, which stays on one line and asks for itself.
    static func ideal(ofPhrase text: String, size: CGFloat) -> CGFloat? {
        let words = text.split(separator: " ")
        guard words.count > 1 else { return nil }
        let bold = UIFont.systemFont(ofSize: size, weight: .bold)
        let font = bold.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? bold
        return words.map { (String($0) as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 1 }.max()
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified).width }
        guard let width = proposal.width, width.isFinite else {
            // Asked for its natural size: side by side, each as wide as the widest.
            let column = ideals.max() ?? 0
            let heights = subviews.map { $0.sizeThatFits(.init(width: column, height: nil)).height }
            return CGSize(
                width: column * CGFloat(ideals.count) + spacing * CGFloat(max(0, ideals.count - 1)),
                height: heights.max() ?? 0
            )
        }
        if let column = columnWidth(for: width, ideals: ideals) {
            let heights = subviews.map { $0.sizeThatFits(.init(width: column, height: nil)).height }
            return CGSize(width: width, height: heights.max() ?? 0)
        }
        let heights = subviews.map { $0.sizeThatFits(.init(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + stackedSpacing * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified).width }
        if let column = columnWidth(for: bounds.width, ideals: ideals) {
            var x = bounds.minX
            for subview in subviews {
                subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: .init(width: column, height: nil))
                x += column + spacing
            }
            return
        }
        var y = bounds.minY
        for subview in subviews {
            let proposal = ProposedViewSize(width: bounds.width, height: nil)
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: proposal)
            y += subview.sizeThatFits(proposal).height + stackedSpacing
        }
    }
}

/// Two things at the two ends of a line, their last lines level; or the second under the first where
/// the line does not hold both whole: a Strong number in pieces reads as three others.
struct EndsOrStack: Layout {
    /// Between them at the least.
    var spacing: CGFloat = 14
    /// Between them when stacked.
    var stackedSpacing: CGFloat = 8

    private func areAtTheEnds(_ subviews: Subviews, in width: CGFloat) -> Bool {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        return widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1)) <= width + 0.5
    }

    private func line(_ subviews: Subviews) -> (height: CGFloat, baseline: CGFloat) {
        let all = subviews.map { $0.dimensions(in: .unspecified) }
        let baseline = all.map { $0[VerticalAlignment.lastTextBaseline] }.max() ?? 0
        return (baseline + (all.map { $0.height - $0[VerticalAlignment.lastTextBaseline] }.max() ?? 0), baseline)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let natural = subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1))
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? natural
        if areAtTheEnds(subviews, in: width) { return CGSize(width: width, height: line(subviews).height) }
        let heights = subviews.map { $0.sizeThatFits(.init(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + stackedSpacing * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if areAtTheEnds(subviews, in: bounds.width) {
            let baseline = bounds.minY + line(subviews).baseline
            for (i, subview) in subviews.enumerated() {
                let size = subview.dimensions(in: .unspecified)
                let x = i == 0 ? bounds.minX : bounds.maxX - size.width
                subview.place(at: CGPoint(x: x, y: baseline - size[VerticalAlignment.lastTextBaseline]), proposal: .unspecified)
            }
            return
        }
        var y = bounds.minY
        for subview in subviews {
            let proposal = ProposedViewSize(width: bounds.width, height: nil)
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: proposal)
            y += subview.sizeThatFits(proposal).height + stackedSpacing
        }
    }
}

extension View {
    /// The title of a list's section, which stays at the top while its rows pass under it: solid
    /// from edge to edge, or the two print over each other. (The list has a band of its own there,
    /// paler than the panel; on the closed Duo it came out past the title, in the column kept
    /// clear at the right.)
    func espadaPinnedTitle(over background: Color) -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background.padding(.horizontal, -120))
            .listRowInsets(EdgeInsets())
    }

    /// Taps reach 44 pt (`ComfortableHitArea`); what VoiceOver outlines stays the drawing.
    func comfortableTaps(sides: CGFloat = 0, square: Bool = false) -> some View {
        contentShape(.interaction, ComfortableHitArea(sides: sides, square: square))
            .contentShape(.accessibility, Rectangle())
    }

    /// For what stands in a circle of a fixed size: on one line, and growing with the reader's
    /// text size only as far as the circle holds it. A tool drawn so shows itself large under a
    /// held finger (`accessibilityShowsLargeContentViewer`), as the system's own bars do.
    func fitsFixedCircle() -> some View {
        lineLimit(1)
            .minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// A short title: over two lines at most, and smaller before a word of it is broken in half
    /// (a narrow panel at the largest text sizes: «Tama-ño del texto»).
    func wholeWords() -> some View {
        lineLimit(2).minimumScaleFactor(0.5)
    }

    /// A headline that is one word stays on one line, a little smaller if it must; a phrase wraps.
    func wholeWord(_ text: String) -> some View {
        lineLimit(text.contains(" ") ? nil : 1).minimumScaleFactor(0.5)
    }
}
