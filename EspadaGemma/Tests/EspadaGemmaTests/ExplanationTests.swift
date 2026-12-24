import XCTest
@testable import EspadaGemma

/// (Every text here is made up: none is from a module.)
final class ExplanationTests: XCTestCase {
    private let note = """
        El río crecía cada primavera, y los pescadores —hombres pacientes— levantaban sus chozas más arriba (Gén 1:5). \
        «Nadie discute con el agua», decía Tomás. Quizá por eso la aldea se llama Altamar = «la que mira al mar».
        Años después, su hija Inés escribió la historia.
        """
    private func lines(_ answer: String, isWhole: Bool = true) -> [ExplainedLine] {
        Explanation.lines(in: answer, isWhole: isWhole, of: PhraseFinder(note))
    }

    func testEachLineIsAPhraseOfTheBookAndItsMeaning() {
        XCTAssertEqual(lines("""
            «El río crecía cada primavera» = en primavera el río subía.
            «Nadie discute con el agua» = contra el agua no se puede hacer nada.
            """), [
            .init(phrase: "El río crecía cada primavera", meaning: "En primavera el río subía."),
            .init(phrase: "Nadie discute con el agua", meaning: "Contra el agua no se puede hacer nada.")
        ])
    }

    /// However the model wrote the marks around it.
    func testMarksDoNotMatter() {
        let expected = [ExplainedLine(phrase: "su hija Inés escribió la historia", meaning: "La hija de Tomás lo contó por escrito.")]
        for answer in [
            "«su hija Inés escribió la historia.» = La hija de Tomás lo contó por escrito.",
            "\"su hija Inés escribió la historia\" = \"La hija de Tomás lo contó por escrito.\"",
            "“SU HIJA INES escribio la  historia” = la hija de Tomás lo contó por escrito.",
            "su hija Inés escribió la historia = la hija de Tomás lo contó por escrito.",
            "1. «su hija Inés escribió la historia» = «La hija de Tomás lo contó por escrito.»",
            "- **«su hija Inés escribió la historia»** = la hija de Tomás lo contó por escrito.",
            "\n\n«su hija Inés escribió la historia»=la hija de Tomás lo contó por escrito.  \n"
        ] {
            XCTAssertEqual(lines(answer), expected, answer)
        }
    }

    /// The marks around all of a meaning go, those around its words stay.
    func testMarksInsideAMeaningStay() {
        for (written, shown) in [
            ("«Altamar» quiere decir «alta mar»", "«Altamar» quiere decir «alta mar»"),
            ("\"Altamar\" quiere decir \"alta mar\"", "\"Altamar\" quiere decir \"alta mar\""),
            ("«el nombre «Altamar» viene del mar»", "El nombre «Altamar» viene del mar"),
            ("“el agua manda”", "El agua manda")
        ] {
            XCTAssertEqual(lines("«Nadie discute con el agua» = \(written)").map(\.meaning), [shown])
        }
    }

    /// The model invents a phrase, or a line that is not one: the reader never sees it.
    func testWhatDoesNotStandInTheBookIsNotShown() {
        XCTAssertEqual(lines("""
            Aquí tiene la explicación:
            «El río se secó en verano» = no llovía.
            «El río crecía cada primavera»
            «Tomás» =
            «Nadie discute con el agua» = Nadie discute con el agua.
            = nada
            """), [])
        XCTAssertEqual(lines(""), [])
    }

    /// A «=» in the book's own words is not where the meaning begins.
    func testAPhraseMayHaveAnEqualsSign() {
        XCTAssertEqual(lines("«Altamar = «la que mira al mar»» = el nombre quiere decir que está frente al mar."), [
            .init(phrase: "Altamar = «la que mira al mar»", meaning: "El nombre quiere decir que está frente al mar.")
        ])
    }

    func testTheSamePhraseIsNotShownTwice() {
        XCTAssertEqual(lines("«Nadie discute con el agua» = uno\n«nadie discute con el agua» = dos").map(\.meaning), ["Uno"])
        XCTAssertEqual(lines("«Nadie discute con el agua» = El agua manda.\n«decía Tomás» = el agua manda").map(\.phrase), ["Nadie discute con el agua"])
    }

    /// Of a short definition it often quotes just the word.
    func testAWordOfTheOriginalIsEnough() {
        let entry = PhraseFinder("סָגַר sagár; cerrar una puerta: aprisionar, guardar.")
        XCTAssertEqual(Explanation.lines(in: "«סָגַר» = cerrar o guardar.", isWhole: true, of: entry), [.init(phrase: "סָגַר", meaning: "Cerrar o guardar.")])
    }

    /// As it is being written only whole lines are shown, and none changes afterwards.
    func testOnlyWholeLinesWhileItWrites() {
        let answer = "«El río crecía cada primavera» = el río subía\n«Nadie discute con el agua» = el agua manda"
        var before: [ExplainedLine] = []
        for count in 0...answer.count {
            let now = lines(String(answer.prefix(count)), isWhole: false)
            XCTAssertEqual(Array(now.prefix(before.count)), before)
            before = now
        }
        XCTAssertEqual(before.map(\.meaning), ["El río subía"])
        XCTAssertEqual(lines(answer).map(\.meaning), ["El río subía", "El agua manda"])
    }

    func testTheBookIsAskedAboutWithItsVerse() {
        XCTAssertEqual(
            Explanation.question(text: "Nota.", book: "Comentario de prueba", verse: ("Juan 1:1", "En el principio.")),
            "Versículo, Juan 1:1: «En el principio.»\n\nTexto del libro (Comentario de prueba): «Nota.»\n\n"
                + "Explícame el texto del libro, no el versículo, con líneas «frase copiada del libro» = lo mismo en palabras sencillas.")
        XCTAssertEqual(
            Explanation.question(text: "Artículo.", book: "Diccionario de prueba", topic: "ALDEA"),
            "Texto del libro (Diccionario de prueba, «ALDEA»): «Artículo.»\n\nExplícame el texto del libro.")
        // Short names it would take for something else, only those that are there.
        XCTAssertEqual(
            Explanation.question(text: "Se traduce «ir» (VM: «andar»); en la Vg., otra cosa.", book: "D"),
            "Texto del libro (D): «Se traduce «ir» (VM: «andar»); en la Vg., otra cosa.»\n\n"
                + "Abreviaturas: VM es la Versión Moderna, una Biblia en español; Vg es la Vulgata, la Biblia en latín.\n\nExplícame el texto del libro.")
        XCTAssertFalse(Explanation.question(text: "VMware, LXX y RVR.", book: "D").contains("Abreviaturas"))
        // A Bible without that verse.
        XCTAssertEqual(
            Explanation.question(text: "Nota.", book: "C", verse: ("Juan 1:1", "")), "Texto del libro (C): «Nota.»\n\nExplícame el texto del libro.")
    }
}

final class PhraseFinderTests: XCTestCase {
    private func found(_ phrase: String, in text: String) -> [String] {
        PhraseFinder(text).ranges(of: phrase).map { String(text[$0]) }
    }

    func testItIsFoundByItsLettersAlone() {
        XCTAssertEqual(found("EL AGUA, y el fuego", in: "Vio el água\ny el «fuego» arder."), ["el água\ny el «fuego»"])
        XCTAssertEqual(found("el fuego y el agua", in: "Vio el agua y el fuego."), [])
        XCTAssertEqual(found("", in: "Vio el agua."), [])
        XCTAssertEqual(found("«…»", in: "Vio el agua."), [])
        // Too short to say anything.
        XCTAssertEqual(found("el", in: "Vio el agua."), [])
        XCTAssertEqual(found("un texto más largo que el otro", in: "Corto."), [])
    }

    func testAMarkGoesWithTheOneInside() {
        XCTAssertEqual(found("más arriba (Génesis 1:5", in: "Está más arriba (Génesis 1:5)."), ["más arriba (Génesis 1:5)"])
        XCTAssertEqual(found("arriba» del monte", in: "La «arriba» del monte."), ["«arriba» del monte"])
    }

    func testItMayLeaveWordsOut() {
        let text = "El río crecía mucho y la aldea subía."
        XCTAssertEqual(found("El río crecía… la aldea subía", in: text), ["El río crecía", "la aldea subía"])
        XCTAssertEqual(found("El río crecía ... la aldea bajaba", in: text), [])
        XCTAssertEqual(PhraseFinder(text).phrase("el rio crecia [...] la aldea subia"), "El río crecía … la aldea subía")
    }

    func testGreekAndHebrew() {
        XCTAssertEqual(found("λόγος θεοῦ", in: "ὁ ΛΟΓΟΣ ΘΕΟΥ ἦν"), ["ΛΟΓΟΣ ΘΕΟΥ"])
        XCTAssertEqual(found("ברא אלהים", in: "בָּרָא אֱלֹהִים את"), ["בָּרָא אֱלֹהִים"])
        // Few letters are enough for a word that stands by itself, not for a piece of another.
        XCTAssertEqual(found("«φῶς»", in: "φωσφόρος, de φῶς y φέρω"), ["φῶς"])
        XCTAssertEqual(found("אֵל", in: "אֱלֹהִים, plural de אֵל."), ["אֵל"])
        XCTAssertEqual(found("אֵל", in: "בֵּית־אֵל"), ["אֵל"])
        XCTAssertEqual(found("אֵל", in: "אֱלֹהִים"), [])
        XCTAssertEqual(found("ב", in: "ב"), [])
        XCTAssertEqual(found("אֵל … plural de otra", in: "אֱלֹהִים, plural de otra."), ["plural de otra"])
    }
}

final class TextPartTests: XCTestCase {
    private func words(_ text: String) -> [Substring] { text.split(whereSeparator: \.isWhitespace) }

    func testAllThatFitsIsOnePart() {
        XCTAssertEqual(TextPart.parts(of: [("", " Una nota. \n")]), [.init(title: "", text: "Una nota.")])
        XCTAssertEqual(TextPart.parts(of: [("Uno", "Texto a."), ("Dos", "Texto b."), ("Tres", "  ")]),
                       [.init(title: "", text: "Uno\nTexto a.\n\nDos\nTexto b.")])
        XCTAssertEqual(TextPart.parts(of: [("", "")]), [])
    }

    func testALongTextIsCutWhereASentenceEnds() {
        let text = (1...300).map { "La frase número \($0) habla de una aldea junto al río." }.joined(separator: " ")
        let parts = TextPart.parts(of: [("", text)])
        XCTAssertEqual(parts.count, 6)
        XCTAssertEqual(words(parts.map(\.text).joined(separator: " ")), words(text))
        for part in parts {
            XCTAssertLessThanOrEqual(part.text.count, TextPart.longest)
            XCTAssertGreaterThan(part.text.count, TextPart.longest / 2)
            XCTAssertTrue(part.text.hasPrefix("La frase") && part.text.hasSuffix("río."), part.text.suffix(30) + "")
        }
    }

    /// The points of its letters take room of their own.
    func testPointedHebrewIsCutShorter() {
        let text = String(repeating: "בְּרֵאשִׁ֖ית בָּרָ֣א ", count: 250), parts = TextPart.parts(of: [("", text)])
        XCTAssertLessThan(text.count, TextPart.longest)
        XCTAssertEqual(parts.count, 2)
        XCTAssertTrue(parts.allSatisfy { $0.text.unicodeScalars.count < TextPart.longest * 13 / 10 })
        XCTAssertEqual(words(parts.map(\.text).joined(separator: " ")), words(text))
    }

    func testAParagraphIsTheBetterEnd() {
        let paragraph = String(repeating: "Una frase corta. ", count: 60).trimmingCharacters(in: .whitespaces)
        let parts = TextPart.parts(of: [("", [paragraph, paragraph, paragraph, paragraph].joined(separator: "\n"))])
        XCTAssertEqual(parts.map(\.text), [paragraph + "\n" + paragraph, paragraph + "\n" + paragraph])
    }

    func testTextWithoutAnyEndIsCutAllTheSame() {
        let parts = TextPart.parts(of: [("", String(repeating: "a", count: 10_000))])
        XCTAssertEqual(parts.map(\.text.count).reduce(0, +), 10_000)
        XCTAssertTrue(parts.allSatisfy { $0.text.count <= TextPart.longest })
    }

    func testOfAListOfReferencesThereIsNothingToSay() {
        func check(_ text: String, _ expected: Bool, line: UInt = #line) { XCTAssertEqual(TextPart.isList(text), expected, text, line: line) }
        let list = "Veces que aparece: 12 כסא (9) " + (1...30).map { "Gn \($0):1 , Éx \($0):16-18 (2), 1R \($0):5" }.joined(separator: " , ")
        check(list, true)
        check("• Isa 55:10-11\n• Mat 1:22-23\n• Luk 24:44\n• 1Th 1:5", true)
        check("(1) Génesis 3:1; Éxodo_12:27; Apocalipsis 22:20; 2 Corintios 11:3", true)
        check("El río crecía cada primavera (Gn 1:1; Éx 2:3; Lv 4:5; Nm 6:7; Dt 8:9; Jos 1:2; Jue 3:4).", false)
        check("περιστερά, ᾶς, ἡ. Paloma, pichón. Véase G4058, Mt 3:16.", false)
        check("de H3680; propiamente cubierto, i.e. trono (por su toldo): silla, sitio, trono.", false)
        check("", false)
        // A concordance: a verse's reference, some words of it, and the Strong number of one.
        let verses = (1...20).map { "Gn \($0):4 Tomás llevó la b al otro lado del río, y H12\($0) ." }
        check(verses.joined(separator: " "), true)
        check(verses.prefix(2).joined(separator: "\n"), true)
        check("Barca, nave pequeña de pescadores. " + verses.joined(separator: " "), true)
        // Not a lexicon that names verses and numbers, nor a note that does.
        check("H1234 barca, nave: " + verses.joined(separator: " "), false)
        check("Los pescadores (Gn 1:2) llevaban la barca (H1234) hasta donde el río se hace ancho, y allí esperaban a que bajara el agua (Éx 3:4), que "
            + "en primavera tardaba muchos días (H567). Nadie sabía por qué.", false)
        check((1...6).map { "Gn \($0):4 Tomás llevó la barca al otro lado del río, y volvió." }.joined(separator: " "), false)
        // A definition before pages of them, or a story after.
        let pages = String(repeating: "Gn 1:2; Éx 3:4; Lv 5:6; ", count: 300), words = String(repeating: "Hablar, decir en voz alta. ", count: 10)
        check(pages, true)
        check(words + pages, false)
        check(pages.prefix(1_500) + String(repeating: words, count: 4), false)

        let story = String(repeating: "Una frase de la sección. ", count: 20)
        // Beside something to say it is left out, however long the text is; alone it is all there is.
        XCTAssertEqual(TextPart.parts(of: [("Cuento", story), ("Citas", list)]).map(\.text), ["Cuento\n" + story.trimmingCharacters(in: .whitespaces)])
        XCTAssertEqual(TextPart.parts(of: [("Cuento", String(repeating: story, count: 8)), ("Citas", list)]).map(\.title), ["Cuento", "Cuento"])
        XCTAssertEqual(TextPart.parts(of: [("Citas", list)]).map(\.title), [""])
    }

    /// Too much for one: each section by itself, a tiny one with the one before it.
    func testSections() {
        let long = String(repeating: "Una frase de la sección. ", count: 150)
        let parts = TextPart.parts(of: [("Corto", String(repeating: "Algo que decir. ", count: 10)), ("Largo", long), ("Ínfimo", "Véase otro.")])
        XCTAssertEqual(parts.map(\.title), ["Corto", "Largo", "Largo"])
        XCTAssertTrue(parts[2].text.hasSuffix("Ínfimo\nVéase otro."))
        XCTAssertEqual(words(parts.map(\.text).joined(separator: " ")).count, 3 * 10 + 5 * 150 + 3)
    }
}
