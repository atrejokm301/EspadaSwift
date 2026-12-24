import XCTest
@testable import Espada

/// Espada gives its library, the beta takes it, and nobody loses a module or needs the space twice.
final class SharedLibraryTests: XCTestCase {
    private var root: URL!
    private var espada: URL!
    private var common: URL!
    private var beta: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appending(path: "shared-\(UUID().uuidString)")
        espada = root.appending(path: "Espada/Modules")
        common = root.appending(path: "Common/EspadaSwift")
        beta = root.appending(path: "Beta/Modules")
        for folder in [espada!, beta!] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
    }

    private func put(_ name: String, _ text: String, in folder: URL, at date: TimeInterval = 700_000_000) throws {
        let file = folder.appending(path: name)
        try Data(text.utf8).write(to: file)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceReferenceDate: date)], ofItemAtPath: file.path)
    }

    private func text(_ name: String, in folder: URL) -> String? {
        (try? Data(contentsOf: folder.appending(path: name))).map { String(decoding: $0, as: UTF8.self) }
    }

    private func names(in folder: URL) -> [String] { ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    /// Where the file's first block lies on the disk: two files with the same one share it.
    private func block(_ name: String, in folder: URL) -> Int64? {
        let file = open(folder.appending(path: name).path, O_RDONLY)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var place = log2phys()
        place.l2p_contigbytes = 4096
        return fcntl(file, F_LOG2PHYS_EXT, &place) == 0 ? place.l2p_devoffset : nil
    }

    private func isInBackup(_ name: String, in folder: URL) throws -> Bool {
        let file = URL(filePath: folder.appending(path: name).path)
        return try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true
    }

    private var catalog: URL { root.appending(path: "Espada/catalog.json") }

    @discardableResult
    private func give() throws -> SharedLibrary.Change {
        try SharedLibrary.give(espada, catalog: catalog, to: common)
    }

    @discardableResult
    private func share() throws -> SharedLibrary.Change {
        try give()
        return try SharedLibrary.take(from: common, into: beta)
    }

    func test_theBetaGetsEveryModule_withoutSpaceOfItsOwn() throws {
        let long = String(repeating: "En el principio. ", count: 2_000)
        try put("Biblia.bbli", long, in: espada)
        try put("Léxico ñ.lexi", "l", in: espada)
        try put("notas.txt", "x", in: espada)

        XCTAssertEqual(try share(), .init(added: 2))
        XCTAssertEqual(names(in: beta).count, 2)
        XCTAssertEqual(text("Biblia.bbli", in: beta), long)
        XCTAssertEqual(text("Léxico ñ.lexi", in: beta), "l")
        let original = try XCTUnwrap(block("Biblia.bbli", in: espada))
        XCTAssertEqual(block("Biblia.bbli", in: beta), original)
        // Only Espada's own file goes into the phone's backup.
        XCTAssertTrue(try isInBackup("Biblia.bbli", in: espada))
        XCTAssertFalse(try isInBackup("Biblia.bbli", in: beta))
        XCTAssertFalse(try isInBackup("Biblia.bbli", in: common.appending(path: "Modules")))

        XCTAssertEqual(try give(), .init())
        XCTAssertEqual(try SharedLibrary.take(from: common, into: beta), .init())
    }

    func test_whatChangesInEspada_changesInTheBeta() throws {
        try put("Vieja.cmti", "1", in: espada)
        try put("Queda.dcti", "q", in: espada)
        try share()
        let before = SharedLibrary.given(in: common)

        try fm.removeItem(at: espada.appending(path: "Queda.dcti"))
        try put("Vieja.cmti", "22", in: espada, at: 700_000_100)
        try put("Nueva.lexi", "n", in: espada)
        XCTAssertEqual(try share(), .init(added: 1, renewed: 1, removed: 1))
        XCTAssertEqual(names(in: beta), ["Nueva.lexi", "Vieja.cmti"])
        XCTAssertEqual(text("Vieja.cmti", in: beta), "22")
        XCTAssertNotEqual(SharedLibrary.given(in: common), before)
    }

    /// What Espada measured goes along each time there is something new.
    func test_theCatalogComesWithTheModules() throws {
        try put("Biblia.bbli", "b", in: espada)
        try give()
        XCTAssertNil(try? Data(contentsOf: SharedLibrary.catalogURL(in: common)))
        for text in ["uno", "dos"] {
            try Data(text.utf8).write(to: catalog)
            try put("\(text).lexi", "l", in: espada)
            try give()
            XCTAssertEqual(try Data(contentsOf: SharedLibrary.catalogURL(in: common)), Data(text.utf8))
        }
    }

    /// The names are the same then, so the beta can only tell by the date.
    func test_aModuleInAnotherVersion_isNewsForTheBeta() throws {
        try put("Biblia.bbli", "1", in: espada)
        try share()
        let before = SharedLibrary.given(in: common)
        try put("Biblia.bbli", "22", in: espada, at: 700_000_100)
        try give()
        XCTAssertNotEqual(SharedLibrary.given(in: common), before)
    }

    func test_whatIsDeletedInTheBeta_staysDeletedThere_andStaysInEspada() throws {
        try put("Biblia.bbli", "b", in: espada)
        try put("Molesta.cmti", "m", in: espada)
        try share()
        try fm.removeItem(at: beta.appending(path: "Molesta.cmti"))

        XCTAssertEqual(try share(), .init())
        XCTAssertEqual(names(in: beta), ["Biblia.bbli"])
        XCTAssertEqual(names(in: espada).count, 2)
    }

    func test_theBetasOwnCopy_givesItsSpaceBack() throws {
        let long = String(repeating: "a", count: 40_000)
        try put("Misma.bbli", long, in: espada)
        try put("Misma.bbli", long, in: beta)
        try put("Otra fecha.bbli", long, in: espada)
        try put("Otra fecha.bbli", long, in: beta, at: 650_000_000)
        XCTAssertNotEqual(block("Misma.bbli", in: beta), block("Misma.bbli", in: espada))

        // The one with another date gets Espada's, so the catalog has to look at it again.
        XCTAssertEqual(try share(), .init(renewed: 1, merged: 1))
        for name in ["Misma.bbli", "Otra fecha.bbli"] {
            XCTAssertEqual(block(name, in: beta), block(name, in: espada), name)
            XCTAssertEqual(text(name, in: beta), long)
        }
        XCTAssertEqual(try share(), .init())
    }

    /// The trial on the phone: the beta gave its own library first. Its modules have the same name and
    /// date as Espada's, but blocks of their own, and those have to be given back.
    func test_whatCameFromAnotherLibrary_isTakenAnew() throws {
        let long = String(repeating: "a", count: 40_000)
        for folder in [espada!, beta!] { try put("Biblia.bbli", long, in: folder) }
        try SharedLibrary.give(beta, catalog: catalog, to: common)
        XCTAssertEqual(try SharedLibrary.take(from: common, into: beta), .init(merged: 1))
        XCTAssertNotEqual(block("Biblia.bbli", in: beta), block("Biblia.bbli", in: espada))

        XCTAssertEqual(try share(), .init(merged: 1))
        XCTAssertEqual(block("Biblia.bbli", in: beta), block("Biblia.bbli", in: espada))
        XCTAssertEqual(try share(), .init())
    }

    func test_whatTheBetaImportedItself_isNeverTouched() throws {
        try put("Suya.cmti", "solo en la beta", in: beta)
        try put("Distinta.bbli", "la de la beta", in: beta)
        try put("Distinta.bbli", "la de Espada", in: espada)
        try put("Biblia.bbli", "b", in: espada)
        XCTAssertEqual(try share(), .init(added: 1))
        XCTAssertEqual(text("Distinta.bbli", in: beta), "la de la beta")

        // Taken from Espada first, then imported over it in the beta.
        try put("Biblia.bbli", "la nueva de la beta", in: beta, at: 700_000_500)
        try fm.removeItem(at: espada.appending(path: "Biblia.bbli"))
        XCTAssertEqual(try share(), .init())
        XCTAssertEqual(text("Biblia.bbli", in: beta), "la nueva de la beta")
        XCTAssertEqual(text("Suya.cmti", in: beta), "solo en la beta")
    }

    func test_whenEspadaLosesItsLibrary_theBetaKeepsIt() throws {
        try put("Biblia.bbli", "b", in: espada)
        try put("Notas.cmti", "n", in: espada)
        try share()

        // Emptied, and then one module imported.
        for name in names(in: espada) { try fm.removeItem(at: espada.appending(path: name)) }
        XCTAssertEqual(try share(), .init())
        XCTAssertEqual(names(in: beta).count, 2)
        try put("Tercera.lexi", "t", in: espada)
        try give()
        XCTAssertFalse(try isInBackup("Biblia.bbli", in: beta))
        XCTAssertEqual(try SharedLibrary.take(from: common, into: beta), .init(added: 1))
        XCTAssertEqual(names(in: beta), ["Biblia.bbli", "Notas.cmti", "Tercera.lexi"])
        // Now it is the only one there is.
        XCTAssertTrue(try isInBackup("Biblia.bbli", in: beta))

        // Deleted with its app, installed again, one module imported.
        try fm.removeItem(at: beta.appending(path: "Tercera.lexi"))
        try fm.removeItem(at: espada)
        Thread.sleep(forTimeInterval: 0.02)
        try fm.createDirectory(at: espada, withIntermediateDirectories: true)
        try put("Primera.lexi", "p", in: espada)
        XCTAssertEqual(try share(), .init(added: 1))
        XCTAssertEqual(names(in: beta), ["Biblia.bbli", "Notas.cmti", "Primera.lexi"])

        // From then on it follows the new one, for what came from it.
        try fm.removeItem(at: espada.appending(path: "Primera.lexi"))
        try put("Segunda.lexi", "s", in: espada)
        XCTAssertEqual(try share(), .init(added: 1, removed: 1))
        XCTAssertEqual(names(in: beta), ["Biblia.bbli", "Notas.cmti", "Segunda.lexi"])
    }

    func test_whenTheCommonFolderIsEmptied_nothingIsLostAndItFillsAgain() throws {
        try put("Biblia.bbli", "b", in: espada)
        try share()
        try fm.removeItem(at: common)
        XCTAssertEqual(try SharedLibrary.take(from: common, into: beta), .init())
        XCTAssertEqual(names(in: beta), ["Biblia.bbli"])

        // Only its modules are gone, not the list of them.
        try give()
        try fm.removeItem(at: common.appending(path: "Modules/Biblia.bbli"))
        XCTAssertEqual(try SharedLibrary.take(from: common, into: beta), .init())
        XCTAssertEqual(names(in: beta), ["Biblia.bbli"])
        // Filled again, it is news for a beta that has already looked.
        let before = SharedLibrary.given(in: common)
        XCTAssertEqual(try give(), .init(added: 1))
        XCTAssertNotEqual(SharedLibrary.given(in: common), before)
    }

    /// Stopped halfway, the common folder has no list yet, or the one from before.
    func test_whatEspadaCouldNotFinish_theBetaDoesNotTakeForItsLibrary() throws {
        try put("Biblia.bbli", "b", in: espada)
        try put("Notas.cmti", "n", in: espada)
        try share()
        let shelf = common.appending(path: "Modules")
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: shelf.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shelf.path) }

        try put("Nueva.lexi", "l", in: espada)
        XCTAssertEqual(try give(), .init(failed: 1))
        XCTAssertEqual(try SharedLibrary.take(from: common, into: beta), .init())
        XCTAssertEqual(names(in: beta), ["Biblia.bbli", "Notas.cmti"])

        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shelf.path)
        // What a clone left behind when it was stopped is no module, and does not stand in the way.
        try put(".nuevo", "medio", in: shelf)
        XCTAssertEqual(try share(), .init(added: 1))
        XCTAssertFalse(names(in: beta).contains(".nuevo"))
    }

    /// Not even when the common folder was emptied before: it is still one that Espada has.
    func test_aModuleThatCannotBeCloned_stopsNoOther_andIsNotDeletedInTheBeta() throws {
        try put("Biblia.bbli", "b", in: espada)
        try put("Terca.cmti", "t", in: espada)
        try share()
        try fm.removeItem(at: common)
        let stubborn = espada.appending(path: "Terca.cmti")
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: stubborn.path)
        try put("Nueva.lexi", "l", in: espada)

        XCTAssertEqual(try give(), .init(added: 2, failed: 1))
        XCTAssertEqual(try SharedLibrary.take(from: common, into: beta), .init(added: 1))
        XCTAssertEqual(names(in: beta), ["Biblia.bbli", "Nueva.lexi", "Terca.cmti"])

        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: stubborn.path)
        XCTAssertEqual(try give(), .init(added: 1))
        XCTAssertEqual(text("Terca.cmti", in: common.appending(path: "Modules")), "t")
    }

    /// Some of a new library was taken, then it was stopped: what is left of the old one stays.
    func test_aTakeThatWasCutOff_afterEspadaBeganAnew_deletesNothingLater() throws {
        for number in 1...5 { try put("Vieja \(number).cmti", "v", in: espada) }
        try share()
        try fm.removeItem(at: espada)
        Thread.sleep(forTimeInterval: 0.02)
        try fm.createDirectory(at: espada, withIntermediateDirectories: true)
        for number in 1...3 { try put("Nueva \(number).lexi", "n", in: espada) }
        try give()
        // The app was closed here: one module is in its place and nothing was written down.
        try fm.copyItem(at: common.appending(path: "Modules/Nueva 1.lexi"), to: beta.appending(path: "Nueva 1.lexi"))

        XCTAssertEqual(try SharedLibrary.take(from: common, into: beta), .init(added: 2, merged: 1))
        XCTAssertEqual(try share(), .init())
        XCTAssertEqual(names(in: beta).count, 8)
    }

    /// It wrote down what it was about to change and got no further with some. Then those change in
    /// Espada once more, and what is in the beta must not pass for its own.
    func test_aTakeThatWasCutOff_isFinishedTheNextTime() throws {
        let record = beta.deletingLastPathComponent().appending(path: "modulos-de-espada.json")
        for name in ["Cambia.bbli", "Se va.cmti", "Vuelve.lexi"] { try put(name, "1", in: espada) }
        try share()
        let earlier = try Data(contentsOf: record)
        try put("Cambia.bbli", "22", in: espada, at: 700_000_100)
        try put("Llega.dcti", "1", in: espada)
        try fm.removeItem(at: espada.appending(path: "Vuelve.lexi"))
        XCTAssertEqual(try share(), .init(added: 1, renewed: 1, removed: 1))
        var stopped = try XCTUnwrap(JSONSerialization.jsonObject(with: earlier) as? [String: Any])
        XCTAssertEqual(stopped["begun"] as? [String], [])
        stopped["begun"] = ["Cambia.bbli", "Llega.dcti", "Vuelve.lexi"]
        try JSONSerialization.data(withJSONObject: stopped).write(to: record)

        try put("Cambia.bbli", "333", in: espada, at: 700_000_200)
        try fm.removeItem(at: espada.appending(path: "Llega.dcti"))
        try put("Vuelve.lexi", "1", in: espada)
        XCTAssertEqual(try share(), .init(added: 1, renewed: 1, removed: 1))
        XCTAssertEqual(names(in: beta), ["Cambia.bbli", "Se va.cmti", "Vuelve.lexi"])
        XCTAssertEqual(text("Cambia.bbli", in: beta), "333")
        XCTAssertEqual(try share(), .init())
    }

    /// The modules are there, so the catalog has to be read again, and the next time it is put right.
    func test_whenTheBetaCannotWriteDownWhatItTook_itStillHasIt() throws {
        try put("Biblia.bbli", "b", in: espada)
        let folder = beta.deletingLastPathComponent()
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        let change = try share()
        XCTAssertEqual(change, .init(added: 1, failed: 1))
        XCTAssertTrue(change.isInCatalog)

        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        XCTAssertEqual(try share(), .init(merged: 1))
        XCTAssertEqual(try share(), .init())
    }

    /// The whole library picked again to add a few: the same modules, but in new blocks.
    func test_theSameModulesImportedAgain_areStillThereOnce() throws {
        let long = String(repeating: "a", count: 40_000)
        try put("Biblia.bbli", long, in: espada)
        try share()
        let before = block("Biblia.bbli", in: espada)
        for folder in [espada!, beta!] {
            try fm.removeItem(at: folder.appending(path: "Biblia.bbli"))
            try put("Biblia.bbli", long, in: folder)
            XCTAssertNotEqual(block("Biblia.bbli", in: folder), before)
            XCTAssertEqual(try share(), .init(merged: 1))
            XCTAssertEqual(block("Biblia.bbli", in: beta), block("Biblia.bbli", in: espada))
        }
        XCTAssertEqual(try share(), .init())
    }

    /// The clones are not in the phone's backup, so after a restore the beta begins without them.
    func test_afterARestoreOfThePhone_theBetaGetsItsModulesAgain() throws {
        try put("Biblia.bbli", "b", in: espada)
        try put("Borrada.cmti", "x", in: espada)
        try share()
        let folder = beta.deletingLastPathComponent()
        XCTAssertFalse(try isInBackup("modulos-de-espada.json", in: folder))
        try fm.removeItem(at: beta.appending(path: "Borrada.cmti"))
        try share()
        XCTAssertFalse(try isInBackup("modulos-de-espada.json", in: folder))

        try fm.removeItem(at: beta.appending(path: "Biblia.bbli"))
        XCTAssertEqual(try share(), .init(added: 2))
        XCTAssertEqual(names(in: beta).count, 2)
    }

    /// An import that fails or is cut off leaves the module that was there, and so does the beta.
    func test_anImportThatFails_leavesTheModuleThatWasThere() throws {
        let place = espada.appending(path: "Biblia.bbli")
        try put("Biblia.bbli", "la de antes", in: espada)
        try put(".importando", "a medias", in: espada)
        XCTAssertThrowsError(try ModuleStore.copyFileCoordinated(from: root.appending(path: "no está.bbli"), to: place))
        XCTAssertEqual(text("Biblia.bbli", in: espada), "la de antes")
        XCTAssertEqual(try share(), .init(added: 1))
        XCTAssertEqual(names(in: beta), ["Biblia.bbli"])

        try put("nueva.bbli", "la nueva", in: root, at: 700_000_300)
        try ModuleStore.copyFileCoordinated(from: root.appending(path: "nueva.bbli"), to: place)
        XCTAssertEqual(text("Biblia.bbli", in: espada), "la nueva")
        XCTAssertEqual(names(in: espada), ["Biblia.bbli"])
        XCTAssertEqual(try share(), .init(renewed: 1))
    }

    /// The tests and the family's app have no permission for the common folder.
    func test_withoutThePermission_nothingIsShared() {
        XCTAssertNil(SharedLibrary.commonFolder)
        XCTAssertFalse(SharedLibrary.takes)
    }
}
