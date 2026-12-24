import SwiftUI

/// Small rounded clock button → last 10 verses (popover / sheet).
struct RecentVersesMenu: View {
    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes
    @Environment(\.espadaToolHitArea) private var hitArea
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.espadaWideWindow) private var wideWindow

    var onOpen: (() -> Void)? = nil
    /// The popover's edge that carries the arrow: `.top` opens below the button (the bar
    /// over the list), `.leading` to its right (the book's tool rail at the left edge).
    var arrowEdge: Edge = .top

    @State private var showList = false
    /// A row of the list, at the reader's text size.
    @ScaledMetric private var rowHeight: CGFloat = 62

    private var useWide: Bool {
        EspadaAdaptive.prefersWideChrome(horizontalSizeClass: horizontalSizeClass, wideWindow: wideWindow)
    }

    var body: some View {
        Button {
            onOpen?()
            showList = true
        } label: {
            Image(systemName: "clock.arrow.circlepath")
                .font(.body.weight(.semibold))
                .fitsFixedCircle()
                .foregroundStyle(themes.theme.primaryText)
                .frame(width: 38, height: 38)
                .contentShape(hitArea)
                // Frosted glass pill (Kavsoft / Fitness+ floating control style).
                .espadaGlassChip(shape: Circle(), liquid: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Versículos recientes")
        .accessibilityShowsLargeContentViewer { Label("Versículos recientes", systemImage: "clock.arrow.circlepath") }
        .accessibilityHint("Muestra los últimos 10 versículos visitados")
        // Popover on the Button itself (not nested under GlassEffectContainer).
        .steadyPopover(isPresented: $showList, arrowEdge: arrowEdge) {
            RecentVersesListSheet(
                onSelect: { entry in
                    session.openRecentVerse(entry)
                    showList = false
                },
                onDismiss: { showList = false }
            )
            .espadaPassagePopoverFrame(
                wide: useWide,
                // Only on the Duo's inner display: on iPad this can turn into a sheet, which
                // keeps its own size, and the list would float in a band of it.
                height: wideWindow && !EspadaAdaptive.isPadDevice
                    ? RecentVersesListSheet.height(rows: session.recentVerses.count, rowHeight: rowHeight)
                    : nil
            )
            .presentationCompactAdaptation(.sheet)
        }
    }
}

/// Internal (not private) so tests can host it at the sizes the iPhone Duo gives a popover.
struct RecentVersesListSheet: View {
    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes
    @Environment(\.espadaWideWindow) private var wideWindow

    let onSelect: (RecentVerse) -> Void
    let onDismiss: () -> Void

    /// As tall as its verses, so two of them do not open a panel the height of the screen.
    static func height(rows: Int, rowHeight: CGFloat = 62) -> CGFloat {
        rows == 0 ? 300 : EspadaAdaptive.panelBar + 24 + CGFloat(rows) * rowHeight + CGFloat(rows - 1) * 8
    }

    var body: some View {
        NavigationStack {
            Group {
                if session.recentVerses.isEmpty {
                    ContentUnavailableView(
                        "Sin recientes",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("Al navegar por la Biblia aparecerán aquí sus versículos recientes.")
                    )
                } else {
                    // Card rows (same language as Módulos / version picker) — not a raw List.
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(session.recentVerses) { entry in
                                recentRow(entry)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    }
                }
            }
            .background(themes.theme.background.ignoresSafeArea())
            .navigationTitle("Recientes")
            .navigationBarTitleDisplayMode(.inline)
            .espadaPanelBarStays()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { onDismiss() }
                        .fontWeight(.medium)
                        .foregroundStyle(themes.theme.accentInk)
                }
            }
            .espadaThemedScreen()
        }
        .espadaFrostedSheet()
        .espadaSheetChrome(wide: EspadaAdaptive.prefersWidePresentation(wideWindow: wideWindow))
    }

    private func recentRow(_ entry: RecentVerse) -> some View {
        let isCurrent = entry.book == session.book
            && entry.chapter == session.chapter
            && entry.verse == session.verse
        let abbr = BibleBooks.book(number: entry.book)?.abbreviation
            ?? String(entry.label.prefix(3))

        return Button {
            onSelect(entry)
        } label: {
            HStack(spacing: 12) {
                // Book chip — same visual weight as passage-picker abbr circles
                Text(abbr)
                    .font(.caption.weight(.bold))
                    .fitsFixedCircle()
                    .foregroundStyle(isCurrent ? themes.theme.onAccent : themes.theme.accentInk)
                    .frame(width: 40, height: 40)
                    .background(
                        Circle()
                            .fill(isCurrent ? themes.theme.accentFill : themes.theme.accent.opacity(0.14))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.label)
                        .font(.body.weight(isCurrent ? .semibold : .medium))
                        .foregroundStyle(themes.theme.primaryText)
                        .lineLimit(1)
                    Text("\(BibleBooks.name(for: entry.book)) · cap. \(entry.chapter)")
                        .font(.caption)
                        .foregroundStyle(themes.theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if isCurrent {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(themes.theme.accentInk)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Capsule(style: .continuous)
                    .fill(isCurrent ? themes.theme.accent.opacity(0.12) : themes.theme.card)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        isCurrent ? themes.theme.accent.opacity(0.45) : themes.theme.hairline,
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.label)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
