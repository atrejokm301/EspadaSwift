import SwiftUI

/// One row of the Léxico topic index: the topic (G25 / H3068 / a lemma), the original word in
/// Libertinus, its transliteration and the first glosses — «G25  ἀγαπάω  agapáo / amado, amar,
/// amor». The preview is read when the row appears (two fixed lines, so rows never jump when
/// it arrives).
struct LexiconIndexRow: View {
    let row: DictionaryTopicIndex.Row
    let highlighted: Bool
    let previews: TopicPreviewLoader
    @Environment(ThemeManager.self) private var themes

    var body: some View {
        let p = previews.preview(row.rowid)
        let topicIsScript = ScriptText.isPrimarilyHebrewOrGreek(row.topic)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.topic)
                    .font(topicIsScript ? BiblicalScriptFont.body(size: 17) : .callout.weight(.semibold).monospacedDigit())
                    .foregroundStyle(highlighted ? themes.theme.accentInk : themes.theme.primaryText)
                    .lineLimit(1)
                    .layoutPriority(1)
                if let p, !p.original.isEmpty, p.original != row.topic {
                    Text(p.original)
                        .font(BiblicalScriptFont.body(size: 17))
                        .foregroundStyle(themes.theme.primaryText)
                        .lineLimit(1)
                }
                if let p, !p.translit.isEmpty {
                    Text(p.translit)
                        .font(.footnote.italic())
                        .foregroundStyle(themes.theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Text(summary(p))
                .font(.footnote)
                .foregroundStyle(themes.theme.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .readingDirection(of: [summary(p)])
        }
        .padding(.vertical, 4)
        .onAppear { previews.request(row.rowid) }
        .onDisappear { previews.cancel(row.rowid) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(p))
    }

    private func summary(_ p: TopicPreview?) -> String {
        guard let p else { return " " } // keeps the second line while the preview loads
        return p.summary.isEmpty ? " " : p.summary
    }

    private func accessibilityText(_ p: TopicPreview?) -> String {
        var parts = [row.topic]
        if let p {
            if !p.original.isEmpty, p.original != row.topic { parts.append(p.original) }
            if !p.translit.isEmpty { parts.append(p.translit) }
            if !p.summary.isEmpty { parts.append(p.summary) }
        }
        return parts.joined(separator: ", ")
    }
}
