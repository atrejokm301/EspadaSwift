import GRDB
import SwiftUI
import XCTest
@testable import Espada

/// The study tabs (Diccionarios, Comentarios, Léxicos) hosted for real as on the iPhone Duo's
/// inner display held sideways: full screen (951 × 669 pt, the tab rail at the right) and in
/// Split View (469 pt wide, the rail at the left); and folded, on its outer display, like any
/// iPhone. Placeholder text only, never module text: the repository is public.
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
    }

    /// The test host's own screen keeps an 84 pt strip unsafe at its right, and every hosted
    /// navigation screen takes it on, whatever the window's size or place (2026-12-13: a
    /// negative additional inset, a window clear of the strip and a window reporting no insets
    /// all left it there). Where the device has no inset at the right, the window is that much
    /// wider, so between the insets the room is as wide as on the device.
    private static let hostStrip: CGFloat = 84

    private static let rooms = [
        Room(name: "full", size: CGSize(width: 951, height: 669), sizeClass: .regular,
             insets: UIEdgeInsets(top: 24, left: 0, bottom: 0, right: 84)),
        Room(name: "split", size: CGSize(width: 469 + hostStrip, height: 669), sizeClass: .compact,
             insets: UIEdgeInsets(top: 24, left: 84, bottom: 0, right: hostStrip)),
        // Folded: the Duo's outer display, like any iPhone (its tab bar is at the bottom).
        Room(name: "phone", size: CGSize(width: 466 + hostStrip, height: 678), sizeClass: .compact,
             insets: UIEdgeInsets(top: 54, left: 0, bottom: 0, right: hostStrip)),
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
        // Full screen only: Split View has no index column.
        let room = Self.rooms[0]
        for theme in [AppTheme.mutedLila, .trueDark] {
            let hosted = try hostDictionary(room: room, theme: theme)
            defer { close(hosted.window) }
            let label = "dictionary-index-\(theme.rawValue)"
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

    // MARK: Hosting

    private struct Hosted {
        let window: UIWindow
        let session: StudySession
        let store: ModuleStore
    }

    private static let dictionaryTopics = ["Lugar de prueba", "Segundo lugar", "Tercer lugar"]

    private func hostDictionary(room: Room, theme: AppTheme) throws -> Hosted {
        let module = try makeDictionary()
        let store = ModuleStore()
        let session = StudySession()
        session.store = store
        session.selectedWord = "prueba"
        session.activeDictionaryPath = module
        session.dictionaryResults = Self.dictionaryTopics.enumerated().map { index, topic in
            DictEntry(topic: topic, plain: Self.placeholder(words: 170, seed: index), html: "")
        }
        let hosted = try host(DictionaryView(), room: room, theme: theme, session: session, store: store)
        spin(seconds: 4) { self.element(labelled: "Tema 003", in: hosted.window) != nil || room.sizeClass == .compact }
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

    private func host(_ view: some View, room: Room, theme: AppTheme, session: StudySession, store: ModuleStore) throws -> Hosted {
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
        // As the article itself gets them, inside the navigation stack.
        let inner = Self.innermost(controller).view.safeAreaInsets
        XCTAssertEqual(inner.left, room.insets.left, "\(room.name): the screen's left inset")
        XCTAssertEqual(inner.right, room.insets.right, "\(room.name): the screen's right inset")
        return Hosted(window: window, session: session, store: store)
    }

    private func makeDictionary() throws -> String {
        let path = tempDir.appendingPathComponent("prueba-\(UUID().uuidString).dcti").path
        let queue = try DatabaseQueue(path: path)
        try queue.write { db in
            try db.execute(sql: "CREATE TABLE Dictionary (Topic TEXT, Definition TEXT)")
            for number in 1...120 {
                try db.execute(
                    sql: "INSERT INTO Dictionary (Topic, Definition) VALUES (?, ?)",
                    arguments: [String(format: "Tema %03d", number), "<p>\(Self.placeholder(words: 30, seed: number))</p>"]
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

    /// Lets SwiftUI build its accessibility tree in the test host, as VoiceOver and UI tests
    /// make it. Returns whether it was on before; nil when the switch is missing.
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

    // MARK: Pixels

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
}
