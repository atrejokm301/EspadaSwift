import XCTest
@testable import Espada

/// Real-data probe (skipped unless a copy of the iPhone's strong-es lexicon is in ESPADA_PROBE_DIR,
/// passed as TEST_RUNNER_ESPADA_PROBE_DIR): the gloss index builds from the real «…: glosa, glosa.» format, how long that
/// takes, and what a few real taps bridge to.
final class StrongBridgeProbeTests: XCTestCase {
    private static let lexicon = (ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? "") + "/strong-es_diccionario_strong_en_espaniol.lexi"

    func testProbeRealStrongEsLexicon() throws {
        guard FileManager.default.fileExists(atPath: Self.lexicon) else {
            throw XCTSkip("strong-es copy not present")
        }
        let t0 = Date()
        let idx = try XCTUnwrap(StrongGlossSource().index(for: Self.lexicon), "strong-es is a Spanish Strong lexicon")
        let ms = Date().timeIntervalSince(t0) * 1000
        print(String(format: "PROBE strong-es index: %d codes with glosses, %d roots, %d proper, built in %.0f ms",
                     idx.glosses.count, idx.roots.count, idx.proper.count, ms))
        XCTAssertGreaterThan(idx.glosses.count, 10_000)
        XCTAssertEqual(idx.glosses["G25"], ["amado", "amada", "amar", "amor"])
        XCTAssertTrue(idx.proper.contains("H3068"), "Jehová is a name")
        XCTAssertEqual(idx.roots["G26"], ["G25"])

        let taps: [(String, [String])] = [
            ("amó", ["G25"]), ("creó", ["H1254"]), ("pierda", ["G622"]), ("murió", ["G599"]),
            ("creyó", ["G4100"]), ("bendijo", ["H1288"]), ("glorificó", ["G1392"]), ("arrepentíos", ["G3340"]),
            ("justificados", ["G1344"]), ("Jehová", ["H3068"]),
        ]
        for (word, codes) in taps {
            let c = StrongBridge.candidates(word: word, strongs: codes, index: idx)
            print("PROBE \(word) \(codes): " + c.prefix(6).map { "\($0.gloss)/\($0.priority)/\($0.shared)" }.joined(separator: " "))
        }
        XCTAssertEqual(StrongBridge.candidates(word: "amó", strongs: ["G25"], index: idx).first?.gloss, "amar")
        XCTAssertTrue(StrongBridge.candidates(word: "creó", strongs: ["H1254"], index: idx).contains { $0.gloss == "creación" })
        XCTAssertTrue(StrongBridge.candidates(word: "Jehová", strongs: ["H3068"], index: idx).isEmpty)
    }
}
