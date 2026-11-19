import XCTest
@testable import Espada

/// Real-data probe (skipped unless ESPADA_PROBE_DIR holds `golden/codepage_repair.json`, a dump
/// of the Mac's cleaner over 800 real rows: `before` without the codepage repair, `after` with
/// it). The iOS rule must give the Mac's text on study rows and leave Bible rows alone.
final class CodepageRepairProbeTests: XCTestCase {
    func testRepairMatchesTheMacOnRealRows() throws {
        let dir = ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? ""
        let file = dir + "/golden/codepage_repair.json"
        guard !dir.isEmpty, FileManager.default.fileExists(atPath: file) else {
            throw XCTSkip("golden dump not present")
        }
        struct Row: Decodable {
            let module: String
            let bible: Bool
            let before: String
            let after: String
        }
        let rows = try JSONDecoder().decode([Row].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
        XCTAssertGreaterThanOrEqual(rows.count, 800)
        var changed = 0
        var differing: [String] = []
        for row in rows {
            let want = row.bible ? row.before : row.after
            // Bible rows go through the Bible switch; study rows through the repair itself.
            let got = row.bible
                ? ModuleTextRepair.sanitize(row.before, codepage: false)
                : ModuleTextRepair.repairCodepageWedges(row.before)
            if row.before != row.after { changed += 1 }
            if got != want, differing.count < 12 {
                let a = Array(got.unicodeScalars), b = Array(want.unicodeScalars)
                let at = zip(a, b).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(a.count, b.count)
                let lo = max(0, at - 14)
                let show: ([UnicodeScalar]) -> String = { s in
                    var view = String.UnicodeScalarView()
                    view.append(contentsOf: s[lo..<min(s.count, at + 14)])
                    return String(view)
                }
                differing.append("\(row.module): iOS «\(show(a))» Mac «\(show(b))»")
            }
        }
        print("PROBE codepage rows \(rows.count), changed by the Mac \(changed), differing \(differing.count): \(differing)")
        XCTAssertEqual(differing, [], "the same text as the Mac on every row")
    }
}
