import AVFAudio
import XCTest
@testable import EspadaVoz

final class SpokenTextTests: XCTestCase {
    func testLanguage() {
        XCTAssertEqual(SpokenText.language(of: "Jehová es mi pastor"), .spanish)
        XCTAssertEqual(SpokenText.language(of: "οὕτως γὰρ ἠγάπησεν"), .greek)
        XCTAssertEqual(SpokenText.language(of: "בְּרֵאשִׁית"), .hebrew)
        XCTAssertNil(SpokenText.language(of: " 12. "))
    }
    func testGreekKeepsOneAccent() {
        XCTAssertEqual(SpokenText.modernGreek("οὕτως γὰρ ἠγάπησεν ὁ θεὸς τὸν κόσμον, ὥστε τὸν υἱὸν"), "ούτως γαρ ηγάπησεν ο θεός τον κόσμον, ώστε τον υιόν")
        XCTAssertEqual(SpokenText.modernGreek("ἀλλ' ἔχῃ ζωὴν αἰώνιον."), "αλλ έχη ζωήν αιώνιον.")
        XCTAssertEqual(SpokenText.modernGreek("Μωϋσῆς πρωῒ"), "Μωϋσής πρωΐ")
        XCTAssertEqual(SpokenText.modernGreek("τοῖς οὖν"), "τοις ουν")
    }
    func testHebrewLosesChantAndReadsTheName() {
        func same(_ a: String, _ b: String, line: UInt = #line) {
            XCTAssertEqual(a.decomposedStringWithCanonicalMapping, b.decomposedStringWithCanonicalMapping, line: line)
        }
        same(SpokenText.pointedHebrew("בְּרֵאשִׁ֖ית בָּרָ֣א אֱלֹהִ֑ים הָאָֽרֶץ׃"), "בְּרֵאשִׁית בָּרָא אֱלֹהִים הָאָרֶץ.")
        same(SpokenText.pointedHebrew("יְהוָ֥ה רֹעִ֗י"), "אֲדֹנָי רֹעִי")
        same(SpokenText.pointedHebrew("לַֽיהוָ֗ה"), "לַאדֹנָי")
        same(SpokenText.pointedHebrew("אֲדֹנָ֥י יְהוִ֖ה׃"), "אֲדֹנָי אֱלֹהִים.")
        same(SpokenText.pointedHebrew("עַל־פְּנֵ֣י"), "עַל פְּנֵי")
        same(SpokenText.pointedHebrew("יהוה"), "אֲדֹנָי")
    }
    func testPiecesLoseNoWord() {
        let verse = Array(repeating: "Y dijo Dios a Moisés: Yo soy el que soy; así dirás, pues", count: 14).joined(separator: ". ")
        let pieces = SpokenText.pieces(verse)
        XCTAssertGreaterThan(pieces.count, 2)
        XCTAssertTrue(pieces.allSatisfy { $0.count <= 200 && !$0.isEmpty })
        XCTAssertEqual(pieces.joined(separator: " "), verse)
        let bare = Array(repeating: "palabra", count: 90).joined(separator: " ")
        XCTAssertEqual(SpokenText.pieces(bare).joined(separator: " "), bare)
        XCTAssertEqual(SpokenText.pieces("Jesús lloró."), ["Jesús lloró."])
    }
}

final class OnlineVoiceTests: XCTestCase {
    private var cache: PaidAudioCache { PaidAudioCache(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)) }
    private func answering(_ code: Int, _ body: String) -> Transport {
        { (sending(Data(body.utf8)), HTTPURLResponse(url: $0.url!, statusCode: code, httpVersion: nil, headerFields: nil)!) }
    }
    private func events(_ pcm: Data, complete: Bool = true) -> String {
        "event: step.start\ndata: {\"index\":0,\"step\":{\"type\":\"model_output\"},\"event_type\":\"step.start\"}\n\n"
            + stride(from: 0, to: pcm.count, by: 4800).map {
                "event: step.delta\ndata: {\"index\":0,\"delta\":{\"mime_type\":\"audio/l16\",\"data\":\"\(pcm[$0..<min($0 + 4800, pcm.count)].base64EncodedString())\"},\"event_type\":\"step.delta\"}\n\n"
            }.joined()
            + (complete ? "event: interaction.completed\ndata: {\"interaction\":{\"status\":\"completed\"},\"event_type\":\"interaction.completed\"}\n\nevent: done\ndata: [DONE]\n\n" : "")
    }
    private func check(_ maker: SpeechMaker, _ expected: VoiceError, line: UInt = #line) async {
        do { _ = try await maker.speech(for: "Hola", language: .spanish); XCTFail("no error", line: line) }
        catch { XCTAssertEqual(error as? VoiceError, expected, line: line) }
    }
    func testErrorsAreToldApart() async {
        await check(ElevenLabsVoice(key: "k", cache: cache, transport: answering(401, #"{"detail":{"status":"missing_permissions"}}"#)), .keyLacksSpeech)
        await check(ElevenLabsVoice(key: "k", cache: cache, transport: answering(401, #"{"detail":{"status":"invalid_api_key"}}"#)), .keyRefused)
        await check(ElevenLabsVoice(key: "k", cache: cache, transport: answering(401, #"{"detail":{"status":"quota_exceeded"}}"#)), .outOfCredit)
        await check(GeminiVoice(key: "k", model: .flash, cache: cache, transport: answering(400, #"{"reason":"API_KEY_INVALID"}"#)), .keyRefused)
        await check(GeminiVoice(key: "k", model: .flash, cache: cache, transport: answering(429, "")), .busy)
        await check(GeminiVoice(key: "k", model: .flash, cache: cache, transport: { _ in throw URLError(.notConnectedToInternet) }), .offline)
    }
    func testPaidSoundIsAskedForOnce() async throws {
        let pcm = Data((0..<96_000).map { UInt8($0 % 251) })
        let body = events(pcm)
        let calls = Counter()
        let answer = answering(200, body)
        let voice = GeminiVoice(key: "secret", model: .flashLite, cache: cache, transport: { request in
            await calls.add()
            XCTAssertFalse(request.url!.absoluteString.contains("secret"))
            return try await answer(request)
        })
        let parts = Heard()
        let first = try await voice.speech(for: "Hola", language: .spanish) { await parts.add($0) }
        let second = try await voice.speech(for: "Hola", language: .spanish)
        XCTAssertEqual(first.samples.count, 48_000)
        XCTAssertEqual(second.samples, first.samples)
        let heard = await parts.clips
        XCTAssertGreaterThan(heard.count, 2)
        XCTAssertEqual(heard.flatMap(\.samples), first.samples, "the parts are the verse")
        let count = await calls.count
        XCTAssertEqual(count, 1)
    }
    func testVerseCutShortIsNotKept() async throws {
        let cache = cache, body = events(Data(count: 48_000), complete: false)
        await check(GeminiVoice(key: "k", model: .flash, cache: cache, transport: answering(200, body)), .service(200))
        let whole = GeminiVoice(key: "k", model: .flash, cache: cache, transport: answering(200, events(Data(count: 96_000))))
        let clip = try await whole.speech(for: "Hola", language: .spanish)
        XCTAssertEqual(clip.samples.count, 48_000)
    }
    func testElevenLabsComesInPartsOrElseWhole() async throws {
        let pcm = Data((0..<128_001).map { UInt8($0 % 251) }), parts = Heard()
        let voice = ElevenLabsVoice(key: "k", cache: cache, transport: { request in
            XCTAssertEqual(request.url!.path, "/v1/text-to-dialogue/stream")
            return (sending(pcm), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        let clip = try await voice.speech(for: "Hola", language: .spanish) { await parts.add($0) }
        let again = try await voice.speech(for: "Hola", language: .spanish)
        let heard = await parts.clips
        XCTAssertEqual(clip.seconds, 2, accuracy: 0.001)
        XCTAssertGreaterThan(heard.count, 2)
        XCTAssertEqual(heard.flatMap(\.samples), clip.samples)
        XCTAssertEqual(again.samples.count, clip.samples.count)

        var sound = ArrivingSound(sampleRate: 24_000)
        _ = sound.add(Data(count: 48_000))
        let wav = sound.wav, asked = Counter()
        let refused = ElevenLabsVoice(key: "k", cache: cache, transport: { request in
            await asked.add()
            let stream = request.url!.path.hasSuffix("/stream")
            return (sending(stream ? Data(#"{"detail":{"status":"output_format_not_allowed"}}"#.utf8) : wav),
                    HTTPURLResponse(url: request.url!, statusCode: stream ? 403 : 200, httpVersion: nil, headerFields: nil)!)
        })
        let whole = try await refused.speech(for: "Hola", language: .spanish)
        let count = await asked.count
        XCTAssertEqual(whole.seconds, 1, accuracy: 0.01); XCTAssertEqual(count, 2)
    }
    func testPartsMeetWithoutAClick() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let tone = (0..<24_000).map { Float(sin(Double($0) * 2 * .pi * 440 / 24_000)) * 0.5 }
        func sound(_ size: Int) throws -> [Float] {
            let resampler = try Resampler(from: 24_000, to: format)
            return try stride(from: 0, to: tone.count, by: size).flatMap { start -> [Float] in
                let b = try resampler.convert(Array(tone[start..<min(start + size, tone.count)]))
                return Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
            }
        }
        let whole = try sound(24_000), parts = try sound(3_333)
        XCTAssertGreaterThan(whole.count, 43_000)
        XCTAssertEqual(parts.count, whole.count, accuracy: 64)
        XCTAssertLessThan(zip(parts, whole).map { abs($0 - $1) }.max()!, 0.001)
    }
    func testCacheDropsTheOldest() async {
        let cache = PaidAudioCache(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), limit: 250)
        for name in ["a", "b", "c"] {
            await cache.store(Data(count: 100), for: name)
            try? await Task.sleep(for: .milliseconds(30))
        }
        let a = await cache.data(for: "a"), c = await cache.data(for: "c")
        XCTAssertNil(a); XCTAssertNotNil(c)
    }
    func testKeyShapes() {
        XCTAssertTrue(VoiceService.elevenLabs.looksRight("sk_" + String(repeating: "a", count: 48)))
        XCTAssertFalse(VoiceService.elevenLabs.looksRight("mi contraseña"))
        XCTAssertFalse(VoiceService.gemini.looksRight("sk_" + String(repeating: "a", count: 48)))
    }
}
actor Counter { var count = 0; func add() { count += 1 } }
actor Heard { var clips: [SpeechClip] = []; func add(_ clip: SpeechClip) { clips.append(clip) } }
/// An answer in uneven pieces, as the network gives it.
func sending(_ data: Data) -> AsyncThrowingStream<Data, Error> {
    AsyncThrowingStream { out in
        for start in stride(from: 0, to: data.count, by: 1_237) { out.yield(data[start..<min(start + 1_237, data.count)]) }
        out.finish()
    }
}

/// In the place of the server that has the voice: its files in slices, or a refusal.
final class FakeServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var files: [String: Data] = [:]
    nonisolated(unsafe) static var status = 200
    /// Between two slices of a file.
    nonisolated(unsafe) static var pause = 0.0
    nonisolated(unsafe) static var asked: [String] = []
    /// Those asked for that may come over the phone's data.
    nonisolated(unsafe) static var mayCost: [String] = []
    /// A file that is not sent before this is true.
    nonisolated(unsafe) static var held: [String: @Sendable () -> Bool] = [:]
    /// How many times a file is refused first (403): its address was good for an hour.
    nonisolated(unsafe) static var refusals: [String: Int] = [:]
    static let lock = NSLock()
    private var isStopped = false

    static func start(_ files: [String: Data], status: Int = 200, pause: Double = 0) {
        lock.withLock { (Self.files, Self.status, Self.pause, asked, mayCost, held, refusals) = (files, status, pause, [], [], [:], [:]) }
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let name = request.url!.lastPathComponent
        let (data, status, pause, mayGo) = Self.lock.withLock { () -> (Data, Int, Double, (@Sendable () -> Bool)?) in
            Self.asked.append(name)
            if request.allowsExpensiveNetworkAccess { Self.mayCost.append(name) }
            if let left = Self.refusals[name], left > 0 {
                Self.refusals[name] = left - 1
                return (Data(), 403, 0, nil)
            }
            return (Self.files[name] ?? Data(), Self.status, Self.pause, Self.held[name])
        }
        let head = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Length": "\(data.count)"])!
        client?.urlProtocol(self, didReceive: head, cacheStoragePolicy: .notAllowed)
        DispatchQueue.global().async { [self] in
            while let mayGo, !mayGo(), !Self.lock.withLock({ isStopped }) { Thread.sleep(forTimeInterval: 0.005) }
            for start in stride(from: 0, to: data.count, by: 50_000) {
                if Self.lock.withLock({ isStopped }) { return }
                client?.urlProtocol(self, didLoad: data[start..<min(start + 50_000, data.count)])
                Thread.sleep(forTimeInterval: pause)
            }
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() { Self.lock.withLock { isStopped = true } }
}

final class VoiceFilesTests: XCTestCase {
    /// Two files of the size given, on a server of their own.
    private func served(
        _ sizes: [Int], status: Int = 200, pause: Double = 0, network: VoiceDownload.Network = .init(isOnline: true, costs: false)
    ) throws -> VoiceFiles {
        var files: [VoiceFiles.File] = [], data: [String: Data] = [:]
        for (n, size) in sizes.enumerated() {
            let part = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ n) })
            let copy = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try part.write(to: copy)
            defer { try? FileManager.default.removeItem(at: copy) }
            files.append(.init(path: "voz/f\(n)", bytes: Int64(size), sha256: try VoiceFiles.fingerprint(copy)))
            data["f\(n)"] = part
        }
        FakeServer.start(data, status: status, pause: pause)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return VoiceFiles(folder: folder, files: files, source: URL(string: "https://voz.example/")!, network: { network }) {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [FakeServer.self]
            return configuration
        }
    }
    private final class Progress: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [Double] = []
        func add(_ part: Double) { lock.withLock { all.append(part) } }
        var parts: [Double] { lock.withLock { all } }
    }

    func testAllFilesComeAtOnce_andItSaysHowFarItIs() async throws {
        // The system goes on with what it was asked for: a file asked for only after another came
        // would wait for the reader to open the app again.
        let files = try served([400_000, 600_000], pause: 0.02), seen = Progress()
        let running = Task { try await files.download { seen.add($0) } }
        for _ in 0..<200 where FakeServer.lock.withLock({ FakeServer.asked.count }) < 2 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(FakeServer.lock.withLock { FakeServer.asked.sorted() }, ["f0", "f1"])
        XCTAssertFalse(files.isReady, "both asked for before either was here")
        try await running.value
        XCTAssertTrue(files.isReady)
        XCTAssertEqual(seen.parts.last, 1)
        XCTAssertEqual(seen.parts, seen.parts.sorted())
        XCTAssertTrue(seen.parts.contains { $0 > 0.05 && $0 < 0.95 }, "\(seen.parts)")
    }

    func testCancelled_itStopsAndCanBeginAgain() async throws {
        let files = try served([600_000, 900_000], pause: 0.05), seen = Progress()
        let running = Task { try await files.download { seen.add($0) } }
        for _ in 0..<400 where (seen.parts.last ?? 0) < 0.1 { try await Task.sleep(for: .milliseconds(5)) }
        let start = Date()
        running.cancel()
        do { try await running.value; XCTFail("went on") } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        XCTAssertFalse(files.isReady)
        FakeServer.lock.withLock { FakeServer.pause = 0 }
        try await files.download { _ in }
        XCTAssertTrue(files.isReady)
        // Nor does one cancelled before it began wait for anything, or ask for a file.
        try files.remove()
        FakeServer.lock.withLock { FakeServer.asked = [] }
        let never = Task {
            while !Task.isCancelled { await Task.yield() }
            try await files.download { _ in }
        }
        never.cancel()
        do { try await never.value; XCTFail("went on") } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertEqual(FakeServer.lock.withLock { FakeServer.asked }, [])
    }

    func testThePhonesData_onlyWhenTheReaderAskedForItThere() async throws {
        var files = try served([1_000, 2_000], network: .init(isOnline: true, costs: true))
        try await files.download { _ in }
        XCTAssertEqual(FakeServer.lock.withLock { FakeServer.mayCost.sorted() }, ["f0", "f1"], "asked for out of the house")
        // The app goes on by itself with what was begun: it can wait for the Wi-Fi.
        files = try served([1_000, 2_000], network: .init(isOnline: true, costs: true))
        try await files.download(asked: false) { _ in }
        XCTAssertEqual(FakeServer.lock.withLock { FakeServer.mayCost }, [])
        // Begun at home, it may still be going on when the reader leaves.
        files = try served([1_000, 2_000])
        try await files.download { _ in }
        XCTAssertEqual(FakeServer.lock.withLock { FakeServer.mayCost }, [])
    }

    func testWithoutConnection_itIsSaidAtOnce() async throws {
        let files = try served([1_000], network: .init(isOnline: false, costs: false))
        do { try await files.download { _ in }; XCTFail("from where?") } catch { XCTAssertEqual(error as? VoiceError, .offline) }
        XCTAssertEqual(FakeServer.lock.withLock { FakeServer.asked }, [])
        // Not of one that was begun before: it can have come whole while the app was closed, and the
        // system tells it only a moment later. Otherwise it waits for a connection.
        try await files.download(asked: false) { _ in }
        XCTAssertTrue(files.isReady)
    }

    func testAnAddressThatWasGoodForAnHour_isAskedForAgain() async throws {
        var files = try served([1_000, 2_000])
        FakeServer.lock.withLock { FakeServer.refusals = ["f1": 2] }
        try await files.download { _ in }
        XCTAssertTrue(files.isReady)
        XCTAssertEqual(FakeServer.lock.withLock { FakeServer.asked.sorted() }, ["f0", "f1", "f1", "f1"])
        // But not for ever.
        files = try served([1_000, 2_000])
        FakeServer.lock.withLock { FakeServer.refusals = ["f1": 9] }
        do { try await files.download { _ in }; XCTFail("from where?") } catch { XCTAssertEqual(error as? VoiceError, .service(403)) }
        XCTAssertEqual(FakeServer.lock.withLock { FakeServer.asked.filter { $0 == "f1" }.count }, 3)
    }

    func testARefusalIsSaid_andLeavesNothing() async throws {
        let files = try served([1_000, 2_000], status: 503)
        do { try await files.download { _ in }; XCTFail("kept what the server answered") } catch { XCTAssertEqual(error as? VoiceError, .service(503)) }
        XCTAssertFalse(files.isReady)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.folder.appending(path: "voz/f0").path))
    }

    func testDownloadIsCheckedAndGoesOn() async throws {
        let files = try served([1_000, 2_000]), first = files.folder.appending(path: "voz/f0").path
        // The second one comes once the first is in its place, and is not what it should be.
        FakeServer.lock.withLock {
            FakeServer.files["f1"] = Data(count: 2_000)
            FakeServer.held["f1"] = { FileManager.default.fileExists(atPath: first) }
        }
        do { try await files.download { _ in }; XCTFail("a wrong file was kept") } catch { XCTAssertEqual(error as? VoiceError, .badModel("voz/f1")) }
        XCTAssertFalse(files.isReady)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first))
        // Again: only what is missing.
        let right = Data((0..<2_000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 1) })
        FakeServer.lock.withLock { FakeServer.files["f1"] = right; FakeServer.asked = [] }
        try await files.download { _ in }
        XCTAssertTrue(files.isReady)
        XCTAssertEqual(FakeServer.lock.withLock { FakeServer.asked }, ["f1"])
        try files.remove()
        XCTAssertFalse(files.isReady)
    }
}

@MainActor final class ReadAloudTests: XCTestCase {
    final class FakeOutput: SpeechOutput {
        var speed = 1.0
        var interrupted: (@MainActor () -> Void)?
        var interruptionEnded: (@MainActor () -> Void)?
        var unplugged: (@MainActor () -> Void)?
        var lost: (@MainActor () -> Void)?
        var isAloud = true
        var closed = 0
        var queue: [@MainActor () -> Void] = []
        var running = false
        func add(_ clip: SpeechClip, finished: @escaping @MainActor () -> Void) { queue.append(finished) }
        func pause() { running = false }
        func resume() { running = true }
        func clear() { queue = [] }
        func stop() { queue = []; running = false; closed += 1 }
        func hear() { queue.removeFirst()() }
    }
    actor FakeMaker: SpeechMaker {
        var asked: [String] = []
        var failAt: String?
        init(failAt: String? = nil) { self.failAt = failAt }
        func speech(for text: String, language: SpokenLanguage) async throws -> SpeechClip {
            asked.append(text)
            if text == failAt { throw VoiceError.outOfCredit }
            return SpeechClip(samples: [0], sampleRate: 44_100)
        }
    }
    let verses = (1...8).map { SpokenVerse(verse: $0, text: "verso \($0)") }
    func until(_ what: String, line: UInt = #line, _ test: () async -> Bool) async {
        for _ in 0..<150 { if await test() { return }; try? await Task.sleep(for: .milliseconds(20)) }
        XCTFail("never: \(what)", line: line)
    }

    func testReadsInOrderAndOnlyALittleAhead() async {
        let out = FakeOutput(), maker = FakeMaker(), reader = ReadAloud(output: out)
        reader.read(verses, from: 3, with: maker)
        XCTAssertEqual(reader.state, .preparing)
        await until("three made") { out.queue.count == 3 }
        try? await Task.sleep(for: .milliseconds(250))
        let asked = await maker.asked
        XCTAssertEqual(asked, ["verso 3", "verso 4", "verso 5"])
        XCTAssertEqual(reader.verse, 3)
        out.hear()
        XCTAssertEqual(reader.verse, 4)
        await until("one more") { out.queue.count == 3 }
        XCTAssertEqual(reader.state, .playing)
    }
    func testSpeed_isWhatTheSpeakerPlays_alsoWhenItChangesMidway() async throws {
        let tone = SpeechClip(samples: (0..<88_200).map { sin(Float($0) * 0.03) * 0.01 }, sampleRate: 44_100)
        func heard(at speed: Double, then later: Double? = nil) async throws -> Double {
            let out = SpeakerOutput()
            out.speed = speed
            try out.resume()
            var ended = false
            let began = ContinuousClock.now
            try out.add(tone) { ended = true }
            if let later { try await Task.sleep(for: .seconds(1)); out.speed = later }
            for _ in 0..<600 where !ended { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(ended)
            out.stop()
            return began.duration(to: .now) / .seconds(1)
        }
        let normal = try await heard(at: 1), fast = try await heard(at: 2), slow = try await heard(at: 0.5), changed = try await heard(at: 0.5, then: 2)
        print("VOZ two seconds heard in \(normal), at 2 \(fast), at 0.5 \(slow), from 0.5 to 2 \(changed)")
        XCTAssertEqual(normal, 2, accuracy: 0.5)
        XCTAssertEqual(fast, 1, accuracy: 0.5)
        XCTAssertEqual(slow, 4, accuracy: 0.6)
        XCTAssertEqual(changed, 1.75, accuracy: 0.5)
    }
    func testHeadphonesPutOnBetweenTwoChapters_skipNothing() async {
        let out = FakeOutput(), reader = ReadAloud(output: out)
        var asked = 0
        reader.more = {
            asked += 1
            try? await Task.sleep(for: .milliseconds(200))
            return asked == 1 ? [SpokenVerse(verse: 21, text: "otro")] : []
        }
        reader.read([verses[0]], from: nil, with: FakeMaker())
        await until("made") { out.queue.count == 1 }
        out.hear()
        out.lost?()
        reader.previous()
        await until("the next chapter") { reader.verse == 21 && out.queue.count == 1 }
        XCTAssertEqual(asked, 1)
    }
    func testNextPreviousPauseAndEnd() async {
        let out = FakeOutput(), maker = FakeMaker(), reader = ReadAloud(output: out)
        var ended = false
        reader.more = { ended = true; return [] }
        reader.read(verses, from: 6, with: maker)
        await until("made") { out.queue.count == 3 }
        reader.next()
        XCTAssertEqual(reader.verse, 7)
        await until("two left") { out.queue.count == 2 }
        let asked = await maker.asked.count
        XCTAssertEqual(asked, 3, "verses already made are not made, or paid for, again")
        out.interrupted?()
        XCTAssertEqual(reader.state, .paused); XCTAssertFalse(out.running)
        reader.resume()
        XCTAssertEqual(reader.state, .playing); XCTAssertTrue(out.running)
        out.hear(); out.hear()
        await until("end") { reader.state == .idle }
        XCTAssertTrue(ended); XCTAssertEqual(reader.state, .idle); XCTAssertNil(reader.verse)
    }
    func testPausedWhilePreparingStaysPaused() async {
        let out = FakeOutput(), reader = ReadAloud(output: out)
        reader.read(verses, from: nil, with: FakeMaker())
        reader.pause()
        await until("made") { out.queue.count == 3 }
        XCTAssertEqual(reader.state, .paused); XCTAssertFalse(out.running)
        reader.resume()
        XCTAssertEqual(reader.state, .playing)
    }
    func testNextChapterComesWithTheSoundStillOpen() async {
        let out = FakeOutput(), reader = ReadAloud(output: out)
        var chapters = [[SpokenVerse(verse: 1, text: "otro capítulo")]]
        reader.more = { chapters.isEmpty ? [] : chapters.removeFirst() }
        reader.read([verses[7]], from: nil, with: FakeMaker())
        await until("made") { out.queue.count == 1 }
        let closed = out.closed
        out.hear()
        await until("next chapter") { reader.verse == 1 && out.queue.count == 1 }
        XCTAssertEqual(out.closed, closed); XCTAssertTrue(out.running)
        out.hear()
        await until("end") { reader.state == .idle }
    }
    func testCallsAndNewHeadphones() async {
        let out = FakeOutput(), maker = FakeMaker(), reader = ReadAloud(output: out)
        reader.read(verses, from: 1, with: maker)
        await until("made") { out.queue.count == 3 }
        out.hear()
        await until("made") { out.queue.count == 3 }
        out.interrupted?(); out.interruptionEnded?()
        XCTAssertEqual(reader.state, .playing)
        reader.pause(); out.interruptionEnded?()
        XCTAssertEqual(reader.state, .paused, "the reader paused, not a call")
        out.queue = []; out.lost?()
        XCTAssertEqual(reader.state, .paused)
        reader.resume()
        await until("made again") { out.queue.count == 3 }
        XCTAssertEqual(reader.verse, 2)
        out.queue = []; out.lost?()
        await until("made again") { out.queue.count == 3 }
        XCTAssertEqual(reader.verse, 2); XCTAssertEqual(reader.state, .playing)
        let asked = await maker.asked.count
        XCTAssertEqual(asked, 4, "nothing is paid for twice")
    }
    /// Headphones off, then a call that ends: it used to go on by itself, through the speaker.
    func testHeadphonesTakenOff_onlyTheReaderGoesOn() async {
        let out = FakeOutput(), reader = ReadAloud(output: out)
        reader.read(verses, from: 1, with: FakeMaker())
        await until("made") { out.queue.count == 3 }
        out.unplugged?()
        XCTAssertEqual(reader.state, .paused); XCTAssertFalse(out.running)
        out.interrupted?(); out.interruptionEnded?()
        XCTAssertEqual(reader.state, .paused, "a call that came later")
        reader.resume()
        XCTAssertEqual(reader.state, .playing)
        out.interrupted?(); out.unplugged?(); out.interruptionEnded?()
        XCTAssertEqual(reader.state, .paused, "taken off during the call")
        XCTAssertFalse(out.running)
        out.interruptionEnded?()
        XCTAssertEqual(reader.state, .paused)
        reader.resume()
        out.isAloud = false
        out.interrupted?(); out.unplugged?(); out.interruptionEnded?()
        XCTAssertEqual(reader.state, .playing, "the call took them, and they are back")
        out.isAloud = true
        out.interrupted?(); out.interruptionEnded?()
        XCTAssertEqual(reader.state, .playing, "a call alone goes on by itself, as before")
    }
    func testTheSpeakerTellsHeadphonesFromACall() {
        let out = SpeakerOutput()
        var heard: [String] = []
        out.interrupted = { heard.append("call") }
        out.interruptionEnded = { heard.append("over") }
        out.unplugged = { heard.append("off") }
        func say(_ name: Notification.Name, _ info: [String: UInt]) {
            NotificationCenter.default.post(name: name, object: nil, userInfo: info)
        }
        let began = AVAudioSession.InterruptionType.began.rawValue, ended = AVAudioSession.InterruptionType.ended.rawValue
        say(AVAudioSession.interruptionNotification, [AVAudioSessionInterruptionTypeKey: began])
        say(AVAudioSession.interruptionNotification, [AVAudioSessionInterruptionTypeKey: ended, AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue])
        say(AVAudioSession.interruptionNotification, [
            AVAudioSessionInterruptionTypeKey: began,
            AVAudioSessionInterruptionReasonKey: AVAudioSession.InterruptionReason.routeDisconnected.rawValue
        ])
        say(AVAudioSession.routeChangeNotification, [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        say(AVAudioSession.routeChangeNotification, [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue])
        XCTAssertEqual(heard, ["call", "over", "off", "off"])
    }
    /// Gives a verse in three parts, each when it is let.
    actor SlowMaker: SpeechMaker {
        var let_ = 0, fails: Bool
        init(fails: Bool = false) { self.fails = fails }
        func allow(_ n: Int) { let_ += n }
        func speech(for text: String, language: SpokenLanguage) async throws -> SpeechClip { try await speech(for: text, language: language) { _ in } }
        func speech(for text: String, language: SpokenLanguage, part: @Sendable (SpeechClip) async throws -> Void) async throws -> SpeechClip {
            for i in 0..<3 {
                while let_ == 0 { try await Task.sleep(for: .milliseconds(5)) }
                let_ -= 1
                if fails, i == 2 { throw VoiceError.offline }
                try await part(SpeechClip(samples: [0], sampleRate: 44_100))
            }
            return SpeechClip(samples: [0, 0, 0], sampleRate: 44_100)
        }
    }
    func testIsHeardBeforeTheVerseIsWhole() async {
        let out = FakeOutput(), maker = SlowMaker(), reader = ReadAloud(output: out)
        reader.read(Array(verses.prefix(2)), from: 1, with: maker)
        await maker.allow(2)
        await until("first part") { out.queue.count == 1 }
        XCTAssertEqual(reader.state, .playing)
        out.hear()
        XCTAssertEqual(reader.verse, 1, "the verse goes on")
        await maker.allow(1)
        await until("the rest") { out.queue.count == 2 }
        out.hear(); out.hear()
        XCTAssertEqual(reader.verse, 2); XCTAssertEqual(reader.state, .preparing)
        await maker.allow(3)
        await until("second verse") { out.queue.count == 3 }
        XCTAssertEqual(reader.state, .playing)
        out.hear(); out.hear(); out.hear()
        await until("end") { reader.state == .idle }
        XCTAssertNil(reader.problem)
    }
    /// Through the real player, in silence: the parts follow each other and the end is told.
    func testRealPlayerHearsThePartsToTheEnd() async {
        struct Silence: SpeechMaker {
            func speech(for text: String, language: SpokenLanguage) async throws -> SpeechClip { try await speech(for: text, language: language) { _ in } }
            func speech(for text: String, language: SpokenLanguage, part: @Sendable (SpeechClip) async throws -> Void) async throws -> SpeechClip {
                for _ in 0..<4 { try await part(SpeechClip(samples: Array(repeating: 0, count: 4_800), sampleRate: 24_000)) }
                return SpeechClip(samples: Array(repeating: 0, count: 19_200), sampleRate: 24_000)
            }
        }
        let reader = ReadAloud(output: SpeakerOutput()), began = Date()
        reader.read(Array(verses.prefix(2)), from: 1, with: Silence())
        await until("second verse") { reader.verse == 2 }
        XCTAssertGreaterThan(Date().timeIntervalSince(began), 0.7)
        await until("end") { reader.state == .idle }
        XCTAssertNil(reader.problem)
        XCTAssertGreaterThan(Date().timeIntervalSince(began), 1.5)
    }
    func testLosingTheNetworkMidVerseIsTold() async {
        let out = FakeOutput(), maker = SlowMaker(fails: true), reader = ReadAloud(output: out)
        reader.read(verses, from: 1, with: maker)
        await maker.allow(3)
        await until("what came") { out.queue.count == 2 }
        XCTAssertNil(reader.problem)
        out.hear(); out.hear()
        await until("told") { reader.problem == VoiceError.offline.message }
        XCTAssertEqual(reader.state, .idle)
    }
    func testFailureIsToldAfterWhatWasMade() async {
        let out = FakeOutput(), reader = ReadAloud(output: out)
        reader.read(verses, from: 1, with: FakeMaker(failAt: "verso 2"))
        await until("first") { out.queue.count == 1 }
        XCTAssertNil(reader.problem)
        out.hear()
        await until("told") { reader.problem == VoiceError.outOfCredit.message }
        XCTAssertEqual(reader.state, .idle)
    }
}

final class ZonosTextTests: XCTestCase {
    func testNumbersAreSpelled() {
        XCTAssertEqual(ZonosText.prepared("Eran 144.000 y 12, cap. 3:16", language: .spanish),
                       "Eran ciento cuarenta y cuatro mil y doce, cap. tres:dieciséis.")
        XCTAssertFalse(ZonosText.prepared("ἔτη 40", language: .greek).contains("4"))
    }

    func testNothingInTheTextIsTakenForAnOrder() {
        XCTAssertEqual(ZonosText.prepared("Y [dijo] <laugh/>:\u{E004} «Sea la luz»", language: .spanish), "Y dijo laugh/ : «Sea la luz».")
        XCTAssertEqual(ZonosText.prepared("«¿Quién?»", language: .spanish), "«¿Quién?»")
        XCTAssertEqual(ZonosText.prepared("λόγος", language: .greek), "λόγος.")
    }

    func testOnlyOneOrTwoWordsAreShort() {
        XCTAssertTrue(ZonosText.isShort("Jesús lloró."))
        XCTAssertFalse(ZonosText.isShort("Orad sin cesar."))
    }

    /// Longer than it can last, a take is cut; every piece has to fit in it, and in the model's 30 s.
    func testALongestTakeFits() {
        XCTAssertEqual(ZonosText.longest(String(repeating: "a", count: 200)), 29)
        XCTAssertGreaterThan(ZonosText.longest("Orad sin cesar."), 4)
    }

    func testTheWordEndsAtThePause() throws {
        let rate = 44_100.0
        func tone(_ s: Double, _ loud: Float) -> [Float] { (0..<Int(rate * s)).map { loud * sin(Float($0) * 0.06) } }
        // Silence, a word with a short stop inside it (as in «ek-klesía»), a pause, and the filler.
        let word = tone(0.3, 0) + tone(0.25, 0.4) + tone(0.12, 0) + tone(0.3, 0.3)
        XCTAssertNil(ZonosText.beforePause(word, sampleRate: rate))
        XCTAssertNil(ZonosText.beforePause(tone(2, 0), sampleRate: rate))
        let cut = try XCTUnwrap(ZonosText.beforePause(word + tone(0.5, 0.001) + tone(1, 0.4), sampleRate: rate))
        XCTAssertEqual(Double(cut.count) / rate, 0.05 + 0.67 + 0.09, accuracy: 0.03)
        XCTAssertEqual(cut.last ?? 1, 0, accuracy: 0.001)
    }
}

/// The real model, when its files are given: `TEST_RUNNER_VOZ_MODEL=<folder> xcodebuild test …`.
final class ZonosTests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment

    private func folder() throws -> URL {
        guard let path = env["VOZ_MODEL"] else { throw XCTSkip("no model") }
        return URL(filePath: path)
    }

    func testRealVoice() async throws {
        let engine = OfflineVoice(folder: try folder())
        let texts: [[String]] = try env["VOZ_TEXTS"].map {
            try JSONDecoder().decode([[String]].self, from: Data(contentsOf: URL(filePath: $0)))
        } ?? [["es", "Jesús lloró."], ["el", "ἐδάκρυσεν ὁ Ἰησοῦς."]]
        for line in texts {
            let (name, text) = (line[0], line[1]), began = Date(), parts = Heard()
            let clip = try await engine.speech(for: text, language: XCTUnwrap(SpokenText.language(of: text))) {
                if await parts.clips.isEmpty { print("VOZ \(name) first sound in \(Date().timeIntervalSince(began)) s") }
                await parts.add($0)
            }
            print("VOZ \(name) audio \(clip.seconds) s made in \(Date().timeIntervalSince(began)) s")
            let heard = await parts.clips.flatMap(\.samples)
            XCTAssertEqual(heard, clip.samples)
            XCTAssertGreaterThan(clip.seconds, Double(text.count) / 40)
            XCTAssertLessThan(clip.seconds, 3 + Double(text.count) / 7)
            XCTAssertGreaterThan(clip.samples.map(abs).max() ?? 0, 0.05)
            XCTAssertTrue(clip.samples.allSatisfy(\.isFinite))
            if let out = env["VOZ_OUT"] { try clip.write(URL(filePath: out).appending(path: "\(name)__swift.wav")) }
        }
        do { _ = try await engine.speech(for: "שלום", language: .hebrew); XCTFail("Hebrew") } catch { XCTAssertEqual(error as? VoiceError, .languageNotSpoken) }
    }

    /// Stopped in the middle of a verse, it stops at once and can be asked for another.
    func testStopsHalfwayAndGoesOn() async throws {
        let engine = try ZonosEngine(folder: folder())
        let long = "Porque de tal manera amó Dios al mundo, que ha dado a su Hijo unigénito, para que todo aquel que en él cree, no se pierda, mas tenga vida eterna."
        let parts = Heard()
        let reading = Task { try await engine.speech(for: long, language: .spanish) { await parts.add($0) } }
        while await parts.clips.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        reading.cancel()
        let began = Date()
        do { _ = try await reading.value; XCTFail("not stopped") } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        let next = try await engine.speech(for: "Orad sin cesar.", language: .spanish)
        print("VOZ next verse \(Date().timeIntervalSince(began)) s after stopping")
        XCTAssertGreaterThan(next.seconds, 0.6)
        let heard = await parts.clips.reduce(0) { $0 + $1.seconds }
        XCTAssertLessThan(heard, 6)
    }

    /// What else holds the app's memory gives it back first; stopped meanwhile, it is not opened.
    func testItIsOpenedOnceThereIsRoom() async throws {
        let none = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), order = Order()
        let voice = OfflineVoice(folder: none) { try? await Task.sleep(for: .milliseconds(50)); await order.add("room") }
        do { _ = try await voice.speech(for: "Jesús lloró.", language: .spanish); XCTFail("read") } catch { await order.add("opened") }
        let first = await order.all
        XCTAssertEqual(first, ["room", "opened"])

        let reading = Task { try await voice.speech(for: "Jesús lloró.", language: .spanish) }
        reading.cancel()
        do { _ = try await reading.value; XCTFail("read") } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
    }
    private actor Order { var all: [String] = []; func add(_ what: String) { all.append(what) } }

    func testDamagedFilesAreTold() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        for file in VoiceFiles.zonos {
            let url = folder.appending(path: file.path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 7, count: 4_000).write(to: url)
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        do { _ = try await OfflineVoice(folder: folder).speech(for: "Jesús lloró.", language: .spanish); XCTFail("read") } catch {
            guard case .badModel = error as? VoiceError else { return XCTFail("\(error)") }
        }
    }
}
