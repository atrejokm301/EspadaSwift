import SwiftUI

/// Appearance picker (font size + themes).
/// - **iPhone:** 2-column theme grid, medium/large sheet.
/// - **iPad and the iPhone Duo's inner display:** wider 3-column grid, side-by-side preview,
///   large form / popover. On the Duo's inner display it also offers the reading view:
///   the Bible as a two-page book, or scrolling.
struct ThemePickerView: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.espadaWideWindow) private var wideWindow
    /// Shared with the 📖 button in the Bible's toolbar.
    @AppStorage(BookLayoutPolicy.enabledKey) private var bookLayoutEnabled = true
    @AppStorage(BookLook.storageKey) private var bookLook = BookLook.standard

    /// True where choosing Libro or Desplazamiento takes away the button this panel opened
    /// from: the book's tool rail, and the Bible's bar while the book can show. The panel
    /// then closes, and the choice applies once it is gone.
    var closesForReadingView = false
    /// The choice waiting for the panel to close (see `chooseReadingView`).
    @State private var pendingReadingView: Bool?

    private var shownBookLayout: Bool {
        pendingReadingView ?? bookLayoutEnabled
    }

    /// The iPad layout puts cards side by side. On the iPhone Duo the panel's popover stays
    /// in one half of the screen (about 360–435 pt), so it takes the phone layout there.
    private var useWideLayout: Bool {
        EspadaAdaptive.prefersWidePresentedLayout(horizontalSizeClass: horizontalSizeClass)
    }

    /// The book-or-scroll choice, on the iPhone Duo's inner display only.
    private var offersReadingView: Bool {
        BookLayoutPolicy.offersChoice(wideWindow: wideWindow, isPad: EspadaAdaptive.isPadDevice)
    }

    private var themeColumns: [GridItem] {
        if useWideLayout {
            return [GridItem(.adaptive(minimum: 140, maximum: 180), spacing: 14)]
        }
        return [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
        ]
    }

    var body: some View {
        @Bindable var themes = themes
        NavigationStack {
            ScrollView {
                Group {
                    if useWideLayout {
                        wideContent(themes: themes)
                    } else {
                        phoneContent(themes: themes)
                    }
                }
                .padding(useWideLayout ? 24 : 16)
            }
            .espadaThemedScreen()
            .navigationTitle("Apariencia")
            .navigationBarTitleDisplayMode(.inline)
            .espadaPanelBarStays()
            .toolbar {
                // Everything here applies at once, so one button closes it, as in the other panels.
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                        .fontWeight(.medium)
                        .foregroundStyle(themes.theme.accentInk)
                }
            }
        }
        .espadaSolidSheet()
        // iPhone: mid-height sheet (higher on screen); iPad and the Duo's inner display: large form / popover
        .espadaThemeSheetChrome(wide: useWideLayout)
        .onDisappear {
            if let pending = pendingReadingView {
                pendingReadingView = nil
                bookLayoutEnabled = pending
            }
        }
    }

    // MARK: - Wide layout (iPad and the iPhone Duo's inner display)

    @ViewBuilder
    private func wideContent(themes: ThemeManager) -> some View {
        @Bindable var themes = themes
        VStack(alignment: .leading, spacing: 28) {
            HStack(alignment: .top, spacing: 20) {
                fontSizeCard(themes: themes)
                    .frame(maxWidth: .infinity)
                previewCard(themes: themes)
                    .frame(maxWidth: .infinity)
            }

            fontFamilyCard(themes: themes)

            if offersReadingView {
                readingViewCard(themes: themes)
            }

            VStack(alignment: .leading, spacing: 14) {
                Text("Tema")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(themes.theme.primaryText)

                LazyVGrid(columns: themeColumns, spacing: 14) {
                    ForEach(AppTheme.allCases) { theme in
                        themeTile(theme, themes: themes, tall: true)
                    }
                }
            }
        }
    }

    // MARK: - iPhone

    @ViewBuilder
    private func phoneContent(themes: ThemeManager) -> some View {
        @Bindable var themes = themes
        VStack(alignment: .leading, spacing: 24) {
            fontSizeCard(themes: themes)

            // Before the fonts: below them, nothing on the open panel said it was there.
            if offersReadingView {
                readingViewCard(themes: themes)
            }

            fontFamilyCard(themes: themes)

            Text("Tema")
                .font(.headline)
                .foregroundStyle(themes.theme.primaryText)

            LazyVGrid(columns: themeColumns, spacing: 12) {
                ForEach(AppTheme.allCases) { theme in
                    themeTile(theme, themes: themes, tall: false)
                }
            }
        }
    }

    // MARK: - Pieces

    @ViewBuilder
    private func fontSizeCard(themes: ThemeManager) -> some View {
        @Bindable var themes = themes
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Tamaño del texto", systemImage: "textformat.size")
                    .font(useWideLayout ? .title3.weight(.semibold) : .headline)
                    .wholeWords()
                    .foregroundStyle(themes.theme.primaryText)
                Spacer()
                Text("\(Int(themes.bodyFontSize))")
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .foregroundStyle(themes.theme.accentInk)
            }

            HStack(spacing: 12) {
                Text("A")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(themes.theme.secondaryText)
                    .frame(width: 18, alignment: .center)
                Slider(
                    value: $themes.bodyFontSize,
                    in: ThemeManager.minBodyFontSize...ThemeManager.maxBodyFontSize,
                    step: 1
                )
                .tint(themes.theme.accent)
                // Avoid implicit animations on every slider tick (re-laid out the whole sheet).
                .transaction { $0.animation = nil }
                .accessibilityLabel("Tamaño del texto")
                .accessibilityValue("\(Int(themes.bodyFontSize)) puntos")
                Text("A")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(themes.theme.secondaryText)
                    .frame(width: 28, alignment: .center)
            }

            // Quick sizes for large print without hunting the slider: circles, the numbers fit.
            let sizes = [14, 18, 24, 32, 50]
            // Two rows of them in iPad's half-width card.
            WrappingHStack(spacing: 8) {
                ForEach(sizes, id: \.self) { size in
                    let selected = Int(themes.bodyFontSize) == size
                    Button {
                        // Instant — animating font size re-measured every card + Bible behind the sheet.
                        themes.bodyFontSize = Double(size)
                    } label: {
                        Text("\(size)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(selected ? themes.theme.onAccent : themes.theme.primaryText)
                            .fitsFixedCircle()
                            .padding(.horizontal, 6)
                            .frame(width: 44, height: 44)
                            .background(selected ? themes.theme.accentFill : themes.theme.background.opacity(0.45), in: Circle())
                            .overlay(Circle().strokeBorder(selected ? Color.clear : themes.theme.hairline, lineWidth: 1))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tamaño \(size)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            if !useWideLayout {
                previewInner(themes: themes)
            }
        }
        .padding(useWideLayout ? 20 : 16)
        .background(cardBackground)
        .overlay(cardStroke)
    }

    @ViewBuilder
    private func fontFamilyCard(themes: ThemeManager) -> some View {
        @Bindable var themes = themes
        VStack(alignment: .leading, spacing: 12) {
            Label("Fuente de lectura", systemImage: "textformat")
                .font(useWideLayout ? .title3.weight(.semibold) : .headline)
                .wholeWords()
                .foregroundStyle(themes.theme.primaryText)

            Text("Español y UI. Hebreo y griego usan Libertinus Serif.")
                .font(.caption)
                .foregroundStyle(themes.theme.secondaryText)

            // Pills as wide as their names, one after another.
            WrappingHStack(alignment: .leading, spacing: 8) {
                ForEach(ReadingFontFamily.allCases) { family in
                    let selected = themes.readingFontFamily == family
                    Button {
                        themes.readingFontFamily = family
                    } label: {
                        Text(family.label)
                            .font(BibleFont.body(size: 14, family: family))
                            .foregroundStyle(selected ? themes.theme.onAccent : themes.theme.primaryText)
                            .lineLimit(1)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(selected ? themes.theme.accentFill : themes.theme.background.opacity(0.45))
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        selected ? Color.clear : themes.theme.hairline,
                                        lineWidth: 1
                                    )
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(family.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            // Sample original-language line so users see Libertinus is separate
            Text("αγάπη · אהבה  (Libertinus Serif)")
                .font(BiblicalScriptFont.body(size: max(13, themes.bodyFontSize - 2)))
                .foregroundStyle(themes.theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(useWideLayout ? 20 : 16)
        .background(cardBackground)
        .overlay(cardStroke)
    }

    /// Book or scroll, for the inner display held open sideways.
    private func readingViewCard(themes: ThemeManager) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Vista de lectura", systemImage: "book.pages")
                .font(useWideLayout ? .title3.weight(.semibold) : .headline)
                .wholeWords()
                .foregroundStyle(themes.theme.primaryText)

            Text("Con el teléfono abierto de lado: dos páginas como un libro, o el texto continuo como en el iPhone.")
                .font(.caption)
                .foregroundStyle(themes.theme.secondaryText)

            WrappingHStack(alignment: .leading, spacing: 8) {
                readingViewPill("Libro", systemImage: "book.pages", selected: shownBookLayout, themes: themes) {
                    chooseReadingView(book: true)
                }
                readingViewPill("Desplazamiento", systemImage: "scroll", selected: !shownBookLayout, themes: themes) {
                    chooseReadingView(book: false)
                }
            }

            if shownBookLayout {
                Text("Estilo del libro")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(themes.theme.primaryText)
                    .padding(.top, 4)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 14) {
                    ForEach(BookLook.allCases) { look in
                        lookTile(look, themes: themes)
                    }
                }
            }
        }
        .padding(useWideLayout ? 20 : 16)
        .background(cardBackground)
        .overlay(cardStroke)
    }

    /// A look as a picture of the book in it: the panel covers the left page, where the looks
    /// differ the most, and a name alone told nothing.
    private func lookTile(_ look: BookLook, themes: ThemeManager) -> some View {
        let selected = bookLook == look
        return Button {
            bookLook = look
        } label: {
            VStack(spacing: 7) {
                BookLookPicture(look: look)
                    .overlay {
                        RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
                            .strokeBorder(selected ? themes.theme.accent : themes.theme.hairline, lineWidth: selected ? 2.5 : 1)
                    }
                HStack(spacing: 5) {
                    Text(look.label)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if selected {
                        Image(systemName: "checkmark.circle.fill").font(.subheadline)
                    }
                }
                .foregroundStyle(selected ? themes.theme.accentInk : themes.theme.primaryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Estilo del libro: \(look.label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Where the choice takes away the button this panel opened from, the panel closes and
    /// the choice applies in `onDisappear`, once it is gone. Applied with the close in one
    /// update, it pulled the panel's anchor away while it was still closing. Anywhere else
    /// (the library, the inner display held upright) it applies at once and the panel stays.
    private func chooseReadingView(book: Bool) {
        guard shownBookLayout != book else { return }
        if closesForReadingView {
            pendingReadingView = book
            dismiss()
        } else {
            bookLayoutEnabled = book
        }
    }

    private func readingViewPill(
        _ title: String,
        systemImage: String,
        selected: Bool,
        themes: ThemeManager,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                Text(title)
            }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? themes.theme.onAccent : themes.theme.primaryText)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Capsule().fill(selected ? themes.theme.accentFill : themes.theme.background.opacity(0.45)))
                .overlay(Capsule().strokeBorder(selected ? Color.clear : themes.theme.hairline, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func previewCard(themes: ThemeManager) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Vista previa", systemImage: "text.book.closed")
                .font(.title3.weight(.semibold))
                .wholeWords()
                .foregroundStyle(themes.theme.primaryText)
            previewInner(themes: themes)
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .topLeading)
        .background(cardBackground)
        .overlay(cardStroke)
    }

    private func previewInner(themes: ThemeManager) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !useWideLayout {
                Text("Vista previa")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(themes.theme.secondaryText)
            }
            Text("Porque de tal manera amó Dios al mundo, que ha dado a su Hijo unigénito…")
                .font(themes.bodyFont)
                .foregroundStyle(themes.theme.primaryText)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
                        .fill(themes.theme.background.opacity(0.55))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
                        .strokeBorder(themes.theme.hairline, lineWidth: 1)
                )
        }
    }

    private func themeTile(_ theme: AppTheme, themes: ThemeManager, tall: Bool) -> some View {
        Button {
            // Instant theme swap. Animating this also animated UIKit nav/tab chrome
            // and the glass sheet background — felt laggy and “weird”.
            themes.theme = theme
        } label: {
            VStack(alignment: .leading, spacing: tall ? 12 : 10) {
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: theme.swatchColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(height: tall ? 72 : 56)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                themes.theme == theme ? theme.accent : themes.theme.hairline,
                                lineWidth: themes.theme == theme ? 2.5 : 1
                            )
                    )

                HStack {
                    Text(theme.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(themes.theme.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if themes.theme == theme {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(theme.accent)
                    }
                }
            }
            .padding(tall ? 14 : 12)
            .background(
                RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
                    .fill(themes.theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
                    .strokeBorder(
                        themes.theme == theme ? themes.theme.accent.opacity(0.45) : themes.theme.hairline,
                        lineWidth: themes.theme == theme ? 1.5 : 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.label)
        .accessibilityHint(theme.accessibilityHint)
        .accessibilityAddTraits(themes.theme == theme ? .isSelected : [])
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
            .fill(themes.theme.card)
    }

    private var cardStroke: some View {
        RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
            .strokeBorder(themes.theme.hairline, lineWidth: 1)
    }
}
