import XCTest
@testable import Espada

/// Real-data probe (skipped unless copies of the iPhone's lexicons are in ESPADA_PROBE_DIR,
/// passed as TEST_RUNNER_ESPADA_PROBE_DIR): topic index build time, sections and preview cost on real Strong lexicons.
final class TopicIndexProbeTests: XCTestCase {
    private static let dir = (ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? "")

    func testProbeRealLexiconIndexes() async throws {
        let names = ["strong-es_diccionario_strong_en_espaniol.lexi", "strong-PLUS.lexi", "Strongs Plus.lexi"]
        let paths = names.map { Self.dir + "/" + $0 }.filter { FileManager.default.fileExists(atPath: $0) }
        guard !paths.isEmpty else { throw XCTSkip("lexicon copies not present") }
        for path in paths {
            DictionaryTopicIndexCache.shared.clear()
            let t0 = Date()
            let idx = try await TopicIndexStore.shared.index(path: path, prefer: "lexicon")
            let buildMs = Date().timeIntervalSince(t0) * 1000
            let sections = TopicIndexSection.strongSections(idx)
            let db = try ModuleDatabase(path: path)
            let sample = idx.rows.prefix(48).map(\.rowid)
            let t1 = Date()
            let previews = try db.topicPreviews(rowids: Array(sample), prefer: "lexicon")
            let previewMs = Date().timeIntervalSince(t1) * 1000
            let g25 = idx.position(of: "G25").map { idx.rows[$0.pos] }
            let p25 = g25.flatMap { try? db.topicPreviews(rowids: [$0.rowid], prefer: "lexicon")[$0.rowid] }
            print(String(format: "PROBE %@: %d topics, index %.0f ms, sections %@, 48 previews %.0f ms (%d with a lemma); G25 → %@ | %@ | %@",
                         (path as NSString).lastPathComponent, idx.count, buildMs, sections.map(\.title).description,
                         previewMs, previews.values.filter { !$0.original.isEmpty }.count,
                         g25?.topic ?? "-", p25?.original ?? "-", p25?.summary.prefix(60).description ?? "-"))
            XCTAssertGreaterThan(idx.count, 5000)
            XCTAssertEqual(idx.position(of: "G25")?.exact, true, "G25 is a topic of \((path as NSString).lastPathComponent)")
        }
    }
}
