import XCTest
import GRDB
@testable import Espada

/// Kevin 2026-11-14: «no quiero tener que entrar al Índice para buscar una palabra cuando la
/// barra de búsqueda está ahí a primera vista» — for Diccionario and Léxico. The first-sight
/// search bar shows the index under it while a word is looked up (compact widths), and Return
/// finds what the index finds.
@MainActor
final class SearchBarLookupTests: XCTestCase {
    private var tempDir: URL!
    /// `StudySession.store` is weak: the test case keeps the store alive.
    private var store: ModuleStore!
    /// A search saves the study word and dictionary; put back what the host app had.
    private static let savedKeys = [
        "espada.selectedWord", "espada.strongCode", "espada.lookedUpAlone", "espada.dictionary", "espada.dictionary.filename",
        ModulePositionMemory.storageKey,
    ]
    private var savedDefaults: [String: Any] = [:]

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("SearchBarLookupTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        DictionaryTopicIndexCache.shared.clear()
        store = ModuleStore()
        let d = UserDefaults.standard
        savedDefaults = Self.savedKeys.reduce(into: [:]) { $0[$1] = d.object(forKey: $1) }
    }

    override func tearDownWithError() throws {
        store = nil
        let d = UserDefaults.standard
        for key in Self.savedKeys {
            if let v = savedDefaults[key] { d.set(v, forKey: key) } else { d.removeObject(forKey: key) }
        }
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

    private var dictionaryRows: [(String, String)] {
        [
            ("JUSTICIA", "<p>Cualidad de justo.</p>"),
            ("JUSTIFICACIÓN", "<p>Acto de Dios por el cual declara justo al pecador.</p>"),
            ("JERUSALÉN", "<p>Ciudad santa.</p>"),
            ("JERUSALEN NUEVA", "<p>La ciudad celestial.</p>"),
            ("RESURRECCIÓN", "<p>Primer artículo.</p>"),
            ("RESURRECCIÓN", "<p>Segundo artículo.</p>"),
            ("AMOR", "<p>Afecto profundo.</p>"),
            ("1500", "<p>Cadena temática 1500.</p>"),
        ]
    }

    // MARK: - Exact topic of a typed word

    func test_exactRow_ignoresCaseAndAccents() {
        let idx = DictionaryTopicIndex(topics: dictionaryRows.enumerated().map { DictionaryTopic(rowid: Int64($0.offset + 1), topic: $0.element.0) })
        XCTAssertEqual(idx.exactRow(for: "justificacion")?.topic, "JUSTIFICACIÓN")
        XCTAssertEqual(idx.exactRow(for: "  Jerusalen ")?.topic, "JERUSALÉN")
        XCTAssertEqual(idx.exactRow(for: "1500")?.topic, "1500")
    }

    func test_exactRows_keepsHomographsTogether() {
        let idx = DictionaryTopicIndex(topics: dictionaryRows.enumerated().map { DictionaryTopic(rowid: Int64($0.offset + 1), topic: $0.element.0) })
        XCTAssertEqual(idx.exactRows(for: "resurreccion").map(\.topic), ["RESURRECCIÓN", "RESURRECCIÓN"])
        XCTAssertEqual(idx.exactRows(for: "jerusalen").map(\.topic), ["JERUSALÉN"], "«Jerusalén nueva» is a neighbour, not the word")
        XCTAssertTrue(idx.exactRows(for: "justifi").isEmpty)
    }

    func test_exactRow_isNilForAPrefixOrNothing() {
        let idx = DictionaryTopicIndex(topics: dictionaryRows.enumerated().map { DictionaryTopic(rowid: Int64($0.offset + 1), topic: $0.element.0) })
        XCTAssertNil(idx.exactRow(for: "justifi"), "a neighbour is never taken for the word")
        XCTAssertNil(idx.exactRow(for: "zzz"))
        XCTAssertNil(idx.exactRow(for: ""))
        XCTAssertNil(idx.exactRow(for: "¡¿"))
    }

    // MARK: - Index under the search bar

    func test_lookup_staysUpUntilATopicOpensOrItEnds() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows)
        let browser = TopicIndexBrowser(prefer: "dictionary")
        await browser.load(path: dict)
        XCTAssertFalse(browser.isLookingUp)

        browser.beginLookup()
        XCTAssertTrue(browser.isLookingUp)
        browser.close() // ⓧ clears the word while the field keeps the focus
        XCTAssertTrue(browser.isLookingUp, "clearing the word keeps the index up for the next one")

        let row = try XCTUnwrap(browser.exactRow(for: "justificacion", path: dict))
        browser.open(row, path: dict, store: store)
        XCTAssertFalse(browser.isLookingUp, "the opened topic's article takes the screen")
        try await waitFor { browser.browsed?.loaded == true }
        XCTAssertEqual(browser.browsed?.entry?.topic, "JUSTIFICACIÓN")

        browser.beginLookup()
        browser.endLookup()
        XCTAssertFalse(browser.isLookingUp)
    }

    func test_exactRow_answersOnlyForTheBuiltModule() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows)
        let browser = TopicIndexBrowser(prefer: "dictionary")
        XCTAssertNil(browser.exactRow(for: "amor", path: dict), "index not built yet: the search runs instead")
        await browser.load(path: dict)
        XCTAssertEqual(browser.exactRow(for: "amor", path: dict)?.topic, "AMOR")
        XCTAssertNil(browser.exactRow(for: "amor", path: "/otro.dcti"))
        XCTAssertNil(browser.exactRow(for: "amor", path: nil))
    }

    // MARK: - Return / «Buscar» in Diccionario

    private func session(_ dict: String, store: ModuleStore) -> StudySession {
        let session = StudySession()
        session.store = store
        session.activeDictionaryPath = dict
        return session
    }

    /// Through `searchDictionary` itself (its cleaning and scheduled reload).
    private func searched(_ dict: String, store: ModuleStore, word: String) async throws -> StudySession {
        let s = session(dict, store: store)
        s.searchDictionary(word)
        try await waitFor { !s.dictionaryResults.isEmpty || (s.dictionaryError != nil && !s.isLoadingDictionary) }
        return s
    }

    /// The bug behind the request: the Índice finds «justificacion», Buscar said «Sin entrada»
    /// (accent spellings were expanded only up to 16, and SQLite NOCASE folds only A–Z).
    func test_typedWordWithoutAccents_findsTheAccentedTopic() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows + [("CORAZON", "<p>El centro.</p>"), ("Fe", "<p>Confianza.</p>")])
        let s = try await searched(dict, store: store, word: "justificacion")
        XCTAssertEqual(s.dictionaryResults.map(\.topic), ["JUSTIFICACIÓN"])
        XCTAssertNil(s.dictionaryError)
        XCTAssertEqual(s.selectedWord, "justificación", "the study word takes the dictionary's accents")
        // But a word loses none to it, and keeps its small letters.
        for (word, topic) in [("corazón", "CORAZON"), ("fe", "Fe")] {
            let s = try await searched(dict, store: store, word: word)
            XCTAssertEqual(s.dictionaryResults.map(\.topic), [topic])
            XCTAssertEqual(s.selectedWord, word)
        }
    }

    /// Two accents missing: the search guesses only one, and the index finds the rest.
    func test_typedWordWithoutBothOfItsAccents_isFoundByTheIndex() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows + [("ANDRÉS PÉREZ", "<p>Un nombre.</p>")])
        let s = try await searched(dict, store: store, word: "andres perez")
        XCTAssertEqual(s.dictionaryResults.map(\.topic), ["ANDRÉS PÉREZ"])
        XCTAssertEqual(s.selectedWord, "andrés pérez")
        s.selectionSource = .navigation
        await s.reloadDictionary()
        XCTAssertEqual(s.dictionaryResults.map(\.topic), ["ANDRÉS PÉREZ"], "and after a verse move without it")
    }

    /// Review finding: a verse move reloads under `.navigation` (and a relaunch restores the
    /// word the same way) — the typed word must still find its article.
    func test_foundTopic_survivesAReloadAfterAVerseMove() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows)
        let s = try await searched(dict, store: store, word: "justificacion")
        s.selectionSource = .navigation
        await s.reloadDictionary()
        XCTAssertEqual(s.dictionaryResults.map(\.topic), ["JUSTIFICACIÓN"])
    }

    /// Review finding: a prefix neighbour found by spelling must not hide the word's own topic,
    /// which the index highlights.
    func test_wordsOwnTopic_comesBeforeAPrefixNeighbour() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows)
        let s = try await searched(dict, store: store, word: "jerusalen")
        XCTAssertEqual(s.dictionaryResults.map(\.topic), ["JERUSALÉN", "JERUSALEN NUEVA"])
    }

    /// Re-review finding: `DictEntry.id` is the topic, so two articles with the same topic text
    /// would share a List id. One per topic, as the spelling probes give; ids stay unique.
    func test_homographs_showOneArticlePerTopic() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows)
        let s = try await searched(dict, store: store, word: "resurreccion")
        XCTAssertEqual(s.dictionaryResults.map(\.plain), ["Primer artículo."])
        XCTAssertEqual(Set(s.dictionaryResults.map(\.id)).count, s.dictionaryResults.count)
    }

    /// Re-review finding: a word cleared or replaced while the fallback was still looking must
    /// not be overwritten by the found spelling.
    func test_wordChangedMeanwhile_isNotRespelled() async throws {
        // Big enough that the first index build is still running when the word changes.
        let rows = dictionaryRows + (1...60_000).map { ("TEMA \($0)", "<p>x</p>") }
        let dict = try makeModule("big.dcti", table: "Dictionary", rows)
        let s = session(dict, store: store)
        s.selectedWord = "justificacion"
        s.selectionSource = .search
        let reload = Task { @MainActor in await s.reloadDictionary() }
        try await waitFor { s.isLoadingDictionary }
        s.selectedWord = "fe" // ⓧ + another word, or a tap, before the index answered
        await reload.value
        XCTAssertEqual(s.selectedWord, "fe")
    }

    func test_wordFoundBySpelling_isUnchanged() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows)
        let s = try await searched(dict, store: store, word: "amor")
        XCTAssertEqual(s.dictionaryResults.map(\.topic), ["AMOR"])
        XCTAssertEqual(s.selectedWord, "amor", "found by spelling: the typed word stays")
    }

    func test_typedWordWithNoTopic_stillSaysSinEntrada() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows)
        let s = session(dict, store: store)
        s.selectedWord = "xilofono"
        s.selectionSource = .search
        await s.reloadDictionary()
        XCTAssertTrue(s.dictionaryResults.isEmpty)
        XCTAssertTrue(s.dictionaryError?.hasPrefix("Sin entrada") == true)
    }

    /// Bible word taps keep their own path (the search + Strong bridge): a tapped «amó»
    /// must never open «Amo».
    func test_wordTap_doesNotUseTheIndexFallback() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows + [("AMO", "<p>El dueño.</p>")])
        let s = session(dict, store: store)
        s.selectedWord = "amó"
        s.selectionSource = .wordTap
        await s.reloadDictionary()
        XCTAssertEqual(s.dictionaryResults.map(\.topic), [])
        XCTAssertEqual(s.selectedWord, "amó")
        // Typed, it may: the Índice shows it, too.
        let typed = try await searched(dict, store: store, word: "amó")
        XCTAssertEqual(typed.dictionaryResults.map(\.topic), ["AMO"])

        // A Bible printed without accents has the word all the same, and it stays as it is there.
        s.selectedWord = "justificacion"
        await s.reloadDictionary()
        XCTAssertEqual(s.dictionaryResults.map(\.topic), ["JUSTIFICACIÓN"])
        XCTAssertEqual(s.selectedWord, "justificacion")
    }

    func test_studySpelling_lowercasesAllCapsHeadwordsOnly() {
        XCTAssertEqual(StudySession.studySpelling(ofTopic: "JUSTIFICACIÓN"), "justificación")
        XCTAssertEqual(StudySession.studySpelling(ofTopic: "Jerusalén"), "Jerusalén")
        XCTAssertEqual(StudySession.studySpelling(ofTopic: "<b>AMOR</b>"), "amor")
    }

    // MARK: - Return routing (which text opens straight from the index)

    func test_dictionaryReturn_opensFromTheIndexOnlyWhatTheSearchRefuses() async throws {
        let dict = try makeModule("dic.dcti", table: "Dictionary", dictionaryRows)
        let browser = TopicIndexBrowser(prefer: "dictionary")
        await browser.load(path: dict)
        XCTAssertEqual(browser.dictionarySubmitRow("1500", path: dict)?.topic, "1500", "a Thompson chain number")
        XCTAssertNil(browser.dictionarySubmitRow("justificacion", path: dict), "the study search finds it (with its dots)")
        XCTAssertNil(browser.dictionarySubmitRow("1501", path: dict), "no such topic: the search says why")
    }

    func test_lexiconReturn_codesSearchOtherTopicsOpen() async throws {
        let lexi = try makeModule("lex.lexi", table: "Lexicon", [
            ("G25", "<p>agapao: amar</p>"), ("G26", "<p>agape: amor</p>"), ("ἀγάπη", "<p>amor</p>"),
        ])
        let browser = TopicIndexBrowser(prefer: "lexicon")
        await browser.load(path: lexi)
        XCTAssertNil(browser.lexiconSubmitRow("G26", path: lexi), "a code goes to the study search (concordance)")
        XCTAssertEqual(browser.lexiconSubmitRow("αγαπη", path: lexi)?.topic, "ἀγάπη", "a lemma topic opens")
        XCTAssertNil(browser.lexiconSubmitRow("amor", path: lexi), "a Spanish word that is no topic here: Spanish → Strong")
        XCTAssertNil(browser.lexiconSubmitRow("ἀγάπη", path: "/otro.lexi"))
    }

    // MARK: - What each search takes

    func test_canSearchDictionary_refusesBareNumbers() {
        XCTAssertTrue(StudySession.canSearchDictionary("amor"))
        XCTAssertTrue(StudySession.canSearchDictionary("G25"))
        XCTAssertFalse(StudySession.canSearchDictionary("1500"), "a Thompson chain topic opens from the index instead")
        XCTAssertFalse(StudySession.canSearchDictionary("   "))
    }

    func test_isLexiconCode_onlyStrongNumbers() {
        XCTAssertTrue(StudySession.isLexiconCode("G25"))
        XCTAssertTrue(StudySession.isLexiconCode(" h3068 "))
        XCTAssertFalse(StudySession.isLexiconCode("ἀγάπη"), "a Greek lemma topic opens from the index")
        XCTAssertFalse(StudySession.isLexiconCode("amor"))
        XCTAssertFalse(StudySession.isLexiconCode(""))
    }

    private func waitFor(_ condition: () -> Bool, timeout: TimeInterval = 5) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < end else { return XCTFail("timed out") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
