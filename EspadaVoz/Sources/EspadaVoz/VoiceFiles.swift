import CryptoKit
import Foundation

/// ZONOS3-Mini's files: fetched once when the reader asks for the voice, checked, and kept on this
/// device. The model is Zyphra's, under the Apache 2.0 licence.
public struct VoiceFiles: Sendable {
    public struct File: Sendable {
        public let path: String, bytes: Int64, sha256: String
    }
    /// A fixed revision, so the files can never change under the app.
    static let source = URL(string: "https://huggingface.co/Zyphra/ZONOS3-Mini/resolve/8843977b1f3340c2bd8d7082692809ad5189e33c/")!
    // Of the two sizes alike, the one that knows the pause marks (`ZonosText.filler`).
    static let backbone = "gguf/backbone-ptq-edit.gguf", decoder = "gguf/zac-keep2.gguf"
    static let rodrigo = "gguf/voices/Spanish/Rodrigo_es_M_1.embedding.npy"
    public static let zonos: [File] = [
        .init(path: rodrigo, bytes: 896, sha256: "0305b7ab40d5d4a1df07ed7aa1c164f64ede1ac4b6250fa56383b4c3ae03e1e1"),
        .init(path: decoder, bytes: 452325440, sha256: "834e5b70b88294afc3c702a478487e0664dcc6b574c16fc6167d72444aabeafd"),
        .init(path: backbone, bytes: 663491840, sha256: "7e23d261e2cef3cbbbaa33f43fbe683acb393a157ac672f2de04858aef21011f")
    ]

    public let folder: URL
    let files: [File]
    let source: URL

    public init(folder: URL, files: [File] = Self.zonos) {
        self.init(folder: folder, files: files, source: Self.source)
    }
    init(folder: URL, files: [File], source: URL) {
        self.folder = folder
        self.files = files
        self.source = source
    }

    public var totalBytes: Int64 { files.reduce(0) { $0 + $1.bytes } }

    /// Every file is here and whole. Each was checked against its fingerprint when it arrived.
    public var isReady: Bool { files.allSatisfy(isHere) }

    private func isHere(_ file: File) -> Bool {
        let size = try? FileManager.default.attributesOfItem(atPath: folder.appending(path: file.path).path)[.size] as? Int64
        return size == file.bytes
    }

    public func remove() throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.removeItem(at: folder)
    }

    /// Brings whatever is missing; a download cut short goes on from the files it already has.
    public func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        var folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // It can be fetched again, so it has no place in the backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)

        let total = Double(totalBytes)
        var done = files.filter(isHere).reduce(Int64(0)) { $0 + $1.bytes }
        progress(Double(done) / total)
        for file in files where !isHere(file) {
            try Task.checkCancellation()
            let before = done
            let watcher = DownloadWatcher { progress(Double(before + min($0, file.bytes)) / total) }
            let temporary: URL, response: URLResponse
            do {
                (temporary, response) = try await URLSession.shared.download(from: source.appending(path: file.path), delegate: watcher)
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                throw VoiceError.offline
            }
            defer { try? FileManager.default.removeItem(at: temporary) }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw VoiceError.service(http.statusCode) }
            guard try Self.fingerprint(temporary) == file.sha256 else { throw VoiceError.badModel(file.path) }
            let target = folder.appending(path: file.path)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: temporary, to: target)
            done += file.bytes
            progress(Double(done) / total)
        }
    }

    static func fingerprint(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while try autoreleasepool(invoking: {
            guard let part = try handle.read(upToCount: 1 << 20), !part.isEmpty else { return false }
            hash.update(data: part)
            return true
        }) {}
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

private final class DownloadWatcher: NSObject, URLSessionDownloadDelegate {
    let wrote: @Sendable (Int64) -> Void
    init(_ wrote: @escaping @Sendable (Int64) -> Void) { self.wrote = wrote }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) { wrote(totalBytesWritten) }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
