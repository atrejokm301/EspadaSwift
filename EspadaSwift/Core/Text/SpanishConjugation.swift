import Foundation

/// Spanish verb forms, for one question only: is a tapped word a form of a given infinitive?
///
/// Ported from Espada3.7 (`src-tauri/src/conjugation.rs`) with the same semantics. The Strong
/// bridge asks it with the infinitive glosses of the tapped word's own Strong family
/// (G622 → «destruir, perder, perecer»), so a dictionary article is reached from stem-changing
/// and irregular forms too: pierda → perder → PERDICIÓN, murió → morir → MUERTO,
/// creyó → creer → CREER. Generation is deliberately generous (every stem change is tried on
/// every verb and person): a form a verb does not really have can only match a word whose own
/// Strong family already lists that verb, and a miss only means "no bridge".
///
/// Character-level work runs on Unicode scalars, the Swift counterpart of Rust's `char`, and
/// strings are matched exactly (scalar for scalar, as Rust compares bytes) rather than by
/// Swift's canonical equivalence.
enum SpanishConjugation {

    // MARK: - Folding

    /// Lowercase with acute / grave / diaeresis / circumflex removed; ñ kept (the bridge's folding).
    static func fold(_ s: String) -> String {
        let scalars = Array(s.unicodeScalars)
        // Rust's `trim`: Unicode White_Space only (CharacterSet's set would also strip U+200B).
        guard let first = scalars.firstIndex(where: { !$0.properties.isWhitespace }),
              let last = scalars.lastIndex(where: { !$0.properties.isWhitespace })
        else { return "" }
        var out = String.UnicodeScalarView()
        for c in lowercase(Array(scalars[first...last])) {
            switch c {
            case "á", "à", "ä", "â": out.append("a")
            case "é", "è", "ë", "ê": out.append("e")
            case "í", "ì", "ï", "î": out.append("i")
            case "ó", "ò", "ö", "ô": out.append("o")
            case "ú", "ù", "ü", "û": out.append("u")
            default: out.append(c)
            }
        }
        return String(out)
    }

    /// Rust's `str::to_lowercase`: the full lowercase mapping of every scalar plus its one
    /// contextual rule, Σ → ς at the end of a word (Swift's `lowercased()` has no final sigma).
    private static func lowercase(_ scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var out: [Unicode.Scalar] = []
        out.reserveCapacity(scalars.count)
        for (i, c) in scalars.enumerated() {
            if c == "\u{03A3}" {
                let wordFinal = caseIgnorableThenCased(scalars[..<i].reversed())
                    && !caseIgnorableThenCased(scalars[(i + 1)...])
                out.append(wordFinal ? "\u{03C2}" : "\u{03C3}")
            } else {
                out.append(contentsOf: c.properties.lowercaseMapping.unicodeScalars)
            }
        }
        return out
    }

    /// Unicode's Final_Sigma test: past any case-ignorable scalars, is the next one cased?
    private static func caseIgnorableThenCased(_ scalars: some Sequence<Unicode.Scalar>) -> Bool {
        scalars.first(where: { !$0.properties.isCaseIgnorable })?.properties.isCased ?? false
    }

    /// `s` without `suffix`, or nil when `s` does not end with it (Rust's `strip_suffix`,
    /// compared scalar by scalar as Rust compares bytes).
    private static func stripSuffix(_ s: String, _ suffix: String) -> String? {
        let scalars = s.unicodeScalars
        let tail = suffix.unicodeScalars
        let n = tail.count
        guard scalars.suffix(n).elementsEqual(tail) else { return nil }
        return String(scalars.dropLast(n))
    }

    private static func endsWith(_ s: String, _ suffix: String) -> Bool {
        stripSuffix(s, suffix) != nil
    }

    // MARK: - Infinitives

    private enum VerbClass {
        case ar, er, ir
    }

    /// Folded infinitive without a reflexive «-se» (arrepentirse → arrepentir).
    private static func baseInfinitive(_ inf: String) -> String {
        let f = fold(inf)
        if let s = stripSuffix(f, "se"), endsWith(s, "r") {
            return s
        }
        return f
    }

    private static func split(_ base: String) -> (stem: String, verbClass: VerbClass)? {
        let scalars = base.unicodeScalars
        guard scalars.count >= 2, scalars.allSatisfy(\.properties.isAlphabetic) else { return nil }
        if let s = stripSuffix(base, "ar") { return (s, .ar) }
        if let s = stripSuffix(base, "er") { return (s, .er) }
        if let s = stripSuffix(base, "ir") { return (s, .ir) }
        return nil
    }

    /// A one-word gloss that looks like an infinitive (amar, perder, arrepentirse, oír).
    static func isInfinitive(_ word: String) -> Bool {
        let b = baseInfinitive(word)
        return b.unicodeScalars.count >= 2 && split(b) != nil
    }

    // MARK: - Endings

    // Endings without accents (forms are compared folded).
    private static let arEnd: [String] = [
        "o", "as", "a", "amos", "ais", "an", // presente
        "e", "aste", "asteis", "aron", // pretérito (o, amos above)
        "aba", "abas", "abamos", "abais", "aban", // imperfecto
        "es", "emos", "eis", "en", // presente de subjuntivo (e above)
        "ara", "aras", "aramos", "arais", "aran", "ase", "ases", "asemos", "aseis", "asen",
        "are", "ares", "aremos", "areis", "aren", // futuro de subjuntivo (RV: «amare»)
        "ad", "ando", "ado", "ada", "ados", "adas", "ar",
    ]
    private static let erEnd: [String] = [
        "o", "es", "e", "emos", "eis", "en", // presente
        "i", "iste", "io", "imos", "isteis", "ieron", // pretérito
        "ia", "ias", "iamos", "iais", "ian", // imperfecto
        "a", "as", "amos", "ais", "an", // presente de subjuntivo
        "iera", "ieras", "ieramos", "ierais", "ieran", "iese", "ieses", "iesemos", "ieseis", "iesen",
        "iere", "ieres", "ieremos", "iereis", "ieren", // futuro de subjuntivo (RV: «creyere»)
        "ed", "iendo", "ido", "ida", "idos", "idas", "er",
    ]
    private static let irEnd: [String] = [
        "o", "es", "e", "imos", "is", "en", // presente
        "i", "iste", "io", "isteis", "ieron", // pretérito (imos above)
        "ia", "ias", "iamos", "iais", "ian", // imperfecto
        "a", "as", "amos", "ais", "an", // presente de subjuntivo
        "iera", "ieras", "ieramos", "ierais", "ieran", "iese", "ieses", "iesemos", "ieseis", "iesen",
        "iere", "ieres", "ieremos", "iereis", "ieren", // futuro de subjuntivo
        "id", "iendo", "ido", "ida", "idos", "idas", "ir",
    ]
    /// Futuro and condicional, added to the infinitive (or an irregular future stem).
    private static let futEnd: [String] = ["e", "as", "a", "emos", "eis", "an", "ia", "ias", "iamos", "iais", "ian"]
    /// Pretérito fuerte (tuv-, pus-, dij-) and the subjunctives built on it.
    private static let pretStrong: [String] = [
        "e", "iste", "o", "imos", "isteis", "ieron", "iera", "ieras", "ieramos", "ierais", "ieran",
        "iese", "ieses", "iesemos", "ieseis", "iesen", "iere", "ieres", "ieremos", "iereis", "ieren",
    ]
    /// Presente in -go / -zc and its subjunctive (tengo, tenga; conduzco, conduzca).
    private static let s1End: [String] = ["o", "a", "as", "amos", "ais", "an"]

    // MARK: - Regular generation

    private static func isVowel(_ c: Unicode.Scalar) -> Bool {
        switch c {
        case "a", "e", "i", "o", "u": return true
        default: return false
        }
    }

    /// The stem with every stem change tried on its last vowel: e → ie / i, o → ue / u, u → ue,
    /// i → ie (the silent u of -gu / -qu is skipped: seguir → sigu-, querer → quier-).
    private static func stemVariants(_ stem: String) -> [String] {
        let chars = Array(stem.unicodeScalars)
        var out = [stem]
        var i = chars.count
        while i > 0 {
            i -= 1
            // The u of «gu»/«qu» is silent when the stem ends there or a vowel follows it.
            let silentU = chars[i] == "u"
                && i > 0
                && (chars[i - 1] == "g" || chars[i - 1] == "q")
                && (i + 1 == chars.count || isVowel(chars[i + 1]))
            if isVowel(chars[i]) && !silentU {
                for sw in swaps(chars[i]) {
                    var v = String.UnicodeScalarView(chars[..<i])
                    v.append(contentsOf: sw.unicodeScalars)
                    v.append(contentsOf: chars[(i + 1)...])
                    out.append(String(v))
                }
                break
            }
        }
        return out
    }

    /// The stem changes tried on a vowel («a» has none).
    private static func swaps(_ vowel: Unicode.Scalar) -> [String] {
        switch vowel {
        case "e": return ["ie", "i"]
        case "o": return ["ue", "u"]
        case "u": return ["ue"]
        case "i": return ["ie"]
        default: return []
        }
    }

    /// stem + ending with Spanish spelling rules; a few rules add a second spelling.
    private static func join(_ stem: String, _ end: String, _ verbClass: VerbClass, into out: inout Set<String>) {
        let endChars = end.unicodeScalars
        let first = endChars.first
        let guQu = endsWith(stem, "gu") || endsWith(stem, "qu")
        // Unstressed i between vowels is y: creyó, cayó, oyó, huyó, leyendo, trayendo.
        var e = end
        if verbClass != .ar,
           !guQu,
           let last = stem.unicodeScalars.last, isVowel(last),
           first == "i",
           let second = endChars.dropFirst().first, second == "a" || second == "e" || second == "o" {
            e = "y" + String(endChars.dropFirst())
        }
        var s = stem
        switch verbClass {
        case .ar:
            if first == "e" {
                if let b = stripSuffix(s, "c") {
                    s = b + "qu" // busqué
                } else if endsWith(s, "g") {
                    s += "u" // llegué
                } else if let b = stripSuffix(s, "z") {
                    s = b + "c" // alcé
                }
            }
        case .er, .ir:
            if first == "a" || first == "o" {
                if let b = stripSuffix(s, "gu") {
                    s = b + "g" // sigo, siga
                } else if let b = stripSuffix(s, "g") {
                    s = b + "j" // escojo, escoja
                } else if let b = stripSuffix(s, "c") {
                    out.insert(b + "z" + e) // venzo
                    s = b + "zc" // conozco, obedezca, aborrezca
                } else if verbClass == .ir && endsWith(s, "u") && !guQu {
                    s += "y" // huyo, destruya
                }
            } else if verbClass == .ir && first == "e" && endsWith(s, "u") && !guQu {
                s += "y" // huye, destruyen
            }
        }
        out.insert(s + e)
    }

    // MARK: - Irregular verbs

    /// Irregular verbs and their compounds (mantener, componer, bendecir, conducir…).
    private struct Irregular {
        let base: String
        /// Also for longer infinitives ending in `base` (the prefix is kept).
        let compounds: Bool
        let pret: [String]
        let fut: String?
        let s1: String?
        let extra: [String]
    }

    private static let irregulars: [Irregular] = [
        Irregular(base: "tener", compounds: true, pret: ["tuv"], fut: "tendr", s1: "teng", extra: ["ten"]),
        Irregular(base: "poner", compounds: true, pret: ["pus"], fut: "pondr", s1: "pong", extra: ["pon", "puesto", "puesta", "puestos", "puestas"]),
        Irregular(base: "venir", compounds: true, pret: ["vin"], fut: "vendr", s1: "veng", extra: ["ven"]),
        Irregular(base: "decir", compounds: true, pret: ["dij"], fut: "dir", s1: "dig", extra: ["di", "dicho", "dicha", "dichos", "dichas"]),
        Irregular(base: "bendecir", compounds: false, pret: [], fut: nil, s1: nil, extra: ["bendito", "bendita", "benditos", "benditas"]),
        Irregular(base: "maldecir", compounds: false, pret: [], fut: nil, s1: nil, extra: ["maldito", "maldita", "malditos", "malditas"]),
        Irregular(base: "hacer", compounds: true, pret: ["hic", "hiz"], fut: "har", s1: "hag", extra: ["haz", "hecho", "hecha", "hechos", "hechas"]),
        Irregular(base: "satisfacer", compounds: false, pret: ["satisfic", "satisfiz"], fut: "satisfar", s1: "satisfag", extra: ["satisfecho", "satisfecha", "satisfechos", "satisfechas"]),
        Irregular(base: "poder", compounds: false, pret: ["pud"], fut: "podr", s1: nil, extra: []),
        Irregular(base: "querer", compounds: false, pret: ["quis"], fut: "querr", s1: nil, extra: []),
        Irregular(base: "saber", compounds: false, pret: ["sup"], fut: "sabr", s1: nil, extra: ["se", "sepa", "sepas", "sepamos", "sepais", "sepan"]),
        Irregular(base: "caber", compounds: false, pret: ["cup"], fut: "cabr", s1: "quep", extra: []),
        Irregular(base: "haber", compounds: false, pret: ["hub"], fut: "habr", s1: nil, extra: ["he", "has", "ha", "hemos", "han", "hay", "haya", "hayas", "hayamos", "hayais", "hayan"]),
        Irregular(base: "estar", compounds: false, pret: ["estuv"], fut: nil, s1: nil, extra: ["estoy"]),
        Irregular(base: "andar", compounds: true, pret: ["anduv"], fut: nil, s1: nil, extra: []),
        Irregular(base: "traer", compounds: true, pret: ["traj"], fut: nil, s1: "traig", extra: []),
        Irregular(base: "caer", compounds: true, pret: [], fut: nil, s1: "caig", extra: []),
        Irregular(base: "oir", compounds: false, pret: [], fut: nil, s1: "oig", extra: ["oyes", "oye", "oyen", "oid", "oido", "oida", "oidos", "oidas", "oyendo"]),
        Irregular(base: "salir", compounds: true, pret: [], fut: "saldr", s1: "salg", extra: ["sal"]),
        Irregular(base: "valer", compounds: true, pret: [], fut: "valdr", s1: "valg", extra: []),
        Irregular(base: "ducir", compounds: true, pret: ["duj"], fut: nil, s1: "duzc", extra: []),
        Irregular(base: "morir", compounds: false, pret: [], fut: nil, s1: nil, extra: ["muerto", "muerta", "muertos", "muertas"]),
        Irregular(base: "abrir", compounds: false, pret: [], fut: nil, s1: nil, extra: ["abierto", "abierta", "abiertos", "abiertas"]),
        Irregular(base: "cubrir", compounds: true, pret: [], fut: nil, s1: nil, extra: ["cubierto", "cubierta", "cubiertos", "cubiertas"]),
        Irregular(base: "scribir", compounds: true, pret: [], fut: nil, s1: nil, extra: ["scrito", "scrita", "scritos", "scritas"]),
        Irregular(base: "olver", compounds: true, pret: [], fut: nil, s1: nil, extra: ["uelto", "uelta", "ueltos", "ueltas"]),
        Irregular(base: "romper", compounds: true, pret: [], fut: nil, s1: nil, extra: ["roto", "rota", "rotos", "rotas"]),
        Irregular(base: "reir", compounds: true, pret: [], fut: nil, s1: nil, extra: ["rio", "rieron", "ria", "rias", "riamos", "riais", "rian", "riera", "rieran", "riese", "riere", "rieren", "riendo", "rie", "ries", "rien"]),
        Irregular(
            base: "ser",
            compounds: false,
            pret: [],
            fut: nil,
            s1: nil,
            extra: [
                "soy", "eres", "es", "somos", "sois", "son", "era", "eras", "eramos", "erais", "eran", "fui", "fuiste", "fue",
                "fuimos", "fuisteis", "fueron", "sea", "seas", "seamos", "seais", "sean", "fuera", "fueras", "fueramos",
                "fuerais", "fueran", "fuese", "fueses", "fuesen", "fuere", "fueres", "fueremos", "fuereis", "fueren", "sed",
                "siendo", "sido",
            ]
        ),
        Irregular(
            base: "ir",
            compounds: false,
            pret: [],
            fut: nil,
            s1: nil,
            extra: [
                "voy", "vas", "va", "vamos", "vais", "van", "iba", "ibas", "ibamos", "ibais", "iban", "fui", "fuiste", "fue",
                "fuimos", "fuisteis", "fueron", "vaya", "vayas", "vayamos", "vayais", "vayan", "fuera", "fueras", "fueran",
                "fuese", "fuere", "fueres", "fueren", "ve", "id", "idos", "yendo", "ido",
            ]
        ),
        Irregular(
            base: "dar",
            compounds: false,
            pret: [],
            fut: nil,
            s1: nil,
            extra: [
                "doy", "di", "diste", "dio", "dimos", "disteis", "dieron", "diera", "dieras", "dieramos", "dierais", "dieran",
                "diese", "diere", "dieres", "dieren", "de", "des", "demos", "deis", "den",
            ]
        ),
        Irregular(
            base: "ver",
            compounds: false,
            pret: [],
            fut: nil,
            s1: nil,
            extra: [
                "veo", "vi", "viste", "vio", "vimos", "visteis", "vieron", "viera", "vieras", "vieran", "viese", "viere",
                "vieres", "vieren", "vea", "veas", "veamos", "veais", "vean", "veia", "veias", "veiamos", "veiais", "veian",
                "visto", "vista", "vistos", "vistas", "viendo",
            ]
        ),
    ]

    /// The irregular entries that apply to `base`, each with the prefix of a compound
    /// (empty for the verb itself: bendecir → «ben» + decir and bendecir itself).
    private static func irregularPrefixes(_ base: String) -> [(irr: Irregular, prefix: String)] {
        irregulars.compactMap { irr in
            if base == irr.base {
                return (irr, "")
            }
            if irr.compounds, let prefix = stripSuffix(base, irr.base), !prefix.isEmpty {
                return (irr, prefix)
            }
            return nil
        }
    }

    // MARK: - Forms

    /// Every (folded) form generated for an infinitive; cached per infinitive.
    static func forms(of infinitive: String) -> Set<String> {
        let base = baseInfinitive(infinitive)
        if let cached = formsCache.value(for: base) {
            return cached
        }
        var out = Set<String>()
        if let parts = split(base) {
            let stem = parts.stem
            let verbClass = parts.verbClass
            out.insert(base)
            if !stem.isEmpty {
                let ends: [String]
                switch verbClass {
                case .ar: ends = arEnd
                case .er: ends = erEnd
                case .ir: ends = irEnd
                }
                for s in stemVariants(stem) {
                    for e in ends {
                        join(s, e, verbClass, into: &out)
                    }
                }
            }
            for e in futEnd {
                out.insert(base + e)
            }
            for (irr, prefix) in irregularPrefixes(base) {
                for p in irr.pret {
                    let afterJ = endsWith(p, "j")
                    for e in pretStrong {
                        // After j the «ie» of an ending is «e»: dijeron, trajera, condujese.
                        var ending = e
                        if afterJ, e.hasPrefix("i"), e.dropFirst().hasPrefix("e") {
                            ending = String(e.dropFirst())
                        }
                        out.insert(prefix + p + ending)
                    }
                }
                if let f = irr.fut {
                    for e in futEnd {
                        out.insert(prefix + f + e)
                    }
                }
                if let s1 = irr.s1 {
                    for e in s1End {
                        out.insert(prefix + s1 + e)
                    }
                }
                for x in irr.extra {
                    out.insert(prefix + x)
                }
            }
        }
        formsCache.store(out, for: base)
        return out
    }

    /// Generated forms per base infinitive (non-infinitives cache an empty set). As in the Rust
    /// version, generation runs outside the lock: two threads may build the same set at once,
    /// and both build an identical set.
    private final class FormsCache: @unchecked Sendable {
        private let lock = NSLock()
        /// Keyed by UTF-8 bytes like Rust's map: a String key would merge canonically equivalent
        /// spellings (a decomposed ñ) and make a result depend on which spelling came first.
        private var sets: [[UInt8]: Set<String>] = [:]

        func value(for base: String) -> Set<String>? {
            let key = Array(base.utf8)
            lock.lock(); defer { lock.unlock() }
            return sets[key]
        }

        func store(_ forms: Set<String>, for base: String) {
            let key = Array(base.utf8)
            lock.lock(); defer { lock.unlock() }
            sets[key] = forms
        }
    }

    private static let formsCache = FormsCache()

    // MARK: - Matching

    /// Attached pronouns; every one that ends the word is stripped (no first-match stop).
    private static let clitics: [String] = [
        "selas", "selos", "sela", "selo", "nos", "les", "los", "las", "me", "te", "se", "os", "lo", "la", "le",
    ]

    /// The word and the word without up to two attached pronouns (dámelo → dame → da;
    /// levantaos → levantad; decidle → decid). The first pronoun must leave 3 letters, so
    /// «Dios» is never «di» + «os».
    private static func wordCandidates(_ word: String) -> [String] {
        var out = [word]
        var frontier = [word]
        for depth in 0..<2 {
            let minLen = depth == 0 ? 3 : 2
            var next: [String] = []
            for x in frontier {
                for c in clitics {
                    if let r = stripSuffix(x, c), r.unicodeScalars.count >= minLen {
                        next.append(r)
                        if c == "os", let last = r.unicodeScalars.last, last == "a" || last == "e" || last == "i" {
                            next.append(r + "d") // levanta-os → levantad
                        }
                    }
                }
            }
            out.append(contentsOf: next)
            frontier = next
        }
        return out
    }

    /// Is `word` a form of the verb `infinitive`? (pierda/perder, murió/morir, dijo/decir,
    /// creyó/creer, arrepentíos/arrepentirse). Accents never matter.
    static func isForm(_ word: String, of infinitive: String) -> Bool {
        guard isInfinitive(infinitive) else { return false }
        let w = fold(word)
        guard w.unicodeScalars.count >= 2 else { return false }
        let known = forms(of: infinitive)
        return wordCandidates(w).contains { containsExactly(known, $0) }
    }

    /// Membership compared scalar by scalar, as Rust's set compares bytes; `Set.contains` alone
    /// would also accept a canonically equivalent spelling (a decomposed ñ).
    private static func containsExactly(_ forms: Set<String>, _ s: String) -> Bool {
        guard let i = forms.firstIndex(of: s) else { return false }
        return forms[i].unicodeScalars.elementsEqual(s.unicodeScalars)
    }

    // MARK: - Anchors

    /// Beginnings a related noun shares with this verb: the infinitive and its stems (stem
    /// changes and irregular stems included), each at least 4 letters (perder → perd, pierd;
    /// morir → muer; decir → dich via «dicho»).
    static func lemmaAnchors(_ infinitive: String) -> [String] {
        let base = baseInfinitive(infinitive)
        var out = [base]
        func push(_ s: String) {
            if s.unicodeScalars.count >= 4 && !out.contains(s) {
                out.append(s)
            }
        }
        if let parts = split(base) {
            for v in stemVariants(parts.stem) {
                push(v)
            }
            for (irr, prefix) in irregularPrefixes(base) {
                for p in irr.pret {
                    push(prefix + p)
                }
                // («Diste» is no beginning of «distribución».)
                for x in irr.extra where !["dar", "ir", "ser"].contains(irr.base) {
                    push(prefix + x)
                }
            }
        }
        return out
    }

    // MARK: - The verb of a form

    /// The verbs that a word may be a form of, the likelier ones first: «tomar» for «tomó», «pedir» for «pidió», «decir» for «dijo»,
    /// «hacer» for «hacerlo». It goes by endings that hardly anything but a verb has, and by their accents, and knows no verbs:
    /// some that it gives are none («saler», for «salió»). So they are for being looked for in a dictionary, and only there.
    static func infinitives(of word: String) -> [String] {
        let word = word.precomposedStringWithCanonicalMapping, small = word.lowercased()
        guard !likeForms.contains(small), small == word || !names.contains(small) else { return [] }
        var out: [String] = []
        for form in [small] + withoutPronouns(small) {
            let known = irregularForms[form].map { [$0] } ?? strong(form)
            for verb in known.isEmpty ? regular(form) : known where !likeInfinitives.contains(verb) && !out.contains(verb) { out.append(verb) }
        }
        // («Oir», as it used to be written.)
        return out + out.filter { $0.hasSuffix("ír") }.map(fold)
    }

    /// Of a verb that has another stem for some of its forms: «tuvo», «dijeron», «pondrá», «venga», «vuelto».
    private static func strong(_ form: String) -> [String] {
        let bare = fold(form)
        var out: [String] = []
        // («Fue» is of two verbs.)
        for verb in irregulars where verb.base != "ser" && verb.base != "ir" {
            func add(_ prefix: String?) {
                if let prefix, prefix.isEmpty || verb.compounds && prefixes.contains(prefix) { out.append(spelled(prefix + verb.base)) }
            }
            // («Prodigó» and «vengó» are of no such verb, whose past has no accent.)
            let isRegular = form.hasSuffix("ó") || form.hasSuffix("é")
            for stem in isRegular ? [] : verb.pret {
                for ending in pretStrong {
                    // («Dijeron», but «tuvieron».)
                    add(stripSuffix(bare, stem + (stem.hasSuffix("j") && ending.hasPrefix("ie") ? String(ending.dropFirst()) : ending)))
                }
            }
            if let stem = verb.fut { for ending in futures { add(stripSuffix(form, stem + ending)) } }
            if let stem = verb.s1, !isRegular { for ending in s1End { add(stripSuffix(bare, stem + ending)) } }
            for other in verb.extra { add(stripSuffix(bare, other)) }
        }
        return out
    }

    /// What one of those begins with, for they have others in them: «ultrajó» is not of a «ultraer», nor «abriendo» of an «abreír», nor
    /// «escuchará» of an «escuchacer».
    private static let prefixes = words("""
        a abs ad ante ben circun com con contra de des descom desenv dev dis e en eng entre env equi ex im in indis inter intro mal man o ob pos pre
        predis presu pro re recom recon repro res retro rev s se sobre sof son sos su sub subs super sus tra tran trans tras v
        """)

    /// Of any other, by the ending.
    private static func regular(_ form: String) -> [String] {
        for ending in futures {
            if let verb = stripSuffix(form, ending), isWhole(verb) { return [spelled(verb)] }
        }
        if isWhole(form) { return [form] }
        var out: [String] = []
        for (ending, kind) in endings {
            guard let stem = stripSuffix(form, ending), isStem(stem) else { continue }
            // («Pid-ió» is of «ped-ir», and «mur-ió» of «mor-ir».)
            let er = [stem + "er", spelled(stem + "ir")], raised = lowered(stem).map { $0 + "ir" }
            switch kind {
            case .ar: out.append(stem + "ar")
            case .arBeforeE: out.append((beforeE.first { stem.hasSuffix($0.0) }.map { stem.dropLast($0.0.count) + $0.1 } ?? stem) + "ar")
            case .er: out += er
            case .onlyEr: out.append(er[0])
            case .onlyIr: out.append(er[1])
            case .ier: out += er + raised
            case .iar: out += er + raised + [stem + "iar"]
            case .yar: out += er + [stem + "yar"]
            case .soft: if stem.hasSuffix("ñ") || stem.hasSuffix("ll") { out += er + raised }
            case .cer: out += [stem + "cer", stem + "cir"]
            case .uir: if stem.hasSuffix("u") { out.append(stem + "ir") }
            }
        }
        return out
    }

    /// The verbs that an ending may be of: in -ar; the same where a c, g or z is written otherwise before an e; in -er or -ir, or in one of
    /// them; those that change their vowel, too; also in -iar; also in -yar; those in -ñir and -llir, which lose an i («ciñó», «bullendo»);
    /// in -cer or -cir; and in -uir.
    private enum Kind { case ar, arBeforeE, er, onlyEr, onlyIr, ier, iar, yar, soft, cer, uir }

    private static let endings: [(String, Kind)] = [
        (Kind.ar, """
            ó aba abas ábamos abais aban ando aron aste asteis ado ada ados adas ad ara aras áramos arais aran ase ases ásemos aseis asen \
            are ares áremos areis aren
            """),
        (.arBeforeE, "é"),
        (.er, """
            í ía ías íamos íais ían iste isteis íste ísteis ido ida idos idas ído ída ídos ídas \
            yeron yendo yera yeras yéramos yerais yeran yese yeses yésemos yeseis yesen yere yeres yéremos yereis yeren
            """),
        (.onlyEr, "ed"), (.onlyIr, "id íd"),
        (.ier, "ieron iendo iera ieras iéramos ierais ieran iese ieses iésemos ieseis iesen iere ieres iéremos iereis ieren"),
        (.iar, "ió"), (.yar, "yó"),
        (.soft, "ó eron endo era eras éramos erais eran ese eses ésemos eseis esen ere eres éremos ereis eren"),
        (.cer, "zco zca zcas zcamos zcáis zcan"),
        (.uir, "yo ya yas yamos yáis yan ye yes yen"),
    ].flatMap { kind, list in list.split(separator: " ").map { (String($0), kind) } }

    /// «Busqué» is of «buscar», «llegué» of «llegar», «averigüé» of «averiguar», «alcé» of «alzar».
    private static let beforeE = [("qu", "c"), ("gu", "g"), ("gü", "gu"), ("c", "z")]

    /// After an infinitive, or what a verb has for it: «tomar-á», «tendr-ía». Without the accents they end other words: «cabras».
    private static let futures = ["é", "ás", "á", "emos", "éis", "án", "ía", "ías", "íamos", "íais", "ían"]

    /// Enough for a verb, with no accent: «tom», «hu», «o», but not «m» («mar»), «cr» or «lámp».
    private static func isStem(_ stem: String) -> Bool {
        (stem.count > 1 || stem == "o") && stem.contains(where: "aeiou".contains) && !stem.contains(where: "áéíóú".contains)
    }

    private static func isWhole(_ word: String) -> Bool {
        ["dar", "ser", "ver", "ir"].contains(word) || ["ar", "er", "ir", "ír"].contains(where: word.hasSuffix) && isStem(String(word.dropLast(2)))
    }

    /// «Oír», «reír» and «embaír» have an accent, which «oiré» has not.
    private static func spelled(_ verb: String) -> String {
        ["air", "eir", "oir"].contains(where: verb.hasSuffix) ? verb.dropLast(2) + "ír" : verb
    }

    /// What a verb in -ir has before that, from the stem with i or u of some of its forms: «ped» from «pid», «mor» from «mur», «segu» from «sigu».
    private static func lowered(_ stem: String) -> [String] {
        let letters = Array(stem), isSilent = stem.hasSuffix("gu") || stem.hasSuffix("qu")
        guard let i = letters.dropLast(isSilent ? 1 : 0).lastIndex(where: "aeiou".contains), letters[i] == "i" || letters[i] == "u" else { return [] }
        return [String(letters[..<i]) + (letters[i] == "i" ? "e" : "o") + String(letters[(i + 1)...])]
    }

    /// A form without the pronouns after it: «diciendo» from «diciéndoles», «dar» from «dárselo», «tomad» from «tomadlo», «acordad» from
    /// «acordaos», and from old Bibles «respondió» from «respondióle» and «dijo» from «díjole».
    private static func withoutPronouns(_ form: String) -> [String] {
        var out: [String] = []
        func take(_ rest: String, _ pronoun: String, isSecond: Bool) {
            let bare = fold(rest)
            if isWhole(bare), rest == bare || isSecond || rest.hasSuffix("ír") { out.append(spelled(bare)) }
            if rest.hasSuffix("ándo") || rest.hasSuffix("éndo") || rest != bare && !strong(bare).isEmpty { out.append(bare) }
            if rest.hasSuffix("ó") || pronoun != "os" && ["ad", "ed", "id", "íd"].contains(where: rest.hasSuffix) { out.append(rest) }
            if pronoun == "os", ["a", "e", "í"].contains(where: rest.hasSuffix) { out.append(bare + "d") }
        }
        for pronoun in ["me", "te", "se", "nos", "os", "lo", "la", "le", "los", "las", "les"] {
            guard let rest = stripSuffix(form, pronoun) else { continue }
            take(rest, pronoun, isSecond: false)
            for first in ["me", "te", "se", "nos", "os"] { stripSuffix(rest, first).map { take($0, first, isSecond: true) } }
        }
        return out
    }

    /// Forms that go by none of these rules.
    private static let irregularForms: [String: String] = Dictionary("""
        dar da daba dabas dábamos dabais daban dad dado dada dados dadas dando dé dame danos dale dales dadme dadnos dadle dadles diésemos dieses diesen
        decir dice dices dicen decís dime dinos dile diles
        estar está estás están estáis estamos esté estés estén
        hacer hace haces hacen hacemos hacéis
        ir voy vas va vamos vais van iba ibas íbamos ibais iban vaya vayas vayamos vayáis vayan yendo id ido idos vete
        morir muere mueres mueren muera mueran
        poder puede puedes pueden puedo pueda puedas puedan pudiendo
        querer quiere quieres quieren quiero quiera quieras quieran
        saber sabe sabes saben sabemos sabéis
        ser sido siendo sería serías seríamos seríais serían
        soltar suelta sueltas sueltan suelto sueltos suelte sueltes suelten
        tener tiene tienes tienen
        vengar véngame véngate
        venir viene vienes vienen
        ver vemos veis viésemos vieses viesen
        volver vuelve vuelves vuelven vuelvo vuelva vuelvas vuelvan
        """.split(separator: "\n").flatMap { line in
            let words = line.split(separator: " ").map(String.init)
            return words.dropFirst().map { ($0, words[0]) }
        }, uniquingKeysWith: { first, _ in first })

    /// Nouns that only look like a form: hills, cattle, barley, a couple of rivers.
    private static let likeForms = words("""
        asiste avenida avenidas azada azadas calzada calzadas cebada cebadas celada celadas collado collados correos costado costados criada criadas
        criado criados desdicha desdichas dicha dichas ensenada ensenadas ganada ganadas ganado ganados granada granadas granado granados haz majada
        majadas manada manadas piara piaras ría rías río sal soldado soldados tejado tejados traje vacada vacadas vino
        """)

    /// And names.
    private static let names = words("""
        adida ajad ajará amarías arad asiría atad atara avén azara azaría azarías baldad batané bedad betía ebed hagaba hagán halad hered irías jaazías jezía lamed
        lucías manases matías meara meará molid moraste moré musí nabad nearías rodé roí sajé salé salomé saré sedad sedada seerá semería sobad talé taré uní
        """)

    /// And headings that only look like an infinitive.
    private static let likeInfinitives = words("""
        adar agar aher alar altar aner aser ater beer beter collar debir dinar dispar eber edar elijar emir ensenar entrevar equer ester eter exir fer fuer fuir gazer
        gerar geter hadar hagar impar inter invar jaar jaazer jazer jeser jezer lampar ludir malvar manir maquir mehir mejer menar millar mispar moer musir nabar ner
        postrer primer quir recomer rever safir saliar salmer salomar sefar sefer seir semer sisar solver sumer tarar tercer
        """)

    private static func words(_ list: String) -> Set<String> { Set(list.split(whereSeparator: \.isWhitespace).map(String.init)) }
}
