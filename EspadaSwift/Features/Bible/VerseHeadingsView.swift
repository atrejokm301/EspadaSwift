import SwiftUI

/// The section titles a Bible stores inside its verses («El pacto de Dios con Abraham»,
/// «Salmo de David.»), drawn as headings above the verse they introduce — outside the verse's
/// selection box — instead of running into its text. See `BibleTitles`.
///
/// A title's words stay tappable where verse words are: when its verse is the one being
/// studied, the verse's own titles are drawn from its tokens, with the same word and Strong
/// taps. A tap anywhere else on a heading selects the verse.
struct VerseHeadingsView: View {
    @Environment(ThemeManager.self) private var themes

    let titles: [VerseTitle]
    /// The verse the headings sit above (or after, for the chapter's closing title).
    let verse: Int
    /// That verse's tokens while it is being studied; nil to draw plain text.
    let tokens: [VerseToken]?
    /// The chapter's first heading needs no gap above it.
    let opensChapter: Bool
    let onSelect: () -> Void

    var body: some View {
        VStack(alignment: .center, spacing: themes.bodyFontSize * 0.2) {
            ForEach(Array(titles.enumerated()), id: \.offset) { _, title in
                line(title)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, ReadingMetrics.rowInset(fontSize: themes.bodyFontSize))
        .padding(.top, themes.bodyFontSize * (opensChapter ? 0.3 : 1.05))
        .padding(.bottom, themes.bodyFontSize * 0.35)
        .contentShape(Rectangle())
        .onTapGesture { onSelect() }
    }

    @ViewBuilder
    private func line(_ title: VerseTitle) -> some View {
        let style: TokenFlowView.Style = title.isMinor ? .minorTitle : .title
        // Only the verse's own titles are in its tokens; one carried over from the verse
        // before (`next`) is plain text.
        if let tokens, title.verse == verse, title.kind != .next,
           case let words = tokens.titleTokens(title.index), !words.isEmpty {
            TokenFlowView(tokens: words, verse: verse, style: style)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(title.plain)
                .font(Self.font(style, body: themes.bodyFontSize, family: themes.readingFontFamily))
                .foregroundStyle(style == .minorTitle ? themes.theme.secondaryText : themes.theme.primaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Type (shared with the tokenized form, so both look the same)

    /// Sizes follow the reading size, like the verse text.
    static func fontSize(_ style: TokenFlowView.Style, body: Double) -> Double {
        switch style {
        case .verse: return body
        case .title: return body * 0.98
        case .minorTitle: return body * 0.92
        }
    }

    static func font(_ style: TokenFlowView.Style, body: Double, family: ReadingFontFamily) -> Font {
        let size = fontSize(style, body: body)
        switch style {
        case .verse: return BibleFont.body(size: size, family: family)
        case .title: return BibleFont.bold(size: size, family: family)
        case .minorTitle: return BibleFont.medium(size: size, family: family).italic()
        }
    }
}
