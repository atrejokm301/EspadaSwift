import XCTest
@testable import Espada

/// Local only: skipped unless ESPADA_PROBE_DIR is a folder of real modules and ESPADA_EXPLAIN_OUT
/// the file to write. It writes down what the app would ask about entries picked at random, so that
/// the model can be asked the same on a Mac. (ESPADA_EXPLAIN_BOOKS: other files, with «;» between.)
final class ExplainProbeTests: XCTestCase {
    private struct Asked: Encodable {
        let book: String, topic: String, part: String, text: String, asked: String
    }

    @MainActor
    func test_whatIsAskedAboutRealEntries() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["ESPADA_PROBE_DIR"], let out = environment["ESPADA_EXPLAIN_OUT"], !folder.isEmpty, !out.isEmpty else {
            throw XCTSkip("local only")
        }
        let each = Int(environment["ESPADA_EXPLAIN_EACH"] ?? "") ?? 12
        var chance = UInt64(environment["ESPADA_EXPLAIN_SEED"] ?? "") ?? 1
        func pick(_ count: Int) -> Int {
            chance = chance &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((chance >> 33) % UInt64(count))
        }
        var all: [Asked] = []
        func add(_ text: ExplainableText) async {
            let questions = await text.questions()
            guard !questions.isEmpty else { return }
            let one = questions[pick(questions.count)]
            all.append(Asked(book: text.book, topic: text.topic + (text.verse?.reference ?? ""), part: one.title, text: one.text, asked: one.asked))
        }
        func open(_ file: String, _ kind: ModuleKind) throws -> ModuleDatabase? {
            guard FileManager.default.fileExists(atPath: folder + "/" + file) else { return nil }
            let db = try ModuleDatabase(path: folder + "/" + file)
            db.sectionRules = SectionTitleRules.learn(try db.sampleEntries(kind: kind))
            return db
        }

        let books = environment["ESPADA_EXPLAIN_BOOKS"].map { $0.components(separatedBy: ";") } ?? [
            "01Multiléxico.lexi", "01 Diccionario strong.lexi", "03TUGGY.lexi",
            "02_Mundo Hispano.dcti", "03 Nuevo Diccionario Biblico Certeza.dcti", "05_Vine Diccionario Expositivo con numeros Strong.dcti",
            "macarthur_biblia_de_estudio_de_macarthur.cmti", "Comentario Matthew Henry.cmti", "Biblia Comentada.cmti",
            "Comentario Jamieson-Fausset-Brown.cmti", "Diario Vivir.cmti", "comentario_bblico_mundo_hispano.cmti"
        ]
        for file in books where !file.contains(".cmt") {
            let kind = file.contains(".lex") ? ModuleKind.lexicon : .dictionary
            guard let db = try open(file, kind) else { print("GEMMA no \(file)"); continue }
            let prefer = kind == .lexicon ? "lexicon" : "dictionary", topics = try db.allTopics(prefer: prefer)
            var found = 0, tries = 0
            while found < each, tries < each * 6, !topics.isEmpty {
                tries += 1
                guard let entry = try db.topicEntry(rowid: topics[pick(topics.count)].rowid, prefer: prefer), !entry.isBare else { continue }
                found += 1
                await add(ExplainableText(entry, sections: entry.sections, book: try db.readDetails().title))
            }
        }

        let bible = try ModuleDatabase(path: folder + "/" + (environment["ESPADA_EXPLAIN_BIBLE"] ?? "RV1960 Reina Valera 1960.bbli"))
        for file in books where file.contains(".cmt") {
            guard let db = try open(file, .commentary) else { print("GEMMA no \(file)"); continue }
            var found = 0, tries = 0
            while found < each / 2, tries < each * 6 {
                tries += 1
                let session = StudySession()
                session.book = pick(66) + 1
                session.chapter = pick(BibleBooks.book(number: session.book)?.chapters ?? 1) + 1
                let verses = try bible.loadChapter(book: session.book, chapter: session.chapter)
                guard !verses.isEmpty else { continue }
                session.verse = verses[pick(verses.count)].verse
                session.chapterVerses = verses.map { VerseRow(verse: $0.verse, raw: $0.scripture, tokens: [], plain: ESwordText.moduleFieldToPlain($0.scripture)) }
                let notes = try db.loadCommentary(book: session.book, chapter: session.chapter, verse: session.verse, includeVerse: true, includeChapter: true, includeBook: false)
                    .filter { !$0.isBare }
                guard !notes.isEmpty else { continue }
                found += 1
                await add(ExplainableText(notes[pick(notes.count)], book: try db.readDetails().title, in: session))
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(all).write(to: URL(fileURLWithPath: out))
        print("GEMMA \(all.count) questions written, \(Set(all.map(\.book)).count) books")
    }
}
