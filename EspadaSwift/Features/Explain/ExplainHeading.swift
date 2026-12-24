import EspadaGemma
import SwiftUI

extension EnvironmentValues {
    /// Lit in the study texts inside: the phrase of the line that was touched in their explanation.
    @Entry var litPhrase: String?
}

extension View {
    /// The text of the entry whose explanation is asked for with this `id` (`ExplainHeading`).
    func litByExplanation(_ id: String) -> some View { modifier(LitByExplanation(id: id)) }
}

private struct LitByExplanation: ViewModifier {
    @Environment(Explainer.self) private var explainer: Explainer?
    let id: String

    func body(content: Content) -> some View {
        content.environment(\.litPhrase, explainer?.cards[id]?.touched?.phrase)
    }
}

extension Animation {
    /// How an explanation opens and grows; at once for who wants less motion.
    static func explaining(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .snappy(duration: 0.3) }
}

/// An entry's heading with «Explicar» beside it, and under it the explanation that this opens.
struct ExplainHeading<Heading: View>: View {
    @Environment(Explainer.self) private var explainer: Explainer?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: String
    /// What is explained, for who hears the buttons one after another.
    let name: String
    /// There is nothing to explain in it.
    let isBare: Bool
    /// Put together when it is asked for.
    let text: () -> ExplainableText
    @ViewBuilder let heading: Heading

    var body: some View {
        if let explainer, Explainer.isSupported, !isBare {
            VStack(alignment: .leading, spacing: 10) {
                EndsOrStack {
                    heading
                    ExplainButton(name: name, isOpen: explainer.isOpen(id)) {
                        withAnimation(.explaining(reduceMotion)) { explainer.toggle(id, text) }
                    }
                }
                if let card = explainer.cards[id] {
                    ExplanationCard(explainer: explainer, id: id, card: card)
                        .padding(.bottom, 8)
                        .transition(.opacity)
                }
            }
            .labelStyle(InlineLabelStyle())
        } else {
            heading
        }
    }
}

/// A label as it stands outside of a `List`: in one, the system gives its icon a column of its own,
/// and a pill as wide as its label lost the word.
private struct InlineLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

private struct ExplainButton: View {
    @Environment(ThemeManager.self) private var themes
    let name: String
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        let theme = themes.theme, word = isOpen ? "Cerrar" : "Explicar"
        Button(action: action) {
            Label(word, systemImage: isOpen ? "xmark" : "lightbulb")
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(theme.accentInk)
                .padding(.horizontal, 16)
                .frame(minHeight: 34)
                .background(theme.accent.opacity(0.14), in: Capsule())
                .comfortableTaps(sides: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOpen ? "Cerrar la explicación, \(name)" : "Explicar, \(name)")
        .accessibilityInputLabels([word])
        .accessibilityHint(isOpen ? "" : "Dice sus ideas principales en palabras sencillas")
    }
}
