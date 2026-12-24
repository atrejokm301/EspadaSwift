import SwiftUI
import UniformTypeIdentifiers

/// «Resaltados», in «Módulos»: how much is marked, a file of it to keep or to send, and the way back
/// to one of the copies the app makes by itself.
struct HighlightsCard: View {
    @Environment(StudySession.self) private var session
    @Environment(ThemeManager.self) private var themes

    @State private var days: [Day] = []
    @State private var picksFile = false
    @State private var offer: Offer?
    /// What came of the last thing asked for here.
    @State private var answer: Answer?

    /// A copy to go back to.
    private struct Day: Identifiable {
        let copy: HighlightCopies.Copy
        let missing: (verses: Int, words: Int)
        var id: URL { copy.id }
    }

    /// Marks that are missing here, until the reader says yes: there is no way to take away in one
    /// go what was added in one.
    private struct Offer {
        /// The day of the copy they are from. Nil: from a file.
        var day: Date?
        let marks: HighlightMarks
        let missing: (verses: Int, words: Int)
    }

    private struct Answer: Equatable {
        let text: String
        var isProblem = false
    }

    var body: some View {
        let marks = session.highlightMarks
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(marks.isEmpty ? "No hay nada resaltado" : Self.count(marks.verses.count, marks.words.count))
                    .foregroundStyle(themes.theme.primaryText)
                // An answer takes the place of what stands here, which keeps its room, or the rows
                // would move under the finger. (Under them it was past the screen's edge.)
                ZStack(alignment: .topLeading) {
                    Text(marks.isEmpty ? Self.howToMark : Self.howTheyAreKept)
                        .foregroundStyle(themes.theme.secondaryText)
                        .opacity(answer == nil ? 1 : 0)
                        .accessibilityHidden(answer != nil)
                    if let answer, answer.isProblem {
                        Label(answer.text, systemImage: "exclamationmark.circle")
                    } else if let answer {
                        Text(answer.text)
                    }
                }
                .font(.footnote)
                .foregroundStyle(themes.theme.primaryText)
            }
            .padding(.bottom, 6)

            ShareLink(item: HighlightsFile(marks: marks), preview: SharePreview("Resaltados de Espada")) {
                HighlightsCardRow(title: "Guardar o enviar un archivo…", symbol: "square.and.arrow.up")
            }
            .disabled(marks.isEmpty)

            Button { picksFile = true } label: {
                HighlightsCardRow(title: "Añadir resaltados de un archivo…", symbol: "square.and.arrow.down")
            }
            .confirmationDialog(
                "¿Añadir los resaltados de ese archivo?", isPresented: asks { $0.day == nil }, titleVisibility: .visible, presenting: offer
            ) { offer in
                Button("Añadir") { add(offer) }
            } message: { offer in
                Text(Self.asked(offer.missing))
            }

            if !days.isEmpty {
                Menu {
                    ForEach(days) { day in
                        Button { ask(Offer(day: day.copy.day, marks: day.copy.marks, missing: day.missing)) } label: {
                            Text(Self.name(of: day.copy.day))
                            Text(Self.brings(day.missing))
                        }
                    }
                } label: {
                    HighlightsCardRow(title: "Recuperar de una copia", symbol: "clock.arrow.circlepath", opensList: true)
                }
                .confirmationDialog(
                    "¿Recuperar los resaltados de la copia \(offer?.day.map { Self.named($0) } ?? "")?",
                    isPresented: asks { $0.day != nil }, titleVisibility: .visible, presenting: offer
                ) { offer in
                    Button("Recuperar") { add(offer) }
                } message: { offer in
                    Text(Self.asked(offer.missing))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous).fill(themes.theme.card))
        .overlay(RoundedRectangle(cornerRadius: EspadaShape.panelCorner, style: .continuous).strokeBorder(themes.theme.hairline, lineWidth: 1))
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [.json]) { picked in
            guard let url = try? picked.get() else { return }
            Task { await read(url) }
        }
        // (Right after the app starts there is nowhere to read them from yet.)
        .task(id: session.highlightCopies == nil ? nil : marks) {
            guard let copies = await session.highlightCopies?.all() else { return }
            days = await Task.detached { copies.map { Day(copy: $0, missing: marks.lacks(of: $0.marks)) } }.value
        }
        .onChange(of: answer) { _, now in
            if let now { AccessibilityNotification.Announcement(now.text).post() }
        }
        .onDisappear { answer = nil }
    }

    private func asks(_ about: @escaping (Offer) -> Bool) -> Binding<Bool> {
        Binding { offer.map(about) ?? false } set: { if !$0 { offer = nil } }
    }

    private func read(_ url: URL) async {
        // (One in iCloud may have to come down first.)
        answer = Answer(text: "Leyendo el archivo…")
        // Asked while the file picker is still going away, iOS might never show the question.
        async let pickerIsGone: () = Task.sleep(for: .seconds(0.8))
        do {
            let here = session.highlightMarks
            let (marks, missing) = try await Task.detached {
                let marks = try HighlightMarks.read(from: url)
                return (marks, here.lacks(of: marks))
            }.value
            try await pickerIsGone
            ask(Offer(marks: marks, missing: missing))
        } catch HighlightMarks.FileProblem.notOurs {
            answer = Answer(text: "Ese archivo no tiene resaltados de Espada.", isProblem: true)
        } catch HighlightMarks.FileProblem.newer {
            answer = Answer(text: "Ese archivo es de una versión más nueva de Espada. Actualice la app para poder usarlo.", isProblem: true)
        } catch {
            answer = Answer(text: "No se pudo leer el archivo.", isProblem: true)
        }
    }

    private func ask(_ offer: Offer) {
        let isNew = offer.missing.verses + offer.missing.words > 0
        answer = isNew ? nil : Answer(text: Self.told(offer.missing))
        self.offer = isNew ? offer : nil
    }

    private func add(_ offer: Offer) {
        Task { answer = Answer(text: Self.told(await session.addHighlights(offer.marks))) }
    }

    // MARK: - Words

    static let howToMark = "Para resaltar, mantenga el dedo sobre un versículo en la Biblia."
    static let howTheyAreKept = """
        Espada guarda una copia automática cada día que algo cambia y conserva las \(HighlightCopies.kept) últimas. \
        Para tener sus resaltados en otro lugar, guarde un archivo.
        """

    static func asked(_ missing: (verses: Int, words: Int)) -> String {
        "\(isOne(missing) ? "Se añadirá" : "Se añadirán") \(count(missing.verses, missing.words)). Lo que ya tiene no cambia."
    }

    static func told(_ added: (verses: Int, words: Int)) -> String {
        guard added.verses + added.words > 0 else { return "No falta ninguno. Si alguno tiene ahora otro color, se queda como está." }
        return "\(isOne(added) ? "Se añadió" : "Se añadieron") \(count(added.verses, added.words)). Lo que ya tenía no cambió."
    }

    /// What a day of the list would do.
    static func brings(_ missing: (verses: Int, words: Int)) -> String {
        missing.verses + missing.words == 0 ? "Nada que recuperar" : "Recupera \(count(missing.verses, missing.words))"
    }

    private static func isOne(_ marks: (verses: Int, words: Int)) -> Bool { marks.verses == 1 && marks.words == 0 }

    /// «18 versículos enteros y palabras en 4 versículos».
    static func count(_ verses: Int, _ words: Int) -> String {
        let whole = verses == 1 ? "1 versículo entero" : "\(verses) versículos enteros"
        let some = words == 1 ? "palabras en 1 versículo" : "palabras en \(words) versículos"
        return words == 0 ? whole : verses == 0 ? some : "\(whole) y \(some)"
    }

    /// «de ayer», «del 3 de diciembre».
    static func named(_ day: Date, now: Date = .now) -> String {
        let name = name(of: day, now: now)
        return name.first?.isNumber == true ? "del \(name)" : "de \(name.lowercased())"
    }

    static func name(of day: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        if calendar.isDate(day, inSameDayAs: now) { return "Hoy" }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: before) { return "Ayer" }
        let style = Date.FormatStyle(locale: Locale(identifier: "es")).day().month(.wide)
        return day.formatted(calendar.isDate(day, equalTo: now, toGranularity: .year) ? style : style.year())
    }
}

private struct HighlightsCardRow: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let symbol: String
    var opensList = false

    var body: some View {
        HStack {
            Label(title, systemImage: symbol)
                .foregroundStyle(isEnabled ? themes.theme.accentInk : themes.theme.secondaryText)
            Spacer()
            if opensList {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(themes.theme.secondaryText)
            }
        }
        .opacity(isEnabled ? 1 : 0.6)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// The marks as a file that leaves the app.
struct HighlightsFile: Transferable {
    let marks: HighlightMarks

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { SentTransferredFile(try $0.write()) }
    }

    func write(on date: Date = .now, in folder: URL = .temporaryDirectory) throws -> URL {
        let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        let name = String(format: "Resaltados de Espada %04d-%02d-%02d.json", day.year ?? 0, day.month ?? 0, day.day ?? 0)
        let url = folder.appending(path: name)
        try marks.file(on: date).write(to: url, options: .atomic)
        return url
    }
}
