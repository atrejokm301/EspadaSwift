import Foundation

/// Copies the modules embedded in a family build into the normal library on first launch.
///
/// The copies are ordinary library files, so importing more modules, switching between them and
/// deleting them work exactly as for anything the user imported. Builds without a `SeedModules`
/// folder never copy anything. It runs once: a library that already has modules is left alone,
/// and a module the user deletes later does not come back.
enum BundledModuleSeeder {
    static let folderName = "SeedModules"

    enum Outcome: Equatable {
        case nothingBundled
        case alreadyDone
        case existingLibraryKept
        case seeded(copied: Int)
        case incomplete(copied: Int, failed: Int)
    }

    /// Blocking file work: call off the main thread.
    ///
    /// State lives next to the library, on disk. `bundled-seed.tmp` exists while a first copy is
    /// under way, so a launch killed halfway resumes instead of mistaking its partial library
    /// for one the user built. `bundled-seed.done` ends the whole thing for good.
    static func seedIfNeeded(
        from bundled: URL?,
        into library: URL,
        fileManager fm: FileManager = .default
    ) -> Outcome {
        guard let bundled else { return .nothingBundled }
        let names = moduleNames(in: bundled, fileManager: fm).sorted()
        guard !names.isEmpty else { return .nothingBundled }

        let root = library.deletingLastPathComponent()
        let doneMarker = root.appendingPathComponent("bundled-seed.done")
        let work = root.appendingPathComponent("bundled-seed.tmp", isDirectory: true)

        if fm.fileExists(atPath: doneMarker.path) {
            try? fm.removeItem(at: work)
            return .alreadyDone
        }
        let resuming = fm.fileExists(atPath: work.path)
        if !resuming, !moduleNames(in: library, fileManager: fm).isEmpty {
            return fm.createFile(atPath: doneMarker.path, contents: Data())
                ? .existingLibraryKept
                : .incomplete(copied: 0, failed: 0)
        }

        // One mark per module already handed over, so a module deleted to free space while
        // another is still pending is not copied back on the retry.
        let delivered = work.appendingPathComponent("delivered", isDirectory: true)
        do {
            try fm.createDirectory(at: library, withIntermediateDirectories: true)
            try fm.createDirectory(at: delivered, withIntermediateDirectories: true)
        } catch {
            return .incomplete(copied: 0, failed: names.count)
        }

        var copied = 0
        var failed = 0
        for name in names {
            let dest = library.appendingPathComponent(name)
            let mark = delivered.appendingPathComponent(name)
            if fm.fileExists(atPath: mark.path) { continue } // the user may have deleted it since
            if fm.fileExists(atPath: dest.path) { // never overwrite
                fm.createFile(atPath: mark.path, contents: Data())
                continue
            }
            let partial = work.appendingPathComponent(name)
            do {
                try? fm.removeItem(at: partial)
                try fm.copyItem(at: bundled.appendingPathComponent(name), to: partial)
                try fm.moveItem(at: partial, to: dest) // appears in the library only when whole
                fm.createFile(atPath: mark.path, contents: Data())
                copied += 1
            } catch {
                try? fm.removeItem(at: partial)
                failed += 1
            }
        }

        guard failed == 0, fm.createFile(atPath: doneMarker.path, contents: Data()) else {
            return .incomplete(copied: copied, failed: failed)
        }
        try? fm.removeItem(at: work)
        return .seeded(copied: copied)
    }

    private static func moduleNames(in folder: URL, fileManager fm: FileManager) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter {
            ModuleKind.from(fileExtension: ($0 as NSString).pathExtension) != nil
        }
    }
}
