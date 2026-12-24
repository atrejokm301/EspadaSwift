import Foundation
import Network

/// The voice's files on their way to this device. The system brings them (a background session), so
/// they go on with the screen locked, with another app in front and after this one was closed; the
/// next `run` joins them where they are.
final class VoiceDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let voice: VoiceFiles
    private let asked: Bool
    private let report: @Sendable (Double) -> Void
    private var session: URLSession!

    private let lock = NSLock()
    // All of it under the lock.
    /// The files that are here, and of the others the task that brings each and what has come.
    private var whole: Set<String>
    private var bringing: [String: URLSessionTask] = [:]
    private var received: [String: Int64] = [:]
    /// Tasks of this run that began at a file's first byte.
    private var fresh: Set<Int> = []
    /// How often a file went on from where it broke, and how often it was begun again after a refusal.
    private var resumed: [String: Int] = [:]
    private var again: [String: Int] = [:]
    /// What was wrong with the file a task brought.
    private var refused: [Int: any Error] = [:]
    /// Over the phone's data only when the reader asked for it there: it may still be going on when
    /// they leave home, or begin again while they are out.
    private var mayCost = false
    /// What was last said of how far it is, in half per cents.
    private var told = -1
    private var outcome: Result<Void, any Error>?
    private var isClosed = false
    private var waiting: CheckedContinuation<Void, any Error>?

    init(_ voice: VoiceFiles, asked: Bool, report: @escaping @Sendable (Double) -> Void) {
        self.voice = voice
        self.asked = asked
        self.report = report
        whole = Set(voice.files.filter(voice.isHere).map(\.path))
    }

    /// Returns with every file here and checked. Cancelled, it stops the system too.
    func run() async throws {
        session = URLSession(configuration: voice.configuration(), delegate: self, delegateQueue: nil)
        try await withTaskCancellationHandler {
            // By itself: a session that was ended meanwhile may never say which tasks it has.
            Task { await start() }
            try await withCheckedThrowingContinuation { continuation in
                let result: Result<Void, any Error>? = lock.withLock {
                    if isClosed { return outcome }
                    waiting = continuation
                    return nil
                }
                if let result { continuation.resume(with: result) }
            }
        } onCancel: {
            end(.failure(CancellationError()))
        }
    }

    private func start() async {
        join(await session.allTasks)
        tell()
        let network = await voice.network()
        lock.withLock { mayCost = asked && network.costs }
        // Whoever asks for it hears at once that there is no connection. What was begun before waits
        // for one: it may even have come whole while the app was closed, and not been told yet.
        if asked, !network.isOnline, lock.withLock({ bringing.isEmpty && whole.count < voice.files.count }) {
            end(.failure(VoiceError.offline))
        }
        for file in voice.files { begin(file) }
        endIfWhole()
    }

    // MARK: - Tasks

    /// Those the system went on with while the app was closed.
    private func join(_ tasks: [URLSessionTask]) {
        for task in tasks where task.state == .running || task.state == .suspended {
            let counts = lock.withLock {
                guard outcome == nil, let file = file(of: task), !whole.contains(file.path), bringing[file.path] == nil else { return false }
                bringing[file.path] = task
                received[file.path] = task.countOfBytesReceived
                return true
            }
            if counts { task.resume() } else { task.cancel() }
        }
    }

    /// Asks for a file that neither is here nor on its way.
    private func begin(_ file: VoiceFiles.File) {
        // (An ended session takes no new task, and stops the app that gives it one.)
        lock.withLock {
            guard outcome == nil, !whole.contains(file.path), bringing[file.path] == nil else { return }
            var request = URLRequest(url: voice.source.appending(path: file.path))
            request.allowsExpensiveNetworkAccess = mayCost
            let task = session.downloadTask(with: request)
            task.countOfBytesClientExpectsToReceive = file.bytes
            fresh.insert(task.taskIdentifier)
            start(task, for: file)
        }
    }

    /// Goes on with a file from where it broke.
    private func goOn(_ file: VoiceFiles.File, with part: Data) {
        lock.withLock {
            guard outcome == nil else { return }
            resumed[file.path, default: 0] += 1
            start(session.downloadTask(withResumeData: part), for: file)
        }
    }

    private func start(_ task: URLSessionDownloadTask, for file: VoiceFiles.File) {
        task.taskDescription = file.path
        bringing[file.path] = task
        received[file.path] = 0
        task.resume()
    }

    private func file(of task: URLSessionTask) -> VoiceFiles.File? {
        voice.files.first { $0.path == task.taskDescription || voice.source.appending(path: $0.path) == task.originalRequest?.url }
    }

    // MARK: - What comes of them

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) { note(totalBytesWritten, of: downloadTask) }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didResumeAtOffset offset: Int64,
                    expectedTotalBytes: Int64) { note(offset, of: downloadTask) }

    private func note(_ bytes: Int64, of task: URLSessionTask) {
        guard let file = file(of: task) else { return }
        lock.withLock { if bringing[file.path]?.taskIdentifier == task.taskIdentifier { received[file.path] = bytes } }
        tell()
    }

    private func tell() {
        let part: Double? = lock.withLock {
            let here = voice.files.reduce(0) { $0 + (whole.contains($1.path) ? $1.bytes : min(received[$1.path] ?? 0, $1.bytes)) }
            let part = Double(here) / Double(max(1, voice.totalBytes))
            guard Int(part * 200) != told else { return nil }
            told = Int(part * 200)
            return part
        }
        if let part { report(part) }
    }

    /// (The file is there only until this returns.)
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let file = file(of: downloadTask), !lock.withLock({ whole.contains(file.path) }) else { return }
        do {
            if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw VoiceError.service(http.statusCode)
            }
            try voice.keep(location, as: file)
            // One asked for again before the system told that it had come.
            let other = lock.withLock {
                whole.insert(file.path)
                return bringing.removeValue(forKey: file.path)
            }
            if let other, other.taskIdentifier != downloadTask.taskIdentifier { other.cancel() }
            tell()
        } catch {
            lock.withLock { refused[downloadTask.taskIdentifier] = error }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let file = file(of: task) else { return }
        let part = (error as? URLError)?.downloadTaskResumeData
        let (isOver, mayBeginAgain, mayGoOn, other) = lock.withLock {
            let other = bringing[file.path].flatMap { $0.taskIdentifier == task.taskIdentifier ? nil : $0 }
            if other == nil { bringing[file.path] = nil }
            // The address a file comes from, or goes on from, is good for an hour. One that waited
            // longer for the Wi-Fi is refused there, and has to be asked for from its beginning.
            var mayBeginAgain = !fresh.contains(task.taskIdentifier)
            if refused[task.taskIdentifier] as? VoiceError == .service(403), again[file.path, default: 0] < 2 {
                again[file.path, default: 0] += 1
                mayBeginAgain = true
            }
            return (outcome != nil || whole.contains(file.path), mayBeginAgain, resumed[file.path, default: 0] < 3, other)
        }
        if isOver { return endIfWhole() }
        if let other {
            // Broken off when the app was closed, and asked for again before the system told: the one
            // that has more goes on.
            guard let part, mayGoOn, task.countOfBytesReceived > other.countOfBytesReceived else { return }
            goOn(file, with: part)
            other.cancel()
        } else if let part, mayGoOn {
            goOn(file, with: part)
        } else if mayBeginAgain {
            begin(file)
        } else {
            end(.failure(lock.withLock { refused[task.taskIdentifier] } ?? Self.reason(error)))
        }
    }

    private static func reason(_ error: (any Error)?) -> VoiceError {
        switch (error as? URLError)?.code {
        case .cannotCreateFile, .cannotOpenFile, .cannotWriteToFile, .cannotCloseFile, .cannotMoveFile: .noRoom
        default: .offline
        }
    }

    // MARK: - The end

    private func endIfWhole() {
        if lock.withLock({ whole.count == voice.files.count }) { end(.success(())) }
    }

    private func end(_ result: Result<Void, any Error>) {
        lock.withLock {
            guard outcome == nil else { return }
            outcome = result
            session.invalidateAndCancel()
        }
    }

    /// The last thing a session says: another of its name may begin.
    func urlSession(_ session: URLSession, didBecomeInvalidWithError error: (any Error)?) {
        let (continuation, result) = lock.withLock {
            isClosed = true
            defer { waiting = nil }
            return (waiting, outcome ?? .failure(VoiceError.offline))
        }
        lock.withLock { outcome = result }
        continuation?.resume(with: result)
    }

    struct Network: Sendable {
        var isOnline: Bool
        /// The phone's data, or another phone's.
        var costs: Bool

        static func now() async -> Network {
            for await path in NWPathMonitor() { return Network(isOnline: path.status == .satisfied, costs: path.isExpensive) }
            return Network(isOnline: true, costs: true)
        }
    }
}
