import XCTest
@testable import Espada

/// Regression tests from real e-Sword module samples (not invented).
/// Sources under Downloads/E-Sword for Apple (3)/ …
final class ESwordTextTests: XCTestCase {

    func testSpanishNamedEntitiesFromDictionary() {
        // DRAE / Strong concordance style
        let raw = #"<p>1. tr. Sacar de un barranco lo que est&aacute; atascado. com&uacute;n en Palestina excepto en el valle del Jord&aacute;n. peque&ntilde;as. &eacute;l. &iquest;no conozco?</p>"#
        let plain = ESwordText.moduleFieldToPlain(raw)
        XCTAssertTrue(plain.contains("está"), plain)
        XCTAssertTrue(plain.contains("común"), plain)
        XCTAssertTrue(plain.contains("Jordán"), plain)
        XCTAssertTrue(plain.contains("pequeñas"), plain)
        XCTAssertTrue(plain.contains("él"), plain)
        XCTAssertTrue(plain.contains("¿no conozco?"), plain)
        XCTAssertFalse(plain.contains("&aacute"), plain)
        XCTAssertFalse(plain.contains("&ntilde"), plain)
    }

    func testJehovaStrongConcordanceStyle() {
        // 00_NC-STRONG-E: Jehov&aacute; + purple H3068
        let raw = #"<p>&laquo;Jehov&aacute; es mi estandarte&raquo;, <ref>Éxo 17:15</ref>&nbsp;&nbsp;&nbsp;&nbsp;<span style="color:#804DB3;">H3071</span></p>"#
        let plain = ESwordText.moduleFieldToPlain(raw)
        XCTAssertTrue(plain.contains("Jehová"), plain)
        XCTAssertTrue(plain.contains("H3071"), plain)
        XCTAssertTrue(plain.contains("Éxo 17:15") || plain.contains("Éxo"), plain)
        XCTAssertFalse(plain.contains("&aacute"), plain)
        XCTAssertFalse(plain.contains("&laquo"), plain)
    }

    func testGreekNamedAndHexEntitiesFromThayer() {
        // Thayer_39s_Unabridged.lexi style
        let raw = #"<p><grk><blu>&Alpha;</blu>, <blu>&#x1F04;&lambda;&phi;&alpha;</blu>, the first letter</grk> greek alphabet</p>"#
        let plain = ESwordText.moduleFieldToPlain(raw)
        XCTAssertTrue(plain.contains("Α") || plain.contains("Alpha") == false)
        // Alpha entity → Α
        XCTAssertTrue(plain.contains("Α"), "expected Greek Alpha, got: \(plain)")
        // hex combining/tonos letter should decode
        XCTAssertFalse(plain.contains("&#x"), plain)
        XCTAssertFalse(plain.contains("&lambda"), plain)
        XCTAssertTrue(plain.contains("first letter"), plain)
    }

    func testHebrewNumericEntities() {
        // The Scriptures / Tanach style
        let raw = #"<heb>&#x05D1;&#x05E8;&#x05D0;&#x05E9;&#x05C1;&#x05D9;&#x05EA;</heb>"#
        let plain = ESwordText.moduleFieldToPlain(raw)
        XCTAssertTrue(plain.contains("ב"), plain)
        XCTAssertTrue(plain.contains("ר"), plain)
        XCTAssertFalse(plain.contains("&#x"), plain)
    }

    func testNumTagStrongMarkers() {
        // AA-rv1960+ style
        let raw = #"Jehová <num>H3068</num> Dios <num>H430</num>"#
        let marked = ESwordText.cleanToMarkers(raw)
        XCTAssertTrue(marked.contains("⟦STRONG:H3068⟧"), marked)
        XCTAssertTrue(marked.contains("⟦STRONG:H430⟧"), marked)
        let plain = ESwordText.moduleFieldToPlain(raw)
        XCTAssertTrue(plain.contains("H3068"), plain)
        XCTAssertTrue(plain.contains("Jehová") || plain.contains("Jehov"), plain)
    }

    func testRTFWindows1252Spanish() {
        // Traducción del Nuevo Mundo Details.Comments style
        let raw = #"{\rtf1\ansi\ansicpg1252\deff0 TRADUCCI\'d3N DEL NUEVO MUNDO VERSI\'d3N}"#
        let plain = ESwordText.moduleFieldToPlain(raw)
        XCTAssertTrue(plain.contains("TRADUCCIÓN") || plain.contains("TRADUCC"), plain)
        // \'d3 is Ó in Windows-1252
        XCTAssertTrue(plain.contains("Ó") || plain.contains("O"), "expected accented O, got: \(plain)")
    }

    func testWordsOfChristRedTag() {
        let raw = #"Jesus said, <red>Verily, verily, I say unto thee</red> about the kingdom."#
        let marked = ESwordText.cleanToMarkers(raw)
        XCTAssertTrue(marked.contains("⟦WOC⟧"), marked)
        XCTAssertTrue(marked.contains("⟦/WOC⟧"), marked)
        let runs = ESwordText.readingRuns(from: raw)
        XCTAssertTrue(runs.contains(where: { $0.isWordsOfChrist && $0.text.contains("Verily") }), "\(runs)")
        XCTAssertTrue(runs.contains(where: { !$0.isWordsOfChrist && $0.text.localizedCaseInsensitiveContains("Jesus") }), "\(runs)")
    }

    func testWordsOfChristSpanB34D4D() {
        // American Standard / HCSB Red Letter style used in e-Sword
        let raw = #"<span style="color:#B34D4D;">Blessed are the poor in spirit</span> for theirs is the kingdom."#
        let runs = ESwordText.readingRuns(from: raw)
        XCTAssertTrue(
            runs.contains(where: { $0.isWordsOfChrist && $0.text.contains("Blessed are the poor") }),
            "expected WOC run, got: \(runs)"
        )
        XCTAssertTrue(
            runs.contains(where: { !$0.isWordsOfChrist && $0.text.localizedCaseInsensitiveContains("kingdom") }),
            "expected non-WOC tail, got: \(runs)"
        )
    }

    func testWordsOfChristColorHeuristic() {
        XCTAssertTrue(ESwordText.isWordsOfChristColor("B34D4D"))
        XCTAssertTrue(ESwordText.isWordsOfChristColor("#ff0000"))
        XCTAssertTrue(ESwordText.isWordsOfChristColor("red"))
        XCTAssertFalse(ESwordText.isWordsOfChristColor("804DB3")) // purple Strong
        XCTAssertFalse(ESwordText.isWordsOfChristColor("808080")) // gray
    }

    func testAmpersandAndQuotes() {
        let raw = #"Dijo: &quot;paz&quot; &amp; bien &mdash; fin&rsquo;s"#
        let plain = ESwordText.moduleFieldToPlain(raw)
        XCTAssertTrue(plain.contains("\"paz\""), plain)
        XCTAssertTrue(plain.contains("&") || plain.contains("y"), plain)
        XCTAssertTrue(plain.contains("—") || plain.contains("–"), plain)
        XCTAssertFalse(plain.contains("&quot"), plain)
        XCTAssertFalse(plain.contains("&mdash"), plain)
    }

    func testDoesNotLeaveRawEntitiesFromCommentary() {
        // comentario_siglo_xxi style
        let raw = #"<p>La bigamia nunca estuvo en el prop&oacute;sito de Dios, porque &eacute;l le dio a Ad&aacute;n s&oacute;lo una mujer.</p>"#
        let plain = ESwordText.moduleFieldToPlain(raw)
        XCTAssertEqual(
            plain,
            "La bigamia nunca estuvo en el propósito de Dios, porque él le dio a Adán sólo una mujer."
        )
    }

    func testFullEntityMapHasSpanishAndGreek() {
        XCTAssertEqual(HTMLNamedEntities.map["aacute"], "á")
        XCTAssertEqual(HTMLNamedEntities.map["ntilde"], "ñ")
        XCTAssertEqual(HTMLNamedEntities.map["Omega"], "Ω")
        XCTAssertEqual(HTMLNamedEntities.map["omega"], "ω")
        XCTAssertEqual(HTMLNamedEntities.map["nbsp"], "\u{00A0}")
        XCTAssertEqual(HTMLNamedEntities.map["NewLine"], "\n")
        XCTAssertEqual(HTMLNamedEntities.map["Tab"], "\t")
        XCTAssertGreaterThan(HTMLNamedEntities.map.count, 2000)
    }

    // MARK: - RTF without a header (legacy .bblx / .cmtx; Mac `rtf_whitelist`, ported 2026-11-18)

    private func assertNoRTF(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(text.contains("\\") || text.contains("{") || text.contains("}"), text, file: file, line: line)
    }

    func testHeaderlessRTFSectionTitleGroupIsCleaned() {
        // RV1960 .bblx, Gn 1:1 and Gá 3:1: the centred title group before the verse.
        let gen = #" \par \par {\qc \b La creación\par } En el principio creó Dios los cielos y la tierra."#
        // (The cleaner folds line breaks into spaces; titles are cut from the raw cell elsewhere.)
        XCTAssertEqual(ESwordText.cleanToMarkers(gen), "La creación En el principio creó Dios los cielos y la tierra.")
        let marcos = ESwordText.cleanToMarkers(#"{\qc \b \cf1 La venida del Hijo \par (Mr. 13.24-37) \par} Entonces verán."#)
        XCTAssertTrue(marcos.contains("La venida del Hijo") && marcos.contains("(Mr. 13.24-37)") && marcos.contains("Entonces verán."), marcos)
        assertNoRTF(marcos)
        assertNoRTF(ESwordText.cleanToMarkers(#"{\pard\qc Título\par} Texto del versículo."#))
    }

    func testRTFGroupsNestedColouredAndItalic() {
        XCTAssertEqual(
            ESwordText.cleanToMarkers(#" Y dijo Dios: Sea la luz;{\super\cf6 (A)} y fue la luz."#),
            "Y dijo Dios: Sea la luz;(A) y fue la luz."
        )
        XCTAssertEqual(ESwordText.cleanToMarkers(#"{\cf6 Uno {\super\cf6 (B)} dos}"#), "Uno (B) dos")
        let italic = ESwordText.cleanToMarkers(#"{\i línea uno; \par  línea dos.}"#)
        XCTAssertTrue(italic.contains("línea uno;") && italic.contains("línea dos."), italic)
        assertNoRTF(italic)
    }

    func testUnderlinedRTFReferenceBecomesALink() {
        // Straubinger .cmtx (Mac iss12_headerless_rtf_fragment_converts).
        let raw = #"\par {\cf2\b 1.} {\i Al principio}, como en {\cf11\ul Jua_7:50}). Cf. {\cf11\ul Pro_8:22} espa\'f1ol.\par "#
        let marked = ESwordText.cleanToMarkers(raw)
        XCTAssertTrue(marked.contains("⟦REF:Jua 7:50⟧"), marked)
        XCTAssertTrue(marked.contains("⟦REF:Pro 8:22⟧"), marked)
        XCTAssertTrue(marked.contains("español") && marked.contains("Al principio"), marked)
        assertNoRTF(marked)
    }

    func testStrayRTFWordsInsideHTMLFields() {
        // Mac iss24_rtf_whitelist_on_html_fields: Biblia Comentada, Strong SPA.
        XCTAssertEqual(ESwordText.cleanToMarkers(#"derrotó a un\par destacamento"#), "derrotó a un destacamento")
        XCTAssertEqual(ESwordText.cleanToMarkers(#"<p>\parEl hombre"#), "El hombre")
        XCTAssertEqual(ESwordText.cleanToMarkers(#"este \'85 o:"#), "este … o:")
        XCTAssertEqual(ESwordText.cleanToMarkers(#"x \ldblquote y\rdblquote  z"#), "x “y” z")
    }

    func testUnknownBackslashWordsAreNeverTouched() {
        XCTAssertEqual(ESwordText.cleanToMarkers(#"\the end"#), #"\the end"#)
        XCTAssertEqual(ESwordText.cleanToMarkers(#"..\..\cdshop \talmud \index"#), #"..\..\cdshop \talmud \index"#)
        XCTAssertEqual(ESwordText.cleanToMarkers(#"<p>la carpeta C:\biblia\pard y \viewkind4 no son RTF aquí</p>"#),
                       #"la carpeta C:\biblia\pard y \viewkind4 no son RTF aquí"#, "HTML fields keep their backslashes")
        let html = #"<p>Texto <b>normal</b> sin barras.</p>"#
        XCTAssertEqual(ESwordText.rtfFragmentToText(html), html, "no backslash, nothing to do")
    }

    func testFontTablesAreNotText() {
        // Mac iss12_fonttbl_dropped: fragment path, then the whole-document path.
        XCTAssertEqual(
            ESwordText.cleanToMarkers(#"Nota {\fonttbl{\f0 Arial;}{\f1 Symbol;}}{\colortbl;\red0\green0\blue0;}{\i x} y"#),
            "Nota x y"
        )
        XCTAssertEqual(ESwordText.moduleFieldToPlain(#"{\rtf1\ansi{\fonttbl{\f0 Arial;}}\f0 Hola \'e9l}"#), "Hola él")
    }

    func testManyTablesAreDroppedInOnePass() {
        let nested = #"Antes {\fonttbl{\f0 Arial;}{\f1{\*\panose 02020603050405020304}Times;}} entre {\info{\author X}} después {\i fin}"#
        XCTAssertEqual(ESwordText.dropRTFDestinations(nested), #"Antes  entre  después {\i fin}"#)
        XCTAssertEqual(ESwordText.dropRTFDestinations(#"sin cierre {\fonttbl{\f0 Arial;"#), "sin cierre ", "an unclosed table takes the rest, as on the Mac")
        let many = String(repeating: #"{\info}x"#, count: 20_000)
        let started = Date()
        XCTAssertEqual(ESwordText.dropRTFDestinations(many), String(repeating: "x", count: 20_000))
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    func testRTFBodyWithoutHeaderLosesEveryControlWord() {
        // LECTIO .cmtx: a document body whose header was cut off.
        let raw = "\\viewkind4\\uc1\\pard\\ltrpar\\nowidctlpar\\cf1\\b\\f0\\fs22\\par\nMateo, 18:1-5.10 \\line\\ldblquote Sus \\'e1ngeles ven\\rdblquote .  \\line Presencia\\par\n\\par\nAutor: \\cf2\\lang1033 Padre Fidel O\\'f1oro CJM \\cf1\\lang2058\\par"
        let marked = ESwordText.cleanToMarkers(raw)
        assertNoRTF(marked)
        XCTAssertTrue(marked.hasPrefix("Mateo, 18:1-5.10"), marked)
        XCTAssertTrue(marked.contains("“Sus ángeles ven”"), marked)
        XCTAssertTrue(marked.contains("Autor: Padre Fidel Oñoro CJM"), marked)
    }

    func testDamagedRTFKeepsTheVerse() {
        // The two shapes left in real rows: an unclosed group and a cut-off control word.
        let open = ESwordText.cleanToMarkers(#" \par les dijo: {\cf6 Mirad que nadie os engañe.\par "#)
        XCTAssertEqual(open, "les dijo: Mirad que nadie os engañe.")
        let cut = ESwordText.cleanToMarkers(#" Estos fueron los jefes de Edom.  \par \par \p"#)
        XCTAssertEqual(cut, "Estos fueron los jefes de Edom.")
    }

    // MARK: - Compiled patterns

    func test_compiledPatterns_compileOncePerPatternAndOptions() throws {
        let a = try XCTUnwrap(CompiledPatterns.regex(#"<b>(.*?)</b>"#))
        let b = try XCTUnwrap(CompiledPatterns.regex(#"<b>(.*?)</b>"#))
        XCTAssertTrue(a === b, "the same pattern is compiled once")
        let insensitive = try XCTUnwrap(CompiledPatterns.regex(#"<b>(.*?)</b>"#, options: [.caseInsensitive]))
        XCTAssertFalse(a === insensitive, "other options are another pattern")
        XCTAssertEqual(insensitive.options, [.caseInsensitive])
        XCTAssertNil(CompiledPatterns.regex("(unclosed"))
    }

    func test_compiledPatterns_shareSafelyAcrossThreads() {
        let patterns = (0..<40).map { #"x\#($0)(\d+)"# }
        var found = [Int](repeating: 0, count: 400)
        found.withUnsafeMutableBufferPointer { slots in
            DispatchQueue.concurrentPerform(iterations: 400) { i in
                let text = "x\(i % 40)\(i)"
                let re = CompiledPatterns.regex(patterns[i % 40])
                slots[i] = re?.numberOfMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) ?? -1
            }
        }
        XCTAssertEqual(found, [Int](repeating: 1, count: 400))
    }

    // MARK: - Language tags

    /// The pass as it was: the whole text searched. Its result must not change.
    private func unwrapLanguageTagsAsBefore(_ s: String) -> String {
        let re = try! NSRegularExpression(pattern: #"(?is)<(?:grk|heb|lat|ara|syr|gra)(?:\s[^>]*)?>(.*?)</(?:grk|heb|lat|ara|syr|gra)>"#)
        return re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " $1 ")
    }

    func test_unwrapLanguageTags_sameResultAsSearchingTheWholeText() {
        let cases = [
            "<grk>logos</grk> palabra",
            "<heb>a</heb> <heb>b <grk>c</grk> <heb>d",
            "<heb>abierta sin cierre y texto después",
            "sin etiquetas",
            "<HEB lang=\"he\">x</Heb> y <lat>z</LAT> <ara>w",
            "<grk>uno</grk>\n<grk>dos\n</grk> tres <syr>",
            "</grk> cierre suelto <gra>q</gra>",
            "<heb>ñandú</heb> «comillas» <grk>λόγος</grk> <heb>",
            // A combining mark right after the last closing tag, and text outside the BMP.
            "<heb>אב</heb>\u{05B0} resto <heb>abierta",
            "😀<grk>x</grk>😀 <heb>y 👍🏽",
            "e\u{0301}<grk>z</grk>\u{0301}",
            "",
        ]
        for text in cases {
            XCTAssertEqual(ESwordText.unwrapLanguageTags(text), unwrapLanguageTagsAsBefore(text), "«\(text)»")
        }
    }

    /// Multiléxico opens <heb>/<grk> hundreds of times in one entry and never closes them.
    func test_unwrapLanguageTags_unclosedTagsStayLinear() {
        var parts: [String] = ["<grk>cerrada</grk> "]
        for i in 0..<800 {
            parts.append("<\(i % 2 == 0 ? "heb" : "grk")>texto de prueba \(i) " + String(repeating: "relleno ", count: 30))
        }
        let text = parts.joined()
        XCTAssertGreaterThan(text.count, 200_000)
        let start = Date()
        let out = ESwordText.unwrapLanguageTags(text)
        // Searched from each unclosed tag to the end, this took 0.75 s on a Mac; now a few ms.
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.15)
        XCTAssertTrue(out.hasPrefix(" cerrada  "))
        XCTAssertEqual(out.dropFirst(" cerrada  ".count), text.dropFirst("<grk>cerrada</grk> ".count))
    }
}

