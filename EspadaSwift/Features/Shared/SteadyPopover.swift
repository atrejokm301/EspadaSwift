import SwiftUI
import UIKit

extension View {
    /// A popover, or sheet, that opens whenever it is asked for («Escuchar» «sometimes would not
    /// open», 2026-12-23). iOS lost the request in two cases:
    /// - Asked for again while the last one was going away, most of a second: at the end it was
    ///   marked closed, and nothing opened.
    /// - The Duo unfolded with it open: the button that takes over asked for it while the sheet was
    ///   still there. iOS refused, SwiftUI took it for open, and no tap did anything any more.
    func steadyPopover<Panel: View>(
        isPresented: Binding<Bool>, arrowEdge: Edge? = nil, @ViewBuilder content: @escaping () -> Panel
    ) -> some View {
        modifier(SteadyPopover(wanted: isPresented, arrowEdge: arrowEdge, panel: content))
    }
}

private struct SteadyPopover<Panel: View>: ViewModifier {
    @Binding var wanted: Bool
    let arrowEdge: Edge?
    @ViewBuilder let panel: () -> Panel

    /// What SwiftUI is told.
    @State private var shown = false
    /// Really on screen, also while it goes away. (`onAppear` comes for a refused one too.)
    @State private var isUp = false

    func body(content: Content) -> some View {
        content
            .popover(isPresented: Binding { shown } set: { now in
                // Only its own closing: not the word that comes at the end of one already told.
                guard !now, shown else { return }
                shown = false
                wanted = false
            }, arrowEdge: arrowEdge) {
                panel().background { WindowProbe { isUp = $0 } }
            }
            .onChange(of: wanted) { _, now in
                if !now { shown = false }
            }
            .task(id: wanted) {
                if wanted { await open() }
            }
    }

    /// Until it is on screen or no longer wanted. (With its button out of sight the task ends, and
    /// starts again when it is back.)
    private func open() async {
        while !Task.isCancelled {
            if shown, isUp { return }
            // The last one may still be going away.
            _ = await wait(upTo: 40) { !isUp }
            guard !Task.isCancelled else { return }
            isUp = false
            shown = true
            if await wait(upTo: 16, until: { isUp }) { return }
            // Refused: something else is in its way.
            guard !Task.isCancelled else { return }
            shown = false
            _ = await wait(upTo: 6) { false }
        }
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
