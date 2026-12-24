import XCTest
@testable import Espada

/// The list of RV1960 words at the end of a Strong entry. The entries here are made up in the
/// layout of the modules.
final class GlossListTests: XCTestCase {

    // MARK: - The words of a list

    func testTheVerbWithSeIsAWordOfItsOwn() {
        XCTAssertEqual(GlossList.words("— cansar, -se, molestar, ceñir, -se."), ["cansar", "cansarse", "molestar", "ceñir", "ceñirse"])
        XCTAssertEqual(GlossList.words("(hacer) avergonzar, -se en extremo"), ["(hacer) avergonzar", "avergonzarse en extremo"])
    }

    func testAnEndingThatSaysNothingAloneIsLeftOut() {
        XCTAssertEqual(GlossList.words("calvo, -a, esa, -e, -o"), ["calvo", "esa"])
        XCTAssertEqual(GlossList.words("echar a perder, -se, prenda, -se"), ["echar a perder", "prenda"])
    }

    func testACommaInsideBracketsSeparatesNothing() {
        XCTAssertEqual(GlossList.words("miedo, (gran, mucho) dolor, [cantar, ser digno de] alabanza"),
                       ["miedo", "(gran, mucho) dolor", "[cantar, ser digno de] alabanza"])
    }

    func testWhatFollowsTheListIsLeftOut() {
        XCTAssertEqual(GlossList.words("Cades. Comp."), ["Cades"])
        XCTAssertEqual(GlossList.words("cercar. sug. Véase H5509."), ["cercar"], "the sound of a second headword")
        XCTAssertEqual(GlossList.words("cercar. סוּג sug. Véase H5509."), ["cercar"])
        XCTAssertEqual(GlossList.words("tener . . . años, valiente"), ["tener . . . años", "valiente"], "no sentence ends here")
    }

    func testTheSignsOfThePrintedStrongAreNoPartOfAWord() {
        XCTAssertEqual(GlossList.words("-ver, guardar"), ["ver", "guardar"])
        XCTAssertEqual(GlossList.words("- abuelo, padre, x patrimonio"), ["abuelo", "padre", "patrimonio"])
    }

    func testABracketWithoutItsOther() {
        XCTAssertEqual(GlossList.words("porque, si (cond."), ["porque", "si"])
        XCTAssertEqual(GlossList.words("], parecer, ) es"), ["parecer"])
    }

    // MARK: - The list of an entry that marks nothing

    func testTheListIsWhatFollowsTheLastColon() {
        XCTAssertEqual(GlossList.closing("raíz primaria; atar: cercar, encerrar."), ["cercar", "encerrar"])
        XCTAssertEqual(GlossList.closing("padre, y remota:- abuelo, padre. Compare nombres en «Abi»."), ["abuelo", "padre"])
    }

    func testANoteOrAReferenceIsNoList() {
        for plain in [
            "s.masc.; nombre: véase DIBHeb 3668, véase DIBHeb 14",
            "corazón ( Gén 6:5 ; Jue 16:15 )",
            "forma rara, nota: en este contexto, una usurpación",
            "así en la frase: \"el arco es quebrado\", \"los envié\"",
            "sin dos puntos, sin lista",
            "raíz primaria; atar: .",
        ] {
            XCTAssertNil(GlossList.closing(plain), plain)
        }
    }

    func testAColonInTheMiddleOfAnArticleBeginsNoList() {
        let article = "Forma: es decir. " + String(repeating: "La palabra se halla también en otros textos. ", count: 8)
        XCTAssertNil(GlossList.closing(article))
    }

    // MARK: - Entries

    /// The list in red behind the colon, with the dash inside it or before it.
    func testARedRunAfterTheColonIsTheList() {
        let inside = #"<p><i>anhelo</i>: <span style="color:#FF0000;">&mdash; desear, anhelar, -se.</span></p>"#
        XCTAssertEqual(LexiconArticle.parse(inside).glosses, ["desear", "anhelar", "anhelarse"])
        let before = #"<p><span style="font-style:italic;">afecto</span>: &mdash; <span style="color:#FF0000;">amor, amado.</span></p>"#
        XCTAssertEqual(LexiconArticle.parse(before).glosses, ["amor", "amado"])
    }

    func testAnyOtherRedIsNoList() {
        XCTAssertEqual(LexiconArticle.parse(#"<p>el vocablo <span style="color:#FF0000;">admu</span> significa «niño»</p>"#).glosses, [])
        let both = #"<p>nota: <span style="color:#FF0000;">rojo</span> <span style="color:#CC3333;">ánimo, corazón</span></p>"#
        XCTAssertEqual(LexiconArticle.parse(both).glosses, ["ánimo", "corazón"], "the colour of the list wins")
    }

    func testAnEntryWithoutAColonIsLookedThroughOnlyIfShort() {
        XCTAssertEqual(StrongResolve.extractSpanishGlossesFromLexiconPlain("atrevido, osado."), ["atrevido", "osado"])
        XCTAssertEqual(StrongResolve.extractSpanishGlossesFromLexiconPlain("Una explicación de cada palabra. (Autor, A., Otro, B., & Tercero, C. D.)"), [],
                       "who wrote it is no translation")
        XCTAssertEqual(StrongResolve.extractSpanishGlossesFromLexiconPlain(String(repeating: "así, por tanto, en los papiros. ", count: 20)), [])
    }
}
