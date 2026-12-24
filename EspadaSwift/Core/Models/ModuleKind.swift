import Foundation

enum ModuleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case bible
    case commentary
    case dictionary
    case lexicon
    case reference

    var id: String { rawValue }

    var spanishTitle: String {
        switch self {
        case .bible: return "Biblias"
        case .commentary: return "Comentarios"
        case .dictionary: return "Diccionarios"
        case .lexicon: return "Léxicos"
        case .reference: return "Referencias"
        }
    }

    var singularTitle: String {
        switch self {
        case .bible: return "Biblia"
        case .commentary: return "Comentario"
        case .dictionary: return "Diccionario"
        case .lexicon: return "Léxico"
        case .reference: return "Referencia"
        }
    }

    static func from(fileExtension ext: String) -> ModuleKind? {
        switch ext.lowercased() {
        case "bbli", "bblx", "bbl": return .bible
        case "cmti", "cmtx", "cmt": return .commentary
        case "dcti", "dctx", "dct": return .dictionary
        case "lexi", "lexx", "lex": return .lexicon
        case "refi", "refx", "ref": return .reference
        default: return nil
        }
    }
}

struct ModuleInfo: Identifiable, Hashable, Codable, Sendable {
    var id: String { path }
    let path: String
    let filename: String
    let title: String
    let abbreviation: String
    let kind: ModuleKind
    let encrypted: Bool
    let hasStrongs: Bool
    let version: Int
    /// Encoding health measured at catalog time. `nil` when not yet sampled (huge files
    /// are skipped on the lightweight scan) or when read from an older meta cache.
    let health: ModuleHealth?

    init(
        path: String,
        filename: String,
        title: String,
        abbreviation: String,
        kind: ModuleKind,
        encrypted: Bool,
        hasStrongs: Bool,
        version: Int,
        health: ModuleHealth? = nil
    ) {
        self.path = path
        self.filename = filename
        self.title = title
        self.abbreviation = abbreviation
        self.kind = kind
        self.encrypted = encrypted
        self.hasStrongs = hasStrongs
        self.version = version
        self.health = health
    }

    var displayName: String {
        abbreviation.isEmpty ? title : abbreviation
    }

    var subtitle: String {
        title == abbreviation ? filename : title
    }
}

/// A section title a Bible stores inside a verse's text («El pacto de Dios con Abraham»,
/// «Salmo de David.»), cut out so it can be drawn as a heading (see `BibleTitles`).
struct VerseTitle: Hashable, Sendable {
    /// The verse whose cell stores it.
    let verse: Int
    /// Which of that verse's titles it is, in stored order — the number the tokenizer gives
    /// the title's words (`VerseToken.titleIndex`).
    let index: Int
    let kind: BibleTitles.Kind
    let plain: String

    /// Drawn lighter: an italic-only title (psalm titles) or a parallel passage «(Mr. 13.24-37)».
    var isMinor: Bool { kind == .minor || BibleTitles.isParallelPassage(plain) }
}

struct VerseRow: Identifiable, Hashable, Sendable {
    var id: Int { verse }
    let verse: Int
    /// The whole stored cell, titles included: what the tagged twin, the interlinear and the
    /// concordance read.
    let raw: String
    let tokens: [VerseToken]
    /// The verse's own text, without its section titles.
    let plain: String
    /// `raw` without its section titles (`raw` itself when it has none): what the reader draws.
    let body: String
    /// True when `body` was cut out of an RTF cell: the reader then cleans it as RTF even if,
    /// without its title group, it no longer looks like RTF.
    let bodyIsRTF: Bool
    /// `raw` with its titles wrapped in `BibleTitles` marks, for tokenizing; nil without titles.
    let markedRaw: String?
    /// The titles this verse stores, in order.
    let titles: [VerseTitle]
    /// Drawn above this verse: the verse before's `next` titles, then its own.
    var headings: [VerseTitle] = []
    /// Drawn after this verse: its own `next` titles, when it is the chapter's last verse.
    var trailing: [VerseTitle] = []

    init(
        verse: Int,
        raw: String,
        tokens: [VerseToken],
        plain: String,
        body: String? = nil,
        bodyIsRTF: Bool = false,
        markedRaw: String? = nil,
        titles: [VerseTitle] = []
    ) {
        self.verse = verse
        self.raw = raw
        self.tokens = tokens
        self.plain = plain
        self.body = body ?? raw
        self.bodyIsRTF = bodyIsRTF
        self.markedRaw = markedRaw
        self.titles = titles
    }
}

struct StudyEntry: Identifiable, Hashable, Sendable {
    let id: String
    let scope: String
    let label: String
    let plain: String
    let html: String
    /// The note cut at its section titles, when the commentary is a combined work whose
    /// titles were learned (a Catena's «San Agustín, de sermone Domini»); empty otherwise.
    let sections: [LexiconArticle.Section]
    /// True when the module's section titles were already learned when this note was read
    /// (whether or not it has any): a note read before that is read again when they arrive.
    let titlesWereKnown: Bool
    /// The whole note in pieces, when it is too long to draw in one go; drawn instead of the rest.
    let long: LongEntry?

    init(
        scope: String, label: String, plain: String, html: String,
        sections: [LexiconArticle.Section] = [],
        titlesWereKnown: Bool = false,
        long: LongEntry? = nil
    ) {
        self.id = "\(scope)-\(label)-\(plain.hashValue)"
        self.scope = scope
        self.label = label
        self.plain = plain
        self.html = html
        self.sections = sections
        self.titlesWereKnown = titlesWereKnown
        self.long = long
    }
}

/// What the interlinear, which is mostly a Reina-Valera, has in Spanish for a word of another Bible.
struct InterlinearWord: Codable, Hashable, Sendable {
    let word: String
    let isReinaValera: Bool
    /// What it is a form of, if that was looked up: «venir», for a «vino» that is no wine.
    var lemma: String?

    var sentence: String { "En \(isReinaValera ? "la Reina-Valera" : "el interlineal"): «\(word)»\(lemma.map { ", de «\($0)»" } ?? "")" }
}

struct DictEntry: Identifiable, Hashable, Sendable {
    var id: String { topic }
    let topic: String
    let plain: String
    let html: String
    /// Hebrew/Greek lemma extracted from the article (any .lexi / .dcti module).
    let originalScript: String
    /// Latin-letter pronunciation / transliteration (any module that provides it).
    let pronunciation: String
    /// RV1960 Spanish glosses marked by the publisher, in article order.
    let glosses: [String]
    /// Publisher sections when one entry compiles several dictionaries (Multiléxico).
    let sections: [LexiconArticle.Section]
    /// True when `sections` hold the whole entry (cut at the module's learned titles), so a
    /// view may draw them instead of `plain` without losing text.
    let sectionsCoverEntry: Bool
    /// True when the module's section titles were already learned when this entry was read
    /// (whether or not it has any): an entry read before that is read again when they arrive.
    let titlesWereKnown: Bool
    /// Other Strong codes this article cross-references.
    let strongRefs: [String]
    /// The whole entry in pieces, when it is too long to draw in one go; drawn instead of the rest.
    let long: LongEntry?
    /// Set when the Strong bridge found this concept article through the tapped word's Strong
    /// code (amó → AMAR by G25), shown as «relacionado · G25».
    var relatedStrong: String?
    /// Set when it was found by the Spanish that the interlinear has for the word tapped: «Huerto» for
    /// «jardín», "garden" or גַּן.
    var wordThere: InterlinearWord?

    init(
        topic: String,
        plain: String,
        html: String,
        originalScript: String = "",
        pronunciation: String = "",
        glosses: [String] = [],
        sections: [LexiconArticle.Section] = [],
        sectionsCoverEntry: Bool = false,
        titlesWereKnown: Bool = false,
        strongRefs: [String] = [],
        long: LongEntry? = nil
    ) {
        self.topic = topic
        self.plain = plain
        self.html = html
        self.originalScript = originalScript
        self.pronunciation = pronunciation
        self.glosses = glosses
        self.sections = sections
        self.sectionsCoverEntry = sectionsCoverEntry
        self.titlesWereKnown = titlesWereKnown
        self.strongRefs = strongRefs
        self.long = long
    }
}

enum SelectionSource: String, Sendable {
    case wordTap
    case strongTap
    case verseChange
    case search
    case navigation
}

enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case bible
    case commentary
    case dictionary
    case lexicon
    case library

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bible: return "Biblia"
        case .commentary: return "Coment."
        case .dictionary: return "Diccio."
        case .lexicon: return "Léxico"
        case .library: return "Módulos"
        }
    }

    var systemImage: String {
        switch self {
        case .bible: return "book.fill"
        case .commentary: return "text.bubble.fill"
        case .dictionary: return "character.book.closed.fill"
        case .lexicon: return "globe.europe.africa.fill"
        case .library: return "square.stack.3d.up.fill"
        }
    }
}
