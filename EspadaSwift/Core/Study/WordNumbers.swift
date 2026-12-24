import Foundation

/// The Strong's numbers of a Bible that has none, worked out from the whole of it.
///
/// A tapped word is looked for in the Reina-Valera with numbers and in the interlinear, whose Spanish
/// is the same. The NVI's «dichoso» is in neither («bienaventurado»), and of an English Bible little
/// more than the names, so they opened nothing. But in verse after verse «dichoso» stands where the
/// original has אַשְׁרֵי, and no other number of those verses keeps to it so. This counts that, as the first
/// translation programs did (IBM's Model 1, Brown et al. 1993): each word comes from one of its
/// verse's numbers, sooner from one that stands as far on in the verse, and in three rounds the
/// pairs that keep meeting take the places of those that met by chance.
///
/// Measured against the numbers that other Bibles print (2026-12-23): LBLA+, 36 % of the words that
/// opened nothing get an answer, 99.0 % of them the printed number; Webster's English, 62 % and 99.6 %.
final class WordNumbers: Codable, Sendable {
    /// A number and a word that go together.
    struct Link: Codable, Equatable, Sendable {
        /// In how many places of this Bible they do.
        let places: Float
        /// What part of the number's places have this word.
        let weight: Float
    }

    /// Words that begin alike count as one («dichoso», «dichosa»).
    struct Entry: Codable, Equatable, Sendable {
        let links: [String: Link]
        /// How likely it is where it translates nothing («ustedes»).
        let alone: Float
    }

    let entries: [String: Entry]

    /// How likely a word translates nothing, before anything is known of it.
    private static let none: Float = 0.08

    /// The first letters of a word that says something; nil for a small one («de», «para», "the") and
    /// for one of the original, which translates nothing.
    static func key(_ word: String) -> String? {
        // Without the quotation mark that opens a saying, the English possessive or an article written
        // on to it ("'Come", "LORD's", «l'homme», «dell'uomo»).
        let parts = word.split { $0 == "'" || $0 == "’" }
        guard let bare = parts.last(where: { part in parts.allSatisfy { $0.count <= part.count } }) else { return nil }
        let plain = bare.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        guard let first = plain.unicodeScalars.first, CharacterSet.alphanumerics.contains(first), // not what is between words
              !(0x370...0x3FF).contains(first.value), !(0x590...0x5FF).contains(first.value) else { return nil }
        // Small in Spanish only, where they find no number anyway.
        let isEnglish = ["sea", "sin", "son"].contains(plain)
        return SmallWords.contains(plain) && !isEnglish ? nil : String(plain.prefix(6))
    }

    /// How well two places of a verse agree, each told as a part of its length.
    private static func nearness(_ a: Float, _ b: Float) -> Float { exp(-8 * abs(a - b)) }

    private static func place(_ index: Int, of count: Int) -> Float { (Float(index) + 0.5) / Float(count) }

    /// `verses`: the words of each verse, and its numbers in the order of the Bible that has them.
    /// Each is asked for once: a whole Bible never stands in memory.
    init(verses: some Sequence<(words: [String], numbers: [String])>) {
        var ids: [String: Int] = [:], names: [String] = []
        var numbers: [[Int]] = []
        var found: [String: [(verse: Int, at: Float)]] = [:]
        for verse in verses where !verse.numbers.isEmpty {
            for (i, word) in verse.words.enumerated() {
                guard let key = Self.key(word) else { continue }
                found[key, default: []].append((numbers.count, Self.place(i, of: verse.words.count)))
            }
            numbers.append(verse.numbers.map { name in
                if ids[name] == nil { ids[name] = names.count; names.append(name) }
                return ids[name]!
            })
        }
        // In a fixed order, so that the same Bible always gives the same answers.
        let keys = found.keys.sorted()
        let size = Float(keys.count)
        /// The numbers each word meets, and in how many places the last round gave it to them.
        var met: [[Int]] = [], places: [[Float]] = []
        var alone = [Float](repeating: 0, count: keys.count)
        var ofNumber = [Float](repeating: 0, count: names.count), ofNone: Float = 0
        var slot = [Int](repeating: -1, count: names.count)
        for key in keys {
            var mine: [Int] = []
            for spot in found[key]! { for n in numbers[spot.verse] where slot[n] < 0 { slot[n] = 0; mine.append(n) } }
            for n in mine { slot[n] = -1 }
            met.append(mine)
            places.append([Float](repeating: 0, count: mine.count))
        }
        func weight(_ places: Float, of number: Int) -> Float { (places + 0.01) / (ofNumber[number] + 0.01 * size) }
        func weightAlone(_ word: Int) -> Float { (alone[word] + 0.01) / (ofNone + 0.01 * size) }

        for _ in 0..<3 {
            var nextOfNumber = [Float](repeating: 0, count: names.count), nextOfNone: Float = 0
            for (w, key) in keys.enumerated() {
                let mine = met[w], weights = zip(places[w], mine).map { weight($0, of: $1) }, single = weightAlone(w)
                for (i, n) in mine.enumerated() { slot[n] = i }
                var next = [Float](repeating: 0, count: mine.count), nextAlone: Float = 0
                for spot in found[key]! {
                    let here = numbers[spot.verse]
                    let near = here.indices.map { Self.nearness(Self.place($0, of: here.count), spot.at) }
                    let part = (1 - Self.none) / near.reduce(0, +)
                    let shares = zip(here, near).map { part * $1 * weights[slot[$0]] }
                    let all = shares.reduce(Self.none * single, +)
                    for (n, share) in zip(here, shares) { next[slot[n]] += share / all }
                    nextAlone += Self.none * single / all
                }
                for (i, n) in mine.enumerated() { nextOfNumber[n] += next[i] }
                nextOfNone += nextAlone
                (places[w], alone[w]) = (next, nextAlone)
            }
            (ofNumber, ofNone) = (nextOfNumber, nextOfNone)
        }
        var entries: [String: Entry] = [:]
        for (w, key) in keys.enumerated() {
            // What met less than once is chance.
            let links = zip(met[w], places[w]).filter { $0.1 >= 1 }.map { (names[$0.0], Link(places: $0.1, weight: weight($0.1, of: $0.0))) }
            guard !links.isEmpty else { continue }
            entries[key] = Entry(links: Dictionary(uniqueKeysWithValues: links), alone: weightAlone(w))
        }
        self.entries = entries
    }

    /// The number of the word at `index` of a verse, and in how many places of the Bible the two go
    /// together; nil where it is not plain enough: a wrong entry is worse than none.
    func number(at index: Int, in words: [String], numbers: [String]) -> (code: String, places: Int)? {
        guard words.indices.contains(index), !numbers.isEmpty, let entry = Self.key(words[index]).flatMap({ entries[$0] }) else { return nil }
        let at = Self.place(index, of: words.count)
        let near = numbers.indices.map { Self.nearness(Self.place($0, of: numbers.count), at) }
        let part = (1 - Self.none) / near.reduce(0, +)
        var shares: [String: Float] = [:]
        for (n, near) in zip(numbers, near) { shares[n, default: 0] += part * near * (entry.links[n]?.weight ?? 0) }
        let all = shares.values.reduce(Self.none * entry.alone, +)
        // The likeliest by far, not a particle, and in places enough: of the words of a free translation that
        // two places gave a number, one in four got a wrong one.
        guard let best = shares.filter({ !Self.particles.contains($0.key) }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }),
              best.value >= 0.8 * all, let places = entry.links[best.key]?.places, places >= 3 else { return nil }
        // And no other word of the verse has a better claim to it.
        let others = words.map { Self.key($0).flatMap { entries[$0]?.links[best.key]?.weight } ?? 0 }
        let isMine = numbers.indices.contains { i in
            guard numbers[i] == best.key else { return false }
            let claims = others.indices.map { others[$0] * Self.nearness(Self.place($0, of: words.count), Self.place(i, of: numbers.count)) }
            return claims[index] >= 0.5 * claims.reduce(0, +)
        }
        return isMine ? (best.key, Int(places.rounded())) : nil
    }

    /// What a map has for a word.
    struct Match: Sendable {
        let codes: [String]
        /// It has that very word, and not only one like it («ofrenda» for «ofrecer»).
        let isTheWord: Bool
    }

    /// The number of a word that a map has another one for, where the map is wrong by the rest of the Bible: it has only a word
    /// like it, or gives it the number of another word of the verse. Else the map's stands: it knows «animal» for «reptil».
    func number(at index: Int, in words: [String], numbers: [String], against match: Match) -> (code: String, places: Int)? {
        let theirs = Set(match.codes.map(Self.oneWord))
        func isTheirs(_ code: String?) -> Bool { code.map { theirs.contains(Self.oneWord($0)) } ?? false }
        guard let own = number(at: index, in: words, numbers: numbers), !isTheirs(own.code) else { return nil }
        let isOthers = words.indices.contains { $0 != index && isTheirs(number(at: $0, in: words, numbers: numbers)?.code) }
        return !match.isTheWord || isOthers ? own : nil
    }

    /// Two numbers of one word, of which a Bible prints now this and now that: «ir», Jehová, «he aquí», «hombre», Ezequías.
    private static func oneWord(_ code: String) -> String {
        ["H3212": "H1980", "H3069": "H3068", "H2009": "H2005", "H582": "H376", "H3169": "H2396"][code] ?? code
    }

    // MARK: - Reading a Bible

    /// Learns from two whole Bibles, the one without numbers and one with them. A second or two: off
    /// the main thread. nil when either cannot be read.
    convenience init?(reading: String, map: String) {
        guard let reading = try? ModuleDatabase(path: reading), let map = try? ModuleDatabase(path: map) else { return nil }
        let chapters = BibleBooks.all.lazy.flatMap { book in (1...book.chapters).lazy.map { (book.number, $0) } }
        self.init(verses: chapters.flatMap { book, chapter in
            autoreleasepool { () -> [(words: [String], numbers: [String])] in
                let words = (try? reading.loadChapter(book: book, chapter: chapter)) ?? []
                guard !words.isEmpty, let map = try? map.loadChapter(book: book, chapter: chapter) else { return [] }
                let numbers = Dictionary(map.map { ($0.verse, Self.numbers(in: $0.scripture, book: book, chapter: chapter, verse: $0.verse)) }, uniquingKeysWith: { a, _ in a })
                return words.map { (Self.words(in: $0.scripture), numbers[$0.verse] ?? []) }
            }
        })
    }

    /// The words of a raw verse, about as a tap counts them (a footnote's letter may be one more).
    /// The reader's own way takes seven seconds for a whole Bible, this one less than one.
    static func words(in raw: String) -> [String] {
        let markup = Set("<&\\".utf8)
        guard raw.utf8.contains(where: markup.contains) else { return TaggedTwin.splitWords(raw).words }
        return TaggedTwin.taggedWords(raw: raw.contains("\\") ? ESwordText.rtfFragmentToText(raw) : raw).map(\.text)
    }

    /// The numbers of a raw verse, in its order.
    static func numbers(in raw: String, book: Int, chapter: Int, verse: Int) -> [String] {
        raw.utf8.split(separator: UInt8(ascii: "<")).flatMap { tag -> [String] in
            guard tag.starts(with: "num>".utf8) else { return [] }
            let text = String(Substring(tag.dropFirst(4)))
            // (A few Bibles write all those of one word in one tag: «G1722 G2127».)
            let codes = StrongResolve.normalizeStrong(text).map { [$0] } ?? text.split(separator: " ").compactMap { StrongResolve.normalizeStrong(String($0)) }
            return codes.map { StrongSlips.corrected($0, book: book, chapter: chapter, verse: verse) }
        }
    }

    /// The numbers of small words: pronouns, prepositions, «no», «es», «así». The Reina-Valera sets a small
    /// word on them more often than not (counted in RVR1960+ and in the interlinear). They stand in
    /// every other verse, so any word meets them, and one that says something is never theirs.
    private static let particles = Set("""
        G235 G302 G473 G530 G565 G575 G687 G846 G891 G1063 G1161 G1223 G1352 G1360 G1437 G1438 G1473 G1487
        G1488 G1510 G1511 G1519 G1520 G1526 G1535 G1537 G1565 G1683 G1691 G1698 G1699 G1700 G1722 G1883
        G1893 G1894 G1909 G2070 G2075 G2076 G2077 G2089 G2193 G2228 G2235 G2248 G2249 G2252 G2254 G2257
        G2258 G2443 G2504 G2509 G2531 G2532 G2548 G3123 G3165 G3303 G3326 G3360 G3361 G3366 G3371 G3379
        G3383 G3427 G3450 G3483 G3588 G3592 G3606 G3634 G3699 G3704 G3739 G3748 G3752 G3753 G3754 G3756
        G3757 G3761 G3765 G3767 G3768 G3777 G3778 G3844 G4012 G4053 G4119 G4133 G4159 G4169 G4219 G4226
        G4314 G4459 G4571 G4572 G4671 G4674 G4675 G4771 G4862 G5023 G5037 G5101 G5108 G5124 G5125 G5126
        G5127 G5128 G5129 G5130 G5209 G5210 G5213 G5216 G5225 G5228 G5259 G5565 G5600 G5607 G5613 G5616
        G5618
        H61 H176 H259 H335 H346 H349 H369 H375 H383 H408 H413 H428 H479 H518 H575 H576 H578 H586 H587 H589
        H595 H607 H834 H853 H854 H859 H996 H1077 H1097 H1107 H1115 H1157 H1637 H1768 H1791 H1836 H1931 H1932
        H1934 H1992 H1994 H2004 H2006 H2007 H2063 H2088 H2090 H2098 H2298 H3282 H3426 H3541 H3588 H3644 H3808
        H3809 H3863 H4069 H4100 H4101 H4310 H4480 H4481 H4616 H4970 H5204 H5704 H5705 H5750 H5921 H5922
        H5973 H5974 H6435 H6903 H7945
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}

/// How a Bible writes the numbers behind its words, by some verses of either testament.
enum NumberStyle: Sendable {
    /// It has none, or none that can be read: one «RV 1960+» has them as plain text, «principio H7225». It stands before the
    /// others by its name, and nothing was learned from any.
    case none
    /// With the grammar behind them. The one that has it so has them a word or two too late as well: «declarado su
    /// <num>H5046</num> RBSF3 nación».
    case late
    case plain

    private final class Known: @unchecked Sendable {
        private let lock = NSLock()
        private var styles: [String: NumberStyle] = [:]
        subscript(file: String) -> NumberStyle? {
            get { lock.withLock { styles[file] } }
            set { lock.withLock { styles[file] = newValue } }
        }
    }
    private static let known = Known()

    /// Blocking, the first time.
    static func of(_ path: String) -> NumberStyle {
        let key = "\(path)|\(ModuleFileSignature.of(path))"
        if let style = known[key] { return style }
        guard let bible = try? ModuleDatabase(path: path) else { return .none }
        var verses: [String] = [], isRead = true
        for (book, chapter, verse) in [(1, 1, 1), (19, 23, 1), (43, 3, 16), (66, 1, 1)] {
            do {
                guard let raw = try bible.loadVerse(book: book, chapter: chapter, verse: verse) else { continue }
                if !WordNumbers.numbers(in: raw, book: book, chapter: chapter, verse: verse).isEmpty { verses.append(raw) }
            } catch {
                isRead = false
                break
            }
        }
        // (An interlinear has its words in tags, whatever stands behind a number.)
        let isLate = verses.contains { !$0.contains("<blu>") && StrongResolve.hasGrammarAfterNumbers($0) }
        let style: NumberStyle = verses.isEmpty ? .none : isLate ? .late : .plain
        // (Busy just now: looked at again.)
        if isRead { known[key] = style }
        return style
    }
}

/// The tables of the Bibles without numbers. Each is learned once, in the background and one at a
/// time, and kept in Caches until its file or that of the numbers changes.
final class WordNumbersStore: @unchecked Sendable {
    static let shared = WordNumbersStore()

    /// Bump when the learning changes, or what it reads the verses with (`WordNumbers.key`, `words`,
    /// `numbers`, `SmallWords`, `StrongSlips`): a table saved by an older version is learned again.
    private static let version = 1

    private struct Saved: Codable {
        let signature: String
        let table: WordNumbers
    }

    /// Those of the last Bibles read, 3 MB each, the newest last. (An `NSCache` lets go of all when the app is left, and
    /// nothing brought back that of the chapter still on the screen.)
    private var known: [(key: String, table: WordNumbers)] = []
    private let lock = NSLock()
    /// That of the Bible opened last, until it is learned.
    private var preparing: Task<Void, Never>?
    /// Learnings in flight: everyone who asks meanwhile waits for the same one.
    private var inFlight: [String: Task<WordNumbers?, Never>] = [:]
    /// One at a time: each takes 140 MB for a moment, and a reader may leaf through several Bibles.
    private actor Learner {
        let learn: @Sendable (_ reading: String, _ map: String) -> WordNumbers?
        init(_ learn: @escaping @Sendable (String, String) -> WordNumbers?) { self.learn = learn }
        func table(reading: String, map: String) -> WordNumbers? { learn(reading, map) }
    }
    private let learner: Learner
    private let folder: URL
    private let twins: TaggedTwinResolver

    init(
        folder: URL = .cachesDirectory.appending(path: "Numeros"), twins: TaggedTwinResolver = .shared,
        learn: @escaping @Sendable (_ reading: String, _ map: String) -> WordNumbers? = { WordNumbers(reading: $0, map: $1) }
    ) {
        (self.folder, self.twins, learner) = (folder, twins, Learner(learn))
    }

    /// Lets go of the tables but the newest `count`.
    func shrink(to count: Int) {
        lock.withLock { known = known.suffix(count) }
    }

    /// The table, as the newest. Under the lock.
    private func recall(_ key: String) -> WordNumbers? {
        guard let i = known.firstIndex(where: { $0.key == key }) else { return nil }
        known.append(known.remove(at: i))
        return known.last?.table
    }

    /// The Bible to take the numbers from: a Reina-Valera with numbers before the interlinear, which
    /// prints a name's number for many a word that is written like it («padre» as Abí, H21). One whose
    /// numbers can be read, and rather one that has each right behind its word.
    static func map(among modules: [ModuleInfo], style: (ModuleInfo) -> NumberStyle = { .of($0.path) }) -> ModuleInfo? {
        let ranked = StrongResolve.rankedInterlinearModules(modules)
        let reina = ranked.filter { module in
            let name = "\(module.title) \(module.filename)".lowercased()
            return !name.contains("interlin") && (name.contains("rv") || name.contains("reina"))
        }
        // (None is looked at but those before the one it is.)
        return reina.first { style($0) == .plain } ?? reina.first { style($0) != .none } ?? ranked.first { style($0) != .none }
    }

    /// nil for a Bible that has numbers itself, or in an edition of the same text (`TaggedTwin`), whose
    /// own number opens for each of its words. Blocking, the first time that is looked for.
    private func map(for reading: String, among modules: [ModuleInfo]) -> ModuleInfo? {
        guard !modules.contains(where: { $0.path == reading && $0.hasStrongs }), twins.twin(for: reading, among: modules) == nil else { return nil }
        return Self.map(among: modules)
    }

    /// The files of the Bibles read last, 2 MB each. The others are learned again when they are opened.
    static let filesKept = 20

    private static func keepNewest(in folder: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
        for (file, _) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(filesKept) { try? FileManager.default.removeItem(at: file) }
    }

    private static func signature(_ reading: String, _ map: String) -> String {
        "\(version)|\(ModuleFileSignature.of(reading))|\((map as NSString).lastPathComponent)|\(ModuleFileSignature.of(map))"
    }

    /// A number worked out from the whole Bible that a word is read in.
    struct Found: Equatable, Sendable {
        let code: String
        /// In how many places of that Bible the word stands for it, this one among them.
        let places: Int
        /// The Bible that prints the number.
        let map: ModuleInfo
    }

    /// Gets the table of a Bible without numbers ready in the background: when a chapter of it is
    /// shown, and it was not only leafed past.
    func prepare(_ reading: String, among modules: [ModuleInfo]) {
        lock.withLock {
            preparing?.cancel()
            preparing = Task.detached(priority: .utility) {
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, let map = self.map(for: reading, among: modules) else { return }
                _ = await self.table(reading: reading, map: map.path)
            }
        }
    }

    /// For a tapped word that no map of its verse has, or that one has a wrong number for (`match`, which is not kept waiting).
    /// `index`: among `words`, all those of the verse. `meanwhile`: run if the Bible is being learned still, which takes
    /// seconds. Cancelled, the wait ends at once, and the learning goes on.
    func number(
        at index: Int, in words: [String], of reading: String, book: Int, chapter: Int, verse: Int, among modules: [ModuleInfo],
        against match: WordNumbers.Match? = nil, meanwhile: @Sendable () async -> Void = {}
    ) async -> Found? {
        guard words.indices.contains(index), WordNumbers.key(words[index]) != nil, let map = map(for: reading, among: modules) else { return nil }
        let table = match == nil ? await soon(reading, map.path, meanwhile) : ready(reading: reading, map: map.path)
        // (Nobody waits for it, but the next word has it.)
        if table == nil, match != nil { Task.detached(priority: .utility) { _ = await self.table(reading: reading, map: map.path) } }
        guard let table, let raw = try? ModuleDatabase(path: map.path).loadVerse(book: book, chapter: chapter, verse: verse) else { return nil }
        let numbers = WordNumbers.numbers(in: raw, book: book, chapter: chapter, verse: verse)
        let own = if let match { table.number(at: index, in: words, numbers: numbers, against: match) } else { table.number(at: index, in: words, numbers: numbers) }
        return own.map { Found(code: $0.code, places: $0.places, map: map) }
    }

    private func soon(_ reading: String, _ map: String, _ meanwhile: @Sendable () async -> Void) async -> WordNumbers? {
        if let table = ready(reading: reading, map: map) { return table }
        let (tables, done) = AsyncStream<WordNumbers?>.makeStream()
        Task.detached(priority: .userInitiated) {
            done.yield(await self.table(reading: reading, map: map))
            done.finish()
        }
        await meanwhile()
        return await tables.first { _ in true } ?? nil
    }

    /// The table if it is already in memory.
    func ready(reading: String, map: String) -> WordNumbers? {
        let key = "\(reading)|\(Self.signature(reading, map))"
        return lock.withLock { recall(key) }
    }

    /// The table, read from Caches or learned now. nil when a module cannot be read.
    func table(reading: String, map: String) async -> WordNumbers? {
        if let table = ready(reading: reading, map: map) { return table }
        let signature = Self.signature(reading, map), key = "\(reading)|\(signature)"
        let task = lock.withLock {
            if let running = inFlight[key] { return running }
            // Ready since it was looked for above.
            if let table = recall(key) { return Task { table } }
            let started = Task.detached(priority: .utility) { [folder, learner] () -> WordNumbers? in
                let file = folder.appending(path: (reading as NSString).lastPathComponent + ".json")
                if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data),
                   saved.signature == signature {
                    try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
                    return saved.table
                }
                guard let table = await learner.table(reading: reading, map: map) else { return nil }
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? JSONEncoder().encode(Saved(signature: signature, table: table)).write(to: file, options: .atomic)
                Self.keepNewest(in: folder)
                return table
            }
            inFlight[key] = started
            return started
        }
        let table = await task.value
        lock.withLock {
            inFlight[key] = nil
            guard let table, recall(key) == nil else { return }
            known = (known + [(key, table)]).suffix(4)
        }
        return table
    }
}
