import XCTest
@testable import Espada

/// Real-data probe (skipped unless ESPADA_PROBE_DIR holds `golden/strong_gloss.json`: 6 126 real
/// entries of three Spanish Strong dictionaries with the Mac's answer for each).
final class StrongRenderingsProbeTests: XCTestCase {
    private struct Row: Decodable {
        let topic: String
        let module: String
        let raw: String
        let lines: String
        let spanish: String?
        let translit: String?
        let original: String?
    }

    private func rows() throws -> [Row] {
        let dir = ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? ""
        let file = dir + "/golden/strong_gloss.json"
        guard !dir.isEmpty, FileManager.default.fileExists(atPath: file) else {
            throw XCTSkip("golden dump not present")
        }
        return try JSONDecoder().decode([Row].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
    }

    private func same(_ entry: StrongRenderings.Entry?, _ row: Row) -> Bool {
        let want = (row.spanish ?? "", row.translit ?? "", row.original ?? "")
        guard let entry else { return want.0.isEmpty }
        return Array(entry.spanish.unicodeScalars) == Array(want.0.unicodeScalars)
            && Array(entry.translit.unicodeScalars) == Array(want.1.unicodeScalars)
            && Array(entry.original.unicodeScalars) == Array(want.2.unicodeScalars)
    }

    /// The parser itself: given the Mac's own lines it must give the Mac's own answer.
    func testParserMatchesTheMacOnItsOwnLines() throws {
        let rows = try rows()
        XCTAssertGreaterThan(rows.count, 6_000)
        var differing: [String] = []
        for row in rows where !same(StrongRenderings.parse(lines: row.lines), row) {
            if differing.count < 10 {
                let got = StrongRenderings.parse(lines: row.lines)
                differing.append("\(row.module) \(row.topic): iOS «\(got?.spanish ?? "∅")|\(got?.translit ?? "")|\(got?.original ?? "")» Mac «\(row.spanish ?? "∅")|\(row.translit ?? "")|\(row.original ?? "")»")
            }
        }
        print("PROBE strong-gloss parser rows \(rows.count), without a list on the Mac \(rows.filter { ($0.spanish ?? "").isEmpty }.count), differing \(differing.count): \(differing)")
        XCTAssertEqual(differing, [], "the same words as the Mac on every entry")
    }

    /// The whole iOS path, from the stored cell. iOS keeps the Strong number inside a bracket
    /// note where the Mac's cleaner dropped it, so a few STRONGes lists come out cleaner
    /// («aborrecer, adquirir de prisa» instead of «… [por]»): those may differ, nothing else.
    func testRawCellsGiveTheSameWords() throws {
        let rows = try rows()
        var differing: [String: [String]] = [:]
        var sample: [String] = []
        for row in rows {
            let got = StrongRenderings.parse(raw: row.raw)
            if same(got, row) { continue }
            differing[row.module, default: []].append(row.topic)
            if sample.count < 14 {
                sample.append("\(row.module) \(row.topic): iOS «\(got?.spanish ?? "∅")|\(got?.translit ?? "")|\(got?.original ?? "")» Mac «\(row.spanish ?? "∅")|\(row.translit ?? "")|\(row.original ?? "")»")
            }
        }
        print("PROBE strong-gloss raw: differing \(differing.mapValues(\.count)) of \(rows.count)")
        for line in sample { print("PROBE   \(line)") }
        XCTAssertEqual(differing["01 Diccionario strong.lexi"] ?? [], [], "Strong °")
        XCTAssertEqual(differing["Strongspa.lexi"] ?? [], [], "Strong SPA")
        XCTAssertLessThanOrEqual((differing["03STRONGes.lexi"] ?? []).count, 40, "STRONGes: bracket notes only")
    }
}
