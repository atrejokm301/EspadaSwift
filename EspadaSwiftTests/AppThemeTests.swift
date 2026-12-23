import SwiftUI
import XCTest
@testable import Espada

final class AppThemeTests: XCTestCase {
    private let themeKey = "espada.theme"

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: themeKey)
        super.tearDown()
    }

    func testWarmPaperAndHighContrastAreInCatalog() {
        XCTAssertTrue(AppTheme.allCases.contains(.warmPaper))
        XCTAssertTrue(AppTheme.allCases.contains(.highContrast))
        XCTAssertEqual(AppTheme.warmPaper.rawValue, "warmPaper")
        XCTAssertEqual(AppTheme.highContrast.rawValue, "highContrast")
    }

    func testWarmPaperIsLightReadingTheme() {
        let t = AppTheme.warmPaper
        XCTAssertEqual(t.preferredColorScheme, .light)
        XCTAssertFalse(t.usesDarkChrome)
        XCTAssertEqual(t.label, "Warm Paper")
        // Ink should not be pure black; paper should not be pure white (comfort).
        XCTAssertNotEqual(t.primaryText, .black)
        XCTAssertNotEqual(t.background, .white)
    }

    func testHighContrastMaxLegibility() {
        let t = AppTheme.highContrast
        XCTAssertEqual(t.preferredColorScheme, .light)
        XCTAssertEqual(t.background, .white)
        XCTAssertEqual(t.primaryText, .black)
        XCTAssertEqual(t.card, .white)
    }

    func testTrueDarkStillDark() {
        XCTAssertEqual(AppTheme.trueDark.preferredColorScheme, .dark)
        XCTAssertTrue(AppTheme.trueDark.usesDarkChrome)
    }

    func testThemeManagerPersistsWarmPaper() {
        UserDefaults.standard.removeObject(forKey: themeKey)
        let manager = ThemeManager()
        manager.theme = .warmPaper
        XCTAssertEqual(UserDefaults.standard.string(forKey: themeKey), "warmPaper")

        let reloaded = ThemeManager()
        XCTAssertEqual(reloaded.theme, .warmPaper)
    }

    func testThemeManagerPersistsHighContrast() {
        UserDefaults.standard.removeObject(forKey: themeKey)
        let manager = ThemeManager()
        manager.theme = .highContrast
        XCTAssertEqual(UserDefaults.standard.string(forKey: themeKey), "highContrast")

        let reloaded = ThemeManager()
        XCTAssertEqual(reloaded.theme, .highContrast)
    }

    func testUnknownStoredThemeFallsBackToTrueDark() {
        UserDefaults.standard.set("not-a-real-theme", forKey: themeKey)
        let manager = ThemeManager()
        XCTAssertEqual(manager.theme, .trueDark)
    }

    func testAllThemesHaveNonEmptyLabelsAndHints() {
        for theme in AppTheme.allCases {
            XCTAssertFalse(theme.label.isEmpty, "\(theme) label")
            XCTAssertFalse(theme.accessibilityHint.isEmpty, "\(theme) hint")
            XCTAssertEqual(theme.swatchColors.count, 2, "\(theme) swatch")
        }
    }

    // MARK: Contrast (WCAG AA for text: 4.5 to 1)

    /// `color` over `under`, as sRGB components.
    private func components(_ color: Color, over under: [CGFloat] = [1, 1, 1], dark: Bool) -> [CGFloat] {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return zip([r, g, b], under).map { $0 * a + $1 * (1 - a) }
    }

    private func contrast(_ one: [CGFloat], _ other: [CGFloat]) -> CGFloat {
        let pair = [xyz(one)[1], xyz(other)[1]].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }

    /// How far apart two colours look, whatever their contrast (CIE76: 2 is just seen side by side).
    private func distance(_ one: [CGFloat], _ other: [CGFloat]) -> CGFloat {
        func lab(_ c: [CGFloat]) -> [CGFloat] {
            let f = zip(xyz(c), [0.9505, 1, 1.089]).map { $0 / $1 }.map { $0 > 0.008856 ? cbrt($0) : 7.787 * $0 + 16 / 116 }
            return [116 * f[1] - 16, 500 * (f[0] - f[1]), 200 * (f[1] - f[2])]
        }
        return zip(lab(one), lab(other)).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
    }

    private func xyz(_ color: [CGFloat]) -> [CGFloat] {
        let l = color.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return [
            0.4124 * l[0] + 0.3576 * l[1] + 0.1805 * l[2],
            0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2],
            0.0193 * l[0] + 0.1192 * l[1] + 0.9505 * l[2],
        ]
    }

    func testAccentText_readsOnThePage_theCardAndTheSelection() {
        // Links, Strong numbers and small labels in the plain accent were 3.2:1 in Pastel Yellow.
        for theme in AppTheme.allCases {
            let dark = theme.usesDarkChrome
            let page = components(theme.background, dark: dark)
            let ink = components(theme.accentInk, over: page, dark: dark)
            for (name, surface) in [
                ("page", page),
                ("card", components(theme.card, over: page, dark: dark)),
                ("selected verse", components(theme.selectionFill, over: page, dark: dark)),
                ("paper of the book", components(theme.bookPaper, over: page, dark: dark)),
            ] {
                XCTAssertGreaterThanOrEqual(contrast(ink, surface), 4.5, "\(theme.label): accent text on the \(name)")
            }
        }
    }

    func testAccentText_readsOnTheButtonsOfAGlassPanel() {
        // «Cerrar»: glass over a panel of glass, as the iPhone Duo's simulator draws it in True
        // Dark (2026-12-22). In the light themes it is as light as the page, or lighter.
        let drawnInTheDark: [CGFloat] = [0.36, 0.38, 0.43]
        for theme in AppTheme.allCases {
            let dark = theme.usesDarkChrome
            let button = dark ? drawnInTheDark : components(theme.background, dark: false)
            XCTAssertGreaterThanOrEqual(contrast(components(theme.accentInkOnGlass, over: button, dark: dark), button), 4.5, theme.label)
        }
    }

    func testSolidButtons_canBeReadInEveryTheme() {
        // White on the accent was 2.3:1 in True Dark and 3.7:1 in Pastel Yellow.
        for theme in AppTheme.allCases {
            let dark = theme.usesDarkChrome
            let fill = components(theme.accentFill, over: components(theme.background, dark: dark), dark: dark)
            XCTAssertGreaterThanOrEqual(contrast(components(theme.onAccent, over: fill, dark: dark), fill), 4.5, theme.label)
        }
    }

    func testBookPaper_keepsTextReadable_andStandsOffItsTable() {
        for theme in AppTheme.allCases {
            let dark = theme.usesDarkChrome
            let paper = components(theme.bookPaper, over: components(theme.background, dark: dark), dark: dark)
            XCTAssertGreaterThanOrEqual(contrast(components(theme.primaryText, over: paper, dark: dark), paper), 7, "\(theme.label): the verses")
            XCTAssertGreaterThanOrEqual(contrast(components(theme.secondaryText, over: paper, dark: dark), paper), 4.5, "\(theme.label): heads and foot")
            XCTAssertGreaterThanOrEqual(contrast(paper, components(theme.bookTable, dark: dark)), 1.12, "\(theme.label): the page is seen on the table")
        }
    }

    /// The page, the paper and the glass a verse can stand on.
    private func pages(_ theme: AppTheme) -> [(String, [CGFloat])] {
        let dark = theme.usesDarkChrome
        let page = components(theme.background, dark: dark)
        return [
            ("page", page),
            ("paper", components(theme.bookPaper, over: page, dark: dark)),
            ("card", components(theme.card, over: page, dark: dark)),
        ]
    }

    func testHighlightedVerse_canBeRead_inEveryThemeAndColour() {
        // On True Dark the pastels left red letters at 1.3:1: a highlighted saying of Jesus was gone.
        for theme in AppTheme.allCases {
            let dark = theme.usesDarkChrome
            for (name, page) in pages(theme) {
                for colour in HighlightColor.allCases {
                    let wash = components(colour.wash(on: theme), over: page, dark: dark)
                    let place = "\(theme.label), \(colour.label) on the \(name)"
                    for (what, ink, least) in [
                        ("words", theme.primaryText, 7), ("red letters", theme.wordsOfChrist, 4.5),
                        ("Strong numbers", theme.accentInk, 4.5), ("verse number", theme.secondaryInkOnFill, 4.5),
                    ] as [(String, Color, CGFloat)] {
                        XCTAssertGreaterThanOrEqual(contrast(components(ink, over: wash, dark: dark), wash), least, "\(place): \(what)")
                    }
                }
            }
        }
    }

    func testHighlightedWords_canBeRead_andSeen_onAnyVerse() {
        // A word's colour lies on the page, on the verse open for study, or on a verse with a
        // colour of its own, the same one included.
        for theme in AppTheme.allCases {
            let dark = theme.usesDarkChrome
            for (name, page) in pages(theme) {
                let verses = [("plain", page), ("selected", components(theme.selectionFill, over: page, dark: dark))]
                    + HighlightColor.allCases.map { ($0.label, components($0.wash(on: theme), over: page, dark: dark)) }
                for (verse, ground) in verses {
                    for colour in HighlightColor.allCases {
                        let wash = components(colour.wordWash(on: theme), over: ground, dark: dark)
                        let edge = components(colour.wordEdge(on: theme), over: wash, dark: dark)
                        let place = "\(theme.label), \(colour.label) on a \(verse) verse on the \(name)"
                        for (what, ink, least) in [
                            ("words", theme.primaryText, 7), ("red letters", theme.wordsOfChrist, 4.5), ("Strong numbers", theme.accentInk, 4.5),
                        ] as [(String, Color, CGFloat)] {
                            XCTAssertGreaterThanOrEqual(contrast(components(ink, over: wash, dark: dark), wash), least, "\(place): \(what)")
                        }
                        // By day a mark in the theme's own hue on the open verse has little else to show it.
                        XCTAssertGreaterThanOrEqual(contrast(edge, ground), 1.9, "\(place): its edge")
                        // At night that verse is a dark blue, and a blue word was all but the same.
                        if dark, verse == "selected" {
                            XCTAssertGreaterThan(distance(wash, ground), 25, "\(place): its colour")
                        }
                    }
                }
            }
        }
    }

    func testHighlightColours_stayTold_apart_atNight() {
        // A paler wash of the same pastels turned all six into one grey.
        let washes = HighlightColor.allCases.map { components($0.wash(on: .trueDark), dark: true) }
        for i in washes.indices {
            for j in washes.indices where j > i {
                let apart = zip(washes[i], washes[j]).map { abs($0 - $1) }.reduce(0, +)
                XCTAssertGreaterThan(apart, 0.15, "\(HighlightColor.allCases[i]) and \(HighlightColor.allCases[j])")
            }
        }
    }

    func testVerseNumber_readsOnTheSelectedVerse() {
        // The page's own grey is 4.1:1 there in Muted Lila, Light Blue and on True Dark's paper.
        for theme in AppTheme.allCases {
            let dark = theme.usesDarkChrome
            for (name, page) in pages(theme) {
                let fill = components(theme.selectionFill, over: page, dark: dark)
                let ink = components(theme.secondaryInkOnFill, over: fill, dark: dark)
                XCTAssertGreaterThanOrEqual(contrast(ink, fill), 4.5, "\(theme.label) on the \(name)")
            }
        }
    }

    func testHighlightPastelsKeepStableRawValues() {
        // Saved highlights must still decode after recolor.
        XCTAssertEqual(HighlightColor.allCases.map(\.rawValue), [
            "yellow", "green", "blue", "pink", "orange", "purple"
        ])
        for c in HighlightColor.allCases {
            XCTAssertFalse(c.label.isEmpty)
            _ = c.swatch
        }
    }
}
