import Foundation
import Testing
@testable import QuotaCore

@Suite("Overview Report")
struct OverviewReportTests {
    @Test("Merges ocx + agy totals, weighted throughput, four tables, and coverage breakdown")
    func mergesOcxAndAgyWithWeightedThroughput() throws {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_558_400)

        let ocxJSON = """
        {
          "range": "all",
          "surface": "all",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": {
            "requests": 100,
            "measuredRequests": 80,
            "reportedRequests": 70,
            "estimatedRequests": 10,
            "unreportedRequests": 15,
            "unsupportedRequests": 5,
            "pricedRequests": 75,
            "unpricedRequests": 5,
            "unmeteredRequests": 20,
            "inputTokens": 9000,
            "outputTokens": 1000,
            "cachedInputTokens": 4000,
            "cacheReadInputTokens": 4000,
            "cacheCreationInputTokens": 500,
            "reasoningOutputTokens": 100,
            "totalTokens": 10000,
            "coverageRatio": 0.8,
            "estimatedCostUsd": 12.5,
            "throughputOutputTokens": 1000,
            "throughputDurationMs": 20000,
            "throughputTokensPerSec": 50.0
          },
          "days": [
            {
              "date": "2026-12-05",
              "requests": 40,
              "measuredRequests": 30,
              "reportedRequests": 30,
              "totalTokens": 4000,
              "estimatedCostUsd": 5.0,
              "models": [
                {
                  "provider": "anthropic",
                  "model": "claude-opus-5-5",
                  "requests": 40,
                  "measuredRequests": 30,
                  "inputTokens": 3600,
                  "outputTokens": 400,
                  "cacheReadInputTokens": 1500,
                  "cacheCreationInputTokens": 200,
                  "totalTokens": 4000,
                  "estimatedCostUsd": 5.0
                }
              ]
            },
            {
              "date": "2026-12-06",
              "requests": 60,
              "measuredRequests": 50,
              "reportedRequests": 40,
              "totalTokens": 6000,
              "estimatedCostUsd": 7.5,
              "models": [
                {
                  "provider": "deepseek",
                  "model": "deepseek-v4-flash",
                  "requests": 60,
                  "measuredRequests": 50,
                  "inputTokens": 5400,
                  "outputTokens": 600,
                  "cacheReadInputTokens": 2500,
                  "cacheCreationInputTokens": 300,
                  "totalTokens": 6000,
                  "estimatedCostUsd": 7.5
                }
              ]
            },
            {
              "date": "2026-12-04",
              "requests": 0,
              "measuredRequests": 0,
              "reportedRequests": 0,
              "totalTokens": 0
            }
          ],
          "models": [
            {
              "provider": "anthropic",
              "model": "claude-opus-5-5",
              "requests": 30,
              "measuredRequests": 25,
              "pricedRequests": 25,
              "unpricedRequests": 5,
              "inputTokens": 2800,
              "outputTokens": 200,
              "cacheReadInputTokens": 1500,
              "cacheCreationInputTokens": 200,
              "totalTokens": 3000,
              "throughputTokensPerSec": 100.0,
              "estimatedCostUsd": 4.0
            },
            {
              "provider": "anthropic2",
              "model": "claude-opus-5-5-high",
              "requests": 10,
              "measuredRequests": 5,
              "pricedRequests": 5,
              "unpricedRequests": 5,
              "inputTokens": 800,
              "outputTokens": 200,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 0,
              "totalTokens": 1000,
              "throughputTokensPerSec": 50.0,
              "estimatedCostUsd": 1.0
            },
            {
              "provider": "deepseek",
              "model": "deepseek-v4-flash",
              "requests": 60,
              "measuredRequests": 50,
              "pricedRequests": 45,
              "unpricedRequests": 15,
              "inputTokens": 5400,
              "outputTokens": 600,
              "cacheReadInputTokens": 2500,
              "cacheCreationInputTokens": 300,
              "totalTokens": 6000,
              "throughputTokensPerSec": 60.0,
              "estimatedCostUsd": 7.5
            }
          ],
          "providers": [
            {
              "provider": "anthropic",
              "requests": 30,
              "measuredRequests": 25,
              "pricedRequests": 25,
              "unpricedRequests": 5,
              "inputTokens": 2800,
              "outputTokens": 200,
              "cacheReadInputTokens": 1500,
              "cacheCreationInputTokens": 200,
              "totalTokens": 3000,
              "throughputTokensPerSec": 100.0,
              "shareRatio": 0.3,
              "estimatedCostUsd": 4.0
            },
            {
              "provider": "anthropic2",
              "requests": 10,
              "measuredRequests": 5,
              "pricedRequests": 5,
              "unpricedRequests": 5,
              "inputTokens": 800,
              "outputTokens": 200,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 0,
              "totalTokens": 1000,
              "throughputTokensPerSec": 50.0,
              "shareRatio": 0.1,
              "estimatedCostUsd": 1.0
            },
            {
              "provider": "deepseek",
              "requests": 60,
              "measuredRequests": 50,
              "pricedRequests": 45,
              "unpricedRequests": 15,
              "inputTokens": 5400,
              "outputTokens": 600,
              "cacheReadInputTokens": 2500,
              "cacheCreationInputTokens": 300,
              "totalTokens": 6000,
              "throughputTokensPerSec": 60.0,
              "shareRatio": 0.6,
              "estimatedCostUsd": 7.5
            }
          ],
          "apps": [
            { "client": "codex", "requests": 100, "measuredRequests": 80, "pricedRequests": 75, "unpricedRequests": 25, "totalTokens": 10000, "shareRatio": 1.0, "estimatedCostUsd": 12.5 }
          ],
          "accounts": [
            { "accountLogLabel": "alice@example.com", "ambiguous": false, "requests": 100, "measuredAttempts": 80, "pricedAttempts": 75, "unpricedAttempts": 5, "unmeteredAttempts": 20, "totalTokens": 10000, "usageCoverageRatio": 0.8, "estimatedCostUsd": 12.5 }
          ]
        }
        """

        let ocxReport = try OcxUsageMapper.map(jsonData: Data(ocxJSON.utf8), expectedRange: .all, timeZone: utc)
        let agySummary = AgyTokenHistorySummary(
            totals: AgyTokenTotals(
                steps: 20,
                nonCachedInputTokens: 1_500,
                outputTokens: 600,
                cacheReadTokens: 2_900,
                cacheWriteTokens: 100,
                thinkingTokens: 80,
                timedOutputTokens: 600,
                timedDurationMs: 5_000,
                estimatedCostUsd: 3.5,
                unpricedTokens: 0,
                unpricedSteps: 0
            ),
            span: DateSpan(start: "2026-12-03", end: "2026-12-06"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [
                AgyTokenModelRow(
                    model: "claude-opus-5-5-xhigh",
                    steps: 10,
                    nonCachedInputTokens: 500,
                    outputTokens: 400,
                    cacheReadTokens: 1_100,
                    cacheWriteTokens: 0,
                    thinkingTokens: 0,
                    timedOutputTokens: 400,
                    timedDurationMs: 2_000,
                    estimatedCostUsd: 2.0
                ),
                AgyTokenModelRow(
                    model: "gemini-4-hydrogen",
                    steps: 10,
                    nonCachedInputTokens: 1_000,
                    outputTokens: 200,
                    cacheReadTokens: 1_800,
                    cacheWriteTokens: 100,
                    thinkingTokens: 80,
                    timedOutputTokens: 200,
                    timedDurationMs: 3_000,
                    estimatedCostUsd: 1.5
                )
            ],
            dailyByDate: [
                AgyTokenDayPoint(
                    date: "2026-12-03",
                    steps: 10,
                    nonCachedInputTokens: 1_000,
                    outputTokens: 200,
                    cacheReadTokens: 1_800,
                    cacheWriteTokens: 100,
                    thinkingTokens: 80,
                    timedOutputTokens: 200,
                    timedDurationMs: 3_000,
                    estimatedCostUsd: 1.5,
                    models: [
                        AgyTokenModelRow(
                            model: "gemini-4-hydrogen",
                            steps: 10,
                            nonCachedInputTokens: 1_000,
                            outputTokens: 200,
                            cacheReadTokens: 1_800,
                            cacheWriteTokens: 100,
                            thinkingTokens: 80,
                            timedOutputTokens: 200,
                            timedDurationMs: 3_000,
                            estimatedCostUsd: 1.5
                        )
                    ]
                ),
                AgyTokenDayPoint(
                    date: "2026-12-06",
                    steps: 10,
                    nonCachedInputTokens: 500,
                    outputTokens: 400,
                    cacheReadTokens: 1_100,
                    cacheWriteTokens: 0,
                    thinkingTokens: 0,
                    timedOutputTokens: 400,
                    timedDurationMs: 2_000,
                    estimatedCostUsd: 2.0,
                    models: [
                        AgyTokenModelRow(
                            model: "claude-opus-5-5-xhigh",
                            steps: 10,
                            nonCachedInputTokens: 500,
                            outputTokens: 400,
                            cacheReadTokens: 1_100,
                            cacheWriteTokens: 0,
                            thinkingTokens: 0,
                            timedOutputTokens: 400,
                            timedDurationMs: 2_000,
                            estimatedCostUsd: 2.0
                        )
                    ]
                )
            ]
        )

        let report = OverviewReport.build(ocx: ocxReport, agy: agySummary, range: .all, sourceFilter: .all, now: now, timeZone: utc)

        #expect(report.summary.requests == 120)
        #expect(report.summary.measuredRequests == 100)
        #expect(report.summary.excludedRequests == 25)
        #expect(report.summary.activeDays == 3)
        #expect(abs(report.summary.coverageRatio - (100.0 / 120.0)) < 1e-9)

        #expect(report.summary.inputTokens == 13_400)
        #expect(report.summary.outputTokens == 1_600)
        #expect(report.summary.totalTokens == 15_000)
        #expect(report.summary.cacheReadTokens == 6_900)
        #expect(report.summary.cacheWriteTokens == 600)

        #expect(abs((report.summary.estimatedCostUsd ?? 0) - 16.0) < 1e-9)
        #expect(abs((report.summary.actualSpendUsd ?? 0) - 7.5) < 1e-9)

        #expect(report.summary.timedOutputTokens == 1_600)
        #expect(report.summary.timedDurationMs == 25_000)
        #expect(abs((report.summary.throughputTokensPerSec ?? 0) - 64.0) < 1e-9)

        let opus = try #require(report.models.first { $0.key == "claude-opus-5-5" })
        #expect(opus.requests == 50)
        #expect(opus.measuredRequests == 40)
        #expect(opus.excludedRequests == 10)
        #expect(opus.totalTokens == 6_000)
        #expect(abs(opus.shareRatio - (6000.0 / 15000.0)) < 1e-9)
        #expect(abs((opus.throughputTokensPerSec ?? 0) - 100.0) < 1e-9)

        let anthropicProv = try #require(report.providers.first { $0.key == "anthropic" })
        #expect(anthropicProv.displayName == "Anthropic")
        #expect(anthropicProv.requests == 40)
        #expect(anthropicProv.logoKey == "claude")
        #expect(abs((anthropicProv.throughputTokensPerSec ?? 0) - (400.0 / 6.0)) < 1e-6)

        let agyProv = try #require(report.providers.first { $0.key == "agy" })
        #expect(agyProv.displayName == "agy")
        #expect(agyProv.requests == 20)
        #expect(agyProv.measuredRequests == 20)
        #expect(agyProv.logoKey == "antigravity")
        #expect(abs((agyProv.throughputTokensPerSec ?? 0) - 120.0) < 1e-9)

        #expect(report.accounts.count == 1)
        #expect(report.accounts[0].displayName == "a***e")
        #expect(!report.accounts[0].displayName.contains("@"))
        #expect(report.accounts[0].excludedRequests == 25)

        let codexApp = try #require(report.apps.first { $0.key == "codex" })
        #expect(codexApp.displayName == "Codex")
        #expect(codexApp.logoKey == "codex")
        #expect(codexApp.throughputTokensPerSec == nil)
        let agyApp = try #require(report.apps.first { $0.key == "agy" })
        #expect(agyApp.displayName == "agy")
        #expect(agyApp.logoKey == "antigravity")
        #expect(abs((agyApp.throughputTokensPerSec ?? 0) - 120.0) < 1e-9)

        #expect(report.coverageBreakdown.reportedRequests == 70)
        #expect(report.coverageBreakdown.estimatedRequests == 10)
        #expect(report.coverageBreakdown.unreportedRequests == 15)
        #expect(report.coverageBreakdown.unsupportedRequests == 5)
        #expect(report.coverageBreakdown.agyMeasuredSteps == 20)
        #expect(report.coverageBreakdown.totalRequests == 120)

        let ocxOnly = OverviewReport.build(ocx: ocxReport, agy: agySummary, range: .all, sourceFilter: .ocx, now: now, timeZone: utc)
        #expect(ocxOnly.summary.requests == 100)
        #expect(ocxOnly.summary.measuredRequests == 80)
        #expect(abs((ocxOnly.summary.throughputTokensPerSec ?? 0) - 50.0) < 1e-9)
        #expect(ocxOnly.coverageBreakdown.agyMeasuredSteps == 0)
        #expect(ocxOnly.providers.contains { $0.key == "agy" } == false)
        #expect(ocxOnly.apps.contains { $0.key == "agy" } == false)

        let agyOnly = OverviewReport.build(ocx: ocxReport, agy: agySummary, range: .all, sourceFilter: .agy, now: now, timeZone: utc)
        #expect(agyOnly.summary.requests == 20)
        #expect(agyOnly.summary.measuredRequests == 20)
        #expect(abs(agyOnly.summary.coverageRatio - 1.0) < 1e-9)
        #expect(abs((agyOnly.summary.throughputTokensPerSec ?? 0) - 120.0) < 1e-9)
        #expect(agyOnly.accounts.isEmpty)
        #expect(agyOnly.providers.map(\.key) == ["agy"])
        #expect(agyOnly.apps.map(\.key) == ["agy"])
        #expect(agyOnly.coverageBreakdown.reportedRequests == 0)
        #expect(agyOnly.coverageBreakdown.agyMeasuredSteps == 20)

        let todayOnly = OverviewReport.build(ocx: ocxReport, agy: agySummary, range: .today, sourceFilter: .all, now: now, timeZone: utc)
        #expect(todayOnly.summary.requests == 70)
        #expect(todayOnly.summary.activeDays == 1)
        #expect(todayOnly.models.contains { $0.key == "gemini-4-hydrogen" } == false)
        #expect(todayOnly.models.contains { $0.key == "claude-opus-5-5" } == true)
    }

    @Test("Synthetic fixtures ocx-usage-all build accurate OverviewReport totals, coverage, and speed")
    func fixturesOverviewReport() throws {
        let allReport = try OcxUsageMapper.map(jsonData: FixtureLoader.loadData("ocx-usage-all.json"), expectedRange: .all)
        let overviewAll = OverviewReport.build(ocx: allReport, agy: nil, range: .all, sourceFilter: .ocx)

        #expect(overviewAll.summary.requests == 77)
        #expect(overviewAll.summary.measuredRequests == 74)
        #expect(overviewAll.summary.activeDays == 10)
        #expect(overviewAll.summary.excludedRequests == 16)
        #expect(overviewAll.summary.cacheReadTokens == 1_680_000)
        #expect(overviewAll.summary.cacheWriteTokens == 95_000)
        #expect(abs((overviewAll.summary.throughputTokensPerSec ?? 0) - 50) < 1e-6)
        #expect(overviewAll.coverageBreakdown.reportedRequests == 72)
        #expect(overviewAll.coverageBreakdown.estimatedRequests == 2)
        #expect(overviewAll.coverageBreakdown.unreportedRequests == 3)
        #expect(overviewAll.coverageBreakdown.unsupportedRequests == 0)
        #expect(overviewAll.coverageBreakdown.agyMeasuredSteps == 0)
        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        #expect(overviewAll.apps.contains { $0.localizedDisplayName(locale: zh) == "未归类" && $0.localizedDisplayName(locale: en) == "Unclassified" && $0.excludedRequests == 5 })
        #expect(overviewAll.apps.contains { $0.displayName == "Codex" && $0.excludedRequests == 11 })
        #expect(overviewAll.providers.contains { $0.key == "anthropic" && $0.logoKey == "claude" })
        #expect(overviewAll.providers.contains { $0.key == "deepseek" && $0.logoKey == nil })
    }

    @Test("F4 #9: OverviewReport.build and UsageMerger.merge saturate extreme Int64/Int sums cleanly without overflow")
    func f4_9_saturatingOverflowProtectionInMergeAndOverview() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let intMaxMinusOne = Int.max - 1
        let json = """
        {
          "range": "all",
          "surface": "all",
          "generatedAt": 1796558400000,
          "summary": {
            "requests": \(intMaxMinusOne),
            "measuredRequests": \(intMaxMinusOne),
            "reportedRequests": 0,
            "estimatedRequests": \(intMaxMinusOne),
            "inputTokens": 0,
            "outputTokens": 0,
            "totalTokens": \(Int64.max)
          },
          "days": [
            {
              "date": "2026-12-06",
              "requests": \(intMaxMinusOne),
              "measuredRequests": \(intMaxMinusOne),
              "totalTokens": \(Int64.max),
              "models": [
                {
                  "provider": "cursor",
                  "model": "auto-intelligence",
                  "requests": \(intMaxMinusOne),
                  "totalTokens": \(Int64.max)
                }
              ]
            }
          ],
          "models": [
            {
              "provider": "cursor",
              "model": "auto-intelligence",
              "requests": \(intMaxMinusOne),
              "totalTokens": \(Int64.max)
            }
          ],
          "providers": [
            {
              "provider": "cursor",
              "requests": \(intMaxMinusOne),
              "totalTokens": \(Int64.max)
            }
          ]
        }
        """
        let ocxReport = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .all, timeZone: utc)
        #expect(ocxReport.summary.unpricedTokens == Int64.max)

        let agySummary = AgyTokenHistorySummary(
            totals: AgyTokenTotals(
                steps: 100,
                nonCachedInputTokens: Int64.max / 2,
                outputTokens: Int64.max / 2,
                cacheReadTokens: Int64.max / 2,
                cacheWriteTokens: 0,
                thinkingTokens: 0,
                timedOutputTokens: 0,
                timedDurationMs: 0,
                estimatedCostUsd: nil,
                unpricedTokens: Int64.max,
                unpricedSteps: 100
            ),
            span: DateSpan(start: "2026-12-06", end: "2026-12-06"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [
                AgyTokenModelRow(
                    model: "unknown-experimental",
                    steps: 100,
                    nonCachedInputTokens: Int64.max / 2,
                    outputTokens: Int64.max / 2,
                    cacheReadTokens: Int64.max / 2,
                    cacheWriteTokens: 0,
                    thinkingTokens: 0,
                    timedOutputTokens: 0,
                    timedDurationMs: 0,
                    estimatedCostUsd: nil
                )
            ],
            dailyByDate: [
                AgyTokenDayPoint(
                    date: "2026-12-06",
                    steps: 100,
                    nonCachedInputTokens: Int64.max / 2,
                    outputTokens: Int64.max / 2,
                    cacheReadTokens: Int64.max / 2,
                    cacheWriteTokens: 0,
                    thinkingTokens: 0,
                    timedOutputTokens: 0,
                    timedDurationMs: 0,
                    estimatedCostUsd: nil,
                    models: []
                )
            ]
        )

        let merged = try #require(UsageMerger.merge(ocx: ocxReport, agy: agySummary, range: .all, timeZone: utc))
        #expect(merged.summary.totalTokens == Int64.max)
        #expect(merged.summary.unpricedTokens == Int64.max)
        #expect(merged.summary.requests == Int.max)

        let overview = OverviewReport.build(
            ocx: ocxReport,
            agy: agySummary,
            range: .all,
            sourceFilter: .all,
            now: Date(),
            timeZone: utc
        )
        #expect(overview.summary.totalTokens == Int64.max)
        #expect(overview.summary.unpricedTokens == Int64.max)
        #expect(overview.summary.requests == Int.max)
        #expect(overview.coverageBreakdown.totalRequests == Int.max)
    }

    @Test("F7 #1: Path-bearing pool labels, apps, models, and providers are redacted in Overview table rows")
    func f7PathLabelsRedactedInOverviewTables() throws {
        let json = """
        {
          "range": "all",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 3, "measuredRequests": 3, "reportedRequests": 3, "estimatedRequests": 0, "unreportedRequests": 0, "unsupportedRequests": 0, "inputTokens": 300, "outputTokens": 150, "cachedInputTokens": 0, "totalTokens": 450, "coverageRatio": 1.0 },
          "models": [
            { "provider": "/Users/demo/private/client", "model": "~/x/y", "requests": 2, "measuredRequests": 2, "inputTokens": 200, "outputTokens": 100, "cacheReadInputTokens": 0, "cacheCreationInputTokens": 0, "totalTokens": 300 },
            { "provider": "file:///Users/demo/a", "model": "file:///Users/demo/a", "requests": 1, "measuredRequests": 1, "inputTokens": 100, "outputTokens": 50, "cacheReadInputTokens": 0, "cacheCreationInputTokens": 0, "totalTokens": 150 }
          ],
          "providers": [
            { "provider": "/Users/demo/private/client", "requests": 2, "measuredRequests": 2, "totalTokens": 300, "shareRatio": 0.67 },
            { "provider": "file:///Users/demo/a", "requests": 1, "measuredRequests": 1, "totalTokens": 150, "shareRatio": 0.33 }
          ],
          "apps": [
            { "client": "/Users/demo/private/client", "requests": 2, "measuredRequests": 2, "totalTokens": 300, "shareRatio": 0.67 },
            { "client": "~/x/y", "requests": 1, "measuredRequests": 1, "totalTokens": 150, "shareRatio": 0.33 }
          ],
          "accounts": [
            { "accountLogLabel": "file:///Users/demo/a", "requests": 3, "measuredAttempts": 3, "totalTokens": 450, "usageCoverageRatio": 1.0 }
          ]
        }
        """
        let ocx = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .all)
        let overview = OverviewReport.build(ocx: ocx, agy: nil, range: .all, sourceFilter: .ocx, now: Date(), timeZone: .current)
        let encoded = String(data: try JSONEncoder().encode(overview), encoding: .utf8) ?? ""
        for leaked in ["/Users/demo", "~/x/y", "file:///Users"] {
            #expect(!encoded.contains(leaked))
        }
        #expect(overview.apps.allSatisfy { $0.displayName == TextSanitizer.pathRedactedPlaceholder })
        #expect(overview.accounts.allSatisfy { $0.displayName == TextSanitizer.pathRedactedPlaceholder })
    }

    @Test("F7 #2: Overview summary throughput requires paired tokens+duration and extreme model speed 1e-18 never traps")
    func f7ThroughputSummaryStrictAndModelBoundsSafe() {
        let now = Date(timeIntervalSince1970: 1_796_522_400)
        let utc = TimeZone(identifier: "UTC")!
        let ocx = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: now,
            summary: UsageSummary(
                requests: 1,
                measuredRequests: 1,
                unreportedRequests: 0,
                inputTokens: 100,
                outputTokens: 1_000,
                cachedInputTokens: 0,
                cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0,
                totalTokens: 1_100,
                coverageRatio: 1.0,
                throughputOutputTokens: 0,
                throughputDurationMs: 0,
                throughputTokensPerSec: 88.0
            ),
            truncation: UsageTruncationFlags(),
            days: [],
            models: [
                UsageModelRow(
                    provider: .openai,
                    model: "gpt-6.2-sol",
                    requests: 1,
                    measuredRequests: 1,
                    inputTokens: 100,
                    outputTokens: 1_000_000,
                    cacheReadInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    totalTokens: 1_000_100,
                    throughputTokensPerSec: 1e-18
                )
            ],
            providers: [],
            apps: [],
            accounts: []
        )

        #expect(ocx.summary.effectiveThroughputTiming == nil)
        #expect(ocx.models[0].effectiveThroughputTiming == nil)

        let agy = AgyTokenHistorySummary(
            totals: AgyTokenTotals(
                steps: 2,
                nonCachedInputTokens: 100,
                outputTokens: 200,
                cacheReadTokens: 0,
                thinkingTokens: 0,
                timedOutputTokens: 200,
                timedDurationMs: 2_000
            ),
            span: DateSpan(start: "2026-12-06", end: "2026-12-06"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [],
            dailyByDate: []
        )

        let ocxOnly = OverviewReport.build(ocx: ocx, agy: nil, range: .all, sourceFilter: .ocx, now: now, timeZone: utc)
        #expect(ocxOnly.summary.throughputTokensPerSec == nil)
        #expect(ocxOnly.models.first?.throughputTokensPerSec == nil)

        let combined = OverviewReport.build(ocx: ocx, agy: agy, range: .all, sourceFilter: .all, now: now, timeZone: utc)
        #expect(combined.summary.timedOutputTokens == 200)
        #expect(combined.summary.timedDurationMs == 2_000)
        #expect(abs((combined.summary.throughputTokensPerSec ?? 0) - 100.0) < 1e-9)
    }

    @Test("F7 #3: Expired rolling ocx report filters by allowedDates when days exist and omits ocx when days are empty")
    func f7ExpiredRollingOcxFilteringAndOmission() {
        let utc = TimeZone(identifier: "UTC")!
        let day5 = Date(timeIntervalSince1970: 1_796_472_000)
        let day7 = Date(timeIntervalSince1970: 1_796_644_800)

        let staleEmptyDays = UsageReport(
            range: .sevenDays,
            surface: .all,
            generatedAt: day5,
            generatedLocalDay: "2026-12-05",
            generatedTimeZoneIdentifier: "UTC",
            summary: UsageSummary(
                requests: 50, measuredRequests: 50, unreportedRequests: 0,
                inputTokens: 500, outputTokens: 200, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 700, coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: [],
            models: [], providers: [], apps: [], accounts: []
        )
        let omittedOverview = OverviewReport.build(ocx: staleEmptyDays, agy: nil, range: .sevenDays, sourceFilter: .all, now: day7, timeZone: utc)
        #expect(omittedOverview.summary.totalTokens == 0)
        #expect(omittedOverview.summary.requests == 0)

        let staleWithDays = UsageReport(
            range: .sevenDays,
            surface: .all,
            generatedAt: day5,
            generatedLocalDay: "2026-12-05",
            generatedTimeZoneIdentifier: "UTC",
            summary: UsageSummary(
                requests: 99, measuredRequests: 99, unreportedRequests: 0,
                inputTokens: 900, outputTokens: 90, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 990, coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "2026-11-30", requests: 80, measuredRequests: 80, totalTokens: 800, models: []),
                UsageDayPoint(date: "2026-12-03", requests: 19, measuredRequests: 19, totalTokens: 190, models: [])
            ],
            models: [], providers: [], apps: [], accounts: []
        )
        let filteredOverview = OverviewReport.build(ocx: staleWithDays, agy: nil, range: .sevenDays, sourceFilter: .all, now: day7, timeZone: utc)
        #expect(filteredOverview.summary.requests == 19)
        #expect(filteredOverview.summary.totalTokens == 190)
        #expect(filteredOverview.days.map(\.date) == ["2026-12-03"])
    }

    @Test("F7 #4: Coverage breakdown distinguishes nil vs true 0 and surfaces unclassified deficit for legacy caches")
    func f7CoverageBreakdownMissingVsZeroAndLegacyDeficit() throws {
        let now = Date(timeIntervalSince1970: 1_796_522_400)
        let utc = TimeZone(identifier: "UTC")!

        let legacyJSON = """
        {
          "requests": 100,
          "measuredRequests": 80,
          "excludedRequests": 20,
          "inputTokens": 500,
          "outputTokens": 100,
          "cachedInputTokens": 0,
          "cacheCreationInputTokens": 0,
          "reasoningOutputTokens": 0,
          "totalTokens": 600,
          "coverageRatio": 0.8
        }
        """
        let legacySummary = try JSONDecoder().decode(UsageSummary.self, from: Data(legacyJSON.utf8))
        #expect(legacySummary.hasReportedRequests == false)
        #expect(legacySummary.hasUnsupportedRequests == false)

        let legacyOcx = UsageReport(
            range: .all, surface: .all, generatedAt: now, summary: legacySummary,
            truncation: UsageTruncationFlags(), days: [], models: [], providers: [], apps: [], accounts: []
        )
        let legacyOverview = OverviewReport.build(ocx: legacyOcx, agy: nil, range: .all, sourceFilter: .ocx, now: now, timeZone: utc)
        let cb = legacyOverview.coverageBreakdown
        #expect(cb.reportedRequestsOrNil == nil)
        #expect(cb.estimatedRequestsOrNil == nil)
        #expect(cb.unreportedRequestsOrNil == nil)
        #expect(cb.unsupportedRequestsOrNil == nil)
        #expect(cb.unclassifiedRequests == 100)
        #expect(cb.totalRequests == 100)
        #expect(cb.hasMissingCategories)

        let modernJSON = """
        {
          "requests": 100,
          "measuredRequests": 80,
          "reportedRequests": 70,
          "estimatedRequests": 10,
          "unreportedRequests": 20,
          "unsupportedRequests": 0,
          "excludedRequests": 20,
          "inputTokens": 500,
          "outputTokens": 100,
          "cachedInputTokens": 0,
          "cacheCreationInputTokens": 0,
          "reasoningOutputTokens": 0,
          "totalTokens": 600,
          "coverageRatio": 0.8
        }
        """
        let modernSummary = try JSONDecoder().decode(UsageSummary.self, from: Data(modernJSON.utf8))
        let modernOcx = UsageReport(
            range: .all, surface: .all, generatedAt: now, summary: modernSummary,
            truncation: UsageTruncationFlags(), days: [], models: [], providers: [], apps: [], accounts: []
        )
        let modernOverview = OverviewReport.build(ocx: modernOcx, agy: nil, range: .all, sourceFilter: .ocx, now: now, timeZone: utc)
        #expect(modernOverview.coverageBreakdown.unsupportedRequestsOrNil == 0)
        #expect(modernOverview.coverageBreakdown.unclassifiedRequests == 0)
        #expect(!modernOverview.coverageBreakdown.hasMissingCategories)
    }

    @Test("F7 #5 & #8: Cached chart bundle computes 12-month heatmap visible total separately from all-time total")
    func f7CachedBundleAndVisibleHeatmapTotal() {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_522_400)
        let ocx = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: now,
            summary: UsageSummary(
                requests: 15, measuredRequests: 15, unreportedRequests: 0,
                inputTokens: 1_000, outputTokens: 500, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 1_500, coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "2024-05-01", requests: 10, measuredRequests: 10, totalTokens: 1_000, models: []),
                UsageDayPoint(date: "2026-11-15", requests: 5, measuredRequests: 5, totalTokens: 500, models: [])
            ],
            models: [], providers: [], apps: [], accounts: []
        )
        let key = OverviewCacheKey(
            ocxDataVersion: 1,
            agyDataVersion: 0,
            range: .all,
            sourceFilter: .all,
            localDay: "2026-12-06",
            timeZoneIdentifier: "UTC"
        )
        let bundle = OverviewCachedBundle.build(key: key, ocx: ocx, agy: nil, now: now, timeZone: utc)
        #expect(bundle.report.summary.totalTokens == 1_500)
        #expect(bundle.chartData.heatmap.visibleTotalTokens == 500)
        let panel = PanelOverviewCachedEntry(key: key, report: bundle.report, visualData: bundle.chartData.trendData)
        #expect(panel.familyUsage == bundle.familyUsage)
        #expect(bundle.familyUsage.reduce(Int64(0)) { $0 + $1.tokens } == 1_500)
    }

    @Test("F9: OverviewReport merges all 4 sources, filters individually, excludes Claude requests, and handles empty 7d/30d gracefully")
    func f9FourSourceMergeAndFilters() {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_522_400)

        let ocx = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: now,
            snapshotWindowStart: Date(timeIntervalSince1970: 1_784_934_000),
            summary: UsageSummary(
                requests: 10, measuredRequests: 9,
                reportedRequests: 7, estimatedRequests: 2, unreportedRequests: 1, unsupportedRequests: 0,
                inputTokens: 1_000, outputTokens: 200, cachedInputTokens: 300, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 1_200, coverageRatio: 0.9,
                estimatedCostUsd: 2.50, ocxNativeCostUsd: 2.50, supplementedCostUsd: 0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "2026-12-05", requests: 10, measuredRequests: 9, totalTokens: 1_200, estimatedCostUsd: 2.50, models: [
                    UsageModelRow(provider: .openai, model: "gpt-5.6-sol", requests: 10, measuredRequests: 9, inputTokens: 1_000, outputTokens: 200, cacheReadInputTokens: 300, cacheCreationInputTokens: 0, totalTokens: 1_200, estimatedCostUsd: 2.50)
                ])
            ],
            models: [
                UsageModelRow(provider: .openai, model: "gpt-5.6-sol", requests: 10, measuredRequests: 9, inputTokens: 1_000, outputTokens: 200, cacheReadInputTokens: 300, cacheCreationInputTokens: 0, totalTokens: 1_200, estimatedCostUsd: 2.50)
            ],
            providers: [
                UsageProviderRow(provider: .openai, requests: 10, measuredRequests: 9, inputTokens: 1_000, outputTokens: 200, cacheReadInputTokens: 300, cacheCreationInputTokens: 0, totalTokens: 1_200, shareRatio: 1.0, estimatedCostUsd: 2.50)
            ],
            apps: [UsageAppRow(client: "ocx", requests: 10, measuredRequests: 9, totalTokens: 1_200, shareRatio: 1.0, estimatedCostUsd: 2.50)],
            accounts: [UsageAccountRow(id: "acct-1", accountLogLabel: "DemoPool", isAmbiguous: false, requests: 10, measuredAttempts: 9, totalTokens: 1_200, usageCoverageRatio: 0.9, estimatedCostUsd: 2.50)]
        )

        let codex = CodexRolloutHistorySummary(
            cutoffDate: Date(timeIntervalSince1970: 1_784_934_000),
            totals: CodexRolloutTotals(requests: 5, nonCachedInputTokens: 500, outputTokens: 100, cacheReadTokens: 400, reasoningTokens: 25, estimatedCostUsd: 1.25),
            span: DateSpan(start: "2026-02-06", end: "2026-02-06"),
            threadCount: 2, mainThreadCount: 2, subagentThreadCount: 0, straddlingThreadCount: 0, resolvedFileCount: 2,
            models: [
                CodexRolloutModelRow(model: "gpt-5.6-sol", requests: 5, nonCachedInputTokens: 500, outputTokens: 100, cacheReadTokens: 400, reasoningTokens: 25, estimatedCostUsd: 1.25)
            ],
            dailyByDate: [
                CodexRolloutDayPoint(
                    date: "2026-02-06", requests: 5, nonCachedInputTokens: 500, outputTokens: 100, cacheReadTokens: 400, reasoningTokens: 25, estimatedCostUsd: 1.25,
                    models: [CodexRolloutModelRow(model: "gpt-5.6-sol", requests: 5, nonCachedInputTokens: 500, outputTokens: 100, cacheReadTokens: 400, reasoningTokens: 25, estimatedCostUsd: 1.25)]
                )
            ]
        )

        let claude = ClaudeArchiveSummary(
            version: 3, lastComputedDate: "2026-06-15",
            activitySpan: DateSpan(start: "2026-06-15", end: "2026-06-15"),
            tokenSpan: DateSpan(start: "2026-06-15", end: "2026-06-15"),
            totalSessions: 3, totalMessages: 20, totalTokensIncludingCache: 2_600,
            nonCachedTokens: 600, cacheReadTokens: 1_500, cacheCreationTokens: 500,
            models: [
                ClaudeModelRow(model: "claude-opus-4-7", inputTokens: 300, outputTokens: 300, cacheReadInputTokens: 1_500, cacheCreationInputTokens: 500, estimatedCostUsd: 3.00)
            ],
            dailyNonCachedTokens: [ClaudeDailyTokenPoint(date: "2026-06-15", nonCachedTokens: 600, tokensByModel: ["claude-opus-4-7": 600])],
            dailyUsage: [
                ClaudeDailyUsagePoint(
                    date: "2026-06-15", inputTokens: 300, outputTokens: 300, cacheReadInputTokens: 1_500, cacheCreationInputTokens: 500, estimatedCostUsd: 3.00,
                    models: [ClaudeModelRow(model: "claude-opus-4-7", inputTokens: 300, outputTokens: 300, cacheReadInputTokens: 1_500, cacheCreationInputTokens: 500, estimatedCostUsd: 3.00)]
                )
            ],
            dailyActivity: [], hourCounts: [:], estimatedCostUsd: 3.00
        )

        let agyModelRow = AgyTokenModelRow(
            model: "gemini-4-hydrogen", steps: 4, nonCachedInputTokens: 400, outputTokens: 100, cacheReadTokens: 200, cacheWriteTokens: 0, thinkingTokens: 10, estimatedCostUsd: 0.75
        )
        let agy = AgyTokenHistorySummary(
            totals: AgyTokenTotals(steps: 4, nonCachedInputTokens: 400, outputTokens: 100, cacheReadTokens: 200, cacheWriteTokens: 0, thinkingTokens: 10, estimatedCostUsd: 0.75),
            span: DateSpan(start: "2026-12-04", end: "2026-12-04"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [agyModelRow],
            dailyByDate: [
                AgyTokenDayPoint(date: "2026-12-04", steps: 4, nonCachedInputTokens: 400, outputTokens: 100, cacheReadTokens: 200, cacheWriteTokens: 0, thinkingTokens: 10, estimatedCostUsd: 0.75, models: [agyModelRow])
            ]
        )

        let combined = OverviewReport.build(ocx: ocx, codex: codex, claude: claude, agy: agy, range: .all, sourceFilter: .all, now: now, timeZone: utc)
        #expect(combined.summary.requests == 19)
        #expect(combined.summary.measuredRequests == 18)
        #expect(combined.coverageBreakdown.codexMeasuredRequests == 5)
        #expect(combined.coverageBreakdown.unclassifiedRequests == 0)
        #expect(combined.summary.totalTokens == 5_500)
        #expect(abs((combined.summary.estimatedCostUsd ?? 0) - 7.50) < 1e-9)
        #expect(abs((combined.summary.codexEstimatedCostUsd ?? 0) - 1.25) < 1e-9)
        #expect(abs((combined.summary.claudeEstimatedCostUsd ?? 0) - 3.00) < 1e-9)
        #expect(combined.days.first?.date == "2026-02-06")
        #expect(combined.participatingSources == [.ocx, .codex, .claude, .agy])

        let providers = Dictionary(uniqueKeysWithValues: combined.providers.map { ($0.key, $0) })
        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        #expect(providers["openai"]?.totalTokens == 2_200)
        #expect(providers["openai"]?.localizedSubtitle(locale: zh)?.contains("Codex 原生") == true)
        #expect(providers["openai"]?.localizedSubtitle(locale: en)?.contains("Native Codex") == true)
        #expect(providers["anthropic"]?.totalTokens == 2_600)
        #expect(providers["anthropic"]?.requests == 0)

        let apps = Dictionary(uniqueKeysWithValues: combined.apps.map { ($0.key, $0) })
        #expect(apps["codex-native"]?.logoKey == "codex")
        #expect(apps["claude-code"]?.logoKey == "claude")

        let gptRow = combined.models.first { $0.key == "gpt-5.6-sol" }
        #expect(gptRow?.sources.contains { $0.localizedDisplayName(locale: zh) == "Codex 原生 · gpt-5.6-sol" } == true)
        #expect(gptRow?.sources.contains { $0.localizedDisplayName(locale: en) == "Native Codex · gpt-5.6-sol" } == true)

        let claudeOnly = OverviewReport.build(ocx: ocx, codex: codex, claude: claude, agy: agy, range: .all, sourceFilter: .claude, now: now, timeZone: utc)
        #expect(claudeOnly.summary.requests == 0)
        #expect(claudeOnly.summary.inputTokens == 2_300)
        #expect(claudeOnly.summary.totalTokens == 2_600)
        #expect(claudeOnly.models.first?.sources.first?.displayName == "Claude Code · claude-opus-4-7")

        let codexOnly = OverviewReport.build(ocx: ocx, codex: codex, claude: claude, agy: agy, range: .all, sourceFilter: .codex, now: now, timeZone: utc)
        #expect(codexOnly.summary.requests == 5)
        #expect(codexOnly.summary.totalTokens == 1_000)

        let thirtyDays = OverviewReport.build(ocx: ocx, codex: codex, claude: claude, agy: agy, range: .thirtyDays, sourceFilter: .all, now: now, timeZone: utc)
        #expect(thirtyDays.summary.requests == 14)
        #expect(thirtyDays.summary.totalTokens == 1_900)
        #expect(!thirtyDays.participatingSources.contains(.codex))
        #expect(!thirtyDays.participatingSources.contains(.claude))
    }

    @Test("F12 #3: Date-filtered rebuild reconciles day bucket vs model native cost into unclassified while conserving all 4 layers")
    func f12ReconcileDayBucketCostAcrossAllFourLayers() throws {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_558_400)

        let mDay1 = UsageModelRow(
            provider: .openai, model: "gpt-6-astra",
            requests: 2, measuredRequests: 2,
            inputTokens: 700, outputTokens: 300,
            cacheReadInputTokens: 0, cacheCreationInputTokens: 0,
            totalTokens: 1_000,
            estimatedCostUsd: 1.50, ocxNativeCostUsd: 1.50
        )
        let mDay2a = UsageModelRow(
            provider: .openai, model: "gpt-6-astra",
            requests: 1, measuredRequests: 1,
            inputTokens: 300, outputTokens: 200,
            cacheReadInputTokens: 0, cacheCreationInputTokens: 0,
            totalTokens: 500,
            estimatedCostUsd: 1.20, ocxNativeCostUsd: 1.20
        )
        let mDay2b = UsageModelRow(
            provider: .anthropic, model: "claude-opus-5-5",
            requests: 1, measuredRequests: 1,
            inputTokens: 300, outputTokens: 200,
            cacheReadInputTokens: 0, cacheCreationInputTokens: 0,
            totalTokens: 500,
            estimatedCostUsd: 1.10, ocxNativeCostUsd: 1.10
        )

        let day1 = UsageDayPoint(
            date: "2026-12-06", requests: 2, measuredRequests: 2, totalTokens: 1_000,
            estimatedCostUsd: 2.00, ocxNativeCostUsd: 2.00, models: [mDay1]
        )
        let day2 = UsageDayPoint(
            date: "2026-12-05", requests: 2, measuredRequests: 2, totalTokens: 1_000,
            estimatedCostUsd: 1.80, ocxNativeCostUsd: 1.80, models: [mDay2a, mDay2b]
        )
        let day3 = UsageDayPoint(
            date: "2026-12-04", requests: 2, measuredRequests: 2, totalTokens: 400,
            estimatedCostUsd: 0.75, ocxNativeCostUsd: 0.75, models: []
        )
        let dayOld = UsageDayPoint(
            date: "2026-11-20", requests: 1, measuredRequests: 1, totalTokens: 100,
            estimatedCostUsd: 0.10, ocxNativeCostUsd: 0.10, models: []
        )

        let source30d = UsageReport(
            range: .thirtyDays,
            surface: .all,
            generatedAt: now,
            generatedLocalDay: "2026-12-06",
            generatedTimeZoneIdentifier: utc.identifier,
            summary: UsageSummary(
                requests: 7, measuredRequests: 7, unreportedRequests: 0,
                inputTokens: 0, outputTokens: 0, cachedInputTokens: 0,
                cacheCreationInputTokens: 0, reasoningOutputTokens: 0,
                totalTokens: 2_500, coverageRatio: 1.0,
                estimatedCostUsd: 5.15, ocxNativeCostUsd: 5.15
            ),
            truncation: UsageTruncationFlags(),
            days: [dayOld, day3, day2, day1],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )

        let rebuilt = try #require(UsageMerger.merge(
            ocx: source30d,
            agy: nil,
            range: .sevenDays,
            now: now,
            timeZone: utc
        ))

        let expectedTotal = 5.05
        #expect(abs((rebuilt.summary.estimatedCostUsd ?? 0) - expectedTotal) < 1e-9)
        #expect(abs((rebuilt.summary.ocxNativeCostUsd ?? 0) - expectedTotal) < 1e-9)
        #expect(abs(rebuilt.models.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) } - expectedTotal) < 1e-9)
        #expect(abs(rebuilt.providers.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) } - expectedTotal) < 1e-9)
        #expect(abs(rebuilt.days.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) } - expectedTotal) < 1e-9)

        let rebuiltDay2 = try #require(rebuilt.days.first { $0.date == "2026-12-05" })
        #expect(abs((rebuiltDay2.ocxNativeCostUsd ?? 0) - 1.80) < 1e-9)
        #expect(abs((rebuiltDay2.estimatedCostUsd ?? 0) - 2.30) < 1e-9)

        let unclassifiedModel = try #require(rebuilt.models.first { $0.provider == .unknown && $0.model == ModelCanonicalizer.unclassifiedID })
        #expect(abs((unclassifiedModel.estimatedCostUsd ?? 0) - 1.25) < 1e-9)
        #expect(unclassifiedModel.totalTokens == 400)

        let overview = OverviewReport.build(
            ocx: source30d, codex: nil, claude: nil, agy: nil,
            range: .sevenDays, sourceFilter: .ocx, now: now, timeZone: utc
        )
        #expect(abs((overview.summary.estimatedCostUsd ?? 0) - expectedTotal) < 1e-9)
        #expect(abs(overview.models.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) } - expectedTotal) < 1e-9)
        #expect(abs(overview.providers.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) } - expectedTotal) < 1e-9)
        #expect(abs(overview.days.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) } - expectedTotal) < 1e-9)
    }

    @Test("F15 A.2, A.3 & A.6: OverviewReport computes cutoff in ocxAll generated TZ, filters rollout events on display, and falls back cleanly")
    func f15DisplayTimeCodexCutoffFilteringAndFallback() {
        let utc = TimeZone(identifier: "UTC")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let iso = ISO8601DateFormatter()
        let now = iso.date(from: "2026-12-06T12:00:00Z")!

        let tokyoJul26 = TimestampNormalizer.startOfDay(dateString: "2026-07-26", timeZone: tokyo)!
        let ocxAllTokyo = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: now,
            generatedLocalDay: "2026-12-06",
            generatedTimeZoneIdentifier: tokyo.identifier,
            snapshotWindowStart: iso.date(from: "2026-07-26T00:00:00Z")!,
            summary: UsageSummary(
                requests: 1, measuredRequests: 1, unreportedRequests: 0,
                inputTokens: 100, outputTokens: 20, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 120, coverageRatio: 1.0,
                estimatedCostUsd: 0.5, ocxNativeCostUsd: 0.5, supplementedCostUsd: 0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "2026-07-26", requests: 1, measuredRequests: 1, totalTokens: 120, estimatedCostUsd: 0.5, models: [])
            ],
            models: [], providers: [], apps: [], accounts: []
        )

        let events = [
            CodexRolloutEvent(
                timestamp: iso.date(from: "2026-07-25T14:00:00Z")!.timeIntervalSince1970,
                model: "gpt-5.6-sol",
                nonCachedInputTokens: 300,
                cachedInputTokens: 0,
                cacheWriteTokens: 0,
                outputTokens: 50,
                reasoningOutputTokens: 0
            ),
            CodexRolloutEvent(
                timestamp: iso.date(from: "2026-07-25T16:00:00Z")!.timeIntervalSince1970,
                model: "gpt-5.6-sol",
                nonCachedInputTokens: 400,
                cachedInputTokens: 0,
                cacheWriteTokens: 0,
                outputTokens: 60,
                reasoningOutputTokens: 0
            )
        ]

        let codexSummary = CodexRolloutHistorySummary(
            cutoffDate: nil,
            scanUpperBound: nil,
            totals: CodexRolloutTotals(requests: 2, nonCachedInputTokens: 700, outputTokens: 110, cacheReadTokens: 0, reasoningTokens: 0),
            span: nil,
            threadCount: 2, mainThreadCount: 2, subagentThreadCount: 0, straddlingThreadCount: 0, resolvedFileCount: 2,
            models: [], dailyByDate: [],
            events: events
        )

        let combined = OverviewReport.build(
            ocx: ocxAllTokyo,
            codex: codexSummary,
            claude: nil,
            agy: nil,
            range: .all,
            sourceFilter: .all,
            now: now,
            timeZone: utc
        )
        #expect(combined.participatingSources == [.ocx, .codex])
        #expect(combined.codexCutoffDate == tokyoJul26)
        #expect(combined.summary.requests == 2)
        #expect(combined.summary.totalTokens == 120 + 350)

        let standalone = OverviewReport.build(
            ocx: nil,
            codex: codexSummary,
            claude: nil,
            agy: nil,
            range: .all,
            sourceFilter: .codex,
            now: now,
            timeZone: utc,
            ocxAllReport: ocxAllTokyo
        )
        #expect(standalone.codexCutoffDate == tokyoJul26)
        #expect(standalone.summary.requests == 1)
        #expect(standalone.summary.totalTokens == 350)

        let cachedCutoff = iso.date(from: "2026-07-25T17:00:00Z")!
        let fallbackCutoffReport = OverviewReport.build(
            ocx: nil,
            codex: codexSummary,
            claude: nil,
            agy: nil,
            range: .all,
            sourceFilter: .codex,
            now: now,
            timeZone: utc,
            fallbackCodexCutoff: cachedCutoff
        )
        #expect(fallbackCutoffReport.codexCutoffDate == cachedCutoff)
        #expect(fallbackCutoffReport.summary.requests == 2)
        #expect(fallbackCutoffReport.summary.totalTokens == 350 + 460)

        let unboundedReport = OverviewReport.build(
            ocx: nil,
            codex: codexSummary,
            claude: nil,
            agy: nil,
            range: .all,
            sourceFilter: .codex,
            now: now,
            timeZone: utc
        )
        #expect(unboundedReport.codexCutoffDate == nil)
        #expect(unboundedReport.summary.requests == 2)
        #expect(unboundedReport.summary.totalTokens == 350 + 460)
    }

    @Test("F14 #6: OverviewSummary.cacheHitRate uses observable denominators and multi-source observation weighting")
    func f14CacheHitRateObservableDenominatorAndWeighting() {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_522_400)

        let partialObsOcx = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: now,
            summary: UsageSummary(
                requests: 10, measuredRequests: 10, unreportedRequests: 0,
                inputTokens: 1_000, outputTokens: 200, cachedInputTokens: 80,
                cacheCreationInputTokens: 0, cacheObservedInputTokens: 100,
                reasoningOutputTokens: 0, totalTokens: 1_200, coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "2026-12-06", requests: 10, measuredRequests: 10, totalTokens: 1_200, models: [])
            ],
            models: [], providers: [], apps: [], accounts: []
        )
        let ocxOnly = OverviewReport.build(ocx: partialObsOcx, agy: nil, range: .all, sourceFilter: .ocx, now: now, timeZone: utc)
        #expect(ocxOnly.summary.cacheObservedInputTokens == 100)
        #expect(abs((ocxOnly.summary.cacheHitRate ?? -1) - 0.8) < 1e-9)

        let noObsOcx = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: now,
            summary: UsageSummary(
                requests: 10, measuredRequests: 10, unreportedRequests: 0,
                inputTokens: 1_000, outputTokens: 200, cachedInputTokens: 0,
                cacheCreationInputTokens: 0, cacheObservedInputTokens: nil,
                reasoningOutputTokens: 0, totalTokens: 1_200, coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "2026-12-06", requests: 10, measuredRequests: 10, totalTokens: 1_200, models: [])
            ],
            models: [], providers: [], apps: [], accounts: []
        )
        let unknownRate = OverviewReport.build(ocx: noObsOcx, agy: nil, range: .all, sourceFilter: .ocx, now: now, timeZone: utc)
        #expect(unknownRate.summary.cacheObservedInputTokens == nil)
        #expect(unknownRate.summary.cacheHitRate == nil)

        let agy = AgyTokenHistorySummary(
            totals: AgyTokenTotals(
                steps: 5,
                nonCachedInputTokens: 720,
                outputTokens: 50,
                cacheReadTokens: 180,
                thinkingTokens: 0,
                estimatedCostUsd: 0.2
            ),
            span: nil,
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [
                AgyTokenModelRow(
                    model: "gemini-3-flash",
                    steps: 5,
                    nonCachedInputTokens: 720,
                    outputTokens: 50,
                    cacheReadTokens: 180,
                    cacheWriteTokens: 0,
                    thinkingTokens: 0,
                    estimatedCostUsd: 0.2
                )
            ],
            dailyByDate: [
                AgyTokenDayPoint(
                    date: "2026-12-06",
                    steps: 5,
                    nonCachedInputTokens: 720,
                    outputTokens: 50,
                    cacheReadTokens: 180,
                    cacheWriteTokens: 0,
                    thinkingTokens: 0,
                    estimatedCostUsd: 0.2,
                    models: []
                )
            ]
        )
        let multi = OverviewReport.build(ocx: partialObsOcx, agy: agy, range: .all, sourceFilter: .all, now: now, timeZone: utc)
        #expect(multi.summary.cacheObservedInputTokens == 1_000)
        #expect(abs((multi.summary.cacheHitRate ?? -1) - 0.26) < 1e-9)
    }

    @Test("F14 #8: Cross-timezone rolling ocx report is excluded from OverviewReport and UsageMerger rebuild")
    func f14CrossTimeZoneRollingReportExcludedFromRebuild() {
        let la = TimeZone(identifier: "America/Los_Angeles")!
        let london = TimeZone(identifier: "Europe/London")!
        let now = Date(timeIntervalSince1970: 1_796_580_000)

        let oldTZReport = UsageReport(
            range: .sevenDays,
            surface: .codex,
            generatedAt: now,
            generatedLocalDay: "2026-12-06",
            generatedTimeZoneIdentifier: la.identifier,
            summary: UsageSummary(
                requests: 4, measuredRequests: 4, unreportedRequests: 0,
                inputTokens: 400, outputTokens: 100, cachedInputTokens: 0,
                cacheCreationInputTokens: 0, reasoningOutputTokens: 0,
                totalTokens: 500, coverageRatio: 1.0, estimatedCostUsd: 2.0, ocxNativeCostUsd: 2.0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "2026-12-06", requests: 4, measuredRequests: 4, totalTokens: 500, estimatedCostUsd: 2.0, ocxNativeCostUsd: 2.0, models: [])
            ],
            models: [], providers: [], apps: [], accounts: []
        )

        let overview = OverviewReport.build(
            ocx: oldTZReport,
            agy: nil,
            range: .sevenDays,
            sourceFilter: .ocx,
            now: now,
            timeZone: london
        )
        #expect(overview.participatingSources.isEmpty)
        #expect(overview.summary.totalTokens == 0)
        #expect(overview.days.isEmpty)

        let merged = UsageMerger.merge(
            ocx: oldTZReport,
            agy: nil,
            range: .sevenDays,
            now: now,
            timeZone: london
        )
        #expect(merged == nil)
    }

    @Test("F19: Breakdown cache hit rate covers ocx models/providers/accounts/apps, local sources, partial merges, all-unknown nil, legacy account cache, and nil-last sorting")
    func f19BreakdownCacheHitRateAllSourcesMergingLegacyAndSorting() throws {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_522_400)

        let ocxJSON = """
        {
          "range": "all",
          "surface": "all",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": {
            "requests": 14,
            "measuredRequests": 14,
            "unreportedRequests": 0,
            "inputTokens": 2300,
            "outputTokens": 300,
            "cachedInputTokens": 1200,
            "cacheReadInputTokens": 1200,
            "cacheCreationInputTokens": 100,
            "cacheObservedInputTokens": 2000,
            "reasoningOutputTokens": 0,
            "totalTokens": 2600,
            "coverageRatio": 1.0,
            "estimatedCostUsd": 3.0
          },
          "days": [
            {
              "date": "2026-12-06",
              "requests": 14,
              "measuredRequests": 14,
              "totalTokens": 2600,
              "estimatedCostUsd": 3.0,
              "models": []
            }
          ],
          "models": [
            {
              "provider": "openai",
              "model": "gpt-6-astra",
              "requests": 10,
              "measuredRequests": 10,
              "inputTokens": 1000,
              "outputTokens": 150,
              "cacheReadInputTokens": 800,
              "cacheCreationInputTokens": 40,
              "cacheObservedInputTokens": 1000,
              "totalTokens": 1150,
              "cacheHitRate": 0.8,
              "estimatedCostUsd": 1.5
            },
            {
              "provider": "cursor",
              "model": "gpt-6-astra",
              "requests": 2,
              "measuredRequests": 2,
              "inputTokens": 500,
              "outputTokens": 50,
              "cacheReadInputTokens": 200,
              "cacheCreationInputTokens": 10,
              "cacheObservedInputTokens": 0,
              "totalTokens": 550,
              "cacheHitRate": null,
              "estimatedCostUsd": null
            },
            {
              "provider": "cursor",
              "model": "auto-intelligence",
              "requests": 2,
              "measuredRequests": 2,
              "inputTokens": 800,
              "outputTokens": 100,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 0,
              "cacheObservedInputTokens": 0,
              "totalTokens": 900,
              "cacheHitRate": null,
              "estimatedCostUsd": null
            }
          ],
          "providers": [
            {
              "provider": "anthropic",
              "requests": 8,
              "measuredRequests": 8,
              "inputTokens": 1000,
              "outputTokens": 100,
              "cacheReadInputTokens": 900,
              "cacheCreationInputTokens": 50,
              "cacheObservedInputTokens": 1000,
              "totalTokens": 1100,
              "cacheHitRate": 0.9,
              "shareRatio": 0.5,
              "estimatedCostUsd": 2.0
            },
            {
              "provider": "anthropic2",
              "requests": 2,
              "measuredRequests": 2,
              "inputTokens": 300,
              "outputTokens": 50,
              "cacheReadInputTokens": 100,
              "cacheCreationInputTokens": 10,
              "cacheObservedInputTokens": 0,
              "totalTokens": 350,
              "cacheHitRate": null,
              "shareRatio": 0.2,
              "estimatedCostUsd": 0.5
            },
            {
              "provider": "cursor",
              "requests": 4,
              "measuredRequests": 4,
              "inputTokens": 1000,
              "outputTokens": 150,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 0,
              "cacheObservedInputTokens": 0,
              "totalTokens": 1150,
              "cacheHitRate": null,
              "shareRatio": 0.3,
              "estimatedCostUsd": null
            }
          ],
          "apps": [
            {
              "client": "codex",
              "requests": 14,
              "measuredRequests": 14,
              "totalTokens": 2600,
              "shareRatio": 1.0,
              "estimatedCostUsd": 3.0
            }
          ],
          "accounts": [
            {
              "accountLogLabel": "main",
              "ambiguous": false,
              "requests": 10,
              "measuredAttempts": 10,
              "inputTokens": 2000,
              "cacheReadInputTokens": 1500,
              "cacheCreationInputTokens": 25,
              "totalTokens": 2200,
              "usageCoverageRatio": 1.0,
              "estimatedCostUsd": 2.5
            },
            {
              "accountLogLabel": "empty-acct",
              "ambiguous": false,
              "requests": 0,
              "measuredAttempts": 0,
              "inputTokens": 0,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 0,
              "totalTokens": 0,
              "usageCoverageRatio": 0.0,
              "estimatedCostUsd": null
            }
          ]
        }
        """

        let ocxReport = try OcxUsageMapper.map(jsonData: Data(ocxJSON.utf8), expectedRange: .all, timeZone: utc)

        let codex = CodexRolloutHistorySummary(
            cutoffDate: now,
            totals: CodexRolloutTotals(requests: 4, nonCachedInputTokens: 300, outputTokens: 100, cacheReadTokens: 700, cacheWriteTokens: 50, reasoningTokens: 0, estimatedCostUsd: 0.4),
            span: DateSpan(start: "2026-06-01", end: "2026-06-01"),
            threadCount: 1, mainThreadCount: 1, subagentThreadCount: 0, straddlingThreadCount: 0, resolvedFileCount: 1,
            models: [
                CodexRolloutModelRow(model: "gpt-5.6-sol", requests: 4, nonCachedInputTokens: 300, outputTokens: 100, cacheReadTokens: 700, cacheWriteTokens: 50, reasoningTokens: 0, estimatedCostUsd: 0.4)
            ],
            dailyByDate: [
                CodexRolloutDayPoint(
                    date: "2026-06-01", requests: 4, nonCachedInputTokens: 300, outputTokens: 100, cacheReadTokens: 700, cacheWriteTokens: 50, reasoningTokens: 0, estimatedCostUsd: 0.4,
                    models: [CodexRolloutModelRow(model: "gpt-5.6-sol", requests: 4, nonCachedInputTokens: 300, outputTokens: 100, cacheReadTokens: 700, cacheWriteTokens: 50, reasoningTokens: 0, estimatedCostUsd: 0.4)]
                )
            ]
        )

        let claude = ClaudeArchiveSummary(
            version: 3, lastComputedDate: "2026-06-15",
            activitySpan: DateSpan(start: "2026-06-15", end: "2026-06-15"),
            tokenSpan: DateSpan(start: "2026-06-15", end: "2026-06-15"),
            totalSessions: 1, totalMessages: 5, totalTokensIncludingCache: 1200,
            nonCachedTokens: 300, cacheReadTokens: 600, cacheCreationTokens: 300,
            models: [
                ClaudeModelRow(model: "claude-opus-4-7", inputTokens: 100, outputTokens: 200, cacheReadInputTokens: 600, cacheCreationInputTokens: 300, estimatedCostUsd: 1.0)
            ],
            dailyNonCachedTokens: [ClaudeDailyTokenPoint(date: "2026-06-15", nonCachedTokens: 300, tokensByModel: ["claude-opus-4-7": 300])],
            dailyUsage: [
                ClaudeDailyUsagePoint(
                    date: "2026-06-15", inputTokens: 100, outputTokens: 200, cacheReadInputTokens: 600, cacheCreationInputTokens: 300, estimatedCostUsd: 1.0,
                    models: [ClaudeModelRow(model: "claude-opus-4-7", inputTokens: 100, outputTokens: 200, cacheReadInputTokens: 600, cacheCreationInputTokens: 300, estimatedCostUsd: 1.0)]
                )
            ],
            dailyActivity: [], hourCounts: [:], estimatedCostUsd: 1.0
        )

        let agyModel = AgyTokenModelRow(
            model: "gemini-4-hydrogen", steps: 3, nonCachedInputTokens: 200, outputTokens: 50, cacheReadTokens: 800, cacheWriteTokens: 20, thinkingTokens: 0, estimatedCostUsd: 0.3
        )
        let agy = AgyTokenHistorySummary(
            totals: AgyTokenTotals(steps: 3, nonCachedInputTokens: 200, outputTokens: 50, cacheReadTokens: 800, cacheWriteTokens: 20, thinkingTokens: 0, estimatedCostUsd: 0.3),
            span: DateSpan(start: "2026-12-05", end: "2026-12-05"),
            scannedDatabaseCount: 1, failedDatabaseCount: 0,
            models: [agyModel],
            dailyByDate: [
                AgyTokenDayPoint(date: "2026-12-05", steps: 3, nonCachedInputTokens: 200, outputTokens: 50, cacheReadTokens: 800, cacheWriteTokens: 20, thinkingTokens: 0, estimatedCostUsd: 0.3, models: [agyModel])
            ]
        )

        let combined = OverviewReport.build(
            ocx: ocxReport, codex: codex, claude: claude, agy: agy,
            range: .all, sourceFilter: .all, now: now, timeZone: utc
        )

        let astra = try #require(combined.models.first { $0.key == "gpt-6-astra" })
        #expect(astra.cacheReadTokens == 800)
        #expect(astra.cacheWriteTokens == 50)
        #expect(astra.cacheObservedInputTokens == 1000)
        #expect(abs((astra.cacheHitRate ?? -1) - 0.8) < 1e-9)

        let astraOpenAI = try #require(astra.sources.first { $0.providerKey == "openai" })
        #expect(astraOpenAI.cacheReadTokens == 800)
        #expect(astraOpenAI.cacheWriteTokens == 40)
        #expect(astraOpenAI.cacheObservedInputTokens == 1000)
        #expect(abs((astraOpenAI.cacheHitRate ?? -1) - 0.8) < 1e-9)

        let astraCursor = try #require(astra.sources.first { $0.providerKey == "cursor" })
        #expect(astraCursor.cacheReadTokens == 200)
        #expect(astraCursor.cacheObservedInputTokens == nil)
        #expect(astraCursor.cacheHitRate == nil)

        let autoIntel = try #require(combined.models.first { $0.key == "auto-intelligence" })
        #expect(autoIntel.cacheObservedInputTokens == nil)
        #expect(autoIntel.cacheHitRate == nil)

        let codexModel = try #require(combined.models.first { $0.key == "gpt-5.6-sol" })
        #expect(codexModel.cacheReadTokens == 700)
        #expect(codexModel.cacheWriteTokens == 50)
        #expect(codexModel.cacheObservedInputTokens == 1000)
        #expect(abs((codexModel.cacheHitRate ?? -1) - 0.7) < 1e-9)

        let claudeModel = try #require(combined.models.first { $0.key == "claude-opus-4-7" })
        #expect(claudeModel.cacheReadTokens == 600)
        #expect(claudeModel.cacheWriteTokens == 300)
        #expect(claudeModel.cacheObservedInputTokens == 1000)
        #expect(abs((claudeModel.cacheHitRate ?? -1) - 0.6) < 1e-9)

        let agyRow = try #require(combined.models.first { $0.key == "gemini-4-hydrogen" })
        #expect(agyRow.cacheReadTokens == 800)
        #expect(agyRow.cacheWriteTokens == 20)
        #expect(agyRow.cacheObservedInputTokens == 1000)
        #expect(abs((agyRow.cacheHitRate ?? -1) - 0.8) < 1e-9)

        let mergedModels = UsageMerger.mergeModels(ocxReport.models)
        let mergedAstra = try #require(mergedModels.first { $0.canonicalID == "gpt-6-astra" })
        #expect(mergedAstra.cacheReadTokens == 800)
        #expect(mergedAstra.cacheWriteTokens == 50)
        #expect(mergedAstra.cacheObservedInputTokens == 1000)
        #expect(abs((mergedAstra.cacheHitRate ?? -1) - 0.8) < 1e-9)
        let mergedAuto = try #require(mergedModels.first { $0.canonicalID == "auto-intelligence" })
        #expect(mergedAuto.cacheObservedInputTokens == nil)
        #expect(mergedAuto.cacheHitRate == nil)

        let mergedProviders = ocxReport.mergedProviders
        let mergedAnthropic = try #require(mergedProviders.first { $0.key == "anthropic" })
        #expect(mergedAnthropic.cacheReadTokens == 900)
        #expect(mergedAnthropic.cacheWriteTokens == 60)
        #expect(mergedAnthropic.cacheObservedInputTokens == 1000)
        #expect(abs((mergedAnthropic.cacheHitRate ?? -1) - 0.9) < 1e-9)
        let mergedCursorProv = try #require(mergedProviders.first { $0.key == "cursor" })
        #expect(mergedCursorProv.cacheObservedInputTokens == nil)
        #expect(mergedCursorProv.cacheHitRate == nil)

        let combinedAnthropic = try #require(combined.providers.first { $0.key == "anthropic" })
        #expect(combinedAnthropic.cacheReadTokens == 1500)
        #expect(combinedAnthropic.cacheWriteTokens == 360)
        #expect(combinedAnthropic.cacheObservedInputTokens == 2000)
        #expect(abs((combinedAnthropic.cacheHitRate ?? -1) - 0.75) < 1e-9)

        let mainAcct = try #require(combined.accounts.first { $0.displayName == "main" })
        #expect(mainAcct.cacheReadTokens == 1500)
        #expect(mainAcct.cacheWriteTokens == 25)
        #expect(mainAcct.cacheObservedInputTokens == 2000)
        #expect(abs((mainAcct.cacheHitRate ?? -1) - 0.75) < 1e-9)

        let emptyAcct = try #require(combined.accounts.first { $0.displayName == "empty-acct" })
        #expect(emptyAcct.cacheObservedInputTokens == nil)
        #expect(emptyAcct.cacheHitRate == nil)

        let ocxApp = try #require(combined.apps.first { $0.key == "codex" })
        #expect(ocxApp.cacheObservedInputTokens == nil)
        #expect(ocxApp.cacheHitRate == nil)

        let ocxOnlyAppsReport = OverviewReport.build(
            ocx: ocxReport, codex: nil, claude: nil, agy: nil,
            range: .all, sourceFilter: .ocx, now: now, timeZone: utc
        )
        let ocxAppsVis = BreakdownColumnVisibility.resolve(
            report: ocxOnlyAppsReport,
            rows: ocxOnlyAppsReport.apps,
            hideEmptyColumns: true
        )
        #expect(ocxAppsVis.showCacheHitRate == false)

        let codexApp = try #require(combined.apps.first { $0.key == "codex-native" })
        #expect(abs((codexApp.cacheHitRate ?? -1) - 0.7) < 1e-9)
        let claudeApp = try #require(combined.apps.first { $0.key == "claude-code" })
        #expect(abs((claudeApp.cacheHitRate ?? -1) - 0.6) < 1e-9)
        let agyApp = try #require(combined.apps.first { $0.key == "agy" })
        #expect(abs((agyApp.cacheHitRate ?? -1) - 0.8) < 1e-9)

        let legacyAccountJSON = """
        {
          "accountLogLabel": "legacy-pool",
          "isAmbiguous": false,
          "requests": 5,
          "measuredAttempts": 5,
          "totalTokens": 500,
          "usageCoverageRatio": 1.0,
          "estimatedCostUsd": 1.0
        }
        """
        let legacyAcct = try JSONDecoder().decode(UsageAccountRow.self, from: Data(legacyAccountJSON.utf8))
        #expect(legacyAcct.inputTokens == nil)
        #expect(legacyAcct.cacheReadInputTokens == nil)
        #expect(legacyAcct.cacheCreationInputTokens == nil)

        let legacyAccountReport = UsageReport(
            range: .all, surface: .all, generatedAt: now,
            summary: ocxReport.summary, truncation: UsageTruncationFlags(),
            days: [], models: [], providers: [], apps: [], accounts: [legacyAcct]
        )
        let legacyOverview = OverviewReport.build(
            ocx: legacyAccountReport, agy: nil, range: .all, sourceFilter: .ocx, now: now, timeZone: utc
        )
        let legacyRow = try #require(legacyOverview.accounts.first)
        #expect(legacyRow.cacheObservedInputTokens == nil)
        #expect(legacyRow.cacheHitRate == nil)

        let unsorted: [OverviewBreakdownRow] = [
            OverviewBreakdownRow(
                id: "nil-1", key: "nil-1", displayName: "nil-1",
                shareRatio: 0.1, totalTokens: 100, cacheReadTokens: 0, cacheWriteTokens: 0,
                cacheObservedInputTokens: nil, estimatedCostUsd: nil, excludedRequests: 0,
                requests: 1, measuredRequests: 1
            ),
            OverviewBreakdownRow(
                id: "low", key: "low", displayName: "low",
                shareRatio: 0.2, totalTokens: 200, cacheReadTokens: 20, cacheWriteTokens: 0,
                cacheObservedInputTokens: 100, estimatedCostUsd: nil, excludedRequests: 0,
                requests: 1, measuredRequests: 1
            ),
            OverviewBreakdownRow(
                id: "high", key: "high", displayName: "high",
                shareRatio: 0.5, totalTokens: 500, cacheReadTokens: 90, cacheWriteTokens: 0,
                cacheObservedInputTokens: 100, estimatedCostUsd: nil, excludedRequests: 0,
                requests: 1, measuredRequests: 1
            ),
            OverviewBreakdownRow(
                id: "nil-2", key: "nil-2", displayName: "nil-2",
                shareRatio: 0.2, totalTokens: 200, cacheReadTokens: 0, cacheWriteTokens: 0,
                cacheObservedInputTokens: 0, estimatedCostUsd: nil, excludedRequests: 0,
                requests: 1, measuredRequests: 1
            )
        ]

        let fwdOrder = [KeyPathComparator(\OverviewBreakdownRow.cacheHitRate, comparator: NilLastOptionalDoubleComparator(), order: .forward)]
        let sortedFwd = unsorted.sorted(using: fwdOrder)
        #expect(sortedFwd.map(\.id) == ["low", "high", "nil-1", "nil-2"])

        let revOrder = [KeyPathComparator(\OverviewBreakdownRow.cacheHitRate, comparator: NilLastOptionalDoubleComparator(), order: .reverse)]
        let sortedRev = unsorted.sorted(using: revOrder)
        #expect(sortedRev.map(\.id) == ["high", "low", "nil-1", "nil-2"])
    }
}
