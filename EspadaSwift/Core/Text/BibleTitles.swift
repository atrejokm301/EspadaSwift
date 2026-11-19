import Foundation

/// Section titles inside Bible verse text («El pacto de Dios con Abraham», «Salmo de David.»).
///
/// e-Sword Bibles have no heading table: a title travels inside a verse's text —
/// - HTML: a bold paragraph before the verse (RVR1960x, DHH, BTX, LBLA+…), or an italic line
///   closed by `<br>` inside an open paragraph (RV1960's psalm titles);
/// - plain text: lines before the verse, after a leading line break (RV1960-T, NTV, PDT and
///   80-odd more). Mid-chapter, RV1960-T puts the title at the END of the previous verse,
///   after a blank line;
/// - RTF: `{\b …}\par` groups before the verse; the RV1960 .bblx also puts them after it.
///
/// Port of the Mac's `bible_titles.rs` (2026-11-18, itself from the Windows build): the same
/// detection, checked against the Mac's own answers on 9 600 real verses. The scan works on
/// the UTF-8 bytes — every delimiter is ASCII, and in Swift `"\r\n"` is one `Character`, so a
/// `Character` scan would miss every line break of a Windows-made module.
///
/// A misread line is at worst drawn as a title — never dropped: the verse's words plus its
/// titles' words are exactly the verse's words before.
enum BibleTitles {
    enum Kind: String, Hashable, Sendable {
        /// A title of this verse, drawn above it.
        case lead
        /// A title of this verse set in italics only (psalm titles): drawn lighter.
        case minor
        /// A title that belongs to the NEXT verse (stored at the end of this one).
        case next
    }

    /// One title: a range of the raw text's UTF-8 bytes.
    struct Span: Equatable, Sendable {
        let start: Int
        let end: Int
        let kind: Kind
    }

    /// Longest line read as a title.
    static let maxTitleCharacters = 90

    /// Marks put around a title in `marked(_:spans:)`. No digit and no colon, so the
    /// interlinear clean-up never mistakes them for notation.
    static let openMark = "⟦TTL⟧"
    static let closeMark = "⟦/TTL⟧"

    // MARK: - API

    /// The titles of one verse. `textLines`: also read plain-text lines (off when a chapter
    /// would have too many — a module that starts every verse on a new line).
    static func find(_ raw: String, textLines: Bool) -> [Span] {
        find(Array(raw.utf8), textLines: textLines)
    }

    /// True when the verse is neither HTML nor RTF, so its titles can only be plain lines.
    static func isPlainText(_ raw: String) -> Bool {
        !raw.utf8.contains(UInt8(ascii: "<")) && !raw.contains("{\\")
    }

    /// True when the verse is read as RTF (a tagless cell with groups): legacy .bblx Bibles.
    static func isRTF(_ raw: String) -> Bool {
        !raw.utf8.contains(UInt8(ascii: "<")) && raw.contains("{\\")
    }

    /// Plain-text titles are read only when few verses of the chapter carry them: a module
    /// that opens every verse on a new line would turn its first lines into titles.
    static func chapterReadsTextTitles(_ raws: [String]) -> Bool {
        let leads = raws.filter { raw in
            isPlainText(raw) && find(raw, textLines: true).contains { $0.kind != .next }
        }.count
        return leads <= 3 || leads * 5 <= raws.count * 2
    }

    /// `raw` cut into its titles (raw text, in order) and the verse itself: `raw` without the
    /// titles, everything else kept byte for byte.
    static func split(_ raw: String, spans: [Span]) -> (titles: [(kind: Kind, raw: String)], body: String) {
        guard !spans.isEmpty else { return ([], raw) }
        let bytes = Array(raw.utf8)
        var titles: [(kind: Kind, raw: String)] = []
        var body: [UInt8] = []
        body.reserveCapacity(bytes.count)
        var at = 0
        for span in spans {
            body.append(contentsOf: bytes[at..<span.start])
            titles.append((span.kind, text(bytes, span.start, span.end)))
            at = span.end
        }
        body.append(contentsOf: bytes[at...])
        return (titles, String(decoding: body, as: UTF8.self))
    }

    /// `raw` with every title wrapped in `openMark` … `closeMark`, nothing else changed: the
    /// tokenizer reads the marks and tells title words from verse words, so the verse keeps
    /// ONE word list and no tap position moves.
    static func marked(_ raw: String, spans: [Span]) -> String {
        guard !spans.isEmpty else { return raw }
        let bytes = Array(raw.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count + spans.count * 16)
        var at = 0
        for span in spans {
            out.append(contentsOf: bytes[at..<span.start])
            out.append(contentsOf: Array(openMark.utf8))
            out.append(contentsOf: bytes[span.start..<span.end])
            out.append(contentsOf: Array(closeMark.utf8))
            at = span.end
        }
        out.append(contentsOf: bytes[at...])
        return String(decoding: out, as: UTF8.self)
    }

    /// «(1 Cr.1.1–4)»: the parallel passage some Bibles print under a title. Drawn lighter.
    static func isParallelPassage(_ plain: String) -> Bool {
        matches(parallelRef, plain.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - Dispatch

    private typealias Bytes = [UInt8]

    private static func find(_ b: Bytes, textLines: Bool) -> [Span] {
        if b.contains(lt) {
            return htmlLead(b)
        }
        if containsRTFGroup(b) {
            var spans = rtfLead(b)
            spans.append(contentsOf: rtfNext(b, after: spans.last?.end ?? 0))
            return spans
        }
        if textLines, b.contains(lf) || b.contains(cr) {
            var spans = textLead(b)
            spans.append(contentsOf: textNext(b, after: spans.last?.end ?? 0))
            return spans
        }
        return []
    }

    // MARK: - Bytes

    private static let lt = UInt8(ascii: "<")
    private static let gt = UInt8(ascii: ">")
    private static let lf = UInt8(ascii: "\n")
    private static let cr = UInt8(ascii: "\r")
    private static let space = UInt8(ascii: " ")
    private static let tab = UInt8(ascii: "\t")
    private static let slash = UInt8(ascii: "/")
    private static let backslash = UInt8(ascii: "\\")
    private static let openBrace = UInt8(ascii: "{")
    private static let closeBrace = UInt8(ascii: "}")

    private static func text(_ b: Bytes, _ start: Int, _ end: Int) -> String {
        start < end ? String(decoding: b[start..<end], as: UTF8.self) : ""
    }

    private static func containsRTFGroup(_ b: Bytes) -> Bool {
        guard b.count >= 2 else { return false }
        for i in 0..<(b.count - 1) where b[i] == openBrace && b[i + 1] == backslash {
            return true
        }
        return false
    }

    private static func index(of byte: UInt8, in b: Bytes, from: Int, to: Int) -> Int? {
        var i = from
        while i < to {
            if b[i] == byte { return i }
            i += 1
        }
        return nil
    }

    /// ASCII prefix test, exact case.
    private static func hasPrefix(_ b: Bytes, _ at: Int, _ end: Int, _ prefix: StaticString) -> Bool {
        let n = prefix.utf8CodeUnitCount
        guard at + n <= end else { return false }
        return prefix.withUTF8Buffer { p in
            for k in 0..<n where b[at + k] != p[k] { return false }
            return true
        }
    }

    /// ASCII prefix test, ignoring the case of ASCII letters (`prefix` is lower case).
    private static func hasPrefixIgnoringCase(_ b: Bytes, _ at: Int, _ end: Int, _ prefix: StaticString) -> Bool {
        let n = prefix.utf8CodeUnitCount
        guard at + n <= end else { return false }
        return prefix.withUTF8Buffer { p in
            for k in 0..<n where lower(b[at + k]) != p[k] { return false }
            return true
        }
    }

    private static func lower(_ x: UInt8) -> UInt8 {
        x >= 0x41 && x <= 0x5A ? x + 0x20 : x
    }

    private static func isASCIIAlphanumeric(_ x: UInt8) -> Bool {
        (x >= 0x30 && x <= 0x39) || (x >= 0x41 && x <= 0x5A) || (x >= 0x61 && x <= 0x7A)
    }

    /// The scalar starting at `i` and its length in bytes (`b` is valid UTF-8).
    private static func scalar(_ b: Bytes, _ i: Int) -> (UnicodeScalar, Int) {
        let x = b[i]
        if x < 0x80 { return (UnicodeScalar(x), 1) }
        let n: Int
        var v: UInt32
        if x & 0xE0 == 0xC0 {
            n = 2
            v = UInt32(x & 0x1F)
        } else if x & 0xF0 == 0xE0 {
            n = 3
            v = UInt32(x & 0x0F)
        } else if x & 0xF8 == 0xF0 {
            n = 4
            v = UInt32(x & 0x07)
        } else {
            return ("\u{FFFD}", 1)
        }
        guard i + n <= b.count else { return ("\u{FFFD}", 1) }
        for k in 1..<n { v = (v << 6) | UInt32(b[i + k] & 0x3F) }
        return (UnicodeScalar(v) ?? "\u{FFFD}", n)
    }

    /// First position at or after `pos` that is not Unicode white space.
    private static func skipSpace(_ b: Bytes, _ pos: Int, _ end: Int) -> Int {
        var i = pos
        while i < end {
            let (c, n) = scalar(b, i)
            guard c.properties.isWhitespace else { break }
            i += n
        }
        return i
    }

    /// `end` moved back over trailing Unicode white space (never before `start`).
    private static func trimEnd(_ b: Bytes, _ start: Int, _ end: Int) -> Int {
        var e = end
        while e > start {
            var s = e - 1
            while s > start, b[s] & 0xC0 == 0x80 { s -= 1 }
            guard scalar(b, s).0.properties.isWhitespace else { break }
            e = s
        }
        return e
    }

    private static func isAlphanumeric(_ c: UnicodeScalar) -> Bool {
        c.properties.isAlphabetic || c.properties.numericType != nil
    }

    // MARK: - Shared helpers

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // Patterns are literals in this file; a failure here is a programming error.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    /// Bounded: this engine backtracks, and a verse is untrusted text.
    private static let tagRegex = regex(#"<[^<>]{0,2000}>"#)
    private static let entityRegex = regex(#"&#?[A-Za-z0-9]+;"#)
    private static let rtfControl = regex(#"\\[a-zA-Z]+-?\d* ?|\\'[0-9a-fA-F]{2}|[{}]"#)
    private static let boldStyle = regex(#"font-weight\s*:\s*(?:bold|[6-9]00)"#)
    private static let italicStyle = regex(#"font-style\s*:\s*italic"#)
    private static let rtfBold = regex(#"\\b(?:[\s\\]|$)"#)
    private static let rtfPar = regex(#"\\par\b ?"#)
    private static let lineBreak = regex(#"<br\s*/?>"#, [.caseInsensitive])
    private static let parallelRef = regex(#"^\([^()]{1,60}\)$"#)

    private static func matches(_ regex: NSRegularExpression, _ s: String) -> Bool {
        regex.firstMatch(in: s, options: [], range: NSRange(s.startIndex..., in: s)) != nil
    }

    private static func pieces(of s: String, splitBy regex: NSRegularExpression) -> [String] {
        var out: [String] = []
        var last = s.startIndex
        regex.enumerateMatches(in: s, options: [], range: NSRange(s.startIndex..., in: s)) { match, _, _ in
            guard let match, let r = Range(match.range, in: s) else { return }
            out.append(String(s[last..<r.lowerBound]))
            last = r.upperBound
        }
        out.append(String(s[last...]))
        return out
    }

    /// Visible text left after removing markup.
    private static func visible(_ s: String) -> String {
        var t = s
        if t.contains("<") {
            t = tagRegex.stringByReplacingMatches(in: t, options: [], range: NSRange(t.startIndex..., in: t), withTemplate: " ")
        }
        if t.contains("&") {
            var out = ""
            var last = t.startIndex
            entityRegex.enumerateMatches(in: t, options: [], range: NSRange(t.startIndex..., in: t)) { match, _, _ in
                guard let match, let r = Range(match.range, in: t) else { return }
                out += t[last..<r.lowerBound]
                let entity = String(t[r])
                out += (entity == "&nbsp;" || entity == "&#160;") ? " " : ESwordText.decodeAllHTMLEntities(entity)
                last = r.upperBound
            }
            out += t[last...]
            t = out
        }
        if t.contains("\\") || t.contains("{") || t.contains("}") {
            t = rtfControl.stringByReplacingMatches(in: t, options: [], range: NSRange(t.startIndex..., in: t), withTemplate: " ")
        }
        return t
    }

    private static func hasVisible(_ s: String) -> Bool {
        visible(s).unicodeScalars.contains(where: isAlphanumeric)
    }

    private static func hasVisible(_ b: Bytes, _ start: Int, _ end: Int) -> Bool {
        start < end && hasVisible(text(b, start, end))
    }

    /// The visible text of a piece as one line: words separated by single spaces.
    private static func visibleLine(_ s: String) -> String {
        visible(s).unicodeScalars
            .split(whereSeparator: { $0.properties.isWhitespace })
            .map { String(String.UnicodeScalarView($0)) }
            .joined(separator: " ")
    }

    // MARK: - HTML

    private struct Tag {
        let name: String
        /// Everything after the name, ASCII letters lowered.
        let attributes: String
        /// Length of the opening tag.
        let length: Int
    }

    /// The tag that opens at `pos` (which holds `<`), read up to `end`.
    private static func openingTag(_ b: Bytes, _ pos: Int, _ end: Int) -> Tag? {
        guard pos < end, b[pos] == lt, let close = index(of: gt, in: b, from: pos, to: end) else { return nil }
        var i = pos + 1
        var name: Bytes = []
        while i < close, isASCIIAlphanumeric(b[i]) {
            name.append(lower(b[i]))
            i += 1
        }
        let attributes = Bytes(b[i..<close].map(lower))
        return Tag(
            name: String(decoding: name, as: UTF8.self),
            attributes: String(decoding: attributes, as: UTF8.self),
            length: close + 1 - pos
        )
    }

    /// `<b>`, `<strong>`, `<i>`, `<em>`, or a span / font set in bold or italics, at `pos`.
    private static func emphasisOpen(_ b: Bytes, _ pos: Int, _ end: Int) -> (name: String, bold: Bool, italic: Bool)? {
        guard let tag = openingTag(b, pos, end) else { return nil }
        let style: (bold: Bool, italic: Bool)
        switch tag.name {
        case "b", "strong": style = (true, false)
        case "i", "em": style = (false, true)
        case "span", "font": style = (matches(boldStyle, tag.attributes), matches(italicStyle, tag.attributes))
        default: return nil
        }
        return style.bold || style.italic ? (tag.name, style.bold, style.italic) : nil
    }

    /// `<p>`, `<div>` or `<h1>`…`<h6>` at `pos`.
    private static func blockOpen(_ b: Bytes, _ pos: Int, _ end: Int) -> Tag? {
        guard let tag = openingTag(b, pos, end) else { return nil }
        let name = Array(tag.name.utf8)
        let isHeading = name.count == 2 && name[0] == UInt8(ascii: "h") && name[1] >= UInt8(ascii: "1") && name[1] <= UInt8(ascii: "6")
        return tag.name == "p" || tag.name == "div" || isHeading ? tag : nil
    }

    /// The element that opens at `pos`: its length through the matching closing tag, and
    /// where that closing tag starts (both relative to `pos`).
    private static func elementLength(_ b: Bytes, _ pos: Int, _ end: Int, name: String) -> (length: Int, closeAt: Int)? {
        let wanted = Array(name.utf8)
        var depth = 0
        var i = pos
        while let at = index(of: lt, in: b, from: i, to: end) {
            guard let close = index(of: gt, in: b, from: at, to: end) else { return nil }
            var k = at + 1
            let closing = k < close && b[k] == slash
            while k < close, b[k] == slash { k += 1 }
            var tagName: Bytes = []
            while k < close, isASCIIAlphanumeric(b[k]) {
                tagName.append(lower(b[k]))
                k += 1
            }
            if tagName == wanted {
                if closing {
                    depth = max(depth - 1, 0)
                    if depth == 0 { return (close + 1 - pos, at - pos) }
                } else if !(close > at + 1 && b[close - 1] == slash) {
                    depth += 1
                }
            }
            i = close + 1
        }
        return nil
    }

    /// Whitespace, `&nbsp;`, line breaks and stray closing tags at `pos`.
    private static func skipNoise(_ b: Bytes, _ start: Int) -> Int {
        var pos = start
        let end = b.count
        while pos < end {
            let afterSpace = skipSpace(b, pos, end)
            if afterSpace != pos {
                pos = afterSpace
                continue
            }
            if hasPrefixIgnoringCase(b, pos, end, "&nbsp;") {
                pos += 6
                continue
            }
            if hasPrefixIgnoringCase(b, pos, end, "<br") || hasPrefix(b, pos, end, "</"),
               let close = index(of: gt, in: b, from: pos, to: end) {
                pos = close + 1
                continue
            }
            break
        }
        return pos
    }

    private static func startsWithBreak(_ b: Bytes, _ pos: Int, _ end: Int) -> Bool {
        hasPrefixIgnoringCase(b, pos, end, "<br") || hasPrefixIgnoringCase(b, pos, end, "</p")
            || hasPrefixIgnoringCase(b, pos, end, "</div")
    }

    /// Bold / italic present anywhere in a run.
    private static func emphasisInside(_ b: Bytes, _ start: Int, _ end: Int) -> (bold: Bool, italic: Bool) {
        let l = String(decoding: b[start..<end].map(lower), as: UTF8.self)
        let bold = l.contains("<b>") || l.contains("<b ") || l.contains("<strong") || matches(boldStyle, l)
        let italic = l.contains("<i>") || l.contains("<i ") || l.contains("<em") || matches(italicStyle, l)
        return (bold, italic)
    }

    /// All the visible text of the run sits inside bold / italic elements.
    private static func allEmphasized(_ b: Bytes, _ start: Int, _ end: Int) -> Bool {
        var rest: Bytes = []
        var i = start
        while i < end {
            if b[i] == lt, let open = emphasisOpen(b, i, end),
               let element = elementLength(b, i, end, name: open.name) {
                i += element.length
                continue
            }
            let n = scalar(b, i).1
            rest.append(contentsOf: b[i..<min(i + n, end)])
            i += n
        }
        return !hasVisible(String(decoding: rest, as: UTF8.self))
    }

    /// An italic-only title («Salmo de David.», «Alef») against an italic poetry line: it sits
    /// in a centred paragraph, each of its lines reads as a title, and plain verse text
    /// follows. RVR1960x sets poetry in italics too, but never centred.
    private static func italicTitleOK(_ b: Bytes, run: Range<Int>, rest: Range<Int>, centred: Bool) -> Bool {
        guard centred else { return false }
        let lines = pieces(of: text(b, run.lowerBound, run.upperBound), splitBy: lineBreak)
            .map(visibleLine)
            .filter { !$0.isEmpty }
        guard lines.allSatisfy(leadLine) else { return false }
        return hasVisible(b, rest.lowerBound, rest.upperBound) && !allEmphasized(b, rest.lowerBound, rest.upperBound)
    }

    private static func htmlLead(_ b: Bytes) -> [Span] {
        var spans: [Span] = []
        var pos = 0
        let end = b.count
        // Inside a centred paragraph we stepped into (RV1960: centred <p>, italic title, <br>, verse).
        var inCentred = false
        for _ in 0..<12 {
            pos = skipNoise(b, pos)
            guard pos < end else { break }
            if let block = blockOpen(b, pos, end) {
                if let element = elementLength(b, pos, end, name: block.name) {
                    let innerStart = pos + block.length
                    let innerEnd = max(innerStart, pos + element.closeAt)
                    let after = pos + element.length
                    let heading = block.name.hasPrefix("h")
                    let boldBlock = matches(boldStyle, block.attributes)
                    if (heading || boldBlock || allEmphasized(b, innerStart, innerEnd)), hasVisible(b, innerStart, innerEnd) {
                        let inside = emphasisInside(b, innerStart, innerEnd)
                        let minor = inside.italic && !inside.bold && !heading && !boldBlock
                        if !minor || italicTitleOK(
                            b, run: innerStart..<innerEnd, rest: after..<end,
                            centred: block.attributes.contains("center") || inCentred
                        ) {
                            spans.append(Span(start: pos, end: after, kind: minor ? .minor : .lead))
                            pos = after
                            continue
                        }
                    }
                    let centred = block.attributes.contains("center")
                    if !spans.isEmpty, centred,
                       matches(parallelRef, visibleLine(text(b, innerStart, innerEnd))),
                       hasVisible(b, after, end) {
                        spans.append(Span(start: pos, end: after, kind: .minor))
                        pos = after
                        continue
                    }
                }
                // A paragraph that holds the verse: look inside it (RV1960 opens a centred
                // paragraph, then the italic psalm title, <br>, and the verse).
                inCentred = block.attributes.contains("center")
                pos += block.length
                continue
            }
            if let open = emphasisOpen(b, pos, end),
               let element = elementLength(b, pos, end, name: open.name) {
                let elementEnd = pos + element.length
                var after = skipSpace(b, elementEnd, end)
                if hasPrefix(b, after, end, "&nbsp;") { after += 6 }
                after = skipSpace(b, after, end)
                if startsWithBreak(b, after, end), hasVisible(b, pos, elementEnd) {
                    let inside = emphasisInside(b, pos, elementEnd)
                    let minor = (open.italic || inside.italic) && !(open.bold || inside.bold)
                    if !minor || italicTitleOK(b, run: pos..<elementEnd, rest: elementEnd..<end, centred: inCentred) {
                        spans.append(Span(start: pos, end: elementEnd, kind: minor ? .minor : .lead))
                        pos = elementEnd
                        continue
                    }
                }
            }
            break
        }
        // The verse itself has to follow; a verse that is all title is no title.
        guard let last = spans.last, hasVisible(b, last.end, end) else { return [] }
        return spans
    }

    // MARK: - RTF

    /// Whitespace and `\par` breaks at `pos`.
    private static func skipRTFBreaks(_ b: Bytes, _ start: Int) -> Int {
        var pos = start
        let end = b.count
        while true {
            pos = skipSpace(b, pos, end)
            guard hasPrefix(b, pos, end, "\\par") else { return pos }
            if pos + 4 < end, isASCIIAlphanumeric(b[pos + 4]) { return pos }
            pos += 4
        }
    }

    /// A `{…}` group with no group inside, at `pos`: its length.
    private static func rtfGroup(_ b: Bytes, _ pos: Int) -> Int? {
        let end = b.count
        guard pos < end, b[pos] == openBrace, let close = index(of: closeBrace, in: b, from: pos, to: end) else { return nil }
        if index(of: openBrace, in: b, from: pos + 1, to: close) != nil { return nil }
        return close + 1 - pos
    }

    /// A bold group with text: `{\b 2. Dios nos hace libres por la fe}`, `{\qc \b La creación\par}`.
    private static func rtfTitleGroup(_ g: String) -> Bool {
        matches(rtfBold, g) && hasVisible(g)
    }

    /// Every line of a group reads as a title (`first`: the rule for its first line); the
    /// others may be its parallel passage: «Nombramiento de jueces», «(Dt. 1.9-18)».
    private static func rtfLinesOK(_ g: String, first: (String) -> Bool) -> Bool {
        let lines = pieces(of: g, splitBy: rtfPar).map(visibleLine).filter { !$0.isEmpty }
        guard !lines.isEmpty else { return false }
        for (i, line) in lines.enumerated() {
            if first(line) { continue }
            if i > 0, matches(parallelRef, line) { continue }
            return false
        }
        return true
    }

    private static func rtfLead(_ b: Bytes) -> [Span] {
        var spans: [Span] = []
        var pos = 0
        let end = b.count
        while true {
            pos = skipRTFBreaks(b, pos)
            guard let length = rtfGroup(b, pos) else { break }
            let group = text(b, pos, pos + length)
            // The title ends its line: `\par` inside the group, or right after it.
            let endsLine = group.contains("\\par") || hasPrefix(b, skipSpace(b, pos + length, end), end, "\\par")
            guard rtfTitleGroup(group), endsLine, rtfLinesOK(group, first: leadLine) else { break }
            spans.append(Span(start: pos, end: pos + length, kind: .lead))
            pos += length
        }
        guard let last = spans.last, hasVisible(b, last.end, end) else { return [] }
        return spans
    }

    /// Titles at the END of the verse, after a paragraph break: they belong to the next verse
    /// (RV1960 .bblx `…con fe? \par \par {\qc \b El pacto de Dios con Abraham\par}`).
    private static func rtfNext(_ b: Bytes, after: Int) -> [Span] {
        var end = trimEnd(b, 0, b.count)
        var spans: [Span] = []
        while true {
            var stop = trimEnd(b, 0, end)
            if stop >= 4, hasPrefix(b, stop - 4, stop, "\\par") {
                let cut = stop - 4
                let cutTrimmed = trimEnd(b, 0, cut)
                if (cut > 0 && b[cut - 1] == closeBrace) || (cutTrimmed > 0 && b[cutTrimmed - 1] == closeBrace) {
                    stop = cutTrimmed
                }
            }
            guard stop > 0, b[stop - 1] == closeBrace else { break }
            var open = stop - 1
            var found = false
            while open >= 0 {
                if b[open] == openBrace {
                    found = true
                    break
                }
                open -= 1
            }
            guard found else { break }
            // A closing brace inside means nested groups: not a title group.
            if open + 1 < stop - 1, index(of: closeBrace, in: b, from: open + 1, to: stop - 1) != nil { break }
            let group = text(b, open, stop)
            guard rtfTitleGroup(group), rtfLinesOK(group, first: nextLine) else { break }
            spans.append(Span(start: open, end: stop, kind: .next))
            end = open
        }
        spans.reverse()
        guard let first = spans.first?.start else { return spans }
        // A paragraph break before them, and the verse before that.
        let before = trimEnd(b, 0, first)
        guard first >= after, before >= 4, hasPrefix(b, before - 4, before, "\\par"), hasVisible(b, after, first) else {
            return []
        }
        return spans
    }

    // MARK: - Plain text

    /// Non-empty lines of `b[start..<end]` as trimmed byte ranges.
    private static func contentLines(_ b: Bytes, _ start: Int, _ end: Int) -> [(Int, Int)] {
        var out: [(Int, Int)] = []
        var lineStart = start
        while lineStart <= end {
            let lineEnd = index(of: lf, in: b, from: lineStart, to: end) ?? end
            var stop = lineEnd
            while stop > lineStart, b[stop - 1] == cr { stop -= 1 }
            let a = skipSpace(b, lineStart, stop)
            let z = trimEnd(b, a, stop)
            if z > a { out.append((a, z)) }
            lineStart = lineEnd + 1
        }
        return out
    }

    private static let runsOn: Set<UnicodeScalar> = [",", ";", ":", "?", "!"]
    private static let openers: Set<UnicodeScalar> = ["¿", "¡", "«", "\"", "“", "(", "["]
    private static let closers: Set<UnicodeScalar> = [".", ",", ";", ":", "?", "!", "»", "\"", "”", "'", ")", "]"]

    /// A title line before the verse: short, opens in capitals or a number, and doesn't run on
    /// («,» «;» «:») or ask («?» «!» — the first line of a psalm verse: «¿Con qué limpiará el
    /// joven…?»).
    static func leadLine(_ t: String) -> Bool {
        let scalars = Array(t.unicodeScalars)
        guard !scalars.isEmpty, scalars.count <= maxTitleCharacters, scalars.contains(where: isAlphanumeric) else {
            return false
        }
        if let last = scalars.last, runsOn.contains(last) { return false }
        guard let first = scalars.first(where: { !openers.contains($0) }) else { return true }
        return !first.properties.isLowercase
    }

    /// A title after the verse (for the next one): short, two words or more, opens in
    /// capitals, and no closing punctuation — the last line of a stanza ends in one, «Selah»
    /// is one word.
    static func nextLine(_ t: String) -> Bool {
        guard leadLine(t) else { return false }
        let scalars = Array(t.unicodeScalars)
        guard scalars.split(whereSeparator: { $0.properties.isWhitespace }).count >= 2,
              let last = scalars.last, !closers.contains(last), let first = scalars.first else { return false }
        return first.properties.isUppercase || (first.value >= 0x30 && first.value <= 0x39)
            || first == "¿" || first == "¡" || first == "«"
    }

    private static func textLead(_ b: Bytes) -> [Span] {
        // Leading spaces, tabs and no-break spaces (C2 A0), then the line break that sets
        // the titles apart.
        var start = 0
        while start < b.count {
            if b[start] == space || b[start] == tab {
                start += 1
            } else if b[start] == 0xC2, start + 1 < b.count, b[start + 1] == 0xA0 {
                start += 2
            } else {
                break
            }
        }
        guard start < b.count, b[start] == cr || b[start] == lf else { return [] }
        let lines = contentLines(b, 0, b.count)
        var spans: [Span] = []
        for (k, line) in lines.enumerated() {
            // An indented line is the verse: RV1960-T opens it with a space after its titles
            // («Los filisteos capturan el arca» / « Y Samuel habló a todo Israel.»).
            let indented = line.0 > 0 && (b[line.0 - 1] == space || b[line.0 - 1] == tab)
            if k + 1 == lines.count || indented || !leadLine(text(b, line.0, line.1)) { break }
            spans.append(Span(start: line.0, end: line.1, kind: .lead))
        }
        return spans
    }

    /// The last blank line of `b[0..<end]`: `\r?\n`, spaces, `\r?\n`. Found as a left-to-right
    /// scan of non-overlapping matches would find it.
    private static func lastBlankLine(_ b: Bytes, _ end: Int) -> (start: Int, end: Int)? {
        var found: (Int, Int)?
        var i = 0
        while i < end {
            var k = i
            if b[k] == cr, k + 1 < end, b[k + 1] == lf { k += 1 }
            guard b[k] == lf else {
                i += 1
                continue
            }
            k += 1
            while k < end {
                if b[k] == space || b[k] == tab {
                    k += 1
                } else if b[k] == 0xC2, k + 1 < end, b[k + 1] == 0xA0 {
                    k += 2
                } else {
                    break
                }
            }
            if k < end, b[k] == cr, k + 1 < end, b[k + 1] == lf { k += 1 }
            if k < end, b[k] == lf {
                found = (i, k + 1)
                i = k + 1
            } else {
                i += 1
            }
        }
        return found.map { (start: $0.0, end: $0.1) }
    }

    private static func textNext(_ b: Bytes, after: Int) -> [Span] {
        let bodyEnd = trimEnd(b, 0, b.count)
        guard let blank = lastBlankLine(b, bodyEnd), blank.start >= after, hasVisible(b, after, blank.start) else {
            return []
        }
        let lines = contentLines(b, blank.end, bodyEnd)
        // A title, and maybe its parallel passage under it: «Nombramiento de jueces» «(Dt. 1.9-18)».
        let ok: Bool
        switch lines.count {
        case 1:
            ok = nextLine(text(b, lines[0].0, lines[0].1))
        case 2:
            ok = nextLine(text(b, lines[0].0, lines[0].1)) && matches(parallelRef, text(b, lines[1].0, lines[1].1))
        default:
            ok = false
        }
        return ok ? lines.map { Span(start: $0.0, end: $0.1, kind: .next) } : []
    }
}
