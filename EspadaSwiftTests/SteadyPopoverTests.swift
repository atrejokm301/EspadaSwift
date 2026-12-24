import SwiftUI
import UIKit
import XCTest
@testable import Espada

/// A panel asked for again while the last one is still going away must open: iOS lost the request
/// («Escuchar», 2026-12-23), and every panel of the app was asked for in the same way.
@MainActor
final class SteadyPopoverTests: XCTestCase {
    enum Kind: String, CaseIterable { case plain, sheet, steady, steadyItem }

    @Observable final class Wish {
        var shown = false
        var other = false
        var sheet = false
        var item: Thing?
        /// The panels that came on screen with something in them.
        @ObservationIgnored var seen: [String] = []
    }
    struct Thing: Identifiable { let id: Int }

    private struct Screen: View {
        let kind: Kind
        @Bindable var wish: Wish

        var body: some View {
            Color.gray.overlay {
                let button = Text("Abrir").frame(width: 80, height: 44)
                switch kind {
                case .plain: button.popover(isPresented: $wish.shown) { panel("uno") }
                case .sheet: button.sheet(isPresented: $wish.shown) { panel("uno") }
                case .steady: button.steadyPopover(isPresented: $wish.shown) { panel("uno") }
                case .steadyItem: button.steadyPopover(item: $wish.item) { panel("cosa \($0.id)") }
                }
            }
        }

        private func panel(_ text: String) -> some View {
            Text(text).frame(width: 240, height: 320).presentationCompactAdaptation(.sheet).onAppear { wish.seen.append(text) }
        }
    }

    /// The very first one too: the panel of the first verse held must not come up empty.
    func test_thePanelOfAThing_showsThatThing_fromTheFirstOne() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        for wide in [false, true] {
            let window = UIWindow(windowScene: scene)
            let wish = Wish()
            let host = UIHostingController(rootView: Screen(kind: .steadyItem, wish: wish))
            window.rootViewController = host
            window.traitOverrides.horizontalSizeClass = wide ? .regular : .compact
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            await pause(0.4)
            for id in [7, 8] {
                wish.item = Thing(id: id)
                for _ in 0..<40 where wish.seen.last != "cosa \(id)" { await pause(0.05) }
                XCTAssertEqual(wish.seen.last, "cosa \(id)", wide ? "beside" : "as a sheet")
                await pause(0.6)
                XCTAssertNotNil(host.presentedViewController)
                wish.item = nil
                await pause(1.2)
            }
            XCTAssertEqual(wish.seen, ["cosa 7", "cosa 8"], "each once")
        }
    }

    /// Opens, closes, waits and asks again. Which of the waits left it closed.
    private func lost(_ kind: Kind, wide: Bool, waits: [Double]) async throws -> [Double] {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let wish = Wish()
        let host = UIHostingController(rootView: Screen(kind: kind, wish: wish))
        window.rootViewController = host
        window.traitOverrides.horizontalSizeClass = wide ? .regular : .compact
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        var isOpen: Bool { host.presentedViewController.map { !$0.isBeingDismissed } ?? false }
        func until(_ open: Bool, within seconds: Double) async -> Bool {
            for _ in 0..<Int(seconds * 20) where isOpen != open { await pause(0.05) }
            return isOpen == open
        }
        func ask(_ on: Bool, _ number: Int = 0) {
            if kind == .steadyItem { wish.item = on ? Thing(id: number) : nil } else { wish.shown = on }
        }
        await pause(0.4)
        var lost: [Double] = []
        for (number, wait) in waits.enumerated() {
            ask(false)
            _ = await until(false, within: 2)
            await pause(0.9)
            ask(true, number * 2)
            guard await until(true, within: 3) else { lost.append(-1); continue }
            await pause(0.7)
            ask(false)
            await pause(wait)
            ask(true, number * 2 + 1)
            // The one that was going away must be gone before the answer counts.
            await pause(1.1)
            if !(await until(true, within: 1.4)) { lost.append(wait) }
        }
        return lost
    }

    func test_opensHoweverSoonItIsAskedForAgain() async throws {
        for (kind, wide) in [(Kind.steady, false), (.steadyItem, false), (.steady, true), (.steadyItem, true)] {
            let lost = try await lost(kind, wide: wide, waits: [0.1, 0.35])
            XCTAssertEqual(lost, [], "\(kind.rawValue), \(wide ? "beside" : "as a sheet")")
        }
    }

    private struct TwoTools: View {
        @Bindable var wish: Wish

        var body: some View {
            HStack(spacing: 60) {
                Text("Uno").frame(width: 80, height: 44).steadyPopover(isPresented: $wish.shown) { panel("uno") }
                Text("Dos").frame(width: 80, height: 44).steadyPopover(isPresented: $wish.other) { panel("dos") }
            }
            .sheet(isPresented: $wish.sheet) { panel("hoja") }
        }

        private func panel(_ text: String) -> some View {
            Text(text).frame(width: 240, height: 320).presentationCompactAdaptation(.sheet)
        }
    }

    /// The tool beside it, tapped while the panel of the first one is still going away.
    func test_theToolBesideIt_opensWhileTheFirstPanelGoesAway_andStaysClosedOnceClosed() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        for wide in [false, true] {
            let what = wide ? "beside" : "as a sheet"
            let window = UIWindow(windowScene: scene)
            let wish = Wish()
            let host = UIHostingController(rootView: TwoTools(wish: wish))
            window.rootViewController = host
            window.traitOverrides.horizontalSizeClass = wide ? .regular : .compact
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            await pause(0.4)
            var open: UIViewController? { host.presentedViewController.flatMap { $0.isBeingDismissed ? nil : $0 } }
            for wait in [0, 0.1, 0.35, 0.6] {
                wish.shown = true
                for _ in 0..<60 where open == nil { await pause(0.05) }
                let first = try XCTUnwrap(open, "\(what): the first one opens")
                await pause(0.6)
                wish.shown = false
                await pause(wait)
                wish.other = true
                let asked = ContinuousClock.now
                for _ in 0..<50 where open == nil || open === first { await pause(0.05) }
                print("R1 two tools, \(what), after \(wait) s: \(ContinuousClock.now - asked)")
                let second = try XCTUnwrap(open, "\(what), after \(wait) s: the second one opens")
                XCTAssertFalse(second === first)
                XCTAssertFalse(wish.shown)
                await pause(0.6)
                // Closed on its own side, as by a finger: told to SwiftUI at the end only.
                second.dismiss(animated: true)
                await pause(1.6)
                XCTAssertFalse(wish.other, "\(what), after \(wait) s: closed is closed")
                XCTAssertNil(host.presentedViewController, "\(what), after \(wait) s: and it does not come back")
            }
        }
    }

    /// Closed by the reader's own finger, with the page behind it in use: a tap that comes while it
    /// goes away opens it again.
    func test_closedByAFinger_andAskedForAgainAtOnce_opens() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        for (kind, wide) in [(Kind.steady, false), (.steady, true), (.steadyItem, false), (.steadyItem, true)] {
            let window = UIWindow(windowScene: scene)
            let wish = Wish()
            let host = UIHostingController(rootView: Screen(kind: kind, wish: wish))
            window.rootViewController = host
            window.traitOverrides.horizontalSizeClass = wide ? .regular : .compact
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            await pause(0.4)
            let finger = try XCTUnwrap(SyntheticFinger(window: window))
            var isOpen: Bool { host.presentedViewController.map { !$0.isBeingDismissed } ?? false }
            var id = 0
            func ask() {
                id += 1
                if kind == .steady { wish.shown = true } else { wish.item = Thing(id: id) }
            }
            for wait in [0.05, 0.15, 0.3, 0.45] {
                let what = "\(kind.rawValue), \(wide ? "beside" : "as a sheet"), \(wait) s after it was closed"
                ask()
                for _ in 0..<60 where !isOpen { await pause(0.05) }
                await pause(0.7)
                let panel = try XCTUnwrap(host.presentedViewController?.view, "\(what): it opens")
                let place = panel.convert(panel.bounds, to: window)
                if wide {
                    finger.tap(at: CGPoint(x: place.midX, y: place.minY > 80 ? 40 : window.bounds.maxY - 40))
                } else {
                    finger.swipe(from: CGPoint(x: place.midX, y: place.minY + 8), by: CGVector(dx: 0, dy: 300), steps: 8)
                }
                for _ in 0..<20 where isOpen { await pause(0.01) }
                XCTAssertFalse(isOpen, "\(what): the finger closes it")
                await pause(wait)
                print("R1 finger, \(what): \(host.presentedViewController == nil ? "gone" : "still going away")")
                ask()
                for _ in 0..<50 where !isOpen { await pause(0.05) }
                await pause(1)
                XCTAssertTrue(isOpen, "\(what): it opens again, and stays")
                if kind == .steadyItem { XCTAssertEqual(wish.seen.last, "cosa \(id)", what) }
                (wish.shown, wish.item) = (false, nil)
                await pause(1.4)
            }
        }
    }

    /// Pulled down a little and let go, it stays, and its button still knows that it is open.
    func test_pulledDownALittle_staysOpen_andClosesWhenTold() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        for kind in [Kind.steady, .steadyItem] {
            let window = UIWindow(windowScene: scene)
            let wish = Wish()
            let host = UIHostingController(rootView: Screen(kind: kind, wish: wish))
            window.rootViewController = host
            window.traitOverrides.horizontalSizeClass = .compact
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            await pause(0.4)
            let finger = try XCTUnwrap(SyntheticFinger(window: window))
            (wish.shown, wish.item) = (kind == .steady, kind == .steady ? nil : Thing(id: 1))
            for _ in 0..<60 where host.presentedViewController == nil { await pause(0.05) }
            await pause(0.7)
            let panel = try XCTUnwrap(host.presentedViewController, kind.rawValue)
            let place = panel.view.convert(panel.view.bounds, to: window)
            for pull in [60.0, 140] {
                let start = CGPoint(x: place.midX, y: place.minY + 8)
                finger.drag(through: [start, CGPoint(x: start.x, y: start.y + pull), CGPoint(x: start.x, y: start.y + 4)])
                await pause(1)
                XCTAssertTrue(host.presentedViewController === panel && !panel.isBeingDismissed, "\(kind.rawValue): it stays")
                XCTAssertTrue(kind == .steady ? wish.shown : wish.item != nil, "\(kind.rawValue): and is known to be open")
            }
            (wish.shown, wish.item) = (false, nil)
            await pause(1.4)
            XCTAssertNil(host.presentedViewController, "\(kind.rawValue): it closes when told")
        }
    }

    /// Flicked down and caught again on its way: whether it goes on (as it did on iOS 27.2 each time)
    /// or can be brought back, its button knows.
    func test_flickedDown_andCaughtOnItsWay_isKnownToBeOpenOrNot() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        for kind in [Kind.steady, .steadyItem] {
            for wait in [0.0] {
                let what = "\(kind.rawValue), caught after \(wait) s"
                let window = UIWindow(windowScene: scene)
                let wish = Wish()
                let host = UIHostingController(rootView: Screen(kind: kind, wish: wish))
                window.rootViewController = host
                window.traitOverrides.horizontalSizeClass = .compact
                window.makeKeyAndVisible()
                defer {
                    window.isHidden = true
                    window.rootViewController = nil
                }
                await pause(0.4)
                let finger = try XCTUnwrap(SyntheticFinger(window: window))
                var isWanted: Bool { kind == .steady ? wish.shown : wish.item != nil }
                (wish.shown, wish.item) = (kind == .steady, kind == .steady ? nil : Thing(id: 1))
                for _ in 0..<60 where host.presentedViewController == nil { await pause(0.05) }
                await pause(0.7)
                let panel = try XCTUnwrap(host.presentedViewController, what)
                /// Where its top edge is now, on its way too.
                func top() -> CGFloat {
                    sequence(first: panel.view.layer, next: \.superlayer).prefix { $0 !== window.layer }.reduce(0) {
                        $0 + ($1.presentation() ?? $1).frame.minY - ($1.presentation() ?? $1).bounds.minY
                    }
                }
                let start = CGPoint(x: panel.view.convert(panel.view.bounds, to: window).midX, y: top() + 8)
                finger.swipe(from: start, by: CGVector(dx: 0, dy: 120), steps: 4)
                await pause(wait)
                let (caughtAt, wasLeaving) = (top(), panel.isBeingDismissed)
                finger.drag(through: [CGPoint(x: start.x, y: min(caughtAt + 24, window.bounds.maxY - 4)), CGPoint(x: start.x, y: start.y)])
                await pause(1.5)
                let isOpen = host.presentedViewController === panel && !panel.isBeingDismissed
                print("R1 \(what), \(Int(caughtAt - start.y)) pt lower\(wasLeaving ? ", leaving" : ""): \(isOpen ? "it came back" : "it went"), wanted \(isWanted)")
                XCTAssertEqual(isWanted, isOpen, what)
                (wish.shown, wish.item) = (false, nil)
                await pause(1.4)
                XCTAssertNil(host.presentedViewController, "\(what): it closes when told")
            }
        }
    }

    /// Chosen in the list of versions, and the button tapped again while the list goes away.
    func test_aVersionChosen_isChosen_howeverSoonItsButtonIsTappedAgain() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        let was = StudyTabsLayoutTests.setAccessibilityAutomation(true)
        defer { if let was { StudyTabsLayoutTests.setAccessibilityAutomation(was) } }
        func find(_ label: String, in view: UIView) -> NSObject? {
            StudyTabsLayoutTests.accessibilityNodes(in: view).first { $0.accessibilityLabel?.contains(label) == true }
        }
        let modules = ["Prueba A", "Prueba B"].map {
            ModuleInfo(path: "/prueba/\($0).bbli", filename: "\($0).bbli", title: $0, abbreviation: "", kind: .bible, encrypted: false, hasStrongs: false, version: 1)
        }
        for wide in [false, true] {
            let what = wide ? "beside" : "as a sheet"
            var chosen: [String?] = []
            let window = UIWindow(windowScene: scene)
            let menu = ModulePickerMenu(title: "Biblia", kind: .bible, modules: modules, selectedPath: modules[0].path) { chosen.append($0) }
            let host = UIHostingController(rootView: menu.environment(ThemeManager()).environment(\.espadaWideWindow, wide))
            window.rootViewController = host
            window.traitOverrides.horizontalSizeClass = wide ? .regular : .compact
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            await pause(0.4)
            let button = try XCTUnwrap(find("Biblia:", in: host.view), "\(what): the button")
            XCTAssertTrue(button.accessibilityActivate())
            for _ in 0..<60 where host.presentedViewController == nil { await pause(0.05) }
            await pause(0.8)
            let list = try XCTUnwrap(host.presentedViewController, "\(what): the list opens")
            XCTAssertTrue(try XCTUnwrap(find("Prueba B", in: list.view), "\(what): the row").accessibilityActivate())
            await pause(0.15)
            XCTAssertTrue(button.accessibilityActivate())
            await pause(2)
            XCTAssertEqual(chosen, [modules[1].path], what)
        }
    }

    /// Asked for while something else is open and stays open. A panel stays, and the other one is
    /// given up: it does not come by itself once the first is closed. For a sheet SwiftUI makes
    /// room for what was asked for last. Either way one is open, and the other knows that it is not.
    func test_askedForWithSomethingElseOpen_oneIsOpen_andNothingComesLater() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        for (wide, isSheet) in [(false, false), (true, false), (false, true), (true, true)] {
            let what = "\(isSheet ? "a sheet" : "a panel") in the way, \(wide ? "beside" : "narrow")"
            let window = UIWindow(windowScene: scene)
            let wish = Wish()
            let host = UIHostingController(rootView: TwoTools(wish: wish))
            window.rootViewController = host
            window.traitOverrides.horizontalSizeClass = wide ? .regular : .compact
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            await pause(0.4)
            if isSheet { wish.sheet = true } else { wish.shown = true }
            for _ in 0..<40 where host.presentedViewController == nil { await pause(0.05) }
            let first = try XCTUnwrap(host.presentedViewController, what)
            await pause(0.2)
            wish.other = true
            // (It is asked for during 5 s.)
            for _ in 0..<130 where isSheet ? host.presentedViewController === first || wish.sheet : wish.other { await pause(0.05) }
            await pause(0.9)
            XCTAssertEqual(host.presentedViewController === first, !isSheet, what)
            XCTAssertEqual(host.presentedViewController?.isBeingDismissed, false, "\(what): one is open")
            XCTAssertEqual([wish.shown, wish.sheet, wish.other], [!isSheet, false, isSheet], what)
            (wish.shown, wish.sheet, wish.other) = (false, false, false)
            await pause(1.8)
            XCTAssertNil(host.presentedViewController, "\(what): and nothing comes after it")
        }
    }

    /// What iOS does by itself, for the record. `TEST_RUNNER_ESPADA_POPOVERS=1`.
    func test_whatIOSLosesByItself() async throws {
        guard ProcessInfo.processInfo.environment["ESPADA_POPOVERS"] != nil else { throw XCTSkip("by hand") }
        for (kind, wide) in [(Kind.plain, false), (.sheet, false), (.plain, true)] {
            let lost = try await lost(kind, wide: wide, waits: [0, 0.05, 0.1, 0.2, 0.3, 0.45, 0.6])
            print("R1 \(kind.rawValue) \(wide ? "beside" : "as a sheet") loses after \(lost)")
        }
    }
}
