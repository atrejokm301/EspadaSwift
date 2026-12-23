import SwiftUI
import UIKit

// MARK: - State that outlives the spread

/// The book reader's place, kept by `BibleView`: the spread view itself is swapped for a
/// spinner while a chapter loads, and a page turned back across a chapter must still land
/// on that chapter's last spread once its pages exist.
@MainActor
@Observable
final class BookReaderState {
    private(set) var pagination: BookPagination?
    /// `StudySession.lastPresentedChapterKey` the pages were laid out from: pages of
    /// another chapter are never drawn over this one's verses.
    private(set) var chapterKey: String?
    private(set) var spread = 0
    /// Height of a page's text column the chapter was laid out for.
    private(set) var columnHeight: CGFloat = 0
    /// Where to open the next time the chapter is laid out (the list handing over its place).
    var landing: BookPagination.Landing = .keep
    /// The verse the reading position is kept on through re-layouts: the first verse of
    /// the spread on screen, or the verse the book was opened at. Handed to the scrolling
    /// list when the book closes.
    private(set) var anchorVerse: Int?
    /// The window's own insets (status bar, home indicator), nil until the window reports
    /// them. Kept here rather than in the view, which is rebuilt after every chapter load:
    /// pages laid out before the insets are known would be laid out again a moment later,
    /// and could land on another spread.
    var windowInsets: UIEdgeInsets?
    /// Where the pages stand and how far into the book they are (0…1), for what is drawn under
    /// them (`BookPagesLayer`). Kept here so the paper stays on the table while a chapter loads.
    var pageGeometry: BookSpreadGeometry?
    var bookProgress: Double = 0
    /// Page turns use the chapter swipe's morph, so a page and a chapter feel the same.
    let swipe = ChapterSwipeMorphController()

    /// The verses that stood at the top of the scrolling list in the last moments, newest last.
    @ObservationIgnored private var listTops: [(verse: Int, time: TimeInterval)] = []
    /// The verses the scrolling list shows, and the list itself.
    @ObservationIgnored private var listVerses: [Int] = []
    @ObservationIgnored weak var list: UIScrollView?
    /// The window is changing size (the phone folds or turns). The list keeps its offset in
    /// points, which is another verse now: what it shows is not the reader's place until it has
    /// been put back.
    @ObservationIgnored private var listIsResizing = false
    /// The list may show its new layout this long before the window says it changed.
    private static let resizeNotice: TimeInterval = 0.25
    /// Set as the book closes: where the list opens, for that chapter only.
    @ObservationIgnored private var listHandoff: (chapter: String?, verse: Int)?

    /// A page turned over the chapter's edge: from the chapter on screen to the one the
    /// session asks for next. Its landing waits for that chapter's pages.
    private struct ChapterTurn {
        let from: String?
        let to: String
        let landing: BookPagination.Landing
    }

    @ObservationIgnored private var chapterTurn: ChapterTurn?
    /// Turned back into this chapter: its last spread stays on screen through re-layouts
    /// (the study verse filling in, the window settling) until the reader turns a page.
    @ObservationIgnored private var pinnedToEnd = false

    /// This chapter's pages, or nil while they are still being laid out.
    func pages(for chapter: String?) -> BookPagination? {
        guard let chapter, chapter == chapterKey else { return nil }
        return pagination
    }

    /// Lays the chapter out from freshly measured blocks and picks the spread to show.
    /// `requested` is the place the session asks for: while it is the next chapter of a
    /// turn, the chapter being left keeps its place and the turn goes on.
    func layOut(
        chapter: String,
        requested: String? = nil,
        blocks: [BookPagination.Block],
        columnHeight: CGFloat,
        spacing: CGFloat,
        continuationLead: CGFloat = 0,
        selectedVerse: Int
    ) {
        let sameChapter = chapter == chapterKey
        var landing = self.landing
        var finishesTurn = true
        if let turn = chapterTurn {
            if chapter == turn.from, requested == turn.to {
                // The chapter being left, measured again while the next one loads (in
                // study mode the selection has already moved on): it keeps its place.
                landing = .keep
                finishesTurn = false
            } else {
                if chapter == turn.to { landing = turn.landing }
                chapterTurn = nil
            }
        }
        if !sameChapter {
            pinnedToEnd = false
            if landing == .keep { landing = .verse(selectedVerse) }
        }
        // Only a turn back pins the end; any other landing (the book reopened at a verse
        // from the list) lets go of it.
        if landing != .keep { pinnedToEnd = landing == .end }

        let selectedWasVisible = sameChapter
            && (pagination?.verses(inSpread: spread).contains(selectedVerse) ?? false)
        let pages = BookPagination.pack(
            blocks,
            columnHeight: columnHeight,
            spacing: spacing,
            continuationLead: continuationLead
        )
        let anchor = sameChapter ? anchorVerse : nil
        let anchoredSpread = anchor.flatMap { pages.spread(containingVerse: $0) }
        let shown: BookPagination.Landing = landing == .keep && pinnedToEnd && !selectedWasVisible ? .end : landing
        let target = BookPagination.spreadToShow(
            in: pages,
            landing: shown,
            anchor: anchor,
            selected: selectedVerse,
            selectedWasVisible: selectedWasVisible,
            current: sameChapter ? spread : nil
        )
        pagination = pages
        chapterKey = chapter
        self.columnHeight = columnHeight
        spread = target
        switch shown {
        case .verse(let verse) where pages.columnIndex(containing: verse) != nil:
            // Opened at a verse: that verse, not the first on its spread, is the place to
            // keep, so a later re-layout cannot leave it behind.
            anchorVerse = verse
        case .keep where anchor != nil && target == anchoredSpread:
            // A plain re-layout keeps its anchor, so repeated re-layouts cannot creep forward.
            break
        default:
            anchorVerse = pages.firstVerse(ofSpread: target)
        }
        if finishesTurn {
            self.landing = .keep
            if swipe.isCommitting {
                swipe.materializeIncoming()
            }
        }
    }

    enum Turn: Equatable {
        case spread(Int)
        case nextChapter
        case previousChapter
    }

    /// Where a page turn goes: another spread of this chapter, or over its edge.
    func turn(_ decision: ChapterSwipeDecision, chapter: String?) -> Turn? {
        guard let pages = pages(for: chapter) else { return nil }
        switch decision {
        case .next:
            return spread < pages.spreadCount - 1 ? .spread(spread + 1) : .nextChapter
        case .previous:
            return spread > 0 ? .spread(spread - 1) : .previousChapter
        case .none:
            return nil
        }
    }

    /// A page turned over the chapter's edge: `from` is the chapter on screen, `to` the one
    /// the session now asks for. Its pages open at `landing` once they exist.
    func beginChapterTurn(from: String?, to: String, landing: BookPagination.Landing) {
        chapterTurn = ChapterTurn(from: from, to: to, landing: landing)
    }

    /// Ends a chapter turn that will never land: the reader went back to the chapter it
    /// left (`chapter`) before the next one loaded. A turn whose next chapter is already
    /// here is left alone, for `layOut` to land. True when one was ended.
    @discardableResult
    func cancelChapterTurn(backAt chapter: String?) -> Bool {
        guard let turn = chapterTurn, turn.from == chapter else { return false }
        chapterTurn = nil
        return true
    }

    // MARK: Turning a page

    /// The chapter whose verses the session holds (`StudySession.lastPresentedChapterKey`).
    /// Verses put there without a load (previews, tests) stand for the place asked for.
    static func presentedKey(of session: StudySession) -> String? {
        if let key = session.lastPresentedChapterKey { return key }
        guard !session.chapterVerses.isEmpty else { return nil }
        return requestedKey(of: session)
    }

    /// The place the session asks for, in the same form: during a chapter turn, the next
    /// chapter while the verses on screen are still the last one's.
    static func requestedKey(of session: StudySession) -> String {
        "\(session.activeBiblePath ?? "")|\(session.book)|\(session.chapter)"
    }

    /// A page turned by a tap, on a page's outer edge or on the tool rail's arrows: the page
    /// starts to leave as it does under a swipe, then turns.
    func turnPage(_ decision: ChapterSwipeDecision, session: StudySession, reduceMotion: Bool) {
        // Without pages on screen there is no page to fade, and a turn into such a chapter
        // never lands: its fade would hold back every later tap.
        if reduceMotion || Self.showsMessageInsteadOfPages(session) {
            performTurn(decision, session: session)
            return
        }
        guard swipe.commit(decision) else { return }
        // Let the page start leaving before it changes, as a swipe does.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            self.performTurn(decision, session: session)
        }
    }

    /// Carries out a page turn once the outgoing page has started to fade: the next or
    /// previous spread of this chapter, or over its edge into the next or previous chapter.
    func performTurn(_ decision: ChapterSwipeDecision, session: StudySession) {
        // A chapter without pages (see `showsMessageInsteadOfPages`): there the arrows go on
        // by chapter, as they did before they turned pages.
        if Self.showsMessageInsteadOfPages(session) {
            switch decision {
            case .next: session.nextChapter()
            case .previous: session.previousChapter()
            case .none: break
            }
            settleMorph()
            return
        }
        let presented = Self.presentedKey(of: session)
        // While another chapter loads, the pages are still the last one's: a turn counted from
        // them would go on from the wrong chapter (a second tap on an arrow skipped one).
        guard presented == Self.requestedKey(of: session),
              let step = turn(decision, chapter: presented) else {
            settleMorph()
            return
        }
        switch step {
        case .spread(let target):
            show(spread: target)
            settleMorph()
        case .nextChapter, .previousChapter:
            let before = Self.requestedKey(of: session)
            if step == .nextChapter {
                session.nextChapter()
            } else {
                session.previousChapter()
            }
            let requested = Self.requestedKey(of: session)
            if requested == before {
                // The first or last chapter of the Bible: nothing will load.
                settleMorph()
            } else {
                // Settles in `layOut`, once the next chapter's pages exist: turned back, on
                // its last spread.
                beginChapterTurn(from: presented, to: requested, landing: step == .previousChapter ? .end : .keep)
            }
        }
    }

    /// The screen shows a message, not pages, as `BibleView` decides: a chapter this Bible
    /// has no verses for (an NT-only Bible, back from Mateo 1), or one that failed to load.
    /// Only with a Bible chosen: without one the arrows have nowhere to go.
    static func showsMessageInsteadOfPages(_ session: StudySession) -> Bool {
        !session.isLoadingChapter && session.chapterError != nil && session.chapterVerses.isEmpty
            && session.activeBiblePath != nil
    }

    /// Brings the page back once a turn is done, or when it changed nothing.
    func settleMorph() {
        if swipe.isCommitting || swipe.opacity < 1 {
            swipe.materializeIncoming()
        }
    }

    func show(spread newSpread: Int) {
        guard let pagination else { return }
        spread = pagination.clampedSpread(newSpread)
        anchorVerse = pagination.firstVerse(ofSpread: spread)
        pinnedToEnd = false
    }

    /// The selected verse moved within the chapter (a search, a recent verse, a cross
    /// reference): bring its spread up unless it is already on screen.
    func reveal(verse: Int, chapter: String?) {
        guard let pages = pages(for: chapter),
              !pages.verses(inSpread: spread).contains(verse),
              let target = pages.spread(containingVerse: verse) else { return }
        show(spread: target)
    }

    /// Where the scrolling list is being read, through any change of its window.
    var listTopVerse: Int? { listTops.last?.verse }

    /// The list shows these verses.
    func listShows(_ verses: [Int], at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        listVerses = verses
        guard !listIsResizing, let top = verses.min() else { return }
        if let settled = listTops.lastIndex(where: { $0.time < time - Self.resizeNotice }) {
            listTops.removeFirst(settled)
        }
        listTops.append((top, time))
    }

    /// A verse on screen in the list, or cut by its edge.
    func listIsNear(_ verse: Int) -> Bool {
        guard let first = listVerses.min(), let last = listVerses.max() else { return false }
        return verse >= first - 1 && verse <= last + 1
    }

    /// The list has been put at a verse (nil: another chapter, it has no place there yet).
    func placeList(at verse: Int?, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if verse == nil { listVerses = [] }
        listTops = verse.map { [($0, time)] } ?? []
        listIsResizing = false
    }

    /// The window has another size: the place is the one the list had a moment before.
    func windowResizes(at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard !listIsResizing else { return }
        let place = listTops.last { $0.time < time - Self.resizeNotice } ?? listTops.first
        listTops = place.map { [$0] } ?? []
        listIsResizing = true
    }

    /// The window has settled: the verse to put back at the list's top, if its size had changed.
    func placeAfterResize() -> Int? {
        guard listIsResizing else { return nil }
        listIsResizing = false
        return listTopVerse
    }

    /// The book closes: the scrolling list should open where the book was. A turn still
    /// waiting for its chapter ends with the book.
    func handOffToList() {
        listHandoff = anchorVerse.map { (chapter: chapterKey, verse: $0) }
        chapterTurn = nil
    }

    /// The verse the list opens at, once, and only in the chapter the book left.
    func takeListHandoff(chapter: String?) -> Int? {
        defer { listHandoff = nil }
        guard let handoff = listHandoff, handoff.chapter == chapter else { return nil }
        return handoff.verse
    }
}

// MARK: - The spread

/// The chapter as an open book on the iPhone Duo's inner display: two pages, one on each
/// side of the fold, turned like Kindle's — swipe, or tap a page's outer edge. The tools
/// stand in a column at the left (`BookToolRail`), so nothing covers the text and nothing
/// has to hide.
///
/// The pages are made of the reader's own verse views, so everything the scrolling list
/// does still works on them: tap to select, long-press to highlight, study taps on words
/// and Strong numbers. Each verse is measured at the page width in a hidden pass — its
/// height, and where its lines fall — then the chapter is cut into pages between lines
/// (`BookPagination`), and each page shows its stretch of the chapter.
struct BookSpreadView: View {
    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(BookLook.storageKey) private var look = BookLook.standard

    let state: BookReaderState
    let studyMode: Bool
    let onHighlight: (HeldVerse) -> Void

    /// Spacing between blocks before the page bottoms are levelled: the list's.
    private static let blockSpacing: CGFloat = 2

    /// The chapter whose verses are in `chapterVerses` (`BookReaderState.presentedKey(of:)`).
    private var presentedKey: String? {
        BookReaderState.presentedKey(of: session)
    }

    /// The place the session asks for, in the same form: during a chapter turn, the next
    /// chapter while the verses on screen are still the last one's.
    private var requestedKey: String {
        BookReaderState.requestedKey(of: session)
    }

    /// The chapter whose verses are on screen (during a turn, the requested one may
    /// already be the next).
    private var shownLocation: (book: Int, chapter: Int) {
        BookPagination.location(fromPresentedKey: presentedKey) ?? (session.book, session.chapter)
    }

    var body: some View {
        // The reader keeps to the safe area, so it knows the insets (the tab rail at one
        // side, the tool rail at the other); the pages ignore it and fill the window, and
        // their top and bottom margins follow the window's own insets only.
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let windowInsets = state.windowInsets ?? .zero
            let size = CGSize(
                width: proxy.size.width + insets.leading + insets.trailing,
                height: proxy.size.height + insets.top + insets.bottom
            )
            let fontSize = ReadingMetrics.effectiveFontSize(themes.bodyFontSize)
            let geometry = BookSpreadGeometry.make(
                size: size,
                leadingInset: insets.leading,
                trailingInset: insets.trailing,
                topInset: windowInsets.top,
                bottomInset: windowInsets.bottom,
                fold: Self.fold(in: proxy, size: size),
                fontSize: fontSize,
                outerClearance: look.outerClearance
            )
            let column = geometry.columnSize
            // Carries whether the window's insets are known: when they arrive, the key
            // changes, so the measured blocks are sent again and the chapter laid out.
            // The look too: each opens a chapter in its own way, some taller.
            let measureKey = "\(presentedKey ?? "")#\(Int(column.width))x\(Int(column.height))#\(studyMode)#\(look.rawValue)#\(state.windowInsets != nil)"
            let probe = BookGeometryProbe.isEnabled ? Self.probeLine(proxy, geometry, windowInsets) : ""
            let rows = rowsByVerse

            spread(geometry, rows: rows)
                .background(alignment: .topLeading) {
                    measuringColumn(size: column, key: measureKey, rows: rows)
                }
                .onPreferenceChange(BookBlockMeasuresKey.self) { measured in
                    apply(measured, key: measureKey, columnHeight: column.height, fontSize: fontSize)
                }
                .onChange(of: probe, initial: true) { _, line in
                    BookGeometryProbe.record(line)
                }
                .onChange(of: geometry, initial: true) { _, geometry in
                    state.pageGeometry = geometry
                }
                // Only once the chapter has its pages: without them it counted as read.
                .onChange(of: state.pages(for: presentedKey) == nil ? nil : progress, initial: true) { _, percent in
                    if let percent { state.bookProgress = Double(percent) / 100 }
                }
                .environment(\.bookLook, look)
                .ignoresSafeArea()
        }
        .background {
            WindowInsetsReader { insets in
                if insets != state.windowInsets { state.windowInsets = insets }
            }
            .accessibilityHidden(true)
        }
        .onChange(of: session.verse) { _, _ in showVerse() }
        .onChange(of: session.placeAsked) { _, _ in showVerse() }
        .onChange(of: requestedKey) { _, requested in
            // Back at the chapter on screen before a turn away from it landed (a chevron,
            // the picker): nothing will load, so the turn ends and the page comes back.
            // (A cached next chapter can arrive before this runs: then the turn lands.)
            if requested == presentedKey, state.cancelChapterTurn(backAt: presentedKey) {
                settleMorph()
            }
        }
    }

    /// The pages of the verse in hand. Only inside the chapter on screen: a turn to another
    /// chapter moves the verse before that chapter's pages exist.
    private func showVerse() {
        guard let shown = BookPagination.location(fromPresentedKey: presentedKey),
              shown.book == session.book, shown.chapter == session.chapter else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            state.reveal(verse: session.verse, chapter: presentedKey)
        }
    }

    /// How far into the book the spread is, in percent.
    private var progress: Int {
        let location = shownLocation
        return BookPagination.bookProgress(
            chapter: location.chapter,
            chapters: BibleBooks.book(number: location.book)?.chapters ?? 1,
            spread: state.spread,
            spreadCount: state.pages(for: presentedKey)?.spreadCount ?? 1
        )
    }

    // MARK: Pages

    private var rowsByVerse: [Int: VerseRow] {
        Dictionary(session.chapterVerses.map { ($0.verse, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var blockIDs: [Int] {
        [BookPagination.openerID] + session.chapterVerses.map(\.verse)
    }

    private func spread(_ geometry: BookSpreadGeometry, rows: [Int: VerseRow]) -> some View {
        let pages = state.pages(for: presentedKey)
        let location = shownLocation
        let name = BibleBooks.name(for: location.book)
        let banner = session.contextBannerText

        return ZStack(alignment: .topLeading) {
            if let pages {
                let pair = pages.columns(ofSpread: state.spread)
                Group {
                    if showsHead(pair.left) {
                        runningHead(
                            BookPagination.runningHead(
                                bookName: name,
                                chapter: location.chapter,
                                verses: BookPagination.verseRange(of: pair.left)
                            ),
                            over: geometry.leftColumn,
                            top: geometry.headTop + look.headDrop,
                            outer: .leading
                        )
                    }
                    if showsHead(pair.right) {
                        runningHead(
                            BookPagination.runningHead(
                                bookName: name,
                                chapter: location.chapter,
                                verses: BookPagination.verseRange(of: pair.right)
                            ),
                            over: geometry.rightColumn,
                            top: geometry.headTop + look.headDrop,
                            outer: .trailing
                        )
                    }
                }
                // The selection's banner takes their band while it shows.
                .opacity(banner == nil ? 1 : 0)

                page(pair.left, frame: geometry.leftColumn, rows: rows, location: location)
                page(pair.right, frame: geometry.rightColumn, rows: rows, location: location)

                footers(pages: pages, geometry: geometry, location: location, bookName: name)
            }

            edgeStrips(geometry)

            if let banner {
                selectionBanner(banner, geometry: geometry)
            }
        }
        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        // All of the spread takes a swipe, its blank parts too. Only the text did: a chapter's
        // last spread is mostly blank, under its last lines and all of the right page when it
        // ends on the left one, and a swipe there did nothing (Kevin, 2026-12-06: stuck at the
        // end of a chapter "regardless of what I do").
        .contentShape(Rectangle())
        .espadaChapterSwipeMorph(
            controller: state.swipe,
            reduceMotion: reduceMotion,
            travel: look.turnTravel,
            nextActionName: "Página siguiente",
            previousActionName: "Página anterior"
        ) { decision in
            perform(decision)
        }
    }

    @ViewBuilder
    private func page(
        _ column: BookPagination.Column?,
        frame: CGRect,
        rows: [Int: VerseRow],
        location: (book: Int, chapter: Int)
    ) -> some View {
        if let column {
            let stack = VStack(alignment: .leading, spacing: Self.blockSpacing) {
                ForEach(column.ids, id: \.self) { id in
                    block(id, rows: rows, location: location)
                }
            }
            .frame(width: frame.width, alignment: .topLeading)
            // Never squeeze a verse to make it fit: it was measured to fit.
            .fixedSize(horizontal: false, vertical: true)

            Group {
                if column.overflows {
                    ScrollView(.vertical) { stack }
                        .scrollIndicators(.visible)
                        .frame(width: frame.width, height: frame.height, alignment: .top)
                } else {
                    // A window onto the chapter's long column: it begins `offset` into its
                    // first block and shows `used` points, ending between two lines.
                    stack
                        .offset(y: -column.offset)
                        .frame(width: frame.width, height: column.used, alignment: .top)
                        .clipped()
                        // The lines cut off above and below the page take no taps.
                        .contentShape(Rectangle())
                        .padding(.top, column.lead)
                        .frame(width: frame.width, height: frame.height, alignment: .top)
                }
            }
            .offset(x: frame.minX, y: frame.minY)
        }
    }

    @ViewBuilder
    private func block(
        _ id: Int,
        rows: [Int: VerseRow],
        location: (book: Int, chapter: Int),
        measuring: Bool = false
    ) -> some View {
        if id == BookPagination.openerID {
            BookChapterOpener(bookName: BibleBooks.name(for: location.book), chapter: location.chapter)
        } else if let row = rows[id] {
            VerseBlockView(row: row, studyMode: studyMode, measuring: measuring, onHighlight: onHighlight)
        }
    }

    /// While a word is open for study, its banner stands in the running heads' band,
    /// centred on the spine: never over the text, and the pages keep their cut. (Over the
    /// list it is a strip under the bar; see `BibleView.topChrome`.)
    private func selectionBanner(_ text: String, geometry: BookSpreadGeometry) -> some View {
        let top = geometry.headTop - 2
        let bottom = geometry.leftColumn.minY - 4
        return HStack(spacing: 8) {
            Image(systemName: "link")
                .foregroundStyle(themes.theme.secondaryText)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(themes.theme.primaryText)
                .lineLimit(1)
            Button {
                session.clearSelection()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(themes.theme.secondaryText)
                    .comfortableTaps(square: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Limpiar selección")
        }
        .font(.footnote.weight(.medium))
        // The band is sized for the running heads (a fixed 11 pt), not for Dynamic Type:
        // a bigger banner would spill onto the first line and into the status bar.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Capsule(style: .continuous).fill(themes.theme.card))
        .overlay(Capsule(style: .continuous).strokeBorder(themes.theme.hairline, lineWidth: 1))
        .frame(
            maxWidth: min(560, geometry.rightColumn.maxX - geometry.leftColumn.minX),
            maxHeight: max(0, bottom - top)
        )
        .position(x: geometry.spineX, y: (top + bottom) / 2)
        .transition(.opacity)
    }

    /// A printed page that opens a chapter carries no running head: the opening says it, larger.
    private func showsHead(_ column: BookPagination.Column?) -> Bool {
        guard let column else { return false }
        return look == .actual || !column.ids.contains(BookPagination.openerID)
    }

    /// `outer`: the page's outer side, where a printed page sets its head.
    private func runningHead(_ text: String, over column: CGRect, top: CGFloat, outer: Alignment) -> some View {
        Text(text)
            .font(BibleFont.semiBold(size: 11, family: themes.readingFontFamily))
            .textCase(.uppercase)
            .tracking(1.2)
            .foregroundStyle(themes.theme.secondaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, edgeInset)
            .frame(width: column.width, height: BookSpreadGeometry.headHeight, alignment: look == .imprenta ? outer : .center)
            .offset(x: column.minX, y: top)
            .allowsHitTesting(false)
            .accessibilityAddTraits(.isHeader)
    }

    private func footers(
        pages: BookPagination,
        geometry: BookSpreadGeometry,
        location: (book: Int, chapter: Int),
        bookName: String
    ) -> some View {
        let remaining = BookPagination.remainingLabel(
            pages: BookPagination.pagesRemaining(afterSpread: state.spread, columnCount: pages.columns.count)
        )
        let progress = progress
        let top = geometry.footerBottom - BookSpreadGeometry.footerHeight
        return ZStack(alignment: .topLeading) {
            ViewThatFits(in: .horizontal) {
                Text(remaining.text)
                Text(remaining.short)
            }
                .accessibilityElement()
                .accessibilityLabel(remaining.spoken)
                .padding(.horizontal, edgeInset)
                .frame(width: geometry.leftColumn.width, height: BookSpreadGeometry.footerHeight, alignment: .leading)
                .offset(x: geometry.leftColumn.minX, y: top)
            HStack(spacing: 8) {
                // The paper book shows its progress in the leaves at its sides.
                if look == .cristal || look == .imprenta {
                    progressTrack(Double(progress) / 100)
                }
                // Verbatim: as a localized key the "%" would read as a format specifier.
                Text(verbatim: "\(progress)%")
                    .accessibilityLabel("\(progress) por ciento de \(bookName)")
            }
            .padding(.horizontal, edgeInset)
            .frame(width: geometry.rightColumn.width, height: BookSpreadGeometry.footerHeight, alignment: .trailing)
            .offset(x: geometry.rightColumn.minX, y: top)
        }
        .font(BibleFont.body(size: 12, family: themes.readingFontFamily))
        .foregroundStyle(themes.theme.secondaryText)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .allowsHitTesting(false)
    }

    /// Heads and feet stand at the text's own edge in the dressed looks. (In Actual, as ever,
    /// at the column's, which leaves room for the selected verse's box.)
    private var edgeInset: CGFloat {
        look == .actual ? 0 : ReadingMetrics.rowInset(fontSize: themes.bodyFontSize)
    }

    /// How far into the book, as a short bar beside its percentage.
    private func progressTrack(_ fraction: Double) -> some View {
        let width: CGFloat = 96
        return Capsule()
            .fill(themes.theme.accent.opacity(0.20))
            .frame(width: width, height: 4)
            .overlay(alignment: .leading) {
                Capsule().fill(themes.theme.accentFill).frame(width: max(4, width * min(1, fraction)), height: 4)
            }
            .accessibilityHidden(true)
    }

    /// The outer margins turn the page, as the sides of a Kindle page do. They stop
    /// short of the text, so a tap on a verse always reaches the verse.
    private func edgeStrips(_ geometry: BookSpreadGeometry) -> some View {
        let left = max(0, geometry.leftColumn.minX - 4)
        let right = max(0, geometry.size.width - geometry.rightColumn.maxX - 4)
        return HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .frame(width: left)
                .onTapGesture { turnFromTap(.previous) }
            Spacer(minLength: 0)
            Color.clear
                .contentShape(Rectangle())
                .frame(width: right)
                .onTapGesture { turnFromTap(.next) }
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
        .accessibilityHidden(true)
    }

    // MARK: Turning

    private func turnFromTap(_ decision: ChapterSwipeDecision) {
        state.turnPage(decision, session: session, reduceMotion: reduceMotion)
    }

    /// Carries out a page turn once the outgoing page has started to fade (a swipe).
    private func perform(_ decision: ChapterSwipeDecision) {
        state.performTurn(decision, session: session)
    }

    private func settleMorph() {
        state.settleMorph()
    }

    // MARK: Measuring

    /// Every block at the page width, laid out but never drawn: their heights, and the
    /// room between their lines, decide the pages.
    private func measuringColumn(size: CGSize, key: String, rows: [Int: VerseRow]) -> some View {
        let location = shownLocation
        let width = size.width
        // What a page carrying a verse over has room for.
        let room = size.height - VerseRowView.verticalPadding
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(blockIDs, id: \.self) { id in
                // The opener stays whole. The verse open for study is cut like any other: it is
                // the same text, so tapping it never moves a line or a page (set word by word, it
                // jumped from under the finger, or turned the spread; Kevin, 2026-12-05).
                let cuttable = id != BookPagination.openerID
                block(id, rows: rows, location: location, measuring: true)
                    .frame(width: width, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                        GeometryReader { measured in
                            let breaks = cuttable ? Self.breaks(layouts, of: rows[id], in: measured, pageHeight: room) : []
                            Color.clear.preference(
                                key: BookBlockMeasuresKey.self,
                                value: BookBlockMeasures(
                                    key: key,
                                    blocks: [id: .init(height: Self.rounded(measured.size.height), breaks: breaks)]
                                )
                            )
                        }
                    }
            }
        }
        .frame(width: width, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func apply(_ measured: BookBlockMeasures, key: String, columnHeight: CGFloat, fontSize: CGFloat) {
        // Only blocks measured for the chapter on screen now, at the window's real size.
        guard state.windowInsets != nil, measured.key == key,
              let chapter = presentedKey, key.hasPrefix(chapter + "#") else { return }
        // A block that has not reported yet is guessed at about three lines (four times
        // the text size, with the line spacing), uncut, rather than holding every page back.
        let guess = fontSize * 4
        let blocks = blockIDs.map { id in
            let block = measured.blocks[id]
            return BookPagination.Block(id: id, height: block?.height ?? guess, breaks: block?.breaks ?? [])
        }
        state.layOut(
            chapter: chapter,
            requested: requestedKey,
            blocks: blocks,
            columnHeight: columnHeight,
            spacing: Self.blockSpacing,
            continuationLead: VerseRowView.verticalPadding,
            selectedVerse: session.verse
        )
    }

    /// Where a page may end inside a verse's block, from where each of its texts set its lines:
    /// the titles above it, the verse, and a title it carries for the next chapter.
    private static func breaks(
        _ layouts: Text.LayoutKey.Value,
        of row: VerseRow?,
        in block: GeometryProxy,
        pageHeight: CGFloat
    ) -> [CGFloat] {
        let texts = layouts.map { anchored in
            let origin = block[anchored.origin]
            return anchored.layout.map { line in
                let bounds = line.typographicBounds.rect
                return (origin.y + bounds.minY)...(origin.y + bounds.maxY)
            }
        }
        let titles = row?.headings.count ?? 0
        let known = texts.count == titles + 1 + (row?.trailing.count ?? 0)
        return BookPagination.breaks(inTexts: texts, verse: known ? titles : nil, pageHeight: pageHeight).map(rounded)
    }

    /// Measured lengths to an eighth of a point: steady from one layout pass to the next,
    /// and far finer than a line.
    private static func rounded(_ value: CGFloat) -> CGFloat {
        (value * 8).rounded() / 8
    }

    // MARK: The fold

    /// The fold as the display reports it (iOS 27.1+). Inactive regions count too: the
    /// hinge is the spine whether the phone lies flat or stands half open.
    private static func fold(in proxy: GeometryProxy, size: CGSize) -> CGRect? {
        if #available(iOS 27.1, *) {
            // The reader's space starts at the safe area; the pages' at the window's edge.
            let insets = proxy.safeAreaInsets
            let frames = proxy.reservedRegions(kind: .division, options: .includeInactive).map {
                $0.frame.offsetBy(dx: insets.leading, dy: insets.top)
            }
            return BookSpreadGeometry.spineRegion(frames, in: size)
        }
        return nil
    }

    private static func probeLine(_ proxy: GeometryProxy, _ geometry: BookSpreadGeometry, _ window: UIEdgeInsets) -> String {
        func r(_ v: CGFloat) -> String { String(format: "%.1f", v) }
        func rect(_ f: CGRect) -> String { "(\(r(f.minX)),\(r(f.minY)) \(r(f.width))x\(r(f.height)))" }
        let safe = proxy.safeAreaInsets
        var parts = [
            "full=\(r(geometry.size.width))x\(r(geometry.size.height))",
            "reader=\(r(proxy.size.width))x\(r(proxy.size.height))",
            "safe(t,l,b,r)=\(r(safe.top)),\(r(safe.leading)),\(r(safe.bottom)),\(r(safe.trailing))",
            "window=\(r(window.top)),\(r(window.left)),\(r(window.bottom)),\(r(window.right))",
        ]
        if #available(iOS 27.1, *) {
            for (name, kind) in [("division", ReservedRegion.Kind.division), ("occlusion", ReservedRegion.Kind.occlusion)] {
                let active = proxy.reservedRegions(kind: kind).count
                let all = proxy.reservedRegions(kind: kind, options: .includeInactive).map { region in
                    let m = region.margins
                    return "\(rect(region.frame)) margins=\(r(m.top)),\(r(m.leading)),\(r(m.bottom)),\(r(m.trailing)) active=\(region.isActive)"
                }
                parts.append("\(name): active=\(active) all=[\(all.joined(separator: "; "))]")
            }
        }
        parts.append("spine=\(r(geometry.spineX)) left=\(rect(geometry.leftColumn)) right=\(rect(geometry.rightColumn))")
        return parts.joined(separator: " ")
    }
}

// MARK: - Measured heights

struct BookBlockMeasures: Equatable {
    struct Block: Equatable {
        var height: CGFloat
        /// Where a page may end inside it (`BookPagination.Block.breaks`).
        var breaks: [CGFloat]
    }

    /// Chapter, page size and study mode the blocks were measured for.
    var key = ""
    var blocks: [Int: Block] = [:]
}

private struct BookBlockMeasuresKey: PreferenceKey {
    static let defaultValue = BookBlockMeasures()

    static func reduce(value: inout BookBlockMeasures, nextValue: () -> BookBlockMeasures) {
        let next = nextValue()
        if !next.key.isEmpty { value.key = next.key }
        value.blocks.merge(next.blocks) { _, newer in newer }
    }
}

// MARK: - The window's own insets

/// The window's safe-area insets (status bar, sensor housing, home indicator). Unlike a
/// view's, they do not move when the navigation and tab bars come and go, so the pages
/// are laid out once rather than on every show or hide of the bars.
private struct WindowInsetsReader: UIViewRepresentable {
    var onChange: (UIEdgeInsets) -> Void

    func makeUIView(context: Context) -> WindowInsetsProbeView {
        let view = WindowInsetsProbeView()
        view.isUserInteractionEnabled = false
        view.onChange = onChange
        return view
    }

    func updateUIView(_ uiView: WindowInsetsProbeView, context: Context) {
        uiView.onChange = onChange
    }
}

final class WindowInsetsProbeView: UIView {
    var onChange: ((UIEdgeInsets) -> Void)?
    private var reported: UIEdgeInsets?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        report()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        report()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        report()
    }

    private func report() {
        guard let insets = window?.safeAreaInsets, insets != reported else { return }
        reported = insets
        let callback = onChange
        // Never change SwiftUI state in the middle of its layout pass.
        DispatchQueue.main.async { callback?(insets) }
    }
}

// MARK: - Device check of the fold

/// Writes what the display reports about the fold to `Library/Caches/book-probe.log`, only
/// when the app is launched with `-EspadaBookProbe YES`. For checking the spine on a real
/// device (flat, half open, upright); silent otherwise.
enum BookGeometryProbe {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "EspadaBookProbe") }

    static func record(_ line: String) {
        guard isEnabled, !line.isEmpty,
              let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let url = caches.appendingPathComponent("book-probe.log")
        let entry = Data("\(ISO8601DateFormatter().string(from: Date())) \(line)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: entry)
        } else {
            try? entry.write(to: url)
        }
    }
}
