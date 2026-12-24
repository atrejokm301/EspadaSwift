import Foundation

/// The Spanish words a Spanish Strong's dictionary gives for a Strong's number: the list of
/// Reina-Valera renderings after the entry's last «:» («…festín de amor: — ágape, amado,
/// amor.»), with the transliteration and the original word.
///
/// Port of the Mac's `strong_gloss.rs` (2026-11-18, itself from the Windows build). It is the
/// only Spanish there is for a number typed by hand, tapped inside a definition or opened from
/// the Índice — whatever lexicon is in use. For particles the list is how the RV renders the
/// word in places, not its plain meaning (G1722 «en» lists «exhortación, interior, bajo…»), so
/// the screen labels it as the Reina-Valera rendering.
///
/// The three layouts installed (the entry's text, one line per paragraph):
/// - Strong ° / Strong (Esp): `ἀγάπη\nagápe\nde G25; amor, …: ágape, amado, amor.`
/// - STRONGes / Strong-ES: `ἀγάπη\nagápe; de G25 ; …: — ágape, amado, amor.` — a Hebrew entry
///   opens with «— ».
/// - Strong SPA: no original script at all: `agápe\nde G25 amor, …: ágape, amado, amor.`
enum StrongRenderings {
    /// What one entry gives.
    struct Entry: Equatable, Sendable {
        /// «ágape, amado, amor».
        let spanish: String
        /// «agápe»; empty when the entry has none that reads cleanly.
        let translit: String
        /// «ἀγάπη»; empty in modules without the original script (Strong SPA).
        let original: String
    }

    /// An entry, with the dictionary it came from.
    struct Gloss: Equatable, Sendable {
        /// The code asked for, normalised: «G26».
        let code: String
        let spanish: String
        let translit: String
        let original: String
        /// The module's abbreviation («Strong °»), so the screen can say where the words came from.
        let source: String
        /// The module's file name.
        let module: String
    }

    /// Longest list shown; longer ones end at an item boundary with «…».
    static let maxListCharacters = 300
    /// At most this many dictionaries are asked for one number.
    static let maxSources = 4

    // MARK: - The code

    /// «G26», «g0026», «G 26» → «G26». A bare number is not a code here: which testament it
    /// belongs to is exactly what is unknown.
    static func code(_ text: String) -> String? {
        let scalars = text.unicodeScalars.filter { !$0.properties.isWhitespace }
        guard let first = scalars.first else { return nil }
        let letter: String
        switch first {
        case "g", "G": letter = "G"
        case "h", "H": letter = "H"
        default: return nil
        }
        let digits = scalars.dropFirst()
        guard !digits.isEmpty, digits.count <= 6, digits.allSatisfy({ $0.value >= 0x30 && $0.value <= 0x39 }) else {
            return nil
        }
        var number = 0
        for d in digits { number = number * 10 + Int(d.value - 0x30) }
        return "\(letter)\(number)"
    }

    /// The topics a module may file `code` under: G26, G0026, G00026.
    static func topicForms(_ code: String) -> [String] {
        guard let canonical = self.code(code), let letter = canonical.first, let number = Int(canonical.dropFirst()) else {
            return []
        }
        var forms: [String] = []
        for width in [0, 4, 5] {
            let digits = String(number)
            let padded = digits.count < width ? String(repeating: "0", count: width - digits.count) + digits : digits
            let form = "\(letter)\(padded)"
            if !forms.contains(form) { forms.append(form) }
        }
        return forms
    }

    // MARK: - Raw cell → lines

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // Patterns are literals in this file; a failure here is a programming error.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    // Bounded on purpose: this engine backtracks, and an entry is an untrusted cell — an
    // unclosed «<br   …» or «<p …» must not send the search to the end for every «<».
    private static let lineBreakTag = regex(#"<br[\s/\\]{0,40}>|</?(?:p|div|li|tr|h[1-6])\b[^<>]{0,2000}>|<hr\b[^<>]{0,2000}>"#, [.caseInsensitive])
    private static let anyTag = regex(#"<[^<>]{0,2000}>"#)

    /// The entry's text, one line per paragraph or `<br>` (STRONGes writes `<br\>`), with the
    /// other tags gone and the entities decoded. Built from the **raw** cell: the cleaned
    /// study text has no line breaks left, and the list ends at one («… quien, uno.⏎ὅ jó.
    /// Véase G3729.»).
    static func lines(fromRaw raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        // Entries are a few hundred characters; a combined module's is never a source.
        var s = raw.count > 60_000 ? String(raw.prefix(60_000)) : raw
        // Stray RTF words some entries carry (Strong SPA: `\ldblquote`, `\'85`).
        if s.contains("\\") { s = ESwordText.rtfFragmentToText(s) }
        s = replaceAll(lineBreakTag, in: s, with: "\n")
        s = replaceAll(anyTag, in: s, with: "")
        s = ESwordText.decodeAllHTMLEntities(s)
        // The same repair the article body gets, so the words read as they do below.
        s = ModuleTextRepair.sanitize(s)
        var out: [String] = []
        for line in s.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) {
            let folded = line.unicodeScalars
                .split(whereSeparator: { $0.properties.isWhitespace })
                .map { String(String.UnicodeScalarView($0)) }
                .joined(separator: " ")
            if !folded.isEmpty { out.append(folded) }
        }
        return out.joined(separator: "\n")
    }

    private static func replaceAll(_ regex: NSRegularExpression, in s: String, with template: String) -> String {
        regex.stringByReplacingMatches(
            in: s, options: [], range: NSRange(s.startIndex..., in: s),
            withTemplate: NSRegularExpression.escapedTemplate(for: template)
        )
    }

    // MARK: - Parsing

    /// The renderings, transliteration and original word of a raw `Definition` cell.
    static func parse(raw: String) -> Entry? {
        guard !raw.isEmpty, !ESwordText.looksEncrypted(raw) else { return nil }
        return parse(lines: lines(fromRaw: ModuleTextRepair.restoreHolams(in: raw)))
    }

    /// The entry's renderings, transliteration and original word, or nil when it has no list
    /// (`parse_entry`). `lines` is the entry's text with one line per paragraph.
    static func parse(lines: String) -> Entry? {
        if lines.hasPrefix("[Módulo cifrado") || lines.hasPrefix("[Contenido binario") {
            return nil
        }
        let text = cleanHead(Array(lines.unicodeScalars))
        guard let spanish = renderings(text) else { return nil }
        let (original, rest) = originalWord(text)
        return Entry(spanish: spanish, translit: translit(rest), original: original)
    }

    private typealias Scalars = [UnicodeScalar]

    private static func string<S: Sequence>(_ scalars: S) -> String where S.Element == UnicodeScalar {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }

    private static func isSpace(_ c: UnicodeScalar) -> Bool { c.properties.isWhitespace }

    private static func isDash(_ c: UnicodeScalar) -> Bool {
        c == "\u{2014}" || c == "\u{2013}" || c == "-"
    }

    /// Greek, polytonic Greek, Hebrew and its presentation forms.
    private static func isScript(_ c: UnicodeScalar) -> Bool {
        let v = c.value
        return (v >= 0x0370 && v <= 0x03FF) || (v >= 0x1F00 && v <= 0x1FFF)
            || (v >= 0x0590 && v <= 0x05FF) || (v >= 0xFB1D && v <= 0xFB4F)
    }

    private static func isASCIIDigit(_ c: UnicodeScalar) -> Bool {
        c.value >= 0x30 && c.value <= 0x39
    }

    private static func trimmed(_ s: ArraySlice<UnicodeScalar>, where drop: (UnicodeScalar) -> Bool = isSpace) -> ArraySlice<UnicodeScalar> {
        var lo = s.startIndex
        var hi = s.endIndex
        while lo < hi, drop(s[lo]) { lo += 1 }
        while hi > lo, drop(s[hi - 1]) { hi -= 1 }
        return s[lo..<hi]
    }

    private static func trimmedStart(_ s: ArraySlice<UnicodeScalar>, where drop: (UnicodeScalar) -> Bool = isSpace) -> ArraySlice<UnicodeScalar> {
        var lo = s.startIndex
        while lo < s.endIndex, drop(s[lo]) { lo += 1 }
        return s[lo...]
    }

    /// Private-use characters carry no text; U+3000 stands in for a lost accented letter in
    /// Strong SPA; a Hebrew entry of STRONGes opens with «— ».
    private static func cleanHead(_ raw: Scalars) -> Scalars {
        let text = raw.compactMap { c -> UnicodeScalar? in
            if c.value >= 0xE000 && c.value <= 0xF8FF { return nil }
            return c == "\u{3000}" ? " " : c
        }
        return Array(trimmedStart(text[...]) { isSpace($0) || isDash($0) })
    }

    private static let codeRegex = regex(#"\b[GH]\s?\d{1,5}\b"#)
    private static let codeNoteRegex = regex(#"\s{0,8}\[[^\]]{0,300}\b[GH]\s?\d{1,5}\b[^\]]{0,300}\]"#)
    /// Cross-reference words, as they open the note after a list («Compare G5590», «Véase
    /// G3729»). Not «ver»: it is a rendering itself (εἴδω «ver, mirar…»).
    private static let crossReferenceRegex = regex(#"\b(?:[Vv]éase|[Cc]ompárese|[Cc]omp\.|Compare\b)"#)

    /// The list after the last «:» that does not start a verse reference («Jer 33:8»).
    private static func renderings(_ text: Scalars) -> String? {
        var separator: Int?
        for i in text.indices where text[i] == ":" {
            let after = trimmedStart(text[(i + 1)...])
            if let next = after.first, isASCIIDigit(next) { continue }
            separator = i
        }
        guard let separator else { return nil }
        var list = trimmedStart(text[(separator + 1)...]) { isSpace($0) || isDash($0) }
        list = list[list.startIndex..<listEnd(list)]
        // A real list is a line of words (300 characters are shown); a module is an untrusted
        // file, so a runaway line is never handed whole to the pattern passes below.
        list = list.prefix(maxListCharacters * 8)
        // A bracketed note pointing at another number is not a rendering: «saquear [por H957]».
        let withoutNotes = replaceAll(codeNoteRegex, in: string(list), with: "")
        let items = withoutNotes.split(separator: ",", omittingEmptySubsequences: false)
            .map { tidyItem(String($0)) }
            .filter { !$0.isEmpty }
        guard !items.isEmpty else { return nil }
        let joined = items.joined(separator: ", ")
        let range = NSRange(joined.startIndex..., in: joined)
        let looksWrong = joined.unicodeScalars.contains(where: isScript)
            || codeRegex.firstMatch(in: joined, options: [], range: range) != nil
            || crossReferenceRegex.firstMatch(in: joined, options: [], range: range) != nil
            || !joined.unicodeScalars.contains(where: { $0.properties.isAlphabetic })
        return looksWrong ? nil : capList(items)
    }

    /// Where the list stops: a line break, or a period ending it — one followed by the end, a
    /// line break or a new sentence (a capital, the original script, «», a bracket), as in
    /// «… viento. Compare G5590.» or «… uno.⏎ὅ jó. Véase G3729.». «(cond.)» is not an end.
    private static func listEnd(_ list: ArraySlice<UnicodeScalar>) -> Int {
        for i in list.indices {
            let c = list[i]
            if c == "\n" { return i }
            guard c == "." else { continue }
            let rest = list[(i + 1)...]
            let after = trimmedStart(rest) { $0 == " " }
            if after.isEmpty || after.first == "\n" { return i }
            guard rest.first == " ", let next = after.first else { continue }
            // A note after the list opens a new sentence too: «… reposar. (aquí se hace
            // referencia…)», «… tapa. [En Sal 141:3, dál, irregular]».
            if next.properties.isUppercase || isScript(next) || next == "«" || next == "(" || next == "[" {
                return i
            }
            // STRONGes abbreviates the cross-reference in lower case: «… repentinamente. comp. G…».
            let word = string(after.prefix(8)).lowercased()
            if word.hasPrefix("comp") || word.hasPrefix("véase") { return i }
        }
        return list.endIndex
    }

    /// One rendering, tidied: spacing around brackets fixed and Strong's «x» (an idiom marker,
    /// «x patrimonio») and «+» dropped.
    private static func tidyItem(_ item: String) -> String {
        var s = item.unicodeScalars
            .split(whereSeparator: { $0.properties.isWhitespace })
            .map { String(String.UnicodeScalarView($0)) }
            .joined(separator: " ")
        for (from, to) in [(" )", ")"), ("( ", "("), (" ]", "]"), ("[ ", "["), (" .", ".")] {
            s = s.replacingOccurrences(of: from, with: to)
        }
        var scalars = trimmed(Array(s.unicodeScalars)[...]) { isSpace($0) || $0 == ";" }
        for prefix in ["x ", "X ", "+ "] where scalars.starts(with: prefix.unicodeScalars) {
            scalars = scalars.dropFirst(2)
            break
        }
        return string(trimmed(scalars))
    }

    private static func capList(_ items: [String]) -> String {
        var out = ""
        var length = 0
        for (i, item) in items.enumerated() {
            let count = item.unicodeScalars.count
            let extra = i == 0 ? count : count + 2
            if i > 0, length + extra > maxListCharacters {
                return out + ", …"
            }
            if i > 0 { out += ", " }
            out += item
            length += extra
        }
        return out
    }

    /// The original word at the head of the entry («ἀγάπη», «בֵּית לֶחֶם») and the text after it.
    /// A combining mark inside the word belongs to it: STRONGes writes some Greek with separate
    /// breathings and accents (οὐδείς = ο υ U+0313 δ ε ι U+0301 ς).
    private static func originalWord(_ text: Scalars) -> (String, ArraySlice<UnicodeScalar>) {
        let t = trimmedStart(text[...])
        var end = t.startIndex
        for i in t.indices {
            let c = t[i]
            let hasWord = end > t.startIndex
            if isScript(c) || (hasWord && c.value >= 0x0300 && c.value <= 0x036F) {
                end = i + 1
            } else if !(c == " " && hasWord) {
                break
            }
        }
        guard end > t.startIndex else { return ("", t) }
        return (string(t[t.startIndex..<end]), t[end...])
    }

    /// The transliteration right after the original word, up to «;» or the line's end.
    private static func translit(_ rest: ArraySlice<UnicodeScalar>) -> String {
        let r = trimmedStart(rest)
        let end = r.firstIndex(where: { $0 == ";" || $0 == "\n" }) ?? r.endIndex
        var t = trimmed(r[r.startIndex..<end])
        while let last = t.last, last == "," || last == "." || last == ":" { t = t.dropLast() }
        t = trimmed(t)
        let reads = !t.isEmpty
            && t.count <= 40
            && t.split(whereSeparator: isSpace).count <= 4
            && t.contains(where: { $0.properties.isAlphabetic })
            && !t.contains(where: { isASCIIDigit($0) || isScript($0) })
        return reads ? string(t) : ""
    }

    // MARK: - Which dictionaries

    /// The Spanish Strong's dictionaries to ask, best first (the Mac's `strongGlossSources`):
    /// the lexicon in use when it is one, then «Strong °», STRONGes / Strong-ES, «(Esp)», and
    /// Strong SPA last (it has no Greek or Hebrew). Never StrongPLUS, a Septuagint lexicon or
    /// a combined module: their entries are not this list. Chosen by title; no file is opened.
    static func sources(among lexicons: [ModuleInfo], current: String?) -> [ModuleInfo] {
        let usable = lexicons.filter { module in
            let title = module.title
            return !module.encrypted
                && found(strongWord, in: title)
                && found(spanishWord, in: title)
                && !found(otherWork, in: title)
        }
        func rank(_ module: ModuleInfo) -> Int {
            let label = "\(module.abbreviation) \(module.title)"
            if let current, !current.isEmpty, module.path == current { return 0 }
            if label.contains("°") { return 1 } // Strong ° — the e-Sword set
            if found(wordSet, in: label) { return 2 }
            if found(espSet, in: label) { return 3 }
            return 4 // Strong SPA: no Greek or Hebrew
        }
        return Array(usable.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            return ra != rb ? ra < rb : a.path < b.path
        }.prefix(maxSources))
    }

    private static let strongWord = regex(#"\bstrong\b"#, [.caseInsensitive])
    private static let spanishWord = regex(#"espa[nñ]ol|espaniol|\bspa\b|palabras originales"#, [.caseInsensitive])
    private static let otherWork = regex(#"plus|septuaginta"#, [.caseInsensitive])
    private static let wordSet = regex(#"STRONGes|Strong-ES|palabras originales"#, [.caseInsensitive])
    private static let espSet = regex(#"\(esp\)"#, [.caseInsensitive])

    private static func found(_ regex: NSRegularExpression, in text: String) -> Bool {
        regex.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)) != nil
    }
}
