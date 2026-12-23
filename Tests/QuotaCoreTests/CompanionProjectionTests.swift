import Foundation
import Testing
import QuotaShared
@testable import QuotaCore

@Suite("Companion snapshot projection")
struct CompanionProjectionTests {
    private let utc = TimeZone(identifier: "UTC")!
    private let now = Date(timeIntervalSince1970: 1_797_076_800)

    private func weeklyWindow(remaining: Double, label: String = "周", resetAt: Date? = nil) -> QuotaWindow {
        QuotaWindow(
            id: "weekly-\(label)",
            label: label,
            kind: .weekly,
            metric: .utilization(usedFraction: 1 - remaining),
            resetAt: resetAt
        )
    }

    private func ocxAccount(
        id: String,
        provider: ProviderID,
        displayName: String,
        plan: String?,
        remaining: Double,
        slotTag: String? = nil,
        slotKind: CompanionSlotKind? = nil,
        disambiguator: String? = nil,
        needsReauth: Bool = false,
        extraWindows: [QuotaWindow] = []
    ) -> QuotaAccount {
        QuotaAccount(
            id: id,
            source: .ocx,
            provider: provider,
            accountKind: .oauth,
            displayName: displayName,
            disambiguator: disambiguator,
            slotTag: slotTag,
            slotKind: slotKind,
            plan: plan,
            isActive: true,
            needsReauth: needsReauth,
            health: .healthy,
            primaryWindows: [weeklyWindow(remaining: remaining)] + extraWindows
        )
    }

    private func agyPool(
        id: String,
        displayName: String,
        plan: String?,
        remaining: Double,
        pool: String? = "Gemini",
        poolKind: CompanionPoolKind? = .gemini
    ) -> QuotaAccount {
        QuotaAccount(
            id: id,
            source: .agy,
            provider: .antigravity,
            accountKind: .modelGroup,
            displayName: displayName,
            disambiguator: pool,
            poolKind: poolKind,
            plan: plan,
            isActive: true,
            health: .healthy,
            primaryWindows: [weeklyWindow(remaining: remaining)]
        )
    }

    private func quotaSnapshot() -> CoordinatorSnapshot {
        let ocx = [
            ocxAccount(id: "ocx-claude-max", provider: .anthropic, displayName: "o***e", plan: "default_claude_max_5x", remaining: 0.20, slotTag: nil, slotKind: .slot(1)),
            ocxAccount(id: "ocx-claude-pro", provider: .anthropic, displayName: "k***7", plan: "pro", remaining: 0.80),
            ocxAccount(id: "ocx-gpt-pro", provider: .openai, displayName: "z***1", plan: "pro", remaining: 0.50),
            ocxAccount(id: "ocx-gpt-plus", provider: .openai, displayName: "m***n", plan: "plus", remaining: 1.00)
        ]
        let agy = [
            agyPool(id: "agy:Gemini Models", displayName: "q***z", plan: "Google AI Ultra", remaining: 0.10),
            agyPool(id: "agy:Claude and GPT Models", displayName: "q***z", plan: "Google AI Ultra", remaining: 0.60, pool: nil, poolKind: .claudeAndGPT)
        ]
        let extra = [agyPool(id: "agy-work:Gemini Models", displayName: "w***k", plan: "Google AI Pro", remaining: 0.90)]
        return CoordinatorSnapshot(
            ocxAccounts: SourceFetchState(value: ocx, fetchedAt: now.addingTimeInterval(-30)),
            agyAccounts: SourceFetchState(value: agy, fetchedAt: now.addingTimeInterval(-45)),
            agyExtraAccounts: ["work": SourceFetchState(value: extra, fetchedAt: now.addingTimeInterval(-40))]
        )
    }

    @Test("Brand sections keep the three quota rings unchanged and share one compatible provider group")
    func brandSections() throws {
        let base = quotaSnapshot()
        let rows = ["zai", "deepseek", "qwen", "minimax", "kimi", "xai", "unknown", "cursor", "opencode-go", "opencode-zen", "google", "google-vertex"].enumerated().map { index, id in
            ocxAccount(id: "account-\(index)", provider: ProviderID(rawValue: id), displayName: "d***\(index)", plan: nil, remaining: 0.95)
        }
        let snapshot = CoordinatorSnapshot(
            ocxAccounts: SourceFetchState(value: (base.ocxAccounts.value ?? []) + rows, fetchedAt: now),
            agyAccounts: base.agyAccounts, agyExtraAccounts: base.agyExtraAccounts
        )
        let preferences = UserPreferences()
        let original = CompanionSnapshotProjector.project(snapshot: base, preferences: preferences, now: now, timeZone: utc)
        let current = CompanionSnapshotProjector.project(snapshot: snapshot, preferences: preferences, now: now, timeZone: utc)
        let phone = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(current))
        #expect(phone.rings == original.rings)
        #expect(phone.rings.map(\.family) == CompanionModelFamily.ringFamilies)
        #expect(phone.groups.filter { $0.group == .other }.count == 1)
        let accounts = try #require(phone.groups.first { $0.group == .other }?.accounts)
        let sections = QuotaService.sections(for: accounts, service: \.displayedService)
        #expect(sections.map(\.service.id) == [
            "xai", "cursor", "deepseek", "opencode-go", "opencode-zen", "google", "google-vertex",
            "qwen", "zai", "kimi", "minimax", "other"
        ])
        #expect(sections.allSatisfy { $0.accounts.count == 1 })
    }

    private func dayString(daysAgo: Int) -> String {
        TimestampNormalizer.dayString(from: now.addingTimeInterval(-Double(daysAgo) * 86_400), timeZone: utc)
    }

    private func agyHistory(daysAgo: [Int], model: String = "gemini-4-hydrogen") -> AgyTokenHistorySummary {
        let points = daysAgo.enumerated().map { index, offset in
            let scale = Int64(1) << Int64(index)
            let row = AgyTokenModelRow(
                model: model, steps: Int(scale), nonCachedInputTokens: 1_000 * scale, outputTokens: 100 * scale,
                cacheReadTokens: 4_000 * scale, cacheWriteTokens: 0, thinkingTokens: 0, estimatedCostUsd: 0.5 * Double(scale)
            )
            return AgyTokenDayPoint(
                date: dayString(daysAgo: offset), steps: Int(scale), nonCachedInputTokens: 1_000 * scale, outputTokens: 100 * scale,
                cacheReadTokens: 4_000 * scale, thinkingTokens: 0, estimatedCostUsd: 0.5 * Double(scale), models: [row]
            )
        }
        let steps = points.reduce(0) { $0 + $1.steps }
        let input = points.reduce(Int64(0)) { $0 + $1.nonCachedInputTokens }
        let output = points.reduce(Int64(0)) { $0 + $1.outputTokens }
        let cacheRead = points.reduce(Int64(0)) { $0 + $1.cacheReadTokens }
        let cost = points.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        let totalRow = AgyTokenModelRow(
            model: model, steps: steps, nonCachedInputTokens: input, outputTokens: output,
            cacheReadTokens: cacheRead, cacheWriteTokens: 0, thinkingTokens: 0, estimatedCostUsd: cost
        )
        return AgyTokenHistorySummary(
            totals: AgyTokenTotals(steps: steps, nonCachedInputTokens: input, outputTokens: output, cacheReadTokens: cacheRead, cacheWriteTokens: 0, thinkingTokens: 0, estimatedCostUsd: cost),
            span: DateSpan(start: points.map(\.date).min() ?? "", end: points.map(\.date).max() ?? ""),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [totalRow],
            dailyByDate: points.sorted { $0.date < $1.date }
        )
    }

    private func claudeHistory(day: String) -> ClaudeArchiveSummary {
        let row = ClaudeModelRow(model: "claude-opus-5-5", inputTokens: 300, outputTokens: 700, cacheReadInputTokens: 2_000, cacheCreationInputTokens: 0, estimatedCostUsd: 1.25)
        return ClaudeArchiveSummary(
            version: 3, lastComputedDate: day,
            activitySpan: DateSpan(start: day, end: day),
            tokenSpan: DateSpan(start: day, end: day),
            totalSessions: 1, totalMessages: 4, totalTokensIncludingCache: 3_000,
            nonCachedTokens: 1_000, cacheReadTokens: 2_000, cacheCreationTokens: 0,
            models: [row],
            dailyNonCachedTokens: [ClaudeDailyTokenPoint(date: day, nonCachedTokens: 1_000, tokensByModel: ["claude-opus-5-5": 1_000])],
            dailyUsage: [
                ClaudeDailyUsagePoint(date: day, inputTokens: 300, outputTokens: 700, cacheReadInputTokens: 2_000, cacheCreationInputTokens: 0, estimatedCostUsd: 1.25, models: [row])
            ],
            dailyActivity: [], hourCounts: [:], estimatedCostUsd: 1.25
        )
    }

    private func encodedText(_ data: Data) throws -> String {
        let json = try (data as NSData).decompressed(using: .lzfse) as Data
        return String(decoding: json, as: UTF8.self)
    }

    @Test("Rings reuse the menu bar's capacity weighting and order Claude, GPT, Gemini")
    func ringWeighting() throws {
        let snapshot = quotaSnapshot()
        let preferences = UserPreferences()
        let companion = CompanionSnapshotProjector.project(snapshot: snapshot, preferences: preferences, usageReports: [:], now: now, timeZone: utc)

        #expect(companion.rings.map(\.family) == [.claude, .gpt, .gemini])
        let claude = try #require(companion.rings.first { $0.family == .claude })
        let gpt = try #require(companion.rings.first { $0.family == .gpt })
        let gemini = try #require(companion.rings.first { $0.family == .gemini })
        #expect(abs(claude.remainingFraction - (0.20 * 5 + 0.80) / 6) < 1e-9)
        #expect(abs(gpt.remainingFraction - (0.50 * 20 + 1.00) / 21) < 1e-9)
        #expect(abs(gemini.remainingFraction - (0.10 * 20 + 0.90) / 21) < 1e-9)
        #expect(claude.alertLevel == .none)
        #expect(gemini.alertLevel == .amber)

        let focus = snapshot.focusStatus(preferences: preferences)
        let menuBarFractions = FocusAggregator.capacityWeightedRemainingFractionByGroup(
            accounts: snapshot.allQuotaAccounts,
            focusedIDs: focus.resolvedPinnedIDs,
            capacityMultiplier: { PlanCapacity.effectiveMultiplier(for: $0, overrides: preferences.capacityMultiplierOverrides) }
        )
        #expect(claude.remainingFraction == menuBarFractions[.claude])
        #expect(companion.overallAlertLevel == CompanionAlertLevel(focus.alertLevel))
    }

    @Test("Saved capacity overrides change the ring weighting")
    func ringWeightingHonoursOverrides() throws {
        var preferences = UserPreferences()
        preferences.capacityMultiplierOverrides = ["ocx-claude-max": 1]
        let companion = CompanionSnapshotProjector.project(snapshot: quotaSnapshot(), preferences: preferences, usageReports: [:], now: now, timeZone: utc)
        let claude = try #require(companion.rings.first { $0.family == .claude })
        #expect(abs(claude.remainingFraction - 0.50) < 1e-9)
    }

    @Test("Custom stars limit the rings to starred accounts and mark them")
    func customStars() throws {
        var preferences = UserPreferences()
        preferences.hasCustomizedPins = true
        preferences.pinnedAccountIDs = ["ocx-claude-pro"]
        let companion = CompanionSnapshotProjector.project(snapshot: quotaSnapshot(), preferences: preferences, usageReports: [:], now: now, timeZone: utc)
        #expect(companion.rings.map(\.family) == [.claude])
        #expect(abs((companion.rings.first?.remainingFraction ?? 0) - 0.80) < 1e-9)
        let starredNames = companion.groups.flatMap(\.accounts).filter(\.isStarred).map(\.name)
        #expect(starredNames == ["k***7"])
    }

    @Test("Accounts keep masked names, plan badges and labels, with opaque ids")
    func accountsAreMasked() throws {
        let companion = CompanionSnapshotProjector.project(snapshot: quotaSnapshot(), preferences: UserPreferences(), usageReports: [:], now: now, timeZone: utc)
        #expect(companion.groups.map(\.group) == [.codex, .claude, .antigravity])

        let claudeAccounts = try #require(companion.groups.first { $0.group == .claude }).accounts
        let max = try #require(claudeAccounts.first { $0.name == "o***e" })
        #expect(max.planTitle == "Max 5x")
        #expect(max.planLevel == .middle)
        #expect(max.slotTag == "槽1")
        #expect(max.slotKind == .slot(1))
        #expect(max.isStarred)
        #expect(max.id.count == 16)
        #expect(!max.id.contains("ocx"))
        #expect(max.windows.map(\.label) == ["周"])
        #expect(max.windows.map(\.kind) == [.weekly])
        #expect(max.windows.first?.alertLevel == .amber)

        let antigravity = try #require(companion.groups.first { $0.group == .antigravity }).accounts
        let ultra = try #require(antigravity.first { $0.poolLabel == "Gemini" && $0.name == "q***z" })
        #expect(ultra.poolKind == .gemini)
        let cg = try #require(antigravity.first { $0.poolKind == .claudeAndGPT && $0.name == "q***z" })
        #expect(cg.poolLabel == "Claude 与 GPT")
        #expect(ultra.planTitle == "Ultra")
        #expect(ultra.planLevel == .top)
        #expect(Set(companion.groups.flatMap(\.accounts).map(\.id)).count == 7)
    }

    @Test("Text that would fail codec validation is masked, truncated or dropped")
    func unsafeTextIsDroppedOrMasked() throws {
        let longLabel = String(repeating: "长", count: 70)
        let accounts = [
            ocxAccount(id: "ocx-odd-name", provider: .anthropic, displayName: "team@", plan: "pro", remaining: 0.7, slotTag: longLabel),
            ocxAccount(
                id: "ocx-long-window",
                provider: .openai,
                displayName: "a***b",
                plan: "plus",
                remaining: 0.6,
                needsReauth: true,
                extraWindows: [QuotaWindow(id: "custom-long", label: longLabel, kind: .custom, metric: .utilization(usedFraction: 0.7))]
            )
        ]
        var snapshot = CoordinatorSnapshot(ocxAccounts: SourceFetchState(value: accounts, fetchedAt: now))
        snapshot.sourceAvailability.availability[.agy] = .notInstalled
        let companion = CompanionSnapshotProjector.project(snapshot: snapshot, preferences: UserPreferences(), usageReports: [:], now: now, timeZone: utc)
        let projected = companion.groups.flatMap(\.accounts)

        let odd = try #require(projected.first { $0.planTitle == "Pro" && $0.status == .normal })
        #expect(odd.name == "Pro · " + odd.id.prefix(4))
        #expect(odd.slotTag == nil)
        let reauth = try #require(projected.first { $0.status == .needsReauth })
        #expect(reauth.windows.map(\.label) == ["周"])

        let data = try CompanionSnapshotCodec.encode(companion)
        let text = try encodedText(data)
        for fragment in ["@", "sk-", "****", "/Users/", "ocx-odd-name"] {
            #expect(!text.contains(fragment))
        }
    }

    @Test("Names built from ocx account id prefixes and API account id prefixes never reach the snapshot")
    func ocxIdentifierFallbacksAreReplaced() throws {
        let json = """
        {"accounts": [
          {"provider": "anthropic", "type": "oauth", "id": "acctolive7", "email": "olive@example.com", "plan": "pro", "active": true, "health": "healthy", "quota": {"weeklyPercent": 40}},
          {"provider": "anthropic", "type": "oauth", "id": "acctozzie8", "email": "ozzie@example.net", "plan": "pro", "active": false, "health": "healthy", "quota": {"weeklyPercent": 10}},
          {"provider": "openai", "type": "codex", "id": "slotzero01", "slotKind": "pool", "plan": "plus", "active": true, "quota": {"weeklyPercent": 20}},
          {"provider": "openai", "type": "codex", "id": "slotone002", "slotKind": "pool", "plan": "plus", "active": false, "quota": {"weeklyPercent": 30}},
          {"provider": "deepseek", "type": "api-key", "id": "keyalpha77", "active": true, "quota": {"customWindows":[{"label":"API balance (¥5.00 total)","percent":0}]}},
          {"provider": "deepseek", "type": "api-key", "id": "keybravo88", "active": false, "quota": {"customWindows":[{"label":"API balance (¥0.00 total)","percent":0}]}}
        ]}
        """
        let accounts = try OcxQuotaMapper.map(jsonData: Data(json.utf8))
        #expect(Set(accounts.compactMap(\.disambiguator)) == ["acctol", "acctoz", "slotze", "sloton"])
        let apiNames = Set(accounts.filter { $0.accountKind == .apiKey }.map(\.displayName))
        #expect(apiNames.count == 2)
        #expect(apiNames.allSatisfy { $0.hasPrefix("DeepSeek API #") && !$0.contains("#key") })

        var snapshot = CoordinatorSnapshot(ocxAccounts: SourceFetchState(value: accounts, fetchedAt: now))
        snapshot.sourceAvailability.availability[.agy] = .notInstalled
        let companion = CompanionSnapshotProjector.project(snapshot: snapshot, preferences: UserPreferences(), usageReports: [:], now: now, timeZone: utc)
        let projected = companion.groups.flatMap(\.accounts)
        #expect(projected.count == 6)

        let maskedClaude = projected.filter { $0.name == "o***e" }
        #expect(maskedClaude.count == 2)
        #expect(maskedClaude.allSatisfy { $0.poolLabel == "Pro · " + $0.id.prefix(4) && $0.slotTag == "槽1" && $0.slotKind == .slot(1) })
        let pooledCodex = projected.filter { $0.name == "OpenAI" }
        #expect(pooledCodex.count == 2)
        #expect(pooledCodex.allSatisfy { $0.poolLabel == "Plus · " + $0.id.prefix(4) && $0.slotTag == "池" && $0.slotKind == .pool })
        let apiKeys = projected.filter { $0.name.hasPrefix("DeepSeek API") }
        #expect(apiKeys.count == 2)
        #expect(apiKeys.allSatisfy { $0.name == "DeepSeek API · " + $0.id.prefix(4) && $0.poolLabel == nil })
        #expect(Set(projected.compactMap(\.poolLabel)).count == 4)

        let text = try encodedText(CompanionSnapshotCodec.encode(companion))
        for fragment in ["acctol", "acctoz", "slotze", "sloton", "slotzero01", "#keya", "#keyb", "keyalpha", "keybravo", "@"] {
            #expect(!text.contains(fragment))
        }
    }

    @Test("Names built from local agy account folders never reach the snapshot")
    func agyDirectoryFallbacksAreReplaced() throws {
        let usage = try FixtureLoader.loadData("agy-usage.json")
        let planFile = { (account: String) in
            Data(#"{"account":"\#(account)","plan":"Google AI Ultra","maskedEmail":"q***z","capturedAt":"2026-12-01T00:00:00Z"}"#.utf8)
        }
        let identities = AgyAccountIdentity.resolve(accounts: ["main", "lab42", "studio9"]) { account in
            account == "studio9" ? nil : AgyPlanRecord(jsonData: planFile(account), account: account)
        }
        let primary = AgyQuotaMapper.applying(
            try #require(identities["main"]),
            to: try AgyQuotaMapper.map(jsonData: usage)
        )
        let lab = AgyQuotaMapper.applying(
            try #require(identities["lab42"]),
            to: try AgyQuotaMapper.map(jsonData: usage, extraAccount: AgyExtraAccount(name: "lab42", homeDirectory: "/tmp/quota-synthetic/lab42/home"))
        )
        let studio = AgyQuotaMapper.applying(
            try #require(identities["studio9"]),
            to: try AgyQuotaMapper.map(jsonData: usage, extraAccount: AgyExtraAccount(name: "studio9", homeDirectory: "/tmp/quota-synthetic/studio9/home"))
        )
        #expect(primary.first?.displayName == "q***z · main")
        #expect(lab.first?.displayName == "q***z · lab42")
        #expect(studio.first?.displayName == "studio9")

        var snapshot = CoordinatorSnapshot(
            agyAccounts: SourceFetchState(value: primary, fetchedAt: now),
            agyExtraAccounts: [
                "lab42": SourceFetchState(value: lab, fetchedAt: now),
                "studio9": SourceFetchState(value: studio, fetchedAt: now)
            ]
        )
        snapshot.sourceAvailability.availability[.ocx] = .notInstalled
        let companion = CompanionSnapshotProjector.project(snapshot: snapshot, preferences: UserPreferences(), usageReports: [:], now: now, timeZone: utc)
        let projected = companion.groups.flatMap(\.accounts)
        #expect(projected.count == primary.count + lab.count + studio.count)
        #expect(Set(projected.compactMap(\.poolLabel)) == Set(primary.compactMap { $0.localizedDisambiguator(locale: Locale(identifier: "zh-Hans")) }))
        #expect(Set(projected.compactMap(\.poolKind)) == Set(primary.compactMap(\.poolKind)))

        let maskedNames = Set(projected.map(\.name).filter { $0.hasPrefix("q***z · ") })
        #expect(maskedNames.count == 2)
        let folderNames = Set(projected.map(\.name).filter { $0.hasPrefix("Antigravity · ") })
        #expect(folderNames.count == 1)
        #expect(maskedNames.count + folderNames.count == Set(projected.map(\.name)).count)

        let text = try encodedText(CompanionSnapshotCodec.encode(companion))
        for fragment in ["studio9", "lab42", "· main", "/tmp", "@"] {
            #expect(!text.contains(fragment))
        }
    }

    @Test("Model names longer than the codec limit are truncated")
    func longModelNamesAreTruncated() throws {
        let longName = "Model " + String(repeating: "x", count: 80)
        let row = OverviewBreakdownRow(
            id: "long", key: "long", displayName: longName, subtitle: nil, family: .gpt, logoKey: nil,
            isAmbiguous: false, isUnclassified: false, isFree: false, shareRatio: 1, totalTokens: 10,
            cacheReadTokens: 0, cacheWriteTokens: 0, cacheObservedInputTokens: nil, estimatedCostUsd: .infinity,
            supplementedCostUsd: 0, actualSpendUsd: nil, unpricedTokens: 0, excludedRequests: 0, requests: 1,
            measuredRequests: 1, throughputTokensPerSec: nil, sources: []
        )
        let base = OverviewReport.build(ocx: nil, agy: agyHistory(daysAgo: [0]), range: .today, now: now, timeZone: utc)
        let report = OverviewReport(
            range: .today, sourceFilter: .all, summary: base.summary, coverageBreakdown: base.coverageBreakdown,
            days: base.days, models: [row], providers: [], accounts: [], apps: [], hasLowCoverage: false,
            mayBeTruncated: false, participatingSources: base.participatingSources
        )
        let companion = CompanionSnapshotProjector.project(snapshot: CoordinatorSnapshot(), preferences: UserPreferences(), usageReports: [.today: report], now: now, timeZone: utc)
        let model = try #require(companion.usage(for: .today)?.models.first)
        #expect(model.displayName.count == CompanionSnapshotCodec.maximumTextLength)
        #expect(model.estimatedCostUsd == nil)
        #expect(model.family == .gpt)
    }

    @Test("The Mac publishes model rows past the old cutoff with the same text checks")
    func projectsExtendedModelList() throws {
        let count = 65
        let rows = (0...count).map { index in
            OverviewBreakdownRow(
                id: "m-\(index)", key: "m-\(index)", displayName: index == 33 ? "blocked@example.invalid" : "Model \(index)",
                subtitle: nil, family: .gpt, logoKey: nil, isAmbiguous: false, isUnclassified: false,
                isFree: false, shareRatio: 0, totalTokens: Int64(count - index),
                cacheReadTokens: 0, cacheWriteTokens: 0, cacheObservedInputTokens: nil, estimatedCostUsd: 0.1,
                supplementedCostUsd: 0, actualSpendUsd: nil, unpricedTokens: 0, excludedRequests: 0,
                requests: 1, measuredRequests: 1, throughputTokensPerSec: nil, sources: []
            )
        }
        let base = OverviewReport.build(ocx: nil, agy: agyHistory(daysAgo: [0]), range: .today, now: now, timeZone: utc)
        let report = OverviewReport(
            range: .today, sourceFilter: .all, summary: base.summary, coverageBreakdown: base.coverageBreakdown,
            days: base.days, models: rows, providers: [], accounts: [], apps: [], hasLowCoverage: false,
            mayBeTruncated: false, participatingSources: base.participatingSources
        )
        let result = CompanionSnapshotProjector.project(
            snapshot: CoordinatorSnapshot(), preferences: UserPreferences(),
            usageReports: [.today: report], now: now, timeZone: utc
        )
        let payload = try CompanionSnapshotCodec.encode(result)
        let summary = try #require(CompanionSnapshotCodec.decode(payload).usage(for: .today))
        #expect(summary.models.count == 30)
        #expect(summary.allModels.count == count)
        #expect(summary.allModels.last?.displayName == "Model 65")
        #expect(try !encodedText(payload).contains("blocked@"))
        #expect(CompanionModelRanking(models: summary.allModels).remaining.count == count - 5)
    }

    @Test("Disabled and not-installed sources are left out of quota and usage")
    func disabledSourcesAreOmitted() throws {
        var snapshot = quotaSnapshot()
        snapshot.agyTokenHistory = SourceFetchState(value: agyHistory(daysAgo: [0, 3]), fetchedAt: now)
        snapshot.claudeHistory = SourceFetchState(value: claudeHistory(day: dayString(daysAgo: 0)), fetchedAt: now)
        snapshot.sourceAvailability.availability[.claude] = .notInstalled
        var preferences = UserPreferences()
        preferences.disabledSources = [.agy]

        let companion = CompanionSnapshotProjector.project(snapshot: snapshot, preferences: preferences, now: now, timeZone: utc)
        #expect(!companion.groups.contains { $0.group == .antigravity })
        #expect(!companion.rings.contains { $0.family == .gemini })
        #expect(companion.usage.isEmpty)
        #expect(companion.usageUpdatedAt == nil)

        preferences.disabledSources = [.ocx]
        let withoutOcx = CompanionSnapshotProjector.project(snapshot: snapshot, preferences: preferences, now: now, timeZone: utc)
        #expect(withoutOcx.groups.map(\.group) == [.antigravity])
        #expect(withoutOcx.rings.map(\.family) == [.gemini])
        let today = try #require(withoutOcx.usage(for: .today))
        #expect(today.models.map(\.family) == [.gemini])
        #expect(today.daily.allSatisfy { $0.claudeTokens == 0 })
    }

    @Test("The four usage ranges follow OverviewReport and split days by family")
    func fourUsageRanges() throws {
        var snapshot = CoordinatorSnapshot()
        snapshot.agyTokenHistory = SourceFetchState(value: agyHistory(daysAgo: [0, 3, 20, 100]), fetchedAt: now.addingTimeInterval(-120))
        snapshot.claudeHistory = SourceFetchState(value: claudeHistory(day: dayString(daysAgo: 0)), fetchedAt: now.addingTimeInterval(-60))
        snapshot.sourceAvailability.availability[.ocx] = .notInstalled
        let preferences = UserPreferences()

        let reports = CompanionSnapshotProjector.overviewReports(for: snapshot, preferences: preferences, now: now, timeZone: utc)
        let companion = CompanionSnapshotProjector.project(snapshot: snapshot, preferences: preferences, usageReports: reports, now: now, timeZone: utc)

        #expect(companion.usage.map(\.range) == [.today, .sevenDays, .thirtyDays, .all])
        #expect(companion.usage.map(\.daily.count) == [1, 2, 3, 4])
        #expect(companion.usageUpdatedAt == now.addingTimeInterval(-120))

        for summary in companion.usage {
            let range = try #require(UsageRange(rawValue: summary.range.rawValue))
            let report = try #require(reports[range])
            #expect(summary.totalTokens == report.summary.totalTokens)
            #expect(summary.requests == report.summary.requests)
            #expect(summary.estimatedCostUsd == report.summary.estimatedCostUsd)
            #expect(summary.daily.map(\.date) == report.days.map(\.date))
            #expect(summary.daily.map(\.geminiTokens) == report.days.map { $0.tokensByFamily[.gemini] ?? 0 })
            #expect(summary.models.map(\.displayName) == report.models.map(\.displayName))
        }
        let totals = companion.usage.map(\.totalTokens)
        #expect(totals == totals.sorted())
        #expect(Set(totals).count == 4)

        let today = try #require(companion.usage(for: .today)?.daily.first)
        #expect(today.date == dayString(daysAgo: 0))
        #expect(today.claudeTokens > 0)
        #expect(today.geminiTokens > 0)
        #expect(today.claudeTokens + today.geminiTokens + today.gptTokens + today.otherTokens == today.totalTokens)
        #expect(Set(companion.usage(for: .all)?.models.map(\.family) ?? []) == [.claude, .gemini])
    }

    @Test("Claude aggregate counts stay unknown, mixed counts stay partial, and local counts remain exact")
    func requestEvidenceAndPeriodSourceTotals() throws {
        let day = dayString(daysAgo: 0)
        let claude = claudeHistory(day: day)
        let local = LocalModelHistory(days: [
            day: LocalModelMetrics(requests: 2, inputTokens: 100, outputTokens: 40),
            dayString(daysAgo: 1): LocalModelMetrics(requests: 9, inputTokens: 900)
        ], timeZone: utc)
        func report(_ source: OverviewSourceFilter) -> OverviewReport {
            OverviewReport.build(
                ocx: nil, claude: claude, agy: nil, range: .today,
                sourceFilter: source, now: now, timeZone: utc, localHistory: local
            )
        }
        func companion(_ report: OverviewReport) -> CompanionSnapshot {
            CompanionSnapshotProjector.project(
                snapshot: CoordinatorSnapshot(), preferences: UserPreferences(),
                usageReports: [.today: report], now: now, timeZone: utc
            )
        }
        let archive = report(.claude)
        #expect(archive.requestEvidence == .unavailable)
        #expect(archive.singleHistoryDay == nil)
        let single = OverviewReport.build(ocx: nil, claude: claude, agy: nil, range: .all, now: now, timeZone: utc)
        #expect(single.singleHistoryDay == day)
        #expect(archive.sourceTotals?.first?.requests == nil)
        let archiveUsage = try #require(companion(archive).usage(for: .today))
        #expect(archiveUsage.observedRequests == nil)
        #expect(archiveUsage.requestCountIncomplete == true)
        let combined = report(.all)
        #expect(combined.requestEvidence == .partial)
        let totals = try #require(combined.sourceTotals)
        #expect(totals.map(\.source) == [.claude, .splash])
        #expect(totals.map(\.tokens) == [3_000, 140])
        #expect(totals.compactMap(\.requests) == [2])
        #expect(totals.reduce(Int64(0)) { $0 + $1.tokens } == combined.summary.totalTokens)
        let mixed = companion(combined)
        let received = try #require(mixed.usage(for: .today))
        #expect(received.observedRequests == 2)
        #expect(received.completeRequests == nil)
        #expect(WatchSummary(snapshot: mixed, isExample: false).requests == nil)
        let native = report(.splash)
        #expect(native.requestEvidence == .complete)
        #expect(companion(native).usage(for: .today)?.completeRequests == 2)
        #expect(native.sourceTotals?.first?.cost == 0)
    }

    @Test("A single model can have both observed requests and archive tokens without a complete count")
    func partialModel() throws {
        let report = OverviewReport.build(
            ocx: nil, claude: claudeHistory(day: dayString(daysAgo: 0)),
            agy: agyHistory(daysAgo: [0], model: "claude-opus-5-5"), range: .today, now: now, timeZone: utc
        )
        let row = try #require(report.models.first)
        #expect(report.models.count == 1)
        #expect(row.sources.count == 2)
        #expect(row.requests == 1)
        #expect(row.requestEvidence == .partial)
        let companion = CompanionSnapshotProjector.project(
            snapshot: CoordinatorSnapshot(), preferences: UserPreferences(), usageReports: [.today: report], now: now, timeZone: utc
        )
        let decoded = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(companion))
        let usage = try #require(decoded.usage(for: .today))
        #expect(usage.observedRequests == 1)
        #expect(usage.models.first?.requestCountIncomplete == true)
        #expect(usage.models.first?.completeRequests == nil)
        let watch = WatchSummary(snapshot: decoded, isExample: false)
        #expect(watch.topModels?.first?.requestCountIncomplete == true)
        #expect(watch.topModels?.first?.completeRequests == nil)
        let chart = OverviewChartData.build(from: report, now: now, timeZone: utc)
        #expect(chart.requestSparkline.isEmpty)
        #expect(chart.tokenSparkline.isEmpty)
        #expect(chart.costSparkline.isEmpty)
    }

    @Test("A projected snapshot round-trips through the codec")
    func codecRoundTrip() throws {
        var snapshot = quotaSnapshot()
        snapshot.agyTokenHistory = SourceFetchState(value: agyHistory(daysAgo: [0, 3, 20]), fetchedAt: now)
        snapshot.claudeHistory = SourceFetchState(value: claudeHistory(day: dayString(daysAgo: 3)), fetchedAt: now)
        let companion = CompanionSnapshotProjector.project(
            snapshot: snapshot,
            preferences: UserPreferences(),
            now: now.addingTimeInterval(0.75),
            timeZone: utc
        )
        #expect(companion.generatedAt == now)
        #expect(companion.timeZoneIdentifier == utc.identifier)

        let data = try CompanionSnapshotCodec.encode(companion)
        let decoded = try CompanionSnapshotCodec.decode(data)
        #expect(decoded == companion)
        #expect(decoded.usage.count == 4)
        #expect(decoded.groups.flatMap(\.accounts).count == 7)
    }

    @Test("The payload signature ignores refresh times but tracks content")
    func payloadSignature() throws {
        let snapshot = quotaSnapshot()
        let first = try CompanionPayload(snapshot: CompanionSnapshotProjector.project(snapshot: snapshot, preferences: UserPreferences(), usageReports: [:], now: now, timeZone: utc))
        let later = try CompanionPayload(snapshot: CompanionSnapshotProjector.project(snapshot: snapshot, preferences: UserPreferences(), usageReports: [:], now: now.addingTimeInterval(300), timeZone: utc))
        #expect(first.signature == later.signature)
        #expect(first.data != later.data)

        var changed = snapshot
        changed.ocxAccounts.value = (snapshot.ocxAccounts.value ?? []).map { account in
            account.id == "ocx-gpt-plus" ? ocxAccount(id: account.id, provider: .openai, displayName: "m***n", plan: "plus", remaining: 0.4) : account
        }
        let edited = try CompanionPayload(snapshot: CompanionSnapshotProjector.project(snapshot: changed, preferences: UserPreferences(), usageReports: [:], now: now, timeZone: utc))
        #expect(edited.signature != first.signature)
    }

    @Test("The state fingerprint ignores refresh flags and follows quota changes")
    func stateFingerprint() {
        let snapshot = quotaSnapshot()
        let preferences = UserPreferences()
        let base = CompanionStateFingerprint(snapshot: snapshot, preferences: preferences, now: now, timeZone: utc)

        var refreshing = snapshot
        refreshing.ocxAccounts.isRefreshing = true
        #expect(CompanionStateFingerprint(snapshot: refreshing, preferences: preferences, now: now, timeZone: utc) == base)

        var changed = snapshot
        changed.agyAccounts.value = [agyPool(id: "agy:Gemini Models", displayName: "q***z", plan: "Google AI Ultra", remaining: 0.01)]
        let changedFingerprint = CompanionStateFingerprint(snapshot: changed, preferences: preferences, now: now, timeZone: utc)
        #expect(changedFingerprint != base)
        #expect(changedFingerprint.alertLevel == .red)

        #expect(CompanionStateFingerprint(snapshot: snapshot, preferences: preferences, now: now.addingTimeInterval(86_400), timeZone: utc) != base)
    }

    @Test("usageUpdatedAt takes the oldest timestamp among participating usage sources")
    func usageUpdatedAtUsesOldestParticipatingSource() throws {
        let day = dayString(daysAgo: 0)
        let ocxSummary = UsageSummary(
            requests: 2,
            measuredRequests: 2,
            unreportedRequests: 0,
            inputTokens: 400,
            outputTokens: 100,
            cachedInputTokens: 0,
            cacheCreationInputTokens: 0,
            reasoningOutputTokens: 0,
            totalTokens: 500,
            coverageRatio: 1.0,
            estimatedCostUsd: 0.25
        )
        let ocxDay = UsageDayPoint(
            date: day,
            requests: 2,
            measuredRequests: 2,
            totalTokens: 500,
            estimatedCostUsd: 0.25
        )
        let ocxReportToday = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: now,
            generatedLocalDay: day,
            generatedTimeZoneIdentifier: utc.identifier,
            summary: ocxSummary,
            truncation: UsageTruncationFlags(),
            days: [ocxDay],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let ocxReportAll = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: now,
            generatedLocalDay: day,
            generatedTimeZoneIdentifier: utc.identifier,
            summary: ocxSummary,
            truncation: UsageTruncationFlags(),
            days: [ocxDay],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )

        var snapshot = CoordinatorSnapshot()
        snapshot.ocxUsageToday = SourceFetchState(
            value: ocxReportToday,
            fetchedAt: now.addingTimeInterval(-2400),
            lastError: .daemonOffline(tool: "ocx")
        )
        snapshot.ocxUsageAll = SourceFetchState(value: ocxReportAll, fetchedAt: now.addingTimeInterval(-7200))
        snapshot.agyTokenHistory = SourceFetchState(value: agyHistory(daysAgo: [0]), fetchedAt: now.addingTimeInterval(-1800))
        snapshot.claudeHistory = SourceFetchState(value: claudeHistory(day: day), fetchedAt: now.addingTimeInterval(-30))
        snapshot.codexTokenHistory = SourceFetchState(value: nil, fetchedAt: now.addingTimeInterval(-10_800))

        let preferences = UserPreferences()
        let fullCompanion = CompanionSnapshotProjector.project(
            snapshot: snapshot,
            preferences: preferences,
            now: now,
            timeZone: utc
        )
        #expect(fullCompanion.usageUpdatedAt == now.addingTimeInterval(-7200))

        let widgetReports = CompanionSnapshotProjector.overviewReports(
            for: snapshot,
            preferences: preferences,
            now: now,
            timeZone: utc,
            ranges: [.today, .sevenDays]
        )
        let widgetCompanion = CompanionSnapshotProjector.project(
            snapshot: snapshot,
            preferences: preferences,
            usageReports: widgetReports,
            now: now,
            timeZone: utc
        )
        #expect(widgetCompanion.usageUpdatedAt == now.addingTimeInterval(-2400))
    }

    @Test("The state fingerprint ignores fetch timestamps and durations when data versions do not change")
    func stateFingerprintIgnoresFetchTimestamps() throws {
        let agyJSON = try FixtureLoader.loadData("agy-usage.json")
        let initialAgy = try AgyQuotaMapper.map(jsonData: agyJSON, fetchedAt: now)
        let polledAgy = try AgyQuotaMapper.map(jsonData: agyJSON, fetchedAt: now.addingTimeInterval(30))
        #expect(initialAgy != polledAgy)

        let day = dayString(daysAgo: 0)
        func usageToday(generatedAt: Date, totalTokens: Int64) -> UsageReport {
            UsageReport(
                range: .today,
                surface: .all,
                generatedAt: generatedAt,
                generatedLocalDay: day,
                generatedTimeZoneIdentifier: utc.identifier,
                summary: UsageSummary(
                    requests: 2,
                    measuredRequests: 2,
                    unreportedRequests: 0,
                    inputTokens: totalTokens,
                    outputTokens: 0,
                    cachedInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    reasoningOutputTokens: 0,
                    totalTokens: totalTokens,
                    coverageRatio: 1.0,
                    estimatedCostUsd: 0.25
                ),
                truncation: UsageTruncationFlags(),
                days: [UsageDayPoint(date: day, requests: 2, measuredRequests: 2, totalTokens: totalTokens, estimatedCostUsd: 0.25)],
                models: [],
                providers: [],
                apps: [],
                accounts: []
            )
        }

        let initialUsageToday = usageToday(generatedAt: now, totalTokens: 500)
        let polledUsageToday = usageToday(generatedAt: now.addingTimeInterval(30), totalTokens: 500)
        #expect(initialUsageToday != polledUsageToday)

        var snapshot = CoordinatorSnapshot(
            ocxAccounts: SourceFetchState(value: quotaSnapshot().ocxAccounts.value, fetchedAt: now, lastDurationMs: 120),
            agyAccounts: SourceFetchState(value: initialAgy, fetchedAt: now, lastDurationMs: 250),
            ocxUsageToday: SourceFetchState(value: initialUsageToday, fetchedAt: now, lastDurationMs: 80),
            agyTokenHistory: SourceFetchState(value: agyHistory(daysAgo: [0]), fetchedAt: now, lastDurationMs: 400)
        )
        let preferences = UserPreferences()
        let base = CompanionStateFingerprint(snapshot: snapshot, preferences: preferences, now: now, timeZone: utc)

        snapshot.ocxAccounts.fetchedAt = now.addingTimeInterval(10)
        snapshot.ocxAccounts.lastDurationMs = 95
        snapshot.agyAccounts = SourceFetchState(value: polledAgy, fetchedAt: now.addingTimeInterval(30), lastDurationMs: 180)
        snapshot.ocxUsageToday.value = polledUsageToday
        snapshot.ocxUsageToday.fetchedAt = now.addingTimeInterval(30)
        snapshot.ocxUsageToday.lastDurationMs = 75
        snapshot.agyTokenHistory.value = agyHistory(daysAgo: [0])
        snapshot.agyTokenHistory.fetchedAt = now.addingTimeInterval(30)
        snapshot.agyTokenHistory.lastDurationMs = 310

        #expect(snapshot.ocxUsageToday.valueVersion == 1)
        let afterPoll = CompanionStateFingerprint(
            snapshot: snapshot,
            preferences: preferences,
            now: now.addingTimeInterval(30),
            timeZone: utc
        )
        #expect(afterPoll == base)

        snapshot.ocxUsageToday.value = usageToday(generatedAt: now.addingTimeInterval(60), totalTokens: 750)
        #expect(snapshot.ocxUsageToday.valueVersion == 2)
        let afterUsageDataChange = CompanionStateFingerprint(
            snapshot: snapshot,
            preferences: preferences,
            now: now.addingTimeInterval(60),
            timeZone: utc
        )
        #expect(afterUsageDataChange != base)

        snapshot.agyTokenHistory.value = agyHistory(daysAgo: [0, 1])
        let afterDataChange = CompanionStateFingerprint(
            snapshot: snapshot,
            preferences: preferences,
            now: now.addingTimeInterval(30),
            timeZone: utc
        )
        #expect(afterDataChange != base)
    }

    @Test("Rings populate dual-layer fields only when both 5h and weekly determine the bottleneck")
    func dualLayerRingProjection() throws {
        let fiveHour = { (remaining: Double) -> QuotaWindow in
            QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .utilization(usedFraction: 1 - remaining))
        }
        let monthly = { (remaining: Double) -> QuotaWindow in
            QuotaWindow(id: "mo", label: "月", kind: .monthly, metric: .utilization(usedFraction: 1 - remaining))
        }
        let claude = ocxAccount(
            id: "ocx-claude-dual",
            provider: .anthropic,
            displayName: "c***1",
            plan: "pro",
            remaining: 0.41,
            extraWindows: [fiveHour(0.62)]
        )
        let gptTightMonthly = ocxAccount(
            id: "ocx-gpt-monthly",
            provider: .openai,
            displayName: "g***1",
            plan: "plus",
            remaining: 0.50,
            extraWindows: [fiveHour(0.75), monthly(0.20)]
        )
        let geminiDisabled5h = QuotaAccount(
            id: "agy:Gemini Models",
            source: .agy,
            provider: .antigravity,
            accountKind: .modelGroup,
            displayName: "q***z",
            disambiguator: "Gemini",
            plan: "Google AI Pro",
            isActive: true,
            health: .healthy,
            primaryWindows: [
                QuotaWindow(id: "5h", label: "5h", kind: .fiveHour, metric: .disabled(reason: "locked")),
                weeklyWindow(remaining: 0.55)
            ]
        )

        let snapshot = CoordinatorSnapshot(
            ocxAccounts: SourceFetchState(value: [claude, gptTightMonthly], fetchedAt: now),
            agyAccounts: SourceFetchState(value: [geminiDisabled5h], fetchedAt: now)
        )
        let companion = CompanionSnapshotProjector.project(
            snapshot: snapshot,
            preferences: UserPreferences(),
            usageReports: [:],
            now: now,
            timeZone: utc
        )

        let claudeRing = try #require(companion.rings.first { $0.family == .claude })
        #expect(abs(claudeRing.remainingFraction - 0.41) < 1e-9)
        #expect(abs((claudeRing.fiveHourRemaining ?? -1) - 0.62) < 1e-9)
        #expect(abs((claudeRing.weeklyRemaining ?? -1) - 0.41) < 1e-9)

        let gptRing = try #require(companion.rings.first { $0.family == .gpt })
        #expect(abs(gptRing.remainingFraction - 0.20) < 1e-9)
        #expect(gptRing.fiveHourRemaining == nil)
        #expect(gptRing.weeklyRemaining == nil)

        let geminiRing = try #require(companion.rings.first { $0.family == .gemini })
        #expect(abs(geminiRing.remainingFraction - 0.55) < 1e-9)
        #expect(geminiRing.fiveHourRemaining == nil)
        #expect(geminiRing.weeklyRemaining == nil)
    }

    @Test("Round 4 M2/M3: Projection carries generated window metadata, daily kind, unclassified account and model flags")
    func projectsGeneratedWindowsDailyKindAndUnclassifiedSemantics() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let utc = TimeZone(secondsFromGMT: 0)!
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")

        let unknownAccount = QuotaAccount(
            id: "ocx:unknown:acc1",
            source: .ocx,
            provider: .unknown,
            accountKind: .oauth,
            displayName: "Unclassified",
            displayNameKind: .vendor,
            isActive: true,
            health: .healthy,
            primaryWindows: [
                QuotaWindow(id: "d1", label: "daily", kind: .daily, metric: .utilization(usedFraction: 0.1)),
                QuotaWindow(id: "c1", label: "custom-1", kind: .custom, fallbackKind: .custom, fallbackIndex: 1, metric: .utilization(usedFraction: 0.2)),
                QuotaWindow(id: "s2", label: "subwindow-2", kind: .modelScoped, fallbackKind: .subwindow, fallbackIndex: 2, metric: .utilization(usedFraction: 0.3)),
                QuotaWindow(id: "w3", label: "window-3", kind: .custom, fallbackKind: .window, fallbackIndex: 3, metric: .utilization(usedFraction: 0.4)),
                QuotaWindow(id: "u1", label: "Turbo Pool", kind: .custom, metric: .utilization(usedFraction: 0.5))
            ]
        )

        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        dayFormatter.timeZone = utc
        let todayString = dayFormatter.string(from: now)

        let ocxToday = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: now,
            generatedLocalDay: todayString,
            generatedTimeZoneIdentifier: utc.identifier,
            summary: UsageSummary(
                requests: 1,
                measuredRequests: 1,
                unreportedRequests: 0,
                inputTokens: 500,
                outputTokens: 500,
                cachedInputTokens: 0,
                cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0,
                totalTokens: 1_000,
                coverageRatio: 1.0,
                estimatedCostUsd: 0.01
            ),
            truncation: UsageTruncationFlags(),
            days: [UsageDayPoint(date: todayString, requests: 1, measuredRequests: 1, totalTokens: 1_000, estimatedCostUsd: 0.01)],
            models: [
                UsageModelRow(
                    provider: .unknown,
                    model: "",
                    requests: 1,
                    inputTokens: 500,
                    outputTokens: 500,
                    cacheReadInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    totalTokens: 1_000,
                    estimatedCostUsd: 0.01,
                    shareRatio: 1.0
                )
            ],
            providers: [],
            apps: [],
            accounts: []
        )

        let snapshot = CoordinatorSnapshot(
            ocxAccounts: SourceFetchState(value: [unknownAccount], fetchedAt: now),
            ocxUsageToday: SourceFetchState(value: ocxToday, fetchedAt: now)
        )
        let companion = CompanionSnapshotProjector.project(
            snapshot: snapshot,
            preferences: UserPreferences(),
            now: now,
            timeZone: utc
        )

        let projectedAccount = try #require(
            companion.groups.flatMap(\.accounts).first { $0.name.contains("未归类") }
        )
        #expect(projectedAccount.isUnclassifiedName == true)
        #expect(projectedAccount.localizedName(locale: en) == "Unclassified")
        #expect(projectedAccount.localizedName(locale: zh) == "未归类")
        #expect(projectedAccount.windows.map(\.kind) == [.daily, .other, .other, .other, .other])
        #expect(projectedAccount.windows.map(\.generatedKind) == [nil, .custom, .subwindow, .window, nil])
        #expect(projectedAccount.windows.map(\.generatedIndex) == [nil, 1, 2, 3, nil])
        #expect(projectedAccount.windows.map { $0.localizedLabel(locale: en) } == ["Day", "Custom 1", "Sub-window 2", "Window 3", "Turbo Pool"])
        #expect(projectedAccount.windows.map { $0.localizedLabel(locale: zh) } == ["日", "自定义 1", "子窗口 2", "窗口 3", "Turbo Pool"])

        let projectedModel = try #require(companion.usage.first?.models.first)
        #expect(projectedModel.isUnclassified == true)
        #expect(projectedModel.displayName == "未归类")
        #expect(projectedModel.localizedDisplayName(locale: en) == "Unclassified")
        #expect(projectedModel.localizedDisplayName(locale: zh) == "未归类")
    }

    @Test("Round 5 M3: Unknown accounts with plans and duplicate unknown disambiguators localize in en and zh-Hans")
    func unknownAccountsWithPlansAndDuplicateDisambiguatorsLocalize() throws {
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")

        let plannedUnknown = QuotaAccount(
            id: "ocx:unknown:planned-oauth",
            source: .ocx,
            provider: .unknown,
            accountKind: .oauth,
            displayName: "Unclassified",
            displayNameKind: .vendor,
            plan: "pro",
            isActive: true,
            health: .healthy,
            primaryWindows: [weeklyWindow(remaining: 0.25)]
        )
        let plannedUnknownAPI = QuotaAccount(
            id: "ocx:unknown:planned-api",
            source: .ocx,
            provider: .unknown,
            accountKind: .apiKey,
            displayName: "Unclassified API",
            displayNameKind: .vendorAPIKey,
            plan: "pro",
            isActive: false,
            health: .healthy,
            primaryWindows: [weeklyWindow(remaining: 0.65)]
        )
        let unsafePlannedUnknown = QuotaAccount(
            id: "ocx:unknown:planned-unsafe",
            source: .ocx,
            provider: .unknown,
            accountKind: .oauth,
            displayName: "team@",
            plan: "pro",
            isActive: false,
            health: .healthy,
            primaryWindows: [weeklyWindow(remaining: 0.85)]
        )

        let plannedSnapshot = CoordinatorSnapshot(
            ocxAccounts: SourceFetchState(
                value: [plannedUnknown, plannedUnknownAPI, unsafePlannedUnknown],
                fetchedAt: now
            )
        )
        let plannedProjected = try CompanionSnapshotCodec.decode(
            try CompanionSnapshotCodec.encode(
                CompanionSnapshotProjector.project(
                    snapshot: plannedSnapshot,
                    preferences: UserPreferences(),
                    usageReports: [:],
                    now: now,
                    timeZone: utc
                )
            )
        )
        let plannedAccounts = try #require(plannedProjected.groups.first { $0.group == .other }?.accounts)
        #expect(plannedAccounts.count == 3)

        #expect(plannedAccounts[0].planTitle == "Pro")
        #expect(plannedAccounts[0].name == "未归类")
        #expect(plannedAccounts[0].isUnclassifiedName == true)
        #expect(plannedAccounts[0].localizedName(locale: en) == "Unclassified")
        #expect(plannedAccounts[0].localizedName(locale: zh) == "未归类")

        #expect(plannedAccounts[1].planTitle == "Pro")
        #expect(plannedAccounts[1].name == "未归类 API")
        #expect(plannedAccounts[1].isUnclassifiedName == true)
        #expect(plannedAccounts[1].localizedName(locale: en) == "Unclassified API")
        #expect(plannedAccounts[1].localizedName(locale: zh) == "未归类 API")

        let unsafeSuffix = String(plannedAccounts[2].id.prefix(4))
        #expect(plannedAccounts[2].planTitle == "Pro")
        #expect(plannedAccounts[2].name == "Pro · \(unsafeSuffix)")
        #expect(plannedAccounts[2].isUnclassifiedName == false)
        #expect(plannedAccounts[2].localizedName(locale: en) == "Pro · \(unsafeSuffix)")
        #expect(plannedAccounts[2].localizedName(locale: zh) == "Pro · \(unsafeSuffix)")

        let duplicateJSON = """
        {"accounts": [
          {"provider": "unknown", "type": "oauth", "id": "unknown-alpha", "active": true, "quota": {"weeklyPercent": 20}},
          {"provider": "unknown", "type": "oauth", "id": "unknown-beta", "active": false, "quota": {"weeklyPercent": 70}}
        ]}
        """
        let mappedDuplicates = try OcxQuotaMapper.map(jsonData: Data(duplicateJSON.utf8))
        #expect(mappedDuplicates.count == 2)
        #expect(mappedDuplicates.allSatisfy { $0.disambiguator != nil })

        let maskedDuplicate = QuotaAccount(
            id: "ocx:unknown:masked-dup",
            source: .ocx,
            provider: .unknown,
            accountKind: .oauth,
            displayName: "q***z",
            displayNameKind: .explicit,
            disambiguator: "masked1",
            isActive: false,
            health: .healthy,
            primaryWindows: [weeklyWindow(remaining: 0.45)]
        )
        let plannedDuplicate = QuotaAccount(
            id: "ocx:unknown:planned-dup",
            source: .ocx,
            provider: .unknown,
            accountKind: .oauth,
            displayName: "Unclassified",
            displayNameKind: .vendor,
            disambiguator: "planned1",
            plan: "pro",
            isActive: false,
            health: .healthy,
            primaryWindows: [weeklyWindow(remaining: 0.55)]
        )

        var dupSnapshot = CoordinatorSnapshot(
            ocxAccounts: SourceFetchState(
                value: mappedDuplicates + [maskedDuplicate, plannedDuplicate],
                fetchedAt: now
            )
        )
        dupSnapshot.sourceAvailability.availability[.agy] = .notInstalled
        let dupProjectedData = try CompanionSnapshotCodec.encode(
            CompanionSnapshotProjector.project(
                snapshot: dupSnapshot,
                preferences: UserPreferences(),
                usageReports: [:],
                now: now,
                timeZone: utc
            )
        )
        let dupText = try encodedText(dupProjectedData)
        for leaked in ["unknown-alpha", "unknown-beta", "masked1", "planned1"] {
            #expect(!dupText.contains(leaked))
        }

        let dupCompanion = try CompanionSnapshotCodec.decode(dupProjectedData)
        let dupAccounts = try #require(dupCompanion.groups.first { $0.group == .other }?.accounts)
        #expect(dupAccounts.count == 4)

        for account in dupAccounts.prefix(2) {
            let suffix = String(account.id.prefix(4))
            #expect(account.isUnclassifiedName == true)
            #expect(account.isUnclassifiedPoolLabel == true)
            #expect(account.poolLabel == "未归类 · \(suffix)")
            #expect(account.localizedName(locale: en) == "Unclassified")
            #expect(account.localizedName(locale: zh) == "未归类")
            #expect(account.localizedPoolLabel(locale: en) == "Unclassified · \(suffix)")
            #expect(account.localizedPoolLabel(locale: zh) == "未归类 · \(suffix)")
        }

        let maskedSuffix = String(dupAccounts[2].id.prefix(4))
        #expect(dupAccounts[2].isUnclassifiedName == false)
        #expect(dupAccounts[2].isUnclassifiedPoolLabel == true)
        #expect(dupAccounts[2].localizedName(locale: en) == "q***z")
        #expect(dupAccounts[2].localizedName(locale: zh) == "q***z")
        #expect(dupAccounts[2].localizedPoolLabel(locale: en) == "Unclassified · \(maskedSuffix)")
        #expect(dupAccounts[2].localizedPoolLabel(locale: zh) == "未归类 · \(maskedSuffix)")

        let plannedDupSuffix = String(dupAccounts[3].id.prefix(4))
        #expect(dupAccounts[3].isUnclassifiedName == true)
        #expect(dupAccounts[3].isUnclassifiedPoolLabel == false)
        #expect(dupAccounts[3].localizedName(locale: en) == "Unclassified")
        #expect(dupAccounts[3].localizedName(locale: zh) == "未归类")
        #expect(dupAccounts[3].localizedPoolLabel(locale: en) == "Pro · \(plannedDupSuffix)")
        #expect(dupAccounts[3].localizedPoolLabel(locale: zh) == "Pro · \(plannedDupSuffix)")
    }
}
