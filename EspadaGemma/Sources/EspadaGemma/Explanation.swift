import Foundation

/// One idea of a study text: the book's own words, and the same said simply.
public struct ExplainedLine: Codable, Hashable, Sendable {
    public var phrase: String
    public var meaning: String

    public init(phrase: String, meaning: String) {
        self.phrase = phrase
        self.meaning = meaning
    }
}

/// How the model is asked, and what is taken of its answer.
///
/// Asked freely it wrote well and got one sentence in nine wrong: who did what, a name, a century. So it
/// copies a phrase of the book first and then says that phrase in simple words: 2 of 162 lines wrong. A
/// line whose phrase does not stand in the book is not shown.
public enum Explanation {
    public static let rules = """
        Ayudas a un lector de la Biblia a entender lo que dice un libro de estudio. Recibes el versículo que está leyendo y el texto del libro.
        Elige las 3 o 4 ideas más importantes del texto del libro. Para cada idea escribe una línea así:
        «frase corta copiada exactamente del texto del libro» = lo mismo en palabras sencillas, de todos los días.
        Reglas:
        - Lo que escribes después del signo = dice lo mismo que la frase copiada y nada más.
        - Conserva los nombres propios y quién hace cada cosa.
        - Si el texto duda o da varias opiniones, dilo.
        - Sin títulos y sin nada más.
        """

    /// `topic`: the word an article is about. `verse`: what a note is about; without it the model
    /// guesses who «él» is.
    public static func question(text: String, book: String, topic: String = "", verse: (reference: String, text: String)? = nil) -> String {
        let topic = topic.isEmpty ? "" : ", «\(topic)»"
        let words = Set(text.split { !$0.isLetter })
        let names = bibles.filter { words.contains($0.name[...]) }.map { "\($0.name) es \($0.meaning)" }
        let key = names.isEmpty ? "" : "\n\nAbreviaturas: \(names.joined(separator: "; "))."
        let book = "Texto del libro (\(book)\(topic)): «\(text)»\(key)\n\n"
        guard let verse, !verse.text.isEmpty else { return book + "Explícame el texto del libro." }
        // (Told only «Explícame el texto del libro», it sometimes explained the verse. Told only not
        // to, it sometimes forgot to copy the phrases.)
        return "Versículo, \(verse.reference): «\(verse.text)»\n\n" + book
            + "Explícame el texto del libro, no el versículo, con líneas «frase copiada del libro» = lo mismo en palabras sencillas."
    }

    /// The short names of Bibles that it takes for something else, «la versión de la máquina» or «una
    /// palabra griega». (It knows LXX, RVR and the like, and explains worse when it is told them.)
    private static let bibles: [(name: String, meaning: String)] = [
        ("VM", "la Versión Moderna, una Biblia en español"),
        ("VHA", "la Versión Hispanoamericana, una Biblia en español"),
        ("Vg", "la Vulgata, la Biblia en latín")
    ]

    /// The ideas in what has been written so far. `isWhole`: nothing more comes, so its last line is
    /// whole too.
    public static func lines(in answer: String, isWhole: Bool, of text: PhraseFinder) -> [ExplainedLine] {
        var written = answer.components(separatedBy: .newlines)
        if !isWhole { written.removeLast() }
        var lines: [ExplainedLine] = []
        for line in written.lazy.compactMap({ read($0, text) })
        where !lines.contains(where: { $0.phrase == line.phrase || PhraseFinder.isSame($0.meaning, line.meaning) }) {
            lines.append(line)
        }
        return lines
    }

    /// `«frase» = lo mismo`, however it wrote the marks.
    private static func read(_ line: String, _ text: PhraseFinder) -> ExplainedLine? {
        let line = line.replacing(#/^\s*(\d+[.)]|[-•*])\s+/#, with: "").replacing("*", with: "")
        // (The phrase may have a «=» of its own: it is the longest that stands in the book.)
        for sign in line.ranges(of: "=").reversed() {
            guard let phrase = text.phrase(String(line[..<sign.lowerBound])) else { continue }
            var meaning = line[sign.upperBound...].trimmingCharacters(in: .whitespaces)
            if let first = meaning.first, let last = meaning.last, "«\"“".contains(first), "»\"”".contains(last), meaning.count > 2 {
                // Around all of it, and not «Abba» quiere decir «padre».
                let inside = meaning.dropFirst().dropLast(), next = inside.first { "«“»”\"".contains($0) }
                if next.map("«“".contains) ?? true { meaning = String(inside) }
            }
            guard !PhraseFinder.isSame(meaning, phrase) else { return nil }
            return ExplainedLine(phrase: phrase, meaning: meaning.prefix(1).uppercased() + meaning.dropFirst())
        }
        return nil
    }
}

/// Finds a phrase in a text by its letters and numbers alone: not by its accents or capitals, nor by
/// the marks and spaces between its words.
public struct PhraseFinder: Sendable {
    private let text: String
    private let letters: [Unicode.Scalar]
    /// Where in the text the character of each letter stands.
    private let places: [String.Index]

    public init(_ text: String) {
        var letters: [Unicode.Scalar] = [], places: [String.Index] = []
        letters.reserveCapacity(text.utf8.count)
        places.reserveCapacity(text.utf8.count)
        for place in text.indices {
            Self.fold(text[place]) {
                letters.append($0)
                places.append(place)
            }
        }
        self.text = text
        self.letters = letters
        self.places = places
    }

    /// Where the phrase stands, or each of its pieces when it leaves words out with «…»; none if any
    /// of them is not there.
    public func ranges(of phrase: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for piece in phrase.split(separator: #/…|\.\.\.|\[\.*\]/#) {
            let wanted = Self.letters(of: piece)
            // Fewer than four say nothing, but for a word of the original that stands by itself:
            // «φῶς», «סָגַר» (whose vowels are points).
            let isShort = wanted.count < 4
            if isShort, wanted.count < 2 || wanted.contains(where: \.isASCII) { continue }
            guard let first = place(of: wanted, asWord: isShort) else {
                if isShort { continue }
                return []
            }
            found.append(closed(places[first]..<text.index(after: places[first + wanted.count - 1])))
        }
        return found
    }

    /// With the mark beside it that goes with one inside: «(Gén 1:5)».
    private func closed(_ range: Range<String.Index>) -> Range<String.Index> {
        var range = range
        for (open, close) in [("(", ")"), ("[", "]"), ("«", "»"), ("“", "”")] as [(Character, Character)] {
            let opened = text[range].count { $0 == open }, closed = text[range].count { $0 == close }
            if opened > closed, range.upperBound < text.endIndex, text[range.upperBound] == close {
                range = range.lowerBound..<text.index(after: range.upperBound)
            } else if closed > opened, range.lowerBound > text.startIndex, text[text.index(before: range.lowerBound)] == open {
                range = text.index(before: range.lowerBound)..<range.upperBound
            }
        }
        return range
    }

    /// The phrase as the text has it.
    func phrase(_ phrase: String) -> String? {
        let found = ranges(of: phrase)
        return found.isEmpty ? nil : found.map { text[$0].split(whereSeparator: \.isWhitespace).joined(separator: " ") }.joined(separator: " … ")
    }

    /// The same words, or none at all.
    static func isSame(_ a: String, _ b: String) -> Bool {
        let a = letters(of: a[...])
        return a.isEmpty || a == letters(of: b[...])
    }

    private func place(of wanted: [Unicode.Scalar], asWord: Bool) -> Int? {
        guard wanted.count <= letters.count else { return nil }
        return (0...(letters.count - wanted.count)).first { start in
            let end = start + wanted.count
            return letters[start] == wanted[0] && letters[start..<end].elementsEqual(wanted)
                && (!asWord || isEdge(start) && isEdge(end))
        }
    }

    /// Whether something other than a letter stands before this one.
    private func isEdge(_ n: Int) -> Bool {
        n == 0 || n == letters.count || places[n - 1] < places[n] && text.index(after: places[n - 1]) < places[n]
    }

    private static func letters(of text: Substring) -> [Unicode.Scalar] {
        var letters: [Unicode.Scalar] = []
        for character in text { fold(character) { letters.append($0) } }
        return letters
    }

    private static func fold(_ character: Character, _ add: (Unicode.Scalar) -> Void) {
        if let ascii = character.asciiValue {
            if character.isLetter { add(Unicode.Scalar(ascii | 0x20)) } else if character.isNumber { add(Unicode.Scalar(ascii)) }
            return
        }
        for scalar in String(character).lowercased().decomposedStringWithCompatibilityMapping.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .lowercaseLetter, .uppercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber:
                // (The sigma that ends a word.)
                add(scalar == "ς" ? "σ" : scalar)
            default: break
            }
        }
    }
}

/// A study text in parts that the model reads one at a time.
public struct TextPart: Hashable, Sendable {
    /// The section it is from, if the text has sections.
    public var title: String
    public var text: String

    /// As long as the longest text it was tried with. Counted without putting accents and Hebrew points
    /// together with their letters: each takes room in the model.
    public static let longest = 3_000
    /// Less than this is no part of its own.
    static let shortest = 80

    /// References and little else, or a concordance's verses: of these there is nothing to explain.
    public static func isList(_ text: String) -> Bool { isReferences(text) || isConcordance(text) }

    /// Verse after verse: its reference, the few words around the one it is about, and the Strong
    /// number of that. Without the rest of the verse some came out saying the opposite.
    private static func isConcordance(_ text: String) -> Bool {
        var verses = 0, numbers = 0, all = 0
        var last: Unicode.Scalar = " ", beforeIt: Unicode.Scalar = " "
        for scalar in text.unicodeScalars.prefix(8_000) {
            all += 1
            if ("0"..."9").contains(scalar) {
                if last == ":", ("0"..."9").contains(beforeIt) { verses += 1 }
                if last == "G" || last == "H", !beforeIt.properties.isAlphabetic, !("0"..."9").contains(beforeIt) {
                    // (A lexicon has the number first.)
                    if verses == 0 { return false }
                    numbers += 1
                }
            }
            if all == 100, verses == 0 { return false }
            (beforeIt, last) = (last, scalar)
        }
        return verses > 1 && numbers * 3 >= verses * 2 && (38...66).contains(all / verses)
    }

    /// Of these the model makes something up.
    private static func isReferences(_ text: String) -> Bool {
        // The letters of its words, without the names of books: those before a number.
        var words = 0, word = 0, isOver = false, all = 0
        for scalar in text.unicodeScalars.prefix(8_000) {
            // (It may be a definition with pages of references after it.)
            if all == 1_000, (words + word) * 7 >= all { return false }
            all += 1
            switch scalar {
            case "0"..."9": word = 0
            case " ", ".", "_", "\u{A0}": isOver = true
            case "a"..."z", "A"..."Z", "\u{C0}"..."\u{1FFF}", "\u{FB1D}"...:
                if isOver { (words, word, isOver) = (words + word, 0, false) }
                word += 1
            default: (words, word) = (words + word, 0)
            }
        }
        return (words + word) * 7 < all
    }

    /// Without the lists, unless there is nothing else.
    private static func withoutLists<Part>(_ parts: [Part], _ text: (Part) -> String) -> [Part] {
        let rest = parts.filter { !isList(text($0)) }
        return rest.isEmpty ? parts : rest
    }

    /// One part when all of it fits; otherwise each section by itself, a long one in several.
    public static func parts(of sections: [(title: String, text: String)], upTo longest: Int = longest) -> [TextPart] {
        let sections = withoutLists(
            sections.map { ($0.title.trimmingCharacters(in: .whitespacesAndNewlines), $0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
                .filter { !$0.1.isEmpty }, \.1)
        let whole = sections.map { title, text in title.isEmpty ? text : "\(title)\n\(text)" }.joined(separator: "\n\n")
        guard whole.unicodeScalars.count > longest else { return whole.isEmpty ? [] : [TextPart(title: "", text: whole)] }
        var parts: [TextPart] = []
        for (title, text) in sections {
            for piece in cut(text, upTo: longest * text.count / text.unicodeScalars.count) {
                if piece.count < shortest, let last = parts.last, last.text.count + piece.count < longest {
                    parts[parts.count - 1].text += "\n\n" + (title.isEmpty ? piece : "\(title)\n\(piece)")
                } else {
                    parts.append(TextPart(title: title, text: piece))
                }
            }
        }
        return withoutLists(parts, \.text)
    }

    /// Pieces of about the same length, each to the end of a paragraph, or of a sentence, or of a word.
    static func cut(_ text: String, upTo longest: Int) -> [String] {
        var rest = text[...], left = text.count, pieces: [String] = []
        while left > longest {
            let length = left / ((left + longest - 1) / longest)
            let least = length * 7 / 10, most = min(longest, length * 13 / 10)
            let window = rest.dropFirst(least).prefix(most - least)
            let aim = rest.index(rest.startIndex, offsetBy: length)
            func nearest(_ ends: [String.Index]) -> String.Index? {
                ends.min { abs(rest.distance(from: aim, to: $0)) < abs(rest.distance(from: aim, to: $1)) }
            }
            let end = nearest(window.indices.filter { window[$0].isNewline })
                ?? nearest(window.ranges(of: #/[.!?…»”")\]]\s/#).map(\.lowerBound))
                ?? nearest(window.indices.filter { window[$0].isWhitespace })
                ?? rest.index(before: aim)
            let next = rest.index(after: end)
            pieces.append(rest[..<next].trimmingCharacters(in: .whitespacesAndNewlines))
            left -= rest.distance(from: rest.startIndex, to: next)
            rest = rest[next...]
        }
        pieces.append(rest.trimmingCharacters(in: .whitespacesAndNewlines))
        return pieces.filter { !$0.isEmpty }
    }
}
