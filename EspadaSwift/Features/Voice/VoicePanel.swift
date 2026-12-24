import EspadaVoz
import SwiftUI

/// What «Escuchar» opens: pause and move through the reading, and choose the voice.
struct VoicePanel: View {
    @Environment(VoiceReader.self) private var voice: VoiceReader?
    @Environment(ThemeManager.self) private var themes
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.espadaWideWindow) private var wideWindow
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @State private var typedKey = ""
    @State private var keyRefused = false
    @State private var asksToRemove = false
    /// Until it is measured, more than the panel can be: it nearly always is. (Measured while the panel
    /// came up, as when the Duo was folded with it open, iOS missed it, one time in five, and the
    /// panel stayed as low as a first guess.)
    @State private var contentHeight = EspadaAdaptive.duoPopoverIdeal.height

    private var theme: AppTheme { themes.theme }
    private var solid: Bool { theme.panelsAreSolid(reduceTransparency: reduceTransparency, contrast: contrast) }
    /// As tall as what it holds, up to the other panels' height: past that it scrolls.
    private var height: CGFloat {
        min(EspadaAdaptive.panelBar + contentHeight,
            EspadaAdaptive.opensBeside(wideWindow: wideWindow) ? EspadaAdaptive.duoPopoverIdeal.height : EspadaAdaptive.passageSheetHeight)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let voice {
                    VStack(alignment: .leading, spacing: 18) {
                        // First why the last one did not sound.
                        if let problem = voice.problem {
                            Label(problem, systemImage: "exclamationmark.circle")
                                .font(.subheadline)
                                .foregroundStyle(theme.primaryText)
                        }
                        if voice.isReading {
                            player(voice)
                        } else if voice.isReady(voice.engine), !session.chapterVerses.isEmpty {
                            Button { listen(voice) } label: {
                                Label("Leer desde \(BibleBooks.reference(book: session.book, chapter: session.chapter, verse: session.verse))", systemImage: "play.fill")
                            }
                            .buttonStyle(.espadaSolid)
                            .frame(maxWidth: .infinity)
                        }
                        SpeedDial(speed: Binding { voice.speed } set: { voice.speed = $0 })
                        engines(voice)
                        if voice.engine == .rodrigo { offline(voice) } else { online(voice) }
                        Divider().overlay(theme.hairline)
                        Toggle("Seguir con el capítulo siguiente", isOn: Binding { voice.goesOn } set: { voice.goesOn = $0 })
                            .font(.subheadline)
                            .foregroundStyle(theme.primaryText)
                            .tint(theme.accent)
                        NavigationLink("Licencias de las voces") { LicencesView(all: VoiceLicences.all, text: VoiceLicences.text) }
                            .font(.footnote)
                            .foregroundStyle(theme.accentInkOnGlass)
                            .frame(minHeight: 30)
                            .comfortableTaps()
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, EspadaAdaptive.opensBeside(wideWindow: wideWindow) ? 20 : 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .espadaGlassPanel(height: height)
            .navigationTitle("Escuchar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                        .fontWeight(.medium)
                        .foregroundStyle(theme.accentInkOnGlass)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents([.height(height)])
        // The page stays in use while it is read.
        .presentationBackgroundInteraction(.enabled)
        .frame(
            idealWidth: EspadaAdaptive.duoPopoverIdeal.width,
            idealHeight: height)
        .presentationCompactAdaptation(.sheet)
        .onChange(of: voice?.engine) { _, _ in
            typedKey = ""
            keyRefused = false
        }
    }

    private func listen(_ voice: VoiceReader) {
        voice.listen(
            session,
            bible: store.modules.first(where: { $0.path == session.activeBiblePath })?.displayName,
            from: session.verse
        )
    }

    // MARK: - Player

    private func player(_ voice: VoiceReader) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(voice.title ?? "")
                    .font(.headline)
                    .foregroundStyle(theme.primaryText)
                    .contentTransition(.numericText())
                // Always there, so the buttons under it never move.
                Text(voice.state == .preparing ? "Preparando la voz…" : (voice.place?.bible ?? " "))
                    .font(.caption)
                    .foregroundStyle(theme.inkOnGlass)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 18) {
                circle("backward.end.fill", "Versículo anterior") { voice.previous() }
                Button { voice.playOrPause() } label: {
                    Image(systemName: voice.state == .paused ? "play.fill" : "pause.fill")
                        .font(.title2.weight(.semibold))
                        .fitsFixedCircle()
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(theme.onAccent)
                        .frame(width: 60, height: 60)
                        .background(solid ? theme.accentFill : .clear, in: Circle())
                        .glassEffect(solid ? .identity : .regular.tint(theme.accentFill), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(voice.state == .paused ? "Seguir leyendo" : "Pausa")
                circle("forward.end.fill", "Versículo siguiente") { voice.next() }
                circle("stop.fill", "Detener") { voice.stop() }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func circle(_ systemName: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .fitsFixedCircle()
                .foregroundStyle(theme.primaryText)
                .frame(width: 44, height: 44)
                .espadaGlassChoice(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Voices

    private func engines(_ voice: VoiceReader) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("Voz")
            WrappingHStack(spacing: 8) {
                ForEach(VoiceReader.Engine.allCases) { engine in
                    choice(engine.title, selected: voice.engine == engine) { voice.engine = engine }
                }
            }
        }
    }

    @ViewBuilder
    private func offline(_ voice: VoiceReader) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // (Read before «Descargar». With both, the panel's last row was cut.)
            if voice.download == nil {
                note("Gratis y sin conexión, en este dispositivo. Lee español y griego. Es la voz ZONOS3-Mini, de Zyphra.")
            }
            if let part = voice.download {
                let goesOn = "La descarga sigue aunque bloquee la pantalla o use otra app."
                ProgressView(value: part) {
                    Text("Descargando la voz: \(Int(part * 100))\u{a0}%. \(goesOn)")
                        .font(.footnote)
                        .foregroundStyle(theme.primaryText)
                        // How much of it is the bar's own value.
                        .accessibilityLabel("Descargando la voz. \(goesOn)")
                }
                .tint(theme.accent)
                secondary("Cancelar", "xmark") { voice.cancelDownload() }
            } else if voice.offlineReady {
                secondary("Borrar la voz descargada", "trash") { asksToRemove = true }
                    .confirmationDialog("¿Borrar la voz descargada?", isPresented: $asksToRemove, titleVisibility: .visible) {
                        Button("Borrar", role: .destructive) { voice.removeOfflineVoice() }
                    } message: {
                        Text("Para volver a usarla habrá que descargarla otra vez.")
                    }
            } else {
                if let problem = voice.downloadProblem {
                    Label(problem, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(theme.primaryText)
                }
                Button { voice.downloadOfflineVoice() } label: {
                    Label("Descargar (\(voice.downloadBytes.formatted(.byteCount(style: .file))))", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.espadaSolid)
            }
        }
    }

    @ViewBuilder
    private func online(_ voice: VoiceReader) -> some View {
        if let service = voice.engine.service {
            let name = voice.engine.title
            VStack(alignment: .leading, spacing: 12) {
                note("Lee español, griego y hebreo. Envía a \(name) el texto que lee y gasta el saldo de su cuenta.")
                if voice.engine == .gemini {
                    WrappingHStack(spacing: 8) {
                        choice("Flash", selected: voice.geminiModel == .flash) { voice.geminiModel = .flash }
                        choice("Flash-Lite", selected: voice.geminiModel == .flashLite) { voice.geminiModel = .flashLite }
                    }
                }
                if voice.keys.contains(service) {
                    Label("Clave guardada en este dispositivo", systemImage: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(theme.primaryText)
                    secondary("Quitar la clave", "xmark") { voice.removeKey(of: service) }
                } else {
                    SecureField("Clave", text: $typedKey, prompt: theme.prompt("Pegue su clave de \(name)"))
                        .textContentType(.none)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { save(voice, service) }
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background { Color.clear.espadaGlassChoice(Capsule(style: .continuous), isField: true) }
                    if keyRefused { note("Eso no parece una clave de \(name). Cópiela completa.") }
                    Button("Guardar clave") { save(voice, service) }
                        .buttonStyle(.espadaSolid)
                        .disabled(typedKey.isEmpty)
                }
            }
        }
    }

    private func save(_ voice: VoiceReader, _ service: VoiceService) {
        keyRefused = !voice.save(typedKey, for: service)
        if !keyRefused { typedKey = "" }
    }

    // MARK: - Pieces

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(theme.inkOnGlass)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(theme.inkOnGlass)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? theme.onAccent : theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 16)
                .frame(minWidth: 44, minHeight: 44)
                .espadaGlassChoice(Capsule(style: .continuous), selected: selected)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func secondary(_ title: String, _ systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.accentInkOnGlass)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .espadaGlassChoice(Capsule(style: .continuous))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The licences that come with the voices, or with the model of «Explicar».
struct LicencesView: View {
    @Environment(ThemeManager.self) private var themes
    let all: [(title: String, file: String)]
    let text: (String) -> String

    var body: some View {
        List(all, id: \.file) { licence in
            NavigationLink(licence.title) {
                LicenceText(text: text(licence.file))
                    .navigationTitle(licence.title)
            }
            .foregroundStyle(themes.theme.primaryText)
            .listRowBackground(themes.theme.card)
        }
        .scrollContentBackground(.hidden)
        .espadaThemedScreen()
        .navigationTitle("Licencias")
        .navigationBarTitleDisplayMode(.inline)
    }

    private struct LicenceText: View {
        @Environment(ThemeManager.self) private var themes
        let text: String

        var body: some View {
            ScrollView {
                // By paragraphs: the long ones are too much for a single text.
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(text.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, part in
                        Text(part).font(.caption)
                    }
                }
                .foregroundStyle(themes.theme.primaryText)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .espadaThemedScreen()
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
