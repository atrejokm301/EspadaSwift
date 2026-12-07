import SwiftUI

/// The book spread's tools, standing in a column at the left edge of the iPhone Duo's inner
/// display held open: the same tools as the bar over the scrolling list, always there and
/// never over the text. It mirrors the tab rail at the right edge, and the pages keep clear
/// of both (it reaches them as a leading safe-area inset).
struct BookToolRail: View {
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(ThemeManager.self) private var themes
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.espadaWideWindow) private var wideWindow

    @Binding var studyMode: Bool
    @Binding var showCrossReferences: Bool
    /// The book on screen: the rail's arrows turn its pages.
    let book: BookReaderState
    @AppStorage(BookLayoutPolicy.enabledKey) private var bookLayoutEnabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showPassagePicker = false
    @State private var showThemePicker = false

    /// Room the rail takes at the left edge: as much as the tab rail takes at the right.
    static let width: CGFloat = 84
    /// Width of the rail's column of buttons.
    static let columnWidth: CGFloat = 60
    /// The book-and-chapter and Bible buttons: circles like the rest, a size up so «Mt» over
    /// «23», or «RV60a», reads at a glance.
    static let textCircle: CGFloat = 48
    /// Where each button takes taps: across the rail and the page edge beside it (0 to 92 pt,
    /// centred on the column), and halfway into the 10 pt gap to the next button. A tap that
    /// just misses a circle lands on it, never on the page edge, which would turn the page.
    static let hitArea = ToolHitArea(width: 2 * (leadingPadding + columnWidth / 2), gap: 5)
    private static let leadingPadding: CGFloat = 16

    private var useWide: Bool {
        EspadaAdaptive.prefersWideChrome(horizontalSizeClass: horizontalSizeClass, wideWindow: wideWindow)
    }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                passageButton
                // `.leading`: the arrow on the popover's leading edge, so it opens to the
                // right of the rail with the screen's full height (checked on the simulator).
                RecentVersesMenu(arrowEdge: .leading)
                CrossReferenceMenuButton(isPresented: $showCrossReferences)
            }
            VStack(spacing: 10) {
                ModulePickerMenu(
                    title: "Biblia",
                    kind: .bible,
                    modules: store.modules(of: .bible),
                    selectedPath: session.activeBiblePath,
                    compact: true
                ) { path in
                    session.setActiveModule(path: path, kind: .bible)
                }
                themeButton
            }
            VStack(spacing: 10) {
                GlassIconPill(
                    systemName: "book.pages",
                    label: bookLayoutEnabled ? "Vista de libro activada" : "Vista de libro desactivada",
                    emphasized: bookLayoutEnabled
                ) {
                    bookLayoutEnabled.toggle()
                }
                GlassIconPill(
                    systemName: studyMode ? "text.magnifyingglass" : "text.alignleft",
                    label: studyMode ? "Modo estudio activo" : "Modo lectura",
                    emphasized: studyMode
                ) {
                    studyMode.toggle()
                    if studyMode { session.ensureTokensForSelectedVerse() }
                }
            }
            // Page turns, like a tap on a page's outer edge: they were chapter buttons, and
            // the reader took them for page arrows (Kevin, 2026-12-06). At a chapter's edge they
            // go on into the next or previous chapter; the passage button jumps chapters.
            VStack(spacing: 10) {
                GlassIconPill(systemName: "chevron.left", label: "Página anterior") {
                    book.turnPage(.previous, session: session, reduceMotion: reduceMotion)
                }
                GlassIconPill(systemName: "chevron.right", label: "Página siguiente") {
                    book.turnPage(.next, session: session, reduceMotion: reduceMotion)
                }
            }
        }
        .frame(width: Self.columnWidth)
        .environment(\.espadaToolHitArea, Self.hitArea)
        .background {
            // The gaps between the groups: a tap there lands here, not on the page edge
            // underneath, which would turn the page. Across the buttons' band only: above
            // and below the rail, a tap still turns back.
            Color.clear
                .contentShape(ToolHitArea(width: Self.hitArea.width, gap: 0))
                .onTapGesture {}
                .accessibilityHidden(true)
        }
        .padding(.vertical, 12)
        .padding(.leading, Self.leadingPadding)
        .frame(width: Self.width, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Herramientas")
    }

    private var passageButton: some View {
        Button {
            showPassagePicker = true
        } label: {
            VStack(spacing: -1) {
                Text(bookAbbreviation)
                    .font(.subheadline.weight(.bold))
                Text("\(session.chapter)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(themes.theme.background)
            .padding(.horizontal, 5)
            .frame(width: Self.textCircle, height: Self.textCircle)
            .background(Circle().fill(themes.theme.primaryText))
            .contentShape(Self.hitArea)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Elegir libro y capítulo: \(BibleBooks.name(for: session.book)) \(session.chapter)")
        // `.leading`: opens to the right of the rail, over the left page.
        .popover(isPresented: $showPassagePicker, arrowEdge: .leading) {
            PassagePickerView(
                selectedBook: session.book,
                selectedChapter: session.chapter
            ) { book, chapter in
                session.goTo(book: book, chapter: chapter, verse: 1)
            }
            .espadaPassagePopoverFrame(wide: useWide)
            .presentationCompactAdaptation(.sheet)
        }
    }

    private var themeButton: some View {
        GlassIconPill(systemName: "paintpalette.fill", label: "Temas") {
            showThemePicker = true
        }
        .popover(isPresented: $showThemePicker, arrowEdge: .leading) {
            ThemePickerView(closesForReadingView: true)
                .espadaThemePopoverFrame(wide: useWide)
                .presentationCompactAdaptation(.sheet)
        }
    }

    /// «Mt»: the book's abbreviation, so every book fits the circle (the chapter goes under it).
    private var bookAbbreviation: String {
        BibleBooks.book(number: session.book)?.abbreviation ?? BibleBooks.name(for: session.book)
    }
}

/// Where a round tool button takes taps: its circle, unless a container widens it (the book's
/// tool rail, `BookToolRail.hitArea`) to a rectangle centred on the button.
struct ToolHitArea: Shape {
    /// The width to take taps across; nil: the circle only.
    var width: CGFloat?
    /// How far above and below the button.
    var gap: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        guard let width else { return Path(ellipseIn: rect) }
        let dx = max(0, (width - rect.width) / 2)
        return Path(rect.insetBy(dx: -dx, dy: -gap))
    }
}

extension EnvironmentValues {
    /// Set by the book's tool rail for its buttons (see `ToolHitArea`).
    @Entry var espadaToolHitArea = ToolHitArea(width: nil)
}

/// A round tool button: frosted glass, or filled while its mode is on (study, the book).
struct GlassIconPill: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.espadaToolHitArea) private var hitArea

    let systemName: String
    let label: String
    var emphasized = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if emphasized {
                Image(systemName: systemName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(themes.theme.background)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(themes.theme.primaryText))
                    .contentShape(hitArea)
            } else {
                Image(systemName: systemName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(themes.theme.primaryText)
                    .frame(width: 38, height: 38)
                    .contentShape(hitArea)
                    .espadaGlassChip(shape: Circle(), liquid: true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
