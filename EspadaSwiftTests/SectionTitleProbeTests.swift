import XCTest
import GRDB
@testable import Espada

/// Real-data probe (skipped unless the module copies are in ESPADA_PROBE_DIR): the rules the
/// iOS learner draws from the owner's Multiléxico are the ones the Mac learned, and the
/// entries the Mac's tests name are cut where the Mac puts their headings.
final class SectionTitleProbeTests: XCTestCase {
    private static let dir = (ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? "")

    private func path(_ file: String) throws -> String {
        let p = Self.dir + "/" + file
        guard !Self.dir.isEmpty, FileManager.default.fileExists(atPath: p) else {
            throw XCTSkip("real module copy not present: \(file)")
        }
        return p
    }

    func testTheMultilexicoLearnsTheMacsRules() throws {
        let multi = try path("multilxico_strong-chvez-tuggy-vine-swanson.lexi")
        let db = try ModuleDatabase(path: multi)
        let started = Date()
        let entries = try db.sampleEntries(kind: .lexicon)
        let read = Date().timeIntervalSince(started)
        let rules = SectionTitleRules.learn(entries)
        let learned = Date().timeIntervalSince(started) - read
        print(String(format: "PROBE sections Multiléxico: %d entries (%d chars) read in %.0f ms, learned in %.0f ms → texts %@ markup %@ shaped %d",
                     entries.count, entries.reduce(0) { $0 + $1.utf8.count }, read * 1000, learned * 1000,
                     rules.texts.sorted().description, rules.markup.sorted().description, rules.shaped.count))
        // The Mac's cache for this file (section-titles.json, 2026-11-18).
        XCTAssertEqual(rules.texts, [
            "Diccionario Chávez", "Diccionario Strong", "Diccionario Swanson", "Diccionario Tuggy",
            "Diccionario Vine AT", "Diccionario Vine NT",
        ])
        XCTAssertEqual(rules.markup, [
            #"<p><span style="font-weight:bold;text-decoration:underline ;">"#,
            #"<span style="font-weight:bold;text-decoration:underline ;">"#,
        ])
        XCTAssertEqual(rules.shaped, [])

        // The entries the Mac's tests name (port_tests.rs).
        func titles(_ code: String) throws -> [String] {
            let raw = try XCTUnwrap(try db.rawDefinition(strong: code), code)
            let sections = LexiconArticle.parse(raw, rules: rules).sections
            // Nothing is lost: the sections' words are the entry's words.
            let words: (String) -> [String] = { $0.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) }
            let whole = words(ESwordText.moduleFieldToPlain(raw))
            let cut = words(sections.map { $0.title + " " + $0.plain }.joined(separator: " "))
            XCTAssertEqual(cut.count, whole.count, "\(code): word count")
            XCTAssertEqual(cut, whole, "\(code): the same text, cut into sections")
            return sections.map(\.title).filter { !$0.isEmpty }
        }
        XCTAssertEqual(try titles("G67"), ["Diccionario Strong", "Diccionario Tuggy", "Diccionario Swanson"])
        XCTAssertEqual(try titles("H1254"), ["Diccionario Strong", "Diccionario Chávez", "Diccionario Vine AT"])
        XCTAssertEqual(try titles("H476"), ["Diccionario Strong"])
        for code in ["G26", "G4151", "H3068", "G5", "H1"] {
            let found = try titles(code)
            XCTAssertFalse(found.isEmpty, code)
            XCTAssertTrue(found.allSatisfy { $0.hasPrefix("Diccionario ") }, "\(code): \(found)")
        }
    }

    /// A single dictionary has no such titles: its pronunciation lines are bold too, but
    /// never recur.
    func testSingleWorksLearnNothing() throws {
        for (file, kind) in [("01 Diccionario strong.lexi", ModuleKind.lexicon), ("03STRONGes.lexi", .lexicon), ("Mundohispano.dcti", .dictionary)] {
            let db = try ModuleDatabase(path: try path(file))
            let rules = SectionTitleRules.learn(try db.sampleEntries(kind: kind))
            print("PROBE sections \(file): texts \(rules.texts.sorted()) markup \(rules.markup.count) shaped \(rules.shaped.count)")
            if file != "Mundohispano.dcti" {
                XCTAssertTrue(rules.isEmpty, "\(file): \(rules.texts)")
            }
        }
    }

    /// The heaviest module of the folder: bounded reading, and what it learns is printed for
    /// review (the Mac's cache has no rules for it).
    func testAHugeCommentaryIsLearnedWithinBounds() throws {
        let db = try ModuleDatabase(path: try path("Biblia Comentada.cmti"))
        let started = Date()
        let entries = try db.sampleEntries(kind: .commentary)
        let chars = entries.reduce(0) { $0 + $1.utf8.count }
        let rules = SectionTitleRules.learn(entries)
        let seconds = Date().timeIntervalSince(started)
        print(String(format: "PROBE sections Biblia Comentada: %d entries, %d chars, %.2f s → texts %@ markup %d shaped %d",
                     entries.count, chars, seconds, rules.texts.sorted().prefix(12).description, rules.markup.count, rules.shaped.count))
        XCTAssertLessThanOrEqual(chars, 2_500_000 + SectionTitleRules.maxEntryCharacters * 4)
        XCTAssertTrue(entries.allSatisfy { $0.count <= SectionTitleRules.maxEntryCharacters })
        let straubinger = try ModuleDatabase(path: try path("Straubinger_cat.cmtx"))
        let legacy = SectionTitleRules.learn(try straubinger.sampleEntries(kind: .commentary))
        print("PROBE sections Straubinger: texts \(legacy.texts.sorted().prefix(8)) markup \(legacy.markup.count)")
    }
}
