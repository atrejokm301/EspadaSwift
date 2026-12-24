import Foundation

/// The words of the original as they are written, each with its Strong's numbers and how often it has them:
/// what the Hebrew and the Greek inside an entry open («נָשָׂא», «ἠγάπησεν»).
///
/// They are those of the interlinear, by themselves and with what is written on to them («וּבָאָרֶץ» is אֶרֶץ).
/// `StrongIndex` keeps them, and puts to them the words that stand over the entries of the lexicons.
///
/// Measured on 2026-12-24 with 410,000 words from the entries of 74 modules, of which 256,000 are in a text
/// with numbers written the same: of the Hebrew ones 97.8 % open a number they have there and 1.0 % another
/// one, of the Greek 98.8 % and none. It was one in two and three in four while only the letters
/// counted, and of several numbers the lowest: «נָשָׂא», «llevar», opened a town. (That is each word by itself.
/// An entry says more: the number printed with it, and its own.)
struct OriginalForms {
    /// By the word as the interlinear writes it: alone, with what is written on to it, and without the pronoun
    /// that is. (The «אוֹת» of «אוֹתָם» is no «אוֹת», «señal».)
    private(set) var alone: [String: [String: Int]] = [:], joined: [String: [String: Int]] = [:], stems: [String: [String: Int]] = [:]
    /// Verses in which only the others tell which word has which number.
    private var unclear: [[Cell]] = []

    // MARK: - The keys of a word

    /// What a word is looked up by, the surest first: as it is written, by its letters, and by those of a
    /// word with something written on to it.
    static func keys(of word: String) -> [String] {
        let (written, letters) = key(word)
        return [written, letters, letters.map { joinedMark + $0 }].compactMap { $0 }
    }

    private static let joinedMark = "+"

    /// Whether that is a key of a word with something written on to it.
    static func isJoined(_ key: String) -> Bool { key.hasPrefix(joinedMark) }

    /// (Two letters are a word by their vowels or accents alone: «ης» is an ending.)
    private static func key(_ word: String) -> (written: String?, letters: String?) {
        let written = written(word), letters = letters(written)
        return (written != letters && letters.count > 1 ? written : nil, letters.count > 2 ? letters : nil)
    }

    /// What a word that stands by itself is kept under.
    static func ownKeys(of word: String) -> [String] {
        let (written, letters) = key(word)
        return [written, letters].compactMap { $0 }
    }

    /// All of them under their keys, with their numbers and what those weigh: ten for each place in the text, three
    /// where something is written on to the word, and one where a word has lost its pronoun. (An entry says
    /// «יָדָה», «alabar», and seldom «יָדָהּ», «su mano».)
    func forEach(_ body: (_ key: String, _ code: String, _ weight: Int) throws -> Void) rethrows {
        for (words, mark, weight) in [(alone, "", 10), (joined, Self.joinedMark, 3), (stems, "", 1)] {
            for (word, codes) in words {
                let (written, letters) = Self.key(word)
                for key in [written, letters.map { mark + $0 }].compactMap({ $0 }) {
                    for (code, count) in codes { try body(key, code, weight * count) }
                }
            }
        }
    }

    /// With its vowels or accents, and without what one book prints and another does not: the accents for the
    /// reader, the point in a letter, a grave for an acute. (The point of וּ is its vowel.)
    static func written(_ word: String) -> String {
        let scalars = Array(word.decomposedStringWithCanonicalMapping.lowercased().unicodeScalars)
        var out: [Unicode.Scalar] = []
        for (i, scalar) in scalars.enumerated() {
            switch scalar.value {
            case 0x05D5: // «קֹול» is «קוֹל»
                let hasVowel = i + 1 < scalars.count && (0x05B0...0x05BB).contains(scalars[i + 1].value)
                let holam = out.lastIndex { !(0x05C1...0x05C2).contains($0.value) }.flatMap { out[$0].value == 0x05B9 && !hasVowel ? $0 : nil }
                if let holam { out.remove(at: holam) }
                out += holam == nil ? [scalar] : [scalar, "\u{05B9}"]
            case 0x05BC where i > 0 && scalars[i - 1].value == 0x05D5, 0x05B0...0x05BB, 0x05C1, 0x05C2, 0x0301...0x0345: out.append(scalar)
            case 0x05C7: out.append("\u{05B8}")
            case 0x0300: out.append("\u{0301}")
            case 0x05D0...0x05EA, 0x0370...0x0373, 0x0376...0x037D, 0x0391...0x03FF: out.append(finals[scalar] ?? scalar)
            default: continue
            }
        }
        return String(String.UnicodeScalarView(out))
    }

    /// Without those too.
    static func letters(_ word: String) -> String {
        String(String.UnicodeScalarView(written(word).unicodeScalars.filter { !(0x0300...0x0345).contains($0.value) && !(0x05B0...0x05C7).contains($0.value) }))
    }

    /// Vowels, or accents in Greek, and not only the point of a ש.
    static func hasVowels(_ word: String) -> Bool {
        word.unicodeScalars.contains { (0x0300...0x0345).contains($0.value) || (0x05B0...0x05BB).contains($0.value) }
    }

    /// (Where a letter stands in its word says nothing of which it is.)
    private static let finals: [Unicode.Scalar: Unicode.Scalar] = ["ך": "כ", "ם": "מ", "ן": "נ", "ף": "פ", "ץ": "צ", "ς": "σ"]

    // MARK: - The interlinear

    /// A word of the original, or what is written on to one. `place`: which one of the verse it is, in Hebrew.
    struct Word: Equatable {
        var script: String, place = 0, tag = "", code: String? = nil

        /// In the order they are written in.
        fileprivate enum Part: Int { case prefix, word, pronoun }
        fileprivate var part: Part {
            guard place > 0 else { return .word }
            let letters = HebrewParticle.consonants(script)
            // (Of an article after a preposition only the vowel is left: «לָאֲנָשִׁים».)
            return tag.hasPrefix("RB") ? .pronoun : letters.isEmpty || letters.count == 1 && "והבכלמש".contains(letters) ? .prefix : .word
        }
    }

    /// What an interlinear has for one piece of the Spanish: words of the original, and their numbers.
    struct Cell: Equatable {
        var words: [Word] = [], codes: [String] = []

        /// Numbers of several Hebrew words do not stand in the words' order: «seiscientos» is שֵׁשׁ מֵאוֹת, H3967 H8337.
        fileprivate var isUnclear: Bool { !codes.isEmpty && words.count { $0.part == .word && $0.place > 0 } > 1 }

        /// The same with its numbers on the words. `usual`: the one of those that a word has elsewhere.
        fileprivate func numbered(usual: (_ word: String, _ codes: [String]) -> String?) -> Cell {
            var cell = self, left = codes
            func give(_ code: String, to i: Int) {
                cell.words[i].code = code
                if let at = left.firstIndex(of: code) { left.remove(at: at) }
            }
            let mine = words.indices.filter { words[$0].part == .word }
            if isUnclear { for i in mine { if let code = usual(words[i].script, left) { give(code, to: i) } } }
            // As many numbers as words: each has its own. Else some have none, and their tag tells which they are.
            if isUnclear || mine.count != codes.count {
                for i in mine where cell.words[i].code == nil { if let code = OriginalForms.unnumbered[words[i].tag] { give(code, to: i) } }
            }
            let rest = mine.filter { cell.words[$0].code == nil }
            if rest.count == left.count { for (i, code) in zip(rest, isUnclear ? left.reversed() : left) { cell.words[i].code = code } }
            return cell
        }
    }

    /// The cells of a verse. (A text without any, as the Reina-Valera with numbers, gives one with all of those.)
    static func cells(of verse: String) -> [Cell] {
        var all: [Cell] = [], cell = Cell(), script = ""
        for part in verse.utf8.split(separator: UInt8(ascii: "<")) {
            guard let end = part.firstIndex(of: UInt8(ascii: ">")) else { continue }
            let text = Substring(part[part.index(after: end)...])
            switch Substring(part[..<end].prefix { $0 != UInt8(ascii: " ") }).lowercased() {
            case "heb", "grk":
                script = String(text)
            case "/heb": // «<heb>רֵאשִׁית</heb>2», and arrows and dots where there is no word
                guard script.unicodeScalars.contains(where: { (0x05B0...0x05EA).contains($0.value) }) else { continue }
                cell.words.append(Word(script: script.trimmingCharacters(in: CharacterSet(charactersIn: " \u{05BE}")), place: Int(text.prefix(while: \.isNumber)) ?? 0))
            case "/grk": // «<grk>ὁ4 Θεὸς5</grk> ho Theos»
                let words = ModuleTextRepair.restoreGreekCapitals(script, sounds: text).split { $0.isWhitespace || $0.isNumber }
                cell.words += words.filter { $0.unicodeScalars.contains { (0x0370...0x03FF).contains($0.value) || (0x1F00...0x1FFF).contains($0.value) } }.map { Word(script: String($0)) }
            case "num":
                if let code = StrongResolve.normalizeStrong(String(text)) { cell.codes.append(code) }
            case "/num", "sup": // «:XD, NCcSMNH»
                let tags = text.split(separator: ",").map { String($0.drop { $0 == ":" || $0 == " " }.prefix { $0 != " " }) }
                guard tags.count == cell.words.count, tags != [""] else { continue }
                for (i, tag) in tags.enumerated() { cell.words[i].tag = tag }
            case "/blu":
                all.append(cell)
                cell = Cell()
            default: continue
            }
        }
        return cell == Cell() ? all : all + [cell]
    }

    /// The words that the interlinear often leaves without a number («אַחֲרֵי», 565 times), by its grammar tag
    /// for them. (A tagged Hebrew text has these numbers there in 1,593 places of 1,599.)
    private static let unnumbered = [
        "PF": "H310", "PT": "H8432", "Pt": "H8478", "Pb": "H996", "PU": "H413", "PK": "H3644", "PS": "H5668",
        "Aj": "H8033", "Au": "H4605", "Aa": "H3162", "AId": "H349", "AQS": "H5750", "AsT": "H5750",
    ]

    /// Counts the words of a verse. (After the last one, `finish`.)
    mutating func add(_ cells: [Cell]) {
        if cells.contains(where: \.isUnclear) { unclear.append(cells) } else { count(cells.map { $0.numbered { _, _ in nil } }) }
    }

    /// Counts those left for the end.
    mutating func finish() {
        let verses = unclear.map { cells in
            cells.map { cell in
                cell.numbered { word, codes in
                    let known = [alone[word], stems[word]].compactMap { $0 }
                    func places(_ code: String) -> Int { known.reduce(0) { $0 + $1[code, default: 0] } }
                    guard let code = codes.max(by: { places($0) < places($1) }) else { return nil }
                    // (One in ten: what it has once in a hundred places is a misprint.)
                    return places(code) > 0 && 10 * places(code) >= known.reduce(0) { $0 + $1.values.reduce(0, +) } ? code : nil
                }
            }
        }
        unclear = []
        verses.forEach { count($0) }
    }

    /// Counts the words of a verse, each with its number on it.
    private mutating func count(_ cells: [Cell]) {
        var row = cells.flatMap(\.words)
        row.sort { $0.place < $1.place }
        var whole: [Word] = []
        for word in row {
            if let last = whole.last, word.place != last.place + 1 || word.part.rawValue < last.part.rawValue || word.part == .word && last.part == .word {
                count(whole)
                whole = []
            }
            whole.append(word)
        }
        count(whole)
    }

    /// One word as it is written, with all that is on to it.
    private mutating func count(_ parts: [Word]) {
        guard let first = parts.firstIndex(where: { $0.part != .prefix }) else { return }
        let word = parts[first]
        // («לוֹ» has no word of its own: it is «él», as in a Hebrew Bible.)
        guard let code = word.part == .word ? word.code : first > 0 ? HebrewParticle.codes(parts.map(\.script), tags: parts.map(\.tag))?.first : nil else { return }
        if word.part == .word {
            if parts.count > first + 1 { stems[word.script, default: [:]][code, default: 0] += 1 } else { alone[word.script, default: [:]][code, default: 0] += 1 }
        }
        for start in 0...first where parts.count - start > 1 {
            joined[parts[start...].map(\.script).joined(), default: [:]][code, default: 0] += 1
        }
    }
}
