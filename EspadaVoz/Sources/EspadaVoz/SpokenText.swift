import Foundation

/// The languages Espada reads aloud.
public enum SpokenLanguage: String, Sendable, Codable {
    case spanish = "es"
    case greek = "el"
    case hebrew = "he"
}

/// Turns a verse's plain words into what the voice should say.
public enum SpokenText {
    /// The language of a verse by its letters; nil when it has none to read.
    public static func language(of text: String) -> SpokenLanguage? {
        var latin = 0, greek = 0, hebrew = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F: latin += 1
            case 0x370...0x3FF, 0x1F00...0x1FFF: greek += 1
            case 0x5D0...0x5EA: hebrew += 1
            default: break
            }
        }
        guard latin + greek + hebrew > 0 else { return nil }
        if hebrew > max(latin, greek) { return .hebrew }
        return greek > latin ? .greek : .spanish
    }

    public static func prepared(_ text: String, language: SpokenLanguage) -> String {
        let words = switch language {
        case .spanish: text
        case .greek: modernGreek(text)
        case .hebrew: pointedHebrew(text)
        }
        return words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Polytonic Greek in today's spelling, which is what the voice was taught: one accent, no
    /// breathings, no iota subscript, and none at all on a word of one syllable.
    public static func modernGreek(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.value {
            case 0x313, 0x314, 0x343, 0x345, 0x304, 0x306: continue
            case 0x300, 0x342: out.append("\u{301}")
            // The marks an elided word ends in (ἀλλ᾽); the voice would read them as quotes.
            case 0x1FBD, 0x1FBF, 0x2019, 0x2BC, 0x27: continue
            default: out.append(scalar)
            }
        }
        let parts = String(out).split(separator: " ", omittingEmptySubsequences: false)
        return parts.map { part in
            syllables(part) > 1 ? String(part) : String(String.UnicodeScalarView(part.unicodeScalars.filter { $0 != "\u{301}" }))
        }
        .joined(separator: " ").precomposedStringWithCanonicalMapping
    }

    /// Hebrew with its vowels but without the chant marks, and the divine name as it is read in
    /// the synagogue: «Adonai», or «Elohim» where the text gives it the vowels of that word.
    public static func pointedHebrew(_ text: String) -> String {
        var clean = String.UnicodeScalarView()
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.value {
            case 0x591...0x5AF, 0x5BD, 0x5BF, 0x5C0, 0x5C4, 0x5C5, 0x34F, 0x200C...0x200F: continue
            case 0x5BE: clean.append(" ")
            case 0x5C3: clean.append(".")
            default: clean.append(scalar)
            }
        }
        return String(clean).split(separator: " ", omittingEmptySubsequences: false).map { readName(String($0)) }.joined(separator: " ")
    }

    private static func readName(_ word: String) -> String {
        let scalars = Array(word.unicodeScalars)
        let letters = scalars.indices.filter { (0x5D0...0x5EA).contains(scalars[$0].value) }
        let name: [UInt32] = [0x5D9, 0x5D4, 0x5D5, 0x5D4]
        // Only at the end of the word, after at most two small prefixes: never inside another name.
        guard letters.count >= 4, letters.count <= 6, letters.suffix(4).map({ scalars[$0].value }) == name else { return word }
        let start = letters[letters.count - 4], vav = letters[letters.count - 2], last = letters[letters.count - 1]
        let end = scalars[(last + 1)...].firstIndex { !(0x5B0...0x5C7).contains($0.value) } ?? scalars.count
        let asElohim = scalars[vav..<last].contains { $0.value == 0x5B4 }
        func string(_ part: ArraySlice<Unicode.Scalar>) -> String { String(String.UnicodeScalarView(part)) }
        let before = string(scalars[..<start])
        let read = asElohim ? (before.isEmpty ? "אֱלֹהִים" : "אלֹהִים") : (before.isEmpty ? "אֲדֹנָי" : "אדֹנָי")
        return before + read + string(scalars[end...])
    }

    private static func syllables(_ word: Substring) -> Int {
        // Vowels in pairs that sound as one; a diaeresis on the second keeps them apart.
        let pairs: Set<String> = ["αι", "ει", "οι", "υι", "ου", "αυ", "ευ", "ηυ"]
        let vowels: Set<Character> = ["α", "ε", "η", "ι", "ο", "υ", "ω"]
        var letters: [(Character, Bool)] = []
        for scalar in String(word).lowercased().unicodeScalars {
            if scalar == "\u{308}" { if !letters.isEmpty { letters[letters.count - 1].1 = true } }
            else if scalar.properties.isAlphabetic { letters.append((Character(scalar), false)) }
        }
        var count = 0, i = 0
        while i < letters.count {
            defer { i += 1 }
            guard vowels.contains(letters[i].0) else { continue }
            count += 1
            if i + 1 < letters.count, !letters[i + 1].1, pairs.contains("\(letters[i].0)\(letters[i + 1].0)") { i += 1 }
        }
        return count
    }

    /// A verse in pieces the voice reads well (it can repeat words in long ones), cut at the
    /// strongest stop available and never inside a word. Joined with spaces they are the verse.
    public static func pieces(_ text: String, limit: Int = 200) -> [String] {
        var rest = text[...]
        var out: [String] = []
        while rest.count > limit {
            let window = rest.prefix(limit)
            let cut = [".!?", ";:·", ","].lazy.compactMap { stops -> Substring.Index? in
                window.indices.last { i in
                    let next = window.index(after: i)
                    return stops.contains(window[i]) && next < window.endIndex && window[next] == " "
                        && window.distance(from: window.startIndex, to: i) > limit / 4
                }.map { window.index(after: $0) }
            }.first ?? window.lastIndex(of: " ") ?? window.endIndex
            out.append(rest[..<cut].trimmingCharacters(in: .whitespaces))
            rest = rest[cut...].drop(while: \.isWhitespace)
        }
        if !rest.isEmpty { out.append(String(rest)) }
        return out
    }
}
