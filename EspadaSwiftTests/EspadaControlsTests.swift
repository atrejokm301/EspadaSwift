import SwiftUI
import XCTest
@testable import Espada

/// The small shared parts of the controls: where they take taps, when two columns stand one
/// under the other, how a Bible's name is set in its circle, how a note is headed.
final class EspadaControlsTests: XCTestCase {

    // MARK: Taps

    func test_hitArea_ofALowPill_isFortyFourPointsTall() {
        let pill = CGRect(x: 10, y: 20, width: 80, height: 26)
        let taps = ComfortableHitArea(sides: 4).path(in: pill).boundingRect
        XCTAssertEqual(taps, CGRect(x: 6, y: 11, width: 88, height: 44))
    }

    func test_hitArea_ofALoneIcon_isASquareOfFortyFour() {
        let icon = CGRect(x: 100, y: 100, width: 20, height: 18)
        XCTAssertEqual(ComfortableHitArea(square: true).path(in: icon).boundingRect, CGRect(x: 88, y: 87, width: 44, height: 44))
    }

    func test_hitArea_neverCutsIntoABigControl() {
        let big = CGRect(x: 0, y: 0, width: 200, height: 60)
        XCTAssertEqual(ComfortableHitArea(square: true).path(in: big).boundingRect, big)
    }

    // MARK: Two columns, or one

    func test_columns_standSideBySide_whileEveryWordFits() {
        XCTAssertEqual(ColumnsOrStack(spacing: 12).columnWidth(for: 412, ideals: [180, 150]), 200)
    }

    func test_columns_stack_asSoonAsAWordWouldBreak() {
        // «condenación» broke over two lines in half of the folded phone's card.
        XCTAssertNil(ColumnsOrStack(spacing: 12).columnWidth(for: 412, ideals: [180, 201]))
    }

    func test_columns_withoutRoomOrContent_stack() {
        XCTAssertNil(ColumnsOrStack().columnWidth(for: 400, ideals: []))
        XCTAssertNil(ColumnsOrStack().columnWidth(for: .infinity, ideals: [10]))
        XCTAssertNil(ColumnsOrStack().columnWidth(for: 0, ideals: [10, 10]))
    }

    /// Two columns of given sizes, in a room of a given width.
    @MainActor private func height(ofColumns sizes: [CGSize], in width: CGFloat) -> CGFloat {
        let columns = ColumnsOrStack(spacing: 12, stackedSpacing: 10) {
            ForEach(sizes.indices, id: \.self) { Color.red.frame(width: sizes[$0].width, height: sizes[$0].height) }
        }
        return UIHostingController(rootView: columns.frame(width: width)).sizeThatFits(in: CGSize(width: width, height: 4000)).height
    }

    @MainActor func test_columns_takeTheHeightOfWhatTheyDraw() {
        let sizes = [CGSize(width: 180, height: 40), CGSize(width: 150, height: 70)]
        XCTAssertEqual(height(ofColumns: sizes, in: 412), 70, "side by side: the taller one")
        XCTAssertEqual(height(ofColumns: sizes, in: 300), 120, "one under the other: both, and the gap")
    }

    /// A phrase wraps at its spaces: it asks for its longest word, and not to stand on one line.
    @MainActor func test_columns_ofAPhrase_standSideBySide_whileItsLongestWordFits() throws {
        XCTAssertNil(ColumnsOrStack.ideal(ofPhrase: "apagado", size: 28), "one word stays on its line")
        let word = try XCTUnwrap(ColumnsOrStack.ideal(ofPhrase: "no apagado", size: 28))
        XCTAssertEqual(ColumnsOrStack.ideal(ofPhrase: "que no puede ser apagado", size: 28), word)
        func headline(_ text: String) -> some View {
            Text(text).font(.system(size: 28, weight: .bold, design: .serif))
        }
        let drawn = size(headline("apagado"), at: .large).width
        XCTAssertGreaterThanOrEqual(word, drawn, "a word that is drawn wider than its column would break")
        XCTAssertLessThan(word, drawn + 4)
        let phrase = headline("que no puede ser apagado").frame(idealWidth: word, maxWidth: .infinity, alignment: .leading)
        let card = ColumnsOrStack(spacing: 12) { Color.red.frame(width: 100, height: 40); phrase }
        func height(in width: CGFloat) -> CGFloat {
            UIHostingController(rootView: card.frame(width: width)).sizeThatFits(in: CGSize(width: width, height: 4000)).height
        }
        let lines = size(headline("que no puede ser apagado").frame(width: 160), at: .large).height
        XCTAssertEqual(height(in: 332), max(40, lines), accuracy: 1, "side by side: 160 each, over several lines")
    }

    /// The Strong number and its verses, on the closed phone at the larger text sizes: «G / 44 / 4».
    @MainActor func test_twoEnds_shareALine_orStandOneUnderTheOther() {
        func row(_ size: CGFloat) -> some View {
            EndsOrStack(spacing: 14, stackedSpacing: 8) {
                Text("G1537").font(.system(size: size + 4, weight: .semibold))
                Text("760 versículos").font(.system(size: size - 5)).lineLimit(1).fixedSize()
            }
        }
        func height(_ size: CGFloat) -> CGFloat {
            UIHostingController(rootView: row(size).frame(width: 296)).sizeThatFits(in: CGSize(width: 296, height: 4000)).height
        }
        func alone(_ text: String, _ size: CGFloat) -> CGFloat { self.size(Text(text).font(.system(size: size)), at: .large).height }
        XCTAssertEqual(height(20), alone("G1537", 24), accuracy: 2, "one line")
        XCTAssertEqual(height(40), alone("G1537", 44) + 8 + alone("760 versículos", 35), accuracy: 2, "two, and the number whole on its own")
    }

    // MARK: Large text

    /// The room a view asks for at a text size.
    @MainActor private func size(_ view: some View, at type: DynamicTypeSize) -> CGSize {
        UIHostingController(rootView: view.dynamicTypeSize(type)).sizeThatFits(in: CGSize(width: 2000, height: 2000))
    }

    @MainActor func test_toolInAFixedCircle_neverOutgrowsIt() {
        // At the largest text sizes the rail's icons burst out of their circles, one over another.
        for icon in ["clock.arrow.circlepath", "arrow.left.arrow.right", "paintpalette.fill", "book.pages", "text.magnifyingglass"] {
            let tool = size(Image(systemName: icon).font(.body.weight(.semibold)).fitsFixedCircle(), at: .accessibility5)
            XCTAssertLessThan(max(tool.width, tool.height), 38, icon)
        }
        let small = size(Image(systemName: "book.pages").font(.body).fitsFixedCircle(), at: .large)
        let larger = size(Image(systemName: "book.pages").font(.body).fitsFixedCircle(), at: .xxLarge)
        XCTAssertGreaterThan(larger.height, small.height, "and up to there it grows with the reader's text")
    }

    func test_pickersCircles_areNeverSmallerThanAFinger_norWiderThanTheirRow() {
        for base in [CGFloat(46), 54, 58] {
            for scale in [CGFloat(0.5), 0.8, 0.93, 1, 1.4, 3] {
                let circle = PassagePickerView.circle(base, scale: scale)
                XCTAssertGreaterThanOrEqual(circle, 44, "\(base) × \(scale)")
                XCTAssertLessThanOrEqual(circle, PassagePickerView.widestCircle, "\(base) × \(scale)")
            }
            XCTAssertEqual(PassagePickerView.circle(base, scale: 1), base)
        }
    }

    @MainActor func test_longSolidButton_takesASecondLine_beforeItIsCutShort() {
        // «Abrir comentario» lost its end at the largest text sizes.
        let button = Button("Abrir comentario") {}.buttonStyle(.espadaSolid).environment(ThemeManager())
        func height(_ width: CGFloat, _ type: DynamicTypeSize) -> CGFloat {
            UIHostingController(rootView: button.dynamicTypeSize(type)).sizeThatFits(in: CGSize(width: width, height: 2000)).height
        }
        XCTAssertGreaterThan(height(330, .accessibility5), height(2000, .accessibility5) * 1.3)
        XCTAssertEqual(height(330, .large), height(2000, .large), "one line as long as it fits")
    }

    @MainActor func test_everyBook_fitsItsCircle_atTheLargestText() {
        // «1Co» and «2Co» were both «1…», «2…»; a label may shrink to 0.6 of its size.
        let room = PassagePickerView.widestCircle - 12
        for book in BibleBooks.all {
            let label = size(Text(book.abbreviation).font(.subheadline.weight(.bold)), at: PassagePickerView.largestType)
            XCTAssertLessThanOrEqual(label.width * 0.6, room, book.abbreviation)
        }
        XCTAssertLessThanOrEqual(size(Text("150").font(.body.weight(.semibold)), at: PassagePickerView.largestType).width * 0.6, room)
    }

    // MARK: Without glass

    @MainActor func test_circleOverThePage_withIncreaseContrast_letsNothingThrough() throws {
        // Glass is off there. The dark themes' fill was a white film, and the verses under the
        // floating bar ran through its icons.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let themes = ThemeManager()
        let saved = themes.theme
        defer { themes.theme = saved }
        for theme in [AppTheme.trueDark, .pastelRose] {
            themes.theme = theme
            // The same circle over black and over white.
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
            window.traitOverrides.accessibilityContrast = .high
            window.rootViewController = UIHostingController(rootView: HStack(spacing: 0) {
                ForEach([Color.black, .white], id: \.self) { under in
                    ZStack {
                        under
                        Color.clear.frame(width: 60, height: 60).espadaGlassChip(shape: Circle(), liquid: true)
                    }
                    .frame(width: 100, height: 100)
                }
            }
            .ignoresSafeArea()
            .environment(themes))
            window.isHidden = false
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let picture = try XCTUnwrap(image.cgImage)
            var pixels = [UInt8](repeating: 0, count: 200 * 100)
            let context = try XCTUnwrap(CGContext(data: &pixels, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 200,
                                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(picture, in: CGRect(x: 0, y: 0, width: 200, height: 100))
            func grey(_ x: Int) -> Int { Int(pixels[50 * 200 + x]) }
            XCTAssertLessThan(grey(5), 20, "\(theme.label): black on the left")
            XCTAssertGreaterThan(grey(195), 235, "\(theme.label): white on the right")
            XCTAssertEqual(grey(50), grey(150), accuracy: 2, "\(theme.label): the circle is the same over both")
        }
    }

    @MainActor func test_cristalRail_withIncreaseContrast_letsNothingThrough() throws {
        // Every other glass of the app turned solid; the book's tools stayed see-through.
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let defaults = UserDefaults.standard
        let saved = defaults.string(forKey: BookLook.storageKey)
        defer { if let saved { defaults.set(saved, forKey: BookLook.storageKey) } else { defaults.removeObject(forKey: BookLook.storageKey) } }
        defaults.set(BookLook.cristal.rawValue, forKey: BookLook.storageKey)
        /// The middle of the rail from top to bottom, over a colour.
        func middle(over under: Color, contrast: UIAccessibilityContrast) throws -> [UInt8] {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 200, height: 760)
            window.traitOverrides.accessibilityContrast = contrast
            window.rootViewController = UIHostingController(rootView: ZStack(alignment: .leading) {
                under
                BookToolRail(studyMode: .constant(true), showCrossReferences: .constant(false), book: BookReaderState())
            }
            .ignoresSafeArea()
            .environment(StudySession())
            .environment(ModuleStore())
            .environment(ChromeScrollController())
            .environment(ThemeManager()))
            window.isHidden = false
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let picture = try XCTUnwrap(image.cgImage)
            var pixels = [UInt8](repeating: 0, count: 200 * 760)
            let context = try XCTUnwrap(CGContext(data: &pixels, width: 200, height: 760, bitsPerComponent: 8, bytesPerRow: 200,
                                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(picture, in: CGRect(x: 0, y: 0, width: 200, height: 760))
            let x = Int(BookToolRail.width) - 8 - Int(BookToolRail.columnWidth / 2)
            return (0..<760).map { pixels[$0 * 200 + x] }
        }
        let black = try middle(over: .black, contrast: .high), white = try middle(over: .white, contrast: .high)
        let same = zip(black, white).filter { abs(Int($0) - Int($1)) <= 2 }.count
        // The rail is 582 pt of the 760; over and under it the two colours differ.
        XCTAssertGreaterThan(same, 540, "the rail is the same over black and over white")
        XCTAssertLessThan(same, 660)
    }

    func test_panelsAreSolid_onlyForAReaderWhoAsks() {
        for theme in AppTheme.allCases {
            XCTAssertEqual(theme.panelsAreSolid(reduceTransparency: false, contrast: .standard), theme == .highContrast, theme.rawValue)
            XCTAssertTrue(theme.panelsAreSolid(reduceTransparency: true, contrast: .standard), theme.rawValue)
            XCTAssertTrue(theme.panelsAreSolid(reduceTransparency: false, contrast: .increased), theme.rawValue)
        }
    }

    // MARK: A Bible's name in its circle

    func test_circle_shortName_staysOnOneLine() {
        for name in ["RV60a", "NVI", "LBLA", "RVA"] {
            XCTAssertEqual(ModulePickerMenu.circleLines(name), [name])
        }
    }

    func test_circle_longName_breaksWhereItReadsWell() {
        XCTAssertEqual(ModulePickerMenu.circleLines("RVR1960+"), ["RVR", "1960+"])
        XCTAssertEqual(ModulePickerMenu.circleLines("Recobro 2012"), ["Recobro", "2012"])
        XCTAssertEqual(ModulePickerMenu.circleLines("NC-STRONG"), ["NC", "STRONG"])
    }

    func test_circle_longNameWithNowhereToBreak_staysWhole() {
        XCTAssertEqual(ModulePickerMenu.circleLines("Septuaginta"), ["Septuaginta"])
        XCTAssertEqual(ModulePickerMenu.circleLines("  RV60a "), ["RV60a"])
        XCTAssertEqual(ModulePickerMenu.circleLines(""), [""])
    }

    // MARK: A note's heading

    func test_noteHeading_isInWords() {
        func heading(_ scope: String, _ label: String) -> String {
            CommentaryView.heading(for: StudyEntry(scope: scope, label: label, plain: "Texto de prueba.", html: ""))
        }
        XCTAssertEqual(heading("verse", "v.1"), "Versículo 1")
        XCTAssertEqual(heading("verse", "v.1–4"), "Versículos 1–4")
        XCTAssertEqual(heading("chapter", "Cap. 8"), "Capítulo 8")
        XCTAssertEqual(heading("book", "Libro"), "Libro")
    }
}
