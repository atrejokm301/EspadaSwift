import Foundation

/// Everything the reader has marked: whole verses and words of them, as it goes out to a file, comes
/// back from one, and is copied by the app itself.
struct HighlightMarks: Equatable, Sendable {
    /// "book:chapter:verse" → `HighlightColor.rawValue`.
    var verses: [String: String] = [:]
    var words: [String: [WordHighlights.Wording]] = [:]

    var isEmpty: Bool { verses.isEmpty && words.isEmpty }

    /// Puts in what `other` has and this lacks. Nothing that is here changes: a verse or a word that
    /// has another colour by now keeps it. Says how many verses got a colour, and in how many some
    /// words did.
    @discardableResult
    mutating func add(_ other: HighlightMarks) -> (verses: Int, words: Int) {
        var added = (verses: 0, words: 0)
        for (verse, color) in other.verses where verses[verse] == nil {
            verses[verse] = color
            added.verses += 1
        }
        for (verse, wordings) in other.words where !wordings.isEmpty {
            let before = words[verse] ?? []
            let now = before.isEmpty ? wordings : wordings.reduce(before) { WordHighlights.adding($1, to: $0) }
            guard now != before else { continue }
            words[verse] = now
            added.words += 1
        }
        return added
    }

    /// How much of `other` is missing here: what `add` would put in.
    func lacks(of other: HighlightMarks) -> (verses: Int, words: Int) {
        var all = self
        return all.add(other)
    }

    // MARK: - As a file

    enum FileProblem: Error { case notOurs, newer }

    private struct File: Codable {
        /// What it is, to tell it from any other file of the kind.
        var espada = Self.kind
        var version = Self.version
        var date: Date
        var verses: [String: String]
        var words: [String: [WordHighlights.Wording]]

        static let kind = "resaltados", version = 1
    }

    /// What every version of the file says of itself.
    private struct Head: Decodable { let espada: String, version: Int }

    func file(on date: Date = .now) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(File(date: date, verses: verses, words: words))
    }

    init(verses: [String: String] = [:], words: [String: [WordHighlights.Wording]] = [:]) {
        self.verses = verses
        self.words = words
    }

    init(file data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let head = try? decoder.decode(Head.self, from: data), head.espada == File.kind else { throw FileProblem.notOurs }
        guard head.version <= File.version else { throw FileProblem.newer }
        guard let file = try? decoder.decode(File.self, from: data) else { throw FileProblem.notOurs }
        // Only what a page can draw: it is drawn from these each time the reader comes by. (So a colour
        // more needs a new `File.version`, or an older app would leave its marks out without a word.)
        verses = file.verses.filter { Self.isVerse($0.key) && HighlightColor(rawValue: $0.value) != nil }
        words = file.words.filter { Self.isVerse($0.key) }.compactMapValues { wordings in
            // (More than anybody marks: a verse in fifty Bibles, the longest there is in sixteen.)
            var texts: Set<String> = [], room = 50_000
            let sound = wordings.filter(\.isSound).prefix(500).prefix { wording in
                if texts.insert(wording.text).inserted { room -= wording.length }
                return room >= 0 && texts.count <= 50
            }
            return sound.isEmpty ? nil : Array(sound)
        }
    }

    /// From wherever the reader keeps it. One in iCloud may have to come down first.
    static func read(from url: URL) throws -> HighlightMarks {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var read: Result<HighlightMarks, Error> = .failure(CocoaError(.fileReadUnknown))
        var problem: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, error: &problem) { place in
            read = Result {
                // A verse marked whole takes some twenty bytes, one with words some hundreds: anything
                // this large is something else.
                guard try place.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 < 20_000_000 else { throw FileProblem.notOurs }
                return try HighlightMarks(file: Data(contentsOf: place))
            }
        }
        if let problem { throw problem }
        return try read.get()
    }

    /// "43:3:16", and nothing a file written by hand may have in its place.
    private static func isVerse(_ key: String) -> Bool {
        let numbers = key.split(separator: ":", omittingEmptySubsequences: false)
        return numbers.count == 3 && numbers.allSatisfy { UInt16($0).map(String.init) == String($0) }
    }
}

/// The copies the app makes by itself, one for each day on which the marks changed. It holds all that
/// was marked at any time of that day, so what was taken away by mistake is still in it.
actor HighlightCopies {
    struct Copy: Identifiable, Equatable, Sendable {
        let url: URL
        let day: Date
        let marks: HighlightMarks
        var id: URL { url }
    }

    /// How many days are kept.
    static let kept = 14

    private let folder: URL
    private let calendar = Calendar(identifier: .gregorian)

    init(folder: URL = .applicationSupportDirectory.appending(path: "EspadaSwift/Resaltados")) {
        self.folder = folder
    }

    /// Newest first. One that cannot be read is left out, and left where it is.
    func all() -> [Copy] {
        urls().compactMap { url in
            guard let day = day(of: url), let data = try? Data(contentsOf: url),
                  let marks = try? HighlightMarks(file: data) else { return nil }
            return Copy(url: url, day: day, marks: marks)
        }
    }

    /// Copies the marks, unless the newest copy has them all.
    func keep(_ marks: HighlightMarks, on date: Date = .now) throws {
        let today = url(for: date), copies = all()
        // Damaged, or from a later version of the app: what only that one has is not written over.
        if FileManager.default.fileExists(atPath: today.path), !copies.contains(where: { $0.url.lastPathComponent == today.lastPathComponent }) {
            let aside = "\(today.lastPathComponent).\(Int(Date.now.timeIntervalSince1970 * 1000)).ilegible"
            try FileManager.default.moveItem(at: today, to: folder.appending(path: aside))
        }
        var copy = marks
        if let newest = copies.first {
            copy.add(newest.marks)
            if copy == newest.marks { return }
            // Yesterday's keeps what was taken away yesterday; today's starts from what there is.
            copy = marks
        }
        // (Today's is not always the newest: the clock was wrong once. By its name: on a phone a folder
        // lists its files under another path than its own.)
        if let before = copies.first(where: { $0.url.lastPathComponent == today.lastPathComponent }) { copy.add(before.marks) }
        guard !copy.isEmpty else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try copy.file(on: date).write(to: today, options: .atomic)
        for old in urls().dropFirst(Self.kept) { try? FileManager.default.removeItem(at: old) }
    }

    /// Newest first: their names are their days.
    private func urls() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { day(of: $0) != nil }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private func url(for date: Date) -> URL {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return folder.appending(path: String(format: "%04d-%02d-%02d.json", day.year ?? 0, day.month ?? 0, day.day ?? 0))
    }

    private func day(of url: URL) -> Date? {
        guard url.pathExtension == "json" else { return nil }
        let numbers = url.deletingPathExtension().lastPathComponent.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2]))
    }
}
