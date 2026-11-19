import XCTest
@testable import Espada

/// The «ES» line: a Strong number's Reina-Valera renderings from a Spanish Strong dictionary.
/// Ported from the Mac's `strong_gloss.rs` tests (strings copied from the installed modules).
final class StrongRenderingsTests: XCTestCase {

    private func parsed(_ lines: String, file: StaticString = #filePath, line: UInt = #line) -> (es: String, tr: String, orig: String) {
        guard let e = StrongRenderings.parse(lines: lines) else {
            XCTFail("no list in: \(lines)", file: file, line: line)
            return ("", "", "")
        }
        return (e.spanish, e.translit, e.original)
    }

    func testCodesNeedTheirTestamentLetter() {
        XCTAssertEqual(StrongRenderings.code("G26"), "G26")
        XCTAssertEqual(StrongRenderings.code(" g0026 "), "G26")
        XCTAssertEqual(StrongRenderings.code("H 1254"), "H1254")
        for notACode in ["26", "G", "G26a", "amor", "", "G1234567"] {
            XCTAssertNil(StrongRenderings.code(notACode), notACode)
        }
        XCTAssertEqual(StrongRenderings.topicForms("g26"), ["G26", "G0026", "G00026"])
        XCTAssertEqual(StrongRenderings.topicForms("H12345"), ["H12345"])
        XCTAssertEqual(StrongRenderings.topicForms("26"), [])
    }

    func testTheThreeLayoutsGiveTheSameWords() {
        let strong = "ἀγάπη\nagápe\nde G25; amor, i.e. afecto o benevolencia; específicamente (plural) festín de amor: ágape, amado, amor."
        let stronges = "ἀγάπη\nagápe; de G25 ; amor, i.e. afecto o benevolencia; espec. (plur.) festín de amor: — \u{e000}ágape, amado, amor.\u{e001}"
        let spa = "agápe\nde G25 amor, i.e. afecto o benevolencia; específicamente (plural) festín de amor: ágape, amado, amor."
        for text in [strong, stronges, spa] {
            let p = parsed(text)
            XCTAssertEqual(p.es, "ágape, amado, amor", text)
            XCTAssertEqual(p.tr, "agápe", text)
        }
        XCTAssertEqual(parsed(strong).orig, "ἀγάπη")
        XCTAssertEqual(parsed(spa).orig, "")
    }

    func testCrossReferencesAndNotesAfterTheListAreLeftOut() {
        let g4151 = "πνεῦμα\npneúma; de G4154 ; corriente de aire, …, el Espíritu Santo: — aliento, espíritu, espiritual, viento. Comp. G5590 ."
        XCTAssertEqual(parsed(g4151).es, "aliento, espíritu, espiritual, viento")
        let g1810 = "ἐξαίφνης\nexaífnes; de G1537 y la base de G160 ; de repente: — repente, repentinamente. comp. G1819 ."
        XCTAssertEqual(parsed(g1810).es, "repente, repentinamente")
        let g3588 = "ὁ\njo\nincluye el femenino ἡ jé y el neutro τό tó en todas sus inflexiones; artículo def.; el, la, lo (a veces suplido, otras veces no, en el español): cosa, el, este, ese, quien, uno.\nὅ jó. Véase G3729."
        let article = parsed(g3588)
        XCTAssertEqual(article.es, "cosa, el, este, ese, quien, uno")
        XCTAssertEqual(article.tr, "jo")
        XCTAssertEqual(article.orig, "ὁ")
        let h3068 = "— י\u{5b0}הו\u{5b8}\u{5b9}ה Yejová; de H1961 ; (el) auto Existente o Eterno; Jehová, nombre nacional judío de Dios: — Jehová, el Señor. Comp. H3050 , H3069 ."
        let name = parsed(h3068)
        XCTAssertEqual(name.es, "Jehová, el Señor")
        XCTAssertEqual(name.tr, "Yejová")
        XCTAssertEqual(name.orig.unicodeScalars.first, "\u{05D9}", name.orig) // yod; its point makes one Character with it
        let h1 = "ab\npalabra primaria; padre en aplicaci\u{3000}n literalmente e inmedia, o figurativamente, y remota:- abuelo, antepasado, descendencia, padre, paterno, x patrimonio, principal. Compare nombres en «Abi»."
        XCTAssertEqual(parsed(h1).es, "abuelo, antepasado, descendencia, padre, paterno, patrimonio, principal")
        let h1758 = "ד\u{5bc}ו\u{5bc}ש\u{5c1}\ndush\nraíz primaria; pisotear o pisar (uvas): hollar, quebrar, trillar, hierba [Jer 50:11, por error por H1877]."
        XCTAssertEqual(parsed(h1758).es, "hollar, quebrar, trillar, hierba")
        let h3240 = "י\u{5b8}נ\u{5b7}ח\nyanákj\nraíz primaria; depositar; por implicación permitir quedarse: dejar, permitir, poner, quedar, reposar. (aquí se hace referencia a las formas jifil, habría que referirse más bien a H5117, y las otras aquí.)"
        XCTAssertEqual(parsed(h3240).es, "dejar, permitir, poner, quedar, reposar")
    }

    func testVerseReferencesAndAbbreviationsDoNotEndTheList() {
        let h3605 = "כ\u{5bc}יל\nkol\no (Jer 33:8) כ\u{5bc}ויל kol; de H3634; propiamente el todo; de aquí, todo, cualquiera o cada uno (en el singular solo, pero a menudo en sentido plural): alguna, -o, cada, nada, ninguna, toda, -as, -o, -os, y."
        XCTAssertEqual(parsed(h3605).es, "alguna, -o, cada, nada, ninguna, toda, -as, -o, -os, y")
        let g2532 = "καί\nkaí; apar. partícula prim., teniendo fuerza copulativa; y, también, etc.; a menudo usado en conexión con otras partículas o palabras pequeñas: — así, cuando, de la misma manera, en verdad, pero, porque, si (cond.)."
        XCTAssertEqual(parsed(g2532).es, "así, cuando, de la misma manera, en verdad, pero, porque, si (cond.)")
        let h853 = "— א\u{5b5}ת et; apar. contr. de H226 en el sentido demost. de entidad; prop. propio (pero gen. usado para señalar más def. el obj. de un verbo o prep., igualmente o es decir): — [como tal no aparece en español]."
        XCTAssertEqual(parsed(h853).es, "[como tal no aparece en español]")
        XCTAssertEqual(parsed(h853).tr, "et")
    }

    func testSeparateAccentMarksStayInTheWord() {
        let g3762 = "\u{3bf}\u{3c5}\u{313}\u{3b4}\u{3b5}\u{3b9}\u{301}\u{3c2}\noudeís; incl. fem. ...: nadie, ninguno."
        XCTAssertEqual(
            Array(parsed(g3762).orig.unicodeScalars),
            Array("\u{3bf}\u{3c5}\u{313}\u{3b4}\u{3b5}\u{3b9}\u{301}\u{3c2}".unicodeScalars)
        )
    }

    func testTwoWordOriginalsAndTransliterations() {
        let h1035 = "ב\u{5bc}\u{5b5}ית ל\u{5b6}ח\u{5b6}ם\nBeit Lekjem\nde H1004 y H3899; casa de pan; Bet Lekjem, un lugar en Palestina: Belén."
        let p = parsed(h1035)
        XCTAssertEqual(p.es, "Belén")
        XCTAssertEqual(p.tr, "Beit Lekjem")
        XCTAssertEqual(p.orig.split(separator: " ").count, 2, p.orig)
    }

    func testEntriesWithoutAListGiveNothing() {
        XCTAssertNil(StrongRenderings.parse(lines: "ἀγάπη\nagápe\nde G25; amor, i.e. afecto"))
        // A verse reference is not a list.
        XCTAssertNil(StrongRenderings.parse(lines: "λόγος\nlógos\nver Jn 1:1"))
        // What follows the last colon must read as Spanish words, not a code or Greek.
        XCTAssertNil(StrongRenderings.parse(lines: "x\ny\ncompare: G26."))
        XCTAssertNil(StrongRenderings.parse(lines: "[Módulo cifrado: no se puede leer]"))
        XCTAssertNil(StrongRenderings.parse(lines: ""))
        XCTAssertNil(StrongRenderings.parse(raw: ""))
    }

    func testLongListsEndAtAnItem() {
        let items = (0..<80).map { "palabra" + String(repeating: "x", count: $0 % 7) }
        let es = parsed("λόγος\nlógos\nde algo: \(items.joined(separator: ", ")).").es
        XCTAssertTrue(es.hasSuffix(", …"), es)
        XCTAssertLessThanOrEqual(es.unicodeScalars.count, StrongRenderings.maxListCharacters + 3)
        let shown = es.dropLast(3).components(separatedBy: ", ")
        XCTAssertEqual(shown, Array(items.prefix(shown.count)), "cut between two items")
    }

    // MARK: - From the stored cell

    func testLinesFromRawKeepTheBreaksTheParserNeeds() {
        // Strong °: one <p> per line.
        let strong = #"<p><span style="color:#800000;font-weight:bold;">&#x1F00;&gamma;&#x03AC;&pi;&eta;</span></p><p><span style="color:#000080;font-weight:bold;">ag&aacute;pe</span></p><p>de <span style="color:#808000;text-decoration:underline ;">G25</span>; <span style="font-style:italic;">amor,</span> i.e. afecto: <span style="color:#CC3333;">&aacute;gape, amado, amor.</span></p>"#
        XCTAssertEqual(StrongRenderings.lines(fromRaw: strong), "ἀγάπη\nagápe\nde G25; amor, i.e. afecto: ágape, amado, amor.")
        // STRONGes: <grk>, <sup><num>, and its malformed <br\>.
        let stronges = #"<p><span style="color:#0000FF;"><grk>ἀγάπη</grk></span></p><br\><span style="font-weight:bold;">agápe</span>; de <span style="color:#008000;"><sup><num>G25</num></sup></span><span style="font-style:italic;">; amor</span>: &mdash; <span style="color:#FF0000;">ágape, amado, amor.</span></p><br\>"#
        XCTAssertEqual(StrongRenderings.lines(fromRaw: stronges), "ἀγάπη\nagápe; de G25; amor: — ágape, amado, amor.")
        // Strong SPA: unclosed <i>, spaces inside <num>.
        let spa = "<p></p><p>  agápe</p><p> de <num> G25</num><i> amor, i.e.<i> afecto:  ágape, amado, amor.</p><p></p>"
        XCTAssertEqual(StrongRenderings.lines(fromRaw: spa), "agápe\nde G25 amor, i.e. afecto: ágape, amado, amor.")
        for raw in [strong, stronges, spa] {
            XCTAssertEqual(StrongRenderings.parse(raw: raw)?.spanish, "ágape, amado, amor")
            XCTAssertEqual(StrongRenderings.parse(raw: raw)?.translit, "agápe")
        }
        XCTAssertEqual(StrongRenderings.parse(raw: strong)?.original, "ἀγάπη")
    }

    func testASecondParagraphDoesNotJoinTheList() {
        let raw = "<p>ὁ</p><p>jo</p><p>artículo def.; el, la, lo: cosa, el, este, ese, quien, uno.</p><p>ὅ jó. Véase <num>G3729</num>.</p>"
        XCTAssertEqual(StrongRenderings.parse(raw: raw)?.spanish, "cosa, el, este, ese, quien, uno")
    }

    func testANumberBeforeTheColonKeepsTheList() {
        // The study cleaner's interlinear pass deletes «: palabra» after </num>; this path must not.
        XCTAssertEqual(StrongRenderings.parse(raw: "<p>harag</p><p>de <num>H6</num>: matar, apartar.</p>")?.spanish, "matar, apartar")
    }

    func testBracketNotesPointingAtAnotherNumberAreDropped() {
        let raw = #"&mdash; <span style="color:#0000FF;"><heb>בָּחַל</heb></span> <span style="font-weight:bold;">bakjal</span>; raíz prim.; reacio: <span style="color:#FF0000;">&mdash; aborrecer, adquirir de prisa [</span><span style="color:#FF0000;font-style:italic;">por</span><span style="color:#FF0000;"> </span><span style="color:#008000;"><sup><num>H926</num></sup></span><span style="color:#FF0000;">].</span></p><br\>"#
        let entry = StrongRenderings.parse(raw: raw)
        XCTAssertEqual(entry?.spanish, "aborrecer, adquirir de prisa")
        XCTAssertEqual(entry?.translit, "bakjal")
        XCTAssertEqual(entry?.original, "בָּחַל")
    }

    func testDamagedAndRTFishEntriesAreRepairedBeforeParsing() {
        let raw = #"<p>agápe</p><p>festín de amor \ldblquote ágape\rdblquote: ágape, tambiιn amor.</p>"#
        XCTAssertEqual(StrongRenderings.parse(raw: raw)?.spanish, "ágape, también amor")
    }

    /// An entry is an untrusted cell: text built to make a pattern search run long is cut
    /// short (this parse runs on the queue every chapter load and tap waits behind).
    func testHostileEntriesAreParsedQuickly() {
        let hostile = [
            "<p>ab</p><p>padre: uno, dos <br" + String(repeating: " ", count: 59_000),
            "<p>ab</p><p>padre: " + String(repeating: "[a ", count: 19_000) + "</p>",
            "<p>ab</p><p>padre: " + String(repeating: "<p ", count: 19_000),
            String(repeating: "<", count: 59_000),
        ]
        let started = Date()
        for raw in hostile {
            _ = StrongRenderings.parse(raw: raw)
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 3, "bounded patterns")
    }

    // MARK: - Which dictionaries

    private func lexicon(_ title: String, abbreviation: String = "", file: String, encrypted: Bool = false) -> ModuleInfo {
        ModuleInfo(path: "/modules/" + file, filename: file, title: title, abbreviation: abbreviation,
                   kind: .lexicon, encrypted: encrypted, hasStrongs: true, version: 1)
    }

    func testSourcesAreTheSpanishStrongDictionariesInTheMacOrder() {
        let degree = lexicon("Diccionario Strong en español", abbreviation: "Strong °", file: "01 Diccionario strong.lexi")
        let stronges = lexicon("Diccionario Strong de palabras originales", abbreviation: "STRONGes", file: "03STRONGes.lexi")
        let esp = lexicon("Diccionario Strong en Español", abbreviation: "Strong (Esp)", file: "strong-esp.lexi")
        let spa = lexicon("Strong SPA diccionario", abbreviation: "Strong SPA", file: "Strongspa.lexi")
        let extra = lexicon("Otro Strong en español", abbreviation: "Otro", file: "zz-otro.lexi")
        let never = [
            lexicon("Strong PLUS en español", abbreviation: "StrongPLUS", file: "plus.lexi"),
            lexicon("Léxico Strong de la Septuaginta en español", file: "lxx.lexi"),
            lexicon("Multiléxico Strong-Chávez-Tuggy-Vine-Swanson", abbreviation: "Multiléxico", file: "multi.lexi"),
            lexicon("Strong's Hebrew and Greek Dictionaries", abbreviation: "Strong", file: "strong-en.lexi"),
            lexicon("Diccionario Strong en español", abbreviation: "Cifrado", file: "cifrado.lexi", encrypted: true),
            lexicon("Swanson: diccionario de idiomas bíblicos", abbreviation: "Swanson", file: "swanson.lexi"),
        ]
        let all = never + [spa, extra, esp, stronges, degree]
        XCTAssertEqual(
            StrongRenderings.sources(among: all, current: "/modules/swanson.lexi").map(\.filename),
            ["01 Diccionario strong.lexi", "03STRONGes.lexi", "strong-esp.lexi", "Strongspa.lexi"],
            "Strong ° first, Strong SPA last, at most four"
        )
        XCTAssertEqual(
            StrongRenderings.sources(among: all, current: stronges.path).first?.filename, "03STRONGes.lexi",
            "the lexicon in use comes first when it is a Spanish Strong dictionary"
        )
        XCTAssertEqual(StrongRenderings.sources(among: never, current: nil), [])
    }
}
