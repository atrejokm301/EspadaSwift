import Foundation

/// The list that closes a Strong entry: the words the RV1960 uses for the number («amar, amigo, amor»).
///
/// Some dictionaries mark it with a colour (`LexiconArticle`), of others there is only the text.
enum GlossList {

    /// The words of a list.
    ///
    /// - «cansar, -se» is «cansar» and «cansarse»; any other ending («calvo, -a») says nothing alone.
    /// - What follows the list is left out: «Cades. Comp.».
    static func words(_ list: String) -> [String] {
        var out: [String] = []
        for (i, piece) in pieces(upToNote(list)).enumerated() {
            // Signs of the printed Strong before a word: «:-ver», «- abuelo», «x patrimonio».
            let word = closed(piece)
                .replacingOccurrences(of: i == 0 ? #"^(?:-\s*|[xX]\s+)"# : #"^[-xX]\s+"#, with: "", options: .regularExpression)
            guard !word.isEmpty else { continue }
            guard word.hasPrefix("-") else {
                out.append(word)
                continue
            }
            if word == "-se" || word.hasPrefix("-se "), let verb = out.last.map(withoutBrackets),
               verb.hasSuffix("r"), !verb.contains(" ") {
                out.append(verb + word.dropFirst())
            }
        }
        return out
    }

    /// `text` at its commas. One inside brackets separates nothing: «(gran, mucho) dolor».
    static func pieces(_ text: String) -> [String] {
        var out = [""]
        var depth = 0
        for c in text {
            if depth == 0, ",;—–".contains(c) {
                out.append("")
                continue
            }
            if "([".contains(c) { depth += 1 }
            if ")]".contains(c) { depth = max(0, depth - 1) }
            out[out.count - 1].append(c)
        }
        return out.map(trimmed)
    }

    /// The list at the end of an entry that marks nothing: what follows its last colon, when all of it
    /// reads like words. Nil for a note («véase DIBHeb 3668»), a reference or a quotation: under
    /// «Traducción en RV1960» those would be shown as translations.
    static func closing(_ plain: String) -> [String]? {
        guard let colon = plain.lastIndex(of: ":") else { return nil }
        let tail = String(plain[plain.index(after: colon)...])
        // «Gén 1:1» has a colon too, and after a list comes a sentence at most: «Véase H4187».
        // (The longest list, of H6213, has 829 characters.)
        guard tail.count <= 2_000, tail.first?.isNumber != true, !plain[..<colon].hasSuffix("nota"),
              tail.count - upToNote(tail).count <= 160 else { return nil }
        let words = words(tail)
        return !words.isEmpty && words.allSatisfy(isWord) ? words : nil
    }

    /// The list without what stands after it: «Mispar. Comp.», «cercar. sug. Véase H5509».
    private static func upToNote(_ list: String) -> String {
        list.range(of: #"(?<=[\p{L})\]])\.\s+(?=[\p{Lu}\p{Lo}\[(«]|(?:\S+\s+){1,3}Véase)"#, options: .regularExpression)
            .map { String(list[..<$0.lowerBound]) } ?? list
    }

    /// A word or a short expression, no sentence: «echar a perder», «(por el) medio», «tener . . . años».
    private static func isWord(_ piece: String) -> Bool {
        let bare = withoutBrackets(piece)
        guard bare.contains(where: \.isLetter), bare.allSatisfy({ $0.isLetter || " -'’.…¿?¡!".contains($0) }) else { return false }
        return bare.split(separator: " ").count(where: { $0.contains(where: \.isLetter) }) <= 7
    }

    private static func withoutBrackets(_ s: String) -> String {
        trimmed(s.replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression))
    }

    /// `piece` up to a bracket that is never closed; nothing when one closes that was never opened.
    private static func closed(_ piece: String) -> String {
        var open: [String.Index] = []
        for i in piece.indices {
            if "([".contains(piece[i]) { open.append(i) }
            if ")]".contains(piece[i]), open.popLast() == nil { return "" }
        }
        return open.first.map { trimmed(String(piece[..<$0])) } ?? piece
    }

    private static func trimmed(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".:"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
