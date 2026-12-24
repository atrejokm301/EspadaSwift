import GRDB
import UIKit
import XCTest
@testable import Espada

/// The numbers of a Bible that has none, worked out from one that has them. All verses here are
/// invented: a dozen words, each with a number of its own.
final class WordNumbersTests: XCTestCase {
    fileprivate static let words = ["barco", "nube", "jardín", "puente", "reloj", "viento", "camisa", "ventana", "tijera", "zapato", "lluvia", "cuchara"]
    fileprivate static func code(_ i: Int) -> String { "H\(101 + i)" }

    /// Verse `k`: four of the words. In one of three the numbers stand in another order.
    fileprivate static func picks(_ k: Int) -> [Int] {
        let first = (k * 5) % words.count, step = [1, 5, 7, 11][(k / words.count) % 4]
        return (0..<4).map { (first + $0 * step) % words.count }
    }

    fileprivate static func verse(_ k: Int) -> (words: [String], numbers: [String]) {
        let p = picks(k)
        return (p.flatMap { ["el", words[$0]] }, (k % 3 == 0 ? [p[1], p[0], p[2], p[3]] : p).map(code))
    }

    fileprivate static let count = 96
    private static let learned = WordNumbers(verses: (0..<count).map(verse))

    // MARK: - What a word stands for

    func testAWordGetsTheNumberItStandsForInTheRestOfTheBible() throws {
        for k in 0..<Self.count {
            let (words, numbers) = Self.verse(k)
            for (at, pick) in Self.picks(k).enumerated() {
                let found = try XCTUnwrap(Self.learned.number(at: 2 * at + 1, in: words, numbers: numbers), "\(words) \(at)")
                XCTAssertEqual(found.code, Self.code(pick), "\(words) \(at)")
                let times = (0..<Self.count).count { Self.picks($0).contains(pick) }
                XCTAssertEqual(Double(found.places), Double(times), accuracy: 2, "in how many places")
            }
        }
    }

    func testASmallWordGetsNone() {
        let (words, numbers) = Self.verse(0)
        XCTAssertNil(Self.learned.number(at: 0, in: words, numbers: numbers))
    }

    func testNoneWhereTheVerseLacksItsNumber() {
        let p = Self.picks(0), (words, _) = Self.verse(0)
        XCTAssertNil(Self.learned.number(at: 1, in: words, numbers: [p[1], p[2], p[3]].map(Self.code)))
        XCTAssertNil(Self.learned.number(at: 1, in: words, numbers: []))
    }

    func testNoneForAWordNeverMetOrOutsideTheVerse() {
        let (words, numbers) = Self.verse(0)
        XCTAssertNil(Self.learned.number(at: 0, in: ["paraguas"] + words, numbers: numbers))
        XCTAssertNil(Self.learned.number(at: words.count, in: words, numbers: numbers))
        XCTAssertNil(Self.learned.number(at: -1, in: words, numbers: numbers))
    }

    func testNoneWhereTwoNumbersFitAlike() {
        // «trueno» always stands where both are: nothing tells which of them it is.
        let odd = (0..<8).map { _ in (words: ["trueno"], numbers: ["H201", "H202"]) }
        let table = WordNumbers(verses: (0..<Self.count).map(Self.verse) + odd)
        XCTAssertNil(table.number(at: 0, in: ["trueno"], numbers: ["H201", "H202"]))
        XCTAssertEqual(table.number(at: 0, in: ["trueno"], numbers: ["H201"])?.code, "H201", "alone in the verse it is plain")
    }

    func testNoneWhereAnotherWordOfTheVerseHasTheBetterClaim() {
        // «grande» only ever stands beside «barco», which is said in many a verse without it.
        let ship = (0..<4).map { _ in (words: ["barco", "grande"], numbers: [Self.code(0)]) }
        let table = WordNumbers(verses: (0..<Self.count).map(Self.verse) + ship)
        XCTAssertNil(table.number(at: 1, in: ["barco", "grande"], numbers: [Self.code(0)]))
        XCTAssertEqual(table.number(at: 0, in: ["barco", "grande"], numbers: [Self.code(0)])?.code, Self.code(0))
    }

    func testNoneFromTooFewPlaces() {
        func answer(_ places: Int) -> String? {
            let verses = (0..<places).map { _ in (words: ["trueno"], numbers: ["H201"]) }
            return WordNumbers(verses: verses).number(at: 0, in: ["trueno"], numbers: ["H201"])?.code
        }
        XCTAssertNil(answer(1))
        XCTAssertNil(answer(2))
        XCTAssertEqual(answer(4), "H201")
    }

    func testTheNumberOfASmallWordIsNoAnswer() {
        // H413 is אֶל, «a»: whatever meets it, it is not what a word that says something stands for.
        let to = (0..<6).map { _ in (words: ["trueno"], numbers: ["H413"]) }
        XCTAssertNil(WordNumbers(verses: to).number(at: 0, in: ["trueno"], numbers: ["H413"]))
    }

    /// A map of the verse has another number for the word.
    func testWhereAMapIsWrongAndWhereItKnowsBetter() {
        let (words, numbers) = Self.verse(1), its = Self.code(Self.picks(1)[0]), another = Self.code(Self.picks(1)[1])
        func answer(_ codes: String..., isTheWord: Bool) -> String? {
            Self.learned.number(at: 1, in: words, numbers: numbers, against: .init(codes: codes, isTheWord: isTheWord))?.code
        }
        XCTAssertEqual(answer(another, isTheWord: true), its, "that is the number of the next word")
        XCTAssertEqual(answer("H900", isTheWord: false), its, "it only has a word like it")
        XCTAssertNil(answer("H900", isTheWord: true), "it has that very word, and no other can have its number")
        for isTheWord in [true, false] { XCTAssertNil(answer("H900", its, isTheWord: isTheWord), "it has the right one") }
    }

    func testTwoNumbersOfOneWordAreNoContradiction() {
        let go = (0..<6).map { _ in (words: ["trueno"], numbers: ["H3212"]) }
        let table = WordNumbers(verses: (0..<Self.count).map(Self.verse) + go)
        func answer(_ code: String) -> String? {
            table.number(at: 0, in: ["trueno"], numbers: ["H3212"], against: .init(codes: [code], isTheWord: false))?.code
        }
        XCTAssertEqual(answer("H900"), "H3212")
        XCTAssertNil(answer("H1980"), "«ir» is the one here and the other there")
    }

    func testTheSameBibleGivesTheSameTable() {
        XCTAssertEqual(WordNumbers(verses: (0..<Self.count).map(Self.verse)).entries, Self.learned.entries)
    }

    func testItIsTheSameAfterSaving() throws {
        let saved = try JSONDecoder().decode(WordNumbers.self, from: JSONEncoder().encode(Self.learned))
        XCTAssertEqual(saved.entries, Self.learned.entries)
    }

    // MARK: - Words

    func testFormsOfOneWordShareAKey() {
        XCTAssertEqual(WordNumbers.key("Dichosos"), WordNumbers.key("dichosa"))
        XCTAssertEqual(WordNumbers.key("Jardín"), "jardin")
        XCTAssertNotEqual(WordNumbers.key("ventana"), WordNumbers.key("viento"))
    }

    func testSmallWordsHaveNoKeyButThoseThatEnglishNeedsDo() {
        for small in ["de", "Para", "él", "the", "And", "", "'"] { XCTAssertNil(WordNumbers.key(small), small) }
        for word in ["sea", "Son", "sin", "fe"] { XCTAssertNotNil(WordNumbers.key(word), word) }
    }

    /// The words of a Hebrew or Greek Bible are the original, and translate nothing.
    func testAWordOfTheOriginalHasNoKey() {
        for word in ["בָּרָ֣א", "\u{FB31}ָרָא", "אֵת", "λόγος", "Ἐν", "ᾧ"] { XCTAssertNil(WordNumbers.key(word), word) }
        for word in ["Élie", "ñandú", "Über", "слово"] { XCTAssertNotNil(WordNumbers.key(word), word) }
    }

    func testAQuotationMarkOrAPossessiveIsNoPartOfAWord() {
        XCTAssertEqual(WordNumbers.key("'Barco"), "barco")
        XCTAssertEqual(WordNumbers.key("ship's"), WordNumbers.key("ship"))
        XCTAssertEqual(WordNumbers.key("ship’s"), WordNumbers.key("ship"))
        XCTAssertNil(WordNumbers.key("'the"))
        for none in ["", " ", "\u{A0}", ".", "—", "«", "’", "בָּרָא", "λόγος", "Ἐν"] { XCTAssertNil(WordNumbers.key(none), none) }
        XCTAssertEqual(WordNumbers.key("40"), "40")
    }

    /// «l'homme» and «l'Éternel» are two words, and not one that is «l».
    func testAnArticleWrittenOnToAWordIsNoPartOfIt() {
        for (written, word) in [("l'homme", "homme"), ("L’Éternel", "Éternel"), ("d'Israël", "Israël"), ("dell'uomo", "uomo"), ("l'home", "home")] {
            XCTAssertEqual(WordNumbers.key(written), WordNumbers.key(word), written)
        }
    }

    // MARK: - Raw verses

    private func numbers(_ raw: String, _ book: Int = 1, _ chapter: Int = 1, _ verse: Int = 1) -> [String] {
        WordNumbers.numbers(in: raw, book: book, chapter: chapter, verse: verse)
    }

    func testTheNumbersOfAVerseStandInItsOrder() {
        XCTAssertEqual(
            numbers("El barco <num>H0101</num> vio <sup><num>H7200</num></sup> la <blu>nube</blu> <num>G26</num>"),
            ["H101", "H7200", "G26"]
        )
        XCTAssertEqual(numbers("barco <num>G1722 G2127</num> nube <num>H 3068</num>"), ["G1722", "G2127", "H3068"], "several in one tag, and a space")
        XCTAssertEqual(numbers("El barco vio la nube"), [])
        XCTAssertEqual(numbers("<num>12</num> <num></num> <num"), [])
    }

    func testANumberPrintedForAnotherIsPutRight() {
        XCTAssertEqual(numbers("silla <num>H3676</num> siete <num>H7659</num>"), ["H3678", "H7651"])
        XCTAssertEqual(numbers("siete <num>H7659</num>", 1, 4, 15), ["H7659"], "but not in a verse where it is right")
    }

    func testTheWordsOfAVerseWithoutItsMarkup() {
        let plain = ["El", "barco", "vio", "la", "nube"]
        XCTAssertEqual(WordNumbers.words(in: "El barco vio la nube."), plain)
        XCTAssertEqual(WordNumbers.words(in: "<i>El</i> barco vio <red>la nube</red>."), plain)
        XCTAssertEqual(WordNumbers.words(in: #"El barco vio \lquote la nube.\rquote "#), plain)
    }

    // MARK: - Whole Bibles, and what is kept

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "WordNumbersTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    /// (What it finds of the numbered editions of these Bibles is not left in the app's settings.)
    private func keeper(
        _ kept: URL, learn: @escaping @Sendable (String, String) -> WordNumbers? = { WordNumbers(reading: $0, map: $1) }
    ) -> WordNumbersStore {
        let suite = "WordNumbersTests \(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return WordNumbersStore(folder: kept, twins: TaggedTwinResolver(defaults: UserDefaults(suiteName: suite)!), learn: learn)
    }

    /// The invented verses as a module: Genesis from chapter 1 on, twenty to a chapter.
    private func makeBible(_ name: String, numbers: Bool, verses: Int = count) throws -> String {
        let path = folder.appending(path: name).path
        try? FileManager.default.removeItem(atPath: path)
        try DatabaseQueue(path: path).write { db in
            try db.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            for k in 0..<verses {
                let verse = Self.verse(k)
                let text = numbers ? verse.numbers.map { "palabra <num>\($0)</num>" }.joined(separator: " ") : verse.words.joined(separator: " ")
                try db.execute(sql: "INSERT INTO Bible VALUES (1, ?, ?, ?)", arguments: [k / 20 + 1, k % 20 + 1, text])
            }
        }
        return path
    }

    func testTwoModulesGiveWhatTheirVersesGive() throws {
        let reading = try makeBible("Lectura.bbli", numbers: false), map = try makeBible("RVR1960+.bbli", numbers: true)
        XCTAssertEqual(WordNumbers(reading: reading, map: map)?.entries, Self.learned.entries)
        XCTAssertNil(WordNumbers(reading: folder.appending(path: "no está.bbli").path, map: map))
    }

    func testATableIsLearnedOnceAndReadFromItsFileAfterThat() async throws {
        let reading = try makeBible("Lectura.bbli", numbers: false), map = try makeBible("RVR1960+.bbli", numbers: true)
        let kept = folder.appending(path: "Numeros"), store = keeper(kept)
        XCTAssertNil(store.ready(reading: reading, map: map), "nothing yet")

        async let first = store.table(reading: reading, map: map), second = store.table(reading: reading, map: map)
        let (one, two) = await (first, second)
        XCTAssertNotNil(one)
        XCTAssertTrue(one === two, "asked for twice, learned once")
        XCTAssertTrue(store.ready(reading: reading, map: map) === one)

        // A mark in the file shows that the next launch reads it, and does not learn again.
        let file = kept.appending(path: "Lectura.bbli.json")
        let text = try XCTUnwrap(String(data: Data(contentsOf: file), encoding: .utf8))
        try text.replacingOccurrences(of: "\"barco\"", with: "\"marca\"").write(to: file, atomically: true, encoding: .utf8)
        let next = await keeper(kept).table(reading: reading, map: map)
        XCTAssertNotNil(next?.entries["marca"])
    }

    /// They were in an `NSCache`, which forgets all when the app is left.
    @MainActor
    func testTheTablesOfTheBiblesReadLastStay() async throws {
        let map = try makeBible("RVR1960+.bbli", numbers: true), store = keeper(folder.appending(path: "Numeros"))
        let readings = try (1...5).map { try makeBible("Lectura \($0).bbli", numbers: false) }
        for reading in readings { _ = await store.table(reading: reading, map: map) }
        func ready() -> [Int] { readings.indices.filter { store.ready(reading: readings[$0], map: map) != nil } }
        XCTAssertEqual(ready(), [1, 2, 3, 4])
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: UIApplication.shared)
        XCTAssertEqual(ready(), [1, 2, 3, 4])
        XCTAssertNotNil(store.ready(reading: readings[2], map: map), "asked for last")
        store.shrink(to: 1)
        XCTAssertEqual(ready(), [2])
    }

    func testAReplacedModuleOrADamagedFileIsLearnedAgain() async throws {
        let reading = try makeBible("Lectura.bbli", numbers: false, verses: 40), map = try makeBible("RVR1960+.bbli", numbers: true)
        let kept = folder.appending(path: "Numeros"), file = kept.appending(path: "Lectura.bbli.json")
        let few = await keeper(kept).table(reading: reading, map: map)
        XCTAssertNotEqual(few?.entries, Self.learned.entries)

        try Data("no es json".utf8).write(to: file)
        let again = await keeper(kept).table(reading: reading, map: map)
        XCTAssertEqual(again?.entries, few?.entries, "a file that cannot be read is no answer")

        _ = try makeBible("Lectura.bbli", numbers: false)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: reading)
        let whole = await keeper(kept).table(reading: reading, map: map)
        XCTAssertEqual(whole?.entries, Self.learned.entries, "the new edition's, not the kept one's")
    }

    func testAModuleThatCannotBeReadGivesNone() async throws {
        let map = try makeBible("RVR1960+.bbli", numbers: true), store = keeper(folder.appending(path: "Numeros"))
        let none = await store.table(reading: folder.appending(path: "no está.bbli").path, map: map)
        XCTAssertNil(none)
    }

    func testATappedWordOfAVerse() async throws {
        let reading = try makeBible("Lectura.bbli", numbers: false), map = try makeBible("RVR1960+.bbli", numbers: true)
        let tagged = module("RVR1960+.bbli", "Reina Valera 1960 con números Strong", path: map)
        let store = keeper(folder.appending(path: "Numeros")), words = Self.verse(25).words
        // Verse 25 of the invented ones is 2:6. A small word does not have the table learned.
        let first = await store.number(at: 0, in: words, of: reading, book: 1, chapter: 2, verse: 6, among: [tagged])
        XCTAssertNil(first)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "Numeros").path))
        // The first tap sees to it, and waits for it.
        let found = await store.number(at: 1, in: words, of: reading, book: 1, chapter: 2, verse: 6, among: [tagged])
        XCTAssertEqual(found?.code, Self.code(Self.picks(25)[0]))
        XCTAssertEqual(found?.map.path, map)
        let small = await store.number(at: 0, in: words, of: reading, book: 1, chapter: 2, verse: 6, among: [tagged])
        XCTAssertNil(small)
        let missing = await store.number(at: 1, in: words, of: reading, book: 1, chapter: 50, verse: 1, among: [tagged])
        XCTAssertNil(missing, "a verse that the map does not have")
        let itself = await store.number(at: 1, in: words, of: map, book: 1, chapter: 2, verse: 6, among: [tagged])
        XCTAssertNil(itself, "a Bible with numbers is not asked about itself")
        let without = await store.number(at: 1, in: words, of: reading, book: 1, chapter: 2, verse: 6, among: [])
        XCTAssertNil(without)
    }

    /// One that a map has is not kept waiting for the table, but the next word has it.
    func testAWordWithANumberDoesNotWait() async throws {
        let reading = try makeBible("Lectura.bbli", numbers: false), map = try makeBible("RVR1960+.bbli", numbers: true)
        let tagged = module("RVR1960+.bbli", "Reina Valera 1960 con números Strong", path: map), words = Self.verse(25).words, picks = Self.picks(25)
        let store = keeper(folder.appending(path: "Numeros")), anothers = WordNumbers.Match(codes: [Self.code(picks[1])], isTheWord: true)
        func number() async -> String? { await store.number(at: 1, in: words, of: reading, book: 1, chapter: 2, verse: 6, among: [tagged], against: anothers)?.code }
        let first = await number()
        XCTAssertNil(first)
        for _ in 0..<200 where store.ready(reading: reading, map: map) == nil { try await Task.sleep(for: .milliseconds(50)) }
        let next = await number()
        XCTAssertEqual(next, Self.code(picks[0]))
    }

    /// It has the table as soon as it is learned, and meanwhile does something else; and it gives up when
    /// the next one comes, or where there is nothing to learn.
    func testATapWaitsForTheBibleAndNoLonger() async throws {
        let reading = try makeBible("Lectura.bbli", numbers: false), map = try makeBible("RVR1960+.bbli", numbers: true)
        let tagged = module("RVR1960+.bbli", "Reina Valera 1960 con números Strong", path: map), words = Self.verse(25).words
        let numeros = folder.appending(path: "Numeros"), learning = expectation(description: "being learned"), learned = DispatchSemaphore(value: 0)
        let slow = keeper(numeros) { reading, map in
            learning.fulfill()
            learned.wait()
            return WordNumbers(reading: reading, map: map)
        }
        let waits = Counter()
        @Sendable func tap(_ store: WordNumbersStore) async -> WordNumbersStore.Found? {
            await store.number(at: 1, in: words, of: reading, book: 1, chapter: 2, verse: 6, among: [tagged]) { await waits.add() }
        }
        // The next tap comes while it is being learned.
        let left = Task { await tap(slow) }
        await fulfillment(of: [learning], timeout: 10)
        let ended = expectation(description: "ended")
        Task { let none = await left.value; XCTAssertNil(none); ended.fulfill() }
        left.cancel()
        await fulfillment(of: [ended], timeout: 10)
        XCTAssertNil(slow.ready(reading: reading, map: map), "it did not wait for that")

        // That one waits for the same learning.
        async let found = tap(slow)
        for _ in 0..<1000 where await waits.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        learned.signal()
        let code = await found?.code
        XCTAssertEqual(code, Self.code(Self.picks(25)[0]))
        let again = await tap(slow), count = await waits.count
        XCTAssertEqual(again?.code, code)
        XCTAssertEqual(count, 2, "nothing is waited for any more")

        let none = await tap(keeper(folder.appending(path: "Otros")) { _, _ in nil })
        XCTAssertNil(none)
    }

    private actor Counter {
        var count = 0
        func add() { count += 1 }
    }

    /// The folder does not grow with every Bible that is opened once.
    func testItKeepsTheFilesOfTheBiblesReadLast() async throws {
        let numeros = folder.appending(path: "Numeros"), map = try makeBible("RVR1960+.bbli", numbers: true)
        let first = try makeBible("Primera.bbli", numbers: false), last = try makeBible("Otra.bbli", numbers: false)
        _ = await keeper(numeros).table(reading: first, map: map)
        func age(_ file: URL, _ hours: Double) throws {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600 * hours)], ofItemAtPath: file.path)
        }
        for i in 1...WordNumbersStore.filesKept {
            let file = numeros.appending(path: "vieja \(i).json")
            try Data("{}".utf8).write(to: file)
            try age(file, Double(i))
        }
        // Read a day ago; and again now, from its file.
        try age(numeros.appending(path: "Primera.bbli.json"), 24)
        _ = await keeper(numeros).table(reading: first, map: map)
        _ = await keeper(numeros).table(reading: last, map: map)
        let kept = Set(try FileManager.default.contentsOfDirectory(atPath: numeros.path))
        XCTAssertEqual(kept, Set(["Primera.bbli.json", "Otra.bbli.json"] + (1...WordNumbersStore.filesKept - 2).map { "vieja \($0).json" }))
    }

    /// The Bible that is stayed at: not one only leafed past, nor one that has numbers itself, nor any
    /// where no Bible has them.
    func testOpeningABibleGetsItsTableReady() async throws {
        let first = try makeBible("Primera.bbli", numbers: false), reading = try makeBible("Lectura.bbli", numbers: false)
        let map = try makeBible("RVR1960+.bbli", numbers: true), other = try makeBible("LBLA+.bbli", numbers: true)
        let tagged = module("RVR1960+.bbli", "Reina Valera 1960 con números Strong", path: map)
        let both = [tagged, module("LBLA+.bbli", "La Biblia de las Américas con números Strong", path: other)]
        let kept = folder.appending(path: "Numeros"), store = keeper(kept)
        store.prepare(first, among: [tagged])
        store.prepare(reading, among: [tagged])
        for _ in 0..<200 where store.ready(reading: reading, map: map) == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(store.ready(reading: reading, map: map)?.entries, Self.learned.entries)

        for (path, modules) in [(other, both), (first, [])] {
            store.prepare(path, among: modules)
            // (It starts after 0.7 s, and these are learned in a few hundredths.)
            try await Task.sleep(for: .milliseconds(1500))
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: kept.path), ["Lectura.bbli.json"])
    }

    // MARK: - Which Bible has the numbers

    private func module(_ filename: String, _ title: String, _ abbreviation: String = "", path: String? = nil, numbers: Bool = true) -> ModuleInfo {
        ModuleInfo(path: path ?? "/\(filename)", filename: filename, title: title, abbreviation: abbreviation, kind: .bible, encrypted: false, hasStrongs: numbers, version: 1)
    }

    func testTheReinaValeraComesBeforeTheInterlinear() {
        let interlinear = module("00Interlineal-iRV 1960+.bbli", "Reina Valera 1960 interlineal inversa con números Strong")
        let tagged = module("01RVR1960+.bbli", "Reina Valera 1960 con números Strong")
        let greek = module("Westcott-Hort.bbli", "Westcott-Hort con números Strong"), plain = module("NVI.bbli", "Nueva Versión Internacional", numbers: false)
        let other = module("RV1909+.bbli", "Reina Valera 1909 con números Strong")
        func map(_ modules: [ModuleInfo], _ styles: [String: NumberStyle] = [:]) -> String? { WordNumbersStore.map(among: modules) { styles[$0.path] ?? .plain }?.filename }
        XCTAssertEqual(map([interlinear, greek, tagged, plain]), tagged.filename)
        XCTAssertEqual(map([interlinear, plain]), interlinear.filename)
        XCTAssertNil(map([plain]))
        // One that cannot be read is none.
        XCTAssertEqual(map([interlinear, greek, tagged, plain], [tagged.path: .none]), interlinear.filename)
        XCTAssertNil(map([interlinear, plain], [interlinear.path: .none]))
        // One with its numbers too late gives way to another Reina-Valera, and to nothing else.
        XCTAssertEqual(StrongResolve.rankedInterlinearModules([other, tagged]).first?.path, tagged.path)
        XCTAssertEqual(map([interlinear, tagged, other], [tagged.path: .late]), other.filename)
        XCTAssertEqual(map([interlinear, tagged], [tagged.path: .late]), tagged.filename)
        // Which is opened to see how it writes them is the first, and no more of them than needed.
        var opened: [String] = []
        _ = WordNumbersStore.map(among: [interlinear, greek, tagged, other, plain]) { opened.append($0.filename); return .plain }
        XCTAssertEqual(opened, [tagged.filename])
    }

    /// The four verses looked at are of Génesis, los Salmos, Juan and Apocalipsis: one is enough.
    func testHowABibleWritesItsNumbers() async throws {
        func style(_ verse: String) async throws -> NumberStyle {
            let bible = try makeBible("\(UUID().uuidString).bbli", numbers: false, verses: 1)
            try await DatabaseQueue(path: bible).write { try $0.execute(sql: "UPDATE Bible SET Book = 43, Chapter = 3, Verse = 16, Scripture = ?", arguments: [verse]) }
            return NumberStyle.of(bible)
        }
        var found = try await style("Porque de tal manera <num>G3779</num> amó <num>G25</num> Dios <num>G2316</num> al mundo.")
        XCTAssertEqual(found, .plain)
        found = try await style("Porque <num>G1063</num> C de tal manera <num>G3779</num> ADV Dios <num>G2316</num> N-NSM amó <num>G25</num> VAAI3S al mundo.")
        XCTAssertEqual(found, .late)
        found = try await style("<grk>Οὕτω1</grk> Houtô <num>G3779</num> B <blu>de tal manera</blu> <grk>ἠγάπησεν3</grk> êgapêsen <num>G25</num> VAAI3S <blu>amó</blu>")
        XCTAssertEqual(found, .plain, "an interlinear has its words in tags")
        found = try await style("Porque de tal manera G3779 amó G25 Dios G2316 al mundo.")
        XCTAssertEqual(found, .none)
        XCTAssertEqual(NumberStyle.of(folder.path + "/no hay.bbli"), .none)
        // A better file in the place of one that could not be read is looked at.
        let bible = try makeBible("RVR1960+.bbli", numbers: false)
        XCTAssertEqual(NumberStyle.of(bible), .none)
        _ = try makeBible("RVR1960+.bbli", numbers: true)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: bible)
        XCTAssertEqual(NumberStyle.of(bible), .plain)
        // And one whose verses could not be read just then, the same file still.
        let busy = try makeBible("Ocupada.bbli", numbers: true), date = Date.now.addingTimeInterval(-60)
        for (from, to, style) in [("Scripture", "Otra", NumberStyle.none), ("Otra", "Scripture", .plain)] {
            try await DatabaseQueue(path: busy).write { try $0.execute(sql: "ALTER TABLE Bible RENAME COLUMN \(from) TO \(to)") }
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: busy)
            XCTAssertEqual(NumberStyle.of(busy), style)
        }
    }

    /// The «RV 1960+» has its numbers as plain text, and comes first by its name: no Bible got any.
    func testItLearnsFromABibleWhoseNumbersCanBeRead() async throws {
        let names = ["Santa Biblia Reina Valera 1960 con numeros strong.bbli", "01RVR1960+.bbli"]
        let text = try makeBible(names[0], numbers: false), tagged = try makeBible(names[1], numbers: true)
        try await DatabaseQueue(path: text).write { try $0.execute(sql: "UPDATE Bible SET Scripture = 'En el principio H7225 creó H1254 Dios. H430'") }
        let first = module(names[0], "Santa Biblia Reina Valera 1960 con números Strong", "RV 1960+", path: text)
        let second = module(names[1], "Reina Valera Revision 1960 con Strong y Morfología", "RVR1960+", path: tagged)
        XCTAssertEqual(StrongResolve.rankedInterlinearModules([first, second]).map(\.filename), [first.filename, second.filename])
        let reading = try makeBible("Lectura.bbli", numbers: false), store = keeper(folder.appending(path: "Numeros"))
        store.prepare(reading, among: [first, second])
        for _ in 0..<200 where store.ready(reading: reading, map: tagged) == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(store.ready(reading: reading, map: tagged)?.entries, Self.learned.entries)
    }
}

/// A word tapped in a Bible that has no numbers and is worded in its own way: no map of the verse has it.
@MainActor
final class DeducedNumberTests: XCTestCase {
    private var store: ModuleStore?
    private var settings: UserDefaults?
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "DeducedNumberTests-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        (store, settings) = (nil, nil)
        try? FileManager.default.removeItem(at: folder)
    }

    /// The invented verses, Génesis from chapter 1 on, twenty to a chapter; gone again after the test.
    private func bible(_ name: String, _ store: ModuleStore, _ verse: (Int) -> String) throws -> String {
        let url = store.modulesDirectory.appendingPathComponent("\(name) \(UUID().uuidString).bbli")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        try DatabaseQueue(path: url.path).write { d in
            try d.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Version INT, Strong INT)")
            try d.execute(sql: "INSERT INTO Details VALUES (?, ?, 1, ?)", arguments: [name, name, verse(0).contains("<num>") ? 1 : 0])
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            for k in 0..<WordNumbersTests.count {
                try d.execute(sql: "INSERT INTO Bible VALUES (1, ?, ?, ?)", arguments: [k / 20 + 1, k % 20 + 1, verse(k)])
            }
        }
        return url.lastPathComponent
    }

    /// The Bibles that were to be learned from. Each is, once the door is open.
    private final class Learning: @unchecked Sendable {
        private let lock = NSLock(), door = DispatchSemaphore(value: 0)
        private var names: [String] = []
        var asked: [String] { lock.withLock { names } }

        func open() { door.signal() }

        func callAsFunction(_ reading: String, _ map: String) -> WordNumbers? {
            lock.withLock { names.append((reading as NSString).lastPathComponent) }
            door.wait()
            door.signal() // for the next
            return WordNumbers(reading: reading, map: map)
        }
    }

    private func until(_ what: String, _ isSo: () -> Bool) async throws {
        let end = Date().addingTimeInterval(10)
        while !isSo(), Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(isSo(), what)
    }

    private func numbers(
        _ kept: String = "Numeros", learn: @escaping @Sendable (String, String) -> WordNumbers? = { WordNumbers(reading: $0, map: $1) }
    ) -> WordNumbersStore {
        let suite = "DeducedNumberTests \(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return WordNumbersStore(folder: folder.appending(path: kept), twins: TaggedTwinResolver(defaults: UserDefaults(suiteName: suite)!), learn: learn)
    }

    private func dictionary(of topics: [String]) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Prueba.dcti")
        try DatabaseQueue(path: url.path).write { d in
            try d.execute(sql: "CREATE TABLE Dictionary (Topic TEXT, Definition TEXT)")
            for topic in topics { try d.execute(sql: "INSERT INTO Dictionary VALUES (?, ?)", arguments: [topic, "<p>Artículo de \(topic).</p>"]) }
        }
        return url
    }

    private func settle(_ session: StudySession, _ what: String) async throws {
        let end = Date().addingTimeInterval(10)
        var still = 0
        while still < 8, Date() < end {
            try await Task.sleep(for: .milliseconds(20))
            still = session.isResolvingStrongs || session.isLoadingLexicon || session.isLoadingDictionary ? 0 : still + 1
        }
        XCTAssertEqual(still, 8, "\(what): still loading")
    }

    private func tap(_ word: String, in session: StudySession, settles: Bool = true) async throws {
        session.ensureTokensForSelectedVerse()
        session.tapWord(try XCTUnwrap(session.selectedVerseTokens.first { $0.text == word }, word), verseNumber: session.verse)
        if settles { try await settle(session, word) }
    }

    /// Reading 2:6 of the Bible without numbers; `tagged` is where they come from. `here`: its words in 2:6.
    private func reading(
        wording: @escaping (String) -> String = { $0 }, here: [String] = [], numbers: WordNumbersStore? = nil
    ) async throws -> (session: StudySession, numbers: WordNumbersStore, text: String, tagged: String) {
        let putBack = Self.settingsKept(), suite = "DeducedNumberTests \(UUID().uuidString)"
        addTeardownBlock { @MainActor in putBack() }
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite)), store = ModuleStore()
        (self.settings, self.store) = (settings, store)
        // The Reina-Valera and the interlinear say it in words that this Bible does not have.
        let text = try bible("Versión libre de prueba", store) { WordNumbersTests.verse($0).words.map(wording).joined(separator: " ") + "." }
        let tagged = try bible("Reina Valera de prueba con números Strong", store) { k in
            WordNumbersTests.verse(k).numbers.enumerated().map { "\(k == 25 && here.indices.contains($0) ? here[$0] : "otra") <num>\($1)</num>" }.joined(separator: " ")
        }
        let interlinear = try bible("Interlineal de prueba", store) { k in
            WordNumbersTests.verse(k).numbers.enumerated().map { "<heb>\("אבגד".map(String.init)[$0])</heb>\($0 + 1) <num>\($1)</num>:NCcSMN <blu>ninguna</blu>" }.joined(separator: " ")
        }
        await store.rescan()
        // (A real one in that simulator would give its numbers instead.)
        let others = store.modules(of: .bible).filter { $0.hasStrongs && ![tagged, interlinear].contains($0.filename) }.map(\.filename)
        try XCTSkipUnless(others.isEmpty, "Other Bibles with numbers are installed: \(others)")
        func path(_ file: String) throws -> String { try XCTUnwrap(store.modules.first { $0.filename == file }?.path) }

        let session = StudySession(defaults: settings), numbers = numbers ?? self.numbers()
        session.store = store
        session.wordNumbers = numbers
        session.setActiveModule(path: try path(text), kind: .bible)
        session.activeInterlinearPath = try path(interlinear)
        session.goTo(book: 1, chapter: 2, verse: 6)
        await session.reloadChapter()
        return (session, numbers, try path(text), try path(tagged))
    }

    /// The first word is tapped as soon as the chapter is there, before they are learned.
    func test_itsNumberOpens_andTheLineSaysThatItWasDeduced() async throws {
        let (session, _, _, _) = try await reading()
        let picks = WordNumbersTests.picks(25), verse = WordNumbersTests.verse(25)
        for (n, pick) in picks.enumerated() {
            let word = WordNumbersTests.words[pick], code = WordNumbersTests.code(pick)
            try await tap(word, in: session)
            XCTAssertEqual(session.strongCode, code, word)
            XCTAssertEqual(session.strongHits.map(\.strong), [code], word)
            XCTAssertEqual(session.strongHits.first?.spanish, word, "its own word, not the map's")
            let place = try XCTUnwrap(verse.numbers.firstIndex(of: code), "\(n)")
            XCTAssertEqual(session.strongHits.first?.greek, "אבגד".map(String.init)[place], "the original, where the interlinear has it")
            let link = try XCTUnwrap(session.wordLink, word)
            XCTAssertEqual(link.kind, .deduced, word)
            XCTAssertEqual(link.sentence, "Número deducido: la Versión libre de prueba usa «\(word)» para esta palabra hebrea en unos \(link.places ?? 0) lugares.")
            XCTAssertGreaterThanOrEqual(link.places ?? 0, 3, word)
            XCTAssertTrue(session.contextBannerText?.contains("«\(word)» → \(code)") ?? false, session.contextBannerText ?? "")

            // The next launch opens the same, before the numbers of that Bible are there.
            let again = StudySession(defaults: try XCTUnwrap(settings))
            again.store = store
            again.wordNumbers = self.numbers("otra")
            XCTAssertEqual(again.wordLink, link, word)
            await again.reloadLexicon()
            XCTAssertEqual(again.strongCode, code, word)
            XCTAssertEqual(again.wordLink, link, word)
        }

        // One that says nothing by itself has none.
        try await tap("el", in: session)
        XCTAssertNil(session.strongCode)
        XCTAssertEqual(session.lexiconError, WordLink.notFound("el"))
    }

    /// The Reina-Valera has the word with the number of the one beside it. That opens while its Bible is being learned, and the
    /// right one after that.
    func test_aNumberThatIsAnothersThere_isPutRight() async throws {
        let picks = WordNumbersTests.picks(25), its = WordNumbersTests.verse(25).numbers
        let words = its.map { code in WordNumbersTests.words[picks.first { WordNumbersTests.code($0) == code }!] }
        let learning = Learning(), numbers = self.numbers { learning($0, $1) }
        let (session, _, text, tagged) = try await reading(here: [words[1], words[0], words[2], words[2] + "s"], numbers: numbers)
        try await until("it is being learned") { !learning.asked.isEmpty }
        try await tap(words[0], in: session)
        XCTAssertEqual(session.strongCode, its[1], "nobody waits for that")
        XCTAssertNil(session.wordLink)

        learning.open()
        try await until("learned") { numbers.ready(reading: text, map: tagged) != nil }
        for (word, code) in [(words[1], its[1]), (words[0], its[0])] {
            try await tap(word, in: session)
            XCTAssertEqual(session.strongHits.map(\.strong), [code], word)
            XCTAssertEqual(session.wordLink?.kind, .deduced, word)
        }
        // One that is right needs no other.
        try await tap(words[2], in: session)
        XCTAssertEqual(session.strongHits.map(\.strong), [its[2]])
        XCTAssertNil(session.wordLink)

        // The app was left and opened again, or memory ran low, with that chapter on the screen.
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: UIApplication.shared)
        session.handleMemoryPressure()
        try await tap(words[0], in: session)
        XCTAssertEqual(session.strongHits.map(\.strong), [its[0]])
        XCTAssertEqual(learning.asked.count, 1)
    }

    /// "'Come" is shown as "Come", and was still the other at the next launch, where the number kept with it was no more its own.
    func test_aWordWithAQuotationMark_isKeptAsItIsShown() async throws {
        let (session, _, _, _) = try await reading(wording: { "'" + $0 }), word = WordNumbersTests.words[WordNumbersTests.picks(25)[0]]
        session.activeDictionaryPath = try dictionary(of: [word]).path
        try await tap("'" + word, in: session)
        XCTAssertEqual(session.selectedWord, word)
        XCTAssertEqual(StudySession(defaults: try XCTUnwrap(settings)).selectedWord, word)
    }

    /// Opening a chapter sees to them, without a word being tapped.
    func test_openingAChapter_learnsThem() async throws {
        let (session, numbers, text, tagged) = try await reading()
        for _ in 0..<400 where numbers.ready(reading: text, map: tagged) == nil { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(numbers.ready(reading: text, map: tagged)?.entries.count, WordNumbersTests.words.count)
        XCTAssertNil(session.strongCode)
    }

    /// Of a Bible in Hebrew there is nothing to learn, neither then nor for a tapped word.
    func test_aBibleInTheOriginal_isNotLearnedFrom() async throws {
        let learning = Learning(), numbers = self.numbers { learning($0, $1) }
        learning.open()
        let (session, _, _, _) = try await reading(wording: { word in String(word.unicodeScalars.map { Character(UnicodeScalar(0x5D0 + $0.value % 22)!) }) }, numbers: numbers)
        let word = try XCTUnwrap(session.selectedVerseTokens.first(where: \.isTappableWord)?.text)
        XCTAssertTrue(("א"..."ת").contains(word.prefix(1)), word)
        try await tap(word, in: session)
        XCTAssertNil(session.strongCode)
        try await Task.sleep(for: .milliseconds(1500)) // it would begin after 0.7 s
        XCTAssertEqual(learning.asked, [])
    }

    /// ✕ while its Bible is being learned: it does not come back when that is done.
    func test_clearedWhileItIsLookedFor_itStaysAway() async throws {
        let learning = Learning(), numbers = self.numbers { learning($0, $1) }
        let (session, _, text, tagged) = try await reading(numbers: numbers)
        try await tap(WordNumbersTests.words[WordNumbersTests.picks(25)[0]], in: session, settles: false)
        try await until("being learned") { learning.asked.count == 1 }
        XCTAssertTrue(session.isResolvingStrongs, "the card says that it is looking")
        session.clearSelection()
        try await settle(session, "cleared")
        learning.open()
        try await until("learned") { numbers.ready(reading: text, map: tagged) != nil }
        try await settle(session, "learned")
        XCTAssertNil(session.selectedWord)
        XCTAssertNil(session.strongCode)
        XCTAssertNil(session.wordLink)
    }

    /// Another word while the first is looked for: the card is of that one, then and when both are there.
    func test_theNextWordTakesItsPlace() async throws {
        let learning = Learning(), numbers = self.numbers { learning($0, $1) }
        let (session, _, text, tagged) = try await reading(numbers: numbers)
        let picks = WordNumbersTests.picks(25)
        try await tap(WordNumbersTests.words[picks[0]], in: session, settles: false)
        try await until("being learned") { learning.asked.count == 1 }
        try await tap(WordNumbersTests.words[picks[1]], in: session, settles: false)
        XCTAssertNil(session.strongCode)
        learning.open()
        try await until("learned") { numbers.ready(reading: text, map: tagged) != nil }
        try await settle(session, "learned")
        XCTAssertEqual(session.selectedWord, WordNumbersTests.words[picks[1]])
        XCTAssertEqual(session.strongHits.map(\.strong), [WordNumbersTests.code(picks[1])])
        XCTAssertEqual(learning.asked.count, 1, "for both of them")
    }

    /// Another Bible is opened before the number is there: the line still says whose it is. And the
    /// word's own article, in the dictionary, does not wait for it.
    func test_theArticleDoesNotWait_andTheLineNamesItsBible() async throws {
        let learning = Learning(), numbers = self.numbers { learning($0, $1) }
        // (With a quotation mark, which the dictionary takes off the word it looks for.)
        let (session, _, _, tagged) = try await reading(wording: { "'" + $0 }, numbers: numbers)
        let store = try XCTUnwrap(store), word = WordNumbersTests.words[WordNumbersTests.picks(25)[0]]
        let dictionary = try self.dictionary(of: ["anterior", word])
        session.activeDictionaryPath = dictionary.path
        session.dictionaryResults = try await store.lookupDictionaryAsync(modulePath: dictionary.path, query: "anterior")
        XCTAssertEqual(session.dictionaryResults.map(\.topic), ["anterior"])

        try await tap("'" + word, in: session, settles: false)
        try await until("being learned") { learning.asked.count == 1 }
        try await until("the article of the word before") { session.dictionaryResults.map(\.topic) == [word] }
        XCTAssertTrue(session.isResolvingStrongs, "though its number is not there yet")

        session.setActiveModule(path: tagged, kind: .bible)
        learning.open()
        try await settle(session, "learned")
        XCTAssertEqual(session.strongCode, WordNumbersTests.code(WordNumbersTests.picks(25)[0]))
        XCTAssertEqual(session.selectedWord, word)
        let sentence = try XCTUnwrap(session.wordLink?.sentence)
        XCTAssertTrue(sentence.hasPrefix("Número deducido: la Versión libre de prueba usa «'\(word)»"), sentence)
        XCTAssertEqual(learning.asked.count, 1, "learned once")
    }
}
