import Foundation
import SwiftUI

/// A tappable link found inside dictionary / lexicon / commentary plain text.
enum StudyLink: Hashable, Sendable {
    /// Strong's number, e.g. H3068 / G26
    case strong(String)
    /// Bible reference (verseEnd optional for ranges)
    case verse(book: Int, chapter: Int, verse: Int, verseEnd: Int?)

    var displayLabel: String {
        switch self {
        case .strong(let code):
            return code
        case .verse(let book, let chapter, let verse, let verseEnd):
            if let verseEnd, verseEnd != verse {
                return BibleBooks.reference(book: book, chapter: chapter, verse: verse) + "-\(verseEnd)"
            }
            return BibleBooks.reference(book: book, chapter: chapter, verse: verse)
        }
    }

    /// Custom URL scheme used inside AttributedString links.
    func toURL() -> URL? {
        switch self {
        case .strong(let code):
            return URL(string: "espada-study://strong/\(code)")
        case .verse(let book, let chapter, let verse, let verseEnd):
            let end = verseEnd ?? verse
            return URL(string: "espada-study://verse/\(book)/\(chapter)/\(verse)/\(end)")
        }
    }

    static func from(url: URL) -> StudyLink? {
        guard url.scheme == "espada-study" else { return nil }
        let host = url.host ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        if host == "strong", let code = parts.first, StrongNormalizer.looksLikeStrong(code) {
            return .strong(StrongNormalizer.normalize(code))
        }
        if host == "verse", parts.count >= 3,
           let book = Int(parts[0]), let chapter = Int(parts[1]), let verse = Int(parts[2]) {
            let end = parts.count >= 4 ? Int(parts[3]) : verse
            return .verse(book: book, chapter: chapter, verse: verse, verseEnd: end)
        }
        let comps = url.absoluteString
            .replacingOccurrences(of: "espada-study://", with: "")
            .split(separator: "/")
            .map(String.init)
        if comps.first == "strong", comps.count >= 2, StrongNormalizer.looksLikeStrong(comps[1]) {
            return .strong(StrongNormalizer.normalize(comps[1]))
        }
        if comps.first == "verse", comps.count >= 4,
           let book = Int(comps[1]), let chapter = Int(comps[2]), let verse = Int(comps[3]) {
            let end = comps.count >= 5 ? Int(comps[4]) : verse
            return .verse(book: book, chapter: chapter, verse: verse, verseEnd: end)
        }
        return nil
    }
}

/// Finds Strong codes and Bible references in cleaned e-Sword plain text.
/// Covers Spanish + English e-Sword forms: Gén 2:4, Luk 5:27-29, 1Pe 5:13, Gen. 38:11, Php 2:26.
enum StudyLinkParser {

    private struct Match {
        let range: Range<String.Index>
        /// `nil` for a reference the module mistyped ("2Th 5:23"): relabelled, not tappable.
        let link: StudyLink?
        /// Text shown in place of the module's own (`nil` keeps it as written).
        var display: String? = nil
    }

    /// Cap link scanning so huge dictionary articles cannot freeze or jetsam the app.
    static let maxLinkScanChars = 48_000

    /// Resolves a Hebrew/Greek word to a Strong's code, so original-script words inside a
    /// definition can be tapped. Supplied by the caller because it needs the index;
    /// `nil` keeps this parser pure and leaves script runs as plain text.
    /// (`printed`: the number that stands behind the word, «( רָעָה , H7462 )». `isAlone`: no other word of its
    /// language stands beside it.)
    typealias ScriptResolver = (_ word: String, _ printed: String?, _ isAlone: Bool) -> String?

    /// Build an AttributedString with tappable Strong + verse links.
    /// Verse references are rewritten with the app's book names (`BibleBooks.appReference`),
    /// so the text never shows a module's English "Joh 3:16" inside a Spanish app — the
    /// returned characters can therefore differ from `plain`.
    static func attributed(
        _ plain: String,
        bodyColor: Color,
        linkColor: Color,
        scriptResolver: ScriptResolver? = nil
    ) -> AttributedString {
        let plain = keepingNumbersInPlace(plain)
        let scanEnd = plain.index(plain.startIndex, offsetBy: maxLinkScanChars, limitedBy: plain.endIndex)
            ?? plain.endIndex
        let scanSource = String(plain[..<scanEnd])

        // One pass: copy the text, swapping each rewritten reference, and remember where
        // every link landed in the new text (UTF-16 offsets, as NSRange needs).
        let matches = findMatches(in: scanSource, scriptResolver: scriptResolver)
        var text = ""
        text.reserveCapacity(plain.utf8.count)
        var placed: [(NSRange, URL)] = []
        var cursor = scanSource.startIndex
        var offset = 0  // text.utf16.count, kept by hand: recounting is O(n) per match
        for m in matches {
            let gap = scanSource[cursor..<m.range.lowerBound]
            text += gap
            offset += gap.utf16.count
            let shown = m.display ?? String(scanSource[m.range])
            let length = shown.utf16.count
            if let url = m.link?.toURL() {
                placed.append((NSRange(location: offset, length: length), url))
            }
            text += shown
            offset += length
            cursor = m.range.upperBound
        }
        text += scanSource[cursor...]
        text += plain[scanEnd...]

        var attr = AttributedString(text)
        attr.foregroundColor = bodyColor
        for (ns, url) in placed {
            guard let attrRange = Range(ns, in: attr) else { continue }
            attr[attrRange].link = url
            attr[attrRange].foregroundColor = linkColor
            attr[attrRange].underlineStyle = .single
        }
        return attr
    }

    /// A number behind a Hebrew word that goes with what comes after it, «עָלָה , 2R 2:11», is drawn on the other
    /// side of that word, «2 ,עָלָהR 2:11», unless a mark that is not seen, U+200E, stands before it. (A count
    /// that ends its line, «גנב (13)», is right as it is.)
    static func keepingNumbersInPlace(_ text: String) -> String {
        numberBehindHebrew?.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$0\u{200E}") ?? text
    }

    private static let numberBehindHebrew = try? NSRegularExpression(
        pattern: #"[\u05D0-\u05EA\uFB1D-\uFB4F][^\p{L}\p{N}\r\n]{0,16}(?=\d[^\p{L}\r\n]{0,24}(?![\u05D0-\u05EA\uFB1D-\uFB4F])\p{L})"#
    )

    /// Two letters or more, with their marks (Thayer's prints the accents as characters of their own). A maqaf
    /// ties two words, «עַל־פְּנֵי», and after a hyphen stands an ending: «-ους». With each come (1) what is between
    /// it and a word that stands right behind it, and (2) the number printed for it. (Every module prints it
    /// behind the word, one with a mark between that is not seen, U+200E. How the word is said may stand there
    /// too, but only after a bracket: «( חֲזוֹת ) ḥăzôt H2379», and not «παραγίνομαι From G3844».)
    private static let scriptWord: String = {
        let letters = #"\u05D0-\u05F4\uFB1D-\uFB4F\u0370-\u037D\u037F-\u0386\u0388-\u03FF\u1F00-\u1FFF"#, marks = #"\u0591-\u05BD\u05BF\u05C1\u05C2\u05C4\u05C5\u05C7\u0300-\u036F"#
        let word = #"(?<![-~\u2010-\u2013\#(letters)\#(marks)])[\#(letters)][\#(letters)\#(marks)]+"#
        let next = #"(?:(?=([ \u00A0]?[-\u05BE]?[ \u00A0]?)[\#(letters)]))?"#
        let number = #"(?:(?=(?:[\s\u200E\u200F,.()\[\]]{1,5}|\s{0,3}\)\s{0,3}[^\s\d()\[\],.;:]{1,24}\s{1,3})([HG]\d{1,5})(?!\d)))?"#
        return word + next + number
    }()

    static func findLinks(in plain: String) -> [StudyLink] {
        findMatches(in: plain, scriptResolver: nil).compactMap(\.link)
    }

    private static func findMatches(
        in plain: String,
        scriptResolver: ScriptResolver?
    ) -> [Match] {
        var matches: [Match] = []

        // Hebrew / Greek words, resolved through the form index. Runs that cannot be
        // resolved are simply not linked, so an unknown word still reads normally.
        if let scriptResolver,
           let re = try? NSRegularExpression(
               pattern: scriptWord,
               options: []
           ) {
            let ns = NSRange(plain.startIndex..., in: plain)
            var nextWord: Int?
            re.enumerateMatches(in: plain, options: [], range: ns) { result, _, _ in
                guard let result, let range = Range(result.range, in: plain) else { return }
                let word = String(plain[range]), gap = Range(result.range(at: 1)), wasBesideIt = nextWord == result.range.location
                nextWord = gap?.upperBound
                let printed = Range(result.range(at: 2), in: plain).map { StrongNormalizer.normalize(String(plain[$0])) }
                    .flatMap { $0.hasPrefix(HebrewText.isHebrew(word) ? "H" : "G") ? $0 : nil }
                guard let code = scriptResolver(word, printed, gap == nil && !wasBesideIt) else { return }
                matches.append(Match(range: range, link: .strong(code)))
            }
        }

        // Strong: H3068, G26, h430
        if let re = try? NSRegularExpression(pattern: #"\b([HhGg]\d{1,5})\b"#, options: []) {
            let ns = NSRange(plain.startIndex..., in: plain)
            re.enumerateMatches(in: plain, options: [], range: ns) { result, _, _ in
                guard let result,
                      let full = Range(result.range, in: plain),
                      let g1 = Range(result.range(at: 1), in: plain) else { return }
                let code = StrongNormalizer.normalize(String(plain[g1]))
                matches.append(Match(range: full, link: .strong(code)))
            }
        }

        // Universal verse patterns used by e-Sword modules (after HTML strip).
        // 1) "Gén 2:4", "1 Juan 3:16-18", "Php 2:26", "Éxo 17:15"
        // 2) "1Pe 5:13", "1Co 13:4"  (no space after book number)
        // 3) "Gen. 38:11", "Mt. 5:12" (period after abbr)
        // 4) "Luk 5:27-29", "Act 12:12", "Mat 1:16", "Joh 1:1"
        // Optional trailing letter for some Strong bibles is not part of the ref.
        let refPatterns: [String] = [
            // Standard: optional 1/2/3 + letters/period, space, ch:v[-v2]
            #"(?<![\p{L}\p{N}])((?:[123]\s*)?[\p{L}][\p{L}\.]{0,28})\s+(\d{1,3})\s*[:：\.]\s*(\d{1,3})(?:\s*[-–—]\s*(\d{1,3}))?\b"#,
            // Underscore form still present if cleaner missed it: Gén_25:16
            #"(?<![\p{L}\p{N}])((?:[123]\s*)?[\p{L}][\p{L}\.]{0,28})_(\d{1,3})\s*[:：\.]\s*(\d{1,3})(?:\s*[-–—]\s*(\d{1,3}))?\b"#,
        ]

        for pattern in refPatterns {
            guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { continue }
            let ns = NSRange(plain.startIndex..., in: plain)
            re.enumerateMatches(in: plain, options: [], range: ns) { result, _, _ in
                guard let result,
                      var full = Range(result.range, in: plain),
                      let bookR = Range(result.range(at: 1), in: plain),
                      let chR = Range(result.range(at: 2), in: plain),
                      let vR = Range(result.range(at: 3), in: plain) else { return }

                var bookRaw = String(plain[bookR])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                // Strip trailing period: "Gen." → "Gen"
                while bookRaw.hasSuffix(".") {
                    bookRaw = String(bookRaw.dropLast())
                }
                // Reject pure noise / too-short junk before resolve
                let key = BibleBooks.normalizeBookKey(bookRaw)
                guard key.count >= 2 else { return }
                // Avoid matching "v 1:2" / "cap 3:4" style noise
                if ["v", "vs", "vv", "cap", "caps", "ch", "chs", "cf", "ver", "vers", "p", "pp", "n", "nn"].contains(key) {
                    return
                }

                guard let bookNum = BibleBooks.resolveBook(bookRaw),
                      let chapter = Int(plain[chR]),
                      let verse = Int(plain[vR]) else { return }

                var end: Int?
                if result.numberOfRanges > 4, result.range(at: 4).location != NSNotFound,
                   let eR = Range(result.range(at: 4), in: plain) {
                    end = Int(plain[eR])
                }

                // A chapter or verse the book does not have is a typo in the module
                // ("2Th 5:23", "Lev 33:9"): there is nothing to open, but the book name
                // is still shown in the app's language below.
                let chapters = BibleBooks.book(number: bookNum)?.chapters ?? 150
                let opensVerse = (1...chapters).contains(chapter) && (1...200).contains(verse)
                if let e = end, e < verse || e > 200 {
                    // "Gen 1:5-2:3" crosses a chapter: link the first verse and leave
                    // "-2:3" as text, instead of dropping the whole reference.
                    end = nil
                    full = full.lowerBound..<vR.upperBound
                }

                // Rewrite only what cannot be prose that happens to start with an alias:
                // - a lowercase word ("son 3:4") keeps reading as written;
                // - a "." between the numbers is also how Spanish writes decimals and
                //   thousands ("De 2.5 metros", "Son 3.000"): it keeps its old link, unrewritten;
                // - numbers no reference has ("De 9:00", "Job 50.000") are left alone, so only
                //   a plausible typo like "2Th 5:23" is relabelled without a link.
                let looksLikeBook = bookRaw.first.map { $0.isUppercase || $0.isNumber } ?? false
                let dotSeparated = plain[chR.upperBound..<vR.lowerBound].contains(".")
                let rewritable = looksLikeBook && !dotSeparated
                    && (1...150).contains(chapter) && (1...200).contains(verse)
                let display = rewritable
                    ? BibleBooks.appReference(
                        moduleSpelling: bookRaw, book: bookNum,
                        chapter: chapter, verse: verse, verseEnd: end)
                    : nil
                guard opensVerse || display != nil else { return }

                matches.append(Match(
                    range: full,
                    link: opensVerse ? .verse(book: bookNum, chapter: chapter, verse: verse, verseEnd: end) : nil,
                    display: display
                ))
            }
        }

        // Drop overlapping matches (prefer longer / earlier)
        matches.sort { a, b in
            if a.range.lowerBound != b.range.lowerBound {
                return a.range.lowerBound < b.range.lowerBound
            }
            return a.range.upperBound > b.range.upperBound
        }
        var filtered: [Match] = []
        var lastEnd = plain.startIndex
        for m in matches {
            if m.range.lowerBound < lastEnd { continue }
            filtered.append(m)
            lastEnd = m.range.upperBound
        }
        return filtered
    }
}
