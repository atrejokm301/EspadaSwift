import SwiftUI

struct BibleView: View {
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes
    @Environment(ChromeScrollController.self) private var chrome
    @Environment(VoiceReader.self) private var voice: VoiceReader?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.espadaWideWindow) private var wideWindow
    @Environment(\.espadaSidewaysWindow) private var sidewaysWindow

    @State private var showThemePicker = false
    @State private var showCrossReferences = false
    @State private var highlightVerse: HeldVerse?
    /// The verse held on the iPhone Duo's inner display: its panel opens beside it.
    @State private var heldVerse: HeldVerse?
    /// «Escuchar desde aquí» was chosen in the held verse's panel, which is closing.
    @State private var listenFrom: Int?
    /// Study mode: tappable words + Strong chips (needed for dict/lex sync).
    /// Off = denser reading; on = word study.
    @State private var studyMode = true
    /// Horizontal chapter morph (swipe left → next, right → previous) — not fling paging.
    @State private var chapterSwipe = ChapterSwipeMorphController()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Book spread (the Duo's inner display held open): its place, kept across chapter loads.
    @State private var bookState = BookReaderState()
    /// The reader can switch the book spread off and keep scrolling; remembered.
    @AppStorage(BookLayoutPolicy.enabledKey) private var bookLayoutEnabled = true
    @State private var contentSize: CGSize = .zero

    private var usePadChrome: Bool {
        EspadaAdaptive.prefersWideChrome(horizontalSizeClass: horizontalSizeClass, wideWindow: wideWindow)
    }

    /// The window can show the chapter as an open book (see `BookLayoutPolicy`).
    private var bookLayoutAvailable: Bool {
        BookLayoutPolicy.isAvailable(wideWindow: wideWindow, isPad: EspadaAdaptive.isPadDevice, size: contentSize)
    }

    private var bookLayoutActive: Bool {
        bookLayoutEnabled && bookLayoutAvailable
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
                    onOnePage(ProgressView("Cargando capítulo…"))
                } else if let err = session.chapterError, session.chapterVerses.isEmpty {
                    onOnePage(EmptyStateView(
                        systemImage: "book.closed",
                        title: "Biblia",
                        message: err
                    ))
                    // Nothing here can bring hidden bars back: show them.
                    .onAppear { chrome.show() }
                } else if bookLayoutActive {
                    BookSpreadView(state: bookState, studyMode: studyMode, onHighlight: openVersePanel)
                } else {
                    verseList
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The whole window, bars and rails included: the same in book and list, so the
            // choice between them never depends on the layout it makes.
            .onGeometryChange(for: CGSize.self) { proxy in
                let insets = proxy.safeAreaInsets
                return CGSize(
                    width: proxy.size.width + insets.leading + insets.trailing,
                    height: proxy.size.height + insets.top + insets.bottom
                )
            } action: { size in
                if size != contentSize { bookState.windowResizes() }
                contentSize = size
            }
            // The book's pages, under the text: here, not in the spread, which is taken down
            // while a chapter loads. And not on the group itself, where each of its branches has
            // its own background: the pages were built anew twice on every chapter.
            .background {
                if bookLayoutActive { BookPagesLayer(state: bookState) }
            }
            // The book spread: its tools stand in a column at the left, clear of the pages.
            .safeAreaInset(edge: .leading, spacing: 0) {
                if bookLayoutActive {
                    BookToolRail(studyMode: $studyMode, showCrossReferences: $showCrossReferences, book: bookState)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .safeAreaBar(edge: .top, spacing: 0) {
                topChrome
            }
            // Nothing is typed into the book: a keyboard raised in a panel over it (the search
            // of the Bible list) must not push the pages up behind the panel. The frame lets
            // them fit in what the keyboard leaves while that is measured: the tools are taller,
            // and the lot was centred over it, 42 pt up.
            .frame(minHeight: 0, maxHeight: .infinity)
            .ignoresSafeArea(bookLayoutActive ? .keyboard : [], edges: .bottom)
            .animation(.easeInOut(duration: 0.22), value: chrome.isHidden)
            .animation(.easeInOut(duration: 0.18), value: session.contextBannerText)
            .espadaThemedScreen()
            .navigationTitle("Biblia")
            .navigationBarTitleDisplayMode(.inline)
            // The book spread has every tool in its rail: no bar over the pages.
            .toolbar(bookLayoutActive ? .hidden : .automatic, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        chrome.show()
                        showThemePicker = true
                    } label: {
                        Image(systemName: "paintpalette.fill")
                    }
                    .accessibilityLabel("Temas")
                    // iPad and the Duo's inner display: popover from the palette; iPhone: falls back to sheet
                    .steadyPopover(isPresented: $showThemePicker, arrowEdge: .top) {
                        ThemePickerView(closesForReadingView: bookLayoutAvailable)
                            .espadaThemePopoverFrame(wide: usePadChrome)
                            .presentationCompactAdaptation(.sheet)
                    }
                }
                // The book has it in its rail: two of them would each open the panel.
                if !bookLayoutActive {
                    ToolbarItem(placement: .topBarLeading) {
                        ListenButton(inBar: true) { chrome.show() }
                    }
                }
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
            .onChange(of: showThemePicker) { _, open in
                if open { chrome.show() }
            }
            .onChange(of: showCrossReferences) { _, open in
                if open { chrome.show() }
            }
            .onChange(of: bookLayoutActive) { _, active in
                chrome.keepsTabBarVisible = active
                // The book never hides its tools, and the list starts with its bars out.
                chrome.show()
                if active {
                    // Open the book where the list was being read.
                    bookState.landing = .verse(bookState.listTopVerse ?? session.verse)
                } else {
                    // And the list where the book was open.
                    bookState.handOffToList()
                }
            }
            .onChange(of: chapterIdentity) { _, _ in
                bookState.placeList(at: nil)
                // A voice reading aloud goes on to the next chapter by itself: a colour chosen in
                // the panel would have gone on that one's verse.
                heldVerse = nil
                highlightVerse = nil
            }
            .onAppear {
                chrome.keepsTabBarVisible = bookLayoutActive
            }
            .onDisappear {
                chrome.keepsTabBarVisible = false
            }
            .sheet(isPresented: $showCrossReferences) {
                CrossReferenceSheet()
            }
            .sheet(item: $highlightVerse) { held in
                versePanel(held)
            }
            .coordinateSpace(.named(HeldVerse.space))
            .steadyPopover(item: $heldVerse, attachmentAnchor: .rect(.rect(panelPlace.anchor)), arrowEdge: panelPlace.edge) { held in
                versePanel(held)
                    .presentationCompactAdaptation(.sheet)
            }
            // The phone turned or unfolded: the verse stands somewhere else now.
            .onChange(of: [wideWindow, sidewaysWindow]) { _, _ in
                if EspadaAdaptive.opensBeside(wideWindow: wideWindow) { heldVerse = nil }
            }
            .task(id: "\(session.activeBiblePath ?? "")-\(session.book)-\(session.chapter)") {
                await session.reloadChapter()
            }
        }
    }

    /// A hold on a verse: its panel opens beside it where there is room, else as a sheet.
    private func openVersePanel(_ held: HeldVerse) {
        if EspadaAdaptive.opensBeside(wideWindow: wideWindow) { heldVerse = held } else { highlightVerse = held }
    }

    /// Where the held verse's panel points, and which of its edges carries the arrow. It opens to
    /// the side, with the screen's whole height for the verse's words: under the verse or over it
    /// they had to be scrolled. In the book that is over the facing page. In the list, where a verse
    /// is as wide as the page, it opens from the verse's middle, or as far before it as the panel
    /// needs on a phone held upright (its width, and 24 pt for its arrow and the screen's edge).
    private var panelPlace: (anchor: CGRect, edge: Edge?) {
        guard let verse = heldVerse?.frame else { return (.zero, nil) }
        if bookLayoutActive { return (verse, verse.midX < contentSize.width / 2 ? .leading : .trailing) }
        let end = min(verse.midX, contentSize.width - EspadaAdaptive.duoPopoverIdeal.width - 24)
        return (CGRect(x: verse.minX, y: verse.minY, width: max(0, end - verse.minX), height: verse.height), .leading)
    }

    /// What a held verse can have done to it: a highlight, its copy, its commentary.
    private func versePanel(_ held: HeldVerse) -> some View {
        let verse = held.id
        let reference = BibleBooks.reference(book: session.book, chapter: session.chapter, verse: verse)
        let row = session.chapterVerses.first(where: { $0.verse == verse })
        let words = row.flatMap { MarkableVerse($0, wordings: session.wordHighlights(for: verse), held: held.word) }
        return HighlightSheet(
            reference: reference,
            current: session.highlightColor(for: verse),
            copyText: VerseCopyText.make(
                // As the reader shows it (no Strong codes, the red letters' text).
                text: row.map(\.shownText),
                reference: reference,
                bible: activeBibleName
            ),
            words: words,
            onPick: { color in
                session.setHighlight(color, verse: verse)
            },
            onPickWords: { color, picked in
                guard let words else { return }
                session.setWordHighlight(color, words: picked, of: words.words.list, verse: verse)
            },
            onOpenCommentary: {
                session.selectVerse(verse)
                session.focusedTab = .commentary
                session.focusToken = UUID()
            },
            onListen: voice == nil ? nil : { listenFrom = verse }
        )
        // Once the panel is gone: the voice's own may have to open in its place.
        .onDisappear {
            guard let verse = listenFrom else { return }
            listenFrom = nil
            chrome.show()
            voice?.listen(session, bible: activeBibleName, from: verse)
        }
    }

    private var activeBibleName: String? {
        store.modules.first(where: { $0.path == session.activeBiblePath })?.displayName
    }

    /// Under system frosted nav: floating glass pills (Kavsoft / Fitness+ style).
    @ViewBuilder
    private var topChrome: some View {
        VStack(spacing: 6) {
            // The book shows the banner itself, in its running heads' band (BookSpreadView).
            if let banner = session.contextBannerText, !bookLayoutActive {
                ContextBanner(text: banner) {
                    session.clearSelection()
                }
            }
            // The book spread keeps these tools in its rail.
            if !chrome.isHidden, !bookLayoutActive {
                controlBar
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    /// Floating capsules — plain HStack so taps work (no ScrollView steal).
    private var controlBar: some View {
        // The tools stand a little closer where the passage needs the room («Sal | 119 | v150»
        // on the Duo closed).
        let gap = Spacer(minLength: 6).frame(maxWidth: 8)
        return HStack(spacing: 0) {
            PassageControl(axis: .horizontal) {
                chrome.show()
            }
            .layoutPriority(1)
            gap

            RecentVersesMenu {
                chrome.show()
            }
            gap

            CrossReferenceMenuButton(isPresented: $showCrossReferences) {
                chrome.show()
            }

            Spacer(minLength: 12)

            if bookLayoutAvailable {
                glassIconPill(
                    systemName: "book.pages",
                    label: bookLayoutEnabled ? "Vista de libro activada" : "Vista de libro desactivada",
                    emphasized: bookLayoutEnabled
                ) {
                    bookLayoutEnabled.toggle()
                }
                gap
            }

            glassIconPill(
                systemName: studyMode ? "text.magnifyingglass" : "text.alignleft",
                label: studyMode ? "Modo estudio activo" : "Modo lectura",
                emphasized: studyMode
            ) {
                studyMode.toggle()
                if studyMode { session.ensureTokensForSelectedVerse() }
            }
            gap

            glassIconPill(systemName: "chevron.left", label: "Capítulo anterior") {
                session.previousChapter()
            }
            gap

            glassIconPill(systemName: "chevron.right", label: "Capítulo siguiente") {
                session.nextChapter()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    /// A message in the chapter's place: on the open book's right page, not across its fold.
    private func onOnePage(_ message: some View) -> some View {
        HStack(spacing: 0) {
            if bookLayoutActive { Color.clear }
            message.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func glassIconPill(
        systemName: String,
        label: String,
        emphasized: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        GlassIconPill(systemName: systemName, label: label, emphasized: emphasized, action: action)
    }

    private var verseList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(session.chapterVerses) { row in
                        // Section titles sit above their verse, outside its selection box;
                        // the scroll anchor covers both, so a jump to the verse shows them.
                        VerseBlockView(row: row, studyMode: studyMode, onHighlight: openVersePanel)
                            .id(row.verse)
                    }
                }
                // Lets the list report its top verse, so the book spread opens there.
                .scrollTargetLayout()
                .background { EnclosingScrollView { bookState.list = $0 } }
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
            // (Inside the chapter's identity as a precaution: outside it, the tests saw no difference.)
            .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.3) { verses in
                bookState.listShows(verses)
            }
            .id(chapterIdentity)
            // The phone folded or turned: the lines are longer or shorter now, and the list kept
            // its offset in points (Salmo 119 went from verse 143 to 172). Back to the same verse,
            // once the window has its size: it passes through others on the way.
            .task(id: contentSize) {
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled, let verse = bookState.placeAfterResize(),
                      verse != session.chapterVerses.first?.verse else { return }
                proxy.scrollTo(verse, anchor: .top)
            }
            // A list just built stands at the chapter's beginning.
            .onFirstAppear {
                // Back from the book spread: open the list where the book was. Read a beat
                // later, once the book has handed over (SwiftUI does not order the two).
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    if let verse = bookState.takeListHandoff(chapter: session.lastPresentedChapterKey) {
                        proxy.scrollTo(verse, anchor: .top)
                        bookState.placeList(at: verse)
                    } else if session.verse > 1 {
                        // As the app opens, or after «Cargando capítulo…» has stood in its place
                        // (a verse of Recientes): at the verse that the passage button names.
                        proxy.scrollTo(session.verse, anchor: .center)
                        bookState.placeList(at: session.verse)
                    }
                }
            }
            .onChange(of: chapterIdentity) { _, _ in
                // New chapter painted → materialize incoming morph.
                if chapterSwipe.isCommitting || chapterSwipe.opacity < 1 {
                    chapterSwipe.materializeIncoming()
                }
            }
            .onChange(of: session.verse) { _, v in
                // A held verse stays under the finger, where its panel points at it.
                if heldVerse?.id != v { scrollToVerse(proxy, verse: v, animated: true) }
            }
            .onChange(of: session.placeAsked) { _, _ in
                scrollToVerse(proxy, verse: session.verse, animated: true)
            }
            // After version switch (or any chapter reload), land on the same verse.
            .onChange(of: session.activeBiblePath) { _, _ in
                scrollToVerse(proxy, verse: session.verse, animated: true, delay: 0.12)
            }
            // (By its key: another chapter can be as long, and be asked for at the same verse.)
            .onChange(of: session.lastPresentedChapterKey) { _, _ in
                guard !session.chapterVerses.isEmpty else { return }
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
        delay: TimeInterval = 0,
        anchor: UnitPoint = .center
    ) {
        let work = {
            // It glides to a verse on screen. To one farther off it goes at once: over lines not
            // laid out yet a glide lost its way (the list stayed where it was, or stopped short of
            // the chapter's beginning or past it), and a flick still under way took it along.
            if animated, bookState.listIsNear(verse) {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                    proxy.scrollTo(verse, anchor: anchor)
                }
            } else {
                bookState.list?.stopScrollingAndZooming()
                proxy.scrollTo(verse, anchor: anchor)
            }
        }
        if delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}

/// Hands over the scroll view it stands in: SwiftUI has no way to stop a flick.
private struct EnclosingScrollView: UIViewRepresentable {
    let found: (UIScrollView) -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.found = found
        probe.isUserInteractionEnabled = false
        probe.isAccessibilityElement = false
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {}

    final class Probe: UIView {
        var found: ((UIScrollView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var around = superview
            while let view = around, !(view is UIScrollView) { around = view.superview }
            if let scroll = around as? UIScrollView { found?(scroll) }
        }
    }
}

/// A verse held under a finger, and where it stands in the reader (`HeldVerse.space`).
struct HeldVerse: Identifiable {
    let id: Int
    let frame: CGRect
    /// Which of its words was held, when it is the verse open for study.
    var word: Int?

    static let space = "espada.reader"

    /// The part of a verse the reader shows: one longer than the page, or cut between two of
    /// them, goes on past the edges.
    static func visibleFrame(_ verse: GeometryProxy) -> CGRect {
        let frame = verse.frame(in: .named(space))
        guard let reader = verse.bounds(of: .named(space)) else { return frame }
        let shown = frame.intersection(reader.offsetBy(dx: frame.minX, dy: frame.minY))
        return shown.isNull ? frame : shown
    }
}

/// One verse as the reader draws it: the section titles above it, the verse, and a title
/// it carries for the next chapter. The scrolling list and the book spread draw the same
/// blocks, so a verse looks and behaves alike in both.
struct VerseBlockView: View {
    @Environment(StudySession.self) private var session

    let row: VerseRow
    let studyMode: Bool
    /// The book's hidden copy, laid out only to be measured. It looks at no selection: selecting
    /// a verse moves none of its lines, so there is nothing to measure again.
    var measuring = false
    /// Long-press: this opens the verse's panel, then the verse is selected (in that order, so
    /// the list knows not to move a verse its panel points at).
    let onHighlight: (HeldVerse) -> Void
    /// Set by a hold until this drawing of the verse has said where it stands (a verse cut between
    /// two pages is drawn on both).
    @State private var hold: Hold?
    private struct Hold {
        let word: Int?
    }

    var body: some View {
        let selected = !measuring && row.verse == session.verse
        let studied = studyMode && selected
        VStack(alignment: .leading, spacing: 0) {
            if !row.headings.isEmpty {
                VerseHeadingsView(
                    titles: row.headings,
                    verse: row.verse,
                    tokens: studied ? session.selectedVerseTokens : nil,
                    opensChapter: row.verse == session.chapterVerses.first?.verse,
                    onSelect: { session.selectVerse(row.verse) }
                )
            }
            VerseRowView(
                row: row,
                isSelected: selected,
                highlight: measuring ? nil : session.highlightColor(for: row.verse),
                marks: measuring ? [] : session.wordHighlights(for: row.verse),
                tokens: studied ? session.selectedVerseTokens.verseBody : nil,
                studyMode: studyMode,
                onSelect: {
                    session.selectVerse(row.verse)
                },
                onHighlight: { place in hold = Hold(word: place.flatMap(word(at:))) }
            )
            .background {
                // Asked once, on a hold: nothing measures the verses while they scroll.
                if let hold {
                    GeometryReader { proxy in
                        Color.clear.onAppear {
                            self.hold = nil
                            onHighlight(HeldVerse(id: row.verse, frame: HeldVerse.visibleFrame(proxy), word: hold.word))
                            session.selectVerse(row.verse)
                        }
                    }
                }
            }
            if !row.trailing.isEmpty {
                // A title the last verse carries for the next chapter.
                VerseHeadingsView(
                    titles: row.trailing,
                    verse: row.verse,
                    tokens: nil,
                    opensChapter: false,
                    onSelect: { session.selectVerse(row.verse) }
                )
            }
        }
    }

    /// Which word of the verse was held, counted as its panel does.
    private func word(at place: Range<Int>) -> Int? {
        func runs(codes: Bool) -> [BibleTextRun] {
            RedLetterText.runs(raw: row.body, plainFallback: row.plain, rtfCell: row.bodyIsRTF, codes: codes)
        }
        return VerseWords(runs(codes: studyMode), reading: runs(codes: false)).index(at: place)
    }
}

struct VerseRowView: View {
    @Environment(ThemeManager.self) private var themes

    let row: VerseRow
    let isSelected: Bool
    let highlight: HighlightColor?
    /// Its words with a colour of their own.
    let marks: [WordHighlights.Wording]
    /// The verse's words while it is the one open for study; nil otherwise.
    let tokens: [VerseToken]?
    let studyMode: Bool
    let onSelect: () -> Void
    /// With the place of the word that was held, on the verse open for study.
    let onHighlight: (Range<Int>?) -> Void

    private let corner: CGFloat = 18
    /// Space above the first line and below the last, inside the selection box.
    static let verticalPadding: CGFloat = 5
    /// How long a finger rests on a verse for its highlight and copy sheet.
    static let holdTime: Double = 0.35

    var body: some View {
        // One version only: never stack a second Bible (e.g. RV1960) under the active text.
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            // Global red-letter reading path (WOC from module markup). Open for study the verse
            // is this same text, with its words' taps laid over it (`StudyWords`).
            // `body`: the verse without the section titles its cell stores.
            // Not selectable: on iOS 27 a selectable text lays a UIKit selection layer over
            // itself, and its tap, double-tap and loupe recognizers meet every finger first, so
            // a tap selected the verse late or not at all (Kevin, 2026-12-05, worst in the
            // book). Copying is in the long-press sheet (`HighlightSheet`).
            RedLetterText(
                raw: row.body,
                plainFallback: row.plain,
                allowsSelection: false,
                verseNumber: row.verse,
                rtfCell: row.bodyIsRTF,
                showsCodes: studyMode,
                studyTokens: tokens,
                // Only the open verse has words to hold. An action cannot be compared, so one
                // given to every verse had each of them drawn again on every tap.
                onHoldWord: tokens == nil ? nil : { onHighlight($0) },
                marks: marks,
                onFill: isSelected || highlight != nil || !marks.isEmpty
            )
            .contentShape(Rectangle())
            .onTapGesture { onSelect() }
            .onLongPressGesture(minimumDuration: Self.holdTime) { onHighlight(nil) }
        }
        .padding(.horizontal, ReadingMetrics.rowInset(fontSize: themes.bodyFontSize))
        .padding(.vertical, Self.verticalPadding)
        .background(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(backgroundFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(isSelected ? themes.theme.selectionStroke : Color.clear, lineWidth: 1.25)
        )
        // The verse text is not selectable: VoiceOver reaches highlighting and copying here.
        .accessibilityAction(named: Text("Resaltar o copiar")) { onHighlight(nil) }
    }

    private var backgroundFill: Color {
        if let highlight {
            return highlight.wash(on: themes.theme)
        }
        if isSelected {
            return themes.theme.selectionFill
        }
        return Color.clear
    }
}

/// Simple wrapping horizontal stack, for chips that flow over several rows.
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

private extension View {
    /// Once for each view that is built, not each time it comes back on screen: from another
    /// tab, a list stands where the reader left it.
    func onFirstAppear(_ action: @escaping () -> Void) -> some View {
        modifier(FirstAppearModifier(action: action))
    }
}

private struct FirstAppearModifier: ViewModifier {
    let action: () -> Void
    @State private var hasAppeared = false

    func body(content: Content) -> some View {
        content.onAppear {
            guard !hasAppeared else { return }
            hasAppeared = true
            action()
        }
    }
}
