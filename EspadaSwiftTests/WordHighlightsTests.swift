import XCTest
@testable import Espada

/// Words of a verse with a colour of their own: kept with the verse's words, and found again on
/// whatever page they stand (`WordHighlights`). Placeholder verses.
final class WordHighlightsTests: XCTestCase {
    private typealias Wording = WordHighlights.Wording

    private func words(_ text: String) -> [String] {
        VerseWords([BibleTextRun(text: text, isWordsOfChrist: false)]).list
    }

    /// The marked words of a page, as «word:colour».
    private func shown(_ wordings: [Wording], on text: String) -> [String] {
        let page = words(text)
        return WordHighlights.colors(of: wordings, on: page).sorted { $0.key < $1.key }
            .map { "\(page[$0.key]):\($0.value.rawValue)" }
    }

    private func mark(_ picked: Set<Int>, _ color: HighlightColor?, _ text: String, in wordings: [Wording] = []) -> [Wording] {
        WordHighlights.marking(picked, color, on: words(text), in: wordings)
    }

    // MARK: In the Bible they were marked in

    func test_oneWord_andOnlyThatOne() {
        let text = "La luz del monte, y la luz del valle."
        let marked = mark([5], .yellow, text)
        XCTAssertEqual(WordHighlights.colors(of: marked, on: words(text)), [5: .yellow], "the second «la», not the first")
        XCTAssertEqual(shown(marked, on: text), ["la:yellow"])
    }

    func test_severalWords_eachWithItsColour() {
        let text = "La luz del monte brilla sobre la ciudad."
        var marked = mark([1, 2, 3], .green, text)
        marked = mark([7], .pink, text, in: marked)
        XCTAssertEqual(shown(marked, on: text), ["luz:green", "del:green", "monte:green", "ciudad:pink"])
        // Another colour over the middle one, then the first left without any.
        marked = mark([2], .blue, text, in: marked)
        marked = mark([1], nil, text, in: marked)
        XCTAssertEqual(shown(marked, on: text), ["del:blue", "monte:green", "ciudad:pink"])
        marked = mark(Set(0..<8), nil, text, in: marked)
        XCTAssertTrue(marked.isEmpty, "nothing is kept of a verse with nothing marked")
    }

    func test_strokes_areTheWordsSideBySideInOneColour() {
        let strokes = WordHighlights.strokes(of: [4: .pink, 1: .green, 2: .green, 3: .green, 6: .pink])
        XCTAssertEqual(strokes, [
            .init(words: 1...3, color: .green), .init(words: 4...4, color: .pink), .init(words: 6...6, color: .pink),
        ])
    }

    // MARK: In another Bible

    func test_anotherWording_showsTheSameWords_whereverTheyStand() {
        let marked = mark([4, 5], .yellow, "Porque así dio a su Siervo escogido al pueblo.")
        XCTAssertEqual(shown(marked, on: "Porque así dio a su Siervo escogido al pueblo."), ["su:yellow", "Siervo:yellow"])
        let other = "Así dio Dios al pueblo entero, sí: dio a su siervo elegido."
        XCTAssertEqual(shown(marked, on: other), ["su:yellow", "siervo:yellow"], "whatever its capitals")
        XCTAssertEqual(shown(marked, on: "Nada de esto está aquí."), [])
    }

    func test_anOldSpelling_isTheSameWord() {
        let marked = mark([1], .blue, "Entonces dió la luz á todos.")
        XCTAssertEqual(shown(marked, on: "Entonces dio la luz a todos."), ["dio:blue"])
        // In capitals a Greek word has no sigma of its own to end with.
        XCTAssertEqual(shown(mark([1], .blue, "\u{3BF} \u{3BB}\u{3CC}\u{3B3}\u{3BF}\u{3C2}"), on: "\u{39F} \u{39B}\u{39F}\u{393}\u{39F}\u{3A3}").count, 1)
    }

    func test_smallWordsAlone_areNotThePhraseThatWasMarked() {
        let marked = mark([2, 3, 4], .green, "Hizo todo de la nada.")
        XCTAssertEqual(shown(marked, on: "Hizo todo de la nada."), ["de:green", "la:green", "nada:green"])
        XCTAssertEqual(shown(marked, on: "Todo lo hizo de pronto, la tarde aquella."), [])
        // Marked by itself, a small word is looked for as any other.
        XCTAssertEqual(shown(mark([2], .green, "Hizo todo de la nada."), on: "Hizo todo de pronto."), ["de:green"])
    }

    func test_whatIsLeftOfAPhrase_isShownIfItSaysSomething() {
        // «la» was, wherever the word after it was another one, and «para» was.
        XCTAssertEqual(shown(mark([1, 2], .green, "Cruzó la llanura."), on: "Cruzó la pradera."), [])
        XCTAssertEqual(shown(mark([1, 2], .green, "Quedó para siempre allí."), on: "Quedó para el invierno."), [])
        XCTAssertEqual(shown(mark([2, 3], .green, "She crossed the plain."), on: "She crossed the meadow."), [])
        // «fe», «luz», «paz», «ley» are as short.
        XCTAssertEqual(shown(mark([1, 2, 3, 4], .green, "Cuidaban la fe de ellos."), on: "Cuidaban la fe que tenían."), ["la:green", "fe:green"])
        // Greek has its own small words, known by their length.
        XCTAssertEqual(shown(mark([1, 2], .green, "\u{3B5}\u{3B9}\u{3B4}\u{3B5}\u{3BD} \u{3C4}\u{3BF}\u{3BD} \u{3BF}\u{3B9}\u{3BA}\u{3BF}\u{3BD}"), on: "\u{3B5}\u{3B9}\u{3B4}\u{3B5}\u{3BD} \u{3C4}\u{3BF}\u{3BD} \u{3B1}\u{3B3}\u{3C1}\u{3BF}\u{3BD}"), [])
    }

    func test_aWordThatStandsElsewhereInTheSentence_isFound() {
        let one = "Al amanecer abrió Marta la puerta y la ventana.", other = "Marta, al amanecer, abrió la puerta y la ventana."
        XCTAssertEqual(shown(mark([3], .yellow, one), on: other), ["Marta:yellow"])
        XCTAssertEqual(shown(mark([0], .yellow, other), on: one), ["Marta:yellow"])
        XCTAssertEqual(shown(mark([2], .pink, "Ella trajo luz a la casa."), on: "Trajo a la casa luz."), ["luz:pink"], "however short")
        XCTAssertEqual(shown(mark([5, 6], .blue, "Para que todo aquel que en ella confía, viva."), on: "Para que todo aquel que confía en ella, viva."), ["en:blue", "ella:blue"])
        // With two of them in the verse there is no telling which.
        XCTAssertEqual(shown(mark([0], .yellow, "Marta vio la casa y entró."), on: "Entonces vio la casa y entró Marta con Marta."), [])
        XCTAssertEqual(shown(mark([0], .yellow, "Ana luz"), on: "luz Ana Ana"), [])
        XCTAssertEqual(shown(mark([1], .yellow, "luz y"), on: "y luz"), [], "nor is a small word looked for elsewhere")
        XCTAssertEqual(WordHighlights.colors(of: mark([1], .yellow, "luz Eva Ana"), on: words("luz Eva Eva Ana")), [1: .yellow], "the one beside the word before")
    }

    func test_inATextAsLongAsAChapter_whatStandsInTheSameOrderIsFound_andNothingTakesTooLong() {
        let long = (0..<600).map { "p\($0)" }
        // The first three words stand at the end there: in a verse they are found.
        func moved(_ words: [String]) -> [String] { Array(words.dropFirst(3) + words.prefix(3)) }
        let verse = Array(long.prefix(30))
        XCTAssertEqual(WordHighlights.pairs(verse, moved(verse)).count, 30)
        let pairs = WordHighlights.pairs(long, moved(long))
        XCTAssertEqual(pairs.count, 597)
        XCTAssertEqual([pairs[0], pairs[3], pairs[599]], [nil, 0, 596])
        // And one no Bible has is left alone.
        XCTAssertEqual(WordHighlights.pairs((0..<3_200).map { "p\($0)" }, (0..<3_200).map { "p\($0)" }), [:])
    }

    /// An interlinear has whole phrases where a Bible has words. What was found for the words is
    /// remembered: given for the phrases too, it named a sixth one of two, and the tap crashed.
    func test_aTextInPhrases_isNotTakenForTheSameTextInWords() {
        let verse = words("Aquella tarde volvió la hija menor del molino"), phrases = ["la hija", "menor", "del molino"]
        XCTAssertEqual(WordHighlights.pairs(verse, words("la hija menor del molino")), [3: 0, 4: 1, 5: 2, 6: 3, 7: 4])
        XCTAssertEqual(WordHighlights.pairs(verse, phrases), [5: 1])
        XCTAssertEqual(WordHighlights.pairs(phrases, verse), [1: 5])
        // Nor is where one text ends and the other begins.
        XCTAssertEqual(WordHighlights.pairs(["molino", "alto"], ["molino"]), [0: 0])
        XCTAssertEqual(WordHighlights.pairs(["molino"], ["alto", "molino"]), [0: 1])
    }

    func test_whereTwoMarksMeetOnAWord_theOneMadeInThatBibleShows_andBothGoWithIt() {
        // «la» of «la casa» is not shown in the other Bible, so it could be marked there by itself.
        let one = "Vio la casa.", other = "Vio la tienda."
        let marked = mark([1], .pink, other, in: mark([1, 2], .yellow, one))
        XCTAssertEqual(shown(marked, on: one), ["la:yellow", "casa:yellow"])
        XCTAssertEqual(shown(marked, on: other), ["la:pink"])
        let without = mark([1], nil, one, in: marked)
        XCTAssertEqual(shown(without, on: one), ["casa:yellow"])
        XCTAssertEqual(shown(without, on: other), [])
    }

    func test_aPhraseThatStandsThereWordForWord_isMarkedInOnePiece() {
        // Lined up word by word, the «la» of the page is the first one: «casa» had the colour alone.
        XCTAssertEqual(shown(mark([4, 5], .yellow, "Vio la luz y la casa."), on: "Vio la casa."), ["la:yellow", "casa:yellow"])
    }

    func test_aClosingQuote_isNoPartOfTheWord() {
        XCTAssertEqual(shown(mark([2], .yellow, "Dijo: ‘Mi casa’ es esta."), on: "Dijo: Mi casa es esta."), ["casa:yellow"])
        XCTAssertEqual(shown(mark([2], .yellow, "Dijo: Mi casa es esta."), on: "Dijo: ‘Mi casa’ es esta."), ["casa’:yellow"])
    }

    // MARK: One mark beside another

    func test_aMarkOfSmallWords_staysInEveryBible_whateverIsMarkedBesideIt() {
        // «por nosotros» was taken for a part of «murió por nosotros», which the other Bible does
        // not have: it was gone there, and marking it again did not bring it back.
        let one = "Marta murió por nosotros.", other = "Marta fue entregada por nosotros."
        let marked = mark([2, 3], .yellow, one)
        XCTAssertEqual(shown(marked, on: other), ["por:yellow", "nosotros:yellow"])
        let beside = mark([1], .pink, one, in: marked)
        XCTAssertEqual(shown(beside, on: one), ["murió:pink", "por:yellow", "nosotros:yellow"])
        XCTAssertEqual(shown(beside, on: other), ["por:yellow", "nosotros:yellow"])
        XCTAssertEqual(shown(mark([1], nil, one, in: beside), on: other), ["por:yellow", "nosotros:yellow"])
        // The other way round, and in the colour of the first: it is there by itself, as before.
        XCTAssertEqual(shown(mark([2, 3], .yellow, one, in: mark([1], .pink, one)), on: other), ["por:yellow", "nosotros:yellow"])
        XCTAssertEqual(shown(mark([1], .yellow, one, in: marked), on: other), ["por:yellow", "nosotros:yellow"])
    }

    func test_aSmallWordMarkedInTheColourBesideIt_isPartOfThatPhrase() {
        // Marked in two goes, and in two Bibles, «la casa» is as much one mark as in one.
        let one = "Entró en casa grande.", other = "Entró en la casa grande.", third = "Entró en la tienda."
        let marked = mark([2], .yellow, other, in: mark([2], .yellow, one))
        XCTAssertEqual(shown(marked, on: other), ["la:yellow", "casa:yellow"])
        XCTAssertEqual(shown(marked, on: one), ["casa:yellow"])
        XCTAssertEqual(shown(marked, on: third), [], "«la» alone is not the phrase")
        XCTAssertEqual(shown(mark([2, 3], .yellow, other), on: third), [])
        // In a colour of its own it is a mark of its own.
        XCTAssertEqual(shown(mark([2], .pink, other, in: mark([2], .yellow, one)), on: third), ["la:pink"])
    }

    // MARK: Changed in another Bible

    func test_recolouredWhereTheWordsStandInAnotherOrder_isRecolouredInBoth() {
        // It was taken from the first Bible, whose page then showed the word without any colour.
        let one = "Y dijo Marta al pueblo.", other = "Y Marta dijo al pueblo."
        var marked = mark([2], .yellow, one)
        marked = mark([1], .blue, other, in: marked)
        XCTAssertEqual(shown(marked, on: other), ["Marta:blue"])
        XCTAssertEqual(shown(marked, on: one), ["Marta:blue"])
        XCTAssertTrue(mark([2], nil, one, in: marked).isEmpty, "and taken away from both")
    }

    func test_aPhraseMadeLongerInAnotherBible_isInBoth() {
        let one = "Porque la casa es la mejor.", other = "Porque la casa nueva es la mejor."
        var marked = mark([1, 2], .yellow, one)
        marked = mark([1, 2, 3], .blue, other, in: marked)
        XCTAssertEqual(shown(marked, on: one), ["la:blue", "casa:blue"])
        XCTAssertEqual(shown(marked, on: other), ["la:blue", "casa:blue", "nueva:blue"])
        XCTAssertEqual(shown(marked, on: "Porque la mesa nueva es la mejor."), ["nueva:blue"])
        XCTAssertEqual(shown(marked, on: "Porque la mesa es la mejor."), [])
    }

    func test_oneWordChangedInAnotherBible_leavesTheRestOfItsPhraseAsItWas() {
        // «a su», left alone of «a su amigo», was no longer looked for and went with it.
        let one = "Llevó a su buen amigo al monte.", other = "Llevó a su amigo al monte."
        let marked = mark([1, 2, 3, 4], .yellow, one)
        XCTAssertEqual(shown(marked, on: other), ["a:yellow", "su:yellow", "amigo:yellow"])
        let without = mark([3], nil, other, in: marked)
        XCTAssertEqual(shown(without, on: other), ["a:yellow", "su:yellow"])
        XCTAssertEqual(shown(without, on: one), ["a:yellow", "su:yellow", "buen:yellow"])
        let blue = mark([3], .blue, other, in: marked)
        XCTAssertEqual(shown(blue, on: other), ["a:yellow", "su:yellow", "amigo:blue"])
        XCTAssertEqual(shown(blue, on: one), ["a:yellow", "su:yellow", "buen:yellow", "amigo:blue"])
    }

    func test_oneWordOfAPhrase_changedInAnotherBible_isTheSameOneWhereItWasMarked() {
        // Looked for by itself it was the first «la», which nobody had marked.
        let one = "Vio la luz y la casa.", other = "Vio la casa."
        let marked = mark([4, 5], .yellow, one)
        XCTAssertEqual(shown(marked, on: other), ["la:yellow", "casa:yellow"])
        let blue = mark([1], .blue, other, in: marked)
        XCTAssertEqual(WordHighlights.colors(of: blue, on: words(one)), [4: .blue, 5: .yellow])
        XCTAssertEqual(WordHighlights.colors(of: mark([1], nil, other, in: marked), on: words(one)), [5: .yellow])
    }

    func test_smallWordsTakenAwayInAnotherBible_areTakenFromWhereTheyWereMarked() {
        let one = "Llevó a su amigo al monte.", other = "Llevó a su querido amigo al monte."
        let marked = mark([1, 2, 3], .yellow, one)
        XCTAssertEqual(shown(marked, on: other), ["a:yellow", "su:yellow", "amigo:yellow"])
        let without = mark([1, 2, 3], nil, other, in: marked)
        XCTAssertEqual(shown(without, on: other), ["amigo:yellow"])
        XCTAssertEqual(shown(without, on: one), ["amigo:yellow"])
    }

    func test_aMarkIsKeptOnce_soAThirdBibleShowsItOnce() {
        // Each Bible it was changed in kept its own, and in a third one the two fell on two words.
        var marked = mark([2], .yellow, "Llevó la luz al monte.")
        marked = mark([1], .pink, "Entonces la luz llegó al monte.", in: marked)
        marked = mark([2], .blue, "Entonces la luz llegó al monte.", in: marked)
        XCTAssertEqual(marked.count, 2, "«la» was marked in one, «luz» in the other")
        XCTAssertEqual(marked.flatMap(\.colors.values).filter { $0 == "blue" }.count, 1)
        XCTAssertEqual(shown(marked, on: "La luz, la luz del monte."), ["La:pink", "luz:blue"])
    }

    /// Sentences of a few words that come up again and again, as «la» and «de» do in a verse.
    private struct Sentences {
        private var seed: UInt64 = 20_261_223
        mutating func number(_ count: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(seed >> 33) % count
        }
        mutating func next() -> [String] {
            let words = ["la", "la", "de", "y", "su", "luz", "monte", "Marta", "abrió", "casa", "para", "camino"]
            return (0..<(3 + number(12))).map { _ in words[number(words.count)] }
        }
    }

    func test_whateverIsChosen_isWhatThatPageShows_andTheRestOfItStays() {
        var sentences = Sentences()
        for round in 0..<600 {
            let pages = [sentences.next(), sentences.next(), sentences.next()]
            var marked: [Wording] = []
            for step in 0..<6 {
                let page = pages[sentences.number(3)]
                let picked = Set((0...sentences.number(3)).map { _ in sentences.number(page.count) })
                let color = [HighlightColor.yellow, .blue, nil][sentences.number(3)]
                var wanted = WordHighlights.colors(of: marked, on: page)
                for word in picked { wanted[word] = color }
                marked = WordHighlights.marking(picked, color, on: page, in: marked)
                XCTAssertEqual(WordHighlights.colors(of: marked, on: page), wanted, "round \(round), step \(step): \(page), \(picked)")
            }
        }
    }

    func test_aStep_changesNoWordOfAnyBible_butTheOnesChosen() {
        // Marks beside marks, on small words above all, in one Bible and another.
        var sentences = Sentences(), changes = 0
        for round in 0..<1500 {
            let pages = [sentences.next(), sentences.next(), sentences.next()]
            /// Which word of each page is which of each other.
            let across = pages.map { one in
                pages.map { other in
                    one.indices.map { WordHighlights.colors(of: WordHighlights.marking([$0], .yellow, on: one, in: []), on: other).keys.first }
                }
            }
            var marked: [Wording] = []
            for step in 0..<6 {
                let here = sentences.number(3), from = sentences.number(pages[here].count)
                let picked = Set(from..<min(pages[here].count, from + 1 + sentences.number(3)))
                let color = [HighlightColor.yellow, .blue, .pink, nil][sentences.number(4)]
                let before = pages.map { WordHighlights.colors(of: marked, on: $0) }
                marked = WordHighlights.marking(picked, color, on: pages[here], in: marked)
                for (there, page) in pages.enumerated() {
                    let after = WordHighlights.colors(of: marked, on: page)
                    let changed = Set(before[there].keys).union(after.keys).filter { before[there][$0] != after[$0] }
                    // Those of the words chosen, by way of any Bible the mark may have been made in.
                    let chosen = Set(picked.flatMap { word in
                        pages.indices.compactMap { by in across[here][by][word].flatMap { across[by][there][$0] } }
                    })
                    XCTAssertTrue(changed.isSubset(of: chosen), "round \(round), step \(step): \(picked) of \(pages[here]) changed \(changed) of \(page)")
                    changes += there == here ? 0 : changed.count
                }
            }
        }
        XCTAssertGreaterThan(changes, 5000)
    }

    func test_oneBiblesWord_isTheOthers_andTheOthersIsThatOne() {
        // Lined up from the other side, a verse with two of a word could give the other one.
        var sentences = Sentences(), seen = 0
        for round in 0..<400 {
            let one = sentences.next(), other = sentences.next()
            func across(_ from: [String], _ to: [String]) -> [[Int]] {
                from.indices.flatMap { word in
                    WordHighlights.colors(of: WordHighlights.marking([word], .yellow, on: from, in: []), on: to).keys.map { [word, $0] }
                }.sorted { $0.lexicographicallyPrecedes($1) }
            }
            let there = across(one, other), back = across(other, one).map { [$0[1], $0[0]] }.sorted { $0.lexicographicallyPrecedes($1) }
            XCTAssertEqual(there, back, "round \(round): \(one) \(other)")
            seen += there.count
        }
        XCTAssertGreaterThan(seen, 1000)
    }

    func test_changedInAnotherBible_changesWhereItWasMarked_andNothingElseAnywhere() {
        var sentences = Sentences(), seen = 0
        for round in 0..<5000 {
            let one = sentences.next(), other = sentences.next(), third = sentences.next()
            let from = sentences.number(one.count), phrase = Set(from..<min(one.count, from + 1 + sentences.number(4)))
            let marked = WordHighlights.marking(phrase, .yellow, on: one, in: [])
            let there = WordHighlights.colors(of: marked, on: other)
            let picked = Set(there.keys.filter { _ in sentences.number(2) == 0 })
            guard !picked.isEmpty else { continue }
            seen += 1
            let what = "round \(round): \(phrase) of \(one), \(picked) of \(other), \(third)"
            for color in [HighlightColor.blue, nil] {
                let changed = WordHighlights.marking(picked, color, on: other, in: marked)
                XCTAssertLessThanOrEqual(changed.count, 1, "\(what): it is kept where it was made, and only there")
                for page in [one, other, third] {
                    let before = WordHighlights.colors(of: marked, on: page), after = WordHighlights.colors(of: changed, on: page)
                    let places = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
                    XCTAssertTrue(places.allSatisfy { before[$0] == .yellow && after[$0] == color }, what)
                    if page == third {
                        XCTAssertLessThanOrEqual(places.count, picked.count, what)
                    } else {
                        XCTAssertEqual(places.count, picked.count, what)
                    }
                }
            }
            // One after another or all at once.
            let rest = Set(there.keys).subtracting(picked)
            let first = WordHighlights.marking(picked, nil, on: other, in: marked)
            XCTAssertEqual(
                WordHighlights.marking(rest, nil, on: other, in: first), WordHighlights.marking(Set(there.keys), nil, on: other, in: marked), what
            )
        }
        XCTAssertGreaterThan(seen, 1000)
    }

    func test_colourChangedInAnotherBible_changesInBoth_andIsTakenAwayFromBoth() {
        let one = "Porque dio a su siervo escogido.", other = "Él dio a su siervo elegido."
        var marked = mark([4, 5], .yellow, one)
        XCTAssertEqual(shown(marked, on: other), ["siervo:yellow"])
        marked = mark([4], .pink, other, in: marked)
        XCTAssertEqual(shown(marked, on: other), ["siervo:pink"])
        XCTAssertEqual(shown(marked, on: one), ["siervo:pink", "escogido:yellow"], "the word it does not have keeps its own")
        marked = mark([4], nil, other, in: marked)
        XCTAssertEqual(shown(marked, on: other), [])
        XCTAssertEqual(shown(marked, on: one), ["escogido:yellow"])
    }

    // MARK: What is a word

    func test_figures_quotesAndPointedHebrew() {
        XCTAssertEqual(words("Eran 144.000, de 12 tribus: 7,5 no; ‘paz.’"), ["Eran", "144.000", "de", "12", "tribus", "7,5", "no", "paz"])
        let hebrew = "\u{5D1}\u{5BC}\u{5B0}\u{5E8}\u{5B5}\u{5D0}\u{5E9}\u{5B4}\u{5C1}\u{5D9}\u{5EA} \u{5D1}\u{5BC}\u{5B8}\u{5E8}\u{5B8}\u{5D0}"
        XCTAssertEqual(words(hebrew).count, 2)
        let bare = "\u{5D1}\u{5E8}\u{5D0}\u{5E9}\u{5D9}\u{5EA} \u{5D1}\u{5E8}\u{5D0}"
        XCTAssertEqual(WordHighlights.colors(of: mark([1], .purple, hebrew), on: words(bare)), [1: .purple], "pointed or not")
    }

    func test_studying_countsTheSameWordsAsReading() {
        let raw = "Palabra <num>G3568</num>, pues<sup>a</sup> <num>G686</num> la luz <num>G5457</num>."
        let reading = VerseWords(ESwordText.readingRuns(from: raw)), studying = self.studying(raw)
        XCTAssertEqual(reading.list, ["Palabra", "pues", "la", "luz"])
        XCTAssertEqual(studying.list, reading.list, "neither the numbers nor the footnote's letter are words of the verse")
        XCTAssertEqual(studying.codes.count, 3)
        XCTAssertTrue(reading.codes.isEmpty)
        let units = Array(ESwordText.readingRuns(from: raw, codes: true).map(\.text).joined().utf16)
        for word in studying.words { XCTAssertEqual(word.pieces.map { String(decoding: units[$0], as: UTF16.self) }, [word.text]) }
    }

    func test_aFootnoteMarkWithASpaceInIt_movesNoWordAfterIt() {
        let raw = "Palabra<sup>a, b</sup> <num>G3568</num>, pues la luz <num>G5457</num> del monte."
        let units = Array(ESwordText.readingRuns(from: raw, codes: true).map(\.text).joined().utf16)
        XCTAssertEqual(studying(raw).words.map { $0.pieces.map { String(decoding: units[$0], as: UTF16.self) } },
                       [["Palabra"], ["pues"], ["la"], ["luz"], ["del"], ["monte"]])
        XCTAssertEqual(held(raw), ["Palabra 0", "G3568 0", "pues 1", "la 2", "luz 3", "G5457 3", "del 4", "monte 5"])
    }

    func test_heldWord_isCountedAsTheMarksAre_andANumberIsItsWords() throws {
        let raw = "La <num>G3588</num> luz <num>G5457</num> y la <num>G3588</num> paz<sup>a</sup> <num>G1515</num>."
        XCTAssertEqual(held(raw), ["La 0", "G3588 0", "luz 1", "G5457 1", "y 2", "la 3", "G3588 3", "paz 4", "G1515 4"])
    }

    func test_aWordThatANumberCutsInTwo_isStillOneWord() throws {
        // It was two in study and one in the panel: a mark on it was not drawn, and a hold took
        // neither half of it, and the word after it for another.
        let words = ["Llegó", "a", "Monte-claro", "la", "luz"]
        for (raw, halves) in [
            ("Llegó a Monte <num>H1008</num>-claro, la <num>H853</num> luz <num>H216</num>.", ["Monte", "-claro"]),
            ("Llegó a Monte-<num>H1008</num>claro <num>H1009</num>, la <num>H853</num> luz <num>H216</num>.", ["Monte-", "claro"]),
        ] {
            XCTAssertEqual(VerseWords(ESwordText.readingRuns(from: raw)).list, words)
            XCTAssertEqual(studying(raw).list, words)
            let units = Array(ESwordText.readingRuns(from: raw, codes: true).map(\.text).joined().utf16)
            XCTAssertEqual(studying(raw).words[2].pieces.map { String(decoding: units[$0], as: UTF16.self) }, halves)
            let held = held(raw)
            XCTAssertTrue(held.contains { $0 == "Monte 2" || $0 == "claro 2" }, "\(held)")
            XCTAssertEqual(held.suffix(4), ["la 3", "H853 3", "luz 4", "H216 4"])
        }
    }

    /// The words of a verse drawn with its Strong numbers.
    private func studying(_ raw: String) -> VerseWords {
        VerseWords(ESwordText.readingRuns(from: raw, codes: true), reading: ESwordText.readingRuns(from: raw))
    }

    /// Every word and number of a verse open for study, with the word the panel takes for it.
    private func held(_ raw: String) -> [String] {
        let tokens = VerseTokenizer.tokenize(rawScripture: raw, verse: 1).verseBody
        let drawn = studying(raw)
        return VerseWordMap.places(of: tokens, in: VerseWordMap.text(of: ESwordText.readingRuns(from: raw, codes: true)))
            .filter { tokens[$0.token].isTappableWord || tokens[$0.token].kind == .strong }
            .map { "\(tokens[$0.token].text) \(drawn.index(at: $0.range).map(String.init) ?? "-")" }
    }

    // MARK: Kept

    @MainActor
    func test_session_keepsThem_besideTheWholeVersesColour() {
        keepingSettings {
            let page = words("La luz del monte brilla.")
            let session = StudySession()
            session.book = 43
            session.chapter = 3
            session.setHighlight(.yellow, verse: 16)
            session.setWordHighlight(.pink, words: [1], of: page, verse: 16)
            session.setWordHighlight(.pink, words: [], of: page, verse: 17)
            XCTAssertEqual(session.highlightColor(for: 16), .yellow)

            let again = StudySession()
            again.book = 43
            again.chapter = 3
            XCTAssertEqual(again.highlightColor(for: 16), .yellow, "both are there when the app opens again")
            XCTAssertEqual(WordHighlights.colors(of: again.wordHighlights(for: 16), on: page), [1: .pink])
            XCTAssertTrue(again.wordHighlights(for: 17).isEmpty)
            again.setHighlight(nil, verse: 16)
            XCTAssertEqual(WordHighlights.colors(of: again.wordHighlights(for: 16), on: page), [1: .pink], "the verse's colour goes alone")
            again.setWordHighlight(nil, words: [1], of: page, verse: 16)
            let last = StudySession()
            last.book = 43
            last.chapter = 3
            XCTAssertTrue(last.wordHighlights(for: 16).isEmpty, "and the words' own, when it is taken away")
            XCTAssertNil(session.wordHighlights(for: 15).first)
        }
    }

    func test_whatAnotherVersionOfTheAppSaved_isReadAsFarAsItGoes() throws {
        // The shape on disk, and a colour this version does not know.
        let saved = #"{"43:3:16":[{"text":"La luz del monte","colors":{"1":"pink","3":"turquoise"}}]}"#
        let read = try JSONDecoder().decode([String: [Wording]].self, from: Data(saved.utf8))
        let page = words("La luz del monte.")
        XCTAssertEqual(WordHighlights.colors(of: try XCTUnwrap(read["43:3:16"]), on: page), [1: .pink])
        XCTAssertEqual(try JSONDecoder().decode([String: [Wording]].self, from: JSONEncoder().encode(read)), read)
        let marked = WordHighlights.marking([0], .blue, on: page, in: try XCTUnwrap(read["43:3:16"]))
        XCTAssertEqual(marked.first?.colors[3], "turquoise", "it is not lost")
    }
}
