import Foundation

enum TokenKind: String, Hashable, Sendable {
    case word
    case strong
    case punctuation
    case whitespace
    case other
}

struct VerseToken: Identifiable, Hashable, Sendable {
    let id: String
    let kind: TokenKind
    let text: String
    /// Linked Strong's codes for this Spanish word (from interlinear markup). For a Strong number: the one
    /// meant, where it is printed for another.
    var strongCodes: [String]
    /// None stands after the word: it has that of the word before it, which often is not its own
    /// («para» has the first number of «unigénito G3439, para que G2443»).
    let numberIsGuessed: Bool
    let isWordsOfChrist: Bool
    let isInterlinearSpanish: Bool
    /// For a Strong number: the Spanish word of the verse it stands for.
    let gloss: String?
    /// Set when the token belongs to one of the verse's section titles (which one, in stored
    /// order); nil for the verse's own text. See `BibleTitles`.
    let titleIndex: Int?

    init(
        kind: TokenKind,
        text: String,
        strongCodes: [String] = [],
        numberIsGuessed: Bool = false,
        gloss: String? = nil,
        isWordsOfChrist: Bool = false,
        isInterlinearSpanish: Bool = false,
        titleIndex: Int? = nil,
        idSuffix: String = UUID().uuidString
    ) {
        self.id = "\(kind.rawValue)-\(text)-\(idSuffix)"
        self.kind = kind
        self.text = text
        self.strongCodes = strongCodes
        self.numberIsGuessed = numberIsGuessed
        self.gloss = gloss
        self.isWordsOfChrist = isWordsOfChrist
        self.isInterlinearSpanish = isInterlinearSpanish
        self.titleIndex = titleIndex
    }

    var primaryStrong: String? { strongCodes.first }

    var isTappableWord: Bool {
        kind == .word && text.rangeOfCharacter(from: .letters) != nil
    }
}

extension Array where Element == VerseToken {
    /// The verse's own tokens — its section titles left out — without the spaces a removed
    /// title leaves at either end.
    var verseBody: [VerseToken] {
        Self.trimmed(filter { $0.titleIndex == nil })
    }

    /// The tokens of the verse's `index`-th section title.
    func titleTokens(_ index: Int) -> [VerseToken] {
        Self.trimmed(filter { $0.titleIndex == index })
    }

    private static func trimmed(_ tokens: [VerseToken]) -> [VerseToken] {
        var slice = tokens[...]
        while slice.first?.kind == .whitespace { slice = slice.dropFirst() }
        while slice.last?.kind == .whitespace { slice = slice.dropLast() }
        return Array(slice)
    }
}
