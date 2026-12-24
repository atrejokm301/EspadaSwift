import XCTest
import GRDB
@testable import Espada

/// Tagged twin (port of Espada3.7 2026-11-11): a tap on a plain Bible takes the Strong of that
/// exact word from the library's Strong-tagged edition of the same text, aligned word by word.
/// Verses below are the real Juan 3:16 / Génesis 1:1 of 00RVR1960, 00RVR1960+ (Mac) and
/// 01RVR1960+ (iPhone, every tag wrapped in `<sup>`).
final class TaggedTwinTests: XCTestCase {

    // MARK: - Real verses

    static let jn316Tagged = "Porque <tvm>CLX</tvm> <num>G1063</num> de tal manera <tvm>B</tvm> <num>G3779</num> amó <tvm>VAAI3S</tvm> <num>G25</num> Dios <tvm>DNSM</tvm> <tvm>NNSM</tvm> <num>G3588</num> <num>G2316</num> al <tvm>DASM</tvm> <num>G3588</num> mundo <tvm>NASM</tvm> <num>G2889</num>, que <tvm>CAR</tvm> <num>G5620</num> ha dado <tvm>VAAI3S</tvm> <num>G1325</num> a su <tvm>RP-GSM</tvm> <num>G846</num> Hijo <tvm>DASM</tvm> <tvm>NASM</tvm> <num>G3588</num> <num>G5207</num> unigénito <tvm>DASM</tvm> <tvm>JASM</tvm> <num>G3588</num> <num>G3439</num>, para que <tvm>CAP</tvm> <num>G2443</num> todo <tvm>JNSM</tvm> <num>G3956</num> aquel <tvm>DNSM</tvm> <num>G3588</num> que en <tvm>P</tvm> <num>G1519</num> él <tvm>RP3ASM</tvm> <num>G846</num> cree <tvm>VPAP-SNM</tvm> <num>G4100</num>, no <tvm>BN</tvm> <tvm>TN</tvm> <num>G3361</num> se pierda <tvm>VAMS3S</tvm> <num>G622</num>, mas <tvm>CLC</tvm> <num>G235</num> tenga <tvm>VPAS3S</tvm> <num>G2192</num> vida <tvm>NASF</tvm> <num>G2222</num> eterna <tvm>JASF</tvm> <num>G166</num>."

    /// 01RVR1960+ (iPhone): the same text with every tag inside `<sup>`.
    static let jn316Sup = "Porque <sup><tvm>CLX</tvm></sup> <sup><num>G1063</num></sup> de tal manera <sup><tvm>B</tvm></sup> <sup><num>G3779</num></sup> amó <sup><tvm>VAAI3S</tvm></sup> <sup><num>G25</num></sup> Dios <sup><tvm>DNSM</tvm></sup> <sup><tvm>NNSM</tvm></sup> <sup><num>G3588</num></sup> <sup><num>G2316</num></sup> al <sup><tvm>DASM</tvm></sup> <sup><num>G3588</num></sup> mundo <sup><tvm>NASM</tvm></sup> <sup><num>G2889</num></sup>, que <sup><tvm>CAR</tvm></sup> <sup><num>G5620</num></sup> ha dado <sup><tvm>VAAI3S</tvm></sup> <sup><num>G1325</num></sup> a su <sup><tvm>RP-GSM</tvm></sup> <sup><num>G846</num></sup> Hijo <sup><tvm>DASM</tvm></sup> <sup><tvm>NASM</tvm></sup> <sup><num>G3588</num></sup> <sup><num>G5207</num></sup> unigénito <sup><tvm>DASM</tvm></sup> <sup><tvm>JASM</tvm></sup> <sup><num>G3588</num></sup> <sup><num>G3439</num></sup>, para que <sup><tvm>CAP</tvm></sup> <sup><num>G2443</num></sup> todo <sup><tvm>JNSM</tvm></sup> <sup><num>G3956</num></sup> aquel <sup><tvm>DNSM</tvm></sup> <sup><num>G3588</num></sup> que en <sup><tvm>P</tvm></sup> <sup><num>G1519</num></sup> él <sup><tvm>RP3ASM</tvm></sup> <sup><num>G846</num></sup> cree <sup><tvm>VPAP-SNM</tvm></sup> <sup><num>G4100</num></sup>, no <sup><tvm>BN</tvm></sup> <sup><tvm>TN</tvm></sup> <sup><num>G3361</num></sup> se pierda <sup><tvm>VAMS3S</tvm></sup> <sup><num>G622</num></sup>, mas <sup><tvm>CLC</tvm></sup> <sup><num>G235</num></sup> tenga <sup><tvm>VPAS3S</tvm></sup> <sup><num>G2192</num></sup> vida <sup><tvm>NASF</tvm></sup> <sup><num>G2222</num></sup> eterna <sup><tvm>JASF</tvm></sup> <sup><num>G166</num></sup>."

    static let jn316Plain = "<red>Porque de tal manera amó Dios al mundo, que ha dado a su Hijo unigénito, para que todo aquel que en él cree, no se pierda, mas tenga vida eterna.</red>"

    /// AA-rv1960+: code after the word, morphology as bare text — not the own-tag layout.
    static let jn316AA = "Porque <num>G1063</num> C de tal manera <num>G3779</num> B amó <num>G25</num> VAAI3S Dios <num>G3588</num>  <num>G2316</num> DNSM NNSM al <num>G3588</num> DASM mundo, <num>G2889</num> NASM que <num>G5620</num> C ha dado <num>G1325</num> VAAI3S a su <num>G846</num> RP-GSM Hijo <num>G3588</num>  <num>G5207</num> DASM NASM unigénito, <num>G3588</num>  <num>G3439</num> DASM JASM para que <num>G2443</num> C todo <num>G3956</num> JNSM aquel <num>G3588</num> DNSM que en <num>G1519</num> P él <num>G846</num> RP-ASM cree, <num>G4100</num> VPAP-SNM no <num>G3361</num> T se pierda, <num>G622</num> VAMS3S mas <num>G235</num> C tenga <num>G2192</num> VPAS3S vida <num>G2222</num> NASF eterna. <num>G166</num> JASF"

    static let gn11Tagged = "En <tvm>P</tvm> el principio <tvm>NCFSA</tvm> <num>H7225</num> creó <tvm>VaP3MS</tvm> <num>H1254</num> Dios <tvm>NCMPA</tvm> <num>H430</num> • <tvm>PO</tvm> <num>H853</num> los <tvm>A</tvm> cielos <tvm>NCMPA</tvm> <num>H8064</num> y <tvm>C</tvm> <tvm>PO</tvm> <num>H853</num> la <tvm>A</tvm> tierra <tvm>NC-SA</tvm> <num>H776</num>."
    static let gn11Plain = "En el principio creó Dios los cielos y la tierra."

    /// Juan 3:16 word by word as the tagged edition tags it (single-`<tvm>` rule, as on the Mac).
    static let jn316Expected: [(String, [String])] = [
        ("Porque", ["G1063"]), ("de", []), ("tal", []), ("manera", ["G3779"]), ("amó", ["G25"]),
        ("Dios", []), ("al", ["G3588"]), ("mundo", ["G2889"]), ("que", ["G5620"]), ("ha", []),
        ("dado", ["G1325"]), ("a", []), ("su", ["G846"]), ("Hijo", []), ("unigénito", []),
        ("para", []), ("que", ["G2443"]), ("todo", ["G3956"]), ("aquel", ["G3588"]), ("que", []),
        ("en", ["G1519"]), ("él", ["G846"]), ("cree", ["G4100"]), ("no", []), ("se", []),
        ("pierda", ["G622"]), ("mas", ["G235"]), ("tenga", ["G2192"]), ("vida", ["G2222"]),
        ("eterna", ["G166"]),
    ]

    private func pairs(_ words: [TaggedTwin.TaggedWord]) -> [String] {
        words.map { "\($0.text)=\($0.codes.joined(separator: "+"))" }
    }

    private func expectedPairs(_ e: [(String, [String])]) -> [String] {
        e.map { "\($0.0)=\($0.1.joined(separator: "+"))" }
    }

    // MARK: - Scanning own tags

    func testOwnTagsAttachToTheWordBeforeASingleMorphologyTag() {
        let words = TaggedTwin.taggedWords(raw: Self.jn316Tagged)
        XCTAssertEqual(pairs(words), expectedPairs(Self.jn316Expected))
    }

    func testSupWrappedEditionScansExactlyLikeTheMacEdition() {
        XCTAssertEqual(TaggedTwin.scan(raw: Self.jn316Sup), TaggedTwin.scan(raw: Self.jn316Tagged))
    }

    func testMorphologyIsNeverAWord() {
        let texts = Set(TaggedTwin.taggedWords(raw: Self.jn316Sup).map(\.text))
        for morph in ["CLX", "B", "VAAI3S", "DNSM", "NNSM", "RP-GSM", "BN", "TN", "JASF", "sup", "num", "tvm"] {
            XCTAssertFalse(texts.contains(morph), "\(morph) is morphology/markup, not Bible text")
        }
    }

    func testHebrewMultiMorphologyRunsStayUntagged() {
        let words = TaggedTwin.taggedWords(raw: Self.gn11Tagged)
        XCTAssertEqual(pairs(words), [
            "En=", "el=", "principio=H7225", "creó=H1254", "Dios=H430", "los=", "cielos=H8064",
            "y=", "la=", "tierra=H776",
        ], "«y <tvm>C</tvm> <tvm>PO</tvm> <num>H853</num>»: H853 is not «y»'s; «•» is not a word")
    }

    func testLayoutCountersMatchTheMacRule() {
        let own = TaggedTwin.scan(raw: Self.jn316Sup)
        XCTAssertEqual(own.numGroups, 23)
        XCTAssertEqual(own.afterTvm, 23)
        XCTAssertTrue(TaggedTwin.isOwnTagLayout(numGroups: own.numGroups, afterTvm: own.afterTvm))

        let aa = TaggedTwin.scan(raw: Self.jn316AA)
        XCTAssertGreaterThanOrEqual(aa.numGroups, 10)
        XCTAssertEqual(aa.afterTvm, 0)
        XCTAssertFalse(TaggedTwin.isOwnTagLayout(numGroups: aa.numGroups, afterTvm: aa.afterTvm), "AA-rv1960+ is not own-tagged")
        XCTAssertFalse(TaggedTwin.isOwnTagLayout(numGroups: 0, afterTvm: 0), "an untagged Bible")
        XCTAssertFalse(TaggedTwin.isOwnTagLayout(numGroups: 9, afterTvm: 9), "too few groups to judge")
        XCTAssertFalse(TaggedTwin.isOwnTagLayout(numGroups: 100, afterTvm: 89))
        XCTAssertTrue(TaggedTwin.isOwnTagLayout(numGroups: 100, afterTvm: 90))
    }

    func testEntitiesFootnotesAndTitlesDoNotBecomeWords() {
        let raw = "<TS>Salmo de David<Ts>Jehov&aacute; <tvm>NP</tvm> <num>H3068</num> es mi pastor<RF>Heb. pastorea<Rf> <tvm>VqR</tvm> <num>H7462</num>"
        // As on the Mac, a footnote between a word and its tag breaks the attachment.
        XCTAssertEqual(pairs(TaggedTwin.taggedWords(raw: raw)), ["Jehová=H3068", "es=", "mi=", "pastor="])
    }

    func testCodesAreNormalised() {
        XCTAssertEqual(TaggedTwin.normalize("g0025"), "G25")
        XCTAssertEqual(TaggedTwin.normalize(" H853 "), "H853")
        XCTAssertNil(TaggedTwin.normalize("G"))
        XCTAssertNil(TaggedTwin.normalize("G0"))
        XCTAssertNil(TaggedTwin.normalize("Dios"))
    }

    // MARK: - Content code first

    func testContentCodeComesBeforeArticleAndObjectMarker() {
        XCTAssertEqual(TaggedTwin.primaryFirst(["G3588", "G2316"]), ["G2316", "G3588"])
        XCTAssertEqual(TaggedTwin.primaryFirst(["H853", "H1254"]), ["H1254", "H853"])
        XCTAssertEqual(TaggedTwin.primaryFirst(["G3588"]), ["G3588"], "kept when it is all there is")
        XCTAssertEqual(TaggedTwin.primaryFirst(["G3588", "H853"]), ["G3588", "H853"])
        XCTAssertEqual(TaggedTwin.primaryFirst(["G25"]), ["G25"])
        XCTAssertEqual(TaggedTwin.primaryFirst([]), [])
    }

    // MARK: - Aligning a tap

    /// The reading verse cut exactly as the app cuts it for taps.
    private func readingWords(_ raw: String, verse: Int) -> [String] {
        VerseTokenizer.tokenize(rawScripture: raw, verse: verse).filter(\.isTappableWord).map(\.text)
    }

    func testTapOnPlainRV1960TakesTheTwinsOwnTag() {
        let words = readingWords(Self.jn316Plain, verse: 16)
        XCTAssertEqual(words.count, 30, "fixture: the tokenizer sees the 30 words of Jn 3:16")
        // Those with an article, each after its own grammar tag.
        let withArticle = ["Dios": ["G2316", "G3588"], "Hijo": ["G5207", "G3588"], "unigénito": ["G3439", "G3588"]]
        for (i, (text, codes)) in Self.jn316Expected.enumerated() {
            XCTAssertEqual(words[i], text)
            let got = TaggedTwin.codesForTap(readingWords: words, wordIndex: i, twinRaw: Self.jn316Sup)
            XCTAssertEqual(got, codes.isEmpty ? withArticle[text] : codes, "tap #\(i) «\(text)»")
        }
    }

    func testRepeatedWordUsesItsOwnOccurrence() {
        let words = readingWords(Self.jn316Plain, verse: 16)
        XCTAssertEqual(TaggedTwin.codesForTap(readingWords: words, wordIndex: 8, twinRaw: Self.jn316Tagged), ["G5620"], "1st «que» (ὥστε)")
        XCTAssertEqual(TaggedTwin.codesForTap(readingWords: words, wordIndex: 16, twinRaw: Self.jn316Tagged), ["G2443"], "2nd «que» (ἵνα)")
        XCTAssertNil(TaggedTwin.codesForTap(readingWords: words, wordIndex: 19, twinRaw: Self.jn316Tagged), "3rd «que» is untagged")
    }

    func testHebrewTap() {
        let words = readingWords(Self.gn11Plain, verse: 1)
        XCTAssertEqual(TaggedTwin.codesForTap(readingWords: words, wordIndex: 3, twinRaw: Self.gn11Tagged), ["H1254"], "creó")
        XCTAssertEqual(TaggedTwin.codesForTap(readingWords: words, wordIndex: 4, twinRaw: Self.gn11Tagged), ["H430"], "Dios")
        XCTAssertNil(TaggedTwin.codesForTap(readingWords: words, wordIndex: 7, twinRaw: Self.gn11Tagged), "y")
    }

    func testTaggedReadingBibleIsAlignedWithItself() {
        // Reading 01RVR1960+ itself: whatever the reader shows, the own tag of «amó» is G25.
        let words = readingWords(Self.jn316Sup, verse: 16)
        guard let i = words.firstIndex(of: "amó") else { return XCTFail("amó not tokenized: \(words)") }
        XCTAssertEqual(TaggedTwin.codesForTap(readingWords: words, wordIndex: i, twinRaw: Self.jn316Sup), ["G25"])
        guard let m = words.firstIndex(of: "mundo") else { return XCTFail("mundo not tokenized") }
        XCTAssertEqual(TaggedTwin.codesForTap(readingWords: words, wordIndex: m, twinRaw: Self.jn316Sup), ["G2889"])
    }

    func testSmallWordingDifferencesStillAlign() {
        var words = readingWords(Self.jn316Plain, verse: 16)
        words[1] = "en" // «de tal manera» → «en tal manera»
        words.remove(at: 23) // drop «no»
        XCTAssertEqual(TaggedTwin.codesForTap(readingWords: words, wordIndex: 4, twinRaw: Self.jn316Tagged), ["G25"])
        XCTAssertEqual(TaggedTwin.codesForTap(readingWords: words, wordIndex: 24, twinRaw: Self.jn316Tagged), ["G622"], "pierda, after the gap")
    }

    func testDifferentVerseIsRejected() {
        let words = readingWords(Self.gn11Plain, verse: 1)
        XCTAssertNil(TaggedTwin.codesForTap(readingWords: words, wordIndex: 4, twinRaw: Self.jn316Tagged), "Dios of Gn 1:1 must not take a code from Jn 3:16")
        XCTAssertNil(TaggedTwin.codesForTap(readingWords: words, wordIndex: 99, twinRaw: Self.gn11Tagged))
        XCTAssertNil(TaggedTwin.codesForTap(readingWords: [], wordIndex: 0, twinRaw: Self.gn11Tagged))
    }

    func testLCSPairsAreAnOrderedLongestCommonSubsequence() {
        let p = TaggedTwin.lcsPairs(["a", "b", "c", "d"], ["b", "x", "c", "d", "e"])
        XCTAssertEqual(p.map(\.0), [1, 2, 3])
        XCTAssertEqual(p.map(\.1), [0, 2, 3])
        XCTAssertTrue(TaggedTwin.lcsPairs([], ["a"]).isEmpty)
        XCTAssertEqual(TaggedTwin.overlap(pairs: 3, 4, 5), 6.0 / 9.0, accuracy: 1e-9)
        XCTAssertEqual(TaggedTwin.overlap(pairs: 0, 0, 0), 0)
    }

    func testCandidateNames() {
        XCTAssertTrue(TaggedTwin.isCandidateName("01RVR1960+.bbli"))
        XCTAssertTrue(TaggedTwin.isCandidateName("Santa Biblia RV1960 con numeros strong.bbli"))
        XCTAssertFalse(TaggedTwin.isCandidateName("RV1960 Reina Valera 1960.bbli"))
        XCTAssertFalse(TaggedTwin.isCandidateName("Strongspa.lexi"))
    }

    // MARK: - Finding the twin in the library

    private var tempDir: URL!
    private var suite: String!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("TaggedTwinTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        suite = "TaggedTwinTests-\(UUID().uuidString)"
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private static let vocabulary = [
        "principio", "creó", "Dios", "cielos", "tierra", "luz", "aguas", "espíritu", "mundo", "amó",
        "Hijo", "vida", "eterna", "pastor", "nada", "faltará", "pecado", "gracia", "justicia", "camino",
        "verdad", "reino", "padre", "nombre", "santo", "palabra", "pueblo", "corazón", "alma", "fuerza",
    ]
    private static let otherVocabulary = [
        "entonces", "habló", "Moisés", "monte", "ciudad", "puerta", "rey", "siervo", "casa", "campo",
        "noche", "día", "fuego", "piedra", "oro", "plata", "trigo", "vino", "aceite", "pan",
    ]

    /// Synthetic but deterministic verse text for (b, c, v).
    private static func words(_ b: Int, _ c: Int, _ v: Int, vocab: [String] = vocabulary) -> [String] {
        (0..<12).map { vocab[(b * 7 + c * 3 + v + $0 * 5) % vocab.count] }
    }

    private enum Layout { case plain, ownTag, ownTagSup, aa }

    private static func render(_ w: [String], _ layout: Layout) -> String {
        switch layout {
        case .plain:
            return w.joined(separator: " ") + "."
        case .ownTag:
            return w.enumerated().map { "\($0.element) <tvm>NNSM</tvm> <num>G\(100 + $0.offset)</num>" }.joined(separator: " ")
        case .ownTagSup:
            return w.enumerated().map { "\($0.element) <sup><tvm>NNSM</tvm></sup> <sup><num>G\(100 + $0.offset)</num></sup>" }.joined(separator: " ")
        case .aa:
            return w.enumerated().map { "\($0.element) <num>G\(100 + $0.offset)</num> NNSM" }.joined(separator: " ")
        }
    }

    private static var allVerses: [(Int, Int, Int)] { TaggedTwin.layoutSample + TaggedTwin.probes }

    @discardableResult
    private func makeBible(_ name: String, _ layout: Layout, vocab: [String] = vocabulary, books: ClosedRange<Int> = 1...66) throws -> ModuleInfo {
        let path = tempDir.appendingPathComponent(name).path
        let db = try DatabaseQueue(path: path)
        try db.write { d in
            try d.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)")
            var seen = Set<String>()
            for (b, c, v) in Self.allVerses where books.contains(b) && seen.insert("\(b).\(c).\(v)").inserted {
                try d.execute(
                    sql: "INSERT INTO Bible VALUES (?, ?, ?, ?)",
                    arguments: [b, c, v, Self.render(Self.words(b, c, v, vocab: vocab), layout)]
                )
            }
        }
        return ModuleInfo(
            path: path, filename: name, title: name, abbreviation: "", kind: .bible,
            encrypted: false, hasStrongs: layout != .plain, version: 1
        )
    }

    private func resolver() -> TaggedTwinResolver {
        TaggedTwinResolver(defaults: UserDefaults(suiteName: suite)!)
    }

    func testFindsTheSameTextEditionAndSkipsDecoys() throws {
        let plain = try makeBible("RV1960 Reina Valera 1960.bbli", .plain)
        // Probed first (sorted by name), all must lose:
        let aa = try makeBible("AA-rv1960+.bbli", .aa) // same words, not the own-tag layout
        let nt = try makeBible("NT+.bbli", .ownTag, books: 40...66) // same text, New Testament only
        let other = try makeBible("Otra+.bbli", .ownTag, vocab: Self.otherVocabulary) // another text
        let twin = try makeBible("Z-RVR1960+.bbli", .ownTagSup)
        let bibles = [plain, aa, nt, other, twin]

        let r = resolver()
        XCTAssertEqual(r.twin(for: plain.path, among: bibles), twin.path)
        XCTAssertEqual(r.twin(for: twin.path, among: bibles), twin.path, "a tagged Bible is its own twin")
        XCTAssertEqual(r.twin(for: nt.path, among: bibles), nt.path)
        XCTAssertNil(r.twin(for: aa.path, among: bibles), "AA-rv1960+ keeps its own token links")
        // Remembered across instances (UserDefaults), same answer.
        XCTAssertEqual(resolver().twin(for: plain.path, among: bibles), twin.path)
    }

    func testANewEditionInTheLibraryIsPickedUp() throws {
        let plain = try makeBible("RV1960 Reina Valera 1960.bbli", .plain)
        let other = try makeBible("Otra+.bbli", .ownTag, vocab: Self.otherVocabulary)
        let r = resolver()
        XCTAssertNil(r.twin(for: plain.path, among: [plain, other]))
        let twin = try makeBible("01RVR1960+.bbli", .ownTagSup)
        XCTAssertEqual(r.twin(for: plain.path, among: [plain, other, twin]), twin.path, "the cached «none» is re-checked")
        XCTAssertNil(r.twin(for: plain.path, among: [plain, other]), "and forgotten when it is removed")
    }

    func testAPlainBibleWithoutProbeVersesHasNoTwin() throws {
        let path = tempDir.appendingPathComponent("vacía.bbli").path
        let db = try DatabaseQueue(path: path)
        try db.write { try $0.execute(sql: "CREATE TABLE Bible (Book INT, Chapter INT, Verse INT, Scripture TEXT)") }
        let empty = ModuleInfo(path: path, filename: "vacía.bbli", title: "", abbreviation: "", kind: .bible, encrypted: false, hasStrongs: false, version: 1)
        let twin = try makeBible("01RVR1960+.bbli", .ownTagSup)
        XCTAssertNil(resolver().twin(for: empty.path, among: [empty, twin]))
    }
}
