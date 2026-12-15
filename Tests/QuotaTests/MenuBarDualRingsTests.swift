import AppKit
import Foundation
import Testing
@testable import Quota
@testable import QuotaCore

@Suite("Menu bar dual rings renderer")
struct MenuBarDualRingsTests {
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
        let remainingText = MenuBarIconRenderer.statusCardText(
            content: remainingContent,
            backupHints: [],
            updatedAt: nil
        )
        #expect(remainingText.contains("AI 额度剩余"))
        #expect(remainingText.contains("Claude：5h 62% · 周 41%"))
        #expect(remainingText.contains("GPT：月 25%"))
        #expect(remainingText.contains("Gemini：—"))
        #expect(remainingText.contains("三家平均：33%"))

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
            updatedAt: nil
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
        let usedText = MenuBarIconRenderer.statusCardText(
            content: usedContent,
            backupHints: [],
            updatedAt: nil
        )
        #expect(usedText.contains("AI 额度已用"))
        #expect(usedText.contains("Claude：5h 38% · 周 59%"))
        #expect(usedText.contains("GPT：月 75%"))
        #expect(usedText.contains("Gemini：—"))
    }

    @Test("accessibilityValue builds per-provider readings for all modes with offline and backup hints")
    func accessibilityValueFormatsProvidersAndHints() {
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
        let remainingAccessibility = MenuBarIconRenderer.accessibilityValue(
            content: remainingContent,
            focus: focus,
            updatedAt: updatedAt,
            now: now
        )
        #expect(remainingAccessibility.contains("Claude 5 小时剩余 62%，每周剩余 41%"))
        #expect(remainingAccessibility.contains("GPT 剩余 41%"))
        #expect(remainingAccessibility.contains("Gemini 无数据"))
        #expect(remainingAccessibility.contains("代理池离线"))
        #expect(remainingAccessibility.contains("Antigravity 离线"))
        #expect(remainingAccessibility.contains("备用可用：b***9 剩 72%"))
        #expect(remainingAccessibility.contains("更新于 2 分钟前"))

        let usedContent = MenuBarContent(
            providerFractions: readings.mapValues { 1 - $0.bottleneck },
            providerReadings: readings,
            averageFraction: 0.59,
            todayTokens: nil,
            alertLevel: .amber,
            direction: .used,
            increaseContrast: true
        )
        let usedAccessibility = MenuBarIconRenderer.accessibilityValue(
            content: usedContent,
            focus: focus,
            updatedAt: nil,
            now: now
        )
        #expect(usedAccessibility.contains("Claude 5 小时已用 38%，每周已用 59%"))
        #expect(usedAccessibility.contains("GPT 已用 59%"))
        #expect(usedAccessibility.contains("Gemini 无数据"))
        #expect(MenuBarIconRenderer.image(for: .dualRings, content: usedContent).size.height <= 22)
    }
}
