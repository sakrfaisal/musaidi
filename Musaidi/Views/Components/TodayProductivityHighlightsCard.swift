import SwiftUI
import MusaidiCore

struct ProductivitySummary {
    let dueCount: Int
    let completedCount: Int
    let overdueCount: Int
    let nextReminder: SavedItem?

    init(items: [SavedItem], now: Date = Date(), calendar: Calendar = .current) {
        let startOfDay = calendar.startOfDay(for: now)
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else {
            self.dueCount = 0
            self.completedCount = 0
            self.overdueCount = 0
            self.nextReminder = nil
            return
        }

        var due = 0
        var completed = 0
        var overdue = 0
        var upcoming: [SavedItem] = []

        for item in items where item.isReady && item.kind == .reminder {
            if let completedAt = item.completedAt {
                if completedAt >= startOfDay && completedAt < endOfDay {
                    completed += 1
                }
            } else if let dueDate = item.due {
                if dueDate >= startOfDay && dueDate < endOfDay {
                    due += 1
                    if dueDate >= now {
                        upcoming.append(item)
                    }
                } else if dueDate < startOfDay {
                    overdue += 1
                }
            }
        }

        self.dueCount = due
        self.completedCount = completed
        self.overdueCount = overdue
        self.nextReminder = upcoming.sorted(by: { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }).first
    }
}

struct TodayProductivityHighlightsCard: View {
    let items: [SavedItem]
    private var summary: ProductivitySummary { ProductivitySummary(items: items) }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            LabeledContent("تذكيرات اليوم") { Text(summary.dueCount.formatted(.number.locale(Theme.locale))).foregroundStyle(Theme.ink) }
            LabeledContent("أنجزت اليوم") { Text(summary.completedCount.formatted(.number.locale(Theme.locale))).foregroundStyle(Theme.ink) }
            LabeledContent("متأخرة قبل اليوم") { Text(summary.overdueCount.formatted(.number.locale(Theme.locale))).foregroundStyle(Theme.secondaryInk) }
                .foregroundStyle(summary.overdueCount > 0 ? Theme.warning : Theme.secondaryInk)
            if let next = summary.nextReminder {
                Divider()
                Text("القادم اليوم: \(next.title)").font(.subheadline).foregroundStyle(Theme.ink)
                if let due = next.due { Text(Theme.time(due)).font(.caption).foregroundStyle(Theme.secondaryInk) }
            }
        }.font(.subheadline).foregroundStyle(Theme.ink).padding(.vertical, 8)
    }
}
