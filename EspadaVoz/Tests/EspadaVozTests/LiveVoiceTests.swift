import AVFAudio
import XCTest
@testable import EspadaVoz

/// The online voices for real. Each runs only when it is given what it needs, since Gemini charges.
final class LiveVoiceTests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment
    private var cache: PaidAudioCache { PaidAudioCache(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)) }

    /// `VOZ_GEMINI_KEY_FILE`: a file with the key, so it is never on a command line or in a log.
    func testGeminiReadsTheThreeLanguages() async throws {
        guard let path = env["VOZ_GEMINI_KEY_FILE"] else { throw XCTSkip("no key") }
        let key = try String(contentsOf: URL(filePath: path), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        guard VoiceService.gemini.looksRight(key) else { return XCTFail("not the shape of a Gemini key") }
        let texts = [("es_juan3-16", "Porque de tal manera amó Dios al mundo, que ha dado a su Hijo unigénito, para que todo aquel que en él cree, no se pierda, mas tenga vida eterna."),
                     ("es_juan11-35", "Jesús lloró."), ("el_juan11-35", "ἐδάκρυσεν ὁ Ἰησοῦς."),
                     ("he_salmo23-1", "מִזְמ֥וֹר לְדָוִ֑ד יְהוָ֥ה רֹ֝עִ֗י לֹ֣א אֶחְסָֽר׃")]
        for model in GeminiVoice.Model.allCases {
            let voice = GeminiVoice(key: key, model: model, cache: cache)
            for (name, text) in texts {
                let began = Date()
                let parts = Heard()
                let clip = try await voice.speech(for: text, language: XCTUnwrap(SpokenText.language(of: text))) {
                    if await parts.clips.isEmpty { print("VOZ \(name) \(model) first sound in \(Date().timeIntervalSince(began)) s") }
                    await parts.add($0)
                }
                print("VOZ \(name) \(model) audio \(clip.seconds) s in \(Date().timeIntervalSince(began)) s")
                XCTAssertGreaterThan(clip.seconds, 0.5)
                XCTAssertGreaterThan(clip.samples.map(abs).max() ?? 0, 0.05)
                if let out = env["VOZ_OUT"] { try clip.write(URL(filePath: out).appending(path: "\(name)__\(model).wav")) }
            }
        }
    }

    /// `VOZ_ELEVEN_MP3`: a sound ElevenLabs made, handed back as its answer.
    func testRealElevenLabsSoundIsRead() async throws {
        guard let path = env["VOZ_ELEVEN_MP3"] else { throw XCTSkip("no sound") }
        let sound = try Data(contentsOf: URL(filePath: path))
        let voice = ElevenLabsVoice(key: "k", cache: cache, transport: { request in
            let stream = request.url!.path.hasSuffix("/stream")
            return (sending(stream ? Data() : sound), HTTPURLResponse(url: request.url!, statusCode: stream ? 400 : 200, httpVersion: nil, headerFields: nil)!)
        })
        let clip = try await voice.speech(for: "Porque de tal manera", language: .spanish)
        print("VOZ mp3 \(clip.seconds) s at \(clip.sampleRate)")
        XCTAssertEqual(clip.seconds, 10.8, accuracy: 0.6)
        XCTAssertGreaterThan(clip.samples.map(abs).max() ?? 0, 0.05)
    }
}

extension SpeechClip {
    func write(_ url: URL) throws {
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate,
                                                              AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        try file.write(from: buffer)
    }
}
