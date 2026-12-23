import SwiftUI

/// How the open book is dressed on the iPhone Duo's inner display: its pages, its chapter
/// opening, its heads and its foot. The text, its size and the tools are the same in all.
enum BookLook: String, CaseIterable, Identifiable, Sendable {
    /// Two columns on the theme's plain background, as the book was before it had looks.
    case actual
    /// An open book on a table: paper, shade towards the spine, and at the outer edges the
    /// leaves read and to read, thicker on one side as the book goes on.
    case papel
    /// Two panes over a soft glow of the theme's colour, the tools in one glass capsule.
    case cristal
    /// A printed page: a rule at the spine, the chapter's number large and in colour, the
    /// verses' numbers too.
    case imprenta

    static let storageKey = "espada.bookLook"

    /// The look of the book until one is chosen.
    static let standard: BookLook = .cristal

    var id: String { rawValue }

    var label: String {
        switch self {
        // Not «Actual»: with another look chosen, that reads as «the one in use».
        case .actual: return "Sencillo"
        case .papel: return "Papel"
        case .cristal: return "Cristal"
        case .imprenta: return "Imprenta"
        }
    }

    /// The page is a surface of its own, with an edge the text keeps clear of.
    var hasPageEdges: Bool { self == .papel || self == .cristal }

    /// Room between a page's outer edge and its text; without edges, between the text and the
    /// tools (`BookSpreadGeometry.insetClearance`).
    var outerClearance: CGFloat { hasPageEdges ? 22 : BookSpreadGeometry.insetClearance }

    /// How far a page's running head stands below its usual place: on a drawn page it was
    /// 9 pt from the paper's edge, as if trimmed.
    var headDrop: CGFloat { hasPageEdges ? 7 : 0 }

    /// How far the text may slide while a page turns; on a drawn page, never off it.
    var turnTravel: CGFloat? { hasPageEdges ? 18 : nil }

    /// Colour for the verses' numbers and the section titles.
    var coloursNumbers: Bool { self == .imprenta }
}

extension EnvironmentValues {
    /// The look of the book a verse is drawn in; `.actual` in the scrolling list.
    @Entry var bookLook: BookLook = .actual
}

extension AppTheme {
    /// The table under an open paper book: the page's own colour, a few shades deeper.
    var bookTable: Color {
        usesDarkChrome ? .black : background.mix(with: accent, by: 0.13).mix(with: primaryText, by: 0.05)
    }

    /// The paper: a little lighter than the canvas; at night, just off black.
    var bookPaper: Color { usesDarkChrome ? Color(white: 0.085) : card }

    /// What shades the paper towards the spine: the theme's ink, so the shade has its hue.
    fileprivate var bookShade: Color { usesDarkChrome ? .black : primaryText }
}

// MARK: - The pages

/// The open book's pages, behind the Bible screen. A view of its own: a page turn moves the
/// progress they show, and that redraws them alone, not the screen and every verse on it.
struct BookPagesLayer: View {
    let state: BookReaderState
    @AppStorage(BookLook.storageKey) private var look = BookLook.standard

    var body: some View {
        if let geometry = state.pageGeometry {
            // The pages are laid from the window's corner: something that fills the window
            // holds them there (alone, their fixed size was centred in the safe area).
            Color.clear
                .overlay(alignment: .topLeading) {
                    BookPages(look: look, geometry: geometry, progress: state.bookProgress)
                }
                .ignoresSafeArea()
        }
    }
}

/// What lies under the two columns of text. It stays still while a page turns: only the text
/// dissolves.
struct BookPages: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let look: BookLook
    let geometry: BookSpreadGeometry
    /// How far into the book the spread is, 0…1.
    let progress: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch look {
            case .actual: EmptyView()
            case .papel: paper
            case .cristal: glass
            case .imprenta: print
            }
        }
        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Papel

    private var paper: some View {
        let theme = themes.theme
        let left = geometry.leftPage(for: .papel)
        let right = geometry.rightPage(for: .papel)
        let book = left.union(right)
        return ZStack(alignment: .topLeading) {
            theme.bookTable
            // The leaves under the page on top, a sliver of each showing at the outer edges.
            ForEach((1...Self.leaves(read: progress).left).reversed(), id: \.self) { n in
                leaf(left, by: -CGFloat(n) * Self.leafStep, depth: n)
            }
            ForEach((1...Self.leaves(read: progress).right).reversed(), id: \.self) { n in
                leaf(right, by: CGFloat(n) * Self.leafStep, depth: n)
            }
            RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
                .fill(theme.bookPaper)
                .frame(width: book.width, height: book.height)
                .overlay {
                    if theme.usesDarkChrome {
                        RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                    }
                }
                .offset(x: book.minX, y: book.minY)
            spineShade(book)
        }
    }

    /// Never fewer than one leaf a side, never more than four.
    static func leaves(read progress: Double) -> (left: Int, right: Int) {
        let read = min(1, max(0, progress))
        let left = 1 + Int((read * 3).rounded())
        return (left, 5 - left)
    }

    private static let leafStep: CGFloat = 2

    private func leaf(_ page: CGRect, by dx: CGFloat, depth: Int) -> some View {
        let theme = themes.theme
        return RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
            .fill(theme.bookPaper.mix(with: theme.usesDarkChrome ? .white : theme.primaryText, by: depth.isMultiple(of: 2) ? 0.07 : 0.17))
            .frame(width: page.width, height: page.height - CGFloat(depth) * 3)
            .offset(x: page.minX + dx, y: page.minY + CGFloat(depth) * 1.5)
            .shadow(color: .black.opacity(depth == 1 && !theme.usesDarkChrome ? 0.10 : 0), radius: 10, y: 5)
    }

    /// The paper curves down into the spine: darkest at the fold, gone within a finger's width.
    private func spineShade(_ book: CGRect) -> some View {
        let shade = themes.theme.bookShade
        let strength = themes.theme.usesDarkChrome ? 2.6 : 1.0
        let reach: CGFloat = 52
        let falling: [Gradient.Stop] = [(0, 0), (0.42, 0.015), (0.70, 0.045), (0.88, 0.09), (0.97, 0.15), (1, 0.21)].map {
            .init(color: shade.opacity(min(1, $0.1 * strength)), location: $0.0)
        }
        return HStack(spacing: 0) {
            LinearGradient(stops: falling, startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: falling, startPoint: .trailing, endPoint: .leading)
        }
        .frame(width: reach * 2, height: book.height)
        .offset(x: geometry.spineX - reach, y: book.minY)
    }

    // MARK: Cristal

    private var glass: some View {
        ZStack(alignment: .topLeading) {
            glow
            pane(geometry.leftPage(for: .cristal))
            pane(geometry.rightPage(for: .cristal))
        }
    }

    private var glow: some View {
        let theme = themes.theme
        let dark = theme.usesDarkChrome
        let base: Color = dark ? .black : theme.background
        // The accent, and its neighbours on either side of the colour wheel.
        let a = base.mix(with: theme.accent, by: dark ? 0.52 : 0.32)
        let b = base.mix(with: theme.accent.hueShifted(by: 0.09), by: dark ? 0.44 : 0.28)
        let c = base.mix(with: theme.accent.hueShifted(by: -0.10), by: dark ? 0.40 : 0.26)
        return MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.46, 0.55], [1, 0.45],
                [0, 1], [0.55, 1], [1, 1],
            ],
            colors: [
                a, base, b,
                base.mix(with: a, by: 0.5), b, base.mix(with: c, by: 0.6),
                c, a, b,
            ]
        )
    }

    private func pane(_ page: CGRect) -> some View {
        let theme = themes.theme
        let dark = theme.usesDarkChrome
        let shape = RoundedRectangle(cornerRadius: EspadaShape.panelCorner + 4, style: .continuous)
        let fill = dark ? Color(white: 0.055) : theme.card
        return shape
            .fill(fill.opacity(reduceTransparency ? 1 : (dark ? 0.84 : 0.86)))
            .overlay {
                // Light catches the upper edge.
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(dark ? 0.32 : 0.95), .white.opacity(dark ? 0.06 : 0.35)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            }
            .frame(width: page.width, height: page.height)
            .shadow(color: theme.accent.opacity(dark ? 0.0 : 0.20), radius: 16, y: 7)
            .offset(x: page.minX, y: page.minY)
    }

    // MARK: Imprenta

    /// The rule at the spine, fading at both ends.
    private var print: some View {
        let top = geometry.leftColumn.minY
        let height = geometry.leftColumn.height
        let ink = themes.theme.accent.opacity(themes.theme.usesDarkChrome ? 0.55 : 0.40)
        return LinearGradient(
            stops: [
                .init(color: ink.opacity(0), location: 0), .init(color: ink, location: 0.08),
                .init(color: ink, location: 0.92), .init(color: ink.opacity(0), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        .frame(width: 1, height: height)
        .offset(x: geometry.spineX - 0.5, y: top)
    }
}

// MARK: - A look in small

/// A small picture of the open book in a look, for the choice between them: the pages as they
/// are drawn (`BookPages`), bars for the lines, and the chapter's opening as the look sets it.
struct BookLookPicture: View {
    @Environment(ThemeManager.self) private var themes
    let look: BookLook

    /// Drawn at this size and shrunk to the room there is, with enough of the table round the
    /// book to see that it lies on one.
    private static let size = CGSize(width: 700, height: 500)
    private var geometry: BookSpreadGeometry {
        var geometry = BookSpreadGeometry.make(
            size: Self.size, leadingInset: 38, trailingInset: 38, topInset: 0, bottomInset: 0,
            fold: nil, fontSize: 24, outerClearance: look.outerClearance
        )
        geometry.pageMargin = 40
        return geometry
    }

    var body: some View {
        let geometry = geometry
        GeometryReader { room in
            ZStack(alignment: .topLeading) {
                themes.theme.background
                BookPages(look: look, geometry: geometry, progress: 0.45)
                VStack(alignment: .leading, spacing: 30) {
                    opening
                    verse([1, 0.94, 0.55])
                    verse([1, 0.72])
                }
                .frame(width: geometry.leftColumn.width, alignment: .topLeading)
                .offset(x: geometry.leftColumn.minX, y: 76)
                VStack(alignment: .leading, spacing: 30) {
                    verse([1, 0.96, 0.80])
                    verse([1, 0.92, 0.98, 0.45])
                    verse([1, 0.64])
                }
                .frame(width: geometry.rightColumn.width, alignment: .topLeading)
                .offset(x: geometry.rightColumn.minX, y: 92)
            }
            .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
            .scaleEffect(room.size.width / Self.size.width, anchor: .topLeading)
        }
        .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var opening: some View {
        let coloured = look == .cristal || look == .imprenta
        let number = Text(verbatim: "8")
            .font(.system(size: 92, weight: coloured ? .bold : .regular))
            .foregroundStyle(coloured ? themes.theme.accentInk : themes.theme.primaryText)
            .frame(height: 78)
        let rule = Capsule().fill(themes.theme.accent.opacity(0.55)).frame(height: 5)
        if look == .imprenta {
            HStack(spacing: 18) { number; rule }
        } else {
            HStack(spacing: 18) {
                if look == .papel { rule.frame(width: 44) }
                number
                if look == .papel { rule.frame(width: 44) }
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// A verse's lines, each a share of the column's width.
    private func verse(_ lines: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            ForEach(lines.indices, id: \.self) { i in
                Capsule()
                    .fill(themes.theme.primaryText.opacity(0.38))
                    .frame(width: geometry.leftColumn.width * lines[i], height: 11)
            }
        }
    }
}

private extension Color {
    /// The same colour turned round the colour wheel (`turns`: 1 is the whole way).
    func hueShifted(by turns: Double) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(self).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else { return self }
        let turned = (Double(hue) + turns).truncatingRemainder(dividingBy: 1)
        return Color(hue: turned < 0 ? turned + 1 : turned, saturation: saturation, brightness: brightness, opacity: alpha)
    }
}

// MARK: - Chapter opener

/// The top of a chapter's first page.
struct BookChapterOpener: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.bookLook) private var look

    let bookName: String
    let chapter: Int

    private var size: CGFloat { CGFloat(themes.bodyFontSize) }

    var body: some View {
        Group {
            switch look {
            case .actual: centred(number: .regular, tint: themes.theme.primaryText)
            case .papel: papel
            case .cristal: centred(number: .bold, tint: themes.theme.accentInk)
            case .imprenta: imprenta
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(bookName), capítulo \(chapter)")
        .accessibilityAddTraits(.isHeader)
    }

    private var name: some View {
        Text(bookName)
            .font(BibleFont.semiBold(size: max(11, size * 0.55), family: themes.readingFontFamily))
            .textCase(.uppercase)
            .tracking(2)
            .foregroundStyle(themes.theme.secondaryText)
    }

    private enum Weight { case regular, bold }

    /// The book in small capitals over a large chapter number, as a book opens a chapter.
    private func centred(number weight: Weight, tint: Color) -> some View {
        VStack(spacing: size * 0.1) {
            name
            Text("\(chapter)")
                .font(weight == .bold
                    ? BibleFont.bold(size: size * 2.2, family: themes.readingFontFamily)
                    : BibleFont.body(size: size * 2.2, family: themes.readingFontFamily))
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, size * 0.2)
        .padding(.bottom, size * 0.5)
    }

    /// The number between two short rules.
    private var papel: some View {
        VStack(spacing: size * 0.12) {
            name
            HStack(spacing: size * 0.6) {
                rule
                Text("\(chapter)")
                    .font(BibleFont.body(size: size * 2.2, family: themes.readingFontFamily))
                    .foregroundStyle(themes.theme.primaryText)
                rule
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, size * 0.2)
        .padding(.bottom, size * 0.5)
    }

    private var rule: some View {
        Capsule().fill(themes.theme.accent.opacity(0.55)).frame(width: size * 1.7, height: 1.5)
    }

    /// The number large and in colour at the margin, the book's name and a rule beside it.
    private var imprenta: some View {
        HStack(alignment: .center, spacing: size * 0.55) {
            Text("\(chapter)")
                .font(BibleFont.bold(size: size * 2.7, family: themes.readingFontFamily))
                .foregroundStyle(themes.theme.accentInk)
                .lineLimit(1)
            VStack(alignment: .leading, spacing: size * 0.32) {
                name
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                Capsule().fill(themes.theme.accent.opacity(0.5)).frame(height: 1.5)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, ReadingMetrics.rowInset(fontSize: themes.bodyFontSize))
        .padding(.bottom, size * 0.35)
    }
}
