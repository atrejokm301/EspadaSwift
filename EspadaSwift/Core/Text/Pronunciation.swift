import Foundation

/// How a Hebrew or Greek word sounds, as a dictionary writes it in Latin letters.
///
/// No two dictionaries mark it alike, and several do not give it: in Tuggy, Chávez, Tamez or Kittel
/// the first Latin word after the lemma is an abbreviation or the definition itself («fut», «Untar»).
/// So a word is taken for the pronunciation only if its letters are the lemma's.
enum Pronunciation {
    /// The first of `candidates` that sounds like `lemma`, without its brackets and commas. Of several
    /// words, only the first if that alone is closer: all of «Beit El», but not of «agapao tal», nor of
    /// «Beit jaRam» where the entry has the rest of the name apart from its בֵּית.
    static func first(of candidates: [String], like lemma: String) -> String? {
        let letters = letters(lemma)
        for candidate in candidates.lazy.map(trimmed) where candidate.count <= 40 {
            let word = trimmed(String(candidate.prefix { $0 != " " }))
            let whole = word == candidate ? nil : difference(candidate, letters)
            if let alone = difference(word, letters) { return (whole ?? .infinity) < alone ? candidate : word }
            if whole != nil { return candidate }
        }
        return nil
    }

    /// `(agapē),` → `agapē`
    private static func trimmed(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "()[]{}<>,.;:!?¡¿«»\"“”‹›-–—")))
    }

    // MARK: - Letters

    /// One letter of the original, the Latin ones that write it, and how much it counts: a vowel, and
    /// a consonant that some write and others leave out («h», «y», «w»), counts for little. (א and ע
    /// have none.)
    private struct Letter {
        let latin: Set<Character>
        let weight: Double
        let hebrew: Bool
    }

    private static let light = 0.3

    private static let consonants: [Character: String] = [
        "ב": "bv", "ג": "g", "ד": "d", "ז": "zs", "ח": "kjhcx", "ט": "t", "כ": "kcqjhx", "ך": "kcqjhx", "ל": "l", "מ": "m", "ם": "m",
        "נ": "n", "ן": "n", "ס": "sc", "פ": "pf", "ף": "pf", "צ": "tszc", "ץ": "tszc", "ק": "qkcgu", "ר": "r", "ש": "sxch", "ת": "t",
        "β": "bv", "γ": "gn", "δ": "d", "ζ": "zds", "θ": "tdzs", "κ": "kcqu", "λ": "l", "μ": "m", "ν": "n", "ξ": "xkcs", "π": "p",
        "ρ": "r", "σ": "s", "ς": "s", "τ": "t", "φ": "fp", "χ": "jckxq", "ψ": "ps",
    ]
    private static let soft: [Character: String] = [
        "ה": "hj", "ו": "vwuob", "י": "yijeo",
        "α": "a", "ε": "e", "η": "eia", "ι": "iye", "ο": "o", "υ": "uyo", "ω": "o",
    ]

    private static func letters(_ lemma: String) -> [Letter] {
        plain(lemma).compactMap { c in
            let hebrew = ("א"..."ת").contains(c)
            if let latin = consonants[c] { return Letter(latin: Set(latin), weight: 1, hebrew: hebrew) }
            return soft[c].map { Letter(latin: Set($0), weight: light, hebrew: hebrew) }
        }
    }

    /// Each letter apart from its accents, breathings and points, however they are written. (Those are
    /// no one's letters.)
    private static func plain(_ s: String) -> [Character] {
        s.decomposedStringWithCanonicalMapping.lowercased().unicodeScalars.map(Character.init)
    }

    /// What the two do not share: the least that has to be left out of either to go through both. nil if
    /// that is more than a small part of the word.
    private static func difference(_ latin: String, _ letters: [Letter]) -> Double? {
        let word = plain(latin).filter { $0.isASCII && $0.isLetter }
        guard let first = letters.first, !word.isEmpty else { return nil }
        // Hebrew writes its vowels as points, or not at all: they say nothing here.
        let vowel = first.hebrew ? 0 : light
        func weight(_ c: Character) -> Double { "aeiou".contains(c) ? vowel : "hyjw".contains(c) ? light : 1 }

        // `next[j]`: the least left out from the next letter of the lemma on, and the word's `j`th on.
        var next = [Double](repeating: 0, count: word.count + 1)
        for j in word.indices.reversed() { next[j] = next[j + 1] + weight(word[j]) }
        for letter in letters.reversed() {
            var here = [Double](repeating: 0, count: word.count + 1)
            here[word.count] = next[word.count] + letter.weight
            for j in word.indices.reversed() {
                here[j] = min(next[j] + letter.weight, here[j + 1] + weight(word[j]))
                guard letter.latin.contains(word[j]) else { continue }
                here[j] = min(here[j], next[j + 1])
                // More than one for one: «sh», «kj», «ph», and the doubled «tsts», «vv».
                guard letter.weight == 1 || letter.latin.contains("v") else { continue }
                var k = j + 1
                while k < word.count, k - j < 5, letter.latin.contains(word[k]) || word[k] == "h" {
                    k += 1
                    here[j] = min(here[j], next[k])
                }
            }
            next = here
        }
        return next[0] <= max(0.35 * letters.reduce(0) { $0 + $1.weight }, 2 * light) ? next[0] : nil
    }
}
