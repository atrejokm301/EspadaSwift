import SwiftUI
import XCTest
@testable import Espada

/// The book spread hosted for real at the size of the iPhone Duo's inner display held
/// open (951 × 669 pt, the tab rail on its right), filled with placeholder verses — never
/// Bible text: the repository is public. Checks that every verse is measured and the
/// chapter is laid out in pages.
///
/// With `ESPADA_BOOK_SNAPSHOT_DIR` set (pass `TEST_RUNNER_ESPADA_BOOK_SNAPSHOT_DIR=<folder>`
/// to xcodebuild) it also saves a picture of spreads there, to be looked at by eye.
@MainActor
final class BookSpreadRenderTests: XCTestCase {

    private static let innerDisplayOpen = CGSize(width: 951, height: 669)
    /// The tab bar stands as a rail at the right of the inner display.
    private static let tabRail: CGFloat = 84

    // MARK: Tests

    func test_oneLineVerses_areMeasured_notGuessed() throws {
        // Thirty one-line verses: measured, they fill about three pages; at the four-line
        // guess for a verse that never reported its height, they would take six or more.
        try withReadingSettings(.trueDark, fontSize: 24, family: .inter) { themes in
            let hosted = try host(Self.placeholderChapter(verses: 30, words: 2...3), themes: themes)
            defer { close(hosted.window) }
            let pages = try settledPages(hosted.state)
            XCTAssertLessThanOrEqual(pages.columns.count, 4, "heights look guessed: the hidden measuring pass sent none")
            XCTAssertEqual(pages.columns.flatMap(\.ids), [BookPagination.openerID] + Array(1...30), "every verse once, in order, after the opener")
        }
    }

    func test_verseLongerThanAPage_runsOverThePages() throws {
        try withReadingSettings(.trueDark, fontSize: 24, family: .inter) { themes in
            var verses = Self.placeholderChapter(verses: 3, words: 4...6)
            verses[1] = Self.placeholderVerse(2, words: 700, seed: 3)
            let hosted = try host(verses, themes: themes)
            defer { close(hosted.window) }
            let pages = try settledPages(hosted.state)
            let carrying = pages.columns.filter { $0.ids.contains(2) }
            XCTAssertGreaterThanOrEqual(carrying.count, 3, "\(pages.columns)")
            XCTAssertFalse(pages.columns.contains { $0.overflows }, "a verse of text is cut between lines, never left to scroll")
            XCTAssertTrue(carrying.dropFirst().allSatisfy { $0.offset > 0 && $0.ids.first == 2 })
        }
    }

    func test_longChapter_paginates_andSavesSpreads() throws {
        for (theme, label) in [(AppTheme.trueDark, "trueDark"), (.pastelRose, "pastelRose")] {
            try withReadingSettings(theme, fontSize: 24, family: .inter) { themes in
                let hosted = try host(Self.placeholderChapter(verses: 40, words: 6...60), themes: themes)
                defer { close(hosted.window) }
                let pages = try settledPages(hosted.state)
                XCTAssertGreaterThanOrEqual(pages.spreadCount, 3)
                XCTAssertEqual(Set(pages.columns.flatMap(\.ids)), Set([BookPagination.openerID] + Array(1...40)))
                let height = hosted.state.columnHeight
                for (index, column) in pages.columns.enumerated() {
                    XCTAssertFalse(column.overflows)
                    XCTAssertLessThanOrEqual(column.used, height + 0.5, "page \(index + 1) runs past its foot")
                    if index < pages.columns.count - 1 {
                        // Full to within a title and two lines (what may not be left alone at
                        // a page's foot), like a printed page.
                        XCTAssertGreaterThanOrEqual(column.used, height - 24 * 5, "page \(index + 1) ends short")
                    }
                }
                // Nothing is drawn where the tab rail stands.
                XCTAssertGreaterThanOrEqual(hosted.window.rootViewController?.view.safeAreaInsets.right ?? 0, Self.tabRail)
                let width = Self.innerDisplayOpen.width
                XCTAssertTrue(bandIsBlank(hosted.window, x: (width - Self.tabRail)..<width), "text under the tab rail")
                for spread in [0, 1, pages.spreadCount - 1] {
                    hosted.state.show(spread: spread)
                    spin(seconds: 0.3)
                    try saveSnapshot(hosted.window, named: "book-\(label)-spread\(spread + 1)of\(pages.spreadCount)")
                }
            }
        }
    }

    func test_toolRail_keepsThePagesClear() throws {
        // The tool rail alone, no tab rail on the other side: the pages must still start
        // past it, so the rail's room has to reach them as a safe-area inset.
        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            let hosted = try host(Self.placeholderChapter(verses: 30, words: 6...40), themes: themes, tabRail: false, toolRail: true)
            defer { close(hosted.window) }
            _ = try settledPages(hosted.state)
            XCTAssertTrue(bandIsBlank(hosted.window, x: 0..<(BookToolRail.width + 8)), "text under the tool rail")
            try saveSnapshot(hosted.window, named: "book-toolRail-room")
        }
    }

    func test_toolRail_bibleButton_staysACircle_whateverTheName() throws {
        // The rail's Bible button is a circle the size of the book-and-chapter one: for a
        // short name, a long one, a title with no short name, and while none is chosen.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let themes = ThemeManager()
        let names = [("Prueba A", "RV60a"), ("Prueba B", "RV1960+"), ("Una versión de prueba con título largo", "")]
        let modules = names.enumerated().map { index, name in
            ModuleInfo(path: "/prueba/\(index).bbli", filename: "\(index).bbli", title: name.0, abbreviation: name.1,
                       kind: .bible, encrypted: false, hasStrongs: false, version: 1)
        }
        let buttons = modules.map(\.path).map(Optional.some) + [nil]
        let circle = CGSize(width: BookToolRail.textCircle, height: BookToolRail.textCircle)
        for path in buttons {
            let button = ModulePickerMenu(title: "Biblia", kind: .bible, modules: modules, selectedPath: path,
                                          compact: true) { _ in }
            let size = UIHostingController(rootView: button.environment(themes)).sizeThatFits(in: CGSize(width: 300, height: 300))
            XCTAssertEqual(size, circle, "the Bible button for \(path ?? "none") is not a \(circle) circle")
        }

        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 120, height: 280)
        window.rootViewController = UIHostingController(rootView:
            VStack(spacing: 10) {
                ForEach(buttons, id: \.self) { path in
                    ModulePickerMenu(title: "Biblia", kind: .bible, modules: modules, selectedPath: path,
                                     compact: true) { _ in }
                }
            }
            .frame(width: BookToolRail.columnWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themes.theme.background)
            .environment(themes)
        )
        window.isHidden = false
        defer { close(window) }
        spin(seconds: 1)
        try saveSnapshot(window, named: "toolRail-bible-circles")
    }

    func test_bibleScreen_bookView_toolsInTheRail_noBarOverThePages() throws {
        // The whole Bible screen on the inner display held open, with placeholder verses
        // served from the chapter cache (no module is opened).
        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            let defaults = UserDefaults.standard
            let savedChoice = defaults.object(forKey: BookLayoutPolicy.enabledKey)
            defer {
                if let savedChoice { defaults.set(savedChoice, forKey: BookLayoutPolicy.enabledKey) } else { defaults.removeObject(forKey: BookLayoutPolicy.enabledKey) }
            }
            defaults.set(true, forKey: BookLayoutPolicy.enabledKey)

            let screen = try hostBibleScreen(Self.placeholderChapter(verses: 30, words: 6...40), themes: themes)
            defer { close(screen.window) }
            spin(seconds: 3)
            let navigation = navigationControllers(in: screen.window.rootViewController)
            XCTAssertFalse(navigation.isEmpty, "no navigation controller found")
            XCTAssertTrue(navigation.allSatisfy(\.isNavigationBarHidden), "the book has no navigation bar over its pages")
            try saveSnapshot(screen.window, named: "bible-book-view")

            // The book switched off: the scrolling list has its bars back.
            defaults.set(false, forKey: BookLayoutPolicy.enabledKey)
            spin(seconds: 1.5)
            XCTAssertTrue(navigation.contains { !$0.isNavigationBarHidden }, "the list keeps its navigation bar")
            try saveSnapshot(screen.window, named: "bible-list-view")
        }
    }

    func test_bibleScreen_bookView_wordBanner_staysOffTheTextAndTheRail() throws {
        // A word open for study shows its banner. Over the book it must cover no text, leave
        // the pages' cut alone and not move the tool rail.
        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            let defaults = UserDefaults.standard
            let savedChoice = defaults.object(forKey: BookLayoutPolicy.enabledKey)
            defer {
                if let savedChoice { defaults.set(savedChoice, forKey: BookLayoutPolicy.enabledKey) } else { defaults.removeObject(forKey: BookLayoutPolicy.enabledKey) }
            }
            defaults.set(true, forKey: BookLayoutPolicy.enabledKey)

            let screen = try hostBibleScreen(Self.placeholderChapter(verses: 30, words: 6...40), themes: themes)
            defer { close(screen.window) }
            spin(seconds: 3)
            let before = try pixels(screen.window)
            try saveSnapshot(screen.window, named: "bible-book-view-before-banner")
            // Long, so over the list it would wrap to two lines; in none of the verses.
            screen.session.selectedWord = String(repeating: "palabra ", count: 14)
            spin(seconds: 1.5)
            try saveSnapshot(screen.window, named: "bible-book-view-banner")
            let after = try pixels(screen.window)

            let insets = screen.window.safeAreaInsets
            let geometry = BookSpreadGeometry.make(
                size: screen.window.bounds.size,
                leadingInset: insets.left + BookToolRail.width,
                trailingInset: insets.right,
                topInset: insets.top,
                bottomInset: insets.bottom,
                fold: nil,
                fontSize: ReadingMetrics.effectiveFontSize(themes.bodyFontSize)
            )
            let textTop = Int(geometry.leftColumn.minY.rounded(.down))
            let width = before.width, height = before.height
            let rail = Int(BookToolRail.width)
            let text = before.changes(to: after, x: rail..<width, y: textTop..<height)
            XCTAssertEqual(text.count, 0, "the banner covers no text, and the pages keep their cut: \(text.description)")
            // A rail moved even a point changes thousands of pixels; its Liquid Glass circles
            // redraw a few of their own (21 on the simulator) whenever the screen changes.
            let railChanges = before.changes(to: after, x: 0..<rail, y: 0..<height)
            XCTAssertLessThan(railChanges.count, 200, "the tool rail stays put: \(railChanges.description)")
            XCTAssertGreaterThan(before.changes(to: after, x: rail..<width, y: 0..<textTop).count, 0,
                                 "the banner shows, above the text")
        }
    }

    func test_psalmSizedChapter_laysOutInReasonableTime() throws {
        // Salmos 119 has 176 verses: every one is measured before the first page shows.
        try withReadingSettings(.trueDark, fontSize: 24, family: .inter) { themes in
            let start = Date()
            let hosted = try host(Self.placeholderChapter(verses: 176, words: 8...30), themes: themes)
            defer { close(hosted.window) }
            spin(seconds: 10) { hosted.state.pagination != nil }
            let elapsed = Date().timeIntervalSince(start)
            let pages = try XCTUnwrap(hosted.state.pagination)
            print("BOOK-PERF 176 verses laid out in \(Int(elapsed * 1000)) ms, \(pages.columns.count) pages")
            XCTAssertEqual(Set(pages.columns.flatMap(\.ids)).count, 177, "every verse, once each, plus the opener")
        }
    }

    func test_probe_realModules_verseTap_bookVsList() throws {
        // Kevin's own modules (copies in ESPADA_PROBE_DIR, never in the repository): RV60a,
        // Clarke, Certeza, Multiléxico, with a word still open for study, as on his phone.
        let dir = ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? ""
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        func find(_ suffix: String, _ containing: String = "") -> String? {
            files.first { $0.hasSuffix(suffix) && (containing.isEmpty || $0.localizedCaseInsensitiveContains(containing)) }
                .map { dir + "/" + $0 }
        }
        guard let bible = find(".bblx"), let commentary = find(".cmti", "clarke"),
              let dictionary = find(".dcti"), let lexicon = find(".lexi") else {
            throw XCTSkip("Kevin's modules are not in ESPADA_PROBE_DIR")
        }
        let defaults = UserDefaults.standard
        let saved = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("espada.") || $0.key == BookLayoutPolicy.enabledKey }
        defer {
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("espada.") || key == BookLayoutPolicy.enabledKey {
                if let value = saved[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            for book in [true, false] {
                defaults.set(book, forKey: BookLayoutPolicy.enabledKey)
                let store = ModuleStore()
                let session = StudySession()
                session.store = store
                session.activeBiblePath = bible
                session.activeCommentaryPath = commentary
                session.activeDictionaryPath = dictionary
                session.activeLexiconPath = lexicon
                session.companionSpanishBiblePath = find(".bbli", "1960")
                session.activeInterlinearPath = find(".bbli", "ShemTov")
                session.book = 40
                session.chapter = 23
                session.verse = 1
                session.selectedWord = "alabe"
                session.strongCode = "H1984"
                let root = BibleView()
                    .environment(\.espadaWideWindow, true)
                    .environment(store)
                    .environment(session)
                    .environment(themes)
                    .environment(ChromeScrollController())
                guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
                    throw XCTSkip("no window scene in the test host")
                }
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
                window.rootViewController = UIHostingController(rootView: root)
                window.isHidden = false
                defer { close(window) }
                spin(seconds: 15) { !session.chapterVerses.isEmpty && !session.isLoadingChapter }
                spin(seconds: 4)
                func busy() -> Bool { session.isLoadingCommentary || session.isLoadingDictionary || session.isLoadingLexicon }
                var costs: [String] = []
                for verse in [3, 5, 2, 6, 4, 7] {
                    let cpu = Self.mainThreadCPU()
                    let start = Date()
                    session.selectVerse(verse)
                    spin(seconds: 0.05)
                    spin(seconds: 10) { !busy() }
                    let settled = Date().timeIntervalSince(start)
                    spin(seconds: 0.8)
                    costs.append("\(Int((Self.mainThreadCPU() - cpu) * 1000))ms cpu/\(Int(settled * 1000))ms wall")
                }
                print("TAP-PROBE \(book ? "book" : "list") (\(session.chapterVerses.count) verses): " + costs.joined(separator: ", "))
                try saveSnapshot(window, named: book ? "probe-book-after-taps" : "probe-list-after-taps")
            }
        }
    }

    func test_probe_realChapter_studyTaps_whereTheBookGoes() throws {
        // Kevin's RV60a, Mateo 23, study mode on: tap each verse of the first spread in turn
        // and log where the book goes, and whether the tapped verse is still on screen.
        let dir = ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? ""
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        guard let bible = files.first(where: { $0.hasSuffix(".bblx") }).map({ dir + "/" + $0 }) else {
            throw XCTSkip("Kevin's modules are not in ESPADA_PROBE_DIR")
        }
        let defaults = UserDefaults.standard
        let saved = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("espada.") }
        defer {
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("espada.") {
                if let value = saved[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            let store = ModuleStore()
            let session = StudySession()
            session.store = store
            session.activeBiblePath = bible
            session.book = 40
            session.chapter = 23
            session.verse = 1
            Task { await session.reloadChapter() }
            spin(seconds: 15) { !session.chapterVerses.isEmpty && !session.isLoadingChapter }
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
                throw XCTSkip("no window scene in the test host")
            }
            let state = BookReaderState()
            let root = BookSpreadView(state: state, studyMode: true) { _ in }
                .safeAreaInset(edge: .leading, spacing: 0) { Color.clear.frame(width: BookToolRail.width) }
                .background(themes.theme.background)
                .environment(store)
                .environment(session)
                .environment(themes)
                .environment(ChromeScrollController())
            let controller = UIHostingController(rootView: root)
            controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: Self.tabRail)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
            window.rootViewController = controller
            window.isHidden = false
            defer { close(window) }
            let first = try settledPages(state)
            let key = session.lastPresentedChapterKey
            @MainActor func onScreen() -> [Int] { state.pages(for: key)?.verses(inSpread: state.spread).sorted() ?? [] }
            print("WALK start: spread \(state.spread) of \(first.spreadCount), verses \(onScreen())")
            try saveSnapshot(window, named: "walk-0-start")
            for verse in onScreen() where verse > 0 {
                let before = state.pagination
                let start = Date()
                session.selectVerse(verse)
                spin(seconds: 1.5) { state.pagination != before }
                let relaid = Date().timeIntervalSince(start)
                spin(seconds: 0.6)
                let shown = onScreen()
                print("WALK tap \(verse): re-laid out in \(Int(relaid * 1000)) ms, spread \(state.spread) of \(state.pagination?.spreadCount ?? 0), verses \(shown), tapped verse \(shown.contains(verse) ? "on screen" : "GONE")")
                try saveSnapshot(window, named: "walk-\(verse)")
            }
        }
    }

    func test_memoryWarning_keepsTheWholeChapter_andThePlaceInTheBook() throws {
        // Kevin 2026-12-06: a page turn "goes to the next chapter instead of the continuation
        // of the chapter". A memory warning cut a chapter of more than 40 verses down to the
        // 17 around the selected verse — verse 1 after a page turn — so the book ended the
        // chapter at verse 9, and the next turn went on to the next chapter.
        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            let hosted = try hostLoaded([24: Self.placeholderChapter(verses: 51, words: 8...30)], book: 40, chapter: 24, themes: themes, studyMode: true)
            defer { close(hosted.window) }
            let state = hosted.state, session = hosted.session
            let key = try XCTUnwrap(session.lastPresentedChapterKey, "the chapter loaded")
            let pages = try settledPages(state)
            XCTAssertGreaterThanOrEqual(pages.spreadCount, 5, "a long chapter: many spreads")
            state.show(spread: 3)
            let verses = session.chapterVerses.map(\.verse)
            let tokens = session.selectedVerseTokens
            XCTAssertEqual(session.verse, 1, "after the page turns the selection is still verse 1")
            XCTAssertFalse(tokens.isEmpty, "verse 1 is open for study, its words in rows")
            session.companionVerseSpanish = [1: "Texto acompañante"]

            // What the app does on UIApplication.didReceiveMemoryWarningNotification.
            hosted.store.handleMemoryPressure()
            session.handleMemoryPressure()
            spin(seconds: 1)
            try saveSnapshot(hosted.window, named: "book-after-memory-warning")

            XCTAssertEqual(session.chapterVerses.map(\.verse), verses, "the whole chapter stays")
            XCTAssertEqual(session.lastPresentedChapterKey, key, "under its own key")
            XCTAssertEqual(session.selectedVerseTokens, tokens, "the study verse keeps its words")
            XCTAssertEqual(session.companionVerseSpanish, [1: "Texto acompañante"], "and its companion text: nothing would load it again")
            XCTAssertEqual(state.pages(for: key), pages, "the pages stay as they were")
            XCTAssertEqual(state.spread, 3, "and so does the place")
            XCTAssertEqual(state.turn(.next, chapter: key), .spread(4), "the next turn goes on in the chapter")
        }
    }

    func test_turnPage_turnsWithinTheChapter_overItsEdges_andThePageComesBack() throws {
        // The page edges and the tool rail's arrows turn pages through `turnPage`: within the
        // chapter, and over its edge only from its last or first spread. Turned back, the
        // chapter before opens on its last spread. Each time the page comes back.
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                let chapter = Self.placeholderChapter(verses: 30, words: 6...40)
                let hosted = try hostLoaded([23: chapter, 24: chapter], book: 40, chapter: 23, themes: themes)
                defer { close(hosted.window) }
                let state = hosted.state, session = hosted.session
                let pages = try settledPages(state)
                XCTAssertGreaterThanOrEqual(pages.spreadCount, 3)
                @MainActor func settled() -> Bool { !state.swipe.isCommitting && state.swipe.opacity == 1 }
                @MainActor func showing(_ chapter: Int) -> Bool { session.lastPresentedChapterKey?.hasSuffix("|40|\(chapter)") == true }

                state.turnPage(.next, session: session, reduceMotion: false)
                spin(seconds: 6) { state.spread == 1 && settled() }
                XCTAssertEqual(state.spread, 1, "the next spread")
                XCTAssertTrue(settled(), "the page has come back")
                XCTAssertEqual(session.chapter, 23, "the same chapter")

                state.turnPage(.previous, session: session, reduceMotion: true)
                XCTAssertEqual(state.spread, 0, "with reduced motion, at once")

                state.show(spread: pages.spreadCount - 1)
                state.turnPage(.next, session: session, reduceMotion: false)
                spin(seconds: 5) { showing(24) && settled() }
                XCTAssertEqual(session.chapter, 24, "from the last spread, on into the next chapter")
                XCTAssertTrue(showing(24))
                XCTAssertEqual(state.spread, 0, "at its start")
                XCTAssertTrue(settled(), "and the page has come back")

                state.turnPage(.previous, session: session, reduceMotion: false)
                spin(seconds: 5) { showing(23) && settled() && state.spread == pages.spreadCount - 1 }
                XCTAssertEqual(session.chapter, 23, "from the first spread, back into the chapter before")
                XCTAssertEqual(state.spread, pages.spreadCount - 1, "on its last spread")
                XCTAssertTrue(settled())
            }
        }
    }

    func test_turnPage_atTheBiblesFirstAndLastPage_staysPut_andThePageComesBack() throws {
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                for (book, chapter, decision) in [(1, 1, ChapterSwipeDecision.previous), (66, 22, .next)] {
                    let hosted = try hostLoaded([chapter: Self.placeholderChapter(verses: 12, words: 6...30)], book: book, chapter: chapter, themes: themes)
                    defer { close(hosted.window) }
                    let state = hosted.state
                    let pages = try settledPages(state)
                    state.show(spread: decision == .next ? pages.spreadCount - 1 : 0)
                    state.turnPage(decision, session: hosted.session, reduceMotion: false)
                    XCTAssertTrue(state.swipe.isCommitting, "the page starts to leave")
                    spin(seconds: 6) { !state.swipe.isCommitting }
                    XCTAssertEqual(hosted.session.book, book)
                    XCTAssertEqual(hosted.session.chapter, chapter, "nothing comes before Génesis 1 or after Apocalipsis 22")
                    XCTAssertFalse(state.swipe.isCommitting, "the page has come back")
                    XCTAssertEqual(state.swipe.opacity, 1, accuracy: 0.01)
                }
            }
        }
    }

    func test_turnPage_whileTheNextChapterLoads_doesNotTurnAgain() throws {
        // With reduced motion a turn has no fade to wait for: a second tap on the arrow before
        // the next chapter came counted from the pages still on screen, and skipped a chapter.
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                let hosted = try hostLoaded([23: Self.placeholderChapter(verses: 30, words: 6...40)], book: 40, chapter: 23, themes: themes)
                defer { close(hosted.window) }
                let pages = try settledPages(hosted.state)
                hosted.state.show(spread: pages.spreadCount - 1)
                hosted.state.turnPage(.next, session: hosted.session, reduceMotion: true)
                hosted.state.turnPage(.next, session: hosted.session, reduceMotion: true)
                XCTAssertEqual(hosted.session.chapter, 24, "one chapter on, not two")
            }
        }
    }

    func test_turnPage_intoAChapterWithoutPages_theArrowsStillGoOn() throws {
        // A Bible without the Old Testament, back from Mateo 1, or a chapter that failed to
        // load: the screen shows a message, not pages, so the turn into it never lands. The
        // rail's arrows must still go on, by chapter, and the page must not stay faded out.
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                // Only Mateo 23 is in the cache: 24 and 25 load from the empty stand-in file, and fail.
                let hosted = try hostLoaded([23: Self.placeholderChapter(verses: 30, words: 6...40)], book: 40, chapter: 23, themes: themes)
                defer { close(hosted.window) }
                let state = hosted.state, session = hosted.session
                let pages = try settledPages(state)
                state.show(spread: pages.spreadCount - 1)
                state.turnPage(.next, session: session, reduceMotion: false)
                spin(seconds: 5) { session.chapter == 24 && BookReaderState.showsMessageInsteadOfPages(session) }
                XCTAssertEqual(session.chapter, 24)
                XCTAssertTrue(BookReaderState.showsMessageInsteadOfPages(session), "Mateo 24 is not in this Bible")

                state.turnPage(.next, session: session, reduceMotion: false)
                XCTAssertEqual(session.chapter, 25, "the arrow goes on, by chapter")
                XCTAssertFalse(state.swipe.isCommitting, "and the page is not left faded out")
                XCTAssertEqual(state.swipe.opacity, 1, accuracy: 0.01)
                spin(seconds: 5) { BookReaderState.showsMessageInsteadOfPages(session) }
                state.turnPage(.previous, session: session, reduceMotion: false)
                XCTAssertEqual(session.chapter, 24, "and back")
            }
        }
    }

    func test_turnPage_withNoBibleChosen_staysPut() throws {
        // «Seleccione una Biblia»: nowhere to go, and nothing to save as the place or a recent verse.
        try keepingSettings {
            let session = StudySession()
            session.activeBiblePath = nil
            session.book = 40
            session.chapter = 23
            session.chapterVerses = []
            session.chapterError = "Seleccione una Biblia en el menú de módulos."
            let state = BookReaderState()
            state.turnPage(.next, session: session, reduceMotion: true)
            XCTAssertEqual(session.chapter, 23, "nowhere to go")
            state.turnPage(.previous, session: session, reduceMotion: false)
            spin(seconds: 6) { !state.swipe.isCommitting }
            XCTAssertEqual(session.chapter, 23, "either way")
            XCTAssertFalse(state.swipe.isCommitting, "the page is not left faded out")
        }
    }

    func test_bibleScreen_bookView_railArrows_turnPages_notChapters() throws {
        // Kevin 2026-12-06: "I'm swiping and I'm using the arrows, same thing happens". The
        // rail's ‹ › were chapter buttons, taken for page arrows; in the book they turn pages.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(true, forKey: BookLayoutPolicy.enabledKey)
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 30, words: 6...40), themes: themes)
                defer { close(screen.window) }
                @MainActor func button(_ label: String) -> NSObject? {
                    Self.accessibilityNodes(in: screen.window).first {
                        $0.accessibilityLabel == label && $0.accessibilityTraits.contains(.button)
                    }
                }
                let first = try XCTUnwrap(settledFooter(in: screen.window), "the book shows its footer")
                XCTAssertNil(button("Capítulo siguiente"), "no chapter arrow in the book")
                let next = try XCTUnwrap(button("Página siguiente"), "the rail's next-page arrow")
                XCTAssertTrue(next.accessibilityActivate())
                spin(seconds: 6) { Self.bookFooter(in: screen.window).map { $0 != first } ?? false }
                XCTAssertEqual(screen.session.chapter, 23, "a page turned, not the chapter")
                XCTAssertNotEqual(settledFooter(in: screen.window), first, "the next spread is on screen")
                XCTAssertTrue(try XCTUnwrap(button("Página anterior"), "the rail's previous-page arrow").accessibilityActivate())
                spin(seconds: 6) { Self.bookFooter(in: screen.window) == first }
                XCTAssertEqual(screen.session.chapter, 23)
                XCTAssertEqual(Self.bookFooter(in: screen.window), first, "back on the first spread")
            }
        }
    }

    func test_swipe_onABlankPartOfThePage_turnsIt() throws {
        // Kevin 2026-12-06: at the end of a chapter the book "gets stuck and does not go to the
        // next chapter regardless of what I do". A chapter's last spread is mostly blank, under
        // its last lines and all of the right page when it ends on the left one, and only the
        // text took a swipe. Real touches, through UIKit's hit-testing, on the whole screen.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(true, forKey: BookLayoutPolicy.enabledKey)
                /// Mateo 23 in three short verses: one spread, its right page blank. The chapter
                /// the session asks for after a swipe from `start`, 220 pt to the left. `shift`:
                /// how far left the window stands, so that a point on its right page lies on the
                /// simulator's screen (466 pt wide, folded), where touches land.
                @MainActor func chapter(afterSwipeFrom start: CGPoint, shift: CGFloat = 0) throws -> Int {
                    let screen = try hostBibleScreen(Self.placeholderChapter(verses: 3, words: 6...10), themes: themes)
                    defer { close(screen.window) }
                    screen.window.frame.origin.x = -shift
                    screen.window.makeKey()
                    XCTAssertNotNil(settledFooter(in: screen.window), "the book is on screen")
                    let onScreen = screen.window.convert(start, to: screen.window.screen.coordinateSpace)
                    XCTAssertTrue(screen.window.screen.bounds.insetBy(dx: 10, dy: 10).contains(onScreen), "the swipe starts on the screen")
                    guard let finger = SyntheticFinger(window: screen.window) else {
                        throw XCTSkip("no touch synthesis on this system")
                    }
                    finger.swipe(from: start, by: CGVector(dx: -220, dy: 0))
                    spin(seconds: 6) { screen.session.chapter != 23 }
                    return screen.session.chapter
                }
                XCTAssertEqual(try chapter(afterSwipeFrom: CGPoint(x: 300, y: 130)), 24, "a swipe over the text turns the page, here on into the next chapter")
                XCTAssertEqual(try chapter(afterSwipeFrom: CGPoint(x: 300, y: 520)), 24, "and so does one under the text")
                XCTAssertEqual(try chapter(afterSwipeFrom: CGPoint(x: 760, y: 330), shift: 485), 24, "and one on the blank right page")
            }
        }
    }

    func test_swipe_inALongChapter_turnsOneSpreadAtATime() throws {
        // Kevin's report itself (2026-12-06): a swipe went to the next chapter "instead of the
        // continuation of the chapter". Real touches inside a long chapter: over the text, between
        // the pages, and back, each a spread at a time and all in the same chapter.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(true, forKey: BookLayoutPolicy.enabledKey)
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 30, words: 6...40), themes: themes)
                defer { close(screen.window) }
                // 200 pt to the left: the spine and the inner half of each page lie on the
                // simulator's screen (466 pt wide, folded), where touches land.
                screen.window.frame.origin.x = -200
                screen.window.makeKey()
                guard let finger = SyntheticFinger(window: screen.window) else {
                    throw XCTSkip("no touch synthesis on this system")
                }
                /// Pages left after the spread on screen, from its footer («Quedan 8 páginas…»).
                @MainActor func pagesLeft() -> Int? {
                    settledFooter(in: screen.window).flatMap { $0.split(separator: " ").compactMap { Int($0) }.first }
                }
                @MainActor func swipe(from start: CGPoint, by dx: CGFloat) -> Int? {
                    let before = Self.bookFooter(in: screen.window)
                    finger.swipe(from: start, by: CGVector(dx: dx, dy: 0))
                    spin(seconds: 6) { Self.bookFooter(in: screen.window).map { $0 != before } ?? false }
                    return pagesLeft()
                }
                let first = try XCTUnwrap(pagesLeft(), "the book shows its footer")
                XCTAssertGreaterThanOrEqual(first, 6, "spreads enough to turn through")
                let spine = try XCTUnwrap(Self.spineX(in: screen.window), "both footers on screen")
                for point in [CGPoint(x: 420, y: 300), CGPoint(x: spine, y: 300), CGPoint(x: 640, y: 300)] {
                    let onScreen = screen.window.convert(point, to: screen.window.screen.coordinateSpace)
                    XCTAssertTrue(screen.window.screen.bounds.insetBy(dx: 10, dy: 10).contains(onScreen), "\(point) lies on the screen")
                }

                XCTAssertEqual(swipe(from: CGPoint(x: 420, y: 300), by: -200), first - 2, "a swipe over the text: the next spread")
                XCTAssertEqual(swipe(from: CGPoint(x: spine, y: 300), by: -220), first - 4, "one between the pages: the spread after")
                XCTAssertEqual(swipe(from: CGPoint(x: 420, y: 300), by: 220), first - 2, "and one the other way: back a spread")
                XCTAssertEqual(screen.session.chapter, 23, "all in the same chapter")
            }
        }
    }

    func test_probe_realBibleScreen_pageWalk() throws {
        // The whole Bible screen with Kevin's study setup (a word open, Clarke, Certeza,
        // Multiléxico), turned by the book's own "Página siguiente" action: the same
        // `perform` a swipe reaches, not a copy of it.
        let dir = ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? ""
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        func find(_ suffix: String, _ containing: String = "") -> String? {
            files.first { $0.hasSuffix(suffix) && (containing.isEmpty || $0.localizedCaseInsensitiveContains(containing)) }
                .map { dir + "/" + $0 }
        }
        guard let bible = find(".bblx") else { throw XCTSkip("Kevin's modules are not in ESPADA_PROBE_DIR") }
        let env = ProcessInfo.processInfo.environment
        let start = (env["ESPADA_WALK_START"] ?? "40:23").split(separator: ":").compactMap { Int($0) }
        let steps = Int(env["ESPADA_WALK_STEPS"] ?? "") ?? 24
        let actionName = env["ESPADA_WALK_ACTION"] ?? "Página siguiente"
        let studied = env["ESPADA_WALK_PLAIN"] != "1"
        let wasAutomated = Self.setAccessibilityAutomation(true) ?? false
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        let defaults = UserDefaults.standard
        let saved = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("espada.") || $0.key == BookLayoutPolicy.enabledKey }
        defer {
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("espada.") || key == BookLayoutPolicy.enabledKey {
                if let value = saved[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        defaults.set(true, forKey: BookLayoutPolicy.enabledKey)
        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            let store = ModuleStore()
            let session = StudySession()
            session.store = store
            session.activeBiblePath = bible
            if studied {
                session.activeCommentaryPath = find(".cmti", "clarke")
                session.activeDictionaryPath = find(".dcti")
                session.activeLexiconPath = find(".lexi")
                session.companionSpanishBiblePath = find(".bbli", "1960")
                session.activeInterlinearPath = find(".bbli", "ShemTov")
                session.selectedWord = "alabe"
                session.strongCode = "H1984"
            }
            session.book = start.first ?? 40
            session.chapter = start.count > 1 ? start[1] : 23
            session.verse = 1
            let root = RootViewlessBible()
                .environment(\.espadaWideWindow, true)
                .environment(store)
                .environment(session)
                .environment(themes)
                .environment(ChromeScrollController())
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
                throw XCTSkip("no window scene in the test host")
            }
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
            window.rootViewController = UIHostingController(rootView: root)
            window.isHidden = false
            defer { close(window) }
            spin(seconds: 15) { !session.chapterVerses.isEmpty && !session.isLoadingChapter }
            spin(seconds: 4)

            @MainActor func heads() -> String {
                let labels = Self.accessibilityNodes(in: window).compactMap { node -> String? in
                    guard node.accessibilityTraits.contains(.header), let label = node.accessibilityLabel else { return nil }
                    return label.uppercased().contains(":") || label.contains("capítulo") ? label : nil
                }
                let footer = Self.accessibilityNodes(in: window).compactMap(\.accessibilityLabel).first {
                    $0.contains("en el capítulo") || $0 == "Fin del capítulo"
                }
                return "\(labels.joined(separator: " | ")) [\(footer ?? "no footer")]"
            }
            @MainActor func where_() -> String {
                let shown = BookPagination.location(fromPresentedKey: session.lastPresentedChapterKey).map { "\($0.book):\($0.chapter)" } ?? "-"
                return "shown \(shown) asked \(session.book):\(session.chapter) v\(session.verse) verses \(session.chapterVerses.count) loading \(session.isLoadingChapter)"
            }
            print("SCREENWALK start: \(where_()) \(heads())")
            try saveSnapshot(window, named: "screen-00")
            let memoryAt = Int(env["ESPADA_WALK_MEMORY_AT"] ?? "") ?? 0
            for step in 1...steps {
                if step == memoryAt {
                    // What the app does on UIApplication.didReceiveMemoryWarningNotification.
                    store.handleMemoryPressure()
                    session.handleMemoryPressure()
                    spin(seconds: 1.5)
                    print("SCREENWALK memory warning: \(where_()) verses now \(session.chapterVerses.first?.verse ?? 0)–\(session.chapterVerses.last?.verse ?? 0) (\(session.chapterVerses.count)) \(heads())")
                    try saveSnapshot(window, named: "screen-memory")
                }
                let actions = Self.accessibilityNodes(in: window).flatMap { $0.accessibilityCustomActions ?? [] }
                guard let action = actions.first(where: { $0.name == actionName }) else {
                    print("SCREENWALK \(step): no '\(actionName)' action; actions: \(Set(actions.map(\.name)).sorted())")
                    spin(seconds: 1)
                    continue
                }
                _ = action.actionHandler?(action)
                if env["ESPADA_WALK_MEMORY_DURING"] == "1", let every = Int(env["ESPADA_WALK_MEMORY_EVERY"] ?? ""), step % every == 0 {
                    // A warning while the turn is under way (a chapter loading and being measured).
                    spin(seconds: Double(env["ESPADA_WALK_MEMORY_DELAY"] ?? "") ?? 0.03)
                    store.handleMemoryPressure()
                    session.handleMemoryPressure()
                    print("SCREENWALK \(step) memory warning during the turn: \(where_())")
                }
                spin(seconds: 0.2)
                spin(seconds: 8) { !session.isLoadingChapter && session.lastPresentedChapterKey?.hasSuffix("|\(session.book)|\(session.chapter)") == true }
                spin(seconds: 1.2)
                print("SCREENWALK \(step): \(where_()) \(heads())")
                try saveSnapshot(window, named: String(format: "screen-%02d", step))
            }
        }
    }

    /// Lets SwiftUI build its accessibility tree in the test host, as VoiceOver and UI
    /// tests make it, so the book's own actions and buttons can be found and run. Returns
    /// whether it was on before, to put back; nil when the switch is missing on this system.
    @discardableResult
    private static func setAccessibilityAutomation(_ on: Bool) -> Bool? {
        guard let handle = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let setter = dlsym(handle, "_AXSSetAutomationEnabled") else { return nil }
        typealias Setter = @convention(c) (Int32) -> Void
        typealias Getter = @convention(c) () -> Int32
        let was = dlsym(handle, "_AXSAutomationEnabled").map { unsafeBitCast($0, to: Getter.self)() & 0xFF != 0 } ?? false
        unsafeBitCast(setter, to: Setter.self)(on ? 1 : 0)
        return was
    }

    /// The book's footer once it has stopped changing for half a second, so no turn is still
    /// under way (a tap then is dropped on purpose). Generous: the simulator stalls for about
    /// three seconds the first time a test process draws the glass and blur effects.
    private func settledFooter(in window: UIWindow, within seconds: TimeInterval = 8) -> String? {
        var footer = Self.bookFooter(in: window)
        var since = Date()
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            spin(seconds: 0.05)
            let now = Self.bookFooter(in: window)
            if now != footer {
                footer = now
                since = Date()
            } else if footer != nil, Date().timeIntervalSince(since) >= 0.5 {
                break
            }
        }
        return footer
    }

    /// The spine, in window points: halfway between the left page's outer edge (where its footer
    /// starts) and the right page's (where its footer ends). The pages stand evenly about it.
    private static func spineX(in window: UIWindow) -> CGFloat? {
        let nodes = accessibilityNodes(in: window)
        guard let left = nodes.first(where: { $0.accessibilityLabel.map { $0.hasSuffix("en el capítulo") || $0 == "Fin del capítulo" } ?? false }),
              let right = nodes.first(where: { $0.accessibilityLabel?.contains("por ciento de") == true }) else { return nil }
        let leftFrame = window.convert(left.accessibilityFrame, from: window.screen.coordinateSpace)
        let rightFrame = window.convert(right.accessibilityFrame, from: window.screen.coordinateSpace)
        return (leftFrame.minX + rightFrame.maxX) / 2
    }

    /// The book's footer, left page: where the spread is in the chapter.
    private static func bookFooter(in window: UIWindow) -> String? {
        accessibilityNodes(in: window).compactMap(\.accessibilityLabel).first {
            $0.hasSuffix("en el capítulo") || $0 == "Fin del capítulo"
        }
    }

    /// Every accessibility element under the window, depth first.
    private static func accessibilityNodes(in window: UIWindow) -> [NSObject] {
        var found: [NSObject] = []
        var seen = Set<ObjectIdentifier>()
        func visit(_ object: NSObject, depth: Int) {
            guard depth < 60, seen.insert(ObjectIdentifier(object)).inserted else { return }
            found.append(object)
            if let view = object as? UIView {
                for sub in view.subviews { visit(sub, depth: depth + 1) }
            }
            if let elements = object.accessibilityElements as? [NSObject] {
                for element in elements { visit(element, depth: depth + 1) }
            } else {
                let count = object.accessibilityElementCount()
                if count != NSNotFound, count > 0 {
                    for index in 0..<count {
                        if let element = object.accessibilityElement(at: index) as? NSObject { visit(element, depth: depth + 1) }
                    }
                }
            }
        }
        visit(window, depth: 0)
        return found
    }

    func test_studyTap_onAVerseRunningOverThePages_keepsItWhereItWasTapped() throws {
        // Kevin 2026-12-05: in the book a verse tapped for study jumped away from the finger.
        // The verse open for study was never cut, so one running over from the left page to
        // the right moved whole to the right page; at the right page's foot it turned the
        // spread. Now it is cut between its rows of words and begins where it was tapped.
        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            var verses = Self.placeholderChapter(verses: 30, words: 18...40)
            for index in verses.indices where index > 0 { verses[index].headings = [] }
            let hosted = try host(verses, themes: themes, toolRail: true, studyMode: true)
            defer { close(hosted.window) }
            let store = ModuleStore() // the session's store is weak: the test keeps it
            hosted.session.store = store
            let pages = try settledPages(hosted.state)
            let pair = pages.columns(ofSpread: 0)
            let left = Set(pair.left?.ids ?? []), right = Set(pair.right?.ids ?? [])
            let overPages = try XCTUnwrap(left.intersection(right).filter { $0 > 1 }.min(), "a verse runs over from the left page to the right")
            let overSpreads = right.subtracting(left).max().flatMap { last in
                pages.columns(ofSpread: 1).left?.ids.contains(last) == true ? last : nil
            }
            let key = hosted.session.lastPresentedChapterKey
            for verse in [overPages] + (overSpreads.map { [$0] } ?? []) {
                let column = try XCTUnwrap(hosted.state.pagination?.columnIndex(containing: verse))
                let before = hosted.state.pagination
                hosted.session.selectVerse(verse)
                XCTAssertFalse(hosted.session.selectedVerseTokens.isEmpty, "verse \(verse) opens for study, its words in rows")
                spin(seconds: 1.5) { hosted.state.pagination != before }
                XCTAssertNotEqual(hosted.state.pagination, before, "verse \(verse): the chapter was laid out again, its words in rows")
                spin(seconds: 0.4)
                let after = try XCTUnwrap(hosted.state.pages(for: key) ?? hosted.state.pagination)
                XCTAssertEqual(hosted.state.spread, 0, "verse \(verse): the book did not turn")
                XCTAssertEqual(after.columnIndex(containing: verse), column, "verse \(verse) still begins on the page it was tapped on")
                try saveSnapshot(hosted.window, named: "study-tap-verse-\(verse)")
            }
            XCTAssertNotNil(overSpreads, "the first spread's right page runs over to the next spread")
        }
    }

    func test_studyTap_onLinesCarriedOverFromTheSpreadBefore_staysOnThisSpread() throws {
        // A verse begins at the foot of spread 0 and carries over to spread 1; the reader,
        // on spread 1, taps those lines for study. The book must not turn back to spread 0,
        // where the verse begins: the lines tapped would leave the screen.
        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            var verses = Self.placeholderChapter(verses: 30, words: 18...40)
            for index in verses.indices where index > 0 { verses[index].headings = [] }
            let hosted = try host(verses, themes: themes, toolRail: true, studyMode: true)
            defer { close(hosted.window) }
            let store = ModuleStore() // the session's store is weak: the test keeps it
            hosted.session.store = store
            let pages = try settledPages(hosted.state)
            let carried = try XCTUnwrap(
                pages.columns(ofSpread: 1).left?.ids.first.flatMap { first in pages.columnIndex(containing: first) == 1 ? first : nil },
                "a verse carries over from spread 0 to spread 1"
            )
            hosted.state.show(spread: 1)
            spin(seconds: 0.3)
            let before = hosted.state.pagination
            hosted.session.selectVerse(carried)
            spin(seconds: 1.5) { hosted.state.pagination != before }
            XCTAssertNotEqual(hosted.state.pagination, before, "the chapter was laid out again, the verse in rows")
            spin(seconds: 0.4)
            XCTAssertEqual(hosted.state.spread, 1, "the book stays where the lines were tapped")
            XCTAssertTrue(hosted.state.pagination?.verses(inSpread: 1).contains(carried) ?? false, "and they are still on it")
            try saveSnapshot(hosted.window, named: "study-tap-carried-over")
        }
    }

    func test_verseText_carriesNoTextSelectionLayer_inTheBookOrTheList() throws {
        // Kevin 2026-12-05: a tap to study a verse "never changes, or takes forever" in the
        // book, and lags a bit in the list. On iOS 27 a selectable Text lays a UIKit selection
        // layer over itself (text taps, tap-and-a-half, the loupe) that meets every finger
        // before the verse's own tap: with selectable verses there was one per verse on screen.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
        func selectionLayers(in window: UIWindow) -> [String] {
            all(window).flatMap { view in
                (view.gestureRecognizers ?? []).map { "\(type(of: $0))" }.filter {
                    $0.hasPrefix("UIText") || $0.contains("TapAndAHalf") || $0.contains("Loupe")
                }
            }
        }
        // The check itself works on this system: a selectable text does carry a layer.
        let control = UIWindow(windowScene: scene)
        control.frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        control.rootViewController = UIHostingController(rootView: Text("Texto de prueba.").textSelection(.enabled))
        control.isHidden = false
        spin(seconds: 1)
        XCTAssertFalse(selectionLayers(in: control).isEmpty, "a selectable text carries a selection layer: the check can see one")
        close(control)

        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            let defaults = UserDefaults.standard
            let savedChoice = defaults.object(forKey: BookLayoutPolicy.enabledKey)
            defer {
                if let savedChoice { defaults.set(savedChoice, forKey: BookLayoutPolicy.enabledKey) } else { defaults.removeObject(forKey: BookLayoutPolicy.enabledKey) }
            }
            for book in [true, false] {
                defaults.set(book, forKey: BookLayoutPolicy.enabledKey)
                let screen = try hostBibleScreen(Self.taggedRedLetterChapter(verses: 39), themes: themes)
                defer { close(screen.window) }
                spin(seconds: 3)
                let view = book ? "book" : "list"
                XCTAssertEqual(screen.session.chapterVerses.count, 39, "\(view): the chapter is loaded")
                // The view under test is the one on screen: the list scrolls, the book does not.
                XCTAssertEqual(all(screen.window).contains { $0 is UIScrollView }, !book, "\(view) is on screen")
                XCTAssertEqual(selectionLayers(in: screen.window), [], "\(view): no text-selection layer over the verses")
            }
        }
    }

    func test_highlightSheet_copyButton_inTheBar_sheetKeepsItsHeight() throws {
        // «Copiar versículo» sits in the long-press sheet's bar, not in its body: with and
        // without it the sheet is the same height, so nothing new can be cut off.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
            var heights: [CGFloat] = []
            for copy in [nil, VerseCopyText.make(text: "Texto de prueba.", reference: "Mateo 23:5", bible: "PRB")] {
                let root = Color.clear
                    .sheet(isPresented: .constant(true)) {
                        HighlightSheet(reference: "Mateo 23:5", current: nil, copyText: copy, onPick: { _ in }, onOpenCommentary: {})
                    }
                    .environment(themes)
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
                window.rootViewController = UIHostingController(rootView: root)
                window.isHidden = false
                defer { close(window) }
                spin(seconds: 2)
                try saveSnapshot(window, named: copy == nil ? "highlight-sheet-before" : "highlight-sheet-copy")
                let presented = try XCTUnwrap(window.rootViewController?.presentedViewController, "the sheet is up")
                heights.append(presented.view.convert(presented.view.bounds, to: window).height)
                // In the sheet's navigation bar, when there is a verse to copy.
                func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                let bars = all(presented.view).compactMap { $0 as? UINavigationBar }
                var labels: [String] = []
                for bar in bars {
                    labels += all(bar).compactMap(\.accessibilityLabel)
                    for item in bar.items ?? [] {
                        let buttons: [UIBarButtonItem] = (item.rightBarButtonItems ?? []) + item.trailingItemGroups.flatMap(\.barButtonItems)
                        labels += buttons.compactMap { $0.accessibilityLabel ?? $0.title }
                    }
                }
                XCTAssertFalse(bars.isEmpty, "the sheet has its navigation bar")
                XCTAssertEqual(labels.contains("Copiar versículo"), copy != nil, "copy button in the bar: \(labels)")
            }
            XCTAssertEqual(heights.first ?? 0, heights.last ?? 1, accuracy: 0.5, "the copy button adds no height")
        }
    }

    /// CPU time the main thread has used: what a tap costs, idle waits excluded.
    private static func mainThreadCPU() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }

    // MARK: Hosting

    private struct Hosted {
        let window: UIWindow
        let state: BookReaderState
        let session: StudySession
    }

    /// The spread alone. `tabRail`: the system tab rail's room at the right, as a safe-area
    /// inset. `toolRail`: the tool rail's room at the left, given as `BibleView` gives it.
    private func host(_ verses: [VerseRow], themes: ThemeManager, tabRail: Bool = true, toolRail: Bool = false, studyMode: Bool = false) throws -> Hosted {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let session = StudySession()
        session.book = 45
        session.chapter = 13
        session.verse = 1
        session.chapterVerses = verses
        let state = BookReaderState()
        let root = BookSpreadView(state: state, studyMode: studyMode) { _ in }
            .safeAreaInset(edge: .leading, spacing: 0) {
                if toolRail {
                    Color.clear.frame(width: BookToolRail.width)
                }
            }
            .background(themes.theme.background)
            .environment(session)
            .environment(themes)
            .environment(ChromeScrollController())
        let controller = UIHostingController(rootView: root)
        controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: tabRail ? Self.tabRail : 0)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
        window.rootViewController = controller
        window.isHidden = false
        return Hosted(window: window, state: state, session: session)
    }

    private struct HostedLoaded {
        let window: UIWindow
        let state: BookReaderState
        let session: StudySession
        let store: ModuleStore
    }

    /// The spread alone, its chapter loaded as the app loads one (`reloadChapter`), so the
    /// session knows the chapter it shows: `chapters` of `book`, put in the chapter cache under
    /// an empty stand-in module file. A turn over a chapter's edge loads the next from there.
    private func hostLoaded(
        _ chapters: [Int: [VerseRow]],
        book: Int,
        chapter: Int,
        themes: ThemeManager,
        studyMode: Bool = false
    ) throws -> HostedLoaded {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let modulePath = FileManager.default.temporaryDirectory.appendingPathComponent("Prueba-\(UUID().uuidString).bbli")
        XCTAssertTrue(FileManager.default.createFile(atPath: modulePath.path, contents: Data()))
        addTeardownBlock { try? FileManager.default.removeItem(at: modulePath) }
        let store = ModuleStore()
        for (number, verses) in chapters {
            store.chapterCache.store(verses, path: modulePath.path, book: book, chapter: number)
        }
        let session = StudySession()
        session.store = store
        session.activeBiblePath = modulePath.path
        session.book = book
        session.chapter = chapter
        session.verse = 1
        Task { await session.reloadChapter() }
        spin(seconds: 5) { session.lastPresentedChapterKey != nil }
        XCTAssertNotNil(session.lastPresentedChapterKey, "the chapter loaded")

        let state = BookReaderState()
        let root = BookSpreadView(state: state, studyMode: studyMode) { _ in }
            .safeAreaInset(edge: .leading, spacing: 0) { Color.clear.frame(width: BookToolRail.width) }
            .background(themes.theme.background)
            .environment(store)
            .environment(session)
            .environment(themes)
            .environment(ChromeScrollController())
        let controller = UIHostingController(rootView: root)
        controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: Self.tabRail)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
        window.rootViewController = controller
        window.isHidden = false
        return HostedLoaded(window: window, state: state, session: session, store: store)
    }

    private struct HostedScreen {
        let window: UIWindow
        let session: StudySession
        let store: ModuleStore
        let modulePath: URL
    }

    /// `BibleView` as on the inner display held open (a wide window), reading Mateo 23 from
    /// placeholder verses put in the chapter cache under an empty stand-in module file.
    private func hostBibleScreen(_ verses: [VerseRow], themes: ThemeManager) throws -> HostedScreen {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let modulePath = FileManager.default.temporaryDirectory.appendingPathComponent("Prueba-\(UUID().uuidString).bbli")
        XCTAssertTrue(FileManager.default.createFile(atPath: modulePath.path, contents: Data()))
        addTeardownBlock { try? FileManager.default.removeItem(at: modulePath) }
        let store = ModuleStore()
        store.chapterCache.store(verses, path: modulePath.path, book: 40, chapter: 23)
        let session = StudySession()
        session.store = store
        session.activeBiblePath = modulePath.path
        session.book = 40
        session.chapter = 23
        session.verse = 1
        let root = BibleView()
            .environment(\.espadaWideWindow, true)
            .environment(store)
            .environment(session)
            .environment(themes)
            .environment(ChromeScrollController())
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        return HostedScreen(window: window, session: session, store: store, modulePath: modulePath)
    }

    private func navigationControllers(in controller: UIViewController?) -> [UINavigationController] {
        guard let controller else { return [] }
        var found = controller.children.flatMap { navigationControllers(in: $0) }
        if let navigation = controller as? UINavigationController { found.insert(navigation, at: 0) }
        return found
    }

    /// The pages once measuring has settled (the window's insets arrive a pass later and
    /// may lay the chapter out again).
    private func settledPages(_ state: BookReaderState) throws -> BookPagination {
        spin(seconds: 5) { state.pagination != nil }
        spin(seconds: 0.6)
        return try XCTUnwrap(state.pagination, "the spread never laid out: the hidden measuring pass sent no heights")
    }

    /// Runs `body`, then puts every `espada.` setting back as it was: a turn over a chapter's
    /// edge saves the place and the recent verses, as in the app.
    private func keepingSettings(_ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let saved = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("espada.") }
        defer {
            let now = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("espada.") }
            for key in Set(now).union(saved.keys) {
                if let value = saved[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        try body()
    }

    private func close(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }

    private func spin(seconds: TimeInterval, until done: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    /// Runs `body` with the reader's text settings changed, then puts the user's back.
    private func withReadingSettings(
        _ theme: AppTheme,
        fontSize: Double,
        family: ReadingFontFamily,
        _ body: (ThemeManager) throws -> Void
    ) throws {
        let defaults = UserDefaults.standard
        let keys = ["espada.theme", "espada.bodyFontSize", "espada.readingFontFamily"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, saved) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        let themes = ThemeManager()
        themes.theme = theme
        themes.bodyFontSize = fontSize
        themes.readingFontFamily = family
        try body(themes)
    }

    /// The window drawn at one pixel per point, RGBA.
    private struct Pixels {
        let width: Int
        let height: Int
        let bytes: [UInt8]

        struct Changes {
            var count = 0
            var box: CGRect = .null
            var description: String { count == 0 ? "none" : "\(count) px in \(box)" }
        }

        /// The pixels that differ from `other` in a region, and the box around them.
        func changes(to other: Pixels, x: Range<Int>, y: Range<Int>) -> Changes {
            var found = Changes()
            for row in y {
                for column in x {
                    let i = (row * width + column) * 4
                    if bytes[i..<(i + 4)] != other.bytes[i..<(i + 4)] {
                        found.count += 1
                        found.box = found.box.union(CGRect(x: column, y: row, width: 1, height: 1))
                    }
                }
            }
            return found
        }
    }

    private func pixels(_ window: UIWindow) throws -> Pixels {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let picture = try XCTUnwrap(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: picture.width * picture.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: picture.width, height: picture.height, bitsPerComponent: 8,
                bytesPerRow: picture.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
            return true
        }
        XCTAssertTrue(drawn)
        return Pixels(width: picture.width, height: picture.height, bytes: bytes)
    }

    private func saveSnapshot(_ window: UIWindow, named name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["ESPADA_BOOK_SNAPSHOT_DIR"], !folder.isEmpty else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let url = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("\(name).png")
        try XCTUnwrap(image.pngData()).write(to: url)
    }

    /// True when nothing is drawn in this band of the window, full height: it is all one
    /// colour, the page's.
    private func bandIsBlank(_ window: UIWindow, x band: Range<CGFloat>) -> Bool {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard let picture = image.cgImage,
              let context = CGContext(
                  data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let data = context.data else { return false }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        let start = min(picture.width - 1, max(0, Int(band.lowerBound.rounded(.up))))
        let end = min(picture.width, max(start + 1, Int(band.upperBound.rounded(.down))))
        let reference = (0..<3).map { Int(pixels[start * 4 + $0]) }
        for y in 0..<picture.height {
            for x in start..<end {
                let i = y * context.bytesPerRow + x * 4
                for c in 0..<3 where abs(Int(pixels[i + c]) - reference[c]) > 12 {
                    return false
                }
            }
        }
        return true
    }

    // MARK: Placeholder text

    private static let words = [
        "palabra", "camino", "luz", "verdad", "pueblo", "tierra", "corazón", "siervo", "gracia",
        "paz", "fe", "promesa", "monte", "río", "ciudad", "casa", "pan", "agua", "voz", "mano",
        "día", "noche", "fuego", "nube", "puerta", "senda", "viento", "piedra", "campo", "árbol",
    ]

    /// Deterministic placeholder verses; verses 1 and 9 carry a section title.
    static func placeholderChapter(verses count: Int, words range: ClosedRange<Int>) -> [VerseRow] {
        var seed: UInt64 = 7
        return (1...count).map { verse in
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let length = range.lowerBound + Int(truncatingIfNeeded: seed >> 33) % (range.count)
            var row = placeholderVerse(verse, words: length, seed: seed)
            if verse == 1 || verse == 9 {
                row.headings = [VerseTitle(verse: verse, index: 0, kind: .lead, plain: "Título de prueba \(verse)")]
            }
            return row
        }
    }

    /// Placeholder verses marked as a red-letter Bible with Strong numbers is (`<red>`, and a
    /// `<num>` after most words), so every verse goes through the full markup path.
    static func taggedRedLetterChapter(verses count: Int) -> [VerseRow] {
        var seed: UInt64 = 11
        return (1...count).map { verse in
            var parts: [String] = []
            let length = 14 + verse % 23
            for index in 0..<length {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let word = words[Int(truncatingIfNeeded: seed >> 33) % words.count]
                parts.append(index % 4 == 3 ? word : "\(word) <num>G\(1000 + Int(truncatingIfNeeded: seed >> 40) % 4000)</num>")
            }
            let raw = "<red>" + parts.joined(separator: " ") + ".</red>"
            let plain = parts.map { $0.components(separatedBy: " <num>").first ?? $0 }.joined(separator: " ") + "."
            return VerseRow(verse: verse, raw: raw, tokens: [], plain: plain)
        }
    }

    static func placeholderVerse(_ verse: Int, words count: Int, seed: UInt64) -> VerseRow {
        var state = seed
        let text = (0..<max(1, count)).map { _ -> String in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return words[Int(truncatingIfNeeded: state >> 33) % words.count]
        }.joined(separator: " ")
        let sentence = text.prefix(1).uppercased() + text.dropFirst() + "."
        return VerseRow(verse: verse, raw: sentence, tokens: [], plain: sentence)
    }
}

/// The Bible tab as `RootView` shows it, without the other tabs.
private struct RootViewlessBible: View {
    var body: some View {
        TabView {
            BibleView()
                .tabItem { Label("Biblia", systemImage: "book") }
            Color.clear
                .tabItem { Label("Comentario", systemImage: "text.book.closed") }
        }
    }
}

/// A finger on the screen, for real: HID touch events put on the app's own event queue, so
/// they go through UIKit's hit-testing and gesture recognizers as a person's do (the way
/// WebKit's test runner touches its pages). Nil where the system's private calls are missing.
@MainActor
private final class SyntheticFinger {
    private typealias CreateHand = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, UInt32, UInt32, Double, Double, Double, Double, Double, UInt8, UInt8, UInt32) -> UnsafeMutableRawPointer?
    private typealias CreateFinger = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, Double, Double, Double, Double, Double, UInt8, UInt8, UInt32) -> UnsafeMutableRawPointer?
    private typealias Append = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UInt32) -> Void
    private typealias SetInteger = @convention(c) (UnsafeMutableRawPointer, UInt32, Int) -> Void
    private typealias SetFloat = @convention(c) (UnsafeMutableRawPointer, UInt32, Double) -> Void
    private typealias SetDigitizerInfo = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8, UInt8, UnsafeRawPointer?, Double, Float) -> Void
    private typealias ContextID = @convention(c) (AnyObject, Selector) -> UInt32

    // IOHIDEventTypes.h
    private static let handTransducer: UInt32 = 3
    private static let rangeMask: UInt32 = 1 << 0
    private static let touchMask: UInt32 = 1 << 1
    private static let positionMask: UInt32 = 1 << 2
    private static let identityMask: UInt32 = 1 << 5
    private static let attributeMask: UInt32 = 1 << 6
    private static let majorRadiusField: UInt32 = 0xB0014
    private static let minorRadiusField: UInt32 = 0xB0015
    private static let isDisplayIntegratedField: UInt32 = 0xB0019

    private let createHand: CreateHand
    private let createFinger: CreateFinger
    private let append: Append
    private let setInteger: SetInteger
    private let setFloat: SetFloat
    private let setDigitizerInfo: SetDigitizerInfo
    private let window: UIWindow
    private let contextID: UInt32

    init?(window: UIWindow) {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        let enqueue = NSSelectorFromString("_enqueueHIDEvent:")
        let context = NSSelectorFromString("_contextId")
        guard let createHand = dlsym(everywhere, "IOHIDEventCreateDigitizerEvent"),
              let createFinger = dlsym(everywhere, "IOHIDEventCreateDigitizerFingerEvent"),
              let append = dlsym(everywhere, "IOHIDEventAppendEvent"),
              let setInteger = dlsym(everywhere, "IOHIDEventSetIntegerValue"),
              let setFloat = dlsym(everywhere, "IOHIDEventSetFloatValue"),
              let setDigitizerInfo = dlsym(everywhere, "BKSHIDEventSetDigitizerInfo"),
              UIApplication.shared.responds(to: enqueue),
              window.responds(to: context) else { return nil }
        self.createHand = unsafeBitCast(createHand, to: CreateHand.self)
        self.createFinger = unsafeBitCast(createFinger, to: CreateFinger.self)
        self.append = unsafeBitCast(append, to: Append.self)
        self.setInteger = unsafeBitCast(setInteger, to: SetInteger.self)
        self.setFloat = unsafeBitCast(setFloat, to: SetFloat.self)
        self.setDigitizerInfo = unsafeBitCast(setDigitizerInfo, to: SetDigitizerInfo.self)
        self.window = window
        contextID = unsafeBitCast(window.method(for: context), to: ContextID.self)(window, context)
        guard contextID != 0 else { return nil }
    }

    /// Down at `start`, moved by `offset` in a dozen steps over a fifth of a second, lifted.
    func swipe(from start: CGPoint, by offset: CGVector, steps: Int = 12) {
        send(.down, at: start)
        Self.wait(0.05)
        for step in 1...steps {
            let done = CGFloat(step) / CGFloat(steps)
            send(.moved, at: CGPoint(x: start.x + offset.dx * done, y: start.y + offset.dy * done))
            Self.wait(0.016)
        }
        send(.up, at: CGPoint(x: start.x + offset.dx, y: start.y + offset.dy))
        Self.wait(0.05)
    }

    func tap(at point: CGPoint) {
        send(.down, at: point)
        Self.wait(0.06)
        send(.up, at: point)
        Self.wait(0.05)
    }

    private enum Phase { case down, moved, up }

    private func send(_ phase: Phase, at point: CGPoint) {
        let time = mach_absolute_time()
        let touching: UInt8 = phase == .up ? 0 : 1
        let mask = phase == .moved ? Self.positionMask | Self.attributeMask : Self.touchMask | Self.identityMask
        let onScreen = window.convert(point, to: window.screen.coordinateSpace)
        guard let hand = createHand(kCFAllocatorDefault, time, Self.handTransducer, 0, 0, mask, 0, 0, 0, 0, 0, 0, 0, touching, 0) else { return }
        let event = Unmanaged<AnyObject>.fromOpaque(hand).takeRetainedValue()
        setInteger(hand, Self.isDisplayIntegratedField, 1)
        if let finger = createFinger(kCFAllocatorDefault, time, 2, 2, mask, Double(onScreen.x.rounded()), Double(onScreen.y.rounded()), 0, 0, 0, touching, touching, 0) {
            let radius: Double = touching == 1 ? 5 : 0
            setFloat(finger, Self.majorRadiusField, radius)
            setFloat(finger, Self.minorRadiusField, radius)
            append(hand, finger, 0)
            Unmanaged<AnyObject>.fromOpaque(finger).release()
        }
        setDigitizerInfo(hand, contextID, 0, 0, nil, 0, 0)
        _ = UIApplication.shared.perform(NSSelectorFromString("_enqueueHIDEvent:"), with: event)
        withExtendedLifetime(event) {}
    }

    private static func wait(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }
}
