import Foundation

/// What a dictionary is asked for a word: the same for its entries and for its green dot.
///
/// Its topics are found by their index, which tells capitals apart. (So does `Topic = ? COLLATE
/// NOCASE` where several are joined by OR: SQLite makes one list of them, without the NOCASE. «fe»,
/// «ley», «luz» and «paz» found nothing in the dictionaries that write «Fe», which are most. And
/// LIKE knows no capitals but those of a–z: «Señor» is not «SEÑOR».) So every way in which a topic
/// may be written is asked for: «fe», «FE», «Fe».
struct DictionarySearch: Sendable {
    /// A part of the index: from this topic on, and up to that one, which is not in it.
    struct Range: Hashable, Sendable {
        let from: String
        let to: String
        /// Of the topics in it only these, where that is not all of them.
        var only: Only?

        enum Only: Hashable, Sendable {
            /// The word may go on there, but no further than with one of these.
            case endings(Endings)
            /// They begin with these words, whatever their capitals and accents: «monte de los olivos».
            case start(String)
            /// After the word comes no other one, but in parentheses or after a mark: «Tomar», «TOMAR (v.)», «salvar, salvación», «ir(1)».
            case alone
        }

        /// In the order of SQLite, which is that of the bytes.
        func contains(_ topic: String) -> Bool {
            guard !topic.utf8.lexicographicallyPrecedes(from.utf8), topic.utf8.lexicographicallyPrecedes(to.utf8) else { return false }
            switch only {
            case nil: return true
            case .endings(let endings): return endings.fit(Substring(topic.utf8.dropFirst(from.utf8.count)), after: from)
            case .start(let words): return QueryNormalizer.folded(topic).hasPrefix(words)
            case .alone: return topic.dropFirst(from.count).first { !$0.isWhitespace }.map { !$0.isLetter && $0 != "-" } ?? true
            }
        }

        /// Whether all of another part, one without `only`, is in this one, too.
        func covers(_ other: Range) -> Bool {
            guard only != .alone, other.only == nil, contains(other.from), !to.utf8.lexicographicallyPrecedes(other.to.utf8) else { return false }
            return !other.contains(other.from + "-") || contains(other.from + "-")
        }
    }

    /// The first step that finds an entry is the answer; only after a verb come those of the next, too.
    struct Step: Sendable {
        /// Topics that are this and nothing else, the likeliest first.
        var equal: [String] = []
        /// The word as a heading, and then its singular.
        var headings: [[String]] = []
        /// «ley (…)», «ley, …», «ley; …».
        var lemmas: [Range] = []
        /// Topics that begin with it («Ley de Moisés»).
        var begins: [Range] = []
        /// They are the verb that the word is a form of. (Only in Spanish: «vio» is of no "Verse", nor «cayó» of a Mr. Caer.)
        var isVerb = false
    }

    /// All that some steps ask for.
    struct Asked: Sendable {
        let topics: [String]
        let ranges: [Range]

        init(_ steps: [Step]) {
            // («Vida» with its endings has «Vida.» and «vida, …» in it.)
            var ranges: [Range] = []
            for range in steps.reversed().flatMap({ $0.begins + $0.lemmas })
            where !ranges.contains(where: { $0 == range || $0.covers(range) }) { ranges.append(range) }
            self.ranges = ranges
            topics = steps.flatMap { $0.equal + $0.headings.flatMap { $0 } }.filter { topic in !ranges.contains { $0.contains(topic) } }
        }
    }

    /// The search for the word that the interlinear has for one of another Bible, with the articles of its meaning. It is
    /// Spanish: a dictionary in another language has none for it.
    struct There: Sendable {
        let word: InterlinearWord
        let search: DictionarySearch
        let concepts: [StrongBridge.Candidate]
    }

    /// What is looked for, without the marks around it.
    let word: String?
    /// The word that it is a form of, where another one is written like it: «venir», for a «vino» that is no wine.
    let lemma: String?
    /// What tells this search from another one.
    let key: [String]
    let steps: [Step]
    /// All that is asked for, for the dot, which only wants to know if there is anything. And that is asked in Spanish only.
    let every: Asked, everyVerb: Asked

    /// `isEnglish`: the word is of an English Bible. `isTyped`: it is from the search field, in either language, and perhaps
    /// without its accents. `numbers`: those that it has in its verse.
    init(_ word: String, isEnglish: Bool = false, isTyped: Bool = false, numbers: [String] = []) {
        let own = Studied(word, isEnglish: isEnglish, isTyped: isTyped)
        self.word = own?.text
        lemma = isEnglish || isTyped ? nil : own.flatMap { Self.lemma(of: $0.text, numbers: numbers) }
        let studied = lemma.flatMap { Studied($0, isEnglish: false, isTyped: false, isLemma: true) } ?? own
        key = [own?.text ?? "", lemma ?? "", isEnglish ? "en" : "", isTyped ? "?" : ""]
        steps = studied?.steps ?? []
        every = Asked(steps.filter { !$0.isVerb })
        everyVerb = Asked(steps.filter(\.isVerb))
    }

    /// What there is for the word. `equal` finds the entries with one of these topics, and `range` those of a part
    /// of the index, a few of them. Written once, for the dictionaries and for the tests of all of them.
    func results<Entry>(
        topic: (Entry) -> String, isInSpanish: () throws -> Bool, equal: ([String]) throws -> [Entry], range: (Range, Int) throws -> [Entry]
    ) rethrows -> [Entry] {
        /// In the order in which they were asked for.
        func find(_ topics: [String]) throws -> [Entry] {
            guard !topics.isEmpty else { return [] }
            return try equal(topics).map { ($0, topics.firstIndex(of: topic($0)) ?? topics.count) }.sorted { $0.1 < $1.1 }.map(\.0)
        }
        func gather(_ ranges: [Range], _ limit: Int) throws -> [Entry] {
            var seen = Set<String>(), out: [Entry] = []
            for part in ranges {
                for entry in try range(part, limit) where seen.insert(topic(entry).lowercased()).inserted {
                    out.append(entry)
                    if out.count >= limit { return out }
                }
            }
            return out
        }
        var out: [Entry] = [], seen = Set<String>()
        for (i, step) in steps.enumerated() {
            var found = try find(step.equal)
            // Of those that only begin with it the shorter ones first.
            if found.isEmpty {
                found = try step.headings.flatMap(find) + gather(step.lemmas, 20) + gather(step.begins, 12).sorted { topic($0).count < topic($1).count }
            }
            guard !found.isEmpty, try !step.isVerb || isInSpanish() else { continue }
            out += found.filter { seen.insert(topic($0).lowercased()).inserted }
            // («Pecar», and then «Pecado», for «pecaron».)
            if !step.isVerb || i == 0 { break }
        }
        return out
    }

    /// Whether a topic is the word itself, or its singular, and does not only begin with it.
    func isItself(_ topic: String) -> Bool {
        guard let first = steps.first else { return false }
        return first.equal.contains(topic) || first.headings.contains { $0.contains(topic) } || first.lemmas.contains { $0.contains(topic) }
    }

    /// What it found, with the articles of the word's meaning: before what only begins like the word («Creador», for «creó»), but
    /// after the verb that it is a form of («Ver» and then «Vista», for «vio»).
    func results<Entry>(_ own: [Entry], with concepts: [Entry], topic: (Entry) -> String) -> [Entry] {
        let verbs = own.filter { entry in steps.contains { $0.isVerb && $0.lemmas.contains { $0.contains(topic(entry)) } } }
        var seen = Set<String>()
        return (verbs + concepts + own).filter { seen.insert(topic($0).lowercased()).inserted }
    }

    // MARK: - What a word may be

    /// The word, with the other words that it may stand for, all in small letters.
    private struct Studied {
        /// Without the marks around it.
        let text: String
        /// («para» is only looked for as the whole word that it is.)
        let isSmall: Bool
        /// It is not what stands there, but what that is a form of: only its own article counts, none that begins with it («Dar a luz», for «dan»).
        private let isLemma: Bool
        /// It has a capital, or may have one: they are typed without.
        let isName: Bool
        /// With one or without, it may be somebody: «Quedar», but not «quedar».
        private let mayBeSomebody: Bool
        /// Itself, and without its accents. Its singular, or its plural.
        let own: [String], singulars: [String], plurals: [String]
        /// With an accent that it does not have: «corazon». And that it hardly lacks: a verb is asked for first («practica», «perdidas»).
        let guesses: [String], lateGuesses: [String]
        /// What it may be a form of: «tomar» for «tomó», «decir» for «dijo».
        let verbs: [String]
        /// What is left of a verb: «enseñar» for «enseñaba», «perdón» for «perdonado».
        let stems: [String]
        /// Of these a topic may be only the beginning, with these endings.
        let longer: [(start: String, endings: Endings)]

        init?(_ word: String, isEnglish: Bool, isTyped: Bool, isLemma: Bool = false) {
            guard let text = QueryNormalizer.dictionaryVariants(word, accents: false).first?.precomposedStringWithCanonicalMapping else { return nil }
            let small = text.lowercased(), letters = Array(small)
            // (Nobody types those that are small in Spanish only.)
            let isSmallWord = { (s: String) in SmallWords.contains(QueryNormalizer.folded(s), isEnglish: isEnglish || isTyped) }
            // The ñ is no accent: «año» is not «ano», nor «peña» «pena».
            func bare(_ s: String) -> String {
                String(s.enumerated().map { i, c in c != "ñ" && !(c == "n" && i < letters.count && letters[i] == "ñ") ? QueryNormalizer.folded(String(c)).first ?? c : "ñ" })
            }
            self.text = text
            self.isLemma = isLemma
            isSmall = isSmallWord(small)
            let isCapital = text.first?.isUppercase == true
            isName = isCapital || isTyped && letters.count > 2
            mayBeSomebody = isCapital && !isSmall || isTyped
            let isVerb = DictionarySearch.isVerb(text)
            let isFuture = isVerb && (small.hasSuffix("rá") || small.hasSuffix("ré"))
            own = isVerb || bare(small) == small ? [small] : [small, bare(small)]
            var singulars: [String] = []
            for s in isSmall && letters.count < 5 ? [] : DictionarySearch.singulars(of: small) where isSmall || !isSmallWord(s) {
                singulars.append(s)
                if bare(s) != s { singulars.append(bare(s)) }
            }
            self.singulars = singulars
            // («Idolos», for «ídolo»; but «Judas» is none of «Judá», nor «sabias» of «sabía», nor «Animales» of «anímale».)
            let isMarkedEarly = !small.suffix(2).contains(where: "áéíóú".contains) && !small.hasSuffix("le")
            plurals = isSmall || isVerb || letters.count < 4 || !singulars.isEmpty ? []
                : (isMarkedEarly ? own : [small]).flatMap(DictionarySearch.plurals)
            // (A Bible has the accents of its words, but for those of some names: «rama» is not «Ramá», nor «tenido» «teñido».)
            // English has none: «angel», «vision», «dragon».
            let mayLackThem = isTyped || isCapital || letters.count > 4 && (isEnglish ? ["el", "els", "on", "ons"] : ["cion", "sion"]).contains(where: small.hasSuffix)
            let marked = isSmall ? [] : ([small] + singulars).flatMap { DictionarySearch.accented($0, withTilde: isTyped) }
            guesses = mayLackThem ? marked : []
            // Some old Bibles have few, and a dictionary may have one too many («Sacrifícios»): a long word with another accent is no
            // other one, but «llamarón» for «llamaron» and «trabajó» for «trabajo».
            lateGuesses = mayLackThem || isEnglish || letters.count < 8 || small.hasSuffix("ron") ? [] : marked.filter { !"áéíóú".contains($0.last ?? "a") }
            // (Where a noun or a name is written like the form, the numbers have told it from that.)
            let isTold = [DictionarySearch.forms, DictionarySearch.formsLikeNames, DictionarySearch.usualForms].contains { $0[small] != nil }
            verbs = isSmall || isEnglish || isLemma || isTold || DictionarySearch.nouns.contains(small) ? []
                // («Salio» is typed for «salió».)
                : ([text] + (isTyped ? guesses.filter { "áéíóú".contains($0.last ?? " ") } : [])).flatMap(SpanishConjugation.infinitives)
            var stems = isSmall ? [] : DictionarySearch.names[small] ?? singulars.compactMap { DictionarySearch.names[$0] }.first ?? []
            // («Acabado» is no «Acab», but «Acabar».)
            var others: [String] = []
            for s in isSmall ? [] : ([small] + singulars).flatMap({ QueryNormalizer.dictionaryVariants($0, accents: false) }) {
                let s = s.lowercased()
                // (What is no plural is no other word without its s: «harás» is not «Harán».)
                if singulars.isEmpty, small.last == "s", s.count == small.count - 1 { continue }
                if isFuture, bare(s) == bare(small) { continue }
                // With the accent of the word, too, and with that of «perdón».
                let its = String(s.enumerated().map { i, c in i < letters.count && QueryNormalizer.folded(String(letters[i])) == String(c) ? letters[i] : c })
                let isStem = !([bare(small)] + singulars).contains(bare(s))
                // None of three letters, which are other words: «mar» for «marido», «ley» for «leyendo».
                for stem in [its, bare(s)] + (isStem ? [DictionarySearch.lastAccented(bare(s))] : []) where stem.count >= 4 && !"áéíóú".contains(stem.last ?? "á")
                    && !(own + singulars + stems + others).contains(stem) && !isSmallWord(stem) {
                    if Endings.isAnotherWord(bare(stem)) { others.append(stem) } else { stems.append(stem) }
                }
            }
            self.stems = stems
            var longer: [(start: String, endings: Endings)] = []
            let mayBeName = isName
            func goOn(_ start: String, _ endings: Endings) {
                guard start.count >= 4 || start == "pec" else { return }
                // (Of «Tebas» there is no «Tebaj».)
                let endings = !mayBeName ? endings : endings.union(singulars.contains(start) ? .name : [.name, .hebrew])
                if let i = longer.firstIndex(where: { $0.start == start }) { longer[i].endings.formUnion(endings) } else { longer.append((start, endings)) }
            }
            if !isEnglish, !isSmall, !Endings.falseStarts.contains(bare(small)) {
                for s in (isVerb ? [] : own) + singulars { goOn(s, s.last.map("aeiáéí".contains) == true ? .vowel : .consonant) }
                for s in stems + others where s == bare(s) && bare(small).hasPrefix(s) {
                    let rest = bare(small).dropFirst(s.count)
                    if rest.first == "a" { goOn(s, [.ar, .noun]) }
                    if rest.first == "i" { goOn(s, .er) }
                    if rest.first == "e", !rest.hasPrefix("endo") { goOn(s, [.ar, .er]) }
                }
                // «Pecan», «pecaron», «pecado», but not «pecho».
                if small.hasPrefix("peca") { goOn("pec", .ar) }
                // «Clamó», «clamé» and «clamad» are of «clamar», «cumplió», «cumplí» and «cumplid» of «cumplir», but «cambió» is of «cambiar».
                let ofVerbs: [(String, Endings)] = [("ó", [.ar, .noun]), ("é", [.ar, .noun]), ("ió", .er), ("í", .er)]
                let others: [(String, Endings)] = [
                    ("ad", [.ar, .noun]), ("aos", [.ar, .noun]), ("ed", .er), ("id", .er), ("íos", .er),
                    ("ar", [.ar, .noun]), ("arse", [.ar, .noun]), ("er", .er), ("erse", .er), ("ir", .er), ("irse", .er),
                ]
                for (end, after) in (isVerb || isCapital ? ofVerbs : []) + (isVerb ? [] : others) where small.hasSuffix(end) {
                    goOn(bare(String(small.dropLast(end.count))), after)
                }
            }
            // (It has no accents, and few words in o or a: «judá» is not the beginning of «Judas», nor «pasto» of «Pastor».)
            if isEnglish || isTyped && small == bare(small) && !["a", "o", "as", "os"].contains(where: small.hasSuffix), !isSmall { for s in own + singulars where !Endings.falseStartsInEnglish.contains(s) { goOn(s, .english) } }
            self.longer = longer
        }

        var steps: [Step] {
            let es = Locale(identifier: "es")
            func isNobody(_ word: String) -> Bool { DictionarySearch.namesToo.contains(word) && !(mayBeSomebody && (own + guesses).contains(word)) }
            func plain(_ words: [String]) -> [String] {
                words.flatMap { word in
                    // (One has «SACAR (n.)» and «SACAR (v.)».)
                    isNobody(word) ? DictionarySearch.spellings(word) + ["v", "s", "adj"].map { "\(word.uppercased(with: es)) (\($0).)" }
                        : [word, word.uppercased(with: es)]
                }
            }
            // «No», «Mas» and «El» are names, and «Él» is one of God's.
            let isPlain = isSmall && text.count < 4
            func spelled(_ words: [String]) -> [String] {
                isPlain ? plain(words) : words.flatMap { DictionarySearch.spellings($0, ofSomebody: !isNobody($0)) }
            }
            // («Bet-el», but «ir» is not «Ir-semes», nor «Tales» "Tale-bearer".)
            func whole(_ words: [String]) -> [Range] {
                words.flatMap { word in
                    spelled([word]).flatMap { s in
                        isName && (word == text || own.contains(word)) ? [Range(from: s, to: s + "<")]
                            : [Range(from: s, to: s + "-")] + (s.count > 2 ? [Range(from: s + ".", to: s + "<")] : [])
                    }
                }
            }
            let written = isSmall || text == own[0] ? [] : [text]
            var steps = [Step(
                equal: written + plain(own + singulars),
                headings: isPlain ? [] : ((isSmall ? [own[0]] : [text] + own.dropFirst()) + singulars).map { DictionarySearch.headings(spelled([$0])) },
                lemmas: (spelled(singulars + own) + written).flatMap { s in [(" (", " )"), ("(", ")"), (",", "-"), ("/", "0"), (";", "<")].map { Range(from: s + $0.0, to: s + $0.1) } },
                begins: isSmall || isLemma ? [] : whole(written + own + singulars + plurals),
                isVerb: isLemma
            )]
            if let space = small.firstIndex(of: " ") {
                let first = String(small[..<space]), start = QueryNormalizer.folded(small)
                let firsts = [first, QueryNormalizer.folded(first)] + DictionarySearch.accented(first)
                steps.append(Step(begins: firsts.flatMap { DictionarySearch.spellings($0) }.map { Range(from: $0 + " ", to: $0 + "!", only: .start(start)) }))
                return steps
            }
            func guessed(_ words: [String]) -> [Step] {
                words.isEmpty ? [] : [Step(equal: plain(words), begins: spelled(words).map { Range(from: $0, to: $0 + "<") })]
            }
            steps += guessed(guesses)
            if !verbs.isEmpty {
                steps.append(Step(lemmas: verbs.flatMap { spelled([$0, $0 + "se"]) }.map { Range(from: $0, to: $0 + "<", only: .alone) }, isVerb: true))
            }
            if !stems.isEmpty { steps.append(Step(equal: plain(stems), begins: whole(stems))) }
            if !longer.isEmpty {
                steps.append(Step(begins: longer.flatMap { start, endings in spelled([start]).map { Range(from: $0, to: $0 + "\u{10FFFF}", only: .endings(endings)) } }))
            }
            let nouns = isSmall ? [] : DictionarySearch.nounsOfVerbs.filter { small.hasPrefix($0.0) }.map(\.1)
            if !nouns.isEmpty { steps.append(Step(equal: plain(nouns), begins: whole(nouns))) }
            return steps + guessed(lateGuesses)
        }

        private var small: String { text.lowercased() }
    }

    /// «Oró», «amó» and «reinó» are not «oro», «amo» and «reino», though the longer ones may come from them. «Hará» does not
    /// from «Hara». (One with a capital may be a name, or begin a sentence. Few names end in ó.)
    static func isVerb(_ word: String) -> Bool {
        let small = word.lowercased()
        guard !nouns.contains(small) else { return false }
        return word.first?.isUppercase == true ? small.hasSuffix("ó") || verbs.contains(small)
            : ["rá", "é", "í", "ó"].contains(where: small.hasSuffix) || small == "está"
    }

    /// Nouns that end like a verb: «amó» is not «amo», but «fé», as old Bibles have it, is «fe». And names, as they are typed.
    private static let nouns: Set = [
        "é", "ó", "fé", "pié", "café", "rabí", "carmesí", "rubí", "jabalí",
        "yahvé", "josé", "josué", "noé", "coré", "jefté", "jesé", "bernabé", "betsabé", "siloé", "salomé", "bartolomé",
        "mambré", "taré", "leví", "elí", "sinaí", "isaí", "neftalí", "noemí", "getsemaní", "jericó", "siló", "ahió", "ajió", "aserá", "bosrá",
        "abdenagó", "abednegó", "acó", "adó", "calnó", "cedró", "dodó", "guiló", "guimzó", "iddó", "idó", "jetró", "lebó", "meguidó", "miló", "milló", "nebó",
        "necó", "nevó", "onó", "sefó", "socó", "yetró",
    ]

    /// Without their accent they are another heading, and they begin sentences.
    private static let verbs: Set = [
        "será", "seré", "hará", "haré", "dará", "daré", "irá", "iré", "diré", "miré", "alcé", "callé", "corté", "entré", "levanté", "pasé", "pequé", "saqué",
    ]

    /// With a capital they are somebody, or a place: «Quedar» a tribe, «Sacar» the father of one of David's men, «Tiro» a town. The word
    /// itself is only looked for in small letters.
    static let namesToo: Set = [
        "ahí", "asa", "asir", "barcos", "cesar", "eran", "ir", "marcos", "para", "peor", "quedar", "regio", "sacar", "sala", "seres", "silo", "tarea", "timón", "tiro",
    ]

    /// The same by another name.
    private static let names = [
        "jesús": ["jesucristo"], "josé": ["joseph"], "manasés": ["manasseh"], "carmel": ["carmelo"], "gentes": ["gentiles", "gentil"], "temo": ["temor"], "granado": ["granada"],
        // So some of them write it.
        "cabrahigos": ["cabrahígos", "cabrahígo"], "ebrio": ["ébrio"], "envidia": ["envidía"], "huida": ["huída"], "metrópoli": ["metrópolis"],
        // Peoples.
        "árabe": ["arabia"], "asirio": ["asiria"], "babilonio": ["babilonia"], "caldeo": ["caldea"], "cretense": ["creta"], "egipcio": ["egipto"], "egipcia": ["egipto"],
        "etíope": ["etiopía"], "filisteo": ["filistea"], "galileo": ["galilea"], "griego": ["grecia"], "persa": ["persia"], "romano": ["roma"], "samaritano": ["samaria"],
        "samaritana": ["samaria"], "sirio": ["siria"],
    ]

    /// Verbs, by what their forms begin with, whose noun has another stem or ending.
    private static let nounsOfVerbs = [
        ("azota", "azote"), ("azotó", "azote"), ("bendij", "bendición"), ("circuncid", "circuncisión"), ("crucific", "crucifixión"), ("maldij", "maldición"), ("redimi", "redención"),
        ("rescat", "rescate"), ("resucit", "resurrección"),
    ]

    // MARK: - Words that are two

    /// What a word is a form of, where a dictionary has another one that is written like it: «vino» is wine, but «vino», with the number
    /// of «venir», came; and «dan» is no Dan.
    static func lemma(of word: String, numbers: [String]) -> String? {
        let small = word.lowercased()
        func has(_ form: Form) -> Bool { numbers.first.map(form.numbers.contains) ?? false }
        if let form = usualForms[small] { return has(form) ? nil : form.of }
        if let form = formsLikeNames[small] { return word == small || has(form) ? form.of : nil }
        return forms[small].flatMap { has($0) ? $0.of : nil }
    }

    private struct Form {
        let of: String, numbers: Set<String>

        /// From lines with the word, what it is a form of, and numbers.
        static func table(_ lines: String) -> [String: Form] {
            Dictionary(uniqueKeysWithValues: lines.split(separator: "\n").map { line in
                let words = line.split(separator: " ").map(String.init)
                return (words[0], Form(of: words[1], numbers: Set(words.dropFirst(2))))
            })
        }
    }

    /// Forms of verbs where they have one of these numbers, as they do in 56 Bibles. Else they are the noun: wine, salt, a call.
    private static let forms = Form.table("""
        ama amar H157 H160 H2530 H2654 H2655 H3039 H7355 H7521 G25 G26 G27 G1971 G3739 G5228 G5368
        amo amar H157 H160 H2530 H2654 H2655 H3039 H7355 H7521 G25 G26 G27 G1971 G3739 G5228 G5368
        ara arar H2790 G722
        calle callar H2013 H2790 G4601 G5392
        corte cortar H2404 H3772 H7112 G1581 G2751
        escriba escribir H3789 G1125 G1989
        ganado ganar H7408 G2770 G4333
        libra librar H2502 H3318 H3467 H4422 H5337 H5338 H5352 H6030 H6403 H6561 G4506 G4982
        llama llamar H559 H6950 H7121 H8034 G1849 G1951 G2036 G2509 G2564 G2821 G2925 G3004 G3686 G4341 G5455
        mata matar H2026 H2076 H2490 H2763 H4191 H5221 H6991 H7523 H7819 G615 G2380 G5407
        meta meter G906
        oro orar H6419 G4336
        osa osar G5111
        prenda prender H3318 H3920 H3947
        reina reinar H4427 G936
        sal salir H3318 H4161 H6923 G1607 G1831 G3327
        sed ser H1961 H2388 H2449 H3467 H7919 G1096 G2071 G2323 G3515 G3525 G3664 G3956 G4137 G4982 G4993 G5426
        tema temer H1481 H2112 H2865 H3372 H3373 H6342 G5399 G5401
        tocado tocar H5060 H5159 H8628 G680 G4012
        traje traer H935 H1980 H7725 G5342
        vela velar H5341 H5782 H6633 H8245 G69 G1127 G4328
        vino venir H305 H645 H857 H858 H935 H1870 H1961 H1980 H2009 H3212 H3318 H3381 H3847 H4291 H4427 H5046 H5060 H5066 H5265 H5307 H5308 H5927 \
        H5975 H6743 H6963 H7126 H7136 H7200 H7323 H7760 G305 G393 G528 G565 G1096 G1492 G1537 G2064 G2186 G2631 G2718 G3854 G4098 G4198 G4334 G4370 \
        G5221 G5348 G5607
        """)

    /// These are another word only with a capital, a name or a country. In small letters they never are, whatever their number.
    private static let formsLikeNames = Form.table("""
        acaba acabar
        amad amar H157 G25
        aman amar H157 H7521 G25 G5368
        amasa amasar
        amen amar H157 G25
        arad arar H5214 H5215
        dan dar H2232 H2502 H3205 H3289 H5414 H7121 H7321 H8248 G591 G1325 G1548 G1718 G2592 G3140 G4377
        dura duro H7186 G4642
        gozan gozar
        hara hacer H6213 G4160
        harán hacer H1949 H1961 H2790 H2803 H3381 H3739 H5087 H5647 H5927 H6213 H7760 H8085 H8295 G1096 G1107 G1325 G2289 G4160
        ido ir H935 H1980 G565
        lea leer H7121 H7123 G314
        mana manar
        matan matar H2026 G615
        media medio H2677
        medía medir
        misma mismo
        more morar H1481 H3427 H7931 G1774 G2730
        moría morir
        oren orar H6419 G4336
        partía partir
        quedes quedar
        sera ser H1961 G1096 G2071 G2564 G4982
        teman temer H1481 H2865 H3372 H3373 H6342 G5399 G5401
        temas temer H2865 H3372 G5399
        tomas tomar H3947 G142
        toquen tocar H5060 G680
        """)

    /// And these are that form nearly always. With one of these numbers they are not: a threshing floor, a beech, a town, a raisin.
    private static let usualForms = Form.table("""
        era ser H147 H1637 G257
        haya haber H1265 H8391
        mira mirar G3450 G3460
        pagaré pagar
        pasa pasar H6778
        recibí recibir
        """)

    // MARK: - One and several

    /// What `word` is the plural of, if it is one: «ojos», «reyes», «luces», «naciones», «ángeles», «jóvenes».
    static func singulars(of word: String) -> [String] {
        let small = word.lowercased()
        var out: [String] = []
        func add(_ s: String) { if s.count >= 3, !out.contains(s) { out.append(s) } }
        // («Jesús» is none, nor is «país», nor «iris».)
        guard small.last == "s", let before = small.dropLast().last, !"áéíóúiüs".contains(before) else { return [] }
        if small.hasSuffix("ces") { add(small.dropLast(3) + "z") }
        let stem = String(small.dropLast(2))
        if small.hasSuffix("es"), let last = stem.last, "nrldjysx".contains(last), let vowel = stem.dropLast().last, "aeiouáéíóú".contains(vowel) {
            // («Nación» loses its accent in the plural, and «joven» gets one.)
            add(lastAccented(stem))
            add(stem)
            add(StrongBridge.stripAccents(stem))
        }
        add(String(small.dropLast()))
        return out
    }

    /// And its plural, where it does not begin with the word: «Naciones, tabla de las», «Jueces», «Vírgenes». Else a letter more.
    static func plurals(of word: String) -> [String] {
        let small = word.lowercased()
        guard let last = small.last else { return [] }
        if "aeouáéó".contains(last) { return namesLikePlurals.contains(small + "s") ? [] : [small + "s"] }
        if last == "z" { return [small.dropLast() + "ces"] }
        guard "nrldjy".contains(last) else { return [] }
        let bare = StrongBridge.stripAccents(small)
        if small == bare, small.hasSuffix("en"), let i = small.dropLast(2).lastIndex(where: { accents[$0] != nil }), let accented = accents[small[i]] {
            return [small[..<i] + String(accented) + small[small.index(after: i)...] + "es"]
        }
        return ["áéíóú".contains(small.dropLast().last ?? " ") ? bare + "es" : small + "es"]
    }

    /// Of nothing they are more than one: «Irías» of «iría».
    private static let namesLikePlurals: Set = ["amarías", "cedes", "citas", "faros", "heles", "irías", "paros"]

    /// With the accent that a word that ends in n or s has if it is said like «nación».
    private static func lastAccented(_ word: String) -> String {
        guard let last = word.last, "ns".contains(last), let vowel = word.dropLast().last, let accented = accents[vowel], StrongBridge.stripAccents(word) == word else { return word }
        return word.dropLast(2) + String(accented) + String(last)
    }

    /// With each of the accents that a word without any may lack, and with ñ for n.
    static func accented(_ word: String, withTilde: Bool = true) -> [String] {
        let letters = Array(word)
        guard !letters.contains(where: { accents.values.contains($0) }) else { return [] }
        func with(_ i: Int, _ c: Character) -> String { String(letters[..<i]) + String(c) + String(letters[(i + 1)...]) }
        let marked = letters.indices.compactMap { i in accents[letters[i]].map { with(i, $0) } }
        // («Compania» lacks both.)
        return marked + letters.indices.dropFirst().filter { withTilde && letters[$0] == "n" }.flatMap { i in [with(i, "ñ")] + accented(with(i, "ñ"), withTilde: false) }
    }

    private static let accents: [Character: Character] = ["a": "á", "e": "é", "i": "í", "o": "ó", "u": "ú"]

    // MARK: - What may follow

    /// What may follow the beginning of a word in a topic about the same: «Habla-r», «Salva-ción», «Enseñ-anza».
    /// (With whatever follows, «todo» opened «Todopoderoso», «aquí» «Aquila» and «cada» «Cadáver».)
    struct Endings: OptionSet, Hashable, Sendable {
        let rawValue: UInt8
        /// After a whole word: one that ends in a, e or i, and another one.
        static let vowel = Endings(rawValue: 1), consonant = Endings(rawValue: 2)
        /// After what is left of a verb: of one in -ar, of one in -er or -ir, and of a form that is surely one of a verb in -ar.
        static let ar = Endings(rawValue: 4), er = Endings(rawValue: 8), noun = Endings(rawValue: 16)
        /// After a name: «Moab-ita», «Bet-el», and as it is written in English, «Jehovah», or nearer to the Hebrew, «Zeraj». After an English word.
        static let name = Endings(rawValue: 32), hebrew = Endings(rawValue: 128), english = Endings(rawValue: 64)

        private static let all: [String: Endings] = {
            var all: [String: Endings] = [:]
            func add(_ after: Endings, _ endings: String) {
                for ending in endings.split(separator: " ") { all[String(ending), default: []].formUnion(after) }
            }
            add(.vowel, "r rse cion ciones miento mientos nza nzas za ncia ncias dor dora dores dura duras da do l")
            add(.consonant, "ar acion anza za oso dad idad eza se")
            add(.ar, "ar arse acion aciones amiento amientos anza anzas ancia ancias ador adora adores adura aduras ada ado ura ad edad idad eza")
            add(.er, "er erse ir irse icion iciones imiento imientos encia encias edor edores idor idores idura iduras ida ido ura ion")
            add(.noun, "o os a as io ios ia or oso ion")
            add(.name, "h ita itas ite ites")
            add(.hebrew, "j")
            add(.english, "s r rs er ers ing ings ness ment ments ation ations ance ances ion ship hood ity ian ians ledge")
            return all
        }()

        /// Topics that only begin like another word, as «altar» like «alta», and words that others only begin like.
        private static let falseFriends = words("""
            acaba acerca acuerdo alce altar alzo amanita amarar amasa anim aquil arab armada asiria autoridad azoto bajo banqueter barrera barrio
            beser bocado bocal border calle carea caso cayo cedar cerro collado collar conformer contio conversion core corridor corte corto costa dario
            debir dejo division duro echo eliada ensena entero estatura estrella estrellas finado finamiento fuerza fundo galal ganado gerar gibar
            granada granado guardia hagar hallel harada hazar heredia hermanado hermanamiento hermanar instanter jeser jesuita josaba joyada
            juntor juro lamia lanza lecher levadura levante libra libro libros lidia limiter lisias llama lucio macal malar malva mano maquir marcio marcion marcos
            masada masal mato media mediacion mediador mention merar mical micado milla millo mispar mizpar monto moral mostro muchar mudo muria objeto
            palal papada papado papal paria parias pario paro parpar partia parto partos peca pecio pecoso pelo pension peque presenter presteza presto
            principios probo procurador pulga quedo quemos queros quision quisi quito racal rasgo reca reina reinas requem sabado saco sajar salado salio
            salve saque semer senaa sentia sentio sereda server sobrio solar soldadura soldar sumo suplicio tallo telasar temeridad templo terror tiro toco tomo
            topo torno tracia trillion trono tronos turba turbia turbion velo verdad vester vivar
            battlement caster compassion homer passion shamer
            """)
        static let falseStarts = words("""
            acab acerca barrabas cana canas parte partes pecahia pecahias pecaia pecaias pecajia pecajias rode sera venga vengais vengan vengas verdad
            """)
        static let falseStartsInEnglish = words("both came come east even found full hast home juda like live must place sent should some well")

        /// What is left of a verb may be one of these, too: «Libro» for «libró», «Acab» for «acabado».
        static func isAnotherWord(_ stem: String) -> Bool { falseFriends.contains(stem) || falseStarts.contains(stem) }

        private static func words(_ list: String) -> Set<String> { Set(list.split(whereSeparator: \.isWhitespace).map(String.init)) }

        /// Whether a topic that begins with `start` and goes on with `rest` is about the same.
        func fit(_ rest: Substring, after start: String) -> Bool {
            let ending = rest.prefix(while: \.isLetter)
            // (What is left of a verb is no word: «sent» for «sentó», «Acab» for «acabó».)
            guard !ending.isEmpty else { return !isDisjoint(with: [.vowel, .consonant, .english]) && rest.first != "-" }
            guard ending.utf8.count < 12, let after = Self.all[QueryNormalizer.folded(String(ending))] else { return false }
            let whole = start + ending, small = whole.lowercased()
            return !isDisjoint(with: after) && !Self.falseFriends.contains(QueryNormalizer.folded(whole))
                && (!DictionarySearch.namesToo.contains(small) || DictionarySearch.spellings(small).contains(whole) && !rest.dropFirst(ending.count).hasPrefix(" (n"))
        }
    }

    // MARK: - How a topic is written

    /// In small letters, in capitals and as a heading. (Of `namesToo` that is somebody, and only a verb is itself in capitals.)
    static func spellings(_ text: String, ofSomebody: Bool = false) -> [String] {
        let es = Locale(identifier: "es"), small = text.lowercased(with: es)
        if namesToo.contains(text), !ofSomebody { return ["ar", "ir"].contains(where: text.hasSuffix) ? [text, text.uppercased(with: es)] : [text] }
        var out: [String] = []
        for s in [text, small, text.uppercased(with: es), small.prefix(1).uppercased(with: es) + small.dropFirst(), small.capitalized(with: es)]
        where !out.contains(s) { out.append(s) }
        return out
    }

    /// A word as the whole topic, with what some dictionaries write after all of theirs: a tab, a full stop. (And one before some.)
    static func headings(_ spellings: [String]) -> [String] {
        spellings.flatMap { form in ["", "\t", " ", ".", ":", ";", ","].map { form + $0 } + ["\u{A0}" + form] }
    }

    /// A topic without that.
    static func name(of topic: String) -> String {
        topic.trimmingCharacters(in: marks)
    }

    private static let marks = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".:;,"))
}
