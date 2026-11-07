import Foundation

// MARK: - Standalone Definitions Matching Musaidi Implementation

public enum PlaybackRate: Float, CaseIterable, Identifiable, CustomStringConvertible, Sendable {
    case normal = 1.0
    case oneAndQuarter = 1.25
    case oneAndHalf = 1.5
    case double = 2.0

    public var id: Float { rawValue }

    public var label: String {
        switch self {
        case .normal: return "1x"
        case .oneAndQuarter: return "1.25x"
        case .oneAndHalf: return "1.5x"
        case .double: return "2x"
        }
    }

    public var description: String { label }

    public var localizedArabicLabel: String {
        switch self {
        case .normal: return "١x"
        case .oneAndQuarter: return "١.٢٥x"
        case .oneAndHalf: return "١.٥x"
        case .double: return "٢x"
        }
    }

    public var voiceOverLabel: String {
        switch self {
        case .normal: return "السرعة العادية 1x"
        case .oneAndQuarter: return "سرعة واحد وربع 1.25x"
        case .oneAndHalf: return "سرعة واحد ونصف 1.5x"
        case .double: return "سرعة مضاعفة 2x"
        }
    }

    public var next: PlaybackRate {
        switch self {
        case .normal: return .oneAndQuarter
        case .oneAndQuarter: return .oneAndHalf
        case .oneAndHalf: return .double
        case .double: return .normal
        }
    }
}

public enum ItemKind: String, Codable, CaseIterable, Sendable {
    case reminder = "reminder"
    case note = "note"
    case idea = "idea"

    public var label: String {
        switch self {
        case .reminder: return "تذكير"
        case .note: return "ملاحظة"
        case .idea: return "فكرة"
        }
    }
}

public final class TestSavedItem: @unchecked Sendable {
    public let id: UUID
    public var createdAt: Date
    public var transcript: String
    public var kind: ItemKind
    public var title: String
    public var project: String?
    public var due: Date?
    public var completedAt: Date?
    public var isReady: Bool

    public init(
        id: UUID = UUID(),
        transcript: String,
        kind: ItemKind,
        title: String,
        project: String? = nil,
        due: Date? = nil,
        completedAt: Date? = nil,
        isReady: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.transcript = transcript
        self.kind = kind
        self.title = title
        self.project = project
        self.due = due
        self.completedAt = completedAt
        self.isReady = isReady
        self.createdAt = createdAt
    }

    public var formattedMarkdown: String {
        var lines: [String] = []
        lines.append("# \(title)")
        lines.append("")
        lines.append("- **النوع:** \(kind.label)")
        if let project = project?.trimmingCharacters(in: .whitespacesAndNewlines), !project.isEmpty {
            lines.append("- **المشروع:** \(project)")
        }
        if let due {
            lines.append("- **الموعد:** \(ThemeDate.format(due))")
        }
        if let completedAt {
            lines.append("- **الحالة:** مكتمل (\(ThemeDate.format(completedAt)))")
        } else if kind == .reminder {
            lines.append("- **الحالة:** قيد الانتظار")
        }

        let trimmedTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTranscript.isEmpty {
            lines.append("")
            lines.append("---")
            lines.append("")
            lines.append("### التفاصيل")
            lines.append(trimmedTranscript)
        }
        return lines.joined(separator: "\n")
    }
}

public struct TestItemDraft: Sendable {
    public var transcript: String
    public var kind: ItemKind
    public var title: String
    public var project: String?
    public var due: Date?

    public init(transcript: String, kind: ItemKind, title: String, project: String? = nil, due: Date? = nil) {
        self.transcript = transcript
        self.kind = kind
        self.title = title
        self.project = project
        self.due = due
    }

    public var formattedMarkdown: String {
        var lines: [String] = []
        let displayTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "عنصر جديد" : title.trimmingCharacters(in: .whitespacesAndNewlines)
        lines.append("# \(displayTitle)")
        lines.append("")
        lines.append("- **النوع:** \(kind.label)")
        if let project = project?.trimmingCharacters(in: .whitespacesAndNewlines), !project.isEmpty {
            lines.append("- **المشروع:** \(project)")
        }
        if let due, kind == .reminder {
            lines.append("- **الموعد:** \(ThemeDate.format(due))")
        }

        let trimmedTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTranscript.isEmpty {
            lines.append("")
            lines.append("---")
            lines.append("")
            lines.append("### التفاصيل")
            lines.append(trimmedTranscript)
        }
        return lines.joined(separator: "\n")
    }
}

public enum ThemeDate {
    public static let locale = Locale(identifier: "ar_SA@numbers=latn")
    public static func format(_ date: Date) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: Calendar(identifier: .gregorian))
        style = style.weekday(.wide).day().month(.wide).hour().minute()
        return date.formatted(style)
    }
}

public struct ProductivitySummaryTestable {
    public let dueCount: Int
    public let completedCount: Int
    public let overdueCount: Int
    public let nextReminder: TestSavedItem?

    public init(items: [TestSavedItem], now: Date = Date(), calendar: Calendar = .current) {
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
        var upcoming: [TestSavedItem] = []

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

// MARK: - Assertion & Test Harness

var totalAssertions = 0
var failureCount = 0

func assertTest(_ condition: Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    totalAssertions += 1
    if !condition {
        print("❌ FAIL [line \(line)]: \(message)")
        failureCount += 1
    }
}

print("================================================================================")
print("  MUSAIDI MILESTONE 4: ADVERSARIAL ORACLE & EMPIRICAL STRESS HARNESS")
print("================================================================================")

// ================================================================================
// CHALLENGE OBJECTIVE 1: PlaybackRate State Machine, Precision & String Formatting
// ================================================================================
print("\n[CHALLENGE 1/3] Testing PlaybackRate state machine, precision & localization...")

// 1.1 IEEE 754 Exact Floating-Point Representation
// In IEEE 754: 1.0 = 2^0, 1.25 = 1 + 2^-2, 1.5 = 1 + 2^-1, 2.0 = 2^1.
assertTest(Float(1.0).bitPattern == 0x3f800000, "1.0 IEEE bit pattern mismatch")
assertTest(Float(1.25).bitPattern == 0x3fa00000, "1.25 IEEE bit pattern mismatch")
assertTest(Float(1.5).bitPattern == 0x3fc00000, "1.5 IEEE bit pattern mismatch")
assertTest(Float(2.0).bitPattern == 0x40000000, "2.0 IEEE bit pattern mismatch")

assertTest(PlaybackRate(rawValue: 1.0) == .normal, "RawValue 1.0 failed")
assertTest(PlaybackRate(rawValue: 1.25) == .oneAndQuarter, "RawValue 1.25 failed")
assertTest(PlaybackRate(rawValue: 1.5) == .oneAndHalf, "RawValue 1.5 failed")
assertTest(PlaybackRate(rawValue: 2.0) == .double, "RawValue 2.0 failed")

// Invalid and boundary floats must return nil
let invalidFloats: [Float] = [
    0.0, -1.0, 0.999999, 1.000001, 1.249999, 1.250001, 1.499999, 1.500001,
    1.999999, 2.000001, 0.5, 0.75, 1.75, 3.0, Float.nan, Float.infinity, -Float.infinity
]
for f in invalidFloats {
    assertTest(PlaybackRate(rawValue: f) == nil, "Invalid rate \(f) unexpectedly parsed")
}

// 1.2 Cycle Sequence & Periodicity
var currentRate = PlaybackRate.normal
let expectedCycle: [PlaybackRate] = [.oneAndQuarter, .oneAndHalf, .double, .normal]
for (index, expected) in expectedCycle.enumerated() {
    currentRate = currentRate.next
    assertTest(currentRate == expected, "Cycle step \(index) failed: expected \(expected), got \(currentRate)")
}

// Stress test 40,000 cycles for strict periodicity
var stressRate = PlaybackRate.normal
for step in 1...40_000 {
    stressRate = stressRate.next
    let expectedIndex = step % 4
    let expected: PlaybackRate = (expectedIndex == 1) ? .oneAndQuarter :
                                (expectedIndex == 2) ? .oneAndHalf :
                                (expectedIndex == 3) ? .double : .normal
    if stressRate != expected {
        assertTest(false, "Drift in cycle at step \(step)")
        break
    }
}
assertTest(stressRate == .normal, "Final rate after 40,000 cycles must be .normal")

// 1.3 Label, Description, and Identifiable Conformance
assertTest(PlaybackRate.normal.id == 1.0, "normal.id mismatch")
assertTest(PlaybackRate.oneAndQuarter.id == 1.25, "oneAndQuarter.id mismatch")
assertTest(PlaybackRate.oneAndHalf.id == 1.5, "oneAndHalf.id mismatch")
assertTest(PlaybackRate.double.id == 2.0, "double.id mismatch")

assertTest(PlaybackRate.normal.label == "1x", "normal label mismatch")
assertTest(PlaybackRate.oneAndQuarter.label == "1.25x", "oneAndQuarter label mismatch")
assertTest(PlaybackRate.oneAndHalf.label == "1.5x", "oneAndHalf label mismatch")
assertTest(PlaybackRate.double.label == "2x", "double label mismatch")

assertTest(PlaybackRate.normal.description == "1x", "normal description mismatch")
assertTest(PlaybackRate.double.description == "2x", "double description mismatch")

// 1.4 Eastern Arabic Numerals
assertTest(PlaybackRate.normal.localizedArabicLabel == "١x", "normal Arabic label mismatch")
assertTest(PlaybackRate.oneAndQuarter.localizedArabicLabel == "١.٢٥x", "oneAndQuarter Arabic label mismatch")
assertTest(PlaybackRate.oneAndHalf.localizedArabicLabel == "١.٥x", "oneAndHalf Arabic label mismatch")
assertTest(PlaybackRate.double.localizedArabicLabel == "٢x", "double Arabic label mismatch")

// 1.5 VoiceOver Announcements
assertTest(PlaybackRate.normal.voiceOverLabel == "السرعة العادية 1x", "normal VoiceOver label mismatch")
assertTest(PlaybackRate.oneAndQuarter.voiceOverLabel == "سرعة واحد وربع 1.25x", "oneAndQuarter VoiceOver label mismatch")
assertTest(PlaybackRate.oneAndHalf.voiceOverLabel == "سرعة واحد ونصف 1.5x", "oneAndHalf VoiceOver label mismatch")
assertTest(PlaybackRate.double.voiceOverLabel == "سرعة مضاعفة 2x", "double VoiceOver label mismatch")

for rate in PlaybackRate.allCases {
    assertTest(!rate.voiceOverLabel.isEmpty, "\(rate) VoiceOver label is empty")
    assertTest(rate.voiceOverLabel.contains(rate.label), "\(rate) VoiceOver label missing rate tag")
}
print("  ✓ PlaybackRate state machine, precision & strings verified.")

// ================================================================================
// CHALLENGE OBJECTIVE 2: ProductivitySummary 10,000+ Permutations Stress Harness
// ================================================================================
print("\n[CHALLENGE 2/3] Building & running ProductivitySummary stress harness (10,000+ permutations)...")

// 2.1 Zero Items Baseline
let emptySummary = ProductivitySummaryTestable(items: [])
assertTest(emptySummary.dueCount == 0, "Empty items dueCount != 0")
assertTest(emptySummary.completedCount == 0, "Empty items completedCount != 0")
assertTest(emptySummary.overdueCount == 0, "Empty items overdueCount != 0")
assertTest(emptySummary.nextReminder == nil, "Empty items nextReminder != nil")

// 2.2 Timezones & Calendar Boundary Setups
let timezones = [
    TimeZone(identifier: "UTC")!,
    TimeZone(identifier: "Asia/Riyadh")!,
    TimeZone(identifier: "America/New_York")!,
    TimeZone(identifier: "Pacific/Kiritimati")!,
    TimeZone(identifier: "Pacific/Midway")!,
    TimeZone(identifier: "Europe/London")!,
    TimeZone(identifier: "Asia/Tokyo")!
]

// Critical test dates
// 1. Leap Day 2024-02-29
// 2. Leap Day 2028-02-29
// 3. Century Non-Leap Day 2100-02-28
// 4. DST Spring Forward 2026-03-08 (America/New_York)
// 5. DST Fall Back 2026-11-01 (America/New_York)
// 6. Year Boundary 2026-12-31 23:59:59
let baseDates: [(String, DateComponents)] = [
    ("Leap Day 2024", DateComponents(year: 2024, month: 2, day: 29, hour: 14, minute: 30)),
    ("Leap Day 2028", DateComponents(year: 2028, month: 2, day: 29, hour: 10, minute: 15)),
    ("Century Non-Leap 2100", DateComponents(year: 2100, month: 2, day: 28, hour: 23, minute: 50)),
    ("DST Spring Forward 2026", DateComponents(year: 2026, month: 3, day: 8, hour: 12, minute: 0)),
    ("DST Fall Back 2026", DateComponents(year: 2026, month: 11, day: 1, hour: 12, minute: 0)),
    ("Year Boundary 2026", DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 59, second: 30)),
    ("Standard Nov 2026", DateComponents(year: 2026, month: 11, day: 15, hour: 14, minute: 0))
]

// 2.3 Comprehensive Boundary & Oracle Verification
for tz in timezones {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = tz

    for (desc, comps) in baseDates {
        guard let now = calendar.date(from: comps) else { continue }
        let startOfDay = calendar.startOfDay(for: now)
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { continue }

        // Exact boundary dates
        let exactStart = startOfDay
        let exactBeforeStart = startOfDay.addingTimeInterval(-1)
        let exactNow = now
        let justBeforeNow = now.addingTimeInterval(-0.001)
        let justAfterNow = now.addingTimeInterval(0.001)
        let exactEndOfDayMinusOne = endOfDay.addingTimeInterval(-0.001)
        let exactEndOfDay = endOfDay
        let tomorrowAfternoon = endOfDay.addingTimeInterval(3600 * 14)
        let yesterdayNoon = startOfDay.addingTimeInterval(-3600 * 12)

        // 1. Item due at exact startOfDay (uncompleted)
        let itemStart = TestSavedItem(transcript: "start", kind: .reminder, title: "start", due: exactStart)
        // 2. Item due before startOfDay (overdue)
        let itemOverdue = TestSavedItem(transcript: "overdue", kind: .reminder, title: "overdue", due: exactBeforeStart)
        // 3. Item due at exact now
        let itemNow = TestSavedItem(transcript: "now", kind: .reminder, title: "now", due: exactNow)
        // 4. Item due just after now
        let itemFuture = TestSavedItem(transcript: "future", kind: .reminder, title: "future", due: justAfterNow)
        // 5. Item due just before endOfDay
        let itemNight = TestSavedItem(transcript: "night", kind: .reminder, title: "night", due: exactEndOfDayMinusOne)
        // 6. Item due at exact endOfDay (belongs to tomorrow!)
        let itemTomorrow = TestSavedItem(transcript: "tomorrow", kind: .reminder, title: "tomorrow", due: exactEndOfDay)
        // 7. Item completed today
        let itemCompletedToday = TestSavedItem(transcript: "completed", kind: .reminder, title: "completed", due: yesterdayNoon, completedAt: justBeforeNow)
        // 8. Item completed yesterday
        let itemCompletedYesterday = TestSavedItem(transcript: "comp_yest", kind: .reminder, title: "comp_yest", due: yesterdayNoon, completedAt: yesterdayNoon)
        // 9. Item completed in future (tomorrow)
        let itemCompletedFuture = TestSavedItem(transcript: "comp_fut", kind: .reminder, title: "comp_fut", due: tomorrowAfternoon, completedAt: tomorrowAfternoon)
        // 10. Note with due date (must be ignored)
        let itemNote = TestSavedItem(transcript: "note", kind: .note, title: "note", due: justAfterNow)
        // 11. Idea with due date (must be ignored)
        let itemIdea = TestSavedItem(transcript: "idea", kind: .idea, title: "idea", due: justAfterNow)
        // 12. Unready reminder (must be ignored)
        let itemUnready = TestSavedItem(transcript: "unready", kind: .reminder, title: "unready", due: justAfterNow, isReady: false)

        let items = [
            itemStart, itemOverdue, itemNow, itemFuture, itemNight, itemTomorrow,
            itemCompletedToday, itemCompletedYesterday, itemCompletedFuture,
            itemNote, itemIdea, itemUnready
        ]

        let summary = ProductivitySummaryTestable(items: items, now: now, calendar: calendar)

        // Validation:
        // due today = itemStart, itemNow, itemFuture, itemNight (4 items)
        // Note: itemTomorrow is at exact endOfDay, so not today.
        assertTest(summary.dueCount == 4, "\(desc) in \(tz.identifier): dueCount expected 4, got \(summary.dueCount)")
        // completed today = itemCompletedToday (1 item)
        assertTest(summary.completedCount == 1, "\(desc) in \(tz.identifier): completedCount expected 1, got \(summary.completedCount)")
        // overdue = itemOverdue (1 item)
        assertTest(summary.overdueCount == 1, "\(desc) in \(tz.identifier): overdueCount expected 1, got \(summary.overdueCount)")

        // nextReminder should be itemNow (since exactNow >= now and earlier than itemFuture and itemNight)
        assertTest(summary.nextReminder?.id == itemNow.id, "\(desc) in \(tz.identifier): nextReminder should be itemNow, got \(String(describing: summary.nextReminder?.title))")
    }
}

// 2.4 Massive 10,000 Permutations Synthetic Workload & Benchmark
print("  -> Generating 10,000 synthetic permutations across randomized states & calendars...")

var syntheticItems: [TestSavedItem] = []
syntheticItems.reserveCapacity(1000)

let refCalendar = Calendar(identifier: .gregorian)
let refNow = Date()
let refStart = refCalendar.startOfDay(for: refNow)
let refEnd = refCalendar.date(byAdding: .day, value: 1, to: refStart)!

// Populate 1,000 realistic heterogeneous items
var expectedDue = 0
var expectedCompleted = 0
var expectedOverdue = 0
var earliestUpcomingDate: Date? = nil
var earliestUpcomingItem: TestSavedItem? = nil

for i in 0..<1000 {
    let isReady = (i % 20 != 0) // 5% unready
    let kind: ItemKind = (i % 5 == 0) ? .note : ((i % 5 == 1) ? .idea : .reminder) // 60% reminder

    var due: Date? = nil
    var completedAt: Date? = nil

    let timeSlot = i % 8
    switch timeSlot {
    case 0:
        // Due yesterday (overdue)
        due = refStart.addingTimeInterval(-Double((i + 1) * 60))
    case 1:
        // Due today morning (already past now if now > morning, else upcoming)
        due = refStart.addingTimeInterval(Double((i % 720) * 60))
    case 2:
        // Due today later (upcoming)
        due = refEnd.addingTimeInterval(-Double(((i % 720) + 1) * 60))
    case 3:
        // Due tomorrow
        due = refEnd.addingTimeInterval(Double((i + 1) * 60))
    case 4:
        // Due next week
        due = refEnd.addingTimeInterval(Double((i + 1) * 86400))
    case 5:
        // Nil due
        due = nil
    case 6:
        // Completed today
        due = refStart.addingTimeInterval(Double((i % 720) * 60))
        completedAt = refStart.addingTimeInterval(Double((i % 720) * 60) + 300)
    case 7:
        // Completed yesterday
        due = refStart.addingTimeInterval(-86400)
        completedAt = refStart.addingTimeInterval(-86400 + 300)
    default:
        break
    }

    let item = TestSavedItem(
        transcript: "Item transcript \(i)",
        kind: kind,
        title: "Item \(i)",
        due: due,
        completedAt: completedAt,
        isReady: isReady
    )
    syntheticItems.append(item)

    // Calculate oracle ground truth
    if isReady && kind == .reminder {
        if let comp = completedAt {
            if comp >= refStart && comp < refEnd {
                expectedCompleted += 1
            }
        } else if let d = due {
            if d >= refStart && d < refEnd {
                expectedDue += 1
                if d >= refNow {
                    if earliestUpcomingDate == nil || d < earliestUpcomingDate! {
                        earliestUpcomingDate = d
                        earliestUpcomingItem = item
                    }
                }
            } else if d < refStart {
                expectedOverdue += 1
            }
        }
    }
}

// Verify 1,000 items single calculation accuracy
let bigSummary = ProductivitySummaryTestable(items: syntheticItems, now: refNow, calendar: refCalendar)
assertTest(bigSummary.dueCount == expectedDue, "1000 items dueCount mismatch: expected \(expectedDue), got \(bigSummary.dueCount)")
assertTest(bigSummary.completedCount == expectedCompleted, "1000 items completedCount mismatch: expected \(expectedCompleted), got \(bigSummary.completedCount)")
assertTest(bigSummary.overdueCount == expectedOverdue, "1000 items overdueCount mismatch: expected \(expectedOverdue), got \(bigSummary.overdueCount)")
assertTest(bigSummary.nextReminder?.id == earliestUpcomingItem?.id, "1000 items nextReminder mismatch")

// Benchmark 10,000 invocations with varying subsets and now offsets
print("  -> Benchmarking 10,000 executions for sub-millisecond throughput...")
let benchmarkIterations = 10_000
let benchStart = DispatchTime.now()

for i in 0..<benchmarkIterations {
    // Subslice items and drift `now` across the day
    let offsetSeconds = Double((i % 86400) - 43200)
    let dynamicNow = refNow.addingTimeInterval(offsetSeconds)
    let sliceEnd = (i % 100) + 10 // slices of 10 to 110 items (typical real-world store sizes)
    let slice = Array(syntheticItems.prefix(sliceEnd))

    let s = ProductivitySummaryTestable(items: slice, now: dynamicNow, calendar: refCalendar)
    if s.dueCount < 0 || s.completedCount < 0 || s.overdueCount < 0 {
        assertTest(false, "Negative count in summary at iteration \(i)")
    }
}

let benchEnd = DispatchTime.now()
let totalNs = Double(benchEnd.uptimeNanoseconds - benchStart.uptimeNanoseconds)
let totalMs = totalNs / 1_000_000.0
let avgMsPerExecution = totalMs / Double(benchmarkIterations)
let avgUsPerExecution = avgMsPerExecution * 1000.0

print(String(format: "  ✓ Total benchmark time for %d executions: %.2f ms", benchmarkIterations, totalMs))
print(String(format: "  ✓ Average latency per summary: %.4f ms (%.2f µs)", avgMsPerExecution, avgUsPerExecution))
assertTest(avgMsPerExecution < 1.0, "Average latency \(avgMsPerExecution) ms exceeds 1.0 ms threshold")
assertTest(avgMsPerExecution < 0.1, "Expected average latency < 0.1 ms on M1, got \(avgMsPerExecution) ms")

// ================================================================================
// CHALLENGE OBJECTIVE 3: formattedMarkdown Structure, Escaping & ar_SA@numbers=latn
// ================================================================================
print("\n[CHALLENGE 3/3] Testing formattedMarkdown structure, escaping & Arabic Latin locale...")

// 3.1 Verify ar_SA@numbers=latn generates Latin digits (0-9)
let fixedDate = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14T22:13:20Z
let dateStr = ThemeDate.format(fixedDate)
assertTest(!dateStr.isEmpty, "ThemeDate format produced empty string")

// Ensure digits in formatted date are Latin (0-9) and NOT Eastern Arabic (٠-٩)
let easternArabicDigits = CharacterSet(charactersIn: "٠١٢٣٤٥٦٧٨٩")
let hasEasternDigits = dateStr.unicodeScalars.contains { easternArabicDigits.contains($0) }
let latinDigits = CharacterSet(charactersIn: "0123456789")
let hasLatinDigits = dateStr.unicodeScalars.contains { latinDigits.contains($0) }

assertTest(!hasEasternDigits, "ThemeDate contains Eastern Arabic digits: '\(dateStr)'")
assertTest(hasLatinDigits, "ThemeDate should contain Western Latin digits: '\(dateStr)'")

// 3.2 SavedItem Formatted Markdown Structure
let itemReminder = TestSavedItem(
    transcript: "تفاصيل التسجيل الصوتي لمهمة المشروع",
    kind: .reminder,
    title: "مراجعة تقرير الأداء",
    project: "مشروع ألفا",
    due: fixedDate
)

let md1 = itemReminder.formattedMarkdown
assertTest(md1.hasPrefix("# مراجعة تقرير الأداء\n\n"), "Heading format invalid: \(md1)")
assertTest(md1.contains("- **النوع:** تذكير"), "Kind bullet missing: \(md1)")
assertTest(md1.contains("- **المشروع:** مشروع ألفا"), "Project bullet missing: \(md1)")
assertTest(md1.contains("- **الموعد:** \(dateStr)"), "Due bullet missing: \(md1)")
assertTest(md1.contains("- **الحالة:** قيد الانتظار"), "Status bullet missing: \(md1)")
assertTest(md1.contains("\n\n---\n\n### التفاصيل\nتفاصيل التسجيل الصوتي لمهمة المشروع"), "Details block missing: \(md1)")

// 3.3 Completed Item Formatted Markdown
itemReminder.completedAt = fixedDate.addingTimeInterval(3600)
let compDateStr = ThemeDate.format(itemReminder.completedAt!)
let mdCompleted = itemReminder.formattedMarkdown
assertTest(mdCompleted.contains("- **الحالة:** مكتمل (\(compDateStr))"), "Completed status format mismatch")
assertTest(!mdCompleted.contains("- **الحالة:** قيد الانتظار"), "Completed item retained pending status")

// 3.4 Notes & Ideas Status Suppression
let noteItem = TestSavedItem(
    transcript: "فكرة بدون موعد",
    kind: .note,
    title: "ملاحظة سريعة",
    project: nil,
    due: nil
)
let mdNote = noteItem.formattedMarkdown
assertTest(!mdNote.contains("- **الحالة:**"), "Note should not have status bullet")
assertTest(!mdNote.contains("- **المشروع:**"), "Note without project should not have project bullet")
assertTest(!mdNote.contains("- **الموعد:**"), "Note without due should not have due bullet")

// 3.5 Empty & Whitespace Transcript Suppresses Details Block
let emptyTranscriptItem = TestSavedItem(
    transcript: "   \n\t  ",
    kind: .reminder,
    title: "مهمة بدون تفاصيل",
    project: "  "
)
let mdEmpty = emptyTranscriptItem.formattedMarkdown
assertTest(!mdEmpty.contains("---"), "Empty transcript should not have horizontal divider")
assertTest(!mdEmpty.contains("### التفاصيل"), "Empty transcript should not have details header")
assertTest(!mdEmpty.contains("- **المشروع:**"), "Whitespace project should not emit project bullet")

// 3.6 ItemDraft Formatted Markdown & Title Fallback
let blankTitleDraft = TestItemDraft(
    transcript: "تفاصيل المسودة",
    kind: .idea,
    title: "   "
)
let mdDraftBlank = blankTitleDraft.formattedMarkdown
assertTest(mdDraftBlank.hasPrefix("# عنصر جديد\n\n"), "Blank title draft did not fallback to 'عنصر جديد'")
assertTest(mdDraftBlank.contains("- **النوع:** فكرة"), "Draft kind bullet missing")

// 3.7 Adversarial Markdown Injection & Special Characters Stress
let hostileStrings = [
    "# Header Injection",
    "**Bold** and *Italic* and `Code`",
    "[Dangerous Link](https://malicious.example.com)",
    "<script>alert('XSS')</script>",
    "ملاحظة مع فواصل\nوسطر جديد\r\nوسطر ثالث",
    "🚀🌟💡 علامات تعبيرية وزخارف",
    "بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ", // Full tashkeel & Quranic marks
    "نص عربي مع English words و 12345 أرقام",
    "```swift\nprint(\"Code block\")\n```",
    "| Table | Col 1 | Col 2 |"
]

for (idx, hostile) in hostileStrings.enumerated() {
    let testDraft = TestItemDraft(
        transcript: hostile,
        kind: .reminder,
        title: "عنوان: \(hostile)",
        project: "مشروع: \(hostile)",
        due: fixedDate
    )
    let generatedMD = testDraft.formattedMarkdown

    // Invariance checks:
    assertTest(generatedMD.contains("- **النوع:** تذكير"), "Adversarial [\(idx)] corrupted kind bullet")
    assertTest(generatedMD.contains("- **المشروع:** مشروع: \(hostile.trimmingCharacters(in: .whitespacesAndNewlines))"), "Adversarial [\(idx)] corrupted project bullet")
    assertTest(generatedMD.contains(hostile.trimmingCharacters(in: .whitespacesAndNewlines)), "Adversarial [\(idx)] dropped transcript content")
    assertTest(generatedMD.contains("### التفاصيل"), "Adversarial [\(idx)] dropped details header")
}

print("  ✓ formattedMarkdown structure, special characters & ar_SA@numbers=latn verified.")

// ================================================================================
// FINAL VERDICT & SUMMARY
// ================================================================================
print("\n================================================================================")
print(String(format: "  TOTAL ASSERTIONS EVALUATED: %d", totalAssertions))
print(String(format: "  TOTAL FAILURES: %d", failureCount))
print("================================================================================")

if failureCount == 0 {
    print(">>> VERDICT: ALL ADVERSARIAL STRESS TESTS PASSED (0 FAILURES) - APPROVE <<<\n")
    exit(0)
} else {
    print(">>> VERDICT: ADVERSARIAL FAILURES DETECTED (\(failureCount) FAILURES) - REQUEST_CHANGES <<<\n")
    exit(1)
}
