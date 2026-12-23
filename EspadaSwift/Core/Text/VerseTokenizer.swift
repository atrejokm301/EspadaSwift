import Foundation

enum VerseTokenizer {
    /// Tokenize e-Sword scripture for tappable Spanish words + Strong chips.
    ///
    /// `titleMarks`: the text is a verse whose section titles were wrapped by
    /// `BibleTitles.marked`. Only then are the title marks read; in any other text the same
    /// characters are the module's own and stay ordinary text (a module cannot forge them).
    static func tokenize(rawScripture: String, verse: Int, titleMarks: Bool = false) -> [VerseToken] {
        let marked = ESwordText.wordsToMarkers(rawScripture)
        guard !marked.isEmpty else { return [] }

        // Prefer Spanish-first stream when interlinear blu markers exist. Only an interlinear
        // carries Strong numbers beside them: NVI, RVA 1989 or Recobro color their footnote marks
        // blue, and there the mark was all that was left of the verse's words.
        let hasBlu = marked.contains("⟦BLU:") && marked.contains("⟦STRONG:")
        let stream = hasBlu ? interlinearFocused(marked) : marked
        // The iRV: each number right before its gloss, the original's words between one pair and
        // the next.
        let numbersFirst = hasBlu && stream.range(of: #"⟦BLU:[^⟧]*⟧\s*⟦STRONG:"#, options: .regularExpression) == nil

        var draft: [MutableToken] = []
        var inWOC = false
        // Section titles (`BibleTitles.marked`): their words stay in the verse's one word
        // list, in place, and only carry which title they belong to.
        var title: Int?
        var titlesSeen = 0
        var i = stream.startIndex

        while i < stream.endIndex {
            if titleMarks, stream[i...].hasPrefix(BibleTitles.openMark) {
                title = titlesSeen
                titlesSeen += 1
                i = stream.index(i, offsetBy: BibleTitles.openMark.count)
                continue
            }
            if titleMarks, stream[i...].hasPrefix(BibleTitles.closeMark) {
                title = nil
                i = stream.index(i, offsetBy: BibleTitles.closeMark.count)
                continue
            }
            if stream[i...].hasPrefix("⟦WOC⟧") {
                inWOC = true
                i = stream.index(i, offsetBy: 5)
                continue
            }
            if stream[i...].hasPrefix("⟦/WOC⟧") {
                inWOC = false
                i = stream.index(i, offsetBy: 6)
                continue
            }
            if stream[i...].hasPrefix("⟦STRONG:") {
                if let end = stream[i...].range(of: "⟧") {
                    let inner = stream[stream.index(i, offsetBy: 8)..<end.lowerBound]
                    let code = String(inner).uppercased()
                    draft.append(.init(kind: .strong, text: code, woc: inWOC, blu: false, title: title))
                    i = end.upperBound
                    continue
                }
            }
            if stream[i...].hasPrefix("⟦BLU:") {
                if let end = stream[i...].range(of: "⟧") {
                    let inner = stream[stream.index(i, offsetBy: 5)..<end.lowerBound]
                    let numbers = numbersFirst ? numbersJustBefore(draft) : []
                    let start = draft.count
                    appendWords(String(inner), woc: inWOC, blu: true, title: title, into: &draft)
                    give(numbers, to: start..<draft.count, in: &draft)
                    i = end.upperBound
                    continue
                }
            }
            // A cross-reference inside the verse or its title («(Mr. 1.1-8)»): its text, not
            // the marker («⟦REF:Mr 1:1-8⟧» used to be drawn as it stands).
            if stream[i...].hasPrefix("⟦REF:") {
                if let end = stream[i...].range(of: "⟧") {
                    let inner = stream[stream.index(i, offsetBy: 5)..<end.lowerBound]
                    appendWords(String(inner), woc: inWOC, blu: false, title: title, into: &draft)
                    i = end.upperBound
                    continue
                }
            }

            let ch = stream[i]
            if hasBlu, ch == gap {
                draft.append(.init(kind: .other, text: "", woc: inWOC, blu: false, title: title))
                i = stream.index(after: i)
                continue
            }
            if ch.isWhitespace {
                var j = i
                while j < stream.endIndex && stream[j].isWhitespace {
                    j = stream.index(after: j)
                }
                draft.append(.init(kind: .whitespace, text: " ", woc: inWOC, blu: false, title: title))
                i = j
                continue
            }

            if ch.isLetter || ch == "'" || ch == "’" || ch == "ʻ" {
                var j = i
                while j < stream.endIndex {
                    let c = stream[j]
                    if c.isLetter || c.isNumber || c == "'" || c == "’" || c == "ʻ" || c == "-" {
                        j = stream.index(after: j)
                    } else {
                        break
                    }
                }
                let word = String(stream[i..<j])
                if StrongNormalizer.looksLikeStrong(word) {
                    draft.append(.init(kind: .strong, text: word.uppercased(), woc: inWOC, blu: false, title: title))
                } else {
                    draft.append(.init(kind: .word, text: word, woc: inWOC, blu: false, title: title))
                }
                i = j
                continue
            }

            // punctuation / other
            draft.append(.init(kind: .punctuation, text: String(ch), woc: inWOC, blu: false, title: title))
            i = stream.index(after: i)
        }

        linkStrongs(&draft)
        nameNumbers(&draft)
        draft.removeAll { $0.kind == .other && $0.text.isEmpty }

        // Drop e-Sword morphology leftovers (VqAmSM3, vaw3ms, NPDSMN, …) — never Spanish.
        draft = draft.filter { tok in
            if tok.kind == .word || tok.kind == .other {
                if StrongResolve.isMorphologyCode(tok.text) { return false }
            }
            return true
        }

        return draft.enumerated().map { idx, t in
            VerseToken(
                kind: t.kind,
                text: t.text,
                strongCodes: t.linkedStrongs,
                numberIsGuessed: t.numberIsGuessed,
                gloss: t.gloss,
                isWordsOfChrist: t.woc,
                isInterlinearSpanish: t.blu,
                titleIndex: t.title,
                idSuffix: "\(verse)-\(idx)"
            )
        }
    }

    // MARK: - Private

    private struct MutableToken {
        var kind: TokenKind
        var text: String
        var woc: Bool
        var blu: Bool
        var title: Int?
        var linkedStrongs: [String] = []
        var numberIsGuessed = false
        var gloss: String?
    }

    /// Stands where `interlinearFocused` left out the original's words: a number before it is
    /// not that of the Spanish after it.
    private static let gap: Character = "\u{E0FF}"

    /// The numbers that stand right before what comes next, by their place.
    private static func numbersJustBefore(_ draft: [MutableToken]) -> [Int] {
        var out: [Int] = []
        for i in draft.indices.reversed() {
            if draft[i].kind == .strong { out.append(i) } else if draft[i].kind != .whitespace { break }
        }
        return out.reversed()
    }

    /// The iRV sets each number before its Spanish («H7225 principio H1254 creó»): both are told
    /// whose they are. Looked for after the word, as in the other Bibles, «principio» opened the
    /// entry of «creó», and so on through the verse.
    private static func give(_ numbers: [Int], to words: Range<Int>, in draft: inout [MutableToken]) {
        guard !numbers.isEmpty else { return }
        let codes = TaggedTwin.primaryFirst(numbers.map { draft[$0].text })
        for i in words where draft[i].kind == .word { draft[i].linkedStrongs = codes }
        let gloss = mainWord(words.map { draft[$0] })
        for i in numbers { draft[i].gloss = gloss }
    }

    /// The word a gloss of several is looked up by: «principio» of «en el principio».
    private static func mainWord(_ tokens: [MutableToken]) -> String? {
        tokens.filter { $0.kind == .word && StrongResolve.isPlausibleSpanishGloss($0.text) }
            .max { $0.text.count < $1.text.count }?.text
    }

    /// The Spanish word each number stands for: the one it was set after or, where that is the
    /// Greek or Hebrew word, the gloss that follows. A verse repeats its numbers, and the first
    /// word with the same one was named for all of them («Luz» for the article of «camino»).
    private static func nameNumbers(_ draft: inout [MutableToken]) {
        for i in draft.indices where draft[i].kind == .strong && draft[i].gloss == nil {
            let title = draft[i].title
            guard let before = draft[..<i].last(where: { $0.kind == .word || $0.kind == .other }),
                  before.kind == .word, before.title == title else { continue }
            if !isOriginalScript(before.text) {
                draft[i].gloss = StrongResolve.isPlausibleSpanishGloss(before.text) ? before.text : nil
                continue
            }
            let after = draft[(i + 1)...].drop { $0.kind == .strong || $0.kind == .whitespace }
            draft[i].gloss = mainWord(Array(after.prefix {
                $0.kind != .strong && $0.title == title && !isOriginalScript($0.text)
            }))
        }
    }

    private static func isOriginalScript(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            (0x0370...0x03FF).contains($0.value) || (0x1F00...0x1FFF).contains($0.value)
                || (0x0590...0x05FF).contains($0.value) || (0xFB1D...0xFB4F).contains($0.value)
        }
    }

    /// Keep Spanish (blu) + Strong markers; drop most Greek/translit noise already partially cleaned.
    private static func interlinearFocused(_ marked: String) -> String {
        // Keep STRONG, BLU, WOC markers and punctuation between them; strip long latin translit runs without blu.
        // After cleanToMarkers, Greek tags are gone; leftover is often "gar Houtô" etc.
        // Strategy: only emit BLU contents, STRONG markers, WOC, and light punctuation from original order via regex scan.
        var out = ""
        var i = marked.startIndex
        while i < marked.endIndex {
            if marked[i...].hasPrefix("⟦") {
                if let end = marked[i...].range(of: "⟧") {
                    out += marked[i..<end.upperBound]
                    i = end.upperBound
                    continue
                }
            }
            // keep simple punctuation and spaces
            let ch = marked[i]
            if ch.isWhitespace || ".,;:!?«»\"'()[]—–-".contains(ch) {
                out.append(ch)
            } else if out.last != gap {
                // drop bare latin/greek letters outside markers (transliteration)
                out.append(gap)
            }
            i = marked.index(after: i)
        }
        return out
    }

    private static func appendWords(_ text: String, woc: Bool, blu: Bool, title: Int?, into draft: inout [MutableToken]) {
        var i = text.startIndex
        while i < text.endIndex {
            let ch = text[i]
            if ch.isWhitespace {
                draft.append(.init(kind: .whitespace, text: " ", woc: woc, blu: blu, title: title))
                i = text.index(after: i)
                continue
            }
            if ch.isLetter || ch == "'" || ch == "’" {
                var j = i
                while j < text.endIndex {
                    let c = text[j]
                    if c.isLetter || c.isNumber || c == "'" || c == "’" || c == "-" {
                        j = text.index(after: j)
                    } else { break }
                }
                draft.append(.init(kind: .word, text: String(text[i..<j]), woc: woc, blu: blu, title: title))
                i = j
                continue
            }
            draft.append(.init(kind: .punctuation, text: String(ch), woc: woc, blu: blu, title: title))
            i = text.index(after: i)
        }
    }

    /// Attach nearby Strong codes to Spanish words.
    /// - RV1960+ (con Strong): Spanish **then** Strong → look forward first
    /// - iRV reverse interlinear: Strong **then** Spanish blu → look backward
    private static func linkStrongs(_ draft: inout [MutableToken]) {
        let n = draft.count
        for i in 0..<n {
            guard draft[i].kind == .word, draft[i].linkedStrongs.isEmpty else { continue }
            var codes: [String] = []

            // Forward first: `Deléitate <num>H6026</num>` (RV1960+)
            var f = i + 1
            var steps = 0
            while f < n && steps < 6 {
                if draft[f].kind == .whitespace || draft[f].kind == .other { f += 1; continue }
                if draft[f].kind == .strong {
                    // Every number of the word's group, the content word's first: «Dios G3588
                    // G2316» opened «el».
                    while f < n, draft[f].kind == .strong || draft[f].kind == .whitespace {
                        if draft[f].kind == .strong { codes.append(draft[f].text) }
                        f += 1
                    }
                    codes = TaggedTwin.primaryFirst(codes)
                    break
                }
                // Skip morphology crumbs between word and Strong
                if draft[f].kind == .word, StrongResolve.isMorphologyCode(draft[f].text) {
                    f += 1
                    steps += 1
                    continue
                }
                if draft[f].kind == .word { break }
                f += 1
                steps += 1
            }

            // Backward: reverse interlinear Strong before blu Spanish
            if codes.isEmpty {
                var b = i - 1
                steps = 0
                while b >= 0 && steps < 6 {
                    if draft[b].kind == .whitespace || draft[b].kind == .other { b -= 1; continue }
                    if draft[b].kind == .strong {
                        codes.append(draft[b].text)
                        draft[i].numberIsGuessed = true
                        break
                    }
                    if draft[b].kind == .word { break }
                    b -= 1
                    steps += 1
                }
            }

            draft[i].linkedStrongs = codes
        }
    }
}
