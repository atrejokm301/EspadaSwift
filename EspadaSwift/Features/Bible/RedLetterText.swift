import SwiftUI

/// Global Bible body renderer: Words of Christ in red from e-Sword markup.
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

    private var size: Double { fontSize ?? themes.bodyFontSize }

    var body: some View {
        Text(attributed)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(OptionalTextSelection(enabled: allowsSelection))
            .animation(.easeInOut(duration: 0.18), value: size)
            .animation(.easeInOut(duration: 0.18), value: themes.readingFontFamily)
            .accessibilityLabel(accessibilityPlain)
    }

    private var runs: [BibleTextRun] {
        Self.runs(raw: raw, plainFallback: plainFallback, rtfCell: rtfCell)
    }

    /// The text as the reader draws it, in red-letter runs (also what «Copiar versículo» copies).
    static func runs(raw: String, plainFallback: String, rtfCell: Bool) -> [BibleTextRun] {
        // Hot path: most Spanish Bibles have no red-letter markup. Never re-run the
        // full HTML pipeline in the view body for every verse (was freezing scrolls /
        // version switches on interlinear chapters).
        if !ESwordText.rawLikelyHasWordsOfChrist(raw) {
            let text = plainFallback.isEmpty
                ? (raw.isEmpty ? "" : ESwordText.bibleFieldToPlain(raw, rtfCell: rtfCell))
                : plainFallback
            return text.isEmpty ? [] : [BibleTextRun(text: text, isWordsOfChrist: false)]
        }
        let fromRaw = ESwordText.readingRuns(from: raw, rtfCell: rtfCell)
        if !fromRaw.isEmpty { return fromRaw }
        if plainFallback.isEmpty { return [] }
        return [BibleTextRun(text: plainFallback, isWordsOfChrist: false)]
    }

    private var attributed: AttributedString {
        var result = AttributedString()
        if let verseNumber {
            var marker = AttributedString("\(verseNumber)\u{2009}")
            marker.font = BibleFont.bold(
                size: ReadingMetrics.verseNumberSize(fontSize: size),
                family: themes.readingFontFamily
            )
            marker.foregroundColor = themes.theme.secondaryText
            marker.baselineOffset = size * 0.28
            result += marker
        }
        let base = themes.theme.primaryText
        let woc = themes.theme.wordsOfChrist
        let family = themes.readingFontFamily
        for run in runs {
            let color = run.isWordsOfChrist ? woc : base
            // Per-run Latin vs Hebrew/Greek font assignment
            let piece = ScriptText.attributed(
                run.text,
                size: size,
                latinFamily: family,
                color: color
            )
            result += piece
        }
        return result
    }

    private var accessibilityPlain: String {
        runs.map(\.text).joined()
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
