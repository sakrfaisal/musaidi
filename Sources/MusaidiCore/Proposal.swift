import Foundation

public enum ItemKind: String, Codable, CaseIterable, Sendable {
    case reminder, idea, note
    public var label: String {
        switch self { case .reminder: return "تذكير"; case .idea: return "فكرة"; case .note: return "ملاحظة" }
    }
    public var symbol: String {
        switch self { case .reminder: return "bell"; case .idea: return "lightbulb"; case .note: return "note.text" }
    }
}

public enum AlertType: String, Codable, CaseIterable, Sendable {
    case notification, alarm
    public var label: String {
        switch self { case .notification: return "إشعار"; case .alarm: return "منبه" }
    }
    public var symbol: String {
        switch self { case .notification: return "bell"; case .alarm: return "alarm" }
    }
}

public enum InputError: Error, LocalizedError, Equatable {
    case multipleItems, invalidJSON, invalidDate, invalidFields, missingKey, emptyResponse
    public var errorDescription: String? {
        switch self {
        case .multipleItems: return "فيه أكثر من عنصر، سجّل كل واحد لحاله"
        case .invalidJSON: return "تعذّر فهم الرد. أعد المعالجة أو سجّل الجملة من جديد."
        case .invalidDate: return "اختر وقتًا واضحًا في المستقبل للتذكير."
        case .invalidFields: return "راجع العنوان والنص ونوع العنصر قبل الحفظ."
        case .missingKey: return "أضف مفتاح Gemini في Config.swift، ثم أعد تشغيل التطبيق."
        case .emptyResponse: return "لم يصل اقتراح مكتمل. أعد المحاولة."
        }
    }
}

public struct Proposal: Codable, Equatable, Sendable {
    public let transcript: String
    public let type: ItemKind
    public let title: String
    public let notes: String?
    public let project: String?
    public let due: String?
    public let confidence: Double
    public let question: String?
    public let alertType: AlertType?
    public static let multipleMarker = "MULTIPLE_ITEMS"
    public static let multipleMessage = "فيه أكثر من عنصر، سجّل كل واحد لحاله"
    public var hasMultipleItems: Bool {
        let normalized = question?.trimmed
        return normalized == Self.multipleMarker || normalized == Self.multipleMessage
    }

    enum CodingKeys: String, CodingKey {
        case transcript, type, title, notes, project, due, confidence, question, alertType
    }

    public init(transcript: String, type: ItemKind, title: String, notes: String? = nil, project: String?, due: String?, confidence: Double, question: String?, alertType: AlertType? = nil) {
        self.transcript = transcript; self.type = type; self.title = title; self.notes = notes
        self.project = project; self.due = due; self.confidence = confidence; self.question = question
        self.alertType = alertType
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        transcript = try container.decode(String.self, forKey: .transcript)
        type = try container.decode(ItemKind.self, forKey: .type)
        title = try container.decode(String.self, forKey: .title)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
        project = try container.decodeIfPresent(String.self, forKey: .project)
        due = try container.decodeIfPresent(String.self, forKey: .due)
        confidence = try container.decode(Double.self, forKey: .confidence)
        question = try container.decodeIfPresent(String.self, forKey: .question)
        alertType = try container.decodeIfPresent(AlertType.self, forKey: .alertType)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(transcript, forKey: .transcript)
        try container.encode(type, forKey: .type)
        try container.encode(title, forKey: .title)
        if let notes {
            try container.encode(notes, forKey: .notes)
        }
        try container.encode(project, forKey: .project)
        try container.encode(due, forKey: .due)
        try container.encode(confidence, forKey: .confidence)
        try container.encode(question, forKey: .question)
        if let alertType {
            try container.encode(alertType, forKey: .alertType)
        }
    }

    /// Strict boundary: a single object, all required fields present, no wrappers or extra fields.
    public static func decode(_ data: Data) throws -> Proposal {
        guard let value = try? JSONSerialization.jsonObject(with: data) else { throw InputError.invalidJSON }
        if value is [Any] { throw InputError.multipleItems }
        guard let object = value as? [String: Any] else { throw InputError.invalidJSON }
        if object["items"] is [Any] { throw InputError.multipleItems }
        let requiredKeys: Set<String> = ["transcript", "type", "title", "project", "due", "confidence", "question"]
        let allowedKeys: Set<String> = requiredKeys.union(["notes", "alertType"])
        guard requiredKeys.isSubset(of: object.keys) && object.keys.allSatisfy({ allowedKeys.contains($0) }) else {
            throw InputError.invalidJSON
        }
        guard let result = try? JSONDecoder().decode(Proposal.self, from: data) else { throw InputError.invalidJSON }
        if result.hasMultipleItems { throw InputError.multipleItems }
        guard result.confidence.isFinite, (0...1).contains(result.confidence),
              !result.transcript.trimmed.isEmpty, result.transcript.count <= 20_000,
              !result.title.trimmed.isEmpty, result.title.count <= 300,
              !result.title.contains(Self.multipleMarker),
              !(result.notes?.contains(Self.multipleMarker) ?? false),
              result.notes.map({ $0.count <= 20_000 }) ?? true,
              result.project.map({ !$0.trimmed.isEmpty && $0.count <= 100 }) ?? true else { throw InputError.invalidFields }
        return result
    }
}

public struct ItemDraft: Codable, Equatable, Sendable {
    public var transcript: String
    public var kind: ItemKind
    public var title: String
    public var project: String?
    public var due: Date?
    public var notes: String?
    public var alertType: AlertType
    public init(transcript: String, kind: ItemKind, title: String, project: String?, due: Date?, notes: String? = nil, alertType: AlertType = .notification) {
        self.transcript = transcript; self.kind = kind; self.title = title
        self.project = project; self.due = due; self.notes = notes
        self.alertType = alertType
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        transcript = try fields.decode(String.self, forKey: .transcript)
        kind = try fields.decode(ItemKind.self, forKey: .kind)
        title = try fields.decode(String.self, forKey: .title)
        project = try fields.decodeIfPresent(String.self, forKey: .project)
        due = try fields.decodeIfPresent(Date.self, forKey: .due)
        notes = try fields.decodeIfPresent(String.self, forKey: .notes)
        // Only pre-AlarmKit drafts omit this field. Reject malformed explicit values.
        alertType = fields.contains(.alertType) ? try fields.decode(AlertType.self, forKey: .alertType) : .notification
    }
}

extension ItemDraft {
    /// Returns `true` if `self` and `baseline` are identical except possibly for
    /// checklist checkmark states (`- [ ] ` vs `- [x] ` / `- [X] `) in their notes.
    public func hasOnlyChecklistModifications(from baseline: ItemDraft) -> Bool {
        guard transcript == baseline.transcript,
              kind == baseline.kind,
              title == baseline.title,
              project == baseline.project,
              due == baseline.due,
              alertType == baseline.alertType else {
            return false
        }
        if notes == baseline.notes { return true }
        let notesA = notes ?? ""
        let notesB = baseline.notes ?? ""
        return Self.notesHaveOnlyChecklistModifications(notesA, notesB)
    }

    /// Compares two note strings line-by-line to ensure they differ only in checklist checkmark states.
    public static func notesHaveOnlyChecklistModifications(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let aLines = a.components(separatedBy: .newlines)
        let bLines = b.components(separatedBy: .newlines)
        guard aLines.count == bLines.count else { return false }

        for (aLine, bLine) in zip(aLines, bLines) {
            if aLine == bLine { continue }
            let aBlock = MarkdownBlock.parse(aLine)
            let bBlock = MarkdownBlock.parse(bLine)
            switch (aBlock, bBlock) {
            case (.check(let aText, _), .check(let bText, _)):
                guard aText == bText else { return false }
                let aIndent = aLine.prefix(while: { $0.isWhitespace })
                let bIndent = bLine.prefix(while: { $0.isWhitespace })
                guard aIndent == bIndent else { return false }
            default:
                return false
            }
        }
        return true
    }
}

public struct ProposalAssessment: Sendable {
    public let draft: ItemDraft
    public let questions: [String]
    public var canSaveAutomatically: Bool { questions.isEmpty }
}

public enum ProposalValidator {
    public static let automaticConfidence = 0.85

    public static func detectAlertType(from transcript: String, explicit: AlertType? = nil) -> AlertType {
        if let explicit { return explicit }
        let text = transcript.normalizedArabicForSearch()
        let alarmPattern = #"(?:^|\s)(?:نبهني|صحني|حط منبه|ابي منبه|سوي منبه|اعمل منبه|منبه|المنبه|alarm)(?:\s|$)"#
        if text.range(of: alarmPattern, options: .regularExpression) != nil {
            let negative = #"(?:لا\s+تحط\s+منبه|بدون\s+منبه|مو\s+منبه|مش\s+منبه|لا\s+تنبهني)"#
            if text.range(of: negative, options: .regularExpression) == nil {
                return .alarm
            }
        }
        return .notification
    }

    public static func assess(_ proposal: Proposal, projects: [String], now: Date) throws -> ProposalAssessment {
        if proposal.hasMultipleItems { throw InputError.multipleItems }
        var questions: [String] = []
        let due = proposal.due.flatMap(parseDate)
        let resolvedAlertType = proposal.type == .reminder
            ? detectAlertType(from: proposal.transcript, explicit: proposal.alertType)
            : .notification
        if proposal.type == .reminder, due == nil || due! <= now {
            questions.append(resolvedAlertType == .alarm ? "متى أضبط المنبّه؟ اختر وقتًا في المستقبل." : "متى أذكّرك؟ اختر وقتًا في المستقبل.")
        }
        if proposal.type != .reminder, proposal.due != nil {
            questions.append("هل تقصد تذكيرًا أم تحفظها بدون موعد؟")
        }
        let project = proposal.project?.trimmed
        if let project, !projects.contains(project) {
            questions.append("مشروع «\(project)» غير موجود. اختر مشروعًا أو أنشئه بنفسك.")
        }
        if let question = proposal.question?.trimmed {
            questions.append(question.isEmpty ? "راجع العنصر وأكّد التفاصيل قبل الحفظ." : question)
        }
        if proposal.confidence < automaticConfidence { questions.append("راجع ما فهمته، ثم أكّد الحفظ.") }
        return ProposalAssessment(
            draft: ItemDraft(
                transcript: proposal.transcript,
                kind: proposal.type,
                title: proposal.title.trimmed,
                project: project,
                due: proposal.type == .reminder ? due : nil,
                notes: proposal.notes?.trimmed.isEmpty == true ? nil : proposal.notes?.trimmed,
                alertType: resolvedAlertType
            ),
            questions: questions
        )
    }

    public static func validateForSave(_ draft: ItemDraft, projects: [String], now: Date,
                                       allowPastReminderDue: Bool = false) throws {
        guard !draft.title.trimmed.isEmpty, draft.title.count <= 300,
              !draft.transcript.trimmed.isEmpty, draft.transcript.count <= 20_000 else { throw InputError.invalidFields }
        if let project = draft.project, !projects.contains(project) { throw InputError.invalidFields }
        if draft.kind == .reminder {
            // A completed reminder may be edited locally without re-arming it.
            // Its stored date can be in the past, or absent on legacy records.
            if !allowPastReminderDue {
                guard let due = draft.due, due > now else { throw InputError.invalidDate }
            }
        } else if draft.due != nil { throw InputError.invalidDate }
    }

    public static func parseDate(_ input: String) -> Date? {
        let text = input.uppercased()
        // Timezone is mandatory: reject timezone-less guesses and date-only values.
        let pattern = #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$"#
        guard text.range(of: pattern, options: .regularExpression) != nil else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = formatter.date(from: text)
        formatter.formatOptions = [.withInternetDateTime]
        if date == nil { date = formatter.date(from: text) }
        guard let date else { return nil }
        // ISO8601DateFormatter normalizes e.g. February 30 to March 2. Reject that silently changed date.
        if text.hasSuffix("Z") { formatter.timeZone = TimeZone(secondsFromGMT: 0) }
        else {
            let offset = String(text.suffix(6))
            guard let hours = Int(offset.dropFirst().prefix(2)), let minutes = Int(offset.suffix(2)),
                  hours <= 23, minutes < 60 else { return nil }
            let seconds = (hours * 3600 + minutes * 60) * (offset.hasPrefix("-") ? -1 : 1)
            guard let zone = TimeZone(secondsFromGMT: seconds) else { return nil }
            formatter.timeZone = zone
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = formatter.timeZone
        let fields = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let expected = text.prefix(19).split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
        guard expected == [fields.year, fields.month, fields.day, fields.hour, fields.minute, fields.second].compactMap({ $0 }) else { return nil }
        return date
    }
}

public extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}


public struct AnalysisResult: Codable, Equatable, Sendable {
    public let transcript: String
    public let items: [Proposal]
    public static func decode(_ data: Data) throws -> AnalysisResult {
        if let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any], value["items"] != nil {
            guard Set(value.keys) == ["transcript", "items"],
                  let transcript = value["transcript"] as? String, !transcript.trimmed.isEmpty,
                  transcript.count <= 20_000, let objects = value["items"] as? [[String: Any]],
                  !objects.isEmpty, objects.count <= 30 else { throw InputError.invalidJSON }
            let items = try objects.map { try Proposal.decode(JSONSerialization.data(withJSONObject: $0)) }
            return AnalysisResult(transcript: transcript, items: items)
        }
        let item = try Proposal.decode(data)
        return AnalysisResult(transcript: item.transcript, items: [item])
    }
    public init(transcript: String, items: [Proposal]) { self.transcript = transcript; self.items = items }
}

public struct ContentEdit: Codable, Equatable, Sendable {
    public let title: String
    public let notes: String
    public let checklistOrigins: [Int]?
    public init(title: String, notes: String, checklistOrigins: [Int]? = nil) {
        self.title = title; self.notes = notes; self.checklistOrigins = checklistOrigins
    }
    public func preservingChecks(from original: String, cleanup: Bool) throws -> ContentEdit {
        let old: [(String, Bool)] = original.components(separatedBy: .newlines).compactMap {
            if case .check(let text, let checked) = MarkdownBlock.parse($0) { return (text, checked) }
            return nil
        }
        var used = Set<Int>()
        var index = 0
        let lines = try notes.components(separatedBy: .newlines).map { line -> String in
            guard case .check(let text, _) = MarkdownBlock.parse(line) else { return line }
            defer { index += 1 }
            let origin: Int
            if let checklistOrigins {
                guard checklistOrigins.indices.contains(index) else { throw InputError.invalidFields }
                origin = checklistOrigins[index]
            } else {
                origin = old.indices.first { !used.contains($0) && old[$0].0 == text } ?? -1
            }
            guard origin == -1 || old.indices.contains(origin), origin == -1 || used.insert(origin).inserted else {
                throw InputError.invalidFields
            }
            let checked = origin >= 0 ? old[origin].1 : false
            let indent = String(line.prefix(while: { $0.isWhitespace }))
            return indent + (checked ? "- [x] " : "- [ ] ") + text
        }
        if let checklistOrigins, index != checklistOrigins.count { throw InputError.invalidFields }
        if cleanup, used.count != old.count { throw InputError.invalidFields }
        return ContentEdit(title: title, notes: lines.joined(separator: "\n"))
    }
    public static func decode(_ data: Data) throws -> ContentEdit {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: ["title", "notes", "checklistOrigins"]),
              object["title"] != nil, object["notes"] != nil,
              let edit = try? JSONDecoder().decode(Self.self, from: data),
              !edit.title.trimmed.isEmpty, edit.title.count <= 300,
              !edit.notes.trimmed.isEmpty, edit.notes.count <= 20_000,
              !edit.title.contains(Proposal.multipleMarker), !edit.notes.contains(Proposal.multipleMarker)
        else { throw InputError.invalidFields }
        return edit
    }
}

public struct ReviewTurn: Codable, Sendable {
    public let question: String
    public let answer: String
    public let answeredAt: Date
    public let draft: ItemDraft
    public init(question: String, answer: String, answeredAt: Date, draft: ItemDraft) {
        self.question = question; self.answer = answer; self.answeredAt = answeredAt; self.draft = draft
    }
}

public enum MarkdownBlock: Equatable, Sendable {
    case paragraph(String), heading(String), bullet(String), numbered(String), check(String, Bool)
    public static func parse(_ line: String) -> Self {
        let text = line.trimmed
        if text.hasPrefix("- [ ] ") { return .check(String(text.dropFirst(6)), false) }
        if text.hasPrefix("- [x] ") || text.hasPrefix("- [X] ") { return .check(String(text.dropFirst(6)), true) }
        if text.hasPrefix("#") { return .heading(String(text.drop(while: { $0 == "#" })).trimmed) }
        if text.hasPrefix("- ") || text.hasPrefix("* ") { return .bullet(String(text.dropFirst(2))) }
        if text.range(of: #"^\d+[.)]\s"#, options: .regularExpression) != nil { return .numbered(text) }
        return .paragraph(text)
    }
}
