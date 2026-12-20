import Foundation
import Testing
@testable import QuotaCore

@Suite("Splash proxy reconciliation")
struct SplashReconciliationTests {
    private let local = #""requests":3,"measuredRequests":3,"inputTokens":467,"outputTokens":82,"totalTokens":549"#
    private let paid = #""requests":4,"measuredRequests":4,"inputTokens":600,"outputTokens":40,"totalTokens":640,"estimatedCostUsd":0.25"#
    private let mixed = #""requests":7,"measuredRequests":7,"inputTokens":1067,"outputTokens":122,"totalTokens":1189,"estimatedCostUsd":0.25"#
    private let history = LocalModelHistory(
        days: ["2026-12-19": LocalModelMetrics(requests: 1, inputTokens: 80, outputTokens: 20)], timeZone: .gmt
    )

    private var copy: String { #"{"provider":"qwen-local","model":"local/Qwen4-35B-A3B-Unbound",\#(local)}"# }
    private var hosted: String { #"{"provider":"paid","model":"local/Qwen4-35B-A3B-Unbound",\#(paid)}"# }

    private func proxy(
        _ range: UsageRange, summary: String, models: String, days: String, accounts: String = ""
    ) throws -> UsageReport {
        let json = """
        {"generatedAt":"2026-12-19T12:00:00Z","summary":{\(summary)},
         "models":[\(models)],"days":[\(days)],"accounts":[\(accounts)]}
        """
        return try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: range, timeZone: .gmt)
    }

    private func view(
        _ report: UsageReport, source: OverviewSourceFilter = .all, nextDay: Bool = true
    ) -> OverviewReport {
        OverviewReport.build(
            ocx: report, agy: nil, range: report.range, sourceFilter: source,
            now: report.generatedAt.addingTimeInterval(nextDay ? 86_400 : 0), timeZone: .gmt, localHistory: history
        )
    }

    @Test(arguments: [UsageRange.sevenDays, .thirtyDays])
    func rangeOnlyProxyIsNotRevivedAtMidnight(_ range: UsageRange) throws {
        let metrics = #""requests":1,"measuredRequests":1,"inputTokens":80,"outputTokens":20,"totalTokens":100"#
        let report = try proxy(
            range, summary: metrics,
            models: #"{"provider":"qwen-local","model":"local/Qwen4-35B-A3B-Unbound",\#(metrics)}"#,
            days: #"{"date":"2026-12-19",\#(metrics),"models":[]}"#
        )
        for nextDay in [false, true] {
            let usage = view(report, nextDay: nextDay)
            #expect(usage.summary.requests == 1)
            #expect(usage.summary.totalTokens == 100)
            #expect(usage.days.map(\.totalTokens) == [100])
            #expect(usage.models.map(\.isFree) == [true])
            #expect(!view(report, source: .ocx, nextDay: nextDay).hasUsage)
        }
    }

    @Test(arguments: [UsageRange.sevenDays, .thirtyDays])
    func onlyTheProxyExpiresOrRemainsInTheGap(_ range: UsageRange) throws {
        let oldest = range == .sevenDays ? "2026-12-13" : "2026-11-20"
        for copyExpires in [false, true] {
            let gap = copyExpires ? oldest : "2026-12-19"
            let other = copyExpires ? "2026-12-19" : oldest
            let report = try proxy(
                range, summary: mixed, models: "\(copy),\(hosted)",
                days: """
                {"date":"\(gap)",\(local),"models":[]},
                {"date":"\(other)",\(paid),"models":[\(hosted)]}
                """
            )
            let usage = view(report)
            #expect(usage.summary.requests == (copyExpires ? 5 : 1))
            #expect(usage.summary.totalTokens == (copyExpires ? 740 : 100))
            #expect(usage.summary.estimatedCostUsd == (copyExpires ? 0.25 : 0))
            #expect(usage.days.map(\.totalTokens) == [usage.summary.totalTokens])
            #expect(!usage.mayBeTruncated)
            let routed = view(report, source: .ocx)
            #expect(routed.summary.totalTokens == (copyExpires ? 640 : 0))
            if copyExpires {
                #expect(routed.models.first?.sources.first?.rawProviderKey == "paid")
                #expect(routed.models.first?.isFree == false)
                #expect(routed.summary.ocxNativeCostUsd == 0.25)
            }
        }
    }

    @Test(arguments: [UsageRange.sevenDays, .thirtyDays])
    func oneGapCanContainBothTheProxyAndAnEntirePaidModel(_ range: UsageRange) throws {
        let oldest = range == .sevenDays ? "2026-12-13" : "2026-11-20"
        let expired = #"{"provider":"other","model":"other-route","requests":1,"totalTokens":50}"#
        let report = try proxy(
            range, summary: #""requests":8,"totalTokens":1239,"estimatedCostUsd":0.25"#,
            models: "\(expired),\(copy),\(hosted)",
            days: """
            {"date":"\(oldest)","requests":1,"totalTokens":50,"models":[\(expired)]},
            {"date":"2026-12-19","requests":7,"measuredRequests":7,"totalTokens":1189,"models":[]}
            """
        )
        let usage = view(report, source: .ocx)
        #expect(usage.summary.totalTokens == 640)
        #expect(usage.summary.inputTokens == 600)
        #expect(usage.summary.outputTokens == 40)
        #expect(usage.summary.ocxNativeCostUsd == 0.25)
        #expect(usage.models.first?.sources.first?.rawProviderKey == "paid")
        #expect(usage.days.first?.tokensByFamily == [.qwen: 640])
        #expect(!usage.mayBeTruncated)
    }

    @Test(arguments: [UsageRange.sevenDays, .thirtyDays])
    func ambiguousGapsRetainExplicitHostedRowsAndFlagIncompleteUsage(_ range: UsageRange) throws {
        let oldest = range == .sevenDays ? "2026-12-13" : "2026-11-20"
        let report = try proxy(
            range, summary: #""requests":10,"measuredRequests":10,"totalTokens":1738,"estimatedCostUsd":0.25"#,
            models: "\(copy),\(hosted)",
            days: """
            {"date":"\(oldest)",\(local),"models":[]},
            {"date":"2026-12-19",\(mixed),"models":[\(hosted)]}
            """
        )
        let result = view(report)
        #expect(result.mayBeTruncated)
        #expect(result.summary.totalTokens == 740)
        #expect(result.summary.requests == 5)
        #expect(result.models.map(\.totalTokens) == [640, 100])
        #expect(result.summary.estimatedCostUsd == 0.25)
        #expect(result.days.first?.tokensByFamily == [.qwen: 740])
    }

    @Test func aggregateLabelsDoNotIdentifyAnAccountByMatchingCounts() throws {
        let labels = [
            #"{"accountLogLabel":"pabcdef",\#(local)},{"accountLogLabel":"main",\#(paid)}"#,
            #"{"accountLogLabel":"main",\#(local)}"#,
            #"{"accountLogLabel":"main","ambiguous":true,\#(mixed)}"#
        ]
        for accounts in labels {
            let report = try proxy(
                .sevenDays, summary: mixed, models: "\(copy),\(hosted)",
                days: #"{"date":"2026-12-19",\#(mixed),"models":[\#(copy),\#(hosted)]}"#, accounts: accounts
            )
            for source in [OverviewSourceFilter.all, .ocx] {
                let usage = view(report, source: source, nextDay: false)
                #expect(usage.summary.totalTokens == (source == .all ? 740 : 640))
                #expect(usage.accounts.isEmpty)
            }
        }
    }

    @Test func completeSingleAccountExcludesLocalUsageAndKeepsItsPrice() throws {
        let report = try proxy(
            .sevenDays, summary: mixed, models: "\(copy),\(hosted)",
            days: #"{"date":"2026-12-19",\#(mixed),"models":[]}"#,
            accounts: #"{"accountLogLabel":"main","measuredAttempts":7,\#(mixed)}"#
        )
        for source in [OverviewSourceFilter.all, .ocx] {
            let usage = view(report, source: source)
            let account = try #require(usage.accounts.first)
            #expect(account.totalTokens == 640)
            #expect(account.requests == 4)
            #expect(account.measuredRequests == 4)
            #expect(account.estimatedCostUsd == 0.25)
            #expect(account.shareRatio == 640 / Double(usage.summary.totalTokens))
            #expect(usage.summary.estimatedCostUsd == 0.25)
        }
    }

    @Test func nativeUsageAloneDoesNotHidePartialHostedAccounts() throws {
        let report = try proxy(
            .sevenDays, summary: paid, models: hosted,
            days: #"{"date":"2026-12-19",\#(paid),"models":[\#(hosted)]}"#,
            accounts: #"{"accountLogLabel":"main","requests":1,"totalTokens":120}"#
        )
        let usage = view(report, nextDay: false)
        #expect(usage.summary.totalTokens == 740)
        #expect(usage.accounts.map(\.totalTokens) == [120])
    }
}
