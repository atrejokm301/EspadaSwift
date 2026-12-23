import Foundation
import os
import ZonosVoice

/// ZONOS3-Mini on this device, on the processor alone: nothing is sent anywhere, and it goes on with
/// the screen locked, where iOS stops work on the graphics chip.
public final class ZonosEngine: SpeechMaker, @unchecked Sendable {
    public static let sampleRate = 44_100.0

    private let voice: OpaquePointer
    // Its own queue: a verse takes a while, and must not hold up the app's shared threads. The
    // engine makes one sound at a time.
    private let queue = DispatchQueue(label: "espada.voz", qos: .userInitiated)

    /// Two threads that sleep while they wait: 8 times faster than speech on an M5 Pro. Four gave
    /// 11 times for a quarter more work, which on a phone is heat (measured 2026-12-23).
    public init(folder: URL, threads: Int32 = 2) throws {
        func path(_ name: String) -> String { folder.appending(path: name).path }
        guard let voice = zonos_open(path(VoiceFiles.backbone), path(VoiceFiles.decoder), path(VoiceFiles.rodrigo), threads) else {
            throw VoiceError.badModel("zonos")
        }
        self.voice = voice
    }

    // The queue's work holds on to this, so nothing is being made by now.
    deinit { zonos_close(voice) }

    public func speech(for text: String, language: SpokenLanguage) async throws -> SpeechClip {
        try await speech(for: text, language: language) { _ in }
    }

    public func speech(for text: String, language: SpokenLanguage,
                       part: @Sendable (SpeechClip) async throws -> Void) async throws -> SpeechClip {
        guard language != .hebrew else { throw VoiceError.languageNotSpoken }
        var whole: [Float] = []
        func give(_ samples: [Float]) async throws {
            whole += samples
            try await part(SpeechClip(samples: samples, sampleRate: Self.sampleRate))
        }
        for piece in SpokenText.pieces(ZonosText.prepared(text, language: language)) {
            if !whole.isEmpty { try await give([Float](repeating: 0, count: Int(Self.sampleRate * 0.25))) }
            if ZonosText.isShort(piece) {
                try await give(short(piece, language))
            } else {
                for try await samples in sound(of: piece, seconds: ZonosText.longest(piece)) { try await give(samples) }
            }
            try Task.checkCancellation()
        }
        guard !whole.isEmpty else { throw VoiceError.badModel("silence") }
        return SpeechClip(samples: whole, sampleRate: Self.sampleRate)
    }

    /// One or two words: alone, the model goes on into words that are not there. It reads them with
    /// a pause and a sentence after, as its makers do, and only what comes before the pause is kept.
    private func short(_ text: String, _ language: SpokenLanguage) async throws -> [Float] {
        for _ in 0..<3 {
            var samples: [Float] = []
            for try await more in sound(of: text + ZonosText.filler(language), seconds: 12) {
                samples += more
                // Leaving the loop stops the rest from being made.
                if let word = ZonosText.beforePause(samples, sampleRate: Self.sampleRate) { return word }
                if Double(samples.count) > Self.sampleRate * 3.5 { break }
            }
            try Task.checkCancellation()
        }
        // It ran on every time: the word alone, and no longer than a word lasts.
        var samples: [Float] = []
        for try await more in sound(of: text, seconds: 1.5) { samples += more }
        return samples
    }

    private final class Listener {
        let hear: ([Float]) -> Bool
        init(_ hear: @escaping ([Float]) -> Bool) { self.hear = hear }
    }

    private func sound(of text: String, seconds: Float) -> AsyncThrowingStream<[Float], Error> {
        AsyncThrowingStream { stream in
            let stopped = OSAllocatedUnfairLock(initialState: false)
            stream.onTermination = { _ in stopped.withLock { $0 = true } }
            queue.async { [self] in
                guard !stopped.withLock({ $0 }) else { return }
                let listener = Listener { samples in
                    stream.yield(samples)
                    return !stopped.withLock { $0 }
                }
                let result = withExtendedLifetime(listener) {
                    zonos_speak(voice, text, .random(in: 1 ... .max), seconds, { user, samples, count in
                        let listener = Unmanaged<Listener>.fromOpaque(user!).takeUnretainedValue()
                        return listener.hear(Array(UnsafeBufferPointer(start: samples, count: Int(count)))) ? 1 : 0
                    }, Unmanaged.passUnretained(listener).toOpaque())
                }
                // ZONOS_NO_END: it was cut at the longest the text can last, and what was heard stands.
                stream.finish(throwing: result == Int32(ZONOS_FAILED) ? VoiceError.badModel("zonos") : nil)
            }
        }
    }
}

/// What ZONOS3-Mini needs of a text beyond `SpokenText`, and what it needs done to its sound.
enum ZonosText {
    static func prepared(_ text: String, language: SpokenLanguage) -> String {
        var s = SpokenText.prepared(numbersInWords(text, language), language: language)
        // Signs it takes for orders, or reads as something else.
        s = s.replacingOccurrences(of: #"[\[\]{}<>*_|\x{E000}-\x{F8FF}]"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // It falls silent at a stop; without one it goes on.
        if let last = s.last, !".!?;:,…·".contains(last), !".!?…".contains(s.dropLast().last ?? " ") { s += "." }
        return s
    }

    /// The model was taught numbers as words. «144.000» is one number; «3:16» are two.
    static func numbersInWords(_ text: String, _ language: SpokenLanguage) -> String {
        let speller = NumberFormatter()
        speller.numberStyle = .spellOut
        speller.locale = Locale(identifier: language.rawValue)
        return text.replacing(#/\d{1,3}(?:\.\d{3})+(?!\d)|\d+/#) { match in
            Int(match.output.filter { $0 != "." }).flatMap { speller.string(from: NSNumber(value: $0)) } ?? String(match.output)
        }
    }

    static func isShort(_ text: String) -> Bool { text.split(separator: " ").count <= 2 }

    /// The slowest it reads is some 9 letters a second.
    static func longest(_ text: String) -> Float { min(29, 3 + Float(text.count) / 7) }

    /// The model's own mark for half a second of silence, and its makers' sentence for each language.
    static func filler(_ language: SpokenLanguage) -> String {
        "\u{E004} " + (language == .greek ? "Μικρά πουλιά πέταξαν πάνω από το ήσυχο ποτάμι." : "Varios pájaros volaban sobre el río tranquilo.")
    }

    /// The sound up to the first real silence after a voice; nil while there is none yet.
    static func beforePause(_ samples: [Float], sampleRate: Double) -> [Float]? {
        let step = Int(sampleRate / 100)
        let loudness = stride(from: 0, to: samples.count - step, by: step).map { i in
            (samples[i..<i + step].reduce(0) { $0 + $1 * $1 } / Float(step)).squareRoot()
        }
        guard let peak = loudness.max(), peak > 0.01, let first = loudness.firstIndex(where: { $0 > peak * 0.15 }) else { return nil }
        var quiet = 0
        for i in first..<loudness.count {
            quiet = loudness[i] < peak * 0.03 ? quiet + 1 : 0
            guard quiet == 20 else { continue }
            var word = Array(samples[max(0, first - 5) * step..<(i - 11) * step])
            let fade = min(word.count, step * 2)
            for k in 0..<fade { word[word.count - 1 - k] *= Float(k) / Float(fade) }
            return word
        }
        return nil
    }
}
