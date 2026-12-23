import XCTest
@testable import Espada

/// Where the words of the verse open for study stand in the text the reader draws
/// (`VerseWordMap`): the taps laid over the page must land on the right word.
final class VerseWordMapTests: XCTestCase {
    private func word(_ text: String) -> VerseToken { VerseToken(kind: .word, text: text) }
    private func strong(_ text: String) -> VerseToken { VerseToken(kind: .strong, text: text) }

    /// What the drawn text holds at each place.
    private func drawn(at places: [VerseWordMap.Place], in text: String) -> [String] {
        let units = Array(text.utf16)
        return places.map { String(decoding: units[$0.range], as: UTF16.self) }
    }

    func test_tokenizedVerse_everyWordStandsWhereItIsDrawn() {
        let text = "La luz, y la palabra: ¿dónde está la luz?"
        let tokens = VerseTokenizer.tokenize(rawScripture: text, verse: 1)
        let places = VerseWordMap.places(of: tokens, in: text)
        XCTAssertEqual(drawn(at: places, in: text), ["La", "luz", "y", "la", "palabra", "dónde", "está", "la", "luz"])
        XCTAssertEqual(places.map { tokens[$0.token].text }, drawn(at: places, in: text), "each place is its own token's")
    }

    func test_repeatedWord_keepsItsOwnPlace() {
        let tokens = ["la", "paz", "la", "paz", "la"].map(word)
        let places = VerseWordMap.places(of: tokens, in: "la paz, la paz, la")
        XCTAssertEqual(places.map(\.token), [0, 1, 2, 3, 4])
        XCTAssertEqual(places.map(\.range), [0..<2, 3..<6, 8..<10, 11..<14, 16..<18])
    }

    func test_wordTheReaderDoesNotDraw_isLeftOut_andTheRestStayPut() {
        // A tagged Bible's grammar codes are tokens; the reader leaves them out.
        let text = "La luz del camino"
        let tokens = ["La", "TART", "luz", "NNSN", "del", "camino"].map(word)
        let places = VerseWordMap.places(of: tokens, in: text)
        XCTAssertEqual(places.map(\.token), [0, 2, 4, 5])
        XCTAssertEqual(drawn(at: places, in: text), ["La", "luz", "del", "camino"])
    }

    func test_wordDrawnButNotAToken_takesNoOtherWordsPlace() {
        let text = "La gran luz del camino"
        let tokens = ["La", "luz", "camino"].map(word)
        XCTAssertEqual(drawn(at: VerseWordMap.places(of: tokens, in: text), in: text), ["La", "luz", "camino"])
    }

    func test_strongNumbers_havePlacesOnlyWhereTheyAreDrawn() {
        let tokens = [word("La"), word("luz"), strong("G5457"), word("brilla"), strong("G5316")]
        let withCodes = "La luz\u{00A0}G5457 brilla\u{00A0}G5316."
        XCTAssertEqual(
            drawn(at: VerseWordMap.places(of: tokens, in: withCodes), in: withCodes),
            ["La", "luz", "G5457", "brilla", "G5316"]
        )
        let reading = "La luz brilla."
        let places = VerseWordMap.places(of: tokens, in: reading)
        XCTAssertEqual(places.map(\.token), [0, 1, 3])
        XCTAssertEqual(drawn(at: places, in: reading), ["La", "luz", "brilla"])
    }

    func test_places_countAsTextLayoutDoes_inUTF16() {
        // An emoji is two units; an accent set apart from its letter is one more.
        let text = "🕊️ corazo\u{0301}n y paz"
        let tokens = ["corazo\u{0301}n", "y", "paz"].map(word)
        let places = VerseWordMap.places(of: tokens, in: text)
        XCTAssertEqual(drawn(at: places, in: text), ["corazo\u{0301}n", "y", "paz"])
        XCTAssertEqual(places.first?.range.lowerBound, "🕊️ ".utf16.count)
    }

    func test_nothingToFind_isEmpty() {
        XCTAssertEqual(VerseWordMap.places(of: [], in: "La luz"), [])
        XCTAssertEqual(VerseWordMap.places(of: [word("luz")], in: ""), [])
        XCTAssertEqual(VerseWordMap.places(of: [word("luz")], in: "1, 2, 3."), [])
        XCTAssertEqual(VerseWordMap.places(of: [word("luz")], in: "sin esa palabra"), [])
    }
}
