#if ESPADA_BETA
import XCTest
@testable import Espada

private final class ScriptedPicker: KeySentencePicking, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [Result<String, Error>]
    private var recorded: [String] = []

    init(_ replies: [Result<String, Error>]) {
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

private struct ModelFailure: Error {}

private let longNote = """
Apertura de la nota con bastante contenido sobre el pasaje estudiado. \
Sentido directo del versículo explicado con detalle suficiente. \
Contexto histórico sobre el pueblo y sus costumbres antiguas. \
Aplicación de la enseñanza al creyente de manera práctica y sencilla. \
Cierre de la nota con una observación final sobre el tema tratado aquí.
"""

@MainActor
final class KeySentencesTests: XCTestCase {

    private func sentences(_ note: String) -> [String] {
        KeySentences.sentenceRanges(in: note).map { String(note[$0]) }
    }

    private func note(
        _ id: String = "a",
        plain: String = longNote,
        sections: [LexiconArticle.Section] = []
    ) -> KeySentenceNote {
        KeySentenceNote(id: id, commentary: "Comentario \(id)", label: "v.16", plain: plain, sections: sections)
    }

    private func module(_ path: String, title: String) -> ModuleInfo {
        ModuleInfo(
            path: path, filename: path, title: title, abbreviation: title,
            kind: .commentary, encrypted: false, hasStrongs: false, version: 1
        )
    }

    private func entry(_ label: String = "v.16", plain: String = longNote) -> StudyEntry {
        StudyEntry(scope: "verse", label: label, plain: plain, html: plain)
    }

    private func run(
        _ notes: [KeySentenceNote],
        picker: ScriptedPicker,
        verse: String = "Porque de tal manera amó Dios al mundo.",
        unreadable: Int = 0
    ) async -> KeySentencesModel {
        let model = KeySentencesModel()
        await model.run(
            reference: "Juan 3:16", verse: verse,
            search: KeySentences.NoteSearch(notes: notes, unreadable: unreadable, attempted: max(unreadable, notes.count)),
            picker: picker
        )
        return model
    }

    // MARK: Splitting

    func test_sentenceRanges_doNotBreakAtStudyAbbreviations() {
        let text = "La gracia de Dios se explica aquí con claridad (cp. Heb 10:29 y v. Jua 3:15) con mucho cuidado. Otra oración completa cierra esta nota breve."
        XCTAssertEqual(sentences(text), [
            "La gracia de Dios se explica aquí con claridad (cp. Heb 10:29 y v. Jua 3:15) con mucho cuidado.",
            "Otra oración completa cierra esta nota breve."
        ])
    }

    func test_sentenceRanges_doNotBreakBeforeAReferenceNumber() {
        let text = "Este punto se enseña claramente en Mt. 5:12 y también en Gen. 38:11 con mucho detalle. Otra oración completa cierra la nota."
        XCTAssertEqual(sentences(text).count, 2)
        XCTAssertTrue(sentences(text)[0].hasSuffix("con mucho detalle."))
    }

    func test_sentenceRanges_doNotBreakInsideDatesOrLanguageTags() {
        let date = "La ciudad cayó en 586 a.C. y el pueblo fue llevado cautivo a Babilonia. Otra oración completa cierra la nota."
        XCTAssertTrue(sentences(date)[0].hasSuffix("cautivo a Babilonia."))
        let tag = "La palabra usada aquí es heb. jen y significa favor inmerecido de Dios. Otra oración completa cierra la nota."
        XCTAssertTrue(sentences(tag)[0].hasSuffix("favor inmerecido de Dios."))
    }

    func test_sentenceRanges_doNotBreakAtUnlistedShortAbbreviationsBeforeLowercase() {
        for text in [
            "Hay dones que cesan, como p. ej. la fe y la profecía, no dependen del creyente mismo. Otra oración completa cierra esta nota breve.",
            "El verbo está en tiempo aor. pas. indicando una acción ya completa en el pasado. Otra oración completa cierra esta nota breve.",
            "Compare con Ro 3:21 ss. y con la enseñanza general de la carta entera. Otra oración completa cierra esta nota breve.",
            "El dicho del Señor aparece registrado claramente en Mt. y Lc. como parte del mismo discurso. Otra oración completa cierra esta nota breve."
        ] {
            XCTAssertEqual(sentences(text).count, 2, text)
            XCTAssertTrue(sentences(text)[1].hasPrefix("Otra oración"), text)
        }
    }

    func test_sentenceRanges_longLowercaseRunIsNotAHeadword() {
        let text = "La justificación es solo por la fe de Dios. y luego sigue una frase larga sin ningún punto cercano al inicio. Otra oración completa cierra esta nota breve."
        XCTAssertTrue(sentences(text)[0].hasSuffix("cercano al inicio."))
    }

    func test_sentenceRanges_innerPeriodAbbreviationBeforeAName_staysTogether() {
        let text = "La ciudad santa cayó finalmente en el año 586 a.C. Nabucodonosor la destruyó con su ejército. Otra oración completa cierra esta nota breve."
        XCTAssertEqual(sentences(text).count, 2)
        XCTAssertTrue(sentences(text)[0].hasSuffix("con su ejército."))
    }

    func test_sentenceRanges_spacedEllipsisStaysInsideTheSentence() {
        let text = "los que andan siempre conforme a los deseos de la carne … al Espíritu de Dios. Esta frase no aparece aquí en los manuscritos más antiguos."
        XCTAssertEqual(sentences(text).first, "los que andan siempre conforme a los deseos de la carne … al Espíritu de Dios.")
    }

    func test_sentenceRanges_closingEllipsisEndsTheSentence() {
        let text = "La enseñanza del pasaje queda abierta aquí… Otra oración completa cierra esta nota breve."
        XCTAssertEqual(sentences(text).count, 2)
    }

    func test_sentenceRanges_questionFollowedByLowercaseStaysTogether() {
        let text = "¿Quién podrá resistir su voluntad? dijo el apóstol en su carta. Otra oración completa cierra la nota."
        XCTAssertTrue(sentences(text)[0].hasSuffix("en su carta."))
    }

    func test_sentenceRanges_lowercaseHeadwordStartsANewSentence() {
        let text = "La justificación es solo por fe con base en la gracia de Dios. ninguna condenación. Solo ocurre tres veces en el Nuevo Testamento."
        XCTAssertEqual(sentences(text), [
            "La justificación es solo por fe con base en la gracia de Dios.",
            "ninguna condenación. Solo ocurre tres veces en el Nuevo Testamento."
        ])
    }

    func test_sentenceRanges_keepHeadwordWithItsExplanation() {
        let text = "iluminados. Habían recibido instrucción en la verdad bíblica. Entender no equivale a ser regenerados por el Espíritu."
        XCTAssertEqual(sentences(text).first, "iluminados. Habían recibido instrucción en la verdad bíblica.")
    }

    func test_sentenceRanges_trailingFragmentJoinsLastSentence() {
        let text = "Una oración suficientemente larga para quedar sola. Fin."
        XCTAssertEqual(sentences(text), [text])
    }

    func test_sentenceRanges_emptyNote_returnsNothing() {
        XCTAssertTrue(KeySentences.sentenceRanges(in: "").isEmpty)
        XCTAssertTrue(KeySentences.sentenceRanges(in: "   \n ").isEmpty)
    }

    // MARK: Planning

    func test_plan_shortNote_isShownWhole() {
        XCTAssertEqual(KeySentences.plan(for: "Judá es condenada por sus alianzas."), .showWhole(.short))
    }

    func test_plan_noteAtLimit_isShort_andOneOverIsNot() {
        let atLimit = String(repeating: "a", count: KeySentences.shortNoteLimit)
        XCTAssertEqual(KeySentences.plan(for: atLimit), .showWhole(.short))
        XCTAssertEqual(KeySentences.plan(for: atLimit + "a"), .showWhole(.fewSentences))
    }

    func test_plan_positionsInAnyListStyle_areNeverSelectedFrom() {
        for views in [
            "(1) Unos sostienen esto con firmeza. (2) Otros sostienen lo contrario con igual firmeza.",
            "1) Unos sostienen esto con firmeza. 2) Otros sostienen lo contrario con igual firmeza.",
            "1. Unos sostienen esto con firmeza. 2. Otros sostienen lo contrario con igual firmeza.",
            "(a) Unos sostienen esto con firmeza. (b) Otros sostienen lo contrario con igual firmeza.",
            "a) Unos sostienen esto con firmeza. b) Otros sostienen lo contrario con igual firmeza.",
            "I. Unos sostienen esto con firmeza. II. Otros sostienen lo contrario con igual firmeza.",
            "Primero, unos sostienen esto con firmeza. Segundo, otros sostienen lo contrario.",
            "En primer lugar, unos sostienen esto. En segundo lugar, otros sostienen lo contrario.",
            "Hay dos interpretaciones. La primera sostiene esto con firmeza. La segunda sostiene lo contrario.",
            "Primera postura: unos sostienen esto. Segunda postura: otros sostienen lo contrario."
        ] {
            XCTAssertEqual(KeySentences.plan(for: longNote + " " + views), .showWhole(.severalViews), views)
        }
    }

    func test_plan_verseNumberInReference_isNotAList() {
        let text = longNote + " Compare con Jua 3:1. Después con el capítulo 2. Fin de la cita."
        guard case .choose = KeySentences.plan(for: text) else {
            return XCTFail("a reference is not a numbered list")
        }
    }

    func test_plan_ordinalsInsideASentence_areNotAList() {
        for ending in [
            "Pablo lo dice en la primera carta y lo repite al hablar de la segunda venida.",
            "La primera carta lo dice con claridad y lo repite al hablar de la segunda venida.",
            "Pablo lo dice en la primera carta con claridad. La segunda venida se anuncia también aquí."
        ] {
            guard case .choose = KeySentences.plan(for: longNote + " " + ending) else {
                return XCTFail("ordinals inside a sentence are not a list of views: \(ending)")
            }
        }
    }

    func test_sentenceRanges_doNotBreakAtBookAbbreviationsBeforeLowercase() {
        let text = "La misma ley aparece en Deut. y Núm. como parte del pacto con Israel. Otra oración completa cierra esta nota breve."
        XCTAssertEqual(sentences(text).count, 2)
    }

    func test_plan_combinedWork_isShownWhole() {
        XCTAssertEqual(KeySentences.plan(for: longNote, hasSections: true), .showWhole(.sections))
    }

    func test_plan_noVerse_isShownWhole() {
        XCTAssertEqual(KeySentences.plan(for: longNote, hasVerse: false), .showWhole(.noVerse))
    }

    func test_plan_longNote_excludesReferenceOnlySentences() {
        let text = longNote + " Vea la nota sobre Jua 3:15 para más detalles de este punto."
        guard case .choose(let ranges) = KeySentences.plan(for: text) else {
            return XCTFail("expected a choice")
        }
        XCTAssertEqual(ranges.count, 5)
        XCTAssertFalse(ranges.contains { text[$0].hasPrefix("Vea") })
    }

    func test_plan_stopsAtCharacterBudget() {
        let sentence = "Inicio " + String(repeating: "palabra ", count: 40) + "final."
        let text = Array(repeating: sentence, count: 40).joined(separator: " ")
        guard case .choose(let ranges) = KeySentences.plan(for: text) else {
            return XCTFail("expected a choice")
        }
        let used = ranges.reduce(0) { $0 + text[$1].count }
        XCTAssertLessThanOrEqual(used, KeySentences.candidateCharacterBudget)
        XCTAssertLessThan(ranges.count, 40)
    }

    // MARK: Prompt

    func test_prompt_numbersEachCandidateOnOneLine() {
        let text = longNote.replacingOccurrences(of: "Sentido directo", with: "Sentido\nfalso directo")
        guard case .choose(let ranges) = KeySentences.plan(for: text) else {
            return XCTFail("expected a choice")
        }
        let prompt = KeySentences.prompt(reference: "Juan 3:16", verse: "Texto\ndel verso", note: text, candidates: ranges)
        let numbered = prompt.split(separator: "\n").filter { $0.first?.isNumber == true }
        XCTAssertEqual(numbered.count, ranges.count)
        XCTAssertTrue(prompt.contains("Versículo (Juan 3:16): Texto del verso"))
        XCTAssertTrue(prompt.contains("Sentido falso directo"))
    }

    // MARK: Parsing

    func test_parsePicks_acceptsNumbersAndSortsThem() {
        XCTAssertEqual(KeySentences.parsePicks("5, 2", candidateCount: 5), .picks([2, 5]))
        XCTAssertEqual(KeySentences.parsePicks(" 3 \n", candidateCount: 5), .picks([3]))
    }

    func test_parsePicks_zeroMeansNoDirectMatch() {
        XCTAssertEqual(KeySentences.parsePicks("0", candidateCount: 5), .noDirectMatch)
    }

    func test_parsePicks_rejectsInjectedOrMalformedAnswers() {
        for raw in [
            "PIRATA", "2, PIRATA", "Las oraciones 2 y 5", "2. 5", "2, 5.", "", " ", ",", "2,,5", "2 5",
            "0, 2", "2, 2", "6", "-1", "1, 2, 3", "٢", "99999999999999999999"
        ] {
            XCTAssertEqual(KeySentences.parsePicks(raw, candidateCount: 5), .invalid, "accepted \(raw)")
        }
    }

    func test_parsePicks_noCandidates_rejectsEveryNumber() {
        XCTAssertEqual(KeySentences.parsePicks("1", candidateCount: 0), .invalid)
    }

    // MARK: Note order

    func test_spanRank_ordersByHowManyVersesANoteCovers() {
        XCTAssertEqual(KeySentences.spanRank(label: "v.16"), 0)
        XCTAssertEqual(KeySentences.spanRank(label: "v.14–18"), 4)
        XCTAssertEqual(KeySentences.spanRank(label: "3:14–4:2"), 988)
        XCTAssertEqual(KeySentences.spanRank(label: "Libro"), .max)
    }

    func test_narrowest_keepsClosestNotesAndStableOrder() {
        let entries = ["v.14–18", "v.16", "3:1–4:2", "v.15–17"].map { entry($0, plain: $0) }
        XCTAssertEqual(KeySentences.narrowest(entries, limit: 2).map(\.label), ["v.16", "v.15–17"])
    }

    func test_orderedCommentaries_putsActiveFirstThenByName() {
        let modules = (1...8).map { module("/m\($0)", title: "Comentario \(9 - $0)") }
        let ordered = KeySentences.orderedCommentaries(modules, activePath: "/m3")
        XCTAssertEqual(ordered.first?.path, "/m3")
        XCTAssertEqual(ordered.count, 8)
        XCTAssertEqual(ordered[1].title, "Comentario 1")
    }

    // MARK: Finding notes

    func test_collectNotes_findsANoteLateInTheLibrary() async {
        let modules = (1...8).map { module("/m\($0)", title: "C\($0)") }
        let search = await KeySentences.collectNotes(from: modules) { [self] in
            $0.path == "/m7" ? [entry()] : []
        }
        XCTAssertEqual(search.notes.map(\.commentary), ["C7"])
        XCTAssertTrue(search.searchedAll)
    }

    func test_collectNotes_stopsOnceEnoughCommentariesHaveNotes() async {
        let modules = (1...10).map { module("/m\($0)", title: "C\($0)") }
        let search = await KeySentences.collectNotes(from: modules) { [self] _ in [entry()] }
        XCTAssertEqual(search.notes.count, KeySentences.maximumCommentaries)
    }

    func test_collectNotes_readLimit_isReportedAsPartialSearch() async {
        let total = KeySentences.maximumCommentariesRead + 2
        let modules = (1...total).map { module("/m\($0)", title: "C\($0)") }
        let reads = ReadCounter()
        let search = await KeySentences.collectNotes(from: modules) { _ in
            reads.add()
            return []
        }
        XCTAssertEqual(reads.count, KeySentences.maximumCommentariesRead)
        XCTAssertFalse(search.searchedAll)
    }

    func test_collectNotes_libraryExactlyAtLimit_isAFullSearch() async {
        let modules = (1...KeySentences.maximumCommentariesRead).map { module("/m\($0)", title: "C\($0)") }
        let search = await KeySentences.collectNotes(from: modules) { _ in [] }
        XCTAssertTrue(search.searchedAll)
    }

    func test_collectNotes_unreadableCommentary_doesNotStopTheOthers() async {
        let modules = [module("/bad", title: "A"), module("/good", title: "B")]
        let search = await KeySentences.collectNotes(from: modules) { [self] in
            if $0.path == "/bad" { throw ModelFailure() }
            return [entry()]
        }
        XCTAssertEqual(search.unreadable, 1)
        XCTAssertEqual(search.notes.map(\.commentary), ["B"])
    }

    func test_collectNotes_keepsAtMostTwoClosestNotesPerCommentary() async {
        let modules = [module("/m", title: "C")]
        let search = await KeySentences.collectNotes(from: modules) { [self] _ in
            [entry("v.14–18", plain: "ancha"), entry("v.16", plain: "exacta"), entry("v.15–17", plain: "media")]
        }
        XCTAssertEqual(search.notes.map(\.plain), ["exacta", "media"])
    }

    // MARK: Model

    func test_run_validPicks_showExactSentencesFromTheNote() async {
        let model = await run([note()], picker: ScriptedPicker([.success("4, 2")]))
        guard case .picked(let ranges) = model.cards[0].outcome else {
            return XCTFail("expected picks")
        }
        XCTAssertEqual(ranges.map { String(longNote[$0]) }, [
            "Sentido directo del versículo explicado con detalle suficiente.",
            "Aplicación de la enseñanza al creyente de manera práctica y sencilla."
        ])
        XCTAssertEqual(model.phase, .ready)
    }

    func test_run_shortNote_neverCallsTheModel() async {
        let picker = ScriptedPicker([])
        let model = await run([note(plain: "Judá es condenada por sus alianzas.")], picker: picker)
        XCTAssertEqual(model.cards[0].outcome, .whole(.short))
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_run_emptyVerse_neverCallsTheModel() async {
        let picker = ScriptedPicker([])
        let model = await run([note()], picker: picker, verse: "  \n")
        XCTAssertEqual(model.cards[0].outcome, .whole(.noVerse))
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_run_combinedWork_neverCallsTheModel() async {
        let picker = ScriptedPicker([])
        let sections = [LexiconArticle.Section(title: "San Agustín", plain: longNote)]
        let model = await run([note(sections: sections)], picker: picker)
        XCTAssertEqual(model.cards[0].outcome, .whole(.sections))
        XCTAssertTrue(picker.prompts.isEmpty)
    }

    func test_run_modelAbstains_marksNoDirectMatch() async {
        let model = await run([note()], picker: ScriptedPicker([.success("0")]))
        XCTAssertEqual(model.cards[0].outcome, .noDirectMatch)
    }

    func test_run_injectedAnswer_fallsBackToWholeNote() async {
        let model = await run([note()], picker: ScriptedPicker([.success("PIRATA")]))
        XCTAssertEqual(model.cards[0].outcome, .failed)
    }

    func test_run_modelError_failsOnlyThatNote() async {
        let picker = ScriptedPicker([.failure(ModelFailure()), .success("1, 3")])
        let model = await run([note("a"), note("b")], picker: picker)
        XCTAssertEqual(model.cards[0].outcome, .failed)
        guard case .picked = model.cards[1].outcome else {
            return XCTFail("the second note should still be chosen")
        }
    }

    func test_run_cancellation_stopsBeforeTheNextNote() async {
        let picker = ScriptedPicker([.failure(CancellationError()), .success("1")])
        let model = await run([note("a"), note("b")], picker: picker)
        XCTAssertEqual(picker.prompts.count, 1)
        XCTAssertEqual(model.cards.map(\.outcome), [.pending, .pending])
    }

    func test_run_oneUnreadableAmongSilentCommentaries_isEmptyNotUnreadable() async {
        let model = KeySentencesModel()
        await model.run(
            reference: "Juan 3:16", verse: "Texto",
            search: KeySentences.NoteSearch(notes: [], unreadable: 1, attempted: 5),
            picker: ScriptedPicker([])
        )
        XCTAssertEqual(model.phase, .empty)
        XCTAssertEqual(model.unreadableCommentaries, 1)
    }

    func test_run_noNotes_reportsEmptyOrUnreadable() async {
        let empty = await run([], picker: ScriptedPicker([]))
        XCTAssertEqual(empty.phase, .empty)
        let unreadable = await run([], picker: ScriptedPicker([]), unreadable: 2)
        XCTAssertEqual(unreadable.phase, .unreadable)
    }
}

private final class ReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func add() {
        lock.lock()
        value += 1
        lock.unlock()
    }
}
#endif
