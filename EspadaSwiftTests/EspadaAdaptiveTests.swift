import XCTest
import SwiftUI
import UIKit
@testable import Espada

/// iPhone Duo support: which windows count as wide, that popovers and sheets see it, and
/// that folding or unfolding keeps what is open. Popover and sheet content reads a compact
/// width even on a big screen, so on the Duo's inner display only the window-level flag
/// tells it to use the iPad layout.
final class EspadaAdaptiveTests: XCTestCase {

    // MARK: - isWideWindow

    func test_isWideWindow_regularBothWays_isTrue() {
        // iPhone Duo inner display and iPad full screen.
        XCTAssertTrue(EspadaAdaptive.isWideWindow(horizontal: .regular, vertical: .regular))
    }

    func test_isWideWindow_compactWidthRegularHeight_isFalse() {
        // Any iPhone held upright, and the Duo's outer display.
        XCTAssertFalse(EspadaAdaptive.isWideWindow(horizontal: .compact, vertical: .regular))
    }

    func test_isWideWindow_proMaxLandscape_isFalse() {
        // A Pro Max in landscape is regular × compact and must keep its phone popovers.
        XCTAssertFalse(EspadaAdaptive.isWideWindow(horizontal: .regular, vertical: .compact))
    }

    func test_isWideWindow_compactBothWays_isFalse() {
        // The Duo's outer display in landscape.
        XCTAssertFalse(EspadaAdaptive.isWideWindow(horizontal: .compact, vertical: .compact))
    }

    func test_isWideWindow_unknownSizeClass_isFalse() {
        XCTAssertFalse(EspadaAdaptive.isWideWindow(horizontal: nil, vertical: nil))
        XCTAssertFalse(EspadaAdaptive.isWideWindow(horizontal: .regular, vertical: nil))
    }

    // MARK: - prefersWideChrome

    func test_prefersWideChrome_compactContentInWideWindow_isTrue() {
        // Book picker inside a popover on the Duo's inner display.
        XCTAssertTrue(EspadaAdaptive.prefersWideChrome(horizontalSizeClass: .compact, wideWindow: true))
    }

    func test_prefersWideChrome_compactContentInPhoneWindow_isWideOnlyOnIPad() {
        XCTAssertEqual(EspadaAdaptive.prefersWideChrome(horizontalSizeClass: .compact, wideWindow: false),
                       EspadaAdaptive.isPadDevice)
    }

    func test_prefersWideChrome_regularWidthWithoutFlag_staysTrue() {
        // Unchanged: a regular-width screen (Pro Max landscape top level) keeps its wide chrome.
        XCTAssertTrue(EspadaAdaptive.prefersWideChrome(horizontalSizeClass: .regular, wideWindow: false))
    }

    // MARK: - prefersWidePresentation

    func test_prefersWidePresentation_wideWindow_isTrue() {
        XCTAssertTrue(EspadaAdaptive.prefersWidePresentation(wideWindow: true))
    }

    func test_prefersWidePresentation_phoneWindow_isWideOnlyOnIPad() {
        XCTAssertEqual(EspadaAdaptive.prefersWidePresentation(wideWindow: false), EspadaAdaptive.isPadDevice)
    }

    // MARK: - Popover sizes

    func test_popoverSizes_iPad_keepTheOriginal() {
        for wideWindow in [true, false] {
            let passage = EspadaAdaptive.passagePopoverSize(isPad: true, wideWindow: wideWindow)
            XCTAssertEqual(passage.min, CGSize(width: 640, height: 480))
            XCTAssertEqual(passage.ideal, CGSize(width: 720, height: 560))
            let theme = EspadaAdaptive.themePopoverSize(isPad: true, wideWindow: wideWindow)
            XCTAssertEqual(theme.min, CGSize(width: 440, height: 480))
            XCTAssertEqual(theme.ideal, CGSize(width: 520, height: 540))
        }
    }

    func test_popoverSizes_otherIPhones_keepTheOriginal() {
        // A Pro Max in landscape uses the wide frame too, but its window is never wide.
        XCTAssertEqual(EspadaAdaptive.passagePopoverSize(isPad: false, wideWindow: false).min,
                       CGSize(width: 640, height: 480))
        XCTAssertEqual(EspadaAdaptive.themePopoverSize(isPad: false, wideWindow: false).min,
                       CGSize(width: 440, height: 480))
    }

    func test_popoverSizes_duoInnerDisplay_noMinimum_andAnIdealThatFits() {
        // The Duo keeps a popover in one half of the screen: 435 × 560 pt held sideways
        // (measured on the device), about 378 pt wide beside the book's tool rail, and
        // about 524 pt tall under the bar's buttons. No minimum: the content takes the room.
        for size in [EspadaAdaptive.passagePopoverSize(isPad: false, wideWindow: true),
                     EspadaAdaptive.themePopoverSize(isPad: false, wideWindow: true)] {
            XCTAssertNil(size.min)
            XCTAssertLessThanOrEqual(size.ideal.width, 378)
            XCTAssertLessThanOrEqual(size.ideal.height, 524)
        }
    }

    func test_prefersWidePresentedLayout_onlyWithIPadRoom() {
        // Popover and sheet content reads a compact width on the Duo's inner display: the
        // phone layout, whatever the window.
        XCTAssertEqual(EspadaAdaptive.prefersWidePresentedLayout(horizontalSizeClass: .compact), EspadaAdaptive.isPadDevice)
        XCTAssertTrue(EspadaAdaptive.prefersWidePresentedLayout(horizontalSizeClass: .regular))
    }

    // MARK: - Hosting helpers

    @MainActor
    private func makeWindow() throws -> UIWindow {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("no window scene in the test host")
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        return window
    }

    @MainActor
    private func close(_ window: UIWindow) {
        window.rootViewController?.dismiss(animated: false)
        window.isHidden = true
    }

    /// Runs the main run loop until `done` or the timeout, so SwiftUI can update.
    @MainActor
    private func spin(timeout: TimeInterval = 6, until done: () -> Bool = { false }) {
        let deadline = Date().addingTimeInterval(timeout)
        while !done() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    // MARK: - The root flag reaches popover content, and follows the window

    private final class Recorder { var values: [Bool] = [] }

    private final class SizeClasses: ObservableObject {
        @Published var horizontal: UserInterfaceSizeClass
        @Published var vertical: UserInterfaceSizeClass
        init(_ horizontal: UserInterfaceSizeClass, _ vertical: UserInterfaceSizeClass) {
            self.horizontal = horizontal
            self.vertical = vertical
        }
    }

    private struct FlagReader: View {
        let recorder: Recorder
        @Environment(\.espadaWideWindow) private var wideWindow
        var body: some View {
            Color.clear
                .onAppear { recorder.values.append(wideWindow) }
                .onChange(of: wideWindow) { _, now in recorder.values.append(now) }
        }
    }

    /// Stands in for the app root: the window's size classes, the flag above everything,
    /// and a popover presented below it.
    private struct PresentingRoot: View {
        let recorder: Recorder
        @ObservedObject var classes: SizeClasses
        @State private var show = false
        var body: some View {
            Color.clear
                .onAppear { show = true }
                .popover(isPresented: $show, arrowEdge: .top) {
                    FlagReader(recorder: recorder).presentationCompactAdaptation(.sheet)
                }
                .espadaWideWindowFlag()
                .environment(\.horizontalSizeClass, classes.horizontal)
                .environment(\.verticalSizeClass, classes.vertical)
        }
    }

    @MainActor
    private func presentRoot(_ classes: SizeClasses, _ recorder: Recorder) throws -> UIWindow {
        let window = try makeWindow()
        window.rootViewController = UIHostingController(rootView: PresentingRoot(recorder: recorder, classes: classes))
        window.makeKeyAndVisible()
        spin { !recorder.values.isEmpty }
        return window
    }

    @MainActor
    func test_wideWindowFlag_reachesPopoverContent_whenWindowIsRegularBothWays() throws {
        let recorder = Recorder()
        let window = try presentRoot(SizeClasses(.regular, .regular), recorder)
        defer { close(window) }
        let seen = try XCTUnwrap(recorder.values.first, "popover content never appeared")
        XCTAssertTrue(seen)
    }

    @MainActor
    func test_wideWindowFlag_isOffInPopoverContent_whenWindowIsPhoneShaped() throws {
        let recorder = Recorder()
        let window = try presentRoot(SizeClasses(.compact, .regular), recorder)
        defer { close(window) }
        let seen = try XCTUnwrap(recorder.values.first, "popover content never appeared")
        XCTAssertFalse(seen)
    }

    @MainActor
    func test_wideWindowFlag_followsFoldAndUnfold_whilePopoverIsOpen() throws {
        // Folding the Duo turns the window from regular × regular into compact × regular;
        // content already on screen in a popover must see the flag drop, then come back.
        let recorder = Recorder()
        let classes = SizeClasses(.regular, .regular)
        let window = try presentRoot(classes, recorder)
        defer { close(window) }
        XCTAssertEqual(recorder.values.first, true, "popover content never appeared")

        classes.horizontal = .compact
        spin { recorder.values.last == false }
        XCTAssertEqual(recorder.values.last, false, "open popover kept the wide flag after folding")

        classes.horizontal = .regular
        spin { recorder.values.last == true }
        XCTAssertEqual(recorder.values.last, true, "open popover missed the unfold")
    }

    private struct SidewaysReader: View {
        let recorder: Recorder
        @Environment(\.espadaSidewaysWindow) private var sideways
        var body: some View {
            Color.clear
                .onAppear { recorder.values.append(sideways) }
                .onChange(of: sideways) { _, now in recorder.values.append(now) }
        }
    }

    /// The root's `\.espadaSidewaysWindow` follows the window's shape, safe areas included:
    /// the Duo's inner display upright, held sideways, folded, sideways again (so each way
    /// across after the first); then a window that only its insets make wider than tall.
    @MainActor
    func test_sidewaysFlag_followsTheWindowsShape() throws {
        let shapes: [(size: CGSize, sideways: Bool)] = [
            (CGSize(width: 669, height: 951), false),
            (CGSize(width: 951, height: 669), true),
            (CGSize(width: 466, height: 678), false),
            (CGSize(width: 951, height: 669), true),
        ]
        let recorder = Recorder()
        let window = try makeWindow()
        defer { close(window) }
        window.frame = CGRect(origin: .zero, size: shapes[0].size)
        let host = UIHostingController(rootView: SidewaysReader(recorder: recorder).espadaWideWindowFlag())
        window.rootViewController = host
        window.makeKeyAndVisible()
        for shape in shapes {
            window.frame = CGRect(origin: .zero, size: shape.size)
            // Long enough for the measure to land either way: a wrong value would show.
            spin(timeout: 1)
            XCTAssertEqual(recorder.values.last, shape.sideways, "a \(shape.size) window")
        }

        // A square window (not wider than tall), with a 200 pt band at its right, a rail of
        // sorts. Then half the insets' difference wider: wider than tall as a whole, but
        // taller than wide between its insets, so only a measure that counts them turns.
        host.additionalSafeAreaInsets.right = 200
        window.frame = CGRect(origin: .zero, size: CGSize(width: 800, height: 800))
        spin(timeout: 1)
        XCTAssertEqual(recorder.values.last, false, "a square window")
        let insets = host.view.safeAreaInsets
        let across = insets.left + insets.right, down = insets.top + insets.bottom
        XCTAssertGreaterThan(across, down, "the insets (\(insets)) can't turn this window")
        let size = CGSize(width: 800 + (across - down) / 2, height: 800)
        window.frame = CGRect(origin: .zero, size: size)
        spin(timeout: 1)
        XCTAssertEqual(host.view.safeAreaInsets, insets, "the insets moved with the window, so this proves nothing")
        XCTAssertLessThan(size.width - across, size.height - down, "between its insets the window isn't taller than wide")
        XCTAssertEqual(recorder.values.last, true, "a \(size) window, insets \(insets)")
    }

    // MARK: - Folding keeps presented content (no rebuild when `wide` flips)

    private final class Appearances { var count = 0 }
    private final class WideSwitch: ObservableObject { @Published var wide = true }
    private enum Helper { case passageFrame, themeFrame, sheetChrome, themeSheetChrome }

    private struct CountingContent: View {
        let appearances: Appearances
        var body: some View { Color.clear.onAppear { appearances.count += 1 } }
    }

    private struct FlipHost: View {
        let helper: Helper
        let appearances: Appearances
        @ObservedObject var wide: WideSwitch
        var body: some View {
            let content = CountingContent(appearances: appearances)
            switch helper {
            case .passageFrame: content.espadaPassagePopoverFrame(wide: wide.wide)
            case .themeFrame: content.espadaThemePopoverFrame(wide: wide.wide)
            case .sheetChrome: content.espadaSheetChrome(wide: wide.wide)
            case .themeSheetChrome: content.espadaThemeSheetChrome(wide: wide.wide)
            }
        }
    }

    /// Hosts content behind one helper, flips `wide` off and on again, and returns how many
    /// times the content appeared. 1 means it was kept; more means it was rebuilt.
    @MainActor
    private func appearancesAcrossFoldAndUnfold(_ helper: Helper) throws -> Int {
        let appearances = Appearances()
        let wide = WideSwitch()
        let window = try makeWindow()
        window.rootViewController = UIHostingController(
            rootView: FlipHost(helper: helper, appearances: appearances, wide: wide))
        window.makeKeyAndVisible()
        defer { close(window) }
        spin { appearances.count > 0 }
        XCTAssertEqual(appearances.count, 1, "content never appeared")
        wide.wide = false
        spin(timeout: 0.4)
        wide.wide = true
        spin(timeout: 0.4)
        return appearances.count
    }

    @MainActor
    func test_passagePopoverFrame_keepsContentAcrossFoldAndUnfold() throws {
        let count = try appearancesAcrossFoldAndUnfold(.passageFrame)
        XCTAssertEqual(count, 1, "book picker would be rebuilt and lose its state")
    }

    @MainActor
    func test_themePopoverFrame_keepsContentAcrossFoldAndUnfold() throws {
        let count = try appearancesAcrossFoldAndUnfold(.themeFrame)
        XCTAssertEqual(count, 1, "theme picker would be rebuilt")
    }

    @MainActor
    func test_sheetChrome_keepsContentAcrossFoldAndUnfold() throws {
        let count = try appearancesAcrossFoldAndUnfold(.sheetChrome)
        XCTAssertEqual(count, 1, "sheet content would be rebuilt and lose its state")
    }

    @MainActor
    func test_themeSheetChrome_keepsContentAcrossFoldAndUnfold() throws {
        let count = try appearancesAcrossFoldAndUnfold(.themeSheetChrome)
        XCTAssertEqual(count, 1, "theme sheet content would be rebuilt")
    }

    // MARK: - Popover sizes

    @MainActor
    private func fittingSize<V: View>(_ view: V, in available: CGSize) -> CGSize {
        UIHostingController(rootView: view).sizeThatFits(in: available)
    }

    @MainActor
    func test_popoverFrames_duo_forceNoMinimum() throws {
        // The Duo is a phone; on iPad the modifiers keep their minimums even in a wide window.
        if EspadaAdaptive.isPadDevice { throw XCTSkip("phone-only: iPad keeps its minimums") }
        let room = CGSize(width: 300, height: 300)
        let passage = fittingSize(Color.clear.espadaPassagePopoverFrame(wide: true)
                                      .environment(\.espadaWideWindow, true), in: room)
        let theme = fittingSize(Color.clear.espadaThemePopoverFrame(wide: true)
                                    .environment(\.espadaWideWindow, true), in: room)
        for size in [passage, theme] {
            XCTAssertLessThanOrEqual(size.width, room.width)
            XCTAssertLessThanOrEqual(size.height, room.height)
        }
    }

    @MainActor
    func test_passagePopoverFrame_keepsOriginalMinimumOutsideWideWindows() {
        // iPad, and every iPhone whose window is not wide, keep the 640 pt minimum.
        let size = fittingSize(Color.clear.espadaPassagePopoverFrame(wide: true),
                               in: CGSize(width: 586, height: 850))
        XCTAssertEqual(size.width, 640)
    }

    @MainActor
    func test_popoverFrames_forceNoSizeWhenNotWide() {
        let child = Color.clear.frame(width: 100, height: 50)
        let available = CGSize(width: 300, height: 500)
        XCTAssertEqual(fittingSize(child.espadaPassagePopoverFrame(wide: false), in: available),
                       CGSize(width: 100, height: 50))
        XCTAssertEqual(fittingSize(child.espadaThemePopoverFrame(wide: false), in: available),
                       CGSize(width: 100, height: 50))
        // Phone: no forced popover size at all.
        XCTAssertEqual(fittingSize(Color.clear.espadaPassagePopoverFrame(wide: false), in: available).width,
                       available.width)
    }

    @MainActor
    func test_popoverFrames_keepTheirIdealSizes() throws {
        // What a popover asks for when nothing constrains it: iPad's 720 × 560 book picker
        // and 520 × 540 theme picker.
        let window = try makeWindow()
        defer { close(window) }
        func idealSize<V: View>(_ view: V) -> CGSize {
            let host = UIHostingController(rootView: view)
            host.sizingOptions = .preferredContentSize
            window.rootViewController = host
            window.makeKeyAndVisible()
            spin(timeout: 2) { host.preferredContentSize != .zero }
            return host.preferredContentSize
        }
        XCTAssertEqual(idealSize(Color.clear.espadaPassagePopoverFrame(wide: true)),
                       CGSize(width: 720, height: 560))
        XCTAssertEqual(idealSize(Color.clear.espadaThemePopoverFrame(wide: true)),
                       CGSize(width: 520, height: 540))
    }
}
