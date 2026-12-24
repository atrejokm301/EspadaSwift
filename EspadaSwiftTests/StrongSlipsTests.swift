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
        XCTAssertEqual(corrected("H8076", 25, 1, 13), "H8076", "«me dejó desolada»")
        XCTAssertEqual(corrected("H2794", 11, 7, 14), "H2794", "the smith of Tiro")
    }

    /// «Pan» has the number of «batalla» in some verses of the interlinear, «si» that of «con» in some of the Reina-Valera.
    func testANumberThatIsWrongInSomeVersesOnlyIsPutRightThere() {
        let wrong: [(String, Int, Int, Int, String, String)] = [
            ("H3901", 1, 31, 54, "H3899", "«pan», not «batalla»"), ("H3901", 1, 35, 19, "H1035", "Belén"), ("H3899", 7, 17, 7, "H1035", "Belén"),
            ("H5973", 1, 28, 17, "H518", "«no es otra cosa que», not «con»"), ("H1167", 7, 2, 11, "H1168", "the Baales, not «dueños»"),
            ("H5369", 2, 27, 20, "H5216", "«lámpara», not Ner"), ("H1263", 1, 14, 19, "H1288", "«bendito», not Baruc"),
            ("H8393", 3, 5, 16, "H2549", "«la quinta parte»"), ("H1843", 10, 8, 5, "H1834", "Damasco"), ("H424", 9, 17, 2, "H425", "the valley of Ela"),
            ("H7200", 9, 9, 9, "H7203", "«vidente»"), ("H1952", 15, 5, 3, "H1994", "«les», in Aramaic"),
        ]
        for (code, book, chapter, verse, meant, word) in wrong {
            XCTAssertEqual(corrected(code, book, chapter, verse), meant, word)
            XCTAssertEqual(corrected(meant, book, chapter, verse), meant, word)
        }
        let right: [(String, Int, Int, Int, String)] = [
            ("H3901", 7, 5, 8, "«guerra»"), ("H5973", 1, 28, 15, "«contigo»"), ("H1167", 2, 21, 28, "«el dueño del buey»"), ("H5369", 9, 14, 50, "Ner"),
            ("H1263", 24, 32, 12, "Baruc"), ("H8393", 1, 47, 24, "«los frutos»"), ("H425", 9, 17, 2, "the valley of Ela"), ("H7200", 1, 1, 4, "«vio»"),
            ("H1952", 20, 3, 9, "«tus bienes»"), ("H7675", 14, 9, 18, "«asiento»"),
        ]
        for (code, book, chapter, verse, word) in right { XCTAssertEqual(corrected(code, book, chapter, verse), code, word) }
    }

    /// The interlinear sets the number of «lamentación» on «me»; on «oídme», where the verb has none of its own.
    func testMeIsNotALament() {
        XCTAssertEqual(corrected("H5204", 1, 20, 11), "H589", "«me»")
        XCTAssertEqual(corrected("H5204", 1, 23, 8), "H8085", "«oídme»: what that verse says goes first")
        XCTAssertEqual(corrected("H5204", 26, 27, 32), "H5204", "the lament over Tiro")
    }

    /// Two numbers that the Reina-Valera prints as one, and two that it divides in the wrong place.
    func testDigitsThatSlipped() {
        XCTAssertEqual(
            StrongSlips.corrected(raw: "tentaron <sup><num>H52541992</num></sup> a <sup><num>H853</num></sup>", book: 2, chapter: 17, verse: 7),
            "tentaron <sup><num>H5254</num></sup> a <sup><num>H853</num></sup>"
        )
        XCTAssertEqual(
            StrongSlips.corrected(raw: "es para conmigo <num>H41</num> <num>H3589</num>", book: 1, chapter: 31, verse: 5),
            "es para conmigo <num>H413</num> <num>H589</num>"
        )
    }

    /// «De» is H4480 in Hebrew and H4481 in Aramaic, whatever the Bible prints.
    func testAnAramaicNumberStaysInTheAramaicPassagesOnly() {
        let aramaic = [
            (1, 31, 47), (24, 10, 11), (15, 4, 8), (15, 4, 24), (15, 5, 1), (15, 6, 1), (15, 6, 18), (15, 7, 12), (15, 7, 26),
            (27, 2, 4), (27, 2, 49), (27, 3, 1), (27, 5, 31), (27, 7, 28),
        ]
        let hebrew = [
            (1, 1, 7), (1, 31, 46), (1, 31, 48), (24, 10, 10), (24, 10, 12), (15, 4, 7), (15, 6, 19), (15, 7, 11), (15, 7, 27), (15, 8, 1),
            (27, 1, 21), (27, 2, 3), (27, 8, 1), (4, 5, 8), (26, 5, 8),
        ]
        for (book, chapter, verse) in aramaic {
            for code in StrongSlips.aramaic.keys { XCTAssertEqual(corrected(code, book, chapter, verse), code, "\(book) \(chapter):\(verse)") }
        }
        for (book, chapter, verse) in hebrew {
            for (code, meant) in StrongSlips.aramaic { XCTAssertEqual(corrected(code, book, chapter, verse), meant, "\(book) \(chapter):\(verse)") }
        }
        // The Hebrew ones are put right in there. (In Génesis 31:47 only the name that Labán gives is Aramaic.)
        for (book, chapter, verse) in aramaic.dropFirst() {
            for (code, meant) in StrongSlips.hebrew { XCTAssertEqual(corrected(code, book, chapter, verse), meant, "\(book) \(chapter):\(verse)") }
        }
        for (book, chapter, verse) in hebrew + aramaic.prefix(1) {
            for code in ["H4438", "H559", "H5704", "H1931"] { XCTAssertEqual(corrected(code, book, chapter, verse), code, "\(book) \(chapter):\(verse)") }
        }
        XCTAssertEqual(StrongSlips.corrected(raw: "cuyo <num>H1931</num> reino <num>H4438</num> es", book: 27, chapter: 7, verse: 27), "cuyo <num>H1932</num> reino <num>H4437</num> es")
        XCTAssertEqual(corrected("H4598", 8, 3, 15), "H4598", "the mantle of Rut: Hebrew too")
        XCTAssertEqual(corrected("H783", 15, 7, 1), "H783", "Artajerjes")
        XCTAssertEqual(
            StrongSlips.corrected(raw: "de <sup><num>H4481</num></sup> la mano <num>H3027</num>", book: 9, chapter: 27, verse: 1),
            "de <sup><num>H4480</num></sup> la mano <num>H3027</num>"
        )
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

    /// One number for two words of a verse, and one of them is right: the interlinear says which by its Hebrew.
    func testAWordOfTheInterlinearSaysWhichOfTwoIsWrong() {
        func verse(_ mother: String) -> String {
            "<heb>\u{5D0}\u{5B4}\u{5DE}\u{5BC}</heb>5 <heb>ֹו</heb>6 <num>\(mother)</num>:NCcSFS, RBSM3 <blu>madre</blu> <heb>תֹּאמֶר</heb>2 <num>H559</num>:VqAmSF3 <blu>respondió:</blu>"
        }
        XCTAssertEqual(StrongSlips.corrected(raw: verse("H559"), book: 1, chapter: 27, verse: 13), verse("H517"), "«su madre dijo»")
        XCTAssertEqual(StrongSlips.corrected("H559", of: ["\u{5D0}\u{5B4}\u{5DE}\u{5BC}"], book: 1, chapter: 27, verse: 13), "H517")
        XCTAssertEqual(StrongSlips.corrected("H559", of: [], book: 1, chapter: 27, verse: 13), "H559", "in a Bible without the Hebrew")

        // The word counts that stands in the number's own cell, and not the one before the Spanish.
        let other = "<heb>\u{5D0}\u{5B4}\u{5DE}\u{5BC}</heb>5 <blu>madre</blu> <num>H559</num> <blu>respondió:</blu>"
        XCTAssertEqual(StrongSlips.corrected(raw: other, book: 1, chapter: 27, verse: 13), other)
        // (With a maqaf behind it, as it stands before «אֶרֶץ».)
        XCTAssertEqual(
            StrongSlips.corrected(raw: "<heb>עָם־</heb>5 <num>H5973</num> <blu>pueblo</blu>", book: 2, chapter: 3, verse: 7),
            "<heb>עָם־</heb>5 <num>H5971</num> <blu>pueblo</blu>"
        )
    }

    func testAWordMayHaveAnotherNumberInSomeVersesOnly() {
        func number(_ word: String, _ code: String, _ book: Int, _ chapter: Int, _ verse: Int) -> String {
            StrongSlips.corrected(code, of: [word], book: book, chapter: chapter, verse: verse)
        }
        XCTAssertEqual(number("אֵל", "H413", 1, 14, 18), "H410", "«Dios»")
        XCTAssertEqual(number("אֵל", "H413", 1, 19, 8), "H411", "«a estos varones»")
        XCTAssertEqual(number("אֵל", "H413", 26, 40, 48), "H352", "«poste»")
        XCTAssertEqual(number("אֶל", "H413", 1, 19, 8), "H413", "«a»: another word")
        XCTAssertEqual(number("זָרַע", "H2232", 1, 1, 29), "H2233", "«semilla»")
        XCTAssertEqual(number("זָרַע", "H2232", 7, 6, 3), "H2232", "«había sembrado»")
        // «Hazles entender» is two words, and printed with the number of a third.
        XCTAssertEqual(StrongSlips.corrected("H226", of: ["הוֹדַע", "אוֹת", "ָם"], book: 26, chapter: 43, verse: 11), "H3045")
        XCTAssertEqual(StrongSlips.corrected("H226", of: ["אוֹת", "ָם"], book: 26, chapter: 43, verse: 11), "H853", "«•», later in the verse")
        // A list may have the number that another list puts right.
        XCTAssertEqual(StrongSlips.corrected(raw: "<heb>דִּבְרֵי</heb>32 <heb>הַ</heb>33 <heb>יָּמִים</heb>34 <num>H4325</num>:NCcPMC, XD, NCcPMNH <blu>las crónicas</blu>", book: 12, chapter: 20, verse: 20),
                       "<heb>דִּבְרֵי</heb>32 <heb>הַ</heb>33 <heb>יָּמִים</heb>34 <num>H1697</num>:NCcPMC, XD, NCcPMNH <blu>las crónicas</blu>")
    }

    func testTheListOfWordsIsWhole() {
        let everywhere = StrongSlips.inWord.values.reduce(0) { $0 + $1.keys.count { $0.last?.isNumber == false } }
        XCTAssertEqual(everywhere, 773)
        XCTAssertEqual(StrongSlips.inWord.values.reduce(0) { $0 + $1.count } - everywhere, 114)
        // As many as are written: none twice, of which only the last would count.
        let written = StrongSlips.wordList.split(separator: "\n").reduce(0) { all, line in
            let parts = line.split(separator: " ").dropFirst(2), places = parts.count { $0.contains(".") }
            return all + (places == 0 ? parts.count : places * (parts.count - places))
        }
        XCTAssertEqual(written, 773 + 114)
        for (printed, words) in StrongSlips.inWord {
            for (word, meant) in words {
                for code in [printed, meant] { XCTAssertEqual(StrongResolve.normalizeStrong(code), code) }
                XCTAssertNotEqual(printed, meant, word)
                XCTAssertNil(StrongSlips.inWord[meant]?[word], "\(word) \(meant) is put right itself")
            }
        }
    }

    func testTheListIsWhole() {
        XCTAssertEqual(StrongSlips.table.count, 128)
        XCTAssertEqual(StrongSlips.table.values.reduce(0) { $0 + $1.stays.count }, 509)
        func parts(_ place: Int) -> (book: Int, chapter: Int, verse: Int) { (place / 1_000_000, place / 1000 % 1000, place % 1000) }
        func isAVerse(_ place: Int) -> Bool {
            let (book, chapter, verse) = parts(place)
            let known = BibleBooks.all.first { $0.number == book }
            return (1...(known?.chapters ?? 0)).contains(chapter) && verse > 0 && book < 40
        }
        for (printed, slip) in StrongSlips.table {
            for code in [printed, slip.meant] { XCTAssertEqual(StrongResolve.normalizeStrong(code), code) }
            XCTAssertNil(StrongSlips.table[slip.meant], "\(slip.meant) is put right itself")
            for place in slip.stays { XCTAssertTrue(isAVerse(place), "\(printed) \(place)") }
        }
        XCTAssertEqual(StrongSlips.inVerse.values.reduce(0) { $0 + $1.count }, 2489)
        XCTAssertEqual(StrongSlips.verseList.split(whereSeparator: \.isWhitespace).count { $0.contains(".") }, 2489, "a number once in a verse")
        for (place, slips) in StrongSlips.inVerse {
            XCTAssertTrue(isAVerse(place), "\(place)")
            let (book, chapter, verse) = parts(place)
            for (printed, meant) in slips {
                for code in [printed, meant] { XCTAssertEqual(StrongResolve.normalizeStrong(code), code) }
                XCTAssertNotEqual(printed, meant)
                XCTAssertEqual(corrected(printed, book, chapter, verse), meant)
                XCTAssertEqual(corrected(meant, book, chapter, verse), meant, "\(meant) is put right itself in \(place)")
            }
        }
        XCTAssertEqual([StrongSlips.aramaic.count, StrongSlips.hebrew.count], [12, 43])
        for (hebrew, aramaic) in StrongSlips.hebrew {
            for code in [aramaic, hebrew] { XCTAssertEqual(StrongResolve.normalizeStrong(code), code) }
            XCTAssertNil(StrongSlips.hebrew[aramaic], "\(aramaic) is put right itself")
            XCTAssertNil(StrongSlips.aramaic[hebrew], "\(hebrew) is Aramaic")
        }
        for (aramaic, hebrew) in StrongSlips.aramaic {
            for code in [aramaic, hebrew] {
                XCTAssertEqual(StrongResolve.normalizeStrong(code), code)
                XCTAssertNil(StrongSlips.table[code], "\(code) is in both")
            }
        }
    }
}
