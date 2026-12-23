import SwiftUI

/// Book → chapter picker (YouVersion-style).
/// Opens scrolled to the **currently open book** so nearby books are one flick away
/// (e.g. Filipenses → Colosenses), never forced to start at Génesis.
///
/// - **iPhone, and the iPhone Duo's popovers** (which stay in one half of the screen):
///   compact abbreviation grid → chapter grid.
/// - **iPad:** side-by-side books + chapters.
struct PassagePickerView: View {
    let selectedBook: Int
    let selectedChapter: Int
    let onSelect: (_ book: Int, _ chapter: Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(ThemeManager.self) private var themes

    @State private var stage: Stage = .books
    @State private var pendingBook: Int?
    @State private var search = ""
    @State private var testament: Testament = .ot
    /// Bumps after layout so ScrollViewReader can land on the current book.
    @State private var scrollToken = 0

    private enum Stage { case books, chapters }
    private enum Testament: String, CaseIterable { case ot, nt }

    /// Side by side needs about 560 pt. On the iPhone Duo the picker's popover gets about
    /// 360–435, where the books column alone would take most of it.
    private var useSplitLayout: Bool {
        EspadaAdaptive.prefersWidePresentedLayout(horizontalSizeClass: horizontalSizeClass)
    }

    private var ot: [BibleBook] { BibleBooks.all.filter { $0.number <= 39 } }
    private var nt: [BibleBook] { BibleBooks.all.filter { $0.number >= 40 } }

    private var booksForSegment: [BibleBook] {
        filterBooks(testament == .ot ? ot : nt)
    }

    /// Book to keep focused in the list (current reading position).
    private var focusBook: Int {
        pendingBook ?? selectedBook
    }

    private var phoneBookColumns: [GridItem] {
        [GridItem(.adaptive(minimum: bookCircle), spacing: 8)]
    }

    private var chapterColumns: [GridItem] {
        [GridItem(.adaptive(minimum: chapterCircle), spacing: useSplitLayout ? 10 : 8)]
    }

    /// An abbreviation or a chapter's number fits a circle, so that is what they are: as wide
    /// as their grid column they were ovals. They grow with the reader's text size, while four
    /// still stand side by side in the narrowest panel, and never shrink below a finger.
    /// (Six side by side in the panel on the Duo's inner display: a whole Testament shows.)
    private var bookCircle: CGFloat { Self.circle(48, scale: typeScale) }
    private var chapterCircle: CGFloat { Self.circle(useSplitLayout ? 54 : 46, scale: typeScale) }
    static func circle(_ base: CGFloat, scale: CGFloat) -> CGFloat { min(max(44, base * scale), widestCircle) }
    static let widestCircle: CGFloat = 74
    /// The largest text size its labels take: two lines of it fill the widest circle.
    static let largestType = DynamicTypeSize.accessibility2
    @FocusState private var isSearching: Bool
    @ScaledMetric(relativeTo: .subheadline) private var typeScale: CGFloat = 1

    var body: some View {
        NavigationStack {
            Group {
                if useSplitLayout {
                    splitLayout
                } else {
                    phoneLayout
                }
            }
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .espadaGlassPanel(height: EspadaAdaptive.passageSheetHeight)
        }
        .espadaSheetChrome(wide: useSplitLayout)
        .onAppear {
            // Match YouVersion: open on the testament + book you're already reading
            testament = selectedBook >= 40 ? .nt : .ot
            pendingBook = selectedBook
            themes.applySystemChrome()
            // Allow list to lay out, then scroll to current book
            scheduleScrollToFocus()
        }
    }

    private var navTitle: String {
        if useSplitLayout { return "Ir a pasaje" }
        return stage == .chapters ? "Capítulo" : "Libro"
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if useSplitLayout {
                Button("Cerrar") { dismiss() }
                    .fontWeight(.medium)
                    .foregroundStyle(themes.theme.accentInkOnGlass)
            } else {
                Button(stage == .chapters ? "Libros" : "Cerrar") {
                    if stage == .chapters {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                            stage = .books
                            search = ""
                        }
                        scheduleScrollToFocus()
                    } else {
                        dismiss()
                    }
                }
                .fontWeight(.medium)
                .foregroundStyle(themes.theme.accentInkOnGlass)
            }
        }
    }

    // MARK: - Scroll to current book (YouVersion behavior)

    private func scheduleScrollToFocus() {
        // Multiple passes: first layout is often not ready for ScrollViewReader
        for delay in [0.05, 0.15, 0.35] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                scrollToken += 1
            }
        }
    }

    private func scrollToFocus(_ proxy: ScrollViewProxy, animated: Bool) {
        let shown = booksForSegment.contains { $0.number == focusBook }
        // The other Testament starts at its first book; if search hides the book, don't jump
        guard let target = shown ? focusBook : (search.isEmpty ? booksForSegment.first?.number : nil) else { return }
        if animated {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                proxy.scrollTo(target, anchor: .center)
            }
        } else {
            proxy.scrollTo(target, anchor: .center)
        }
    }

    // MARK: - Split layout (iPad)

    private var splitLayout: some View {
        HStack(spacing: 0) {
            booksColumnPad
                .frame(minWidth: 260, idealWidth: 300, maxWidth: 340)

            Rectangle()
                .fill(themes.theme.hairline)
                .frame(width: 1)
                .ignoresSafeArea(edges: .bottom)

            chaptersColumn
                .frame(maxWidth: .infinity)
        }
    }

    private var booksColumnPad: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                testamentPicker
                searchField
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)

            ScrollViewReader { proxy in
                ScrollView {
                    GlassEffectContainer(spacing: 0) {
                        LazyVStack(spacing: 6) {
                            ForEach(booksForSegment) { book in
                                bookRowPad(book)
                                    .id(book.number)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 24)
                }
                .overlay { if booksForSegment.isEmpty { noBook } }
                .onAppear { scrollToFocus(proxy, animated: false) }
                .onChange(of: scrollToken) { _, _ in
                    scrollToFocus(proxy, animated: true)
                }
                .onChange(of: testament) { _, _ in
                    // Keep focus if still in this testament; otherwise first book of segment
                    if !booksForSegment.contains(where: { $0.number == focusBook }) {
                        pendingBook = booksForSegment.first?.number
                    }
                    scheduleScrollToFocus()
                }
                .onChange(of: search) { _, _ in searchChanged() }
            }
        }
    }

    private var chaptersColumn: some View {
        let bookNum = focusBook
        let count = BibleBooks.book(number: bookNum)?.chapters ?? 1
        let chapters = Array(1...count)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(BibleBooks.name(for: bookNum))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(themes.theme.primaryText)
                        .lineLimit(2)
                    Text("\(count) capítulos")
                        .font(.subheadline)
                        .foregroundStyle(themes.theme.secondaryText)
                }
                Spacer(minLength: 8)
                Text(BibleBooks.book(number: bookNum)?.abbreviation ?? "")
                    .font(.caption.weight(.bold))
                    .fitsFixedCircle()
                    .foregroundStyle(themes.theme.onAccent)
                    .frame(width: 44, height: 44)
                    .background(themes.theme.accentFill, in: Circle())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            Rectangle().fill(themes.theme.hairline).frame(height: 1)

            ScrollView {
                GlassEffectContainer(spacing: 0) {
                    LazyVGrid(columns: chapterColumns, spacing: 10) {
                        ForEach(chapters, id: \.self) { ch in
                            chapterCell(book: bookNum, chapter: ch)
                        }
                    }
                }
                .padding(20)
            }
        }
    }

    // MARK: - iPhone

    private var phoneLayout: some View {
        Group {
            switch stage {
            case .books: booksStagePhone
            case .chapters: chaptersStagePhone
            }
        }
    }

    private var booksStagePhone: some View {
        VStack(spacing: 0) {
            // One row, so the books have the rest.
            HStack(spacing: 8) {
                testamentPicker
                searchField
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 10)

            ScrollViewReader { proxy in
                ScrollView {
                    GlassEffectContainer(spacing: 0) {
                        LazyVGrid(columns: phoneBookColumns, spacing: 8) {
                            ForEach(booksForSegment) { book in
                                bookTilePhone(book)
                                    .id(book.number)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
                .overlay { if booksForSegment.isEmpty { noBook } }
                .onAppear { scrollToFocus(proxy, animated: false) }
                .onChange(of: scrollToken) { _, _ in
                    scrollToFocus(proxy, animated: true)
                }
                .onChange(of: testament) { _, _ in
                    // Only the book being read is marked: the other Testament has none.
                    if !booksForSegment.contains(where: { $0.number == focusBook }) { pendingBook = nil }
                    scheduleScrollToFocus()
                }
                .onChange(of: search) { _, _ in searchChanged() }
            }
        }
    }

    private var chaptersStagePhone: some View {
        let bookNum = focusBook
        let count = BibleBooks.book(number: bookNum)?.chapters ?? 1
        let chapters = Array(1...count)
        let fullName = BibleBooks.name(for: bookNum)
        let abbr = BibleBooks.book(number: bookNum)?.abbreviation ?? ""

        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(abbr)
                    .font(.caption.weight(.bold))
                    .fitsFixedCircle()
                    .foregroundStyle(themes.theme.onAccent)
                    .frame(width: 36, height: 36)
                    .background(themes.theme.accentFill, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(fullName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(themes.theme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text("\(count) cap.")
                        .font(.caption)
                        .foregroundStyle(themes.theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Rectangle().fill(themes.theme.hairline).frame(height: 1)
                .ignoresSafeArea(edges: .horizontal)

            ScrollView {
                GlassEffectContainer(spacing: 0) {
                    LazyVGrid(columns: chapterColumns, spacing: 8) {
                        ForEach(chapters, id: \.self) { ch in
                            chapterCell(book: bookNum, chapter: ch)
                        }
                    }
                }
                .padding(12)
            }
        }
    }

    // MARK: - Pieces

    /// Two circles, as the books under them.
    private var testamentPicker: some View {
        HStack(spacing: 8) {
            ForEach(Testament.allCases, id: \.self) { part in
                let selected = part == testament
                Button {
                    testament = part
                } label: {
                    Text(part == .ot ? "A.T." : "N.T.")
                        .font(.subheadline.weight(.semibold))
                        .fitsFixedCircle()
                        .foregroundStyle(selected ? themes.theme.onAccent : themes.theme.primaryText)
                        .padding(.horizontal, 6)
                        .frame(width: 44, height: 44)
                        .espadaGlassChoice(Circle(), selected: selected)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(part == .ot ? "Antiguo Testamento" : "Nuevo Testamento")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    /// As the versions panel says it, in the theme's colours: the system's own, made for glass,
    /// do not show once there is paper under them.
    private var noBook: some View {
        ContentUnavailableView(
            "Sin coincidencias",
            systemImage: "books.vertical",
            description: Text("Pruebe otro término de búsqueda.")
        )
        .foregroundStyle(themes.theme.primaryText, themes.theme.secondaryText)
    }

    private var searchField: some View {
        PanelSearchField(text: $search, prompt: "Buscar libro…", glass: true, focus: $isSearching)
    }

    private func bookTilePhone(_ book: BibleBook) -> some View {
        let isCurrent = book.number == selectedBook
        let isFocused = book.number == focusBook

        return Button {
            // Nothing to choose there: a page with a lone «1».
            guard book.chapters > 1 else {
                onSelect(book.number, 1)
                dismiss()
                return
            }
            pendingBook = book.number
            search = ""
            // The keyboard stayed up over the chapters.
            isSearching = false
            withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                stage = .chapters
            }
        } label: {
            VStack(spacing: 0) {
                Text(shortAbbr(book))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isFocused ? themes.theme.onAccent : themes.theme.primaryText)
                if isCurrent {
                    Text("\(selectedChapter)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isFocused ? themes.theme.onAccent : themes.theme.accentInkOnGlass)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .dynamicTypeSize(...Self.largestType)
            .padding(.horizontal, 6)
            .frame(width: bookCircle, height: bookCircle)
            .espadaGlassChoice(Circle(), selected: isFocused)
            .overlay(Circle().strokeBorder(themes.theme.accent.opacity(isCurrent && !isFocused ? 0.5 : 0), lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(book.name)
        .accessibilityAddTraits(isFocused ? .isSelected : [])
    }

    private func bookRowPad(_ book: BibleBook) -> some View {
        let isCurrent = book.number == selectedBook
        let isFocused = book.number == focusBook

        return Button {
            isSearching = false
            withAnimation(.easeInOut(duration: 0.18)) {
                pendingBook = book.number
            }
        } label: {
            HStack(spacing: 12) {
                Text(book.abbreviation)
                    .font(.caption.weight(.bold))
                    .fitsFixedCircle()
                    .foregroundStyle(isFocused ? themes.theme.onAccent : themes.theme.accentInkOnGlass)
                    .frame(width: 40, height: 40)
                    .background(
                        Circle()
                            .fill(isFocused ? themes.theme.accentFill : themes.theme.accent.opacity(0.14))
                    )

                Text(book.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(themes.theme.primaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if isCurrent {
                    Text("Cap. \(selectedChapter)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(themes.theme.accentInkOnGlass)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(themes.theme.accent.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .espadaGlassChoice(Capsule(style: .continuous))
            .overlay(Capsule(style: .continuous).strokeBorder(themes.theme.accent.opacity(isFocused ? 0.55 : 0), lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(book.name)
        .accessibilityAddTraits(isFocused ? .isSelected : [])
    }

    private func chapterCell(book: Int, chapter: Int) -> some View {
        let selected = chapter == selectedChapter && book == selectedBook
        return Button {
            onSelect(book, chapter)
            dismiss()
        } label: {
            NumberCircle(number: chapter, selected: selected, diameter: chapterCircle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Capítulo \(chapter)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func shortAbbr(_ book: BibleBook) -> String {
        let a = book.abbreviation
        if a.count <= 5 { return a }
        return String(a.prefix(5))
    }

    private func filterBooks(_ books: [BibleBook]) -> [BibleBook] {
        let q = Self.searchKey(search)
        guard !q.isEmpty else { return books }
        return books.filter { Self.searchKeys(of: $0).contains { $0.hasPrefix(q) } }
    }

    /// As a book is typed: «exodo» finds Éxodo; «1juan», «juan» and «jn» 1 Juan. From the
    /// beginning of a word: «sal» is Salmos, not Tesalonicenses.
    private static func searchKeys(of book: BibleBook) -> [String] {
        let words = book.name.split(separator: " ")
        let short = searchKey(book.abbreviation)
        return words.indices.map { searchKey(words[$0...].joined()) } + [short, String(short.drop(while: \.isNumber))]
    }

    private static func searchKey(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
            .filter { !$0.isWhitespace }
    }

    /// A book that is only in the other Testament takes the panel there: «sal» typed while
    /// reading Lucas left it empty.
    private func searchChanged() {
        if booksForSegment.isEmpty, !filterBooks(testament == .ot ? nt : ot).isEmpty {
            testament = testament == .ot ? .nt : .ot
        }
        scheduleScrollToFocus()
    }
}
