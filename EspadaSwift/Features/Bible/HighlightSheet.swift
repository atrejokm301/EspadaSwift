import SwiftUI
import UIKit

/// What «Copiar versículo» puts on the clipboard: the verse, then where it is from.
enum VerseCopyText {
    static func make(text: String?, reference: String, bible: String?) -> String? {
        // Spaces run together where the drawn text dropped a Strong code («Palabra  verdad»).
        guard let text = text?
            .replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty else { return nil }
        let source = bible.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        return source.isEmpty ? "\(text)\n\(reference)" : "\(text)\n\(reference) (\(source))"
    }
}

struct HighlightSheet: View {
    let reference: String
    let current: HighlightColor?
    /// The verse as «Copiar versículo» copies it (`VerseCopyText`); nil: no copy button.
    var copyText: String? = nil
    let onPick: (HighlightColor?) -> Void
    let onOpenCommentary: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) private var themes

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text(reference)
                    .font(themes.headlineFont)
                    .foregroundStyle(themes.theme.primaryText)

                Text("Resaltar (pastel)")
                    .font(themes.captionFont)
                    .foregroundStyle(themes.theme.secondaryText)

                HStack(spacing: 14) {
                    ForEach(HighlightColor.allCases) { color in
                        Button {
                            onPick(color)
                            dismiss()
                        } label: {
                            Circle()
                                .fill(color.swatch)
                                .frame(width: 40, height: 40)
                                .overlay {
                                    if current == color {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color(white: 0.2).opacity(0.85))
                                    }
                                }
                                .overlay(Circle().strokeBorder(themes.theme.hairline.opacity(0.7), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color.label)
                    }
                }

                Button(role: .destructive) {
                    onPick(nil)
                    dismiss()
                } label: {
                    Label("Quitar resaltado", systemImage: "xmark.circle")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)

                Button {
                    onOpenCommentary()
                    dismiss()
                } label: {
                    Label("Abrir comentario", systemImage: "text.bubble")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)

                Spacer(minLength: 0)
            }
            .padding(20)
            .espadaThemedScreen()
            .navigationTitle("Versículo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
                if let copyText {
                    // The verse text itself is not selectable (a tap must select the verse at
                    // once), so copying lives here: in the bar, so the sheet keeps its height.
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            UIPasteboard.general.string = copyText
                            dismiss()
                        } label: {
                            Label("Copiar versículo", systemImage: "doc.on.doc")
                        }
                    }
                }
            }
        }
        .espadaFrostedSheet()
        .presentationDetents([.height(340), .medium])
    }
}
