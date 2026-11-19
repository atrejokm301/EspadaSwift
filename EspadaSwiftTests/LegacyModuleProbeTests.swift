import XCTest
import GRDB
@testable import Espada

/// Real-data probe (skipped unless copies of the modules are in ESPADA_PROBE_DIR, passed as
/// TEST_RUNNER_ESPADA_PROBE_DIR). Legacy modules from the owner's library: the plain RV1960
/// .bblx, the ciphertext TNM .bblx, and two legacy commentaries. No module text is committed.
final class LegacyModuleProbeTests: XCTestCase {
    private static let dir = (ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? "")

    private func path(_ file: String) throws -> String {
        let p = Self.dir + "/" + file
        guard !Self.dir.isEmpty, FileManager.default.fileExists(atPath: p) else {
            throw XCTSkip("real module copy not present: \(file)")
        }
        return p
    }

    private func data(hex: String) -> Data {
        var out = Data(capacity: hex.count / 2)
        var i = hex.startIndex
        while i < hex.endIndex, let j = hex.index(i, offsetBy: 2, limitedBy: hex.endIndex) {
            out.append(UInt8(hex[i..<j], radix: 16) ?? 0)
            i = j
        }
        return out
    }

    /// Every blob the Mac judged (`golden/ciphertext.json`) gets the same verdict here.
    func testCiphertextVerdictsMatchTheMac() throws {
        let file = try path("golden/ciphertext.json")
        struct Row: Decodable {
            let ciphertext: Bool
            let hex: String
            let source: String
        }
        let rows = try JSONDecoder().decode([Row].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
        XCTAssertGreaterThan(rows.count, 600)
        var differing: [String] = []
        for row in rows where ESwordText.blobIsCiphertext(data(hex: row.hex)) != row.ciphertext {
            differing.append("\(row.source): \(row.hex.prefix(24))… Mac \(row.ciphertext)")
        }
        print("PROBE ciphertext rows \(rows.count), ciphertext \(rows.filter(\.ciphertext).count), differing \(differing.count)")
        XCTAssertEqual(differing, [], "blobIsCiphertext agrees with the Mac on every blob")
    }

    func testTheCiphertextBibleIsRecognisedByItsBytes() throws {
        let db = try ModuleDatabase(path: try path("Testigos de Jehova (TNM).bblx"))
        XCTAssertTrue(try db.sampleCiphertext(kind: .bible), "TNM: ciphertext")
        let plain = try ModuleDatabase(path: try path("Biblia Reina Valera 1960.bblx"))
        XCTAssertFalse(try plain.sampleCiphertext(kind: .bible), "RV1960 .bblx: plain text")
        XCTAssertFalse(ESwordText.looksEncrypted(try plain.sampleText(kind: .bible)))
        XCTAssertEqual(try plain.readDetails().title, "Biblia Reina Valera Revisión 1960")
        for modern in ["00RVR1960.bbli", "01RVR1960+.bbli", "03STRONGes.lexi", "Biblia Comentada.cmti", "Mundohispano.dcti"] {
            let p = Self.dir + "/" + modern
            guard FileManager.default.fileExists(atPath: p), let kind = ModuleKind.from(fileExtension: (modern as NSString).pathExtension) else { continue }
            let m = try ModuleDatabase(path: p)
            XCTAssertFalse(try m.sampleCiphertext(kind: kind), modern)
            XCTAssertFalse(ESwordText.looksEncrypted(try m.sampleText(kind: kind)), modern)
        }
    }

    /// The whole RTF Bible comes out without control words (a bounded sweep: one module).
    func testTheRTFBibleReadsClean() throws {
        let q = try DatabaseQueue(path: try path("Biblia Reina Valera 1960.bblx"), configuration: {
            var c = Configuration()
            c.readonly = true
            return c
        }())
        var rows = 0
        var dirty: [String] = []
        let started = Date()
        try q.read { db in
            let cursor = try Row.fetchCursor(db, sql: "SELECT Book, Chapter, Verse, Scripture FROM Bible")
            while let row = try cursor.next() {
                let raw: String = row["Scripture"] ?? ""
                rows += 1
                let marked = ESwordText.cleanToMarkers(raw)
                if marked.contains("\\") || marked.contains("{") || marked.contains("}") {
                    let b: Int = row["Book"], c: Int = row["Chapter"], v: Int = row["Verse"]
                    if dirty.count < 12 { dirty.append("\(b).\(c).\(v): \(marked.prefix(120))") }
                }
            }
        }
        print(String(format: "PROBE RTF Bible rows %d, with residue %d, %.2f s", rows, dirty.count, Date().timeIntervalSince(started)))
        XCTAssertGreaterThan(rows, 31_000)
        XCTAssertEqual(dirty, [], "no backslash or brace reaches the screen")
        let db = try ModuleDatabase(path: try path("Biblia Reina Valera 1960.bblx"))
        let gen = try XCTUnwrap(try db.loadVerse(book: 1, chapter: 1, verse: 3))
        XCTAssertEqual(ESwordText.cleanToMarkers(gen), "Y dijo Dios: Sea la luz;(A) y fue la luz.")
    }

    func testLegacyCommentariesAreRead() throws {
        let straubinger = try ModuleDatabase(path: try path("Straubinger_cat.cmtx"))
        XCTAssertEqual(try straubinger.readDetails().title, "Straubinger")
        XCTAssertFalse(try straubinger.sampleCiphertext(kind: .commentary))
        XCTAssertTrue(try straubinger.hasCommentaryHit(book: 43, chapter: 3, verse: 1))
        let notes = try straubinger.loadCommentary(book: 43, chapter: 3, verse: 1, includeVerse: true, includeChapter: false, includeBook: false)
        let note = try XCTUnwrap(notes.first?.plain)
        print("PROBE Straubinger Jn 3:1 → \(note.prefix(160))")
        XCTAssertTrue(note.contains("Vino de noche"), note)
        XCTAssertTrue(note.contains("Jua 7:50") || note.contains("Juan 7:50") || note.contains("Jn 7:50"), note)
        XCTAssertFalse(note.contains("\\") || note.contains("{") || note.contains("}"), note)

        let lectio = try ModuleDatabase(path: try path("LECTIO Pistas para la Lectio Divina de los Evangelios.cmtx"))
        let pistas = try lectio.loadCommentary(book: 40, chapter: 18, verse: 1, includeVerse: true, includeChapter: false, includeBook: false)
        let pista = try XCTUnwrap(pistas.first?.plain)
        print("PROBE LECTIO Mt 18:1 → \(pista.prefix(200))")
        XCTAssertTrue(pista.hasPrefix("Mateo, 18:1-5.10"), pista)
        XCTAssertTrue(pista.contains("ángeles"), pista)
        XCTAssertFalse(pista.contains("\\") || pista.contains("{") || pista.contains("}"), String(pista.prefix(400)))
    }
}
