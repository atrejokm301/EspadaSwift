import XCTest
import GRDB
@testable import Espada

/// Section titles a Bible stores inside its verses, cut out to be drawn as headings. Port of
/// the Mac's `bible_titles.rs` tests (2026-11-18), with the same verse strings, plus what the
/// iOS reader does with them: one word list per verse, so no tap position moves.
final class BibleTitlesTests: XCTestCase {
    typealias Kind = BibleTitles.Kind

    /// (kind, text) of every title of a verse, as a heading shows it.
    private func shown(_ raw: String, textLines: Bool = true) -> [String] {
        let spans = BibleTitles.find(raw, textLines: textLines)
        return BibleTitles.split(raw, spans: spans).titles.map { "\($0.kind.rawValue): \(ESwordText.headingPlain($0.raw))" }
    }

    private func words(_ raw: String) -> [String] {
        VerseTokenizer.tokenize(rawScripture: raw, verse: 1).filter(\.isTappableWord).map(\.text)
    }

    /// The titles' words and the verse's words, in place, are exactly the verse's words before:
    /// nothing dropped, nothing doubled, nothing moved — and the tokenizer can tell them apart.
    private func assertSameWords(_ raw: String, file: StaticString = #filePath, line: UInt = #line) {
        let spans = BibleTitles.find(raw, textLines: true)
        let marked = BibleTitles.marked(raw, spans: spans)
        XCTAssertEqual(
            marked.replacingOccurrences(of: BibleTitles.openMark, with: "").replacingOccurrences(of: BibleTitles.closeMark, with: ""),
            raw, "the marks are the only change", file: file, line: line
        )
        let tokens = VerseTokenizer.tokenize(rawScripture: marked, verse: 1, titleMarks: true)
        XCTAssertEqual(tokens.filter(\.isTappableWord).map(\.text), words(raw), "words moved: \(raw)", file: file, line: line)
        XCTAssertEqual(Set(tokens.map(\.id)).count, tokens.count, "token ids are unique", file: file, line: line)
        let cut = BibleTitles.split(raw, spans: spans)
        for (k, title) in cut.titles.enumerated() {
            XCTAssertEqual(
                tokens.titleTokens(k).filter(\.isTappableWord).map(\.text), words(title.raw),
                "title \(k) of: \(raw)", file: file, line: line
            )
        }
        XCTAssertEqual(tokens.verseBody.filter(\.isTappableWord).map(\.text), words(cut.body), "body of: \(raw)", file: file, line: line)
        for text in [ESwordText.toPlain(ESwordText.cleanToMarkers(cut.body)), ESwordText.readingRuns(from: cut.body).map(\.text).joined()] {
            XCTAssertFalse(text.contains("⟦") || text.contains("TTL"), "a mark reached the reader: \(text)", file: file, line: line)
        }
    }

    func testPlainTextTitlesBeforeAndAfter() {
        let gal31 = " \r\n\r\nEl Espíritu se recibe por la fe\r\n ¡Oh gálatas insensatos! ¿quién os fascinó?\r\n"
        XCTAssertEqual(shown(gal31), ["lead: El Espíritu se recibe por la fe"])
        let gal35 = " Aquel, pues, ¿lo hace por las obras de la ley, o por el oír con fe? \r\n\r\nEl pacto de Dios con Abraham\r\n"
        XCTAssertEqual(shown(gal35), ["next: El pacto de Dios con Abraham"])
        let ex1812 = " Y tomó Jetro, suegro de Moisés, holocaustos delante de Dios. \n\nNombramiento de jueces\n(Dt. 1.9-18)\n"
        XCTAssertEqual(shown(ex1812), ["next: Nombramiento de jueces", "next: (Dt. 1.9-18)"])
        let sam41 = " \n\nLos filisteos capturan el arca\n Y Samuel habló a todo Israel. \nPor aquel tiempo salió Israel a encontrar en batalla a los filisteos.\n"
        XCTAssertEqual(shown(sam41), ["lead: Los filisteos capturan el arca"])
        let ps119v9 = " \r\nBet\r\n¿Con qué limpiará el joven su camino? \r\nCon guardar tu palabra.\r\n"
        XCTAssertEqual(shown(ps119v9), ["lead: Bet"])
        let ps119v1 = " \r\n\r\nExcelencias de la ley de Dios\r\n\r\nAlef\r\nBienaventurados los perfectos de camino, \r\nLos que andan en la ley de Jehová.\r\n"
        XCTAssertEqual(shown(ps119v1), ["lead: Excelencias de la ley de Dios", "lead: Alef"])
        let ps23v1 = " \r\n\r\nJehová es mi pastor\r\nSalmo de David.\r\nJehová es mi pastor; nada me faltará.\r\n"
        XCTAssertEqual(shown(ps23v1), ["lead: Jehová es mi pastor", "lead: Salmo de David."])
        for raw in [gal31, gal35, ex1812, sam41, ps119v9, ps119v1, ps23v1] {
            assertSameWords(raw)
            XCTAssertEqual(shown(raw, textLines: false), [], "plain-text lines are read only when the chapter allows it")
        }
    }

    /// In Swift "\r\n" is one Character: the scan must work on bytes or every Windows-made
    /// module loses its titles.
    func testWindowsLineEndsGiveTheSameTitles() {
        let unix = " \n\nEl Espíritu se recibe por la fe\n ¡Oh gálatas insensatos!\n"
        let windows = unix.replacingOccurrences(of: "\n", with: "\r\n")
        XCTAssertEqual(shown(windows), shown(unix))
        XCTAssertEqual(shown(windows), ["lead: El Espíritu se recibe por la fe"])
    }

    func testPoetryAndSelahAreNotTitles() {
        // No leading line break: a psalm verse in two lines.
        XCTAssertEqual(shown(" En lugares de delicados pastos me hará descansar; \r\nJunto a aguas de reposo me pastoreará.\r\n"), [])
        XCTAssertEqual(shown("(Melodía de David.)\r\n Jehová es mi Pastor.  Nada me faltará. \r\n"), [])
        // A closing line of a stanza after a blank line ends in punctuation; «Selah» is one word.
        XCTAssertEqual(shown(" Muchos dicen de mi alma: \r\n\r\nNo hay para él salvación en Dios.\r\n"), [])
        XCTAssertEqual(shown(" Muchos dicen de mi alma: No hay salvación para él. \r\n\r\nSelah\r\n"), [])
        // HTML: «Selah» right-aligned AFTER the verse stays in the verse.
        XCTAssertEqual(shown("Muchos dicen de mi alma:</p> No hay salvación para él en Elohim.</p> <p align=\"right\"><i>Selah</i></p>"), [])
        // A verse that is only a title-like line is no title.
        XCTAssertEqual(shown("<p align=\"center\"><b>Solo esto</b></p>"), [])
    }

    func testHTMLTitles() {
        let rvr = "<p align=\"center\"><span style=\"font-weight:bold;\">El pacto de Dios con Abraham</span></p> Así Abraham creyó a Dios, y le fue contado por justicia.<span style=\"color:#804DB3;\"><sup>a</sup></span>"
        XCTAssertEqual(shown(rvr), ["lead: El pacto de Dios con Abraham"])
        let dhh = "<p align=\"center\"><b>2. Dios nos hace libres por la fe (3.1—5.12)</b><br/><i><b>La experiencia cristiana del Espíritu</b></i></p> ¡Gálatas, duros para entender!"
        let got = shown(dhh)
        XCTAssertEqual(got.count, 1)
        XCTAssertTrue(got.first?.hasPrefix("lead: 2. Dios nos hace libres") == true && got.first?.hasSuffix("del Espíritu") == true, "\(got)")
        let psalm = "&nbsp;</p><p style=\"text-align:center;\"><i>Salmo de David.</i><br /> Jehová es mi pastor; nada me faltará."
        XCTAssertEqual(shown(psalm), ["minor: Salmo de David."])
        let btih = "<p style=\"text-align:center;font-weight:bold;\">II.— SALVADOS POR LA GRACIA</p><p style=\"text-align:center;font-weight:bold;\">Salvados por la fe</p> Gálatas, ¿cómo son tan insensatos?"
        XCTAssertEqual(shown(btih).count, 2)
        // Italic poetry (RVR1960x, rv60) is no title; an italic psalm title before plain text is.
        XCTAssertEqual(shown("<span style=\"font-style:italic;\">Si siete veces será vengado Caín,</span></p><span style=\"font-style:italic;\">Lamec en verdad setenta veces siete lo será.</span>"), [])
        XCTAssertEqual(shown("<i>Bienaventurados los perfectos de camino,</i> </p><p lang=\"en-US\" style=\"\"> <i>Los que andan en la ley de Jehová.</i>"), [])
        XCTAssertEqual(shown("<i>Bendito el varón que confía en Jehová.</i><br/><i>Y cuya confianza es Jehová.</i>"), [])
        let gen51 = "<p align=\"center\"><span style=\"font-weight:bold;\">Los descendientes de Adán</span></p><p align=\"center\">(1 Cr.1.1–4)</p> Este es el libro de las generaciones de Adán."
        XCTAssertEqual(shown(gen51), ["lead: Los descendientes de Adán", "minor: (1 Cr.1.1–4)"])
        // A bold first word inside the verse is not a title.
        XCTAssertEqual(shown("<b>Jehová</b> es mi pastor; nada me faltará."), [])
        for raw in [rvr, dhh, psalm, btih, gen51] {
            assertSameWords(raw)
        }
    }

    func testRTFTitlesBeforeAndAfter() {
        let gal = " \\par {\\b 2. Dios nos hace libres por la fe}\\par {\\b\\i La experiencia cristiana del Espíritu}\\par ¡Gálatas insensatos!, ¿quién os embrujó?{\\cf2\\super [a]}\r "
        XCTAssertEqual(shown(gal), ["lead: 2. Dios nos hace libres por la fe", "lead: La experiencia cristiana del Espíritu"])
        let mat = "hasta el nacimiento del Mesías.{\\cf2\\super [h]}\\par \\par {\\b\\i Nacimento de Jesús}"
        XCTAssertEqual(shown(mat), ["next: Nacimento de Jesús"])
        let gal31 = " \\par \\par {\\qc \\b El Espíritu se recibe por la fe\\par}  ¡Oh gálatas insensatos! ¿quién os fascinó?\r "
        XCTAssertEqual(shown(gal31), ["lead: El Espíritu se recibe por la fe"])
        let gal35 = " Aquel, pues, ¿lo hace por las obras de la ley, o por el oír con fe? \\par \\par {\\qc \\b El pacto de Dios con Abraham\\par}\r "
        XCTAssertEqual(shown(gal35), ["next: El pacto de Dios con Abraham"])
        let ex1812 = " Y tomó Jetro, suegro de Moisés, holocaustos delante de Dios. \\par \\par {\\qc \\b Nombramiento de jueces\\par (Dt. 1.9-18)\\par}\r "
        XCTAssertEqual(shown(ex1812), ["next: Nombramiento de jueces (Dt. 1.9-18)"])
        let gal36 = " Así Abraham creyó a Dios, y le fue contado por justicia.{\\super\\cf6 (A)}\r "
        XCTAssertEqual(shown(gal36), [])
        for raw in [gal, mat, gal31, gal35, ex1812, gal36] {
            assertSameWords(raw)
        }
    }

    func testSplitKeepsEveryByteOutsideTheTitles() {
        let raw = "<p align=\"center\"><b>Título</b></p> Verso."
        let cut = BibleTitles.split(raw, spans: BibleTitles.find(raw, textLines: true))
        XCTAssertEqual(cut.titles.count, 1)
        XCTAssertEqual((cut.titles.first?.raw ?? "") + cut.body, raw)
        let plain = "Así Abraham creyó."
        XCTAssertEqual(BibleTitles.find(plain, textLines: true), [])
        XCTAssertEqual(BibleTitles.split(plain, spans: []).body, plain)
        XCTAssertEqual(BibleTitles.marked(plain, spans: []), plain)
    }

    func testTheParallelPassageLineIsRecognised() {
        XCTAssertTrue(BibleTitles.isParallelPassage("(1 Cr.1.1–4)"))
        XCTAssertTrue(BibleTitles.isParallelPassage(" (Mr. 13.24-37; Lc. 21.25-36) "))
        XCTAssertFalse(BibleTitles.isParallelPassage("La creación"))
        XCTAssertFalse(BibleTitles.isParallelPassage("(uno) (dos)"))
    }

    /// Text that is cut, unbalanced or odd never traps and never yields a span out of bounds.
    func testOddTextNeverCrashes() {
        let parts = [
            "<p", "<p align=\"center\">", "<b>", "</b>", "</p>", "<br", "<br/>", "<i>", "</i>", "<span style=\"font-weight:bold\">",
            "{", "}", "{\\b ", "\\par", "\\par ", "\\pard", "{\\qc \\b ", "\r\n", "\n", "\r", " ", "\u{a0}", "Título", "él", "ñ", "🙂",
            "«", "¿", "&nbsp;", "&aacute;", "&", "<", ">", "\\", "Verso del día.", "(Dt. 1.9-18)", "אָב", "ἀγάπη", "",
        ]
        var x: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> Int {
            x ^= x << 13
            x ^= x >> 7
            x ^= x << 17
            return Int(truncatingIfNeeded: x >> 33)
        }
        for _ in 0..<3_000 {
            var raw = ""
            for _ in 0..<(1 + next() % 9) { raw += parts[next() % parts.count] }
            for textLines in [true, false] {
                let spans = BibleTitles.find(raw, textLines: textLines)
                var at = 0
                for span in spans {
                    XCTAssertTrue(span.start >= at && span.end > span.start && span.end <= raw.utf8.count, "span out of order in: \(raw)")
                    at = span.end
                }
                let cut = BibleTitles.split(raw, spans: spans)
                XCTAssertEqual(cut.titles.reduce(0) { $0 + $1.raw.utf8.count } + cut.body.utf8.count, raw.utf8.count, raw)
                _ = VerseTokenizer.tokenize(rawScripture: BibleTitles.marked(raw, spans: spans), verse: 1, titleMarks: true)
            }
        }
        let long = " \n\n" + String(repeating: "palabra ", count: 20_000) + "\nVerso.\n"
        XCTAssertEqual(BibleTitles.find(long, textLines: true), [], "a 160 000-character line is no title")
    }

    // MARK: - A chapter

    private func rows(_ cells: [String]) -> [VerseRow] {
        ModuleStore.verseRows(cells.enumerated().map { (verse: $0.offset + 1, scripture: $0.element) })
    }

    func testAChapterCarriesItsTitlesBesideTheVerses() {
        let chapter = rows([
            " \r\n\r\nEl Espíritu se recibe por la fe\r\n ¡Oh gálatas insensatos!\r\n",
            " Esto solo quiero saber de vosotros.\r\n",
            " Aquel, pues, ¿lo hace por el oír con fe? \r\n\r\nEl pacto de Dios con Abraham\r\n",
            " Así Abraham creyó a Dios.\r\n",
            " Sabed, por tanto, que los que son de fe. \r\n\r\nLa ley y la promesa\r\n",
        ])
        XCTAssertEqual(chapter[0].headings.map(\.plain), ["El Espíritu se recibe por la fe"])
        XCTAssertEqual(chapter[0].plain, "¡Oh gálatas insensatos!")
        XCTAssertEqual(chapter[1].headings, [])
        XCTAssertNil(chapter[1].markedRaw)
        XCTAssertEqual(chapter[1].body, chapter[1].raw)
        // A title stored at the end of verse 3 is drawn above verse 4…
        XCTAssertEqual(chapter[2].headings, [])
        XCTAssertFalse(chapter[2].plain.contains("pacto"), chapter[2].plain)
        XCTAssertEqual(chapter[2].titles.map(\.kind), [.next])
        XCTAssertEqual(chapter[3].headings.map(\.plain), ["El pacto de Dios con Abraham"])
        XCTAssertEqual(chapter[3].headings.first?.verse, 3, "it still belongs to the verse that stores it")
        XCTAssertEqual(chapter[3].plain, "Así Abraham creyó a Dios.")
        // …and the last verse's closes the chapter instead of being lost.
        XCTAssertEqual(chapter[4].trailing.map(\.plain), ["La ley y la promesa"])
        XCTAssertEqual(chapter.dropLast().flatMap(\.trailing), [])
        for row in chapter {
            XCTAssertEqual(row.raw.isEmpty, false)
            XCTAssertFalse(row.plain.contains("⟦"), row.plain)
        }
        // Every row keeps its whole cell for the twin and the interlinear.
        XCTAssertTrue(chapter[2].raw.contains("El pacto de Dios con Abraham"))
    }

    func testOwnTitlesComeAfterTheOnesCarriedOver() {
        let chapter = rows([
            " Primer versículo. \n\nTítulo para el segundo\n",
            "<p align=\"center\"><b>Título propio</b></p><p align=\"center\">(Mr. 1.1-8)</p> Segundo versículo.",
        ])
        XCTAssertEqual(chapter[1].headings.map(\.plain), ["Título para el segundo", "Título propio", "(Mr. 1.1-8)"])
        XCTAssertEqual(chapter[1].headings.map(\.isMinor), [false, false, true])
        XCTAssertEqual(chapter[1].headings.map(\.verse), [1, 2, 2])
    }

    /// A module that opens every verse on a new line has no titles in those lines.
    func testEveryVerseOnANewLineHasNoTextTitles() {
        let cells = (1...10).map { " \nVersículo número \($0)\n y su segunda línea.\n" }
        XCTAssertFalse(BibleTitles.chapterReadsTextTitles(cells))
        let chapter = rows(cells)
        XCTAssertEqual(chapter.flatMap(\.titles), [])
        XCTAssertTrue(chapter[2].plain.hasPrefix("Versículo número 3"), chapter[2].plain)
        // Three such verses, or up to two in five, are still titles.
        let few = (1...10).map { $0 <= 4 ? " \nTítulo \($0)\n Texto del versículo.\n" : " Texto del versículo \($0).\n" }
        XCTAssertTrue(BibleTitles.chapterReadsTextTitles(few), "4 of 10")
        let many = (1...10).map { $0 <= 5 ? " \nTítulo \($0)\n Texto del versículo.\n" : " Texto del versículo \($0).\n" }
        XCTAssertFalse(BibleTitles.chapterReadsTextTitles(many), "5 of 10")
        XCTAssertTrue(BibleTitles.chapterReadsTextTitles(Array(many.prefix(3))), "3 leads are always read")
        // HTML and RTF verses never count as plain-text leads.
        let html = (1...10).map { "<p align=\"center\"><b>Título \($0)</b></p> Texto." }
        XCTAssertTrue(BibleTitles.chapterReadsTextTitles(html))
        XCTAssertEqual(rows(html).map(\.headings.count), Array(repeating: 1, count: 10))
    }

    func testAHugeVerseKeepsItsOldPath() {
        let huge = " \n\nTítulo\n " + String(repeating: "palabra ", count: 2_000)
        let chapter = rows([huge])
        XCTAssertEqual(chapter[0].titles, [])
        XCTAssertTrue(chapter[0].plain.hasSuffix("…"))
    }

    func testTitleWordsOfATaggedBibleKeepTheirStrongNumbers() {
        // 01RVR1960+ Ps 23:1: the title's words are tagged too.
        let raw = "<p align=\"center\"><b>Salmo <sup><tvm>NCMSC</tvm></sup> <sup><num>H4210</num></sup> de David <sup><tvm>NPMSA</tvm></sup> <sup><num>H1732</num></sup>.</b></p> Jehová <sup><tvm>NPMSA</tvm></sup> <sup><num>H3068</num></sup> es mi pastor <sup><tvm>VaAMSC</tvm></sup> <sup><num>H7462</num></sup>;"
        let row = rows([raw])[0]
        XCTAssertEqual(row.headings.map(\.plain), ["Salmo de David."], "a heading shows no Strong numbers")
        let tokens = VerseTokenizer.tokenize(rawScripture: row.markedRaw ?? "", verse: 1, titleMarks: true)
        let title = tokens.titleTokens(0)
        XCTAssertEqual(title.first(where: { $0.text == "Salmo" })?.strongCodes, ["H4210"])
        XCTAssertEqual(title.first(where: { $0.text == "David" })?.strongCodes, ["H1732"])
        XCTAssertEqual(tokens.verseBody.first(where: { $0.text == "Jehová" })?.strongCodes, ["H3068"])
        XCTAssertNil(tokens.verseBody.first?.titleIndex)
        XCTAssertNotEqual(tokens.verseBody.first?.kind, .whitespace)
        XCTAssertEqual(tokens.titleTokens(7), [])
    }

    func test_heading_keepsItsStops_whereverItsNumbersStand() {
        // The stop went with the number before it: «dijo» for «dijo:».
        XCTAssertEqual(ESwordText.headingPlain("dijo <num>H559</num>: luz"), "dijo: luz")
        XCTAssertEqual(ESwordText.headingPlain("dijo <sup><num>H559</num></sup>: luz"), "dijo: luz")
        XCTAssertEqual(ESwordText.headingPlain("dijo <sup><num>H559</num></sup> <sup><num>H3068</num></sup>:"), "dijo:")
        XCTAssertEqual(ESwordText.headingPlain("¿Quién <num>G5101</num> (<num>G1</num>)?"), "¿Quién?")
    }

    // MARK: - Review fixes (2026-11-19)

    /// A module's own text may contain the very characters used as title marks: they are
    /// its text, never marks, and such a verse is never cut.
    func testModuleTextCannotForgeTheTitleMarks() {
        let forged = "Antes \(BibleTitles.openMark) esto no es un título \(BibleTitles.closeMark) y después."
        let row = rows([forged, "<p align=\"center\"><b>Título</b></p> \(BibleTitles.openMark) Verso."])
        XCTAssertNil(row[0].markedRaw)
        XCTAssertEqual(row[0].titles, [])
        XCTAssertEqual(row[1].titles, [], "a verse that carries the marks is never cut")
        let tokens = VerseTokenizer.tokenize(rawScripture: forged, verse: 1)
        XCTAssertTrue(tokens.allSatisfy { $0.titleIndex == nil }, "no word is hidden as a title word")
        let words = tokens.verseBody.filter(\.isTappableWord).map(\.text)
        XCTAssertTrue(words.contains("después") && words.contains("título") && words.contains("Antes"), "\(words)")
    }

    /// A cross-reference in a title (or a verse) is drawn as its text in study mode, not as
    /// the «⟦REF:…⟧» marker.
    func testACrossReferenceIsDrawnAsItsText() {
        let raw = "<p align=\"center\"><b>Predicación de Juan</b></p><p align=\"center\">(<ref>Mr 1:1-8</ref>)</p> En aquellos días vino Juan; véase <ref>Is 40:3</ref>."
        let row = rows([raw])[0]
        XCTAssertEqual(row.headings.map(\.plain), ["Predicación de Juan", "(Mr 1:1-8)"])
        let tokens = VerseTokenizer.tokenize(rawScripture: row.markedRaw ?? "", verse: 1, titleMarks: true)
        let all = tokens.map(\.text).joined()
        XCTAssertFalse(all.contains("⟦") || all.contains("REF"), all)
        XCTAssertEqual(tokens.titleTokens(1).filter(\.isTappableWord).map(\.text), ["Mr"])
        XCTAssertTrue(tokens.verseBody.map(\.text).joined().contains("Is 40:3"), all)
    }

    /// Cut from its title group, the verse alone may no longer look like RTF: it is still
    /// cleaned as the RTF it came from, the same in reading and in study mode.
    func testAnRTFVerseIsCleanedTheSameWithOrWithoutItsTitle() {
        let raw = "{\\qc \\b La creación\\par} En el principio\\super 1\\nosupersub  creó Dios."
        let row = rows([raw])[0]
        XCTAssertEqual(row.headings.map(\.plain), ["La creación"])
        XCTAssertTrue(row.bodyIsRTF)
        XCTAssertEqual(row.plain, "En el principio creó Dios.", "quoted, the verse has its words only")
        let drawn = ESwordText.readingRuns(from: row.body, rtfCell: row.bodyIsRTF)
        XCTAssertEqual(drawn.filter { $0.kind == .text }.map(\.text).joined(), "En el principio creó Dios.")
        XCTAssertEqual(drawn.filter { $0.kind == .note }.map(\.text), ["1"], "drawn, the raised number is a mark on its word")
        let study = VerseTokenizer.tokenize(rawScripture: row.markedRaw ?? "", verse: 1, titleMarks: true)
        XCTAssertFalse(study.map(\.text).joined().contains("\\"))
        XCTAssertFalse(study.verseBody.contains { $0.text == "super" }, "no control word becomes a word")
    }

    // MARK: - The tagged twin

    func testATitleWordTapStillReachesTheTwin() {
        let reading = "<p style=\"text-align:center;\"><i>Salmo de David.</i> <br /> Jehová es mi pastor; nada me faltará."
        let twin = "<p align=\"center\"><b>Salmo <tvm>NCMSC</tvm> <num>H4210</num> de David <tvm>NPMSA</tvm> <num>H1732</num>.</b></p> Jehová <tvm>NPMSA</tvm> <num>H3068</num> es mi pastor <tvm>VaAMSC</tvm> <num>H7462</num>; nada me faltará."
        let marked = BibleTitles.marked(reading, spans: BibleTitles.find(reading, textLines: true))
        let tokens = VerseTokenizer.tokenize(rawScripture: marked, verse: 1, titleMarks: true)
        let list = tokens.filter(\.isTappableWord).map(\.text)
        XCTAssertEqual(list, ["Salmo", "de", "David", "Jehová", "es", "mi", "pastor", "nada", "me", "faltará"])
        XCTAssertEqual(TaggedTwin.codesForTap(readingWords: list, wordIndex: 2, twinRaw: twin), ["H1732"], "«David», a title word")
        XCTAssertEqual(TaggedTwin.codesForTap(readingWords: list, wordIndex: 6, twinRaw: twin), ["H7462"], "«pastor»")
    }

    /// A heading the twin does not have sinks a short verse under the overlap bar: the verse's
    /// own words are then aligned alone.
    func testAVerseUnderAHeadingTheTwinLacksKeepsItsTwin() {
        let reading = " \n\nUn título muy largo que el otro módulo no trae consigo\n Dios es amor.\n"
        let twin = "Dios <tvm>N</tvm> <num>G2316</num> es amor <tvm>N</tvm> <num>G26</num>."
        let marked = BibleTitles.marked(reading, spans: BibleTitles.find(reading, textLines: true))
        let tokens = VerseTokenizer.tokenize(rawScripture: marked, verse: 1, titleMarks: true)
        let list = tokens.filter(\.isTappableWord).map(\.text)
        let amor = list.count - 1
        XCTAssertNil(TaggedTwin.codesForTap(readingWords: list, wordIndex: amor, twinRaw: twin), "the whole verse does not line up")
        XCTAssertEqual(StudySession.bodyOnlyTwinCodes(tokens: tokens, wordIndex: amor, twinRaw: twin), ["G26"])
        XCTAssertNil(StudySession.bodyOnlyTwinCodes(tokens: tokens, wordIndex: 0, twinRaw: twin), "a title word is never guessed")
        let untitled = VerseTokenizer.tokenize(rawScripture: "Dios es amor.", verse: 1)
        XCTAssertNil(StudySession.bodyOnlyTwinCodes(tokens: untitled, wordIndex: 2, twinRaw: twin), "only a second try for verses with titles")
    }
}
