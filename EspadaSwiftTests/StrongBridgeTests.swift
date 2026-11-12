import XCTest
import GRDB
@testable import Espada

/// Strong bridge (port of Espada3.7 2026-11-11): a tapped verb or adjective reaches its
/// concept's dictionary article through the glosses of its Strong family. Lexicon entries below
/// are real: strong-es (iPhone, «…: glosa, glosa.») and 04STRONGes (Mac, «… — glosa, glosa.»).
final class StrongBridgeTests: XCTestCase {

    // MARK: - Real lexicon entries

    static let esG25 = #"<p><grk><blu><b>&#x1F00;&gamma;&alpha;&pi;&#x03AC;&omega;</b></blu></grk></p><p><span style="color:#000080;font-weight:bold;">agapao</span></p><p>tal vez de <grk><blu><b>&#x1F04;&gamma;&alpha;&nu;</b></blu></grk> <span style="color:#000080;font-weight:bold;">&aacute;gan</span> <i>(mucho)</i> [o compare H5689]; <i>amar</i> (en sentido social o moral): <span style="color:#800000;">amado, amada, amar, amor.</span> Compare G5368.</p>"#
    static let esG26 = #"<p><grk><blu><b>&#x1F00;&gamma;&#x03AC;&pi;&eta;</b></blu></grk></p><p><span style="color:#000080;font-weight:bold;">ag&aacute;pe</span></p><p>de G25; <i>amor,</i> i.e. <i>afecto</i> o <i>benevolencia;</i> espec&iacute;ficamente (plural) <i>fest&iacute;n de amor:</i> <span style="color:#800000;">&aacute;gape, amado, amor.</span></p>"#
    static let esH1254 = #"<p><heb><blu><b>&#x05D1;&#x05BC;&#x05B8;&#x05E8;&#x05B8;&#x05D0;</b></blu></heb></p><p><span style="color:#000080;font-weight:bold;">bara</span></p><p>ra&iacute;z primaria; (absolutamente) <i>crear;</i> (calificado) <i>cortar</i> (madera), <i>seleccionar, alimentar</i> (como procesos formativos): <span style="color:#800000;">atravesar, creaci&oacute;n, creador, crear, criar, desmontar, desmonte, engordar, nacer, producir.</span></p>"#
    static let esH1293 = #"<p><heb><blu><b>&#x05D1;&#x05BC;&#x05B0;&#x05E8;&#x05B8;&#x05DB;&#x05B8;&#x05D4;</b></blu></heb></p><p><span style="color:#000080;font-weight:bold;">berak&aacute;</span></p><p>de H1288; <i>bendici&oacute;n;</i> por implicaci&oacute;n <i>prosperidad:</i> <span style="color:#800000;">bendecir, bendici&oacute;n, don, estanque, generoso, presente.</span></p>"#
    static let esH3068 = #"<p><heb><blu><b>&#x05D9;&#x05B0;&#x05D4;&#x05D5;&#x05D9;&#x05B8;&#x05D4;</b></blu></heb></p><p><span style="color:#000080;font-weight:bold;">Yejov&aacute;</span></p><p>de H1961; (el) auto <i>Existente</i> o Eterno; <i>Jehov&aacute;,</i> nombre nacional jud&iacute;o de Dios: <span style="color:#800000;">Jehov&aacute;, el se&ntilde;or.</span> Comp&aacute;rese con H3050, H3069. </p>"#
    static let esG1392 = #"<p>dox&aacute;zo</p><p>de G1391; <i>rendir</i> (o <i>estimar</i>) glorioso (en una aplicaci&oacute;n amplia): <span style="color:#800000;">alabar, dar gloria, glorificar, glorioso, (recibir) honra, honrar.</span></p>"#
    /// 04STRONGes (Mac): the list follows an em dash.
    static let dashG25 = #"<p><span style="color:#0000FF;"><grk>ἀγαπάω</grk></span></p><br\><span style="font-weight:bold;">agapao</span>; tal vez de <span style="color:#0000FF;"><grk>ἄγαν</grk></span> <span style="font-weight:bold;">ágan</span> (<span style="font-style:italic;">mucho</span>) [o comp. <span style="color:#008000;"><sup><num>H5689</num></sup></span>]; <span style="font-style:italic;">amar</span> (en sentido social o moral): &mdash; <span style="color:#FF0000;">amado, amada, amar, amor.</span> Comp. <span style="color:#008000;"><sup><num>G5368</num></sup>.</span></p><br\>"#
    static let dashG684 = #"<p><span style="color:#0000FF;"><grk>ἀπώλεια</grk></span></p><br\><span style="font-weight:bold;">apóleia</span>; de un der. presunto de <span style="color:#008000;"><sup><num>G622</num></sup></span><span style="font-style:italic;">; ruina</span> o <span style="font-style:italic;">pérdida</span> (fis. espiritual o eterna): &mdash; <span style="color:#FF0000;">perdición, camino, condenación, desperdicio, destrucción, destructor, disolución, muerte.</span></p><br\>"#

    private func glosses(_ html: String) -> [String] {
        StrongBridge.parseGlossTail(StrongBridge.plain(fromHTML: html)).glosses
    }

    // MARK: - Parsing

    func testColonGlossListOfTheIPhoneLexicon() {
        XCTAssertEqual(glosses(Self.esG25), ["amado", "amada", "amar", "amor"], "«Compare G5368» is not a gloss")
        XCTAssertEqual(glosses(Self.esG26), ["ágape", "amado", "amor"])
        XCTAssertEqual(glosses(Self.esH1254), ["atravesar", "creación", "creador", "crear", "criar", "desmontar", "desmonte", "engordar", "nacer", "producir"])
        XCTAssertEqual(glosses(Self.esG1392), ["alabar", "glorificar", "glorioso", "honra", "honrar"], "multi-word items dropped, parentheses removed")
    }

    func testDashGlossListOfTheMacLexicon() {
        XCTAssertEqual(glosses(Self.dashG25), ["amado", "amada", "amar", "amor"])
        XCTAssertEqual(glosses(Self.dashG684).prefix(2), ["perdición", "camino"])
    }

    func testProperNameListIsFlagged() {
        let (g, proper) = StrongBridge.parseGlossTail(StrongBridge.plain(fromHTML: Self.esH3068))
        XCTAssertTrue(proper, "«Jehová» is capitalised: a name, never a concept")
        XCTAssertEqual(g, [], "«el señor» has a space: not a single-word gloss")
    }

    func testRootsComeFromTheHeadOfTheEntry() {
        XCTAssertEqual(StrongBridge.parseGlossRoots(StrongBridge.plain(fromHTML: Self.esG26)), ["G25"])
        XCTAssertEqual(StrongBridge.parseGlossRoots(StrongBridge.plain(fromHTML: Self.esH1293)), ["H1288"])
        XCTAssertEqual(StrongBridge.parseGlossRoots(StrongBridge.plain(fromHTML: Self.dashG684)), ["G622"])
        XCTAssertEqual(StrongBridge.parseGlossRoots(StrongBridge.plain(fromHTML: Self.esG25)), [], "«compare H5689» is not «de H…»")
    }

    func testTextWithoutAListGivesNothing() {
        XCTAssertEqual(StrongBridge.parseGlossTail("").glosses, [])
        XCTAssertEqual(StrongBridge.parseGlossTail("sin lista alguna").glosses, [])
    }

    // MARK: - Index

    private func rows(_ n: Int, extra: [(String, String)] = []) -> [(topic: String, definition: String)] {
        (1...n).map { (topic: "H\($0 + 5000)", definition: "algo: palabra\($0)uno, otra.") } + extra.map { (topic: $0.0, definition: $0.1) }
    }

    func testIndexNeedsASpanishStrongLexicon() {
        let spanish = [("G25", Self.esG25), ("G26", Self.esG26), ("H1293", Self.esH1293)]
        let defs = Dictionary(uniqueKeysWithValues: spanish)
        let idx = StrongBridge.buildIndex(definition: { defs[$0] }, allRows: { self.rows(1000, extra: spanish) })
        XCTAssertNotNil(idx)
        XCTAssertEqual(idx?.glosses["G26"], ["ágape", "amado", "amor"])
        XCTAssertEqual(idx?.roots["G26"], ["G25"])
        XCTAssertEqual(idx?.derived["G25"], ["G26"])

        // English Strong's Plus has gloss lists too, but ἀγάπη is «love»: not a Spanish source.
        let english = ["G25": "<p>agapao: love, beloved.</p>", "G26": "<p>agape: charity, dear, love.</p>", "H1293": "<p>blessing: blessing, liberal, pool, present.</p>"]
        XCTAssertNil(StrongBridge.buildIndex(definition: { english[$0] }, allRows: { self.rows(1000) }))
        // Too small to be a whole Strong lexicon.
        XCTAssertNil(StrongBridge.buildIndex(definition: { defs[$0] }, allRows: { self.rows(500, extra: spanish) }))
        // Not a gloss-list lexicon at all.
        XCTAssertNil(StrongBridge.buildIndex(definition: { _ in "<p>Artículo sin lista</p>" }, allRows: { self.rows(1000) }))
    }

    // MARK: - Candidates

    private func index(_ glosses: [String: [String]], roots: [String: [String]] = [:], proper: Set<String> = []) -> StrongGlossIndex {
        var idx = StrongGlossIndex()
        idx.glosses = glosses
        idx.proper = proper
        for (code, rs) in roots {
            idx.roots[code] = rs
            for r in rs { idx.derived[r, default: []].append(code) }
        }
        return idx
    }

    private func cands(_ word: String, _ codes: [String], _ idx: StrongGlossIndex) -> [String] {
        StrongBridge.candidates(word: word, strongs: codes, index: idx).map { "\($0.gloss)/\($0.priority)/\($0.shared)" }
    }

    func testAmoReachesAmarThroughTheConjugator() {
        let idx = index(["G25": ["amado", "amada", "amar", "amor"]])
        XCTAssertEqual(cands("amó", ["G25"], idx), ["amar/0/4", "amor/0/3"], "amó is a form of amar: its lemma ranks first")
    }

    func testCreoReachesCreacionAndCreador() {
        let idx = index(["H1254": ["atravesar", "creación", "creador", "crear", "criar", "desmontar", "desmonte", "engordar", "nacer", "producir"]])
        XCTAssertEqual(cands("creó", ["H1254"], idx), ["crear/0/5", "creación/0/4", "creador/0/4"], "other senses (atravesar, engordar) never come in")
    }

    func testIrregularFormReachesItsNounThroughADerivedCode() {
        // G684 apóleia «de G622»: pierda → perder (stem change) → PERDICIÓN.
        let idx = index(["G622": ["destruir", "matar", "morir", "perder", "perdido", "perecer"], "G684": ["perdición", "destrucción"]], roots: ["G684": ["G622"]])
        let got = cands("pierda", ["G622"], idx)
        XCTAssertEqual(got.first, "perder/0/6")
        XCTAssertTrue(got.contains("perdición/0/4"), "\(got)")
        XCTAssertFalse(got.contains { $0.hasPrefix("destrucción") || $0.hasPrefix("matar") })
    }

    func testRootGlossesArePriorityTwoAndNeedFiveLetters() {
        let idx = index(["G1392": ["alabar", "glorificar", "honrar"], "G1391": ["gloria", "glorificar", "honra"]], roots: ["G1392": ["G1391"]])
        let got = cands("glorificó", ["G1392"], idx)
        XCTAssertEqual(got.first, "glorificar/0/10", "its own lemma: 10 letters shared")
        XCTAssertTrue(got.contains("glorificación/1/9"), "\(got)")
        XCTAssertTrue(got.contains("gloria/2/5"), "\(got)")
    }

    func testNamesShortWordsAndGenderFlipsAreNotBridged() {
        XCTAssertEqual(cands("Jehová", ["H3068"], index(["H3068": ["señor"]], proper: ["H3068"])), [], "a name")
        XCTAssertEqual(cands("fe", ["G4102"], index(["G4102": ["fe", "fidelidad"]])), [], "under 3 letters")
        XCTAssertEqual(cands("criado", ["H5288"], index(["H5288": ["criada", "criado", "muchacho"]])), [], "Criada is the other gender; criado itself was already looked up")
        XCTAssertEqual(cands("amó", [], index(["G25": ["amor"]])), [], "no codes")
    }

    func testNominalizations() {
        XCTAssertEqual(StrongBridge.nominalizations("justificar"), ["justificación"])
        XCTAssertEqual(StrongBridge.nominalizations("edificar"), ["edificación"], "«ed» is too short for -ificar: falls through to -ar")
        XCTAssertEqual(StrongBridge.nominalizations("bautizar"), ["bautismo"])
        XCTAssertEqual(StrongBridge.nominalizations("crear"), ["creación"])
        XCTAssertEqual(StrongBridge.nominalizations("arrepentirse"), ["arrepentimiento"])
        XCTAssertEqual(StrongBridge.nominalizations("conocer"), ["conocimiento"])
        XCTAssertEqual(StrongBridge.nominalizations("ser"), [], "«ser» gives nothing")
        XCTAssertEqual(StrongBridge.nominalizations("amor"), [], "not a verb")
    }

    // MARK: - Headwords

    func testSynonymListHeadwords() {
        XCTAssertTrue(StrongBridge.isSynonymListHeadword(topic: "AMOR", gloss: "amor"))
        XCTAssertTrue(StrongBridge.isSynonymListHeadword(topic: "CREACIÓN", gloss: "creación"))
        XCTAssertTrue(StrongBridge.isSynonymListHeadword(topic: "Creacion", gloss: "creación"), "accents and case off")
        XCTAssertTrue(StrongBridge.isSynonymListHeadword(topic: "AMOR, CARIDAD", gloss: "amor"))
        XCTAssertFalse(StrongBridge.isSynonymListHeadword(topic: "AMOR (de Dios)", gloss: "amor"), "a qualified subtopic")
        XCTAssertFalse(StrongBridge.isSynonymListHeadword(topic: "PALOMA, ESTIÉRCOL DE", gloss: "paloma"))
        XCTAssertFalse(StrongBridge.isSynonymListHeadword(topic: "DEDICACIÓN, FIESTA DE LA", gloss: "dedicación"))
        XCTAssertFalse(StrongBridge.isSynonymListHeadword(topic: "AMORREO", gloss: "amor"))
        XCTAssertFalse(StrongBridge.isSynonymListHeadword(topic: "AMOR, DE", gloss: "amor"), "a small word is not a synonym")
    }

    func testFullMatchKeepsAccentsButNotCase() {
        XCTAssertFalse(StrongBridge.isFullMatch(topic: "AMO", word: "amó"), "AMO (master) is not «amó» (he loved)")
        XCTAssertTrue(StrongBridge.isFullMatch(topic: "AMOR", word: "amor"))
        XCTAssertTrue(StrongBridge.isFullMatch(topic: "Amor, El", word: "amor"))
        XCTAssertTrue(StrongBridge.isFullMatch(topic: "AMOR (de Dios)", word: "amor"))
        XCTAssertTrue(StrongBridge.isFullMatch(topic: "PECADO", word: "pecados"), "the singular")
        XCTAssertTrue(StrongBridge.isFullMatch(topic: "LUZ", word: "luces"), "-ces → z")
        XCTAssertTrue(StrongBridge.isFullMatch(topic: "CORAZÓN", word: "corazón"))
        XCTAssertFalse(StrongBridge.isFullMatch(topic: "AMORREO", word: "amor"))
        XCTAssertFalse(StrongBridge.isFullMatch(topic: "AMOR", word: ""))
    }

    func testBridgeArticlesComeFromExactOrSynonymListHeadwordsOnly() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("StrongBridgeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("mini.dcti").path
        let q = try DatabaseQueue(path: path)
        try q.write { d in
            try d.execute(sql: "CREATE TABLE Dictionary (Topic TEXT, Definition TEXT)")
            for (t, def) in [("CREACIÓN", "Obra de Dios."), ("CREACION DEL MUNDO", "Génesis 1."), ("MUNDO, TIERRA", "El orbe."),
                             ("PALOMA, ESTIÉRCOL DE", "2 R 6:25."), ("CREADOR", "Dios."), ("AMOR, CARIDAD", "Afecto.")] {
                try d.execute(sql: "INSERT INTO Dictionary VALUES (?, ?)", arguments: [t, def])
            }
        }
        let db = try ModuleDatabase(path: path)
        func cand(_ g: String, _ shared: Int, _ code: String, priority: Int = 0) -> StrongBridge.Candidate {
            StrongBridge.Candidate(gloss: g, priority: priority, shared: shared, code: code)
        }
        // creó: CREAR is no headword, CREACIÓN and CREADOR are (same shared length); never
        // «CREACION DEL MUNDO» (a longer topic) or a prefix match.
        let creo = try db.strongBridgeEntries(candidates: [cand("crear", 5, "H1254"), cand("creación", 4, "H1254"), cand("creador", 4, "H1254"), cand("crea", 4, "H1254")])
        XCTAssertEqual(creo.map(\.topic), ["CREACIÓN", "CREADOR"])
        XCTAssertEqual(creo.map(\.relatedStrong), ["H1254", "H1254"])
        XCTAssertTrue(creo[0].plain.contains("Obra de Dios"))
        // A synonym-list headword, labelled with the code its gloss came from.
        let mundo = try db.strongBridgeEntries(candidates: [cand("mundo", 5, "G2889")])
        XCTAssertEqual(mundo.map(\.topic), ["MUNDO, TIERRA"])
        XCTAssertEqual(try db.strongBridgeEntries(candidates: [cand("paloma", 6, "H3123")]).map(\.topic), [], "a qualified subtopic is another article")
        let two = try db.strongBridgeEntries(candidates: [cand("amor", 4, "G26"), cand("caridad", 4, "G25")])
        XCTAssertEqual(two.map(\.topic), ["AMOR, CARIDAD"], "«caridad, …» is no headword here: only «amor, caridad»")
        XCTAssertEqual(two.first?.relatedStrong, "G26", "labelled with the code of the gloss that found it")
    }

    func testSelectionRules() {
        func cand(_ g: String, _ p: Int, _ shared: Int) -> StrongBridge.Candidate {
            StrongBridge.Candidate(gloss: g, priority: p, shared: shared, code: "G1")
        }
        let have: Set<String> = ["justificación", "justo", "gloria", "salvación"]
        func pick(_ c: [StrongBridge.Candidate]) -> [String] {
            StrongBridge.select(c, key: { $0 }) { have.contains($0) ? $0 : nil }.map(\.row)
        }
        XCTAssertEqual(pick([cand("justificar", 0, 10), cand("justificación", 0, 9), cand("justo", 0, 4)]), ["justificación"], "JUSTO shares less than the first article")
        XCTAssertEqual(pick([cand("justificación", 0, 9), cand("gloria", 2, 9)]), ["justificación"], "a root gloss only when nothing closer matched")
        XCTAssertEqual(pick([cand("glorificar", 0, 10), cand("gloria", 2, 5)]), ["gloria"])
        XCTAssertEqual(pick([cand("justo", 0, 4), cand("gloria", 0, 4), cand("salvación", 0, 4), cand("justificación", 0, 4)]), ["justo", "gloria", "salvación"], "at most 3")
        let many = (0..<20).map { cand("nada\($0)", 0, 4) } + [cand("justo", 0, 4)]
        XCTAssertEqual(pick(many), [], "a bounded number of lookups")
        let once = StrongBridge.select([cand("amor", 0, 4), cand("amado", 0, 4)], key: { $0 }) { _ in "AMOR, AMADO" }
        XCTAssertEqual(once.map(\.row), ["AMOR, AMADO"], "two glosses reaching one article show it once")
    }

    func testCandidatesRememberTheirOwnCode() {
        let idx = index(["G25": ["amar", "amor"], "G26": ["amor", "caridad"]])
        let got = StrongBridge.candidates(word: "amó", strongs: ["G26", "G25"], index: idx)
        XCTAssertEqual(got.first { $0.gloss == "amar" }?.code, "G25", "amar comes from G25, not from the first code")
        XCTAssertEqual(got.first { $0.gloss == "amor" }?.code, "G26")

        // «gloria» is first a root gloss of G2 (priority 2), then G1's own gloss (priority 0):
        // the better reading wins and so does its code.
        let rooted = index(["G9": ["gloria"], "G1": ["gloria"], "G2": ["honra"]], roots: ["G2": ["G9"]])
        let gloria = StrongBridge.candidates(word: "glorioso", strongs: ["G2", "G1"], index: rooted).first { $0.gloss == "gloria" }
        XCTAssertEqual(gloria?.priority, 0)
        XCTAssertEqual(gloria?.code, "G1")
    }

    func testGlossSourcePrefersSpanishStrongLexicons() {
        let mods = ["Thayer.lexi", "Strongs Plus.lexi", "strong-es_diccionario_strong_en_espaniol.lexi", "BDB.lexi", "Strongspa.lexi"].map {
            ModuleInfo(path: "/tmp/\($0)", filename: $0, title: "", abbreviation: "", kind: .lexicon, encrypted: false, hasStrongs: true, version: 1)
        }
        let order = StrongGlossSource.ranked(mods).map(\.filename)
        XCTAssertEqual(Array(order.prefix(2)), ["Strongspa.lexi", "strong-es_diccionario_strong_en_espaniol.lexi"])
        XCTAssertEqual(order[2], "Strongs Plus.lexi", "English Strong's Plus next (rejected later by the «amor» check)")
    }
}
