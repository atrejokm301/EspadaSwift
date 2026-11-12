import Foundation

/// Strong bridge: a verb or adjective tap reaches its concept's dictionary headword.
///
/// Port of Espada3.7 `modules.rs` (2026-11-11). Bible dictionaries list concepts (AMOR,
/// CREACIÓN, BENDICIÓN), rarely the tapped form (amó, creó, bendijo). When the word itself has
/// no full match in the dictionary, the glosses of its Strong family in a Spanish Strong lexicon
/// name the headword. A gloss is used only when it shares the word's beginning, so other senses
/// of the same Hebrew word (berakah: «estanque») never come in. On the Mac: content taps with an
/// article 45.1% → 50.0% (with the conjugator), hand-checked precision ~90–95%.
///
/// Gloss lists: STRONGes on the Mac ends entries with «… — amado, amar, amor.»; the iPhone's
/// strong-es / Strongspa end them with «…: amado, amada, amar, amor.» — both are read.
struct StrongGlossIndex: Sendable, Equatable {
    /// Strong code → single-word Spanish glosses, in lexicon order.
    var glosses: [String: [String]] = [:]
    /// Strong code → codes it is derived from («de G25»).
    var roots: [String: [String]] = [:]
    /// Strong code → codes derived from it.
    var derived: [String: [String]] = [:]
    /// Codes whose gloss list names a person or place (a capitalised gloss: Cristo, Jehová).
    var proper: Set<String> = []
}

enum StrongBridge {
    /// One headword candidate.
    struct Candidate: Equatable, Sendable {
        let gloss: String
        /// 0 own/derived gloss, 1 noun of a verb gloss, 2 gloss of a root code.
        let priority: Int
        /// Letters shared with the tapped word's beginning (accents off).
        let shared: Int
        /// The tapped word's code whose family gave the gloss (the «relacionado · G25» label).
        var code: String = ""
    }

    // MARK: - Text helpers

    /// `strip_accents_es`: vowel accents and diaeresis off, ñ kept.
    static func stripAccents(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s.precomposedStringWithCanonicalMapping {
            switch ch {
            case "á", "à", "ä", "â": out.append("a")
            case "é", "è", "ë", "ê": out.append("e")
            case "í", "ì", "ï", "î": out.append("i")
            case "ó", "ò", "ö", "ô": out.append("o")
            case "ú", "ù", "ü", "û": out.append("u")
            case "Á", "À", "Ä", "Â": out.append("A")
            case "É", "È", "Ë", "Ê": out.append("E")
            case "Í", "Ì", "Ï", "Î": out.append("I")
            case "Ó", "Ò", "Ö", "Ô": out.append("O")
            case "Ú", "Ù", "Ü", "Û": out.append("U")
            default: out.append(ch)
            }
        }
        return out
    }

    /// Lowercase, NFC, accents off (ñ kept).
    static func fold(_ s: String) -> String {
        stripAccents(s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    static func commonPrefix(_ a: String, _ b: String) -> Int {
        zip(a, b).prefix(while: { $0 == $1 }).count
    }

    private static let tagRegex = try! NSRegularExpression(pattern: "<[^>]*>")
    private static let parenRegex = try! NSRegularExpression(pattern: #"\([^)]*\)"#)
    private static let rootRegex = try! NSRegularExpression(pattern: #"\bde\s+([GH]\d{1,5})\b"#)

    /// Article HTML → plain text (tags become spaces, entities decoded, whitespace collapsed).
    static func plain(fromHTML html: String) -> String {
        let noTags = tagRegex.stringByReplacingMatches(
            in: html, range: NSRange(location: 0, length: (html as NSString).length), withTemplate: " "
        )
        let decoded = ESwordText.decodeAllHTMLEntities(noTags)
        return decoded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - Lexicon parsing

    /// The gloss list: after the last «—» (STRONGes) or, without one, after the last «:»
    /// (strong-es, Strongspa), up to the sentence end («Comp. G5368» / «Véase» tails dropped).
    /// Single-word items only, lowercased, parentheses removed. Also: whether the list had a
    /// capitalised (proper-name) gloss.
    static func parseGlossTail(_ plain: String) -> (glosses: [String], proper: Bool) {
        guard let mark = plain.range(of: "—", options: .backwards) ?? plain.range(of: ":", options: .backwards) else {
            return ([], false)
        }
        var tail = String(plain[mark.upperBound...])
        for stop in [". ", "Comp.", "Véase"] {
            if let r = tail.range(of: stop) {
                tail = String(tail[..<r.lowerBound])
            }
        }
        var out: [String] = []
        var proper = false
        for raw in tail.split(separator: ",", omittingEmptySubsequences: false) {
            let s = String(raw)
            let noParen = parenRegex.stringByReplacingMatches(
                in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: ""
            )
            let item = noParen
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: ".;:"))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !item.isEmpty, item.allSatisfy(\.isLetter) else { continue }
            // A capitalised gloss is a proper name (Jehú for H3058 «de H3068»): never a concept.
            if item.first?.isUppercase == true {
                proper = true
                continue
            }
            let w = item.precomposedStringWithCanonicalMapping.lowercased()
            if !out.contains(w) {
                out.append(w)
            }
        }
        return (out, proper)
    }

    /// «de G25» in the head of the entry (first three «;» parts): the codes it derives from.
    static func parseGlossRoots(_ plain: String) -> [String] {
        let head = plain.split(separator: ";", omittingEmptySubsequences: false).prefix(3).joined(separator: ";")
        let ns = head as NSString
        var out: [String] = []
        for m in rootRegex.matches(in: head, range: NSRange(location: 0, length: ns.length)) {
            if let code = TaggedTwin.normalize(ns.substring(with: m.range(at: 1))), !out.contains(code) {
                out.append(code)
            }
        }
        return out
    }

    /// Index of a Spanish Strong lexicon, or nil when the module is not one: entries G26 /
    /// H1293 / G1347 must carry a gloss list, ἀγάπη's (G25/G26) must be Spanish («amor»/«amar»;
    /// keeps English Strong's Plus out), and at least 1 000 codes must have glosses.
    static func buildIndex(definition: (String) -> String?, allRows: () -> [(topic: String, definition: String)]) -> StrongGlossIndex? {
        let sample = ["G26", "H1293", "G1347"].compactMap(definition).map { parseGlossTail(plain(fromHTML: $0)).glosses }
        guard sample.contains(where: { !$0.isEmpty }) else { return nil }
        let love = ["G25", "G26"].compactMap(definition).flatMap { parseGlossTail(plain(fromHTML: $0)).glosses }
        guard love.contains("amor") || love.contains("amar") else { return nil }
        var idx = StrongGlossIndex()
        for row in allRows() {
            guard let code = TaggedTwin.normalize(row.topic) else { continue }
            let p = plain(fromHTML: row.definition)
            let (g, proper) = parseGlossTail(p)
            if proper {
                idx.proper.insert(code)
            }
            if !g.isEmpty {
                idx.glosses[code] = g
            }
            for root in parseGlossRoots(p) where root != code {
                idx.derived[root, default: []].append(code)
                idx.roots[code, default: []].append(root)
            }
        }
        return idx.glosses.count >= 1000 ? idx : nil
    }

    // MARK: - Candidates

    /// Conservative nouns for a verb gloss, tried only as existing headwords:
    /// -ificar → -ificación, -izar → -ismo, -ar → -ación, -er/-ir(se) → -imiento.
    static func nominalizations(_ verb: String) -> [String] {
        var v = verb
        if v.hasSuffix("se"), v.dropLast(2).hasSuffix("r") {
            v = String(v.dropLast(2))
        }
        // A suffix whose stem is too short falls through to the next rule, as in Rust
        // (edificar: «ed» + ificar is too short, so «edific» + ar → edificación).
        func stem(_ suffix: String) -> String? {
            guard v.hasSuffix(suffix) else { return nil }
            let s = String(v.dropLast(suffix.count))
            return s.count >= 3 ? s : nil // «ser» gives nothing
        }
        if let s = stem("ificar") { return ["\(s)ificación"] }
        if let s = stem("izar") { return ["\(s)ismo"] }
        if let s = stem("ar") { return ["\(s)ación"] }
        if let s = stem("er") ?? stem("ir") { return ["\(s)imiento"] }
        return []
    }

    /// Headword candidates for `word` from its Strong family, best first (`modules.rs`
    /// `strong_bridge_candidates`): priority 0 glosses of its own code and of codes derived from
    /// it, 1 nouns of those verb glosses, 2 glosses of the codes it derives from (broader:
    /// glorificó → gloria). Only glosses that share the word's beginning (4 letters, 3 for short
    /// words) or a verb lemma of the word (pierda → perder → PERDICIÓN) count.
    static func candidates(word: String, strongs: [String], index idx: StrongGlossIndex) -> [Candidate] {
        let fw = fold(word)
        guard fw.count >= 3, let first = strongs.first else { return [] }
        // A name (Cristo, Jehová) matches its own headword or nothing: no related concepts.
        if idx.proper.contains(first) {
            return []
        }
        let codes = Array(strongs.prefix(2))
        let baseNeed = fw.count <= 4 ? 3 : 4
        // Verb lemmas of the tapped word among its own family's infinitive glosses.
        var anchors: [String] = []
        for code in codes {
            for c in [code] + (idx.derived[code] ?? []) {
                for g in idx.glosses[c] ?? [] where SpanishConjugation.isInfinitive(g) && SpanishConjugation.isForm(fw, of: g) {
                    for a in SpanishConjugation.lemmaAnchors(g) where !anchors.contains(a) {
                        anchors.append(a)
                    }
                }
            }
        }
        func shares(_ g: String, need: Int, lemmaNeed: Int) -> Int? {
            let fg = stripAccents(g)
            let cp = commonPrefix(fg, fw)
            let lcp = anchors.map { commonPrefix(fg, $0) }.max() ?? 0
            if cp >= need { return max(cp, lcp) }
            if lcp >= lemmaNeed { return lcp }
            return nil
        }
        // Glosses of derived codes on long words need 5 (reinar ↛ reina «queen»).
        let derivedNeed = fw.count >= 6 ? max(baseNeed, 5) : baseNeed
        // criado ↛ Criada, muchacho ↛ Muchacha: the same stem with the other gender ending.
        func genderFlip(_ g: String) -> Bool {
            let a = Array(stripAccents(g).trimmingSuffix("s"))
            let b = Array(fw.trimmingSuffix("s"))
            guard a.count == b.count, a.count >= 3 else { return false }
            guard zip(a, b).filter({ $0 != $1 }).count == 1 else { return false }
            return (a.last == "a" && b.last == "o") || (a.last == "o" && b.last == "a")
        }
        var cands: [(priority: Int, shared: Int, order: Int, gloss: String, code: String)] = []
        var code = ""
        func push(_ priority: Int, _ shared: Int, _ g: String) {
            guard stripAccents(g) != fw else { return } // the word itself was already looked up
            if let i = cands.firstIndex(where: { $0.gloss == g }) {
                if (priority, -shared) < (cands[i].priority, -cands[i].shared) {
                    cands[i].priority = priority
                    cands[i].shared = shared
                    cands[i].code = code
                }
            } else {
                cands.append((priority, shared, cands.count, g, code))
            }
        }
        for tapCode in codes {
            code = tapCode
            for (k, c) in ([code] + (idx.derived[code] ?? [])).enumerated() {
                let need = k == 0 ? baseNeed : derivedNeed
                for g in idx.glosses[c] ?? [] {
                    if genderFlip(g) { continue }
                    if let cp = shares(g, need: need, lemmaNeed: 4) {
                        push(0, cp, g)
                    }
                    for n in nominalizations(g) where !genderFlip(n) {
                        if let cp = shares(n, need: 7, lemmaNeed: 7) {
                            push(1, cp, n)
                        }
                    }
                }
            }
            for r in idx.roots[code] ?? [] {
                for g in idx.glosses[r] ?? [] where !genderFlip(g) {
                    if let cp = shares(g, need: max(baseNeed, 5), lemmaNeed: 5) {
                        push(2, cp, g)
                    }
                }
            }
        }
        cands.sort { ($0.priority, -$0.shared, $0.order) < ($1.priority, -$1.shared, $1.order) }
        return cands.map { Candidate(gloss: $0.gloss, priority: $0.priority, shared: $0.shared, code: $0.code) }
    }

    /// Safety bound on headword lookups per tap (each is an indexed equality query).
    static let maxLookups = 12

    /// `modules.rs` `bridge_entries`: walk the candidates best first and keep at most `limit`
    /// headwords; root glosses (priority 2) only when nothing closer matched; a later one only
    /// when it shares as many letters as the first (creó: CREACIÓN and CREADOR, but
    /// justificados: JUSTIFICACIÓN without JUSTO). `lookup` gives a gloss's headword row;
    /// `key` de-duplicates rows that two glosses reach.
    static func select<Row>(
        _ cands: [Candidate],
        limit: Int = 3,
        key: (Row) -> String,
        lookup: (String) throws -> Row?
    ) rethrows -> [(candidate: Candidate, row: Row)] {
        var out: [(candidate: Candidate, row: Row)] = []
        var seen = Set<String>()
        var firstShared: Int?
        var lookups = 0
        for c in cands {
            if out.count >= limit || (c.priority == 2 && !out.isEmpty) || lookups >= maxLookups { break }
            if let f = firstShared, c.shared < f { continue }
            lookups += 1
            guard let row = try lookup(c.gloss), seen.insert(key(row)).inserted else { continue }
            out.append((c, row))
            if firstShared == nil { firstShared = c.shared }
        }
        return out
    }

    /// A headword the bridge may use besides the exact topic: `GLOSA, SINÓNIMO[, …]` — a comma
    /// list of single words. Qualified subtopics are other articles: «Ofrenda (Iglesias
    /// Paulinas)», «PALOMA, ESTIÉRCOL DE», «DEDICACIÓN, FIESTA DE LA».
    static func isSynonymListHeadword(topic: String, gloss: String) -> Bool {
        let t = fold(topic)
        let g = stripAccents(gloss.lowercased())
        guard t.hasPrefix(g) else { return false }
        let rest = t.dropFirst(g.count).trimmingCharacters(in: .whitespaces)
        if rest.isEmpty { return true }
        guard rest.hasPrefix(",") else { return false }
        let small: Set<String> = ["de", "del", "la", "las", "el", "los", "un", "una", "y", "en"]
        return rest.dropFirst().split(separator: ",", omittingEmptySubsequences: false).allSatisfy { raw in
            let item = raw.trimmingCharacters(in: .whitespaces)
            return !item.isEmpty && item.allSatisfy(\.isLetter) && !small.contains(item)
        }
    }

    /// Is `topic` a full match for the tapped `word` (exact, `word, …`/`word (…)` headword, or
    /// its singular)? Accents count: «AMO» (master) is not a full match for «amó» (he loved),
    /// so the bridge can bring AMAR. Case does not.
    static func isFullMatch(topic: String, word: String) -> Bool {
        let t = topic.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let w = word.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !w.isEmpty else { return false }
        var forms = [w]
        // `lemma_candidates_staged` number candidates: -ces → z, -es after a consonant, -s.
        if w.hasSuffix("ces") { forms.append(String(w.dropLast(3)) + "z") }
        if w.hasSuffix("es"), let c = w.dropLast(2).last, c.isLetter, !"aeiouáéíóúü".contains(c) {
            forms.append(String(w.dropLast(2)))
        }
        if w.hasSuffix("s") { forms.append(String(w.dropLast())) }
        return forms.contains { f in
            f.count >= 2 && (t == f || t.hasPrefix(f + ",") || t.hasPrefix(f + " ("))
        }
    }
}

private extension String {
    func trimmingSuffix(_ c: Character) -> Substring {
        var s = Substring(self)
        while s.last == c { s = s.dropLast() }
        return s
    }
}

/// The library's Spanish Strong lexicon as a gloss index (built once per file, ~14 000 entries,
/// re-built when the file changes). Opens its own read-only connection, never the ModuleStore's.
/// Blocking: call off the main thread.
final class StrongGlossSource: @unchecked Sendable {
    static let shared = StrongGlossSource()

    private let lock = NSLock()
    /// Held while an index is built, so a second tap waits for it instead of building it again.
    private let buildLock = NSLock()
    /// path → (size-mtime, index or nil when the module is not a Spanish Strong lexicon)
    private var cache: [String: (sig: String, index: StrongGlossIndex?)] = [:]

    /// Memory pressure: indexes are rebuilt on the next tap.
    func clear() {
        lock.lock()
        cache = [:]
        lock.unlock()
    }

    /// .some(index or nil) when known for this file version, nil when not built yet.
    private func cached(_ path: String, _ sig: String) -> StrongGlossIndex?? {
        lock.lock()
        defer { lock.unlock() }
        guard let c = cache[path], c.sig == sig else { return nil }
        return .some(c.index)
    }

    /// Lexicons most likely to be a Spanish Strong lexicon first.
    static func ranked(_ lexicons: [ModuleInfo]) -> [ModuleInfo] {
        func score(_ m: ModuleInfo) -> Int {
            let n = (m.filename + " " + m.title).lowercased()
            var s = 0
            if n.contains("strong") { s += 4 }
            if n.contains("strong-es") || n.contains("stronges") || n.contains("strongspa")
                || n.contains("español") || n.contains("espaniol") || n.contains("espanol") || n.contains("diccionario") {
                s += 2
            }
            return s
        }
        return lexicons.filter { !$0.encrypted }.sorted { (score($0), $1.filename) > (score($1), $0.filename) }
    }

    /// The first Spanish Strong lexicon's gloss index, if the library has one.
    func index(among lexicons: [ModuleInfo]) -> StrongGlossIndex? {
        for m in Self.ranked(lexicons) {
            if let idx = index(for: m.path) {
                return idx
            }
        }
        return nil
    }

    func index(for path: String) -> StrongGlossIndex? {
        let sig = ModuleFileSignature.of(path)
        if let c = cached(path, sig) {
            return c
        }
        buildLock.lock()
        defer { buildLock.unlock() }
        if let c = cached(path, sig) {
            return c // built by the caller that held the lock
        }
        let idx = Self.build(path)
        lock.lock()
        cache[path] = (sig, idx)
        lock.unlock()
        return idx
    }

    private static func build(_ path: String) -> StrongGlossIndex? {
        guard let db = try? ModuleDatabase(path: path) else { return nil }
        return StrongBridge.buildIndex(
            definition: { code in (try? db.rawDefinition(strong: code)) ?? nil },
            allRows: { (try? db.allTopicDefinitions()) ?? [] }
        )
    }
}
