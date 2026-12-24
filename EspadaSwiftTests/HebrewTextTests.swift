import GRDB
import XCTest
@testable import Espada

/// The words of a Bible in Hebrew, found in the interlinear. The sentences are invented.
final class HebrewTextTests: XCTestCase {
    /// One cell of an interlinear: Hebrew words with their places, a number or none, their grammar.
    fileprivate static func cell(_ hebrew: [(String, Int)], _ numbers: [String], _ tags: String, _ spanish: String) -> String {
        let words = hebrew.map { "<heb>\($0.0)</heb>\($0.1)" }.joined(separator: " ")
        let grammar = numbers.isEmpty ? "<span style=\"color:#804DB3;\"><sup> \(tags)</sup></span>"
            : numbers.map { "<num>\($0)</num>" }.joined(separator: " ") + ":" + tags
        return "\(hebrew.count > 1 ? "‹ \(words) ›" : words) \(grammar) <blu>\(spanish)</blu>"
    }

    /// «Y el buen libro en la casa le [es]», in the order of the Spanish.
    fileprivate static let book = [
        cell([("ל", 8), ("ֹו", 9)], [], "PL, RBSM3", "Le"), cell([("וְ", 1)], [], "CC", "y"),
        cell([("בַּ", 6)], [], "PB, XD", "en la"), cell([("בַּיִת", 7)], ["H1004"], "NCcSMN", "casa"),
        cell([("הַ", 4), ("טּוֹב", 5)], ["H2896"], "XD, NCJSMN", "buen"), cell([("הַ", 2)], [], "XD", "el"),
        cell([("סֵּפֶר", 3)], ["H5612"], "NCcSMN", "libro"),
    ].joined(separator: " ")
    fileprivate static let bookWords = ["וְהַסֵּ֣פֶר", "הַטּ֔וֹב", "בַּבַּ֖יִת", "לֽוֹ"]

    private static let dictionary = [
        "H1004": "בַּיִת", "H2896": "טוֹב", "H5612": "סֵפֶר", "H3117": "יוֹם", "H7227": "רַב", "H7969": "שָׁלוֹשׁ", "H3967": "מֵאָה", "H8085": "שָׁמַע",
        "H2088": "זֶה", "H4191": "מוּת", "H884": "בְּאֵר שֶׁבַע", "H5971": "עַם", "H5973": "עִם", "H5414": "נָתַן",
    ]

    private func numbers(_ words: [String], _ raw: String, others: [String] = [], dictionary: [String: String] = dictionary) -> [[String]?] {
        let tokens = StrongResolve.parseStrongsMapTokens(raw)
        return words.indices.map { HebrewText.numbers(at: $0, of: words, in: tokens, others: { others }) { dictionary[$0] }?.codes }
    }

    private func cell(_ hebrew: [(String, Int)], _ numbers: [String], _ tags: String, _ spanish: String = "algo") -> String {
        Self.cell(hebrew, numbers, tags, spanish)
    }

    func testEachWordOpensItsOwn_inTheOrderOfTheHebrew() throws {
        XCTAssertEqual(numbers(Self.bookWords, Self.book), [["H5612"], ["H2896"], ["H1004"], ["H1931", "H9005"]])
        // As the interlinear writes it, without what is written on to it; or that, where there is nothing else.
        let tokens = StrongResolve.parseStrongsMapTokens(Self.book)
        let scripts = Self.bookWords.indices.map { HebrewText.numbers(at: $0, of: Self.bookWords, in: tokens) { _ in nil }?.script }
        XCTAssertEqual(scripts, ["סֵּפֶר", "טּוֹב", "בַּיִת", "לֹו"])
    }

    /// Without its points, with a letter more or less, with a mark of the edition among its words.
    func testTheWordsMayBeWrittenOtherwise() {
        XCTAssertEqual(numbers(["והספר", "הטב", "ק", "בביתה", "לו"], Self.book), [["H5612"], ["H2896"], nil, ["H1004"], ["H1931", "H9005"]])
    }

    func testOfTwoWordsWithTheSameLettersEachHasItsOwn() {
        let raw = [cell([("עִם", 2)], ["H5973"], "PU"), cell([("עַם", 3)], ["H5971"], "NCcSMN"), cell([("עַם", 1)], ["H5971"], "NCcSMN")].joined(separator: " ")
        XCTAssertEqual(numbers(["עַם", "עִם", "עַם"], raw), [["H5971"], ["H5973"], ["H5971"]])
    }

    /// «trescientos», «muchos días», «morirás»: one word in Spanish, two in Hebrew.
    func testWordsThatShareACellTakeTheNumberTheyAreWrittenLike() {
        let hundreds = cell([("שְׁלֹשׁ", 1), ("מֵאוֹת", 2)], ["H3967", "H7969"], "NCNSFC, NCNPFN", "trescientos")
        XCTAssertEqual(numbers(["שְׁלֹשׁ", "מֵאוֹת"], hundreds), [["H7969"], ["H3967"]])

        // One number for both. The other's is the one of the verse that it is written like, if any is.
        let days = cell([("יָמִים", 1), ("רַבִּים", 2)], ["H3117"], "NCcPMN, NCJPMN", "mucho tiempo")
        XCTAssertEqual(numbers(["יָמִים", "רַבִּים"], days), [["H3117"], nil])
        XCTAssertEqual(numbers(["יָמִים", "רַבִּים"], days, others: ["H1004", "H7227", "H3117"]), [["H3117"], ["H7227"]])

        let die = cell([("מוֹת", 1), ("תָּמוּת", 2)], ["H4191"], "VqNA, VqASM2", "morirás")
        XCTAssertEqual(numbers(["מוֹת", "תָּמוּת"], die), [["H4191"], ["H4191"]], "said twice")
        let name = cell([("בְאֵר שֶׁבַע", 2)], ["H884"], "NPLSFN", "Beerseba") + cell([("בִּ", 1)], [], "PB", "en")
        XCTAssertEqual(numbers(["בִּבְאֵר", "שָׁבַע"], name), [["H884"], ["H884"]], "a name of two words")
        // (The dictionary writes one of the two with another letter.)
        let city = cell([("קִרְיַת אַרְבַּע", 1)], ["H7153"], "NPCSFN", "Quiriat-arba"), dictionary = ["H7153": "קִרְיַת עַרְבַּע", "H702": "אַרְבַּע"]
        XCTAssertEqual(numbers(["קִרְיַת", "אַרְבַּע"], city, others: ["H702"], dictionary: dictionary), [["H7153"], ["H7153"]])
    }

    /// «Preguntadme» has the number of «yo», that of the pronoun written on to it.
    func testANumberThatIsThatOfThePronounWrittenOnToAWord() {
        let raw = cell([("שְׁאָלוּ", 1), ("נִי", 2)], ["H589"], "VqAIPM2, RBSC1", "Preguntadme"), words = ["שְׁאָלוּנִי"]
        let dictionary = ["H589": "אֲנִי", "H7592": "שָׁאַל", "H5221": "נָכָה"]
        XCTAssertEqual(numbers(words, raw, others: ["H7592", "H589"], dictionary: dictionary), [["H7592"]])
        XCTAssertEqual(numbers(words, raw, dictionary: dictionary), [nil], "no Bible has the verb's")
        XCTAssertEqual(numbers(["אֲנִי"], cell([("אֲנִי", 1)], ["H589"], "RFSC1", "yo"), dictionary: dictionary), [["H589"]], "the pronoun by itself")
        // Whatever the pronoun is like: the ךָ of «te hirió» is a letter of נָכָה.
        XCTAssertEqual(numbers(["הַכּוֹתֶךָ"], cell([("הַכּוֹת", 1), ("ךָ", 2)], ["H5221"], "VhNC, RBSM2", "hiriéndote"), dictionary: dictionary), [["H5221"]])
    }

    /// «Emanuel»: one name, which the interlinear writes in two words with the number of the second.
    /// Its own is in the other Bible.
    func testWordsThatAreOneNameTakeTheNumberOfTheName() {
        let raw = cell([("עִמּ", 1), ("ָנוּ", 2), ("אֵל", 3)], ["H410"], "Pw, RBPC1, NPDSMN", "Emanuel"), words = ["עִמָּנוּ", "אֵל"]
        let dictionary = ["H410": "אֵל", "H6005": "עִמָּנוּאֵל", "H7121": "קָרָא"]
        XCTAssertEqual(numbers(words, raw, others: ["H7121", "H6005", "H410"], dictionary: dictionary), [["H6005"], ["H6005"]])
        let tokens = StrongResolve.parseStrongsMapTokens(raw)
        XCTAssertEqual(HebrewText.numbers(at: 1, of: words, in: tokens, others: { ["H6005"] }) { dictionary[$0] }?.script, "עִמָּנוּאֵל")
        XCTAssertEqual(numbers(words, raw, others: ["H7121", "H410"], dictionary: dictionary), [nil, ["H410"]], "no Bible has it")
        XCTAssertEqual(numbers(["אֵל"], cell([("אֵל", 1)], ["H410"], "NPDSMN", "Dios"), others: ["H6005"], dictionary: dictionary), [["H410"]])
    }

    /// The interlinear prints the next word's number for some.
    func testANumberThatIsPlainlyAnotherWords() {
        let raw = cell([("שְׁמַע", 1)], ["H2088"], "VqAISM2", "Escucha") + cell([("זֶה", 2)], ["H2088"], "CR", "esto")
        XCTAssertEqual(numbers(["שְׁמַע", "זֶה"], raw), [nil, ["H2088"]])
        XCTAssertEqual(numbers(["שְׁמַע", "זֶה"], raw, others: ["H8085"]), [["H8085"], ["H2088"]])
        // Hardly a letter of נָתַן is left in תֵּת, and it is that.
        XCTAssertEqual(numbers(["תֵּת"], cell([("תֵּת", 1)], ["H5414"], "VqN")), [["H5414"]])
    }

    /// Nothing but their vowels tells them apart.
    func testOfTwoNumbersWithTheSameLettersItIsTheOneWithItsVowels() {
        let dictionary = ["H5971": "עַם", "H5973": "עִם", "H410": "אֵל", "H3427": "יָשַׁב", "H1004": "בַּיִת"]
        for (word, code) in [("עִמְּ", "H5973"), ("עַמְּ", "H5971"), ("שִׁבְתְּ", "H3427")] {
            let raw = cell([(word, 1), ("ךָ", 2)], ["H410"], "NCcSMC, RBSM2")
            for others in [["H5971", "H5973", "H1004", "H3427"], ["H3427", "H1004", "H5973", "H5971"]] {
                XCTAssertEqual(numbers([word + "ךָ"], raw, others: others, dictionary: dictionary), [[code]], word)
            }
        }
    }

    /// God's name in an English Bible, and the letter over a part of a psalm.
    func testAWordInAVerseOfAnotherLanguageIsTheVerySameOne() {
        let raw = [
            cell([("וַ", 1), ("יְהִי", 2)], ["H1961"], "CC, VqAPSM3", "Y vino"), cell([("דְּבַר", 3)], ["H1697"], "NCcSMC", "palabra de"),
            cell([("בְּ", 4), ("יַד", 5)], ["H3027"], "PB, NCcSFC", "por mano de"), cell([("יְהוָה", 6)], ["H3068"], "NPDSMN", "Jehová"), cell([("יְהוִה", 7)], ["H3069"], "NPDSMN", "Dios"),
        ].joined(separator: " ")
        let words = ["And", "the", "word", "of", "יהוה", "came", "of", "יהוה", "to", "me", "יהוה"]
        XCTAssertFalse(HebrewText.isInHebrew(words))
        XCTAssertTrue(HebrewText.isInHebrew(["יְהִי", "word", "דבר"]))
        XCTAssertEqual(numbers(words, raw), [nil, nil, nil, nil, ["H3068"], nil, nil, ["H3069"], nil, nil, ["H3069"]])
        XCTAssertEqual(numbers(["ב", "Con", "qué", "limpiará", "el", "joven", "ה", "su", "camino"], raw), Array(repeating: nil, count: 9), "it is no word")
    }

    /// Part of a long verse has by chance the letters of a short one.
    func testAVerseIsTheMoreLikeOfTwo() {
        func tokens(_ words: [String]) -> [InterlinearToken] {
            StrongResolve.parseStrongsMapTokens(words.enumerated().map { cell([($1, $0 + 1)], ["H\($0 + 1)"], "NCcSMN") }.joined(separator: " "))
        }
        let short = ["וָאֵרֶא", "וְהִנֵּה", "אִישׁ"], long = tokens(["וַיֹּאמֶר", "אֲרוֹן", "הָאֱלֹהִים", "וְהִנֵּה", "אֲנָשִׁים", "רַבִּים", "יוֹשְׁבִים", "שָׁם"])
        let own = tokens(["וָאֵרָא", "וְהִנֵּה", "אִישׁ"])
        XCTAssertGreaterThan(HebrewText.agreement(short, with: long), 0, "it could be this one")
        XCTAssertLessThan(HebrewText.agreement(short, with: long), 0.7)
        XCTAssertEqual(HebrewText.agreement(short, with: own), 1)
    }

    func testWithoutADictionary() {
        XCTAssertEqual(numbers(Self.bookWords, Self.book, dictionary: [:]), [["H5612"], ["H2896"], ["H1004"], ["H1931", "H9005"]])
        let days = cell([("יָמִים", 1), ("רַבִּים", 2)], ["H3117"], "NCcPMN, NCJPMN")
        XCTAssertEqual(numbers(["יָמִים", "רַבִּים"], days, others: ["H7227"], dictionary: [:]), [nil, nil], "nothing tells whose it is")
    }

    func testAnotherTextHasNone() {
        let other = ["שֻׁלְחָן", "חָדָשׁ", "קָנָה", "אָבִי"], tokens = StrongResolve.parseStrongsMapTokens(Self.book)
        XCTAssertEqual(numbers(other, Self.book), [nil, nil, nil, nil])
        XCTAssertEqual(HebrewText.agreement(other, with: tokens), 0)
        XCTAssertEqual(HebrewText.agreement(Self.bookWords, with: tokens), 1)
        XCTAssertEqual(HebrewText.agreement(["libro", "bueno"], with: tokens), 0, "not in Hebrew")
        XCTAssertEqual(HebrewText.agreement(Self.bookWords, with: []), 0)
        XCTAssertEqual(numbers(Self.bookWords, "libro <num>H5612</num>"), [nil, nil, nil, nil], "one that prints no Hebrew")
        XCTAssertNil(HebrewText.numbers(at: 9, of: Self.bookWords, in: tokens) { _ in nil })
    }

    /// The verses of the chapters of real books, in Hebrew and in Spanish.
    func testWhereAVerseIsThatHasAnotherNumber() {
        let exodus = [22, 25, 22, 31, 23, 30], cases: [(String, here: [Int], there: [Int], [(from: (Int, Int), to: (Int, Int))])] = [
            ("Éxodo", exodus + [29, 28], exodus + [25, 32], [((7, 26), (8, 1)), ((7, 29), (8, 4)), ((8, 1), (8, 5)), ((8, 28), (8, 32))]),
            ("Joel", [20, 27, 5, 21], [20, 32, 21], [((3, 1), (2, 28)), ((3, 5), (2, 32)), ((4, 1), (3, 1)), ((4, 21), (3, 21))]),
            ("Malaquías", [14, 17, 24], [14, 17, 18, 6], [((3, 19), (4, 1)), ((3, 24), (4, 6))]),
            ("a psalm with a title", [6, 12, 9], [6, 12, 8], [((3, 2), (3, 1)), ((3, 9), (3, 8))]),
            ("one whose title is two verses", [6, 21], [6, 19], [((2, 3), (2, 1)), ((2, 21), (2, 19))]),
        ]
        for (book, here, there, verses) in cases {
            func chapters(_ lengths: [Int]) -> [Int: Int] { Dictionary(uniqueKeysWithValues: zip(1..., lengths)) }
            for (from, to) in verses {
                let places = HebrewText.places(of: from.1, in: from.0, here: chapters(here), there: chapters(there))
                XCTAssertTrue(places.contains { $0 == to }, "\(book) \(from): \(places)")
                XCTAssertTrue(places.allSatisfy { 1...(chapters(there)[$0.chapter] ?? 0) ~= $0.verse }, "\(book) \(from): there are none such in \(places)")
            }
        }
        // Without what comes before them, as far from the end: Números 17, Ezequiel 21, Job 41.
        for (here, there, from, to) in [
            ([16: 35, 17: 28], [16: 50, 17: 13], (17, 1), (16, 36)), ([16: 35, 17: 28], [16: 50, 17: 13], (17, 16), (17, 1)),
            ([20: 44, 21: 37], [20: 49, 21: 32], (21, 5), (20, 49)), ([20: 44, 21: 37], [20: 49, 21: 32], (21, 6), (21, 1)), ([41: 26], [41: 34], (41, 1), (41, 9)),
        ] {
            XCTAssertTrue(HebrewText.places(of: from.1, in: from.0, here: here, there: there).contains { $0 == to }, "\(from)")
        }
        XCTAssertTrue(HebrewText.places(of: 3, in: 1, here: [:], there: [:]).isEmpty)
        XCTAssertTrue(HebrewText.places(of: 0, in: 0, here: [1: 3], there: [1: 3]).allSatisfy { $0.chapter == 1 })
    }

    func testWhatIsHebrew() {
        for word in ["בָּרָא", "\u{FB31}ָרָא", "א"] { XCTAssertTrue(HebrewText.isHebrew(word), word) }
        for word in ["", "libro", "λόγος", "ְ", "־"] { XCTAssertFalse(HebrewText.isHebrew(word), word) }
        XCTAssertEqual(HebrewText.letters("מֶלֶךְ"), HebrewText.letters("מלכ"), "a final letter is a letter as any other")
    }
}

/// The same in the modules of a library, and for a tapped word.
@MainActor
final class HebrewBibleTests: XCTestCase {
    private var folder: URL!
    private var store: ModuleStore!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "HebrewBibleTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = ModuleStore()
    }

    override func tearDown() async throws {
        store = nil
        try? FileManager.default.removeItem(at: folder)
    }

    /// `chapters`: the first of Génesis. In `place`, or in this test's own folder.
    private func bible(_ title: String, _ chapters: [[String]], in place: URL? = nil) throws -> ModuleInfo {
        let url = (place ?? folder).appendingPathComponent("\(title) \(UUID().uuidString).bbli"), hasNumbers = chapters.joined().contains { $0.contains("<num>") }
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        try DatabaseQueue(path: url.path).write { d in
            try d.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Version INT, Strong INT)")
            try d.execute(sql: "INSERT INTO Details VALUES (?, ?, 1, ?)", arguments: [title, title, hasNumbers ? 1 : 0])
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            for (c, verses) in chapters.enumerated() {
                for (v, text) in verses.enumerated() { try d.execute(sql: "INSERT INTO Bible VALUES (1, ?, ?, ?)", arguments: [c + 1, v + 1, text]) }
            }
        }
        return ModuleInfo(path: url.path, filename: url.lastPathComponent, title: title, abbreviation: title, kind: .bible, encrypted: false, hasStrongs: hasNumbers, version: 1)
    }

    private func lexicon(_ entries: [(String, String)]) throws -> ModuleInfo {
        let url = folder.appendingPathComponent("Strong \(UUID().uuidString).lexi")
        try DatabaseQueue(path: url.path).write { d in
            try d.execute(sql: "CREATE TABLE Lexicon (Topic TEXT, Definition TEXT)")
            for (code, hebrew) in entries { try d.execute(sql: "INSERT INTO Lexicon VALUES (?, ?)", arguments: [code, "<p>\(hebrew)</p><p>así</p><p>de una raíz: algo, cosa.</p>"]) }
        }
        return ModuleInfo(path: url.path, filename: url.lastPathComponent, title: "Diccionario Strong en español", abbreviation: "", kind: .lexicon, encrypted: false, hasStrongs: true, version: 1)
    }

    private func codes(
        _ words: [String], _ index: Int, of bible: ModuleInfo? = nil, chapter: Int = 1, verse: Int = 1, maps: [ModuleInfo], dictionaries: [ModuleInfo] = []
    ) async throws -> [String]? {
        try await store.resolveHebrewAsync(
            ReadingWord(words: words, index: index), of: bible?.path, book: 1, chapter: chapter, verse: verse, maps: maps, dictionaries: dictionaries
        )?.hits.map(\.strong)
    }

    /// The same verses, divided into chapters in other places, or with a title that is no verse there.
    func test_itsVerseMayHaveAnotherNumber() async throws {
        func only(_ word: String, _ code: String) -> (words: [String], cells: String, code: String) {
            ([word], HebrewTextTests.cell([(word, 1)], [code], "NCcSMN", "algo"), code)
        }
        let verses: [(words: [String], cells: String, code: String)] = [
            only("שִׁיר", "H7892"), (HebrewTextTests.bookWords, HebrewTextTests.book, "H5612"), only("מַיִם", "H4325"), only("אֵשׁ", "H784"), only("גָּדוֹל", "H1419"),
        ]
        for (here, there) in [([5], [5]), ([1, 4], [2, 3]), ([3, 2], [1, 4]), ([2, 1, 2], [2, 3]), ([1, 2, 2], [3, 2])] {
            func divided(_ texts: [String], _ lengths: [Int]) -> [[String]] {
                var rest = texts[...]
                return lengths.map { length in defer { rest = rest.dropFirst(length) }; return Array(rest.prefix(length)) }
            }
            let text = try bible("Biblia hebrea de prueba", divided(verses.map { $0.words.joined(separator: " ") }, here))
            let map = try bible("Interlineal de prueba", divided(verses.map(\.cells), there))
            var next = verses[...]
            for (c, length) in here.enumerated() {
                for v in 1...length {
                    let verse = next.removeFirst(), found = try await codes(verse.words, 0, of: text, chapter: c + 1, verse: v, maps: [map])
                    XCTAssertEqual(found, [verse.code], "\(here) as \(there): \(c + 1):\(v)")
                }
            }
        }

        let text = try bible("Biblia hebrea de prueba", [verses.map { $0.words.joined(separator: " ") }])
        let untitled = try bible("Interlineal de prueba", [verses.dropFirst().map(\.cells)])
        for (v, verse) in verses.enumerated() {
            let found = try await codes(verse.words, 0, of: text, verse: v + 1, maps: [untitled])
            XCTAssertEqual(found, v == 0 ? nil : [verse.code], "the title is in that Bible only")
        }
        let another = try await codes(["שֻׁלְחָן"], 0, of: text, verse: 2, maps: [untitled])
        XCTAssertNil(another, "it has no such verse")
    }

    /// The verse under its number is a longer one, that has the letters of this one by chance.
    func test_theVerseIsTheOneMostLikeIt() async throws {
        func cells(_ words: [(String, String)]) -> String {
            words.enumerated().map { HebrewTextTests.cell([($1.0, $0 + 1)], [$1.1], "NCcSMN", "algo") }.joined(separator: " ")
        }
        let short = [("וָאֵרֶא", "H7200"), ("וְהִנֵּה", "H2009"), ("אִישׁ", "H376")]
        let long = [("אֲרוֹן", "H727"), ("הָאֱלֹהִים", "H430"), ("וְהִנֵּה", "H2009"), ("אֲנָשִׁים", "H582"), ("רַבִּים", "H7227"), ("יוֹשְׁבִים", "H3427"), ("שָׁם", "H8033")]
        let map = try bible("Interlineal de prueba", [["", cells(short), cells(long)], [cells([("עוֹד", "H5750")])]])
        let text = try bible("Biblia hebrea de prueba", [["", "", short.map(\.0).joined(separator: " ")]])
        for (index, word) in short.enumerated() {
            let found = try await codes(short.map(\.0), index, of: text, verse: 3, maps: [map])
            XCTAssertEqual(found, [word.1], word.0)
        }
    }

    /// One that has the pronunciation only says nothing of whose a number is, and the next is asked.
    func test_aDictionaryWithoutHebrewIsPassedOver() async throws {
        let map = try bible("Interlineal de prueba", [[HebrewTextTests.book]]), latin = try lexicon([("H5612", "sefer"), ("H2896", "tob"), ("H1004", "bayit")])
        for dictionaries in [[latin], [latin, try lexicon([("H5612", "סֵפֶר"), ("H2896", "טוֹב"), ("H1004", "בַּיִת")])]] {
            for (index, code) in ["H5612", "H2896", "H1004"].enumerated() {
                let found = try await codes(HebrewTextTests.bookWords, index, maps: [map], dictionaries: dictionaries)
                XCTAssertEqual(found, [code], "\(dictionaries.count)")
            }
        }
    }

    func test_aWordThatSharesItsNumber_isFoundAmongThoseOfTheOtherBible() async throws {
        let days = HebrewTextTests.cell([("יָמִים", 1), ("רַבִּים", 2)], ["H3117"], "NCcPMN, NCJPMN", "mucho tiempo")
        let map = try bible("Interlineal de prueba", [[days]])
        let strong = try lexicon([("H3117", "יוֹם"), ("H7227", "רַב")]), words = ["יָמִים", "רַבִּים"]
        // The other way of writing them has no word for the second: «te envío, H595 RFSC1, VqAvSM-S H7971».
        for text in ["muchos <num>H7227</num> días <num>H3117</num>", "mucho tiempo, <num>H3117</num> NCcPMN, NCJPMN <num>H7227</num> C"] {
            let tagged = try bible("Reina Valera de prueba con números Strong", [[text]])
            for (index, code) in ["H3117", "H7227"].enumerated() {
                let found = try await codes(words, index, maps: [map, tagged], dictionaries: [strong])
                XCTAssertEqual(found, [code], "\(words[index]) in \(text)")
            }
            let alone = try await codes(words, 1, maps: [tagged], dictionaries: [strong])
            XCTAssertNil(alone, "without an interlinear nothing has the Hebrew")
        }
    }

    /// Tapped in the Bible in Hebrew: its number opens, over the word as it was tapped.
    func test_aTappedWord_opensItsNumber() async throws {
        let putBack = Self.settingsKept(), suite = "HebrewBibleTests \(UUID().uuidString)"
        addTeardownBlock { @MainActor in putBack() }
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let text = try bible("Biblia hebrea de prueba", [[HebrewTextTests.bookWords.joined(separator: " ") + "׃"]], in: store.modulesDirectory)
        let map = try bible("Interlineal de prueba", [[HebrewTextTests.book]], in: store.modulesDirectory)
        await store.rescan()
        let paths = store.modules(of: .bible).map(\.path)
        XCTAssertTrue(paths.contains(text.path) && paths.contains(map.path))

        let session = StudySession(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        session.store = store
        session.setActiveModule(path: text.path, kind: .bible)
        session.activeInterlinearPath = map.path
        session.goTo(book: 1, chapter: 1, verse: 1)
        await session.reloadChapter()
        session.ensureTokensForSelectedVerse()
        let words = session.selectedVerseTokens.filter(\.isTappableWord)
        XCTAssertEqual(words.map(\.text), HebrewTextTests.bookWords)
        for (word, (codes, hebrew)) in zip(words, [(["H5612"], "סֵּפֶר"), (["H2896"], "טּוֹב"), (["H1004"], "בַּיִת"), (["H1931", "H9005"], "לֹו")]) {
            session.tapWord(word, verseNumber: 1)
            let end = Date().addingTimeInterval(10)
            while session.isResolvingStrongs || session.isLoadingLexicon, Date() < end { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(session.strongHits.map(\.strong), codes, word.text)
            XCTAssertEqual(session.strongCode, codes[0], word.text)
            XCTAssertEqual(session.selectedWord, word.text)
            XCTAssertNil(session.wordLink, "its own number: there is nothing to explain")
            XCTAssertEqual(session.strongHits.first?.spanish, word.text)
            XCTAssertNil(session.lexiconStudyContext.spanishWord, "«\(word.text)» is not Spanish")
            // (Where a lexicon is installed, it is written as there.)
            if store.modules(of: .lexicon).isEmpty { XCTAssertEqual(session.strongHits.first?.greek, hebrew, word.text) }
        }
        session.lexiconEntry = DictEntry(topic: "H1004", plain: "una casa.", html: "", glosses: ["casa", "hogar"])
        XCTAssertEqual(session.lexiconStudyContext.spanishWord, "casa", "the dictionary's")
    }
}
