import SwiftUI
import UIKit
import XCTest
@testable import Espada

/// The iPhone Duo's inner display keeps a popover inside one half of the screen. On the
/// device (2026-12-05) the recent-verses popover from the book's tool rail got 435 × 560 pt
/// held sideways, and content that asked for 520 pt was cut off at both sides. Opening to
/// the right of the rail leaves about 378 pt; held upright the half may cap the height
/// instead. The simulator applies no such cap, so these tests host each popover's content
/// at those sizes directly, as the popover would.
///
/// What they assert: the content asks for no more than that room. The old forced minimums
/// (520 and 440 pt) asked for more, and each test fails on them. The content is a navigation
/// stack, which takes whatever room it is given, so how everything inside lays out in that
/// room is for the saved pictures (`TEST_RUNNER_ESPADA_BOOK_SNAPSHOT_DIR`), not an assert.
@MainActor
final class DuoPopoverFitTests: XCTestCase {
    private struct Room {
        let name: String
        let size: CGSize
    }

    private static let rooms = [
        Room(name: "rail", size: CGSize(width: 360, height: 560)),
        Room(name: "sideways", size: CGSize(width: 435, height: 560)),
        Room(name: "upright", size: CGSize(width: 435, height: 430)),
    ]

    func test_recentVerses_fitTheDuosPopover() throws {
        let session = StudySession()
        session.book = 40
        session.chapter = 23
        session.verse = 7
        session.recentVerses = [(40, 23, 7), (40, 23, 1), (40, 23, 8), (40, 24, 1), (40, 25, 12), (40, 25, 13), (40, 25, 1)]
            .map { RecentVerse(book: $0.0, chapter: $0.1, verse: $0.2) }
        for room in Self.rooms {
            try check(
                RecentVersesListSheet(onSelect: { _ in }, onDismiss: {}).espadaPassagePopoverFrame(wide: true),
                session: session, room: room, name: "recents"
            )
        }
    }

    func test_passagePicker_fitsTheDuosPopover() throws {
        for room in Self.rooms {
            try check(
                PassagePickerView(selectedBook: 40, selectedChapter: 23) { _, _ in }.espadaPassagePopoverFrame(wide: true),
                session: StudySession(), room: room, name: "passage"
            )
        }
    }

    func test_themePicker_fitsTheDuosPopover() throws {
        for room in Self.rooms {
            try check(
                ThemePickerView().espadaThemePopoverFrame(wide: true),
                session: StudySession(), room: room, name: "theme"
            )
        }
        // A tall picture of every card at once (the popover would scroll to them), to look
        // over the phone layout the Duo now gets, its book-or-scroll card included.
        try check(ThemePickerView(), session: StudySession(),
                  room: Room(name: "whole", size: CGSize(width: 360, height: 1500)), name: "theme")
    }

    // MARK: Hosting

    /// Hosts `content` as the Duo's popover would: in the wide window's environment, with
    /// the compact width popover content reads, given `room`. It must not ask for more.
    private func check<V: View>(_ content: V, session: StudySession, room: Room, name: String) throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let root = content
            .environment(\.espadaWideWindow, true)
            .environment(\.horizontalSizeClass, .compact)
            .environment(session)
            .environment(ThemeManager())
        let asked = UIHostingController(rootView: root).sizeThatFits(in: room.size)
        XCTAssertLessThanOrEqual(asked.width, room.size.width,
                                 "\(name) asks for \(asked.width) pt in a \(room.size.width) pt popover (\(room.name)): cut off at both sides")
        XCTAssertLessThanOrEqual(asked.height, room.size.height,
                                 "\(name) asks for \(asked.height) pt in a \(room.size.height) pt popover (\(room.name))")

        // The picture. A popover has no insets of its own, but on the test simulator a
        // navigation stack in any test window keeps the screen's right inset (84 pt) clear,
        // even where the window reports none (a bare stack of red draws 276 pt of 360). The
        // window is made that much wider, so the content gets exactly the popover's room;
        // the band at its right is the simulator's.
        let screenRight = scene.windows.map(\.safeAreaInsets.right).max() ?? 0
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: room.size.width + screenRight, height: room.size.height)
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        spin(1.2)
        try saveSnapshot(window, named: "popover-\(name)-\(room.name)")
    }

    private func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    private func saveSnapshot(_ window: UIWindow, named name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["ESPADA_BOOK_SNAPSHOT_DIR"], !folder.isEmpty else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let url = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("\(name).png")
        try XCTUnwrap(image.pngData()).write(to: url)
    }
}
