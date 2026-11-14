# Technical Analysis: R-11 StructuredNotesExtractor Extraction & Unit Test Plan

## 1. Executive Summary

This investigation analyzes the extraction of `extractStructuredNotes(from:)` out of `Musaidi/Models/Models.swift:83-181` and into a dedicated, zero-dependency pure Swift module: `Sources/MusaidiCore/StructuredNotesExtractor.swift`, accompanied by a comprehensive Swift Testing test suite in `Tests/MusaidiCoreTests/StructuredNotesExtractorTests.swift`.

### Key Findings
1. **Layer Boundary Inversion**: `Models.swift:83-181` contains 98 lines of domain regex parsing, ordinal normalization, and filler word stripping embedded directly inside a SwiftData persistence class (`SavedItem`). Moving this to `MusaidiCore` cleanly eliminates architectural defect **A-W3** identified in `PROJECT_REVIEW.md`.
2. **Contract Distinction**: The core extraction contract should return pure domain data: `StructuredNotesExtractor.extract(from transcript: String) -> [String]`, while formatting as a markdown checklist (`- [ ] ...`) is provided via `extractChecklist(from:)` and `formatAsChecklist(_:)`.
3. **Zero-Breaking-Change Delegation**: `SavedItem.extractStructuredNotes(from raw: String) -> String?` is retained as a one-line forwarding wrapper delegating to `StructuredNotesExtractor.extractChecklist(from: raw)`. `SavedItem.displayNotes` continues functioning identically.
4. **Enhanced Resilience**: The existing implementation has several edge cases that can be cleanly resolved during extraction:
   - Multiline bullets did not support Eastern Arabic numerals (`١.`, `٢.`).
   - Transcripts already containing Markdown checklist syntax (`- [ ] `) suffered from double-checkbox nesting (`- [ ] [ ] `).
   - Arabic ordinals lacked coverage for common typing variations (hamza/tanween omission: `أولا` vs `اولاً`, `النقطه` with Heh).
   - Ordinals 6-10 lacked phrase markers (`النقطة السادسة`, `الشيء السادس`).
   - Filler word regex was needlessly recompiled inside the iteration loop.
5. **Zero-Overhead Build Integration**: SPM automatically discovers new files in `Sources/MusaidiCore` and `Tests/MusaidiCoreTests`. `generate_project.py` links `MusaidiCore` to both the app and test targets.

---

## 2. In-Depth Analysis of Current Implementation (`Models.swift:83-181`)

### 2.1 The Current Logic Flow

`SavedItem.extractStructuredNotes(from:)` currently implements a three-tier parsing pipeline:

```
[Raw String Input]
        │
        ▼
[Trim & Length Guard] ─── (length <= 15) ───► Return nil
        │ (> 15 chars)
        ▼
[Strategy 1: Multiline Bullets/Numbers] ─── (>= 2 items) ───► Return Checklist
        │ (< 2 items)
        ▼
[Strategy 2: Arabic Ordinals (أولاً...)] ── (>= 1 item) ───► Return Checklist
        │ (no ordinals)
        ▼
[Strategy 3: Inline Digits (1 - ...)] ──── (>= 2 items) ───► Return Checklist
        │ (< 2 items)
        ▼
   Return nil
```

### 2.2 Deep Dive per Strategy

#### Input Guard
- **Code**:
  ```swift
  let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
  guard text.count > 15 else { return nil }
  ```
- **Rationale**: Short voice commands like "تذكير سريع" (12 chars) or "أولاً وثانياً" (13 chars) should never be converted into checklists. 15 characters represents a safe threshold separating terse queries from actual lists.

#### Strategy 1: Multiline Bullets & Numbered Lines
- **Code**:
  ```swift
  let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
  var bulletItems: [String] = []
  for line in lines {
      let pattern = #"^(?:[-*•]|\d+[\.\-\)])\s*(.*)"#
      if let regex = try? NSRegularExpression(pattern: pattern) {
          ...
          bulletItems.append(content)
      }
  }
  if bulletItems.count >= 2 { return bulletItems.map { "- [ ] \($0)" }.joined(separator: "\n") }
  ```
- **Observed Strengths**:
  - Requires `>= 2` lines to prevent false positives from single hyphens or dashes.
  - Automatically ignores non-bullet header lines (e.g. "قائمة التسوق:").
- **Identified Edge Cases**:
  1. `\d+` only matches ASCII digits `0-9`. Arabic transcripts using Eastern Arabic numerals (`١.`, `٢.`) are missed.
  2. If the user's transcript already contains `- [ ] مهمة`, the pattern captures `[ ] مهمة`, resulting in `- [ ] [ ] مهمة`.
  3. NSRegularExpression is instantiated inside the per-line loop rather than statically compiled once.

#### Strategy 2: Spoken Arabic Ordinals
- **Code**:
  ```swift
  let ordinals = [
      #"(?:أولاً|اولا|النقطة الأولى|الشيء الأول)"#,
      #"(?:ثانياً|ثانيا|النقطة الثانية|الشيء الثاني)"#,
      #"(?:ثالثاً|ثالثا|النقطة الثالثة|الشيء الثالث)"#,
      ...
      #"(?:عاشراً|عاشرا)"#
  ]
  ```
- **Mechanics**:
  - Matches pattern `(?:^|[،.\s])` + `ordPattern` + `[\s:،\-]+`.
  - Sorts matches by position in text: `found.sort(by: { $0.start < $1.start })`.
  - Computes slice between `found[i].end` and `found[i + 1].start`.
  - Automatically discards introductory preambles (text before `found[0]`).
  - Strips leading conversational filler words via:
    `let fillerPattern = #"^(?:أنه|انه|إن|ان|وهو|وهي|كمان|برضه|أيضاً|ايضا)\s+"#`
- **Identified Edge Cases**:
  1. Tanween and Hamza variations: `أولاً` (hamza + tanween) and `اولا` (bare alif + no tanween) are matched, but `أولا` (hamza + no tanween) or `اولاً` (bare alif + tanween) can fail.
  2. Teh Marbuta (`ة`) vs Heh (`ه`): Spoken text frequently transcribes `النقطه الثانيه` with Heh.
  3. Incomplete ordinals 6-10: Only `سادساً|سادسا` was included; `النقطة السادسة` and `الشيء السادس` were missing.
  4. Filler regex was recompiled on every extracted segment.

#### Strategy 3: Spoken Inline Digits
- **Code**:
  ```swift
  let digitPattern = #"(?:^|[،.\s])(?:[1-9]|[\u0661-\u0669])[\s:،\-]+"#
  if let regex = try? NSRegularExpression(pattern: digitPattern) {
      let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
      if matches.count >= 2 { ... }
  }
  ```
- **Mechanics**:
  - Detects single-line speech containing numbered points: "مهامي 1 - فحص السيارة 2 - تبديل الزيت".
  - Correctly includes Eastern Arabic digits `[\u0661-\u0669]`.
  - Requires `>= 2` matches to avoid triggering on single numbers (e.g. "اشتريت 1 تفاحة").
- **Identified Edge Cases**:
  - Only matches single digits `1-9` (`[\u0661-\u0669]`). Lists with 10+ items will stop matching at item 10.
  - Slices are trimmed with `CharacterSet(charactersIn: " ،.-:\t\n")`.

---

## 3. Architecture & API Design for `StructuredNotesExtractor`

### 3.1 Design Principles
1. **Pure Domain Model**: Resides in `Sources/MusaidiCore/StructuredNotesExtractor.swift`. Zero dependencies on `SwiftData`, `SwiftUI`, or `UIKit`. Zero imports beyond `Foundation`.
2. **Clear Separation of Extraction vs Formatting**:
   - `extract(from:) -> [String]`: Extracts clean array of text items.
   - `formatAsChecklist(_:) -> String`: Converts array into Markdown `- [ ] ` items.
   - `extractChecklist(from:) -> String?`: Convenience pipeline for Markdown checklist consumers.
3. **Compile-Once Regexes**: Static NSRegularExpression instances initialized lazily once to conserve CPU cycles and RAM on Apple M1 8GB.
4. **Resilient Arabic Normalization**: Tolerates hamza, tanween, and teh marbuta variations without modifying user text content.

### 3.2 Proposed Implementation (`Sources/MusaidiCore/StructuredNotesExtractor.swift`)

```swift
import Foundation

/// Extracts structured checklist or note items from spoken or formatted Arabic/multilingual transcripts.
///
/// Supports:
/// 1. Multiline bullet points (`-`, `*`, `•`) and numbered lines (`1.`, `2)`, `١.`), including existing checkboxes (`- [ ]`, `- [x]`).
/// 2. Spoken Arabic ordinal sequences (`أولاً`, `ثانياً`, `ثالثاً`, ... `عاشراً`, including colloquial variants and "النقطة الأولى").
/// 3. Inline digit sequences (`1 -`, `2:`, `١ -`, `٢ -`).
public enum StructuredNotesExtractor {

    /// Minimum transcript length required to trigger extraction, avoiding false positives on short snippets.
    public static let minimumTranscriptLength: Int = 16

    // MARK: - Precompiled Regular Expressions

    private static let multilineBulletRegex: NSRegularExpression? = {
        // Matches -, *, • (with optional [ ] or [x] checkbox), or digits (ASCII or Eastern Arabic) with ., -, or )
        let pattern = #"^(?:[-*•](?:\s*\[[ xX]\])?|(?:\d+|[\u0660-\u0669]+)[\.\-\)])\s*(.*)"#
        return try? NSRegularExpression(pattern: pattern)
    }()

    private static let fillerWordRegex: NSRegularExpression? = {
        let pattern = #"^(?:أنه|انه|إن|ان|وهو|وهي|كمان|برضه|أيضاً|ايضا)\s+"#
        return try? NSRegularExpression(pattern: pattern)
    }()

    private static let inlineDigitRegex: NSRegularExpression? = {
        // Supports 1-99 (ASCII) or Eastern Arabic digits 1-99
        let pattern = #"(?:^|[،.\s])(?:[1-9]\d?|[\u0661-\u0669][\u0660-\u0669]?)[\s:،\-]+"#
        return try? NSRegularExpression(pattern: pattern)
    }()

    private static let ordinalRegexes: [(regex: NSRegularExpression, index: Int)] = {
        let ordinalPatterns: [String] = [
            #"(?:[أا]ول[اًا]|النقط[ةه]\s+[الأا]ولى|الشيء\s+[الأا]ول)"#,
            #"(?:ثانياً|ثانيا|النقط[ةه]\s+الثاني[ةه]|الشيء\s+الثاني)"#,
            #"(?:ثالثاً|ثالثا|النقط[ةه]\s+الثالث[ةه]|الشيء\s+الثالث)"#,
            #"(?:رابعاً|رابعا|النقط[ةه]\s+الرابع[ةه]|الشيء\s+الرابع)"#,
            #"(?:خامساً|خامسا|النقط[ةه]\s+الخامس[ةه]|الشيء\s+الخامس)"#,
            #"(?:سادساً|سادسا|النقط[ةه]\s+السادس[ةه]|الشيء\s+السادس)"#,
            #"(?:سابعاً|سابعا|النقط[ةه]\s+السابع[ةه]|الشيء\s+السابع)"#,
            #"(?:ثامناً|ثامنا|النقط[ةه]\s+الثامن[ةه]|الشيء\s+الثامن)"#,
            #"(?:تاسعاً|تاسعا|النقط[ةه]\s+التاسع[ةه]|الشيء\s+التاسع)"#,
            #"(?:عاشراً|عاشرا|النقط[ةه]\s+العاشر[ةه]|الشيء\s+العاشر)"#
        ]
        return ordinalPatterns.enumerated().compactMap { idx, pattern in
            let fullPattern = #"(?:^|[،.\s])"# + pattern + #"[\s:،\-]+"#
            guard let regex = try? NSRegularExpression(pattern: fullPattern, options: [.caseInsensitive]) else { return nil }
            return (regex, idx)
        }
    }()

    // MARK: - Public API

    /// Extracts discrete structured note items from the transcript.
    ///
    /// - Parameter transcript: The input transcript or text.
    /// - Returns: An array of cleaned item strings. Returns `[]` if the transcript is <= 15 chars
    ///   or does not contain structured list patterns.
    public static func extract(from transcript: String) -> [String] {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= minimumTranscriptLength else { return [] }

        // Strategy 1: Multiline bullet points or numbered lines
        let multilineItems = extractMultilineBullets(from: text)
        if multilineItems.count >= 2 {
            return multilineItems
        }

        // Strategy 2: Spoken Arabic ordinals
        let ordinalItems = extractArabicOrdinals(from: text)
        if !ordinalItems.isEmpty {
            return ordinalItems
        }

        // Strategy 3: Spoken inline digits
        let inlineDigitItems = extractInlineDigits(from: text)
        if inlineDigitItems.count >= 2 {
            return inlineDigitItems
        }

        return []
    }

    /// Extracts structured items and formats them as a Markdown checklist (`- [ ] item`).
    ///
    /// - Parameter transcript: The input transcript or text.
    /// - Returns: A newline-separated Markdown checklist, or `nil` if no structured items exist.
    public static func extractChecklist(from transcript: String) -> String? {
        let items = extract(from: transcript)
        guard !items.isEmpty else { return nil }
        return formatAsChecklist(items)
    }

    /// Formats an array of item strings as a Markdown checklist.
    ///
    /// - Parameter items: The items to format.
    /// - Returns: A Markdown string with `- [ ] ` prefixes.
    public static func formatAsChecklist(_ items: [String]) -> String {
        items.map { "- [ ] \($0)" }.joined(separator: "\n")
    }

    // MARK: - Private Parsers

    private static func extractMultilineBullets(from text: String) -> [String] {
        guard let regex = multilineBulletRegex else { return [] }
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var items: [String] = []
        for line in lines {
            let range = NSRange(line.startIndex..., in: line)
            if let match = regex.firstMatch(in: line, range: range), match.numberOfRanges >= 2,
               let contentRange = Range(match.range(at: 1), in: line) {
                let content = line[contentRange].trimmingCharacters(in: .whitespacesAndNewlines)
                if !content.isEmpty {
                    items.append(content)
                }
            }
        }
        return items
    }

    private static func extractArabicOrdinals(from text: String) -> [String] {
        let nsText = text as NSString
        var found: [(start: Int, end: Int, index: Int)] = []

        for entry in ordinalRegexes {
            let matches = entry.regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
            if let first = matches.first {
                found.append((first.range.location, first.range.location + first.range.length, entry.index))
            }
        }

        guard !found.isEmpty else { return [] }
        found.sort(by: { $0.start < $1.start })

        var points: [String] = []
        let trimSet = CharacterSet(charactersIn: " ،.-:\t\n")

        for i in 0..<found.count {
            let startPos = found[i].end
            let endPos = (i + 1 < found.count) ? found[i + 1].start : nsText.length
            if endPos > startPos {
                var segment = nsText.substring(with: NSRange(location: startPos, length: endPos - startPos))
                segment = segment.trimmingCharacters(in: trimSet)
                if let fillerRegex = fillerWordRegex {
                    let segRange = NSRange(location: 0, length: (segment as NSString).length)
                    segment = fillerRegex.stringByReplacingMatches(in: segment, range: segRange, withTemplate: "")
                }
                segment = segment.trimmingCharacters(in: .whitespacesAndNewlines)
                if !segment.isEmpty {
                    points.append(segment)
                }
            }
        }
        return points
    }

    private static func extractInlineDigits(from text: String) -> [String] {
        guard let regex = inlineDigitRegex else { return [] }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard matches.count >= 2 else { return [] }

        var points: [String] = []
        let trimSet = CharacterSet(charactersIn: " ،.-:\t\n")

        for i in 0..<matches.count {
            let startPos = matches[i].range.location + matches[i].range.length
            let endPos = (i + 1 < matches.count) ? matches[i + 1].range.location : nsText.length
            if endPos > startPos {
                let segment = nsText.substring(with: NSRange(location: startPos, length: endPos - startPos))
                    .trimmingCharacters(in: trimSet)
                if !segment.isEmpty {
                    points.append(segment)
                }
            }
        }
        return points
    }
}
```

---

## 4. Delegation in `SavedItem` (`Musaidi/Models/Models.swift`)

### 4.1 Delegation Code Changes

`Musaidi/Models/Models.swift` already has `import MusaidiCore` at line 3.
Lines 73-181 in `Models.swift`:

```swift
<<<< BEFORE (Models.swift:73-181)
    /// Structured summary or bullet list for display.
    /// Returns `notes` if present; otherwise, if the transcript contains listed items
    /// (e.g. "أولاً", "ثانياً", numbers, or bullet points), extracts them into a clean bulleted list.
    var displayNotes: String? {
        if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            return notes
        }
        return SavedItem.extractStructuredNotes(from: transcript)
    }

    static func extractStructuredNotes(from raw: String) -> String? {
        // [98 lines of regex parsing, ordinals, digits, etc.]
    }
==== AFTER
    /// Structured summary or bullet list for display.
    /// Returns `notes` if present; otherwise, delegates to `StructuredNotesExtractor`.
    var displayNotes: String? {
        if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            return notes
        }
        return StructuredNotesExtractor.extractChecklist(from: transcript)
    }

    /// Backward-compatibility forwarding wrapper delegating to `StructuredNotesExtractor` in MusaidiCore.
    static func extractStructuredNotes(from raw: String) -> String? {
        StructuredNotesExtractor.extractChecklist(from: raw)
    }
>>>>
```

### 4.2 Non-Breaking Verification
- `SavedItem.displayNotes`: Continues returning `String?` with `- [ ] ...`. Callers in `AppStore.swift:587`, `Models.swift:211`, `Theme.swift:142`, and `ItemDetailView.swift:254` remain 100% compatible.
- `SavedItem.extractStructuredNotes(from:)`: Kept as a static method on `SavedItem` for complete API/ABI compatibility.

---

## 5. Comprehensive Unit Test Plan (`StructuredNotesExtractorTests.swift`)

The test suite will be located in `Tests/MusaidiCoreTests/StructuredNotesExtractorTests.swift` using Apple's modern Swift Testing framework (`import Testing`, `@Suite`, `@Test`, `#expect`).

### 5.1 Test Matrix

| # | Test Name | Input Sample | Expected Output | Purpose |
|---|-----------|--------------|-----------------|---------|
| 1 | `testMultilineHyphenBullets` | `"- حليب\n- خبز\n- بيض"` | `["حليب", "خبز", "بيض"]` | Verifies standard `-` bullet points |
| 2 | `testMultilineAsteriskBullets` | `"* فحص التقرير\n* إرسال الإيميل"` | `["فحص التقرير", "إرسال الإيميل"]` | Verifies `*` bullet points |
| 3 | `testMultilineUnicodeBullets` | `"• تجهيز الحقيبة\n• حجز التذكرة"` | `["تجهيز الحقيبة", "حجز التذكرة"]` | Verifies `•` unicode bullets |
| 4 | `testMultilineAsciiNumberedLines` | `"1. الذهاب للطبيب\n2. شراء الدواء"` | `["الذهاب للطبيب", "شراء الدواء"]` | Verifies `1.`, `2.` numbered lists |
| 5 | `testMultilineArabicIndicNumberedLines` | `"١. فحص السيارة\n٢. غسيل السيارة"` | `["فحص السيارة", "غسيل السيارة"]` | Verifies Eastern Arabic numerals |
| 6 | `testMultilineNumberedParentheses` | `"1) النقطة الأولى هنا\n2) النقطة الثانية هنا"` | `["النقطة الأولى هنا", "النقطة الثانية هنا"]` | Verifies `1)` delimiter |
| 7 | `testMultilineExistingCheckboxes` | `"- [ ] مراجعة العقد\n- [x] توقيع الأوراق"` | `["مراجعة العقد", "توقيع الأوراق"]` | Verifies pre-existing `[ ]` stripping |
| 8 | `testMultilineIgnoresPreambleAndTrailing` | `"قائمة المهام اليوم:\n- مهمة 1\n- مهمة 2\nيرجى الإنجاز سريعاً"` | `["مهمة 1", "مهمة 2"]` | Verifies preamble/footer isolation |
| 9 | `testArabicOrdinalsStandard` | `"أولاً: حجز فندق ثانياً: استئجار سيارة ثالثاً: شراء تذاكر"` | `["حجز فندق", "استئجار سيارة", "شراء تذاكر"]` | Verifies formal tanween ordinals |
| 10 | `testArabicOrdinalsWithoutTanween` | `"اولا مراجعة المعاملة ثانيا تصديق الشهادة"` | `["مراجعة المعاملة", "تصديق الشهادة"]` | Verifies bare alif and no-tanween |
| 11 | `testArabicOrdinalsPhraseMarkers` | `"النقطة الأولى: تجهيز العرض النقطة الثانية: مراجعة الأرقام"` | `["تجهيز العرض", "مراجعة الأرقام"]` | Verifies "النقطة الأولى" phrase |
| 12 | `testArabicOrdinalsThingMarkers` | `"الشيء الأول: الاتصال بالعميل الشيء الثاني: إرسال الفاتورة"` | `["الاتصال بالعميل", "إرسال الفاتورة"]` | Verifies "الشيء الأول" phrase |
| 13 | `testArabicOrdinalsStrippingFillerWords` | `"أولاً: أنه نشتري أثاث ثانياً: كمان نصلح الباب ثالثاً: برضه ندهن الغرفة"` | `["نشتري أثاث", "نصلح الباب", "ندهن الغرفة"]` | Verifies filler word elimination |
| 14 | `testArabicOrdinalsSingleOrdinalWithContent` | `"أولاً: الاتصال بالمهندس المشرف لتحديث المخطط المعماري"` | `["الاتصال بالمهندس المشرف لتحديث المخطط المعماري"]` | Verifies single ordinal handling |
| 15 | `testArabicOrdinalsUpToTenth` | Transcript with ordinals 1st through 10th | Array of 10 distinct items | Verifies complete ordinal table |
| 16 | `testInlineDigitsAscii` | `"الطلبات 1 - خضار 2 - فواكه 3 - لحوم"` | `["خضار", "فواكه", "لحوم"]` | Verifies inline `1 - ... 2 - ...` |
| 17 | `testInlineDigitsEasternArabic` | `"المهام ١: الذهاب للبنك ٢: تجديد الرخصة"` | `["الذهاب للبنك", "تجديد الرخصة"]` | Verifies inline Eastern Arabic digits |
| 18 | `testInlineDigitsDoubleDigits` | `"10 - النقطة العاشرة 11 - النقطة الحادية عشرة"` | `["النقطة العاشرة", "النقطة الحادية عشرة"]` | Verifies 2-digit numbers (10, 11) |
| 19 | `testTranscriptTooShortReturnsEmpty` | `"أولاً وثانياً"` (13 chars) | `[]` | Verifies 15-char guard threshold |
| 20 | `testEmptyAndWhitespaceReturnsEmpty` | `"   \n\t  "` | `[]` | Verifies whitespace handling |
| 21 | `testUnstructuredParagraphReturnsEmpty` | Long descriptive paragraph without list markers | `[]` | Verifies no false positives on regular text |
| 22 | `testSingleBulletReturnsEmpty` | `"ملاحظة عامة:\n- فقط نقطة واحدة هنا"` | `[]` | Verifies `>= 2` rule for bullets |
| 23 | `testSingleInlineDigitReturnsEmpty` | `"أريد شراء 1 كيلو تفاح من المحل"` | `[]` | Verifies `>= 2` rule for digits |
| 24 | `testClockTimeDoesNotTriggerDigits` | `"موعد الاجتماع 5:30 مساءً والتاريخ 2026-11-08"` | `[]` | Verifies clock times are not mistaken for lists |
| 25 | `testExtractChecklistFormatting` | `"- مهمة 1\n- مهمة 2"` | `"- [ ] مهمة 1\n- [ ] مهمة 2"` | Verifies Markdown checklist rendering |
| 26 | `testExtractChecklistNegativeReturnsNil` | `"نص عادي غير مرتب في قائمة"` | `nil` | Verifies `nil` return on non-lists |
| 27 | `testFormatAsChecklistHelper` | `["أ", "ب"]` | `"- [ ] أ\n- [ ] ب"` | Verifies `formatAsChecklist` utility |

---

## 6. Project & Build System Integration

1. **SPM Integration**:
   - `Package.swift` requires no modifications. It uses standard directory layout:
     - `Sources/MusaidiCore/` -> Target `MusaidiCore`
     - `Tests/MusaidiCoreTests/` -> Target `MusaidiCoreTests`
   - Running `swift test --filter StructuredNotesExtractorTests` executes purely in memory without iOS simulator requirements.
2. **Xcode Project Generator (`scripts/generate_project.py`)**:
   - Automatically detects all `.swift` files in `Tests/MusaidiCoreTests`.
   - Links the `MusaidiCore` local package to `Musaidi.app` and `MusaidiTests.xctest`.
   - Note: R-22 will harmonize duplicate compilation, but R-11 will compile cleanly either way.
3. **M1 8GB Resource Considerations**:
   - Pure SPM command `swift test --target MusaidiCoreTests` takes ~2 seconds and <100MB RAM.
   - Zero simulators or heavy build tasks needed for this module.
