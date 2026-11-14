import XCTest
import SwiftUI
@testable import Espada

/// Bible references inside study text are shown with the app's own book names, whatever
/// language the module wrote them in (Mundohispano.dcti writes "Joh 3:16", "1Ch 2:10").
final class ReferenceLanguageTests: XCTestCase {

    private func render(_ plain: String) -> AttributedString {
        StudyLinkParser.attributed(plain, bodyColor: .primary, linkColor: .accentColor)
    }

    private func shown(_ plain: String) -> String {
        String(render(plain).characters)
    }

    /// (visible text, URL) for every link, in order.
    private func links(_ plain: String) -> [(String, String)] {
        let attr = render(plain)
        return attr.runs.compactMap { run in
            guard let url = run.link else { return nil }
            return (String(attr[run.range].characters), url.absoluteString)
        }
    }

    // MARK: - The reported bug

    func test_englishESwordAbbreviations_showInSpanish() {
        // Exactly how Mundohispano.dcti writes them.
        let plain = "Hijo mayor de Amram (Exo 6:20; Num 26:59). Véase 1Ch 2:10; Act 2:38; Luk 5:27-29; Joh 3:16; Psa 23:1; Rev 22:1."
        XCTAssertEqual(
            shown(plain),
            "Hijo mayor de Amram (Éx 6:20; Nm 26:59). Véase 1Cr 2:10; Hch 2:38; Lc 5:27-29; Jn 3:16; Sal 23:1; Ap 22:1."
        )
    }

    func test_rewrittenReference_stillOpensTheSameVerse() {
        let found = links("Véase Joh 3:16 y Luk 5:27-29.")
        XCTAssertEqual(found.map(\.0), ["Jn 3:16", "Lc 5:27-29"])
        XCTAssertEqual(found.map(\.1), ["espada-study://verse/43/3/16/16", "espada-study://verse/42/5/27/29"])
    }

    func test_fullEnglishBookNames_becomeFullSpanishNames() {
        XCTAssertEqual(
            shown("As John 3:16 and 1 John 4:8 say, and Revelation 22:1."),
            "As Juan 3:16 and 1 Juan 4:8 say, and Apocalipsis 22:1."
        )
    }

    func test_spanishFullNames_stayFullNames() {
        XCTAssertEqual(shown("como dice Génesis 1:1"), "como dice Génesis 1:1")
        XCTAssertEqual(shown("como dice Genesis 1:1"), "como dice Génesis 1:1", "missing accent is restored")
        XCTAssertEqual(shown("Salmo 23:1"), "Salmos 23:1")
    }

    func test_spanishModuleAbbreviations_useTheAppsAbbreviations() {
        // The other Mundo Hispano copy (02_Mundo Hispano.dcti) writes these.
        XCTAssertEqual(shown("(Éxo 4:10-16; Núm 26:59; Hch 2:38; Jua 3:16)"), "(Éx 4:10-16; Nm 26:59; Hch 2:38; Jn 3:16)")
    }

    func test_periodAfterTheBook_isNormalized() {
        XCTAssertEqual(shown("Gen. 38:11 y Mt. 5:12"), "Gn 38:11 y Mt 5:12")
    }

    /// "38.11" is also how Spanish writes decimals, so a dot-separated reference keeps its
    /// link but is never rewritten.
    func test_dotSeparatedReference_staysLinkedButUnrewritten() {
        XCTAssertEqual(shown("Gen 38.11"), "Gen 38.11")
        XCTAssertEqual(links("Gen 38.11").map(\.1), ["espada-study://verse/1/38/11/11"])
    }

    // MARK: - Edge cases

    func test_crossChapterRange_linksFirstVerseAndKeepsTheRest() {
        let found = links("Gen 1:5-2:3")
        XCTAssertEqual(shown("Gen 1:5-2:3"), "Gn 1:5-2:3")
        XCTAssertEqual(found.map(\.0), ["Gn 1:5"])
        XCTAssertEqual(found.map(\.1), ["espada-study://verse/1/1/5/5"])
    }

    /// Real Mundohispano typo: 2 Tesalonicenses has 3 chapters. Nothing to open, but the
    /// book must not stay in English.
    func test_mistypedChapter_isTranslatedButNotLinked() {
        let plain = "( 1Co 15:44 ; 2Th 5:23 ; He 4:12 ) y ( Ezr 12:32-33 )"
        XCTAssertEqual(shown(plain), "( 1Co 15:44 ; 2Ts 5:23 ; He 4:12 ) y ( Esd 12:32-33 )")
        XCTAssertEqual(links(plain).map(\.0), ["1Co 15:44", "He 4:12"])
        XCTAssertFalse(StudyLinkParser.findLinks(in: plain).contains(.verse(book: 53, chapter: 5, verse: 23, verseEnd: nil)))
    }

    func test_lowercaseProseWord_isNeverRewritten() {
        // "son" is an e-Sword alias for Cantares; as prose it must read as written.
        let plain = "las proporciones son 3:4 y de 10:30 en adelante"
        XCTAssertEqual(shown(plain), plain)
    }

    /// Review finding: sentence-initial Spanish words that are also aliases, before
    /// thousands, decimals or times. None of these may change.
    func test_capitalizedProseBeforeNumbers_isNeverRewritten() {
        for prose in [
            "Son 3.000 los hombres", "De 1.500 a 2.000 metros", "De 9:00 a 12:00 horas",
            "Mi 1.000 años", "Job 50.000 ovejas", "De 2.5 a 3 metros",
        ] {
            XCTAssertEqual(shown(prose), prose)
        }
    }

    func test_unknownBook_isLeftAsWritten() {
        let plain = "Tob 1:1 y Sir 2:3 (deuterocanónicos)"
        XCTAssertEqual(shown(plain), plain)
        XCTAssertTrue(links(plain).isEmpty)
    }

    func test_emptyAndReferencelessText_areUnchanged() {
        XCTAssertEqual(shown(""), "")
        let prose = "Hijo mayor de Amram y Jocabed, de la tribu de Leví. H175"
        XCTAssertEqual(shown(prose), prose)
        XCTAssertEqual(links(prose).map(\.0), ["H175"])
    }

    func test_strongCodesNextToRewrittenReferences_keepTheirOwnLinks() {
        let found = links("Éxo 17:15 H3071")
        XCTAssertEqual(found.map(\.0), ["Éx 17:15", "H3071"])
        XCTAssertEqual(found.last?.1, "espada-study://strong/H3071")
    }

    /// Past the scan cap the text is shown as written — but none of it may be lost.
    func test_textBeyondTheScanCap_isKeptWhole() {
        let filler = String(repeating: "a", count: 50_000)
        let plain = "Joh 3:16 " + filler + " Joh 1:1"
        XCTAssertEqual(shown(plain), "Jn 3:16 " + filler + " Joh 1:1")
        XCTAssertEqual(links(plain).map(\.0), ["Jn 3:16"])
    }

    // MARK: - BibleBooks.appReference

    func test_appReference_coversEveryBook() {
        for book in 1...66 {
            let label = BibleBooks.appReference(moduleSpelling: "X", book: book, chapter: 1, verse: 1, verseEnd: nil)
            XCTAssertEqual(label, "\(BibleBooks.book(number: book)!.abbreviation) 1:1")
        }
        XCTAssertNil(BibleBooks.appReference(moduleSpelling: "Tob", book: 67, chapter: 1, verse: 1, verseEnd: nil))
        XCTAssertNil(BibleBooks.appReference(moduleSpelling: "X", book: 0, chapter: 1, verse: 1, verseEnd: nil))
    }

    func test_appReference_singleVerseRangeHasNoDash() {
        XCTAssertEqual(BibleBooks.appReference(moduleSpelling: "Joh", book: 43, chapter: 3, verse: 16, verseEnd: 16), "Jn 3:16")
    }
}
