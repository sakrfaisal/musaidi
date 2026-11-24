import Foundation
import SwiftData
import MusaidiCore

enum CaptureState: String {
    case recording, queued, processing, review, rejected, committing, saved, deleting
    var label: String {
        switch self {
        case .recording: return "جارٍ التسجيل"
        case .queued: return "بانتظار المعالجة"
        case .processing: return "جارٍ فهم التسجيل"
        case .review: return "يحتاج مراجعتك"
        case .rejected: return "سجّل كل عنصر لحاله"
        case .committing: return "بانتظار إتمام الحفظ والإشعار"
        case .saved: return "تم الحفظ"
        case .deleting: return "بانتظار إتمام الحذف"
        }
    }
}

@Model final class Capture {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var timeZoneID: String
    var text: String?
    var audioFilename: String?
    var stateRaw: String
    var proposalData: Data?
    var message: String?
    var groupID: UUID?
    var reviewData: Data?
    var reviewDraftData: Data?
    var attempts: Int
    var retryAt: Date?
    var state: CaptureState {
        get { CaptureState(rawValue: stateRaw) ?? .review }
        set { stateRaw = newValue.rawValue }
    }
    init(id: UUID = UUID(), text: String? = nil, audioFilename: String? = nil, state: CaptureState = .queued) {
        self.id = id; self.createdAt = Date(); self.timeZoneID = TimeZone.current.identifier
        self.text = text; self.audioFilename = audioFilename; self.stateRaw = state.rawValue
        self.attempts = 0
    }
}

/// Only the mutable contents of a pending review belong to an editor session.
struct ReviewSnapshot: Equatable {
    let draft: Data?
    let proposal: Data?
    let turns: Data?
    let message: String?

    init(_ capture: Capture) {
        draft = capture.reviewDraftData
        proposal = capture.proposalData
        turns = capture.reviewData
        message = capture.message
    }
}

extension Capture {
    var reviewReadError: String? {
        do {
            let decoder = JSONDecoder()
            if let reviewDraftData { _ = try decoder.decode(ItemDraft.self, from: reviewDraftData) }
            if let reviewData { _ = try decoder.decode([ReviewTurn].self, from: reviewData) }
            return nil
        } catch {
            return "تعذّرت قراءة مسودة المراجعة. ما زالت بياناتها ومصدرها محفوظين."
        }
    }
}

@Model final class SavedItem {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var transcript: String
    var kindRaw: String
    var title: String
    var project: String?
    var due: Date?
    var completedAt: Date?
    var isReady: Bool
    var notes: String?
    var editData: Data?
    var audioFilename: String? = nil
    var alertTypeRaw: String? = nil

    var kind: ItemKind { ItemKind(rawValue: kindRaw) ?? .note }
    var alertType: AlertType {
        get { AlertType(rawValue: alertTypeRaw ?? "") ?? .notification }
        set { alertTypeRaw = newValue.rawValue }
    }
    var draft: ItemDraft {
        ItemDraft(transcript: transcript, kind: kind, title: title, project: project, due: due, notes: notes, alertType: alertType)
    }
    init(id: UUID, draft: ItemDraft, createdAt: Date = Date(), audioFilename: String? = nil) {
        self.id = id; self.createdAt = createdAt; self.transcript = draft.transcript
        self.kindRaw = draft.kind.rawValue; self.title = draft.title; self.project = draft.project
        self.due = draft.due; self.isReady = false; self.notes = draft.notes
        self.audioFilename = audioFilename
        self.alertTypeRaw = draft.alertType.rawValue
    }
    func apply(_ draft: ItemDraft) {
        transcript = draft.transcript; kindRaw = draft.kind.rawValue; title = draft.title
        project = draft.project; due = draft.due; notes = draft.notes
        alertTypeRaw = draft.alertType.rawValue
    }

    /// Structured summary or bullet list for display.
    /// Returns `notes` if present; otherwise, if the transcript contains listed items,
    /// extracts them into a clean bulleted list via `StructuredNotesExtractor`.
    var displayNotes: String? {
        if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            return notes
        }
        return StructuredNotesExtractor.extractChecklist(from: transcript)
    }

    /// Backward-compatibility forwarder delegating to `StructuredNotesExtractor.extractChecklist(from:)`.
    static func extractStructuredNotes(from raw: String) -> String? {
        StructuredNotesExtractor.extractChecklist(from: raw)
    }
}

@Model final class Project {
    @Attribute(.unique) var name: String
    var createdAt: Date
    init(name: String) { self.name = name; self.createdAt = Date() }
}

// MARK: - Markdown Export & Share Extensions

extension SavedItem {
    /// Formats the saved item into clean Markdown text adhering to Musaidi design standards.
    var formattedMarkdown: String {
        var lines: [String] = []
        lines.append("# \(title)")
        lines.append("")
        let typeLabel = (kind == .reminder && alertType == .alarm) ? "منبّه" : kind.label
        lines.append("- **النوع:** \(typeLabel)")
        if let project = project?.trimmingCharacters(in: .whitespacesAndNewlines), !project.isEmpty {
            lines.append("- **المشروع:** \(project)")
        }
        if let due {
            lines.append("- **الموعد:** \(due.musaidiFormatted)")
        }
        if let completedAt {
            lines.append("- **الحالة:** مكتمل (\(completedAt.musaidiFormatted))")
        } else if kind == .reminder {
            lines.append("- **الحالة:** قيد الانتظار")
        }

        if let notes = displayNotes, !notes.isEmpty {
            lines.append("")
            lines.append("### المحتوى المرتّب")
            lines.append(notes)
        }

        let trimmedTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTranscript.isEmpty {
            lines.append("")
            lines.append("---")
            lines.append("")
            lines.append("### التفريغ الصوتي الأصلي")
            lines.append(trimmedTranscript)
        }
        return lines.joined(separator: "\n")
    }
}

extension ItemDraft {
    /// Formats an in-flight item draft into clean Markdown text.
    var formattedMarkdown: String {
        var lines: [String] = []
        let displayTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "عنصر جديد" : title.trimmingCharacters(in: .whitespacesAndNewlines)
        lines.append("# \(displayTitle)")
        lines.append("")
        lines.append("- **النوع:** \(kind.label)")
        if let project = project?.trimmingCharacters(in: .whitespacesAndNewlines), !project.isEmpty {
            lines.append("- **المشروع:** \(project)")
        }
        if let due, kind == .reminder {
            lines.append("- **الموعد:** \(due.musaidiFormatted)")
        }

        if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            lines.append("")
            lines.append("### المحتوى المرتّب")
            lines.append(notes)
        }

        let trimmedTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTranscript.isEmpty {
            lines.append("")
            lines.append("---")
            lines.append("")
            lines.append("### التفريغ الصوتي الأصلي")
            lines.append(trimmedTranscript)
        }
        return lines.joined(separator: "\n")
    }
}

struct ContentSession: Codable {
    var baseline: ItemDraft
    var candidate: ContentEdit?
    var command: String
    var audioFilename: String?
    var history: [String] = []
    var requestedAt: Date = Date()
    var error: String?
}
