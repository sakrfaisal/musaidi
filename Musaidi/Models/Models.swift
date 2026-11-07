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

    var kind: ItemKind { ItemKind(rawValue: kindRaw) ?? .note }
    var draft: ItemDraft {
        ItemDraft(transcript: transcript, kind: kind, title: title, project: project, due: due, notes: notes)
    }
    init(id: UUID, draft: ItemDraft, createdAt: Date = Date()) {
        self.id = id; self.createdAt = createdAt; self.transcript = draft.transcript
        self.kindRaw = draft.kind.rawValue; self.title = draft.title; self.project = draft.project
        self.due = draft.due; self.isReady = false; self.notes = draft.notes
    }
    func apply(_ draft: ItemDraft) {
        transcript = draft.transcript; kindRaw = draft.kind.rawValue; title = draft.title
        project = draft.project; due = draft.due; notes = draft.notes
    }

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
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 15 else { return nil }

        // 1. Check for standard bullet points or numbered lines
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var bulletItems: [String] = []
        for line in lines {
            let pattern = #"^(?:[-*•]|\d+[\.\-\)])\s*(.*)"#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(line.startIndex..., in: line)
                if let match = regex.firstMatch(in: line, range: range), match.numberOfRanges >= 2,
                   let contentRange = Range(match.range(at: 1), in: line) {
                    let content = line[contentRange].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !content.isEmpty {
                        bulletItems.append(content)
                    }
                }
            }
        }
        if bulletItems.count >= 2 {
            return bulletItems.map { "- [ ] \($0)" }.joined(separator: "\n")
        }

        // 2. Check for Arabic ordinals: أولاً, ثانياً, ثالثاً, رابعاً, خامساً ...
        let ordinals = [
            #"(?:أولاً|اولا|النقطة الأولى|الشيء الأول)"#,
            #"(?:ثانياً|ثانيا|النقطة الثانية|الشيء الثاني)"#,
            #"(?:ثالثاً|ثالثا|النقطة الثالثة|الشيء الثالث)"#,
            #"(?:رابعاً|رابعا|النقطة الرابعة|الشيء الرابع)"#,
            #"(?:خامساً|خامسا|النقطة الخامسة|الشيء الخامس)"#,
            #"(?:سادساً|سادسا)"#,
            #"(?:سابعاً|سابعا)"#,
            #"(?:ثامناً|ثامنا)"#,
            #"(?:تاسعاً|تاسعا)"#,
            #"(?:عاشراً|عاشرا)"#
        ]

        var found: [(start: Int, end: Int, index: Int)] = []
        let nsText = text as NSString
        for (idx, ordPattern) in ordinals.enumerated() {
            let pattern = #"(?:^|[،.\s])"# + ordPattern + #"[\s:،\-]+"#
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
                if let first = matches.first {
                    found.append((first.range.location, first.range.location + first.range.length, idx))
                }
            }
        }

        if !found.isEmpty {
            found.sort(by: { $0.start < $1.start })
            var points: [String] = []
            for i in 0..<found.count {
                let startPos = found[i].end
                let endPos = (i + 1 < found.count) ? found[i + 1].start : nsText.length
                if endPos > startPos {
                    var segment = nsText.substring(with: NSRange(location: startPos, length: endPos - startPos))
                    segment = segment.trimmingCharacters(in: CharacterSet(charactersIn: " ،.-:\t\n"))
                    let fillerPattern = #"^(?:أنه|انه|إن|ان|وهو|وهي|كمان|برضه|أيضاً|ايضا)\s+"#
                    if let fillerRegex = try? NSRegularExpression(pattern: fillerPattern) {
                        segment = fillerRegex.stringByReplacingMatches(in: segment, range: NSRange(location: 0, length: (segment as NSString).length), withTemplate: "")
                    }
                    segment = segment.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !segment.isEmpty {
                        points.append(segment)
                    }
                }
            }
            if !points.isEmpty {
                return points.map { "- [ ] \($0)" }.joined(separator: "\n")
            }
        }

        // 3. Check for inline digits: 1 - ... 2 - ... or 1: ... 2: ...
        let digitPattern = #"(?:^|[،.\s])(?:[1-9]|[\u0661-\u0669])[\s:،\-]+"#
        if let regex = try? NSRegularExpression(pattern: digitPattern) {
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
            if matches.count >= 2 {
                var points: [String] = []
                for i in 0..<matches.count {
                    let startPos = matches[i].range.location + matches[i].range.length
                    let endPos = (i + 1 < matches.count) ? matches[i + 1].range.location : nsText.length
                    if endPos > startPos {
                        let segment = nsText.substring(with: NSRange(location: startPos, length: endPos - startPos))
                            .trimmingCharacters(in: CharacterSet(charactersIn: " ،.-:\t\n"))
                        if !segment.isEmpty {
                            points.append(segment)
                        }
                    }
                }
                if !points.isEmpty {
                    return points.map { "- [ ] \($0)" }.joined(separator: "\n")
                }
            }
        }

        return nil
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
        lines.append("- **النوع:** \(kind.label)")
        if let project = project?.trimmingCharacters(in: .whitespacesAndNewlines), !project.isEmpty {
            lines.append("- **المشروع:** \(project)")
        }
        if let due {
            lines.append("- **الموعد:** \(Theme.date(due))")
        }
        if let completedAt {
            lines.append("- **الحالة:** مكتمل (\(Theme.date(completedAt)))")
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
            lines.append("- **الموعد:** \(Theme.date(due))")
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
