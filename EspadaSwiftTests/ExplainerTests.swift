import EspadaGemma
import EspadaVoz
import XCTest
@testable import Espada

/// «Explicar» without the model: a stand-in writes in its place. The texts are invented.
@MainActor
final class ExplainerTests: XCTestCase {
    private typealias StandIn = ExplainStandIn
    nonisolated private static let text = ExplainStandIn.text
    nonisolated private static let answer = ExplainStandIn.answer
    private let first = ExplainedLine(phrase: "El río crecía cada primavera", meaning: "En primavera el río subía")
    private let second = ExplainedLine(phrase: "Nadie discutía con el agua", meaning: "Contra el agua no se podía hacer nada")

    private var folder: URL!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        folder = .temporaryDirectory.appending(path: "explicar-\(UUID().uuidString)")
        defaults = UserDefaults(suiteName: folder.lastPathComponent)
    }
    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: folder.lastPathComponent)
        try? FileManager.default.removeItem(at: folder)
    }

    private func make(
        _ maker: StandIn, hasModel: Bool = true, rest: Duration = .seconds(60), freeSpace: Int64 = .max
    ) throws -> Explainer {
        let files = VoiceFiles(
            folder: folder.appending(path: "modelo"), files: [.init(path: "m", bytes: 3, sha256: "")],
            source: URL(string: "https://example.invalid/")!, name: "prueba-explicar")
        if hasModel {
            try FileManager.default.createDirectory(at: files.folder, withIntermediateDirectories: true)
            try Data([1, 2, 3]).write(to: files.folder.appending(path: "m"))
        }
        return Explainer(folder: folder, maker: maker, files: files, defaults: defaults, rest: rest) { freeSpace }
    }
    /// What the engine leaves there the first time.
    private func prepare(_ file: String? = nil) throws {
        let prepared = folder.appending(path: "preparado")
        try FileManager.default.createDirectory(at: prepared, withIntermediateDirectories: true)
        if let file { try Data().write(to: prepared.appending(path: file)) }
    }
    private func text(_ text: String = ExplainerTests.text) -> ExplainableText {
        ExplainableText(book: "Cuentos", sections: [("", text)])
    }
    private func until(_ what: String, line: UInt = #line, _ test: () async -> Bool) async {
        for _ in 0..<250 { if await test() { return }; try? await Task.sleep(for: .milliseconds(10)) }
        XCTFail("never: \(what)", line: line)
    }
    /// Its card opened; and asked for, as the card does when it comes on the screen.
    @discardableResult
    private func open(_ id: String = "a", _ text: ExplainableText? = nil, in explainer: Explainer, line: UInt = #line) async throws -> ExplainQuestion {
        explainer.toggle(id) { text ?? self.text() }
        await until("read", line: line) { explainer.cards[id]?.question != nil }
        let question = try XCTUnwrap(explainer.cards[id]?.question, line: line)
        await explainer.explain(question)
        return question
    }

    // MARK: - An explanation

    func test_linesComeOneByOne_andStay() async throws {
        let maker = StandIn(allowed: 0), explainer = try make(maker)
        let question = try await open(in: explainer)
        XCTAssertTrue(explainer.isOpen("a"))
        XCTAssertTrue(question.asked.contains("Cuentos") && question.asked.contains(Self.text))
        await until("begun") { explainer.answers[question.asked] == .writing([]) }
        await maker.allow(1)
        await until("one line") { explainer.answers[question.asked] == .writing([self.first]) }
        await maker.allow(nil)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }

        // Its phrase is lit until it is touched again.
        explainer.touch(first, in: "a")
        XCTAssertEqual(explainer.cards["a"]?.touched, first)
        explainer.touch(second, in: "a")
        XCTAssertEqual(explainer.cards["a"]?.touched, second)
        explainer.touch(second, in: "a")
        XCTAssertNil(explainer.cards["a"]?.touched)

        // Closed and opened: there at once.
        explainer.toggle("a") { XCTFail("nothing to read to close it"); return self.text() }
        XCTAssertFalse(explainer.isOpen("a"))
        try await open(in: explainer)
        let asked = await maker.asked
        XCTAssertEqual(asked.count, 1)
    }

    func test_itIsKept_alsoAfterTheAppWasClosed_andWithoutTheModel() async throws {
        func isLeftOutOfTheBackup() throws -> Bool? {
            try URL(filePath: folder.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }
        let explainer = try make(StandIn())
        XCTAssertEqual(try isLeftOutOfTheBackup(), false)
        let question = try await open(in: explainer)
        await until("kept") { FileManager.default.fileExists(atPath: self.folder.appending(path: "explicaciones.json").path) }
        // (It is the text of the reader's books, said otherwise.)
        XCTAssertEqual(try isLeftOutOfTheBackup(), true)
        try FileManager.default.removeItem(at: folder.appending(path: "modelo"))
        let maker = StandIn(), later = try make(maker, hasModel: false)
        XCTAssertFalse(later.isReady)
        try await open(in: later)
        XCTAssertEqual(later.answers[question.asked], .whole([first, second]))
        let asked = await maker.asked
        XCTAssertEqual(asked, [])
    }

    func test_oneAtATime_inTheirOrder() async throws {
        let maker = StandIn(allowed: 0), explainer = try make(maker)
        let texts = ["Uno. ", "Dos. ", "Tres. "].map { $0 + Self.text }
        var questions: [ExplainQuestion] = []
        for (n, text) in texts.enumerated() { questions.append(try await open("\(n)", self.text(text), in: explainer)) }
        // Asked for again, as by a card that comes back on the screen.
        await explainer.explain(questions[1])
        await until("first") { await maker.asked.count == 1 }
        await maker.allow(nil)
        await until("all") { questions.allSatisfy { explainer.answers[$0.asked] == .whole([self.first, self.second]) } }
        let asked = await maker.asked
        XCTAssertEqual(asked, questions.map(\.asked))
    }

    func test_closed_itStops_andWhoeverWaitsIsNext() async throws {
        let maker = StandIn(allowed: 0), explainer = try make(maker)
        let one = try await open("1", text("Uno. " + Self.text), in: explainer)
        let two = try await open("2", text("Dos. " + Self.text), in: explainer)
        let three = try await open("3", text("Tres. " + Self.text), in: explainer)
        await until("begun") { await maker.asked == [one.asked] }
        explainer.toggle("2") { self.text() }
        explainer.toggle("1") { self.text() }
        await until("the third") { await maker.asked == [one.asked, three.asked] }
        XCTAssertNil(explainer.answers[one.asked])
        XCTAssertNil(explainer.answers[two.asked])
    }

    /// The first request is still ending when the second for the same text comes.
    func test_closedAndOpenedAtOnce_itIsStillWritten() async throws {
        let maker = StandIn(allowed: 0, slowToStop: .milliseconds(150)), explainer = try make(maker)
        let question = try await open(in: explainer)
        await until("begun") { await maker.asked.count == 1 }
        explainer.toggle("a") { self.text() }
        try await open(in: explainer)
        await maker.allow(nil)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        let asked = await maker.asked
        XCTAssertEqual(asked.count, 2)
    }

    func test_anotherPart_takesThePlaceOfTheOneBefore() async throws {
        let sentence = "El río crecía cada primavera. Nadie discutía con el agua. "
        let maker = StandIn(allowed: 0), explainer = try make(maker)
        let long = ExplainableText(book: "Cuentos", sections: [("Uno", String(repeating: sentence, count: 45)), ("Dos", String(repeating: sentence, count: 40))])
        let one = try await open("a", long, in: explainer)
        XCTAssertEqual(explainer.cards["a"]?.questions.map(\.title), ["Uno", "Dos"])
        await until("begun") { await maker.asked == [one.asked] }
        explainer.show(part: 2, of: "a")
        explainer.show(part: 1, of: "a")
        let two = try XCTUnwrap(explainer.cards["a"]?.question)
        XCTAssertEqual(two.title, "Dos")
        await explainer.explain(two)
        await until("the second") { await maker.asked == [one.asked, two.asked] }
        await maker.allow(nil)
        await until("whole") { explainer.answers[two.asked] == .whole([self.first, self.second]) }
        XCTAssertNil(explainer.answers[one.asked])
    }

    func test_theSameTextInTwoCards_isWrittenOnce_andGoesOnForTheOther() async throws {
        let maker = StandIn(allowed: 0), explainer = try make(maker)
        let question = try await open("a", in: explainer)
        try await open("b", in: explainer)
        await until("begun") { await maker.asked.count == 1 }
        explainer.toggle("a") { self.text() }
        await maker.allow(nil)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        let asked = await maker.asked
        XCTAssertEqual(asked.count, 1)
    }

    func test_aTextWithNothingInIt_opensNoCard() async throws {
        let explainer = try make(StandIn())
        explainer.toggle("a") { self.text(" \n ") }
        await until("closed") { !explainer.isOpen("a") }
    }

    /// With the screen dark iOS stops it, and what it was preparing is spoiled. It may have to prepare
    /// all of it once more when it already seemed done.
    func test_theScreenStaysAwake_whileItWrites() async throws {
        try prepare(GemmaModel.proof)
        let maker = StandIn(allowed: 0), explainer = try make(maker)
        XCTAssertTrue(explainer.isPrepared)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        let question = try await open(in: explainer)
        await until("begun") { explainer.answers[question.asked] == .writing([]) }
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        await maker.allow(nil)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        await until("as before") { !UIApplication.shared.isIdleTimerDisabled }
    }

    // MARK: - What can go wrong

    func test_nonsense_isTriedAgainFromTheStart_once() async throws {
        let maker = StandIn { _, time in time == 2 ? ExplainerTests.answer : "<pad> la la = la" }
        let explainer = try make(maker)
        // The first time what it had prepared may have been spoiled.
        let question = try await open(in: explainer)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        let other = try await open("b", text("Otro. " + Self.text), in: explainer)
        await until("said") { explainer.answers[other.asked] == .problem(.nothingSure) }
        let startsOver = await maker.startsOver
        XCTAssertEqual(startsOver, 1)
    }

    /// It leaves the front while it is prepared, and what it prepared is spoiled again: not only once.
    func test_brokenOffByTheApp_itMayStartOverAgain() async throws {
        let maker = StandIn { _, _ in "<pad>" }, explainer = try make(maker)
        for times in 1...2 {
            let question = try await open("\(times)", text("\(times). " + Self.text), in: explainer)
            await until("said") { explainer.answers[question.asked] == .problem(.nothingSure) }
            let startsOver = await maker.startsOver
            XCTAssertEqual(startsOver, times)
            await maker.allow(0)
            try await open("later \(times)", text("Luego \(times). " + Self.text), in: explainer)
            await until("begun") { await maker.asked.count == 3 * times }
            explainer.pause()
            await maker.allow(nil)
            await until("broken off") { explainer.answers.values.allSatisfy { $0 != .writing([]) } }
            explainer.comeBack()
        }
    }

    func test_nothingThatStandsInTheBook_isSaid() async throws {
        let maker = StandIn { question, _ in question.contains("Otro") ? "«El río se secó» = no llovía" : ExplainerTests.answer }
        let explainer = try make(maker)
        // Something was explained with what is prepared, so that is good.
        try prepare()
        let question = try await open(in: explainer)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        // (And the next is not announced as the first.)
        await until("prepared") { explainer.isPrepared }
        let other = try await open("b", text("Otro. " + Self.text), in: explainer)
        await until("said") { explainer.answers[other.asked] == .problem(.nothingSure) }
        // Nothing is prepared again for it.
        let startsOver = await maker.startsOver
        XCTAssertEqual(startsOver, 0)
        // The same text would get the same words: it isn't tried again.
        explainer.toggle("b") { self.text() }
        try await open("b", text("Otro. " + Self.text), in: explainer)
        let asked = await maker.asked
        XCTAssertEqual(asked.count, 2)
        // Nor is it kept.
        let later = try make(StandIn())
        await later.explain(other)
        XCTAssertNotEqual(later.answers[other.asked], .whole([]))
    }

    func test_itDoesNotOpen_whatItPreparedIsMadeAgainOnce() async throws {
        let maker = StandIn { _, time in if time == 1 { throw GemmaError.cannotOpen("x") } else { return ExplainerTests.answer } }
        var explainer = try make(maker), question = try await open(in: explainer)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        var startsOver = await maker.startsOver
        XCTAssertEqual(startsOver, 1)

        // It was not that: it is said, and not done a second time.
        let broken = StandIn { _, _ in throw GemmaError.cannotOpen("x") }
        explainer = try make(broken)
        question = try await open("b", text("Otro. " + Self.text), in: explainer)
        for times in [2, 3] {
            await until("said") { explainer.answers[question.asked] == .problem(.cannotOpen) }
            let asked = await broken.asked
            XCTAssertEqual(asked.count, times)
            explainer.again(question)
            await explainer.explain(question)
        }
        startsOver = await broken.startsOver
        XCTAssertEqual(startsOver, 1)
        XCTAssertFalse(Explainer.Problem.cannotOpen.message.isEmpty)
    }

    func test_problemsAreSaid_andTriedAgain() async throws {
        let cases: [(Error, Explainer.Problem)] = [
            (GemmaError.tooLittleMemory, .tooLittleMemory), (GemmaError.tooLittleRoom, .tooLittleRoom),
            (GemmaError.tooLittleSpace, .tooLittleSpace), (GemmaError.failed("x"), .broke), (GemmaError.stuck, .stuck),
            (CocoaError(.fileWriteOutOfSpace), .broke)
        ]
        for (n, (error, problem)) in cases.enumerated() {
            let maker = StandIn { _, time in if time < 3 { throw error } else { return ExplainerTests.answer } }
            let explainer = try make(maker), text = text("\(n). " + Self.text)
            let question = try await open("a", text, in: explainer)
            await until("\(problem)") { explainer.answers[question.asked] == .problem(problem) }
            XCTAssertFalse(problem.message.isEmpty)
            XCTAssertEqual(explainer.closeSoon(), problem == .broke, "\(problem): what did not open holds no memory")
            // The card asks again whenever it comes back on the screen: nothing happens by itself.
            await explainer.explain(question)
            // With its button, and by opening the card again.
            let visit = explainer.visit
            explainer.again(question)
            XCTAssertGreaterThan(explainer.visit, visit)
            await explainer.explain(question)
            await until("\(problem) again") { explainer.answers[question.asked] == .problem(problem) }
            explainer.toggle("a") { text }
            try await open("a", text, in: explainer)
            await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
            let asked = await maker.asked
            XCTAssertEqual(asked.count, 3)
        }
    }

    // MARK: - Its place in the app

    func test_theAppLeavesTheFront_itIsAskedForAgainWhenItIsBack() async throws {
        let maker = StandIn(allowed: 0), explainer = try make(maker)
        let question = try await open(in: explainer)
        await until("begun") { await maker.asked.count == 1 }
        explainer.pause()
        explainer.leave()
        await until("memory given back") { await !maker.isOpen }
        await until("broken off") { explainer.answers[question.asked] == nil }
        // Nothing begins out there.
        await explainer.explain(question)
        var asked = await maker.asked
        XCTAssertEqual(asked.count, 1)

        let visit = explainer.visit
        explainer.comeBack()
        XCTAssertEqual(explainer.visit, visit + 1, "its card asks again")
        explainer.comeBack()
        XCTAssertEqual(explainer.visit, visit + 1)
        await maker.allow(nil)
        await explainer.explain(question)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        asked = await maker.asked
        XCTAssertEqual(asked.count, 2)
    }

    /// Notification Centre pulled down and let go: the app is back before the answer has ended.
    func test_backBeforeItHasStopped() async throws {
        let maker = StandIn(allowed: 0, slowToStop: .milliseconds(150)), explainer = try make(maker)
        let question = try await open(in: explainer)
        await until("begun") { await maker.asked.count == 1 }
        explainer.pause()
        explainer.comeBack()
        await explainer.explain(question)
        await maker.allow(nil)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        let asked = await maker.asked
        XCTAssertEqual(asked.count, 2)
    }

    func test_whatFailsBecauseTheAppLeft_isNoProblem() async throws {
        let maker = StandIn(allowed: 0, complaint: .cannotOpen("the GPU is not to be used")), explainer = try make(maker)
        let question = try await open(in: explainer)
        await until("begun") { await maker.asked.count == 1 }
        explainer.pause()
        await until("broken off") { explainer.answers[question.asked] == nil }
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(explainer.answers[question.asked])
    }

    func test_rodrigoReads_itWaitsUntilHeIsDone() async throws {
        let maker = StandIn(allowed: 0, slowToStop: .milliseconds(50)), explainer = try make(maker)
        var isReading = false, wasStopped = false
        explainer.voiceIsInTheWay = { isReading }
        explainer.stopVoice = { isReading = false; wasStopped = true }
        // He begins while it writes.
        let question = try await open(in: explainer)
        let waiting = try await open("b", text("Otro. " + Self.text), in: explainer)
        await until("begun") { await maker.asked.count == 1 }
        isReading = true
        await explainer.makeRoom()
        // He gets it once it is there.
        let isOpen = await maker.isOpen
        XCTAssertFalse(isOpen)
        XCTAssertEqual(explainer.answers[question.asked], .problem(.voiceIsReading))
        XCTAssertEqual(explainer.answers[waiting.asked], .problem(.voiceIsReading))
        await explainer.explain(question)
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(explainer.answers[question.asked], .problem(.voiceIsReading))
        // One asked for while he reads.
        let late = try await open("c", text("Tercero. " + Self.text), in: explainer)
        await until("said") { explainer.answers[late.asked] == .problem(.voiceIsReading) }
        var asked = await maker.asked
        XCTAssertEqual(asked.count, 1)

        // Stopped for it.
        await maker.allow(nil)
        explainer.again(question, stopsReading: true)
        XCTAssertTrue(wasStopped)
        await explainer.explain(question)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        // The others come by themselves, now that he is done.
        await explainer.explain(waiting)
        await until("whole too") { explainer.answers[waiting.asked] == .whole([self.first, self.second]) }
        asked = await maker.asked
        XCTAssertEqual(asked.count, 3)
    }

    func test_littleMemory_itFinishesTheOneItWrites() async throws {
        let maker = StandIn(allowed: 0), explainer = try make(maker)
        XCTAssertFalse(explainer.closeSoon(), "it holds none")
        let question = try await open(in: explainer)
        let waiting = try await open("b", text("Otro. " + Self.text), in: explainer)
        await until("begun") { await maker.asked.count == 1 }
        XCTAssertTrue(explainer.closeSoon())
        XCTAssertEqual(explainer.answers[waiting.asked], .problem(.tooLittleMemory))
        await until("told") { await maker.closings == 1 }
        await maker.allow(nil)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        await until("closed") { await !maker.isOpen }
        // (Asked once: asking closes it.)
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(explainer.closeSoon(), "it holds none")
    }

    /// The warning comes while it finds out that what it had prepared is spoiled. For the second try it
    /// is opened once more.
    func test_littleMemory_whenItHasToStartOver_itIsClosedAllTheSame() async throws {
        let maker = StandIn(allowed: 0) { _, time in time == 1 ? "<pad>" : ExplainerTests.answer }, explainer = try make(maker)
        let question = try await open(in: explainer)
        await until("begun") { await maker.asked.count == 1 }
        XCTAssertTrue(explainer.closeSoon())
        await until("told") { await maker.closings == 1 }
        await maker.allow(nil)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        let startsOver = await maker.startsOver
        XCTAssertEqual(startsOver, 1)
        await until("closed") { await !maker.isOpen }
    }

    func test_itsMemoryIsGivenBack_aWhileAfterTheLast() async throws {
        let maker = StandIn(), explainer = try make(maker, rest: .milliseconds(200))
        try await open("1", text("Uno. " + Self.text), in: explainer)
        await until("closed") { await maker.closings == 1 }
        // Another within that time: it stays open for it.
        let two = try await open("2", text("Dos. " + Self.text), in: explainer)
        await until("whole") { explainer.answers[two.asked] == .whole([self.first, self.second]) }
        try? await Task.sleep(for: .milliseconds(120))
        let three = try await open("3", text("Tres. " + Self.text), in: explainer)
        await until("whole") { explainer.answers[three.asked] == .whole([self.first, self.second]) }
        try? await Task.sleep(for: .milliseconds(120))
        let closings = await maker.closings
        XCTAssertEqual(closings, 1, "it was closed while it was needed")
        await until("closed again") { await maker.closings == 2 }
    }

    // MARK: - The model

    func test_withoutTheModel_nothingIsAsked_andTheCardStaysOpen() async throws {
        let maker = StandIn(), explainer = try make(maker, hasModel: false)
        let question = try await open(in: explainer)
        XCTAssertNil(explainer.answers[question.asked])
        XCTAssertTrue(explainer.isOpen("a"))
        let asked = await maker.asked
        XCTAssertEqual(asked, [])
    }

    func test_withoutSpace_itSaysHowMuchIsNeeded() throws {
        let explainer = try make(StandIn(), hasModel: false, freeSpace: 1_000_000_000)
        explainer.downloadModel()
        XCTAssertNil(explainer.download)
        XCTAssertTrue(explainer.downloadProblem?.contains(Explainer.size(explainer.bytesInUse)) == true)
        XCTAssertNil(defaults.object(forKey: "gemma.descargando"))
    }

    func test_aDownloadLeftOnItsWay_isJoinedAtTheNextStart() async throws {
        // (The file is there: it is over at once.)
        let explainer = try make(StandIn())
        explainer.goOnWithDownload()
        XCTAssertNil(explainer.download, "nobody had asked for it")
        defaults.set(true, forKey: "gemma.descargando")
        let visit = explainer.visit
        explainer.goOnWithDownload()
        XCTAssertNotNil(explainer.download)
        await until("over") { explainer.download == nil }
        XCTAssertNil(defaults.object(forKey: "gemma.descargando"))
        XCTAssertGreaterThan(explainer.visit, visit, "the open cards waited for it")
    }

    func test_removed_itStops_andTheExplanationsStay() async throws {
        let maker = StandIn(), explainer = try make(maker)
        let question = try await open(in: explainer)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        explainer.removeModel()
        XCTAssertFalse(explainer.isReady)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "modelo").path))
        await until("what it had prepared is gone too") { await maker.startsOver == 1 }
        XCTAssertEqual(explainer.answers[question.asked], .whole([first, second]))
        let other = try await open("b", text("Otro. " + Self.text), in: explainer)
        XCTAssertNil(explainer.answers[other.asked])
    }

    /// The app was closed after the model was deleted, and before this was.
    func test_whatWasPrepared_doesNotOutliveTheModel() throws {
        try prepare("weights")
        _ = try make(StandIn())
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: "preparado/weights").path))
        try FileManager.default.removeItem(at: folder.appending(path: "modelo"))
        _ = try make(StandIn(), hasModel: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "preparado").path))
    }

    func test_onlyTheNewestAreKept() async {
        let kept = KeptExplanations(file: folder.appending(path: "k.json"), most: 3)
        for n in 1...5 { await kept.keep([ExplainedLine(phrase: "f\(n)", meaning: "m")], for: "\(n)") }
        let again = KeptExplanations(file: folder.appending(path: "k.json"))
        for n in 1...5 {
            let lines = await again.lines(for: "\(n)")
            XCTAssertEqual(lines?.first?.phrase, n > 2 ? "f\(n)" : nil)
        }
    }

    /// Times, memory and problems: not a word of the reader's books.
    func test_theLogHoldsNoText_andStaysShort() async throws {
        let explainer = try make(StandIn(), rest: .milliseconds(20))
        let question = try await open(in: explainer)
        await until("whole") { explainer.answers[question.asked] == .whole([self.first, self.second]) }
        var log = ""
        await until("written down") {
            log = (try? String(contentsOf: self.folder.appending(path: "registro.txt"), encoding: .utf8)) ?? ""
            return log.contains("cerrado")
        }
        XCTAssertTrue(log.contains("empieza") && log.contains("termina"), log)
        for word in ["río", "agua", "Cuentos"] { XCTAssertFalse(log.contains(word), word) }

        let short = ExplainLog(file: folder.appending(path: "r.txt"), most: 3)
        for n in 1...5 { await short.add("n\(n)") }
        let lines = try String(contentsOf: folder.appending(path: "r.txt"), encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines.last?.hasSuffix("n5") == true)
    }

    // MARK: - What it is asked

    func test_aNote_isAskedAboutWithItsVerse() async {
        let session = StudySession()
        session.book = 43
        session.chapter = 3
        session.verse = 16
        session.chapterVerses = (1...36).map { VerseRow(verse: $0, raw: "Versículo \($0).", tokens: [], plain: "Versículo \($0).") }
        func asked(_ scope: String, _ label: String) async -> String {
            await ExplainableText(StudyEntry(scope: scope, label: label, plain: "Una nota. Véase John 1:1.", html: ""), book: "Notas", in: session)
                .questions().map(\.asked).joined()
        }
        let one = await asked("verse", "v.16"), several = await asked("verse", "v.14–21")
        let chapter = await asked("chapter", "Capítulo 3"), book = await asked("book", "Libro")
        XCTAssertTrue(one.hasPrefix("Versículo, Juan 3:16: «Versículo 16.»\n\nTexto del libro (Notas): «Una nota."), one)
        // The references as they stand on the screen.
        XCTAssertTrue(one.contains("Véase Juan 1:1."), one)
        // The first of them, wherever the reader is.
        XCTAssertTrue(several.hasPrefix("Versículo, Juan 3:14-17: «Versículo 14. Versículo 15. Versículo 16. Versículo 17.»"), several)
        session.verse = 20
        let again = await asked("verse", "v.14–21")
        XCTAssertEqual(again, several)
        XCTAssertTrue(chapter.hasPrefix("Texto del libro (Notas, «Juan 3»)"), chapter)
        XCTAssertTrue(book.hasPrefix("Texto del libro (Notas, «Juan»)"), book)
    }

    func test_versesOfANote() {
        func check(_ label: String, _ verse: Int, _ expected: ClosedRange<Int>, line: UInt = #line) {
            XCTAssertEqual(ExplainableText.verses(of: label, or: verse), expected, line: line)
        }
        check("v.16", 16, 16...16)
        check("v.14–16", 15, 14...16)
        check("v.1–36", 1, 1...4)
        check("v.1–36", 20, 1...4)
        check("v.14–36", 36, 14...17)
        check("v.3–4", 4, 3...4)
        check("Nota uno", 7, 7...7)
    }

    func test_anArticle_isAskedAboutWithItsWord_inItsSections() async {
        let entry = DictEntry(topic: "ALDEA", plain: "Todo junto.", html: "")
        let plain = await ExplainableText(entry, sections: [], book: "Dic").questions()
        XCTAssertEqual(plain.map(\.asked), ["Texto del libro (Dic, «ALDEA»): «Todo junto.»\n\nExplícame el texto del libro."])
        let sections = [LexiconArticle.Section(title: "Uno", plain: "Texto uno."), LexiconArticle.Section(title: "Dos", plain: "Texto dos.")]
        let cut = await ExplainableText(entry, sections: sections, book: "Dic").questions()
        XCTAssertEqual(cut.map(\.text), ["Uno\nTexto uno.\n\nDos\nTexto dos."])
        XCTAssertTrue(DictEntry(topic: "A", plain: "Véase ALDEA.", html: "").isBare)
        XCTAssertFalse(DictEntry(topic: "A", plain: Self.text, html: "").isBare)
        let references = (1...40).map { "Gn \($0):\($0 + 3)" }.joined(separator: ", ")
        XCTAssertTrue(DictEntry(topic: "A", plain: references, html: "").isBare)
        // A concordance, short or so long that it comes in pieces.
        let verses = (1...12).map { "Gn 5:\($0) Tomás llevó la b al otro lado del río, y H12\($0) ." }.joined(separator: "\n")
        XCTAssertTrue(DictEntry(topic: "BARCA", plain: verses, html: "").isBare)
        let long = LongEntry(LongEntryTests.concordance(verses: 3_000), rules: nil)
        XCTAssertFalse(long.isWhole)
        XCTAssertTrue(DictEntry(topic: "DIOS", plain: long.beginning, html: "", long: long).isBare)
        let story = LongEntry((1...3_000).map { "<p>\(Self.text) Es la frase número \($0).</p>" }.joined(), rules: nil)
        XCTAssertFalse(DictEntry(topic: "BARCA", plain: story.beginning, html: "", long: story).isBare)
    }

    /// All of it, though the reader has only seen its beginning; and in no more time than a glance.
    func test_theLongestArticle_isReadWhole() async {
        let long = LongEntry(LongEntryTests.concordance(verses: 9_000), rules: nil)
        XCTAssertFalse(long.isWhole)
        let start = ContinuousClock.now
        let questions = await ExplainableText(DictEntry(topic: "X", plain: long.beginning, html: "", long: long), sections: [], book: "Dic").questions()
        let seconds = Double(start.duration(to: .now).components.attoseconds) / 1e18 + Double(start.duration(to: .now).components.seconds)
        print("GEMMA \(questions.count) parts in \(seconds) s")
        XCTAssertGreaterThan(questions.count, 100)
        XCTAssertTrue(questions.first?.text.contains("la línea número 0 de la prueba") == true)
        XCTAssertTrue(questions.last?.text.contains("la línea número 8999 de la prueba") == true)
        XCTAssertTrue(questions.allSatisfy { $0.text.count <= 3_000 })
        XCTAssertFalse(long.isWhole, "the list of the reader's page is as it was")
        XCTAssertLessThan(seconds, 20)
    }
}
