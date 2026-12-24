import Foundation

/// Repairs characters that are damaged in the module file itself, as opposed to
/// notation the publisher meant to be there (that is `ESwordText`'s job).
///
/// Findings come from a full audit of the 130-module library on disk
/// (1.66 M rows / 580 M characters). 109 modules are completely clean; the damage is
/// concentrated and each kind decodes deterministically:
///
/// | Kind | Where | Example |
/// |------|-------|---------|
/// | private-use ligature | Reina 1569, Biblia del Oso, RV1602 | `ſan\u{E003}ificólo` → `ſanctificólo` |
/// | private-use letter | Chávez (broken copy), Keil-Delitzsch | `ling\u{F895}ística` → `lingüística` |
/// | UTF-8 read as Latin-1 | Biblia Latinoamérica 1995 | `1CrÃ³n` → `1Crón` |
/// | codepage wedge | Swanson, Tuggy, Multiléxico, Pikaza, Biblia Comentada | `tambiιn` → `también` |
/// | holam printed as yod | the Spanish Strong and the Multiléxicos made from it | `יוים` → `יוֹם` |
/// | Greek capital one letter too far | the interlinear | `Ραῦλος` → `Παῦλος` |
/// | accent in a Hebrew font | the interlinear | `Jehovב` → `Jehová` |
///
/// The codepage repair follows the Mac's rule (`text.rs` `repair_codepage_mojibake`, ported
/// 2026-11-18): one fixed table of letters, the opening `¿ ¡`, capitals stored as Hebrew
/// points, a guard for Greek letters typed as Latin look-alikes, and **never on Bible text**
/// (see `sanitize(_:codepage:)`).
///
/// **Deliberately not touched** — these look wrong but are correct content:
/// Harrison's Cyrillic schwa `ә` in `bәliyyaʿal` (phonetic transliteration), PSH2015's
/// Syriac letters (Psalm 119 acrostic markers), BTX4's Arabic (a gematria discussion).
/// That is why nothing here filters "unexpected" scripts wholesale.
enum ModuleTextRepair {

    // MARK: - Feature flag

    /// Codepage-wedge repair.
    ///
    /// On by default: it is the single largest source of garbled text in the library
    /// (Swanson alone has ~7 300 damaged characters) and, unlike the duplicate-preference
    /// rule, nothing else can help those modules — Swanson, Tuggy, Pikaza and Keil have no
    /// clean copy installed. The transform is deterministic and adjacency-guarded, so real
    /// Hebrew and Greek cannot be touched (see `repairCodepageWedges`).
    ///
    /// Set to `false` to turn it off; the value is read at catalog-scan time too, so
    /// `ModuleHealth.severity` reports wedge damage again when disabled.
    ///
    /// This is the global switch. Bible text is exempt whatever its value: pass
    /// `codepage: false` to `sanitize` instead of toggling this (it is read from background
    /// queues).
    nonisolated(unsafe) static var repairsCodepageWedges = true

    // MARK: - Entry point

    /// Full repair pass. Cheap no-op for the 109 clean modules — one scalar scan decides.
    ///
    /// `codepage: false` is for Bible text: it keeps the private-use, mojibake and
    /// dead-character repairs but never rewrites a Greek or Hebrew letter. A Bible may mean
    /// the letter it stores — the OGNTe+ interlinear writes the Latin «I» of its
    /// transliterations as a Greek Ι («Ιisu») — and no Bible in the library has this damage but
    /// the interlinear, in 27 verses, where it is plain (`restoreBlueAccents`).
    static func sanitize(_ input: String, codepage: Bool = true) -> String {
        let wedges = codepage && repairsCodepageWedges
        guard needsRepair(input, codepage: codepage) else { return input }
        var s = expandPrivateUseCharacters(input)
        s = repairMojibake(s)
        if wedges {
            s = repairCodepageWedges(s)
        }
        s = dropUnusableCharacters(s)
        return s
    }

    /// Single pass deciding whether any repair could apply. Keeps the common case free.
    static func needsRepair(_ s: String, codepage: Bool = true) -> Bool {
        let wedges = codepage && repairsCodepageWedges
        for scalar in s.unicodeScalars {
            let v = scalar.value
            if v < 0x80 { continue }
            // C1 controls, replacement char, private use, mojibake lead bytes
            if (v >= 0x80 && v <= 0x9F) || v == 0xFFFD { return true }
            if (v >= 0xE000 && v <= 0xF8FF) { return true }
            if v == 0x00C2 || v == 0x00C3 || v == 0x00E2 { return true }
            if wedges, isRemappableScalar(scalar) { return true }
        }
        return false
    }

    // MARK: - Holam printed as yod

    /// A raw dictionary entry with the holams back, in its headword and in every other Hebrew word
    /// that has its pronunciation behind it («o זְרֹעַ zeroá») or, as Vine writes, before it
    /// («roeh ( רֹעֵה , H7462 )»).
    ///
    /// The Spanish Strong, Vine and the Multiléxicos made from them print the point holam, U+05B9, as
    /// the letter yod, U+05D9: `יוים` for יוֹם, `קויל` for קוֹל, one in six of the Strong's Hebrew
    /// headwords. Such a yod stands after a letter that has no vowel, and the pronunciation printed next
    /// to the word has an «o» for it. A name of several words has one pronunciation, and each word its
    /// own tags. Checked with STRONGes, the same dictionary with its holams (2026-12-23): the 2,100 words
    /// that this changes come out as there, in «01 Diccionario strong» and in «strong-es». (The longest
    /// run of Hebrew before a pronunciation, tags and all, has 83 parts in the dictionaries installed.
    /// With no limit, a long quotation without one took a third of a second.)
    static func restoreHolams(in entry: String) -> String {
        guard entry.contains("05D9") || entry.unicodeScalars.contains("\u{05D9}") else { return entry }
        let word = #"((?:&#x(?:05[DE]|FB[23])[0-9A-F];|[\x{05D0}-\x{05EA}\x{FB2A}-\x{FB4A}])(?:&#x(?:05|FB)[0-9A-F]{2};|[\x{0590}-\x{05FF}\x{FB2A}-\x{FB4A}]|<[^>]*>|\s){0,200})"#
        let sound = #"<span[^>]*#000080[^>]*>([^<]*)"#
        let behind = restoreHolams(in: entry, where: word + sound, word: 1, sound: 2)
        return restoreHolams(in: behind, where: sound + #"</span>\s*\((?:<[^>]*>|\s)*"# + word, word: 2, sound: 1)
    }

    /// `word`, `sound`: which group of the pattern each is.
    private static func restoreHolams(in entry: String, where pattern: String, word: Int, sound: Int) -> String {
        guard let pattern = CompiledPatterns.regex(pattern) else { return entry }
        let whole = entry as NSString, out = NSMutableString(string: entry)
        for match in pattern.matches(in: entry, range: NSRange(location: 0, length: whole.length)).reversed() {
            let (headword, said) = (whole.substring(with: match.range(at: word)), whole.substring(with: match.range(at: sound)))
            if let restored = restoreHolams(headword: ESwordText.decodeAllHTMLEntities(headword), pronunciation: ESwordText.decodeAllHTMLEntities(said)) {
                out.replaceCharacters(in: match.range(at: word), with: restored)
            }
        }
        return out as String
    }

    /// nil where none is missing.
    static func restoreHolams(headword: String, pronunciation: String) -> String? {
        let scalars = Array(headword.unicodeScalars)
        guard !scalars.contains("\u{05B9}") else { return nil }
        var out = String.UnicodeScalarView(), restored = 0
        var letter: UnicodeScalar?, hasVowel = false
        for (i, scalar) in scalars.enumerated() {
            switch scalar.value {
            case 0x05D0...0x05EA:
                let isBare = i + 1 == scalars.count || !(0x0591...0x05C7).contains(scalars[i + 1].value)
                // (With a vowel of its own it is the holam of a vav that has both: `יְהויָה`, יְהוָֹה.)
                if scalar == "\u{05D9}", let before = letter, !hasVowel, isBare || before == "\u{05D5}" {
                    out.append("\u{05B9}")
                    (restored, hasVowel) = (restored + 1, true)
                } else {
                    out.append(scalar)
                    (letter, hasVowel) = (scalar, false)
                }
            case 0x05B0...0x05BB, 0x05C7:
                out.append(scalar)
                hasVowel = true
            case 0x05BC: // a dagesh, or the vowel «u» in a vav
                out.append(scalar)
                hasVowel = hasVowel || letter == "\u{05D5}"
            case 0x05C1, 0x05C2: // which of the two letters a shin is
                out.append(scalar)
            case 0xFB2A...0xFB2D, 0xFB30...0xFB4A: // a letter and its dot in one character: `שׁ`
                out.append(scalar)
                (letter, hasVowel) = (scalar, scalar == "\u{FB35}")
            default:
                out.append(scalar)
                letter = nil
            }
        }
        let sound = pronunciation.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard restored > 0, sound.count(where: { $0 == "o" }) >= restored else { return nil }
        // The yod of an unpointed word that is spoken («goy») is a letter.
        guard out.contains("\u{05D9}") || out.contains("\u{05B4}") || !sound.contains(where: { "yi".contains($0) }) else { return nil }
        return String(out)
    }

    // MARK: - Greek capitals one letter too far

    /// Words of the interlinear's Greek with their own capitals, by how each is read, which stands behind them:
    /// «Ψριστοῦ4 Ἰησοῦ3», «Christou Iêsou».
    ///
    /// It prints every capital from Π on as the next one of the alphabet: «Ραῦλος», «Τίμων», «Ψριστός», in
    /// 2,553 words (2026-12-24). Those with a breathing are right, and no other module has it.
    static func restoreGreekCapitals(_ text: String, sounds: some StringProtocol) -> String {
        let words = text.split(whereSeparator: \.isWhitespace), sounds = sounds.split(whereSeparator: \.isWhitespace).filter { $0.first?.isLetter == true }
        guard words.count == sounds.count, words.contains(where: { $0.first.map(greekCapitals.contains) ?? false }) else { return text }
        return zip(words, sounds).map { word, sound in
            guard let at = word.first.flatMap(greekCapitals.firstIndex(of:)), at > 0, word.dropFirst().first?.isLowercase == true,
                  greekSounds.first(where: { sound.lowercased().hasPrefix($0.sound) })?.letter == greekCapitals[at - 1] else { return String(word) }
            return String(greekCapitals[at - 1]) + word.dropFirst()
        }.joined(separator: " ")
    }

    private static let greekCapitals: [Character] = ["Π", "Ρ", "Σ", "Τ", "Υ", "Φ", "Χ", "Ψ", "Ω"]
    /// (Two letters before one: «ph» is no «p».)
    private static let greekSounds: [(sound: String, letter: Character)] = [
        ("ph", "Φ"), ("ps", "Ψ"), ("p", "Π"), ("r", "Ρ"), ("s", "Σ"), ("th", "Θ"), ("t", "Τ"), ("ch", "Χ"), ("h", "Υ"), ("u", "Υ"), ("y", "Υ"),
    ]

    // MARK: - Accents in a Hebrew font

    /// A verse of the interlinear with the accented letters back that it stores as Hebrew ones, each in a
    /// blue tag of its own: `<blu>Jehov</blu><blu>ב</blu>`, `<blu>ni</blu><blu>ס</blu><blu>o;</blu>`.
    ///
    /// 109 words of 27 verses (2026-12-24). The blue holds the Spanish, so a Hebrew letter alone between
    /// two pieces of it is none.
    static func restoreBlueAccents(in verse: String) -> String {
        guard verse.contains("<blu>"), let pattern = CompiledPatterns.regex(#"(</blu>)?<blu>([\x{05D0}-\x{05EA}])</blu>(<blu>)?"#) else { return verse }
        let whole = verse as NSString, out = NSMutableString(string: verse)
        for match in pattern.matches(in: verse, range: NSRange(location: 0, length: whole.length)).reversed() {
            let goesOn = match.range(at: 1).length > 0, isFollowed = match.range(at: 3).length > 0
            guard goesOn || isFollowed,
                  let accent = whole.substring(with: match.range(at: 2)).unicodeScalars.first.flatMap({ remapTable[$0] }) else { continue }
            out.replaceCharacters(in: match.range, with: (goesOn ? "" : "<blu>") + String(Character(accent)) + (isFollowed ? "" : "</blu>"))
        }
        return out as String
    }

    // MARK: - Private-use characters

    /// Glyphs from the publisher's custom font. They carry real text but render as empty
    /// boxes on iOS, which is what makes 16th-century Reina editions look broken.
    ///
    /// `U+E000` is an abbreviation glyph for *que*, so it needs a following space when the
    /// next character is a letter: `por\u{E000}es` is "porque es", not "porquees".
    private static let privateUseText: [UnicodeScalar: String] = [
        "\u{E000}": "que",   // que-abbreviation (RV1602)
        "\u{E003}": "ct",    // ct-ligature (Reina 1569 / Biblia del Oso / RV1602)
        "\u{F895}": "ü",     // u-diaeresis (broken Chávez, Keil-Delitzsch)
    ]

    /// True when this private-use glyph has a known expansion, so health scoring can tell
    /// "handled by the pipeline" apart from "still renders as a box".
    static func canExpandPrivateUse(_ scalar: UnicodeScalar) -> Bool {
        privateUseText[scalar] != nil
    }

    static func expandPrivateUseCharacters(_ input: String) -> String {
        guard input.unicodeScalars.contains(where: { $0.value >= 0xE000 && $0.value <= 0xF8FF }) else {
            return input
        }
        var out = ""
        out.reserveCapacity(input.count + 8)
        var pendingSpacer = false

        for ch in input {
            if pendingSpacer {
                pendingSpacer = false
                if ch.isLetter { out.append(" ") }
            }
            guard let scalar = ch.unicodeScalars.first,
                  ch.unicodeScalars.count == 1,
                  scalar.value >= 0xE000, scalar.value <= 0xF8FF else {
                out.append(ch)
                continue
            }
            if let text = privateUseText[scalar] {
                out.append(text)
                // Word-abbreviation glyphs need a boundary; letter substitutions do not.
                pendingSpacer = text.count > 2
            }
            // Unmapped private use renders as tofu — drop rather than show a box.
        }
        return out
    }

    // MARK: - Mojibake (UTF-8 decoded as Latin-1)

    /// `1CrÃ³n` → `1Crón`. Repairs only the matched byte pairs, never the whole string:
    /// affected rows mix correct text with damaged text, so a whole-string round-trip
    /// would fail (or worse, half-succeed) on the correct half.
    static func repairMojibake(_ input: String) -> String {
        guard input.contains("Ã") || input.contains("Â") || input.contains("â") else {
            return input
        }
        let chars = Array(input)
        var out = ""
        out.reserveCapacity(chars.count)
        var i = 0

        while i < chars.count {
            // A mis-decoded UTF-8 sequence always begins with one of these lead bytes.
            let lead = chars[i]
            let width: Int
            switch lead {
            case "Ã", "Â": width = 2   // 2-byte sequence: accented Latin, ¡, ¿, …
            case "â":      width = 3   // 3-byte sequence: “ ” ‘ ’ – — €
            default:
                out.append(lead)
                i += 1
                continue
            }
            guard i + width <= chars.count,
                  let decoded = decodeAsUTF8Bytes(chars[i..<(i + width)]) else {
                out.append(lead)
                i += 1
                continue
            }
            out.append(decoded)
            i += width
        }
        return out
    }

    /// Re-encode characters through Windows-1252 to recover the original bytes, then read
    /// them as UTF-8. Going through CP1252 rather than raw scalar values is what makes the
    /// 3-byte punctuation forms work: `â€™` is `E2 80 99`, but `€` is U+20AC, not U+0080.
    private static func decodeAsUTF8Bytes(_ slice: ArraySlice<Character>) -> Character? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(slice.count)
        for ch in slice {
            if let data = String(ch).data(using: .windowsCP1252), data.count == 1 {
                bytes.append(data[0])
                continue
            }
            // CP1252 leaves 0x81/0x8D/0x8F/0x90/0x9D undefined, so a decoder that fell back
            // to Latin-1 for those emits the raw value. `”` (E2 80 9D) lands here.
            guard let scalar = ch.unicodeScalars.first,
                  ch.unicodeScalars.count == 1,
                  scalar.value <= 0xFF else { return nil }
            bytes.append(UInt8(scalar.value))
        }
        guard let decoded = String(bytes: bytes, encoding: .utf8),
              decoded.count == 1,
              let ch = decoded.first,
              // A successful repair always yields a non-ASCII character; anything else
              // means we matched a coincidence rather than real damage.
              !ch.isASCII else { return nil }
        return ch
    }

    // MARK: - Codepage wedges

    /// Some modules were authored as Windows-1252 Spanish but written out through the
    /// Greek (CP1253) or Hebrew (CP1255) table, so every accented letter became a Greek
    /// or Hebrew letter *at the same byte value*:
    ///
    /// ```
    /// tambiιn → también      espaρol → español      Mσdulo → Módulo
    /// ΏQuι? → ¿Qué?          ֱngel → Ángel           informaciףn → información
    /// ```
    ///
    /// Safety rests on adjacency, not on the character alone: only a letter with **no
    /// neighbour of its own script**, touching a Latin letter on at least one side, is
    /// rewritten. Genuine Hebrew and Greek always comes in runs (a Hebrew point follows its
    /// letter), so a real lemma such as `ἀγάπη` or `לֵב` can never be altered. The scan unit
    /// is the Unicode scalar: four of the five Hebrew capitals are combining points, which
    /// fuse into the previous character and would be invisible to a `Character` scan.
    ///
    /// At a word's start a Greek letter may simply have been typed for the Latin letter it
    /// looks like («νida» for «vida»): when the text has that Latin word, the letter stays.
    ///
    /// This does **not** rescue the broken Chávez copy: there the damage runs both ways
    /// (its Spanish became Hebrew *and* its Hebrew became Latin), which is why that module
    /// is flagged so the clean copy is preferred instead.
    static func repairCodepageWedges(_ input: String) -> String {
        guard input.unicodeScalars.contains(where: isRemappableScalar) else { return input }

        let scalars = Array(input.unicodeScalars)
        var out = String.UnicodeScalarView()
        out.reserveCapacity(scalars.count)
        var vocabulary: Set<String>?
        var changed = false

        for k in scalars.indices {
            let c = scalars[k]
            guard let fixed = remapTable[c] else {
                out.append(c)
                continue
            }
            let prev: UnicodeScalar = k > 0 ? scalars[k - 1] : " "
            let next: UnicodeScalar = k + 1 < scalars.count ? scalars[k + 1] : " "
            // A neighbour of the same script means this is genuine Greek / Hebrew.
            let sameScript = isGreek(c) ? isGreek : isHebrew
            if sameScript(prev) || sameScript(next) {
                out.append(c)
                continue
            }
            let latinBefore = isRepairLatin(prev)
            let latinAfter = isRepairLatin(next)
            guard latinBefore || latinAfter else {
                out.append(c)
                continue
            }
            if !latinBefore, let lookalike = latinLookalike[c] {
                // Word-initial look-alike: «νida» stays when the text says «vida».
                var word = String(Character(lookalike))
                var j = k + 1
                while j < scalars.count, isRepairLatin(scalars[j]) {
                    word += scalars[j].properties.lowercaseMapping
                    j += 1
                }
                if vocabulary == nil { vocabulary = latinWords(scalars) }
                if vocabulary?.contains(word) == true {
                    out.append(c)
                    continue
                }
            }
            out.append(fixed)
            changed = true
        }
        return changed ? String(out) : input
    }

    /// The lower-case Latin words of a text, as it is stored (for the look-alike check).
    private static func latinWords(_ scalars: [UnicodeScalar]) -> Set<String> {
        var words: Set<String> = []
        var current = ""
        for scalar in scalars {
            if isRepairLatin(scalar) {
                current += scalar.properties.lowercaseMapping
            } else if !current.isEmpty {
                words.insert(current)
                current = ""
            }
        }
        if !current.isEmpty { words.insert(current) }
        return words
    }

    /// How many damaged letters sit inside Latin words. Used for health scoring; stricter
    /// than the repair rule (both sides must be Latin) so the score never inflates.
    static func countCodepageWedges(_ input: String) -> Int {
        guard input.unicodeScalars.contains(where: isRemappableScalar) else { return 0 }
        let scalars = Array(input.unicodeScalars)
        var count = 0
        for k in scalars.indices where k > 0 && k + 1 < scalars.count {
            guard remapTable[scalars[k]] != nil else { continue }
            if isRepairLatin(scalars[k - 1]) && isRepairLatin(scalars[k + 1]) {
                count += 1
            }
        }
        return count
    }

    /// Runs of original script that were mangled *into* Latin — the opposite direction to
    /// `countCodepageWedges`, and not repairable one-way.
    ///
    /// The broken Chávez lost its Spanish accents to Hebrew **and** its Hebrew to Latin
    /// (`àÆáÀéåéï` is a Hebrew word read through CP1252). Four or more consecutive
    /// non-ASCII Latin letters is the fingerprint: real Spanish never stacks them —
    /// `niño` and `Génesis` have one apiece. Across the 130-module library this fires on
    /// exactly three files, all genuinely damaged.
    ///
    /// Counting this is what keeps the damaged Chávez ranked below its clean twin even
    /// when wedge repair has already fixed its Spanish.
    static func countMangledScriptRuns(_ input: String) -> Int {
        var count = 0
        var run = 0
        for ch in input {
            if isHighLatinLetter(ch) {
                run += 1
                if run == 4 { count += 1 }
            } else {
                run = 0
            }
        }
        return count
    }

    /// Latin-1 Supplement / Latin Extended-A letter (à, Æ, é, ï, ā …) — never plain ASCII.
    private static func isHighLatinLetter(_ ch: Character) -> Bool {
        guard ch.isLetter, ch.unicodeScalars.count == 1, let scalar = ch.unicodeScalars.first else {
            return false
        }
        return scalar.value >= 0x00C0 && scalar.value <= 0x024F
    }

    static func hasMojibakeSignature(_ input: String) -> Bool {
        guard input.contains("Ã") || input.contains("Â") || input.contains("â") else { return false }
        return repairMojibake(input) != input
    }

    // MARK: - Unusable characters

    /// C1 controls and replacement characters survive some legacy conversions and render
    /// as nothing or as `�`. Unmapped private use is handled in the expansion pass.
    static func dropUnusableCharacters(_ input: String) -> String {
        guard input.unicodeScalars.contains(where: {
            ($0.value >= 0x80 && $0.value <= 0x9F) || $0.value == 0xFFFD
        }) else { return input }
        var scalars = String.UnicodeScalarView()
        for scalar in input.unicodeScalars {
            let v = scalar.value
            if (v >= 0x80 && v <= 0x9F) || v == 0xFFFD { continue }
            scalars.append(scalar)
        }
        return String(scalars)
    }

    // MARK: - Tables

    /// Greek (CP1253) and Hebrew (CP1255) scalars → the character the Spanish text had at
    /// that byte. The Mac's table (`unmojibake`), not the whole codepage: measured on the
    /// library, the other letters only misfire on words a publisher typed with a Greek
    /// look-alike («Cristο», «Amοs», «vouς», «Βetfage»).
    ///
    /// - `τ` is the one deliberate departure from the byte: romanised Greek spells omega
    ///   as a macron o, and these lexicons shipped it as tau (`kτmē` → `kōmē`).
    /// - `φ` → `ö` is kept from the earlier iOS table for Keil-Delitzsch's German
    ///   (`Sφhne`, `Sprichwφrter`); it is not a Latin look-alike and never misfired.
    private static let remapTable: [UnicodeScalar: UnicodeScalar] = [
        // CP1252 byte rendered through CP1253 (Greek)
        "\u{03B1}": "\u{00E1}", // α → á
        "\u{03B9}": "\u{00E9}", // ι → é
        "\u{03BD}": "\u{00ED}", // ν → í
        "\u{03C3}": "\u{00F3}", // σ → ó
        "\u{03CA}": "\u{00FA}", // ϊ → ú
        "\u{03C1}": "\u{00F1}", // ρ → ñ
        "\u{03CC}": "\u{00FC}", // ό → ü
        "\u{0391}": "\u{00C1}", // Α → Á
        "\u{0399}": "\u{00C9}", // Ι → É
        "\u{039D}": "\u{00CD}", // Ν → Í
        "\u{03A3}": "\u{00D3}", // Σ → Ó
        "\u{03AA}": "\u{00DA}", // Ϊ → Ú
        "\u{03A1}": "\u{00D1}", // Ρ → Ñ
        "\u{038F}": "\u{00BF}", // Ώ → ¿
        "\u{0385}": "\u{00A1}", // ΅ → ¡
        "\u{03C4}": "\u{014D}", // τ → ō
        "\u{03A4}": "\u{014C}", // Τ → Ō
        "\u{03C6}": "\u{00F6}", // φ → ö
        "\u{03A6}": "\u{00D6}", // Φ → Ö
        // CP1252 byte rendered through CP1255 (Hebrew letters, then the points that stand
        // for the capitals)
        "\u{05D1}": "\u{00E1}", // ב → á
        "\u{05D9}": "\u{00E9}", // י → é
        "\u{05DD}": "\u{00ED}", // ם → í
        "\u{05E3}": "\u{00F3}", // ף → ó
        "\u{05EA}": "\u{00FA}", // ת → ú
        "\u{05E1}": "\u{00F1}", // ס → ñ
        "\u{05B1}": "\u{00C1}", // hataf segol → Á
        "\u{05B9}": "\u{00C9}", // holam → É
        "\u{05BD}": "\u{00CD}", // meteg → Í
        "\u{05C3}": "\u{00D3}", // sof pasuq → Ó
        "\u{05C1}": "\u{00D1}", // shin dot → Ñ
    ]

    /// The Latin letter a Greek one is drawn like (`latin_lookalike`).
    private static let latinLookalike: [UnicodeScalar: UnicodeScalar] = [
        "\u{0391}": "a", // Α
        "\u{0399}": "i", // Ι
        "\u{039D}": "n", // Ν
        "\u{03A1}": "p", // Ρ
        "\u{03A4}": "t", // Τ
        "\u{03B1}": "a", // α
        "\u{03B9}": "i", // ι
        "\u{03BD}": "v", // ν
        "\u{03C1}": "p", // ρ
    ]

    /// Letters that make a neighbour "Latin text" (`is_latin_letter`): ASCII, the Spanish
    /// accents, the grave / circumflex vowels and ç, and the macron and dotted letters of
    /// the transliterations lexicons print beside a headword (kōmē, šālôm).
    private static let latinExtras: Set<UnicodeScalar> = {
        let values: [UInt32] = [
            0x00E1, 0x00E9, 0x00ED, 0x00F3, 0x00FA, 0x00FC, 0x00F1, // á é í ó ú ü ñ
            0x00C1, 0x00C9, 0x00CD, 0x00D3, 0x00DA, 0x00DC, 0x00D1, // Á É Í Ó Ú Ü Ñ
            0x00E0, 0x00E8, 0x00EC, 0x00F2, 0x00F9,                 // à è ì ò ù
            0x00E2, 0x00EA, 0x00EE, 0x00F4, 0x00FB, 0x00E7, 0x00C7, // â ê î ô û ç Ç
            0x0101, 0x0113, 0x012B, 0x014D, 0x016B,                 // ā ē ī ō ū
            0x0100, 0x0112, 0x012A, 0x014C, 0x016A,                 // Ā Ē Ī Ō Ū
            0x0161, 0x0160, 0x1E25, 0x1E63, 0x1E6D,                 // š Š ḥ ṣ ṭ
            0x0115, 0x0103, 0x014F,                                 // ĕ ă ŏ
        ]
        return Set(values.compactMap(UnicodeScalar.init))
    }()

    private static func isRemappableScalar(_ scalar: UnicodeScalar) -> Bool {
        remapTable[scalar] != nil
    }

    private static func isRepairLatin(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        if v < 0x80 {
            return (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
        }
        return latinExtras.contains(scalar)
    }

    private static func isGreek(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        return (v >= 0x0370 && v <= 0x03FF) || (v >= 0x1F00 && v <= 0x1FFF)
    }

    private static func isHebrew(_ scalar: UnicodeScalar) -> Bool {
        scalar.value >= 0x0590 && scalar.value <= 0x05FF
    }
}
