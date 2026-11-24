import Foundation

/// Extracts structured checklist or note items from spoken or formatted Arabic/multilingual transcripts.
///
/// Supports:
/// 1. Multiline bullet points (`-`, `*`, `•`) and numbered lines (`1.`, `2)`, `١.`), including existing checkboxes (`- [ ]`, `- [x]`).
/// 2. Spoken Arabic ordinal sequences (`أولاً`, `ثانياً`, `ثالثاً`, ... `عاشراً`, including colloquial variants and "النقطة الأولى").
/// 3. Inline digit sequences (`1 -`, `2:`, `١:`, `10 -`).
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
        let pattern = #"^(?:[أا]نه|[إا]ن|وهو|وهي|كمان|برضه|[أا]يضاً|[أا]يضا)\s+"#
        return try? NSRegularExpression(pattern: pattern)
    }()

    private static let inlineDigitRegex: NSRegularExpression? = {
        // Delimiter must be a colon with space (: ), a hyphen not followed by digit (- ), or spaces/dots/parens.
        // This avoids misidentifying clock times (5:30) or dates (2026-11-08).
        let pattern = #"(?:^|[،.\s])(?:[1-9]\d?|[\u0661-\u0669][\u0660-\u0669]?)(?::\s+|-(?!\d)\s*|[\s،\.\)]+)"#
        return try? NSRegularExpression(pattern: pattern)
    }()

    private static let ordinalRegexes: [(regex: NSRegularExpression, index: Int)] = {
        let ordinalPatterns: [String] = [
            #"(?:أولاً|اولاً|أولا|اولا|النقط[ةه]\s+ال[أا]ولى|الشيء\s+ال[أا]ول)"#,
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
    /// - Returns: An array of cleaned item strings. Returns `[]` if the transcript is < 16 chars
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
        if found.count == 1 && found[0].index != 0 {
            return []
        }
        found.sort(by: { $0.start < $1.start })

        var points: [String] = []
        let trimSet = CharacterSet(charactersIn: " ،.-:\t\n,")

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
        let trimSet = CharacterSet(charactersIn: " ،.-:\t\n,")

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
