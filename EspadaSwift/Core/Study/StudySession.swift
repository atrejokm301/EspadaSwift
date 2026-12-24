import Foundation
import Observation
import SwiftUI

/// Shared study state: location + word/Strong selection drives all four resource tabs.
@Observable
final class StudySession {
    // Location
    var book: Int = 43
    var chapter: Int = 3
    var verse: Int = 16

    // Selection
    var selectedWord: String? {
        // (Cleaned, or with its accents, it is the same one.)
        didSet { if !Self.isSame(oldValue, selectedWord ?? "") { wordSource = .spanish } }
    }
    /// Which words of a dictionary it may be. It stays what it is when another Bible is opened.
    private(set) var wordSource = WordSource.spanish {
        didSet { defaults.set(wordSource.rawValue, forKey: Keys.wordSource) }
    }
    var strongCode: String?
    /// The word and the number belong together, but for one that was looked up by itself since: a word
    /// typed in Diccionario (Léxico stays on its number), or a number typed, or opened from an entry
    /// (Diccionario stays on its word). Which of them that was.
    private(set) var alone: StudyPart? {
        didSet { defaults.set(alone?.rawValue, forKey: Keys.alone) }
    }

    enum StudyPart: String { case word, number }

    /// Of a Bible or an entry, in Spanish; of a Bible in English; or typed, in either, and perhaps without its accents.
    enum WordSource: String { case spanish, english, typed }

    /// The word studied came with the number that was looked up: the next number brings its own.
    @ObservationIgnored private var wordCameWithNumber = false {
        didSet { defaults.set(wordCameWithNumber, forKey: Keys.wordCameWithNumber) }
    }

    /// Hits from interlinear Strong’s resolve (Greek/Hebrew + translit).
    var strongHits: [StrongHit] = []
    /// User-facing note when resolve fails or needs an interlinear module.
    var strongResolveNote: String?
    /// True while background interlinear resolve is in flight.
    var isResolvingStrongs = false
    /// Léxico search-field text (Windows parity).
    /// **Always a Strong code (H/G) when known** — never auto-filled with the Spanish surface
    /// form from a verse tap. Spanish belongs on the word card only.
    var lexiconQueryField: String = ""
    var selectionSource: SelectionSource = .navigation

    // Active modules (paths) — one per type
    /// Reading Bible shown in the Biblia tab (prefer plain RV1960 — never forced to iRV).
    var activeBiblePath: String?
    var activeCommentaryPath: String?
    var activeDictionaryPath: String?
    var activeLexiconPath: String?

    /// Silent Strong-map module (e.g. iRV 1960+). Used only as a lookup table for
    /// Spanish word → G/H + Greek/Hebrew while the user **keeps reading** RV1960.
    /// Never opened as the main reading Bible unless the user picks it themselves.
    var activeInterlinearPath: String?
    var interlinearMapLabel: String?

    /// Plain Spanish Bible (RV1960 as-is) when the reading Bible is interlinear.
    /// Used by the **lexicon** tab for clean Spanish context — not dual-Bible UI.
    var companionSpanishBiblePath: String?
    /// verse number → plain Spanish text for the current chapter (from companion)
    var companionVerseSpanish: [Int: String] = [:]
    var companionBibleLabel: String?

    /// Last 10 distinct book/chapter/verse locations (most recent first).
    var recentVerses: [RecentVerse] = []
    /// Active cross-reference module path (TSK-style commentary), separate from study commentary.
    var activeCrossReferencePath: String?
    var crossReferenceEntries: [StudyEntry] = []
    var crossReferenceError: String?
    var isLoadingCrossReferences = false

    // Commentary scopes — verse + chapter on by default so word/verse/chapter study
    // surfaces more of the module (book remains opt-in; can be huge).
    var commentaryVerseScope = true
    var commentaryChapterScope = true
    var commentaryBookScope = false

    // Navigation focus after tap
    var focusedTab: AppTab = .bible
    var focusToken = UUID()
    // Note: focusedTab is mutated from HighlightSheet / word taps

    // Loaded content
    var chapterVerses: [VerseRow] = []
    /// Tokens only for the currently selected verse (performance).
    var selectedVerseTokens: [VerseToken] = []
    /// The word or Strong number last tapped in a verse: the reader keeps it marked there.
    private var studiedToken: StudiedToken?

    private struct StudiedToken {
        let book: Int
        let chapter: Int
        let id: VerseToken.ID
        /// For a tapped number: the word it stands for there, empty where the verse has none for
        /// it («•»). nil for a tapped word.
        var ownWord: String?
    }

    /// Whether this is the tapped word the study tabs are showing (not a searched one).
    func isStudied(_ token: VerseToken) -> Bool {
        guard selectionSource != .search, selectedWord != nil || strongCode != nil, let studiedToken else { return false }
        return studiedToken.id == token.id && studiedToken.book == book && studiedToken.chapter == chapter
    }

    /// For a word studied that has no Strong number: what it is, and whose entry opens for it.
    /// (A number tapped where the verse has no Spanish for it comes without a word.)
    var wordLink: WordLink? {
        guard let studiedLink, studiedLink.code == strongCode, studiedLink.link.word.isEmpty || isStudying(studiedLink.link.word) else { return nil }
        return studiedLink.link
    }

    /// The word that goes with the number in Léxico: of one looked up by itself, what the verse has for it,
    /// or else the lexicon.
    var wordOfNumber: String? {
        alone == nil ? selectedWord : strongHits.map(\.spanish).first(where: StrongResolve.isPlausibleSpanishGloss)
    }

    /// What the cards call the word they show.
    func label(ofWord word: String?) -> String {
        let language = if let word, HebrewText.isHebrew(word) { "HEBREO" }
            else if let word, ScriptText.isPrimarilyHebrewOrGreek(word) { "GRIEGO" }
            // (That of a number looked up by itself is the interlinear's.)
            else if wordSource == .english, alone != .number || word == selectedWord { "INGLÉS" }
            else { "ESPAÑOL" }
        return "PALABRA EN \(language)"
    }

    /// What was looked up last, for the line on top and for Comentario: both, where they belong together.
    var lookedUp: (word: String?, number: String?) {
        alone == .word ? (selectedWord, nil) : (wordOfNumber, lexiconStrongForSearchBar)
    }

    /// What the entries in Diccionario are for. (Those of Vine are found by the number.)
    var dictionaryStudy: (word: String?, number: String?) {
        let areByNumber = dictionaryResults.first.flatMap { TaggedTwin.normalize($0.topic) } != nil
        return areByNumber
            ? (wordLink?.phrase ?? wordOfNumber, lexiconStrongForSearchBar)
            : (selectedWord, alone == nil ? lexiconStrongForSearchBar : nil)
    }

    /// The word in the search field there. (In Vine a number looked up by itself opens another entry than that of the word before.)
    var dictionaryWord: String? { alone == .number ? dictionaryStudy.word : selectedWord }

    /// What the word studied is a form of, where a dictionary has another one that is written like it: «venir», for a «vino» that is no wine.
    var dictionaryLemma: String? {
        wordSource == .spanish ? selectedWord.flatMap { DictionarySearch.lemma(of: $0, numbers: numbersOfWord) } : nil
    }

    /// Whether a number is one of those of the word studied.
    private func isOfTheWord(_ code: String) -> Bool {
        alone == nil && ([strongCode].compactMap { $0 } + strongHits.map(\.strong)).contains { StrongNormalizer.normalize($0) == code }
    }

    /// (The dictionary takes a quotation mark off the word it looks for: «Come», of "'Come".)
    private func isStudying(_ word: String) -> Bool { Self.isSame(selectedWord, word) }

    private static func isSame(_ studied: String?, _ word: String) -> Bool {
        studied.map { $0 == word || StrongResolve.normalizeLemma($0) == StrongResolve.normalizeLemma(word) } ?? false
    }

    /// The word last tapped, if it has none, with the number that opened. (Whatever is studied
    /// next, by whichever way, has another word or another number.)
    private var studiedLink: StudiedLink? {
        didSet { defaults.set(studiedLink.flatMap { try? JSONEncoder().encode($0) }, forKey: Keys.wordLink) }
    }

    private struct StudiedLink: Codable {
        var link: WordLink
        var code: String?
    }

    var isLoadingChapter = false
    var chapterError: String?

    var dictionaryResults: [DictEntry] = []
    var dictionaryError: String?
    var isLoadingDictionary = false

    var lexiconEntry: DictEntry?
    var lexiconError: String?
    var isLoadingLexicon = false
    var lexiconNeedsStrongsBible = false

    var commentaryEntries: [StudyEntry] = []
    var commentaryError: String?
    var isLoadingCommentary = false

    /// path → has content for current context (dropdown badges)
    var commentaryAvailability: [String: Bool] = [:]
    var dictionaryAvailability: [String: Bool] = [:]
    var lexiconAvailability: [String: Bool] = [:]
    var isProbingAvailability = false

    /// "book:chapter:verse" → HighlightColor.rawValue
    var highlights: [String: String] = [:]
    /// "book:chapter:verse" → the words of the verse marked on their own.
    private var wordHighlights: [String: [WordHighlights.Wording]] = [:]
    /// Where the marks are copied; nowhere until the app has started.
    private(set) var highlightCopies: HighlightCopies?
    @ObservationIgnored private var highlightCopying: Task<Void, Never>?
    @ObservationIgnored private var marksWereUnreadable = false

    /// Popup from tapping a Strong / Bible ref inside study text.
    var activePeek: StudyPeek?

    // Module store reference
    weak var store: ModuleStore?
    /// The numbers of the Bibles that have none.
    @ObservationIgnored var wordNumbers = WordNumbersStore.shared

    /// Saved module filenames (stable across re-import / path changes)
    private var savedBibleFile: String?
    private var savedCommentaryFile: String?
    private var savedDictionaryFile: String?
    private var savedLexiconFile: String?
    private var savedCrossReferenceFile: String?
    private var savedInterlinearFile: String?

    /// Cancels in-flight study reloads so rapid taps cannot race.
    private var studyLoadTask: Task<Void, Never>?
    /// The panes being read again for the word already studied (`reloadStudiedWord`).
    private var studiedWordReload: Task<Void, Never>?
    /// Generation token so a cancelled study task never clears a newer load’s flags.
    private var studyLoadGeneration: UInt64 = 0
    /// Cancels neighbor prefetch when the user jumps again quickly.
    private var prefetchTask: Task<Void, Never>?
    /// Cancels chapter/commentary cascade on rapid navigation or version switch.
    private var navigationTask: Task<Void, Never>?
    /// The commentary of the verse being read aloud (`followReading`).
    private var readingTask: Task<Void, Never>?
    /// Debounced green-dot probes (never block reading).
    private var availabilityTask: Task<Void, Never>?
    /// What each badge map was last probed for, whole (place or query, and the modules).
    /// Dictionaries and lexicons are probed for the word alone: a verse tap that keeps the word
    /// leaves their maps as they are (it re-probed 169 of Kevin's modules each time; the 76
    /// commentaries depend on the verse).
    private var probedAvailability: (commentary: AvailabilityKey?, dictionary: AvailabilityKey?, lexicon: AvailabilityKey?) = (nil, nil, nil)

    /// One badge map's question: the place (commentaries) or query (dictionaries, lexicons),
    /// the modules asked, and the catalog they came from (`ModuleStore.catalogGeneration`: a
    /// module replaced under the same name keeps its path).
    struct AvailabilityKey: Equatable {
        let subject: String
        let paths: [String]
        let catalog: Int
    }

    /// The three questions behind the badges. Pure, so the rules can be tested: the
    /// commentaries' depends on the verse, the dictionaries' on the Spanish words and their numbers, the
    /// lexicons' on the Strong code (or the word when there is none).
    static func availabilityKeys(
        book: Int, chapter: Int, verse: Int,
        words: [String], number: String? = nil, codes: [String] = [], lexiconQuery: String,
        commentaries: [String], dictionaries: [String], lexicons: [String],
        catalog: Int
    ) -> (commentary: AvailabilityKey, dictionary: AvailabilityKey, lexicon: AvailabilityKey) {
        (
            AvailabilityKey(subject: "\(book):\(chapter):\(verse)", paths: commentaries, catalog: catalog),
            AvailabilityKey(subject: (words + ["|", number ?? "|"] + codes).joined(separator: "|"), paths: dictionaries, catalog: catalog),
            AvailabilityKey(subject: lexiconQuery, paths: lexicons, catalog: catalog)
        )
    }
    /// Dedupes concurrent reloads of the same chapter (BibleView.task + setActiveModule).
    private var loadingChapterKey: String?
    /// `path|book|chapter` of the verses in `chapterVerses` (nil when there are none).
    /// The book spread keys its pages to it: during a chapter turn `book` and `chapter`
    /// already name the next chapter while the verses on screen are still the last one's.
    private(set) var lastPresentedChapterKey: String?
    /// Dedupes commentary reloads (session nav + CommentaryView.task).
    private var lastCommentaryKey: String?
    /// What `dictionaryResults` and `lexiconEntry` answer. Asked for the same again, as every other
    /// verse does, they stay as they are, and a long article where it was being read.
    @ObservationIgnored private var lastDictionaryKey: [String]?
    @ObservationIgnored private var lastLexiconKey: [String]?

    /// Per-module last positions / queries (survives module switching).
    private var moduleMemory = ModulePositionMemory.load()

    private let defaults: UserDefaults
    private enum Keys {
        static let book = "espada.book"
        static let chapter = "espada.chapter"
        static let verse = "espada.verse"
        static let bible = "espada.bible"
        static let commentary = "espada.commentary"
        static let dictionary = "espada.dictionary"
        static let lexicon = "espada.lexicon"
        static let bibleFile = "espada.bible.filename"
        static let commentaryFile = "espada.commentary.filename"
        static let dictionaryFile = "espada.dictionary.filename"
        static let lexiconFile = "espada.lexicon.filename"
        static let selectedWord = "espada.selectedWord"
        static let strongCode = "espada.strongCode"
        static let wordLink = "espada.wordLink"
        static let alone = "espada.lookedUpAlone"
        static let wordSource = "espada.wordSource"
        static let wordCameWithNumber = "espada.wordCameWithNumber"
        static let wordTapped = "espada.wordTapped"
        static let highlights = "espada.highlights"
        static let wordHighlights = "espada.wordHighlights"
        static let companionSpanish = "espada.companionSpanishBible"
        static let companionSpanishFile = "espada.companionSpanishBible.filename"
        static let interlinear = "espada.interlinearMap"
        static let interlinearFile = "espada.interlinearMap.filename"
        static let recentVerses = "espada.recentVerses"
        static let crossReference = "espada.crossReference"
        static let crossReferenceFile = "espada.crossReference.filename"
        /// One-shot migration: stop forcing iRV as the reading Bible.
        static let migratedPlainReading = "espada.migratedPlainReadingBible.v2"
    }

    private var savedCompanionSpanishFile: String?

    /// Cap for the recent-verses menu (matches Espada Mobile).
    static let recentVersesLimit = 10

    /// `defaults`: where the place and the word studied are kept. Tests have their own.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        book = defaults.object(forKey: Keys.book) as? Int ?? 43
        chapter = defaults.object(forKey: Keys.chapter) as? Int ?? 3
        verse = defaults.object(forKey: Keys.verse) as? Int ?? 16
        activeBiblePath = defaults.string(forKey: Keys.bible)
        activeCommentaryPath = defaults.string(forKey: Keys.commentary)
        activeDictionaryPath = defaults.string(forKey: Keys.dictionary)
        activeLexiconPath = defaults.string(forKey: Keys.lexicon)
        activeCrossReferencePath = defaults.string(forKey: Keys.crossReference)
        savedBibleFile = defaults.string(forKey: Keys.bibleFile)
        savedCommentaryFile = defaults.string(forKey: Keys.commentaryFile)
        savedDictionaryFile = defaults.string(forKey: Keys.dictionaryFile)
        savedLexiconFile = defaults.string(forKey: Keys.lexiconFile)
        savedCrossReferenceFile = defaults.string(forKey: Keys.crossReferenceFile)
        let source = defaults.string(forKey: Keys.wordSource).flatMap(WordSource.init) ?? .spanish
        selectedWord = defaults.string(forKey: Keys.selectedWord)
        wordSource = source
        strongCode = defaults.string(forKey: Keys.strongCode)
        alone = defaults.string(forKey: Keys.alone).flatMap(StudyPart.init)
        wordCameWithNumber = defaults.bool(forKey: Keys.wordCameWithNumber)
        dictionaryBridge = defaults.data(forKey: Keys.wordTapped).flatMap { try? JSONDecoder().decode(DictionaryBridgeInput.self, from: $0) }
        dictionaryBridge?.tap = 0
        studiedLink = defaults.data(forKey: Keys.wordLink).flatMap { try? JSONDecoder().decode(StudiedLink.self, from: $0) }
        companionSpanishBiblePath = defaults.string(forKey: Keys.companionSpanish)
        savedCompanionSpanishFile = defaults.string(forKey: Keys.companionSpanishFile)
        activeInterlinearPath = defaults.string(forKey: Keys.interlinear)
        savedInterlinearFile = defaults.string(forKey: Keys.interlinearFile)
        highlights = savedMarks(Keys.highlights) ?? [:]
        wordHighlights = savedMarks(Keys.wordHighlights) ?? [:]
        if let data = defaults.data(forKey: Keys.recentVerses),
           let list = try? JSONDecoder().decode([RecentVerse].self, from: data) {
            recentVerses = Array(list.prefix(Self.recentVersesLimit))
        }
        // Seed dictionary/lexicon query memory only (BCV is global, not per-module)
        rememberCurrentDictionaryQuery()
        rememberCurrentLexiconQuery()
        // Seed history with the restored location so the menu is never empty on first open
        trackRecentVerse(book: book, chapter: chapter, verse: verse)
    }

    /// True when a plain Spanish companion is wired for lexicon context (not for dual Bible UI).
    var isCompanionSpanishActive: Bool {
        guard let c = companionSpanishBiblePath, !c.isEmpty else { return false }
        guard let active = activeBiblePath, active != c else { return false }
        return isStudyBible(path: active)
    }

    private func isStudyBible(path: String) -> Bool {
        let name = ((path as NSString).lastPathComponent + path).lowercased()
        return name.contains("interlineal") || name.contains("interlinear")
            || name.contains("irv") || name.contains("strong")
            || name.contains("con_strong") || name.contains("+")
    }

    private func isPlainRV1960(_ mod: ModuleInfo) -> Bool {
        let hay = (mod.title + " " + mod.abbreviation + " " + mod.filename).lowercased()
        let looksRV = hay.contains("rv1960") || hay.contains("rv 1960")
            || (hay.contains("reina") && hay.contains("1960") && hay.contains("valera"))
        let isInter = hay.contains("interlineal") || hay.contains("interlinear") || hay.contains("irv")
        let isStrongHeavy = hay.contains("con_strong") || hay.contains("con strong")
            || hay.contains("with_strong") || hay.contains("+")
        // Plain “as is” RV1960 — not interlinear, not Strong-tagged edition
        return looksRV && !isInter && !isStrongHeavy && !mod.hasStrongs
    }

    private func isInterlinearOrStrongRV(_ mod: ModuleInfo) -> Bool {
        let hay = (mod.title + " " + mod.abbreviation + " " + mod.filename).lowercased()
        if hay.contains("interlineal") || hay.contains("irv") { return true }
        if (hay.contains("rv1960") || hay.contains("1960")) && (mod.hasStrongs || hay.contains("strong")) {
            return true
        }
        return mod.hasStrongs && (hay.contains("strong") || hay.contains("interlineal"))
    }

    // MARK: - Per-module memory

    /// Spanish + Strong + verse context for the lexicon (RV1960 / interlinear).
    var lexiconStudyContext: LexiconStudyContext {
        buildLexiconStudyContext()
    }

    /// Canonical Strong code for the Léxico bar, or nil if not yet resolved.
    var lexiconStrongForSearchBar: String? {
        if let s = strongCode, StrongNormalizer.looksLikeStrong(s) {
            return StrongNormalizer.normalize(s)
        }
        if let hit = strongHits.first(where: { StrongNormalizer.looksLikeStrong($0.strong) }) {
            return StrongNormalizer.normalize(hit.strong)
        }
        if StrongNormalizer.looksLikeStrong(lexiconQueryField) {
            return StrongNormalizer.normalize(lexiconQueryField)
        }
        return nil
    }

    /// Push Strong into the Léxico search field. Never call this with Spanish.
    func setLexiconSearchToStrong(_ code: String) {
        guard let norm = StrongResolve.normalizeStrong(code)
                ?? (StrongNormalizer.looksLikeStrong(code) ? StrongNormalizer.normalize(code) : nil)
        else { return }
        lexiconQueryField = norm
        if strongCode == nil || StrongNormalizer.normalize(strongCode ?? "") != norm {
            strongCode = norm
        }
    }

    var passagePickerTestamentOT: Bool {
        moduleMemory.passagePickerTestament != "nt"
    }

    func rememberPassagePicker(testamentIsOT: Bool, book: Int) {
        moduleMemory.passagePickerTestament = testamentIsOT ? "ot" : "nt"
        moduleMemory.passagePickerBook = book
        moduleMemory.save(to: defaults)
    }

    private func memoryKey(for path: String?) -> String? {
        ModulePositionMemory.fileKey(path: path)
    }

    /// True when the user is mid-study (word and/or Strong). Module switches must NOT
    /// replace this with another module’s old remembered query.
    private var hasActiveStudyFocus: Bool {
        if let s = strongCode, StrongNormalizer.looksLikeStrong(s) { return true }
        if let w = selectedWord, StrongResolve.isPlausibleSpanishGloss(w) { return true }
        if StrongNormalizer.looksLikeStrong(lexiconQueryField) { return true }
        return false
    }

    private func rememberCurrentDictionaryQuery() {
        guard let key = memoryKey(for: activeDictionaryPath),
              let q = selectedWord, !q.isEmpty else { return }
        moduleMemory.dictionaryQueries[key] = .init(query: q, companion: alone == nil ? strongCode : nil, source: wordSource.rawValue)
        moduleMemory.save(to: defaults)
    }

    private func rememberCurrentLexiconQuery() {
        guard let key = memoryKey(for: activeLexiconPath) else { return }
        // Persist Strong as the query when known — never Spanish as the lexicon key
        let q = lexiconStrongForSearchBar ?? strongCode
        guard let q, !q.isEmpty else { return }
        moduleMemory.lexiconQueries[key] = .init(query: q, companion: wordOfNumber)
        moduleMemory.save(to: defaults)
    }

    /// Remember the **current** study query onto a module key (so future cold opens match).
    private func stampStudyQuery(ontoLexiconPath path: String?) {
        guard let key = memoryKey(for: path) else { return }
        let q = lexiconStrongForSearchBar ?? strongCode
        guard let q, !q.isEmpty else { return }
        moduleMemory.lexiconQueries[key] = .init(query: q, companion: wordOfNumber)
        moduleMemory.save(to: defaults)
    }

    private func stampStudyQuery(ontoDictionaryPath path: String?) {
        guard let key = memoryKey(for: path),
              let q = selectedWord, StrongResolve.isPlausibleSpanishGloss(q) else { return }
        moduleMemory.dictionaryQueries[key] = .init(query: q, companion: alone == nil ? strongCode : nil, source: wordSource.rawValue)
        moduleMemory.save(to: defaults)
    }

    private func restoreDictionaryQuery(for path: String?) {
        guard let key = memoryKey(for: path),
              let state = moduleMemory.dictionaryQueries[key],
              !state.query.isEmpty else { return }
        selectedWord = state.query
        wordSource = state.source.flatMap(WordSource.init) ?? .spanish
        if let c = state.companion, !c.isEmpty { strongCode = c }
    }

    private func restoreLexiconQuery(for path: String?) {
        guard let key = memoryKey(for: path),
              let state = moduleMemory.lexiconQueries[key],
              !state.query.isEmpty else { return }
        if StrongNormalizer.looksLikeStrong(state.query) {
            let code = StrongNormalizer.normalize(state.query)
            strongCode = code
            lexiconQueryField = code
            if let c = state.companion, !c.isEmpty { selectedWord = c }
        } else if let c = state.companion, StrongNormalizer.looksLikeStrong(c) {
            // Legacy: query was Spanish, companion was Strong
            let code = StrongNormalizer.normalize(c)
            strongCode = code
            lexiconQueryField = code
            selectedWord = state.query
        } else {
            // Legacy Spanish-only memory — do not put Spanish in the search bar
            selectedWord = state.query
            lexiconQueryField = ""
        }
    }

    private func buildLexiconStudyContext() -> LexiconStudyContext {
        let strong = strongCode
        var related: [String] = []
        var originals: [String] = []

        if let strong {
            let target = Set(StrongNormalizer.candidates(strong))
            for tok in selectedVerseTokens where tok.kind == .word && !tok.numberIsGuessed {
                let match = tok.strongCodes.contains { sc in
                    !Set(StrongNormalizer.candidates(sc)).isDisjoint(with: target)
                }
                if match {
                    let w = tok.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard StrongResolve.isPlausibleSpanishGloss(w) else { continue }
                    if !related.contains(where: { $0.caseInsensitiveCompare(w) == .orderedSame }) {
                        related.append(w)
                    }
                }
            }
        }

        // Prefer real Spanish (user tap / blu / lexicon gloss), never morphology noise
        related = related.filter { StrongResolve.isPlausibleSpanishGloss($0) }
        // Only words the reader sees in the verse: a tagged Bible's grammar codes are tokens
        // too, and «NNSN» was listed as a Spanish word.
        if let row = chapterVerses.first(where: { $0.verse == verse }), ESwordText.hasReaderMarks(row.body) {
            let runs = ESwordText.readingRuns(from: row.body, rtfCell: row.bodyIsRTF)
            let shown = Set(VerseWordMap.words(in: VerseWordMap.text(of: runs)).map { $0.text.lowercased() })
            if !shown.isEmpty { related = related.filter { shown.contains($0.lowercased()) } }
        }
        let hitSpanish = strongHits
            .map(\.spanish)
            .first(where: { StrongResolve.isPlausibleSpanishGloss($0) })
        // Lexicon article RV1960 glosses (when interlinear blu is • or missing).
        // Publisher-marked glosses win; plain-text scraping is the fallback.
        let lexiconGlosses: [String] = {
            guard let entry = lexiconEntry else { return [] }
            if !entry.glosses.isEmpty { return entry.glosses }
            guard !entry.plain.isEmpty else { return [] }
            return StrongResolve.extractSpanishGlossesFromLexiconPlain(entry.plain)
        }()
        // (A tapped number without a word there is not named by its other places in the verse.)
        let elsewhere = tappedNumberWord?.isEmpty == true ? nil : related.first
        var spanish = QueryNormalizer.preferredSpanishHeadword(
            [wordOfNumber, hitSpanish, elsewhere, lexiconGlosses.first].compactMap { $0 }
                // (The word tapped in a Bible in Hebrew or Greek is not the Spanish for it.)
                .filter { StrongResolve.isPlausibleSpanishGloss($0) && !ScriptText.isPrimarilyHebrewOrGreek($0) }
        )
        if let s = spanish {
            related.removeAll { $0.caseInsensitiveCompare(s) == .orderedSame }
            // The dictionary's words for a number the verse leaves without Spanish (H853, which
            // Spanish has no word for) are not in the verse.
            let text = chapterVerses.first(where: { $0.verse == verse })?.plain ?? ""
            // (Nor is one without a number another word with the number of the one it goes with.)
            let isItsOwn = wordLink.map { $0.kind == .misprinted } ?? true
            if isItsOwn, text.isEmpty || text.localizedCaseInsensitiveContains(s) { related.insert(s, at: 0) }
        }
        // Lexicon glosses are NOT "the same Strong in this verse" — they are the
        // dictionary's own RV1960 rendering list and now have their own row in the UI.
        // Keeping them out of `related` stops the two lists showing the same words.

        // Prefer plain RV1960 companion Spanish; fall back to active Bible plain text
        let verseSpanish = companionVerseSpanish[verse]
            ?? chapterVerses.first(where: { $0.verse == verse })?.plain

        // Prefer resolved Greek/Hebrew from interlinear Strong’s resolve
        for hit in strongHits where !hit.greek.isEmpty {
            if StrongResolve.isMorphologyCode(hit.greek) || StrongResolve.isDottedAnalyticalMorph(hit.greek) {
                continue
            }
            if !originals.contains(hit.greek) {
                originals.append(hit.greek)
            }
        }
        // Lexicon headword (always present for Strong dictionary articles).
        // Prefer the lemma the publisher marked over a scan of flattened prose.
        let lexiconHead: String? = {
            if let marked = lexiconEntry?.originalScript, !marked.isEmpty { return marked }
            guard let plain = lexiconEntry?.plain else { return nil }
            return StrongResolve.extractOriginalHeadwordFromLexiconPlain(plain)
        }()
        if let head = lexiconHead, !originals.contains(head) {
            if originals.isEmpty {
                originals.insert(head, at: 0)
            } else if !originals.contains(where: { $0 == head }) {
                // Keep interlinear form first; add lexicon lemma as secondary
                originals.append(head)
            }
        }
        // Fallback: scan active verse raw for script runs near Strong
        if originals.isEmpty, let raw = chapterVerses.first(where: { $0.verse == verse })?.raw {
            originals = extractOriginalScriptSnippets(from: raw, strong: strong)
        }

        return LexiconStudyContext(
            spanishWord: spanish,
            strongCode: strong,
            relatedSpanish: related,
            verseSpanish: verseSpanish,
            locationLabel: locationLabel,
            originalSnippets: originals
        )
    }

    /// Plain Spanish for a verse from the RV1960 companion (if linked).
    func companionSpanish(for verseNumber: Int) -> String? {
        companionVerseSpanish[verseNumber]
    }

    /// Pull Hebrew / Greek runs from e-Sword interlinear HTML near a Strong.
    private func extractOriginalScriptSnippets(from raw: String, strong: String?) -> [String] {
        var out: [String] = []
        let clipped = raw.count > 8_000 ? String(raw.prefix(8_000)) : raw
        // Hebrew Unicode block (normal string so \u{…} expands)
        if let re = try? NSRegularExpression(pattern: "[\u{0590}-\u{05FF}\u{FB1D}-\u{FB4F}]{2,}", options: []) {
            let ns = NSRange(clipped.startIndex..., in: clipped)
            re.enumerateMatches(in: clipped, options: [], range: ns) { match, _, stop in
                guard let match, let r = Range(match.range, in: clipped) else { return }
                let s = String(clipped[r])
                if !out.contains(s) { out.append(s) }
                if out.count >= 6 { stop.pointee = true }
            }
        }
        // Greek
        if out.count < 6, let re = try? NSRegularExpression(pattern: "[\u{0370}-\u{03FF}\u{1F00}-\u{1FFF}]{2,}", options: []) {
            let ns = NSRange(clipped.startIndex..., in: clipped)
            re.enumerateMatches(in: clipped, options: [], range: ns) { match, _, stop in
                guard let match, let r = Range(match.range, in: clipped) else { return }
                let s = String(clipped[r])
                if !out.contains(s) { out.append(s) }
                if out.count >= 6 { stop.pointee = true }
            }
        }
        // Prefer snippets near Strong tag if we have a code
        if let strong, let range = clipped.range(of: strong, options: .caseInsensitive) {
            let start = clipped.index(range.lowerBound, offsetBy: -80, limitedBy: clipped.startIndex) ?? clipped.startIndex
            let end = clipped.index(range.upperBound, offsetBy: 80, limitedBy: clipped.endIndex) ?? clipped.endIndex
            let window = clipped[start..<end]
            let near = out.filter { window.contains($0) }
            if !near.isEmpty { return Array(near.prefix(4)) }
        }
        return Array(out.prefix(4))
    }

    /// Display title of the active Bible (for peeks).
    var activeBibleTitle: String? {
        guard let path = activeBiblePath,
              let mod = store?.modules.first(where: { $0.path == path }) else { return nil }
        return mod.title.isEmpty ? mod.filename : mod.title
    }

    var locationLabel: String {
        BibleBooks.reference(book: book, chapter: chapter, verse: verse)
    }

    var contextBannerText: String? {
        let word = lookedUp.word
        if isResolvingStrongs {
            var parts: [String] = [locationLabel]
            if let w = word, !w.isEmpty {
                parts.append("«\(w)»")
            }
            parts.append("Resolviendo griego/hebreo…")
            return parts.joined(separator: " · ")
        }

        // Prefer rich chip from interlinear resolve: «Gozaos» → G5463 χαίρετε (chairete)
        if let w = wordLink?.phrase ?? word, !w.isEmpty, alone != .word, let hit = strongHits.first {
            var chip = "«\(w)» → \(hit.strong)"
            if !hit.greek.isEmpty {
                chip += " \(hit.greek)"
            }
            if !hit.translit.isEmpty {
                chip += " (\(hit.translit))"
            }
            // Its other numbers. (A verse can have that same one twice, as 1 Reyes 2:19 does.)
            var codes = [hit.strong]
            for code in strongHits.map(\.strong) where !codes.contains(code) { codes.append(code) }
            if codes.count > 1 { chip += " · " + codes[1...].prefix(2).joined(separator: ", ") }
            return "\(locationLabel) · \(chip)"
        }

        var parts: [String] = [locationLabel]
        if let w = word, !w.isEmpty {
            parts.append("«\(w)»")
        }
        if let s = strongCode, !s.isEmpty, alone != .word {
            parts.append("Strong \(s)")
        }
        if let note = strongResolveNote, !note.isEmpty, strongHits.isEmpty, note != lexiconError {
            // Short actionable note (install interlinear / no match), but for what Léxico says itself.
            parts.append(note)
        }
        return parts.count > 1 ? parts.joined(separator: " · ") : nil
    }

    // MARK: - Highlights

    func highlightKey(book: Int? = nil, chapter: Int? = nil, verse: Int? = nil) -> String {
        "\(book ?? self.book):\(chapter ?? self.chapter):\(verse ?? self.verse)"
    }

    func highlightColor(for verse: Int) -> HighlightColor? {
        guard let raw = highlights[highlightKey(verse: verse)] else { return nil }
        return HighlightColor(rawValue: raw)
    }

    func setHighlight(_ color: HighlightColor?, verse: Int) {
        let key = highlightKey(verse: verse)
        if let color {
            highlights[key] = color.rawValue
        } else {
            highlights.removeValue(forKey: key)
        }
        persist(highlights, Keys.highlights)
    }

    /// The marked words of a verse, in each wording they were marked in (`WordHighlights`).
    func wordHighlights(for verse: Int) -> [WordHighlights.Wording] {
        wordHighlights[highlightKey(verse: verse)] ?? []
    }

    /// Colours some words of a verse, or with nil takes their colour away. `page`: all of its words
    /// in the Bible on the page, which `words` counts.
    func setWordHighlight(_ color: HighlightColor?, words: Set<Int>, of page: [String], verse: Int) {
        guard !words.isEmpty else { return }
        let key = highlightKey(verse: verse)
        let marked = WordHighlights.marking(words, color, on: page, in: wordHighlights[key] ?? [])
        wordHighlights[key] = marked.isEmpty ? nil : marked
        persist(wordHighlights, Keys.wordHighlights)
    }

    /// All the marks there are.
    var highlightMarks: HighlightMarks { HighlightMarks(verses: highlights, words: wordHighlights) }

    /// Adds the marks that are missing here, from a file or a copy. Nothing that is here changes.
    @MainActor @discardableResult
    func addHighlights(_ marks: HighlightMarks) async -> (verses: Int, words: Int) {
        while true {
            // Word by word it can take a second: not on the main thread.
            let here = highlightMarks
            let (all, added) = await Task.detached {
                var all = here
                let added = all.add(marks)
                return (all, added)
            }.value
            // (Something was marked meanwhile.)
            guard highlightMarks == here else { continue }
            if added.verses > 0 {
                highlights = all.verses
                persist(highlights, Keys.highlights)
            }
            if added.words > 0 {
                wordHighlights = all.words
                persist(wordHighlights, Keys.wordHighlights)
            }
            return added
        }
    }

    /// Has the marks copied from now on whenever they change, and once now. Those that could not be
    /// read when the app started come back from the newest copy.
    @MainActor
    func keepHighlightCopies(in copies: HighlightCopies) async {
        if marksWereUnreadable, let newest = await copies.all().first { await addHighlights(newest.marks) }
        highlightCopies = copies
        try? await copies.keep(highlightMarks)
    }

    /// Marks as they were saved. Those that cannot be read are put aside, or the next one made would
    /// be saved in their place.
    private func savedMarks<Marks: Decodable>(_ key: String) -> Marks? {
        guard let data = defaults.data(forKey: key) else { return nil }
        if let marks = try? JSONDecoder().decode(Marks.self, from: data) { return marks }
        // (One put aside before stays as well.)
        let aside = key + ".ilegible", before = defaults.data(forKey: aside)
        defaults.set(data, forKey: before == nil || before == data ? aside : "\(aside).\(Int(Date.now.timeIntervalSince1970))")
        marksWereUnreadable = true
        return nil
    }

    private func persist(_ marks: some Encodable, _ key: String) {
        guard let data = try? JSONEncoder().encode(marks) else { return }
        defaults.set(data, forKey: key)
        guard let highlightCopies else { return }
        highlightCopying?.cancel()
        // Once for several marks made one after the other.
        highlightCopying = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let marks = self?.highlightMarks else { return }
            try? await highlightCopies.keep(marks)
        }
    }

    // MARK: - Module selection

    /// Restore last modules (by path, then filename) before any heuristic defaults.
    func applyDefaultModules(from store: ModuleStore) {
        self.store = store

        activeBiblePath = resolveModule(
            path: activeBiblePath, filename: savedBibleFile, kind: .bible, store: store
        ) ?? preferredDefault(kind: .bible, store: store)

        activeCommentaryPath = resolveModule(
            path: activeCommentaryPath, filename: savedCommentaryFile, kind: .commentary, store: store
        ) ?? preferredDefault(kind: .commentary, store: store)

        activeDictionaryPath = resolveModule(
            path: activeDictionaryPath, filename: savedDictionaryFile, kind: .dictionary, store: store
        ) ?? preferredDefault(kind: .dictionary, store: store)

        activeLexiconPath = resolveModule(
            path: activeLexiconPath, filename: savedLexiconFile, kind: .lexicon, store: store
        ) ?? preferredDefault(kind: .lexicon, store: store)

        activeCrossReferencePath = resolveModule(
            path: activeCrossReferencePath, filename: savedCrossReferenceFile, kind: .commentary, store: store
        ) ?? crossReferenceModules(from: store).first?.path

        // Silent Strong map (iRV etc.) — never replaces the reading Bible.
        resolveInterlinearMapModule(from: store)

        // One-shot: if an old build forced iRV as the reading Bible, switch reading
        // back to plain RV1960 and keep iRV only as the silent map.
        migrateReadingBibleOffInterlinearIfNeeded(store: store)

        // Spanish companion only when the *reading* Bible is itself interlinear.
        resolveCompanionSpanishBible(from: store)

        // Sync filenames from resolved paths
        if let p = activeBiblePath { savedBibleFile = (p as NSString).lastPathComponent }
        if let p = activeCommentaryPath { savedCommentaryFile = (p as NSString).lastPathComponent }
        if let p = activeDictionaryPath { savedDictionaryFile = (p as NSString).lastPathComponent }
        if let p = activeLexiconPath { savedLexiconFile = (p as NSString).lastPathComponent }
        if let p = activeCrossReferencePath { savedCrossReferenceFile = (p as NSString).lastPathComponent }
        if let p = activeInterlinearPath { savedInterlinearFile = (p as NSString).lastPathComponent }
        if let p = companionSpanishBiblePath {
            savedCompanionSpanishFile = (p as NSString).lastPathComponent
        }

        persist()
    }

    /// Preferred **reading** Bible: plain RV1960, never interlinear.
    private func preferredReadingBible(store: ModuleStore) -> String? {
        let bibles = store.modules(of: .bible)
        if let plain = bibles.first(where: { isPlainRV1960($0) }) { return plain.path }
        if let rv = bibles.first(where: {
            let hay = ($0.title + $0.filename).lowercased()
            return hay.contains("reina") && hay.contains("valera")
                && !hay.contains("interlineal") && !hay.contains("interlinear")
                && !hay.contains("irv") && !$0.hasStrongs
        }) { return rv.path }
        // Any non-interlinear Bible
        if let plainish = bibles.first(where: { !isInterlinearOrStrongRV($0) }) {
            return plainish.path
        }
        return bibles.first?.path
    }

    /// Preferred silent Strong-map module (iRV / interlinear) — not for reading UI.
    private func preferredInterlinearMap(store: ModuleStore) -> ModuleInfo? {
        StrongResolve.rankedInterlinearModules(store.modules(of: .bible)).first
    }

    /// Wire `activeInterlinearPath` for background Spanish → Strong resolution: the library's best.
    /// (Whichever map had the number of a word used to stay as the first one asked, for the words
    /// after it and the next launch too: «y» was then looked up in a Reina-Valera 1909.)
    func resolveInterlinearMapModule(from store: ModuleStore) {
        self.store = store
        let best = preferredInterlinearMap(store: store)
        activeInterlinearPath = best?.path
        interlinearMapLabel = best?.displayName
        savedInterlinearFile = best?.filename
    }

    /// Old builds set interlinear as the active reading Bible. Move it to the silent map
    /// and put plain RV1960 in the Biblia tab (once).
    private func migrateReadingBibleOffInterlinearIfNeeded(store: ModuleStore) {
        if defaults.bool(forKey: Keys.migratedPlainReading) { return }
        defer { defaults.set(true, forKey: Keys.migratedPlainReading) }

        guard let active = activeBiblePath, isStudyBible(path: active) else { return }

        // Keep that module as the silent Strong map
        if activeInterlinearPath == nil {
            activeInterlinearPath = active
            if let mod = store.modules.first(where: { $0.path == active }) {
                interlinearMapLabel = mod.displayName
                savedInterlinearFile = mod.filename
            }
        }
        // Put plain RV1960 in the reading tab when available
        if let plain = preferredReadingBible(store: store), plain != active {
            activeBiblePath = plain
            savedBibleFile = (plain as NSString).lastPathComponent
        }
    }

    /// Find plain RV1960 “as is” among installed Bibles (not interlinear / not Strong edition).
    func resolveCompanionSpanishBible(from store: ModuleStore) {
        self.store = store
        let bibles = store.modules(of: .bible)

        // Keep user/saved companion if still present
        if let resolved = resolveModule(
            path: companionSpanishBiblePath,
            filename: savedCompanionSpanishFile,
            kind: .bible,
            store: store
        ), let mod = bibles.first(where: { $0.path == resolved }), isPlainRV1960(mod) || !isStudyBible(path: resolved) {
            // Accept saved if not the same as active study bible, or if it's clearly plain RV
            if resolved != activeBiblePath {
                companionSpanishBiblePath = resolved
                companionBibleLabel = mod.displayName
                savedCompanionSpanishFile = mod.filename
                return
            }
        }

        // Prefer plain RV1960
        if let plain = bibles.first(where: { isPlainRV1960($0) && $0.path != activeBiblePath }) {
            companionSpanishBiblePath = plain.path
            companionBibleLabel = plain.displayName
            savedCompanionSpanishFile = plain.filename
            return
        }

        // Fallback: any non-Strong Spanish Reina-Valera that isn't the active interlinear
        if let rv = bibles.first(where: {
            let hay = ($0.title + $0.filename).lowercased()
            return hay.contains("reina") && hay.contains("valera")
                && !$0.hasStrongs
                && !hay.contains("interlineal")
                && $0.path != activeBiblePath
        }) {
            companionSpanishBiblePath = rv.path
            companionBibleLabel = rv.displayName
            savedCompanionSpanishFile = rv.filename
            return
        }

        // If active is interlinear and no plain found, clear companion
        if let active = activeBiblePath, isStudyBible(path: active) {
            companionSpanishBiblePath = nil
            companionBibleLabel = nil
        } else {
            // Active is already plain Spanish — no separate companion needed
            companionSpanishBiblePath = nil
            companionBibleLabel = nil
            companionVerseSpanish = [:]
        }
    }

    private func resolveModule(
        path: String?,
        filename: String?,
        kind: ModuleKind,
        store: ModuleStore
    ) -> String? {
        let list = store.modules(of: kind)
        if let path, FileManager.default.fileExists(atPath: path),
           list.contains(where: { $0.path == path }) {
            return path
        }
        // Same filename after re-import (path UUID / container may change)
        if let filename, !filename.isEmpty,
           let match = list.first(where: { $0.filename.compare(filename, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            return match.path
        }
        // Partial: saved path's last component
        if let path {
            let name = (path as NSString).lastPathComponent
            if let match = list.first(where: { $0.filename.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
                return match.path
            }
        }
        return nil
    }

    /// Only used when the user has never chosen a module of this kind.
    private func preferredDefault(kind: ModuleKind, store: ModuleStore) -> String? {
        let list = store.modules(of: kind)
        switch kind {
        case .bible:
            // Reading default: plain RV1960 — interlinear is wired separately as silent map
            return preferredReadingBible(store: store)
        case .dictionary:
            return list.first(where: {
                let hay = ($0.title + $0.filename).lowercased()
                return hay.contains("strong") || hay.contains("vine") || hay.contains("exposit")
            })?.path ?? list.first?.path
        case .lexicon:
            return list.first(where: {
                let hay = ($0.title + $0.filename).lowercased()
                return hay.contains("strong") || hay.contains("multilex") || hay.contains("thayer")
            })?.path ?? list.first?.path
        case .commentary:
            return list.first?.path
        case .reference:
            return nil
        }
    }

    func setActiveModule(path: String?, kind: ModuleKind) {
        // Same module → no-op
        let previousPath: String?
        switch kind {
        case .bible: previousPath = activeBiblePath
        case .commentary: previousPath = activeCommentaryPath
        case .dictionary: previousPath = activeDictionaryPath
        case .lexicon: previousPath = activeLexiconPath
        case .reference: previousPath = nil
        }
        if path == previousPath { return }

        // Reading location is global — freeze it across any module swap so nothing
        // (legacy memory, async reload races, etc.) can jump book/chapter/verse.
        let lockedBook = book
        let lockedChapter = chapter
        let lockedVerse = verse

        switch kind {
        case .bible:
            // Keep global book/chapter/verse — only the text source changes.
            // (Never restore a per-version last place; that jumped e.g. Gen 3 → Zech 3.)
            activeBiblePath = path
            savedBibleFile = path.map { ($0 as NSString).lastPathComponent }
            selectedVerseTokens = []
            lastPresentedChapterKey = nil // force chapter reload for new module
            // Re-wire silent Strong map + Spanish companion; reading choice stays whatever user picked
            if let store {
                resolveInterlinearMapModule(from: store)
                resolveCompanionSpanishBible(from: store)
            }
        case .commentary:
            // Same passage; only the commentary module changes. Never change the study word.
            activeCommentaryPath = path
            savedCommentaryFile = path.map { ($0 as NSString).lastPathComponent }
            lastCommentaryKey = nil
        case .dictionary:
            rememberCurrentDictionaryQuery()
            activeDictionaryPath = path
            savedDictionaryFile = path.map { ($0 as NSString).lastPathComponent }
            // Keep the word currently under study across ALL dictionary modules.
            if hasActiveStudyFocus {
                stampStudyQuery(ontoDictionaryPath: path)
            } else {
                restoreDictionaryQuery(for: path)
            }
        case .lexicon:
            rememberCurrentLexiconQuery()
            activeLexiconPath = path
            savedLexiconFile = path.map { ($0 as NSString).lastPathComponent }
            // Keep the SAME Strong + Spanish across every .lexi module. Never jump to an
            // old remembered lookup from another session on that file.
            if hasActiveStudyFocus {
                stampStudyQuery(ontoLexiconPath: path)
                if let code = lexiconStrongForSearchBar {
                    setLexiconSearchToStrong(code)
                }
                lexiconEntry = nil // force reload for this Strong in the new module
            } else {
                restoreLexiconQuery(for: path)
            }
        case .reference: break
        }

        // Re-assert passage after module change (safety net for study continuity).
        book = lockedBook
        chapter = lockedChapter
        verse = lockedVerse
        persist()
        scheduleModuleChangeReload(kind: kind)
    }

    // MARK: - Study links (refs / Strongs inside module text)

    func openStudyLink(_ link: StudyLink) {
        activePeek = StudyPeek(link: link)
    }

    func dismissPeek() {
        activePeek = nil
    }

    /// Load verses for the popup (range inclusive). Keeps raw for red-letter rendering.
    func loadVersePeek(book: Int, chapter: Int, verse: Int, verseEnd: Int) async throws -> [VerseRow] {
        guard let store, let path = activeBiblePath else {
            throw ModuleError.notFound
        }
        let rows = try await store.loadChapterAsync(modulePath: path, book: book, chapter: chapter)
        let lo = min(verse, verseEnd)
        let hi = max(verse, verseEnd)
        return rows.filter { $0.verse >= lo && $0.verse <= hi }
    }

    /// Load lexicon definition for a Strong code (popup).
    func loadStrongPeek(code: String) async throws -> DictEntry? {
        guard let store else { return nil }
        let path = activeLexiconPath
            ?? store.modules(of: .lexicon).first(where: {
                let hay = ($0.title + $0.filename).lowercased()
                return hay.contains("strong") || hay.contains("thayer") || hay.contains("multilex")
            })?.path
            ?? store.modules(of: .lexicon).first?.path
        guard let path else { return nil }
        let q = StrongNormalizer.normalize(code)
        return try await store.lookupLexiconAsync(modulePath: path, strong: q)
    }

    /// Schedule study reloads serially; cancels previous in-flight work.
    /// Always clears Léxico loading flags when **this** generation ends so rapid taps
    /// cannot leave the UI stuck on “Mapeando…” after cancellation.
    private func scheduleStudyReload(_ work: @escaping @MainActor () async -> Void) {
        studyLoadTask?.cancel()
        studiedWordReload?.cancel()
        studyLoadGeneration &+= 1
        let gen = studyLoadGeneration
        studyLoadTask = Task { @MainActor in
            defer {
                if gen == studyLoadGeneration {
                    isResolvingStrongs = false
                    isLoadingLexicon = false
                }
            }
            await work()
        }
    }

    // MARK: - Recent verses

    /// Push a location to the front of the last-10 list (deduped). Safe to call often.
    func trackRecentVerse(book: Int? = nil, chapter: Int? = nil, verse: Int? = nil) {
        let b = book ?? self.book
        let c = chapter ?? self.chapter
        let v = verse ?? self.verse
        guard b >= 1, b <= 66, c >= 1, v >= 1 else { return }
        let entry = RecentVerse(book: b, chapter: c, verse: v)
        var next = recentVerses.filter { $0.id != entry.id }
        next.insert(entry, at: 0)
        if next.count > Self.recentVersesLimit {
            next = Array(next.prefix(Self.recentVersesLimit))
        }
        recentVerses = next
        persistRecentVerses()
    }

    /// Jump from the recent-verses menu.
    func openRecentVerse(_ entry: RecentVerse) {
        goTo(book: entry.book, chapter: entry.chapter, verse: entry.verse)
    }

    // MARK: - Cross-references (TSK-style commentary modules)

    /// Commentaries that look like cross-ref tools; if none installed, empty (UI explains).
    func crossReferenceModules(from store: ModuleStore) -> [ModuleInfo] {
        store.modules(of: .commentary).filter { $0.isCrossReferenceModule }
    }

    func setActiveCrossReference(path: String?) {
        activeCrossReferencePath = path
        savedCrossReferenceFile = path.map { ($0 as NSString).lastPathComponent }
        persist()
        Task { await reloadCrossReferences() }
    }

    @MainActor
    func reloadCrossReferences() async {
        guard let store else {
            crossReferenceEntries = []
            crossReferenceError = "Catálogo no listo."
            return
        }
        // Prefer saved/active; else first TSK-like module
        if activeCrossReferencePath == nil || !store.modules.contains(where: { $0.path == activeCrossReferencePath }) {
            activeCrossReferencePath = resolveModule(
                path: activeCrossReferencePath,
                filename: savedCrossReferenceFile,
                kind: .commentary,
                store: store
            ) ?? crossReferenceModules(from: store).first?.path
            if let p = activeCrossReferencePath {
                savedCrossReferenceFile = (p as NSString).lastPathComponent
            }
        }
        guard let path = activeCrossReferencePath else {
            crossReferenceEntries = []
            crossReferenceError = "Importe un módulo de referencias cruzadas (p. ej. TSK / TSKe) en Módulos."
            return
        }
        isLoadingCrossReferences = true
        crossReferenceError = nil
        defer { isLoadingCrossReferences = false }
        do {
            // Cross-ref tools are verse-scoped lists of <ref> links
            let entries = try await store.loadCommentaryAsync(
                modulePath: path,
                book: book,
                chapter: chapter,
                verse: verse,
                verseScope: true,
                chapterScope: false,
                bookScope: false
            )
            let withRefs = Self.entriesContainingReferences(entries)
            crossReferenceEntries = withRefs
            if withRefs.isEmpty {
                crossReferenceError = crossReferenceEmptyMessage(
                    modulePath: path,
                    hadEntries: !entries.isEmpty,
                    store: store
                )
            }
        } catch {
            crossReferenceEntries = []
            crossReferenceError = error.localizedDescription
        }
    }

    /// Put the meaning-carrying code first when one Spanish word carries several.
    ///
    /// Interlinears group a phrase under one gloss and emit every code in it:
    ///
    ///     ‹ τὸν12 μονογενῆ13 ›  <num>G3588</num> <num>G3439</num>  <blu>unigénito</blu>
    ///
    /// Taking the first code meant tapping «unigénito» opened **G3588** — the definite
    /// article «the», which occurs in 7 053 verses — instead of **G3439** «unigénito»,
    /// which occurs in 9. The lexicon has been answering with the article for every
    /// grouped phrase; the concordance simply made it visible.
    ///
    /// Frequency is the discriminator: grammatical particles are common by nature and
    /// content words are not, so the rarest code in the group is the one being glossed.
    /// Verified against real groupings — «Hijo» G3588/G5207 → G5207, «Dios»
    /// G3588/G2316 → G2316, «unigénito» G3588/G3439 → G3439.
    ///
    /// Until the index is open, which is when Léxico is first shown, only the article and the
    /// object marker are known for what they are, and go last. The rest keep their order.
    ///
    /// The index is the interlinear's, which numbers few of the pronouns: they looked rare, and
    /// «tierra» of «aquella tierra» opened one. They go last, but for a word that `isSmall`, which
    /// can be the pronoun itself.
    static func preferringContentWords(_ hits: [StrongHit], store: ModuleStore?, isSmall: Bool = false) -> [StrongHit] {
        let hits = TaggedTwin.primaryFirst(hits, code: \.strong)
        guard hits.count > 1, let store else { return hits }
        let isAttached = { (hit: StrongHit) in TaggedTwin.attached.contains(hit.strong) }
        let pronounsLast = !isSmall && !hits.allSatisfy(isAttached)
        let ranked = hits.map { hit -> (hit: StrongHit, frequency: Int) in
            let count = store.concordance(for: hit.strong, limit: 1).total
            // Unknown codes sort last rather than winning on a zero count.
            return (hit, count == 0 || pronounsLast && isAttached(hit) ? Int.max : count)
        }
        guard ranked.contains(where: { $0.frequency != Int.max }) else { return hits }
        return ranked
            .enumerated()
            .sorted { a, b in
                a.element.frequency == b.element.frequency
                    ? a.offset < b.offset
                    : a.element.frequency < b.element.frequency
            }
            .map(\.element.hit)
    }

    // MARK: - Concordance (Strong's reverse lookup)

    /// Verses using the Strong's code under study, and the true total when capped.
    var concordanceVerses: [StrongIndex.Occurrence] = []
    var concordanceTotal: Int = 0

    /// Refresh the concordance for the active Strong's code.
    /// Cheap enough to call on every selection change — an indexed lookup is ~0.3 ms
    /// against the ~1 900 ms a full scan of the interlinear used to take.
    @MainActor
    func reloadConcordance(from store: ModuleStore) {
        guard let code = strongCode ?? strongHits.first?.strong,
              StrongNormalizer.looksLikeStrong(code) else {
            concordanceVerses = []
            concordanceTotal = 0
            return
        }
        // The list has its own screen now, so it can afford a deeper slice.
        let result = store.concordance(for: code, limit: 500)
        concordanceVerses = result.verses
        concordanceTotal = result.total
    }

    /// Jump to a concordance hit, keeping the Strong's code under study.
    @MainActor
    func openConcordanceVerse(_ occurrence: StrongIndex.Occurrence) {
        openStudyLink(.verse(
            book: occurrence.book,
            chapter: occurrence.chapter,
            verse: occurrence.verse,
            verseEnd: nil
        ))
    }

    /// Keep only entries that actually point at another passage.
    ///
    /// Dedicated tools (TSK / RB-TCBe) store nothing but `<ref>` chains, so every entry
    /// survives. Study-Bible apparatus modules mix three different things into the same
    /// table — section headings, the verse text itself, and footnote references — and only
    /// the last is a cross-reference. Without this filter, Juan 3:16 in RVR1960x answers
    /// the sheet with "Tema: De tal manera amó Dios al mundo", which reads like a
    /// reference but is a heading.
    static func entriesContainingReferences(_ entries: [StudyEntry]) -> [StudyEntry] {
        entries.filter { entry in
            StudyLinkParser.findLinks(in: entry.plain).contains { link in
                if case .verse = link { return true }
                return false
            }
        }
    }

    /// Empty state that says which module was consulted and what else is installed,
    /// rather than a bare "no references".
    private func crossReferenceEmptyMessage(
        modulePath: String,
        hadEntries: Bool,
        store: ModuleStore
    ) -> String {
        let all = crossReferenceModules(from: store)
        let current = all.first { $0.path == modulePath }?.displayName ?? "este módulo"
        let others = all
            .filter { $0.path != modulePath }
            .map(\.displayName)
            .reduce(into: [String]()) { list, name in
                if !list.contains(name) { list.append(name) }
            }

        var message = hadEntries
            // The module covers this verse, but only with headings or notes.
            ? "«\(current)» no tiene referencias cruzadas para \(locationLabel); en este pasaje solo trae títulos o notas."
            : "«\(current)» no tiene nada para \(locationLabel)."

        if let suggestion = others.first {
            message += others.count == 1
                ? " Pruebe «\(suggestion)»."
                : " Pruebe otro módulo, por ejemplo «\(suggestion)»."
        } else {
            message += " Importe un módulo dedicado (p. ej. TSK / Tesoro del Conocimiento Bíblico) en Módulos."
        }
        return message
    }

    // MARK: - Navigation

    /// Clamp BCV to a real canon location (book 1…66, chapter within book, verse ≥ 1).
    static func normalizeLocation(book: Int, chapter: Int, verse: Int) -> (book: Int, chapter: Int, verse: Int) {
        let b = min(66, max(1, book))
        let maxCh = BibleBooks.book(number: b)?.chapters ?? 1
        let c = min(maxCh, max(1, chapter))
        let v = max(1, verse)
        return (b, c, v)
    }

    /// Goes up when the reader asks for the passage already in hand (the marked number of a
    /// panel, the first of the recent verses): nothing of it changes, and the page, which they
    /// may have moved on, goes back to it.
    private(set) var placeAsked = 0

    func goTo(book: Int, chapter: Int, verse: Int = 1) {
        let loc = Self.normalizeLocation(book: book, chapter: chapter, verse: verse)
        if loc.book == self.book, loc.chapter == self.chapter, loc.verse == self.verse { placeAsked += 1 }
        self.book = loc.book
        self.chapter = loc.chapter
        self.verse = loc.verse
        selectedVerseTokens = []
        selectionSource = .navigation
        rememberPassagePicker(testamentIsOT: loc.book <= 39, book: loc.book)
        trackRecentVerse(book: self.book, chapter: self.chapter, verse: self.verse)
        persist()
        scheduleNavigationReload(includeChapter: true)
    }

    /// A verse of this chapter chosen by its number. (`selectVerse` is a tap on its text too,
    /// which must not move under the finger.)
    func goTo(verse v: Int) {
        let before = verse
        selectVerse(v)
        if verse == before { placeAsked += 1 }
    }

    /// The verse being read aloud is marked like a chosen one, but stays out of the recent
    /// verses: ten verses heard would push out the ten that the reader went to.
    func followReading(_ v: Int) {
        guard v != verse, chapterVerses.contains(where: { $0.verse == v }) else { return }
        verse = v
        // (A word still being looked up has its number to come.)
        if !isResolvingStrongs, !isLoadingLexicon, !isLoadingDictionary { selectionSource = .verseChange }
        persist()
        ensureTokensForSelectedVerse()
        lastCommentaryKey = nil
        // Only the commentary goes by the verse. Read again at each one, the panes of the word
        // studied showed a spinner every time, and a long entry went back to its top: they are
        // left alone, or filled again if `handleMemoryPressure` emptied them. In a task of its
        // own, so as not to stop one that brings another Bible, dictionary or lexicon.
        let studied = studyLoadGeneration
        readingTask?.cancel()
        readingTask = Task { @MainActor in
            await reloadCommentary()
            guard !Task.isCancelled else { return }
            await reloadStudiedWord(since: studied, onlyIfEmpty: true)
            guard !Task.isCancelled else { return }
            scheduleAvailabilityProbe()
        }
    }

    func selectVerse(_ v: Int) {
        // Prefer a verse that exists in the loaded chapter; otherwise clamp ≥ 1.
        if !chapterVerses.isEmpty {
            if chapterVerses.contains(where: { $0.verse == v }) {
                verse = v
            } else if let nearest = chapterVerses.map(\.verse).min(by: { abs($0 - v) < abs($1 - v) }) {
                verse = nearest
            } else {
                verse = max(1, v)
            }
        } else {
            verse = max(1, v)
        }
        selectionSource = .verseChange
        trackRecentVerse()
        persist()
        ensureTokensForSelectedVerse()
        // Same chapter — do not reload Bible text; only study panes (dict/lex/cmt).
        scheduleNavigationReload(includeChapter: false)
    }

    /// Uniform study-pane reload: dictionary (Spanish word) + lexicon (Strong) + commentary (verse/chapter).
    /// Call after word taps and after Strong resolve so all three resources stay linked.
    @MainActor
    func syncStudyResources(includeLexicon: Bool = true, includeDictionary: Bool = true, includeCommentary: Bool = true) async {
        if includeCommentary {
            // (That of the same verse stays where it was being read.)
            await reloadCommentary()
            guard !Task.isCancelled else { return }
        }
        if includeLexicon, selectedWord != nil || strongCode != nil {
            await reloadLexicon()
            guard !Task.isCancelled else { return }
        }
        if includeDictionary, selectedWord != nil || strongCode != nil {
            await reloadDictionary()
            guard !Task.isCancelled else { return }
        }
        scheduleAvailabilityProbe()
    }

    /// Single cancellable cascade for BCV moves / version switches.
    /// Priority: paint Bible ASAP → commentary → dict/lex → deferred availability.
    private func scheduleNavigationReload(includeChapter: Bool) {
        navigationTask?.cancel()
        let studied = studyLoadGeneration
        navigationTask = Task { @MainActor in
            if includeChapter {
                await reloadChapter()
                guard !Task.isCancelled else { return }
                ensureTokensForSelectedVerse()
            }
            await reloadCommentary()
            guard !Task.isCancelled else { return }
            await reloadStudiedWord(since: studied)
            guard !Task.isCancelled else { return }
            // Cross-refs load only when the CR sheet asks (see CrossReferenceSheet).
            // Availability badges: debounced so they never stall the UI.
            scheduleAvailabilityProbe()
        }
    }

    /// The panes of the word studied read again: after a change of place, of lexicon
    /// (`onlyLexicon`) or at launch. One tapped or searched for `since` loads them itself, in its
    /// own place; read here, it could open another one like it. So one still being looked up is
    /// waited for, and the next one stops this.
    private func reloadStudiedWord(since studied: UInt64, onlyLexicon: Bool = false, onlyIfEmpty: Bool = false) async {
        await studyLoadTask?.value
        guard !Task.isCancelled, studied == studyLoadGeneration,
              onlyLexicon || selectedWord != nil || strongCode != nil,
              !onlyIfEmpty || (lexiconEntry == nil && dictionaryResults.isEmpty) else { return }
        studiedWordReload?.cancel()
        let reload = Task { @MainActor in
            if !onlyLexicon { await reloadDictionary() }
            guard !Task.isCancelled else { return }
            await reloadLexicon()
            // Léxico may have found the word of a number.
            guard !Task.isCancelled, lastDictionaryKey != nil, !isDictionaryCurrent else { return }
            await reloadDictionary()
        }
        studiedWordReload = reload
        await withTaskCancellationHandler { await reload.value } onCancel: { reload.cancel() }
    }

    private func scheduleModuleChangeReload(kind: ModuleKind) {
        navigationTask?.cancel()
        let studied = studyLoadGeneration
        navigationTask = Task { @MainActor in
            switch kind {
            case .bible:
                // One chapter load only (BibleView.task may also fire — reloadChapter dedupes).
                await reloadChapter()
                guard !Task.isCancelled else { return }
                ensureTokensForSelectedVerse()
                // Commentary for same BCV after text is on screen
                await reloadCommentary()
            case .commentary:
                await reloadCommentary()
            case .dictionary:
                await reloadDictionary()
            case .lexicon:
                await reloadStudiedWord(since: studied, onlyLexicon: true)
            case .reference:
                break
            }
            guard !Task.isCancelled else { return }
            scheduleAvailabilityProbe()
        }
    }

    private func scheduleAvailabilityProbe() {
        availabilityTask?.cancel()
        availabilityTask = Task(priority: .utility) { @MainActor in
            // Let the UI settle; skip if user already navigated again.
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            await refreshAvailability()
        }
    }

    func nextChapter() {
        guard let info = BibleBooks.book(number: book) else { return }
        if chapter < info.chapters {
            goTo(book: book, chapter: chapter + 1, verse: 1)
        } else if book < 66 {
            goTo(book: book + 1, chapter: 1, verse: 1)
        }
    }

    func previousChapter() {
        if chapter > 1 {
            goTo(book: book, chapter: chapter - 1, verse: 1)
        } else if book > 1, let prev = BibleBooks.book(number: book - 1) {
            goTo(book: book - 1, chapter: prev.chapters, verse: 1)
        }
    }

    // MARK: - Word / Strong interaction

    /// Tap a Bible word (RV1960 Spanish or interlinear).
    /// Pipeline (Windows parity — always Strong in the Léxico bar):
    /// 1. Keep Spanish on `selectedWord` (word card only)
    /// 2. Map Spanish → H/G via silent interlinear (iRV 1960+)
    /// 3. Put **only** the Strong code in `lexiconQueryField`
    /// 4. Open Léxico and look up that Strong number — never Spanish
    func tapWord(_ token: VerseToken, verseNumber: Int) {
        verse = verseNumber
        let surface = token.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard StrongResolve.isPlausibleSpanishGloss(surface)
                || StrongResolve.looksLikeStrongCode(surface) else {
            strongResolveNote = "Eso no es una palabra española (código de morfología del interlineal). Toque la palabra en azul/texto de lectura."
            return
        }
        // Keep the verse surface form for interlinear matching (do not stem-replace "corazón")
        let cleaned = surface

        if selectedVerseTokens.isEmpty {
            ensureTokensForSelectedVerse()
        }
        let wordTokens = selectedVerseTokens.filter(\.isTappableWord)
        let wordIndex = wordTokens.firstIndex(where: { $0.id == token.id })
        // Content code first: «Dios» (G3588 G2316) must open θεός, not the article.
        let linked: [String] = TaggedTwin.primaryFirst(token.strongCodes.compactMap { StrongResolve.normalizeStrong($0) })

        selectedWord = cleaned
        wordSource = sourceOnPage
        alone = nil
        wordCameWithNumber = false
        studiedLink = nil
        studiedToken = StudiedToken(book: book, chapter: chapter, id: token.id)
        selectionSource = .wordTap
        wordTapSerial &+= 1
        wordPlace = WordPlace(book: book, chapter: chapter, verse: verseNumber, bible: activeBiblePath)
        lexiconEntry = nil
        lexiconError = nil
        isLoadingLexicon = true
        focusedTab = .lexicon
        focusToken = UUID()

        if let primary = linked.first {
            // Interlinear Bible already has Strong on the token — put H/G in the bar NOW
            let title = activeBibleTitle ?? ""
            strongHits = linked.map {
                StrongHit(strong: $0, spanish: cleaned, greek: "", translit: "", sourceModule: title)
            }
            strongResolveNote = nil
            setLexiconSearchToStrong(primary)
            isResolvingStrongs = true // enrich original script in background
        } else if StrongResolve.looksLikeStrongCode(surface) {
            setLexiconSearchToStrong(surface)
            isResolvingStrongs = false
        } else {
            // Plain RV1960: must map via iRV before any lexicon open
            strongCode = nil
            strongHits = []
            strongResolveNote = nil
            lexiconQueryField = "" // empty until Strong lands — never Spanish
            isResolvingStrongs = true
        }

        rememberCurrentDictionaryQuery()
        rememberCurrentLexiconQuery()
        persist()

        let resolveWord = cleaned
        let resolveSurface = surface
        let resolveIndex = wordIndex
        let resolveVerse = verseNumber
        let resolveTokens = selectedVerseTokens
        let hadLinkedStrong = linked.first != nil

        scheduleStudyReload {
            // 1) Always ensure we have a Strong code before lexicon lookup
            if self.lexiconStrongForSearchBar == nil || self.isResolvingStrongs {
                await self.resolveStrongsForCurrentSelection(
                    word: resolveWord,
                    surfaceWord: resolveSurface,
                    wordIndex: resolveIndex,
                    verseNumber: resolveVerse,
                    tokens: resolveTokens,
                    preferEnrichOnly: hadLinkedStrong,
                    numberIsGuessed: token.numberIsGuessed
                )
                guard !Task.isCancelled else { return }
            }

            // 2) Put Strong in the search bar (the only thing that may appear there)
            if let code = self.lexiconStrongForSearchBar {
                self.setLexiconSearchToStrong(code)
            } else {
                self.isResolvingStrongs = false
                self.isLoadingLexicon = false
                self.lexiconEntry = nil
                self.lexiconError = self.strongResolveNote ?? WordLink.notFound(resolveWord)
                await self.reloadDictionary()
                guard !Task.isCancelled else { return }
                self.scheduleAvailabilityProbe()
                return
            }

            // 3) Uniform sync: lexicon (Strong) + dictionary (Spanish) + commentary (verse/chapter)
            if let code = self.lexiconStrongForSearchBar {
                self.setLexiconSearchToStrong(code)
            }
            await self.syncStudyResources(
                includeLexicon: true,
                includeDictionary: true,
                includeCommentary: true
            )
            if let code = self.lexiconStrongForSearchBar {
                self.setLexiconSearchToStrong(code)
            }
        }
    }

    /// `token`: the number as it stands in the verse, when it was tapped there.
    func tapStrong(_ code: String, verseNumber: Int? = nil, token: VerseToken? = nil) {
        if let verseNumber {
            verse = verseNumber
        }
        studiedToken = token.map { StudiedToken(book: book, chapter: chapter, id: $0.id, ownWord: $0.gloss ?? "") }
        ensureTokensForSelectedVerse()
        let printed = StrongNormalizer.normalize(code), normalized = token?.strongCodes.first ?? printed
        let isItsOwn = isOfTheWord(normalized)

        // The word the tapped number stands for. One that has none (the interlinear leaves H853
        // without Spanish) shows none: by its code alone it took a neighbour's, or the last word
        // tapped. From elsewhere, a word *linked* to this Strong (token.strongCodes).
        let linkedSpanish = token.map(\.gloss) ?? spanishGlossLinkedToStrong(normalized)
        wordPlace = linkedSpanish.map { _ in WordPlace(book: book, chapter: chapter, verse: verse, bible: activeBiblePath) }
        if let linkedSpanish {
            selectedWord = QueryNormalizer.preferredSpanishHeadword(
                QueryNormalizer.dictionaryVariants(linkedSpanish)
            ) ?? linkedSpanish
            wordSource = sourceOnPage
            alone = nil
        } else if token == nil, isItsOwn || !wordCameWithNumber, let existing = selectedWord, StrongResolve.isPlausibleSpanishGloss(existing) {
            // Diccionario keeps its word, which has this number or another one.
            alone = isItsOwn ? nil : .number
        } else {
            selectedWord = nil
            alone = nil
        }
        if alone == nil, !isItsOwn { wordCameWithNumber = token == nil || linkedSpanish == nil }

        setLexiconSearchToStrong(normalized)
        studiedLink = normalized == printed ? nil : StudiedLink(
            link: WordLink(kind: .misprinted, language: .hebrew, word: selectedWord ?? "", printed: printed), code: strongCode
        )
        strongHits = [
            StrongHit(
                strong: normalized,
                spanish: alone == nil ? selectedWord ?? "" : "",
                greek: "",
                translit: "",
                sourceModule: ""
            ),
        ]
        strongResolveNote = nil
        // Always reverse-resolve against interlinear so Spanish + Hebrew/Greek fill for every H/G
        isResolvingStrongs = true
        selectionSource = .strongTap
        lexiconEntry = nil
        lexiconError = nil
        isLoadingLexicon = true
        focusedTab = .lexicon
        focusToken = UUID()
        rememberCurrentDictionaryQuery()
        rememberCurrentLexiconQuery()
        persist()

        let resolveVerse = verse
        let resolveCode = normalized
        scheduleStudyReload {
            await self.enrichFromStrongCode(resolveCode, verseNumber: resolveVerse)
            guard !Task.isCancelled else { return }
            self.setLexiconSearchToStrong(resolveCode)
            await self.syncStudyResources(
                includeLexicon: true,
                includeDictionary: true,
                includeCommentary: true
            )
            self.setLexiconSearchToStrong(resolveCode)
        }
    }

    /// Spanish word in the reading verse whose token is linked to this Strong code.
    private func spanishGlossLinkedToStrong(_ code: String) -> String? {
        let target = Set(StrongNormalizer.candidates(code))
        guard !target.isEmpty else { return nil }
        if let gloss = selectedVerseTokens.first(where: { tok in
            tok.kind == .word
                && StrongResolve.isPlausibleSpanishGloss(tok.text)
                && tok.strongCodes.contains {
                    !Set(StrongNormalizer.candidates($0)).isDisjoint(with: target)
                }
        })?.text {
            return gloss
        }
        return nil
    }

    /// Reverse Strong → Spanish + original script via silent interlinear (current verse).
    @MainActor
    private func enrichFromStrongCode(_ code: String, verseNumber: Int) async {
        guard let store else {
            isResolvingStrongs = false
            return
        }
        // No verse of the interlinear has these to look for.
        if let prefix = HebrewParticle.prefix(StrongNormalizer.normalize(code)) {
            isResolvingStrongs = false
            strongHits = [StrongHit(strong: prefix.code, spanish: alone == nil ? selectedWord ?? "" : "", greek: prefix.script, translit: prefix.sound, sourceModule: "")]
            return
        }
        // Freeze BCV so a fast verse hop cannot apply Greek/Spanish from the previous verse.
        let lockedBook = book
        let lockedChapter = chapter
        let lockedVerse = verseNumber
        if activeInterlinearPath == nil
            || !store.modules.contains(where: { $0.path == activeInterlinearPath }) {
            resolveInterlinearMapModule(from: store)
        }
        let bibles = store.modules(of: .bible)
        var candidates: [ModuleInfo] = []
        if let ip = activeInterlinearPath,
           let mod = bibles.first(where: { $0.path == ip }) {
            candidates.append(mod)
        }
        for mod in StrongResolve.rankedInterlinearModules(bibles) {
            if !candidates.contains(where: { $0.path == mod.path }) {
                candidates.append(mod)
            }
        }
        if let ap = activeBiblePath,
           let active = bibles.first(where: { $0.path == ap }),
           active.hasStrongs || isStudyBible(path: ap),
           !candidates.contains(where: { $0.path == ap }) {
            candidates.append(active)
        }
        guard !candidates.isEmpty else {
            isResolvingStrongs = false
            return
        }
        do {
            let result = try await store.resolveStrongsAsync(
                bookNumber: lockedBook,
                chapter: lockedChapter,
                verse: lockedVerse,
                word: code,
                wordIndex: nil,
                interlinearModules: candidates
            )
            guard !Task.isCancelled else { return }
            guard book == lockedBook, chapter == lockedChapter, verse == lockedVerse else { return }
            guard strongCode.map({ StrongNormalizer.normalize($0) }) == StrongNormalizer.normalize(code)
                    || strongCode == nil else { return }
            applyStrongResolve(result)
        } catch is CancellationError {
            return
        } catch {
            isResolvingStrongs = false
        }
    }

    /// The word of the number last tapped in a verse, empty where it has none there; nil after
    /// anything else (a tapped word, a search, another verse).
    private var tappedNumberWord: String? {
        selectionSource == .strongTap ? studiedToken?.ownWord : nil
    }

    /// Of the places where a verse has a number, the tapped one: those with its word, or those
    /// without any. All of them, unnamed, where the interlinear words it another way.
    static func hits(_ hits: [StrongHit], standingFor word: String) -> [StrongHit] {
        let own = hits.filter { hit in
            let named = StrongResolve.isPlausibleSpanishGloss(hit.spanish)
            return word.isEmpty ? !named : named && stands(hit.spanish, for: word)
        }
        guard own.isEmpty else { return own }
        return hits.map { hit in
            var unnamed = hit
            unnamed.spanish = ""
            return unnamed
        }
    }

    /// The word, or a gloss with it among others. (An article is the beginning of too many words.)
    private static func stands(_ gloss: String, for word: String) -> Bool {
        guard StrongResolve.scoreTokenMatch(word: word, spanish: gloss) < 70 else { return true }
        return gloss.split(separator: " ").contains { part in
            let score = StrongResolve.scoreTokenMatch(word: word, spanish: String(part))
            return score == 100 || (part.count > 3 && score >= 70)
        }
    }

    /// Apply a resolve result onto selection state. `tagged`: the numbers of the verse's words in
    /// the tagged edition.
    private func applyStrongResolve(_ result: ResolveStrongsResult, tagged: TaggedTwin.Numbers? = nil) {
        isResolvingStrongs = false
        if let link = result.link {
            // Those of a tagged word keep their order, as when that one is tapped.
            let areTagged = tagged?.own.values.contains(result.hits.map(\.strong)) ?? false
            applyWordLink(link, hits: areTagged ? result.hits : Self.preferringContentWords(result.hits, store: store))
            return
        }
        // The interlinear is asked by the code alone and answers with every place the verse has
        // it, those with Spanish first: a number tapped over «•» took another one's word.
        let ownWord = tappedNumberWord
        let hits = ownWord.map { Self.hits(result.hits, standingFor: $0) } ?? result.hits
        // Keep the Spanish the user actually tapped (or typed). Interlinear blu may
        // differ slightly (deleitarás vs deleitate); never replace with morph junk.
        let bluSpanish = hits
            .map(\.spanish)
            .first(where: { StrongResolve.isPlausibleSpanishGloss($0) })
        let userSpanish = QueryNormalizer.preferredSpanishHeadword(
            [alone == nil ? selectedWord : nil, bluSpanish, ownWord == nil ? result.word : nil].compactMap { $0 }
                .filter { StrongResolve.isPlausibleSpanishGloss($0) }
        )
        strongHits = hits.map { hit in
            var h = hit
            if !StrongResolve.isPlausibleSpanishGloss(h.spanish) {
                h.spanish = userSpanish ?? ""
            } else if let u = userSpanish, StrongResolve.scoreTokenMatch(word: u, spanish: h.spanish) >= 70 {
                // Prefer the surface form from the reading Bible when it matches the blu gloss
                h.spanish = u
            }
            if StrongResolve.isMorphologyCode(h.translit) || StrongResolve.isDottedAnalyticalMorph(h.translit) {
                h.translit = ""
            }
            // Never surface morph codes as "original script"
            if StrongResolve.isMorphologyCode(h.greek) || StrongResolve.isDottedAnalyticalMorph(h.greek) {
                h.greek = ""
            }
            return h
        }
        // If reverse Strong lookup left empty hits, keep at least the code
        if strongHits.isEmpty, let code = StrongResolve.normalizeStrong(result.word)
            ?? strongCode.flatMap({ StrongResolve.normalizeStrong($0) }) {
            strongHits = [
                StrongHit(
                    strong: code,
                    spanish: userSpanish ?? "",
                    greek: "",
                    translit: "",
                    sourceModule: result.interlinearTitle
                ),
            ]
        }
        strongResolveNote = result.note.isEmpty ? nil : result.note
        strongHits = Self.preferringContentWords(
            strongHits, store: store, isSmall: selectedWord.map { SmallWords.contains(StrongResolve.normalizeLemma($0)) } ?? false
        )
        if let first = strongHits.first {
            // Windows: Strong code is the lexicon search key — never leave Spanish in the bar
            setLexiconSearchToStrong(first.strong)
        }
        // Spanish is for the word card / dictionary only — never for lexiconQueryField
        if alone != nil {
            // Diccionario stays on its word.
        } else if let u = userSpanish {
            selectedWord = u
        } else if let blu = strongHits.map(\.spanish).first(where: { StrongResolve.isPlausibleSpanishGloss($0) }) {
            selectedWord = blu
        }
        rememberCurrentDictionaryQuery()
        rememberCurrentLexiconQuery()
        persist()
    }

    /// A word without a number: the entry of the prefix it is, or of the word it goes with, if any.
    private func applyWordLink(_ link: WordLink, hits: [StrongHit]) {
        strongHits = hits
        strongResolveNote = link.sentence
        strongCode = nil
        lexiconQueryField = ""
        if let first = strongHits.first { setLexiconSearchToStrong(first.strong) }
        selectedWord = link.word
        studiedLink = StudiedLink(link: link, code: strongCode)
        rememberCurrentDictionaryQuery()
        rememberCurrentLexiconQuery()
        persist()
    }

    /// Own tags of the tapped word in the reading Bible's Strong-tagged edition of the same
    /// text (TaggedTwin; the Bible itself when it carries own tags); nil when the verses differ too
    /// much, or the word is untagged there. And those of the verse's own words. nil without a twin.
    @MainActor
    private func twinCodesForTap(
        store: ModuleStore,
        book b: Int,
        chapter c: Int,
        tokens: [VerseToken],
        wordIndex: Int?,
        verseNumber: Int
    ) async -> (codes: [String]?, verse: TaggedTwin.Numbers, title: String)? {
        guard let wordIndex, let biblePath = activeBiblePath else { return nil }
        let readingWords = tokens.filter(\.isTappableWord).map(\.text)
        guard wordIndex < readingWords.count else { return nil }
        let bibles = store.modules(of: .bible)
        let twinPath = await Task.detached(priority: .userInitiated) {
            TaggedTwinResolver.shared.twin(for: biblePath, among: bibles)
        }.value
        guard let twinPath, !Task.isCancelled,
              let printed = try? await store.loadVerseRawAsync(modulePath: twinPath, book: b, chapter: c, verse: verseNumber)
        else { return nil }
        let raw = StrongSlips.corrected(raw: printed, book: b, chapter: c, verse: verseNumber)
        let codes = TaggedTwin.codesForTap(readingWords: readingWords, wordIndex: wordIndex, twinRaw: raw)
            ?? Self.bodyOnlyTwinCodes(tokens: tokens, wordIndex: wordIndex, twinRaw: raw)
        let own = codes == nil ? Self.ownWords(tokens, tapped: wordIndex)?.words ?? [] : []
        let title = bibles.first(where: { $0.path == twinPath }).map { $0.title.isEmpty ? $0.filename : $0.title }
            ?? (twinPath as NSString).lastPathComponent
        return (codes, TaggedTwin.numbers(readingWords: own, twinRaw: raw), title)
    }

    /// Second try for a verse with section titles: when the whole verse does not line up with
    /// the twin (a heading the twin lacks sinks a short verse under the overlap bar), align the
    /// verse's own words alone. Only for a tap on a verse word, never on a title word.
    static func bodyOnlyTwinCodes(tokens: [VerseToken], wordIndex: Int, twinRaw: String) -> [String]? {
        let tappable = tokens.filter(\.isTappableWord)
        guard wordIndex < tappable.count, tappable.contains(where: { $0.titleIndex != nil }),
              tappable[wordIndex].titleIndex == nil else { return nil }
        let bodyIndex = tappable[..<wordIndex].filter { $0.titleIndex == nil }.count
        let bodyWords = tappable.filter { $0.titleIndex == nil }.map(\.text)
        return TaggedTwin.codesForTap(readingWords: bodyWords, wordIndex: bodyIndex, twinRaw: twinRaw)
    }

    /// The verse's own words, without those of its section titles, and which of them was tapped.
    static func ownWords(_ tokens: [VerseToken], tapped wordIndex: Int?) -> ReadingWord? {
        let words = tokens.filter(\.isTappableWord)
        guard let wordIndex, words.indices.contains(wordIndex), words[wordIndex].titleIndex == nil else { return nil }
        var reading = ReadingWord(words: [], index: words[..<wordIndex].count { $0.titleIndex == nil })
        for token in tokens where token.titleIndex == nil {
            if token.isTappableWord {
                reading.words.append(token.text)
                let codes = token.numberIsGuessed ? [] : token.strongCodes.compactMap(StrongResolve.normalizeStrong)
                if !codes.isEmpty { reading.tagged.own[reading.words.count - 1] = TaggedTwin.primaryFirst(codes) }
            } else if token.kind == .punctuation, ReadingWord.marks.contains(token.text), !reading.words.isEmpty {
                reading.ends.insert(reading.words.count - 1)
            }
        }
        return reading
    }

    /// An interlinear's original word or how it is read: empty where it is only a grammar code.
    private static func withoutMorphology(_ text: String?) -> String {
        guard let text, !StrongResolve.isMorphologyCode(text), !StrongResolve.isDottedAnalyticalMorph(text) else { return "" }
        return text
    }

    /// Show the twin's codes (content code first) with the interlinear's original word for the
    /// same code when it has one.
    private func applyTwinCodes(_ codes: [String], title: String, word: String, enrichFrom hits: [StrongHit]) {
        strongHits = codes.map { code in
            let same = hits.first { StrongNormalizer.normalize($0.strong) == StrongNormalizer.normalize(code) }
            return StrongHit(
                strong: code,
                spanish: word,
                greek: Self.withoutMorphology(same?.greek),
                translit: Self.withoutMorphology(same?.translit),
                sourceModule: title
            )
        }
        strongResolveNote = nil
        isResolvingStrongs = false
        if let first = codes.first {
            setLexiconSearchToStrong(first)
        }
        rememberCurrentDictionaryQuery()
        rememberCurrentLexiconQuery()
        persist()
    }

    /// Universal for **every** lexicon module (Strong, Swanson, Chávez, Tuggy, Multilexico, …):
    /// merge lemma + pronunciation into study state. Never replaces the Spanish word the
    /// user is studying when it is already a plausible gloss.
    private func fillSpanishAndOriginalFromLexiconEntry(_ entry: DictEntry) {
        let plain = entry.plain
        guard !plain.isEmpty else { return }

        let glosses = entry.glosses.isEmpty
            ? StrongResolve.extractSpanishGlossesFromLexiconPlain(plain)
            : entry.glosses
        let original: String = {
            if !entry.originalScript.isEmpty { return entry.originalScript }
            return StrongResolve.extractOriginalHeadwordFromLexiconPlain(plain) ?? ""
        }()
        let translit: String = {
            if let sound = HebrewParticle.sound(StrongNormalizer.normalize(entry.topic)) { return sound }
            if !entry.pronunciation.isEmpty,
               StrongResolve.isPlausibleTranslitToken(entry.pronunciation) {
                return entry.pronunciation
            }
            return StrongResolve.extractTranslitFromLexiconPlain(plain) ?? ""
        }()

        // Never invent a different Spanish headword when the user already has one
        let keepSpanish = wordOfNumber.flatMap { StrongResolve.isPlausibleSpanishGloss($0) ? $0 : nil }
        if keepSpanish == nil, alone == nil, let first = glosses.first {
            selectedWord = first
        }

        let code = strongCode
            ?? strongHits.first.flatMap { StrongResolve.normalizeStrong($0.strong) }
            ?? (StrongNormalizer.looksLikeStrong(entry.topic) ? StrongNormalizer.normalize(entry.topic) : nil)

        let spanishForHit = keepSpanish ?? (alone == nil ? selectedWord : nil) ?? glosses.first ?? ""

        if strongHits.isEmpty {
            if let code {
                strongHits = [
                    StrongHit(
                        strong: code,
                        spanish: spanishForHit,
                        greek: original,
                        translit: translit,
                        sourceModule: ""
                    ),
                ]
            }
        } else {
            // Update EVERY hit’s original/pronunciation from this module (module switch)
            strongHits = strongHits.map { hit in
                var h = hit
                // Keep the Spanish under study
                if let keepSpanish {
                    h.spanish = keepSpanish
                } else if !StrongResolve.isPlausibleSpanishGloss(h.spanish) {
                    h.spanish = spanishForHit
                }
                if !original.isEmpty {
                    h.greek = original
                }
                if !translit.isEmpty {
                    h.translit = translit
                }
                return h
            }
        }
        // Re-assert Strong bar so module switches never drop the code
        if let code {
            setLexiconSearchToStrong(code)
        }
        rememberCurrentLexiconQuery()
        rememberCurrentDictionaryQuery()
    }

    /// Map Spanish word → Strong’s using the **silent** interlinear map module.
    /// Reading Bible stays RV1960; iRV is only opened as SQLite lookup (never the UI text).
    /// `tokens`: the verse's as they stood when the `wordIndex`-th word was tapped.
    @MainActor
    private func resolveStrongsForCurrentSelection(
        word: String,
        surfaceWord: String? = nil,
        wordIndex: Int?,
        verseNumber: Int,
        tokens: [VerseToken] = [],
        preferEnrichOnly: Bool,
        numberIsGuessed: Bool = false
    ) async {
        guard let store else {
            isResolvingStrongs = false
            if strongCode == nil {
                strongResolveNote = "Catálogo no listo."
            }
            return
        }

        // Refresh silent map if missing
        if activeInterlinearPath == nil
            || !store.modules.contains(where: { $0.path == activeInterlinearPath }) {
            resolveInterlinearMapModule(from: store)
        }

        let bibles = store.modules(of: .bible)
        var candidates: [ModuleInfo] = []
        // 1) Wired silent map (iRV) — always first
        if let ip = activeInterlinearPath,
           let mod = bibles.first(where: { $0.path == ip }) {
            candidates.append(mod)
        }
        // 2) Other ranked interlinears (backup)
        for mod in StrongResolve.rankedInterlinearModules(bibles) {
            if !candidates.contains(where: { $0.path == mod.path }) {
                candidates.append(mod)
            }
        }
        // 3) If reading Bible itself has Strong tags, include as last resort
        if let ap = activeBiblePath,
           let active = bibles.first(where: { $0.path == ap }),
           active.hasStrongs || isStudyBible(path: ap),
           !candidates.contains(where: { $0.path == ap }) {
            candidates.append(active)
        }

        let probeWord = surfaceWord?.isEmpty == false ? (surfaceWord ?? word) : word, isTyped = wordSource == .typed

        // The Strong-tagged edition of the same text answers first (TaggedTwin): its own tag for
        // this exact word beats any interlinear guess. The interlinear only adds the original
        // word for display.
        let (tapBook, tapChapter, bible) = (book, chapter, activeBiblePath)
        let twin = await twinCodesForTap(
            store: store, book: tapBook, chapter: tapChapter, tokens: tokens, wordIndex: wordIndex, verseNumber: verseNumber
        )
        // A newer tap cancelled this one: no interlinear lookups behind it on the serial queue.
        guard !Task.isCancelled else { return }
        if let twin, let codes = twin.codes {
            var enrich: [StrongHit] = []
            if !candidates.isEmpty {
                enrich = (try? await store.resolveStrongsAsync(
                    bookNumber: tapBook,
                    chapter: tapChapter,
                    verse: verseNumber,
                    word: probeWord,
                    wordIndex: nil,
                    interlinearModules: candidates
                ))?.hits ?? []
            }
            guard !Task.isCancelled else { return }
            let stillSelected = selectedWord == nil
                || selectedWord?.caseInsensitiveCompare(word) == .orderedSame
                || (surfaceWord.map { selectedWord?.caseInsensitiveCompare($0) == .orderedSame } ?? false)
            guard stillSelected else { return }
            applyTwinCodes(codes, title: twin.title, word: word, enrichFrom: enrich)
            return
        }

        guard !candidates.isEmpty else {
            isResolvingStrongs = false
            strongResolveNote = "Falta un mapa Strong en Módulos: «RV1960+ / con números Strong» o iRV 1960+. Siga leyendo Reina Valera 1960; Espada usa el mapa solo en segundo plano."
            return
        }

        do {
            var reading = Self.ownWords(tokens, tapped: wordIndex)
            if let twin, twin.verse != .init() { reading?.tagged = twin.verse }
            // A Bible in Hebrew: the interlinear has the same words, each with its number.
            if !preferEnrichOnly, HebrewText.isHebrew(word), let hebrew = reading,
               let found = try await store.resolveHebrewAsync(
                   hebrew, of: bible, book: tapBook, chapter: tapChapter, verse: verseNumber, maps: candidates,
                   dictionaries: StrongRenderings.sources(among: store.modules(of: .lexicon), current: activeLexiconPath)
               ) {
                guard !Task.isCancelled, selectedWord == word else { return }
                applyTwinCodes(found.hits.map(\.strong), title: found.interlinearTitle, word: word, enrichFrom: found.hits)
                return
            }
            // Try surface form, cleaned form, and with/without wordIndex until we get hits
            var result = try await store.resolveStrongsAsync(
                bookNumber: tapBook,
                chapter: tapChapter,
                verse: verseNumber,
                word: probeWord,
                wordIndex: wordIndex, reading: reading, isTyped: isTyped,
                interlinearModules: candidates
            )
            if result.isEmpty, probeWord.caseInsensitiveCompare(word) != .orderedSame {
                result = try await store.resolveStrongsAsync(
                    bookNumber: tapBook,
                    chapter: tapChapter,
                    verse: verseNumber,
                    word: word,
                    wordIndex: wordIndex, reading: reading, isTyped: isTyped,
                    interlinearModules: candidates
                )
            }
            // Positional index from plain RV often misaligns with interlinear — retry without index
            if result.isEmpty, wordIndex != nil {
                result = try await store.resolveStrongsAsync(
                    bookNumber: tapBook,
                    chapter: tapChapter,
                    verse: verseNumber,
                    word: probeWord,
                    wordIndex: nil, reading: reading, isTyped: isTyped,
                    interlinearModules: candidates
                )
            }
            if result.isEmpty, wordIndex != nil, probeWord.caseInsensitiveCompare(word) != .orderedSame {
                result = try await store.resolveStrongsAsync(
                    bookNumber: tapBook,
                    chapter: tapChapter,
                    verse: verseNumber,
                    word: word,
                    wordIndex: nil, reading: reading, isTyped: isTyped,
                    interlinearModules: candidates
                )
            }
            // No map has it, or none has the right number for it: a Bible worded in its own way, that has no numbers.
            if !preferEnrichOnly, let reading, let bible,
               let found = await deducedNumber(
                   of: word, reading, in: bible, book: tapBook, chapter: tapChapter, verse: verseNumber, store: store, maps: candidates, insteadOf: result
               ) {
                result = found
            }
            guard !Task.isCancelled else { return }
            guard selectedWord == nil || isStudying(word) || surfaceWord.map(isStudying) ?? false else { return }
            if result.isEmpty, !preferEnrichOnly {
                result.link = WordLink(kind: .unnumbered, language: .hebrew, word: word)
            }

            if preferEnrichOnly {
                // The word has its own numbers, and they stand: the interlinear adds the original
                // word to them. (Its list for the word had the article first, or another number
                // altogether, and Léxico opened that.) One it only has from the word before gives
                // way, unless the interlinear has it for this word too, or nothing.
                // (Or knows what it is, without a number.)
                let linked = strongHits.map(\.strong)
                let found = Set(result.hits.map { StrongNormalizer.normalize($0.strong) })
                if !numberIsGuessed || (result.link == nil && (found.isEmpty || !found.isDisjoint(with: linked.map(StrongNormalizer.normalize)))) {
                    applyTwinCodes(linked, title: activeBibleTitle ?? "", word: word, enrichFrom: result.hits)
                } else {
                    applyStrongResolve(result, tagged: reading?.tagged)
                }
                return
            }

            applyStrongResolve(result, tagged: reading?.tagged)
            // Always push Strong into the bar after a successful map
            if let code = strongHits.first?.strong {
                setLexiconSearchToStrong(code)
            }
        } catch is CancellationError {
            return
        } catch {
            isResolvingStrongs = false
            if strongHits.isEmpty, strongCode == nil {
                strongResolveNote = error.localizedDescription
            }
        }
    }

    /// The number that a Bible without any gives a word as a whole, where that is plain, and the
    /// original that it stands for in the verse. Opened for the first time, that Bible has to be
    /// learned from: the word's own article does not wait for that. nil where the maps' `result` stands.
    @MainActor
    private func deducedNumber(
        of word: String, _ reading: ReadingWord, in bible: String, book b: Int, chapter c: Int, verse v: Int, store: ModuleStore, maps: [ModuleInfo],
        insteadOf result: ResolveStrongsResult
    ) async -> ResolveStrongsResult? {
        let bibles = store.modules(of: .bible)
        let match = result.isEmpty ? nil : WordNumbers.Match(
            codes: result.hits.map { StrongNormalizer.normalize($0.strong) },
            isTheWord: result.link == nil && result.hits.contains { StrongResolve.normalizeLemma($0.spanish) == StrongResolve.normalizeLemma(word) }
        )
        guard let found = await wordNumbers.number(
            at: reading.index, in: reading.words, of: bible, book: b, chapter: c, verse: v, among: bibles, against: match,
            meanwhile: { await self.reloadDictionary() }
        ) else { return nil }
        let there = try? await store.resolveStrongsAsync(
            bookNumber: b, chapter: c, verse: v, word: found.code, wordIndex: nil, interlinearModules: maps
        )
        let original = there?.hits.first { StrongNormalizer.normalize($0.strong) == found.code && !$0.greek.isEmpty }
        let title = found.map.title.isEmpty ? found.map.filename : found.map.title
        let hit = StrongHit(
            strong: found.code, spanish: word, greek: Self.withoutMorphology(original?.greek), translit: Self.withoutMorphology(original?.translit), sourceModule: title
        )
        let name = bibles.first { $0.path == bible }.map { $0.abbreviation.isEmpty ? $0.title : $0.abbreviation.replacingOccurrences(of: "*", with: "") }
        let link = WordLink(kind: .deduced, language: found.code.hasPrefix("G") ? .greek : .hebrew, word: word, bible: name, places: found.places)
        return ResolveStrongsResult(word: word, hits: [hit], interlinearPath: found.map.path, interlinearTitle: title, note: link.sentence, link: link)
    }

    func clearSelection() {
        // What is still being looked up for the old word would put it back.
        studyLoadTask?.cancel()
        studiedWordReload?.cancel()
        dictionaryLoadGeneration &+= 1
        dictionaryBridge = nil
        selectedWord = nil
        alone = nil
        wordCameWithNumber = false
        studiedToken = nil
        studiedLink = nil
        strongCode = nil
        strongHits = []
        strongResolveNote = nil
        isResolvingStrongs = false
        isLoadingLexicon = false
        isLoadingDictionary = false
        lexiconQueryField = ""
        dictionaryResults = []
        lexiconEntry = nil
        lexiconNeedsStrongsBible = false
        dictionaryAvailability = [:]
        lexiconAvailability = [:]
        probedAvailability.dictionary = nil
        probedAvailability.lexicon = nil
        // A probe still running for the old word would put its badges back: replace it (the
        // new one finds no word and keeps the commentaries' map when the verse is the same).
        scheduleAvailabilityProbe()
        persist()
    }

    /// What `searchDictionary` searches; anything else (morphology codes, bare numbers) it refuses.
    static func canSearchDictionary(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty
            && (StrongResolve.isPlausibleSpanishGloss(trimmed) || StrongResolve.looksLikeStrongCode(trimmed))
    }

    func searchDictionary(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard Self.canSearchDictionary(trimmed) else {
            dictionaryError = "«\(trimmed)» no parece español (¿código de morfología?). Escriba la palabra de la Biblia."
            return
        }
        if Self.isLexiconCode(trimmed) { return searchLexicon(trimmed, in: .dictionary) }
        let cleaned = QueryNormalizer.preferredSpanishHeadword(
            QueryNormalizer.dictionaryVariants(trimmed)
        ) ?? trimmed
        // Léxico stays on the number it has, which is not that of another word. («Amo» is one, for the number of «amó».)
        let isOfNumber = Self.isSame(wordOfNumber, cleaned)
            && (wordOfNumber?.lowercased() == cleaned.lowercased() || DictionarySearch.isVerb(wordOfNumber ?? "") == DictionarySearch.isVerb(cleaned))
        alone = lexiconStrongForSearchBar == nil || isOfNumber ? nil : .word
        wordCameWithNumber = false
        selectedWord = cleaned
        wordSource = .typed
        // The word marked in the verse is no longer the one studied.
        studiedToken = nil
        studiedLink = nil
        selectionSource = .search
        focusedTab = .dictionary
        focusToken = UUID()
        rememberCurrentDictionaryQuery()
        persist()
        scheduleStudyReload {
            await self.reloadDictionary()
            guard !Task.isCancelled else { return }
            // Its entry was still being read, from another lexicon or at launch: this stopped it.
            if self.lexiconEntry == nil, self.lexiconStrongForSearchBar != nil {
                await self.reloadLexicon()
                guard !Task.isCancelled else { return }
            }
            self.scheduleAvailabilityProbe()
        }
    }

    /// A Strong number (H3068, G25 …), which Léxico's search looks up directly.
    static func isLexiconCode(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return StrongNormalizer.looksLikeStrong(trimmed) || StrongResolve.looksLikeStrongCode(trimmed)
    }

    /// `tab`: a number typed in Diccionario is looked up there as well, not the word before it.
    func searchLexicon(_ query: String, in tab: AppTab = .lexicon) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        studiedToken = nil
        studiedLink = nil
        wordPlace = nil

        let isStrong = Self.isLexiconCode(trimmed)
        if isStrong {
            let isItsOwn = isOfTheWord(StrongNormalizer.normalize(trimmed))
            if tab == .dictionary || wordCameWithNumber && !isItsOwn { selectedWord = nil }
            setLexiconSearchToStrong(trimmed)
            if let linked = spanishGlossLinkedToStrong(strongCode ?? trimmed) {
                selectedWord = linked
                wordSource = sourceOnPage
                wordPlace = WordPlace(book: book, chapter: chapter, verse: verse, bible: activeBiblePath)
                alone = nil
            } else {
                alone = isItsOwn || selectedWord == nil ? nil : .number
            }
            if alone == nil, !isItsOwn || selectedWord == nil { wordCameWithNumber = true }
            strongHits = [
                StrongHit(
                    strong: strongCode ?? trimmed,
                    spanish: alone == nil ? selectedWord ?? "" : "",
                    greek: "",
                    translit: "",
                    sourceModule: ""
                ),
            ]
            strongResolveNote = nil
            isResolvingStrongs = true
        } else {
            // Typed Spanish: keep Spanish as selectedWord for the card; clear bar until Strong maps
            let cleaned = QueryNormalizer.preferredSpanishHeadword(
                QueryNormalizer.dictionaryVariants(trimmed)
            ) ?? trimmed
            selectedWord = cleaned
            wordSource = .typed
            alone = nil
            wordCameWithNumber = false
            strongCode = nil
            strongHits = []
            strongResolveNote = nil
            isResolvingStrongs = true
            lexiconQueryField = ""
        }
        // (A number is no word typed, for which Diccionario would look in its index too.)
        selectionSource = isStrong ? .strongTap : .search
        lexiconEntry = nil
        lexiconError = nil
        isLoadingLexicon = true
        if tab == .dictionary {
            // Until Léxico has the number's word: not the article of the word before, nor one still on its way.
            dictionaryLoadGeneration &+= 1
            dictionaryResults = []
            dictionaryError = nil
            isLoadingDictionary = true
        }
        focusedTab = tab
        focusToken = UUID()
        rememberCurrentLexiconQuery()
        persist()
        let resolveCode = isStrong ? (strongCode ?? StrongNormalizer.normalize(trimmed)) : nil
        let resolveVerse = verse
        scheduleStudyReload {
            if let resolveCode {
                await self.enrichFromStrongCode(resolveCode, verseNumber: resolveVerse)
                guard !Task.isCancelled else { return }
                self.setLexiconSearchToStrong(resolveCode)
            }
            await self.reloadLexicon()
            guard !Task.isCancelled else { return }
            if let code = self.lexiconStrongForSearchBar {
                self.setLexiconSearchToStrong(code)
            }
            await self.reloadDictionary()
            guard !Task.isCancelled else { return }
            self.scheduleAvailabilityProbe()
        }
    }

    // MARK: - Loaders

    @MainActor
    func reloadChapter() async {
        guard let store, let path = activeBiblePath else {
            chapterVerses = []
            selectedVerseTokens = []
            chapterError = "Seleccione una Biblia en el menú de módulos."
            return
        }
        // File may have been deleted mid-import crash
        guard FileManager.default.fileExists(atPath: path) else {
            chapterVerses = []
            selectedVerseTokens = []
            chapterError = "El módulo de Biblia ya no está. Elija otro en el menú."
            activeBiblePath = nil
            return
        }
        // Hold the requested verse so a mid-load UI update cannot drift the place.
        let requestedBook = book
        let requestedChapter = chapter
        let requestedVerse = verse
        let chapterKey = "\(path)|\(requestedBook)|\(requestedChapter)"

        // Already showing this chapter (e.g. BibleView.task + setActiveModule raced).
        if lastPresentedChapterKey == chapterKey, !chapterVerses.isEmpty {
            return
        }
        // Another reload of the same key is already in flight.
        if loadingChapterKey == chapterKey {
            return
        }
        loadingChapterKey = chapterKey
        defer {
            if loadingChapterKey == chapterKey {
                loadingChapterKey = nil
            }
        }

        // Cache hit → no spinner (instant prev/next / revisit)
        let wasCached = store.chapterCache.verse(
            for: path, book: requestedBook, chapter: requestedChapter
        ) != nil
        if !wasCached {
            isLoadingChapter = true
        }
        chapterError = nil
        defer { isLoadingChapter = false }
        do {
            let loaded = try await store.loadChapterAsync(
                modulePath: path, book: requestedBook, chapter: requestedChapter
            )
            // If something else navigated while loading, don't clobber the new place.
            guard book == requestedBook, chapter == requestedChapter,
                  activeBiblePath == path else { return }
            chapterVerses = loaded
            lastPresentedChapterKey = chapterKey
            if chapterVerses.isEmpty {
                chapterError = "No hay versículos en este capítulo para esta Biblia."
            } else {
                // Same book/chapter; if this version has fewer verses, clamp to last
                // available (still the same chapter — never jump books).
                if !chapterVerses.contains(where: { $0.verse == requestedVerse }) {
                    verse = chapterVerses.map(\.verse).max() ?? requestedVerse
                    persist()
                } else {
                    verse = requestedVerse
                }
            }
            // Tokenize the selected verse so study taps work immediately on plain RV1960
            // (previously tokens stayed empty until the user re-selected the verse).
            selectedVerseTokens = []
            ensureTokensForSelectedVerse()
            // Of a translation without numbers, those of its words, for when one is tapped.
            if selectedVerseTokens.contains(where: { WordNumbers.key($0.text) != nil }) {
                wordNumbers.prepare(path, among: store.modules(of: .bible))
            }
            // Warm neighbors for snappy ‹ › flips (utility I/O, cancelled on next jump)
            scheduleNeighborPrefetch(store: store, path: path, book: requestedBook, chapter: requestedChapter)
            // Companion Spanish is optional study sugar — never block version switch / UI.
            Task(priority: .utility) { @MainActor in
                await self.reloadCompanionSpanishChapter()
            }
        } catch is CancellationError {
            return
        } catch {
            chapterVerses = []
            selectedVerseTokens = []
            lastPresentedChapterKey = nil
            chapterError = error.localizedDescription
            companionVerseSpanish = [:]
        }
    }

    /// Prefetch previous + next chapter into RAM cache (does not change UI location).
    private func scheduleNeighborPrefetch(store: ModuleStore, path: String, book: Int, chapter: Int) {
        prefetchTask?.cancel()
        var pairs: [(book: Int, chapter: Int)] = []
        // Next
        if let info = BibleBooks.book(number: book) {
            if chapter < info.chapters {
                pairs.append((book, chapter + 1))
            } else if book < 66 {
                pairs.append((book + 1, 1))
            }
        }
        // Previous
        if chapter > 1 {
            pairs.append((book, chapter - 1))
        } else if book > 1, let prev = BibleBooks.book(number: book - 1) {
            pairs.append((book - 1, prev.chapters))
        }
        guard !pairs.isEmpty else { return }
        prefetchTask = Task(priority: .utility) {
            // Let the current frame settle before background I/O
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            store.prefetchChapters(modulePath: path, pairs: pairs)
        }
    }

    /// Load clean Spanish from companion RV1960 (same book/chapter as study Bible).
    @MainActor
    func reloadCompanionSpanishChapter() async {
        guard let store else {
            companionVerseSpanish = [:]
            return
        }
        // Re-resolve if missing
        if companionSpanishBiblePath == nil || companionSpanishBiblePath == activeBiblePath {
            resolveCompanionSpanishBible(from: store)
        }
        guard let cPath = companionSpanishBiblePath,
              cPath != activeBiblePath,
              FileManager.default.fileExists(atPath: cPath) else {
            companionVerseSpanish = [:]
            return
        }
        do {
            let rows = try await store.loadChapterAsync(modulePath: cPath, book: book, chapter: chapter)
            var map: [Int: String] = [:]
            for row in rows {
                // Prefer fully cleaned plain Spanish
                let plain = row.plain.isEmpty ? ESwordText.versePlain(row.body, rtfCell: row.bodyIsRTF) : row.plain
                if !plain.isEmpty {
                    map[row.verse] = plain
                }
            }
            companionVerseSpanish = map
            if companionBibleLabel == nil,
               let mod = store.modules.first(where: { $0.path == cPath }) {
                companionBibleLabel = mod.displayName
            }
        } catch {
            companionVerseSpanish = [:]
        }
    }

    /// Launch-safe chapter load: on failure, try a smaller non-interlinear Bible.
    @MainActor
    func reloadChapterSafely() async {
        await reloadChapter()
        if chapterError == nil, !chapterVerses.isEmpty { return }
        guard let store else { return }
        let bibles = store.modules(of: .bible)
        // Prefer a plain Spanish Bible for recovery (smaller memory footprint)
        let fallback = bibles.first(where: { mod in
            let hay = (mod.title + mod.abbreviation + mod.filename).lowercased()
            return !hay.contains("interlineal") && !hay.contains("strong")
        }) ?? bibles.first
        if let fallback, fallback.path != activeBiblePath {
            activeBiblePath = fallback.path
            persist()
            await reloadChapter()
        }
    }

    /// Low-memory / jetsam pressure: drop non-essential study payloads (keep BCV + module paths).
    ///
    /// The chapter on screen stays whole, under its key, with the study verse's words: it is
    /// what the reader shows, nothing loads it again, and it is small. Cut to the verses
    /// around the selection, a long chapter ended early in the book view — after a page turn
    /// the selection is still verse 1, so it ended at verse 9 — and the next page turn went
    /// on to the next chapter (Kevin, 2026-12-06). Without its key, the book took the verses
    /// still on screen during a chapter turn for the next chapter's. Its companion Spanish
    /// text stays too: with the chapter kept, nothing would load that again either.
    @MainActor
    func handleMemoryPressure() {
        prefetchTask?.cancel()
        navigationTask?.cancel()
        readingTask?.cancel()
        availabilityTask?.cancel()
        lastCommentaryKey = nil
        loadingChapterKey = nil
        store?.chapterCache.shrink(to: 2)
        wordNumbers.shrink(to: 1)
        dictionaryResults = []
        lexiconEntry = nil
        commentaryEntries = []
        commentaryAvailability = [:]
        dictionaryAvailability = [:]
        lexiconAvailability = [:]
        probedAvailability = (nil, nil, nil)
        store?.handleMemoryPressure()
    }

    /// Tokenize only the selected verse (avoids thousands of SwiftUI buttons per chapter).
    func ensureTokensForSelectedVerse() {
        guard let store,
              let row = chapterVerses.first(where: { $0.verse == verse }) else {
            selectedVerseTokens = []
            return
        }
        // With its section titles marked: their words stay in the verse's one word list.
        let raw = row.markedRaw ?? row.raw
        var tokens = store.tokenizeVerse(raw: raw, verse: row.verse, titleMarks: row.markedRaw != nil)
        // A number may be printed for another one. In the text it stays as it is, and opens the one meant.
        let meant = StrongSlips.corrected(raw: raw, book: book, chapter: chapter, verse: row.verse)
        if meant != raw {
            let right = store.tokenizeVerse(raw: meant, verse: row.verse, titleMarks: row.markedRaw != nil)
            for i in tokens.indices where right.count == tokens.count {
                if tokens[i].kind != .strong { tokens[i].strongCodes = right[i].strongCodes }
                else if tokens[i].text != right[i].text { tokens[i].strongCodes = [right[i].text] }
            }
        }
        selectedVerseTokens = tokens
    }

    /// The word tap the dictionary's Strong bridge serves: the word as tapped, that tap's codes
    /// (content code first) and how it shows in `selectedWord` after the headword clean-up.
    /// Kept across verse moves, module switches and launches, and while a number is looked up; a typed search ends it.
    private struct DictionaryBridgeInput: Codable, Equatable {
        var tap: UInt64
        let word: String
        let codes: [String]
        var shownAs: String
        /// Where the interlinear is to be asked for that word. Not for a small one, nor one whose number is another word's.
        var place: WordPlace?
        /// What it has there, once it was asked.
        var wordThere: InterlinearWord?
    }

    private var dictionaryBridge: DictionaryBridgeInput? {
        didSet { if dictionaryBridge != oldValue { defaults.set(dictionaryBridge.flatMap { try? JSONEncoder().encode($0) }, forKey: Keys.wordTapped) } }
    }

    private struct WordPlace: Codable, Equatable { let book: Int, chapter: Int, verse: Int, bible: String? }
    /// Where the word studied stands; nil if it is not of a verse.
    @ObservationIgnored private var wordPlace: WordPlace?
    /// Bumped by every word tap (a new tap on the same word in another verse has other codes).
    private var wordTapSerial: UInt64 = 0
    /// Newest dictionary reload: an older one (a tap's reload still bridging when the user
    /// switches dictionaries) never writes its results.
    private var dictionaryLoadGeneration: UInt64 = 0

    /// The number that a dictionary with its entries under them, as Vine, is asked for. (Nobody looked for
    /// that of a word typed.)
    private var dictionaryNumber: String? { alone == .word ? nil : lexiconStrongForSearchBar }

    /// Those that the word studied has in its verse.
    private var numbersOfWord: [String] { dictionaryBridge?.shownAs == selectedWord ? dictionaryBridge?.codes ?? [] : [] }

    /// One search, for the dictionary open and for the dots of all: the word studied, or else the Spanish of its number.
    private var dictionarySearch: DictionarySearch {
        let word = ([selectedWord ?? ""] + (alone == nil ? strongHits.map(\.spanish) : [])).first(where: StrongResolve.isPlausibleSpanishGloss)
        return DictionarySearch(word ?? "", isEnglish: wordSource == .english, isTyped: wordSource == .typed, numbers: numbersOfWord)
    }

    /// Of the words of the Bible open. (By the chapter: a verse may have none that tells.)
    private var sourceOnPage: WordSource {
        chapterVerses.contains { $0.raw.contains(" the ") || $0.raw.contains(" and ") } ? .english : .spanish
    }

    /// What the entries in Diccionario answer: while it is the same, they stay.
    private var dictionaryKey: [String] {
        [activeDictionaryPath ?? "", "\(store?.catalogGeneration ?? 0)", dictionarySearch.word ?? "", wordSource.rawValue, dictionaryBridge?.word ?? ""]
            + (dictionaryBridge?.codes ?? [])
    }

    /// Whether they are for what is studied now. (An entry found by the number is another one for another number.)
    private var isDictionaryCurrent: Bool {
        lastDictionaryKey == dictionaryKey || lastDictionaryKey == dictionaryKey + byNumber(dictionaryNumber)
    }

    private func byNumber(_ number: String?) -> [String] { ["|", number ?? ""] }

    /// Start, keep or end the bridge input for this reload (see `DictionaryBridgeInput`).
    private func updateDictionaryBridge() {
        func start() {
            var codes: [String] = []
            for hit in strongHits {
                if let c = StrongResolve.normalizeStrong(hit.strong), !codes.contains(c) {
                    codes.append(c)
                }
            }
            guard let w = selectedWord, !codes.isEmpty else { return dictionaryBridge = nil }
            let plain = StrongResolve.normalizeLemma(w), isSmall = plain.allSatisfy(\.isASCII) && SmallWords.contains(plain, isEnglish: wordSource == .english)
            let isItsNumber = wordLink.map { $0.kind == .deduced || $0.kind == .misprinted } ?? true
            dictionaryBridge = DictionaryBridgeInput(
                tap: wordTapSerial, word: w, codes: TaggedTwin.primaryFirst(codes), shownAs: w, place: isSmall || !isItsNumber ? nil : wordPlace
            )
        }
        switch selectionSource {
        case .wordTap:
            if let b = dictionaryBridge, b.tap == wordTapSerial, b.shownAs == selectedWord {
                return // the same tap, reloaded (dictionary switch)
            }
            start()
        case .search:
            dictionaryBridge = nil
        case .strongTap:
            // A number looked up by itself leaves the word tapped where it was, and so does one of its own.
            let isItsOwn = lexiconStrongForSearchBar.map { dictionaryBridge?.codes.contains($0) == true } ?? false
            if dictionaryBridge?.shownAs == selectedWord, alone == .number || isItsOwn { return }
            if alone == nil { start() } else { dictionaryBridge = nil }
        case .verseChange, .navigation:
            if dictionaryBridge?.shownAs != selectedWord {
                dictionaryBridge = nil
            }
        }
    }

    @MainActor
    /// `quietly`: the same results are being read again (their section titles arrived): the
    /// list stays on screen instead of giving way to «Cargando…», and is replaced once.
    func reloadDictionary(quietly: Bool = false) async {
        updateDictionaryBridge()
        let number = dictionaryNumber
        if !quietly {
            // A word just tapped or typed is looked up, whatever is there.
            let isAskedAnew = selectionSource == .wordTap || selectionSource == .search
            if !isAskedAnew, !dictionaryResults.isEmpty, isDictionaryCurrent { return }
            lastDictionaryKey = nil
        }
        let search = dictionarySearch
        dictionaryLoadGeneration &+= 1
        let generation = dictionaryLoadGeneration
        guard let store, let path = activeDictionaryPath else {
            dictionaryResults = []
            dictionaryError = "Seleccione un diccionario (solo uno a la vez)."
            isLoadingDictionary = false
            return
        }

        guard let primary = search.word ?? number else {
            dictionaryResults = []
            dictionaryError = nil
            isLoadingDictionary = false
            return
        }
        // Keep selectedWord as clean Spanish for UI / badges
        if let word = search.word, word != selectedWord {
            selectedWord = word
            persist()
        }
        let searchedWord = selectedWord
        if dictionaryBridge != nil, let shown = selectedWord {
            dictionaryBridge?.shownAs = shown
        }
        let bridge = dictionaryBridge
        // This is what is answered here, whatever is tapped meanwhile.
        var key = dictionaryKey
        // Still the newest reload, for the same dictionary?
        func isCurrent() -> Bool {
            !Task.isCancelled && generation == dictionaryLoadGeneration && activeDictionaryPath == path
        }

        if !quietly {
            isLoadingDictionary = true
            dictionaryError = nil
        }
        defer {
            if generation == dictionaryLoadGeneration {
                isLoadingDictionary = false
            }
        }
        do {
            var seenTopics = Set<String>()
            var results = try await store.lookupDictionaryAsync(modulePath: path, search: search)
                .filter { seenTopics.insert($0.topic.lowercased()).inserted }
            guard isCurrent() else { return }
            // A typed word whose own topic the search did not find: that topic from the index,
            // found as the Índice finds it, case and accents ignored («amó» → AMO), first.
            // Searched words only (typed in the bar): a tapped «amó» must not open «Amo». (The dots of
            // the other dictionaries do not know of these: no index is built for them.)
            let typed = search.word ?? "", typedKey = DictionaryTopicIndex.key(typed)
            let isTyped = selectionSource == .search && !typedKey.isEmpty
            // The dictionary's own spelling becomes the study word («justificacion» →
            // «justificación»), so a verse move, a relaunch or another dictionary finds it as well
            // (and the dots see it), unless the word changed meanwhile (ⓧ, a tap, another search).
            func respell(_ topic: String) {
                guard selectedWord == searchedWord, selectionSource == .search else { return }
                selectedWord = Self.studySpelling(ofTopic: topic)
                key = dictionaryKey
                rememberCurrentDictionaryQuery()
                persist()
            }
            if isTyped, let own = results.first(where: { DictionaryTopicIndex.key(DictionaryTopicIndex.displayTopic($0.topic)) == typedKey }) {
                // (Only what it lacks: «corazón» stays where the topic is CORAZON, and «fe» where it is «Fe».)
                if QueryNormalizer.folded(typed) == typed.lowercased(), QueryNormalizer.folded(own.topic) != own.topic.lowercased() { respell(own.topic) }
            } else if isTyped {
                if !results.isEmpty, !quietly {
                    // A first index build can take a moment: what spelling found shows now.
                    dictionaryResults = results
                    isLoadingDictionary = false
                }
                let found = await indexTopicEntries(store: store, path: path, word: primary)
                guard isCurrent() else { return }
                if let first = found.first {
                    let topics = Set(found.map { $0.topic.lowercased() })
                    results = found + results.filter { !topics.contains($0.topic.lowercased()) }
                    respell(first.topic)
                }
            }
            // Strong bridge: no article of the tapped word itself → its concept's article first
            // (amó → AMAR, creó → CREACIÓN), tagged «relacionado · G25»; the rest unchanged.
            if let bridge, !results.contains(where: { search.isItself($0.topic) }) {
                if !results.isEmpty, !quietly, wordSource != .english {
                    // The word's own results show now; the concept's article joins them on top.
                    dictionaryResults = results
                    isLoadingDictionary = false
                }
                let bridged = await strongBridgeEntries(store: store, path: path, word: search.lemma ?? bridge.word, codes: bridge.codes)
                guard isCurrent() else { return }
                results = search.results(results, with: bridged, topic: \.topic)
            }
            // Vine has its entries under the numbers.
            var isByNumber = false
            if results.isEmpty, let number, let entry = try await store.dictionaryEntryAsync(modulePath: path, strong: number) {
                guard isCurrent() else { return }
                (results, isByNumber) = ([entry], true)
            }
            // The word of another Bible by what the interlinear has for it: «Huerto», for «jardín» and גַּן. And one in
            // English always: "come" and "pan" are other words in a dictionary in Spanish.
            if results.isEmpty || wordSource == .english, let there = await searchThere(store: store) {
                let entries = try await store.lookupDictionaryAsync(modulePath: path, there: there)
                guard isCurrent() else { return }
                if !entries.isEmpty { (results, isByNumber) = (entries, false) }
            }
            guard isCurrent() else { return }
            // A quiet re-read that found nothing keeps what is on screen.
            if quietly, results.isEmpty { return }
            dictionaryResults = results
            lastDictionaryKey = isByNumber ? key + byNumber(number) : key
            if dictionaryResults.isEmpty {
                dictionaryError = "Sin entrada para «\(primary)»\(search.lemma.map { ", de «\($0)»" } ?? ""). En el menú superior, el punto verde marca diccionarios con coincidencia — pruébelos, u otra forma de la palabra."
            } else if !quietly {
                // Read again when the titles arrive, without the loading screen (once: the
                // quiet re-read does not ask again).
                whenSectionTitlesAreLearned(path: path, kind: .dictionary, alreadyKnown: results.allSatisfy(\.titlesWereKnown)) { [weak self] in
                    guard let self, generation == self.dictionaryLoadGeneration, self.activeDictionaryPath == path else { return }
                    await self.reloadDictionary(quietly: true)
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard isCurrent(), !quietly else { return }
            dictionaryResults = []
            dictionaryError = error.localizedDescription
        }
    }

    /// The articles of the topic `word` names in the dictionary's index, in index order (the
    /// index is built once per module, off the tap IO queue). One article per topic text, as the
    /// spelling probes give: `DictEntry.id` is the topic, and a list needs unique ids.
    @MainActor
    private func indexTopicEntries(store: ModuleStore, path: String, word: String) async -> [DictEntry] {
        guard let idx = try? await TopicIndexStore.shared.index(path: path, prefer: "dictionary") else { return [] }
        var out: [DictEntry] = []
        var seen = Set<String>()
        for row in idx.exactRows(for: word).prefix(8) where seen.insert(row.topic.lowercased()).inserted {
            guard !Task.isCancelled else { break }
            if let e = try? await store.topicEntryAsync(modulePath: path, rowid: row.rowid, prefer: "dictionary"),
               !out.contains(where: { $0.topic.lowercased() == e.topic.lowercased() }) {
                out.append(e)
            }
        }
        return out
    }

    /// A dictionary topic as the study word: its own accents, an ALL-CAPS headword in lower case
    /// («JUSTIFICACIÓN» → «justificación», «Jerusalén» stays).
    static func studySpelling(ofTopic topic: String) -> String {
        let t = DictionaryTopicIndex.displayTopic(topic)
        return t == t.uppercased() ? t.lowercased() : t
    }

    /// What a dictionary in Spanish is asked for a word of another Bible: the one that the interlinear has for its number
    /// where it stands. nil if that is the same one.
    @MainActor
    private func searchThere(store: ModuleStore) async -> DictionarySearch.There? {
        guard let studied = dictionaryBridge else { return nil }
        var there = studied.wordThere
        if let place = studied.place {
            if activeInterlinearPath == nil || !store.modules.contains(where: { $0.path == activeInterlinearPath }) {
                resolveInterlinearMapModule(from: store)
            }
            guard let map = store.modules(of: .bible).first(where: { $0.path == activeInterlinearPath }) else { return nil }
            let word = await store.interlinearWordAsync(
                for: studied.codes[0], book: place.book, chapter: place.chapter, verse: place.verse, of: place.bible, in: map
            )
            let name = (map.title + map.filename).lowercased()
            there = word.flatMap { Self.isSame(studied.word, $0) ? nil : InterlinearWord(word: $0, isReinaValera: name.contains("rv") || name.contains("reina")) }
            // Once is enough.
            if dictionaryBridge == studied {
                dictionaryBridge?.wordThere = there
                dictionaryBridge?.place = nil
            }
        }
        guard var there else { return nil }
        let search = DictionarySearch(there.word, numbers: studied.codes)
        there.lemma = search.lemma
        let concepts = await strongBridgeCandidates(store: store, word: search.lemma ?? there.word, codes: studied.codes)
        return .init(word: there, search: search, concepts: concepts)
    }

    /// The headwords that the Strong bridge may open for a word, best first.
    @MainActor
    private func strongBridgeCandidates(store: ModuleStore, word: String, codes: [String]) async -> [StrongBridge.Candidate] {
        let lexicons = store.modules(of: .lexicon)
        return await Task.detached(priority: .userInitiated) {
            guard let idx = StrongGlossSource.shared.index(among: lexicons) else { return [] }
            return StrongBridge.candidates(word: word, strongs: codes, index: idx)
        }.value
    }

    /// Strong bridge articles of one dictionary (`StrongBridge.select`, one trip to the module).
    @MainActor
    private func strongBridgeEntries(store: ModuleStore, path: String, word: String, codes: [String]) async -> [DictEntry] {
        let cands = await strongBridgeCandidates(store: store, word: word, codes: codes)
        guard !cands.isEmpty, !Task.isCancelled else { return [] }
        return (try? await store.strongBridgeEntriesAsync(modulePath: path, candidates: cands)) ?? []
    }

    @MainActor
    func reloadLexicon() async {
        guard let store else {
            lexiconEntry = nil
            isLoadingLexicon = false
            isResolvingStrongs = false
            lexiconError = "Catálogo no listo."
            return
        }

        let lexicon = [activeLexiconPath ?? "", "\(store.catalogGeneration)"]
        if lexiconEntry != nil, lastLexiconKey == lexicon + [lexiconStrongForSearchBar ?? ""] { return }
        lastLexiconKey = nil

        isLoadingLexicon = true
        lexiconError = nil
        let generation = studyLoadGeneration
        defer {
            // (A tap or a search made since is still loading, and says itself when it ends.)
            if generation == studyLoadGeneration {
                isLoadingLexicon = false
                isResolvingStrongs = false
            }
        }

        // ── Step A: ensure we have a Strong code (Spanish → H/G via interlinear) ──
        // (Not for a word tapped in its verse. It was looked up there, in its own place; if it has
        // no number, this found that of another one like it, or of one in the verse gone to since.)
        var strongQuery = lexiconStrongForSearchBar
        if strongQuery == nil, studiedToken == nil, wordLink == nil, let spanish = selectedWord, !spanish.isEmpty,
           StrongResolve.isPlausibleSpanishGloss(spanish) {
            isResolvingStrongs = true
            await resolveStrongsForCurrentSelection(
                word: spanish,
                surfaceWord: spanish,
                wordIndex: nil,
                verseNumber: verse,
                preferEnrichOnly: false
            )
            guard !Task.isCancelled else { return }
            strongQuery = lexiconStrongForSearchBar
            if let code = strongQuery {
                setLexiconSearchToStrong(code)
            }
        } else if let code = strongQuery {
            // Enrich original script if missing
            let needsOriginal = !strongHits.contains(where: { !$0.greek.isEmpty })
            if needsOriginal {
                isResolvingStrongs = true
                await enrichFromStrongCode(code, verseNumber: verse)
                guard !Task.isCancelled else { return }
                strongQuery = lexiconStrongForSearchBar ?? code
                setLexiconSearchToStrong(strongQuery ?? code)
            } else {
                setLexiconSearchToStrong(code)
            }
        }

        let rankedInter = StrongResolve.rankedInterlinearModules(store.modules(of: .bible))
        lexiconNeedsStrongsBible = strongQuery == nil && rankedInter.isEmpty && activeInterlinearPath == nil

        // ── Step B: Léxico is Strong-only. No Spanish headword lookup. ──
        guard let sq = strongQuery, StrongNormalizer.looksLikeStrong(sq) else {
            lexiconEntry = nil
            if lexiconNeedsStrongsBible {
                lexiconError = "Falta el mapa Strong (iRV 1960+) en Módulos. Se usa en segundo plano para convertir la palabra española a H/G."
            } else if let note = wordLink?.sentence ?? strongResolveNote, !note.isEmpty {
                lexiconError = note
            } else if let w = selectedWord, !w.isEmpty {
                lexiconError = WordLink.notFound(w)
            } else {
                lexiconError = "Toque una palabra en RV1960. Espada buscará el código Strong (H/G), no el español."
            }
            return
        }

        setLexiconSearchToStrong(sq)

        var lexPaths: [String] = []
        if let p = activeLexiconPath { lexPaths.append(p) }
        let preferred = store.modules(of: .lexicon).sorted { a, b in
            let sa = (a.title + a.filename).lowercased()
            let sb = (b.title + b.filename).lowercased()
            let pa = (sa.contains("strong") ? 2 : 0) + (sa.contains("thayer") || sa.contains("multilex") ? 1 : 0)
            let pb = (sb.contains("strong") ? 2 : 0) + (sb.contains("thayer") || sb.contains("multilex") ? 1 : 0)
            if pa != pb { return pa > pb }
            return a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending
        }
        // (One lexicon has these, if any does, and it is known which.)
        let isParticle = HebrewParticle.isNumber(sq)
        for m in preferred where !isParticle && !lexPaths.contains(m.path) {
            lexPaths.append(m.path)
        }

        guard !lexPaths.isEmpty || isParticle else {
            lexiconEntry = nil
            lexiconError = "Importe un léxico Strong en Módulos."
            return
        }

        do {
            var entry: DictEntry?
            var hitPath: String?

            // Strong code only — ModuleDatabase.lexiconLookup rejects Spanish
            for path in lexPaths {
                do {
                    if let e = try await store.lookupLexiconAsync(modulePath: path, strong: sq) {
                        entry = e
                        hitPath = path
                        break
                    }
                } catch {
                    continue
                }
            }

            if entry == nil, isParticle {
                if let path = await store.particleLexicon(), let e = try? await store.lookupLexiconAsync(modulePath: path, strong: sq) {
                    (entry, hitPath) = (e, path)
                } else {
                    entry = HebrewParticle.entry(sq)
                }
            }

            guard !Task.isCancelled else { return }
            lexiconEntry = entry
            lastLexiconKey = lexicon + [sq]

            if let entry {
                fillSpanishAndOriginalFromLexiconEntry(entry)
            }
            if let entry, let hitPath {
                // A combined lexicon's section titles, the first time it is read.
                whenSectionTitlesAreLearned(path: hitPath, kind: .lexicon, alreadyKnown: entry.titlesWereKnown) { [weak self] in
                    guard let self, self.lexiconEntry == entry,
                          let titled = try? await store.lookupLexiconAsync(modulePath: hitPath, strong: sq),
                          self.lexiconEntry == entry else { return }
                    self.lexiconEntry = titled
                }
            }

            // Bar must remain the Strong code after any fill
            setLexiconSearchToStrong(sq)

            // Never auto-switch `activeLexiconPath`. Fallbacks may show an entry from another
            // installed lexicon for study continuity, but the menu selection stays the user’s.
            _ = hitPath
            if lexiconEntry == nil {
                lexiconError = "Ningún léxico instalado tiene «\(sq)». Importe un léxico Strong (punto verde = tiene la entrada)."
            } else {
                lexiconNeedsStrongsBible = false
                lexiconError = nil
            }
        } catch is CancellationError {
            return
        } catch {
            lexiconEntry = nil
            lexiconError = error.localizedDescription
        }
    }

    @MainActor
    func reloadCommentary() async {
        guard let store, let path = activeCommentaryPath else {
            commentaryEntries = []
            lastCommentaryKey = nil
            commentaryError = "Seleccione un comentario (solo uno a la vez)."
            return
        }
        let b = book, c = chapter, v = verse
        let vs = commentaryVerseScope, cs = commentaryChapterScope, bs = commentaryBookScope
        let key = "\(path)|\(store.catalogGeneration)|\(b)|\(c)|\(v)|\(vs)|\(cs)|\(bs)"
        if lastCommentaryKey == key, !commentaryEntries.isEmpty {
            return
        }

        isLoadingCommentary = true
        commentaryError = nil
        defer { isLoadingCommentary = false }
        do {
            let entries = try await store.loadCommentaryAsync(
                modulePath: path,
                book: b, chapter: c, verse: v,
                verseScope: vs, chapterScope: cs, bookScope: bs
            )
            guard !Task.isCancelled else { return }
            // Drop stale results if the user moved on while we decoded.
            guard book == b, chapter == c, verse == v,
                  activeCommentaryPath == path else { return }
            commentaryEntries = entries
            lastCommentaryKey = key
            if commentaryEntries.isEmpty {
                commentaryError = "No hay comentarios para \(locationLabel) con los filtros actuales."
            } else {
                // Read again in place when the titles arrive: no loading screen, same rows.
                whenSectionTitlesAreLearned(path: path, kind: .commentary, alreadyKnown: entries.allSatisfy(\.titlesWereKnown)) { [weak self] in
                    guard let self, self.lastCommentaryKey == key,
                          let titled = try? await store.loadCommentaryAsync(
                              modulePath: path,
                              book: b, chapter: c, verse: v,
                              verseScope: vs, chapterScope: cs, bookScope: bs
                          ),
                          self.lastCommentaryKey == key, !titled.isEmpty else { return }
                    self.commentaryEntries = titled
                }
            }
        } catch is CancellationError {
            return
        } catch {
            commentaryEntries = []
            lastCommentaryKey = nil
            commentaryError = error.localizedDescription
        }
    }

    /// Section titles of a combined module («Diccionario Strong», «Diccionario Tuggy»…) are
    /// learned once per module, in the background. What was read before they were known
    /// (`alreadyKnown == false`, the entry's own `titlesWereKnown`) was drawn without them:
    /// when they arrive — and the module has any — `redraw` reads it again. Asking the entry,
    /// not the clock, is what keeps a title from being missed when the learning ends while
    /// an entry is being read.
    @MainActor
    func whenSectionTitlesAreLearned(path: String, kind: ModuleKind, alreadyKnown: Bool, redraw: @escaping @MainActor () async -> Void) {
        guard let store, !alreadyKnown else { return }
        Task { @MainActor in
            guard await store.learnSectionTitlesIfNeeded(modulePath: path, kind: kind) else { return }
            await redraw()
        }
    }

    /// Probe study modules for badges, off the panes' queue (see `ModuleStore.probeQueue`); a
    /// map already probed for the same place or query is kept. Cancelling the task stops the
    /// probe at the next module. Prefer calling via `scheduleAvailabilityProbe()`.
    @MainActor
    func refreshAvailability() async {
        guard let store else { return }
        isProbingAvailability = true
        defer { isProbingAvailability = false }

        let b = book, c = chapter, v = verse
        // Dictionary badges: all that `reloadDictionary` asks one for, the word, its number, the bridge and the interlinear's word
        let search = dictionarySearch, bridge = dictionaryBridge, number = dictionaryNumber
        let there = await searchThere(store: store)
        guard !Task.isCancelled else { return }
        let wordQ = search.word ?? strongHits.map(\.spanish).first(where: StrongResolve.isPlausibleSpanishGloss) ?? ""
        // Lexicon badges: Strong code only (never Spanish — lexicon is H/G keyed)
        let strongQ: String = {
            if let s = strongCode, StrongNormalizer.looksLikeStrong(s) { return StrongNormalizer.normalize(s) }
            if let hit = strongHits.first, StrongNormalizer.looksLikeStrong(hit.strong) {
                return StrongNormalizer.normalize(hit.strong)
            }
            return ""
        }()
        let cmtPaths = store.modules(of: .commentary).map(\.path)
        // Skip dict/lex probes when there is nothing to match (was opening every module for nothing).
        let dictPaths = search.word == nil && number == nil ? [] : store.modules(of: .dictionary).map(\.path)
        let lexPaths = strongQ.isEmpty && wordQ.isEmpty
            ? []
            : store.modules(of: .lexicon).map(\.path)

        let lexQuery = strongQ.isEmpty ? wordQ : strongQ
        let keys = Self.availabilityKeys(
            book: b, chapter: c, verse: v, words: search.key + ["|"] + (there?.search.key ?? []), number: number,
            codes: bridge.map { [$0.word] + $0.codes } ?? [], lexiconQuery: lexQuery,
            commentaries: cmtPaths, dictionaries: dictPaths, lexicons: lexPaths,
            catalog: store.catalogGeneration
        )

        // One kind at a time on the probe queue (async let was still serialized and thrashy).
        // A map is kept with its key only when the probe ran to the end and was sure of every
        // module; otherwise the next probe asks again.
        if probedAvailability.commentary != keys.commentary {
            let probed = await store.probeAvailabilityAsync(
                kind: .commentary, paths: cmtPaths,
                book: b, chapter: c, verse: v, query: ""
            )
            guard !Task.isCancelled else { return }
            commentaryAvailability = probed.found
            probedAvailability.commentary = probed.unsure ? nil : keys.commentary
        }

        if dictPaths.isEmpty {
            dictionaryAvailability = [:]
            probedAvailability.dictionary = nil
        } else if probedAvailability.dictionary != keys.dictionary {
            let concepts = if let bridge { await strongBridgeCandidates(store: store, word: search.lemma ?? bridge.word, codes: bridge.codes) } else { [StrongBridge.Candidate]() }
            guard !Task.isCancelled else { return }
            let probed = await store.probeAvailabilityAsync(
                kind: .dictionary, paths: dictPaths,
                book: b, chapter: c, verse: v, query: "", search: search, number: number, concepts: concepts, there: there
            )
            guard !Task.isCancelled else { return }
            dictionaryAvailability = probed.found
            probedAvailability.dictionary = probed.unsure ? nil : keys.dictionary
        }

        if lexPaths.isEmpty {
            lexiconAvailability = [:]
            probedAvailability.lexicon = nil
        } else if probedAvailability.lexicon != keys.lexicon {
            let probed = await store.probeAvailabilityAsync(
                kind: .lexicon, paths: lexPaths,
                book: b, chapter: c, verse: v, query: lexQuery
            )
            guard !Task.isCancelled else { return }
            lexiconAvailability = probed.found
            probedAvailability.lexicon = probed.unsure ? nil : keys.lexicon
        }
    }

    @MainActor
    func refreshAll() async {
        let studied = studyLoadGeneration
        await reloadChapter()
        ensureTokensForSelectedVerse()
        await reloadCommentary()
        await reloadStudiedWord(since: studied)
        scheduleAvailabilityProbe()
    }

    /// After launch: restore last location modules AND study selection queries.
    @MainActor
    func restoreStudyQueries() async {
        await reloadStudiedWord(since: 0)
        scheduleAvailabilityProbe()
    }

    private func persist() {
        defaults.set(book, forKey: Keys.book)
        defaults.set(chapter, forKey: Keys.chapter)
        defaults.set(verse, forKey: Keys.verse)
        defaults.set(activeBiblePath, forKey: Keys.bible)
        defaults.set(activeCommentaryPath, forKey: Keys.commentary)
        defaults.set(activeDictionaryPath, forKey: Keys.dictionary)
        defaults.set(activeLexiconPath, forKey: Keys.lexicon)
        defaults.set(activeCrossReferencePath, forKey: Keys.crossReference)
        defaults.set(savedBibleFile, forKey: Keys.bibleFile)
        defaults.set(savedCommentaryFile, forKey: Keys.commentaryFile)
        defaults.set(savedDictionaryFile, forKey: Keys.dictionaryFile)
        defaults.set(savedLexiconFile, forKey: Keys.lexiconFile)
        defaults.set(savedCrossReferenceFile, forKey: Keys.crossReferenceFile)
        defaults.set(selectedWord, forKey: Keys.selectedWord)
        defaults.set(strongCode, forKey: Keys.strongCode)
        defaults.set(companionSpanishBiblePath, forKey: Keys.companionSpanish)
        defaults.set(savedCompanionSpanishFile, forKey: Keys.companionSpanishFile)
        defaults.set(activeInterlinearPath, forKey: Keys.interlinear)
        defaults.set(savedInterlinearFile, forKey: Keys.interlinearFile)
    }

    private func persistRecentVerses() {
        if let data = try? JSONEncoder().encode(recentVerses) {
            defaults.set(data, forKey: Keys.recentVerses)
        }
    }
}
