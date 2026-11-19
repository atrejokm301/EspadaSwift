import XCTest
import GRDB
@testable import Espada

/// Looking a Strong number up in the Spanish Strong dictionaries (the «ES» line): exact topics,
/// the first dictionary with a list answers, a dictionary that cannot be read is skipped.
/// Port of the Mac's `unusable_gloss_sources_are_skipped` and its neighbours.
final class StrongRenderingsLookupTests: XCTestCase {
    private var tempDir: URL!
    private var store: ModuleStore!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("StrongRenderingsLookupTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        store = ModuleStore()
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: tempDir)
    }

    @discardableResult
    private func makeLexicon(_ name: String, abbreviation: String = "", title: String = "Diccionario Strong en español", _ rows: [(String, String)]) throws -> ModuleInfo {
        let path = tempDir.appendingPathComponent(name).path
        let q = try DatabaseQueue(path: path)
        try q.write { d in
            try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            for (topic, definition) in rows {
                try d.execute(sql: "INSERT INTO Lexicon (Topic, Definition) VALUES (?, ?)", arguments: [topic, definition])
            }
        }
        return info(name, abbreviation: abbreviation, title: title)
    }

    private func info(_ name: String, abbreviation: String = "", title: String = "Diccionario Strong en español") -> ModuleInfo {
        ModuleInfo(path: tempDir.appendingPathComponent(name).path, filename: name, title: title,
                   abbreviation: abbreviation, kind: .lexicon, encrypted: false, hasStrongs: true, version: 1)
    }

    private let agape = "<p>ἀγάπη</p><p>agápe</p><p>de G25; amor, i.e. afecto: ágape, amado, amor.</p>"

    func testFallsThroughToTheDictionaryWithAList() async throws {
        let missing = info("ausente.lexi", abbreviation: "Ausente")
        let noList = try makeLexicon("sin-lista.lexi", abbreviation: "Sin lista", [("G26", "<p>ἀγάπη</p><p>agápe</p><p>amor, sin lista</p>")])
        let padded = try makeLexicon("con-ceros.lexi", abbreviation: "Strong °", [("G0026", agape), ("G0260", "<p>otra: vecino.</p>")])
        let gloss = try await store.strongRenderingsAsync(code: "g 26", sources: [missing, noList, padded])
        XCTAssertEqual(gloss, StrongRenderings.Gloss(
            code: "G26", spanish: "ágape, amado, amor", translit: "agápe", original: "ἀγάπη",
            source: "Strong °", module: "con-ceros.lexi"
        ))
        // The title stands in for a missing abbreviation.
        let untitled = try makeLexicon("sin-abreviatura.lexi", title: "Strong en español", [("G26", agape)])
        let named = try await store.strongRenderingsAsync(code: "G26", sources: [untitled])
        XCTAssertEqual(named?.source, "Strong en español")
    }

    func testExactTopicsOnly() async throws {
        let lexicon = try makeLexicon("exacto.lexi", [("G260", "<p>x</p><p>otra: vecino.</p>"), ("26", "<p>y</p><p>sin letra: nada.</p>"), ("g27", "<p>z</p><p>minúscula: hallado.</p>")])
        let none = try await store.strongRenderingsAsync(code: "G26", sources: [lexicon])
        XCTAssertNil(none, "neither G260 nor a bare 26 answers G26")
        let lower = try await store.strongRenderingsAsync(code: "G27", sources: [lexicon])
        XCTAssertEqual(lower?.spanish, "hallado", "a topic spelled in lower case is the same code")
        let unknown = try await store.strongRenderingsAsync(code: "G99999", sources: [lexicon])
        XCTAssertNil(unknown)
        let bare = try await store.strongRenderingsAsync(code: "26", sources: [lexicon])
        XCTAssertNil(bare, "a bare number is not a code: its testament is unknown")
    }

    func testOnlyUnreadableSourcesThrowAndAFailureIsAskedAgain() async throws {
        let late = info("tardio.lexi", abbreviation: "Tardío")
        do {
            _ = try await store.strongRenderingsAsync(code: "G26", sources: [late])
            XCTFail("a dictionary that cannot be read is an error, not «no list»")
        } catch {}
        // The file arrives: the failure was not remembered.
        try makeLexicon("tardio.lexi", abbreviation: "Tardío", [("G26", agape)])
        let now = try await store.strongRenderingsAsync(code: "G26", sources: [late])
        XCTAssertEqual(now?.spanish, "ágape, amado, amor")
        // Readable but without the entry, beside an unreadable one: «no list», no error.
        let empty = try makeLexicon("vacio.lexi", [("H1", "<p>ab</p><p>padre: padre.</p>")])
        let answer = try await store.strongRenderingsAsync(code: "G26", sources: [info("no-existe.lexi"), empty])
        XCTAssertNil(answer)
    }

    func testAtMostFourSourcesAreAsked() async throws {
        var sources: [ModuleInfo] = []
        for i in 1...4 {
            sources.append(try makeLexicon("fuente\(i).lexi", [("H1", "<p>ab</p><p>padre: padre.</p>")]))
        }
        sources.append(try makeLexicon("quinta.lexi", abbreviation: "Quinta", [("G26", agape)]))
        let gloss = try await store.strongRenderingsAsync(code: "G26", sources: sources)
        XCTAssertNil(gloss, "the fifth dictionary is never read")
    }

    func testAnswersAreRememberedUntilTheFileChanges() async throws {
        let lexicon = try makeLexicon("memoria.lexi", abbreviation: "M", [("G26", agape)])
        let first = try await store.strongRenderingsAsync(code: "G26", sources: [lexicon])
        XCTAssertEqual(first?.spanish, "ágape, amado, amor")
        let noList = try await store.strongRenderingsAsync(code: "G27", sources: [lexicon])
        XCTAssertNil(noList)
        // Same file: served again (the «no list» answer too). A cleared cache re-reads.
        let again = try await store.strongRenderingsAsync(code: "G26", sources: [lexicon])
        XCTAssertEqual(again, first)
        store.clearStrongRenderingsCache()
        let reread = try await store.strongRenderingsAsync(code: "G26", sources: [lexicon])
        XCTAssertEqual(reread, first)
    }

    func testEmptyOrUnreadableCellsGiveNoList() async throws {
        let lexicon = try makeLexicon("celdas.lexi", [("G26", ""), ("G27", "   "), ("G28", "<p>solo una nota</p>")])
        for code in ["G26", "G27", "G28"] {
            let gloss = try await store.strongRenderingsAsync(code: code, sources: [lexicon])
            XCTAssertNil(gloss, code)
        }
    }

    /// Real copies (skipped when absent): the Mac's `real_spanish_strong_dictionaries_give_the_renderings`.
    func testRealSpanishStrongDictionaries() async throws {
        let dir = ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? ""
        let files = ["01 Diccionario strong.lexi", "03STRONGes.lexi", "Strongspa.lexi", "multilxico_strong-chvez-tuggy-vine-swanson.lexi"]
        guard !dir.isEmpty, files.allSatisfy({ FileManager.default.fileExists(atPath: dir + "/" + $0) }) else {
            throw XCTSkip("real module copies not present")
        }
        let scanned = ModuleStore.scanFresh(URL(fileURLWithPath: dir)).filter { $0.kind == .lexicon }
        let sources = StrongRenderings.sources(among: scanned, current: dir + "/multilxico_strong-chvez-tuggy-vine-swanson.lexi")
        print("PROBE «ES» sources: \(sources.map { "\($0.abbreviation) [\($0.filename)]" })")
        XCTAssertFalse(sources.contains { $0.filename.hasPrefix("multil") }, "a combined module is never a source")
        XCTAssertEqual(sources.first?.abbreviation.contains("°"), true, "Strong ° first: \(sources.map(\.abbreviation))")
        let love = try await store.strongRenderingsAsync(code: "g0026", sources: sources)
        XCTAssertEqual(love?.spanish, "ágape, amado, amor")
        XCTAssertEqual(love?.translit, "agápe")
        XCTAssertEqual(love?.original, "ἀγάπη")
        XCTAssertEqual(love?.code, "G26")
        let spirit = try await store.strongRenderingsAsync(code: "G4151", sources: sources)
        XCTAssertEqual(spirit?.spanish, "aliento, espíritu, espiritual, viento")
        let marker = try await store.strongRenderingsAsync(code: "H853", sources: sources)
        XCTAssertEqual(marker?.spanish, "[como tal no aparece en español]")
        let nothing = try await store.strongRenderingsAsync(code: "G99999", sources: sources)
        XCTAssertNil(nothing)
        // STRONGes alone, and Strong SPA alone (no original script).
        let stronges = scanned.filter { $0.filename == "03STRONGes.lexi" }
        let name = try await store.strongRenderingsAsync(code: "H3068", sources: stronges)
        XCTAssertEqual(name?.spanish, "Jehová, el Señor")
        let spa = scanned.filter { $0.filename == "Strongspa.lexi" }
        let plain = try await store.strongRenderingsAsync(code: "G26", sources: spa)
        XCTAssertEqual(plain?.spanish, "ágape, amado, amor")
        XCTAssertEqual(plain?.original, "")
    }
}
