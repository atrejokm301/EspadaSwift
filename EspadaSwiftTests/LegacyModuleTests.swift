import XCTest
import GRDB
@testable import Espada

/// Legacy e-Sword modules (.bblx / .cmtx / .dctx / .lexx) are judged by their content, never
/// by their extension: plain ones open, only real ciphertext stays locked. Port of the Mac's
/// 2026-11-18 rule (`blob_is_ciphertext`, `sample_ciphertext`, `detect_schema`).
final class LegacyModuleTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("LegacyModuleTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    /// The Mac's test generator (`port_tests.rs` `pseudo_random_bytes`), so both suites judge
    /// the same bytes.
    static func pseudoRandomBytes(_ n: Int, seed: UInt64) -> Data {
        var x = seed | 1
        var out = Data(capacity: n)
        for _ in 0..<n {
            x ^= x << 13
            x ^= x >> 7
            x ^= x << 17
            out.append(UInt8(truncatingIfNeeded: x >> 24))
        }
        return out
    }

    private static let spanish = "En el principio creó Dios los cielos y la tierra. Y la tierra estaba desordenada y vacía"

    private static func utf16LE(_ text: String) -> Data {
        var out = Data()
        for unit in text.utf16 {
            out.append(UInt8(unit & 0xFF))
            out.append(UInt8(unit >> 8))
        }
        return out
    }

    private static func cp1252(_ text: String) -> Data {
        text.data(using: .windowsCP1252) ?? Data()
    }

    // MARK: - The byte test

    func testCiphertextIsToldApartFromTextStoredAsBytes() {
        XCTAssertEqual(
            Self.pseudoRandomBytes(80, seed: 1).prefix(8).map { String(format: "%02x", $0) }.joined(),
            "400c6e5590e5eb14", "same generator as the Mac suite"
        )
        // e-Sword ciphertext: random-looking, a whole number of 16-byte blocks, short ones too.
        for (n, seed) in [(80, UInt64(1)), (96, 2), (176, 3), (512, 4)] {
            XCTAssertTrue(ESwordText.blobIsCiphertext(Self.pseudoRandomBytes(n, seed: seed)), "\(n) random bytes")
        }
        XCTAssertFalse(ESwordText.blobIsCiphertext(Data(Self.spanish.utf8.prefix(80))), "UTF-8 text")
        XCTAssertFalse(ESwordText.blobIsCiphertext(Self.utf16LE(Self.spanish).prefix(160)), "UTF-16 text")
        XCTAssertFalse(ESwordText.blobIsCiphertext(Self.cp1252(Self.spanish).prefix(80)), "Windows-1252 text")
        var zlib = Self.pseudoRandomBytes(96, seed: 9)
        zlib[0] = 0x78
        zlib[1] = 0x9C
        XCTAssertFalse(ESwordText.blobIsCiphertext(zlib), "zlib data is compressed text, not ciphertext")
        XCTAssertFalse(ESwordText.blobIsCiphertext(Self.pseudoRandomBytes(81, seed: 5)), "not a whole number of blocks")
        XCTAssertFalse(ESwordText.blobIsCiphertext(Self.pseudoRandomBytes(16, seed: 6)), "too short to tell")
        XCTAssertFalse(ESwordText.blobIsCiphertext(Data()), "empty")
    }

    func testAClippedCellIsJudgedByItsFullLength() {
        let prefix = Self.pseudoRandomBytes(4096, seed: 7)
        XCTAssertFalse(ESwordText.blobIsCiphertext(prefix, fullLength: 5000), "5 000 bytes is not whole blocks")
        XCTAssertTrue(ESwordText.blobIsCiphertext(prefix, fullLength: 8192))
        // Real text cut in the middle of «ó» (C3 | B3) is still text.
        var text = Data(String(repeating: "creó Dios los cielos y la tierra; ", count: 4).utf8)
        text.append(0xC3)
        while text.count % 16 != 0 { text.insert(0x20, at: 0) }
        XCTAssertFalse(ESwordText.blobIsCiphertext(text, fullLength: text.count * 4))
    }

    // MARK: - The catalog scan

    private func details(_ d: Database, title: String = "T") throws {
        try d.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Version INT)")
        try d.execute(sql: "INSERT INTO Details VALUES (?, ?, 1)", arguments: [title, title])
    }

    private func makeBible(_ name: String, cells: [DatabaseValueConvertible]) throws {
        let q = try DatabaseQueue(path: tempDir.appendingPathComponent(name).path)
        try q.write { d in
            try details(d)
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture)")
            for (i, cell) in cells.enumerated() {
                try d.execute(sql: "INSERT INTO Bible VALUES (1, 1, ?, ?)", arguments: [i + 1, cell])
            }
        }
    }

    private func scan() -> [String: ModuleInfo] {
        Dictionary(uniqueKeysWithValues: ModuleStore.scanFresh(tempDir).map { ($0.filename, $0) })
    }

    private var cipherCells: [Data] {
        (1...3).map { Self.pseudoRandomBytes(80 + 16 * $0, seed: UInt64($0)) }
    }

    func testCiphertextIsLockedWhateverTheExtension() throws {
        try makeBible("cifrada.bbli", cells: cipherCells)
        try makeBible("clara.bbli", cells: ["En el principio creó Dios los cielos y la tierra."])
        let found = scan()
        XCTAssertEqual(found["cifrada.bbli"]?.encrypted, true, "ciphertext stays 🔒 with a modern extension")
        XCTAssertEqual(found["clara.bbli"]?.encrypted, false)
    }

    /// The Mac's `legacy_bibles_dictionaries_and_lexicons_are_locked_only_when_their_text_is_ciphertext`.
    func testLegacyModulesAreLockedOnlyWhenTheirTextIsCiphertext() throws {
        try makeBible("clara.bblx", cells: ["En el principio creó Dios los cielos y la tierra."])
        try makeBible("cifrada.bblx", cells: cipherCells)
        for (name, table) in [("clara.dctx", "Dictionary"), ("clara.lexx", "Lexicon"), ("clara.refx", "Reference")] {
            let q = try DatabaseQueue(path: tempDir.appendingPathComponent(name).path)
            try q.write { d in
                try details(d)
                if table == "Reference" {
                    try d.execute(sql: "CREATE TABLE Reference (Chapter TEXT, Content TEXT)")
                    try d.execute(sql: "INSERT INTO Reference VALUES ('1', 'Un libro de referencia en texto llano.')")
                } else {
                    try d.execute(sql: "CREATE TABLE \(table) (Topic TEXT, Definition TEXT)")
                    try d.execute(sql: "INSERT INTO \(table) VALUES ('AMOR', 'Afecto profundo hacia otro.')")
                }
            }
        }
        let legacy = try DatabaseQueue(path: tempDir.appendingPathComponent("claro.cmtx").path)
        try legacy.write { d in
            try d.execute(sql: "CREATE TABLE Details (Description TEXT, Abbreviation TEXT, Comments TEXT, Version INT)")
            try d.execute(sql: "INSERT INTO Details VALUES ('Comentario antiguo', 'CA', '', 1)")
            try d.execute(sql: "CREATE TABLE Verses (Book INT, ChapterBegin INT, ChapterEnd INT, VerseBegin INT, VerseEnd INT, Comments TEXT)")
            try d.execute(sql: "INSERT INTO Verses VALUES (43, 3, 3, 16, 16, 'Porque de tal manera amó Dios al mundo.')")
        }
        let found = scan()
        for plain in ["clara.bblx", "clara.dctx", "clara.lexx", "clara.refx", "claro.cmtx"] {
            XCTAssertEqual(found[plain]?.encrypted, false, "\(plain): a plain legacy module opens")
        }
        XCTAssertEqual(found["cifrada.bblx"]?.encrypted, true, "ciphertext stays 🔒")
        XCTAssertEqual(found["claro.cmtx"]?.title, "Comentario antiguo")
    }

    /// The scan reads only the first bytes of a cell; a cut in the middle of «ó» must not turn
    /// UTF-8 text kept in a BLOB into UTF-16 garbage (and lock or mislabel the module).
    func testASampleCutInTheMiddleOfACharacterIsStillText() throws {
        // 511 ASCII bytes, then «ó» (C3 B3) straddling the 512-byte cut, then a Strong number.
        let text = String(repeating: "a", count: 510) + " ó dijo Dios G2316 y fue la luz"
        XCTAssertEqual(Array(text.utf8)[511], 0xC3)
        try makeBible("cortada.bbli", cells: [Data(text.utf8)])
        let db = try ModuleDatabase(path: tempDir.appendingPathComponent("cortada.bbli").path)
        let sample = try db.sampleText(kind: .bible)
        XCTAssertEqual(sample, String(repeating: "a", count: 510) + " ", "the cut tail is dropped, the text is kept")
        XCTAssertEqual(scan()["cortada.bbli"]?.encrypted, false)
    }

    func testTextKeptAsUTF16OrCP1252BytesIsNotLocked() throws {
        try makeBible("utf16.bbli", cells: [Self.utf16LE(Self.spanish), Self.utf16LE("Y dijo Dios: Sea la luz; y fue la luz.")])
        try makeBible("cp1252.bbli", cells: [Self.cp1252(Self.spanish), Self.cp1252("Y dijo Dios: Sea la luz; y fue la luz.")])
        let found = scan()
        XCTAssertEqual(found["utf16.bbli"]?.encrypted, false, "UTF-16 text in a BLOB is text")
        XCTAssertEqual(found["cp1252.bbli"]?.encrypted, false, "Windows-1252 text in a BLOB is text")
        let db = try ModuleDatabase(path: tempDir.appendingPathComponent("utf16.bbli").path)
        XCTAssertEqual(try db.loadChapter(book: 1, chapter: 1).first?.scripture, Self.spanish, "and the reader shows it")
    }

    func testMostOfTheSampledCellsDecide() throws {
        // The real TNM file's first cell is too regular to be flagged; the next two are.
        let dull = Self.cp1252(String(repeating: "amén amén amén ", count: 6)).prefix(96)
        try makeBible("dos-de-tres.bbli", cells: [Data(dull), cipherCells[0], cipherCells[1]])
        try makeBible("una-de-tres.bbli", cells: [cipherCells[0], Data(dull), Data(dull)])
        let found = scan()
        XCTAssertEqual(found["dos-de-tres.bbli"]?.encrypted, true)
        XCTAssertEqual(found["una-de-tres.bbli"]?.encrypted, false)
    }

    func testOnlyTheHeadAndTheMiddleOfATableAreProbed() throws {
        // Bounded on purpose: 200 text rows, then ciphertext only in the last rows.
        var cells: [DatabaseValueConvertible] = Array(repeating: "En el principio creó Dios.", count: 200)
        cells.append(contentsOf: cipherCells as [DatabaseValueConvertible])
        try makeBible("tardia.bbli", cells: cells)
        // Ciphertext from the middle on is still found.
        var half: [DatabaseValueConvertible] = Array(repeating: "", count: 100)
        half.append(contentsOf: (0..<100).map { Self.pseudoRandomBytes(96, seed: UInt64($0 + 1)) as DatabaseValueConvertible })
        try makeBible("mitad.bbli", cells: half)
        let db = try ModuleDatabase(path: tempDir.appendingPathComponent("tardia.bbli").path)
        XCTAssertTrue(try db.sampleCiphertext(kind: .bible), "the tail window finds them")
        let middle = try ModuleDatabase(path: tempDir.appendingPathComponent("mitad.bbli").path)
        XCTAssertTrue(try middle.sampleCiphertext(kind: .bible))
    }

    /// A damaged or hostile file can hold rowids at both ends of the integer range: the
    /// probe must not overflow (it runs at every launch; a trap there would end the app).
    func testRowidsAtTheEndsOfTheRangeDoNotCrashTheScan() throws {
        let q = try DatabaseQueue(path: tempDir.appendingPathComponent("extremos.bbli").path)
        try q.write { d in
            try details(d)
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture)")
            try d.execute(sql: "INSERT INTO Bible (rowid, Book, Chapter, Verse, Scripture) VALUES (-9223372036854775808, 1, 1, 1, 'En el principio.')")
            try d.execute(sql: "INSERT INTO Bible (rowid, Book, Chapter, Verse, Scripture) VALUES (9223372036854775807, 1, 1, 2, ?)", arguments: [cipherCells[0]])
        }
        let db = try ModuleDatabase(path: tempDir.appendingPathComponent("extremos.bbli").path)
        XCTAssertNoThrow(try db.sampleCiphertext(kind: .bible))
        XCTAssertNotNil(scan()["extremos.bbli"])
        XCTAssertEqual(SectionTitleRules.sampleRowids(lo: .min, hi: .max, want: 300).count, 300)
        XCTAssertEqual(SectionTitleRules.sampleRowids(lo: .min, hi: .max, want: 300).last, .max)
        XCTAssertEqual(SectionTitleRules.sampleRowids(lo: .max - 2, hi: .max, want: 50), [.max - 2, .max - 1, .max])
        XCTAssertNoThrow(try db.sampleEntries(kind: .bible))
    }

    /// A New-Testament-only ciphertext Bible that keeps empty rows for the Old: its blobs
    /// start past the middle of the table.
    func testCiphertextAfterManyEmptyRowsIsStillFound() throws {
        var cells: [DatabaseValueConvertible] = Array(repeating: "", count: 600)
        cells.append(contentsOf: (0..<200).map { Self.pseudoRandomBytes(96, seed: UInt64($0 + 1)) as DatabaseValueConvertible })
        try makeBible("solo-nt.bbli", cells: cells)
        var last: [DatabaseValueConvertible] = Array(repeating: "", count: 900)
        last.append(contentsOf: cipherCells as [DatabaseValueConvertible])
        try makeBible("al-final.bbli", cells: last)
        let found = scan()
        XCTAssertEqual(found["solo-nt.bbli"]?.encrypted, true)
        XCTAssertEqual(found["al-final.bbli"]?.encrypted, true, "the tail of the table is looked at too")
    }

    func testAnUnreadableFileStaysLockedAndAMissingTableDoesNotCrash() throws {
        try Data("esto no es SQLite".utf8).write(to: tempDir.appendingPathComponent("rota.bbli"))
        let q = try DatabaseQueue(path: tempDir.appendingPathComponent("sin-tabla.bbli").path)
        try q.write { try details($0) }
        let found = scan()
        XCTAssertEqual(found["rota.bbli"]?.encrypted, true)
        XCTAssertEqual(found["sin-tabla.bbli"]?.encrypted, false)
    }

    // MARK: - Legacy layouts

    func testLegacyTitleComesFromDescription() throws {
        let legacy = try DatabaseQueue(path: tempDir.appendingPathComponent("antigua.bbli").path)
        try legacy.write { d in
            try d.execute(sql: "CREATE TABLE Details (Description TEXT, Abbreviation TEXT, Comments TEXT, Version INT)")
            try d.execute(sql: "INSERT INTO Details VALUES ('Biblia  Reina Valera\nRevisión 1960', 'RV 1960', '', 1)")
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            try d.execute(sql: "INSERT INTO Bible VALUES (1, 1, 1, 'En el principio creó Dios los cielos y la tierra.')")
        }
        let both = try DatabaseQueue(path: tempDir.appendingPathComponent("moderna.bbli").path)
        try both.write { d in
            try d.execute(sql: "CREATE TABLE Details (Title TEXT, Description TEXT, Abbreviation TEXT, Version INT)")
            try d.execute(sql: "INSERT INTO Details VALUES ('El título', 'Una descripción larga', 'T', 1)")
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
        }
        let found = scan()
        XCTAssertEqual(found["antigua.bbli"]?.title, "Biblia Reina Valera Revisión 1960")
        XCTAssertEqual(found["antigua.bbli"]?.abbreviation, "RV 1960")
        XCTAssertEqual(found["moderna.bbli"]?.title, "El título", "Title wins when the module has one")
    }

    func testLegacyCommentaryTablesAreRead() throws {
        let path = tempDir.appendingPathComponent("antiguo.cmti").path
        let q = try DatabaseQueue(path: path)
        try q.write { d in
            try d.execute(sql: "CREATE TABLE Details (Description TEXT, Abbreviation TEXT, Comments TEXT, Version INT)")
            try d.execute(sql: "INSERT INTO Details VALUES ('Comentario antiguo', 'CA', '', 1)")
            try d.execute(sql: "CREATE TABLE Books (Book INT, Comments TEXT)")
            try d.execute(sql: "CREATE TABLE Chapters (Book INT, Chapter INT, Comments TEXT)")
            try d.execute(sql: "CREATE TABLE Verses (Book INT, ChapterBegin INT, ChapterEnd INT, VerseBegin INT, VerseEnd INT, Comments TEXT)")
            try d.execute(sql: "INSERT INTO Books VALUES (43, 'Nota del libro de Juan.')")
            try d.execute(sql: "INSERT INTO Chapters VALUES (43, 3, 'Nota del capítulo tres.')")
            try d.execute(
                sql: "INSERT INTO Verses VALUES (43, 3, 3, 16, 16, ?)",
                arguments: [#"\par {\cf2\b 16.} {\i Amó Dios al mundo:} véase {\cf11\ul Rom_5:8}.\par "#]
            )
        }
        let db = try ModuleDatabase(path: path)
        let entries = try db.loadCommentary(book: 43, chapter: 3, verse: 16, includeVerse: true, includeChapter: true, includeBook: true)
        XCTAssertEqual(entries.map(\.scope), ["verse", "chapter", "book"])
        let verse = try XCTUnwrap(entries.first?.plain)
        XCTAssertTrue(verse.contains("Amó Dios al mundo"), verse)
        XCTAssertTrue(verse.contains("Rom 5:8"), verse)
        XCTAssertFalse(verse.contains("\\") || verse.contains("{") || verse.contains("}"), verse)
        XCTAssertTrue(try db.hasCommentaryHit(book: 43, chapter: 3, verse: 16))
        XCTAssertFalse(try db.hasCommentaryHit(book: 44, chapter: 1, verse: 1))
        XCTAssertEqual(try db.sampleText(kind: .commentary).isEmpty, false, "the scan samples the legacy tables too")
        XCTAssertEqual(scan()["antiguo.cmti"]?.title, "Comentario antiguo")
    }

    func testModernCommentaryTablesStillWin() throws {
        let path = tempDir.appendingPathComponent("moderno.cmti").path
        let q = try DatabaseQueue(path: path)
        try q.write { d in
            try details(d)
            try d.execute(sql: "CREATE TABLE VerseCommentary (Book INT, ChapterBegin INT, VerseBegin INT, ChapterEnd INT, VerseEnd INT, Comments TEXT)")
            try d.execute(sql: "INSERT INTO VerseCommentary VALUES (43, 3, 16, 3, 16, '<p>Nota moderna.</p>')")
            // A table that merely shares a legacy name but not its columns is ignored.
            try d.execute(sql: "CREATE TABLE Books (Id INT, Name TEXT)")
        }
        let db = try ModuleDatabase(path: path)
        let entries = try db.loadCommentary(book: 43, chapter: 3, verse: 16, includeVerse: true, includeChapter: true, includeBook: true)
        XCTAssertEqual(entries.map(\.plain), ["Nota moderna."])
    }
}
