import Foundation

public struct ExportItem: Codable, Equatable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let kind: ItemKind
    public let title: String
    public let transcript: String
    public let notes: String?
    public let project: String?
    public let due: Date?
    public let completedAt: Date?
    public let alertType: AlertType

    public init(
        id: UUID,
        createdAt: Date,
        kind: ItemKind,
        title: String,
        transcript: String,
        notes: String? = nil,
        project: String? = nil,
        due: Date? = nil,
        completedAt: Date? = nil,
        alertType: AlertType = .notification
    ) {
        self.id = id
        self.createdAt = createdAt
        self.kind = kind
        self.title = title
        self.transcript = transcript
        self.notes = notes
        self.project = project
        self.due = due
        self.completedAt = completedAt
        self.alertType = alertType
    }
}

public struct BackupSnapshot: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let exportedAt: Date
    public let projects: [String]
    public let items: [ExportItem]

    public init(
        schemaVersion: Int = 1,
        exportedAt: Date = Date(),
        projects: [String],
        items: [ExportItem]
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.projects = projects
        self.items = items
    }
}

public enum BackupImportError: Error, LocalizedError, Equatable {
    case fileTooLarge
    case invalidFile
    case unsupportedSchemaVersion(Int)
    case invalidItem(String)
    case busy

    public var errorDescription: String? {
        switch self {
        case .fileTooLarge:
            return "حجم ملف النسخة الاحتياطية يتجاوز الحد المسموح (20 ميجابايت)."
        case .invalidFile:
            return "تعذّرت قراءة ملف النسخة الاحتياطية. تأكد من اختيار ملف JSON صالح من مساعدي."
        case .unsupportedSchemaVersion(let version):
            return "إصدار النسخة الاحتياطية (\(version)) غير مدعوم في هذا الإصدار."
        case .invalidItem(let reason):
            return reason
        case .busy:
            return "لا يمكن استيراد النسخة الاحتياطية أثناء التسجيل أو المعالجة الحالية."
        }
    }
}

public struct BackupImportResult: Equatable, Sendable {
    public let addedProjects: Int
    public let addedItems: Int
    public let skippedItems: Int
    public let scheduledAlerts: Int
    public let failedAlerts: Int

    public init(addedProjects: Int, addedItems: Int, skippedItems: Int, scheduledAlerts: Int, failedAlerts: Int) {
        self.addedProjects = addedProjects
        self.addedItems = addedItems
        self.skippedItems = skippedItems
        self.scheduledAlerts = scheduledAlerts
        self.failedAlerts = failedAlerts
    }
}

public enum BackupExporter {
    public static let maxImportBytes = 20 * 1024 * 1024

    public enum ExportFormat: String, Sendable {
        case json
        case markdown

        var fileExtension: String {
            switch self {
            case .json: return "json"
            case .markdown: return "md"
            }
        }
    }

    public static func encodeJSON(_ snapshot: BackupSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(snapshot)
    }

    public static func decodeJSON(_ data: Data) throws -> BackupSnapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(BackupSnapshot.self, from: data)
    }

    public static func decodeAndValidate(_ data: Data) throws -> BackupSnapshot {
        guard data.count <= maxImportBytes else { throw BackupImportError.fileTooLarge }
        let snapshot: BackupSnapshot
        do {
            snapshot = try decodeJSON(data)
        } catch {
            throw BackupImportError.invalidFile
        }
        guard snapshot.schemaVersion == 1 else {
            throw BackupImportError.unsupportedSchemaVersion(snapshot.schemaVersion)
        }

        var normalizedProjects: [String] = []
        var seenProjects = Set<String>()
        for rawProject in snapshot.projects {
            let project = rawProject.trimmed
            guard !project.isEmpty, project.count <= 100 else {
                throw BackupImportError.invalidItem("اسم مشروع غير صالح داخل النسخة الاحتياطية.")
            }
            if seenProjects.insert(project).inserted {
                normalizedProjects.append(project)
            }
        }

        var normalizedItems: [ExportItem] = []
        normalizedItems.reserveCapacity(snapshot.items.count)
        for item in snapshot.items {
            let title = item.title.trimmed
            guard !title.isEmpty, title.count <= 300 else {
                throw BackupImportError.invalidItem("يحتوي أحد العناصر على عنوان غير صالح.")
            }
            let transcript = item.transcript.trimmed
            guard !transcript.isEmpty, item.transcript.count <= 20_000 else {
                throw BackupImportError.invalidItem("النص الأصلي غير صالح لعنصر «\(title)».")
            }
            let normalizedNotes: String?
            if let rawNotes = item.notes {
                guard rawNotes.count <= 20_000 else {
                    throw BackupImportError.invalidItem("محتوى «\(title)» يتجاوز الحد الأقصى المسموح.")
                }
                let trimmedNotes = rawNotes.trimmed
                normalizedNotes = trimmedNotes.isEmpty ? nil : rawNotes
            } else {
                normalizedNotes = nil
            }
            if item.kind != .reminder, item.due != nil {
                throw BackupImportError.invalidItem("العنصر «\(title)» ليس تذكيرًا ولا يقبل موعدًا.")
            }
            let normalizedProject: String?
            if let rawProject = item.project?.trimmed, !rawProject.isEmpty {
                guard rawProject.count <= 100 else {
                    throw BackupImportError.invalidItem("اسم المشروع غير صالح لعنصر «\(title)».")
                }
                normalizedProject = rawProject
                if seenProjects.insert(rawProject).inserted {
                    normalizedProjects.append(rawProject)
                }
            } else {
                normalizedProject = nil
            }
            normalizedItems.append(
                ExportItem(
                    id: item.id,
                    createdAt: item.createdAt,
                    kind: item.kind,
                    title: title,
                    transcript: item.transcript,
                    notes: normalizedNotes,
                    project: normalizedProject,
                    due: item.kind == .reminder ? item.due : nil,
                    completedAt: item.completedAt,
                    alertType: item.kind == .reminder ? item.alertType : .notification
                )
            )
        }

        return BackupSnapshot(
            schemaVersion: snapshot.schemaVersion,
            exportedAt: snapshot.exportedAt,
            projects: normalizedProjects,
            items: normalizedItems
        )
    }

    public static func renderMarkdown(_ snapshot: BackupSnapshot) -> String {
        var lines: [String] = []
        lines.append("# نسخة احتياطية — مساعدي")
        lines.append("")
        lines.append("- **تاريخ التصدير:** \(MusaidiDateFormatter.format(snapshot.exportedAt))")
        lines.append("- **عدد العناصر:** \(snapshot.items.count.formatted(.number.locale(MusaidiDateFormatter.locale)))")
        lines.append("- **المشاريع:** \(snapshot.projects.isEmpty ? "لا توجد" : snapshot.projects.joined(separator: "، "))")

        if snapshot.items.isEmpty {
            lines.append("")
            lines.append("لا توجد عناصر محفوظة بعد.")
            return lines.joined(separator: "\n")
        }

        let sortedItems = snapshot.items.sorted { $0.createdAt > $1.createdAt }
        for (index, item) in sortedItems.enumerated() {
            lines.append("")
            if index > 0 {
                lines.append("---")
                lines.append("")
            }
            lines.append("## \(item.title)")
            lines.append("")
            let typeLabel = (item.kind == .reminder && item.alertType == .alarm) ? "منبّه" : item.kind.label
            lines.append("- **النوع:** \(typeLabel)")
            if let project = item.project?.trimmingCharacters(in: .whitespacesAndNewlines), !project.isEmpty {
                lines.append("- **المشروع:** \(project)")
            }
            if let due = item.due {
                lines.append("- **الموعد:** \(due.musaidiFormatted)")
            }
            if let completedAt = item.completedAt {
                lines.append("- **الحالة:** مكتمل (\(completedAt.musaidiFormatted))")
            } else if item.kind == .reminder {
                lines.append("- **الحالة:** قيد الانتظار")
            }
            if let notes = item.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                lines.append("")
                lines.append("### المحتوى المرتّب")
                lines.append(notes)
            }
            let trimmedTranscript = item.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedTranscript.isEmpty {
                lines.append("")
                lines.append("### التفريغ الصوتي الأصلي")
                lines.append(trimmedTranscript)
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func suggestedFilename(for format: ExportFormat, date: Date = Date()) -> String {
        let components = MusaidiDateFormatter.calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 2026
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(
            format: "musaidi-backup-%04d-%02d-%02d.%@",
            locale: Locale(identifier: "en_US_POSIX"),
            year,
            month,
            day,
            format.fileExtension
        )
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "00:00" }
        let totalSeconds = Int(seconds.rounded(.down))
        let minutes = totalSeconds / 60
        let remainingSeconds = totalSeconds % 60
        return String(
            format: "%02d:%02d",
            locale: Locale(identifier: "en_US_POSIX"),
            minutes,
            remainingSeconds
        )
    }
}
