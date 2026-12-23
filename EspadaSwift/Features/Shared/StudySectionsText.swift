import SwiftUI

/// The text of a dictionary article or a commentary note. When its module is a combined work
/// whose section titles were learned (`SectionTitleRules`) — a multi-dictionary, a Catena — the
/// text is drawn one section at a time under its title; otherwise exactly as before, as one
/// run of linked text.
struct StudySectionsText: View {
    @Environment(ThemeManager.self) private var themes

    let plain: String
    let sections: [LexiconArticle.Section]

    var body: some View {
        if sections.isEmpty {
            HTMLTextView(plain: plain)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 8) {
                        // The text before the first title has none.
                        if !section.title.isEmpty {
                            Text(section.title.uppercased())
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(themes.theme.accentInk)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                        }
                        if !section.plain.isEmpty {
                            HTMLTextView(plain: section.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
