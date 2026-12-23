import XCTest
import GRDB
@testable import Espada

/// Regression: a Spanish word glossing a grouped phrase carries several Strong's codes,
/// and taking the first one handed back the Greek article.
///
/// Real Juan 3:16 markup:
///
///     ‹ τὸν12 μονογενῆ13 › <num>G3588</num> <num>G3439</num> <blu>unigénito,</blu>
///
/// Tapping «unigénito» resolved to G3588 («the», 7 053 verses) instead of G3439
/// («unigénito», 9 verses).
@MainActor
final class ContentWordPreferenceTests: XCTestCase {

    private var tempDir: URL!
    private var store: ModuleStore!

    override func setUp() async throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ContentWord-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        store = ModuleStore()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func hit(_ code: String) -> StrongHit {
        StrongHit(strong: code, spanish: "unigénito", greek: "", translit: "", sourceModule: "")
    }

    private func ranked(_ codes: [String], store: ModuleStore?) -> [String] {
        StudySession.preferringContentWords(codes.map(hit), store: store).map(\.strong)
    }

    /// The index opens with Léxico: the first word tapped after a launch is ranked without it,
    /// and «unigénito» opened the article.
    func testWithoutAnIndex_theArticleAndTheObjectMarkerGoLast() {
        XCTAssertEqual(ranked(["G3588", "G3439"], store: nil), ["G3439", "G3588"])
        XCTAssertEqual(ranked(["H853", "H430"], store: nil), ["H430", "H853"])
        XCTAssertEqual(ranked(["G3588", "G3588"], store: nil), ["G3588", "G3588"], "all there is")
    }

    func testSingleHitIsUntouched() {
        let hits = [hit("G3439")]
        XCTAssertEqual(
            StudySession.preferringContentWords(hits, store: store).map(\.strong),
            ["G3439"]
        )
    }

    /// With no modules loaded the store reports zero for every code: the others keep the
    /// interlinear's order, so a missing index never makes the result arbitrary.
    func testUnrankableCodesKeepTheirOrder() {
        XCTAssertEqual(ranked(["G3588", "G3439", "G2316"], store: store), ["G3439", "G2316", "G3588"])
        XCTAssertEqual(ranked(["G2316", "G3439"], store: store), ["G2316", "G3439"])
    }
}

/// A word tapped in a Bible with Strong numbers, all the way to what Léxico is asked for.
@MainActor
final class TappedWordNumberTests: XCTestCase {

    /// The session holds it weakly.
    private var store: ModuleStore?
    override func tearDown() async throws { store = nil }

    /// A module, gone again after the test.
    private func module(_ name: String, _ ending: String, _ store: ModuleStore, _ fill: (Database) throws -> Void) throws -> String {
        let url = store.modulesDirectory.appendingPathComponent("\(name) \(UUID().uuidString).\(ending)")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        try DatabaseQueue(path: url.path).write { d in
            try d.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Version INT, Strong INT)")
            try d.execute(sql: "INSERT INTO Details VALUES (?, ?, 1, 1)", arguments: [name, name])
            try fill(d)
        }
        return url.lastPathComponent
    }

    /// A Bible with these for Juan 3:16 and on.
    private func bible(_ name: String, _ store: ModuleStore, _ verses: [String]) throws -> String {
        try module(name, "bbli", store) { d in
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            for (i, verse) in verses.enumerated() { try d.execute(sql: "INSERT INTO Bible VALUES (43, 3, ?, ?)", arguments: [16 + i, verse]) }
        }
    }

    /// A dictionary or lexicon that takes its time: each spelling of a word is looked for in all
    /// of it. `first` and `last`: the entries at its two ends.
    private func slow(_ table: String, _ ending: String, _ store: ModuleStore, _ number: Int = 1, first: [String] = [], last: [String] = []) throws -> String {
        try module("\(table) de prueba \(number)", ending, store) { d in
            try d.execute(sql: "CREATE TABLE \(table) (Topic TEXT, Definition TEXT)")
            for topic in first { try d.execute(sql: "INSERT INTO \(table) VALUES (?, 'Su artículo.')", arguments: [topic]) }
            try d.execute(sql: """
                INSERT INTO \(table) WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 300000)
                SELECT 'palabra ' || i, 'x' FROM n
                """)
            for topic in last { try d.execute(sql: "INSERT INTO \(table) VALUES (?, 'Su artículo.')", arguments: [topic]) }
        }
    }

    /// Reading these verses, Juan 3:16 and on, in a Bible that has their numbers itself, and the
    /// paths of the `lexicons`. What the session remembers is its own: the last word tapped here
    /// was on every screen drawn by a later test.
    private func reading(
        _ verses: [(text: String, interlinear: String)], slowDictionary: Bool = false, lexicons: [(first: [String], last: [String])] = []
    ) async throws -> (session: StudySession, lexicons: [String]) {
        let putBack = Self.settingsKept()
        addTeardownBlock { @MainActor in putBack() }
        let suite = "TappedWordNumberTests \(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let store = ModuleStore()
        self.store = store
        let text = try bible("Prueba con números Strong", store, verses.map(\.text))
        let map = try bible("Interlineal de prueba", store, verses.map(\.interlinear))
        let dictionary = slowDictionary ? try slow("Dictionary", "dcti", store) : nil
        let others = try lexicons.enumerated().map { try slow("Lexicon", "lexi", store, $0, first: $1.first, last: $1.last) }
        await store.rescan()
        func path(_ file: String) throws -> String { try XCTUnwrap(store.modules.first { $0.filename == file }?.path) }
        let session = StudySession(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        session.store = store
        session.setActiveModule(path: try path(text), kind: .bible)
        session.activeInterlinearPath = try path(map)
        if let dictionary { session.activeDictionaryPath = try path(dictionary) }
        session.goTo(book: 43, chapter: 3, verse: 16)
        await session.reloadChapter()
        return (session, try others.map(path))
    }

    /// Which of the words like it, in the verse open.
    private func tap(_ word: String, _ nth: Int = 0, in session: StudySession) throws {
        session.ensureTokensForSelectedVerse()
        let like = session.selectedVerseTokens.filter { $0.text == word && $0.titleIndex == nil }
        let token = try XCTUnwrap(like.indices.contains(nth) ? like[nth] : nil, "«\(word)» is in the verse")
        session.tapWord(token, verseNumber: session.verse)
    }

    /// Until both panes have had nothing to load for a while.
    private func settle(_ session: StudySession, _ what: String) async throws {
        let end = Date().addingTimeInterval(10)
        var still = 0
        while still < 8, Date() < end {
            try await Task.sleep(for: .milliseconds(20))
            still = session.isResolvingStrongs || session.isLoadingLexicon || session.isLoadingDictionary ? 0 : still + 1
        }
        XCTAssertEqual(still, 8, "\(what): still loading")
    }

    /// What Léxico has for the words of a verse, tapped in a Bible that has their numbers itself.
    private func numbers(
        of words: [String], in verse: String, interlinear: String
    ) async throws -> [(hits: [StrongHit], sameNumber: [String])] {
        try await numbers(of: words.map { ($0, 0) }, in: verse, interlinear: interlinear)
    }

    /// `words`: each with which of those like it in the verse. `next`: the verse after it, gone to
    /// as soon as each is tapped, by a voice reading aloud or by hand. `whileLoading`: each is
    /// tapped while the dictionary, a slow one, still looks for the word before.
    private func numbers(
        of words: [(text: String, nth: Int)], in verse: String, interlinear: String,
        next: (text: String, interlinear: String)? = nil, byVoice: Bool = false, whileLoading: Bool = false
    ) async throws -> [(hits: [StrongHit], sameNumber: [String])] {
        let (session, _) = try await reading([(verse, interlinear)] + (next.map { [$0] } ?? []), slowDictionary: whileLoading)
        var found: [(hits: [StrongHit], sameNumber: [String])] = []
        for (word, nth) in words {
            session.selectVerse(16)
            if whileLoading, !found.isEmpty {
                try await Task.sleep(for: .milliseconds(30))
                XCTAssertTrue(session.isLoadingDictionary, "\(word): the word before is still loading")
            }
            try tap(word, nth, in: session)
            if next != nil { if byVoice { session.followReading(17) } else { session.selectVerse(17) } }
            try await settle(session, word)
            XCTAssertEqual(session.strongCode, session.strongHits.first?.strong, "\(word): Léxico opens the first")
            found.append((session.strongHits, session.lexiconStudyContext.relatedSpanish))
        }
        return found
    }

    /// The tap found G3439. The interlinear then brought the Greek word with its list as it stands
    /// there, the article first, and Léxico goes by the first: it opened «el, este, ese».
    func test_itsOwnNumber_staysTheFirst_whenTheInterlinearAddsTheGreek() async throws {
        let found = try await numbers(
            of: ["unigénito", "Hijo"],
            in: "Hijo <num>G3588</num> <num>G5207</num> unigénito <num>G3588</num> <num>G3439</num>.",
            interlinear: "‹ <grk>τὸν9 υἱὸν10</grk> › ton huion <num>G3588</num> <num>G5207</num> DASM NASM <blu>Hijo</blu> "
                + "‹ <grk>τὸν12 μονογενῆ13</grk> › ton monogenê <num>G3588</num> <num>G3439</num> DASM JASM <blu>unigénito.</blu>")
        XCTAssertEqual(found.map { $0.hits.map(\.strong) }, [["G3439", "G3588"], ["G5207", "G3588"]])
        for word in found { XCTAssertFalse(word.hits.first?.greek.isEmpty ?? true, "with its Greek") }
    }

    /// Where the interlinear has the same Spanish word on another number, the Bible's own stands.
    func test_itsOwnNumber_isNotTheInterlinearsForThatWord() async throws {
        let found = try await numbers(
            of: ["senda"], in: "La <num>G3588</num> senda <num>G5147</num>.",
            interlinear: "‹ <grk>τὴν1 ὁδόν2</grk> › tên hodon <num>G3588</num> <num>G3598</num> DASF NASF <blu>senda.</blu>")
        XCTAssertEqual(found.map { $0.hits.map(\.strong) }, [["G5147"]])
        XCTAssertEqual(found.first?.hits.first?.spanish, "senda")
    }

    /// A word with no number after it carries that of the word before, and Léxico opened that one's
    /// entry. The interlinear knows whose it is.
    func test_theNumberOfTheWordBefore_givesWayToTheInterlinear() async throws {
        let verse = "Hijo <num>G3588</num> <num>G5207</num> unigénito <num>G3588</num> <num>G3439</num>, "
            + "para que <num>G2443</num> viva <num>G2198</num> siempre."
        let interlinear = "‹ <grk>τὸν9 υἱὸν10</grk> › ton huion <num>G3588</num> <num>G5207</num> DASM NASM <blu>Hijo</blu> "
            + "‹ <grk>τὸν12 μονογενῆ13</grk> › ton monogenê <num>G3588</num> <num>G3439</num> DASM JASM <blu>unigénito,</blu> "
            + "<grk>→</grk> <span style=\"color:#C0C0C0;\">para</span> <grk>ἵνα14</grk> hina <num>G2443</num> C <blu>que</blu> "
            + "<grk>ζῇ15</grk> zê <num>G2198</num> VPAS3S <blu>viva</blu>"
        let found = try await numbers(of: ["para", "unigénito", "siempre"], in: verse, interlinear: interlinear)
        XCTAssertEqual(found.map { $0.hits.first?.strong }, ["G2443", "G3439", "G2198"], "and where the interlinear has none, it stays")
        XCTAssertFalse(found[0].hits.first?.greek.isEmpty ?? true, "with its Greek")
        XCTAssertEqual(found[0].hits.first?.spanish, "para")
        XCTAssertEqual(found[1].sameNumber, ["unigénito"], "«para» is not another word with its number")
    }

    private func grey(_ word: String) -> String { "<span style=\"color:#C0C0C0;\">\(word)</span>" }

    /// Each «de» of a verse opened the word beside the first.
    func test_aWordThatStandsThereSeveralTimes_isTheOneTapped() async throws {
        // «Carta de Marta, hija de Ana, y de Eva»: the last «de» has no word of the original.
        let interlinear = "<grk>α1</grk> a <num>G1992</num> N <blu>Carta</blu> <grk>→</grk> \(grey("de")) <grk>β2</grk> b <num>G3136</num> N <blu>Marta</blu>, "
            + "<grk>γ3</grk> g <num>G2364</num> N <blu>hija</blu> <grk>→</grk> \(grey("de")) <grk>δ4</grk> d <num>G451</num> N <blu>Ana</blu>, "
            + "• <blu>y</blu> • <blu>de</blu> <grk>ε5</grk> e <num>G2096</num> N <blu>Eva</blu>"
        let tokens = StrongResolve.parseStrongsMapTokens(interlinear)
        func there(_ index: Int, of verse: String) -> String? {
            let words = VerseWordMap.words(in: verse).map(\.text)
            return StrongResolve.tapped(words[index], at: index, of: words, in: tokens).map { "\($0.spanish) \($0.strongs)" }
        }
        let verse = "Carta de Marta, hija de Ana, y de Eva."
        XCTAssertEqual([1, 4, 5].map { there($0, of: verse) }, [#"de ["G3136"]"#, #"de ["G451"]"#, #"Ana ["G451"]"#])
        XCTAssertEqual(there(7, of: verse), "de []", "it is there, and has no number")
        // A verse worded another way: that «de» all the same, and none for what is not there.
        XCTAssertEqual([1, 5, 8].map { there($0, of: "Epístola de Marta, la hija DE Ana de Belén.") }, [#"de ["G3136"]"#, #"DE ["G451"]"#, nil])
        XCTAssertTrue(StrongResolve.adding("de", in: tokens).isEmpty, "by the word alone there is no telling which")
        let tagged = StrongResolve.parseWordStrongTokens("Carta <num>G1992</num> de Marta <num>G3136</num>")
        XCTAssertNil(StrongResolve.tapped("Marta", at: 2, of: ["Carta", "de", "Marta"], in: tagged), "only an interlinear has them all")

        // And with a finger, under a title that has one more.
        let found = try await numbers(
            of: [("de", 0), ("de", 1), ("de", 2), ("Ana", 0)], in: "<p><b>Carta de prueba</b></p>Carta de Marta, hija de Ana, y de Eva.",
            interlinear: interlinear)
        XCTAssertEqual(found.map { $0.hits.map(\.strong) }, [["G3136"], ["G451"], [], ["G451"]])
        XCTAssertEqual(found.map { $0.hits.first?.spanish }, ["de", "de", nil, "Ana"])

        // And on at once to a verse that has other words in their places.
        for byVoice in [true, false] {
            let gone = try await numbers(
                of: [("de", 0), ("de", 1), ("de", 2), ("Ana", 0)], in: "Carta de Marta, hija de Ana, y de Eva.", interlinear: interlinear,
                next: ("Eva, hija de Marta, y de Ana, de Carta.", "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu> <grk>δ2</grk> d <num>G9</num> P <blu>de</blu>"),
                byVoice: byVoice)
            XCTAssertEqual(gone.map { $0.hits.map(\.strong) }, [["G3136"], ["G451"], [], ["G451"]], byVoice ? "by the voice" : "by hand")
        }
    }

    private let twoDaughters = "<grk>γ1</grk> g <num>G2364</num> N <blu>Hija</blu> <grk>δ2</grk> d <num>G451</num> N <blu>Ana</blu>, "
        + "• <blu>hija</blu> <grk>ε3</grk> e <num>G2096</num> N <blu>Eva</blu>"

    /// The change of verse just before looked the word up as well, by itself: it opened the other one.
    func test_aWordWithoutANumber_opensNoneLikeIt() async throws {
        let interlinear = twoDaughters
        let found = try await numbers(of: ["Hija", "hija", "Eva"], in: "Hija Ana, hija Eva.", interlinear: interlinear)
        XCTAssertEqual(found.map { $0.hits.map(\.strong) }, [["G2364"], [], ["G2096"]])
        let quick = try await numbers(
            of: [("Hija", 0), ("hija", 0), ("Eva", 0)], in: "Hija Ana, hija Eva.", interlinear: interlinear, whileLoading: true)
        XCTAssertEqual(quick.map { $0.hits.map(\.strong) }, [["G2364"], [], ["G2096"]], "tapped while the word before was loading")
    }

    /// Another lexicon looked the word up by itself too: «hija», which has no number, got that of
    /// the other one. And what it was still reading came over the word tapped meanwhile.
    func test_aChangeOfLexicon_keepsToTheWordTapped() async throws {
        let (session, lexicons) = try await reading(
            [("Hija Ana, hija Eva.", twoDaughters)],
            lexicons: [(first: ["G2096"], last: []), (first: [], last: []), (first: [], last: ["G2364"])])
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        try tap("hija", in: session)
        try await settle(session, "hija")
        XCTAssertNil(session.strongCode)
        session.setActiveModule(path: lexicons[1], kind: .lexicon)
        try await settle(session, "another lexicon")
        XCTAssertNil(session.strongCode, "still none")
        XCTAssertNil(session.lexiconEntry)
        XCTAssertNotNil(session.lexiconError, "and Léxico says so")

        try tap("Hija", in: session)
        try await settle(session, "Hija")
        XCTAssertEqual(session.lexiconEntry?.topic, "G2364")
        // It is looked for in all of the first, all of the second, and is the last of the third:
        // «Eva», the first of the first, is there long before.
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        for _ in 0..<1000 where !session.isLoadingLexicon { await Task.yield() }
        XCTAssertTrue(session.isLoadingLexicon, "being read")
        try tap("Eva", in: session)
        try await settle(session, "Eva")
        XCTAssertEqual(session.strongCode, "G2096")
        XCTAssertEqual(session.lexiconEntry?.topic, "G2096")

        // A search in the dictionary stops it too. Léxico stays on its number, not empty.
        session.setActiveModule(path: lexicons[1], kind: .lexicon)
        for _ in 0..<1000 where !session.isLoadingLexicon { await Task.yield() }
        XCTAssertTrue(session.isLoadingLexicon, "being read")
        session.searchDictionary("Marta")
        try await settle(session, "a search")
        XCTAssertEqual(session.selectedWord, "Marta")
        XCTAssertEqual(session.lexiconEntry?.topic, "G2096")
    }

    /// The menus' green dots, which say who has the word, were still those of the one before.
    func test_aWordWithoutANumber_hasItsOwnDots() async throws {
        let (session, lexicons) = try await reading([("Hija Ana, hija Eva.", twoDaughters)], lexicons: [(first: ["G2364"], last: [])])
        func dot(_ word: String) async throws -> Bool {
            let before = session.lexiconAvailability[lexicons[0]] ?? false
            try tap(word, in: session)
            let end = Date().addingTimeInterval(3)
            while session.lexiconAvailability[lexicons[0]] ?? false == before, Date() < end { try await Task.sleep(for: .milliseconds(20)) }
            return session.lexiconAvailability[lexicons[0]] ?? false
        }
        let its = try await dot("Hija"), none = try await dot("hija")
        XCTAssertTrue(its)
        XCTAssertFalse(none)
    }

    /// At each verse read aloud the panes of the word showed a spinner, and a long entry went back
    /// to its top.
    func test_theVoiceGoingOn_leavesThePanesOfTheWordAlone() async throws {
        let (session, _) = try await reading(
            [("Hija Ana, hija Eva.", twoDaughters), ("Eva.", "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu>")],
            slowDictionary: true, lexicons: [(first: ["G2364"], last: [])])
        try tap("Hija", in: session)
        try await settle(session, "Hija")
        XCTAssertEqual(session.lexiconEntry?.topic, "G2364")
        session.followReading(17)
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(10))
            if session.isLoadingDictionary || session.isLoadingLexicon { return XCTFail("a pane is read again") }
        }
        XCTAssertEqual(session.verse, 17)
        XCTAssertEqual(session.lexiconEntry?.topic, "G2364")

        session.handleMemoryPressure()
        XCTAssertNil(session.lexiconEntry)
        session.followReading(16)
        try await settle(session, "after the memory ran low")
        XCTAssertEqual(session.lexiconEntry?.topic, "G2364", "emptied to save memory, they are filled again")
    }

    /// The interlinear sets in grey what the Spanish adds to a word of the original, its arrow to it.
    func test_aGreyWordOfTheInterlinear_isOfTheWordItsArrowPointsAt() {
        let raw = "<grk>→</grk> \(grey("de")) <grk>→</grk> \(grey("tal")) <grk>Οὕτω1</grk> Houtô <num>G3779</num> B <blu>manera</blu> "
            + "<grk>ὁ17</grk> ho <num>G3588</num> DNSM <blu>aquel</blu> <grk>←</grk> \(grey("que")) <grk>→</grk> \(grey("se")) "
            + "<grk>ἀπόληται22</grk> apolêtai <num>G622</num> VAMS3S <blu>pierda</blu> <grk>←</grk> \(grey("todo"))"
        let tokens = StrongResolve.parseInterlinearTokens(raw)
        XCTAssertEqual(tokens.map { "\($0.before) \($0.spanish) \($0.after)" }, [#"["de", "tal"] manera []"#, #"[] aquel ["que"]"#, #"["se"] pierda ["todo"]"#])
        XCTAssertEqual(StrongResolve.adding("Que", in: tokens).map(\.strongs), [["G3588"]], "whatever its capitals")
        XCTAssertEqual(StrongResolve.adding("tal", in: tokens).map(\.greek), ["Οὕτω"])
        XCTAssertTrue(StrongResolve.adding("t", in: tokens).isEmpty, "the whole word")
        XCTAssertTrue(StrongResolve.adding("manera", in: tokens).isEmpty, "not one with its own")
    }

    /// «para» opened εἰς in Juan 3:16: the grammar code of «en P G1519» was read as its Spanish word.
    func test_aTaggedBiblesGrammarCodes_areNotItsWords() {
        let raw = "en <tvm>P</tvm> <num>G1519</num> Dios <tvm>DNSM</tvm> <tvm>NNSM</tvm> <num>G3588</num> <num>G2316</num> "
            + "amó <num>G25</num> (<num>G5656</num>) la luz <tvm>NASN</tvm> <num>G5457</num>"
        let tokens = StrongResolve.parseWordStrongTokens(raw)
        XCTAssertEqual(tokens.map { "\($0.spanish) \($0.strongs)" }, [#"en ["G1519"]"#, #"Dios ["G3588", "G2316"]"#, #"amó ["G25"]"#, #"luz ["G5457"]"#])
        XCTAssertTrue(StrongResolve.chooseTokens(word: "para", wordIndex: nil, tokens: tokens).isEmpty)
        // Another copy of that Bible has each tag raised.
        let raised = raw.replacingOccurrences(of: "(<(tvm|num)>[^<]*</\\2>)", with: "<sup>$1</sup>", options: .regularExpression)
        XCTAssertTrue(raised.contains("<sup><num>G3588</num></sup> <sup><num>G2316</num></sup>"))
        XCTAssertEqual(StrongResolve.parseWordStrongTokens(raised), tokens)
        // Numbers from 9000 are a Hebrew prefix's or ending's, and no word's.
        XCTAssertEqual(StrongResolve.parseWordStrongTokens("palabra <num>H9001</num> <num>H1961</num> otra <num>H9014</num>").map(\.strongs), [["H1961"]])
    }

    func test_aSmallWord_isNotTheBeginningOfALongerOne() {
        for (small, long) in [("de", "dejó"), ("a", "amó"), ("la", "labios"), ("se", "señor"), ("sin", "sino")] {
            XCTAssertEqual(StrongResolve.scoreTokenMatch(word: small, spanish: long), 0, "«\(small)» in «\(long)»")
        }
        XCTAssertGreaterThanOrEqual(StrongResolve.scoreTokenMatch(word: "el", spanish: "el principio"), 70, "of a phrase it is")
        XCTAssertGreaterThanOrEqual(StrongResolve.scoreTokenMatch(word: "rey", spanish: "reyes"), 70, "another form of a short word still matches")
        XCTAssertEqual(StrongResolve.scoreTokenMatch(word: "Él", spanish: "el"), 100)
    }

    func test_onlyTheNumberOfTheWordBefore_isAGuess() {
        func guessed(_ verse: String) -> [String] {
            VerseTokenizer.tokenize(rawScripture: verse, verse: 1).filter { $0.kind == .word && $0.numberIsGuessed }.map(\.text)
        }
        XCTAssertEqual(guessed("El hijo <num>G5207</num>, para que <num>G2443</num> viva <num>G2198</num> siempre."), ["para", "siempre"])
        XCTAssertEqual(
            guessed("<grk>ἐν1</grk> <num>G1722</num> <blu>En</blu> <grk>ἀρχῇ2</grk> <num>G746</num> <blu>el principio</blu>"), [],
            "the interlinear sets each number before its Spanish")
    }
}

/// A number tapped in a verse that has it more than once: which of its places was meant.
@MainActor
final class PlacesOfANumberTests: XCTestCase {
    private func places(_ glosses: String...) -> [StrongHit] {
        glosses.enumerated().map { StrongHit(strong: "G25", spanish: $1, greek: "g\($0)", translit: "", sourceModule: "") }
    }

    private func chosen(_ word: String, of glosses: [StrongHit]) -> [String] {
        StudySession.hits(glosses, standingFor: word).map { "\($0.greek) \($0.spanish)" }
    }

    func test_theOneWithItsWord_alsoInsideALongerGloss() {
        XCTAssertEqual(chosen("puente", of: places("casa", "puente")), ["g1 puente"])
        XCTAssertEqual(chosen("puente", of: places("la casa", "el puente viejo")), ["g1 el puente viejo"])
        XCTAssertEqual(chosen("mar", of: places("la sal", "el mar")), ["g1 el mar"], "a short word, whole")
        XCTAssertEqual(chosen("caminaba", of: places("la casa", "él caminaría")), ["g1 él caminaría"], "another form of it")
    }

    func test_anArticleIsNotTheBeginningOfTheWord() {
        XCTAssertEqual(chosen("lago", of: places("la casa", "el lago")), ["g1 el lago"])
        XCTAssertEqual(chosen("elefante", of: places("el puente", "un elefante")), ["g1 un elefante"])
    }

    func test_withoutAWord_theOnesWithoutAny() {
        XCTAssertEqual(chosen("", of: places("casa", "", "•")), ["g1 ", "g2 •"])
    }

    func test_wordedAnotherWay_allOfThem_unnamed() {
        XCTAssertEqual(chosen("puente", of: places("la casa", "el lago")), ["g0 ", "g1 "])
    }
}

/// Frequency ranking itself, exercised directly against a built index — this is the part
/// that decides which code a grouped phrase resolves to.
final class ContentWordRankingTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("Ranking-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    /// Build an index where G3588 is ubiquitous and G3439 is rare, as in the real text.
    private func makeIndex() throws -> StrongIndex {
        var verses: [(Int, Int, Int, String)] = []
        for v in 1...60 {
            verses.append((40, 1, v, "<num>G3588</num> <blu>el</blu>"))
        }
        verses.append((43, 3, 16, "<num>G3588</num> <num>G3439</num> <blu>unigénito</blu>"))
        verses.append((43, 1, 14, "<num>G3439</num> <blu>unigénito</blu>"))
        verses.append((43, 3, 16, "<num>G5207</num> <blu>Hijo</blu>"))

        let biblePath = tempDir.appendingPathComponent("mini.bbli").path
        let bible = try DatabaseQueue(path: biblePath)
        try bible.write { d in
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            for (b, c, v, s) in verses {
                try d.execute(sql: "INSERT INTO Bible VALUES (?, ?, ?, ?)", arguments: [b, c, v, s])
            }
        }
        let index = try StrongIndex(url: tempDir.appendingPathComponent("index.sqlite"))
        try index.rebuild(from: .init(path: biblePath))
        return index
    }

    func testCommonArticleLosesToTheRareContentWord() throws {
        let index = try makeIndex()
        XCTAssertEqual(index.occurrenceCount(of: "G3588"), 61)
        XCTAssertEqual(index.occurrenceCount(of: "G3439"), 2)

        // The ranking rule: fewest occurrences wins.
        let ranked = ["G3588", "G3439"].sorted {
            index.occurrenceCount(of: $0) < index.occurrenceCount(of: $1)
        }
        XCTAssertEqual(ranked.first, "G3439", "the article must not win")
    }

    func testRankingGeneralisesToOtherGroupedPhrases() throws {
        let index = try makeIndex()
        let ranked = ["G3588", "G5207"].sorted {
            index.occurrenceCount(of: $0) < index.occurrenceCount(of: $1)
        }
        XCTAssertEqual(ranked.first, "G5207", "«Hijo» must resolve to Son, not the article")
    }
}
