import Foundation
import Testing
@testable import QuotaCore

@Suite("Focus Aggregator Truth Table")
struct FocusAggregatorTests {
    private func makeAccount(
        id: String,
        source: DataSourceKind = .ocx,
        provider: ProviderID = .openai,
        kind: AccountKind = .codexPool,
        displayName: String = "acct",
        isActive: Bool = true,
        isPaused: Bool = false,
        needsReauth: Bool = false,
        health: AccountHealth = .healthy,
        remaining: Double? = 0.80,
        isBalance: Bool = false
    ) -> QuotaAccount {
        let windows: [QuotaWindow]
        if isBalance {
            windows = [QuotaWindow(
                id: "bal",
                label: "余额",
                kind: .balance,
                metric: .balance(displayAmount: "$0.00", isZero: true, currency: "USD", amount: 0, grantedAmount: nil)
            )]
        } else if let remaining {
            windows = [QuotaWindow(
                id: "w",
                label: "周",
                kind: .weekly,
                metric: .utilization(usedFraction: 1.0 - remaining)
            )]
        } else {
            windows = []
        }

        return QuotaAccount(
            id: id,
            source: source,
            provider: provider,
            accountKind: kind,
            displayName: displayName,
            isActive: isActive,
            isPaused: isPaused,
            needsReauth: needsReauth,
            health: health,
            quotaUnavailable: windows.isEmpty,
            primaryWindows: windows
        )
    }

    @Test("Color 1: All focused accounts > 20% remaining produces monochrome (.none)")
    func allHealthyAbove20Percent() {
        let ocx = [
            makeAccount(id: "ocx:openai:1", provider: .openai, remaining: 0.90),
            makeAccount(id: "ocx:anthropic:1", provider: .anthropic, remaining: 0.69),
            makeAccount(id: "ocx:deepseek:1", provider: .deepseek, kind: .apiKey, remaining: nil, isBalance: true)
        ]
        let agy = [
            makeAccount(id: "agy:Gemini Models", source: .agy, provider: .antigravity, kind: .modelGroup, displayName: "Gemini", remaining: 0.89),
            makeAccount(id: "agy:Claude and GPT models", source: .agy, provider: .antigravity, kind: .modelGroup, displayName: "Claude 与 GPT", remaining: 0.0)
        ]

        let status = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: ocx),
            agyState: SourceFetchState(value: agy),
            preferences: UserPreferences()
        )
        #expect(status.alertLevel == .none)
        #expect(abs((status.overallRemainingFraction ?? 0) - 0.69) < 1e-9)
        #expect(status.overallBottleneckLabel == "Claude")
        #expect(!status.resolvedPinnedIDs.contains("ocx:deepseek:1"))
        #expect(!status.resolvedPinnedIDs.contains("agy:Claude and GPT models"))
    }

    @Test("Color 2: Focused account in 6%..20% triggers .amber")
    func warningBandAmber() {
        let ocx = [
            makeAccount(id: "ocx:openai:1", provider: .openai, remaining: 0.15)
        ]
        let status = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: ocx),
            agyState: SourceFetchState(value: []),
            preferences: UserPreferences()
        )
        #expect(status.alertLevel == .amber)
        #expect(status.backupHints.isEmpty)
    }

    @Test("Color 3: Active <= 5% with healthy same-provider backup > 5% downgrades to .amber with hint")
    func criticalWithSameProviderBackupMitigatesToAmber() {
        let ocx = [
            makeAccount(id: "ocx:anthropic:active", provider: .anthropic, displayName: "y***4", isActive: true, remaining: 0.03),
            makeAccount(id: "ocx:anthropic:backup", provider: .anthropic, displayName: "b***9", isActive: false, health: .healthy, remaining: 0.72)
        ]
        let status = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: ocx),
            agyState: SourceFetchState(value: []),
            preferences: UserPreferences()
        )
        #expect(status.alertLevel == .amber)
        #expect(status.backupHints == [FocusBackupHint(accountName: "b***9", remainingFraction: 0.72)])
        #expect(status.localizedBackupHints(locale: Locale(identifier: "zh-Hans")) == ["备用可用：b***9 剩 72%"])
        #expect(status.localizedBackupHints(locale: Locale(identifier: "en")) == ["Backup available: b***9 (72% left)"])
    }

    @Test("Color 4: Active <= 5% or abnormal without eligible same-provider backup triggers .red")
    func criticalWithoutSameProviderBackupTriggersRed() {
        let crossProviderOnly = [
            makeAccount(id: "ocx:anthropic2:active", provider: .anthropic2, displayName: "z***7", isActive: true, remaining: 0.04),
            makeAccount(id: "ocx:anthropic:backup", provider: .anthropic, displayName: "b***9", isActive: false, health: .healthy, remaining: 0.80)
        ]
        let status1 = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: crossProviderOnly),
            agyState: SourceFetchState(value: []),
            preferences: UserPreferences()
        )
        #expect(status1.alertLevel == .red)
        #expect(status1.backupHints.isEmpty)

        let ineligibleBackups = [
            makeAccount(id: "ocx:openai:active", provider: .openai, isActive: true, needsReauth: true, remaining: 0.50),
            makeAccount(id: "ocx:openai:b1", provider: .openai, isActive: false, isPaused: true, remaining: 0.80),
            makeAccount(id: "ocx:openai:b2", provider: .openai, isActive: false, needsReauth: true, remaining: 0.80),
            makeAccount(id: "ocx:openai:b3", provider: .openai, isActive: false, remaining: 0.05)
        ]
        let status2 = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: ineligibleBackups),
            agyState: SourceFetchState(value: []),
            preferences: UserPreferences()
        )
        #expect(status2.alertLevel == .red)
    }

    @Test("Custom pins ignore stale IDs and fall back to default pool when empty")
    func customPinsFallbackAndSummaryText() {
        let ocx = [
            makeAccount(id: "ocx:openai:1", provider: .openai, isActive: true, remaining: 0.90),
            makeAccount(id: "ocx:deepseek:1", provider: .deepseek, kind: .apiKey, remaining: nil, isBalance: true)
        ]
        let agy = [
            makeAccount(id: "agy:Gemini Models", source: .agy, provider: .antigravity, kind: .modelGroup, displayName: "Gemini", remaining: 0.89)
        ]
        var prefs = UserPreferences(hasCustomizedPins: true, pinnedAccountIDs: ["ocx:deleted:99", "ocx:deepseek:1"])
        let fallbackStatus = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: ocx),
            agyState: SourceFetchState(value: agy),
            preferences: prefs
        )
        #expect(fallbackStatus.resolvedPinnedIDs == ["ocx:openai:1", "agy:Gemini Models"])

        prefs.displayDirection = .remaining
        let zhTooltip = fallbackStatus.summaryText(direction: .remaining, locale: Locale(identifier: "zh-Hans"))
        #expect(zhTooltip.contains("最低剩余 90%"))
        #expect(zhTooltip.contains("Antigravity 剩余 89%"))
        let enTooltip = fallbackStatus.summaryText(direction: .remaining, locale: Locale(identifier: "en"))
        #expect(enTooltip.contains("Min Remaining 90%"))
        #expect(enTooltip.contains("Antigravity Remaining 89%"))
    }

    @Test("Disabled-only pins fall back, inactive backup pins do not trigger red dot, and duplicate IDs do not crash")
    func disabledOnlyPinsInactiveBackupAndDuplicates() {
        let disabledAccount = QuotaAccount(
            id: "agy:locked",
            source: .agy,
            provider: .antigravity,
            accountKind: .modelGroup,
            displayName: "Locked",
            isActive: true,
            primaryWindows: [
                QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .disabled(reason: "locked"))
            ]
        )
        let activeHealthy = makeAccount(id: "ocx:openai:active", provider: .openai, isActive: true, remaining: 0.85)
        let lowBackup = makeAccount(id: "ocx:openai:backup", provider: .openai, isActive: false, remaining: 0.03)
        let agyGemini = makeAccount(id: "agy:Gemini Models", source: .agy, provider: .antigravity, kind: .modelGroup, displayName: "Gemini", remaining: 0.75)

        let disabledPrefs = UserPreferences(hasCustomizedPins: true, pinnedAccountIDs: ["agy:locked"])
        let disabledStatus = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: [activeHealthy, lowBackup]),
            agyState: SourceFetchState(value: [disabledAccount, agyGemini]),
            preferences: disabledPrefs
        )
        #expect(disabledStatus.resolvedPinnedIDs == ["ocx:openai:active", "agy:Gemini Models"])
        #expect(abs((disabledStatus.agyTrack.remainingFraction ?? 0) - 0.75) < 1e-9)

        let backupPrefs = UserPreferences(hasCustomizedPins: true, pinnedAccountIDs: ["ocx:openai:backup"])
        let backupOnlyStatus = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: [activeHealthy, lowBackup]),
            agyState: SourceFetchState(value: [agyGemini]),
            preferences: backupPrefs
        )
        #expect(backupOnlyStatus.resolvedPinnedIDs == ["ocx:openai:backup"])
        #expect(abs((backupOnlyStatus.ocxTrack.remainingFraction ?? 0) - 0.03) < 1e-9)
        #expect(backupOnlyStatus.alertLevel == .none)

        let activeAbnormalEmpty = makeAccount(id: "ocx:anthropic:broken", provider: .anthropic, isActive: true, needsReauth: true, remaining: nil)
        let abnormalStatus = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: [activeHealthy, activeAbnormalEmpty]),
            agyState: SourceFetchState(value: [agyGemini]),
            preferences: UserPreferences()
        )
        #expect(abnormalStatus.alertLevel == .red)

        let duplicateStatus = FocusAggregator.evaluate(
            ocxState: SourceFetchState(value: [activeHealthy, activeHealthy]),
            agyState: SourceFetchState(value: [agyGemini, agyGemini]),
            preferences: UserPreferences()
        )
        #expect(duplicateStatus.resolvedPinnedIDs == ["ocx:openai:active", "agy:Gemini Models"])
    }

    @Test("Menu bar provider groups pool focused accounts by plan capacity per window and take the tighter window")
    func capacityWeightedRemainingFractionByGroup() {
        let accounts = [
            makeAccount(id: "ocx:openai:a", provider: .openai, remaining: 0.40),
            makeAccount(id: "ocx:openai:b", provider: .openai, remaining: 0.25),
            makeAccount(id: "ocx:openai:unfocused", provider: .openai, remaining: 0.05),
            makeAccount(id: "ocx:anthropic:a", provider: .anthropic, remaining: 0.60),
            makeAccount(id: "ocx:anthropic2:a", provider: .anthropic2, remaining: 0.30),
            makeAccount(id: "ocx:deepseek:a", provider: .deepseek, kind: .apiKey, remaining: nil, isBalance: true),
            makeAccount(id: "agy:Gemini Models", source: .agy, provider: .antigravity, kind: .modelGroup, remaining: 0.70)
        ]
        let focused: Set<String> = ["ocx:openai:a", "ocx:openai:b", "ocx:anthropic:a", "ocx:anthropic2:a", "ocx:deepseek:a", "agy:Gemini Models"]
        let multipliers: [String: Double] = ["ocx:openai:a": 10, "ocx:anthropic:a": 5]

        let byGroup = FocusAggregator.capacityWeightedRemainingFractionByGroup(
            accounts: accounts,
            focusedIDs: focused,
            capacityMultiplier: { multipliers[$0.id] ?? 1 }
        )

        #expect(Set(byGroup.keys) == [.codex, .claude, .antigravity])
        #expect(abs((byGroup[.codex] ?? 0) - (0.40 * 10 + 0.25) / 11) < 1e-9)
        #expect(abs((byGroup[.claude] ?? 0) - (0.60 * 5 + 0.30) / 6) < 1e-9)
        #expect(abs((byGroup[.antigravity] ?? 0) - 0.70) < 1e-9)

        let twoWindows: (String, Double, Double) -> QuotaAccount = { id, fiveHourRemaining, weeklyRemaining in
            QuotaAccount(
                id: id,
                source: .ocx,
                provider: .anthropic,
                accountKind: .oauth,
                displayName: id,
                isActive: true,
                primaryWindows: [
                    QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .utilization(usedFraction: 1 - fiveHourRemaining)),
                    QuotaWindow(id: "wk", label: "周", kind: .weekly, metric: .utilization(usedFraction: 1 - weeklyRemaining))
                ]
            )
        }
        let windowed = FocusAggregator.capacityWeightedRemainingFractionByGroup(
            accounts: [twoWindows("small", 0.9, 0.2), twoWindows("large", 0.1, 0.8)],
            focusedIDs: ["small", "large"],
            capacityMultiplier: { $0.id == "large" ? 3 : 1 }
        )
        #expect(abs((windowed[.claude] ?? 0) - (0.9 + 0.1 * 3) / 4) < 1e-9)
    }

    @Test("Plan identifiers map to official capacity multipliers and unknown plans count once")
    func planCapacityMultipliers() {
        let account: (ProviderID, String?) -> QuotaAccount = { provider, plan in
            QuotaAccount(id: "acct", source: .ocx, provider: provider, accountKind: .oauth, displayName: "acct", plan: plan, isActive: true, primaryWindows: [])
        }
        #expect(PlanCapacity.automaticMultiplier(for: account(.anthropic, "default_claude_ai")) == 1)
        #expect(PlanCapacity.automaticMultiplier(for: account(.anthropic, "max_5x")) == 5)
        #expect(PlanCapacity.automaticMultiplier(for: account(.anthropic2, "default_claude_max_20x")) == 10)
        #expect(PlanCapacity.automaticMultiplier(for: account(.anthropic2, "default_raven")) == 1.25)
        #expect(PlanCapacity.automaticMultiplier(for: account(.openai, "prolite")) == 10)
        #expect(PlanCapacity.automaticMultiplier(for: account(.openai, "plus")) == 1)
        #expect(PlanCapacity.automaticMultiplier(for: account(.openai, "mystery")) == 1)
        #expect(PlanCapacity.automaticMultiplier(for: account(.antigravity, nil)) == 1)
        #expect(PlanCapacity.formatMultiplier(6.25) == "×6.25")
        #expect(PlanCapacity.formatMultiplier(5) == "×5")
    }

    @Test("Capacity-weighted readings track 5h, weekly, bottleneck kind and dual-layer eligibility")
    func capacityWeightedReadingsByGroupDualLayerCases() throws {
        let makeWindowedAccount: (String, ProviderID, [QuotaWindow]) -> QuotaAccount = { id, provider, windows in
            QuotaAccount(
                id: id,
                source: provider == .antigravity ? .agy : .ocx,
                provider: provider,
                accountKind: provider == .antigravity ? .modelGroup : .oauth,
                displayName: id,
                poolKind: provider == .antigravity ? .gemini : nil,
                isActive: true,
                primaryWindows: windows
            )
        }

        let bothWindows = makeWindowedAccount("both", .anthropic, [
            QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .utilization(usedFraction: 0.38)),
            QuotaWindow(id: "wk", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.59))
        ])
        let weeklyOnly = makeWindowedAccount("weekly-only", .openai, [
            QuotaWindow(id: "wk", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.40))
        ])
        let fiveHourOnly = makeWindowedAccount("agy:Gemini Models", .antigravity, [
            QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .utilization(usedFraction: 0.25))
        ])
        let readings1 = FocusAggregator.capacityWeightedReadingsByGroup(
            accounts: [bothWindows, weeklyOnly, fiveHourOnly],
            focusedIDs: [bothWindows.id, weeklyOnly.id, fiveHourOnly.id],
            capacityMultiplier: { _ in 1 }
        )
        let claude1 = try #require(readings1[.claude])
        #expect(abs(claude1.bottleneck - 0.41) < 1e-9)
        #expect(abs((claude1.fiveHour ?? 0) - 0.62) < 1e-9)
        #expect(abs((claude1.weekly ?? 0) - 0.41) < 1e-9)
        #expect(claude1.bottleneckKind == .weekly)
        #expect(claude1.showsDualLayer)

        let codex1 = try #require(readings1[.codex])
        #expect(abs(codex1.bottleneck - 0.60) < 1e-9)
        #expect(codex1.fiveHour == nil)
        #expect(abs((codex1.weekly ?? 0) - 0.60) < 1e-9)
        #expect(codex1.bottleneckKind == .weekly)
        #expect(!codex1.showsDualLayer)

        let gem1 = try #require(readings1[.antigravity])
        #expect(abs(gem1.bottleneck - 0.75) < 1e-9)
        #expect(abs((gem1.fiveHour ?? 0) - 0.75) < 1e-9)
        #expect(gem1.weekly == nil)
        #expect(gem1.bottleneckKind == .fiveHour)
        #expect(!gem1.showsDualLayer)

        let disabledFiveHour = makeWindowedAccount("disabled-5h", .anthropic, [
            QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .disabled(reason: "locked")),
            QuotaWindow(id: "wk", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.50))
        ])
        let tighterMonthly = makeWindowedAccount("tight-monthly", .openai, [
            QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .utilization(usedFraction: 0.20)),
            QuotaWindow(id: "wk", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.40)),
            QuotaWindow(id: "mo", label: "月", kind: .monthly, metric: .utilization(usedFraction: 0.80))
        ])
        let looserMonthly = makeWindowedAccount("agy:Gemini Models", .antigravity, [
            QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .utilization(usedFraction: 0.70)),
            QuotaWindow(id: "wk", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.50)),
            QuotaWindow(id: "mo", label: "月", kind: .monthly, metric: .utilization(usedFraction: 0.10))
        ])
        let readings2 = FocusAggregator.capacityWeightedReadingsByGroup(
            accounts: [disabledFiveHour, tighterMonthly, looserMonthly],
            focusedIDs: [disabledFiveHour.id, tighterMonthly.id, looserMonthly.id],
            capacityMultiplier: { _ in 1 }
        )
        let disabledReading = try #require(readings2[.claude])
        #expect(disabledReading.fiveHour == nil)
        #expect(abs((disabledReading.weekly ?? 0) - 0.50) < 1e-9)
        #expect(disabledReading.bottleneckKind == .weekly)
        #expect(!disabledReading.showsDualLayer)

        let tightMonthlyReading = try #require(readings2[.codex])
        #expect(abs(tightMonthlyReading.bottleneck - 0.20) < 1e-9)
        #expect(abs((tightMonthlyReading.fiveHour ?? 0) - 0.80) < 1e-9)
        #expect(abs((tightMonthlyReading.weekly ?? 0) - 0.60) < 1e-9)
        #expect(tightMonthlyReading.bottleneckKind == .monthly)
        #expect(!tightMonthlyReading.showsDualLayer)

        let looseMonthlyReading = try #require(readings2[.antigravity])
        #expect(abs(looseMonthlyReading.bottleneck - 0.30) < 1e-9)
        #expect(looseMonthlyReading.bottleneckKind == .fiveHour)
        #expect(looseMonthlyReading.showsDualLayer)

        let multiA = makeWindowedAccount("m-a", .anthropic, [
            QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .utilization(usedFraction: 0.10)),
            QuotaWindow(id: "wk", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.80))
        ])
        let multiB = makeWindowedAccount("m-b", .anthropic2, [
            QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .utilization(usedFraction: 0.90)),
            QuotaWindow(id: "wk", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.20))
        ])
        let multiReadings = FocusAggregator.capacityWeightedReadingsByGroup(
            accounts: [multiA, multiB],
            focusedIDs: ["m-a", "m-b"],
            capacityMultiplier: { $0.id == "m-b" ? 3 : 1 }
        )
        let multiClaude = try #require(multiReadings[.claude])
        #expect(abs((multiClaude.fiveHour ?? 0) - (0.90 + 0.10 * 3) / 4) < 1e-9)
        #expect(abs((multiClaude.weekly ?? 0) - (0.20 + 0.80 * 3) / 4) < 1e-9)
        #expect(abs(multiClaude.bottleneck - 0.30) < 1e-9)
        #expect(multiClaude.bottleneckKind == .fiveHour)
        #expect(multiClaude.showsDualLayer)
    }
}
