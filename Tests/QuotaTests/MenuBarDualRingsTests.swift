import AppKit
import Foundation
import Testing
@testable import Quota
@testable import QuotaCore

@Suite("Menu bar dual rings renderer")
struct MenuBarDualRingsTests {
    @Test("No readings, one reading and accounts outside the rings have distinct summaries")
    func summaryPopulation() {
        let extra = QuotaAccount(
            id: "ocx:unknown:test", source: .ocx, provider: .unknown, accountKind: .oauth,
            displayName: "Example", displayNameKind: .vendor, isActive: true, health: .healthy,
            primaryWindows: [QuotaWindow(
                id: "weekly", label: "week", kind: .weekly,
                metric: .utilization(usedFraction: 0.85), resetAt: nil
            )]
        )
        func text(_ values: [VisualProviderGroup: Double], other: [QuotaAccount] = []) -> String {
            MenuBarIconRenderer.statusCardText(
                content: MenuBarContent(
                    providerFractions: values, providerReadings: [:], averageFraction: values.values.first,
                    todayTokens: nil, alertLevel: .none, direction: .remaining
                ),
                backupHints: [], otherAccounts: other, updatedAt: nil, locale: Locale(identifier: "en")
            )
        }
        #expect(text([:]).contains("No quota readings"))
        let single = text([.codex: 0.4])
        #expect(single.contains("GPT Remaining: 40%"))
        #expect(!single.contains("Avg"))
        let outside = text([:], other: [extra])
        #expect(outside.contains("Outside the Rings"))
        #expect(outside.contains("15%"))
        #expect(!outside.contains("No quota readings"))
        #expect(!outside.contains("Avg"))
    }

    @Test("dualRings image size stays within 22pt height for dual and single layer")
    func dualRingsImageSizeAndTitle() {
        let readings: [VisualProviderGroup: GroupQuotaReading] = [
            .claude: GroupQuotaReading(bottleneck: 0.41, fiveHour: 0.62, weekly: 0.41, bottleneckKind: .weekly),
            .codex: GroupQuotaReading(bottleneck: 1.0, fiveHour: 1.0, weekly: 1.0, bottleneckKind: .fiveHour),
            .antigravity: GroupQuotaReading(bottleneck: 0.18, fiveHour: nil, weekly: 0.18, bottleneckKind: .weekly)
        ]
        let content = MenuBarContent(
            providerFractions: readings.mapValues(\.bottleneck),
            providerReadings: readings,
            averageFraction: (0.41 + 1.0 + 0.18) / 3.0,
            todayTokens: 12_500,
            alertLevel: .amber,
            direction: .remaining
        )

        let image = MenuBarIconRenderer.image(for: .dualRings, content: content)
        #expect(image.size.height <= 22)
        #expect(image.size.height > 0)
        #expect(image.size.width > 0)
        #expect(!image.isTemplate)
        #expect(image.tiffRepresentation != nil)
        #expect(MenuBarIconRenderer.title(for: .dualRings, content: content).isEmpty)

        let emptyContent = MenuBarContent(
            providerFractions: [:],
            providerReadings: [:],
            averageFraction: nil,
            todayTokens: nil,
            alertLevel: .none,
            direction: .used
        )
        let emptyImage = MenuBarIconRenderer.image(for: .dualRings, content: emptyContent)
        #expect(emptyImage.size.height <= 22)
        #expect(emptyImage.size.width == image.size.width)
    }

    @Test("statusCardText formats dual-layer, single-layer, missing and used-direction lines")
    func statusCardTextFormatsWindows() {
        let zhLocale = Locale(identifier: "zh-Hans")
        let enLocale = Locale(identifier: "en")
        let readings: [VisualProviderGroup: GroupQuotaReading] = [
            .claude: GroupQuotaReading(bottleneck: 0.41, fiveHour: 0.62, weekly: 0.41, bottleneckKind: .weekly),
            .codex: GroupQuotaReading(bottleneck: 0.25, fiveHour: 0.80, weekly: 0.60, bottleneckKind: .monthly)
        ]
        let remainingContent = MenuBarContent(
            providerFractions: readings.mapValues(\.bottleneck),
            providerReadings: readings,
            averageFraction: 0.33,
            todayTokens: 1000,
            alertLevel: .none,
            direction: .remaining
        )
        let remainingTextZh = MenuBarIconRenderer.statusCardText(
            content: remainingContent,
            backupHints: [],
            updatedAt: nil,
            locale: zhLocale
        )
        #expect(remainingTextZh.contains("AI 额度剩余"))
        #expect(remainingTextZh.contains("Claude：5h 62% · 周 41%"))
        #expect(remainingTextZh.contains("GPT：月 25%"))
        #expect(remainingTextZh.contains("Gemini：—"))
        #expect(remainingTextZh.contains("两家平均：33%"))

        let remainingTextEn = MenuBarIconRenderer.statusCardText(
            content: remainingContent,
            backupHints: [],
            updatedAt: nil,
            locale: enLocale
        )
        #expect(remainingTextEn.contains("AI Quota Remaining"))
        #expect(remainingTextEn.contains("Claude: 5h 62% · Week 41%"))
        #expect(remainingTextEn.contains("GPT: Month 25%"))
        #expect(remainingTextEn.contains("Gemini: —"))
        #expect(remainingTextEn.contains("2-Provider Avg: 33%"))

        let singleWindowReadings: [VisualProviderGroup: GroupQuotaReading] = [
            .claude: GroupQuotaReading(bottleneck: 0.41, fiveHour: nil, weekly: 0.41, bottleneckKind: .weekly),
            .codex: GroupQuotaReading(bottleneck: 0.62, fiveHour: 0.62, weekly: nil, bottleneckKind: .fiveHour),
            .antigravity: GroupQuotaReading(bottleneck: 0.15, fiveHour: nil, weekly: nil, bottleneckKind: .modelScoped)
        ]
        let singleWindowText = MenuBarIconRenderer.statusCardText(
            content: MenuBarContent(
                providerFractions: singleWindowReadings.mapValues(\.bottleneck),
                providerReadings: singleWindowReadings,
                averageFraction: 0.39,
                todayTokens: nil,
                alertLevel: .amber,
                direction: .remaining
            ),
            backupHints: [],
            updatedAt: nil,
            locale: zhLocale
        )
        #expect(singleWindowText.contains("Claude：周 41%"))
        #expect(singleWindowText.contains("GPT：5h 62%"))
        #expect(singleWindowText.contains("Gemini：模型 15%"))

        let usedContent = MenuBarContent(
            providerFractions: readings.mapValues { 1 - $0.bottleneck },
            providerReadings: readings,
            averageFraction: 0.67,
            todayTokens: nil,
            alertLevel: .none,
            direction: .used
        )
        let usedTextZh = MenuBarIconRenderer.statusCardText(
            content: usedContent,
            backupHints: [],
            updatedAt: nil,
            locale: zhLocale
        )
        #expect(usedTextZh.contains("AI 额度已用"))
        #expect(usedTextZh.contains("Claude：5h 38% · 周 59%"))
        #expect(usedTextZh.contains("GPT：月 75%"))
        #expect(usedTextZh.contains("Gemini：—"))

        let usedTextEn = MenuBarIconRenderer.statusCardText(
            content: usedContent,
            backupHints: [],
            updatedAt: nil,
            locale: enLocale
        )
        #expect(usedTextEn.contains("AI Quota Used"))
        #expect(usedTextEn.contains("Claude: 5h 38% · Week 59%"))
        #expect(usedTextEn.contains("GPT: Month 75%"))
        #expect(usedTextEn.contains("Gemini: —"))
    }

    @Test("accessibilityValue builds per-provider readings for all modes with offline and backup hints")
    func accessibilityValueFormatsProvidersAndHints() {
        let zhLocale = Locale(identifier: "zh-Hans")
        let enLocale = Locale(identifier: "en")
        let readings: [VisualProviderGroup: GroupQuotaReading] = [
            .claude: GroupQuotaReading(bottleneck: 0.41, fiveHour: 0.62, weekly: 0.41, bottleneckKind: .weekly),
            .codex: GroupQuotaReading(bottleneck: 0.41, fiveHour: nil, weekly: 0.41, bottleneckKind: .weekly)
        ]
        let focus = FocusStatus(
            resolvedPinnedIDs: [],
            ocxTrack: TrackFocusStatus(
                remainingFraction: 0.10,
                usedFraction: 0.90,
                bottleneckAccountID: nil,
                bottleneckLabel: nil,
                alertLevel: .amber,
                isOffline: true,
                backupHints: [FocusBackupHint(accountName: "b***9", remainingFraction: 0.72)]
            ),
            agyTrack: TrackFocusStatus(
                remainingFraction: nil,
                usedFraction: nil,
                bottleneckAccountID: nil,
                bottleneckLabel: nil,
                alertLevel: .none,
                isOffline: true,
                backupHints: []
            ),
            overallRemainingFraction: 0.10,
            overallUsedFraction: 0.90,
            overallBottleneckLabel: nil,
            alertLevel: .amber,
            backupHints: [FocusBackupHint(accountName: "b***9", remainingFraction: 0.72)]
        )
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let updatedAt = now.addingTimeInterval(-120)

        let remainingContent = MenuBarContent(
            providerFractions: readings.mapValues(\.bottleneck),
            providerReadings: readings,
            averageFraction: 0.41,
            todayTokens: nil,
            alertLevel: .amber,
            direction: .remaining,
            increaseContrast: false
        )
        let remainingAccessibilityZh = MenuBarIconRenderer.accessibilityValue(
            content: remainingContent,
            focus: focus,
            updatedAt: updatedAt,
            now: now,
            locale: zhLocale
        )
        #expect(remainingAccessibilityZh.contains("Claude 5 小时剩余 62%，每周剩余 41%"))
        #expect(remainingAccessibilityZh.contains("GPT 剩余 41%"))
        #expect(remainingAccessibilityZh.contains("Gemini 无数据"))
        #expect(remainingAccessibilityZh.contains("代理池离线"))
        #expect(remainingAccessibilityZh.contains("Antigravity 离线"))
        #expect(remainingAccessibilityZh.contains("备用可用：b***9 剩 72%"))
        #expect(remainingAccessibilityZh.contains("更新于 2 分钟前"))

        let remainingAccessibilityEn = MenuBarIconRenderer.accessibilityValue(
            content: remainingContent,
            focus: focus,
            updatedAt: updatedAt,
            now: now,
            locale: enLocale
        )
        #expect(remainingAccessibilityEn.contains("Claude 5-hour 62% remaining, weekly 41% remaining"))
        #expect(remainingAccessibilityEn.contains("GPT 41% remaining"))
        #expect(remainingAccessibilityEn.contains("Gemini: No Data"))
        #expect(remainingAccessibilityEn.contains("Proxy Pool Offline"))
        #expect(remainingAccessibilityEn.contains("Antigravity Offline"))
        #expect(remainingAccessibilityEn.contains("Backup available: b***9 (72% left)"))
        #expect(remainingAccessibilityEn.contains("Updated 2m ago"))

        let usedContent = MenuBarContent(
            providerFractions: readings.mapValues { 1 - $0.bottleneck },
            providerReadings: readings,
            averageFraction: 0.59,
            todayTokens: nil,
            alertLevel: .amber,
            direction: .used,
            increaseContrast: true
        )
        let usedAccessibilityZh = MenuBarIconRenderer.accessibilityValue(
            content: usedContent,
            focus: focus,
            updatedAt: nil,
            now: now,
            locale: zhLocale
        )
        #expect(usedAccessibilityZh.contains("Claude 5 小时已用 38%，每周已用 59%"))
        #expect(usedAccessibilityZh.contains("GPT 已用 59%"))
        #expect(usedAccessibilityZh.contains("Gemini 无数据"))

        let usedAccessibilityEn = MenuBarIconRenderer.accessibilityValue(
            content: usedContent,
            focus: focus,
            updatedAt: nil,
            now: now,
            locale: enLocale
        )
        #expect(usedAccessibilityEn.contains("Claude 5-hour 38% used, weekly 59% used"))
        #expect(usedAccessibilityEn.contains("GPT 59% used"))
        #expect(usedAccessibilityEn.contains("Gemini: No Data"))
        #expect(MenuBarIconRenderer.image(for: .dualRings, content: usedContent).size.height <= 22)
    }
}
