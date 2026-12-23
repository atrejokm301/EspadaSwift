import Foundation

/// Sends one request and hands over its answer as it arrives.
public typealias Transport = @Sendable (URLRequest) async throws -> (AsyncThrowingStream<Data, Error>, HTTPURLResponse)

/// The session keeps no cookies and nothing on disk.
public let liveTransport: Transport = { request in
    let (bytes, response) = try await session.bytes(for: request)
    guard let http = response as? HTTPURLResponse else { throw VoiceError.service(0) }
    let stream = AsyncThrowingStream<Data, Error> { out in
        let reading = Task {
            do {
                var some: [UInt8] = []
                for try await byte in bytes {
                    some.append(byte)
                    if some.count == 2048 {
                        out.yield(Data(some))
                        some.removeAll(keepingCapacity: true)
                    }
                }
                out.yield(Data(some))
                out.finish()
            } catch { out.finish(throwing: error) }
        }
        out.onTermination = { _ in reading.cancel() }
    }
    return (stream, http)
}
private let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 60
    return URLSession(configuration: c)
}()

private func receive(_ request: URLRequest, _ transport: Transport, _ use: (Data) async throws -> Void) async throws {
    do {
        let (answer, response) = try await transport(request)
        guard (200..<300).contains(response.statusCode) else {
            var body = Data()
            for try await data in answer where body.count < 2000 { body.append(data) }
            throw refusal(response.statusCode, String(decoding: body.prefix(2000), as: UTF8.self))
        }
        for try await data in answer { try await use(data) }
        // A cancelled answer just ends: half a verse must not pass for a whole one.
        try Task.checkCancellation()
    } catch let error as URLError {
        switch error.code {
        case .cancelled: throw CancellationError()
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost, .timedOut: throw VoiceError.offline
        default: throw VoiceError.service(error.errorCode)
        }
    }
}

private func refusal(_ status: Int, _ body: String) -> VoiceError {
    switch status {
    case 401 where body.contains("missing_permissions"), 403 where body.contains("missing_permissions"): .keyLacksSpeech
    case _ where body.contains("quota_exceeded"), 402: .outOfCredit
    case 400 where body.contains("API_KEY_INVALID"), 401, 403: .keyRefused
    case 429, 503: .busy
    default: .service(status)
    }
}

/// ElevenLabs' v4 voice, with a voice of its own for each language.
public struct ElevenLabsVoice: SpeechMaker {
    public static let voices: [SpokenLanguage: String] = [
        .spanish: "SYJGdd62L3imfzgTqyem", .greek: "n0vzWypeCK1NlWPVwhOc", .hebrew: "l7Q9rbdCC6j3J5dNlOOg"
    ]
    private let key: String, cache: PaidAudioCache, transport: Transport

    public init(key: String, cache: PaidAudioCache, transport: @escaping Transport = liveTransport) {
        self.key = key
        self.cache = cache
        self.transport = transport
    }

    public func speech(for text: String, language: SpokenLanguage) async throws -> SpeechClip {
        try await speech(for: text, language: language) { _ in }
    }

    public func speech(for text: String, language: SpokenLanguage,
                       part: @Sendable (SpeechClip) async throws -> Void) async throws -> SpeechClip {
        guard let voice = Self.voices[language] else { throw VoiceError.languageNotSpoken }
        let words = SpokenText.prepared(text, language: language)
        let model = "eleven_v4"
        let id = PaidAudioCache.key(model, voice, words)
        if let kept = await cache.data(for: id) {
            if let clip = try? clip(from: kept) {
                try await part(clip)
                return clip
            }
            await cache.remove(id)
        }
        func request(_ path: String) throws -> URLRequest {
            var request = URLRequest(url: URL(string: "https://api.elevenlabs.io/v1/text-to-dialogue\(path)")!)
            request.httpMethod = "POST"
            request.setValue(key, forHTTPHeaderField: "xi-api-key")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "model_id": model, "language_code": language.rawValue, "inputs": [["text": words, "voice_id": voice]]
            ] as [String: Any])
            return request
        }
        var sound = ArrivingSound(sampleRate: 32_000)
        do {
            try await receive(request("/stream?output_format=pcm_32000"), transport) { data in
                if let ready = sound.add(data) { try await part(ready) }
            }
            guard !sound.pcm.isEmpty else { throw VoiceError.service(200) }
            if let last = sound.rest() { try await part(last) }
            await cache.store(sound.wav, for: id)
            return sound.whole
        } catch let error as VoiceError where sound.pcm.isEmpty && (error == .keyRefused || error.isRefusedRequest) {
            // Not every plan may be given every kind of sound: the whole verse at once, then.
            var data = Data()
            try await receive(request("?output_format=mp3_44100_128"), transport) { data.append($0) }
            let made = try clip(from: data)
            await cache.store(data, for: id)
            try await part(made)
            return made
        }
    }
}

/// Google's Gemini voice.
public struct GeminiVoice: SpeechMaker {
    public enum Model: String, Sendable, CaseIterable {
        case flash = "gemini-3.8-flash-tts"
        case flashLite = "gemini-3.8-flash-lite-tts"
    }
    private struct Event: Decodable {
        struct Delta: Decodable { let mime_type: String?; let data: String? }
        struct Interaction: Decodable { let status: String? }
        let event_type: String
        let delta: Delta?
        let interaction: Interaction?
    }
    private let key: String, model: Model, voice: String, cache: PaidAudioCache, transport: Transport

    public init(key: String, model: Model, voice: String = "Gacrux", cache: PaidAudioCache,
                transport: @escaping Transport = liveTransport) {
        self.key = key
        self.model = model
        self.voice = voice
        self.cache = cache
        self.transport = transport
    }

    public func speech(for text: String, language: SpokenLanguage) async throws -> SpeechClip {
        try await speech(for: text, language: language) { _ in }
    }

    public func speech(for text: String, language: SpokenLanguage,
                       part: @Sendable (SpeechClip) async throws -> Void) async throws -> SpeechClip {
        let words = SpokenText.prepared(text, language: language)
        let style = "calm, reverent reading of Scripture" + (language == .spanish ? ", warm Latin American Spanish" : "")
        let id = PaidAudioCache.key(model.rawValue, voice, style, words)
        if let kept = await cache.data(for: id) {
            if let clip = try? clip(from: kept) {
                try await part(clip)
                return clip
            }
            await cache.remove(id)
        }
        var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model.rawValue, "store": false, "stream": true,
            "input": [["type": "user_input", "content": [[
                "type": "text", "text": words, "annotations": [["type": "speech_metadata", "style": style]]
            ]]]],
            "response_format": ["type": "audio"],
            "generation_config": ["speech_config": [["voice": voice]]]
        ] as [String: Any])
        var sound = ArrivingSound(sampleRate: 24_000), waiting = Data(), complete = false
        try await receive(request, transport) { data in
            waiting.append(data)
            while let end = waiting.firstIndex(of: 10) {
                let line = waiting[..<end]
                waiting = Data(waiting[(end + 1)...])
                guard line.starts(with: Data("data:".utf8)),
                      let event = try? JSONDecoder().decode(Event.self, from: Data(line.dropFirst(5))) else { continue }
                if event.event_type == "interaction.completed" { complete = event.interaction?.status == "completed" }
                guard event.delta?.mime_type?.hasPrefix("audio/") == true, let coded = event.delta?.data,
                      let more = Data(base64Encoded: coded), let ready = sound.add(more) else { continue }
                try await part(ready)
            }
        }
        // Cut short, it is neither the verse nor worth keeping.
        guard complete, !sound.pcm.isEmpty else { throw VoiceError.service(200) }
        if let last = sound.rest() { try await part(last) }
        await cache.store(sound.wav, for: id)
        return sound.whole
    }
}
