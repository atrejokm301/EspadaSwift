import SwiftUI

/// What can be tapped in a text already on the page: the words of the verse open for study, or
/// of its section title.
///
/// The text itself is drawn as on every other verse; the taps are laid over it, and the pills
/// (the word being studied, the Strong numbers) behind it. A verse therefore keeps its lines, its
/// height and its place when it opens for study. It used to be set again word by word, a view
/// each, with other gaps and other line breaks, so it jumped under the finger.
struct StudyWords {
    let verse: Int
    let tokens: [VerseToken]
    /// The drawn text those tokens are looked for in.
    let text: String
    /// What stands before `text` in the same drawing (the verse number and its space), in UTF-16
    /// units.
    var lead = 0
}

extension View {
    /// Lays the taps of `words` over this text; nil leaves it as it is. `onHold` is what a hold
    /// on any of the words does (the verse's own long press, which the words lie over), told where
    /// in the text the word stands. `marks`: its words with a colour of their own, open for study
    /// or not.
    func studyWords(_ words: StudyWords?, marks: MarkedWords? = nil, onHold: ((Range<Int>) -> Void)? = nil) -> some View {
        modifier(StudyWordsLayer(words: words, marks: marks, onHold: onHold))
    }
}

struct StudyWordsLayer: ViewModifier {
    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes

    let words: StudyWords?
    let marks: MarkedWords?
    let onHold: ((Range<Int>) -> Void)?

    func body(content: Content) -> some View {
        content
            .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
                if let marks {
                    GeometryReader { proxy in
                        ForEach(marks.pills(in: layouts, proxy: proxy)) { WordMark(pill: $0) }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                if let words {
                    GeometryReader { proxy in
                        ForEach(StudyWordBox.boxes(of: words, in: layouts, proxy: proxy)) { box in
                            pill(box)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                if let words {
                    GeometryReader { proxy in
                        ForEach(StudyWordBox.boxes(of: words, in: layouts, proxy: proxy)) { box in
                            tapArea(box, in: words)
                        }
                    }
                }
            }
    }

    /// The word being studied, and each Strong number, on a pill of its own: a tint of the accent
    /// was all but the color of the selected verse under it. A marked word keeps its colour in it.
    @ViewBuilder
    private func pill(_ box: StudyWordBox) -> some View {
        let studied = session.isStudied(box.token)
        if studied || box.token.kind == .strong {
            let rect = box.ring.insetBy(dx: 0, dy: box.token.kind == .strong ? -1 : 0.5)
            Capsule(style: .continuous)
                .fill(marks?.color(at: box.place.range) != nil && box.token.kind != .strong ? .clear : themes.theme.card)
                .overlay {
                    if studied { Capsule(style: .continuous).strokeBorder(themes.theme.accentInk, lineWidth: 1.5) }
                }
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        }
    }

    private func tapArea(_ box: StudyWordBox, in words: StudyWords) -> some View {
        Button {
            if box.token.kind == .strong {
                session.tapStrong(box.token.text, verseNumber: words.verse, token: box.token)
            } else {
                session.tapWord(box.token, verseNumber: words.verse)
            }
        } label: {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(StudyWordPress(tint: themes.theme.accent.opacity(0.22), onHold: onHold.map { hold in { hold(box.place.range) } }))
        .accessibilityLabel(box.token.text)
        .accessibilityValue(marks?.color(at: box.place.range)?.spokenMark ?? "")
        // The second half of a word cut at the end of a line is the same word.
        .accessibilityHidden(box.part > 0)
        .frame(width: box.area.width, height: box.area.height)
        .offset(x: box.area.minX, y: box.area.minY)
    }
}

/// A finger on a word shows which one it has. A tap opens the word; a hold does what it does
/// anywhere else on the verse, so highlighting and copying stay in reach on the open verse too.
private struct StudyWordPress: PrimitiveButtonStyle {
    let tint: Color
    let onHold: (() -> Void)?

    func makeBody(configuration: Configuration) -> some View {
        Word(configuration: configuration, tint: tint, onHold: onHold)
    }

    private struct Word: View {
        let configuration: PrimitiveButtonStyle.Configuration
        let tint: Color
        let onHold: (() -> Void)?
        @State private var isPressed = false

        var body: some View {
            configuration.label
                .background {
                    if isPressed {
                        Capsule(style: .continuous).fill(tint)
                    }
                }
                .onTapGesture { configuration.trigger() }
                .onLongPressGesture(minimumDuration: VerseRowView.holdTime) {
                    onHold?()
                } onPressingChanged: { isPressed = $0 }
        }
    }
}

/// Where one word stands on the page.
struct StudyWordBox: Identifiable {
    let token: VerseToken
    /// Which of the tokens it is, and where it stands in the text.
    let place: VerseWordMap.Place
    /// 0, or 1 and up for the rest of a word broken over lines.
    let part: Int
    /// The line it stands on, from 0.
    let line: Int
    /// The word itself.
    let rect: CGRect
    /// The word with what is set against it (a comma, «¿», a footnote's letter), and room around
    /// them: a line round the word alone ran through its comma. For a number, its pill: the stop
    /// after it is the text's, and stands outside.
    let ring: CGRect
    /// What a finger may touch for it: up to the lines above and below, and half of the way to
    /// the words beside it, so there are no dead gaps between words.
    let area: CGRect

    var id: String { "\(token.id)#\(part)" }

    /// The widest a word's tap area reaches past the word when nothing stands beside it.
    private static let reach: CGFloat = 12
    /// The room on either side of a word inside its ring, and of a number on its pill, where
    /// their neighbours leave it.
    private static func room(_ token: VerseToken) -> CGFloat { token.kind == .strong ? 3.5 : 4.5 }

    static func boxes(of words: StudyWords, in layouts: Text.LayoutKey.Value, proxy: GeometryProxy) -> [StudyWordBox] {
        let places = VerseWordMap.places(of: words.tokens, in: words.text).filter { place in
            let token = words.tokens[place.token]
            return token.isTappableWord || token.kind == .strong
        }
        return boxes(at: places, of: words, in: layouts, proxy: proxy)
    }

    /// The same for words whose places are known, in reading order.
    static func boxes(
        at places: [VerseWordMap.Place], of words: StudyWords, in layouts: Text.LayoutKey.Value, proxy: GeometryProxy
    ) -> [StudyWordBox] {
        guard !places.isEmpty, let anchored = layouts.first else { return [] }
        let origin = proxy[anchored.origin]
        let layout = anchored.layout

        // Characters are only known by their distance from one another; the text's first
        // character stands on its first line.
        guard let base = layout.first?.flatMap({ $0.characterIndices }).min() else { return [] }

        let blank = words.text.utf16.map { UnicodeScalar($0).map(CharacterSet.whitespacesAndNewlines.contains) ?? false }
        var out: [StudyWordBox] = []
        var parts = [Int](repeating: 0, count: places.count)
        let lines = layout.map(\.typographicBounds.rect)
        for (n, line) in layout.enumerated() {
            // The boxes of this line's words, by place, and what else is drawn on it, by offset.
            var found: [(place: Int, rect: CGRect)] = []
            var beside: [Int: CGRect] = [:]
            for run in line {
                for glyph in run {
                    guard let first = glyph.characterIndices.min() else { continue }
                    let offset = base.distance(to: first) - words.lead
                    let rect = glyph.typographicBounds.rect
                    guard let place = index(of: offset, in: places) else {
                        // (The last character of the lead is the space after the verse number.)
                        if offset < -1 || (blank.indices.contains(offset) && !blank[offset]) { beside[offset] = rect }
                        continue
                    }
                    if let k = found.lastIndex(where: { $0.place == place }) {
                        found[k].rect = found[k].rect.union(rect)
                    } else {
                        found.append((place, rect))
                    }
                }
            }
            guard !found.isEmpty else { continue }
            found.sort { $0.rect.minX < $1.rect.minX }
            let top = n == 0 ? lines[n].minY - 5 : (lines[n - 1].maxY + lines[n].minY) / 2
            let bottom = n == lines.count - 1 ? lines[n].maxY + 5 : (lines[n].maxY + lines[n + 1].minY) / 2
            // Each with what is set against it, from one space to the next.
            let spans = found.map { item -> (from: CGFloat, to: CGFloat) in
                let range = places[item.place].range
                var from = item.rect.minX, to = item.rect.maxX
                if words.tokens[places[item.place].token].kind == .strong { return (from, to) }
                var before = range.lowerBound - 1, after = range.upperBound
                while before >= 0, let ink = beside[before], ink.maxX <= from + 1 { from = min(from, ink.minX); before -= 1 }
                while let ink = beside[after], ink.minX >= to - 1 { to = max(to, ink.maxX); after += 1 }
                return (from, to)
            }
            // The room one has on a side: clear of the verse number, of a mark that stands alone
            // and of the word beside it. A number has a pill of its own, so the two share the gap:
            // it lay over the end of the ring of the word before it.
            func room(_ k: Int, gap: CGFloat, beside other: Int?) -> CGFloat {
                func token(_ k: Int) -> VerseToken { words.tokens[places[found[k].place].token] }
                let own = Self.room(token(k)), free = max(0, gap - 1)
                // A stop set against a number begins a little inside its own box.
                if other == nil, gap < 0.5, token(k).kind == .strong { return found[k].rect.height * 0.06 }
                guard let other, token(k).kind == .strong || token(other).kind == .strong else { return min(own, free) }
                return min(own, free * own / (own + Self.room(token(other))))
            }
            for (k, item) in found.enumerated() {
                let left = k == 0 ? item.rect.minX - reach : max(item.rect.minX - reach, (found[k - 1].rect.maxX + item.rect.minX) / 2)
                let right = k == found.count - 1 ? item.rect.maxX + reach : min(item.rect.maxX + reach, (item.rect.maxX + found[k + 1].rect.minX) / 2)
                let area = CGRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top))
                let (from, to) = spans[k]
                let wordBefore = k > 0 ? spans[k - 1].to : -.infinity
                let wordAfter = k + 1 < spans.count ? spans[k + 1].from : .infinity
                let markBefore = beside.values.lazy.map(\.maxX).filter { $0 <= from + 1 }.max() ?? -.infinity
                let markAfter = beside.values.lazy.map(\.minX).filter { $0 >= to - 1 }.min() ?? .infinity
                let ringLeft = from - room(k, gap: from - max(wordBefore, markBefore), beside: k > 0 && wordBefore >= markBefore ? k - 1 : nil)
                let ringRight = to + room(k, gap: min(wordAfter, markAfter) - to, beside: k + 1 < spans.count && wordAfter <= markAfter ? k + 1 : nil)
                let ring = CGRect(x: ringLeft, y: item.rect.minY, width: ringRight - ringLeft, height: item.rect.height)
                out.append(StudyWordBox(
                    token: words.tokens[places[item.place].token],
                    place: places[item.place],
                    part: parts[item.place],
                    line: n,
                    rect: item.rect.offsetBy(dx: origin.x, dy: origin.y),
                    ring: ring.offsetBy(dx: origin.x, dy: origin.y),
                    area: area.offsetBy(dx: origin.x, dy: origin.y)
                ))
                parts[item.place] += 1
            }
        }
        return out
    }

    /// The place that holds a character, by halving (places stand in reading order).
    private static func index(of offset: Int, in places: [VerseWordMap.Place]) -> Int? {
        var low = 0
        var high = places.count - 1
        while low <= high {
            let mid = (low + high) / 2
            if offset < places[mid].range.lowerBound {
                high = mid - 1
            } else if offset >= places[mid].range.upperBound {
                low = mid + 1
            } else {
                return mid
            }
        }
        return nil
    }
}
