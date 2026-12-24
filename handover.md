# Espada — Handoff

**Date:** 2026-08-10  
**Author context:** Grok Build session with Kevin (atrejokm301 / aktrejo301@gmail.com)  
**Primary workspace for agent skills:** `~/Downloads/grok-dev-team-2` (AGENTS.md + eight skills)  
**Product code (iOS):** `~/EspadaSwift`  
**Product code (macOS):** `~/Espada3.7`

---

## What Espada is

Offline **Spanish Bible study** — e-Sword-style modules (`.bbli` / `.cmti` / `.dcti` / `.lexi`), no cloud AI.

| Project | Path | Stack | Role |
|---------|------|--------|------|
| **EspadaSwift** | `~/EspadaSwift` | SwiftUI + GRDB, iOS 17+ target (devices on **iOS/iPadOS 27 beta**) | **Active native iPhone + iPad app** |
| **Espada3.7** | `~/Espada3.7` | Tauri 2 + Rust + vanilla UI | **macOS** reference / shipping Mac app |
| EspadaMobile | `~/EspadaMobile` | Capacitor + sql.js | **Legacy** WebView iOS — do not extend unless asked |

**iOS bundle ID:** `com.asignaciondelcielo.espada37swift`  
**Apple Team:** `RV23UF9649` (free Personal Team)  
**Signing:** Apple Development · `aktrejo301@gmail.com`

---

## GitHub (public)

| Repo | URL | Contents |
|------|-----|----------|
| **iOS/iPadOS** | https://github.com/atrejokm301/EspadaSwift | Source, tests, fonts, scripts |
| **macOS** | https://github.com/atrejokm301/Espada3.7 | Release + DMG (not full Tauri source dump necessarily) |
| **Mac DMG download** | https://github.com/atrejokm301/Espada3.7/releases/tag/v3.7.0 | `Espada3.7_3.7.0_aarch64.dmg` (~3.3 MB, **Apple Silicon only**) |

Direct DMG:  
https://github.com/atrejokm301/Espada3.7/releases/download/v3.7.0/Espada3.7_3.7.0_aarch64.dmg

**Note (2026-08-10):** Working tree on EspadaSwift may have **uncommitted pastel highlight** edits (see below). Check `git status` before next push.

```bash
cd ~/EspadaSwift && git status -sb && git log -1 --oneline
```

---

## Devices

| Device | CoreDevice ID | Notes |
|--------|---------------|--------|
| Kevin’s Ayfon 17 PM (iPhone 17 Pro Max) | `35F96986-E00F-5B52-94C1-659989BC4781` | Primary; often available |
| La aipad de Kevin (iPad Pro 12.9 5th gen) | `91C290C1-3077-5D31-97FB-A3B6B84D3F05` | May show locked / unavailable until unlocked |

Both were last successfully Release-installed with pastel highlights (~2026-08-06 evening session). Re-check with:

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun devicectl list devices
```

**OS on devices (when last checked):** iOS / iPadOS **27.0 beta** (build `24A5390f`).  
**Xcode on Mac:** 26.6 · SDK **iPhoneOS 26.5** — deployment target in project may be **27.0** (warns that supported DT range tops at 26.5.99; still builds/installs).

---

## How to build & install (iOS)

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export PATH="$DEVELOPER_DIR/usr/bin:/opt/homebrew/bin:$PATH"
cd ~/EspadaSwift

# Full ship: xcodegen → Release fat LTO → strip → codesign → iPhone + iPad
./build-release.sh

# Install only (app already built)
./sideload-devices.sh
```

**Release recipe (user “goodies” binary):**

- `LLVM_LTO=YES` (**full/fat LTO**, not thin)  
- `-O` / wholemodule · `GCC_OPTIMIZATION_LEVEL=3`  
- arm64 · strip **app binary only** (never SPM `.o`)  

**Not used on iOS:** PGO (that’s optional on **Mac** Espada3.7 via `./build-release.sh --pgo`).

**Gotchas:**

1. Free Apple ID: ~7-day profiles, max ~3 apps — re-sign weekly; keep Xcode → Settings → Accounts signed in.  
2. **Never** change bundle ID for a quick re-sign (creates a second Espada icon).  
3. iPad often fails install if **locked** — unlock, trust developer, same Wi‑Fi/USB.  
4. Closing the Mac lid **sleeps** the machine — agent builds stop.  
5. `open -a Xcode` may fail LaunchServices; use  
   `/Applications/Xcode.app/Contents/MacOS/Xcode &`  
6. Simulator named **EspadaBuild**; with DT 27, **iOS 26.5 simulators may not be valid destinations** until a 27 runtime exists.

---

## Session history (what shipped)

### 2026-11-27 — TestFlight (paid team RV23UF9649)

- **App Store Connect record** created by Kevin ("New App"), bundle ID `com.asignaciondelcielo.espada37swift`
  (now permanent). The App Store "Prepare for Submission / Add for Review" page is **not** needed for TestFlight.
- **Uploaded:** Espada 1.0.1 (build `202611280428`) with the 11 family starter modules embedded, marked
  **internal testers only** (`testFlightInternalTestingOnly`), because the modules are copyrighted. It was processed and an
  internal group "Familia" was set up. Install from TestFlight on a device has **not been confirmed yet**.
- **Testers:** an internal tester must be an App Store Connect user on the team (Users and Access → **People**,
  not Sandbox), must accept the email invite, and must be in the internal group. This build can never go to an
  External Testing group. External testers need a separate build **without** modules (`UPLOAD=1 ./build-testflight.sh`),
  and that build goes through Beta App Review.
- **New files (uncommitted at time of writing):**
  - `build-testflight.sh`: archive → export app-store-connect → check the IPA → upload only with `UPLOAD=1`.
    `WITH_FAMILY_MODULES=1` embeds the modules and forces internal-only. The build number is a UTC timestamp. It uses the
    Xcode account session; there is no API key.
  - `EspadaSwift/PrivacyInfo.xcprivacy`: UserDefaults `CA92.1`, FileTimestamp `C617.1`, no tracking, no collected data.
  - `project.yml`: `ITSAppUsesNonExemptEncryption: false`.
  - `EspadaSwiftTests/AppStoreSubmissionTests.swift`: 3 tests. The full suite ran 477 tests, 0 failures, 27 skipped.
- **Trap:** passing `PRODUCT_BUNDLE_IDENTIFIER` on the xcodebuild command line (as `build-release.sh` and
  `build-family.sh` do) also stamps the app's ID onto `GRDB_GRDB.bundle`. App Store Connect rejects that (ITMS-90685).
  The TestFlight script omits it and checks nested bundle IDs.
- **Same bundle ID everywhere:** a TestFlight install replaces the dev build (iPhone/iPad) or the Ad Hoc family build. The
  library stays, because the seeder skips a non-empty library. resign-apps will later put the dev build back. TestFlight
  builds expire after 90 days.

### 2026-08-06 (major Grok session)

#### A. Deployment target
- Aim: target **iOS/iPadOS 27** (user on betas).  
- Files: `project.yml` → `IPHONEOS_DEPLOYMENT_TARGET` / `deploymentTarget` **27.0**.  
- Caveat: Xcode SDK still 26.5 → warning; device builds OK.

#### B. True Liquid Glass
- Replaced legacy stacked `UIBlurEffect` / ultraThinMaterial chrome with **Liquid Glass**.  
- **Key file:** `EspadaSwift/Core/Theme/EspadaGlass.swift`  
- System nav/tab: `configureWithDefaultBackground()` + soft theme tint — **do not** assign `UIBlurEffect` to `UIBarAppearance.backgroundEffect` (typed as blur-only; **kills** system Liquid Glass).  
- Custom chrome: `.glassEffect` / `UIGlassEffect` for sheets/wide bars.  
- **Reduce Transparency** → solid fallbacks.  
- Tests: `EspadaSwiftTests/EspadaGlassTests.swift`

#### C. Header / button regressions (fixed)
- Too many hairlines + fused header; Recientes + cross-ref **broken** (interactive glass + `GlassEffectContainer` ate hits).  
- **Fix:** one hairline under whole top chrome; context banner = soft card strip only; tools strip = continuous glass bar; chips = **solid elevated** on glass (not interactive liquid glass).  
- Files: `BibleView.swift`, `RecentVersesMenu.swift`, `CrossReferenceSheet.swift`, `ModulePickerMenu.swift` (ContextBanner), `EspadaGlass.swift`

#### D. Chapter swipe morph
- **File:** `EspadaSwift/Features/Bible/ChapterSwipeMorph.swift`  
- **Direction (final):**  
  - Swipe **right → left** (finger left) → **next** chapter  
  - Swipe **left → right** (finger right) → **previous** chapter  
- Animation: soft spring **morph dissolve** (scale/fade/blur + peek labels) — **not** UIPageView fling.  
- Threshold ~72 pt; vertical scroll still wins when dominant.  
- Tests: `EspadaSwiftTests/ChapterSwipeMorphTests.swift`

#### E. Pastel verse highlights
- Same six rawValues (`yellow`…`purple`) so **saved highlights keep working**.  
- Soft pastel RGB swatches + wash behind text.  
- Labels: Amarillo, Verde, Azul, Rosa, Melocotón, Lila.  
- Files: `AppTheme.swift` (`HighlightColor`), `HighlightSheet.swift`, `AppThemeTests.swift`  
- **Installed on iPhone + iPad** Release.  
- **May still be uncommitted** on disk — commit + `git push` if `git status` shows dirty.

#### F. GitHub
- Initialized `~/EspadaSwift` git, pushed **public** `atrejokm301/EspadaSwift`.  
- Created public `atrejokm301/Espada3.7` + release **v3.7.0** with Mac DMG uploaded.

### Earlier (2026-08-04 → 08-05) — still in product
- **Warm Paper** + **High Contrast** themes (keep other palettes pure).  
- **True Tone** reading style: `UIWhitePointAdaptivityStyleReading` in Info.plist / project.yml.  
- **ProMotion:** prefer **120** while scrolling, prefer **~1 Hz** when idle (`ProMotionScroll.swift`).  
- User loves Warm Paper + True Tone indoors; do **not** warp all themes for True Tone.

---

## Key paths (iOS)

```
~/EspadaSwift/
  build-release.sh
  sideload-devices.sh
  project.yml
  handover.md                 ← this file
  EspadaSwift/
    Info.plist
    App/EspadaApp.swift
    Core/Theme/AppTheme.swift      # themes + HighlightColor pastels
    Core/Theme/EspadaGlass.swift   # Liquid Glass
    Core/UI/ProMotionScroll.swift
    Features/Bible/BibleView.swift
    Features/Bible/ChapterSwipeMorph.swift
    Features/Bible/HighlightSheet.swift
    Features/Bible/RecentVersesMenu.swift
    Features/Bible/CrossReferenceSheet.swift
  EspadaSwiftTests/
    AppThemeTests.swift
    EspadaGlassTests.swift
    ChapterSwipeMorphTests.swift
    ReadingFrameRateTests.swift
    …
```

## Key paths (macOS)

```
~/Espada3.7/
  build-release.sh            # optional --pgo
  ui/                         # themes, app.js, styles
  src-tauri/                  # Rust e-Sword layer
  …/bundle/dmg/Espada3.7_3.7.0_aarch64.dmg
```

Modules folder often used: `~/Downloads/for mac espada`

---

## User preferences (product)

- Offline-first Spanish study; Strong’s via **interlinear map** (e.g. iRV) while reading RV1960.  
- Loves **Warm Paper** + system **True Tone**.  
- ProMotion: 120 scroll / ~1 idle.  
- Liquid Glass, but **reliable buttons** over flashy interactive glass on chips.  
- Chapter swipe like a book (left = next).  
- Pastel highlights (soft, not neon).  
- Fat LTO Release “goodies” builds for devices.  
- Sideload iPhone and/or iPad; iPad may need unlock.  
- Public GitHub for source + Mac DMG.

---

## iPhone Duo (foldable) support — 2026-12-05

- The inner display is regular × regular with the phone idiom, yet popover and sheet content still reads a
  compact width. `.espadaWideWindowFlag()` at the WindowGroup root publishes `\.espadaWideWindow`, and every
  wide/narrow decision takes it: `prefersWideChrome(horizontalSizeClass:wideWindow:)` and
  `prefersWidePresentation(wideWindow:)` (the latter where the code used to check iPad alone).
- **Popovers on the Duo have no minimum size.** The Duo keeps a popover or sheet inside one half of the screen.
  Measured from Kevin's screenshot of TestFlight 202612052327: about 435 × 560 pt held sideways (x 21→456,
  y 88→648). A forced minimum wider than that is clipped on both sides. `EspadaAdaptive.passagePopoverSize` and
  `themePopoverSize` give a phone in a wide window no minimum, with an ideal of 360 × 500 (`duoPopoverIdeal`).
  iPad and the other iPhones keep their sizes: passage 640 × 480 min and 720 × 560 ideal; theme 440 × 480 min and
  520 × 540 ideal. (The earlier 520-pt Duo minimum, `passagePopoverMinSize`, is gone. It caused the clipping.)
- **Popover content takes the phone layout on the Duo.** It reads a compact width there, and it only has half the
  screen. `prefersWidePresentedLayout(horizontalSizeClass:)` (regular width or iPad) decides the passage
  picker's split layout and the 🎨 panel's wide layout. `prefersWideChrome` still decides popover-or-sheet and
  the outer chrome.
- **`arrowEdge` names the popover's edge that carries the arrow** (probed on the iOS 27 simulator): `.leading`
  opens to the right of the button, `.top` below it, `.bottom` above, `.trailing` to the left. If the preferred
  size doesn't fit in that direction, UIKit slides the popover over its own button. That was Recientes from the
  rail, with `.top`. Every popover from `BookToolRail` uses `.leading`; `RecentVersesMenu(arrowEdge:)` defaults
  to `.top` for the bar over the list.
- The presentation helpers are single modifier chains, not if/else, so folding doesn't rebuild an open picker.
- Tests:
  - `EspadaSwiftTests/EspadaAdaptiveTests.swift` (25 tests; run on both an iPhone and an iPad simulator).
  - `EspadaSwiftTests/DuoPopoverFitTests.swift` (3 tests): Recientes, the passage picker and the 🎨 panel
    must ask for no more than 360 × 560, 435 × 560 and 435 × 430 (`sizeThatFits`). Each fails on the old
    minimums. Pictures with `TEST_RUNNER_ESPADA_BOOK_SNAPSHOT_DIR`. On the simulator, a `NavigationStack` in a
    test window keeps the screen's 84-pt right inset clear even where the window reports none, so the test
    window is made that much wider; the dark band at the right of those pictures is the simulator's.
  - The simulator's screen is compact width, so a real Duo popover adapts to a sheet there. The device must
    confirm placement.
- Screenshots: `devicectl device capture screenshot` grabs the outer (primary) display. For the inner one, pass
  `--display-unique-id` with the ID from `devicectl device info displays` (the live one has `active: true`).
- Still to check on the device:
  - [ ] Inner display upright: the book picker popover fits, and so does the RV60a version sheet.
  - [ ] Fold and unfold with the book picker open: the picker stays and typed search text is kept (this is UIKit's
        popover↔sheet switch; the tests only change SwiftUI's size classes).
  - [ ] Inner display sideways: Recientes, the book picker and 🎨 from the rail open to the right of it, whole,
        nothing cut off (fixed after Kevin's 202612052327 screenshot; not yet seen on the device).
  - [ ] The root flag wiring is covered only by these device checks (no test hosts the app root).
- Found on the device (2026-12-05, TestFlight 202612052250): held sideways, the RV60a version **sheet** is about
  460 pt wide (left half), and its forced 520 pt minimum cut off both sides. The version sheet now gets the
  popover minimum on iPad only.
- Found on the device (TestFlight 202612052327): Recientes from the rail was cut off on both sides and slid
  over its own button (the half-screen room against a 520-pt minimum, plus `arrowEdge: .top`). Fixed as above.

## Shapes: pills and circles — 2026-12-05

Kevin: "make everything rounded like vista de lectura pills" (after the rail's buttons became circles, which
he liked). The rule (`EspadaShape` in `Core/Theme/EspadaGlass.swift`):
- Every control is a `Capsule`: book tiles, chapter cells, the iPad list's book rows, Recientes rows, text-size
  and font chips, theme swatches, search fields, the version list's chosen row, «Tema y tamaño», and bordered
  buttons (`.buttonBorderShape(.capsule)`).
- Icon-only buttons are circles, and so are the book rail's two text buttons (`BookToolRail.textCircle`).
- A panel that holds several lines (cards, module lists, text boxes, theme tiles) keeps corners of
  `EspadaShape.panelCorner` = 24.
- Left as they were: the selected verse's box (18, it hugs the reading text), the list mode's word strip under
  the bar (a full-width band, not a control) and the loading scroll's paper.
- The Library's 🎨 popover now hangs from the «Tema y tamaño» row's arrows (`attachmentAnchor: .point(.trailing)`,
  `arrowEdge: .trailing`: it opens to their left with the screen's full height). It hung from the whole screen,
  and below the row a sideways iPad or Duo has only about 250 pt (third review).
- Tiles, chips and rows take taps on their whole frame (`.contentShape(Rectangle())`); a capsule alone leaves its
  corners dead. The chosen row in the version list keeps 8 pt off the sheet's edges.
- Five quick text sizes everywhere (14, 18, 24, 32, 50): six in iPad's half-width card made upright ovals.
- **Tool rail taps (build 202612060139):** each rail button takes taps across the rail and the page edge
  beside it (x 0–92) and halfway into the 10 pt gap to the next (`BookToolRail.hitArea`, a `ToolHitArea`
  passed down as `\.espadaToolHitArea`); the bar over the list keeps plain circles; the gaps between groups
  still swallow taps across that width. Tests: `BookToolRailHitAreaTests`. Kevin: "that is good". It was a
  guess at "it isn't as responsive", which turned out to be the verse taps below.
- **Verse taps in study mode (Kevin 2026-12-05: in Libro selecting a verse to look its words up "never changes,
  and if it does take forever"; in the list "it still does lag but just a bit"). Two causes, both fixed in
  TestFlight 202612060247. Kevin on the Duo: "yes its better" (2026-12-05 ~22:00), then "keep working on the
  apps performance":**
  1. *Selection layer.* `RedLetterText` had `.textSelection(.enabled)`, and on iOS 27 that lays a UIKit
     `TextSelectionInteractionView` over every verse on screen (UITextTapRecognizer ×2, tap-and-a-half, loupe):
     every finger met it before the verse's `onTapGesture`. Same in the book and the list. Now
     `VerseRowView` passes `allowsSelection: false`; copying moved to the long-press sheet's bar
     («Copiar versículo», `VerseCopyText`: the verse, then «Mateo 23:5 (RV60a)»). Partial-verse selection,
     Look Up and Translate on verse text are gone (StudyPeekSheet, lexicon and notes keep selection).
     Test: `test_verseText_carriesNoTextSelectionLayer_inTheBookOrTheList` (with a positive control; fails
     with selection back on).
  2. *Book only: the study verse jumped.* The verse open for study was never cut (`breaks(inTexts:)` only cuts
     inside a text of 3+ lines, and the study verse is a text per word), so a tapped verse that ran over a
     page moved whole to the next page, leaving a blank under the finger, or turned the spread by itself. Now
     it is cut between its rows of words (`BookPagination.rowBreaks`), unless it has section titles over it
     (a cut could strand the title). Real RV60a Mateo 23: taps 1–5 all stay on spread 0 (before: tap 5
     turned to spread 1). Tests: `test_rowBreaks_*`, `test_studyTap_onAVerseRunningOverThePages_keepsItWhereItWasTapped`
     (fails with the old rule). The pages still re-cut on every study tap (the study verse is taller). The
     tests check the page a verse begins on, not how far it moves on it: when the verse left behind is above
     the tapped one on the spread, it shrinks and slides the tapped verse up a line or so (across the page if
     the tapped verse begins near a page's top). If Kevin says "it still moves", that is the lead.
  - Measured and ruled out (simulator, Debug, Kevin's own modules copied to a scratch folder via
    `ESPADA_PROBE_DIR`): main-thread cost per tap 50–90 ms in the book, 35–95 ms in the list; panes settled in
    ~230 ms in both. The per-tap work is not what differs. Probes: `test_probe_realModules_verseTap_bookVsList`,
    `test_probe_realChapter_studyTaps_whereTheBookGoes` (skipped without the modules).
  - Still true, a lead if it lags: a tap re-renders every verse view (each reads `session.verse`), including
    the book's hidden measuring column.
  - Code review found one Major, fixed: with the study verse cut, tapping the lines a
    verse carries over from the spread before turned the book back to where the verse begins
    (`spreadToShow` resolves a verse to its first page). `spreadToShow` now takes `current`: while the selected
    verse still shows on the spread that was on screen, that spread stays
    (`test_spreadToShow_keep_tappedLinesCarriedOver_stayOnTheirSpread`,
    `test_studyTap_onLinesCarriedOverFromTheSpreadBefore_staysOnThisSpread`, which fails without it). Also fixed:
    row cuts only when the words are actually drawn in rows (tokens loaded); a study verse with titles before
    *or after* it (the next chapter's) stays whole; the copy is the text as drawn
    (`RedLetterText.runs`, no Strong codes); VoiceOver action «Resaltar o copiar» on each verse; the sheet test
    now finds the copy button in the bar; `test_hitArea_endsBeforeThePageText` ties the rail's 92 pt hit area
    to the text's 96 pt start. Left as is: the copy's reference comes from the session's place (as the sheet's
    title and the highlight do), and a verse longer than a whole spread still anchors to where it begins.
  - After 202612060247 (in the next build): the copy collapses the double spaces the drawn text leaves where a
    Strong code was dropped (red-letter Bibles with Strong numbers; RV60a copies clean already).
    `VerseCopyTextAsDrawnTests`.
  - Unverified: the VoiceOver action «Resaltar o copiar» was never exercised; nothing here sent a real touch.
- Known, not fixed: turning the phone with 🎨 open can still take its button away (opened upright from the bar,
  then sideways: the bar hides; or the rail's panel, then upright). The panel just goes.
- `espadaGlassButtonStyle()` has no callers today; its fallback is capsule-shaped for when it gets one.

## Book spread on the Duo's inner display — 2026-12-05

Kevin asked for Kindle-style reading on the inner display: held open sideways, the chapter shows as two pages.
Upright, on the outer display and on every other device, the normal scrolling list stays.

- **Choice:** Libro or Desplazamiento, in 🎨 Apariencia → «Vista de lectura» and on the 📖 button. Both use
  `@AppStorage(BookLayoutPolicy.enabledKey)` = `espada.bookLayout`, on by default. When the book shows:
  `BookLayoutPolicy.isAvailable` (a wide window, not an iPad, wider than tall).
- **Files:**
  - `Features/Bible/BookLayout.swift`: the pure logic (pagination, landings, running heads, geometry).
  - `BookSpreadView.swift`: the view, plus `BookReaderState`, which outlives the view across chapter loads.
  - `BookToolRail.swift`: the tool column at the left.
  - Small edits to `BibleView`, `ChapterSwipeMorph` (`commit(_:)`), `StudySession`
    (`lastPresentedChapterKey` is `private(set)`), `ChromeScrollController` (`keepsTabBarVisible`) and
    `ThemePickerView`.
- **Pages fill like a book:** a hidden pass measures every verse at the page width and reads its line extents
  (`Text.LayoutKey`). A page may end between two lines of one text, keeping 2 lines above and 1 below, and never
  through another text's line. Each page is a clipped window onto one long column.
- **Not possible in SwiftUI:** justified text and hyphenation. The text is ragged-right, and Kevin was told.
- **Tools (Kevin's ask after trying build 202612052250):** they no longer hide and show over the text. In book
  mode the navigation bar is hidden and every tool stands in `BookToolRail` at the left edge: book and chapter,
  recent verses, cross references, the Bible, 🎨, book and study toggles, ‹ ›. The rail mirrors the system tab
  rail at the right. It reaches the pages as a leading `.safeAreaInset`, and the pages read it as
  `safeAreaInsets.leading`. The rail's tap-swallowing background covers only its 60-pt button column, so the
  page-turn strip beside it (x 0–16 and 76–92) still turns the page.
- **Word/Strong banner in book mode:** drawn by `BookSpreadView.selectionBanner` in the running heads' band,
  centred on the spine, one line, with a ✕ that clears the selection. The heads fade out while it shows. Its
  Dynamic Type stops at `.large`: the band is sized for the heads' fixed 11 pt, and a bigger banner spilled onto
  the first line.
  `BibleView.topChrome` no longer shows it in book mode. A render test checks that the text area doesn't change
  when a long word is selected.
- **🎨 Libro/Desplazamiento:** where the choice takes away the button the panel opened from (the rail; the
  list's bar while the book can show), `ThemePickerView(closesForReadingView:)` closes the panel and applies the
  choice in `onDisappear`, once it is gone. The first fix called `dismiss()` and wrote the setting in the same
  update, which still pulled the anchor away mid-close (second review). Elsewhere (Biblioteca, the inner display
  upright) the choice applies at once and the panel stays open.
- **Book or list is decided on the whole window:** `BibleView.onGeometryChange` reports the size plus the safe
  area, which is the same in both modes. The size inside the safe area changed with the switch itself.
- **Every rail button is a circle** (Kevin: "make them circles !!", 2026-12-05). The icon buttons are 38 pt.
  The book-and-chapter and Bible buttons are 48 pt (`BookToolRail.textCircle`): «Mt» over «23» on a filled
  circle, and the version's short name (`displayName`, e.g. «RV60a») or the books icon while none is chosen.
  `ModulePickerMenu(compact: true)` draws that circle; everywhere else it is the usual pill.
  `test_toolRail_bibleButton_staysACircle_whateverTheName` checks it stays 48 × 48 for short, long and missing
  names (a title with no short name is cut to «Una ver…»).
- **Turns:** swipe, or tap a page's outer edge. A turn over a chapter's edge is tracked
  (`beginChapterTurn`): turned back, the previous chapter opens on its last spread. That spread stays through
  re-layouts until a page is turned, even if the chapter still on screen is measured again meanwhile. A verse or
  start landing clears that pin (`pinnedToEnd`), and a cancelled turn only reverts if it is back at the chapter
  it left (`cancelChapterTurn(backAt:)`).
- **Window insets** are kept in `BookReaderState`, and nothing is laid out before they are known. That avoids a
  provisional layout that moved the landing.
- **Tests:**
  - `EspadaSwiftTests/BookLayoutTests.swift`: pure logic and `BookReaderStateTests`.
  - `BookSpreadRenderTests.swift`: hosts the spread at 951 × 669, and a whole `BibleView` in book mode with
    placeholder verses from the chapter cache. Pass `TEST_RUNNER_ESPADA_BOOK_SNAPSHOT_DIR=<dir>` to xcodebuild
    to save pictures.
  - The simulator can't be unfolded from the command line, so these hosted tests stand in for it.
- **Device probe:** launch a dev build with `-EspadaBookProbe YES`. It writes the fold regions and insets to
  `Library/Caches/book-probe.log`.
- **Still to check on the device:**
  - [ ] The tool rail and its popovers.
  - [ ] Whether the right-edge page tap still works beside the system tab rail.
  - [ ] Turning back across a chapter lands on its last page.
  - [ ] The version sheet is no longer clipped.
  - [ ] The word banner sits in the heads' band clear of the status bar, and ✕ clears it.
  - [ ] A tap just beside the rail turns the page back.
  - [ ] Switching Libro/Desplazamiento from 🎨 closes the panel and switches cleanly.
  - [ ] The fold's crease doesn't cut through the word banner (it is centred on the spine). If it does, move it
        over one page's head.
  - [ ] Biblioteca → «Tema y tamaño» on the inner display, sideways and upright: the panel opens to the left of
        the row's arrows, whole.
  - [ ] Study mode in Libro: a tap on a verse selects it at once, words tappable, and it stays where it was
        tapped (also one that runs over the page). In the list: no lag on a verse tap.
  - [ ] Long-press a verse → the sheet's copy icon (top right) copies «verse + Mateo 23:5 (RV60a)»; the sheet
        is laid out right on the Duo (the simulator laid its bar out oddly, in a window wider than its screen).
  - [ ] The ✕ of the word banner still clears it, and the rail buttons still take near-misses.

### Page turns skipping to the next chapter — 2026-12-06

Kevin (Duo, TestFlight 202612061330) reported two things:
- A page turn "goes to the next chapter instead of the continuation of the chapter", with swipes and with the
  rail's ‹ ›.
- "sometimes when it does get to the end of the chapter it gets stuck and does not go to the next chapter
  regardless of what I do".

On TestFlight as Espada 1.0.1 (202612070331), uploaded 2026-12-06 22:33 (internal only, family modules). Nothing
below has been tried on the phone yet. Everything was found and checked in the simulator. A first upload try at
22:06 stopped at the export with "No Accounts" while the Mac's screen was locked, and Xcode's account list then
read empty. After Kevin unlocked the Mac and signed in again, it went up.

**Kevin on the Duo, same evening:** "it is working better"; "So far nothing is being skipped but will keep looking
out for bugs", then: "no skipping or getting stuck".

**Backup:** `~/Documents/EspadaSwift-backups/2026-12-06-page-turns.tar.gz` (untracked files, a patch against b2358d6,
this file). A restore into a clean copy matched the working tree.

- **Likely cause 1, a memory warning (reproduced by sending one in the simulator; whether one reached the Duo is
  unknown, since warnings leave no report):**
  - `StudySession.handleMemoryPressure()` cut a chapter of more than 40 verses to the 17 around the selected
    verse, set `lastPresentedChapterKey` to nil and cleared the study verse's tokens. Nothing loaded the
    chapter again.
  - After page turns the selection is still verse 1, so the book paginated the chapter as verses 1–9: "Fin del
    capítulo", and the next turn went to the next chapter. With his RV60a, Mateo 24 (51 verses) went from 20
    pages to 4.
  - Without its key, the book also took the old chapter's verses for the next chapter's during a turn.
  - Fix: the memory warning keeps the chapter on screen whole, with its key, its tokens and its companion
    Spanish text. Caches still drop.
- **Cause 2, the arrows:** the rail's ‹ › were «Capítulo anterior/siguiente». In the book they now turn pages
  («Página anterior/siguiente»): `BookReaderState.turnPage`, the same path as a tap on a page edge.
  - The turn logic moved from `BookSpreadView` into `BookReaderState` (`turnPage`, `performTurn`, `settleMorph`,
    the key helpers) so the rail can reach it.
  - The list's toolbar keeps its chapter chevrons.
- **Likely cause 3, for "stuck": swipes on blank parts of the page did nothing (reproduced with real touches):**
  - Only the text took a swipe. Dead areas were under a page's last lines, all of the right page when a chapter
    ends on the left one, and the 56-pt gutter between the pages on every spread.
  - A chapter's last spread is mostly blank, which fits "stuck at the end".
  - It doesn't explain everything: the old › called `nextChapter()` directly, so if Kevin pressed it while
    stuck, it should have worked.
  - Fix: `.contentShape(Rectangle())` on the whole spread, before `.espadaChapterSwipeMorph`.
- **From the code review:**
  - **A chapter without pages:** one the Bible lacks (NT-only Bible, back from Mt 1), or a failed load. The screen
    shows a message instead of pages, so a turn into it never lands and its fade would block every later tap.
    `turnPage` skips the fade there, and the arrows go on by chapter (`showsMessageInsteadOfPages`, the same test
    `BibleView` uses). With no Bible chosen, the arrows do nothing.
  - **No turn while another chapter loads** (`presentedKey == requestedKey` guard). With Reduce Motion a second
    tap used to skip a chapter.
- **Tests** (each fails with its fix reverted):
  - `test_memoryWarning_keepsTheWholeChapter_andThePlaceInTheBook`
  - `test_turnPage_turnsWithinTheChapter_overItsEdges_andThePageComesBack`
  - `test_turnPage_atTheBiblesFirstAndLastPage_staysPut_andThePageComesBack`
  - `test_turnPage_whileTheNextChapterLoads_doesNotTurnAgain`
  - `test_turnPage_intoAChapterWithoutPages_theArrowsStillGoOn`
  - `test_turnPage_withNoBibleChosen_staysPut`
  - `test_bibleScreen_bookView_railArrows_turnPages_notChapters`
  - `test_swipe_onABlankPartOfThePage_turnsIt`
  - `test_swipe_inALongChapter_turnsOneSpreadAtATime`
  - Also `test_probe_realBibleScreen_pageWalk`, which walks Kevin's RV60a with his study modules
    (`ESPADA_PROBE_DIR`). Options: `ESPADA_WALK_START=40:24`, `ESPADA_WALK_STEPS`, `ESPADA_WALK_MEMORY_AT=<step>`,
    or `ESPADA_WALK_MEMORY_DURING=1 ESPADA_WALK_MEMORY_EVERY=<n>`.
  - Full suite: 632 tests, 0 failures, 35 skipped (they need module files).
- **Real touches in hosted tests:** `SyntheticFinger` (end of `BookSpreadRenderTests.swift`) builds IOHIDEvent
  digitizer events and hands them to `UIApplication._enqueueHIDEvent` with the window's `_contextId`, as WebKit's
  test runner does. They go through UIKit's hit-testing and SwiftUI's gesture recognizers.
  - The iPhone Duo simulator's screen is the folded one, 466 × 678 pt, and touches only land on it. Move the
    window left (`frame.origin.x`) to reach its right half.
- **Accessibility in hosted tests:** `_AXSSetAutomationEnabled(1)` from `/usr/lib/libAccessibility.dylib`
  makes SwiftUI build its accessibility tree in the unit-test host, so buttons (`accessibilityActivate()`) and
  custom actions can be run. The tests put it back as it was (`_AXSAutomationEnabled`).
- **The simulator stalls for about 3 s** the first time a test process draws the glass and blur effects
  (shader compilation). The stall moves around: a page tap during it is dropped on purpose, since a turn is
  still under way. The tests read the footer only once it has stopped changing (`settledFooter`) and wait
  generously.
- **Seen, not fixed:** a section title of three or more lines can be cut between its lines, leaving its last
  line alone at the top of the next page (Mateo 23:37, «…13.34-35)»).

## Study panes with the full library — 2026-12-05

> **On TestFlight as Espada 1.0.1 (202612061330)**, uploaded 2026-12-06 08:33 (internal only, family modules).
> A first try at 23:38 the night before stopped at the export step with "No Accounts", so nothing was sent. The
> Mac's screen was locked then and Xcode's account list (`DVTDeveloperAccountManagerAppleIDLists` →
> `IDE.Identifiers.Prod`) read empty. At the upload that worked, the screen was unlocked and the list had one
> account. Kevin had unlocked the Mac and checked Xcode → Settings → Accounts in between, so which of the two
> mattered is still unknown.

Kevin after 202612060247: "keep working on the apps performance" (and no more reports). All numbers below
are from the Mac simulator, optimized build, no sampler attached, using an APFS clone of his phone's library
(633 modules: 300 Bibles, 76 commentaries, 129 dictionaries, 40 lexicons). The Strong index is open and
Multiléxico's section titles are learned, as on the phone. Use them as ratios only: nothing here was timed on
the phone.

- **Why word taps were slow with his library:**
  - Multiléxico's entries for common words are huge: G3588 997 KB, G846 321 KB, G3956 210 KB, G4314 132 KB.
  - Building one entry ran the text pipeline over up to 200 KB, twice (the plain text and the sections).
  - `BibleBooks.resolveBook` folded all 132 book names on every miss. The morphology filter asks it about every
    number in an entry, which made it about two thirds of the build. Now a table folded once
    (`canonicalKeyMap`).
  - Multiléxico opens `<heb>`/`<grk>` hundreds of times without closing them. The language-tag pass scanned to
    the end of the entry from each one, which was 81% of «hacer» (G4160). It now stops at the last closing
    tag, with the same output (`ESwordText.unwrapLanguageTags`).
  - Every `replace` pass and every `<span>` compiled its pattern again. `CompiledPatterns` caches them,
    failures included.
  - The badge probe (245 study modules) ran on the panes' queue. It now has its own queue and connections,
    stops when the tap that asked is cancelled, and skips kinds whose verse or word didn't change.
- **Before → after** (Mateo 23:5, RV60a, Multiléxico, Libro; the list view is the same within ~10%):

  | | Before | After |
  |--|--|--|
  | «Antes» → lexicon in | 790 ms | 254 ms |
  | «hacen» | 753 | 185 |
  | «todas» | 1225 | 298 |
  | «sus» | 967 | 284 |
  | «obras» (G2041) | 395 | 136 |
  | «para» | 1103 | 265 |
  | Verse, then a word after 0.15 / 0.6 / 1.2 s | 1046 / 640 / 985 | 269 / 271 / 277 |
  | Verse tap → panes in | 195 | 128 |
  | Verse tap → badges done | ~1380 (probe on the panes' queue) | ~470 |

  The "before" column is the same test with the three text fixes reverted (the probe fix stayed in). The badge
  figure comes from the earlier run, before the probe moved.
- **Building one entry, stage by stage** (`test_probe_perf_lexiconEntries`): G3956 348 → 229 ms, G3588 342 → 222,
  G4160 376 → 119, G1161 195 → 136. These "before" values were measured with the book-name fix already in, so
  they show only the pattern cache and the language-tag fix; the book-name fix had already taken about two
  thirds off before that. Most of what is left is decoding the sections (~70%), the morphology token scan (~20%)
  and the whitespace passes.
- **How to measure again:** `EspadaSwiftTests/PerformanceProbeTests.swift`. It is skipped unless
  `TEST_RUNNER_ESPADA_FULL_LIBRARY_DIR` names a folder holding `Modules/`, `module-meta-cache.json` and
  `strong-index.sqlite*` (an APFS clone of the backup; never commit it).
  - Pick the phases with `TEST_RUNNER_ESPADA_PERF_PHASES`: `fullbook,fulllist,fullpause,fullword` or
    `lexentries`.
  - Add `-derivedDataPath <scratch> SWIFT_OPTIMIZATION_LEVEL=-O`.
  - `TEST_RUNNER_ESPADA_PERF_HANDSHAKE=1` waits on ready/go files so `/usr/bin/sample` can attach. A
    sampler roughly doubles the times, so never compare a sampled run with an unsampled one.
- **Code review (2026-12-05): approved with comments.** No blocker or major issue. Fixed after it:
  - Answers that may be wrong next time are not kept. If a module was busy, locked, failed to read, or could
    not be opened (`ModuleDatabase.errorMayPass`), the probe says `unsure`, and the map is shown without
    remembering its key.
  - The badge keys compare the real path lists (no more `hashValue`) and include
    `ModuleStore.catalogGeneration`, which goes up on every scan. A module re-imported under the same name
    gets probed again.
  - `probeAvailability` is static (it must not touch the store from `probeQueue`), and a missing file is
    skipped before opening it.
  - `clearSelection()` replaces a probe still running, so the old word's badges can't come back after ✕.
  - Tested: `probeAvailability`'s `unsure`, the key rules (`StudySession.availabilityKeys`) and the catalog
    count. Checked by reading only: that `refreshAvailability` keeps no key for an `unsure` map, and the
    reschedule in `clearSelection()`. Thread Sanitizer run on `ESwordTextTests` + `AvailabilityProbeTests`:
    no reports.
  - Re-measured on the final tree (phases `unsure,fullbook,fullword,fullpause,langcheck`): every number within
    about 20 ms of the table above (badges done 460 ms); 908 real rows, 0 differ. No module in his library
    makes the probe `unsure` (76 commentaries, 129 dictionaries, 40 lexicons).
  - Seen there, not changed: the dictionary badge probe takes about 1.8 s for his 129 dictionaries (one word,
    Mac). It runs after the panes, in the background, and stops on the next tap, so it delays only the
    dictionary badges. Worth a look next.
  - The language-tag bound is a UTF-16 range given to the regex, never a cut of the string, so a combining mark
    after the last `</…>` can't move it. Checked against the whole-text search on 908 real rows: 0 differ.
- **Found, not changed:**
  - The two surrogate-pair passes in `decodeAllHTMLEntities` write `\u{FFFE}` inside raw strings, which ICU
    rejects, so they never ran. An entity for half of a surrogate pair would leave `\u{FFFE}D83D` in the text.
  - «ser» in «ser vistos» has no code of its own (the twin tags the verb on «vistos»), so the lexicon shows
    its note.
- **Next, measured but not done:**
  - Build the entry off `ioQueue` (fetch the raw cell there, decode elsewhere), so one big entry can't hold up
    the next tap's reads.
  - Decode the plain text and the sections in parallel, or each section in parallel.
  - Cache built entries.
  - Cache `rankedInterlinearModules`: about 17 ms of main thread per word tap with 300 Bibles.
  - Study tap: the words swapping in are ~15–20 ms of the ~36 ms first update.

## Study tabs on the Duo — 2026-12-13

> **On Kevin's Duo** since 2026-12-13 14:21, as a dev Release build (bundle version 3:
> `NO_DEVICE_INSTALL=1 ./build-release.sh`, then `devicectl device install`). It replaced TestFlight
> 202612070331. It is not on TestFlight.

Kevin's screenshots showed Diccionarios, Comentarios and Léxicos on the inner display, full screen sideways and in
Split View:
- **The header** was two stacked see-through strips, so the article showed through it and above it.
  - The band over the index column looked lighter: the index list's scroll-edge effect under the glass, not a focus
    highlight.
  - `ContextBanner`'s strip ignored the safe areas, so its second shade bled up and out.
- **Articles and notes** sat flush against the pane's edge.
- **«Volver»** sat on the pane's edge, its chevron ~22 pt from its words. A List gives a Label's icon a column of
  its own.

What changed:
- **`espadaStudyHeader()`** (EspadaGlass.swift): one solid shade, `theme.background` + `theme.card` at
  `chromeStripOpacity`, up to the top and out to both edges, with a hairline under it.
  - The three tabs use it, with `ContextBanner(strip: false)` inside.
  - The glass bar stays for ConcordanceSheet and CrossReferenceSheet.
  - The look changes on every iPhone and iPad too.
- **`espadaSearchFieldCapsule()`** for the search field.
- **`espadaStudyCard()`** + `EspadaShape.studyCardRowInsets` put entries and notes in padded cards. Léxicos
  already had one.
- **`TopicBrowsedList`'s «Volver»** is an HStack, inset like the card under it.

Tests: `StudyTabsLayoutTests` has 8 tests with placeholder text. They host the tabs in three rooms: full screen
951×669, Split View (385 pt between the insets, rail at the left) and folded (466 pt).
- **They check by pixels** that:
  - nothing shows in or above the header;
  - the header is one colour edge to edge;
  - the band over the index matches the rest;
  - cards have room inside;
  - «Volver» lines up with its card;
  - the header still hides the article when the title bar is hidden.
- **Results:** all 8 fail on the old code (47 failures). Full suite: 640 tests, 0 failures, 35 skipped.
- **Simulator quirk:** the Duo sim's main screen is the outer display, and every hosted window about its size gets
  that display's insets (right 84, bottom 34).
  - SwiftUI's inner navigation screen keeps right 84 whatever is tried.
  - So the rooms are 84 pt wider (`hostStrip`), and each test asserts the insets it ends up with.
- **A hosted view needs `.preferredColorScheme` and `.tint`**, as `EspadaApp` sets them. Without them the sim
  draws dark-scheme system colours and a blue tint.

Open:
- **The cut-off book page** in Kevin's third screenshot wasn't reproduced (keyboard, split → full, rotation, tab
  trips). Nothing changed for it.
- **The missing title bar** in the second screenshot: cause unknown, likely `espadaChromeVisibility`. The header is
  tested without it.
- **The lighter band over the index** reproduced only in True Dark in the sim. Check it on the Duo, along with the
  «Índice · N temas» strip.
- **Index widths differ:** Léxicos' index column is 320 pt, Diccionarios' 300.

## Study headers in one row — 2026-12-13 (later)

> **On Kevin's Duo** since 2026-12-13 16:41 (his "Yes install it"): dev Release, bundle version 3,
> `NO_DEVICE_INSTALL=1 ./build-release.sh`, then `devicectl device install` (69/69 + 168/168 bitcode). The library's
> 641 files were unchanged; the settings plist was rewritten by the app at launch (+1 byte). Committed the same day
> at his "yes put it in git". Not on TestFlight.

Kevin's next screenshots (Duo, full screen sideways) showed Léxicos and Comentarios spending ~170 pt of 669 on
three things: the title bar, the module pill alone on a row, and the search (or the scope chips) on another row.
His words: "a lot of space being wasted".

What changed:
- **`StudyHeader`** (Features/Shared/StudyHeader.swift) builds the header for all three tabs from four parts:
  - banner;
  - pill;
  - accessory (the «Índice» button);
  - tools: search + «Buscar» + «Cancelar», or Comentarios' chips + location.
  - It swaps `HStackLayout`/`VStackLayout` inside one `AnyLayout`, so the TextField keeps its identity, focus
    and text when the window changes width. Don't turn this into if/else or ViewThatFits.
- **`StudyHeaderLayout`** (EspadaAdaptivePresentation.swift) picks the arrangement:
  - `.twoRows`, for a compact width or an accessibility text size: the old layout, unchanged to 0.5 pt (tested).
  - `.oneRow`, for a regular width (iPad, the Duo upright, a Max iPhone held sideways): pill and tools on one
    row, title bar kept.
  - `.oneRowWithTitle`, for the Duo's inner display held sideways (wide window, wider than tall, not iPad): the
    title bar is hidden and the tab's title starts the row. The header is ~75 pt instead of ~170.
- **`espadaSidewaysWindow`** is a new environment flag, set by `espadaWideWindowFlag()` at the root. It is true
  when the window, safe areas included, is wider than tall.
- **The context banner** (Diccionarios' «Juan 3:16 · «palabra»») goes under the row when the title is in it, so
  the title stays on top. In two rows it stays above, as before.

- **Comentarios' location** («Mateo 23:1») stays on one line and shrinks to 80% at most beside a long
  commentary name, so the row never grows a second line.
- **Diccionarios rebuilt its search box at every fold.** `body` put the header's `.safeAreaInset` straight
  on `mainArea`, an if/else (index column vs overlay). Every size-class change (fold, unfold, Split View) built
  the TextField anew: the keyboard dropped, the text stayed. Léxicos wraps its content in a `VStack` and never
  had this. Diccionarios now does the same, and keeps the field, focus and text through every change (tested).
  ad97b37 attaches the header the same way, so this is older than the one-row work. That is read from the
  code; the old build was not run.
- **Comentarios had the same flaw, on reloads.** Its notes swap between «Cargando…», the empty state and the
  list on every reload, and the header was rebuilt each time. A module picker opened during a load closed when
  the notes arrived; the new test showed it (2 failures) before `content` got the same `VStack`.
- **Folded or narrowed mid-search**, Diccionarios and Léxicos now bring the index up under the search, as a
  tap on the search does in a narrow window. Before, the keyboard stayed up over the article with no index and
  no «Cancelar» until the next key.

Tests: `StudyTabsLayoutTests` now has 16, run in four rooms: full screen sideways, Split View, folded, and
upright (669 × 951; where the Duo's tab bar sits upright isn't measured). They check:
- **Full screen:**
  - title, pill and tools share one row, and the title bar is hidden;
  - the row starts at the leading inset + 12 and ends 12 pt before the trailing inset (±1);
  - the row ends by top inset + 52 pt;
  - the header, banner aside, ends by top inset + 64 pt.
- **Upright:** the title bar stays, with one row under it.
- **Inside a TabView** with `espadaChromeVisibility`, the title bar stays hidden.
- **Split and folded:** title bar kept, two rows. The pill, the tools, «Índice de temas» and the header's
  bottom sit where the old code put them, within 0.5–1 pt.
- **Turning and folding with text typed:** the search field is the same UIKit object at every step, keeps its
  focus and text, and the title bar hides only when the window is regular and sideways. Each step proves it
  reached the screen (narrow: «Índice», two rows, the index up with «Cancelar»; wide: one row).
- **Comentarios reloading** (`isLoadingCommentary` on, then off) leaves an open module picker open.
- **A long module name:** the pill truncates and the field keeps ≥ 200 pt; a short name shows whole.
- **The rule itself:** sideways Duo, upright, iPad, Max sideways, compact, accessibility sizes.

`EspadaAdaptiveTests.test_sidewaysFlag_followsTheWindowsShape` covers the flag, including a window whose safe
areas tip it from square to sideways. On the old code the full-screen and TabView tests failed (15 failures).
The narrow rooms passed there; their pill and tool positions come from that run. The header-bottom figure for
those rooms comes from reading the old code's paddings; the old code wasn't run to measure it.

Full suite on a temporary Duo simulator, 2026-12-13, after the second review's fixes: 649 tests, 0 failures, 35 skipped
(640 before; +8 layout, +1 adaptive).

## Inner display visuals — 2026-12-22

> **On Kevin's Duo** since 2026-12-22 as the regular app: dev Release, bundle version 4 at 17:54 and version 5, with the
> next section too, at 23:59 (`NO_DEVICE_INSTALL=1 ./build-release.sh`, then `devicectl device install`; 74/74 bitcode).
> The library's 633 modules, the settings and the highlights were compared both times: unchanged. Built first in the worktree
> `~/EspadaSwift-visuals` and tried on the phone as a separate app, "Espada Visual"; Kevin then asked for all of
> it here. Not on TestFlight.

What changed:
- **Four looks for the open book** (`BookLook`, key `espada.bookLook`; Apariencia → «Vista de lectura» → «Estilo del
  libro»): Sencillo (as before), Papel, Cristal, Imprenta. Until one is chosen the book opens in Cristal
  (`BookLook.standard`), the one left on in the separate app when Kevin asked for it here.
  - They exist only where the two-page book does: the Duo's inner display held sideways. The scrolling list is
    always plain (`\.bookLook` defaults to `.actual`).
  - The text keeps its size and its lines per page in all four; only the outer edge differs (`outerClearance`).
  - `BookPagesLayer` is a view of its own, so a page turn redraws the paper and not every verse.
- **The open verse is the same `Text` as every other verse.** It was one view per word, so it grew and pushed the
  page. Now `StudyWordsLayer` lays the taps over the drawn text: `VerseWordMap` finds each token's characters and
  `Text.LayoutKey` says where they are. Tap a word to study it (a ring marks it), hold for the highlight sheet.
  - Strong numbers are small and in colour, on a pill in the open verse. A ring and a pill share the space between
    them and never touch; the stop after a number stands outside its pill.
- **The Bible list** opens beside its button on the inner display, from its first row unless the version in use is
  further down. A search shows its matches from the first one.
- **A panel's keyboard no longer moves the book.** `.ignoresSafeArea(.keyboard)` alone centres content that is taller
  than the room the keyboard leaves; it needs `.frame(minHeight: 0, maxHeight: .infinity)` right before it.
- **The highlight sheet** is as tall as its content, with the verse as its title.
- **With Increase Contrast or Reduce Transparency** the glass controls get the theme's solid background
  (`EspadaGlass`): the tools were dark icons on dark, or see-through in the dark theme.

Bible text (`ESwordText`, `VerseTokenizer`), all older than this round:
- **Words went missing.** The rule that drops a grammar code after `</num>:` also ate the next word. In every module
  on hand a code is glued to the colon (`</num>:NCcSFC`) and a word has a space (`</num>: Sea`). SRV+ lost words in
  almost every verse and one copy of RVR1960+ in one of six; other copies printed the codes instead.
- **Footnote letters** printed as words are now raised marks; Jesus' words are red where the module says so in its own way.
- **The iRV 1960+ interlinear** sets each number before its gloss, the only module that does, so a tapped word opened
  its neighbour's number. `VerseTokenizer.numbersFirst` detects it from the verse; `VerseToken.gloss` carries the word a
  number stands for.

**Speed** with the full library (633 modules, `PerformanceProbeTests`): a word tap and a verse tap take what they did
before this round. An action cannot be compared, so give one only to the view that needs it: the hold action went to
every verse at first, and SwiftUI set the whole page again on each word tap (+15 ms).

Tests: 743 on temporary Duo simulators, 0 failures, 35 skipped (649 before). New: `BookLookTests`, `EspadaControlsTests`,
`ReaderRunsTests`, `VerseWordMapTests`, `StudyWordBoxTests`. The text code was also run over 20 whole Bibles against their
modules, outside the repo. Updating the old app in place was rehearsed with the full library (633 modules).

Open:
- **Seen only in the simulator so far**: page turns, taps and the glass still need a look on the real inner display.
- **Comentarios** spends ~40% of the wide height on its header, banner and context card. The other tabs do not follow
  the book's look yet.
- **AA-rv1960+** still prints some grammar codes.
- **Closing the app during a long layout:** a log from 2026-12-19 shows iOS ending it after 5 s, the main thread busy
  setting one very long text (a dictionary or lexicon entry is the likely one).

### Going to a chapter or a verse, and glass pickers — 2026-12-22 (evening)

Kevin asked for a shorter way to another verse or chapter of the book in hand, and for glass on the three pickers.

- **The passage button is three buttons in one capsule** (`PassageControl`): book, chapter, verse. The book opens
  `PassagePickerView`; the other two open `NumberPanel`, the numbers of this book or this chapter. In a book of one
  chapter the chapter opens the verses. The button drops to abbreviations and smaller type before any part is cut.
- **Choosing the number already marked goes back to it.** Nothing of the place changes then, so `StudySession.placeAsked`
  goes up and the page follows that. `goTo(verse:)` is for a number chosen in a panel; `selectVerse` is also a tap on
  the text, which must not move under the finger.
- **The list jumps, it does not glide, to a verse that is not on screen** (`scrollToVerse`). An animated `scrollTo` over
  rows a `LazyVStack` has not laid out yet stayed put about one time in four, or stopped 118 pt past the beginning (an
  empty gap over the title). 24 jumps each way: gliding failed often; no glide, 23 of 24; stopping a flick first
  (`stopScrollingAndZooming`, through the `EnclosingScrollView` probe) and no glide, 48 of 48.
- **The pickers are the system's own glass** (`espadaGlassPanel`): they paint nothing, because a painted screen or a
  `presentationBackground` hides it. Choices are `espadaGlassChoice`. Solid with Reduce Transparency, Increase Contrast
  or High Contrast. iOS paints a sheet as tall as the screen plain white or black in place of glass, so there the panel
  puts the theme's paper (`sheetFillsTheScreen`).
- **Sheets, measured:** the content is laid out once at the whole window's size, without safe areas, before the sheet
  exists: measure only once `safeAreaInsets.top > 0`. On a phone held sideways a sheet is as wide as its content's
  *ideal* width, and a list has none: give it one or it turns into a strip (`EspadaPopoverFrame`).
- **A panel's bar stays** (`espadaPanelBarStays`): iOS 27 hides the bar of whatever scrolls, and «Cerrar» went with it.
  A `List` then opens a 22 pt gap over its first section; the modifier takes that away too.
- **A list's pinned title** (`espadaPinnedTitle`): iOS puts a paler band of its own behind it, from edge to edge, and
  `.listRowBackground` does not change it. The title carries its own background past both edges. Behind such a list
  the page is one flat colour: over Warm Paper's washes the title stood out as a band.
- **Sizes, measured on the closed Duo:** the pickers' sheet is 500 pt (at 520 it cut the bar with its button in half),
  the panel beside a tool 368 × 524. The three parts of the button reach at least 44 pt each (`PartHitArea`).
- **System colours vanish on a glass sheet that we paint** (`.primary`, `.secondary`: «Sin coincidencias» was there and
  could not be seen). Use the theme's.
- **The reader's place** survives folding and turning (`BookReaderState`, the list's top verse a moment before the
  window changed), and a verse from Recientes in another chapter opens at that verse.
- **Panels open beside their button** on the inner display: Recientes, Referencias, Léxico's verses, a held verse.
- **The search of the books** finds «exodo», «1juan», «ts», «jn» (all of John's), looks in both Testaments, says when
  there is none, and leaves with its keyboard. A book of one chapter opens at once.
- **«Buscar» puts the keyboard away** beside the index column too (Diccionarios, Léxicos): on the open Duo it stayed over
  the entry just looked up.
- **A number without Spanish** («•» in the interlinears) no longer takes the word of another place in the verse that has
  the same number: `applyStrongResolve` keeps only the hits that stand for the tapped one.

Tests: 792 on temporary Duo simulators, 0 failures, 35 skipped. A test that looks a word up or turns a page runs inside
`keepingSettings`, or the next ones open with that word. GRDB is pinned per folder (`Package.resolved` is not in git): a
new worktree may resolve a newer one, so the last full run belongs in the folder that builds the app.

Open:
- **Not seen on the real phone by the one who built it:** the panel beside the tool rail is 368 pt wide against the
  378 pt measured there, and 524 pt tall; the three parts of the button have only met a simulated finger; how smoothly
  Salmo 119's 176 glass circles scroll.
- **iPad:** Referencias still opens as a centred window, and Recientes is a tall panel even for one verse.

---

## Reading aloud («Escuchar») — 2026-12-23, build 6

Reads the chapter aloud in Spanish, Greek and Hebrew from the chosen verse on, and single words in Léxico.
Tried first in the visuals beta (its builds 2 to 8), like the word highlights below.

- **Three voices, one player.** «Rodrigo» (ZONOS3-Mini, Zyphra) runs on the device: Spanish and Greek, a 1.1 GB download from a fixed
  revision, each file checked by its SHA-256. ElevenLabs v4 and Gemini 3.8 TTS are online (also Hebrew), with the reader's own key in the
  Keychain. Hebrew with Rodrigo chosen goes to an online voice that has a key: ZONOS3-Mini garbles it.
- **Voices picked by ear (2026-12-23):** offline = Rodrigo (Supertonic 3, in the first betas, sounded robotic and is gone, with Microsoft's
  ONNX Runtime and its usage reports), ElevenLabs Spanish = Manuel (`SYJGdd62L3imfzgTqyem`), Gemini = Gacrux with a Latin American Spanish style.
- **The offline engine** is Zyphra's C++ and ggml, processor only (iOS stops graphics work with the screen locked), behind the four calls of
  `EspadaVoz/Zonos/zonos_voice.h`. `fetch-runtime.sh` builds it in some 20 s from two fixed commits; no CMake, no Rust. The i8mm
  instructions gained nothing, so one build serves the M1 iPad too. It takes 1.7 GB while it reads, and is let go when the reading stops.
- **Short texts:** alone, one or two words run on into words that are not there. They are read with the model's pause mark and a sentence
  after, and cut at the pause (`ZonosText.beforePause`), as Zyphra's server does. Only `backbone-ptq-edit.gguf` knows the mark.
- **Two threads that sleep while they wait** (`poll = 0`): 8 times faster than speech on an M5 Pro. A simulator is far slower (small cores).
  On the iPhone Duo (59 verses): made in 13 % of the time they last, 26 % at the slowest, and the phone reported no heat. It goes on
  with the screen locked.
- **Online verses are heard as they arrive** (`speech(for:language:part:)`): Gemini with `stream: true` (first sound in 0.4–1 s, against 3–7 s
  for the whole verse); ElevenLabs through `/text-to-dialogue/stream` (pcm_32000), or the whole mp3 as before if that is refused. A verse cut
  short is neither kept nor taken for whole. The parts share one `Resampler`, or they would click where they meet.
- **`EspadaVoz/`** is a local package: text preparation (`SpokenText`: Greek to one accent, Hebrew without chant marks,
  יהוה read «Adonai»), the engines, the download, the 400 MB cache of paid audio and the player (`ReadAloud`).
  The engine is not in git: `EspadaVoz/fetch-runtime.sh` builds it, and the build scripts run that first.
  **Run it once before opening the project in Xcode.**
- **In the app:** `Core/Voice/VoiceReader.swift` (which voice, following the page, the lock screen),
  `Features/Voice/` (the button, the panel, the speaker of a word). The button is in the title bar, or in the book's rail.
- **Rules:** verse by verse (the offline model was taught pieces of at most 30 s); two verses ahead at most, since the
  online voices charge; the page follows the reading until the reader marks another verse; verses heard stay out of
  Recientes; the next chapter only if asked for. An interlinear is read in one language (`SpokenVerseText`).
- `UIBackgroundModes: audio` keeps it reading with the phone locked. The sound stays open between verses and chapters:
  closed, iOS would suspend the app before the next one is made.
- Tests: `VoiceReaderTests`, and the package's own (`cd EspadaVoz && xcodebuild test -scheme EspadaVoz …`), where
  `TEST_RUNNER_VOZ_MODEL=<folder>` runs the real ZONOS3-Mini. The engine is built for iOS alone: use a simulator.

## Known issues / gotchas

1. Free provisioning TTL ~7 days.  
2. Deployment target 27 vs SDK 26.5 warning.  
3. Simulator unit **runs** may be blocked without iOS 27 runtime (tests still **compile**).  
4. Glass-on-glass and interactive glass on `Button`+popover = broken hits — avoid.  
5. PGO is **Mac-only** optional; not on iOS pipeline.  
6. Mac DMG is **aarch64 only** — not Intel.  
7. Agent cannot work if Mac lid closes (sleep).  
8. GitHub MCP cannot always create repos (403); use keychain `git credential-osxkeychain` + curl API when needed.

**The panel:**

- **Glass**, like the three pickers (`espadaGlassPanel`, `espadaGlassChoice`); notes on it are written in `AppTheme.inkOnGlass`.
- **Speed** (`SpeedDial`): a ruler that slides under a needle, 0.25× to 2× in twentieths, each step felt; the pill puts it back to 1×.
  `AVAudioUnitTimePitch` keeps the voice's pitch and the change is heard at once. Only a finger chooses: the ruler also moves when it
  is laid out. While it is touched the panel cannot be dismissed, because on the closed Duo a panel opened from the side bar also
  closes with a swipe towards that bar.
- **It opens every time** (`steadyPopover`). Two ways of losing it, both reproduced: asked for within the 0.8 s iOS takes to put the
  last one away (SwiftUI then writes `false` over the new `true`), and unfolding with it open (the new button's request is refused, yet
  `onAppear` runs, so it passed for open). The modifier looks at whether the panel is in a window, and asks again. Since beta 9 every
  popover of the app is one (see «Nothing gets lost» below).
  Test: `VoicePanelOpensTests`, by hand on a closed simulated Duo (`TEST_RUNNER_ESPADA_PANEL_TAPS=1`).

---

## Highlighting some words of a verse — 2026-12-23, build 6

In Juan 3:16, a colour on «unigénito» alone. A hold on a verse opens its panel as before; the panel now asks
what the colour goes on, «Versículo» or «Palabras».

- **«Palabras»** shows the verse's words: a tap takes one or leaves it, a finger sliding along the lines takes those it passes, and a
  colour goes on what is picked. (A slide leaves words only where it sets out over two that are picked, so one that goes on from the
  held word adds to it.) What is picked has a line round it and no fill: colour is what is marked. A hold on a word of the verse open
  for study opens the panel with that word picked, or the whole mark it is part of. (Only that verse knows which word is under the
  finger: the page's own gestures were left alone.)
- **The slide's recogniser** (`WordSlide`) measures from where the finger landed. A pan's own `translation` leaves out its first 10 pt:
  it is (0, 0) when a slow finger's pan is asked to begin, so a slow slide was taken for a tap, or set out from the next word.
- **Apart from the verses' colours:** `espada.wordHighlights`. `espada.highlights` is as it was, and a verse can have both.
- **A mark follows its words** (`WordHighlights`). Each go of the marker is a record of its own (`Wording`): the words, with the verse
  as it was worded where they were marked, never a place in a text. Every other Bible finds those words among its own. Which words a
  record has never changes afterwards, only their colours. So a change made in another Bible is made in that same record, and words
  with no colour yet become a new one, together with the stroke of their colour they are now part of («la» beside a pink «casa» is as
  much «la casa» as if both had been marked at once). With one record for the whole verse, «yo soy» lost its colour in the other Bibles
  when the word beside it got one. A word that loses its colour stays noted, empty, as long as the rest of its phrase has one: small
  words (`SmallWords`, Spanish and English) show in another Bible only if all of the phrase is there or a word of it that says
  something, and that must not change because one of them was taken away.
  (A small word marked first and the word after it later are two marks: where a Bible has only the small one, it shows alone.)
- **How the words are paired** (`pairs`): the same for two texts whatever is marked and from whichever side, so a change goes back by
  the way the mark came. Accents, capitals and Hebrew points aside: in order, as many as can be, a small word for half of one, and
  side by side where there is a choice («la casa», not the «la» before); then what stands elsewhere in the sentence, if it is there
  once in both. Measured against the Strong numbers of 4 400 verses, RVR1960 → LBLA: 99.8 % of the words that say something on the
  same word, 0.1 % on another; 95.9 % of small words; 0.04 ms a mark. 29 000 real phrases changed in a second Bible and looked at in a
  third: none changed anything else. How long a word is does not tell a small one: «fe» and «ley» were lost, «para» wandered.
- **A word that a Strong number cuts in two** («Bet H1008 -el», 7 verses of RV2017+) is one word with two pieces (`VerseWords`): words
  are counted in the verse without its numbers, and their letters found again among them.
- **Drawn behind the letters** (`StudyWordsLayer`, `WordMark`), not as an attribute of the text: no line moves. Its colours
  (`HighlightColor.wordWash`, `wordEdge`) are checked on every page, theme and verse colour by `AppThemeTests`.
- **The panel** opens as tall as what it holds. (Offered `.medium` too, it opened at that and cut a long verse's last line.) A
  verse longer than the panel is scrolled only as far as the held word needs (`heldOffset`), so the choice over it stays in sight;
  `scrollTo(id:)` misses a view placed by `.offset`, and `scrollTo(y:)` goes past the end if it is not held back. The colours stand
  in a `safeAreaBar`, with no fill of their own. It closes when the chapter changes under it: a voice reading aloud goes on by itself,
  and the colour would have gone on the next chapter's verse.
- **On the Duo's inner display** the panel opens to the side of the verse, both ways the phone is held (`panelPlace`): over the facing
  page of the book, from the verse's middle in the list. Under or over the verse iOS squeezed it, the words under the colours.
- **Léxico opened «el» for «unigénito» and «Hijo»** (G3588 G3439, G3588 G5207) in a Bible with Strong numbers. The tap found the right
  number, then the interlinear added the Greek word and left its own list, the article first, in `strongHits`, whose first entry is
  what `LexiconView` follows. The word's own numbers now stand and the interlinear only adds the original word to them
  (`TappedWordNumberTests`, a tap all the way through). And where a word has no number of its own, `preferringContentWords` puts the
  article and the object marker last while the index that ranks the codes is not open yet. A word that only borrows the number of the
  word before it («para» after «unigénito G3439», `VerseToken.numberIsGuessed`) gives way to the interlinear: its own numbers are
  right 87–97 % of the time, borrowed ones 1–76 %.
- **The very word that was tapped** (`StrongResolve`, `ModuleStore.resolveStrongs`): «para» in Juan 3:16 opened εἰς, and every «de» of a
  verse opened the word beside the first one.
  - The interlinear is lined up word for word with the verse (`StrongResolve.tapped`, by the same `pairs` as the marks), so the third
    «de» is the third. For that `parseInterlinearTokens` keeps all its Spanish: what it sets in grey («→ para ἵνα que», the Spanish's
    own help words, by the way the arrow points: `before`, `after`) and the words it gives no number to (`strongs` empty). A word that
    has none there is asked for in the next module. The verse's section titles are left out (`StudySession.ownWords`).
  - The verse's words are taken at the tap and passed on: a voice reading aloud can be on the next verse by the time they are needed.
    A change of verse or of lexicon reads the panes again for the word studied (`reloadStudiedWord`). It waits for a tap that is being
    looked up, leaves the panes to one made since, and the next tap stops it: it went on with that one's word, by the word alone, and
    opened another one like it. So `reloadLexicon` looks a word up by itself only if it was typed, not tapped (`studiedToken`). A search
    in the dictionary stops it too, and then reads Léxico's entry itself if that is still missing.
  - The voice going on (`followReading`) leaves the panes of the word alone: at every verse they showed a spinner, and a long entry
    went back to its top. They are only filled again after `handleMemoryPressure` emptied them. It has a task of its own
    (`readingTask`), so that it does not stop one that brings another Bible, dictionary or lexicon.
  - `StudySession(defaults:)`: a test that taps words gives the session settings of its own. The last word tapped was on every screen
    drawn by a later test, and two of those failed for it.
  - The grammar codes of RVR1960+ and LBLA+ («en <tvm>P</tvm> <num>G1519</num>») were read as the Spanish word of the number, and
    «para» was found in that «P». They are left out now, with the `<sup>` some copies put round every tag and the numbers from H9000
    (a Hebrew prefix's or ending's), and a second number right after the first goes to the same word.
  - A small word (`SmallWords`) was found at the beginning of a longer one («de» in «dejó»): it has to be the whole word.
  - Measured with the numbers of the text itself. RVR1960 without numbers and the interlinear, which has the same Spanish: of 3 551 taps
    the tagged twin has no answer for, 81.7 % opened the right entry, now all of them. Other Bibles read as if they had no numbers
    improve less, because their words are others: small words of LBLA 55 → 78 % right, RV2017 76 → 80 %, RV1909 84 → 91 %; of the
    other words 3.5 % open a wrong entry, before 6 to 10 %. RV60a (17 737 words of 778 verses, among all 304 Bibles of a real library):
    of the 3 067 words the twin leaves that have a number there, 33 % opened the right entry and 41 % none, now all of them.
  - Left as it is: in TOTHTim+ a word after a prefix opens nothing: text stands between the prefix's number and its own. (What a word
    without a number opens is told in the next section.)
- **Not in the Mac app** (Espada3.7), which colours whole verses only.
- Tests: `WordHighlightsTests` (four of them with random verses and choices), `StudyWordBoxTests`, `TappedWordNumberTests`, and `test_heldWord_…`,
  `test_heldVerse_…` and `test_highlightSheet_…` in `BookSpreadRenderTests`, with real touches. `test_heldWord_onTheInnerDisplay…`
  needs an unfolded simulated Duo and is skipped on a folded one; it tests the way the simulator is held (upright and sideways).

---

## Nothing gets lost — 2026-12-23, beta 9 (first round of making the app work flawlessly)

**Entries are shown whole** (`LongEntry`, `LongEntryRows`). An entry over 48 000 bytes of markup is read and drawn in pieces of about
half a screen. Before, it ended with «…» after 120 000 characters and past 48 000 no reference in it was a link: in a library of 245
study modules that was 703 entries and 3 031 more. «DIOS» in the Nueva Concordancia stopped at Deu 12:20 of its 4 060 verses.

- **Cut on the bytes** (`EntryCut`), where nothing breaks: at a paragraph's end; in a paragraph too long for that, before a `<ref>`, at the
  end of a sentence, or between two words, never inside «Gén 1:5». Pictures written into their own tag, styles and scripts are left out
  first: 75 of the 703 were long only by those. Put together the pieces are the entry: compared for 527 real ones, none loses a word.
- **Read as the reader comes**: eight pieces at first, away from the main thread, and three times what there is each time the reader is
  halfway through it. In smaller steps a quick finger reached the end of what had been read.
- **One card, many rows** (`StudyCardPart`, `espadaStudyCardRow`): each row draws the card on past the edge it shares and cuts it a point
  after, so no line shows between two. A long entry is a `List` in Léxico too: in a `LazyVStack` it went blank after a jump to its end.
- `DictEntry.plain` and `StudyEntry.plain` of a long entry are its beginning only. Shorter entries go the way they went.
- RTF does not come apart like this and is still cut at 120 000 characters: one entry over 48 000 in 317 study modules, shorter than that.
  A stray `\par` in an HTML entry is no RTF.
- Opening «el» in Multiléxico held the app up for 1.1 s in all, now 0.2 s; «Dios» in the concordance 0.33 → 0.2 s (simulator, optimised).

**Highlights have copies** (`HighlightMarks`, `HighlightCopies`; «Resaltados» in Módulos). They were in the app's settings and nowhere else.

- One copy for each day they change, the last 14, in `Application Support/EspadaSwift/Resaltados`. A day's copy holds all that was marked
  at any time of that day, so what was taken away by mistake is still in it. (Today's is known by its **name**. A phone lists the files of a
  folder under `/private/var/…` and gives the folder itself as `/var/…`: compared by address, no file of the list was ever today's, and each
  copy would have replaced the one before. On a simulator the two are the same.) That holds too with a copy of a later day beside it, from
  a clock that was wrong for a while.
- A file to keep or send, and a way to add the marks of one: from another device, or from the beta. **Adding never changes a mark that is
  there**, and the card says how many would come and asks first: what is added in one go cannot be taken away in one. Of a file only what a
  page can draw comes in (known colours, real verses): it may be anybody's.
- What came of it stands over the rows, in the room of the text it takes the place of: under them it was past the screen's edge, and with
  less room the rows moved under the finger.
- Marks that cannot be read at the start are put aside (`….ilegible`) and come back from the newest copy. The next mark used to be saved
  over them. A day's copy that cannot be read is put aside too, never written over.
- A mark is never left out for its length: Daniel 12:13 and Esther 10:3 have some 3 000 words where a Bible puts the additions to those
  books there. The limits are on the work: for texts of more than 500 words each, `pairs` leaves out its second look (what stands elsewhere
  in the sentence: half a second for those verses until now), and it gives up beyond 10 million pairs of words, which no two Bibles reach.
  That second look ends after five million steps; the most that a real verse took was 772 000 (Deu 13:6, 10 ms).
  From a file, a verse takes marks in at most fifty wordings and 50 000 words of them: sixteen such Bibles.
- What was paired once is remembered (`knownPairs`): it is asked for again with every mark that is drawn, made or added. 1 500 verses with
  two marks each are added in 0.1 s, before in 0.8 s, and not on the main thread. A mark made meanwhile stays (`addHighlights` begins again).
  Its key is not joined by spaces: «la hija» is one word of an interlinear and two of a Bible. With the same key for both, one got the
  places of the other, past the end of its own words.
- The question before adding waits until the file picker is gone (0.8 s): iOS may refuse what is asked while something else goes away.

**Every pop-up opens every time**: all of them are `steadyPopover` now, also the one of a held verse (`item:`). With the plain ones, 10 of 10
quick second taps were lost in the test; with these none.

- **Also right after another button's panel.** iOS refuses it while that one goes away, and writes `false` into the one asked for, which
  looked like the reader closing it. What was never on screen nobody closed (`cameUp`): it is asked for again, and opens some 0.8 s after
  the tap at most. For 5 s, no longer: something else is open then, and a panel that came after it would come by itself.
- **Also when a finger closed it**, pulled down or by a tap beside it. SwiftUI says so only at the end of its going away: until then it was
  still marked open, so a tap on its button changed nothing (15 of 16 lost in the test, now none). `ClosingProbe`, a view controller in the
  panel, hears of it when it begins (`isBeingDismissed`; pulled down, once the finger lets go and it is not coming back).
- **The version picked is the one that opens**, also when its button is tapped again while the list goes away: opening the list used to
  throw away what had just been chosen in it (`ModulePickerMenu.applyPick`).

**Reading aloud does not start by itself.** Headphones taken off stop it. A call that ended later made it go on, through the speaker. If they
go during a call, it goes on after it only if the sound does not come out of the phone itself (`isAloud`): a call may take AirPods and
give them back. (Not seen on a phone yet: which of the two iOS reports.)

**The offline voice's download goes on with the phone locked**, in another app, and after Espada was closed (`VoiceDownload`, a background
session; before, it had to stay open for 1.12 GB). The next start joins it and puts the files in place once their SHA-256 is right.

- All files are asked for at once: the system only goes on with what it was asked for.
- Begun on Wi-Fi it waits for Wi-Fi. The phone's data is used only if the reader taps «Descargar» while on it.
- An address of the server is good for an hour. A file that waited longer is refused (403) and asked for again, twice at most.
- Without a connection it fails only for whoever just asked for it. One begun before waits: it may have come whole meanwhile.
- Tried on the simulator with the real files: closed at 20 %, whole when opened again; opened in the middle, joined; cancelled, nothing left.

**Three small things seen on the way.**

- «Buscar» shrank as far as it may whenever the line above it took two rows. `minimumScaleFactor` shrinks a label for want of height too,
  and rounding left it a hair less than it asked for: the label of `EspadaSolidButtonStyle` keeps its own height (`fixedSize(vertical:)`).
- At a large text size a Strong number broke in pieces («G», «44», «4») to make room for its verses. `EndsOrStack` puts them under it where
  the line does not hold both.
- The voice panel stayed some 46 points low, and solid, after the Duo was folded with it open, about one time in five: its height changed
  while it came up and iOS missed it. The first guess is the most it can be now (ten folds in a row right).

**Testing on the inner display.** A test host cannot unfold the simulator, but a UI test can (`XCUIDevice.shared.hinge`), and it stays open
for the tests that run after it, until the simulator starts again. On a folded one `test_heldWord_onTheInnerDisplay…` is skipped, and the wide
windows of the others stand in for it. And run `BookSpreadRenderTests` where the app itself has never been used: its last word and its
modules are the test's too, and four tests failed for nothing else. Five of them are about a narrow screen's panels and fail on the open Duo,
as they did in beta 8 (`…onANarrowScreen…`, `…onAPhone…`, `…TooLongForThePanel…`, and the two that scroll a panel): run the suite folded.

---

## Every word opens something in Léxico — 2026-12-23, for beta build 9

In a Reina-Valera 1960, 17 % of the words opened nothing (21 % in the Old Testament), and 5 % the entry of another word, nearly all
of them small ones («y» opened H853, or any noun of the verse). Now 0.5 % open nothing, and Léxico says why. Strong numbered no
Hebrew prefix («en», «y», «la»), and Spanish needs words that the original does without, so most of these have no number to find:
they open the prefix's own entry, or that of the word they go with, and a line on the card says which (`WordLink`):

| Kind | What opens | The line |
|------|-----------|----------|
| `prefix` | the prefix: H9001–H9009 | En hebreo, «en» es un prefijo: va unido a «principio». |
| `added` | the word it goes with | «la» no está en el hebreo: acompaña a «tarde». |
| `inside` | the word it is said with | En hebreo, «han» y «deshonrado» son una sola palabra. |
| `together` | the same, for several words of the original | En griego, «de» y «Dios» forman una sola expresión. |
| `unnumbered` | the word it goes with, or nothing | «su» no tiene número propio: acompaña a «casa». |

- **What the interlinear says of a word without a number** (`InterlinearToken.bare`, iRV 1960+): its Hebrew and grammar tags
  (`written`), the place of the word it is in («► 7», `inside`), or that Spanish adds it («•», `added`). When it says one of these no other
  map is asked. They are asked by the word alone, and «y» opened the number of some other «y».
- **Beside the original word stands all that says it**, with the tapped one (`LinedVerse.phrase`): «no puede ser apagado» for ἄσβεστος, where
  «ser apagado» was its contrary. It ends at the next word that has an entry of its own, and an added word from more than five words off is
  not taken in. The longest in the Bible is nine words. The line names Spanish words only.
- **Why a word opens nothing** is said once, in the middle of Léxico, and the bar only names the word (`contextBannerText`).
- **Which word an added one goes with** is not said there. It is the next one of its clause that says something, else the one before,
  and only where the tagged edition closes the phrase with the same one (19 in 20). Otherwise the line names none.
- **The prefixes' entries** (`HebrewParticle`) are in one lexicon of the 40, Multiléxico Pro. `particleLexicon()` finds it once: asked
  one after another at every «y», the lexicons pushed the Bible and its interlinear out of the eight modules kept open
  (`ModuleStore.maxOpen`). Without that lexicon there is a short text of our own.
- **Several numbers on one word** («tomarla», H3947 H853 H1931, after several `<tvm>` in RVR1960+) used to be thrown away. `TaggedTwin.main`
  takes the only one that says something. A Reina-Valera 1909 with numbers, tagged by others, agrees in 98 of 100 (21 000 words).
- **That 1909 is also the second witness** (`StrongResolve.ownNumber`) for a word that the interlinear has in a group with others, or not
  at all: «hijo» of «hijo de Hinom». It is the first one *with* `<num>` tags: one of the two 1909 modules says it has numbers and has none.
  - It is asked too for a word in grey beside a prefix or a pronoun: «trono» of «su trono, e hizo traer una silla» (1R 2:19) opened «él»,
    because both numbered editions print its number at the «e» after it.
  - Its number counts even if another word of the verse has it («celebrar fiesta», H2287), but for a word that the interlinear says is
    one with another: «hizo pecar» is הֶחֱטִיא, and has nothing of «hacer».
  - A word that opens a prefix or a pronoun without being grey does not ask. All 84 were read: the 1909 is right in about 25 («hacia» H1870)
    and wrong in the others («Entonces» with the number of «quitó»).
- **Pronouns, אֲשֶׁר and מִן go last** (`TaggedTwin.attached`, `preferringContentWords`) for a word that says something. The index that ranks numbers
  by how common they are is the interlinear's, which numbers few pronouns (H1931: 1 676 verses, in RVR1960+ 10 043). They looked rare, and
  «tierra» of «aquella tierra» opened «él».
- **Numbers printed for another one** (`StrongSlips`): RVR1960+ and iRV 1960+ have 127 Hebrew numbers in place of others
  («trono» H3676, «siete» H7659, «delante» H3942), in 3 598 verses. They are put right wherever a word's number comes in: the
  words of the Bible that is read (`ensureTokensForSelectedVerse`), its edition with numbers (`twinCodesForTap`), the maps
  (`ModuleStore.resolveStrongs`). 2 545 taps of the whole Bible open another entry for it. A number tapped in the text itself opens
  as it is printed. The list of verses with one goes by the number meant (see the next section). The table was made from the two and Webster's of 1833,
  and checked against RV1909+; H7928 and H2334 were taken out by hand (see the file).
- **The map that answered last stayed first.** Whichever module had the number of a word became the first one asked for all the words
  after it, and at the next launch too. The interlinear is now always first (`resolveInterlinearMapModule`). No measurement of single
  taps shows this one: in use it was worse than any count said.
- **Measured** with the app's own code outside the app: 54 548 words of every 13th verse, with the 16 tagged maps of the full library, and
  then the whole Bible (705 942 taps, by a second count with its own judge). Of the words that say something, 614 surely open another
  one's entry, under 1 in 1 000 taps; that was much the same before, so what is gained is in the small words and in those that opened
  nothing. A word is found in 15 to 42 ms and the entry is there in 0.07 to 0.44 s (simulator, debug build).
- **Measured once more at the end, against beta 8**: 706 799 taps, the whole Reina-Valera 1960, with the numbers of RV1909+ as the judge.
  Of the 333 921 words that say something 9 357 open the right entry and did not, and 203 the other way. Most of those 203 are no faults:
  «palominos» was «hijo», «salvar» was «poder», the rest mostly another spelling of the same Hebrew word or its Aramaic twin.

  | Opens nothing | before | now |
  |---|---|---|
  | Reina-Valera 1960 | 17.2 % | 0.5 % |
  | RV1995 | 22.2 % | 6.5 % |
  | RV1602P | 23.5 % | 6.4 % |
  | LBLA | 34.2 % | 18.2 % |
  | NVI | 49.6 % | 36.7 % |

- **Left as it is:** the LBLA and the NVI have other words than the interlinear, and nothing in the library says what is behind them.
  The tagged edition's own mistakes (Ex 8:28 «lejos» has the number of the next word) open what it says. In 32 places the line names the
  same word twice («más» y «más»): true, but odd.
- **Not in the Mac app** (Espada3.7).
- **The line at the top says each number once** (`contextBannerText`): a verse that has it on two words had it twice there. It still keeps
  the last tapped word when the reader goes to another verse, with that verse's name in front of it: old, and left as it is.
- Tests: `WordLinkTests`, `StrongSlipsTests`, `TaggedTwinTests`, `ContentWordPreferenceTests`, and `TappedWordNumberTests` for taps all the way through. Each rule was
  broken on purpose once, and a test noticed every time.

---

## The top of a dictionary entry — 2026-12-23, for beta build 9

- **Pronunciation** (`Pronunciation.first(of:like:)`): a Latin word is taken for it only if its letters are the lemma's. The first
  one after the lemma often was an abbreviation or the meaning: «partícula» for כִּי, «incluye» for ὁ. An entry that gives none shows
  none. Right in 13 850 of 14 123 entries of STRONGes (8 229 before) and 13 656 of 13 661 of Swanson; of the others only samples were
  checked. 16 entries of STRONGes are worse than before, mostly for typos of the module (H800, H836, G1857).
- **The words under «Traducción en RV1960»** (`GlossList`): STRONGes and Multiléxico Pro print their list in red after a colon, which the
  app did not know. «cansar, -se» is «cansar, cansarse» now, and a note («véase …») is no translation.
- **Hebrew headwords with a yod for a holam** (`ModuleTextRepair.restoreHolams`): «01 Diccionario strong» and the Multiléxicos made from
  it print יוים for יוֹם, in 1 700 of 8 674 headwords. Put right at the top of the entry; its text still has them. (Next: the same call at
  the start of `makeStudyEntry`.)
- **A headword printed in parts** (Abbott-Smith, Liddell-Scott: ἀνα-λύω) is shown whole.
- **The list of verses with a number** (`StrongIndex`, schemaVersion 2) goes by the numbers meant (`StrongSlips`). The index is rebuilt once
  after the update, in the background, in about 4 s; until then a tap works without it.
- Tests: `PronunciationTests`, `GlossListTests`, `ModuleTextRepairTests`, `StrongIndexTests`.

---

## Explaining the study texts («Explicar») — 2026-12-24, for beta build 10

Beside each entry of Comentarios, Diccionarios and Léxicos. A model on the device, Gemma 4 E4B, says its main ideas in simple Spanish, over the
text itself, which stays. There is no definition of words: tried, wrong too often, and dropped.

- **The rule that works** (`Explanation.rules`): first copy a phrase of the book, then say *that phrase* simply. Asked freely it wrote well and got
  one sentence in nine wrong (who did what, a name, a century); this way 2 of 162 lines, over 46 entries. A line whose phrase does
  not stand in the text is thrown away (`PhraseFinder`: letters and numbers alone). The phrase is also what a touch on the line lights
  (`\.litPhrase`), so the reader can check. The card always says that an AI wrote it.
- **What it is asked** (`Explanation.question`): a note on a verse goes with the verse, or it guesses who «él» is; then the last sentence has to say
  «no el versículo» and repeat the form of a line, or it explains the verse, or forgets the phrases. Short names of Bibles that it takes for
  something else («VM» was «la versión de la máquina») go with their meaning, and only those: told LXX and RVR, which it knows, it explained worse.
- **Lists are not asked about:** a part that is only references («Número de veces que aparece…» and three pages of them) got nonsense or nothing
  (`TextPart.isList`). Beside other parts it is left out; alone, there is no «Explicar».
  The same goes for a concordance (a verse's reference, a few words of it, a Strong number, and so
  on): it gave fifteen lines that said little, and the first one the wrong way round. It is known by
  a reference every 38 to 66 letters and a number for two of three of them, never first. Of 10,553
  texts of a full library that is true of 67, all of one concordance (of 78 texts in its two copies).
- **A word of the original may be the whole phrase:** of a short definition it often quotes just «סָגַר», which has three letters. So short Greek and
  Hebrew words count when they stand by themselves; of Spanish ones at least four letters are needed.
- **To see how it does on real books:** `ExplainProbeTests` (local only, with `ESPADA_PROBE_DIR` and `ESPADA_EXPLAIN_OUT`) writes down what the app
  would ask about entries picked at random; then ask the model on the Mac and read the answers beside the texts. Change the rules, the question or
  the reader only with such a sample: every «small» change moved something else.
- **Greedy** (`top_k` 1): the same text gets the same words, so an explanation is kept (`explicaciones.json`, the 500 newest, keyed with
  the rules and the question) and there is no «try again» for one that says nothing sure. The folder stays out of the backup: it is the text of
  the reader's books, said otherwise.
- **`EspadaGemma/`** is a local package around Google's LiteRT-LM 0.21.0, as they build it: a `binaryTarget` with its checksum (their own Swift
  package brings a repository of 528 MB). `GemmaEngine` is an actor on a queue of its own: the library wants its calls one after another, and some
  take seconds. A conversation is new each time, and freed only after its last piece. It is a dynamic framework of 51 MB.
- **The file** (3.49 GB, from a fixed revision, checked by SHA-256) comes through the voice's `VoiceFiles`/`VoiceDownload`. Not an earlier revision:
  there «Juan 3:16» could come out as «Juan 33:16» on an iPhone. Its first opening writes 2.26 GB more beside it (`preparado`: the weights as
  this GPU wants them), out of the backup. That folder can always be made again, and is: when a file `preparando` was left in it (the app was
  closed in the middle), and once per run if the model does not open, or if nothing it writes stands in the book and nothing ever did
  (`probado` is written after the first good explanation: later an empty answer is the text's doing, not the files'). The screen stays awake
  while it writes, as iOS would stop the work with the screen dark. Without the model the folder is removed at the next start.
- **Memory:** about 1.1 GB while open, 1.3 GB the first time. It opens for the first explanation, does one at a time, and is let go a minute after the
  last. It never stands beside Rodrigo (1.7 GB): whoever comes second waits, and the card goes on by itself when he is done
  (`VoiceReader.takesMemory`; Rodrigo's own opening awaits `Explainer.makeRoom`, which returns when the memory is back). `GemmaRoom` asks iOS
  what is left before opening: an app that takes more is closed without a word. What stays after closing is in the log («cerrado»): on a Mac some
  600 MB, all of it free but kept by the allocator, and no more after twenty times. Only a phone can say how much iOS leaves there.
- **Addresses:** the files are read where they lie, 5.8 GB of them. Without `extended-virtual-addressing` and `increased-memory-limit` an iPhone
  refuses that in two launches of three (LiteRT-LM issue 2645). They need a profile of the app's own bundle ID:
  `build-visuals.sh` signs with them (`REGISTER=1` has Xcode register a permission that is new). Without them the card says that iOS does not
  give it the room.
- **Never in the background:** iOS stops all GPU work there, and what the library writes from then on is nonsense (issue 3087). So it stops at
  `willResignActive`, is closed in the background, and what was broken off is asked for again on coming back (`Explainer.visit`).
- **Long texts** are cut in parts of at most 3 000 characters, each section by itself (`TextPart`), with ‹ 2 de 5 ›. The longest article is 205 parts.
  (Counted in unicode scalars: the points of Hebrew take tokens of their own, and a full part of them went over the 4 096 there are.)
- **In a `List`** a row's card is offered less height than it needs: without `fixedSize` each line got the 44 points of a one-row line and lay on
  the next. `ExplanationCardTests` measures it; pictures showed it, the first test did not.
- **Big letters:** from 24 points on, a word of 12 letters or more may break between two syllables, with a hyphen (`withSyllables`): in the narrow
  column beside the list «principalmente» was wider than its line and broke after the t.
- **What it leaves on the device:** how long each took and what went wrong, never a word of a text (`Gemma/registro.txt`). A line «empieza» without
  its «termina» is where iOS closed the app.
- **How good:** 90 random entries of 12 books (2026-12-24): 314 of 324 lines kept, none without an explanation, some 3 lines in 100 wrong.
- **Speed:** on an M5 Pro 1.5 to 2 s for the middle one, 5 to 8 s for the longest, 0.6 s to the first word. In the simulator there is no GPU for
  it: 10 to 40 s. Guessed for an iPhone 18 Pro or a Duo: 4 to 6 s.
- **The library is silent:** no address of a server in it, and with the network refused to the process the 28 answers are the same.
- Tests: `ExplainerTests` and `ExplanationCardTests` (a stand-in writes in the model's place), and the package's own, where
  `TEST_RUNNER_GEMMA_MODEL=<file>` and `TEST_RUNNER_GEMMA_CACHE=<folder>` run the model itself.
- **Before TestFlight:** the framework brings no privacy manifest; the app's own has to name what it uses.

## One library with the beta — 2026-12-24, beta build 11 and Espada 1.0.1 (7)

Espada and «Espada Visual» on one phone: 633 modules, 8 GB, once. iOS keeps an app's files to itself, so both belong to an app group
(`group.com.asignaciondelcielo.espada37swift`), whose folder they have in common.

- **The common folder is only where they are handed over** (`SharedLibrary`). After every scan Espada lays its modules there with `clonefile`;
  the beta takes them into its own library at its start and on coming back to the front, with `clonefile` too. A clone is a file of its own in the
  same blocks: no space, and each app reads, replaces and deletes its own. Never a real copy: when a clone fails, that module is left for the
  next time, and the log says why.
- **Why nobody reads a module in there:** iOS ends an app that is suspended with a database open in a common folder (0xdead10cc), and there are
  reports of such folders found empty after an update. Nothing depends on it: Espada fills it again.
- **What goes where:** a module imported, replaced or deleted in Espada is so in the beta too. One deleted in the beta stays deleted there and stays in
  Espada. One imported in the beta is never touched, unless it is the same as Espada's: then it is swapped for a clone and gives its space back.
- **When Espada's library is lost** (emptied, or deleted with the app and installed again) the beta keeps what it has, and that goes into the phone's
  backup again. Otherwise only Espada's own files are in the backup, and after a restore the beta gets its modules from Espada.
- **Each side remembers which file it was** (size, date and the file's number), not just the name: the same module imported again is another file in
  blocks of its own, and would stand there twice for good. Before it touches anything the beta writes down what it is about to replace or
  delete (`modulos-de-espada.json`), so a round that is cut off is finished the next time.
- **An import leaves the old module until the new one is whole** (`.importando`, then `rename`). It used to delete first, and a copy that
  failed or was cut off would now be missing in the beta as well.
- **The catalog goes along** (`catalogo.json`): measuring 542 new modules took the beta 24 s behind the start picture, with Espada's catalog 0.7 s.
- **Who gives and who takes:** the bundle ID (`.visuals` takes). Without the permission (family, TestFlight, tests) nothing happens. To try the giving
  side with the beta alone, start it from the Mac with `ESPADA_GIVES_LIBRARY=1`.
- **The permission:** `espada.entitlements` (`build-release.sh`) and `visuals.entitlements` (`build-visuals.sh`, with the two of «Explicar»). Both
  scripts stop when the signed app does not have it.
- If Espada is deleted and the beta stays, the common folder still holds every block: deleting modules in the beta then frees nothing.
- Settings may count the clones as each app's own; the free space of the phone is what is true.

## The right number and the right article — 2026-12-24, for beta build 12

**Words of Bibles without numbers** (`WordNumbers`). A word that would open nothing in Léxico opens the number that the app works out from the
whole Bible, compared with a Reina-Valera with numbers, and the card says so («Número deducido: la NVI usa «dichoso» para esta palabra hebrea en unos 26
lugares.»). Only what is found in 3 places or more, and never a small word (`WordLink.Kind.deduced`).

- **Where a map has the word, its number stands**, unless it is that of a word only like the tapped one («sierva» had that of «siervo»), or of another
  word of the verse («plata» that of the gold): `WordNumbers.Match`. Of 74 800 words of LBLA 361 wrong numbers are right by that, and 33 right ones wrong.
- **It learns from the first Reina-Valera whose numbers can be read** (`NumberStyle`). One «RV 1960+» of the full library has them as plain text («principio
  H7225») and stands first by its name: nothing was learned from any. Another writes the grammar behind them, and has them a word or two late: that one is
  asked last, whatever is looked for. **Try the choice of a module with the full library**, no test with two small ones showed this.
- A Bible is learned once, 0.7 s after a chapter is shown (one only leafed past is not), in about a second; the table stays in Caches, 20 at most, and the
  last four in memory. (Not in an `NSCache`: it loses everything when the app is left, and the chapter on the screen asks for no table again.)
  A word tapped before that waits for it, without a limit: with one of 5 s a slow phone said «no se encontró» and opened the word a moment later. One that
  a map has does not wait.
- 10 802 words of 17 Bibles: 5 603 opened before, 8 024 now; 16 no longer do, nearly all with another word's number («para» with that of a bull, פַּר). A tap takes as long as it did.

**Which word of a map is the one tapped** (`StrongResolve.score`, `mayBe`): the same but for an accent or a plural, one of a phrase, or a form of the same
verb. «pues» opened the people, and «presentes» the grammar code «P». On a page «él» is not «el»; who types may leave the accent out (`isTyped`).

**Words of Hebrew Bibles** (`HebrewText`, `ModuleStore.resolveHebrewAsync`) opened nothing. The interlinear prints the same words, so one gets the number of
the same letters at the same place: 1 658 of 1 685. Where a verse is counted otherwise (psalm titles, Ex 8, Dn 4) five likely others are tried.

**Numbers printed for another word**, where only some verses have them (`StrongSlipsInVerses`, 2 489) or only the Hebrew word tells (`StrongSlipsInWords`,
1 515). In the Aramaic passages 43 Hebrew numbers are put for the Aramaic words. `StrongSlips` says how the lists were found; the witness is the Hebrew text
tagged by STEP Bible (STEPBible.org, CC BY 4.0), of which only numbers are in the app. They are put right in the Bible being read, too. The number in the
text stays as printed; tapped, it opens the one meant, and a line says so.

**Hebrew and Greek words inside an entry** (`OriginalForms`, `StrongIndex.strong(forForm:printed:entry:)`). Of several numbers with the same letters the lowest
won, and one Hebrew word in three opened another's entry. Now it is the number printed right behind the word, then that of the entry it stands
alone in, then the one it has most often in the text. Hebrew 50.8 % right before, now 97.8 %; Greek 70.9 % and 98.8 %.

- `entryStrong` (environment) has to be set wherever an entry is shown. The index is opened at launch on every build (`hasBundledModules` is gone).
- **`StrongIndex.schemaVersion` is 3:** it is rebuilt once after the update, some 15 s in the background; until then those words are plain text.
- A number behind a Hebrew word takes its direction: «עָלָה , 2R 2:11» was drawn «2 ,עָלָהR 2:11», in thousands of places of Tuggy and the Multiléxico.
  A mark that is not seen (U+200E) goes before it, only in what is shown (`StudyLinkParser.keepingNumbersInPlace`).

**The interlinear's text** (`ESwordText.stripInterlinearNotation`, `ModuleTextRepair.restoreGreekCapitals`, `restoreBlueAccents`): no grammar codes in the reading text
(1 871 verses had some, two are left whose markup is broken), «Παῦλος» and not «Ραῦλος», and Spanish accents that were Hebrew letters.

**A word in Diccionario** (`DictionarySearch`): one description of what is looked for, for the entries and for the green dots.

- «fe», «ley», «luz», «paz», «rey», «día» opened nothing in the dictionaries that write «Fe», which are most. **SQLite makes one `IN` list of
  `Topic = ? COLLATE NOCASE OR Topic = ? COLLATE NOCASE …` and forgets the NOCASE**, and `LIKE` knows capitals only of a–z. So every way of writing it is asked for.
- The first step that finds is the answer: the word itself, its singular or plural; with an accent it may lack; what it is a form of; a heading that goes
  on after it, but only with an ending of the same word (`Endings`: «salva» → «Salvación»). Before, «todo» opened «Todopoderoso» and «aquí» «Aquila».
- **A form of a verb opens the verb** (`SpanishConjugation.infinitives(of:)`, the step `isVerb`), and then what comes from it: «dijo» «Decir», «pecaron»
  «Pecar» and «Pecado». It goes by the endings of the past, the future and the like and knows no verbs, so what it gives («saler», for «salió») is good only
  for being looked for. Of the present it has the irregular ones that are listed («puede»); a regular one goes by its beginning. «fue» is of two verbs.
- `falseFriends` and `falseStarts` (words that only look like it) were read out of all 129 dictionaries of the full library. **Change a rule only with a list of every
  answer that it changes**: each one that looked harmless took a good article away somewhere.
- A form of a verb that is written like another heading (`lemma`): «vino» with a number of «venir» is no wine, «dan» no tribe, «era» is «ser». The card says
  «Aquí, una forma de «venir»». And ordinary words that are somebody with a capital (`namesToo`): «quedar», «sacar», «peor», «sala».
- Small words only as themselves. «sin», «son» and «sea» are small in Spanish and words in English: `wordSource` tells the Bible's language from its text.
- Dictionaries with their entries under Strong numbers (Vine) open by the number of the word, and take one in their search field.
- A word that a dictionary cannot have in its own language («garden», גַּן, or «jardín» where the Reina-Valera says «huerto») opens the article of the word that
  the interlinear has there (`searchThere`), and the card says «En la Reina-Valera: «huerto»».
- The index beside the article stands at the article that opened, «Venir» or in Vine G2064, and not where the word would go.
- The dots ask for the same, in 0.07 to 0.18 s for all of them (before 0.2 to 0.9 s): no dot without an entry, no entry without a dot.

**A word and a number that do not belong together are no pair** (`StudySession.alone`): G25 typed after «tierra» was shown as «tierra → G25».

**An article keeps its place** when the reader goes to another verse and comes back: each tab reads again only what is another word, number, verse or
module (`lastDictionaryKey`, `lastLexiconKey`, `lastCommentaryKey`). Before, a long one went back to its top at every verse.

- **Left as it is:** a heading that a dictionary has under another spelling, and words of two letters that only look alike inside an entry.
- **Not in the Mac app** (Espada3.7), which has the same queries and reads the same interlinear.
- Tests: `DictionarySearchTests`, `SpanishConjugationTests`, `WordNumbersTests`, `StrongResolveTests`, `HebrewTextTests`, `OriginalScriptLinkTests`, `StrongSlipsTests`,
  `TappedWordNumberTests`, `StudyTabsLayoutTests`. The old mistakes were put back once, and a test noticed each.

---

## Suggested next steps (optional — user deferred some)

- [ ] Commit + push pastel highlights if still dirty:  
  `cd ~/EspadaSwift && git add -A && git commit -m "Pastel verse highlight colors" && git push`  
- [x] Paid Apple Developer (2026-11-21) + first TestFlight upload (2026-11-27). See session history.
- [ ] TestFlight: confirm the install on a device; add the second family tester once the invite is accepted; decide on
  external testers (needs a build without modules).  
- [ ] Instruments pass: chapter swipe + word→Strong path.  
- [ ] iPad split study layout (Bible | dict/lex/cmt).  
- [ ] Local search / bookmarks / share verse.  
- [ ] Do **not** chase iOS PGO unless measured need.  
- [ ] Keep Mac themes in sync if iOS theme names change.

---

## Quick commands cheatsheet

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export PATH="$DEVELOPER_DIR/usr/bin:/opt/homebrew/bin:$PATH"

# Devices
xcrun devicectl list devices

# Full iOS ship
cd ~/EspadaSwift && ./build-release.sh

# TestFlight: check only / upload / upload with family modules (internal-only)
cd ~/EspadaSwift && ./build-testflight.sh
UPLOAD=1 ./build-testflight.sh
WITH_FAMILY_MODULES=1 UPLOAD=1 ./build-testflight.sh

# Open Xcode if LaunchServices broken
/Applications/Xcode.app/Contents/MacOS/Xcode &

# Unit tests (when a valid sim destination exists)
cd ~/EspadaSwift
xcodebuild test -project EspadaSwift.xcodeproj -scheme EspadaSwift \
  -destination 'platform=iOS Simulator,name=EspadaBuild,OS=27.0' \
  CODE_SIGNING_ALLOWED=NO

# Mac release (+ optional PGO)
cd ~/Espada3.7 && ./build-release.sh
# ./build-release.sh --pgo
```

---

## Agent pipeline note

Product work in this org uses `~/Downloads/grok-dev-team-2/AGENTS.md`:  
trend-scout → graphic-designer → ui-ux-meticulous → safe-feature-dev → test-writer-qa → code-reviewer → security-auditor → performance-optimizer  
(with handoff skips as documented). Skills live under `.grok/skills/` and `skills/`.

---

*End of handoff — EspadaSwift (iOS Liquid Glass, chapter morph, pastel highlights, public GitHub) + Espada3.7 (macOS DMG release v3.7.0).*
