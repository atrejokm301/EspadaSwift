import SwiftUI

/// The «ES» line: how the Reina-Valera renders a Strong's number, according to the Spanish
/// Strong's dictionary named beside it (Strong °, STRONGes, Strong SPA…) — whatever lexicon is
/// in use. It is the only Spanish there is for a number typed by hand, tapped inside a
/// definition or opened from the Índice. Port of the Mac's «ES» row (2026-11-18).
///
/// The row owns its lookup and never writes to the study session.
struct StrongRenderingsRow<Fallback: View>: View {
    let code: String
    /// The lexicon in use: asked first when it is itself a Spanish Strong's dictionary.
    var currentLexiconPath: String?
    /// The words, original word and pronunciation once read (nil: none). For the Léxico card.
    var onResolved: ((StrongRenderings.Gloss?) -> Void)?
    /// Drawn instead of the row when the library has no Spanish Strong's dictionary — and,
    /// with `fallbackWhenNoList`, when the dictionaries have no list for this number.
    @ViewBuilder var fallback: () -> Fallback
    /// The Léxico card: the article in use has its own gloss run, which says more than «the
    /// Strong dictionary gives no rendering for this number».
    var fallbackWhenNoList = false

    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes

    private enum Phase: Equatable {
        case pending
        case found(StrongRenderings.Gloss)
        case none
    }

    @State private var phase: Phase = .pending
    /// The code `phase` answers, so a new number never shows the previous one's words.
    @State private var answeredCode = ""

    private var sources: [ModuleInfo] {
        StrongRenderings.sources(among: store.modules(of: .lexicon), current: currentLexiconPath)
    }

    var body: some View {
        let sources = sources
        if sources.isEmpty {
            fallback()
        } else {
            Group {
                if fallbackWhenNoList, shown == .none {
                    fallback()
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        caption
                        words
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityText)
                }
            }
            .task(id: "\(code)|\(sources.map(\.path).joined(separator: "|"))") {
                await load(sources)
            }
        }
    }

    /// What to draw: the answer when it is this number's, «searching» until then (a new
    /// number never shows the previous one's words, not even for a frame).
    private var shown: Phase {
        answeredCode == (StrongRenderings.code(code) ?? code) ? phase : .pending
    }

    private var caption: some View {
        var text = Text("TRADUCCIÓN EN RV1960")
        if case .found(let gloss) = shown, !gloss.source.isEmpty {
            text = text + Text(" · \(gloss.source)")
        }
        return text
            .font(.caption2.weight(.bold))
            .foregroundStyle(themes.theme.secondaryText)
    }

    @ViewBuilder
    private var words: some View {
        switch shown {
        case .pending:
            note("Buscando la traducción…")
        case .found(let gloss):
            // One wrapping line of text, not chips: the list can repeat an item («-o … -o»)
            // and run to 300 characters.
            Text(gloss.spanish)
                .font(themes.footnoteFont.weight(.semibold))
                .foregroundStyle(themes.theme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        case .none:
            note("(el Diccionario Strong no da traducción para este número)")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(themes.footnoteFont)
            .italic()
            .foregroundStyle(themes.theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var accessibilityText: String {
        switch shown {
        case .pending:
            return "Traducción en la Reina-Valera: buscando"
        case .found(let gloss):
            let source = gloss.source.isEmpty ? "" : " según \(gloss.source)"
            return "Traducción en la Reina-Valera\(source): \(gloss.spanish)"
        case .none:
            return "El Diccionario Strong no da traducción para este número"
        }
    }

    private func load(_ sources: [ModuleInfo]) async {
        let asked = StrongRenderings.code(code) ?? code
        // A read that failed outright is shown as «no list» and asked again next time.
        let gloss = try? await store.strongRenderingsAsync(code: code, sources: sources)
        guard !Task.isCancelled else { return }
        phase = gloss.map(Phase.found) ?? .none
        answeredCode = asked
        onResolved?(gloss)
    }
}

extension StrongRenderingsRow where Fallback == StrongRenderingsNoSourceNote {
    /// With no Spanish Strong's dictionary installed, says so (as the Mac does).
    init(code: String, currentLexiconPath: String? = nil, onResolved: ((StrongRenderings.Gloss?) -> Void)? = nil) {
        self.init(code: code, currentLexiconPath: currentLexiconPath, onResolved: onResolved) {
            StrongRenderingsNoSourceNote()
        }
    }
}

/// «Install a Spanish Strong's dictionary» — the row when there is nothing to ask.
struct StrongRenderingsNoSourceNote: View {
    @Environment(ThemeManager.self) private var themes

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("TRADUCCIÓN EN RV1960")
                .font(.caption2.weight(.bold))
                .foregroundStyle(themes.theme.secondaryText)
            Text("(instale un Diccionario Strong en español para ver la traducción)")
                .font(themes.footnoteFont)
                .italic()
                .foregroundStyle(themes.theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
