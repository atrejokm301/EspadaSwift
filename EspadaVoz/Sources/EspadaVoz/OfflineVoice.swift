import Foundation
import os

/// The voice on this device, opened when the first verse is asked for and let go with this: it holds
/// some 1.7 GB while it reads.
public actor OfflineVoice: SpeechMaker {
    private let folder: URL
    private let makeRoom: @Sendable () async -> Void
    private var engine: ZonosEngine?

    /// `makeRoom`: whatever else holds the app's memory gives it back, before this voice is opened.
    public init(folder: URL, makeRoom: @escaping @Sendable () async -> Void = {}) {
        self.folder = folder
        self.makeRoom = makeRoom
    }

    public func speech(for text: String, language: SpokenLanguage) async throws -> SpeechClip {
        try await speech(for: text, language: language) { _ in }
    }

    public func speech(for text: String, language: SpokenLanguage,
                       part: @Sendable (SpeechClip) async throws -> Void) async throws -> SpeechClip {
        guard language != .hebrew else { throw VoiceError.languageNotSpoken }
        return try await opened().speech(for: text, language: language, part: part)
    }

    private func opened() async throws -> ZonosEngine {
        if engine == nil {
            await makeRoom()
            try Task.checkCancellation()
        }
        // Stopped and started again at once, the voice before this one may still hold its memory.
        for _ in 0..<15 where engine == nil && !Self.hasRoom { try await Task.sleep(for: .milliseconds(200)) }
        if let engine { return engine }
        guard Self.hasRoom else { throw VoiceError.tooLittleMemory }
        let new = try ZonosEngine(folder: folder)
        engine = new
        return new
    }

    /// iOS closes an app that takes more than its share. (The simulator has no limit and says 0.)
    private static var hasRoom: Bool {
        let room = os_proc_available_memory()
        return room == 0 || room > 2_200_000_000
    }
}

/// What the parts of the voice ask to be told to whoever uses it.
public enum VoiceLicences {
    public static let all: [(title: String, file: String)] = [
        ("ZONOS3-Mini (voz), © Zyphra", "zonos3-mini"),
        ("ZONOS3 (código), © Zyphra", "zonos-codigo"),
        ("ggml", "ggml"),
        ("PocketFFT", "pocketfft"),
        ("JSON for Modern C++", "json"),
        ("Unicode", "unicode")
    ]
    public static func text(_ file: String) -> String {
        guard let url = Bundle.module.url(forResource: file, withExtension: "txt", subdirectory: "Licencias") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }
}
