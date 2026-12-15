import Foundation
import SQLite3
import Testing
@testable import QuotaCore

@Suite("F10 Panel Usage & Coordinator")
struct PanelUsageF10Tests {
    @Test("PanelTabKind migrates persisted history selection to usage and keeps only two tabs")
    func panelTabKindMigration() throws {
        #expect(PanelTabKind.allCases == [.quota, .usage])

        let decoder = JSONDecoder()
        let quota = try decoder.decode(PanelTabKind.self, from: Data("\"quota\"".utf8))
        let usage = try decoder.decode(PanelTabKind.self, from: Data("\"usage\"".utf8))
        let migrated = try decoder.decode(PanelTabKind.self, from: Data("\"history\"".utf8))

        #expect(quota == .quota)
        #expect(usage == .usage)
        #expect(migrated == .usage)

        #expect(throws: DecodingError.self) {
            _ = try decoder.decode(PanelTabKind.self, from: Data("\"invalid\"".utf8))
        }
    }

    @Test("PanelUsageVisualData computes 7-day moving average for 30d and none for 7d")
    func dailyTrendMovingAverage() throws {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_558_400)

        var days: [OverviewDayPoint] = []
        let activeStrings = [
            "2026-11-30", "2026-12-01", "2026-12-02",
            "2026-12-03", "2026-12-04", "2026-12-05", "2026-12-06"
        ]
        for d in activeStrings {
            days.append(OverviewDayPoint(
                date: d,
                requests: 10,
                measuredRequests: 10,
                totalTokens: 700,
                estimatedCostUsd: 1.0,
                tokensByFamily: [.claude: 500, .gpt: 200]
            ))
        }

        let report7d = makeOverviewReport(range: .sevenDays, days: days)
        let visual7d = PanelUsageVisualData.build(from: report7d, now: now, timeZone: utc)
        #expect(visual7d.sevenDayAveragePoints.isEmpty)
        #expect(visual7d.dailyBarPoints.count == 14)

        let report30d = makeOverviewReport(range: .thirtyDays, days: days)
        let visual30d = PanelUsageVisualData.build(from: report30d, now: now, timeZone: utc)
        #expect(visual30d.sevenDayAveragePoints.count == 30)
        #expect(visual30d.sevenDayAveragePoints.first?.averageTokens == 0)
        #expect(abs((visual30d.sevenDayAveragePoints.last?.averageTokens ?? -1) - 700.0) < 0.001)
        let dec01 = try #require(visual30d.sevenDayAveragePoints.first { $0.id == "2026-12-01" })
        #expect(abs(dec01.averageTokens - 200.0) < 0.001)
    }

    @Test("PanelUsageVisualData aggregates Monday-aligned weeks and computes 4-week moving average")
    func weeklyTrendAndFourWeekAverage() throws {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_558_400)

        let days: [OverviewDayPoint] = [
            OverviewDayPoint(date: "2026-11-10", requests: 1, measuredRequests: 1, totalTokens: 100, estimatedCostUsd: 0.5, tokensByFamily: [.claude: 100]),
            OverviewDayPoint(date: "2026-11-18", requests: 2, measuredRequests: 2, totalTokens: 200, estimatedCostUsd: 1.0, tokensByFamily: [.gpt: 200]),
            OverviewDayPoint(date: "2026-11-29", requests: 3, measuredRequests: 3, totalTokens: 300, estimatedCostUsd: 1.5, tokensByFamily: [.gemini: 300]),
            OverviewDayPoint(date: "2026-11-30", requests: 4, measuredRequests: 4, totalTokens: 400, estimatedCostUsd: 2.0, tokensByFamily: [.claude: 400]),
            OverviewDayPoint(date: "2026-12-06", requests: 2, measuredRequests: 2, totalTokens: 200, estimatedCostUsd: 1.0, tokensByFamily: [.gpt: 200])
        ]

        let reportAll = makeOverviewReport(range: .all, days: days)
        let visualAll = PanelUsageVisualData.build(from: reportAll, now: now, timeZone: utc)

        #expect(visualAll.weeklyBuckets.count == 4)
        #expect(visualAll.weeklyBuckets.map(\.totalTokens) == [100, 200, 300, 600])
        #expect(visualAll.fourWeekAveragePoints.count == 4)
        #expect(abs(visualAll.fourWeekAveragePoints[0].averageTokens - 100.0) < 0.001)
        #expect(abs(visualAll.fourWeekAveragePoints[1].averageTokens - 150.0) < 0.001)
        #expect(abs(visualAll.fourWeekAveragePoints[2].averageTokens - 200.0) < 0.001)
        #expect(abs(visualAll.fourWeekAveragePoints[3].averageTokens - 300.0) < 0.001)
    }

    @Test("Panel heatmap respects first-week-to-now window (max 12m), hides future days, and sizes cells within 4..14pt to fill width")
    func panelHeatmapWindowAndSizing() throws {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_212_800)

        let days: [OverviewDayPoint] = [
            OverviewDayPoint(date: "2025-10-01", requests: 1, measuredRequests: 1, totalTokens: 999, estimatedCostUsd: 1.0, tokensByFamily: [.claude: 999]),
            OverviewDayPoint(date: "2026-11-30", requests: 2, measuredRequests: 2, totalTokens: 500, estimatedCostUsd: 0.5, tokensByFamily: [.gpt: 500]),
            OverviewDayPoint(date: "2026-12-02", requests: 3, measuredRequests: 3, totalTokens: 1000, estimatedCostUsd: 1.0, tokensByFamily: [.claude: 1000])
        ]
        let reportAll = makeOverviewReport(range: .all, days: days)
        let visual = PanelUsageVisualData.build(from: reportAll, now: now, timeZone: utc)

        #expect(visual.heatmap.weeks.count <= 54)
        #expect(visual.heatmap.visibleTotalTokens == 1500)
        let lastWeek = try #require(visual.heatmap.weeks.last)
        #expect(lastWeek.cells[0].inWindow == true)
        #expect(lastWeek.cells[2].inWindow == true)
        #expect(lastWeek.cells[3].inWindow == false)
        #expect(lastWeek.cells[6].inWindow == false)

        let shortSpanSize = PanelUsageVisualData.heatmapCellSize(weekCount: 12, availableWidth: 308, spacing: 1.5)
        #expect(shortSpanSize == 14.0)

        let twentyWeekSize = PanelUsageVisualData.heatmapCellSize(weekCount: 20, availableWidth: 308, spacing: 1.5)
        let twentyWeekTotalWidth = 20.0 * twentyWeekSize + 19.0 * 1.5
        #expect(twentyWeekSize >= 13.5 && twentyWeekSize <= 14.0)
        #expect(twentyWeekTotalWidth <= 308.0 && 308.0 - twentyWeekTotalWidth < 1.0)

        let tenMonthSize = PanelUsageVisualData.heatmapCellSize(weekCount: 44, availableWidth: 308, spacing: 1.5)
        #expect(tenMonthSize >= 4.0 && tenMonthSize <= 14.0)
        #expect(44.0 * tenMonthSize + 43.0 * 1.5 <= 308.0)

        let fortyFiveWeekSize = PanelUsageVisualData.heatmapCellSize(weekCount: 45, availableWidth: 308, spacing: 1.5)
        let fortyFiveTotalWidth = 45.0 * fortyFiveWeekSize + 44.0 * 1.5
        #expect(fortyFiveWeekSize >= 4.0 && fortyFiveWeekSize <= 14.0)
        #expect(fortyFiveTotalWidth <= 308.0 && 308.0 - fortyFiveTotalWidth < 1.0)

        let fullYearSize = PanelUsageVisualData.heatmapCellSize(weekCount: 53, availableWidth: 308, spacing: 1.5)
        #expect(fullYearSize >= 4.0 && fullYearSize <= 14.0)
        #expect(53.0 * fullYearSize + 52.0 * 1.5 <= 308.0)

        let hugeWeekSize = PanelUsageVisualData.heatmapCellSize(weekCount: 100, availableWidth: 308, spacing: 1.5)
        #expect(hugeWeekSize == 4.0)
    }

    @Test("Bar-top token labels show every non-zero bar when count <= 14, only peak when > 14, and avoid moving average overlap")
    func barTopLabelsAndHeadroom() throws {
        let start = Date(timeIntervalSince1970: 1_796_000_000)

        let shortSlots: [(id: String, date: Date, totalTokens: Int64)] = [
            ("d0", start, 1000),
            ("d1", start.addingTimeInterval(86_400), 0),
            ("d2", start.addingTimeInterval(2 * 86_400), 2000),
            ("d3", start.addingTimeInterval(3 * 86_400), 4000)
        ]
        let shortAvg: [Double] = [1300, 1200, 2100, 3000]
        let upperShort = try #require(PanelUsageVisualData.barChartYUpperBound(
            barTotals: shortSlots.map(\.totalTokens),
            movingAverageValues: shortAvg
        ))
        #expect(upperShort > 4000)

        let shortLabels = PanelUsageVisualData.buildBarTopLabels(
            slots: shortSlots,
            movingAverageValues: shortAvg,
            yUpperBound: upperShort,
            plotHeight: 160
        )
        #expect(shortLabels.map(\.id) == ["d0", "d2", "d3"])
        #expect(shortLabels[0].yAnchor > 1300)

        let manySlots: [(id: String, date: Date, totalTokens: Int64)] = (0..<20).map { i in
            let tokens: Int64 = i == 7 ? 9500 : Int64((i + 1) * 100)
            return ("w\(i)", start.addingTimeInterval(Double(i) * 7 * 86_400), tokens)
        }
        let upperMany = try #require(PanelUsageVisualData.barChartYUpperBound(barTotals: manySlots.map(\.totalTokens)))
        let manyLabels = PanelUsageVisualData.buildBarTopLabels(
            slots: manySlots,
            movingAverageValues: [],
            yUpperBound: upperMany,
            plotHeight: 180
        )
        #expect(manyLabels.count == 1)
        #expect(manyLabels[0].id == "w7")
        #expect(manyLabels[0].totalTokens == 9500)
    }

    @Test("RefreshCoordinator.onUsageRangeSelected(.all) lazily loads codex and claude history")
    func onUsageRangeAllLoadsHistoryLazily() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("quota-f10-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let codexDB = dir.appendingPathComponent("state_5.sqlite").path
        try createMinimalCodexDB(at: codexDB, threadCreatedAt: 1_750_000_000)

        let claudeJSON = dir.appendingPathComponent("stats-cache.json")
        let claudeBody = """
        {
          "version": 3,
          "lastComputedDate": "2026-05-24",
          "totalSessions": 5,
          "totalMessages": 20,
          "dailyActivity": [],
          "dailyModelTokens": [
            { "date": "2026-05-24", "tokensByModel": { "claude-sonnet-4-5": 1000 } }
          ],
          "modelUsage": {
            "claude-sonnet-4-5": {
              "inputTokens": 700,
              "outputTokens": 300,
              "cacheReadInputTokens": 2000,
              "cacheCreationInputTokens": 100
            }
          },
          "hourCounts": {}
        }
        """
        try Data(claudeBody.utf8).write(to: claudeJSON)

        let agyDir = dir.appendingPathComponent("agy").path
        try FileManager.default.createDirectory(atPath: agyDir, withIntermediateDirectories: true)

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: StubAllRangeOcxClient(),
            agyClient: StubAgyClient(),
            codexReader: CodexHistoryReader(databasePath: codexDB),
            claudeReader: ClaudeHistoryReader(filePath: claudeJSON.path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [agyDir]),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing-cursor.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-track.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("snap.json"))
        )

        await coordinator.onTabSelected(.usage, usageRange: .all)

        let snap = await coordinator.currentSnapshot()
        #expect(snap.ocxUsageAll.value != nil)
        #expect(snap.codexHistory.value?.threadCount == 1)
        #expect(snap.claudeHistory.value?.totalSessions == 5)
    }

    private func makeOverviewReport(range: UsageRange, days: [OverviewDayPoint]) -> OverviewReport {
        let totalReq = days.reduce(0) { $0 + $1.requests }
        let totalTok = days.reduce(Int64(0)) { $0 + $1.totalTokens }
        let activeDays = days.filter { $0.requests > 0 || $0.totalTokens > 0 }.count
        return OverviewReport(
            range: range,
            sourceFilter: .all,
            summary: OverviewSummary(
                requests: totalReq,
                measuredRequests: totalReq,
                excludedRequests: 0,
                activeDays: activeDays,
                inputTokens: totalTok,
                outputTokens: 0,
                totalTokens: totalTok,
                cacheReadTokens: 0,
                cacheWriteTokens: 0,
                coverageRatio: 1.0,
                estimatedCostUsd: 10.0,
                ocxNativeCostUsd: 10.0,
                supplementedCostUsd: 0,
                agyEstimatedCostUsd: nil,
                actualSpendUsd: nil,
                unpricedTokens: 0,
                timedOutputTokens: 0,
                timedDurationMs: 0,
                throughputTokensPerSec: nil
            ),
            coverageBreakdown: OverviewCoverageBreakdown(
                reportedRequests: totalReq,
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

    private func createMinimalCodexDB(at path: String, threadCreatedAt: Int64) throws {
        var db: OpaquePointer?
        guard sqlite3_open(path, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "SQLiteTest", code: 1)
        }
        defer { sqlite3_close(db) }
        for sql in [
            "CREATE TABLE threads (id TEXT PRIMARY KEY, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, tokens_used INTEGER NOT NULL DEFAULT 0, model TEXT);",
            "INSERT INTO threads VALUES ('t1', \(threadCreatedAt), \(threadCreatedAt + 10), 5000, 'gpt-5.6-sol');"
        ] {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                throw NSError(domain: "SQLiteTest", code: 2)
            }
        }
    }

    @Test("F13 #4 & #12: Panel updatedAt, refreshing, and errors bind to codexTokenHistory across participatingSources, and 0-request models hide request count")
    func f13PanelStatusBindingsAndModelZeroRequests() {
        let baseTime = Date(timeIntervalSince1970: 1_796_522_400)
        let oldestOcx = baseTime.addingTimeInterval(-30)
        let newestCodexTokens = baseTime.addingTimeInterval(-5)
        let staleLegacyCodex = baseTime.addingTimeInterval(-5000)
        let staleUnusedClaude = baseTime.addingTimeInterval(-9000)
        let agyTime = baseTime.addingTimeInterval(-15)

        var snapshot = CoordinatorSnapshot()
        snapshot.ocxUsageAll = SourceFetchState(fetchedAt: oldestOcx, staleAfterSeconds: 300)
        snapshot.agyTokenHistory = SourceFetchState(fetchedAt: agyTime, staleAfterSeconds: 1800)
        snapshot.codexTokenHistory = SourceFetchState(
            fetchedAt: newestCodexTokens,
            lastError: .binaryNotFound(tool: "zstd"),
            staleAfterSeconds: 1800
        )
        snapshot.codexHistory = SourceFetchState(fetchedAt: staleLegacyCodex, lastError: nil, staleAfterSeconds: 1800)
        snapshot.claudeHistory = SourceFetchState(fetchedAt: staleUnusedClaude, staleAfterSeconds: 1800)

        let reportWithoutClaude = OverviewReport(
            range: .all,
            sourceFilter: .all,
            summary: OverviewSummary(
                requests: 1, measuredRequests: 1, excludedRequests: 0, activeDays: 1,
                inputTokens: 100, outputTokens: 0, totalTokens: 100, cacheReadTokens: 0, cacheWriteTokens: 0,
                coverageRatio: 1.0, estimatedCostUsd: 0.1, ocxNativeCostUsd: 0.1, supplementedCostUsd: 0,
                agyEstimatedCostUsd: nil, actualSpendUsd: nil, unpricedTokens: 0,
                timedOutputTokens: 0, timedDurationMs: 0, throughputTokensPerSec: nil
            ),
            coverageBreakdown: OverviewCoverageBreakdown(
                reportedRequests: 1, estimatedRequests: 0, unreportedRequests: 0, unsupportedRequests: 0, agyMeasuredSteps: 0
            ),
            days: [], models: [], providers: [], accounts: [], apps: [],
            hasLowCoverage: false, mayBeTruncated: false,
            participatingSources: [.ocx, .codex, .agy]
        )

        let updated = PanelUsageStatusHelper.updatedAt(for: .all, report: reportWithoutClaude, snapshot: snapshot)
        #expect(updated == oldestOcx)

        snapshot.codexHistory.isRefreshing = true
        snapshot.codexTokenHistory.isRefreshing = false
        #expect(!PanelUsageStatusHelper.isTabRefreshing(tab: .usage, range: .all, isComputingOverview: false, snapshot: snapshot))
        snapshot.codexHistory.isRefreshing = false
        snapshot.codexTokenHistory.isRefreshing = true
        #expect(PanelUsageStatusHelper.isTabRefreshing(tab: .usage, range: .all, isComputingOverview: false, snapshot: snapshot))

        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        let zhTooltip = PanelUsageStatusHelper.errorTooltip(tab: .usage, range: .all, snapshot: snapshot, locale: zh)
        #expect(zhTooltip?.contains("Codex 历史") == true)
        #expect(zhTooltip?.contains("zstd") == true)
        let enTooltip = PanelUsageStatusHelper.errorTooltip(tab: .usage, range: .all, snapshot: snapshot, locale: en)
        #expect(enTooltip?.contains("Codex History") == true)

        #expect(PanelUsageStatusHelper.formatPanelModelSecondaryText(
            requests: 0, requestsLabel: "0", tokensLabel: "25.0K", locale: zh
        ) == "25.0K")
        #expect(PanelUsageStatusHelper.formatPanelModelSecondaryText(
            requests: 12, requestsLabel: "12", tokensLabel: "25.0K", locale: zh
        ) == "12 次 · 25.0K")
        #expect(PanelUsageStatusHelper.formatPanelModelSecondaryText(
            requests: 1, requestsLabel: "1", tokensLabel: "25.0K", locale: en
        ) == "1 request · 25.0K")
        #expect(PanelUsageStatusHelper.formatPanelModelSecondaryText(
            requests: 12, requestsLabel: "12", tokensLabel: "25.0K", locale: en
        ) == "12 requests · 25.0K")
        #expect(PanelUsageStatusHelper.formatPanelRemainingModelsTitle(
            expanded: false, remainingCount: 3, totalRequests: 0, requestsLabel: "0", locale: zh
        ) == "其余 3 个模型")
        #expect(PanelUsageStatusHelper.formatPanelRemainingModelsTitle(
            expanded: false, remainingCount: 3, totalRequests: 7, requestsLabel: "7", locale: zh
        ) == "其余 3 个模型（7 次）")
        #expect(PanelUsageStatusHelper.formatPanelRemainingModelsTitle(
            expanded: false, remainingCount: 3, totalRequests: 7, requestsLabel: "7", locale: en
        ) == "3 other models (7 requests)")
    }

    @Test("F13 #7: PanelOverviewCache cancels stale B computation on same-range A -> B -> A race and gates display by expected key")
    @MainActor
    func f13PanelOverviewCacheSameRangeABARace() async {
        let tz = TimeZone(identifier: "UTC")!
        let keyA = OverviewCacheKey(
            ocxDataVersion: 1, codexDataVersion: 1, claudeDataVersion: 1, agyDataVersion: 1,
            range: .all, sourceFilter: .all, localDay: "2026-12-06", timeZoneIdentifier: tz.identifier
        )
        let keyB = OverviewCacheKey(
            ocxDataVersion: 2, codexDataVersion: 1, claudeDataVersion: 1, agyDataVersion: 1,
            range: .all, sourceFilter: .all, localDay: "2026-12-06", timeZoneIdentifier: tz.identifier
        )

        let startedB = AsyncStream<Void>.makeStream()
        let releaseB = AsyncStream<Void>.makeStream()

        let cache = PanelOverviewCache { key, _, _, _, _, _, timeZone, _ in
            if key == keyB {
                startedB.continuation.yield()
                var iter = releaseB.stream.makeAsyncIterator()
                _ = await iter.next()
                if Task.isCancelled { return nil }
            }
            let stub = makeTestReport(range: .all, participating: [.ocx])
            let visual = PanelUsageVisualData.build(from: stub, now: Date(), timeZone: timeZone)
            return PanelOverviewCachedEntry(key: key, report: stub, visualData: visual)
        }

        let taskA = cache.ensureCurrent(key: keyA, ocx: nil, codex: nil, claude: nil, agy: nil, timeZone: tz)
        await taskA?.value
        #expect(cache.displayedEntry(for: .all, expectedKey: keyA)?.key == keyA)

        let taskB = cache.ensureCurrent(key: keyB, ocx: nil, codex: nil, claude: nil, agy: nil, timeZone: tz)
        var startIter = startedB.stream.makeAsyncIterator()
        _ = await startIter.next()
        #expect(cache.isLoading(for: .all, expectedKey: keyB))
        #expect(cache.displayedEntry(for: .all, expectedKey: keyA)?.key == keyA)
        #expect(cache.displayedEntry(for: .all, expectedKey: keyB)?.key == keyA)

        let hitTask = cache.ensureCurrent(key: keyA, ocx: nil, codex: nil, claude: nil, agy: nil, timeZone: tz)
        #expect(hitTask == nil)
        #expect(taskB?.isCancelled == true)
        #expect(!cache.hasActiveTask(for: .all))
        #expect(!cache.isLoading(for: .all, expectedKey: keyA))
        #expect(cache.displayedEntry(for: .all, expectedKey: keyA)?.key == keyA)
        #expect(cache.displayedEntry(for: .all, expectedKey: keyB)?.key == keyA)

        releaseB.continuation.yield()
        await taskB?.value
        #expect(cache.displayedEntry(for: .all, expectedKey: keyA)?.key == keyA)
        #expect(cache.displayedEntry(for: .all, expectedKey: keyB)?.key == keyA)
    }

    @Test("PanelOverviewCache keeps showing the same view while a newer data version computes and never shows another day")
    @MainActor
    func panelOverviewCacheKeepsSameViewWhileRecomputing() async {
        let tz = TimeZone(identifier: "UTC")!
        func key(version: UInt64, day: String) -> OverviewCacheKey {
            OverviewCacheKey(
                ocxDataVersion: version, agyDataVersion: 1,
                range: .sevenDays, sourceFilter: .all, localDay: day, timeZoneIdentifier: tz.identifier
            )
        }
        let cache = PanelOverviewCache { key, _, _, _, _, _, timeZone, _ in
            let stub = makeTestReport(range: key.range, participating: [.ocx])
            let visual = PanelUsageVisualData.build(from: stub, now: Date(), timeZone: timeZone)
            return PanelOverviewCachedEntry(key: key, report: stub, visualData: visual)
        }

        let first = key(version: 1, day: "2026-12-06")
        await cache.ensureCurrent(key: first, ocx: nil, codex: nil, claude: nil, agy: nil, timeZone: tz)?.value

        #expect(cache.displayedEntry(for: .sevenDays, expectedKey: key(version: 2, day: "2026-12-06"))?.key == first)
        #expect(cache.displayedEntry(for: .sevenDays, expectedKey: key(version: 2, day: "2026-12-07")) == nil)
        #expect(cache.displayedEntry(for: .thirtyDays, expectedKey: key(version: 1, day: "2026-12-06")) == nil)
    }

    private func makeTestReport(range: UsageRange, participating: [DataSourceKind]) -> OverviewReport {
        OverviewReport(
            range: range,
            sourceFilter: .all,
            summary: OverviewSummary(
                requests: 1, measuredRequests: 1, excludedRequests: 0, activeDays: 1,
                inputTokens: 10, outputTokens: 0, totalTokens: 10, cacheReadTokens: 0, cacheWriteTokens: 0,
                coverageRatio: 1.0, estimatedCostUsd: nil, ocxNativeCostUsd: nil, supplementedCostUsd: 0,
                agyEstimatedCostUsd: nil, actualSpendUsd: nil, unpricedTokens: 0,
                timedOutputTokens: 0, timedDurationMs: 0, throughputTokensPerSec: nil
            ),
            coverageBreakdown: OverviewCoverageBreakdown(
                reportedRequests: 1, estimatedRequests: 0, unreportedRequests: 0, unsupportedRequests: 0, agyMeasuredSteps: 0
            ),
            days: [], models: [], providers: [], accounts: [], apps: [],
            hasLowCoverage: false, mayBeTruncated: false,
            participatingSources: participating
        )
    }

    @Test("F14 #9: buildBarTopLabels thresholds by non-zero bar count <= 14 while keeping original moving-average indices")
    func f14BarTopLabelsNonZeroThresholdAndOriginalMovingAvgIndex() {
        let baseDate = Date(timeIntervalSince1970: 1_796_083_200)
        var sparseSlots: [(id: String, date: Date, totalTokens: Int64)] = []
        var movingAvg: [Double] = []
        for idx in 0..<30 {
            let date = baseDate.addingTimeInterval(TimeInterval(idx * 86_400))
            let tokens: Int64 = (idx >= 22 && idx < 28) ? Int64((idx - 21) * 100) : 0
            sparseSlots.append((id: "d\(idx)", date: date, totalTokens: tokens))
            movingAvg.append(idx == 23 ? 210.0 : 0.0)
        }

        let sparseLabels = PanelUsageVisualData.buildBarTopLabels(
            slots: sparseSlots,
            movingAverageValues: movingAvg,
            yUpperBound: 1_000,
            plotHeight: 160
        )
        #expect(sparseLabels.count == 6)
        let idx23Label = sparseLabels.first { $0.id == "d23" }
        #expect(idx23Label != nil)
        #expect((idx23Label?.yAnchor ?? 0) > 200)

        var denseSlots = sparseSlots
        for idx in 0..<15 {
            denseSlots[idx].totalTokens = Int64((idx + 1) * 10)
        }
        denseSlots[27].totalTokens = 600
        let denseLabels = PanelUsageVisualData.buildBarTopLabels(
            slots: denseSlots,
            movingAverageValues: movingAvg,
            yUpperBound: 1_000,
            plotHeight: 160
        )
        #expect(denseLabels.count == 1)
        #expect(denseLabels.first?.id == "d27")
    }

    @Test("F14 #10: OverviewReportCache.cancelInFlight cancels running task, keeps cached entries, and honors cooperative cancellation")
    @MainActor
    func f14CancelInFlightPreservesCompletedCacheAndCooperatesWithBuild() async {
        let tz = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_558_400)
        let keyA = OverviewCacheKey(
            ocxDataVersion: 1, codexDataVersion: 0, claudeDataVersion: 0, agyDataVersion: 0,
            range: .all, sourceFilter: .all, ocxSurface: .all, localDay: "2026-12-06", timeZoneIdentifier: tz.identifier
        )
        let keyB = OverviewCacheKey(
            ocxDataVersion: 1, codexDataVersion: 0, claudeDataVersion: 0, agyDataVersion: 0,
            range: .thirtyDays, sourceFilter: .ocx, ocxSurface: .all, localDay: "2026-12-06", timeZoneIdentifier: tz.identifier
        )

        let startedB = AsyncStream.makeStream(of: Void.self)
        let releaseB = AsyncStream.makeStream(of: Void.self)

        let cache = OverviewReportCache { key, _, _, _, _, now, tz in
            if key == keyB {
                startedB.continuation.yield()
                var iter = releaseB.stream.makeAsyncIterator()
                _ = await iter.next()
                if Task.isCancelled { return nil }
            }
            let report = OverviewReport.build(ocx: nil, agy: nil, range: key.range, sourceFilter: key.sourceFilter, now: now, timeZone: tz)
            let charts = OverviewChartData.build(from: report, now: now, timeZone: tz)
            return OverviewCachedBundle(key: key, report: report, chartData: charts)
        }

        let tA = cache.ensureCurrent(key: keyA, ocx: nil, codex: nil, claude: nil, agy: nil, now: now, timeZone: tz)
        await tA?.value
        #expect(cache.bundlesByKey[keyA] != nil)

        let tB = cache.ensureCurrent(key: keyB, ocx: nil, codex: nil, claude: nil, agy: nil, now: now, timeZone: tz)
        var iter = startedB.stream.makeAsyncIterator()
        _ = await iter.next()
        #expect(cache.hasActiveTask)

        cache.cancelInFlight()
        #expect(tB?.isCancelled == true)
        #expect(!cache.hasActiveTask)
        #expect(!cache.isLoading)
        #expect(cache.targetKey == nil)
        #expect(cache.bundlesByKey[keyA] != nil)

        releaseB.continuation.yield()
        await tB?.value
        #expect(cache.bundlesByKey[keyB] == nil)

        let sampleDays = (1...20).map { i in
            OverviewDayPoint(
                date: String(format: "2026-11-%02d", i),
                requests: 1,
                measuredRequests: 1,
                totalTokens: 100,
                estimatedCostUsd: 0.1,
                tokensByFamily: [.claude: 100]
            )
        }
        let sampleOcx = UsageReport(
            range: .thirtyDays,
            surface: .all,
            generatedAt: now,
            summary: UsageSummary(
                requests: 20, measuredRequests: 20, unreportedRequests: 0,
                inputTokens: 2000, outputTokens: 0, cachedInputTokens: 0,
                cacheCreationInputTokens: 0, reasoningOutputTokens: 0,
                totalTokens: 2000, coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: sampleDays.map { UsageDayPoint(date: $0.date, requests: 1, measuredRequests: 1, totalTokens: 100) },
            models: [UsageModelRow(provider: .anthropic, model: "claude-opus-4-6", requests: 20, inputTokens: 2000, outputTokens: 0, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, totalTokens: 2000)],
            providers: [],
            apps: [],
            accounts: []
        )
        let cancelTask = Task.detached { () -> (OverviewReport, OverviewChartData) in
            withUnsafeCurrentTask { $0?.cancel() }
            let rep = OverviewReport.build(ocx: sampleOcx, agy: nil, range: .thirtyDays, sourceFilter: .ocx, now: now, timeZone: tz)
            let charts = OverviewChartData.build(from: rep, now: now, timeZone: tz)
            return (rep, charts)
        }
        let (cancelledRep, cancelledCharts) = await cancelTask.value
        #expect(cancelledRep.days.isEmpty)
        #expect(cancelledRep.models.isEmpty)
        #expect(cancelledCharts.dailyBarPoints.isEmpty)
    }
}

private actor StubAllRangeOcxClient: OcxDataClient {
    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] { [] }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        let days: [UsageDayPoint] = range == .all
            ? [UsageDayPoint(date: "2026-07-25", requests: 1, measuredRequests: 1, totalTokens: 100)]
            : []
        return UsageReport(
            range: range,
            surface: surface,
            generatedAt: Date(),
            summary: UsageSummary(
                requests: 1,
                measuredRequests: 1,
                unreportedRequests: 0,
                inputTokens: 100,
                outputTokens: 0,
                cachedInputTokens: 0,
                cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0,
                totalTokens: 100,
                coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: days,
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
    }
}

private actor StubAgyClient: AgyDataClient {
    func fetchAccounts() async throws -> [QuotaAccount] { [] }
    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        throw SourceError.binaryNotFound(tool: "agy")
    }
}
