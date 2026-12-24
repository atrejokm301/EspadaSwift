import XCTest
@testable import Espada

/// Numbers that a Bible prints for another one («padre» as the name Abí) are read as the one meant.
final class StrongSlipsTests: XCTestCase {
    private func corrected(_ code: String, _ book: Int, _ chapter: Int, _ verse: Int) -> String {
        StrongSlips.corrected(code, book: book, chapter: chapter, verse: verse)
    }

    func testANumberPrintedForAnotherIsPutRight() {
        XCTAssertEqual(corrected("H21", 1, 2, 24), "H1", "«padre», not Abí")
        XCTAssertEqual(corrected("H3676", 11, 2, 19), "H3678", "«trono»")
        XCTAssertEqual(corrected("H7659", 1, 7, 2), "H7651", "«siete»")
    }

    func testItStaysWhereItIsRight() {
        XCTAssertEqual(corrected("H21", 12, 18, 2), "H21", "Abí, the mother of Ezequías")
        XCTAssertEqual(corrected("H7659", 1, 4, 15), "H7659", "«siete veces»")
        XCTAssertEqual(corrected("H744", 27, 6, 7), "H744", "the lions of Daniel's Aramaic")
        XCTAssertEqual(corrected("H7928", 1, 34, 2), "H7928", "Siquem the son of Hamor, and not the town")
        XCTAssertEqual(corrected("H2334", 11, 4, 13), "H2334", "«ciudades de Jair», and not Jair himself")
    }

    func testAllOthersStayAsTheyAre() {
        for code in ["H1", "H430", "G26", "G21", "H9003", ""] { XCTAssertEqual(corrected(code, 1, 1, 1), code) }
    }

    func testARawVerseKeepsAllButTheWrongNumbers() {
        func raw(_ text: String, _ book: Int = 1, _ chapter: Int = 2, _ verse: Int = 24) -> String {
            StrongSlips.corrected(raw: text, book: book, chapter: chapter, verse: verse)
        }
        XCTAssertEqual(
            raw("<heb>אָבִיו</heb>3 <num>H21</num>:NCSC <blu>padre</blu>, y <sup><num>H0021</num></sup> <num>H376</num>."),
            "<heb>אָבִיו</heb>3 <num>H1</num>:NCSC <blu>padre</blu>, y <sup><num>H1</num></sup> <num>H376</num>."
        )
        for same in ["", "Sin números.", "<num>H376</num> barco", "<num></num> <num>H21", "<num>H021</num>"] {
            XCTAssertEqual(raw(same, 12, 18, 2), same)
        }
    }

    func testTheListIsWhole() {
        XCTAssertEqual(StrongSlips.table.count, 127)
        XCTAssertEqual(StrongSlips.table.values.reduce(0) { $0 + $1.stays.count }, 497)
        for (printed, slip) in StrongSlips.table {
            for code in [printed, slip.meant] { XCTAssertEqual(StrongResolve.normalizeStrong(code), code) }
            XCTAssertNil(StrongSlips.table[slip.meant], "\(slip.meant) is put right itself")
            for place in slip.stays {
                let (book, chapter, verse) = (place / 1_000_000, place / 1000 % 1000, place % 1000)
                let known = BibleBooks.all.first { $0.number == book }
                XCTAssertTrue((1...(known?.chapters ?? 0)).contains(chapter) && verse > 0 && book < 40, "\(printed) \(place)")
            }
        }
    }
}
