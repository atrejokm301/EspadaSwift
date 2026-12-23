import SwiftUI

/// The section titles a Bible stores inside its verses («El pacto de Dios con Abraham»,
/// «Salmo de David.»), drawn as headings above the verse they introduce — outside the verse's
/// selection box — instead of running into its text. See `BibleTitles`.
///
/// A title's words stay tappable where verse words are: when its verse is the one being
/// studied, the taps of the verse's own titles are laid over them (`StudyWords`). A tap
/// anywhere else on a heading selects the verse.
struct VerseHeadingsView: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.bookLook) private var look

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

    private func line(_ title: VerseTitle) -> some View {
        // A printed page sets its titles at the margin, in colour, under a chapter set the same.
        let printed = look == .imprenta
        return Text(title.plain)
            .font(font(minor: title.isMinor))
            .foregroundStyle(title.isMinor ? themes.theme.secondaryText : (printed ? themes.theme.accentInk : themes.theme.primaryText))
            .multilineTextAlignment(printed ? .leading : .center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .studyWords(studyWords(of: title))
            .frame(maxWidth: .infinity, alignment: printed ? .leading : .center)
    }

    /// Only the verse's own titles are in its tokens; one carried over from the verse before
    /// (`next`) is plain text.
    private func studyWords(of title: VerseTitle) -> StudyWords? {
        guard let tokens, title.verse == verse, title.kind != .next else { return nil }
        let words = tokens.titleTokens(title.index)
        return words.isEmpty ? nil : StudyWords(verse: verse, tokens: words, text: title.plain)
    }

    /// Sizes follow the reading size, like the verse text.
    private func font(minor: Bool) -> Font {
        let body = themes.bodyFontSize
        return minor
            ? BibleFont.medium(size: body * 0.92, family: themes.readingFontFamily).italic()
            : BibleFont.bold(size: body * 0.98, family: themes.readingFontFamily)
    }
}
