import GRDB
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
            // Moved by a single point, the rail changes 9,516 pixels. Its Liquid Glass redraws a
            // few of its own whenever the screen changes: 21 in plain circles, 233 in Cristal's
            // one tall capsule (simulator).
            let railChanges = before.changes(to: after, x: 0..<rail, y: 0..<height)
            XCTAssertLessThan(railChanges.count, 1_000, "the tool rail stays put: \(railChanges.description)")
            XCTAssertGreaterThan(before.changes(to: after, x: rail..<width, y: 0..<textTop).count, 0,
                                 "the banner shows, above the text")
        }
    }

    func test_wordTap_setsOnlyItsOwnVerseAgain_inTheBookAndTheList() throws {
        // An action cannot be compared, so the hold action, given to every verse, had the whole
        // page set again for one word: 15 ms of each tap.
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                defer { RedLetterText.onSet = nil }
                for book in [true, false] {
                    UserDefaults.standard.set(book, forKey: BookLayoutPolicy.enabledKey)
                    let screen = try hostBibleScreen(Self.placeholderChapter(verses: 12, words: 8...14), themes: themes)
                    defer { close(screen.window) }
                    spin(seconds: 2.5)
                    screen.session.selectVerse(2)
                    spin(seconds: 1.2)
                    let words = screen.session.selectedVerseTokens.filter(\.isTappableWord)
                    XCTAssertGreaterThan(words.count, 3, "verse 2 is not open")

                    var set: [Int] = []
                    RedLetterText.onSet = { if let verse = $0 { set.append(verse) } }
                    screen.session.tapWord(words[1], verseNumber: 2)
                    spin(seconds: 1.2)
                    RedLetterText.onSet = nil
                    XCTAssertTrue(screen.session.isStudied(words[1]), "the word was not taken")
                    XCTAssertEqual(Set(set).subtracting([2]).sorted(), [], "\(book ? "book" : "list"): set again for a word of verse 2")
                }
            }
        }
    }

    func test_bibleScreen_bookView_staysPut_whenAPanelRaisesTheKeyboard() throws {
        // The search of the Bible list raises it, in a panel over the book: the pages and the
        // tools slid up behind the panel.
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
            screen.window.makeKey()
            let before = try pixels(screen.window)
            // The simulator's own keyboard, raised by a field that is not the book's.
            final class Shown { var frame = CGRect.zero }
            let shown = Shown()
            let watch = NotificationCenter.default.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { note in
                shown.frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
            }
            defer { NotificationCenter.default.removeObserver(watch) }
            let field = UITextField(frame: CGRect(x: 100, y: 20, width: 1, height: 1))
            screen.window.addSubview(field)
            XCTAssertTrue(field.becomeFirstResponder())
            spin(seconds: 4) { shown.frame.height > 0 }
            defer { field.resignFirstResponder() }
            guard shown.frame.height > 150 else { throw XCTSkip("the simulator shows no keyboard: \(shown.frame)") }
            spin(seconds: 1)
            let after = try pixels(screen.window)
            try saveSnapshot(screen.window, named: "bible-book-view-keyboard")
            let moved = before.changes(to: after, x: 0..<before.width, y: 0..<before.height)
            print("KEYBOARD \(shown.frame) moved \(moved.count) \(moved.description)")
            XCTAssertLessThan(moved.count, 400, "nothing moves: \(moved.description)")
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
            XCTAssertFalse(tokens.isEmpty, "verse 1 is open for study, its words ready to tap")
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
    private static func accessibilityNodes(in window: UIView) -> [NSObject] {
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

    func test_studyTap_onAVerseRunningOverThePages_movesNothing() throws {
        // Kevin 2026-12-05: in the book a verse tapped for study jumped away from the finger.
        // It was set again word by word, with other lines and another height, so the chapter was
        // cut into other pages. Now it is the same text with taps laid over it (`StudyWords`):
        // not a page break moves.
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
                XCTAssertFalse(hosted.session.selectedVerseTokens.isEmpty, "verse \(verse) opens for study, its words ready to tap")
                spin(seconds: 1.5) { hosted.state.pagination != before }
                XCTAssertEqual(hosted.state.pagination, before, "verse \(verse): not a line of the chapter moved")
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
            XCTAssertEqual(hosted.state.pagination, before, "not a line of the chapter moved")
            XCTAssertEqual(hosted.state.spread, 1, "the book stays where the lines were tapped")
            XCTAssertTrue(hosted.state.pagination?.verses(inSpread: 1).contains(carried) ?? false, "and they are still on it")
            try saveSnapshot(hosted.window, named: "study-tap-carried-over")
        }
    }

    func test_openVerse_aTapOpensTheWord_aHoldTheVersesSheet() throws {
        // The words of the verse open for study are buttons over its text. Holding one went to
        // the lexicon as a tap does, so the verse just selected was the one that couldn't be
        // highlighted or copied by holding it.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        final class Held { var verses: [Int] = [] }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                let text = "Palabra camino montaña luz."
                let row = VerseRow(verse: 1, raw: text, tokens: [], plain: text)
                let store = ModuleStore()
                let session = StudySession()
                session.store = store
                session.book = 40
                session.chapter = 23
                session.chapterVerses = [row]
                session.verse = 2
                let held = Held()
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: 420, height: 400)
                window.rootViewController = UIHostingController(rootView: VerseBlockView(row: row, studyMode: true) { held.verses.append($0.id) }
                    .frame(width: 300)
                    .environment(store)
                    .environment(session)
                    .environment(themes))
                window.makeKeyAndVisible()
                defer { close(window) }
                guard let finger = SyntheticFinger(window: window) else { throw XCTSkip("no touch synthesis on this system") }
                @MainActor func word() -> NSObject? { Self.accessibilityNodes(in: window).first { $0.accessibilityLabel == "montaña" } }
                spin(seconds: 1.5)
                XCTAssertNil(word(), "at rest the verse is one text")
                // The simulator can stall on a process's first touch, down and up then arriving
                // together: this hold is also what warms it up.
                for _ in 0..<3 where held.verses.isEmpty {
                    finger.hold(at: CGPoint(x: 210, y: 200), seconds: 0.8)
                    spin(seconds: 2) { !held.verses.isEmpty }
                }
                XCTAssertEqual(held.verses, [1], "at rest a hold opens its highlight sheet, and selects it")
                XCTAssertFalse(session.selectedVerseTokens.isEmpty, "the verse is open, its words ready")
                held.verses = []
                spin(seconds: 5) { word() != nil }
                let button = try XCTUnwrap(word(), "each word is there by its name")
                XCTAssertTrue(button.accessibilityTraits.contains(.button), "and is a button to VoiceOver")
                let frame = window.convert(button.accessibilityFrame, from: window.screen.coordinateSpace)
                let middle = CGPoint(x: frame.midX, y: frame.midY)

                finger.hold(at: middle, seconds: 0.8)
                spin(seconds: 2) { !held.verses.isEmpty }
                XCTAssertEqual(held.verses, [1], "a hold opens the verse's highlight sheet")
                XCTAssertNil(session.selectedWord, "and not the word")

                finger.tap(at: middle)
                spin(seconds: 2) { session.selectedWord != nil }
                XCTAssertEqual(session.selectedWord, "montaña", "a tap opens the word")
                XCTAssertEqual(held.verses, [1])

                session.clearSelection()
                XCTAssertTrue(button.accessibilityActivate(), "VoiceOver opens it too")
                spin(seconds: 2) { session.selectedWord != nil }
                XCTAssertEqual(session.selectedWord, "montaña")
            }
        }
    }

    func test_tapOnANumber_opensTheWordItStandsFor_notTheFirstWithTheSame() {
        // A verse repeats its numbers (the article's above all): each tap showed the first word
        // that had it, «luz» here.
        keepingSettings {
            // (The session does not keep the store.)
            let session = StudySession(), store = ModuleStore()
            defer { withExtendedLifetime(store) {} }
            session.store = store
            session.book = 40
            session.chapter = 23
            session.chapterVerses = ModuleStore.verseRows([(verse: 1, scripture: "Luz <num>G3588</num> <num>G5457</num> del camino <num>G3588</num> <num>G3598</num>, y <num>G2532</num> montaña <num>G3735</num>.")])
            session.selectVerse(1)
            let numbers = session.selectedVerseTokens.filter { $0.kind == .strong }
            XCTAssertEqual(numbers.map(\.text), ["G3588", "G5457", "G3588", "G3598", "G2532", "G3735"])
            for (number, word) in zip(numbers, ["luz", "luz", "camino", "camino", "y", "montaña"]) {
                session.clearSelection()
                session.tapStrong(number.text, verseNumber: 1, token: number)
                XCTAssertEqual(session.selectedWord?.lowercased(), word, number.text)
                XCTAssertTrue(session.isStudied(number), "and is the one marked")
            }
        }
    }

    func test_tapOnANumberPrintedForAnother_opensTheOneMeant() {
        // «Pan» has the number of «luchar» in Génesis 31:54 of the interlinear, and «su madre dijo» twice that
        // of «decir». The text stays as it is printed; the entry is the right one, from the word and from the number.
        keepingSettings {
            let session = StudySession(), store = ModuleStore()
            defer { withExtendedLifetime(store) {} }
            session.store = store
            session.book = 1
            session.chapter = 31
            session.chapterVerses = ModuleStore.verseRows([
                (verse: 54, scripture: "<heb>לֶחֶם</heb>1 <num>H3901</num>:NCcSMN <blu>pan;</blu> <heb>אִמּ</heb>2 <num>H559</num>:NCcSFS <blu>madre</blu> <heb>אָמַר</heb>3 <num>H559</num>:VqAsSM3 <blu>dijo</blu> <heb>לֹא</heb>4 <num>H1</num>:XN <blu>•</blu>"),
            ])
            session.selectVerse(54)
            let words = session.selectedVerseTokens.filter { $0.kind == .word }, numbers = session.selectedVerseTokens.filter { $0.kind == .strong }
            XCTAssertEqual(numbers.map(\.text), ["H3901", "H559", "H559", "H1"], "as printed")
            XCTAssertEqual(words.map(\.strongCodes), [["H3899"], ["H517"], ["H559"]])

            session.tapWord(words[1], verseNumber: 54)
            XCTAssertEqual(session.strongCode, "H517")
            XCTAssertNil(session.wordLink, "a word shows no number")
            session.tapStrong(numbers[0].text, verseNumber: 54, token: numbers[0])
            XCTAssertEqual(session.strongCode, "H3899")
            XCTAssertEqual(session.selectedWord?.lowercased(), "pan")
            XCTAssertTrue(session.isStudied(numbers[0]))
            XCTAssertEqual(session.wordLink?.sentence, "El número impreso aquí, H3901, es de otra palabra.")
            XCTAssertEqual(session.lexiconStudyContext.relatedSpanish.map { $0.lowercased() }, ["pan"])
            session.tapStrong(numbers[2].text, verseNumber: 54, token: numbers[2])
            XCTAssertEqual(session.strongCode, "H559")
            XCTAssertNil(session.wordLink)
            session.tapStrong(numbers[3].text, verseNumber: 54, token: numbers[3])
            XCTAssertEqual(session.strongCode, "H3808")
            XCTAssertNil(session.selectedWord)
            XCTAssertEqual(session.wordLink?.sentence, "El número impreso aquí, H1, es de otra palabra.", "without Spanish too")
            session.tapStrong("H3901")
            XCTAssertEqual(session.strongCode, "H3901", "from elsewhere it is itself")
        }
    }

    func test_tapOnANumberWithoutSpanish_namesNoNeighbour() {
        // The interlinear prints «•» where Spanish leaves a Hebrew word out (H853). A tap on its
        // number showed the word before it, or the last one tapped.
        keepingSettings {
            let session = StudySession(), store = ModuleStore()
            defer { withExtendedLifetime(store) {} }
            session.store = store
            session.book = 1
            session.chapter = 1
            let hebrew = "<heb>\u{5D0}\u{5D1}\u{5D2}</heb>"
            session.chapterVerses = ModuleStore.verseRows([(verse: 1, scripture: "\(hebrew)1 <num>H430</num>:NPDSMN <blu>Luz</blu> \(hebrew)2 <span style=\"color:#804DB3;\"><sup> CC</sup></span> <blu>y</blu> \(hebrew)3 <num>H853</num>:PA <blu>•</blu> \(hebrew)4 <num>H776</num>:NCcSFPH <blu>monte.</blu>")])
            session.selectVerse(1)
            let numbers = session.selectedVerseTokens.filter { $0.kind == .strong }
            XCTAssertEqual(numbers.map(\.text), ["H430", "H853", "H776"])
            session.tapStrong(numbers[0].text, verseNumber: 1, token: numbers[0])
            XCTAssertEqual(session.selectedWord?.lowercased(), "luz")
            session.tapStrong(numbers[1].text, verseNumber: 1, token: numbers[1])
            XCTAssertNil(session.selectedWord, "neither the word before it nor the last one tapped")
            XCTAssertTrue(session.isStudied(numbers[1]), "and it is the one marked")

            // The dictionary's own words for it are no word «en el versículo».
            session.selectedWord = "sin palabra propia"
            XCTAssertFalse(session.lexiconStudyContext.relatedSpanish.contains("sin palabra propia"))
            session.selectedWord = "monte"
            XCTAssertTrue(session.lexiconStudyContext.relatedSpanish.contains("monte"), "a word of the verse is")
        }
    }

    func test_tapOnANumberWithoutSpanish_staysUnnamed_onceTheInterlinearHasBeenAsked() throws {
        // The interlinear is asked by the code alone, and answers with every place that has it in
        // the verse: a moment after the tap, the word of another one came up.
        try keepingSettings {
            let store = ModuleStore()
            let module = store.modulesDirectory.appendingPathComponent("Prueba interlineal \(UUID().uuidString).bbli")
            defer { try? FileManager.default.removeItem(at: module) }
            let silent = "\u{5D0}\u{5D1}\u{5D2}", named = "\u{5D3}\u{5D4}\u{5D5}"
            let cell = "<heb>\(named)</heb>1 <num>H430</num>:NPDSMN <blu>Luz</blu> <heb>\(silent)</heb>2 <num>H853</num>:PA <blu>•</blu> "
                + "<heb>\(named)</heb>3 <num>H853</num>:PA <blu>monte</blu> <heb>\(silent)</heb>4 <num>H776</num>:NCcSFPH <blu>camino.</blu>"
            try DatabaseQueue(path: module.path).write { db in
                try db.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Version INT, Strong INT)")
                try db.execute(sql: "INSERT INTO Details VALUES ('Interlineal de prueba', 'PRB+', 1, 1)")
                try db.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
                try db.execute(sql: "INSERT INTO Bible VALUES (1, 1, 1, ?)", arguments: [cell])
            }
            var found = false
            Task {
                await store.rescan()
                found = true
            }
            spin(seconds: 10) { found }
            let session = StudySession()
            session.store = store
            session.book = 1
            session.chapter = 1
            session.activeBiblePath = module.path
            session.chapterVerses = ModuleStore.verseRows([(verse: 1, scripture: cell)])
            session.selectVerse(1)
            let numbers = session.selectedVerseTokens.filter { $0.text == "H853" }
            XCTAssertEqual(numbers.map { $0.gloss?.lowercased() }, [nil, "monte"])
            for (number, word, original) in [(numbers[0], nil, silent), (numbers[1], "monte", named), (numbers[0], nil, silent)] as [(VerseToken, String?, String)] {
                session.tapStrong(number.text, verseNumber: 1, token: number)
                XCTAssertTrue(session.isResolvingStrongs)
                spin(seconds: 8) { !session.isResolvingStrongs && !session.isLoadingLexicon }
                let what = "over «\(word ?? "•")»"
                XCTAssertEqual(session.selectedWord?.lowercased(), word, what)
                XCTAssertEqual(session.strongHits.map { $0.spanish.lowercased() }, [word ?? ""], what)
                XCTAssertEqual(session.strongHits.map(\.greek), [original], "\(what): the word written there")
                XCTAssertEqual(session.lexiconStudyContext.spanishWord?.lowercased(), word, "\(what): on the card")
                XCTAssertTrue(session.isStudied(number), what)
            }
        }
    }

    /// A verse with a section title, open for study: its words, the title's first.
    private static let titledCell = "<p align=\"center\"><b>Viviendo cerca del monte</b></p> Ahora, pues, ninguna sombra<sup>a</sup> hay para los que andan por aquí; luz."
    private static let titledWords = ["Viviendo", "cerca", "del", "monte", "Ahora", "pues", "ninguna", "sombra", "hay", "para", "los", "que", "andan", "por", "aquí", "luz"]

    /// Taps the middle of each of `titledWords` with a finger and checks that it opens that word.
    private func tapEveryTitledWord(in window: UIWindow, session: StudySession, finger: SyntheticFinger, blank: CGPoint) {
        @MainActor func buttons() -> [(word: String, frame: CGRect)] {
            Self.accessibilityNodes(in: window).compactMap { node in
                guard node.accessibilityTraits.contains(.button), let label = node.accessibilityLabel, Self.titledWords.contains(label) else { return nil }
                return (label, window.convert(node.accessibilityFrame, from: window.screen.coordinateSpace))
            }
        }
        spin(seconds: 5) { buttons().count == Self.titledWords.count }
        let found = buttons()
        XCTAssertEqual(found.map(\.word), Self.titledWords, "each word is there to tap, once, in reading order")
        // The simulator can stall on a process's first touch: this one, on nothing, warms it up.
        finger.tap(at: blank)
        spin(seconds: 0.5)
        for (word, frame) in found {
            session.clearSelection()
            finger.tap(at: CGPoint(x: frame.midX, y: frame.midY))
            spin(seconds: 2) { session.selectedWord != nil }
            XCTAssertEqual(session.selectedWord, word, "a tap in the middle of «\(word)», \(frame)")
        }
        for (i, a) in found.enumerated() {
            for b in found[(i + 1)...] {
                XCTAssertTrue(a.frame.insetBy(dx: 0.5, dy: 0.5).intersection(b.frame).isEmpty, "«\(a.word)» and «\(b.word)» share no ground: \(a.frame) \(b.frame)")
            }
        }
    }

    func test_openVerse_everyWordOpensItself_itsTitlesToo() throws {
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                let row = try XCTUnwrap(ModuleStore.verseRows([(verse: 1, scripture: Self.titledCell)]).first)
                XCTAssertEqual(row.headings.map(\.plain), ["Viviendo cerca del monte"])
                let store = ModuleStore()
                let session = StudySession()
                session.store = store
                session.book = 40
                session.chapter = 23
                session.chapterVerses = [row]
                session.verse = 2
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: 420, height: 500)
                window.rootViewController = UIHostingController(rootView: VerseBlockView(row: row, studyMode: true) { _ in }
                    .frame(width: 330)
                    .environment(store)
                    .environment(session)
                    .environment(themes))
                window.makeKeyAndVisible()
                defer { close(window) }
                guard let finger = SyntheticFinger(window: window) else { throw XCTSkip("no touch synthesis on this system") }
                spin(seconds: 1)
                session.selectVerse(1)
                tapEveryTitledWord(in: window, session: session, finger: finger, blank: CGPoint(x: 5, y: 5))
            }
        }
    }

    func test_openVerse_inTheBook_everyWordOpensItself_itsTitlesToo() throws {
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                let rest = Self.placeholderChapter(verses: 12, words: 18...40).map { (verse: $0.verse + 1, scripture: $0.raw) }
                let verses = ModuleStore.verseRows([(verse: 1, scripture: Self.titledCell)] + rest)
                UserDefaults.standard.set(true, forKey: BookLayoutPolicy.enabledKey)
                let hosted = try hostBibleScreen(verses, themes: themes)
                defer { close(hosted.window) }
                hosted.window.makeKey()
                XCTAssertNotNil(settledFooter(in: hosted.window), "the book is on screen")
                guard let finger = SyntheticFinger(window: hosted.window) else { throw XCTSkip("no touch synthesis on this system") }
                hosted.session.selectVerse(1)
                spin(seconds: 0.5)
                // The foot of the page: a tap in the margin turns it.
                tapEveryTitledWord(in: hosted.window, session: hosted.session, finger: finger, blank: CGPoint(x: 300, y: 655))
                try saveSnapshot(hosted.window, named: "titled-verse-open")
            }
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
        spin(seconds: 10) { !selectionLayers(in: control).isEmpty }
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

    func test_bookPicker_showsAWholeTestament_andMarksOnlyTheBookBeingRead() throws {
        // Its last row was cut in half, so Judas and Apocalipsis were out of sight; and the other
        // Testament came up with its first book marked as if it were being read.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let window = UIWindow(windowScene: scene)
        let screenRight = scene.windows.map(\.safeAreaInsets.right).max() ?? 0
        let panel = EspadaAdaptive.duoPopoverIdeal
        window.frame = CGRect(x: 0, y: 0, width: panel.width + screenRight, height: panel.height)
        window.rootViewController = UIHostingController(rootView: PassagePickerView(selectedBook: 42, selectedChapter: 1) { _, _ in }
            .environment(\.espadaWideWindow, true)
            .environment(\.horizontalSizeClass, .compact)
            .environment(ThemeManager()))
        window.makeKeyAndVisible()
        defer { close(window) }
        let names = Set(BibleBooks.all.map(\.name))
        @MainActor func books() -> [NSObject] {
            Self.accessibilityNodes(in: window).filter { $0.accessibilityLabel.map(names.contains) == true }
        }
        @MainActor func button(_ label: String) -> NSObject? {
            Self.accessibilityNodes(in: window).first { $0.accessibilityLabel == label }
        }
        spin(seconds: 5) { !books().isEmpty }
        // As much room under the bar as the panel has: a plain window has its own margin over it.
        @MainActor func bars(_ view: UIView) -> [UINavigationBar] { (view as? UINavigationBar).map { [$0] } ?? view.subviews.flatMap(bars) }
        let bar = try XCTUnwrap(bars(window).first)
        let underBar = bar.convert(bar.bounds, to: window).maxY
        window.frame.size.height = underBar + panel.height - EspadaAdaptive.panelBar
        spin(seconds: 0.6)
        for (testament, count, marked) in [("Nuevo Testamento", 27, ["Lucas"]), ("Antiguo Testamento", 39, []), ("Nuevo Testamento", 27, ["Lucas"])] {
            XCTAssertTrue(try XCTUnwrap(button(testament), testament).accessibilityActivate())
            spin(seconds: 1.2)
            let shown = books()
            XCTAssertEqual(Set(shown.compactMap(\.accessibilityLabel)).count, count, "\(testament): every book")
            let cut = shown.filter { !window.bounds.contains(window.convert($0.accessibilityFrame, from: window.screen.coordinateSpace)) }
            XCTAssertEqual(cut.compactMap(\.accessibilityLabel), [], "\(testament): none cut or out of sight")
            XCTAssertEqual(shown.filter { $0.accessibilityTraits.contains(.selected) }.compactMap(\.accessibilityLabel), marked, "\(testament): marked as being read")
            try saveSnapshot(window, named: "books-\(count)")
        }
    }

    func test_bookSearch_findsABookOfEitherTestament_asItIsTyped_andLeavesWithItsKeyboard() throws {
        // «sal» typed while reading Lucas left the panel empty, «exodo» found nothing, and the
        // keyboard stayed up over the chapters of the book chosen.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 466, height: 678)
        var gone: [Int] = []
        window.rootViewController = UIHostingController(rootView: PassagePickerView(selectedBook: 42, selectedChapter: 1) { gone = [$0, $1] }
            .environment(\.horizontalSizeClass, .compact)
            .environment(ThemeManager()))
        window.makeKeyAndVisible()
        defer { close(window) }
        func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
        let names = Set(BibleBooks.all.map(\.name))
        @MainActor func books() -> Set<String> {
            Set(Self.accessibilityNodes(in: window).compactMap(\.accessibilityLabel).filter(names.contains))
        }
        spin(seconds: 5) { books().count == 27 }
        let field = try XCTUnwrap(all(window).compactMap { $0 as? UITextField }.first)
        XCTAssertTrue(field.becomeFirstResponder())
        for (typed, found, testament) in [
            ("sal", ["Salmos"], "Antiguo Testamento"), ("exodo", ["Éxodo"], "Antiguo Testamento"), ("1juan", ["1 Juan"], "Nuevo Testamento"),
            ("Gén", ["Génesis"], "Antiguo Testamento"), ("ts", ["1 Tesalonicenses", "2 Tesalonicenses"], "Nuevo Testamento"),
            ("jn", ["Juan", "1 Juan", "2 Juan", "3 Juan"], "Nuevo Testamento"), ("roma", ["Romanos"], "Nuevo Testamento"),
        ] as [(String, Set<String>, String)] {
            field.selectAll(nil)
            field.insertText(typed)
            spin(seconds: 3) { books() == found }
            XCTAssertEqual(books(), found, "«\(typed)»")
            XCTAssertTrue(try XCTUnwrap(button(testament, in: window)).accessibilityTraits.contains(.selected), "«\(typed)»: the panel says where it is")
        }
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertTrue(try XCTUnwrap(button("Romanos", in: window)).accessibilityActivate())
        spin(seconds: 4) { !numbers("Capítulo", in: window).isEmpty || button("1", in: window) != nil }
        spin(seconds: 0.8)
        XCTAssertFalse(field.isFirstResponder, "the keyboard went with the books")
        try saveSnapshot(window, named: "books-chosen")
        XCTAssertEqual(gone, [], "no chapter chosen yet")
    }

    func test_booksPanel_saysWhenNoBookIsFound_andGoesStraightToABookOfOneChapter() throws {
        // It was left blank. And in the system's own colours the message was there and could not be
        // seen: those are made for glass, and the keyboard had turned the panel to paper.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelGreen, fontSize: 18, family: .inter) { themes in
                UserDefaults.standard.set(false, forKey: BookLayoutPolicy.enabledKey)
                let verses = Self.placeholderChapter(verses: 25, words: 8...14)
                let posture = Posture(wide: false)
                posture.sideways = false
                let screen = try hostBibleScreen(verses, themes: themes, posture: posture, size: CGSize(width: 466, height: 678))
                defer { close(screen.window) }
                let window = screen.window, session = screen.session
                screen.store.chapterCache.store(verses, path: screen.modulePath.path, book: 65, chapter: 1)
                window.makeKeyAndVisible()
                spin(seconds: 6) { button("Elegir libro: Mateo", in: window) != nil }
                spin(seconds: 1)
                XCTAssertTrue(try XCTUnwrap(button("Elegir libro: Mateo", in: window)).accessibilityActivate())
                spin(seconds: 4) { button("Marcos", in: window) != nil }
                spin(seconds: 0.8)
                func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                let panel = try XCTUnwrap(window.rootViewController?.presentedViewController)
                let field = try XCTUnwrap(all(panel.view).compactMap { $0 as? UITextField }.first)
                XCTAssertTrue(field.becomeFirstResponder())
                field.insertText("zzz")
                @MainActor func message() -> NSObject? { Self.accessibilityNodes(in: window).first { $0.accessibilityLabel == "Sin coincidencias" } }
                spin(seconds: 3) { message() != nil }
                spin(seconds: 0.8)
                try saveSnapshot(window, named: "books-none-found")
                let words = frame(of: try XCTUnwrap(message(), "nothing found, and it says so"), in: window)
                let picture = try pixels(window)
                var darkest = 255
                for y in Int(words.minY)..<Int(words.maxY) {
                    for x in Int(words.minX)..<Int(words.maxX) { darkest = min(darkest, Int(picture.bytes[(y * picture.width + x) * 4 + 1])) }
                }
                XCTAssertLessThan(darkest, 90, "and it can be read")

                field.selectAll(nil)
                field.insertText("juda")
                spin(seconds: 3) { button("Judas", in: window) != nil }
                XCTAssertNil(message())
                XCTAssertTrue(try XCTUnwrap(button("Judas", in: window)).accessibilityActivate())
                spin(seconds: 4) { window.rootViewController?.presentedViewController == nil && button("Elegir libro: Judas", in: window) != nil }
                XCTAssertNil(window.rootViewController?.presentedViewController, "a page with a lone «1» chooses nothing")
                XCTAssertEqual([session.book, session.chapter, session.verse], [65, 1, 1])
            }
        }
    }

    func test_passageButton_onTheDuoClosed_givesEachPartAFingersWidth_andStaysOverItsPanels() throws {
        // The chapter stands between the other two, with no bar beside it: 39 pt. And the books'
        // sheet cut the bar with the button in half.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 18, family: .inter) { themes in
                UserDefaults.standard.set(false, forKey: BookLayoutPolicy.enabledKey)
                let posture = Posture(wide: false)
                posture.sideways = false
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 80, words: 8...14), themes: themes, posture: posture, size: CGSize(width: 466, height: 678))
                defer { close(screen.window) }
                let window = screen.window
                spin(seconds: 6) { button("Elegir libro: Mateo", in: window) != nil }
                spin(seconds: 1)
                @MainActor func area(_ label: String) throws -> CGRect { frame(of: try XCTUnwrap(button(label, in: window), label), in: window) }
                let book = try area("Elegir libro: Mateo"), chapter = try area("Elegir capítulo: 23"), verse = try area("Elegir versículo: 1")
                let recents = try area("Versículos recientes")
                XCTAssertGreaterThanOrEqual(chapter.width, 43.9)
                XCTAssertGreaterThanOrEqual(chapter.minX - book.minX, 43.9, "the book, up to where the chapter begins")
                XCTAssertGreaterThanOrEqual(min(verse.maxX, recents.minX) - chapter.maxX, 43.9, "the verse, from where the chapter ends")
                for part in [book, chapter, verse] { XCTAssertGreaterThanOrEqual(part.height, 43.9) }

                let finger = try XCTUnwrap(SyntheticFinger(window: window))
                finger.tap(at: CGPoint(x: window.bounds.midX, y: 4)) // (Warms up the first touch.)
                spin(seconds: 0.6)
                for (x, title) in [(chapter.minX + 1.5, "Capítulo"), (chapter.maxX - 1.5, "Capítulo"), (chapter.maxX + 1.5, "Versículo"), (chapter.minX - 1.5, "Libro")] {
                    finger.tap(at: CGPoint(x: x, y: chapter.midY))
                    spin(seconds: 4) { button("Cerrar", in: window) != nil }
                    spin(seconds: 1)
                    if title == "Libro" {
                        XCTAssertNotNil(button("Marcos", in: window), "\(x), beside the chapter's: \(title)")
                    } else {
                        XCTAssertFalse(numbers(title, in: window).isEmpty, "\(x), of \(chapter): \(title)")
                    }
                    let panel = try XCTUnwrap(window.rootViewController?.presentedViewController?.view)
                    XCTAssertGreaterThan(panel.convert(panel.bounds, to: window).minY, chapter.maxY, "\(title): under the button that opened it")
                    XCTAssertTrue(try XCTUnwrap(button("Cerrar", in: window)).accessibilityActivate())
                    spin(seconds: 4) { window.rootViewController?.presentedViewController == nil }
                    spin(seconds: 0.4)
                }
            }
        }
    }

    // MARK: The passage button, and the reader's place

    /// The buttons of a panel of numbers over the screen («Capítulo 5», «Versículo 12»).
    private func numbers(_ title: String, in window: UIWindow) -> [(number: Int, node: NSObject)] {
        Self.accessibilityNodes(in: window).compactMap { node in
            guard node.accessibilityTraits.contains(.button), let label = node.accessibilityLabel, label.hasPrefix("\(title) "),
                  let number = Int(label.dropFirst(title.count + 1)) else { return nil }
            return (number, node)
        }
    }

    private func button(_ label: String, in window: UIWindow) -> NSObject? {
        Self.accessibilityNodes(in: window).first { $0.accessibilityLabel == label && $0.accessibilityTraits.contains(.button) }
    }

    private func frame(of node: NSObject, in window: UIWindow) -> CGRect {
        window.convert(node.accessibilityFrame, from: window.screen.coordinateSpace)
    }

    /// The verses on screen, whole or in part, between the bars.
    private func versesOnScreen(_ window: UIWindow) -> [Int] {
        Self.accessibilityNodes(in: window).compactMap { node -> (Int, CGRect)? in
            guard let label = node.accessibilityLabel, let dot = label.firstIndex(of: "."), let verse = Int(label[..<dot]) else { return nil }
            return (verse, frame(of: node, in: window))
        }
        .filter { $0.1.maxY > window.safeAreaInsets.top + 110 && $0.1.minY < window.bounds.height && $0.1.midX > 0 && $0.1.midX < window.bounds.width }
        .map(\.0).sorted()
    }

    /// Opens a part of the passage button and gives the numbers it offers.
    private func open(_ part: String, offering title: String, in window: UIWindow) throws -> [(number: Int, node: NSObject)] {
        XCTAssertTrue(try XCTUnwrap(button(part, in: window), part).accessibilityActivate())
        spin(seconds: 4) { !numbers(title, in: window).isEmpty }
        spin(seconds: 0.8)
        return numbers(title, in: window)
    }

    private func choose(_ number: Int, of offered: [(number: Int, node: NSObject)], in window: UIWindow) throws {
        XCTAssertTrue(try XCTUnwrap(offered.first { $0.number == number }, "\(number)").node.accessibilityActivate())
        spin(seconds: 4) { window.rootViewController?.presentedViewController == nil }
        XCTAssertNil(window.rootViewController?.presentedViewController, "\(number) chosen: the panel closes")
    }

    func test_passageButton_itsVerseAndItsChapter_openTheirOwnNumbers() throws {
        // Another chapter of the same book went back through all the books, and a verse of the
        // chapter on screen could not be chosen at all (Kevin, 2026-12-22).
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                for book in [true, false] {
                    let what = book ? "book" : "list"
                    UserDefaults.standard.set(book, forKey: BookLayoutPolicy.enabledKey)
                    let verses = Self.placeholderChapter(verses: 40, words: 8...30)
                    let screen = try hostBibleScreen(verses, themes: themes)
                    defer { close(screen.window) }
                    let window = screen.window, session = screen.session
                    spin(seconds: 6) { versesOnScreen(window).contains(1) }
                    spin(seconds: 1.5)
                    XCTAssertFalse(versesOnScreen(window).contains(35), "\(what): not on screen yet")

                    let offered = try open("Elegir versículo: 1", offering: "Versículo", in: window)
                    XCTAssertEqual(offered.map(\.number), Array(1...40), "\(what): the verses of this chapter")
                    XCTAssertEqual(offered.filter { $0.node.accessibilityTraits.contains(.selected) }.map(\.number), [1], what)
                    try saveSnapshot(window, named: "passage-verses-\(what)")
                    // Nothing left to load the chapter from: it must stay as it is.
                    screen.store.chapterCache.removeAll()
                    try choose(35, of: offered, in: window)
                    spin(seconds: 3) { versesOnScreen(window).contains(35) }
                    XCTAssertEqual(session.verse, 35, what)
                    XCTAssertTrue(versesOnScreen(window).contains(35), "\(what): its page, or its place in the list")
                    XCTAssertEqual(session.selectionSource, .verseChange, "\(what): a place in this chapter, not a journey to it")
                    XCTAssertEqual(session.chapterVerses.count, 40, "\(what): the chapter was not loaded again")

                    screen.store.chapterCache.store(verses, path: screen.modulePath.path, book: 40, chapter: 5)
                    let chapters = try open("Elegir capítulo: 23", offering: "Capítulo", in: window)
                    XCTAssertEqual(chapters.map(\.number), Array(1...28), "\(what): the chapters of this book")
                    XCTAssertEqual(chapters.filter { $0.node.accessibilityTraits.contains(.selected) }.map(\.number), [23], what)
                    try saveSnapshot(window, named: "passage-chapters-\(what)")
                    try choose(5, of: chapters, in: window)
                    spin(seconds: 3) { button("Elegir capítulo: 5", in: window) != nil && versesOnScreen(window).contains(1) }
                    XCTAssertEqual([session.book, session.chapter, session.verse], [40, 5, 1], what)
                    XCTAssertTrue(versesOnScreen(window).contains(1), "\(what): from its beginning")

                    XCTAssertTrue(try XCTUnwrap(button("Elegir libro: Mateo", in: window), what).accessibilityActivate())
                    spin(seconds: 4) { button("Antiguo Testamento", in: window) != nil }
                    XCTAssertNotNil(button("Antiguo Testamento", in: window), "\(what): the book opens the books")
                }
            }
        }
    }

    func test_passageButton_theNumberAlreadyMarked_takesThePageBackToIt() throws {
        // The natural way back to the beginning. Nothing of the place changes, so nothing moved.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                for book in [true, false] {
                    let what = book ? "book" : "list"
                    UserDefaults.standard.set(book, forKey: BookLayoutPolicy.enabledKey)
                    let screen = try hostBibleScreen(Self.placeholderChapter(verses: 60, words: 8...30), themes: themes)
                    defer { close(screen.window) }
                    let window = screen.window, session = screen.session
                    spin(seconds: 6) { versesOnScreen(window).contains(1) }
                    spin(seconds: 1.5)
                    let finger = try XCTUnwrap(SyntheticFinger(window: window))
                    @MainActor func readOn() throws {
                        if book {
                            for _ in 1...2 {
                                XCTAssertTrue(try XCTUnwrap(button("Página siguiente", in: window)).accessibilityActivate())
                                spin(seconds: 1.2)
                            }
                        } else {
                            for _ in 1...3 {
                                finger.swipe(from: CGPoint(x: 200, y: 560), by: CGVector(dx: 0, dy: -420))
                                spin(seconds: 0.4)
                            }
                            spin(seconds: 1)
                        }
                        XCTAssertFalse(versesOnScreen(window).contains(1), "\(what): read on, \(versesOnScreen(window))")
                    }
                    @MainActor func back(_ how: String) {
                        spin(seconds: 3) { versesOnScreen(window).contains(1) }
                        XCTAssertTrue(versesOnScreen(window).contains(1), "\(what), \(how): back at it, \(versesOnScreen(window))")
                        spin(seconds: 0.6)
                    }
                    try readOn()
                    try choose(1, of: open("Elegir versículo: 1", offering: "Versículo", in: window), in: window)
                    back("its verse")
                    try readOn()
                    try choose(23, of: open("Elegir capítulo: 23", offering: "Capítulo", in: window), in: window)
                    back("its chapter")
                    try readOn()
                    session.openRecentVerse(try XCTUnwrap(session.recentVerses.first))
                    back("the first of the recent verses")
                    // A finger on the text of the marked verse is no such request.
                    let asked = session.placeAsked
                    session.selectVerse(session.verse)
                    XCTAssertEqual(session.placeAsked, asked, what)
                }
            }
        }
    }

    func test_list_goesToAVerse_howeverFar_evenWhileAFlickIsUnderWay() throws {
        // It glided there over lines not laid out yet: one time in four it stayed where it was, and
        // back at the beginning it left a gap over the title as tall as the bars (or hid it).
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(false, forKey: BookLayoutPolicy.enabledKey)
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 60, words: 8...30), themes: themes)
                defer { close(screen.window) }
                let window = screen.window, session = screen.session
                spin(seconds: 6) { versesOnScreen(window).contains(1) }
                spin(seconds: 0.8)
                let finger = try XCTUnwrap(SyntheticFinger(window: window))
                func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                let list = try XCTUnwrap(all(window).compactMap { $0 as? UIScrollView }.max { $0.contentSize.height < $1.contentSize.height })
                @MainActor func go(to verse: Int, _ how: String) {
                    session.goTo(book: 40, chapter: 23, verse: verse)
                    spin(seconds: 0.8)
                    if verse == 1 {
                        XCTAssertEqual(list.contentOffset.y, -list.adjustedContentInset.top, accuracy: 1, "\(how): the chapter from its beginning, no gap over it")
                    } else {
                        XCTAssertTrue(versesOnScreen(window).contains(verse), "\(how): verse \(verse), and it shows \(versesOnScreen(window))")
                    }
                }
                for round in 1...3 {
                    go(to: 45, "\(round), down")
                    go(to: 20, "\(round), up")
                    go(to: 1, "\(round), back to the beginning")
                    for _ in 1...2 {
                        finger.swipe(from: CGPoint(x: 200, y: 560), by: CGVector(dx: 0, dy: -420))
                        spin(seconds: 0.25)
                    }
                    spin(seconds: 0.15 * Double(round - 1))
                    XCTAssertTrue(list.isDecelerating, "\(round): a flick under way")
                    go(to: 1, "\(round), after a flick")
                    // From near it glides.
                    list.setContentOffset(CGPoint(x: 0, y: list.contentOffset.y + CGFloat(60 * round)), animated: false)
                    spin(seconds: 0.3)
                    go(to: 1, "\(round), from \(60 * round) pt down")
                }
            }
        }
    }

    func test_list_anotherChapterAsLong_standsAtTheVerseAsked() throws {
        // As many verses, the same one asked for and nothing to read from the module: the list had
        // no reason to move, and stood at the chapter's beginning.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(false, forKey: BookLayoutPolicy.enabledKey)
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 60, words: 8...30), themes: themes, verse: 30, chaptersInFile: [23, 5])
                defer { close(screen.window) }
                let window = screen.window
                spin(seconds: 6) { versesOnScreen(window).contains(30) }
                spin(seconds: 0.8)
                for chapter in [5, 23, 5] {
                    screen.session.goTo(book: 40, chapter: chapter, verse: 30)
                    spin(seconds: 6) { button("Elegir capítulo: \(chapter)", in: window) != nil && versesOnScreen(window).contains(30) }
                    spin(seconds: 0.8)
                    XCTAssertEqual(screen.session.chapter, chapter)
                    XCTAssertTrue(versesOnScreen(window).contains(30), "chapter \(chapter), and it shows \(versesOnScreen(window))")
                }
            }
        }
    }

    func test_list_glidesToAVerseOnScreen_alsoInAChapterJustTurnedTo() throws {
        // To one that is not on screen it goes at once. A verse tapped is always on screen.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(false, forKey: BookLayoutPolicy.enabledKey)
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 60, words: 8...30), themes: themes, chaptersInFile: [23, 24])
                defer { close(screen.window) }
                let window = screen.window, session = screen.session
                spin(seconds: 6) { versesOnScreen(window).contains(1) }
                spin(seconds: 0.8)
                func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                for chapter in [23, 24, 23, 24] {
                    if session.chapter != chapter {
                        if chapter > session.chapter { session.nextChapter() } else { session.previousChapter() }
                        spin(seconds: 6) { button("Elegir capítulo: \(chapter)", in: window) != nil && versesOnScreen(window).contains(1) }
                        spin(seconds: 0.25) // As soon as a finger could.
                    }
                    let list = try XCTUnwrap(all(window).compactMap { $0 as? UIScrollView }.max { $0.contentSize.height < $1.contentSize.height })
                    let last = try XCTUnwrap(versesOnScreen(window).last)
                    var places = [list.contentOffset.y]
                    session.selectVerse(last)
                    let end = Date().addingTimeInterval(0.7)
                    while Date() < end {
                        spin(seconds: 0.012)
                        places.append(list.contentOffset.y)
                    }
                    let first = try XCTUnwrap(places.first), arrived = try XCTUnwrap(places.last)
                    XCTAssertGreaterThan(arrived, first + 40, "\(chapter): verse \(last), at the bottom of the screen, came up")
                    let between = Set(places.filter { $0 > first + 3 && $0 < arrived - 3 }.map { Int($0) })
                    XCTAssertGreaterThan(between.count, 2, "\(chapter): it glided there, \(places.map { Int($0) })")
                }
            }
        }
    }

    func test_panels_keepTheirBar_whileTheyScroll() throws {
        // iOS 27 takes the bar away from what scrolls down: «Cerrar» went with it, and the first
        // numbers were cut off under the panel's handle.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let screenRight = scene.windows.map(\.safeAreaInsets.right).max() ?? 0
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 18, family: .inter) { themes in
                UserDefaults.standard.set(false, forKey: BookLayoutPolicy.enabledKey)
                let posture = Posture(wide: false)
                posture.sideways = false
                let screen = try hostBibleScreen(
                    Self.placeholderChapter(verses: 120, words: 4...9), themes: themes, posture: posture,
                    size: CGSize(width: 382 + screenRight, height: 678))
                defer { close(screen.window) }
                let window = screen.window
                spin(seconds: 6) { !versesOnScreen(window).isEmpty }
                spin(seconds: 0.8)
                let finger = try XCTUnwrap(SyntheticFinger(window: window))
                for (part, held) in [("Elegir versículo: 1", "Versículo 1"), ("Temas", "Inter")] {
                    XCTAssertTrue(try XCTUnwrap(button(part, in: window), part).accessibilityActivate())
                    spin(seconds: 4) { button("Cerrar", in: window) != nil }
                    spin(seconds: 0.9)
                    let bar = frame(of: try XCTUnwrap(button("Cerrar", in: window), part), in: window)
                    let before = try XCTUnwrap(Self.accessibilityNodes(in: window).first { $0.accessibilityLabel == held }, held)
                    let stood = frame(of: before, in: window)
                    finger.swipe(from: CGPoint(x: 180, y: 600), by: CGVector(dx: 0, dy: -260))
                    spin(seconds: 1.2)
                    let now = Self.accessibilityNodes(in: window).first { $0.accessibilityLabel == held }.map { frame(of: $0, in: window) }
                    XCTAssertLessThan(now?.minY ?? 0, stood.minY - 40, "\(part): it scrolled")
                    let close = try XCTUnwrap(button("Cerrar", in: window), "\(part): its bar is still there")
                    XCTAssertEqual(frame(of: close, in: window).minY, bar.minY, accuracy: 1, "\(part): where it was")
                    try saveSnapshot(window, named: "panel-bar-\(held)")
                    XCTAssertTrue(close.accessibilityActivate())
                    spin(seconds: 4) { window.rootViewController?.presentedViewController == nil }
                    spin(seconds: 0.4)
                }
            }
        }
    }

    func test_everyTool_opensRightAfterAPanelWentAway_itsOwnOrAnothers() throws {
        // Asked for while the last one was still going away, a popover was lost: «Escuchar» first
        // (2026-12-23), and all of these were asked for in the same way.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 18, family: .inter) { themes in
                // (Where these two come as a plain sheet, they were never lost.)
                let narrow = ["Elegir libro: Mateo", "Elegir versículo: 1", "Versículos recientes", "Temas"]
                for (wide, tools) in [(false, narrow), (true, narrow + ["Referencias cruzadas", "Biblia: "])] {
                    let what = wide ? "beside its button" : "as a sheet"
                    UserDefaults.standard.set(wide, forKey: BookLayoutPolicy.enabledKey)
                    let posture = Posture(wide: wide)
                    posture.sideways = wide
                    let screen = try hostBibleScreen(
                        Self.placeholderChapter(verses: 40, words: 6...12), themes: themes, posture: posture,
                        size: wide ? Self.innerDisplayOpen : CGSize(width: 466, height: 678))
                    defer { close(screen.window) }
                    let window = screen.window
                    window.traitOverrides.horizontalSizeClass = wide ? .regular : .compact
                    window.makeKeyAndVisible()
                    spin(seconds: 6) { button("Versículos recientes", in: window) != nil }
                    spin(seconds: 1)
                    var panel: UIViewController? { window.rootViewController?.presentedViewController }
                    var isOpen: Bool { panel.map { !$0.isBeingDismissed } ?? false }
                    @MainActor func ask(_ tool: String) throws {
                        let found = Self.accessibilityNodes(in: window).first {
                            $0.accessibilityTraits.contains(.button) && ($0.accessibilityLabel == tool || tool.hasSuffix(" ") && $0.accessibilityLabel?.hasPrefix(tool) == true)
                        }
                        XCTAssertTrue(try XCTUnwrap(found, "\(tool), \(what)").accessibilityActivate())
                    }
                    for tool in tools {
                        // (From the second one on, while the panel of the tool before is still going away.)
                        try ask(tool)
                        spin(seconds: 4) { isOpen && button("Cerrar", in: window) != nil }
                        XCTAssertTrue(isOpen, "\(tool), \(what): it opens")
                        spin(seconds: 0.6)
                        XCTAssertTrue(try XCTUnwrap(button("Cerrar", in: window), "\(tool), \(what)").accessibilityActivate())
                        spin(seconds: 0.2)
                        try ask(tool)
                        spin(seconds: 1.1)
                        spin(seconds: 1.5) { isOpen }
                        XCTAssertTrue(isOpen, "\(tool), \(what): and again, asked for while it was going away")
                        if let again = button("Cerrar", in: window) { XCTAssertTrue(again.accessibilityActivate()) }
                        spin(seconds: 0.2)
                    }
                    spin(seconds: 3) { panel == nil }
                }
            }
        }
    }

    /// Every other panel of the app, each with more in it than fits a small window.
    private func panels(_ session: StudySession, _ store: ModuleStore) throws -> [(name: String, view: AnyView)] {
        let verses = Self.placeholderChapter(verses: 60, words: 8...14)
        let bible = FileManager.default.temporaryDirectory.appendingPathComponent("Prueba-\(UUID().uuidString).bbli")
        addTeardownBlock { try? FileManager.default.removeItem(at: bible) }
        XCTAssertTrue(FileManager.default.createFile(atPath: bible.path, contents: Data()))
        store.chapterCache.store(verses, path: bible.path, book: 40, chapter: 23)
        session.activeCrossReferencePath = try addReferences("<p>" + String(repeating: "Palabra de prueba con su referencia, Mt 5:3. ", count: 60) + "</p>", to: store)
        session.store = store
        session.activeBiblePath = bible.path
        session.book = 40
        session.chapter = 23
        session.verse = 1
        session.recentVerses = (1...12).map { RecentVerse(book: 40, chapter: $0, verse: 5) }
        session.concordanceVerses = (1...150).map { StrongIndex.Occurrence(book: 40, chapter: 1, verse: $0) } + (1...4).map { StrongIndex.Occurrence(book: 42, chapter: 1, verse: $0) }
        session.concordanceTotal = session.concordanceVerses.count
        let versions = (0..<30).map { i in
            ModuleInfo(path: "/prueba/\(i).bbli", filename: "\(i).bbli", title: "Biblia de prueba número \(i)", abbreviation: "BP\(i)", kind: .bible, encrypted: false, hasStrongs: false, version: 1)
        }
        let topics = DictionaryTopicIndex(topics: (0..<120).map { DictionaryTopic(rowid: Int64($0 + 1), topic: "Tema \(1000 + $0)") })
        return [
            ("a held verse", AnyView(HighlightSheet(reference: "Mateo 23:5", current: .yellow, copyText: "x", onPick: { _ in }, onOpenCommentary: {}))),
            ("Referencias", AnyView(CrossReferenceSheet())),
            ("Recientes", AnyView(RecentVersesListSheet(onSelect: { _ in }, onDismiss: {}))),
            ("a number's verses", AnyView(ConcordanceSheet(code: "G25"))),
            ("the versions", AnyView(ModuleVersionPickerSheet(title: "Versión bíblica", kind: .bible, modules: versions, selectedPath: nil, availability: [:], onSelect: { _ in }, onClear: {}, onDismiss: {}))),
            ("a passage", AnyView(StudyPeekSheet(peek: StudyPeek(link: .verse(book: 40, chapter: 23, verse: 1, verseEnd: 40))))),
            ("the topics", AnyView(TopicIndexSheet(query: .constant(""), onSubmit: {}, onClose: {}) {
                TopicIndexList(index: topics, focus: nil, word: nil, openPos: nil, onOpen: { _ in }) { row, _ in Text(row.topic).frame(minHeight: 44) }
            })),
        ]
    }

    func test_everyPanel_keepsItsBar_whileItScrolls_withASolidTitleUnderIt() throws {
        // iOS 27 takes the bar away from what scrolls (see above). And a list's title stays under
        // the bar while its rows pass: over the paler band iOS has there, and beside it, they showed.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        try keepingSettings {
            try withReadingSettings(.warmPaper, fontSize: 18, family: .inter) { themes in
                let session = StudySession(), store = ModuleStore()
                let paper = try paper(of: themes)
                for (name, panel) in try panels(session, store) {
                    let window = UIWindow(windowScene: scene)
                    window.frame = CGRect(x: 0, y: 0, width: 466, height: name == "a held verse" ? 260 : 420)
                    window.rootViewController = UIHostingController(rootView: Color.clear.sheet(isPresented: .constant(true)) { panel }
                        .environment(store).environment(session).environment(themes).environment(ChromeScrollController())
                        .environment(\.horizontalSizeClass, .compact))
                    window.isHidden = false
                    defer { close(window) }
                    spin(seconds: 6) { button("Cerrar", in: window) != nil }
                    spin(seconds: 1.5)
                    func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                    let up = try XCTUnwrap(window.rootViewController?.presentedViewController?.view, name)
                    let bar = frame(of: try XCTUnwrap(button("Cerrar", in: window), name), in: window)
                    let scroll = try XCTUnwrap(all(up).compactMap { $0 as? UIScrollView }.max { $0.contentSize.height < $1.contentSize.height }, name)
                    let began = scroll.contentOffset.y
                    let finger = try XCTUnwrap(SyntheticFinger(window: window))
                    finger.swipe(from: CGPoint(x: 180, y: window.bounds.height * 0.75), by: CGVector(dx: 0, dy: -170))
                    spin(seconds: 1.5)
                    try saveSnapshot(window, named: "bar-\(name)")
                    XCTAssertGreaterThan(scroll.contentOffset.y, began + 20, "\(name): it scrolled")
                    let close = try XCTUnwrap(button("Cerrar", in: window), "\(name): its bar is still there")
                    XCTAssertEqual(frame(of: close, in: window).minY, bar.minY, accuracy: 1, "\(name): where it was")

                    guard let title = ["a number's verses": "150", "the topics": "Índice · 120 temas"][name] else { continue }
                    // The one up now: the highest of them, just under the bar.
                    let words = try XCTUnwrap(Self.accessibilityNodes(in: window).filter { $0.accessibilityLabel?.hasSuffix(title) == true }
                        .map { frame(of: $0, in: window) }.filter { $0.minY > bar.maxY }.min { $0.minY < $1.minY }, name)
                    let picture = try pixels(window)
                    let whole = up.convert(up.bounds, to: window)
                    // The page beside its rows is no other colour, or the title stands out as a band.
                    let beside = (Int(window.bounds.maxY - 10) * picture.width + Int(whole.maxX - 40)) * 4
                    for (own, expected) in zip(picture.bytes[beside..<(beside + 3)].map(Int.init), paper) {
                        XCTAssertEqual(own, expected, accuracy: 2, "\(name): the page")
                    }
                    // (Over and under its letters.)
                    for y in [words.midY - 11, words.midY + 11] {
                        for x in stride(from: whole.minX + 12, to: whole.maxX - 12, by: 6) {
                            let at = (Int(y) * picture.width + Int(x)) * 4
                            for (own, expected) in zip(picture.bytes[at..<(at + 3)].map(Int.init), paper) {
                                XCTAssertEqual(own, expected, accuracy: 3, "\(name): its title's row at \(Int(x)), \(Int(y))")
                            }
                        }
                    }
                }
            }
        }
    }

    func test_passageButton_inTheRail_takesTapsAsFarToTheSidesAsTheOtherTools() throws {
        // A tap beside «23» landed on the rail and did nothing.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(true, forKey: BookLayoutPolicy.enabledKey)
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 40, words: 8...30), themes: themes)
                defer { close(screen.window) }
                let window = screen.window
                spin(seconds: 6) { button("Elegir capítulo: 23", in: window) != nil }
                spin(seconds: 1.2)
                let parts = try ["Elegir libro: Mateo", "Elegir capítulo: 23", "Elegir versículo: 1", "Versículos recientes"]
                    .map { frame(of: try XCTUnwrap(button($0, in: window), $0), in: window) }
                for part in parts {
                    XCTAssertEqual(part.minX, parts[3].minX, accuracy: 1, "as the tool under them: \(parts)")
                    XCTAssertEqual(part.maxX, parts[3].maxX, accuracy: 1, "as the tool under them: \(parts)")
                }
                for (one, next) in zip(parts, parts.dropFirst()) { XCTAssertLessThanOrEqual(one.maxY, next.minY + 0.01, "and none over the next: \(parts)") }
                XCTAssertEqual(parts[0].maxY, parts[1].minY, accuracy: 0.6)
                XCTAssertEqual(parts[1].maxY, parts[2].minY, accuracy: 0.6)
                let finger = try XCTUnwrap(SyntheticFinger(window: window))
                finger.tap(at: CGPoint(x: window.bounds.midX - 40, y: 4)) // (Warms up the first touch.)
                spin(seconds: 0.6)
                finger.tap(at: CGPoint(x: parts[1].maxX - 6, y: parts[1].midY))
                spin(seconds: 4) { !numbers("Capítulo", in: window).isEmpty }
                XCTAssertEqual(numbers("Capítulo", in: window).count, 28, "a finger beside «23»")
            }
        }
    }

    func test_passageButton_inABookOfOneChapter_offersItsVerses() throws {
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(true, forKey: BookLayoutPolicy.enabledKey)
                let verses = Self.placeholderChapter(verses: 25, words: 8...14)
                let screen = try hostBibleScreen(verses, themes: themes)
                defer { close(screen.window) }
                screen.store.chapterCache.store(verses, path: screen.modulePath.path, book: 65, chapter: 1)
                spin(seconds: 2)
                screen.session.goTo(book: 65, chapter: 1)
                spin(seconds: 6) { button("Elegir libro: Judas", in: screen.window) != nil }
                spin(seconds: 1)
                let offered = try open("Elegir capítulo: 1", offering: "Versículo", in: screen.window)
                XCTAssertEqual(offered.map(\.number), Array(1...25))
                XCTAssertTrue(numbers("Capítulo", in: screen.window).isEmpty, "a panel with the one chapter in it chooses nothing")
            }
        }
    }

    func test_passageButton_onANarrowScreen_isWhole() throws {
        // «Sal | 119 | v1…» on the Duo closed.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        // The test simulator's screen (the Duo closed) keeps its right inset clear in every window:
        // each of these ends at the screen's right edge.
        let screenRight = scene.windows.map(\.safeAreaInsets.right).max() ?? 0
        let screenWidth = scene.screen.bounds.width
        func natural(_ label: String, _ size: CGFloat) -> CGFloat {
            (label as NSString).size(withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)]).width
        }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 18, family: .inter) { themes in
                // The narrowest iPhone, the Duo closed, an iPhone Pro and a Pro Max; and the Duo
                // with very large text. (The width, the least of a part, the size of its letters.)
                let screens: [(CGFloat, CGFloat, CGFloat, UIContentSizeCategory)] = [
                    (375, 32, 13, .large), (382, 32, 15, .large), (402, 38, 15, .large), (440, 44, 15, .large),
                    (382, 32, 15, .accessibilityExtraLarge),
                ]
                for (width, atLeast, letters, textSize) in screens {
                    let screen = try hostBibleScreen(Self.placeholderChapter(verses: 176, words: 4...8), themes: themes, posture: Posture(wide: false),
                                                     size: CGSize(width: width + screenRight, height: 678))
                    defer { close(screen.window) }
                    let window = screen.window
                    window.frame.origin.x = screenWidth - window.frame.width
                    window.traitOverrides.preferredContentSizeCategory = textSize
                    screen.store.chapterCache.store(screen.session.chapterVerses.isEmpty ? Self.placeholderChapter(verses: 176, words: 4...8) : screen.session.chapterVerses,
                                                    path: screen.modulePath.path, book: 19, chapter: 119)
                    spin(seconds: 1.5)
                    screen.session.goTo(book: 19, chapter: 119, verse: 150)
                    spin(seconds: 6) { button("Elegir versículo: 150", in: window) != nil }
                    spin(seconds: 1)
                    try saveSnapshot(window, named: "passage-bar-\(Int(width))\(textSize == .large ? "" : "-large-text")")
                    let parts = try [("Elegir libro: Salmos", "Sal"), ("Elegir capítulo: 119", "119"), ("Elegir versículo: 150", "v150")]
                        .map { (label: $0.1, frame: frame(of: try XCTUnwrap(button($0.0, in: window), "\(width): \($0.0)"), in: window)) }
                    for part in parts {
                        XCTAssertGreaterThanOrEqual(part.frame.width, natural(part.label, letters) + 8, "\(width): «\(part.label)» whole")
                        XCTAssertGreaterThanOrEqual(part.frame.width, atLeast, "\(width): «\(part.label)»")
                    }
                    // Where each tool takes taps: 4 pt past its circle.
                    let recents = frame(of: try XCTUnwrap(button("Versículos recientes", in: window)), in: window)
                    XCTAssertGreaterThanOrEqual(recents.minX, parts[2].frame.maxX - 2.5, "\(width): clear of the next tool")
                    let last = frame(of: try XCTUnwrap(button("Capítulo siguiente", in: window)), in: window)
                    XCTAssertLessThanOrEqual(last.maxX, width - 11, "\(width): the last tool is inside the screen's margin")
                    XCTAssertEqual(last.width, 46, accuracy: 1, "\(width): and as big as ever")
                }
            }
        }
    }

    func test_passagePanels_letTheScreenThrough_andAreSolidWithMoreContrast() throws {
        // Glass (Kevin, 2026-12-22): nothing of ours may be painted behind it. And solid for a
        // reader who asks the phone for more contrast.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelGreen, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(true, forKey: BookLayoutPolicy.enabledKey)
                for part in ["Elegir libro: Mateo", "Elegir capítulo: 23", "Elegir versículo: 1"] {
                    for solid in [false, true] {
                        let what = "\(part), \(solid ? "more contrast" : "as usual")"
                        let screen = try hostBibleScreen(Self.placeholderChapter(verses: 40, words: 8...30), themes: themes)
                        defer { close(screen.window) }
                        let window = screen.window
                        if solid { window.traitOverrides.accessibilityContrast = .high }
                        spin(seconds: 6) { button(part, in: window) != nil }
                        spin(seconds: 1.2)
                        XCTAssertTrue(try XCTUnwrap(button(part, in: window), what).accessibilityActivate())
                        spin(seconds: 4) { button("Cerrar", in: window) != nil }
                        spin(seconds: 1.2)
                        try saveSnapshot(window, named: "glass-\(part.contains("libro") ? "libro" : part.contains("cap") ? "capitulo" : "versiculo")-\(solid)")
                        if solid {
                            try assertPaper(over: window, themes, what)
                        } else {
                            try assertGlass(over: window, themes, what)
                        }
                    }
                }
            }
        }
    }

    /// What the panel up now shows at the empty end of its bar with red behind it and with blue,
    /// and the theme's page.
    private func colours(ofThePanelOver window: UIWindow, _ themes: ThemeManager) throws -> (red: [Int], blue: [Int], page: [Int]) {
        let close = frame(of: try XCTUnwrap(button("Cerrar", in: window)), in: window)
        let root = try XCTUnwrap(window.rootViewController), panel = try XCTUnwrap(root.presentedViewController?.view)
        // Over the last column of what it offers: the test simulator makes a sheet of a popover, and
        // that is wider than what a popover holds.
        let whole = panel.convert(panel.bounds, to: window)
        let right = try XCTUnwrap(Self.accessibilityNodes(in: window).filter { $0.accessibilityTraits.contains(.button) }
            .map { frame(of: $0, in: window) }.filter { $0.minY > close.maxY && whole.contains($0) }.map(\.maxX).max())
        XCTAssertGreaterThan(right, close.maxX + 100)
        let behind = UIView(frame: root.view.bounds)
        root.view.addSubview(behind)
        defer { behind.removeFromSuperview() }
        @MainActor func drawn(over colour: UIColor) throws -> [Int] {
            behind.backgroundColor = colour
            spin(seconds: 0.6)
            let picture = try pixels(window)
            let at = (Int(close.midY) * picture.width + Int(right) - 8) * 4
            return picture.bytes[at..<(at + 3)].map(Int.init)
        }
        return (try drawn(over: .red), try drawn(over: .blue), try paper(of: themes))
    }

    /// The theme's page, as a picture has it.
    private func paper(of themes: ThemeManager) throws -> [Int] {
        let paper = UIColor(themes.theme.background).cgColor.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil)
        return try XCTUnwrap(paper?.components).prefix(3).map { Int(($0 * 255).rounded()) }
    }

    /// Glass: what is behind the panel changes what it shows. (White, or any other paint, is not
    /// the page's colour either.)
    private func assertGlass(over window: UIWindow, _ themes: ThemeManager, _ what: String, line: UInt = #line) throws {
        let seen = try colours(ofThePanelOver: window, themes)
        let change = zip(seen.red, seen.blue).map { abs($0 - $1) }.max() ?? 0
        XCTAssertGreaterThan(change, 12, "\(what): glass, \(seen)", line: line)
    }

    private func assertPaper(over window: UIWindow, _ themes: ThemeManager, _ what: String, line: UInt = #line) throws {
        let seen = try colours(ofThePanelOver: window, themes)
        for drawn in [seen.red, seen.blue] {
            for (own, expected) in zip(drawn, seen.page) { XCTAssertEqual(own, expected, accuracy: 3, "\(what): the page's own colour, \(seen)", line: line) }
        }
    }

    func test_numbers_withMoreContrast_haveAClearEdge() throws {
        // A hairline around them showed less than the rim of the glass it stood in for (1.1:1).
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        func light(_ colour: ArraySlice<UInt8>) -> Double {
            zip(colour, [0.2126, 0.7152, 0.0722]).reduce(0) { sum, part in
                let c = Double(part.0) / 255
                return sum + part.1 * (c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4))
            }
        }
        try keepingSettings {
            for theme in [AppTheme.pastelGreen, .warmPaper, .trueDark] {
                try withReadingSettings(theme, fontSize: 18, family: .inter) { themes in
                    let window = UIWindow(windowScene: scene)
                    window.frame = CGRect(x: 0, y: 0, width: 466, height: 420)
                    window.rootViewController = UIHostingController(rootView: NumberPanel(title: "Versículo", numbers: Array(1...20), current: 1) { _ in }
                        .environment(themes).environment(\.horizontalSizeClass, .compact))
                    window.traitOverrides.accessibilityContrast = .high
                    window.isHidden = false
                    defer { close(window) }
                    spin(seconds: 4) { numbers("Versículo", in: window).count == 20 }
                    spin(seconds: 0.8)
                    let circle = frame(of: try XCTUnwrap(numbers("Versículo", in: window).first { $0.number == 8 }).node, in: window)
                    let picture = try pixels(window)
                    @MainActor func at(_ y: CGFloat) -> Double {
                        let i = (Int(y) * picture.width + Int(circle.midX)) * 4
                        return light(picture.bytes[i..<(i + 3)])
                    }
                    let panel = at(circle.midY - 23 - 4)
                    let edge = (-3...3).map { at(circle.midY - 23 + CGFloat($0)) }.max { abs($0 - panel) < abs($1 - panel) } ?? panel
                    try saveSnapshot(window, named: "contrast-\(theme.rawValue)")
                    XCTAssertGreaterThan((max(edge, panel) + 0.05) / (min(edge, panel) + 0.05), 3, "\(theme.rawValue)")
                }
            }
        }
    }

    func test_booksPanel_asTallAsTheScreen_isTheThemesPaper() throws {
        // On its side the phone has no room for the books' sheet, and there iOS puts plain white,
        // or black, in place of its glass: over cream or green it looked like another app's.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.warmPaper, fontSize: 18, family: .inter) { themes in
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 40, words: 8...30), themes: themes, posture: Posture(wide: false),
                                                 size: CGSize(width: 762, height: 460))
                defer { close(screen.window) }
                let window = screen.window
                spin(seconds: 6) { button("Elegir libro: Mateo", in: window) != nil }
                spin(seconds: 1)
                XCTAssertTrue(try XCTUnwrap(button("Elegir libro: Mateo", in: window)).accessibilityActivate())
                spin(seconds: 4) { button("Cerrar", in: window) != nil }
                spin(seconds: 1.2)
                try saveSnapshot(window, named: "books-on-its-side")
                try assertPaper(over: window, themes, "as tall as the screen")
            }
        }
    }

    func test_versesPanel_onAPhone_opensTallEnoughForAllOfThem() throws {
        // It is laid out once as wide as the window before it is a sheet. With more numbers to a
        // row there it asked for fewer rows, and kept that height: 31 verses opened two rows short.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 18, family: .inter) { themes in
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 31, words: 8...30), themes: themes, posture: Posture(wide: false),
                                                 size: CGSize(width: 466, height: 678))
                defer { close(screen.window) }
                let window = screen.window
                spin(seconds: 6) { button("Elegir versículo: 1", in: window) != nil }
                spin(seconds: 1)
                let offered = try open("Elegir versículo: 1", offering: "Versículo", in: window)
                try saveSnapshot(window, named: "verses-on-a-phone")
                XCTAssertEqual(offered.count, 31)
                func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                let panel = try XCTUnwrap(window.rootViewController?.presentedViewController)
                let scroll = try XCTUnwrap(all(panel.view).compactMap { $0 as? UIScrollView }.max { $0.bounds.height < $1.bounds.height })
                let room = scroll.bounds.height - scroll.adjustedContentInset.top - scroll.adjustedContentInset.bottom
                XCTAssertLessThanOrEqual(scroll.contentSize.height, room + 1, "all of them without scrolling")
                XCTAssertGreaterThan(scroll.contentSize.height, room - 60, "and hardly any room left under them")
                try assertGlass(over: window, themes, "it got the height it asked for")
            }
        }
    }

    /// A references module of the test's own, found by `store`; `note` is on Mateo 23:1.
    private func addReferences(_ note: String, to store: ModuleStore) throws -> String {
        let module = store.modulesDirectory.appendingPathComponent("Prueba de referencias \(UUID().uuidString).cmti")
        addTeardownBlock { try? FileManager.default.removeItem(at: module) }
        try DatabaseQueue(path: module.path).write { d in
            try d.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Version INT)")
            try d.execute(sql: "INSERT INTO Details VALUES ('Referencias de prueba', 'PRB', 1)")
            try d.execute(sql: "CREATE TABLE VerseCommentary (Book INT, ChapterBegin INT, VerseBegin INT, ChapterEnd INT, VerseEnd INT, Comments TEXT)")
            try d.execute(sql: "INSERT INTO VerseCommentary VALUES (40, 23, 1, 23, 1, ?)", arguments: [note])
        }
        var found = false
        Task {
            await store.rescan()
            found = true
        }
        spin(seconds: 10) { found }
        return try XCTUnwrap(store.modules.first { $0.filename == module.lastPathComponent }?.path, "the module was found")
    }

    func test_references_openBesideTheirButton_andAReferenceOpensInside() throws {
        // On the inner display they came up in the middle of the screen, and a reference went on
        // top of them as a second sheet.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                for (book, wide) in [(true, true), (false, true), (false, false)] {
                    let what = "\(book ? "book" : "list"), \(wide ? "inner display" : "narrow window")"
                    UserDefaults.standard.set(book, forKey: BookLayoutPolicy.enabledKey)
                    let verses = Self.placeholderChapter(verses: 40, words: 8...14)
                    let screen = try hostBibleScreen(verses, themes: themes, posture: Posture(wide: wide))
                    defer { close(screen.window) }
                    let window = screen.window, session = screen.session
                    session.activeCrossReferencePath = try addReferences("<p>Mt 5:3</p>", to: screen.store)
                    // (Looking for modules may choose another Bible, and with it another chapter.)
                    session.activeBiblePath = screen.modulePath.path
                    session.goTo(book: 40, chapter: 23, verse: 1)
                    screen.store.chapterCache.store(verses, path: screen.modulePath.path, book: 40, chapter: 23)
                    spin(seconds: 6) { button("Referencias cruzadas", in: window) != nil }
                    spin(seconds: 1.5)
                    window.makeKeyAndVisible()
                    let tool = try XCTUnwrap(button("Referencias cruzadas", in: window), what)
                    let toolFrame = frame(of: tool, in: window)
                    XCTAssertTrue(tool.accessibilityActivate())
                    spin(seconds: 4) { !session.crossReferenceEntries.isEmpty && window.rootViewController?.presentedViewController != nil }
                    spin(seconds: 1)
                    XCTAssertEqual(session.crossReferenceEntries.count, 1, "\(what): its note was read")
                    let panel = try XCTUnwrap(window.rootViewController?.presentedViewController, what)
                    XCTAssertEqual(panel.modalPresentationStyle == .popover, wide, "\(what): beside its button where there is room, a sheet elsewhere")
                    if wide {
                        let anchor = try XCTUnwrap(panel.popoverPresentationController)
                        let place = try XCTUnwrap(anchor.sourceView).convert(anchor.sourceRect, to: window)
                        XCTAssertTrue(place.insetBy(dx: -6, dy: -6).contains(CGPoint(x: toolFrame.midX, y: toolFrame.midY)), "\(what): at its button, \(place)")
                    }
                    try saveSnapshot(window, named: "references-\(book)-\(wide)")
                    let stack = try XCTUnwrap(navigationControllers(in: panel).first, "\(what): one place after another")
                    XCTAssertEqual(stack.viewControllers.count, 1)
                    let links = Self.accessibilityNodes(in: window).filter { $0.accessibilityTraits.contains(.link) }
                    // With a finger: the words can be selected, and what selects them lies over them.
                    guard let finger = SyntheticFinger(window: window) else { throw XCTSkip("no touch synthesis on this system") }
                    let reference = try XCTUnwrap(Self.accessibilityNodes(in: window).first { $0.accessibilityLabel == "Mt 5:3" }, "\(what): the note")
                    let words = frame(of: reference, in: window)
                    finger.tap(at: CGPoint(x: words.minX + 24, y: words.midY))
                    spin(seconds: 3) { stack.viewControllers.count == 2 }
                    spin(seconds: 0.8)
                    XCTAssertEqual(stack.viewControllers.count, 2, "\(what): it opens in the same panel")
                    XCTAssertNil(panel.presentedViewController, "\(what): and nothing on top of it")
                    XCTAssertEqual([session.book, session.chapter, session.verse], [40, 23, 1], "\(what): the reader has not moved")
                    try saveSnapshot(window, named: "references-opened-\(book)-\(wide)")
                    stack.popViewController(animated: false)
                    spin(seconds: 1.2)
                    XCTAssertEqual(stack.viewControllers.count, 1)
                    XCTAssertEqual(session.crossReferenceEntries.count, 1, "\(what): and back to the notes")
                    XCTAssertNotNil(window.rootViewController?.presentedViewController, what)
                }
            }
        }
    }

    func test_aChapterReadFromItsModule_opensAtTheReadersVerse() throws {
        // «Cargando capítulo…» stands in the list's place meanwhile, and the list after it is a
        // new one: Salmos 119:150, chosen in Recientes, opened at verse 1. So did the app.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                for book in [false, true] {
                    let what = book ? "book" : "list"
                    UserDefaults.standard.set(book, forKey: BookLayoutPolicy.enabledKey)
                    let screen = try hostBibleScreen(Self.placeholderChapter(verses: 60, words: 8...30), themes: themes, verse: 45, chaptersInFile: [23, 5])
                    defer { close(screen.window) }
                    let window = screen.window
                    spin(seconds: 6) { versesOnScreen(window).contains(45) }
                    spin(seconds: 0.6)
                    XCTAssertTrue(versesOnScreen(window).contains(45), "\(what), as the app opens: \(versesOnScreen(window))")
                    XCTAssertNil(screen.store.chapterCache.verse(for: screen.modulePath.path, book: 40, chapter: 5), "the next one is read from the module")
                    screen.session.goTo(book: 40, chapter: 5, verse: 50)
                    spin(seconds: 6) { button("Elegir capítulo: 5", in: window) != nil && versesOnScreen(window).contains(50) }
                    spin(seconds: 0.6)
                    XCTAssertTrue(versesOnScreen(window).contains(50), "\(what), another chapter: \(versesOnScreen(window))")
                }
            }
        }
    }

    func test_list_backFromAnotherTab_standsWhereTheReaderLeftIt() throws {
        // It opens at the verse of the passage button, but only the first time.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(false, forKey: BookLayoutPolicy.enabledKey)
                let posture = Posture()
                posture.inTabs = true
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 60, words: 8...30), themes: themes, posture: posture, verse: 20)
                defer { close(screen.window) }
                let window = screen.window
                spin(seconds: 6) { versesOnScreen(window).contains(20) }
                spin(seconds: 0.6)
                let finger = try XCTUnwrap(SyntheticFinger(window: window))
                for _ in 1...3 {
                    finger.swipe(from: CGPoint(x: 300, y: 560), by: CGVector(dx: 0, dy: -420))
                    spin(seconds: 0.4)
                }
                spin(seconds: 2)
                let left = versesOnScreen(window)
                XCTAssertFalse(left.contains(20), "read on from there: \(left)")
                posture.tab = 1
                spin(seconds: 1)
                XCTAssertFalse(versesOnScreen(window).contains(left[1]), "another tab is on screen")
                posture.tab = 0
                spin(seconds: 1.5)
                XCTAssertEqual(versesOnScreen(window), left)
            }
        }
    }

    func test_foldedOrTurned_theReaderKeepsTheirVerse() throws {
        // The list kept its offset in points while its lines grew or shrank (Salmo 119, closed
        // and turned: from verse 143 to 172), and the book opened wherever that left it.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let screenRight = scene.windows.map(\.safeAreaInsets.right).max() ?? 0
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 18, family: .inter) { themes in
                UserDefaults.standard.set(true, forKey: BookLayoutPolicy.enabledKey)
                let posture = Posture(wide: false)
                posture.sideways = false
                let upright = CGSize(width: 382 + screenRight, height: 678)
                let screen = try hostBibleScreen(Self.placeholderChapter(verses: 120, words: 8...30), themes: themes, posture: posture, size: upright)
                defer { close(screen.window) }
                let window = screen.window
                spin(seconds: 6) { !versesOnScreen(window).isEmpty }
                spin(seconds: 1)
                screen.session.selectVerse(80)
                spin(seconds: 3) { versesOnScreen(window).contains(80) }
                spin(seconds: 1)
                let first = try XCTUnwrap(versesOnScreen(window).first)
                XCTAssertGreaterThan(first, 60)
                try saveSnapshot(window, named: "place-1-upright")
                @MainActor func turn(to size: CGSize, wide: Bool, sideways: Bool) {
                    posture.wide = wide
                    posture.sideways = sideways
                    window.frame.size = size
                    spin(seconds: 2.5)
                }
                // (A window as large as the screen turned on its side is turned back by the system.)
                turn(to: CGSize(width: 600 + screenRight, height: 470), wide: false, sideways: true)
                XCTAssertGreaterThan(window.bounds.width, window.bounds.height, "it did turn")
                try saveSnapshot(window, named: "place-2-sideways")
                XCTAssertEqual(try XCTUnwrap(versesOnScreen(window).first), first, accuracy: 1, "closed, turned on its side")
                turn(to: upright, wide: false, sideways: false)
                XCTAssertEqual(try XCTUnwrap(versesOnScreen(window).first), first, accuracy: 1, "and back")
                turn(to: Self.innerDisplayOpen, wide: true, sideways: true)
                spin(seconds: 4) { Self.bookFooter(in: window) != nil }
                try saveSnapshot(window, named: "place-3-book")
                XCTAssertNotNil(Self.bookFooter(in: window), "opened: the book")
                XCTAssertTrue(versesOnScreen(window).contains(first), "at the pages of verse \(first): \(versesOnScreen(window))")
            }
        }
    }

    /// Holds the verse at `point` and gives what came up. The simulator can stall on a process's
    /// first touch, down and up then arriving together: so more than one try.
    private func hold(_ finger: SyntheticFinger, at point: CGPoint, in window: UIWindow) throws -> UIViewController {
        for _ in 0..<3 where window.rootViewController?.presentedViewController == nil {
            finger.hold(at: point, seconds: 0.8)
            spin(seconds: 2) { window.rootViewController?.presentedViewController != nil }
        }
        spin(seconds: 0.8)
        return try XCTUnwrap(window.rootViewController?.presentedViewController, "a hold brings up the verse's panel")
    }

    /// The same for a word of the open verse, looked for again each time: a hold that arrived as a
    /// tap studies the word, and the page moves.
    private func hold(_ finger: SyntheticFinger, word: String, in window: UIWindow) throws {
        for _ in 0..<3 where window.rootViewController?.presentedViewController == nil {
            let place = frame(of: try XCTUnwrap(button(word, in: window), word), in: window)
            finger.hold(at: CGPoint(x: place.midX, y: place.midY), seconds: 0.8)
            spin(seconds: 2) { window.rootViewController?.presentedViewController != nil }
        }
        spin(seconds: 1)
        XCTAssertNotNil(window.rootViewController?.presentedViewController, "a hold on «\(word)» brings up the panel")
    }

    func test_heldVerse_opensItsPanelBesideIt_andClosesWhenThePhoneTurns() throws {
        // On the inner display it came up from the foot of the screen, far from the finger, and
        // greyed out both pages.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                for (book, wide) in [(true, true), (false, true), (false, false)] {
                    let what = "\(book ? "book" : "list"), \(wide ? "inner display" : "narrow window")"
                    UserDefaults.standard.set(book, forKey: BookLayoutPolicy.enabledKey)
                    let posture = Posture(wide: wide)
                    let screen = try hostBibleScreen(Self.placeholderChapter(verses: 40, words: 8...14), themes: themes, posture: posture)
                    defer { close(screen.window) }
                    screen.window.makeKeyAndVisible()
                    spin(seconds: 2)
                    guard let finger = SyntheticFinger(window: screen.window) else { throw XCTSkip("no touch synthesis on this system") }
                    @MainActor func place(of number: Int) -> CGRect? {
                        Self.accessibilityNodes(in: screen.window).first { $0.accessibilityLabel?.hasPrefix("\(number). ") == true }
                            .map { screen.window.convert($0.accessibilityFrame, from: screen.window.screen.coordinateSpace) }
                    }
                    spin(seconds: 5) { place(of: 3) != nil }
                    func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                    let list = all(screen.window).compactMap { $0 as? UIScrollView }.max { $0.contentSize.height < $1.contentSize.height }
                    // (With the Duo open, the list of a window that is not the app's own begins too low
                    // until something moves it. The app's does not.)
                    if let list { list.contentOffset.y = -list.adjustedContentInset.top }
                    spin(seconds: 0.5)
                    try saveSnapshot(screen.window, named: "held-verse-\(book)-\(wide)-before")
                    // In the list the lowest on the page: a verse that is tapped glides to the middle.
                    let page = screen.window.bounds.insetBy(dx: 0, dy: 10)
                    let number = book ? 3 : try XCTUnwrap((3...8).last { place(of: $0).map { page.contains(CGPoint(x: page.midX, y: $0.maxY)) } == true }, what)
                    let text = try XCTUnwrap(place(of: number), "\(what): verse \(number) is on screen")
                    let stood = list?.contentOffset.y
                    XCTAssertEqual(list == nil, book, "\(what): is what is on screen")
                    if !book { XCTAssertGreaterThan(text.midY, 400, "\(what): low on the page") }
                    let panel = try hold(finger, at: CGPoint(x: min(text.midX, 400), y: text.midY), in: screen.window)
                    XCTAssertEqual(screen.session.verse, number, what)
                    XCTAssertEqual(panel.modalPresentationStyle == .popover, wide, "\(what): beside the verse where there is room, a sheet elsewhere")
                    guard wide else { continue }
                    let anchor = try XCTUnwrap(panel.popoverPresentationController)
                    let place = try XCTUnwrap(anchor.sourceView).convert(anchor.sourceRect, to: screen.window)
                    // At its first half in the list, whose verses are as wide as the page.
                    let pointed = book ? text : CGRect(x: text.minX, y: text.minY, width: text.width / 2 - 20, height: text.height)
                    XCTAssertTrue(place.insetBy(dx: -1, dy: -1).contains(pointed), "\(what): it points at the verse, \(place) round \(text)")
                    XCTAssertLessThan(place.height, text.height + 30, "\(what): and at that one only")
                    XCTAssertEqual(list?.contentOffset.y ?? 0, stood ?? 0, accuracy: 0.5, "\(what): the verse stays where it is pointed at")
                    try saveSnapshot(screen.window, named: "held-verse-\(book ? "book" : "list")")
                    // The verse stands somewhere else once the phone has turned.
                    posture.sideways.toggle()
                    spin(seconds: 2) { screen.window.rootViewController?.presentedViewController == nil }
                    XCTAssertNil(screen.window.rootViewController?.presentedViewController, "\(what): turned, it closes")
                }
            }
        }
    }

    func test_verseRunningOverThePage_answersAFingerThere_andItsPanelPointsAtWhatShows() throws {
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.pastelRose, fontSize: 24, family: .inter) { themes in
                UserDefaults.standard.set(true, forKey: BookLayoutPolicy.enabledKey)
                // Verse 2 fills the foot of the first page, all of the second, and goes on.
                var verses = Self.placeholderChapter(verses: 3, words: 4...6)
                verses[1] = Self.placeholderVerse(2, words: 700, seed: 3)
                let screen = try hostBibleScreen(verses, themes: themes)
                defer { close(screen.window) }
                // Its right page on the simulator's screen (466 pt wide, folded), where touches land.
                screen.window.frame.origin.x = -485
                screen.window.makeKeyAndVisible()
                spin(seconds: 2.5)
                guard let finger = SyntheticFinger(window: screen.window) else { throw XCTSkip("no touch synthesis on this system") }
                let middle = CGPoint(x: 675, y: 330)
                for _ in 0..<3 where screen.session.verse != 2 {
                    finger.tap(at: middle)
                    spin(seconds: 1) { screen.session.verse == 2 }
                }
                XCTAssertEqual(screen.session.verse, 2, "a tap on the lines carried over selects their verse")
                let panel = try hold(finger, at: middle, in: screen.window)
                let anchor = try XCTUnwrap(panel.popoverPresentationController)
                let place = try XCTUnwrap(anchor.sourceView).convert(anchor.sourceRect, to: screen.window)
                XCTAssertTrue(screen.window.bounds.insetBy(dx: -1, dy: -1).contains(place), "it points inside the screen: \(place)")
                XCTAssertGreaterThan(place.height, 300)
                XCTAssertTrue(place.contains(middle), "at the page that was held")
                try saveSnapshot(screen.window, named: "held-verse-long")
            }
        }
    }

    // MARK: Words with a colour of their own

    /// A narrow window reading placeholder verses, the fourth (or `long`, from 0) and every fifth
    /// after it long enough for words to run over its lines. `inner`: the inner display instead, as
    /// it is held; `book` with its two pages.
    private func hostVersesToMark(
        _ themes: ThemeManager, inner: CGSize? = nil, book: Bool = false, verses count: Int = 9, long first: Int = 3
    ) throws -> HostedScreen {
        var verses = Self.placeholderChapter(verses: count, words: 6...12)
        let text = "Entonces dijo la voz del monte: camino largo hasta la ciudad, y senda clara junto al río de la promesa, para que nadie tema la noche."
        for n in stride(from: first, to: count, by: 5) { verses[n] = VerseRow(verse: n + 1, raw: text, tokens: [], plain: text) }
        UserDefaults.standard.set(book, forKey: BookLayoutPolicy.enabledKey)
        UserDefaults.standard.removeObject(forKey: "espada.highlights")
        UserDefaults.standard.removeObject(forKey: "espada.wordHighlights")
        let posture = Posture(wide: inner != nil)
        posture.sideways = inner.map { $0.width > $0.height } ?? false
        let screenRight = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).map(\.safeAreaInsets.right).max() ?? 0
        let screen = try hostBibleScreen(
            verses, themes: themes, posture: posture, size: inner ?? CGSize(width: 382 + screenRight, height: 678))
        if inner != nil {
            // As the phone reports itself open: folded, a popover comes as a sheet.
            screen.window.traitOverrides.horizontalSizeClass = .regular
            screen.window.traitOverrides.verticalSizeClass = .regular
        }
        screen.window.makeKeyAndVisible()
        spin(seconds: 6) { !versesOnScreen(screen.window).isEmpty }
        spin(seconds: 0.8)
        return screen
    }

    /// The marked words of a verse on the page, as «word:colour».
    private func marked(_ screen: HostedScreen, _ verse: Int = 4) -> [String] {
        guard let row = screen.session.chapterVerses.first(where: { $0.verse == verse }) else { return [] }
        let page = VerseWords(RedLetterText.runs(raw: row.body, plainFallback: row.plain, rtfCell: row.bodyIsRTF)).list
        return WordHighlights.colors(of: screen.session.wordHighlights(for: verse), on: page).sorted { $0.key < $1.key }
            .map { "\(page[$0.key]):\($0.value.rawValue)" }
    }

    /// The words of the panel that is up, in reading order. (What a sheet holds comes into the
    /// tree a moment after the sheet does.)
    private func panelWords(_ window: UIWindow) throws -> [(text: String, picked: Bool, place: CGRect)] {
        let panel = try XCTUnwrap(window.rootViewController?.presentedViewController?.view, "a panel is up")
        spin(seconds: 4) { button("Palabras", in: window) != nil }
        _ = try XCTUnwrap(button("Palabras", in: window), "with its choice")
        let others = Set(["Versículo", "Palabras", "Cerrar", "Copiar versículo", "Quitar resaltado"] + HighlightColor.allCases.map(\.label))
        return Self.accessibilityNodes(in: panel).filter { $0.accessibilityTraits.contains(.button) }
            .map { ($0.accessibilityLabel ?? "", $0.accessibilityTraits.contains(.selected), frame(of: $0, in: window)) }
            .filter { !others.contains($0.0) }
    }

    private func expectPicked(_ words: [String], in window: UIWindow, _ what: String = "", line: UInt = #line) throws {
        var picked: [String] = []
        spin(seconds: 3) {
            picked = (try? panelWords(window).filter(\.picked).map(\.text)) ?? []
            return picked == words
        }
        XCTAssertEqual(picked, words, what, line: line)
    }

    /// The middle of a word of the panel (the page has words of the same name under it).
    private func panelWord(_ label: String, in window: UIWindow) throws -> CGPoint {
        let place = try XCTUnwrap(try panelWords(window).first { $0.text == label }?.place, "«\(label)» is in the panel")
        return CGPoint(x: place.midX, y: place.midY)
    }

    private func tapSwatch(_ color: HighlightColor, _ finger: SyntheticFinger, in window: UIWindow) throws {
        let swatch = frame(of: try XCTUnwrap(button(color.label, in: window), color.label), in: window)
        finger.tap(at: CGPoint(x: swatch.midX, y: swatch.midY))
        spin(seconds: 4) { window.rootViewController?.presentedViewController == nil }
        XCTAssertNil(window.rootViewController?.presentedViewController, "a colour closes the panel")
        spin(seconds: 0.5)
    }

    func test_heldWord_getsTheColourAlone_andSoDoWordsTappedOrSlidOver() throws {
        // «unigénito» could only be highlighted with the whole of its verse (2026-12-23).
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.mutedLila, fontSize: 22, family: .inter) { themes in
                let screen = try hostVersesToMark(themes)
                let window = screen.window
                defer { close(window) }
                guard let finger = SyntheticFinger(window: window) else { throw XCTSkip("no touch synthesis on this system") }
                screen.session.selectVerse(4)
                spin(seconds: 6) { button("senda", in: window) != nil }
                spin(seconds: 0.8)

                // The word that is held stands ready: hold, then a colour.
                try hold(finger, word: "senda", in: window)
                try expectPicked(["senda"], in: window)
                XCTAssertTrue(try XCTUnwrap(button("Palabras", in: window)).accessibilityTraits.contains(.selected))
                XCTAssertEqual(try panelWords(window).map(\.text).joined(separator: " "), "Entonces dijo la voz del monte camino largo hasta la ciudad y senda clara junto al río de la promesa para que nadie tema la noche", "read in its order")
                try saveSnapshot(window, named: "words-1-held")
                try tapSwatch(.pink, finger, in: window)
                XCTAssertEqual(marked(screen), ["senda:pink"])
                XCTAssertNil(screen.session.highlightColor(for: 4), "and not the verse")
                XCTAssertEqual(try XCTUnwrap(button("senda", in: window)).accessibilityValue, "Resaltada en rosa", "VoiceOver says so on the page")
                XCTAssertEqual(try XCTUnwrap(button("clara", in: window)).accessibilityValue ?? "", "")
                try saveSnapshot(window, named: "words-2-marked")

                // Another one held, a second tapped, the first left again.
                try hold(finger, word: "voz", in: window)
                try expectPicked(["voz"], in: window)
                finger.tap(at: try panelWord("monte", in: window))
                try expectPicked(["voz", "monte"], in: window)
                finger.tap(at: try panelWord("voz", in: window))
                try expectPicked(["monte"], in: window, "a second tap leaves it")
                finger.tap(at: try panelWord("monte", in: window))
                finger.tap(at: try panelWord("voz", in: window))
                try expectPicked(["voz"], in: window)

                // A finger slid from one word to another takes all between, over the end of a line too.
                @MainActor func slide(_ words: String..., resting: TimeInterval = 0.05) throws {
                    finger.drag(through: try words.map { try panelWord($0, in: window) }, resting: resting)
                }
                // From the word that was held it goes on: that took it away instead.
                try slide("voz", "monte")
                try expectPicked(["voz", "del", "monte"], in: window, "on from the held word")
                try slide("voz", "la", "voz")
                try expectPicked(["voz", "del", "monte"], in: window, "and back: as it was")
                try slide("del", "voz")
                try expectPicked(["monte"], in: window, "over picked words it leaves them")
                // However slowly it sets out, either way: a slow one was taken for a tap.
                finger.tap(at: try panelWord("monte", in: window))
                for steps in [3, 12, 24, 60] {
                    for (from, to) in [("voz", "del"), ("del", "voz")] {
                        let path = [try panelWord(from, in: window), try panelWord(to, in: window)]
                        for picked in [["voz", "del"], []] {
                            finger.drag(through: path, steps: steps)
                            try expectPicked(picked, in: window, "\(from) to \(to) in \(steps) steps")
                        }
                    }
                }
                finger.tap(at: try panelWord("monte", in: window))
                // A tap that slips a little is a tap.
                for picked in [["Entonces", "monte"], ["monte"]] {
                    let at = try panelWord("Entonces", in: window)
                    finger.drag(through: [CGPoint(x: at.x - 14, y: at.y), CGPoint(x: at.x + 14, y: at.y)])
                    try expectPicked(picked, in: window, "slid within one word")
                }
                try slide("camino", "ciudad")
                try expectPicked(["monte", "camino", "largo", "hasta", "la", "ciudad"], in: window)
                try saveSnapshot(window, named: "words-3-picked")
                try slide("largo", "ciudad")
                try expectPicked(["monte", "camino"], in: window, "from a picked word it leaves them")
                let many = ["monte", "camino", "largo", "hasta", "la", "ciudad", "y", "senda", "clara"]
                try slide("largo", "ciudad", "clara")
                try expectPicked(many, in: window, "down a line")
                try slide("largo", "ciudad", "clara")
                try expectPicked(["monte", "camino"], in: window)
                try slide("largo", "clara", resting: 0.4)
                try expectPicked(many, in: window, "straight down, after resting on the word")
                XCTAssertNotNil(window.rootViewController?.presentedViewController, "and the panel stays")
                try tapSwatch(.green, finger, in: window)
                XCTAssertEqual(marked(screen), many.map { "\($0):green" })
                try saveSnapshot(window, named: "words-4-marked")

                // Only a marked word that is picked can lose its colour. (With none picked the
                // button took it from the whole verse, on one tap.)
                try hold(finger, word: "noche", in: window)
                try expectPicked(["noche"], in: window)
                @MainActor func isOff(_ label: String) throws -> Bool {
                    try XCTUnwrap(button(label, in: window), label).accessibilityTraits.contains(.notEnabled)
                }
                XCTAssertTrue(try isOff("Quitar resaltado"))
                XCTAssertFalse(try isOff("Amarillo"))
                finger.tap(at: try panelWord("noche", in: window))
                try expectPicked([], in: window)
                XCTAssertTrue(try isOff("Quitar resaltado"))
                XCTAssertTrue(try isOff("Amarillo"), "nothing for a colour to go on")
                try saveSnapshot(window, named: "words-4-none")
                XCTAssertTrue(try XCTUnwrap(button("Cerrar", in: window)).accessibilityActivate())
                spin(seconds: 4) { window.rootViewController?.presentedViewController == nil }
                spin(seconds: 0.5)

                // Holding one of them takes its whole mark: another colour, or none.
                try hold(finger, word: "hasta", in: window)
                try expectPicked(many, in: window)
                XCTAssertTrue(try XCTUnwrap(button("Verde", in: window)).accessibilityTraits.contains(.selected), "its colour is ticked")
                try saveSnapshot(window, named: "words-5-again")
                let remove = frame(of: try XCTUnwrap(button("Quitar resaltado", in: window)), in: window)
                finger.tap(at: CGPoint(x: remove.midX, y: remove.midY))
                spin(seconds: 4) { window.rootViewController?.presentedViewController == nil }
                XCTAssertEqual(marked(screen), [])
            }
        }
    }

    func test_heldVerse_itsPanelCloses_whenTheChapterChangesUnderIt() throws {
        // A voice reading aloud goes on to the next chapter by itself: a colour then went on that
        // chapter's verse of the same number.
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.mutedLila, fontSize: 22, family: .inter) { themes in
                for inner in [nil, Self.innerDisplayOpen] {
                    let screen = try hostVersesToMark(themes, inner: inner)
                    let window = screen.window
                    defer { close(window) }
                    guard let finger = SyntheticFinger(window: window) else { throw XCTSkip("no touch synthesis on this system") }
                    screen.session.selectVerse(4)
                    spin(seconds: 6) { button("dijo", in: window) != nil }
                    spin(seconds: 0.8)
                    try hold(finger, word: "dijo", in: window)
                    screen.session.chapter += 1
                    spin(seconds: 4) { window.rootViewController?.presentedViewController == nil }
                    XCTAssertNil(window.rootViewController?.presentedViewController, inner == nil ? "a sheet" : "beside the verse")
                }
            }
        }
    }

    func test_heldWord_ofAVerseTooLongForThePanel_isInSight() throws {
        // The verse scrolls under the colours, which stay; the held word was far below them.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        let screenRight = scene.windows.map(\.safeAreaInsets.right).max() ?? 0
        let count = 110
        for (held, marked) in [(3, nil), (24, nil), (60, nil), (108, nil), (70, 2...90)] as [(Int, ClosedRange<Int>?)] {
            try withReadingSettings(.mutedLila, fontSize: 24, family: .inter) { themes in
                let row = Self.placeholderVerse(9, words: count, seed: 5)
                let page = VerseWords(RedLetterText.runs(raw: row.body, plainFallback: row.plain, rtfCell: row.bodyIsRTF)).list
                let marks = marked.map { WordHighlights.marking(Set($0), .blue, on: page, in: []) } ?? []
                let words = try XCTUnwrap(MarkableVerse(row, wordings: marks, held: held))
                let root = Color.clear
                    .sheet(isPresented: .constant(true)) {
                        HighlightSheet(reference: "Ester 8:9", current: nil, copyText: "x", words: words, onPick: { _ in }, onOpenCommentary: {})
                    }
                    .environment(themes)
                    .environment(StudySession())
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(origin: .zero, size: CGSize(width: 382 + screenRight, height: 678))
                window.rootViewController = UIHostingController(rootView: root)
                window.isHidden = false
                defer { close(window) }
                spin(seconds: 2.5)
                let shown = try panelWords(window)
                XCTAssertEqual(shown.count, count, "every word is there")
                XCTAssertEqual(shown.indices.filter { shown[$0].picked }, Array(marked ?? held...held), "its whole mark")
                let place = shown[held].place
                let sheet = try XCTUnwrap(window.rootViewController?.presentedViewController?.view)
                let swatch = frame(of: try XCTUnwrap(button("Rosa", in: window)), in: window)
                try saveSnapshot(window, named: "long-\(held)")
                XCTAssertGreaterThan(place.minY, sheet.convert(sheet.bounds, to: window).minY + EspadaAdaptive.panelBar - 8, "word \(held): under the bar")
                XCTAssertLessThan(place.maxY, swatch.minY + 4, "word \(held): over the colours")
                XCTAssertLessThan(swatch.maxY, window.bounds.height, "the colours are on screen")
                // Scrolled no farther than a finger can: the end of the verse stands on the colours.
                func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                let scroll = try XCTUnwrap(all(sheet).compactMap { $0 as? UIScrollView }.first)
                let end = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
                XCTAssertGreaterThan(end, 100, "the verse is too long for the panel")
                XCTAssertLessThanOrEqual(scroll.contentOffset.y, end + 1, "word \(held): past the end")
                XCTAssertGreaterThanOrEqual(scroll.contentOffset.y, -scroll.adjustedContentInset.top - 1, "word \(held): over the beginning")
                if held < 30 { XCTAssertEqual(scroll.contentOffset.y, -scroll.adjustedContentInset.top, accuracy: 1, "in sight as it is: the choice stays there") }
            }
        }
    }

    func test_heldWord_onTheInnerDisplay_itsPanelShowsTheVerse_besideIt() throws {
        // Under a verse at the head of a page it had room for three lines of five, the held word
        // half behind the colours.
        let screens = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.size }
        guard let screen = screens.first(where: { max($0.width, $0.height) >= Self.innerDisplayOpen.width }) else {
            throw XCTSkip("iOS keeps a popover to the screen: this one needs the inner display, or an iPad")
        }
        // Sideways and upright: the way the simulator is held.
        let upright = screen.height > screen.width
        let display = upright ? CGSize(width: Self.innerDisplayOpen.height, height: Self.innerDisplayOpen.width) : Self.innerDisplayOpen
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        try keepingSettings {
            try withReadingSettings(.mutedLila, fontSize: 22, family: .inter) { themes in
                // In the list at each height: with a little too much room counted under it, the panel
                // opened there, squeezed.
                let list = [1, 2, 3, 4, 5, 9, 24].map { ("\(upright ? "upright" : "list")-\($0)", false, $0) }
                for (what, book, verse) in (upright ? [] : [("left", true, 4), ("right", true, 9)]) + list {
                    let screen = try hostVersesToMark(themes, inner: display, book: book, verses: 24, long: (verse - 1) % 5)
                    let window = screen.window
                    defer { close(window) }
                    guard let finger = SyntheticFinger(window: window) else { throw XCTSkip("no touch synthesis on this system") }
                    screen.session.selectVerse(verse)
                    spin(seconds: 6) { button("senda", in: window) != nil }
                    spin(seconds: 1.2)
                    try hold(finger, word: "senda", in: window)
                    try expectPicked(["senda"], in: window, what)
                    try saveSnapshot(window, named: "inner-\(what)")
                    let panel = try XCTUnwrap(window.rootViewController?.presentedViewController, what)
                    XCTAssertEqual(panel.modalPresentationStyle, .popover, what)
                    let place = panel.view.convert(panel.view.bounds, to: window)
                    let text = frame(of: try XCTUnwrap(Self.accessibilityNodes(in: window).first { $0.accessibilityLabel?.hasPrefix("\(verse). ") == true }), in: window)
                    func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                    let scroll = try XCTUnwrap(all(panel.view).compactMap { $0 as? UIScrollView }.first, what)
                    let room = scroll.bounds.height - scroll.adjustedContentInset.top - scroll.adjustedContentInset.bottom
                    if book { XCTAssertEqual(text.midX > display.width / 2, what == "right", "\(what): on that page") }
                    // The held word is in sight, clear of the colours.
                    let word = try XCTUnwrap(try panelWords(window).first(where: \.picked)?.place, what)
                    XCTAssertGreaterThan(word.minY, place.minY + EspadaAdaptive.panelBar, what)
                    XCTAssertLessThan(word.maxY, frame(of: try XCTUnwrap(button("Rosa", in: window)), in: window).minY + 4, what)
                    XCTAssertEqual(scroll.contentSize.height, room, accuracy: 1, "\(what): all of it shows")
                    XCTAssertTrue(CGRect(origin: .zero, size: display).contains(place), "\(what): on the screen")
                    if book { XCTAssertFalse(place.intersects(text), "\(what): and the verse stays in sight") }
                }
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
                XCTAssertEqual(bars.compactMap { $0.topItem?.title }, ["Mateo 23:5"], "titled with the verse's place")
                XCTAssertEqual(labels.contains("Copiar versículo"), copy != nil, "copy button in the bar: \(labels)")
            }
            XCTAssertEqual(heights.first ?? 0, heights.last ?? 1, accuracy: 0.5, "the copy button adds no height")
        }
    }

    func test_highlightSheet_opensWithNothingCutOff() throws {
        // Its content was taller than the sheet: «Romanos 8:1» stood half under the bar.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        for fontSize in [18.0, 24, 32] {
            try withReadingSettings(.pastelRose, fontSize: fontSize, family: .inter) { themes in
                let root = Color.clear
                    .sheet(isPresented: .constant(true)) {
                        HighlightSheet(reference: "1 Tesalonicenses 5:16", current: .yellow, copyText: "x", onPick: { _ in }, onOpenCommentary: {})
                    }
                    .environment(themes)
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
                window.rootViewController = UIHostingController(rootView: root)
                window.isHidden = false
                defer { close(window) }
                spin(seconds: 2)
                let presented = try XCTUnwrap(window.rootViewController?.presentedViewController, "the sheet is up")
                func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                let scroll = try XCTUnwrap(all(presented.view).compactMap { $0 as? UIScrollView }.first, "its content")
                let room = scroll.bounds.height - scroll.adjustedContentInset.top - scroll.adjustedContentInset.bottom
                XCTAssertGreaterThan(scroll.contentSize.height, 100, "size \(fontSize): there is content to measure")
                XCTAssertLessThanOrEqual(scroll.contentSize.height, room + 0.5, "size \(fontSize): it all shows without scrolling")
                XCTAssertLessThan(room - scroll.contentSize.height, 12, "size \(fontSize): and no empty foot under it")
            }
        }
    }

    func test_highlightSheet_growsWithWhatTheColourGoesOn_nothingCutOff() throws {
        // The verse's last line stood behind the colours.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        guard let wasAutomated = Self.setAccessibilityAutomation(true) else {
            throw XCTSkip("no accessibility automation switch on this system")
        }
        defer { Self.setAccessibilityAutomation(wasAutomated) }
        let screenRight = scene.windows.map(\.safeAreaInsets.right).max() ?? 0
        for (fontSize, held) in [(18.0, 3), (22, nil), (32, 3)] as [(Double, Int?)] {
            try withReadingSettings(.pastelRose, fontSize: fontSize, family: .inter) { themes in
                let words = try XCTUnwrap(MarkableVerse(Self.placeholderVerse(5, words: 14, seed: 3), wordings: [], held: held))
                let root = Color.clear
                    .sheet(isPresented: .constant(true)) {
                        HighlightSheet(reference: "Mateo 23:5", current: nil, copyText: "x", words: words, onPick: { _ in }, onOpenCommentary: {})
                    }
                    .environment(themes)
                    .environment(StudySession())
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(origin: .zero, size: CGSize(width: 382 + screenRight, height: 678))
                window.rootViewController = UIHostingController(rootView: root)
                window.isHidden = false
                defer { close(window) }
                spin(seconds: 2)
                let presented = try XCTUnwrap(window.rootViewController?.presentedViewController, "the sheet is up")
                func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                @MainActor func check(_ what: String) throws {
                    let scroll = try XCTUnwrap(all(presented.view).compactMap { $0 as? UIScrollView }.first, "its content")
                    let room = scroll.bounds.height - scroll.adjustedContentInset.top - scroll.adjustedContentInset.bottom
                    XCTAssertLessThanOrEqual(scroll.contentSize.height, room + 0.5, "\(what): it all shows without scrolling")
                    XCTAssertLessThan(room - scroll.contentSize.height, 12, "\(what): and no empty foot under it")
                }
                try check("size \(fontSize), \(held == nil ? "verse" : "words")")
                try saveSnapshot(window, named: "sheet-\(Int(fontSize))-first")
                for next in held == nil ? ["Palabras", "Versículo", "Palabras"] : ["Versículo", "Palabras"] {
                    spin(seconds: 4) { button(next, in: window) != nil }
                    let pill = button(next, in: window)
                    XCTAssertTrue(try XCTUnwrap(pill, next).accessibilityActivate())
                    spin(seconds: 1.2)
                    try check("size \(fontSize), then \(next)")
                }
                try saveSnapshot(window, named: "sheet-\(Int(fontSize))-last")
            }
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
    /// `posture`: to turn the phone, or fold it, while it is up. `chaptersInFile`: a real module
    /// with those chapters of Mateo in it, and nothing in the cache.
    private func hostBibleScreen(
        _ verses: [VerseRow], themes: ThemeManager, posture: Posture? = nil, verse: Int = 1, size: CGSize = innerDisplayOpen,
        chaptersInFile: [Int] = []
    ) throws -> HostedScreen {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let modulePath = FileManager.default.temporaryDirectory.appendingPathComponent("Prueba-\(UUID().uuidString).bbli")
        addTeardownBlock { try? FileManager.default.removeItem(at: modulePath) }
        let store = ModuleStore()
        if chaptersInFile.isEmpty {
            XCTAssertTrue(FileManager.default.createFile(atPath: modulePath.path, contents: Data()))
            store.chapterCache.store(verses, path: modulePath.path, book: 40, chapter: 23)
        } else {
            try DatabaseQueue(path: modulePath.path).write { db in
                try db.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Version INT)")
                try db.execute(sql: "INSERT INTO Details VALUES ('Biblia de prueba', 'PRB', 1)")
                try db.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
                for chapter in chaptersInFile {
                    for row in verses {
                        try db.execute(sql: "INSERT INTO Bible VALUES (40, ?, ?, ?)", arguments: [chapter, row.verse, row.plain])
                    }
                }
            }
        }
        let session = StudySession()
        session.store = store
        session.activeBiblePath = modulePath.path
        session.book = 40
        session.chapter = 23
        session.verse = verse
        let root = PosturedBible(posture: posture ?? Posture())
            .environment(store)
            .environment(session)
            .environment(themes)
            .environment(ChromeScrollController())
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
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
/// How the phone is held, as `espadaWideWindowFlag()` tells the app.
@Observable @MainActor
private final class Posture {
    var wide: Bool
    var sideways = true
    /// With another tab beside it, and which one is on screen.
    var inTabs = false
    var tab = 0
    init(wide: Bool = true) { self.wide = wide }
}

private struct PosturedBible: View {
    @Bindable var posture: Posture

    var body: some View {
        Group {
            if posture.inTabs {
                TabView(selection: $posture.tab) {
                    BibleView()
                        .tabItem { Label("Biblia", systemImage: "book") }
                        .tag(0)
                    Color.clear
                        .tabItem { Label("Comentario", systemImage: "text.book.closed") }
                        .tag(1)
                }
            } else {
                BibleView()
            }
        }
        .environment(\.espadaWideWindow, posture.wide)
        .environment(\.espadaSidewaysWindow, posture.sideways)
    }
}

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
final class SyntheticFinger {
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

    /// Down at the first point, resting there, then from one to the next, lifted at the last.
    func drag(through points: [CGPoint], resting: TimeInterval = 0.05, steps: Int = 12) {
        guard var at = points.first else { return }
        send(.down, at: at)
        Self.wait(resting)
        for next in points.dropFirst() {
            let from = at
            for step in 1...steps {
                let done = CGFloat(step) / CGFloat(steps)
                at = CGPoint(x: from.x + (next.x - from.x) * done, y: from.y + (next.y - from.y) * done)
                send(.moved, at: at)
                Self.wait(0.016)
            }
        }
        send(.up, at: at)
        Self.wait(0.05)
    }

    func tap(at point: CGPoint) {
        hold(at: point, seconds: 0.06)
    }

    func hold(at point: CGPoint, seconds: TimeInterval) {
        send(.down, at: point)
        Self.wait(seconds)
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
