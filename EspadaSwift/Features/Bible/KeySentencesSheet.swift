#if ESPADA_BETA
import SwiftUI

struct KeySentenceTarget: Identifiable, Hashable {
    let book: Int
    let chapter: Int
    let verse: Int
    var id: String { "\(book)-\(chapter)-\(verse)" }
}

/// The key sentences of each installed commentary for one verse, in the commentary's own words.
struct KeySentencesSheet: View {
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let target: KeySentenceTarget
    /// A tapped reference closes this sheet first: the app's study popup lives at its root.
    let onLink: (StudyLink) -> Void

    @State private var model = KeySentencesModel()
    @State private var verseText = ""
    @State private var expanded: Set<String> = []

    private var reference: String {
        BibleBooks.reference(book: target.book, chapter: target.chapter, verse: target.verse)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    verseHeader
                    content
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .espadaThemedScreen()
            .navigationTitle("Frases clave")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .task(id: target.id) {
                await load()
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var verseHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(reference)
                .font(themes.headlineFont)
                .foregroundStyle(themes.theme.primaryText)
                .accessibilityAddTraits(.isHeader)
            if !verseText.isEmpty {
                Text(verbatim: verseText)
                    .font(themes.bodyFont)
                    .foregroundStyle(themes.theme.secondaryText)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                Text("Leyendo comentarios…")
                    .font(themes.captionFont)
                    .foregroundStyle(themes.theme.secondaryText)
            }
            .frame(maxWidth: .infinity, minHeight: 88)
        case .empty:
            ContentUnavailableView(
                "Sin notas",
                systemImage: "text.bubble",
                description: Text(verbatim: emptyMessage)
            )
        case .unreadable:
            ContentUnavailableView(
                "No se pudo leer",
                systemImage: "exclamationmark.triangle",
                description: Text("No se pudieron abrir los comentarios instalados.")
            )
        case .ready:
            ForEach(model.cards) { card in
                noteCard(card)
            }
            if model.unreadableCommentaries > 0 {
                footnote("\(model.unreadableCommentaries) comentario(s) no se pudieron leer.")
            }
            footnote("Selección hecha en este dispositivo. Las frases son del comentario; la IA no escribe texto.")
        }
    }

    private var emptyMessage: String {
        if !model.searchedAllCommentaries {
            return "Los primeros \(KeySentences.maximumCommentariesRead) comentarios no tienen notas para este versículo."
        }
        if model.unreadableCommentaries > 0 {
            return "Los comentarios que se pudieron leer no tienen notas para este versículo."
        }
        return "Sus comentarios no tienen notas para este versículo."
    }

    private func noteCard(_ card: KeySentencesModel.Card) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(card.note.commentary)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(themes.theme.accent)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(card.note.label)
                    .font(.caption2)
                    .foregroundStyle(themes.theme.secondaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(themes.theme.background.opacity(0.7), in: Capsule())
            }
            outcome(card)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themes.theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func outcome(_ card: KeySentencesModel.Card) -> some View {
        switch card.outcome {
        case .pending:
            HStack(spacing: 8) {
                ProgressView()
                Text("Buscando frases clave…")
                    .font(themes.captionFont)
                    .foregroundStyle(themes.theme.secondaryText)
            }
            .frame(minHeight: 44)
        case .whole(let reason):
            if reason == .severalViews {
                footnote("Esta nota presenta varias posturas, por eso se muestra completa.")
            } else if reason == .sections {
                footnote("Esta nota está dividida en secciones, por eso se muestra completa.")
            }
            fullNote(card.note)
        case .picked(let ranges):
            ForEach(Array(ranges.enumerated()), id: \.offset) { _, range in
                HStack(alignment: .top, spacing: 12) {
                    Capsule()
                        .fill(themes.theme.accent)
                        .frame(width: 4)
                        .accessibilityHidden(true)
                    linked(String(card.note.plain[range]))
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            expandableNote(card.note)
        case .noDirectMatch:
            footnote("Sin frases destacadas. Esta es la nota completa.")
            fullNote(card.note)
        case .failed:
            footnote("No se pudieron elegir frases. Esta es la nota completa.")
            fullNote(card.note)
        }
    }

    @ViewBuilder
    private func expandableNote(_ note: KeySentenceNote) -> some View {
        let isOpen = expanded.contains(note.id)
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                if isOpen {
                    expanded.remove(note.id)
                } else {
                    expanded.insert(note.id)
                }
            }
        } label: {
            Label(
                isOpen ? "Ocultar nota" : "Ver nota completa",
                systemImage: isOpen ? "chevron.up" : "chevron.down"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(themes.theme.primaryText)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(themes.theme.background.opacity(0.7), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        if isOpen {
            fullNote(note)
                .transition(.opacity)
        }
    }

    private func fullNote(_ note: KeySentenceNote) -> some View {
        KeyNoteFullText(note: note, onLink: onLink)
    }

    private func linked(_ text: String) -> some View {
        LinkableStudyText(plain: text) { link in
            onLink(link)
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(verbatim: text)
            .font(themes.footnoteFont)
            .foregroundStyle(themes.theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func load() async {
        let rows = try? await session.loadVersePeek(
            book: target.book, chapter: target.chapter,
            verse: target.verse, verseEnd: target.verse
        )
        guard !Task.isCancelled else { return }
        verseText = rows?.first?.plain ?? ""
        let search = await KeySentencesModel.loadNotes(
            store: store,
            activePath: session.activeCommentaryPath,
            book: target.book, chapter: target.chapter, verse: target.verse
        )
        guard !Task.isCancelled else { return }
        await model.run(
            reference: reference,
            verse: verseText,
            search: search,
            picker: OnDeviceKeySentencePicker()
        )
    }
}
#endif
