import Foundation

// MARK: - Models (desktop parity)

/// One Strong’s hit resolved from an e-Sword interlinear verse.
struct StrongHit: Codable, Equatable, Hashable, Sendable {
    var strong: String
    var spanish: String
    var greek: String
    var translit: String
    var sourceModule: String
}

/// Result of `resolveStrongs` (Bible word → Strong’s + original script).
struct ResolveStrongsResult: Codable, Equatable, Sendable {
    var word: String
    var hits: [StrongHit]
    var interlinearPath: String
    var interlinearTitle: String
    var note: String
    /// For a word without a number: what it is, and whose entry `hits` opens.
    var link: WordLink?
    /// It says nothing of the word.
    var isEmpty: Bool { hits.isEmpty && link == nil }

    static func empty(word: String, note: String) -> ResolveStrongsResult {
        ResolveStrongsResult(
            word: word,
            hits: [],
            interlinearPath: "",
            interlinearTitle: "",
            note: note
        )
    }
}

/// One Spanish gloss group parsed from interlinear markup.
struct InterlinearToken: Equatable, Hashable, Sendable {
    var spanish: String
    /// None for a word the interlinear gives no number to: it is kept for its place among the others.
    var strongs: [String]
    var greek: String
    var translit: String
    /// What the Spanish adds to this word of the original, set in grey before it («se» of «se
    /// pierda») and after it.
    var before: [String] = []
    var after: [String] = []
    /// Of a word without a number: what the interlinear says of it.
    var bare: Bare?
    /// Which words of the original it is, as the interlinear counts them.
    var places: [Int] = []
    /// Those words as it writes them, and the grammar tag of each.
    var scripts: [String] = [], tags: [String] = []
    /// Those are several words, and not one with what is written on to it.
    var isSeveral = false

    enum Bare: Equatable, Hashable, Sendable {
        /// The original has it: its letters and their grammar tags («בְּ», «PB»).
        case written([String], tags: [String])
        /// It is in the word of the original at this place («► 7», «◄ 7»).
        case inside(Int)
        /// The Spanish adds it («•»).
        case added
    }
}

// MARK: - Pure resolve pipeline

/// Bible word → Greek/Hebrew via e-Sword interlinear (same design as Asignación del Cielo desktop).
/// Pure parse/match helpers; SQLite load is supplied by the caller / ModuleStore.
enum StrongResolve {

    // MARK: Strong’s normalize

    /// `G 05463` → `G5463`. Returns nil if not H/G + digits.
    /// Only strips **leading** zeros in the number (never trailing: H0430 → H430).
    static func normalizeStrong(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
        guard let first = s.first, first == "G" || first == "H" else { return nil }
        let digits = String(s.dropFirst())
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
        var i = digits.startIndex
        while i < digits.endIndex, digits[i] == "0" {
            i = digits.index(after: i)
        }
        let core = i == digits.endIndex ? "0" : String(digits[i...])
        return "\(first)\(core)"
    }

    static func looksLikeStrongCode(_ text: String) -> Bool {
        normalizeStrong(text) != nil
    }

    /// e-Sword / analytical morphology noise — never a Spanish headword or UI label.
    /// Compact: `VqAmSM3`, `vaw3ms`, `NPDSMN`, `VtMISM2`.
    /// Dotted analytical (common in .lexi multi-lex / morph modules):
    /// `subs.pual.ptcp.u.f.sg.a`, `verb.hit.impf.p2.m.pl`, `verb.qal.perf.p3.m.sg`.
    static func isMorphologyCode(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 2 else { return false }
        if looksLikeStrongCode(t) { return false }

        // Numbered Bible books (1Jn, 2Co, 1Ti, 2Re) are letter+digit mixes and were being
        // caught by the rule below, which deleted the book name out of every reference
        // list: `<ref>1Jn 4:9-10</ref>` reached the cross-reference sheet as "4:9-10",
        // leaving it unresolvable and untappable.
        if t.first?.isNumber == true, BibleBooks.resolveBook(t) != nil { return false }

        // Dotted analytical morph (can be long — do not cap at 14)
        if isDottedAnalyticalMorph(t) { return true }

        guard t.count <= 14 else { return false }
        // Compact codes: plain Latin alphanumerics only
        guard t.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) else {
            return false
        }
        let hasDigit = t.contains(where: \.isNumber)
        let hasLetter = t.contains(where: \.isLetter)
        // Letter+digit combos in this app are always morph/tag noise (Spanish has no digits).
        if hasDigit && hasLetter { return true }

        // From here on the token has no digit, so it may be a Spanish word. Measured on the
        // interlinear and the tagged Bibles (2026-11-18): every digit-free code is plain ASCII
        // and carries capitals a word never has — «CC», «Pu», «NPDSMN», «NCcSMN», «VqAmSM» —
        // while the old rule also deleted «pie», «varón», «valle», «vacía», «Vamos», «vanidad»
        // from the Bible text and refused taps on them.
        guard t.unicodeScalars.allSatisfy({ $0.isASCII }) else { return false }
        let capitals = t.unicodeScalars.filter { $0.value >= 0x41 && $0.value <= 0x5A }.count
        let allCapitals = capitals == t.count
        let u = t.uppercased()

        // Short all-letter morph tags after `<num>`: CK, PA, Pu, CC, PL, …
        // «PR» and «AG» were on this list but in no module measured, while «Pr» (Proverbios)
        // and «Ag» (Ageo) are book abbreviations: «(Pr. 8.22-31)» lost its book.
        let shortTags: Set<String> = [
            "CK", "PA", "PU", "CC", "PL", "RB", "AC", "PC", "PD", "PF", "PG", "PI", "PO",
            "PP", "PS", "PT", "PV", "N", "V", "A", "D", "C", "P", "R", "T", "I", "S",
            "QAL", "NIF", "PIE", "PUA", "HIF", "HOF", "HIT", "PEAL", "PAEL", "APHEL",
        ]
        if shortTags.contains(u) {
            // Two letters: «CC», «Cc», «Pu» open with a capital («pu», «pa» are transliterated
            // words). Longer stem names are written in capitals («pie» is a foot).
            return t.count == 2 ? (t.unicodeScalars.first.map { $0.value >= 0x41 && $0.value <= 0x5A } ?? false) : allCapitals
        }
        // Longer morph-only codes without digits.
        if u.count >= 4, u.count <= 10 {
            // No Spanish word begins like these.
            if u.hasPrefix("NP") || u.hasPrefix("NC") || u.hasPrefix("VQ") || u.hasPrefix("VT")
                || u.hasPrefix("VP") || u.hasPrefix("RB") || u.hasPrefix("RP") {
                return true
            }
            // «VA…» is also how Spanish words begin. A code is the verb tag in capitals — V,
            // tense, voice, mood: VAAN, VAMP, VAPI — or mixed case with several capitals.
            if u.hasPrefix("VA") {
                if allCapitals {
                    let voice = t.unicodeScalars.dropFirst(2).first
                    return t.count == 4 && (voice == "A" || voice == "M" || voice == "P")
                }
                return capitals >= 2
            }
        }
        return false
    }

    /// A book abbreviation glued to its chapter and verse with dots — «Cr.1.1», «Dt.1.9»,
    /// «Sal.23.1» — as the parallel passages under a section title are written
    /// («(1 Cr.1.1–4)»). Every slot after the first is a number; a morphology tag's slots are
    /// letters («verb.hit.impf.p2.m.pl»).
    static func isDottedReference(_ raw: String) -> Bool {
        let parts = raw.split(separator: ".", omittingEmptySubsequences: true)
        guard parts.count >= 2, let head = parts.first, head.contains(where: \.isLetter) else { return false }
        return parts.dropFirst().allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
    }

    /// Dotted analytical morph tags from multi-lex / morph / OSHB-style modules.
    /// Examples:
    /// - `subs.pual.ptcp.u.f.sg.a`
    /// - `verb.hit.impf.p2.m.pl`
    /// - `nmpr.m.sg.a` (proper name — Multilexical / similar)
    /// - `ncmpa`, when written dotted as `n.m.pl.a`
    ///
    /// Structural (not a fixed head list): 3+ short alphanumeric segments separated by dots.
    static func isDottedAnalyticalMorph(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Strip trailing punctuation often glued after clean: "nmpr.m.sg.a,"
        let core = t.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}»\"'"))
        guard core.contains("."), core.count >= 5, core.count <= 48 else { return false }
        guard core.unicodeScalars.allSatisfy({
            CharacterSet.alphanumerics.contains($0) || $0 == "."
        }) else { return false }

        let parts = core.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3 else { return false }
        // «Cr.1.1», «Sal.23.1»: a book and its chapter and verse, not a morphology tag.
        guard !isDottedReference(core) else { return false }
        // No empty segments (rejects "a..b")
        guard parts.allSatisfy({ !$0.isEmpty && $0.count <= 8
            && $0.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
        }) else { return false }

        // Head: short alphabetic POS / type code (nmpr, verb, subs, prep, …)
        let head = parts[0]
        guard head.count >= 1, head.count <= 8, head.allSatisfy(\.isLetter) else { return false }

        // Tail slots are morph abbreviations — almost always very short (m, f, sg, pl, p2, a…)
        let tail = Array(parts.dropFirst())
        let shortTail = tail.filter { $0.count <= 4 }.count
        let morphSlots: Set<String> = [
            "m", "f", "c", "a", "s", "p", "u", "n", "v", "d", "i", "o", "e", "h", "b", "k", "l", "w",
            "sg", "pl", "du", "cs", "abs", "cst", "p1", "p2", "p3", "s1", "s2", "s3",
            "qal", "nif", "pie", "pua", "pual", "hif", "hof", "hit", "peal", "pael", "aphel",
            "perf", "impf", "impv", "ptcp", "part", "inf", "pass", "act", "mid", "pas",
            "wp", "we", "wa", "hap", "shap", "ap", "pr", "pp", "ps", "pc", "pd", "pf", "pg",
            "com", "det", "und", "con", "par", "pro", "suf", "pre",
        ]
        let morphy = tail.filter { morphSlots.contains($0) || $0.count <= 2 }.count

        // Known POS heads (including Multilexical / OSHB nmpr = proper name)
        let heads: Set<String> = [
            "subs", "subst", "n", "noun", "v", "verb", "adj", "adv", "prep", "conj",
            "part", "ptcp", "partc", "pron", "num", "numv", "art", "particle",
            "interj", "inj", "suffix", "pref", "prefix",
            "nmpr", "nm", "ncmp", "ncfs", "ncms", "ncfp", "ncmpa", "ncmsc", "ncfsa",
            "a", "d", "r", "t", "i", "c", "p", "s",
        ]
        if heads.contains(head) { return true }

        // Structural: most tail slots look morph-like (covers unknown heads like nmpr variants)
        if Double(morphy) / Double(max(tail.count, 1)) >= 0.6 { return true }
        if shortTail == tail.count, head.count <= 6 { return true }
        return false
    }

    /// True if the string looks like a real Spanish (or at least human) gloss, not morph.
    static func isPlausibleSpanishGloss(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 1 else { return false }
        if isMorphologyCode(t) { return false }
        if isDottedAnalyticalMorph(t) { return false }
        if looksLikeStrongCode(t) { return false }
        // Must contain a letter
        guard t.contains(where: \.isLetter) else { return false }
        // Reject pure digit strings
        if t.allSatisfy(\.isNumber) { return false }
        // Reject strings that are mostly dotted morph after strip
        if t.contains("."), isDottedAnalyticalMorph(t.replacingOccurrences(of: " ", with: "")) {
            return false
        }
        return true
    }

    // MARK: Lemma normalize + score

    /// Strip tags, decode entities, lowercase, fold Spanish accents, keep alphanumerics.
    static func normalizeLemma(_ input: String) -> String {
        var s = input
        s = stripTags(s)
        s = ESwordText.decodeAllHTMLEntities(s)
        s = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        s = s.lowercased()
        // Explicit Spanish folds (folding may keep ñ depending on locale)
        let map: [Character: Character] = [
            "á": "a", "à": "a", "ä": "a", "â": "a",
            "é": "e", "è": "e", "ë": "e", "ê": "e",
            "í": "i", "ì": "i", "ï": "i", "î": "i",
            "ó": "o", "ò": "o", "ö": "o", "ô": "o",
            "ú": "u", "ù": "u", "ü": "u", "û": "u",
            "ñ": "n",
        ]
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            if let m = map[ch] {
                out.append(m)
            } else if ch.isLetter || ch.isNumber {
                out.append(ch)
            }
        }
        return out
    }

    /// Higher is better. 0 = no match.
    /// Handles conjugation drift: deleitate ↔ deleitarás, amó ↔ amar, etc.
    static func scoreTokenMatch(word: String, spanish: String) -> Int {
        if isMorphologyCode(word) || isMorphologyCode(spanish) { return 0 }
        let a = normalizeLemma(word)
        let b = normalizeLemma(spanish)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        if a == b { return 100 }
        // A small word is no part of a longer one («de» was found in «dejó»), only of a phrase.
        let (less, more) = a.count < b.count ? (a, spanish) : (b, word)
        if SmallWords.contains(less),
           !more.split(whereSeparator: \.isWhitespace).contains(where: { normalizeLemma(String($0)) == less }) { return 0 }
        if a.hasPrefix(b) || b.hasPrefix(a) { return 80 }
        if stemMatch(a, b) { return 75 }
        // Shared prefix: deleitate / deleitaras → "deleita" (7)
        let pref = commonPrefixCount(a, b)
        if pref >= 6 { return 72 }
        if pref >= 5, min(a.count, b.count) <= pref + 4 { return 70 }
        if pref >= 4, min(a.count, b.count) <= 6 { return 65 }
        if a.contains(b) || b.contains(a) { return 50 }
        return 0
    }

    /// Longest-first so `aras` wins over `as` / `ar`.
    private static let spanishEndings: [String] = [
        "ariamos", "ariamos", "ariais", "arian", "arias", "aria",
        "aremos", "areis", "aran", "aras", "ara", "are",
        "asteis", "aron", "aste", "amos", "abas", "aban", "aba",
        "iendo", "ando", "ados", "adas", "idos", "idas", "aros",
        "ais", "eis", "ate", "ete", "ite",
        "aos", "es", "os", "as", "an", "en", "ar", "er", "ir",
    ]

    private static func stemMatch(_ a: String, _ b: String) -> Bool {
        let sa = deepStem(a)
        let sb = deepStem(b)
        guard sa.count >= 4, sb.count >= 4 else { return false }
        return sa == sb || sa.hasPrefix(sb) || sb.hasPrefix(sa)
            || commonPrefixCount(sa, sb) >= 5
    }

    private static func stripEnding(_ s: String) -> String {
        for end in spanishEndings where s.count > end.count + 3 && s.hasSuffix(end) {
            return String(s.dropLast(end.count))
        }
        return s
    }

    /// Strip up to two Spanish endings (deleitaras → deleit).
    private static func deepStem(_ s: String) -> String {
        var t = stripEnding(s)
        if t.count >= 6 {
            let t2 = stripEnding(t)
            if t2.count >= 4 { t = t2 }
        }
        // Common infinitive rebuild: stem + ar if we stripped a verb ending
        return t
    }

    private static func commonPrefixCount(_ a: String, _ b: String) -> Int {
        var n = 0
        for (ca, cb) in zip(a, b) {
            if ca != cb { break }
            n += 1
        }
        return n
    }

    // MARK: Parse interlinear markup

    /// Universal Strong-map parse for a verse:
    /// 1) iRV-style reverse interlinear (`<blu>` + `<num>` + Hebrew/Greek)
    /// 2) RV1960+ “con Strong” (`palabra <num>H123</num>`) — used when reading **plain** Reina Valera 1960
    static func parseStrongsMapTokens(_ raw: String) -> [InterlinearToken] {
        let blu = parseInterlinearTokens(raw)
        if blu.contains(where: { !$0.strongs.isEmpty }) { return blu }
        return parseWordStrongTokens(raw)
    }

    /// Parse e-Sword interlinear verse HTML into ordered Spanish gloss tokens.
    /// **Preserves raw markup** — pass Scripture as stored (do not strip tags first).
    static func parseInterlinearTokens(_ raw: String) -> [InterlinearToken] {
        guard !raw.isEmpty else { return [] }
        // Bound work on huge interlinear blobs
        let text = raw.count > 200_000 ? String(raw.prefix(200_000)) : raw

        guard let bluRe = try? NSRegularExpression(
            pattern: #"(?is)<blu>(.*?)</blu>"#,
            options: []
        ) else { return [] }

        let ns = NSRange(text.startIndex..., in: text)
        let bluMatches = bluRe.matches(in: text, options: [], range: ns)
        guard !bluMatches.isEmpty else { return [] }

        var tokens: [InterlinearToken] = []
        var prevBluEnd = text.startIndex

        for match in bluMatches {
            guard let fullRange = Range(match.range, in: text),
                  match.numberOfRanges > 1,
                  let contentRange = Range(match.range(at: 1), in: text) else { continue }

            let bluInner = String(text[contentRange])
            let spanishRaw = cleanInline(bluInner)
            let skipMarks: Set<String> = ["•", "·", "→", "←", "‒", "–", "—"]
            // iRV often marks un-translated particles/pronouns as <blu>•</blu>.
            // Keep the Strong + original script so reverse lookup (tap H859) still works;
            // Spanish can be filled later from the Strong lexicon gloss list.
            let spanish: String = {
                if spanishRaw.isEmpty || skipMarks.contains(spanishRaw) { return "" }
                if !isPlausibleSpanishGloss(spanishRaw) { return "" }
                return spanishRaw
            }()

            let before = String(text[prevBluEnd..<fullRange.lowerBound])
            let grey = greyWords(in: before)
            let ungreyed = withoutGrey(before), original = original(in: ungreyed)
            if !tokens.isEmpty { tokens[tokens.count - 1].after += grey.back }
            let strongs = collectStrongs(in: before)
            if strongs.isEmpty {
                tokens.append(InterlinearToken(
                    spanish: spanish, strongs: [], greek: "", translit: "", before: grey.on,
                    bare: bare(ungreyed, original), places: original.places, scripts: original.scripts, tags: original.tags, isSeveral: original.isSeveral
                ))
                prevBluEnd = fullRange.upperBound
                continue
            }

            // Prefer Greek/Hebrew before <blu>; if missing (particle order), peek a short window after.
            var greek = lastOriginalScript(in: before)
            if greek.isEmpty {
                let afterStart = fullRange.upperBound
                let afterEnd = text.index(afterStart, offsetBy: 120, limitedBy: text.endIndex) ?? text.endIndex
                greek = lastOriginalScript(in: String(text[afterStart..<afterEnd]))
            }
            // Keep Strong-bearing tokens even when Spanish is empty (bullet particles)
            // so reverse lookup (tap G1 / H859) still works.

            var translit = lastTranslit(in: before)
            // Never treat morphology tags as transliteration
            if isMorphologyCode(translit) { translit = "" }

            tokens.append(InterlinearToken(
                spanish: spanish,
                strongs: strongs,
                greek: greek,
                translit: translit,
                before: grey.on,
                places: original.places,
                scripts: original.scripts,
                tags: original.tags,
                isSeveral: original.isSeveral
            ))
            prevBluEnd = fullRange.upperBound
        }
        if !tokens.isEmpty { tokens[tokens.count - 1].after += greyWords(in: String(text[prevBluEnd...])).back }
        return tokens
    }

    private static let greyWord = try? NSRegularExpression(
        pattern: #"(?i)<(grk|heb)>\s*([→←])\s*</\1>\s*<span[^>]*#C0C0C0[^>]*>([^<]*)</span>"#
    )

    /// The words an interlinear sets in grey, by the way their arrow points: `back` to the word of
    /// the original before them («aquel ← que»), or `on` to the next («→ para ἵνα que»).
    private static func greyWords(in chunk: String) -> (back: [String], on: [String]) {
        guard chunk.contains("#C0C0C0"), let greyWord else { return ([], []) }
        let text = chunk as NSString
        var out: (back: [String], on: [String]) = ([], [])
        for match in greyWord.matches(in: chunk, range: NSRange(location: 0, length: text.length)) {
            let word = cleanInline(text.substring(with: match.range(at: 3)))
            guard !word.isEmpty else { continue }
            if text.substring(with: match.range(at: 2)) == "←" { out.back.append(word) } else { out.on.append(word) }
        }
        return out
    }

    private static let pointer = try? NSRegularExpression(pattern: #"(?i)<(grk|heb)>\s*[►◄]\s*(\d*)\s*</\1>\s*(\d*)"#)
    private static let written = try? NSRegularExpression(pattern: #"(?i)<(grk|heb)>([^<]*)</\1>\s*(\d*)"#)
    /// («<sup> PB</sup>», or after its number: «<num>H853</num>:VqAsPM2, PA, RBSC1».)
    private static let grammar = try? NSRegularExpression(pattern: #"(?i)(?:<sup>|</num>:)([^<]*)"#)

    /// What stands before the Spanish of a word without a number: its Hebrew and grammar, the place
    /// of the word it is in, or neither.
    private static func bare(_ text: NSString, _ original: Original) -> InterlinearToken.Bare {
        if let match = pointer?.firstMatch(in: text as String, range: NSRange(location: 0, length: text.length)),
           let place = Int(text.substring(with: match.range(at: 2))) ?? Int(text.substring(with: match.range(at: 3))) {
            return .inside(place)
        }
        return original.scripts.isEmpty ? .added : .written(original.scripts, tags: original.tags)
    }

    /// The original's letters, the grammar tag of each, and which of its words they are, as the
    /// interlinear counts them: after each in Hebrew («<heb>רֵאשִׁית</heb>2»), inside in Greek («τῷ21 πατρὶ22»).
    private struct Original {
        var scripts: [String] = [], tags: [String] = [], places: [Int] = []

        /// Whether that is more than one word: «τοῦ7 Θεοῦ8», בְּנֵי נֹחַ; and not בְּרֵאשִׁית, a word and its prefix.
        var isSeveral: Bool {
            let words = scripts.enumerated().map { i, script -> Int in
                if scripts.count == tags.count, HebrewParticle.isPiece(script, tag: tags[i]) { return 0 }
                return script.split { $0.isWhitespace || $0 == "\u{05BE}" }.count
            }
            return words.reduce(0, +) > 1
        }
    }

    private static func original(in text: NSString) -> Original {
        let whole = NSRange(location: 0, length: text.length)
        var out = Original()
        for match in written?.matches(in: text as String, range: whole) ?? [] {
            let word = text.substring(with: match.range(at: 2))
            guard !word.contains(where: { "►◄".contains($0) }) else { continue }
            out.places += (word + " " + text.substring(with: match.range(at: 3))).split { !$0.isASCII || !$0.isNumber }.compactMap { Int($0) }
            let letters = word.trimmingCharacters(in: CharacterSet.whitespaces.union(.decimalDigits))
            if letters.unicodeScalars.contains(where: { (0x0590...0x05FF).contains($0.value) || (0x0370...0x03FF).contains($0.value) || (0x1F00...0x1FFF).contains($0.value) }) {
                out.scripts.append(letters)
            }
        }
        out.tags = (grammar?.matches(in: text as String, range: whole) ?? []).flatMap {
            text.substring(with: $0.range(at: 1)).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }.filter { !$0.isEmpty }
        return out
    }

    private static func withoutGrey(_ chunk: String) -> NSString {
        guard chunk.contains("#C0C0C0"), let greyWord else { return chunk as NSString }
        return greyWord.stringByReplacingMatches(in: chunk, range: NSRange(location: 0, length: (chunk as NSString).length), withTemplate: " ") as NSString
    }

    /// The very word that was tapped, as an interlinear has it where it is `lined` up. Without a
    /// number if it has none there; nil if it has no such word.
    static func tapped(_ word: String, at index: Int, _ lined: [Int: Lined], in tokens: [InterlinearToken]) -> InterlinearToken? {
        lined[index].map { named(word, tokens[$0.token]) }
    }

    /// The word of the original that `word` is set in grey beside, for a word the interlinear does
    /// not have by itself: that one always goes first. None if there are several.
    static func adding(_ word: String, in tokens: [InterlinearToken]) -> [InterlinearToken] {
        let wanted = normalizeLemma(word)
        let beside = tokens.filter { !$0.strongs.isEmpty && ($0.before + $0.after).contains { normalizeLemma($0) == wanted } }
        return Set(beside.map(\.strongs)).count == 1 ? [named(word, beside[0])] : []
    }

    private static func named(_ word: String, _ token: InterlinearToken) -> InterlinearToken {
        InterlinearToken(spanish: word, strongs: token.strongs, greek: token.greek, translit: token.translit)
    }

    /// Parse **RV1960 con números Strong** (and similar) verse text:
    /// `Deléitate <num>H6026</num> … Jehová, <num>H3068</num> … corazón. <num>H3820</num>`
    ///
    /// This is the silent map for **plain** Reina Valera 1960 reading (no tags on the reading Bible).
    /// Each `<num>H/G…</num>` is paired with the last Spanish word before it.
    static func parseWordStrongTokens(_ raw: String) -> [InterlinearToken] {
        guard !raw.isEmpty else { return [] }
        // Grammar codes stand between a word and its number («en <tvm>P</tvm> <num>G1519</num>»):
        // read as the word, «para» was found in that «P». Some copies raise every tag (`<sup>`), and
        // numbers from H9000 are those of a prefix or an ending.
        let text = (raw.count > 200_000 ? String(raw.prefix(200_000)) : raw)
            .replacingOccurrences(of: #"(?i)<tvm>[^<]*</tvm>|</?sup\s*>|<num>\s*H9\d{3}\s*</num>"#, with: " ", options: .regularExpression)

        guard let numRe = try? NSRegularExpression(
            pattern: #"(?i)<num>\s*([HG]\s*\d+)\s*</num>"#,
            options: []
        ) else { return [] }

        let ns = NSRange(text.startIndex..., in: text)
        let matches = numRe.matches(in: text, options: [], range: ns)
        guard !matches.isEmpty else { return [] }

        let hasGrammar = hasGrammarAfterNumbers(text)

        var tokens: [InterlinearToken] = []
        var prevEnd = text.startIndex
        /// The number before this one was taken: one right after it is the same word's.
        var isTaken = false

        for match in matches {
            guard let fullRange = Range(match.range, in: text),
                  match.numberOfRanges > 1,
                  let codeRange = Range(match.range(at: 1), in: text),
                  let code = normalizeStrong(String(text[codeRange])) else { continue }

            let before = String(text[prevEnd..<fullRange.lowerBound])
            prevEnd = fullRange.upperBound
            if before.allSatisfy(\.isWhitespace) {
                if isTaken { tokens[tokens.count - 1].strongs.append(code) }
                continue
            }
            // «te envío, <num>H595</num> RFSC1, VqAvSM-S <num>H7971</num>»: in the verse, but no word says of which it is.
            let isWithoutWord = hasGrammar && isGrammar(before)
            let spanish = isWithoutWord ? "" : lastSpanishWord(in: before)
            isTaken = isWithoutWord || isPlausibleSpanishGloss(spanish)
            guard isTaken else { continue }

            tokens.append(InterlinearToken(
                spanish: spanish,
                strongs: [code],
                greek: "",
                translit: ""
            ))
        }
        return tokens
    }

    /// «RV1960+» writes the grammar after the number («en <num>H125</num> PB <num>H7146</num>»): «casa»,
    /// «cierto» and «sucedió» were found in its «CA», «CI» and «S».
    static func hasGrammarAfterNumbers(_ raw: String) -> Bool {
        let after = afterNumber?.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) ?? []
        return 2 * after.count { $0.range(at: 1).location != NSNotFound } > after.count
    }

    /// What follows a number, if it is text; 1 if it is a code.
    private static let afterNumber = try? NSRegularExpression(pattern: #"</num>\s*(?:((?:[B-DF-NP-XZ]|[A-Z][A-Za-z]?[A-Z0-9][A-Za-z0-9]*)(?![\p{L}\p{N}]))|[^<\s])"#)

    /// Nothing but codes, with commas, or the «•» of a word that was left untranslated.
    private static func isGrammar(_ chunk: String) -> Bool {
        let words = chunk.split { !$0.isLetter && !$0.isNumber && $0 != "-" }.filter { $0.contains(where: \.isLetter) }
        return words.allSatisfy { word in
            word.unicodeScalars.allSatisfy(\.isASCII) && word.first!.isUppercase
                && (word.count == 1 && !"AEOY".contains(word.first!) || word.dropFirst().contains { $0.isUppercase || $0.isNumber } || isMorphologyCode(String(word)))
        }
    }

    /// Last plausible Spanish word in a chunk (skips morphology codes, bare punctuation).
    private static func lastSpanishWord(in chunk: String) -> String {
        let cleaned = cleanInline(chunk)
        guard !cleaned.isEmpty else { return "" }

        // Prefer Unicode letter runs (handles á é í ó ú ñ)
        guard let wordRe = try? NSRegularExpression(
            pattern: #"[\p{L}][\p{L}\p{M}'’\-]{0,40}"#,
            options: []
        ) else { return "" }

        let ns = NSRange(cleaned.startIndex..., in: cleaned)
        var last = ""
        wordRe.enumerateMatches(in: cleaned, options: [], range: ns) { match, _, _ in
            guard let match, let r = Range(match.range, in: cleaned) else { return }
            let w = String(cleaned[r])
            guard isPlausibleSpanishGloss(w) else { return }
            last = w
        }
        return last
    }

    private static func cleanInline(_ s: String) -> String {
        var t = stripTags(s)
        t = ESwordText.decodeAllHTMLEntities(t)
        t = t.replacingOccurrences(of: "\u{00A0}", with: " ")
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        // e-Sword often glues punctuation into blu: «mundo,» «Hijo»
        let trail: Set<Character> = [".", ",", ";", ":", "!", "?", "»", "«", "\"", "'", "”", "“"]
        while let last = t.last, trail.contains(last) {
            t.removeLast()
        }
        while let first = t.first, trail.contains(first) {
            t.removeFirst()
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripTags(_ s: String) -> String {
        guard let re = try? NSRegularExpression(pattern: #"(?is)<[^>]+>"#, options: []) else {
            return s
        }
        let ns = NSRange(s.startIndex..., in: s)
        return re.stringByReplacingMatches(in: s, options: [], range: ns, withTemplate: " ")
    }

    private static func collectStrongs(in before: String) -> [String] {
        guard let re = try? NSRegularExpression(
            pattern: #"(?i)<num>\s*([HG]\s*\d+)\s*</num>"#,
            options: []
        ) else { return [] }
        let ns = NSRange(before.startIndex..., in: before)
        var out: [String] = []
        re.enumerateMatches(in: before, options: [], range: ns) { match, _, _ in
            guard let match, match.numberOfRanges > 1,
                  let r = Range(match.range(at: 1), in: before),
                  let code = normalizeStrong(String(before[r])) else { return }
            if !out.contains(code) { out.append(code) }
        }
        return out
    }

    /// Last `<grk>` or `<heb>` in the chunk, without the order digits (`τὸν4 Ἀμιναδάβ5` → `τὸν Ἀμιναδάβ`).
    private static func lastOriginalScript(in before: String) -> String {
        guard let re = try? NSRegularExpression(
            pattern: #"(?is)<(?:grk|heb)(?:\s[^>]*)?>(.*?)</(?:grk|heb)>([^<]*)"#,
            options: []
        ) else { return "" }
        let ns = NSRange(before.startIndex..., in: before)
        var last = ""
        re.enumerateMatches(in: before, options: [], range: ns) { match, _, _ in
            guard let match, match.numberOfRanges > 1,
                  let r = Range(match.range(at: 1), in: before), let sounds = Range(match.range(at: 2), in: before) else { return }
            var inner = cleanInline(String(before[r]))
            inner.removeAll(where: \.isNumber)
            last = ModuleTextRepair.restoreGreekCapitals(inner.trimmingCharacters(in: .whitespacesAndNewlines), sounds: before[sounds])
        }
        return last
    }

    /// Last pure Latin transliteration word after the last original-script close tag and before first `<num>`.
    private static func lastTranslit(in before: String) -> String {
        // Work on the segment after the last </grk> or </heb>
        var segment = before
        if let re = try? NSRegularExpression(
            pattern: #"(?is)</(?:grk|heb)>"#,
            options: []
        ) {
            let ns = NSRange(before.startIndex..., in: before)
            let matches = re.matches(in: before, options: [], range: ns)
            if let last = matches.last, let r = Range(last.range, in: before) {
                segment = String(before[r.upperBound...])
            }
        }
        // Cut at first <num>
        if let numRange = segment.range(of: #"(?i)<num>"#, options: .regularExpression) {
            segment = String(segment[..<numRange.lowerBound])
        }
        // Latin words: ascii letters + accents common in translit (ô ê â etc.) + hyphen
        guard let wordRe = try? NSRegularExpression(
            pattern: #"[A-Za-zÀ-ÖØ-öø-ÿĀ-žÔôÊêÂâĪīŪūĒēŌō\-']{2,}"#,
            options: []
        ) else { return "" }
        let ns = NSRange(segment.startIndex..., in: segment)
        var last = ""
        wordRe.enumerateMatches(in: segment, options: [], range: ns) { match, _, _ in
            guard let match, let r = Range(match.range, in: segment) else { return }
            let w = String(segment[r])
            // Skip morphology-like ALLCAPS+digits leftovers
            if w.count <= 8, w.uppercased() == w, w.contains(where: \.isNumber) { return }
            last = w
        }
        return last
    }

    // MARK: Choose tokens for a tapped word

    /// Score one surface form against all interlinear glosses.
    static func chooseTokens(
        word: String,
        wordIndex: Int?,
        tokens: [InterlinearToken]
    ) -> [InterlinearToken] {
        chooseTokens(probes: [word], wordIndex: wordIndex, tokens: tokens)
    }

    /// Try several surface forms (the word itself first, folded, stems) — plain RV1960 vs iRV glosses.
    /// `isTyped`: by the reader, who may have left an accent out, or put one too many.
    static func chooseTokens(
        probes: [String],
        wordIndex: Int?,
        tokens: [InterlinearToken],
        isTyped: Bool = false
    ) -> [InterlinearToken] {
        guard !tokens.isEmpty else { return [] }

        var bestScore = 0
        var scored: [(Int, Int, InterlinearToken)] = [] // score, index, token

        let bare = probes.first.map(normalizeLemma) ?? ""
        for (i, tok) in tokens.enumerated() {
            let sc = score(probes, bare, tok.spanish, isTyped: isTyped)
            if sc > 0 {
                scored.append((sc, i, tok))
                bestScore = max(bestScore, sc)
            }
        }

        if !scored.isEmpty {
            let tied = scored.filter { $0.0 == bestScore }.map { ($0.1, $0.2) }
            // Prefer exact/high matches. wordIndex is the index among **interlinear** tokens
            // (not plain-RV reading words). Only use it to break ties when it matches a
            // token index that scored, never as an index into the tied list.
            if let wi = wordIndex, wi >= 0 {
                if let hit = tied.first(where: { $0.0 == wi }) {
                    return [hit.1]
                }
            }
            return tied.map(\.1)
        }

        // No text match: do **not** fall back to tokens[wordIndex].
        // Plain RV1960 word indices do not align with interlinear token streams;
        // positional fallback produced wrong Strong codes (e.g. tap “mundo” → unrelated G#).
        return []
    }

    /// How well a word of a map fits the tapped one, the first of `probes`: 100 for that very word, 0 where it may be another.
    /// `bare`: the tapped one without accents.
    private static func score(_ probes: [String], _ bare: String, _ spanish: String, isTyped: Bool) -> Int {
        guard let word = probes.first, !bare.isEmpty, !isMorphologyCode(word), !isMorphologyCode(spanish) else { return 0 }
        func isWritten(as other: String) -> Bool {
            func letters(_ s: String) -> String { s.lowercased().precomposedStringWithCanonicalMapping.filter { $0.isLetter || $0.isNumber } }
            return letters(word) == letters(other)
        }
        let isToldByAccent = !isTyped && toldByAccent.contains(bare)
        if normalizeLemma(spanish) == bare { return isWritten(as: spanish) ? 100 : isToldByAccent ? 0 : 95 }
        // «el» is no part of «él dijo».
        let parts = spanish.split(whereSeparator: \.isWhitespace).map(String.init).filter { !isToldByAccent || normalizeLemma($0) != bare || isWritten(as: $0) }
        // One of a phrase («misericordia» in «hacer misericordia»).
        if !SmallWords.contains(bare), parts.contains(where: { normalizeLemma($0) == bare }) { return 90 }
        // Require a real lexical match — low scores on short common words are noise.
        let like = probes.map { scoreTokenMatch(word: $0, spanish: spanish) }.max() ?? 0
        return like >= 70 && parts.contains { mayBe(word, bare, $0) } ? like : 0
    }

    /// Small words that are two, and only the accent tells which: «él», «el».
    private static let toldByAccent: Set = ["aun", "como", "cual", "cuales", "cuando", "de", "donde", "el", "mas", "que", "quien", "quienes", "se", "si", "te"]

    /// Whether a word that only begins like the tapped one may be a form of it. «Sal» is none of «salas», nor «pueblo» of «pues».
    private static func mayBe(_ word: String, _ bare: String, _ other: String) -> Bool {
        let there = normalizeLemma(other)
        if there == bare { return true }
        let (less, more) = bare.count < there.count ? (bare, there) : (there, bare)
        guard SmallWords.contains(bare) == SmallWords.contains(there), others[less] != more else { return false }
        if commonPrefixCount(bare, there) >= 4 || more == less + "s" || more == less + "es" { return true }
        // A name written in another way: «Súa», «Súaj».
        if word.first?.isUppercase == true, other.first?.isUppercase == true, more.dropLast() == less { return true }
        return !Set(SpanishConjugation.infinitives(of: word)).isDisjoint(with: SpanishConjugation.infinitives(of: other))
    }

    /// What looks like a form of a word and is another one.
    private static let others = ["dio": "dios", "toda": "todavia", "cama": "camara"]

    // MARK: Candidate interlinear ranking

    /// Score a Bible module as a **silent Strong map** (higher = better).
    /// Plain RV1960 (no Strong tags) scores 0 — not a map.
    /// RV1960+ / con Strong / iRV are preferred maps while the user **reads** plain RV1960.
    static func interlinearCandidateScore(
        title: String,
        filename: String,
        abbreviation: String,
        hasStrongs: Bool
    ) -> Int {
        let hay = (title + " " + filename + " " + abbreviation).lowercased()
        let isInter = hay.contains("interlineal") || hay.contains("interlinear")
        let isIRV = hay.contains("irv")
        let hasPlus = hay.contains("+") || hay.contains("plus")
        let hasStrongWord = hay.contains("strong") || hay.contains("con_strong") || hay.contains("con strong")
        let isGreek = hay.contains("griego") || hay.contains("greek")
        let isHebrew = hay.contains("hebreo") || hay.contains("hebrew") || hay.contains("tanach")
        // Plain “Reina Valera 1960” without Strong/interlinear must never be a map candidate
        let isPlainOnly = (hay.contains("rv1960") || hay.contains("reina"))
            && hay.contains("1960")
            && !isInter && !isIRV && !hasPlus && !hasStrongWord && !hasStrongs
        if isPlainOnly { return 0 }

        // Core signal required
        let core = isInter || isIRV || hasPlus || hasStrongWord || isGreek || isHebrew || hasStrongs
        guard core else { return 0 }

        var score = 0
        // RV1960+ “con Strong” matches plain RV Spanish word-for-word — best silent map
        if hasPlus && (hay.contains("1960") || hay.contains("rv")) { score += 55 }
        if hasStrongWord && hay.contains("1960") { score += 45 }
        if isInter { score += 50 }
        if isIRV { score += 40 }
        if hasPlus { score += 15 }
        if hasStrongWord { score += 20 }
        if hay.contains("1960") || isIRV { score += 30 }
        if isGreek { score += 10 }
        if isHebrew { score += 5 }
        if hasStrongs { score += 8 }
        return max(score, 4)
    }

    static func rankedInterlinearModules(_ modules: [ModuleInfo]) -> [ModuleInfo] {
        modules
            .filter { $0.kind == .bible && !$0.encrypted }
            .map { mod -> (Int, ModuleInfo) in
                let s = interlinearCandidateScore(
                    title: mod.title,
                    filename: mod.filename,
                    abbreviation: mod.abbreviation,
                    hasStrongs: mod.hasStrongs
                )
                return (s, mod)
            }
            .filter { $0.0 > 0 }
            .sorted { $0.0 > $1.0 }
            .map(\.1)
    }

    /// True when raw Scripture can map Spanish → Strong (iRV blu **or** RV1960+ word+num).
    static func looksLikeInterlinearScripture(_ raw: String) -> Bool {
        let sample = raw.prefix(4_000)
        let hasNum = sample.range(of: #"(?i)<num>\s*[HG]"#, options: .regularExpression) != nil
        let hasBlu = sample.range(of: #"(?i)<blu>"#, options: .regularExpression) != nil
        return hasNum || hasBlu
    }

    // MARK: Resolve (pure when verse raw is provided)

    /// Direct Strong’s code typed/tapped — no interlinear open.
    static func resolveDirectStrong(_ word: String) -> ResolveStrongsResult? {
        guard let code = normalizeStrong(word) else { return nil }
        return ResolveStrongsResult(
            word: word,
            hits: [
                StrongHit(
                    strong: code,
                    spanish: "",
                    greek: "",
                    translit: "",
                    sourceModule: ""
                ),
            ],
            interlinearPath: "",
            interlinearTitle: "",
            note: "código Strong’s directo"
        )
    }

    /// Interlinear tokens whose Strong list includes `code` (H/G, any zero-padding).
    static func tokensMatchingStrong(_ code: String, in tokens: [InterlinearToken]) -> [InterlinearToken] {
        guard let target = normalizeStrong(code) else { return [] }
        return tokens.filter { tok in
            tok.strongs.contains { normalizeStrong($0) == target }
        }
    }

    /// Strong code → Spanish gloss + original script from already-parsed interlinear tokens.
    /// Universal path when the user taps a Strong chip (not a Spanish surface form).
    static func resolveFromStrongCode(
        code: String,
        tokens: [InterlinearToken],
        interlinearPath: String,
        interlinearTitle: String
    ) -> ResolveStrongsResult {
        guard let norm = normalizeStrong(code) else {
            return .empty(word: code, note: "Código Strong’s no válido.")
        }
        let matched = tokensMatchingStrong(norm, in: tokens)
        guard !matched.isEmpty else {
            return ResolveStrongsResult(
                word: norm,
                hits: [
                    StrongHit(
                        strong: norm,
                        spanish: "",
                        greek: "",
                        translit: "",
                        sourceModule: interlinearTitle
                    ),
                ],
                interlinearPath: interlinearPath,
                interlinearTitle: interlinearTitle,
                note: "Strong \(norm) no aparece en el interlineal de este versículo."
            )
        }

        var hits: [StrongHit] = []
        var seenKey = Set<String>()
        for tok in matched {
            let spanish = isPlausibleSpanishGloss(tok.spanish) ? tok.spanish : ""
            let key = "\(norm)|\(spanish)|\(tok.greek)|\(tok.translit)"
            guard !seenKey.contains(key) else { continue }
            seenKey.insert(key)
            hits.append(StrongHit(
                strong: norm,
                spanish: spanish,
                greek: tok.greek,
                translit: isMorphologyCode(tok.translit) ? "" : tok.translit,
                sourceModule: interlinearTitle
            ))
        }
        // Prefer hits that actually have Spanish over bullet-only glosses
        hits.sort { a, b in
            let as_ = isPlausibleSpanishGloss(a.spanish) ? 1 : 0
            let bs = isPlausibleSpanishGloss(b.spanish) ? 1 : 0
            if as_ != bs { return as_ > bs }
            return !a.greek.isEmpty && b.greek.isEmpty
        }
        return ResolveStrongsResult(
            word: hits.first(where: { isPlausibleSpanishGloss($0.spanish) })?.spanish ?? norm,
            hits: hits,
            interlinearPath: interlinearPath,
            interlinearTitle: interlinearTitle,
            note: ""
        )
    }

    // MARK: Lexicon definition helpers (Strong dictionary plain text)

    /// RV1960 Spanish glosses at the end of a Strong dictionary article
    /// (e.g. `…: tú, vosotros.` or `…: burlarse, deleitar, delicadeza.`).
    static func extractSpanishGlossesFromLexiconPlain(_ plain: String) -> [String] {
        let text = plain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }

        // The list after the last colon (classic Strong layout). An entry without any colon is looked
        // through as a whole, if it is short: in an article the pieces are only parts of sentences.
        let candidates = text.contains(":") ? GlossList.closing(text) ?? [] : text.count <= 400 ? GlossList.pieces(text) : []

        var out: [String] = []
        var seen = Set<String>()
        for c in candidates {
            let t = c.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isPlausibleSpanishGloss(t) else { continue }
            // Skip long definition phrases
            guard t.count <= 40, !t.contains(" i.e"), !t.contains("figurativ") else { continue }
            // A gloss is Spanish. Modules that mark no gloss run fall back to this
            // scraper, and without these two rules the article's opening line
            // ("μονογενής monogenés de G3441 y G1096") was offered as a translation —
            // which then also overflowed the chip row.
            guard !t.contains(where: { ch in
                ch.unicodeScalars.contains { s in
                    let v = s.value
                    return (v >= 0x0590 && v <= 0x05FF) || (v >= 0xFB1D && v <= 0xFB4F)
                        || (v >= 0x0370 && v <= 0x03FF) || (v >= 0x1F00 && v <= 0x1FFF)
                }
            }) else { continue }
            guard t.range(of: #"\b[HG]\d{1,5}\b"#, options: .regularExpression) == nil else { continue }
            guard !t.lowercased().hasPrefix("i.e") else { continue }
            // Prefer words that are mostly letters (and spaces/hyphens)
            let letters = t.filter(\.isLetter).count
            guard letters >= 2, Double(letters) / Double(max(t.count, 1)) >= 0.55 else { continue }
            let key = normalizeLemma(t)
            guard !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            out.append(t)
            if out.count >= 8 { break }
        }
        return out
    }

    /// First Hebrew or Greek run in a lexicon article (the lemma headword).
    static func extractOriginalHeadwordFromLexiconPlain(_ plain: String) -> String? {
        let text = plain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // IMPORTANT: use normal (not raw) strings so \u{…} expands for NSRegularExpression.
        // Whichever comes first: a Greek entry can quote a Hebrew word further on. The Greek with the
        // accents that are written apart (without them «βρώσιμος» was cut to «βρω»), and all of a
        // compound that is printed in parts («ἀνα-λύω»).
        if let re = try? NSRegularExpression(
            pattern: "[\u{0590}-\u{05FF}\u{FB1D}-\u{FB4F}]{2,}|[\u{0370}-\u{03FF}\u{1F00}-\u{1FFF}][\u{0300}-\u{036F}\u{0370}-\u{03FF}\u{1F00}-\u{1FFF}]+(?: ?- ?[\u{0300}-\u{036F}\u{0370}-\u{03FF}\u{1F00}-\u{1FFF}]+)*",
            options: []
        ) {
            let ns = NSRange(text.startIndex..., in: text)
            if let m = re.firstMatch(in: text, options: [], range: ns),
               let r = Range(m.range, in: text) {
                let word = text[r].replacingOccurrences(of: " ?- ?", with: "-", options: .regularExpression)
                // A word has one accent: «ἀγενής -ές» is one and its other ending.
                let accents = word.decomposedStringWithCanonicalMapping.unicodeScalars.count { ["\u{0300}", "\u{0301}", "\u{0342}"].contains($0) }
                return accents > 1 ? String(word.prefix { $0 != "-" }) : word
            }
        }
        return nil
    }

    /// Pronunciation for **any** lexicon module, from its plain text: the Latin word beside the lemma,
    /// as in `leb ( לֵב , H3820 )`, `לֵב leb forma de…` or `ἀγαπάω (agapaō)`. Only one that sounds like
    /// it: many entries give none, and go on with «fut.», «LXX» or what the word means.
    static func extractTranslitFromLexiconPlain(_ plain: String) -> String? {
        let text = plain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lemma = firstScriptRunRange(in: text) else { return nil }
        /// The Latin pieces, but for the book of a reference: a short one with a capital, before a number.
        func latin(_ part: Substring) -> [String] {
            part.split { !($0.isLetter && !isHebrewOrGreekScalar($0)) && !"-'’‘‛`@ʾʿʻ∙".contains($0) }.filter { piece in
                piece.count > 3 || piece.first?.isUppercase == false
                    || text[piece.endIndex...].first(where: { !" .".contains($0) })?.isNumber != true
            }.map(String.init)
        }
        func words(_ part: Substring) -> [String] { latin(part).filter { $0.count > 1 } }

        var candidates: [String] = []
        let before = text[..<lemma.lowerBound].suffix(60)
        if let open = before.lastIndex(where: { !$0.isWhitespace }), before[open] == "(" {
            candidates += words(before[..<open]).suffix(1)
        }
        let after = text[lemma.upperBound...].prefix(80)
        if let open = after.firstIndex(of: "("), latin(after[..<open]).isEmpty {
            // Swanson sets some in pieces, and a silent letter in brackets of its own: `( rō(ʾ) š)`.
            var depth = 0
            candidates.append(latin(after[open...].prefix { c in
                depth += c == "(" ? 1 : c == ")" ? -1 : 0
                return depth > 0
            }).joined())
        }
        let next = words(after)
        candidates.append(next.prefix(2).joined(separator: " ")) // «Beit El»
        return Pronunciation.first(of: candidates + next, like: String(text[lemma]))
    }

    private static func isScholarlyEditionTag(_ lower: String) -> Bool {
        let tags: Set<String> = [
            "lxx", "sept", "septuagint", "septuaginta", "mt", "bhs", "bhk", "bhq",
            "dss", "qere", "ketiv", "ktiv", "na", "na28", "ubs", "wh", "tr", "byz",
            "tvm", "bdb", "thayer", "ditat", "twot", "tdnt", "dblhebr", "dbl",
        ]
        return tags.contains(lower)
    }

    private static func firstScriptRunRange(in text: String) -> Range<String.Index>? {
        var i = text.startIndex
        var start: String.Index?
        while i < text.endIndex {
            if isHebrewOrGreekScalar(text[i]) {
                if start == nil { start = i }
            } else if let s = start {
                return s..<i
            }
            i = text.index(after: i)
        }
        if let s = start { return s..<text.endIndex }
        return nil
    }

    private static func isHebrewOrGreekScalar(_ ch: Character) -> Bool {
        ch.unicodeScalars.contains { sc in
            let v = sc.value
            return (v >= 0x0590 && v <= 0x05FF)
                || (v >= 0x0370 && v <= 0x03FF)
                || (v >= 0x1F00 && v <= 0x1FFF)
                || (v >= 0xFB1D && v <= 0xFB4F)
        }
    }

    private static func containsHebrewOrGreek(_ s: String) -> Bool {
        s.contains { isHebrewOrGreekScalar($0) }
    }

    /// True Latin-letter **pronunciation** (leb, al, agapao, Yejová).
    /// Never Spanish gloss, English gloss, or Bible book scraps from refs like `( Eze 4:18 )`.
    static func isPlausibleTranslitToken(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}\"«»“”"))
        guard t.count >= 2, t.count <= 24 else { return false }
        if looksLikeStrongCode(t) { return false }
        if isMorphologyCode(t) || isDottedAnalyticalMorph(t) { return false }
        if containsHebrewOrGreek(t) { return false }

        let lower = t.lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))

        // Bible book abbreviations from verse refs in Chávez / Tuggy / etc. (NOT pronunciation)
        // e.g. Eze, Jer, Gen, 2Re → "Re", Mat, Hch…
        if isBibleBookAbbreviationToken(lower) { return false }
        if BibleBooks.resolveBook(t) != nil || BibleBooks.resolveBook(lower) != nil {
            return false
        }

        // Scholarly edition / text-critical tags (Strong+, BDB, Thayer…) — NOT pronunciation
        if isScholarlyEditionTag(lower) { return false }
        let moreTags: Set<String> = [
            "ub", "str", "strongs", "gk", "hb", "heb", "grk", "gr", "ar", "aram",
            "nm", "nf", "mpl", "fpl", "msg", "fsg",
        ]
        if moreTags.contains(lower) { return false }

        // Hard reject — fake “pronunciations” we actually showed in the UI
        let banned: Set<String> = [
            "transliteration", "transliteracion", "transliteración", "translit", "transliterate",
            "figurativamente", "figurative", "figuratively", "figurat", "ampliamente", "widely",
            "similarly", "similarmente", "tambien", "también", "however", "sinembargo",
            "corazon", "corazón", "heart", "mind", "love", "mente", "voluntad", "sentimientos",
            "forma", "form", "used", "usado", "usada", "compare", "comparar", "compárese",
            "diccionario", "strong", "swanson", "tuggy", "vine", "chavez", "chavez",
            "lo", "la", "los", "las", "de", "del", "en", "un", "una", "por", "para",
            "con", "que", "como", "sobre", "desde", "hasta", "plural", "singular", "el",
            "nombre", "name", "auto", "existente", "eterno", "nacional", "centro", "center",
            "corazon", "vitalidad", "motivaciones", "intenciones", "pensamientos",
            "probably", "probable", "origin", "origem", "foreign", "estrangeira",
        ]
        if banned.contains(lower) { return false }
        if lower.hasPrefix("translit") { return false }
        if lower.hasPrefix("figura") { return false }
        if lower.hasSuffix("mente") || lower.hasSuffix("cion") || lower.hasSuffix("tion")
            || lower.hasSuffix("amente") || lower.hasSuffix("ively")
            || lower.hasSuffix("ingly") || lower.hasSuffix("acion") {
            return false
        }

        let ok = t.unicodeScalars.filter {
            CharacterSet.letters.contains($0) || $0 == "-" || $0 == "'" || $0 == "’"
                || $0 == "ʻ" || $0 == "ʾ" || $0 == "ʿ"
        }.count
        guard Double(ok) / Double(max(t.count, 1)) >= 0.9 else { return false }

        // Compact scholarly forms only (leb, lebab, yehovah, agapao…)
        if t.count > 16 { return false }

        // 2-letter Hebrew preposition / particle translits only (not "Re", "Ez", "Jn")
        if t.count == 2 {
            let hebp: Set<String> = [
                "al", "el", "im", "et", "ki", "lo", "li", "ba", "be", "le", "mi", "ka",
                "hu", "hi", "an", "od", "ad", "or", "oy", "ei", "av", "iv",
            ]
            return hebp.contains(lower)
        }
        // 3-letter: allow real translits (leb, eth, ben…) but not book codes (eze, jer, gen…)
        if t.count == 3, isBibleBookAbbreviationToken(lower) {
            return false
        }
        return true
    }

    /// Spanish/English Bible book scraps that appear in parentheses after senses in Chávez etc.
    private static func isBibleBookAbbreviationToken(_ lower: String) -> Bool {
        let books: Set<String> = [
            // Spanish
            "gen", "exo", "ex", "lev", "num", "dt", "deu", "jos", "jue", "rut",
            "1s", "2s", "1sa", "2sa", "1r", "2r", "1re", "2re", "re", "1cr", "2cr",
            "esd", "neh", "est", "job", "sal", "sl", "pr", "prv", "ec", "eclesiast",
            "can", "cnt", "is", "isa", "jer", "lm", "lam", "eze", "ez", "ezq", "ezeq",
            "dn", "dan", "os", "jl", "am", "abd", "jon", "mi", "na", "hab", "sof",
            "hag", "zac", "mal",
            "mt", "mat", "mc", "mr", "mar", "lc", "luc", "jn", "jua", "hch", "act",
            "ro", "rom", "1co", "2co", "gl", "gal", "ef", "eph", "fil", "flp", "col",
            "1ts", "2ts", "1ti", "2ti", "tit", "flm", "fm", "he", "heb", "stg", "sant",
            "1p", "2p", "1pe", "2pe", "1jn", "2jn", "3jn", "jud", "ap", "apoc", "apo",
            // English
            "ge", "exod", "levit", "num", "deut", "josh", "judg", "ruth",
            "1sam", "2sam", "1ki", "2ki", "1kgs", "2kgs", "ki", "1ch", "2ch",
            "ezr", "neh", "est", "ps", "psa", "prov", "eccl", "song",
            "isa", "jer", "lam", "ezek", "eze", "dan", "hos", "joel", "amos",
            "obad", "jonah", "mic", "nah", "hab", "zeph", "hag", "zech", "mal",
            "matt", "mark", "luke", "john", "acts", "rom", "1cor", "2cor", "gal",
            "eph", "phil", "col", "1thess", "2thess", "1tim", "2tim", "titus",
            "phlm", "heb", "jas", "1pet", "2pet", "1john", "2john", "3john",
            "jude", "rev",
        ]
        return books.contains(lower)
    }

    /// Resolve using pre-parsed tokens from one interlinear module.
    static func resolveFromTokens(
        word: String,
        wordIndex: Int?,
        tokens: [InterlinearToken],
        interlinearPath: String,
        interlinearTitle: String,
        wordProbes: [String] = [],
        isTyped: Bool = false
    ) -> ResolveStrongsResult {
        // Typed/tapped Strong code → reverse lookup in this verse (Spanish + original)
        if let code = normalizeStrong(word) {
            let fromCode = resolveFromStrongCode(
                code: code,
                tokens: tokens,
                interlinearPath: interlinearPath,
                interlinearTitle: interlinearTitle
            )
            if fromCode.hits.contains(where: {
                isPlausibleSpanishGloss($0.spanish) || !$0.greek.isEmpty
            }) {
                return fromCode
            }
            // Fall through to empty-ish direct if verse has no match
            return fromCode
        }

        var probes = wordProbes
        if probes.isEmpty { probes = [word] }
        if !probes.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) {
            probes.insert(word, at: 0)
        }

        let chosen = chooseTokens(probes: probes, wordIndex: wordIndex, tokens: tokens.filter { !$0.strongs.isEmpty }, isTyped: isTyped)
        if chosen.isEmpty {
            let title = interlinearTitle.isEmpty ? "interlineal" : interlinearTitle
            return ResolveStrongsResult(
                word: word,
                hits: [],
                interlinearPath: interlinearPath,
                interlinearTitle: interlinearTitle,
                note: "«\(word)» no aparece en el interlineal de este versículo (\(title))."
            )
        }

        var hits: [StrongHit] = []
        var seen = Set<String>()
        for tok in chosen {
            for code in tok.strongs {
                guard !seen.contains(code) else { continue }
                seen.insert(code)
                hits.append(StrongHit(
                    strong: code,
                    spanish: tok.spanish,
                    greek: tok.greek,
                    translit: tok.translit,
                    sourceModule: interlinearTitle
                ))
            }
        }

        return ResolveStrongsResult(
            word: word,
            hits: hits,
            interlinearPath: interlinearPath,
            interlinearTitle: interlinearTitle,
            note: hits.isEmpty
                ? "«\(word)» no aparece en el interlineal de este versículo (\(interlinearTitle))."
                : ""
        )
    }

    /// Full multi-candidate resolve given raw verse strings keyed by path.
    /// `verseLoader` returns raw Scripture (tags preserved) or nil.
    /// Accepts Spanish surface forms **or** Strong codes (reverse: code → Spanish + original).
    static func resolveStrongs(
        bookNumber: Int,
        chapter: Int,
        verse: Int,
        word: String,
        wordIndex: Int?,
        candidates: [(path: String, title: String)],
        verseLoader: (String, Int, Int, Int) -> String?
    ) -> ResolveStrongsResult {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        // Do NOT short-circuit Strong codes here — reverse-lookup needs interlinear tokens
        // so the lexicon card can show Spanish + Hebrew/Greek for every H/G tap.

        guard !candidates.isEmpty else {
            // No interlinear: still accept a bare Strong code so lexicon can open the entry
            if let direct = resolveDirectStrong(trimmed) {
                return direct
            }
            return .empty(
                word: trimmed,
                note: "No hay Biblia interlineal (p. ej. iRV 1960+). Instálala para mapear español → griego/hebreo."
            )
        }

        var lastNote = ""
        var lastPath = ""
        var lastTitle = ""

        for cand in candidates {
            guard let raw = verseLoader(cand.path, bookNumber, chapter, verse) else {
                lastNote = "No se pudo leer el versículo en \(cand.title)."
                lastPath = cand.path
                lastTitle = cand.title
                continue
            }
            if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lastNote = "Versículo vacío en \(cand.title)."
                lastPath = cand.path
                lastTitle = cand.title
                continue
            }
            if ESwordText.looksEncrypted(raw) {
                lastNote = "Módulo cifrado o ilegible: \(cand.title)."
                lastPath = cand.path
                lastTitle = cand.title
                continue
            }
            if !looksLikeInterlinearScripture(raw) {
                lastNote = "\(cand.title) no parece un interlineal con Strong’s."
                lastPath = cand.path
                lastTitle = cand.title
                continue
            }

            let tokens = parseStrongsMapTokens(raw)
            let result = resolveFromTokens(
                word: trimmed,
                wordIndex: wordIndex,
                tokens: tokens,
                interlinearPath: cand.path,
                interlinearTitle: cand.title
            )
            if !result.hits.isEmpty {
                return result
            }
            lastNote = result.note
            lastPath = cand.path
            lastTitle = cand.title
        }

        return ResolveStrongsResult(
            word: trimmed,
            hits: [],
            interlinearPath: lastPath,
            interlinearTitle: lastTitle,
            note: lastNote.isEmpty
                ? "«\(trimmed)» no aparece en el interlineal de este versículo."
                : lastNote
        )
    }
}
