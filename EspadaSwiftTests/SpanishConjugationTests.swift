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
    }
}
