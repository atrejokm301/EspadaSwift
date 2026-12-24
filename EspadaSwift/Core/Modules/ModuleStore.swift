import Foundation
import Observation
import os
import UIKit

/// Catalog + lazy open of e-Sword modules. Only selected modules are opened.
@Observable
final class ModuleStore {
    private(set) var modules: [ModuleInfo] = []
    /// Bumped each time the catalog is read again (scan, import, delete). A module replaced
    /// under the same file name keeps its path, so whatever was learned from the paths alone
    /// (the badge probes) has to be asked again.
    @ObservationIgnored private(set) var catalogGeneration = 0
    @ObservationIgnored private var knownParticleLexicon: (catalog: Int, path: String?)?
    private(set) var isScanning = false
    private(set) var lastError: String?
    private(set) var importProgress: Double?
    private(set) var importStatus: String?

    private var openDBs: [String: ModuleDatabase] = [:]
    private var openOrder: [String] = []
    /// Soft cap: active Bible + study modules + a few probes (drops under memory pressure).
    private var maxOpen = 8
    private let maxOpenRelaxed = 8
    private let maxOpenPressure = 3
    /// Interactive module IO (chapter / commentary / dict). Utility was starving version switches.
    private let ioQueue = DispatchQueue(label: "com.asignaciondelcielo.espada.modules", qos: .userInitiated)
    /// The badge probes (which modules have something for this verse or word) run here, each
    /// module on a connection of its own, closed after: never queued with the panes' reads on
    /// `ioQueue`, never holding `dbLock`, and never pushing the modules in use out of
    /// `openDBs`. With Kevin's 633 modules one probe opens up to 245 files; with a copy of
    /// them the probe after a verse tap ended at about 0.55 s here, against 1.4 s on `ioQueue`
    /// (Mac simulator, 2026-12-05).
    private let probeQueue = DispatchQueue(label: "com.asignaciondelcielo.espada.modules.probe", qos: .utility)
    /// Nobody waits for what Espada gives the beta.
    private let sharingQueue = DispatchQueue(label: "com.asignaciondelcielo.espada.modules.sharing", qos: .utility)
    /// What the beta has taken already.
    @ObservationIgnored private var takenGift: Date?

    // MARK: - Strong's reverse index

    /// State of the concordance index, for the UI to explain itself while it builds.
    enum StrongIndexState: Equatable, Sendable {
        case idle
        case building(Double)
        case ready(occurrences: Int)
        case unavailable(String)
    }

    private(set) var strongIndexState: StrongIndexState = .idle
    private var strongIndex: StrongIndex?
    private var strongIndexTask: Task<Void, Never>?

    /// Open the index, building it if the interlinear changed or a lexicon came. Safe to call repeatedly —
    /// a build already in flight is not restarted.
    ///
    /// Built at `.utility` rather than on the interactive queue: it is a one-off of some 15 seconds
    /// that nothing is waiting on, and reading should stay smooth while it runs.
    @MainActor
    func ensureStrongIndex(interlinearPath: String?) {
        guard strongIndexTask == nil else { return }
        guard let path = interlinearPath, FileManager.default.fileExists(atPath: path) else {
            strongIndexState = .unavailable("No hay una Biblia interlineal instalada.")
            return
        }
        // Lexicons contribute citation forms the interlinear never inflects.
        let lexiconPaths = modules(of: .lexicon).filter { !$0.encrypted }.map(\.path)
            + modules(of: .dictionary).filter { $0.hasStrongs && !$0.encrypted }.map(\.path)

        strongIndexTask = Task { [weak self] in
            guard let self else { return }
            let source = StrongIndex.Source(path: path)
            do {
                let (index, current) = try await Task.detached(priority: .utility) {
                    let index = try StrongIndex(url: StrongIndex.defaultURL())
                    return (index, index.isCurrent(for: source, lexicons: lexiconPaths) ? index.occurrenceCount : nil)
                }.value

                if let current {
                    await MainActor.run {
                        self.strongIndex = index
                        self.strongIndexState = .ready(occurrences: current)
                        self.strongIndexTask = nil
                    }
                    return
                }

                await MainActor.run { self.strongIndexState = .building(0) }
                let count = try await Task.detached(priority: .utility) {
                    try index.rebuild(from: source, lexicons: lexiconPaths) { fraction in
                        Task { @MainActor in
                            if case .building = self.strongIndexState {
                                self.strongIndexState = .building(fraction)
                            }
                        }
                    }
                }.value

                await MainActor.run {
                    self.strongIndex = index
                    self.strongIndexState = .ready(occurrences: count)
                    self.strongIndexTask = nil
                }
            } catch {
                await MainActor.run {
                    self.strongIndexState = .unavailable(error.localizedDescription)
                    self.strongIndexTask = nil
                }
            }
        }
    }

    /// Strong's code for a Hebrew/Greek word, for linking original script inside prose.
    /// Returns nil until the index is built, so text simply renders unlinked meanwhile.
    func strong(forOriginalForm form: String, printed: String?, entry: String?) -> String? {
        strongIndex?.strong(forForm: form, printed: printed, entry: entry)
    }

    /// Every verse using this Strong's code, plus the true total when the list is capped.
    func concordance(for strong: String, limit: Int = 500) -> (verses: [StrongIndex.Occurrence], total: Int) {
        guard let index = strongIndex else { return ([], 0) }
        return (index.occurrences(of: strong, limit: limit), index.occurrenceCount(of: strong))
    }
    /// Protects openDBs / openOrder. All open+query paths take this lock so concurrent
    /// Task.detached lookups cannot race or evict a live DatabaseQueue (device crash).
    private let dbLock = NSLock()
    private var memoryObserver: NSObjectProtocol?

    private var metaCache: [String: CachedMeta] = [:]
    /// Decoded chapter verses (LRU). Survives flips and version re-reads of the same BCV.
    let chapterCache = ChapterCache(maxEntries: 8)

    private struct CachedMeta: Codable {
        /// Bump when `ModuleInfo` gains a field that has to be measured rather than
        /// defaulted. Old entries lack the key, so decoding throws and the whole cache is
        /// discarded — one rescan, then everything is populated again.
        /// 2: adds `health`.
        /// 3: `encrypted` is judged by content, never by extension; the title falls back to
        ///    `Details.Description` (legacy modules). Every module is measured again once.
        let schemaVersion: Int
        let size: UInt64
        let mtime: TimeInterval
        let info: ModuleInfo

        static let currentSchemaVersion = 3
    }

    var modulesDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("EspadaSwift/Modules", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var cacheURL: URL {
        modulesDirectory.deletingLastPathComponent().appendingPathComponent("module-meta-cache.json")
    }

    init() {
        loadMetaCache()
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleMemoryPressure()
        }
    }

    deinit {
        if let memoryObserver {
            NotificationCenter.default.removeObserver(memoryObserver)
        }
    }

    /// Jetsam / low-memory: drop idle module DBs and shrink the open-cache cap.
    func handleMemoryPressure() {
        dbLock.lock()
        maxOpen = maxOpenPressure
        // Keep only the most recently used handles
        while openOrder.count > maxOpen {
            let evict = openOrder.removeFirst()
            openDBs.removeValue(forKey: evict)
        }
        dbLock.unlock()
        chapterCache.shrink(to: 2)
        clearInterlinearTokenCache()
        // Study indexes rebuild on next use.
        StrongGlossSource.shared.clear()
        DictionaryTopicIndexCache.shared.clear()
        clearStrongRenderingsCache()
    }

    /// After pressure eases (next chapter load / resume), allow a few more handles again.
    func relaxMemoryPressure() {
        dbLock.lock()
        maxOpen = maxOpenRelaxed
        dbLock.unlock()
    }

    // MARK: - Catalog

    /// Fast launch path: list files from disk + cache; SQLite Details only for new files.
    @MainActor
    func rescan() async {
        isScanning = true
        lastError = nil
        defer { isScanning = false }

        let dir = modulesDirectory
        let cacheSnapshot = metaCache

        do {
            let list: [ModuleInfo] = try await withCheckedThrowingContinuation { cont in
                ioQueue.async {
                    // What an import left when the app was closed in the middle of it.
                    try? FileManager.default.removeItem(at: dir.appendingPathComponent(Self.unfinishedImport))
                    cont.resume(returning: Self.scanDirectory(dir, cache: cacheSnapshot, lightweight: true))
                }
            }
            rebuildCache(from: list, dir: dir)
            modules = Self.sorted(list)
            catalogGeneration &+= 1
            demotedDuplicatePaths = Self.demotedDuplicates(in: modules)
            giveLibrary()
        } catch {
            lastError = error.localizedDescription
            // Keep previous catalog rather than crash
        }
    }

    // MARK: - One library with the beta

    /// Espada: after every scan its modules are laid where the beta finds them (`SharedLibrary`).
    private func giveLibrary() {
        guard !SharedLibrary.takes, let common = SharedLibrary.commonFolder else { return }
        let library = modulesDirectory, catalog = cacheURL
        sharingQueue.async {
            _ = Self.sharing("given") { try SharedLibrary.give(library, catalog: catalog, to: common) }
        }
    }

    /// The beta: its library gets what Espada has now. True when the catalog has to be scanned again.
    @MainActor
    @discardableResult
    func takeLibrary() async -> Bool {
        guard SharedLibrary.takes, let common = SharedLibrary.commonFolder,
              let gift = SharedLibrary.given(in: common), gift != takenGift else { return false }
        let library = modulesDirectory
        let change = await withCheckedContinuation { cont in
            ioQueue.async {
                cont.resume(returning: Self.sharing("taken") { try SharedLibrary.take(from: common, into: library) })
            }
        }
        guard let change else { return false }
        if change.failed == 0 { takenGift = gift }
        guard change.isInCatalog else { return false }
        // What Espada measured of the new ones; the scan still checks each file's size and date.
        metaCache.merge(Self.readMetaCache(SharedLibrary.catalogURL(in: common))) { _, theirs in theirs }
        // A module that was replaced goes on being read from its old file while it is open.
        dbLock.lock()
        openDBs.removeAll()
        openOrder.removeAll()
        dbLock.unlock()
        chapterCache.removeAll()
        clearInterlinearTokenCache()
        return true
    }

    /// No library depends on it: a failure is a line in the log, and the next time it goes on from there.
    private static func sharing(_ verb: String, _ work: () throws -> SharedLibrary.Change) -> SharedLibrary.Change? {
        let log = Logger(subsystem: "com.asignaciondelcielo.espada37swift", category: "SharedLibrary")
        let start = Date(), before = freeSpace()
        do {
            let change = try work()
            let line = "\(verb): \(change), \(-start.timeIntervalSinceNow) s, free \(before) -> \(freeSpace())"
            log.notice("\(line, privacy: .public)")
            return change
        } catch {
            log.error("\(verb, privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private static func freeSpace() -> Int {
        let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacity ?? 0
    }

    func modules(of kind: ModuleKind, includeEncrypted: Bool = false) -> [ModuleInfo] {
        let list = modules.filter { $0.kind == kind && (includeEncrypted || !$0.encrypted) }
        guard !demotedDuplicatePaths.isEmpty else { return list }
        // Stable partition: a damaged copy sinks below its clean twin but is never hidden,
        // so anything that takes `.first` (default module, badges) lands on the good one.
        let clean = list.filter { !demotedDuplicatePaths.contains($0.path) }
        let damaged = list.filter { demotedDuplicatePaths.contains($0.path) }
        return clean + damaged
    }

    /// Paths of modules that duplicate a healthier copy of the same work.
    /// Recomputed on every catalog reload; empty when nothing is duplicated.
    private(set) var demotedDuplicatePaths: Set<String> = []

    /// For each group of copies of the same work, keep the healthiest and demote the rest.
    static func demotedDuplicates(in list: [ModuleInfo]) -> Set<String> {
        var demoted: Set<String> = []
        var groups: [[ModuleInfo]] = []

        for module in list {
            if let index = groups.firstIndex(where: { $0[0].isSameWork(as: module) }) {
                groups[index].append(module)
            } else {
                groups.append([module])
            }
        }

        for group in groups where group.count > 1 {
            let best = group.min { $0.healthRank < $1.healthRank }
            guard let best, let bestRank = group.map(\.healthRank).min() else { continue }
            // Only demote when a copy is genuinely healthier — identical twins keep order.
            guard group.contains(where: { $0.healthRank > bestRank }) else { continue }
            for module in group where module.path != best.path && module.healthRank > bestRank {
                demoted.insert(module.path)
            }
        }
        return demoted
    }

    /// Copy preferred Spanish study Bibles from Downloads into the app library if missing.
    /// - Plain RV1960 (as-is Spanish)
    /// - Interlinear iRV 1960+ and/or RV1960+ Strong
    /// Skips entirely when the library already has any Bible (cold-start / battery).
    @MainActor
    func ensurePreferredSpanishBibles() async {
        // Device cold start: never scan huge Downloads folders if we already have Bibles.
        let bibles = modules(of: .bible)
        if !bibles.isEmpty { return }

        let wantedNames = [
            "RV1960 Reina Valera 1960.bbli",
            "AB-rv1960_reina_valera_1960.bbli",
            "00Interlineal-iRV 1960+.bbli",
            "AA-rv1960+_reina_valera_1960_con_strong.bbli",
        ]
        // Simulator / Mac-side seeds only — avoid enumerating large dirs on phone.
        #if targetEnvironment(simulator)
        let searchRoots: [URL] = [
            FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first,
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads"),
            URL(fileURLWithPath: "/Users/amed301/Downloads/E-Sword for Apple (3)"),
            URL(fileURLWithPath: "/Users/amed301/Downloads/E-Sword for Apple"),
        ].compactMap { $0 }
        #else
        let searchRoots: [URL] = []
        #endif

        guard !searchRoots.isEmpty else { return }

        var toImport: [URL] = []
        let existing = Set(modules.map { $0.filename.lowercased() })

        for name in wantedNames {
            if existing.contains(name.lowercased()) { continue }
            // Also match by simplified key
            let key = name.lowercased()
                .replacingOccurrences(of: " ", with: "")
            if existing.contains(where: { $0.replacingOccurrences(of: " ", with: "") == key }) {
                continue
            }
            for root in searchRoots {
                let candidate = root.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: candidate.path) {
                    toImport.append(candidate)
                    break
                }
                // Fuzzy: any file in folder matching tokens
                if let kids = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
                    if let hit = kids.first(where: { url in
                        let n = url.lastPathComponent.lowercased()
                        if name.lowercased().contains("interlineal") {
                            return n.contains("interlineal") && n.contains("1960") && n.hasSuffix(".bbli")
                        }
                        if name.lowercased().contains("con_strong") || name.contains("+") {
                            return n.contains("rv1960") && n.contains("strong") && n.hasSuffix(".bbli")
                        }
                        return n.contains("rv1960") && n.contains("reina") && !n.contains("strong")
                            && !n.contains("interlineal") && n.hasSuffix(".bbli")
                    }) {
                        if !existing.contains(hit.lastPathComponent.lowercased()) {
                            toImport.append(hit)
                        }
                        break
                    }
                }
            }
        }

        guard !toImport.isEmpty else { return }
        _ = await importFiles(from: toImport)
        await rescan()
    }

    /// Shown in the Library when embedded modules could not be copied.
    private(set) var seedProblem: String?

    /// Family build: copy the embedded modules into the library once. Anything that could not
    /// be copied is reported in the Library and retried on the next launch.
    @MainActor
    func seedBundledModulesIfNeeded() async {
        guard let bundled = Bundle.main.url(forResource: BundledModuleSeeder.folderName, withExtension: nil) else {
            return
        }
        let library = modulesDirectory
        let outcome: BundledModuleSeeder.Outcome = await withCheckedContinuation { cont in
            ioQueue.async {
                cont.resume(returning: BundledModuleSeeder.seedIfNeeded(from: bundled, into: library))
            }
        }
        if case .incomplete(_, let failed) = outcome, failed > 0 {
            seedProblem = "Módulos incluidos sin copiar: \(failed). Revise el espacio disponible y vuelva a abrir la app."
        }
    }

    // MARK: - Import (memory-safe)

    /// Import files/folders one-by-one off the main thread. Safe for large batches.
    @MainActor
    func importFiles(from urls: [URL], progress: ((Double, String) -> Void)? = nil) async -> (ok: Int, failed: Int) {
        importProgress = 0
        importStatus = "Preparando…"
        lastError = nil

        // Security scope for picker roots (must start on this call stack)
        var rootAccessors: [URL] = []
        for url in urls {
            if url.startAccessingSecurityScopedResource() {
                rootAccessors.append(url)
            }
        }

        defer {
            for url in rootAccessors {
                url.stopAccessingSecurityScopedResource()
            }
            importProgress = nil
            importStatus = nil
        }

        // Expand folders on background queue
        let moduleURLs: [URL] = await withCheckedContinuation { cont in
            ioQueue.async {
                cont.resume(returning: ESwordImportFilter.expandToModuleFiles(urls))
            }
        }

        guard !moduleURLs.isEmpty else {
            lastError = "No se encontraron módulos e-Sword (.bbli, .cmti, .dcti, .lexi…)."
            return (0, max(1, urls.count))
        }

        let destDir = modulesDirectory
        var ok = 0
        var failed = 0
        let total = moduleURLs.count

        for (index, url) in moduleURLs.enumerated() {
            let name = url.lastPathComponent
            importStatus = "Copiando \(index + 1)/\(total): \(name)"
            importProgress = Double(index) / Double(max(total, 1))
            progress?(importProgress ?? 0, importStatus ?? "")

            let result: Result<Void, Error> = await withCheckedContinuation { cont in
                ioQueue.async {
                    autoreleasepool {
                        let nested = url.startAccessingSecurityScopedResource()
                        defer { if nested { url.stopAccessingSecurityScopedResource() } }
                        do {
                            let dest = destDir.appendingPathComponent(name)
                            // Prefer coordinated copy for Files provider / iCloud
                            try Self.copyFileCoordinated(from: url, to: dest)
                            // An open module would go on being read from its old file.
                            self.close(path: dest.path)
                            cont.resume(returning: .success(()))
                        } catch {
                            cont.resume(returning: .failure(error))
                        }
                    }
                }
            }

            switch result {
            case .success:
                ok += 1
            case .failure(let error):
                failed += 1
                lastError = error.localizedDescription
            }

            // Let UI + jetsam pressure recover between large files
            await Task.yield()
            try? await Task.sleep(nanoseconds: 30_000_000) // 30ms
        }

        importProgress = 1
        importStatus = "Indexando catálogo…"
        await rescan()
        return (ok, failed)
    }

    @MainActor
    func importFromFolder(path: String) async -> Int {
        await importFiles(from: [URL(fileURLWithPath: path)]).ok
    }

    @MainActor
    func deleteModule(_ module: ModuleInfo) async {
        close(path: module.path)
        try? FileManager.default.removeItem(atPath: module.path)
        metaCache.removeValue(forKey: module.filename.lowercased())
        saveMetaCache()
        await rescan()
    }

    /// Wipe catalog modules (recovery). Does not delete the app.
    @MainActor
    func clearAllModules() async {
        dbLock.lock()
        openDBs.removeAll()
        openOrder.removeAll()
        dbLock.unlock()
        chapterCache.removeAll()
        let dir = modulesDirectory
        if let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) {
            for name in names {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
            }
        }
        metaCache.removeAll()
        saveMetaCache()
        modules = []
        catalogGeneration &+= 1
    }

    // MARK: - Queries (thread-safe)

    /// Open (or reuse) a module DB. Must be called while `dbLock` is held.
    private func openDatabaseUnlocked(path: String) throws -> ModuleDatabase {
        if let existing = openDBs[path] {
            touchUnlocked(path)
            return existing
        }
        guard FileManager.default.fileExists(atPath: path) else {
            throw ModuleError.notFound
        }
        let db = try ModuleDatabase(path: path)
        // Section titles this module was already seen to repeat (learned once, kept in Caches).
        db.sectionRules = SectionTitleStore.shared.known(for: path)
        openDBs[path] = db
        openOrder.append(path)
        while openOrder.count > maxOpen {
            let evict = openOrder.removeFirst()
            // Never drop the path we just opened
            if evict == path { openOrder.append(evict); break }
            openDBs.removeValue(forKey: evict)
        }
        return db
    }

    private func touchUnlocked(_ path: String) {
        if let idx = openOrder.firstIndex(of: path) {
            openOrder.remove(at: idx)
            openOrder.append(path)
        }
    }

    /// Run work against a module DB with exclusive open/evict protection.
    private func withDatabase<T>(path: String, _ body: (ModuleDatabase) throws -> T) throws -> T {
        dbLock.lock()
        defer { dbLock.unlock() }
        let db = try openDatabaseUnlocked(path: path)
        return try body(db)
    }

    /// Background-friendly wrapper (serial queue so we never hammer SQLite from many threads).
    private func onIOQueue<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { cont in
            ioQueue.async {
                autoreleasepool {
                    do {
                        cont.resume(returning: try work())
                    } catch {
                        cont.resume(throwing: error)
                    }
                }
            }
        }
    }

    func loadChapter(modulePath: String, book: Int, chapter: Int) throws -> [VerseRow] {
        // Hot path: already decoded chapter still in RAM
        if let cached = chapterCache.verse(for: modulePath, book: book, chapter: chapter) {
            return cached
        }
        relaxMemoryPressure()
        let decoded = try withDatabase(path: modulePath) { db in
            let rows = try db.loadChapter(book: book, chapter: chapter)
            if let first = rows.first, ESwordText.looksEncrypted(first.scripture) {
                throw ModuleError.encrypted
            }
            return Self.verseRows(rows)
        }
        chapterCache.store(decoded, path: modulePath, book: book, chapter: chapter)
        return decoded
    }

    /// A chapter's stored cells as reading rows: each verse cleaned, its section titles cut
    /// out of its text (`BibleTitles`) and handed to the verse they are drawn above.
    static func verseRows(_ rows: [(verse: Int, scripture: String)]) -> [VerseRow] {
        // Plain-text title lines are read only when few verses of the chapter open with one:
        // a module that starts every verse on a new line has no titles there.
        var textSpans: [Int: [BibleTitles.Span]] = [:]
        var leads = 0
        for (i, row) in rows.enumerated() where row.scripture.utf8.count <= 12_000 && BibleTitles.isPlainText(row.scripture) {
            let spans = BibleTitles.find(row.scripture, textLines: true)
            guard !spans.isEmpty else { continue }
            textSpans[i] = spans
            if spans.contains(where: { $0.kind != .next }) { leads += 1 }
        }
        let readsTextTitles = leads <= 3 || leads * 5 <= rows.count * 2

        // Process one verse at a time so large interlinear chapters don't peak RAM.
        // Cap decode work: interlinear HTML can be huge; full clean of every verse
        // was the main “version switch forever” cost.
        var out: [VerseRow] = rows.enumerated().map { i, row in
            autoreleasepool { () -> VerseRow in
                let raw = row.scripture
                if raw.count > 12_000 {
                    // Keep raw for study mode / red-letter; show a truncated plain body.
                    let plain = ESwordText.versePlain(String(raw.prefix(12_000))) + "…"
                    return VerseRow(verse: row.verse, raw: raw, tokens: [], plain: plain)
                }
                let spans: [BibleTitles.Span]
                if raw.contains(BibleTitles.openMark) || raw.contains(BibleTitles.closeMark) {
                    // The module's own text carries the marks: never cut, never marked.
                    spans = []
                } else if BibleTitles.isPlainText(raw) {
                    spans = readsTextTitles ? (textSpans[i] ?? []) : []
                } else {
                    spans = BibleTitles.find(raw, textLines: false)
                }
                guard !spans.isEmpty else {
                    return VerseRow(
                        verse: row.verse, raw: raw, tokens: [],
                        plain: ESwordText.versePlain(raw)
                    )
                }
                let cut = BibleTitles.split(raw, spans: spans)
                // Whether the cell is RTF is judged once, on the whole cell: cut from its
                // title group, the verse alone may no longer look like RTF and would keep a
                // stray control word that the whole cell loses.
                let rtf = BibleTitles.isRTF(raw)
                var titles: [VerseTitle] = []
                for (k, piece) in cut.titles.enumerated() {
                    let text = ESwordText.headingPlain(piece.raw, rtfCell: rtf)
                    // An empty title draws nothing, but keeps its number: the tokenizer counts it.
                    if !text.isEmpty {
                        titles.append(VerseTitle(verse: row.verse, index: k, kind: piece.kind, plain: text))
                    }
                }
                return VerseRow(
                    verse: row.verse,
                    raw: raw,
                    tokens: [],
                    plain: ESwordText.versePlain(cut.body, rtfCell: rtf),
                    body: cut.body,
                    bodyIsRTF: rtf,
                    markedRaw: BibleTitles.marked(raw, spans: spans),
                    titles: titles
                )
            }
        }

        // A title stored at the end of a verse belongs above the next one; the last verse's
        // is shown after it, never dropped.
        var carried: [VerseTitle] = []
        for i in out.indices {
            let own = out[i].titles
            guard !own.isEmpty || !carried.isEmpty else { continue }
            out[i].headings = carried + own.filter { $0.kind != .next }
            carried = own.filter { $0.kind == .next }
        }
        if !carried.isEmpty, let last = out.indices.last {
            out[last].trailing = carried
        }
        return out
    }

    func loadChapterAsync(modulePath: String, book: Int, chapter: Int) async throws -> [VerseRow] {
        // Fast path on caller thread if already cached (no queue hop)
        if let cached = chapterCache.verse(for: modulePath, book: book, chapter: chapter) {
            return cached
        }
        return try await onIOQueue { try self.loadChapter(modulePath: modulePath, book: book, chapter: chapter) }
    }

    /// Warm prev/next chapters into the cache without blocking the UI (battery-friendly).
    func prefetchChapters(modulePath: String, pairs: [(book: Int, chapter: Int)]) {
        guard !pairs.isEmpty else { return }
        let need = pairs.filter { chapterCache.verse(for: modulePath, book: $0.book, chapter: $0.chapter) == nil }
        guard !need.isEmpty else { return }
        ioQueue.async { [weak self] in
            guard let self else { return }
            for pair in need {
                autoreleasepool {
                    _ = try? self.loadChapter(modulePath: modulePath, book: pair.book, chapter: pair.chapter)
                }
            }
        }
    }

    /// `titleMarks`: `raw` is a row's `markedRaw` (its section titles wrapped in marks).
    func tokenizeVerse(raw: String, verse: Int, titleMarks: Bool = false) -> [VerseToken] {
        let clipped = raw.count > 30_000 ? String(raw.prefix(30_000)) : raw
        return VerseTokenizer.tokenize(rawScripture: clipped, verse: verse, titleMarks: titleMarks)
    }

    /// Raw Scripture cell for one verse (tags preserved). Prefers chapter cache.
    func loadVerseRaw(modulePath: String, book: Int, chapter: Int, verse: Int) throws -> String? {
        if let cached = chapterCache.verse(for: modulePath, book: book, chapter: chapter),
           let row = cached.first(where: { $0.verse == verse }) {
            return row.raw
        }
        return try withDatabase(path: modulePath) { db in
            try db.loadVerse(book: book, chapter: chapter, verse: verse)
        }
    }

    func loadVerseRawAsync(modulePath: String, book: Int, chapter: Int, verse: Int) async throws -> String? {
        if let cached = chapterCache.verse(for: modulePath, book: book, chapter: chapter),
           let row = cached.first(where: { $0.verse == verse }) {
            return row.raw
        }
        return try await onIOQueue {
            try self.loadVerseRaw(modulePath: modulePath, book: book, chapter: chapter, verse: verse)
        }
    }

    /// Session cache for parsed interlinear tokens: path|book|chapter|verse → tokens.
    private var interlinearTokenCache: [String: [InterlinearToken]] = [:]
    private let interlinearTokenCacheLimit = 48

    private func interlinearCacheKey(path: String, book: Int, chapter: Int, verse: Int) -> String {
        "\(path)|\(book)|\(chapter)|\(verse)"
    }

    /// Drop interlinear parse cache (memory pressure / rescan).
    func clearInterlinearTokenCache() {
        dbLock.lock()
        interlinearTokenCache.removeAll(keepingCapacity: false)
        dbLock.unlock()
    }

    private func cachedInterlinearTokens(path: String, book: Int, chapter: Int, verse: Int) -> [InterlinearToken]? {
        dbLock.lock()
        defer { dbLock.unlock() }
        return interlinearTokenCache[interlinearCacheKey(path: path, book: book, chapter: chapter, verse: verse)]
    }

    private func storeInterlinearTokens(_ tokens: [InterlinearToken], path: String, book: Int, chapter: Int, verse: Int) {
        dbLock.lock()
        defer { dbLock.unlock() }
        if interlinearTokenCache.count >= interlinearTokenCacheLimit {
            // Drop arbitrary oldest-ish half (keys are not ordered; cheap eviction)
            let drop = interlinearTokenCache.keys.prefix(interlinearTokenCacheLimit / 2)
            for k in drop { interlinearTokenCache.removeValue(forKey: k) }
        }
        interlinearTokenCache[interlinearCacheKey(path: path, book: book, chapter: chapter, verse: verse)] = tokens
    }

    /// Resolve Spanish (or Strong) word → Strong’s + original script via interlinear modules.
    /// Runs SQLite + parse on the caller’s queue (use `resolveStrongsAsync` from UI).
    /// Strong codes reverse-lookup Spanish + Hebrew/Greek in the current verse.
    /// `reading`: the verse's own words, and which of them was tapped. `isTyped`: by the reader, whose accents may be wrong.
    func resolveStrongs(
        bookNumber: Int,
        chapter: Int,
        verse: Int,
        word: String,
        wordIndex: Int?,
        reading: ReadingWord? = nil,
        isTyped: Bool = false,
        interlinearModules: [ModuleInfo]
    ) throws -> ResolveStrongsResult {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let isStrongQuery = StrongResolve.normalizeStrong(trimmed) != nil

        // Surface forms from plain RV1960 often need folding/stems vs iRV <blu> glosses.
        // For Strong codes, probes are unused (reverse path uses the code itself).
        var probes: [String] = []
        if !isStrongQuery {
            probes = QueryNormalizer.dictionaryVariants(trimmed)
            if probes.isEmpty { probes = [trimmed] }
            if !probes.contains(where: { $0 == trimmed }) {
                probes.insert(trimmed, at: 0)
            }
        } else {
            probes = [trimmed]
        }

        let maps = StrongResolve.rankedInterlinearModules(interlinearModules)
        // One whose numbers stand a word too late is asked last, whatever its name. (Each is looked at when its turn comes.)
        var waiting = maps[...], late: [ModuleInfo] = []
        func next() -> ModuleInfo? {
            while let map = waiting.popFirst() {
                if NumberStyle.of(map.path) != .late { return map }
                late.append(map)
            }
            return late.isEmpty ? nil : late.removeFirst()
        }
        guard !maps.isEmpty else {
            return .empty(
                word: trimmed,
                note: "No hay mapa Strong (RV1960+ con números, o iRV 1960+). Impórtelo en Módulos — se usa en segundo plano mientras lee Reina Valera 1960."
            )
        }

        /// The words of a map with their numbers, and those that it prints for another one put right.
        func numbers(_ raw: String) -> [InterlinearToken] {
            StrongResolve.parseStrongsMapTokens(StrongSlips.corrected(raw: raw, book: bookNumber, chapter: chapter, verse: verse))
        }

        var lastNote = ""
        var lastPath = ""
        var lastTitle = ""
        /// What an interlinear has for it in grey: the answer if no map has it as a word by itself.
        var added: ResolveStrongsResult?

        while let mod = next() {
            let title = mod.displayName.isEmpty ? mod.filename : mod.displayName
            let path = mod.path

            let tokens: [InterlinearToken]
            if let cached = cachedInterlinearTokens(path: path, book: bookNumber, chapter: chapter, verse: verse),
               !cached.isEmpty {
                tokens = cached
            } else {
                let raw: String?
                do {
                    raw = try loadVerseRaw(modulePath: path, book: bookNumber, chapter: chapter, verse: verse)
                } catch {
                    lastNote = "No se pudo leer el versículo en \(title)."
                    lastPath = path
                    lastTitle = title
                    continue
                }

                guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    lastNote = "Versículo vacío en \(title)."
                    lastPath = path
                    lastTitle = title
                    continue
                }
                if ESwordText.looksEncrypted(raw) {
                    lastNote = "Módulo cifrado o ilegible: \(title)."
                    lastPath = path
                    lastTitle = title
                    continue
                }
                if !StrongResolve.looksLikeInterlinearScripture(raw) {
                    lastNote = "\(title) no parece un mapa Strong (iRV o RV1960+ con números)."
                    lastPath = path
                    lastTitle = title
                    continue
                }

                // iRV (<blu>) **or** RV1960+ (palabra <num>H…</num>) — both map plain RV Spanish → Strong
                tokens = numbers(raw)
                if tokens.isEmpty {
                    lastNote = "\(title) no tiene pares palabra↔Strong en este versículo."
                    lastPath = path
                    lastTitle = title
                    continue
                }
                storeInterlinearTokens(tokens, path: path, book: bookNumber, chapter: chapter, verse: verse)
            }

            // That very word where the map can tell, and not another one like it.
            let lined = reading.map { StrongResolve.lined($0.words, with: tokens) } ?? [:]
            let tapped = reading.flatMap { StrongResolve.tapped(trimmed, at: $0.index, lined, in: tokens) }
            /// `found`; or, where that is the number of several words or of another, the one that a
            /// Reina-Valera 1909, which others tagged, has on this very word.
            func own(_ found: ResolveStrongsResult) -> ResolveStrongsResult {
                let code = reading.flatMap {
                    StrongResolve.ownNumber($0, found: found, lined: lined, in: tokens) {
                        maps.lazy.filter { $0.path != path && $0.filename.contains("1909") }.map { edition in
                            numbers((try? self.loadVerseRaw(modulePath: edition.path, book: bookNumber, chapter: chapter, verse: verse)) ?? "")
                        }.first { !$0.isEmpty } ?? []
                    }
                }
                guard let code else { return found }
                let hit = StrongHit(strong: code, spanish: trimmed, greek: "", translit: "", sourceModule: title)
                return ResolveStrongsResult(word: trimmed, hits: [hit], interlinearPath: path, interlinearTitle: title, note: "")
            }
            // It says what that word is, though it has no number for it: no other map is asked. (They
            // are asked by the word alone, and «y» opened the number of another «y».)
            if let reading, let bare = StrongResolve.unnumbered(reading, lined: lined, in: tokens, title: title)
                ?? StrongResolve.beside(reading, lined: lined, in: tokens, title: title) {
                return own(ResolveStrongsResult(
                    word: trimmed, hits: bare.hits, interlinearPath: path, interlinearTitle: title,
                    note: bare.link?.sentence ?? "", link: bare.link
                ))
            }
            if let reading, let spoken = StrongResolve.spokenWith(reading, lined: lined, in: tokens) {
                let others = Array(waiting) + late
                var found = others.isEmpty ? .empty(word: trimmed, note: "") : try resolveStrongs(
                    bookNumber: bookNumber, chapter: chapter, verse: verse,
                    word: spoken.word, wordIndex: nil, interlinearModules: others
                )
                found.link = spoken.link
                return found
            }
            let result = StrongResolve.resolveFromTokens(
                word: trimmed,
                wordIndex: wordIndex,
                tokens: tapped.map { [$0] } ?? tokens,
                interlinearPath: path,
                interlinearTitle: title,
                wordProbes: probes,
                isTyped: isTyped
            )
            // Accept hits that have Strong and/or original script (Spanish may be empty for • glosses)
            if result.hits.contains(where: {
                StrongResolve.normalizeStrong($0.strong) != nil
                    && (StrongResolve.isPlausibleSpanishGloss($0.spanish) || !$0.greek.isEmpty)
            }) || (!result.hits.isEmpty && !isStrongQuery) {
                return own(result)
            }
            if isStrongQuery, !result.hits.isEmpty {
                // Keep best reverse attempt (may only have original script)
                lastNote = result.note
                lastPath = path
                lastTitle = title
                // Prefer returning original script even without Spanish
                if result.hits.contains(where: { !$0.greek.isEmpty }) {
                    return result
                }
            } else if !result.hits.isEmpty {
                return result
            }
            if added == nil, tapped == nil, !isStrongQuery {
                let grey = StrongResolve.resolveFromTokens(
                    word: trimmed, wordIndex: nil, tokens: StrongResolve.adding(trimmed, in: tokens),
                    interlinearPath: path, interlinearTitle: title
                )
                if !grey.hits.isEmpty { added = grey }
            }
            lastNote = result.note
            lastPath = path
            lastTitle = title
        }
        if let added { return added }

        if isStrongQuery, let direct = StrongResolve.resolveDirectStrong(trimmed) {
            var d = direct
            d.interlinearPath = lastPath
            d.interlinearTitle = lastTitle
            d.note = lastNote.isEmpty ? d.note : lastNote
            return d
        }

        return ResolveStrongsResult(
            word: trimmed,
            hits: [],
            interlinearPath: lastPath,
            interlinearTitle: lastTitle,
            note: lastNote.isEmpty
                ? "«\(trimmed)» no aparece en el interlineal de este versículo. Toque otra palabra de contenido (p. ej. amó, Dios, mundo)."
                : lastNote
        )
    }

    /// Async resolve off main thread.
    func resolveStrongsAsync(
        bookNumber: Int,
        chapter: Int,
        verse: Int,
        word: String,
        wordIndex: Int?,
        reading: ReadingWord? = nil,
        isTyped: Bool = false,
        interlinearModules: [ModuleInfo]
    ) async throws -> ResolveStrongsResult {
        try await onIOQueue {
            try self.resolveStrongs(
                bookNumber: bookNumber,
                chapter: chapter,
                verse: verse,
                word: word,
                wordIndex: wordIndex,
                reading: reading,
                isTyped: isTyped,
                interlinearModules: interlinearModules
            )
        }
    }

    /// The number of a word of a Bible in Hebrew, from the interlinear, which prints the same words
    /// (`HebrewText`). nil if it has none for it.
    func resolveHebrewAsync(
        _ reading: ReadingWord, of bible: String?, book: Int, chapter: Int, verse: Int, maps: [ModuleInfo], dictionaries: [ModuleInfo]
    ) async throws -> ResolveStrongsResult? {
        let dictionaries = Array(dictionaries.prefix(StrongRenderings.maxSources))
        return try await onIOQueue {
            for map in maps {
                var place = (chapter: chapter, verse: verse), tokens = self.mapTokens(map, book: book, chapter: chapter, verse: verse)
                // It has no Hebrew: one worded in Spanish only.
                if tokens.contains(where: { !$0.strongs.isEmpty }), tokens.allSatisfy(\.scripts.isEmpty) { continue }
                if HebrewText.isInHebrew(reading.words) {
                    var best = HebrewText.agreement(reading.words, with: tokens)
                    // Not letter by letter: another may be more like it.
                    if best < 1 {
                        for other in HebrewText.places(of: verse, in: chapter, here: self.lastVerses(of: bible, book: book), there: self.lastVerses(of: map.path, book: book)) {
                            let there = self.mapTokens(map, book: book, chapter: other.chapter, verse: other.verse)
                            let agreement = HebrewText.agreement(reading.words, with: there)
                            if agreement > best { (best, place, tokens) = (agreement, other, there) }
                        }
                    }
                    guard best > 0 else { continue }
                }
                let found = HebrewText.numbers(at: reading.index, of: reading.words, in: tokens) {
                    maps.lazy.filter { $0.path != map.path }.map {
                        self.mapTokens($0, book: book, chapter: place.chapter, verse: place.verse).flatMap(\.strongs)
                    }.first { !$0.isEmpty } ?? []
                } headword: { code in
                    // (Some have the pronunciation only.)
                    dictionaries.lazy.compactMap { (try? self.strongRenderings(code: code, in: [$0]))?.original }.first { !$0.isEmpty }
                }
                guard let found else { return nil }
                let title = map.displayName.isEmpty ? map.filename : map.displayName
                let hits = found.codes.map { StrongHit(strong: $0, spanish: reading.word, greek: found.script, translit: "", sourceModule: title) }
                return ResolveStrongsResult(word: reading.word, hits: hits, interlinearPath: map.path, interlinearTitle: title, note: "")
            }
            return nil
        }
    }

    /// What an interlinear has in Spanish for a number, where a Bible has the word that was tapped. nil for a small word.
    func interlinearWordAsync(for code: String, book: Int, chapter: Int, verse: Int, of bible: String?, in map: ModuleInfo) async -> String? {
        try? await onIOQueue {
            func word(_ chapter: Int, _ verse: Int) -> String? {
                StrongResolve.tokensMatchingStrong(code, in: self.mapTokens(map, book: book, chapter: chapter, verse: verse)).lazy
                    .flatMap { $0.spanish.split(separator: " ") }
                    .compactMap { QueryNormalizer.dictionaryVariants(String($0), accents: false).first }
                    .first { StrongResolve.isPlausibleSpanishGloss($0) && !SmallWords.contains(QueryNormalizer.folded($0)) }
            }
            if let here = word(chapter, verse) { return here }
            // It may count its verses in another way, as one in Hebrew does.
            let here = self.lastVerses(of: bible, book: book), there = self.lastVerses(of: map.path, book: book)
            guard here != there else { return nil }
            return HebrewText.places(of: verse, in: chapter, here: here, there: there).lazy.compactMap { word($0.chapter, $0.verse) }.first
        }
    }

    private func lastVerses(of path: String?, book: Int) -> [Int: Int] {
        (try? path.map { path in try withDatabase(path: path) { try $0.lastVerses(book: book) } }) ?? [:]
    }

    /// The words of a verse of a map with their numbers, those that it prints for another one put right.
    private func mapTokens(_ map: ModuleInfo, book: Int, chapter: Int, verse: Int) -> [InterlinearToken] {
        if let cached = cachedInterlinearTokens(path: map.path, book: book, chapter: chapter, verse: verse) { return cached }
        guard let raw = try? loadVerseRaw(modulePath: map.path, book: book, chapter: chapter, verse: verse), !ESwordText.looksEncrypted(raw) else { return [] }
        let tokens = StrongResolve.parseStrongsMapTokens(StrongSlips.corrected(raw: raw, book: book, chapter: chapter, verse: verse))
        if !tokens.isEmpty { storeInterlinearTokens(tokens, path: map.path, book: book, chapter: chapter, verse: verse) }
        return tokens
    }

    func loadCommentary(
        modulePath: String,
        book: Int,
        chapter: Int,
        verse: Int,
        verseScope: Bool,
        chapterScope: Bool,
        bookScope: Bool
    ) throws -> [StudyEntry] {
        try withDatabase(path: modulePath) { db in
            try db.loadCommentary(
                book: book,
                chapter: chapter,
                verse: verse,
                includeVerse: verseScope,
                includeChapter: chapterScope,
                includeBook: bookScope
            )
        }
    }

    func loadCommentaryAsync(
        modulePath: String,
        book: Int,
        chapter: Int,
        verse: Int,
        verseScope: Bool,
        chapterScope: Bool,
        bookScope: Bool
    ) async throws -> [StudyEntry] {
        try await onIOQueue {
            try self.loadCommentary(
                modulePath: modulePath,
                book: book, chapter: chapter, verse: verse,
                verseScope: verseScope, chapterScope: chapterScope, bookScope: bookScope
            )
        }
    }

    func lookupDictionaryAsync(modulePath: String, query: String) async throws -> [DictEntry] {
        try await lookupDictionaryAsync(modulePath: modulePath, search: DictionarySearch(query))
    }

    func lookupDictionaryAsync(modulePath: String, search: DictionarySearch) async throws -> [DictEntry] {
        try await onIOQueue { try self.withDatabase(path: modulePath) { try $0.dictionaryLookup(search) } }
    }

    func lookupDictionaryAsync(modulePath: String, there: DictionarySearch.There) async throws -> [DictEntry] {
        try await onIOQueue { try self.withDatabase(path: modulePath) { try $0.dictionaryLookup(there) } }
    }

    func dictionaryEntryAsync(modulePath: String, strong: String) async throws -> DictEntry? {
        try await onIOQueue { try self.withDatabase(path: modulePath) { try $0.dictionaryEntry(strong: strong) } }
    }

    /// Strong bridge articles of one dictionary, in one trip to the module.
    func strongBridgeEntriesAsync(modulePath: String, candidates: [StrongBridge.Candidate]) async throws -> [DictEntry] {
        try await onIOQueue {
            try self.withDatabase(path: modulePath) { try $0.strongBridgeEntries(candidates: candidates) }
        }
    }

    /// One topic by rowid (a tap in a topic index). `prefer`: "dictionary" or "lexicon".
    func topicEntryAsync(modulePath: String, rowid: Int64, prefer: String) async throws -> DictEntry? {
        try await onIOQueue { try self.withDatabase(path: modulePath) { try $0.topicEntry(rowid: rowid, prefer: prefer) } }
    }

    // MARK: - Section titles of combined modules

    /// Learn the module's section titles if they are not known yet (in the background, on a
    /// connection of its own) and hand them to the open module, so what is read from now on
    /// is cut at them. True when the module has titles at all: whoever drew an entry of it
    /// before they were known (`titlesWereKnown == false`) reads that entry again.
    func learnSectionTitlesIfNeeded(modulePath: String, kind: ModuleKind) async -> Bool {
        guard let learned = await SectionTitleStore.shared.learnIfNeeded(path: modulePath, kind: kind) else { return false }
        dbLock.withLock {
            openDBs[modulePath]?.sectionRules = learned.rules
        }
        return !learned.rules.isEmpty
    }

    // MARK: - «ES» line (Strong renderings)

    /// Answers already read: "path|signature|code" → the renderings, or `.some(nil)` for an
    /// entry without a list. A failed read is never remembered.
    private var renderingsCache: [String: StrongRenderings.Gloss?] = [:]
    private let renderingsLock = NSLock()
    private static let renderingsCacheLimit = 4096

    func clearStrongRenderingsCache() {
        renderingsLock.lock()
        renderingsCache.removeAll(keepingCapacity: false)
        renderingsLock.unlock()
    }

    /// `code`'s Reina-Valera renderings from the first of `sources` (at most 4, best first:
    /// see `StrongRenderings.sources`) that lists them. A source that cannot be read is
    /// skipped; when none could be read at all this throws, so the caller asks again later
    /// instead of showing «no list».
    func strongRenderingsAsync(code: String, sources: [ModuleInfo]) async throws -> StrongRenderings.Gloss? {
        guard let code = StrongRenderings.code(code) else { return nil }
        let list = Array(sources.prefix(StrongRenderings.maxSources))
        guard !list.isEmpty else { return nil }
        return try await onIOQueue { try self.strongRenderings(code: code, in: list) }
    }

    /// The same, on the queue it is called from.
    private func strongRenderings(code: String, in list: [ModuleInfo]) throws -> StrongRenderings.Gloss? {
        var lastError: Error?
        var readAny = false
        for module in list {
            let key = "\(module.path)|\(ModuleFileSignature.of(module.path))|\(code)"
            renderingsLock.lock()
            let cached = renderingsCache[key]
            renderingsLock.unlock()
            if let cached {
                if let gloss = cached { return gloss }
                readAny = true
                continue
            }
            do {
                let entry = try withDatabase(path: module.path) { try $0.strongRenderings(code: code) }
                let gloss = entry.map {
                    StrongRenderings.Gloss(
                        code: code,
                        spanish: $0.spanish,
                        translit: $0.translit,
                        original: $0.original,
                        source: module.abbreviation.trimmingCharacters(in: .whitespaces).isEmpty ? module.title : module.abbreviation,
                        module: module.filename
                    )
                }
                renderingsLock.lock()
                if renderingsCache.count >= Self.renderingsCacheLimit {
                    renderingsCache.removeAll(keepingCapacity: true)
                }
                renderingsCache[key] = .some(gloss)
                renderingsLock.unlock()
                if let gloss { return gloss }
                readAny = true
            } catch {
                lastError = error // missing or busy now: not remembered
            }
        }
        if let lastError, !readAny { throw lastError }
        return nil
    }

    func lookupLexicon(modulePath: String, strong: String) throws -> DictEntry? {
        try withDatabase(path: modulePath) { try $0.lexiconLookup(strong: strong) }
    }

    func lookupLexiconAsync(modulePath: String, strong: String) async throws -> DictEntry? {
        try await onIOQueue { try self.lookupLexicon(modulePath: modulePath, strong: strong) }
    }

    /// The lexicon that has the numbers of Hebrew's prefixes (`HebrewParticle`), if one does. Found
    /// once, the way the badges are: asked for each «y», one lexicon after another, they pushed the
    /// Bible and its interlinear out of the few modules kept open.
    @MainActor
    func particleLexicon() async -> String? {
        if let known = knownParticleLexicon, known.catalog == catalogGeneration { return known.path }
        let catalog = catalogGeneration, paths = modules(of: .lexicon).map(\.path)
        let probed = await probeAvailabilityAsync(kind: .lexicon, paths: paths, book: 0, chapter: 0, verse: 0, query: "H9003")
        guard !Task.isCancelled else { return nil }
        let path = paths.first { probed.found[$0] == true }
        if path != nil || !probed.unsure { knownParticleLexicon = (catalog, path) }
        return path
    }

    /// What a badge probe found. `unsure`: some module could not be read for a reason that
    /// may pass (`ModuleDatabase.errorMayPass`); its `false` is a guess, not worth keeping.
    struct ProbeResult: Sendable {
        var found: [String: Bool] = [:]
        var unsure = false
    }

    /// Whether each module has something for this place (commentaries) or query (dictionaries,
    /// lexicons), for the dropdown badges. A dictionary is asked for all that its pane asks one for: the `search`,
    /// the `number`, the articles of the `concepts` and what the interlinear has `there`. Each module is opened on its own connection and
    /// closed again (see `probeQueue`). Stops before the next module once `isCancelled`, with
    /// the modules probed so far. Static: it runs on `probeQueue`, outside `dbLock`, and must
    /// not touch the store.
    static func probeAvailability(
        kind: ModuleKind,
        paths: [String],
        book: Int,
        chapter: Int,
        verse: Int,
        query: String,
        search: DictionarySearch? = nil,
        number: String? = nil,
        concepts: [StrongBridge.Candidate] = [],
        there: DictionarySearch.There? = nil,
        isCancelled: () -> Bool = { false }
    ) -> ProbeResult {
        var result = ProbeResult()
        let search = search ?? DictionarySearch(kind == .dictionary ? query : "")
        for path in paths {
            if isCancelled() { break }
            guard FileManager.default.fileExists(atPath: path) else {
                result.found[path] = false
                continue
            }
            autoreleasepool {
                do {
                    let db = try ModuleDatabase(path: path)
                    result.found[path] = try {
                        switch kind {
                        case .commentary:
                            return try db.hasCommentaryHit(book: book, chapter: chapter, verse: verse)
                        case .dictionary:
                            return try db.hasDictionaryHit(search) || number.map { try db.hasDictionaryEntry(strong: $0) } ?? false
                                || db.hasStrongBridgeEntry(candidates: concepts) || there.map(db.hasDictionaryHit) ?? false
                        case .lexicon:
                            return query.isEmpty ? false : (try db.hasLexiconHit(query: query))
                        case .bible, .reference:
                            return false
                        }
                    }()
                } catch {
                    result.found[path] = false
                    if ModuleDatabase.errorMayPass(error) { result.unsure = true }
                }
            }
        }
        return result
    }

    /// `probeAvailability` on `probeQueue`. When the task that asked is cancelled the probe
    /// stops before the next module and this returns the part probed so far: check
    /// `Task.isCancelled` before keeping the answer.
    func probeAvailabilityAsync(
        kind: ModuleKind,
        paths: [String],
        book: Int,
        chapter: Int,
        verse: Int,
        query: String,
        search: DictionarySearch? = nil,
        number: String? = nil,
        concepts: [StrongBridge.Candidate] = [],
        there: DictionarySearch.There? = nil
    ) async -> ProbeResult {
        let stop = ProbeStop()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                probeQueue.async {
                    continuation.resume(returning: Self.probeAvailability(
                        kind: kind, paths: paths,
                        book: book, chapter: chapter, verse: verse, query: query, search: search, number: number, concepts: concepts, there: there,
                        isCancelled: { stop.isSet }
                    ))
                }
            }
        } onCancel: {
            stop.set()
        }
    }

    // MARK: - Private

    private static let unfinishedImport = ".importando"

    /// The module of that name stays until the new one is whole: a copy that fails or is cut off
    /// changes nothing, here or in the beta.
    static func copyFileCoordinated(from src: URL, to dest: URL) throws {
        var coordError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: src, options: [], writingItemAt: dest, options: .forReplacing, error: &coordError) { readURL, writeURL in
            do {
                let fm = FileManager.default
                let new = writeURL.deletingLastPathComponent().appendingPathComponent(unfinishedImport)
                try? fm.removeItem(at: new)
                try fm.copyItem(at: readURL, to: new)
                guard rename(new.path, writeURL.path) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            } catch {
                copyError = error
            }
        }
        if let coordError { throw coordError }
        if let copyError { throw copyError }
    }

    private func touch(_ path: String) {
        openOrder.removeAll { $0 == path }
        openOrder.append(path)
    }

    private func close(path: String) {
        dbLock.lock()
        openDBs.removeValue(forKey: path)
        openOrder.removeAll { $0 == path }
        interlinearTokenCache = interlinearTokenCache.filter { !$0.key.hasPrefix(path + "|") }
        dbLock.unlock()
        chapterCache.remove(path: path)
    }

    private func loadMetaCache() { metaCache = Self.readMetaCache(cacheURL) }

    private static func readMetaCache(_ url: URL) -> [String: CachedMeta] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: CachedMeta].self, from: data) else {
            return [:]
        }
        // Drop entries written by an older schema so their missing fields get measured.
        return decoded.filter { $0.value.schemaVersion == CachedMeta.currentSchemaVersion }
    }

    private func saveMetaCache() {
        guard let data = try? JSONEncoder().encode(metaCache) else { return }
        try? data.write(to: cacheURL, options: .atomic)
    }

    private func rebuildCache(from list: [ModuleInfo], dir: URL) {
        var next: [String: CachedMeta] = [:]
        let fm = FileManager.default
        for info in list {
            let key = info.filename.lowercased()
            let path = dir.appendingPathComponent(info.filename).path
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  let size = attrs[.size] as? UInt64,
                  let mdate = attrs[.modificationDate] as? Date else { continue }
            next[key] = CachedMeta(
                schemaVersion: CachedMeta.currentSchemaVersion,
                size: size,
                mtime: mdate.timeIntervalSince1970,
                info: info
            )
        }
        metaCache = next
        saveMetaCache()
    }

    private static func sorted(_ list: [ModuleInfo]) -> [ModuleInfo] {
        list.sorted {
            if $0.kind != $1.kind { return $0.kind.rawValue < $1.kind.rawValue }
            return $0.abbreviation.localizedCaseInsensitiveCompare($1.abbreviation) == .orderedAscending
        }
    }

    /// Catalog a folder from scratch, ignoring the meta cache (tests).
    static func scanFresh(_ dir: URL) -> [ModuleInfo] {
        scanDirectory(dir, cache: [:], lightweight: true)
    }

    /// Catalog scan. `lightweight` skips heavy sample reads for huge files.
    private static func scanDirectory(_ dir: URL, cache: [String: CachedMeta], lightweight: Bool) -> [ModuleInfo] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        var result: [ModuleInfo] = []
        result.reserveCapacity(names.count)

        for name in names {
            autoreleasepool {
                let ext = (name as NSString).pathExtension
                guard let kind = ModuleKind.from(fileExtension: ext) else { return }
                let path = dir.appendingPathComponent(name).path
                let key = name.lowercased()

                let attrs = try? fm.attributesOfItem(atPath: path)
                let size = (attrs?[.size] as? UInt64) ?? 0
                let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0

                if let cached = cache[key],
                   cached.size == size,
                   abs(cached.mtime - mtime) < 1 {
                    let info = ModuleInfo(
                        path: path,
                        filename: cached.info.filename,
                        title: cached.info.title,
                        abbreviation: cached.info.abbreviation,
                        kind: cached.info.kind,
                        encrypted: cached.info.encrypted,
                        hasStrongs: cached.info.hasStrongs,
                        version: cached.info.version,
                        health: cached.info.health
                    )
                    result.append(info)
                    return
                }

                var title = name
                var abbr = (name as NSString).deletingPathExtension
                var version = 0
                var hasStrongs = kind == .lexicon
                // Judged by content alone: a legacy extension (.bblx, .cmtx, .dctx, .lexx) is
                // plain text more often than not (70 of the 72 .bblx Bibles of the library).
                var encrypted = false
                var health: ModuleHealth?

                // Huge files: only open Details; skip sample to avoid jetsam
                let skipSample = lightweight && size > 40_000_000 // ~40 MB

                do {
                    let db = try ModuleDatabase(path: path)
                    let details = try db.readDetails()
                    if !details.title.isEmpty { title = details.title }
                    if !details.abbreviation.isEmpty { abbr = details.abbreviation }
                    version = details.version
                    hasStrongs = hasStrongs || details.strongs
                    // Ciphertext is judged on the bytes (at most 3 cell prefixes), whatever
                    // the file size: the text sample below cannot tell it from UTF-16 text.
                    if !encrypted {
                        encrypted = (try? db.sampleCiphertext(kind: kind)) ?? false
                    }
                    if !encrypted && !skipSample {
                        let sample = try db.sampleText(kind: kind)
                        encrypted = ESwordText.looksEncrypted(sample)
                        if kind == .bible, !hasStrongs {
                            hasStrongs = sample.range(
                                of: #"[HG]\d{1,5}"#,
                                options: .regularExpression
                            ) != nil
                        }
                        // Encoding health. Never let a scoring failure hide the module.
                        if !encrypted {
                            health = try? db.readHealth(kind: kind)
                        }
                    } else if kind == .bible {
                        // Prefer Strong for known interlinear names without sampling
                        let hay = (title + abbr + name).lowercased()
                        if hay.contains("strong") || hay.contains("interlineal") || hay.contains("irv") {
                            hasStrongs = true
                        }
                    }
                    // db deallocated here — connection closed
                } catch {
                    encrypted = true
                }

                result.append(ModuleInfo(
                    path: path,
                    filename: name,
                    title: title,
                    abbreviation: abbr,
                    kind: kind,
                    encrypted: encrypted,
                    hasStrongs: hasStrongs,
                    version: version,
                    health: health
                ))
            }
        }
        return result
    }
}

/// Set from the task that asked for a badge probe when it is cancelled (a new tap), read
/// by the probe between modules.
private final class ProbeStop: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    func set() {
        lock.lock()
        stopped = true
        lock.unlock()
    }
}
