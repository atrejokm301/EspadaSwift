import SwiftUI

/// Where the reader is, in three parts that open each on its own: the book, its chapter and the
/// verse («Lucas», «1», «v3»). It was one button that always began at the books: another chapter
/// of the same book went back through them, and a verse could not be chosen at all (Kevin,
/// 2026-12-22).
struct PassageControl: View {
    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.espadaWideWindow) private var wideWindow

    /// Across the bar over the list, or down the book's tool rail.
    let axis: Axis
    var onOpen: (() -> Void)? = nil

    enum Part { case book, chapter, verse }
    @State private var open: Part?

    var body: some View {
        Group {
            if axis == .vertical {
                VStack(spacing: 0) { parts(name: abbreviation, atLeast: BookToolRail.textCircle) }
                    .padding(.vertical, 3)
                    .frame(width: BookToolRail.textCircle)
            } else {
                // «Ro» where «Romanos» does not fit (the Duo closed cut it to «Romano…»), then
                // as wide as the room lets each part be, and «Sal | 119 | v150» as wide as its text.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) { parts(name: BibleBooks.name(for: session.book), atLeast: 44) }
                    HStack(spacing: 0) { parts(name: abbreviation, atLeast: 44) }
                    HStack(spacing: 0) { parts(name: abbreviation, atLeast: 38) }
                    HStack(spacing: 0) { parts(name: abbreviation, atLeast: 32) }
                    // With very large text, at its usual size rather than cut («v1…»); and on the
                    // narrowest iPhones all three a little smaller, not the last one alone.
                    HStack(spacing: 0) { parts(name: abbreviation, atLeast: 32) }
                        .dynamicTypeSize(.large)
                    HStack(spacing: 0) { parts(name: abbreviation, atLeast: 32) }
                        .font(.footnote.weight(.semibold))
                        .dynamicTypeSize(.large)
                }
                .padding(.horizontal, 3)
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(themes.theme.background)
        .background(Capsule(style: .continuous).fill(themes.theme.primaryText))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pasaje")
    }

    @ViewBuilder
    private func parts(name: String, atLeast width: CGFloat) -> some View {
        part(.book, name, says: "Elegir libro: \(BibleBooks.name(for: session.book))", atLeast: width)
        divider
        part(.chapter, "\(session.chapter)", says: "Elegir capítulo: \(session.chapter)", atLeast: width)
        divider
        part(.verse, "v\(session.verse)", says: "Elegir versículo: \(session.verse)", atLeast: width)
    }

    private func part(_ part: Part, _ label: String, says: String, atLeast width: CGFloat) -> some View {
        Button {
            onOpen?()
            open = opens(part)
        } label: {
            Text(label)
                .monospacedDigit()
                // The bar has room for one row of tools at any text size.
                .fitsFixedCircle()
                .padding(.horizontal, axis == .vertical || width < 38 ? 4 : width < 44 ? 5 : part == .book ? 12 : 8)
                .frame(minWidth: width)
                .frame(height: axis == .vertical ? 44 : 38)
                .contentShape(hitArea(of: part))
        }
        .buttonStyle(.plain)
        // (Its area lies over the book's.)
        .zIndex(part == .chapter ? 1 : 0)
        .accessibilityLabel(says)
        .accessibilityShowsLargeContentViewer { Text(label) }
        .steadyPopover(isPresented: isOpen(part), arrowEdge: axis == .vertical ? .leading : .top) {
            panel(part).presentationCompactAdaptation(.sheet)
        }
    }

    /// Into the bar around it; in the rail as far to the sides as the other tools. The chapter
    /// has no bar beside it and takes a little from the book, which has the screen's margin: on
    /// the Duo closed it was the narrowest of the three (39 pt), and now none is under 44.
    private func hitArea(of part: Part) -> PartHitArea {
        if axis == .vertical {
            let side = ((BookToolRail.hitArea.width ?? 0) - BookToolRail.textCircle) / 2
            return PartHitArea(top: part == .book ? 8 : 0.5, leading: side, bottom: part == .verse ? 8 : 0.5, trailing: side)
        }
        return switch part {
        case .book: PartHitArea(top: 4, leading: 11, bottom: 4)
        case .chapter: PartHitArea(top: 4, leading: 5.5, bottom: 4, trailing: 0.5)
        case .verse: PartHitArea(top: 4, leading: 0.5, bottom: 4, trailing: 7)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(themes.theme.background.opacity(0.28))
            .frame(width: axis == .vertical ? 24 : 1, height: axis == .vertical ? 1 : 18)
            .accessibilityHidden(true)
    }

    /// A book of one chapter has nothing to choose there but its verses.
    private func opens(_ part: Part) -> Part {
        part == .chapter && chapters == 1 ? .verse : part
    }

    private func isOpen(_ part: Part) -> Binding<Bool> {
        Binding(get: { open == part }, set: { if !$0, open == part { open = nil } })
    }

    @ViewBuilder
    private func panel(_ part: Part) -> some View {
        switch part {
        case .book:
            PassagePickerView(selectedBook: session.book, selectedChapter: session.chapter) { book, chapter in
                session.goTo(book: book, chapter: chapter, verse: 1)
            }
            .espadaPassagePopoverFrame(
                wide: EspadaAdaptive.prefersWideChrome(horizontalSizeClass: horizontalSizeClass, wideWindow: wideWindow))
        case .chapter:
            NumberPanel(title: "Capítulo", numbers: Array(1...chapters), current: session.chapter) { chapter in
                session.goTo(book: session.book, chapter: chapter, verse: 1)
            }
        case .verse:
            NumberPanel(title: "Versículo", numbers: session.chapterVerses.map(\.verse), current: session.verse) { verse in
                // The chapter stays as it is: only the place in it changes.
                session.goTo(verse: verse)
            }
        }
    }

    private var chapters: Int { max(1, BibleBooks.book(number: session.book)?.chapters ?? 1) }

    private var abbreviation: String {
        BibleBooks.book(number: session.book)?.abbreviation ?? BibleBooks.name(for: session.book)
    }
}

/// A part of the button takes taps past its own edges, and past the capsule's.
private struct PartHitArea: Shape {
    var top: CGFloat = 0
    var leading: CGFloat = 0
    var bottom: CGFloat = 0
    var trailing: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - leading, y: rect.minY - top,
                    width: rect.width + leading + trailing, height: rect.height + top + bottom))
    }
}

/// Numbers to go to: the chapters of the book being read, or the verses of the chapter on screen.
/// As tall as they are, up to the panel's usual height.
struct NumberPanel: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) private var themes
    @Environment(\.espadaWideWindow) private var wideWindow
    @ScaledMetric(relativeTo: .subheadline) private var typeScale: CGFloat = 1

    /// «Capítulo» or «Versículo»; VoiceOver says it before each number.
    let title: String
    let numbers: [Int]
    let current: Int
    let onPick: (Int) -> Void

    /// The grid's own width: the panel's on the Duo's inner display until it has been laid out.
    @State private var width = EspadaAdaptive.duoPopoverIdeal.width - 2 * Self.side

    private static let side: CGFloat = 12
    private static let spacing: CGFloat = 8
    private static let top: CGFloat = 6

    private var beside: Bool { EspadaAdaptive.opensBeside(wideWindow: wideWindow) }
    private var circle: CGFloat { PassagePickerView.circle(46, scale: typeScale) }
    private var columns: Int { max(1, Int((width + Self.spacing) / (circle + Self.spacing))) }
    /// (A sheet has the screen's own edge under it.)
    private var bottom: CGFloat { beside || EspadaAdaptive.isPadDevice ? 14 : 8 }

    private var height: CGFloat {
        let rows = CGFloat(max(1, (numbers.count + columns - 1) / columns))
        let grid = Self.top + rows * (circle + Self.spacing) - Self.spacing + bottom
        let most = beside || EspadaAdaptive.isPadDevice ? EspadaAdaptive.duoPopoverIdeal.height : EspadaAdaptive.passageSheetHeight
        return min(EspadaAdaptive.panelBar + (numbers.isEmpty ? 120 : grid), most)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    GlassEffectContainer(spacing: 0) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: circle), spacing: Self.spacing)], spacing: Self.spacing) {
                            ForEach(numbers, id: \.self) { number in
                                Button {
                                    onPick(number)
                                    dismiss()
                                } label: {
                                    NumberCircle(number: number, selected: number == current, diameter: circle)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(title) \(number)")
                                .accessibilityAddTraits(number == current ? .isSelected : [])
                            }
                        }
                    }
                    .padding(.horizontal, Self.side)
                    .padding(.top, Self.top)
                    .padding(.bottom, bottom)
                }
                .scrollBounceBehavior(.basedOnSize)
                // Once it is in its panel, under its bar. Before that it is laid out as wide as
                // the window, with more columns: a sheet opened as tall as those few rows, and
                // kept that height.
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.safeAreaInsets.top > 0 ? proxy.size.width - 2 * Self.side : 0
                } action: { room in
                    if room > 0 { width = room }
                }
                .task(id: width) { await showCurrent(proxy) }
            }
            .overlay {
                if numbers.isEmpty {
                    Text("Este capítulo no tiene versículos en esta Biblia.")
                        .font(.subheadline)
                        .foregroundStyle(themes.theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
            }
            .espadaGlassPanel(height: height)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                        .fontWeight(.medium)
                        .foregroundStyle(themes.theme.accentInkOnGlass)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents([.height(height)])
        .espadaPassagePopoverFrame(wide: beside, height: height)
        // On iPad too it is a small panel under its number.
        .frame(
            idealWidth: EspadaAdaptive.isPadDevice ? EspadaAdaptive.duoPopoverIdeal.width : nil,
            idealHeight: EspadaAdaptive.isPadDevice ? height : nil)
    }

    /// The current number in sight; the panel opens at its beginning when it shows from there.
    private func showCurrent(_ proxy: ScrollViewProxy) async {
        guard let index = numbers.firstIndex(of: current) else { return }
        let shown = height - EspadaAdaptive.panelBar - Self.top
        guard CGFloat(index / columns + 1) * (circle + Self.spacing) > shown else { return }
        // (Once the width is known; and the first layout is not always ready for it.)
        for wait in [20, 60, 200] {
            try? await Task.sleep(for: .milliseconds(wait))
            guard !Task.isCancelled else { return }
            proxy.scrollTo(current, anchor: .center)
        }
    }
}

/// A number in its circle: a chapter or a verse to go to.
struct NumberCircle: View {
    @Environment(ThemeManager.self) private var themes

    let number: Int
    let selected: Bool
    let diameter: CGFloat

    var body: some View {
        Text("\(number)")
            .font(.body.weight(.semibold))
            .foregroundStyle(selected ? themes.theme.onAccent : themes.theme.primaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .dynamicTypeSize(...PassagePickerView.largestType)
            .padding(.horizontal, 6)
            .frame(width: diameter, height: diameter)
            .espadaGlassChoice(Circle(), selected: selected)
            .contentShape(Rectangle())
    }
}
