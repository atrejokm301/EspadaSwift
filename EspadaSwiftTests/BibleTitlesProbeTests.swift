import XCTest
import GRDB
@testable import Espada

/// Real-data probes (skipped unless ESPADA_PROBE_DIR holds the module copies and the Mac's
/// `golden/bible_titles.json`: 9 600 real verses of six Bibles — plain text, HTML, tagged and
/// RTF — with the titles the Mac cut out of each).
final class BibleTitlesProbeTests: XCTestCase {
    private static let dir = (ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? "")

    private struct Title: Decodable, Equatable {
        let kind: String
        let raw: String
    }

    private struct Row: Decodable {
        let module: String
        let book: Int
        let chapter: Int
        let verse: Int
        let raw: String
        let textLines: Bool
        let titles: [Title]
        let titlesOtherGuard: [Title]
        let body: String
    }

    private func golden() throws -> [Row] {
        let file = Self.dir + "/golden/bible_titles.json"
        guard !Self.dir.isEmpty, FileManager.default.fileExists(atPath: file) else {
            throw XCTSkip("golden dump not present")
        }
        return try JSONDecoder().decode([Row].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
    }

    private func cut(_ raw: String, textLines: Bool) -> (titles: [Title], body: String) {
        let parts = BibleTitles.split(raw, spans: BibleTitles.find(raw, textLines: textLines))
        return (parts.titles.map { Title(kind: $0.kind.rawValue, raw: $0.raw) }, parts.body)
    }

    private func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }

    /// Byte for byte the Mac's titles and verse body, on every verse and for both settings of
    /// the per-chapter guard.
    func testTitlesAndBodiesMatchTheMacByteForByte() throws {
        let rows = try golden()
        XCTAssertGreaterThan(rows.count, 9_000)
        var differing: [String] = []
        var titled = 0
        let started = Date()
        for row in rows {
            let got = cut(row.raw, textLines: row.textLines)
            let other = cut(row.raw, textLines: !row.textLines)
            if !row.titles.isEmpty { titled += 1 }
            let same = got.titles.map(\.kind) == row.titles.map(\.kind)
                && got.titles.map { bytes($0.raw) } == row.titles.map { bytes($0.raw) }
                && bytes(got.body) == bytes(row.body)
                && other.titles.map(\.kind) == row.titlesOtherGuard.map(\.kind)
                && other.titles.map { bytes($0.raw) } == row.titlesOtherGuard.map { bytes($0.raw) }
            if !same, differing.count < 10 {
                differing.append("\(row.module) \(row.book):\(row.chapter):\(row.verse) iOS \(got.titles.map { "\($0.kind)«\($0.raw)»" }) Mac \(row.titles.map { "\($0.kind)«\($0.raw)»" })")
            }
        }
        print(String(format: "PROBE bible-titles rows %d, with titles %d, differing %d, %.2f s", rows.count, titled, differing.count, Date().timeIntervalSince(started)))
        for line in differing { print("PROBE   \(line)") }
        XCTAssertEqual(differing, [], "the same titles and the same verse as the Mac")
    }

    /// Chapter by chapter through the app's own loader: the guard agrees with the Mac, no
    /// mark reaches the reader, and marking the titles moves no word.
    func testChaptersLoadWithTheMacsGuardAndNoWordMoves() throws {
        let rows = try golden()
        var chapters: [String: [Row]] = [:]
        for row in rows { chapters["\(row.module)|\(row.book)|\(row.chapter)", default: []].append(row) }
        var headings = 0
        var trailing = 0
        var moved: [String] = []
        var checked = 0
        for (key, list) in chapters {
            let ordered = list.sorted { $0.verse < $1.verse }
            let loaded = ModuleStore.verseRows(ordered.map { (verse: $0.verse, scripture: $0.raw) })
            XCTAssertEqual(loaded.count, ordered.count)
            for (row, want) in zip(loaded, ordered) {
                // The golden rows are a slice of some chapters; where the Mac read the whole
                // chapter with plain-text titles on, the slice must agree verse by verse.
                let macKinds = want.titles.map(\.kind)
                let wholeCells = row.titles.count == macKinds.count
                    || BibleTitles.isPlainText(want.raw) // the guard saw a different verse count
                XCTAssertTrue(wholeCells, "\(key) v\(want.verse): \(row.titles.map(\.kind.rawValue)) vs \(macKinds)")
                headings += row.headings.count
                trailing += row.trailing.count
                XCTAssertEqual(row.raw, want.raw)
                for text in [row.plain] + row.titles.map(\.plain) {
                    XCTAssertFalse(text.contains("⟦") || text.contains("TTL"), "\(key) v\(want.verse): \(text)")
                }
                guard let marked = row.markedRaw else { continue }
                checked += 1
                let whole = VerseTokenizer.tokenize(rawScripture: want.raw, verse: want.verse).filter(\.isTappableWord).map(\.text)
                let tokens = VerseTokenizer.tokenize(rawScripture: marked, verse: want.verse, titleMarks: true)
                if tokens.filter(\.isTappableWord).map(\.text) != whole, moved.count < 8 {
                    moved.append("\(key) v\(want.verse)")
                }
                // The verse alone, cleaned as the app cleans it (an RTF verse as RTF).
                let body = ESwordText.cleanToMarkers(row.body, rtfCell: row.bodyIsRTF)
                    .split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "’" || $0 == "-") })
                    .map(String.init).filter { $0.contains(where: \.isLetter) }
                _ = body
                // Title words and verse words together are the whole verse's words, in order.
                let titled = tokens.filter { $0.isTappableWord && $0.titleIndex != nil }.count
                if titled + tokens.verseBody.filter(\.isTappableWord).count != whole.count, moved.count < 8 {
                    moved.append("split \(key) v\(want.verse)")
                }
            }
        }
        print("PROBE bible-titles chapters \(chapters.count), verses with titles tokenized \(checked), headings \(headings), trailing \(trailing), words moved \(moved)")
        XCTAssertEqual(moved, [], "the titles' words and the verse's words are the verse's words before")
        XCTAssertGreaterThan(checked, 400)
    }

    private func path(_ file: String) throws -> String {
        let p = Self.dir + "/" + file
        guard !Self.dir.isEmpty, FileManager.default.fileExists(atPath: p) else {
            throw XCTSkip("real module copy not present: \(file)")
        }
        return p
    }

    /// The Mac's `real_bibles_titles_where_they_are`, through the store.
    func testRealBiblesShowTheirTitlesWhereTheyBelong() throws {
        let store = ModuleStore()
        let withTitles = try path("rv1960-t_reina_valera_1960_con_ttulos_y_notas.bbli")
        let galatians = try store.loadChapter(modulePath: withTitles, book: 48, chapter: 3)
        XCTAssertEqual(galatians[0].headings.map(\.plain), ["El Espíritu se recibe por la fe"])
        XCTAssertEqual(galatians[4].headings, [], "verse 5 stores the next verse's title…")
        XCTAssertEqual(galatians[5].headings.map(\.plain), ["El pacto de Dios con Abraham"], "…drawn above verse 6")
        XCTAssertFalse(galatians[4].plain.contains("pacto"), galatians[4].plain)
        XCTAssertTrue(galatians[5].plain.hasPrefix("Así Abraham creyó a Dios"), galatians[5].plain)
        let psalm = try store.loadChapter(modulePath: withTitles, book: 19, chapter: 23)
        XCTAssertEqual(psalm[0].headings.map(\.plain), ["Jehová es mi pastor", "Salmo de David."])
        XCTAssertEqual(psalm[1].headings, [])
        XCTAssertEqual(try store.loadChapter(modulePath: withTitles, book: 19, chapter: 119)[8].headings.map(\.plain), ["Bet"])

        let html = try store.loadChapter(modulePath: try path("00RVR1960x.bbli"), book: 48, chapter: 3)
        XCTAssertEqual(html[5].headings.map(\.plain), ["El pacto de Dios con Abraham"])
        let rv = try path("00RVR1960.bbli")
        let plainPsalm = try store.loadChapter(modulePath: rv, book: 19, chapter: 23)
        XCTAssertEqual(plainPsalm[0].headings.map(\.plain), ["Salmo de David."])
        XCTAssertEqual(plainPsalm[0].headings.first?.isMinor, true)
        XCTAssertEqual(plainPsalm[0].plain, "Jehová es mi pastor; nada me faltará.")
        XCTAssertEqual(try store.loadChapter(modulePath: rv, book: 48, chapter: 3)[5].headings, [], "the plain RV1960 has no section titles")
        let tagged = try store.loadChapter(modulePath: try path("01RVR1960+.bbli"), book: 19, chapter: 23)
        XCTAssertEqual(tagged[0].headings.count, 1)
        XCTAssertTrue(tagged[0].headings.first?.plain.hasPrefix("Salmo") == true, "\(tagged[0].headings)")
        XCTAssertFalse(tagged[0].headings.first?.plain.contains("H4210") == true, "a heading shows no Strong numbers")
        // The whole cell is still what the twin and the interlinear read, cached or not.
        XCTAssertTrue(try store.loadVerseRaw(modulePath: rv, book: 19, chapter: 23, verse: 1)?.contains("Salmo de David") == true)
    }

    /// The legacy RTF Bible, now that it opens: titles above its verses, clean text, and its
    /// tagged twin found (its control words used to count as words).
    func testTheLegacyRTFBibleReadsWithTitlesAndFindsItsTwin() throws {
        let bblx = try path("Biblia Reina Valera 1960.bblx")
        let twin = try path("01RVR1960+.bbli")
        let store = ModuleStore()
        let genesis = try store.loadChapter(modulePath: bblx, book: 1, chapter: 1)
        XCTAssertEqual(genesis[0].headings.map(\.plain), ["La creación"])
        XCTAssertEqual(genesis[0].plain, "En el principio creó Dios los cielos y la tierra.")
        let galatians = try store.loadChapter(modulePath: bblx, book: 48, chapter: 3)
        XCTAssertEqual(galatians[0].headings.map(\.plain), ["El Espíritu se recibe por la fe"])
        XCTAssertEqual(galatians[5].headings.map(\.plain), ["El pacto de Dios con Abraham"])
        for row in genesis + galatians {
            XCTAssertFalse(row.plain.contains("\\") || row.plain.contains("{") || row.plain.contains("}"), row.plain)
        }
        let info: (String) -> ModuleInfo = { p in
            ModuleInfo(path: p, filename: (p as NSString).lastPathComponent, title: "", abbreviation: "",
                       kind: .bible, encrypted: false, hasStrongs: false, version: 1)
        }
        let suite = "BibleTitlesProbe-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let resolver = TaggedTwinResolver(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(resolver.twin(for: bblx, among: [info(bblx), info(twin)]), twin, "the RTF Bible finds 01RVR1960+")
        // A tap on a verse word reaches the twin's own tag.
        let row = galatians[5]
        let tokens = VerseTokenizer.tokenize(rawScripture: row.markedRaw ?? row.raw, verse: 6, titleMarks: row.markedRaw != nil)
        let list = tokens.filter(\.isTappableWord)
        let believed = try XCTUnwrap(list.firstIndex(where: { $0.text == "creyó" }))
        let twinRaw = try XCTUnwrap(try store.loadVerseRaw(modulePath: twin, book: 48, chapter: 3, verse: 6))
        let codes = TaggedTwin.codesForTap(readingWords: list.map(\.text), wordIndex: believed, twinRaw: twinRaw)
            ?? StudySession.bodyOnlyTwinCodes(tokens: tokens, wordIndex: believed, twinRaw: twinRaw)
        XCTAssertEqual(codes, ["G4100"], "«creyó»")
    }

    /// The owner's probe folder, scanned as the app scans the library: only real ciphertext
    /// is locked.
    func testOnlyTheCiphertextBibleIsLocked() throws {
        _ = try path("Testigos de Jehova (TNM).bblx")
        let scanned = ModuleStore.scanFresh(URL(fileURLWithPath: Self.dir))
        let locked = scanned.filter(\.encrypted).map(\.filename)
        print("PROBE scan: \(scanned.count) modules, locked \(locked)")
        XCTAssertEqual(locked, ["Testigos de Jehova (TNM).bblx"])
        XCTAssertEqual(scanned.first { $0.filename == "Biblia Reina Valera 1960.bblx" }?.title, "Biblia Reina Valera Revisión 1960")
        XCTAssertEqual(scanned.first { $0.filename == "Straubinger_cat.cmtx" }?.kind, .commentary)
    }
}
