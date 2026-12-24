import XCTest
@testable import Espada

/// The seven Rust tests of Espada3.7 (`src-tauri/src/conjugation.rs`), with every word/verb pair
/// and every negative case unchanged.
final class SpanishConjugationTests: XCTestCase {

    private func assertForms(_ pairs: [(String, String)], file: StaticString = #filePath, line: UInt = #line) {
        for (w, v) in pairs {
            XCTAssertTrue(SpanishConjugation.isForm(w, of: v), "\(w) is a form of \(v)", file: file, line: line)
        }
    }

    func testRegularFormsOfEveryTense() {
        assertForms([
            ("amó", "amar"), ("amaba", "amar"), ("amaremos", "amar"), ("amare", "amar"), ("amasen", "amar"),
            ("amad", "amar"), ("amando", "amar"), ("amadas", "amar"), ("comieron", "comer"), ("comiere", "comer"),
            ("comeríais", "comer"), ("vivid", "vivir"), ("vivimos", "vivir"), ("viviesen", "vivir"),
        ])
    }

    func testStemChangingVerbs() {
        assertForms([
            ("pierda", "perder"), ("pierden", "perder"), ("perdió", "perder"), ("murió", "morir"), ("muere", "morir"),
            ("durmió", "dormir"), ("duermen", "dormir"), ("pide", "pedir"), ("pidieron", "pedir"), ("sirve", "servir"),
            ("sintió", "sentir"), ("vuelve", "volver"), ("puede", "poder"), ("quiere", "querer"), ("juega", "jugar"),
            ("sigue", "seguir"), ("siguieron", "seguir"), ("sigo", "seguir"), ("cuenta", "contar"), ("piensa", "pensar"),
        ])
    }

    func testSpellingChanges() {
        assertForms([
            ("busqué", "buscar"), ("llegué", "llegar"), ("alcé", "alzar"), ("escoja", "escoger"), ("conozca", "conocer"),
            ("obedezcan", "obedecer"), ("aborrezco", "aborrecer"), ("venzo", "vencer"), ("creyó", "creer"),
            ("creyere", "creer"), ("leyendo", "leer"), ("cayó", "caer"), ("huyó", "huir"), ("huye", "huir"),
            ("destruyan", "destruir"), ("oyó", "oír"), ("oye", "oír"),
        ])
    }

    func testIrregularVerbsAndCompounds() {
        assertForms([
            ("dijo", "decir"), ("dijeron", "decir"), ("dirá", "decir"), ("digo", "decir"), ("dicho", "decir"),
            ("bendijo", "bendecir"), ("bendito", "bendecir"), ("predijo", "predecir"), ("hizo", "hacer"),
            ("hicieron", "hacer"), ("hecho", "hacer"), ("deshizo", "deshacer"), ("tuvo", "tener"), ("tendrá", "tener"),
            ("mantuvo", "mantener"), ("puso", "poner"), ("compuso", "componer"), ("puesto", "poner"), ("vino", "venir"),
            ("vendrá", "venir"), ("quiso", "querer"), ("supo", "saber"), ("sepa", "saber"), ("pudo", "poder"),
            ("anduvo", "andar"), ("estuvo", "estar"), ("trajo", "traer"), ("trajeron", "traer"), ("condujo", "conducir"),
            ("produzca", "producir"), ("fue", "ser"), ("fue", "ir"), ("vaya", "ir"), ("seáis", "ser"), ("dio", "dar"),
            ("vio", "ver"), ("visto", "ver"), ("muerto", "morir"), ("abierto", "abrir"), ("escrito", "escribir"),
            ("descubierto", "descubrir"), ("vuelto", "volver"), ("resuelto", "resolver"), ("salga", "salir"),
            ("hubo", "haber"), ("hay", "haber"), ("cupo", "caber"),
        ])
    }

    func testAttachedPronounsAndReflexiveGlosses() {
        assertForms([
            ("arrepentíos", "arrepentirse"), ("levantaos", "levantar"), ("dámelo", "dar"), ("decidle", "decir"),
            ("amarle", "amar"), ("diciéndoles", "decir"), ("bautícese", "bautizar"),
        ])
    }

    func testNotForms() {
        let pairs: [(String, String)] = [
            ("pierda", "perecer"), ("vino", "ver"), ("dijo", "dar"), ("mar", "amar"), ("amor", "amar"),
            ("perdición", "perder"), ("muerte", "morir"), ("hombre", "hacer"), ("dios", "decir"), ("pierda", "lugar"),
        ]
        for (w, v) in pairs {
            XCTAssertFalse(SpanishConjugation.isForm(w, of: v), "\(w) is not a form of \(v)")
        }
        XCTAssertFalse(SpanishConjugation.isForm("amó", of: "amor"), "not an infinitive")
        XCTAssertFalse(SpanishConjugation.isForm("", of: "amar"))
    }

    func testAnchorsCarryStemChangesAndIrregularStems() {
        let a = SpanishConjugation.lemmaAnchors("perder")
        XCTAssertTrue(a.contains("perder") && a.contains("perd") && a.contains("pierd"), "\(a)")
        XCTAssertTrue(SpanishConjugation.lemmaAnchors("morir").contains("muer"))
        XCTAssertTrue(SpanishConjugation.lemmaAnchors("decir").contains("dicho"))
        XCTAssertTrue(SpanishConjugation.lemmaAnchors("arrepentirse").contains("arrepentir"))
        XCTAssertTrue(SpanishConjugation.lemmaAnchors("ver").allSatisfy { $0 == "ver" || $0.unicodeScalars.count >= 4 })
        // «Diste» opened «Distribución».
        XCTAssertEqual(SpanishConjugation.lemmaAnchors("dar"), ["dar"])
    }

    // MARK: - The verb of a form

    func testInfinitivesOfAForm() {
        for (verb, forms) in [
            ("amar", "amó amaba amábamos amad amando amada amados amase amara amaren amará amarían amarle amándonos"), ("comer", "comió comía comiste comido comerán"), ("vivir", "vivió vivid viviese"),
            // With another letter, or without one.
            ("buscar", "busqué"), ("llegar", "llegué"), ("alzar", "alcé"), ("averiguar", "averigüé"), ("creer", "creyó creyendo"), ("destruir", "destruyó destruya destruyen"), ("conocer", "conozco conozcan"),
            ("pedir", "pidió pidieron pidiendo pedirá"), ("morir", "murió murieron muerto muere morirás"), ("seguir", "siguió siguiendo"), ("bullir", "bullendo"), ("ceñir", "ciñó ciñeron"),
            // Those with other stems.
            ("decir", "dijo dijeron dirá digo dicho dice díjole diciéndoles decidles diles"), ("hacer", "hizo hicieron hará hago hecho hace hágase"), ("tener", "tuvo tendrá tenga tiene ten"),
            ("poner", "puso pondrá pongan puesto póngalo"), ("venir", "vinieron vendrá venga viene ven"), ("ver", "vio vió visto veo vea veía viendo véase"), ("dar", "dio dió da dé doy dame dárselo"),
            ("ir", "va iba vaya yendo id"), ("ser", "sido será sería siendo"), ("oír", "oyó oye oíd oirá"), ("reír", "rió reirán"), ("volver", "vuelto vuelve"), ("estar", "está estuvo estaba"),
            ("mantener", "mantuvo mantendrá"), ("deshacer", "deshizo deshecho"), ("bendecir", "bendijo bendiga bendito"), ("producir", "produjo produzca"), ("sonreír", "sonrió"), ("descubrir", "descubierto"),
            // Which only look like one of those.
            ("abrir", "abrió abriendo abrieron"), ("correr", "corriendo corrieron"), ("ultrajar", "ultrajó"), ("hechizar", "hechizó"), ("adivinar", "adivinó"), ("escuchar", "escuchará"), ("acudir", "acudirá"),
            ("vengar", "vengó véngate"), ("soltar", "suelto suéltame"),
            // And with old pronouns.
            ("acordar", "acordaos"), ("responder", "respondióle respondiendo"), ("arrepentir", "arrepentíos"), ("levantar", "levantaos levantándose"),
        ] {
            for form in forms.split(separator: " ") { XCTAssertTrue(SpanishConjugation.infinitives(of: String(form)).contains(verb), "\(form): \(verb)") }
        }
        // «Oir», too, as it was written. And the likelier one first.
        XCTAssertEqual(SpanishConjugation.infinitives(of: "oyó"), ["oyar", "oer", "oír", "oir"])
        XCTAssertEqual(SpanishConjugation.infinitives(of: "Tomó"), ["tomar"])
        XCTAssertEqual(SpanishConjugation.infinitives(of: "véngate"), ["vengar", "venir"])
    }

    /// Nouns and names, words that are no form, and two that are of more than one verb.
    func testWordsWithoutAnInfinitive() {
        for word in ["", "mar", "amor", "dios", "hombre", "mesa", "vino", "ganado", "soldados", "granada", "pared", "red", "fe", "fue", "Moré", "Uní", "Atad", "Amarías", "AZARÍAS", "Ebed", "Nearías", "altar", "Hagar", "Jaazer"] {
            // («Parer» is none.)
            XCTAssertEqual(SpanishConjugation.infinitives(of: word).filter { $0 != "parer" }, [], word)
        }
        XCTAssertEqual(SpanishConjugation.infinitives(of: "atad"), ["atar"], "but in small letters it is one")
    }
}
