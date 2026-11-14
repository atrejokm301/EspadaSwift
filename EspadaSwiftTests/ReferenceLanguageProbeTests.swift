import XCTest
import SQLite3
import SwiftUI
@testable import Espada

/// Real-data probe: after rendering, no English e-Sword book abbreviation is left in front
/// of a reference. Mundohispano.dcti and Douglas-Tenney.dcti write "Joh 3:16";
/// 02_Mundo Hispano.dcti writes Spanish "Jua 3:16". Module text stays out of git, so this
/// skips unless pointed at a folder of copies (the simulator cannot read ~/Downloads):
///   TEST_RUNNER_ESPADA_PROBE_DIR=/path/to/copies xcodebuild test …
final class ReferenceLanguageProbeTests: XCTestCase {
    private static let dir = ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"].map { $0 + "/" }

    /// English-only e-Sword abbreviations (ones that are also Spanish, like Job or Jos, are left out).
    private static let english = try! NSRegularExpression(pattern:
        #"(?<![\p{L}\p{N}])(Gen|Exo|Lev|Num|Deu|Jdg|Rth|1Sa|2Sa|1Ki|2Ki|1Ch|2Ch|Ezr|Psa|Pro|Ecc|Isa|Eze|Dan|Hos|Joe|Amo|Oba|Mic|Zep|Hag|Zec|Mat|Mar|Luk|Joh|Act|Rom|Gal|Eph|Php|1Th|2Th|Phm|Jas|1Pe|2Pe|Rev)\.?\s\d{1,3}:\d"#)

    private func definitions(_ file: String) throws -> [String] {
        guard let dir = Self.dir else { throw XCTSkip("ESPADA_PROBE_DIR not set") }
        let path = dir + file
        guard FileManager.default.fileExists(atPath: path) else { throw XCTSkip("\(file) copy not present") }
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw XCTSkip("cannot open \(file)") }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT Definition FROM Dictionary", -1, &stmt, nil) == SQLITE_OK else { throw XCTSkip("no Dictionary table") }
        defer { sqlite3_finalize(stmt) }
        var out: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let c = sqlite3_column_text(stmt, 0) { out.append(String(cString: c)) }
        }
        return out
    }

    private func count(_ s: String) -> Int {
        Self.english.numberOfMatches(in: s, range: NSRange(s.startIndex..., in: s))
    }

    private func probe(_ file: String) throws {
        let defs = try definitions(file)
        var before = 0, after = 0, capped = 0, worstMs = 0.0
        var leftovers: [String] = []
        for def in defs {
            // Same steps as ModuleDatabase.boundedPlain.
            let plain = ESwordText.stripMorphologyNoise(ESwordText.moduleFieldToPlain(def))
            let t0 = Date()
            let shown = String(StudyLinkParser.attributed(plain, bodyColor: .primary, linkColor: .accentColor).characters)
            worstMs = max(worstMs, Date().timeIntervalSince(t0) * 1000)
            before += count(plain)
            if plain.count > 48_000 { capped += count(shown); continue }
            let n = count(shown)
            after += n
            if n > 0, leftovers.count < 8,
               let m = Self.english.firstMatch(in: shown, range: NSRange(shown.startIndex..., in: shown)),
               let r = Range(m.range, in: shown) {
                let lo = shown.index(r.lowerBound, offsetBy: -30, limitedBy: shown.startIndex) ?? shown.startIndex
                let hi = shown.index(r.upperBound, offsetBy: 30, limitedBy: shown.endIndex) ?? shown.endIndex
                leftovers.append(String(shown[lo..<hi]))
            }
        }
        print(String(format: "PROBE %@: %d entries, English refs before %d → after %d (+%d past the scan cap), slowest entry %.1f ms",
                     file, defs.count, before, after, capped, worstMs))
        leftovers.forEach { print("PROBE leftover: …\($0)…") }
        // Measured 2026-11-12: 20 590 → 6 in Mundohispano / Douglas-Tenney, and all six are
        // module garbage that is not a reference: impossible numbers ("2Ch 213:21",
        // "2Sa 10:614", "2Sa 5:1003" — the same guard keeps "Job 50.000 ovejas" as prose),
        // a stray digit glued to the book ("3 Gen 4:25", "Odes 1 Act 12:27"), and the
        // apocryphal "2 Ezr" (2 Esdras — translating it would link to Esdras). Past the 48k
        // scan cap only the three non-article entries (index, introduction, omitted names)
        // keep their spelling.
        XCTAssertLessThanOrEqual(after, 6, "\(file): English abbreviations still shown: \(leftovers)")
    }

    func testProbeMundohispanoEnglishRefs() throws { try probe("Mundohispano.dcti") }
    func testProbeMundoHispanoSpanishRefs() throws { try probe("02_Mundo Hispano.dcti") }
    func testProbeDouglasTenney() throws { try probe("Douglas-Tenney.dcti") }
}
