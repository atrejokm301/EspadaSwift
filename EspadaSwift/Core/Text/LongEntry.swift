import Foundation
import Observation

/// An entry too long to be read and drawn in one go, in pieces of about a screen each, which are
/// read and drawn as the reader comes to them.
///
/// «DIOS» in the concordance names 4 060 verses. It used to end with «…» after 120 000 characters of
/// markup, at Deu 12:20, and past 48 000 characters of text no reference was a link: some 3 700
/// entries of a full library lost one or the other, and opened slowly.
@Observable
final class LongEntry: @unchecked Sendable {
    struct Piece: Identifiable, Hashable, Sendable {
        let id: Int
        /// The title of the section that begins with it (`SectionTitleRules`), if one does.
        let title: String
        let plain: String
        /// It goes on in the middle of a paragraph of the piece before.
        let continues: Bool
    }

    /// Those read so far. Only the main thread adds to them.
    private(set) var pieces: [Piece]
    /// All of it has been read.
    private(set) var isWhole: Bool
    /// Its module's section titles stand in it.
    let hasTitles: Bool

    @ObservationIgnored private let cuts: [EntryCut.Piece]
    @ObservationIgnored private let rules: SectionTitleRules?
    /// The first of `cuts` still to be read.
    @ObservationIgnored private var next: Int
    @ObservationIgnored private var reading: Task<Void, Never>?

    /// How many pieces are read at first.
    private static let first = 8

    /// Reads the first pieces: not for the main thread.
    init(_ raw: String, rules: SectionTitleRules?) {
        cuts = EntryCut.pieces(of: raw)
        self.rules = rules
        let first = Self.read(cuts, from: 0, rules: rules, id: 0, count: Self.first)
        pieces = first.pieces
        next = first.next
        isWhole = first.next == cuts.count
        hasTitles = first.pieces.contains { !$0.title.isEmpty }
    }

    /// The text of the pieces read so far, for what only looks at an entry's beginning.
    var beginning: String {
        pieces.flatMap { [$0.title, $0.plain] }.filter { !$0.isEmpty }.joined(separator: " ") + (isWhole ? "" : "…")
    }

    /// Reads on, away from the main thread: three times what there is, so a quick finger does not
    /// come to the end of it, and who only looks at the beginning costs nothing.
    @MainActor
    func readOn() {
        guard reading == nil, !isWhole else { return }
        reading = Task {
            let read = await Task.detached(priority: .userInitiated) { [cuts, rules, next, id = pieces.count] in
                Self.read(cuts, from: next, rules: rules, id: id, count: max(Self.first, id * 3))
            }.value
            pieces += read.pieces
            next = read.next
            isWhole = next == cuts.count
            reading = nil
        }
    }

    /// Every piece, read by itself and not kept: not for the main thread.
    func all() -> [Piece] { Self.read(cuts, from: 0, rules: rules, id: 0, count: .max).pieces }

    private static func read(
        _ cuts: [EntryCut.Piece], from first: Int, rules: SectionTitleRules?, id: Int, count: Int
    ) -> (pieces: [Piece], next: Int) {
        var out: [Piece] = [], next = first
        while next < cuts.count, out.count < count {
            let cut = cuts[next]
            next += 1
            let sections = LexiconArticle.sections(ofPiece: cut.raw, rules: rules, isLast: next == cuts.count)
            for (n, section) in sections.enumerated() where !section.title.isEmpty || !section.plain.isEmpty {
                out.append(Piece(id: id + out.count, title: section.title, plain: section.plain, continues: n == 0 && cut.continues))
            }
        }
        return (out, next)
    }
}

extension LongEntry: Hashable {
    static func == (a: LongEntry, b: LongEntry) -> Bool { a === b }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// Cuts an entry's markup where nothing breaks.
enum EntryCut {
    struct Piece: Equatable, Sendable {
        let raw: String
        /// It goes on in the middle of the paragraph before.
        let continues: Bool
    }

    /// Too long for one text: past so many characters its references are no longer looked for.
    static func isLong(_ raw: String) -> Bool { raw.utf8.count > StudyLinkParser.maxLinkScanChars }

    /// RTF, which old modules store, does not come apart as HTML does.
    static func comesApart(_ raw: String) -> Bool {
        guard !raw.hasPrefix("{"), !raw.contains("\\rtf") else { return false }
        // (Some modern modules leave a stray one in their HTML: `<p>\parEl hombre`. A piece loses it
        // by itself, a group of RTF would come apart.)
        return !raw.contains("\\par") || (raw.contains("<p") || raw.contains("<br")) && !raw.contains("{\\")
    }

    /// `raw` without what is never shown and can take megabytes: the pictures written into their own
    /// tag, styles and scripts. Each leaves a space, as any tag does.
    static func withoutPictures(_ raw: String) -> String {
        var raw = raw
        let bare: String? = raw.withUTF8 { bytes in
            var out: [UInt8] = [], kept = 0, at = 0
            while let open = bytes.place(of: "<", from: at), let close = bytes.place(of: ">", from: open) {
                let tag = Tag(bytes, open)
                var end = close + 1
                if tag.isUnseen, let over = Tag.close(of: tag.name, in: bytes, from: end) {
                    end = over
                } else if end - open < 2_000 {
                    at = end
                    continue
                }
                out += bytes[kept..<open]
                out.append(UInt8(ascii: " "))
                (kept, at) = (end, end)
            }
            guard kept > 0 else { return nil }
            out += bytes[kept...]
            return String(decoding: out, as: UTF8.self)
        }
        return bare ?? raw
    }

    /// `raw` in pieces, each to be read by itself: at the end of a paragraph once it has `text` bytes
    /// of text or `markup` in all; if none ends within twice that, before a reference, at the end of
    /// a sentence or, failing all, between two words. Put together they are `raw`.
    static func pieces(of raw: String, text: Int = 1_000, markup: Int = 4_000) -> [Piece] {
        var raw = raw
        return raw.withUTF8 { bytes in
            var out: [Piece] = []
            var start = 0, at = 0, continues = false
            /// Bytes of text, and elements open inside the line, since `start`.
            var shown = 0, depth = 0
            /// Where it could be cut: at the last paragraph's end, or since there is enough.
            var paragraph: Int?, reference: Int?, sentence: Int?, words: Int?, gap: Int?

            func cut(at place: Int, continues goesOn: Bool) {
                out.append(Piece(raw: String(decoding: bytes[start..<place], as: UTF8.self), continues: continues))
                (start, at, continues) = (place, place, goesOn)
                (shown, depth) = (0, 0)
                (paragraph, reference, sentence, words, gap) = (nil, nil, nil, nil, nil)
            }

            while at < bytes.count {
                let enough = shown >= text || at - start >= markup
                if bytes[at] == UInt8(ascii: "<"), let close = bytes.place(of: ">", from: at) {
                    let tag = Tag(bytes, at)
                    if tag.isParagraph {
                        // `<p>` begins one, `</p>` and `<br>` end one.
                        let place = tag.closes || tag.name == "br" || tag.name == "hr" ? close + 1 : at
                        depth = 0
                        if place > start {
                            if enough {
                                cut(at: place, continues: false)
                                continue
                            }
                            paragraph = place
                        }
                    } else if tag.isInline {
                        if enough, depth == 0, reference == nil, tag.name == "ref", !tag.closes { reference = at }
                        depth = tag.closes ? max(0, depth - 1) : depth + 1
                    }
                    at = close + 1
                } else {
                    if enough, bytes[at].isSpace {
                        if gap == nil { gap = at + 1 }
                        // Not inside «Gén 1:5», nor «1 Cor».
                        if depth == 0, at > start, !bytes[at - 1].isDigit, at + 1 < bytes.count, !bytes[at + 1].isDigit {
                            if words == nil { words = at + 1 }
                            if sentence == nil, bytes[at - 1].endsSentence, bytes[at + 1].beginsSentence { sentence = at + 1 }
                        }
                    }
                    shown += 1
                    at += 1
                }
                if shown >= 2 * text || at - start >= 2 * markup {
                    if let paragraph {
                        cut(at: paragraph, continues: false)
                    } else if let place = reference ?? sentence ?? words ?? gap {
                        cut(at: place, continues: true)
                    }
                }
            }
            if start < bytes.count { out.append(Piece(raw: String(decoding: bytes[start...], as: UTF8.self), continues: continues)) }
            return out
        }
    }

    /// A tag's name, in small letters, and what it does to the text.
    private struct Tag {
        let name: String
        let closes: Bool

        init(_ bytes: UnsafeBufferPointer<UInt8>, _ open: Int) {
            var at = open + 1
            closes = at < bytes.count && bytes[at] == UInt8(ascii: "/")
            if closes { at += 1 }
            var letters: [UInt8] = []
            while at < bytes.count, letters.count < 12, let letter = bytes[at].asLetterOrDigit {
                letters.append(letter)
                at += 1
            }
            name = String(decoding: letters, as: UTF8.self)
        }

        var isParagraph: Bool { Self.paragraphs.contains(name) }
        var isInline: Bool { Self.inline.contains(name) }
        var isUnseen: Bool { !closes && Self.unseen.contains(name) }

        private static let paragraphs: Set = [
            "p", "br", "hr", "div", "li", "ul", "ol", "tr", "table", "dl", "dt", "dd", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6",
        ]
        private static let inline: Set = [
            "ref", "num", "heb", "grk", "blu", "red", "span", "font", "a", "b", "i", "u", "em", "strong", "sup", "sub", "small", "big",
        ]
        private static let unseen: Set = ["style", "script", "head"]

        /// After the tag that closes `name`.
        static func close(of name: String, in bytes: UnsafeBufferPointer<UInt8>, from place: Int) -> Int? {
            var at = place
            while let open = bytes.place(of: "<", from: at), let end = bytes.place(of: ">", from: open) {
                let tag = Tag(bytes, open)
                if tag.closes, tag.name == name { return end + 1 }
                at = open + 1
            }
            return nil
        }
    }
}

private extension UnsafeBufferPointer<UInt8> {
    func place(of character: Unicode.Scalar, from start: Int) -> Int? {
        guard let baseAddress, start < count,
              let found = memchr(baseAddress + start, Int32(character.value), count - start) else { return nil }
        return UnsafeRawPointer(found) - UnsafeRawPointer(baseAddress)
    }
}

private extension UInt8 {
    var isSpace: Bool { self == 32 || self == 10 || self == 13 || self == 9 }
    var isDigit: Bool { self >= 48 && self <= 57 }
    var endsSentence: Bool { self == UInt8(ascii: ".") || self == UInt8(ascii: "?") || self == UInt8(ascii: "!") }
    /// A capital, a tag, or what is not ASCII («¿», «¡», «Á»).
    var beginsSentence: Bool { (65...90).contains(self) || self == UInt8(ascii: "<") || self > 127 }
    var asLetterOrDigit: UInt8? {
        switch self {
        case 97...122, 48...57: self
        case 65...90: self + 32
        default: nil
        }
    }
}
