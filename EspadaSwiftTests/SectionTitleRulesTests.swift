import XCTest
import GRDB
@testable import Espada

/// Section titles of combined modules (Multiléxico «Diccionario Strong / Tuggy…», a Catena's
/// «San Agustín, de sermone Domini»): learned per module from what recurs. Port of the Mac's
/// `sections.rs` tests, with the same markup.
final class SectionTitleRulesTests: XCTestCase {
    private typealias Rules = SectionTitleRules

    private func candidates(_ raw: String) -> [Rules.Candidate?] {
        let analysis = Rules.lines(of: raw)
        return analysis.lines.filter(\.hasContent).map { Rules.candidate($0.marked, signatures: analysis.signatures) }
    }

    func testCandidatesAreWholeBoldLinesOrBoldThenItalic() {
        let found = candidates(
            "<p><b>Glosa</b></p><p><b>San Agustín, </b><i>de sermone Domini, 1,1</i></p>"
                + "<p><b>Ojo:</b> texto normal</p><p><b>Etiqueta:</b> <i>valor</i></p>"
        )
        XCTAssertEqual(found.count, 4)
        XCTAssertEqual(found[0]?.text, "Glosa")
        XCTAssertEqual(found[0]?.lead, "")
        XCTAssertEqual(found[1]?.key, "San Agustín")
        XCTAssertEqual(found[1]?.lead, "San Agustín,")
        XCTAssertEqual(found[1]?.work, "de sermone Domini, 1,1")
        XCTAssertEqual(found[1]?.text, "San Agustín, de sermone Domini, 1,1")
        XCTAssertNil(found[2], "a bold label followed by plain text")
        XCTAssertNil(found[3], "label: value")
    }

    func testTitlelikeKeepsTitlesAndDropsHeadwordsFieldsAndNotices() {
        for title in ["Diccionario Strong", "BDB-THAYER", "San Agustín", "NOTAS", "Thayer Definición:", "A. Nombre",
                      "¿Quién, dónde y cuándo?", "CAPITULO 1", "Notas al pie De La Biblia de las Americas (1997)"] {
            XCTAssertTrue(Rules.titlelike(title), title)
        }
        for other in ["ab", "about, 1", "d.f.w.", "I.", "(a)", "Ἀγρίππας", "otros usos", "Número: Singular",
                      "NO HAY DEFINICION EN ESTE LEXICO DE W. BARCLAY", "http://biblia.com/diccionario/"] {
            XCTAssertFalse(Rules.titlelike(other), other)
        }
    }

    private func centred(_ title: String) -> String {
        #"<p style="text-align:center;"><span style="color:#008080;font-weight:bold;">\#(title)</span></p>"#
    }

    private func headword(_ word: String) -> String {
        #"<p><span style="color:#800000;font-weight:bold;">\#(word)</span></p>"#
    }

    func testTheMarkupOfRecurringTitlesMarksTheRareOnesToo() {
        let entries = (0..<40).map { i in
            centred("Diccionario Strong") + headword("Palabra\(i)") + "<p>definición \(i)</p>"
                + centred("Concordancia de Hebreo y Griego") + "<p>uso \(i)</p>"
        }
        let rules = Rules.learn(entries)
        XCTAssertTrue(rules.texts.contains("Diccionario Strong"))
        XCTAssertFalse(rules.texts.contains { $0.hasPrefix("Palabra") }, "headwords never recur")
        // An entry with a section the sample never saw.
        let raw = centred("Diccionario Strong") + headword("Ἀγρίππας") + "<p>definición</p>"
            + centred("Palabras Griegas del Nuevo Testamento (Barclay)") + "<p>Barclay dice…</p>"
        XCTAssertEqual(rules.titles(of: raw), ["Diccionario Strong", "Palabras Griegas del Nuevo Testamento (Barclay)"])
        let parts = rules.parts(of: raw)
        XCTAssertEqual(parts.count, 2)
        XCTAssertTrue(ESwordText.moduleFieldToPlain(parts[0].rawBody).contains("definición"))
        XCTAssertEqual(ESwordText.moduleFieldToPlain(parts[1].rawBody), "Barclay dice…")
    }

    func testPlainBoldOnlyReachesTitlesOfTheSameShape() {
        let entries = (0..<40).map { i in
            "<span style=\"font-weight:bold;\">HERMENÉUTICAS</span><br/>texto \(i)"
                + "<br/><span style=\"font-weight:bold;\">Swanson \(i)</span><br/>más \(i)"
        }
        let rules = Rules.learn(entries)
        let raw = "<span style=\"font-weight:bold;\">ARQUEOLÓGICAS</span><br/>La evidencia…"
            + "<br/><span style=\"font-weight:bold;\">Swanson 99</span><br/>fin"
        XCTAssertEqual(rules.titles(of: raw), ["ARQUEOLÓGICAS"])
    }

    func testTheLastLineIsNeverATitle() {
        let entries = (0..<40).map { "<p>texto \($0)</p><p><b>Diccionario de filosofía en CD-ROM.</b></p>" }
        XCTAssertTrue(Rules.learn(entries).isEmpty)
    }

    func testAnAuthorLineIsATitleWithItsWork() {
        func author(_ a: String, _ w: String) -> String { "<p><b>\(a), </b><i>\(w)</i></p>" }
        let entries = (0..<40).map { i in
            author("San Agustín", "de sermone Domini, 1,1") + "<p>texto \(i)</p>"
                + author("Crisóstomo", "in Matthaeum, hom. 15") + "<p>más \(i)</p>"
        }
        let rules = Rules.learn(entries)
        let raw = author("San Agustín", "de civitate Dei, 4") + "<p>Dichosos…</p>" + author("Rabano", "in Matthaeum") + "<p>fin</p>"
        let parts = rules.parts(of: raw)
        XCTAssertEqual(parts.map(\.title), ["San Agustín, de civitate Dei, 4"], "a recurring author; one quoted once is not a title")
        XCTAssertEqual(parts.first?.lead, "San Agustín,")
        XCTAssertEqual(parts.first?.work, "de civitate Dei, 4")
        XCTAssertTrue(ESwordText.moduleFieldToPlain(parts[0].rawBody).contains("Rabano"), "the rare author stays in the text")
    }

    func testNoRulesMeanNoSections() {
        let raw = "<p><b>Título</b></p><p>texto</p>"
        XCTAssertEqual(Rules().parts(of: raw).count, 0)
        XCTAssertTrue(Rules().isEmpty)
        XCTAssertEqual(LexiconArticle.parse(raw).sections, [])
        XCTAssertEqual(LexiconArticle.parse(raw, rules: Rules()).sections, [])
    }

    // MARK: - The real Multiléxico markup

    /// The stored shape of the Multiléxico's G67 (bold + underline, not centred; the 2nd and
    /// 3rd titles share their paragraph with a «----» line).
    private func multilexico(_ sections: [(String, String)], word: String) -> String {
        var raw = ""
        for (i, section) in sections.enumerated() {
            let title = #"<span style="font-weight:bold;text-decoration:underline ;">\#(section.0)</span>"#
            raw += i == 0 ? "<p>\(title)</p>" : #"<p><span style="font-weight:bold;">----</span><br />\#(title)</p>"#
            raw += #"<p><span style="color:#0099CC;">Ἀγρίππας</span></p><p><span style="color:#000080;font-weight:bold;">\#(word)</span></p><p>\#(section.1)</p>"#
        }
        return raw
    }

    private var multilexicoRules: Rules {
        Rules.learn((0..<60).map { i in
            multilexico(
                [("Diccionario Strong", "definición \(i)"), (i % 2 == 0 ? "Diccionario Tuggy" : "Diccionario Chávez", "uso \(i)"),
                 ("Diccionario Swanson", "nota \(i)")],
                word: "Palabra\(i)"
            )
        })
    }

    func testTheMultilexicoTitlesAreLearnedAndItsPronunciationLinesAreNot() {
        let rules = multilexicoRules
        XCTAssertEqual(rules.texts, ["Diccionario Strong", "Diccionario Tuggy", "Diccionario Chávez", "Diccionario Swanson"])
        XCTAssertEqual(rules.markup, [
            #"<p><span style="font-weight:bold;text-decoration:underline ;">"#,
            #"<span style="font-weight:bold;text-decoration:underline ;">"#,
        ])
        XCTAssertEqual(rules.shaped, [])
        let g67 = multilexico(
            [("Diccionario Strong", "aparentemente de G66; Agripa."), ("Diccionario Tuggy", "Nombre propio."), ("Diccionario Vine NT", "Agripa: rey.")],
            word: "Agríppas"
        )
        // «Vine NT» was never in the sample: its markup is the titles' markup.
        XCTAssertEqual(rules.titles(of: g67), ["Diccionario Strong", "Diccionario Tuggy", "Diccionario Vine NT"])
        let parts = rules.parts(of: g67)
        XCTAssertTrue(ESwordText.moduleFieldToPlain(parts[0].rawBody).contains("Agripa."))
        XCTAssertFalse(ESwordText.moduleFieldToPlain(parts[0].rawBody).contains("Diccionario Tuggy"))
        // The «----» rule the module draws above the next title is not carried into the text.
        XCTAssertEqual(ESwordText.moduleFieldToPlain(parts[0].rawBody).hasSuffix("Agripa."), true)
        XCTAssertEqual(ESwordText.moduleFieldToPlain(parts[1].rawBody).hasSuffix("Nombre propio."), true)
        XCTAssertTrue(SectionTitleRules.isSeparator("----") && SectionTitleRules.isSeparator("* * *"))
        XCTAssertFalse(SectionTitleRules.isSeparator("-") || SectionTitleRules.isSeparator("a --") || SectionTitleRules.isSeparator(""))
    }

    func testAnEntryWithOneTitleStillGetsIt() {
        let h476 = multilexico([("Diccionario Strong", "nombre de un israelita: Elisama.")], word: "Elishamá")
        XCTAssertEqual(multilexicoRules.titles(of: h476), ["Diccionario Strong"])
    }

    func testPronunciationAndUniqueCentredLinesTeachNothing() {
        // A Strong dictionary: a different whole-line bold pronunciation in every entry.
        let strong = (0..<40).map { #"<p><span style="color:#800080;">אָב</span></p><p><span style="color:#000080;font-weight:bold;">palabra\#($0)</span></p><p>definición \#($0): padre.</p>"# }
        XCTAssertTrue(Rules.learn(strong).isEmpty)
        // Biblia Comentada: a different centred «Capitulo N.» opening each note.
        let notes = (0..<40).map { #"<p style="text-align:center;"><span style="color:#0099CC;font-weight:bold;">Capitulo \#($0 + 1).</span></p><p>Texto de la nota \#($0).</p>"# }
        XCTAssertTrue(Rules.learn(notes).isEmpty)
    }

    func testTextBeforeTheFirstTitleIsKeptAndNothingIsLost() {
        let rules = multilexicoRules
        let raw = "<p>Texto de apertura.</p>" + multilexico([("Diccionario Strong", "uno."), ("Diccionario Tuggy", "dos.")], word: "Palabra")
        let parts = rules.parts(of: raw)
        XCTAssertEqual(parts.map(\.title), ["", "Diccionario Strong", "Diccionario Tuggy"])
        XCTAssertEqual(ESwordText.moduleFieldToPlain(parts[0].rawBody), "Texto de apertura.")
        // Titles and bodies together are the entry's own text: nothing dropped, nothing doubled.
        let words: (String) -> [String] = { $0.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) }
        let joined = parts.map { $0.title + " " + ESwordText.moduleFieldToPlain($0.rawBody) }.joined(separator: " ")
        XCTAssertEqual(words(joined), words(ESwordText.moduleFieldToPlain(raw)))
    }

    func testManyTitlesLoseNoText() {
        let rules = multilexicoRules
        let raw = multilexico((0..<60).map { ("Diccionario Strong", "cuerpo número \($0).") }, word: "Palabra")
        let parts = rules.parts(of: raw)
        XCTAssertEqual(parts.count, Rules.maxSections)
        let joined = parts.map { ESwordText.moduleFieldToPlain($0.rawBody) }.joined(separator: " ")
        XCTAssertTrue(joined.contains("cuerpo número 59."), "the rest stays in the last part")
    }

    func testDamagedTitlesAreRepairedLikeTheText() {
        let entries = (0..<40).map { i in
            multilexico([("Diccionario Chαvez", "definición \(i)"), ("Diccionario Strong", "uso \(i)")], word: "Palabra\(i)")
        }
        let rules = Rules.learn(entries)
        XCTAssertTrue(rules.texts.contains("Diccionario Chávez"), "\(rules.texts)")
        XCTAssertEqual(rules.titles(of: entries[0]), ["Diccionario Chávez", "Diccionario Strong"])
    }

    // MARK: - Review fixes (2026-11-19)

    private func words(_ text: String) -> [String] {
        text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// The cleaner decodes «&lt;» before it strips tags, so a stray «<» eats text up to the
    /// next «>». A section must read exactly as that part of the whole entry reads — the
    /// bold and italic tags its analysis took out go back in before it is cleaned.
    func testASectionReadsAsTheWholeEntryDoesEvenAfterAStrayLessThan() {
        let rules = multilexicoRules
        let title: (String) -> String = { #"<p><span style="font-weight:bold;text-decoration:underline ;">\#($0)</span></p>"# }
        let raw = title("Diccionario Strong")
            + #"<p>Etim. &lt; <i>agapaō</i>; véase <b>G25</b>. Significa amar mucho.</p><p><span style="color:#0099CC;">ἀγάπη</span></p>"#
            + title("Diccionario Tuggy") + "<p>uso común.</p>"
        let parts = rules.parts(of: raw)
        XCTAssertEqual(parts.map(\.title), ["Diccionario Strong", "Diccionario Tuggy"])
        let first = ESwordText.moduleFieldToPlain(parts[0].rawBody)
        XCTAssertTrue(first.contains("Significa amar mucho"), first)
        XCTAssertTrue(first.contains("G25"), first)
        let joined = parts.map { $0.title + " " + ESwordText.moduleFieldToPlain($0.rawBody) }.joined(separator: " ")
        XCTAssertEqual(words(joined), words(ESwordText.moduleFieldToPlain(raw)), "the same words as the whole entry")
    }

    /// Word-exported modules wrap a tag over two lines: it is still one tag.
    func testATagWrappedOverTwoLinesIsOneTag() {
        func entry(_ i: Int) -> String {
            "<p class=MsoNormal><b><span\nstyle='font-size:12.0pt'>Diccionario Strong</span></b></p><p class=MsoNormal>definición \(i).</p>"
                + "<p class=MsoNormal><b><span\nstyle='font-size:12.0pt'>Diccionario Tuggy</span></b></p><p class=MsoNormal>uso \(i).</p>"
        }
        let rules = Rules.learn((0..<40).map(entry))
        XCTAssertEqual(rules.texts, ["Diccionario Strong", "Diccionario Tuggy"])
        XCTAssertEqual(rules.titles(of: entry(7)), ["Diccionario Strong", "Diccionario Tuggy"])
        let headings = (0..<40).map { "<h2>Introducción <a\nname=\"sec\"></a></h2><p>Texto de la introducción \($0).</p><h2>Bibliografía</h2><p>Un libro \($0).</p>" }
        let parts = Rules.learn(headings).parts(of: headings[3])
        XCTAssertEqual(parts.map(\.title), ["Introducción", "Bibliografía"], "no markup leaks into a title")
        XCTAssertEqual(ESwordText.moduleFieldToPlain(parts[0].rawBody), "Texto de la introducción 3.")
    }

    func testAbuttingRunsAndInlineTagsDoNotGlueWords() {
        func author(_ a: String, _ w: String) -> String { "<p><b>\(a),</b><i>\(w)</i></p>" }
        let entries = (0..<40).map { author("San Agustín", "de civitate Dei, \($0)") + "<p>texto \($0)</p>" + author("Crisóstomo", "in Matthaeum") + "<p>más</p>" }
        let rules = Rules.learn(entries)
        XCTAssertEqual(rules.titles(of: entries[4]), ["San Agustín, de civitate Dei, 4", "Crisóstomo, in Matthaeum"])
        let noted = (0..<40).map { "<p><b>Diccionario Strong<sup>1</sup></b></p><p>texto \($0)</p><p><b>Diccionario Tuggy</b></p><p>más \($0)</p>" }
        XCTAssertEqual(Rules.learn(noted).titles(of: noted[0]), ["Diccionario Strong 1", "Diccionario Tuggy"])
    }

    /// Any well-formed entry: its titles and bodies together are its own words, in order.
    func testCuttingAnEntryNeverLosesOrMovesAWord() {
        let rules = multilexicoRules
        let fillers = [
            "<p>definición con <b>negrita</b> y <i>cursiva</i>.</p>", "<p>véase <num>G25</num>; cf. <ref>Jn 3:16</ref></p>",
            "<p>a &lt; b &amp; c &gt; d</p>", "<p><span style=\"color:#0099CC;\">ἀγάπη</span> amor</p>", "texto suelto<br />otra línea",
            "<p><span style=\"font-weight:bold;\">----</span></p>", "<p>1. primero; 2. segundo: fin.</p>", "<p><b>Nota:</b> texto normal</p>",
        ]
        let titles = ["Diccionario Strong", "Diccionario Tuggy", "Diccionario Chávez", "Diccionario Swanson"]
        var x: UInt64 = 0xD1B5_4A32_D192_ED03
        func next() -> Int {
            x ^= x << 13
            x ^= x >> 7
            x ^= x << 17
            return Int(truncatingIfNeeded: x >> 33)
        }
        var cut = 0
        for _ in 0..<400 {
            var raw = ""
            for _ in 0..<(2 + next() % 8) {
                if next() % 3 == 0 {
                    raw += #"<p><span style="font-weight:bold;text-decoration:underline ;">\#(titles[next() % titles.count])</span></p>"#
                } else {
                    raw += fillers[next() % fillers.count]
                }
            }
            raw += "<p>cierre.</p>"
            let parts = rules.parts(of: raw)
            guard !parts.isEmpty else { continue }
            cut += 1
            let joined = parts.map { $0.title + " " + ESwordText.moduleFieldToPlain($0.rawBody) }.joined(separator: " ")
            XCTAssertEqual(words(joined), words(ESwordText.moduleFieldToPlain(raw)), raw)
        }
        XCTAssertGreaterThan(cut, 200)
    }

    /// A very long entry is shown only in part: its last section says so, as its plain text does.
    func testATruncatedEntryEndsItsLastSectionWithAnEllipsis() {
        let rules = multilexicoRules
        let title: (String) -> String = { #"<p><span style="font-weight:bold;text-decoration:underline ;">\#($0)</span></p>"# }
        let raw = title("Diccionario Strong") + "<p>definición.</p>" + title("Diccionario Tuggy") + "<p>uso que sigue</p>"
        XCTAssertEqual(LexiconArticle.learnedSections(raw, rules: rules)?.map(\.plain), ["definición.", "uso que sigue"])
        XCTAssertEqual(LexiconArticle.learnedSections(raw, rules: rules, truncated: true)?.map(\.plain), ["definición.", "uso que sigue…"])
        let long = raw + String(repeating: "<p>palabra más.</p>", count: 12_000)
        XCTAssertGreaterThan(long.count, 200_000)
        let article = LexiconArticle.parse(long, rules: rules)
        XCTAssertEqual(article.sections.map(\.title), ["Diccionario Strong", "Diccionario Tuggy"])
        XCTAssertTrue(article.sections.last?.plain.hasSuffix("…") == true)
    }

    func testOddMarkupNeverCrashes() {
        let pieces = ["<p>", "</p>", "<b>", "</b>", "<i>", "</i>", "<br", "<br/>", "<hr>", "<span style=\"font-weight:bold\">", "</span>",
                      "<h2>", "</h2>", "Diccionario Strong", "texto", "αβγ", "é", "🙂", "&nbsp;", "&", "<", ">", "\n", "----", ":", ""]
        var x: UInt64 = 0x2545_F491_4F6C_DD1D
        func next() -> Int {
            x ^= x << 13
            x ^= x >> 7
            x ^= x << 17
            return Int(truncatingIfNeeded: x >> 33)
        }
        let rules = multilexicoRules
        for _ in 0..<2_000 {
            var raw = ""
            for _ in 0..<(1 + next() % 12) { raw += pieces[next() % pieces.count] }
            _ = rules.parts(of: raw)
            _ = Rules.learn([raw, raw, raw])
        }
        let huge = String(repeating: "<p><b>Diccionario Strong</b></p><p>texto</p>", count: 20_000)
        XCTAssertLessThanOrEqual(Rules.clipped(huge).count, Rules.maxEntryCharacters)
        _ = Rules.learn([huge])
    }

    func testSampleRowidsSpreadEvenly() {
        let ids = Rules.sampleRowids(lo: 1, hi: 14_198, want: 300)
        XCTAssertEqual(ids.count, 300)
        XCTAssertEqual(ids.first, 1)
        XCTAssertEqual(ids.last, 14_198)
        XCTAssertEqual(ids, ids.sorted())
        XCTAssertEqual(Rules.sampleRowids(lo: 5, hi: 9, want: 300), [5, 6, 7, 8, 9], "fewer rows than wanted")
        XCTAssertEqual(Rules.sampleRowids(lo: 7, hi: 7, want: 50), [7])
        XCTAssertEqual(Rules.sampleRowids(lo: 9, hi: 3, want: 50), [])
    }

    // MARK: - The store

    func testLearnedRulesAreKeptPerFileVersion() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("SectionTitleStore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("combinado.lexi").path
        let q = try DatabaseQueue(path: path)
        try await q.write { d in
            try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            for i in 0..<60 {
                let raw = self.multilexico([("Diccionario Strong", "definición \(i)"), ("Diccionario Tuggy", "uso \(i)")], word: "Palabra\(i)")
                try d.execute(sql: "INSERT INTO Lexicon VALUES (?, ?)", arguments: ["G\(i + 1)", raw])
            }
        }
        let store = SectionTitleStore(directory: dir)
        XCTAssertNil(store.known(for: path))
        let first = await store.learnIfNeeded(path: path, kind: .lexicon)
        XCTAssertEqual(first?.fresh, true)
        XCTAssertEqual(first?.rules.texts, ["Diccionario Strong", "Diccionario Tuggy"])
        let second = await store.learnIfNeeded(path: path, kind: .lexicon)
        XCTAssertEqual(second?.fresh, false, "learned once")
        // Another launch reads the file in Caches.
        XCTAssertEqual(SectionTitleStore(directory: dir).known(for: path)?.texts, ["Diccionario Strong", "Diccionario Tuggy"])
        // The module changes: learned again.
        try await q.write { try $0.execute(sql: "INSERT INTO Lexicon VALUES ('G999', 'nuevo')") }
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(120)], ofItemAtPath: path)
        XCTAssertNil(SectionTitleStore(directory: dir).known(for: path))
        // A corrupt file in Caches is ignored, not fatal.
        try Data("{no es json".utf8).write(to: dir.appendingPathComponent("section-titles.json"))
        XCTAssertNil(SectionTitleStore(directory: dir).known(for: path))
        // A module that cannot be read teaches nothing — and is not sampled again at every
        // lookup: for this session it simply has no titles.
        let absent = dir.appendingPathComponent("ausente.lexi").path
        let missing = await store.learnIfNeeded(path: absent, kind: .lexicon)
        XCTAssertNil(missing)
        XCTAssertEqual(store.known(for: absent), SectionTitleRules())
        // Two lookups while one learning is in flight both get the rules, and both as new.
        store.forget(path: path)
        async let one = store.learnIfNeeded(path: path, kind: .lexicon)
        async let two = store.learnIfNeeded(path: path, kind: .lexicon)
        let both = await [one, two]
        XCTAssertEqual(both.map { $0?.rules.texts.count }, [2, 2])
        XCTAssertEqual(both.compactMap { $0?.fresh }, [true, true], "whoever is on screen when it ends is redrawn")
    }
}
