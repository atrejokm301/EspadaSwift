import SwiftUI

struct LexiconView: View {
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes

    /// Full passage list lives in a sheet so the definition keeps the screen.
    @State var showConcordance = false
    /// On the iPhone Duo's inner display the verses open under their button.
    @State var showConcordanceBeside = false
    @Environment(\.espadaWideWindow) var wideWindow

    // MARK: Topic index (Kevin 2026-11-12: «un índice para el léxico … para todos los léxicos»)

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var browser = TopicIndexBrowser(prefer: "lexicon")
    @State private var previews = TopicPreviewLoader(prefer: "lexicon")
    /// What the index points at: the entry shown, or what is being typed (debounced).
    @State private var indexQuery = ""
    @State private var showIndexSheet = false
    @FocusState private var fieldFocused: Bool
    /// What the Spanish Strong dictionary says of the card's number (the «ES» line). Its
    /// original word and pronunciation fill the card when nothing else gave them.
    @State private var cardRenderings: StrongRenderings.Gloss?

    /// iPad (and any regular width) shows the index beside the entry; compact widths open it
    /// as a sheet from «Índice».
    private var showsIndexColumn: Bool { horizontalSizeClass == .regular }

    /// Wide, the pill and the search share one row (with the title, on the Duo held sideways).
    @StudyHeaderLayoutReader private var headerLayout: StudyHeaderLayout

    var body: some View {
        @Bindable var session = session
        return NavigationStack {
            VStack(spacing: 0) {
                if session.lexiconNeedsStrongsBible {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "lightbulb.fill")
                            .foregroundStyle(.orange)
                        Text("Siga leyendo Reina Valera 1960. En Módulos, importe una vez «RV1960+ con números Strong» (o iRV 1960+): Espada lo usa en segundo plano para convertir cada palabra al código Strong (H/G) y buscarlo en el léxico — no tiene que leer el módulo con Strong.")
                            .font(.footnote)
                            .foregroundStyle(themes.theme.primaryText)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.14))
                }
                mainArea
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top, spacing: 0) {
                StudyHeader(layout: headerLayout, title: "Léxicos") {
                    if let banner = session.contextBannerText {
                        ContextBanner(text: banner, strip: false) {
                            session.clearSelection()
                        }
                    }
                } pill: {
                    ModulePickerMenu(
                        title: "Léxico",
                        kind: .lexicon,
                        modules: store.modules(of: .lexicon),
                        selectedPath: session.activeLexiconPath,
                        availability: session.lexiconAvailability
                    ) { path in
                        session.setActiveModule(path: path, kind: .lexicon)
                    }
                } accessory: {
                    if !showsIndexColumn {
                        TopicIndexButton(enabled: session.activeLexiconPath != nil) {
                            leaveLookup()
                            showIndexSheet = true
                        }
                    }
                } tools: {
                    HStack(spacing: 8) {
                        Image(systemName: "globe.europe.africa")
                            .foregroundStyle(themes.theme.secondaryText)
                        // Direct bind to session — study taps only write Strong codes here
                        // Typing brings the index up. SwiftUI also calls this setter with
                        // the bar's own text when the session writes a code into it, so only
                        // a real change counts.
                        TextField("Número Strong", text: Binding(
                            get: { session.lexiconQueryField },
                            set: { new in
                                let typed = new != session.lexiconQueryField
                                session.lexiconQueryField = new
                                if typed { beginLookup() }
                            }
                        ), prompt: themes.theme.prompt("H3068 / G25…"))
                            .foregroundStyle(themes.theme.primaryText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($fieldFocused)
                            .submitLabel(.search)
                            .onSubmit { submitSearch() }
                    }
                    .espadaSearchFieldCapsule()
                    Button("Buscar") {
                        submitSearch()
                    }
                    .buttonStyle(.espadaSolidSmall)
                    if lookingUp {
                        LookupCancelButton {
                            leaveLookup()
                            // The code of the entry shown again, not the half-typed one.
                            session.lexiconQueryField = shownCode ?? ""
                        }
                    }
                }
            }
            .espadaThemedScreen()
            .navigationTitle("Léxicos")
            .navigationBarTitleDisplayMode(.inline)
            // On the Duo held sideways the title stands in the header's row instead.
            .toolbar(headerLayout.titleInRow ? .hidden : .automatic, for: .navigationBar)
            // RV1960 word tap → resolve → strongCode → bar must show H/G, never Spanish
            .onChange(of: session.strongCode) { _, new in
                if let new, StrongNormalizer.looksLikeStrong(new) {
                    session.setLexiconSearchToStrong(new)
                }
                session.reloadConcordance(from: store)
            }
            .onChange(of: session.strongHits) { _, hits in
                if let code = hits.first(where: { StrongNormalizer.looksLikeStrong($0.strong) })?.strong {
                    session.setLexiconSearchToStrong(code)
                }
            }
            .onChange(of: session.isResolvingStrongs) { _, resolving in
                if !resolving, let code = session.lexiconStrongForSearchBar {
                    session.setLexiconSearchToStrong(code)
                }
            }
            // Concordance index: built once in the background from the interlinear.
            .task {
                store.ensureStrongIndex(
                    interlinearPath: StrongResolve.rankedInterlinearModules(store.modules(of: .bible)).first?.path
                )
                session.reloadConcordance(from: store)
            }
            .onChange(of: store.strongIndexState) { _, _ in
                session.reloadConcordance(from: store)
            }
            .sheet(isPresented: $showConcordance) {
                ConcordanceSheet(code: session.strongCode ?? "")
                    .environment(session)
                    .environment(themes)
            }
            // Topic index: follows the entry shown; typing moves it without searching.
            .task(id: session.activeLexiconPath) {
                previews.use(path: session.activeLexiconPath)
                if indexQuery.isEmpty {
                    indexQuery = session.lexiconEntry?.topic ?? session.lexiconQueryField
                }
            }
            .onChange(of: session.lexiconEntry?.topic) { _, topic in
                if let topic, !topic.isEmpty {
                    indexQuery = topic
                }
            }
            .task(id: session.lexiconQueryField) {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                let typed = session.lexiconQueryField.trimmingCharacters(in: .whitespacesAndNewlines)
                if !typed.isEmpty {
                    indexQuery = typed
                }
            }
            .onChange(of: session.focusToken) { _, _ in
                // A new tap or search shows its own entry.
                browser.close()
                leaveLookup()
            }
            .onChange(of: session.activeLexiconPath) { _, path in
                browser.close()
                leaveLookup()
                previews.use(path: path)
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
            .sheet(isPresented: $showIndexSheet) {
                TopicIndexSheet(
                    query: $session.lexiconQueryField,
                    prompt: "Ir a un número (G25, H3068)…",
                    onSubmit: {
                        submitSearch()
                        showIndexSheet = false
                    },
                    onClose: { showIndexSheet = false }
                ) {
                    indexPane { row in
                        browser.open(row, path: session.activeLexiconPath, store: store)
                        showIndexSheet = false
                    }
                }
            }
        }
    }

    // MARK: - Layout with the topic index

    @ViewBuilder
    private var mainArea: some View {
        if showsIndexColumn {
            HStack(spacing: 0) {
                indexPane { row in
                    browser.open(row, path: session.activeLexiconPath, store: store)
                }
                .frame(width: 320)
                Rectangle()
                    .fill(themes.theme.hairline)
                    .frame(width: 0.5)
                    .ignoresSafeArea(edges: .bottom)
                articlePane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            // The entry stays underneath, so Cancelar comes back to where it was.
            articlePane
                .accessibilityHidden(lookingUp)
                .overlay {
                    ZStack {
                        if lookingUp {
                            indexPane { row in
                                browser.open(row, path: session.activeLexiconPath, store: store)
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

    /// Back to the entry; on compact widths the keyboard goes down with the index.
    private func leaveLookup() {
        browser.endLookup()
        if !showsIndexColumn { fieldFocused = false }
    }

    /// The Strong code of the entry on screen (never the half-typed field itself).
    private var shownCode: String? {
        if let s = session.strongCode, StrongNormalizer.looksLikeStrong(s) {
            return StrongNormalizer.normalize(s)
        }
        return session.strongHits.first { StrongNormalizer.looksLikeStrong($0.strong) }
            .map { StrongNormalizer.normalize($0.strong) }
    }

    /// Return / «Buscar» (`TopicIndexBrowser.lexiconSubmitRow`).
    private func submitSearch() {
        let typed = session.lexiconQueryField
        leaveLookup()
        // Beside the index too: on the open Duo the keyboard stayed over the definition.
        fieldFocused = false
        if let row = browser.lexiconSubmitRow(typed, path: session.activeLexiconPath) {
            browser.open(row, path: session.activeLexiconPath, store: store)
            return
        }
        session.searchLexicon(typed)
    }

    @ViewBuilder
    private var articlePane: some View {
        if let browsed = browser.browsed {
            TopicBrowsedList(backTitle: backTitle, browsed: browsed, onBack: { browser.close() }) { entry in
                browsedEntryCard(entry)
            }
        } else {
            content
        }
    }

    private func indexPane(onOpen: @escaping (DictionaryTopicIndex.Row) -> Void) -> some View {
        TopicIndexPane(
            browser: browser,
            path: session.activeLexiconPath,
            query: indexQuery,
            emptyModuleText: "Elija un léxico para ver su índice.",
            onOpen: onOpen,
            onStep: { delta in
                browser.step(delta, query: indexQuery, path: session.activeLexiconPath, store: store)
            }
        ) { row, highlighted in
            LexiconIndexRow(row: row, highlighted: highlighted, previews: previews)
        }
    }

    /// «Volver a «amó» · G25»: back to the entry of the tap (or of the typed code).
    private var backTitle: String {
        let code = session.lexiconStrongForSearchBar
        if let w = session.wordLink?.phrase ?? session.selectedWord, !w.isEmpty, StrongResolve.isPlausibleSpanishGloss(w) {
            return code.map { "Volver a «\(w)» · \($0)" } ?? "Volver a «\(w)»"
        }
        if let code {
            return "Volver a \(code)"
        }
        return "Volver"
    }

    /// A topic opened from the index: its lemma, transliteration and definition, in the same
    /// card style as the entry of a tap (links inside open as usual).
    @ViewBuilder
    private func browsedEntryCard(_ entry: DictEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(entry.topic)
                    .font(ScriptText.isPrimarilyHebrewOrGreek(entry.topic)
                        ? BiblicalScriptFont.body(size: themes.bodyFontSize + 6)
                        : themes.headlineFont)
                    .foregroundStyle(themes.theme.accentInk)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                if !entry.originalScript.isEmpty, entry.originalScript != entry.topic {
                    Text(entry.originalScript)
                        .font(BiblicalScriptFont.body(size: themes.bodyFontSize + 6))
                        .foregroundStyle(themes.theme.primaryText)
                        .textSelection(.enabled)
                }
                if let word = [entry.originalScript, entry.topic].first(where: ScriptText.isPrimarilyHebrewOrGreek) {
                    SayWordButton(word: word)
                }
            }
            if !entry.pronunciation.isEmpty {
                Text(entry.pronunciation)
                    .font(.system(size: max(15, themes.bodyFontSize - 1), weight: .semibold, design: .serif))
                    .italic()
                    .foregroundStyle(themes.theme.secondaryText)
                    .accessibilityLabel("Pronunciación: \(entry.pronunciation)")
            }
            // A Strong number opened from the index: its Spanish, whatever this lexicon is.
            if let code = TaggedTwin.normalize(entry.topic) {
                StrongRenderingsRow(code: code, currentLexiconPath: session.activeLexiconPath)
            }
            Divider().overlay(themes.theme.hairline)
            if entry.long != nil {
                EmptyView() // in rows of its own, below
            } else if entry.sections.isEmpty {
                LinkableStudyText(plain: entry.plain) { link in
                    session.openStudyLink(link)
                }
            } else {
                ForEach(Array(entry.sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 8) {
                        // The text before the first title has none.
                        if !section.title.isEmpty {
                            Text(section.title.uppercased())
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(themes.theme.accentInk)
                                .accessibilityAddTraits(.isHeader)
                        }
                        if !section.plain.isEmpty {
                            LinkableStudyText(plain: section.plain) { link in
                                session.openStudyLink(link)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .espadaStudyCardRow(entry.long == nil ? .whole : .top)
        if let long = entry.long {
            LongEntryRows(entry: long) { session.openStudyLink($0) }
        }
    }

    @ViewBuilder
    private var content: some View {
        // Spinner while mapping to Strong or loading the Strong definition
        if session.isLoadingLexicon || session.isResolvingStrongs {
            VStack(spacing: 12) {
                ProgressView()
                if let code = session.lexiconStrongForSearchBar {
                    Text("Buscando \(code) en el léxico…")
                        .font(.subheadline)
                        .foregroundStyle(themes.theme.secondaryText)
                } else if session.isResolvingStrongs {
                    Text("Mapeando a Strong (H/G)…")
                        .font(.subheadline)
                        .foregroundStyle(themes.theme.secondaryText)
                } else {
                    Text("Buscando…")
                        .font(.subheadline)
                        .foregroundStyle(themes.theme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let entry = session.lexiconEntry, let long = entry.long {
            List {
                VStack(alignment: .leading, spacing: 14) {
                    spanishWordCard(ctx: session.lexiconStudyContext, topic: entry.topic)
                    Divider().overlay(themes.theme.hairline)
                    if !long.hasTitles { definitionLabel }
                }
                .espadaStudyCardRow(.top)
                LongEntryRows(entry: long) { session.openStudyLink($0) }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollContentBackground(.hidden)
            // With the row's own, the 12 pt over the card of any other entry.
            .contentMargins(.top, 8, for: .scrollContent)
            .animation(.easeInOut(duration: 0.18), value: themes.bodyFontSize)
            .espadaProMotionScroll()
        } else if let entry = session.lexiconEntry {
            let ctx = session.lexiconStudyContext
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Spanish word is the headline (not the full verse text)
                    spanishWordCard(ctx: ctx, topic: entry.topic)

                    Divider().overlay(themes.theme.hairline)

                    if entry.sections.isEmpty {
                        // Definition from the lexicon module
                        definitionLabel

                        LinkableStudyText(plain: entry.plain) { link in
                            session.openStudyLink(link)
                        }
                    } else {
                        // Compiled modules (Multiléxico) bundle several dictionaries in
                        // one entry — keep each publisher separate instead of one wall.
                        ForEach(Array(entry.sections.enumerated()), id: \.offset) { _, section in
                            VStack(alignment: .leading, spacing: 8) {
                                // The text before the first title has none.
                                if !section.title.isEmpty {
                                    Text(section.title.uppercased())
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(themes.theme.accentInk)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                if !section.plain.isEmpty {
                                    LinkableStudyText(plain: section.plain) { link in
                                        session.openStudyLink(link)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .espadaStudyCard()
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .animation(.easeInOut(duration: 0.18), value: themes.bodyFontSize)
            }
            .espadaProMotionScroll()
        } else {
            EmptyStateView(
                systemImage: "globe.europe.africa",
                title: "Léxico",
                message: session.lexiconError
                    ?? "Toque una palabra en RV1960. Espada la convierte al número Strong (H… en AT, G… en NT), lo pone en la búsqueda y abre esa entrada — no busca el español."
            )
        }
    }

    private var definitionLabel: some View {
        Text("DEFINICIÓN")
            .font(.caption2.weight(.bold))
            .foregroundStyle(themes.theme.secondaryText)
    }

    /// Publisher-marked RV1960 glosses of the article in use, straight from its gloss run.
    @ViewBuilder
    private var articleGlossChips: some View {
        if let glosses = session.lexiconEntry?.glosses, !glosses.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("TRADUCCIÓN EN RV1960")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(themes.theme.secondaryText)
                FlowChips(items: glosses, accent: false)
            }
        }
    }

    /// Card: bookmark + original (left) + Spanish (right) + Strong — no guillemets «».
    @ViewBuilder
    private func spanishWordCard(ctx: LexiconStudyContext, topic: String) -> some View {
        // One without a number stands with the word it goes with: «la tarde» for עֶרֶב.
        let link = session.wordLink
        let spanish = link?.phrase
            ?? ctx.spanishWord
            ?? session.selectedWord
            ?? session.strongHits.first(where: { StrongResolve.isPlausibleSpanishGloss($0.spanish) })?.spanish
        let strong = ctx.strongCode
            ?? session.strongCode
            ?? (StrongNormalizer.looksLikeStrong(topic) ? StrongNormalizer.normalize(topic) : nil)
        // The Spanish Strong dictionary's answer for this very number, if it has arrived.
        let renderings = cardRenderings.flatMap { gloss in
            gloss.code == strong.flatMap(StrongRenderings.code) ? gloss : nil
        }
        // Original script: interlinear → snippets → any lexicon module’s pre-extracted lemma
        // → the Spanish Strong dictionary (a number typed by hand has nothing else)
        let greek = {
            var candidates = session.strongHits.map(\.greek) + ctx.originalSnippets
            if let s = session.lexiconEntry?.originalScript { candidates.append(s) }
            if let s = renderings?.original { candidates.append(s) }
            return candidates.first(where: {
                !$0.isEmpty
                    && !StrongResolve.isMorphologyCode($0)
                    && !StrongResolve.isDottedAnalyticalMorph($0)
            }) ?? ""
        }()
        // Pronunciation for **every** lexicon module (not only Multilexico)
        let translit: String = {
            if let sound = strong.flatMap(HebrewParticle.sound) { return sound }
            if let t = session.strongHits.map(\.translit).first(where: {
                StrongResolve.isPlausibleTranslitToken($0)
            }) {
                return t
            }
            if let p = session.lexiconEntry?.pronunciation,
               StrongResolve.isPlausibleTranslitToken(p) {
                return p
            }
            if let plain = session.lexiconEntry?.plain,
               let t = StrongResolve.extractTranslitFromLexiconPlain(plain) {
                return t
            }
            if let t = renderings?.translit, !t.isEmpty {
                return t
            }
            return ""
        }()
        let originalLabel: String = {
            guard !greek.isEmpty else { return "ORIGINAL" }
            let isHeb = greek.unicodeScalars.contains {
                let v = $0.value
                return (v >= 0x0590 && v <= 0x05FF) || (v >= 0xFB1D && v <= 0xFB4F)
            }
            let isGrk = greek.unicodeScalars.contains {
                let v = $0.value
                return (v >= 0x0370 && v <= 0x03FF) || (v >= 0x1F00 && v <= 0x1FFF)
            }
            if isHeb { return "PALABRA EN HEBREO" }
            if isGrk { return "PALABRA EN GRIEGO" }
            return "ORIGINAL"
        }()

        // Size headline fonts from the longer of the two surface forms (a phrase wraps)
        let maxChars = max(spanish?.split(separator: " ").map(\.count).max() ?? 0, greek.count, 4)
        let headlineSize = min(
            max(22, themes.bodyFontSize + 8),
            max(18, CGFloat(34 - max(0, maxChars - 8)))
        )

        VStack(alignment: .leading, spacing: 12) {
            Label(ctx.locationLabel, systemImage: "bookmark.fill")
                .font(themes.captionFont)
                .foregroundStyle(themes.theme.secondaryText)

            // Hebrew/Greek LEFT · Spanish RIGHT, or one under the other where a column is too
            // narrow for its word (the Duo held upright or closed broke «conden-ación»).
            ColumnsOrStack(spacing: 12) {
                // LEFT: original language + pronunciation
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(originalLabel)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(themes.theme.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if !greek.isEmpty { SayWordButton(word: greek) }
                    }
                    if !greek.isEmpty {
                        if let s = strong, !s.isEmpty {
                            Button {
                                session.openStudyLink(.strong(s))
                            } label: {
                                Text(greek)
                                    .font(BiblicalScriptFont.body(size: headlineSize))
                                    .foregroundStyle(themes.theme.accentInk)
                                    .underline(true, color: themes.theme.accent.opacity(0.4))
                                    .wholeWord(greek)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(originalLabel): \(greek)")
                        } else {
                            Text(greek)
                                .font(BiblicalScriptFont.body(size: headlineSize))
                                .foregroundStyle(themes.theme.primaryText)
                                .wholeWord(greek)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        // How to say it (Latin letters) — not Louw-Nida, not morph
                        if !translit.isEmpty {
                            Text(translit)
                                .font(.system(size: max(15, themes.bodyFontSize - 1), weight: .semibold, design: .serif))
                                .italic()
                                .foregroundStyle(themes.theme.secondaryText)
                                .textSelection(.enabled)
                                .accessibilityLabel("Pronunciación: \(translit)")
                        }
                    } else if !translit.isEmpty {
                        // Pronunciation alone if script missing
                        Text(translit)
                            .font(.system(size: headlineSize, weight: .semibold, design: .serif))
                            .italic()
                            .foregroundStyle(themes.theme.primaryText)
                            .textSelection(.enabled)
                    } else {
                        Text("—")
                            .font(themes.footnoteFont)
                            .foregroundStyle(themes.theme.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // RIGHT: Spanish (no « » wrappers)
                VStack(alignment: .leading, spacing: 4) {
                    Text("PALABRA EN ESPAÑOL")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(themes.theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let es = spanish, !es.isEmpty {
                        Text(es)
                            .font(.system(size: headlineSize, weight: .bold, design: .serif))
                            .foregroundStyle(themes.theme.primaryText)
                            .wholeWord(es)
                            .multilineTextAlignment(.leading)
                            .frame(idealWidth: ColumnsOrStack.ideal(ofPhrase: es, size: headlineSize), maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    } else {
                        Text("—")
                            .font(themes.footnoteFont)
                            .foregroundStyle(themes.theme.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let link {
                // (Never larger than the words it is about.)
                Text(link.sentence)
                    .font(BibleFont.body(size: min(headlineSize - 4, max(11, themes.bodyFontSize - 5)), family: themes.readingFontFamily))
                    .foregroundStyle(themes.theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Strong code, with the concordance link on the same line — it is a property
            // of the code, and keeping it here costs no extra vertical space.
            if let s = strong, !s.isEmpty {
                EndsOrStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("STRONG")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(themes.theme.secondaryText)
                        Text(s)
                            .font(themes.titleFont.weight(.semibold))
                            .foregroundStyle(themes.theme.accentInk)
                            .lineLimit(1)
                    }
                    concordanceSection
                }
            }

            // How the Reina-Valera renders this Strong number, from the library's Spanish
            // Strong dictionary whatever lexicon is in use (the «ES» line). Without one
            // installed: the gloss run of the lexicon's own article, as before.
            if let s = strong, !s.isEmpty {
                StrongRenderingsRow(
                    code: s,
                    currentLexiconPath: session.activeLexiconPath,
                    onResolved: { cardRenderings = $0 },
                    fallback: { articleGlossChips },
                    fallbackWhenNoList: true
                )
            } else {
                articleGlossChips
            }

            if !ctx.originalSnippets.isEmpty,
               greek.isEmpty || ctx.originalSnippets.contains(where: { $0 != greek }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("HEBREO / GRIEGO EN EL VERSÍCULO")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(themes.theme.secondaryText)
                    FlowChips(
                        items: ctx.originalSnippets,
                        accent: true,
                        onTap: strong.map { code in
                            { _ in session.openStudyLink(.strong(code)) }
                        }
                    )
                }
            }

            if ctx.relatedSpanish.count > 1 {
                VStack(alignment: .leading, spacing: 4) {
                    Text("MISMO STRONG EN EL VERSÍCULO")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(themes.theme.secondaryText)
                    FlowChips(
                        items: ctx.relatedSpanish.filter { StrongResolve.isPlausibleSpanishGloss($0) },
                        accent: false
                    )
                }
            }
        }
        .padding(ReadingMetrics.cardPadding(fontSize: themes.bodyFontSize))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
                .fill(themes.theme.accent.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
                .strokeBorder(themes.theme.accent.opacity(0.28), lineWidth: 1)
        )
    }
}

extension LexiconView {

    /// One line, not a wall of chips. A common word has thousands of hits, so the card
    /// only says how many and opens the full list in a sheet.
    @ViewBuilder
    var concordanceSection: some View {
        switch store.strongIndexState {
        case .building(let fraction):
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Preparando concordancia… \(Int(fraction * 100))%")
                    .font(.caption2)
                    .foregroundStyle(themes.theme.secondaryText)
            }

        case .ready where session.concordanceTotal > 0:
            Button {
                if EspadaAdaptive.opensBeside(wideWindow: wideWindow) { showConcordanceBeside = true } else { showConcordance = true }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "text.magnifyingglass")
                        .font(.caption2)
                    Text("\(session.concordanceTotal) versículo\(session.concordanceTotal == 1 ? "" : "s")")
                        .font(themes.footnoteFont.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(themes.theme.secondaryText)
                }
                .foregroundStyle(themes.theme.accentInk)
                .comfortableTaps()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Aparece en \(session.concordanceTotal) versículos")
            .accessibilityHint("Muestra todos los pasajes que usan este número Strong")
            .steadyPopover(isPresented: $showConcordanceBeside, arrowEdge: .top) {
                ConcordanceSheet(code: session.strongCode ?? "")
                    .presentationCompactAdaptation(.sheet)
            }

        default:
            EmptyView()
        }
    }
}

/// Simple wrapping chip row for Spanish glosses / original script.
private struct FlowChips: View {
    @Environment(ThemeManager.self) private var themes
    let items: [String]
    var accent: Bool = false
    /// Optional tap handler (e.g. open Strong peek for Hebrew/Greek chips).
    var onTap: ((String) -> Void)? = nil

    var body: some View {
        WrappingHStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { item in
                let chip = Text(item)
                    .font(themes.footnoteFont.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(accent ? themes.theme.accentInk : themes.theme.primaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(accent ? themes.theme.accent.opacity(0.14) : themes.theme.card)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(themes.theme.hairline, lineWidth: 1)
                    )
                if let onTap {
                    Button {
                        onTap(item)
                    } label: {
                        chip
                    }
                    .buttonStyle(.plain)
                } else {
                    chip
                }
            }
        }
    }
}
