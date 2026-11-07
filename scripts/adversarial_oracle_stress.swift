import Foundation

// MARK: - Replicate MusaidiCore Normalization & Search logic for standalone execution

public extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    func normalizedArabicForSearch() -> String {
        let base = self.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        var scalars: [UnicodeScalar] = []
        scalars.reserveCapacity(base.unicodeScalars.count)

        for scalar in base.unicodeScalars {
            let val = scalar.value
            switch val {
            case 0x064B...0x065F, 0x0670:
                continue
            case 0x0640:
                continue
            case 0x0622, 0x0623, 0x0625, 0x0671, 0x0672, 0x0673, 0x0675:
                scalars.append(UnicodeScalar(0x0627)!)
            case 0x0629:
                scalars.append(UnicodeScalar(0x0647)!)
            case 0x0649:
                scalars.append(UnicodeScalar(0x064A)!)
            case 0x0660...0x0669:
                scalars.append(UnicodeScalar(0x30 + (val - 0x0660))!)
            case 0x06F0...0x06F9:
                scalars.append(UnicodeScalar(0x30 + (val - 0x06F0))!)
            default:
                scalars.append(scalar)
            }
        }
        return String(String.UnicodeScalarView(scalars))
    }
}

public func matchesArabicQuery(
    title: String,
    transcript: String? = nil,
    project: String? = nil,
    kindLabel: String? = nil,
    query: String
) -> Bool {
    let trimmed = query.trimmed
    guard !trimmed.isEmpty else { return true }

    let queryTokens = trimmed
        .normalizedArabicForSearch()
        .split(whereSeparator: \.isWhitespace)
        .map(String.init)

    guard !queryTokens.isEmpty else { return true }

    var pool: [String] = [title]
    if let transcript, !transcript.isEmpty {
        pool.append(transcript)
    }
    if let project, !project.isEmpty {
        pool.append(project)
    }
    if let kindLabel, !kindLabel.isEmpty {
        pool.append(kindLabel)
    }

    let searchableContent = pool.joined(separator: " ").normalizedArabicForSearch()

    return queryTokens.allSatisfy { token in
        searchableContent.contains(token)
    }
}

// MARK: - Stress Test & Verification Suite

var failures = 0
func assertCondition(_ condition: Bool, _ message: String) {
    if !condition {
        print("❌ FAILURE: \(message)")
        failures += 1
    }
}

print("=== STARTING ADVERSARIAL STRESS HARNESS ===")

// 1. Idempotency Test across 1,000 randomized Arabic strings
print("[1/6] Testing Normalization Idempotency across 1,000 permutations...")
let testVocab = [
    "أحمد", "إبراهيم", "آمال", "ٱمرؤ", "مدرسة", "سيارة", "مستشفى", "على", "فتوى",
    "تَذْكِيرٌ", "مُعَلِّمْ", "غداً", "مــــساعدي", "١٢٣٤٥", "۶۷۸۹۰", "Café", "iPhone",
    "اجتماع: مناقشة 2026!", "🚀 فكرة جديدة #مساعدي"
]

for _ in 0..<1000 {
    let count = Int.random(in: 1...5)
    let combo = (0..<count).map { _ in testVocab.randomElement()! }.joined(separator: " ")
    let norm1 = combo.normalizedArabicForSearch()
    let norm2 = norm1.normalizedArabicForSearch()
    assertCondition(norm1 == norm2, "Idempotency violated: '\(norm1)' != '\(norm2)'")
}

// 2. Alef Variants Exhaustive Combinations
print("[2/6] Testing Exhaustive Alef Cross-Permutations...")
let alefs = ["أ", "إ", "آ", "ٱ", "ا", "ٲ", "ٳ", "ٵ", "\u{0627}\u{0654}", "\u{0627}\u{0655}", "\u{0627}\u{0653}"]
for a1 in alefs {
    for a2 in alefs {
        let t = "\(a1)حمد"
        let q = "\(a2)حمد"
        assertCondition(matchesArabicQuery(title: t, query: q), "Alef mismatch: \(t) vs \(q)")
    }
}

// 3. Teh Marbuta and Alef Maksura
print("[3/6] Testing Teh Marbuta & Alef Maksura permutations...")
assertCondition(matchesArabicQuery(title: "مكتبة", query: "مكتبه"), "Teh Marbuta failed")
assertCondition(matchesArabicQuery(title: "مكتبه", query: "مكتبة"), "Teh Marbuta reverse failed")
assertCondition(matchesArabicQuery(title: "مستشفى", query: "مستشفي"), "Alef Maksura failed")
assertCondition(matchesArabicQuery(title: "مستشفي", query: "مستشفى"), "Alef Maksura reverse failed")

// 4. Numerals Permutations (Eastern vs Persian vs Western)
print("[4/6] Testing Numerals Cross-Matching...")
let eastern = ["٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩"]
let persian = ["۰", "۱", "۲", "۳", "۴", "۵", "۶", "۷", "۸", "۹"]
let western = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]

for i in 0..<10 {
    assertCondition(matchesArabicQuery(title: eastern[i], query: western[i]), "Eastern to Western failed for \(i)")
    assertCondition(matchesArabicQuery(title: western[i], query: eastern[i]), "Western to Eastern failed for \(i)")
    assertCondition(matchesArabicQuery(title: persian[i], query: western[i]), "Persian to Western failed for \(i)")
    assertCondition(matchesArabicQuery(title: western[i], query: persian[i]), "Western to Persian failed for \(i)")
    assertCondition(matchesArabicQuery(title: eastern[i], query: persian[i]), "Eastern to Persian failed for \(i)")
    assertCondition(matchesArabicQuery(title: persian[i], query: eastern[i]), "Persian to Eastern failed for \(i)")
}

// 5. Multi-field Disjoint Tokens
print("[5/6] Testing Multi-Token Disjoint Conjunction...")
let title = "عقد الشراكة"
let transcript = "اجتماع مفصل مع أحمد"
let project = "مشروع لمسة"
let kind = "تذكير"

assertCondition(matchesArabicQuery(title: title, transcript: transcript, project: project, kindLabel: kind, query: "عقد احمد لمسه تذكير"), "Disjoint 4-token failed")
assertCondition(matchesArabicQuery(title: title, transcript: transcript, project: project, kindLabel: kind, query: "تذكير احمد عقد"), "Disjoint 3-token reverse failed")
assertCondition(!matchesArabicQuery(title: title, transcript: transcript, project: project, kindLabel: kind, query: "عقد احمد لمسه مفقود"), "Conjunction missing token should fail")

// 6. High-volume Benchmark (10,000 queries)
print("[6/6] Benchmarking 10,000 iterations for sub-millisecond latency...")
let start = DispatchTime.now()
let iterations = 10_000
for i in 0..<iterations {
    let q = (i % 2 == 0) ? "احمد 2026 لمسه" : "عقد تذكير"
    _ = matchesArabicQuery(title: title, transcript: transcript, project: project, kindLabel: kind, query: q)
}
let end = DispatchTime.now()
let totalNs = Double(end.uptimeNanoseconds - start.uptimeNanoseconds)
let totalMs = totalNs / 1_000_000.0
let avgMs = totalMs / Double(iterations)
let avgUs = avgMs * 1000.0

print(String(format: "Total benchmark time: %.2f ms for %d iterations", totalMs, iterations))
print(String(format: "Average latency per item: %.4f ms (%.2f microseconds)", avgMs, avgUs))
assertCondition(avgMs < 1.0, "Average latency \(avgMs) ms exceeds 1.0 ms requirement")

if failures == 0 {
    print("✅ ALL ADVERSARIAL STRESS TESTS PASSED WITH 0 FAILURES")
    exit(0)
} else {
    print("❌ ADVERSARIAL STRESS TESTS FINISHED WITH \(failures) FAILURES")
    exit(1)
}
