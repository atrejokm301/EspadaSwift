import AVFAudio
import CryptoKit
import Foundation

/// The sound of a text: one channel, from -1 to 1.
public struct SpeechClip: Sendable {
    public var samples: [Float]
    public var sampleRate: Double
    public init(samples: [Float], sampleRate: Double) {
        self.samples = samples
        self.sampleRate = sampleRate
    }
    public var seconds: Double { Double(samples.count) / sampleRate }
}

/// Makes the sound of a text.
public protocol SpeechMaker: Sendable {
    func speech(for text: String, language: SpokenLanguage) async throws -> SpeechClip
    /// The same, handing over each part as soon as it is there: the first is heard while the rest is
    /// still being made. The parts together are the clip it returns.
    func speech(for text: String, language: SpokenLanguage,
                part: @Sendable (SpeechClip) async throws -> Void) async throws -> SpeechClip
}

public extension SpeechMaker {
    func speech(for text: String, language: SpokenLanguage,
                part: @Sendable (SpeechClip) async throws -> Void) async throws -> SpeechClip {
        let whole = try await speech(for: text, language: language)
        try await part(whole)
        return whole
    }
}

public enum VoiceError: Error, Equatable {
    case badModel(String)
    case languageNotSpoken, tooLittleMemory, noRoom
    case keyRefused, keyLacksSpeech, outOfCredit, busy, offline
    case service(Int)

    /// The service understood who asked, and would not do it that way.
    var isRefusedRequest: Bool { if case .service(let code) = self { (400..<500).contains(code) } else { false } }

    public var message: String {
        switch self {
        case .badModel: "La voz descargada no funciona. Bórrela y descárguela de nuevo."
        case .languageNotSpoken: "Esta voz no lee hebreo. Elija ElevenLabs o Gemini."
        case .tooLittleMemory: "No hay memoria libre para esta voz. Cierre otras apps, o elija ElevenLabs o Gemini."
        case .noRoom: "No hay espacio libre en este dispositivo para descargar la voz."
        case .keyRefused: "El servicio no aceptó la clave. Revísela aquí abajo."
        case .keyLacksSpeech: "La clave no tiene permiso para leer en voz alta (Text to Speech)."
        case .outOfCredit: "Se acabó el saldo de este servicio."
        case .busy: "El servicio está ocupado. Inténtelo en un momento."
        case .offline: "Sin conexión a internet. Rodrigo lee sin ella."
        case .service(let code): "El servicio de voz falló (\(code))."
        }
    }
}

/// A sound file as samples.
func clip(from data: Data) throws -> SpeechClip {
    let kind = data.starts(with: Data("RIFF".utf8)) ? "wav" : "mp3"
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(kind)")
    try data.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
        throw VoiceError.badModel("audio")
    }
    try file.read(into: buffer)
    guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { throw VoiceError.badModel("audio") }
    return SpeechClip(samples: Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))),
                      sampleRate: file.processingFormat.sampleRate)
}

/// 16-bit sound that comes a little at a time, handed on in parts long enough not to run dry.
struct ArrivingSound {
    let sampleRate: Int
    private(set) var pcm = Data()
    private var sent = 0

    init(sampleRate: Int) { self.sampleRate = sampleRate }

    /// What is ready to be heard: 0.6 s to begin with, then 0.4 s at a time.
    mutating func add(_ data: Data) -> SpeechClip? {
        pcm.append(data)
        return (pcm.count - sent) / 2 >= sampleRate * (sent == 0 ? 6 : 4) / 10 ? rest() : nil
    }

    mutating func rest() -> SpeechClip? {
        let end = pcm.count / 2 * 2
        guard end > sent else { return nil }
        defer { sent = end }
        return SpeechClip(samples: Self.samples(pcm[sent..<end]), sampleRate: Double(sampleRate))
    }

    var whole: SpeechClip { SpeechClip(samples: Self.samples(pcm.prefix(pcm.count / 2 * 2)), sampleRate: Double(sampleRate)) }

    private static func samples(_ bytes: Data) -> [Float] {
        bytes.withUnsafeBytes { raw in
            (0..<raw.count / 2).map { Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self))) / 32_768 }
        }
    }

    var wav: Data {
        func number(_ v: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(v >> (8 * $0) & 255) }) }
        var file = Data("RIFF".utf8)
        file += number(36 + pcm.count, 4)
        file += Data("WAVEfmt ".utf8)
        for (value, bytes) in [(16, 4), (1, 2), (1, 2), (sampleRate, 4), (sampleRate * 2, 4), (2, 2), (16, 2)] { file += number(value, bytes) }
        file += Data("data".utf8)
        file += number(pcm.count, 4)
        file += pcm
        return file
    }
}

/// Keeps the sound already paid for, so a chapter heard again costs nothing. The oldest goes first
/// once it is full.
public actor PaidAudioCache {
    private let folder: URL
    private let limit: Int

    public init(folder: URL, limit: Int = 400_000_000) {
        self.folder = folder
        self.limit = limit
    }

    public static func key(_ parts: String...) -> String {
        SHA256.hash(data: Data(parts.joined(separator: "\u{1F}").utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public func data(for key: String) -> Data? {
        let url = folder.appending(path: key)
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return data
    }

    public func remove(_ key: String) { try? FileManager.default.removeItem(at: folder.appending(path: key)) }

    public func store(_ data: Data, for key: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: key), options: .atomic)
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) else { return }
        var files = urls.compactMap { url -> (URL, Int, Date)? in
            guard let v = try? url.resourceValues(forKeys: keys) else { return nil }
            return (url, v.fileSize ?? 0, v.contentModificationDate ?? .distantPast)
        }.sorted { $0.2 < $1.2 }
        var total = files.reduce(0) { $0 + $1.1 }
        while total > limit, files.count > 1 {
            let oldest = files.removeFirst()
            try? FileManager.default.removeItem(at: oldest.0)
            total -= oldest.1
        }
    }
}
