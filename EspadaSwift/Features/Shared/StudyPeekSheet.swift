import EspadaGemma
import SwiftUI

/// Popup shown when the user taps a Strong number or Bible reference
/// inside dictionary / lexicon / commentary text.
struct StudyPeekSheet: View {
    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes
    @Environment(\.dismiss) private var dismiss

    let peek: StudyPeek

    var body: some View {
        NavigationStack {
            StudyPeekView(peek: peek, onLink: { session.openStudyLink($0) }, onLeave: { dismiss() })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cerrar") { dismiss() }
                            .fontWeight(.medium)
                            .foregroundStyle(themes.theme.accentInk)
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// What a Strong number or a Bible reference stands for, and the way to it: in a sheet of its own
/// (`StudyPeekSheet`), or inside the cross references (`CrossReferenceSheet`).
struct StudyPeekView: View {
    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes

    let peek: StudyPeek
    /// A link inside what is shown.
    let onLink: (StudyLink) -> Void
    /// The reader went to the passage or the entry: what this stands in closes.
    let onLeave: () -> Void

    @State private var verseRows: [VerseRow] = []
    @State private var strongEntry: DictEntry?
    @State private var error: String?
    @State private var isLoading = true

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Cargando…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                ContentUnavailableView("Sin datos", systemImage: "exclamationmark.triangle", description: Text(error))
            } else {
                content
            }
        }
        .espadaThemedScreen()
        .navigationTitle(peek.title)
        .navigationBarTitleDisplayMode(.inline)
        .espadaPanelBarStays()
        .safeAreaInset(edge: .bottom) {
            actionBar
        }
        .task(id: peek.id) {
            await load()
        }
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch peek {
                case .verse(let book, let chapter, let verse, let verseEnd):
                    Text(label(book: book, chapter: chapter, verse: verse, end: verseEnd))
                        .font(themes.headlineFont)
                        .foregroundStyle(themes.theme.primaryText)
                    if verseRows.isEmpty {
                        Text("No hay texto en la Biblia activa para este pasaje.")
                            .font(themes.bodyFont)
                            .foregroundStyle(themes.theme.secondaryText)
                    } else {
                        ForEach(verseRows) { row in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(row.verse)")
                                    .font(themes.footnoteFont.weight(.bold))
                                    .foregroundStyle(themes.theme.secondaryText)
                                    .frame(width: 28, alignment: .trailing)
                                // The verse alone: a peek shows no section headings.
                                RedLetterText(raw: row.body, plainFallback: row.plain, rtfCell: row.bodyIsRTF)
                            }
                        }
                    }
                    if let bible = session.activeBibleTitle {
                        Text("Biblia: \(bible)")
                            .font(themes.footnoteFont)
                            .foregroundStyle(themes.theme.secondaryText)
                    }

                case .strong(let code):
                    // The word beside its number, as over an entry opened from the index: half the
                    // screen ends above the definition, which begins with it.
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(code)
                            .font(themes.titleFont)
                            .foregroundStyle(themes.theme.accentInk)
                        if let word = strongEntry?.originalScript, !word.isEmpty {
                            Text(word)
                                .font(BiblicalScriptFont.body(size: themes.bodyFontSize + 6))
                                .foregroundStyle(themes.theme.primaryText)
                        }
                    }
                    if let sound = strongEntry?.pronunciation, !sound.isEmpty {
                        Text(sound)
                            .font(.system(size: max(15, themes.bodyFontSize - 1), weight: .semibold, design: .serif))
                            .italic()
                            .foregroundStyle(themes.theme.secondaryText)
                            .accessibilityLabel("Pronunciación: \(sound)")
                    }
                    // The number's Spanish, also when the lexicon in use has no entry for it.
                    StrongRenderingsRow(code: code, currentLexiconPath: session.activeLexiconPath)
                    if let entry = strongEntry {
                        if TaggedTwin.normalize(entry.topic) != TaggedTwin.normalize(code) {
                            Text(entry.topic)
                                .font(themes.headlineFont)
                                .foregroundStyle(themes.theme.primaryText)
                        }
                        Divider().overlay(themes.theme.hairline)
                        // Nested links inside the popup definition
                        LinkableEntryText(plain: entry.plain, long: entry.long, onLink: onLink)
                            .environment(\.entryStrong, code)
                    } else {
                        Text("No hay entrada de léxico para \(code) con el módulo actual. Elija un léxico Strong en el menú (punto verde).")
                            .font(themes.bodyFont)
                            .foregroundStyle(themes.theme.secondaryText)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            switch peek {
            case .verse(let book, let chapter, let verse, _):
                Button {
                    session.goTo(book: book, chapter: chapter, verse: verse)
                    session.focusedTab = .bible
                    session.focusToken = UUID()
                    onLeave()
                } label: {
                    Label("Ir al pasaje", systemImage: "book.fill")
                }
                .buttonStyle(.espadaSolid)

            case .strong(let code):
                Button {
                    session.tapStrong(code)
                    onLeave()
                } label: {
                    Label("Abrir en Léxico", systemImage: "globe.europe.africa")
                }
                .buttonStyle(.espadaSolid)
            }
        }
        // As wide as its words, in line with the text above it.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background {
            // To the panel's edges: on the closed Duo it ended in a line at the column kept clear.
            EspadaGlassBackground(style: .chrome)
                .ignoresSafeArea(edges: [.bottom, .horizontal])
        }
    }

    private func label(book: Int, chapter: Int, verse: Int, end: Int?) -> String {
        if let end, end != verse {
            return "\(BibleBooks.reference(book: book, chapter: chapter, verse: verse))-\(end)"
        }
        return BibleBooks.reference(book: book, chapter: chapter, verse: verse)
    }

    @MainActor
    private func load() async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        switch peek {
        case .verse(let book, let chapter, let verse, let verseEnd):
            let end = verseEnd ?? verse
            do {
                verseRows = try await session.loadVersePeek(
                    book: book, chapter: chapter, verse: verse, verseEnd: end
                )
            } catch {
                self.error = error.localizedDescription
            }
        case .strong(let code):
            do {
                strongEntry = try await session.loadStrongPeek(code: code)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// What the study popup is showing.
enum StudyPeek: Identifiable, Hashable {
    case verse(book: Int, chapter: Int, verse: Int, verseEnd: Int?)
    case strong(String)

    var id: String {
        switch self {
        case .verse(let b, let c, let v, let e):
            return "v-\(b)-\(c)-\(v)-\(e ?? v)"
        case .strong(let code):
            return "s-\(code)"
        }
    }

    var title: String {
        switch self {
        case .verse: return "Pasaje"
        case .strong: return "Strong"
        }
    }

    init(link: StudyLink) {
        switch link {
        case .strong(let code):
            self = .strong(code)
        case .verse(let book, let chapter, let verse, let verseEnd):
            self = .verse(book: book, chapter: chapter, verse: verse, verseEnd: verseEnd)
        }
    }
}

extension EnvironmentValues {
    /// The Strong number whose entry this is, for the Hebrew and Greek words in it.
    @Entry var entryStrong: String?
}

/// Study text with tappable Strong numbers and Bible references.
/// Latin uses the selected reading font; Hebrew/Greek → Libertinus Serif only.
struct LinkableStudyText: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(ModuleStore.self) private var store
    @Environment(\.litPhrase) private var litPhrase
    let plain: String
    var onLink: (StudyLink) -> Void
    @Environment(\.entryStrong) private var entryStrong

    var body: some View {
        Text(displayAttributed)
            .textSelection(.enabled)
            .readingDirection(of: [plain])
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.openURL, OpenURLAction { url in
                if let link = StudyLink.from(url: url) {
                    onLink(link)
                    return .handled
                }
                return .systemAction
            })
            .animation(.easeInOut(duration: 0.18), value: themes.bodyFontSize)
            .animation(.easeInOut(duration: 0.18), value: themes.readingFontFamily)
    }

    private var displayAttributed: AttributedString {
        var linked = StudyLinkParser.attributed(
            plain,
            bodyColor: themes.theme.primaryText,
            linkColor: themes.theme.accentInk,
            // Hebrew/Greek printed inside a definition becomes tappable wherever the
            // form index can name a Strong's code for it.
            scriptResolver: { store.strong(forOriginalForm: $0, printed: $1, entry: $2 ? entryStrong : nil) }
        )
        // References are rewritten in the app's language, so the fonts are laid over the
        // text actually shown, not the module's original.
        let shown = String(linked.characters)
        if let litPhrase {
            for range in PhraseFinder(shown).ranges(of: litPhrase) {
                guard let range = Range(NSRange(range, in: shown), in: linked) else { continue }
                linked[range].backgroundColor = themes.theme.litFill
            }
        }
        return ScriptText.applyScriptFonts(
            to: linked,
            source: shown,
            size: themes.bodyFontSize,
            latinFamily: themes.readingFontFamily
        )
    }
}
