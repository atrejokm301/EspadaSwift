import SwiftUI

/// Global Bible body renderer: Words of Christ in red from e-Sword markup, footnote marks and
/// Strong numbers small beside the words.
/// Latin uses the selected reading font; Hebrew/Greek always use Libertinus Serif.
struct RedLetterText: View {
    @Environment(ThemeManager.self) private var themes

    /// Raw module Scripture field (HTML / markers).
    let raw: String
    /// Fallback when raw is empty.
    var plainFallback: String = ""
    var fontSize: Double? = nil
    var allowsSelection: Bool = true
    /// Verse number drawn inline, ahead of the text.
    ///
    /// Printed Bibles set the number into the text flow, not into a reserved column.
    /// A column has to be as wide as the widest number in the chapter, so every
    /// single-digit verse opens with a band of empty space, and every wrapped line is
    /// indented past it. Inline, the number costs only its own width and the following
    /// lines run the full measure.
    var verseNumber: Int? = nil
    /// `raw` is a verse cut out of an RTF cell (`VerseRow.bodyIsRTF`): cleaned as RTF.
    var rtfCell: Bool = false
    /// Show the Strong numbers a tagged Bible sets after its words (study mode), small, beside
    /// them. Without them a tagged Bible reads as any other.
    var showsCodes: Bool = false
    /// The verse's words while it is open for study: the same text, with taps laid over it.
    var studyTokens: [VerseToken]? = nil
    /// A hold on one of those words, by its place in the text: the verse's own long press.
    var onHoldWord: ((Range<Int>) -> Void)? = nil
    /// Words of the verse with a colour of their own.
    var marks: [WordHighlights.Wording] = []
    /// The verse stands on a fill of its own (selected, or highlighted), where the page's grey is
    /// too faint for its small letters.
    var onFill: Bool = false

    @Environment(\.bookLook) private var look

    private var size: Double { fontSize ?? themes.bodyFontSize }

    var body: some View {
        let runs = Self.runs(raw: raw, plainFallback: plainFallback, rtfCell: rtfCell, codes: showsCodes)
        Text(attributed(runs))
            // On the text alone: the words laid over it speak for themselves. Without the footnote
            // letters and Strong numbers, which would be read out after every word.
            .accessibilityLabel((verseNumber.map { "\($0). " } ?? "") + ESwordText.spoken(runs))
            .readingDirection(of: runs.lazy.filter { $0.kind == .text }.map(\.text))
            .frame(maxWidth: .infinity, alignment: .leading)
            .studyWords(studyWords(in: runs), marks: MarkedWords(
                marks, in: runs,
                reading: showsCodes ? Self.runs(raw: raw, plainFallback: plainFallback, rtfCell: rtfCell) : nil,
                lead: marker.utf16.count
            ), onHold: onHoldWord)
            .modifier(OptionalTextSelection(enabled: allowsSelection))
            .animation(.easeInOut(duration: 0.18), value: size)
            .animation(.easeInOut(duration: 0.18), value: themes.readingFontFamily)
    }

    /// The verses drawn last, cut into runs: the view asks at every pass, and a tagged Bible's
    /// verse takes the whole cleaning pipeline each time.
    private static let cache: NSCache<NSString, Runs> = {
        let cache = NSCache<NSString, Runs>()
        cache.countLimit = 600
        return cache
    }()

    private final class Runs {
        let list: [BibleTextRun]
        init(_ list: [BibleTextRun]) { self.list = list }
    }

    /// The text as the reader draws it, in runs: red letters, footnote marks and, with `codes`,
    /// the Strong numbers (also what «Copiar versículo» copies, without marks or numbers).
    static func runs(raw: String, plainFallback: String, rtfCell: Bool, codes: Bool = false) -> [BibleTextRun] {
        // Hot path: most Spanish Bibles have no marks at all. Never re-run the
        // full HTML pipeline in the view body for every verse (was freezing scrolls /
        // version switches on interlinear chapters).
        if !ESwordText.hasReaderMarks(raw) {
            let text = plainFallback.isEmpty
                ? (raw.isEmpty ? "" : ESwordText.versePlain(raw, rtfCell: rtfCell))
                : plainFallback
            return text.isEmpty ? [] : [BibleTextRun(text: text, isWordsOfChrist: false)]
        }
        let key = "\(rtfCell ? 1 : 0)\(codes ? 1 : 0)\(raw)" as NSString
        if let known = cache.object(forKey: key) { return known.list }
        let fromRaw = ESwordText.readingRuns(from: raw, rtfCell: rtfCell, codes: codes)
        if !fromRaw.isEmpty {
            cache.setObject(Runs(fromRaw), forKey: key)
            return fromRaw
        }
        if plainFallback.isEmpty { return [] }
        return [BibleTextRun(text: plainFallback, isWordsOfChrist: false)]
    }

    /// What a space beside a Strong number is wider by, to the letters' size.
    private static let numberGap = 0.12
    /// And what a stop stands off from the number before it.
    private static let stopGap = 0.05

    private var marker: String { verseNumber.map { "\($0)\u{2009}" } ?? "" }

    /// The verse's words on this drawing, when it is the one open for study.
    private func studyWords(in runs: [BibleTextRun]) -> StudyWords? {
        guard let studyTokens, !studyTokens.isEmpty, let verseNumber else { return nil }
        return StudyWords(
            verse: verseNumber,
            tokens: studyTokens,
            text: VerseWordMap.text(of: runs),
            lead: marker.utf16.count
        )
    }

    #if DEBUG
    /// Told of every verse whose text is set, for the tests.
    static var onSet: ((Int?) -> Void)?
    #endif

    private func attributed(_ runs: [BibleTextRun]) -> AttributedString {
        #if DEBUG
        Self.onSet?(verseNumber)
        #endif
        var result = AttributedString()
        let grey = onFill ? themes.theme.secondaryInkOnFill : themes.theme.secondaryText
        if verseNumber != nil {
            var marker = AttributedString(marker)
            marker.font = BibleFont.bold(
                size: ReadingMetrics.verseNumberSize(fontSize: size),
                family: themes.readingFontFamily
            )
            marker.foregroundColor = look.coloursNumbers ? themes.theme.accentInk : grey
            marker.baselineOffset = size * 0.28
            // The thin space alone left «¹Ahora» as one word, with no room for its ring.
            if let gap = marker.characters.indices.last { marker[gap...].kern = size * 0.13 }
            result += marker
        }
        let base = themes.theme.primaryText
        let woc = themes.theme.wordsOfChrist
        let family = themes.readingFontFamily
        for (i, run) in runs.enumerated() {
            switch run.kind {
            case .text:
                // Per-run Latin vs Hebrew/Greek font assignment
                var text = ScriptText.attributed(
                    run.text,
                    size: size,
                    latinFamily: family,
                    color: run.isWordsOfChrist ? woc : base
                )
                // Room for a Strong number's pill beside the ring of a word: a space of the
                // text alone is too narrow for both.
                if i + 1 < runs.count, runs[i + 1].kind == .strong, run.text.last?.isWhitespace == true,
                   let gap = text.characters.indices.last { text[gap...].kern = size * Self.numberGap }
                if i > 0, runs[i - 1].kind == .strong, run.text.first?.isWhitespace == true,
                   let gap = text.characters.indices.first { text[...gap].kern = size * Self.numberGap }
                result += text
            case .note:
                // Raised beside its word, as printed. Full size, «creó a Dios los cielos» read
                // as a word of the verse.
                var mark = AttributedString(run.text)
                mark.font = BibleFont.medium(size: ReadingMetrics.markSize(fontSize: size), family: family)
                mark.foregroundColor = grey
                mark.baselineOffset = size * 0.3
                result += mark
            case .strong:
                var code = AttributedString(run.text)
                code.font = BibleFont.semiBold(size: ReadingMetrics.markSize(fontSize: size), family: family)
                code.foregroundColor = themes.theme.accentInk
                code.baselineOffset = size * 0.08
                // The end of its pill, before a comma set against it.
                if i + 1 < runs.count, runs[i + 1].text.first?.isWhitespace == false,
                   let last = code.characters.indices.last { code[last...].kern = size * Self.stopGap }
                result += code
            }
        }
        return result
    }
}

private struct OptionalTextSelection: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            content.textSelection(.enabled)
        } else {
            content
        }
    }
}
