import XCTest
@testable import EspadaGemma

final class GemmaEngineTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    // MARK: - Room

    func testItIsNotTriedWithoutRoom() {
        func problem(_ room: GemmaRoom, isPrepared: Bool = true) -> GemmaError? {
            do { try room.check(isPrepared: isPrepared); return nil } catch { return error as? GemmaError }
        }
        let much = 60_000_000_000
        XCTAssertNil(problem(GemmaRoom(memory: 3_000_000_000, addresses: much, longest: much)))
        // No limit: the simulator.
        XCTAssertNil(problem(GemmaRoom(memory: 0, addresses: much, longest: much)))
        XCTAssertEqual(problem(GemmaRoom(memory: 1_000_000_000, addresses: much, longest: much)), .tooLittleMemory)
        XCTAssertEqual(problem(GemmaRoom(memory: 0, addresses: 5_000_000_000, longest: 5_000_000_000)), .tooLittleRoom)
        XCTAssertEqual(problem(GemmaRoom(memory: 0, addresses: much, longest: 1_000_000_000)), .tooLittleRoom)
        // The space is for what the first opening leaves there.
        XCTAssertEqual(problem(GemmaRoom(memory: 0, addresses: much, longest: much, space: 1_000_000_000), isPrepared: false), .tooLittleSpace)
        XCTAssertNil(problem(GemmaRoom(memory: 0, addresses: much, longest: much, space: 1_000_000_000)))
    }

    func testRoomNow() {
        let room = GemmaRoom.now()
        XCTAssertGreaterThan(room.addresses, 0)
        XCTAssertGreaterThan(room.longest, 0)
        XCTAssertGreaterThanOrEqual(room.addresses, room.longest)
        XCTAssertGreaterThan(room.space, 0)
        XCTAssertGreaterThan(GemmaRoom.taken, 1_000_000)
    }

    // MARK: - The library

    /// The real library says what is wrong, and the app goes on.
    func testAFileThatIsNoModel() async throws {
        let wide: @Sendable () -> GemmaRoom = { GemmaRoom(memory: 0, addresses: .max, longest: .max) }
        let junk = folder.appending(path: "junk.litertlm")
        try Data(repeating: 65, count: 100_000).write(to: junk)
        for model in [junk, folder.appending(path: "none.litertlm")] {
            let engine = GemmaEngine(model: model, cache: folder.appending(path: "cache"), room: wide)
            do {
                _ = try await engine.answer(rules: "", to: "Hola") { _ in }
                XCTFail("it opened")
            } catch GemmaError.cannotOpen(let why) {
                XCTAssertFalse(why.isEmpty)
            }
            // It may be asked again, and closed.
            await engine.close()
            await engine.startOver()
        }
    }

    /// The app ended in the middle of the first opening: what was written until then is not trusted.
    func testWhatWasLeftHalfPreparedIsMadeAgain() async throws {
        let cache = folder.appending(path: "cache"), old = cache.appending(path: "weights"), mark = cache.appending(path: "preparando")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        for isMarked in [false, true] {
            try Data([1]).write(to: old)
            if isMarked { try Data().write(to: mark) }
            let engine = GemmaEngine(model: folder.appending(path: "none"), cache: cache) { GemmaRoom(memory: 0, addresses: .max, longest: .max) }
            do { _ = try await engine.answer(rules: "", to: "Hola") { _ in }; XCTFail("it opened") } catch GemmaError.cannotOpen {}
            XCTAssertEqual(FileManager.default.fileExists(atPath: old.path), !isMarked)
            XCTAssertFalse(FileManager.default.fileExists(atPath: mark.path))
        }
    }

    func testStoppedBeforeItOpens() async throws {
        let engine = GemmaEngine(model: folder.appending(path: "none"), cache: folder.appending(path: "cache")) { GemmaRoom(memory: 0, addresses: .max, longest: .max) }
        let task = Task { () -> Bool in
            while !Task.isCancelled { await Task.yield() }
            do { _ = try await engine.answer(rules: "", to: "Hola") { _ in }; return false } catch { return error is CancellationError }
        }
        task.cancel()
        let wasStopped = await task.value
        XCTAssertTrue(wasStopped)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "cache").path))
    }

    func testItWaitsForMemoryThatIsBeingGivenBack() async throws {
        let calls = Counter()
        let engine = GemmaEngine(model: folder.appending(path: "none"), cache: folder) {
            GemmaRoom(memory: calls.next() < 3 ? 500_000_000 : 5_000_000_000, addresses: .max, longest: .max)
        }
        do { _ = try await engine.answer(rules: "", to: "Hola") { _ in } } catch GemmaError.cannotOpen {}
        XCTAssertGreaterThan(calls.count, 3)
    }

    func testWhatIsPreparedIsWeighedAndForgotten() async throws {
        let cache = folder.appending(path: "cache")
        let engine = GemmaEngine(model: folder.appending(path: "none"), cache: cache)
        XCTAssertFalse(GemmaModel.isPrepared(in: cache))
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        // (As long as the largest of the four files that a first opening left, without taking any space.)
        FileManager.default.createFile(atPath: cache.appending(path: "weights").path, contents: nil)
        let file = try FileHandle(forWritingTo: cache.appending(path: "weights"))
        try file.truncate(atOffset: 1_000_000_000)
        XCTAssertFalse(GemmaModel.isPrepared(in: cache))
        try file.truncate(atOffset: 2_195_494_776)
        try file.close()
        XCTAssertTrue(GemmaModel.isPrepared(in: cache))
        // Less than here, but something was explained with it.
        try FileManager.default.removeItem(at: cache.appending(path: "weights"))
        XCTAssertFalse(GemmaModel.isPrepared(in: cache))
        FileManager.default.createFile(atPath: cache.appending(path: GemmaModel.proof).path, contents: nil)
        XCTAssertTrue(GemmaModel.isPrepared(in: cache))
        await engine.startOver()
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.path))
    }

    /// With the model itself, when there is one: `TEST_RUNNER_GEMMA_MODEL=<file>` and `TEST_RUNNER_GEMMA_CACHE=<folder>`.
    func testARealExplanation() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let model = environment["GEMMA_MODEL"], let cache = environment["GEMMA_CACHE"] else { throw XCTSkip("no model here") }
        let text = "Inés era maestra en la aldea. Cada mañana cruzaba el río en una barca para enseñar a leer a los niños, y nunca cobró por ello."
        let engine = GemmaEngine(model: URL(filePath: model), cache: URL(filePath: cache))
        let question = Explanation.question(text: text, book: "Cuento de prueba")
        let answer = try await engine.answer(rules: Explanation.rules, to: question) { _ in }
        let lines = Explanation.lines(in: answer.text, isWhole: true, of: PhraseFinder(text))
        print("GEMMA opened in \(answer.opening) s, first \(answer.first) s, all \(answer.seconds) s, \(GemmaRoom.taken / 1_000_000) MB\n\(answer.text)")
        XCTAssertGreaterThanOrEqual(lines.count, 2)
        // Stopped in the middle, it is ready for the next.
        let task = Task { try await engine.answer(rules: Explanation.rules, to: question) { _ in } }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()
        if case .success = await task.result { XCTFail("it was not stopped") }
        let again = try await engine.answer(rules: Explanation.rules, to: question) { _ in }
        XCTAssertEqual(again.text, answer.text)
        await engine.close()
    }

    // MARK: - What it writes

    func testTheAnswerIsPutTogetherFromItsPieces() async {
        let heard = Counter()
        let stream = AnswerStream { _ in _ = heard.next() }
        stream.add(#"{"role":"assistant","content":[{"type":"text","text":"Ho"}]}"#)
        stream.add(#"{"role":"assistant","content":[]}"#)
        stream.add("not JSON")
        stream.add(#"{"content":[{"type":"text","text":"la"},{"type":"text","text":" «é»\n"}]}"#)
        XCTAssertFalse(stream.isOver)
        XCTAssertNotNil(stream.first)
        stream.end()
        stream.end(.failure(.stuck))
        let result = await stream.result()
        XCTAssertEqual(result, .success("Hola «é»\n"))
        XCTAssertEqual(heard.count, 2)
    }

    func testAnAnswerThatBreaksOff() async {
        let stream = AnswerStream { _ in }
        async let result = stream.result()
        stream.fail("one")
        stream.fail("two")
        stream.end()
        let ended = await result
        XCTAssertEqual(ended, .failure(.failed("one")))
    }

    func testLicencesAreThere() {
        XCTAssertEqual(Set(GemmaLicences.all.map(\.file)).count, GemmaLicences.all.count)
        for licence in GemmaLicences.all { XCTAssertGreaterThan(GemmaLicences.text(licence.file).count, 5_000, licence.file) }
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func next() -> Int { lock.withLock { value += 1; return value } }
}
