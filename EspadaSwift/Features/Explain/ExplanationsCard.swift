import EspadaGemma
import SwiftUI

/// Brings the model: in the first explanation asked for, and in «Módulos».
struct ExplainModelOffer: View {
    @Environment(ThemeManager.self) private var themes
    let explainer: Explainer
    @State private var asksAboutData = false

    var body: some View {
        let theme = themes.theme
        let size = Explainer.size(explainer.modelBytes)
        VStack(alignment: .leading, spacing: 12) {
            if let part = explainer.download {
                let goesOn = "La descarga sigue aunque bloquee la pantalla o use otra app."
                ProgressView(value: part) {
                    Text("Descargando: \(Int(part * 100))\u{a0}%. \(goesOn)")
                        .font(.footnote)
                        .foregroundStyle(theme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        // How much of it is the bar's own value.
                        .accessibilityLabel("Descargando. \(goesOn)")
                }
                .tint(theme.accent)
                Button("Cancelar") { explainer.cancelDownload() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accentInk)
                    .buttonStyle(.plain)
                    .comfortableTaps(sides: 8)
            } else {
                Text("Un modelo de IA (Gemma 4, de Google) dice las ideas principales en palabras sencillas. Se descarga una sola vez, ocupa \(Explainer.size(explainer.bytesInUse)) y trabaja sin conexión: el texto no sale de este dispositivo.")
                    .font(.footnote)
                    .foregroundStyle(theme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if let problem = explainer.downloadProblem {
                    Label(problem, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(theme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    Task { if await explainer.costsData() { asksAboutData = true } else { explainer.downloadModel() } }
                } label: {
                    Label("Descargar (\(size))", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.espadaSolid)
                .confirmationDialog("¿Descargar \(size) con los datos del teléfono?", isPresented: $asksAboutData, titleVisibility: .visible) {
                    Button("Descargar") { explainer.downloadModel() }
                } message: {
                    Text("Ahora no hay Wi-Fi.")
                }
            }
        }
    }
}

/// «Explicaciones», in «Módulos»: the model of «Explicar», to bring and to take away.
struct ExplanationsCard: View {
    @Environment(Explainer.self) private var explainer: Explainer?
    @Environment(ThemeManager.self) private var themes
    @State private var asksToRemove = false

    var body: some View {
        let theme = themes.theme
        if let explainer {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(explainer.isReady ? "El modelo está en este dispositivo" : "Textos de estudio en palabras sencillas")
                        .foregroundStyle(theme.primaryText)
                    Text("«Explicar» está junto a las entradas de Comentarios, Diccionarios y Léxicos.")
                        .font(.footnote)
                        .foregroundStyle(theme.secondaryText)
                }
                .padding(.bottom, 6)
                if explainer.isReady {
                    Button { asksToRemove = true } label: {
                        row("Borrar el modelo (\(Explainer.size(explainer.isPrepared ? explainer.bytesInUse : explainer.modelBytes)))", "trash")
                    }
                    .confirmationDialog("¿Borrar el modelo?", isPresented: $asksToRemove, titleVisibility: .visible) {
                        Button("Borrar", role: .destructive) { explainer.removeModel() }
                    } message: {
                        Text("Para volver a explicar textos habrá que descargarlo otra vez.")
                    }
                } else {
                    ExplainModelOffer(explainer: explainer)
                        .padding(.vertical, 6)
                }
                NavigationLink { LicencesView(all: GemmaLicences.all, text: GemmaLicences.text) } label: { row("Licencias", "doc.text") }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous).fill(theme.card))
            .overlay(RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous).strokeBorder(theme.hairline, lineWidth: 1))
        }
    }

    private func row(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .foregroundStyle(themes.theme.accentInk)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}
