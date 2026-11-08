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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let items: [SavedItem]

    init(items: [SavedItem]) {
        self.items = items
    }

    private var summary: ProductivitySummary {
        ProductivitySummary(items: items)
    }

    private var statsLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
    }

    var body: some View {
        let locale = Theme.locale
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.subheadline)
                    .foregroundStyle(Theme.blue)
                Text("إنجاز اليوم")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Spacer()
                if summary.overdueCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                        Text("\(summary.overdueCount.formatted(.number.locale(locale))) متأخرة")
                            .font(.caption2.weight(.bold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.warning.opacity(0.14), in: Capsule())
                    .foregroundStyle(Theme.warning)
                }
            }

            // Metric Tiles
            statsLayout {
                // Due Today
                HStack(spacing: 10) {
                    Image(systemName: "bell.fill")
                        .foregroundStyle(Theme.blue)
                        .font(.title3)
                        .frame(width: 36, height: 36)
                        .background(Theme.blue.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(summary.dueCount.formatted(.number.locale(locale)))")
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(Theme.ink)
                        Text("تذكيرات اليوم")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 14))

                // Completed Today
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Theme.success)
                        .font(.title3)
                        .frame(width: 36, height: 36)
                        .background(Theme.success.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(summary.completedCount.formatted(.number.locale(locale)))")
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(Theme.ink)
                        Text("أنجزت اليوم")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 14))
            }

            // Next Reminder Glance
            Divider()

            if let next = summary.nextReminder {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.caption)
                        .foregroundStyle(Theme.blue)
                    Text("القادم:")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Text(next.title)
                        .font(.caption)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let due = next.due {
                        Text(formatTime(due))
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("التذكير القادم: \(next.title)، الساعة \(next.due.map(formatTime) ?? "")")
            } else if summary.dueCount == 0 && summary.completedCount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "party.popper.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.success)
                    Text("أنجزت جميع تذكيرات اليوم!")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.success)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "moon.stars")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("لا توجد تذكيرات أخرى مجدولة لليوم")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .musaidiCard()
    }

    private func formatTime(_ date: Date) -> String {
        var style = Date.FormatStyle(locale: Theme.locale, calendar: Calendar(identifier: .gregorian))
        style = style.hour().minute()
        return date.formatted(style)
    }
}
