import SwiftUI

/// Where the index points: the word's own topic (exact) or where it would go.
struct TopicIndexFocus: Equatable {
    let pos: Int
    let exact: Bool

    init?(_ p: (pos: Int, exact: Bool)?) {
        guard let p else { return nil }
        pos = p.pos
        exact = p.exact
    }
}

/// A module's e-Sword topic index, shared by Diccionario (Kevin's choice 2026-11-11, port of
/// Espada3.7) and Léxico: every topic in Spanish order. The tapped or typed word's own topic is
/// highlighted, or a «▸ palabra» marker shows where it would go — a neighbour is never opened for
/// it — and a tap opens exactly that topic. ↑/↓ on a hardware keyboard walk the topics.
///
/// Equatable on what it shows (index build, focus, marker word, open row, sections): its body
/// walks up to 115 837 rows, so a keystroke in the search field or a study-state change
/// elsewhere on the screen must not re-run it. The action closures are left out of `==`; they
/// only reach the parent's @State and environment objects, which stay current.
struct TopicIndexList<RowContent: View>: View, Equatable {
    let index: DictionaryTopicIndex
    let focus: TopicIndexFocus?
    /// The word the marker names.
    let word: String?
    /// Position of the topic open in the article pane.
    let openPos: Int?
    /// Section runs; empty = one section titled «Índice · N temas».
    var sections: [TopicIndexSection] = []
    let onOpen: (DictionaryTopicIndex.Row) -> Void
    /// Previous (-1) / next (+1) topic from the keyboard.
    var onStep: ((Int) -> Void)?
    /// One row's content; `highlighted` = the open topic or the word's own topic.
    @ViewBuilder let rowContent: (DictionaryTopicIndex.Row, Bool) -> RowContent

    @Environment(ThemeManager.self) private var themes
    @FocusState private var keyboardFocus: Bool

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.index.token == b.index.token && a.focus == b.focus && a.word == b.word
            && a.openPos == b.openPos && a.sections == b.sections
    }

    private var shownSections: [TopicIndexSection] {
        if !sections.isEmpty { return sections }
        let n = index.count.formatted(.number.locale(Locale(identifier: "es")))
        return [TopicIndexSection(title: "Índice · \(n) temas", range: 0..<index.count)]
    }

    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if sections.count > 1 {
                    sectionJumpBar(proxy)
                }
                List {
                    ForEach(shownSections) { section in
                        Section {
                            // Positions, not rows: List diffs a range without walking 115 000 structs.
                            ForEach(section.range, id: \.self) { pos in
                                rowView(index.rows[pos])
                            }
                            if section.range.upperBound == index.count, let f = focus, !f.exact, f.pos >= index.count, let word {
                                markerLabel(word)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .listRowBackground(Color.clear)
                            }
                        } header: {
                            Text(section.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(themes.theme.secondaryText)
                                .textCase(nil)
                                .accessibilityAddTraits(.isHeader)
                                .espadaPinnedTitle(over: themes.theme.background)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .focusable()
                .focused($keyboardFocus)
                .onKeyPress(.downArrow) {
                    onStep?(1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    onStep?(-1)
                    return .handled
                }
            }
            .onAppear { scroll(proxy, animated: false) }
            .onChange(of: scrollTarget) { _, _ in scroll(proxy, animated: true) }
        }
    }

    /// Lexicons: jump to «Griego» / «Hebreo» (and other topics) at the top of each run.
    private func sectionJumpBar(_ proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sections) { section in
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            proxy.scrollTo(section.range.lowerBound, anchor: .top)
                        }
                    } label: {
                        Text(section.title.components(separatedBy: " · ").first ?? section.title)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(themes.theme.primaryText)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            // Places to jump to, not choices: in the accent's wash both looked
                            // switched on, as «Versículo» and «Capítulo» are in Comentarios.
                            .background(themes.theme.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(themes.theme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ir a \(section.title)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(themes.theme.hairline).frame(height: 0.5)
        }
    }

    /// The row kept in view: the open topic, else where the word is or would go.
    private var scrollTarget: Int? {
        openPos ?? focus.map { min($0.pos, max(index.count - 1, 0)) }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let target = scrollTarget, index.count > 0 else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(target, anchor: .center) }
        } else {
            proxy.scrollTo(target, anchor: .center)
        }
    }

    @ViewBuilder
    private func rowView(_ row: DictionaryTopicIndex.Row) -> some View {
        let isOpen = row.pos == openPos
        let isExact = focus.map { $0.exact && $0.pos == row.pos } ?? false
        let markerHere = focus.map { !$0.exact && $0.pos == row.pos } ?? false
        let highlighted = isOpen || isExact
        VStack(alignment: .leading, spacing: 0) {
            if markerHere, let word {
                markerLabel(word)
                    .frame(minHeight: 32, alignment: .leading)
            }
            Button {
                keyboardFocus = true
                onOpen(row)
            } label: {
                rowContent(row, highlighted)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Abre este tema")
            .accessibilityAddTraits(highlighted ? .isSelected : [])
        }
        .listRowBackground(
            Capsule(style: .continuous)
                .fill(highlighted ? themes.theme.accent.opacity(0.15) : .clear)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
        )
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 12))
        .listRowSeparatorTint(highlighted ? .clear : themes.theme.hairline)
    }

    private func markerLabel(_ word: String) -> some View {
        Text("▸ \(word)")
            .font(.callout.italic())
            .foregroundStyle(themes.theme.accentInk)
            .lineLimit(1)
            .accessibilityLabel("Aquí iría «\(word)»")
    }
}

/// Diccionario rows: the topic, one line.
struct DictionaryIndexRow: View {
    let topic: String
    let highlighted: Bool
    @Environment(ThemeManager.self) private var themes

    var body: some View {
        Text(topic)
            .font(.callout.weight(highlighted ? .semibold : .regular))
            .foregroundStyle(highlighted ? themes.theme.accentInk : themes.theme.primaryText)
            .lineLimit(1)
            .truncationMode(.tail)
            .accessibilityLabel(topic)
    }
}
