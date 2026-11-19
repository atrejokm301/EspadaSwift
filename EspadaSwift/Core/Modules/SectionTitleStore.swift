import Foundation

/// The section-title rules learned for each module (`SectionTitleRules`): in memory, and in a
/// small file in Caches so each module is learned once. A module whose file changes (size or
/// date) is learned again.
///
/// Learning reads a few hundred entries, so it never runs on the main thread nor under the
/// store's database lock: it opens its own read-only connection on a background task, like
/// the other whole-module indexes (topic index, Strong bridge, tagged twin).
final class SectionTitleStore: @unchecked Sendable {
    static let shared = SectionTitleStore()

    /// Bump when the learning changes: rules saved by an older version are learned again.
    static let version = 1

    private struct Saved: Codable {
        var version: Int
        var modules: [String: SavedModule]
    }

    private struct SavedModule: Codable {
        var signature: String
        var rules: SectionTitleRules
    }

    private let lock = NSLock()
    private var memory: [String: SavedModule] = [:]
    /// Modules that could not be read this session (by file version): not asked again until
    /// the next launch, so a damaged module is not sampled at every lookup.
    private var unreadable: [String: String] = [:]
    private var loaded = false
    /// Learnings in flight: everyone who asks meanwhile waits for the same one.
    private var inFlight: [String: Task<SectionTitleRules?, Never>] = [:]
    private let fileURL: URL

    init(directory: URL? = nil) {
        let base = directory
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        fileURL = base.appendingPathComponent("section-titles.json")
    }

    /// Modules are named by file, not by path: the app's container path changes between
    /// installs, the file name does not.
    private static func key(_ path: String) -> String {
        (path as NSString).lastPathComponent.lowercased()
    }

    /// Call with `lock` held.
    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              saved.version == Self.version else { return }
        memory = saved.modules
    }

    /// The rules already learned for this file, or nil when it has to be learned (never read,
    /// or changed since). A module that could not be read this session answers «no titles».
    func known(for path: String) -> SectionTitleRules? {
        let signature = ModuleFileSignature.of(path)
        let key = Self.key(path)
        return lock.withLock {
            loadIfNeeded()
            if let hit = memory[key], hit.signature == signature { return hit.rules }
            if unreadable[key] == signature { return SectionTitleRules() }
            return nil
        }
    }

    private func remember(_ rules: SectionTitleRules?, for path: String) {
        let signature = ModuleFileSignature.of(path)
        let key = Self.key(path)
        lock.withLock {
            loadIfNeeded()
            guard let rules else {
                unreadable[key] = signature
                return
            }
            memory[key] = SavedModule(signature: signature, rules: rules)
            // Written whole, atomically and under the lock: a crash leaves the old file, and
            // two modules finishing together cannot write over each other's entry.
            if let data = try? JSONEncoder().encode(Saved(version: Self.version, modules: memory)) {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }

    /// Learn the module's rules now if they are not known. Returns them, and whether they were
    /// unknown when asked (`fresh`: what the caller shows from that module was drawn without
    /// them). Everyone who asks while a learning is in flight waits for that same learning,
    /// so the entry on screen when it ends is the one that gets redrawn.
    func learnIfNeeded(path: String, kind: ModuleKind) async -> (rules: SectionTitleRules, fresh: Bool)? {
        if let rules = known(for: path) { return (rules, false) }
        let key = Self.key(path)
        let task: Task<SectionTitleRules?, Never> = lock.withLock {
            if let running = inFlight[key] { return running }
            let started = Task.detached(priority: .utility) { [self] () -> SectionTitleRules? in
                var rules: SectionTitleRules?
                if let db = try? ModuleDatabase(path: path), let entries = try? db.sampleEntries(kind: kind) {
                    rules = SectionTitleRules.learn(entries)
                }
                self.remember(rules, for: path)
                return rules
            }
            inFlight[key] = started
            return started
        }
        let rules = await task.value
        lock.withLock {
            if inFlight[key] == task { inFlight[key] = nil }
        }
        guard let rules else { return nil }
        return (rules, true)
    }

    /// Forget what was learned for one file (tests).
    func forget(path: String) {
        let key = Self.key(path)
        lock.withLock {
            loadIfNeeded()
            unreadable[key] = nil
            guard memory.removeValue(forKey: key) != nil else { return }
            if let data = try? JSONEncoder().encode(Saved(version: Self.version, modules: memory)) {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }
}
