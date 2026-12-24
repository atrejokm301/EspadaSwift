import Foundation

/// Strong's numbers that the tagged Reina-Valera and the interlinear print in place of another one,
/// which Hebrew writes the same or which stands beside it in Strong's list: «padre» has the number of
/// a man called Abí (H21), «ejército» that of «deseo», «trono» that of «jurado», «siete» that of
/// «siete veces». A tap opened those, and the list of verses with a word went without them.
///
/// `list`, found on 2026-12-23 by comparing the two, verse by verse, with each other and with Webster's
/// English Bible of 1833. A number is there if three verses or more have it where both others have
/// none of it, and at least four in five of those have the same other number in both. It is put
/// right in some 3,600 verses; in every one of them at least one of the others has that other number.
/// Left out though the counts say otherwise: H7928, the son of Hamor in Génesis 34 and not the
/// town, and H2334, «ciudades de Jair», of which the others number each word. Put in later: H5204,
/// «lamentación», which the interlinear prints for «me» and «mí» in 378 verses. The Reina-Valera has
/// H589, «yo», for those.
///
/// `verseList`, found on 2026-12-24, has 2,489 that are wrong in some verses only: «pan» with the number of
/// «batalla» (H3901), «lámpara» with that of Ner, «si» with that of «con», «Belén» with that of «pan». The
/// witness is the Hebrew text tagged by STEP Bible (Tyndale House, Cambridge; CC BY 4.0), in the module
/// TOTHTim+: in that verse it has none of the printed number, and the word with those letters has the other
/// one. Webster's does not have the printed one there either; where it does, the two only count differently
/// (H3212 and H1980, «andar»), and it stays, unless the Spanish word is in the entry of the other alone.
/// Some forty are by hand, among them two numbers printed as one («H52541992» in Éxodo 17:7).
///
/// `wordList`, of the same day, is of the interlinear only, where a word tells what a verse cannot: in «su madre
/// dijo» it prints the number of «decir» twice, and one of the two is right. It has 773 words with a number that
/// they never have in the tagged text (אִמּ with that of «decir», עָם, «pueblo», with that of «con», כָּל, «todo»,
/// with that of «comer»), and 114 places of others, that are wrong in some verses only: 1,515 of its words in
/// all. Either the English Bible has the other number there too, or the interlinear itself for that word
/// everywhere else. Where the Spanish word is in the entry of the printed one («reyes», 2 Samuel 11:1), it stays.
///
/// And twelve Aramaic words that the tagged Reina-Valera prints for the Hebrew one like it, in 4,900
/// places: «de» and «desde», H4481, opened «(caldeo); correspondiente a H4480». Those are told by the
/// passage, since the Bible is in Aramaic in five places only. And there the other way about: 43 numbers that
/// the interlinear and other tagged Reina-Valeras print for the Hebrew word («reino» in Daniel, H4438), in
/// some 500 places. In each of those RVR1960+ or the Hebrew Bible with numbers has the Aramaic one.
enum StrongSlips {
    /// The number that is meant where a Bible prints `code` («H21») in that verse.
    static func corrected(_ code: String, book: Int, chapter: Int, verse: Int) -> String {
        let place = key(book, chapter, verse)
        if let meant = inVerse[place]?[code] { return meant }
        if let hebrew = aramaic[code] { return isInAramaic(book: book, chapter: chapter, verse: verse) ? code : hebrew }
        if let aramaic = hebrew[code], book != 1, isInAramaic(book: book, chapter: chapter, verse: verse) { return aramaic }
        guard let slip = table[code], !slip.stays.contains(place) else { return code }
        return slip.meant
    }

    /// The same for all the numbers of a raw verse: «padre <num>H21</num>» → «padre <num>H1</num>». (And of the
    /// words of the interlinear, each with its number behind it.)
    static func corrected(raw: String, book: Int, chapter: Int, verse: Int) -> String {
        var pieces = raw.components(separatedBy: "<num>")
        for i in pieces.indices.dropFirst() {
            guard let end = pieces[i].range(of: "</num>", options: .literal)?.lowerBound,
                  let code = StrongResolve.normalizeStrong(String(pieces[i][..<end])) else { continue }
            let meant = corrected(code, of: hebrew(endOf: pieces[i - 1]), book: book, chapter: chapter, verse: verse)
            if meant != code { pieces[i].replaceSubrange(..<end, with: meant) }
        }
        return pieces.joined(separator: "<num>")
    }

    /// The same for a word of the interlinear: the number printed for it, and the Hebrew words of its cell.
    static func corrected(_ code: String, of words: @autoclosure () -> [String], book: Int, chapter: Int, verse: Int) -> String {
        let meant = corrected(code, book: book, chapter: chapter, verse: verse)
        guard let known = inWord[meant] else { return meant }
        let place = key(book, chapter, verse)
        return words().lazy.compactMap { known["\($0) \(place)"] ?? known[$0] }.first ?? meant
    }

    /// The Hebrew words of the interlinear's last cell in that text, the ones that the next number is for.
    private static func hebrew(endOf text: String) -> [String] {
        let start = text.range(of: "</blu>", options: [.literal, .backwards])?.upperBound ?? text.startIndex
        return text[start...].components(separatedBy: "<heb>").dropFirst().map {
            ($0.components(separatedBy: "</heb>").first ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " \u{05BE}"))
        }
    }

    /// The Aramaic word and the Hebrew one, each «correspondiente a» the other but for three of them:
    /// H6739, «orar», for «asar»; H563, «cordero», for «dicho»; H4479, «quién», for the «¿Qué es esto?» of the manna.
    static let aramaic = [
        "H563": "H561", "H586": "H587", "H1169": "H1167", "H2370": "H2372", "H3652": "H3651", "H4479": "H4478",
        "H4481": "H4480", "H5049": "H5048", "H6739": "H6740", "H6841": "H6842", "H7265": "H7264", "H8479": "H8478",
    ]

    /// Those of Hebrew words, or beside them in Strong's list, and the Aramaic one that is meant in the Aramaic
    /// passages. (H4994, H589 and H1958, «nos», «me» and «su», are endings there.)
    static let hebrew = [
        "H402": "H399", "H428": "H429", "H433": "H426", "H504": "H506", "H559": "H560", "H587": "H586", "H589": "H576", "H1112": "H1113",
        "H1518": "H1519", "H1837": "H1836", "H1931": "H1932", "H1958": "H1932", "H2127": "H2112", "H2402": "H2409", "H2598": "H2597",
        "H2901": "H2908", "H3034": "H3029", "H3063": "H3061", "H3116": "H3202", "H3442": "H3443", "H3605": "H3606",
        "H3860": "H3861", "H3915": "H3916", "H3956": "H3961", "H4256": "H4255", "H4438": "H4437", "H4480": "H4481",
        "H4962": "H4193", "H4994": "H586", "H5019": "H5020", "H5105": "H5094", "H5664": "H5665", "H5704": "H5705", "H5825": "H5824",
        "H5920": "H5954", "H5921": "H5922", "H6240": "H6236", "H7623": "H7624", "H8064": "H8065", "H8150": "H8133", "H8208": "H8209",
        "H8346": "H8361", "H8646": "H8648",
    ]

    static func isInAramaic(book: Int, chapter: Int, verse: Int) -> Bool {
        switch (book, chapter, verse) {
        case (1, 31, 47), (24, 10, 11): true // two words of Labán, and a verse of Jeremías
        case (15, 4, 8...), (15, 5, _), (15, 6, ...18), (15, 7, 12...26): true // Esdras: the letters of the kings
        case (27, 2, 4...), (27, 3...7, _): true // Daniel
        default: false
        }
    }

    /// `stays`: the verses in which the printed number is the right one, or nothing confirms the other.
    static let table: [String: (meant: String, stays: Set<Int>)] = Dictionary(uniqueKeysWithValues: list.split(separator: "\n").map { line in
        let parts = line.split(separator: " ")
        return ("H\(parts[0])", ("H\(parts[1])", Set(parts.dropFirst(2).compactMap(place))))
    })

    /// By verse: the numbers printed for another one in that verse, and the one meant.
    static let inVerse: [Int: [String: String]] = {
        var all: [Int: [String: String]] = [:]
        for line in verseList.split(separator: "\n") {
            let parts = line.split(separator: " ")
            let printed = "H\(parts[0])"
            var meant = ""
            for part in parts.dropFirst() {
                if let verse = place(part) { all[verse, default: [:]][printed] = meant } else { meant = "H\(part)" }
            }
        }
        return all
    }()

    /// By the number printed: the words of the interlinear that have another one, and that. (With its verse
    /// behind it, «אֵל 1019008», where the word has it there only.)
    static let inWord: [String: [String: String]] = wordList.split(separator: "\n").reduce(into: [:]) { all, line in
        let parts = line.split(separator: " "), words = parts.dropFirst(2).filter { place($0) == nil }, places = parts.compactMap(place)
        for word in words.map({ $0.replacingOccurrences(of: "_", with: " ") }) {
            for key in places.isEmpty ? [word] : places.map({ "\(word) \($0)" }) { all["H\(parts[0])", default: [:]][key] = "H\(parts[1])" }
        }
    }

    /// «1.31.54» as a key, and nothing for a number.
    private static func place(_ text: Substring) -> Int? {
        let parts = text.split(separator: ".").compactMap { Int($0) }
        return parts.count == 3 ? key(parts[0], parts[1], parts[2]) : nil
    }

    private static func key(_ book: Int, _ chapter: Int, _ verse: Int) -> Int { (book * 1000 + chapter) * 1000 + verse }

    /// All of them Hebrew: the number printed, the one meant, and the verses where it stays.
    private static let list = """
        8 6 4.24.20 4.24.24
        21 1 7.6.11 7.6.24 12.18.2
        276 272 1.26.26
        277 251 13.5.15 13.7.34
        362 352 2.15.27 2.16.1 4.33.9 4.33.10
        402 398 1.1.29 1.1.30 1.6.21 1.9.3 2.16.15 3.11.39 3.25.6 24.12.9 26.15.4 26.15.6 26.21.32 26.23.37 26.29.5 26.34.5 \
        26.34.8 26.34.10 26.35.12 26.39.4 27.7.7 27.7.19
        425 424 1.36.41 9.17.2 9.17.19 9.21.9 11.16.6 11.16.8 11.16.13 11.16.14 12.15.30 12.17.1 12.18.1 12.18.9 13.1.52 13.4.15 \
        13.9.8
        523 3816 1.25.16 4.25.15 19.117.1
        536 535 19.6.2
        641 646 4.34.23
        649 639 13.2.30 13.2.31
        664 663 6.15.53
        679 5337 24.38.12 26.13.18 26.41.8
        729 730 26.27.24
        744 738 27.6.7 27.6.12 27.6.16 27.6.19 27.6.20 27.6.22 27.6.24 27.6.27 27.7.4
        751 750 1.10.10
        818 816 1.42.21 10.14.13 15.10.19
        930 929 18.40.15
        1120 1116 4.21.19 4.21.20 4.22.41 6.13.17
        1236 1237 27.3.1
        1321 1320 27.2.11 27.4.12 27.7.5
        1531 1530 19.22.8 20.16.3 38.4.2
        1554 1530 9.25.44 23.10.30
        1738 1739 3.12.2
        1923 1926 27.4.30 27.4.36 27.5.18
        1940 1941 13.4.19
        1965 1964 15.4.14 15.5.14 15.5.15 15.6.5 27.4.4 27.4.29 27.5.2 27.5.3 27.5.5 27.6.18
        2070 1176 21.10.1 23.7.18
        2185 2181 11.3.16 11.22.38
        2316 2315 1.25.15
        2364 2363 13.4.4
        2426 2428 10.20.15 11.21.23 12.18.17 19.122.7 23.26.1 23.36.2 25.2.8 27.4.35 31.1.20 34.3.8
        2460 2459 10.23.29
        2507 2506 4.26.30 6.17.2
        2509 2513 1.27.11 20.5.3 20.26.28 26.12.24
        2574 2534 4.13.21 4.34.8 6.13.5 7.3.3 10.8.9 11.8.65 12.14.25 12.14.28 12.17.24 12.17.30 12.18.34 12.19.13 12.23.33 \
        12.25.21 13.13.5 13.18.3 13.18.9 14.7.8 14.8.3 14.8.4 23.10.9 23.11.11 23.36.19 23.37.13 24.39.5 24.49.23 24.52.9 \
        24.52.27 26.47.16 26.47.17 26.47.20 26.48.1 30.6.2 30.6.14 38.9.2
        2678 2671 9.20.36 9.20.37 9.20.38 12.9.24
        2699 2691 5.2.23
        2780 2778 13.2.51
        2794 2790 1.4.22 11.7.14
        2895 2896 4.11.18 4.24.1 4.24.5 5.5.33 5.15.16 5.19.13 9.16.16 9.16.23 9.20.12 11.8.18 12.10.30 13.13.2 14.6.8 16.2.5 \
        16.2.7 17.1.19 17.3.9 17.5.4 17.5.8 17.7.3 19.119.68 19.125.4 22.4.10 26.33.32 26.36.11
        2984 977 10.5.15 13.3.6 13.14.5
        2985 995 6.11.1 7.4.2 7.4.7 7.4.17 7.4.23 7.4.24 19.83.9
        3017 1481 6.15.21
        3028 3027 15.5.8 15.5.12 15.6.12 15.7.14 15.7.25 27.2.34 27.2.38 27.2.45 27.3.15 27.3.17 27.4.35 27.5.5 27.5.23 \
        27.5.24 27.6.27 27.7.25
        3047 3045 13.2.28 13.2.32
        3106 2986 1.4.21
        3116 3201 24.38.1 27.2.10
        3138 3384 5.11.14 24.5.24
        3249 5493 24.17.13
        3264 3293
        3297 7157 6.15.10
        3302 3303 19.45.2 22.4.10 22.7.1 22.7.6 24.4.30 24.10.4 26.16.13 26.31.7
        3356 6965 13.8.19 13.24.12
        3437 7725 4.26.24 13.7.1 15.10.29 23.7.3
        3545 3544 34.3.19
        3676 3678 2.17.16
        3817 3816 1.25.3
        3825 3824 27.2.30 27.4.16 27.5.20 27.5.21 27.5.22 27.7.4
        3907 3908 10.12.19 19.41.7 19.58.5
        3942 6440
        3987 3985 24.13.10
        4144 4146 5.32.22 19.82.5 20.8.29
        4193 4194 15.7.26 26.18.13 26.33.8 26.33.14
        4374 3680 3.9.19 23.14.11 23.23.18 26.27.7
        4395 4392 2.22.29 4.18.27 5.22.9
        4398 4397 27.3.28 27.6.22
        4433 4430 27.5.10
        4474 4475 13.26.6 27.11.3 27.11.5
        4537 4539 19.102.9 20.9.2 20.9.5 23.5.22 23.19.14
        4640 4639 13.9.12
        4903 4904 27.2.28 27.2.29 27.4.5 27.4.10 27.4.13 27.7.1
        4907 4908 15.7.15
        5093 1961 33.2.4
        5103 5104 15.4.10 15.4.11 15.4.16 15.4.17 15.4.20 15.5.3 15.5.6 15.6.6 15.6.8 15.6.13 15.7.21 15.7.25 27.7.10
        5204 589 26.27.32
        5225 3559 10.6.6
        5226 5227 2.14.2 26.46.9
        5325 5324 7.3.22
        5376 5375 15.4.19 15.5.15 27.2.35
        5652 5647 21.9.1
        5805 5800 23.6.12
        5961 5959 13.15.20 19.46.1
        6050 6051 27.7.13
        6217 6231 18.35.9 21.4.1 30.3.9
        6253 6252 11.11.5 11.11.33 12.23.13
        6434 6438 20.7.8 38.14.10
        6452 6453 2.12.13 2.12.23 2.12.27 10.4.4 10.5.6 11.18.21 11.18.26 23.31.5
        6500 6509 28.13.15
        6634 6635 27.4.17 27.4.25 27.4.32 27.4.35 27.5.19 27.5.21 27.7.19
        6673 6680 23.28.10 23.28.13 28.5.11
        6676 6677 27.5.7 27.5.16 27.5.29
        6929 6924 1.25.15 13.1.31
        6947 6918 4.32.8 4.34.4 5.1.2 5.1.19 5.2.14 5.9.23 6.10.41 6.14.6 6.14.7 6.15.3
        6981 7121 13.9.19 13.26.1 14.31.14
        6994 6996 1.32.10 10.7.19 13.17.17 30.8.5
        7122 7125 1.42.4 1.42.38 1.49.1 2.1.10 2.5.3 3.10.19 5.22.6 5.31.29 10.1.6 10.18.9 10.20.1 18.4.14 20.27.16 23.41.2 \
        23.51.19 24.13.22 24.32.23 24.44.23
        7209 7200 18.37.18
        7237 7227 5.3.11 6.13.25 6.15.60 10.11.1 10.12.26 10.12.27 10.12.29 10.17.27 13.20.1 24.49.2 24.49.3 26.21.20 26.25.5 \
        30.1.14
        7238 7235 27.4.22 27.4.36 27.5.18 27.5.19 27.7.27
        7269 7264 26.12.18
        7316 7311 6.15.52 12.23.36
        7344 7339 1.10.11 1.26.22 1.36.37 13.1.48
        7410 7311 8.4.19 13.2.9 13.2.10 13.2.25 13.2.27 18.32.2
        7411 7311 1.29.25 2.15.1 2.15.21 6.9.22 7.19.13 9.19.17 9.28.13 10.19.26 13.12.17 19.78.9 20.26.19 24.4.29 25.1.19
        7473 7462 23.38.12 38.11.17
        7595 7596 27.4.17
        7613 5375 1.4.7 1.49.3 3.13.2 3.13.10 3.13.19 3.13.28 3.13.43 3.14.56 18.13.11 18.31.23 18.41.25 19.62.4 35.1.7
        7659 7651 1.4.15 1.4.24 10.21.9 19.12.6 19.79.12 20.6.31 23.30.26
        7674 3427 2.21.19 10.23.7 20.20.3 23.30.7
        7675 3427 10.23.7 11.10.19 14.9.18 25.3.63 30.6.3 31.1.3
        7729 7725 23.30.15
        7763 8104 12.12.21 13.7.32
        7788 7793 9.18.6 18.33.27 22.4.8 23.57.9 26.27.25
        7792 7791 15.4.12 15.4.13 15.4.16
        7851 7848 4.25.1 6.2.1 6.3.1 29.3.18 33.6.5
        8076 8074 10.13.20 24.12.11 25.1.13 25.3.11 26.36.4 27.9.17
        8086 8085 6.15.26 27.3.5 27.3.7 27.3.10 27.3.15 27.5.14 27.5.16 27.5.23 27.6.14 27.7.27
        8090 8085 6.15.26
        8093 8085 10.13.3 10.13.32
        8108 8104 19.141.3
        8177 8181 27.3.27 27.4.33 27.7.9
        8188 8184 13.24.8
        8330 8328 27.4.15 27.4.23 27.4.26
        8335 8334 4.4.12 14.24.14
        8531 8532 27.5.16 27.5.29
        8565 8577
        8629 3363 19.150.3
        """
}
