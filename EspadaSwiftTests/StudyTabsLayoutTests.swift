import GRDB
import SwiftUI
import XCTest
@testable import Espada

/// The study tabs (Diccionarios, Comentarios, Léxicos) hosted for real as on the iPhone Duo's
/// inner display held sideways: full screen (951 × 669 pt, the tab rail at the right) and in
/// Split View (469 pt wide, the rail at the left); folded, on its outer display, like any
/// iPhone; and upright (669 × 951), a wide window that keeps its title bar, as the iPad does.
/// Placeholder text only, never module text: the repository is public.
///
/// Kevin, 2026-12-13, on the Duo: the header was two stacked see-through glass strips, so the
/// article showed through them (doubled at their edges) and above them when the title bar was
/// gone; over the index column the band under the title bar was lighter than beside it; in
/// Split View the strips stopped at the tab rail; and articles ran edge to edge, with no room
/// inside their cards. Each test holds one of those.
///
/// With `ESPADA_BOOK_SNAPSHOT_DIR` set (`TEST_RUNNER_ESPADA_BOOK_SNAPSHOT_DIR=<folder>` to
/// xcodebuild) they also save pictures there, to be looked at by eye.
@MainActor
final class StudyTabsLayoutTests: XCTestCase {
    private struct Room {
        let name: String
        let size: CGSize
        let sizeClass: UserInterfaceSizeClass
        /// The screen's insets at the top and sides: the status bar's band, about as on the
        /// device, and the tab rail.
        let insets: UIEdgeInsets
        /// The window wider than tall on the device (`\.espadaSidewaysWindow`).
        let sideways: Bool
    }

    /// The test host's own screen keeps an 84 pt strip unsafe at its right, and every hosted
    /// navigation screen takes it on, whatever the window's size or place (2026-12-13: a
    /// negative additional inset, a window clear of the strip and a window reporting no insets
    /// all left it there). Where the device has no inset at the right, the window is that much
    /// wider, so between the insets the room is as wide as on the device.
    private static let hostStrip: CGFloat = 84

    private static let rooms = [
        Room(name: "full", size: CGSize(width: 951, height: 669), sizeClass: .regular,
             insets: UIEdgeInsets(top: 24, left: 0, bottom: 0, right: 84), sideways: true),
        Room(name: "split", size: CGSize(width: 469 + hostStrip, height: 669), sizeClass: .compact,
             insets: UIEdgeInsets(top: 24, left: 84, bottom: 0, right: hostStrip), sideways: false),
        // Folded: the Duo's outer display, like any iPhone (its tab bar is at the bottom).
        Room(name: "phone", size: CGSize(width: 466 + hostStrip, height: 678), sizeClass: .compact,
             insets: UIEdgeInsets(top: 54, left: 0, bottom: 0, right: hostStrip), sideways: false),
        // Upright: regular both ways but taller than wide, so the title bar stays over the one
        // row, as on the iPad and a Max iPhone held sideways. (Where the Duo's tab bar sits
        // upright isn't measured: none at the sides here.)
        Room(name: "upright", size: CGSize(width: 669 + hostStrip, height: 951), sizeClass: .regular,
             insets: UIEdgeInsets(top: 24, left: 0, bottom: 0, right: hostStrip), sideways: false),
    ]

    /// The index column's width beside the article, and its hairline (`DictionaryView`).
    private static let indexColumn: CGFloat = 300.5

    private var tempDir: URL!
    private var automationWas: Bool?

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("StudyTabsLayoutTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        DictionaryTopicIndexCache.shared.clear()
        automationWas = Self.setAccessibilityAutomation(true)
    }

    override func tearDownWithError() throws {
        if let automationWas { Self.setAccessibilityAutomation(automationWas) }
        try? FileManager.default.removeItem(at: tempDir)
        DictionaryTopicIndexCache.shared.clear()
    }

    // MARK: Diccionarios

    func test_dictionary_headerHidesTheArticleScrolledUnderIt() throws {
        for theme in [AppTheme.mutedLila, .trueDark] {
            for room in Self.rooms {
                let hosted = try hostDictionary(room: room, theme: theme)
                defer { close(hosted.window) }
                let label = "dictionary-\(room.name)-\(theme.rawValue)"
                let article = try XCTUnwrap(articleList(in: hosted.window, room: room), "\(label): no article list")
                try assertHeaderHidesWhatScrollsUnder(article, in: hosted.window, label: label)
            }
        }
    }

    /// Scrolls `list` and checks that nothing changed above the header's lower edge: neither in
    /// the header nor above it.
    private func assertHeaderHidesWhatScrollsUnder(_ list: UIScrollView, in window: UIWindow, label: String) throws {
        let headerBottom = Self.headerBottom(of: list, in: window)
        XCTAssertGreaterThan(headerBottom, 60, "\(label): the header has no height")
        let before = try pixels(window)
        try saveSnapshot(window, named: "\(label)-top")
        scroll(list, by: 260)
        let after = try pixels(window)
        try saveSnapshot(window, named: "\(label)-scrolled")
        XCTAssertGreaterThan(
            before.changes(to: after, x: 0..<after.width, y: Int(headerBottom.rounded(.up))..<after.height).count, 0,
            "\(label): the list did not scroll, so the check below proves nothing"
        )
        let band = before.changes(to: after, x: 0..<after.width, y: 0..<Int(headerBottom - 1))
        XCTAssertEqual(band.count, 0, "\(label): what scrolls shows in the header or above it (\(band.description))")
    }

    func test_dictionary_headerIsOneColour_edgeToEdge() throws {
        for theme in [AppTheme.mutedLila, .trueDark] {
            for room in Self.rooms {
                let hosted = try hostDictionary(room: room, theme: theme)
                defer { close(hosted.window) }
                let label = "dictionary-\(room.name)-\(theme.rawValue)"
                let article = try XCTUnwrap(articleList(in: hosted.window, room: room), "\(label): no article list")
                let headerBottom = Self.headerBottom(of: article, in: hosted.window)
                let picture = try pixels(hosted.window)
                // The header's bottom margin, under its controls: from the window's left edge
                // to its right, over the tab rail too, one colour.
                let row = Int(headerBottom) - 4
                let off = picture.columnsDiffering(fromColumn: picture.width / 2, row: row, tolerance: 3)
                XCTAssertEqual(off.count, 0, "\(label): the header changes colour across row \(row) at x \(off.prefix(6))…")
                // And down from the window's top, through the title bar and the banner, at
                // both edges (clear of any control): one shade, no lighter band.
                for x in [2, picture.width - 3] {
                    let rows = stride(from: 1, to: row, by: 2).filter {
                        !Pixels.close(picture.rgb(x: x, y: $0), picture.rgb(x: x, y: row), tolerance: 3)
                    }
                    XCTAssertEqual(rows, [], "\(label): at x \(x) the header is another shade in rows \(rows.prefix(6))…")
                }
            }
        }
    }

    func test_dictionary_bandOverTheIndexColumn_matchesTheRest() throws {
        // The wide rooms: Split View and folded have no index column.
        for room in Self.rooms where room.sizeClass == .regular {
            for theme in [AppTheme.mutedLila, .trueDark] {
                let hosted = try hostDictionary(room: room, theme: theme)
                defer { close(hosted.window) }
                let label = "dictionary-index-\(room.name)-\(theme.rawValue)"
                let index = try XCTUnwrap(indexList(in: hosted.window), "\(label): no index column")
                let article = try XCTUnwrap(articleList(in: hosted.window, room: room))
                let headerBottom = Self.headerBottom(of: article, in: hosted.window)
                scroll(index, by: 900)
                let picture = try pixels(hosted.window)
                try saveSnapshot(hosted.window, named: "\(label)-scrolled")
                // Under the title bar and the header, the band over the index column was lighter
                // than beside it. Compare the same rows on each side, clear of any control: the
                // header's bottom margin, and the window's top row.
                for row in [0, Int(headerBottom) - 4] {
                    let left = picture.rgb(x: 150, y: row), right = picture.rgb(x: 600, y: row)
                    XCTAssertTrue(Pixels.close(left, right, tolerance: 3), "\(label): row \(row) is \(left) over the index, \(right) beside it")
                }
            }
        }
    }

    func test_dictionary_articleHasRoomInsideItsCard() throws {
        for room in Self.rooms {
            let hosted = try hostDictionary(room: room, theme: .mutedLila)
            defer { close(hosted.window) }
            let label = "dictionary-\(room.name)"
            let leading = paneLeading(room: room, window: hosted.window)
            let topic = try XCTUnwrap(element(labelled: Self.dictionaryTopics[0], in: hosted.window), "\(label): no topic heading")
            // The row's 12 pt to the card, then the card's own padding (12 pt and up).
            XCTAssertGreaterThanOrEqual(frame(of: topic, in: hosted.window).minX - leading, 23, "\(label): the topic sits on the card's edge")
        }
    }

    func test_dictionary_openedTopic_backRowLinesUpWithTheCard() throws {
        let room = Self.rooms[0]
        let hosted = try hostDictionary(room: room, theme: .mutedLila)
        defer { close(hosted.window) }
        let row = try XCTUnwrap(element(labelled: "Tema 003", in: hosted.window), "no index row «Tema 003»")
        XCTAssertTrue(row.accessibilityActivate())
        // Opened: «Volver», and under it the topic's article, read from the module (its heading
        // is the index row's twin).
        spin(seconds: 4) { self.elements(labelled: "Tema 003", in: hosted.window).count >= 2 }
        let back = try XCTUnwrap(element(where: { $0.hasPrefix("Volver a") }, in: hosted.window), "the topic never opened")
        let leadingEdge = paneLeading(room: room, window: hosted.window)
        let heading = try XCTUnwrap(
            elements(labelled: "Tema 003", in: hosted.window).first { frame(of: $0, in: hosted.window).minX > leadingEdge },
            "the topic's article never came"
        )
        spin(seconds: 0.4)
        try saveSnapshot(hosted.window, named: "dictionary-full-opened")
        let picture = try pixels(hosted.window)
        let leading = Int(leadingEdge) + 2
        // The button spans its row, so find the chevron itself: the first thing drawn in the
        // row's middle, from the pane's edge in.
        let middle = Int(frame(of: back, in: hosted.window).midY)
        let canvas = picture.rgb(x: leading, y: middle)
        let chevron = try XCTUnwrap(
            (leading..<(leading + 80)).first { !Pixels.close(picture.rgb(x: $0, y: middle), canvas, tolerance: 30) },
            "nothing drawn in the «Volver» row"
        )
        // And the card's edge: the first thing drawn across the article, below its heading
        // (clear of the card's rounded corner).
        let body = Int(frame(of: heading, in: hosted.window).maxY) + 24
        let card = try XCTUnwrap(
            (leading..<(leading + 80)).first { !Pixels.close(picture.rgb(x: $0, y: body), canvas, tolerance: 3) },
            "no card under the heading"
        )
        XCTAssertGreaterThanOrEqual(chevron - leading, 9, "«Volver» sits on the pane's edge (\(chevron - leading) pt in)")
        XCTAssertLessThanOrEqual(abs(chevron - card), 4, "«Volver» starts at x \(chevron), the card at x \(card)")
    }

    /// The index stands at the article that opened: at «huerto» for "garden", which would go before «Gareb».
    func test_dictionary_theIndexStandsAtTheWordOfTheInterlinear() throws {
        let room = Self.rooms[0]
        let hosted = try hostDictionary(room: room, theme: .mutedLila, there: "tema 077")
        defer { close(hosted.window) }
        spin(seconds: 4) { self.element(labelled: "Tema 077", in: hosted.window) != nil }
        let row = try XCTUnwrap(element(labelled: "Tema 077", in: hosted.window), "its row is not in view")
        XCTAssertTrue(row.accessibilityTraits.contains(.selected))
        XCTAssertNil(element(where: { $0.hasPrefix("Aquí iría") }, in: hosted.window))
    }

    /// In Vine, whose articles are under the numbers, at the number.
    func test_dictionary_theIndexStandsAtTheNumberThatOpened() throws {
        let hosted = try hostDictionary(room: Self.rooms[0], theme: .mutedLila, number: "G77")
        defer { close(hosted.window) }
        func row() -> NSObject? { elements(labelled: "G77", in: hosted.window).first { $0.accessibilityTraits.contains(.selected) } }
        spin(seconds: 4) { row() != nil }
        XCTAssertNotNil(row(), "its row is not in view, or not marked")
        XCTAssertNil(element(where: { $0.hasPrefix("Aquí iría") }, in: hosted.window))
    }

    /// Kevin's second picture: the title bar gone (the app hides it while reading), and the
    /// article showing above the header, under the status bar, as well as through it.
    func test_dictionary_withoutItsTitleBar_theHeaderStillHidesTheArticle() throws {
        for room in Self.rooms {
            let hosted = try hostDictionary(room: room, theme: .mutedLila)
            defer { close(hosted.window) }
            let label = "dictionary-\(room.name)-nobar"
            let controller = try XCTUnwrap(hosted.window.rootViewController)
            let navigation = try XCTUnwrap(Self.navigationController(under: controller), "\(label): no navigation controller")
            // Under the status bar's band (the room's top inset) the header comes next.
            navigation.setNavigationBarHidden(true, animated: false)
            spin(seconds: 0.8)
            XCTAssertTrue(navigation.isNavigationBarHidden, "\(label): the title bar came back, so this proves nothing")
            let article = try XCTUnwrap(articleList(in: hosted.window, room: room), "\(label): no article list")
            try assertHeaderHidesWhatScrollsUnder(article, in: hosted.window, label: label)
        }
    }

    // MARK: Comentarios

    func test_commentary_headerHidesTheNote_andTheNoteHasRoom() throws {
        for room in Self.rooms {
            let hosted = try hostCommentary(room: room, theme: .mutedLila)
            defer { close(hosted.window) }
            let label = "commentary-\(room.name)"
            let list = try XCTUnwrap(articleList(in: hosted.window, room: room, columns: false), "\(label): no notes")
            let headerBottom = Self.headerBottom(of: list, in: hosted.window)
            let heading = try XCTUnwrap(element(labelled: "Nota uno", in: hosted.window), "\(label): no note heading")
            let leading = leadingInset(hosted.window)
            XCTAssertGreaterThanOrEqual(frame(of: heading, in: hosted.window).minX - leading, 23, "\(label): the note sits on its card's edge")

            let before = try pixels(hosted.window)
            try saveSnapshot(hosted.window, named: "\(label)-top")
            scroll(list, by: 260)
            let after = try pixels(hosted.window)
            try saveSnapshot(hosted.window, named: "\(label)-scrolled")
            XCTAssertGreaterThan(before.changes(to: after, x: 0..<after.width, y: Int(headerBottom.rounded(.up))..<after.height).count, 0)
            let band = before.changes(to: after, x: 0..<after.width, y: 0..<Int(headerBottom - 1))
            XCTAssertEqual(band.count, 0, "\(label): the note shows in the header or above it (\(band.description))")
            let off = after.columnsDiffering(fromColumn: after.width / 2, row: Int(headerBottom) - 4, tolerance: 3)
            XCTAssertEqual(off.count, 0, "\(label): the header changes colour across its bottom margin at x \(off.prefix(6))…")
        }
    }

    // MARK: Léxicos

    func test_lexicon_headerIsOneColour_edgeToEdge() throws {
        for room in Self.rooms {
            let hosted = try host(LexiconView(), room: room, theme: .mutedLila, session: StudySession(), store: ModuleStore())
            defer { close(hosted.window) }
            spin(seconds: 1.2)
            let label = "lexicon-\(room.name)"
            try saveSnapshot(hosted.window, named: label)
            let field = try XCTUnwrap(textFields(in: hosted.window).first, "\(label): no search field")
            // Under the field's capsule (8 pt) is the header's bottom margin (10 pt).
            let row = Int(field.convert(field.bounds, to: hosted.window).maxY + 8 + 5)
            let picture = try pixels(hosted.window)
            let off = picture.columnsDiffering(fromColumn: picture.width / 2, row: row, tolerance: 3)
            XCTAssertEqual(off.count, 0, "\(label): the header changes colour across row \(row) at x \(off.prefix(6))…")
            for x in [2, picture.width - 3] {
                XCTAssertTrue(
                    Pixels.close(picture.rgb(x: x, y: 1), picture.rgb(x: x, y: row), tolerance: 3),
                    "\(label): at x \(x) the window's top row (\(picture.rgb(x: x, y: 1))) is not the header's colour (\(picture.rgb(x: x, y: row)))"
                )
            }
        }
    }

    // MARK: One row, full screen

    /// Kevin, 2026-12-13, on the Duo held sideways: "trim this down bc there's a lot of space
    /// being wasted". The title bar held only the title, the module pill had a row to itself
    /// and the search (or the Versículo/Capítulo/Libro chips) another: about 170 pt of the
    /// screen's 669. Full screen, the title, the pill and the tools share one row now, right
    /// under the status bar's band.
    func test_fullScreen_titlePillAndToolsShareOneRow() throws {
        let room = Self.rooms[0]
        for tab in StudyTab.allCases {
            let hosted = try host(tab, room: room)
            defer { close(hosted.window) }
            let label = "\(tab.title)-\(room.name)"
            try saveSnapshot(hosted.window, named: "\(label)-one-row")
            let controller = try XCTUnwrap(hosted.window.rootViewController)
            let navigation = try XCTUnwrap(Self.navigationController(under: controller), "\(label): no navigation controller")
            XCTAssertTrue(navigation.isNavigationBarHidden, "\(label): the title bar still takes a row of its own")

            let pill = try pillFrame(tab, in: hosted.window)
            let tools = try toolsFrame(tab, in: hosted.window)
            XCTAssertEqual(tools.midY, pill.midY, accuracy: 4, "\(label): the tools (\(tools)) are not on the pill's row (\(pill))")
            // The title starts the row. (The walk through the accessibility tree doesn't skip
            // hidden views, so the hidden title bar's title may be among these: the row's is
            // told apart by where it stands.)
            let titles = elements(labelled: tab.title, in: hosted.window).map { frame(of: $0, in: hosted.window) }
            let title = titles.first { abs($0.midY - pill.midY) <= 4 && $0.maxX <= pill.minX + 1 }
            XCTAssertNotNil(title, "\(label): no title before the pill on its row (titles at \(titles), pill at \(pill))")
            // From margin to margin: the title at the left, the last tool at the right.
            let trailing = room.size.width - room.insets.right - 12
            XCTAssertEqual(title?.minX ?? -1, leadingInset(hosted.window) + 12, accuracy: 1, "\(label): the row doesn't start at the margin")
            let last = try lastToolFrame(tab, onRowOf: pill, in: hosted.window)
            XCTAssertEqual(last.maxX, trailing, accuracy: 1, "\(label): the row ends at x \(last.maxX), not at the margin (\(trailing))")
            // Under the status bar's band: the row and its margins, nothing more...
            let rowBottom = max(pill.maxY, tools.maxY)
            XCTAssertLessThanOrEqual(rowBottom, room.insets.top + 52, "\(label): the controls end too low")
            // ...but Diccionarios' context banner («Juan 3:16 · «prueba»»): under the row, so
            // the title stays on top.
            var headerEnd = room.insets.top + 64
            if tab == .dictionary {
                let clear = try XCTUnwrap(element(labelled: "Limpiar selección", in: hosted.window), "\(label): no banner, so its place goes unchecked")
                let banner = frame(of: clear, in: hosted.window)
                XCTAssertGreaterThan(banner.minY, rowBottom, "\(label): the banner is not under the row")
                headerEnd = banner.maxY + 12
            }
            if tab != .lexicon {
                let list = try XCTUnwrap(articleList(in: hosted.window, room: room, columns: tab == .dictionary), "\(label): no list")
                XCTAssertLessThanOrEqual(Self.headerBottom(of: list, in: hosted.window), headerEnd, "\(label): the header is still tall")
            }
        }
    }

    /// In the app the tabs sit in a TabView whose own modifier (`espadaChromeVisibility`, the
    /// Bible's hide-while-reading) also sets the title bar's visibility: the tab's choice to
    /// hide it must still win there.
    func test_fullScreen_insideTheTabView_theTitleBarStaysHidden() throws {
        let room = Self.rooms[0]
        let chrome = ChromeScrollController()
        let tabs = TabView {
            LexiconView()
                .tabItem { Label("Léxico", systemImage: "character.book.closed") }
        }
        .espadaChromeVisibility(chrome)
        let hosted = try host(tabs, room: room, theme: .mutedLila, session: StudySession(), store: ModuleStore(), checkInsets: false)
        defer { close(hosted.window) }
        spin(seconds: 1.2)
        try saveSnapshot(hosted.window, named: "lexicon-tabview-full")
        let controller = try XCTUnwrap(hosted.window.rootViewController)
        let navigation = try XCTUnwrap(Self.navigationController(under: controller), "no navigation controller in the TabView")
        XCTAssertTrue(navigation.isNavigationBarHidden, "inside the TabView the title bar came back")
    }

    /// Upright (and on the iPad, and a Max iPhone held sideways) the window is regular too, so
    /// the pill and the tools share one row; but the title bar stays, over the row, and the
    /// context banner above the row, as in two rows.
    func test_upright_keepsItsTitleBar_overOneRow() throws {
        let room = try XCTUnwrap(Self.rooms.first { $0.name == "upright" })
        for tab in StudyTab.allCases {
            let hosted = try host(tab, room: room)
            defer { close(hosted.window) }
            let label = "\(tab.title)-\(room.name)"
            try saveSnapshot(hosted.window, named: "\(label)-one-row")
            let controller = try XCTUnwrap(hosted.window.rootViewController)
            let navigation = try XCTUnwrap(Self.navigationController(under: controller), "\(label): no navigation controller")
            XCTAssertFalse(navigation.isNavigationBarHidden, "\(label): the title bar is gone")
            let bar = navigation.navigationBar.convert(navigation.navigationBar.bounds, to: hosted.window)

            let pill = try pillFrame(tab, in: hosted.window)
            let tools = try toolsFrame(tab, in: hosted.window)
            XCTAssertEqual(tools.midY, pill.midY, accuracy: 4, "\(label): the tools (\(tools)) are not on the pill's row (\(pill))")
            let rowTop = min(pill.minY, tools.minY)
            XCTAssertGreaterThanOrEqual(rowTop, bar.maxY, "\(label): the row (from y \(rowTop)) is not under the title bar (to y \(bar.maxY))")
            // The title is the bar's: none starts the row.
            let titles = elements(labelled: tab.title, in: hosted.window).map { frame(of: $0, in: hosted.window) }
            XCTAssertFalse(titles.contains { abs($0.midY - pill.midY) <= 4 }, "\(label): a title in the row as well as in the bar")
            // From margin to margin: the pill at the left, the last tool at the right.
            XCTAssertEqual(pill.minX, leadingInset(hosted.window) + 12, accuracy: 1, "\(label): the row doesn't start at the margin")
            let last = try lastToolFrame(tab, onRowOf: pill, in: hosted.window)
            let trailing = room.size.width - room.insets.right - 12
            XCTAssertEqual(last.maxX, trailing, accuracy: 1, "\(label): the row ends at x \(last.maxX), not at the margin (\(trailing))")
            if tab == .dictionary {
                let clear = try XCTUnwrap(element(labelled: "Limpiar selección", in: hosted.window), "\(label): no banner, so its place goes unchecked")
                XCTAssertLessThan(frame(of: clear, in: hosted.window).maxY, rowTop, "\(label): the banner is not above the row")
            }
        }
    }

    /// The window's shape as the app's root hands it down, changed while a screen is up.
    private final class WindowShape: ObservableObject {
        @Published var sizeClass: UserInterfaceSizeClass = .regular
        @Published var sideways = true
    }

    private struct ShapedWindow: View {
        @ObservedObject var shape: WindowShape
        let screen: AnyView
        var body: some View {
            screen
                .environment(\.horizontalSizeClass, shape.sizeClass)
                .environment(\.espadaWideWindow, shape.sizeClass == .regular)
                .environment(\.espadaSidewaysWindow, shape.sideways)
        }
    }

    /// Turning the Duo upright, opening Split View or folding it changes the header's
    /// arrangement on a screen already up. The search stays the same field, with its focus and
    /// its text (the arrangements share one `AnyLayout`), and the title bar comes back when
    /// the title leaves the row, and goes again when it returns. Narrowed mid-search, the
    /// index comes up under the search, as when the search is tapped in a narrow window.
    func test_turningAndFolding_keepTheSearch_andTheTitleBarFollows() throws {
        let steps: [(name: String, sizeClass: UserInterfaceSizeClass, sideways: Bool)] = [
            ("upright", .regular, false), ("split", .compact, false), ("full", .regular, true),
        ]
        for tab in [StudyTab.dictionary, .lexicon] {
            let shape = WindowShape()
            let screen = tab == .dictionary ? AnyView(DictionaryView()) : AnyView(LexiconView())
            let hosted = try host(
                ShapedWindow(shape: shape, screen: screen),
                room: Self.rooms[0], theme: .mutedLila, session: StudySession(), store: ModuleStore()
            )
            defer { close(hosted.window) }
            spin(seconds: 1.2)
            let controller = try XCTUnwrap(hosted.window.rootViewController)
            func barHidden() -> Bool? { Self.navigationController(under: controller)?.isNavigationBarHidden }
            XCTAssertEqual(barHidden(), true, "\(tab.title)-full: the title bar shows")

            hosted.window.makeKey()
            let field = try XCTUnwrap(textFields(in: hosted.window).first, "\(tab.title): no search field")
            XCTAssertTrue(field.becomeFirstResponder(), "\(tab.title): the search would not take the focus")
            field.insertText("prue")
            spin(seconds: 0.6)
            XCTAssertEqual(field.text, "prue", "\(tab.title): typing didn't reach the search")
            for step in steps {
                shape.sizeClass = step.sizeClass
                shape.sideways = step.sideways
                spin(seconds: 1)
                let label = "\(tab.title)-\(step.name)"
                XCTAssertTrue(textFields(in: hosted.window).contains { $0 === field }, "\(label): the search field was built anew")
                XCTAssertTrue(field.isFirstResponder, "\(label): the search lost the focus")
                XCTAssertEqual(field.text, "prue", "\(label): the search lost its text")
                XCTAssertEqual(barHidden(), step.sizeClass == .regular && step.sideways, "\(label): the title bar")
                // The step really reached the screen: narrow windows have «Índice» and two rows.
                let compact = step.sizeClass == .compact
                XCTAssertEqual(element(labelled: "Índice de temas", in: hosted.window) != nil, compact, "\(label): «Índice»")
                XCTAssertEqual(element(labelled: "Cancelar", in: hosted.window) != nil, compact, "\(label): the index under the search")
                let pill = try pillFrame(tab, in: hosted.window)
                let search = field.convert(field.bounds, to: hosted.window)
                if compact {
                    XCTAssertGreaterThan(search.minY, pill.maxY, "\(label): the search under the pill")
                } else {
                    XCTAssertEqual(search.midY, pill.midY, accuracy: 4, "\(label): the search on the pill's row")
                }
            }
            field.resignFirstResponder()
        }
    }

    /// Comentarios' notes swap between «Cargando…», the empty state and the list on every
    /// reload. The header stays the same view through that, so a module picker opened while
    /// the notes load is still open when they arrive.
    func test_commentary_reloading_keepsTheModulePickerOpen() throws {
        let hosted = try hostCommentary(room: Self.rooms[0], theme: .mutedLila)
        defer { close(hosted.window) }
        func sheet() -> UIViewController? { hosted.window.rootViewController?.presentedViewController }
        defer {
            sheet()?.dismiss(animated: false)
            spin(seconds: 0.3)
        }
        hosted.window.makeKey()
        let pill = try XCTUnwrap(
            element(where: { $0.hasPrefix(StudyTab.commentary.pillTitle + ":") }, in: hosted.window), "no module pill"
        )
        XCTAssertTrue(pill.accessibilityActivate(), "the pill took no action")
        spin(seconds: 2) { sheet() != nil }
        XCTAssertNotNil(sheet(), "the module picker didn't open")
        for loading in [true, false] {
            hosted.session.isLoadingCommentary = loading
            spin(seconds: 1)
            XCTAssertNotNil(sheet(), "the module picker closed as «Cargando…» \(loading ? "came" : "went")")
        }
    }

    /// Split View and folded keep their title bar and both rows: the pill on its own, the
    /// tools under it, each where it stood before (measured on the old header, 2026-12-13).
    func test_narrowRooms_keepTheTitleBarAndTwoRows() throws {
        // The pill's and the tools' frames: x, y, width, height.
        let before: [String: (pill: CGRect, tools: CGRect)] = [
            "Diccionarios-split": (CGRect(x: 96, y: 133.667, width: 188.333, height: 31.333), CGRect(x: 136.333, y: 187.333, width: 205.333, height: 22)),
            "Comentarios-split": (CGRect(x: 96, y: 90, width: 190.667, height: 31.333), CGRect(x: 96, y: 129.333, width: 74.667, height: 26.333)),
            "Léxicos-split": (CGRect(x: 96, y: 96.333, width: 151.333, height: 31.333), CGRect(x: 135.667, y: 150, width: 233.667, height: 22)),
            "Diccionarios-phone": (CGRect(x: 12, y: 163.667, width: 188.333, height: 31.333), CGRect(x: 52.333, y: 217.333, width: 286.333, height: 22)),
            "Comentarios-phone": (CGRect(x: 12, y: 120, width: 190.667, height: 31.333), CGRect(x: 12, y: 159.333, width: 74.667, height: 26.333)),
            "Léxicos-phone": (CGRect(x: 12, y: 126.333, width: 151.333, height: 31.333), CGRect(x: 51.667, y: 180, width: 314.667, height: 22)),
        ]
        for room in Self.rooms where room.sizeClass == .compact {
            for tab in StudyTab.allCases {
                let hosted = try host(tab, room: room)
                defer { close(hosted.window) }
                let label = "\(tab.title)-\(room.name)"
                let controller = try XCTUnwrap(hosted.window.rootViewController)
                let navigation = try XCTUnwrap(Self.navigationController(under: controller), "\(label): no navigation controller")
                XCTAssertFalse(navigation.isNavigationBarHidden, "\(label): the title bar is gone")
                let pill = try pillFrame(tab, in: hosted.window)
                let tools = try toolsFrame(tab, in: hosted.window)
                XCTAssertGreaterThan(tools.minY, pill.maxY, "\(label): the tools left the row under the pill")
                let old = try XCTUnwrap(before[label], "\(label): no measurement from before")
                for (name, now, was) in [("pill", pill, old.pill), ("tools", tools, old.tools)] {
                    let moved = [now.minX - was.minX, now.minY - was.minY, now.width - was.width, now.height - was.height]
                    XCTAssertTrue(moved.allSatisfy { abs($0) < 0.5 }, "\(label): the \(name) moved from \(was) to \(now)")
                }
                // Under the tools, the header's bottom margin, 10 pt as in the old header (the
                // search's capsule reaches 8 pt below its field; the chips fill their row).
                if tab != .lexicon {
                    let list = try XCTUnwrap(articleList(in: hosted.window, room: room, columns: false), "\(label): no list")
                    let rowBottom = tab == .commentary ? tools.maxY : tools.maxY + 8
                    XCTAssertEqual(Self.headerBottom(of: list, in: hosted.window), rowBottom + 10, accuracy: 0.5, "\(label): the header's bottom margin changed")
                }
                // «Índice» ends the pill's row, at the right margin, as before.
                if tab != .commentary {
                    let index = try XCTUnwrap(element(labelled: "Índice de temas", in: hosted.window), "\(label): no «Índice»")
                    let button = frame(of: index, in: hosted.window)
                    XCTAssertEqual(button.midY, pill.midY, accuracy: 1, "\(label): «Índice» left the pill's row")
                    XCTAssertEqual(button.maxX, room.size.width - room.insets.right - 12, accuracy: 1, "\(label): «Índice» is off the right margin")
                }
            }
        }
    }

    /// A long module name gives way in the one row: the pill shortens its name, to no less
    /// than a good part of it, and the search keeps its room, «Buscar» whole beside it. A
    /// short name shows whole.
    func test_oneRow_longModuleNameGivesWay_shortOneShowsWhole() throws {
        let room = Self.rooms[0]
        let names = ["Diccionario de prueba con un título muy largo, más que el de cualquier módulo real", "DPrueba"]
        for name in names {
            let module = ModuleInfo(
                path: "/prueba/\(name.count).dcti", filename: "\(name.count).dcti", title: name, abbreviation: "",
                kind: .dictionary, encrypted: false, hasStrongs: false, version: 1
            )
            let pill = ModulePickerMenu(title: "Diccionario", kind: .dictionary, modules: [module], selectedPath: module.path) { _ in }
            let ideal = UIHostingController(rootView: pill.environment(ThemeManager()))
                .sizeThatFits(in: CGSize(width: 2000, height: 200))
            // The dictionary tab's row (`DictionaryView`), with this pill.
            let header = StudyHeader(layout: .oneRowWithTitle, title: "Diccionarios") {
                EmptyView()
            } pill: {
                pill
            } accessory: {
                EmptyView()
            } tools: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    TextField("Palabra / tema…", text: .constant(""))
                }
                .espadaSearchFieldCapsule()
                Button("Buscar") {}
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
            }
            let hosted = try host(
                header.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top),
                room: room, theme: .mutedLila, session: StudySession(), store: ModuleStore()
            )
            defer { close(hosted.window) }
            let label = name.count > 20 ? "long" : "short"
            try saveSnapshot(hosted.window, named: "one-row-\(label)-name")
            let shown = try pillFrame(.dictionary, in: hosted.window)
            let field = try toolsFrame(.dictionary, in: hosted.window)
            let search = try XCTUnwrap(element(labelled: "Buscar", in: hosted.window), "\(label): no «Buscar»")
            let buscar = frame(of: search, in: hosted.window)
            if label == "long" {
                XCTAssertLessThan(shown.width, ideal.width - 40, "\(label): the pill did not give way (\(shown.width) of \(ideal.width))")
                XCTAssertGreaterThanOrEqual(shown.width, 240, "\(label): the pill gave too much way")
            } else {
                XCTAssertEqual(shown.width, ideal.width, accuracy: 1, "\(label): the pill is cut")
            }
            XCTAssertLessThan(shown.maxX, field.minX, "\(label): the pill runs into the search")
            XCTAssertGreaterThanOrEqual(field.width, 200, "\(label): the search field is squeezed")
            XCTAssertEqual(buscar.midY, field.midY, accuracy: 4, "\(label): «Buscar» left the row")
            // From margin to margin, whatever the name: the title at the left, «Buscar» at the
            // right (not a row centred with room to spare at both ends).
            let title = try XCTUnwrap(element(labelled: "Diccionarios", in: hosted.window), "\(label): no title")
            XCTAssertEqual(frame(of: title, in: hosted.window).minX, leadingInset(hosted.window) + 12, accuracy: 1, "\(label): the row doesn't start at the margin")
            XCTAssertEqual(buscar.maxX, room.size.width - room.insets.right - 12, accuracy: 1, "\(label): «Buscar» is off the right margin")
        }
    }

    /// Whatever stands over the search, «Buscar» keeps its size. Under a line of two rows it shrank to
    /// the least it may: rounding left it a hair less height than it asked for.
    func test_underALineOfTwoRows_theSearchKeepsItsSize() throws {
        let room = try XCTUnwrap(Self.rooms.first { $0.name == "phone" })
        var sizes: [CGSize] = [], heights: [CGFloat] = []
        for text in ["Juan 3:1", "Juan 3:1 · «un hombre» → G444 ἄνθρωπος (ándsropos) · «no puede ser apagado»"] {
            let header = StudyHeader(layout: .twoRows, title: "Léxicos") {
                ContextBanner(text: text, strip: false) {}
            } pill: {
                Text("Multiléxico").padding(6)
            } accessory: {
                EmptyView()
            } tools: {
                TextField("Número Strong", text: .constant("G444")).espadaSearchFieldCapsule()
                Button("Buscar") {}.buttonStyle(.espadaSolidSmall)
            }
            let hosted = try host(
                List { Text(text) }.safeAreaInset(edge: .top, spacing: 0) { header },
                room: room, theme: .mutedLila, session: StudySession(), store: ModuleStore()
            )
            defer { close(hosted.window) }
            sizes.append(frame(of: try XCTUnwrap(element(labelled: "Buscar", in: hosted.window)), in: hosted.window).size)
            heights.append(frame(of: try XCTUnwrap(element(labelled: text, in: hosted.window)), in: hosted.window).height)
        }
        XCTAssertGreaterThan(heights[1], heights[0] + 10, "the second one takes two rows")
        XCTAssertEqual(sizes[1].width, sizes[0].width, accuracy: 0.5)
        XCTAssertEqual(sizes[1].height, sizes[0].height, accuracy: 0.5)
    }

    /// Which header each window gets (`StudyHeaderLayout`).
    func test_layoutRule() {
        func layout(
            _ horizontal: UserInterfaceSizeClass, type: DynamicTypeSize = .large, wide: Bool, sideways: Bool, pad: Bool = false
        ) -> StudyHeaderLayout {
            StudyHeaderLayout(horizontalSizeClass: horizontal, dynamicTypeSize: type, wideWindow: wide, sideways: sideways, isPad: pad)
        }
        // The Duo held sideways, full screen: the title in the row, no title bar.
        XCTAssertEqual(layout(.regular, wide: true, sideways: true), .oneRowWithTitle)
        // Upright the Duo keeps its title bar, as the Bible keeps its book to sideways.
        XCTAssertEqual(layout(.regular, wide: true, sideways: false), .oneRow)
        // So do the iPad, and a Pro Max on its side (regular × compact: not a wide window).
        XCTAssertEqual(layout(.regular, wide: true, sideways: true, pad: true), .oneRow)
        XCTAssertEqual(layout(.regular, wide: false, sideways: true), .oneRow)
        // Narrow (Split View, folded, an iPhone upright): two rows, as before.
        XCTAssertEqual(layout(.compact, wide: true, sideways: true), .twoRows)
        XCTAssertEqual(layout(.compact, wide: false, sideways: false), .twoRows)
        // The accessibility text sizes need two rows' room; the largest others fit in one.
        XCTAssertEqual(layout(.regular, type: .accessibility1, wide: true, sideways: true), .twoRows)
        XCTAssertEqual(layout(.regular, type: .xxxLarge, wide: true, sideways: true), .oneRowWithTitle)
    }

    // MARK: Hosting

    private enum StudyTab: CaseIterable {
        case dictionary, commentary, lexicon

        /// The tab's title, in the title bar or at the start of the header's row.
        var title: String {
            switch self {
            case .dictionary: "Diccionarios"
            case .commentary: "Comentarios"
            case .lexicon: "Léxicos"
            }
        }

        /// The module pill's own title, which starts its accessibility label.
        var pillTitle: String {
            switch self {
            case .dictionary: "Diccionario"
            case .commentary: "Comentario"
            case .lexicon: "Léxico"
            }
        }
    }

    private func host(_ tab: StudyTab, room: Room) throws -> Hosted {
        switch tab {
        case .dictionary:
            return try hostDictionary(room: room, theme: .mutedLila)
        case .commentary:
            return try hostCommentary(room: room, theme: .mutedLila)
        case .lexicon:
            let hosted = try host(LexiconView(), room: room, theme: .mutedLila, session: StudySession(), store: ModuleStore())
            spin(seconds: 1.2)
            return hosted
        }
    }

    func test_searching_putsTheKeyboardAway() throws {
        // «Buscar» left it up beside the index column: on the open Duo it covered the definition
        // just looked up. (The keyboard's own key always closed it.)
        try keepingSettings {
            for room in Self.rooms where room.name == "full" || room.name == "split" {
                for (tab, query) in [(StudyTab.lexicon, "G26"), (.dictionary, "Segundo lugar")] {
                    let hosted = try host(tab, room: room)
                    defer { close(hosted.window) }
                    let what = "\(tab), \(room.name)"
                    hosted.window.makeKeyAndVisible()
                    func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                    let field = try XCTUnwrap(all(hosted.window).compactMap { $0 as? UITextField }.first, what)
                    XCTAssertTrue(field.becomeFirstResponder(), what)
                    spin(seconds: 0.5)
                    field.insertText(query)
                    spin(seconds: 0.5)
                    XCTAssertTrue(field.isFirstResponder, "\(what): still typing")
                    XCTAssertTrue(try XCTUnwrap(element(labelled: "Buscar", in: hosted.window), what).accessibilityActivate())
                    spin(seconds: 3) { !field.isFirstResponder }
                    XCTAssertFalse(field.isFirstResponder, "\(what): the keyboard is still up")
                }
            }
        }
    }

    /// The index of numbers that the app keeps is put back afterwards.
    private func keepingTheIndex(_ body: () throws -> Void) throws {
        let index = StrongIndex.defaultURL()
        let files = ["", "-wal", "-shm"].map { URL(fileURLWithPath: index.path + $0) }
        let aside = tempDir.appendingPathComponent("index", isDirectory: true)
        try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        for file in files where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.moveItem(at: file, to: aside.appendingPathComponent(file.lastPathComponent))
        }
        defer {
            for file in files {
                try? FileManager.default.removeItem(at: file)
                try? FileManager.default.moveItem(at: aside.appendingPathComponent(file.lastPathComponent), to: file)
            }
        }
        try body()
    }

    /// An invented interlinear of one chapter in the library, so that the index of numbers has something to say.
    private func withInterlinear(_ verses: [String], _ body: (ModuleStore) throws -> Void) throws {
        let store = ModuleStore()
        let module = store.modulesDirectory.appendingPathComponent("Prueba interlineal \(UUID().uuidString).bbli")
        defer { try? FileManager.default.removeItem(at: module) }
        try DatabaseQueue(path: module.path).write { db in
            try db.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Version INT, Strong INT)")
            try db.execute(sql: "INSERT INTO Details VALUES ('Interlineal de prueba', 'PRB+', 1, 1)")
            try db.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            for (i, verse) in verses.enumerated() {
                try db.execute(sql: "INSERT INTO Bible VALUES (1, 1, ?, ?)", arguments: [i + 1, verse])
            }
        }
        var found = false
        Task {
            await store.rescan()
            found = true
        }
        spin(seconds: 10) { found }
        try body(store)
    }

    func test_lexiconVerses_openUnderTheirButton_whereThereIsRoom() throws {
        // On the inner display they came up from the foot of the screen, far from what opens them.
        try keepingTheIndex {
            for room in Self.rooms where ["full", "phone"].contains(room.name) {
                try withInterlinear(Array(repeating: "<num>H430</num> <blu>prueba</blu>", count: 12)) { store in
                    try checkTheVersesPanel(in: room, store: store)
                }
            }
        }
    }

    private func checkTheVersesPanel(in room: Room, store: ModuleStore) throws {
        let session = StudySession()
        session.store = store
        session.selectedWord = "prueba"
        session.strongCode = "H430"
        let hosted = try host(LexiconView(), room: room, theme: .mutedLila, session: session, store: store)
        defer { close(hosted.window) }
        session.lexiconEntry = DictEntry(topic: "H430", plain: Self.placeholder(words: 40, seed: 3), html: "")
        // (So small an index is ready within one frame, too fast for the screen to be told of
        // each step; a real one takes seconds.)
        spin(seconds: 8) { if case .ready = store.strongIndexState { true } else { false } }
        session.reloadConcordance(from: store)
        spin(seconds: 8) { element(labelled: "Aparece en 12 versículos", in: hosted.window) != nil }
        spin(seconds: 0.6)
        try saveSnapshot(hosted.window, named: "lexicon-verses-\(room.name)-before")
        let button = try XCTUnwrap(element(labelled: "Aparece en 12 versículos", in: hosted.window), "\(room.name): \(store.strongIndexState), \(session.concordanceTotal)")
        let place = frame(of: button, in: hosted.window)
        XCTAssertTrue(button.accessibilityActivate())
        spin(seconds: 4) { hosted.window.rootViewController?.presentedViewController != nil }
        spin(seconds: 0.8)
        try saveSnapshot(hosted.window, named: "lexicon-verses-\(room.name)")
        let panel = try XCTUnwrap(hosted.window.rootViewController?.presentedViewController, room.name)
        let beside = room.sizeClass == .regular
        XCTAssertEqual(panel.modalPresentationStyle == .popover, beside, "\(room.name): beside its button where there is room, a sheet elsewhere")
        guard beside else { return }
        let anchor = try XCTUnwrap(panel.popoverPresentationController)
        let points = try XCTUnwrap(anchor.sourceView).convert(anchor.sourceRect, to: hosted.window)
        XCTAssertTrue(points.insetBy(dx: -8, dy: -8).contains(CGPoint(x: place.midX, y: place.midY)), "\(room.name): at its button, \(points) and \(place)")
    }

    func test_aWordInsideAnEntry_opensTheNumberItHasThere() throws {
        // «רָעָה» is most often «mal», H7451, and opened that everywhere. In the entry of H7462 it is «apacentar»:
        // after a tap in the text, from the index, in a dictionary with numbers, and in the panel over the text. And
        // with a number behind it, that one.
        let bad = "<heb>רָעָה</heb>1 <num>H7451</num>:NCcSFN <blu>mal</blu>", feed = "<heb>רָעָה</heb>1 <num>H7462</num>:VqAsSM3 <blu>apacentó</blu>"
        let words = Array(repeating: "רָעָה", count: 120).joined(separator: ", ")
        let modules = ["Lexicon", "Dictionary"].map { ($0, tempDir.appendingPathComponent("prueba.\($0)").path) }
        for (table, path) in modules {
            try DatabaseQueue(path: path).write { db in
                try db.execute(sql: "CREATE TABLE \(table) (Topic TEXT, Definition TEXT)")
                try db.execute(sql: "INSERT INTO \(table) VALUES ('H7462', ?), ('H7489', ?)", arguments: [words, words])
            }
        }
        let tabs = [("lexicon", AnyView(LexiconView())), ("dictionary", AnyView(DictionaryView()))]
        let full = try XCTUnwrap(Self.rooms.first { $0.name == "full" }), phone = try XCTUnwrap(Self.rooms.first { $0.name == "phone" })
        try keepingTheIndex {
            try withInterlinear([bad, bad, feed]) { store in
                store.ensureStrongIndex(interlinearPath: store.modules(of: .bible).first { $0.displayName.contains("prueba") || $0.filename.contains("Prueba") }?.path)
                spin(seconds: 8) { if case .ready = store.strongIndexState { true } else { false } }
                XCTAssertEqual(store.strong(forOriginalForm: "רָעָה", printed: nil, entry: nil), "H7451")

                for (name, tab) in tabs {
                    @MainActor func opened(_ topic: String, _ text: String) throws -> StudyPeek? {
                        let session = StudySession()
                        session.store = store
                        let hosted = try host(tab, room: phone, theme: .mutedLila, session: session, store: store)
                        defer { close(hosted.window) }
                        let entry = DictEntry(topic: topic, plain: text, html: "")
                        session.lexiconEntry = entry
                        session.dictionaryResults = [entry]
                        try touchAWord(in: hosted.window) { session.activePeek != nil }
                        return session.activePeek
                    }
                    XCTAssertEqual(try opened("H7462", words), .strong("H7462"), "\(name): in its entry")
                    XCTAssertEqual(try opened("H7489", words), .strong("H7451"), "\(name): in one whose number it never has")
                    XCTAssertEqual(try opened("H7489", words.replacingOccurrences(of: ",", with: " H7462,")), .strong("H7462"), "\(name): with its number")

                    // From the index beside it.
                    let session = StudySession()
                    session.store = store
                    session.activeLexiconPath = modules[0].1
                    session.activeDictionaryPath = modules[1].1
                    let hosted = try host(tab, room: full, theme: .mutedLila, session: session, store: store)
                    defer { close(hosted.window) }
                    spin(seconds: 6) { element(where: { $0.hasPrefix("H7462") }, in: hosted.window) != nil }
                    XCTAssertTrue(try XCTUnwrap(element(where: { $0.hasPrefix("H7462") }, in: hosted.window), name).accessibilityActivate())
                    try touchAWord(in: hosted.window) { session.activePeek != nil }
                    XCTAssertEqual(session.activePeek, .strong("H7462"), "\(name): opened from the index")
                }

                // In the panel.
                var link: StudyLink?
                let session = StudySession()
                session.store = store
                session.activeLexiconPath = modules[0].1
                let panel = NavigationStack { StudyPeekView(peek: .strong("H7462"), onLink: { link = $0 }, onLeave: {}) }
                let over = try host(panel, room: phone, theme: .mutedLila, session: session, store: store)
                defer { close(over.window) }
                try touchAWord(in: over.window) { link != nil }
                XCTAssertEqual(link, .strong("H7462"), "in the panel")
            }
        }
    }

    func test_thePlaceInAnArticle_isKept_whileTheReaderGoesToAVerse() throws {
        // Each verse gone to read both articles again, one opened from the article itself as well, and after the
        // spinner they began at the top. So did Diccionario's when one of its numbers was opened in Léxico.
        let modules = [("Lexicon", ["H7451", "H7462"]), ("Dictionary", ["Prueba", "Otra"])].map { table, topics in
            (table: table, topics: topics, path: tempDir.appendingPathComponent("lugar.\(table)").path)
        }
        for module in modules {
            try DatabaseQueue(path: module.path).write { db in
                try db.execute(sql: "CREATE TABLE \(module.table) (Topic TEXT, Definition TEXT)")
                for (i, topic) in module.topics.enumerated() {
                    try db.execute(sql: "INSERT INTO \(module.table) VALUES (?, ?)", arguments: [topic, "<p>\(Self.placeholder(words: 900, seed: i))</p>"])
                }
            }
        }
        let phone = try XCTUnwrap(Self.rooms.first { $0.name == "phone" })
        try withInterlinear(["<num>H430</num> <blu>uno</blu>", "<num>H430</num> <blu>dos</blu>"]) { store in
            for (name, tab) in [("dictionary", AnyView(DictionaryView())), ("lexicon", AnyView(LexiconView()))] {
                let suite = "StudyTabsLayoutTests \(UUID().uuidString)"
                defer { UserDefaults().removePersistentDomain(forName: suite) }
                let session = StudySession(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
                session.store = store
                session.activeBiblePath = store.modules(of: .bible).first { $0.filename.hasPrefix("Prueba interlineal") }?.path
                (session.activeLexiconPath, session.activeDictionaryPath) = (modules[0].path, modules[1].path)
                @MainActor func settle() {
                    spin(seconds: 0.3)
                    spin(seconds: 8) { !session.isLoadingDictionary && !session.isLoadingLexicon && !session.isResolvingStrongs }
                    spin(seconds: 0.5)
                }
                session.goTo(book: 1, chapter: 1, verse: 1)
                session.searchDictionary("Prueba")
                settle()
                session.searchLexicon("H7462")
                settle()
                XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Prueba"], name)
                XCTAssertEqual(session.lexiconEntry?.topic, "H7462", name)

                let hosted = try host(tab, room: phone, theme: .mutedLila, session: session, store: store)
                defer { close(hosted.window) }
                func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
                func article() -> UIScrollView? { all(hosted.window).compactMap { $0 as? UIScrollView }.max { $0.contentSize.height < $1.contentSize.height } }
                spin(seconds: 6) { (article()?.contentSize.height ?? 0) > 2_000 }
                let shown = try XCTUnwrap(article(), name)
                scroll(shown, by: 700)
                let place = shown.contentOffset.y
                XCTAssertGreaterThan(place, 400, "\(name): scrolled")

                session.goTo(verse: 2)
                settle()
                XCTAssertEqual(session.verse, 2)
                XCTAssertTrue(article() === shown, "\(name): the same article")
                XCTAssertEqual(article()?.contentOffset.y ?? 0, place, accuracy: 1, "\(name): after another verse")
                session.searchLexicon("H7451")
                settle()
                if name == "dictionary" {
                    XCTAssertEqual(article()?.contentOffset.y ?? 0, place, accuracy: 1, "a number opened in Léxico")
                    session.searchDictionary("Otra")
                    settle()
                }
                XCTAssertLessThan(article()?.contentOffset.y ?? 0, 50, "\(name): another one from its beginning")
            }
        }
    }

    func test_thePanelOfANumber_hasItsWordBesideIt() throws {
        // It said the number twice, and the word only in the definition: below what half the screen shows.
        let path = tempDir.appendingPathComponent("palabra.lexi").path
        try DatabaseQueue(path: path).write { db in
            try db.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            let entry = #"<p><span style="color:#800080;">רָעָה</span></p><p><span style="color:#000080;font-weight:bold;">ra&aacute;</span></p><p>una palabra de prueba</p>"#
            try db.execute(sql: "INSERT INTO Lexicon VALUES ('H07462', ?), ('H7463', '<p>otra palabra de prueba</p>')", arguments: [entry])
        }
        let phone = try XCTUnwrap(Self.rooms.first { $0.name == "phone" })
        let store = ModuleStore(), session = StudySession()
        session.store = store
        session.activeLexiconPath = path
        for (code, text) in [("H7462", "una palabra de prueba"), ("H7463", "otra palabra de prueba")] {
            let panel = NavigationStack { StudyPeekView(peek: .strong(code), onLink: { _ in }, onLeave: {}) }
            let hosted = try host(panel, room: phone, theme: .mutedLila, session: session, store: store)
            defer { close(hosted.window) }
            spin(seconds: 6) { element(where: { $0.contains(text) }, in: hosted.window) != nil }
            try saveSnapshot(hosted.window, named: "panel-\(code)")
            let numbers = elements(labelled: code, in: hosted.window)
            XCTAssertEqual(numbers.count, 1, "\(code): once")
            guard code == "H7462" else { continue }
            let number = frame(of: try XCTUnwrap(numbers.first), in: hosted.window)
            let word = frame(of: try XCTUnwrap(element(labelled: "רָעָה", in: hosted.window), "its word"), in: hosted.window)
            XCTAssertGreaterThan(word.minX, number.maxX)
            XCTAssertEqual(word.midY, number.midY, accuracy: 14)
            XCTAssertNotNil(element(labelled: "Pronunciación: raá", in: hosted.window))
        }
    }

    /// A finger on the words of an entry that is nothing but Hebrew words, until one opens something.
    private func touchAWord(in window: UIWindow, until done: () -> Bool) throws {
        @MainActor func text() -> NSObject? { element(where: { $0.count > 200 && $0.hasPrefix("רָעָה") }, in: window) }
        spin(seconds: 6) { text() != nil }
        spin(seconds: 0.6)
        let place = frame(of: try XCTUnwrap(text(), "the entry is on the screen"), in: window)
        // (Touches land on the simulator's own screen only, as wide as the folded Duo.)
        window.frame.origin.x = min(0, window.screen.bounds.width - place.maxX - 8)
        window.makeKeyAndVisible()
        guard let finger = SyntheticFinger(window: window) else { throw XCTSkip("no touch synthesis on this system") }
        for step in 0..<12 where !done() {
            finger.tap(at: CGPoint(x: place.maxX - 40 - CGFloat(step % 4) * 27, y: place.minY + 12 + CGFloat(step / 4) * 30))
            spin(seconds: 0.8, until: done)
        }
        XCTAssertTrue(done(), "no word opened anything, at \(place)")
    }

    // MARK: Entries too long for one row

    func test_aLongEntry_isOneCard_readToItsEnd() throws {
        // 1 500 verses in some forty rows. The card they stand in must not show where one ends.
        let raw = LongEntryTests.concordance(verses: 1_500)
        for room in Self.rooms where ["full", "phone"].contains(room.name) {
            // The same rows in the three: one of them is enough on the phone.
            for tab in room.name == "full" ? [StudyTab.dictionary, .commentary, .lexicon] : [.dictionary] {
                let what = "\(tab), \(room.name)"
                let theme = room.name == "full" ? AppTheme.mutedLila : .trueDark
                let entry = LongEntry(raw, rules: nil)
                let hosted = try hostLong(entry, in: tab, room: room, theme: theme)
                defer { close(hosted.window) }
                let window = hosted.window
                let list = try XCTUnwrap(articleList(in: window, room: room, columns: tab == .dictionary), what)
                let inside = Int(tab == .dictionary ? paneLeading(room: room, window: window) : leadingInset(window)) + 12 + 6
                try saveSnapshot(window, named: "long-\(tab)-\(room.name)-top")
                let first = entry.pieces.count

                // On the way: the card's own colour all the way down, at three pixels a point.
                for stop in 1...3 {
                    scroll(list, by: 1_100)
                    let seen = try pixels(window, scale: 3)
                    let top = Int((Self.headerBottom(of: list, in: window) + 4) * 3)
                    let column = (top..<seen.height).map { seen.rgb(x: inside * 3, y: $0) }
                    let other = column.firstIndex { !Pixels.close($0, column[0], tolerance: 1) }
                    XCTAssertNil(other, "\(what), stop \(stop): a line across the card at \((other ?? 0) / 3) pt, \(other.map { column[$0] } ?? []) in \(column[0])")
                    if stop == 2 { try saveSnapshot(window, named: "long-\(tab)-\(room.name)-middle") }
                }
                XCTAssertGreaterThan(entry.pieces.count, first, "\(what): read on while it was scrolled")
                XCTAssertLessThan(list.visibleCells.count, 8, "\(what): only what is on the screen")

                scrollToTheEnd(list) { entry.isWhole }
                try saveSnapshot(window, named: "long-\(tab)-\(room.name)-end")
                XCTAssertTrue(entry.isWhole, what)
                XCTAssertNotNil(element(where: { $0.contains("la línea número 1499 de la prueba") }, in: window), "\(what): its last verse")
                XCTAssertFalse(list.visibleCells.flatMap(Self.accessibilityNodes).contains { $0.accessibilityLabel == "Leyendo el resto" }, "\(what): nothing more to come")
            }
        }
    }

    /// One entry of a study tab, as its module gives it.
    private func hostLong(_ long: LongEntry, in tab: StudyTab, room: Room, theme: AppTheme) throws -> Hosted {
        switch tab {
        case .commentary:
            let hosted = try hostCommentary(room: room, theme: theme)
            hosted.session.commentaryEntries = [StudyEntry(scope: "verse", label: "v.1", plain: long.beginning, html: "", long: long)]
            spin(seconds: 1)
            return hosted
        case .dictionary:
            let hosted = try hostDictionary(room: room, theme: theme)
            hosted.session.dictionaryResults = [DictEntry(topic: "PRUEBA", plain: long.beginning, html: "", long: long)]
            spin(seconds: 1)
            return hosted
        case .lexicon:
            let store = ModuleStore(), session = StudySession()
            session.store = store
            session.selectedWord = "prueba"
            session.strongCode = "H430"
            let hosted = try host(LexiconView(), room: room, theme: theme, session: session, store: store)
            session.lexiconEntry = DictEntry(topic: "H430", plain: long.beginning, html: "", long: long)
            spin(seconds: 1)
            return hosted
        }
    }

    /// To the last row, however many come on the way.
    private func scrollToTheEnd(_ list: UIScrollView, step: CGFloat = .infinity, isWhole: () -> Bool) {
        let end = Date().addingTimeInterval(20)
        var still = 0
        while Date() < end, still < 3 {
            let before = list.contentOffset.y
            let bottom = max(0, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height)
            list.setContentOffset(CGPoint(x: 0, y: min(bottom, before + step)), animated: false)
            spin(seconds: 0.05)
            still = isWhole() && abs(list.contentOffset.y - before) < 1 ? still + 1 : 0
        }
        spin(seconds: 0.4)
    }

    func test_aLongDefinition_inItsPanel_isReadToItsEnd() throws {
        // What a Strong number opens over the text: a scroll view, not a list.
        let path = tempDir.appendingPathComponent("largo.lexi").path
        try DatabaseQueue(path: path).write { db in
            try db.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            try db.execute(sql: "INSERT INTO Lexicon VALUES ('H430', ?)", arguments: [LongEntryTests.concordance(verses: 1_500)])
        }
        // As a thumb does it, and all at once.
        for step in [CGFloat(400), .infinity] {
            let store = ModuleStore(), session = StudySession()
            session.store = store
            session.activeLexiconPath = path
            let room = try XCTUnwrap(Self.rooms.first { $0.name == "phone" })
            let panel = NavigationStack { StudyPeekView(peek: .strong("H430"), onLink: { _ in }, onLeave: {}) }
            let hosted = try host(panel, room: room, theme: .mutedLila, session: session, store: store)
            defer { close(hosted.window) }
            spin(seconds: 8) { element(where: { $0.contains("la línea número 0 de la prueba") }, in: hosted.window) != nil }
            spin(seconds: 0.6)
            func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
            let scroller = try XCTUnwrap(all(hosted.window).compactMap { $0 as? UIScrollView }.max { $0.contentSize.height < $1.contentSize.height })
            scrollToTheEnd(scroller, step: step) { self.element(labelled: "Leyendo el resto", in: hosted.window) == nil && scroller.contentOffset.y > 10_000 }
            try saveSnapshot(hosted.window, named: "long-panel-end-\(step)")
            XCTAssertNotNil(element(where: { $0.contains("la línea número 1499 de la prueba") }, in: hosted.window), "steps of \(step): its last verse, at \(scroller.contentOffset.y) of \(scroller.contentSize.height)")
        }
    }

    private func pillFrame(_ tab: StudyTab, in window: UIWindow) throws -> CGRect {
        let pill = try XCTUnwrap(element(where: { $0.hasPrefix(tab.pillTitle + ":") }, in: window), "\(tab.title): no module pill")
        return frame(of: pill, in: window)
    }

    /// What ends a one-row header: «Buscar», or Comentarios' place in the Bible
    /// (`hostCommentary`'s Mateo 23:1; the list's first card shows it too, lower down).
    private func lastToolFrame(_ tab: StudyTab, onRowOf pill: CGRect, in window: UIWindow) throws -> CGRect {
        let label = tab == .commentary ? "Mateo 23:1" : "Buscar"
        let frames = elements(labelled: label, in: window).map { frame(of: $0, in: window) }
        return try XCTUnwrap(frames.first { abs($0.midY - pill.midY) <= 4 }, "\(tab.title): no «\(label)» on the pill's row (\(frames))")
    }

    /// What stands with the pill: the search field, or the «Versículo» chip.
    private func toolsFrame(_ tab: StudyTab, in window: UIWindow) throws -> CGRect {
        switch tab {
        case .commentary:
            let chip = try XCTUnwrap(element(labelled: "Versículo", in: window), "no «Versículo» chip")
            return frame(of: chip, in: window)
        case .dictionary, .lexicon:
            let fields = textFields(in: window).map { $0.convert($0.bounds, to: window) }
            return try XCTUnwrap(fields.min { $0.minY < $1.minY }, "\(tab.title): no search field")
        }
    }

    private struct Hosted {
        let window: UIWindow
        let session: StudySession
        let store: ModuleStore
    }

    private static let dictionaryTopics = ["Lugar de prueba", "Segundo lugar", "Tercer lugar"]

    private func hostDictionary(room: Room, theme: AppTheme, there: String? = nil, number: String? = nil) throws -> Hosted {
        let module = try makeDictionary(topic: number == nil ? "Tema %03d" : "G%d")
        let store = ModuleStore()
        let session = StudySession()
        session.store = store
        session.selectedWord = "prueba"
        session.activeDictionaryPath = module
        session.dictionaryResults = Self.dictionaryTopics.enumerated().map { index, topic in
            // (In capitals, not to be taken for the row of the index.)
            var entry = DictEntry(topic: index == 0 ? number ?? there?.uppercased() ?? topic : topic, plain: Self.placeholder(words: 170, seed: index), html: "")
            entry.wordThere = there.map { InterlinearWord(word: $0, isReinaValera: true) }
            return entry
        }
        let hosted = try host(DictionaryView(), room: room, theme: theme, session: session, store: store)
        spin(seconds: 4) { self.element(labelled: "Tema 003", in: hosted.window) != nil || room.sizeClass == .compact || there != nil || number != nil }
        spin(seconds: 0.8)
        return hosted
    }

    private func hostCommentary(room: Room, theme: AppTheme) throws -> Hosted {
        let store = ModuleStore()
        let session = StudySession()
        session.store = store
        session.book = 40
        session.chapter = 23
        session.verse = 1
        let hosted = try host(CommentaryView(), room: room, theme: theme, session: session, store: store)
        // The screen reloads its notes when it appears (none: no module); then the test's.
        spin(seconds: 0.8)
        session.commentaryError = nil
        session.commentaryEntries = ["Nota uno", "Nota dos", "Nota tres"].enumerated().map { index, heading in
            StudyEntry(scope: "versículo", label: heading, plain: Self.placeholder(words: 160, seed: index + 7), html: "")
        }
        spin(seconds: 1.2)
        return hosted
    }

    /// `checkInsets` false: the view brings its own bars (a TabView), so the room's insets
    /// are not what its content gets.
    private func host(
        _ view: some View, room: Room, theme: AppTheme, session: StudySession, store: ModuleStore, checkInsets: Bool = true
    ) throws -> Hosted {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        // Read before the theme is set: setting it saves it.
        let savedTheme = UserDefaults.standard.string(forKey: "espada.theme")
        let themes = ThemeManager()
        themes.theme = theme
        addTeardownBlock {
            let defaults = UserDefaults.standard
            if let savedTheme { defaults.set(savedTheme, forKey: "espada.theme") } else { defaults.removeObject(forKey: "espada.theme") }
        }
        let root = view
            .environment(\.horizontalSizeClass, room.sizeClass)
            .environment(\.espadaWideWindow, room.sizeClass == .regular)
            .environment(\.espadaSidewaysWindow, room.sideways)
            .environment(store)
            .environment(session)
            .environment(themes)
            .environment(ChromeScrollController())
            // As the app's root sets them (`EspadaApp`).
            .preferredColorScheme(theme.preferredColorScheme)
            .tint(theme.accent)
        let controller = UIHostingController(rootView: root)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: room.size)
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        // The room's insets, where the window does not give them already (`hostStrip`).
        let own = window.safeAreaInsets
        controller.additionalSafeAreaInsets = UIEdgeInsets(
            top: max(0, room.insets.top - own.top),
            left: max(0, room.insets.left - own.left),
            bottom: 0,
            right: max(0, room.insets.right - own.right)
        )
        spin(seconds: 0.6)
        if checkInsets {
            // As the article itself gets them, inside the navigation stack.
            let inner = Self.innermost(controller).view.safeAreaInsets
            XCTAssertEqual(inner.left, room.insets.left, "\(room.name): the screen's left inset")
            XCTAssertEqual(inner.right, room.insets.right, "\(room.name): the screen's right inset")
        }
        return Hosted(window: window, session: session, store: store)
    }

    private func makeDictionary(topic: String = "Tema %03d") throws -> String {
        let path = tempDir.appendingPathComponent("prueba-\(UUID().uuidString).dcti").path
        let queue = try DatabaseQueue(path: path)
        try queue.write { db in
            try db.execute(sql: "CREATE TABLE Dictionary (Topic TEXT, Definition TEXT)")
            for number in 1...120 {
                try db.execute(
                    sql: "INSERT INTO Dictionary (Topic, Definition) VALUES (?, ?)",
                    arguments: [String(format: topic, number), "<p>\(Self.placeholder(words: 30, seed: number))</p>"]
                )
            }
        }
        return path
    }

    /// Placeholder prose: syllables, not any module's text.
    private static func placeholder(words: Int, seed: Int) -> String {
        let syllables = ["la", "ma", "re", "so", "ti", "do", "ne", "pa", "lu", "ve", "ro", "mi"]
        return (0..<words).map { index in
            let length = 1 + (index * 7 + seed) % 3
            return (0..<length).map { syllables[(index * 5 + $0 * 3 + seed) % syllables.count] }.joined()
        }.joined(separator: " ") + "."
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

    // MARK: Finding things

    /// The screen's left inset (the rail, in Split View) as the article gets it. Not the
    /// window's: the room's insets are the hosting controller's own.
    private func leadingInset(_ window: UIWindow) -> CGFloat {
        window.rootViewController.map { Self.innermost($0).view.safeAreaInsets.left } ?? 0
    }

    private static func innermost(_ controller: UIViewController) -> UIViewController {
        controller.children.first.map(innermost) ?? controller
    }

    /// An element's frame in the window's coordinates (accessibility frames are the screen's).
    private func frame(of element: NSObject, in window: UIWindow) -> CGRect {
        element.accessibilityFrame.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY)
    }

    /// Where the article pane begins: after the left inset, and after the index column when
    /// there is one.
    private func paneLeading(room: Room, window: UIWindow) -> CGFloat {
        leadingInset(window) + (room.sizeClass == .regular ? Self.indexColumn : 0)
    }

    private static func navigationController(under controller: UIViewController) -> UINavigationController? {
        if let navigation = controller as? UINavigationController { return navigation }
        for child in controller.children {
            if let found = navigationController(under: child) { return found }
        }
        return nil
    }

    private func lists(in view: UIView) -> [UICollectionView] {
        var found: [UICollectionView] = []
        if let list = view as? UICollectionView, list.window != nil, list.bounds.height > 200 { found.append(list) }
        for sub in view.subviews { found += lists(in: sub) }
        return found
    }

    /// The list of articles (or notes): beside the index column, or the only list.
    private func articleList(in window: UIWindow, room: Room, columns: Bool = true) -> UICollectionView? {
        let all = lists(in: window)
        guard columns, room.sizeClass == .regular else { return all.max { $0.contentSize.height < $1.contentSize.height } }
        return all.first { $0.convert($0.bounds, to: window).minX > 200 }
    }

    private func indexList(in window: UIWindow) -> UICollectionView? {
        lists(in: window).first {
            let frame = $0.convert($0.bounds, to: window)
            return frame.minX < 10 && frame.width < 320
        }
    }

    /// The header's lower edge: where the list's unobscured area begins.
    private static func headerBottom(of list: UIScrollView, in window: UIWindow) -> CGFloat {
        list.convert(CGPoint(x: 0, y: list.bounds.minY + list.adjustedContentInset.top), to: window).y
    }

    private func scroll(_ list: UIScrollView, by distance: CGFloat) {
        let top = -list.adjustedContentInset.top
        let bottom = max(top, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height)
        list.setContentOffset(CGPoint(x: list.contentOffset.x, y: min(bottom, list.contentOffset.y + distance)), animated: false)
        spin(seconds: 0.6)
    }

    private func textFields(in view: UIView) -> [UITextField] {
        var found: [UITextField] = []
        if let field = view as? UITextField { found.append(field) }
        for sub in view.subviews { found += textFields(in: sub) }
        return found
    }

    private func element(labelled label: String, in window: UIWindow) -> NSObject? {
        element(where: { $0 == label }, in: window)
    }

    private func elements(labelled label: String, in window: UIWindow) -> [NSObject] {
        Self.accessibilityNodes(in: window).filter { $0.accessibilityLabel == label }
    }

    private func element(where matches: (String) -> Bool, in window: UIWindow) -> NSObject? {
        Self.accessibilityNodes(in: window).first { node in
            guard let label = node.accessibilityLabel else { return false }
            return matches(label)
        }
    }

    /// Every accessibility element under the window, depth first.
    static func accessibilityNodes(in window: UIView) -> [NSObject] {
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

    /// Lets SwiftUI build its accessibility tree in the test host, as VoiceOver and UI tests
    /// make it. Returns whether it was on before; nil when the switch is missing.
    @discardableResult
    static func setAccessibilityAutomation(_ on: Bool) -> Bool? {
        guard let handle = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let setter = dlsym(handle, "_AXSSetAutomationEnabled") else { return nil }
        typealias Setter = @convention(c) (Int32) -> Void
        typealias Getter = @convention(c) () -> Int32
        let was = dlsym(handle, "_AXSAutomationEnabled").map { unsafeBitCast($0, to: Getter.self)() & 0xFF != 0 } ?? false
        unsafeBitCast(setter, to: Setter.self)(on ? 1 : 0)
        return was
    }

    // MARK: Pixels

    /// The window drawn at one pixel per point (or `scale` of them), RGBA.
    private struct Pixels {
        let width: Int
        let height: Int
        let bytes: [UInt8]

        struct Changes {
            var count = 0
            var box: CGRect = .null
            var description: String { count == 0 ? "none" : "\(count) px in \(box)" }
        }

        func changes(to other: Pixels, x: Range<Int>, y: Range<Int>) -> Changes {
            var found = Changes()
            for row in y where row >= 0 && row < height {
                for column in x where column >= 0 && column < width {
                    let i = (row * width + column) * 4
                    if bytes[i..<(i + 4)] != other.bytes[i..<(i + 4)] {
                        found.count += 1
                        found.box = found.box.union(CGRect(x: column, y: row, width: 1, height: 1))
                    }
                }
            }
            return found
        }

        func rgb(x: Int, y: Int) -> [Int] {
            let i = (y * width + x) * 4
            return [Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2])]
        }

        static func close(_ a: [Int], _ b: [Int], tolerance: Int) -> Bool {
            zip(a, b).allSatisfy { abs($0 - $1) <= tolerance }
        }

        /// The columns of `row` whose colour differs from the one at `fromColumn`.
        func columnsDiffering(fromColumn reference: Int, row: Int, tolerance: Int) -> [Int] {
            guard row >= 0, row < height else { return [-1] }
            let base = rgb(x: reference, y: row)
            return (0..<width).filter { !Self.close(rgb(x: $0, y: row), base, tolerance: tolerance) }
        }
    }

    private func pixels(_ window: UIWindow, scale: CGFloat = 1) throws -> Pixels {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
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
}
