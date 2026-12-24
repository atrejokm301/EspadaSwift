import XCTest
import GRDB
@testable import Espada

/// Hebrew and Greek printed inside a lexicon article should be tappable the way verse
/// references are. A lexicon lists uninflected headwords while prose uses inflected
/// forms, so the index is fed from the interlinear, which pairs every inflected run with
/// the Strong's code it carries.
final class OriginalScriptLinkTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ScriptLink-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeIndex(_ verses: [(Int, Int, Int, String)], as name: String = "mini.bbli") throws -> StrongIndex {
        let biblePath = tempDir.appendingPathComponent(name).path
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

    // MARK: - Normalisation

    /// Vocalised prose must fold onto the bare headword, or nothing ever matches.
    func testDiacriticsAndFinalFormsFold() {
        let n = OriginalForms.letters
        XCTAssertEqual(n("רֵאשִׁית"), n("ראשית"))
        XCTAssertEqual(n("אֱלֹהִים"), n("אלהים"))
        XCTAssertEqual(n("ἀγάπη"), n("αγαπη"))
        XCTAssertEqual(n("ἠγάπησεν"), n("ηγαπησεν"))
        // Final letters are positional variants of the same consonant.
        XCTAssertEqual(n("מלך"), n("מלכ"))
        // Final sigma likewise.
        XCTAssertEqual(n("θεός"), n("θεος"))
        // Interlinear word-order digits are not part of the word.
        XCTAssertEqual(n("χαίρετε1"), n("χαίρετε"))
    }

    // MARK: - Resolution

    func testInflectedFormFromTheInterlinearResolves() throws {
        let index = try makeIndex([
            (1, 1, 1, "<heb>רֵאשִׁית</heb>2 <num>H7225</num> <blu>principio</blu>"),
            (43, 3, 16, "<grk>ἠγάπησεν3</grk> êgapêsen <num>G25</num> <blu>amó</blu>"),
        ])
        XCTAssertEqual(index.strong(forForm: "רֵאשִׁית"), "H7225")
        XCTAssertEqual(index.strong(forForm: "ראשית"), "H7225", "unvocalised prose must resolve too")
        XCTAssertEqual(index.strong(forForm: "ἠγάπησεν"), "G25")
    }

    /// Two-letter runs are declension endings (`ης`, `ον`), not words. Linking them would
    /// produce confident-looking nonsense in Tuggy and Swanson, which print them constantly.
    /// With its own vowels or accents one is a word all the same: «בֵּן», «ἐν».
    func testShortFragmentsAreResolvedOnlyAsTheyAreWritten() throws {
        let index = try makeIndex([
            (1, 1, 1, "<heb>בֵּן</heb>1 <num>H1121</num> <blu>hijo</blu>"),
            (43, 1, 1, "<grk>ης1</grk> ês <num>G1</num> <blu>x</blu> <grk>Ἐν2</grk> En <num>G1722</num> <blu>En</blu> <grk>ὃν3</grk> hon <num>G3739</num> <blu>quien</blu>"),
        ])
        XCTAssertNil(index.strong(forForm: "ης"))
        XCTAssertNil(index.strong(forForm: "ον"))
        XCTAssertNil(index.strong(forForm: ""))
        XCTAssertNil(index.strong(forForm: "בן"))
        XCTAssertEqual(["בֵּן", "ἐν", "ὅν"].map { index.strong(forForm: $0) }, ["H1121", "G1722", "G3739"])
    }

    func testUnknownWordsResolveToNothing() throws {
        let index = try makeIndex([(1, 1, 1, "<heb>רֵאשִׁית</heb> <num>H7225</num>")])
        XCTAssertNil(index.strong(forForm: "ἀγάπη"))
        XCTAssertNil(index.strong(forForm: "corazón"))
    }

    /// When a form carries several codes, the one it has most often; of as many, the lowest is the
    /// base lemma by convention.
    func testAmbiguousFormPicksTheMostCommonCode() throws {
        let light = "<heb>אור</heb>1 <num>H216</num> <blu>luz</blu>", shine = "<heb>אור</heb>1 <num>H215</num> <blu>alumbrar</blu>"
        XCTAssertEqual(try makeIndex([(1, 1, 1, light), (1, 1, 2, shine)]).strong(forForm: "אור"), "H215")
        try FileManager.default.removeItem(at: tempDir.appendingPathComponent("mini.bbli"))
        XCTAssertEqual(try makeIndex([(1, 1, 1, light), (1, 1, 2, shine), (1, 1, 3, light)]).strong(forForm: "אור"), "H216")
    }

    /// The vowels tell two words with the same letters apart, and without them the more common one is meant.
    func testAWordIsLookedUpAsItIsWritten() throws {
        let index = try makeIndex([
            (1, 1, 1, "<heb>דָּבָר</heb>1 <num>H1697</num> <blu>palabra</blu> <heb>דֶּבֶר</heb>2 <num>H1698</num> <blu>peste</blu>"),
            (1, 1, 2, "<heb>דָּבָר</heb>1 <num>H1697</num> <blu>cosa</blu>"),
        ])
        XCTAssertEqual(["דָּבָר", "דֶּבֶר", "דבר", "דִּבֵר"].map { index.strong(forForm: $0) }, ["H1697", "H1698", "H1697", "H1697"])
    }

    /// The payoff in Keil and Delitzsch, who quote the text as it stands.
    func testAWordWithWhatIsWrittenOnToIt() throws {
        let index = try makeIndex([(1, 1, 1,
            "‹ <heb>ל</heb>28 <heb>ָ</heb>29 <heb>אֲנָשִׁים</heb>30 › <num>H376</num>:PL, XD, NCcPMNh <blu>varones</blu> "
                + "<heb>דְבָר</heb>12 <num>H1697</num>:NCcSMS <blu>palabra</blu> <heb>וְ</heb>10 <sup> CC</sup> <blu>y</blu> <heb>בִ</heb>11 <sup> PB</sup> <blu>en</blu> <heb>ֹו</heb>13 <sup> RBSM3</sup> <blu>su</blu> "
                + "‹ <heb>ל</heb>3 <heb>ֹו</heb>4 › <sup> PL, RBSM3</sup> <blu>le</blu>"
        )])
        let words = ["אֲנָשִׁים", "לָאֲנָשִׁים", "דְבָר", "דְבָרוֹ", "וּבִדְבָרֹו", "וּבדברו", "לוֹ", "לֹו"]
        XCTAssertEqual(words.map { index.strong(forForm: $0) }, ["H376", "H376", "H1697", "H1697", "H1697", "H1697", "H1931", "H1931"])
    }

    /// «Seiscientos» is שֵׁשׁ מֵאוֹת, and has their numbers the other way round, as most. In others they stand in the
    /// words' order: what a word has elsewhere tells.
    func testTheNumbersOfACellGoToTheirWords() {
        func count(_ verses: String...) -> [String: [String: Int]] { count(verses) }
        func count(_ verses: [String]) -> [String: [String: Int]] {
            var forms = OriginalForms()
            for verse in verses { forms.add(OriginalForms.cells(of: verse)) }
            forms.finish()
            return forms.alone
        }
        let six = "‹ <heb>שֵׁשׁ</heb>4 <heb>מֵאֹות</heb>5 › <num>H3967</num>:<num>H8337</num>:NCNSMN, NCNPFN <blu>seiscientos</blu>"
        XCTAssertEqual(count(six), ["שֵׁשׁ": ["H8337": 1], "מֵאֹות": ["H3967": 1]])
        let israel = "‹ <heb>בְּנֵי</heb>1 <heb>יִשְׂרָאֵל</heb>2 › <num>H1121</num>:<num>H3478</num>:NCcPMC, NPHSMN <blu>israelitas</blu>"
        XCTAssertEqual(count(israel, "<heb>בְּנֵי</heb>1 <num>H1121</num>:NCcPMC <blu>hijos</blu>"), ["בְּנֵי": ["H1121": 2], "יִשְׂרָאֵל": ["H3478": 1]])
        // One of three has none, and its tag tells which.
        let each = "‹ <heb>אִישׁ</heb>21 <heb>אֶל</heb>22 <heb>רֵע</heb>23 <heb>ֵהוּ</heb>24 › <num>H413</num>:<num>H376</num>:NCcdMN, PU, NCcSMS, RBSM3 <blu>el uno al otro</blu>"
        XCTAssertEqual(count(each, "<heb>אִישׁ</heb>1 <num>H376</num>:NCcSMN <blu>varón</blu>"), ["אִישׁ": ["H376": 2], "אֶל": ["H413": 1]])
        XCTAssertEqual(count(each), ["אֶל": ["H413": 1]], "whose the other is, nothing says")
        // What a word has less than once in ten places is a misprint, and tells nothing: they are the other way round, as most.
        func son(_ times: Int, _ code: String) -> [String] { Array(repeating: "<heb>בְּנֵי</heb>1 <num>\(code)</num>:NCcPMC <blu>hijos</blu>", count: times) }
        XCTAssertEqual(count([israel] + son(1, "H1121") + son(9, "H7"))["יִשְׂרָאֵל"], ["H3478": 1])
        XCTAssertEqual(count([israel] + son(1, "H1121") + son(10, "H7"))["יִשְׂרָאֵל"], ["H1121": 1])
        // Greek has them in the words' order.
        XCTAssertEqual(count("<grk>ὁ4 Θεὸς5</grk> ho Theos <num>G3588</num> <num>G2316</num> <blu>Dios</blu>"), ["ὁ": ["G3588": 1], "Θεὸς": ["G2316": 1]])
    }

    /// In «אוֹתָם», «los», a pronoun is written on to «אוֹת». By itself that is «señal».
    func testAWordWithoutItsPronounIsNotAWord() throws {
        let them = "‹ <heb>אוֹת</heb>3 <heb>ָם</heb>4 › <num>H853</num>:PA, RBPM3 <blu>los</blu>", sign = "<heb>אוֹת</heb>1 <num>H226</num>:NCcSFN <blu>señal</blu>"
        let words = ["אוֹת", "אות", "אוֹתָם"], verses = (1...3).map { (1, 1, $0, them) }
        let index = try makeIndex(verses + [(1, 1, 4, sign)])
        XCTAssertEqual(words.map { index.strong(forForm: $0) }, ["H226", "H226", "H853"])
        try FileManager.default.removeItem(at: tempDir.appendingPathComponent("mini.bbli"))
        let other = try makeIndex(verses)
        XCTAssertEqual(words.map { other.strong(forForm: $0) }, ["H853", "H853", "H853"], "unless the text has it only so")
    }

    /// «רָעָה» is most often «mal». In the entry of H7462, or with that number behind it, it is «apacentar».
    func testTheNumberPrintedAndTheEntrysOwnGoFirst() throws {
        let bad = "<heb>רָעָה</heb>1 <num>H7451</num>:NCcSFN <blu>mal</blu>", feed = "<heb>רָעָה</heb>1 <num>H7462</num>:VqAsSM3 <blu>apacentó</blu>"
        let index = try makeIndex([(1, 1, 1, bad), (1, 1, 2, bad), (1, 1, 3, feed)])
        XCTAssertEqual(index.strong(forForm: "רָעָה"), "H7451")
        XCTAssertEqual(index.strong(forForm: "רָעָה", printed: "H7462"), "H7462")
        XCTAssertEqual(index.strong(forForm: "רָעָה", entry: "H7462"), "H7462")
        XCTAssertEqual(index.strong(forForm: "רָעָה", printed: "H7451", entry: "H7462"), "H7451")
        XCTAssertEqual(index.strong(forForm: "רָעָה", printed: "H1", entry: "H2"), "H7451", "it is neither")
        XCTAssertEqual(index.strong(forForm: "מִרְעֶה", printed: "H4829", entry: "H7462"), "H4829", "the text does not have it")
        XCTAssertNil(index.strong(forForm: "מִרְעֶה", entry: "H7462"))
    }

    /// Known only with something written on to it, a word says less than the number beside it. And the number may
    /// be one that the word has with other vowels, or so written.
    func testANumberPrintedForAWordThatIsHardlyKnown() throws {
        let index = try makeIndex([(1, 1, 1,
            "‹ <heb>ל</heb>1 <heb>ִ</heb>2 <heb>יוֹאָב</heb>3 › <num>H3097</num>:PL, XD, NPHSMN <blu>Joab</blu> <heb>רָעָה</heb>4 <num>H7451</num>:NCcSFN <blu>mal</blu> "
                + "<heb>רֵעֶה</heb>6 <num>H7463</num>:NCcSMN <blu>amigo</blu> ‹ <heb>הָ</heb>8 <heb>רעה</heb>9 › <num>H7462</num>:XD, VqPsSM <blu>pastor</blu>"
        )])
        XCTAssertEqual(index.strong(forForm: "לִיוֹאָב"), "H3097")
        XCTAssertEqual(index.strong(forForm: "ליואב"), "H3097")
        XCTAssertEqual(index.strong(forForm: "לְיוּאָב", printed: "H446"), "H446", "known only joined")
        XCTAssertEqual(index.strong(forForm: "לְיוּאָב", entry: "H446"), "H3097", "the entry's own is no word of it")
        XCTAssertEqual(index.strong(forForm: "רָעָה"), "H7451")
        XCTAssertEqual(index.strong(forForm: "רָעָה", printed: "H7463"), "H7463", "by its letters")
        XCTAssertEqual(index.strong(forForm: "הָרָעָה", printed: "H7462"), "H7462", "with the article")
        XCTAssertEqual(index.strong(forForm: "רָעָה", printed: "H446"), "H7451", "it is not that one")
    }

    /// Each place in the text weighs ten, three with something written on to the word.
    func testAWordByItselfWeighsMore() throws {
        let from = "‹ <heb>מָ</heb>1 <heb>רוֹם</heb>2 › <num>H7312</num>:PM, NCcSMN <blu>de la altivez</blu>", height = "<heb>מָרוֹם</heb>1 <num>H4791</num>:NCcSMN <blu>altura</blu>"
        func answer(_ joined: Int) throws -> String? {
            let index = try makeIndex((1...joined).map { (1, 1, $0, from) } + [(1, 2, 1, height)])
            try FileManager.default.removeItem(at: tempDir.appendingPathComponent("mini.bbli"))
            return index.strong(forForm: "מָרוֹם")
        }
        XCTAssertEqual(try [3, 4].map(answer), ["H4791", "H7312"])
    }

    /// Each with the number behind it, and whether it stands by itself.
    func testWhatStandsAroundAWord() {
        func asked(_ prose: String) -> [String] {
            var asked: [String] = []
            _ = StudyLinkParser.attributed(prose, bodyColor: .primary, linkColor: .accentColor) { word, printed, isAlone in
                asked.append([word, printed ?? "-", isAlone ? "sola" : "con otra"].joined(separator: " "))
                return nil
            }
            return asked
        }
        XCTAssertEqual(asked("de H7462 ( רָעָה , H7451 ), ἄδολος[G97]; λόγος G03056"), ["רָעָה H7451 sola", "ἄδολος G97 sola", "λόγος G3056 sola"])
        XCTAssertEqual(asked("(חֲזוֹת) ḥăzôt H2379, παραγίνομαι From G3844"), ["חֲזוֹת H2379 sola", "παραγίνομαι - sola"], "how it is said, and another's")
        XCTAssertEqual(asked("Cognados: ( מַלְמֵד ) malmēd H4451 ; (פָּצַע\u{200E} H6481) y תְּכוּנָה \u{200E} H8499"), ["מַלְמֵד H4451 sola", "פָּצַע H6481 sola", "תְּכוּנָה H8499 sola"], "a space, and a mark that is not seen")
        XCTAssertEqual(asked("ὁ λόγος; λόγος ὁ"), ["λόγος - sola", "λόγος - con otra"], "after an article it is by itself")
        XCTAssertEqual(asked("יָרֵא G5399; ἀγάπη H160; λόγος, Jn 1:1 G3056"), ["יָרֵא - sola", "ἀγάπη - sola", "λόγος - sola"], "the other language, and farther on")
        XCTAssertEqual(asked("בֵּן אָדָם, עַל־פְּנֵי; רָעָה, רַע"), ["בֵּן - con otra", "אָדָם - con otra", "עַל - con otra", "פְּנֵי - con otra", "רָעָה - sola", "רַע - sola"])
    }

    // MARK: - Rendering

    /// The payoff: Greek inside a Tuggy definition becomes a Strong's link.
    func testScriptRunsInProseBecomeLinks() throws {
        let index = try makeIndex([
            (43, 3, 16, "<grk>ἠγάπησεν</grk> <num>G25</num> <blu>amó</blu>"),
        ])
        let prose = "Amor. El sustantivo del cual ἠγάπησεν es el verbo."
        let links = StudyLinkParser.attributed(
            prose,
            bodyColor: .primary,
            linkColor: .accentColor,
            scriptResolver: { word, printed, _ in index.strong(forForm: word, printed: printed) }
        )
        let linked = links.runs.compactMap { run -> String? in
            guard run.link != nil else { return nil }
            return String(links[run.range].characters)
        }
        XCTAssertEqual(linked, ["ἠγάπησεν"])
    }

    /// Thayer's prints the accents as characters of their own; a maqaf ties two words; after a hyphen
    /// stands an ending.
    func testAWordIsTakenWhole() {
        let prose = "βία\u{301}ζω, עַל־פְּנֵי, λόγος, -ου; ἀγαθός, -ή, -όν; ἔργον\u{387} καὶ—ἰδού\u{37E}"
        var asked: [String] = []
        let links = StudyLinkParser.attributed(prose, bodyColor: .primary, linkColor: .accentColor) { word, _, _ in
            asked.append(word)
            return "G1"
        }
        XCTAssertEqual(asked, ["βία\u{301}ζω", "עַל", "פְּנֵי", "λόγος", "ἀγαθός", "ἔργον", "καὶ", "ἰδού"])
        XCTAssertEqual(links.runs.count { $0.link != nil }, 8)
        XCTAssertEqual(String(links.characters), prose)
    }

    /// The interlinear leaves some words without a number; its grammar tag tells which they are.
    func testAWordThatTheInterlinearLeavesWithoutANumber() throws {
        let index = try makeIndex([(1, 5, 4,
            "<heb>אַחֲרֵי</heb>5 <sup> PF</sup> <blu>después</blu> ‹ <heb>הֹולִיד</heb>6 <heb>ֹו</heb>7 › <num>H3205</num>:VhAT---S, RBSM3 <blu>engendró</blu> "
                + "‹ <heb>אַחֲרֵי</heb>14 <heb>כֵן</heb>15 › <num>H3651</num>:PF, Am <blu>después</blu> <heb>אָחֳרִי</heb>20 <num>H317</num>:AbNSFN <blu>otro</blu> "
                + "<heb>יַיִן</heb>30 <sup> NCcSMN</sup> <blu>vino</blu>"
        )])
        XCTAssertEqual(["אַחֲרֵי", "כֵן", "אָחֳרִי", "יַיִן"].map { index.strong(forForm: $0) }, ["H310", "H3651", "H317", nil])
        let more = try makeIndex([
            (5, 7, 17, "<heb>אֵיכָה</heb>13 <sup> AId</sup> <blu>¿cómo</blu>"), (1, 8, 22, "<heb>עֹד</heb>1 <sup> AQS</sup> <blu>Mientras</blu>"),
            // Two of three have none, and the one printed is the third's.
            (24, 13, 27, "‹ <heb>אַחֲרֵי</heb>23 <heb>מָתַי</heb>24 <heb>עוֹד</heb>25 › <num>H4970</num>:PF, AIe, AsT <blu>al fin</blu>"),
        ], as: "otra.bbli")
        XCTAssertEqual(["אֵיכָה", "עֹד", "עוֹד", "מָתַי", "אַחֲרֵי"].map { more.strong(forForm: $0) }, ["H349", "H5750", "H5750", "H4970", "H310"])
    }

    /// Without a resolver the parser stays pure — script is plain text, as before.
    func testNoResolverLeavesScriptUnlinked() {
        let attributed = StudyLinkParser.attributed(
            "El sustantivo ἀγάπη aquí.",
            bodyColor: .primary,
            linkColor: .accentColor
        )
        XCTAssertTrue(attributed.runs.allSatisfy { $0.link == nil })
    }

    /// A number takes the direction of the Hebrew word before it, and was drawn on its other side: «2 ,עָלָהR 2:11».
    func testANumberBehindAHebrewWordGoesWithWhatComesAfterIt() throws {
        let mark = "\u{200E}"
        for (text, shown) in [
            ("ni. , Jue 16:3. עָלָה , 2R 2:11.", "ni. , Jue 16:3. עָלָה , \(mark)2R 2:11."), ("אָב1) Padre", "אָב\(mark)1) Padre"),
            ("אָמְרִי (447) se encuentra", "אָמְרִי (\(mark)447) se encuentra"),
        ] { XCTAssertEqual(StudyLinkParser.keepingNumbersInPlace(text), shown) }
        for text in ["גנב (13)", "גנב (13)\n1Cr 4:8", "אָב 2 בֵּן", "2) Padre, אָב", "Is 10:4. 2R 2:11", "λόγος , 2Co 5:1", "רָעָה , H7462"] {
            XCTAssertEqual(StudyLinkParser.keepingNumbersInPlace(text), text)
        }
        let entry = StudyLinkParser.attributed("A.T. עָלָה , 2R 2:11.", bodyColor: .primary, linkColor: .blue, scriptResolver: { _, _, _ in "H5927" })
        let links = entry.runs.compactMap { run in run.link.map { (String(entry[run.range].characters), StudyLink.from(url: $0)) } }
        XCTAssertEqual(links.map(\.0), ["עָלָה", "2R 2:11"])
        XCTAssertEqual(links.map(\.1), [.strong("H5927"), .verse(book: 12, chapter: 2, verse: 11, verseEnd: 11)])
        // As it is drawn, in a paragraph that runs from the left: how far the «R» stands from its «2».
        func distance(_ text: String) throws -> CGFloat {
            let style = NSMutableParagraphStyle(), book = (text as NSString).range(of: "2R").location
            style.baseWritingDirection = .leftToRight
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 12), .paragraphStyle: style]))
            var places: [CFIndex: CGFloat] = [:]
            for run in try XCTUnwrap(CTLineGetGlyphRuns(line) as? [CTRun]) {
                let count = CTRunGetGlyphCount(run)
                var indices = [CFIndex](repeating: 0, count: count), points = [CGPoint](repeating: .zero, count: count)
                CTRunGetStringIndices(run, CFRange(), &indices)
                CTRunGetPositions(run, CFRange(), &points)
                for (index, point) in zip(indices, points) { places[index] = point.x }
            }
            return try XCTUnwrap(places[book + 1]) - XCTUnwrap(places[book])
        }
        XCTAssertGreaterThan(try distance("A.T. עָלָה , 2R 2:11."), 20, "nothing to put right")
        XCTAssertLessThan(try distance(String(entry.characters)), 10)
    }

    /// Verse references must keep working alongside the new script links.
    func testVerseReferencesStillLinkWhenScriptLinkingIsOn() throws {
        let index = try makeIndex([(43, 3, 16, "<grk>ἠγάπησεν</grk> <num>G25</num>")])
        let prose = "Véase Jua 3:16 y también ἠγάπησεν."
        let attributed = StudyLinkParser.attributed(
            prose,
            bodyColor: .primary,
            linkColor: .accentColor,
            scriptResolver: { word, printed, _ in index.strong(forForm: word, printed: printed) }
        )
        let linked = attributed.runs.compactMap { run -> String? in
            guard run.link != nil else { return nil }
            return String(attributed[run.range].characters)
        }
        XCTAssertTrue(linked.contains("Jn 3:16"), "shown with the app's abbreviation: \(linked)")
        XCTAssertTrue(linked.contains("ἠγάπησεν"), "\(linked)")
    }
}
