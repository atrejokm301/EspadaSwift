import XCTest
@testable import Espada

/// What the reader draws of a verse (`ESwordText.readingRuns`): its words, red where the module
/// marks them so, and apart from them the marks set among them (footnote letters, Strong
/// numbers). Markup as the Spanish modules store it, with placeholder words.
final class ReaderRunsTests: XCTestCase {
    private func runs(_ raw: String, rtf: Bool = false, codes: Bool = false) -> [BibleTextRun] {
        ESwordText.readingRuns(from: raw, rtfCell: rtf, codes: codes)
    }

    private func words(_ runs: [BibleTextRun]) -> String {
        runs.filter { $0.kind == .text }.map(\.text).joined()
    }

    // MARK: Tagged Bibles

    func test_tagged_reading_hasNoCodes_andNoGapsWhereTheyStood() {
        // «Palabra , pues» is what taking the numbers out used to leave.
        let read = runs("Palabra <num>G3568</num>, pues <num>G686</num> la luz <num>G5457</num>.")
        XCTAssertEqual(read, [BibleTextRun(text: "Palabra, pues la luz.", isWordsOfChrist: false)])
    }

    func test_tagged_studying_showsEachNumberTiedToItsWord() {
        let read = runs("Palabra <num>G3568</num>, pues <num>G686</num> la luz <num>G5457</num>.", codes: true)
        XCTAssertEqual(read.map(\.text).joined(), "Palabra\u{00A0}G3568, pues\u{00A0}G686 la luz\u{00A0}G5457.")
        XCTAssertEqual(read.filter { $0.kind == .strong }.map(\.text), ["G3568", "G686", "G5457"])
        XCTAssertEqual(words(read).replacingOccurrences(of: "\u{00A0}", with: ""), "Palabra, pues la luz.")
    }

    func test_tagged_grammarCodes_areNeverText() {
        // RVR1960+ prints «NNSN» beside its Strong numbers: grammar, not Scripture.
        let raw = "La luz <num>G5457</num><tvm>NNSN</tvm> brilla <num>G5316</num><tvm>VPAI3S</tvm>."
        XCTAssertEqual(words(runs(raw)), "La luz brilla.")
        XCTAssertFalse(runs(raw, codes: true).map(\.text).joined().contains("NNSN"))
        XCTAssertFalse(runs(raw, codes: true).map(\.text).joined().contains("VPAI3S"))
    }

    func test_tagged_isReadAloudWithoutItsNumbers() {
        // VoiceOver said «Palabra G tres mil quinientos…» after each word while studying.
        let raw = "Palabra <num>G3568</num>, pues<sup>a</sup> la luz <num>G5457</num>."
        XCTAssertEqual(ESwordText.spoken(runs(raw, codes: true)), "Palabra, pues la luz.")
        XCTAssertEqual(ESwordText.spoken(runs(raw)), "Palabra, pues la luz.")
    }

    // MARK: No word of the verse is ever lost

    func test_wordAfterANumberAndItsColon_isKept() {
        // «Y dijo Dios <num>H430</num>: Sea la luz» was shown without «Sea»: the rule for an
        // interlinear's codes took the word for one. Every tagged Bible lost words so, «No» most.
        let raw = "Y dijo <tvm>VaW</tvm> <num>H559</num>: No <tvm>X</tvm> <num>H3808</num> camines <num>H3212</num>."
        XCTAssertEqual(words(runs(raw)), "Y dijo: No camines.")
        XCTAssertEqual(ESwordText.versePlain(raw), "Y dijo: No camines.")
        XCTAssertEqual(runs(raw, codes: true).map(\.text).joined(), "Y dijo\u{00A0}H559: No\u{00A0}H3808 camines\u{00A0}H3212.")
        XCTAssertTrue(VerseTokenizer.tokenize(rawScripture: raw, verse: 1).contains { $0.isTappableWord && $0.text == "No" })
        // A question, whose colon went too, and numbers raised in a tag of their own.
        XCTAssertEqual(words(runs("Les dijo <num>G3004</num>: ¿Qué <num>G5101</num> buscan?")), "Les dijo: ¿Qué buscan?")
        XCTAssertEqual(words(runs("Y dijo <sup><num>H559</num></sup>: Luz <sup><num>H216</num></sup>; y paz.")), "Y dijo: Luz; y paz.")
        // A commentary writes them the same way.
        XCTAssertEqual(ESwordText.moduleFieldToPlain("La voz <num>G26</num>: Amor sin fin."), "La voz G26: Amor sin fin.")
    }

    func test_numbersAgainstTheirWords_loseNoWord() {
        // The SRV sets the number against its word, and the stop before it: «Dios:<num>H430</num>».
        // All it had left of Génesis 1:1 was «EN el los y la tierra.H776».
        let raw = "EN el principio<num>H7225</num> dijo<num>H559</num> Dios:<num>H430</num> Sea<num>H1961</num> la luz.<num>H216</num>"
        XCTAssertEqual(ESwordText.versePlain(raw), "EN el principio dijo Dios: Sea la luz.")
        XCTAssertEqual(words(runs(raw)), "EN el principio dijo Dios: Sea la luz.")
        XCTAssertEqual(runs(raw, codes: true).filter { $0.kind == .strong }.map(\.text), ["H7225", "H559", "H430", "H1961", "H216"])
        // Several numbers in one tag, and a closing note in blue with numbers of its own.
        let note = "Bendijo<num>G1722 G2127</num> a todos<num>G3956, 846</num>. <blu>Fue escrita<num>G1125</num> de<num>G575</num> Roma.<num>G4516</num></blu>"
        XCTAssertEqual(ESwordText.versePlain(note), "Bendijo a todos. Fue escrita de Roma.")
        XCTAssertEqual(runs(note, codes: true).filter { $0.kind == .strong }.map(\.text), ["G1722", "G2127", "G3956", "G846", "G1125", "G575", "G4516"])
        XCTAssertEqual(
            VerseTokenizer.tokenize(rawScripture: note, verse: 1).filter(\.isTappableWord).map(\.text),
            ["Bendijo", "a", "todos", "Fue", "escrita", "de", "Roma"]
        )
    }

    func test_severalNumbersInOneTag_eachWithItsOwnLetter() {
        func codes(_ inside: String) -> [String] {
            runs("Luz <num>\(inside)</num> y paz.", codes: true).filter { $0.kind == .strong }.map(\.text)
        }
        XCTAssertEqual(codes("G1722 H2127"), ["G1722", "H2127"], "the second number took the letter of the first")
        XCTAssertEqual(codes("G101, 102, H103 104"), ["G101", "G102", "H103", "H104"])
        // A list with something else in it took seconds: every number tried in every way.
        for count in [20, 4_000] {
            let list = "Luz <num>" + (1...count).map { "G\($0)" }.joined(separator: ", ")
            for end in ["; 7</num> y paz.", " y paz."] {
                let start = Date()
                _ = ESwordText.cleanToMarkers(list + end)
                XCTAssertLessThan(Date().timeIntervalSince(start), 1, "\(count) numbers")
            }
        }
    }

    func test_codeAgainstTheColonOfANumber_isStillLeftOut() {
        // An interlinear's, with no space: `<num>H7225</num>:NCcSFC`.
        let raw = "<num>H7225</num>:NCcSFC <blu>principio</blu> <num>H216</num>:Pu <blu>luz</blu>"
        XCTAssertEqual(ESwordText.versePlain(raw), "principio luz")
        // The verse's own word, once the italics between them are gone.
        XCTAssertEqual(ESwordText.versePlain("<i>decía Juan <num>H2361</num></i>:Bendito <num>H1288</num> día"), "decía Juan:Bendito día")
    }

    func test_bibleWithoutNumbers_isNeverSearchedForCodes() {
        for verse in ["NO SEA QUE TU PIE TROPIECE", "frente a Pi Ajirot, junto al mar", "eran 1.100.000. Los otros", "la plata : para ellos", "«HIT y PUAL»"] {
            XCTAssertEqual(ESwordText.versePlain(verse), verse)
            XCTAssertEqual(ESwordText.versePlain("\(verse) <sup>a</sup>"), verse, "nor when it has a footnote")
        }
        XCTAssertEqual(words(runs("frente a Pi Ajirot<blu><sup>[a]</sup></blu>, al mar")), "frente a Pi Ajirot, al mar")
        // In a study they are left out as before, but a figure is no code.
        XCTAssertEqual(ESwordText.toPlain("un total de 1.100.000 hombres verb.qal.perf.p3.m.sg"), "un total de 1.100.000 hombres")
    }

    func test_twoCodesOnOneNumber_beforeItsGloss_areBothLeftOut() {
        // iRV 1960+, a number that covers two words of the original. Elsewhere, what follows the
        // first code may be the verse's own.
        XCTAssertEqual(ESwordText.versePlain("<num>H1870</num>:VqAa, VqAMPM2 <blu>camino</blu> <num>H216</num>:NCc <blu>luz</blu>"), "camino luz")
        XCTAssertEqual(ESwordText.versePlain("Dijo <num>H559</num>: Luz, Paz y <blu>camino</blu>"), "Dijo: Luz, Paz y camino")
    }

    func test_modulesOwnWhiteBrackets_keepTheirWords() {
        XCTAssertEqual(words(runs("Y decía: ⟦Palabra dudosa⟧<sup>a</sup> Y callaron.")), "Y decía: ⟦Palabra dudosa⟧ Y callaron.")
    }

    // MARK: No gap where a tag, a code or a filler stood

    func test_wordsInItalics_leaveNoGapBeforeAStop_andStayPartOfTheirWord() {
        XCTAssertEqual(ESwordText.versePlain("Tuvo un <i>hijo</i>; y <i>él</i>, <i>ella</i>."), "Tuvo un hijo; y él, ella.")
        XCTAssertEqual(ESwordText.versePlain("Debe pagar<i>la</i>, y concéda<i>se</i><i>le</i> luz."), "Debe pagarla, y concédasele luz.")
        XCTAssertEqual(ESwordText.versePlain("<b>P</b>obrecita la <i>luz</i>y la paz."), "Pobrecita la luz y la paz.")
        XCTAssertEqual(ESwordText.versePlain("No<i>lo</i> haré por Jehová<i>nos</i> dijo, no<i>lo</i> sé."), "No lo haré por Jehová nos dijo, no lo sé.")
    }

    func test_wordsSetAgainstOneAnotherByTheirTagsAlone_stayApart() {
        XCTAssertEqual(ESwordText.versePlain("Una <i>gran</i><b>luz</b> brilla."), "Una gran luz brilla.")
        XCTAssertEqual(ESwordText.versePlain("Vino sobre<i>la</i> luz, y desde<i>el</i> monte con<i>los</i> hijos."), "Vino sobre la luz, y desde el monte con los hijos.")
        XCTAssertEqual(ESwordText.versePlain("<b>Primero.</b>En la luz."), "Primero. En la luz.")
        XCTAssertEqual(ESwordText.versePlain("la<blu>luz <num>G5457</num></blu>del día"), "la luz del día")
        // A stop, a bracket or a quotation mark set against its word is not two words.
        XCTAssertEqual(ESwordText.versePlain("(<i>luz</i>), «<i>paz</i>»; <b>¿</b>Quién<b>?</b>"), "(luz), «paz»; ¿Quién?")
    }

    func test_fillersAndBrackets_leaveNothingBehind() {
        XCTAssertEqual(words(runs("¿ • <tvm>I</tvm> Has <num>H1</num> visto todo •, tu <num>H2</num> luz?")), "¿Has visto todo, tu luz?")
        XCTAssertEqual(words(runs("¿<num>H1</num> Has visto <tvm>C</tvm>: luz <num>H216</num> !")), "¿Has visto: luz!")
        // RV2017+ prints a second number in brackets: «Y dijo () la voz».
        let raw = "Y dijo <num>H559</num> (<num>H8799</num>) la voz <num>G</num>, y fue."
        XCTAssertEqual(words(runs(raw)), "Y dijo la voz, y fue.")
        XCTAssertEqual(runs(raw, codes: true).filter { $0.kind == .strong }.map(\.text), ["H559", "H8799"])
        XCTAssertFalse(runs(raw, codes: true).contains { $0.text.contains("(") })
    }

    // MARK: Footnotes

    func test_footnoteMarks_ofEveryKindModulesUse() {
        for mark in ["a", "ñ", "2a", "(12)", "[1a-1d]", "(4-5)", "(32.1)", "a, b", "*"] {
            XCTAssertEqual(runs("La luz<sup>\(mark)</sup> brilla.").first { $0.kind == .note }?.text, mark)
        }
        XCTAssertEqual(runs("La luz<sup>&#8224;</sup> brilla.").first { $0.kind == .note }?.text, "†")
        XCTAssertFalse(runs("La luz<sup>sobre todo</sup> brilla.").contains { $0.kind == .note }, "words raised are words")
    }

    func test_markInsideAColorOrALink_neverPrintsItsMarkup() {
        for raw in ["La <blu>luz<sup>a</sup></blu> y la paz.", "La luz (<ref>Pr 1:1<sup>a</sup></ref>) y la paz.", "La luz<blu><sup>a</sup> <sup>b</sup></blu> y la paz."] {
            let read = runs(raw)
            XCTAssertFalse(read.contains { $0.text.contains("NOTE") || $0.text.contains("⟦") || $0.text.contains("⟧") }, "\(raw): \(line(read))")
            XCTAssertEqual(read.first { $0.kind == .note }?.text, "a", raw)
        }
    }

    func test_colorHoldingAReferenceOrANumber_printsNoMarkup() {
        for (raw, page) in [
            ("Dijo<sup>a</sup> <blu>(<ref>Jn 1:1</ref>)</blu> luz", "Dijo (Jn 1:1) luz"),
            ("Dijo<sup>a</sup> <blu><sup>G5457</sup></blu> luz", "Dijo luz"),
            ("Dijo <blu>luz<sup>b</sup> y paz</blu>, hoy", "Dijo luz y paz, hoy"),
        ] {
            XCTAssertEqual(words(runs(raw)), page)
            XCTAssertEqual(ESwordText.versePlain(raw), page)
            let shown = VerseTokenizer.tokenize(rawScripture: raw, verse: 1).map(\.text).joined()
            XCTAssertFalse(shown.contains("⟦") || shown.contains("⟧") || shown.contains("REF"), shown)
        }
    }

    func test_markWithNoSpaceOnEitherSide_joinsNoWords() {
        let raw = "Él se<sup>f</sup>levantó y<tvm>C</tvm>la <num>H1</num> luz."
        XCTAssertEqual(ESwordText.versePlain(raw), "Él se levantó y la luz.")
        XCTAssertEqual(ESwordText.versePlain("Vio<sup> </sup>la luz<sup>a</sup>&nbsp;grande."), "Vio la luz grande.")
    }

    func test_redSaying_goesOnPastAMarkWithAColorOfItsOwn() {
        let raw = #"<span style="color:#B34D4D;">Yo soy<span style="color:#4D80B3;"><sup>a</sup></span> la luz del mundo.</span> Y calló."#
        let red = runs(raw).filter { $0.isWordsOfChrist && $0.kind == .text }.map(\.text).joined()
        XCTAssertEqual(red.trimmingCharacters(in: .whitespaces), "Yo soy la luz del mundo.")
    }

    func test_cellThatNeverClosesItsTags_isReadInNoTime() {
        for tag in ["<sup>", "<blu>", "<ref>", "<sup><blu>"] {
            let start = Date()
            _ = runs(String(repeating: "\(tag)a ", count: 4_000))
            XCTAssertLessThan(Date().timeIntervalSince(start), 2, tag)
        }
    }

    func test_footnoteLetter_isAMark_notAWordOfTheVerse() {
        // RVR 1995 set its letter at the size of the text: «mostró a la gente» for «mostró la
        // gente» with a note.
        let read = runs("Entonces mostró<sup>a</sup> la luz.")
        XCTAssertEqual(read.filter { $0.kind == .note }.map(\.text), ["a"])
        XCTAssertEqual(words(read), "Entonces mostró la luz.")
    }

    /// The runs as one line, each mark between brackets, to see what stands against what.
    private func line(_ runs: [BibleTextRun]) -> String {
        runs.map { $0.kind == .note ? "⟨\($0.text)⟩" : $0.text }.joined()
    }

    func test_footnoteLetter_standsWhereItsModuleSetsIt() {
        func blue(_ mark: String) -> String { #"<span style="color:#4D80B3; font-weight:700"><sup>\#(mark)</sup></span>"# }
        // RVR 1995, against the word before it, and against the colon after it.
        XCTAssertEqual(
            line(runs("Entonces mostró\(blue("a")) la luz\(blue("b")): «la paz».\(blue("c")) Y callaron.\(blue("d"))")),
            "Entonces mostró⟨a⟩ la luz⟨b⟩: «la paz».⟨c⟩ Y callaron.⟨d⟩"
        )
        // RVR 2009, against the word it is about.
        XCTAssertEqual(line(runs("En la \(blue("a"))luz y la \(blue("b"))paz.")), "En la ⟨a⟩luz y la ⟨b⟩paz.")
        // RVA 1989, between two spaces.
        XCTAssertEqual(line(runs("La luz <blu><b><sup>a</sup></b></blu> de la paz.")), "La luz ⟨a⟩ de la paz.")
        // In a tagged Bible, with a number between the word and its mark.
        XCTAssertEqual(line(runs("La luz <num>G5457</num><sup>a</sup>, y la paz.")), "La luz⟨a⟩, y la paz.")
    }

    func test_purpleRaisedText_isAFootnoteOnlyWhenItIsOneSmallLetter() {
        func purple(_ mark: String) -> String { #"<span style="color:#804DB3;"><sup>\#(mark)</sup></span>"# }
        // RVR1960x: «la luz; a y la paz».
        XCTAssertEqual(line(runs("La luz;\(purple("a")) y la paz.")), "La luz;⟨a⟩ y la paz.")
        // A Greek Testament's number and grammar, and an interlinear's code, are no footnotes.
        for other in ["2532", "2532 [CONJ]", " PB"] {
            XCTAssertFalse(runs("Luz\(purple(other)) y paz.").contains { $0.kind == .note }, other)
        }
        XCTAssertFalse(runs("<blu>luz</blu>\(purple("a")) <num>G5457</num>").contains { $0.kind == .note })
    }

    func test_verseReadAloudOrCopied_hasItsWordsOnly() {
        XCTAssertEqual(ESwordText.spoken(runs("La luz de la paz. <sup>[c]</sup>")), "La luz de la paz.")
        XCTAssertEqual(ESwordText.spoken(runs("La luz <sup>[a]</sup> de la paz <sup>[b]</sup>, siempre.")), "La luz de la paz, siempre.")
        XCTAssertEqual(ESwordText.spoken(runs("Mostró<sup>a</sup> la luz<sup>b</sup>: era buena.")), "Mostró la luz: era buena.")
        XCTAssertEqual(ESwordText.spoken([]), "")
    }

    func test_footnoteLetter_inRTF_isAMark() {
        let read = runs(#"La luz,{\super\cf6 (A)} y la paz."#, rtf: true)
        XCTAssertEqual(read.filter { $0.kind == .note }.map(\.text), ["(A)"])
        XCTAssertEqual(words(read), "La luz, y la paz.")
        XCTAssertFalse(read.contains(where: \.isWordsOfChrist), "a red footnote letter makes nothing the words of Christ")
    }

    // MARK: Red letters

    func test_redGroup_inRTF_isRed_andOnlyThat() {
        let read = runs(#"Y dijo: {\cf6 Yo soy la luz.} Y callaron."#, rtf: true)
        XCTAssertEqual(read.filter(\.isWordsOfChrist).map(\.text).joined().trimmingCharacters(in: .whitespaces), "Yo soy la luz.")
        XCTAssertEqual(words(read), "Y dijo: Yo soy la luz. Y callaron.")
    }

    func test_redGroup_cutOffBeforeItsEnd_isRedToTheEnd() {
        // A quotation that goes on in the next verse: the cell ends inside the group.
        let read = runs(#"Y dijo: {\cf6 Yo soy la luz"#, rtf: true)
        XCTAssertEqual(words(read), "Y dijo: Yo soy la luz")
        XCTAssertEqual(read.last?.isWordsOfChrist, true)
    }

    func test_redText_withStrongNumbers_staysRedWithAndWithoutThem() {
        let raw = "Y dijo <num>G2036</num>: <red>Yo <num>G1473</num> soy <num>G1510</num> la luz <num>G5457</num>.</red>"
        for codes in [false, true] {
            let read = runs(raw, codes: codes)
            let red = read.filter { $0.isWordsOfChrist && $0.kind == .text }.map(\.text).joined()
                .replacingOccurrences(of: "\u{00A0}", with: "")
            XCTAssertEqual(red.trimmingCharacters(in: .whitespaces), "Yo soy la luz.", "codes \(codes)")
            XCTAssertEqual(ESwordText.spoken(read), "Y dijo: Yo soy la luz.")
        }
    }

    // MARK: Plain verses

    func test_plainVerse_hasNoMarks_andIsOneRun() {
        XCTAssertFalse(ESwordText.hasReaderMarks("La luz, y la paz."))
        XCTAssertEqual(runs("La luz, y la paz."), [BibleTextRun(text: "La luz, y la paz.", isWordsOfChrist: false)])
        XCTAssertEqual(runs(""), [])
    }

    // MARK: Words to tap

    func test_tap_opensTheNumberPrintedBesideTheWord() {
        // The grammar codes and footnote letters were words between a word and its number: the
        // page said «mundo G2889» and the tap opened the article before it.
        let raw = "Dios <tvm>DNSM</tvm> <tvm>NNSM</tvm> <num>G3588</num> <num>G2316</num> al <tvm>DASM</tvm> <num>G3588</num> mundo <tvm>NASM</tvm><sup>a</sup> <num>G2889</num>, dio <num>G1325</num><sup>a</sup> a <num>G4314</num> todos."
        let tokens = VerseTokenizer.tokenize(rawScripture: raw, verse: 1)
        func opens(_ word: String) -> String? { tokens.first { $0.text == word }?.strongCodes.first }
        XCTAssertEqual(opens("Dios"), "G2316", "its own number, not the article's before it")
        XCTAssertEqual(opens("mundo"), "G2889")
        XCTAssertEqual(opens("dio"), "G1325")
        XCTAssertEqual(opens("a"), "G4314")
        XCTAssertEqual(tokens.filter(\.isTappableWord).map(\.text), ["Dios", "al", "mundo", "dio", "a", "todos"])
    }

    func test_tapOnANumber_namesTheWordBesideIt() throws {
        let raw = "Luz <num>G3588</num> <num>G5457</num> del camino <num>G3588</num> <num>G3598</num>."
        let tokens = VerseTokenizer.tokenize(rawScripture: raw, verse: 1)
        let articles = tokens.filter { $0.kind == .strong && $0.text == "G3588" }
        XCTAssertEqual(articles.map(\.gloss), ["Luz", "camino"])
        // The last of its group, and one after the word's comma: they looked ahead, to the «y».
        let group = VerseTokenizer.tokenize(rawScripture: "Vino <num>G1722</num> <num>G2127</num> y luz, <num>G5457</num> y paz <num>G1515</num>.", verse: 1)
        XCTAssertEqual(group.filter { $0.kind == .strong }.map(\.gloss), ["Vino", "Vino", "luz", "paz"])
    }

    func test_interlinear_numberBeforeItsGloss_eachOpensItsOwn() {
        // iRV 1960+: original word, number, gloss. The word was given the number after it, so
        // «luz» opened the entry of «camino», and so on through the verse.
        let raw = "<heb>בְּ</heb>1 <span style=\"color:#804DB3;\"><sup> PB</sup></span> <blu>En</blu> <heb>אוֹר</heb>2 <num>H216</num>:NCcSFC <blu>la luz</blu> <heb>אֵת</heb>3 <num>H853</num>:PA <blu>•</blu> <heb>הַ</heb>4 <span style=\"color:#804DB3;\"><sup> XD</sup></span> <blu>el</blu> <heb>דֶּרֶךְ</heb>5 <num>H1870</num>:NCcSMN <blu>camino</blu> <heb>טוֹב</heb>6 <num>H2896</num> <num>H559</num> <blu>bueno,</blu>"
        let tokens = VerseTokenizer.tokenize(rawScripture: raw, verse: 1)
        XCTAssertEqual(tokens.filter(\.isTappableWord).map(\.text), ["En", "la", "luz", "el", "camino", "bueno"])
        func opens(_ word: String) -> [String] { tokens.first { $0.text == word }?.strongCodes ?? [] }
        XCTAssertEqual(opens("la"), ["H216"])
        XCTAssertEqual(opens("luz"), ["H216"])
        XCTAssertEqual(opens("camino"), ["H1870"])
        XCTAssertEqual(opens("bueno"), ["H2896", "H559"])
        // A prefix without a number of its own opens the word it is written onto.
        XCTAssertEqual(opens("En"), ["H216"])
        XCTAssertEqual(tokens.filter { $0.kind == .strong }.map(\.gloss), ["luz", nil, "camino", "bueno", "bueno"])
    }

    func test_interlinear_greekWordNumberGloss_namesTheGloss() {
        let raw = "<grk>ο λογος </grk><sup><num>G3056</num>:N-NSM</sup> <span style=\"color:#4D80B3;\">la palabra</span> <grk>φως </grk><sup><num>G5457</num></sup> luz"
        let tokens = VerseTokenizer.tokenize(rawScripture: raw, verse: 1)
        XCTAssertEqual(tokens.filter { $0.kind == .strong }.map(\.gloss), ["palabra", "luz"])
    }

    func test_wordWithAMarkAgainstIt_isStillThereToTap() {
        // «mostró» and its raised «a» are drawn with nothing between them.
        let raw = "Entonces mostró<sup>a</sup> la luz<sup>[b]</sup>."
        let drawn = VerseWordMap.text(of: runs(raw))
        XCTAssertEqual(drawn.utf16.count, runs(raw).map(\.text).joined().utf16.count, "a place in one is the same place in the other")
        let tokens = VerseTokenizer.tokenize(rawScripture: raw, verse: 1)
        let units = Array(drawn.utf16)
        let found = VerseWordMap.places(of: tokens, in: drawn).map { String(decoding: units[$0.range], as: UTF16.self) }
        XCTAssertEqual(found, ["Entonces", "mostró", "la", "luz"])
    }

    func test_blueFootnoteMark_leavesTheVersesWordsToTap() {
        // NVI, RVA 1989 and Recobro colour the mark blue, as an interlinear colours its Spanish:
        // the verse open for study was «, , [a] .», with none of its words.
        let tokens = VerseTokenizer.tokenize(rawScripture: "La luz<blu><sup>[a]</sup></blu> y la paz.", verse: 1)
        let found = tokens.filter(\.isTappableWord).map(\.text)
        for expected in ["La", "luz", "y", "la", "paz"] {
            XCTAssertTrue(found.contains(expected), "«\(expected)» is there to tap: \(found)")
        }
    }

    func test_interlinear_stillReadsItsSpanishFirst() {
        let tokens = VerseTokenizer.tokenize(
            rawScripture: "<num>G5457</num> <blu>luz</blu> <num>G1515</num> <blu>paz</blu>", verse: 1
        )
        XCTAssertEqual(tokens.filter(\.isTappableWord).map(\.text), ["luz", "paz"])
        XCTAssertTrue(tokens.filter(\.isTappableWord).allSatisfy(\.isInterlinearSpanish))
    }
}
