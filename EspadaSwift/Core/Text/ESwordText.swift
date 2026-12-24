import Foundation

/// Universal e-Sword module text decoder.
///
/// Port of the production Espada Mac pipeline (`Espada3.7/src-tauri/src/text.rs`)
/// plus Espada Mobile named-entity decode (`textarea.innerHTML`).
///
/// Validated against real `.bbli` / `.cmti` / `.dcti` / `.lexi` modules:
/// HTML + full named entities (`&aacute;`), numeric/`&#x…;`, RTF (Windows-1252),
/// e-Sword tags (`num`, `ref`, `red`, `blu`, `grk`, `heb`, purple Strong spans).
///
/// Pipeline (order matters — same as Mac):
/// 1. Bound size / strip NULs
/// 2. RTF → text (Windows-1252 hex bytes, like Mac `encoding_rs::WINDOWS_1252`)
/// 3. Protect Strong / ref / WOC / blu markers
/// 4. Structural HTML breaks → newlines
/// 5. Decode all HTML entities (numeric + full HTML5 named map)
/// 6. Strip remaining tags (content of grk/heb/lat kept — never deleted)
/// 7. Second entity pass + whitespace cleanup
enum ESwordText {

    // MARK: - Public API

    static func looksEncrypted(_ sample: String) -> Bool {
        guard sample.count >= 8 else { return false }
        let limit = min(sample.count, 200)
        var bad = 0
        for ch in sample.prefix(limit) {
            let c = ch.unicodeScalars.first?.value ?? 0
            if c < 9 || c == 0xFFFD || (c < 32 && c != 10 && c != 13 && c != 9) {
                bad += 1
            }
        }
        return bad * 100 / limit > 30
    }

    /// One content cell of e-Sword's «sqliteplus» ciphertext, judged on its bytes: binary, a
    /// whole number of AES blocks, neither UTF-8 nor UTF-16 text nor zlib/gzip, with control
    /// bytes, and about as many distinct byte values as random bytes of that length.
    ///
    /// Port of the Mac's `blob_is_ciphertext`. Short cells count too: «Testigos de Jehova
    /// (TNM).bblx» stores 80–176-byte blobs. `fullLength` is the cell's real size when `data`
    /// is only its first bytes, so the block rule still looks at the whole cell.
    static func blobIsCiphertext(_ data: Data, fullLength: Int? = nil) -> Bool {
        let n = data.count
        let total = fullLength ?? n
        guard n >= 32, total % 16 == 0 else { return false }
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            let b = raw.bindMemory(to: UInt8.self)
            if (b[0] == 0x78 && [0x01, 0x5E, 0x9C, 0xDA].contains(b[1])) || (b[0] == 0x1F && b[1] == 0x8B) {
                return false
            }
            // Text clipped in the middle of a character is still text: ignore the cut tail.
            var textEnd = n
            if total > n {
                var back = 0
                while back < 3, textEnd > 0, b[textEnd - 1] & 0xC0 == 0x80 {
                    textEnd -= 1
                    back += 1
                }
                if textEnd > 0, b[textEnd - 1] >= 0xC0 { textEnd -= 1 }
            }
            if String(bytes: UnsafeBufferPointer(rebasing: b[0..<textEnd]), encoding: .utf8) != nil {
                return false
            }
            var oddZero = 0
            var control = 0
            var seen = [Bool](repeating: false, count: 256)
            for i in 0..<n {
                let x = b[i]
                if i % 2 == 1, x == 0 { oddZero += 1 }
                if x < 0x20, x != 9, x != 10, x != 13 { control += 1 }
                seen[Int(x)] = true
            }
            // UTF-16LE text: its high bytes are mostly zero.
            if oddZero * 10 >= (n / 2) * 4 { return false }
            let distinct = Double(seen.reduce(0) { $0 + ($1 ? 1 : 0) })
            let expected = 256.0 * (1.0 - pow(255.0 / 256.0, Double(n)))
            return control * 25 >= n && distinct >= 0.6 * expected
        }
    }

    /// Clean a raw **Bible** field for verse tokenization (keeps STRONG/REF/WOC/BLU markers).
    /// Bible text never gets the codepage repair: see `ModuleTextRepair.sanitize(_:codepage:)`.
    ///
    /// `rtfCell`: `raw` is a piece cut out of an RTF cell (a verse without its title group, or
    /// the title alone), so it is cleaned as RTF whatever it looks like by itself.
    static func cleanToMarkers(_ raw: String, rtfCell: Bool = false) -> String {
        decodeModuleField(raw, keepMarkers: true, bibleText: true, rtfCell: rtfCell)
    }

    /// Fully plain text for UI (definitions, commentaries, tooltips).
    ///
    /// `codes`: the text may hold grammar codes, to be left out. A Bible without Strong numbers
    /// has none, and there the same rules took words of the verse: «TU PIE TROPIECE», the «Pi»
    /// of «Pi Ajirot», «eran 1.100.000».
    static func toPlain(_ marked: String, codes: Bool = true) -> String {
        var s = marked
        s = replace(s, pattern: #"⟦STRONG:([HG]\d+)⟧"#) { $0[1] }
        s = replace(s, pattern: #"⟦BLU:([^⟧]*)⟧"#) { $0[1] }
        s = replace(s, pattern: #"⟦REF:([^⟧]*)⟧"#) { $0[1] }
        s = s.replacingOccurrences(of: "⟦WOC⟧", with: "")
        s = s.replacingOccurrences(of: "⟦/WOC⟧", with: "")
        s = s.replacingOccurrences(of: "⟦BLU⟧", with: "")
        s = s.replacingOccurrences(of: "⟦/BLU⟧", with: "")
        s = stripTags(s)
        // Entities may remain if called on raw HTML
        s = decodeAllHTMLEntities(s)
        if codes { s = stripMorphologyNoise(s) }
        s = collapseWhitespace(s)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One-shot: module field → readable plain text (dict / lex / commentary).
    static func moduleFieldToPlain(_ raw: String) -> String {
        polishStudyPlain(toPlain(decodeModuleField(raw, keepMarkers: false, bibleText: false)))
    }

    /// The text of a dictionary's, a lexicon's or a commentary's entry, on one line.
    static func studyPlain(_ raw: String) -> String {
        // (Without grammar codes: `moduleFieldToPlain` takes them out, and what it joins may be one.)
        stripMorphologyNoise(moduleFieldToPlain(raw))
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A section title's text as a heading shows it: the title's own words, without the
    /// Strong numbers a tagged Bible hangs on them («Salmo H4210 de David H1732»).
    static func headingPlain(_ rawTitle: String, rtfCell: Bool = false) -> String {
        var marked = wordsToMarkers(rawTitle, rtfCell: rtfCell)
        guard marked.contains("⟦STRONG:") else { return toPlain(marked, codes: isInterlinearMarkup(rawTitle)) }
        // With the gap before a stop, so that a colon is not left standing alone (and dropped).
        marked = replace(marked, pattern: #"(?:\s*⟦STRONG:[^⟧]*⟧)+\s*([.,;:!?»)\]])"#) { $0[1] }
        marked = replace(marked, pattern: #"⟦STRONG:[^⟧]*⟧"#) { _ in " " }
        // The tags that held the numbers leave a gap before the punctuation: «David .».
        return replace(toPlain(marked), pattern: #"\s+([.,;:!?»)\]])"#) { $0[1] }
    }

    /// One-shot for a **Bible** field: the same plain text, without the codepage repair that
    /// study text gets (a Bible may mean the Greek letter it stores, e.g. OGNTe+ «Ιisu»).
    static func bibleFieldToPlain(_ raw: String, rtfCell: Bool = false) -> String {
        polishStudyPlain(toPlain(
            decodeModuleField(raw, keepMarkers: false, bibleText: true, rtfCell: rtfCell),
            codes: isInterlinearMarkup(raw)
        ))
    }

    /// A verse as it is read aloud, copied and quoted beside a study: its words only, without
    /// footnote letters, Strong numbers or grammar codes.
    static func versePlain(_ raw: String, rtfCell: Bool = false) -> String {
        guard hasReaderMarks(raw) else {
            return toPlain(cleanToMarkers(raw, rtfCell: rtfCell), codes: isInterlinearMarkup(raw))
        }
        return spoken(readingRuns(from: raw, rtfCell: rtfCell))
    }

    /// The words of a verse's runs.
    static func spoken(_ runs: [BibleTextRun]) -> String {
        var out = ""
        for (i, run) in runs.enumerated() where run.kind == .text {
            var text = run.text
            // The space that ties a number to its word goes with the number.
            if text.last == "\u{00A0}", i + 1 < runs.count, runs[i + 1].kind == .strong { text.removeLast() }
            // A mark left out from between two spaces leaves one, and none before a comma nor
            // after an opening mark.
            if let next = text.first, next.isWhitespace || ",.;:)!?»”".contains(next) {
                while out.last?.isWhitespace == true { out.removeLast() }
            }
            if let last = out.last, "¿¡(".contains(last) { text = String(text.drop(while: \.isWhitespace)) }
            out += text
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Humanize study-module shorthand that confuses readers (especially Swanson / multi-lex).
    /// - `LN 25.43` → `Louw-Nida 25.43` (semantic domain codes — **not** pronunciation)
    /// - Keeps real transliteration in parentheses, e.g. `(agapaō)`, `(adelphē)`, `al`
    static func polishStudyPlain(_ plain: String) -> String {
        guard !plain.isEmpty else { return plain }
        var s = plain

        // Swanson / multi-lex: "1. LN 25.43 amar" → "1. Louw-Nida 25.43 amar"
        // Also "LN10.50" glued forms
        s = replace(s, pattern: #"(?i)\bLN\s*(\d+(?:\.\d+)*)\b"#) { m in
            "Louw-Nida \(m[1])"
        }
        // Bare "LN" still standing alone before a domain (after partial clean)
        s = replace(s, pattern: #"(?i)\bLN\b(?=\s+\d)"#) { _ in "Louw-Nida" }

        // Occasional full misspellings already expanded in some ports
        s = replace(s, pattern: #"(?i)\blouwnida\b"#) { _ in "Louw-Nida" }
        s = replace(s, pattern: #"(?i)\blouw\s*[-–—]?\s*nida\b"#) { _ in "Louw-Nida" }

        s = collapseWhitespace(s)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Remove analytical / e-Sword morphology tags that some .lexi modules dump into definitions.
    /// Examples stripped (any module — Multilexical, morph packs, iRV leftovers):
    /// - `subs.pual.ptcp.u.f.sg.a`
    /// - `verb.hit.impf.p2.m.pl`
    /// - `nmpr.m.sg.a` (proper name)
    /// - `VqAmSM3`, `VtMISM2`, `vaw3ms`, `NPDSMN`
    ///
    /// `piece`: `plain` is what stands between two marks of a verse, where a colon at the start
    /// belongs to the numbered word before it («les dijo <num>G3004</num>: ¿Qué buscáis?»).
    static func stripMorphologyNoise(_ plain: String, piece: Bool = false) -> String {
        guard !plain.isEmpty else { return plain }
        var s = plain

        // 1) Universal dotted morph: head + 2+ short segments
        //    Matches nmpr.m.sg.a, verb.hit.impf.p2.m.pl, subs.pual.ptcp… without a head whitelist.
        s = replace(
            s,
            pattern: #"(?i)\b[a-z]{1,8}(?:\.[a-z0-9]{1,6}){2,}\b"#
        ) { m in
            // Keep rare false positives that look like real abbreviations (none expected in Spanish Bible modules)
            let tok = m[0]
            // …and a book glued to its chapter and verse: «(1 Cr.1.1–4)» under a section title.
            if StrongResolve.isDottedReference(tok) { return tok }
            if StrongResolve.isDottedAnalyticalMorph(tok) || StrongResolve.isMorphologyCode(tok) {
                return " "
            }
            // Structural: 3+ short alpha segments → morph noise in this domain
            let parts = tok.split(separator: ".")
            if parts.count >= 3, parts.allSatisfy({ $0.count <= 6 }) {
                return " "
            }
            return tok
        }

        // 2) Compact e-Sword morph after Strongs: VqAmSM3, VtMISM2, NPDSMN, vaw3ms, RBPM3
        s = replace(
            s,
            pattern: #"\b(?![HG]\d{1,5}\b)(?=[A-Za-z]*\d)[A-Za-z]{1,10}\d[A-Za-z0-9]{0,8}\b"#
        ) { m in
            StrongResolve.isMorphologyCode(m[0]) ? " " : m[0]
        }

        // 2b) Token scan — catches morph glued to punctuation: "nmpr.m.sg.a," / "(verb.qal…)"
        s = s.split(whereSeparator: { $0.isWhitespace }).map { part -> String in
            let raw = String(part)
            let tok = raw.trimmingCharacters(in: .punctuationCharacters.union(.symbols))
            if StrongResolve.isMorphologyCode(tok) || StrongResolve.isDottedAnalyticalMorph(tok) {
                return " "
            }
            // Also strip if the core of a punctuated token is dotted morph (a figure is none:
            // «1.100.000»)
            if tok.contains("."), tok.contains(where: \.isLetter), !StrongResolve.isDottedReference(tok),
               (StrongResolve.isDottedAnalyticalMorph(tok)
                || tok.split(separator: ".").count >= 3) {
                let segs = tok.split(separator: ".")
                if segs.count >= 3, segs.allSatisfy({ $0.count <= 6 && $0.allSatisfy({ $0.isLetter || $0.isNumber }) }) {
                    return " "
                }
            }
            return raw
        }.joined(separator: " ")

        // 3) Standalone stem names that appear as their own token
        s = replace(
            s,
            pattern: #"\b(?:QAL|NIFAL|PIEL|PUAL|HIFIL|HOFAL|HITPAEL|HITPAEL|PEAL|PAEL|APHEL|NIF|PIE|PUA|HIF|HOF|HIT)\b"#
        ) { _ in " " }

        // 4) Colon glue after Hebrew when morph was removed: "עַל : " → "עַל "
        //    Only an orphan colon — one standing by itself after a space. A colon that ends a
        //    word is punctuation («Y dijo Dios: Sea la luz», «Autor: …») and used to be deleted.
        if piece { return s }
        s = replace(s, pattern: #"(?<=\s):(?=\s|$|[,;.])"#) { _ in "" }
        s = replace(s, pattern: #"(?m)^[ \t]*:[ \t]*"#) { _ in "" }

        return s
    }

    /// Cheap check: skip the heavy WOC pipeline when the verse has no red-letter markup.
    static func rawLikelyHasWordsOfChrist(_ raw: String) -> Bool {
        // Avoid lowercasing multi‑KB interlinear blobs — substring probes are enough.
        raw.contains("<red") || raw.contains("<RED") || raw.contains("</red")
            || raw.contains("B34D4D") || raw.contains("b34d4d")
            || raw.contains("⟦WOC")
            || raw.contains("ff0000") || raw.contains("FF0000")
            || raw.contains("c00000") || raw.contains("C00000")
    }

    /// Cheap check: does the reader draw anything in this verse besides its words? Red letters,
    /// raised footnote marks, Strong numbers and grammar codes go through `readingRuns`; most
    /// verses have none and are drawn from their plain text.
    static func hasReaderMarks(_ raw: String) -> Bool {
        rawLikelyHasWordsOfChrist(raw)
            || raw.contains("<num") || raw.contains("<NUM") || raw.contains("<tvm")
            || raw.contains("<sup") || raw.contains("<SUP")
            || raw.contains("\\super") || raw.contains("\\cf6")
    }

    /// Reading runs for Bible UI: plain text chunks with Words-of-Christ flags, and the marks a
    /// module sets among the words (footnote letters, Strong numbers) told apart.
    /// Use everywhere verse body is shown so red letters work in reading *and* study mode.
    /// `codes`: keep the Strong numbers (study); without them the verse reads as plain Scripture.
    static func readingRuns(from raw: String, rtfCell: Bool = false, codes: Bool = false) -> [BibleTextRun] {
        if !hasReaderMarks(raw) {
            let plain = bibleFieldToPlain(raw, rtfCell: rtfCell)
            return plain.isEmpty ? [] : [BibleTextRun(text: plain, isWordsOfChrist: false)]
        }
        let key = "\(rtfCell ? 1 : 0)\(raw)" as NSString
        if let known = cutVerses.object(forKey: key) { return settled(known.runs, codes: codes) }
        let runs = cut(raw, rtfCell: rtfCell)
        cutVerses.setObject(CutVerse(runs), forKey: key)
        return settled(runs, codes: codes)
    }

    private final class CutVerse {
        let runs: [BibleTextRun]
        init(_ runs: [BibleTextRun]) { self.runs = runs }
    }

    /// The verses cut last. A chapter is cut in the background, where its rows are made, and the
    /// page then finds every verse ready: cutting takes a tagged Bible's verse through the whole
    /// cleaning, and the book sets a full chapter at once.
    private static let cutVerses: NSCache<NSString, CutVerse> = {
        let cache = NSCache<NSString, CutVerse>()
        cache.countLimit = 800
        return cache
    }()

    /// The verse cut into runs, as the module has it: every number and mark in its place.
    private static func cut(_ raw: String, rtfCell: Bool) -> [BibleTextRun] {
        // Without its red and raised groups an RTF cell may no longer look like RTF.
        let marked = cleanToMarkers(
            wrappingReaderMarks(raw), rtfCell: rtfCell || (raw.contains("\\") && BibleTitles.isRTF(raw))
        )
        guard !marked.isEmpty else { return [] }

        var runs: [BibleTextRun] = []
        var inWOC = false
        var buffer = ""
        // Grammar codes some tagged Bibles leave between the words, as the plain text drops them.
        // They come with numbers: NVI has none, and «Pi Ajirot» is a place there.
        let dropsMorphology = raw.contains("<num") || raw.contains("<NUM")
        /// A mark that belongs to the word after it was just read: no space goes between them.
        var leadsWord = false
        var i = marked.startIndex

        func flush() {
            guard !buffer.isEmpty else { return }
            var text = buffer
            if dropsMorphology {
                let lead = text.prefix(while: \.isWhitespace)
                let trail = text.count > lead.count ? String(text.reversed().prefix(while: \.isWhitespace)) : ""
                let core = stripMorphologyNoise(text, piece: true).trimmingCharacters(in: .whitespaces)
                text = core.isEmpty ? " " : lead + core + trail
            }
            runs.append(BibleTextRun(text: text, isWordsOfChrist: inWOC))
            buffer = ""
        }

        while i < marked.endIndex {
            guard marked[i] == "⟦" else {
                if !leadsWord || !marked[i].isWhitespace {
                    leadsWord = false
                    buffer.append(marked[i])
                }
                i = marked.index(after: i)
                continue
            }
            let rest = marked[i...]
            if rest.hasPrefix("⟦WOC⟧") || rest.hasPrefix("⟦/WOC⟧") {
                flush()
                inWOC = rest.hasPrefix("⟦WOC⟧")
                i = marked.index(i, offsetBy: inWOC ? 5 : 6)
                continue
            }
            guard let end = rest.range(of: "⟧") else {
                buffer.append(marked[i])
                i = marked.index(after: i)
                continue
            }
            let body = rest[rest.index(after: rest.startIndex)..<end.lowerBound]
            guard isMarker(body) else {
                // The module's own brackets, round words of the verse («⟦Padre, perdónalos⟧»).
                buffer.append(marked[i])
                i = marked.index(after: i)
                continue
            }
            if body.hasPrefix("STRONG:") {
                flush()
                runs.append(BibleTextRun(text: String(body.dropFirst(7)), isWordsOfChrist: inWOC, kind: .strong))
            } else if body.hasPrefix("NOTE:") {
                let mark = body.dropFirst(5)
                if mark.hasPrefix("|") {
                    while buffer.last?.isWhitespace == true { buffer.removeLast() }
                }
                flush()
                leadsWord = mark.hasSuffix("|")
                runs.append(BibleTextRun(text: mark.filter { $0 != "|" }, isWordsOfChrist: inWOC, kind: .note))
            } else if body.hasPrefix("BLU:") || body.hasPrefix("REF:") {
                buffer += body.dropFirst(4)
            }
            // Any other marker residue is dropped.
            i = end.upperBound
        }
        flush()
        return runs
    }

    /// What stands between ⟦ and ⟧ when the pipeline wrote it.
    private static func isMarker(_ body: Substring) -> Bool {
        ["STRONG:", "NOTE:", "BLU:", "REF:"].contains { body.hasPrefix($0) } || ["BLU", "/BLU"].contains(body)
    }

    /// The runs with their spaces in order: a Strong number stands apart from the words around
    /// it, or leaves no gap behind («Ahora, pues», not «Ahora , pues») when it is not shown.
    private static func settled(_ runs: [BibleTextRun], codes: Bool) -> [BibleTextRun] {
        var out: [BibleTextRun] = []
        /// A Strong number was just left out: the space before it goes too unless a word follows.
        var closesGap = false
        /// The run before this one was a number or a mark, whose own tags leave a gap behind.
        var afterMark = false

        func append(_ run: BibleTextRun) {
            guard !run.text.isEmpty else { return }
            if let last = out.last, last.isWordsOfChrist == run.isWordsOfChrist, last.kind == run.kind, run.kind == .text {
                out[out.count - 1] = BibleTextRun(text: last.text + run.text, isWordsOfChrist: last.isWordsOfChrist)
            } else {
                out.append(run)
            }
        }
        func trimEnd() {
            while let last = out.last, last.kind == .text, let c = last.text.last, c.isWhitespace {
                let cut = String(last.text.dropLast(last.text.reversed().prefix(while: \.isWhitespace).count))
                out.removeLast()
                if !cut.isEmpty { out.append(BibleTextRun(text: cut, isWordsOfChrist: last.isWordsOfChrist)) }
            }
        }

        for run in runs {
            defer { afterMark = run.kind != .text }
            if run.kind == .strong {
                if codes {
                    // Held to its word: a number never opens a line by itself.
                    trimEnd()
                    if let c = out.last?.text.last, !"«“‘([¿¡—-".contains(c) {
                        append(BibleTextRun(text: "\u{00A0}", isWordsOfChrist: run.isWordsOfChrist))
                    }
                    append(run)
                } else {
                    closesGap = true
                }
                continue
            }
            var text = run.text
            guard let first = text.first else { continue }
            let word = first.isLetter || first.isNumber || run.kind == .note
            /// The words before this run, when nothing but marks stands between them and it.
            let before = out.last(where: { $0.kind == .text })?.text ?? ""
            let touches = run.kind == .text && word && (before.last?.isLetter ?? false || before.last?.isNumber ?? false)
            if closesGap {
                closesGap = false
                if !word || run.kind == .note {
                    trimEnd()
                } else if out.last?.kind == .text, touches {
                    append(BibleTextRun(text: " ", isWordsOfChrist: run.isWordsOfChrist))
                }
            } else if codes, out.last?.kind == .strong, word {
                text = " " + text
            } else if out.last?.kind == .note, touches {
                // The module left no space on either side: «se<sup>f</sup>enseñoreará».
                text = " " + text
            }
            if run.kind == .text, let last = out.last?.text.last, "¿¡(".contains(last) {
                text = String(text.drop(while: \.isWhitespace))
                if text.isEmpty { continue }
            }
            if run.kind == .text, first.isWhitespace, out.isEmpty || (out.last?.text.last?.isWhitespace ?? false) {
                text = String(text.drop(while: \.isWhitespace))
            }
            if run.kind == .text {
                // The tags a module puts round its marks leave a space before the comma.
                if let next = text.first(where: { !$0.isWhitespace }), (afterMark ? ",.)];:!?»" : ",.)").contains(next),
                   text.first?.isWhitespace == true {
                    trimEnd()
                    text = String(text.drop(while: \.isWhitespace))
                }
                text = replace(text, pattern: #"\s+(?=[,.)](?:\s|$))"#) { _ in "" }
            }
            append(BibleTextRun(text: text, isWordsOfChrist: run.isWordsOfChrist, kind: run.kind))
        }
        trimEnd()
        return out
    }

    /// `raw` with what the reader draws its own way wrapped for `readingRuns`: raised footnote
    /// marks (`<sup>a</sup>`, `{\super\cf6 (A)}`), the red text of a loose RTF cell
    /// (`{\cf6 …}`: e-Sword's color 6 is red), and grammar codes (`<tvm>NNSM</tvm>`) left out.
    private static func wrappingReaderMarks(_ raw: String) -> String {
        var s = withoutGrammarCodes(raw)
        // Purple is where modules raise Strong numbers and grammar («2532 [CONJ]», an interlinear's
        // «PB»); only a lone small letter there is a footnote's (RVR1960x).
        let purple = s.contains("804DB3")
        if s.contains("<sup") || s.contains("<SUP"), !purple || !isInterlinearMarkup(s) {
            // A mark is a letter or two and its tags: the bound keeps a cell that opens tags by
            // the thousand and closes none from being read again from each of them.
            s = replace(s, pattern: #"(?is)<sup(?:er)?\b[^>]*>(.{0,240}?)</sup(?:er)?>"#) { m in
                let mark = stripTags(m[1])
                if purple, mark.count != 1 || mark.first?.isLowercase != true { return m[0] }
                return noteMark(mark) ?? m[0]
            }
            // Modules that color the mark blue: it is no interlinear Spanish.
            s = replace(s, pattern: #"(?is)<blu>((?:\s|<[^>]*>){0,8}⟦NOTE:[^⟧]*⟧(?:\s|<[^>]*>){0,8})</blu>"#) { $0[1] }
            // A color of its own round the mark alone: a red saying ended at the first of them.
            s = replace(s, pattern: #"(?is)<(span|font)\b[^>]*>(\s*⟦NOTE:[^⟧]*⟧\s*)</\1>"#) { $0[2] }
            // Colored or linked along with its word: the mark stands beside that, not inside.
            s = replace(s, pattern: #"(?is)<(blu|ref)>((?:(?!</?(?:blu|ref)>).){0,2000}?)</\1>"#) { m in
                guard m[2].contains("⟦NOTE:") else { return m[0] }
                return "<\(m[1])>" + replace(m[2], pattern: #"⟦NOTE:[^⟧]*⟧"#) { "</\(m[1])>\($0[0])<\(m[1])>" } + "</\(m[1])>"
            }
            // Taking out the tags round a mark leaves a space on each side of it. A module says
            // whose the mark is by where it has none: «creó<sup>a</sup> Dios», but
            // «el <sup>a</sup>principio». Kept as a bar on that side, inside the marker.
            let tags = #"((?:</?(?:span|font|b|i|u|em|strong|small|blu|red)\b[^>]*>)*)"#
            s = replace(s, pattern: #"(?i)(?<=[^\s>])"# + tags + "⟦NOTE:") { $0[1] + "⟦NOTE:|" }
            s = replace(s, pattern: #"(?i)(⟦NOTE:[^⟧]*)⟧"# + tags + #"(?=[^\s<⟦])"#) { $0[1] + "|⟧" + $0[2] }
        }
        if s.contains("\\super") {
            s = replace(s, pattern: #"\{((?:\\[a-z]+-?\d* ?)+)([^{}\\]{0,12})\}"#) { m in
                m[1].contains("\\super") ? noteMark(m[2]) ?? m[0] : m[0]
            }
            // The same without a group: `\cf6\super 5\cf0\nosupersub  are`.
            s = replace(s, pattern: #"(?:\\cf\d+)?\\super ([^{}\\]{1,8})(?:\\cf\d+)?\\nosupersub ?"#) { m in
                noteMark(m[1]) ?? m[0]
            }
        }
        if s.contains("{\\cf6"), !s.contains("\\rtf") {
            s = wrappingRedGroups(s)
        }
        return s
    }

    /// A raised footnote mark — «a», «ñ», «[b]», «(12)», «2a», «(xx)», «*» —, or the verse another
    /// numbering gives («(32.1)», «(4-5)»), as a marker; nil when the
    /// raised text is something else (a Strong number, a gloss, an editor's note).
    private static func noteMark(_ text: String) -> String? {
        let mark = decodeAllHTMLEntities(text).trimmingCharacters(in: .whitespacesAndNewlines)
        // Nothing raised: the space it may hold is still one between two words.
        guard !mark.isEmpty else { return text.isEmpty ? "" : " " }
        guard mark.count <= 10 else { return nil }
        guard let regex = CompiledPatterns.regex(
            #"^(?:\d{1,4}(?:-\d{1,3})?|\d{0,3}[A-Za-zñÑ]|[A-Za-zñÑ](?:, ?[A-Za-zñÑ]){1,2}|[\[(]\d{0,3} ?[A-Za-zñÑ]{0,2}(?: [A-Za-zñÑ])?[\])]?|[\[(]\d{1,3}[a-z]?(?:[.:]\d{1,3})?(?:[-–]\d{1,3}[a-z]?)?[\])]|[*+†‡§])$"#
        ), regex.firstMatch(in: mark, options: [], range: NSRange(mark.startIndex..., in: mark)) != nil else { return nil }
        return "⟦NOTE:\(mark)⟧"
    }

    /// `raw` cleaned as the tokenizer reads it: the words and numbers the reader draws, without
    /// grammar codes or footnote letters. As words of the verse those came between a word and its
    /// number, and a tap opened the number of the word before it.
    static func wordsToMarkers(_ raw: String, rtfCell: Bool = false) -> String {
        guard hasReaderMarks(raw) else { return cleanToMarkers(raw, rtfCell: rtfCell) }
        let s = replace(wrappingReaderMarks(raw), pattern: #"⟦NOTE:([^⟧]*)⟧"#) { m in
            m[1].hasPrefix("|") && m[1].hasSuffix("|") ? " " : ""
        }
        return cleanToMarkers(s, rtfCell: rtfCell || (raw.contains("\\") && BibleTitles.isRTF(raw)))
    }

    /// `raw` without the grammar codes some tagged Bibles keep in a tag of their own
    /// (`<tvm>NNSM</tvm>`), nor the brackets round a second number («dijo H559 (H8799)»), which
    /// stay behind empty when the numbers are not shown.
    static func withoutGrammarCodes(_ raw: String) -> String {
        var s = raw
        if s.contains("<tvm") {
            s = replace(s, pattern: #"(?i)(?<=\p{L})<tvm>[^<]*</tvm>(?=\p{L})"#) { _ in " " }
            // With the gap it leaves: «más <tvm>C</tvm>: Bendito», «¿<tvm>I</tvm> Soy».
            s = replace(s, pattern: #"(?i)\s*(?:<tvm>[^<]*</tvm>\s*)+(?=[.,;:!?»)\]])"#) { _ in "" }
            s = replace(s, pattern: #"(?i)(?<=[¿¡«(])\s*(?:<tvm>[^<]*</tvm>\s*)+"#) { _ in "" }
            s = replace(s, pattern: #"(?i)<tvm>[^<]*</tvm>"#) { _ in "" }
        }
        if s.contains("<num>") {
            // A number the module left empty: «despedido <num>G</num>, se fue».
            s = replace(s, pattern: #"<num>\s*[HG]?\s*</num>"#) { _ in "" }
        }
        if s.contains("(<num>") || s.contains("[<num>") {
            s = replace(s, pattern: #"\(((?:<num>[^<]*</num>\s*)+)\)|\[((?:<num>[^<]*</num>\s*)+)\]"#) { $0[1] + $0[2] }
        }
        return s
    }

    /// Each `{\cf6 …}` group, nested groups included, between Words-of-Christ marks.
    private static func wrappingRedGroups(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count + 32)
        var i = s.startIndex
        /// Depth of the red group being read; 0 outside one.
        var depth = 0
        while i < s.endIndex {
            if depth == 0, s[i...].hasPrefix("{\\cf6"),
               case let after = s.index(i, offsetBy: 5), after == s.endIndex || !(s[after].isLetter || s[after].isNumber) {
                out += "⟦WOC⟧"
                depth = 1
                i = after
                if i < s.endIndex, s[i] == " " { i = s.index(after: i) }
                continue
            }
            if depth > 0 {
                if s[i] == "{" { depth += 1 }
                if s[i] == "}" {
                    depth -= 1
                    if depth == 0 {
                        out += "⟦/WOC⟧"
                        i = s.index(after: i)
                        continue
                    }
                }
            }
            out.append(s[i])
            i = s.index(after: i)
        }
        // Cut off before its closing brace: red to the end of the verse.
        if depth > 0 { out += "⟦/WOC⟧" }
        return out
    }

    /// True when a CSS/HTML color is a Words-of-Christ red (not purple Strong / gray).
    static func isWordsOfChristColor(_ raw: String) -> Bool {
        let c = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "#", with: "")
        if ["red", "maroon", "crimson", "darkred", "firebrick", "indianred"].contains(c) {
            return true
        }
        // Expand #rgb → rrggbb
        let hex: String
        if c.count == 3, c.allSatisfy(\.isHexDigit) {
            hex = c.map { "\($0)\($0)" }.joined()
        } else if c.count >= 6, c.prefix(6).allSatisfy(\.isHexDigit) {
            hex = String(c.prefix(6))
        } else {
            return Self.knownWOCHex.contains(c)
        }
        if Self.knownWOCHex.contains(hex) { return true }
        guard let r = UInt8(hex.prefix(2), radix: 16),
              let g = UInt8(hex.dropFirst(2).prefix(2), radix: 16),
              let b = UInt8(hex.dropFirst(4).prefix(2), radix: 16) else {
            return false
        }
        // Dominant red (covers e-Sword #B34D4D). Excludes purple Strong (#804DB3) and gray.
        let ri = Int(r), gi = Int(g), bi = Int(b)
        return ri >= 0x90 && gi <= 0x70 && bi <= 0x70 && ri > gi + 0x20 && ri > bi + 0x20
    }

    /// Common e-Sword / publisher red-letter palette.
    private static let knownWOCHex: Set<String> = [
        "ff0000", "c00000", "800000", "cc0000", "e85d5d", "b34d4d",
        "b22222", "a52a2a", "dc143c", "cd5c5c", "c41e3a", "990000",
        "aa0000", "bb0000", "cc3333", "d32f2f", "c0392b", "e74c3c",
        "9b111e", "a40000", "b30000"
    ]

    // MARK: - Core pipeline (matches Espada Mac `clean_esword_text`)

    private static func decodeModuleField(_ raw: String, keepMarkers: Bool, bibleText: Bool, rtfCell: Bool = false) -> String {
        guard !raw.isEmpty else { return "" }

        // Bound work — never hang/crash on multi‑MB blobs
        var s = raw.count > 400_000 ? String(raw.prefix(400_000)) : raw
        s = stripNulls(s)

        // Classic RTF (legacy modules / Details.Comments)
        if s.contains("\\rtf") || (s.hasPrefix("{") && s.contains("\\f")) {
            s = rtfToText(s)
        } else if s.contains("\\") {
            // Headerless RTF fragments (legacy .bblx / .cmtx) and stray control words in HTML.
            s = rtfFragmentToText(s, plainlyRTF: rtfCell)
        }

        // Drop <style> / <script> / <head> blocks (common in e-Sword HTML)
        s = replace(s, pattern: #"(?is)<style[^>]*>.*?</style>"#) { _ in " " }
        s = replace(s, pattern: #"(?is)<script[^>]*>.*?</script>"#) { _ in " " }
        s = replace(s, pattern: #"(?is)<head[^>]*>.*?</head>"#) { _ in " " }

        let interlinear = isInterlinearMarkup(s)
        if interlinear {
            // Morphology glued to the Strong code with a colon (Hebrew OT, Tischendorf's Greek):
            // `<num>H7225</num>:NCcSFC`. With a space it is the verse's own colon and its next
            // word: «Y dijo Dios <num>H430</num>: Sea la luz» was shown without «Sea», and every
            // tagged Bible (RVR1960+, LBLA+, RV2017+…) lost a word in one verse out of six or so,
            // «No» more than any other. No module leaves a space before a code, nor omits it
            // before a word. Read as stored, before any tag between them goes.
            // Where a gloss follows, the codes of two words may stand on one number («:VqAa,
            // VqAMPM2 <blu>»): there no word of Scripture is left outside the blue.
            s = replace(s, pattern: #"(</(?:num|NUM)>):[A-Z][A-Za-z0-9\-]{0,11}(?:,\s?[A-Z][A-Za-z0-9\-]{0,11})+(?=\s*<blu>)"#) { $0[1] }
            s = replace(s, pattern: #"(</(?:num|NUM)>):[A-Z][A-Za-z0-9\-]{0,11}"#) { $0[1] }
            // The SRV writes the numbers of one word in one tag («<num>G1722 G2127</num>»), and
            // sets the note that closes a letter in blue, numbers and all.
            s = replace(s, pattern: #"(?i)<num>\s*([HG]\s*\d+(?:[\s,]+(?:[HG]\s*)?\d+)+)\s*</num>"#) { m in
                // A number without a letter of its own takes that of the one before it.
                var letter = ""
                return m[1].split { $0.isWhitespace || $0 == "," }.compactMap { part -> String? in
                    if let first = part.first, first.isLetter { letter = String(first) }
                    let digits = part.drop(while: \.isLetter)
                    return digits.isEmpty ? nil : "<num>\(letter)\(digits)</num>"
                }.joined(separator: " ")
            }
            s = replace(s, pattern: #"(?is)([\p{L}\p{N}]?)<blu>((?:(?!</?(?:blu|num)>).)*<num>(?:(?!</?blu>).)*)</blu>([\p{L}\p{N}]?)"#) { m in
                m[1] + (m[1].isEmpty ? "" : " ") + m[2] + (m[3].isEmpty ? "" : " ") + m[3]
            }
        }
        if bibleText, s.contains("<") { s = withoutEmphasis(s) }

        // Interlinear alignment notation is metadata, not Scripture. Runs *before* the
        // semantic-tag pass so it can anchor on the original <num>/<heb>/<grk> structure.
        if interlinear {
            s = stripInterlinearNotation(s)
        }

        // --- Protect e-Sword semantic tags (before any tag strip) ---

        // <num>H3068</num> / <num>G26</num> / <num>H 3068</num> (optional space after H/G)
        s = replace(s, pattern: #"(?i)<num>\s*([HG]\s*\d+)\s*</num>(\s*[.,;:!?»)])?"#) { m in
            let code = m[1].uppercased().replacingOccurrences(of: " ", with: "")
            // A stop stays against its number: a colon set apart from it was taken for a code's.
            if !keepMarkers { return " \(code)" + (m[2].isEmpty ? " " : m[2].trimmingCharacters(in: .whitespaces)) }
            return "⟦STRONG:\(code)⟧" + m[2]
        }

        // Purple Strong spans used by many modern modules (style="color:#804DB3"):
        //   <span style="color:#804DB3;">H3068</span>
        //   <span style="color:#804DB3;"><sup>7225</sup></span>
        s = replace(
            s,
            pattern: #"(?is)<span[^>]*(?:color\s*[:=]\s*["']?#?(?:804DB3|800080|4B0082|6A0DAD)|#804DB3)[^>]*>\s*(?:<sup[^>]*>)?\s*([HG]?\d{1,5})\s*(?:</sup>)?\s*</span>"#
        ) { m in
            let rawCode = m[1].uppercased()
            if keepMarkers, rawCode.first == "H" || rawCode.first == "G" {
                return "⟦STRONG:\(rawCode)⟧"
            }
            return " \(rawCode) "
        }

        // Bare <sup>H3068</sup> / <sup>G26</sup>
        s = replace(s, pattern: #"(?i)<sup[^>]*>\s*([HG]\d{1,5})\s*</sup>"#) { m in
            keepMarkers ? "⟦STRONG:\(m[1].uppercased())⟧" : " \(m[1].uppercased()) "
        }

        // <ref>…</ref>
        s = replace(s, pattern: #"(?i)<ref(?:\s[^>]*)?>(.*?)</ref>"#) { m in
            let inner = stripTags(m[1])
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if inner.isEmpty { return "" }
            return keepMarkers ? marking(inner, "REF") : " \(inner) "
        }

        // Words of Christ — global:
        //  • <red>…</red>
        //  • <font color=red|#B34D4D|…>
        //  • <span style="color:#B34D4D;">…</span>  (e-Sword Red Letter editions)
        if keepMarkers {
            // Complete red-letter spans first (most Red Letter .bbli modules)
            s = replace(s, pattern: #"(?is)<span\b([^>]*)>(.*?)</span>"#) { m in
                if spanAttributesLookLikeWOC(m[1]) {
                    return "⟦WOC⟧\(m[2])⟦/WOC⟧"
                }
                return m[0]
            }
            s = replace(s, pattern: #"(?is)<red(?:\s[^>]*)?>(.*?)</red>"#) { m in
                "⟦WOC⟧\(m[1])⟦/WOC⟧"
            }
            // Complete <font color=…>…</font> pairs (legacy modules)
            s = replace(s, pattern: #"(?is)<font\b([^>]*)>(.*?)</font>"#) { m in
                if spanAttributesLookLikeWOC(m[1]) {
                    return "⟦WOC⟧\(m[2])⟦/WOC⟧"
                }
                return m[0]
            }
            s = replace(s, pattern: #"(?i)<blu>"#) { _ in "⟦BLU⟧" }
            s = replace(s, pattern: #"(?i)</blu>"#) { _ in "⟦/BLU⟧" }
            // Content form used by some interlinears: already handled as open/close above.
            // Also capture <blu>inner</blu> as BLU:inner for tokenizer word extraction.
            s = replace(s, pattern: #"⟦BLU⟧(.*?)⟦/BLU⟧"#) { m in
                let inner = stripTags(m[1]).trimmingCharacters(in: .whitespacesAndNewlines)
                return inner.isEmpty ? "" : marking(inner, "BLU")
            }
        } else {
            // Plain path: unwrap blu/red spans, keep text
            s = replace(s, pattern: #"(?i)</?red(?:\s[^>]*)?>"#) { _ in " " }
            s = replace(s, pattern: #"(?i)</?blu>"#) { _ in " " }
            // Still unwrap red-letter spans so plain text is complete (color dropped)
            s = replace(s, pattern: #"(?is)<span\b([^>]*)>(.*?)</span>"#) { m in
                spanAttributesLookLikeWOC(m[1]) ? " \(m[2]) " : m[0]
            }
        }

        // Unwrap language tags — KEEP their text (lexicons / Hebrew OT / Greek NT).
        // Never delete <grk>…</grk> or <heb>…</heb> content (Mac does not either).
        // A match ends at a closing tag, so the text after the last one is left out of the
        // search (same result): Multiléxico opens <heb>/<grk> hundreds of times without closing
        // them, and from each the lazy scan ran on to the end of the entry — four fifths of
        // building «hacer» (G4160), 2026-12-05.
        s = unwrapLanguageTags(s)

        // Structural breaks → newlines (before entity decode / tag strip)
        s = replace(s, pattern: #"(?i)<br\s*/?>"#) { _ in "\n" }
        s = replace(s, pattern: #"(?i)</?p(?:\s[^>]*)?>"#) { _ in "\n" }
        s = replace(s, pattern: #"(?i)</?div(?:\s[^>]*)?>"#) { _ in "\n" }
        s = replace(s, pattern: #"(?i)</?li(?:\s[^>]*)?>"#) { _ in "\n" }
        s = replace(s, pattern: #"(?i)</?tr(?:\s[^>]*)?>"#) { _ in "\n" }
        s = replace(s, pattern: #"(?i)</?h[1-6](?:\s[^>]*)?>"#) { _ in "\n" }
        s = replace(s, pattern: #"(?i)</?td(?:\s[^>]*)?>"#) { _ in " " }
        s = replace(s, pattern: #"(?i)</?th(?:\s[^>]*)?>"#) { _ in " " }

        // Full HTML entity decode (numeric + complete named set)
        // Same role as Mac `html_escape::decode_html_entities` / mobile textarea.innerHTML
        s = decodeAllHTMLEntities(s)

        // Strip all remaining tags (content already preserved)
        s = stripTags(s)

        // Entities that were inside attributes of broken tags — second pass
        s = decodeAllHTMLEntities(s)

        // Repair damage in the module file itself (private-use glyphs, mojibake, dead
        // control characters). Runs after entity decode because several modules store
        // these as `&#xE003;` rather than as literal characters. No-op for clean modules.
        s = ModuleTextRepair.sanitize(s, codepage: !bibleText)

        // Gén_25:16 → Gén 25:16
        s = replace(s, pattern: #"\b([A-Za-záéíóúÁÉÍÓÚñÑ\.]+)_(\d+:\d+(?:-\d+)?)"#) { m in
            "\(m[1]) \(m[2])"
        }

        s = collapseWhitespace(s)
        if bibleText {
            // Wrong in print in any language: «Noé , en el mes», «( esto fue antes».
            s = replace(s, pattern: #"(?<=\S)[ \t]+(?=[,.)](?:\s|$))"#) { _ in "" }
            s = replace(s, pattern: #"(?<=[(¿¡])[ \t]+(?=\S)"#) { _ in "" }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `inner` between marks of its kind. A mark already in it (a footnote letter, a reference, a
    /// number) stays one of its own: taken in, it ended the outer one early, and the reader saw
    /// the rest («(⟦REF:Jn 1:1)⟧»).
    private static func marking(_ inner: String, _ kind: String) -> String {
        guard inner.contains("⟦") else { return "⟦\(kind):\(inner)⟧" }
        return replace(inner, pattern: #"⟦[^⟧]*⟧|[^⟦]+"#) { m in
            let part = m[0]
            let core = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.hasPrefix("⟦"), !core.isEmpty else { return part }
            return part.prefix(while: \.isWhitespace) + "⟦\(kind):\(core)⟧" + (part.last?.isWhitespace == true ? " " : "")
        }
    }

    /// The words the translators supplied stand in italics. They lose the tags without a trace:
    /// a space in their place stood before the stop («hijo ; y», «aviv .»).
    private static func withoutEmphasis(_ input: String) -> String {
        var s = input
        // Part of a word: the pronoun written onto a verb («pagar<i>la</i>», «concéda<i>se</i><i>le</i>»)
        // and the first letter of an acrostic («<b>P</b>obrecita»).
        s = replace(s, pattern: #"(?<=\p{L}{2})(?<!\b[Nn]o)(?<!Jehová)(?<!\b(?i:sobre|entre|desde|hasta|hacia|contra|ante|bajo|tras|para|por|con|sin|según|en|de|que|si|como|cuando|donde|porque|pues|mas|pero|ni|ya|todos|todas))((?:<i>(?:las?|les?|los?|me|te|se|nos|os)</i>)+)(?!\p{L})"#) { stripTags($0[1]).filter { !$0.isWhitespace } }
        s = replace(s, pattern: #"<([ibu])>(\p{Lu})</\1>(?=\p{Ll})"#) { $0[2] }
        // Between any other two letters, and between a stop and the next sentence, they stand
        // between two words: «<i>urim</i>y», «<b>Primero.</b>En».
        s = replace(s, pattern: #"(?i)(?<=[\p{L}\p{N}])(?:</?(?:i|b|u|em)>)+(?=[\p{L}\p{N}])"#) { _ in " " }
        s = replace(s, pattern: #"(?<=[.,;:!?»”)])(?:</(?i:i|b|u|em)>)+(?=\p{L})"#) { _ in " " }
        return replace(s, pattern: #"(?i)</?(?:i|b|u|em)>"#) { _ in "" }
    }

    // MARK: - Interlinear alignment notation

    /// Cheap probe: does this field use e-Sword interlinear / Strong markup?
    /// Gates `stripInterlinearNotation` so commentaries keep their `►` bullets and
    /// dictionaries keep Hebrew followed by sense numbers.
    static func isInterlinearMarkup(_ raw: String) -> Bool {
        raw.contains("<num>") || raw.contains("<NUM>")
            || raw.contains("<blu>") || raw.contains("<BLU>")
    }

    /// Remove interlinear *metadata* that e-Sword glues into the verse body.
    ///
    /// Real iRV 1960+ Génesis 1:1 as stored:
    /// ```
    /// <heb>בְּ</heb>1 <span style="color:#804DB3;"><sup> PB</sup></span> <blu>En</blu>
    /// <heb>→</heb> <span style="color:#C0C0C0;">el</span>
    /// <heb>רֵאשִׁית</heb>2 <num>H7225</num>:NCcSFC <blu>principio</blu>
    /// ```
    /// Without this pass the reader sees
    /// `בְּ 1 PB En → el רֵאשִׁית 2 H7225 :NCcSFC principio` — the word-order digits,
    /// morphology codes, alignment arrows and stray colons all render as text.
    ///
    /// Kept deliberately: `<span style="color:#C0C0C0;">` supplied words ("el", "de"),
    /// which are real Spanish the translators added and belong in the sentence, and the
    /// Latin transliteration between `</grk>` and `<num>` — that *is* the pronunciation.
    static func stripInterlinearNotation(_ input: String) -> String {
        var s = input

        // Purple morphology tags that carry no Strong number: <sup> PB</sup>, <sup> XD</sup>, and
        // those of a word with what is written on to it: <sup> PB, XD</sup>, <sup> PL, VqAT---C</sup>.
        // Restricted to the interlinear morph purple (#804DB3): #800080 is the *lemma*
        // colour in Strong lexicon articles and must never be eaten here.
        s = replace(
            s,
            pattern: #"(?is)<span[^>]*color\s*[:=]\s*["']?#?804DB3[^>]*>\s*(?:<sup[^>]*>)?[\s:]*(?:[A-Z]{1,6}|(?-i:(?![HG]\d)[A-Z][A-Za-z0-9\-]{0,11}(?:,\s*[A-Z][A-Za-z0-9\-]{0,11})*))?\s*(?:</sup>)?\s*</span>"#
        ) { _ in " " }

        // Morphology run between the last Strong and the Spanish gloss (Greek NT):
        // `<num>G3588</num> <num>G2316</num> DNSM NNSM <blu>Dios</blu>`
        //
        // Structural rule, only valid for true reverse interlinears: in a `<blu>` module
        // every Spanish word lives inside `<blu>`, so bare tokens sitting between
        // `</num>` and `<blu>` are analytical codes. Plain "RV1960 + Strong" modules have
        // no `<blu>` at all and are left untouched — there, text after `</num>` is Scripture.
        //
        // Every token is still shape-checked (must carry a capital, like `DNSM`, `VAAI3S`,
        // `RP-GSM`, `PA`, `C`, or `VFAI3S~VPAI3S` where two are possible) so an unknown `<blu>`
        // module that puts real lowercase Spanish in this slot keeps its words.
        if s.range(of: #"(?i)<blu>"#, options: .regularExpression) != nil {
            s = replace(
                s,
                pattern: #"(?i)(</num>)((?:\s+[A-Za-z][A-Za-z0-9\-~]{0,19}){1,6})(?=\s*<blu>)"#
            ) { m in
                let tokens = m[2].split(whereSeparator: \.isWhitespace)
                let allMorph = tokens.allSatisfy { $0.contains(where: \.isUppercase) }
                return allMorph ? m[1] : m[0]
            }
        }

        // Word-order index printed after the original-script run:
        // `<heb>רֵאשִׁית</heb>2` and `<grk>χαίρετε1</grk>`.
        s = replace(s, pattern: #"(?i)(</(?:heb|grk|lat|ara|syr|gra)>)\s*\d{1,3}\b"#) { $0[1] }
        s = replace(
            s,
            pattern: "([\u{0590}-\u{05FF}\u{FB1D}-\u{FB4F}\u{0370}-\u{03FF}\u{1F00}-\u{1FFF}])\\d{1,3}\\b"
        ) { $0[1] }

        // Untranslated-particle placeholders. iRV marks a Hebrew particle that has no
        // Spanish equivalent (אֵת, pronominal suffixes) with a bullet — sometimes wrapped
        // in <blu>, sometimes bare between two glosses, and a Spanish word that stands for no
        // original one with a bullet in place of that: `<heb>•</heb> <blu>Ahora,</blu>`. The Strong
        // code is kept; only the bullet is dropped, so `Jehová • es mi pastor` reads `Jehová es mi pastor`.
        s = replace(s, pattern: #"(?i)<(blu|heb|grk)>\s*[•·‒–—]\s*</\1>"#) { _ in " " }
        // With its gap where a stop follows or an opening mark stands before: «todo •, tu deseo»,
        // «¿ • Has comido».
        s = replace(s, pattern: #"\s*[•·]\s*(?=[.,;:!?»)])"#) { _ in "" }
        s = replace(s, pattern: #"(?<=[¿¡«(])\s*[•·]\s+"#) { _ in "" }
        s = replace(s, pattern: #"(?:(?<=\s)|^)[•·](?=\s|$)"#) { _ in " " }

        // Alignment pointers (`► 10`, `◄ 21`) and supplied-word arrows (`→`, `←`).
        s = replace(s, pattern: "[\u{25BA}\u{25C4}\u{25B6}\u{25C0}]\\s*\\d{0,3}") { _ in " " }
        s = s.replacingOccurrences(of: "\u{2192}", with: " ") // →
        s = s.replacingOccurrences(of: "\u{2190}", with: " ") // ←

        // Phrase-grouping brackets around multi-word alignments: ‹ τὸν9 υἱὸν10 ›
        s = s.replacingOccurrences(of: "\u{2039}", with: " ") // ‹
        s = s.replacingOccurrences(of: "\u{203A}", with: " ") // ›

        return s
    }

    // MARK: - HTML entities (complete)

    /// Decode `&#…;`, `&#x…;`, and **all** named HTML entities (`&aacute;` → á).
    /// Also combines UTF-16 surrogate pairs written as two numeric entities
    /// (seen in some e-Sword modules: `&#xDB40;&#xDC6A;`).
    static func decodeAllHTMLEntities(_ input: String) -> String {
        var s = input

        // Numeric first (Hebrew/Greek codepoints + Spanish)
        s = replace(s, pattern: #"&#(x?[0-9a-fA-F]+);"#) { m in
            let body = m[1]
            let value: UInt32?
            if body.lowercased().hasPrefix("x") {
                value = UInt32(body.dropFirst(), radix: 16)
            } else {
                value = UInt32(body)
            }
            guard let value else { return m[0] }
            // Leave surrogates as private markers so a second pass can pair them
            if value >= 0xD800 && value <= 0xDFFF {
                return String(format: "\u{FFFE}%04X", value) // temporary placeholder
            }
            guard let scalar = UnicodeScalar(value) else { return m[0] }
            return String(Character(scalar))
        }

        // Pair surrogate placeholders produced above
        s = replace(s, pattern: #"\u{FFFE}([Dd][89ABab][0-9A-Fa-f]{2})\u{FFFE}([Dd][C-Fc-f][0-9A-Fa-f]{2})"#) { m in
            guard let hi = UInt32(m[1], radix: 16), let lo = UInt32(m[2], radix: 16) else {
                return ""
            }
            let code = 0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00)
            guard let scalar = UnicodeScalar(code) else { return "" }
            return String(Character(scalar))
        }
        // Drop unpaired surrogate placeholders
        s = replace(s, pattern: #"\u{FFFE}[0-9A-Fa-f]{4}"#) { _ in "" }

        // Named — full HTML5 map (Python html.entities.name2codepoint + html5)
        s = replace(s, pattern: #"&([a-zA-Z][a-zA-Z0-9]+);"#) { m in
            let name = m[1]
            if let ch = HTMLNamedEntities.map[name] { return ch }
            // HTML entity names are case-sensitive for some; try exact then as-is variants
            if let ch = HTMLNamedEntities.map[name.lowercased()] { return ch }
            return m[0]
        }
        return s
    }

    // MARK: - RTF (legacy e-Sword — Windows-1252 like Mac)

    private static func rtfToText(_ rtf: String) -> String {
        // Font and colour tables are destinations, not text (they leaked as «Arial;»).
        var s = dropRTFDestinations(rtf)
        // \'e1 → Windows-1252 / CP1252 (NOT raw Latin-1 for 0x80–0x9F)
        s = replace(s, pattern: #"\\'([0-9a-fA-F]{2})"#) { m in
            guard let byte = UInt8(m[1], radix: 16) else { return "" }
            return windows1252Byte(byte)
        }
        // \u1234? Unicode
        s = replace(s, pattern: #"\\u(-?\d+)\??"#) { m in
            guard var n = Int(m[1]) else { return "" }
            if n < 0 { n += 65536 }
            guard n >= 0, let scalar = UnicodeScalar(n) else { return "" }
            return String(Character(scalar))
        }
        // RTF control words
        s = replace(s, pattern: #"\\[a-zA-Z]+(-?\d+)?[ ]?"#) { _ in " " }
        s = s.replacingOccurrences(of: "{", with: " ")
        s = s.replacingOccurrences(of: "}", with: " ")
        s = s.replacingOccurrences(of: "\\", with: "")
        return stripNulls(s)
    }

    /// Decode one Windows-1252 byte (matches Mac `encoding_rs::WINDOWS_1252`).
    private static func windows1252Byte(_ byte: UInt8) -> String {
        if let s = String(data: Data([byte]), encoding: .windowsCP1252), !s.isEmpty {
            return s
        }
        // Fallback: Latin-1 1:1
        return String(Character(UnicodeScalar(UInt32(byte))!))
    }

    // MARK: - Helpers

    /// `<grk>λόγος</grk>` → ` λόγος `, for each pair, searched no further than the last
    /// closing tag (see the call in `decodeModuleField`). The bound is a UTF-16 offset handed to
    /// the regex, never a cut of the string, so the text is taken apart exactly as before.
    static func unwrapLanguageTags(_ s: String) -> String {
        guard let end = lastLanguageTagCloseUTF16(in: s) else { return s }
        return replace(
            s,
            pattern: #"(?is)<(?:grk|heb|lat|ara|syr|gra)(?:\s[^>]*)?>(.*?)</(?:grk|heb|lat|ara|syr|gra)>"#,
            within: NSRange(location: 0, length: end)
        ) { m in
            " \(m[1]) "
        }
    }

    /// The UTF-16 offset where the last closing language tag (`</grk>`, `</heb>`…) ends; nil
    /// when there is none.
    static func lastLanguageTagCloseUTF16(in s: String) -> Int? {
        let whole = NSRange(s.startIndex..., in: s)
        guard let re = CompiledPatterns.regex(#"(?i)</(?:grk|heb|lat|ara|syr|gra)>"#) else { return whole.length }
        var last: NSRange?
        re.enumerateMatches(in: s, options: [], range: whole) { match, _, _ in
            last = match?.range
        }
        return last.map { $0.location + $0.length }
    }

    private static func stripTags(_ s: String) -> String {
        replace(s, pattern: #"<[^>]+>"#) { _ in " " }
    }

    private static func stripNulls(_ s: String) -> String {
        if !s.unicodeScalars.contains(where: { $0.value == 0 }) { return s }
        return String(s.unicodeScalars.filter { $0.value != 0 }.map { Character($0) })
    }

    private static func collapseWhitespace(_ s: String) -> String {
        var t = s
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{200C}", with: "")
            .replacingOccurrences(of: "\u{200D}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        t = replace(t, pattern: #"[ \t\f\v]+"#) { _ in " " }
        t = replace(t, pattern: #" *\n *"#) { _ in "\n" }
        t = replace(t, pattern: #"\n{3,}"#) { _ in "\n\n" }
        return t
    }

    /// `within`: search only that part (UTF-16 offsets); the rest is kept as it is.
    private static func replace(
        _ input: String,
        pattern: String,
        within: NSRange? = nil,
        handler: ([String]) -> String
    ) -> String {
        guard let regex = CompiledPatterns.regex(pattern) else {
            return input
        }
        let nsRange = within ?? NSRange(input.startIndex..., in: input)
        var result = ""
        var last = input.startIndex
        regex.enumerateMatches(in: input, options: [], range: nsRange) { match, _, _ in
            guard let match, let full = Range(match.range, in: input) else { return }
            result += input[last..<full.lowerBound]
            var groups: [String] = []
            for i in 0..<match.numberOfRanges {
                if let r = Range(match.range(at: i), in: input) {
                    groups.append(String(input[r]))
                } else {
                    groups.append("")
                }
            }
            result += handler(groups)
            last = full.upperBound
        }
        result += input[last...]
        return result
    }

    /// Extract color from `style="color:…"` or `color="…"` attributes.
    private static func spanAttributesLookLikeWOC(_ attrs: String) -> Bool {
        // style="color:#B34D4D" / color:#B34D4D / color = "red"
        if let re = CompiledPatterns.regex(#"(?i)(?:^|[;\s"'])color\s*[:=]\s*["']?#?([0-9a-fA-F]{3,8}|[a-z]+)"#) {
            let ns = NSRange(attrs.startIndex..., in: attrs)
            if let match = re.firstMatch(in: attrs, options: [], range: ns),
               match.numberOfRanges > 1,
               let r = Range(match.range(at: 1), in: attrs) {
                return isWordsOfChristColor(String(attrs[r]))
            }
        }
        return false
    }
}

/// Patterns compiled once and shared. The text pipeline compiled its pattern on every call —
/// each `replace` pass, each `<span>` of a lexicon entry — about a tenth of building one of
/// Multiléxico's long entries (2026-12-05). NSRegularExpression is immutable and safe to use
/// from any thread. Only literal patterns come here, so the cache stays small. A pattern that
/// does not compile is remembered too (nil): the two surrogate-pair passes of
/// `decodeAllHTMLEntities` write `\u{FFFE}`, which ICU rejects, and failed on every call.
enum CompiledPatterns {
    private final class Store: @unchecked Sendable {
        let lock = NSLock()
        var compiled: [String: NSRegularExpression?] = [:]
    }
    private static let store = Store()

    static func regex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        let key = "\(options.rawValue)\u{1F}\(pattern)"
        store.lock.lock()
        defer { store.lock.unlock() }
        if let known = store.compiled[key] { return known }
        let made = try? NSRegularExpression(pattern: pattern, options: options)
        store.compiled.updateValue(made, forKey: key)
        return made
    }
}

/// One contiguous chunk of Bible reading text (Words of Christ flagged).
struct BibleTextRun: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// The verse's words.
        case text
        /// A footnote's letter or number, raised beside the word it belongs to.
        case note
        /// A Strong number after its word («G3588»), shown while studying.
        case strong
    }

    let text: String
    let isWordsOfChrist: Bool
    var kind: Kind = .text
}
