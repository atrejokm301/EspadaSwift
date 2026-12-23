import GRDB
import SwiftUI
import UIKit
import XCTest
@testable import Espada

/// The iPhone Duo's inner display keeps a popover inside one half of the screen. On the
/// device (2026-12-05) the recent-verses popover from the book's tool rail got 435 × 560 pt
/// held sideways, and content that asked for 520 pt was cut off at both sides. Opening to
/// the right of the rail leaves about 378 pt; held upright the half may cap the height
/// instead. The simulator applies no such cap, so these tests host each popover's content
/// at those sizes directly, as the popover would.
///
/// What they assert: the content asks for no more than that room. The old forced minimums
/// (520 and 440 pt) asked for more, and each test fails on them. The content is a navigation
/// stack, which takes whatever room it is given, so how everything inside lays out in that
/// room is for the saved pictures (`TEST_RUNNER_ESPADA_BOOK_SNAPSHOT_DIR`), not an assert.
@MainActor
final class DuoPopoverFitTests: XCTestCase {
    private struct Room {
        let name: String
        let size: CGSize
    }

    /// What the system leaves over a panel's title bar, and a plain window does not.
    private static let strip: CGFloat = 16

    private static let rooms = [
        Room(name: "rail", size: CGSize(width: 360, height: 560)),
        Room(name: "sideways", size: CGSize(width: 435, height: 560)),
        Room(name: "upright", size: CGSize(width: 435, height: 430)),
    ]

    func test_recentVerses_fitTheDuosPopover() throws {
        let session = StudySession()
        session.book = 40
        session.chapter = 23
        session.verse = 7
        session.recentVerses = [(40, 23, 7), (40, 23, 1), (40, 23, 8), (40, 24, 1), (40, 25, 12), (40, 25, 13), (40, 25, 1)]
            .map { RecentVerse(book: $0.0, chapter: $0.1, verse: $0.2) }
        for room in Self.rooms {
            try check(
                RecentVersesListSheet(onSelect: { _ in }, onDismiss: {}).espadaPassagePopoverFrame(wide: true),
                session: session, room: room, name: "recents"
            )
        }
    }

    func test_recentVerses_popoverIsAsTallAsItsRows() throws {
        // Two recent verses opened a panel the height of the screen, nearly all of it empty.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        for (rows, type) in [(1, UIContentSizeCategory.large), (2, .large), (5, .large), (2, .extraExtraExtraLarge), (2, .accessibilityLarge)] {
            let session = StudySession()
            session.recentVerses = (1...rows).map { RecentVerse(book: 40, chapter: 23, verse: $0) }
            // The row as `RecentVersesMenu` has it at this text size.
            let row = UIFontMetrics.default.scaledValue(for: 62, compatibleWith: UITraitCollection(preferredContentSizeCategory: type))
            let height = RecentVersesListSheet.height(rows: rows, rowHeight: row)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 444, height: height)
            window.rootViewController = UIHostingController(rootView: RecentVersesListSheet(onSelect: { _ in }, onDismiss: {})
                .environment(\.espadaWideWindow, true)
                .environment(\.horizontalSizeClass, .compact)
                .environment(session)
                .environment(ThemeManager()))
            window.traitOverrides.preferredContentSizeCategory = type
            window.isHidden = false
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            spin(1.2)
            func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
            let bar = try XCTUnwrap(all(window).compactMap { $0 as? UINavigationBar }.first)
            let list = try XCTUnwrap(all(window).compactMap { $0 as? UIScrollView }.first)
            let needed = bar.bounds.height + Self.strip + list.contentSize.height
            XCTAssertLessThanOrEqual(needed, height + 1, "\(rows) rows at \(type.rawValue): every one shows")
            if type == .large { XCTAssertGreaterThan(needed, height - 24, "\(rows) rows: and little else") }
        }
    }

    func test_recentVerses_popoverTakesTheHeightItIsGiven() {
        // The size the popover asks for, through the modifier the menu uses.
        func asked(_ height: CGFloat?) -> CGFloat {
            let session = StudySession()
            session.recentVerses = [RecentVerse(book: 40, chapter: 23, verse: 1), RecentVerse(book: 40, chapter: 23, verse: 2)]
            let list = RecentVersesListSheet(onSelect: { _ in }, onDismiss: {})
                .espadaPassagePopoverFrame(wide: true, height: height)
                .environment(\.espadaWideWindow, true)
                .environment(session)
                .environment(ThemeManager())
            return UIHostingController(rootView: list).sizeThatFits(in: CGSize(width: 444, height: 2000)).height
        }
        let rows = RecentVersesListSheet.height(rows: 2)
        XCTAssertEqual(asked(rows), rows, accuracy: 1)
        XCTAssertGreaterThan(asked(nil), rows + 100, "and without one, the panel's usual height")
    }

    private static func versions(_ count: Int) -> [ModuleInfo] {
        (0..<count).map { i in
            ModuleInfo(path: "/prueba/\(i).bbli", filename: "\(i).bbli", title: "Biblia de prueba número \(i), con títulos", abbreviation: String(format: "BP%02d", i),
                       kind: .bible, encrypted: false, hasStrongs: false, version: 1)
        }
    }

    private static func versionList(_ count: Int, withContent: Int = 0, chosen: Int = 0) -> ModuleVersionPickerSheet {
        let modules = versions(count)
        return ModuleVersionPickerSheet(
            title: "Versión bíblica", kind: .bible, modules: modules, selectedPath: modules.isEmpty ? nil : modules[chosen].path,
            availability: Dictionary(uniqueKeysWithValues: modules.prefix(withContent).map { ($0.path, true) }),
            onSelect: { _ in }, onClear: {}, onDismiss: {}
        )
    }

    func test_versionList_fitsTheDuosPopover() throws {
        // It was a window in the middle of the screen, over both pages; the other tools of the
        // rail open beside their button.
        for room in Self.rooms {
            try check(
                Self.versionList(20, withContent: 6).espadaPassagePopoverFrame(wide: true, height: ModuleVersionPickerSheet.height(rows: 20, sections: 2)),
                session: StudySession(), room: room, name: "versions"
            )
        }
    }

    func test_versionList_popoverIsAsTallAsItsRows() throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        for (rows, withContent, type) in [(2, 0, UIContentSizeCategory.large), (5, 0, .large), (4, 4, .large), (4, 2, .large), (3, 0, .extraExtraExtraLarge)] {
            let row = UIFontMetrics.default.scaledValue(for: 57, compatibleWith: UITraitCollection(preferredContentSizeCategory: type))
            let height = ModuleVersionPickerSheet.height(rows: rows, rowHeight: row, sections: withContent > 0 ? 2 : 0)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 444, height: height)
            window.rootViewController = UIHostingController(rootView: Self.versionList(rows, withContent: withContent)
                .environment(\.espadaWideWindow, true)
                .environment(\.horizontalSizeClass, .compact)
                .environment(ThemeManager()))
            window.traitOverrides.preferredContentSizeCategory = type
            window.isHidden = false
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            spin(1.2)
            func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
            let list = try XCTUnwrap(all(window).compactMap { $0 as? UIScrollView }.max { $0.bounds.height < $1.bounds.height })
            let what = "\(rows) versions, \(withContent) with content, at \(type.rawValue)"
            let room = list.bounds.height - Self.strip
            XCTAssertLessThanOrEqual(list.contentSize.height, room + 1, "\(what): every one shows")
            XCTAssertLessThan(room - list.contentSize.height, withContent == rows ? 60 : 44, "\(what): and little else")
            try saveSnapshot(window, named: "versions-\(rows)-\(withContent)")
        }
    }

    func test_versionList_showsWhatASearchFinds_fromTheFirstOne() throws {
        // It went back to the chosen version at every letter, with the first match cut off
        // under the search field.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        for withContent in [0, 12] {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 444, height: 500)
            window.rootViewController = UIHostingController(rootView: Self.versionList(30, withContent: withContent, chosen: 16)
                .environment(\.espadaWideWindow, true)
                .environment(\.horizontalSizeClass, .compact)
                .environment(ThemeManager()))
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            spin(1.2)
            func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
            func list() throws -> UICollectionView { try XCTUnwrap(all(window).compactMap { $0 as? UICollectionView }.first) }
            func scrolled() throws -> CGFloat { try list().contentOffset.y + list().adjustedContentInset.top }
            let field = try XCTUnwrap(all(window).compactMap { $0 as? UITextField }.first)
            XCTAssertGreaterThan(try scrolled(), 100, "opened at the chosen one")
            XCTAssertTrue(field.becomeFirstResponder())
            field.insertText("BP1")
            spin(0.6)
            XCTAssertGreaterThan(try list().contentSize.height, 500, "more matches than fit")
            XCTAssertEqual(try scrolled(), 0, accuracy: 0.5, "\(withContent) with content: the first match is whole")
            try saveSnapshot(window, named: "versions-search-\(withContent)")
            // A letter too many finds nothing; without it the list is built anew.
            field.insertText("z")
            spin(0.6)
            XCTAssertNil(all(window).compactMap { $0 as? UICollectionView }.first, "nothing found, no list")
            field.deleteBackward()
            spin(0.8)
            XCTAssertEqual(try scrolled(), 0, accuracy: 0.5, "\(withContent) with content: back at the first match, not at the chosen one")
            while field.text?.isEmpty == false { field.deleteBackward() }
            spin(0.6)
            XCTAssertGreaterThan(try scrolled(), 100, "the whole list again, at the chosen one")
        }
    }

    func test_versionList_opensAtItsBeginning_unlessTheChosenOneIsFurtherDown() throws {
        // It put the chosen version in the middle even when that one showed from the top, so the
        // first row stood half under the search field. Kevin has far more Bibles than fit.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        for (rows, withContent, chosen, scrolls) in [(7, 0, 3, false), (30, 0, 2, false), (30, 4, 1, false), (30, 0, 20, true), (30, 4, 20, true)] {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 444, height: 500)
            window.rootViewController = UIHostingController(rootView: Self.versionList(rows, withContent: withContent, chosen: chosen)
                .environment(\.espadaWideWindow, true)
                .environment(\.horizontalSizeClass, .compact)
                .environment(ThemeManager()))
            window.isHidden = false
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            spin(1.5)
            func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
            let list = try XCTUnwrap(all(window).compactMap { $0 as? UICollectionView }.first)
            let what = "\(rows) versions, \(withContent) with content, number \(chosen + 1) chosen"
            XCTAssertGreaterThan(list.contentSize.height, list.bounds.height, "\(what): more than fit")
            let scrolled = list.contentOffset.y + list.adjustedContentInset.top
            if scrolls {
                XCTAssertGreaterThan(scrolled, 100, "\(what): scrolled to the chosen one")
            } else {
                XCTAssertEqual(scrolled, 0, accuracy: 0.5, "\(what): the first row is whole")
            }
            // The chosen row is in sight, whole.
            let place = withContent > 0 && chosen >= withContent ? IndexPath(item: chosen - withContent, section: 1) : IndexPath(item: chosen, section: 0)
            let cell = try XCTUnwrap(list.cellForItem(at: Self.shifted(place, in: list)), "\(what): the chosen one is on screen")
            XCTAssertTrue(list.bounds.insetBy(dx: 0, dy: -1).contains(cell.frame), "\(what): the chosen one is whole, \(cell.frame) in \(list.bounds)")
            try saveSnapshot(window, named: "versions-open-\(rows)-\(withContent)-\(chosen)")
        }
    }

    /// A section with a heading counts it as its first item.
    private static func shifted(_ place: IndexPath, in list: UICollectionView) -> IndexPath {
        list.numberOfSections > 1 ? IndexPath(item: place.item + 1, section: place.section) : place
    }

    func test_passagePicker_fitsTheDuosPopover() throws {
        for room in Self.rooms {
            try check(
                PassagePickerView(selectedBook: 40, selectedChapter: 23) { _, _ in }.espadaPassagePopoverFrame(wide: true),
                session: StudySession(), room: room, name: "passage"
            )
        }
    }

    func test_themePicker_fitsTheDuosPopover() throws {
        for room in Self.rooms {
            try check(
                ThemePickerView().espadaThemePopoverFrame(wide: true),
                session: StudySession(), room: room, name: "theme"
            )
        }
        // A tall picture of every card at once (the popover would scroll to them), to look
        // over the phone layout the Duo now gets, its book-or-scroll card included.
        try check(ThemePickerView(), session: StudySession(),
                  room: Room(name: "whole", size: CGSize(width: 360, height: 1500)), name: "theme")
    }

    // MARK: Panels as tall as what they hold

    private struct LaidOut {
        /// The height it asks its popover for.
        let asked: CGFloat
        /// What it holds: the bar as a panel has it, what stands under it, and all of its text.
        let holds: CGFloat
        let scrolls: Bool
        /// The width it asks a sheet for, and how far down it opened.
        let askedWidth: CGFloat
        let scrolled: CGFloat
    }

    /// A panel in its popover's room, once it has measured itself.
    private func layOut<V: View>(_ panel: V, session: StudySession, store: ModuleStore, wide: Bool = true, until ready: () -> Bool = { true }, name: String) throws -> LaidOut {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let host = UIHostingController(rootView: panel
            .environment(\.espadaWideWindow, wide)
            .environment(\.horizontalSizeClass, .compact)
            .environment(store)
            .environment(session)
            .environment(ThemeManager()))
        host.sizingOptions = .preferredContentSize
        let window = UIWindow(windowScene: scene)
        let screenRight = scene.windows.map(\.safeAreaInsets.right).max() ?? 0
        window.frame = CGRect(x: 0, y: 0, width: EspadaAdaptive.duoPopoverIdeal.width + screenRight, height: 500)
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let end = Date().addingTimeInterval(6)
        while !ready(), Date() < end { spin(0.05) }
        spin(1)
        func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
        let scroll = try XCTUnwrap(all(window).compactMap { $0 as? UIScrollView }.max { $0.bounds.height < $1.bounds.height }, "\(name): its content")
        let bar = try XCTUnwrap(all(window).compactMap { $0 as? UINavigationBar }.first, "\(name): its bar")
        let top = scroll.convert(scroll.bounds, to: window).minY + scroll.adjustedContentInset.top
        let under = top - bar.convert(bar.bounds, to: window).maxY
        try saveSnapshot(window, named: "panel-\(name)")
        return LaidOut(
            asked: host.preferredContentSize.height,
            holds: bar.bounds.height + Self.strip + under + scroll.contentSize.height,
            scrolls: scroll.contentSize.height > scroll.bounds.height,
            askedWidth: host.preferredContentSize.width,
            scrolled: scroll.contentOffset.y + scroll.adjustedContentInset.top
        )
    }

    func test_heldVersesPanel_isAsTallAsWhatItHolds() throws {
        // Its last button was cut in half: a panel has the same bar as a sheet.
        for current in [nil, HighlightColor.yellow] {
            let panel = HighlightSheet(reference: "Mateo 23:5", current: current, copyText: "x", onPick: { _ in }, onOpenCommentary: {})
            let laid = try layOut(panel, session: StudySession(), store: ModuleStore(), name: "held-\(current == nil ? "plain" : "yellow")")
            XCTAssertGreaterThan(laid.holds, 180)
            XCTAssertEqual(laid.asked, laid.holds, accuracy: 1, "highlighted: \(current != nil)")
        }
    }

    func test_crossReferences_panelIsAsTallAsItsNotes_upToTheScreen() throws {
        // A sheet in the middle of the inner display, nearly all of it empty.
        let store = ModuleStore()
        let module = store.modulesDirectory.appendingPathComponent("Prueba de referencias \(UUID().uuidString).cmti")
        defer { try? FileManager.default.removeItem(at: module) }
        let long = String(repeating: "Palabra de prueba con su referencia, Mt 5:3. ", count: 40)
        let queue = try DatabaseQueue(path: module.path)
        try queue.write { d in
            try d.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Version INT)")
            try d.execute(sql: "INSERT INTO Details VALUES ('Referencias de prueba', 'PRB', 1)")
            try d.execute(sql: "CREATE TABLE VerseCommentary (Book INT, ChapterBegin INT, VerseBegin INT, ChapterEnd INT, VerseEnd INT, Comments TEXT)")
            try d.execute(sql: "INSERT INTO VerseCommentary VALUES (40, 23, 5, 23, 5, '<p>Nota de prueba: Mt 5:3; Lc 6:20.</p>')")
            try d.execute(sql: "INSERT INTO VerseCommentary VALUES (40, 23, 6, 23, 6, ?)", arguments: ["<p>\(long)</p>"])
        }
        var found = false
        Task {
            await store.rescan()
            found = true
        }
        let end = Date().addingTimeInterval(10)
        while !found, Date() < end { spin(0.05) }
        let path = try XCTUnwrap(store.modules.first { $0.filename == module.lastPathComponent }?.path, "the module was found")
        for verse in [5, 6] {
            let session = StudySession()
            session.store = store
            session.book = 40
            session.chapter = 23
            session.verse = verse
            session.activeCrossReferencePath = path
            let laid = try layOut(CrossReferenceSheet(), session: session, store: store, until: { !session.crossReferenceEntries.isEmpty }, name: "references-\(verse)")
            XCTAssertEqual(session.crossReferenceEntries.count, 1, "its note was read")
            if verse == 5 {
                XCTAssertEqual(laid.asked, laid.holds, accuracy: 1, "one short note, and nothing under it")
                XCTAssertLessThan(laid.asked, 260)
            } else {
                XCTAssertTrue(laid.scrolls)
                XCTAssertEqual(laid.asked, EspadaAdaptive.duoPopoverIdeal.height, accuracy: 1, "a long one: the panel's usual height, and it scrolls")
            }
        }
    }

    func test_numbersPanel_isAsTallAsItsNumbers_upToTheScreen() throws {
        for count in [1, 6, 7, 24, 48, 176] {
            let panel = NumberPanel(title: "Versículo", numbers: Array(1...count), current: 1) { _ in }
            let laid = try layOut(panel, session: StudySession(), store: ModuleStore(), name: "numbers-\(count)")
            if count <= 48 {
                XCTAssertEqual(laid.asked, laid.holds, accuracy: 1, "\(count): all of them, and nothing under them")
            } else {
                XCTAssertEqual(laid.asked, EspadaAdaptive.duoPopoverIdeal.height, accuracy: 1, "\(count): the panel's usual height")
                XCTAssertTrue(laid.scrolls)
            }
            XCTAssertLessThanOrEqual(laid.asked, EspadaAdaptive.duoPopoverIdeal.height)
        }
    }

    func test_sheetFillsTheScreen_onlyWhenItDidNotGetWhatItAskedFor() {
        // Measured in the Duo closed: a sheet is given what it asks and the home indicator's 34.
        let books = EspadaAdaptive.passageSheetHeight
        XCTAssertFalse(EspadaAdaptive.sheetFillsTheScreen(asked: books, given: books + 34), "the books")
        XCTAssertFalse(EspadaAdaptive.sheetFillsTheScreen(asked: 404, given: 438), "the verses of a chapter")
        XCTAssertFalse(EspadaAdaptive.sheetFillsTheScreen(asked: 404, given: 404), "a phone with a home button")
        XCTAssertTrue(EspadaAdaptive.sheetFillsTheScreen(asked: books, given: 458), "on its side: no room for it")
        XCTAssertTrue(EspadaAdaptive.sheetFillsTheScreen(asked: books, given: 670), "the keyboard is up")
    }

    func test_numbersPanel_opensAtTheNumberBeingRead_whenItIsFurtherDown() throws {
        for (current, moves) in [(1, false), (30, false), (150, true)] {
            let panel = NumberPanel(title: "Versículo", numbers: Array(1...176), current: current) { _ in }
            let laid = try layOut(panel, session: StudySession(), store: ModuleStore(), name: "numbers-at-\(current)")
            if moves {
                XCTAssertGreaterThan(laid.scrolled, 900, "\(current): on screen when it opens")
            } else {
                XCTAssertEqual(laid.scrolled, 0, accuracy: 1, "\(current): in the first rows, so from the top")
            }
        }
    }

    func test_panels_askForAWholePanelsWidth_foldedOnItsSide() throws {
        // iOS makes that sheet as wide as its content asks: one column of circles, a narrow strip.
        // The books and the recent verses were one when the phone was turned with them open.
        let session = StudySession()
        session.recentVerses = (1...4).map { RecentVerse(book: 40, chapter: $0, verse: 5) }
        let wanted = EspadaAdaptive.duoPopoverIdeal.width
        let numbers = NumberPanel(title: "Capítulo", numbers: Array(1...28), current: 1) { _ in }
        XCTAssertEqual(try layOut(numbers, session: session, store: ModuleStore(), wide: false, name: "numbers-folded").askedWidth, wanted, accuracy: 1)
        let books = PassagePickerView(selectedBook: 40, selectedChapter: 5) { _, _ in }.espadaPassagePopoverFrame(wide: false)
        XCTAssertEqual(try layOut(books, session: session, store: ModuleStore(), wide: false, name: "books-folded").askedWidth, wanted, accuracy: 1)
        let recents = RecentVersesListSheet(onSelect: { _ in }, onDismiss: {}).espadaPassagePopoverFrame(wide: false)
        XCTAssertEqual(try layOut(recents, session: session, store: ModuleStore(), wide: false, name: "recents-folded").askedWidth, wanted, accuracy: 1)
        let held = HighlightSheet(reference: "Mateo 23:5", current: nil, copyText: "x", onPick: { _ in }, onOpenCommentary: {})
        XCTAssertEqual(try layOut(held, session: session, store: ModuleStore(), wide: false, name: "held-folded").askedWidth, wanted, accuracy: 1)
    }

    func test_versesOfANumber_panelIsAboutAsTallAsItsVerses() throws {
        for (books, verses) in [([40], 1), ([40], 12), ([40, 42], 4)] {
            let session = StudySession()
            session.concordanceVerses = books.flatMap { book in (1...verses).map { StrongIndex.Occurrence(book: book, chapter: 1, verse: $0) } }
            session.concordanceTotal = session.concordanceVerses.count
            let laid = try layOut(ConcordanceSheet(code: "G25"), session: session, store: ModuleStore(), name: "verses-\(books.count)-\(verses)")
            let what = "\(verses) verses in \(books.count) books"
            XCTAssertGreaterThanOrEqual(laid.asked, laid.holds - 1, "\(what): every one shows")
            XCTAssertLessThan(laid.asked, laid.holds + 70, "\(what): and little else")
        }
    }

    // MARK: Hosting

    /// Hosts `content` as the Duo's popover would: in the wide window's environment, with
    /// the compact width popover content reads, given `room`. It must not ask for more.
    private func check<V: View>(_ content: V, session: StudySession, room: Room, name: String) throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let root = content
            .environment(\.espadaWideWindow, true)
            .environment(\.horizontalSizeClass, .compact)
            .environment(session)
            .environment(ThemeManager())
        let asked = UIHostingController(rootView: root).sizeThatFits(in: room.size)
        XCTAssertLessThanOrEqual(asked.width, room.size.width,
                                 "\(name) asks for \(asked.width) pt in a \(room.size.width) pt popover (\(room.name)): cut off at both sides")
        XCTAssertLessThanOrEqual(asked.height, room.size.height,
                                 "\(name) asks for \(asked.height) pt in a \(room.size.height) pt popover (\(room.name))")

        // The picture. A popover has no insets of its own, but on the test simulator a
        // navigation stack in any test window keeps the screen's right inset (84 pt) clear,
        // even where the window reports none (a bare stack of red draws 276 pt of 360). The
        // window is made that much wider, so the content gets exactly the popover's room;
        // the band at its right is the simulator's.
        let screenRight = scene.windows.map(\.safeAreaInsets.right).max() ?? 0
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: room.size.width + screenRight, height: room.size.height)
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        spin(1.2)
        try saveSnapshot(window, named: "popover-\(name)-\(room.name)")
    }

    private func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    private func saveSnapshot(_ window: UIWindow, named name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["ESPADA_BOOK_SNAPSHOT_DIR"], !folder.isEmpty else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let url = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("\(name).png")
        try XCTUnwrap(image.pngData()).write(to: url)
    }
}
