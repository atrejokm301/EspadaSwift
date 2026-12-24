import XCTest
import GRDB
@testable import Espada

/// The reverse index answers "where else is this word used?" — a question the app could
/// not previously ask, because scanning the interlinear for one code took ~1 900 ms.
final class StrongIndexTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("StrongIndexTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    /// Build a miniature interlinear in the real e-Sword shape.
    private func makeBible(_ verses: [(Int, Int, Int, String)]) throws -> String {
        let path = tempDir.appendingPathComponent("mini.bbli").path
        let db = try DatabaseQueue(path: path)
        try db.write { d in
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            for (b, c, v, s) in verses {
                try d.execute(
                    sql: "INSERT INTO Bible VALUES (?, ?, ?, ?)",
                    arguments: [b, c, v, s]
                )
            }
        }
        return path
    }

    private func lexicon(_ name: String, _ entries: [(String, String)]) throws -> String {
        let path = tempDir.appendingPathComponent(name).path
        try DatabaseQueue(path: path).write { d in
            try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            for (topic, word) in entries { try d.execute(sql: "INSERT INTO Lexicon VALUES (?, ?)", arguments: [topic, "<p>\(word)</p><p>texto</p>"]) }
        }
        return path
    }

    private func makeIndex() throws -> StrongIndex {
        try StrongIndex(url: tempDir.appendingPathComponent("index.sqlite"))
    }

    // MARK: - Building

    func testBuildExtractsEveryCodePerVerse() throws {
        let bible = try makeBible([
            (1, 1, 1, "<heb>בְּ</heb> <num>H7225</num> <blu>principio</blu> <num>H430</num> <blu>Dios</blu>"),
            (1, 1, 2, "<num>H776</num> <blu>tierra</blu>"),
            (43, 3, 16, "<grk>ἠγάπησεν</grk> <num>G25</num> <blu>amó</blu> <num>G2316</num> <blu>Dios</blu>"),
        ])
        let index = try makeIndex()
        let rows = try index.rebuild(from: .init(path: bible))

        XCTAssertEqual(rows, 5)
        XCTAssertEqual(index.occurrenceCount(of: "H430"), 1)
        XCTAssertEqual(index.occurrences(of: "H430").first,
                       StrongIndex.Occurrence(book: 1, chapter: 1, verse: 1))
        XCTAssertEqual(index.occurrenceCount(of: "G2316"), 1)
    }

    /// The same code twice in one verse is one occurrence — a concordance lists passages.
    func testRepeatedCodeInOneVerseCountsOnce() throws {
        let bible = try makeBible([
            (1, 1, 1, "<num>H853</num> <blu>•</blu> <num>H853</num> <blu>•</blu> <num>H430</num> <blu>Dios</blu>"),
        ])
        let index = try makeIndex()
        XCTAssertEqual(try index.rebuild(from: .init(path: bible)), 2)
        XCTAssertEqual(index.occurrenceCount(of: "H853"), 1)
    }

    /// «padre» is printed as H21, which is a man called Abí, in 126 verses of the interlinear.
    func testANumberPrintedForAnotherIsFiledUnderTheOneMeant() throws {
        let bible = try makeBible([
            (1, 2, 24, "<heb>אביו</heb>3 <num>H21</num> <blu>padre</blu>"),
            (12, 18, 2, "<heb>אבי</heb>5 <num>H21</num> <blu>Abi</blu>"),
        ])
        let index = try makeIndex()
        try index.rebuild(from: .init(path: bible))
        XCTAssertEqual(index.occurrences(of: "H1"), [.init(book: 1, chapter: 2, verse: 24)])
        XCTAssertEqual(index.occurrences(of: "H21"), [.init(book: 12, chapter: 18, verse: 2)])
        XCTAssertEqual(index.strong(forForm: "אביו"), "H1", "and so is the Hebrew word tapped in an article")
    }

    /// The Spanish Strong prints the point holam as a letter: «קויל» for קוֹל.
    func testAHeadwordWithItsHolamPrintedAsALetterIsFoundByTheWord() throws {
        let path = tempDir.appendingPathComponent("strong.lexi").path
        try DatabaseQueue(path: path).write { d in
            try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            try d.execute(sql: "INSERT INTO Lexicon VALUES ('H6963', ?)", arguments: [
                #"<p><span style="color:#800080;">קויל</span></p><p><span style="color:#000080;">col</span></p><p>algo que se oye.</p>"#,
            ])
        }
        let index = try makeIndex()
        try index.rebuild(from: .init(path: makeBible([(1, 1, 1, "<num>H430</num>")])))
        _ = try index.indexLexiconHeadwords(paths: [path])
        XCTAssertEqual(index.strong(forForm: "קוֹל"), "H6963")
        XCTAssertNil(index.strong(forForm: "קויל"))
    }

    /// The interlinear's own number for a word goes first; a lexicon's decides where the text has it seldom.
    func testTheWordOverAnEntryWeighsByHowOftenItsNumberIsInTheText() throws {
        let light = "<heb>אוֹר</heb>1 <num>H216</num>:NCcSMN <blu>luz</blu>", carry = "<heb>נֹשֵׂא</heb>1 <num>H5375</num>:VqAPSM-N <blu>lleva</blu>"
        let index = try makeIndex()
        try index.rebuild(from: .init(path: makeBible(
            (1...30).map { (1, 1, $0, carry) } + [(1, 2, 1, light), (6, 13, 5, "<heb>נָשָׂא</heb>1 <num>H4984</num>:VqAsSM3 <blu>se levantó</blu>")]
        )))
        XCTAssertEqual(index.strong(forForm: "נָשָׂא"), "H4984", "all that the text has of it")
        let paths = [
            try lexicon("a.lexi", [("H5375", "נָשָׂא"), ("H2148", "זְכַרְיָה"), ("H215", "אוֹר")]),
            try lexicon("b.lexi", [("H5375", "נָשָׂא"), ("H2148", "זְכַרְיָה")]), try lexicon("e.lexi", [("H2148", "זְכַרְיָהוּ"), ("H2148", "זְכַרְיָה")]),
            // One that begins an entry with another word, and one with the Greek of the Septuagint under Hebrew numbers.
            try lexicon("c.lexi", [("H5375", "סוּר"), ("H2148", "בָּרוּךְ")]), try lexicon("d.lexi", [("H1", "πατήρ")]),
        ]
        try index.indexLexiconHeadwords(paths: paths)
        XCTAssertEqual(index.strong(forForm: "נָשָׂא"), "H5375", "«llevar», in thirty verses")
        XCTAssertEqual(index.strong(forForm: "אוֹר"), "H216", "its number is nowhere in the text")
        XCTAssertEqual(index.strong(forForm: "זְכַרְיָה"), "H2148")
        XCTAssertEqual([index.strong(forForm: "סוּר"), index.strong(forForm: "בָּרוּךְ"), index.strong(forForm: "πατήρ")], ["H5375", nil, nil])
    }

    /// «אֵל» stands over «a, hacia» too, which is in four thousand verses and never written so.
    func testANumberInThousandsOfVersesDoesNotTakeAWordOfTheText() throws {
        let to = "<heb>אֶל</heb>1 <num>H413</num>:PU <blu>a</blu>", god = "<heb>אֵל</heb>1 <num>H410</num>:NCcSMN <blu>Dios</blu>"
        let index = try makeIndex()
        try index.rebuild(
            from: .init(path: makeBible((1...1_500).map { (1, 1, $0, to) } + (1...110).map { (18, 1, $0, god) })),
            lexicons: [lexicon("a.lexi", [("H413", "אֵל"), ("H410", "אֵל")])]
        )
        XCTAssertEqual(["אֵל", "אֶל"].map { index.strong(forForm: $0) }, ["H410", "H413"])
    }

    /// One lexicon writes «מַטָּה» over «vara», where the rest have «מַטֶּה». It is «abajo».
    func testTheVowelsOfOneLexiconDoNotDecide() throws {
        let rod = "<heb>מַטֵּה</heb>1 <num>H4294</num>:NCcSMC <blu>vara</blu>", below = "<heb>מָטָּה</heb>1 <num>H4295</num>:AbD <blu>abajo</blu>"
        let index = try makeIndex(), most = [("H4294", "מַטֶּה"), ("H4295", "מַטָּה")]
        try index.rebuild(from: .init(path: makeBible((1...20).map { (4, 17, $0, rod) } + [(5, 28, 13, below)])), lexicons: [
            lexicon("a.lexi", most), lexicon("b.lexi", most), lexicon("c.lexi", most), lexicon("d.lexi", [("H4294", "מַטָּה")]),
        ])
        XCTAssertEqual(["מַטָּה", "מַטֶּה", "מטה"].map { index.strong(forForm: $0) }, ["H4295", "H4294", "H4294"])
    }

    /// «דָּמָהּ», «su sangre», has the letters and vowels of «דָּמָה», «parecerse». An entry says the latter.
    func testAWordOverAnEntryGoesBeforeOneWithItsPronoun() throws {
        let blood = try makeBible([(3, 12, 7, "‹ <heb>דָּמ</heb>1 <heb>ָהּ</heb>2 › <num>H1818</num>:NCcSMS, RBSF3 <blu>sangre</blu>")]), index = try makeIndex()
        try index.rebuild(from: .init(path: blood))
        XCTAssertEqual(index.strong(forForm: "דָּמָה"), "H1818", "all that the text has of it")
        try index.indexLexiconHeadwords(paths: [lexicon("a.lexi", [("H1818", "דָּם"), ("H1819", "דָּמָה")])])
        XCTAssertEqual(index.strong(forForm: "דָּמָה"), "H1819")
    }

    /// After «ὦ», «oh», comes the word of an example.
    func testAWordOfOneLetterIsNotTheNextOne() throws {
        XCTAssertNil(StrongIndex.firstScriptRun(in: "ὦ oh, como en ὦ Θεόφιλε"))
        XCTAssertEqual(StrongIndex.firstScriptRun(in: "de λόγος, y λόγῳ"), "λόγος")
    }

    /// Closed before the lexicons were read, the app never read them.
    func testTheIndexIsCurrentOnlyWithTheWordsOfTheLexicons() throws {
        let index = try makeIndex(), source = StrongIndex.Source(path: try makeBible([(1, 1, 1, "<heb>אֶרֶץ</heb>1 <num>H776</num>")]))
        let paths = [try lexicon("a.lexi", [("H1697", "דָּבָר")]), try lexicon("b.lexi", [("H1698", "דֶּבֶר")])]
        var before: [Bool] = [], last = 0.0
        try index.rebuild(from: source, lexicons: paths) { fraction in
            XCTAssertGreaterThan(fraction, last)
            last = fraction
            if fraction < 1 { before.append(index.isCurrent(for: source)) }
        }
        XCTAssertEqual(before, [false, false])
        XCTAssertEqual(last, 1)
        XCTAssertTrue(index.isCurrent(for: source))
        XCTAssertEqual(["אֶרֶץ", "דָּבָר", "דֶּבֶר"].map { index.strong(forForm: $0) }, ["H776", "H1697", "H1698"])
    }

    /// One added when there was an index already never gave its words.
    func testALexiconThatComesLaterIsReadToo() throws {
        let index = try makeIndex(), source = StrongIndex.Source(path: try makeBible([(1, 1, 1, "<heb>אֶרֶץ</heb>1 <num>H776</num>")]))
        let first = try lexicon("a.lexi", [("H1697", "דָּבָר")])
        try index.rebuild(from: source, lexicons: [first])
        XCTAssertTrue(index.isCurrent(for: source, lexicons: [first]))
        let later = try lexicon("b.lexi", [("H1698", "דֶּבֶר")])
        XCTAssertFalse(index.isCurrent(for: source, lexicons: [first, later]))
        XCTAssertNotEqual(index.strong(forForm: "דֶּבֶר"), "H1698")
        try index.rebuild(from: source, lexicons: [first, later])
        XCTAssertTrue(index.isCurrent(for: source, lexicons: [later, first]))
        XCTAssertEqual(index.strong(forForm: "דֶּבֶר"), "H1698")
        // One that is gone takes nothing away; another under its name has words of its own.
        XCTAssertTrue(index.isCurrent(for: source, lexicons: [first]))
        try FileManager.default.removeItem(atPath: later)
        _ = try lexicon("b.lexi", (1...400).map { ("H\($0)", "דֶּבֶר") })
        XCTAssertFalse(index.isCurrent(for: source, lexicons: [first, later]))
    }

    /// Without the words of the lexicons it is not whole, and is made anew at the next launch.
    func testAnIndexThatCouldNotTakeTheWordsOfTheLexiconsIsNotCurrent() throws {
        let index = try makeIndex(), source = StrongIndex.Source(path: try makeBible([(1, 1, 1, "<heb>אֶרֶץ</heb>1 <num>H776</num>")]))
        let path = try lexicon("a.lexi", [("H1697", "דָּבָר")])
        try DatabaseQueue(path: tempDir.appendingPathComponent("index.sqlite").path).write { d in
            try d.execute(sql: "CREATE TRIGGER full BEFORE INSERT ON Word WHEN NEW.strong = 'H1697' BEGIN SELECT RAISE(ABORT, 'sin espacio'); END")
        }
        try index.rebuild(from: source, lexicons: [path])
        XCTAssertFalse(index.isCurrent(for: source))
        XCTAssertEqual(index.strong(forForm: "אֶרֶץ"), "H776", "what the text has is there")
    }

    /// The number that a word of the interlinear is put right by is the first of its cell, as when the verse is read.
    func testTheSecondNumberOfACellStaysAsItIs() throws {
        let sons = "‹ <heb>בְּנֵי</heb>16 <heb>בְנָיָה</heb>17 › <num>H1141</num> <num>H1141</num>:NCcPMC, NPHSMN <blu>hijos de Benaía</blu>"
        let index = try makeIndex(), path = try makeBible([(13, 27, 14, sons)])
        try index.rebuild(from: .init(path: path))
        XCTAssertEqual(index.codes(inBook: 13, chapter: 27, verse: 14), ["H1121", "H1141"])
        XCTAssertTrue(StrongSlips.corrected(raw: sons, book: 13, chapter: 27, verse: 14).contains("<num>H1121</num> <num>H1141</num>"))
    }

    /// Until version 3 the words had no counts.
    func testAnOlderIndexIsMadeAnew() throws {
        let url = tempDir.appendingPathComponent("index.sqlite"), source = StrongIndex.Source(path: try makeBible([(1, 1, 1, "<heb>אֶרֶץ</heb>1 <num>H776</num>")]))
        try DatabaseQueue(path: url.path).write { d in
            try d.execute(sql: "CREATE TABLE Form (form TEXT NOT NULL, strong TEXT NOT NULL, PRIMARY KEY (form, strong)) WITHOUT ROWID")
            try d.execute(sql: "INSERT INTO Form VALUES ('ארצ', 'H1')")
            try d.execute(sql: "CREATE TABLE Meta (key TEXT PRIMARY KEY, value TEXT)")
            try d.execute(sql: "INSERT INTO Meta VALUES ('source', ?)", arguments: [source.fingerprint.replacingOccurrences(of: "v3", with: "v2")])
        }
        let index = try StrongIndex(url: url)
        XCTAssertFalse(index.isCurrent(for: source))
        try index.rebuild(from: source)
        XCTAssertTrue(index.isCurrent(for: source))
        XCTAssertEqual(index.strong(forForm: "אֶרֶץ"), "H776")
        XCTAssertFalse(try DatabaseQueue(path: url.path).read { try $0.tableExists("Form") })
    }

    /// Zero-padded and spaced forms in the wild must land on the same code.
    func testCodeVariantsNormaliseToOneEntry() throws {
        let bible = try makeBible([
            (1, 1, 1, "<num>H0430</num> <blu>Dios</blu>"),
            (1, 1, 2, "<num>H 430</num> <blu>Dios</blu>"),
            (1, 1, 3, "<num>h430</num> <blu>Dios</blu>"),
        ])
        let index = try makeIndex()
        try index.rebuild(from: .init(path: bible))
        XCTAssertEqual(index.occurrenceCount(of: "H430"), 3)
        XCTAssertEqual(index.occurrenceCount(of: "H0430"), 3, "lookup must normalise too")
    }

    // MARK: - Queries

    func testOccurrencesComeBackInCanonicalOrder() throws {
        let bible = try makeBible([
            (43, 3, 16, "<num>H1</num>"),
            (1, 1, 1, "<num>H1</num>"),
            (1, 2, 1, "<num>H1</num>"),
            (1, 1, 5, "<num>H1</num>"),
        ])
        let index = try makeIndex()
        try index.rebuild(from: .init(path: bible))
        XCTAssertEqual(
            index.occurrences(of: "H1").map { "\($0.book):\($0.chapter):\($0.verse)" },
            ["1:1:1", "1:1:5", "1:2:1", "43:3:16"]
        )
    }

    func testLimitCapsTheListButNotTheCount() throws {
        let verses = (1...50).map { (1, 1, $0, "<num>H1</num>") }
        let bible = try makeBible(verses)
        let index = try makeIndex()
        try index.rebuild(from: .init(path: bible))
        XCTAssertEqual(index.occurrences(of: "H1", limit: 10).count, 10)
        XCTAssertEqual(index.occurrenceCount(of: "H1"), 50)
    }

    func testCodesInOneVerse() throws {
        let bible = try makeBible([
            (43, 3, 16, "<num>G25</num> <num>G2316</num> <num>G2889</num>"),
            (43, 3, 17, "<num>G2889</num>"),
        ])
        let index = try makeIndex()
        try index.rebuild(from: .init(path: bible))
        XCTAssertEqual(index.codes(inBook: 43, chapter: 3, verse: 16), ["G2316", "G25", "G2889"])
        XCTAssertEqual(index.codes(inBook: 43, chapter: 3, verse: 17), ["G2889"])
        XCTAssertTrue(index.codes(inBook: 99, chapter: 1, verse: 1).isEmpty)
    }

    func testUnknownAndMalformedCodesReturnNothing() throws {
        let bible = try makeBible([(1, 1, 1, "<num>H430</num>")])
        let index = try makeIndex()
        try index.rebuild(from: .init(path: bible))
        XCTAssertTrue(index.occurrences(of: "H9999").isEmpty)
        XCTAssertEqual(index.occurrenceCount(of: "H9999"), 0)
        XCTAssertTrue(index.occurrences(of: "corazón").isEmpty)
        XCTAssertTrue(index.occurrences(of: "").isEmpty)
    }

    // MARK: - Freshness

    func testIndexReportsCurrentOnlyAfterBuilding() throws {
        let bible = try makeBible([(1, 1, 1, "<num>H430</num>")])
        let source = StrongIndex.Source(path: bible)
        let index = try makeIndex()
        XCTAssertFalse(index.isCurrent(for: source))
        try index.rebuild(from: source)
        XCTAssertTrue(index.isCurrent(for: source))
    }

    /// A different interlinear must not be answered from the old index.
    func testSwitchingSourceInvalidatesTheIndex() throws {
        let first = try makeBible([(1, 1, 1, "<num>H430</num>")])
        let index = try makeIndex()
        try index.rebuild(from: .init(path: first))

        let second = tempDir.appendingPathComponent("other.bbli").path
        let db = try DatabaseQueue(path: second)
        try db.write { d in
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            try d.execute(sql: "INSERT INTO Bible VALUES (1, 1, 1, '<num>H1</num>')")
        }
        XCTAssertFalse(index.isCurrent(for: .init(path: second)))
    }

    /// Rebuilding replaces rather than accumulates.
    func testRebuildDoesNotDuplicateRows() throws {
        let bible = try makeBible([(1, 1, 1, "<num>H430</num> <num>H776</num>")])
        let index = try makeIndex()
        try index.rebuild(from: .init(path: bible))
        try index.rebuild(from: .init(path: bible))
        XCTAssertEqual(index.occurrenceCount, 2)
        XCTAssertEqual(index.occurrenceCount(of: "H430"), 1)
    }

    /// The index outlives the process — that is the whole point of persisting it.
    func testIndexSurvivesReopen() throws {
        let bible = try makeBible([(1, 1, 1, "<num>H430</num>")])
        let url = tempDir.appendingPathComponent("index.sqlite")
        let source = StrongIndex.Source(path: bible)
        try StrongIndex(url: url).rebuild(from: source)

        let reopened = try StrongIndex(url: url)
        XCTAssertTrue(reopened.isCurrent(for: source))
        XCTAssertEqual(reopened.occurrenceCount(of: "H430"), 1)
    }

    // MARK: - Edge cases

    func testEmptyAndTaglessBibleBuildsCleanly() throws {
        let bible = try makeBible([
            (1, 1, 1, ""),
            (1, 1, 2, "En el principio creó Dios los cielos y la tierra."),
        ])
        let index = try makeIndex()
        XCTAssertEqual(try index.rebuild(from: .init(path: bible)), 0)
        XCTAssertEqual(index.occurrenceCount, 0)
    }

    func testProgressReachesCompletion() throws {
        let bible = try makeBible((1...100).map { (1, 1, $0, "<num>H\($0)</num>") })
        let index = try makeIndex()
        var last: Double = -1
        try index.rebuild(from: .init(path: bible)) { last = $0 }
        XCTAssertEqual(last, 1, accuracy: 0.0001)
    }
}
