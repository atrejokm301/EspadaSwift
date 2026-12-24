import Foundation
import GRDB

/// Reverse lookup for Strong's numbers: **code → every verse that uses it**.
///
/// e-Sword modules only store the forward direction — open a verse, read its `<num>` tags.
/// Answering "where else does H3068 appear?" means reading all 31 101 verses of the
/// interlinear and parsing each one, measured at **1 865 ms**. That is far too slow to
/// put behind a tap, which is why the app has never offered a concordance.
///
/// Precomputing the same information into an indexed table makes the question a single
/// keyed lookup. Building it is one pass over the Bible table (measured 1 695 ms, done
/// once in the background) producing ~370 000 rows.
///
/// The forward direction is deliberately **not** served from here: a word tap already
/// resolves in ~4 ms through `StrongResolve`, and duplicating that path would add a
/// second source of truth for no user-visible gain.
final class StrongIndex: @unchecked Sendable {

    /// Bump to force a rebuild when the schema or the extraction rule changes.
    /// 2: numbers printed for another one are filed under the one meant (`StrongSlips`). 3: the Aramaic ones too,
    /// and a word of the original has the number it has most often (`OriginalForms`).
    private static let schemaVersion = 3

    private let dbQueue: DatabaseQueue
    private let url: URL

    init(url: URL) throws {
        self.url = url
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var config = Configuration()
        config.busyMode = .timeout(5)
        config.prepareDatabase { db in
            // Index writes are large and fully rebuildable — durability is not worth the
            // cost here, and WAL keeps reads available while a rebuild runs.
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "PRAGMA synchronous = OFF")
            try db.execute(sql: "PRAGMA temp_store = MEMORY")
        }
        self.dbQueue = try DatabaseQueue(path: url.path, configuration: config)
        try createSchema()
    }

    /// Default location alongside the module catalog cache.
    static func defaultURL() -> URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("EspadaSwift", isDirectory: true)
            .appendingPathComponent("strong-index.sqlite")
    }

    private func createSchema() throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS Occurrence (
                    strong  TEXT NOT NULL,
                    book    INTEGER NOT NULL,
                    chapter INTEGER NOT NULL,
                    verse   INTEGER NOT NULL,
                    PRIMARY KEY (strong, book, chapter, verse)
                ) WITHOUT ROWID
                """)
            // Serves "which codes are in this verse?" without a second table.
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS OccurrenceByVerse
                ON Occurrence (book, chapter, verse)
                """)
            // Original-script word → Strong's code, so Hebrew and Greek printed inside a
            // lexicon article can be tapped the way verse references already are.
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS Word (
                    form   TEXT NOT NULL,
                    strong TEXT NOT NULL,
                    count  INTEGER NOT NULL,
                    PRIMARY KEY (form, strong)
                ) WITHOUT ROWID
                """)
            try db.execute(sql: "CREATE TABLE IF NOT EXISTS Meta (key TEXT PRIMARY KEY, value TEXT)")
        }
    }

    // MARK: - Words of the original

    /// The number of a Hebrew or Greek word: the one it has most often as it is written, or by its letters
    /// (`OriginalForms`). nil when it is not known.
    ///
    /// Before that one comes, if the word can have it, the number `printed` with it, and then that of the
    /// `entry` it stands in: «רָעָה» is most often «mal», H7451, and in the entry of H7462 «apacentar».
    func strong(forForm raw: String, printed: String? = nil, entry: String? = nil) -> String? {
        try? dbQueue.read { db in
            let find = try db.cachedStatement(sql: """
                SELECT strong FROM Word WHERE form = ? ORDER BY count DESC, CAST(substr(strong, 2) AS INTEGER)
                """)
            var known: [String] = []
            for key in OriginalForms.keys(of: raw) where known.isEmpty || printed != nil {
                // (Known only with something written on to it, a word says less than the number beside it.)
                if let printed, known.isEmpty, OriginalForms.isJoined(key) { return printed }
                let codes = try String.fetchAll(find, arguments: [key])
                if let printed, codes.contains(printed) { return printed }
                if known.isEmpty { known = codes }
            }
            if let entry, known.contains(entry) { return entry }
            return known.first ?? printed
        }
    }

    var formCount: Int {
        (try? dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(DISTINCT form) FROM Word")
        }) ?? 0 ?? 0
    }

    // MARK: - Freshness

    /// Identity of the module an index was built from, so a switched or edited
    /// interlinear triggers a rebuild instead of serving stale verses.
    struct Source: Equatable, Sendable {
        let path: String
        let size: UInt64
        let modified: TimeInterval

        init(path: String) {
            self.path = path
            let attrs = try? FileManager.default.attributesOfItem(atPath: path)
            self.size = (attrs?[.size] as? UInt64) ?? 0
            self.modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        }

        var fingerprint: String {
            "\(Self.schemaTag)|\((path as NSString).lastPathComponent)|\(size)|\(Int(modified))"
        }

        private static var schemaTag: String { "v\(StrongIndex.schemaVersion)" }
    }

    /// True when the index already matches this module, has content, and the words over the entries of these
    /// lexicons: one that came later has some of its own. (One that is gone takes none away.)
    func isCurrent(for source: Source, lexicons: [String] = []) -> Bool {
        (try? dbQueue.read { db -> Bool in
            func stored(_ key: String) throws -> String? {
                try String.fetchOne(db, sql: "SELECT value FROM Meta WHERE key = ?", arguments: [key])
            }
            guard try stored("source") == source.fingerprint else { return false }
            let read = Set((try stored("lexicons") ?? "").components(separatedBy: "\n"))
            guard read.isSuperset(of: lexicons.map(Self.nameAndSize)) else { return false }
            return try Int.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM Occurrence)") == 1
        }) ?? false
    }

    private static func nameAndSize(_ path: String) -> String {
        "\((path as NSString).lastPathComponent)|\(Source(path: path).size)"
    }

    var occurrenceCount: Int {
        (try? dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM Occurrence")
        }) ?? 0 ?? 0
    }

    // MARK: - Build

    /// A word weighs ten for each place in the text, and one for each verse of a number that has it over its
    /// entry: that decides where the text has it seldom. (A thousand at the most: the lexicons have «אֵל» over
    /// «a, hacia» too, which is in 4,100 verses and never written so. It is «Dios».)
    private static let addWord = """
        INSERT INTO Word (form, strong, count) VALUES (?, ?, ?)
        ON CONFLICT (form, strong) DO UPDATE SET count = count + excluded.count
        """

    /// Headwords from a Strong-keyed lexicon: `H3820 → לֵב`.
    ///
    /// The interlinear supplies inflected forms, but only for words the translators
    /// actually used; a lexicon supplies the citation form of every entry, including
    /// words the reader will meet in prose but not in the text.
    ///
    /// Only the first script run of each article is read — the lemma is always first, and
    /// parsing 14 000 full articles would cost far more than the whole rest of the build.
    @discardableResult
    func indexLexiconHeadwords(paths: [String], progress: ((Double) -> Void)? = nil) throws -> Int {
        var headwords: [String: [String]] = [:]
        for (i, path) in paths.enumerated() where FileManager.default.fileExists(atPath: path) {
            progress?(Double(i) / Double(paths.count))
            var config = Configuration()
            config.readonly = true
            guard let reader = try? DatabaseQueue(path: path, configuration: config) else { continue }

            for table in ["Lexicon", "Dictionary"] {
                let rows = try? reader.read { r -> [Row] in
                    try Row.fetchAll(
                        r,
                        sql: "SELECT Topic, substr(Definition, 1, 400) AS head FROM \"\(table)\""
                    )
                }
                guard let rows, !rows.isEmpty else { continue }

                for row in rows {
                    guard let topic = row["Topic"] as String?,
                          let code = StrongResolve.normalizeStrong(topic),
                          let head = row["head"] as String?,
                          let lemma = Self.firstScriptRun(in: ESwordText.decodeAllHTMLEntities(ModuleTextRepair.restoreHolams(in: head))),
                          // (One files the Greek of the Septuagint under the Hebrew numbers.)
                          HebrewText.isHebrew(lemma) == code.hasPrefix("H") else { continue }
                    headwords[code, default: []].append(lemma)
                }
                break
            }
        }
        guard !headwords.isEmpty else { return 0 }

        return try dbQueue.write { db in
            let verses = try Dictionary(uniqueKeysWithValues: Row.fetchAll(db, sql: "SELECT strong, COUNT(*) FROM Occurrence GROUP BY strong").map { ($0[0] as String, $0[1] as Int) })
            let add = try db.makeStatement(sql: Self.addWord)
            var added = 0
            for (code, lemmas) in headwords {
                // Some begin an entry with another word: what less than half as many have as the most is not one.
                let same = Dictionary(grouping: lemmas, by: OriginalForms.letters).values
                let most = same.map(\.count).max() ?? 0
                let keys = same.filter { 2 * $0.count >= most }.joined().flatMap(OriginalForms.ownKeys).reduce(into: [:]) { $0[$1, default: 0] += 1 }
                let mostWritten = keys.filter { OriginalForms.hasVowels($0.key) }.values.max() ?? 0
                for (key, count) in keys {
                    // With other vowels than most, it only says what the word is if nothing else does.
                    let isOdd = 2 * count < mostWritten && OriginalForms.hasVowels(key)
                    try add.execute(arguments: [key, code, isOdd ? 1 : min(verses[code, default: 0], 1000) + 5])
                    added += 1
                }
            }
            return added
        }
    }

    /// First Hebrew/Greek run in a string, which in a lexicon article is the headword. (None if that is a single
    /// letter: after «ὦ», «oh», comes the word of an example.)
    static func firstScriptRun(in text: String) -> String? {
        var run = ""
        for ch in text {
            let isScript = ch.unicodeScalars.contains { s in
                let v = s.value
                return (v >= 0x0590 && v <= 0x05FF) || (v >= 0xFB1D && v <= 0xFB4F)
                    || (v >= 0x0370 && v <= 0x03FF) || (v >= 0x1F00 && v <= 0x1FFF)
            }
            if isScript {
                run.append(ch)
            } else if !run.isEmpty {
                break
            }
        }
        return run.count >= 2 ? run : nil
    }

    /// One pass over an interlinear Bible: the numbers of each verse, and the words of the original. Then the
    /// words over the entries of the lexicons, which take twice as long.
    ///
    /// Runs in a single transaction: 370 000 individual commits would take minutes,
    /// one transaction takes about as long as the scan itself.
    @discardableResult
    func rebuild(from source: Source, lexicons: [String] = [], progress: ((Double) -> Void)? = nil) throws -> Int {
        var config = Configuration()
        config.readonly = true
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA mmap_size = 268435456")
            try db.execute(sql: "PRAGMA query_only = ON")
        }
        let reader = try DatabaseQueue(path: source.path, configuration: config)

        var inserted = 0
        let versesShare = lexicons.isEmpty ? 1 : 0.3
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM Occurrence")
            try db.execute(sql: "DELETE FROM Word")
            try db.execute(sql: "DELETE FROM Meta")
            // Until version 3 it had no counts.
            try db.execute(sql: "DROP TABLE IF EXISTS Form")

            let total = try reader.read { r in
                try Int.fetchOne(r, sql: "SELECT COUNT(*) FROM Bible")
            } ?? 0
            var done = 0

            let insert = try db.makeStatement(
                sql: "INSERT OR IGNORE INTO Occurrence (strong, book, chapter, verse) VALUES (?, ?, ?, ?)"
            )
            var forms = OriginalForms()

            try reader.read { r in
                let rows = try Row.fetchCursor(
                    r, sql: "SELECT Book, Chapter, Verse, Scripture FROM Bible"
                )
                while let row = try rows.next() {
                    done += 1
                    if done % 2_000 == 0, total > 0 {
                        progress?(versesShare * Double(done) / Double(total))
                    }
                    guard let book = row["Book"] as Int?,
                          let chapter = row["Chapter"] as Int?,
                          let verse = row["Verse"] as Int?,
                          let scripture = row["Scripture"] as String?,
                          !scripture.isEmpty else { continue }

                    var cells = OriginalForms.cells(of: scripture)
                    var seen = Set<String>()
                    for i in cells.indices {
                        // (The words of a cell stand before the first of its numbers, and that one is theirs.)
                        let words = cells[i].words.map(\.script)
                        cells[i].codes = cells[i].codes.enumerated().map { place, code in
                            StrongSlips.corrected(code, of: place == 0 ? words : [], book: book, chapter: chapter, verse: verse)
                        }
                        for code in cells[i].codes where seen.insert(code).inserted {
                            try insert.execute(arguments: [code, book, chapter, verse])
                            inserted += 1
                        }
                    }
                    forms.add(cells)
                }
            }

            let add = try db.makeStatement(sql: Self.addWord)
            forms.finish()
            try forms.forEach { key, code, weight in try add.execute(arguments: [key, code, weight]) }
        }

        // Whole only now: left here, or without the words of the lexicons, it is made anew at the next launch.
        if (try? indexLexiconHeadwords(paths: lexicons, progress: { progress?(versesShare + (1 - versesShare) * $0) })) != nil {
            try dbQueue.write { db in
                try db.execute(
                    sql: "INSERT OR REPLACE INTO Meta (key, value) VALUES ('source', ?), ('lexicons', ?)",
                    arguments: [source.fingerprint, lexicons.map(Self.nameAndSize).joined(separator: "\n")]
                )
            }
        }
        progress?(1)
        return inserted
    }

    // MARK: - Queries

    /// One place a Strong's code is used.
    struct Occurrence: Hashable, Sendable {
        let book: Int
        let chapter: Int
        let verse: Int

        var label: String { BibleBooks.reference(book: book, chapter: chapter, verse: verse) }
    }

    /// Every verse using this code, in canonical order. `limit` caps very common words —
    /// H3068 alone appears in over 5 000 verses.
    func occurrences(of strong: String, limit: Int = 500) -> [Occurrence] {
        guard let code = StrongResolve.normalizeStrong(strong) else { return [] }
        return (try? dbQueue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                SELECT book, chapter, verse FROM Occurrence
                WHERE strong = ?
                ORDER BY book, chapter, verse
                LIMIT ?
                """,
                arguments: [code, limit]
            ).compactMap { row -> Occurrence? in
                guard let b = row["book"] as Int?,
                      let c = row["chapter"] as Int?,
                      let v = row["verse"] as Int? else { return nil }
                return Occurrence(book: b, chapter: c, verse: v)
            }
        }) ?? []
    }

    /// Total verses using this code, without materialising them.
    func occurrenceCount(of strong: String) -> Int {
        guard let code = StrongResolve.normalizeStrong(strong) else { return 0 }
        return (try? dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM Occurrence WHERE strong = ?", arguments: [code])
        }) ?? 0 ?? 0
    }

    /// Which codes appear in one verse — the cheap way to badge a verse without parsing it.
    func codes(inBook book: Int, chapter: Int, verse: Int) -> [String] {
        (try? dbQueue.read { db in
            try String.fetchAll(
                db,
                sql: """
                SELECT strong FROM Occurrence
                WHERE book = ? AND chapter = ? AND verse = ?
                ORDER BY strong
                """,
                arguments: [book, chapter, verse]
            )
        }) ?? []
    }
}
