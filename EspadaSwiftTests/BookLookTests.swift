import SwiftUI
import XCTest
@testable import Espada

/// The looks of the open book («Sencillo», «Papel», «Cristal», «Imprenta»): what each one draws
/// under the text, and that the text itself keeps its place. Pure logic; the pictures come from
/// the app.
final class BookLookTests: XCTestCase {
    /// The Duo's inner display held sideways, a rail at each side, as in the app.
    private func geometry(_ look: BookLook) -> BookSpreadGeometry {
        BookSpreadGeometry.make(
            size: CGSize(width: 951, height: 669), leadingInset: 84, trailingInset: 84,
            topInset: 24, bottomInset: 0, fold: nil, fontSize: 24, outerClearance: look.outerClearance
        )
    }

    func test_choice_isSavedUnderStableNames() {
        // Renaming one would quietly put a reader back on another look.
        XCTAssertEqual(BookLook.storageKey, "espada.bookLook")
        XCTAssertEqual(BookLook.allCases.map(\.rawValue), ["actual", "papel", "cristal", "imprenta"])
        // Not «Actual», which reads as «the one in use» once another is chosen.
        XCTAssertEqual(BookLook.allCases.map(\.label), ["Sencillo", "Papel", "Cristal", "Imprenta"])
    }

    func test_untilOneIsChosen_theBookOpensInCristal_andTheListStaysPlain() {
        XCTAssertEqual(BookLook.standard, .cristal)
        XCTAssertEqual(EnvironmentValues().bookLook, .actual, "the scrolling list is no book")
    }

    func test_actual_isTheBookAsItWas() {
        let before = BookSpreadGeometry.make(
            size: CGSize(width: 951, height: 669), leadingInset: 84, trailingInset: 84,
            topInset: 24, bottomInset: 0, fold: nil, fontSize: 24
        )
        XCTAssertEqual(geometry(.actual), before)
        XCTAssertFalse(BookLook.actual.hasPageEdges)
        XCTAssertFalse(BookLook.actual.coloursNumbers)
    }

    func test_everyLook_keepsTheTextsHeight_andNearlyItsWidth() {
        let plain = geometry(.actual)
        for look in BookLook.allCases {
            let dressed = geometry(look)
            XCTAssertEqual(dressed.columnSize.height, plain.columnSize.height, "\(look): as many lines to a page")
            XCTAssertLessThanOrEqual(plain.columnSize.width - dressed.columnSize.width, 12, "\(look): a page's edge costs little of the line")
            XCTAssertEqual(dressed.spineX, plain.spineX)
        }
    }

    func test_pages_holdTheirText_andStayBetweenTheRails() {
        for look in BookLook.allCases where look.hasPageEdges {
            let g = geometry(look)
            let left = g.leftPage(for: look), right = g.rightPage(for: look)
            XCTAssertTrue(left.contains(g.leftColumn), "\(look): \(left) holds \(g.leftColumn)")
            XCTAssertTrue(right.contains(g.rightColumn), "\(look): \(right) holds \(g.rightColumn)")
            // Past the rails' own width nothing of the page is under a button.
            XCTAssertGreaterThanOrEqual(left.minX, 84, "\(look): clear of the tool rail")
            XCTAssertLessThanOrEqual(right.maxX, 951 - 84, "\(look): clear of the tab rail")
            XCTAssertGreaterThanOrEqual(left.minY, 0)
            XCTAssertLessThanOrEqual(left.maxY, 669)
            XCTAssertEqual(left.width, right.width, accuracy: 0.5, "\(look): two equal pages")
        }
    }

    func test_anotherLooksPages_neverReachUnderTheRails() {
        // Chosen from the rail while the chapter could not be laid out again, the page came
        // 10 pt under the tools.
        for laidOut in BookLook.allCases {
            for drawn in BookLook.allCases where drawn.hasPageEdges {
                let g = geometry(laidOut)
                XCTAssertGreaterThanOrEqual(g.leftPage(for: drawn).minX, 84, "\(drawn) on \(laidOut)'s pages")
                XCTAssertLessThanOrEqual(g.rightPage(for: drawn).maxX, 951 - 84, "\(drawn) on \(laidOut)'s pages")
            }
        }
    }

    func test_heads_haveAirAboveThem_onADrawnPage() {
        for look in BookLook.allCases {
            let g = geometry(look)
            let head = (g.headTop + look.headDrop)...(g.headTop + look.headDrop + BookSpreadGeometry.headHeight)
            XCTAssertLessThan(head.upperBound, g.leftColumn.minY, "\(look): clear of the first line")
            if look.hasPageEdges {
                XCTAssertGreaterThanOrEqual(head.lowerBound - g.leftPage(for: look).minY, 10, "\(look): not at the paper's edge")
            } else {
                XCTAssertEqual(look.headDrop, 0, "\(look): where it always was")
            }
        }
    }

    func test_turningAPage_neverSlidesTheWordsOffIt() {
        // They crossed the paper's edge and came up to the tab rail.
        for look in BookLook.allCases where look.hasPageEdges {
            let g = geometry(look)
            let left = g.leftPage(for: look), right = g.rightPage(for: look)
            let room = min(g.leftColumn.minX - left.minX, left.maxX - g.leftColumn.maxX, right.maxX - g.rightColumn.maxX)
            let travel = look.turnTravel ?? .infinity
            XCTAssertLessThan(travel, room, "\(look)")
            // However far the finger or the turn asks to go.
            for asked in [CGFloat(-400), -56, 40, 56, 400] {
                XCTAssertLessThanOrEqual(abs(ChapterSwipeDecision.resistedOffset(asked, limit: travel)), travel)
            }
        }
        XCTAssertNil(BookLook.actual.turnTravel, "the plain book turns as it always did")
    }

    func test_paperPages_meetAtTheSpine_glassPanesStandApart() {
        let paper = geometry(.papel)
        XCTAssertEqual(paper.leftPage(for: .papel).maxX, paper.rightPage(for: .papel).minX, accuracy: 0.01)
        let glass = geometry(.cristal)
        XCTAssertGreaterThan(glass.rightPage(for: .cristal).minX - glass.leftPage(for: .cristal).maxX, 4)
    }

    func test_leaves_moveFromTheRightSideToTheLeft_asTheBookGoesOn() {
        XCTAssertEqual(BookPages.leaves(read: 0).left, 1)
        XCTAssertEqual(BookPages.leaves(read: 0).right, 4)
        XCTAssertEqual(BookPages.leaves(read: 1).left, 4)
        XCTAssertEqual(BookPages.leaves(read: 1).right, 1)
        var last = 0
        for step in 0...20 {
            let leaves = BookPages.leaves(read: Double(step) / 20)
            XCTAssertEqual(leaves.left + leaves.right, 5, "the book neither grows nor shrinks")
            XCTAssertGreaterThanOrEqual(leaves.left, last)
            last = leaves.left
        }
    }

    func test_leaves_badProgress_staysInRange() {
        for progress in [-3.0, 1.7, 90] {
            let leaves = BookPages.leaves(read: progress)
            XCTAssertTrue((1...4).contains(leaves.left) && (1...4).contains(leaves.right), "\(progress): \(leaves)")
        }
    }
}
