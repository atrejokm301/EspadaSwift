import UIKit
import XCTest
@testable import Espada

/// «Escuchar» in the app itself, on a closed Duo, with a finger that does not wait for the panel to
/// have finished closing: it opened nothing now and then (2026-12-23).
/// `TEST_RUNNER_ESPADA_PANEL_TAPS=1`, on a simulated Duo that has a Bible.
@MainActor
final class VoicePanelOpensTests: XCTestCase {
    func test_opensHoweverSoonItIsAskedFor() async throws {
        guard ProcessInfo.processInfo.environment["ESPADA_PANEL_TAPS"] != nil else { throw XCTSkip("by hand") }
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first)
        let finger = try XCTUnwrap(SyntheticFinger(window: window))
        let speaker = CGPoint(x: 418, y: 250), close = CGPoint(x: 65, y: 164)
        var isOpen: Bool { window.rootViewController?.presentedViewController.map { !$0.isBeingDismissed } ?? false }
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        await pause(5)
        var failed: [String] = [], stuck = 0
        for (round, wait) in [0, 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8].enumerated() {
            if !isOpen { finger.tap(at: speaker); await pause(1) }
            guard isOpen else { failed.append("\(round) first"); continue }
            finger.tap(at: close)
            await pause(wait)
            finger.tap(at: speaker)
            await pause(1.3)
            guard !isOpen else { continue }
            finger.tap(at: speaker)
            await pause(1.3)
            failed.append("\(wait)\(isOpen ? "" : " stuck")")
            if !isOpen { stuck += 1 }
        }
        print("PANEL failed: \(failed) stuck: \(stuck)")
        XCTAssertEqual(failed, [])
    }
}
