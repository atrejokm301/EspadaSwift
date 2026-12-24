import Foundation

/// The words of a verse that carry a colour of their own, apart from the colour of the whole verse.
///
/// A mark is not kept as a place in a text. Every Bible words a verse its own way, a module is
/// replaced by a newer copy, and the reader's text changes with its footnote letters: a place
/// would end up on other words. It is kept once, with the verse's words as they stood where it was
/// made, and any other page finds those words among its own.
enum WordHighlights {
    /// Words marked in one go, and the verse as it was worded there.
    struct Wording: Codable, Equatable, Sendable {
        /// The verse's words, with a space between them.
        let text: String
        /// Which word → `HighlightColor.rawValue`. Empty for one that has lost its colour since, or
        /// had it from a mark made before: the rest is still told by it. The words never change,
        /// so nothing done to another mark can take this one from a Bible that shows it.
        var colors: [Int: String]

        fileprivate var words: [String] { text.split(separator: " ").map(String.init) }
        /// How many words the verse has.
        var length: Int { text.utf8.count { $0 == UInt8(ascii: " ") } + 1 }

        /// One the app could have made itself: words of a verse, with colours it knows.
        var isSound: Bool {
            let places = words.indices
            return colors.keys.allSatisfy(places.contains) && colors.values.contains { !$0.isEmpty }
                && colors.values.allSatisfy { $0.isEmpty || HighlightColor(rawValue: $0) != nil }
        }

        /// Without the phrases that have no colour left; nil when none has.
        fileprivate var kept: Wording? {
            var kept = self
            for stretch in WordHighlights.stretches(of: Set(colors.keys)) where stretch.allSatisfy({ colors[$0] == "" }) {
                for word in stretch { kept.colors[word] = nil }
            }
            return kept.colors.isEmpty ? nil : kept
        }
    }

    /// Words side by side in one colour: one stroke of the marker.
    struct Stroke: Equatable, Sendable {
        let words: ClosedRange<Int>
        let color: HighlightColor
    }

    /// The colour of each marked word of a page whose words are `page`, whatever Bible it was marked
    /// in. (Should two marks meet on one word, the one made in this text shows.)
    static func colors(of wordings: [Wording], on page: [String]) -> [Int: HighlightColor] {
        let own = page.joined(separator: " ")
        let marks = zip(wordings, places(of: wordings, on: page))
        return (marks.filter { $0.0.text != own } + marks.filter { $0.0.text == own }).reduce(into: [:]) { out, mark in
            for (word, place) in mark.1 { out[place] = mark.0.colors[word].flatMap(HighlightColor.init) }
        }
    }

    /// `wordings` with the `picked` words of `page` in `color`, or without any when it is nil.
    static func marking(
        _ picked: Set<Int>, _ color: HighlightColor?, on page: [String], in wordings: [Wording]
    ) -> [Wording] {
        let picked = picked.filter(page.indices.contains)
        var out = wordings, bare = picked
        // A word that shows a colour changes where that was given to it, and so in every Bible.
        for (i, places) in places(of: wordings, on: page).enumerated() {
            for (word, place) in places where picked.contains(place) {
                out[i].colors[word] = color?.rawValue ?? ""
                bare.remove(place)
            }
        }
        // Those without any are a mark of their own, told by the whole stroke they are part of now:
        // «la» beside a «casa» marked before is no less «la casa» than marked with it.
        if let color, !bare.isEmpty {
            var shown = colors(of: out, on: page)
            for word in bare { shown[word] = color }
            let words = strokes(of: shown).filter { $0.color == color && !bare.isDisjoint(with: $0.words) }.flatMap(\.words)
            out.append(Wording(
                text: page.joined(separator: " "),
                colors: Dictionary(uniqueKeysWithValues: words.map { ($0, bare.contains($0) ? color.rawValue : "") })
            ))
        }
        return out.compactMap(\.kept)
    }

    /// `wordings` with the marks of another one besides, where its words have no colour yet.
    static func adding(_ other: Wording, to wordings: [Wording]) -> [Wording] {
        let page = other.words, shown = colors(of: wordings, on: page)
        let bare = other.colors.filter { page.indices.contains($0.key) && shown[$0.key] == nil }
        return HighlightColor.allCases.reduce(wordings) { out, color in
            let words = Set(bare.filter { $0.value == color.rawValue }.keys)
            return words.isEmpty ? out : marking(words, color, on: page, in: out)
        }
    }

    /// The marked words side by side in one colour, in reading order.
    static func strokes(of colors: [Int: HighlightColor]) -> [Stroke] {
        Set(colors.values).flatMap { color in
            stretches(of: Set(colors.filter { $0.value == color }.keys)).map { Stroke(words: $0, color: color) }
        }
        .sorted { $0.words.lowerBound < $1.words.lowerBound }
    }

    /// Words side by side as one stretch, in reading order.
    static func stretches(of words: Set<Int>) -> [ClosedRange<Int>] {
        IndexSet(words).rangeView.map { ClosedRange($0) }
    }

    /// For each wording, where those of its words that have a colour (one this version of the app
    /// knows) stand on a page: which word → which of the page's.
    private static func places(of wordings: [Wording], on page: [String]) -> [[Int: Int]] {
        // (A verse can have many marks made in one Bible.)
        var known: [String: [Int: Int]] = [:]
        return wordings.map { wording in
            let words = wording.words
            let colored = wording.colors.filter { words.indices.contains($0.key) && HighlightColor(rawValue: $0.value) != nil }
            guard !colored.isEmpty else { return [:] }
            guard words != page else { return colored.reduce(into: [:]) { $0[$1.key] = $1.key } }
            let pairs = known[wording.text] ?? pairs(words, page)
            known[wording.text] = pairs
            return stretches(of: Set(wording.colors.keys.filter(words.indices.contains))).reduce(into: [:]) { out, stretch in
                let found = stretch.filter { pairs[$0] != nil }
                // «a su» alone is not the «a su Hijo unigénito» that was marked.
                guard found.count == stretch.count || found.contains(where: { !SmallWords.contains(plain(words[$0])) }) else { return }
                for word in found where colored[word] != nil { out[word] = pairs[word] }
            }
        }
    }

    /// Which word of one text is which of the other, whatever accents and capitals each one uses.
    ///
    /// It is the same both ways round and whatever is marked, so a mark goes back by the way it
    /// came. (With its words looked for by themselves on the way back, one changed in another Bible
    /// was changed on a neighbour in its own, or not at all.)
    ///
    /// Measured on 4 400 verses whose words carry Strong numbers, from RVR1960 to LBLA: 99.8 % of
    /// the words that say something are the same word there, and 95.9 % of the small ones.
    static func pairs(_ one: [String], _ other: [String]) -> [Int: Int] {
        // (It takes a while, and is asked for over and over as marks are drawn, made and added. Not
        // joined by spaces: «la hija» of an interlinear is one of its words.)
        let texts = (one + ["\u{2}"] + other).joined(separator: "\u{1}") as NSString
        if let known = knownPairs.object(forKey: texts) { return known.pairs }
        let pairs = paired(one, other)
        knownPairs.setObject(Pairs(pairs), forKey: texts, cost: one.count + other.count)
        return pairs
    }

    private final class Pairs {
        let pairs: [Int: Int]
        init(_ pairs: [Int: Int]) { self.pairs = pairs }
    }
    /// (Any thread can use it, and it lets go when memory is short. In words: some thousand verses, or
    /// thirty as long as a chapter.)
    nonisolated(unsafe) private static let knownPairs: NSCache<NSString, Pairs> = {
        let cache = NSCache<NSString, Pairs>()
        cache.totalCostLimit = 200_000
        return cache
    }()

    private static func paired(_ one: [String], _ other: [String]) -> [Int: Int] {
        let first = one.map(plain), second = other.map(plain)
        guard !second.lexicographicallyPrecedes(first) else {
            return paired(other, one).reduce(into: [:]) { $0[$1.value] = $1.key }
        }
        let says = first.map { !SmallWords.contains($0) }
        // Words as numbers: the table compares each pair.
        var ids: [String: Int] = [:]
        for word in first + second where ids[word] == nil { ids[word] = ids.count }
        let a = first.map { ids[$0] }, b = second.map { ids[$0] }

        // In the same order, as many as can be, a small word for half of one; and of the ways to do
        // that, the one that leaves the most of them side by side, a small word above all with the
        // one after it («la casa», and not the «la» of another).
        // (The longest there is, Daniel 12:13 with what some Bibles add to it, has 3 000 words in each.
        // Beyond that the table would take all the memory.)
        guard a.count * b.count <= 10_000_000 else { return [:] }
        let width = b.count + 1
        /// The most from a word of each on; and the most when the two before them are a pair.
        var most = [Int32](repeating: 0, count: (a.count + 1) * width), going = most
        func pair(_ i: Int, _ j: Int) -> Int32 { (says[i] ? 1000 : 500) + going[(i + 1) * width + j + 1] }
        func beside(_ i: Int) -> Int32 { i > 0 && says[i] && !says[i - 1] ? 2 : 1 }
        for i in a.indices.reversed() {
            for j in b.indices.reversed() {
                let without = max(most[(i + 1) * width + j], most[i * width + j + 1])
                most[i * width + j] = a[i] == b[j] ? max(without, pair(i, j)) : without
                going[i * width + j] = a[i] == b[j] ? max(without, pair(i, j) + beside(i)) : without
            }
        }
        var out: [Int: Int] = [:], taken = Set<Int>()
        var i = 0, j = 0, goesOn = false
        while i < a.count, j < b.count {
            if a[i] == b[j], goesOn ? going[i * width + j] == pair(i, j) + beside(i) : most[i * width + j] == pair(i, j) {
                out[i] = j
                taken.insert(j)
                (i, j, goesOn) = (i + 1, j + 1, true)
            } else {
                if most[(i + 1) * width + j] >= most[i * width + j + 1] { i += 1 } else { j += 1 }
                goesOn = false
            }
        }

        // Then what stands elsewhere in the sentence, the longest piece first, where there is no
        // doubt which it is. (Not in a text as long as a chapter, where it takes half a second; and
        // there is an end to it, for one written to keep it busy.)
        guard a.count * b.count <= 250_000 else { return out }
        var steps = 0
        func common(_ i: Int, _ j: Int) -> Int {
            var count = 0
            while i + count < a.count, j + count < b.count, a[i + count] == b[j + count],
                  out[i + count] == nil, !taken.contains(j + count) { count += 1 }
            steps += count + 1
            return count
        }
        while true {
            var piece = (i: 0, j: 0, count: 0)
            for i in a.indices where out[i] == nil {
                for j in b.indices where a[i] == b[j] {
                    guard steps < 5_000_000 else { return out }
                    let count = common(i, j)
                    guard count > piece.count, says[i..<(i + count)].contains(true),
                          a.indices.count(where: { common($0, j) >= count }) == 1,
                          b.indices.count(where: { common(i, $0) >= count }) == 1 else { continue }
                    piece = (i, j, count)
                }
            }
            guard piece.count > 0 else { return out }
            for k in 0..<piece.count {
                out[piece.i + k] = piece.j + k
                taken.insert(piece.j + k)
            }
        }
    }

    /// Without accents, capitals, a Hebrew word's points (which `.diacriticInsensitive` leaves), the
    /// sigma a Greek word ends with, which capitals do not have, or the quotation mark that closes
    /// on a word, which is an apostrophe to the reader's text.
    private static func plain(_ word: String) -> String {
        var bare = String.UnicodeScalarView()
        bare.append(contentsOf: word.decomposedStringWithCanonicalMapping.unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark })
        return String(bare).lowercased().replacing("ς", with: "σ").trimmingCharacters(in: CharacterSet(charactersIn: "'’ʻ-"))
    }
}

/// A verse's words as the reader draws them: what a mark can stand on. With Strong numbers among
/// them they are the same words, counted the same.
struct VerseWords: Equatable, Sendable {
    struct Word: Equatable, Sendable {
        let text: String
        /// Where it stands in the drawn text, in UTF-16 units, as text layout counts them: in two
        /// pieces when a number cuts it («Bet H1008 -el»).
        let pieces: [Range<Int>]
    }

    /// The drawn text, with what is none of the verse's own (footnote letters, Strong numbers)
    /// starred out, unit for unit.
    let text: String
    let words: [Word]
    /// Where its Strong numbers stand, when they are shown.
    let codes: [Range<Int>]

    /// `reading`: the same verse without its numbers, when `runs` has them. Its words are the ones
    /// that count: a number cuts some in two.
    init(_ runs: [BibleTextRun], reading: [BibleTextRun]? = nil) {
        var text = "", codes: [Range<Int>] = []
        /// Where its letters and stops stand. Only the spaces between them change with the numbers.
        var ink: [Int] = []
        for run in runs {
            let from = text.utf16.count
            let drawn = run.kind == .text ? run.text : String(repeating: "*", count: run.text.utf16.count)
            text += drawn
            if run.kind == .strong {
                codes.append(from..<text.utf16.count)
            } else {
                ink += Self.ink(drawn).map { from + $0 }
            }
        }
        self.text = text
        self.codes = codes
        // (A quotation mark that stands alone is cut as a word.)
        let read = codes.isEmpty ? text : VerseWordMap.text(of: reading ?? runs.filter { $0.kind != .strong })
        let found = VerseWordMap.words(in: read, numbers: true).filter { $0.text.contains { $0.isLetter || $0.isNumber } }
        guard !codes.isEmpty else {
            words = found.map { Word(text: $0.text, pieces: [$0.range]) }
            return
        }
        /// How many letters and stops stand before each place of the text without numbers.
        var before = [0]
        let inked = Set(Self.ink(read))
        for place in 0..<read.utf16.count { before.append(before[place] + (inked.contains(place) ? 1 : 0)) }
        words = found.map { word in
            let letters = ink[min(before[word.range.lowerBound], ink.count)..<min(before[word.range.upperBound], ink.count)]
            return Word(text: word.text, pieces: IndexSet(letters).rangeView.map { $0 })
        }
    }

    private static func ink(_ text: String) -> [Int] {
        text.utf16.enumerated().filter { UnicodeScalar($0.element).map(CharacterSet.whitespacesAndNewlines.contains) != true }.map(\.offset)
    }

    var list: [String] { words.map(\.text) }

    /// Which word stands at a place of the drawn text; for a Strong number, the word before it.
    func index(at place: Range<Int>) -> Int? {
        words.lastIndex { ($0.pieces.first?.lowerBound ?? .max) <= place.lowerBound }
    }
}
