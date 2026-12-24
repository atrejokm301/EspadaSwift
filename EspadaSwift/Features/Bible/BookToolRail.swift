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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(BookLook.storageKey) private var look = BookLook.standard

    @State private var showThemePicker = false

    /// Room the rail takes at the left edge: as much as the tab rail takes at the right.
    static let width: CGFloat = 84
    /// Width of the rail's column of buttons.
    static let columnWidth: CGFloat = 60
    /// The Bible's circle and the parts of the passage button: a size up from the rest, so
    /// «RV60a» or «v150» reads at a glance.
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
        // 12 pt between the groups: with «Escuchar» among them, 18 ran past the Duo's screen.
        VStack(spacing: 12) {
            PassageControl(axis: .vertical)
            VStack(spacing: 10) {
                // `.leading`: the arrow on the popover's leading edge, so it opens to the
                // right of the rail with the screen's full height (checked on the simulator).
                RecentVersesMenu(arrowEdge: .leading)
                CrossReferenceMenuButton(isPresented: $showCrossReferences, arrowEdge: .leading)
            }
            VStack(spacing: 10) {
                ModulePickerMenu(
                    title: "Biblia",
                    kind: .bible,
                    modules: store.modules(of: .bible),
                    selectedPath: session.activeBiblePath,
                    compact: true,
                    arrowEdge: .leading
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
                ListenButton(arrowEdge: .leading)
            }
            // Page turns, like a tap on a page's outer edge: they were chapter buttons, and
            // the reader took them for page arrows (Kevin, 2026-12-06). At a chapter's edge they
            // go on into the next or previous chapter; the passage button goes to any other.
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
        // In glass, one capsule holds the tools, as the tab rail across from it holds the tabs;
        // the buttons lose their own glass (glass on glass turns to mud).
        .environment(\.espadaBareToolButtons, look == .cristal)
        .padding(.vertical, look == .cristal ? 8 : 0)
        .background {
            if look == .cristal {
                let capsule = Capsule(style: .continuous)
                if reduceTransparency || contrast == .increased {
                    capsule.fill(themes.theme.card).strokeBorder(themes.theme.hairline, lineWidth: 1)
                } else {
                    capsule.fill(.clear)
                        .glassEffect(themes.theme.liquidGlass(for: .chrome), in: capsule)
                        .allowsHitTesting(false)
                }
            }
        }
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

    private var themeButton: some View {
        GlassIconPill(systemName: "paintpalette.fill", label: "Temas") {
            showThemePicker = true
        }
        .steadyPopover(isPresented: $showThemePicker, arrowEdge: .leading) {
            ThemePickerView(closesForReadingView: true)
                .espadaThemePopoverFrame(wide: useWide)
                .presentationCompactAdaptation(.sheet)
        }
    }
}

/// Where a round tool button takes taps: a rectangle centred on it, past its circle. The book's
/// tool rail widens it further (`BookToolRail.hitArea`).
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
    /// Where a tool button takes taps. In the bar over the text the 38 pt circles stand 8 pt
    /// apart: each reaches halfway to the next. The book's tool rail sets its own.
    @Entry var espadaToolHitArea = ToolHitArea(width: 46, gap: 4)
    /// The round tool buttons stand on glass already: they draw none of their own.
    @Entry var espadaBareToolButtons = false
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
                    .fitsFixedCircle()
                    .foregroundStyle(themes.theme.background)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(themes.theme.primaryText))
                    .contentShape(hitArea)
            } else {
                Image(systemName: systemName)
                    .font(.body.weight(.semibold))
                    .fitsFixedCircle()
                    .foregroundStyle(themes.theme.primaryText)
                    .frame(width: 38, height: 38)
                    .contentShape(hitArea)
                    .espadaGlassChip(shape: Circle(), liquid: true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: systemName) }
    }
}
