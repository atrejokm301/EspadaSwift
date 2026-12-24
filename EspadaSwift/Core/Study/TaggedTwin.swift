import Foundation

/// The Strong-tagged edition of the same text as the reading Bible ("tagged twin").
///
/// Port of the macOS Espada3.7 feature (2026-11-11, `modules.rs` `tagged_twin` /
/// `twin_tags_for_tap`, `text.rs` `scan_own_tags`). A reader of a plain Bible (RV1960) gets the
/// Strong of the tapped word from the library's Strong-tagged edition of the SAME text
/// (01RVR1960+ on the iPhone — same text and codes as the Mac's 00RVR1960+ on all 31 104 verses)
/// by aligning the two verses word by word, instead of guessing from interlinear glosses.
/// Measured on the Mac on every tagged word of RVR1960+: the iRV interlinear's Old Testament
/// codes disagree with it on 13 083 content words; where Webster 1833 (KJV Strong's) or LBLA+
/// backs only one side, RVR1960+ is right 5 146 times and the iRV 5 times.
enum TaggedTwin {
    /// A word of a raw e-Sword verse and its own Strong tags (empty when untagged).
    struct TaggedWord: Equatable, Sendable {
        let text: String
        let key: String
        let codes: [String]
        /// Those after several `<tvm>` in a row, which can be another word's (see `scan`).
        var shared: [String] = []
    }

    /// One scanned verse: its words plus the layout counters of `text.rs` `OwnTagLayoutStats`.
    struct Scan: Equatable, Sendable {
        var words: [TaggedWord] = []
        /// Maximal runs of adjacent `<num>` code tags.
        var numGroups = 0
        /// Runs directly preceded by `<tvm>…</tvm>` (the own-tag layout).
        var afterTvm = 0
    }

    /// Alignment key (app.v7.js `normalizeLoose`): lowercase, accents off, letters and digits only.
    static func key(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        var out = String.UnicodeScalarView()
        out.append(contentsOf: folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        return String(out)
    }

    // Alternatives in priority order. Capture groups: 1 = own-tag code run, 2 = text run.
    private static let scanRegex: NSRegularExpression = {
        let pattern = [
            #"<RF\b[^>]*>.*?<Rf>"#, // footnote (skipped, like the reader)
            #"<TS\b[^>]*>.*?<Ts>"#, // title (skipped: «vtitle» on the Mac)
            #"<tvm>[^<]*</tvm>\s*((?:<num>\s*[GH]\d+\s*</num>\s*)+)"#, // own tags
            #"<tvm>[^<]*</tvm>"#, // morphology without codes after it
            #"(?:<num>\s*[GH]\d+\s*</num>\s*)+"#, // codes not after a morphology tag
            #"<[^>]*>"#, // any other tag
            #"([^<]+)"#, // text
        ].joined(separator: "|")
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }()
    private static let codeRegex = try! NSRegularExpression(pattern: #"[GH]\d+"#, options: [.caseInsensitive])
    private static let supRegex = try! NSRegularExpression(pattern: #"</?sup\s*>"#, options: [.caseInsensitive])

    /// Words of a raw verse with their own Strong tags. The rule of `text.rs` `scan_own_tags`:
    /// only the word directly before (spaces only) a single `<tvm>` that is directly followed by
    /// `<num>` codes gets them — `palabra <tvm>m</tvm> <num>X</num>` (00RVR1960+, LBLA+). For iOS,
    /// `<sup>` wrappers are dropped first (01RVR1960+ on the iPhone wraps every tag).
    /// Runs of several `<tvm>` stay untagged, as on the Mac: measured on all of RVR1960+, in the
    /// Old Testament they often belong to another Spanish word («y <tvm>C</tvm> <tvm>PO</tvm>
    /// <num>H853</num>» would give «y» the object marker), so those words use the interlinear.
    /// Such codes are kept apart (`shared`), for a word that it has without a number, and for one
    /// that says something, if one of them does too (`main`).
    static func scan(raw: String) -> Scan {
        var s = raw
        if s.range(of: "sup", options: .caseInsensitive) != nil {
            s = supRegex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        }
        let ns = s as NSString
        var out = Scan()
        var pending: Int? // the last word, while only spaces follow it
        var behind: Int? // the same, after a morphology tag without codes
        for m in scanRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range(at: 1).location != NSNotFound { // own tags
                out.numGroups += 1
                out.afterTvm += 1
                let run = ns.substring(with: m.range(at: 1)) as NSString
                let codes = codeRegex.matches(in: run as String, range: NSRange(location: 0, length: run.length))
                    .compactMap { normalize(run.substring(with: $0.range)) }.filter(isInUse)
                if let w = pending, !codes.isEmpty {
                    var merged = out.words[w].codes
                    for c in codes where !merged.contains(c) {
                        merged.append(c)
                    }
                    out.words[w] = TaggedWord(text: out.words[w].text, key: out.words[w].key, codes: merged)
                } else if let w = behind {
                    out.words[w].shared = codes
                }
                (pending, behind) = (nil, nil)
            } else if m.range(at: 2).location != NSNotFound { // text
                let text = ESwordText.decodeAllHTMLEntities(ns.substring(with: m.range(at: 2)))
                let (words, endsAfterWord) = splitWords(text)
                for w in words {
                    out.words.append(TaggedWord(text: w, key: key(w), codes: []))
                }
                if !words.isEmpty {
                    (pending, behind) = (endsAfterWord ? out.words.count - 1 : nil, nil)
                } else if !text.allSatisfy(isSpace) {
                    (pending, behind) = (nil, nil)
                }
            } else {
                let tag = ns.substring(with: m.range).lowercased()
                if tag.hasPrefix("<num") {
                    out.numGroups += 1
                }
                behind = tag.hasPrefix("<tvm") ? pending ?? behind : nil
                pending = nil
            }
        }
        return out
    }

    /// Convenience: just the words.
    static func taggedWords(raw: String) -> [TaggedWord] {
        scan(raw: raw).words
    }

    private static func isSpace(_ c: Character) -> Bool {
        c == " " || c == "\t" || c == "\u{A0}"
    }

    /// Words of a text run by VerseTokenizer's rule (a letter or apostrophe starts a word;
    /// letters, digits, apostrophes and hyphens continue it), so both sides of an alignment cut
    /// words the same way. Bare Strong codes («G25») are not words. Also: whether the run ends
    /// with a word followed only by spaces (the own-tag attachment rule).
    static func splitWords(_ text: String) -> (words: [String], endsAfterWord: Bool) {
        var words: [String] = []
        var endsAfterWord = false
        var i = text.startIndex
        while i < text.endIndex {
            let ch = text[i]
            if ch.isLetter || ch == "'" || ch == "’" {
                var j = text.index(after: i)
                while j < text.endIndex {
                    let c = text[j]
                    guard c.isLetter || c.isNumber || c == "'" || c == "’" || c == "-" else { break }
                    j = text.index(after: j)
                }
                let w = String(text[i..<j])
                if w.contains(where: \.isLetter), !isBareCode(w) {
                    words.append(w)
                    endsAfterWord = true
                } else {
                    endsAfterWord = false
                }
                i = j
                continue
            }
            if !isSpace(ch) {
                endsAfterWord = false
            }
            i = text.index(after: i)
        }
        return (words, endsAfterWord)
    }

    private static func isBareCode(_ w: String) -> Bool {
        guard let f = w.first, f == "G" || f == "H", w.count > 1 else { return false }
        return w.dropFirst().allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// «G0025» / «g25» → «G25»; nil when not a code.
    static func normalize(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces).uppercased()
        guard let first = t.first, first == "G" || first == "H" else { return nil }
        let digits = t.dropFirst()
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(digits), n > 0 else {
            return nil
        }
        return "\(first)\(n)"
    }

    /// A group's codes with the content code first (`modules.rs` `primary_first`): the Greek
    /// article G3588 and the Hebrew object marker H853 go last, kept when they are all there is.
    /// Own tags are stored in Greek/Hebrew order, so «Dios» (G3588 G2316) would open «el».
    static func primaryFirst(_ codes: [String]) -> [String] {
        primaryFirst(codes) { $0 }
    }

    /// The same for whatever carries a code.
    static func primaryFirst<Item>(_ items: [Item], code: (Item) -> String) -> [Item] {
        func isSecondary(_ item: Item) -> Bool { ["G3588", "H853"].contains(code(item)) }
        return items.filter { !isSecondary($0) } + items.filter(isSecondary)
    }

    /// What is written on to a word, or goes with it, and is never the one that says something:
    /// articles, the object marker, pronouns, אֲשֶׁר and מִן, in Hebrew and Aramaic.
    static let attached: Set<String> = [
        "G3588", "H853", "H834", "H4480", "H587", "H589", "H595", "H859", "H1931", "H1992", "H2007",
        "H3487", "H1768", "H4481", "H586", "H576", "H607", "H608", "H1932", "H1994", "H581", "H5204",
        "G846", "G1473", "G1691", "G1698", "G1700", "G2248", "G2249", "G2254", "G2257", "G3165", "G3427", "G3450",
        "G4571", "G4671", "G4675", "G4771", "G5209", "G5210", "G5213", "G5216",
    ]
    private static let prepositions: Set<String> = ["H413", "H5921", "G575", "G1519", "G1537", "G1722"]

    /// Which of the numbers after several `<tvm>` is that of the word before them, one that says
    /// something: «tomarla», H3947 H853 H1931. nil if none does, or several do. (On all of
    /// RVR1960+, 21 000 words. Reina-Valera 1909+, tagged by others, has the same one in 98 of 100.)
    static func main(of codes: [String]) -> String? {
        let ones = codes.filter { !attached.contains($0) }
        return [ones, ones.filter { !prepositions.contains($0) }].first { Set($0).count == 1 }?.first
    }

    /// Strong's go up to these. (RVR1960+ has five that are two in one: H59213651.)
    private static func isInUse(_ code: String) -> Bool {
        (Int(code.dropFirst()) ?? 0) <= (code.hasPrefix("G") ? 5624 : 8674)
    }

    /// Index pairs (a, b) of one longest common subsequence, in order (`modules.rs` `lcs_pairs`).
    static func lcsPairs(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        let n = a.count, m = b.count
        guard n > 0, m > 0 else { return [] }
        let w = m + 1
        var dp = [UInt16](repeating: 0, count: (n + 1) * w)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                dp[i * w + j] = a[i] == b[j]
                    ? dp[(i + 1) * w + j + 1] + 1
                    : max(dp[(i + 1) * w + j], dp[i * w + j + 1])
            }
        }
        var out: [(Int, Int)] = []
        out.reserveCapacity(Int(dp[0]))
        var i = 0, j = 0
        while i < n, j < m {
            if a[i] == b[j] {
                out.append((i, j))
                i += 1
                j += 1
            } else if dp[(i + 1) * w + j] >= dp[i * w + j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return out
    }

    /// Word overlap of two verses: 2·LCS / (|a| + |b|), 0…1.
    static func overlap(pairs: Int, _ a: Int, _ b: Int) -> Double {
        a + b == 0 ? 0 : 2 * Double(pairs) / Double(a + b)
    }

    /// Per tap: the two verses must still be essentially the same wording.
    static let minVerseOverlap = 0.6
    /// Per tap: LCS table bound (≈ 500 × 500 words; real verses stay under 120 words).
    static let maxLCSCells = 250_000

    /// Own codes for the tapped word: the `wordIndex`-th tappable word of the reading verse
    /// (`readingWords`, as VerseTokenizer cut it), aligned to the twin's raw verse. Content code
    /// first. nil when the verses differ too much or that word is untagged in the twin.
    static func codesForTap(readingWords: [String], wordIndex: Int, twinRaw: String) -> [String]? {
        numbers(readingWords: readingWords, twinRaw: twinRaw).own[wordIndex]
    }

    /// The same for every word of the verse that has any; and those of `TaggedWord.shared`.
    struct Numbers: Equatable, Sendable {
        var own: [Int: [String]] = [:]
        var shared: [Int: [String]] = [:]
    }

    static func numbers(readingWords: [String], twinRaw: String) -> Numbers {
        let twin = taggedWords(raw: twinRaw)
        guard !twin.isEmpty, readingWords.count * twin.count <= maxLCSCells else { return Numbers() }
        let a = readingWords.map(key)
        let b = twin.map(\.key)
        let pairs = lcsPairs(a, b)
        guard overlap(pairs: pairs.count, a.count, b.count) >= minVerseOverlap else { return Numbers() }
        return pairs.reduce(into: Numbers()) { out, pair in
            let word = twin[pair.1]
            // (The object marker says nothing in Spanish but the «a» of «a Dios».)
            if !word.codes.isEmpty, word.codes != ["H853"] || SmallWords.contains(word.key) {
                out.own[pair.0] = primaryFirst(word.codes)
            } else if !SmallWords.contains(word.key), let main = main(of: word.shared) {
                out.own[pair.0] = [main] + primaryFirst(word.shared.filter { $0 != main })
            } else if !word.shared.isEmpty {
                out.shared[pair.0] = primaryFirst(word.shared)
            }
        }
    }

    // MARK: - Finding the twin

    /// Sample verses over both testaments for layout detection (`modules.rs` `LAYOUT_SAMPLE`).
    static let layoutSample: [(Int, Int, Int)] = [
        (1, 1, 1), (1, 12, 3), (2, 20, 2), (3, 19, 18), (5, 6, 5), (6, 1, 9), (9, 16, 7),
        (19, 23, 1), (20, 3, 5), (23, 53, 5), (24, 29, 11), (26, 36, 26), (39, 3, 10), (40, 5, 3),
        (41, 1, 1), (42, 2, 11), (43, 3, 16), (44, 2, 38), (45, 8, 28), (66, 22, 21),
    ]
    /// Verses compared to recognise the same text (Gn, Ps, Is, Mt, Jn, Rom, Ap).
    static let probes: [(Int, Int, Int)] = [
        (1, 1, 1), (1, 22, 2), (19, 23, 1), (23, 53, 5), (40, 5, 3), (43, 3, 16), (45, 8, 28), (66, 22, 21),
    ]
    /// Mean probe overlap (a probe the candidate lacks counts 0) to be the same text.
    static let minTwinOverlap = 0.9

    /// `modules.rs` `own_tag_layout_ok`: ≥ 90% of `<num>` runs follow a `<tvm>`, with enough
    /// runs to judge. Rejects AA-rv1960+ (`palabra <num>X</num> MORPH`) and untagged Bibles.
    static func isOwnTagLayout(numGroups: Int, afterTvm: Int) -> Bool {
        numGroups >= 10 && afterTvm * 100 >= numGroups * 90
    }

    /// File names that may be a tagged edition («…+.bbli», «… con números strong.bbli»).
    static func isCandidateName(_ filename: String) -> Bool {
        let n = filename.lowercased()
        return n.hasSuffix(".bbli") && (n.contains("+") || n.contains("strong"))
    }
}

/// Finds the tagged twin of each reading Bible once and remembers it (in memory and in
/// UserDefaults, keyed by file name, re-checked when the Bible or the set of candidate editions
/// changes). Candidates are probed with their own short-lived connections, so the ModuleStore's
/// open-database cache (the reading Bible's connection) is never disturbed. Blocking: call off
/// the main thread.
final class TaggedTwinResolver: @unchecked Sendable {
    static let shared = TaggedTwinResolver()

    private struct Entry: Codable, Equatable {
        let bible: String // size-mtime of the reading Bible
        let candidates: String // the candidate editions and their size-mtime
        let twin: String? // file name of the twin (nil = none)
    }

    private let lock = NSLock()
    private let buildLock = NSLock()
    private var memory: [String: Entry] = [:]
    private let defaults: UserDefaults
    private let defaultsKey = "espada.taggedTwin.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode([String: Entry].self, from: data) {
            memory = saved
        }
    }

    private static func signature(_ path: String) -> String {
        ModuleFileSignature.of(path)
    }

    /// The path of the tagged twin of `biblePath` among `bibles` (itself when it is tagged). Not for
    /// the main thread: the first time, it reads verses of every edition.
    func twin(for biblePath: String, among bibles: [ModuleInfo]) -> String? {
        let name = (biblePath as NSString).lastPathComponent
        let cands = bibles
            .filter { $0.path != biblePath && !$0.encrypted && TaggedTwin.isCandidateName($0.filename) }
            .sorted { $0.filename < $1.filename }
        let bibleSig = Self.signature(biblePath)
        let candSig = cands.map { "\($0.filename):\(Self.signature($0.path))" }.joined(separator: "|")
        func remembered() -> String?? {
            lock.lock()
            let hit = memory[name]
            lock.unlock()
            guard let hit, hit.bible == bibleSig, hit.candidates == candSig else { return nil }
            guard let file = hit.twin else { return .some(nil) }
            if file == name { return .some(biblePath) }
            if let p = cands.first(where: { $0.filename == file })?.path { return .some(p) }
            return nil // the twin was removed: look again
        }
        if let known = remembered() {
            return known
        }
        // One discovery at a time: a second tap waits and then reads the answer.
        buildLock.lock()
        defer { buildLock.unlock() }
        if let known = remembered() {
            return known
        }
        let found = find(biblePath, candidates: cands)
        let entry = Entry(bible: bibleSig, candidates: candSig, twin: found.map { ($0 as NSString).lastPathComponent })
        lock.lock()
        memory[name] = entry
        let data = try? JSONEncoder().encode(memory)
        lock.unlock()
        // Without the lock: the screens that watch the settings are told of this at once, and it can
        // wait for the main thread there.
        if let data { defaults.set(data, forKey: defaultsKey) }
        return found
    }

    private static func isOwnTagged(_ db: ModuleDatabase) -> Bool {
        var groups = 0
        var after = 0
        for (b, c, v) in TaggedTwin.layoutSample {
            guard let raw = (try? db.loadVerse(book: b, chapter: c, verse: v)) ?? nil else { continue }
            let s = TaggedTwin.scan(raw: raw)
            groups += s.numGroups
            after += s.afterTvm
        }
        return TaggedTwin.isOwnTagLayout(numGroups: groups, afterTvm: after)
    }

    private static func probeWords(_ db: ModuleDatabase) -> [[TaggedTwin.TaggedWord]?] {
        TaggedTwin.probes.map { p in
            guard let raw = (try? db.loadVerse(book: p.0, chapter: p.1, verse: p.2)) ?? nil else { return nil }
            // A legacy Bible stores RTF (`\par {\qc \b La creación\par } En el principio…`):
            // clean it first, or its control words count as words and it never finds its twin.
            let w = TaggedTwin.taggedWords(raw: raw.contains("\\") ? ESwordText.rtfFragmentToText(raw) : raw)
            return w.isEmpty ? nil : w
        }
    }

    /// `modules.rs` `find_tagged_twin`.
    private func find(_ biblePath: String, candidates: [ModuleInfo]) -> String? {
        guard let db = try? ModuleDatabase(path: biblePath) else { return nil }
        if Self.isOwnTagged(db) {
            return biblePath
        }
        let reading = Self.probeWords(db)
        let present = reading.compactMap { $0 }.count
        guard present >= 3 else { return nil }
        var best: (score: Double, path: String)?
        for cand in candidates {
            guard let cdb = try? ModuleDatabase(path: cand.path), Self.isOwnTagged(cdb) else { continue }
            let probes = Self.probeWords(cdb)
            var sum = 0.0
            var n = 0
            for (k, r) in reading.enumerated() {
                guard let r, let c = probes[k] else { continue }
                let pairs = TaggedTwin.lcsPairs(r.map(\.key), c.map(\.key))
                sum += TaggedTwin.overlap(pairs: pairs.count, r.count, c.count)
                n += 1
            }
            guard n >= 3 else { continue }
            // A probe the reading Bible has but the candidate lacks counts 0, so a New
            // Testament-only edition never wins for a whole Bible.
            let score = sum / Double(present)
            if score >= TaggedTwin.minTwinOverlap, score > (best?.score ?? 0) {
                best = (score, cand.path)
                if score >= 0.98 { break } // essentially the same text
            }
        }
        return best?.path
    }
}

/// A module file's identity for caches: size and modification time ("?" when unreadable), so a
/// replaced or re-imported module is re-read.
enum ModuleFileSignature {
    static func of(_ path: String) -> String {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path) else { return "?" }
        let size = (a[.size] as? NSNumber)?.int64Value ?? -1
        let mtime = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(size)-\(Int64(mtime))"
    }
}
