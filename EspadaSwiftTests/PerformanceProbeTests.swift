import GRDB
import SwiftUI
import XCTest
@testable import Espada

/// Where the time goes on the reader's everyday actions, with Kevin's own modules (copies in
/// ESPADA_PROBE_DIR, passed as TEST_RUNNER_ESPADA_PROBE_DIR; never in the repository).
/// Skipped without them. Prints `PERF …` lines: main-thread CPU per action and the wall
/// time until the study panes settle.
///
/// With TEST_RUNNER_ESPADA_PERF_HANDSHAKE=1 each phase first writes `perf-ready-<phase>`
/// (the process id) into ESPADA_PROBE_DIR and waits for `perf-go-<phase>`, so a sampler on
/// the Mac can record just that phase; the phase then runs for `phaseSeconds`.
@MainActor
final class PerformanceProbeTests: XCTestCase {

    private static let innerDisplayOpen = CGSize(width: 951, height: 669)
    private static let tabRail: CGFloat = 84
    private static let phaseSeconds: TimeInterval = 8

    private var dir: String { ProcessInfo.processInfo.environment["ESPADA_PROBE_DIR"] ?? "" }

    func test_probe_perf_everydayActions() throws {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        func find(_ suffix: String, _ containing: String = "") -> String? {
            files.first { $0.hasSuffix(suffix) && (containing.isEmpty || $0.localizedCaseInsensitiveContains(containing)) }
                .map { dir + "/" + $0 }
        }
        guard let bible = find(".bblx"), let commentary = find(".cmti", "clarke"),
              let dictionary = find(".dcti"), let lexicon = find(".lexi") else {
            throw XCTSkip("Kevin's modules are not in ESPADA_PROBE_DIR")
        }
        let defaults = UserDefaults.standard
        let saved = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("espada.") || $0.key == BookLayoutPolicy.enabledKey }
        defer {
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("espada.") || key == BookLayoutPolicy.enabledKey {
                if let value = saved[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        let themes = ThemeManager()
        themes.theme = .pastelRose
        themes.bodyFontSize = 24
        themes.readingFontFamily = .inter

        for book in [true, false] {
            defaults.set(book, forKey: BookLayoutPolicy.enabledKey)
            let mode = book ? "book" : "list"
            let store = ModuleStore()
            let session = StudySession()
            session.store = store
            session.activeBiblePath = bible
            session.activeCommentaryPath = commentary
            session.activeDictionaryPath = dictionary
            session.activeLexiconPath = lexicon
            session.companionSpanishBiblePath = find(".bbli", "1960")
            session.activeInterlinearPath = find(".bbli", "ShemTov")
            session.book = 40
            session.chapter = 23
            session.verse = 1
            session.selectedWord = "alabe"
            session.strongCode = "H1984"
            let root = BibleView()
                .environment(\.espadaWideWindow, true)
                .environment(store)
                .environment(session)
                .environment(themes)
                .environment(ChromeScrollController())
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
                throw XCTSkip("no window scene in the test host")
            }
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
            window.rootViewController = UIHostingController(rootView: root)
            window.isHidden = false
            defer { close(window) }

            // Opening: from the window to the chapter shown and the panes settled.
            var cpu = Self.mainThreadCPU()
            var start = Date()
            spin(seconds: 15) { !session.chapterVerses.isEmpty && !session.isLoadingChapter }
            spin(seconds: 10) { !Self.busy(session) }
            let opened = Date().timeIntervalSince(start)
            spin(seconds: 1.5)
            print("PERF \(mode) open: \(Self.ms(Self.mainThreadCPU() - cpu)) cpu, panes settled at \(Self.ms(opened))")
            spin(seconds: 2)

            // Verse taps in study mode.
            var taps: [Action] = []
            if wants("verse") { try phase("verse-\(mode)") { deadline in
                var verses = [3, 5, 2, 6, 4, 7, 9, 8].makeIterator()
                while Date() < deadline || taps.count < 6 {
                    guard let verse = verses.next() else { verses = [3, 5, 2, 6, 4, 7, 9, 8].makeIterator(); continue }
                    taps.append(measure(session) { session.selectVerse(verse) })
                }
            }
            print("PERF \(mode) verse tap: \(Action.summary(taps))") }

            // What Kevin does: a verse, then one of its words straight away, timed until the
            // word's lexicon entry is in.
            if wants("verseword") {
                var lookups: [Double] = []
                var firsts: [Double] = []
                try phase("verseword-\(mode)") { deadline in
                    var verses = [3, 5, 2, 6, 4, 7, 9, 8].makeIterator()
                    while Date() < deadline || lookups.count < 6 {
                        guard let verse = verses.next() else { verses = [3, 5, 2, 6, 4, 7, 9, 8].makeIterator(); continue }
                        session.selectVerse(verse)
                        spin(seconds: 0.15)
                        let words = session.selectedVerseTokens.verseBody.filter(\.isTappableWord)
                        guard words.count > 2 else { continue }
                        let cpu = Self.mainThreadCPU()
                        let start = Date()
                        session.tapWord(words[2], verseNumber: verse)
                        RunLoop.main.run(until: Date())
                        firsts.append(Self.mainThreadCPU() - cpu)
                        spin(seconds: 10) { !session.isLoadingLexicon }
                        lookups.append(Date().timeIntervalSince(start))
                        spin(seconds: 10) { !Self.busy(session) }
                        spin(seconds: 0.3)
                    }
                }
                let sorted = lookups.sorted()
                print("PERF \(mode) verse then word: \(lookups.count)× — word's first update \(Self.ms(firsts.sorted()[firsts.count / 2])), lexicon in at \(Self.ms(sorted[sorted.count / 2])) (max \(Self.ms(sorted.last ?? 0)))")
            }

            // Word taps in the selected verse.
            var words: [Action] = []
            if wants("word") { try phase("word-\(mode)") { deadline in
                session.selectVerse(5)
                spin(seconds: 2) { !Self.busy(session) }
                spin(seconds: 0.5)
                let tokens = session.selectedVerseTokens.verseBody.filter(\.isTappableWord)
                guard !tokens.isEmpty else { return }
                var index = 0
                while Date() < deadline || words.count < 6 {
                    let token = tokens[index % tokens.count]
                    index += 1
                    words.append(measure(session) { session.tapWord(token, verseNumber: 5) })
                }
            }
            print("PERF \(mode) word tap: \(Action.summary(words))") }

            // Chapter turns, forward through Mateo.
            var turns: [Action] = []
            if wants("chapter") { try phase("chapter-\(mode)") { deadline in
                while Date() < deadline || turns.count < 4 {
                    if session.chapter >= 28 { session.goTo(book: 40, chapter: 5); spin(seconds: 2) { !session.isLoadingChapter }; spin(seconds: 1) }
                    turns.append(measure(session, settle: 0.9) { session.nextChapter() })
                }
            }
            print("PERF \(mode) chapter turn: \(Action.summary(turns))") }
        }
    }

    /// With his whole library, as on his phone (633 modules: 300 Bibles, 76 commentaries,
    /// 129 dictionaries, 40 lexicons…). ESPADA_FULL_LIBRARY_DIR (passed as
    /// TEST_RUNNER_ESPADA_FULL_LIBRARY_DIR) holds `Modules/`, `module-meta-cache.json` and
    /// `strong-index.sqlite*`, copies of his Application Support/EspadaSwift. They are cloned
    /// into this app's library once (APFS: no extra space); use a simulator of its own.
    func test_probe_perf_fullLibrary() throws {
        let library = ProcessInfo.processInfo.environment["ESPADA_FULL_LIBRARY_DIR"] ?? ""
        let fm = FileManager.default
        guard !library.isEmpty, fm.fileExists(atPath: library + "/Modules") else {
            throw XCTSkip("no copy of his library in ESPADA_FULL_LIBRARY_DIR")
        }
        let modulesDir = ModuleStore().modulesDirectory
        let support = modulesDir.deletingLastPathComponent()
        let present = Set((try? fm.contentsOfDirectory(atPath: modulesDir.path)) ?? [])
        for name in try fm.contentsOfDirectory(atPath: library + "/Modules") where !present.contains(name) {
            try fm.copyItem(atPath: library + "/Modules/" + name, toPath: modulesDir.appendingPathComponent(name).path)
        }
        for name in ["module-meta-cache.json", "strong-index.sqlite", "strong-index.sqlite-wal", "strong-index.sqlite-shm"]
        where !fm.fileExists(atPath: support.appendingPathComponent(name).path) && fm.fileExists(atPath: library + "/" + name) {
            try fm.copyItem(atPath: library + "/" + name, toPath: support.appendingPathComponent(name).path)
        }

        let defaults = UserDefaults.standard
        let saved = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("espada.") || $0.key == BookLayoutPolicy.enabledKey }
        defer {
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("espada.") || key == BookLayoutPolicy.enabledKey {
                if let value = saved[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        let store = ModuleStore()
        var scanned = false
        let scanStart = Date()
        Task { await store.rescan(); scanned = true }
        spin(seconds: 120) { scanned }
        print("PERF full library: \(store.modules.count) modules catalogued in \(Self.ms(Date().timeIntervalSince(scanStart))); "
            + "bibles \(store.modules(of: .bible).count), commentaries \(store.modules(of: .commentary).count), "
            + "dictionaries \(store.modules(of: .dictionary).count), lexicons \(store.modules(of: .lexicon).count)")
        // Whether the badge probe is sure of every module in his library: a module that always
        // fails to open (`ModuleDatabase.errorMayPass`) would keep its kind's map from being
        // remembered, and every tap would probe that kind again.
        if wants("unsure") {
            for (kind, query) in [(ModuleKind.commentary, ""), (.dictionary, "obras"), (.lexicon, "G2041")] {
                let paths = store.modules(of: kind).map(\.path)
                let started = Date()
                let all = ModuleStore.probeAvailability(kind: kind, paths: paths, book: 40, chapter: 23, verse: 5, query: query)
                let took = Date().timeIntervalSince(started)
                let doubtful = all.unsure
                    ? paths.filter { ModuleStore.probeAvailability(kind: kind, paths: [$0], book: 40, chapter: 23, verse: 5, query: query).unsure }
                        .map { ($0 as NSString).lastPathComponent }
                    : []
                print("PERF badges \(kind): \(paths.count) modules, \(all.found.values.filter { $0 }.count) with something, "
                    + "probed in \(Self.ms(took)); unsure \(all.unsure) \(doubtful)")
                XCTAssertFalse(all.unsure, "\(kind): \(doubtful)")
            }
        }
        func path(_ file: String) -> String? { store.modules.first { $0.filename == file }?.path }
        guard let bible = path("RV60a.bblx") else { throw XCTSkip("RV60a is not in the library copy") }
        // As the app does at launch: the index ranks a word's codes, content word first
        // («obras», G3588 G2041, opens ἔργον, not the article).
        store.ensureStrongIndex(interlinearPath: StrongResolve.rankedInterlinearModules(store.modules(of: .bible)).first?.path)
        spin(seconds: 120) {
            switch store.strongIndexState {
            case .ready, .unavailable: return true
            default: return false
            }
        }
        print("PERF full library: Strong index \(store.strongIndexState)")
        // Section titles learned for the modules in use, as on the phone after their first read.
        var titled: [String] = []
        for (file, kind) in [("01Multiléxico.lexi", ModuleKind.lexicon), ("clarke.cmti", .commentary),
                             ("08_ Nuevo Diccionario Biblico Certeza.dcti", .dictionary)] {
            guard let modulePath = path(file) else { continue }
            var done = false
            Task { titled.append("\(file): \(await store.learnSectionTitlesIfNeeded(modulePath: modulePath, kind: kind))"); done = true }
            spin(seconds: 120) { done }
        }
        print("PERF full library: section titles " + titled.joined(separator: ", "))

        let themes = ThemeManager()
        themes.theme = .pastelRose
        themes.bodyFontSize = 24
        themes.readingFontFamily = .inter
        for book in [true, false] where wants(book ? "fullbook" : "fulllist") {
            defaults.set(book, forKey: BookLayoutPolicy.enabledKey)
            let mode = book ? "book" : "list"
            let session = StudySession()
            session.store = store
            session.activeBiblePath = bible
            session.activeCommentaryPath = path("clarke.cmti")
            session.activeDictionaryPath = path("08_ Nuevo Diccionario Biblico Certeza.dcti")
            session.activeLexiconPath = path("01Multiléxico.lexi")
            session.companionSpanishBiblePath = path("RV1960 Reina Valera 1960.bbli")
            session.activeInterlinearPath = path("Mateo Hebreo de ShemTov (TOLDOT IEHOSHUA) - Avdiel Ben Oved.bbli")
            session.book = 40
            session.chapter = 23
            session.verse = 1
            session.selectedWord = "alabe"
            session.strongCode = "H1984"
            let root = BibleView()
                .environment(\.espadaWideWindow, true)
                .environment(store)
                .environment(session)
                .environment(themes)
                .environment(ChromeScrollController())
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
                throw XCTSkip("no window scene in the test host")
            }
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
            window.rootViewController = UIHostingController(rootView: root)
            window.isHidden = false
            defer { close(window) }
            spin(seconds: 15) { !session.chapterVerses.isEmpty && !session.isLoadingChapter }
            spin(seconds: 20) { !Self.busy(session) && !session.isProbingAvailability }
            spin(seconds: 3)

            // A verse tap: when the panes are in, and when the badge probe after it is done.
            var panes: [Double] = []
            var probes: [Double] = []
            var firsts: [Double] = []
            for verse in [3, 5, 2, 6, 4, 7] {
                let cpu = Self.mainThreadCPU()
                let start = Date()
                session.selectVerse(verse)
                RunLoop.main.run(until: Date())
                firsts.append(Self.mainThreadCPU() - cpu)
                spin(seconds: 0.03)
                spin(seconds: 20) { !Self.busy(session) }
                panes.append(Date().timeIntervalSince(start))
                spin(seconds: 2) { session.isProbingAvailability }
                spin(seconds: 30) { !session.isProbingAvailability }
                probes.append(Date().timeIntervalSince(start))
                spin(seconds: 0.5)
            }
            func median(_ values: [Double]) -> String { Self.ms(values.sorted()[values.count / 2]) }
            print("PERF full \(mode) verse tap: first update \(median(firsts)), panes in at \(median(panes)) (max \(Self.ms(panes.max() ?? 0))), "
                + "badge probe done at \(median(probes)) (max \(Self.ms(probes.max() ?? 0)))")

            // Word after word in one verse, everything settled in between: each lookup alone.
            if wants("fullword") {
                session.selectVerse(5)
                // The predicates hold before the verse's cascade starts: let it start first.
                spin(seconds: 0.6)
                spin(seconds: 30) { !Self.busy(session) }
                spin(seconds: 2) { session.isProbingAvailability }
                spin(seconds: 30) { !session.isProbingAvailability }
                spin(seconds: 0.3)
                let lexiconDB = try session.activeLexiconPath.map { try ModuleDatabase(path: $0) }
                let twin = TaggedTwinResolver.shared.twin(for: bible, among: store.modules(of: .bible))
                print("PERF full \(mode) twin of the reading Bible: " + (twin.map { ($0 as NSString).lastPathComponent } ?? "none"))
                let words = session.selectedVerseTokens.verseBody.filter(\.isTappableWord)
                var lookups: [String] = []
                try phase("fullword-\(mode)") { deadline in
                    var index = 0
                    while Date() < deadline || lookups.count < 6 {
                        // The verse's tokens as the view holds them now (a re-cut gives new ids).
                        let current = session.selectedVerseTokens.verseBody.filter(\.isTappableWord)
                        let word = current.count == words.count ? current[index % current.count] : words[index % words.count]
                        let sameIDs = current.map(\.id) == words.map(\.id)
                        index += 1
                        let start = Date()
                        session.tapWord(word, verseNumber: 5)
                        // When each pane starts and ends, polled every 2 ms: «s» Strong code
                        // found, «c» commentary, «l» lexicon, «d» dictionary (start-end).
                        var marks: [String: Double] = [:]
                        func mark(_ key: String, _ on: Bool) {
                            if on, marks[key] == nil { marks[key] = Date().timeIntervalSince(start) }
                        }
                        let end = Date().addingTimeInterval(30)
                        while Date() < end {
                            mark("s", session.lexiconStrongForSearchBar != nil && !session.isResolvingStrongs)
                            mark("c+", session.isLoadingCommentary)
                            mark("c-", marks["c+"] != nil && !session.isLoadingCommentary)
                            mark("l-", !session.isLoadingLexicon)
                            mark("d+", session.isLoadingDictionary)
                            mark("d-", marks["d+"] != nil && !session.isLoadingDictionary)
                            if Date().timeIntervalSince(start) > 0.03, !Self.busy(session), marks["l-"] != nil { break }
                            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
                        }
                        let total = Date().timeIntervalSince(start)
                        let lexicon = marks["l-"] ?? total
                        func at(_ key: String) -> String { marks[key].map { "\(Int(($0 * 1000).rounded()))" } ?? "·" }
                        // What was looked up (codes, lengths and flags only — never text).
                        let code = session.lexiconStrongForSearchBar ?? "-"
                        let topic = session.lexiconEntry?.topic ?? "-"
                        let raw = (try? lexiconDB?.rawDefinition(strong: topic == "-" ? code : topic))?.count ?? 0
                        let flags = (session.lexiconEntry == nil ? "no entry" : "entry") + (session.lexiconError == nil ? "" : " +error")
                            + (session.strongResolveNote == nil ? "" : " +note")
                            + " hits " + session.strongHits.map(\.strong).joined(separator: "/")
                            + " linked " + word.strongCodes.joined(separator: "/") + (sameIDs ? "" : " (tokens re-cut)")
                        lookups.append("\(word.text) \(Self.ms(lexicon))/\(Self.ms(total)) [s \(at("s")) c \(at("c+"))-\(at("c-")) d \(at("d+"))-\(at("d-"))] \(code)→\(topic) \(raw / 1000)K \(flags)")
                        // The badge probe starts 280 ms after the panes: let it run out alone.
                        spin(seconds: 0.4)
                        spin(seconds: 30) { !session.isProbingAvailability }
                        spin(seconds: 0.2)
                    }
                }
                print("PERF full \(mode) word taps (lexicon in / all panes in): " + lookups.joined(separator: ", "))
                // The twin's own answer for each tapped word (codes only).
                if let twin {
                    let reading = session.selectedVerseTokens.filter(\.isTappableWord).map(\.text)
                    let raw = try store.loadVerseRaw(modulePath: twin, book: 40, chapter: 23, verse: 5) ?? ""
                    let tagged = TaggedTwin.taggedWords(raw: raw)
                    let pairs = TaggedTwin.lcsPairs(reading.map(TaggedTwin.key), tagged.map(\.key))
                    let answers = (0..<min(6, reading.count)).map { i in
                        TaggedTwin.codesForTap(readingWords: reading, wordIndex: i, twinRaw: raw)?.joined(separator: "/") ?? "nil"
                    }
                    print("PERF full \(mode) twin answers: \(answers.joined(separator: ", ")); overlap \(TaggedTwin.overlap(pairs: pairs.count, reading.count, tagged.count))")
                }
            }

            // A verse, then one of its words after a pause: when its lexicon entry is in.
            for pause in [0.15, 0.6, 1.2] where wants("fullpause") {
                var lookups: [Double] = []
                for verse in [3, 5, 2, 6] {
                    session.selectVerse(verse)
                    spin(seconds: pause)
                    let words = session.selectedVerseTokens.verseBody.filter(\.isTappableWord)
                    guard words.count > 2 else { continue }
                    let start = Date()
                    session.tapWord(words[2], verseNumber: verse)
                    spin(seconds: 0.03)
                    spin(seconds: 30) { !session.isLoadingLexicon }
                    lookups.append(Date().timeIntervalSince(start))
                    spin(seconds: 30) { !Self.busy(session) && !session.isProbingAvailability }
                    spin(seconds: 0.3)
                }
                print("PERF full \(mode) verse, \(Int(pause * 1000)) ms, word: lexicon in at \(median(lookups)) (max \(Self.ms(lookups.max() ?? 0)))")
            }
        }
    }

    /// The lexicon entry of a common word, stage by stage. Multiléxico's entries for «el»,
    /// «él», «todo», «que» run 140 KB–1 MB; each tap builds the study entry from one of them.
    /// Lengths and times only — never the entry's text.
    func test_probe_perf_lexiconEntries() throws {
        let library = ProcessInfo.processInfo.environment["ESPADA_FULL_LIBRARY_DIR"] ?? ""
        let path = library + "/Modules/01Multiléxico.lexi"
        guard !library.isEmpty, FileManager.default.fileExists(atPath: path), wants("lexentries") else {
            throw XCTSkip("no copy of his library in ESPADA_FULL_LIBRARY_DIR")
        }
        // Titles learned, as on the phone after the module's first read (kept in Caches).
        var learned: SectionTitleRules?
        var asked = false
        Task { learned = await SectionTitleStore.shared.learnIfNeeded(path: path, kind: .lexicon)?.rules; asked = true }
        spin(seconds: 120) { asked }
        let db = try ModuleDatabase(path: path)
        db.sectionRules = learned
        let rules = db.sectionRules
        print("PERF lexicon entries: section titles \(learned.map { $0.isEmpty ? "none learned" : "learned" } ?? "not learned")")
        func time(_ body: () -> Void) -> Double {
            var best = Double.infinity
            for _ in 0..<3 {
                let start = Date()
                body()
                best = min(best, Date().timeIntervalSince(start))
            }
            return best
        }
        var lines: [String] = []
        for code in ["G3588", "G846", "G3956", "G3754", "G1510", "G4314", "G1161", "G4160", "G2041", "G4253", "G2300"] {
            guard let def = try db.rawDefinition(strong: code) else { continue }
            var entry: DictEntry?
            let total = time { entry = try? db.lexiconLookup(strong: code) }
            let clipped = def.count > 120_000 ? String(def.prefix(120_000)) : def
            var plain = ""
            let toPlain = time { plain = ESwordText.moduleFieldToPlain(clipped) }
            var again = ""
            let strip2 = time { again = ESwordText.stripMorphologyNoise(plain) }
            let parse = time { _ = LexiconArticle.parse(def, rules: rules) }
            let sections = entry?.sections.count ?? -1
            lines.append("\(code) \(def.count / 1000)K: entry \(Self.ms(total)) = plain \(Self.ms(toPlain)) + strip again \(Self.ms(strip2))\(again == plain ? "" : " (changes)") + article \(Self.ms(parse)); \(sections) sections, plain \((entry?.plain.count ?? 0) / 1000)K")
        }
        print("PERF lexicon entries (best of 3):\n  " + lines.joined(separator: "\n  "))

        // One entry's plain text, over and over, for a sampler (ESPADA_LEX_LOOP=G4160).
        if let code = ProcessInfo.processInfo.environment["ESPADA_LEX_LOOP"], let def = try db.rawDefinition(strong: code) {
            let clipped = def.count > 120_000 ? String(def.prefix(120_000)) : def
            var rounds = 0
            try phase("lexloop") { deadline in
                let article = ProcessInfo.processInfo.environment["ESPADA_LEX_LOOP_STEP"] == "article"
                while Date() < deadline {
                    if article {
                        _ = LexiconArticle.parse(def, rules: rules)
                    } else {
                        _ = ESwordText.moduleFieldToPlain(clipped)
                    }
                    rounds += 1
                }
            }
            print("PERF lexicon loop \(code): \(rounds) rounds")
        }
    }

    /// The bounded language-tag search against the whole-text search it replaced, on real rows:
    /// Multiléxico entries and verses of the library's Bibles that use <grk>/<heb>. Counts only.
    func test_probe_languageTags_sameOnRealRows() throws {
        let library = ProcessInfo.processInfo.environment["ESPADA_FULL_LIBRARY_DIR"] ?? ""
        let modules = library + "/Modules"
        guard !library.isEmpty, FileManager.default.fileExists(atPath: modules), wants("langcheck") else {
            throw XCTSkip("no copy of his library in ESPADA_FULL_LIBRARY_DIR")
        }
        let whole = try XCTUnwrap(try? NSRegularExpression(pattern: #"(?is)<(?:grk|heb|lat|ara|syr|gra)(?:\s[^>]*)?>(.*?)</(?:grk|heb|lat|ara|syr|gra)>"#))
        func asBefore(_ s: String) -> String {
            whole.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " $1 ")
        }
        var rows = 0, withTags = 0, differ = 0
        func check(_ raw: String) {
            let s = raw.count > 120_000 ? String(raw.prefix(120_000)) : raw
            rows += 1
            if s.range(of: "<grk", options: .caseInsensitive) != nil || s.range(of: "<heb", options: .caseInsensitive) != nil { withTags += 1 }
            if ESwordText.unwrapLanguageTags(s) != asBefore(s) { differ += 1 }
        }
        let lexicon = try DatabaseQueue(path: modules + "/01Multiléxico.lexi", configuration: { var c = Configuration(); c.readonly = true; return c }())
        try lexicon.read { db in
            for row in try Row.fetchAll(db, sql: "SELECT Definition FROM Lexicon WHERE Topic IN (\((1...400).map { "'G\($0)'" }.joined(separator: ",")), \((1...200).map { "'H\($0)'" }.joined(separator: ",")), 'G3588','G846','G3956','G3754','G1510','G4314','G1161','G4160')") {
                check(row[0] as String? ?? "")
            }
        }
        let bibles = (try FileManager.default.contentsOfDirectory(atPath: modules)).filter { $0.hasSuffix(".bbli") }.sorted()
        var biblesWithTags = 0
        for name in bibles where biblesWithTags < 6 {
            guard let bible = try? DatabaseQueue(path: modules + "/" + name, configuration: { var c = Configuration(); c.readonly = true; return c }()) else { continue }
            let verses: [String] = (try? bible.read { db in
                try String.fetchAll(db, sql: "SELECT Scripture FROM Bible WHERE Scripture LIKE '%</grk>%' OR Scripture LIKE '%</heb>%' LIMIT 300")
            }) ?? []
            guard !verses.isEmpty else { continue }
            biblesWithTags += 1
            verses.forEach(check)
        }
        print("PERF language tags: \(rows) real rows (\(withTags) with <grk>/<heb>, from Multiléxico and \(biblesWithTags) Bibles), \(differ) differ")
        XCTAssertEqual(differ, 0)
    }

    func test_probe_perf_bookPageTurns() throws {
        guard wants("pages") else { throw XCTSkip("not asked for") }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        guard let bible = files.first(where: { $0.hasSuffix(".bblx") }).map({ dir + "/" + $0 }) else {
            throw XCTSkip("Kevin's modules are not in ESPADA_PROBE_DIR")
        }
        let defaults = UserDefaults.standard
        let saved = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("espada.") }
        defer {
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("espada.") {
                if let value = saved[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        let themes = ThemeManager()
        themes.theme = .pastelRose
        themes.bodyFontSize = 24
        themes.readingFontFamily = .inter
        let store = ModuleStore()
        let session = StudySession()
        session.store = store
        session.activeBiblePath = bible
        session.book = 40
        session.chapter = 23
        session.verse = 1
        Task { await session.reloadChapter() }
        spin(seconds: 15) { !session.chapterVerses.isEmpty && !session.isLoadingChapter }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let state = BookReaderState()
        let root = BookSpreadView(state: state, studyMode: true) { _ in }
            .safeAreaInset(edge: .leading, spacing: 0) { Color.clear.frame(width: BookToolRail.width) }
            .background(themes.theme.background)
            .environment(store)
            .environment(session)
            .environment(themes)
            .environment(ChromeScrollController())
        let controller = UIHostingController(rootView: root)
        controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: Self.tabRail)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.innerDisplayOpen)
        window.rootViewController = controller
        window.isHidden = false
        defer { close(window) }
        spin(seconds: 5) { state.pagination != nil }
        spin(seconds: 1)
        let count = try XCTUnwrap(state.pagination?.spreadCount)
        var turns: [Action] = []
        try phase("pages") { deadline in
            var forward = true
            while Date() < deadline || turns.count < 6 {
                let next = forward ? state.spread + 1 : state.spread - 1
                if next < 0 || next >= count { forward.toggle(); continue }
                turns.append(measure(session, settle: 0.3) { state.show(spread: next) })
            }
        }
        print("PERF book page turn (\(count) spreads): \(Action.summary(turns))")
    }

    // MARK: Measuring

    /// `ESPADA_PERF_PHASES` (comma separated: verse, verseword, word, chapter, pages, and for the
    /// full library fullbook, fulllist, fullword, fullpause, unsure, lexentries, langcheck) picks
    /// the phases; all by default.
    private func wants(_ name: String) -> Bool {
        let asked = (ProcessInfo.processInfo.environment["ESPADA_PERF_PHASES"] ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return asked.isEmpty || asked.contains(name)
    }

    private struct Action {
        /// Main-thread CPU in the call itself, then in the first update after it.
        var call: Double
        var firstUpdate: Double
        /// Main-thread CPU from the call until settled, and the wall time to settle.
        var total: Double
        var settled: Double

        static func summary(_ actions: [Action]) -> String {
            guard !actions.isEmpty else { return "none" }
            func median(_ values: [Double]) -> String { PerformanceProbeTests.ms(values.sorted()[values.count / 2]) }
            func worst(_ values: [Double]) -> String { PerformanceProbeTests.ms(values.max() ?? 0) }
            return "\(actions.count)× — call \(median(actions.map(\.call))) (max \(worst(actions.map(\.call)))), "
                + "first update \(median(actions.map(\.firstUpdate))) (max \(worst(actions.map(\.firstUpdate)))), "
                + "main cpu to settle \(median(actions.map(\.total))) (max \(worst(actions.map(\.total)))), "
                + "settled at \(median(actions.map(\.settled))) (max \(worst(actions.map(\.settled))))"
        }
    }

    private func measure(_ session: StudySession, settle: TimeInterval = 0.25, _ action: () -> Void) -> Action {
        let cpu0 = Self.mainThreadCPU()
        let start = Date()
        action()
        let cpu1 = Self.mainThreadCPU()
        RunLoop.main.run(until: Date())
        let cpu2 = Self.mainThreadCPU()
        spin(seconds: 0.03)
        spin(seconds: 10) { !Self.busy(session) }
        let settled = Date().timeIntervalSince(start)
        spin(seconds: settle)
        return Action(call: cpu1 - cpu0, firstUpdate: cpu2 - cpu1, total: Self.mainThreadCPU() - cpu0, settled: settled)
    }

    private static func busy(_ session: StudySession) -> Bool {
        session.isLoadingChapter || session.isLoadingCommentary || session.isLoadingDictionary || session.isLoadingLexicon
    }

    /// Runs one phase; with the handshake on, waits for the sampler first.
    private func phase(_ name: String, _ body: (Date) throws -> Void) throws {
        if ProcessInfo.processInfo.environment["ESPADA_PERF_HANDSHAKE"] == "1" {
            let ready = URL(fileURLWithPath: dir).appendingPathComponent("perf-ready-\(name)")
            let go = URL(fileURLWithPath: dir).appendingPathComponent("perf-go-\(name)")
            try? FileManager.default.removeItem(at: go)
            try String(ProcessInfo.processInfo.processIdentifier).write(to: ready, atomically: true, encoding: .utf8)
            spin(seconds: 30) { FileManager.default.fileExists(atPath: go.path) }
        }
        try body(Date().addingTimeInterval(Self.phaseSeconds))
    }

    nonisolated private static func ms(_ seconds: Double) -> String { "\(Int((seconds * 1000).rounded()))ms" }

    private static func mainThreadCPU() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }

    private func close(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }

    private func spin(seconds: TimeInterval, until done: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }
}
