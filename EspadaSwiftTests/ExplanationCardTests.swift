import EspadaGemma
import SwiftUI
import XCTest
@testable import Espada
@testable import EspadaVoz

/// «Explicar» on the screens it stands on, as the iPhone Duo shows them. The texts are invented, and a
/// stand-in writes in the model's place. With `ESPADA_BOOK_SNAPSHOT_DIR` set (`StudyTabsLayoutTests`)
/// the pictures are saved, to be looked at by eye.
@MainActor
final class ExplanationCardTests: XCTestCase {
    private struct Room {
        let name: String, size: CGSize, sizeClass: UserInterfaceSizeClass, sideways: Bool
        // (The test host keeps 84 pt at the right for itself: see `StudyTabsLayoutTests`.)
        static let folded = Room(name: "folded", size: CGSize(width: 466 + 84, height: 678), sizeClass: .compact, sideways: false)
        static let open = Room(name: "open", size: CGSize(width: 951, height: 669), sizeClass: .regular, sideways: true)
        static let upright = Room(name: "upright", size: CGSize(width: 669 + 84, height: 951), sizeClass: .regular, sideways: false)
    }

    private static let note = """
        El río crecía cada primavera, y los pescadores —hombres pacientes— levantaban sus chozas más arriba (Gn 1:5). \
        «Nadie discute con el agua», decía Tomás, que había visto subir y bajar la corriente cuarenta veces.

        Quizá por eso la aldea se llama Altamar. Otros piensan que el nombre viene de una torre que ya no existe; \
        no hay manera de saberlo, porque los papeles se perdieron en la crecida del año 12.

        Años después, su hija Inés escribió la historia en un cuaderno azul.
        """
    private static let answer = """
        «El río crecía cada primavera» = cada año, en primavera, subía el agua del río.
        «los pescadores —hombres pacientes— levantaban sus chozas más arriba» = los pescadores, que tenían paciencia, volvían a hacer sus casitas en un lugar más alto.
        «Otros piensan que el nombre viene de una torre que ya no existe» = hay quien cree que la aldea se llama así por una torre que desapareció, pero no es seguro.
        «su hija Inés escribió la historia en un cuaderno azul» = la hija de Tomás, Inés, lo contó por escrito.
        """

    private var folder: URL!
    private var defaults: UserDefaults!
    private var automationWas: Bool?

    override func setUp() async throws {
        folder = .temporaryDirectory.appending(path: "tarjeta-\(UUID().uuidString)")
        defaults = UserDefaults(suiteName: folder.lastPathComponent)
        automationWas = StudyTabsLayoutTests.setAccessibilityAutomation(true)
    }
    override func tearDown() async throws {
        if let automationWas { StudyTabsLayoutTests.setAccessibilityAutomation(automationWas) }
        defaults.removePersistentDomain(forName: folder.lastPathComponent)
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - On its screens

    func test_itOpensOverTheText_andATouchedLineLightsItsPhrase() throws {
        for (screen, room, theme) in [
            (Screen.commentary, Room.folded, AppTheme.mutedLila), (.commentary, .open, .trueDark), (.commentary, .upright, .mutedLila),
            (.dictionary, .folded, .trueDark), (.dictionary, .open, .mutedLila), (.lexicon, .folded, .mutedLila), (.lexicon, .open, .trueDark)
        ] {
            let what = "\(screen)-\(room.name)-\(theme.rawValue)"
            let explainer = try makeExplainer(ExplainStandIn { _, _ in Self.answer })
            let window = try host(screen, room, theme, explainer)
            defer { close(window) }
            spin(3) { self.element("Explicar", in: window) != nil }
            try picture(window, "\(what)-0-closed")
            let pill = try XCTUnwrap(element("Explicar", in: window), "\(what): no pill")
            XCTAssertTrue(frame(pill, window).width < 170 && frame(pill, window).height > 33.9, "\(what): \(frame(pill, window))")
            XCTAssertTrue(pill.accessibilityActivate())
            spin(3) { self.element("La hija de Tomás", in: window) != nil }
            spin(0.4)
            // The original is still there, under the explanation.
            XCTAssertNotNil(element("Explicación de una IA", in: window), what)
            let line = try XCTUnwrap(element("Cada año, en primavera", in: window), "\(what): no explanation")
            let original = try XCTUnwrap(element("Nadie discute con el agua", in: window), "\(what): the original is gone")
            XCTAssertGreaterThan(frame(original, window).minY, frame(line, window).maxY, what)
            try checkLines(window, what)
            try picture(window, "\(what)-1-whole")
            // (On a small screen it is further down.)
            let isInSight = frame(original, window).minY < room.size.height - 120

            let before = try pixels(window)
            XCTAssertTrue(line.accessibilityActivate())
            spin(0.5)
            XCTAssertEqual(explainer.cards.values.first?.touched?.phrase, "El río crecía cada primavera", what)
            try checkLines(window, what)
            try picture(window, "\(what)-2-touched")
            // Lit: the colour behind its phrase wasn't on the screen before.
            let lit = try pixels(window).count(of: theme, notIn: before)
            if isInSight { XCTAssertGreaterThan(lit, 300, "\(what): nothing is lit") }

            // (The part of a line that takes a touch is as tall as a finger.)
            XCTAssertGreaterThan(frame(try XCTUnwrap(element("La hija de Tomás", in: window)), window).height, 43.9, what)

            XCTAssertTrue(try XCTUnwrap(element("Cerrar la explicación", in: window)).accessibilityActivate())
            spin(3) { self.element("Cada año, en primavera", in: window) == nil }
            XCTAssertNil(element("Cada año, en primavera", in: window), "\(what): it did not close")
            XCTAssertNotNil(element("Nadie discute con el agua", in: window), what)
        }
    }

    func test_aCrossReference_hasNothingToExplain() throws {
        let explainer = try makeExplainer(ExplainStandIn())
        let window = try host(.dictionary, .folded, .mutedLila, explainer, text: "Véase ALTAMAR.")
        defer { close(window) }
        XCTAssertNotNil(element("ALDEA", in: window))
        XCTAssertNil(element("Explicar", in: window))
    }

    /// The first thing a reader sees of it: the offer, and then for minutes the download.
    func test_theModelIsOfferedAndBrought_inTheCard() throws {
        for (screen, room, theme) in [(Screen.commentary, Room.folded, AppTheme.mutedLila), (.dictionary, .open, .trueDark)] {
            let what = "\(screen)-\(room.name)-\(theme.rawValue)"
            let explainer = try makeExplainer(ExplainStandIn(), hasModel: false, isSlow: true)
            let window = try host(screen, room, theme, explainer)
            defer { close(window) }
            XCTAssertTrue(try XCTUnwrap(element("Explicar", in: window), what).accessibilityActivate())
            spin(3) { self.element("Un modelo de IA", in: window) != nil }
            spin(0.4)
            try checkRoom(for: "Un modelo de IA", .footnote, window, what)
            try picture(window, "\(what)-3-offer")

            explainer.downloadModel()
            spin(3) { self.element("La descarga sigue", in: window) != nil }
            spin(0.4)
            try checkRoom(for: "La descarga sigue", .footnote, window, what)
            XCTAssertNotNil(element("Nadie discute con el agua", in: window), "\(what): the original is gone")
            try picture(window, "\(what)-4-download")

            XCTAssertTrue(try XCTUnwrap(element("Cancelar", in: window), what).accessibilityActivate())
            spin(3) { self.element("Descargar (", in: window) != nil }
            XCTAssertNotNil(element("Descargar (", in: window), "\(what): it cannot be asked for again")
            XCTAssertNil(explainer.downloadProblem, what)
        }
    }

    /// In big letters a long word is wider than the narrow column beside the list.
    func test_aWordWiderThanItsLine_breaksBetweenSyllables() throws {
        XCTAssertEqual("Significa principalmente «responsabilidad», ¡aquí!".withSyllables().replacingOccurrences(of: "\u{AD}", with: "-"),
                       "Significa prin-ci-pal-men-te «res-pon-sa-bi-li-dad», ¡aquí!")
        XCTAssertEqual("Nadie discute con el agua: כַּמַּמְלְכוֹתֵיהֶם".withSyllables(), "Nadie discute con el agua: כַּמַּמְלְכוֹתֵיהֶם")
        XCTAssertEqual("".withSyllables(), "")

        let size = "espada.bodyFontSize", saved = UserDefaults.standard.object(forKey: size)
        UserDefaults.standard.set(32.0, forKey: size)
        addTeardownBlock { UserDefaults.standard.set(saved, forKey: size) }
        let answer = """
            «El río crecía cada primavera» = principalmente en primavera, el río crecía extraordinariamente.
            «los pescadores —hombres pacientes— levantaban sus chozas más arriba» = tenían la responsabilidad de levantarlas.
            """
        for room in [Room.upright, .folded] {
            let explainer = try makeExplainer(ExplainStandIn { _, _ in answer })
            let window = try host(.lexicon, room, .mutedLila, explainer)
            defer { close(window) }
            spin(3) { self.element("Explicar", in: window) != nil }
            XCTAssertTrue(try XCTUnwrap(element("Explicar", in: window)).accessibilityActivate())
            // It is read as it was written.
            spin(3) { self.element("Principalmente en primavera, el río crecía extraordinariamente", in: window) != nil }
            spin(0.4)
            XCTAssertNotNil(element("Principalmente en primavera, el río crecía extraordinariamente", in: window), room.name)
            try picture(window, "syllables-\(room.name)")
        }
    }

    /// Every look of the card, at three text sizes: only for the pictures.
    func test_itsLooks() throws {
        guard pictures != nil else { throw XCTSkip("no folder for the pictures") }
        let question = ExplainQuestion(title: "", text: Self.note, asked: "x")
        let parts = (1...5).map { ExplainQuestion(title: $0 == 2 ? "Diccionario de palabras de la aldea y del río" : "Vine", text: Self.note, asked: "\($0)") }
        for (theme, type) in [(AppTheme.mutedLila, DynamicTypeSize.large), (.trueDark, .large), (.mutedLila, .accessibility3)] {
            let name = "card-\(theme.rawValue)-\(type)"
            // Without the model.
            try show(try makeExplainer(ExplainStandIn(), hasModel: false), .init(questions: [question]), theme, type, "\(name)-offer")
            let small = try makeExplainer(ExplainStandIn(), hasModel: false, freeSpace: 1)
            small.downloadModel()
            try show(small, .init(questions: [question]), theme, type, "\(name)-no-space")
            let slow = try makeExplainer(ExplainStandIn(), hasModel: false, isSlow: true)
            slow.downloadModel()
            try show(slow, .init(questions: [question]), theme, type, "\(name)-download")
            slow.cancelDownload()
            // Waiting, writing, whole.
            let maker = ExplainStandIn(allowed: 0) { _, _ in Self.answer }, explainer = try makeExplainer(maker)
            try show(explainer, .init(questions: [question]), theme, type, "\(name)-wait")
            allow(2, maker)
            try show(explainer, .init(questions: [question]), theme, type, "\(name)-writing")
            allow(9, maker)
            try show(explainer, .init(questions: parts, part: 1), theme, type, "\(name)-parts")
            // Rodrigo reads.
            let silenced = try makeExplainer(ExplainStandIn())
            silenced.voiceIsInTheWay = { true }
            try show(silenced, .init(questions: parts, part: 4), theme, type, "\(name)-voice")
            let broken = try makeExplainer(ExplainStandIn { _, _ in throw GemmaError.tooLittleMemory })
            try show(broken, .init(questions: [question]), theme, type, "\(name)-memory")
            // «Módulos».
            for explainer in [explainer, small] {
                try show(explainer, theme, type, "\(name)-modules-\(explainer.isReady)") { ExplanationsCard() }
            }
        }
    }

    // MARK: - Setting up

    /// Each line has the room its words take: a second row of them does not lie on the next line.
    private func checkLines(_ window: UIWindow, _ what: String) throws {
        let lines = try ["Cada año, en primavera", "Los pescadores, que tenían", "Hay quien cree", "La hija de Tomás"].map {
            try XCTUnwrap(element($0, in: window), "\(what): \($0)")
        }
        let font = ThemeManager().bodyFont
        for (n, line) in lines.enumerated() {
            let frame = frame(line, window), words = try XCTUnwrap(line.accessibilityLabel)
            // (Beside its point and its arrow, and with the 7 points above and below it.)
            let needed = UIHostingController(rootView: Text(words).font(font))
                .sizeThatFits(in: CGSize(width: frame.width - 20, height: .greatestFiniteMagnitude)).height + 14
            XCTAssertGreaterThan(frame.height, needed - 1, "\(what): \(words)")
            if n > 0 { XCTAssertLessThanOrEqual(self.frame(lines[n - 1], window).maxY, frame.minY + 0.5, "\(what): \(words)") }
        }
    }

    /// The whole of a text is on the screen, not only its first rows.
    private func checkRoom(for beginning: String, _ font: Font, _ window: UIWindow, _ what: String) throws {
        let element = try XCTUnwrap(element(beginning, in: window), "\(what): \(beginning)")
        let frame = frame(element, window), words = try XCTUnwrap(element.accessibilityLabel)
        let needed = UIHostingController(rootView: Text(words).font(font)).sizeThatFits(in: CGSize(width: frame.width + 1, height: .greatestFiniteMagnitude)).height
        XCTAssertGreaterThan(frame.height, needed - 1, "\(what): \(words)")
    }

    private func allow(_ lines: Int, _ maker: ExplainStandIn) {
        var isDone = false
        Task { await maker.allow(lines); isDone = true }
        spin(2) { isDone }
    }

    private enum Screen { case commentary, dictionary, lexicon }

    /// `isSlow`: a download that begins never gets further.
    private func makeExplainer(_ maker: ExplainStandIn, hasModel: Bool = true, freeSpace: Int64 = .max, isSlow: Bool = false) throws -> Explainer {
        let folder = folder.appending(path: UUID().uuidString)
        let files = VoiceFiles(
            folder: folder.appending(path: "modelo"), files: [.init(path: "m", bytes: GemmaModel.bytes, sha256: "")],
            source: URL(string: "https://example.invalid/")!,
            network: {
                if isSlow { try? await Task.sleep(for: .seconds(600)) }
                return .init(isOnline: false, costs: false)
            }) { .ephemeral }
        if hasModel {
            // (As long as the real one, without taking any space.)
            try FileManager.default.createDirectory(at: files.folder, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: files.folder.appending(path: "m").path, contents: nil)
            let file = try FileHandle(forWritingTo: files.folder.appending(path: "m"))
            try file.truncate(atOffset: UInt64(GemmaModel.bytes))
            try file.close()
        }
        return Explainer(folder: folder, maker: maker, files: files, defaults: defaults) { freeSpace }
    }

    private func host(_ screen: Screen, _ room: Room, _ theme: AppTheme, _ explainer: Explainer, text: String = note) throws -> UIWindow {
        let store = ModuleStore(), session = StudySession()
        session.store = store
        session.book = 40
        session.chapter = 23
        session.verse = 1
        let window: UIWindow
        switch screen {
        case .commentary:
            window = try host(CommentaryView(), room, theme, explainer, session, store)
            spin(0.4)
            session.commentaryError = nil
            session.commentaryEntries = [StudyEntry(scope: "verse", label: "v.1", plain: text, html: "")]
        case .dictionary:
            window = try host(DictionaryView(), room, theme, explainer, session, store)
            spin(0.4)
            session.dictionaryResults = [DictEntry(topic: "ALDEA", plain: text, html: "")]
        case .lexicon:
            session.selectedWord = "aldea"
            session.strongCode = "G2968"
            window = try host(LexiconView(), room, theme, explainer, session, store)
            session.lexiconEntry = DictEntry(topic: "G2968", plain: text, html: "")
        }
        spin(3) { self.element(String(text.prefix(12)), in: window) != nil }
        return window
    }

    private func host(
        _ view: some View, _ room: Room, _ theme: AppTheme, _ explainer: Explainer, _ session: StudySession, _ store: ModuleStore,
        type: DynamicTypeSize = .large
    ) throws -> UIWindow {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { throw XCTSkip("no window scene") }
        let saved = UserDefaults.standard.string(forKey: "espada.theme"), themes = ThemeManager()
        themes.theme = theme
        addTeardownBlock { UserDefaults.standard.set(saved, forKey: "espada.theme") }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: room.size)
        window.rootViewController = UIHostingController(rootView: view
            .environment(\.horizontalSizeClass, room.sizeClass)
            .environment(\.espadaWideWindow, room.sizeClass == .regular)
            .environment(\.espadaSidewaysWindow, room.sideways)
            .environment(store).environment(session).environment(themes).environment(ChromeScrollController()).environment(explainer)
            .dynamicTypeSize(type)
            .preferredColorScheme(theme.preferredColorScheme)
            .tint(theme.accentInk))
        window.isHidden = false
        window.layoutIfNeeded()
        spin(0.2)
        return window
    }

    private func show(_ explainer: Explainer, _ card: Explainer.Card, _ theme: AppTheme, _ type: DynamicTypeSize, _ name: String) throws {
        try show(explainer, theme, type, name) { ExplanationCard(explainer: explainer, id: "a", card: card) }
    }

    private func show(_ explainer: Explainer, _ theme: AppTheme, _ type: DynamicTypeSize, _ name: String, @ViewBuilder _ content: () -> some View) throws {
        let content = content()
        let page = NavigationStack {
            ScrollView { content.padding(12) }.background(theme.background)
        }
        let window = try host(page, Room(name: "card", size: CGSize(width: 430 + 84, height: type.isAccessibilitySize ? 1_100 : 520), sizeClass: .compact, sideways: false),
                              theme, explainer, StudySession(), ModuleStore(), type: type)
        defer { close(window) }
        spin(0.7)
        try picture(window, name)
    }

    private func close(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }

    private func spin(_ seconds: TimeInterval, until done: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    private func element(_ beginning: String, in window: UIWindow) -> NSObject? {
        StudyTabsLayoutTests.accessibilityNodes(in: window).first { $0.accessibilityLabel?.contains(beginning) == true }
    }
    private func frame(_ element: NSObject, _ window: UIWindow) -> CGRect {
        element.accessibilityFrame.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY)
    }

    // MARK: - Pictures

    private struct Pixels {
        let bytes: [UInt8]
        /// How many of the accent's own tints there are that weren't in the other picture's colours.
        func count(of theme: AppTheme, notIn other: Pixels) -> Int {
            func colours(_ bytes: [UInt8]) -> [UInt32: Int] {
                stride(from: 0, to: bytes.count, by: 4).reduce(into: [:]) { all, i in
                    all[UInt32(bytes[i]) << 16 | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]), default: 0] += 1
                }
            }
            let old = colours(other.bytes)
            return colours(bytes).filter { old[$0.key, default: 0] < $0.value / 4 }.map(\.value).max() ?? 0
        }
    }

    private func pixels(_ window: UIWindow) throws -> Pixels {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let picture = try XCTUnwrap(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: picture.width * picture.height * 4)
        bytes.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        }
        return Pixels(bytes: bytes)
    }

    private var pictures: URL? {
        ProcessInfo.processInfo.environment["ESPADA_BOOK_SNAPSHOT_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private func picture(_ window: UIWindow, _ name: String) throws {
        guard let pictures else { return }
        spin(0.4)
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        try XCTUnwrap(image.pngData()).write(to: pictures.appending(path: "explicar-\(name).png"))
    }
}
