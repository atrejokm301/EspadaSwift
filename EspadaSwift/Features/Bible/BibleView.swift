import SwiftUI

struct BibleView: View {
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes
    @Environment(ChromeScrollController.self) private var chrome
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var showPassagePicker = false
    @State private var showThemePicker = false
    @State private var showCrossReferences = false
    @State private var highlightVerse: Int?
    /// Study mode: tappable words + Strong chips (needed for dict/lex sync).
    /// Off = denser reading; on = word study.
    @State private var studyMode = true
    /// Horizontal chapter morph (swipe left → next, right → previous) — not fling paging.
    @State private var chapterSwipe = ChapterSwipeMorphController()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if ESPADA_BETA
    @State private var keySentencesAvailable = false
    @State private var keySentenceTarget: KeySentenceTarget?
    @State private var pendingKeySentenceLink: StudyLink?
    /// Marking verses for a question: its own state, so taps never move the reading position
    /// or touch saved highlights.
    @State private var isSelectingVerses = false
    @State private var verseSelection = VerseSelection()
    @State private var showVerseQuestion = false
    @State private var verseQuestion = VerseQuestionModel()
    @State private var pendingQuestionLink: StudyLink?
    #endif

    private var usePadChrome: Bool {
        EspadaAdaptive.prefersWideChrome(horizontalSizeClass: horizontalSizeClass)
    }

    private var chapterIdentity: String {
        "\(session.book)-\(session.chapter)-\(session.activeBiblePath ?? "")"
    }

    var body: some View {
        NavigationStack {
            // Content is full-bleed; chrome overlays it so Gaussian frost can sample
            // the verse text scrolling underneath (same idea as nav + tab dock).
            Group {
                if session.isLoadingChapter {
                    ProgressView("Cargando capítulo…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = session.chapterError, session.chapterVerses.isEmpty {
                    EmptyStateView(
                        systemImage: "book.closed",
                        title: "Biblia",
                        message: err
                    )
                } else {
                    verseList
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top, spacing: 0) {
                topChrome
            }
            #if ESPADA_BETA
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isSelectingVerses {
                    verseSelectionBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.22), value: isSelectingVerses)
            #endif
            .animation(.easeInOut(duration: 0.22), value: chrome.isHidden)
            .animation(.easeInOut(duration: 0.18), value: session.contextBannerText)
            .espadaThemedScreen()
            .navigationTitle("Biblia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        chrome.show()
                        showThemePicker = true
                    } label: {
                        Image(systemName: "paintpalette.fill")
                    }
                    .accessibilityLabel("Temas")
                    // iPad: popover from the palette; iPhone: falls back to sheet
                    .popover(isPresented: $showThemePicker, arrowEdge: .top) {
                        ThemePickerView()
                            .espadaThemePopoverFrame(wide: usePadChrome)
                            .presentationCompactAdaptation(.sheet)
                    }
                }
                #if ESPADA_BETA
                // In the top bar: the pill row has no room left for the chapter name.
                if keySentencesAvailable {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Button {
                                chrome.show()
                                keySentenceTarget = KeySentenceTarget(
                                    book: session.book, chapter: session.chapter, verse: session.verse
                                )
                            } label: {
                                Label(
                                    "Frases clave de \(BibleBooks.reference(book: session.book, chapter: session.chapter, verse: session.verse))",
                                    systemImage: "text.quote"
                                )
                            }
                            Button {
                                startSelectingVerses()
                            } label: {
                                Label("Seleccionar versículos y preguntar", systemImage: "checkmark.circle")
                            }
                        } label: {
                            Image(systemName: "text.quote")
                        }
                        .accessibilityLabel("Frases clave y preguntas")
                    }
                }
                #endif
                ToolbarItem(placement: .topBarTrailing) {
                    ModulePickerMenu(
                        title: "Biblia",
                        kind: .bible,
                        modules: store.modules(of: .bible),
                        selectedPath: session.activeBiblePath
                    ) { path in
                        chrome.show()
                        session.setActiveModule(path: path, kind: .bible)
                    }
                }
            }
            .onChange(of: showPassagePicker) { _, open in
                if open { chrome.show() }
            }
            .onChange(of: showThemePicker) { _, open in
                if open { chrome.show() }
            }
            .onChange(of: showCrossReferences) { _, open in
                if open { chrome.show() }
            }
            .sheet(isPresented: $showCrossReferences) {
                CrossReferenceSheet()
            }
            .sheet(item: Binding(
                get: { highlightVerse.map { IdentifiedVerse(id: $0) } },
                set: { highlightVerse = $0?.id }
            )) { item in
                HighlightSheet(
                    reference: BibleBooks.reference(book: session.book, chapter: session.chapter, verse: item.id),
                    current: session.highlightColor(for: item.id),
                    onPick: { color in
                        session.setHighlight(color, verse: item.id)
                    },
                    onOpenCommentary: {
                        session.selectVerse(item.id)
                        session.focusedTab = .commentary
                        session.focusToken = UUID()
                    }
                )
            }
            #if ESPADA_BETA
            .sheet(item: $keySentenceTarget, onDismiss: {
                if let link = pendingKeySentenceLink {
                    pendingKeySentenceLink = nil
                    session.openStudyLink(link)
                }
            }) { target in
                KeySentencesSheet(target: target) { link in
                    pendingKeySentenceLink = link
                    keySentenceTarget = nil
                }
            }
            .sheet(isPresented: $showVerseQuestion, onDismiss: {
                if let link = pendingQuestionLink {
                    pendingQuestionLink = nil
                    session.openStudyLink(link)
                }
            }) {
                VerseQuestionSheet(selection: verseSelection.sorted, model: verseQuestion) { link in
                    pendingQuestionLink = link
                    showVerseQuestion = false
                }
            }
            .task(id: chapterIdentity) {
                keySentencesAvailable = OnDeviceKeySentencePicker.isAvailable
            }
            // A memory warning trims the list and forgets it: marking needs it whole again.
            .task(id: "\(isSelectingVerses)-\(session.isShowingCurrentChapter)") {
                if isSelectingVerses, !session.isShowingCurrentChapter {
                    await session.reloadChapter()
                }
            }
            #endif
            .task(id: "\(session.activeBiblePath ?? "")-\(session.book)-\(session.chapter)") {
                await session.reloadChapter()
            }
        }
    }

    /// Under system frosted nav: floating glass pills (Kavsoft / Fitness+ style).
    @ViewBuilder
    private var topChrome: some View {
        VStack(spacing: 6) {
            if let banner = session.contextBannerText {
                ContextBanner(text: banner) {
                    session.clearSelection()
                }
            }
            if !chrome.isHidden {
                controlBar
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    /// Floating capsules — plain HStack so taps work (no ScrollView steal).
    private var controlBar: some View {
        HStack(spacing: 8) {
            Button {
                chrome.show()
                showPassagePicker = true
            } label: {
                HStack(spacing: 4) {
                    Text(locationPillTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(themes.theme.background)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule(style: .continuous).fill(themes.theme.primaryText))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Elegir libro y capítulo")
            .layoutPriority(1)
            .popover(isPresented: $showPassagePicker, arrowEdge: .top) {
                PassagePickerView(
                    selectedBook: session.book,
                    selectedChapter: session.chapter
                ) { book, chapter in
                    session.goTo(book: book, chapter: chapter, verse: 1)
                }
                .espadaPassagePopoverFrame(wide: usePadChrome)
                .presentationCompactAdaptation(.sheet)
            }

            RecentVersesMenu {
                chrome.show()
            }

            CrossReferenceMenuButton(isPresented: $showCrossReferences) {
                chrome.show()
            }

            Spacer(minLength: 4)

            glassIconPill(
                systemName: studyMode ? "text.magnifyingglass" : "text.alignleft",
                label: studyMode ? "Modo estudio activo" : "Modo lectura",
                emphasized: studyMode
            ) {
                studyMode.toggle()
                if studyMode { session.ensureTokensForSelectedVerse() }
            }

            glassIconPill(systemName: "chevron.left", label: "Capítulo anterior") {
                session.previousChapter()
            }

            glassIconPill(systemName: "chevron.right", label: "Capítulo siguiente") {
                session.nextChapter()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var locationPillTitle: String {
        let name = BibleBooks.name(for: session.book)
        if !usePadChrome, name.count > 14 {
            let abbr = BibleBooks.book(number: session.book)?.abbreviation ?? name
            return "\(abbr) \(session.chapter)"
        }
        return "\(name) \(session.chapter)"
    }

    @ViewBuilder
    private func glassIconPill(
        systemName: String,
        label: String,
        emphasized: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            if emphasized {
                Image(systemName: systemName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(themes.theme.background)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(themes.theme.primaryText))
                    .contentShape(Circle())
            } else {
                Image(systemName: systemName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(themes.theme.primaryText)
                    .frame(width: 38, height: 38)
                    .contentShape(Circle())
                    .espadaGlassChip(shape: Circle(), liquid: true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var verseList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(session.chapterVerses) { row in
                        let studied = isStudied(row.verse)
                        // Section titles sit above their verse, outside its selection box;
                        // the scroll anchor covers both, so a jump to the verse shows them.
                        VStack(alignment: .leading, spacing: 0) {
                            if !row.headings.isEmpty {
                                VerseHeadingsView(
                                    titles: row.headings,
                                    verse: row.verse,
                                    tokens: studied ? session.selectedVerseTokens : nil,
                                    opensChapter: row.verse == session.chapterVerses.first?.verse,
                                    onSelect: { tapVerse(row.verse) }
                                )
                            }
                            VerseRowView(
                                row: row,
                                isSelected: isMarked(row.verse),
                                highlight: session.highlightColor(for: row.verse),
                                tokens: studied ? session.selectedVerseTokens.verseBody : nil,
                                studyMode: studied,
                                onSelect: {
                                    tapVerse(row.verse)
                                },
                                onHighlight: {
                                    holdVerse(row.verse)
                                }
                            )
                            #if ESPADA_BETA
                            .accessibilityAddTraits(isSelectingVerses && isMarked(row.verse) ? .isSelected : [])
                            #endif
                            if !row.trailing.isEmpty {
                                // A title the last verse carries for the next chapter.
                                VerseHeadingsView(
                                    titles: row.trailing,
                                    verse: row.verse,
                                    tokens: nil,
                                    opensChapter: false,
                                    onSelect: { tapVerse(row.verse) }
                                )
                            }
                        }
                        .id(row.verse)
                    }
                }
                .espadaReadingMargins(fontSize: themes.bodyFontSize)
                .espadaTrackScrollForChrome(chrome)
            }
            .espadaProMotionScroll()
            .espadaReadingScrollChrome(chrome)
            // Soft morph dissolve between chapters (spring settle — no fling).
            .espadaChapterSwipeMorph(
                controller: chapterSwipe,
                reduceMotion: reduceMotion
            ) { decision in
                commitChapterSwipe(decision)
            }
            .id(chapterIdentity)
            .onChange(of: chapterIdentity) { _, _ in
                // New chapter painted → materialize incoming morph.
                if chapterSwipe.isCommitting || chapterSwipe.opacity < 1 {
                    chapterSwipe.materializeIncoming()
                }
            }
            .onChange(of: session.verse) { _, v in
                scrollToVerse(proxy, verse: v, animated: true)
            }
            // After version switch (or any chapter reload), land on the same verse.
            .onChange(of: session.activeBiblePath) { _, _ in
                scrollToVerse(proxy, verse: session.verse, animated: true, delay: 0.12)
            }
            .onChange(of: session.chapterVerses.count) { _, count in
                guard count > 0 else { return }
                scrollToVerse(proxy, verse: session.verse, animated: false, delay: 0.05)
            }
            .onChange(of: session.isLoadingChapter) { _, loading in
                if !loading, !session.chapterVerses.isEmpty {
                    scrollToVerse(proxy, verse: session.verse, animated: true, delay: 0.08)
                    // Ensure morph completes when SQLite finishes mid-animation.
                    if chapterSwipe.isCommitting {
                        chapterSwipe.materializeIncoming()
                    }
                }
            }
            // Pull down near top while chrome is hidden → reveal tools (vertical only).
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onEnded { value in
                        let dx = abs(value.translation.width)
                        let dy = value.translation.height
                        // Don't steal chapter morph; only vertical pull-down.
                        if dy > 40, dy > dx * 1.25 {
                            chrome.show()
                        }
                    }
            )
        }
    }

    private func isStudied(_ verse: Int) -> Bool {
        #if ESPADA_BETA
        if isSelectingVerses { return false } // plain rows: a tap marks the verse, not a word
        #endif
        return studyMode && verse == session.verse
    }

    private func isMarked(_ verse: Int) -> Bool {
        #if ESPADA_BETA
        if isSelectingVerses {
            return session.isShowingCurrentChapter && verseSelection.contains(selectedVerse(verse))
        }
        #endif
        return verse == session.verse
    }

    private func tapVerse(_ verse: Int) {
        #if ESPADA_BETA
        if isSelectingVerses {
            if session.isShowingCurrentChapter {
                verseSelection.toggle(selectedVerse(verse))
            }
            return
        }
        #endif
        session.selectVerse(verse)
    }

    private func holdVerse(_ verse: Int) {
        #if ESPADA_BETA
        if isSelectingVerses { return }
        #endif
        session.selectVerse(verse)
        highlightVerse = verse
    }

    #if ESPADA_BETA
    private func selectedVerse(_ verse: Int) -> SelectedVerse {
        SelectedVerse(book: session.book, chapter: session.chapter, verse: verse)
    }

    /// Starts from the verse already open, so asking about one verse takes no extra tap.
    private func startSelectingVerses() {
        chrome.show()
        verseSelection.clear()
        if session.isShowingCurrentChapter,
           session.chapterVerses.contains(where: { $0.verse == session.verse }) {
            verseSelection.toggle(selectedVerse(session.verse))
        }
        verseQuestion.reset()
        isSelectingVerses = true
    }

    private func stopSelectingVerses() {
        isSelectingVerses = false
        verseSelection.clear()
        verseQuestion.reset()
    }

    private var verseSelectionBar: some View {
        let chapter = session.isShowingCurrentChapter
            ? session.chapterVerses.map { selectedVerse($0.verse) }
            : []
        let wholeChapter = verseSelection.containsAll(of: chapter)
        let count = verseSelection.count
        return HStack(spacing: 8) {
            Button {
                stopSelectingVerses()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(themes.theme.primaryText)
                    .frame(width: 44, height: 44)
                    .background(themes.theme.background.opacity(0.7), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Terminar selección")

            // The count gives way first: the two actions must always read in full.
            ViewThatFits(in: .horizontal) {
                Text(verbatim: count == 1 ? "1 versículo" : "\(count) versículos")
                Text(verbatim: "\(count) vers.")
                Text(verbatim: "\(count)")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(themes.theme.primaryText)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(count == 1 ? "1 versículo seleccionado" : "\(count) versículos seleccionados")

            Button {
                verseSelection.toggleChapter(chapter)
            } label: {
                Text(verbatim: wholeChapter ? "Quitar" : "Capítulo")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(themes.theme.primaryText)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(themes.theme.background.opacity(0.7), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .disabled(chapter.isEmpty)
            .accessibilityLabel(wholeChapter ? "Quitar todo el capítulo" : "Seleccionar todo el capítulo")

            Button {
                showVerseQuestion = true
            } label: {
                Text("Preguntar")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(themes.theme.background)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(themes.theme.primaryText, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .disabled(verseSelection.isEmpty)
            .opacity(verseSelection.isEmpty ? 0.4 : 1)
        }
        .padding(8)
        .background(themes.theme.card, in: Capsule())
        .overlay(Capsule().strokeBorder(themes.theme.hairline, lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
    #endif

    private func commitChapterSwipe(_ decision: ChapterSwipeDecision) {
        chrome.show()
        switch decision {
        case .next:
            session.nextChapter()
        case .previous:
            session.previousChapter()
        case .none:
            chapterSwipe.resetVisuals(animated: true)
        }
        // If BCV didn't change (e.g. already at Genesis 1), cancel morph.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if chapterSwipe.isCommitting, session.isLoadingChapter == false {
                // Edge of Bible: still materialize so we don't stay faded out.
                // Identity may be unchanged — force materialize.
                chapterSwipe.materializeIncoming()
            }
        }
    }

    private func scrollToVerse(
        _ proxy: ScrollViewProxy,
        verse: Int,
        animated: Bool,
        delay: TimeInterval = 0
    ) {
        let work = {
            if animated {
                withAnimation(.easeOut(duration: 0.22)) {
                    proxy.scrollTo(verse, anchor: .center)
                }
            } else {
                proxy.scrollTo(verse, anchor: .center)
            }
        }
        if delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}

private struct IdentifiedVerse: Identifiable {
    let id: Int
}

struct VerseRowView: View {
    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes

    let row: VerseRow
    let isSelected: Bool
    let highlight: HighlightColor?
    let tokens: [VerseToken]?
    let studyMode: Bool
    let onSelect: () -> Void
    let onHighlight: () -> Void

    private let corner: CGFloat = 18

    var body: some View {
        // One version only: never stack a second Bible (e.g. RV1960) under the active text.
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Group {
                if studyMode, let tokens, !tokens.isEmpty {
                    TokenFlowView(tokens: tokens, verse: row.verse)
                } else {
                    // Global red-letter reading path (WOC from module markup)
                    // `body`: the verse without the section titles its cell stores.
                    RedLetterText(raw: row.body, plainFallback: row.plain, verseNumber: row.verse, rtfCell: row.bodyIsRTF)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { onSelect() }
            .onLongPressGesture(minimumDuration: 0.35) { onHighlight() }
        }
        .padding(.horizontal, ReadingMetrics.rowInset(fontSize: themes.bodyFontSize))
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(backgroundFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(isSelected ? themes.theme.selectionStroke : Color.clear, lineWidth: 1.25)
        )
    }

    private var backgroundFill: Color {
        if let highlight {
            return highlight.color
        }
        if isSelected {
            return themes.theme.selectionFill
        }
        return Color.clear
    }
}

struct TokenFlowView: View {
    /// What the tokens are: the verse's text, or one of its section titles (drawn as a
    /// centred heading, with the same taps).
    enum Style {
        case verse
        case title
        case minorTitle
    }

    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes
    let tokens: [VerseToken]
    let verse: Int
    var style: Style = .verse

    var body: some View {
        WrappingHStack(alignment: style == .verse ? .leading : .center, spacing: 3) {
            if style == .verse {
                // Same inline marker as the reading path, so switching modes does not
                // shift the text column.
                Text("\(verse)\u{2009}")
                    .font(BibleFont.bold(
                        size: ReadingMetrics.verseNumberSize(fontSize: themes.bodyFontSize),
                        family: themes.readingFontFamily
                    ))
                    .foregroundStyle(themes.theme.secondaryText)
                    .baselineOffset(themes.bodyFontSize * 0.28)
                    .accessibilityLabel("Versículo \(verse)")
            }

            ForEach(tokens) { token in
                tokenView(token)
            }
        }
    }

    private func ink(for token: VerseToken) -> Color {
        if token.isWordsOfChrist { return themes.theme.wordsOfChrist }
        return style == .minorTitle ? themes.theme.secondaryText : themes.theme.primaryText
    }

    /// Hebrew / Greek → Libertinus Serif only; Latin → selected reading family.
    private func tokenFont(for token: VerseToken, caption: Bool = false) -> Font {
        let size = caption
            ? max(11, themes.bodyFontSize - 4)
            : VerseHeadingsView.fontSize(style, body: themes.bodyFontSize)
        if ScriptText.isPrimarilyHebrewOrGreek(token.text) {
            return BiblicalScriptFont.body(size: size)
        }
        if caption {
            return BibleFont.caption(size: themes.bodyFontSize, family: themes.readingFontFamily)
        }
        return VerseHeadingsView.font(style, body: themes.bodyFontSize, family: themes.readingFontFamily)
    }

    @ViewBuilder
    private func tokenView(_ token: VerseToken) -> some View {
        switch token.kind {
        case .whitespace:
            Text(" ")
                .font(tokenFont(for: token))
        case .punctuation:
            Text(token.text)
                .font(tokenFont(for: token))
                .foregroundStyle(ink(for: token))
        case .strong:
            Button {
                let nearby = nearbyWord(for: token)
                session.tapStrong(token.text, nearbyWord: nearby, verseNumber: verse)
            } label: {
                Text(token.text)
                    .font(BibleFont.caption(size: themes.bodyFontSize, family: themes.readingFontFamily))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.indigo.opacity(0.85), in: Capsule())
            }
            .buttonStyle(.plain)
        case .word, .other:
            if token.isTappableWord {
                Button {
                    session.tapWord(token, verseNumber: verse)
                } label: {
                    Text(token.text)
                        .font(tokenFont(for: token))
                        .foregroundStyle(ink(for: token))
                        .underline(token.strongCodes.isEmpty == false, color: .indigo.opacity(0.45))
                }
                .buttonStyle(.plain)
            } else {
                Text(token.text)
                    .font(tokenFont(for: token))
                    .foregroundStyle(ink(for: token))
            }
        }
    }

    private func nearbyWord(for strong: VerseToken) -> String? {
        // 1) Word token that is *linked* to this Strong code (most accurate)
        let target = Set(StrongNormalizer.candidates(strong.text))
        if !target.isEmpty,
           let linked = tokens.first(where: { tok in
               tok.kind == .word
                   && StrongResolve.isPlausibleSpanishGloss(tok.text)
                   && tok.strongCodes.contains {
                       !Set(StrongNormalizer.candidates($0)).isDisjoint(with: target)
                   }
           }) {
            return linked.text
        }

        guard let idx = tokens.firstIndex(of: strong) else {
            if let w = session.selectedWord, StrongResolve.isPlausibleSpanishGloss(w) {
                return w
            }
            return nil
        }

        // 2) Interlinear order is typically STRONG then Spanish (blu) — look forward first
        for i in (idx + 1)..<tokens.count {
            if tokens[i].kind == .word, StrongResolve.isPlausibleSpanishGloss(tokens[i].text) {
                return tokens[i].text
            }
            // Stop at the next Strong so we don't steal a later word's gloss
            if tokens[i].kind == .strong { break }
        }
        // 3) Fallback: nearest previous Spanish (within one Strong gap)
        for i in stride(from: idx - 1, through: 0, by: -1) {
            if tokens[i].kind == .word, StrongResolve.isPlausibleSpanishGloss(tokens[i].text) {
                return tokens[i].text
            }
            if tokens[i].kind == .strong { break }
        }
        if let w = session.selectedWord, StrongResolve.isPlausibleSpanishGloss(w) {
            return w
        }
        return nil
    }
}

/// Simple wrapping horizontal stack for verse tokens.
struct WrappingHStack: Layout {
    var alignment: HorizontalAlignment = .leading
    var spacing: CGFloat = 4

    /// Natural size, never wider than the row. An item that does not fit is offered the
    /// full width so it can wrap or truncate itself instead of overflowing.
    private func clampedSize(of sub: LayoutSubview, toWidth width: CGFloat) -> CGSize {
        let natural = sub.sizeThatFits(.unspecified)
        guard width.isFinite, natural.width > width else { return natural }
        return sub.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0

        for sub in subviews {
            // Clamp to the container: measuring unconstrained let a single long item
            // (a mis-parsed gloss, a long reference) draw straight past the card edge
            // and off the screen.
            let size = clampedSize(of: sub, toWidth: maxWidth)
            if x + size.width > maxWidth, x > 0 {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        // Only a centred stack (section titles) needs to know its rows before placing them.
        var row: [(sub: LayoutSubview, origin: CGPoint, size: CGSize)] = []

        func placeRow() {
            guard alignment == .center, !row.isEmpty else { return }
            let used = (row.last.map { $0.origin.x + $0.size.width } ?? bounds.minX) - bounds.minX
            let shift = max(0, (bounds.width - used) / 2)
            for item in row {
                item.sub.place(
                    at: CGPoint(x: item.origin.x + shift, y: item.origin.y),
                    proposal: ProposedViewSize(item.size)
                )
            }
            row.removeAll(keepingCapacity: true)
        }

        for sub in subviews {
            let size = clampedSize(of: sub, toWidth: bounds.width)
            if x + size.width > bounds.maxX, x > bounds.minX {
                placeRow()
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            if alignment == .center {
                row.append((sub, CGPoint(x: x, y: y), size))
            } else {
                sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        placeRow()
    }
}
