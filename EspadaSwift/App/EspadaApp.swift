import SwiftUI
import UIKit

@main
struct EspadaApp: App {
    @State private var store = ModuleStore()
    @State private var session = StudySession()
    @State private var themes = ThemeManager()
    @State private var chrome = ChromeScrollController()
    @State private var voice = VoiceReader()
    @State private var explainer = Explainer()
    /// Cold start only: parchment splash until first chapter is ready.
    @State private var showColdSplash = true

    /// Keep splash up long enough to see the scroll open/close (animation ~1.55s).
    private static let coldSplashMinimumSeconds: TimeInterval = 2.4
    private static let coldSplashFadeSeconds: TimeInterval = 0.55

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                    .environment(store)
                    .environment(session)
                    .environment(themes)
                    .environment(chrome)
                    .environment(voice)
                    .environment(explainer)
                    .preferredColorScheme(themes.theme.preferredColorScheme)
                    .tint(themes.theme.accentInk)

                if showColdSplash {
                    ScrollLoadingView()
                        .transition(.opacity)
                        .zIndex(10)
                }
            }
            // iPhone Duo inner display / iPad: tells popovers and sheets they're in a wide window.
            .espadaWideWindowFlag()
            .onAppear {
                themes.applySystemChrome()
                explainer.voiceIsInTheWay = { voice.takesMemory }
                explainer.stopVoice = { voice.stop() }
                voice.makeRoom = { await explainer.makeRoom() }
            }
            .onChange(of: themes.theme) { _, _ in
                themes.applySystemChrome()
            }
            .task {
                // Point 3: cold-start phase timing (Console / Instruments signposts)
                LaunchProfiler.begin()
                let splashStarted = Date()

                // --- Cold-start critical path (first paint + first chapter) ---
                // Family build only: first launch copies the embedded modules into the library.
                await store.seedBundledModulesIfNeeded()
                LaunchProfiler.mark("bundled_seed")

                // The beta only: what Espada has, before any module is open.
                await store.takeLibrary()
                LaunchProfiler.mark("shared_library")

                // 1) Fast catalog from disk cache (no SQLite Details for known files)
                await store.rescan()
                LaunchProfiler.mark("catalog_rescan")

                // 2) Restore last modules + open the last chapter ASAP
                session.applyDefaultModules(from: store)
                LaunchProfiler.mark("modules_restored")

                await session.reloadChapterSafely()
                LaunchProfiler.mark("first_chapter")

                // Hold splash until minimum duration even if load finished early
                let elapsed = Date().timeIntervalSince(splashStarted)
                let remaining = Self.coldSplashMinimumSeconds - elapsed
                if remaining > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                }
                withAnimation(.easeOut(duration: Self.coldSplashFadeSeconds)) {
                    showColdSplash = false
                }

                // --- Deferred work (battery + RAM): after first chapter is on screen ---
                await Task.yield()
                await session.reloadCompanionSpanishChapter()
                LaunchProfiler.mark("companion_spanish")

                await session.restoreStudyQueries()
                LaunchProfiler.mark("study_queries")

                await Task.yield()
                await session.keepHighlightCopies(in: HighlightCopies())
                voice.goOnWithDownload()
                explainer.goOnWithDownload()
                await store.ensurePreferredSpanishBibles()
                // Family build: «Hijo» (G3588 G5207) needs this index to open υἱός rather than
                // the article, so have it ready before the first word tap on a new phone.
                if store.hasBundledModules, store.seedProblem == nil {
                    store.ensureStrongIndex(
                        interlinearPath: StrongResolve.rankedInterlinearModules(store.modules(of: .bible)).first?.path
                    )
                }
                LaunchProfiler.mark("seed_import")
                LaunchProfiler.end()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                store.handleMemoryPressure()
                // The model first: the rest is what stands on the screen, the text it explains too.
                if !explainer.closeSoon() { session.handleMemoryPressure() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in explainer.pause() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in explainer.leave() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                explainer.comeBack()
                // The beta only: a module was imported or deleted in Espada meanwhile.
                guard !showColdSplash else { return }
                Task {
                    guard await store.takeLibrary() else { return }
                    await store.rescan()
                    session.applyDefaultModules(from: store)
                    await session.reloadChapterSafely()
                }
            }
        }
    }
}

struct RootView: View {
    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes
    @Environment(ChromeScrollController.self) private var chrome
    @State private var tab: AppTab = .bible

    var body: some View {
        TabView(selection: $tab) {
            BibleView()
                .tabItem { Label(AppTab.bible.title, systemImage: AppTab.bible.systemImage) }
                .tag(AppTab.bible)

            CommentaryView()
                .tabItem { Label(AppTab.commentary.title, systemImage: AppTab.commentary.systemImage) }
                .tag(AppTab.commentary)

            DictionaryView()
                .tabItem { Label(AppTab.dictionary.title, systemImage: AppTab.dictionary.systemImage) }
                .tag(AppTab.dictionary)

            LexiconView()
                .tabItem { Label(AppTab.lexicon.title, systemImage: AppTab.lexicon.systemImage) }
                .tag(AppTab.lexicon)

            LibraryView()
                .tabItem { Label(AppTab.library.title, systemImage: AppTab.library.systemImage) }
                .tag(AppTab.library)
        }
        // Tab dock: hide SwiftUI fill so UIKit `UIGlassEffect` (Liquid Glass) shows.
        .toolbarBackground(.hidden, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(themes.theme.preferredColorScheme, for: .tabBar)
        .espadaChromeVisibility(chrome)
        .onChange(of: tab) { _, _ in
            // Always restore dock when switching resources
            chrome.show()
        }
        .onChange(of: session.focusToken) { _, _ in
            chrome.show()
            tab = session.focusedTab
        }
        .onChange(of: session.activePeek?.id) { _, _ in
            // Peek / pickers: keep chrome visible so actions stay reachable
            chrome.show()
        }
        // Global popup: tap Strong / verse inside dict · lex · commentary text
        .sheet(item: Binding(
            get: { session.activePeek },
            set: { session.activePeek = $0 }
        )) { peek in
            StudyPeekSheet(peek: peek)
        }
    }
}

