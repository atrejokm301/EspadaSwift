import XCTest
import GRDB
@testable import Espada

/// e-Sword topic index (Kevin's choice 2026-11-11, port of Espada3.7 `dictionary_index`): Spanish
/// order, exact topic or «▸ palabra» position, natural number order, a topic opened by rowid.
final class DictionaryTopicIndexTests: XCTestCase {

    private static let topics = [
        "ABOGADO", "ABRAM", "AMÓN", "AMOR", "ANZUELO", "AÑO", "NUBE", "ÑU", "OVEJA", "PIEDRA",
        "PIEDRAS PRECIOSAS", "PILATO, PONCIO", "PINO", "ZARZA",
    ]

    private func index(_ names: [String]) -> DictionaryTopicIndex {
        // Reverse insertion order: the index must sort, not trust the table order.
        DictionaryTopicIndex(topics: names.reversed().enumerated().map { DictionaryTopic(rowid: Int64(1000 + $0.offset), topic: $0.element) })
    }

    func testSpanishOrderIgnoresCaseAndAccentsAndPutsÑAfterN() {
        let idx = index(Self.topics + ["amor de dios", "Ábaco"])
        XCTAssertEqual(idx.rows.map(\.topic), [
            "Ábaco", "ABOGADO", "ABRAM", "AMÓN", "AMOR", "amor de dios", "ANZUELO", "AÑO", "NUBE", "ÑU", "OVEJA",
            "PIEDRA", "PIEDRAS PRECIOSAS", "PILATO, PONCIO", "PINO", "ZARZA",
        ])
        XCTAssertEqual(idx.rows.map(\.pos), Array(0..<16))
    }

    func testNumbersSortInNaturalOrder() {
        let idx = index(["10. Tema", "2. Tema", "1. Tema", "100. Tema", "Salmo 119", "Salmo 23", "Salmo 3"])
        XCTAssertEqual(idx.rows.map(\.topic), ["1. Tema", "2. Tema", "10. Tema", "100. Tema", "Salmo 3", "Salmo 23", "Salmo 119"])
        XCTAssertEqual(index(["007", "8"]).position(of: "7")?.exact, true, "«7» finds «007»")
    }

    func testGreekAndHebrewLemmasSortAlphabetically() {
        XCTAssertEqual(index(["λόγος", "Ἰησοῦς", "ἀγάπη", "βίβλος"]).rows.map(\.topic), ["ἀγάπη", "βίβλος", "Ἰησοῦς", "λόγος"], "breathings and accents off")
        XCTAssertEqual(index(["בָּרָא", "אֱלֹהִים", "אָב"]).rows.map(\.topic), ["אָב", "אֱלֹהִים", "בָּרָא"], "Hebrew points off")
        XCTAssertEqual(index(["λόγος"]).position(of: "λογοσ")?.exact, true, "ς sorts as σ")
        XCTAssertEqual(index(["AÑO", "ANZUELO", "NUBE"]).rows.map(\.topic), ["ANZUELO", "AÑO", "NUBE"], "ñ still after n")
    }

    func testLeadingPunctuationAndMarkupAreIgnored() {
        let idx = index(["¡AY DE TI!", "«Bendito»", "(Nota) Zeta", "<b>Amén</b>", "Caf&eacute;", "   "])
        XCTAssertEqual(idx.rows.map(\.topic), ["Amén", "¡AY DE TI!", "«Bendito»", "Café", "(Nota) Zeta"], "an empty topic is left out")
    }

    func testExactTopicIsFocusedAndSelected() {
        let idx = index(Self.topics)
        let p = idx.position(of: "amor")
        XCTAssertEqual(p?.exact, true)
        XCTAssertEqual(p.map { idx.rows[$0.pos].topic }, "AMOR")
        XCTAssertEqual(idx.position(of: "Año")?.exact, true, "case")
        XCTAssertEqual(idx.position(of: "amon")?.exact, true, "accents off: AMÓN")
    }

    func testAWordThatIsNotATopicMarksWhereItWouldGo() {
        let idx = index(Self.topics)
        let p = idx.position(of: "pierda")
        XCTAssertEqual(p?.exact, false)
        XCTAssertEqual(p.map { idx.rows[$0.pos].topic }, "PILATO, PONCIO", "between PIEDRAS PRECIOSAS and PILATO")
        XCTAssertEqual(idx.position(of: "zar").map { idx.rows[$0.pos].topic }, "ZARZA", "typing jumps")
        XCTAssertEqual(idx.position(of: "anzuelos").map { idx.rows[$0.pos].topic }, "AÑO", "n < ñ")
        XCTAssertEqual(idx.position(of: "zzz")?.pos, idx.count, "after the last topic")
        XCTAssertEqual(idx.position(of: "a")?.pos, 0)
    }

    func testEmptyQueriesAndEmptyIndexes() {
        XCTAssertNil(index(Self.topics).position(of: ""))
        XCTAssertNil(index(Self.topics).position(of: "  ¿? "))
        let empty = index([])
        XCTAssertEqual(empty.count, 0)
        XCTAssertEqual(empty.position(of: "amor")?.pos, 0)
        XCTAssertEqual(empty.position(of: "amor")?.exact, false)
    }

    func testDuplicateTopicsKeepTableOrder() {
        let idx = DictionaryTopicIndex(topics: [
            DictionaryTopic(rowid: 7, topic: "AMOR"), DictionaryTopic(rowid: 3, topic: "Amor"), DictionaryTopic(rowid: 5, topic: "ABBA"),
        ])
        XCTAssertEqual(idx.rows.map(\.rowid), [5, 3, 7], "same key: by rowid")
    }

    // MARK: - Module file

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("DictionaryTopicIndexTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeDictionary(_ rows: [(String, String)]) throws -> String {
        let path = tempDir.appendingPathComponent("mini.dcti").path
        let db = try DatabaseQueue(path: path)
        try db.write { d in
            try d.execute(sql: "CREATE TABLE Dictionary (Topic TEXT, Definition TEXT)")
            for (t, def) in rows {
                try d.execute(sql: "INSERT INTO Dictionary (Topic, Definition) VALUES (?, ?)", arguments: [t, def])
            }
        }
        return path
    }

    func testTopicsAndArticlesComeFromTheModuleByRowid() throws {
        let path = try makeDictionary([("PINO", "<p>Árbol conífero.</p>"), ("AMOR", "<p>Afecto.</p>"), ("VACÍO", "")])
        let db = try ModuleDatabase(path: path)
        let topics = try db.allTopics(prefer: "dictionary")
        XCTAssertEqual(topics.map(\.topic), ["PINO", "AMOR", "VACÍO"])
        let idx = DictionaryTopicIndex(topics: topics)
        XCTAssertEqual(idx.rows.map(\.topic), ["AMOR", "PINO", "VACÍO"])

        let amor = try XCTUnwrap(idx.rows.first { $0.topic == "AMOR" })
        let entry = try XCTUnwrap(db.topicEntry(rowid: amor.rowid, prefer: "dictionary"))
        XCTAssertEqual(entry.topic, "AMOR")
        XCTAssertTrue(entry.plain.contains("Afecto"), entry.plain)
        let vacio = try XCTUnwrap(idx.rows.first { $0.topic == "VACÍO" })
        XCTAssertNil(try db.topicEntry(rowid: vacio.rowid, prefer: "dictionary"), "an empty article opens as «no legible»")
        XCTAssertNil(try db.topicEntry(rowid: 99_999, prefer: "dictionary"), "a row that is gone")
    }

    func testANonDictionaryModuleHasNoTopics() throws {
        let path = tempDir.appendingPathComponent("biblia.bbli").path
        let q = try DatabaseQueue(path: path)
        try q.write { try $0.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)") }
        let db = try ModuleDatabase(path: path)
        XCTAssertEqual(try db.allTopics(prefer: "dictionary"), [])
        XCTAssertNil(try db.topicEntry(rowid: 1, prefer: "dictionary"))
    }

    func testCacheKeepsTheThreeMostRecentAndForgetsAChangedFile() throws {
        let cache = DictionaryTopicIndexCache()
        let a = try makeDictionary([("A", "x")])
        let others = ["b", "c", "d"].map { tempDir.appendingPathComponent("\($0).dcti").path }
        for p in others { FileManager.default.createFile(atPath: p, contents: Data("x".utf8)) }
        cache.store(index(["UNO"]), for: a)
        cache.store(index(["DOS"]), for: others[0])
        cache.store(index(["TRES"]), for: others[1])
        XCTAssertEqual(cache.cached(a)?.rows.first?.topic, "UNO")
        XCTAssertNil(cache.cached(a, prefer: "lexicon"), "a lexicon reading of the same file is another index")
        cache.store(index(["CUATRO"]), for: others[2])
        XCTAssertNil(cache.cached(a), "only the three most recent")
        XCTAssertEqual(cache.cached(others[2])?.rows.first?.topic, "CUATRO")
        try Data("changed, longer".utf8).write(to: URL(fileURLWithPath: others[0]))
        XCTAssertNil(cache.cached(others[0]), "a replaced module is re-read")
        cache.clear()
        XCTAssertNil(cache.cached(others[1]), "memory pressure")
    }

    // MARK: - Léxico

    private func makeLexicon(_ rows: [(String, String)]) throws -> String {
        let path = tempDir.appendingPathComponent("mini.lexi").path
        let db = try DatabaseQueue(path: path)
        try db.write { d in
            try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            for (t, def) in rows {
                try d.execute(sql: "INSERT INTO Lexicon (Topic, Definition) VALUES (?, ?)", arguments: [t, def])
            }
        }
        return path
    }

    func testStrongLexiconSortsNumericallyInGreekAndHebrewSections() throws {
        let path = try makeLexicon([("H2", "b"), ("G25", "amar"), ("G3", "x"), ("H10", "c"), ("H1", "a"), ("G0100", "y"), ("Abreviaturas", "lista")])
        let idx = DictionaryTopicIndex(topics: try ModuleDatabase(path: path).allTopics(prefer: "lexicon"))
        XCTAssertEqual(idx.rows.map(\.topic), ["Abreviaturas", "G3", "G25", "G0100", "H1", "H2", "H10"], "natural order: G3 < G25 < G100")
        let sections = TopicIndexSection.strongSections(idx)
        XCTAssertEqual(sections.map(\.title), ["Otros temas · 1", "Griego · 3", "Hebreo · 3"])
        XCTAssertEqual(sections.map(\.range), [0..<1, 1..<4, 4..<7])
        XCTAssertEqual(idx.position(of: "G25")?.exact, true)
        XCTAssertEqual(idx.position(of: "g0025")?.exact, true, "zero-padded and lower case")
        XCTAssertEqual(idx.position(of: "G26").map { idx.rows[$0.pos].topic }, "G0100", "where G26 would go")
    }

    // MARK: - A typed Strong code (Mac `strong_prefix` / `index_query_key`, ported 2026-11-18)

    func testStrongPrefixKnowsStrongCodesOnly() {
        for code in ["G26", "h1254", "G 26", "G00001", "H1254a", " g7 "] {
            XCTAssertNotNil(DictionaryTopicIndex.strongPrefix(code), code)
        }
        for other in ["1", "26", "A200001", "G", "G123456", "Gal", "Génesis", "H12ab", "G 26 amor", ""] {
            XCTAssertNil(DictionaryTopicIndex.strongPrefix(other), other)
        }
        XCTAssertEqual(DictionaryTopicIndex.strongPrefix("h1254"), "H")
        XCTAssertEqual(DictionaryTopicIndex.strongPrefix("g 26"), "G")
    }

    /// «g 26» typed in the Léxico bar used to jump to the top of the Greek codes and show
    /// «▸ g 26» above G1: the space made it sort before every number.
    func testATypedCodeFindsItsRowWhateverItsZerosAndSpaces() {
        let idx = index(["H2", "G10", "G1", "H1", "G2", "G0026"])
        XCTAssertEqual(idx.rows.map(\.topic), ["G1", "G2", "G10", "G0026", "H1", "H2"])
        for typed in ["G26", "g 26", "G 0026", " g26 ", "g\t26"] {
            XCTAssertEqual(idx.exactRow(for: typed)?.topic, "G0026", typed)
        }
        XCTAssertEqual(idx.exactRow(for: "H 02")?.topic, "H2")
        XCTAssertEqual(idx.exactRows(for: "h 1").map(\.topic), ["H1"])
    }

    func testASpacedCodeThatIsNoTopicMarksWhereItWouldGo() {
        let idx = index(["G25", "G28", "H1"])
        let spot = idx.position(of: "g 26")
        XCTAssertEqual(spot?.exact, false)
        XCTAssertEqual(spot.map { idx.rows[$0.pos].topic }, "G28", "between G25 and G28, not at the top")
        XCTAssertEqual(idx.position(of: "h 5")?.pos, idx.count, "after the last topic")
    }

    func testOrdinaryTopicsKeepTheirSpaces() {
        for query in ["San Juan", "Gad 1", "G 26 amor", "H 12 ab", "G123456", "G", "26", "ἀγάπη"] {
            XCTAssertEqual(DictionaryTopicIndex.queryKey(query), DictionaryTopicIndex.key(query), query)
        }
        let idx = index(["SAN JUAN", "SANJUAN"])
        XCTAssertEqual(idx.exactRow(for: "san juan")?.topic, "SAN JUAN")
        XCTAssertNil(idx.position(of: "   "))
    }

    /// Kevin 2026-11-14: «los tiles que añadiste no hacen nada». The Griego / Hebreo buttons
    /// scroll to their section's first row by that row's id (its position, an Int); a section
    /// with the same Int id made the scroll find the section instead and nothing moved (measured
    /// in a hosted list: H1 offset 0, H2 287 080). Section ids must never equal a row id.
    func testSectionIdsNeverCollideWithRowIds() {
        let idx = index(["G1", "G2", "H1", "H2", "Abreviaturas"])
        let sections = TopicIndexSection.strongSections(idx)
        XCTAssertEqual(sections.map(\.range.lowerBound), [0, 1, 3])
        let rowIds = Set(idx.rows.map { AnyHashable($0.id) })
        for section in sections {
            XCTAssertFalse(rowIds.contains(AnyHashable(section.id)), "«\(section.title)» shares its id with a row")
        }
    }

    func testLemmaKeyedLexiconIsOneSection() {
        let idx = index(["ἀγαπάω", "ἀγάπη", "λόγος"])
        XCTAssertEqual(TopicIndexSection.strongSections(idx).map(\.title), ["Otros temas · 3"])
        XCTAssertEqual(TopicIndexSection.strongSections(index([])), [])
    }

    func testPreviewsShowLemmaTransliterationAndGlosses() throws {
        let g25 = #"<p><grk><blu><b>&#x1F00;&gamma;&alpha;&pi;&#x03AC;&omega;</b></blu></grk></p><p><span style="color:#000080;font-weight:bold;">agapao</span></p><p>tal vez de algo; <i>amar</i> (en sentido social o moral): <span style="color:#800000;">amado, amada, amar, amor.</span></p>"#
        let h1 = "<p><heb><blu>אָב</blu></heb></p><p>1) Padre (<ref>Gén 2:24</ref>).</p>"
        let path = try makeLexicon([("G25", g25), ("G26", ""), ("H1", h1)])
        let db = try ModuleDatabase(path: path)
        let rows = DictionaryTopicIndex(topics: try db.allTopics(prefer: "lexicon")).rows
        let previews = try db.topicPreviews(rowids: rows.map(\.rowid) + [99_999], prefer: "lexicon")
        let p25 = try XCTUnwrap(previews[rows[0].rowid])
        XCTAssertFalse(p25.original.isEmpty, "the Greek lemma")
        XCTAssertTrue(p25.summary.contains("am"), p25.summary)
        XCTAssertEqual(previews[rows[1].rowid], .empty, "an empty article")
        XCTAssertEqual(previews[99_999], .empty, "a row that is gone is not asked again")
        let father = try XCTUnwrap(previews[rows[2].rowid]?.summary)
        XCTAssertTrue(father.hasPrefix("אָב \u{200E}1) Padre"), "in one line the number would go to the other side of the word: \(father)")
    }
}
