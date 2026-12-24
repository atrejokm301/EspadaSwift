import SwiftUI
import UIKit

extension View {
    /// A popover, or sheet, that opens whenever it is asked for («Escuchar» «sometimes would not
    /// open», 2026-12-23). iOS lost the request in three cases:
    /// - Asked for while the last one was going away, most of a second, its own or that of the
    ///   button beside it: at the end it was marked closed, and nothing opened.
    /// - Closed by a finger, pulled down or by a tap beside it: SwiftUI hears of that at the end only,
    ///   so asked for before then it was still marked open, and marked closed after.
    /// - The Duo unfolded with it open: the button that takes over asked for it while the sheet was
    ///   still there. iOS refused, SwiftUI took it for open, and no tap did anything any more.
    func steadyPopover<Panel: View>(
        isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds), arrowEdge: Edge? = nil,
        @ViewBuilder content: @escaping () -> Panel
    ) -> some View {
        modifier(SteadyPopover(wanted: isPresented, anchor: attachmentAnchor, arrowEdge: arrowEdge, panel: content))
    }

    /// The same for one thing among many: the panel of the verse that is held.
    func steadyPopover<Item: Identifiable, Panel: View>(
        item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds), arrowEdge: Edge? = nil,
        @ViewBuilder content: @escaping (Item) -> Panel
    ) -> some View {
        modifier(SteadyItemPopover(item: item, anchor: attachmentAnchor, arrowEdge: arrowEdge, panel: content))
    }
}

private struct SteadyItemPopover<Item: Identifiable, Panel: View>: ViewModifier {
    @Binding var item: Item?
    let anchor: PopoverAttachmentAnchor
    let arrowEdge: Edge?
    @ViewBuilder let panel: (Item) -> Panel

    /// What the panel shows. While it goes away nothing is chosen any more, or already the next one.
    @State private var drawn: Item?

    func body(content: Content) -> some View {
        content
            .modifier(SteadyPopover(
                wanted: Binding { item != nil } set: { if !$0 { item = nil } },
                anchor: anchor, arrowEdge: arrowEdge, opens: { drawn = item }
            ) { [drawn] in
                // (Read here and not only in the panel: SwiftUI redraws for what the body reads.)
                if let drawn { panel(drawn).id(drawn.id) }
            })
            .onChange(of: item?.id) { before, now in
                if before != nil, now != nil { drawn = item }
            }
    }
}

private struct SteadyPopover<Panel: View>: ViewModifier {
    @Binding var wanted: Bool
    let anchor: PopoverAttachmentAnchor
    let arrowEdge: Edge?
    /// Told each time it is about to open.
    var opens: () -> Void = {}
    @ViewBuilder let panel: () -> Panel

    /// What SwiftUI is told.
    @State private var shown = false
    /// Really on screen, also while it goes away. (`onAppear` comes for a refused one too.)
    @State private var isUp = false
    /// On screen at some time since it was last asked for.
    @State private var cameUp = false
    /// A finger has closed it, and it is going away or gone.
    @State private var isLeaving = false

    func body(content: Content) -> some View {
        content
            .popover(isPresented: Binding { shown } set: { now in
                // Not the word that comes at the end of a closing already told.
                guard !now, shown else { return }
                shown = false
                // Nobody closed what was never on screen: iOS refused it, with the panel of another
                // button still in its way, and `open` asks again. And what a finger closed may have
                // been asked for again since.
                if cameUp, !isLeaving { wanted = false }
            }, attachmentAnchor: anchor, arrowEdge: arrowEdge) {
                panel().background {
                    WindowProbe { now in
                        isUp = now
                        if now { cameUp = true }
                    }
                    ClosingProbe { if shown { isLeaving = true } }
                }
            }
            .onChange(of: wanted) { _, now in
                if !now, !isLeaving { shown = false }
            }
            // (Told here, where the button is: when the Duo unfolds and the button goes, its panel goes
            // too, but the one that takes over still wants it.)
            .onChange(of: isLeaving) { _, now in
                if now { wanted = false }
            }
            .task(id: wanted) {
                if wanted { await open() }
            }
    }

    /// Until it is on screen or no longer wanted. (With its button out of sight the task ends, and
    /// starts again when it is back.)
    private func open() async {
        // What stays in its way for longer is something else the reader opened: coming after that
        // one is closed, it would come by itself.
        let end = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < end {
            if shown, isUp, !isLeaving { return }
            // The last one may still be going away.
            _ = await wait(upTo: 40) { !isUp }
            guard !Task.isCancelled else { return }
            (isUp, cameUp, isLeaving) = (false, false, false)
            opens()
            shown = true
            _ = await wait(upTo: 16) { cameUp || !shown }
            guard !cameUp, !Task.isCancelled else { return }
            // Refused: something else is in its way.
            shown = false
            _ = await wait(upTo: 4) { false }
            guard !Task.isCancelled else { return }
        }
        wanted = false
    }

    /// By twentieths of a second. False when it did not come, or nobody waits for it any more.
    private func wait(upTo times: Int, until test: () -> Bool) async -> Bool {
        for _ in 0..<times {
            if test() { return true }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return false }
        }
        return test()
    }
}

/// Says when what holds it comes into a window and when it leaves it.
private struct WindowProbe: UIViewRepresentable {
    let changed: (Bool) -> Void

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) { view.changed = changed }

    final class Probe: UIView {
        var changed: ((Bool) -> Void)?
        private var told: Bool?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            // Later, never in the middle of a layout.
            // (Held on to until then: on its way out nothing else keeps it.)
            DispatchQueue.main.async { [self] in
                guard told != (window != nil) else { return }
                told = window != nil
                changed?(window != nil)
            }
        }
    }
}

/// Says when the panel that holds it begins to close, whoever closes it.
private struct ClosingProbe: UIViewControllerRepresentable {
    let closes: () -> Void

    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ probe: Probe, context: Context) { probe.closes = closes }

    final class Probe: UIViewController {
        var closes: (() -> Void)?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // (Not when something else covers it.)
            guard sequence(first: self as UIViewController, next: \.parent).contains(where: \.isBeingDismissed) else { return }
            if let transitionCoordinator, transitionCoordinator.isInteractive {
                // Being pulled down: until the finger lets go it may still stay.
                transitionCoordinator.notifyWhenInteractionChanges { [self] in if !$0.isCancelled { tell() } }
            } else {
                tell()
            }
        }

        private func tell() { DispatchQueue.main.async { [self] in closes?() } }
    }
}
