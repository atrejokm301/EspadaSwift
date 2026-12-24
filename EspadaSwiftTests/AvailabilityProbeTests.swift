import GRDB
import XCTest
@testable import Espada

/// The badge probe: which modules have something for the verse (commentaries) or the word
/// (dictionaries, lexicons). Placeholder notes only — never Bible text.
final class AvailabilityProbeTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AvailabilityProbeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeCommentary(_ name: String, notesOn verses: [(book: Int, chapter: Int, verse: Int)]) throws -> String {
        let path = tempDir.appendingPathComponent("\(name).cmti").path
        let db = try DatabaseQueue(path: path)
        try db.write { d in
            try d.execute(sql: "CREATE TABLE Details (Description TEXT, Abbreviation TEXT, Comments TEXT, Version INT)")
            try d.execute(sql: "INSERT INTO Details VALUES (?, ?, '', 1)", arguments: [name, name])
            try d.execute(sql: "CREATE TABLE Verses (Book INT, ChapterBegin INT, ChapterEnd INT, VerseBegin INT, VerseEnd INT, Comments TEXT)")
            for at in verses {
                try d.execute(
                    sql: "INSERT INTO Verses VALUES (?, ?, ?, ?, ?, 'Nota de prueba.')",
                    arguments: [at.book, at.chapter, at.chapter, at.verse, at.verse]
                )
            }
        }
        return path
    }

    func test_probe_marksTheCommentariesWithANoteOnTheVerse() throws {
        let covers = try makeCommentary("cubre", notesOn: [(40, 23, 5)])
        let other = try makeCommentary("otro", notesOn: [(40, 23, 6)])
        let gone = tempDir.appendingPathComponent("borrado.cmti").path
        let probed = ModuleStore.probeAvailability(
            kind: .commentary, paths: [covers, other, gone],
            book: 40, chapter: 23, verse: 5, query: ""
        )
        XCTAssertEqual(probed.found, [covers: true, other: false, gone: false])
        XCTAssertFalse(probed.unsure, "a module that is gone is no doubt")
    }

    func test_probe_stopsBeforeTheNextModule_onceCancelled() throws {
        let paths = try (0..<4).map { try makeCommentary("c\($0)", notesOn: [(40, 23, 5)]) }
        var asked = 0
        let probed = ModuleStore.probeAvailability(
            kind: .commentary, paths: paths,
            book: 40, chapter: 23, verse: 5, query: "",
            isCancelled: {
                asked += 1
                return asked > 2
            }
        )
        XCTAssertEqual(Set(probed.found.keys), Set(paths.prefix(2)), "the two modules probed before the stop, and no more")
    }

    func test_probeAsync_aCancelledTask_stopsEarly_anUncancelledOne_probesThemAll() async throws {
        // A new tap cancels the task that asked: the probe ends at the next module rather
        // than running through every module of the library.
        let paths = try (0..<40).map { try makeCommentary("d\($0)", notesOn: [(40, 23, 5)]) }
        let store = ModuleStore()
        let cancelled = Task {
            await store.probeAvailabilityAsync(kind: .commentary, paths: paths, book: 40, chapter: 23, verse: 5, query: "")
        }
        cancelled.cancel()
        let partial = await cancelled.value
        XCTAssertLessThan(partial.found.count, paths.count, "stopped early")

        let all = await store.probeAvailabilityAsync(kind: .commentary, paths: paths, book: 40, chapter: 23, verse: 5, query: "")
        XCTAssertEqual(all.found.count, paths.count)
        XCTAssertTrue(all.found.values.allSatisfy { $0 }, "every one has a note on the verse")
    }

    /// A module that could not be opened just then (here a folder where the file should be)
    /// answers «nothing», but the answer is not kept; one that is not a database at all will
    /// be the same next time.
    func test_probe_isUnsure_onlyWhenAModuleMayReadNextTime() throws {
        let good = try makeCommentary("buena", notesOn: [(40, 23, 5)])
        let folder = tempDir.appendingPathComponent("carpeta.cmti")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let notADatabase = tempDir.appendingPathComponent("texto.cmti")
        try Data(repeating: 0x41, count: 4096).write(to: notADatabase)

        let withFolder = ModuleStore.probeAvailability(
            kind: .commentary, paths: [good, folder.path], book: 40, chapter: 23, verse: 5, query: ""
        )
        XCTAssertEqual(withFolder.found, [good: true, folder.path: false])
        XCTAssertTrue(withFolder.unsure)

        let withText = ModuleStore.probeAvailability(
            kind: .commentary, paths: [good, notADatabase.path], book: 40, chapter: 23, verse: 5, query: ""
        )
        XCTAssertEqual(withText.found, [good: true, notADatabase.path: false])
        XCTAssertFalse(withText.unsure)
    }

    // MARK: - What the badges were probed for

    private func keys(verse: Int = 5, word: String = "amor", codes: [String] = [], lexicon: String = "G26",
                      commentaries: [String] = ["a.cmti", "b.cmti"], dictionaries: [String] = ["d.dcti"],
                      lexicons: [String] = ["l.lexi"], catalog: Int = 1)
        -> (commentary: StudySession.AvailabilityKey, dictionary: StudySession.AvailabilityKey, lexicon: StudySession.AvailabilityKey) {
        StudySession.availabilityKeys(
            book: 40, chapter: 23, verse: verse, words: [word], codes: codes, lexiconQuery: lexicon,
            commentaries: commentaries, dictionaries: dictionaries, lexicons: lexicons, catalog: catalog
        )
    }

    func test_keys_aVerseTapKeepingTheWord_asksOnlyTheCommentariesAgain() {
        let before = keys(), after = keys(verse: 6)
        XCTAssertNotEqual(before.commentary, after.commentary)
        XCTAssertEqual(before.dictionary, after.dictionary)
        XCTAssertEqual(before.lexicon, after.lexicon)
    }

    func test_keys_anotherWord_asksTheDictionariesAndLexiconsAgain() {
        let before = keys(), after = keys(word: "gracia", lexicon: "G5485")
        XCTAssertEqual(before.commentary, after.commentary)
        XCTAssertNotEqual(before.dictionary, after.dictionary)
        XCTAssertNotEqual(before.lexicon, after.lexicon)
        XCTAssertEqual(keys().lexicon, keys(word: "caridad").lexicon, "the lexicons go by the Strong code")
    }

    /// (Vine has its entries under the numbers.)
    func test_keys_theSameWordWithAnotherNumber_asksTheDictionariesAgain() {
        func key(_ number: String?) -> StudySession.AvailabilityKey {
            StudySession.availabilityKeys(
                book: 40, chapter: 23, verse: 5, words: ["tierra"], number: number, lexiconQuery: "",
                commentaries: [], dictionaries: ["d.dcti"], lexicons: [], catalog: 1
            ).dictionary
        }
        XCTAssertNotEqual(key("H776"), key("H127"))
        XCTAssertNotEqual(key("H776"), key(nil))
        XCTAssertEqual(key("H776"), key("H776"))
        // The article of its meaning goes by all of its numbers.
        XCTAssertNotEqual(keys(codes: ["amó", "G25"]).dictionary, keys(codes: ["amó", "G26"]).dictionary)
        XCTAssertNotEqual(keys(codes: ["amó", "G25"]).dictionary, keys().dictionary)
    }

    func test_keys_otherModulesOrANewCatalog_askEverythingAgain() {
        XCTAssertNotEqual(keys().commentary, keys(commentaries: ["a.cmti"]).commentary)
        XCTAssertNotEqual(keys().dictionary, keys(dictionaries: ["d.dcti", "e.dcti"]).dictionary)
        XCTAssertNotEqual(keys().lexicon, keys(lexicons: []).lexicon)
        let replaced = keys(catalog: 2)
        XCTAssertNotEqual(keys().commentary, replaced.commentary, "a module replaced under the same name")
        XCTAssertNotEqual(keys().dictionary, replaced.dictionary)
        XCTAssertNotEqual(keys().lexicon, replaced.lexicon)
    }

    @MainActor
    func test_catalogGeneration_movesOnEachScan() async {
        let store = ModuleStore()
        let before = store.catalogGeneration
        await store.rescan()
        XCTAssertEqual(store.catalogGeneration, before + 1)
    }
}
