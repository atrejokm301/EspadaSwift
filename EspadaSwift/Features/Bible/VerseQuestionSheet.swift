#if ESPADA_BETA
import SwiftUI

/// A note's full text with tappable references, cut at its section titles when it has them.
struct KeyNoteFullText: View {
    @Environment(ThemeManager.self) private var themes

    let note: KeySentenceNote
    let onLink: (StudyLink) -> Void

    var body: some View {
        if note.sections.isEmpty {
            LinkableStudyText(plain: note.plain, onLink: onLink)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(note.sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 8) {
                        if !section.title.isEmpty {
                            Text(section.title.uppercased())
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(themes.theme.accent)
                                .accessibilityAddTraits(.isHeader)
                        }
                        if !section.plain.isEmpty {
                            LinkableStudyText(plain: section.plain, onLink: onLink)
                        }
                    }
                }
            }
        }
    }
}

/// «Ver nota completa», opening the note in place.
private struct ExpandableKeyNote: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let note: KeySentenceNote
    let onLink: (StudyLink) -> Void

    @State private var isOpen = false

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                isOpen.toggle()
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
            KeyNoteFullText(note: note, onLink: onLink)
                .transition(.opacity)
        }
    }
}

/// Ask about the marked verses. What appears is always the commentaries' own sentences: the
/// model only chooses among them, so results are titled as related, never as «the answer».
struct VerseQuestionSheet: View {
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes
    @Environment(\.dismiss) private var dismiss

    let selection: [SelectedVerse]
    let model: VerseQuestionModel
    /// A tapped reference closes this sheet first: the app's study popup lives at its root.
    let onLink: (StudyLink) -> Void

    @State private var draft = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    header
                    results
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .espadaThemedScreen()
            .navigationTitle("Preguntar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                inputBar
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear {
            if model.askedSelection != selection {
                model.reset()
            }
            if case .idle = model.phase {
                isTyping = true
            }
        }
        .onDisappear {
            model.cancel()
        }
        .onChange(of: model.phase) { _, phase in
            if case .done = phase {
                AccessibilityNotification.Announcement("Resultados listos").post()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: selection.count == 1 ? "1 versículo" : "\(selection.count) versículos")
                .font(themes.headlineFont)
                .foregroundStyle(themes.theme.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: VerseSelection.summary(of: selection))
                .font(themes.footnoteFont)
                .foregroundStyle(themes.theme.secondaryText)
        }
    }

    @ViewBuilder
    private var results: some View {
        switch model.phase {
        case .idle:
            idleHint
        case .searching:
            askedQuestion
            progress("Buscando en tus comentarios…")
        case .choosing:
            askedQuestion
            progress("Eligiendo las frases más relacionadas…")
        case .done(let answer):
            askedQuestion
            answerView(answer)
        }
    }

    private var idleHint: some View {
        VStack(alignment: .leading, spacing: 12) {
            footnote("Escribe una pregunta sobre estos versículos. Verás frases exactas de tus comentarios, con su autor.")
            Button {
                send("¿Qué significa este pasaje?")
            } label: {
                Text("¿Qué significa este pasaje?")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(themes.theme.primaryText)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(themes.theme.card, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var askedQuestion: some View {
        Text(verbatim: model.question)
            .font(themes.bodyFont.weight(.semibold))
            .foregroundStyle(themes.theme.primaryText)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(verbatim: text)
                .font(themes.captionFont)
                .foregroundStyle(themes.theme.secondaryText)
        }
        .frame(maxWidth: .infinity, minHeight: 88)
    }

    @ViewBuilder
    private func answerView(_ answer: VerseAnswer) -> some View {
        switch answer.kind {
        case .chosen, .allMatches:
            sectionTitle("Lo más relacionado en tus comentarios")
        case .noneChosen:
            notice("No encontré una respuesta directa en estos versículos.")
            if !answer.items.isEmpty {
                sectionTitle("Frases con palabras de tu pregunta")
            }
        case .modelFailed:
            notice("No se pudieron elegir las frases. Estas son las que más coinciden con tu pregunta.")
        case .noSharedWords:
            ContentUnavailableView(
                "Sin coincidencias",
                systemImage: "magnifyingglass",
                description: Text("Ninguna nota de estos versículos menciona esas palabras. Prueba con otras palabras o selecciona más versículos.")
            )
        case .noNotes:
            ContentUnavailableView(
                "Sin notas",
                systemImage: "text.bubble",
                description: Text(verbatim: noNotesMessage(answer))
            )
        case .unreadable:
            ContentUnavailableView(
                "No se pudo leer",
                systemImage: "exclamationmark.triangle",
                description: Text("No se pudieron abrir los comentarios instalados.")
            )
        }

        ForEach(answer.items) { item in
            answerCard(item)
        }

        if !answer.wholeNotes.isEmpty {
            sectionTitle("Notas relacionadas")
            footnote("Tienen listas o varias secciones, así que se leen completas.")
            ForEach(answer.wholeNotes) { note in
                VStack(alignment: .leading, spacing: 12) {
                    noteHeader(note)
                    ExpandableKeyNote(note: note, onLink: onLink)
                }
                .noteCard(themes.theme.card)
            }
        }

        if !answer.readEveryNote {
            footnote("Estos versículos tienen demasiadas notas: se buscó solo en una parte. Selecciona menos versículos para cubrirlas todas.")
        }
        if !answer.readEveryCommentary, answer.kind != .noNotes {
            footnote("Se buscó en tus primeros \(KeySentences.maximumCommentariesRead) comentarios.")
        }
        if answer.unreadableCommentaries > 0, answer.kind != .noNotes, answer.kind != .unreadable {
            footnote("\(answer.unreadableCommentaries) comentario(s) no se pudieron leer.")
        }
        if !answer.items.isEmpty || !answer.wholeNotes.isEmpty {
            footnote("Selección hecha en este dispositivo. Las frases son de tus comentarios; la IA no escribe texto. Confírmalo en la nota completa.")
        }
    }

    private func noNotesMessage(_ answer: VerseAnswer) -> String {
        if !answer.readEveryCommentary {
            return "Tus primeros \(KeySentences.maximumCommentariesRead) comentarios no tienen notas para estos versículos."
        }
        if answer.unreadableCommentaries > 0 {
            return "Los comentarios que se pudieron leer no tienen notas para estos versículos."
        }
        return "Tus comentarios no tienen notas para estos versículos."
    }

    private func answerCard(_ item: VerseAnswerItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            noteHeader(item.note)
            HStack(alignment: .top, spacing: 12) {
                Capsule()
                    .fill(themes.theme.accent)
                    .frame(width: 4)
                    .accessibilityHidden(true)
                LinkableStudyText(plain: item.text, onLink: onLink)
            }
            .fixedSize(horizontal: false, vertical: true)
            if item.range != nil {
                ExpandableKeyNote(note: item.note, onLink: onLink)
            }
        }
        .noteCard(themes.theme.card)
    }

    private func noteHeader(_ note: KeySentenceNote) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: note.commentary)
                .font(.caption.weight(.bold))
                .foregroundStyle(themes.theme.accent)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Text(verbatim: note.label)
                .font(.caption2)
                .foregroundStyle(themes.theme.secondaryText)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(themes.theme.background.opacity(0.7), in: Capsule())
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(themes.theme.primaryText)
            .accessibilityAddTraits(.isHeader)
    }

    private func notice(_ text: String) -> some View {
        Text(verbatim: text)
            .font(themes.bodyFont)
            .foregroundStyle(themes.theme.primaryText)
            .fixedSize(horizontal: false, vertical: true)
            .noteCard(themes.theme.card)
    }

    private func footnote(_ text: String) -> some View {
        Text(verbatim: text)
            .font(themes.footnoteFont)
            .foregroundStyle(themes.theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var canSend: Bool {
        !VerseQuestionSearch.cleanedQuestion(draft).isEmpty
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Escribe tu pregunta…", text: $draft, axis: .vertical)
                .lineLimit(1...3)
                .focused($isTyping)
                .submitLabel(.send)
                .font(.body)
                .foregroundStyle(themes.theme.primaryText)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(themes.theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .onChange(of: draft) { old, text in
                    // On a multi-line field the send key arrives as a line break.
                    guard text.contains("\n") else { return }
                    if VerseQuestionSearch.isSendKey(old: old, new: text) {
                        draft = old
                        if !model.isWorking {
                            send(old)
                        }
                    } else {
                        draft = text.replacingOccurrences(of: "\n", with: " ")
                    }
                }

            Button {
                submit()
            } label: {
                Image(systemName: model.isWorking ? "stop.fill" : "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(themes.theme.background)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(themes.theme.primaryText))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!model.isWorking && !canSend)
            .opacity(!model.isWorking && !canSend ? 0.4 : 1)
            .accessibilityLabel(model.isWorking ? "Detener búsqueda" : "Enviar pregunta")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background {
            EspadaGlassBackground(style: .chrome)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func submit() {
        if model.isWorking {
            model.cancel()
        } else {
            send(draft)
        }
    }

    private func send(_ question: String) {
        guard !VerseQuestionSearch.cleanedQuestion(question).isEmpty else { return }
        let verses = selection
        let biblePath = session.activeBiblePath
        let commentaryPath = session.activeCommentaryPath
        let store = store
        draft = ""
        isTyping = false
        model.start(
            question: question,
            selection: verses,
            load: {
                let search = await VerseQuestionModel.loadNotes(
                    store: store, activePath: commentaryPath, selection: verses
                )
                let text = await VerseQuestionModel.loadVerseText(
                    store: store, biblePath: biblePath, selection: verses
                )
                return (search, text)
            },
            picker: OnDeviceKeySentencePicker()
        )
    }
}

private extension View {
    func noteCard(_ fill: Color) -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
#endif
