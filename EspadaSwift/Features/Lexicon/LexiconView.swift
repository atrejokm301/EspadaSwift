import SwiftUI

struct LexiconView: View {
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes

    /// Full passage list lives in a sheet so the definition keeps the screen.
    @State var showConcordance = false

    // MARK: Topic index (Kevin 2026-11-12: «un índice para el léxico … para todos los léxicos»)

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var browser = TopicIndexBrowser(prefer: "lexicon")
    @State private var previews = TopicPreviewLoader(prefer: "lexicon")
    /// What the index points at: the entry shown, or what is being typed (debounced).
    @State private var indexQuery = ""
    @State private var showIndexSheet = false

    /// iPad (and any regular width) shows the index beside the entry; compact widths open it
    /// as a sheet from «Índice».
    private var showsIndexColumn: Bool { horizontalSizeClass == .regular }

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
                VStack(spacing: 0) {
                    if let banner = session.contextBannerText {
                        ContextBanner(text: banner) {
                            session.clearSelection()
                        }
                    }
                    HStack {
                        ModulePickerMenu(
                            title: "Léxico",
                            kind: .lexicon,
                            modules: store.modules(of: .lexicon),
                            selectedPath: session.activeLexiconPath,
                            availability: session.lexiconAvailability
                        ) { path in
                            session.setActiveModule(path: path, kind: .lexicon)
                        }
                        Spacer()
                        if !showsIndexColumn {
                            TopicIndexButton(enabled: session.activeLexiconPath != nil) {
                                showIndexSheet = true
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .espadaGlassChromeBar()

                    HStack {
                        Image(systemName: "globe.europe.africa")
                            .foregroundStyle(themes.theme.secondaryText)
                        // Direct bind to session — study taps only write Strong codes here
                        TextField("H3068 / G25…", text: $session.lexiconQueryField)
                            .foregroundStyle(themes.theme.primaryText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { session.searchLexicon(session.lexiconQueryField) }
                        Button("Buscar") {
                            session.searchLexicon(session.lexiconQueryField)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(12)
                    .espadaGlassChromeBar()
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(themes.theme.hairline.opacity(0.85)).frame(height: 0.5)
                    }
                }
            }
            .espadaThemedScreen()
            .navigationTitle("Léxicos")
            .navigationBarTitleDisplayMode(.inline)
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
            }
            .onChange(of: session.activeLexiconPath) { _, path in
                browser.close()
                previews.use(path: path)
            }
            .sheet(isPresented: $showIndexSheet) {
                TopicIndexSheet(
                    query: $session.lexiconQueryField,
                    prompt: "Ir a un número (G25, H3068)…",
                    onSubmit: {
                        session.searchLexicon(session.lexiconQueryField)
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
                articlePane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            articlePane
        }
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
        if let w = session.selectedWord, !w.isEmpty, StrongResolve.isPlausibleSpanishGloss(w) {
            return code.map { "Volver a «\(w)» · \($0)" } ?? "Volver a «\(w)»"
        }
        if let code {
            return "Volver a \(code)"
        }
        return "Volver"
    }

    /// A topic opened from the index: its lemma, transliteration and definition, in the same
    /// card style as the entry of a tap (links inside open as usual).
    private func browsedEntryCard(_ entry: DictEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(entry.topic)
                    .font(ScriptText.isPrimarilyHebrewOrGreek(entry.topic)
                        ? BiblicalScriptFont.body(size: themes.bodyFontSize + 6)
                        : themes.headlineFont)
                    .foregroundStyle(themes.theme.accent)
                    .textSelection(.enabled)
                if !entry.originalScript.isEmpty, entry.originalScript != entry.topic {
                    Text(entry.originalScript)
                        .font(BiblicalScriptFont.body(size: themes.bodyFontSize + 6))
                        .foregroundStyle(themes.theme.primaryText)
                        .textSelection(.enabled)
                }
            }
            if !entry.pronunciation.isEmpty {
                Text(entry.pronunciation)
                    .font(.system(size: max(15, themes.bodyFontSize - 1), weight: .semibold, design: .serif))
                    .italic()
                    .foregroundStyle(themes.theme.secondaryText)
                    .accessibilityLabel("Pronunciación: \(entry.pronunciation)")
            }
            Divider().overlay(themes.theme.hairline)
            if entry.sections.isEmpty {
                LinkableStudyText(plain: entry.plain) { link in
                    session.openStudyLink(link)
                }
            } else {
                ForEach(Array(entry.sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(section.title.uppercased())
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(themes.theme.accent)
                        LinkableStudyText(plain: section.plain) { link in
                            session.openStudyLink(link)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(ReadingMetrics.cardPadding(fontSize: themes.bodyFontSize))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(themes.theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(themes.theme.hairline, lineWidth: 1)
        )
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 12, trailing: 10))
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
        } else if let entry = session.lexiconEntry {
            let ctx = session.lexiconStudyContext
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Spanish word is the headline (not the full verse text)
                    spanishWordCard(ctx: ctx, topic: entry.topic)

                    Divider().overlay(themes.theme.hairline)

                    if entry.sections.isEmpty {
                        // Definition from the lexicon module
                        Text("DEFINICIÓN")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(themes.theme.secondaryText)

                        LinkableStudyText(plain: entry.plain) { link in
                            session.openStudyLink(link)
                        }
                    } else {
                        // Compiled modules (Multiléxico) bundle several dictionaries in
                        // one entry — keep each publisher separate instead of one wall.
                        ForEach(Array(entry.sections.enumerated()), id: \.offset) { _, section in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(section.title.uppercased())
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(themes.theme.accent)
                                LinkableStudyText(plain: section.plain) { link in
                                    session.openStudyLink(link)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(ReadingMetrics.cardPadding(fontSize: themes.bodyFontSize))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(themes.theme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(themes.theme.hairline, lineWidth: 1)
                )
                .padding(.horizontal, 10)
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

    /// Card: bookmark + original (left) + Spanish (right) + Strong — no guillemets «».
    @ViewBuilder
    private func spanishWordCard(ctx: LexiconStudyContext, topic: String) -> some View {
        let spanish = ctx.spanishWord
            ?? session.selectedWord
            ?? session.strongHits.first(where: { StrongResolve.isPlausibleSpanishGloss($0.spanish) })?.spanish
        let strong = ctx.strongCode
            ?? session.strongCode
            ?? (StrongNormalizer.looksLikeStrong(topic) ? StrongNormalizer.normalize(topic) : nil)
        // Original script: interlinear → snippets → any lexicon module’s pre-extracted lemma
        let greek = {
            var candidates = session.strongHits.map(\.greek) + ctx.originalSnippets
            if let s = session.lexiconEntry?.originalScript { candidates.append(s) }
            return candidates.first(where: {
                !$0.isEmpty
                    && !StrongResolve.isMorphologyCode($0)
                    && !StrongResolve.isDottedAnalyticalMorph($0)
            }) ?? ""
        }()
        // Pronunciation for **every** lexicon module (not only Multilexico)
        let translit: String = {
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

        // Size headline fonts from the longer of the two surface forms
        let maxChars = max(spanish?.count ?? 0, greek.count, 4)
        let headlineSize = min(
            max(22, themes.bodyFontSize + 8),
            max(18, CGFloat(34 - max(0, maxChars - 8)))
        )

        VStack(alignment: .leading, spacing: 12) {
            Label(ctx.locationLabel, systemImage: "bookmark.fill")
                .font(themes.captionFont)
                .foregroundStyle(themes.theme.secondaryText)

            // Hebrew/Greek LEFT · Spanish RIGHT (fits any word length without «»)
            HStack(alignment: .top, spacing: 12) {
                // LEFT: original language + pronunciation
                VStack(alignment: .leading, spacing: 4) {
                    Text(originalLabel)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(themes.theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if !greek.isEmpty {
                        if let s = strong, !s.isEmpty {
                            Button {
                                session.openStudyLink(.strong(s))
                            } label: {
                                Text(greek)
                                    .font(BiblicalScriptFont.body(size: headlineSize))
                                    .foregroundStyle(themes.theme.accent)
                                    .underline(true, color: themes.theme.accent.opacity(0.4))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(originalLabel): \(greek)")
                        } else {
                            Text(greek)
                                .font(BiblicalScriptFont.body(size: headlineSize))
                                .foregroundStyle(themes.theme.primaryText)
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
                .layoutPriority(1)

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
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    } else {
                        Text("—")
                            .font(themes.footnoteFont)
                            .foregroundStyle(themes.theme.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            }

            // Strong code, with the concordance link on the same line — it is a property
            // of the code, and keeping it here costs no extra vertical space.
            if let s = strong, !s.isEmpty {
                HStack(alignment: .lastTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("STRONG")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(themes.theme.secondaryText)
                        Text(s)
                            .font(themes.titleFont.weight(.semibold))
                            .foregroundStyle(themes.theme.accent)
                    }
                    Spacer(minLength: 4)
                    concordanceSection
                }
            }

            // Publisher-marked RV1960 glosses — how this Strong is actually rendered
            // in Spanish across the Bible, straight from the article's gloss run.
            if let glosses = session.lexiconEntry?.glosses, !glosses.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TRADUCCIÓN EN RV1960")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(themes.theme.secondaryText)
                    FlowChips(items: glosses, accent: false)
                }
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
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(themes.theme.accent.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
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
                showConcordance = true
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
                .foregroundStyle(themes.theme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Aparece en \(session.concordanceTotal) versículos")
            .accessibilityHint("Muestra todos los pasajes que usan este número Strong")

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
                    .foregroundStyle(accent ? themes.theme.accent : themes.theme.primaryText)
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
