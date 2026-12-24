import EspadaVoz
import SwiftUI
import UIKit
import XCTest
@testable import Espada

@MainActor
final class VoiceReaderTests: XCTestCase {
    private final class FakeOutput: SpeechOutput {
        var speed = 1.0
        var interrupted: (@MainActor () -> Void)?
        var interruptionEnded: (@MainActor () -> Void)?
        var unplugged: (@MainActor () -> Void)?
        var isAloud = true
        var lost: (@MainActor () -> Void)?
        var queue: [@MainActor () -> Void] = []
        func add(_ clip: SpeechClip, finished: @escaping @MainActor () -> Void) { queue.append(finished) }
        func pause() {}
        func resume() {}
        func clear() { queue = [] }
        func stop() { queue = [] }
        func hear() { queue.removeFirst()() }
    }
    private actor FakeVoice: SpeechMaker {
        var asked: [String] = []
        let fails: Bool
        init(fails: Bool = false) { self.fails = fails }
        func speech(for text: String, language: SpokenLanguage) async throws -> SpeechClip {
            if fails { throw VoiceError.outOfCredit }
            asked.append(text)
            return SpeechClip(samples: [0], sampleRate: 44_100)
        }
    }

    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suite = "voz-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }
    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func make(_ output: SpeechOutput, _ maker: SpeechMaker?) -> VoiceReader {
        let files = VoiceFiles(folder: .temporaryDirectory.appending(path: suite))
        let voice = VoiceReader(defaults: defaults, files: files) { output }
        voice.testMaker = maker
        return voice
    }
    private func genesis(_ verses: ClosedRange<Int> = 1...6, text: (Int) -> String = { "Texto del versículo \($0)." }) -> StudySession {
        let session = StudySession()
        session.book = 1
        session.chapter = 1
        session.verse = verses.lowerBound
        session.chapterVerses = verses.map { VerseRow(verse: $0, raw: text($0), tokens: [], plain: text($0)) }
        return session
    }
    private func until(_ what: String, line: UInt = #line, _ test: () -> Bool) async {
        for _ in 0..<150 { if test() { return }; try? await Task.sleep(for: .milliseconds(20)) }
        XCTFail("never: \(what)", line: line)
    }

    func test_aDownloadLeftOnItsWay_isJoinedAtTheNextStart() async {
        // (No files: it is over at once.)
        let voice = VoiceReader(defaults: defaults, files: VoiceFiles(folder: .temporaryDirectory.appending(path: suite), files: [])) { FakeOutput() }
        voice.goOnWithDownload()
        XCTAssertNil(voice.download, "nobody had asked for it")
        defaults.set(true, forKey: "voz.descargando")
        voice.goOnWithDownload()
        XCTAssertNotNil(voice.download)
        await until("over") { voice.download == nil }
        XCTAssertNil(defaults.object(forKey: "voz.descargando"), "nor is it joined a second time")
    }

    func test_markFollowsTheReading_withoutFillingTheRecentVerses() async {
        let out = FakeOutput(), session = genesis(), voice = make(out, FakeVoice())
        session.recentVerses = [RecentVerse(book: 43, chapter: 3, verse: 16)]
        voice.listen(session, bible: "RV", from: 2)
        XCTAssertEqual(session.verse, 2)
        XCTAssertEqual(voice.title, BibleBooks.reference(book: 1, chapter: 1, verse: 2))
        await until("made") { out.queue.count == 3 }
        out.hear()
        XCTAssertEqual(session.verse, 3)
        XCTAssertEqual(session.recentVerses.map(\.verse), [16])
        voice.stop()
        XCTAssertFalse(voice.isReading)
        XCTAssertEqual(session.verse, 3)
    }

    func test_studyingAnotherVerse_leavesThePageAlone_untilAskedByHand() async {
        let out = FakeOutput(), session = genesis(), voice = make(out, FakeVoice())
        voice.listen(session, bible: nil, from: 1)
        await until("made") { out.queue.count == 3 }
        session.selectVerse(6)
        out.hear()
        XCTAssertEqual(session.verse, 6)
        XCTAssertTrue(voice.isReading)
        voice.next()
        XCTAssertEqual(session.verse, 3)
    }

    func test_goingToAnotherChapter_keepsReadingWithoutMovingIt() async {
        let out = FakeOutput(), session = genesis(), voice = make(out, FakeVoice())
        voice.goesOn = true
        voice.listen(session, bible: nil, from: 5)
        await until("made") { out.queue.count == 2 }
        session.book = 2
        session.verse = 1
        out.hear()
        XCTAssertEqual(session.verse, 1)
        XCTAssertEqual(voice.title, BibleBooks.reference(book: 1, chapter: 1, verse: 6))
        out.hear()
        await until("ends, and does not follow into Exodus") { !voice.isReading }
        XCTAssertEqual(session.book, 2)
        XCTAssertEqual(session.chapter, 1)
    }

    func test_stopsAtTheChaptersEnd_unlessAskedToGoOn() async {
        let out = FakeOutput(), session = genesis(1...1), voice = make(out, FakeVoice())
        voice.listen(session, bible: nil, from: 1)
        await until("made") { out.queue.count == 1 }
        out.hear()
        await until("end") { !voice.isReading }
        XCTAssertEqual(session.chapter, 1)
    }

    func test_textIsWhatTheReaderShows() async {
        let maker = FakeVoice(), out = FakeOutput()
        let session = genesis(1...1) { _ in "En el principio <num>H7225</num> creó <num>H1254</num> Dios." }
        let voice = make(out, maker)
        voice.listen(session, bible: nil, from: 1)
        await until("made") { !out.queue.isEmpty }
        let asked = await maker.asked
        XCTAssertEqual(asked, ["En el principio creó Dios."])
    }

    func test_interlinear_isReadInOneLanguage() {
        let irv = #"<heb>בְּ</heb>1 <span style="color:#804DB3;"><sup> PB</sup></span> <blu>En</blu> <heb>→</heb> <span style="color:#C0C0C0;">el</span> <heb>רֵאשִׁית</heb>2 <num>H7225</num>:NCcSFC <blu>principio</blu> <heb>אֵת</heb>5 <num>H853</num>:PA <blu>•</blu>"#
        XCTAssertEqual(SpokenVerseText.of(raw: irv, shown: "x"), "En el principio")
        let ognt = "[<Tr>gar</Tr> <grk>γὰρ</grk> <big><not><grk>γαρ</grk></not></big> <Lx>γάρ</lx</num> <b>porque</b>] [<Tr>Theos</Tr> <grk>Θεὸς</grk> <b>Dios</b>]"
        XCTAssertEqual(SpokenVerseText.of(raw: ognt, shown: "gar γὰρ porque Theos Θεὸς Dios"), "γὰρ Θεὸς")
        XCTAssertEqual(SpokenVerseText.of(raw: "Jesús lloró.", shown: "Jesús lloró."), "Jesús lloró.")
    }

    func test_noVoiceYet_opensThePanel() {
        let voice = make(FakeOutput(), nil), session = genesis()
        voice.listen(session, bible: nil, from: 1)
        XCTAssertTrue(voice.showsPanel)
        XCTAssertFalse(voice.isReading)
        XCTAssertFalse(voice.say("ἀγάπη"))
    }

    func test_hebrewSaysWhatItNeeds() {
        let voice = make(FakeOutput(), nil)
        guard voice.keys.isEmpty else { return }
        XCTAssertFalse(voice.say("חֶסֶד"))
        XCTAssertTrue(voice.problem?.contains("hebreo") == true)
        XCTAssertNil(voice.engine(for: .hebrew))
    }

    /// «Explicar» holds a gigabyte: it is asked to give that back before he takes his own.
    func test_rodrigo_isGivenRoomFirst() async {
        // (No files: he is ready, and cannot be opened.)
        let voice = VoiceReader(defaults: defaults, files: VoiceFiles(folder: .temporaryDirectory.appending(path: suite), files: [])) { FakeOutput() }
        let asked = expectation(description: "asked for room")
        asked.assertForOverFulfill = false
        voice.makeRoom = { asked.fulfill() }
        voice.listen(genesis(), bible: "RV", from: 1)
        await fulfillment(of: [asked], timeout: 5)
        await until("said") { voice.problem != nil }
    }

    func test_failureOpensThePanelWithItsReason() async {
        let voice = make(FakeOutput(), FakeVoice(fails: true))
        voice.listen(genesis(), bible: nil, from: 1)
        await until("told") { voice.showsPanel }
        XCTAssertEqual(voice.problem, VoiceError.outOfCredit.message)
        XCTAssertFalse(voice.isReading)
    }

    func test_word_isSaidOnce() async {
        let out = FakeOutput(), voice = make(out, FakeVoice())
        XCTAssertTrue(voice.say("ἀγάπη"))
        XCTAssertTrue(voice.isSaying("ἀγάπη"))
        XCTAssertFalse(voice.isReading)
        await until("made") { out.queue.count == 1 }
        out.hear()
        await until("end") { !voice.isSaying("ἀγάπη") }
    }

    func test_choicesAreKept() {
        let voice = make(FakeOutput(), nil)
        voice.engine = .gemini
        voice.geminiModel = .flashLite
        voice.goesOn = true
        let again = make(FakeOutput(), nil)
        XCTAssertEqual(again.engine, .gemini)
        XCTAssertEqual(again.geminiModel, .flashLite)
        XCTAssertTrue(again.goesOn)
    }

    func test_speed_isHeardAtOnce_andKept() async {
        XCTAssertEqual(VoiceReader.speeds.first, 0.25)
        XCTAssertEqual(VoiceReader.speeds.last, 2)
        let out = FakeOutput(), voice = make(out, FakeVoice())
        XCTAssertEqual(voice.speed, 1)
        voice.speed = 1.35
        voice.listen(genesis(), bible: nil, from: 1)
        XCTAssertEqual(out.speed, 1.35)
        voice.speed = 0.25
        XCTAssertEqual(out.speed, 0.25)
        XCTAssertTrue(voice.isReading)
        XCTAssertEqual(make(FakeOutput(), nil).speed, 0.25)
        defaults.set(9.0, forKey: "voz.velocidad")
        XCTAssertEqual(make(FakeOutput(), nil).speed, 2)
    }

    func test_backgroundAudioAndLicencesShip() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String], ["audio"])
        for licence in VoiceLicences.all { XCTAssertGreaterThan(VoiceLicences.text(licence.file).count, 500, licence.file) }
    }

    /// Pictures: `TEST_RUNNER_ESPADA_VOICE_SNAPSHOT_DIR=<folder>`.
    func test_pictures() async throws {
        guard let folder = ProcessInfo.processInfo.environment["ESPADA_VOICE_SNAPSHOT_DIR"] else { throw XCTSkip("no folder") }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let session = genesis()
        for theme in [AppTheme.allCases.first!, AppTheme.allCases.last!] {
            for (name, size, engine, reading, type) in [
                ("leyendo", CGSize(width: 368, height: 524), VoiceReader.Engine.rodrigo, true, UIContentSizeCategory.large),
                ("descarga", CGSize(width: 368, height: 524), .rodrigo, false, .large),
                ("clave", CGSize(width: 402, height: 560), .elevenLabs, false, .large),
                ("grande", CGSize(width: 402, height: 780), .gemini, true, .accessibilityLarge)
            ] {
                let out = FakeOutput(), voice = make(out, FakeVoice())
                voice.engine = engine
                if reading {
                    voice.listen(session, bible: "Reina-Valera 1960", from: 1)
                    await until("made") { out.queue.count == 3 }
                }
                let themes = ThemeManager()
                let kept = themes.theme
                themes.theme = theme
                defer { themes.theme = kept }
                await picture(VoicePanel()
                    .environment(voice).environment(session).environment(themes).environment(ModuleStore())
                    .environment(\.colorScheme, theme.preferredColorScheme ?? .light),
                    size: size, type: type, scene: scene, to: "\(folder)/panel-\(name)-\(theme.rawValue).png")
            }
        }
        for height in [669.0, 640.0] {
            let voice = make(FakeOutput(), FakeVoice())
            await picture(HStack { BookToolRail(studyMode: .constant(true), showCrossReferences: .constant(false), book: BookReaderState()); Spacer() }
                .environment(voice).environment(session).environment(ThemeManager()).environment(ModuleStore()).environment(ChromeScrollController()),
                size: CGSize(width: 200, height: height), type: .large, scene: scene, to: "\(folder)/rail-\(Int(height)).png")
        }
    }

    private func picture(_ view: some View, size: CGSize, type: UIContentSizeCategory, scene: UIWindowScene, to path: String) async {
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.traitOverrides.preferredContentSizeCategory = type
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        try? await Task.sleep(for: .seconds(1.2))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        try? image.pngData()?.write(to: URL(filePath: path))
        window.isHidden = true
        window.rootViewController = nil
    }
}
