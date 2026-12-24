import Foundation

/// A word of the verse that has no Strong number of its own, for Léxico: which word of the original
/// opens for it, and the line that says why.
///
/// One word in five of a Reina-Valera, nearly all in the Old Testament: Strong numbered no Hebrew
/// prefix, and Spanish needs words that Hebrew does without («la» of «la tarde», עֶרֶב).
struct WordLink: Codable, Equatable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// «en» is the בְּ of בְּרֵאשִׁית. The entry is the prefix's own.
        case prefix
        /// The original does not have it. The entry is that of `host`.
        case added
        /// It says with `host` one word of the original, whose entry it is: «han deshonrado»; «de»
        /// with a genitive.
        case inside
        /// The same, where that is an article and its noun, or a verb said twice: «de Dios», τοῦ Θεοῦ.
        case together
        /// Nothing installed says what it is. The entry is that of `host`.
        case unnumbered
        /// Its Bible has no numbers, and as a whole gives the word this one (`WordNumbers`).
        case deduced
        /// The number tapped beside it is printed for this one (`StrongSlips`).
        case misprinted
    }

    enum Language: String, Codable, Sendable {
        case hebrew, greek
        var name: String { self == .greek ? "griego" : "hebreo" }
    }

    var kind: Kind
    var language: Language
    /// As it was tapped.
    var word: String
    /// The word of the verse that it goes with, or is written on to; nil where none is for sure.
    var host: String?
    /// All that the verse says for the entry's Hebrew, with `word`: «la tarde», «no puede ser apagado».
    /// (Only `host`, where words between them are of other entries.)
    var phrase: String?
    /// Of a number that was deduced: the Bible it was deduced from, and in about how many places of it
    /// the word stands for that number.
    var bible: String?, places: Int?
    /// The number that stands in the text, where it is another word's.
    var printed: String?

    /// «la» no está en el hebreo: acompaña a «tarde».
    var sentence: String {
        switch (kind, host) {
        case (.prefix, let host?): "En hebreo, «\(word)» es un prefijo: va unido a «\(host)»."
        case (.prefix, nil): "En hebreo, «\(word)» es un prefijo."
        case (.added, let host?): "\(missing): acompaña a «\(host)»."
        case (.added, nil): isSmall ? "\(missing): lo añade la traducción." : "\(missing)."
        case (.inside, let host?): "En \(language.name), «\(word)» y «\(host)» son una sola palabra."
        case (.inside, nil), (.together, nil): "En \(language.name), «\(word)» va dentro de otra palabra."
        case (.together, let host?): "En \(language.name), «\(word)» y «\(host)» forman una sola expresión."
        case (.unnumbered, let host?): "«\(word)» no tiene número propio: acompaña a «\(host)»."
        case (.unnumbered, nil): Self.notFound(word)
        case (.misprinted, _): "El número impreso aquí, \(printed ?? ""), es de otra palabra."
        case (.deduced, _):
            "Número deducido: \(bible.map { "la \($0)" } ?? "esta Biblia") usa «\(word)» para esta palabra \(language == .greek ? "griega" : "hebrea") en unos \(places ?? 0) lugares."
        }
    }

    /// For a word that opens nothing.
    static func notFound(_ word: String) -> String {
        "No se encontró el número Strong de «\(word)» en este versículo. Toque otra palabra."
    }

    private var isSmall: Bool { SmallWords.contains(StrongResolve.normalizeLemma(word)) }

    /// (That a word which says something is not in the original is only what the interlinear has. One
    /// in seventeen stands beside a word of the original that it leaves without Spanish, and is that
    /// one's, as «Jehová» for אֲדֹנָי in Sal 79:12. Of the small ones, one in two hundred and fifty.)
    private var missing: String {
        isSmall ? "«\(word)» no está en el \(language.name)"
            : "No se encontró una palabra \(language == .greek ? "griega" : "hebrea") para «\(word)»"
    }
}

/// What Hebrew writes on to a word: prefixes, and the pronouns at its end.
///
/// The interlinear leaves them without a number and tells them by their grammar («PB», «XD»,
/// «RBSM3»). For the prefixes the numbers are those of the lexicon that does have them (Multiléxico
/// Pro, after STEPBible's), from H9001 on; for the pronouns, those the tagged Reina-Valera uses.
enum HebrewParticle {
    struct Prefix: Sendable {
        let code: String
        let script: String
        /// As it is said, by itself.
        let sound: String
        /// For a library in which no lexicon has the number.
        let meaning: String
    }

    static let prefixes: [Prefix] = [
        .init(code: "H9001", script: "וַ", sound: "va",
              meaning: "Vav consecutiva. Va unida al verbo y lo enlaza con lo anterior: y, entonces, luego."),
        .init(code: "H9002", script: "וְ", sound: "ve",
              meaning: "Vav conjuntiva. Une palabras y frases: y, pero, también, o."),
        .init(code: "H9003", script: "בְּ", sound: "be",
              meaning: "Preposición: en, con, por, entre, contra. Ante un infinitivo: cuando, al."),
        .init(code: "H9004", script: "כְּ", sound: "ke",
              meaning: "Preposición: como, según, conforme a. Ante un infinitivo: cuando, al."),
        .init(code: "H9005", script: "לְ", sound: "le",
              meaning: "Preposición: a, para, de, por. Señala dirección, destinatario, pertenencia o finalidad."),
        .init(code: "H9006", script: "מִ", sound: "mi",
              meaning: "Preposición: de, desde. Es la forma breve de מִן (H4480)."),
        .init(code: "H9007", script: "שֶׁ", sound: "she",
              meaning: "Relativo, con el sentido de אֲשֶׁר: que, quien, cual."),
        .init(code: "H9008", script: "הֲ", sound: "ha",
              meaning: "Partícula que abre una pregunta; a veces se traduce «acaso» o «si»."),
        .init(code: "H9009", script: "הַ", sound: "ha",
              meaning: "Artículo definido: el, la, los, las, lo."),
    ]

    static func prefix(_ code: String) -> Prefix? {
        prefixes.first { $0.code == code }
    }

    /// One of that lexicon's own numbers, for what is written on to a word: H9001–H9049.
    static func isNumber(_ code: String) -> Bool {
        code.count == 5 && code.hasPrefix("H90")
    }

    /// How one of those is read, empty if that is not known; nil for any other number. (Their
    /// articles do not say, and a word of the definition stood there for it: «dentro», for בְּ.)
    static func sound(_ code: String) -> String? {
        isNumber(code) ? prefix(code)?.sound ?? "" : nil
    }

    /// The article for it where no lexicon installed has one.
    static func entry(_ code: String) -> DictEntry? {
        prefix(code).map { DictEntry(topic: code, plain: $0.meaning, html: $0.meaning, originalScript: $0.script, pronunciation: $0.sound, titlesWereKnown: true) }
    }

    /// The numbers of what is written on, the pronoun's before the preposition's and the article's
    /// last («le», לוֹ, is «él» first). nil if any of it is a word by itself, or not known.
    static func codes(_ letters: [String], tags: [String]) -> [String]? {
        guard !tags.isEmpty else { return nil }
        var pronouns: [String] = [], others: [String] = [], article: [String] = []
        for (i, tag) in tags.enumerated() {
            if let pronoun = pronoun(tag) { pronouns.append(pronoun); continue }
            // One tag for each piece, as a rule; else what they are is told by the tag alone.
            guard let code = prefixCode(tag, letters.count == tags.count ? consonants(letters[i]) : nil) else { return nil }
            if code == "H9009" { article.append(code) } else { others.append(code) }
        }
        return pronouns + others + article
    }

    /// Whether those numbers are a prefix's, and not of a word by itself (אשר, כמו) or a pronoun.
    static func isWrittenOn(_ codes: [String]) -> Bool {
        codes.first.map { prefix($0) != nil || $0 == "H4480" } ?? false
    }

    /// A prefix, or the pronoun at the end of a word.
    static func isPiece(_ letters: String, tag: String) -> Bool {
        pronoun(tag) != nil || codes([letters], tags: [tag]).map(isWrittenOn) ?? false
    }

    /// `letters`: its consonants, for the few that go by the same tag and are words by themselves
    /// (כמו, אשר).
    private static func prefixCode(_ tag: String, _ letters: String?) -> String? {
        switch (tag, letters) {
        case ("Cc", "ו"), ("Cc", nil): "H9001"
        case ("CC", "ו"), ("CC", nil): "H9002"
        case ("PB", "במו"): "H1119"
        case ("PB", _): "H9003"
        case ("PK", "כמו"), ("PK", "כמ"): "H3644"
        case ("PK", _): "H9004"
        case ("PL", "למו"): "H3926"
        case ("PL", _): "H9005"
        // Strong's own number: a word as much as a prefix, and the entry of H9006 only sends there.
        case ("PM", _): "H4480"
        case ("XN", "ש"): "H9007"
        case ("XN", "אשר"): "H834"
        case ("AIa", "ה"), ("AIa", nil): "H9008"
        // (Often only the vowel of the preposition before it: בַּ is בְּ and הַ.)
        case ("XD", _): "H9009"
        default: nil
        }
    }

    /// «RBSM3»: singular, masculine, third person.
    private static func pronoun(_ tag: String) -> String? {
        guard tag.count == 5, tag.hasPrefix("RB") else { return nil }
        return switch (tag.dropFirst(2).first, tag.last) {
        case ("S", "1"): "H589"
        case ("P", "1"): "H587"
        case ("S", "2"), ("P", "2"): "H859"
        case ("S", "3"): "H1931"
        case ("P", "3"): tag.contains("F") ? "H2007" : "H1992"
        default: nil
        }
    }

    static func consonants(_ script: String) -> String {
        String(script.unicodeScalars.filter { (0x05D0...0x05EA).contains($0.value) }.map(Character.init))
    }
}

/// The word tapped, among its verse's own.
struct ReadingWord: Equatable, Sendable {
    var words: [String]
    var index: Int
    /// The words that a comma, a period or another such mark stands after.
    var ends: Set<Int> = []
    static let marks: Set<String> = [".", ",", ";", ":", "?", "!", "¿", "¡", "—", "–", "(", ")", "…"]
    /// The numbers that the tagged edition of this very text has for each word, the content one
    /// first. Empty without such an edition.
    var tagged = TaggedTwin.Numbers()

    var word: String { words[index] }

    func isSmall(_ i: Int) -> Bool {
        SmallWords.contains(StrongResolve.normalizeLemma(words[i]))
    }

    /// The words of the clause it stands in, by how likely it goes with them: those after it, then
    /// those before it, the nearest first.
    var clause: [Int] {
        var after: [Int] = [], before: [Int] = []
        var i = index
        while i + 1 < words.count, !ends.contains(i) { i += 1; after.append(i) }
        i = index
        while i > 0, !ends.contains(i - 1) { i -= 1; before.append(i) }
        return after + before
    }

    /// The word it goes with, of those that `has` a number: one that says something («de» of «de la
    /// casa» goes with «casa»), or in a clause without any the nearest. Not past one that nothing is
    /// known of (nil), which would be it.
    func neighbour(_ has: (Int) -> Bool?) -> Int? {
        let clause = clause
        for word in clause where !isSmall(word) {
            guard let has = has(word) else { return nil }
            if has { return word }
        }
        return clause.first { isSmall($0) && has($0) == true }
    }

}

extension StrongResolve {
    /// Where a word of the verse stands in an interlinear.
    struct Lined: Equatable, Sendable {
        var token: Int
        /// Set in grey there: it is said by the word it stands beside.
        var grey: Bool
    }

    /// The verse's `words` and the interlinear's, lined up word for word: the third «de» is the
    /// third. Empty in a map that is no interlinear.
    static func lined(_ words: [String], with tokens: [InterlinearToken]) -> [Int: Lined] {
        guard tokens.contains(where: { !$0.greek.isEmpty }) else { return [:] }
        var there: [(text: String, at: Lined)] = []
        for (i, token) in tokens.enumerated() {
            for (text, grey) in [(token.before.joined(separator: " "), true), (token.spanish, false), (token.after.joined(separator: " "), true)] {
                there += VerseWordMap.words(in: text).map { ($0.text, Lined(token: i, grey: grey)) }
            }
        }
        var pairs = WordHighlights.pairs(words, there.map(\.text))
        // The divine name, that each Bible writes its own way.
        let taken = Set(pairs.values)
        let names = words.indices.filter { pairs[$0] == nil && divineName.contains(words[$0].lowercased()) }
        let same = there.indices.filter { !taken.contains($0) && there[$0].text.lowercased() == "jehová" }
        if names.count == same.count { for (name, word) in zip(names, same) { pairs[name] = word } }
        return pairs.mapValues { there[$0].at }
    }

    private static let divineName: Set<String> = ["señor", "jehovah", "yahvé", "yahveh", "yahweh", "yhwh"]

    /// What opens for a word that the interlinear has without a number of its own, with the line for
    /// it. nil if it has one, or it is not known which.
    static func unnumbered(_ reading: ReadingWord, lined: [Int: Lined], in tokens: [InterlinearToken], title: String) -> (hits: [StrongHit], link: WordLink?)? {
        guard let at = lined[reading.index] else { return nil }
        let verse = LinedVerse(reading: reading, lined: lined, tokens: tokens, title: title)
        switch tokens[at.token].bare {
        case nil: return at.grey ? verse.part(of: at.token) : nil
        case .written: return verse.particle(at.token) ?? verse.part(of: at.token)
        case .inside(let place):
            guard let target = tokens.firstIndex(where: { $0.places.contains(place) }) else { return verse.added() }
            return verse.particle(target) ?? verse.part(of: target) ?? verse.added()
        case .added: return verse.added()
        }
    }

    /// The number that another tagged edition has on that very word, for one that says something and
    /// that the interlinear does not have, has in a group with others («hijo» of «hijo de Hinom»), or
    /// in grey beside a prefix or a pronoun («su trono»). None if it is what was `found`, or if the
    /// word is known to be one with the found one and that number is another's.
    static func ownNumber(
        _ reading: ReadingWord, found: ResolveStrongsResult, lined: [Int: Lined], in tokens: [InterlinearToken], edition: () -> [InterlinearToken]
    ) -> String? {
        func says(_ word: Int) -> Bool { !reading.isSmall(word) }
        guard says(reading.index), let here = lined[reading.index] else { return nil }
        let at = here.token, kind = found.link?.kind
        let isInGroup = switch tokens[at].bare {
        case nil: lined.contains { $0.key != reading.index && $0.value.token == at && says($0.key) }
        case .inside?: true
        default: false
        }
        let isBesideAPiece = here.grey && found.hits.allSatisfy {
            TaggedTwin.attached.contains($0.strong) || HebrewParticle.isNumber($0.strong)
        }
        guard isBesideAPiece || kind.map({ $0 != .prefix }) ?? isInGroup else { return nil }
        let edition = edition()
        guard let there = WordHighlights.pairs(reading.words, edition.map(\.spanish))[reading.index],
              let code = edition[there].strongs.first, edition[there].strongs.count == 1, !TaggedTwin.attached.contains(code),
              found.hits.map(\.strong).filter({ !TaggedTwin.attached.contains($0) }) != [code] else { return nil }
        // («Hizo pecar» is one word, and has nothing of «hacer», whatever that edition says. But it knows
        // «celebrar fiesta», where the interlinear has no Hebrew for «fiesta».)
        if isBesideAPiece || kind == .added || kind == .together || tokens[at].strongs.contains(code) { return code }
        let isOthers = lined.contains { $0.value.token != at && !$0.value.grey && says($0.key) && tokens[$0.value.token].strongs.contains(code) }
        return isOthers ? nil : code
    }

    /// The interlinear has it in a word of the original that it leaves without a number («después
    /// de», אַחֲרֵי): the word of the verse to look that one up by in the other maps, and the line if
    /// it is not the one tapped.
    static func spokenWith(_ reading: ReadingWord, lined: [Int: Lined], in tokens: [InterlinearToken]) -> (word: String, link: WordLink?)? {
        guard let at = lined[reading.index]?.token, case .written? = tokens[at].bare else { return nil }
        let verse = LinedVerse(reading: reading, lined: lined, tokens: tokens, title: "")
        return verse.said(at).map { (reading.words[$0], verse.line(to: at)) }
    }

    /// For a small word that the interlinear, of another Bible, does not have there: what opens for
    /// the one it goes with. nil if that is not known.
    static func beside(_ reading: ReadingWord, lined: [Int: Lined], in tokens: [InterlinearToken], title: String) -> (hits: [StrongHit], link: WordLink?)? {
        guard !lined.isEmpty, lined[reading.index] == nil, reading.isSmall(reading.index) else { return nil }
        let found = LinedVerse(reading: reading, lined: lined, tokens: tokens, title: title).beside(.unnumbered)
        return found.hits.isEmpty ? nil : found
    }

    private struct LinedVerse {
        let reading: ReadingWord
        let lined: [Int: Lined]
        let tokens: [InterlinearToken]
        let title: String

        private var language: WordLink.Language {
            tokens.contains { $0.strongs.contains { $0.hasPrefix("G") } } ? .greek : .hebrew
        }

        /// The prefix or the pronoun that the word is.
        func particle(_ at: Int) -> (hits: [StrongHit], link: WordLink?)? {
            guard case .written(let scripts, let tags)? = tokens[at].bare, let codes = HebrewParticle.codes(scripts, tags: tags) else { return nil }
            let written = scripts.joined()
            let hits = codes.enumerated().map { i, code in
                let prefix = HebrewParticle.prefix(code)
                // As the verse writes it, but for a vowel alone.
                let script = i == 0 && prefix != nil && !HebrewParticle.consonants(written).isEmpty ? written : prefix?.script ?? ""
                return StrongHit(strong: code, spanish: reading.word, greek: script, translit: prefix?.sound ?? "", sourceModule: title)
            }
            // (A pronoun has a number like any other word, and so has אֲשֶׁר.)
            guard HebrewParticle.isWrittenOn(codes) else { return (hits, nil) }
            return (hits, WordLink(kind: .prefix, language: .hebrew, word: reading.word, host: wordAfter(at).flatMap(said).map { reading.words[$0] }))
        }

        /// The word of the original that it says together with others.
        func part(of token: Int) -> (hits: [StrongHit], link: WordLink?)? {
            let hits = hits(host: said(token), token: token)
            return hits.isEmpty ? nil : (hits, line(to: token))
        }

        /// That it is one word with the one that says most of it, unless it is that one.
        func line(to token: Int) -> WordLink? {
            let host = said(token)
            return host == reading.index ? nil : WordLink(
                kind: tokens[token].isSeveral ? .together : .inside, language: language, word: reading.word,
                host: host.map { reading.words[$0] }, phrase: host.map { phrase($0, of: token) }
            )
        }

        /// All that says it around `host`, with the tapped word, up to the next that has an entry of
        /// its own. Only `host` if the tapped one is beyond that, or is an added one a long way off.
        /// («ser», of «no puede ser apagado», stood as «ser apagado» beside ἄσβεστος, which is the
        /// contrary; and «ellos no obedecieron» beside "to obey".)
        private func phrase(_ host: Int, of token: Int) -> String {
            let own = words(of: token), said = Set(own + [host, reading.index])
            var around = host...host
            func goesOn(_ word: Int) -> Bool { said.contains(word) || isBare(word) }
            while goesOn(around.lowerBound - 1) { around = around.lowerBound - 1...around.upperBound }
            while goesOn(around.upperBound + 1) { around = around.lowerBound...around.upperBound + 1 }
            let there = said.filter(around.contains)
            guard there.contains(reading.index), let first = there.min(), let last = there.max(),
                  own.contains(reading.index) || last - first < 5 else { return reading.words[host] }
            return reading.words[first...last].joined(separator: " ")
        }

        /// Whether the original has no word for it: the Spanish adds it, or it is written on to one.
        private func isBare(_ word: Int) -> Bool {
            guard let at = lined[word] else { return false }
            switch tokens[at.token].bare {
            case .added?: return true
            case .written?: return !says(at.token)
            case .inside?, nil: return false
            }
        }

        /// The words of the verse that say it, with those that only point there («◄ 7»).
        private func words(of token: Int) -> [Int] {
            lined.filter { _, at in
                if at.token == token { return true }
                guard case .inside(let place)? = tokens[at.token].bare else { return false }
                return tokens[token].places.contains(place)
            }.keys.sorted()
        }

        /// The word that one the Spanish adds goes with.
        func added() -> (hits: [StrongHit], link: WordLink?) { beside(.added) }

        /// The interlinear does not say which that is: it is taken where the tagged edition closes the
        /// phrase with the same one (19 in 20), and otherwise none is.
        func beside(_ kind: WordLink.Kind) -> (hits: [StrongHit], link: WordLink?) {
            let numbered = reading.neighbour { word in
                lined[word].map { at in !at.grey && says(at.token) }
            }
            let agreed = reading.tagged.own.isEmpty || numbered == reading.neighbour { reading.tagged.own[$0] != nil }
            var link = WordLink(kind: kind, language: language, word: reading.word)
            guard agreed, let host = numbered, let token = lined[host]?.token else { return ([], link) }
            let hits = hits(host: host, token: token)
            if !hits.isEmpty { (link.host, link.phrase) = (reading.words[host], phrase(host, of: token)) }
            return (hits, link)
        }

        /// Whether it is a word of the original by itself.
        private func says(_ token: Int) -> Bool {
            guard case .written(let scripts, let tags)? = tokens[token].bare else { return tokens[token].bare == nil }
            return HebrewParticle.codes(scripts, tags: tags) == nil
        }

        /// What a tap on that word opens. (The tagged edition can have the number of «después de» at
        /// either of them.)
        private func hits(host: Int?, token at: Int) -> [StrongHit] {
            let token = tokens[at], together = words(of: at)
            var codes = host.flatMap { reading.tagged.own[$0] } ?? together.lazy.compactMap { reading.tagged.own[$0] }.first
            if codes == nil, token.strongs.allSatisfy(TaggedTwin.attached.contains) { codes = together.lazy.compactMap { reading.tagged.shared[$0] }.first }
            return (codes ?? TaggedTwin.primaryFirst(token.strongs)).map { code in
                let same = token.strongs.contains(code)
                return StrongHit(strong: code, spanish: reading.word, greek: same ? token.greek : "", translit: same ? token.translit : "", sourceModule: title)
            }
        }

        /// The word of the verse that says it, or the one of several that says most: «caballo» of
        /// «su gente de a caballo». One that only points there does if there is no other.
        func said(_ token: Int) -> Int? {
            let all = words(of: token)
            let own = all.filter { lined[$0]?.grey == false }
            func most(_ words: [Int]) -> Int? {
                words.filter { !reading.isSmall($0) }.max { reading.words[$0].count < reading.words[$1].count }
            }
            return most(own.filter { lined[$0]?.token == token }) ?? most(own) ?? most(all) ?? own.first
        }

        /// The word a prefix is written on to: the next of the original that is no prefix itself.
        private func wordAfter(_ at: Int) -> Int? {
            guard var place = tokens[at].places.max() else { return nil }
            while let next = tokens.firstIndex(where: { $0.places.contains(place + 1) }) {
                guard case .written(let scripts, let tags)? = tokens[next].bare,
                      let codes = HebrewParticle.codes(scripts, tags: tags), HebrewParticle.isWrittenOn(codes) else { return next }
                place = max(place + 1, tokens[next].places.max() ?? 0)
            }
            return nil
        }
    }
}
