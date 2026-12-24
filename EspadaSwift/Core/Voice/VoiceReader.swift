import EspadaVoz
import Foundation
import MediaPlayer
import Observation

extension VerseRow {
    /// The verse as the reader shows it: no Strong codes, no titles, the red letters' text.
    var shownText: String {
        ESwordText.spoken(RedLetterText.runs(raw: body, plainFallback: plain, rtfCell: bodyIsRTF))
    }
}

/// The words of a verse to say aloud. An interlinear prints each word in Greek or Hebrew, in Latin
/// letters and in Spanish, and nobody can listen to that.
enum SpokenVerseText {
    static func of(_ row: VerseRow) -> String { of(raw: row.body, shown: row.shownText) }

    static func of(raw: String, shown: String) -> String {
        // iRV 1960+: its Spanish is in reading order, `<blu>` the words and grey the added ones.
        if has(raw, "<grk>") || has(raw, "<heb>"), has(raw, "<blu>") {
            let spanish = parts(raw, #"<blu>(.*?)</blu>|<span style="color:\s*#C0C0C0;?">(.*?)</span>"#)
            if !spanish.isEmpty { return spanish }
        }
        guard mixesScripts(shown) else { return shown }
        // The others keep the original's order, where their Spanish makes no sentence: the original.
        let main = raw.replacingOccurrences(of: #"(?is)<not>.*?</not>|<lx>.*?</lx"#, with: "", options: .regularExpression)
        for pattern in [#"<grk>(.*?)</grk>"#, #"<heb>(.*?)</heb>"#, #"<font color=green>(.*?)</font>"#] {
            let original = parts(main, pattern)
            if !original.isEmpty { return original }
        }
        return shown
    }

    private static func has(_ raw: String, _ tag: String) -> Bool { raw.range(of: tag, options: .caseInsensitive) != nil }

    private static func mixesScripts(_ text: String) -> Bool {
        var latin = 0, original = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x61...0x7A, 0xE0...0x17F: latin += 1
            case 0x370...0x3FF, 0x1F00...0x1FFF, 0x5D0...0x5EA: original += 1
            default: break
            }
        }
        return latin > 5 && original > 5
    }

    private static func parts(_ raw: String, _ pattern: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return "" }
        let text = raw as NSString
        return regex.matches(in: raw, range: NSRange(location: 0, length: text.length)).compactMap { match in
            (1..<match.numberOfRanges).map(match.range(at:)).first { $0.location != NSNotFound }.map(text.substring)
        }
        .map { $0.replacingOccurrences(of: #"<[^>]*>|[•→►‹›\d]"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")
    }
}

/// Reads the Bible aloud: which voice, from where, and what the lock screen shows.
@MainActor @Observable
final class VoiceReader {
    enum Engine: String, CaseIterable, Identifiable {
        case rodrigo, elevenLabs, gemini
        var id: Self { self }
        var title: String {
            switch self {
            case .rodrigo: "Rodrigo"
            case .elevenLabs: "ElevenLabs"
            case .gemini: "Gemini"
            }
        }
        var service: VoiceService? {
            switch self {
            case .rodrigo: nil
            case .elevenLabs: .elevenLabs
            case .gemini: .gemini
            }
        }
        func speaks(_ language: SpokenLanguage) -> Bool { self != .rodrigo || language != .hebrew }
    }

    /// The chapter being read.
    struct Place: Equatable {
        let book: Int
        let chapter: Int
        let path: String?
        let bible: String?
    }

    var engine: Engine { didSet { defaults.set(engine.rawValue, forKey: "voz.motor"); changeVoice(engine != oldValue) } }
    var geminiModel: GeminiVoice.Model { didSet { defaults.set(geminiModel.rawValue, forKey: "voz.gemini"); changeVoice(geminiModel != oldValue) } }
    /// On to the next chapter by itself. Off until asked for: the online voices charge.
    var goesOn: Bool { didSet { defaults.set(goesOn, forKey: "voz.sigue") } }
    /// How fast it reads: 1 is the voice's own pace. Heard at once.
    var speed: Double {
        didSet {
            defaults.set(speed, forKey: "voz.velocidad")
            reader?.speed = speed
        }
    }
    /// From a quarter of the pace to twice it, in steps of a twentieth.
    static let speeds = (5...40).map { Double($0) / 20 }
    /// The Bible's «Escuchar» panel.
    var showsPanel = false

    private(set) var place: Place?
    private(set) var word: String?
    private(set) var keys: Set<VoiceService> = []
    private(set) var offlineReady: Bool
    /// From 0 to 1 while the offline voice comes; nil otherwise.
    private(set) var download: Double?
    private(set) var downloadProblem: String?
    /// What the reading's own language lacked: said in the panel.
    private(set) var missing: String?
    private var reader: ReadAloud?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let files: VoiceFiles
    @ObservationIgnored private let cache: PaidAudioCache
    @ObservationIgnored private let makeOutput: @MainActor () -> SpeechOutput
    /// For tests: a voice in the place of the three.
    @ObservationIgnored var testMaker: SpeechMaker?
    @ObservationIgnored private weak var session: StudySession?
    @ObservationIgnored private var downloading: Task<Void, Never>?
    /// The verse this marked last. The reader who marks another is studying it: the reading goes
    /// on, and leaves the page alone.
    @ObservationIgnored private var marked: Int?
    @ObservationIgnored private var hasRemote = false
    @ObservationIgnored private var isOffline = false
    /// Awaited before Rodrigo is opened.
    @ObservationIgnored var makeRoom: @Sendable () async -> Void = {}

    init(
        defaults: UserDefaults = .standard,
        files: VoiceFiles = VoiceFiles(folder: .applicationSupportDirectory.appending(path: "Voces/zonos3-mini")),
        output: @escaping @MainActor () -> SpeechOutput = { SpeakerOutput() }
    ) {
        self.defaults = defaults
        self.files = files
        cache = PaidAudioCache(folder: .cachesDirectory.appending(path: "Voces"))
        makeOutput = output
        engine = defaults.string(forKey: "voz.motor").flatMap(Engine.init) ?? .rodrigo
        geminiModel = defaults.string(forKey: "voz.gemini").flatMap(GeminiVoice.Model.init) ?? .flash
        goesOn = defaults.bool(forKey: "voz.sigue")
        let kept = defaults.object(forKey: "voz.velocidad") as? Double ?? 1
        speed = Self.speeds.min { abs($0 - kept) < abs($1 - kept) } ?? 1
        offlineReady = files.isReady
        keys = Set(VoiceService.allCases.filter { $0.key != nil })
        // The voice of the first betas (400 MB) and what its runtime left behind.
        for old in ["Voces/supertonic-3", "Microsoft/DeveloperTools/.onnxruntime"] {
            try? FileManager.default.removeItem(at: .applicationSupportDirectory.appending(path: old))
        }
    }

    // MARK: - What it is doing

    var state: ReadAloud.State { reader?.state ?? .idle }
    var isReading: Bool { state != .idle && place != nil }
    /// Rodrigo reads: he takes 1.7 GB of what iOS lets the app have.
    var takesMemory: Bool { state != .idle && isOffline }
    func isSaying(_ word: String) -> Bool { state != .idle && self.word == word }
    var problem: String? { reader?.problem ?? missing }
    var downloadBytes: Int64 { files.totalBytes }

    /// «Génesis 1:3».
    var title: String? {
        guard let place, let verse = reader?.verse else { return nil }
        return BibleBooks.reference(book: place.book, chapter: place.chapter, verse: verse)
    }

    func isReady(_ engine: Engine) -> Bool {
        engine.service.map(keys.contains) ?? offlineReady
    }

    /// The chosen voice, or for a language that it does not speak one that does.
    func engine(for language: SpokenLanguage) -> Engine? {
        let speaker = engine.speaks(language) ? engine : Engine.allCases.first { $0.speaks(language) && isReady($0) }
        return speaker.flatMap { isReady($0) ? $0 : nil }
    }

    // MARK: - Reading

    /// Reads the chapter on screen from a verse on. Without a voice to read it, opens the panel.
    func listen(_ session: StudySession, bible: String?, from verse: Int) {
        self.session = session
        let verses = Self.spoken(session.chapterVerses)
        guard let first = verses.lazy.compactMap({ SpokenText.language(of: $0.text) }).first else { return }
        stop()
        guard let maker = maker(for: first) else {
            showsPanel = true
            return
        }
        place = Place(book: session.book, chapter: session.chapter, path: session.activeBiblePath, bible: bible)
        marked = session.verse
        let reader = openReader()
        reader.read(verses, from: verse, with: maker)
        if reader.problem != nil { showsPanel = true }
    }

    /// Says one Greek or Hebrew word. False when no voice can: then the panel is to be shown.
    func say(_ word: String) -> Bool {
        stop()
        guard let language = SpokenText.language(of: word), let maker = maker(for: language) else { return false }
        self.word = word
        openReader().read([SpokenVerse(verse: 1, text: word)], from: nil, with: maker)
        return problem == nil
    }

    func playOrPause() {
        if state == .paused { reader?.resume() } else { reader?.pause() }
    }

    /// Asked for by hand, so the page goes back to following the reading.
    func next() { followAgain(); reader?.next() }
    func previous() { followAgain(); reader?.previous() }

    func stop() {
        reader?.stop()
        place = nil
        word = nil
        missing = nil
        marked = nil
        updateNowPlaying()
    }

    private static func spoken(_ rows: [VerseRow]) -> [SpokenVerse] {
        rows.map { SpokenVerse(verse: $0.verse, text: SpokenVerseText.of($0)) }
    }

    private func maker(for language: SpokenLanguage) -> SpeechMaker? {
        if let testMaker { return testMaker }
        guard let engine = engine(for: language) else {
            missing = language == .hebrew && engine == .rodrigo
                ? "Rodrigo no lee hebreo. Para oírlo hace falta la clave de ElevenLabs o de Gemini."
                : nil
            return nil
        }
        missing = nil
        isOffline = engine == .rodrigo
        switch engine {
        case .rodrigo: return OfflineVoice(folder: files.folder, makeRoom: makeRoom)
        case .elevenLabs: return VoiceService.elevenLabs.key.map { ElevenLabsVoice(key: $0, cache: cache) }
        case .gemini: return VoiceService.gemini.key.map { GeminiVoice(key: $0, model: geminiModel, cache: cache) }
        }
    }

    private func openReader() -> ReadAloud {
        if let reader { return reader }
        let new = ReadAloud(output: makeOutput())
        new.speed = speed
        new.changed = { [weak self] in self?.follow() }
        new.more = { [weak self] in await self?.nextChapter() ?? [] }
        reader = new
        return new
    }

    /// Another voice chosen while reading: from the verse that was being read.
    private func changeVoice(_ changed: Bool) {
        guard changed, isReading, let session, let verse = reader?.verse, let place, isOnScreen(place) else { return }
        guard state != .paused else { return stop() }
        listen(session, bible: place.bible, from: verse)
    }

    private func isOnScreen(_ place: Place) -> Bool {
        guard let session else { return false }
        return session.book == place.book && session.chapter == place.chapter && session.activeBiblePath == place.path
    }

    private func followAgain() {
        if let place, isOnScreen(place) { marked = session?.verse }
    }

    private func follow() {
        if state == .idle, reader?.problem == nil { place = nil; word = nil }
        if state == .idle, place != nil, reader?.problem != nil { showsPanel = true }
        if let place, let session, let verse = reader?.verse, isOnScreen(place), marked == session.verse {
            session.followReading(verse)
            marked = session.verse
        }
        updateNowPlaying()
    }

    private func nextChapter() async -> [SpokenVerse] {
        guard goesOn, let place, let session, isOnScreen(place), marked == session.verse else { return [] }
        session.nextChapter()
        let next = Place(book: session.book, chapter: session.chapter, path: place.path, bible: place.bible)
        guard next != place else { return [] }
        let key = "\(place.path ?? "")|\(next.book)|\(next.chapter)"
        for _ in 0..<100 where session.lastPresentedChapterKey != key {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard session.lastPresentedChapterKey == key, isOnScreen(next), self.place == place else { return [] }
        self.place = next
        marked = session.verse
        return Self.spoken(session.chapterVerses)
    }

    // MARK: - The voices

    func save(_ key: String, for service: VoiceService) -> Bool {
        guard service.save(key) else { return false }
        keys.insert(service)
        missing = nil
        return true
    }

    func removeKey(of service: VoiceService) {
        if engine.service == service { stop() }
        service.remove()
        keys.remove(service)
    }

    func downloadOfflineVoice(asked: Bool = true) {
        guard downloading == nil else { return }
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
                downloadProblem = "Sin conexión a internet: no se pudo descargar la voz."
            } catch {
                downloadProblem = (error as? VoiceError)?.message ?? "No se pudo descargar la voz."
            }
            download = nil
            downloading = nil
            offlineReady = files.isReady
            defaults.removeObject(forKey: Self.isComing)
        }
    }

    /// The voice was on its way when the app was closed: the system went on with it.
    func goOnWithDownload() {
        if defaults.bool(forKey: Self.isComing) { downloadOfflineVoice(asked: false) }
    }
    private static let isComing = "voz.descargando"

    func cancelDownload() { downloading?.cancel() }

    func removeOfflineVoice() {
        if engine == .rodrigo { stop() }
        try? files.remove()
        offlineReady = files.isReady
    }

    // MARK: - Lock screen

    private func updateNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        guard isReading, let title else {
            if hasRemote { center.nowPlayingInfo = nil }
            return
        }
        addRemote()
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: place?.bible ?? "Espada",
            MPNowPlayingInfoPropertyPlaybackRate: state == .paused ? 0.0 : speed
        ]
    }

    private func addRemote() {
        guard !hasRemote else { return }
        hasRemote = true
        let center = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ act: @escaping @MainActor (VoiceReader) -> Void) {
            command.addTarget { [weak self] _ in
                Task { @MainActor in
                    if let self, self.isReading { act(self) }
                }
                return .success
            }
        }
        add(center.playCommand) { if $0.state == .paused { $0.playOrPause() } }
        add(center.pauseCommand) { if $0.state != .paused { $0.playOrPause() } }
        add(center.togglePlayPauseCommand) { $0.playOrPause() }
        add(center.nextTrackCommand) { $0.next() }
        add(center.previousTrackCommand) { $0.previous() }
    }
}
