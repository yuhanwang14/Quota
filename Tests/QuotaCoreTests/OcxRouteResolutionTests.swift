import Foundation
import Testing
@testable import QuotaCore

@Suite("Resolved models in rolling ocx reports")
struct OcxRouteResolutionTests {
    private func report(_ json: String) throws -> UsageReport {
        try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .sevenDays, timeZone: .gmt)
    }

    private func overview(_ report: UsageReport, nextDay: Bool) -> OverviewReport {
        OverviewReport.build(
            ocx: report, agy: nil, range: .sevenDays, sourceFilter: .ocx,
            now: report.generatedAt.addingTimeInterval(nextDay ? 86_400 : 0), timeZone: .gmt
        )
    }

    @Test func singleRequestInheritsOnlyTheResolution() throws {
        let row = #""provider":"opencode-go","model":"fast-route","requests":1,"inputTokens":80,"outputTokens":20,"totalTokens":100"#
        let proxy = try report("""
        {"generatedAt":"2026-12-19T12:00:00Z","summary":{"requests":1,"measuredRequests":1,"totalTokens":100},
         "models":[{\(row),"measuredRequests":1,"resolvedModel":"moonshotai/kimi-k3"}],
         "days":[{"date":"2026-12-19","requests":1,"measuredRequests":1,"totalTokens":100,"models":[{\(row)}]}]}
        """)
        for nextDay in [false, true] {
            let result = overview(proxy, nextDay: nextDay)
            #expect(result.days.first?.tokensByFamily == [.kimi: 100])
            #expect(result.models.map(\.key) == ["kimi-k3"])
            #expect(result.models.first?.sources.first?.rawProviderKey == "opencode-go")
            #expect(result.models.first?.sources.first?.canonicalModel == "fast-route")
            #expect(result.summary.estimatedCostUsd == nil)
            #expect(result.summary.unpricedTokens == 100)
        }
        let rebuilt = UsageMerger.rebuildOcxReport(from: proxy, matchingDays: proxy.days)
        #expect(rebuilt.models.first?.resolvedModel == "moonshotai/kimi-k3")
        #expect(rebuilt.models.first?.model == "fast-route")
        #expect(rebuilt.days.first?.models.first?.measuredRequests == 0)
        #expect(proxy.days.first?.models.first?.resolvedModel == nil)
    }

    @Test func dailyResolutionsAndUnresolvedUsageStaySeparate() throws {
        let route = #""provider":"opencode-go","model":"fast-route","requests":1,"measuredRequests":1"#
        let kimi = #"{\#(route),"resolvedModel":"kimi-k3","totalTokens":100,"estimatedCostUsd":0.25}"#
        let glm = #"{\#(route),"resolvedModel":"glm-5.3","totalTokens":200,"estimatedCostUsd":0.5}"#
        let unknown = #"{\#(route),"totalTokens":50}"#
        let proxy = try report("""
        {"generatedAt":"2026-12-19T12:00:00Z","summary":{"requests":3,"totalTokens":350,"estimatedCostUsd":0.75},
         "models":[\(kimi),\(glm),\(unknown)],
         "days":[{"date":"2026-12-18","requests":1,"totalTokens":100,"models":[\(kimi)]},
                 {"date":"2026-12-19","requests":2,"totalTokens":250,"models":[\(glm),\(unknown)]}]}
        """)
        let result = overview(proxy, nextDay: true)
        #expect(result.models.map(\.key) == ["glm-5.3", "kimi-k3", "fast-route"])
        #expect(result.models.map(\.totalTokens) == [200, 100, 50])
        #expect(result.models.map(\.estimatedCostUsd) == [0.5, 0.25, nil])
        #expect(result.summary.ocxNativeCostUsd == 0.75)
        #expect(result.summary.supplementedCostUsd == 0)
        #expect(result.days.first?.tokensByFamily == [.kimi: 100])
        #expect(result.days.last?.tokensByFamily == [.glm: 200, .other: 50])
    }

    @Test func droppingAnOlderDayCannotDisambiguateTheRoute() throws {
        let row = #""provider":"opencode-go","model":"fast-route","requests":1,"totalTokens":100"#
        let proxy = try report("""
        {"generatedAt":"2026-12-19T12:00:00Z","summary":{"requests":2,"totalTokens":200},
         "models":[{"provider":"opencode-go","model":"fast-route","requests":2,"totalTokens":200,"resolvedModel":"kimi-k3"}],
         "days":[{"date":"2026-12-13","requests":1,"totalTokens":100,"models":[{\(row),"resolvedModel":"glm-5.3"}]},
                 {"date":"2026-12-19","requests":1,"totalTokens":100,"models":[{\(row)}]}]}
        """)
        let fresh = overview(proxy, nextDay: false)
        #expect(Set(fresh.models.map(\.key)) == ["glm-5.3", "fast-route"])
        #expect(fresh.days.first?.tokensByFamily == [.glm: 100])
        #expect(fresh.days.last?.tokensByFamily == [.other: 100])
        let rolled = overview(proxy, nextDay: true)
        #expect(rolled.models.map(\.key) == ["fast-route"])
        #expect(rolled.days.map(\.totalTokens) == [100])
        #expect(rolled.days.first?.tokensByFamily == [.other: 100])
    }

    @Test func conflictingDailyEvidenceCannotRedistributeAnAggregatePrice() throws {
        let row = #""provider":"opencode-go","model":"fast-route","requests":1,"totalTokens":100"#
        let proxy = try report("""
        {"generatedAt":"2026-12-19T12:00:00Z","summary":{"requests":1,"totalTokens":100,"estimatedCostUsd":0.25},
         "models":[{\(row),"resolvedModel":"kimi-k3","estimatedCostUsd":0.25}],
         "days":[{"date":"2026-12-19","requests":1,"totalTokens":100,"models":[{\(row),"resolvedModel":"glm-5.3"}]}]}
        """)
        let result = overview(proxy, nextDay: false)
        #expect(result.models.map(\.key) == ["fast-route"])
        #expect(result.models.first?.estimatedCostUsd == 0.25)
        #expect(result.days.first?.tokensByFamily == [.glm: 100])
    }

    @Test func conflictingOrUnrelatedRangeEvidenceIsIgnored() throws {
        let route = #""provider":"opencode-go","model":"fast-route","requests":1"#
        for models in [
            #"{\#(route),"totalTokens":100,"resolvedModel":"kimi-k3"},{\#(route),"totalTokens":100,"resolvedModel":"glm-5.3"}"#,
            #"{\#(route),"totalTokens":101,"resolvedModel":"kimi-k3"}"#,
            #"{"provider":"other","model":"fast-route","requests":1,"totalTokens":100,"resolvedModel":"kimi-k3"}"#
        ] {
            let proxy = try report("""
            {"generatedAt":"2026-12-19T12:00:00Z","summary":{"requests":1,"totalTokens":100},
             "models":[\(models)],"days":[{"date":"2026-12-19","requests":1,"totalTokens":100,
             "models":[{\(route),"totalTokens":100}]}]}
            """)
            #expect(overview(proxy, nextDay: false).days.first?.tokensByFamily == [.other: 100])
            #expect(overview(proxy, nextDay: true).models.map(\.key) == ["fast-route"])
        }
    }
}
