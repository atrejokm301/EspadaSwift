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
    /// What the session remembers for the next launch.
    private var settings: UserDefaults?
    override func tearDown() async throws { (store, settings) = (nil, nil) }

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
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        self.settings = settings
        let session = StudySession(defaults: settings)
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

    /// What Léxico has for a word: the numbers, the verse's words with the first of them, and the line.
    private typealias Found = (hits: [StrongHit], sameNumber: [String], link: WordLink?)

    /// What Léxico has for the words of a verse, tapped in a Bible that has their numbers itself.
    private func numbers(
        of words: [String], in verse: String, interlinear: String
    ) async throws -> [Found] {
        try await numbers(of: words.map { ($0, 0) }, in: verse, interlinear: interlinear)
    }

    /// `words`: each with which of those like it in the verse. `next`: the verse after it, gone to
    /// as soon as each is tapped, by a voice reading aloud or by hand. `whileLoading`: each is
    /// tapped while the dictionary, a slow one, still looks for the word before.
    private func numbers(
        of words: [(text: String, nth: Int)], in verse: String, interlinear: String,
        next: (text: String, interlinear: String)? = nil, byVoice: Bool = false, whileLoading: Bool = false
    ) async throws -> [Found] {
        let (session, _) = try await reading([(verse, interlinear)] + (next.map { [$0] } ?? []), slowDictionary: whileLoading)
        var found: [Found] = []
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
            found.append((session.strongHits, session.lexiconStudyContext.relatedSpanish, session.wordLink))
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
        // «Carta de Marta, hija de Ana, y de Eva»: the original has no word for the last «de».
        let interlinear = "<grk>α1</grk> a <num>G1992</num> N <blu>Carta</blu> <grk>→</grk> \(grey("de")) <grk>β2</grk> b <num>G3136</num> N <blu>Marta</blu>, "
            + "<grk>γ3</grk> g <num>G2364</num> N <blu>hija</blu> <grk>→</grk> \(grey("de")) <grk>δ4</grk> d <num>G451</num> N <blu>Ana</blu>, "
            + "• <blu>y</blu> • <blu>de</blu> <grk>ε5</grk> e <num>G2096</num> N <blu>Eva</blu>"
        let tokens = StrongResolve.parseStrongsMapTokens(interlinear)
        func there(_ index: Int, of verse: String) -> String? {
            let words = VerseWordMap.words(in: verse).map(\.text)
            return StrongResolve.tapped(words[index], at: index, StrongResolve.lined(words, with: tokens), in: tokens).map { "\($0.spanish) \($0.strongs)" }
        }
        let verse = "Carta de Marta, hija de Ana, y de Eva."
        XCTAssertEqual([1, 4, 5].map { there($0, of: verse) }, [#"de ["G3136"]"#, #"de ["G451"]"#, #"Ana ["G451"]"#])
        XCTAssertEqual(there(7, of: verse), "de []", "it is there, and has no number")
        // A verse worded another way: that «de» all the same, and none for what is not there.
        XCTAssertEqual([1, 5, 8].map { there($0, of: "Epístola de Marta, la hija DE Ana de Belén.") }, [#"de ["G3136"]"#, #"DE ["G451"]"#, nil])
        XCTAssertTrue(StrongResolve.adding("de", in: tokens).isEmpty, "by the word alone there is no telling which")
        let tagged = StrongResolve.parseWordStrongTokens("Carta <num>G1992</num> de Marta <num>G3136</num>")
        XCTAssertTrue(StrongResolve.lined(["Carta", "de", "Marta"], with: tagged).isEmpty, "only an interlinear has them all")

        // And with a finger, under a title that has one more.
        let found = try await numbers(
            of: [("de", 0), ("de", 1), ("de", 2), ("Ana", 0)], in: "<p><b>Carta de prueba</b></p>Carta de Marta, hija de Ana, y de Eva.",
            interlinear: interlinear)
        XCTAssertEqual(found.map { $0.hits.map(\.strong) }, [["G3136"], ["G451"], ["G2096"], ["G451"]])
        XCTAssertEqual(found.map { $0.hits.first?.spanish }, ["de", "de", "de", "Ana"])
        XCTAssertEqual(found.map { $0.link?.phrase }, ["de Marta", "de Ana", "de Eva", nil])
        XCTAssertEqual(found.map(\.sameNumber), [[], [], [], ["Ana"]], "«de» is not another word with that number")

        // And on at once to a verse that has other words in their places.
        for byVoice in [true, false] {
            let gone = try await numbers(
                of: [("de", 0), ("de", 1), ("de", 2), ("Ana", 0)], in: "Carta de Marta, hija de Ana, y de Eva.", interlinear: interlinear,
                next: ("Eva, hija de Marta, y de Ana, de Carta.", "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu> <grk>δ2</grk> d <num>G9</num> P <blu>de</blu>"),
                byVoice: byVoice)
            XCTAssertEqual(gone.map { $0.hits.map(\.strong) }, [["G3136"], ["G451"], ["G2096"], ["G451"]], byVoice ? "by the voice" : "by hand")
        }
    }

    private let twoDaughters = "<grk>γ1</grk> g <num>G2364</num> N <blu>Hija</blu> <grk>δ2</grk> d <num>G451</num> N <blu>Ana</blu>, "
        + "• <blu>hija</blu> <grk>ε3</grk> e <num>G2096</num> N <blu>Eva</blu>"

    /// The change of verse just before looked the word up as well, by itself: it opened the other one.
    func test_aWordWithoutANumber_opensNoneLikeIt() async throws {
        let interlinear = twoDaughters
        let found = try await numbers(of: ["Hija", "hija", "Eva"], in: "Hija Ana, hija Eva.", interlinear: interlinear)
        XCTAssertEqual(found.map { $0.hits.map(\.strong) }, [["G2364"], ["G2096"], ["G2096"]], "the one it goes with, and not the other «hija»")
        XCTAssertEqual(found.map { $0.link?.sentence }, [nil, "No se encontró una palabra griega para «hija»: acompaña a «Eva».", nil])
        let quick = try await numbers(
            of: [("Hija", 0), ("hija", 0), ("Eva", 0)], in: "Hija Ana, hija Eva.", interlinear: interlinear, whileLoading: true)
        XCTAssertEqual(quick.map { $0.hits.map(\.strong) }, [["G2364"], ["G2096"], ["G2096"]], "tapped while the word before was loading")
        // By itself between commas it goes with none.
        let alone = try await numbers(of: ["Hija", "hija"], in: "Hija Ana, hija, Eva.", interlinear: interlinear)
        XCTAssertEqual(alone.map { $0.hits.map(\.strong) }, [["G2364"], []])
        XCTAssertEqual(alone.last?.link?.sentence, "No se encontró una palabra griega para «hija».")
    }

    /// Another lexicon looked the word up by itself too: «hija», which has no number, got that of
    /// the other one. And what it was still reading came over the word tapped meanwhile.
    func test_aChangeOfLexicon_keepsToTheWordTapped() async throws {
        let (session, lexicons) = try await reading(
            [("Hija Ana, hija, Eva.", twoDaughters)],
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

    /// «En casa de Ana, hija, y Eva»: «en» and «y» are prefixes, «de» is said by «Ana», and «hija» goes
    /// with none.
    private var atHome: String {
        func prefix(_ script: String, _ place: Int, _ tag: String, _ word: String) -> String {
            "<heb>\(script)</heb>\(place) <span style=\"color:#804DB3;\"><sup> \(tag)</sup></span> <blu>\(word)</blu> "
        }
        return prefix("בְּ", 1, "PB", "En") + "<heb>בַיִת</heb>2 <num>H1004</num>:NCcSMC <blu>casa</blu> <heb>→</heb> \(grey("de")) "
            + "<heb>חַנָּה</heb>3 <num>H2584</num>:NPDSFN <blu>Ana,</blu> • <blu>hija,</blu> " + prefix("וְ", 4, "CC", "y")
            + "<heb>חַוָּה</heb>5 <num>H2332</num>:NPDSFN <blu>Eva.</blu>"
    }

    /// The numbers of Hebrew's prefixes are in one lexicon of the library, seldom the one in use.
    func test_aPrefix_opensInTheLexiconThatHasIt() async throws {
        let (session, lexicons) = try await reading(
            [("En casa de Ana, hija, y Eva.", atHome)], lexicons: [(first: ["H2584"], last: []), (first: [], last: ["H9003", "H9010"])])
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        try tap("En", in: session)
        try await settle(session, "En")
        XCTAssertEqual(session.strongCode, "H9003")
        XCTAssertEqual(session.lexiconEntry?.topic, "H9003")
        XCTAssertEqual(session.lexiconEntry?.plain, "Su artículo.", "that lexicon's")
        XCTAssertEqual(session.activeLexiconPath, lexicons[0], "the one picked stays")
        XCTAssertEqual(session.lexiconEntry?.pronunciation, "be")
        XCTAssertEqual(session.contextBannerText, "Juan 3:16 · «En» → H9003 בְּ (be)")
        XCTAssertEqual(session.wordLink?.sentence, "En hebreo, «En» es un prefijo: va unido a «casa».")
        XCTAssertEqual(session.selectedWord, "En")

        try tap("de", in: session)
        try await settle(session, "de")
        XCTAssertEqual(session.lexiconEntry?.topic, "H2584")
        XCTAssertEqual(session.wordLink?.phrase, "de Ana")
        XCTAssertTrue(session.contextBannerText?.hasPrefix("Juan 3:16 · «de Ana» → H2584") ?? false)
        try tap("Ana", in: session)
        try await settle(session, "Ana")
        XCTAssertEqual(session.lexiconEntry?.topic, "H2584")
        XCTAssertNil(session.wordLink, "the same number, and it is its own")

        // One of them typed, and one of which only that lexicon knows anything.
        session.searchLexicon("H9003")
        try await settle(session, "H9003")
        XCTAssertEqual(session.strongHits.first?.greek, "בְּ")
        XCTAssertNil(session.wordLink)
        session.searchLexicon("H9010")
        try await settle(session, "H9010")
        XCTAssertEqual(session.lexiconEntry?.topic, "H9010")
    }

    func test_aPrefix_withNoLexiconForIt_hasTheAppsOwnMeaning() async throws {
        let (session, lexicons) = try await reading([("En casa de Ana, hija, y Eva.", atHome)], lexicons: [(first: ["H2584"], last: [])])
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        for (word, code) in [("En", "H9003"), ("y", "H9002")] {
            try tap(word, in: session)
            try await settle(session, word)
            XCTAssertEqual(session.lexiconEntry, HebrewParticle.entry(code), word)
            XCTAssertEqual(session.strongCode, code)
            XCTAssertNil(session.lexiconError)
        }
        session.searchLexicon("H9010")
        try await settle(session, "H9010")
        XCTAssertNil(session.lexiconEntry, "of this one the app knows nothing")
        XCTAssertNotNil(session.lexiconError)
    }

    /// The app opens on the word last tapped, by itself and with no place in its verse. «hija» was
    /// looked up like that, and opened another word's number.
    func test_afterARelaunch_itIsStillTheWordTapped() async throws {
        let verse = "Hija Eva. En casa de Ana, hija, y Eva."
        let interlinear = "<heb>בַּת</heb>9 <num>H1323</num>:NCcSFC <blu>Hija</blu> <heb>חַוָּה</heb>10 <num>H2332</num>:NPDSFN <blu>Eva.</blu> " + atHome
        let (session, lexicons) = try await reading([(verse, interlinear)], lexicons: [(first: ["H9003", "H2584", "H1323"], last: [])])
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        for (word, code) in [("En", "H9003"), ("de", "H2584"), ("hija", nil)] {
            try tap(word, in: session)
            try await settle(session, word)
            XCTAssertEqual(session.strongCode, code)
            let line = try XCTUnwrap(session.wordLink?.sentence, word)

            let again = StudySession(defaults: try XCTUnwrap(settings))
            again.store = store
            XCTAssertEqual(again.wordLink, session.wordLink, word)
            await again.reloadLexicon()
            XCTAssertEqual(again.strongCode, code, word)
            XCTAssertEqual(again.lexiconEntry?.topic, code, word)
            XCTAssertEqual(again.wordLink?.sentence, line, word)
            XCTAssertEqual(again.lexiconError, code == nil ? line : nil, word)
            XCTAssertEqual(again.contextBannerText, session.contextBannerText, word)
            if code == nil { XCTAssertEqual(session.contextBannerText, "Juan 3:16 · «\(word)»", "why is said once, in Léxico") }
        }
        // Whatever comes after is another word.
        session.searchDictionary("hija")
        XCTAssertNil(session.wordLink)
        XCTAssertNil(StudySession(defaults: try XCTUnwrap(settings)).wordLink)
    }

    // MARK: - A number, or a word, looked up by itself

    /// A dictionary with these topics.
    private func dictionary(_ name: String, _ topics: [String]) async throws -> String {
        let store = try XCTUnwrap(store)
        let file = try module(name, "dcti", store) { d in
            try d.execute(sql: "CREATE TABLE Dictionary (Topic TEXT, Definition TEXT)")
            for topic in topics { try d.execute(sql: "INSERT INTO Dictionary VALUES (?, ?)", arguments: [topic, "Artículo de \(topic)."]) }
        }
        await store.rescan()
        return try XCTUnwrap(store.modules.first { $0.filename == file }?.path)
    }

    /// «Eva en casa», in a Bible without numbers.
    private func evaAtHome() async throws -> StudySession {
        let (session, lexicons) = try await reading(
            [("Eva en casa.", "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu> <grk>γ2</grk> g <num>G1722</num> P <blu>en</blu> <grk>δ3</grk> d <num>G3614</num> N <blu>casa.</blu>")],
            lexicons: [(first: ["G2096", "G3614", "G25"], last: [])])
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        return session
    }

    /// «Tierra» tapped, and then G25 typed in Léxico or opened from an entry: the card said that G25 is «tierra».
    func test_aNumberLookedUpByItself_isNotThatOfTheWordBefore() async throws {
        let session = try await evaAtHome()
        session.activeDictionaryPath = try await dictionary("Diccionario de prueba", ["EVA", "CASA"])
        for look in [{ session.searchLexicon($0) }, { session.tapStrong($0) }] as [(String) -> Void] {
            try tap("Eva", in: session)
            try await settle(session, "Eva")
            XCTAssertEqual(session.wordOfNumber, "Eva")
            XCTAssertEqual(session.dictionaryStudy.number, "G2096")

            look("G25")
            try await settle(session, "G25")
            XCTAssertEqual(session.lexiconEntry?.topic, "G25")
            XCTAssertEqual(session.wordOfNumber, "Su artículo", "what its entry says: the verse has no word for it")
            XCTAssertEqual(session.lexiconStudyContext.spanishWord, "Su artículo")
            XCTAssertEqual(session.contextBannerText, "Juan 3:16 · «Su artículo» → G25")
            // Diccionario stays where it was, on a word that does not have that number.
            XCTAssertEqual(session.dictionaryResults.map(\.topic), ["EVA"])
            XCTAssertEqual(session.dictionaryStudy.word, "Eva")
            XCTAssertNil(session.dictionaryStudy.number)
            XCTAssertEqual(session.dictionaryWord, "Eva")

            // The verse has another word for this one.
            look("G3614")
            try await settle(session, "G3614")
            XCTAssertEqual(session.wordOfNumber, "casa")
            XCTAssertEqual(session.lexiconStudyContext.spanishWord, "casa")
            XCTAssertTrue(session.contextBannerText?.hasPrefix("Juan 3:16 · «casa» → G3614") ?? false, session.contextBannerText ?? "")
            XCTAssertEqual(session.dictionaryResults.map(\.topic), ["EVA"])

            try tap("Eva", in: session)
            try await settle(session, "Eva again")
            look("G2096")
            try await settle(session, "its own")
            XCTAssertEqual(session.wordOfNumber, "Eva")
            XCTAssertEqual(session.dictionaryStudy.number, "G2096", "its own number stays its own")
        }
    }

    /// The first number brought its word, and Diccionario stayed on that one for the second.
    func test_oneNumberAfterAnother_bringsItsOwnWord() async throws {
        let session = try await evaAtHome()
        session.activeDictionaryPath = try await dictionary("Diccionario de prueba", ["EVA", "CASA"])
        for look in [{ session.searchLexicon($0) }, { session.tapStrong($0) }] as [(String) -> Void] {
            session.clearSelection()
            for (number, word, topics) in [("G2096", "Eva", ["EVA"]), ("G3614", "casa", ["CASA"]), ("G25", "Su artículo", []), ("G2096", "Eva", ["EVA"])] {
                look(number)
                try await settle(session, number)
                XCTAssertEqual(session.dictionaryResults.map(\.topic), topics, number)
                XCTAssertEqual(session.selectedWord, word, number)
                XCTAssertNil(session.alone, number)
            }
            // A word tapped stays, as ever.
            try tap("Eva", in: session)
            try await settle(session, "Eva")
            look("G3614")
            try await settle(session, "after a word")
            XCTAssertEqual(session.dictionaryResults.map(\.topic), ["EVA"])
            XCTAssertEqual(session.alone, .number)
        }
    }

    /// «Amó» is no «amo», and a number typed made it one: it was taken for a word typed, which is looked for in the index too.
    func test_aNumberTyped_isNoWordTyped() async throws {
        let (session, lexicons) = try await reading(
            [("Eva amó.", "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu> <grk>ἠγάπησεν2</grk> eg <num>G25</num> V <blu>amó.</blu>")],
            lexicons: [(first: ["G2096", "G25"], last: [])])
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        session.activeDictionaryPath = try await dictionary("Diccionario de prueba", ["Amo", "Eva"])
        try tap("amó", in: session)
        try await settle(session, "amó")
        XCTAssertTrue(session.dictionaryResults.isEmpty)
        for number in ["G25", "G2096"] {
            session.searchLexicon(number)
            try await settle(session, number)
            XCTAssertEqual(session.dictionaryResults.map(\.topic), [], number)
        }
        session.searchDictionary("amó")
        try await settle(session, "typed")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Amo"], "a word typed may lack its accent, or have one too many")
    }

    /// ⓧ while a number is being looked up, or no dictionary to look it up in: it said «Buscando…» until the next one.
    func test_nothingGoesOnLoading_thatIsNotLookedUp() async throws {
        let session = try await evaAtHome()
        session.activeDictionaryPath = nil
        session.searchDictionary("G2096")
        try await settle(session, "no dictionary")
        XCTAssertTrue(session.dictionaryError?.hasPrefix("Seleccione") ?? false, "it says what to do")
        session.activeDictionaryPath = try await dictionary("Diccionario de prueba", ["EVA"])
        try tap("Eva", in: session)
        session.clearSelection()
        try await settle(session, "a word")
        session.searchDictionary("G2096")
        session.clearSelection()
        try await settle(session, "a number")
        XCTAssertNil(session.selectedWord)
        XCTAssertTrue(session.dictionaryResults.isEmpty)
    }

    /// The other way about: a word typed in Diccionario over the one before it. (With ⓧ that one goes, and its number.)
    func test_aWordTypedInTheDictionary_doesNotHaveTheNumberBefore() async throws {
        let session = try await evaAtHome()
        session.activeDictionaryPath = try await dictionary("Diccionario de prueba", ["EVA", "CASA"])
        try tap("Eva", in: session)
        try await settle(session, "Eva")
        session.searchDictionary("Eva")
        try await settle(session, "the same")
        XCTAssertEqual(session.dictionaryStudy.number, "G2096", "the same word has it still")

        session.searchDictionary("Marta")
        try await settle(session, "Marta")
        XCTAssertEqual(session.contextBannerText, "Juan 3:16 · «Marta»")
        XCTAssertTrue(session.dictionaryResults.isEmpty, "not the entry of the word before")
        XCTAssertTrue(session.dictionaryError?.contains("«Marta»") ?? false)
        XCTAssertNil(session.dictionaryStudy.number)
        XCTAssertNil(session.lookedUp.number)
        // Léxico stays on its number, and that one is of its own word.
        XCTAssertEqual(session.lexiconEntry?.topic, "G2096")
        XCTAssertEqual(session.wordOfNumber, "Eva")
        XCTAssertEqual(session.lexiconStudyContext.spanishWord, "Eva")

        let again = StudySession(defaults: try XCTUnwrap(settings))
        again.store = store
        await again.reloadLexicon()
        XCTAssertEqual(again.contextBannerText, "Juan 3:16 · «Marta»", "after a relaunch too")
        XCTAssertEqual(again.wordOfNumber, "Eva")

        // The number that Léxico is still on is that of this word.
        session.searchDictionary("eva")
        try await settle(session, "Eva again")
        XCTAssertNil(session.alone)
        XCTAssertEqual(session.dictionaryStudy.number, "G2096")

        session.searchDictionary("casa")
        try await settle(session, "casa")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["CASA"])
        try tap("casa", in: session)
        try await settle(session, "casa, tapped")
        XCTAssertEqual(session.dictionaryStudy.number, "G3614", "a word tapped has its own")
        session.searchDictionary("Marta")
        session.clearSelection()
        XCTAssertNil(session.alone)
    }

    /// Vine has all of its entries under the numbers: none ever opened from the Bible.
    func test_aDictionaryUnderTheNumbers_opensThatOfTheWord() async throws {
        let session = try await evaAtHome()
        let vine = try await dictionary("Vine de prueba", ["G2096", "G0025"])
        session.activeDictionaryPath = vine
        try tap("Eva", in: session)
        try await settle(session, "Eva")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["G2096"])
        XCTAssertNil(session.dictionaryError)
        XCTAssertEqual(session.dictionaryStudy.word, "Eva")
        XCTAssertEqual(session.dictionaryStudy.number, "G2096")
        await session.refreshAvailability()
        XCTAssertEqual(session.dictionaryAvailability[vine], true, "and it has the green dot")

        try tap("casa", in: session)
        try await settle(session, "casa")
        XCTAssertTrue(session.dictionaryResults.isEmpty)
        XCTAssertTrue(session.dictionaryError?.contains("«casa»") ?? false, "it has none for this one")
        await session.refreshAvailability()
        XCTAssertEqual(session.dictionaryAvailability[vine], false)

        // A number from an entry, whose word that is not.
        session.tapStrong("G25")
        try await settle(session, "G25")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["G0025"])
        XCTAssertEqual(session.dictionaryStudy.word, "Su artículo", "not «casa»")
        XCTAssertEqual(session.dictionaryStudy.number, "G25")
        XCTAssertEqual(session.dictionaryWord, "Su artículo", "in the search field, too")
        // One typed there: it was looked for as if it were a word, and nothing was said.
        try tap("casa", in: session)
        try await settle(session, "casa again")
        session.searchDictionary("g2096")
        XCTAssertEqual(session.focusedTab, .dictionary, "it stays there")
        XCTAssertTrue(session.isLoadingDictionary && session.dictionaryResults.isEmpty && session.dictionaryError == nil, "and not with what it had for the word before")
        try await settle(session, "g2096")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["G2096"])
        XCTAssertEqual(session.dictionaryStudy.word, "Eva", "the word that the verse has for it")
        XCTAssertEqual(session.lexiconEntry?.topic, "G2096")
        session.searchDictionary("G26")
        try await settle(session, "G26")
        XCTAssertTrue(session.dictionaryResults.isEmpty)
        XCTAssertTrue(session.dictionaryError?.contains("«G26»") ?? false, session.dictionaryError ?? "nothing said")
        // Nobody has looked for the number of a word typed.
        try tap("Eva", in: session)
        try await settle(session, "Eva again")
        session.searchDictionary("Marta")
        try await settle(session, "Marta")
        XCTAssertTrue(session.dictionaryResults.isEmpty)
    }

    /// One with both opens the word. And a number without its letter is no Strong number: 26 is one of Thompson's subjects.
    func test_aDictionaryUnderWords_isAskedForTheWordFirst_andNoneForABareNumber() async throws {
        let session = try await evaAtHome()
        session.activeDictionaryPath = try await dictionary("Tuggy de prueba", ["Eva", "G2096", "G3614"])
        try tap("Eva", in: session)
        try await settle(session, "Eva")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Eva"])
        try tap("casa", in: session)
        try await settle(session, "casa")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["G3614"])

        let thompson = try await dictionary("Cadena de prueba", ["2096", "3614"])
        session.setActiveModule(path: thompson, kind: .dictionary)
        try await settle(session, "another dictionary")
        XCTAssertTrue(session.dictionaryResults.isEmpty)
        await session.refreshAvailability()
        XCTAssertEqual(session.dictionaryAvailability[thompson], false)
    }

    /// «Amó» opens «Amor», the article of its meaning, which a number opened from an entry leaves there.
    /// They did the same at each verse gone to by hand, by a reference in the article itself as well.
    func test_anotherVerse_leavesThePanesOfTheWordOnTheScreen() async throws {
        let (session, lexicons) = try await reading(
            [("Hija Ana, hija Eva.", twoDaughters), ("Eva.", "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu>")],
            lexicons: [(first: ["G2364", "G25"], last: [])])
        let store = try XCTUnwrap(store)
        let files = try [["Hija"], ["HIJA", "Eva"]].enumerated().map { try slow("Dictionary", "dcti", store, 5 + $0, first: $1) }
            + [module("Otro léxico de prueba", "lexi", store) { d in
                try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
                try d.execute(sql: "INSERT INTO Lexicon VALUES ('G2364', 'Otro artículo.')")
            }]
        await store.rescan()
        let paths = try files.map { file in try XCTUnwrap(store.modules.first { $0.filename == file }?.path) }
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        session.setActiveModule(path: paths[0], kind: .dictionary)
        try tap("Hija", in: session)
        try await settle(session, "Hija")
        XCTAssertEqual(session.lexiconEntry?.topic, "G2364")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Hija"])

        @MainActor func stays(_ what: String, inBoth: Bool = true, _ go: () -> Void) async {
            let read = expectation(description: "\(what): a pane is read again")
            read.isInverted = true
            withObservationTracking {
                _ = session.isLoadingDictionary
                if inBoth { _ = (session.isLoadingLexicon, session.isResolvingStrongs) }
            } onChange: { read.fulfill() }
            go()
            await fulfillment(of: [read], timeout: 0.6)
            XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Hija"], what)
            if inBoth { XCTAssertEqual(session.lexiconEntry?.topic, "G2364", what) }
        }
        await stays("the next verse") { session.goTo(verse: 17) }
        await stays("another passage") { session.goTo(book: 43, chapter: 3, verse: 16) }
        // A number of the article is opened in Léxico, and the article stays.
        await stays("a number in Léxico", inBoth: false) { session.searchLexicon("G25") }
        try await settle(session, "G25")
        XCTAssertEqual(session.lexiconEntry?.topic, "G25")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Hija"])

        // What was asked for a moment before is not passed over, though the old one is still there.
        try tap("Hija", in: session)
        try await settle(session, "Hija again")
        session.setActiveModule(path: paths[1], kind: .dictionary)
        session.goTo(verse: 17)
        try await settle(session, "another dictionary")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["HIJA"])
        session.setActiveModule(path: paths[2], kind: .lexicon)
        session.goTo(verse: 16)
        try await settle(session, "another lexicon")
        XCTAssertEqual(session.lexiconEntry?.plain, "Otro artículo.")
        session.searchDictionary("Eva")
        try await settle(session, "Eva")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Eva"])
    }

    /// Nothing is read again while `go` does its work, and a while after: in Diccionario, or in Léxico and Comentario too.
    private func nothingIsRead(_ session: StudySession, _ what: String, inAll: Bool = false, _ go: () throws -> Void) async rethrows {
        let read = expectation(description: "\(what): a pane is read again")
        read.isInverted = true
        withObservationTracking {
            _ = session.isLoadingDictionary
            if inAll { _ = (session.isLoadingLexicon, session.isLoadingCommentary) }
        } onChange: { read.fulfill() }
        try go()
        await fulfillment(of: [read], timeout: 0.6)
    }

    /// Two verses, with a dictionary, a lexicon and a commentary of their own.
    private func twoVerses(_ topics: [String]) async throws -> (session: StudySession, dictionary: String, commentary: String, lexicon: String) {
        let (session, lexicons) = try await reading(
            [("Hija Ana, hija Eva.", twoDaughters), ("Eva.", "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu>")],
            lexicons: [(first: ["G2364", "G2096"], last: [])])
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        let one = try await dictionary("Diccionario de prueba", topics)
        session.setActiveModule(path: one, kind: .dictionary)
        let store = try XCTUnwrap(store)
        let notes = try module("Comentario de prueba", "cmti", store) { d in
            try d.execute(sql: "CREATE TABLE Books (Book INT, Comments TEXT)")
            try d.execute(sql: "INSERT INTO Books VALUES (43, 'Del libro.')")
        }
        await store.rescan()
        let commentary = try XCTUnwrap(store.modules.first { $0.filename == notes }?.path)
        session.commentaryBookScope = true
        session.setActiveModule(path: commentary, kind: .commentary)
        try await settle(session, "the modules")
        return (session, one, commentary, lexicons[0])
    }

    /// The app spells it as the dictionary does.
    func test_aWordSpelledAnew_isTheSameWord() async throws {
        let (session, _, _, _) = try await twoVerses(["Justificación", "Eva"])
        session.searchDictionary("justificacion")
        try await settle(session, "typed")
        XCTAssertEqual(session.selectedWord, "Justificación")
        XCTAssertEqual(session.wordSource, .typed)
        await nothingIsRead(session, "the next verse") { session.goTo(verse: 17) }
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Justificación"])
    }

    /// Brought in again under the same name, it has another text.
    func test_aModuleReplaced_isReadAgain() async throws {
        let (session, dictionary, commentary, lexicon) = try await twoVerses(["Hija", "Eva"])
        try tap("Hija", in: session)
        try await settle(session, "Hija")
        for _ in 0..<100 where session.commentaryEntries.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(session.commentaryEntries.map(\.plain), ["Del libro."])
        XCTAssertEqual(session.dictionaryResults.map(\.plain), ["Artículo de Hija."])
        XCTAssertEqual(session.lexiconEntry?.plain, "Su artículo.")
        // (Another file: what is open is read on, whatever has its name now.)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("again \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        var files: [URL] = []
        for (path, table, text) in [(dictionary, "Dictionary", "Definition"), (commentary, "Books", "Comments"), (lexicon, "Lexicon", "Definition")] {
            let file = folder.appendingPathComponent((path as NSString).lastPathComponent)
            try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: file)
            try await DatabaseQueue(path: file.path).write { d in try d.execute(sql: "UPDATE \(table) SET \(text) = 'Otro texto.' WHERE rowid < 9") }
            files.append(file)
        }
        let imported = await store?.importFiles(from: files)
        XCTAssertEqual(imported?.ok, 3)
        session.goTo(verse: 17)
        for _ in 0..<100 where session.commentaryEntries.map(\.plain) != ["Otro texto."] { try await Task.sleep(for: .milliseconds(20)) }
        try await settle(session, "the next verse")
        XCTAssertEqual(session.dictionaryResults.map(\.plain), ["Otro texto."])
        XCTAssertEqual(session.commentaryEntries.map(\.plain), ["Otro texto."])
        XCTAssertEqual(session.lexiconEntry?.plain, "Otro texto.")
    }

    /// Another dictionary, and at once a number with a word of its own: what was still being read for the word before was taken for this one's.
    func test_anAnswerThatComesLate_isNotThatOfTheNextWord() async throws {
        // (A Bible with numbers has the word of each at once.)
        let (session, lexicons) = try await reading([("Hija <num>G2364</num> Ana, hija de Eva <num>G2096</num>.", twoDaughters)], lexicons: [(first: ["G2364", "G2096"], last: [])])
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        let store = try XCTUnwrap(store), file = try slow("Dictionary", "dcti", store, 7, first: ["HIJA", "EVA"]), early = try await dictionary("Diccionario de prueba", ["Hija", "Eva"])
        let late = try XCTUnwrap(store.modules.first { $0.filename == file }?.path)
        for wait in [0, 2, 5, 10, 20] {
            session.setActiveModule(path: early, kind: .dictionary)
            session.clearSelection()
            session.searchLexicon("G2364")
            try await settle(session, "G2364")
            XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Hija"])
            session.setActiveModule(path: late, kind: .dictionary)
            if wait > 0 { try await Task.sleep(for: .milliseconds(wait)) }
            session.searchLexicon("G2096")
            try await settle(session, "G2096")
            XCTAssertEqual(session.selectedWord, "Eva")
            XCTAssertEqual(session.dictionaryResults.map(\.topic), ["EVA"], "after \(wait) ms")
        }
    }

    func test_theArticleOfTheMeaning_staysWhenANumberIsOpened() async throws {
        let (session, lexicons) = try await reading(
            [("Eva amó.", "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu> <grk>ἠγάπησεν2</grk> eg <num>G25</num> V <blu>amó.</blu>")],
            lexicons: [(first: ["G2096", "G25"], last: [])])
        let store = try XCTUnwrap(store)
        try glosses(store)
        let mine = try await dictionary("Diccionario de prueba", ["Amo", "Amor", "Eva"]), other = try await dictionary("Otro de prueba", ["Amo", "Amorreo", "Eva"])
        session.activeDictionaryPath = mine
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        try tap("amó", in: session)
        try await settle(session, "amó")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Amor"])
        XCTAssertEqual(session.dictionaryResults.first?.relatedStrong, "G25")
        // The dots know of it.
        await session.refreshAvailability()
        XCTAssertEqual(session.dictionaryAvailability, [mine: true, other: false])

        for number in ["G25", "G2096", "G26"] {
            await nothingIsRead(session, number) { session.tapStrong(number) }
            try await settle(session, number)
            XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Amor"], "Diccionario is still on «amó»")
            XCTAssertEqual(session.dictionaryResults.first?.relatedStrong, "G25", number)
        }
        session.tapStrong("G2096")
        try await settle(session, "G2096")
        XCTAssertEqual(session.wordOfNumber, "Eva")
        await session.refreshAvailability()
        XCTAssertEqual(session.dictionaryAvailability, [mine: true, other: false])
        XCTAssertEqual(session.dictionaryStudy.word, "amó")
        XCTAssertNil(session.dictionaryStudy.number)
        // And a word typed there has none.
        session.searchDictionary("Eva")
        try await settle(session, "Eva")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Eva"])
        await session.refreshAvailability()
        XCTAssertEqual(session.dictionaryAvailability, [mine: true, other: true])
    }

    /// The commentary of the verse was read again too, for a word or a number opened from it, and was back at its top.
    func test_theCommentaryOfTheVerse_staysForAWordOrANumberOfIt() async throws {
        let (session, lexicons) = try await reading(
            [("Hija Ana, hija Eva.", twoDaughters), ("Eva.", "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu>")], lexicons: [(first: ["G2364", "G25"], last: [])])
        let store = try XCTUnwrap(store)
        let files = try ["Comentario de prueba", "Otro comentario de prueba"].map { name in
            try module(name, "cmti", store) { d in
                try d.execute(sql: "CREATE TABLE Verses (Book INT, ChapterBegin INT, ChapterEnd INT, VerseBegin INT, VerseEnd INT, Comments TEXT)")
                for verse in [16, 17] { try d.execute(sql: "INSERT INTO Verses VALUES (43, 3, 3, ?, ?, ?)", arguments: [verse, verse, "\(name), \(verse)."]) }
            }
        }
        await store.rescan()
        let paths = try files.map { file in try XCTUnwrap(store.modules.first { $0.filename == file }?.path) }
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        session.setActiveModule(path: paths[0], kind: .commentary)
        await session.reloadCommentary()
        XCTAssertEqual(session.commentaryEntries.map(\.plain), ["Comentario de prueba, 16."])

        for (what, go) in [
            ("a number", { session.tapStrong("G25") }), ("a word", { try self.tap("Hija", in: session) }), ("a number typed", { session.searchLexicon("G25") }),
            ("the same verse", { session.selectVerse(16) }),
        ] as [(String, () throws -> Void)] {
            let read = expectation(description: "\(what): the commentary is read again")
            read.isInverted = true
            withObservationTracking { _ = session.isLoadingCommentary } onChange: { read.fulfill() }
            try go()
            await fulfillment(of: [read], timeout: 0.6)
            try await settle(session, what)
            XCTAssertEqual(session.commentaryEntries.map(\.plain), ["Comentario de prueba, 16."], what)
        }
        // Another verse has another one, by a tap in it as well, and so has another commentary.
        session.selectVerse(17)
        for _ in 0..<100 where session.commentaryEntries.first?.plain != "Comentario de prueba, 17." { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(session.commentaryEntries.map(\.plain), ["Comentario de prueba, 17."])
        let hija = try XCTUnwrap(store.tokenizeVerse(raw: "Hija Ana, hija Eva.", verse: 16).first)
        session.tapWord(hija, verseNumber: 16)
        for _ in 0..<100 where session.commentaryEntries.first?.plain != "Comentario de prueba, 16." { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(session.commentaryEntries.map(\.plain), ["Comentario de prueba, 16."])
        session.setActiveModule(path: paths[1], kind: .commentary)
        for _ in 0..<100 where session.commentaryEntries.first?.plain != "Otro comentario de prueba, 16." { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(session.commentaryEntries.map(\.plain), ["Otro comentario de prueba, 16."])
        try await settle(session, "all of it")
    }

    // MARK: - The word of another Bible

    /// A lexicon with the Spanish of all numbers, for the articles of their meaning.
    private func glosses(_ store: ModuleStore) throws {
        _ = try module("Strong de prueba", "lexi", store) { d in
            try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            for (topic, words) in [("G25", "amar: amado, amar"), ("G26", "de G25; amor: amado, amor"), ("H1293", "bendición: bendición, estanque")] + (5001...6100).map({ ("H\($0)", "algo: palabra, otra") }) {
                try d.execute(sql: "INSERT INTO Lexicon VALUES (?, ?)", arguments: [topic, "<p>\(words).</p>"])
            }
        }
    }

    private let evaLoved = "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu> <grk>ἠγάπησεν2</grk> eg <num>G25</num> V <blu>amó</blu> <grk>ἐν3</grk> en <num>G1722</num> P <blu>en</blu> <grk>δ4</grk> d <num>G3614</num> N <blu>casa.</blu>"

    /// «Jardín», "garden" and גַּן are «huerto» in the interlinear, and so in the dictionaries.
    func test_theWordOfAnotherBible_opensThatOfTheInterlinear() async throws {
        for (text, words) in [
            ("Mujer <num>G2096</num> quiso <num>G25</num> en <num>G1722</num> hogar <num>G3614</num>.", ["Mujer", "quiso", "hogar", "en"]),
            ("The woman <num>G2096</num> liked <num>G25</num> to be at the home <num>G3614</num> and in <num>G1722</num>.", ["woman", "liked", "home", "in"]),
            ("אשה <num>G2096</num> אהב <num>G25</num> בית <num>G3614</num>.", ["אשה", "אהב", "בית"]),
        ] {
            let (session, _) = try await reading([(text, evaLoved), (text, evaLoved)])
            let store = try XCTUnwrap(store)
            try glosses(store)
            let spanish = try await dictionary("Diccionario de prueba", ["Dios", "Tierra", "Eva", "Amor", "Casa"]), english = try await dictionary("Dictionary", ["God", "Earth", "Eva", "Casa"])
            let other = try await dictionary("Otro de prueba", ["Dios", "Tierra", "Abel"])
            session.activeDictionaryPath = spanish
            for (word, (there, topics)) in zip(words, [("Eva", ["Eva"]), ("amó", ["Amor"]), ("casa", ["Casa"]), (nil, [])] as [(String?, [String])]) {
                session.selectVerse(16)
                try tap(word, in: session)
                try await settle(session, word)
                XCTAssertEqual(session.dictionaryResults.map(\.topic), topics, word)
                XCTAssertEqual(session.dictionaryResults.first?.wordThere?.sentence, there.map { "En el interlineal: «\($0)»" }, word)
                XCTAssertEqual(session.selectedWord, word, "it stays the word studied")
                await session.refreshAvailability()
                XCTAssertEqual([spanish, english, other].map { session.dictionaryAvailability[$0] }, [!topics.isEmpty, false, false], word)
                // It is the same in the next verse and after a launch, and is not looked for again.
                if !topics.isEmpty { await nothingIsRead(session, "the next verse") { session.goTo(verse: 17) } }
                let again = StudySession(defaults: try XCTUnwrap(settings))
                again.store = store
                await again.restoreStudyQueries()
                XCTAssertEqual(again.dictionaryResults.map(\.topic), topics, "\(word), after a launch")
                XCTAssertEqual(again.dictionaryResults.first?.wordThere, session.dictionaryResults.first?.wordThere, word)
            }
            session.setActiveModule(path: other, kind: .dictionary)
            try await settle(session, "another dictionary")
            XCTAssertEqual(session.dictionaryResults.map(\.topic), [])
        }
    }

    /// The number over the word is the word's: «amó» opened «Amor», and its G25 nothing.
    func test_aNumberTappedInTheVerse_opensWhatItsWordDoes() async throws {
        let (session, _) = try await reading([("Mujer <num>G2096</num> amó <num>G25</num> en <num>G1722</num> hogar <num>G3614</num>.", evaLoved)])
        let store = try XCTUnwrap(store)
        try glosses(store)
        session.activeDictionaryPath = try await dictionary("Diccionario de prueba", ["Dios", "Eva", "Amor", "Casa"])
        for (number, word, topic) in [("G25", "amó", "Amor"), ("G2096", "Mujer", "Eva"), ("G3614", "hogar", "Casa")] {
            session.ensureTokensForSelectedVerse()
            let token = try XCTUnwrap(session.selectedVerseTokens.first { $0.kind == .strong && $0.text == number }, number)
            session.tapStrong(number, verseNumber: 16, token: token)
            try await settle(session, number)
            XCTAssertEqual(session.selectedWord, word)
            XCTAssertEqual(session.dictionaryResults.map(\.topic), [topic], number)
            try tap(word, in: session)
            try await settle(session, word)
            XCTAssertEqual(session.dictionaryResults.map(\.topic), [topic], word)
        }
    }

    /// «Come» and «pan» are other words than "come" and "pan": in a dictionary in Spanish an English one is first what the interlinear has for it.
    func test_anEnglishWord_isNotTheSpanishOneWrittenLikeIt() async throws {
        let (session, _) = try await reading([("The son <num>G2096</num> and the pan <num>G3614</num>.", evaLoved)])
        let spanish = try await dictionary("Diccionario de prueba", ["Dios", "Pan", "Casa", "Eva"]), english = try await dictionary("Dictionary", ["God", "Pan", "Casa", "Son"])
        for (path, word, topic, there) in [(spanish, "pan", "Casa", "casa"), (english, "pan", "Pan", nil), (spanish, "son", "Eva", "Eva"), (english, "son", "Son", nil)] {
            session.setActiveModule(path: path, kind: .dictionary)
            try tap(word, in: session)
            try await settle(session, word)
            XCTAssertEqual(session.dictionaryResults.map(\.topic), [topic], word)
            XCTAssertEqual(session.dictionaryResults.first?.wordThere?.word, there, word)
        }
    }

    /// The Hebrew counts a psalm's title as a verse, and other Bibles do not.
    func test_theWordOfTheInterlinear_isLookedForInItsOwnVerse() async throws {
        let (session, _) = try await reading([("Un título.", evaLoved), ("Mujer <num>G2096</num> en <num>G1722</num> hogar <num>G3614</num>.", "<grk>ζ1</grk> z <num>G2222</num> N <blu>vida</blu>")])
        session.activeDictionaryPath = try await dictionary("Diccionario de prueba", ["Dios", "Eva"])
        session.selectVerse(17)
        try tap("Mujer", in: session)
        try await settle(session, "Mujer")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), [], "both have as many verses: this is another text")
        let store = try XCTUnwrap(store)
        let longer = try bible("Otra de prueba", store, ["Un título.", "Mujer <num>G2096</num> en <num>G1722</num> hogar <num>G3614</num>.", "Amén."])
        await store.rescan()
        session.setActiveModule(path: try XCTUnwrap(store.modules.first { $0.filename == longer }?.path), kind: .bible)
        await session.reloadChapter()
        session.selectVerse(17)
        try tap("Mujer", in: session)
        try await settle(session, "Mujer, a verse on")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Eva"])
    }

    // MARK: - Whose word it is

    /// It was taken from the page open: with an English Bible there, «justificados» lost its article, and what is typed did too.
    func test_theLanguageOfAWord_isThatOfItsBible() async throws {
        let (session, _) = try await reading([("Los justificados y ídolos.", ""), ("Fin.", "")])
        let store = try XCTUnwrap(store)
        let english = try bible("Otra de prueba", store, ["The justified kings and forgiveness.", "End."]), spanish = try XCTUnwrap(session.activeBiblePath)
        let mine = try await dictionary("Diccionario de prueba", ["Justificación", "Oración de fe", "King's", "Fin"])
        session.activeDictionaryPath = mine
        let theirs = try XCTUnwrap(store.modules.first { $0.filename == english }?.path)
        func open(_ bible: String, _ verse: Int = 16) async throws {
            session.setActiveModule(path: bible, kind: .bible)
            await session.reloadChapter()
            session.goTo(verse: verse)
            try await settle(session, bible)
        }
        try tap("justificados", in: session)
        try await settle(session, "justificados")
        XCTAssertEqual(session.wordSource, .spanish)
        for verse in [16, 17, 16] {
            try await open(theirs, verse)
            await session.refreshAvailability()
            XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Justificación"], "\(verse)")
            XCTAssertEqual(session.dictionaryAvailability, [mine: true], "\(verse)")
        }
        // Typed there.
        session.searchDictionary("justificados")
        try await settle(session, "typed")
        XCTAssertEqual(session.wordSource, .typed)
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Justificación"])
        session.searchDictionary("oracion")
        try await settle(session, "typed without its accent")
        await session.refreshAvailability()
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Oración de fe"])
        XCTAssertEqual(session.dictionaryAvailability, [mine: true])
        // And an English one stays English.
        try tap("kings", in: session)
        try await settle(session, "kings")
        XCTAssertEqual(session.wordSource, .english)
        try await open(spanish, 17)
        XCTAssertEqual(session.wordSource, .english)
        XCTAssertEqual(StudySession(defaults: try XCTUnwrap(settings)).wordSource, .english, "after a launch")
        // The cards say so, too: of the Spanish of a number looked up by itself, that it is Spanish.
        XCTAssertEqual(["kings", "גַּן", "λόγος"].map(session.label), ["PALABRA EN INGLÉS", "PALABRA EN HEBREO", "PALABRA EN GRIEGO"])
        session.searchLexicon("G25")
        XCTAssertEqual(session.alone, .number)
        XCTAssertEqual(["kings", "amar"].map(session.label), ["PALABRA EN INGLÉS", "PALABRA EN ESPAÑOL"])
        try tap("Fin", in: session)
        XCTAssertEqual(session.wordSource, .spanish)
        XCTAssertEqual(session.label(ofWord: "Fin"), "PALABRA EN ESPAÑOL")
    }

    /// Typed in Léxico without its accent, «si» is the «Sí» of the verse, as long as that has no «si».
    func test_aSmallWordTypedWithoutItsAccent_isFound() async throws {
        let yes = "<grk>ν1</grk> n <num>G3483</num> T <blu>Sí</blu> <grk>ε2</grk> e <num>G2096</num> N <blu>Eva</blu>"
        for (interlinear, code) in [(yes, "G3483"), (yes + " <grk>ε3</grk> e <num>G1487</num> C <blu>si</blu>", "G1487")] {
            let (session, _) = try await reading([("Eva.", interlinear)])
            session.searchLexicon("si")
            try await settle(session, "typed")
            XCTAssertEqual(session.strongCode, code)
            // One of the page that comes without its verse, like those of a title, was not typed.
            let store = try XCTUnwrap(store), maps = store.modules(of: .bible).filter { $0.path == session.activeInterlinearPath }
            let found = try store.resolveStrongs(bookNumber: 43, chapter: 3, verse: 16, word: "si", wordIndex: nil, interlinearModules: maps)
            XCTAssertEqual(found.hits.map(\.strong), code == "G1487" ? [code] : [])
        }
    }

    /// «Amo» typed after «amó» was paired with its number.
    func test_aVerbAndItsNoun_areTwoWords() async throws {
        let (session, lexicons) = try await reading([("Mujer amó.", evaLoved)], lexicons: [(first: ["G25"], last: [])])
        session.setActiveModule(path: lexicons[0], kind: .lexicon)
        session.activeDictionaryPath = try await dictionary("Diccionario de prueba", ["Amo", "Amó"])
        try tap("amó", in: session)
        try await settle(session, "amó")
        XCTAssertEqual(session.strongCode, "G25")
        for (typed, alone) in [("amó", nil), ("amo", .word), ("Amó", nil)] as [(String, StudySession.StudyPart?)] {
            session.searchDictionary(typed)
            try await settle(session, typed)
            XCTAssertEqual(session.alone, alone, typed)
            XCTAssertEqual(session.dictionaryStudy.number, alone == nil ? "G25" : nil, typed)
        }
        // One that begins its sentence («Habló» is no known verb) is the same typed without the capital.
        let (other, _) = try await reading([("Habló.", "<grk>ε1</grk> e <num>G2980</num> V <blu>Habló</blu>")])
        try tap("Habló", in: other)
        try await settle(other, "Habló")
        XCTAssertEqual(other.strongCode, "G2980")
        other.searchDictionary("habló")
        XCTAssertNil(other.alone)
    }

    /// «Vino» opened wine for "came", and «dan» the tribe of Dan.
    func test_aVerbWrittenLikeANoun_opensTheVerb() async throws {
        let greek = "<grk>ε1</grk> e <num>G2096</num> N <blu>Eva</blu> <grk>ἦλθεν2</grk> el <num>G2064</num> V <blu>vino</blu> <grk>μ3</grk> m <num>G3326</num> P <blu>con</blu> <grk>ο4</grk> o <num>G3631</num> N <blu>vino.</blu>"
        let (session, _) = try await reading([("Eva vino con vino.", greek), ("Mujer <num>G2096</num> llegó <num>G2064</num>.", greek)])
        let store = try XCTUnwrap(store)
        let both = try await dictionary("Diccionario de prueba", ["Dios", "Venir", "Vino"]), none = try await dictionary("Otro de prueba", ["Dios", "Vino"])
        session.activeDictionaryPath = both
        for (nth, topic, lemma) in [(0, "Venir", "venir"), (1, "Vino", nil), (0, "Venir", "venir")] as [(Int, String, String?)] {
            try tap("vino", nth, in: session)
            try await settle(session, topic)
            XCTAssertEqual(session.dictionaryResults.map(\.topic), [topic])
            XCTAssertEqual(session.selectedWord, "vino", "it stays what stands there")
            XCTAssertEqual(session.dictionaryLemma, lemma)
            await session.refreshAvailability()
            XCTAssertEqual([both, none].map { session.dictionaryAvailability[$0] }, [true, lemma == nil], topic)
            let again = StudySession(defaults: try XCTUnwrap(settings))
            again.store = store
            await again.restoreStudyQueries()
            XCTAssertEqual(again.dictionaryResults.map(\.topic), [topic], "after a launch")
            XCTAssertEqual(again.dictionaryLemma, lemma)
        }
        session.setActiveModule(path: none, kind: .dictionary)
        try await settle(session, "one without it")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), [])
        XCTAssertEqual(session.dictionaryError?.hasPrefix("Sin entrada para «vino», de «venir»."), true, session.dictionaryError ?? "")
        // Typed, it is what is written.
        session.searchDictionary("vino")
        try await settle(session, "typed")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Vino"])
        XCTAssertNil(session.dictionaryLemma)
        // And for the word of another Bible.
        session.activeDictionaryPath = both
        session.selectVerse(17)
        try tap("llegó", in: session)
        try await settle(session, "llegó")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Venir"])
        XCTAssertEqual(session.dictionaryResults.first?.wordThere?.sentence, "En el interlineal: «vino», de «venir»")
        await session.refreshAvailability()
        XCTAssertEqual([both, none].map { session.dictionaryAvailability[$0] }, [true, false])
    }

    /// With a number alone its word is only known when Léxico has it: at launch Diccionario stayed empty, under a green dot.
    func test_theWordOfANumberAlone_isLookedUpAfterALaunch() async throws {
        let (session, _) = try await reading([("Nada.", "")])
        let store = try XCTUnwrap(store), settings = try XCTUnwrap(settings)
        try glosses(store)
        let mine = try await dictionary("Diccionario de prueba", ["Dios", "Bendición"])
        session.setActiveModule(path: try XCTUnwrap(store.modules(of: .lexicon).first).path, kind: .lexicon)
        session.setActiveModule(path: mine, kind: .dictionary)
        session.clearSelection()
        session.searchLexicon("H1293")
        try await settle(session, "H1293")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Bendición"])
        let again = StudySession(defaults: settings)
        again.store = store
        XCTAssertNil(again.selectedWord, "the number is kept, not its word")
        await again.restoreStudyQueries()
        await again.refreshAvailability()
        XCTAssertEqual(again.dictionaryResults.map(\.topic), ["Bendición"])
        XCTAssertEqual(again.dictionaryAvailability, [mine: true])
    }

    /// A number brings its own word, whatever is looked up before it, and after a launch too.
    func test_aNumberAfterAWordTypedOrALaunch_bringsItsOwnWord() async throws {
        let session = try await evaAtHome()
        let path = try await dictionary("Diccionario de prueba", ["EVA", "CASA", "Marta"])
        session.activeDictionaryPath = path
        session.searchLexicon("G2096")
        try await settle(session, "G2096")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["EVA"])
        session.searchDictionary("Marta")
        try await settle(session, "Marta")
        session.searchLexicon("G3614")
        try await settle(session, "after a word typed")
        XCTAssertEqual(session.alone, .number)
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Marta"], "that one is the user's")
        session.clearSelection()
        session.searchLexicon("G2096")
        try await settle(session, "G2096 again")

        let again = StudySession(defaults: try XCTUnwrap(settings))
        again.store = store
        await again.reloadChapter()
        await again.restoreStudyQueries()
        XCTAssertEqual(again.dictionaryResults.map(\.topic), ["EVA"])
        again.searchLexicon("G3614")
        try await settle(again, "G3614")
        XCTAssertNil(again.alone)
        XCTAssertEqual(again.dictionaryResults.map(\.topic), ["CASA"])
    }

    /// Another dictionary is chosen, and at once ⓧ, or a number typed there: the article still being read came afterwards.
    func test_anArticleThatComesLate_doesNotComeBack() async throws {
        let session = try await evaAtHome()
        let store = try XCTUnwrap(store), file = try slow("Dictionary", "dcti", store, 9, last: ["EVA", "CASA"])
        let early = try await dictionary("Diccionario de prueba", ["Eva", "Casa"]), late = try XCTUnwrap(store.modules.first { $0.filename == file }?.path)
        for wait in [0, 5, 20] {
            session.setActiveModule(path: early, kind: .dictionary)
            try tap("Eva", in: session)
            try await settle(session, "Eva")
            session.setActiveModule(path: late, kind: .dictionary)
            if wait > 0 { try await Task.sleep(for: .milliseconds(wait)) }
            session.clearSelection()
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertEqual(session.dictionaryResults.map(\.topic), [], "ⓧ after \(wait) ms")
            XCTAssertFalse(session.isLoadingDictionary)
        }
    }

    /// In a Bible with numbers a word without any carries that of the one before it.
    func test_inABibleWithNumbers_theWordThatHasNone() async throws {
        let found = try await numbers(
            of: ["en", "casa", "suya", "de", "hija"], in: "Vive <num>H3427</num> en casa <num>H1004</num> suya de Ana <num>H2584</num>, hija.",
            interlinear: "<heb>יֵשֶׁב</heb>1 <num>H3427</num>:VqAmSM3 <blu>Vive</blu> <heb>בְּ</heb>2 <span><sup> PB</sup></span> <blu>en</blu> "
                + "<heb>בַיִת</heb>3 <num>H1004</num>:NCcSMC <blu>casa</blu> <heb>←</heb> \(grey("suya")) "
                + "<heb>→</heb> \(grey("de")) <heb>חַנָּה</heb>4 <num>H2584</num>:NPDSFN <blu>Ana,</blu> • <blu>hija.</blu>")
        XCTAssertEqual(found.map { $0.hits.map(\.strong) }, [["H9003"], ["H1004"], ["H1004"], ["H2584"], []])
        XCTAssertEqual(found.map { $0.link?.kind }, [.prefix, nil, .inside, .inside, .added], "even where it carries the right one")
    }

    /// A word whose number only another map has does not make that one the first asked for the words
    /// after it, nor for the next launch.
    func test_theInterlinearStaysTheFirstAsked() async throws {
        let raw = "<heb>אַחֲרֵי</heb>1 <span><sup> PF</sup></span> <blu>Detrás</blu> <heb>←</heb> \(grey("de")) <heb>בַיִת</heb>2 <num>H1004</num>:NCcSMC <blu>casa</blu> "
            + "<heb>וְ</heb>3 <span><sup> CC</sup></span> <blu>y</blu> <heb>אוֹר</heb>4 <num>H216</num>:NCcSMN <blu>luz.</blu>"
        let (session, _) = try await reading([("Detrás de casa y luz.", raw)])
        let store = try XCTUnwrap(store), interlinear = try XCTUnwrap(session.activeInterlinearPath)
        let other = try bible("Otra con números Strong", store, ["Detrás <num>H310</num> de casa <num>H1004</num> y <num>H1961</num> luz <num>H216</num>."])
        await store.rescan()
        for (word, code) in [("y", "H9002"), ("Detrás", "H310"), ("y", "H9002"), ("de", "H310"), ("casa", "H1004"), ("y", "H9002")] {
            try tap(word, in: session)
            try await settle(session, word)
            XCTAssertEqual(session.strongCode, code, word)
            XCTAssertEqual(session.activeInterlinearPath, interlinear, word)
        }
        // One that an older version left there is put right.
        let settings = try XCTUnwrap(settings)
        settings.set(store.modules.first { $0.filename == other }?.path, forKey: "espada.interlinearMap")
        settings.set(other, forKey: "espada.interlinearMap.filename")
        let again = StudySession(defaults: settings)
        again.applyDefaultModules(from: store)
        XCTAssertEqual(again.activeInterlinearPath, StrongResolve.rankedInterlinearModules(store.modules(of: .bible)).first?.path)
        XCTAssertNotEqual((again.activeInterlinearPath as NSString?)?.lastPathComponent, other)
    }

    /// The «RV1960+» with the grammar has each number a word or two too late, and comes first by its name.
    func test_theNumbersThatStandTooLate_areTheLastAsked() async throws {
        // («Detrás» and «allí» are there in Hebrew, without a number.)
        let raw = "<heb>אַחֲרֵי</heb>1 <span><sup> PF</sup></span> <blu>Detrás</blu> <heb>בַיִת</heb>2 <num>H1004</num>:NCcSMC <blu>casa</blu> "
            + "<heb>שָׁם</heb>3 <span><sup> AB</sup></span> <blu>allí</blu>"
        let (session, _) = try await reading([("Detrás de la casa le declaró allí su nación.", raw)])
        let store = try XCTUnwrap(store)
        let late = try bible("A Reina Valera 1960 con números Strong", store, [
            "Detrás <num>H310</num> PF le declaró su <num>H5046</num> VhAMSJ allí <num>H8033</num> AB su nación <num>H5971</num> NCcSMC",
        ])
        let right = try bible("B Reina Valera 1960 con números Strong", store, ["Detrás <num>H268</num> le declaró <num>H5046</num> su nación <num>H4138</num>"])
        await store.rescan()
        let maps = StrongResolve.rankedInterlinearModules(store.modules(of: .bible)).map(\.filename)
        XCTAssertLessThan(try XCTUnwrap(maps.firstIndex(of: late)), try XCTUnwrap(maps.firstIndex(of: right)))
        for (word, code) in [("nación", "H4138"), ("declaró", "H5046"), ("casa", "H1004"), ("Detrás", "H268"), ("allí", "H8033")] {
            try tap(word, in: session)
            try await settle(session, word)
            XCTAssertEqual(session.strongCode, code, word)
        }
    }

    /// «padre» with the number of a man called Abí, in a Bible with numbers and in the interlinear.
    func test_aNumberPrintedForAnother_opensTheOneMeant() async throws {
        let rows = "<heb>שׁוּט</heb>2 <num>H7751</num>:VqPMSA <blu>rema</blu>"
        let (session, _) = try await reading([
            ("Padre <num>H21</num> rema <num>H7751</num>.", rows),
            ("Padre rema.", "<heb>אָב</heb>1 <num>H21</num>:NCcSMS <blu>Padre</blu> \(rows)"),
        ])
        for verse in [16, 17] {
            session.selectVerse(verse)
            try tap("Padre", in: session)
            try await settle(session, "Padre")
            XCTAssertEqual(session.strongHits.map(\.strong), ["H1"], "Juan 3:\(verse)")
            XCTAssertEqual(session.strongCode, "H1")
        }
    }

    /// The same in a Bible without numbers: they come from the edition of its text that has them.
    func test_aNumberPrintedForAnother_inTheEditionWithNumbers() async throws {
        let (session, _) = try await reading([("Padre rema.", "<heb>שׁוּט</heb>2 <num>H7751</num>:VqPMSA <blu>rema</blu>")])
        let store = try XCTUnwrap(store)
        func edition(_ name: String, _ text: String) throws -> String {
            try module("\(name) de prueba", "bbli", store) { d in
                try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
                for (book, chapter, verse) in TaggedTwin.probes + TaggedTwin.layoutSample {
                    try d.execute(sql: "INSERT INTO Bible VALUES (?, ?, ?, ?)", arguments: [book, chapter, verse, text])
                }
            }
        }
        let plain = try edition("Texto", "Padre rema.")
        _ = try edition("Texto con números 1960+", "Padre <tvm>NCSSM</tvm> <num>H21</num> rema <tvm>VQP</tvm> <num>H7751</num>.")
        await store.rescan()
        session.setActiveModule(path: try XCTUnwrap(store.modules.first { $0.filename == plain }?.path), kind: .bible)
        await session.reloadChapter()
        try tap("Padre", in: session)
        try await settle(session, "Padre")
        XCTAssertEqual(session.strongHits.map(\.strong), ["H1"])
        try tap("rema", in: session)
        try await settle(session, "rema")
        XCTAssertEqual(session.strongHits.first?.strong, "H7751", "from the same edition")
    }

    /// The interlinear has «casa de Ana» as one: «casa» opened the entry of «Ana».
    func test_aWordInAGroup_opensItsOwn_ifAnotherEditionTells() async throws {
        let raw = "<heb>→</heb> \(grey("Casa")) <heb>→</heb> \(grey("de")) ‹ <heb>בֵית</heb>1 <heb>חַנָּה</heb>2 › <num>H2584</num>:<num>H1004</num>:NPLSFN <blu>Ana</blu>"
        let (session, _) = try await reading([("Casa de Ana.", raw)])
        let store = try XCTUnwrap(store)
        func opened(_ word: String) async throws -> [String?] {
            try tap(word, in: session)
            try await settle(session, word)
            return [session.strongCode, session.wordLink?.sentence]
        }
        let together = "En hebreo, «Casa» y «Ana» forman una sola expresión."
        let alone = try await opened("Casa")
        XCTAssertEqual(alone, ["H2584", together], "in a library without one")
        // One of them has its numbers written another way, and none that can be read.
        for text in ["Casa H1004 de Ana H2584.", "Casa <num>H1004</num> de Ana <num>H2584</num>."] {
            _ = try bible("Reina Valera 1909 con números \(text.count)", store, [text])
        }
        await store.rescan()
        let casa = try await opened("Casa"), de = try await opened("de"), ana = try await opened("Ana")
        XCTAssertEqual(casa, ["H1004", nil])
        XCTAssertEqual(de, ["H2584", "En hebreo, «de» y «Ana» forman una sola expresión."])
        XCTAssertEqual(ana, ["H2584", nil])
    }

    /// The entry of a pronoun opened for words that say something and for those beside them: the
    /// interlinear numbers few, so in its index they are rare.
    func test_ofSeveralNumbers_thatOfTheWordOpens() async throws {
        func door(_ word: String, _ code: String = "<num>H1817</num>") -> String { "<heb>דֶּלֶת</heb>1 \(code):NCcSFC <blu>\(word)</blu>" }
        let on = "<heb>עַל</heb>2 <num>H5921</num>:Pu <blu>sobre</blu>"
        let house = "<heb>בַּיִת</heb>1 <num>H1004</num>:NCcMSA <blu>casa</blu>"
        let (session, _) = try await reading([
            ("La puerta <num>H1817</num><num>H1931</num> buena <num>H2896</num>.", "• <blu>La</blu> \(door("puerta")) <heb>טוֹב</heb>2 <num>H2896</num>:JNSF <blu>buena</blu>"),
            ("Una puerta.", "• <blu>Una</blu> \(door("puerta", "<num>H5921</num>:<num>H1817</num>"))"),
            ("Aquella puerta sobre.", "\(door("Aquella puerta", "<num>H1931</num>:<num>H1817</num>")) \(on)"),
            ("Sobre.", on), ("Sobre.", on),
            ("La casa <num>H1004</num><num>H7394</num>.", "• <blu>La</blu> \(house)"), ("Casa.", house), ("Casa, Recab.", "\(house) <heb>רֵכָב</heb>2 <num>H7394</num>:NPMSA <blu>Recab</blu>"),
        ])
        let store = try XCTUnwrap(store)
        store.ensureStrongIndex(interlinearPath: session.activeInterlinearPath)
        let end = Date().addingTimeInterval(20)
        while store.concordance(for: "H1931").total == 0, Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(["H1931", "H1817", "H5921", "H7394", "H1004"].map { store.concordance(for: $0).total }, [1, 3, 4, 1, 3], "as common as they are here")
        func opened(_ verse: Int, _ word: String) async throws -> [String] {
            if session.verse != verse { session.selectVerse(verse) }
            try tap(word, in: session)
            try await settle(session, word)
            XCTAssertEqual(session.strongCode, session.strongHits.first?.strong, word)
            return session.strongHits.map(\.strong)
        }
        for word in ["puerta", "La"] {
            let numbers = try await opened(16, word)
            XCTAssertEqual(numbers, ["H1817", "H1931"], "«\(word)»: as the edition with numbers has them")
        }
        XCTAssertEqual(session.wordLink?.sentence, "«La» no está en el hebreo: acompaña a «puerta».")
        for word in ["puerta", "Una"] {
            let numbers = try await opened(17, word)
            XCTAssertEqual(numbers, ["H1817", "H5921"], "«\(word)»: the interlinear's, the least common first")
        }
        let door = try await opened(18, "puerta"), that = try await opened(18, "Aquella")
        XCTAssertEqual(door, ["H1817", "H1931"], "the pronoun last")
        XCTAssertEqual(that, ["H1931", "H1817"], "but for a word that can be one")
        for word in ["casa", "La"] {
            let numbers = try await opened(21, word)
            XCTAssertEqual(numbers, ["H1004", "H7394"], "«\(word)»: the edition's order, though the second is less common")
        }
    }

    /// The line is of the word it was found for, and of the number that opened with it.
    func test_theLine_isOfNoOtherWord() throws {
        let suite = "TappedWordNumberTests \(UUID().uuidString)", settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let link = WordLink(kind: .added, language: .hebrew, word: "una", host: "casa", phrase: "una casa")
        func line(_ word: String, _ code: String?) throws -> WordLink? {
            settings.set(try JSONSerialization.data(withJSONObject: ["link": try JSONSerialization.jsonObject(with: JSONEncoder().encode(link)), "code": "H1004"]), forKey: "espada.wordLink")
            settings.set(word, forKey: "espada.selectedWord")
            settings.set(code, forKey: "espada.strongCode")
            return StudySession(defaults: settings).wordLink
        }
        XCTAssertEqual(try line("una", "H1004"), link)
        XCTAssertNil(try line("casa", "H1004"))
        XCTAssertNil(try line("una", "H2584"))
        XCTAssertNil(try line("una", nil))
    }

    /// Neither the Bible's own numbers nor the interlinear. It is said in one place.
    func test_aWordNothingIsKnownOf_saysSo() async throws {
        let (session, _) = try await reading([("En casa de Ana, hija, y Eva; adiós.", atHome)])
        try tap("adiós", in: session)
        try await settle(session, "adiós")
        XCTAssertNil(session.strongCode)
        XCTAssertEqual(session.lexiconError, "No se encontró el número Strong de «adiós» en este versículo. Toque otra palabra.")
        XCTAssertEqual(session.contextBannerText, "Juan 3:16 · «adiós»")
    }

    /// A verse with that number on two words («trono» and «silla») had it twice in the line at the top.
    func test_theLineAtTheTop_saysEachNumberOnce() throws {
        let suite = "TappedWordNumberTests \(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let session = StudySession(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        session.selectedWord = "trono"
        func line(_ codes: [String]) -> String? {
            session.strongHits = codes.map { StrongHit(strong: $0, spanish: "trono", greek: "כִּסֵּא", translit: "kissé", sourceModule: "") }
            return session.contextBannerText
        }
        let start = "\(session.locationLabel) · «trono» → H3678 כִּסֵּא (kissé)"
        XCTAssertEqual(line(["H3678"]), start)
        XCTAssertEqual(line(["H3678", "H3678"]), start)
        XCTAssertEqual(line(["H3678", "H2050", "H3678", "H2050", "H1931", "H5921"]), start + " · H2050, H1931", "two more at the most")
    }

    /// The menus' green dots, which say who has the word, were still those of the one before.
    func test_aWordWithoutANumber_hasItsOwnDots() async throws {
        let (session, lexicons) = try await reading([("Hija Ana, hija, Eva.", twoDaughters)], lexicons: [(first: ["G2364"], last: [])])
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

    /// Going on to the next verse while a word was looked up, it left it without the articles of its number: before that was
    /// there, and while its entry was still being read.
    func test_theVoiceGoingOn_leavesAWordItsNumber() async throws {
        for isMapped in [false, true] {
            let (session, lexicons) = try await reading([("Mujer <num>G2096</num> amó <num>G25</num>.", evaLoved), ("Eva.", "")], lexicons: [(first: ["G25"], last: [])])
            try glosses(try XCTUnwrap(store))
            session.setActiveModule(path: lexicons[0], kind: .lexicon)
            session.activeDictionaryPath = try await dictionary("Diccionario de prueba", ["Dios", "Amor"])
            try await settle(session, "open")
            try tap("amó", in: session)
            while isMapped, session.isResolvingStrongs { await Task.yield() }
            XCTAssertTrue(session.isLoadingLexicon, "\(isMapped)")
            session.followReading(17)
            try await settle(session, "amó")
            XCTAssertEqual(session.verse, 17)
            XCTAssertEqual(session.dictionaryResults.map(\.topic), ["Amor"], "\(isMapped)")
            XCTAssertEqual(session.dictionaryResults.first?.relatedStrong, "G25")
        }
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

    /// The other RV1960 has them after the number: «casa» was found in a «CA», and «sucedió» in the «S» of «VAMI3S».
    func test_theGrammarAfterANumber_isNoWord() {
        let raw = "• <num>G1096</num> VAMI3S • <num>G1161</num> C Mientras <num>G1722</num> P él <num>G846</num> RP-ASM decía <num>G3588</num>  <num>G3004</num> DDSM VPAN "
            + "a JAH <num>H3050</num> NPDSMN en <num>H125</num> PB <num>H7146</num> <num>H7147</num> su calva <num>H1</num> NCcSMC, Pu, RBSM3 <num>H2</num> CA, <num>H3</num> Y <num>H4</num> CC"
        // A number behind nothing but those is in the verse, too, and of no word.
        XCTAssertEqual(
            StrongResolve.parseWordStrongTokens(raw).map { "\($0.spanish) \($0.strongs.joined(separator: "+"))" },
            [" G1096", " G1161", "Mientras G1722", "él G846", "decía G3588+G3004", "JAH H3050", "en H125", " H7146+H7147", "calva H1", " H2", " H3", "Y H4"]
        )
        for word in ["sucedió", "casa", "cierto", "pan"] {
            XCTAssertTrue(StrongResolve.resolveFromTokens(word: word, wordIndex: nil, tokens: StrongResolve.parseWordStrongTokens(raw), interlinearPath: "", interlinearTitle: "").isEmpty, word)
        }
        // Capitals in a Bible that writes none are words.
        XCTAssertEqual(StrongResolve.parseWordStrongTokens("JESÚS<num>G2424</num> NAZARENO,<num>G3480</num> REY<num>G935</num> DE LOS JUDIOS<num>G2453</num> y<num>G2532</num> era<num>G2258</num> el<num>G3588</num> escrito").map(\.spanish),
                       ["JESÚS", "NAZARENO", "REY", "JUDIOS", "y", "era", "el"])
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
