import SwiftUI

/// «Índice» in the header of Diccionario / Léxico on compact widths (iPhone, narrow Split View).
struct TopicIndexButton: View {
    let enabled: Bool
    let action: () -> Void
    @Environment(ThemeManager.self) private var themes

    var body: some View {
        Button(action: action) {
            Label("Índice", systemImage: "list.bullet.indent")
                .font(.callout.weight(.semibold))
                .foregroundStyle(themes.theme.accentInk)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel("Índice de temas")
    }
}

/// «Cancelar» at the end of the search bar while the index shows under it (compact widths),
/// like the Cancel of a system search bar: back to the article, keyboard down.
struct LookupCancelButton: View {
    let action: () -> Void
    @Environment(ThemeManager.self) private var themes

    var body: some View {
        Button("Cancelar", action: action)
            .font(.callout.weight(.medium))
            .foregroundStyle(themes.theme.accentInk)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
            .accessibilityHint("Cierra el índice y vuelve al artículo")
    }
}

/// The index as a sheet (compact widths): medium / large detents, its own «Ir a…» field bound
/// to the screen's search text, solid theme background like the module picker.
struct TopicIndexSheet<Content: View>: View {
    @Binding var query: String
    var prompt: String = "Ir a una palabra…"
    let onSubmit: () -> Void
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(ThemeManager.self) private var themes

    var body: some View {
        NavigationStack {
            content()
                .background(themes.theme.background)
                .navigationTitle("Índice")
                .navigationBarTitleDisplayMode(.inline)
                .espadaPanelBarStays()
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
                .onSubmit(of: .search, onSubmit)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Cerrar", action: onClose)
                            .fontWeight(.medium)
                            .foregroundStyle(themes.theme.accentInk)
                    }
                }
                .toolbarBackground(themes.theme.background, for: .navigationBar)
                .toolbarColorScheme(themes.theme.preferredColorScheme, for: .navigationBar)
        }
        .presentationBackground(themes.theme.background)
        .presentationDragIndicator(.visible)
        .presentationDetents([.medium, .large])
        .presentationContentInteraction(.scrolls)
    }
}

/// The index of the active module, or why there is none yet. Builds it where it is shown.
struct TopicIndexPane<RowContent: View>: View {
    let browser: TopicIndexBrowser
    let path: String?
    /// What the index points at (the tapped word / shown entry, or what is being typed).
    let query: String
    let emptyModuleText: String
    let onOpen: (DictionaryTopicIndex.Row) -> Void
    let onStep: (Int) -> Void
    @ViewBuilder let rowContent: (DictionaryTopicIndex.Row, Bool) -> RowContent
    @Environment(ThemeManager.self) private var themes

    var body: some View {
        Group {
            if let idx = browser.index(for: path) {
                if idx.count == 0 {
                    placeholder("Este módulo no tiene temas.")
                } else {
                    let word = query.trimmingCharacters(in: .whitespacesAndNewlines)
                    TopicIndexList(
                        index: idx,
                        focus: word.isEmpty ? nil : TopicIndexFocus(idx.position(of: word)),
                        word: word.isEmpty ? nil : word,
                        openPos: browser.browsed?.row.pos,
                        sections: browser.sections,
                        onOpen: onOpen,
                        onStep: onStep,
                        rowContent: rowContent
                    )
                    .equatable()
                }
            } else if let err = browser.error {
                placeholder(err)
            } else if path == nil {
                placeholder(emptyModuleText)
            } else {
                ProgressView("Preparando índice…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: path) { await browser.load(path: path) }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(themes.theme.secondaryText)
            .multilineTextAlignment(.center)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A topic opened from the index, with «← Volver a …» back to the tap's own view.
struct TopicBrowsedList<EntryView: View>: View {
    let backTitle: String
    let browsed: TopicIndexBrowser.Browsed
    let onBack: () -> Void
    @ViewBuilder let entryView: (DictEntry) -> EntryView
    @Environment(ThemeManager.self) private var themes

    var body: some View {
        List {
            Button(action: onBack) {
                // The chevron at the card's edge, next to its words (a list sets a Label's icon
                // in a wide column of its own, apart from them).
                HStack(spacing: 6) {
                    Image(systemName: "chevron.backward")
                        .accessibilityHidden(true)
                    Text(backTitle)
                }
                .font(.callout.weight(.semibold))
                .foregroundStyle(themes.theme.accentInk)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // In line with the card under it (it sat on the pane's edge), as far below the
            // header as the results' first card.
            .listRowInsets(EdgeInsets(top: 8, leading: EspadaShape.studyCardRowInsets.leading, bottom: 0, trailing: EspadaShape.studyCardRowInsets.trailing))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if let entry = browsed.entry {
                entryView(entry)
            } else if browsed.loaded {
                Text("«\(browsed.row.topic)» no tiene un artículo legible en este módulo.")
                    .font(.callout)
                    .foregroundStyle(themes.theme.secondaryText)
                    .listRowBackground(Color.clear)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        // The rows of a long entry are as tall as their text.
        .environment(\.defaultMinListRowHeight, 1)
        .scrollContentBackground(.hidden)
        .espadaProMotionScroll()
    }
}
