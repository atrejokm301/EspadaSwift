import XCTest
@testable import Espada

final class BundledModuleSeederTests: XCTestCase {
    private var root: URL!
    private var bundled: URL!
    private var library: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("seed-\(UUID().uuidString)", isDirectory: true)
        bundled = root.appendingPathComponent("SeedModules", isDirectory: true)
        library = root.appendingPathComponent("App/Modules", isDirectory: true)
        try fm.createDirectory(at: bundled, withIntermediateDirectories: true)
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
    }

    private func put(_ name: String, _ text: String, in folder: URL) throws {
        try Data(text.utf8).write(to: folder.appendingPathComponent(name))
    }

    private func text(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: library.appendingPathComponent(name)), as: UTF8.self)
    }

    private func libraryNames() throws -> [String] {
        try fm.contentsOfDirectory(atPath: library.path).sorted()
    }

    private func seed() -> BundledModuleSeeder.Outcome {
        BundledModuleSeeder.seedIfNeeded(from: bundled, into: library)
    }

    private var workFolder: URL {
        library.deletingLastPathComponent().appendingPathComponent("bundled-seed.tmp", isDirectory: true)
    }

    func test_seed_withEmptyLibrary_copiesEveryModuleAndIgnoresOtherFiles() throws {
        try put("Biblia.bbli", "b", in: bundled)
        try put("Multiléxico_Pro.lexi", "l", in: bundled)
        try put("notas.txt", "x", in: bundled)

        XCTAssertEqual(seed(), .seeded(copied: 2))
        XCTAssertEqual(try libraryNames().count, 2)
        XCTAssertEqual(try text("Biblia.bbli"), "b")
        XCTAssertFalse(fm.fileExists(atPath: workFolder.path))
    }

    func test_seed_withExistingLibrary_addsNothingAndNeverRunsAgain() throws {
        try put("Biblia.bbli", "b", in: bundled)
        try put("Mia.cmti", "mine", in: library)

        XCTAssertEqual(seed(), .existingLibraryKept)
        XCTAssertEqual(try libraryNames(), ["Mia.cmti"])

        try fm.removeItem(at: library.appendingPathComponent("Mia.cmti"))
        XCTAssertEqual(seed(), .alreadyDone)
        XCTAssertEqual(try libraryNames(), [])
    }

    func test_seed_withoutBundledModules_doesNothingAndLeavesNoMarker() throws {
        XCTAssertEqual(BundledModuleSeeder.seedIfNeeded(from: nil, into: library), .nothingBundled)
        XCTAssertEqual(seed(), .nothingBundled)

        // A later build that does embed modules must still be able to seed.
        try put("Biblia.bbli", "b", in: bundled)
        XCTAssertEqual(seed(), .seeded(copied: 1))
    }

    func test_seed_afterKilledFirstLaunch_resumesWithoutOverwriting() throws {
        try put("A.bbli", "bundled", in: bundled)
        try put("B.cmti", "b", in: bundled)
        try fm.createDirectory(at: workFolder, withIntermediateDirectories: true)
        try put("A.bbli", "already here", in: library)
        try put("B.cmti", "half", in: workFolder)

        XCTAssertEqual(seed(), .seeded(copied: 1))
        XCTAssertEqual(try text("A.bbli"), "already here")
        XCTAssertEqual(try text("B.cmti"), "b")
    }

    func test_seed_whenACopyFails_reportsItAndRetriesNextLaunch() throws {
        try put("A.bbli", "a", in: bundled)
        try put("B.cmti", "b", in: bundled)
        let unreadable = bundled.appendingPathComponent("B.cmti")
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadable.path)

        XCTAssertEqual(seed(), .incomplete(copied: 1, failed: 1))
        XCTAssertEqual(try libraryNames(), ["A.bbli"])

        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unreadable.path)
        XCTAssertEqual(seed(), .seeded(copied: 1))
        XCTAssertEqual(try libraryNames(), ["A.bbli", "B.cmti"])
    }

    func test_seed_retryAfterFailure_doesNotRestoreAModuleDeletedToFreeSpace() throws {
        try put("A.bbli", "a", in: bundled)
        try put("B.cmti", "b", in: bundled)
        let unreadable = bundled.appendingPathComponent("B.cmti")
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadable.path)
        XCTAssertEqual(seed(), .incomplete(copied: 1, failed: 1))

        try fm.removeItem(at: library.appendingPathComponent("A.bbli"))
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unreadable.path)

        XCTAssertEqual(seed(), .seeded(copied: 1))
        XCTAssertEqual(try libraryNames(), ["B.cmti"])
    }

    func test_library_afterSeeding_staysOpenToDeletingAndAddingModules() throws {
        try put("A.bbli", "a", in: bundled)
        try put("B.cmti", "b", in: bundled)
        XCTAssertEqual(seed(), .seeded(copied: 2))

        try fm.removeItem(at: library.appendingPathComponent("A.bbli"))
        try put("Nuevo.dcti", "added by her", in: library)

        XCTAssertEqual(seed(), .alreadyDone)
        XCTAssertEqual(try libraryNames(), ["B.cmti", "Nuevo.dcti"])
        XCTAssertEqual(try text("Nuevo.dcti"), "added by her")
    }
}
