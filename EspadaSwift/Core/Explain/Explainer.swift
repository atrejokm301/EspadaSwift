import CryptoKit
import EspadaGemma
import EspadaVoz
import Observation
import SwiftUI

/// «Explicar»: has a study text said in simple words by a model on this device (Gemma 4), and keeps
/// what it said.
///
/// The model takes about a gigabyte while it is open. So it opens when an explanation is asked for,
/// does one at a time, and is let go a minute after the last, when the app goes to the background and
/// when Rodrigo reads.
@MainActor @Observable
final class Explainer {
    enum Answer: Equatable {
        /// What it has written so far.
        case writing([ExplainedLine])
        case whole([ExplainedLine])
        case problem(Problem)
    }

    enum Problem: Equatable {
        case voiceIsReading, tooLittleMemory, tooLittleRoom, tooLittleSpace, cannotOpen, stuck, broke
        /// It wrote nothing that stands in the book.
        case nothingSure
    }

    /// A text whose card is open.
    struct Card: Equatable {
        /// Its parts. Empty until the text has been read.
        var questions: [ExplainQuestion] = []
        /// Which of them it shows.
        var part = 0
        /// The line that was touched: its phrase is lit in the text.
        var touched: ExplainedLine?

        var question: ExplainQuestion? { questions.indices.contains(part) ? questions[part] : nil }
    }

    /// By the entry they stand in.
    private(set) var cards: [String: Card] = [:]
    /// By what was asked.
    private(set) var answers: [String: Answer] = [:]
    /// Changes when the app is back in front: what was broken off is asked for again.
    private(set) var visit = 0

    private(set) var isReady: Bool
    /// The model was opened before: the first time takes longer.
    private(set) var isPrepared: Bool
    /// From 0 to 1 while the model comes; nil otherwise.
    private(set) var download: Double?
    private(set) var downloadProblem: String?

    /// Too much for a device with less memory than an iPhone 15 Pro.
    static let isSupported = ProcessInfo.processInfo.physicalMemory > 7_000_000_000

    /// Rodrigo has a reading open, and the two do not fit in the app's memory at once.
    @ObservationIgnored var voiceIsInTheWay: () -> Bool = { false }
    @ObservationIgnored var stopVoice: () -> Void = {}
    @ObservationIgnored private let maker: any AnswerMaker
    @ObservationIgnored private let files: VoiceFiles
    @ObservationIgnored private let prepared: URL
    /// Kept with what was prepared, and gone with it: something was explained with that, so it is good.
    @ObservationIgnored private let proof: URL
    @ObservationIgnored private let kept: KeptExplanations
    @ObservationIgnored private let log: ExplainLog
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let freeSpace: @Sendable () -> Int64

    /// Asked for and not answered yet. The first is being written, unless that was just broken off.
    @ObservationIgnored private var queue: [Request] = []
    /// Goes through the queue.
    @ObservationIgnored private var working: Task<Void, Never>?
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private var resting: Task<Void, Never>?
    @ObservationIgnored private var downloading: Task<Void, Never>?
    @ObservationIgnored private let rest: Duration
    @ObservationIgnored private var isAway = false
    @ObservationIgnored private var startedOver = false
    /// The model may be open.
    @ObservationIgnored private var isOpen = false
    /// It is let go as soon as nothing is being written.
    @ObservationIgnored private var isClosing = false

    private struct Request {
        let id = UUID()
        let question: ExplainQuestion
    }

    init(
        folder: URL = .applicationSupportDirectory.appending(path: "Gemma"),
        maker: (any AnswerMaker)? = nil,
        files: VoiceFiles? = nil,
        defaults: UserDefaults = .standard,
        rest: Duration = .seconds(60),
        freeSpace: @escaping @Sendable () -> Int64 = { GemmaRoom.freeSpace }
    ) {
        let files = files ?? VoiceFiles(
            folder: folder.appending(path: "modelo"),
            files: [.init(path: GemmaModel.file, bytes: GemmaModel.bytes, sha256: GemmaModel.sha256)],
            source: GemmaModel.source, name: "gemma")
        self.files = files
        prepared = folder.appending(path: "preparado")
        proof = prepared.appending(path: GemmaModel.proof)
        self.maker = maker ?? GemmaEngine(model: files.folder.appending(path: GemmaModel.file), cache: prepared)
        kept = KeptExplanations(file: folder.appending(path: "explicaciones.json"))
        log = ExplainLog(file: folder.appending(path: "registro.txt"))
        self.defaults = defaults
        self.rest = rest
        self.freeSpace = freeSpace
        isReady = files.isReady
        // (The model was deleted, and the app closed before this was too: 2 GB that serve nobody.)
        if !files.isReady { try? FileManager.default.removeItem(at: prepared) }
        isPrepared = GemmaModel.isPrepared(in: prepared)
    }

    // MARK: - Cards

    func isOpen(_ id: String) -> Bool { cards[id] != nil }

    /// Opens the card of an entry, or closes it.
    func toggle(_ id: String, _ text: () -> ExplainableText) {
        if let card = cards.removeValue(forKey: id) {
            drop(card.question)
            return
        }
        // (Those of the verses before.)
        if cards.count >= 200 { cards = [:] }
        cards[id] = Card()
        let text = text()
        Task {
            let questions = await text.questions()
            guard cards[id]?.questions.isEmpty == true else { return }
            forgetProblem(of: questions.first)
            cards[id] = questions.isEmpty ? nil : Card(questions: questions)
        }
    }

    func show(part: Int, of id: String) {
        guard let card = cards[id], card.part != part, card.questions.indices.contains(part) else { return }
        cards[id] = Card(questions: card.questions, part: part)
        drop(card.question)
        forgetProblem(of: card.questions[part])
    }

    func touch(_ line: ExplainedLine, in id: String) {
        // (Read first and then changed: both at once is not allowed.)
        let isLit = cards[id]?.touched == line
        cards[id]?.touched = isLit ? nil : line
    }

    /// Opened again: what went wrong before may go well now. (The same words from a text say the same.)
    private func forgetProblem(of question: ExplainQuestion?) {
        guard let question, case .problem(let problem) = answers[question.asked], problem != .nothingSure else { return }
        answers[question.asked] = nil
    }

    // MARK: - Explaining

    /// Has a part of a text explained, after what was asked for before it: asked by its card whenever
    /// that comes on the screen. It goes on when the card leaves the screen, and ends when it is closed.
    func explain(_ question: ExplainQuestion) async {
        guard !isAnswered(question) else { return }
        if let lines = await kept.lines(for: question.asked) {
            answers[question.asked] = .whole(lines)
            return
        }
        guard isReady, !isAway, !Task.isCancelled, !isAnswered(question), !queue.contains(where: { $0.question == question }) else { return }
        answers[question.asked] = nil
        queue.append(Request(question: question))
        if working == nil { working = Task { await work() } }
    }

    private func isAnswered(_ question: ExplainQuestion) -> Bool {
        switch answers[question.asked] {
        case .whole: true
        // (He may have finished.)
        case .problem(let problem): problem != .voiceIsReading || voiceIsInTheWay()
        case .writing, nil: false
        }
    }

    /// Once more, after a problem. `stopsReading`: Rodrigo was in the way.
    func again(_ question: ExplainQuestion, stopsReading: Bool = false) {
        if stopsReading { stopVoice() }
        answers[question.asked] = nil
        visit += 1
    }

    /// Its card was closed, or shows another part.
    private func drop(_ question: ExplainQuestion?) {
        guard let question, !cards.values.contains(where: { $0.question == question }) else { return }
        if queue.first?.question == question { writing?.cancel() }
        queue.removeAll { $0.question == question }
    }

    private func work() async {
        resting?.cancel()
        resting = nil
        while let request = queue.first {
            let task = Task { await write(request.question) }
            writing = task
            await task.value
            writing = nil
            if isClosing {
                // (It closed by itself after the answer it was writing; but another may have followed
                // that one, when it had to start over.)
                await maker.close()
                (isClosing, isOpen) = (false, false)
                await logClosed()
            }
            // (It may have been taken out meanwhile, and asked for again.)
            if queue.first?.id == request.id { queue.removeFirst() }
        }
        working = nil
        guard isOpen else { return }
        resting = Task {
            try? await Task.sleep(for: rest)
            if !Task.isCancelled { await letGo() }
        }
    }

    private func write(_ question: ExplainQuestion) async {
        guard !voiceIsInTheWay() else {
            answers[question.asked] = .problem(.voiceIsReading)
            return
        }
        isOpen = true
        answers[question.asked] = .writing([])
        // The reader only waits, and while it is prepared for half a minute. With the screen dark iOS
        // would not let it go on.
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            UIApplication.shared.isIdleTimerDisabled = false
            isPrepared = GemmaModel.isPrepared(in: prepared)
        }
        do {
            var lines: [ExplainedLine] = [], isSpoiled = false
            do {
                lines = try await self.lines(for: question)
                isSpoiled = lines.isEmpty && !FileManager.default.fileExists(atPath: proof.path)
            } catch GemmaError.cannotOpen(let why) where !startedOver && !Task.isCancelled {
                await log.add("no se abre: \(why)")
                isSpoiled = true
            }
            if isSpoiled, !startedOver {
                // What it prepared the first time: once, all of that again.
                startedOver = true
                await maker.startOver()
                isPrepared = GemmaModel.isPrepared(in: prepared)
                lines = try await self.lines(for: question)
            }
            guard !lines.isEmpty else {
                answers[question.asked] = .problem(.nothingSure)
                return
            }
            answers[question.asked] = .whole(lines)
            FileManager.default.createFile(atPath: proof.path, contents: nil)
            await kept.keep(lines, for: question.asked)
        } catch where !Task.isCancelled {
            await log.add("problema: \(error)")
            let problem = (error as? GemmaError).map(Problem.init) ?? .broke
            answers[question.asked] = .problem(problem)
            // (With the others it did not open, or never closes.)
            isOpen = problem == .broke
        } catch {
            // Broken off: by who closed its card, or because the app or the voice needed it.
            await log.add("interrumpida")
            if case .writing = answers[question.asked] { answers[question.asked] = nil }
            // Whoever still waits for it asks again.
            if !isAway { visit += 1 }
        }
    }

    private func lines(for question: ExplainQuestion) async throws -> [ExplainedLine] {
        await log.add("empieza: \(question.text.count) letras, memoria \(GemmaRoom.taken / 1_000_000) MB, calor \(ProcessInfo.processInfo.thermalState.rawValue)")
        let text = PhraseFinder(question.text)
        let (pieces, sink) = AsyncStream.makeStream(of: String.self)
        async let answer = {
            defer { sink.finish() }
            return try await maker.answer(rules: Explanation.rules, to: question.asked) { sink.yield($0) }
        }()
        var written = ""
        for await piece in pieces {
            written += piece
            guard piece.contains("\n"), !Task.isCancelled else { continue }
            let lines = Explanation.lines(in: written, isWhole: false, of: text)
            if answers[question.asked] != .writing(lines) { answers[question.asked] = .writing(lines) }
        }
        let whole = try await answer
        let lines = Explanation.lines(in: whole.text, isWhole: true, of: text)
        await log.add(String(
            format: "termina: abrir %.1f s, empezar %.1f s, todo %.1f s, %d líneas, memoria %d MB",
            whole.opening, whole.first, whole.seconds, lines.count, GemmaRoom.taken / 1_000_000))
        return lines
    }

    // MARK: - Its memory

    private func letGo() async {
        resting?.cancel()
        resting = nil
        if writing == nil { isOpen = false } else { isClosing = true }
        await maker.close()
        if !isClosing { await logClosed() }
    }

    /// How much of its memory came back.
    private func logClosed() async { await log.add("cerrado: memoria \(GemmaRoom.taken / 1_000_000) MB") }

    /// Rodrigo needs its memory: this returns when he can have it. Who waits for an explanation gets
    /// it when he is done.
    func makeRoom() async {
        guard isOpen else { return }
        for request in queue { answers[request.question.asked] = .problem(.voiceIsReading) }
        queue = []
        writing?.cancel()
        await working?.value
        await letGo()
    }

    /// iOS is short of memory: what is being written is finished, and no more. False when it held none.
    func closeSoon() -> Bool {
        guard isOpen else { return false }
        for request in queue.dropFirst() { answers[request.question.asked] = .problem(.tooLittleMemory) }
        queue = Array(queue.prefix(1))
        Task { await letGo() }
        return true
    }

    /// The app is about to leave the front, where iOS lets nobody use the GPU: what would be written
    /// from there on is nonsense, or nothing.
    func pause() {
        isAway = true
        queue = []
        // (What it was preparing may be spoiled by this, each time anew.)
        if writing != nil { startedOver = false }
        writing?.cancel()
    }

    /// In the background it holds no memory either.
    func leave() {
        guard isOpen else { return }
        let app = UIApplication.shared
        var time = UIBackgroundTaskIdentifier.invalid
        time = app.beginBackgroundTask { app.endBackgroundTask(time) }
        Task {
            await working?.value
            await letGo()
            app.endBackgroundTask(time)
        }
    }

    func comeBack() {
        guard isAway else { return }
        isAway = false
        visit += 1
    }

    // MARK: - The model

    var modelBytes: Int64 { files.totalBytes }
    /// What it takes once it was opened.
    var bytesInUse: Int64 { files.totalBytes + GemmaModel.prepared }
    /// Bringing it now would go over the phone's data.
    func costsData() async -> Bool { await files.costsData() }

    func downloadModel(asked: Bool = true) {
        guard downloading == nil else { return }
        guard !asked || freeSpace() > bytesInUse else {
            downloadProblem = "Hacen falta \(Self.size(bytesInUse)) libres en este dispositivo."
            return
        }
        download = 0
        downloadProblem = nil
        defaults.set(true, forKey: Self.isComing)
        downloading = Task { [files] in
            do {
                try await files.download(asked: asked) { part in
                    Task { @MainActor [weak self] in if self?.download != nil { self?.download = part } }
                }
            } catch is CancellationError {
            } catch VoiceError.offline {
                downloadProblem = "Sin conexión a internet: no se pudo descargar."
            } catch VoiceError.badModel {
                downloadProblem = "El archivo llegó dañado. Descárguelo otra vez."
            } catch VoiceError.noRoom {
                downloadProblem = "Hacen falta \(Self.size(bytesInUse)) libres en este dispositivo."
            } catch {
                downloadProblem = "No se pudo descargar. Inténtelo más tarde."
            }
            download = nil
            downloading = nil
            isReady = files.isReady
            // The open cards waited for it.
            if isReady { visit += 1 }
            defaults.removeObject(forKey: Self.isComing)
        }
    }

    /// It was on its way when the app was closed: the system went on with it.
    func goOnWithDownload() {
        if defaults.bool(forKey: Self.isComing) { downloadModel(asked: false) }
    }
    private static let isComing = "gemma.descargando"

    func cancelDownload() { downloading?.cancel() }

    func removeModel() {
        queue = []
        writing?.cancel()
        // (What the model still reads of it is there until it is closed.)
        try? files.remove()
        isReady = files.isReady
        Task {
            await working?.value
            await letGo()
            await maker.startOver()
            isPrepared = GemmaModel.isPrepared(in: prepared)
            startedOver = false
        }
    }

    nonisolated static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file).locale(Locale(identifier: "es"))) }
}

extension Explainer.Problem {
    init(_ error: GemmaError) {
        self = switch error {
        case .tooLittleMemory: .tooLittleMemory
        case .tooLittleRoom: .tooLittleRoom
        case .tooLittleSpace: .tooLittleSpace
        case .cannotOpen: .cannotOpen
        case .failed: .broke
        case .stuck: .stuck
        }
    }
}

/// What was explained once is there the next time, also after the app was closed. (On this device
/// only, not in its backup either: it is the text of the reader's own books, said otherwise.)
actor KeptExplanations {
    private struct Kept: Codable {
        var lines: [ExplainedLine]
        var day: Date
    }
    private let file: URL
    private let most: Int
    private var all: [String: Kept]?

    init(file: URL, most: Int = 500) {
        self.file = file
        self.most = most
    }

    func lines(for question: String) -> [ExplainedLine]? { read()[Self.key(question)]?.lines }

    func keep(_ lines: [ExplainedLine], for question: String) {
        var all = read()
        all[Self.key(question)] = Kept(lines: lines, day: .now)
        if all.count > most {
            for old in all.sorted(by: { $0.value.day < $1.value.day }).prefix(all.count - most) { all[old.key] = nil }
        }
        self.all = all
        var folder = file.deletingLastPathComponent(), values = URLResourceValues()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        try? JSONEncoder().encode(all).write(to: file, options: .atomic)
    }

    private func read() -> [String: Kept] {
        if let all { return all }
        let read = (try? JSONDecoder().decode([String: Kept].self, from: Data(contentsOf: file))) ?? [:]
        all = read
        return read
    }

    /// With the rules, so that what was written under others is not taken for this.
    private static func key(_ question: String) -> String {
        SHA256.hash(data: Data((Explanation.rules + question).utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// How long each took and what went wrong, without a word of the texts. A beginning without an end is
/// where iOS closed the app.
actor ExplainLog {
    private let file: URL
    private let most: Int

    init(file: URL, most: Int = 400) {
        self.file = file
        self.most = most
    }

    func add(_ what: String) {
        var lines = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").suffix(most - 1).map(String.init)
        lines.append("\(Date.now.formatted(.iso8601)) \(what)")
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }
}
