import XCTest
import GRDB
@testable import Espada

/// The shared index model of Diccionario and Léxico (Léxico index: Kevin 2026-11-12, «para todos
/// los léxicos que tengo disponibles y futuros»): any module's topics, never a previous module's
/// index after a switch, ↑/↓ walking, lazy row previews.
@MainActor
final class TopicIndexBrowserTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("TopicIndexBrowserTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        DictionaryTopicIndexCache.shared.clear()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
        DictionaryTopicIndexCache.shared.clear()
    }

    private func makeModule(_ name: String, table: String, _ rows: [(String, String)]) throws -> String {
        let path = tempDir.appendingPathComponent(name).path
        let q = try DatabaseQueue(path: path)
        try q.write { d in
            try d.execute(sql: "CREATE TABLE \(table) (Topic TEXT, Definition TEXT)")
            for (t, def) in rows {
                try d.execute(sql: "INSERT INTO \(table) (Topic, Definition) VALUES (?, ?)", arguments: [t, def])
            }
        }
        return path
    }

    private var strongRows: [(String, String)] {
        [("G25", "<p>agapao: amar</p>"), ("G26", "<p>agape: amor</p>"), ("G3056", "<p>logos: palabra</p>"), ("H1", "<p>ab: padre</p>"), ("H430", "<p>elohim: Dios</p>")]
    }

    func testAnyLexiconGetsAnIndexWithGreekAndHebrewSections() async throws {
        let lexi = try makeModule("strong.lexi", table: "Lexicon", strongRows)
        let browser = TopicIndexBrowser(prefer: "lexicon")
        await browser.load(path: lexi)
        let idx = try XCTUnwrap(browser.index(for: lexi))
        XCTAssertEqual(idx.rows.map(\.topic), ["G25", "G26", "G3056", "H1", "H430"])
        XCTAssertEqual(browser.sections.map(\.title), ["Griego · 3", "Hebreo · 2"])
        XCTAssertNil(browser.index(for: "/otro.lexi"), "an index answers only for its own module")
        XCTAssertNil(browser.error)
    }

    func testAModuleSwitchNeverShowsThePreviousIndex() async throws {
        // A is big (its index finishes late), B is tiny: A is asked first, B second.
        let a = try makeModule("a.lexi", table: "Lexicon", (1...40_000).map { ("G\($0)", "<p>x</p>") })
        let b = try makeModule("b.lexi", table: "Lexicon", [("ἀγάπη", "amor"), ("λόγος", "palabra")])
        let browser = TopicIndexBrowser(prefer: "lexicon")
        let first = Task { @MainActor in await browser.load(path: a) }
        await Task.yield() // A's request is in before B's
        await browser.load(path: b)
        await first.value
        XCTAssertNil(browser.index(for: a), "A finished after the switch to B: it must not show")
        XCTAssertEqual(browser.index(for: b)?.rows.map(\.topic), ["ἀγάπη", "λόγος"])
        XCTAssertEqual(browser.sections.map(\.title), ["Otros temas · 2"])
        // And A's index was still cached for when the user goes back.
        XCTAssertNotNil(DictionaryTopicIndexCache.shared.cached(a, prefer: "lexicon"))
    }

    func testANonTopicModuleIsReportedNotHidden() async throws {
        let path = tempDir.appendingPathComponent("nada.bbli").path
        FileManager.default.createFile(atPath: path, contents: Data("not sqlite".utf8))
        let browser = TopicIndexBrowser(prefer: "lexicon")
        await browser.load(path: path)
        XCTAssertNil(browser.index(for: path))
        XCTAssertEqual(browser.error, "Formato de módulo no compatible.")
        await browser.load(path: nil)
        XCTAssertNil(browser.error, "no module: no message")
    }

    func testOpeningAndSteppingThroughTopics() async throws {
        let lexi = try makeModule("strong.lexi", table: "Lexicon", strongRows)
        let store = ModuleStore()
        let browser = TopicIndexBrowser(prefer: "lexicon")
        await browser.load(path: lexi)
        let idx = try XCTUnwrap(browser.index(for: lexi))

        browser.step(1, query: "G25", path: lexi, store: store)
        XCTAssertEqual(browser.browsed?.row.topic, "G26", "↓ from the word's own topic")
        try await waitFor { browser.browsed?.loaded == true }
        XCTAssertEqual(browser.browsed?.entry?.topic, "G26")
        XCTAssertTrue(browser.browsed?.entry?.plain.contains("amor") == true)

        browser.step(1, query: "G25", path: lexi, store: store)
        XCTAssertEqual(browser.browsed?.row.topic, "G3056", "↓ again walks from the open topic")
        browser.close()
        XCTAssertNil(browser.browsed)

        browser.step(1, query: "G27", path: lexi, store: store)
        XCTAssertEqual(browser.browsed?.row.topic, "G3056", "↓ from the «▸ G27» marker opens the topic after it")
        browser.close()
        browser.step(-1, query: "G27", path: lexi, store: store)
        XCTAssertEqual(browser.browsed?.row.topic, "G26", "↑ from the marker opens the topic before it")

        browser.open(idx.rows[idx.count - 1], path: lexi, store: store)
        browser.step(1, query: "", path: lexi, store: store)
        XCTAssertEqual(browser.browsed?.row.topic, "H430", "↓ past the last topic stays")
        browser.close()
        browser.step(1, query: "zzz", path: lexi, store: store)
        XCTAssertNil(browser.browsed, "↓ from the marker after the last topic does not go back")
    }

    func testPreviewsLoadForRequestedRowsOnly() async throws {
        let g25 = #"<p><grk><blu><b>&#x1F00;&gamma;&alpha;&pi;&#x03AC;&omega;</b></blu></grk></p><p><span style="color:#000080;font-weight:bold;">agapao</span></p><p>amar (moral): <span style="color:#800000;">amado, amar, amor.</span></p>"#
        let lexi = try makeModule("strong.lexi", table: "Lexicon", [("G25", g25), ("G26", "<p>agape: amor</p>"), ("G27", "<p>agapetos</p>")])
        let rows = DictionaryTopicIndex(topics: try ModuleDatabase(path: lexi).allTopics(prefer: "lexicon")).rows
        let loader = TopicPreviewLoader(prefer: "lexicon")
        loader.use(path: lexi)
        loader.request(rows[0].rowid)
        loader.request(rows[1].rowid)
        loader.cancel(rows[1].rowid) // scrolled away before the batch went out
        try await waitFor { loader.preview(rows[0].rowid) != nil }
        XCTAssertFalse(loader.preview(rows[0].rowid)?.original.isEmpty ?? true, "the Greek lemma")
        XCTAssertNil(loader.preview(rows[1].rowid), "a row that left is not read")
        XCTAssertNil(loader.preview(rows[2].rowid))
        loader.use(path: nil)
        XCTAssertNil(loader.preview(rows[0].rowid), "another module drops the previews")
    }

    private func waitFor(_ condition: () -> Bool, timeout: TimeInterval = 5) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < end else { return XCTFail("timed out") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
