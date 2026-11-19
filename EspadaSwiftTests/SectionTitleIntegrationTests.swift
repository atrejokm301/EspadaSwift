import XCTest
import GRDB
@testable import Espada

/// Section titles of combined modules, through the store, the session and the index browser:
/// the first entry read from a module is drawn without them, the module is learned once in the
/// background, and from then on its entries come cut at their titles.
@MainActor
final class SectionTitleIntegrationTests: XCTestCase {
    private var tempDir: URL!
    private var store: ModuleStore!
    /// Unique file names: learned rules are remembered per file name.
    private let tag = UUID().uuidString.prefix(8)

    private static let savedKeys = ["espada.selectedWord", "espada.strongCode", "espada.lexicon", "espada.lexicon.filename"]
    private var savedDefaults: [String: Any] = [:]

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("SectionTitleIntegration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        store = ModuleStore()
        let d = UserDefaults.standard
        savedDefaults = Self.savedKeys.reduce(into: [:]) { $0[$1] = d.object(forKey: $1) }
    }

    override func tearDownWithError() throws {
        // Nothing of these throwaway modules stays in the app's learned-titles file.
        for name in (try? FileManager.default.contentsOfDirectory(atPath: tempDir.path)) ?? [] {
            SectionTitleStore.shared.forget(path: tempDir.appendingPathComponent(name).path)
        }
        store = nil
        let d = UserDefaults.standard
        for key in Self.savedKeys {
            if let v = savedDefaults[key] { d.set(v, forKey: key) } else { d.removeObject(forKey: key) }
        }
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func entry(_ i: Int) -> String {
        func title(_ t: String, first: Bool) -> String {
            let span = #"<span style="font-weight:bold;text-decoration:underline ;">\#(t)</span>"#
            return first ? "<p>\(span)</p>" : #"<p><span style="font-weight:bold;">----</span><br />\#(span)</p>"#
        }
        return title("Diccionario Strong", first: true) + "<p>definición número \(i): amor.</p>"
            + title("Diccionario Tuggy", first: false) + "<p>uso número \(i).</p>"
            + title("Diccionario Swanson", first: false) + "<p>nota número \(i).</p>"
    }

    private func makeCombinedLexicon() throws -> String {
        let path = tempDir.appendingPathComponent("combinado-\(tag).lexi").path
        let q = try DatabaseQueue(path: path)
        try q.write { d in
            try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            for i in 1...60 {
                try d.execute(sql: "INSERT INTO Lexicon VALUES (?, ?)", arguments: ["G\(i)", self.entry(i)])
            }
        }
        return path
    }

    private func waitFor(_ condition: () -> Bool, timeout: TimeInterval = 8) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < end else { return XCTFail("timed out") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private let titles = ["Diccionario Strong", "Diccionario Tuggy", "Diccionario Swanson"]

    func testALexiconIsLearnedOnceAndItsEntriesComeCutAtTheirTitles() async throws {
        let path = try makeCombinedLexicon()
        let before = try await store.lookupLexiconAsync(modulePath: path, strong: "G5")
        XCTAssertEqual(before?.sections, [], "not learned yet: the entry as it always was")
        XCTAssertEqual(before?.titlesWereKnown, false, "and it says so, so it is read again later")
        XCTAssertTrue(before?.plain.contains("Diccionario Tuggy") == true)

        let learned = await store.learnSectionTitlesIfNeeded(modulePath: path, kind: .lexicon)
        XCTAssertTrue(learned, "the module has titles")
        let after = try await store.lookupLexiconAsync(modulePath: path, strong: "G5")
        XCTAssertEqual(after?.sections.map(\.title), titles)
        XCTAssertEqual(after?.titlesWereKnown, true)
        XCTAssertEqual(after?.sections.first?.plain, "definición número 5: amor.")
        XCTAssertEqual(after?.plain, before?.plain, "the entry's own text is untouched")
        // Asked again, the answer is the same and nothing is read again: once per module.
        let again = await store.learnSectionTitlesIfNeeded(modulePath: path, kind: .lexicon)
        XCTAssertTrue(again)
        let fresh = await SectionTitleStore.shared.learnIfNeeded(path: path, kind: .lexicon)
        XCTAssertEqual(fresh?.fresh, false, "already known")

        // A topic opened by row gets them too; an index preview never does.
        let db = try ModuleDatabase(path: path)
        let row = try XCTUnwrap(try db.allTopics(prefer: "lexicon").first)
        let opened = try await store.topicEntryAsync(modulePath: path, rowid: row.rowid, prefer: "lexicon")
        XCTAssertEqual(opened?.sections.map(\.title), titles)

        // Another launch: the rules are attached as soon as the module is opened.
        let relaunched = ModuleStore()
        let first = try await relaunched.lookupLexiconAsync(modulePath: path, strong: "G7")
        XCTAssertEqual(first?.sections.map(\.title), titles)
    }

    func testTheLexiconPanelIsRedrawnWhenItsTitlesArrive() async throws {
        let path = try makeCombinedLexicon()
        let session = StudySession()
        session.store = store
        session.activeLexiconPath = path
        session.searchLexicon("G9")
        try await waitFor { session.lexiconEntry != nil }
        XCTAssertEqual(session.lexiconEntry?.topic, "G9")
        try await waitFor { session.lexiconEntry?.sections.isEmpty == false }
        XCTAssertEqual(session.lexiconEntry?.sections.map(\.title), titles, "learned in the background, then drawn")
        XCTAssertEqual(session.lexiconEntry?.topic, "G9")
        // The next number has them at once.
        session.searchLexicon("G10")
        try await waitFor { session.lexiconEntry?.topic == "G10" }
        XCTAssertEqual(session.lexiconEntry?.sections.map(\.title), titles)
    }

    /// Review finding: the user moves to another number while the module is still being
    /// learned. The number on screen when the learning ends is the one that gets its titles.
    func testANumberOpenedWhileTheModuleIsBeingLearnedGetsItsTitlesToo() async throws {
        let path = try makeCombinedLexicon()
        let session = StudySession()
        session.store = store
        session.activeLexiconPath = path
        session.searchLexicon("G9")
        session.searchLexicon("G12")
        try await waitFor { session.lexiconEntry?.topic == "G12" }
        try await waitFor { session.lexiconEntry?.sections.isEmpty == false }
        XCTAssertEqual(session.lexiconEntry?.topic, "G12")
        XCTAssertEqual(session.lexiconEntry?.sections.map(\.title), titles)
    }

    /// The learning ends while an entry is being read: the entry came without titles, yet by
    /// the time anyone looks the titles are «known». The entry itself says how it was read,
    /// so it is still read again — and what is read from then on has them.
    func testAnEntryReadJustBeforeTheTitlesArrivedIsReadAgain() async throws {
        let path = try makeCombinedLexicon()
        let untitled = try await store.lookupLexiconAsync(modulePath: path, strong: "G3")
        XCTAssertEqual(untitled?.titlesWereKnown, false)
        // Someone else's learning ends now (known to the app, not yet handed to the open module).
        let learned = await SectionTitleStore.shared.learnIfNeeded(path: path, kind: .lexicon)
        XCTAssertEqual(learned?.rules.texts.count, 3)
        XCTAssertNotNil(SectionTitleStore.shared.known(for: path))

        let session = StudySession()
        session.store = store
        var redrawn = 0
        session.whenSectionTitlesAreLearned(path: path, kind: .lexicon, alreadyKnown: untitled?.titlesWereKnown ?? true) {
            redrawn += 1
        }
        try await waitFor { redrawn == 1 }
        let titled = try await store.lookupLexiconAsync(modulePath: path, strong: "G3")
        XCTAssertEqual(titled?.sections.map(\.title), titles)
        XCTAssertEqual(titled?.titlesWereKnown, true)

        // An entry read with the titles known asks for nothing more.
        session.whenSectionTitlesAreLearned(path: path, kind: .lexicon, alreadyKnown: titled?.titlesWereKnown ?? false) {
            redrawn += 1
        }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(redrawn, 1)
    }

    /// A module with titles, and an entry of it that has none: the whole text is what a view
    /// draws (`sectionsCoverEntry` false), never an empty or partial list of sections.
    func testAnEntryWithoutTitlesInAModuleThatHasThemKeepsItsWholeText() async throws {
        let path = tempDir.appendingPathComponent("mezcla-\(tag).dcti").path
        let definitions = (1...60).map { entry($0) }
        try await DatabaseQueue(path: path).write { d in
            try d.execute(sql: "CREATE TABLE Dictionary (Topic TEXT, Definition TEXT)")
            for (k, definition) in definitions.enumerated() {
                try d.execute(sql: "INSERT INTO Dictionary VALUES (?, ?)", arguments: [k == 6 ? "GRACIA" : "TEMA\(k + 1)", definition])
            }
            try d.execute(sql: "INSERT INTO Dictionary VALUES ('SUELTO', '<p>Una entrada <b>sin</b> títulos de sección.</p><p>Segundo párrafo.</p>')")
        }
        let learned = await store.learnSectionTitlesIfNeeded(modulePath: path, kind: .dictionary)
        XCTAssertTrue(learned)
        let plainOne = try await store.lookupDictionaryAsync(modulePath: path, query: "SUELTO").first
        XCTAssertEqual(plainOne?.titlesWereKnown, true)
        XCTAssertEqual(plainOne?.sectionsCoverEntry, false)
        XCTAssertEqual(plainOne?.plain, "Una entrada sin títulos de sección. Segundo párrafo.")
        let titledOne = try await store.lookupDictionaryAsync(modulePath: path, query: "gracia").first
        XCTAssertEqual(titledOne?.sectionsCoverEntry, true)
        XCTAssertEqual(titledOne?.sections.map(\.title), titles)
    }

    /// A combined dictionary and a commentary of several authors, through the session: the
    /// list on screen is read again in place when the titles arrive.
    func testDictionaryAndCommentaryPanelsGetTheirTitles() async throws {
        let dict = tempDir.appendingPathComponent("combinado-\(tag).dcti").path
        let definitions = (1...60).map { entry($0) }
        try await DatabaseQueue(path: dict).write { d in
            try d.execute(sql: "CREATE TABLE Dictionary (Topic TEXT, Definition TEXT)")
            for (k, definition) in definitions.enumerated() {
                try d.execute(sql: "INSERT INTO Dictionary VALUES (?, ?)", arguments: [k == 0 ? "AMOR" : "TEMA\(k + 1)", definition])
            }
        }
        let session = StudySession()
        session.store = store
        session.activeDictionaryPath = dict
        session.searchDictionary("amor")
        try await waitFor { session.dictionaryResults.first?.topic == "AMOR" }
        try await waitFor { session.dictionaryResults.first?.sections.isEmpty == false }
        XCTAssertEqual(session.dictionaryResults.first?.sections.map(\.title), titles)
        XCTAssertEqual(session.dictionaryResults.first?.sectionsCoverEntry, true)
        XCTAssertFalse(session.isLoadingDictionary)
        XCTAssertNil(session.dictionaryError)

        let notes = tempDir.appendingPathComponent("catena2-\(tag).cmti").path
        try await DatabaseQueue(path: notes).write { d in
            try d.execute(sql: "CREATE TABLE VerseCommentary (Book INT, ChapterBegin INT, VerseBegin INT, ChapterEnd INT, VerseEnd INT, Comments TEXT)")
            for v in 1...60 {
                let note = "<p><b>San Agustín, </b><i>de sermone Domini, 1,\(v)</i></p><p>Nota \(v).</p><p><b>Crisóstomo, </b><i>in Matthaeum</i></p><p>Otra \(v).</p>"
                try d.execute(sql: "INSERT INTO VerseCommentary VALUES (40, 5, ?, 5, ?, ?)", arguments: [v, v, note])
            }
        }
        session.activeCommentaryPath = notes
        session.book = 40
        session.chapter = 5
        session.verse = 4
        await session.reloadCommentary()
        XCTAssertEqual(session.commentaryEntries.count, 1)
        try await waitFor { session.commentaryEntries.first?.sections.isEmpty == false }
        XCTAssertEqual(session.commentaryEntries.first?.sections.map(\.title), ["San Agustín, de sermone Domini, 1,4", "Crisóstomo, in Matthaeum"])
        XCTAssertFalse(session.isLoadingCommentary)
    }

    /// A table that cannot be sampled does not keep the others from teaching.
    func testATableThatCannotBeReadIsSkipped() async throws {
        let path = tempDir.appendingPathComponent("mixto-\(tag).cmti").path
        try await DatabaseQueue(path: path).write { d in
            try d.execute(sql: "CREATE TABLE VerseCommentary (Book INT, ChapterBegin INT, VerseBegin INT, ChapterEnd INT, VerseEnd INT, Comments TEXT)")
            for v in 1...60 {
                let note = "<p><b>San Agustín, </b><i>obra \(v)</i></p><p>Nota \(v).</p><p><b>Crisóstomo, </b><i>in Matthaeum</i></p><p>Otra \(v).</p>"
                try d.execute(sql: "INSERT INTO VerseCommentary VALUES (40, 5, ?, 5, ?, ?)", arguments: [v, v, note])
            }
            // No rowid here: MIN(rowid) is an error for this table.
            try d.execute(sql: "CREATE TABLE BookCommentary (Book INT PRIMARY KEY, Comments TEXT) WITHOUT ROWID")
            try d.execute(sql: "INSERT INTO BookCommentary VALUES (40, '<p>Introducción al libro.</p>')")
        }
        let entries = try ModuleDatabase(path: path).sampleEntries(kind: .commentary)
        XCTAssertEqual(entries.count, 60, "the verse notes are still read")
        let learned = await store.learnSectionTitlesIfNeeded(modulePath: path, kind: .commentary)
        XCTAssertTrue(learned)
    }

    func testATopicOpenedFromTheIndexGetsItsTitles() async throws {
        let path = try makeCombinedLexicon()
        let browser = TopicIndexBrowser(prefer: "lexicon")
        await browser.load(path: path)
        let index = try XCTUnwrap(browser.index(for: path))
        browser.open(index.rows[3], path: path, store: store)
        try await waitFor { browser.browsed?.loaded == true }
        try await waitFor { browser.browsed?.entry?.sections.isEmpty == false }
        XCTAssertEqual(browser.browsed?.entry?.sections.map(\.title), titles)
        XCTAssertEqual(browser.browsed?.row, index.rows[3])
    }

    func testACommentaryOfSeveralAuthorsIsCutByAuthor() async throws {
        let path = tempDir.appendingPathComponent("catena-\(tag).cmti").path
        let q = try DatabaseQueue(path: path)
        try await q.write { d in
            try d.execute(sql: "CREATE TABLE VerseCommentary (Book INT, ChapterBegin INT, VerseBegin INT, ChapterEnd INT, VerseEnd INT, Comments TEXT)")
            for v in 1...60 {
                let note = "<p><b>San Agustín, </b><i>de sermone Domini, 1,\(v)</i></p><p>Dichosos los pobres, nota \(v).</p>"
                    + "<p><b>Crisóstomo, </b><i>in Matthaeum, hom. 15</i></p><p>Otra nota \(v).</p>"
                try d.execute(sql: "INSERT INTO VerseCommentary VALUES (40, 5, ?, 5, ?, ?)", arguments: [v, v, note])
            }
        }
        func notes() async throws -> [StudyEntry] {
            try await store.loadCommentaryAsync(modulePath: path, book: 40, chapter: 5, verse: 3, verseScope: true, chapterScope: false, bookScope: false)
        }
        let before = try await notes()
        XCTAssertEqual(before.first?.sections, [])
        let learned = await store.learnSectionTitlesIfNeeded(modulePath: path, kind: .commentary)
        XCTAssertTrue(learned)
        let after = try await notes()
        XCTAssertEqual(after.first?.sections.map(\.title), ["San Agustín, de sermone Domini, 1,3", "Crisóstomo, in Matthaeum, hom. 15"])
        XCTAssertEqual(after.first?.sections.first?.plain, "Dichosos los pobres, nota 3.")
        XCTAssertEqual(after.first?.plain, before.first?.plain)
    }

    func testAnOrdinaryModuleKeepsItsEntriesAsTheyAre() async throws {
        let path = tempDir.appendingPathComponent("sencillo-\(tag).lexi").path
        let q = try DatabaseQueue(path: path)
        try await q.write { d in
            try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            for i in 1...40 {
                try d.execute(sql: "INSERT INTO Lexicon VALUES (?, ?)", arguments: ["G\(i)", #"<p><span style="color:#000080;font-weight:bold;">palabra\#(i)</span></p><p>definición \#(i): amor.</p>"#])
            }
        }
        let learned = await store.learnSectionTitlesIfNeeded(modulePath: path, kind: .lexicon)
        XCTAssertFalse(learned, "nothing recurs: no titles, nothing to redraw")
        let entry = try await store.lookupLexiconAsync(modulePath: path, strong: "G4")
        XCTAssertEqual(entry?.sections, [])
        XCTAssertNotNil(SectionTitleStore.shared.known(for: path), "and it is not asked again")
    }
}
