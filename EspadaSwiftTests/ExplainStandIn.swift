import EspadaGemma
import XCTest

/// In the place of the model: it writes what the test wants, a line whenever the test lets it. The text
/// is invented.
actor ExplainStandIn: AnswerMaker {
    static let text = "El río crecía cada primavera. Los pescadores levantaban sus chozas más arriba. Nadie discutía con el agua."
    static let answer = "«El río crecía cada primavera» = en primavera el río subía\n«Nadie discutía con el agua» = contra el agua no se podía hacer nada"

    private(set) var asked: [String] = []
    private(set) var isOpen = false
    private(set) var closings = 0, startsOver = 0
    private let write: @Sendable (_ question: String, _ time: Int) throws -> String
    /// Lines it may still write; nil: all.
    private var allowed: Int?
    private let slowToStop: Duration
    /// Said instead of `CancellationError` when it is stopped.
    private let complaint: GemmaError?
    private var isBusy = false, closesAfter = false

    init(allowed: Int? = nil, slowToStop: Duration = .zero, complaint: GemmaError? = nil, write: @escaping @Sendable (String, Int) throws -> String = { _, _ in ExplainStandIn.answer }) {
        self.allowed = allowed
        self.slowToStop = slowToStop
        self.complaint = complaint
        self.write = write
    }

    func allow(_ lines: Int?) { allowed = lines.map { $0 + (allowed ?? 0) } }

    func answer(rules: String, to question: String, part: @escaping @Sendable (String) -> Void) async throws -> GemmaAnswer {
        XCTAssertFalse(isBusy, "two at once")
        isBusy = true
        defer {
            isBusy = false
            if closesAfter { (isOpen, closesAfter) = (false, false) }
        }
        isOpen = true
        asked.append(question)
        let text = try write(question, asked.count)
        for line in text.split(separator: "\n") {
            do {
                while allowed == 0 { try await Task.sleep(for: .milliseconds(5)) }
            } catch {
                let slowToStop = slowToStop
                await Task { try? await Task.sleep(for: slowToStop) }.value
                throw complaint ?? error
            }
            allowed = allowed.map { $0 - 1 }
            part(line + "\n")
        }
        try Task.checkCancellation()
        return GemmaAnswer(text: text)
    }
    /// As the engine does: after what it is writing.
    func close() {
        closings += 1
        if isBusy { closesAfter = true } else { isOpen = false }
    }
    func startOver() {
        startsOver += 1
        close()
    }
}
