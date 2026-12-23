import Foundation

/// Finds a verse's words in the text the reader draws.
///
/// The verse open for study is drawn by the same view as every other verse, so nothing on the
/// page moves when it is tapped. Its words come from `VerseTokenizer`, which reads the stored
/// cell by its own route (it leaves out morphology codes, and an interlinear's Greek), so the
/// two are lined up here word by word. A word the reader does not draw is left out; one that
/// appears several times keeps its own place.
enum VerseWordMap {
    struct Place: Equatable, Sendable {
        /// Which of the tokens given.
        let token: Int
        /// Where it stands in the drawn text, in UTF-16 units, as text layout counts them.
        let range: Range<Int>
    }

    /// The text the reader draws, to look for words in: the footnote marks starred out, unit for
    /// unit. A mark stands against its word («creó» and a raised «a»), and is none of it.
    static func text(of runs: [BibleTextRun]) -> String {
        runs.map { $0.kind == .note ? String(repeating: "*", count: $0.text.utf16.count) : $0.text }.joined()
    }

    /// Where each word and Strong number of `tokens` stands in `text`, in reading order.
    static func places(of tokens: [VerseToken], in text: String) -> [Place] {
        let wanted: [(token: Int, text: String)] = tokens.indices.compactMap { i in
            switch tokens[i].kind {
            case .word, .other, .strong: return (i, tokens[i].text)
            case .punctuation, .whitespace: return nil
            }
        }
        guard !wanted.isEmpty else { return [] }
        let drawn = words(in: text)
        guard !drawn.isEmpty else { return [] }

        // The same words in the same order, nearly always: walk in from both ends, and line up
        // only what is left between them.
        var head = 0
        while head < wanted.count, head < drawn.count, wanted[head].text == drawn[head].text { head += 1 }
        var tail = 0
        while tail < wanted.count - head, tail < drawn.count - head,
              wanted[wanted.count - 1 - tail].text == drawn[drawn.count - 1 - tail].text { tail += 1 }

        var out: [Place] = []
        out.reserveCapacity(wanted.count)
        for i in 0..<head { out.append(Place(token: wanted[i].token, range: drawn[i].range)) }
        for (a, b) in longestCommon(
            wanted[head..<(wanted.count - tail)].map(\.text),
            drawn[head..<(drawn.count - tail)].map(\.text)
        ) {
            out.append(Place(token: wanted[head + a].token, range: drawn[head + b].range))
        }
        for i in 0..<tail {
            let k = tail - 1 - i
            out.append(Place(token: wanted[wanted.count - 1 - k].token, range: drawn[drawn.count - 1 - k].range))
        }
        return out
    }

    /// The words of a text as `VerseTokenizer` cuts them, with where each one stands. `numbers`:
    /// also those a Bible writes in figures («144.000»), which open no word study.
    static func words(in text: String, numbers: Bool = false) -> [(text: String, range: Range<Int>)] {
        var out: [(text: String, range: Range<Int>)] = []
        var i = text.startIndex
        var offset = 0
        while i < text.endIndex {
            let ch = text[i]
            guard ch.isLetter || ch == "'" || ch == "’" || ch == "ʻ" || (numbers && ch.isNumber) else {
                offset += ch.utf16.count
                i = text.index(after: i)
                continue
            }
            let start = offset
            var j = i
            while j < text.endIndex {
                let c = text[j]
                guard c.isLetter || c.isNumber || c == "'" || c == "’" || c == "ʻ" || c == "-"
                        || (numbers && isInsideFigure(text, j)) else { break }
                offset += c.utf16.count
                j = text.index(after: j)
            }
            out.append((String(text[i..<j]), start..<offset))
            i = j
        }
        return out
    }

    /// The point or comma of «144.000»: a figure on either side of it.
    private static func isInsideFigure(_ text: String, _ i: String.Index) -> Bool {
        guard text[i] == "." || text[i] == ",", i > text.startIndex else { return false }
        let next = text.index(after: i)
        return text[text.index(before: i)].isNumber && next < text.endIndex && text[next].isNumber
    }

    /// Longest run of equal words in the same order (not necessarily side by side).
    private static func longestCommon(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        guard !a.isEmpty, !b.isEmpty else { return [] }
        // Words as numbers: the table compares each pair once.
        var ids: [String: Int32] = [:]
        func id(_ s: String) -> Int32 {
            if let known = ids[s] { return known }
            ids[s] = Int32(ids.count)
            return ids[s]!
        }
        let x = a.map(id), y = b.map(id)
        let width = y.count + 1
        var table = [Int32](repeating: 0, count: (x.count + 1) * width)
        for i in stride(from: x.count - 1, through: 0, by: -1) {
            for j in stride(from: y.count - 1, through: 0, by: -1) {
                table[i * width + j] = x[i] == y[j]
                    ? table[(i + 1) * width + j + 1] + 1
                    : max(table[(i + 1) * width + j], table[i * width + j + 1])
            }
        }
        var out: [(Int, Int)] = []
        var i = 0, j = 0
        while i < x.count, j < y.count {
            if x[i] == y[j] {
                out.append((i, j))
                i += 1
                j += 1
            } else if table[(i + 1) * width + j] >= table[i * width + j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return out
    }
}
