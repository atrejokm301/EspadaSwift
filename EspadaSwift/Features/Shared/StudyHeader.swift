import SwiftUI

/// The study tabs' header (Diccionarios, Comentarios, Léxicos): the context banner, the module
/// pill with its companion (`accessory`: «Índice» in narrow windows), and the tab's tools (the
/// search, or the Versículo/Capítulo/Libro chips). One solid band (`espadaStudyHeader()`).
///
/// Narrow, the pill has a row of its own and the tools stand under it. Wide, they share one
/// row; on the iPhone Duo held sideways the tab's title starts that row and the title bar is
/// hidden (`StudyHeaderLayout`), with the banner under the row so the title stays on top.
/// Kevin, 2026-12-13, on the Duo held sideways: the title bar, the pill's row and the search's
/// row took about 170 pt of the screen's 669, most of it empty ("a lot of space being wasted").
///
/// Both arrangements are one `AnyLayout`, never an if/else: a branch would rebuild the search
/// field whenever the window changes width (Split View, folding) and drop its focus.
struct StudyHeader<Banner: View, Pill: View, Accessory: View, Tools: View>: View {
    let layout: StudyHeaderLayout
    /// The tab's title, as its title bar shows it: in the row when that bar is hidden.
    let title: String
    let banner: Banner
    let pill: Pill
    let accessory: Accessory
    let tools: Tools

    @Environment(ThemeManager.self) private var themes

    init(
        layout: StudyHeaderLayout,
        title: String,
        @ViewBuilder banner: () -> Banner,
        @ViewBuilder pill: () -> Pill,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder tools: () -> Tools
    ) {
        self.layout = layout
        self.title = title
        self.banner = banner()
        self.pill = pill()
        self.accessory = accessory()
        self.tools = tools()
    }

    var body: some View {
        let oneRow = layout.isOneRow
        // One row: the pill's group is the less flexible, so it is measured first and gets
        // what it needs up to half the row; a long module name gives way there, and the
        // search (or the chips) keeps the rest.
        let stack = oneRow ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 0))
        VStack(spacing: 0) {
            if !layout.titleInRow {
                banner
            }
            stack {
                HStack(spacing: oneRow ? 12 : nil) {
                    if layout.titleInRow {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(themes.theme.primaryText)
                            .lineLimit(1)
                            .fixedSize()
                            .accessibilityAddTraits(.isHeader)
                    }
                    pill
                    if !oneRow {
                        Spacer()
                    }
                    accessory
                }
                .padding(.vertical, oneRow ? 0 : 8)

                HStack(spacing: 8) {
                    tools
                }
                .padding(.bottom, oneRow ? 0 : 10)
            }
            .padding(.horizontal, 12)
            .padding(.top, oneRow ? 8 : 0)
            .padding(.bottom, oneRow ? 10 : 0)
            if layout.titleInRow {
                banner
            }
        }
        .espadaStudyHeader()
    }
}
