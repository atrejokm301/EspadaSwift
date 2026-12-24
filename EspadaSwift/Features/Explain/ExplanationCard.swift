import EspadaGemma
import SwiftUI

/// What «Explicar» opens over an entry's text: its main ideas in simple words, each with the phrase
/// of the book it comes from.
struct ExplanationCard: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let explainer: Explainer
    let id: String
    let card: Explainer.Card

    private var theme: AppTheme { themes.theme }
    private var answer: Explainer.Answer? { card.question.flatMap { explainer.answers[$0.asked] } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if saysWhoWrites {
                // First of all: under it stand words that are not the book's.
                Label("Explicación de una IA · puede equivocarse", systemImage: "lightbulb")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.accentInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if card.questions.count > 1 {
                ExplainPartPicker(card: card) { part in
                    withAnimation(.explaining(reduceMotion)) { explainer.show(part: part, of: id) }
                }
            }
            switch answer {
            case .whole(let lines),
                 .writing(let lines) where !lines.isEmpty:
                self.lines(lines)
                if case .whole = answer {
                    Text("Toque una línea para ver de qué frase del libro sale.")
                        .font(.footnote)
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ProgressView()
                        .accessibilityLabel("Escribiendo más")
                }
            case .problem(let problem):
                self.problem(problem)
            default:
                if explainer.isReady {
                    ExplainWait(isFirst: !explainer.isPrepared, isWritten: answer != nil, visit: explainer.visit)
                } else {
                    ExplainModelOffer(explainer: explainer)
                }
            }
        }
        .padding(ReadingMetrics.cardPadding(fontSize: themes.bodyFontSize))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
                .fill(theme.accent.opacity(0.10))
                .strokeBorder(theme.accent.opacity(0.28), lineWidth: 1)
        }
        .animation(.explaining(reduceMotion), value: answer)
        .onChange(of: answer) { _, now in
            switch now {
            case .whole: AccessibilityNotification.Announcement("Explicación lista").post()
            case .problem(let problem): AccessibilityNotification.Announcement(problem.message).post()
            case .writing, nil: break
            }
        }
        // When it comes on the screen; and again when the app is back in front, the model has come or
        // Rodrigo is done.
        .task(id: Asked(what: card.question?.asked, visit: explainer.visit, isVoiceInTheWay: explainer.voiceIsInTheWay())) {
            if let question = card.question { await explainer.explain(question) }
        }
    }

    private struct Asked: Hashable {
        let what: String?
        let visit: Int
        let isVoiceInTheWay: Bool
    }

    /// Not over the offer of the model, which says it itself, nor over a problem.
    private var saysWhoWrites: Bool {
        switch answer {
        case .whole, .writing: true
        case .problem: false
        case nil: explainer.isReady
        }
    }

    private func lines(_ lines: [ExplainedLine]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines, id: \.phrase) { line in
                let isTouched = card.touched == line
                Button {
                    withAnimation(.explaining(reduceMotion)) { explainer.touch(line, in: id) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("•")
                            .foregroundStyle(theme.accentInk)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 6) {
                            // (In a narrow column a long word in big letters is wider than the line.)
                            Text(themes.bodyFontSize < 24 ? line.meaning : line.meaning.withSyllables())
                                .foregroundStyle(theme.primaryText)
                                .accessibilityLabel(line.meaning)
                            if isTouched {
                                Text(quote(line.phrase))
                                    .font(themes.footnoteFont)
                                    .foregroundStyle(theme.primaryText)
                                    .transition(.opacity)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(theme.accentInk)
                            .rotationEffect(.degrees(isTouched ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .font(themes.bodyFont)
                    .multilineTextAlignment(.leading)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    // (In a `List` it was given those 44 and no more, however long the line.)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(isTouched ? "" : "Muestra de qué frase del libro sale")
                .accessibilityAddTraits(isTouched ? .isSelected : [])
                .transition(.opacity)
            }
        }
    }

    /// The book's words, lit as they are in the text below.
    private func quote(_ phrase: String) -> AttributedString {
        var quote = AttributedString(phrase.hasPrefix("«") ? phrase : "«\(phrase)»")
        quote.backgroundColor = theme.litFill
        return quote
    }

    @ViewBuilder
    private func problem(_ problem: Explainer.Problem) -> some View {
        Label(problem.message, systemImage: "exclamationmark.circle")
            .font(.subheadline)
            .foregroundStyle(theme.primaryText)
            .fixedSize(horizontal: false, vertical: true)
        if let question = card.question, let way = problem.wayOut {
            Button(way) { explainer.again(question, stopsReading: problem == .voiceIsReading) }
                .buttonStyle(.espadaSolid)
        }
    }
}

extension String {
    /// Where its long words may break, between two syllables: there they get a hyphen when the line
    /// is too short for them, and nothing is seen when it is not. Without it they break anywhere.
    func withSyllables(from letters: Int = 12) -> String {
        let spanish = Locale(identifier: "es") as CFLocale
        guard CFStringIsHyphenationAvailableForLocale(spanish) else { return self }
        let text = NSMutableString(string: self), whole = self as CFString
        (self as NSString).enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byWords, .reverse]) { _, word, _, _ in
            guard word.length >= letters else { return }
            let range = CFRange(location: word.location, length: word.length)
            var end = NSMaxRange(word)
            while true {
                let place = CFStringGetHyphenationLocationBeforeIndex(whole, end, range, 0, spanish, nil)
                guard place > word.location, place < end else { return }
                text.insert("\u{AD}", at: place)
                end = place
            }
        }
        return text as String
    }
}

extension Explainer.Problem {
    var message: String {
        switch self {
        case .voiceIsReading: "Rodrigo tiene abierta una lectura, y en la memoria no caben los dos a la vez. La explicación aparecerá cuando termine."
        case .tooLittleMemory: "No hay memoria libre para explicar. Cierre otras apps e inténtelo de nuevo."
        case .tooLittleRoom: "Este dispositivo no le da a Espada la memoria que necesita el modelo."
        case .tooLittleSpace: "Para preparar el modelo hacen falta \(Explainer.size(GemmaModel.prepared)) libres en este dispositivo."
        case .cannotOpen: "El modelo no se pudo abrir. Si vuelve a pasar, bórrelo en Módulos y descárguelo otra vez."
        case .stuck: "El modelo dejó de responder. Cierre Espada del todo y vuelva a abrirla."
        case .broke: "La explicación se interrumpió."
        case .nothingSure: "No salió ninguna explicación que se apoye en las palabras del libro. El texto original está aquí abajo."
        }
    }

    /// The button that may solve it.
    var wayOut: String? {
        switch self {
        case .voiceIsReading: "Detener la lectura y explicar"
        case .tooLittleMemory, .tooLittleSpace, .cannotOpen, .broke: "Intentarlo de nuevo"
        case .tooLittleRoom, .stuck, .nothingSure: nil
        }
    }
}

/// Until the first line is there.
private struct ExplainWait: View {
    @Environment(ThemeManager.self) private var themes
    let isFirst: Bool
    /// Its turn has come: others may be before it.
    let isWritten: Bool
    /// The app came back: it is begun again.
    let visit: Int
    @State private var isSlow = false

    private struct Turn: Equatable {
        let isWritten: Bool
        let visit: Int
    }

    private var text: String {
        isSlow ? "Está tardando más de lo normal. Si no termina, cierre Espada del todo y vuelva a abrirla."
            : isFirst ? "Preparando el modelo. La primera vez puede tardar medio minuto…" : "Preparando la explicación…"
    }

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text)
                .font(.subheadline)
                .foregroundStyle(themes.theme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .task {
            // (Said once VoiceOver is done with the button.)
            if (try? await Task.sleep(for: .seconds(1))) != nil { AccessibilityNotification.Announcement(text).post() }
        }
        .task(id: Turn(isWritten: isWritten, visit: visit)) {
            isSlow = false
            guard isWritten, (try? await Task.sleep(for: .seconds(90))) != nil else { return }
            isSlow = true
            AccessibilityNotification.Announcement(text).post()
        }
    }
}

/// Which part of a long text is explained: one back, one on, or any of them from a list.
private struct ExplainPartPicker: View {
    @Environment(ThemeManager.self) private var themes
    let card: Explainer.Card
    let show: (Int) -> Void

    private var title: String { card.question?.title ?? "" }

    var body: some View {
        HStack(spacing: 8) {
            step("chevron.backward", "Parte anterior", to: card.part - 1)
            Menu {
                Picker("Parte", selection: Binding { card.part } set: { show($0) }) {
                    ForEach(card.questions.indices, id: \.self) { Text(name(of: $0)) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text((title.isEmpty ? "Parte " : "\(title) · ") + "\(card.part + 1) de \(card.questions.count)")
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(themes.theme.accentInk)
                .padding(.horizontal, 16)
                .frame(minHeight: 34)
                .background(themes.theme.accent.opacity(0.14), in: Capsule())
                .comfortableTaps()
            }
            .accessibilityLabel("Parte \(card.part + 1) de \(card.questions.count)" + (title.isEmpty ? "" : ", \(title)"))
            .accessibilityHint("Elige otra parte")
            step("chevron.forward", "Parte siguiente", to: card.part + 1)
        }
    }

    private func step(_ symbol: String, _ label: String, to part: Int) -> some View {
        let isThere = card.questions.indices.contains(part)
        return Button { show(part) } label: {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .fitsFixedCircle()
                .foregroundStyle(themes.theme.accentInk.opacity(isThere ? 1 : 0.35))
                .frame(width: 34, height: 34)
                .background(themes.theme.accent.opacity(isThere ? 0.14 : 0.06), in: Circle())
                .comfortableTaps(square: true)
        }
        .buttonStyle(.plain)
        .disabled(!isThere)
        .accessibilityLabel(label)
    }

    /// «3. Vine», or how a part without a title begins.
    private func name(of part: Int) -> String {
        let question = card.questions[part]
        let beginning = question.text.prefix(48).split(whereSeparator: \.isWhitespace).dropLast().joined(separator: " ") + "…"
        return "\(part + 1). \(question.title.isEmpty ? beginning : question.title)"
    }
}
