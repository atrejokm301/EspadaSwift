import GRDB
import XCTest
@testable import Espada

/// Every sample here is a verbatim excerpt from the module library on disk
/// (`~/Downloads/for mac espada`), taken during a full audit of all 130 modules.
final class ModuleTextRepairTests: XCTestCase {

    override func tearDown() {
        ModuleTextRepair.repairsCodepageWedges = true   // restore the shipping default
        super.tearDown()
    }

    // MARK: - Private-use glyphs

    /// `01Reina1569.bbli` / `R1569-D…bbli` — U+E003 is a `ct` ligature from the
    /// publisher's font. Untreated it renders as an empty box on iOS.
    func testCtLigatureIsExpanded() {
        XCTAssertEqual(
            ModuleTextRepair.expandPrivateUseCharacters("y \u{E003}ansan\u{E003}ificólo"),
            "y ctansanctificólo"
        )
        XCTAssertEqual(
            ModuleTextRepair.expandPrivateUseCharacters("perfe\u{E003}o"),
            "perfecto"
        )
        XCTAssertEqual(
            ModuleTextRepair.expandPrivateUseCharacters("Ie\u{E003}an"),
            "Iectan"
        )
    }

    /// `01ReinaValera1602.bbli` — U+E000 abbreviates *que*, so it needs a word boundary
    /// after it. `por\u{E000}es` is "porque es", never "porquees".
    func testQueAbbreviationGetsAWordBoundary() {
        XCTAssertEqual(
            ModuleTextRepair.expandPrivateUseCharacters("por\u{E000}es precio de ſangre"),
            "porque es precio de ſangre"
        )
        XCTAssertEqual(
            ModuleTextRepair.expandPrivateUseCharacters("para\u{E000}llevaße"),
            "paraque llevaße"
        )
        XCTAssertEqual(
            ModuleTextRepair.expandPrivateUseCharacters("\u{E000}nada aprovechava"),
            "que nada aprovechava"
        )
        // No spurious space when punctuation or whitespace already follows
        XCTAssertEqual(ModuleTextRepair.expandPrivateUseCharacters("\u{E000} ſe"), "que ſe")
    }

    /// Broken Chávez / Keil-Delitzsch — U+F895 is `ü` (`ling\u{F895}ística`).
    func testDiaeresisGlyphIsExpanded() {
        XCTAssertEqual(
            ModuleTextRepair.expandPrivateUseCharacters("ling\u{F895}ística"),
            "lingüística"
        )
    }

    /// An unmapped private-use glyph has no known text — showing tofu is worse than
    /// showing nothing.
    func testUnmappedPrivateUseIsDropped() {
        XCTAssertEqual(ModuleTextRepair.expandPrivateUseCharacters("a\u{E123}b"), "ab")
    }

    // MARK: - Mojibake

    /// `Biblia Latinoamerica 1995.cmti` — UTF-8 read as Latin-1.
    func testMojibakeIsRepaired() {
        XCTAssertEqual(ModuleTextRepair.repairMojibake("*1CrÃ³n 2:16"), "*1Crón 2:16")
        XCTAssertEqual(ModuleTextRepair.repairMojibake("Â¡Oh!"), "¡Oh!")
        XCTAssertEqual(ModuleTextRepair.repairMojibake("EspaÃ±a niÃ±o"), "España niño")
    }

    /// Three-character punctuation forms need the CP1252 round-trip: `â€™` is `E2 80 99`,
    /// but `€` is U+20AC — treating the characters as Latin-1 values would miss it.
    func testSmartPunctuationMojibakeIsRepaired() {
        XCTAssertEqual(ModuleTextRepair.repairMojibake("donâ€™t"), "don’t")
        XCTAssertEqual(ModuleTextRepair.repairMojibake("â€œcitaâ€\u{009D}"), "“cita”")
        XCTAssertEqual(ModuleTextRepair.repairMojibake("aÃ±o â€“ 1569"), "año – 1569")
    }

    /// Words that legitimately contain these letters must survive.
    func testWordsContainingLeadCharactersAreNotDamaged() {
        for text in ["Â", "â", "Ã", "cabaña Â solo", "âme", "Ãkerman"] {
            XCTAssertEqual(ModuleTextRepair.repairMojibake(text), text, text)
        }
    }

    /// Damaged rows mix good and bad text — the good half must survive untouched.
    func testMojibakeRepairKeepsCorrectTextInTheSameRow() {
        let raw = "[.] Este capítulo se repite en *1CrÃ³n 18:1"
        XCTAssertEqual(
            ModuleTextRepair.repairMojibake(raw),
            "[.] Este capítulo se repite en *1Crón 18:1"
        )
    }

    func testCleanSpanishIsNotAltered() {
        let clean = "Deléitate asimismo en Jehová; también en el corazón, ¿no conozco? niño"
        XCTAssertEqual(ModuleTextRepair.repairMojibake(clean), clean)
        XCTAssertEqual(ModuleTextRepair.sanitize(clean), clean)
    }

    // MARK: - Dead characters

    func testC1ControlsAndReplacementCharsAreDropped() {
        XCTAssertEqual(
            ModuleTextRepair.dropUnusableCharacters("texto de B \u{0081} en la mayoría"),
            "texto de B  en la mayoría"
        )
        XCTAssertEqual(ModuleTextRepair.dropUnusableCharacters("a\u{FFFD}b"), "ab")
    }

    // MARK: - Codepage wedges (opt-in)

    func testWedgeRepairIsOnByDefaultAndReachesTheFullPipeline() {
        XCTAssertTrue(ModuleTextRepair.repairsCodepageWedges)
        XCTAssertEqual(ModuleTextRepair.sanitize("se utiliza tambiιn en espaρol"),
                       "se utiliza también en español")
        XCTAssertEqual(ESwordText.moduleFieldToPlain("<p>alfabeto en espaρol</p>"),
                       "alfabeto en español")
    }

    func testWedgeRepairCanBeTurnedOff() {
        ModuleTextRepair.repairsCodepageWedges = false
        XCTAssertEqual(ModuleTextRepair.sanitize("tambiιn"), "tambiιn")
    }

    /// Greek CP1253 wedges — real Swanson / Tuggy / Pikaza / Keil text.
    func testGreekCodepageWedgesAreRepaired() {
        ModuleTextRepair.repairsCodepageWedges = true
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("tambiιn"), "también")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("espaρol"), "español")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("tνtulo"), "título")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("Mσdulo"), "Módulo")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("estα"), "está")
        // Keil-Delitzsch's German: the one letter kept beyond the Mac's table.
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("Sφhne"), "Söhne")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("Sprichwφrter"), "Sprichwörter")
        // Swanson G25's stored pronunciation. Romanised Greek spells omega as a macron o
        // (2026-11-18, as on the Mac; it used to come out as the byte's own «ô»).
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("(agapaτ):"), "(agapaō):")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("PRΣLOGO de IΤANNOU, kτmē"), "PRÓLOGO de IŌANNOU, kōmē")
    }

    // MARK: - The Mac's rule (ported 2026-11-18, `codepage_tests.rs`)

    func testDamagedAccentsComeBackInEveryPosition() {
        let cases = [
            ("también la posiciσn", "también la posición"),
            ("tambiιn está", "también está"),
            ("Seסor, Aplicaciףn", "Señor, Aplicación"),
            ("Este mσdulo no estα asociado", "Este módulo no está asociado"),
            ("ortografםa espaρola", "ortografía española"),
            ("los יxitos y los νdolos", "los éxitos y los ídolos"),
        ]
        for (damaged, repaired) in cases {
            XCTAssertEqual(ESwordText.moduleFieldToPlain(damaged), repaired)
        }
    }

    func testOpeningQuestionAndExclamationMarksComeBack() {
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("ιl dijo: ΏQuι es el ϊltimo?"), "él dijo: ¿Qué es el último?")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("\u{0385}Dios con nosotros"), "¡Dios con nosotros")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("\"ΏDσnde pasarαs"), "\"¿Dónde pasarás")
    }

    /// The capitals are stored as Hebrew points, which fuse into the previous character:
    /// only a scalar scan sees them.
    func testCapitalsStoredAsHebrewPointsComeBack() {
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges(" \u{05B1}ngel de Yahv\u{05D9}"), " Ángel de Yahvé")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("a \u{05B1}talo"), "a Átalo")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("\u{05C3}yeme, hijo m\u{05DD}o"), "Óyeme, hijo mío")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("M\u{05B9}XICO"), "MÉXICO")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("\u{05BD}dolo y \u{05C1}u"), "Ídolo y Ñu")
        // How Biblia Comentada really stores them: as numeric entities.
        XCTAssertEqual(ESwordText.moduleFieldToPlain("&#1457;ngel de Yahv&#1497;"), "Ángel de Yahvé")
        XCTAssertEqual(ESwordText.moduleFieldToPlain("&#x05B9;xo_15:2; N&#x05EA;m_23:22"), "Éxo 15:2; Núm 23:22")
        XCTAssertEqual(ESwordText.moduleFieldToPlain("tambi&#953;n"), "también")
    }

    func testRealGreekAndHebrewStayAsTheyAre() {
        for text in [
            "ἀγάπη agápe", "λόγος", "ὁ θεός", "אָב padre", "בְּרֵאשִׁית", "πνεῦμα (pneuma)",
            "la letra ν", "α y ω", "δe 600", "parΧ",
        ] {
            XCTAssertEqual(ModuleTextRepair.repairCodepageWedges(text), text)
        }
    }

    /// Letters the old iOS table rewrote and the Mac's never did: on real Biblia Comentada
    /// text they only damaged words typed with a Greek look-alike.
    func testLettersOutsideTheTableStay() {
        for text in ["preeminente de Cristο", "Amοs", "(vouς, cf. 7:23", "Introducciןn", "en Βetfage", "12 Ζain"] {
            XCTAssertEqual(ModuleTextRepair.repairCodepageWedges(text), text)
        }
    }

    func testALookalikeStaysWhenTheTextHasItsLatinWord() {
        let vida = "la fuente de una νida colmada; la vida eterna"
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges(vida), vida)
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("los νdolos"), "los ídolos")
        // The vocabulary is the text as stored, compared in lower case.
        let nahum = "Νahum el profeta; el libro de nahum"
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges(nahum), nahum)
        // A letter with Latin before it is inside a word: never a look-alike.
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("paνs; pavs"), "país; pavs")
    }

    func testBibleTextKeepsItsLetters() {
        // OGNTe+ writes the Latin «I» of its transliterations as a Greek capital iota.
        XCTAssertEqual(ESwordText.toPlain(ESwordText.cleanToMarkers("<TF>Ιisu</Tf> <TF>Ιsaak</Tf>")), "Ιisu Ιsaak")
        XCTAssertEqual(ESwordText.bibleFieldToPlain("tambiιn"), "tambiιn")
        XCTAssertEqual(
            VerseTokenizer.tokenize(rawScripture: "<TF>Ιisu</Tf> Christu", verse: 1).filter(\.isTappableWord).map(\.text),
            ["Ιisu", "Christu"]
        )
        XCTAssertEqual(ESwordText.readingRuns(from: "<TF>Ιisu</Tf>").map(\.text), ["Ιisu"])
        // The study cleaner still repairs the same text.
        XCTAssertEqual(ESwordText.moduleFieldToPlain("Ιsaak"), "Ésaak")
    }

    /// The exemption is only for the codepage step.
    func testBibleTextStillGetsTheOtherRepairs() {
        let reina = ESwordText.toPlain(ESwordText.cleanToMarkers("<p>y &#xE003;ansan&#xE003;ific&oacute;lo</p>"))
        XCTAssertTrue(reina.contains("sanctificólo"), reina)
        XCTAssertEqual(ESwordText.bibleFieldToPlain("JosuÃ© dijo al pueblo"), "Josué dijo al pueblo")
        XCTAssertEqual(ModuleTextRepair.sanitize("tambiιn\u{0081}", codepage: false), "tambiιn")
        XCTAssertFalse(ModuleTextRepair.needsRepair("tambiιn", codepage: false))
        XCTAssertTrue(ModuleTextRepair.needsRepair("tambiιn"))
    }

    func testCleanTextIsReturnedAsIs() {
        let clean = String(repeating: "Porque de tal manera amó Dios al mundo. ", count: 2_000)
        XCTAssertFalse(ModuleTextRepair.needsRepair(clean))
        XCTAssertEqual(ModuleTextRepair.sanitize(clean), clean)
        let greek = "El término ἀγάπη (agápē) y λόγος aparecen juntos."
        XCTAssertEqual(ModuleTextRepair.sanitize(greek), greek)
    }

    /// Pronunciation, glosses and section titles come from `<span>` text, which used to skip
    /// the repair that the article body got.
    func testLexiconSpanTextIsRepaired() {
        let raw = """
        <p><span style="color:#0099CC;">κώμη</span> <span style="color:#000080;font-weight:bold;">kτmē</span></p>\
        <p>aldea: <span style="color:#CC3333;">aldea, tambiιn poblado</span></p>
        """
        let article = LexiconArticle.parse(raw)
        XCTAssertEqual(article.lemma, "κώμη", "a genuine lemma is never rewritten")
        XCTAssertEqual(article.pronunciation, "kōmē")
        XCTAssertEqual(article.glosses, ["aldea", "también poblado"])
    }

    /// Hebrew CP1255 wedges — real broken-Chávez text.
    func testHebrewCodepageWedgesAreRepaired() {
        ModuleTextRepair.repairsCodepageWedges = true
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("informaciףn"), "información")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("pבgina"), "página")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("enseסanza"), "enseñanza")
        XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("fonיtica"), "fonética")
    }

    /// The whole point of the adjacency rule: genuine lemmas must be untouchable.
    func testGenuineHebrewAndGreekAreNeverRewritten() {
        ModuleTextRepair.repairsCodepageWedges = true
        for lemma in ["ἀγάπη", "לֵב", "אֱלֹהִים", "ἠγάπησεν", "θεός", "χαίρετε"] {
            XCTAssertEqual(ModuleTextRepair.repairCodepageWedges(lemma), lemma)
            XCTAssertEqual(ModuleTextRepair.repairCodepageWedges("El término \(lemma) aquí"), "El término \(lemma) aquí")
        }
        // A single Greek letter used as a heading is separated by spaces, not wedged.
        XCTAssertEqual(
            ModuleTextRepair.repairCodepageWedges("Swanson 1 α (a): alfabeto"),
            "Swanson 1 α (a): alfabeto"
        )
    }

    /// Harrison's phonetic schwa and other legitimate scripts are outside the tables.
    func testLegitimateNonLatinScriptsAreLeftAlone() {
        ModuleTextRepair.repairsCodepageWedges = true
        for text in ["bәliyyaʿal", "ܐ acróstico", "( م + ه + م = 4 )"] {
            XCTAssertEqual(ModuleTextRepair.repairCodepageWedges(text), text)
            XCTAssertEqual(ModuleTextRepair.sanitize(text), text)
        }
    }

    // MARK: - Pipeline integration

    /// Reina 1569 stores the ligature as the entity `&#xE003;`, so repair has to run
    /// after entity decoding, not before.
    func testEntityEncodedPrivateUseIsRepairedThroughTheFullPipeline() {
        let raw = "<p>y &#xE003;ansan&#xE003;ific&oacute;lo, por que enel repo&#x017F;&oacute;</p>"
        let plain = ESwordText.moduleFieldToPlain(raw)
        XCTAssertFalse(plain.unicodeScalars.contains { $0.value >= 0xE000 && $0.value <= 0xF8FF }, plain)
        XCTAssertTrue(plain.contains("sanctificólo"), plain)
    }

    // MARK: - Holam printed as yod

    /// An entry built like those of the Spanish Strong, with a meaning of our own.
    private func entry(_ headword: String, _ sound: String) -> String {
        #"<p><span style="color:#800080;">\#(headword)</span></p><p><span style="color:#000080;font-weight:bold;">\#(sound)</span></p><p>una palabra.</p>"#
    }

    func testAHolamPrintedAsYodComesBack() {
        for (printed, sound, word) in [
            ("יוים", "yom", "יוֹם"), ("קויל", "col", "קוֹל"), ("כּיל", "kol", "כֹּל"), ("אֲדינָי", "Adonai", "אֲדֹנָי"),
            ("יְהויָה", "Yejov&aacute;", "יְהוָֹה"), ("יְהויָה שָׁלוים", "Yejov&aacute; Shal&oacute;m", "יְהוָֹה שָׁלוֹם"), // and one of a vav with a vowel of its own
        ] {
            XCTAssertEqual(ModuleTextRepair.restoreHolams(in: entry(printed, sound)), entry(word, sound))
        }
        let stored = "יוים".unicodeScalars.map { String(format: "&#x%04X;", $0.value) }.joined()
        XCTAssertEqual(ModuleTextRepair.restoreHolams(in: entry(stored, "yom")), entry("יוֹם", "yom"), "as the module writes it")
    }

    /// Its headword and the words in its text, in an entry of any length, and the original beside
    /// the Reina-Valera's words.
    func testWhatADictionaryGivesHasThemBack() throws {
        let other = #"<p>o <heb><b>קיל</b></heb> <span style="color:#000080;">col</span>; de una raíz: palabra, día.</p>"#
        let short = entry("יוים", "yom") + other
        let long = short + String(repeating: "<p>Una palabra detrás de otra, y ninguna en hebreo.</p>", count: 900) + other
        XCTAssertTrue(EntryCut.isLong(long))
        let path = FileManager.default.temporaryDirectory.appending(path: "Holam \(UUID().uuidString).lexi").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        try DatabaseQueue(path: path).write { d in
            try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            try d.execute(sql: "INSERT INTO Lexicon VALUES ('H1', ?), ('H2', ?)", arguments: [short, long])
        }
        let dictionary = try ModuleDatabase(path: path)
        for code in ["H1", "H2"] {
            let found = try XCTUnwrap(dictionary.lexiconLookup(strong: code), code)
            XCTAssertEqual(found.originalScript, "יוֹם", code)
            XCTAssertEqual(found.pronunciation, "yom", code)
            XCTAssertTrue(found.plain.contains("קֹל"), code)
            XCTAssertFalse(found.plain.contains("קיל"), code)
            XCTAssertEqual(found.long == nil, code == "H1")
        }
        let cuts = EntryCut.pieces(of: ModuleTextRepair.restoreHolams(in: long))
        XCTAssertEqual(cuts.map(\.raw).joined().components(separatedBy: "קֹל").count, 3, "at both ends of a long one")
        XCTAssertEqual(try dictionary.strongRenderings(code: "H1")?.original, "יוֹם")
    }

    func testAYodThatIsALetterStays() {
        for (word, sound) in [("בַּיִת", "báyit"), ("שִׁיר", "shir"), ("עָלָיו", "alav o"), ("אֱהי", "eji"), ("גוי", "goy"), ("יוֹם", "yom")] {
            XCTAssertEqual(ModuleTextRepair.restoreHolams(in: entry(word, sound)), entry(word, sound), sound)
        }
        XCTAssertEqual(ModuleTextRepair.restoreHolams(headword: "גּויי", pronunciation: "goi"), "גּוֹי", "one of each")
    }

    /// «strong-es» prints a shin and its dot as one character, U+FB2A.
    func testAShinInOneCharacterIsALetterToo() {
        for (printed, sound, word) in [("קָדוי\u{FB2A}", "cadósh", "קָדוֹ\u{FB2A}"), ("עינֶ\u{FB2A}", "ónesh", "עֹנֶ\u{FB2A}"), ("\u{FB2A}ימֵר", "shomér", "\u{FB2A}ֹמֵר")] {
            XCTAssertEqual(ModuleTextRepair.restoreHolams(in: entry(printed, sound)), entry(word, sound), sound)
        }
        XCTAssertEqual(ModuleTextRepair.restoreHolams(in: entry("&#xFB2A;&#x05B4;&#x05DE;&#x05B0;&#xFB2A;&#x05D5;&#x05D9;&#x05DF;", "Shimsh&oacute;n")),
                       entry("\u{FB2A}ִמְ\u{FB2A}וֹן", "Shimsh&oacute;n"), "as the module writes it")
    }

    /// One pronunciation for both words, whose «i» belongs to the first.
    func testANameOfSeveralWordsIsReadAsAWhole() {
        func name(_ first: String, _ second: String) -> String {
            #"<p><heb><b>\#(first)</b> <b>\#(second)</b></heb></p><p><span style="color:#000080;">Shimrón Merón</span></p>"#
        }
        XCTAssertEqual(ModuleTextRepair.restoreHolams(in: name("שִׁמְרוין", "מְראוין")), name("שִׁמְרוֹן", "מְראוֹן"))
    }

    func testAWordInsideTheTextToo() {
        func text(_ other: String) -> String {
            entry("קוֹל", "col") + #"<p>o <heb><b>\#(other)</b></heb> <span style="color:#000080;">col</span>; de una raíz que no se usa</p>"#
        }
        XCTAssertEqual(ModuleTextRepair.restoreHolams(in: text("קיל")), text("קֹל"))
    }

    /// Vine says the word first: «roeh ( רֹעֵה , H7462 )».
    func testThePronunciationMayStandBeforeTheWord() {
        func vine(_ words: (sound: String, word: String)...) -> String {
            "<p>" + words.map {
                #"<span style="color:#000080;font-weight:bold;">\#($0.sound)</span> (<span style="color:#800080;">\#($0.word)</span>, <span style="color:#808000;">H1</span>)"#
            }.joined(separator: ", o ") + ", una palabra.</p>"
        }
        for (printed, sound, word) in [("ריעֵה", "ro&rsquo;eh", "רֹעֵה"), ("אֶבְיוין", "&rsquo;eby&ocirc;n", "אֶבְיוֹן"), ("אֵל עוילָם", "&rsquo;el &rsquo;&ocirc;lam", "אֵל עוֹלָם")] {
            XCTAssertEqual(ModuleTextRepair.restoreHolams(in: vine((sound, printed))), vine((sound, word)), sound)
        }
        XCTAssertEqual(ModuleTextRepair.restoreHolams(in: vine(("ad&ocirc;n", "אָדוין"), ("&rsquo;adonay", "אֲדינַי"))), vine(("ad&ocirc;n", "אָדוֹן"), ("&rsquo;adonay", "אֲדֹנַי")), "each its own")
        let letters = vine(("bayit", "בַּיִת"), ("&rsquo;eli", "אלי"), ("shir", "שִׁיר"))
        XCTAssertEqual(ModuleTextRepair.restoreHolams(in: letters), letters, "a yod that is a letter")
    }

    /// A long quotation has no pronunciation behind it: looked through once, not from each of its letters.
    func testAsMuchHebrewAsAnEntryMayHave() {
        let tags = String(repeating: "<b></b>", count: 41)
        XCTAssertEqual(ModuleTextRepair.restoreHolams(in: entry("קויל" + tags, "col")), entry("קוֹל" + tags, "col"), "the longest headword has 83 parts")
        let quotation = "<p>" + String(repeating: "קויל ", count: 1_500) + "</p>", start = Date()
        XCTAssertEqual(ModuleTextRepair.restoreHolams(in: quotation), quotation)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
    }

    /// The interlinear prints a Greek capital from Π on as the next letter; how the word is read tells.
    func testAGreekCapitalOneLetterTooFar() {
        let words = [
            ("Ραῦλος1", " Paulos ", "Παῦλος1"), ("Ψριστοῦ4 Ἰησοῦ3", " › Christou Iêsou ", "Χριστοῦ4 Ἰησοῦ3"), ("ὁ1 Τίμων2", "ho Simôn", "ὁ1 Σίμων2"),
            ("Υί1", "Ti", "Τί1"), ("Χίλιππος", "Philippos", "Φίλιππος"), ("Φἱός", "huios", "Υἱός"), ("Ωυχή", "psychê", "Ψυχή"), ("Σαββουνί", "Rabbouni", "Ραββουνί"),
        ]
        for (printed, sound, meant) in words { XCTAssertEqual(ModuleTextRepair.restoreGreekCapitals(printed, sounds: sound), meant) }
        let right = [
            ("Παῦλος", "Paulos"), ("Σίμων", "Simôn"), ("Τίτος", "Titos"), ("Χριστός", "Christos"), ("Φίλιππος", "Philippos"), ("Ψυχή", "psychê"), ("Ῥωμαῖοι", "Rhômaioi"),
            ("Θεὸς", "Theos"), ("Ὑμεῖς", "Hymeis"), ("ἸΗΣΟΥΝ", "Iêsoun"), ("Ραῦλος", ""), ("Ραῦλος Τίμων", "Paulos"), ("→", ""), ("", "Paulos"),
        ]
        for (word, sound) in right { XCTAssertEqual(ModuleTextRepair.restoreGreekCapitals(word, sounds: sound), word) }

        let tokens = StrongResolve.parseInterlinearTokens("‹ <grk>Ψριστοῦ4 Ἰησοῦ3</grk> › Christou Iêsou <num>G5547</num> <num>G2424</num> NGSM NGSM <blu>Jesucristo,</blu>")
        XCTAssertEqual(tokens.map(\.greek), ["Χριστοῦ Ἰησοῦ"], "and so it is on the card")
    }

    /// The interlinear stores some accented letters as Hebrew ones, each in a tag of its own: «Jehovב».
    func testAnAccentInAHebrewFont() throws {
        let verses = [
            ("<heb><blu>Jehov</blu><blu>ב</blu></heb> <heb>אֱלֹהֵי29</heb>", "<heb><blu>Jehová</blu></heb> <heb>אֱלֹהֵי29</heb>"),
            ("<blu>ni</blu><blu>ס</blu><blu>o;</blu> <blu>י</blu><blu>l</blu>", "<blu>niño;</blu> <blu>él</blu>"),
            ("<blu>pa</blu><blu>ם</blu><blu>s</blu> <blu>levant</blu><blu>ף</blu> <blu>t</blu><blu>ת</blu>", "<blu>país</blu> <blu>levantó</blu> <blu>tú</blu>"),
        ]
        for (stored, meant) in verses { XCTAssertEqual(ModuleTextRepair.restoreBlueAccents(in: stored), meant) }
        for verse in ["<heb>ב</heb>1 <blu>en</blu>", "<blu>ב</blu> <heb>ב</heb>", "<blu>a</blu><blu>א</blu>", "Jehovב", ""] {
            XCTAssertEqual(ModuleTextRepair.restoreBlueAccents(in: verse), verse)
        }

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).bbli")
        defer { try? FileManager.default.removeItem(at: file) }
        try DatabaseQueue(path: file.path).write { db in
            try db.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            try db.execute(sql: "INSERT INTO Bible VALUES (14, 14, 4, ?)", arguments: [verses[0].0])
        }
        let module = try ModuleDatabase(path: file.path)
        XCTAssertEqual(try module.loadVerse(book: 14, chapter: 14, verse: 4), verses[0].1, "read for a tap")
        XCTAssertEqual(try module.loadChapter(book: 14, chapter: 14).map(\.scripture), [verses[0].1], "read for the page")
    }

    func testAHebrewWordWithoutItsPronunciationStaysAsItIs() {
        for text in ["<p>יוים</p><p>yom</p>", "יוים", entry("יוים", "día"), entry("λόγος", "logos"), ""] {
            XCTAssertEqual(ModuleTextRepair.restoreHolams(in: text), text)
        }
    }
}
