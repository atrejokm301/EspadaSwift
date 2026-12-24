import SwiftUI

/// The pieces of an entry too long to draw in one go, a row each: only those on the screen are
/// drawn, and the next are read once the reader is halfway through those there are.
///
/// For a `List` or a `LazyVStack`, under the row with the entry's heading (`.espadaStudyCard(.top)`),
/// whose card they go on with.
struct LongEntryRows: View {
    let entry: LongEntry
    var inCard = true
    let onLink: (StudyLink) -> Void

    var body: some View {
        ForEach(entry.pieces) { piece in
            LongEntryPiece(
                piece: piece,
                card: inCard ? (entry.isWhole && piece.id == entry.pieces.count - 1 ? .bottom : .middle) : nil,
                onLink: onLink
            )
            // (They are numbered as they come.)
            .onAppear { if piece.id * 2 >= entry.pieces.count { entry.readOn() } }
        }
        if !entry.isWhole {
            ProgressView()
                .accessibilityLabel("Leyendo el resto")
                .frame(maxWidth: .infinity, minHeight: 44)
                .espadaStudyCardRow(inCard ? .bottom : nil)
                // Another one each time: what follows is read whenever it is on the screen.
                .id(Rest(entry: entry, after: entry.pieces.count))
                .onAppear { entry.readOn() }
        }
    }
}

/// (A list can hold several long entries.)
private struct Rest: Hashable {
    let entry: LongEntry
    let after: Int
}

private struct LongEntryPiece: View {
    @Environment(ThemeManager.self) private var themes
    let piece: LongEntry.Piece
    let card: StudyCardPart?
    let onLink: (StudyLink) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !piece.title.isEmpty { StudySectionTitle(piece.title) }
            if !piece.plain.isEmpty { LinkableStudyText(plain: piece.plain, onLink: onLink) }
        }
        .padding(.top, gap)
        .espadaStudyCardRow(card)
    }

    /// From what stands above: a section begins, a paragraph does, or the line just goes on.
    private var gap: CGFloat {
        if piece.id == 0 { return 0 }
        if !piece.title.isEmpty { return 16 }
        return piece.continues ? 0 : (themes.bodyFontSize / 2).rounded()
    }
}

/// An entry's text in a scroll view's stack, however long it is.
struct LinkableEntryText: View {
    let plain: String
    let long: LongEntry?
    let onLink: (StudyLink) -> Void

    var body: some View {
        if let long {
            LazyVStack(alignment: .leading, spacing: 0) {
                LongEntryRows(entry: long, inCard: false, onLink: onLink)
            }
        } else {
            LinkableStudyText(plain: plain, onLink: onLink)
        }
    }
}
