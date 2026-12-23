import SwiftUI
import UIKit
import XCTest
@testable import Espada

/// Where the words of a verse open for study lie over its text (`StudyWordBox`), read off the
/// text the reader really draws. Placeholder words.
@MainActor
final class StudyWordBoxTests: XCTestCase {
    private final class Drawn {
        var lines: [CGRect] = []
        var numberEnd: CGFloat = 0
        var boxes: [StudyWordBox] = []
        var pills: [WordPill] = []
        /// The words of the verse as they are counted to mark them.
        var words: [StudyWordBox] = []
        var size: CGSize = .zero
        /// Where the text stands in the window, and the window's picture.
        var origin: CGPoint = .zero
        var ink: Ink?
    }

    /// The window as it was drawn, to ask where letters are: what is nearer the text's own
    /// colour than the paper's (a pill behind a number is not).
    private struct Ink {
        private static let scale: CGFloat = 3
        private let wide: Int
        private let grey: [UInt8]
        private let paper: Double
        private let text: Double

        @MainActor init?(_ window: UIWindow, theme: AppTheme) {
            let format = UIGraphicsImageRendererFormat()
            format.scale = Self.scale
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            guard let picture = image.cgImage else { return nil }
            wide = picture.width
            var pixels = [UInt8](repeating: 0, count: picture.width * picture.height)
            guard let context = CGContext(
                data: &pixels, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return nil }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
            grey = pixels
            paper = Double(pixels[0])
            var white: CGFloat = 0
            UIColor(theme.primaryText).getWhite(&white, alpha: nil)
            text = Double(white) * 255
        }

        func touches(_ rect: CGRect) -> Bool {
            let across = Int((rect.minX * Self.scale).rounded(.up))..<Int((rect.maxX * Self.scale).rounded(.down))
            let down = Int((rect.minY * Self.scale).rounded(.up))..<Int((rect.maxY * Self.scale).rounded(.down))
            return down.contains { y in
                across.contains { x in abs(Double(grey[y * wide + x]) - paper) > abs(text - paper) / 2 }
            }
        }
    }

    private static let tagged = "Palabra <num>G3568</num>, pues <num>G686</num> ¿quién <num>G5101</num> dio<sup>a</sup> <num>G1325</num> la luz <num>G5457</num> del camino <num>G3598</num>? Nadie, amigos; nadie."

    /// Draws a verse as `VerseRowView` does, and reads its lines and its words' places.
    private func draw(
        _ raw: String, number: Int = 7, size: Double = 24, width: CGFloat = 320, codes: Bool = true, open: Bool, onFill: Bool = false,
        marks: [WordHighlights.Wording] = [], theme: AppTheme? = nil, look: ((UIImage) -> Void)? = nil
    ) throws -> Drawn {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let tokens = VerseTokenizer.tokenize(rawScripture: raw, verse: number)
        let words = StudyWords(
            verse: number, tokens: tokens,
            text: VerseWordMap.text(of: RedLetterText.runs(raw: raw, plainFallback: "", rtfCell: false, codes: codes)),
            lead: "\(number)".utf16.count + 1
        )
        let drawn = Drawn()
        let themes = ThemeManager()
        let was = themes.theme
        defer { if theme != nil { themes.theme = was } }
        if let theme { themes.theme = theme }
        let runs = RedLetterText.runs(raw: raw, plainFallback: "", rtfCell: false, codes: codes)
        let root = RedLetterText(raw: raw, fontSize: size, allowsSelection: false, verseNumber: number, showsCodes: codes, studyTokens: open ? tokens : nil, marks: marks, onFill: onFill)
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                GeometryReader { proxy in
                    Color.clear.onAppear {
                        guard let layout = layouts.first?.layout else { return }
                        drawn.size = proxy.size
                        drawn.origin = proxy.frame(in: .global).origin
                        drawn.lines = layout.map(\.typographicBounds.rect)
                        drawn.numberEnd = layout.first?.first?.last?.typographicBounds.rect.maxX ?? 0
                        drawn.boxes = StudyWordBox.boxes(of: words, in: layouts, proxy: proxy)
                        let reading = ESwordText.readingRuns(from: raw)
                        drawn.pills = MarkedWords(marks, in: runs, reading: reading, lead: words.lead)?.pills(in: layouts, proxy: proxy) ?? []
                        drawn.words = VerseWords(runs, reading: reading).boxes(in: layouts, proxy: proxy, lead: words.lead)
                    }
                }
            }
            .frame(width: width)
            .environment(StudySession())
            .environment(themes)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 460, height: 800)
        let host = UIHostingController(rootView: root)
        host.view.backgroundColor = themes.theme.uiBackground
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let end = Date().addingTimeInterval(4)
        while Date() < end, drawn.lines.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertFalse(drawn.lines.isEmpty, "the text was laid out")
        drawn.ink = Ink(window, theme: themes.theme)
        look?(UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) })
        return drawn
    }

    // MARK: Marked words

    /// The words of `raw` in these colours, by their count.
    private func marks(_ raw: String, _ colors: [Int: HighlightColor]) -> [WordHighlights.Wording] {
        let page = VerseWords(ESwordText.readingRuns(from: raw)).list
        return colors.reduce(into: []) { $0 = WordHighlights.marking([$1.key], $1.value, on: page, in: $0) }
    }

    func test_marks_moveNoLine_andLieUnderTheirOwnWords() throws {
        // Palabra, pues ¿quién dio(a) la luz del camino? Nadie, amigos; nadie.
        let colors: [Int: HighlightColor] = [1: .yellow, 4: .green, 5: .green, 6: .green, 7: .green, 9: .pink, 10: .blue]
        let marked = marks(Self.tagged, colors)
        for (codes, open) in [(false, false), (true, false), (true, true)] {
            let what = "numbers \(codes), open \(open)"
            let plain = try draw(Self.tagged, codes: codes, open: open)
            let drawn = try draw(Self.tagged, codes: codes, open: open, marks: marked)
            XCTAssertEqual(drawn.lines, plain.lines, what)
            XCTAssertEqual(drawn.size, plain.size, what)
            XCTAssertEqual(Set(drawn.pills.compactMap(\.color)), [.yellow, .green, .pink, .blue], what)
            let words = drawn.boxes.filter { $0.token.kind == .word }
            for box in words {
                let middle = CGPoint(x: box.rect.midX, y: box.rect.midY)
                let over = drawn.pills.filter { $0.rect.contains(middle) }.compactMap(\.color)
                let index = try XCTUnwrap(words.map(\.id).firstIndex(of: box.id))
                XCTAssertEqual(over, colors[index].map { [$0] } ?? [], "\(what): «\(box.token.text)»")
                for pill in drawn.pills where !pill.rect.contains(middle) {
                    XCTAssertFalse(pill.rect.insetBy(dx: 1, dy: 2).intersects(box.rect.insetBy(dx: 1, dy: 6)), "\(what): the letters of «\(box.token.text)» are clear of it")
                }
            }
            // Words of one colour are one stroke, their spaces and stops in it, on every line they take.
            let green = drawn.pills.filter { $0.color == .green }
            XCTAssertEqual(green.count, Set(green.map(\.line)).count, "\(what): one to a line")
            for (a, b) in zip(drawn.pills, drawn.pills.dropFirst()) where a.line == b.line {
                XCTAssertLessThan(a.rect.maxX, b.rect.minX, "\(what): two colours do not lie over one another")
            }
        }
    }

    func test_aMarkedWordThatANumberCutsInTwo_isWholeUnderItsColour() throws {
        let raw = "Llegó a Monte <num>H1008</num>-claro, la luz."
        for (codes, open) in [(false, false), (true, false), (true, true)] {
            let what = "numbers \(codes), open \(open)"
            let drawn = try draw(raw, codes: codes, open: open, marks: marks(raw, [2: .yellow]))
            XCTAssertEqual(drawn.words.filter { $0.place.token == 2 }.count, codes ? 2 : 1, what)
            for box in drawn.words {
                let middle = CGPoint(x: box.rect.midX, y: box.rect.midY)
                XCTAssertEqual(drawn.pills.contains { $0.rect.contains(middle) }, box.place.token == 2, "\(what): \(box.token.text)")
            }
        }
    }

    /// (How they show on a verse with a colour of its own: `AppThemeTests`.)
    func test_marks_showInEveryTheme() throws {
        let raw = "Palabra <num>G3056</num> clara junto al monte."
        for theme in AppTheme.allCases {
            for color in HighlightColor.allCases {
                // The verse as it is read, and in one colour as it is studied too.
                for open in color == .yellow ? [false, true] : [false] {
                    var picture: UIImage?
                    let drawn = try draw(raw, size: 24, width: 420, codes: open, open: open, marks: marks(raw, [1: color]), theme: theme) { picture = $0 }
                    let pill = try XCTUnwrap(drawn.pills.first).rect.offsetBy(dx: drawn.origin.x, dy: drawn.origin.y)
                    let image = try XCTUnwrap(picture)
                    let paper = try pixel(image, CGPoint(x: 4, y: 4)), edge = try pixel(image, CGPoint(x: pill.midX, y: pill.minY + 0.5))
                    let inside = try pixel(image, CGPoint(x: pill.minX + 3, y: pill.midY))
                    func apart(_ a: [Int], _ b: [Int]) -> Int { zip(a, b).map { abs($0 - $1) }.reduce(0, +) }
                    let what = "\(theme.label), \(color.label), \(open ? "studied" : "read")"
                    XCTAssertGreaterThan(apart(edge, paper), 60, "\(what): its edge shows on the page")
                    XCTAssertGreaterThan(apart(inside, edge), 24, "\(what): and round its own colour")
                    XCTAssertGreaterThan(apart(inside, paper), 24, "\(what): which is not the page's")
                }
            }
        }
    }

    private func pixel(_ image: UIImage, _ point: CGPoint) throws -> [Int] {
        let picture = try XCTUnwrap(image.cgImage)
        var rgba = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(
            data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let x = (point.x * image.scale).rounded(.down), y = (point.y * image.scale).rounded(.down)
        context.draw(picture, in: CGRect(x: -x, y: y - CGFloat(picture.height) + 1, width: CGFloat(picture.width), height: CGFloat(picture.height)))
        return rgba.prefix(3).map(Int.init)
    }

    // MARK: Reading direction

    private final class Found { var starts: [CGFloat] = [] }

    /// Where the pieces of a text's first line begin, in the order they were written.
    private func firstLine(_ text: some View) throws -> [CGFloat] {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let found = Found()
        let root = text
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                Color.clear.onAppear {
                    let pieces = (layouts.first?.layout.first).map(Array.init) ?? []
                    found.starts = pieces.compactMap { piece in piece.characterIndices.min().map { ($0, piece.typographicBounds.rect.minX) } }
                        .sorted { $0.0 < $1.0 }.map(\.1)
                }
            }
            .frame(width: 420)
            .environment(StudySession())
            .environment(ModuleStore())
            .environment(ThemeManager())
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 520, height: 400)
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let end = Date().addingTimeInterval(4)
        while Date() < end, found.starts.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertGreaterThan(found.starts.count, 1, "the text was laid out, in several pieces")
        return found.starts
    }

    private static let hebrewWord = "<heb>\u{5D0}\u{5D1}\u{5D2}</heb>"

    func test_spanishOpenedByAHebrewWord_readsFromTheLeft() throws {
        // The system goes by a paragraph's first letter: the interlinear's Old Testament stood
        // from the right, each verse's number at the end of its line and its full stop first.
        let raw = "\(Self.hebrewWord)1 <num>H7225</num>:NCcSFC <blu>Palabra</blu> \(Self.hebrewWord)2 <num>H1254</num>:VqAsSM3 <blu>clara.</blu>"
        for open in [false, true] {
            let tokens = open ? VerseTokenizer.tokenize(rawScripture: raw, verse: 7) : nil
            let line = try firstLine(RedLetterText(raw: raw, fontSize: 24, allowsSelection: false, verseNumber: 7, showsCodes: true, studyTokens: tokens))
            XCTAssertGreaterThan(line.count, 4, "number, Hebrew, codes, words")
            XCTAssertEqual(line, line.sorted(), "\(open ? "open" : "closed"): each piece stands after the one before it")
        }
    }

    func test_definitionOpenedByAHebrewWord_readsFromTheLeft() throws {
        let line = try firstLine(LinkableStudyText(plain: "\u{5D0}\u{5D1}\u{5D2} palabra clara, de \u{5D3}\u{5D4}") { _ in })
        XCTAssertGreaterThan(line.count, 2)
        XCTAssertEqual(line, line.sorted(), "each piece stands after the one before it")
    }

    func test_hebrewBiblesVerse_stillReadsFromTheRight() throws {
        let line = try firstLine(RedLetterText(raw: "\(Self.hebrewWord) \(Self.hebrewWord)<num>H7225</num>", fontSize: 24, allowsSelection: false, verseNumber: 7, showsCodes: true))
        let number = try XCTUnwrap(line.first), rest = line.dropFirst()
        XCTAssertTrue(rest.allSatisfy { $0 < number }, "its number stands at the right: \(line)")
    }

    func test_isHebrewAlone() {
        XCTAssertTrue(ScriptText.isHebrewAlone(["\u{5D0}\u{5D1}", " \u{5D2} ", "7"]))
        XCTAssertTrue(ScriptText.isHebrewAlone(["\u{5D0}\u{5D1} H7225 a"]), "a number and a note's letter are no words")
        XCTAssertFalse(ScriptText.isHebrewAlone(["\u{5D0}\u{5D1}", " de "]))
        XCTAssertFalse(ScriptText.isHebrewAlone(["palabra"]))
        XCTAssertFalse(ScriptText.isHebrewAlone([]), "nothing at all")
    }

    // MARK: Lines and places

    func test_openVerse_keepsItsLines() throws {
        // Set again word by word, an open verse grew and pushed the page under the finger.
        for size in [16.0, 24, 40] {
            let closed = try draw(Self.tagged, size: size, open: false)
            for onFill in [false, true] {
                let open = try draw(Self.tagged, size: size, open: true, onFill: onFill)
                XCTAssertEqual(open.lines, closed.lines, "size \(size)")
                XCTAssertEqual(open.size, closed.size, "size \(size)")
            }
        }
    }

    func test_everyWordAndNumber_hasItsPlace_inReadingOrder() throws {
        let drawn = try draw(Self.tagged, open: true)
        XCTAssertEqual(drawn.boxes.filter { $0.token.kind == .word }.map(\.token.text), ["Palabra", "pues", "quién", "dio", "la", "luz", "del", "camino", "Nadie", "amigos", "nadie"])
        XCTAssertEqual(drawn.boxes.filter { $0.token.kind == .strong }.map(\.token.text), ["G3568", "G686", "G5101", "G1325", "G5457", "G3598"])
        for box in drawn.boxes {
            XCTAssertTrue(drawn.lines.contains { $0.insetBy(dx: -1, dy: -1).contains(CGPoint(x: box.rect.midX, y: box.rect.midY)) }, "«\(box.token.text)» lies on a line")
            XCTAssertGreaterThan(box.rect.width, 5)
            XCTAssertTrue(box.area.insetBy(dx: -0.5, dy: -0.5).contains(box.rect.insetBy(dx: 0, dy: 1)), "a finger may touch all of «\(box.token.text)»")
        }
        for (a, b) in zip(drawn.boxes, drawn.boxes.dropFirst()) where abs(a.area.midY - b.area.midY) < 1 {
            XCTAssertLessThanOrEqual(a.area.maxX, b.area.minX + 0.5, "«\(a.token.text)» ends before «\(b.token.text)»")
            if b.rect.minX - a.rect.maxX < 24 {
                XCTAssertEqual(a.area.maxX, b.area.minX, accuracy: 0.5, "with no dead gap between them")
            }
        }
    }

    func test_everyWordsPlace_isWhereItsLettersAre() throws {
        // Two letters off, each word still had a place of its own, and a tap in the middle of it
        // still opened it: only the letters on the page tell.
        let raw = "Palabra <num>G3568</num> clara y <num>G686</num> alba<sup>a</sup> de la <num>G5457</num> luz del monte que no se ve"
        let words = ["Palabra", "clara", "y", "alba", "de", "la", "luz", "del", "monte", "que", "no", "se", "ve"]
        for (codes, size, width) in [(true, 24.0, 320.0), (false, 24, 250), (false, 40, 340)] {
            let drawn = try draw(raw, size: size, width: width, codes: codes, open: true)
            XCTAssertGreaterThanOrEqual(drawn.origin.x, 0, "the text is whole in the window")
            let ink = try XCTUnwrap(drawn.ink)
            let boxes = drawn.boxes.filter { $0.token.kind == .word }
            XCTAssertEqual(boxes.map(\.token.text), words)
            for box in boxes {
                let what = "«\(box.token.text)», numbers \(codes), size \(size)"
                let place = box.rect.offsetBy(dx: drawn.origin.x, dy: drawn.origin.y)
                func inked(from left: CGFloat, _ width: CGFloat) -> Bool {
                    ink.touches(CGRect(x: left, y: place.minY, width: width, height: place.height))
                }
                XCTAssertTrue(inked(from: place.minX, size / 4), "\(what): begins with its first letter")
                XCTAssertTrue(inked(from: place.maxX - size / 4, size / 4), "\(what): ends with its last")
                XCTAssertFalse(inked(from: place.minX - size / 10, size / 10 - 0.4), "\(what): no letter just before it")
                if box.token.text != "alba" {
                    XCTAssertFalse(inked(from: place.maxX + 0.4, size / 10 - 0.4), "\(what): nor just after")
                }
            }
        }
    }

    func test_ringsAndNumbers_neverLieOverOneAnother() throws {
        // The pill of a number covered the end of the ring of the word before it, and two
        // numbers in a row ran into one.
        let raw = "Palabra <num>G3588</num> <num>G3568</num> clara <num>G686</num>, pues <num>G5101</num>. — Luz <num>G5457</num> y <num>G2532</num> paz"
        for size in [16.0, 18, 24, 32] {
            let drawn = try draw(raw, size: size, width: 420, open: true)
            XCTAssertEqual(drawn.boxes.count, 12)
            var beside = 0
            for (a, b) in zip(drawn.boxes, drawn.boxes.dropFirst()) where abs(a.rect.midY - b.rect.midY) < 6 {
                let what = "«\(a.token.text)» «\(b.token.text)», size \(size)"
                if a.token.kind == .strong || b.token.kind == .strong {
                    XCTAssertGreaterThanOrEqual(b.ring.minX - a.ring.maxX, 0.9, "\(what): paper between them")
                    beside += 1
                } else {
                    XCTAssertGreaterThanOrEqual(b.rect.minX - a.ring.maxX, 0.9, "\(what): clear of its letters")
                    XCTAssertGreaterThanOrEqual(b.ring.minX - a.rect.maxX, 0.9, what)
                }
                // (Before a stop, the room is part of the number's last digit.)
                if !["G686", "G5101"].contains(a.token.text) {
                    XCTAssertGreaterThan(a.ring.maxX - a.rect.maxX, 1.4, "\(what): with room after it")
                }
                XCTAssertGreaterThan(b.rect.minX - b.ring.minX, 1.4, "\(what): and before it")
            }
            XCTAssertGreaterThan(beside, 4)
        }
        // The stop after a number is the text's: it stands clear of the pill, whose end has room
        // all the same.
        let drawn = try draw(raw, width: 420, open: true), ink = try XCTUnwrap(drawn.ink)
        let stopped = try XCTUnwrap(drawn.boxes.first { $0.token.text == "G686" })
        let pill = stopped.ring.offsetBy(dx: drawn.origin.x, dy: drawn.origin.y)
        func inked(_ x: CGFloat, _ width: CGFloat) -> Bool { ink.touches(CGRect(x: x, y: pill.minY, width: width, height: pill.height + 4)) }
        XCTAssertFalse(inked(pill.maxX - 2, 2.4), "the comma does not lie on the pill's end")
        XCTAssertTrue(inked(pill.maxX, 6), "it stands right after it")
        // A dash that stands alone is no one's, and no ring runs through it.
        let luz = try XCTUnwrap(drawn.boxes.first { $0.token.text == "Luz" })
        XCTAssertLessThanOrEqual(luz.rect.minX - luz.ring.minX, 4.6)
    }

    func test_ring_holdsWhatIsSetAgainstTheWord_andNothingElse() throws {
        // A line round the word alone ran through its comma and the verse's number.
        let raw = "Ahora, pues<sup>a</sup>, ¿quién dijo «paz»? Nadie."
        let drawn = try draw(raw, width: 420, codes: false, open: true)
        func box(_ word: String) throws -> StudyWordBox { try XCTUnwrap(drawn.boxes.first { $0.token.text == word }, word) }
        let ahora = try box("Ahora"), pues = try box("pues"), quien = try box("quién"), dijo = try box("dijo"), paz = try box("paz")
        XCTAssertGreaterThan(drawn.numberEnd, 1)
        XCTAssertLessThan(drawn.numberEnd, ahora.rect.minX - 3, "the number stands off from its first word")
        XCTAssertGreaterThan(ahora.ring.minX, drawn.numberEnd + 0.5, "the ring is clear of the verse number")
        XCTAssertLessThan(ahora.ring.minX, ahora.rect.minX - 2.5, "with room before the word")
        XCTAssertGreaterThan(ahora.ring.maxX, ahora.rect.maxX + 6, "its comma inside")
        XCTAssertLessThan(ahora.ring.maxX, pues.rect.minX, "and not the next word")
        XCTAssertGreaterThan(pues.ring.maxX, pues.rect.maxX + 14, "the footnote letter and the comma after it")
        XCTAssertLessThan(quien.ring.minX, quien.rect.minX - 12, "the mark that opens the question")
        XCTAssertEqual(dijo.ring.minX, dijo.rect.minX - 4.5, accuracy: 0.6, "a word on its own: the same room on each side")
        XCTAssertEqual(dijo.ring.maxX, dijo.rect.maxX + 4.5, accuracy: 0.6)
        XCTAssertLessThan(paz.ring.minX, paz.rect.minX - 8)
        XCTAssertGreaterThan(paz.ring.maxX, paz.rect.maxX + 12, "both quotation marks and the question's end")
        for (a, b) in zip(drawn.boxes, drawn.boxes.dropFirst()) where abs(a.rect.midY - b.rect.midY) < 1 {
            XCTAssertLessThanOrEqual(a.ring.maxX, b.rect.minX, "the ring of «\(a.token.text)» stops before «\(b.token.text)»")
            XCTAssertGreaterThanOrEqual(b.ring.minX, a.rect.maxX, "and that of «\(b.token.text)» after «\(a.token.text)»")
        }
    }
}
