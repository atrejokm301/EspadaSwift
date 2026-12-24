import SwiftUI

/// Module version picker (Bible, commentary, dictionary, lexicon).
///
/// Smooth sheet open/close: native `.sheet`, solid background, apply selection
/// **after** dismiss so parent reload doesn’t fight the close animation.
struct ModulePickerMenu: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.espadaToolHitArea) private var toolHitArea
    @Environment(\.espadaBareToolButtons) private var bare
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.espadaWideWindow) private var wideWindow

    let title: String
    let kind: ModuleKind
    let modules: [ModuleInfo]
    let selectedPath: String?
    var availability: [String: Bool] = [:]
    /// A circle with the short name only, for the book spread's tool rail.
    var compact = false
    /// Where the list opens beside the button: the edge that carries the arrow, `.top` for below
    /// it, `.leading` for its right (the book's tool rail).
    var arrowEdge: Edge = .top
    let onSelect: (String?) -> Void

    @State private var showPicker = false
    @State private var showBeside = false
    /// A row of the list, at the reader's text size.
    @ScaledMetric private var rowHeight: CGFloat = 57
    /// Applied once the list is gone, so module switch doesn’t jank its close.
    @State private var pendingPath: String??
    @State private var didPick = false

    private var useWide: Bool {
        EspadaAdaptive.prefersWideChrome(horizontalSizeClass: horizontalSizeClass, wideWindow: wideWindow)
    }

    private var selectedHasContent: Bool {
        guard let path = selectedPath else { return false }
        return availability[path] == true
    }

    private var selectedModule: ModuleInfo? {
        guard let path = selectedPath else { return nil }
        return modules.first(where: { $0.path == path })
    }

    private var selectedLabel: String {
        selectedModule?.displayName ?? "Elegir \(kind.singularTitle.lowercased())"
    }

    var body: some View {
        Button {
            // (What was chosen a moment ago waits until the list is gone: `applyPick`.)
            if opensBeside { showBeside = true } else { showPicker = true }
        } label: {
            if compact {
                circleLabel
            } else {
                pillLabel
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title): \(selectedLabel)\(selectedHasContent ? ", con datos" : "")")
        .accessibilityShowsLargeContentViewer { Label(selectedLabel, systemImage: "books.vertical") }
        // On the iPhone Duo's inner display the list opens beside its button, as the book, the
        // recent verses and the appearance do; elsewhere it is the sheet it was.
        .steadyPopover(isPresented: $showBeside, arrowEdge: arrowEdge) {
            versionList { showBeside = false }
                .espadaPassagePopoverFrame(
                    wide: opensBeside,
                    height: ModuleVersionPickerSheet.height(
                        rows: modules.count, rowHeight: rowHeight,
                        sections: availability.values.contains(true) ? 2 : 0
                    )
                )
                .presentationCompactAdaptation(.sheet)
                .onDisappear(perform: applyPick)
        }
        .sheet(isPresented: $showPicker, onDismiss: applyPick) {
            versionList { showPicker = false }
                // A sheet takes the size the system gives it; a forced minimum only fits on
                // iPad.
                .espadaPassagePopoverFrame(wide: useWide && EspadaAdaptive.isPadDevice)
        }
    }

    private var opensBeside: Bool { EspadaAdaptive.opensBeside(wideWindow: wideWindow) }

    private func versionList(close: @escaping () -> Void) -> some View {
        ModuleVersionPickerSheet(
            title: kind == .bible ? "Versión bíblica" : title,
            kind: kind,
            modules: modules,
            selectedPath: selectedPath,
            availability: availability,
            onSelect: { path in
                pendingPath = .some(path)
                didPick = true
                close()
            },
            onClear: {
                pendingPath = .some(nil)
                didPick = true
                close()
            },
            onDismiss: close
        )
    }

    /// The choice made in the list, once the list is gone.
    private func applyPick() {
        let picked = didPick ? pendingPath : nil
        pendingPath = nil
        didPick = false
        guard let path = picked else { return }
        DispatchQueue.main.async { onSelect(path) }
    }

    private var pillLabel: some View {
        HStack(spacing: 6) {
            Image(systemName: "books.vertical")
            Text(selectedLabel)
                .lineLimit(1)
            if selectedHasContent {
                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
                    .accessibilityLabel("Tiene información para este pasaje o palabra")
            }
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(themes.theme.primaryText)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        // Solid pill — glass + popover adaptation made open/close yanky.
        .background(themes.theme.card, in: Capsule())
        .overlay(
            Capsule().strokeBorder(
                selectedHasContent
                    ? Color.green.opacity(0.50)
                    : themes.theme.hairline,
                lineWidth: selectedHasContent ? 1 : 0.5
            )
        )
        .comfortableTaps()
    }

    /// A short name on one line, a longer one over two: «RVR1960+» is «RVR» over «1960+». On
    /// one line it shrank to «RVR196…».
    static func circleLines(_ name: String) -> [String] {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count > 6 else { return [name] }
        let chars = Array(name)
        // Where the name may be cut: at a space, hyphen or underscore, or where letters turn
        // into numbers. The cut nearest the middle.
        let cuts = chars.indices.dropFirst().filter { i in
            " -_".contains(chars[i]) || (chars[i].isNumber && chars[i - 1].isLetter)
        }
        guard let cut = cuts.min(by: { abs($0 * 2 - chars.count) < abs($1 * 2 - chars.count) }) else { return [name] }
        let first = String(chars[..<cut])
        let second = String(chars[cut...]).trimmingCharacters(in: CharacterSet(charactersIn: " -_"))
        return second.isEmpty ? [first] : [first, second]
    }

    /// The tool rail's circle: the version's short name («RV60a»), or the books icon while
    /// none is chosen. In the same glass as the tools beside it: solid, it was the brightest of
    /// them on paper and looked switched off on the plain page.
    private var circleLabel: some View {
        Group {
            if let module = selectedModule {
                let lines = Self.circleLines(module.displayName)
                VStack(spacing: -1) {
                    ForEach(lines.indices, id: \.self) { Text(lines[$0]) }
                }
                .font((lines.count > 1 ? Font.caption2 : .caption).weight(.bold))
                .padding(.horizontal, lines.count > 1 ? 7 : 5)
            } else {
                Image(systemName: "books.vertical")
                    .font(.body.weight(.semibold))
            }
        }
        .fitsFixedCircle()
        .foregroundStyle(themes.theme.primaryText)
        .frame(width: BookToolRail.textCircle, height: BookToolRail.textCircle)
        .contentShape(toolHitArea)
        .espadaGlassChip(shape: Circle(), liquid: true)
        .overlay {
            if selectedHasContent { Circle().strokeBorder(Color.green.opacity(0.50), lineWidth: 1) }
        }
    }
}

// MARK: - Version list sheet

/// Internal (not private) so tests can host it at the sizes the iPhone Duo gives a popover.
struct ModuleVersionPickerSheet: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.espadaWideWindow) private var wideWindow

    let title: String
    let kind: ModuleKind
    let modules: [ModuleInfo]
    let selectedPath: String?
    var availability: [String: Bool] = [:]
    let onSelect: (String?) -> Void
    let onClear: () -> Void
    let onDismiss: () -> Void

    /// As tall as its list, so four Bibles do not open a panel the height of the screen: the
    /// bar, the search field, the rows and, when some have something for the passage, two headings.
    static func height(rows: Int, rowHeight: CGFloat = 57, sections: Int = 0) -> CGFloat {
        rows == 0 ? 360 : EspadaAdaptive.panelBar + 64 + CGFloat(rows) * rowHeight + CGFloat(sections) * 34 + 24
    }

    @State private var search = ""
    @State private var allowScrollJump = false
    @State private var listHeight: CGFloat = 0
    @ScaledMetric private var rowHeight: CGFloat = 57

    private var useWide: Bool {
        EspadaAdaptive.prefersWideChrome(horizontalSizeClass: horizontalSizeClass, wideWindow: wideWindow)
    }

    private var orderedModules: (hits: [ModuleInfo], rest: [ModuleInfo], flat: [ModuleInfo]) {
        ModulePickerOrdering.partition(
            modules: modules,
            availability: availability,
            search: search
        )
    }

    private var sortedModules: [ModuleInfo] { orderedModules.flat }

    private var selectedId: String? {
        guard let selectedPath else { return nil }
        if let mod = modules.first(where: { $0.path == selectedPath }) {
            return mod.id
        }
        let name = (selectedPath as NSString).lastPathComponent.lowercased()
        return modules.first { $0.filename.lowercased() == name }?.id
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                if sortedModules.isEmpty {
                    ContentUnavailableView(
                        modules.isEmpty ? "Sin módulos" : "Sin coincidencias",
                        systemImage: "books.vertical",
                        description: Text(
                            modules.isEmpty
                                ? "Importe \(kind.spanishTitle.lowercased()) en Módulos."
                                : "Pruebe otro término de búsqueda."
                        )
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        List {
                            let parts = orderedModules
                            if !parts.hits.isEmpty {
                                Section {
                                    ForEach(parts.hits) { mod in
                                        moduleRow(mod)
                                            .id(mod.id)
                                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                            .listRowBackground(rowBackground(for: mod))
                                    }
                                } header: {
                                    Text("Con contenido")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(themes.theme.secondaryText)
                                        .textCase(nil)
                                }
                                if !parts.rest.isEmpty {
                                    Section {
                                        ForEach(parts.rest) { mod in
                                            moduleRow(mod)
                                                .id(mod.id)
                                                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                                .listRowBackground(rowBackground(for: mod))
                                        }
                                    } header: {
                                        Text("Otros")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(themes.theme.secondaryText)
                                            .textCase(nil)
                                    }
                                }
                            } else {
                                ForEach(parts.flat) { mod in
                                    moduleRow(mod)
                                        .id(mod.id)
                                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                        .listRowBackground(rowBackground(for: mod))
                                }
                            }
                        }
                        .listStyle(.plain)
                        .listSectionSpacing(0)
                        .contentMargins(.top, 0, for: .scrollContent)
                        .scrollContentBackground(.hidden)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                        // Rows scrolled up fade out under the search field; cut straight, the
                        // first one looked shaved.
                        .overlay(alignment: .top) {
                            LinearGradient(
                                colors: [themes.theme.background, themes.theme.background.opacity(0)],
                                startPoint: .top, endPoint: .bottom
                            )
                            .frame(height: 12)
                            .allowsHitTesting(false)
                        }
                        .task {
                            // Jump only after present settles — no opacity hide dance.
                            try? await Task.sleep(nanoseconds: 320_000_000)
                            guard !Task.isCancelled else { return }
                            allowScrollJump = true
                            // (Built anew after a search that found nothing, it stays on its finds.)
                            if search.isEmpty, !currentShowsFromTheTop { jump(proxy, to: selectedId, anchor: .center) }
                        }
                        .onChange(of: allowScrollJump) { _, ready in
                            if ready, !currentShowsFromTheTop { jump(proxy, to: selectedId, anchor: .center) }
                        }
                        .onChange(of: search) { _, text in
                            // What a search finds, from the first one; the whole list, as it opened.
                            if text.isEmpty, !currentShowsFromTheTop {
                                jump(proxy, to: selectedId, anchor: .center)
                            } else {
                                jump(proxy, to: sortedModules.first?.id, anchor: .top)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themes.theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .espadaPanelBarStays()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { onDismiss() }
                        .fontWeight(.medium)
                        .foregroundStyle(themes.theme.accentInk)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if selectedPath != nil {
                        Button("Ninguno") { onClear() }
                            .foregroundStyle(themes.theme.secondaryText)
                    }
                }
            }
            .toolbarBackground(themes.theme.background, for: .navigationBar)
            .toolbarColorScheme(themes.theme.preferredColorScheme, for: .navigationBar)
        }
        // Full-width sheet, solid, smooth system motion.
        .presentationBackground(themes.theme.background)
        .presentationDragIndicator(.visible)
        .presentationDetents(useWide ? [.large] : [.large, .medium])
        .presentationContentInteraction(.scrolls)
    }

    /// The chosen version is in sight without scrolling: the list then opens at its beginning.
    private var currentShowsFromTheTop: Bool {
        guard let id = selectedId, let place = sortedModules.firstIndex(where: { $0.id == id }) else { return true }
        let headings: CGFloat = orderedModules.hits.isEmpty ? 0 : (place < orderedModules.hits.count ? 34 : 68)
        return CGFloat(place + 1) * rowHeight + headings <= listHeight
    }

    private func jump(_ proxy: ScrollViewProxy, to id: String?, anchor: UnitPoint) {
        guard allowScrollJump, let id, sortedModules.contains(where: { $0.id == id }) else { return }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            proxy.scrollTo(id, anchor: anchor)
        }
    }

    private var searchBar: some View {
        PanelSearchField(text: $search, prompt: kind == .bible ? "Buscar versión…" : "Buscar \(kind.singularTitle.lowercased())…")
    }

    private func moduleRow(_ mod: ModuleInfo) -> some View {
        let isSelected = mod.id == selectedId || mod.path == selectedPath
        let hasData = availability[mod.path] == true

        return Button {
            onSelect(mod.path)
        } label: {
            HStack(spacing: 12) {
                // Only where some module of the list has something for this passage; grey dots
                // beside every Bible meant nothing.
                if availability.values.contains(true) {
                    Circle()
                        .fill(hasData ? Color.green : .clear)
                        .frame(width: 8, height: 8)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(mod.displayName)
                        .font(.body.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(themes.theme.primaryText)
                        .multilineTextAlignment(.leading)
                    if mod.subtitle != mod.displayName {
                        Text(mod.subtitle)
                            .font(.caption)
                            .foregroundStyle(themes.theme.secondaryText)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(themes.theme.accentInk)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mod.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func rowBackground(for mod: ModuleInfo) -> some View {
        let isSelected = mod.id == selectedId || mod.path == selectedPath
        return Capsule(style: .continuous)
            .fill(isSelected ? themes.theme.card : themes.theme.background)
            .padding(.vertical, 2)
            .padding(.horizontal, 8)
    }
}

enum ModulePickerOrdering {
    /// - When any module has `availability[path] == true`, those come first (A–Z within group),
    ///   then the rest (A–Z).
    /// - When no hits (nothing selected for dict/lex, or no content for passage), flat A–Z.
    static func partition(
        modules: [ModuleInfo],
        availability: [String: Bool],
        search: String = ""
    ) -> (hits: [ModuleInfo], rest: [ModuleInfo], flat: [ModuleInfo]) {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [ModuleInfo]
        if q.isEmpty {
            filtered = modules
        } else {
            filtered = modules.filter {
                $0.displayName.localizedCaseInsensitiveContains(q)
                    || $0.filename.localizedCaseInsensitiveContains(q)
                    || $0.abbreviation.localizedCaseInsensitiveContains(q)
                    || $0.title.localizedCaseInsensitiveContains(q)
            }
        }

        func alpha(_ a: ModuleInfo, _ b: ModuleInfo) -> Bool {
            a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending
        }

        let hits = filtered.filter { availability[$0.path] == true }.sorted(by: alpha)
        // Only promote when there is real content for the current study context
        guard !hits.isEmpty else {
            let flat = filtered.sorted(by: alpha)
            return ([], [], flat)
        }
        let hitPaths = Set(hits.map(\.path))
        let rest = filtered.filter { !hitPaths.contains($0.path) }.sorted(by: alpha)
        return (hits, rest, hits + rest)
    }
}

// MARK: - Shared chrome

struct ContextBanner: View {
    @Environment(ThemeManager.self) private var themes
    let text: String
    /// Off in a study header, which is already this shade (`espadaStudyHeader`).
    var strip = true
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link")
                .foregroundStyle(themes.theme.secondaryText)
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(themes.theme.primaryText)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button(action: onClear) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(themes.theme.secondaryText)
                    .comfortableTaps(square: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Limpiar selección")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        // Soft strip only — no second glass bar + hairline under the nav
        // (those stacked lines made nav + tools look like one thick header).
        .frame(maxWidth: .infinity)
        .background(strip ? themes.theme.card.opacity(themes.theme.chromeStripOpacity) : .clear)
    }
}

struct EmptyStateView: View {
    @Environment(ThemeManager.self) private var themes
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
                .foregroundStyle(themes.theme.primaryText)
        } description: {
            Text(message)
                .foregroundStyle(themes.theme.secondaryText)
        }
    }
}

struct HTMLTextView: View {
    @Environment(StudySession.self) private var session
    let plain: String

    var body: some View {
        LinkableStudyText(plain: plain) { link in
            session.openStudyLink(link)
        }
    }
}
