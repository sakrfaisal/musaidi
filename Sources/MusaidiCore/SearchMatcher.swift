import Foundation

// MARK: - Arabic & Multilingual Search Normalization

public extension String {
    /// Normalizes text for resilient Arabic and Latin search matching.
    ///
    /// Transformations performed:
    /// 1. Latin case-insensitivity and Latin diacritic folding (e.g. "Café" -> "cafe").
    /// 2. Stripping of Arabic Tashkeel / Harakat / Combining Marks (0x064B...0x065F) and Dagger Alef (0x0670).
    /// 3. Removal of Arabic Tatweel / Kashida (ـ, 0x0640).
    /// 4. Normalization of all Alef variations (أ, إ, آ, ٱ, ٲ, ٳ, ٵ) to bare Alef (ا, 0x0627).
    /// 5. Normalization of Teh Marbuta (ة, 0x0629) to Heh (ه, 0x0647).
    /// 6. Normalization of Alef Maksura (ى, 0x0649) to Yeh (ي, 0x064A).
    /// 7. Conversion of Eastern Arabic (٠-٩) and Persian (۰-۹) numerals to ASCII digits (0-9).
    func normalizedArabicForSearch() -> String {
        let base = self.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        var scalars: [UnicodeScalar] = []
        scalars.reserveCapacity(base.unicodeScalars.count)

        for scalar in base.unicodeScalars {
            let val = scalar.value
            switch val {
            // Drop Arabic Tashkeel / Harakat / Combining Marks (0x064B...0x065F) and Dagger Alef (0x0670)
            case 0x064B...0x065F, 0x0670:
                continue
            // Drop Tatweel (Kashida)
            case 0x0640:
                continue
            // Normalize Alef variants -> Bare Alef (ا)
            case 0x0622, 0x0623, 0x0625, 0x0671, 0x0672, 0x0673, 0x0675:
                scalars.append(UnicodeScalar(0x0627)!)
            // Normalize Teh Marbuta (ة) -> Heh (ه)
            case 0x0629:
                scalars.append(UnicodeScalar(0x0647)!)
            // Normalize Alef Maksura (ى) -> Yeh (ي)
            case 0x0649:
                scalars.append(UnicodeScalar(0x064A)!)
            // Normalize Eastern Arabic numerals (٠-٩) -> standard 0-9
            case 0x0660...0x0669:
                scalars.append(UnicodeScalar(0x30 + (val - 0x0660))!)
            // Normalize Persian / Urdu numerals (۰-۹) -> standard 0-9
            case 0x06F0...0x06F9:
                scalars.append(UnicodeScalar(0x30 + (val - 0x06F0))!)
            default:
                scalars.append(scalar)
            }
        }
        return String(String.UnicodeScalarView(scalars))
    }
}

// MARK: - Multi-Field Search Matching

/// Evaluates whether the given item attributes match the search query across all searchable fields:
/// title, transcript (details), project, and kind label.
///
/// Supports multi-token search where every word in the query must match in at least one field.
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
