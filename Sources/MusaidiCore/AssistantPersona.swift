import Foundation

/// Defines the assistant's personality and phrasing style for task titles and transcription details.
public enum AssistantPersona: String, CaseIterable, Codable, Sendable, Identifiable {
    case concise = "concise"
    case balanced = "balanced"
    case detailed = "detailed"

    public var id: String { rawValue }

    public static let `default`: AssistantPersona = .balanced
    public static let storageKey = "assistantPersona"

    /// User-facing Arabic title.
    public var title: String {
        switch self {
        case .concise: return "موجز"
        case .balanced: return "متوازن"
        case .detailed: return "مفصل"
        }
    }

    /// User-facing descriptive explanation for settings UI.
    public var description: String {
        switch self {
        case .concise:
            return "عناوين إجرائية فائقة الاختصار، وترتيب واضح دون حشو مع حفظ التفاصيل والتفريغ الأصلي."
        case .balanced:
            return "صياغة عربية طبيعية وواضحة، توازن بين الاختصار وتوفير السياق المناسب."
        case .detailed:
            return "عناوين وصفية وافية، وتفريغ شامل يحتفظ بكافة التفاصيل الدقيقة والسياق الكامل."
        }
    }

    /// SF Symbol icon associated with this persona style.
    public var symbol: String {
        switch self {
        case .concise: return "bolt.fill"
        case .balanced: return "scale.3d"
        case .detailed: return "text.alignleft"
        }
    }

    /// Explicit style directive injected into the Gemini REST API system prompt.
    /// Strictly respects single-item constraints, RFC 3339 timestamps, and the 7-field JSON schema.
    public var promptInstruction: String {
        switch self {
        case .concise:
            return "أسلوب الصياغة موجز ومباشر: اجعل العنوان عبارة إجرائية فائقة الاختصار، ورتّب المحتوى دون حشو، مع حفظ جميع التفاصيل والتفريغ الأصلي كاملًا."
        case .balanced:
            return "أسلوب الصياغة متوازن: استخدم صياغة طبيعية وواضحة بلغة المحتوى، توازن بين الاختصار وتوفير السياق المناسب للعنوان والتفاصيل."
        case .detailed:
            return "أسلوب الصياغة مفصل وشامل: اجعل العنوان وصفيًا وافيًا بالسياق، واحتفظ في التفريغ والملاحظات بكافة التفاصيل الدقيقة والشروط والملحوظات المذكورة."
        }
    }
}
