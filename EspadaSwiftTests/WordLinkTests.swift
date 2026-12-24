import XCTest
@testable import Espada

/// A word of the verse that has no Strong number of its own: what opens for it, and the line that
/// says why. (Invented verses, written the way the interlinear writes its own.)
@MainActor
final class WordLinkTests: XCTestCase {

    // MARK: The interlinear's notation

    private func numbered(_ script: String, _ place: Int, _ code: String, _ word: String) -> String {
        "<heb>\(script)</heb>\(place) <num>\(code)</num>:NCcSMN <blu>\(word)</blu>"
    }
    private func tagged(_ script: String, _ place: Int, _ tag: String, _ word: String) -> String {
        "<heb>\(script)</heb>\(place) <span style=\"color:#804DB3;\"><sup> \(tag)</sup></span> <blu>\(word)</blu>"
    }
    private func grey(_ word: String, _ arrow: String = "→") -> String {
        "<heb>\(arrow)</heb> <span style=\"color:#C0C0C0;\">\(word)</span>"
    }
    private func added(_ word: String) -> String { "• <blu>\(word)</blu>" }

    /// «En una casa de Ana, la lámpara da luz a ella.»
    private var lamp: String {
        [
            tagged("בְּ", 1, "PB", "En"), added("una"), numbered("בַיִת", 2, "H1004", "casa"), grey("de"), numbered("חַנָּה", 3, "H2584", "Ana,"),
            tagged("הַ", 4, "XD", "la"), numbered("נֵּר", 5, "H5216", "lámpara"), numbered("יִתֵּן", 6, "H5414", "da"),
            numbered("אוֹר", 7, "H216", "luz"), tagged("לָ", 8, "PL", "a"), tagged("הּ", 9, "RBSF3", "ella."),
        ].joined(separator: " ")
    }

    // MARK: What opens

    /// The `nth` of the verse's words like that one, as a tap has it.
    private func reading(_ word: String, _ nth: Int = 0, of verse: String, tagged: TaggedTwin.Numbers = .init()) throws -> ReadingWord {
        let token = try XCTUnwrap(VerseTokenizer.tokenize(rawScripture: verse, verse: 1).filter(\.isTappableWord).enumerated()
            .filter { $0.element.text == word }.dropFirst(nth).first, "«\(word)» is in the verse")
        var reading = try XCTUnwrap(StudySession.ownWords(VerseTokenizer.tokenize(rawScripture: verse, verse: 1), tapped: token.offset))
        if tagged != .init() { reading.tagged = tagged }
        return reading
    }

    /// The numbers that open, and the line. nil where the interlinear leaves it to the word's own.
    private func opens(
        _ word: String, _ nth: Int = 0, of verse: String, _ interlinear: String, tagged: TaggedTwin.Numbers = .init()
    ) throws -> (codes: [String], link: WordLink?)? {
        let tokens = StrongResolve.parseStrongsMapTokens(interlinear), reading = try reading(word, nth, of: verse, tagged: tagged)
        return StrongResolve.unnumbered(reading, lined: StrongResolve.lined(reading.words, with: tokens), in: tokens, title: "")
            .map { ($0.hits.map(\.strong), $0.link) }
    }

    private let lampVerse = "En una casa de Ana, la lámpara da luz a ella."

    func test_aPrefix_opensItsOwnEntry_andSaysWhatItIsWrittenOnTo() throws {
        let at = try XCTUnwrap(opens("En", of: lampVerse, lamp))
        XCTAssertEqual(at.codes, ["H9003"])
        XCTAssertEqual(at.link?.sentence, "En hebreo, «En» es un prefijo: va unido a «casa».")
        let the = try XCTUnwrap(opens("la", of: lampVerse, lamp))
        XCTAssertEqual(the.codes, ["H9009"])
        XCTAssertEqual(the.link?.host, "lámpara")
        XCTAssertNil(the.link?.phrase, "it has an entry of its own: the card shows it alone")
    }

    func test_aWordTheSpanishAdds_opensTheOneItGoesWith_andSaysSo() throws {
        let una = try XCTUnwrap(opens("una", of: lampVerse, lamp))
        XCTAssertEqual(una.codes, ["H1004"])
        XCTAssertEqual(una.link?.sentence, "«una» no está en el hebreo: acompaña a «casa».")
        XCTAssertEqual(una.link?.phrase, "una casa")
    }

    func test_aGreyWord_isOneWithTheOneItStandsBeside() throws {
        let de = try XCTUnwrap(opens("de", of: lampVerse, lamp))
        XCTAssertEqual(de.codes, ["H2584"])
        XCTAssertEqual(de.link?.sentence, "En hebreo, «de» y «Ana» son una sola palabra.")
        XCTAssertEqual(de.link?.phrase, "de Ana")
    }

    func test_aPronounWrittenOn_hasItsNumber_andNoLine() throws {
        let ella = try XCTUnwrap(opens("ella", of: lampVerse, lamp))
        XCTAssertEqual(ella.codes, ["H1931"])
        XCTAssertNil(ella.link)
        // The preposition before it goes on to it.
        XCTAssertEqual(try opens("a", of: lampVerse, lamp)?.link?.sentence, "En hebreo, «a» es un prefijo: va unido a «ella».")
    }

    func test_aWordWithItsOwnNumber_isLeftAlone() throws {
        for word in ["casa", "Ana", "lámpara", "da", "luz"] {
            XCTAssertNil(try opens(word, of: lampVerse, lamp), word)
        }
    }

    /// «le» is לוֹ, a preposition and a pronoun: the pronoun first, which is what it says.
    func test_severalPiecesInOneWord() throws {
        let raw = "\(numbered("יִתֵּן", 1, "H5414", "da")) <heb>ל</heb>2 <span style=\"color:#804DB3;\"><sup> PL</sup></span> "
            + "<heb>וֹ</heb>3 <span style=\"color:#804DB3;\"><sup> RBSM3</sup></span> <blu>le</blu> \(numbered("לֶחֶם", 4, "H3899", "pan."))"
        let le = try XCTUnwrap(opens("le", of: "da le pan.", raw))
        XCTAssertEqual(le.codes, ["H1931", "H9005"])
        XCTAssertNil(le.link)
        // «al»: the preposition, whose vowel is the article.
        let al = try XCTUnwrap(opens("al", of: "va al pan.", "\(numbered("יֵלֵךְ", 1, "H1980", "va")) \(tagged("ל", 2, "PL, XD", "al")) \(numbered("לֶּחֶם", 3, "H3899", "pan."))"))
        XCTAssertEqual(al.codes, ["H9005", "H9009"])
        XCTAssertEqual(al.link?.host, "pan")
    }

    /// Two prefixes in a row are written on to the same word; one before a word that the Spanish
    /// leaves out, on to that one.
    func test_whatAPrefixIsWrittenOnTo() throws {
        let raw = "\(tagged("וְ", 1, "CC", "y")) \(tagged("ל", 2, "PL", "a")) \(tagged("ָ", 3, "XD", "la")) \(numbered("בַיִת", 4, "H1004", "casa")) "
            + "\(tagged("וְ", 5, "CC", "y")) <heb>אֶת</heb>6 <num>H853</num>:PA <blu>•</blu> \(tagged("הַ", 7, "XD", "el")) \(numbered("לֶחֶם", 8, "H3899", "pan."))"
        let verse = "y a la casa y el pan."
        XCTAssertEqual(try ["y", "a", "la"].map { try opens($0, of: verse, raw)?.link?.host }, ["casa", "casa", "casa"])
        XCTAssertEqual(try opens("y", 1, of: verse, raw)?.link?.sentence, "En hebreo, «y» es un prefijo.", "no Hebrew in a Spanish line")
        XCTAssertEqual(try opens("a", of: verse, raw)?.codes, ["H9005"])
        XCTAssertEqual(try opens("la", of: verse, raw)?.codes, ["H9009"], "though all it has is the vowel of the one before")
    }

    func test_aPointer_isInTheWordItPointsAt() throws {
        let raw = "<grk>► 2</grk> <blu>de</blu> <grk>→</grk> \(grey("la")) <grk>ὁδοῦ2</grk> hodou <num>G3598</num> NGSF <blu>senda</blu> "
            + "<grk>κόσμου3</grk> kosmou <num>G2889</num> NGSM <blu>ancha</blu>"
        let de = try XCTUnwrap(opens("de", of: "de la senda ancha", raw))
        XCTAssertEqual(de.codes, ["G3598"])
        XCTAssertEqual(de.link?.sentence, "En griego, «de» y «senda» son una sola palabra.")
        XCTAssertEqual(de.link?.phrase, "de la senda")
    }

    /// The article and the noun count their places inside, and share a number of the verse.
    func test_aPointerIntoAGroup() throws {
        let raw = "‹ <grk>τῷ1 πατρί2</grk> › tô patri <num>G3588</num> <num>G3962</num> DDSM NDSM <blu>padre</blu> <grk>► 1</grk> <blu>al</blu>"
        let al = try XCTUnwrap(opens("al", of: "padre al", raw))
        XCTAssertEqual(al.codes, ["G3962", "G3588"], "the word that says something first")
        XCTAssertEqual(al.link?.sentence, "En griego, «al» y «padre» forman una sola expresión.")
    }

    /// The Spanish of the word pointed at can be a small one. It is said by the one that points.
    func test_aWordSaidByTheOneThatPointsAtIt() throws {
        let raw = "<grk>ὁδῷ2</grk> hodô <num>G3598</num> NDSF <blu>por</blu> <grk>τῇ1</grk> tê <num>G3588</num> DDSF <blu>la</blu> <grk>◄ 2</grk> <blu>senda</blu>"
        let own = try XCTUnwrap(opens("senda", of: "por la senda", raw))
        XCTAssertEqual(own.codes, ["G3598"])
        XCTAssertNil(own.link, "it is the word")
        XCTAssertNil(try opens("por", of: "por la senda", raw), "the interlinear's own number")
    }

    /// One that says something itself is the word, though a longer one points at it.
    func test_theWordItself_isBeforeOneThatPointsAtIt() throws {
        let raw = "\(grey("me")) \(numbered("זָכַר", 1, "H2142", "acuerdo")) \(numbered("עוֹד", 2, "H5750", "siempre")) <heb>◄ 1</heb> <blu>perfectamente.</blu>"
        let verse = "me acuerdo siempre perfectamente."
        for word in ["me", "perfectamente"] {
            let at = try XCTUnwrap(opens(word, of: verse, raw))
            XCTAssertEqual(at.codes, ["H2142"])
            XCTAssertEqual(at.link?.host, "acuerdo")
        }
        XCTAssertNil(try opens("acuerdo", of: verse, raw))
    }

    /// An article and its noun are two words, and so are two that a hyphen joins. A word with what is
    /// written on to it is one.
    func test_oneWord_orSeveralTogether() throws {
        func line(_ original: String) throws -> String? {
            try opens("de", of: "de casa", "<heb>→</heb> \(grey("de")) \(original) <blu>casa</blu>")?.link?.sentence
        }
        let one = "En hebreo, «de» y «casa» son una sola palabra.", several = "En hebreo, «de» y «casa» forman una sola expresión."
        XCTAssertEqual(try line("<heb>בַיִת</heb>1 <num>H1004</num>:NCcSMC"), one)
        XCTAssertEqual(try line("‹ <heb>בְּ</heb>1 <heb>בֵית</heb>2 <heb>וֹ</heb>3 › <num>H1004</num>:PB, NCcSMC, RBSM3"), one, "a prefix and a pronoun")
        XCTAssertEqual(try line("<heb>בֵית־</heb>1 <num>H1004</num>:NCcSMC"), one, "its hyphen is to one that is not here")
        XCTAssertEqual(try line("<heb>בֵית אֵל</heb>1 <num>H1008</num>:NPLSCN"), several)
        XCTAssertEqual(try line("<heb>בֵית־אֵל</heb>1 <num>H1008</num>:NPLSCN"), several)
        XCTAssertEqual(try line("‹ <heb>מָכַר</heb>1 <heb>אֹת</heb>2 <heb>וֹ</heb>3 › <num>H4376</num>:VqAsPM2, PA, RBSM3"), several, "אֹתוֹ is another one")
        XCTAssertEqual(
            try opens("de", of: "de casa", "<grk>→</grk> \(grey("de")) ‹ <grk>τοῦ1 οἴκου2</grk> › tou oikou <num>G3588</num> <num>G3624</num> DGSM NGSM <blu>casa</blu>")?
                .link?.sentence, "En griego, «de» y «casa» forman una sola expresión.")
    }

    // MARK: What stands beside the original word

    /// All that says it. «Apagada» alone, beside a word for «no puede ser apagada», is its contrary.
    func test_thePhrase_isAllThatSaysTheWord() throws {
        let raw = "\(numbered("אֵשׁ", 1, "H784", "lumbre")) \(added("que")) \(grey("no")) \(grey("puede")) \(grey("ser")) \(numbered("כָבָה", 2, "H3518", "apagada"))"
        for word in ["no", "puede", "ser"] {
            let at = try XCTUnwrap(opens(word, of: "lumbre que no puede ser apagada", raw))
            XCTAssertEqual(at.codes, ["H3518"])
            XCTAssertEqual(at.link?.phrase, "no puede ser apagada", word)
        }
        XCTAssertEqual(try opens("que", of: "lumbre que no puede ser apagada", raw)?.link?.phrase, "que no puede ser apagada")
        XCTAssertNil(try opens("apagada", of: "lumbre que no puede ser apagada", raw), "the word itself is left alone")
    }

    /// Where a word between them has an entry of its own, only the one that the entry is of.
    func test_thePhrase_takesInNoOtherWord() throws {
        func phrase(_ between: String, _ word: String = "más") throws -> String? {
            let raw = "<heb>► 2</heb> <blu>ellas</blu> \(between) \(numbered("רָאָה", 2, "H7200", "vieron"))"
            return try XCTUnwrap(opens("ellas", of: "ellas \(word) vieron", raw)?.link).phrase
        }
        XCTAssertEqual(try phrase(numbered("לֹא", 1, "H3808", "no"), "no"), "vieron", "«no» is another word, with its entry")
        XCTAssertEqual(try phrase("<heb>לֹא</heb>1 <span style=\"color:#804DB3;\"><sup> TN</sup></span> <blu>no</blu>", "no"), "vieron", "with none, it says something all the same")
        XCTAssertEqual(try phrase(added("más")), "ellas más vieron")
        XCTAssertEqual(try phrase(tagged("הַ", 1, "XD", "las"), "las"), "ellas las vieron", "a prefix is written on to it")
        XCTAssertEqual(try phrase(tagged("הּ", 1, "RBSF3", "ella"), "ella"), "ellas ella vieron")
        XCTAssertEqual(try phrase("", "más"), "vieron", "of one that the interlinear does not have there nothing is known")
    }

    /// The Spanish says one word twice, with another between: «se considera a sí mismo». Each stretch
    /// is by itself, and the word it opens is in one of them.
    func test_thePhrase_isTheStretchOfTheWord() throws {
        let raw = "\(grey("se")) \(numbered("רָאָה", 1, "H7200", "considera")) \(grey("a")) \(grey("sí")) \(numbered("נֶפֶשׁ", 2, "H5315", "mismo"))"
        let phrases = try ["se", "a", "sí"].map { word -> String? in
            let at = try XCTUnwrap(opens(word, of: "se considera a sí mismo", raw))
            return at.codes == ["H5315"] ? at.link?.phrase : "of \(at.codes)"
        }
        // («se» stands before «considera», and is taken for part of that one.)
        XCTAssertEqual(phrases, ["of [\"H7200\"]", "a sí mismo", "a sí mismo"])
        let far = "<heb>► 2</heb> <blu>se</blu> \(numbered("רָאָה", 1, "H7200", "considera")) \(grey("a")) \(numbered("נֶפֶשׁ", 2, "H5315", "mismo"))"
        XCTAssertEqual(try opens("se", of: "se considera a mismo", far)?.link?.phrase, "mismo", "«considera» is between them")
        XCTAssertEqual(try opens("a", of: "se considera a mismo", far)?.link?.phrase, "a mismo")
    }

    /// Of what says one word, all, however long. But an added word from far off is no part of it.
    func test_thePhrase_ofAnAddedWord_isShort() throws {
        func phrase(_ words: Int, _ kind: (String) -> String) throws -> String? {
            let between = Array(["bel", "cor", "dam", "fen", "gol", "hul"].prefix(words))
            let raw = ([kind("la")] + between.map(kind) + [numbered("בַיִת", 1, "H1004", "casa")]).joined(separator: " ")
            return try opens("la", of: (["la"] + between + ["casa"]).joined(separator: " "), raw, tagged: .init(own: [words + 1: ["H1004"]]))?.link?.phrase
        }
        XCTAssertEqual(try phrase(3, added), "la bel cor dam casa")
        XCTAssertEqual(try phrase(4, added), "casa")
        XCTAssertEqual(try phrase(6) { self.grey($0) }, "la bel cor dam fen gol hul casa")
    }

    /// The word that says it can stand in grey, where the interlinear has it apart from its place.
    func test_aGreyWord_ofOneThatPoints_saysItToo() throws {
        let raw = "\(tagged("הוּ", 1, "RBSM3", "su")) \(numbered("רָאָה", 2, "H7200", "vista")) <heb>→</heb> \(numbered("כָּשַׁל", 3, "H3782", "le")) "
            + "<heb>◄ 3</heb> <blu>se</blu> \(grey("desmayarán", "←"))"
        let at = try XCTUnwrap(opens("se", of: "su vista le se desmayarán", raw))
        XCTAssertEqual(at.codes, ["H3782"])
        XCTAssertEqual(at.link?.host, "desmayarán")
        XCTAssertEqual(at.link?.phrase, "le se desmayarán")
        let own = try XCTUnwrap(opens("desmayarán", of: "su vista le se desmayarán", raw))
        XCTAssertEqual(own.codes, ["H3782"])
        XCTAssertNil(own.link, "it is the word")
    }

    /// The interlinear numbers the words of the original, and that is no part of them.
    func test_theOriginal_hasNoPlaceNumbers() {
        let raw = "‹ <grk>τῷ10 οἴκῳ11</grk> › tô oikô <num>G3588</num> <num>G3624</num> DDSM NDSM <blu>casa</blu> <grk>καὶ12</grk> kai <num>G2532</num> C <blu>y</blu>"
        XCTAssertEqual(StrongResolve.parseStrongsMapTokens(raw).map(\.greek), ["τῷ οἴκῳ", "καὶ"])
    }

    // MARK: Which one an added word goes with

    /// The tagged edition closes the phrase with another word: neither is taken.
    func test_whereTheTwoEditionsDisagree_noneIsTaken() throws {
        let raw = "\(numbered("יִתֵּן", 1, "H5414", "Da")) \(added("la")) \(numbered("לֶחֶם", 2, "H3899", "miga")) \(numbered("טוֹב", 3, "H2896", "buena."))"
        let verse = "Da la miga buena."
        XCTAssertEqual(try opens("la", of: verse, raw, tagged: .init(own: [0: ["H5414"], 2: ["H3899"], 3: ["H2896"]]))?.codes, ["H3899"])
        let other = try XCTUnwrap(opens("la", of: verse, raw, tagged: .init(own: [0: ["H5414"], 3: ["H2896"]])))
        XCTAssertEqual(other.codes, [])
        XCTAssertEqual(other.link?.sentence, "«la» no está en el hebreo: lo añade la traducción.")
        XCTAssertNil(other.link?.phrase)
    }

    /// The host's number is the tagged edition's where it has one, as in a tap on the host itself.
    func test_theHostOpensWhatATapOnItOpens() throws {
        XCTAssertEqual(try opens("una", of: lampVerse, lamp, tagged: .init(own: [2: ["H1005"]]))?.codes, ["H1005"])
    }

    /// Where it is not sure whose its numbers are, those of the interlinear are better, unless that
    /// has only the object marker or an article there.
    func test_numbersNotSureWhose_areForAWordWithNoOther() throws {
        func opened(_ code: String) throws -> [String]? {
            try opens("una", of: "una casa.", "\(added("una")) \(numbered("אֹתוֹ", 1, code, "casa."))", tagged: .init(shared: [1: ["H1004", "H2584"]]))?.codes
        }
        XCTAssertEqual(try opened("H1005"), ["H1005"])
        XCTAssertEqual(try opened("H853"), ["H1004", "H2584"])
    }

    func test_itsClause_andNoFurther() throws {
        let raw = "\(numbered("בַיִת", 1, "H1004", "Casa,")) \(added("ella,")) \(numbered("לֶחֶם", 2, "H3899", "pan."))"
        let ella = try XCTUnwrap(opens("ella", of: "Casa, ella, pan.", raw))
        XCTAssertEqual(ella.codes, [], "each side of it is another clause")
        XCTAssertEqual(ella.link?.sentence, "«ella» no está en el hebreo: lo añade la traducción.")
    }

    /// Of a word that says something, only what the interlinear says of it: now and then the
    /// Hebrew has it, and the interlinear leaves that one without Spanish.
    func test_theLineForAWordThatSaysSomething_isTheInterlinears() throws {
        let raw = "\(added("familia")) \(added("de")) \(numbered("חַנָּה", 1, "H2584", "Ana"))"
        XCTAssertEqual(
            try opens("familia", of: "familia de Ana", raw)?.link?.sentence, "No se encontró una palabra hebrea para «familia»: acompaña a «Ana».")
    }

    func test_theLineForADeducedNumber() {
        var link = WordLink(kind: .deduced, language: .hebrew, word: "dichoso", bible: "NVI", places: 26)
        XCTAssertEqual(link.sentence, "Número deducido: la NVI usa «dichoso» para esta palabra hebrea en unos 26 lugares.")
        (link.language, link.bible) = (.greek, nil)
        XCTAssertEqual(link.sentence, "Número deducido: esta Biblia usa «dichoso» para esta palabra griega en unos 26 lugares.")
    }

    /// Those kept by the version before have no `places`.
    func test_aLinkKeptByAnOlderVersion_isRead() throws {
        let kept = Data(#"{"kind":"prefix","language":"hebrew","word":"en","host":"casa"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(WordLink.self, from: kept), WordLink(kind: .prefix, language: .hebrew, word: "en", host: "casa"))
    }

    func test_neighbours() throws {
        func reading(_ words: String, _ index: Int, ends: Set<Int> = []) -> ReadingWord {
            ReadingWord(words: words.split(separator: " ").map(String.init), index: index, ends: ends)
        }
        XCTAssertEqual(reading("a b c d e", 2).clause, [3, 4, 1, 0], "after it, then before it, the nearest first")
        XCTAssertEqual(reading("a b c d e", 2, ends: [0, 3]).clause, [3, 1])
        XCTAssertEqual(reading("a b c d e", 2, ends: [1, 2]).clause, [])
        XCTAssertEqual(reading("de la casa", 0).neighbour { _ in true }, 2, "past the small ones")
        XCTAssertEqual(reading("la de los", 0).neighbour { _ in true }, 1, "unless there are no others")
        XCTAssertNil(reading("de la casa grande", 0).neighbour { $0 == 2 ? nil : true }, "not past one that nothing is known of")
    }

    // MARK: Another edition's number

    /// «Casa de Ana» is one group: tapped, «casa» opened «Ana», the rarest in it.
    func test_aWordInAGroup_hasTheNumberThatAnotherEditionHasOnIt() throws {
        let raw = "<heb>→</heb> \(grey("casa")) <heb>→</heb> \(grey("de")) ‹ <heb>בֵית</heb>1 <heb>חַנָּה</heb>2 › <num>H1004</num>:<num>H2584</num>:NPLSFN <blu>Ana</blu> "
            + "\(tagged("וְ", 3, "CC", "entonces")) \(numbered("נֵּר", 4, "H5216", "lámpara")) \(added("clara"))"
        let verse = "casa de Ana entonces lámpara clara", tokens = StrongResolve.parseStrongsMapTokens(raw)
        func own(_ word: String, _ edition: String?, goesWith host: String? = nil) throws -> String? {
            let reading = try reading(word, of: verse), lined = StrongResolve.lined(reading.words, with: tokens)
            let bare = StrongResolve.unnumbered(reading, lined: lined, in: tokens, title: "")
            let codes = host.map { [$0, "H853"] } ?? bare?.hits.map(\.strong) ?? StrongResolve.tapped(word, at: reading.index, lined, in: tokens)?.strongs ?? []
            let hits = codes.map { StrongHit(strong: $0, spanish: word, greek: "", translit: "", sourceModule: "") }
            let found = ResolveStrongsResult(word: word, hits: hits, interlinearPath: "", interlinearTitle: "", note: "", link: bare?.link)
            return StrongResolve.ownNumber(reading, found: found, lined: lined, in: tokens) {
                XCTAssertNotNil(edition, "«\(word)» needs no other")
                return StrongResolve.parseStrongsMapTokens(edition ?? "")
            }
        }
        let edition = "Casa <num>H1004</num> de <num>H4480</num> Ana <num>H2584</num> entonces <num>H227</num> lámpara <num>H5216</num> clara <num>H2896</num>"
        XCTAssertEqual(try own("casa", edition), "H1004")
        XCTAssertEqual(try own("Ana", edition), "H2584", "and not the other's first")
        XCTAssertEqual(try own("clara", edition), "H2896", "one that the interlinear has no Hebrew for")
        XCTAssertNil(try own("clara", "lámpara <num>H5216</num> clara <num>H216</num>", goesWith: "H216"), "it opens that already, with its line")
        for word in ["de", "entonces", "lámpara"] { XCTAssertNil(try own(word, nil), "a small word, a prefix, one with a number of its own") }
        XCTAssertNil(try own("clara", "lámpara clara <num>H5216</num>"))
        XCTAssertNil(try own("clara", "lámpara <num>H5216</num> clara <num>H853</num>"))
        XCTAssertNil(try own("clara", "lámpara <num>H5216</num> clara <num>H2896</num> <num>H7200</num>"), "it is not known which")
        XCTAssertNil(try own("clara", "lámpara <num>H5216</num>"))
        XCTAssertNil(try own("clara", ""))
    }

    /// What the interlinear opens for a word, and the number that `edition` has on it instead.
    private func own(
        _ word: String, _ nth: Int = 0, of verse: String, _ interlinear: String, _ edition: String
    ) throws -> (opened: [String], number: String?) {
        let tokens = StrongResolve.parseStrongsMapTokens(interlinear), reading = try reading(word, nth, of: verse)
        let lined = StrongResolve.lined(reading.words, with: tokens)
        let bare = try XCTUnwrap(StrongResolve.unnumbered(reading, lined: lined, in: tokens, title: ""))
        let found = ResolveStrongsResult(word: word, hits: bare.hits, interlinearPath: "", interlinearTitle: "", note: "", link: bare.link)
        return (bare.hits.map(\.strong), StrongResolve.ownNumber(reading, found: found, lined: lined, in: tokens) {
            StrongResolve.parseStrongsMapTokens(edition)
        })
    }

    /// «Trono» of «su trono, e hizo traer una silla» opened «él»: its number stands at the «e».
    func test_aWordInGreyBesideAPronoun_isNotThePronoun() throws {
        let raw = [
            tagged("בְּ", 1, "PB", "en"), tagged("ֹו", 3, "RBSM3", "su"), grey("casa,", "←"),
            "‹ <heb>בֵית</heb>2 <heb>וְ</heb>4 › <num>H1004</num>:NCcSMS, CC <blu>y</blu>",
            tagged("לְ", 5, "PL", "contigo"), tagged("ךָ", 6, "RBSM2", "contigo"), numbered("בַיִת", 7, "H1004", "casa"),
        ].joined(separator: " ")
        let verse = "en su casa, y contigo contigo casa"
        let edition = "en su casa <num>H1004</num> y contigo <num>H5973</num> contigo <num>H5973</num> casa <num>H1004</num>"
        let casa = try own("casa", of: verse, raw, edition)
        XCTAssertEqual(casa.opened, ["H1931"])
        XCTAssertEqual(casa.number, "H1004", "though the other «casa» has it as well")
        XCTAssertNil(try own("casa", of: verse, raw, "").number, "without that edition")
        for nth in 0...1 { XCTAssertNil(try own("contigo", nth, of: verse, raw, edition).number, "that is the prefix, or the pronoun") }
    }

    /// The interlinear has no Hebrew for «fiesta», and opened «desierto», the next word: that edition
    /// has the number of «celebrar» on it, which it says too.
    func test_aWordWithoutHebrew_hasTheNumberOfThatEdition_thoughAnotherWordHasIt() throws {
        let raw = [numbered("חֹגּוּ", 1, "H2287", "celebren"), added("fiesta"), tagged("בַּ", 2, "PB", "en"), added("el"), numbered("מִּדְבָּר", 3, "H4057", "desierto")]
            .joined(separator: " ")
        let fiesta = try own("fiesta", of: "celebren fiesta en el desierto", raw, "celebren fiesta <num>H2287</num> en el desierto <num>H4057</num>")
        XCTAssertEqual(fiesta.opened, ["H4057"])
        XCTAssertEqual(fiesta.number, "H2287")
    }

    /// «Hizo pecar» is one word, הֶחֱטִיא, and the interlinear says so. That edition has «hacer» there.
    func test_aWordKnownToBeOneWithAnother_keepsThatOne() throws {
        let raw = [
            numbered("עָשָׂה", 1, "H6213", "hizo"), numbered("רַע", 2, "H7451", "mal"), tagged("וְ", 3, "CC", "e"),
            grey("hizo"), numbered("הֶחֱטִיא", 4, "H2398", "pecar"),
        ].joined(separator: " ")
        let edition = "hizo <num>H6213</num> mal <num>H7451</num> e hizo <num>H6213</num> pecar <num>H2398</num>"
        let hizo = try own("hizo", 1, of: "hizo mal e hizo pecar", raw, edition)
        XCTAssertEqual(hizo.opened, ["H2398"])
        XCTAssertNil(hizo.number)
    }

    /// Two words of the original with the number of the first only, and the Spanish of the second
    /// further on: «aun … han venido», גַם בָּאוּ. That one is asked for as well.
    func test_aWordThatPointsIntoAGroup_hasTheNumberThatAnotherEditionHasOnIt() throws {
        let raw = "‹ <heb>גַם</heb>1 <heb>בָּאוּ</heb>2 › <num>H1571</num>:CG, VqAsPC3 <blu>aun</blu> \(numbered("עֶבֶד", 3, "H5650", "siervos")) "
            + "<heb>◄ 1</heb> <blu>han</blu> \(grey("venido", "←"))"
        let verse = "aun siervos han venido", tokens = StrongResolve.parseStrongsMapTokens(raw), reading = try reading("venido", of: verse)
        let lined = StrongResolve.lined(reading.words, with: tokens)
        let bare = try XCTUnwrap(StrongResolve.unnumbered(reading, lined: lined, in: tokens, title: ""))
        XCTAssertNil(bare.link, "it is the word")
        let found = ResolveStrongsResult(word: "venido", hits: bare.hits, interlinearPath: "", interlinearTitle: "", note: "", link: bare.link)
        XCTAssertEqual(found.hits.map(\.strong), ["H1571"])
        XCTAssertEqual(StrongResolve.ownNumber(reading, found: found, lined: lined, in: tokens) {
            StrongResolve.parseStrongsMapTokens("aun <num>H1571</num> siervos <num>H5650</num> han venido <num>H935</num>")
        }, "H935")
    }

    // MARK: Words the interlinear has in Hebrew without a number

    func test_aHebrewWordWithoutANumber_isLookedUpByItsMainWord() throws {
        let raw = "<heb>אַחֲרֵי</heb>1 <span style=\"color:#804DB3;\"><sup> PF</sup></span> <blu>detrás</blu> <heb>←</heb> \(grey("de", "←")) \(numbered("בַיִת", 2, "H1004", "casa"))"
        let tokens = StrongResolve.parseStrongsMapTokens(raw)
        func spoken(_ word: String) throws -> (word: String, link: WordLink?)? {
            let reading = try reading(word, of: "detrás de casa")
            return StrongResolve.spokenWith(reading, lined: StrongResolve.lined(reading.words, with: tokens), in: tokens)
        }
        XCTAssertNil(try opens("detrás", of: "detrás de casa", raw), "the interlinear cannot say which it is")
        let own = try XCTUnwrap(spoken("detrás")), other = try XCTUnwrap(spoken("de"))
        XCTAssertEqual(own.word, "detrás"); XCTAssertNil(own.link)
        XCTAssertEqual(other.word, "detrás")
        XCTAssertEqual(other.link?.sentence, "En hebreo, «de» y «detrás» son una sola palabra.")
        XCTAssertNil(try spoken("casa"), "it has a number")
        // The tagged edition can have the number, at either of the two.
        for numbers in [TaggedTwin.Numbers(own: [0: ["H310"]]), .init(own: [1: ["H310"]]), .init(shared: [1: ["H310"]])] {
            XCTAssertEqual(try opens("detrás", of: "detrás de casa", raw, tagged: numbers)?.codes, ["H310"])
            XCTAssertEqual(try opens("de", of: "detrás de casa", raw, tagged: numbers)?.codes, ["H310"])
        }
    }

    // MARK: The pieces

    func test_whatEachTagIs() {
        let known: [(String, String, String)] = [
            ("וַ", "Cc", "H9001"), ("וְ", "CC", "H9002"), ("בְּ", "PB", "H9003"), ("כְּ", "PK", "H9004"), ("לְ", "PL", "H9005"), ("מִ", "PM", "H4480"),
            ("שֶׁ", "XN", "H9007"), ("הֲ", "AIa", "H9008"), ("הַ", "XD", "H9009"), ("ָ", "XD", "H9009"),
            // Words by themselves, with the tag of a prefix.
            ("אֲשֶׁר", "XN", "H834"), ("כְּמוֹ", "PK", "H3644"), ("בְּמוֹ", "PB", "H1119"), ("לְמוֹ", "PL", "H3926"),
        ]
        for (script, tag, code) in known { XCTAssertEqual(HebrewParticle.codes([script], tags: [tag]), [code], "\(script) \(tag)") }
        XCTAssertNil(HebrewParticle.codes(["אַחֲרֵי"], tags: ["PF"]))
        XCTAssertNil(HebrewParticle.codes(["לְ", "פָנָיו"], tags: ["PL", "NCcPMS"]), "with a word by itself among them")
        XCTAssertNil(HebrewParticle.codes(["לְ"], tags: []))
        let pronouns = ["RBSC1": "H589", "RBPC1": "H587", "RBSM2": "H859", "RBPF2": "H859", "RBSM3": "H1931", "RBSF3": "H1931", "RBPM3": "H1992", "RBPF3": "H2007"]
        for (tag, code) in pronouns { XCTAssertEqual(HebrewParticle.codes(["וֹ"], tags: [tag]), [code], tag) }
    }

    func test_everyPrefixHasALetterASoundAndAMeaning() throws {
        for prefix in HebrewParticle.prefixes {
            let entry = try XCTUnwrap(HebrewParticle.entry(prefix.code))
            XCTAssertFalse(HebrewParticle.consonants(entry.originalScript).isEmpty, prefix.code)
            XCTAssertFalse(entry.pronunciation.isEmpty, prefix.code)
            XCTAssertGreaterThan(entry.plain.count, 20, prefix.code)
            XCTAssertTrue(HebrewParticle.isNumber(prefix.code))
        }
        XCTAssertEqual(Set(HebrewParticle.prefixes.map(\.code)).count, HebrewParticle.prefixes.count)
        XCTAssertNil(HebrewParticle.entry("H7225"))
        XCTAssertEqual(["H9003", "H9020", "H900", "H8674", "G9003"].map(HebrewParticle.isNumber), [true, true, false, false, false])
        XCTAssertEqual(["H9003", "H9020", "H7225"].map(HebrewParticle.sound), ["be", "", nil])
    }

    // MARK: Another Bible

    /// Of a small word that the interlinear does not have there it is not said what the original has.
    func test_inAnotherBible_aSmallWordOpensTheOneItGoesWith() throws {
        let tokens = StrongResolve.parseStrongsMapTokens(lamp)
        func beside(_ word: String, _ nth: Int = 0, of verse: String) throws -> (hits: [StrongHit], link: WordLink?)? {
            let reading = try reading(word, nth, of: verse)
            return StrongResolve.beside(reading, lined: StrongResolve.lined(reading.words, with: tokens), in: tokens, title: "")
        }
        let its = try XCTUnwrap(beside("su", of: "En su casa de Ana, la lámpara da luz."))
        XCTAssertEqual(its.hits.map(\.strong), ["H1004"])
        XCTAssertEqual(its.link?.sentence, "«su» no tiene número propio: acompaña a «casa».")
        XCTAssertNil(try beside("su", of: "En su choza de Ana, la lámpara da luz."), "«choza», which it would be, is not in the interlinear")
        XCTAssertNil(try beside("choza", of: "En su choza de Ana, la lámpara da luz."), "nor is anything said of that one")
        XCTAssertNil(try beside("casa", of: "En su casa de Ana."), "it is there")
    }

    func test_theDivineName_isTheSameWordInEveryBible() throws {
        let tokens = StrongResolve.parseStrongsMapTokens("\(numbered("יְהוָה", 1, "H3068", "Jehová")) \(numbered("אוֹר", 2, "H216", "luz"))")
        for name in ["SEÑOR", "Señor", "Yahweh", "Jehovah", "Jehová"] {
            XCTAssertEqual(StrongResolve.lined([name, "luz"], with: tokens), [0: .init(token: 0, grey: false), 1: .init(token: 1, grey: false)], name)
        }
        XCTAssertNil(StrongResolve.lined(["señor", "Señor", "luz"], with: tokens)[0], "one too many: it is not known which")
    }

    // MARK: The tagged edition

    /// After several grammar tags the numbers can be another word's («y», H853). They are the word's
    /// own if it says something, and one of them does too.
    func test_numbersAfterSeveralGrammarTags() {
        let raw = "gente <tvm>C</tvm> <tvm>NCMPC</tvm> <num>H853</num> <num>H6571</num> <num>H1931</num>, y <tvm>C</tvm> <tvm>PO</tvm> <num>H853</num> "
            + "casa <tvm>N</tvm> <tvm>N</tvm> <num>H1004</num> <num>H2584</num> todo <tvm>N</tvm> <num>H3605</num> "
            + "su, <tvm>C</tvm> <tvm>C</tvm> <num>H1</num> fin <tvm>N</tvm>, <tvm>C</tvm> <num>H2</num>"
        let words = ["gente", "y", "casa", "todo", "su", "fin"]
        for raw in [raw, raw.replacingOccurrences(of: "(<(tvm|num)>[^<]*</\\2>)", with: "<sup>$1</sup>", options: .regularExpression)] {
            let there = TaggedTwin.taggedWords(raw: raw)
            XCTAssertEqual(there.map(\.text), words)
            XCTAssertEqual(there.map(\.codes), [[], [], [], ["H3605"], [], []])
            XCTAssertEqual(there.map(\.shared), [["H853", "H6571", "H1931"], ["H853"], ["H1004", "H2584"], [], [], []], "not across a comma")
        }
        XCTAssertEqual(
            TaggedTwin.numbers(readingWords: words, twinRaw: raw),
            .init(own: [0: ["H6571", "H1931", "H853"], 3: ["H3605"]], shared: [1: ["H853"], 2: ["H1004", "H2584"]]))
        XCTAssertEqual(words.indices.map { TaggedTwin.codesForTap(readingWords: words, wordIndex: $0, twinRaw: raw)?.first }, ["H6571", nil, nil, "H3605", nil, nil])
    }

    func test_whichOfTheNumbersIsTheWords() {
        XCTAssertEqual(TaggedTwin.main(of: ["H853", "H3947", "H1931"]), "H3947", "«tomarla»")
        // In the Aramaic passages they have other numbers: «saber», H3046 H607.
        for aramaic in ["H607", "H608", "H1768", "H1994"] + StrongSlips.hebrew.filter({ TaggedTwin.attached.contains($0.key) }).map(\.value) {
            XCTAssertEqual(TaggedTwin.main(of: ["H3046", aramaic]), "H3046", aramaic)
        }
        XCTAssertEqual(TaggedTwin.main(of: ["H413", "H1004"]), "H1004", "a preposition goes with it")
        XCTAssertEqual(TaggedTwin.main(of: ["H1931", "H5921"]), "H5921", "unless there is no other")
        XCTAssertEqual(TaggedTwin.main(of: ["H1004", "H1004"]), "H1004")
        for none in [["H1004", "H2584"], ["H413", "H5921"], ["H853", "H1931"], ["H834"], ["H4480", "H1931"], []] {
            XCTAssertNil(TaggedTwin.main(of: none), "\(none)")
        }
    }

    /// The object marker is «a», and never a word that says something.
    func test_theObjectMarker_isNoWordsNumber() {
        let raw = "vio <tvm>V</tvm> <num>H7200</num> a <tvm>PO</tvm> <num>H853</num> Ana <tvm>PO</tvm> <num>H853</num> luz <tvm>N</tvm> <num>H853</num> <num>H216</num>"
        XCTAssertEqual(
            TaggedTwin.numbers(readingWords: ["vio", "a", "Ana", "luz"], twinRaw: raw).own, [0: ["H7200"], 1: ["H853"], 3: ["H216", "H853"]])
    }

    /// Two written as one: H5921 and H3651.
    func test_aNumberThatStrongDoesNotHave_isNone() {
        XCTAssertEqual(
            TaggedTwin.taggedWords(raw: "por <tvm>P</tvm> <num>H59213651</num> eso <tvm>P</tvm> <num>H3651</num> <num>G5625</num> <num>G5624</num>").map(\.codes),
            [[], ["H3651", "G5624"]])
    }
}
