import Testing
import SwiftUI
import UIKit
import SwiftData
import MusaidiCore
@testable import Musaidi

@Suite @MainActor struct DesignSystemAndThemeTests {

    // MARK: - Theme Color & Contrast Tests

    @Test func testLocaleUsesArabicWithWesternNumerals() {
        let locale = Theme.locale
        #expect(locale.identifier == "ar_SA@numbers=latn")

        // Gregorian calendar format with Latin digits:
        let testDate = Date(timeIntervalSince1970: 1_700_000_000)
        let formatted = Theme.date(testDate)
        #expect(!formatted.isEmpty)

        // Ensure numerals 0-9 appear rather than Eastern Arabic digits
        let asciiDigits = CharacterSet(charactersIn: "0123456789")
        #expect(formatted.unicodeScalars.contains { asciiDigits.contains($0) })
    }

    @Test func testAdaptiveColorLightAndDarkResolution() {
        let lightColor = Color(red: 0.1, green: 0.2, blue: 0.3)
        let darkColor = Color(red: 0.7, green: 0.8, blue: 0.9)
        let adaptive = Color.adaptive(light: lightColor, dark: darkColor)

        // Convert SwiftUI Color to dynamic UIColor to test trait evaluation
        let uiColor = UIColor(adaptive)
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)

        let resolvedLight = uiColor.resolvedColor(with: lightTraits)
        let resolvedDark = uiColor.resolvedColor(with: darkTraits)

        var rL: CGFloat = 0, gL: CGFloat = 0, bL: CGFloat = 0, aL: CGFloat = 0
        var rD: CGFloat = 0, gD: CGFloat = 0, bD: CGFloat = 0, aD: CGFloat = 0
        resolvedLight.getRed(&rL, green: &gL, blue: &bL, alpha: &aL)
        resolvedDark.getRed(&rD, green: &gD, blue: &bD, alpha: &aD)

        #expect(abs(rL - 0.1) < 0.02)
        #expect(abs(rD - 0.7) < 0.02)
    }

    @Test func testHexAdaptiveColorResolution() {
        let adaptiveHex = Color.adaptive(light: 0x146477, dark: 0x79CDDE)
        let uiColor = UIColor(adaptiveHex)

        let lightResolved = uiColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        let darkResolved = uiColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))

        var rL: CGFloat = 0, gL: CGFloat = 0, bL: CGFloat = 0, aL: CGFloat = 0
        var rD: CGFloat = 0, gD: CGFloat = 0, bD: CGFloat = 0, aD: CGFloat = 0
        lightResolved.getRed(&rL, green: &gL, blue: &bL, alpha: &aL)
        darkResolved.getRed(&rD, green: &gD, blue: &bD, alpha: &aD)

        // 0x14 = 20 / 255 ≈ 0.078
        // 0x79 = 121 / 255 ≈ 0.474
        #expect(abs(rL - 0.078) < 0.02)
        #expect(abs(rD - 0.474) < 0.02)
    }

    @Test func testThemeActionAndOnActionContrast() {
        let actionColor = UIColor(Theme.action)
        let onActionColor = UIColor(Theme.onAction)

        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)

        let actionLight = actionColor.resolvedColor(with: lightTraits)
        let onActionLight = onActionColor.resolvedColor(with: lightTraits)
        let actionDark = actionColor.resolvedColor(with: darkTraits)
        let onActionDark = onActionColor.resolvedColor(with: darkTraits)

        // The warm light action uses white, while the peach dark action needs dark ink.
        var whiteL: CGFloat = 0, alphaL: CGFloat = 0
        onActionLight.getWhite(&whiteL, alpha: &alphaL)
        #expect(whiteL >= 0.99)

        // In dark mode: onAction is warm, near-black ink.
        var rOD: CGFloat = 0, gOD: CGFloat = 0, bOD: CGFloat = 0, aOD: CGFloat = 0
        onActionDark.getRed(&rOD, green: &gOD, blue: &bOD, alpha: &aOD)
        #expect(rOD < 0.20 && gOD < 0.20 && bOD < 0.20)
    }

    // MARK: - AppAppearance Enumeration Tests

    @Test func semanticTextHasReadableContrastInBothAppearances() {
        let foregrounds = [Theme.ink, Theme.secondaryInk, Theme.action, Theme.success, Theme.warning, Theme.danger]
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            for foreground in foregrounds {
                for background in [Theme.background, Theme.surface] {
                    #expect(contrast(foreground, background, traits: traits) >= 4.5)
                }
            }
            #expect(contrast(Theme.onAction, Theme.action, traits: traits) >= 4.5)
        }
    }

    private func contrast(_ foreground: Color, _ background: Color, traits: UITraitCollection) -> Double {
        func luminance(_ color: Color) -> Double {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(color).resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
            func linear(_ channel: CGFloat) -> Double {
                let value = Double(channel)
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        let values = [luminance(foreground), luminance(background)].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }

    @Test func testAppAppearanceCasesAndSymbols() {
        let cases = AppAppearance.allCases
        #expect(cases.count == 3)
        #expect(cases.map(\.id) == ["system", "light", "dark"])

        #expect(AppAppearance.system.title == "حسب الجهاز")
        #expect(AppAppearance.light.title == "فاتح")
        #expect(AppAppearance.dark.title == "داكن")

        #expect(AppAppearance.system.symbol == "circle.lefthalf.filled")
        #expect(AppAppearance.light.symbol == "sun.max")
        #expect(AppAppearance.dark.symbol == "moon")

        #expect(AppAppearance.system.colorScheme == nil)
        #expect(AppAppearance.light.colorScheme == .light)
        #expect(AppAppearance.dark.colorScheme == .dark)
    }

    // MARK: - Touch Target & View Modifiers Tests

    @Test func testTouchTargetModifierDefaultsTo44pt() {
        let modifier = MusaidiTouchTargetModifier()
        #expect(modifier.minWidth == 44)
        #expect(modifier.minHeight == 44)

        let customModifier = MusaidiTouchTargetModifier(minWidth: 50, minHeight: 60)
        #expect(customModifier.minWidth == 50)
        #expect(customModifier.minHeight == 60)
    }

    // MARK: - Navigation Indicator & Accessibility Tests (R-01)

    @Test func testItemSummaryInstantiationAndRTLChevronSymbol() throws {
        // 1. Set up an isolated in-memory ModelContainer for SwiftData models
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext

        // 2. Instantiate a realistic SavedItem with title, project, due date, and checklist notes
        let dueDate = Date().addingTimeInterval(3600)
        let draft = ItemDraft(
            transcript: "تسجيل صوتي تجريبي لاختبار واجهة بطاقة العنصر",
            kind: .reminder,
            title: "مراجعة تصميم التطبيق",
            project: "مساعدي",
            due: dueDate,
            notes: "- [ ] فحص اتجاه الأسهم ومطابقة واجهة RTL"
        )
        let item = SavedItem(id: UUID(), draft: draft)
        context.insert(item)
        try context.save()

        // 3. Genuinely instantiate the ItemSummary view
        let summary = ItemSummary(item: item)
        #expect(summary.item.id == item.id)
        #expect(summary.item.title == "مراجعة تصميم التطبيق")
        #expect(summary.item.kind == .reminder)
        #expect(summary.item.project == "مساعدي")
        #expect(summary.item.due == dueDate)

        // 4. Evaluate view hierarchy body and inspect structural tree
        let body = summary.body
        var dumped = ""
        dump(body, to: &dumped)

        // Verify the RTL chevron disclosure indicator is present (R-01: chevron.forward flips automatically in RTL)
        #expect(dumped.contains("chevron.forward"))

        // Verify the item's kind icon is present
        #expect(dumped.contains(item.kind.symbol))

        // Verify accessibility hidden modifier is applied to decorative glyphs
        #expect(dumped.contains("AccessibilityAttachmentModifier"))

        // 5. Verify system asset availability for the directional chevron symbol
        #expect(UIImage(systemName: "chevron.forward") != nil)

        // 6. Verify UIKit hosting and layout cycle execution without crash
        let host = UIHostingController(rootView: summary)
        _ = host.view
        host.view.layoutIfNeeded()
        #expect(host.view.bounds.width >= 0)
    }

    @Test func testItemSummaryCompletedStateAndLayoutVariants() throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext

        let completedDate = Date()
        let draft = ItemDraft(
            transcript: "فكرة مشروع توثيقي",
            kind: .idea,
            title: "توثيق واجهة المستخدم",
            project: nil,
            due: nil,
            notes: nil
        )
        let item = SavedItem(id: UUID(), draft: draft)
        item.completedAt = completedDate
        context.insert(item)
        try context.save()

        let summary = ItemSummary(item: item)
        #expect(summary.item.completedAt == completedDate)
        #expect(summary.item.kind == .idea)

        let body = summary.body
        var dumped = ""
        dump(body, to: &dumped)

        // Even in completed state, the disclosure chevron indicator remains present
        #expect(dumped.contains("chevron.forward"))
        #expect(dumped.contains(item.kind.symbol))

        let host = UIHostingController(rootView: summary)
        _ = host.view
        host.view.layoutIfNeeded()
        #expect(host.view.bounds.width >= 0)
    }

    @Test func floatingTabBarHasFourTabsIncludingSettings() {
        #expect(AppTab.allCases.map(\.title) == ["الآن", "المواعيد", "المكتبة", "الإعدادات"])

        let bar = FloatingTabBar(selection: .constant(.now))
            .environment(\.layoutDirection, .rightToLeft)
        let host = UIHostingController(rootView: bar)
        _ = host.view
        host.view.layoutIfNeeded()
        #expect(host.view.bounds.width >= 0)
    }
}
