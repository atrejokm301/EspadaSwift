import Foundation

/// Section titles inside an entry of a combined module: where the Multiléxico moves on to
/// another dictionary («Diccionario Strong», «Diccionario Tuggy»…), a Catena to another Father
/// («San Agustín, de sermone Domini, 1,1»), and the headings of a single work.
///
/// In the markup these titles are whole lines in bold (or a heading tag) — in a Catena, an
/// author in bold followed by the work in italics — and they come back entry after entry. So a
/// module's titles are **learned once** from a sample of its entries: bold lines that recur in
/// at least 3 % of them. The markup those titles wear (centred teal bold, `<h1>`, bold +
/// underline…) then marks the rarer ones too. Plain bold is also worn by headwords and labels,
/// so it only reaches titles of the same shape: ALL CAPS («ARQUEOLÓGICAS») or an outline letter
/// («B. Verbo»).
///
/// Port of the Mac's `sections.rs` (2026-11-18, itself from the Windows build). The Mac wraps
/// the title lines of its display HTML; iOS draws plain text, so here an entry is cut at its
/// title lines into `LexiconArticle.Section`s.
struct SectionTitleRules: Equatable, Sendable {
    enum Shape: String, Codable, Sendable {
        case caps, capsLabel, outline, outlineLabel
    }

    struct ShapedMarkup: Hashable, Codable, Sendable {
        let markup: String
        let shape: Shape
    }

    /// Titles seen recurring, by their text.
    var texts: Set<String> = []
    /// Distinctive markup those titles wear: any whole line in it is a title.
    var markup: Set<String> = []
    /// Plain bold that titles wear, with their shape: whole lines of that shape are titles.
    var shaped: Set<ShapedMarkup> = []

    var isEmpty: Bool { texts.isEmpty && markup.isEmpty && shaped.isEmpty }

    // MARK: - Constants (the Mac's)

    /// Entries read to learn a module's titles: spread evenly over the main table, plus a few
    /// from the other commentary tables.
    static let sampleMain = 300
    static let sampleOther = 50
    /// A title recurs in at least this share of the sampled entries, and in at least 3 of them.
    static let recurShare = 0.03
    static let recurMinimum = 3
    static let maxTitleCharacters = 90
    static let maxTitleWords = 12
    /// iOS only: no sampled entry is read past this, and an entry is cut into at most this
    /// many sections (the rest stays in the last one).
    static let maxEntryCharacters = 24_000
    static let maxSections = 40

    /// Markup that sets a run apart from plain bold.
    private static let distinctMarkup = [
        "color", "center", "underline", "<u>", "<u ", "<h1", "<h2", "<h3", "<h4", "<h5", "<h6", "size", "background",
        "small-caps", "class=",
    ]

    // MARK: - Lines

    /// A line of an entry, as the analysis reads it.
    struct Line: Sendable {
        /// The line's stored markup, tags and all (bold / italic tags replaced by marks).
        let raw: Substring
        /// Its text with the emphasis marks still in, repaired like any study text.
        let marked: String
        /// True when it has something to read.
        let hasContent: Bool
    }

    /// A line that is bold all through, or bold then italic («San Agustín, de sermone Domini»).
    struct Candidate: Equatable, Sendable {
        /// The whole line, as the screen shows it.
        let text: String
        /// Bold-then-italic lines: the bold part and the rest.
        let lead: String
        let work: String
        /// What recurs: the whole line, or the bold part without its trailing comma.
        let key: String
        /// The markup that opened the first bold run.
        let signature: String?
    }

    // Marks kept through the analysis, never shown. C0 controls and a supplementary
    // private-use character: nothing in the text pipeline produces or rewrites them.
    private static let boldOpen: UnicodeScalar = "\u{01}"
    private static let boldClose: UnicodeScalar = "\u{02}"
    private static let italicOpen: UnicodeScalar = "\u{03}"
    private static let italicClose: UnicodeScalar = "\u{04}"
    private static let signatureBase: UInt32 = 0xF0000
    private static let signatureLast: UInt32 = 0xFFFFD

    private static func isSignature(_ c: UnicodeScalar) -> Bool {
        c.value >= signatureBase && c.value <= signatureLast
    }

    private static func isMark(_ c: UnicodeScalar) -> Bool {
        c == boldOpen || c == boldClose || c == italicOpen || c == italicClose || isSignature(c)
    }

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // Patterns are literals in this file; a failure here is a programming error.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    /// Bold runs: a heading tag, <b>, <strong>, or a span set in bold. Inner groups 1–4.
    ///
    /// A run is looked for within `maxRun` characters of its opening tag: a title is a line
    /// of at most 90, and without the bound every unclosed `<b>` of a sloppy (or hostile)
    /// module would send the search to the end of the entry — this engine backtracks.
    private static let boldRun = regex(
        #"<h[1-6]\b[^<>]{0,2000}>(.{0,\#(maxRun)}?)</h[1-6]\s*>|<b\b[^<>]{0,2000}>(.{0,\#(maxRun)}?)</b\s*>|<strong\b[^<>]{0,2000}>(.{0,\#(maxRun)}?)</strong\s*>|<span\b[^<>]{0,2000}font-weight\s*:\s*(?:bold|[6-9]00)[^<>]{0,2000}>(.{0,\#(maxRun)}?)</span\s*>"#,
        [.caseInsensitive, .dotMatchesLineSeparators]
    )
    /// Italic runs: <i>, <em>, or a span set in italics. Inner groups 1–3.
    private static let italicRun = regex(
        #"<i\b[^<>]{0,2000}>(.{0,\#(maxRun)}?)</i\s*>|<em\b[^<>]{0,2000}>(.{0,\#(maxRun)}?)</em\s*>|<span\b[^<>]{0,2000}font-style\s*:\s*italic[^<>]{0,2000}>(.{0,\#(maxRun)}?)</span\s*>"#,
        [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let maxRun = 1_200
    /// Where a line ends: the breaks the Mac's display has.
    private static let lineBreak = regex(#"<br\b[^<>]{0,2000}>|</?p\b[^<>]{0,2000}>|<hr\b[^<>]{0,2000}>|\r\n|\n|\r"#, [.caseInsensitive])
    private static let anyTag = regex(#"<[^<>]{0,2000}>"#)
    private static let outline = regex(#"^(?:[A-Z]|[IVXLC]{1,4}|\d{1,2})[.)]\s+\S"#)
    private static let url = regex(#"https?:|www\.|\.(?:com|org|net)\b"#, [.caseInsensitive])
    /// «NO HAY DEFINICION EN ESTE LEXICO…» is the whole entry, not a section.
    private static let notice = regex(#"^no (?:hay|tiene|existe)\b"#, [.caseInsensitive])
    /// «Número: Singular», «Part of Speech: verb» — a field with its value, not a title.
    private static let field = regex(#":\s+\S"#)

    private static func matches(_ regex: NSRegularExpression, _ s: String) -> Bool {
        regex.firstMatch(in: s, options: [], range: NSRange(s.startIndex..., in: s)) != nil
    }

    private static func squash<S: StringProtocol>(_ s: S) -> String {
        s.unicodeScalars
            .split(whereSeparator: { $0.properties.isWhitespace })
            .map { String(String.UnicodeScalarView($0)) }
            .joined(separator: " ")
    }

    /// The markup that opened a bold run: the opening tags right before it (nothing visible in
    /// between) plus its own, lowercased with whitespace folded. «Diccionario Strong» in the
    /// Multiléxico: `<p><span style="font-weight:bold;text-decoration:underline ;">`.
    static func signature(before: Substring, own: Substring) -> String {
        var rest = before[...]
        func trimEnd() {
            while let last = rest.unicodeScalars.last, last.properties.isWhitespace {
                rest = rest[..<rest.unicodeScalars.index(before: rest.unicodeScalars.endIndex)]
            }
        }
        trimEnd()
        var tags: [Substring] = []
        while tags.count < 4, rest.last == ">" {
            guard let lt = rest.lastIndex(of: "<") else { break }
            let tag = rest[lt...]
            let name = tag.dropFirst().drop(while: { $0.unicodeScalars.allSatisfy { $0.properties.isWhitespace } }).lowercased()
            if name.hasPrefix("/") || name.hasPrefix("!") || name.hasPrefix("br") || name.hasPrefix("hr") { break }
            tags.append(tag)
            rest = rest[..<lt]
            trimEnd()
        }
        var sig = String.UnicodeScalarView()
        for tag in tags.reversed() + [own] {
            var space = false
            for c in tag.unicodeScalars {
                if c.properties.isWhitespace {
                    space = true
                    continue
                }
                if space, sig.last != "<" { sig.append(" ") }
                space = false
                if c == "'" {
                    sig.append("\"")
                } else if c.value >= 0x41, c.value <= 0x5A {
                    sig.append(UnicodeScalar(c.value + 0x20) ?? c)
                } else {
                    sig.append(c)
                }
            }
        }
        return String(sig)
    }

    /// The entry with its bold runs replaced by `boldOpen + signature mark … boldClose` (a
    /// heading gets a line of its own) and its italic runs by `italicOpen … italicClose`.
    private static func markEmphasis(_ text: String, signatures: inout [String]) -> String {
        var out = ""
        out.reserveCapacity(text.utf8.count + 64)
        var last = text.startIndex
        for match in boldRun.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text)) {
            guard let whole = Range(match.range, in: text), whole.lowerBound >= last else { continue }
            let run = text[whole]
            let openEnd = run.firstIndex(of: ">").map { run.index(after: $0) } ?? run.startIndex
            let own = run[..<openEnd]
            let sig = signature(before: text[..<whole.lowerBound], own: own)
            let n: Int
            if let known = signatures.firstIndex(of: sig) {
                n = known
            } else {
                signatures.append(sig)
                n = signatures.count - 1
            }
            var inner: Substring = ""
            for g in 1...4 {
                if let r = Range(match.range(at: g), in: text) {
                    inner = text[r]
                    break
                }
            }
            let ownBytes = Array(own.utf8)
            let heading = ownBytes.count > 2 && ownBytes[2] >= 0x30 && ownBytes[2] <= 0x39
            out += text[last..<whole.lowerBound]
            if heading { out += "<br>" }
            out.unicodeScalars.append(boldOpen)
            out.unicodeScalars.append(UnicodeScalar(min(signatureBase + UInt32(n), signatureLast)) ?? boldOpen)
            out += inner
            out.unicodeScalars.append(boldClose)
            if heading { out += "<br>" }
            last = whole.upperBound
        }
        out += text[last...]

        var italic = ""
        italic.reserveCapacity(out.utf8.count)
        var from = out.startIndex
        for match in italicRun.matches(in: out, options: [], range: NSRange(out.startIndex..., in: out)) {
            guard let whole = Range(match.range, in: out), whole.lowerBound >= from else { continue }
            var inner: Substring = ""
            for g in 1...3 {
                if let r = Range(match.range(at: g), in: out) {
                    inner = out[r]
                    break
                }
            }
            italic += out[from..<whole.lowerBound]
            italic.unicodeScalars.append(italicOpen)
            italic += inner
            italic.unicodeScalars.append(italicClose)
            from = whole.upperBound
        }
        italic += out[from...]
        return italic
    }

    /// The entry's lines, with the markup that opened each bold run (`signatures`, indexed by
    /// the mark after a bold-open).
    static func lines(of raw: String) -> (lines: [Line], signatures: [String], marked: String) {
        var signatures: [String] = []
        // A tag wrapped over two lines (`<span⏎style='…'>`, as Word exports them) is one tag:
        // the line break inside it is not a line of the entry.
        let marked = markEmphasis(unwrappingTags(raw), signatures: &signatures)
        var out: [Line] = []
        var last = marked.startIndex
        func add(_ segment: Substring) {
            var text = String(segment)
            if text.contains("<") {
                // A space, as the cleaner leaves for a tag: «Strong<sup>1</sup>» is not «Strong1».
                text = anyTag.stringByReplacingMatches(in: text, options: [], range: NSRange(text.startIndex..., in: text), withTemplate: " ")
            }
            if text.contains("&") { text = ESwordText.decodeAllHTMLEntities(text) }
            // The repair every study text gets, so a title reads — and is matched — as shown.
            text = ModuleTextRepair.sanitize(text)
            let hasContent = text.unicodeScalars.contains { !isMark($0) && !$0.properties.isWhitespace }
            out.append(Line(raw: segment, marked: text, hasContent: hasContent))
        }
        lineBreak.enumerateMatches(in: marked, options: [], range: NSRange(marked.startIndex..., in: marked)) { match, _, _ in
            guard let match, let r = Range(match.range, in: marked) else { return }
            add(marked[last..<r.lowerBound])
            last = r.upperBound
        }
        add(marked[last...])
        return (out, signatures, marked)
    }

    private static let wrappedTag = regex(#"<[^<>\r\n]{0,2000}[\r\n][^<>]{0,2000}>"#)

    /// `raw` with the line breaks inside its tags turned into spaces.
    private static func unwrappingTags(_ raw: String) -> String {
        guard raw.contains("\n") || raw.contains("\r"),
              wrappedTag.firstMatch(in: raw, options: [], range: NSRange(raw.startIndex..., in: raw)) != nil else { return raw }
        var out = ""
        out.reserveCapacity(raw.utf8.count)
        var last = raw.startIndex
        wrappedTag.enumerateMatches(in: raw, options: [], range: NSRange(raw.startIndex..., in: raw)) { match, _, _ in
            guard let match, let r = Range(match.range, in: raw) else { return }
            out += raw[last..<r.lowerBound]
            for c in raw[r].unicodeScalars {
                out.unicodeScalars.append(c == "\n" || c == "\r" ? " " : c)
            }
            last = r.upperBound
        }
        out += raw[last...]
        return out
    }

    /// The candidate title a marked line is, if any.
    static func candidate(_ line: String, signatures: [String]) -> Candidate? {
        let scalars = Array(line.unicodeScalars.drop(while: { $0.properties.isWhitespace }))
        guard scalars.first == boldOpen else { return nil }
        var signature: String?
        if scalars.count > 1, isSignature(scalars[1]) {
            let n = Int(scalars[1].value - signatureBase)
            signature = n < signatures.count ? signatures[n] : nil
        }
        var bold = 0
        var italic = 0
        var firstRunDone = false
        var text = String.UnicodeScalarView()
        var lead = String.UnicodeScalarView()
        var rest = String.UnicodeScalarView()
        var restHasItalic = false
        let glue: Set<UnicodeScalar> = [",", ".", ";", ":", "-", "–", "—", "(", ")", "[", "]"]
        for ch in scalars {
            switch ch {
            case boldOpen:
                bold += 1
                continue
            case boldClose:
                bold = max(bold - 1, 0)
                if bold == 0 { firstRunDone = true }
                continue
            case italicOpen:
                italic += 1
                // «<b>San Agustín,</b><i>de civitate Dei</i>»: the work is another word.
                if firstRunDone, rest.isEmpty, let last = text.last, !last.properties.isWhitespace {
                    text.append(" ")
                }
                continue
            case italicClose:
                italic = max(italic - 1, 0)
                continue
            default:
                if isSignature(ch) { continue }
            }
            text.append(ch)
            if firstRunDone { rest.append(ch) } else { lead.append(ch) }
            if bold > 0 || ch.properties.isWhitespace || glue.contains(ch) { continue }
            if italic > 0 {
                restHasItalic = true
                continue
            }
            return nil // plain text on the line: a paragraph that opens in bold
        }
        let whole = squash(String(text))
        guard !whole.isEmpty else { return nil }
        let leadText = squash(String(lead))
        if !restHasItalic || leadText.isEmpty || leadText == whole {
            return Candidate(text: whole, lead: "", work: "", key: whole, signature: signature)
        }
        if leadText.hasSuffix(":") { return nil } // «Etiqueta:» followed by its value in italics
        var key = leadText
        while let last = key.last, last == "," || last == ";" || last == " " { key.removeLast() }
        return Candidate(text: whole, lead: leadText, work: squash(String(rest)), key: key, signature: signature)
    }

    // MARK: - What a title looks like

    private static func hasWordOfThree(_ t: String) -> Bool {
        var run = 0
        for c in t.unicodeScalars {
            if c.properties.isAlphabetic {
                run += 1
                if run >= 3 { return true }
            } else {
                run = 0
            }
        }
        return false
    }

    private static func isGreekOrHebrew(_ c: UnicodeScalar) -> Bool {
        let v = c.value
        return (v >= 0x0370 && v <= 0x03FF) || (v >= 0x1F00 && v <= 0x1FFF) || (v >= 0x0590 && v <= 0x05FF)
    }

    /// Could be a section title: short, starts in capitals or a number, has a real word, no
    /// Greek/Hebrew (a headword), no web address, not «Campo: valor», not a «no hay definición».
    static func titlelike(_ t: String) -> Bool {
        let count = t.unicodeScalars.count
        guard count >= 2, count <= maxTitleCharacters,
              t.unicodeScalars.split(whereSeparator: { $0.properties.isWhitespace }).count <= maxTitleWords else { return false }
        let openers: Set<UnicodeScalar> = ["¿", "¡", "«", "“", "\"", "'", "("]
        guard let first = t.unicodeScalars.first(where: { !openers.contains($0) }),
              first.properties.isUppercase || (first.value >= 0x30 && first.value <= 0x39) else { return false }
        return hasWordOfThree(t)
            && !t.unicodeScalars.contains(where: isGreekOrHebrew)
            && !matches(url, t)
            && !matches(notice, t)
            && !matches(field, t)
    }

    static func shape(_ t: String) -> Shape? {
        var trimmed = t.unicodeScalars[...]
        while let last = trimmed.last, last.properties.isWhitespace { trimmed = trimmed.dropLast() }
        let label = trimmed.last == ":"
        var letters = 0
        var upper = 0
        for c in t.unicodeScalars where c.properties.isAlphabetic {
            letters += 1
            if c.properties.isUppercase { upper += 1 }
        }
        if letters >= 3, upper == letters { return label ? .capsLabel : .caps }
        if matches(outline, t) { return label ? .outlineLabel : .outline }
        return nil
    }

    private static func distinctive(_ signature: String) -> Bool {
        distinctMarkup.contains { signature.contains($0) }
    }

    func matches(_ candidate: Candidate) -> Bool {
        guard Self.titlelike(candidate.key) else { return false }
        if texts.contains(candidate.key) { return true }
        guard let signature = candidate.signature else { return false }
        if markup.contains(signature) { return true }
        guard let shape = Self.shape(candidate.key) else { return false }
        return shaped.contains(ShapedMarkup(markup: signature, shape: shape))
    }

    // MARK: - Learning

    /// The rules of a module, from a sample of its entries (raw cells).
    static func learn(_ entries: [String]) -> SectionTitleRules {
        struct Seen {
            var entries = 0
            var signatures: [String: Int] = [:]
        }
        var seen: [String: Seen] = [:]
        for raw in entries {
            let analysis = lines(of: clipped(raw))
            let content = analysis.lines.indices.filter { analysis.lines[$0].hasContent }
            var here: Set<String> = []
            // Never the last line: footers, signatures («d.f.w.»), an entry that is only
            // «NO HAY DEFINICION…».
            for i in content.dropLast() {
                guard let c = candidate(analysis.lines[i].marked, signatures: analysis.signatures),
                      titlelike(c.key), here.insert(c.key).inserted else { continue }
                seen[c.key, default: Seen()].entries += 1
                if let signature = c.signature {
                    seen[c.key, default: Seen()].signatures[signature, default: 0] += 1
                }
            }
        }
        let need = max(Int((Double(entries.count) * recurShare).rounded(.up)), recurMinimum)
        var rules = SectionTitleRules()
        for (key, s) in seen where s.entries >= need {
            // Every markup that carries this title in a fair share of its appearances.
            let bar = max(s.entries / 5, 2)
            for (signature, n) in s.signatures {
                if n < bar, s.signatures.count > 1 { continue }
                if distinctive(signature) {
                    rules.markup.insert(signature)
                } else if let shape = shape(key) {
                    rules.shaped.insert(ShapedMarkup(markup: signature, shape: shape))
                }
            }
            rules.texts.insert(key)
        }
        return rules
    }

    /// Row ids spread evenly from `lo` to `hi` (`sample_entries`): `want` of them, fewer when
    /// the table is smaller.
    static func sampleRowids(lo: Int64, hi: Int64, want: Int) -> [Int64] {
        guard want > 0, hi >= lo else { return [] }
        // Exact and overflow-free: a damaged or hostile file can hold rowids at both ends of
        // the Int64 range, where `hi - lo` fits no signed integer. The span is taken unsigned
        // and the product in double width (the Mac does the same sum in 128 bits).
        let span = UInt64(bitPattern: hi &- lo)
        let steps = UInt64(max(want - 1, 1))
        var ids: [Int64] = []
        ids.reserveCapacity(want)
        for k in 0..<want {
            let product = span.multipliedFullWidth(by: UInt64(k))
            // k ≤ steps, so the quotient is at most `span` and the high word is below `steps`.
            let offset = steps.dividingFullWidth(product).quotient
            let id = lo &+ Int64(bitPattern: offset)
            if ids.last != id { ids.append(id) }
        }
        return ids
    }

    static func clipped(_ raw: String) -> String {
        raw.utf8.count > maxEntryCharacters ? String(raw.prefix(maxEntryCharacters)) : raw
    }

    // MARK: - Cutting an entry

    /// One part of an entry: its title (empty for the text before the first title) and the
    /// stored markup under it.
    struct Part: Sendable {
        let title: String
        let lead: String
        let work: String
        let rawBody: String
    }

    /// `raw` cut at its title lines. Empty when the entry has no title: the caller shows the
    /// entry as it always did. Nothing is dropped: the parts' texts are the entry's text.
    func parts(of raw: String, isEnd: Bool = true) -> [Part] {
        guard !isEmpty, !raw.isEmpty else { return [] }
        let analysis = Self.lines(of: raw)
        let content = analysis.lines.indices.filter { analysis.lines[$0].hasContent }
        guard let lastContent = content.last else { return [] }
        var titles: [(line: Int, candidate: Candidate)] = []
        for i in content where i != lastContent || !isEnd {
            if let c = Self.candidate(analysis.lines[i].marked, signatures: analysis.signatures), matches(c) {
                titles.append((i, c))
            }
        }
        guard !titles.isEmpty else { return [] }

        func body(_ range: Range<Int>) -> String {
            // The marks stand where bold / italic tags stood, and a tag goes back in their
            // place — not a space: the cleaner decodes «&lt;» before it strips tags, so a
            // stray «<» eats the text up to the next «>», and with those tags gone it would
            // eat further in a section than it does in the whole entry.
            var view = String.UnicodeScalarView()
            for i in range {
                if i > range.lowerBound { view.append(contentsOf: "<br>".unicodeScalars) }
                for c in analysis.lines[i].raw.unicodeScalars {
                    switch c {
                    case Self.boldOpen: view.append(contentsOf: "<b>".unicodeScalars)
                    case Self.boldClose: view.append(contentsOf: "</b>".unicodeScalars)
                    case Self.italicOpen: view.append(contentsOf: "<i>".unicodeScalars)
                    case Self.italicClose: view.append(contentsOf: "</i>".unicodeScalars)
                    default:
                        if !Self.isSignature(c) { view.append(c) }
                    }
                }
            }
            return String(view)
        }

        /// The lines before a title, without the rule («----») a module draws above it: the
        /// title itself now sets the sections apart.
        func upTo(_ titleLine: Int, from start: Int) -> Range<Int> {
            var end = titleLine
            while end > start, !analysis.lines[end - 1].hasContent || Self.isSeparator(analysis.lines[end - 1].marked) {
                end -= 1
            }
            return start..<end
        }

        var parts: [Part] = []
        if titles[0].line > 0 {
            let opening = upTo(titles[0].line, from: 0)
            if analysis.lines[opening].contains(where: \.hasContent) {
                parts.append(Part(title: "", lead: "", work: "", rawBody: body(opening)))
            }
        }
        for (k, title) in titles.enumerated() {
            let isLastAllowed = parts.count + 1 >= Self.maxSections
            let range = (k + 1 < titles.count && !isLastAllowed)
                ? upTo(titles[k + 1].line, from: title.line + 1)
                : (title.line + 1)..<analysis.lines.count
            parts.append(Part(
                title: title.candidate.text, lead: title.candidate.lead, work: title.candidate.work,
                rawBody: body(range)
            ))
            if isLastAllowed { break }
        }
        return parts
    }

    /// A line that is only a drawn rule: «----», «————», «====», «* * *».
    static func isSeparator(_ marked: String) -> Bool {
        let rule: Set<UnicodeScalar> = ["-", "–", "—", "_", "=", "*", "·", "•", "~"]
        var count = 0
        for c in marked.unicodeScalars where !isMark(c) && !c.properties.isWhitespace {
            guard rule.contains(c) else { return false }
            count += 1
        }
        return count >= 2
    }

    /// The title lines of an entry, in order (tests and probes).
    func titles(of raw: String) -> [String] {
        parts(of: raw).map(\.title).filter { !$0.isEmpty }
    }
}

extension SectionTitleRules: Codable {}
