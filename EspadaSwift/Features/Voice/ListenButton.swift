import SwiftUI

/// «Escuchar»: starts the reading at the chosen verse and opens its panel, where the voice is
/// paused and chosen.
struct ListenButton: View {
    @Environment(VoiceReader.self) private var voice: VoiceReader?
    @Environment(StudySession.self) private var session
    @Environment(ModuleStore.self) private var store

    /// A plain icon, in the title bar.
    var inBar = false
    var arrowEdge: Edge = .top
    var onOpen: (() -> Void)?

    var body: some View {
        if let voice {
            @Bindable var voice = voice
            button(voice)
                .steadyPopover(isPresented: $voice.showsPanel, arrowEdge: arrowEdge) { VoicePanel() }
        }
    }

    @ViewBuilder
    private func button(_ voice: VoiceReader) -> some View {
        let label = voice.isReading ? "Escuchar: leyendo" : "Escuchar"
        if inBar {
            Button { open(voice) } label: {
                Image(systemName: voice.isReading ? "speaker.wave.2.fill" : "speaker.wave.2")
            }
            .accessibilityLabel(label)
        } else {
            GlassIconPill(systemName: "speaker.wave.2.fill", label: label, emphasized: voice.isReading) { open(voice) }
        }
    }

    private func open(_ voice: VoiceReader) {
        onOpen?()
        if !voice.isReading {
            voice.listen(
                session,
                bible: store.modules.first(where: { $0.path == session.activeBiblePath })?.displayName,
                from: session.verse
            )
        }
        voice.showsPanel = true
    }
}

/// Says the Greek or Hebrew word beside it.
struct SayWordButton: View {
    @Environment(VoiceReader.self) private var voice: VoiceReader?
    @Environment(ThemeManager.self) private var themes
    let word: String
    @State private var showsPanel = false

    var body: some View {
        if let voice {
            let saying = voice.isSaying(word)
            Button {
                if saying { voice.stop() } else if !voice.say(word) { showsPanel = true }
            } label: {
                Image(systemName: saying ? "speaker.wave.2.fill" : "speaker.wave.2")
                    .font(.footnote.weight(.semibold))
                    .fitsFixedCircle()
                    .symbolEffect(.variableColor.iterative, isActive: saying)
                    .foregroundStyle(themes.theme.accentInk)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(themes.theme.background.opacity(0.45)))
                    .overlay(Circle().strokeBorder(themes.theme.hairline, lineWidth: 1))
                    .comfortableTaps(square: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(saying ? "Detener" : "Escuchar la palabra")
            .steadyPopover(isPresented: $showsPanel) { VoicePanel() }
            // A service that failed says so where the word was asked for.
            .onChange(of: saying) { _, now in
                if !now, voice.problem != nil { showsPanel = true }
            }
        }
    }
}
