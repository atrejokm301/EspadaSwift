import SwiftUI
import UIKit

// MARK: - Glass styles

/// Surfaces that share one continuous Liquid Glass system
/// (nav bar · control strip · tab dock · chips · sheets).
enum EspadaGlassStyle: String, CaseIterable, Sendable {
    /// Nav / tab / Bible tools strip — continuous chrome
    case chrome
    /// Modal sheets & pickers
    case sheet
    /// Small chips sitting *on* chrome (book pill, icon buttons)
    case chip
}

// MARK: - Theme → Liquid Glass tokens

extension AppTheme {
    /// SwiftUI Liquid Glass recipe for custom views (`.glassEffect`).
    /// - Chrome/sheet: regular glass + soft theme tint (reads content underneath).
    /// - Chip: clear glass (non-interactive by default — interactive steals button hits / popovers).
    func liquidGlass(for style: EspadaGlassStyle, interactive: Bool = false) -> Glass {
        var glass: Glass
        switch style {
        case .chrome, .sheet:
            glass = .regular
        case .chip:
            // Clearer so chips can sit on a glass chrome strip without mud.
            glass = .clear
        }

        // Theme-aware tint — subtle so verse text still refracts through.
        let tint = liquidGlassTintColor(for: style)
        glass = glass.tint(tint)

        // Never auto-enable interactive for chips — breaks Button + .popover hit testing.
        if interactive {
            glass = glass.interactive()
        }
        return glass
    }

    /// Soft tint sampled from the theme canvas (not a heavy solid overlay).
    func liquidGlassTintColor(for style: EspadaGlassStyle) -> Color {
        let opacity: Double
        switch (self, style) {
        case (.highContrast, .chrome): opacity = 0.55
        case (.highContrast, .sheet): opacity = 0.45
        case (.highContrast, .chip): opacity = 0.40
        case (.warmPaper, .chrome): opacity = 0.28
        case (.warmPaper, .sheet): opacity = 0.22
        case (.warmPaper, .chip): opacity = 0.18
        case (.trueDark, .chrome): opacity = 0.35
        case (.trueDark, .sheet): opacity = 0.28
        case (.trueDark, .chip): opacity = 0.22
        case (_, .chrome): opacity = 0.24
        case (_, .sheet): opacity = 0.18
        case (_, .chip): opacity = 0.14
        }
        return background.opacity(opacity)
    }

    /// No glass panels, and no glass on them, for a reader who asks for a solid screen: with
    /// Reduce Transparency, with Increase Contrast, or with the High Contrast theme.
    func panelsAreSolid(reduceTransparency: Bool, contrast: ColorSchemeContrast) -> Bool {
        reduceTransparency || contrast == .increased || self == .highContrast
    }

    /// UIKit Liquid Glass for system nav / tab appearances (`UIGlassEffect`).
    func uiGlassEffect(for style: EspadaGlassStyle, interactive: Bool = false) -> UIGlassEffect {
        let effectStyle: UIGlassEffect.Style
        switch style {
        case .chrome, .sheet:
            effectStyle = .regular
        case .chip:
            effectStyle = .clear
        }
        let effect = UIGlassEffect(style: effectStyle)
        effect.isInteractive = interactive
        effect.tintColor = UIColor(liquidGlassTintColor(for: style))
        return effect
    }

    // MARK: Legacy material helpers (kept for reduce-transparency fallbacks)

    /// Solid / material fallback when Reduce Transparency is on.
    var glassMaterial: Material {
        usesDarkChrome ? .ultraThinMaterial : .thinMaterial
    }

    func glassBlurStyle(for style: EspadaGlassStyle) -> UIBlurEffect.Style {
        if usesDarkChrome {
            switch style {
            case .chrome: return .systemUltraThinMaterialDark
            case .sheet: return .systemThinMaterialDark
            case .chip: return .systemUltraThinMaterialDark
            }
        }
        if self == .warmPaper {
            switch style {
            case .chrome: return .systemThinMaterialLight
            case .sheet: return .systemUltraThinMaterialLight
            case .chip: return .systemUltraThinMaterialLight
            }
        }
        switch style {
        case .chrome: return .systemUltraThinMaterialLight
        case .sheet: return .systemUltraThinMaterialLight
        case .chip: return .systemUltraThinMaterialLight
        }
    }

    func glassTintOpacity(for style: EspadaGlassStyle, wide: Bool = false) -> Double {
        let padBoost = wide ? 0.06 : 0
        if usesDarkChrome {
            switch style {
            case .chrome: return min(0.72, 0.55 + padBoost)
            case .sheet: return min(0.55, 0.40 + padBoost)
            case .chip: return 0.35
            }
        }
        if self == .warmPaper {
            switch style {
            case .chrome: return min(0.58, 0.48 + padBoost)
            case .sheet: return min(0.42, 0.32 + padBoost)
            case .chip: return 0.32
            }
        }
        if self == .highContrast {
            switch style {
            case .chrome: return min(0.70, 0.58 + padBoost)
            case .sheet: return min(0.55, 0.42 + padBoost)
            case .chip: return 0.40
            }
        }
        switch style {
        case .chrome: return min(0.55, 0.42 + padBoost)
        case .sheet: return min(0.40, 0.28 + padBoost)
        case .chip: return 0.30
        }
    }

    /// UIKit nav/tab tint for reduce-transparency / pre-glass fallbacks.
    var uiGlassTint: UIColor {
        let wide = EspadaAdaptive.isPadDevice
        return uiBackground.withAlphaComponent(CGFloat(glassTintOpacity(for: .chrome, wide: wide)))
    }

    /// Legacy alias used by sheets.
    var uiBlurStyle: UIBlurEffect.Style { glassBlurStyle(for: .sheet) }
}

// MARK: - UIKit Liquid Glass representable (wide iPad bars, sheets)

/// Full-bleed `UIVisualEffectView` with **true** `UIGlassEffect` (iOS 26+).
/// Expands correctly in wide SwiftUI frames where plain representables often collapse.
struct LiquidGlassEffectView: UIViewRepresentable {
    var style: EspadaGlassStyle
    var tint: UIColor?
    var interactive: Bool = false

    final class Coordinator {
        var effectView: UIVisualEffectView?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = false

        let glass = UIGlassEffect(style: style == .chip ? .clear : .regular)
        glass.isInteractive = interactive
        glass.tintColor = tint

        let effectView = UIVisualEffectView(effect: glass)
        effectView.translatesAutoresizingMaskIntoConstraints = false
        effectView.isUserInteractionEnabled = false
        container.addSubview(effectView)
        NSLayoutConstraint.activate([
            effectView.topAnchor.constraint(equalTo: container.topAnchor),
            effectView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            effectView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            effectView.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])
        context.coordinator.effectView = effectView

        container.setContentHuggingPriority(.defaultLow, for: .horizontal)
        container.setContentHuggingPriority(.defaultLow, for: .vertical)
        container.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        container.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let glass = UIGlassEffect(style: style == .chip ? .clear : .regular)
        glass.isInteractive = interactive
        glass.tintColor = tint
        context.coordinator.effectView?.effect = glass
    }
}

/// Legacy name — still used at a few call sites; maps to Liquid Glass.
struct VisualEffectBlur: UIViewRepresentable {
    var style: UIBlurEffect.Style

    func makeUIView(context: Context) -> UIVisualEffectView {
        UIVisualEffectView(effect: UIBlurEffect(style: style))
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {
        uiView.effect = UIBlurEffect(style: style)
    }
}

// MARK: - Shared glass fill

/// One recipe for chrome: **true Liquid Glass** that refracts scrolling content.
struct EspadaGlassBackground: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.espadaWideWindow) private var wideWindow
    var style: EspadaGlassStyle = .chrome

    private var isWide: Bool {
        EspadaAdaptive.prefersWideChrome(horizontalSizeClass: horizontalSizeClass, wideWindow: wideWindow)
    }

    var body: some View {
        let theme = themes.theme
        Group {
            if reduceTransparency {
                // Accessibility: no refraction — solid themed veil.
                Rectangle()
                    .fill(theme.background.opacity(theme.glassTintOpacity(for: style, wide: isWide) + 0.25))
            } else if isWide {
                // Wide iPad sheets: UIKit UIGlassEffect expands edge-to-edge reliably.
                LiquidGlassEffectView(
                    style: style,
                    tint: UIColor(theme.liquidGlassTintColor(for: style)),
                    interactive: false
                )
            } else {
                // iPhone: SwiftUI Liquid Glass (single layer — never stack glass on glass).
                Rectangle()
                    .fill(.clear)
                    .glassEffect(theme.liquidGlass(for: style), in: Rectangle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}

// MARK: - View modifiers

extension View {
    /// The study tabs' header (Diccionarios, Léxicos, Comentarios): one solid band, edge to
    /// edge, from the window's top to a hairline under the controls. The text scrolling under
    /// it never shows through it, nor above it with the title bar gone. (It was two stacked
    /// Liquid Glass strips: on the Duo the article showed through both, doubled at their
    /// edges, and above them; Kevin, 2026-12-13.)
    func espadaStudyHeader() -> some View {
        modifier(EspadaStudyHeaderModifier())
    }

    /// A search field in the study header: a capsule, like the module pill beside it.
    func espadaSearchFieldCapsule() -> some View {
        modifier(EspadaSearchFieldCapsuleModifier())
    }

    /// One study entry (a dictionary article, a commentary note, a lexicon entry): a rounded
    /// card with the reading padding inside, as the Léxico's.
    /// `part`: of the card of an entry too long for one row (`LongEntryRows`); nil: no card.
    func espadaStudyCard(_ part: StudyCardPart? = .whole) -> some View {
        modifier(EspadaStudyCardModifier(part: part))
    }

    /// The same as a row of a list.
    func espadaStudyCardRow(_ part: StudyCardPart? = .whole) -> some View {
        let room = EspadaShape.studyCardRowInsets
        return espadaStudyCard(part)
            .listRowInsets(EdgeInsets(
                top: part?.begins == true ? room.top : 0, leading: room.leading,
                bottom: part?.ends == true ? room.bottom : 0, trailing: room.trailing
            ))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    /// Control chips on a glass chrome bar.
    /// Default is a solid elevated pill (reliable taps + popovers). Pass `liquid: true`
    /// only for decorative non-button surfaces.
    func espadaGlassChip(shape: some Shape, liquid: Bool = false) -> some View {
        modifier(EspadaGlassChipModifier(shape: shape, liquid: liquid))
    }

    /// A choice on a panel of glass (`espadaGlassPanel`): glass like the panel's own «Cerrar», or
    /// the accent's solid colour while it is the one chosen. Many of them go in one
    /// `GlassEffectContainer`, which draws them in one pass.
    /// `isField`: a place to write. In True Dark it is darker than the panel, or its hint does
    /// not read there (2.8:1).
    func espadaGlassChoice(_ shape: some InsettableShape, selected: Bool = false, isField: Bool = false) -> some View {
        modifier(EspadaGlassChoiceModifier(shape: shape, selected: selected, isField: isField))
    }

    /// Apply system-matching glass button style when Liquid Glass is allowed.
    func espadaGlassButtonStyle() -> some View {
        modifier(EspadaGlassButtonStyleModifier())
    }
}

private struct EspadaGlassChoiceModifier<S: InsettableShape>: ViewModifier {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    let shape: S
    let selected: Bool
    let isField: Bool

    func body(content: Content) -> some View {
        let theme = themes.theme
        let solid = theme.panelsAreSolid(reduceTransparency: reduceTransparency, contrast: contrast)
        let glass: Glass = isField && theme.usesDarkChrome ? .regular.tint(theme.background.opacity(0.5)) : .regular
        content
            .background(selected ? theme.accentFill : solid ? theme.card : Color.clear, in: shape)
            .overlay(shape.strokeBorder(edge(theme, solid: solid), lineWidth: 1))
            .glassEffect(selected || solid ? .identity : glass, in: shape)
    }

    /// With more contrast as clear as the tools' own: a hairline showed less than the glass's rim.
    private func edge(_ theme: AppTheme, solid: Bool) -> Color {
        guard solid, !selected else { return .clear }
        return contrast == .increased ? theme.secondaryText : theme.hairline
    }
}

private struct EspadaStudyHeaderModifier: ViewModifier {
    @Environment(ThemeManager.self) private var themes

    func body(content: Content) -> some View {
        let theme = themes.theme
        content
            .frame(maxWidth: .infinity)
            .background {
                // The context banner's shade, so the banner, the title bar and the tools read
                // as one band; up under the title bar and the status bar, and out to both edges
                // in every width (it stopped at the tab rail in Split View).
                ZStack {
                    theme.background
                    theme.card.opacity(theme.chromeStripOpacity)
                }
                .ignoresSafeArea(edges: [.top, .horizontal])
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(theme.hairline.opacity(0.85))
                    .frame(height: 0.5)
                    .ignoresSafeArea(edges: .horizontal)
            }
    }
}

private struct EspadaSearchFieldCapsuleModifier: ViewModifier {
    @Environment(ThemeManager.self) private var themes

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            // Set into the header (the canvas's shade); the module pill beside it stands out.
            .background(themes.theme.background, in: Capsule())
            .overlay(Capsule().strokeBorder(themes.theme.hairline, lineWidth: 1))
    }
}

/// What a row draws of a study card that takes several.
enum StudyCardPart {
    case whole, top, middle, bottom

    var begins: Bool { self == .whole || self == .top }
    var ends: Bool { self == .whole || self == .bottom }
}

private struct EspadaStudyCardModifier: ViewModifier {
    @Environment(ThemeManager.self) private var themes
    let part: StudyCardPart?

    func body(content: Content) -> some View {
        if let part {
            let room = ReadingMetrics.cardPadding(fontSize: themes.bodyFontSize)
            // (Under a heading, what stands between it and its text in a whole card.)
            let bottom = part.ends ? room : part == .top ? 8 : 0
            content
                .padding(EdgeInsets(top: part.begins ? room : 0, leading: room, bottom: bottom, trailing: room))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { card(part) }
        } else {
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The card goes on past the edge it shares with the next row, and is cut a point after it, so
    /// that no line shows between the two.
    @ViewBuilder
    private func card(_ part: StudyCardPart) -> some View {
        let shape = RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous)
        let card = shape.fill(themes.theme.card).strokeBorder(themes.theme.hairline, lineWidth: 1)
        if part == .whole {
            card
        } else {
            card
                .padding(.top, part.begins ? 0 : -2 * EspadaShape.panelCorner)
                .padding(.bottom, part.ends ? 0 : -2 * EspadaShape.panelCorner)
                .clipShape(Rectangle().inset(by: -1))
        }
    }
}

private struct EspadaGlassChipModifier<S: Shape>: ViewModifier {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.espadaBareToolButtons) private var bare
    @Environment(\.colorSchemeContrast) private var contrast
    let shape: S
    /// When true, use `.glassEffect` (non-interactive). Default solid lift for controls.
    var liquid: Bool = false

    func body(content: Content) -> some View {
        let theme = themes.theme
        // Never apply `.glassEffect` *on* the interactive content itself — that steals
        // Button hits and breaks popovers (Recientes / CR / chapter controls).
        // Glass lives in a non-hit-testable background; the label keeps the taps.
        if liquid, bare {
            content
        } else if liquid, !reduceTransparency, contrast == .standard {
            // With Increase Contrast on, iOS turns this clear glass dark, under dark icons.
            content
                .background {
                    shape
                        .fill(Color.clear)
                        .glassEffect(theme.liquidGlass(for: .chip, interactive: false), in: shape)
                        .allowsHitTesting(false)
                }
                .overlay(
                    shape.stroke(theme.hairline.opacity(0.35), lineWidth: 0.5)
                        .allowsHitTesting(false)
                )
        } else {
            content
                .background(
                    shape.fill(
                        theme.usesDarkChrome
                            ? Color.white.opacity(0.12)
                            : theme.card
                    )
                )
                // Where it stands in for glass it floats over the page: the dark theme's film
                // alone let the verses show through its icon.
                .background { if liquid { shape.fill(theme.background) } }
                .overlay(
                    shape.stroke(
                        contrast == .increased ? theme.secondaryText : theme.hairline.opacity(0.9),
                        lineWidth: contrast == .increased ? 1 : 0.5
                    )
                )
        }
    }
}

private struct EspadaGlassButtonStyleModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.buttonStyle(.bordered).buttonBorderShape(.capsule)
        } else {
            content.buttonStyle(.glass)
        }
    }
}

/// The app's shapes. Every control (buttons, tiles, chips, rows, search fields) is a capsule
/// and every icon-only button a circle. Only a panel holding several lines (a card, a list,
/// a text box) keeps corners, all this round.
extension AppTheme {
    /// How much of the card colour the context banner's strip and the study header lay over
    /// the canvas.
    var chromeStripOpacity: Double { usesDarkChrome ? 0.55 : 0.92 }
}

enum EspadaShape {
    static let panelCorner: CGFloat = 24
    /// A study card's room in its list: the header's 12 pt at the sides, 16 pt between cards.
    static let studyCardRowInsets = EdgeInsets(top: 4, leading: 12, bottom: 12, trailing: 12)
}
