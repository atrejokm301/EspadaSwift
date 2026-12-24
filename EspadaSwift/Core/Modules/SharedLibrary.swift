import Foundation
import os

/// One library for Espada and its beta on the same device, without its gigabytes twice.
///
/// iOS keeps an app's files to itself, but two apps of one team can have a folder in common (an app
/// group). Espada lays its modules there and the beta takes them from there, both times as clones:
/// files of their own that stand in the same blocks and take no space. No library depends on that
/// folder and no module is read in it: iOS ends an app that is suspended with a database open in
/// there, and there are reports of such folders found empty after an update.
///
/// Blocking file work: call it off the main thread, one call at a time.
enum SharedLibrary {
    static let group = "group.com.asignaciondelcielo.espada37swift"

    /// Nil in a build without the permission, like the family's: it shares nothing.
    static var commonFolder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appending(path: "Library/Application Support/EspadaSwift")
    }

    /// The beta takes and Espada gives. A launch from the Mac can have the beta give, to try it.
    static var takes: Bool {
        Bundle.main.bundleIdentifier?.hasSuffix(".visuals") == true
            && ProcessInfo.processInfo.environment["ESPADA_GIVES_LIBRARY"] == nil
    }

    struct Change: Equatable, Sendable {
        /// Modules that are new, that came in another version, and that Espada no longer has.
        var added = 0, renewed = 0, removed = 0
        /// The same as before, now without space of their own.
        var merged = 0
        /// Left as they were, for the next time.
        var failed = 0

        var isInCatalog: Bool { added + renewed + removed > 0 }

        /// The log gets the first one: when clones are not possible at all, all of them say the same.
        fileprivate mutating func note(_ error: Error) {
            if failed == 0 {
                Logger(subsystem: "com.asignaciondelcielo.espada37swift", category: "SharedLibrary")
                    .error("not shared: \(String(describing: error), privacy: .public)")
            }
            failed += 1
        }
    }

    /// Espada's side: the common folder gets what the library has and loses what it no longer has.
    /// With it goes the `catalog`, what Espada measured of each module: half a minute of work.
    @discardableResult
    static func give(_ library: URL, catalog: URL, to common: URL) throws -> Change {
        let own = try modules(in: library)
        guard !own.isEmpty else {
            // It may have been lost. What comes into it now is another library, and the beta keeps this one.
            try? files.setAttributes([.creationDate: Date()], ofItemAtPath: library.path)
            return Change()
        }
        let shelf = shelf(in: common), listURL = listURL(in: common)
        try files.createDirectory(at: shelf, withIntermediateDirectories: true)

        let there = try modules(in: shelf), before = read(List.self, at: listURL)
        var listed = (before?.modules ?? [:]).filter { own[$0.key] != nil }, change = Change()
        for (name, stamp) in own where listed[name] != stamp || there[name]?.isSameVersion(as: stamp) != true {
            do {
                try clone(library.appending(path: name), to: shelf.appending(path: name))
                listed[name] = stamp
                if there[name] == nil { change.added += 1 } else { change.renewed += 1 }
            } catch {
                // Listed all the same: the beta deletes what Espada no longer has.
                listed[name] = listed[name] ?? stamp
                change.note(error)
            }
        }
        for name in there.keys where own[name] == nil {
            try? files.removeItem(at: shelf.appending(path: name))
            change.removed += 1
        }
        // Last, so it never says that something is there before it is. Its date tells the beta to look.
        let list = List(library: birth(of: library), modules: listed)
        if list != before || change.added + change.renewed > 0 {
            try? clone(catalog, to: catalogURL(in: common))
            try write(list, to: listURL)
        }
        return change
    }

    /// The beta's side: its library gets what Espada has. What was imported only here stays as it is,
    /// and what was deleted here does not come back.
    @discardableResult
    static func take(from common: URL, into library: URL) throws -> Change {
        guard let list = read(List.self, at: listURL(in: common)), !list.modules.isEmpty else { return Change() }
        let shelf = shelf(in: common), there = try modules(in: shelf), own = try modules(in: library)
        let recordURL = library.deletingLastPathComponent().appending(path: "modulos-de-espada.json")
        // Nobody deletes a whole library one by one: an empty one was lost, and gets everything again.
        let record = own.isEmpty ? nil : read(Record.self, at: recordURL)
        let isSameLibrary = record?.library == list.library
        var taken = record?.taken ?? [:], change = Change()
        // The app was closed in the middle of these: what is here of them came from Espada.
        for name in record?.begun ?? [] { taken[name] = own[name].map { Taken(theirs: nil, mine: $0) } }

        var coming: [String: Stamp] = [:], going: [String] = []
        for (name, theirs) in list.modules {
            // Not there yet, lost, or being replaced at this moment.
            guard there[name]?.isSameVersion(as: theirs) == true else { continue }
            let mine = own[name], before = taken[name]
            if mine == nil, before != nil { continue }
            if let before, mine == before.mine, theirs == before.theirs { continue }
            // Not the one that was taken but the beta's own: it only gives way to its equal.
            if let mine, mine != before?.mine, !mine.isSameVersion(as: theirs),
               !files.contentsEqual(atPath: library.appending(path: name).path, andPath: shelf.appending(path: name).path) {
                taken[name] = nil
            } else {
                coming[name] = theirs
            }
        }
        for (name, before) in taken where list.modules[name] == nil {
            if isSameLibrary, own[name] == before.mine {
                going.append(name)
            } else {
                // Espada's library was begun anew without this one: the beta's is the last there is.
                if own[name] == before.mine { keepInBackup(library.appending(path: name), true) }
                taken[name] = nil
            }
        }

        if !coming.isEmpty || !going.isEmpty {
            // First of all: whatever happens in between, these are not the beta's own.
            let begun = Record(library: record?.library ?? list.library, taken: taken, begun: Array(coming.keys) + going)
            try? write(begun, to: recordURL)
        }
        for (name, theirs) in coming {
            do {
                let place = library.appending(path: name)
                try clone(shelf.appending(path: name), to: place)
                taken[name] = try Taken(theirs: theirs, mine: stamp(of: place))
                switch own[name] {
                case nil: change.added += 1
                case let mine? where mine.isSameVersion(as: theirs): change.merged += 1
                default: change.renewed += 1
                }
            } catch {
                change.note(error)
            }
        }
        for name in going {
            do {
                try files.removeItem(at: library.appending(path: name))
                taken[name] = nil
                change.removed += 1
            } catch {
                change.note(error)
            }
        }
        let now = Record(library: list.library, taken: taken, begun: [])
        if now != record {
            do { try write(now, to: recordURL) } catch { change.note(error) }
        }
        return change
    }

    static func catalogURL(in common: URL) -> URL { common.appending(path: "catalogo.json") }

    /// When Espada last gave something: with another date there is something to take.
    static func given(in common: URL) -> Date? {
        (try? files.attributesOfItem(atPath: listURL(in: common).path))?[.modificationDate] as? Date
    }

    // MARK: - Private

    private struct List: Codable, Equatable {
        /// When the library it comes from was begun: an app that was deleted and installed again has another.
        let library: TimeInterval
        /// All that Espada has, each as it was when it was laid in the common folder.
        let modules: [String: Stamp]
    }

    /// What the beta took, to tell it from what was imported or deleted in the beta itself.
    private struct Record: Codable, Equatable {
        let library: TimeInterval
        let taken: [String: Taken]
        /// What is being replaced or deleted. None when it was finished.
        let begun: [String]
    }

    private struct Taken: Codable, Equatable {
        /// Nil: some version of Espada's.
        let theirs: Stamp?
        let mine: Stamp
    }

    /// One file and no other: the same module imported again is another file, in blocks of its own.
    private struct Stamp: Codable, Equatable {
        let size: Int64
        let date: TimeInterval
        let file: UInt64

        /// What tells one version of a module from another, as in the catalog.
        func isSameVersion(as other: Stamp) -> Bool { size == other.size && date == other.date }
    }

    private static var files: FileManager { .default }
    private static func shelf(in common: URL) -> URL { common.appending(path: "Modules") }
    private static func listURL(in common: URL) -> URL { common.appending(path: "modulos.json") }

    /// One that cannot be looked at is an error, or it would pass for deleted.
    private static func modules(in folder: URL) throws -> [String: Stamp] {
        var found: [String: Stamp] = [:]
        for name in try files.contentsOfDirectory(atPath: folder.path)
        where ModuleKind.from(fileExtension: (name as NSString).pathExtension) != nil {
            do { found[name] = try stamp(of: folder.appending(path: name)) } catch POSIXError.ENOENT {}
        }
        return found
    }

    private static func stamp(of file: URL) throws -> Stamp {
        var info = stat()
        guard lstat(file.path, &info) == 0 else { throw lastError() }
        let date = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
        return Stamp(size: info.st_size, date: date, file: info.st_ino)
    }

    /// From the disk: a `URL` goes on giving the date it read once.
    private static func birth(of folder: URL) -> TimeInterval {
        let date = (try? files.attributesOfItem(atPath: folder.path))?[.creationDate] as? Date
        return date?.timeIntervalSinceReferenceDate ?? 0
    }

    /// Whole or not at all, and never as a real copy: that would be the second library.
    private static func clone(_ file: URL, to place: URL) throws {
        let new = place.deletingLastPathComponent().appending(path: ".nuevo")
        try? files.removeItem(at: new)
        guard clonefile(file.path, new.path, 0) == 0 else { throw lastError() }
        // Espada's own file is the one that goes there.
        keepInBackup(new, false)
        guard rename(new.path, place.path) == 0 else { throw lastError() }
    }

    private static func keepInBackup(_ file: URL, _ keep: Bool) {
        var file = file, values = URLResourceValues()
        values.isExcludedFromBackup = !keep
        try? file.setResourceValues(values)
    }

    private static func lastError() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

    private static func read<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// Out of the backup, like the clones it tells of: without them it would call them all deleted.
    private static func write(_ value: some Encodable, to url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
        keepInBackup(url, false)
    }
}
