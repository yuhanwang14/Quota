import Foundation
import Testing
@testable import QuotaCore

@Suite("F11 Shared Detail Template, Cache Race & Source Anchoring")
struct DetailTemplateF11Tests {
    @Test("OverviewReportCache cancels stale B computation on A -> B -> A and preserves A display integrity")
    @MainActor
    func cacheRaceCancelsStaleAndProtectsDisplay() async throws {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_558_400)

        let keyA = OverviewCacheKey(
            ocxDataVersion: 1,
            codexDataVersion: 0,
            claudeDataVersion: 0,
            agyDataVersion: 0,
            range: .all,
            sourceFilter: .all,
            ocxSurface: .all,
            localDay: "2026-12-06",
            timeZoneIdentifier: utc.identifier
        )
        let keyB = OverviewCacheKey(
            ocxDataVersion: 1,
            codexDataVersion: 0,
            claudeDataVersion: 0,
            agyDataVersion: 0,
            range: .thirtyDays,
            sourceFilter: .ocx,
            ocxSurface: .codex,
            localDay: "2026-12-06",
            timeZoneIdentifier: utc.identifier
        )
        let keyC = OverviewCacheKey(
            ocxDataVersion: 1,
            codexDataVersion: 0,
            claudeDataVersion: 0,
            agyDataVersion: 0,
            range: .sevenDays,
            sourceFilter: .all,
            ocxSurface: .all,
            localDay: "2026-12-06",
            timeZoneIdentifier: utc.identifier
        )

        let gate = RaceTestGate()

        let cache = OverviewReportCache { key, _, _, _, _, now, tz in
            if key == keyB {
                return await gate.waitForB(key: keyB, now: now, timeZone: tz)
            }
            let day = key == keyA ? "2026-12-05" : "2026-12-06"
            let report = makeStubReport(range: key.range, sourceFilter: key.sourceFilter, date: day, tokens: key == keyA ? 111 : 333)
            let charts = OverviewChartData.build(from: report, now: now, timeZone: tz)
            return OverviewCachedBundle(key: key, report: report, chartData: charts)
        }

        let taskA = cache.ensureCurrent(key: keyA, ocx: nil, codex: nil, claude: nil, agy: nil, now: now, timeZone: utc)
        await taskA?.value
        #expect(cache.displayedBundle(for: keyA)?.report.summary.totalTokens == 111)
        #expect(cache.targetKey == keyA)

        let taskB = cache.ensureCurrent(key: keyB, ocx: nil, codex: nil, claude: nil, agy: nil, now: now, timeZone: utc)
        await gate.waitUntilBEntered()
        #expect(cache.targetKey == keyB)
        #expect(cache.hasActiveTask == true)
        #expect(cache.displayedBundle(for: keyA)?.report.summary.totalTokens == 111)
        #expect(cache.displayedBundle(for: keyB) == nil)

        let returnedTaskOnA = cache.ensureCurrent(key: keyA, ocx: nil, codex: nil, claude: nil, agy: nil, now: now, timeZone: utc)
        #expect(returnedTaskOnA == nil)
        #expect(cache.targetKey == keyA)
        #expect(cache.isLoading == false)
        #expect(cache.displayedBundle(for: keyA)?.report.summary.totalTokens == 111)

        await gate.resumeB()
        await taskB?.value

        #expect(await gate.bSawCancellation == true)
        #expect(cache.targetKey == keyA)
        #expect(cache.bundlesByKey[keyB] == nil)
        #expect(cache.displayedBundle(for: keyB) == nil)
        #expect(cache.displayedBundle(for: keyA)?.report.summary.totalTokens == 111)

        let taskC = cache.ensureCurrent(key: keyC, ocx: nil, codex: nil, claude: nil, agy: nil, now: now, timeZone: utc)
        await taskC?.value
        #expect(cache.targetKey == keyC)
        #expect(cache.displayedBundle(for: keyC)?.report.summary.totalTokens == 333)
        #expect(cache.displayedBundle(for: keyA)?.report.summary.totalTokens == 111)
    }

    @Test("SourceFetchState tracks valueVersion on mutation and preserves Equatable/Codable without version drift")
    func sourceFetchStateVersionStamp() throws {
        let initial = SourceFetchState<[Int]>()
        #expect(initial.valueVersion == 0)
        #expect(initial.versionStamp.hasValue == false)

        var state = initial
        state.value = nil
        #expect(state.valueVersion == 0)

        state.value = [1, 2, 3]
        #expect(state.valueVersion == 1)
        #expect(state.versionStamp.hasValue == true)

        state.value = [1, 2, 3, 4]
        #expect(state.valueVersion == 2)
        #expect(state.versionStamp != initial.versionStamp)

        state.value = [1, 2, 3, 4]
        #expect(state.valueVersion == 2)

        let seeded = SourceFetchState<[Int]>(value: [1, 2, 3, 4], valueVersion: 99)
        #expect(state == seeded)
        #expect(state.versionStamp != seeded.versionStamp)

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(SourceFetchState<[Int]>.self, from: data)
        #expect(decoded.value == [1, 2, 3, 4])
        #expect(decoded.valueVersion == 1)

        state.value = nil
        #expect(state.valueVersion == 3)
        state.value = nil
        #expect(state.valueVersion == 3)
    }

    @Test("UsageReport and QuotaAccount ignore collection-timestamp-only changes in valueVersion")
    func collectionTimestampsDoNotBumpValueVersion() throws {
        let day = "2026-12-06"
        let baseSummary = UsageSummary(
            requests: 2,
            measuredRequests: 2,
            unreportedRequests: 0,
            inputTokens: 100,
            outputTokens: 50,
            cachedInputTokens: 0,
            cacheCreationInputTokens: 0,
            reasoningOutputTokens: 0,
            totalTokens: 150,
            coverageRatio: 1.0,
            estimatedCostUsd: 0.1
        )
        let firstReport = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            generatedLocalDay: day,
            generatedTimeZoneIdentifier: "UTC",
            summary: baseSummary,
            truncation: UsageTruncationFlags(),
            days: [UsageDayPoint(date: day, requests: 2, measuredRequests: 2, totalTokens: 150, estimatedCostUsd: 0.1)],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let idlePolledReport = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: Date(timeIntervalSince1970: 1_800_000_060),
            generatedLocalDay: day,
            generatedTimeZoneIdentifier: "UTC",
            summary: baseSummary,
            truncation: UsageTruncationFlags(),
            days: [UsageDayPoint(date: day, requests: 2, measuredRequests: 2, totalTokens: 150, estimatedCostUsd: 0.1)],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let changedSummary = UsageSummary(
            requests: 3,
            measuredRequests: 3,
            unreportedRequests: 0,
            inputTokens: 200,
            outputTokens: 100,
            cachedInputTokens: 0,
            cacheCreationInputTokens: 0,
            reasoningOutputTokens: 0,
            totalTokens: 300,
            coverageRatio: 1.0,
            estimatedCostUsd: 0.2
        )
        let updatedReport = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: Date(timeIntervalSince1970: 1_800_000_120),
            generatedLocalDay: day,
            generatedTimeZoneIdentifier: "UTC",
            summary: changedSummary,
            truncation: UsageTruncationFlags(),
            days: [UsageDayPoint(date: day, requests: 3, measuredRequests: 3, totalTokens: 300, estimatedCostUsd: 0.2)],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        #expect(firstReport != idlePolledReport)

        var usageState = SourceFetchState(value: firstReport, fetchedAt: firstReport.generatedAt)
        #expect(usageState.valueVersion == 1)
        usageState.value = idlePolledReport
        #expect(usageState.valueVersion == 1)
        usageState.value = updatedReport
        #expect(usageState.valueVersion == 2)

        let agyData = try FixtureLoader.loadData("agy-usage.json")
        let firstAccounts = try AgyQuotaMapper.map(jsonData: agyData, fetchedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let idleAccounts = try AgyQuotaMapper.map(jsonData: agyData, fetchedAt: Date(timeIntervalSince1970: 1_800_000_060))
        #expect(firstAccounts != idleAccounts)

        var accountState = SourceFetchState(value: firstAccounts, fetchedAt: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(accountState.valueVersion == 1)
        accountState.value = idleAccounts
        #expect(accountState.valueVersion == 1)

        if let first = idleAccounts.first {
            let changedAccount = QuotaAccount(
                id: first.id,
                source: first.source,
                provider: first.provider,
                accountKind: first.accountKind,
                displayName: first.displayName,
                plan: first.plan,
                isActive: !first.isActive,
                health: first.health,
                upstreamUpdatedAt: first.upstreamUpdatedAt,
                primaryWindows: first.primaryWindows
            )
            accountState.value = [changedAccount]
            #expect(accountState.valueVersion == 2)
        }
    }

    @Test("Retired or older-than-12m source anchors heatmap and weekly bar window to its own span")
    func historicalSourceAnchoring() throws {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_558_400)
        let days = [
            OverviewDayPoint(date: "2025-05-12", requests: 0, measuredRequests: 0, totalTokens: 1200, estimatedCostUsd: 0.4, tokensByFamily: [.claude: 1200]),
            OverviewDayPoint(date: "2025-06-20", requests: 0, measuredRequests: 0, totalTokens: 2400, estimatedCostUsd: 0.8, tokensByFamily: [.claude: 2400])
        ]
        let claudeReport = makeStubReport(range: .all, sourceFilter: .claude, date: "2025-06-20", daysOverride: days)
        let charts = OverviewChartData.build(from: claudeReport, now: now, timeZone: utc)

        #expect(charts.heatmap.isAnchoredToSourceSpan == true)
        #expect(charts.heatmap.windowSpan == DateSpan(start: "2025-05-12", end: "2025-06-20"))
        #expect(charts.heatmap.visibleTotalTokens == 3600)
        #expect(charts.trendData.weeklyBuckets.isEmpty == false)
        #expect(charts.trendData.weeklyBuckets.reduce(0) { $0 + $1.totalTokens } == 3600)

        let recentReport = makeStubReport(range: .all, sourceFilter: .ocx, date: "2026-12-01", tokens: 500)
        let recentCharts = OverviewChartData.build(from: recentReport, now: now, timeZone: utc)
        #expect(recentCharts.heatmap.isAnchoredToSourceSpan == false)
        #expect(recentCharts.heatmap.windowSpan == nil)
        #expect(recentCharts.heatmap.visibleTotalTokens == 500)
    }

    @Test("Heatmap replaces narrow incomplete leading month with following full month while preserving wide leading month")
    func heatmapLeadingIncompleteMonthLabelReplacement() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let formatter = ISO8601DateFormatter()

        let dec18Now = try #require(formatter.date(from: "2026-12-18T12:00:00Z"))
        let dec18Days = [
            OverviewDayPoint(date: "2025-12-18", requests: 1, measuredRequests: 1, totalTokens: 100, estimatedCostUsd: 0.1, tokensByFamily: [.claude: 100]),
            OverviewDayPoint(date: "2026-12-18", requests: 1, measuredRequests: 1, totalTokens: 200, estimatedCostUsd: 0.2, tokensByFamily: [.claude: 200])
        ]
        let dec18Report = makeStubReport(range: .all, sourceFilter: .all, date: "2026-12-18", daysOverride: dec18Days)
        let dec18Overview = OverviewChartData.build(from: dec18Report, now: dec18Now, timeZone: utc)
        let dec18Panel = PanelUsageVisualData.build(from: dec18Report, now: dec18Now, timeZone: utc)
        let expectedDec18Months = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
        #expect(dec18Overview.heatmap.monthLabels.compactMap(\.month) == expectedDec18Months)
        #expect(dec18Panel.heatmap.monthLabels.compactMap(\.month) == expectedDec18Months)
        #expect(dec18Overview.heatmap.monthLabels.first?.columnIndex == 2)

        let dec3Now = try #require(formatter.date(from: "2026-12-03T12:00:00Z"))
        let dec3Days = [
            OverviewDayPoint(date: "2025-12-03", requests: 1, measuredRequests: 1, totalTokens: 100, estimatedCostUsd: 0.1, tokensByFamily: [.claude: 100]),
            OverviewDayPoint(date: "2026-12-03", requests: 1, measuredRequests: 1, totalTokens: 200, estimatedCostUsd: 0.2, tokensByFamily: [.claude: 200])
        ]
        let dec3Report = makeStubReport(range: .all, sourceFilter: .all, date: "2026-12-03", daysOverride: dec3Days)
        let dec3Overview = OverviewChartData.build(from: dec3Report, now: dec3Now, timeZone: utc)
        let dec3Panel = PanelUsageVisualData.build(from: dec3Report, now: dec3Now, timeZone: utc)
        let expectedDec3Months = [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
        #expect(dec3Overview.heatmap.monthLabels.compactMap(\.month) == expectedDec3Months)
        #expect(dec3Panel.heatmap.monthLabels.compactMap(\.month) == expectedDec3Months)
        #expect(dec3Overview.heatmap.monthLabels.first?.columnIndex == 0)
    }

    @Test("Panel heatmap pixel spacing filter drops colliding incomplete leading month for 12-03, 12-10, and 12-18 at 308pt")
    func panelHeatmapPixelSpacingFilterAtPanelWidth() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let formatter = ISO8601DateFormatter()

        func visibleMonths(start: String, nowISO: String, width: CGFloat = 308) throws -> [Int] {
            let nowDate = try #require(formatter.date(from: nowISO))
            let endDate = String(nowISO.prefix(10))
            let days = [
                OverviewDayPoint(date: start, requests: 1, measuredRequests: 1, totalTokens: 100, estimatedCostUsd: 0.1, tokensByFamily: [.claude: 100]),
                OverviewDayPoint(date: endDate, requests: 1, measuredRequests: 1, totalTokens: 200, estimatedCostUsd: 0.2, tokensByFamily: [.claude: 200])
            ]
            let report = makeStubReport(range: .all, sourceFilter: .all, date: endDate, daysOverride: days)
            let panel = PanelUsageVisualData.build(from: report, now: nowDate, timeZone: utc)
            return PanelUsageVisualData.visibleHeatmapMonthLabels(for: panel.heatmap, availableWidth: width)
                .compactMap { $0.label.month }
        }

        let dec03 = try visibleMonths(start: "2025-12-03", nowISO: "2026-12-03T12:00:00Z")
        let dec10 = try visibleMonths(start: "2025-12-10", nowISO: "2026-12-10T12:00:00Z")
        let dec18 = try visibleMonths(start: "2025-12-18", nowISO: "2026-12-18T12:00:00Z")
        let expectedJanStart = [1, 3, 4, 6, 8, 9, 11]
        #expect(dec03 == expectedJanStart)
        #expect(dec10 == expectedJanStart)
        #expect(dec18 == expectedJanStart)

        let dec01Complete = try visibleMonths(start: "2025-12-01", nowISO: "2026-12-01T12:00:00Z")
        #expect(dec01Complete == [12, 2, 4, 6, 8, 9, 11])

        let dec03Wide = try visibleMonths(start: "2025-12-03", nowISO: "2026-12-03T12:00:00Z", width: 640)
        #expect(dec03Wide == [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12])
    }

    @Test("F13 #10 & #11: Short-span detail heatmap scales cells up to 18pt, and single-source breakdown tables hide empty columns while Overview keeps all")
    func f13DetailHeatmapDynamicSizeAndEmptyBreakdownColumns() {
        let shortSpanCellSize = PanelUsageVisualData.heatmapCellSize(
            weekCount: 12,
            availableWidth: 638,
            spacing: 2,
            minSize: 10,
            maxSize: 18
        )
        #expect(shortSpanCellSize == 18)

        let fullYearCellSize = PanelUsageVisualData.heatmapCellSize(
            weekCount: 53,
            availableWidth: 638,
            spacing: 2,
            minSize: 10,
            maxSize: 18
        )
        #expect(fullYearCellSize >= 10 && fullYearCellSize < 12)

        let claudeRow = OverviewBreakdownRow(
            id: "claude",
            key: "claude-opus-4-6",
            displayName: "claude-opus-4-6",
            shareRatio: 1.0,
            totalTokens: 5_000,
            cacheReadTokens: 0,
            cacheWriteTokens: 0,
            cacheObservedInputTokens: nil,
            estimatedCostUsd: 1.0,
            excludedRequests: 0,
            requests: 0,
            measuredRequests: 0,
            throughputTokensPerSec: nil
        )
        let claudeReport = makeStubReport(range: .all, sourceFilter: .claude, date: "2026-04-01")
        let claudeVis = BreakdownColumnVisibility.resolve(report: claudeReport, rows: [claudeRow], hideEmptyColumns: true)
        #expect(claudeVis == BreakdownColumnVisibility(showRequests: false, showMeasuredRequests: false, showThroughput: false, showCacheHitRate: false))

        let codexRow = OverviewBreakdownRow(
            id: "codex",
            key: "gpt-5.6-sol",
            displayName: "gpt-5.6-sol",
            shareRatio: 1.0,
            totalTokens: 8_000,
            cacheReadTokens: 4_000,
            cacheWriteTokens: 0,
            cacheObservedInputTokens: 6_000,
            estimatedCostUsd: 0.5,
            excludedRequests: 0,
            requests: 12,
            measuredRequests: 12,
            throughputTokensPerSec: nil
        )
        let codexReport = makeStubReport(range: .all, sourceFilter: .codex, date: "2026-04-01")
        let codexVis = BreakdownColumnVisibility.resolve(report: codexReport, rows: [codexRow], hideEmptyColumns: true)
        #expect(codexVis == BreakdownColumnVisibility(showRequests: true, showMeasuredRequests: true, showThroughput: false, showCacheHitRate: true))

        let agyRow = OverviewBreakdownRow(
            id: "agy",
            key: "gemini-4",
            displayName: "gemini-4",
            shareRatio: 1.0,
            totalTokens: 2_000,
            cacheReadTokens: 1_000,
            cacheWriteTokens: 0,
            cacheObservedInputTokens: 1_500,
            estimatedCostUsd: 0.2,
            excludedRequests: 0,
            requests: 4,
            measuredRequests: 4,
            throughputTokensPerSec: 42.5
        )
        let agyReport = makeStubReport(range: .all, sourceFilter: .agy, date: "2026-04-01")
        let agyVis = BreakdownColumnVisibility.resolve(report: agyReport, rows: [agyRow], hideEmptyColumns: true)
        #expect(agyVis == BreakdownColumnVisibility(showRequests: true, showMeasuredRequests: true, showThroughput: true, showCacheHitRate: true))

        let overviewReport = makeStubReport(range: .all, sourceFilter: .all, date: "2026-04-01")
        let overviewVis = BreakdownColumnVisibility.resolve(report: overviewReport, rows: [claudeRow], hideEmptyColumns: false)
        #expect(overviewVis == BreakdownColumnVisibility(showRequests: true, showMeasuredRequests: true, showThroughput: true, showCacheHitRate: true))
    }

    @Test("F14 #7: Codex and Antigravity detail render policies resolve sub-sources independently and show zstd missing only for explicit binaryNotFound(zstd)")
    func f14DetailSubSourceRenderPolicies() throws {
        let now = Date(timeIntervalSince1970: 1_796_558_400)
        let dummyLegacy = CodexLegacySummary(
            cutoffDate: now,
            span: nil,
            threadCount: 3,
            mainThreadCount: 2,
            subagentThreadCount: 1,
            straddlingThreadCount: 0,
            cumulativeTokensUsed: 50_000,
            modelBreakdown: [],
            dailyByCreatedDate: []
        )
        let dummyRollout = CodexRolloutHistorySummary(
            cutoffDate: now,
            totals: CodexRolloutTotals(requests: 1, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 0, reasoningTokens: 0),
            span: DateSpan(start: "2026-12-06", end: "2026-12-06"),
            threadCount: 1, mainThreadCount: 1, subagentThreadCount: 0, straddlingThreadCount: 0, resolvedFileCount: 1,
            models: [], dailyByDate: []
        )

        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        let nonZstdFail = CodexDetailRenderPolicy.resolve(
            rolloutState: SourceFetchState(lastError: .timeout(seconds: 10), staleAfterSeconds: 1800),
            legacyState: SourceFetchState(value: dummyLegacy, fetchedAt: now, staleAfterSeconds: 1800)
        )
        #expect(nonZstdFail.isZstdMissing == false)
        #expect(CoreL10n.string(nonZstdFail.missingRolloutSubtitle, locale: zh) != "未找到 zstd")
        #expect(nonZstdFail.mode == DetailTemplateEmptyMode.placeholder(
            isRefreshing: false,
            error: .timeout(seconds: 10),
            emptyMessage: CoreL10n.resource("detail.codex.empty", defaultValue: "No local Codex logs detected"),
            retryKey: .codexTokenHistory
        ))

        let zstdFail = CodexDetailRenderPolicy.resolve(
            rolloutState: SourceFetchState(lastError: .binaryNotFound(tool: "zstd"), staleAfterSeconds: 1800),
            legacyState: SourceFetchState(value: dummyLegacy, fetchedAt: now, staleAfterSeconds: 1800)
        )
        #expect(zstdFail.isZstdMissing == true)
        #expect(CoreL10n.string(zstdFail.missingRolloutSubtitle, locale: zh) == "未找到 zstd")
        #expect(CoreL10n.string(zstdFail.missingRolloutSubtitle, locale: en) == "zstd not found")

        let rolloutRefreshing = CodexDetailRenderPolicy.resolve(
            rolloutState: SourceFetchState(isRefreshing: true, staleAfterSeconds: 1800),
            legacyState: SourceFetchState(value: dummyLegacy, fetchedAt: now, staleAfterSeconds: 1800)
        )
        #expect(rolloutRefreshing.isZstdMissing == false)
        #expect(rolloutRefreshing.mode == DetailTemplateEmptyMode.placeholder(
            isRefreshing: true,
            error: nil,
            emptyMessage: CoreL10n.resource("detail.codex.empty", defaultValue: "No local Codex logs detected"),
            retryKey: .codexTokenHistory
        ))

        let legacyFailedFirst = CodexDetailRenderPolicy.resolve(
            rolloutState: SourceFetchState(value: dummyRollout, fetchedAt: now, staleAfterSeconds: 1800),
            legacyState: SourceFetchState(lastError: .databaseOpenFailed(summary: "locked"), staleAfterSeconds: 1800)
        )
        #expect(legacyFailedFirst.mode == DetailTemplateEmptyMode.content)
        let legacyBanner = try #require(legacyFailedFirst.legacyBanner)
        #expect(legacyBanner.retryKey == .codexHistory)
        #expect(CoreL10n.string(legacyBanner.message, locale: zh) == "历史累计读取失败（数据库读取失败）")
        #expect(CoreL10n.string(legacyBanner.message, locale: en) == "History total read failed (Database read failed)")

        let dummyMeta = AntigravityArchiveSummary(
            totalConversations: 10,
            topLevelConversations: 8,
            subagentConversations: 2,
            undatedConversationCount: 0,
            totalSteps: 50,
            span: nil,
            dailyByModifiedDate: [],
            workspaces: []
        )
        let dummyAgyTokens = AgyTokenHistorySummary(
            totals: AgyTokenTotals(steps: 5, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 0, thinkingTokens: 0),
            span: nil,
            scannedDatabaseCount: 1, failedDatabaseCount: 0, models: [], dailyByDate: []
        )
        let agyTokenFail = AntigravityDetailRenderPolicy.resolve(
            tokenState: SourceFetchState(lastError: .databaseOpenFailed(summary: "perm"), staleAfterSeconds: 600),
            metaState: SourceFetchState(value: dummyMeta, fetchedAt: now, staleAfterSeconds: 1800)
        )
        #expect(agyTokenFail.mode == DetailTemplateEmptyMode.placeholder(
            isRefreshing: false,
            error: .databaseOpenFailed(summary: "perm"),
            emptyMessage: CoreL10n.resource("detail.agy.empty_tokens", defaultValue: "No Antigravity token records detected"),
            retryKey: .agyTokenHistory
        ))

        let agyMetaFail = AntigravityDetailRenderPolicy.resolve(
            tokenState: SourceFetchState(value: dummyAgyTokens, fetchedAt: now, staleAfterSeconds: 600),
            metaState: SourceFetchState(lastError: .fileMissing, staleAfterSeconds: 1800)
        )
        #expect(agyMetaFail.mode == DetailTemplateEmptyMode.content)
        let metaBanner = try #require(agyMetaFail.metaBanner)
        #expect(metaBanner.retryKey == .agyHistory)
        #expect(CoreL10n.string(metaBanner.message, locale: zh) == "工作区读取失败（未找到本地文件）")
        #expect(CoreL10n.string(metaBanner.message, locale: en) == "Workspace read failed (Local file not found)")
    }
}

private actor RaceTestGate {
    private var bEnteredContinuation: CheckedContinuation<Void, Never>?
    private var bEntered = false
    private var resumeBContinuation: CheckedContinuation<Void, Never>?
    private var shouldResumeB = false
    private(set) var bSawCancellation = false

    func waitUntilBEntered() async {
        if bEntered { return }
        await withCheckedContinuation { continuation in
            bEnteredContinuation = continuation
        }
    }

    func resumeB() {
        shouldResumeB = true
        if let cont = resumeBContinuation {
            resumeBContinuation = nil
            cont.resume()
        }
    }

    func waitForB(key: OverviewCacheKey, now: Date, timeZone: TimeZone) async -> OverviewCachedBundle {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                bEntered = true
                if let entered = bEnteredContinuation {
                    bEnteredContinuation = nil
                    entered.resume()
                }
                if shouldResumeB {
                    continuation.resume()
                } else {
                    resumeBContinuation = continuation
                }
            }
            if Task.isCancelled {
                bSawCancellation = true
            }
            let report = makeStubReport(range: key.range, sourceFilter: key.sourceFilter, date: "2026-12-01", tokens: 222)
            let charts = OverviewChartData.build(from: report, now: now, timeZone: timeZone)
            return OverviewCachedBundle(key: key, report: report, chartData: charts)
        } onCancel: {
            Task { await self.markCancelled() }
        }
    }

    private func markCancelled() {
        bSawCancellation = true
    }
}

private func makeStubReport(
    range: UsageRange,
    sourceFilter: OverviewSourceFilter,
    date: String,
    tokens: Int64 = 100,
    daysOverride: [OverviewDayPoint]? = nil
) -> OverviewReport {
    let days = daysOverride ?? [
        OverviewDayPoint(
            date: date,
            requests: 1,
            measuredRequests: 1,
            totalTokens: tokens,
            estimatedCostUsd: 0.5,
            tokensByFamily: [.claude: tokens]
        )
    ]
    let totalTokens = days.reduce(Int64(0)) { $0 + $1.totalTokens }
    return OverviewReport(
        range: range,
        sourceFilter: sourceFilter,
        summary: OverviewSummary(
            requests: days.count,
            measuredRequests: days.count,
            excludedRequests: 0,
            activeDays: days.count,
            inputTokens: totalTokens,
            outputTokens: 0,
            totalTokens: totalTokens,
            cacheReadTokens: 0,
            cacheWriteTokens: 0,
            coverageRatio: 1.0,
            estimatedCostUsd: 0.5,
            ocxNativeCostUsd: 0.5,
            supplementedCostUsd: 0,
            agyEstimatedCostUsd: nil,
            actualSpendUsd: nil,
            unpricedTokens: 0,
            timedOutputTokens: 0,
            timedDurationMs: 0,
            throughputTokensPerSec: nil
        ),
        coverageBreakdown: OverviewCoverageBreakdown(
            reportedRequests: days.count,
            estimatedRequests: 0,
            unreportedRequests: 0,
            unsupportedRequests: 0,
            agyMeasuredSteps: 0
        ),
        days: days,
        models: [],
        providers: [],
        accounts: [],
        apps: [],
        hasLowCoverage: false,
        mayBeTruncated: false,
        participatingSources: [.ocx]
    )
}
