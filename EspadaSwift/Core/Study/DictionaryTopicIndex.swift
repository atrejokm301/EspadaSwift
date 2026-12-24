import Foundation

/// One row of a dictionary module's topic table.
struct DictionaryTopic: Sendable, Hashable {
    let rowid: Int64
    let topic: String
}

/// The e-Sword topic index of a dictionary (port of Espada3.7 `dictionary_index`, Kevin's
/// choice 2026-11-11): every topic in Spanish order, a tap or a typed word jumps to its topic
/// (highlighted) or to where it would go («▸ palabra»), and a tap on a topic opens exactly that
/// topic. On the Mac it works on all 140 dictionary modules of the library (Webster 1913:
/// 115 837 topics).
struct DictionaryTopicIndex: Sendable {
    struct Row: Identifiable, Hashable, Sendable {
        /// Position in index order.
        let pos: Int
        let rowid: Int64
        let topic: String
        var id: Int { pos }
    }

    let rows: [Row]
    private let keys: [String]
    /// Identity of this build: lists compare it instead of 115 000 rows.
    let token = UUID()

    var count: Int { rows.count }

    init(topics: [DictionaryTopic]) {
        var all: [(key: String, rowid: Int64, topic: String)] = []
        all.reserveCapacity(topics.count)
        for t in topics {
            let shown = Self.displayTopic(t.topic)
            let k = Self.key(shown)
            if !k.isEmpty {
                all.append((k, t.rowid, shown))
            }
        }
        all.sort { ($0.key, $0.rowid) < ($1.key, $1.rowid) }
        keys = all.map(\.key)
        rows = all.enumerated().map { Row(pos: $0.offset, rowid: $0.element.rowid, topic: $0.element.topic) }
    }

    /// Where `query` is (exact) or would go (the first topic not before it; `count` when it
    /// goes after the last one). nil for a query with nothing to sort by.
    func position(of query: String) -> (pos: Int, exact: Bool)? {
        let k = Self.queryKey(query)
        guard !k.isEmpty else { return nil }
        var lo = 0
        var hi = keys.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if keys[mid] < k {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        return (lo, lo < keys.count && keys[lo] == k)
    }

    /// The topic that `query` names (case, accents and spacing ignored, as the index sorts —
    /// «justificacion» is JUSTIFICACIÓN), or nil when the index has no such topic.
    func exactRow(for query: String) -> Row? {
        guard let p = position(of: query), p.exact else { return nil }
        return rows[p.pos]
    }

    /// Every topic `query` names: homographs (two «JUAN» articles) sort side by side.
    func exactRows(for query: String) -> [Row] {
        guard let p = position(of: query), p.exact else { return [] }
        var end = p.pos
        while end < keys.count, keys[end] == keys[p.pos] { end += 1 }
        return Array(rows[p.pos..<end])
    }

    /// "G" / "H" when the text is a Strong's code: G26, h1254, «G 26», G00001, H1254a.
    /// Bare numbers («26») and other prefixes (Peshito's A200001) are not
    /// (`modules.rs` `strong_prefix`).
    static func strongPrefix(_ text: String) -> Character? {
        let scalars = Array(text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars)
        guard let first = scalars.first else { return nil }
        let prefix: Character
        switch first {
        case "g", "G": prefix = "G"
        case "h", "H": prefix = "H"
        default: return nil
        }
        var i = 1
        while i < scalars.count, scalars[i].properties.isWhitespace { i += 1 }
        let digitsStart = i
        while i < scalars.count, scalars[i].isASCII, scalars[i].properties.numericType == .decimal { i += 1 }
        let digits = i - digitsStart
        guard digits >= 1, digits <= 5 else { return nil }
        // Nothing after the number, or exactly one ASCII letter (H1254a).
        switch scalars.count - i {
        case 0:
            return prefix
        case 1:
            let v = scalars[i].value
            return (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) ? prefix : nil
        default:
            return nil
        }
    }

    /// The key a typed query is looked up by: «g 26» and «H 01254» are the codes G26 and
    /// H1254, however the index spells their zeros (`modules.rs` `index_query_key`).
    static func queryKey(_ query: String) -> String {
        strongPrefix(query) != nil ? key(query.filter { !$0.isWhitespace }) : key(query)
    }

    private static let tagRegex = try! NSRegularExpression(pattern: "<[^>]*>")

    /// A topic as shown in the index: markup off, entities decoded, whitespace collapsed.
    static func displayTopic(_ raw: String) -> String {
        var s = raw
        if s.contains("<") {
            s = tagRegex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: " ")
        }
        if s.contains("&") {
            s = ESwordText.decodeAllHTMLEntities(s)
        }
        return s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Sort key (`modules.rs` `index_key`): case and accents ignored, ñ right after n, leading
    /// spaces and punctuation («¡», «"», «(», «*») ignored, inner spaces collapsed, and numbers
    /// in natural order (Thompson's chain topics 1, 2, 3 … 10, never 1, 10, 100, 2). Beyond the
    /// Mac: every other diacritic is ignored too — Greek breathings and accents, Hebrew points —
    /// and ς sorts as σ, so Greek and Hebrew lemma topics are in alphabetical order
    /// (ἀγάπη, βίβλος, λόγος; אָב, אֱלֹהִים, בָּרָא).
    static func key(_ topic: String) -> String {
        let width = 12
        let t = topic.precomposedStringWithCanonicalMapping.drop { !($0.isLetter || $0.isNumber) }
        let lowered = t.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        // ñ first, so it survives the mark stripping («~» sorts after every letter: n < ñ < o).
        var folded = String.UnicodeScalarView()
        for u in lowered.replacingOccurrences(of: "ñ", with: "n~").decomposedStringWithCanonicalMapping.unicodeScalars
        where u.properties.generalCategory != .nonspacingMark {
            folded.append(u == "\u{03C2}" ? "\u{03C3}" : u)
        }
        var out = ""
        out.reserveCapacity(folded.count + 16)
        var digits = ""
        func flush() {
            guard !digits.isEmpty else { return }
            // Left-pad each digit run so 2 < 10 (runs longer than the width keep their order).
            if digits.count < width {
                out += String(repeating: "0", count: width - digits.count)
            }
            out += digits
            digits = ""
        }
        for u in folded {
            if u.isASCII, u.properties.numericType != nil {
                digits.unicodeScalars.append(u)
                continue
            }
            flush()
            out.unicodeScalars.append(u)
        }
        flush()
        return out
    }
}

/// Built indexes of the most recently used modules (3), re-built when a file changes.
final class DictionaryTopicIndexCache: @unchecked Sendable {
    static let shared = DictionaryTopicIndexCache()

    private let lock = NSLock()
    private var recent: [(key: String, sig: String, index: DictionaryTopicIndex)] = []
    private let capacity = 3

    private static func key(_ path: String, _ prefer: String) -> String { prefer + "|" + path }

    func cached(_ path: String, prefer: String = "dictionary") -> DictionaryTopicIndex? {
        let sig = ModuleFileSignature.of(path)
        let k = Self.key(path, prefer)
        lock.lock()
        defer { lock.unlock() }
        return recent.first { $0.key == k && $0.sig == sig }?.index
    }

    func store(_ index: DictionaryTopicIndex, for path: String, prefer: String = "dictionary") {
        let sig = ModuleFileSignature.of(path)
        let k = Self.key(path, prefer)
        lock.lock()
        defer { lock.unlock() }
        recent.removeAll { $0.key == k }
        recent.append((k, sig, index))
        if recent.count > capacity {
            recent.removeFirst(recent.count - capacity)
        }
    }

    /// Memory pressure: indexes are rebuilt on next use.
    func clear() {
        lock.lock()
        recent.removeAll()
        lock.unlock()
    }
}

/// Builds topic indexes with a short-lived connection of their own — never on the module IO
/// queue that word taps use — once per file version: callers asking at the same time share one
/// build, and a build whose screen went away still lands in the cache.
actor TopicIndexStore {
    static let shared = TopicIndexStore()

    private var builds: [String: Task<DictionaryTopicIndex, Error>] = [:]

    /// `prefer`: "dictionary" (Diccionario) or "lexicon" (Léxico).
    func index(path: String, prefer: String) async throws -> DictionaryTopicIndex {
        if let cached = DictionaryTopicIndexCache.shared.cached(path, prefer: prefer) {
            return cached
        }
        let key = prefer + "|" + path
        if let running = builds[key] {
            return try await running.value
        }
        let build = Task.detached(priority: .userInitiated) { () throws -> DictionaryTopicIndex in
            let db = try ModuleDatabase(path: path)
            let index = DictionaryTopicIndex(topics: try db.allTopics(prefer: prefer))
            DictionaryTopicIndexCache.shared.store(index, for: path, prefer: prefer)
            return index
        }
        builds[key] = build
        defer { builds[key] = nil }
        return try await build.value
    }
}

/// What a lexicon index row shows under its topic: the lemma, its transliteration and the
/// first glosses (or the first words of the article when it marks no glosses).
struct TopicPreview: Sendable, Hashable {
    let original: String
    let translit: String
    let summary: String

    static let empty = TopicPreview(original: "", translit: "", summary: "")

    init(original: String, translit: String, summary: String) {
        self.original = original
        self.translit = translit
        self.summary = summary
    }

    init(entry: DictEntry) {
        original = entry.originalScript
        translit = entry.pronunciation
        if !entry.glosses.isEmpty {
            summary = entry.glosses.prefix(5).joined(separator: ", ")
        } else {
            // In one line here: «אָב» and below it «1) Padre».
            summary = StudyLinkParser.keepingNumbersInPlace(entry.plain.split(whereSeparator: \.isWhitespace).prefix(18).joined(separator: " "))
        }
    }
}

/// A run of index rows with a header (Léxico: Griego / Hebreo / other topics).
struct TopicIndexSection: Identifiable, Hashable, Sendable {
    let title: String
    let range: Range<Int>
    /// Not an Int: index rows are identified by their position (an Int), and a section with the
    /// same Int id as its first row («Hebreo» and H1 are both 5524) made «scroll to H1» find the
    /// section instead — the Griego / Hebreo buttons moved nothing (Kevin 2026-11-14).
    var id: String { "section-\(range.lowerBound)" }

    /// Strong lexicons: «Griego (G)» and «Hebreo (H)» runs, other topics between them. A
    /// module without Strong topics is one section.
    static func strongSections(_ index: DictionaryTopicIndex) -> [TopicIndexSection] {
        func kind(_ topic: String) -> Character? {
            guard let code = TaggedTwin.normalize(topic) else { return nil }
            return code.first
        }
        var out: [TopicIndexSection] = []
        var start = 0
        var current: Character?? = nil
        func title(_ k: Character?, _ n: Int) -> String {
            let count = n.formatted(.number.locale(Locale(identifier: "es")))
            switch k {
            case "G": return "Griego · \(count)"
            case "H": return "Hebreo · \(count)"
            default: return "Otros temas · \(count)"
            }
        }
        for (i, row) in index.rows.enumerated() {
            let k = kind(row.topic)
            if let c = current, c != k {
                out.append(TopicIndexSection(title: title(c, i - start), range: start..<i))
                start = i
            }
            current = .some(k)
        }
        if let c = current {
            out.append(TopicIndexSection(title: title(c, index.count - start), range: start..<index.count))
        }
        return out
    }
}
