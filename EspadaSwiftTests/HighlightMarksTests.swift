import SwiftUI
import XCTest
@testable import Espada

/// The marks as a file, and the copies the app makes of them by itself.
@MainActor
final class HighlightMarksTests: XCTestCase {
    private let page = "Porque de tal manera amó Dios al mundo que ha dado a su Hijo unigénito".split(separator: " ").map(String.init)
    private lazy var folder = FileManager.default.temporaryDirectory.appending(path: "Resaltados-\(UUID().uuidString)")

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    /// Words of Jn 3:16 marked, `[place: colour]`.
    private func words(_ marks: [Int: HighlightColor]) -> [WordHighlights.Wording] {
        marks.sorted { $0.key < $1.key }.reduce([]) { WordHighlights.marking([$1.key], $1.value, on: page, in: $0) }
    }
    private func shown(_ marks: HighlightMarks, _ verse: String = "43:3:16") -> [Int: HighlightColor] {
        WordHighlights.colors(of: marks.words[verse] ?? [], on: page)
    }
    private func day(_ day: Int, _ hour: Int = 12, month: Int = 12) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    // MARK: The file

    func test_aFile_bringsEverythingBack() throws {
        let marks = HighlightMarks(verses: ["43:3:16": "yellow", "1:1:1": "blue"], words: ["43:3:16": words([14: .pink, 4: .green])])
        XCTAssertEqual(try HighlightMarks(file: marks.file()), marks)
        let url = try { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); return try HighlightsFile(marks: marks).write(on: day(23), in: folder) }()
        XCTAssertEqual(url.lastPathComponent, "Resaltados de Espada 2026-12-23.json")
        XCTAssertEqual(try HighlightMarks.read(from: url), marks)
    }

    func test_anotherFile_isToldApart() throws {
        func problem(_ text: String) -> HighlightMarks.FileProblem? {
            do { _ = try HighlightMarks(file: Data(text.utf8)); return nil } catch { return error as? HighlightMarks.FileProblem }
        }
        XCTAssertEqual(problem("hola"), .notOurs)
        XCTAssertEqual(problem("{}"), .notOurs)
        XCTAssertEqual(problem(#"{"espada": "otra cosa", "version": 1}"#), .notOurs)
        XCTAssertEqual(problem(#"{"espada": "resaltados", "version": 1}"#), .notOurs, "cut short")
        XCTAssertEqual(problem(#"{"espada": "resaltados", "version": 2, "algo": []}"#), .newer)
        XCTAssertThrowsError(try HighlightMarks.read(from: folder.appending(path: "no está.json")))
        // Written by hand: only what names a verse.
        let hand = #"{"espada":"resaltados","version":1,"date":"2026-12-23T12:00:00Z","verses":{"43:3:16":"yellow","43:3":"blue","a:b:c":"blue","43:03:16":"blue","-1:3:16":"blue"},"words":{"":[]}}"#
        XCTAssertEqual(try HighlightMarks(file: Data(hand.utf8)), HighlightMarks(verses: ["43:3:16": "yellow"]))
    }

    func test_ofAFile_onlyWhatAPageCanDrawComesIn() throws {
        // A colour nobody knows would keep a real one out; a place past the verse's end, or a "verse"
        // as long as a book, would be worked through each time the page is drawn.
        let good = words([14: .pink]), book = String(repeating: "palabra ", count: 200_000)
        let odd = HighlightMarks(
            verses: ["43:3:16": "yellow", "43:3:17": "ultravioleta", "43:3:18": ""],
            words: [
                "1:1:1": [.init(text: book, colors: [0: "blue"])],
                "1:1:2": [.init(text: "en el principio", colors: [3: "blue"]), .init(text: "en el principio", colors: [-1: "blue"])],
                "1:1:3": [.init(text: "en el principio", colors: [2: "ultravioleta"]), .init(text: "en el principio", colors: [2: ""])],
                "43:3:16": good + [.init(text: book, colors: [0: "blue"])],
                "43:3:17": Array(repeating: good[0], count: 5_000),
            ]
        )
        let read = try HighlightMarks(file: odd.file())
        XCTAssertEqual(read.verses, ["43:3:16": "yellow"])
        XCTAssertEqual(read.words.keys.sorted(), ["43:3:16", "43:3:17"])
        XCTAssertEqual(read.words["43:3:16"], good)
        XCTAssertEqual(read.words["43:3:17"]?.count, 500)
    }

    func test_theLongestVerses_loseNoMark() throws {
        // Daniel 12:13 has 3 000 words where the Bible puts the additions to the book there.
        func text(_ words: some Sequence<Int>) -> String { words.map { "p\($0)" }.joined(separator: " ") }
        let long = text(0..<3_000)
        let mine = HighlightMarks(words: ["27:12:13": (0..<120).map { .init(text: long, colors: [$0 * 20: "yellow"]) }])
        XCTAssertEqual(try HighlightMarks(file: mine.file()), mine)
        // But there is an end to it: each wording is looked for among the words of all the others.
        let made = HighlightMarks(words: ["1:1:1": (0..<40).map { .init(text: "\($0) " + long, colors: [0: "blue"]) }])
        XCTAssertEqual(try HighlightMarks(file: made.file()).words["1:1:1"]?.count, 16)
        let short = HighlightMarks(words: ["1:1:1": (0..<60).map { .init(text: "\($0) en el principio", colors: [3: "blue"]) }])
        XCTAssertEqual(try HighlightMarks(file: short.file()).words["1:1:1"]?.count, 50)
    }

    func test_whatIsThere_neverChanges() {
        var mine = HighlightMarks(verses: ["43:3:16": "yellow", "43:3:17": "blue"], words: ["43:3:16": words([14: .pink]), "43:3:18": words([2: .blue])])
        let file = HighlightMarks(
            verses: ["43:3:16": "green", "38:3:3": "green"],
            words: ["43:3:16": words([14: .yellow, 5: .green, 6: .green]), "38:3:9": words([1: .yellow])])
        let lacks = mine.lacks(of: file)
        XCTAssertEqual([lacks.verses, lacks.words], [1, 2], "said before anything is done")
        let added = mine.add(file)
        XCTAssertEqual([added.verses, added.words], [1, 2])
        XCTAssertEqual(mine.verses, ["43:3:16": "yellow", "43:3:17": "blue", "38:3:3": "green"])
        XCTAssertEqual(shown(mine), [14: .pink, 5: .green, 6: .green], "the pink word stays pink")
        XCTAssertEqual(shown(mine, "43:3:18"), [2: .blue])
        XCTAssertEqual(mine.words["38:3:9"], file.words["38:3:9"], "as it was marked")
        // The same file again, and one's own.
        let before = mine
        let again = mine.add(file), own = mine.add(before)
        XCTAssertEqual([again.verses, again.words, own.verses, own.words], [0, 0, 0, 0])
        XCTAssertEqual(mine, before)
    }

    func test_whatIsSaid() {
        XCTAssertEqual(HighlightsCard.count(18, 0), "18 versículos enteros")
        XCTAssertEqual(HighlightsCard.count(1, 4), "1 versículo entero y palabras en 4 versículos")
        XCTAssertEqual(HighlightsCard.count(0, 1), "palabras en 1 versículo")
        XCTAssertEqual(HighlightsCard.told((1, 0)), "Se añadió 1 versículo entero. Lo que ya tenía no cambió.")
        XCTAssertEqual(HighlightsCard.told((0, 3)), "Se añadieron palabras en 3 versículos. Lo que ya tenía no cambió.")
        // (One whose colour the reader changed is not «ya lo tiene».)
        XCTAssertEqual(HighlightsCard.told((0, 0)), "No falta ninguno. Si alguno tiene ahora otro color, se queda como está.")
        XCTAssertEqual(HighlightsCard.asked((1, 0)), "Se añadirá 1 versículo entero. Lo que ya tiene no cambia.")
        XCTAssertEqual(HighlightsCard.asked((3, 1)), "Se añadirán 3 versículos enteros y palabras en 1 versículo. Lo que ya tiene no cambia.")
        XCTAssertEqual(HighlightsCard.brings((0, 0)), "Nada que recuperar")
        XCTAssertEqual(HighlightsCard.brings((2, 0)), "Recupera 2 versículos enteros")
        XCTAssertTrue(HighlightsCard.howTheyAreKept.contains("las 14 últimas. Para tener"), HighlightsCard.howTheyAreKept)
        XCTAssertEqual(HighlightsCard.name(of: day(23), now: day(23, 1)), "Hoy")
        XCTAssertEqual(HighlightsCard.name(of: day(22), now: day(23, 1)), "Ayer")
        XCTAssertEqual(HighlightsCard.name(of: day(3), now: day(23)), "3 de diciembre")
        XCTAssertEqual(
            [day(23), day(22), day(3)].map { HighlightsCard.named($0, now: day(23, 1)) }, ["de hoy", "de ayer", "del 3 de diciembre"])
    }

    // MARK: The app's own copies

    func test_oneCopyForEachDayTheyChange_withAllOfThatDay() async throws {
        let copies = HighlightCopies(folder: folder)
        try await copies.keep(HighlightMarks(), on: day(1))
        let none = await copies.all()
        XCTAssertEqual(none, [], "nothing marked, nothing kept")

        var marks = HighlightMarks(verses: ["1:1:1": "yellow", "1:1:2": "blue"], words: ["43:3:16": words([14: .pink])])
        try await copies.keep(marks, on: day(1))
        try await copies.keep(marks, on: day(2))
        var all = await copies.all()
        XCTAssertEqual(all.map(\.marks), [marks], "a day without a change makes none")

        // Taken away by mistake: that day's copy has it still, with the colour it had last.
        let whole = marks
        marks.verses["1:1:3"] = "green"
        try await copies.keep(marks, on: day(3, 9))
        marks.verses = ["1:1:1": "pink"]
        marks.words = [:]
        try await copies.keep(marks, on: day(3, 10))
        all = await copies.all()
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(all[0].marks.verses, ["1:1:1": "pink", "1:1:2": "blue", "1:1:3": "green"])
        XCTAssertEqual(all[0].marks.words, whole.words)
        XCTAssertEqual(all[1].marks, whole, "and the day before's is as it was")
        XCTAssertEqual(all.map { Calendar.current.component(.day, from: $0.day) }, [3, 1])

        // The next day starts from what there is.
        marks.verses["1:1:9"] = "blue"
        try await copies.keep(marks, on: day(4))
        all = await copies.all()
        XCTAssertEqual(all[0].marks, marks)
    }

    /// A phone lists the files of its folders by another name of the same place (/var is a link to
    /// /private/var): the day's copy was taken for one of the day before, and begun again.
    func test_aDaysCopy_grows_alsoWhereTheFolderIsReachedByALink() async throws {
        let place = folder.appending(path: "el lugar"), link = folder.appending(path: "el enlace")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: place)
        let copies = HighlightCopies(folder: link.appending(path: "Resaltados"))
        try await copies.keep(HighlightMarks(verses: ["1:1:1": "blue"]), on: day(20))
        // Taken away by mistake, and another verse marked.
        try await copies.keep(HighlightMarks(verses: ["1:1:2": "blue"]), on: day(20))
        let all = await copies.all()
        XCTAssertEqual(all.map(\.marks.verses), [["1:1:1": "blue", "1:1:2": "blue"]])
    }

    /// The clock was wrong once, or the reader flew west over the date line: there is a copy of tomorrow.
    func test_aDaysCopy_growsAlsoWithOneOfALaterDay() async throws {
        let copies = HighlightCopies(folder: folder)
        try await copies.keep(HighlightMarks(verses: ["1:1:1": "blue"]), on: day(21))
        try await copies.keep(HighlightMarks(verses: ["1:1:2": "blue"]), on: day(20))
        // Taken away by mistake, and another verse marked.
        try await copies.keep(HighlightMarks(verses: ["1:1:3": "blue"]), on: day(20))
        let all = await copies.all()
        XCTAssertEqual(all.map(\.marks.verses), [["1:1:1": "blue"], ["1:1:2": "blue", "1:1:3": "blue"]])
    }

    func test_theLastFourteenAreKept_andWhatCannotBeReadIsLeftAlone() async throws {
        let copies = HighlightCopies(folder: folder)
        for n in 1...20 { try await copies.keep(HighlightMarks(verses: ["1:1:\(n)": "yellow"]), on: day(n)) }
        var all = await copies.all()
        XCTAssertEqual(all.count, HighlightCopies.kept)
        XCTAssertEqual(all.last?.marks.verses.keys.first, "1:1:7")
        let broken = folder.appending(path: "2026-12-21.json"), other = folder.appending(path: "notas.txt")
        try Data("roto".utf8).write(to: broken)
        try Data("mío".utf8).write(to: other)
        all = await copies.all()
        XCTAssertEqual(all.first?.marks.verses, ["1:1:20": "yellow"])
        try await copies.keep(HighlightMarks(verses: ["2:1:1": "blue"]), on: day(22))
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: broken.path))
        // The very day's: whatever only that one has is put aside, not written over.
        try Data("de otra versión".utf8).write(to: folder.appending(path: "2026-12-22.json"))
        try await copies.keep(HighlightMarks(verses: ["2:1:2": "blue"]), on: day(22))
        all = await copies.all()
        XCTAssertEqual(all.first?.marks.verses, ["2:1:2": "blue"])
        let aside = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "ilegible" }
        XCTAssertEqual(try aside.map { try String(contentsOf: $0, encoding: .utf8) }, ["de otra versión"])
    }

    // MARK: In the app

    private func freshDefaults() throws -> UserDefaults {
        let name = "marks-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    func test_marksThatCannotBeRead_areNotWrittenOver_andComeBackFromTheCopy() async throws {
        let defaults = try freshDefaults(), copies = HighlightCopies(folder: folder)
        let kept = HighlightMarks(verses: ["43:3:16": "yellow"], words: ["43:3:16": words([14: .pink])])
        try await copies.keep(kept, on: day(1))
        let broken = Data("{\"43:3:16\": ".utf8)
        defaults.set(broken, forKey: "espada.highlights")

        let session = StudySession(defaults: defaults)
        XCTAssertEqual(session.highlights, [:])
        session.setHighlight(.blue, verse: 1)
        XCTAssertEqual(defaults.data(forKey: "espada.highlights.ilegible"), broken, "put aside")
        await session.keepHighlightCopies(in: copies)
        XCTAssertEqual(session.highlights, ["43:3:16": "yellow", session.highlightKey(verse: 1): "blue"])
        XCTAssertEqual(StudySession(defaults: defaults).highlightMarks, session.highlightMarks, "and saved")
        // Again another day: the first is still there.
        defaults.set(Data("{\"1:".utf8), forKey: "espada.highlights")
        _ = StudySession(defaults: defaults)
        XCTAssertEqual(defaults.data(forKey: "espada.highlights.ilegible"), broken)
        let names = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("espada.highlights.ilegible") }
        XCTAssertEqual(names.count, 2, "\(names)")
    }

    func test_aMark_isCopiedByItself() async throws {
        let defaults = try freshDefaults(), copies = HighlightCopies(folder: folder)
        let session = StudySession(defaults: defaults)
        session.setHighlight(.green, verse: 4)
        await session.keepHighlightCopies(in: copies)
        var all = await copies.all()
        XCTAssertEqual(all.first?.marks, session.highlightMarks, "what there was before")
        session.setHighlight(.pink, verse: 5)
        session.setWordHighlight(.blue, words: [2], of: page, verse: 6)
        for _ in 0..<80 where all.first?.marks != session.highlightMarks {
            try await Task.sleep(for: .milliseconds(100))
            all = await copies.all()
        }
        XCTAssertEqual(all.map(\.marks), [session.highlightMarks])
        // Nothing the reader saved is lost by adding a file.
        let added = await session.addHighlights(HighlightMarks(verses: [session.highlightKey(verse: 5): "yellow", "38:3:3": "green"]))
        XCTAssertEqual([added.verses, added.words], [1, 0])
        XCTAssertEqual(session.highlightColor(for: 5), .pink)
        XCTAssertEqual(StudySession(defaults: defaults).highlightMarks, session.highlightMarks)
    }

    @MainActor
    func test_aMarkMadeWhileAFileIsAdded_staysToo() async throws {
        let session = StudySession(defaults: try freshDefaults())
        let words = (0..<150).map { "p\($0)" }
        for word in 0..<10 { session.setWordHighlight(.blue, words: [word * 15], of: words, verse: 7) }
        let file = HighlightMarks(
            verses: ["38:3:3": "green"],
            words: [session.highlightKey(verse: 7): (0..<10).map { .init(text: "\($0) " + words.joined(separator: " "), colors: [$0 * 15 + 9: "yellow"]) }]
        )
        var isAdded = false
        let adding = Task {
            await session.addHighlights(file)
            isAdded = true
        }
        try await Task.sleep(for: .milliseconds(5))
        XCTAssertFalse(isAdded, "it was over before the mark was made")
        session.setHighlight(.pink, verse: 9)
        await adding.value
        XCTAssertEqual(session.highlightColor(for: 9), .pink)
        XCTAssertEqual(session.highlightMarks.verses["38:3:3"], "green")
        XCTAssertEqual(session.highlightMarks.lacks(of: file).words, 0)
    }
}
