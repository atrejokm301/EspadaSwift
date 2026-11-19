import XCTest
@testable import Espada

/// The interlinear's morphology codes are noise; Spanish words are not. Before 2026-11-18 the
/// digit-free rules also matched ordinary words — every 4–10-letter word starting with «va»
/// (a tautology in the case test) and «pie» — so Génesis 1:2 read «desordenada y y las
/// tinieblas», those words could not be tapped, and every colon followed by a space was
/// deleted («Y dijo Dios Sea la luz»). The narrowed rules were measured on the interlinear and
/// the tagged Bibles: each real code carries capitals a word never has.
final class MorphologyNoiseTests: XCTestCase {

    func testSpanishWordsAreNeverMorphologyCodes() {
        let words = [
            "vacía", "vacío", "varón", "varones", "Varones", "valle", "Valle", "valientes", "vanidad",
            "vanidades", "vano", "vara", "vaso", "vasija", "vaya", "Vamos", "Vasti", "vagabundo",
            "VANIDAD", "VALLE", "VARA", "VASO", "VAMOS", "VAPOR",
            "pie", "Pie", "pu", "pa",
        ]
        for word in words {
            XCTAssertFalse(StrongResolve.isMorphologyCode(word), "«\(word)» is a word")
            XCTAssertTrue(StrongResolve.isPlausibleSpanishGloss(word), "«\(word)» can be tapped")
        }
    }

    /// Every digit-free code seen in the interlinear, RVR1960+, LBLA+ and OGNTe+.
    func testRealCodesAreStillRecognised() {
        let codes = [
            "CC", "Cc", "PL", "PA", "PU", "Pu", "CK", "PD", "Pd", "PF", "Pf", "PT", "Pt", "PS", "PO", "PC", "PG", "Ac",
            "QAL", "NIF", "PIE", "HIF",
            "NPDSMN", "NPHSMN", "NPMSA", "NCMPC", "NCMPA", "NCFSA", "NCACCC", "NCJSMNH",
            "NCcSMN", "NCcSMC", "NCcSMNH", "NCcSMNh", "VqAmSM", "VqAsSM", "VqAT", "VqAMSM",
            "RBSM", "RBPM", "RBSC", "RBSF", "VPAI", "VPAP", "VPAN", "VPUI",
            "VAAN", "VAAI", "VAAP", "VAAS", "VAMI", "VAMP", "VAPI", "VAPP",
            // …and the ones with digits, untouched.
            "VaP3MS", "VbW3MS", "VqAmSM3", "VtMISM2", "vaw3ms", "RBSM3", "VPAI3S",
        ]
        for code in codes {
            XCTAssertTrue(StrongResolve.isMorphologyCode(code), "\(code) is a code")
        }
    }

    func testBibleTextKeepsItsWordsAndItsColons() {
        let genesis = "Y la tierra estaba desordenada y vacía, y las tinieblas estaban sobre la faz del abismo. Y dijo Dios: Sea la luz; y fue la luz."
        XCTAssertEqual(ESwordText.toPlain(ESwordText.cleanToMarkers(genesis)), genesis)
        let mixed = "Vanidad de vanidades, dijo el Predicador; el varón se puso en pie en el valle."
        XCTAssertEqual(ESwordText.bibleFieldToPlain(mixed), mixed)
        let words = VerseTokenizer.tokenize(rawScripture: genesis, verse: 2).filter(\.isTappableWord).map(\.text)
        XCTAssertTrue(words.contains("vacía"), "\(words)")
        XCTAssertEqual(words.count, 26)
        XCTAssertEqual(
            VerseTokenizer.tokenize(rawScripture: mixed, verse: 1).filter(\.isTappableWord).map(\.text),
            ["Vanidad", "de", "vanidades", "dijo", "el", "Predicador", "el", "varón", "se", "puso", "en", "pie", "en", "el", "valle"]
        )
    }

    func testStudyTextKeepsItsColons() {
        let note = "Autor: Padre Fidel. Vino de noche: la sinceridad con que habla; véase Jua 7:50."
        XCTAssertEqual(ESwordText.moduleFieldToPlain(note), note)
    }

    /// A parallel passage under a section title glues the book to its chapter and verse:
    /// «(1 Cr.1.1–4)» came out as «(1 –4)».
    func testDottedReferencesAreNotMorphologyTags() {
        for reference in ["Cr.1.1", "Dt.1.9", "Sal.23.1", "Mt.5.3", "Jn.3.16"] {
            XCTAssertTrue(StrongResolve.isDottedReference(reference), reference)
            XCTAssertFalse(StrongResolve.isMorphologyCode(reference), reference)
        }
        for tag in ["subs.pual.ptcp.u.f.sg.a", "verb.hit.impf.p2.m.pl", "nmpr.m.sg.a", "verb.qal.perf.p3.m.sg"] {
            XCTAssertFalse(StrongResolve.isDottedReference(tag), tag)
            XCTAssertTrue(StrongResolve.isMorphologyCode(tag), tag)
        }
        XCTAssertEqual(ESwordText.toPlain("(1 Cr.1.1–4)"), "(1 Cr.1.1–4)")
        XCTAssertEqual(ESwordText.toPlain("véase Sal.23.1, y también (Dt.1.9)."), "véase Sal.23.1, y también (Dt.1.9).")
        XCTAssertEqual(ESwordText.toPlain("אָבַד verb.qal.perf.p3.m.sg perecer"), "אָבַד perecer")
    }

    /// «Pr» (Proverbios) and «Ag» (Ageo) were on the list of codes but in no module measured.
    func testBookAbbreviationsAreNotCodes() {
        XCTAssertEqual(ESwordText.toPlain("Véase Pr 3:5 y Ag 2:7."), "Véase Pr 3:5 y Ag 2:7.")
        XCTAssertEqual(ESwordText.toPlain("(Pr. 8.22-31)"), "(Pr. 8.22-31)")
        XCTAssertFalse(StrongResolve.isMorphologyCode("Pr"))
        XCTAssertFalse(StrongResolve.isMorphologyCode("Ag"))
        XCTAssertEqual(
            VerseTokenizer.tokenize(rawScripture: "Como dice Pr 3:5.", verse: 1).filter(\.isTappableWord).map(\.text),
            ["Como", "dice", "Pr"]
        )
    }

    /// What the colon rule was written for: the colon left alone when its code was removed.
    func testAnOrphanColonStillGoesWithItsCode() {
        XCTAssertEqual(ESwordText.toPlain("Dios :NPDSMN creó"), "Dios creó")
        XCTAssertEqual(ESwordText.toPlain("עַל :VqAmSM3 sobre"), "עַל sobre")
        XCTAssertEqual(ESwordText.toPlain("אֵת H853 :PA los cielos"), "אֵת H853 los cielos")
        XCTAssertEqual(ESwordText.toPlain(": inicio de línea"), "inicio de línea")
        XCTAssertEqual(ESwordText.toPlain("palabra : otra"), "palabra otra")
    }
}
