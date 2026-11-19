import Foundation

/// RTF that reaches a field without an `\rtf` header.
///
/// Legacy modules (RV1960 `.bblx`, Straubinger and LECTIO `.cmtx`) store each cell as a bare
/// fragment — `\par \par {\qc \b La creación\par } En el principio…` — and some modern modules
/// carry a few stray control words inside their HTML (`<p>\parEl hombre`, `\ldblquote`).
/// Port of the Mac's `rtf_whitelist` + `convert_rtf_fragment` (`text.rs`), with plain text as
/// the output: this pipeline draws no bold or italic, so those groups keep only their text.
///
/// Only a fixed list of control words is touched. Anything else that merely contains a
/// backslash (`..\..\cdshop`, `\the end`) is left exactly as stored.
extension ESwordText {

    private static func rtfRegex(_ pattern: String) -> NSRegularExpression {
        // Patterns are literals in this file; a failure here is a programming error.
        try! NSRegularExpression(pattern: pattern, options: [])
    }

    private static let rtfUnicodeStrict = rtfRegex(#"\\u(-?\d{1,6})(?:\\'[0-9a-fA-F]{2}|\?| )?"#)
    private static let rtfHexByte = rtfRegex(#"\\'([0-9a-fA-F]{2})"#)
    /// A word followed by a lowercase letter is not that control word (`\pard`, `\tabla`).
    /// One following space belongs to the control word, as in RTF.
    private static let rtfTextWord = rtfRegex(
        #"\\(par|line|tab|ldblquote|rdblquote|lquote|rquote|emdash|endash|nosupersub)(?![a-z]) ?"#
    )
    private static let rtfToggleWord = rtfRegex(#"\\(?:i0|i|b0|b)(?![a-z0-9]) ?"#)
    /// A headerless group: formatting words, or paragraph alignment (`{\qc \b Título\par}`, the
    /// centred section titles of the RTF Bibles).
    private static let rtfFragmentGroup = rtfRegex(
        #"\{\\(?:i|b|ul|cf\d+|f\d+|fs\d+|super|sub|plain|ulnone|q[clrj]|pard)[^a-z]"#
    )
    private static let rtfSimpleGroup = rtfRegex(#"\{((?:\\[a-z]{1,32}-?\d{0,10} ?)+)([^{}\\]*)\}"#)
    private static let rtfHeaderWord = rtfRegex(#"\\([a-z]{1,32})(-?\d{0,10})"#)
    private static let rtfReferenceText = rtfRegex(
        #"^\s*((?:[123]\s?)?[\p{L}\.]+)[_ ]\s*(\d{1,3}:\d{1,3}(?:\s*[-–]\s*\d{1,3})?)\s*$"#
    )
    private static let rtfDestination = rtfRegex(#"\{\\\*?\\?(?:fonttbl|colortbl|stylesheet|info)\b"#)
    /// Words only an RTF document body carries (`\viewkind4\uc1\pard…`, LECTIO .cmtx).
    private static let rtfBodyMarker = rtfRegex(#"\\(?:viewkind\d|pard(?![a-z]))"#)
    private static let rtfAnyWord = rtfRegex(#"\\[a-zA-Z]{1,32}(?:-?\d{1,10})? ?"#)

    /// True when the field has a headerless RTF group, i.e. it is an RTF fragment rather than
    /// HTML with a stray control word.
    static func hasRTFFragmentGroup(_ s: String) -> Bool {
        guard s.contains("{\\") else { return false }
        return rtfFragmentGroup.firstMatch(in: s, options: [], range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Clean the known RTF control words out of a field that is not a whole RTF document.
    /// Underlined references (`{\cf11\ul Jua_7:50}`) come out as `<ref>…</ref>` so the normal
    /// reference pass links them.
    ///
    /// `plainlyRTF`: the caller knows the field is RTF (a piece cut out of an RTF cell).
    static func rtfFragmentToText(_ input: String, plainlyRTF: Bool = false) -> String {
        guard input.contains("\\") else { return input }

        var s = substitute(input, rtfUnicodeStrict) { g in
            guard var n = Int(g[1]) else { return g[0] }
            if n < 0 { n += 65536 }
            guard n >= 0, let scalar = UnicodeScalar(n) else { return g[0] }
            return String(Character(scalar))
        }
        s = substitute(s, rtfHexByte) { g in
            guard let byte = UInt8(g[1], radix: 16) else { return "" }
            return windows1252Character(byte)
        }
        var textWords = 0
        s = substitute(s, rtfTextWord) { g in
            textWords += 1
            switch g[1] {
            case "par", "line": return "\n"
            case "tab": return " "
            case "ldblquote": return "“"
            case "rdblquote": return "”"
            case "lquote": return "‘"
            case "rquote": return "’"
            case "emdash": return "—"
            case "endash": return "–"
            default: return ""
            }
        }

        let isFragment = hasRTFFragmentGroup(s)
        if isFragment {
            s = dropRTFDestinations(s)
            // Innermost groups first; nested ones need another pass. Bounded.
            for _ in 0..<8 {
                let next = substitute(s, rtfSimpleGroup) { g in
                    let content = g[2]
                    if headerUnderlines(g[1]), let ref = referenceText(content) {
                        return "<ref>\(ref)</ref>"
                    }
                    return content
                }
                if next == s { break }
                s = next
            }
        }
        s = substitute(s, rtfToggleWord) { _ in "" }

        // A tagless field that is plainly RTF — a document body without its header, a
        // fragment with groups, or several paragraph words — has no literal backslash words:
        // whatever control word is left is formatting (`\viewkind4\uc1\pard\cf1\f0\fs22`,
        // a cut-off `\p`, an unclosed `{\cf6`). HTML fields never take this path, so a
        // stray «\the» or a Windows path inside ordinary text is still left alone.
        if !input.contains("<"),
           plainlyRTF || isFragment || textWords >= 2
            || rtfBodyMarker.firstMatch(in: input, options: [], range: NSRange(input.startIndex..., in: input)) != nil {
            // A raised or lowered mark («principio\super 1») stays apart from the word it
            // follows; any other leftover word is formatting and leaves nothing.
            s = substitute(s, rtfAnyWord) { g in
                g[0].hasPrefix("\\super") || g[0].hasPrefix("\\sub") ? " " : ""
            }
            s = s.replacingOccurrences(of: "{", with: "")
                .replacingOccurrences(of: "}", with: "")
                .replacingOccurrences(of: "\\", with: "")
        }
        return s
    }

    /// Remove `{\fonttbl …}`, `{\colortbl …}`, `{\stylesheet …}` and `{\info …}` groups, nested
    /// braces included. They are tables, not text (they leaked as «Arial;»).
    static func dropRTFDestinations(_ input: String) -> String {
        guard input.contains("{\\") else { return input }
        let matches = rtfDestination.matches(in: input, options: [], range: NSRange(input.startIndex..., in: input))
        guard !matches.isEmpty else { return input }
        // One pass over the text: each table is skipped from its opening brace to the brace
        // that closes it, and a table inside a skipped one is not looked at again.
        var out = ""
        out.reserveCapacity(input.utf8.count)
        var position = input.startIndex
        for match in matches {
            guard let found = Range(match.range, in: input), found.lowerBound >= position else { continue }
            out += input[position..<found.lowerBound]
            var depth = 0
            var end = input.endIndex
            var i = found.lowerBound
            while i < input.endIndex {
                let ch = input[i]
                if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        end = input.index(after: i)
                        break
                    }
                }
                i = input.index(after: i)
            }
            position = end
            if position == input.endIndex { break }
        }
        out += input[position...]
        return out
    }

    // MARK: - Helpers

    private static func headerUnderlines(_ header: String) -> Bool {
        var underline = false
        let range = NSRange(header.startIndex..., in: header)
        rtfHeaderWord.enumerateMatches(in: header, options: [], range: range) { match, _, _ in
            guard let match,
                  let word = Range(match.range(at: 1), in: header),
                  let arg = Range(match.range(at: 2), in: header) else { return }
            switch header[word] {
            case "ul": underline = header[arg] != "0"
            case "ulnone": underline = false
            default: break
            }
        }
        return underline
    }

    /// «Jua_7:50» / «1 Cor 13:4-7» → «Jua 7:50»; nil when the text is not one reference.
    private static func referenceText(_ content: String) -> String? {
        guard let match = rtfReferenceText.firstMatch(
            in: content, options: [], range: NSRange(content.startIndex..., in: content)
        ), let book = Range(match.range(at: 1), in: content),
              let verse = Range(match.range(at: 2), in: content) else { return nil }
        return "\(content[book].trimmingCharacters(in: .whitespaces)) \(content[verse])"
    }

    private static func windows1252Character(_ byte: UInt8) -> String {
        if let s = String(data: Data([byte]), encoding: .windowsCP1252), !s.isEmpty {
            return s
        }
        return String(Character(UnicodeScalar(UInt32(byte))!))
    }

    /// Replace every match of a precompiled regex (this path runs once per verse, so the
    /// patterns are compiled once, unlike `ESwordText.replace`).
    private static func substitute(
        _ input: String,
        _ regex: NSRegularExpression,
        _ handler: ([String]) -> String
    ) -> String {
        var result = ""
        var last = input.startIndex
        var matched = false
        regex.enumerateMatches(in: input, options: [], range: NSRange(input.startIndex..., in: input)) { match, _, _ in
            guard let match, let full = Range(match.range, in: input) else { return }
            matched = true
            result += input[last..<full.lowerBound]
            var groups: [String] = []
            groups.reserveCapacity(match.numberOfRanges)
            for i in 0..<match.numberOfRanges {
                if let r = Range(match.range(at: i), in: input) {
                    groups.append(String(input[r]))
                } else {
                    groups.append("")
                }
            }
            result += handler(groups)
            last = full.upperBound
        }
        guard matched else { return input }
        result += input[last...]
        return result
    }
}
