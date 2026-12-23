import CoreGraphics
import Foundation

// MARK: - When the chapter reads as an open book

/// The book spread is for the iPhone Duo's inner display held open like a book: a wide
/// window (regular × regular) that is wider than it is tall, on a phone.
///
/// Everywhere else the chapter keeps scrolling: iPad and ordinary iPhones, the Duo's outer
/// display, and its inner display held upright — which, the reader asked, should look the
/// way Espada does on an iPhone or iPad.
enum BookLayoutPolicy {
    /// The reader's choice, book or scroll; on by default. The Bible's toolbar and the
    /// appearance panel both set it.
    static let enabledKey = "espada.bookLayout"

    static func isAvailable(wideWindow: Bool, isPad: Bool, size: CGSize) -> Bool {
        wideWindow && !isPad && size.width > size.height
    }

    /// The appearance panel offers the choice where it matters: open on the inner display,
    /// upright or sideways (the book itself shows only sideways).
    static func offersChoice(wideWindow: Bool, isPad: Bool) -> Bool {
        wideWindow && !isPad
    }
}

// MARK: - Pages

/// A chapter's blocks — the chapter opener, then one block per verse with its section
/// titles — set as one long column and cut into the pages of two-page spreads.
///
/// A page ends where it is full, between two lines of a verse if need be, as a printed
/// Bible and Kindle do: the verse shows its first lines at the foot of one page and the
/// rest at the top of the next. A block is cut only where its measuring found room
/// between lines (`breaks(inTexts:)`). One with no such room (the chapter opener, the
/// verse open for study) moves whole to the next page, and if it is taller than a page it
/// gets one to itself and scrolls there.
struct BookPagination: Equatable {
    /// The chapter opener («ROMANOS / 13») is a block like any verse, but it is no verse.
    static let openerID = -1

    struct Block: Equatable {
        let id: Int
        let height: CGFloat
        /// Where a page may end inside the block, from its top, ascending. Empty: the
        /// block is never cut.
        var breaks: [CGFloat] = []
    }

    /// One page: a window onto the chapter's long column.
    struct Column: Equatable {
        /// The blocks the page shows, in order. The first may have begun on the page
        /// before (`offset` > 0); the last may go on over the page.
        var ids: [Int] = []
        /// How far into its first block the page begins.
        var offset: CGFloat = 0
        /// Height of the chapter the page shows.
        var used: CGFloat = 0
        /// A block taller than a page that cannot be cut: it has the page to itself and
        /// scrolls there, so its end is never lost.
        var overflows = false
        /// Space above a line carried over from the page before, so it sits where a
        /// verse's first line would.
        var lead: CGFloat = 0

        /// The blocks that begin on this page (not one carried over from the page before).
        var startingIDs: ArraySlice<Int> { offset > 0 ? ids.dropFirst() : ids[...] }
    }

    /// Where to open once a chapter has been laid out.
    enum Landing: Equatable {
        /// The same place: a re-layout (new width, text size, a verse growing for study).
        case keep
        /// The spread where this verse begins (or the nearest one the chapter has).
        case verse(Int)
        /// The chapter's last spread: a page turned back from the next chapter.
        case end
    }

    let columns: [Column]

    /// Two columns a spread; a chapter always has at least one.
    var spreadCount: Int { max(1, (columns.count + 1) / 2) }

    func clampedSpread(_ spread: Int) -> Int {
        min(max(0, spread), spreadCount - 1)
    }

    /// The left and right page of a spread. The right one is nil when the chapter ends on
    /// the left page.
    func columns(ofSpread spread: Int) -> (left: Column?, right: Column?) {
        let first = clampedSpread(spread) * 2
        let left = first < columns.count ? columns[first] : nil
        let right = first + 1 < columns.count ? columns[first + 1] : nil
        return (left, right)
    }

    /// The page a block begins on.
    func columnIndex(containing id: Int) -> Int? {
        columns.firstIndex { $0.startingIDs.contains(id) }
    }

    /// The spread where a verse begins; for a verse the chapter lacks (a version with
    /// fewer verses), where the nearest one begins.
    func spread(containingVerse verse: Int) -> Int? {
        if let column = columnIndex(containing: verse) { return column / 2 }
        let verses = columns.flatMap(\.ids).filter { $0 != Self.openerID }
        guard let nearest = verses.min(by: { abs($0 - verse) < abs($1 - verse) }),
              let column = columnIndex(containing: nearest) else { return nil }
        return column / 2
    }

    /// Every verse with a line on the spread, in reading order; one carried from the left
    /// page to the right counts once.
    func verses(inSpread spread: Int) -> [Int] {
        let pair = columns(ofSpread: spread)
        var seen = Set<Int>()
        return ((pair.left?.ids ?? []) + (pair.right?.ids ?? [])).filter { id in
            id != Self.openerID && seen.insert(id).inserted
        }
    }

    /// The first verse that begins on the spread: the reading position a re-layout keeps.
    /// On a spread that only carries on one long verse, that verse.
    func firstVerse(ofSpread spread: Int) -> Int? {
        let pair = columns(ofSpread: spread)
        let starting = Array(pair.left?.startingIDs ?? []) + Array(pair.right?.startingIDs ?? [])
        return starting.first { $0 != Self.openerID } ?? verses(inSpread: spread).first
    }

    /// First and last verse with a line on a page, for its running head.
    static func verseRange(of column: Column?) -> ClosedRange<Int>? {
        let verses = (column?.ids ?? []).filter { $0 != openerID }
        guard let first = verses.first, let last = verses.last else { return nil }
        return first...max(first, last)
    }

    // MARK: Cutting into pages

    /// `continuationLead`: space above a line carried over from the page before (a verse
    /// row's own top padding, so facing pages begin level).
    static func pack(
        _ blocks: [Block],
        columnHeight: CGFloat,
        spacing: CGFloat,
        continuationLead: CGFloat = 0
    ) -> BookPagination {
        guard !blocks.isEmpty else { return BookPagination(columns: [Column()]) }
        let pageHeight = max(columnHeight, 1)
        // Where each block starts on the chapter's long column.
        var tops: [CGFloat] = []
        var y: CGFloat = 0
        for block in blocks {
            tops.append(y)
            y += block.height + spacing
        }

        var columns: [Column] = []
        var index = 0
        var offset: CGFloat = 0
        while index < blocks.count {
            let start = tops[index] + offset
            let lead = offset > 0 ? min(max(0, continuationLead), pageHeight / 2) : 0
            // Half a point of slack, so rounding in the measured heights cannot push a
            // block that fits exactly onto the next page.
            let limit = pageHeight - lead + 0.5
            // The furthest place this page can end: the end of a block (the next page
            // starts at the next block) or a break inside one (the next page carries on
            // from it).
            var end: (index: Int, offset: CGFloat, y: CGFloat)?
            var i = index
            scan: while i < blocks.count {
                for cut in blocks[i].breaks where i > index || cut > offset + 0.01 {
                    guard tops[i] + cut - start <= limit else { break scan }
                    end = (i, cut, tops[i] + cut)
                }
                let blockEnd = tops[i] + blocks[i].height
                guard blockEnd - start <= limit else { break }
                end = (i + 1, 0, blockEnd)
                i += 1
            }

            if let end {
                let last = end.offset > 0 ? end.index : end.index - 1
                columns.append(Column(ids: blocks[index...last].map(\.id), offset: offset, used: end.y - start, lead: lead))
                index = end.index
                offset = end.offset
            } else if offset == 0, blocks[index].breaks.isEmpty {
                // Taller than a page and cannot be cut: a page to itself, scrolling.
                columns.append(Column(ids: [blocks[index].id], used: blocks[index].height, overflows: true))
                index += 1
            } else {
                // Not even one line fits, which text never does: cut at the page's foot.
                let room = pageHeight - lead
                columns.append(Column(ids: [blocks[index].id], offset: offset, used: room, lead: lead))
                offset += room
            }
        }
        return BookPagination(columns: columns)
    }

    /// Where a page may end inside a block, from the lines of its texts (each text's lines
    /// as vertical extents in the block's space): midway between two lines of one text,
    /// with two of its lines above and one below — so a page never ends on a section title
    /// or on a verse's first line alone — and never through a line of another text.
    ///
    /// `verse`: which of the texts is the verse. The others are section titles, and a title stays
    /// whole beside its verse's lines: a long one was torn across the spine («Viviendo en el»,
    /// «Espíritu»). Only where that would not fit on a page (`pageHeight`) may it be cut too.
    static func breaks(
        inTexts texts: [[ClosedRange<CGFloat>]],
        verse: Int? = nil,
        pageHeight: CGFloat = .infinity
    ) -> [CGFloat] {
        let all = texts.flatMap { $0 }
        func cuts(in text: [ClosedRange<CGFloat>]) -> [CGFloat] {
            guard text.count >= 3 else { return [] }
            let lines = text.sorted { $0.lowerBound < $1.lowerBound }
            return (1..<(lines.count - 1)).compactMap { k in
                let above = lines[k].upperBound
                let below = max(above, lines[k + 1].lowerBound)
                let cut = (above + below) / 2
                let throughALine = all.contains { $0.lowerBound < cut - 0.25 && $0.upperBound > cut + 0.25 }
                return throughALine ? nil : cut
            }
        }
        if let verse, texts.indices.contains(verse) {
            let own = cuts(in: texts[verse])
            let end = all.map(\.upperBound).max() ?? 0
            if zip([0] + own, own + [end]).allSatisfy({ $1 - $0 <= pageHeight }) { return own }
        }
        return texts.flatMap(cuts).sorted()
    }

    // MARK: Which spread to show

    /// The spread to show after the chapter was laid out (again).
    ///
    /// `.keep` holds the reading position — the spread with the first verse that was on
    /// screen — unless the selected verse was on screen and has just been pushed off it
    /// (it grew for study): the reader is working on that verse, so it stays in view. While
    /// it still shows on the spread that was on screen (`current`), if only by the lines it
    /// carries over from the spread before, that spread stays: going back to where the
    /// verse begins would take the lines just tapped off the screen.
    static func spreadToShow(
        in pages: BookPagination,
        landing: Landing,
        anchor: Int?,
        selected: Int?,
        selectedWasVisible: Bool,
        current: Int? = nil
    ) -> Int {
        switch landing {
        case .end:
            return pages.spreadCount - 1
        case .verse(let verse):
            return pages.spread(containingVerse: verse) ?? 0
        case .keep:
            let anchored = anchor.flatMap { pages.spread(containingVerse: $0) }
            if selectedWasVisible, let selected {
                if let current, pages.verses(inSpread: current).contains(selected) {
                    return current
                }
                if let selectedSpread = pages.spread(containingVerse: selected), selectedSpread != anchored {
                    return selectedSpread
                }
            }
            return anchored ?? 0
        }
    }

    // MARK: Running heads and footers

    /// Pages of the chapter after this spread.
    static func pagesRemaining(afterSpread spread: Int, columnCount: Int) -> Int {
        max(0, columnCount - (spread * 2 + 2))
    }

    /// How far through the Bible book the reader is at the end of this spread, as Kindle
    /// shows how far through a book: whole chapters behind, plus this chapter's share.
    static func bookProgress(chapter: Int, chapters: Int, spread: Int, spreadCount: Int) -> Int {
        guard chapters > 0, spreadCount > 0 else { return 0 }
        let done = CGFloat(min(max(chapter, 1), chapters) - 1)
        let inChapter = CGFloat(min(max(spread, 0), spreadCount - 1) + 1) / CGFloat(spreadCount)
        let fraction = (done + inChapter) / CGFloat(chapters)
        return min(100, max(0, Int((fraction * 100).rounded(.down))))
    }

    /// «Romanos 13:1–4», «Romanos 13:7», or «Romanos 13» for a page without a verse.
    static func runningHead(bookName: String, chapter: Int, verses: ClosedRange<Int>?) -> String {
        guard let verses else { return "\(bookName) \(chapter)" }
        if verses.lowerBound == verses.upperBound {
            return "\(bookName) \(chapter):\(verses.lowerBound)"
        }
        return "\(bookName) \(chapter):\(verses.lowerBound)–\(verses.upperBound)"
    }

    /// Kindle's «minutes left in chapter», in pages (exact; Espada does not time its reader).
    /// `short`: for a column too narrow for all of it (the largest text sizes).
    static func remainingLabel(pages: Int) -> (text: String, short: String, spoken: String) {
        switch pages {
        case ..<1: return ("Fin del capítulo", "Fin", "Fin del capítulo")
        case 1: return ("Queda 1 pág. en el capítulo", "Queda 1 pág.", "Queda una página en el capítulo")
        default: return ("Quedan \(pages) págs. en el capítulo", "Quedan \(pages) págs.", "Quedan \(pages) páginas en el capítulo")
        }
    }

    /// Book and chapter from `StudySession.lastPresentedChapterKey` (`path|book|chapter`):
    /// the chapter whose verses are on screen, which during a turn can lag the requested one.
    static func location(fromPresentedKey key: String?) -> (book: Int, chapter: Int)? {
        guard let parts = key?.split(separator: "|", omittingEmptySubsequences: false),
              parts.count >= 3,
              let book = Int(parts[parts.count - 2]),
              let chapter = Int(parts[parts.count - 1]) else { return nil }
        return (book, chapter)
    }
}

// MARK: - Where the pages go

/// Frames of a two-page spread in its own (full-window) space.
///
/// The spine sits on the fold: the display's division region when it reports one (the
/// iPhone Duo's hinge), else the middle. Both pages keep the same text width and mirror
/// each other about the spine, and the outer margins clear the side bars (the tab rail),
/// so nothing that comes and goes over the page can cover its text.
struct BookSpreadGeometry: Equatable {
    var size: CGSize
    var leftColumn: CGRect
    var rightColumn: CGRect
    var headTop: CGFloat
    var footerBottom: CGFloat
    var spineX: CGFloat
    var outerMargin: CGFloat
    /// What was left between the text and a page's outer edge (`BookLook.outerClearance`).
    var outerClearance: CGFloat = insetClearance
    /// How close a drawn page comes to the window's top and bottom.
    var pageMargin: CGFloat = 12

    var columnSize: CGSize { leftColumn.size }

    static let headHeight: CGFloat = 18
    static let footerHeight: CGFloat = 18
    /// Outer margin when nothing sits at the side.
    static let minOuterMargin: CGFloat = 32
    /// Extra room past a side bar.
    static let insetClearance: CGFloat = 12
    /// Text distance from the spine when the display reports no fold.
    static let centreGutter: CGFloat = 28
    /// Text distance past the fold region, which already includes its own margins.
    static let foldClearance: CGFloat = 10
    static let minEdge: CGFloat = 12
    static let minColumnWidth: CGFloat = 120
    static let minColumnHeight: CGFloat = 120

    static func make(
        size: CGSize,
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        topInset: CGFloat,
        bottomInset: CGFloat,
        fold: CGRect?,
        fontSize: CGFloat,
        outerClearance: CGFloat = insetClearance
    ) -> BookSpreadGeometry {
        let width = max(size.width, 1)
        let height = max(size.height, 1)

        // A reported fold can be a bare line; the gutter is never narrower than the
        // centre gutter, and widens to clear a fold region that asks for more.
        let spineX = fold?.midX ?? width / 2
        let innerLeft = min(spineX - centreGutter, (fold?.minX ?? spineX) - foldClearance)
        let innerRight = max(spineX + centreGutter, (fold?.maxX ?? spineX) + foldClearance)

        let outer = max(minOuterMargin, leadingInset + outerClearance, trailingInset + outerClearance)
        let leftRoom = innerLeft - outer
        let rightRoom = (width - outer) - innerRight
        let columnWidth = max(minColumnWidth, floor(min(leftRoom, rightRoom)))

        let headTop = max(topInset, minEdge) + 4
        let textTop = headTop + headHeight + max(12, fontSize * 0.55)
        let footerBottom = height - max(bottomInset, minEdge) - 2
        let textBottom = footerBottom - footerHeight - max(10, fontSize * 0.45)
        let columnHeight = max(minColumnHeight, floor(textBottom - textTop))

        return BookSpreadGeometry(
            size: CGSize(width: width, height: height),
            leftColumn: CGRect(x: innerLeft - columnWidth, y: textTop, width: columnWidth, height: columnHeight),
            rightColumn: CGRect(x: innerRight, y: textTop, width: columnWidth, height: columnHeight),
            headTop: headTop,
            footerBottom: footerBottom,
            spineX: spineX,
            outerMargin: outer,
            outerClearance: outerClearance
        )
    }

    /// Half of the room between two panes of glass.
    static let paneGap: CGFloat = 5

    /// The page's surface round its text, for the looks that draw one.
    func leftPage(for look: BookLook) -> CGRect {
        let outer = leftColumn.minX - outerClearance
        let inner = spineX - (look == .cristal ? Self.paneGap : 0)
        return CGRect(x: outer, y: pageMargin, width: max(0, inner - outer), height: max(0, size.height - 2 * pageMargin))
    }

    func rightPage(for look: BookLook) -> CGRect {
        let inner = spineX + (look == .cristal ? Self.paneGap : 0)
        let outer = rightColumn.maxX + outerClearance
        return CGRect(x: inner, y: pageMargin, width: max(0, outer - inner), height: max(0, size.height - 2 * pageMargin))
    }

    /// The fold among a display's division regions: a tall, narrow band near the middle.
    /// None of that — no region, the horizontal fold of a display held upright, a band off
    /// to one side — and the spread splits at the middle instead.
    static func spineRegion(_ frames: [CGRect], in size: CGSize) -> CGRect? {
        frames.first { frame in
            frame.height > 0
                && frame.height >= frame.width
                && frame.height >= size.height * 0.5
                && frame.width <= size.width * 0.25
                && frame.midX >= size.width * 0.3
                && frame.midX <= size.width * 0.7
        }
    }
}
