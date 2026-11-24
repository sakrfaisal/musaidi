import Foundation
import Testing
@testable import MusaidiCore

@Suite struct ArabicSearchMatcherTests {
    // MARK: - 14 Normalization Cases

    @Test func case01_alefHamzaAboveNormalizesToBareAlef() {
        #expect("أحمد".normalizedArabicForSearch() == "احمد")
        #expect(matchesArabicQuery(title: "أحمد", query: "احمد"))
        #expect(matchesArabicQuery(title: "احمد", query: "أحمد"))
    }

    @Test func case02_alefHamzaBelowNormalizesToBareAlef() {
        #expect("إبراهيم".normalizedArabicForSearch() == "ابراهيم")
        #expect(matchesArabicQuery(title: "إبراهيم", query: "ابراهيم"))
        #expect(matchesArabicQuery(title: "ابراهيم", query: "إبراهيم"))
    }

    @Test func case03_alefMaddaNormalizesToBareAlef() {
        #expect("آمال".normalizedArabicForSearch() == "امال")
        #expect(matchesArabicQuery(title: "آمال", query: "امال"))
        #expect(matchesArabicQuery(title: "امال", query: "آمال"))
    }

    @Test func case04_alefWaslaNormalizesToBareAlef() {
        #expect("ٱمرؤ".normalizedArabicForSearch() == "امرؤ")
        #expect(matchesArabicQuery(title: "ٱمرؤ القيس", query: "امرؤ"))
    }

    @Test func case05_tehMarbutaNormalizesToHeh() {
        #expect("مدرسة".normalizedArabicForSearch() == "مدرسه")
        #expect(matchesArabicQuery(title: "مدرسة", query: "مدرسه"))
        #expect(matchesArabicQuery(title: "مدرسه", query: "مدرسة"))
    }

    @Test func case06_alefMaksuraNormalizesToYeh() {
        #expect("مستشفى".normalizedArabicForSearch() == "مستشفي")
        #expect(matchesArabicQuery(title: "مستشفى", query: "مستشفي"))
        #expect(matchesArabicQuery(title: "مستشفي", query: "مستشفى"))
    }

    @Test func case07_shortVowelsHarakatAreStripped() {
        #expect("تَذْكِيرٌ".normalizedArabicForSearch() == "تذكير")
        #expect(matchesArabicQuery(title: "تَذْكِيرٌ", query: "تذكير"))
        #expect(matchesArabicQuery(title: "تذكير", query: "تَذْكِيرٌ"))
    }

    @Test func case08_tanwinVariantsAreStripped() {
        #expect("غداً".normalizedArabicForSearch() == "غدا")
        #expect("كتبٌ".normalizedArabicForSearch() == "كتب")
        #expect("يومٍ".normalizedArabicForSearch() == "يوم")
        #expect(matchesArabicQuery(title: "موعد غداً", query: "غدا"))
    }

    @Test func case09_sukunAndShaddaAreStripped() {
        #expect("مُعَلِّمْ".normalizedArabicForSearch() == "معلم")
        #expect(matchesArabicQuery(title: "مُعَلِّمْ", query: "معلم"))
    }

    @Test func case10_daggerAlefIsStripped() {
        #expect("هٰكذا".normalizedArabicForSearch() == "هكذا")
        #expect(matchesArabicQuery(title: "هٰكذا", query: "هكذا"))
    }

    @Test func case11_tatweelKashidaIsRemoved() {
        #expect("مـــــساعدي".normalizedArabicForSearch() == "مساعدي")
        #expect(matchesArabicQuery(title: "مـــــساعدي", query: "مساعدي"))
        #expect(matchesArabicQuery(title: "مساعدي", query: "مـــــساعدي"))
    }

    @Test func case12_easternArabicDigitsMapToAsciiDigits() {
        #expect("١٢٣٤٥٦٧٨٩٠".normalizedArabicForSearch() == "1234567890")
        #expect(matchesArabicQuery(title: "تذكير ٥ م", query: "5"))
        #expect(matchesArabicQuery(title: "اجتماع 5", query: "٥"))
    }

    @Test func case13_persianUrduDigitsMapToAsciiDigits() {
        #expect("۱۲۳۴۵۶۷۸۹۰".normalizedArabicForSearch() == "1234567890")
        #expect(matchesArabicQuery(title: "صفحة ۵", query: "5"))
        #expect(matchesArabicQuery(title: "ملاحظة 5", query: "۵"))
    }

    @Test func case14_latinCaseAndDiacriticsFolding() {
        #expect("Café Résumé".normalizedArabicForSearch() == "cafe resume")
        #expect(matchesArabicQuery(title: "Café Résumé", query: "cafe"))
        #expect(matchesArabicQuery(title: "Gemini Pro", query: "gemini"))
    }

    // MARK: - Multi-Field and Multi-Token Matching

    @Test func multiTokenMatchesAcrossTitleAndProject() {
        let matched = matchesArabicQuery(
            title: "مراجعة العقد مع أحمد",
            transcript: "تفاصيل التسجيل الصوتي",
            project: "مشروع لمسة",
            kindLabel: "تذكير",
            query: "احمد لمسه"
        )
        #expect(matched == true)
    }

    @Test func multiTokenMatchesAcrossTitleAndTranscript() {
        let matched = matchesArabicQuery(
            title: "شراء أغراض",
            transcript: "حليب وخبز وجبن",
            project: nil,
            kindLabel: "ملاحظة",
            query: "اغراض حليب"
        )
        #expect(matched == true)
    }

    @Test func multiTokenFailsIfAnyTokenIsMissing() {
        let matched = matchesArabicQuery(
            title: "مراجعة العقد مع أحمد",
            transcript: "تذكير غداً",
            project: "لمسة",
            kindLabel: "تذكير",
            query: "احمد سيارة"
        )
        #expect(matched == false)
    }

    @Test func emptyAndWhitespaceQueryAlwaysMatches() {
        #expect(matchesArabicQuery(title: "تذكير", query: "") == true)
        #expect(matchesArabicQuery(title: "تذكير", query: "   \n\t  ") == true)
    }

    @Test func nilFieldsDoNotCrashOrFailMatching() {
        let matched = matchesArabicQuery(
            title: "فكرة سريعة",
            transcript: nil,
            project: nil,
            kindLabel: nil,
            query: "فكره"
        )
        #expect(matched == true)
    }
}
