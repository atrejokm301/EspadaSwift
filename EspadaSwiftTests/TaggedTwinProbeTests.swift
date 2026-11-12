import XCTest
import GRDB
@testable import Espada

/// Real-data probe (skipped unless copies of the modules are in ESPADA_PROBE_DIR, passed as TEST_RUNNER_ESPADA_PROBE_DIR): the
/// plain RVR1960 against 01RVR1960+ from the iPhone, every verse, words cut by the app's own
/// tokenizer. Answers: is the twin found, and how many of the twin's tagged words does a tap on
/// the plain text reach?
final class TaggedTwinProbeTests: XCTestCase {
    private static let dir = (ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? "")
    private static let plainPath = dir + "/00RVR1960.bbli"
    private static let twinPath = dir + "/01RVR1960+.bbli"

    private func allVerses(_ path: String) throws -> [String: String] {
        var out: [String: String] = [:]
        let q = try DatabaseQueue(path: path, configuration: { var c = Configuration(); c.readonly = true; return c }())
        try q.read { db in
            for row in try Row.fetchAll(db, sql: "SELECT Book, Chapter, Verse, Scripture FROM Bible") {
                let b: Int = row["Book"], c: Int = row["Chapter"], v: Int = row["Verse"]
                out["\(b).\(c).\(v)"] = (row["Scripture"] as String?) ?? ""
            }
        }
        return out
    }

    func testProbePlainRVR1960AgainstIPhoneTwin() throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: Self.plainPath), fm.fileExists(atPath: Self.twinPath) else {
            throw XCTSkip("real module copies not present")
        }
        let info: (String) -> ModuleInfo = { p in
            ModuleInfo(path: p, filename: (p as NSString).lastPathComponent, title: "", abbreviation: "",
                       kind: .bible, encrypted: false, hasStrongs: false, version: 1)
        }
        let suite = "TaggedTwinProbe-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let resolver = TaggedTwinResolver(defaults: UserDefaults(suiteName: suite)!)
        let t0 = Date()
        let found = resolver.twin(for: Self.plainPath, among: [info(Self.plainPath), info(Self.twinPath)])
        let findMs = Date().timeIntervalSince(t0) * 1000
        XCTAssertEqual(found, Self.twinPath, "the iPhone's 01RVR1960+ is the twin of the plain RVR1960")
        XCTAssertEqual(
            resolver.twin(for: Self.twinPath, among: [info(Self.plainPath), info(Self.twinPath)]),
            Self.twinPath, "01RVR1960+ is own-tagged (the <sup> layout passes the Mac rule)"
        )

        let plain = try allVerses(Self.plainPath)
        let twin = try allVerses(Self.twinPath)
        var verses = 0, lowOverlap = 0, taggedTwinWords = 0, reached = 0, readingWords = 0, readingTagged = 0
        var spotChecks = 0, spotMismatch = 0
        var worst: [String] = []
        for (key, raw) in plain {
            guard let traw = twin[key] else { continue }
            verses += 1
            let v = Int(key.split(separator: ".")[2]) ?? 1
            let words = VerseTokenizer.tokenize(rawScripture: raw, verse: v).filter(\.isTappableWord).map(\.text)
            let tw = TaggedTwin.taggedWords(raw: traw)
            let tagged = tw.filter { !$0.codes.isEmpty }.count
            taggedTwinWords += tagged
            readingWords += words.count
            let pairs = TaggedTwin.lcsPairs(words.map(TaggedTwin.key), tw.map(\.key))
            if TaggedTwin.overlap(pairs: pairs.count, words.count, tw.count) < TaggedTwin.minVerseOverlap {
                lowOverlap += 1
                if worst.count < 5 { worst.append(key) }
                continue
            }
            let hit = pairs.filter { !tw[$0.1].codes.isEmpty }.count
            reached += hit
            readingTagged += hit
            // Every 10th verse: the public per-tap API gives the same answer as the bulk mapping.
            if verses % 10 == 0 {
                for (i, j) in pairs {
                    spotChecks += 1
                    let want = tw[j].codes.isEmpty ? nil : TaggedTwin.primaryFirst(tw[j].codes)
                    if TaggedTwin.codesForTap(readingWords: words, wordIndex: i, twinRaw: traw) != want {
                        spotMismatch += 1
                    }
                }
            }
        }
        let reach = Double(reached) / Double(max(taggedTwinWords, 1))
        let tappedShare = Double(readingTagged) / Double(max(readingWords, 1))
        print(String(
            format: "PROBE twin found in %.0f ms · verses %d · low-overlap %d %@ · twin tagged words %d · reached %d (%.2f%%) · plain words with a twin code %.1f%% · spot %d/%d",
            findMs, verses, lowOverlap, worst.description, taggedTwinWords, reached, reach * 100, tappedShare * 100,
            spotChecks - spotMismatch, spotChecks
        ))
        XCTAssertGreaterThan(verses, 31_000)
        XCTAssertGreaterThanOrEqual(reach, 0.98, "a tap on the plain text reaches the twin's own tag")
        XCTAssertEqual(spotMismatch, 0, "codesForTap agrees with the bulk alignment")
    }
}
