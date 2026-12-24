import EspadaGemma
import Foundation

/// A study text for «Explicar», with what the model has to know to understand it.
struct ExplainableText: Sendable {
    /// The book it is from, as the reader knows it.
    let book: String
    /// The word an article is about, or the passage an introduction is about.
    var topic = ""
    /// The verse or verses a note is about.
    var verse: (reference: String, text: String)?
    let sections: [(title: String, text: String)]
    /// The text instead of `sections`, when it is too long to have been read whole.
    var long: LongEntry?

    /// «Véase Aarón», or only references: there is nothing to explain.
    static func isBare(_ plain: String) -> Bool { plain.utf8.count < 90 || TextPart.isList(plain) }

    /// What the model is asked, one part of the text at a time. (Away from the main thread: a text
    /// can be as long as a book.)
    func questions() async -> [ExplainQuestion] {
        await Task.detached(priority: .userInitiated) {
            TextPart.parts(of: long.map(Self.sections) ?? sections.map { ($0.title, Self.shown($0.text)) }).map { part in
                ExplainQuestion(
                    title: part.title, text: part.text,
                    asked: Explanation.question(text: part.text, book: book, topic: topic, verse: verse))
            }
        }.value
    }

    /// A piece without a title goes on with the section before.
    private static func sections(of long: LongEntry) -> [(title: String, text: String)] {
        var sections: [(title: String, text: String)] = []
        for piece in long.all() {
            if piece.title.isEmpty, !sections.isEmpty {
                sections[sections.count - 1].text += (piece.continues ? " " : "\n\n") + shown(piece.plain)
            } else {
                sections.append((piece.title, shown(piece.plain)))
            }
        }
        return sections
    }

    /// The text as it stands on the screen, with the references written out: what the model copies
    /// is looked for there.
    static func shown(_ plain: String) -> String {
        String(StudyLinkParser.attributed(plain, bodyColor: .primary, linkColor: .primary).characters)
    }
}

extension StudyEntry {
    var isBare: Bool { ExplainableText.isBare(plain) }
}

extension DictEntry {
    /// (Of a long one `plain` is the beginning.)
    var isBare: Bool { ExplainableText.isBare(plain) }
    /// (A book may have two articles with the same word.)
    func explainID(in book: String?) -> String { "\(book ?? "")|\(topic)|\(plain.utf8.count)" }
}

/// A part of a text to be explained.
struct ExplainQuestion: Hashable {
    /// The section it is from, if the text has sections.
    let title: String
    let text: String
    let asked: String
}

extension ExplainableText {
    /// A commentary's note.
    @MainActor
    init(_ entry: StudyEntry, book: String, in session: StudySession) {
        self.book = book
        long = entry.long
        sections = Self.sections(entry.sections, or: entry.plain)
        switch entry.scope {
        case "verse":
            let verses = Self.verses(of: entry.label, or: session.verse)
            let end = verses.count > 1 ? "-\(verses.upperBound)" : ""
            verse = (
                BibleBooks.reference(book: session.book, chapter: session.chapter, verse: verses.lowerBound) + end,
                Self.words(of: verses, in: session)
            )
        case "chapter": topic = BibleBooks.reference(book: session.book, chapter: session.chapter)
        default: topic = BibleBooks.name(for: session.book)
        }
    }

    /// An article of a dictionary or a lexicon. `sections`: those that are drawn instead of its text.
    init(_ entry: DictEntry, sections: [LexiconArticle.Section], book: String) {
        self.book = book
        topic = entry.topic
        long = entry.long
        self.sections = Self.sections(sections, or: entry.plain)
    }

    private static func sections(_ sections: [LexiconArticle.Section], or plain: String) -> [(title: String, text: String)] {
        sections.isEmpty ? [("", plain)] : sections.map { ($0.title, $0.plain) }
    }

    /// «v.14–18»: the first of them, so that a note gets the same explanation from any of its verses.
    static func verses(of label: String, or verse: Int) -> ClosedRange<Int> {
        let ends = label.hasPrefix("v.") ? label.dropFirst(2).split(separator: "–").compactMap { Int($0) } : []
        guard let first = ends.first, let last = ends.last, first < last else { return verse...verse }
        return first...min(last, first + 3)
    }

    /// In Spanish when there is any.
    @MainActor
    private static func words(of verses: ClosedRange<Int>, in session: StudySession) -> String {
        let words = session.chapterVerses.filter { verses.contains($0.verse) }
            .map { session.companionSpanish(for: $0.verse) ?? SpokenVerseText.of($0) }
            .joined(separator: " ")
        return words.count > 700 ? words.prefix(700) + "…" : words
    }
}

extension ModuleStore {
    /// A module's own title.
    func title(of path: String?, or other: String) -> String {
        modules.first { $0.path == path }.map { $0.title.isEmpty ? $0.displayName : $0.title } ?? other
    }
}
