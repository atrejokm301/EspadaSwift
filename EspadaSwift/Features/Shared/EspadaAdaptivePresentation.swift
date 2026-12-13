import SwiftUI
import UIKit

/// Layout helpers for iPhone vs iPadOS presentations.
enum EspadaAdaptive {
    /// True on iPad hardware (including Stage Manager / Split View).
    static var isPadDevice: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    /// True when the window itself is regular in both dimensions: iPad full screen and the
    /// iPhone Duo's inner display. An iPhone never is (a Pro Max in landscape is regular ×
    /// compact), so phone layouts there stay as they were.
    static func isWideWindow(horizontal: UserInterfaceSizeClass?, vertical: UserInterfaceSizeClass?) -> Bool {
        horizontal == .regular && vertical == .regular
    }

    /// Prefer popover + split chrome when width is regular, on iPad, or in a wide window.
    /// Popover and sheet content reads a compact width even on a big screen; `wideWindow`
    /// (from `\.espadaWideWindow`) is what tells it apart on the iPhone Duo's inner display.
    static func prefersWideChrome(horizontalSizeClass: UserInterfaceSizeClass?, wideWindow: Bool) -> Bool {
        horizontalSizeClass == .regular || isPadDevice || wideWindow
    }

    /// For choices that used to key on iPad alone (popover sizing, sheet detents):
    /// iPad, or a wide window such as the iPhone Duo's inner display.
    static func prefersWidePresentation(wideWindow: Bool) -> Bool {
        isPadDevice || wideWindow
    }

    /// For a popover's or sheet's own layout (side-by-side columns, bigger cards): wide only
    /// where it gets iPad room. On the iPhone Duo's inner display a popover or sheet stays in
    /// one half of the screen, so its content takes the phone layout there.
    static func prefersWidePresentedLayout(horizontalSizeClass: UserInterfaceSizeClass?) -> Bool {
        horizontalSizeClass == .regular || isPadDevice
    }

    /// The size a popover asks for. `min` nil: no minimum, the content takes the room the
    /// system gives it.
    struct PopoverSize: Equatable {
        var min: CGSize?
        var ideal: CGSize
        var max: CGSize
    }

    /// What a popover asks for on the iPhone Duo's inner display (a phone in a wide window).
    /// The Duo keeps a popover inside one half of the screen. Measured on the device on
    /// 2026-12-05: 435 × 560 pt held sideways, and about 378 pt wide when it opens beside the
    /// book's tool rail. A top-bar button leaves about 524 pt below it. So: no minimum, and
    /// an ideal that already fits.
    static let duoPopoverIdeal = CGSize(width: 360, height: 500)

    /// The book/chapter and recent-verses popovers. iPad, and every iPhone whose window is
    /// not wide, keep the original 640 × 480 minimum and 720 × 560 ideal.
    static func passagePopoverSize(isPad: Bool, wideWindow: Bool) -> PopoverSize {
        let max = CGSize(width: 800, height: 720)
        if wideWindow && !isPad {
            return PopoverSize(min: nil, ideal: duoPopoverIdeal, max: max)
        }
        return PopoverSize(min: CGSize(width: 640, height: 480), ideal: CGSize(width: 720, height: 560), max: max)
    }

    /// The appearance popover. iPad, and every iPhone whose window is not wide, keep
    /// 440 × 480 at least and 520 × 540 ideally.
    static func themePopoverSize(isPad: Bool, wideWindow: Bool) -> PopoverSize {
        let max = CGSize(width: 600, height: 640)
        if wideWindow && !isPad {
            return PopoverSize(min: nil, ideal: duoPopoverIdeal, max: max)
        }
        return PopoverSize(min: CGSize(width: 440, height: 480), ideal: CGSize(width: 520, height: 540), max: max)
    }
}

/// How the study tabs' header (Diccionarios, Comentarios, Léxicos) stands (`StudyHeader`).
enum StudyHeaderLayout: Equatable {
    /// The module pill on a row of its own, the search (or the scope chips) under it.
    case twoRows
    /// The pill and the search on one row, under the title bar.
    case oneRow
    /// One row with the tab's title at its start, and no title bar.
    case oneRowWithTitle

    /// Wide windows take one row, except at the accessibility text sizes. Only the iPhone
    /// Duo's inner display held sideways also hides the title bar: there height is scarce
    /// and the tab rail stands at the side. Upright it keeps the bar, as the Bible keeps its
    /// book to sideways (`BookLayoutPolicy`); so do the iPad, whose tab bar can stand at the
    /// top, and a Pro Max on its side (not a wide window).
    init(
        horizontalSizeClass: UserInterfaceSizeClass?,
        dynamicTypeSize: DynamicTypeSize,
        wideWindow: Bool,
        sideways: Bool,
        isPad: Bool
    ) {
        guard horizontalSizeClass == .regular, !dynamicTypeSize.isAccessibilitySize else {
            self = .twoRows
            return
        }
        self = wideWindow && sideways && !isPad ? .oneRowWithTitle : .oneRow
    }

    var isOneRow: Bool { self != .twoRows }

    /// The title stands in the row, so the title bar is hidden.
    var titleInRow: Bool { self == .oneRowWithTitle }
}

/// A study tab's header layout, read from the environment:
/// `@StudyHeaderLayoutReader private var headerLayout: StudyHeaderLayout`.
@propertyWrapper
struct StudyHeaderLayoutReader: DynamicProperty {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.espadaWideWindow) private var wideWindow
    @Environment(\.espadaSidewaysWindow) private var sideways

    var wrappedValue: StudyHeaderLayout {
        StudyHeaderLayout(
            horizontalSizeClass: horizontalSizeClass,
            dynamicTypeSize: dynamicTypeSize,
            wideWindow: wideWindow,
            sideways: sideways,
            isPad: EspadaAdaptive.isPadDevice
        )
    }
}

extension EnvironmentValues {
    /// Whether the app's window is regular in both dimensions. Set once at the root by
    /// `espadaWideWindowFlag()`; read inside popovers and sheets, which report compact width.
    @Entry var espadaWideWindow: Bool = false

    /// Whether the app's window is wider than it is tall, safe areas included: the iPhone
    /// Duo's inner display held sideways. Set at the root by `espadaWideWindowFlag()`.
    @Entry var espadaSidewaysWindow: Bool = false
}

/// Publishes `\.espadaWideWindow` from the window's own size classes, and
/// `\.espadaSidewaysWindow` from its shape. They update when the iPhone Duo folds, unfolds or
/// turns, so open popovers and sheets switch layout with it.
private struct EspadaWideWindowFlag: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var sideways = false

    func body(content: Content) -> some View {
        content
            .environment(
                \.espadaWideWindow,
                EspadaAdaptive.isWideWindow(horizontal: horizontalSizeClass, vertical: verticalSizeClass)
            )
            .environment(\.espadaSidewaysWindow, sideways)
            // The whole window, its safe areas included, as the Bible measures it for its book.
            .onGeometryChange(for: Bool.self) { proxy in
                let insets = proxy.safeAreaInsets
                return proxy.size.width + insets.leading + insets.trailing
                    > proxy.size.height + insets.top + insets.bottom
            } action: { now in
                sideways = now
            }
    }
}

extension View {
    /// Apply once at the window root (above every popover and sheet) so their content can
    /// tell a wide window from a phone one. See `\.espadaWideWindow`.
    func espadaWideWindowFlag() -> some View {
        modifier(EspadaWideWindowFlag())
    }

    // The helpers below are single modifier chains whose values change with `wide`, never
    // an if/else. Switching branches would rebuild the presented view and lose its state
    // (search text, the book just tapped) when an iPhone Duo folds or unfolds with it open.

    /// Sheet detents for the passage picker. Wide: one large detent.
    /// iPhone: one fixed mid height (multi-detent sheets re-layout while scrolling and feel clumsy).
    func espadaSheetChrome(wide: Bool) -> some View {
        let detents: Set<PresentationDetent> = wide ? [.large] : [.height(520)]
        return self
            .presentationDetents(detents)
            .presentationDragIndicator(.visible)
            .presentationContentInteraction(.scrolls)
            .presentationBackgroundInteraction(wide ? .automatic : .disabled)
    }

    /// Theme / appearance sheet. Wide: one large detent.
    /// iPhone: fixed mid heights so the card floats higher (not glued to the dock).
    func espadaThemeSheetChrome(wide: Bool) -> some View {
        let detents: Set<PresentationDetent> = wide ? [.large] : [.height(460), .height(560)]
        return self
            .presentationDetents(detents)
            .presentationDragIndicator(.visible)
            .presentationContentInteraction(.scrolls)
            .presentationBackgroundInteraction(wide ? .automatic : .disabled)
    }

    /// Popover size for the book/chapter and recent-verses pickers on iPad and the iPhone
    /// Duo's inner display (`EspadaAdaptive.passagePopoverSize`).
    /// Phone (`wide == false`): no size forced at all (iPad minimums were breaking the sheet).
    func espadaPassagePopoverFrame(wide: Bool) -> some View {
        modifier(EspadaPopoverFrame(kind: .passage, wide: wide))
    }

    /// Popover size for the theme picker on iPad and the iPhone Duo's inner display
    /// (`EspadaAdaptive.themePopoverSize`). Phone (`wide == false`): no size forced.
    func espadaThemePopoverFrame(wide: Bool) -> some View {
        modifier(EspadaPopoverFrame(kind: .theme, wide: wide))
    }
}

/// Reads `\.espadaWideWindow`, so the iPhone Duo's inner display gets its own popover
/// size (no minimum) while iPad keeps its own. One `frame` whatever the values, so folding
/// with a popover open never rebuilds it.
private struct EspadaPopoverFrame: ViewModifier {
    enum Kind { case passage, theme }

    let kind: Kind
    let wide: Bool
    @Environment(\.espadaWideWindow) private var wideWindow

    func body(content: Content) -> some View {
        let isPad = EspadaAdaptive.isPadDevice
        let size = switch kind {
        case .passage: EspadaAdaptive.passagePopoverSize(isPad: isPad, wideWindow: wideWindow)
        case .theme: EspadaAdaptive.themePopoverSize(isPad: isPad, wideWindow: wideWindow)
        }
        content.frame(
            minWidth: wide ? size.min?.width : nil, idealWidth: wide ? size.ideal.width : nil,
            maxWidth: wide ? size.max.width : nil,
            minHeight: wide ? size.min?.height : nil, idealHeight: wide ? size.ideal.height : nil,
            maxHeight: wide ? size.max.height : nil)
    }
}
