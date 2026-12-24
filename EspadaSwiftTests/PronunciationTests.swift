import XCTest
@testable import Espada

/// The pronunciation shown beside the original word: only what sounds like it. (Invented entries, in
/// the markup of the dictionary each test names.)
final class PronunciationTests: XCTestCase {

    // MARK: Which Latin word is the lemma's

    private func isPronunciation(_ latin: String, of lemma: String) -> Bool {
        Pronunciation.first(of: [latin], like: lemma) != nil
    }

    func test_aWordWithTheLemmasLetters_isItsPronunciation() {
        for (latin, lemma) in [
            ("asher", "אֲשֶׁר"), ("berít", "בְּרִית"), ("kjarér", "חָרֵר"), ("Tsiyón", "צִיּוֹן"), ("Yejoshúa", "יְהוֹשֻׁעַ"), ("’ăḇ", "אָב"),
            ("légo", "λέγω"), ("agapē", "ἀγάπη"), ("jaíro", "χαίρω"), ("psalmós", "ψαλμός"), ("dsánatos", "θάνατος"),
            ("thoo-mee-ah’-o", "θυμιάω"),
        ] {
            XCTAssertTrue(isPronunciation(latin, of: lemma), "«\(latin)» is \(lemma)")
        }
    }

    func test_shortWords_areTakenToo() {
        for (latin, lemma) in [("lo", "לֹא"), ("el", "אֶל"), ("jo", "ὁ"), ("en", "ἐν")] {
            XCTAssertTrue(isPronunciation(latin, of: lemma), "«\(latin)» is \(lemma)")
        }
    }

    func test_aWordThatOnlyStandsBesideIt_isNot() {
        for (latin, lemma) in [
            ("todo", "אֲשֶׁר"), ("corazón", "לֵב"), ("LXX", "לֵב"), ("fig", "λέγω"), ("amor", "ἀγάπη"), ("fut", "χρίω"), ("Untar", "χρίω"),
            ("magia", "μαγεύω"), ("aoristo", "ἀνορθόω"),
        ] {
            XCTAssertFalse(isPronunciation(latin, of: lemma), "«\(latin)» is not \(lemma)")
        }
    }

    func test_accentsAndPoints_doNotMatter_howeverTheyAreWritten() {
        XCTAssertTrue(isPronunciation("berít", of: "ברית"))
        XCTAssertTrue(isPronunciation("agápe", of: "ἀγάπη".decomposedStringWithCanonicalMapping))
        XCTAssertTrue(isPronunciation("agápe".decomposedStringWithCanonicalMapping, of: "αγαπη"))
    }

    func test_theFirstThatFits_withoutItsBracketsAndCommas() {
        XCTAssertEqual(Pronunciation.first(of: ["(amor)", "(agapē),", "agápe"], like: "ἀγάπη"), "agapē")
        XCTAssertNil(Pronunciation.first(of: ["amor", "TDNT", "s.fem."], like: "ἀγάπη"))
    }

    func test_ofTwoWords_theSecondStaysOnlyIfItIsTheLemmasToo() {
        XCTAssertEqual(Pronunciation.first(of: ["(Beit El),"], like: "בֵּית־אֵל"), "Beit El")
        XCTAssertEqual(Pronunciation.first(of: ["Gur Baal"], like: "גּוּר־בַּעַל"), "Gur Baal", "the first alone is too little of it")
        XCTAssertEqual(Pronunciation.first(of: ["Beit jaRam"], like: "בֵּית"), "Beit")
        XCTAssertEqual(Pronunciation.first(of: ["agapao tal"], like: "ἀγαπάω"), "agapao")
    }

    func test_withNothingToCompare_thereIsNone() {
        XCTAssertNil(Pronunciation.first(of: [], like: "ἀγάπη"))
        XCTAssertNil(Pronunciation.first(of: ["", "()", "—"], like: "ἀγάπη"))
        XCTAssertNil(Pronunciation.first(of: ["agápe"], like: ""))
        XCTAssertNil(Pronunciation.first(of: ["agápe"], like: "26"))
        XCTAssertNil(Pronunciation.first(of: [String(repeating: "agape ", count: 2_000)], like: "ἀγάπη"))
    }

    // MARK: In an entry

    /// What the entry ends up with: from its markup, else from its plain text.
    private func pronunciation(_ raw: String) -> String {
        let marked = LexiconArticle.parse(raw).pronunciation
        return marked.isEmpty ? StrongResolve.extractTranslitFromLexiconPlain(ESwordText.moduleFieldToPlain(raw)) ?? "" : marked
    }

    private func blue(_ tag: String, _ word: String) -> String { "<span style=\"color:#0000FF;\"><\(tag)>\(word)</\(tag)></span>" }
    private func bold(_ text: String) -> String { "<span style=\"font-weight:bold;\">\(text)</span>" }
    private func italic(_ text: String) -> String { "<span style=\"font-style:italic;\">\(text)</span>" }

    /// STRONGes has it in bold, in no colour of its own. (These gave «casi», «fig» and «Beit».)
    func test_STRONGes_theBoldWordAfterTheLemma() {
        XCTAssertEqual(pronunciation("&mdash; \(blue("heb", "אֲשֶׁר")) \(bold("asher")); pron. (de casi toda clase); \(italic("lo que sea"))"), "asher")
        XCTAssertEqual(pronunciation("<p>\(blue("grk", "λέγω"))</p>\(bold("légo")); verbo; prop. \(italic("&laquo;poner&raquo;")), i.e. (fig.) \(italic("contar"))"), "légo")
        XCTAssertEqual(pronunciation("&mdash; \(blue("heb", "בֵּית־אֵל")) \(bold("Beit El")); de dos palabras; \(italic("un lugar"))"), "Beit El")
        XCTAssertEqual(pronunciation("<p>\(blue("grk", "Νέα Πόλις"))</p>\(bold("Néa Pólis")); \(italic("un puerto"))"), "Néa Pólis")
    }

    /// A Spanish word of the same root, in italics, is the definition's.
    func test_theBoldWord_beforeTheItalicOneOfItsRoot() {
        XCTAssertEqual(pronunciation("<p>\(blue("grk", "φαρμακεία"))</p>\(bold("farmakeía")); \(italic("farmacia"))"), "farmakeía")
        let far = String(repeating: "palabras de la definición, ", count: 4)
        XCTAssertEqual(pronunciation("\(blue("grk", "φαρμακεία")). \(far)\(italic("farmacia"))"), "")
    }

    /// Swanson leaves some letters out of the italics, `(<i>br</i>ōsimos)`: 1 entry in 6 lost its end.
    func test_Swanson_aPronunciationInPieces() {
        XCTAssertEqual(pronunciation("\(blue("grk", "λύω")) (\(italic("ly"))ō): vb.; soltar"), "lyō")
        XCTAssertEqual(pronunciation("\(blue("heb", "גִּבֹּר")) (\(italic("gib"))\(italic("∙"))bōr): s.masc."), "gib∙bōr")
        XCTAssertEqual(pronunciation("\(blue("heb", "רֹאשׁ")) (\(italic("rō"))(ʾ)š): s.masc."), "rōʾš")
        XCTAssertEqual(pronunciation("\(bold("DIB 1 "))\(blue("grk", "βρώσιμος")) (\(italic("br"))ōsimos), \(blue("grk", "ον")) (\(italic("on"))): adj.; que se come"), "brōsimos")
    }

    /// Tuggy and Chávez give none: the forms follow, or the meaning.
    func test_anEntryThatGivesNone_showsNone() {
        XCTAssertEqual(pronunciation("\(blue("grk", "χρίω")). (fut. \(blue("grk", "χρίσω")); 1 aor. \(blue("grk", "ἔχρισα"))). \(italic("Untar"))."), "")
        XCTAssertEqual(pronunciation("\(blue("heb", "לֵב")) Corazón, centro (Eze 4:18)."), "")
    }

    // MARK: In plain text

    func test_plain_shortWordsThatAreAlsoSpanish() {
        XCTAssertEqual(StrongResolve.extractTranslitFromLexiconPlain("לֹא lo; adverbio: no"), "lo")
        XCTAssertEqual(StrongResolve.extractTranslitFromLexiconPlain("אֶל el; hacia"), "el")
    }

    func test_plain_twoWords() {
        XCTAssertEqual(StrongResolve.extractTranslitFromLexiconPlain("אֶבֶן־עֵזֶר Eben Ézer; un lugar"), "Eben Ézer")
        XCTAssertEqual(StrongResolve.extractTranslitFromLexiconPlain("קָוֶה o qavé; cuerda"), "qavé", "«o» is Spanish")
    }

    func test_plain_theWordBesideIt_beforeOneInBrackets() {
        XCTAssertEqual(StrongResolve.extractTranslitFromLexiconPlain("πανοπλία panoplia; armadura (en inglés, panoply)"), "panoplia")
        XCTAssertEqual(StrongResolve.extractTranslitFromLexiconPlain("πανοπλία panoplia; armadura (panoply)"), "panoplia")
    }

    func test_plain_theBookOfAReference_isNot() {
        XCTAssertNil(StrongResolve.extractTranslitFromLexiconPlain("πῦρ fuego (Pro 25:22)"))
        XCTAssertNil(StrongResolve.extractTranslitFromLexiconPlain("עוּץ consejo (1 Ch 1:17)"))
    }

    func test_plain_beforeTheLemma() {
        XCTAssertEqual(StrongResolve.extractTranslitFromLexiconPlain("abares ( ἀβαρής , G4 ), sin peso"), "abares")
        XCTAssertNil(StrongResolve.extractTranslitFromLexiconPlain("ligero ( ἀβαρής , G4 ), sin peso"))
    }

    /// A Greek entry can quote the Hebrew; and accents written apart are the word's too.
    func test_plain_theOriginalWord_isTheFirstOne_andWhole() {
        XCTAssertEqual(StrongResolve.extractOriginalHeadwordFromLexiconPlain("βότρυς racimo; en hebreo עֵנָב"), "βότρυς")
        let apart = "βρώσιμος".decomposedStringWithCanonicalMapping
        XCTAssertEqual(StrongResolve.extractOriginalHeadwordFromLexiconPlain("\(apart) (brosimos), que se come"), apart)
    }

    /// Abbott-Smith and Liddell-Scott print a compound in its parts.
    func testAHeadwordPrintedInPartsIsShownWhole() {
        XCTAssertEqual(StrongResolve.extractOriginalHeadwordFromLexiconPlain("** ἀνα - λύω [in LXX ]"), "ἀνα-λύω")
        XCTAssertEqual(StrongResolve.extractOriginalHeadwordFromLexiconPlain("δεσμο-φύλαξ, ακος"), "δεσμο-φύλαξ")
        XCTAssertEqual(StrongResolve.extractOriginalHeadwordFromLexiconPlain("ἀγαθός - ή bueno"), "ἀγαθός", "a word and its other ending")
        XCTAssertEqual(StrongResolve.extractOriginalHeadwordFromLexiconPlain("λόγος , - ου palabra"), "λόγος")
        XCTAssertEqual(StrongResolve.extractOriginalHeadwordFromLexiconPlain("דָּבָר - palabra"), "דָּבָר")
    }
}
