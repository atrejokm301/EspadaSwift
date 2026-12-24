import SwiftUI

struct DictionaryView: View {
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var query = ""

    // MARK: Topic index (e-Sword style, Kevin's choice 2026-11-11)

    @State private var browser = TopicIndexBrowser(prefer: "dictionary")
    /// What the index points at: the tapped word, or what is being typed (debounced).
    @State private var indexQuery = ""
    /// The article that opened for it: «Huerto», for "garden" and גַּן, «Venir», for a «vino» that is no wine, and G2064 in Vine.
    private var indexWord: String {
        guard indexQuery == session.dictionaryWord, let topic = session.dictionaryResults.first?.topic else { return indexQuery }
        return DictionaryTopicIndex.displayTopic(topic)
    }
    @State private var showIndexSheet = false
    @FocusState private var fieldFocused: Bool

    /// iPad (and any regular width) shows the index beside the article; compact widths
    /// (iPhone, narrow Split View) open it as a sheet from «Índice».
    private var showsIndexColumn: Bool { horizontalSizeClass == .regular }

    /// Wide, the pill and the search share one row (with the title, on the Duo held sideways).
    @StudyHeaderLayoutReader private var headerLayout: StudyHeaderLayout

    var body: some View {
        NavigationStack {
            // One container around both layouts, as Léxicos has. Hung straight on the if/else,
            // the header (the search, its focus) was built anew at every fold, unfold or
            // Split View change.
            VStack(spacing: 0) { mainArea }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) {
                    StudyHeader(layout: headerLayout, title: "Diccionarios") {
                        if let banner = session.contextBannerText {
                            ContextBanner(text: banner, strip: false) {
                                session.clearSelection()
                                query = ""
                            }
                        }
                    } pill: {
                        ModulePickerMenu(
                            title: "Diccionario",
                            kind: .dictionary,
                            modules: store.modules(of: .dictionary),
                            selectedPath: session.activeDictionaryPath,
                            availability: session.dictionaryAvailability
                        ) { path in
                            session.setActiveModule(path: path, kind: .dictionary)
                        }
                    } accessory: {
                        if !showsIndexColumn {
                            TopicIndexButton(enabled: session.activeDictionaryPath != nil) {
                                leaveLookup()
                                showIndexSheet = true
                            }
                        }
                    } tools: {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(themes.theme.secondaryText)
                            // Typing brings the index up. SwiftUI also calls this setter
                            // with the bar's own text when the session writes a word into it
                            // (measured: a module switch mid-lookup re-sent «Fe»), so only a
                            // real change counts.
                            TextField("Palabra o tema", text: Binding(
                                get: { query },
                                set: { new in
                                    let typed = new != query
                                    query = new
                                    if typed { beginLookup() }
                                }
                            ), prompt: themes.theme.prompt("Palabra / tema…"))
                                .foregroundStyle(themes.theme.primaryText)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .focused($fieldFocused)
                                .submitLabel(.search)
                                .onSubmit { submitSearch() }
                            if !query.isEmpty {
                                ClearFieldButton {
                                    query = ""
                                    // While looking a word up, ⓧ only clears what was typed:
                                    // the article underneath stays for Cancelar.
                                    if !lookingUp { session.clearSelection() }
                                }
                            }
                        }
                        .espadaSearchFieldCapsule()
                        Button("Buscar") {
                            submitSearch()
                        }
                        .buttonStyle(.espadaSolidSmall)
                        if lookingUp {
                            LookupCancelButton {
                                leaveLookup()
                                query = session.dictionaryWord ?? "" // the word shown again
                            }
                        }
                    }
                }
                .espadaThemedScreen()
                .navigationTitle("Diccionarios")
                .navigationBarTitleDisplayMode(.inline)
                // On the Duo held sideways the title stands in the header's row instead.
                .toolbar(headerLayout.titleInRow ? .hidden : .automatic, for: .navigationBar)
            .onChange(of: session.dictionaryWord) { old, new in
                // A search re-spelling its own word («justificacion» → «justificación», a moment
                // after Return) is the same word: it never overwrites a new word being typed, and
                // a topic opened meanwhile stays open. Anything else (a tap) is a new word.
                let respelling = session.selectionSource == .search
                    && DictionaryTopicIndex.key(old ?? "") == DictionaryTopicIndex.key(new ?? "")
                if let new, !new.isEmpty, !(respelling && browser.isLookingUp) {
                    query = new
                    indexQuery = new
                }
                if !respelling {
                    browser.close()
                }
            }
            .onChange(of: session.activeDictionaryPath) { _, _ in
                // Module switch restores last query for that dictionary
                if let w = session.dictionaryWord, !w.isEmpty {
                    query = w
                }
                browser.close()
                leaveLookup()
            }
            .onChange(of: session.focusToken) { _, _ in
                // A new tap or search shows its own results.
                leaveLookup()
                if session.focusedTab == .dictionary, let w = session.dictionaryWord {
                    query = w
                    indexQuery = w
                    browser.close()
                }
            }
            // Going into the search bar shows the index under it (compact widths; iPad has
            // the index column). Typing keeps it up (the field's setter).
            .onChange(of: fieldFocused) { _, focused in
                if focused { beginLookup() }
            }
            .onChange(of: showsIndexColumn) { _, column in
                if column {
                    browser.endLookup() // rotated / widened: the column takes over
                } else if fieldFocused {
                    beginLookup() // folded / narrowed mid-search: the index comes back under the bar
                }
            }
            .task(id: "\(session.dictionaryWord ?? "")-\(session.activeDictionaryPath ?? "")") {
                if query.isEmpty, let w = session.dictionaryWord {
                    query = w
                }
                if indexQuery.isEmpty, let w = session.dictionaryWord {
                    indexQuery = w
                }
                // Badges are refreshed by session navigation (debounced).
            }
            .task(id: query) {
                // Typing moves the index without searching (150 ms, as on the Mac).
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                indexQuery = query
            }
            .sheet(isPresented: $showIndexSheet) {
                TopicIndexSheet(query: $query, onSubmit: {
                    submitSearch()
                    showIndexSheet = false
                }, onClose: {
                    showIndexSheet = false
                }) {
                    indexPane { row in
                        browser.open(row, path: session.activeDictionaryPath, store: store)
                        showIndexSheet = false
                    }
                }
            }
        }
    }

    // MARK: - Layout

    @ViewBuilder
    private var mainArea: some View {
        if showsIndexColumn {
            HStack(spacing: 0) {
                indexPane { row in
                    browser.open(row, path: session.activeDictionaryPath, store: store)
                }
                .frame(width: 300)
                Rectangle()
                    .fill(themes.theme.hairline)
                    .frame(width: 0.5)
                    .ignoresSafeArea(edges: .bottom)
                articlePane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            // The article stays underneath, so Cancelar comes back to where it was.
            articlePane
                .accessibilityHidden(lookingUp)
                .overlay {
                    ZStack {
                        if lookingUp {
                            indexPane { row in
                                browser.open(row, path: session.activeDictionaryPath, store: store)
                                fieldFocused = false
                            }
                            // Down to the screen's bottom edge: under the keyboard too, so the
                            // article never shows through while the keyboard slides away.
                            .background { themes.theme.background.ignoresSafeArea() }
                            .scrollDismissesKeyboard(.immediately)
                            .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: lookingUp)
                }
        }
    }

    // MARK: - Looking a word up from the search bar

    /// The index is showing under the search bar (compact widths only).
    private var lookingUp: Bool { browser.isLookingUp && !showsIndexColumn }

    private func beginLookup() {
        guard !showsIndexColumn else { return }
        browser.beginLookup()
    }

    /// Back to the article; on compact widths the keyboard goes down with the index.
    private func leaveLookup() {
        browser.endLookup()
        if !showsIndexColumn { fieldFocused = false }
    }

    /// Return / «Buscar» (`TopicIndexBrowser.dictionarySubmitRow`).
    private func submitSearch() {
        leaveLookup()
        // Beside the index too: on the open Duo the keyboard stayed over the article.
        fieldFocused = false
        if let row = browser.dictionarySubmitRow(query, path: session.activeDictionaryPath) {
            browser.open(row, path: session.activeDictionaryPath, store: store)
            return
        }
        session.searchDictionary(query)
    }

    @ViewBuilder
    private var articlePane: some View {
        if let browsed = browser.browsed {
            TopicBrowsedList(backTitle: backTitle, browsed: browsed, onBack: { browser.close() }) { entry in
                entryRow(entry)
                    .environment(\.entryStrong, TaggedTwin.normalize(entry.topic))
            }
        } else {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        if session.isLoadingDictionary {
            ProgressView("Buscando…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if session.dictionaryResults.isEmpty {
            EmptyStateView(
                systemImage: "character.book.closed",
                title: "Diccionario",
                message: session.dictionaryError
                    ?? "Toque una palabra en la Biblia (p. ej. Reina Valera 1960): se busca el español en el diccionario y el Strong en el léxico. Comentarios siguen el versículo/capítulo."
            )
        } else {
            List {
                Section {
                    StudyContextCard(
                        locationLabel: session.locationLabel,
                        word: session.dictionaryStudy.word.flatMap {
                            StrongResolve.isPlausibleSpanishGloss($0) ? $0 : nil
                        },
                        wordLabel: session.label(ofWord: session.dictionaryStudy.word),
                        strongCode: session.dictionaryStudy.number,
                        subtitle: session.dictionaryResults.first?.wordThere?.sentence
                            ?? session.dictionaryLemma.map { "Aquí, una forma de «\($0)»" } ?? "Entradas del diccionario para esta palabra"
                    )
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 4, trailing: 12))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                ForEach(session.dictionaryResults) { entry in
                    entryRow(entry)
                        // (Vine and Tuggy have theirs under the numbers.)
                        .environment(\.entryStrong, TaggedTwin.normalize(entry.topic))
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollContentBackground(.hidden)
            .espadaProMotionScroll()
            .animation(.easeInOut(duration: 0.18), value: themes.bodyFontSize)
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: DictEntry) -> some View {
        let explainID = entry.explainID(in: session.activeDictionaryPath)
        let sections = entry.sectionsCoverEntry ? entry.sections : []
        VStack(alignment: .leading, spacing: 8) {
            ExplainHeading(id: explainID, name: entry.topic, isBare: entry.isBare, text: {
                ExplainableText(entry, sections: sections, book: store.title(of: session.activeDictionaryPath, or: "Diccionario"))
            }) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.topic)
                        .font(themes.headlineFont)
                        .foregroundStyle(themes.theme.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    if let code = entry.relatedStrong {
                        // Same badge as «Strong» in the library list.
                        Text("relacionado · \(code)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(themes.theme.accent.opacity(0.15), in: Capsule())
                            .foregroundStyle(themes.theme.accentInk)
                            .fixedSize()
                            .accessibilityLabel("Artículo del concepto, hallado por el número Strong \(code)")
                    }
                }
            }
            // Tappable Strong / refs inside dictionary articles; a combined dictionary's
            // article is drawn one work at a time, under its title.
            if entry.long == nil {
                StudySectionsText(plain: entry.plain, sections: sections)
                    .litByExplanation(explainID)
            }
        }
        // A card with room inside, as in Léxicos: the article ran edge to edge on the Duo.
        .espadaStudyCardRow(entry.long == nil ? .whole : .top)
        if let long = entry.long {
            LongEntryRows(entry: long) { session.openStudyLink($0) }
                .litByExplanation(explainID)
        }
    }

    // MARK: - Topic index

    private func indexPane(onOpen: @escaping (DictionaryTopicIndex.Row) -> Void) -> some View {
        TopicIndexPane(
            browser: browser,
            path: session.activeDictionaryPath,
            query: indexWord,
            emptyModuleText: "Elija un diccionario para ver su índice.",
            onOpen: onOpen,
            onStep: { delta in
                browser.step(delta, query: indexWord, path: session.activeDictionaryPath, store: store)
            }
        ) { row, highlighted in
            DictionaryIndexRow(topic: row.topic, highlighted: highlighted)
        }
    }

    private var backTitle: String {
        if let w = session.dictionaryStudy.word, !w.isEmpty {
            return "Volver a «\(w)»"
        }
        return "Volver a los resultados"
    }
}
