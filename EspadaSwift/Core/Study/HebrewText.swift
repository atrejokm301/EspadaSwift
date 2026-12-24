import Foundation

/// The words of a Bible in Hebrew, each found in the interlinear by its letters and its place.
///
/// Such a Bible has no numbers, and a word tapped in it was looked for among Spanish ones. But the
/// interlinear prints the same text with the number of every word. It has them in the order of the
/// Spanish, each with its place in the Hebrew («<heb>רֵאשִׁית</heb>2»). Back in that order and without
/// vowels, the two are the same row of letters in nine verses of ten, and nearly so in the others.
enum HebrewText {
    static func isHebrew(_ word: String) -> Bool { !letters(word).isEmpty }

    /// The consonants of a word, a final letter as any other: ן is a נ.
    static func letters(_ word: String) -> [Character] {
        HebrewParticle.consonants(word.decomposedStringWithCanonicalMapping).map { finals[$0] ?? $0 }
    }

    private static let finals: [Character: Character] = ["ך": "כ", "ם": "מ", "ן": "נ", "ף": "פ", "ץ": "צ"]

    /// With its vowels, each a letter of its own.
    private static func written(_ word: String) -> [Character] {
        word.decomposedStringWithCanonicalMapping.unicodeScalars.map { finals[Character($0)] ?? Character($0) }
    }

    /// Where an interlinear may have a verse that is not the same under its own number, the likeliest
    /// first. A psalm's title is a verse in Hebrew, or two. And some chapters begin elsewhere (Éx 8,
    /// Nm 17, Ez 21, Jl 3): a verse is then as far from the end of its chapter, or from the beginning of
    /// the book.
    /// - Parameters:
    ///   - here: the last verse of each chapter of the book, in the Bible that is read.
    ///   - there: the same in the interlinear.
    static func places(of verse: Int, in chapter: Int, here: [Int: Int], there: [Int: Int]) -> [(chapter: Int, verse: Int)] {
        /// That verse of a chapter, counted on into those before or after it.
        func place(_ chapter: Int, _ verse: Int) -> (chapter: Int, verse: Int)? {
            var (chapter, verse) = (chapter, verse)
            while let last = there[chapter], verse > last { (chapter, verse) = (chapter + 1, verse - last) }
            while verse < 1, let last = there[chapter - 1] { (chapter, verse) = (chapter - 1, verse + last) }
            return verse > 0 && there[chapter] != nil ? (chapter, verse) : nil
        }
        let longer = there[chapter, default: 0] - here[chapter, default: 0]
        let before = here.reduce(0) { $1.key < chapter ? $0 + $1.value : $0 }
        return [
            place(chapter, verse - 1), place(chapter, verse + longer), place(chapter, verse - 2), place(chapter, verse + 1), place(1, before + verse),
        ].compactMap { $0 }
    }

    /// Whether a verse is in Hebrew, and not in another language with a word or two of it: the name of
    /// God, the letters over the parts of a psalm.
    static func isInHebrew(_ words: [String]) -> Bool { 2 * words.count(where: isHebrew) >= words.count }

    /// How much an interlinear's verse is that text, from 0 to 1. Not at all if it lacks more than one of
    /// its letters in five; and little if it has many others, as a long verse that a short one is found in.
    static func agreement(_ words: [String], with tokens: [InterlinearToken]) -> Double {
        let row = words.flatMap(letters), there = pieces(of: tokens).flatMap(\.letters), same = pairs(row, there).count
        return row.isEmpty || 5 * same < 4 * row.count ? 0 : 2 * Double(same) / Double(row.count + there.count)
    }

    /// The numbers of the word at `index` of `words`, all those of its verse, the one that says most
    /// first, and how the interlinear writes it. nil where that has none for it, or another text (a
    /// Targum).
    /// - Parameters:
    ///   - others: the verse's numbers in other Bibles, for a word that shares its number with another.
    ///   - headword: what a dictionary has over a number.
    static func numbers(
        at index: Int, of words: [String], in tokens: [InterlinearToken], others: () -> [String] = { [] }, headword: (String) -> String?
    ) -> (codes: [String], script: String)? {
        guard words.indices.contains(index) else { return nil }
        let mine = words.map(letters), word = mine[index], pieces = pieces(of: tokens)
        guard !word.isEmpty else { return nil }

        // How many of its letters are of each piece.
        var found: [Int: Int] = [:]
        if isInHebrew(words) {
            let row = mine.flatMap { $0 }, same = pairs(row, pieces.flatMap(\.letters))
            guard 5 * same.count >= 4 * row.count else { return nil }
            let owners = pieces.indices.flatMap { p in pieces[p].letters.map { _ in p } }
            let start = mine[..<index].reduce(0) { $0 + $1.count }
            for (here, at) in same where (start..<start + word.count).contains(here) { found[owners[at], default: 0] += 1 }
        } else {
            // The rest of the verse says nothing of its place: the very same word only.
            let same = pieces.indices.filter { !pieces[$0].isWrittenOn && pieces[$0].letters == word }
            if let piece = same.dropFirst(mine[..<index].count { $0 == word }).first ?? same.last { found[piece] = word.count }
        }
        // The pieces that are in it, most of their letters at least.
        let own = found.filter { 5 * $1 >= 3 * pieces[$0].letters.count }

        guard let piece = own.filter({ !pieces[$0.key].isWrittenOn }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key else {
            // Of what is written on to a word only: «לוֹ», a preposition and its pronoun.
            let parts = own.keys.sorted().map { pieces[$0] }
            guard own.values.reduce(0, +) == word.count,
                  let codes = HebrewParticle.codes(parts.map(\.script), tags: parts.map(\.tag)) else { return nil }
            return (codes, parts.map(\.script).joined())
        }

        // Two words that share a Spanish one («trescientos»): a number is of the one that is written
        // like it, and that of a name of two («בֵּית לֶחֶם») is of both. (Alone in its cell, any likeness
        // will do: תֵּת is נָתַן. But the number of אֲנִי is that of the נִי written on to שְׁאָלוּנִי.)
        let letters = pieces[piece].letters, all = pieces.filter { $0.token == pieces[piece].token }, cell = all.filter { !$0.isWrittenOn }
        let writtenOn = all.filter(\.isWrittenOn).flatMap { HebrewParticle.codes([$0.script], tags: [$0.tag]) ?? [] }
        let right = TaggedTwin.primaryFirst(tokens[pieces[piece].token].strongs).filter { code in
            if writtenOn.contains(code) { return false }
            guard let headword = headword(code) else { return cell.count == 1 }
            let mine = likeness(letters, headword)
            if cell.count == 1 { return mine > 0 }
            return mine >= 0.5 && (headword.contains(where: isBetweenWords) || !cell.contains { likeness($0.letters, headword) > mine })
        }
        // Or together they are one word of the dictionary: a name, and its number is another Bible's
        // («עִמָּנוּ אֵל» has that of אֵל).
        let whole = all.flatMap(\.letters)
        if cell.count > 1, let name = others().first(where: { !right.contains($0) && headword($0).map(self.letters) == whole }) {
            return ([name], all.map(\.script).joined())
        }
        if !right.isEmpty { return (right, pieces[piece].script) }

        // None is its own: the one of the verse that it is by its letters. (By more of them where another
        // word of its cell is more like it: רַבִּים has the ending of יָמִים, תֵּדַע the root of יָדֹעַ.)
        var best: (code: String, likeness: Double, weight: Double, written: Int)?
        for code in Set(others() + tokens.flatMap(\.strongs)).sorted() {
            guard let headword = headword(code) else { continue }
            let likeness = likeness(letters, headword), weight = weight(self.letters(headword))
            let isAnothers = cell.contains { self.likeness($0.letters, headword) > likeness }
            guard likeness > (isAnothers ? 0.84 : 0.8), 5 * weight >= 2 * self.weight(letters) else { continue }
            // (And of two with the same letters the one that is written like it: עִם or עַם.)
            let written = pairs(written(pieces[piece].script), self.written(headword)).count
            if best.map({ ($0.likeness, $0.weight, $0.written) < (likeness, weight, written) }) ?? true { best = (code, likeness, weight, written) }
        }
        return best.map { ([$0.code], pieces[piece].script) }
    }

    /// A word of the interlinear, one of those of `token`, or what is written on to one: a prefix or
    /// a pronoun, which has no number.
    private struct Piece {
        var place: Int, token: Int, script: String, letters: [Character], tag: String
        /// (מִן is a word, though its short form is a prefix.)
        var isWrittenOn: Bool { HebrewParticle.isPiece(script, tag: tag) && letters != ["מ", "נ"] }
    }

    /// In the order of the Hebrew.
    private static func pieces(of tokens: [InterlinearToken]) -> [Piece] {
        var out: [Piece] = []
        for (t, token) in tokens.enumerated() where token.scripts.count == token.places.count {
            for (i, script) in token.scripts.enumerated() {
                let tag = token.scripts.count == token.tags.count ? token.tags[i] : ""
                for word in script.split(whereSeparator: isBetweenWords) {
                    out.append(Piece(place: token.places[i], token: t, script: String(word), letters: letters(String(word)), tag: tag))
                }
            }
        }
        return out.enumerated().sorted { ($0.element.place, $0.offset) < ($1.element.place, $1.offset) }.map(\.element)
    }

    private static func isBetweenWords(_ character: Character) -> Bool { character.isWhitespace || character == "\u{05BE}" }

    /// How much of a dictionary's word is in one of a text, in its order: nearly all of מוּת in תמתו.
    /// (A little less in a longer one: יוֹם is as much in רַבִּים as in יָמִים.)
    private static func likeness(_ word: [Character], _ headword: String) -> Double {
        headword.split(whereSeparator: isBetweenWords).map { part in
            let part = letters(String(part))
            // The heaviest row of letters that both have.
            var row = [Double](repeating: 0, count: word.count + 1)
            for letter in part {
                var before = 0.0
                for (i, other) in word.enumerated() {
                    let old = row[i + 1]
                    row[i + 1] = max(old, row[i], letter == other ? before + weight([letter]) : 0)
                    before = old
                }
            }
            return part.isEmpty ? 0 : row[word.count] / weight(part) - weight(word) / 100
        }.max() ?? 0
    }

    /// (Those that Hebrew drops, as the ו of מוּת, say little of what word it is.)
    private static func weight(_ letters: [Character]) -> Double {
        letters.reduce(0) { $0 + ("אהוינ".contains($1) ? 0.25 : 1) }
    }

    /// The letters that two rows have in common, in their order.
    private static func pairs(_ a: [Character], _ b: [Character]) -> [(Int, Int)] {
        guard a != b else { return a.indices.map { ($0, $0) } }
        var gone = Set<Int>(), new = Set<Int>()
        for step in b.difference(from: a) {
            switch step {
            case .remove(let at, _, _): gone.insert(at)
            case .insert(let at, _, _): new.insert(at)
            }
        }
        return Array(zip(a.indices.filter { !gone.contains($0) }, b.indices.filter { !new.contains($0) }))
    }
}
