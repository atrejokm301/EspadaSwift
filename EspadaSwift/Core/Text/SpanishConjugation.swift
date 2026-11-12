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
                for x in irr.extra {
                    push(prefix + x)
                }
            }
        }
        return out
    }
}
