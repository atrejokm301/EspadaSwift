import CLiteRTLM
import Foundation

/// Writes the answer to a question. `GemmaEngine`, or a stand-in in the tests.
public protocol AnswerMaker: Sendable {
    /// `part` gets each piece of the answer as it is written.
    func answer(rules: String, to question: String, part: @escaping @Sendable (String) -> Void) async throws -> GemmaAnswer
    /// Gives its memory back, as soon as nothing is being written.
    func close() async
    /// Forgets what it prepared the first time: it could have been spoiled, as when the app went to
    /// the background meanwhile.
    func startOver() async
}

public struct GemmaAnswer: Sendable {
    public var text: String
    /// Seconds the model took to open for it (0 if it was open), until its first piece, and in all.
    public var opening = 0.0, first = 0.0, seconds = 0.0
    public init(text: String) { self.text = text }
}

public enum GemmaError: Error, Equatable {
    /// iOS closes an app that takes more memory than its share, so it is not even tried.
    case tooLittleMemory
    /// The files are read where they lie, which takes room among the app's addresses.
    case tooLittleRoom
    /// There is no space on the device for what the first opening keeps.
    case tooLittleSpace
    case cannotOpen(String)
    case failed(String)
    /// It neither goes on nor lets itself be stopped: only starting the app again helps.
    case stuck
}

/// Gemma 4 on this device, through Google's LiteRT-LM.
///
/// The library wants its calls one after another, none of them from its own callbacks, and some take
/// seconds: they all run on this actor's queue, never on the main thread. Each answer is a
/// conversation of its own, let go only once its last piece came.
public actor GemmaEngine: AnswerMaker {
    private let model: URL
    private let cache: URL
    private let backend: String
    private let room: @Sendable () -> GemmaRoom
    /// How long an answer may take, and how long one that was stopped may take to end.
    private let patience: Int, grace: Int

    private let queue = DispatchSerialQueue(label: "espada.gemma", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var engine: OpaquePointer?
    private var isBusy = false
    private var closesAfter = false
    private var isLost = false

    /// Rules, text and answer together, in the model's own pieces of words (three letters or so).
    static let window = 4_096
    /// An explanation takes 150, the longest seen 390: past this it only repeats itself.
    static let longest = 700

    /// `cache`: where the library keeps the weights as this device's GPU wants them (2.2 GB), made
    /// the first time it opens. Without it they would all be in the app's own memory.
    public init(
        model: URL, cache: URL, backend: String = GemmaEngine.backend, patience: Int = 120, grace: Int = 20,
        room: @escaping @Sendable () -> GemmaRoom = { .now() }
    ) {
        self.model = model
        self.cache = cache
        self.backend = backend
        self.patience = patience
        self.grace = grace
        self.room = room
    }

    /// (The simulator has no GPU for it.)
    #if targetEnvironment(simulator)
    public static let backend = "cpu"
    #else
    public static let backend = "gpu"
    #endif

    // MARK: - Opening and closing

    private func opened() throws -> OpaquePointer {
        guard !isLost else { throw GemmaError.stuck }
        if let engine { return engine }
        var cache = cache
        // Left there when the app ended while it was being prepared: what it wrote may be half of it.
        let mark = cache.appending(path: "preparando")
        if FileManager.default.fileExists(atPath: mark.path) { try FileManager.default.removeItem(at: cache) }
        let isPrepared = GemmaModel.isPrepared(in: cache)
        try room().check(isPrepared: isPrepared)
        litert_lm_set_min_log_level(kLiteRtLmLogSeverityError)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        // It can be made again, so it has no place in the backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try cache.setResourceValues(values)

        let settings = try made { litert_lm_engine_settings_create(model.path, backend, nil, nil, $0) }
        defer { litert_lm_engine_settings_delete(settings) }
        try check(litert_lm_engine_settings_set_max_num_tokens(settings, Int32(Self.window)))
        try check(litert_lm_engine_settings_set_cache_dir(settings, cache.path))
        if backend == "gpu" {
            // A small model that comes in the same file guesses ahead and the large one confirms:
            // the same words in 60% of the time.
            let guessing = try made { litert_lm_speculative_decoding_config_create($0) }
            defer { litert_lm_speculative_decoding_config_delete(guessing) }
            try check(litert_lm_speculative_decoding_config_set_mode(guessing, kLiteRtLmSpeculativeDecodingModeOn))
            try check(litert_lm_engine_settings_set_speculative_decoding_config(settings, guessing))
        }
        if !isPrepared { try Data().write(to: mark) }
        defer { if !isPrepared { try? FileManager.default.removeItem(at: mark) } }
        let new = try made(orThrow: GemmaError.cannotOpen) { litert_lm_engine_create(settings, $0) }
        engine = new
        return new
    }

    public func close() {
        closesAfter = isBusy
        guard !isBusy, !isLost, let engine else { return }
        litert_lm_engine_delete(engine)
        self.engine = nil
    }

    public func startOver() {
        close()
        guard !isBusy, !isLost else { return }
        try? FileManager.default.removeItem(at: cache)
    }

    // MARK: - Answering

    public func answer(rules: String, to question: String, part: @escaping @Sendable (String) -> Void) async throws -> GemmaAnswer {
        guard !isBusy else { throw GemmaError.failed("busy") }
        isBusy = true
        defer {
            isBusy = false
            if closesAfter { close() }
        }
        let start = ContinuousClock.now
        // Who held the memory until now, as Rodrigo when he is stopped for this, takes a moment to give it back.
        for _ in 0..<15 where engine == nil && !room().hasMemory { try await Task.sleep(for: .milliseconds(200)) }
        try Task.checkCancellation()
        let engine = try opened()
        let opening = start.duration(to: .now).inSeconds
        try Task.checkCancellation()

        let conversation = try begin(with: engine, rules: rules)
        let stream = AnswerStream(part)
        let context = Unmanaged.passRetained(stream).toOpaque()
        do {
            let message = try json(["role": "user", "content": Self.content(question)])
            try check(litert_lm_conversation_send_message_stream(conversation, message, nil, nil, received, context))
        } catch {
            Unmanaged<AnswerStream>.fromOpaque(context).release()
            litert_lm_conversation_delete(conversation)
            throw error
        }

        // One that takes too long is stopped, and one that does not let itself be stopped is left.
        let watch = Task { [patience] in
            // (By the second: while iOS holds the app still, no more than one goes by.)
            for _ in 0..<patience { try await Task.sleep(for: .seconds(1)) }
            await stop(conversation, stream)
        }
        let result = await withTaskCancellationHandler {
            await stream.result()
        } onCancel: {
            Task { await stop(conversation, stream) }
        }
        watch.cancel()

        guard result != .failure(.stuck) else {
            isLost = true
            throw GemmaError.stuck
        }
        litert_lm_conversation_delete(conversation)
        try Task.checkCancellation()
        var answer = GemmaAnswer(text: try result.get())
        answer.opening = opening
        answer.first = stream.first.map { start.duration(to: $0).inSeconds } ?? 0
        answer.seconds = start.duration(to: .now).inSeconds
        return answer
    }

    private func begin(with engine: OpaquePointer, rules: String) throws -> OpaquePointer {
        let session = try made { litert_lm_session_config_create($0) }
        defer { litert_lm_session_config_delete(session) }
        // Always the likeliest word: the same text gets the same explanation.
        let sampler = try made { litert_lm_sampler_params_create(kLiteRtLmSamplerTypeTopP, $0) }
        defer { litert_lm_sampler_params_delete(sampler) }
        try check(litert_lm_sampler_params_set_top_k(sampler, 1))
        try check(litert_lm_sampler_params_set_top_p(sampler, 0.95))
        try check(litert_lm_sampler_params_set_temperature(sampler, 1))
        try check(litert_lm_session_config_set_sampler_params(session, sampler))
        try check(litert_lm_session_config_set_max_output_tokens(session, Int32(Self.longest)))

        let settings = try made { litert_lm_conversation_config_create($0) }
        defer { litert_lm_conversation_config_delete(settings) }
        try check(litert_lm_conversation_config_set_session_config(settings, session))
        try check(litert_lm_conversation_config_set_system_message(settings, json(Self.content(rules))))
        return try made { litert_lm_conversation_create(engine, settings, $0) }
    }

    /// (It is there until its stream is over and this queue is free.)
    private func stop(_ conversation: OpaquePointer, _ stream: AnswerStream) async {
        guard !stream.isOver else { return }
        litert_lm_conversation_cancel_process(conversation)
        for _ in 0..<grace where !stream.isOver { try? await Task.sleep(for: .seconds(1)) }
        stream.end(.failure(.stuck))
    }

    // MARK: - Its C

    private static func content(_ text: String) -> [[String: String]] { [["type": "text", "text": text]] }

    private func json(_ value: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self)
    }

    private func check(_ status: LiteRtLmStatusCode, orThrow problem: (String) -> GemmaError = GemmaError.failed) throws {
        guard status != kLiteRtLmStatusOk else { return }
        // (It is this thread's: to be read before anything else.)
        throw problem(litert_lm_get_last_error_message().map(String.init(cString:)) ?? "\(status.rawValue)")
    }

    private func made(
        orThrow problem: (String) -> GemmaError = GemmaError.failed,
        _ make: (UnsafeMutablePointer<OpaquePointer?>) -> LiteRtLmStatusCode
    ) throws -> OpaquePointer {
        var new: OpaquePointer?
        try check(make(&new), orThrow: problem)
        guard let new else { throw problem("nothing made") }
        return new
    }
}

/// What the library calls, on threads of its own, with each piece it writes.
private let received: LiteRtLmStreamCallback = { context, chunk in
    guard let context, let chunk else { return }
    let stream = Unmanaged<AnswerStream>.fromOpaque(context)
    var piece: UnsafePointer<CChar>?, problem: UnsafePointer<CChar>?
    var isLast = false
    litert_lm_stream_chunk_get_text(chunk, &piece)
    litert_lm_stream_chunk_get_error(chunk, &problem)
    litert_lm_stream_chunk_is_final(chunk, &isLast)
    if let piece { stream.takeUnretainedValue().add(String(cString: piece)) }
    if let problem { stream.takeUnretainedValue().fail(String(cString: problem)) }
    guard isLast else { return }
    stream.takeUnretainedValue().end()
    stream.release()
}

/// The answer that is being written, between the library's threads and who waits for it.
final class AnswerStream: @unchecked Sendable {
    private let lock = NSLock()
    private let part: @Sendable (String) -> Void
    // All of it under the lock.
    private var text = ""
    private var problem: GemmaError?
    private var outcome: Result<String, GemmaError>?
    private var waiting: CheckedContinuation<Result<String, GemmaError>, Never>?
    private var began: ContinuousClock.Instant?

    init(_ part: @escaping @Sendable (String) -> Void) { self.part = part }

    var isOver: Bool { lock.withLock { outcome != nil } }
    /// When its first piece came.
    var first: ContinuousClock.Instant? { lock.withLock { began } }

    /// `message`: `{"role":"assistant","content":[{"type":"text","text":"…"}]}`
    func add(_ message: String) {
        struct Message: Decodable {
            struct Item: Decodable { let text: String? }
            let content: [Item]?
        }
        guard let read = try? JSONDecoder().decode(Message.self, from: Data(message.utf8)) else { return }
        let new = (read.content ?? []).compactMap(\.text).joined()
        guard !new.isEmpty else { return }
        lock.withLock {
            text += new
            if began == nil { began = .now }
        }
        part(new)
    }

    func fail(_ message: String) { lock.withLock { problem = problem ?? .failed(message) } }

    /// The first word on how it ended counts.
    func end(_ result: Result<String, GemmaError>? = nil) {
        let (continuation, outcome): (CheckedContinuation<Result<String, GemmaError>, Never>?, Result<String, GemmaError>) = lock.withLock {
            let outcome = self.outcome ?? result ?? problem.map(Result.failure) ?? .success(text)
            self.outcome = outcome
            defer { waiting = nil }
            return (waiting, outcome)
        }
        continuation?.resume(returning: outcome)
    }

    func result() async -> Result<String, GemmaError> {
        await withCheckedContinuation { continuation in
            let outcome = lock.withLock {
                if self.outcome == nil { waiting = continuation }
                return self.outcome
            }
            if let outcome { continuation.resume(returning: outcome) }
        }
    }
}

extension Duration {
    var inSeconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
