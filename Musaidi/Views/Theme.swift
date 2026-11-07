import SwiftUI
import UIKit
import MusaidiCore

// MARK: - Dynamic Color Extensions

extension Color {
    /// Returns an adaptive Color that dynamically switches between light and dark appearances.
    static func adaptive(light: Color, dark: Color) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }

    /// Returns an adaptive Color constructed from 24-bit RGB hexadecimal integers.
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        func uiColor(_ hex: UInt32) -> UIColor {
            UIColor(
                red: CGFloat((hex >> 16) & 255) / 255.0,
                green: CGFloat((hex >> 8) & 255) / 255.0,
                blue: CGFloat(hex & 255) / 255.0,
                alpha: 1.0
            )
        }
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? uiColor(dark) : uiColor(light)
        })
    }
}

enum Theme {
    // Arabic language and Gregorian dates, with Western Arabic numerals throughout.
    static let locale = Locale(identifier: "ar_SA@numbers=latn")
    static let ink = Color.adaptive(light: 0x19353E, dark: 0xE5F0F3)
    static let blue = Color.adaptive(light: 0x146477, dark: 0x79CDDE)
    static let background = Color.adaptive(light: 0xF0F5F7, dark: 0x101D24)
    static let surface = Color.adaptive(light: 0xFFFFFF, dark: 0x1B2B34)
    static let border = Color.adaptive(light: 0xD9E5EA, dark: 0x344A57)
    static let success = Color.adaptive(light: 0x23734F, dark: 0x80D6A7)
    static let warning = Color.adaptive(light: 0x985000, dark: 0xFFC06E)

    /// Primary action control color: rich petrol teal in light mode, vibrant neon cyan in dark mode.
    /// Provides WCAG AAA contrast against dark background #101D24.
    static let action = Color.adaptive(
        light: Color(red: 0.08, green: 0.39, blue: 0.47),
        dark: Color(red: 0.30, green: 0.72, blue: 0.81)
    )

    /// Accessible foreground color for text/icons displayed directly on `action` controls.
    /// Light mode: White, Dark mode: Deep charcoal.
    static let onAction = Color.adaptive(
        light: Color.white,
        dark: Color(red: 0.06, green: 0.11, blue: 0.14)
    )

    /// Ambient card elevation shadow token.
    static let cardShadow = Color.adaptive(
        light: Color(red: 0.08, green: 0.20, blue: 0.26).opacity(0.06),
        dark: Color.black.opacity(0.35)
    )

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color.adaptive(light: light, dark: dark)
    }

    static func date(_ date: Date) -> String {
        var style = Date.FormatStyle(locale: Theme.locale, calendar: Calendar(identifier: .gregorian))
        style = style.weekday(.wide).day().month(.wide).hour().minute()
        return date.formatted(style)
    }
}

struct SectionTitle: View {
    let title: String
    var body: some View { Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader).frame(maxWidth: .infinity, alignment: .leading) }
}

struct EmptyState: View {
    let title: String
    let message: String
    let symbol: String
    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message))
            .padding(.vertical, 16)
    }
}

struct ItemSummary: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title3) private var iconBoxSize: CGFloat = 42
    @ScaledMetric(relativeTo: .title3) private var cornerRadius: CGFloat = 13

    let item: SavedItem

    private var summaryLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
    }

    private var metadataSummary: String {
        var parts = [item.kind.label]
        if let project = item.project { parts.append(project) }
        if item.completedAt != nil { parts.append("مكتمل") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        summaryLayout {
            Image(systemName: item.kind.symbol)
                .foregroundStyle(Theme.blue)
                .font(.title3)
                .frame(width: iconBoxSize, height: iconBoxSize)
                .background(Theme.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: cornerRadius))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top) {
                    Text(item.title)
                        .font(.headline)
                        .strikethrough(item.completedAt != nil)
                        .foregroundStyle(Theme.ink)

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.forward")
                        .font(.caption2.bold())
                        .foregroundStyle(Theme.border)
                        .padding(.top, 4)
                        .accessibilityHidden(true)
                }

                if let due = item.due {
                    if due < Date() && item.completedAt == nil {
                        Label("متأخر", systemImage: "exclamationmark.clock").font(.caption)
                    }
                    Text(Theme.date(due))
                        .font(.subheadline)
                        .foregroundStyle(due < Date() && item.completedAt == nil ? Theme.warning : Color.secondary)
                }

                if let notes = item.displayNotes, !notes.isEmpty {
                    let firstLine = notes.components(separatedBy: .newlines).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? ""
                    let cleanLine = firstLine.hasPrefix("- [ ] ") ? String(firstLine.dropFirst(6)) : (firstLine.hasPrefix("- [x] ") ? String(firstLine.dropFirst(6)) : (firstLine.hasPrefix("• ") ? String(firstLine.dropFirst(2)) : firstLine))
                    if !cleanLine.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "checklist")
                                .font(.caption2)
                                .foregroundStyle(Theme.action)
                            Text(cleanLine)
                                .font(.footnote)
                                .foregroundStyle(Theme.ink.opacity(0.75))
                                .lineLimit(2)
                        }
                    }
                }

                Text(metadataSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 5)
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "حسب الجهاز"
        case .light: return "فاتح"
        case .dark: return "داكن"
        }
    }
    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - View Modifiers & Design System Modifiers

struct MusaidiTouchTargetModifier: ViewModifier {
    var minWidth: CGFloat? = 44
    var minHeight: CGFloat? = 44

    func body(content: Content) -> some View {
        content
            .frame(minWidth: minWidth, minHeight: minHeight)
            .contentShape(Rectangle())
    }
}

struct MusaidiSheetModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .tint(Theme.action)
    }
}

extension View {
    /// Applies standard Musaidi card elevation, surface fill, ambient shadow, and border stroke.
    func musaidiCard() -> some View {
        padding(18)
            .background {
                RoundedRectangle(cornerRadius: 22)
                    .fill(Theme.surface)
                    .shadow(color: Theme.cardShadow, radius: 10, x: 0, y: 3)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(Theme.border, lineWidth: 0.5)
            }
    }

    /// Guarantees that interactive elements meet Apple HIG's minimum touch target standards.
    func musaidiTouchTarget(minWidth: CGFloat? = nil, minHeight: CGFloat? = 44) -> some View {
        modifier(MusaidiTouchTargetModifier(minWidth: minWidth, minHeight: minHeight))
    }

    /// Convenience overload for square minimum touch targets (default: 44x44pt).
    func musaidiTouchTarget(minSize: CGFloat = 44) -> some View {
        modifier(MusaidiTouchTargetModifier(minWidth: minSize, minHeight: minSize))
    }

    /// Provides consistent background and styling for modal forms and sheets.
    func musaidiSheetStyle() -> some View {
        modifier(MusaidiSheetModifier())
    }
}
