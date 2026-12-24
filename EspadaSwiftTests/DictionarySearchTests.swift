import GRDB
import XCTest
@testable import Espada

/// What a word opens in a dictionary, and that its green dot says the same. Invented entries only.
final class DictionarySearchTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("DictionarySearchTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    /// A dictionary with these topics, in this order, and with the index that nearly all have.
    private func dictionary(_ topics: [String], empty: [String] = [], text: String = "") throws -> ModuleDatabase {
        let path = folder.appendingPathComponent("\(UUID().uuidString).dcti").path
        try DatabaseQueue(path: path).write { d in
            try d.execute(sql: "CREATE TABLE Dictionary (Topic TEXT, Definition TEXT)")
            try d.execute(sql: "CREATE INDEX TopicIndex ON Dictionary (Topic)")
            for topic in topics { try d.execute(sql: "INSERT INTO Dictionary VALUES (?, ?)", arguments: [topic, empty.contains(topic) ? text : "Un artículo."]) }
        }
        return try ModuleDatabase(path: path)
    }

    /// The topics that open for a word in a dictionary with these. Its dot has to say the same.
    private func opened(
        _ word: String, in topics: [String], isEnglish: Bool = false, isTyped: Bool = false, numbers: [String] = [],
        file: StaticString = #filePath, line: UInt = #line
    ) throws -> [String] {
        let db = try dictionary(topics), search = DictionarySearch(word, isEnglish: isEnglish, isTyped: isTyped, numbers: numbers)
        let found = try db.dictionaryLookup(search).map(\.topic)
        XCTAssertEqual(try db.hasDictionaryHit(search), !found.isEmpty, "the dot of \(word)", file: file, line: line)
        return found
    }

    /// «fe», «ley», «luz» and «paz» said «Sin entrada» in all dictionaries that write «Fe», which are most.
    func test_aShortWord_opensItsEntry_howeverThatIsWritten() throws {
        for topic in ["fe", "FE", "Fe", "Fe\t", "FE.", "Fe,", "Fe ", "Fe:"] {
            XCTAssertEqual(try opened("fe", in: ["Fatiga", topic, "Febe"]), [topic], topic)
            XCTAssertEqual(try opened("Fe", in: ["Fatiga", topic, "Febe"]), [topic], topic)
        }
        for (word, topic) in [("ley", "Ley\t"), ("luz", "Luz."), ("día", "Día"), ("día", "DÍA"), ("día", "DIA"), ("Noé", "NOE"), ("Noé", "Noé\t"), ("río", "Río"), ("Ur", "Ur"), ("man", "Man")] {
            XCTAssertEqual(try opened(word, in: ["Ley antigua mal escrita", topic, "Zorro"].filter { $0 == topic || !$0.hasPrefix("Ley") }), [topic], word)
        }
        // SQLite knows no capitals but those of a–z.
        for (word, topic) in [("Señor", "SEÑOR"), ("señor", "SEÑOR, A"), ("ángel", "Ángel"), ("ángel", "ÁNGEL"), ("corazón", "CORAZÓN."), ("Jehová", "JEHOVÁ, YAHVÉ.")] {
            XCTAssertEqual(try opened(word, in: ["Antes", topic, "Zorro"]), [topic], word)
        }
    }

    /// «Casa, Palacio» stood there for «casa», and not «Casa».
    func test_theWordItself_comesFirst() throws {
        XCTAssertEqual(try opened("casa", in: ["Casa, Palacio", "Casa de Dios", "Casa", "Casamiento", "Casar"]), ["Casa", "Casa, Palacio", "Casa de Dios"])
        XCTAssertEqual(try opened("luz", in: ["LUZ, DAR A", "LUZ (n.)", "Luzbel"]), ["LUZ (n.)", "LUZ, DAR A"], "and then what is it, too")
        XCTAssertEqual(try opened("marido", in: ["mar", "marido"]), ["marido"])
        XCTAssertEqual(try opened("hijos", in: ["hijo", "hijos"]), ["hijos", "hijo"], "not in the order of the alphabet")
        XCTAssertEqual(try opened("mano", in: ["manojo", "mano(1)", "mano(2), na"]), ["mano(1)", "mano(2), na"])
        XCTAssertEqual(try opened("león", in: ["Leonardo", "León; Leona"]), ["León; Leona"])
        XCTAssertEqual(try opened("vida", in: ["Vida eterna", "Vidas"]), ["Vidas", "Vida eterna"], "what begins so, if there is nothing else")
        XCTAssertEqual(try opened("Bet", in: ["Betania", "Bet-el"]), ["Bet-el"])
    }

    func test_aPlural_opensItsSingular_andTheOtherWayAbout() throws {
        for (word, topic) in [
            ("ojos", "Ojo"), ("reyes", "Rey"), ("leyes", "LEY."), ("luces", "Luz"), ("raíces", "RAÍZ"), ("naciones", "Nación"), ("ángeles", "Ángel"), ("ángeles", "ANGEL"),
            ("jóvenes", "Joven"), ("días", "Día"), ("panes", "Pan"), ("tribus", "Tribu"), ("dioses", "DIOS"), ("eyes", "Eye"),
            ("nación", "Naciones, Tabla de las"), ("juez", "Jueces"), ("joven", "Jóvenes"), ("ciudad", "Ciudades de refugio"), ("ídolo", "IDOLOS"), ("ídolos", "Ídolo"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"]), [topic], word)
        }
        // These have another accent, and are no plurals of it.
        for (word, topic) in [
            ("Judá", "Judas"), ("sabía", "Sabias"), ("Tebas", "Tebaj"), ("papá", "Papas"), ("quemó", "Quemós"), ("Quemó", "QUEMOS"), ("iría", "Irías"), ("cede", "Cedes"), ("aqui", "Aquis"),
            ("anímale", "Animales"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"]), [], "\(word): \(topic)")
        }
        XCTAssertEqual(try opened("días", in: ["Diáspora", "Día"]), ["Día"])
        XCTAssertEqual(try opened("reyes", in: ["Reyes, Libros de los", "Rey"]), ["Rey", "Reyes, Libros de los"])
    }

    /// Two letters less, or an accent, and it is another word.
    func test_anotherWord_isNotOpened() throws {
        for (word, topic) in [
            ("marido", "Mar"), ("marido", "MAR"), ("salido", "sal"), ("leyendo", "Ley"), ("leyendo", "LEY"), ("antes", "Ante"), ("dio", "Dios"), ("dio", "DIOS"),
            ("amó", "Amo"), ("amó", "AMO"), ("amó", "Amós"), ("oró", "ORO"), ("rió", "Río"), ("irá", "Ira"), ("harás", "Harán"), ("hará", "Harán"), ("hará", "Hara"), ("será", "Sera"),
            ("años", "ano"), ("año", "ANO"), ("peña", "Pena"), ("caña", "Caná"), ("mano", "Mañoso"), ("días", "Diáspora"), ("arca", "Arcángel"), ("país", "Pai"), ("iris", "Iri"),
            ("para", "Paraíso"), ("para", "PARAÍSO"), ("sobre", "Sobreveedor"), ("no", "No"), ("No", "No"), ("el", "El"), ("él", "Él"), ("mas", "Mas"), ("ir", "Ir-semes"), ("di", "Di-zahab"),
            // A Bible prints the accents of its words, and capitals only for names and at the beginning of a sentence.
            ("rama", "Ramá"), ("ramas", "RAMÁ"), ("cesar", "César"), ("aman", "Amán"), ("tenido", "Teñido"), ("sueno", "Sueño"),
            ("Será", "Sera"), ("Hará", "Hara"), ("Amó", "Amo"), ("Oró", "ORO"),
            // What is left of a verb, or goes on from it, is another one.
            ("acabado", "Acab"), ("acabaron", "ACAB"), ("libró", "Libro"), ("rodearon", "Rode"), ("sacó", "Saco"), ("partió", "Partia"), ("barreré", "Barrera"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"]), [], "\(word): \(topic)")
        }
        // Small words are looked for as they are.
        XCTAssertEqual(try opened("para", in: ["Paraíso", "Para", "para"]), ["para"], "and Para is a town")
        XCTAssertEqual(try opened("sobre", in: ["sobre(1)", "sobreaguar"]), ["sobre(1)"])
        XCTAssertEqual(try opened("el", in: ["El", "el, la, lo"]), ["el, la, lo"])
        // Three of them are small in Spanish only.
        XCTAssertEqual(try opened("sin", in: ["Sin"]), [], "the desert")
        for word in ["sin", "sins", "Sin"] { XCTAssertEqual(try opened(word, in: ["Sin (1)"], isEnglish: true), ["Sin (1)"], word) }
        XCTAssertEqual(try opened("Son", in: ["Son of God"], isEnglish: true), ["Son of God"])
        XCTAssertEqual(try opened("sons", in: ["Son"], isEnglish: true), ["Son"])
        XCTAssertEqual(try opened("sin", in: ["Sin (1)"], isTyped: true), ["Sin (1)"], "nobody types the Spanish one")
    }

    /// What only begins like the word was opened for it, whatever followed: «Todopoderoso» for «todo», «Cadáver» for «cada».
    func test_whatOnlyBeginsLikeIt_isAnotherWord() throws {
        for (word, topic) in [
            ("todo", "Todopoderoso"), ("aquí", "Aquila"), ("Aquí", "Aquila"), ("mano", "Manoa"), ("dios", "Dióscuros"), ("cada", "Cadáver"), ("cosas", "Cosam"), ("bien", "Bienaventuranzas"),
            ("nada", "Nadab"), ("según", "Segundo"), ("medio", "Mediodía"), ("tienes", "Tienda"), ("Dios", "Diosa"), ("monte", "Montesquieu"), ("sale", "Salem"), ("espada", "Espadaña"), ("quedó", "Quedorlaomer"),
            // With an ending that others have in truth.
            ("alta", "Altar"), ("boca", "Bocado"), ("venga", "Vengador"), ("vengan", "Venganza"), ("parte", "Partidor"), ("Acab", "Acabar"), ("allá", "Allah"), ("media", "Mediador"), ("librado", "Libro"), ("costado", "Costa"),
            // What is left of the verb is none.
            ("sentó", "Sent"), ("acabó", "Acab"), ("salvó", "Salv"), ("partió", "Part"),
            // An English word, or a name.
            ("batalla", "Battlement"), ("compás", "Compassion"), ("Tales", "TALE-BEARER"), ("Hemos", "Hemo-"), ("Dices", "Dice-Playing"), ("tierra", "Tierra-zana"),
            // Some that begin alike from the root.
            ("marcar", "Marcos"), ("conversar", "Conversión"), ("estrellará", "Estrella"), ("tronó", "Trono"), ("lidiar", "Lidia"), ("Pecahías", "Pecado"), ("Pecajías", "Pecador"),
            ("asiré", "Asiria"), ("partamos", "Parto"), ("temer", "Temeridad"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"]), [], "\(word): \(topic)")
        }
        XCTAssertEqual(try opened("pasto", in: ["Pastor"], isTyped: true), [])
        XCTAssertEqual(try opened("judá", in: ["Judas"], isTyped: true), [])
    }

    func test_whatTheWordGoesOnWith_isOpened() throws {
        for (word, topic) in [
            ("habla", "Hablar"), ("esperan", "Esperanza"), ("confían", "Confianza"), ("pobre", "Pobreza"), ("salva", "Salvación"), ("salvado", "SALVADOR"), ("mandado", "Mandamiento"), ("justificados", "Justificación"),
            ("conocido", "Conocimiento"), ("eterna", "Eternal"), ("postrar", "Postrarse"), ("orden", "Ordenanza"), ("temo", "Temor"), ("gentes", "Gentiles"),
            ("clamó", "Clamor"), ("llamó", "LLAMAMIENTO"), ("llamé", "Llamar"), ("adoró", "Adoración"), ("cambió", "Cambiar"), ("respondió", "Responder"), ("cumplí", "Cumplimiento"), ("reunió", "Reunión"),
            ("alabad", "Alabanza"), ("bendecid", "Bendecir"), ("guardaos", "Guardar"), ("arrepentíos", "Arrepentimiento"), ("responded", "Responder"),
            // The names in English and those of the peoples.
            ("Jehová", "JEHOVAH"), ("Judá", "Judah"), ("José", "Joseph"), ("Manasés", "Manasseh"), ("Moab", "Moabita"), ("Israel", "Israelites"), ("Bet", "Bet-el"), ("Zera", "Zeraj"),
            ("egipcios", "Egipto"), ("árabe", "ARABIA"), ("Asirios", "Asiria"), ("filisteo", "Filistea"),
            // A verb that begins a sentence.
            ("Respondió", "Responder"), ("Cantad", "Cantar"), ("Llamó", "Llamamiento"), ("Aconteció", "Acontecimiento"),
            // Those with the noun that they have.
            ("pecó", "Pecado"), ("pecaron", "PECADO"), ("acabado", "Acabar"), ("bendijo", "Bendición"), ("resucitó", "RESURRECCIÓN"), ("resucitado", "Resurrección"), ("crucificado", "Crucifixión"),
            ("circuncidado", "Circuncisión"), ("redimidos", "Redención"), ("azotó", "Azote"), ("reinó", "Reino"), ("esperé", "Esperanza"), ("postré", "Postrarse"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"]), [topic], word)
        }
        XCTAssertEqual(try opened("habla", in: (1...40).map { "Hablax\($0)" } + ["Hablar"]), ["Hablar"], "though many others stand before it")
        // English goes on in its own way.
        for (word, topic) in [("king", "Kings"), ("pray", "Prayer"), ("know", "Knowledge"), ("forgive", "FORGIVENESS")] {
            XCTAssertEqual(try opened(word, in: ["Aaron", topic, "Zion"], isEnglish: true), [topic], word)
        }
        for (word, topic) in [("come", "Comer"), ("home", "Homer"), ("found", "Foundation"), ("made", "Madera")] {
            XCTAssertEqual(try opened(word, in: ["Aaron", topic, "Zion"], isEnglish: true), [], word)
        }
    }

    /// Words are typed in small letters, and headings have capitals within. («Sin entrada», each of these.)
    func test_aPhrase_isFoundHoweverItIsWritten() throws {
        for (phrase, topic) in [
            ("monte de los olivos", "Monte de los Olivos"), ("hijo del hombre", "HIJO DEL HOMBRE"), ("reino de dios", "Reino de Dios, El"), ("cena del señor", "Cena del Señor"),
            ("día de la expiación", "Día de la Expiación"), ("dia de la expiacion", "DÍA DE LA EXPIACIÓN"), ("Hijo de Dios", "Hijo de Dios"), ("sumo sacerdote", "Sumo Sacerdote (Cristo)"),
        ] {
            XCTAssertEqual(try opened(phrase, in: ["Aarón", "Monte de los Abarim", "Reino", "Hijo", topic, "Zorro"]), [topic], phrase)
        }
        XCTAssertEqual(try opened("monte de los olivos", in: ["Monte", "Monte de Dios", "Montes"]), [])
    }

    /// And names that end like a verb.
    func test_aNameTypedInSmallLetters_isNoVerb() throws {
        for (word, topic) in [
            ("noé", "NOE"), ("judá", "JUDA"), ("jehová", "Jehovah"), ("josué", "Josue"), ("sinaí", "Sinai"), ("jericó", "JERICO"), ("esaú", "Esau"), ("maná", "MANA"), ("fé", "Fe"), ("pié", "PIE"), ("josé", "JOSE"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"], isTyped: true), [topic], word)
        }
        XCTAssertEqual(try opened("fé", in: ["Fe de los padres", "Fe"], isTyped: true), ["Fe", "Fe de los padres"])
    }

    /// The article of the meaning goes before what is not the word's own.
    func test_theWordItself_andWhatOnlyBeginsWithIt() {
        for (word, topic) in [
            ("naciones", "Nación\t"), ("mano", "mano(1)"), ("león", "León; Leona"), ("perdonar", "Perdonar/Perdón"), ("amor", "AMOR"), ("amor", "Amor, El"), ("amor", "AMOR (de Dios)"), ("pecados", "PECADO"),
            ("luces", "LUZ"), ("corazón", "CORAZÓN"), ("Señor", "SEÑOR."),
        ] {
            XCTAssertTrue(DictionarySearch(word).isItself(topic), "\(word): \(topic)")
        }
        for (word, topic) in [("amó", "AMO"), ("amó", "Amo."), ("amor", "AMORREO"), ("fe", "Fe de Abraham"), ("amó", "Amor")] {
            XCTAssertFalse(DictionarySearch(word).isItself(topic), "\(word): \(topic)")
        }
    }

    func test_aVerb_opensWhatItComesFrom() throws {
        for (word, topic) in [
            ("enseñaba", "Enseñar"), ("enseñando", "Enseñanza"), ("enseñados", "ENSEÑANZA"), ("perdonado", "Perdón"), ("perdonará", "PERDÓN"), ("deleitarás", "Deleitar"), ("reinó", "Reino"),
            ("habitaban", "Habitación"), ("rápidamente", "Rápida"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"]), [topic], word)
        }
        XCTAssertEqual(try opened("Jesús", in: ["Jesurún", "Jesúa", "Jesucristo, Títulos de"]), ["Jesucristo, Títulos de"])
        XCTAssertEqual(try opened("Jesús", in: ["Jesucristo", "Jesús\t"]), ["Jesús\t"])
    }

    /// Typed without them, or printed so in an old Bible.
    func test_aWordWithoutItsAccent_opensIt() throws {
        for (word, topic) in [
            ("justificacion", "Justificación"), ("justificacion", "JUSTIFICACIÓN"), ("corazones", "Corazón"), ("dia", "Día"), ("Cain", "Caín"), ("Angel", "Ángel"), ("Padan", "Padán-aram"),
            ("Eufrates", "ÉUFRATES"), ("espana", "España"), ("compania", "COMPAÑÍA"), ("cesar", "César"), ("oracion", "Oración"), ("moises", "Moisés"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"], isTyped: word == word.lowercased()), [topic], word)
        }
        // English has none.
        for (word, topic) in [("angel", "Ángel"), ("vision", "VISIÓN"), ("dragon", "Dragón")] { XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"], isEnglish: true), [topic], word) }
        XCTAssertEqual(try opened("Moises", in: ["MOISÉS (Vida)", "Moisés"]), ["Moisés", "MOISÉS (Vida)"])
        // Old Bibles have few, and a dictionary may have one too many. But a verb is no noun, where there are both.
        for (word, topic) in [("congregacion", "Congregación"), ("principes", "Príncipe"), ("lagrimas", "LÁGRIMAS"), ("sacrificios", "Sacrifícios y Ofrendas."), ("practica", "Práctica")] {
            XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"]), [topic], word)
        }
        XCTAssertEqual(try opened("practica", in: ["Práctica", "Practicar"]), ["Practicar"])
        XCTAssertEqual(try opened("llamaron", in: ["Llamarón"]), [])
        XCTAssertEqual(try opened("trabajo", in: ["Trabajó para su sustento"]), [])
    }

    /// «Tomó» was a «Tomo», of which there are several in a library, and «puede» opened nothing.
    func test_theFormOfAVerb_opensTheVerb() throws {
        for (word, topic) in [
            ("tomó", "Tomar"), ("Tomó", "TOMAR"), ("salió", "Salir"), ("dijo", "DECIR"), ("puede", "Poder\t"), ("hizo", "hacer(1)"), ("dio", "DAR (v.)"), ("murió", "Morir."), ("vio", "Ver, Mirar"),
            ("oyó", "OÍR, ESCUCHAR"), ("pidieron", "Pedir"), ("busqué", "Buscar"), ("destruyó", "Destruir"), ("conozco", "Conocer"), ("escrito", "Escribir"), ("levantaos", "Levantarse"), ("lavó", "Lavar/se"),
            ("verte", "Ver"), ("díjole", "Decir"), ("abriendo", "Abrir"), ("echará", "Echar"), ("pedirá", "Pedir"), ("vengó", "Vengar"), ("atad", "Atar"), ("ir", "Irse"), ("bajó", "Bajar"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", "Bajo", "Dar a luz", "Dios", "Ido", "salio(1), lia", "Tomo", topic, "Zorro"]), [topic], word)
        }
        XCTAssertEqual(try opened("verte", in: ["Verter", "Ver"]).first, "Ver")
        // And then what is of the verb, or that of it.
        XCTAssertEqual(try opened("reinó", in: ["Reino", "Reinar", "Zorro"]), ["Reinar", "Reino"])
        XCTAssertEqual(try opened("bendijo", in: ["Bendición", "Bendecir", "Zorro"]), ["Bendecir", "Bendición"])
        XCTAssertEqual(try opened("salio", in: ["salio(1), lia", "Salir"], isTyped: true), ["salio(1), lia"], "typed, it is what stands there")
        XCTAssertEqual(try opened("salio", in: ["Salir"], isTyped: true), ["Salir"])
        // With and without the verb it is no other word.
        for (word, topic) in [
            ("tomó", "Tomo"), ("cayó", "Cayo"), ("Cayó", "Cayo"), ("callé", "Calle"), ("corté", "Corte"), ("mudó", "Mudo"), ("cerrado", "Cerro"), ("lanzó", "Lanza"), ("vengó", "Venir"), ("dio", "Dar a luz"),
            // These are nouns and names.
            ("ganado", "Ganar"), ("soldados", "Soldar"), ("pared", "Parir"), ("río", "Reír"), ("Moré", "Morar"), ("Atad", "Atar"), ("Amarías", "Amar"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", "Dios", topic, "Zorro"]), [], "\(word): \(topic)")
        }
    }

    /// In another language the verb is another word: a "Verse", a Mr. Caer, and «ser» is late in Latin.
    func test_theVerb_isOnlyLookedForInSpanish() throws {
        for (word, topics) in [("vio", ["God", "Verse"]), ("cayó", ["Caer, John", "Church"]), ("será", ["Deus, Dei", "Ser, Abb."]), ("dan", ["Dar", "Water"])] {
            XCTAssertEqual(try opened(word, in: topics), [], word)
            XCTAssertEqual(try opened(word, in: topics + ["DIOS.", "Hombre (Creación)"]).count, 1, word)
        }
    }

    // MARK: - Words that are two

    /// «Vino» is wine, and "came" where it has the number of that. «Dan» is Dan, but «dan» is not.
    func test_theFormOfAVerb_isNotTheWordWrittenLikeIt() throws {
        let topics = ["Dan", "Dar", "ERA", "HAYA", "Haber", "Media", "Medio", "Misma", "Mismo, A", "Oración", "Oro", "SER", "Venir", "Vino"]
        for (word, number, topic) in [
            ("vino", "H935", "Venir"), ("vino", "G2064", "Venir"), ("Vino", "H935", "Venir"), ("vino", "H3196", "Vino"), ("vino", nil, "Vino"),
            ("dan", nil, "Dar"), ("dan", "H5414", "Dar"), ("Dan", "H1835", "Dan"), ("Dan", nil, "Dan"), ("Dan", "H5414", "Dar"),
            ("era", "H1961", "SER"), ("Era", nil, "SER"), ("era", "H1637", "ERA"), ("haya", nil, "Haber"), ("haya", "H1265", "HAYA"),
            ("misma", nil, "Mismo, A"), ("Misma", nil, "Misma"), ("media", "H2677", "Medio"), ("Media", "H4074", "Media"), ("oro", "H2091", "Oro"),
        ] as [(String, String?, String)] {
            XCTAssertEqual(try opened(word, in: topics, numbers: [number].compactMap { $0 }), [topic], "\(word) \(number ?? "")")
        }
        XCTAssertEqual(try opened("oro", in: ["Oro", "Orar"], numbers: ["G4336"]), ["Orar"])
        XCTAssertEqual(try opened("vino", in: topics, numbers: ["H3196", "H935"]), ["Vino"], "the first is its own")
        // In English, or typed, it is none.
        XCTAssertEqual(try opened("vino", in: topics, isTyped: true, numbers: ["H935"]), ["Vino"])
        XCTAssertEqual(try opened("dan", in: topics, isEnglish: true), ["Dan"])
        // Nor is it what stands there, for what only begins with the verb.
        XCTAssertEqual(try opened("dan", in: ["Dan", "Dar a luz"]), [])
        XCTAssertEqual(try opened("dar", in: ["Dan", "Dar a luz"]), ["Dar a luz"])
        XCTAssertEqual(DictionarySearch("vino", numbers: ["H935"]).lemma, "venir")
        XCTAssertNotEqual(DictionarySearch("vino", numbers: ["H935"]).key, DictionarySearch("vino").key, "their dots are two")
    }

    /// Some write Kedar «Quedar», and Sacar, Misma, Peor and Sala are in the Bible, too.
    func test_anOrdinaryWord_isNobodysName() throws {
        let names = ["Cesar", "Misma", "Peor", "Quedar", "Sacar", "Sala", "Tiro"]
        for word in ["cesar", "misma", "peor", "quedar", "quedó", "Quedó", "quedará", "quedaron", "sacar", "saca", "sacó", "sala", "tiro", "tiros"] {
            XCTAssertEqual(try opened(word, in: names), [], word)
            XCTAssertEqual(try opened(word, in: names.map { $0 + ", hijo de alguien" }), [], word)
        }
        for name in names {
            XCTAssertEqual(try opened(name, in: names), [name])
            XCTAssertEqual(try opened(name.lowercased(), in: names, isTyped: true), [name], "nobody types a capital")
        }
        // (Without its accent, too.)
        XCTAssertEqual(try opened("Timon", in: ["Timón"]), ["Timón"])
        XCTAssertEqual(try opened("Ahi", in: ["AHÍ, HIJO DE SEMER"], isEnglish: true), ["AHÍ, HIJO DE SEMER"])
        XCTAssertEqual(try opened("timon", in: ["Timón"], isTyped: true), ["Timón"])
        for word in ["sacar", "saca", "Saca"] { XCTAssertEqual(try opened(word, in: ["SACAR (n.)", "SACAR (v.)"]), ["SACAR (v.)"], word) }
        for (word, topic) in [
            ("cesar", "cesar"), ("cesar", "CESAR"), ("peor", "PEOR (adj.)"), ("quedar", "quedar"), ("quedó", "quedar"), ("quedó", "QUEDAR"), ("quedó", "Quedarse"), ("saca", "SACAR (v.)"), ("sala", "sala"),
        ] {
            XCTAssertEqual(try opened(word, in: ["Aarón", topic, "Zorro"]), [topic], "\(word): \(topic)")
        }
    }

    func test_theMarksAroundAWord_areNoneOfIt() throws {
        XCTAssertEqual(DictionarySearch("«Fe»").word, "Fe")
        for word in ["", "  ", "…"] {
            XCTAssertNil(DictionarySearch(word).word)
            XCTAssertEqual(try opened(word, in: ["Fe"]), [])
        }
    }

    /// What the interlinear has for a word is Spanish: «dice» is no "Dice", and «ira» none of "IRA".
    func test_theWordOfTheInterlinear_isOnlyLookedForInSpanish() throws {
        func opened(_ word: String, in topics: [String], concepts: [String] = []) throws -> [String] {
            let there = DictionarySearch.There(
                word: InterlinearWord(word: word, isReinaValera: true), search: DictionarySearch(word),
                concepts: concepts.map { StrongBridge.Candidate(gloss: $0, priority: 0, shared: 4, code: "H1588") }
            )
            let db = try dictionary(topics), found = try db.dictionaryLookup(there)
            XCTAssertEqual(try db.hasDictionaryHit(there), !found.isEmpty, "the dot of \(word)")
            XCTAssertTrue(found.allSatisfy { $0.wordThere == there.word })
            return found.map(\.topic)
        }
        XCTAssertEqual(try opened("huerto", in: ["Dios", "HUERTO", "Tierra"]), ["HUERTO"])
        XCTAssertEqual(try opened("huerto", in: ["JERUSALEN", "Huerto"]), ["Huerto"])
        for topics in [["God", "Earth", "Dice", "Ira"], ["Dice", "Ira"], ["Dios", "GOD", "Heaven", "Dice", "Ira"]] {
            for word in ["dice", "ira"] { XCTAssertEqual(try opened(word, in: topics), [], word) }
        }
        // Its meaning, where there is none for itself, and before what only begins like it.
        XCTAssertEqual(try opened("amó", in: ["Dios", "Amo", "Amor"], concepts: ["amor"]), ["Amor"])
        XCTAssertEqual(try opened("huertos", in: ["Dios", "Huerta", "Huerto"], concepts: ["huerta"]), ["Huerto"])
        XCTAssertEqual(try opened("pecaron", in: ["Dios", "Pecado", "Pecar"], concepts: ["pecar"]), ["Pecar", "Pecado"])
        XCTAssertEqual(try opened("pecaron", in: ["Dios", "Pecado", "Pecador"], concepts: ["pecador"]), ["Pecador", "Pecado"])
        // But not before the verb that it is a form of.
        XCTAssertEqual(try opened("vio", in: ["Dios", "Ver", "Vista"], concepts: ["vista"]), ["Ver", "Vista"])
        XCTAssertEqual(try opened("mandó", in: ["Dios", "Mandamiento", "Mandar", "Mandato"], concepts: ["mandato"]), ["Mandar", "Mandato", "Mandamiento"])
        XCTAssertEqual(try opened("DIOS.", in: ["DIOS.", "Dice"]), ["DIOS."])
        // One that has it twice shows it once.
        XCTAssertEqual(try opened("huerto", in: ["Dios", "Huerto", "Huerto"]), ["Huerto"])
    }

    /// All that is asked for a word is asked for its dot, and nothing else.
    func test_theDot_saysWhatOpens() {
        let topics = """
            Fe|FE|fe|Fe\t|Fe.|Fe de Cristo|Fe-confianza|Febe|Dios|DIOS|dios|Dios, nombres de|Dios (heb.)|Diosa|Dioses|Día|Dia|DÍA|Día de Jehová|Diáspora|Días|Año|año|ano|Ano|Anosmia|Mar|Mar Rojo|mar(1)|Marido|\
            Amo|Amor|AMOR.|Amós|Amoroso|amar|El|EL|el, la, lo|Él|él|No|no|No-amón|Para|para|Paraíso|Paran|Nación|NACIONES|Naciones, tabla de las|Nacional|Perdón|Perdonar|Perdonar/Perdón|Enseñar|Enseñanza|Ensenada|\
            Jesús|Jesucristo|JESÚS (Vida)|Jesurún|Harán|Hara|Harapo|Sin|SIN|Sin, desierto de|Sión|Corazón|CORAZÓN|corazon|Corazones|Joven|Jóvenes|Juez|Jueces|Caín|Cain|Caña|Caná|cana|Reino|Reino de Dios|Reina
            """.components(separatedBy: "|")
        var opens = 0
        for word in """
            fe|Fe|Dios|dios|dioses|día|días|dia|año|años|ano|mar|mares|marido|amó|amo|amor|amaba|El|el|él|no|No|para|nación|naciones|nacion|perdón|perdonó|perdonará|perdonado|enseñó|enseñaba|Jesús|Jesus|harás|hará|Harán|\
            sin|Sin|sino|Sion|corazón|corazones|corazon|jóvenes|joven|juez|jueces|Caín|Cain|caña|cañas|Caná|reinó|reino|reinos|reina|hijo de Dios|Jesurún, el justo
            """.components(separatedBy: "|") {
            for search in [DictionarySearch(word), DictionarySearch(word, isEnglish: true), DictionarySearch(word, isTyped: true)] {
                for topic in topics {
                    for isInSpanish in [true, false] {
                        let found = search.results(topic: { $0 }, isInSpanish: { isInSpanish }, equal: { $0.contains(topic) ? [topic] : [] }, range: { $0.contains(topic) && $1 > 0 ? [topic] : [] })
                        let isAsked = (isInSpanish ? [search.every, search.everyVerb] : [search.every]).contains { $0.topics.contains(topic) || $0.ranges.contains { $0.contains(topic) } }
                        XCTAssertEqual(isAsked, !found.isEmpty, "\(search.key): \(topic)")
                        opens += isInSpanish ? found.count : 0
                    }
                }
                XCTAssertLessThan(search.every.ranges.count + search.everyVerb.ranges.count, 100, word)
            }
        }
        XCTAssertGreaterThan(opens, 300, "it does not agree because nothing opens")
        XCTAssertLessThan(opens, 900, "nor because everything does")
    }

    /// A damaged one has its headings in some rows and the text in others, under its first words.
    func test_aHeadingWithoutText_isNoEntry() throws {
        let blank = (1...30).map { "Dios \($0)" } + ["Fe", "FE.", "Dios"]
        // (e-Sword writes «<new>» for one that is still to be written.)
        for text in ["", "<p>&lt;new&gt;</p>"] {
            let db = try dictionary(blank + ["Dios de los amonitas", "Ley"], empty: blank, text: text)
            for (word, topics) in [("fe", []), ("Dios", ["Dios de los amonitas"]), ("ley", ["Ley"])] {
                let search = DictionarySearch(word)
                XCTAssertEqual(try db.dictionaryLookup(search).map(\.topic), topics, text)
                XCTAssertEqual(try db.hasDictionaryHit(search), !topics.isEmpty, "the dot of \(word) \(text)")
            }
        }
        // One that has something, but nothing to read, does not stop the search.
        let db = try dictionary(["Gracia", "GRACIA (don)", "Gracioso"], empty: ["Gracia"], text: "<p><img src=\"a.png\"/></p>")
        XCTAssertEqual(try db.dictionaryLookup(query: "gracia").map(\.topic), ["GRACIA (don)"])
        for text in ["<br/>", "<p> </p>", "<p><br></p>\n"] {
            let db = try dictionary(["Gracia", "Paz"], empty: ["Gracia", "Paz"], text: text)
            XCTAssertEqual(try db.dictionaryLookup(query: "gracia").map(\.topic), [], text)
            XCTAssertFalse(try db.hasDictionaryHit(DictionarySearch("gracia")), "the dot of \(text)")
        }
        // Nor do as many of them as are looked at at once. (Of a longer one only reading it tells.)
        let many = (1...50).map { "Ley \($0)" }, picture = "<p><img src=\"\(String(repeating: "a", count: 40)).png\"/></p>"
        XCTAssertEqual(try dictionary(many + ["Ley de paz"], empty: many, text: picture).dictionaryLookup(query: "Ley").map(\.topic), ["Ley de paz"])
        for text in ["Fe.", "<p>Fe", "a", "Fe<br/>", "<b>v</b>", " Fe", "<p>\n Fe</p>"] {
            XCTAssertTrue(try dictionary(["Gracia"], empty: ["Gracia"], text: text).hasDictionaryHit(DictionarySearch("gracia")), "\(text) is an article")
        }
    }

    /// «Amó» → «Amor»: the article of the meaning was never found where it is written so.
    func test_theBridge_findsAHeading() throws {
        for topic in ["Amor", "AMOR", "Amor\t", "Amor.", "Amor, Caridad"] {
            let db = try dictionary(["Amo", topic, "Amorreo"])
            let found = try db.strongBridgeEntries(candidates: [StrongBridge.Candidate(gloss: "amor", priority: 0, shared: 3, code: "G25")])
            XCTAssertEqual(found.map(\.topic), [topic])
        }
        // «Sacó» with its number, where Sacar is a man.
        for (topics, topic) in [(["Sacar"], nil), (["Sacar", "sacar"], "sacar"), (["SACAR"], "SACAR")] as [([String], String?)] {
            let found = try dictionary(topics).strongBridgeEntries(candidates: [StrongBridge.Candidate(gloss: "sacar", priority: 0, shared: 4, code: "H3318")])
            XCTAssertEqual(found.first?.topic, topic)
        }
    }
}
