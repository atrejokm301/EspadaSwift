import SwiftUI

/// Cross-references for the current verse from TSK-style modules.
/// Opened from the Bible control bar (next to recent verses), not the tab dock: beside its button
/// on the iPhone Duo's inner display, as a sheet elsewhere (`CrossReferenceMenuButton`).
struct CrossReferenceSheet: View {
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.espadaWideWindow) private var wideWindow

    /// The references opened from the list, one over the other. They open in here, with the list
    /// a step back: in a sheet of their own they took its place, and each one meant opening the
    /// list again.
    @State private var opened: [StudyPeek] = []
    /// As tall as the notes were laid out.
    @State private var notesHeight: CGFloat = 170
    @State private var headerHeight: CGFloat = 52

    private var useWide: Bool {
        EspadaAdaptive.prefersWideChrome(horizontalSizeClass: horizontalSizeClass, wideWindow: wideWindow)
    }

    private var modules: [ModuleInfo] {
        session.crossReferenceModules(from: store)
    }

    /// What the panel beside the button needs: the bar, the row under it and the notes, or the
    /// words that stand in their place; and never less than an opened reference takes.
    private var panelHeight: CGFloat {
        let notes = session.crossReferenceEntries.isEmpty ? 300 : notesHeight
        return max(EspadaAdaptive.panelBar + headerHeight + notes, opened.isEmpty ? 0 : 340)
    }

    var body: some View {
        NavigationStack(path: $opened) {
            VStack(spacing: 0) {
                headerBar
                content
            }
            .espadaThemedScreen()
            .navigationTitle("Referencias cruzadas")
            .navigationBarTitleDisplayMode(.inline)
            .espadaPanelBarStays()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                        .fontWeight(.medium)
                        .foregroundStyle(themes.theme.accentInk)
                }
            }
            .navigationDestination(for: StudyPeek.self) { peek in
                StudyPeekView(peek: peek, onLink: open, onLeave: { dismiss() })
            }
        }
        // On the stack: on the list, it would load again on the way back from a reference.
        .task(id: taskKey) {
            await session.reloadCrossReferences()
        }
        .espadaFrostedSheet()
        .espadaSheetChrome(wide: useWide)
        .espadaPassagePopoverFrame(wide: EspadaAdaptive.opensBeside(wideWindow: wideWindow), height: panelHeight)
    }

    private func open(_ link: StudyLink) {
        opened.append(StudyPeek(link: link))
    }

    private var taskKey: String {
        "\(session.activeCrossReferencePath ?? "")-\(session.book)-\(session.chapter)-\(session.verse)"
    }

    private var headerBar: some View {
        HStack {
            Text(session.locationLabel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(themes.theme.primaryText)
            Spacer(minLength: 8)
            if !modules.isEmpty {
                ModulePickerMenu(
                    title: "Referencias",
                    kind: .commentary,
                    modules: modules,
                    selectedPath: session.activeCrossReferencePath
                ) { path in
                    session.setActiveCrossReference(path: path)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
    }

    @ViewBuilder
    private var content: some View {
        if modules.isEmpty {
            EmptyStateView(
                systemImage: "arrow.left.arrow.right",
                title: "Sin módulos CR",
                message: "Importe un módulo de referencias cruzadas (por ejemplo TSKe / Treasury of Scripture Knowledge) en la pestaña Módulos. Son archivos .cmti con enlaces por versículo."
            )
        } else if session.isLoadingCrossReferences {
            ProgressView("Cargando referencias…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if session.crossReferenceEntries.isEmpty {
            EmptyStateView(
                systemImage: "link",
                title: "Sin referencias",
                message: session.crossReferenceError
                    ?? "No hay referencias cruzadas para este versículo en el módulo elegido."
            )
        } else {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(session.crossReferenceEntries) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            if !entry.label.isEmpty {
                                Text(CommentaryView.heading(for: entry))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(themes.theme.secondaryText)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            LinkableEntryText(plain: entry.plain, long: entry.long, onLink: open)
                        }
                        // The card of the study tabs' notes.
                        .espadaStudyCard()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 14)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { notesHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// Small rounded CR button for the Bible control bar and the book's tool rail.
struct CrossReferenceMenuButton: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.espadaToolHitArea) private var hitArea
    @Environment(\.espadaWideWindow) private var wideWindow

    /// The sheet, where there is no room beside the button.
    @Binding var isPresented: Bool
    /// The popover's edge that carries the arrow, as in `RecentVersesMenu`.
    var arrowEdge: Edge = .top
    var onOpen: (() -> Void)? = nil

    @State private var showBeside = false

    var body: some View {
        Button {
            onOpen?()
            if EspadaAdaptive.opensBeside(wideWindow: wideWindow) { showBeside = true } else { isPresented = true }
        } label: {
            Image(systemName: "arrow.left.arrow.right")
                .font(.body.weight(.semibold))
                .fitsFixedCircle()
                .foregroundStyle(themes.theme.primaryText)
                .frame(width: 38, height: 38)
                .contentShape(hitArea)
                // Frosted glass pill (matches floating control bar).
                .espadaGlassChip(shape: Circle(), liquid: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Referencias cruzadas")
        .accessibilityShowsLargeContentViewer { Label("Referencias cruzadas", systemImage: "arrow.left.arrow.right") }
        .accessibilityHint("Muestra pasajes relacionados del módulo CR para este versículo")
        .steadyPopover(isPresented: $showBeside, arrowEdge: arrowEdge) {
            CrossReferenceSheet()
                .presentationCompactAdaptation(.sheet)
        }
    }
}
