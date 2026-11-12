import Foundation
import Observation

/// State of a topic index beside an article pane (Diccionario, Léxico): the built index of the
/// active module and the topic opened from it. Opening a topic never touches the study session,
/// so «Volver» brings back exactly what the tap showed.
@MainActor
@Observable
final class TopicIndexBrowser {
    struct Browsed: Equatable {
        let row: DictionaryTopicIndex.Row
        var entry: DictEntry?
        var loaded = false
    }

    /// "dictionary" (Dictionary table first) or "lexicon" (Lexicon table first).
    let prefer: String
    private(set) var index: DictionaryTopicIndex?
    private(set) var indexPath: String?
    private(set) var error: String?
    /// Léxico: «Griego» / «Hebreo» runs; Diccionario: none (one «Índice · N temas» section).
    private(set) var sections: [TopicIndexSection] = []
    var browsed: Browsed?

    @ObservationIgnored private var requestedPath: String?
    @ObservationIgnored private var openTask: Task<Void, Never>?

    init(prefer: String) {
        self.prefer = prefer
    }

    /// The index when it belongs to `path` (never a previous module's).
    func index(for path: String?) -> DictionaryTopicIndex? {
        guard let path, indexPath == path else { return nil }
        return index
    }

    func load(path: String?) async {
        requestedPath = path
        guard let path else {
            index = nil
            indexPath = nil
            sections = []
            error = nil
            return
        }
        if indexPath != path {
            index = nil
            indexPath = nil
            sections = []
        }
        error = nil
        do {
            let idx = try await TopicIndexStore.shared.index(path: path, prefer: prefer)
            let secs = prefer == "lexicon"
                ? await Task.detached(priority: .userInitiated) { TopicIndexSection.strongSections(idx) }.value
                : []
            guard requestedPath == path else { return } // the module changed meanwhile
            index = idx
            indexPath = path
            sections = secs
        } catch {
            guard requestedPath == path else { return }
            self.error = "Formato de módulo no compatible."
        }
    }

    /// Open exactly this topic (by row, never by a new search). A held ↑/↓ key replaces the
    /// fetch in flight and waits a moment, so only the topic it stops on is read.
    func open(_ row: DictionaryTopicIndex.Row, path: String?, store: ModuleStore, settle: Bool = false) {
        guard let path else { return }
        browsed = Browsed(row: row)
        openTask?.cancel()
        let prefer = self.prefer
        openTask = Task { @MainActor [weak self] in
            if settle {
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard !Task.isCancelled else { return }
            let entry = try? await store.topicEntryAsync(modulePath: path, rowid: row.rowid, prefer: prefer)
            guard let self, !Task.isCancelled, self.browsed?.row == row, self.indexPath == path else { return }
            self.browsed = Browsed(row: row, entry: entry, loaded: true)
        }
    }

    /// ↑/↓: the previous / next topic from the open one, else from where `query` is or would
    /// go (↓ from a marker opens the topic right after it). Past either end nothing happens.
    func step(_ delta: Int, query: String, path: String?, store: ModuleStore) {
        guard let idx = index(for: path), idx.count > 0 else { return }
        let current: Int
        if let open = browsed?.row.pos {
            current = open
        } else if let f = idx.position(of: query) {
            current = f.exact ? f.pos : f.pos - (delta > 0 ? 1 : 0)
        } else {
            current = -1
        }
        let target = current + delta
        guard target >= 0, target < idx.count else { return }
        open(idx.rows[target], path: path, store: store, settle: true)
    }

    /// Back to the tap's own view.
    func close() {
        openTask?.cancel()
        openTask = nil
        browsed = nil
    }
}

/// Lazy previews for lexicon index rows: a row asks when it appears and forgets when it leaves,
/// so a fast scroll over 14 000 entries only decodes the rows it stops on (in batches of up to
/// 48, with its own connection — never the module IO queue that word taps use).
@MainActor
@Observable
final class TopicPreviewLoader {
    private(set) var previews: [Int64: TopicPreview] = [:]

    @ObservationIgnored private var pending: Set<Int64> = []
    @ObservationIgnored private var flushTask: Task<Void, Never>?
    @ObservationIgnored private var path: String?
    @ObservationIgnored private let prefer: String
    private let batch = 48
    private let keep = 4000

    init(prefer: String = "lexicon") {
        self.prefer = prefer
    }

    /// Switch modules (previews of another module are dropped).
    func use(path: String?) {
        guard path != self.path else { return }
        self.path = path
        previews = [:]
        pending = []
        flushTask?.cancel()
        flushTask = nil
    }

    func preview(_ rowid: Int64) -> TopicPreview? {
        previews[rowid]
    }

    func request(_ rowid: Int64) {
        guard path != nil, previews[rowid] == nil else { return }
        pending.insert(rowid)
        scheduleFlush(after: .milliseconds(40))
    }

    func cancel(_ rowid: Int64) {
        pending.remove(rowid)
    }

    private func scheduleFlush(after delay: Duration) {
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    private func flush() async {
        flushTask = nil
        guard let path, !pending.isEmpty else { return }
        let ids = Array(pending.prefix(batch))
        pending.subtract(ids)
        let prefer = self.prefer
        let got: [Int64: TopicPreview] = await Task.detached(priority: .userInitiated) {
            guard let db = try? ModuleDatabase(path: path) else { return [:] }
            return (try? db.topicPreviews(rowids: ids, prefer: prefer)) ?? [:]
        }.value
        guard path == self.path else { return }
        if previews.count > keep {
            previews.removeAll(keepingCapacity: true)
        }
        previews.merge(got) { old, _ in old }
        if !pending.isEmpty {
            scheduleFlush(after: .zero)
        }
    }
}
