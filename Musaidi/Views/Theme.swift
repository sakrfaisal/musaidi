import SwiftUI
import UIKit
import MusaidiCore

extension Color {
    static func adaptive(light: Color, dark: Color) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        func uiColor(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                    green: CGFloat((hex >> 8) & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? uiColor(dark) : uiColor(light)
        })
    }
}

/// Semantic colors shared by every screen; persisted appearance and locale stay unchanged.
enum Theme {
    static let locale = MusaidiDateFormatter.locale
    static let background = Color.adaptive(light: 0xF7F2E9, dark: 0x211D19)
    static let surface = Color.adaptive(light: 0xFFFCF7, dark: 0x2D2722)
    static let ink = Color.adaptive(light: 0x332E28, dark: 0xF0E7D9)
    static let secondaryInk = Color.adaptive(light: 0x74675A, dark: 0xBDB0A1)
    static let border = Color.adaptive(light: 0xD9D0C5, dark: 0x51463C)
    static let action = Color.adaptive(light: 0xB64B28, dark: 0xEF9A71)
    static let onAction = Color.adaptive(light: 0xFFFFFF, dark: 0x211D19)
    static let blue = action // Compatibility for existing views; the semantic role is an accent.
    static let success = Color.adaptive(light: 0x526D3B, dark: 0xB1C894)
    static let warning = Color.adaptive(light: 0x9A482B, dark: 0xF1B18A)
    static let danger = Color.adaptive(light: 0xAF342E, dark: 0xFFAEA0)
    static let cardShadow = Color.clear
    static let rowInsets = EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)

    static func adaptive(light: UInt32, dark: UInt32) -> Color { Color.adaptive(light: light, dark: dark) }
    static func date(_ date: Date) -> String { MusaidiDateFormatter.format(date) }
    static func day(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: Calendar(identifier: .gregorian))
            .weekday(.wide).day().month(.wide))
    }
    static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: Calendar(identifier: .gregorian)).hour().minute())
    }

    static func relativeDate(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        if calendar.isDateInToday(date) { return "اليوم، \(time(date))" }
        if calendar.isDateInTomorrow(date) { return "غداً، \(time(date))" }
        return self.date(date)
    }

    static func preview(_ notes: String?) -> String? {
        guard let notes else { return nil }
        for line in notes.components(separatedBy: .newlines) {
            var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["- [ ] ", "- [x] ", "- [X] ", "• ", "- ", "* "] where text.hasPrefix(prefix) {
                text.removeFirst(prefix.count)
                break
            }
            while text.hasPrefix("#") { text.removeFirst() }
            text = text.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { return text.replacingOccurrences(of: "**", with: "") }
        }
        return nil
    }
}

struct SectionTitle: View {
    let title: String
    var body: some View {
        Text(title).font(.headline).foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EmptyState: View {
    let title: String
    let message: String
    let symbol: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 28, weight: .light)).foregroundStyle(Theme.action)
                .accessibilityHidden(true)
            Text(title).font(.headline).foregroundStyle(Theme.ink)
            Text(message).font(.subheadline).foregroundStyle(Theme.secondaryInk)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 32).padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }
}

struct ItemSummary: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let item: SavedItem
    /// Passed by the surrounding screen; keeping it out of the environment lets the
    /// summary render in isolation (previews and design tests).
    var alertState: ReminderAlertState? = nil
    var showsChevron = true

    private var metadata: String {
        var parts: [String] = []
        if let due = item.due { parts.append(Theme.relativeDate(due)) }
        if let project = item.project { parts.append(project) }
        if item.completedAt != nil { parts.append("مكتمل") }
        if parts.isEmpty, let preview = Theme.preview(item.displayNotes) { parts.append(preview) }
        if parts.isEmpty { parts.append(item.kind.label) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.kind == .reminder && item.alertType == .alarm ? "alarm" : item.kind.symbol)
                .font(.body.weight(.regular)).foregroundStyle(Theme.action)
                .frame(width: 24, height: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                    .strikethrough(item.completedAt != nil)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                Text(metadata).font(.subheadline).foregroundStyle(Theme.secondaryInk)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                if let due = item.due, due < Date(), item.completedAt == nil {
                    Label("متأخر", systemImage: "exclamationmark.clock")
                        .font(.caption.weight(.medium)).foregroundStyle(Theme.warning)
                }
                if let state = alertState, let presentation = state.issuePresentation {
                    Label(presentation.text, systemImage: presentation.symbol)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if showsChevron {
                Image(systemName: "chevron.forward").font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.secondaryInk).padding(.top, 6).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

extension ReminderAlertState {
    /// Short, user-facing note for states that need attention. Scheduled states stay quiet.
    var issuePresentation: (text: String, symbol: String)? {
        switch self {
        case .blocked(.permissionDenied):
            return ("الإشعارات غير مفعّلة", "bell.slash")
        case .blocked(.alarmPermissionDenied):
            return ("إذن المنبّه غير ممنوح", "alarm")
        case .blocked(.alarmPermissionNotDetermined):
            return ("يلزم السماح بالمنبّه", "alarm")
        case .blocked(.capacity):
            return ("حد التنبيهات ممتلئ", "exclamationmark.clock")
        case .blocked(.unsupported):
            return ("المنبّه يتطلب iOS 26", "alarm")
        case .needsRepair:
            return ("التنبيه يحتاج إصلاحًا", "exclamationmark.triangle")
        default:
            return nil
        }
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self { case .system: return "حسب الجهاز"; case .light: return "فاتح"; case .dark: return "داكن" }
    }
    var symbol: String {
        switch self { case .system: return "circle.lefthalf.filled"; case .light: return "sun.max"; case .dark: return "moon" }
    }
    var colorScheme: ColorScheme? {
        switch self { case .system: return nil; case .light: return .light; case .dark: return .dark }
    }
}

struct MusaidiPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(Theme.onAction)
            .padding(.horizontal, 20).padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.action, in: RoundedRectangle(cornerRadius: 16))
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct MusaidiTouchTargetModifier: ViewModifier {
    var minWidth: CGFloat? = 44
    var minHeight: CGFloat? = 44
    func body(content: Content) -> some View {
        content.frame(minWidth: minWidth, minHeight: minHeight).contentShape(Rectangle())
    }
}

struct MusaidiSheetModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea()).tint(Theme.action)
            .toolbarBackground(Theme.background, for: .navigationBar)
    }
}

extension View {
    func musaidiCard() -> some View {
        padding(16).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
    func musaidiTouchTarget(minWidth: CGFloat? = nil, minHeight: CGFloat? = 44) -> some View {
        modifier(MusaidiTouchTargetModifier(minWidth: minWidth, minHeight: minHeight))
    }
    func musaidiTouchTarget(minSize: CGFloat = 44) -> some View {
        modifier(MusaidiTouchTargetModifier(minWidth: minSize, minHeight: minSize))
    }
    func musaidiSheetStyle() -> some View { modifier(MusaidiSheetModifier()) }
}

/// Presentation copy is independent of persisted state raw values.
extension CaptureState {
    var presentationTitle: String {
        switch self {
        case .recording: return "جارٍ التسجيل"
        case .queued: return "بانتظار المعالجة"
        case .processing: return "جارٍ ترتيب المحتوى"
        case .review: return "تحتاج مراجعتك"
        case .rejected: return "تحتاج هذه المحاولة مراجعة"
        case .committing: return "بانتظار إتمام الحفظ"
        case .saved: return "تم الحفظ"
        case .deleting: return "بانتظار إتمام الحذف"
        }
    }
}
