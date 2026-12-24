import SwiftUI

struct CommentaryView: View {
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes

    /// Wide, the pill and the scope chips share one row (with the title, on the Duo held
    /// sideways).
    @StudyHeaderLayoutReader private var headerLayout: StudyHeaderLayout

    var body: some View {
        @Bindable var session = session
        NavigationStack {
            // One container around «Cargando…», the empty state and the list. Hung straight on
            // that if/else, the header was built anew at every reload, and an open module picker
            // closed when the notes arrived.
            VStack(spacing: 0) { content }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) {
                    StudyHeader(layout: headerLayout, title: "Comentarios") {
                        if let banner = session.contextBannerText {
                            ContextBanner(text: banner, strip: false) {
                                session.clearSelection()
                            }
                        }
                    } pill: {
                        ModulePickerMenu(
                            title: "Comentario",
                            kind: .commentary,
                            modules: store.modules(of: .commentary),
                            selectedPath: session.activeCommentaryPath,
                            availability: session.commentaryAvailability
                        ) { path in
                            session.setActiveModule(path: path, kind: .commentary)
                        }
                    } accessory: {
                        EmptyView()
                    } tools: {
                        scopeChip("Versículo", isOn: $session.commentaryVerseScope)
                        scopeChip("Capítulo", isOn: $session.commentaryChapterScope)
                        scopeChip("Libro", isOn: $session.commentaryBookScope)
                        Spacer()
                        Text(session.locationLabel)
                            .font(.caption)
                            .foregroundStyle(themes.theme.secondaryText)
                            // In one row, beside a long commentary name, it shrinks a little
                            // rather than wrap and make the row taller.
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .onChange(of: session.commentaryVerseScope) { _, _ in
                    Task { await session.reloadCommentary() }
                }
                .onChange(of: session.commentaryChapterScope) { _, _ in
                    Task { await session.reloadCommentary() }
                }
                .onChange(of: session.commentaryBookScope) { _, _ in
                    Task { await session.reloadCommentary() }
                }
                .espadaThemedScreen()
                .navigationTitle("Comentarios")
                .navigationBarTitleDisplayMode(.inline)
                // On the Duo held sideways the title stands in the header's row instead.
                .toolbar(headerLayout.titleInRow ? .hidden : .automatic, for: .navigationBar)
                .task(id: "\(session.book)-\(session.chapter)-\(session.verse)-\(session.activeCommentaryPath ?? "")") {
                    // Dedupe inside session if navigation already loaded this key.
                    await session.reloadCommentary()
                }
        }
    }

    private var commentaryScopeSummary: String {
        var parts: [String] = []
        if session.commentaryVerseScope { parts.append("versículo") }
        if session.commentaryChapterScope { parts.append("capítulo") }
        if session.commentaryBookScope { parts.append("libro") }
        if parts.isEmpty { return "Active al menos un alcance (Versículo / Capítulo / Libro)" }
        return "Mostrando comentarios de: " + parts.joined(separator: " · ")
    }

    private func scopeChip(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isOn.wrappedValue ? themes.theme.accentInk : themes.theme.secondaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    (isOn.wrappedValue ? themes.theme.accent.opacity(0.18) : themes.theme.card.opacity(0.7)),
                    in: Capsule()
                )
                .overlay(Capsule().strokeBorder(themes.theme.secondaryText.opacity(0.12), lineWidth: 1))
                .comfortableTaps(sides: 4)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }

    private func explainID(of entry: StudyEntry) -> String {
        "\(session.activeCommentaryPath ?? "")|\(session.book).\(session.chapter)|\(entry.id)"
    }

    private func explainable(_ entry: StudyEntry) -> ExplainableText {
        ExplainableText(entry, book: store.title(of: session.activeCommentaryPath, or: "Comentario"), in: session)
    }

    /// What a note is about, in words: «Versículo 1», «Versículos 1–4», «Capítulo 8», «Libro».
    static func heading(for entry: StudyEntry) -> String {
        let label = entry.label
        if label.hasPrefix("v.") {
            let verses = label.dropFirst(2)
            return (verses.contains("–") ? "Versículos " : "Versículo ") + verses
        }
        if label.hasPrefix("Cap. ") { return "Capítulo " + label.dropFirst(5) }
        return entry.scope == "verse" ? "Pasaje " + label : label
    }

    @ViewBuilder
    private var content: some View {
        if session.isLoadingCommentary {
            ProgressView("Cargando…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if session.commentaryEntries.isEmpty {
            EmptyStateView(
                systemImage: "text.bubble",
                title: "Comentario",
                message: session.commentaryError
                    ?? "Los comentarios siguen el pasaje: toque un versículo o una palabra en la Biblia. Active Versículo / Capítulo / Libro arriba para no perder notas del módulo."
            )
        } else {
            List {
                Section {
                    StudyContextCard(
                        locationLabel: session.locationLabel,
                        word: session.lookedUp.word.flatMap {
                            StrongResolve.isPlausibleSpanishGloss($0) ? $0 : nil
                        },
                        wordLabel: session.label(ofWord: session.lookedUp.word),
                        strongCode: session.lookedUp.number,
                        subtitle: commentaryScopeSummary
                    )
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 4, trailing: 12))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                ForEach(session.commentaryEntries) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        ExplainHeading(id: explainID(of: entry), name: Self.heading(for: entry), isBare: entry.isBare, text: { explainable(entry) }) {
                            Text(Self.heading(for: entry))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(themes.theme.secondaryText)
                                .accessibilityAddTraits(.isHeader)
                        }
                        // Tappable Strong numbers + Bible refs inside commentary; a combined
                        // commentary's note is drawn one author at a time, under their title.
                        if entry.long == nil {
                            StudySectionsText(plain: entry.plain, sections: entry.sections)
                                .litByExplanation(explainID(of: entry))
                        }
                    }
                    // A card with room inside, as in Léxicos and Diccionarios.
                    .espadaStudyCardRow(entry.long == nil ? .whole : .top)
                    if let long = entry.long {
                        LongEntryRows(entry: long) { session.openStudyLink($0) }
                            .litByExplanation(explainID(of: entry))
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollContentBackground(.hidden)
            .espadaProMotionScroll()
            .animation(.easeInOut(duration: 0.18), value: themes.bodyFontSize)
        }
    }
}
