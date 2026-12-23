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
    /// Its words, to colour some of them alone; nil: only the whole verse.
    var words: MarkableVerse? = nil
    let onPick: (HighlightColor?) -> Void
    /// The same for some of its words.
    var onPickWords: (HighlightColor?, Set<Int>) -> Void = { _, _ in }
    let onOpenCommentary: () -> Void
    /// Reads aloud from this verse on; nil: no button for it.
    var onListen: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) private var themes
    @Environment(\.espadaWideWindow) private var wideWindow
    /// What the sheet holds, as tall as it was laid out.
    @State private var contentHeight: CGFloat = 166
    @State private var footHeight: CGFloat = 0
    /// How far down in it the held word stands, and what can be seen of it at once.
    @State private var heldPlace: CGFloat = 0
    @State private var room = Room()
    @State private var position = ScrollPosition()
    /// What the reader chose here; until then, what they held.
    @State private var chosenScope: Scope?
    @State private var chosenWords: Set<Int>?

    enum Scope { case verse, words }

    /// Between the panel's bar and the colours.
    private struct Room: Equatable {
        var height: CGFloat = 0
        var holds: CGFloat = 0
    }

    /// A word that was held stands ready, unless the whole verse is what has a colour there.
    private var scope: Scope {
        guard let words else { return .verse }
        if let chosenScope { return chosenScope }
        return words.held.isEmpty || (current != nil && words.color(of: words.held) == nil) ? .verse : .words
    }

    private var picked: Set<Int> { chosenWords ?? words?.held ?? [] }

    private var panelHeight: CGFloat {
        EspadaAdaptive.panelBar + contentHeight + (scope == .words ? footHeight : 0)
    }

    /// Where a verse too long for the panel is scrolled to: no farther than the held word and a
    /// line after it need, for the choice over the words to stay in sight, and never past the
    /// verse's own end (nothing else would stop it there).
    private var heldOffset: CGFloat {
        max(0, min(heldPlace + 60 - room.height, room.holds - room.height))
    }

    /// (A sheet has the screen's own edge under it.)
    private var foot: CGFloat { EspadaAdaptive.opensBeside(wideWindow: wideWindow) ? 20 : 8 }

    var body: some View {
        NavigationStack {
            // Scrolls only where a large text size, or a long verse, leaves too little room:
            // nothing is cut off.
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // One under the other where they don't fit side by side.
                    WrappingHStack(spacing: 8) {
                        Text("Resaltar")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(themes.theme.secondaryText)
                            .accessibilityAddTraits(.isHeader)
                            .frame(minHeight: words == nil ? nil : 44)
                            .padding(.trailing, 4)
                        if words != nil {
                            choice("Versículo", .verse)
                            choice("Palabras", .words)
                        }
                    }

                    if scope == .words, let words {
                        Text("Toque o deslice sobre las palabras y elija un color.")
                            .font(.footnote)
                            .foregroundStyle(themes.theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        WordPicker(verse: words, picked: Binding { picked } set: { chosenWords = $0 })
                            .onPreferenceChange(HeldWordPlace.self) { heldPlace = $0 }
                    } else {
                        swatches(marked: current) { onPick($0) }
                        actions
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, scope == .words ? 14 : foot)
                .frame(maxWidth: .infinity, alignment: .leading)
                .coordinateSpace(.named(HeldWordPlace.space))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            // Under a verse too long for the panel the colours stay in reach, its words blurring
            // behind them as they do behind the bar. (A fill showed as a strip on Warm Paper.)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if scope == .words, let words { colorsForWords(words) }
            }
            // And the word that was held in sight, for as long as the panel is finding its size.
            .scrollPosition($position)
            .onScrollGeometryChange(for: Room.self) {
                Room(height: $0.containerSize.height, holds: $0.contentSize.height)
            } action: { room = $1 }
            .onChange(of: heldOffset) {
                if scope == .words, chosenWords == nil { position.scrollTo(y: heldOffset) }
            }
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
        // As tall as what it holds, so it covers no more of the page than it has to. (Offered
        // half the screen too, it opened at that with a long verse, its last line cut off.)
        .presentationDetents([.height(panelHeight)])
        .espadaPassagePopoverFrame(
            wide: EspadaAdaptive.opensBeside(wideWindow: wideWindow), height: panelHeight)
    }

    // MARK: - What the colour goes on

    private func choice(_ title: String, _ value: Scope) -> some View {
        let selected = scope == value
        return Button { chosenScope = value } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? themes.theme.onAccent : themes.theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 16)
                .frame(minWidth: 44, minHeight: 44)
                .espadaGlassChoice(Capsule(style: .continuous), selected: selected)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - The verse

    private var actions: some View {
        // Each as wide as its label; one under the other where both don't fit.
        WrappingHStack(spacing: 10) {
            Button {
                onOpenCommentary()
                dismiss()
            } label: {
                Label("Abrir comentario", systemImage: "text.bubble")
            }
            .buttonStyle(.espadaSolid)

            if let onListen {
                Button {
                    onListen()
                    dismiss()
                } label: {
                    Label("Escuchar desde aquí", systemImage: "speaker.wave.2")
                        .font(.body.weight(.semibold))
                        .frame(minHeight: 30)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }

            if current != nil {
                removal("Quitar resaltado") { onPick(nil) }
            }
        }
        .padding(.top, 10)
    }

    // MARK: - Its words

    private func colorsForWords(_ words: MarkableVerse) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            swatches(marked: words.color(of: picked)) { onPickWords($0, picked) }
                .disabled(picked.isEmpty)
            // There as long as the verse has marks, whatever is picked: the panel grew as a finger
            // slid over a marked word, and the words moved on under it.
            if !words.colors.isEmpty {
                removal("Quitar resaltado") { onPickWords(nil, picked) }
                    .disabled(picked.isDisjoint(with: words.colors.keys))
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, foot)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footHeight = $0 }
    }

    // MARK: - Pieces

    private func removal(_ title: String, action: @escaping () -> Void) -> some View {
        Button(role: .destructive) {
            action()
            dismiss()
        } label: {
            Label(title, systemImage: "xmark.circle")
                .font(.body.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(minHeight: 30)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
    }

    private func swatches(marked: HighlightColor?, onPick: @escaping (HighlightColor) -> Void) -> some View {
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
                            if marked == color {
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
                .accessibilityAddTraits(marked == color ? .isSelected : [])
            }
        }
    }
}
