import Foundation

/// The words a sentence is held together with («de», «la», «para»). They stand everywhere and say
/// little by themselves, so one is only looked for as the whole word it is, and in its place.
enum SmallWords {
    /// `word`: in small letters, without accents. How long it is does not tell («fe» is none, and
    /// «para» is), but in Greek and Hebrew, whose small words are not listed. In English, three of the
    /// Spanish ones are none.
    static func contains(_ word: String, isEnglish: Bool = false) -> Bool {
        if isEnglish, ["sea", "sin", "son"].contains(word) { return false }
        return word.allSatisfy(\.isASCII) ? list.contains(word) : word.count <= 3
    }

    /// Of Spanish and of English.
    private static let list = Set("""
        a al ante aquel aquella aquellas aquello aquellos aun como con contra cual cuales cuando cuya cuyas cuyo cuyos
        de del desde donde e el ella ellas ello ellos en entre era eran eres es esa esas ese eso esos esta estaba estan
        estar estas este esto estos fue fueron fuese ha haber habia habian han has hasta hay haya he la las le les lo
        los mas me mi mia mias mio mios mis ni no nos nosotros nuestra nuestras nuestro nuestros o os para pero por
        porque pues que quien quienes se sea sean ser si sin sino sobre sois somos son soy su sus suya suyas suyo
        suyos tal tan te ti tu tus tuya tuyas tuyo tuyos u un una unas uno unos vos vosotros vuestra vuestras vuestro
        vuestros y ya yo
        an and are as at be but by for from had hath have her him his i if in is it its my nor not of on or our shall
        she so that the thee their them they this those thou thy to unto upon us was we were which who whom will with
        ye you your
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}
