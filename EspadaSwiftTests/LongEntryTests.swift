import GRDB
import XCTest
@testable import Espada

/// The longest entries of dictionaries, lexicons and commentaries are read whole, in pieces. The
/// texts are invented; the shapes are those of real modules.
final class LongEntryTests: XCTestCase {
    // MARK: - Cutting

    /// A concordance: a line for each verse.
    static func concordance(verses: Int, line: (String) -> String = { "<p>\($0)</p>" }) -> String {
        (0..<verses).map { n in
            line("<ref>Gén \(n / 30 % 50 + 1):\(n % 30 + 1)</ref> as&iacute; dice, &laquo;l&raquo;, la l&iacute;nea <b>n&uacute;mero \(n)</b> de la prueba. <num>H430</num>")
        }.joined()
    }

    private func letters(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    func test_piecesPutTogether_areTheEntry() {
        let shapes: [(name: String, raw: String)] = [
            ("paragraphs", Self.concordance(verses: 900)),
            ("line breaks", Self.concordance(verses: 900) { $0 + "<br>" }),
            ("one table", "<table><tr>" + Self.concordance(verses: 900) { "<td>\($0)</td>" } + "</tr></table>"),
            ("one paragraph", "<p>" + Self.concordance(verses: 900) { $0 + " " } + "</p>"),
            ("words alone", (0..<12_000).map { "palabra\($0)" }.joined(separator: " ")),
            ("a long list, then a long paragraph", Self.concordance(verses: 300) { "<li>\($0)</li>" } + "<p>" + Self.concordance(verses: 300) { $0 + " " }),
        ]
        for (name, raw) in shapes {
            let pieces = EntryCut.pieces(of: raw)
            XCTAssertGreaterThan(pieces.count, 5, name)
            XCTAssertEqual(pieces.map(\.raw).joined(), raw, name)
            XCTAssertLessThanOrEqual(pieces.map(\.raw.utf8.count).max() ?? 0, 8_600, "\(name): about a screen each")
            let texts = pieces.map { ESwordText.studyPlain($0.raw) }
            XCTAssertEqual(letters(texts.joined()), letters(ESwordText.studyPlain(raw)), "\(name): reads as the whole does")
            XCTAssertFalse(texts.contains { $0.contains("<") || $0.contains("&") }, "\(name): no tag nor letter cut in two")
        }
    }

    func test_paragraphsStayWhole_andALineWithoutAnEndIsCutBeforeAReference() {
        let lines = EntryCut.pieces(of: Self.concordance(verses: 900))
        XCTAssertTrue(lines.allSatisfy { !$0.continues && $0.raw.hasPrefix("<p>") && $0.raw.hasSuffix("</p>") })
        let one = EntryCut.pieces(of: "<p>" + Self.concordance(verses: 900) { $0 + " " } + "</p>")
        XCTAssertFalse(one[0].continues)
        XCTAssertTrue(one.dropFirst().allSatisfy { $0.continues && $0.raw.hasPrefix("<ref>") })
        // Prose: where a sentence ends.
        let prose = EntryCut.pieces(of: "<p>" + String(repeating: "Una frase de la prueba, con su coma, que no es corta. ¿Y otra? ", count: 900) + "</p>")
        XCTAssertGreaterThan(prose.count, 5)
        XCTAssertTrue(prose.dropLast().allSatisfy { $0.raw.hasSuffix(". ") || $0.raw.hasSuffix("? ") }, prose.map { String($0.raw.suffix(12)) }.description)
        // Without a reference: between two words, but not in the middle of one that names a verse.
        let bare = EntryCut.pieces(of: String(repeating: "véase Gén 1:5 y 1 Cor 13:4 ", count: 2_000))
        XCTAssertTrue(bare.dropFirst().allSatisfy { !["1", "5", "13", "4"].contains($0.raw.prefix { !$0.isWhitespace && $0 != ":" }) }, bare.map { String($0.raw.prefix(12)) }.description)
    }

    func test_aStrayRTFWordInHTML_isNoReasonToCutTheEntryShort() {
        let raw = Self.concordance(verses: 900) { "<p>\\par\($0)</p>" }
        XCTAssertTrue(EntryCut.comesApart(raw))
        let texts = EntryCut.pieces(of: raw).map { ESwordText.studyPlain($0.raw) }
        XCTAssertEqual(letters(texts.joined()), letters(ESwordText.studyPlain(raw)))
        XCTAssertFalse(texts.contains { $0.contains("\\") })
        for rtf in ["{\\rtf1 hola}", "\\par \\par {\\qc \\b Título\\par } En el principio", "{\\b a}", "<p>Uno</p>{\\b dos\\par }"] {
            XCTAssertFalse(EntryCut.comesApart(rtf), rtf)
        }
    }

    func test_picturesStylesAndScripts_areLeftOut() {
        // A module of maps writes them into the entry itself: the first 120 000 characters were all
        // picture, and what was cut in its middle showed as text.
        let picture = "<img alt=\"mapa\" src=\"data:image/png;base64," + String(repeating: "iVBORw0KGgo", count: 30_000) + "\">"
        let raw = "<p>Antes del mapa.</p><style>p { color: red }</style>" + picture + "<p>Después, a &lt; b.</p>" + "<SCRIPT>var x = '<b>'</SCRIPT><p>Fin.</p>"
        XCTAssertEqual(EntryCut.withoutPictures(raw), "<p>Antes del mapa.</p>  <p>Después, a &lt; b.</p> <p>Fin.</p>")
        let small = "<p>Texto <img src=\"mapa.png\"> y una <b>palabra</b>.</p>"
        XCTAssertEqual(EntryCut.withoutPictures(small), small)
        // One that is never closed takes the rest with it, as it does for the reader.
        XCTAssertEqual(EntryCut.withoutPictures("a <style>p {}"), "a <style>p {}")
        XCTAssertEqual(EntryCut.withoutPictures("a < b"), "a < b")
    }

    // MARK: - Reading on

    @MainActor
    private func readAll(_ entry: LongEntry, file: StaticString = #filePath, line: UInt = #line) {
        let end = Date().addingTimeInterval(20)
        while !entry.isWhole, Date() < end {
            entry.readOn()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertTrue(entry.isWhole, "read to the end", file: file, line: line)
    }

    @MainActor
    func test_everyVerseOfALongEntry_isALink() {
        let entry = LongEntry(Self.concordance(verses: 1_500), rules: nil)
        XCTAssertFalse(entry.isWhole)
        XCTAssertTrue(entry.beginning.hasPrefix("Gén 1:1 así dice, «l», la línea número 0 de la prueba"), String(entry.beginning.prefix(80)))
        XCTAssertTrue(entry.beginning.hasSuffix("…"))
        let first = entry.pieces
        readAll(entry)
        XCTAssertEqual(Array(entry.pieces.prefix(first.count)), first, "what is on the screen stays")
        XCTAssertEqual(entry.pieces.map(\.id), Array(entry.pieces.indices))
        let verses = entry.pieces.flatMap { StudyLinkParser.findLinks(in: $0.plain) }.filter { if case .verse = $0 { true } else { false } }
        XCTAssertEqual(verses.count, 1_500)
        XCTAssertFalse(entry.beginning.hasSuffix("…"), "there is no more")
    }

    @MainActor
    func test_titlesStandInTheirPieces() throws {
        // Invented works, each under its title, as a combined dictionary stores them.
        func work(_ title: String, _ verses: Int) -> String { "<p align=center><b>\(title)</b></p>" + Self.concordance(verses: verses) }
        let works = [("Diccionario Uno", 200), ("Diccionario Dos", 3), ("Diccionario Tres", 260)]
        let sample = (0..<60).map { n in works.map { work($0.0, 1 + n % 3) }.joined() }
        let rules = SectionTitleRules.learn(sample)
        XCTAssertEqual(rules.texts, Set(works.map(\.0)))
        let raw = "<p>Una entrada con apertura.</p>" + works.map { work($0.0, $0.1) }.joined()
        XCTAssertTrue(EntryCut.isLong(raw))
        let entry = LongEntry(raw, rules: rules)
        XCTAssertTrue(entry.hasTitles)
        readAll(entry)
        XCTAssertEqual(entry.pieces.map(\.title).filter { !$0.isEmpty }, works.map(\.0))
        XCTAssertEqual(entry.pieces.first?.plain, "Una entrada con apertura.")
        let second = try XCTUnwrap(entry.pieces.first { $0.title == "Diccionario Dos" })
        XCTAssertEqual(StudyLinkParser.findLinks(in: second.plain).filter { if case .verse = $0 { true } else { false } }.count, 3, "its own text, and no more")
        XCTAssertFalse(LongEntry(raw, rules: nil).hasTitles)
    }

    // MARK: - Out of a module

    func test_modulesGiveLongEntriesInPieces_andTheOthersAsBefore() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("largas-\(UUID().uuidString).dcti").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let long = Self.concordance(verses: 1_500), short = Self.concordance(verses: 40)
        let picture = "<p>Un mapa.</p><img src=\"data:image/png;base64," + String(repeating: "iVBORw0KGgo", count: 20_000) + "\"><p>Su leyenda.</p>"
        let rtf = "{\\rtf1\\ansi " + String(repeating: "una l\\'ednea m\\'e1s\\par ", count: 6_000) + "}"
        try DatabaseQueue(path: path).write { db in
            try db.execute(sql: "CREATE TABLE Dictionary (Topic TEXT, Definition TEXT)")
            for (topic, text) in [("LARGA", long), ("CORTA", short), ("MAPA", picture), ("VIEJA", rtf)] {
                try db.execute(sql: "INSERT INTO Dictionary VALUES (?, ?)", arguments: [topic, text])
            }
            try db.execute(sql: "CREATE TABLE VerseCommentary (Book INT, ChapterBegin INT, VerseBegin INT, ChapterEnd INT, VerseEnd INT, Comments TEXT)")
            for (verse, text) in [(1, long), (2, short)] {
                try db.execute(sql: "INSERT INTO VerseCommentary VALUES (1, 1, ?, 1, ?, ?)", arguments: [verse, verse, text])
            }
        }
        let module = try ModuleDatabase(path: path)
        func entry(_ topic: String) throws -> DictEntry { try XCTUnwrap(module.dictionaryLookup(query: topic).first { $0.topic == topic }, topic) }

        let whole = try XCTUnwrap(try entry("LARGA").long)
        XCTAssertFalse(whole.isWhole)
        XCTAssertEqual(try entry("LARGA").sections, [])

        let asBefore = try entry("CORTA")
        XCTAssertNil(asBefore.long)
        XCTAssertEqual(asBefore.plain, ESwordText.studyPlain(short))

        XCTAssertNil(try entry("MAPA").long, "without its picture it is a short one")
        XCTAssertEqual(try entry("MAPA").plain, "Un mapa. Su leyenda.")

        let old = try entry("VIEJA")
        XCTAssertNil(old.long)
        XCTAssertTrue(old.plain.hasPrefix("una línea más una línea más") && old.plain.hasSuffix("…"), String(old.plain.prefix(60)))

        let notes = try module.loadCommentary(book: 1, chapter: 1, verse: 1, includeVerse: true, includeChapter: false, includeBook: false)
        XCTAssertNotNil(notes.first?.long)
        let brief = try module.loadCommentary(book: 1, chapter: 1, verse: 2, includeVerse: true, includeChapter: false, includeBook: false)
        XCTAssertNil(try XCTUnwrap(brief.first).long)
        XCTAssertEqual(brief.first?.plain, ESwordText.studyPlain(short))
    }
}
