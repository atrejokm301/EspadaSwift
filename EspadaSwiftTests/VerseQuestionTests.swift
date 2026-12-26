#if ESPADA_BETA
import XCTest
import GRDB
@testable import Espada

private final class QuestionPicker: KeySentencePicking, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [Result<String, Error>]
    private var recorded: [String] = []

    init(_ replies: [Result<String, Error>] = []) {
        self.replies = replies
    }

    var prompts: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func choose(instructions: String, prompt: String) async throws -> String {
        let reply: Result<String, Error> = {
            lock.lock()
            defer { lock.unlock() }
            recorded.append(prompt)
            return replies.isEmpty ? .success("0") : replies.removeFirst()
        }()
        return try reply.get()
    }
}

private struct PickerFailure: Error {}

private let graceNote = """
La salvación es un regalo de la gracia de Dios para todo pecador. \
El creyente recibe el perdón por medio de la fe en Cristo Jesús. \
Las obras no pueden comprar el favor del Señor en ningún momento. \
El contexto histórico de la carta explica la situación de Roma entonces. \
La iglesia local recibió estas palabras con gozo durante aquel tiempo.
"""

/// Six sentences that all share the question's key words, so the model has a real choice.
private let manyMatchesNote = ["alfa", "beta", "gamma", "delta", "épsilon", "zeta"]
    .map { "La gracia de Dios salva por la fe al pecador en el caso llamado \($0)." }
    .joined(separator: " ")
private let manyMatchesQuestion = "¿La gracia salva por fe?"

@MainActor
final class VerseQuestionTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("VerseQuestionTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func verse(_ book: Int, _ chapter: Int, _ number: Int) -> SelectedVerse {
        SelectedVerse(book: book, chapter: chapter, verse: number)
    }

    private func note(
        _ id: String = "a",
        commentary: String = "MacArthur",
        plain: String = graceNote,
        sections: [LexiconArticle.Section] = []
    ) -> KeySentenceNote {
        KeySentenceNote(id: id, commentary: commentary, label: "Romanos 8:1", plain: plain, sections: sections)
    }

    private func module(_ path: String, title: String = "Comentario") -> ModuleInfo {
        ModuleInfo(
            path: path, filename: path, title: title, abbreviation: title,
            kind: .commentary, encrypted: false, hasStrongs: false, version: 1
        )
    }

    private func row(_ text: String, chapter: Int = 8, verse number: Int = 1) -> CommentaryNoteRow {
        CommentaryNoteRow(
            book: 45, chapterBegin: chapter, verseBegin: number,
            chapterEnd: chapter, verseEnd: number, plain: text, sections: []
        )
    }

    private func ask(
        _ question: String,
        notes: [KeySentenceNote],
        picker: QuestionPicker,
        unreadable: Int = 0,
        attempted: Int? = nil,
        readEveryNote: Bool = true,
        readEveryCommentary: Bool = true,
        verseText: String = "Ninguna condenación hay para los que están en Cristo Jesús."
    ) async -> KeyPathModel {
        let model = VerseQuestionModel()
        let search = VerseNoteSearch(
            notes: notes,
            unreadable: unreadable,
            attempted: attempted ?? max(unreadable, 1),
            readEveryCommentary: readEveryCommentary,
            readEveryNote: readEveryNote
        )
        await model.ask(
            question: question,
            selection: [verse(45, 8, 1)],
            load: { (search, verseText) },
            picker: picker
        )
        return KeyPathModel(model: model)
    }

    private struct KeyPathModel {
        let model: VerseQuestionModel

        @MainActor var answer: VerseAnswer? {
            if case .done(let answer) = model.phase { return answer }
            return nil
        }
    }

    private func makeCommentary(_ rows: [(Int, Int, Int, Int, Int, DatabaseValueConvertible)]) throws -> ModuleDatabase {
        let path = tempDir.appendingPathComponent("comentario-\(UUID().uuidString).cmti").path
        let queue = try DatabaseQueue(path: path)
        try queue.write { db in
            try db.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Information TEXT, Version INT)")
            try db.execute(sql: "INSERT INTO Details VALUES ('Comentario', 'C', '', 1)")
            try db.execute(sql: """
            CREATE TABLE VerseCommentary (
                Book INT, ChapterBegin INT, VerseBegin INT, ChapterEnd INT, VerseEnd INT, Comments TEXT
            )
            """)
            for row in rows {
                try db.execute(
                    sql: "INSERT INTO VerseCommentary VALUES (?, ?, ?, ?, ?, ?)",
                    arguments: [row.0, row.1, row.2, row.3, row.4, row.5]
                )
            }
        }
        try queue.close()
        return try ModuleDatabase(path: path)
    }

    // MARK: Selection

    func test_toggle_addsThenRemovesAVerse() {
        var selection = VerseSelection()
        selection.toggle(verse(45, 8, 1))
        XCTAssertTrue(selection.contains(verse(45, 8, 1)))
        selection.toggle(verse(45, 8, 1))
        XCTAssertTrue(selection.isEmpty)
    }

    func test_toggleChapter_marksEveryVerseThenClearsOnlyThatChapter() {
        var selection = VerseSelection()
        selection.toggle(verse(43, 3, 16))
        let chapter = (1...4).map { verse(45, 8, $0) }
        selection.toggleChapter(chapter)
        XCTAssertEqual(selection.count, 5)
        XCTAssertTrue(selection.containsAll(of: chapter))
        selection.toggleChapter(chapter)
        XCTAssertEqual(selection.sorted, [verse(43, 3, 16)])
    }

    func test_toggleChapter_clearsAVerseWithNoRowInThisBible() {
        var selection = VerseSelection()
        selection.toggle(verse(45, 8, 40))
        selection.toggle(verse(43, 3, 16))
        let shown = (1...2).map { verse(45, 8, $0) }
        selection.toggleChapter(shown)
        selection.toggleChapter(shown)
        XCTAssertEqual(selection.sorted, [verse(43, 3, 16)])
    }

    func test_toggleChapter_noRows_changesNothing() {
        var selection = VerseSelection()
        selection.toggle(verse(45, 8, 1))
        selection.toggleChapter([])
        XCTAssertEqual(selection.count, 1)
    }

    func test_toggleChapter_partlyMarked_completesIt() {
        var selection = VerseSelection()
        selection.toggle(verse(45, 8, 2))
        selection.toggleChapter((1...3).map { verse(45, 8, $0) })
        XCTAssertEqual(selection.count, 3)
    }

    func test_containsAll_emptyChapter_isFalse() {
        XCTAssertFalse(VerseSelection().containsAll(of: []))
    }

    func test_sorted_followsBibleOrderAcrossBooks() {
        var selection = VerseSelection()
        [verse(45, 8, 1), verse(43, 3, 16), verse(45, 3, 23), verse(45, 8, 12)].forEach { selection.toggle($0) }
        XCTAssertEqual(selection.sorted, [verse(43, 3, 16), verse(45, 3, 23), verse(45, 8, 1), verse(45, 8, 12)])
    }

    func test_summary_compactsRunsAndSeparatesChapters() {
        let verses = [verse(43, 3, 16)] + (1...4).map { verse(45, 8, $0) } + [verse(45, 8, 12)]
        XCTAssertEqual(VerseSelection.summary(of: verses), "Juan 3:16; Romanos 8:1–4, 12")
    }

    func test_summary_manyChapters_saysHowManyMore() {
        let verses = (1...5).map { verse(45, $0, 1) }
        XCTAssertEqual(
            VerseSelection.summary(of: verses),
            "Romanos 1:1; Romanos 2:1; Romanos 3:1 y 2 más"
        )
    }

    func test_firstCovered_findsTheFirstMarkedVerseInsideTheSpan() {
        let sorted = [verse(45, 7, 25), verse(45, 8, 2), verse(45, 9, 1)]
        XCTAssertEqual(
            SelectedVerse.firstCovered(in: sorted, book: 45, from: (8, 1), through: (8, 9)),
            verse(45, 8, 2)
        )
        XCTAssertEqual(
            SelectedVerse.firstCovered(in: sorted, book: 45, from: (7, 1), through: (8, 4)),
            verse(45, 7, 25)
        )
    }

    func test_firstCovered_includesBothEndsOfTheSpan() {
        XCTAssertEqual(
            SelectedVerse.firstCovered(in: [verse(45, 8, 1)], book: 45, from: (8, 1), through: (8, 9)),
            verse(45, 8, 1)
        )
        XCTAssertEqual(
            SelectedVerse.firstCovered(in: [verse(45, 8, 9)], book: 45, from: (8, 1), through: (8, 9)),
            verse(45, 8, 9)
        )
    }

    func test_firstCovered_spanWithoutMarkedVerses_isNil() {
        let sorted = [verse(45, 8, 2)]
        XCTAssertNil(SelectedVerse.firstCovered(in: sorted, book: 45, from: (8, 3), through: (8, 9)))
        XCTAssertNil(SelectedVerse.firstCovered(in: sorted, book: 43, from: (8, 1), through: (8, 9)))
        XCTAssertNil(SelectedVerse.firstCovered(in: sorted, book: 45, from: (8, 9), through: (8, 1)))
    }

    // MARK: Words

    func test_roots_joinRelatedSpanishWords() {
        let wanted = VerseQuestionSearch.contentRoots(in: "salvación").first!
        for word in ["salvo", "salvos", "salvar", "Salvador", "salvaciones"] {
            let root = VerseQuestionSearch.contentRoots(in: word).first!
            XCTAssertTrue(VerseQuestionSearch.related(wanted, root), word)
        }
        XCTAssertEqual(VerseQuestionSearch.contentRoots(in: "leyes"), ["ley"])
        XCTAssertEqual(VerseQuestionSearch.contentRoots(in: "mujeres"), VerseQuestionSearch.contentRoots(in: "mujer"))
        let saints = VerseQuestionSearch.contentRoots(in: "santos").first!
        let holyWomen = VerseQuestionSearch.contentRoots(in: "santas").first!
        XCTAssertTrue(VerseQuestionSearch.related(saints, holyWomen), "plural and gender meet")
    }

    func test_related_keepsDifferentWordsApart() {
        let condemnation = VerseQuestionSearch.contentRoots(in: "condenación").first!
        let condition = VerseQuestionSearch.contentRoots(in: "condición").first!
        XCTAssertFalse(VerseQuestionSearch.related(condemnation, condition))
        XCTAssertFalse(VerseQuestionSearch.related("fe", "fecha"))
        XCTAssertTrue(VerseQuestionSearch.related("fe", "fe"))
    }

    func test_contentRoots_dropFunctionAndGenericWords() {
        XCTAssertTrue(VerseQuestionSearch.contentRoots(in: "¿Qué significa este pasaje?").isEmpty)
        XCTAssertEqual(VerseQuestionSearch.contentRoots(in: "¿Qué es la fe?"), ["fe"])
    }

    func test_genericRoots_keepTheMostRepeatedWordsOnly() {
        let letters = Array("bcdfghjklm")
        let onceEach = letters.flatMap { first in letters.map { "bq\(first)\($0)k" } }
        let text = onceEach.joined(separator: " ") + " zarzal zarzal zarzal"
        let roots = VerseQuestionSearch.genericRoots(in: text)
        XCTAssertEqual(roots.count, VerseQuestionSearch.maximumGenericRoots)
        XCTAssertTrue(roots.contains("zarzal"), "the repeated word survives the cap")
    }

    func test_isSendKey_tellsTheKeyFromPastedLines() {
        XCTAssertTrue(VerseQuestionSearch.isSendKey(old: "¿Qué es?", new: "¿Qué es?\n"))
        XCTAssertTrue(VerseQuestionSearch.isSendKey(old: "¿Qué es?", new: "¿Qué\n es?"))
        XCTAssertTrue(VerseQuestionSearch.isSendKey(old: "", new: "\n"))
        XCTAssertFalse(VerseQuestionSearch.isSendKey(old: "", new: "uno\ndos"))
        XCTAssertFalse(VerseQuestionSearch.isSendKey(old: "uno", new: "uno\ndos"))
        XCTAssertFalse(VerseQuestionSearch.isSendKey(old: "uno", new: "unos"))
    }

    func test_severalViews_detectsOpinionsSetAgainstEachOther() {
        for text in [
            "Algunos intérpretes afirman que habla de su vida anterior. Otros sostienen lo contrario.",
            "Algunos piensan que eran ángeles creados; otros, que uno de ellos era el Señor.",
            "Unos iban de a cinco por fila; otros, en cinco bandas.",
            "Hay quienes ven aquí a Israel, otros a la iglesia.",
            "Para algunos habla de Israel. Para otros habla de la iglesia.",
            "Según unos habla de Israel; según otros, de la iglesia.",
            "Algunos ven aquí a Israel. Pero otros ven a la iglesia.",
            "Muchos ven aquí a Israel. Otros ven a la iglesia.",
            "Algunos ven aquí a Israel, mientras que otros ven a la iglesia.",
            "Los que sostienen esta idea citan el v. 3, otros citan el v. 9.",
            "Por un lado habla de la ley. Por otro, de la gracia.",
            "Una interpretación lo aplica a Israel. Otra interpretación lo aplica a la iglesia."
        ] {
            XCTAssertTrue(KeySentences.listsSeveralViews(text), text)
        }
    }

    func test_severalViews_ignoresOrdinaryUses() {
        for text in [
            "Algunos días fueron buenos y el pueblo prosperó bajo su gobierno.",
            "Pablo escribió a otros creyentes de la región sobre este tema.",
            "Por un lado del camino pasó el levita sin detenerse.",
            "Pablo saludó a Pedro, otros hermanos y a toda la iglesia de la ciudad.",
            "Una interpretación correcta exige leer el contexto."
        ] {
            XCTAssertFalse(KeySentences.listsSeveralViews(text), text)
        }
    }

    func test_sentenceRanges_spaceBeforeAnAbbreviationsPeriod_staysTogether() {
        let text = "Compare este punto con mucho cuidado en el texto (cf . Romanos 5:1) antes de seguir. Otra oración completa cierra esta nota breve."
        let found = KeySentences.sentenceRanges(in: text).map { String(text[$0]) }
        XCTAssertEqual(found.count, 2)
        XCTAssertTrue(found[0].hasSuffix("antes de seguir."))
    }

    func test_sentenceRanges_notesFullOfPeriodsStayFast() {
        let text = String(repeating: "cf. A ", count: 20_000)
        let started = Date()
        _ = KeySentences.sentenceRanges(in: text)
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    func test_cleanedQuestion_isOneBoundedLine() {
        XCTAssertEqual(VerseQuestionSearch.cleanedQuestion("  ¿Qué\nes\t la fe?  "), "¿Qué es la fe?")
        let long = String(repeating: "a", count: VerseQuestionSearch.maximumQuestionLength + 5)
        XCTAssertEqual(VerseQuestionSearch.cleanedQuestion(long).count, VerseQuestionSearch.maximumQuestionLength)
    }

    // MARK: Ranking

    func test_rank_putsTheSentenceSharingTheQuestionsWordsFirst() {
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es el perdón?", verseText: "", notes: [note()])
        XCTAssertEqual(ranked.candidates.first?.text, "El creyente recibe el perdón por medio de la fe en Cristo Jesús.")
    }

    func test_rank_rareWordOutranksCommonWord() {
        let rare = "La propiciación por el pecado de todo el mundo fue hecha por Cristo."
        let text = ["alfa", "beta", "gamma", "delta", "épsilon"]
            .map { "La gracia de Dios aparece en este lugar con mucha claridad, punto \($0)." }
            .joined(separator: " ") + " " + rare
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es gracia y propiciación?", verseText: "", notes: [note(plain: text)])
        XCTAssertEqual(ranked.candidates.first?.text, rare)
    }

    func test_rank_similarLookingWordDoesNotCount() {
        let text = "La condición del creyente en este pasaje se describe con mucha claridad."
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es la condenación?", verseText: "", notes: [note(plain: text)])
        XCTAssertTrue(ranked.candidates.isEmpty)
    }

    func test_rank_genericQuestion_searchesWithTheVersesWords() {
        let ranked = VerseQuestionSearch.rank(
            question: "¿Qué significa este pasaje?",
            verseText: "El perdón",
            notes: [note()]
        )
        XCTAssertEqual(ranked.candidates.map(\.text), ["El creyente recibe el perdón por medio de la fe en Cristo Jesús."])
    }

    func test_rank_noSharedWords_returnsNothing() {
        let ranked = VerseQuestionSearch.rank(question: "¿Cuántos kilómetros mide Jerusalén?", verseText: "", notes: [note()])
        XCTAssertTrue(ranked.candidates.isEmpty)
        XCTAssertTrue(ranked.wholeNotes.isEmpty)
    }

    func test_rank_notesListingViews_areOnlyOfferedWhole() {
        let views = graceNote + " (1) Unos sostienen el perdón total. (2) Otros niegan el perdón total."
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es el perdón?", verseText: "", notes: [note(plain: views)])
        XCTAssertTrue(ranked.candidates.isEmpty)
        XCTAssertEqual(ranked.wholeNotes.map(\.plain), [views])
    }

    func test_rank_noteWithSections_isOnlyOfferedWhole() {
        let sections = [LexiconArticle.Section(title: "San Agustín", plain: graceNote)]
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es el perdón?", verseText: "", notes: [note(sections: sections)])
        XCTAssertTrue(ranked.candidates.isEmpty)
        XCTAssertEqual(ranked.wholeNotes.count, 1)
    }

    func test_rank_wholeNotesAreCapped() {
        let views = graceNote + " (1) Unos sostienen el perdón total. (2) Otros niegan el perdón total."
        let notes = (0..<6).map { note("n\($0)", plain: views + " Extra \($0).") }
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es el perdón?", verseText: "", notes: notes)
        XCTAssertEqual(ranked.wholeNotes.count, VerseQuestionSearch.maximumWholeNotes)
    }

    func test_rank_noteWeighingOpinions_neverBecomesOneLoneSentence() {
        let views = """
        Algunos intérpretes afirman que Pablo describe aquí su vida antes de la conversión. \
        Otros sostienen que describe la lucha del creyente maduro contra el pecado que aún queda. \
        El autor prefiere la segunda lectura porque el apóstol habla en tiempo presente y se \
        deleita en la ley de Dios, algo que un inconverso jamás podría decir de sí mismo.
        """
        let ranked = VerseQuestionSearch.rank(
            question: "¿Pablo describe su vida antes de la conversión?",
            verseText: "",
            notes: [note(plain: views)]
        )
        XCTAssertTrue(ranked.candidates.isEmpty)
        XCTAssertEqual(ranked.wholeNotes.map(\.plain), [views])
    }

    func test_rank_stopRequest_endsTheSearch() {
        let ranked = VerseQuestionSearch.rank(
            question: "¿Qué es el perdón?",
            verseText: "",
            notes: [note()],
            shouldStop: { true }
        )
        XCTAssertEqual(ranked, RankedAnswerUnits())
    }

    func test_rank_bestMatchComesFirstAcrossCommentaries() {
        let strong = [
            "La gracia y la propiciación aparecen juntas en esta nota del tema central.",
            "La propiciación y la gracia vuelven a aparecer en esta segunda frase larga.",
            "Otra frase cualquiera de relleno cierra esta nota sin mencionar el asunto.",
            "Una frase más de relleno completa la extensión de esta nota del autor.",
            "Y todavía otra frase de relleno alarga la nota para que no se muestre entera."
        ].joined(separator: " ")
        let weak = "La gracia aparece en esta otra nota con bastante claridad sobre el tema."
        let notes = [note("a", commentary: "Autor A", plain: strong), note("b", commentary: "Autor B", plain: weak)]
        let ranked = VerseQuestionSearch.rank(question: "¿Gracia o propiciación?", verseText: "", notes: notes)
        XCTAssertEqual(ranked.candidates.map(\.note.commentary), ["Autor A", "Autor A", "Autor B"])
    }

    func test_rank_wholeNotesComeBestFirst() {
        let list = " (1) Primer punto del autor. (2) Segundo punto del autor."
        let weak = "La gracia aparece en esta nota larga." + list
        let strong = "La gracia y la propiciación aparecen en esta nota." + list
        let notes = [note("a", plain: weak), note("b", plain: strong)]
        let ranked = VerseQuestionSearch.rank(question: "¿Gracia o propiciación?", verseText: "", notes: notes)
        XCTAssertEqual(ranked.wholeNotes.map(\.plain), [strong, weak])
    }

    func test_rank_shortNote_isOneWholeUnit() {
        let short = "El perdón viene de Dios. Es un regalo para el creyente."
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es el perdón?", verseText: "", notes: [note(plain: short)])
        XCTAssertEqual(ranked.candidates.count, 1)
        XCTAssertNil(ranked.candidates[0].range)
        XCTAssertEqual(ranked.candidates[0].text, short)
    }

    func test_rank_skipsReferenceOnlySentences() {
        let text = graceNote + " Vea la nota sobre el perdón en Efesios capítulo uno."
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es el perdón?", verseText: "", notes: [note(plain: text)])
        XCTAssertFalse(ranked.candidates.contains { $0.text.hasPrefix("Vea") })
    }

    func test_rank_everyCommentaryGetsAShare() {
        let strong = (0..<12).map { "La fe salva y la gracia justifica al pecador en el caso número \($0) del texto." }.joined(separator: " ")
        let other = "La fe salva al pecador según enseña este autor en su comentario. " + graceNote
        let notes = [note("a", commentary: "Autor A", plain: strong), note("b", commentary: "Autor B", plain: other)]
        let ranked = VerseQuestionSearch.rank(question: "¿La fe salva por gracia?", verseText: "", notes: notes)
        XCTAssertTrue(ranked.candidates.contains { $0.note.commentary == "Autor B" })
        XCTAssertEqual(
            ranked.candidates.filter { $0.note.commentary == "Autor A" }.count,
            VerseQuestionSearch.maximumPerCommentary
        )
    }

    func test_rank_capsTheTotalSentenceCount() {
        let notes = (0..<6).map { index in
            note(
                "n\(index)",
                commentary: "Autor \(index)",
                plain: (0..<10).map { "La gracia del Señor \(index) en el punto número \($0) del pasaje." }.joined(separator: " ")
            )
        }
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es la gracia?", verseText: "", notes: notes)
        XCTAssertEqual(ranked.candidates.count, VerseQuestionSearch.maximumCandidates)
    }

    func test_rank_staysInsideTheCharacterBudget() {
        let long = "La gracia " + String(repeating: "palabra ", count: 90) + "final."
        let notes = (0..<4).map { index in
            note("n\(index)", commentary: "Autor \(index)", plain: (0..<8).map { "\(long) Punto \(index)\($0)." }.joined(separator: " Otra "))
        }
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es la gracia?", verseText: "", notes: notes)
        XCTAssertFalse(ranked.candidates.isEmpty)
        XCTAssertLessThanOrEqual(ranked.candidates.reduce(0) { $0 + $1.text.count }, KeySentences.candidateCharacterBudget)
    }

    func test_rank_dropsIdenticalSentences() {
        let notes = [note("a", commentary: "Autor A"), note("b", commentary: "Autor B")]
        let ranked = VerseQuestionSearch.rank(question: "¿Qué es el perdón?", verseText: "", notes: notes)
        XCTAssertEqual(ranked.candidates.count, 1)
    }

    func test_rank_threeKeyWords_needTwoInTheSameSentence() {
        let text = graceNote + " El perdón de la gracia llega a quien cree de verdad en el Señor."
        let ranked = VerseQuestionSearch.rank(question: "¿El perdón de la gracia es gratis?", verseText: "", notes: [note(plain: text)])
        XCTAssertFalse(ranked.isWeak)
        XCTAssertEqual(ranked.candidates.map(\.text), ["El perdón de la gracia llega a quien cree de verdad en el Señor."])
    }

    func test_rank_twoKeyWords_needOne() {
        let ranked = VerseQuestionSearch.rank(question: "¿Perdón o kilómetros?", verseText: "", notes: [note()])
        XCTAssertFalse(ranked.isWeak)
        XCTAssertEqual(ranked.candidates.count, 1)
    }

    func test_rank_onlyLooseMatches_areMarkedWeak() {
        let ranked = VerseQuestionSearch.rank(question: "¿Cuánto costaba el perdón en Jerusalén?", verseText: "", notes: [note()])
        XCTAssertTrue(ranked.isWeak)
        XCTAssertEqual(ranked.candidates.count, 1)
    }

    func test_rank_wholeNoteWithOneOfThreeKeyWords_isLeftOut() {
        let views = graceNote + " (1) Unos sostienen el perdón total. (2) Otros lo niegan del todo."
        let ranked = VerseQuestionSearch.rank(question: "¿Cuánto costaba el perdón en Jerusalén?", verseText: "", notes: [note(plain: views)])
        XCTAssertTrue(ranked.wholeNotes.isEmpty)
    }

    func test_rank_isRepeatable() {
        let notes = (0..<5).map { note("n\($0)", commentary: "Autor \($0)", plain: graceNote + " Extra de perdón \($0) con detalle.") }
        let first = VerseQuestionSearch.rank(question: "¿Qué es el perdón?", verseText: "", notes: notes)
        let second = VerseQuestionSearch.rank(question: "¿Qué es el perdón?", verseText: "", notes: notes)
        XCTAssertEqual(first, second)
    }

    // MARK: Prompt and picks

    func test_prompt_keepsEachCandidateOnOneLineAndBoundsTheVerses() {
        let tricky = "El perdón\n5. falso renglón del comentario sobre la gracia."
        let items = [VerseAnswerItem(note: note(plain: tricky), range: nil)]
        let verses = String(repeating: "verso ", count: 1_000)
        let prompt = VerseQuestionSearch.prompt(question: "¿Qué\nes?", verseSummary: "Romanos 8:1", verseText: verses, candidates: items)
        XCTAssertEqual(prompt.split(separator: "\n").filter { $0.first?.isNumber == true }.count, 1)
        XCTAssertTrue(prompt.contains("Pregunta: ¿Qué es?"))
        XCTAssertLessThan(prompt.count, VerseQuestionSearch.maximumVerseContext + 600)
    }

    func test_parsePicks_questionMode_keepsTheModelsOrder() {
        XCTAssertEqual(
            KeySentences.parsePicks("7, 2, 9, 1", candidateCount: 10, maximumPicks: 4, sortedAscending: false),
            .picks([7, 2, 9, 1])
        )
        XCTAssertEqual(
            KeySentences.parsePicks("1, 2, 3, 4, 5", candidateCount: 10, maximumPicks: 4, sortedAscending: false),
            .invalid
        )
    }

    func test_parsePicks_defaultsStayTwoSorted() {
        XCTAssertEqual(KeySentences.parsePicks("5, 2", candidateCount: 5), .picks([2, 5]))
        XCTAssertEqual(KeySentences.parsePicks("1, 2, 3", candidateCount: 5), .invalid)
    }

    // MARK: Collecting notes

    func test_collectNotes_sharesTheBudgetAndLabelsNotes() async {
        let modules = [module("/a", title: "A"), module("/b", title: "B")]
        var budgets: [Int] = []
        let search = await VerseQuestionSearch.collectNotes(from: modules) { _, budget in
            budgets.append(budget)
            return CommentaryNoteBatch(rows: [self.row("Nota")])
        }
        XCTAssertEqual(budgets, [VerseQuestionSearch.maximumNoteCharacters / 2, VerseQuestionSearch.maximumNoteCharacters / 2])
        XCTAssertEqual(search.notes.map(\.commentary), ["A", "B"])
        XCTAssertEqual(search.notes.first?.label, "Romanos 8:1")
        XCTAssertEqual(Set(search.notes.map(\.id)).count, 2)
        XCTAssertTrue(search.readEveryNote)
        XCTAssertTrue(search.readEveryCommentary)
    }

    func test_collectNotes_budgetHit_reportsPartialSearch() async {
        let search = await VerseQuestionSearch.collectNotes(from: [module("/a")]) { _, _ in
            CommentaryNoteBatch(rows: [self.row("Nota")], reachedLimit: true)
        }
        XCTAssertFalse(search.readEveryNote)
        XCTAssertTrue(search.readEveryCommentary)
    }

    func test_collectNotes_manyCommentaries_eachCanStillReadTheLongestNote() async {
        let modules = (0..<KeySentences.maximumCommentariesRead).map { module("/m\($0)") }
        var budgets = Set<Int>()
        _ = await VerseQuestionSearch.collectNotes(from: modules) { _, budget in
            budgets.insert(budget)
            return CommentaryNoteBatch()
        }
        XCTAssertEqual(budgets, [VerseQuestionSearch.minimumCommentaryBudget])
    }

    func test_collectNotes_totalBudgetSpent_stopsAndReportsIt() async {
        let modules = (0..<KeySentences.maximumCommentariesRead).map { module("/m\($0)") }
        let huge = String(repeating: "a", count: VerseQuestionSearch.maximumNoteCharacters / 2)
        var reads = 0
        let search = await VerseQuestionSearch.collectNotes(from: modules) { _, _ in
            reads += 1
            return CommentaryNoteBatch(rows: [self.row(huge)])
        }
        XCTAssertEqual(reads, 2)
        XCTAssertFalse(search.readEveryNote)
        XCTAssertTrue(search.readEveryCommentary)
    }

    func test_collectNotes_tooManyCommentaries_stopsAndReportsPartialSearch() async {
        let limit = KeySentences.maximumCommentariesRead
        let modules = (0...limit).map { module("/m\($0)") }
        var reads = 0
        let search = await VerseQuestionSearch.collectNotes(from: modules) { _, _ in
            reads += 1
            return CommentaryNoteBatch()
        }
        XCTAssertEqual(reads, limit)
        XCTAssertEqual(search.attempted, limit)
        XCTAssertFalse(search.readEveryCommentary)
        XCTAssertTrue(search.readEveryNote)
    }

    func test_collectNotes_libraryExactlyAtLimit_isComplete() async {
        let modules = (0..<KeySentences.maximumCommentariesRead).map { module("/m\($0)") }
        let search = await VerseQuestionSearch.collectNotes(from: modules) { _, _ in CommentaryNoteBatch() }
        XCTAssertTrue(search.readEveryCommentary)
    }

    func test_collectNotes_unreadableCommentary_doesNotStopTheOthers() async {
        let modules = [module("/bad", title: "Mala"), module("/good", title: "Buena")]
        let search = await VerseQuestionSearch.collectNotes(from: modules) { item, _ in
            if item.path == "/bad" { throw PickerFailure() }
            return CommentaryNoteBatch(rows: [self.row("Nota")])
        }
        XCTAssertEqual(search.unreadable, 1)
        XCTAssertEqual(search.attempted, 2)
        XCTAssertEqual(search.notes.map(\.commentary), ["Buena"])
    }

    func test_collectNotes_cancelledRead_stopsTheSearch() async {
        let modules = [module("/a"), module("/b")]
        var reads = 0
        let search = await VerseQuestionSearch.collectNotes(from: modules) { _, _ in
            reads += 1
            throw CancellationError()
        }
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(search.unreadable, 0)
    }

    func test_orderedCommentaries_readsDamagedCopiesLastButNeverDropsThem() {
        let modules = [module("/damaged", title: "Antigua"), module("/clean", title: "Clara")]
        let plain = KeySentences.orderedCommentaries(modules, activePath: nil, demoted: ["/damaged"])
        XCTAssertEqual(plain.map(\.path), ["/clean", "/damaged"])
        let chosen = KeySentences.orderedCommentaries(modules, activePath: "/damaged", demoted: ["/damaged"])
        XCTAssertEqual(chosen.map(\.path), ["/damaged", "/clean"])
    }

    func test_noteLabel_coversSingleRangeAndCrossChapter() {
        XCTAssertEqual(row("n").label, "Romanos 8:1")
        let range = CommentaryNoteRow(book: 45, chapterBegin: 8, verseBegin: 1, chapterEnd: 8, verseEnd: 9, plain: "n", sections: [])
        XCTAssertEqual(range.label, "Romanos 8:1–9")
        let cross = CommentaryNoteRow(book: 45, chapterBegin: 7, verseBegin: 1, chapterEnd: 8, verseEnd: 4, plain: "n", sections: [])
        XCTAssertEqual(cross.label, "Romanos 7:1–8:4")
    }

    // MARK: Asking

    func test_ask_validPicks_showExactSentencesInTheModelsOrder() async {
        let notes = [note(plain: manyMatchesNote)]
        let ranked = VerseQuestionSearch.rank(question: manyMatchesQuestion, verseText: "", notes: notes)
        XCTAssertGreaterThan(ranked.candidates.count, VerseQuestionSearch.maximumPicks)
        let result = await ask(manyMatchesQuestion, notes: notes, picker: QuestionPicker([.success("2, 1")]))
        let answer = result.answer
        XCTAssertEqual(answer?.kind, .chosen)
        XCTAssertEqual(answer?.items.map(\.text), [ranked.candidates[1].text, ranked.candidates[0].text])
        for item in answer?.items ?? [] {
            XCTAssertTrue(manyMatchesNote.contains(item.text))
        }
    }

    func test_ask_modelSaysZero_showsOnlyRelatedSentences() async {
        let result = await ask(manyMatchesQuestion, notes: [note(plain: manyMatchesNote)], picker: QuestionPicker([.success("0")]))
        XCTAssertEqual(result.answer?.kind, .noneChosen)
        XCTAssertEqual(result.answer?.items.count, VerseQuestionSearch.maximumClosestMatches)
    }

    func test_ask_fewMatches_showsThemAllWithoutTheModel() async {
        let picker = QuestionPicker()
        let result = await ask("¿Qué es el perdón?", notes: [note()], picker: picker)
        XCTAssertEqual(result.answer?.kind, .allMatches)
        XCTAssertEqual(result.answer?.items.map(\.text), ["El creyente recibe el perdón por medio de la fe en Cristo Jesús."])
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_ask_exactlyAsManyMatchesAsPicks_skipsTheModel() async {
        let text = ["alfa", "beta", "gamma", "delta"]
            .map { "La gracia de Dios aparece con mucha claridad en el caso llamado \($0) de esta larga nota sobre el tema central del capítulo." }
            .joined(separator: " ")
        let picker = QuestionPicker()
        let result = await ask("¿Qué es la gracia?", notes: [note(plain: text)], picker: picker)
        XCTAssertEqual(result.answer?.kind, .allMatches)
        XCTAssertEqual(result.answer?.items.count, VerseQuestionSearch.maximumPicks)
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_ask_onlyLooseMatches_neverCallsTheModel() async {
        let picker = QuestionPicker()
        let result = await ask("¿Cuánto costaba el perdón en Jerusalén?", notes: [note()], picker: picker)
        XCTAssertEqual(result.answer?.kind, .noneChosen)
        XCTAssertEqual(result.answer?.items.count, 1)
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_ask_closestMatchesAreCapped() async {
        let text = (0..<8).map { "La gracia del Señor aparece en el punto número \($0) del pasaje." }.joined(separator: " ")
        let result = await ask("¿Qué es la gracia?", notes: [note(plain: text)], picker: QuestionPicker([.success("0")]))
        XCTAssertEqual(result.answer?.items.count, VerseQuestionSearch.maximumClosestMatches)
    }

    func test_ask_injectedAnswer_neverBecomesText() async {
        let result = await ask(manyMatchesQuestion, notes: [note(plain: manyMatchesNote)], picker: QuestionPicker([.success("PIRATA")]))
        XCTAssertEqual(result.answer?.kind, .modelFailed)
        XCTAssertFalse(result.answer?.items.contains { $0.text.contains("PIRATA") } ?? true)
    }

    func test_ask_modelError_showsClosestMatches() async {
        let result = await ask(manyMatchesQuestion, notes: [note(plain: manyMatchesNote)], picker: QuestionPicker([.failure(PickerFailure())]))
        XCTAssertEqual(result.answer?.kind, .modelFailed)
        XCTAssertEqual(result.answer?.items.count, VerseQuestionSearch.maximumClosestMatches)
    }

    func test_ask_noSharedWords_neverCallsTheModel() async {
        let picker = QuestionPicker()
        let result = await ask("¿Cuántos kilómetros mide Jerusalén?", notes: [note()], picker: picker)
        XCTAssertEqual(result.answer?.kind, .noSharedWords)
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_ask_noNotes_saysSoWithoutTheModel() async {
        let picker = QuestionPicker()
        let result = await ask("¿Qué es el perdón?", notes: [], picker: picker)
        XCTAssertEqual(result.answer?.kind, .noNotes)
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_ask_everyCommentaryUnreadable_saysSo() async {
        let result = await ask("¿Qué es el perdón?", notes: [], picker: QuestionPicker(), unreadable: 2, attempted: 2)
        XCTAssertEqual(result.answer?.kind, .unreadable)
    }

    func test_ask_oneUnreadableAmongSilentCommentaries_isNoNotes() async {
        let result = await ask("¿Qué es el perdón?", notes: [], picker: QuestionPicker(), unreadable: 1, attempted: 5)
        XCTAssertEqual(result.answer?.kind, .noNotes)
        XCTAssertEqual(result.answer?.unreadableCommentaries, 1)
    }

    func test_ask_onlyWholeNotesMatch_showsThemWithoutTheModel() async {
        let views = graceNote + " (1) Unos sostienen el perdón total. (2) Otros niegan el perdón total."
        let picker = QuestionPicker()
        let result = await ask("¿Qué es el perdón?", notes: [note(plain: views)], picker: picker)
        XCTAssertEqual(result.answer?.kind, .noneChosen)
        XCTAssertEqual(result.answer?.wholeNotes.count, 1)
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_ask_keepsPartialSearchFlag() async {
        let result = await ask("¿Qué es el perdón?", notes: [note()], picker: QuestionPicker([.success("1")]), readEveryNote: false, readEveryCommentary: false)
        XCTAssertEqual(result.answer?.readEveryNote, false)
        XCTAssertEqual(result.answer?.readEveryCommentary, false)
    }

    func test_ask_blankQuestionOrNoVerses_doesNothing() async {
        let model = VerseQuestionModel()
        let picker = QuestionPicker()
        await model.ask(question: "   ", selection: [verse(45, 8, 1)], load: { (VerseNoteSearch(), "") }, picker: picker)
        XCTAssertEqual(model.phase, .idle)
        await model.ask(question: "¿Qué es?", selection: [], load: { (VerseNoteSearch(), "") }, picker: picker)
        XCTAssertEqual(model.phase, .idle)
    }

    func test_ask_cancelled_returnsToIdleWithoutTheModel() async {
        let model = VerseQuestionModel()
        let picker = QuestionPicker()
        let notes = [note()]
        let task = Task { @MainActor in
            await model.ask(
                question: "¿Qué es el perdón?",
                selection: [self.verse(45, 8, 1)],
                load: {
                    withUnsafeCurrentTask { $0?.cancel() }
                    return (VerseNoteSearch(notes: notes), "")
                },
                picker: picker
            )
        }
        await task.value
        XCTAssertEqual(model.phase, .idle)
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_ask_modelCancellation_returnsToIdle() async {
        let model = VerseQuestionModel()
        let notes = [note(plain: manyMatchesNote)]
        await model.ask(
            question: manyMatchesQuestion,
            selection: [verse(45, 8, 1)],
            load: { (VerseNoteSearch(notes: notes), "") },
            picker: QuestionPicker([.failure(CancellationError())])
        )
        XCTAssertEqual(model.phase, .idle)
    }

    func test_ask_newerQuestionWins() async {
        let model = VerseQuestionModel()
        let first = QuestionPicker([.success("1")])
        let second = QuestionPicker([.success("1")])
        let notes = [note(plain: manyMatchesNote)]
        let selection = [verse(45, 8, 1)]
        await model.ask(
            question: manyMatchesQuestion,
            selection: selection,
            load: {
                await model.ask(
                    question: "¿Qué es la gracia?",
                    selection: selection,
                    load: { (VerseNoteSearch(notes: notes), "") },
                    picker: second
                )
                return (VerseNoteSearch(notes: notes), "")
            },
            picker: first
        )
        XCTAssertTrue(first.prompts.isEmpty)
        XCTAssertEqual(second.prompts.count, 1)
        XCTAssertEqual(model.question, "¿Qué es la gracia?")
    }

    func test_ask_fourPicks_areAllShownInOrder() async {
        let notes = [note(plain: manyMatchesNote)]
        let ranked = VerseQuestionSearch.rank(question: manyMatchesQuestion, verseText: "", notes: notes)
        let result = await ask(manyMatchesQuestion, notes: notes, picker: QuestionPicker([.success("4, 1, 3, 2")]))
        XCTAssertEqual(result.answer?.kind, .chosen)
        XCTAssertEqual(
            result.answer?.items.map(\.text),
            [ranked.candidates[3].text, ranked.candidates[0].text, ranked.candidates[2].text, ranked.candidates[1].text]
        )
    }

    func test_start_thenCancel_returnsToIdle() async throws {
        let model = VerseQuestionModel()
        let picker = QuestionPicker()
        let notes = [note(plain: manyMatchesNote)]
        model.start(
            question: manyMatchesQuestion,
            selection: [verse(45, 8, 1)],
            load: {
                try? await Task.sleep(for: .seconds(30))
                return (VerseNoteSearch(notes: notes), "")
            },
            picker: picker
        )
        for _ in 0..<200 where model.phase != .searching {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(model.phase, .searching)
        model.cancel()
        for _ in 0..<400 where model.phase != .idle {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(model.phase, .idle)
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_start_newQuestionReplacesTheRunningOne() async throws {
        let model = VerseQuestionModel()
        let first = QuestionPicker([.success("1")])
        let second = QuestionPicker([.success("1")])
        let notes = [note(plain: manyMatchesNote)]
        let selection = [verse(45, 8, 1)]
        var firstWasStopped = false
        model.start(
            question: manyMatchesQuestion,
            selection: selection,
            load: {
                do {
                    try await Task.sleep(for: .seconds(30))
                } catch {
                    firstWasStopped = true
                }
                return (VerseNoteSearch(notes: notes), "")
            },
            picker: first
        )
        for _ in 0..<200 where model.phase != .searching {
            try await Task.sleep(for: .milliseconds(5))
        }
        model.start(
            question: "¿Qué es la gracia?",
            selection: selection,
            load: { (VerseNoteSearch(notes: notes), "") },
            picker: second
        )
        for _ in 0..<400 where model.question != "¿Qué es la gracia?" || model.isWorking {
            try await Task.sleep(for: .milliseconds(5))
        }
        for _ in 0..<400 where !firstWasStopped {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(firstWasStopped, "the replaced question stops working")
        XCTAssertTrue(first.prompts.isEmpty)
        XCTAssertEqual(second.prompts.count, 1)
        XCTAssertEqual(model.question, "¿Qué es la gracia?")
    }

    func test_reset_stopsARunningQuestion() async {
        let model = VerseQuestionModel()
        let picker = QuestionPicker()
        let notes = [note()]
        await model.ask(
            question: "¿Qué es el perdón?",
            selection: [verse(45, 8, 1)],
            load: {
                model.reset()
                return (VerseNoteSearch(notes: notes), "")
            },
            picker: picker
        )
        XCTAssertEqual(model.phase, .idle)
        XCTAssertTrue(picker.prompts.isEmpty)
        XCTAssertTrue(model.askedSelection.isEmpty)
    }

    // MARK: Reading a real module

    private func readNotes(
        _ db: ModuleDatabase,
        _ verses: [SelectedVerse],
        budget: Int = 10_000
    ) async throws -> CommentaryNoteBatch {
        let ordered = verses.sorted()
        return try await VerseQuestionSearch.readChapters(of: ordered, characterBudget: budget) { book, chapter, remaining in
            let raw = try db.rawCommentaryNotes(covering: ordered, book: book, chapter: chapter)
            return try ModuleDatabase.decodeCommentaryNotes(raw, book: book, rules: db.sectionRules, characterBudget: remaining)
        }
    }

    func test_commentaryNotes_readsCoveringNotesOnceAcrossChapters() async throws {
        let db = try makeCommentary([
            (45, 8, 1, 8, 1, "Nota solo del uno"),
            (45, 8, 1, 8, 9, "Nota del uno al nueve"),
            (45, 7, 1, 8, 4, "Nota de dos capítulos"),
            (45, 8, 20, 8, 20, "Nota fuera"),
            (43, 8, 2, 8, 2, "Nota de otro libro")
        ])
        let batch = try await readNotes(db, [verse(45, 8, 2), verse(45, 7, 25)])
        XCTAssertEqual(batch.rows.map(\.plain).sorted(), ["Nota de dos capítulos", "Nota del uno al nueve"])
        XCTAssertFalse(batch.reachedLimit)
    }

    func test_commentaryNotes_acrossBooks_readsEach() async throws {
        let db = try makeCommentary([
            (43, 3, 16, 3, 16, "Juan"),
            (45, 8, 1, 8, 1, "Romanos")
        ])
        let batch = try await readNotes(db, [verse(45, 8, 1), verse(43, 3, 16)])
        XCTAssertEqual(batch.rows.map(\.plain), ["Juan", "Romanos"])
    }

    func test_commentaryNotes_zeroEnds_meanASingleVerse() async throws {
        let db = try makeCommentary([(45, 8, 5, 0, 0, "Solo el cinco")])
        let hit = try await readNotes(db, [verse(45, 8, 5)], budget: 1_000)
        XCTAssertEqual(hit.rows.first?.chapterEnd, 8)
        XCTAssertEqual(hit.rows.first?.verseEnd, 5)
        let miss = try await readNotes(db, [verse(45, 8, 6)], budget: 1_000)
        XCTAssertTrue(miss.rows.isEmpty)
    }

    func test_commentaryNotes_budget_stopsAndReportsIt() async throws {
        let db = try makeCommentary([
            (45, 8, 1, 8, 1, "Primera nota del pasaje"),
            (45, 8, 2, 8, 2, "Segunda nota del pasaje")
        ])
        let batch = try await readNotes(db, [verse(45, 8, 1), verse(45, 8, 2)], budget: 30)
        XCTAssertEqual(batch.rows.count, 1)
        XCTAssertTrue(batch.reachedLimit)
    }

    func test_commentaryNotes_budgetCarriesAcrossChapters() async throws {
        let db = try makeCommentary([
            (45, 7, 1, 7, 1, "Primera nota del pasaje"),
            (45, 8, 1, 8, 1, "Segunda nota del pasaje")
        ])
        let batch = try await readNotes(db, [verse(45, 7, 1), verse(45, 8, 1)], budget: 30)
        XCTAssertEqual(batch.rows.map(\.plain), ["Primera nota del pasaje"])
        XCTAssertTrue(batch.reachedLimit)
    }

    func test_readChapters_readsEachMarkedChapterOnce() async throws {
        var read: [String] = []
        let verses = [verse(43, 3, 16), verse(45, 8, 1), verse(45, 8, 2), verse(45, 9, 1)]
        _ = try await VerseQuestionSearch.readChapters(of: verses, characterBudget: 100) { book, chapter, _ in
            read.append("\(book):\(chapter)")
            return CommentaryNoteBatch()
        }
        XCTAssertEqual(read, ["43:3", "45:8", "45:9"])
    }

    func test_readChapters_limitReached_stopsReading() async throws {
        var reads = 0
        let batch = try await VerseQuestionSearch.readChapters(
            of: [verse(45, 7, 1), verse(45, 8, 1)],
            characterBudget: 100
        ) { _, _, _ in
            reads += 1
            return CommentaryNoteBatch(rows: [self.row("Nota")], reachedLimit: true)
        }
        XCTAssertEqual(reads, 1)
        XCTAssertTrue(batch.reachedLimit)
    }

    func test_readChapters_cancelled_stopsBeforeTheNextChapter() async {
        var reads = 0
        let verses = [verse(45, 7, 1), verse(45, 8, 1)]
        let task = Task { @MainActor () -> Bool in
            do {
                _ = try await VerseQuestionSearch.readChapters(of: verses, characterBudget: 100) { _, _, _ in
                    reads += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                    return CommentaryNoteBatch()
                }
                return false
            } catch {
                return error is CancellationError
            }
        }
        let wasCancelled = await task.value
        XCTAssertTrue(wasCancelled)
        XCTAssertEqual(reads, 1)
    }

    func test_commentaryNotes_encryptedNote_throws() throws {
        let db = try makeCommentary([(45, 8, 1, 8, 1, String(repeating: "\u{1}", count: 60))])
        let raw = try db.rawCommentaryNotes(covering: [verse(45, 8, 1)], book: 45, chapter: 8)
        XCTAssertThrowsError(
            try ModuleDatabase.decodeCommentaryNotes(raw, book: 45, rules: nil, characterBudget: 10_000)
        )
    }

    // MARK: The chapter on screen

    func test_isShowingCurrentChapter_followsTheLoadedChapter() async throws {
        let keys = ["espada.book", "espada.chapter", "espada.verse", "espada.bible", "espada.bible.filename"]
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        defer { keys.forEach { UserDefaults.standard.removeObject(forKey: $0) } }

        let path = tempDir.appendingPathComponent("biblia.bbli").path
        let queue = try DatabaseQueue(path: path)
        try await queue.write { db in
            try db.execute(sql: "CREATE TABLE Details (Title TEXT, Abbreviation TEXT, Information TEXT, Version INT, OldTestament INT, NewTestament INT, Apocrypha INT, Strongs INT, RightToLeft INT)")
            try db.execute(sql: "INSERT INTO Details VALUES ('Biblia', 'B', '', 1, 1, 1, 0, 0, 0)")
            try db.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            try db.execute(sql: "INSERT INTO Bible VALUES (45, 8, 1, 'Ahora, pues, ninguna condenación hay.')")
            try db.execute(sql: "INSERT INTO Bible VALUES (45, 9, 1, 'Verdad digo en Cristo, no miento.')")
        }
        try queue.close()

        let store = ModuleStore()
        let session = StudySession()
        session.store = store
        XCTAssertFalse(session.isShowingCurrentChapter)
        session.setActiveModule(path: path, kind: .bible)
        session.goTo(book: 45, chapter: 8, verse: 1)
        await session.reloadChapter()
        XCTAssertEqual(session.chapterVerses.count, 1)
        XCTAssertTrue(session.isShowingCurrentChapter)
        session.goTo(book: 45, chapter: 9, verse: 1)
        XCTAssertFalse(session.isShowingCurrentChapter, "the list still shows chapter 8")
        await session.reloadChapter()
        XCTAssertTrue(session.isShowingCurrentChapter)
        session.handleMemoryPressure()
        XCTAssertFalse(session.isShowingCurrentChapter, "a memory warning forgets the list")
        await session.reloadChapter()
        XCTAssertTrue(session.isShowingCurrentChapter, "reloading brings it back")
    }
}
#endif
