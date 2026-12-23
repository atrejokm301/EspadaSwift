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
    @Environment(\.espadaWideWindow) private var wideWindow
    /// What the sheet holds, as tall as it was laid out.
    @State private var contentHeight: CGFloat = 166

    var body: some View {
        NavigationStack {
            // Scrolls only where a large text size leaves too little room: nothing is cut off.
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Resaltar (pastel)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(themes.theme.secondaryText)

                    HStack(spacing: 14) {
                        ForEach(HighlightColor.allCases) { color in
                            swatch(color)
                        }
                    }

                    // Each as wide as its label; one under the other where both don't fit.
                    WrappingHStack(spacing: 10) {
                        Button {
                            onOpenCommentary()
                            dismiss()
                        } label: {
                            Label("Abrir comentario", systemImage: "text.bubble")
                        }
                        .buttonStyle(.espadaSolid)

                        if current != nil {
                            Button(role: .destructive) {
                                onPick(nil)
                                dismiss()
                            } label: {
                                Label("Quitar resaltado", systemImage: "xmark.circle")
                                    .font(.body.weight(.semibold))
                                    .frame(minHeight: 30)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                        }
                    }
                    .padding(.top, 10)
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                // (A sheet has the screen's own edge under it.)
                .padding(.bottom, EspadaAdaptive.opensBeside(wideWindow: wideWindow) ? 20 : 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .espadaThemedScreen()
            // The verse's place is the title. It had a line of its own under «Versículo», and the
            // bar covered half of it.
            .navigationTitle(reference)
            .navigationBarTitleDisplayMode(.inline)
            .espadaPanelBarStays()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                        .fontWeight(.medium)
                        .foregroundStyle(themes.theme.accentInk)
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
        // As tall as what it holds, so it covers no more of the page than it has to.
        .presentationDetents([.height(EspadaAdaptive.panelBar + contentHeight), .medium])
        .espadaPassagePopoverFrame(
            wide: EspadaAdaptive.opensBeside(wideWindow: wideWindow), height: EspadaAdaptive.panelBar + contentHeight)
    }

    private func swatch(_ color: HighlightColor) -> some View {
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
                .comfortableTaps(square: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.label)
        .accessibilityAddTraits(current == color ? .isSelected : [])
    }
}
