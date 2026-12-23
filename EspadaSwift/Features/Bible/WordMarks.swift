import SwiftUI

/// The words of a drawn verse that have a colour of their own, to be drawn behind them.
struct MarkedWords {
    let words: VerseWords
    let strokes: [WordHighlights.Stroke]
    /// What stands before the verse in the same drawing (its number), in UTF-16 units.
    var lead = 0

    /// nil when none of the words drawn is marked: nothing is looked for then. `reading`: the runs
    /// without their Strong numbers, when these have them.
    init?(_ wordings: [WordHighlights.Wording], in runs: [BibleTextRun], reading: @autoclosure () -> [BibleTextRun]?, lead: Int) {
        guard !wordings.isEmpty else { return nil }
        let words = VerseWords(runs, reading: reading())
        self.init(WordHighlights.colors(of: wordings, on: words.list), on: words, lead: lead)
    }

    init?(_ colors: [Int: HighlightColor], on words: VerseWords, lead: Int = 0) {
        guard !colors.isEmpty else { return nil }
        self.words = words
        strokes = WordHighlights.strokes(of: colors)
        self.lead = lead
    }

    /// The colour of the mark a stretch of the drawn text lies in.
    func color(at range: Range<Int>) -> HighlightColor? {
        strokes.first { stroke in
            guard let from = words.words[stroke.words.lowerBound].pieces.first, let to = words.words[stroke.words.upperBound].pieces.last else { return false }
            return from.lowerBound <= range.lowerBound && range.upperBound <= to.upperBound
        }?.color
    }

    func pills(in layouts: Text.LayoutKey.Value, proxy: GeometryProxy) -> [WordPill] {
        pills(among: words.boxes(in: layouts, proxy: proxy, lead: lead))
    }

    func pills(among boxes: [StudyWordBox], room: CGFloat = -0.5) -> [WordPill] {
        WordPill.pills(over: strokes.map(\.words), among: boxes, room: room).map { pill in
            var pill = pill
            pill.color = strokes[pill.stretch].color
            return pill
        }
    }
}

extension VerseWords {
    /// Where each of the words stands on the page; `place.token` counts them.
    func boxes(in layouts: Text.LayoutKey.Value, proxy: GeometryProxy, lead: Int = 0) -> [StudyWordBox] {
        // With the Strong numbers among them: a word's ring keeps clear of their pills.
        let tokens = words.enumerated().map { VerseToken(kind: .word, text: $1.text, idSuffix: "\($0)") }
            + codes.indices.map { VerseToken(kind: .strong, text: "", idSuffix: "\($0)") }
        let places = ((words.map(\.pieces) + codes.map { [$0] }).enumerated().flatMap { token, pieces in
            pieces.map { VerseWordMap.Place(token: token, range: $0) }
        }).sorted { $0.range.lowerBound < $1.range.lowerBound }
        return StudyWordBox.boxes(
            at: places, of: StudyWords(verse: 0, tokens: tokens, text: text, lead: lead), in: layouts, proxy: proxy
        ).filter { $0.token.kind == .word }
    }
}

/// What one stretch of words takes of one line: a pill round them and what is set against them.
struct WordPill: Identifiable {
    /// Which of the stretches asked for.
    let stretch: Int
    let line: Int
    var rect: CGRect
    var color: HighlightColor?

    var id: String { "\(stretch)#\(line)" }

    /// `room`: how much taller than the word's own ring, over and under it.
    static func pills(over stretches: [ClosedRange<Int>], among boxes: [StudyWordBox], room: CGFloat = -0.5) -> [WordPill] {
        var out: [WordPill] = []
        for (n, stretch) in stretches.enumerated() {
            for box in boxes where stretch.contains(box.place.token) {
                let ring = box.ring.insetBy(dx: 0, dy: -room)
                if let k = out.lastIndex(where: { $0.stretch == n && $0.line == box.line }) {
                    out[k].rect = out[k].rect.union(ring)
                } else {
                    out.append(WordPill(stretch: n, line: box.line, rect: ring))
                }
            }
        }
        // Two colours side by side share the space between their words.
        let order = out.indices.sorted { (out[$0].line, out[$0].rect.minX) < (out[$1].line, out[$1].rect.minX) }
        for (a, b) in zip(order, order.dropFirst()) where out[a].line == out[b].line {
            let left = out[a].rect, right = out[b].rect
            guard left.maxX > right.minX - 1, left.midX < right.midX else { continue }
            let middle = (left.maxX + right.minX) / 2
            out[a].rect.size.width = max(0, middle - 0.5 - left.minX)
            out[b].rect.size.width = max(0, right.maxX - middle - 0.5)
            out[b].rect.origin.x = middle + 0.5
        }
        return out
    }
}

/// One pill of colour behind marked words.
struct WordMark: View {
    @Environment(ThemeManager.self) private var themes
    let pill: WordPill

    var body: some View {
        if let color = pill.color {
            Capsule(style: .continuous)
                .fill(color.wordWash(on: themes.theme))
                .overlay { Capsule(style: .continuous).strokeBorder(color.wordEdge(on: themes.theme), lineWidth: 1) }
                .frame(width: pill.rect.width, height: pill.rect.height)
                .offset(x: pill.rect.minX, y: pill.rect.minY)
        }
    }
}

/// A verse whose words can be marked one by one.
struct MarkableVerse {
    let row: VerseRow
    let words: VerseWords
    let colors: [Int: HighlightColor]
    /// The word under the finger that opened the panel.
    let heldWord: Int?
    /// That word, with the rest of its mark when it has one.
    let held: Set<Int>

    /// nil for a verse with nothing to mark.
    init?(_ row: VerseRow, wordings: [WordHighlights.Wording], held: Int?) {
        let words = VerseWords(RedLetterText.runs(raw: row.body, plainFallback: row.plain, rtfCell: row.bodyIsRTF))
        guard !words.words.isEmpty else { return nil }
        self.row = row
        self.words = words
        let colors = WordHighlights.colors(of: wordings, on: words.list)
        self.colors = colors
        heldWord = held
        self.held = held.map { word in
            WordHighlights.strokes(of: colors).first { $0.words.contains(word) }.map { Set($0.words) } ?? [word]
        } ?? []
    }

    /// The one colour some words share, if they do.
    func color(of picked: Set<Int>) -> HighlightColor? {
        guard let first = picked.first.flatMap({ colors[$0] }) else { return nil }
        return picked.allSatisfy { colors[$0] == first } ? first : nil
    }
}

/// A verse's words in its panel, to choose the ones a colour goes on: a tap takes a word or leaves
/// it, and a finger sliding along the lines takes those it passes, or leaves them.
struct WordPicker: View {
    @Environment(ThemeManager.self) private var themes

    let verse: MarkableVerse
    @Binding var picked: Set<Int>

    /// What a sliding finger has done so far is done again from here as it moves on or back.
    @State private var slide: Slide?
    private struct Slide {
        let from: Int
        let before: Set<Int>
        /// It has been on another word than its first.
        var isOnItsWay = false
    }

    /// The reader's own size, within what makes words easy to touch and leaves room for a long verse.
    private var size: Double { min(24, max(19, themes.bodyFontSize)) }

    var body: some View {
        RedLetterText(
            raw: verse.row.body, plainFallback: verse.row.plain, fontSize: size, allowsSelection: false,
            rtfCell: verse.row.bodyIsRTF, onFill: true
        )
        .lineSpacing(size * 0.4)
        .accessibilityHidden(true)
        // Behind the letters, so that no line cuts the tail of a «g».
        .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
            GeometryReader { proxy in
                let boxes = verse.words.boxes(in: layouts, proxy: proxy)
                ForEach(MarkedWords(verse.colors, on: verse.words)?.pills(among: boxes, room: 2) ?? []) { WordMark(pill: $0) }
                ForEach(WordPill.pills(over: WordHighlights.stretches(of: picked), among: boxes, room: 2)) { ring($0) }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
            GeometryReader { proxy in
                let boxes = verse.words.boxes(in: layouts, proxy: proxy)
                ZStack(alignment: .topLeading) {
                    Color.clear
                    ForEach(boxes) { word($0) }
                }
                .preference(key: HeldWordPlace.self, value: heldPlace(in: boxes, at: proxy.frame(in: .named(HeldWordPlace.space)).minY))
                .contentShape(Rectangle())
                .gesture(WordSlide { from, to in
                    guard let start = slide?.from ?? Self.word(at: from, in: boxes),
                          let end = Self.word(at: to, in: boxes) else { return }
                    var slide = slide ?? Slide(from: start, before: picked)
                    if end != start { slide.isOnItsWay = true }
                    self.slide = slide
                    picked = Self.picked(slide.before, slidFrom: start, to: end)
                } onEnd: {
                    // One that never left its first word was a tap that slipped.
                    if let slide, !slide.isOnItsWay { picked = slide.before.symmetricDifference([slide.from]) }
                    slide = nil
                })
            }
        }
        .sensoryFeedback(.selection, trigger: picked)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Palabras del versículo")
    }

    private func heldPlace(in boxes: [StudyWordBox], at top: CGFloat) -> CGFloat {
        guard let box = boxes.first(where: { $0.place.token == verse.heldWord }) else { return 0 }
        return top + box.rect.midY
    }

    /// What is picked once a finger has slid from one word to another: it takes the words it
    /// passes, on from a picked one too, as the word that was held is. Only where it sets out over
    /// two that are picked does it leave them.
    static func picked(_ before: Set<Int>, slidFrom start: Int, to end: Int) -> Set<Int> {
        let passed = Set(min(start, end)...max(start, end))
        let next = start + (end - start).signum()
        return next != start && before.isSuperset(of: [start, next]) ? before.subtracting(passed) : before.union(passed)
    }

    /// A line and no fill: colour is what is marked. A tint of the accent looked like a mark in
    /// lilac, turned a yellow one grey, and took red letters on a mark down to 3.4:1.
    private func ring(_ pill: WordPill) -> some View {
        Capsule(style: .continuous)
            .strokeBorder(themes.theme.accentInk, lineWidth: 2)
            .frame(width: pill.rect.width, height: pill.rect.height)
            .offset(x: pill.rect.minX, y: pill.rect.minY)
    }

    private func word(_ box: StudyWordBox) -> some View {
        let index = box.place.token
        return Button {
            picked.formSymmetricDifference([index])
        } label: {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(WordPress(tint: themes.theme.accent.opacity(0.22)))
        .frame(width: box.area.width, height: box.area.height)
        .offset(x: box.area.minX, y: box.area.minY)
        .accessibilityLabel(verse.words.words[index].text)
        .accessibilityValue(verse.colors[index]?.spokenMark ?? "")
        .accessibilityAddTraits(picked.contains(index) ? .isSelected : [])
        // Read in the verse's order: its lines came in any.
        .accessibilitySortPriority(-Double(index))
        // The second half of a word cut at the end of a line is the same word.
        .accessibilityHidden(box.part > 0)
    }

    /// The word a finger is on, or the nearest one of its line: past the end of a line, its last.
    static func word(at point: CGPoint, in boxes: [StudyWordBox]) -> Int? {
        func away(_ box: StudyWordBox) -> (CGFloat, CGFloat) {
            (max(box.area.minY - point.y, point.y - box.area.maxY, 0), max(box.area.minX - point.x, point.x - box.area.maxX, 0))
        }
        return boxes.min { away($0) < away($1) }?.place.token
    }
}

/// How far down the panel the held word stands: a verse too long for it is scrolled there.
struct HeldWordPlace: PreferenceKey {
    static let space = "espada.highlight"
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct WordPress: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background {
            if configuration.isPressed { Capsule(style: .continuous).fill(tint) }
        }
    }
}

/// A finger sliding over the words, wherever it goes once it has set out. One that sets out straight
/// up or down is left to the panel, which scrolls, and to its sheet, unless it rested on a word first.
private struct WordSlide: UIGestureRecognizerRepresentable {
    let onMove: (_ from: CGPoint, _ to: CGPoint) -> Void
    let onEnd: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Where the finger came down in the window, and when.
        private var landing = CGPoint.zero
        private var landed: TimeInterval = 0

        /// How far it is from there. (A pan leaves out its first 10 points: a slow finger had not
        /// moved at all when it was asked to begin, and its slide was a tap; and the word it had
        /// set out from could be the next one.)
        func moved(_ recognizer: UIGestureRecognizer) -> CGPoint {
            let now = recognizer.location(in: nil)
            return CGPoint(x: now.x - landing.x, y: now.y - landing.y)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // (Not another finger's.)
            if recognizer.numberOfTouches == 0 {
                landing = touch.location(in: nil)
                landed = touch.timestamp
            }
            return true
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            let moved = moved(recognizer)
            return abs(moved.x) * 2 > abs(moved.y) || ProcessInfo.processInfo.systemUptime - landed > 0.3
        }

        // It has the first word on where the finger is going: the panel and the sheet wait for that.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            let now = context.converter.localLocation, moved = context.coordinator.moved(recognizer)
            onMove(CGPoint(x: now.x - moved.x, y: now.y - moved.y), now)
        default:
            onEnd()
        }
    }
}
