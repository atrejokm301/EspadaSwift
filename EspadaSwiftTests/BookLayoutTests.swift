import XCTest
@testable import Espada

/// The book spread on the iPhone Duo's inner display: when it appears, how verses fill its
/// pages, which spread opens, what the running heads and footers say, and where the pages
/// sit around the fold. Pure logic; `BookSpreadRenderTests` hosts the real view.
final class BookLayoutTests: XCTestCase {

    // MARK: - When

    func test_policy_duoInnerDisplayHeldOpen_showsBook() {
        XCTAssertTrue(BookLayoutPolicy.isAvailable(wideWindow: true, isPad: false, size: CGSize(width: 951, height: 669)))
    }

    func test_policy_innerDisplayHeldUpright_keepsScrolling() {
        // Kevin: upright should look as it does on an iPhone or iPad.
        XCTAssertFalse(BookLayoutPolicy.isAvailable(wideWindow: true, isPad: false, size: CGSize(width: 669, height: 951)))
    }

    func test_policy_iPadLandscape_keepsScrolling() {
        XCTAssertFalse(BookLayoutPolicy.isAvailable(wideWindow: true, isPad: true, size: CGSize(width: 1180, height: 820)))
    }

    func test_policy_compactWindow_keepsScrolling() {
        // The Duo's outer display, any iPhone sideways.
        XCTAssertFalse(BookLayoutPolicy.isAvailable(wideWindow: false, isPad: false, size: CGSize(width: 874, height: 402)))
    }

    func test_settings_offerBookOrScroll_onTheInnerDisplayOnly() {
        // Open, upright or sideways: the panel offers it (the book shows only sideways).
        XCTAssertTrue(BookLayoutPolicy.offersChoice(wideWindow: true, isPad: false))
        // The outer display, other iPhones, iPads: never a book there, so no choice.
        XCTAssertFalse(BookLayoutPolicy.offersChoice(wideWindow: false, isPad: false))
        XCTAssertFalse(BookLayoutPolicy.offersChoice(wideWindow: true, isPad: true))
    }

    func test_settings_choiceIsSavedUnderAStableKey() {
        // Renaming the key would quietly reset every reader's choice.
        XCTAssertEqual(BookLayoutPolicy.enabledKey, "espada.bookLayout")
    }

    func test_policy_squareOrUnmeasuredWindow_keepsScrolling() {
        XCTAssertFalse(BookLayoutPolicy.isAvailable(wideWindow: true, isPad: false, size: CGSize(width: 700, height: 700)))
        XCTAssertFalse(BookLayoutPolicy.isAvailable(wideWindow: true, isPad: false, size: .zero))
    }

    // MARK: - Cutting into pages

    private func blocks(_ heights: [CGFloat], openerHeight: CGFloat? = nil) -> [BookPagination.Block] {
        var result: [BookPagination.Block] = []
        if let openerHeight { result.append(.init(id: BookPagination.openerID, height: openerHeight)) }
        for (i, h) in heights.enumerated() { result.append(.init(id: i + 1, height: h)) }
        return result
    }

    func test_pack_everythingFits_onePage() {
        let p = BookPagination.pack(blocks([100, 100, 100]), columnHeight: 400, spacing: 2)
        XCTAssertEqual(p.columns.map(\.ids), [[1, 2, 3]])
        XCTAssertEqual(p.columns[0].used, 304, accuracy: 0.001)
        XCTAssertEqual(p.columns[0].offset, 0)
        XCTAssertEqual(p.spreadCount, 1)
    }

    func test_pack_uncuttableBlocks_moveWholeToTheNextPage() {
        let p = BookPagination.pack(blocks([150, 150, 150, 150, 150]), columnHeight: 400, spacing: 2)
        XCTAssertEqual(p.columns.map(\.ids), [[1, 2], [3, 4], [5]])
        XCTAssertEqual(p.columns.map(\.offset), [0, 0, 0])
        XCTAssertEqual(p.spreadCount, 2)
    }

    func test_pack_spacingCountsTowardsThePage() {
        // 199 + 2 + 199 = 400 fits exactly; one more point of spacing would not.
        XCTAssertEqual(BookPagination.pack(blocks([199, 199]), columnHeight: 400, spacing: 2).columns.count, 1)
        XCTAssertEqual(BookPagination.pack(blocks([199, 199]), columnHeight: 400, spacing: 3).columns.count, 2)
    }

    func test_pack_roundingSlackOfHalfAPoint() {
        XCTAssertEqual(BookPagination.pack(blocks([200.4]), columnHeight: 200, spacing: 0).columns[0].overflows, false)
        XCTAssertEqual(BookPagination.pack(blocks([201]), columnHeight: 200, spacing: 0).columns[0].overflows, true)
    }

    func test_pack_cutsAVerseBetweenLines_andCarriesItOverThePage() {
        // After verse 1 and the spacing, page 1 has 98 pt left: verse 2's first two lines
        // (it may end every 40 pt). Page 2 picks up there.
        var b = blocks([300, 200, 100])
        b[1].breaks = [40, 80, 120, 160]
        let p = BookPagination.pack(b, columnHeight: 400, spacing: 2)
        XCTAssertEqual(p.columns.map(\.ids), [[1, 2], [2, 3]])
        XCTAssertEqual(p.columns[0].used, 302 + 80, accuracy: 0.001)
        XCTAssertEqual(p.columns[1].offset, 80, accuracy: 0.001)
        XCTAssertEqual(p.columns[1].used, 120 + 2 + 100, accuracy: 0.001)
        XCTAssertEqual(Array(p.columns[1].startingIDs), [3], "verse 2 began on page 1")
    }

    func test_pack_carriedOverLine_sitsWhereAFirstLineWould() {
        // Page 2 begins with verse 2's third line: it gets the lead-in a verse's first
        // line has, and that room is no longer there for verse 3 (398 + 5 > 400).
        var b = blocks([300, 200, 276])
        b[1].breaks = [40, 80, 120, 160]
        XCTAssertEqual(BookPagination.pack(b, columnHeight: 400, spacing: 2).columns.map(\.ids), [[1, 2], [2, 3]])
        let p = BookPagination.pack(b, columnHeight: 400, spacing: 2, continuationLead: 5)
        XCTAssertEqual(p.columns.map(\.ids), [[1, 2], [2], [3]])
        XCTAssertEqual(p.columns.map(\.lead), [0, 5, 0])
        XCTAssertLessThanOrEqual(p.columns[1].used + p.columns[1].lead, 400.5)
    }

    func test_pack_verseLongerThanAPage_runsOverSeveralPages() {
        var b = blocks([1000])
        b[0].breaks = stride(from: 30, to: 1000, by: 30).map { CGFloat($0) }
        let p = BookPagination.pack(b, columnHeight: 400, spacing: 2)
        XCTAssertEqual(p.columns.map(\.ids), [[1], [1], [1]])
        XCTAssertEqual(p.columns.map(\.offset), [0, 390, 780])
        XCTAssertEqual(p.columns.map(\.used), [390, 390, 220])
        XCTAssertFalse(p.columns.contains { $0.overflows })
    }

    func test_pack_uncuttableVerseTallerThanAPage_getsAScrollingPageOfItsOwn() {
        let p = BookPagination.pack(blocks([100, 700, 100]), columnHeight: 400, spacing: 2)
        XCTAssertEqual(p.columns.map(\.ids), [[1], [2], [3]])
        XCTAssertEqual(p.columns.map(\.overflows), [false, true, false])
    }

    func test_pack_firstBlockTallerThanAPage() {
        let p = BookPagination.pack(blocks([900, 50]), columnHeight: 400, spacing: 2)
        XCTAssertEqual(p.columns.map(\.ids), [[1], [2]])
        XCTAssertEqual(p.columns.map(\.overflows), [true, false])
    }

    func test_pack_noLineFitsOnAPage_cutsAtItsFoot() {
        // Room between lines only 600 pt down: text never does this, but it must end.
        var b = blocks([900])
        b[0].breaks = [600]
        let p = BookPagination.pack(b, columnHeight: 400, spacing: 2)
        XCTAssertEqual(p.columns.map(\.offset), [0, 400, 600])
        XCTAssertEqual(p.columns.map(\.used), [400, 200, 300])
    }

    func test_pack_nothingToPack_stillOnePage() {
        let p = BookPagination.pack([], columnHeight: 400, spacing: 2)
        XCTAssertEqual(p.columns.count, 1)
        XCTAssertEqual(p.spreadCount, 1)
        XCTAssertNil(p.firstVerse(ofSpread: 0))
    }

    // MARK: - Where a page may end inside a block

    func test_breaks_betweenLines_twoAboveAndOneBelow() {
        // Five lines of 20 pt, 4 pt apart.
        let lines: [ClosedRange<CGFloat>] = (0..<5).map { CGFloat($0) * 24 ... CGFloat($0) * 24 + 20 }
        XCTAssertEqual(BookPagination.breaks(inTexts: [lines]), [46, 70, 94])
    }

    func test_breaks_titleNeverEndsAPage() {
        // A one-line title over a three-line verse: the first place to end is after the
        // verse's second line, never after the title or the verse's first line.
        let title: [ClosedRange<CGFloat>] = [0...30]
        let verse: [ClosedRange<CGFloat>] = [40...60, 64...84, 88...108]
        XCTAssertEqual(BookPagination.breaks(inTexts: [title, verse]), [86])
    }

    func test_breaks_longTitle_staysWholeBesideItsVerse() {
        // «Viviendo en el» closed the left page and «Espíritu» opened the right one.
        let title: [ClosedRange<CGFloat>] = [0...30, 34...64, 68...98]
        let verse: [ClosedRange<CGFloat>] = [110...130, 134...154, 158...178, 182...202]
        XCTAssertEqual(BookPagination.breaks(inTexts: [title, verse], verse: 1, pageHeight: 400), [156, 180])
        // One the verse carries for the next chapter, too.
        let next: [ClosedRange<CGFloat>] = [220...250, 254...284, 288...318]
        XCTAssertEqual(BookPagination.breaks(inTexts: [title, verse, next], verse: 1, pageHeight: 400), [156, 180])
    }

    func test_breaks_titleTallerThanAPage_isCutRatherThanThroughALine() {
        let title: [ClosedRange<CGFloat>] = [0...30, 34...64, 68...98]
        let verse: [ClosedRange<CGFloat>] = [110...130, 134...154, 158...178, 182...202]
        // Down to the verse's second line it takes 156 pt.
        XCTAssertEqual(BookPagination.breaks(inTexts: [title, verse], verse: 1, pageHeight: 150), [66, 156, 180])
        // The same at the foot: the last cut leaves the verse's end and the next chapter's title.
        let next: [ClosedRange<CGFloat>] = [220...250, 254...284, 288...318]
        XCTAssertTrue(BookPagination.breaks(inTexts: [title, verse, next], verse: 1, pageHeight: 130).contains(286))
        // Every piece the pages are made of then fits one.
        let blocks = [BookPagination.Block(id: 1, height: 202, breaks: BookPagination.breaks(inTexts: [title, verse], verse: 1, pageHeight: 150))]
        for column in BookPagination.pack(blocks, columnHeight: 150, spacing: 0).columns {
            XCTAssertLessThanOrEqual(column.used, 150.5)
            XCTAssertFalse(column.overflows)
        }
    }

    func test_breaks_twoLineVerse_staysWhole() {
        XCTAssertEqual(BookPagination.breaks(inTexts: [[0...20, 24...44]]), [])
        XCTAssertEqual(BookPagination.breaks(inTexts: []), [])
    }

    func test_breaks_neverThroughAnotherTextsLine() {
        let verse: [ClosedRange<CGFloat>] = [0...20, 24...44, 48...68, 72...92]
        let beside: [ClosedRange<CGFloat>] = [30...60]
        XCTAssertEqual(BookPagination.breaks(inTexts: [verse, beside]), [70])
    }

    func test_breaks_linesSetTighterThanTheirGlyphs_areNeverCut() {
        let verse: [ClosedRange<CGFloat>] = [0...22, 20...42, 40...62]
        XCTAssertEqual(BookPagination.breaks(inTexts: [verse]), [])
    }

    func test_breaks_linesInAnyOrder() {
        let lines: [ClosedRange<CGFloat>] = [48...68, 0...20, 24...44]
        XCTAssertEqual(BookPagination.breaks(inTexts: [lines]), [46])
    }

    // MARK: - Lookups

    private var sample: BookPagination {
        // Pages: [opener,1,2] [2…,3,4] [5,6,7] [7…,8]: verses 2 and 7 run over a page.
        // Spreads: 0 = pages 1–2, 1 = pages 3–4.
        BookPagination(columns: [
            .init(ids: [BookPagination.openerID, 1, 2]),
            .init(ids: [2, 3, 4], offset: 30),
            .init(ids: [5, 6, 7]),
            .init(ids: [7, 8], offset: 50),
        ])
    }

    func test_spreadCount_twoPagesASpread() {
        XCTAssertEqual(sample.spreadCount, 2)
        XCTAssertEqual(BookPagination(columns: [.init(ids: [1]), .init(ids: [2]), .init(ids: [3])]).spreadCount, 2)
    }

    func test_columnsOfSpread_lastSpreadMayEndOnTheLeftPage() {
        let p = BookPagination(columns: [.init(ids: [1]), .init(ids: [2]), .init(ids: [3])])
        let last = p.columns(ofSpread: 1)
        XCTAssertEqual(last.left?.ids, [3])
        XCTAssertNil(last.right)
        // Out of range clamps instead of trapping.
        XCTAssertEqual(p.columns(ofSpread: 99).left?.ids, [3])
        XCTAssertEqual(p.columns(ofSpread: -3).left?.ids, [1])
    }

    func test_spreadContainingVerse_isWhereItBegins() {
        XCTAssertEqual(sample.spread(containingVerse: 1), 0)
        XCTAssertEqual(sample.spread(containingVerse: 2), 0)
        XCTAssertEqual(sample.spread(containingVerse: 4), 0)
        XCTAssertEqual(sample.spread(containingVerse: 5), 1)
        XCTAssertEqual(sample.spread(containingVerse: 7), 1)
        XCTAssertEqual(sample.spread(containingVerse: 8), 1)
        // Verse 4 begins on spread 0 and runs onto spread 1: it belongs to spread 0.
        let runsOn = BookPagination(columns: [
            .init(ids: [1, 2]), .init(ids: [3, 4]), .init(ids: [4, 5], offset: 20), .init(ids: [6]),
        ])
        XCTAssertEqual(runsOn.spread(containingVerse: 4), 0)
        XCTAssertEqual(runsOn.verses(inSpread: 1), [4, 5, 6])
        XCTAssertEqual(runsOn.firstVerse(ofSpread: 1), 5, "the reading position is the first verse that begins there")
    }

    func test_spreadContainingVerse_missingVerse_usesNearest() {
        // A version with fewer verses: verse 12 → nearest is 8.
        XCTAssertEqual(sample.spread(containingVerse: 12), 1)
        XCTAssertEqual(sample.spread(containingVerse: 0), 0)
    }

    func test_spreadContainingVerse_noVerses_isNil() {
        XCTAssertNil(BookPagination(columns: [.init(ids: [BookPagination.openerID])]).spread(containingVerse: 3))
    }

    func test_versesInSpread_leaveOutTheOpener_andCountARunOnVerseOnce() {
        XCTAssertEqual(sample.verses(inSpread: 0), [1, 2, 3, 4])
        XCTAssertEqual(sample.verses(inSpread: 1), [5, 6, 7, 8])
        XCTAssertEqual(sample.firstVerse(ofSpread: 0), 1)
        XCTAssertEqual(sample.firstVerse(ofSpread: 1), 5)
    }

    func test_firstVerse_spreadThatOnlyCarriesOneVerse() {
        let p = BookPagination(columns: [
            .init(ids: [1]), .init(ids: [1], offset: 400), .init(ids: [1], offset: 800), .init(ids: [1], offset: 1200),
        ])
        XCTAssertEqual(p.firstVerse(ofSpread: 1), 1)
    }

    func test_verseRange_ofAPage_includesARunOnVerse() {
        XCTAssertEqual(BookPagination.verseRange(of: sample.columns[0]), 1...2)
        XCTAssertEqual(BookPagination.verseRange(of: sample.columns[1]), 2...4)
        XCTAssertEqual(BookPagination.verseRange(of: sample.columns[3]), 7...8)
        XCTAssertNil(BookPagination.verseRange(of: .init(ids: [BookPagination.openerID])))
        XCTAssertNil(BookPagination.verseRange(of: nil))
    }

    // MARK: - Which spread opens

    func test_spreadToShow_endLanding_opensLastSpread() {
        XCTAssertEqual(BookPagination.spreadToShow(in: sample, landing: .end, anchor: 1, selected: 1, selectedWasVisible: true), 1)
    }

    func test_spreadToShow_verseLanding_opensItsSpread() {
        XCTAssertEqual(BookPagination.spreadToShow(in: sample, landing: .verse(6), anchor: 1, selected: 1, selectedWasVisible: false), 1)
        XCTAssertEqual(BookPagination.spreadToShow(in: sample, landing: .verse(2), anchor: 6, selected: 6, selectedWasVisible: false), 0)
    }

    func test_spreadToShow_keep_followsTheReadingPosition() {
        XCTAssertEqual(BookPagination.spreadToShow(in: sample, landing: .keep, anchor: 5, selected: 1, selectedWasVisible: false), 1)
    }

    func test_spreadToShow_keep_selectedVersePushedOff_followsIt() {
        // The reader was studying verse 5 on screen with anchor 3; after growing it moved on.
        XCTAssertEqual(BookPagination.spreadToShow(in: sample, landing: .keep, anchor: 3, selected: 5, selectedWasVisible: true), 1)
    }

    func test_spreadToShow_keep_tappedLinesCarriedOver_stayOnTheirSpread() {
        // Verse 4 begins at the foot of spread 0 and carries over to spread 1, where the
        // reader taps it for study. It still begins on spread 0, but its lines show here.
        let pages = BookPagination(columns: [
            .init(ids: [BookPagination.openerID, 1, 2]),
            .init(ids: [3, 4]),
            .init(ids: [4, 5, 6], offset: 40),
            .init(ids: [7, 8]),
        ])
        let anchor = pages.firstVerse(ofSpread: 1)
        XCTAssertEqual(anchor, 5)
        XCTAssertEqual(pages.spreadToShow(anchor: anchor, selected: 4, current: 1), 1, "stays where the lines were tapped")
        XCTAssertEqual(pages.spreadToShow(anchor: anchor, selected: 4, current: nil), 0,
                       "without the spread on screen it goes to where the verse begins (the old turn back)")
        XCTAssertEqual(pages.spreadToShow(anchor: 1, selected: 4, current: 0), 0, "tapped where it begins: that spread")
    }

    func test_spreadToShow_keep_selectedVerseOffScreenBefore_doesNotPull() {
        XCTAssertEqual(BookPagination.spreadToShow(in: sample, landing: .keep, anchor: 3, selected: 8, selectedWasVisible: false), 0)
    }

    func test_spreadToShow_keep_withoutAnchor_opensFirstSpread() {
        XCTAssertEqual(BookPagination.spreadToShow(in: sample, landing: .keep, anchor: nil, selected: nil, selectedWasVisible: false), 0)
    }

    // MARK: - Heads and footers

    func test_pagesRemaining() {
        XCTAssertEqual(BookPagination.pagesRemaining(afterSpread: 0, columnCount: 5), 3)
        XCTAssertEqual(BookPagination.pagesRemaining(afterSpread: 1, columnCount: 5), 1)
        XCTAssertEqual(BookPagination.pagesRemaining(afterSpread: 2, columnCount: 5), 0)
        XCTAssertEqual(BookPagination.pagesRemaining(afterSpread: 9, columnCount: 5), 0)
    }

    func test_remainingLabel_isSpanishAndSingularAware() {
        XCTAssertEqual(BookPagination.remainingLabel(pages: 0).text, "Fin del capítulo")
        XCTAssertEqual(BookPagination.remainingLabel(pages: 1).text, "Queda 1 pág. en el capítulo")
        XCTAssertEqual(BookPagination.remainingLabel(pages: 3).text, "Quedan 3 págs. en el capítulo")
        XCTAssertEqual(BookPagination.remainingLabel(pages: 3).spoken, "Quedan 3 páginas en el capítulo")
        // For a narrow column: it was cut, «Quedan 106 págs. en el capít…».
        XCTAssertEqual(BookPagination.remainingLabel(pages: 106).short, "Quedan 106 págs.")
        XCTAssertEqual(BookPagination.remainingLabel(pages: 1).short, "Queda 1 pág.")
    }

    func test_bookProgress_likeKindlePercent() {
        // Romanos 13 of 16, first of two spreads: (12 + 1/2) / 16 = 78 %.
        XCTAssertEqual(BookPagination.bookProgress(chapter: 13, chapters: 16, spread: 0, spreadCount: 2), 78)
        XCTAssertEqual(BookPagination.bookProgress(chapter: 13, chapters: 16, spread: 1, spreadCount: 2), 81)
        XCTAssertEqual(BookPagination.bookProgress(chapter: 16, chapters: 16, spread: 2, spreadCount: 3), 100)
        // One-chapter book (Judas).
        XCTAssertEqual(BookPagination.bookProgress(chapter: 1, chapters: 1, spread: 0, spreadCount: 4), 25)
    }

    func test_bookProgress_badInput_staysInRange() {
        XCTAssertEqual(BookPagination.bookProgress(chapter: 3, chapters: 0, spread: 0, spreadCount: 1), 0)
        XCTAssertEqual(BookPagination.bookProgress(chapter: 99, chapters: 16, spread: 99, spreadCount: 2), 100)
        XCTAssertEqual(BookPagination.bookProgress(chapter: -4, chapters: 16, spread: -1, spreadCount: 2), 3)
    }

    func test_runningHead() {
        XCTAssertEqual(BookPagination.runningHead(bookName: "Romanos", chapter: 13, verses: 1...4), "Romanos 13:1–4")
        XCTAssertEqual(BookPagination.runningHead(bookName: "Romanos", chapter: 13, verses: 7...7), "Romanos 13:7")
        XCTAssertEqual(BookPagination.runningHead(bookName: "Romanos", chapter: 13, verses: nil), "Romanos 13")
    }

    func test_locationFromPresentedKey() {
        XCTAssertEqual(BookPagination.location(fromPresentedKey: "/m/Reina Valera 1960.bbli|45|13")?.book, 45)
        XCTAssertEqual(BookPagination.location(fromPresentedKey: "/m/Reina Valera 1960.bbli|45|13")?.chapter, 13)
        // A "|" inside the module path does not confuse it.
        XCTAssertEqual(BookPagination.location(fromPresentedKey: "/m/odd|name.bbli|19|119")?.chapter, 119)
        XCTAssertNil(BookPagination.location(fromPresentedKey: nil))
        XCTAssertNil(BookPagination.location(fromPresentedKey: "garbage"))
        XCTAssertNil(BookPagination.location(fromPresentedKey: "/m/x.bbli|Romanos|13"))
    }

    // MARK: - Where the pages go

    private let inner = CGSize(width: 951, height: 669)

    func test_geometry_noFoldReported_splitsAtTheMiddle() {
        let g = BookSpreadGeometry.make(size: inner, leadingInset: 0, trailingInset: 0, topInset: 0, bottomInset: 0, fold: nil, fontSize: 24)
        XCTAssertEqual(g.spineX, 475.5, accuracy: 0.001)
        XCTAssertEqual(g.leftColumn.width, g.rightColumn.width, accuracy: 0.001)
        XCTAssertEqual(g.spineX - g.leftColumn.maxX, BookSpreadGeometry.centreGutter, accuracy: 0.001)
        XCTAssertEqual(g.rightColumn.minX - g.spineX, BookSpreadGeometry.centreGutter, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(g.leftColumn.minX, BookSpreadGeometry.minOuterMargin - 0.001)
        XCTAssertLessThanOrEqual(g.rightColumn.maxX, inner.width - BookSpreadGeometry.minOuterMargin + 0.001)
    }

    func test_geometry_tabRailOnOneSide_mirrorsItsMarginOnBothPages() {
        let g = BookSpreadGeometry.make(size: inner, leadingInset: 0, trailingInset: 84, topInset: 0, bottomInset: 0, fold: nil, fontSize: 24)
        XCTAssertEqual(g.outerMargin, 96, accuracy: 0.001)
        XCTAssertLessThanOrEqual(g.rightColumn.maxX, inner.width - 96 + 0.001, "text must clear the rail")
        XCTAssertGreaterThanOrEqual(g.leftColumn.minX, 96 - 0.001)
        XCTAssertEqual(g.leftColumn.width, g.rightColumn.width, accuracy: 0.001)
    }

    func test_geometry_foldOffCentre_spineFollowsTheFold() {
        let fold = CGRect(x: 440, y: 0, width: 30, height: 669)
        let g = BookSpreadGeometry.make(size: inner, leadingInset: 0, trailingInset: 0, topInset: 0, bottomInset: 0, fold: fold, fontSize: 24)
        XCTAssertEqual(g.spineX, 455, accuracy: 0.001)
        // Text keeps clear of the fold region on both sides, by the same amount.
        XCTAssertLessThanOrEqual(g.leftColumn.maxX, fold.minX)
        XCTAssertGreaterThanOrEqual(g.rightColumn.minX, fold.maxX)
        XCTAssertEqual(g.spineX - g.leftColumn.maxX, g.rightColumn.minX - g.spineX, accuracy: 0.001)
        XCTAssertEqual(g.leftColumn.width, g.rightColumn.width, accuracy: 0.001)
    }

    func test_geometry_hairlineFold_stillGetsAFullGutter() {
        let fold = CGRect(x: 475, y: 0, width: 0, height: 669)
        let g = BookSpreadGeometry.make(size: inner, leadingInset: 0, trailingInset: 0, topInset: 0, bottomInset: 0, fold: fold, fontSize: 24)
        XCTAssertEqual(g.rightColumn.minX - g.leftColumn.maxX, BookSpreadGeometry.centreGutter * 2, accuracy: 0.001)
    }

    func test_geometry_textAreaSitsBetweenHeadAndFooter() {
        let g = BookSpreadGeometry.make(size: inner, leadingInset: 0, trailingInset: 0, topInset: 24, bottomInset: 20, fold: nil, fontSize: 24)
        XCTAssertGreaterThanOrEqual(g.headTop, 24)
        XCTAssertGreaterThan(g.leftColumn.minY, g.headTop + BookSpreadGeometry.headHeight)
        XCTAssertLessThan(g.leftColumn.maxY, g.footerBottom - BookSpreadGeometry.footerHeight)
        XCTAssertLessThanOrEqual(g.footerBottom, inner.height - 20)
        XCTAssertEqual(g.leftColumn.minY, g.rightColumn.minY)
        XCTAssertEqual(g.leftColumn.height, g.rightColumn.height)
    }

    func test_geometry_tinyWindow_keepsMinimums() {
        let g = BookSpreadGeometry.make(size: CGSize(width: 100, height: 80), leadingInset: 0, trailingInset: 0, topInset: 0, bottomInset: 0, fold: nil, fontSize: 24)
        XCTAssertEqual(g.columnSize.width, BookSpreadGeometry.minColumnWidth)
        XCTAssertEqual(g.columnSize.height, BookSpreadGeometry.minColumnHeight)
    }

    func test_spineRegion_picksTheTallBandNearTheMiddle() {
        let fold = CGRect(x: 460, y: 0, width: 30, height: 669)
        XCTAssertEqual(BookSpreadGeometry.spineRegion([fold], in: inner), fold)
        // A line with no width still counts.
        let line = CGRect(x: 475, y: 0, width: 0, height: 669)
        XCTAssertEqual(BookSpreadGeometry.spineRegion([line], in: inner), line)
    }

    func test_spineRegion_ignoresWhatIsNotAVerticalFold() {
        // Held upright the fold runs across the page.
        XCTAssertNil(BookSpreadGeometry.spineRegion([CGRect(x: 0, y: 460, width: 669, height: 30)], in: CGSize(width: 669, height: 951)))
        // Off to one side, short, or too wide to be a hinge.
        XCTAssertNil(BookSpreadGeometry.spineRegion([CGRect(x: 40, y: 0, width: 30, height: 669)], in: inner))
        XCTAssertNil(BookSpreadGeometry.spineRegion([CGRect(x: 460, y: 0, width: 30, height: 100)], in: inner))
        XCTAssertNil(BookSpreadGeometry.spineRegion([CGRect(x: 300, y: 0, width: 350, height: 669)], in: inner))
        XCTAssertNil(BookSpreadGeometry.spineRegion([], in: inner))
    }
}

// MARK: - Reader state

@MainActor
final class BookReaderStateTests: XCTestCase {

    /// Ten verses of 100 pt in 250 pt pages: [opener(50),1] [2,3] [4,5] [6,7] [8,9] [10].
    private func chapterBlocks(tallVerse: Int? = nil) -> [BookPagination.Block] {
        var blocks = [BookPagination.Block(id: BookPagination.openerID, height: 50)]
        for verse in 1...10 {
            blocks.append(BookPagination.Block(id: verse, height: verse == tallVerse ? 240 : 100))
        }
        return blocks
    }

    private func layOut(_ state: BookReaderState, chapter: String = "/m.bbli|45|13", selected: Int = 1, tallVerse: Int? = nil) {
        state.layOut(chapter: chapter, blocks: chapterBlocks(tallVerse: tallVerse), columnHeight: 250, spacing: 2, selectedVerse: selected)
    }

    func test_firstLayout_opensAtTheSelectedVerse() {
        let state = BookReaderState()
        layOut(state, selected: 7)
        XCTAssertEqual(state.spread, 1, "verse 7 is on pages 3–4")
        XCTAssertEqual(state.anchorVerse, 7, "the place kept is the verse opened at, not the first on its spread")
        XCTAssertEqual(state.landing, .keep)
        XCTAssertEqual(state.columnHeight, 250)
    }

    func test_turnBackFromNextChapter_landsOnLastSpread() {
        let state = BookReaderState()
        layOut(state, chapter: "/m.bbli|45|14")
        state.landing = .end
        layOut(state, chapter: "/m.bbli|45|13", selected: 1)
        XCTAssertEqual(state.spread, state.pagination!.spreadCount - 1)
        XCTAssertEqual(state.landing, .keep, "a landing is used once")
    }

    func test_relayout_keepsTheReadingPosition() {
        let state = BookReaderState()
        layOut(state, selected: 1)
        state.show(spread: 2)
        XCTAssertEqual(state.anchorVerse, 8)
        // Bigger text: every verse taller, so verse 8 lands on a later spread.
        let taller = chapterBlocks().map { BookPagination.Block(id: $0.id, height: $0.height * 1.6) }
        state.layOut(chapter: "/m.bbli|45|13", blocks: taller, columnHeight: 250, spacing: 2, selectedVerse: 1)
        XCTAssertEqual(state.pagination?.spread(containingVerse: 8), state.spread)
        XCTAssertEqual(state.anchorVerse, 8, "the anchor stays the verse the reader was on")
    }

    func test_relayout_selectedVerseGrowsOffScreen_staysInView() {
        let state = BookReaderState()
        layOut(state, selected: 3)
        XCTAssertEqual(state.verses, [1, 2, 3])
        // Verse 3 grows for study (tokens) and no longer fits on pages 1–2.
        layOut(state, selected: 3, tallVerse: 3)
        XCTAssertTrue(state.pagination!.verses(inSpread: state.spread).contains(3))
    }

    func test_turn_insideAndAcrossTheChapter() {
        let state = BookReaderState()
        layOut(state)
        let key = "/m.bbli|45|13"
        XCTAssertEqual(state.turn(.next, chapter: key), .spread(1))
        XCTAssertEqual(state.turn(.previous, chapter: key), .previousChapter)
        state.show(spread: state.pagination!.spreadCount - 1)
        XCTAssertEqual(state.turn(.next, chapter: key), .nextChapter)
        XCTAssertNil(state.turn(.none, chapter: key))
    }

    func test_turn_pagesOfAnotherChapter_doNothing() {
        let state = BookReaderState()
        layOut(state)
        XCTAssertNil(state.turn(.next, chapter: "/m.bbli|45|14"))
        XCTAssertNil(BookReaderState().turn(.next, chapter: "/m.bbli|45|13"))
    }

    func test_reveal_bringsUpTheVersesSpread_onlyWhenOffScreen() {
        let state = BookReaderState()
        layOut(state)
        state.reveal(verse: 2, chapter: "/m.bbli|45|13")
        XCTAssertEqual(state.spread, 0, "already on screen")
        state.reveal(verse: 9, chapter: "/m.bbli|45|13")
        XCTAssertEqual(state.spread, 2)
        XCTAssertEqual(state.anchorVerse, 8)
        state.reveal(verse: 1, chapter: "/m.bbli|45|99")
        XCTAssertEqual(state.spread, 2, "not for another chapter's pages")
    }

    func test_layout_finishesATurnInFlight() {
        let state = BookReaderState()
        XCTAssertTrue(state.swipe.commit(.next))
        layOut(state)
        XCTAssertFalse(state.swipe.isCommitting)
        XCTAssertEqual(state.swipe.opacity, 1)
    }

    // MARK: Turning over a chapter's edge

    private let romans14 = "/m.bbli|45|14"
    private let romans13 = "/m.bbli|45|13"

    private func layOut(_ state: BookReaderState, chapter: String, requested: String, selected: Int = 1, tallVerse: Int? = nil, columnHeight: CGFloat = 250) {
        state.layOut(
            chapter: chapter,
            requested: requested,
            blocks: chapterBlocks(tallVerse: tallVerse),
            columnHeight: columnHeight,
            spacing: 2,
            selectedVerse: selected
        )
    }

    func test_turnBack_oldChapterMeasuredAgain_waitsForThePreviousChapter() {
        // Study mode: as the turn moves the selection, the chapter still on screen is
        // measured again before the previous one loads. It must not take the turn's landing.
        let state = BookReaderState()
        layOut(state, chapter: romans14, requested: romans14)
        XCTAssertTrue(state.swipe.commit(.previous))
        state.beginChapterTurn(from: romans14, to: romans13, landing: .end)
        layOut(state, chapter: romans14, requested: romans13, tallVerse: 1)
        XCTAssertEqual(state.spread, 0, "the chapter being left keeps its place")
        XCTAssertTrue(state.swipe.isCommitting, "the page stays turned away until Romanos 13 is here")

        layOut(state, chapter: romans13, requested: romans13)
        XCTAssertEqual(state.spread, state.pagination!.spreadCount - 1, "turned back: its last spread")
        XCTAssertFalse(state.swipe.isCommitting)
        XCTAssertEqual(state.swipe.opacity, 1)
    }

    func test_turnBack_thenTheReaderGoesElsewhere_opensThereAtTheSelectedVerse() {
        let state = BookReaderState()
        layOut(state, chapter: romans14, requested: romans14)
        state.beginChapterTurn(from: romans14, to: romans13, landing: .end)
        // Romanos 13 never came (no such chapter, or a jump first): Juan 3 opens at its verse.
        let john3 = "/m.bbli|43|3"
        layOut(state, chapter: john3, requested: john3, selected: 7)
        XCTAssertEqual(state.spread, 1, "verse 7's spread, not the last one")
        layOut(state, chapter: romans13, requested: romans13, selected: 1)
        XCTAssertEqual(state.spread, 0, "the turn's landing is not kept for later")
    }

    func test_turn_backToTheChapterOnScreen_settlesInsteadOfWaiting() {
        let state = BookReaderState()
        layOut(state, chapter: romans13, requested: romans13)
        XCTAssertTrue(state.swipe.commit(.next))
        state.beginChapterTurn(from: romans13, to: romans14, landing: .keep)
        // The reader asked for Romanos 13 again before 14 loaded; it is measured again.
        layOut(state, chapter: romans13, requested: romans13)
        XCTAssertFalse(state.swipe.isCommitting, "never left turned away with its turns disabled")
        XCTAssertEqual(state.spread, 0)
    }

    func test_cancelChapterTurn_onlyBackAtTheChapterItLeft() {
        let state = BookReaderState()
        XCTAssertFalse(state.cancelChapterTurn(backAt: romans13))
        state.beginChapterTurn(from: romans13, to: romans14, landing: .keep)
        // Romanos 14 came from the cache before the view looked: the turn must still land.
        XCTAssertFalse(state.cancelChapterTurn(backAt: romans14))
        XCTAssertTrue(state.cancelChapterTurn(backAt: romans13))
        XCTAssertFalse(state.cancelChapterTurn(backAt: romans13))
    }

    func test_turnBack_cachedChapterArrivesFirst_stillLandsOnItsLastSpread() {
        let state = BookReaderState()
        layOut(state, chapter: romans14, requested: romans14)
        XCTAssertTrue(state.swipe.commit(.previous))
        state.beginChapterTurn(from: romans14, to: romans13, landing: .end)
        XCTAssertFalse(state.cancelChapterTurn(backAt: romans13))
        layOut(state, chapter: romans13, requested: romans13)
        XCTAssertEqual(state.spread, state.pagination!.spreadCount - 1)
        XCTAssertFalse(state.swipe.isCommitting)
    }

    func test_turnedBack_staysOnTheLastSpread_whenThePagesChange() {
        // Pages of 250 pt: 3 spreads, the last opening at verse 8. Pages of 200 pt: 5
        // spreads, verse 8 on the 4th. The reader turned back to the end, so the end it stays.
        let state = BookReaderState()
        state.beginChapterTurn(from: romans14, to: romans13, landing: .end)
        layOut(state, chapter: romans13, requested: romans13)
        XCTAssertEqual(state.spread, 2)
        layOut(state, chapter: romans13, requested: romans13, columnHeight: 200)
        XCTAssertEqual(state.pagination?.spreadCount, 5)
        XCTAssertEqual(state.spread, 4, "still the chapter's last spread")
        // A page turned by the reader ends that.
        state.show(spread: 3)
        layOut(state, chapter: romans13, requested: romans13, columnHeight: 250)
        XCTAssertEqual(state.spread, state.pagination!.spread(containingVerse: state.anchorVerse!))
        XCTAssertNotEqual(state.spread, 2, "no longer pinned to the end")
    }

    func test_turnedBack_thenReopenedAtAVerse_keepsThatVerse() throws {
        // Turned back to Romanos 13's end, off to the list without turning a page, and back
        // into the book at a verse on the second spread (the selected verse is still 1, on
        // the first): the book opens there, and a later re-layout keeps it there.
        let state = BookReaderState()
        state.beginChapterTurn(from: romans14, to: romans13, landing: .end)
        layOut(state, chapter: romans13, requested: romans13)
        XCTAssertEqual(state.spread, 2)
        let verse = try XCTUnwrap(state.pagination?.firstVerse(ofSpread: 1))
        state.handOffToList()
        state.landing = .verse(verse)
        layOut(state, chapter: romans13, requested: romans13)
        XCTAssertEqual(state.spread, 1)
        layOut(state, chapter: romans13, requested: romans13)
        XCTAssertEqual(state.spread, 1, "not back at the end it was once turned back to")
    }

    func test_openedAtAVerse_keepsThatVerse_whenThePagesChange() {
        let state = BookReaderState()
        state.landing = .verse(9)
        layOut(state, chapter: romans13, requested: romans13)
        XCTAssertEqual(state.spread, 2)
        XCTAssertEqual(state.anchorVerse, 9)
        layOut(state, chapter: romans13, requested: romans13, columnHeight: 200)
        XCTAssertTrue(state.pagination!.verses(inSpread: state.spread).contains(9), "verse 9 still on screen")
    }

    // MARK: Handing over to the scrolling list

    func test_handOff_opensTheListAtTheBooksPlace_inThatChapterOnly() {
        let state = BookReaderState()
        layOut(state, chapter: romans13, requested: romans13)
        state.show(spread: 2)
        state.handOffToList()
        XCTAssertNil(state.takeListHandoff(chapter: romans14), "another chapter's list does not move")
        XCTAssertNil(state.takeListHandoff(chapter: romans13), "taken once")
        state.handOffToList()
        XCTAssertEqual(state.takeListHandoff(chapter: romans13), 8)
        XCTAssertNil(state.takeListHandoff(chapter: romans13))
    }

    // MARK: The list's place through a change of its window

    func test_listPlace_isTheReaders_notWhatTheListShowsWhileThePhoneTurns() {
        // The list tells its new layout before or after the window tells its size: both must do.
        for noticeFirst in [true, false] {
            let state = BookReaderState()
            state.listShows([1, 2, 3], at: 10)
            state.listShows([143, 144, 145], at: 20)
            if noticeFirst { state.listShows([172, 173], at: 29.9) }
            state.windowResizes(at: 30)
            state.windowResizes(at: 30.01)
            state.listShows([165, 166], at: 30.02)
            state.listShows([], at: 30.03)
            XCTAssertEqual(state.listTopVerse, 143, "the list told first: \(noticeFirst)")
            XCTAssertEqual(state.placeAfterResize(), 143)
            XCTAssertNil(state.placeAfterResize(), "put back once")
            state.listShows([150, 151], at: 31)
            XCTAssertEqual(state.listTopVerse, 150, "read on from there")
        }
    }

    func test_listPlace_whileScrolling_isAMomentOld_notWhereTheScrollBegan() {
        let state = BookReaderState()
        state.listShows([1], at: 1)
        for step in 1...40 { state.listShows([step * 2, step * 2 + 1], at: 5 + Double(step) * 0.05) }
        state.windowResizes(at: 7.01)
        let place = state.listTopVerse ?? 0
        XCTAssertGreaterThan(place, 66)
        XCTAssertLessThanOrEqual(place, 80)
    }

    func test_listPlace_putAtAVerse_holdsWhicheverComesFirst() {
        // The book closes: the list is put at the book's verse just before or just after the
        // window changes size, and what it showed before that was the top of the chapter.
        for windowFirst in [true, false] {
            let state = BookReaderState()
            state.listShows([1, 2], at: 40)
            if windowFirst { state.windowResizes(at: 40.05) }
            state.placeList(at: 150, at: 40.06)
            if !windowFirst { state.windowResizes(at: 40.1) }
            XCTAssertEqual(state.listTopVerse, 150)
            XCTAssertEqual(state.placeAfterResize(), windowFirst ? nil : 150)
        }
        let state = BookReaderState()
        state.listShows([90], at: 1)
        state.placeList(at: nil)
        XCTAssertNil(state.listTopVerse, "another chapter: no place in it yet")
        state.windowResizes(at: 3)
        XCTAssertNil(state.placeAfterResize())
    }

    func test_handOff_endsATurnInFlight() {
        let state = BookReaderState()
        layOut(state, chapter: romans13, requested: romans13)
        state.beginChapterTurn(from: romans13, to: romans14, landing: .keep)
        state.handOffToList()
        XCTAssertFalse(state.cancelChapterTurn(backAt: romans13), "the turn ended with the book")
    }
}

private extension BookReaderState {
    var verses: [Int] { pagination?.verses(inSpread: spread) ?? [] }
}

// MARK: - Turning without a drag

@MainActor
final class BookTurnControlTests: XCTestCase {

    func test_commit_startsTheExitMorph_once() {
        let swipe = ChapterSwipeMorphController()
        XCTAssertTrue(swipe.commit(.next))
        XCTAssertTrue(swipe.isCommitting)
        XCTAssertEqual(swipe.pullDirection, .next)
        XCTAssertEqual(swipe.opacity, 0)
        XCTAssertFalse(swipe.commit(.previous), "one turn at a time")
        swipe.materializeIncoming()
        XCTAssertFalse(swipe.isCommitting)
        XCTAssertEqual(swipe.opacity, 1)
    }

    func test_commit_none_doesNothing() {
        let swipe = ChapterSwipeMorphController()
        XCTAssertFalse(swipe.commit(.none))
        XCTAssertFalse(swipe.isCommitting)
        XCTAssertEqual(swipe.opacity, 1)
    }
}

/// The book's tool rail takes a tap anywhere across it, so a tap that just misses a circle
/// still lands on that button and never on the page edge beside it (which turns the page).
private extension BookPagination {
    func spreadToShow(anchor: Int?, selected: Int, current: Int?) -> Int {
        BookPagination.spreadToShow(in: self, landing: .keep, anchor: anchor, selected: selected, selectedWasVisible: true, current: current)
    }
}

final class BookToolRailHitAreaTests: XCTestCase {
    /// A button's frame in the rail's own coordinates: centred in the column, `top` down.
    private func button(size: CGFloat, top: CGFloat) -> CGRect {
        let columnMid = 16 + BookToolRail.columnWidth / 2
        return CGRect(x: columnMid - size / 2, y: top, width: size, height: size)
    }

    func test_eachButton_takesTapsAcrossTheRail_andIntoThePageEdge() {
        for size in [CGFloat(38), BookToolRail.textCircle] {
            let frame = button(size: size, top: 100)
            let hits = BookToolRail.hitArea.path(in: frame).boundingRect
            XCTAssertEqual(hits.minX, 0, accuracy: 0.001, "\(size) pt button: from the screen's edge")
            XCTAssertEqual(hits.maxX, 92, accuracy: 0.001, "\(size) pt button: past the rail, into the page edge")
            XCTAssertGreaterThanOrEqual(hits.maxX, BookToolRail.width, "covers the whole rail")
            XCTAssertEqual(hits.minY, frame.minY - 5, accuracy: 0.001)
            XCTAssertEqual(hits.maxY, frame.maxY + 5, accuracy: 0.001)
        }
    }

    func test_neighbours_neverOverlap() {
        // 10 pt between the buttons of a group: each takes half.
        let upper = button(size: 38, top: 100)
        let lower = button(size: 38, top: upper.maxY + 10)
        let upperHits = BookToolRail.hitArea.path(in: upper).boundingRect
        let lowerHits = BookToolRail.hitArea.path(in: lower).boundingRect
        XCTAssertEqual(upperHits.maxY, lowerHits.minY, accuracy: 0.001, "they meet in the middle of the gap")
        XCTAssertFalse(upperHits.insetBy(dx: 0, dy: 0.01).intersects(lowerHits.insetBy(dx: 0, dy: 0.01)))
    }

    func test_hitArea_endsBeforeThePageText() {
        // The rail's buttons take taps 8 pt past the rail; the left page's text begins
        // further in, at every text size, so a tap on the text never lands on a button.
        for fontSize in [CGFloat(14), 24, 50] {
            let geometry = BookSpreadGeometry.make(
                size: CGSize(width: 951, height: 669),
                leadingInset: BookToolRail.width,
                trailingInset: 84,
                topInset: 0,
                bottomInset: 0,
                fold: nil,
                fontSize: fontSize
            )
            XCTAssertLessThan(BookToolRail.hitArea.width ?? .infinity, geometry.leftColumn.minX, "at \(fontSize) pt")
        }
    }

    func test_alone_aButtonTakesTapsOnItsCircleOnly() {
        // The bar over the list: the default.
        let frame = CGRect(x: 0, y: 0, width: 38, height: 38)
        let circle = ToolHitArea(width: nil).path(in: frame)
        XCTAssertEqual(circle.boundingRect, frame)
        XCTAssertTrue(circle.contains(CGPoint(x: 19, y: 19)))
        XCTAssertFalse(circle.contains(CGPoint(x: 1, y: 1)), "the corner outside the circle")
    }
}
