import Foundation
import Testing
@testable import QuotaCore

@Suite("Native Splash usage")
struct SplashUsageTests {
    private let local = "local/Qwen4-35B-A3B-Unbound"
    private let now = Date(timeIntervalSince1970: 1_704_110_400)
    private let metrics = LocalModelMetrics(
        requests: 2, inputTokens: 90, outputTokens: 10, cacheReadTokens: 45,
        timedOutputTokens: 10, timedDurationMs: 500
    )

    private var history: LocalModelHistory { LocalModelHistory(days: ["2024-01-01": metrics], timeZone: .gmt) }

    private func report(
        _ json: String? = nil, source: OverviewSourceFilter = .all, installed: Bool = true
    ) throws -> OverviewReport {
        let proxy = try json.map { try OcxUsageMapper.map(jsonData: Data($0.utf8), expectedRange: .all, timeZone: .gmt) }
        return OverviewReport.build(
            ocx: proxy, agy: nil, range: .all, sourceFilter: source, now: now, timeZone: .gmt,
            localHistory: installed ? history : nil
        )
    }

    @Test("Direct clients have zero cost without any proxy CLI, database or account")
    func directUsage() throws {
        for filter in [OverviewSourceFilter.all, .splash] {
            let usage = try report(source: filter)
            #expect(usage.hasUsage)
            #expect(usage.participatingSources.isEmpty)
            #expect(usage.summary.requests == 2)
            #expect(usage.summary.measuredRequests == 2)
            #expect(usage.summary.cacheHitRate == 0.5)
            #expect(usage.summary.throughputTokensPerSec == 20)
            #expect(usage.summary.totalTokens == 100)
            #expect(usage.summary.estimatedCostUsd == 0)
            #expect(usage.summary.unpricedTokens == 0)
            #expect(usage.days.first?.totalTokens == 100)
            #expect(usage.models.first?.isFree == true)
            #expect(usage.models.first?.estimatedCostUsd == 0)
            #expect(usage.models.first?.displayName == "Qwen4 35B")
            #expect(usage.providers.first?.displayName == "Splash")
            #expect(usage.apps.first?.totalTokens == 100)
        }
        #expect(try !report(installed: false).hasUsage)
    }

    @Test("A proxy-only copy never supplies a local card or stale usage after uninstall")
    func noBackfill() throws {
        let json = """
        {"summary":{"requests":1,"measuredRequests":1,"totalTokens":100,"inputTokens":80,"outputTokens":20},
         "models":[{"provider":"qwen-local","model":"\(local)","requests":1,"totalTokens":100}],
         "providers":[{"provider":"qwen-local","requests":1,"totalTokens":100}],
         "apps":[{"client":"unknown","requests":1,"totalTokens":100}],
         "accounts":[{"accountLogLabel":"unknown","requests":1,"totalTokens":100}],
         "days":[{"date":"2024-01-01","requests":1,"totalTokens":100}]}
        """
        let usage = try report(json)
        #expect(usage.summary.totalTokens == 100)
        #expect(usage.summary.requests == 2)
        #expect(usage.summary.estimatedCostUsd == 0)
        #expect(usage.days.map(\.totalTokens) == [100])
        #expect(usage.models.map(\.displayName) == ["Qwen4 35B"])
        #expect(usage.accounts.isEmpty)
        for empty in [try report(json, installed: false), try report(json, source: .ocx)] {
            #expect(!empty.hasUsage)
            #expect(empty.models.isEmpty && empty.providers.isEmpty && empty.apps.isEmpty)
            #expect(empty.summary.totalTokens == 0)
            #expect(empty.days.isEmpty)
            #expect(empty.summary.throughputTokensPerSec == nil)
        }
    }

    @Test("Daily and aggregate copies are subtracted once, including when day details were truncated")
    func mixed() throws {
        let models = """
        [{"provider":"qwen-local","model":"\(local)","requests":3,"measuredRequests":3,
          "inputTokens":467,"outputTokens":82,"totalTokens":549,"unpricedRequests":3},
         {"provider":"paid","model":"\(local)","requests":4,"measuredRequests":4,
          "inputTokens":600,"outputTokens":40,"totalTokens":640,"estimatedCostUsd":0.25}]
        """
        for dayRows in [models, "[]"] {
            let json = """
            {"summary":{"requests":7,"measuredRequests":7,"reportedRequests":7,"totalTokens":1189,
             "unpricedRequests":3,"inputTokens":1067,"outputTokens":122,"estimatedCostUsd":0.25},
             "models":\(models),
             "days":[{"date":"2024-01-01","requests":7,"measuredRequests":7,"totalTokens":1189,"models":\(dayRows)}],
             "apps":[{"client":"codex","requests":4,"measuredRequests":4,"totalTokens":640,"estimatedCostUsd":0.25},
                     {"client":"unknown","requests":1,"measuredRequests":1,"unpricedRequests":1,"totalTokens":53},
                     {"client":"unknown","requests":2,"measuredRequests":2,"unpricedRequests":2,"totalTokens":496}]}
            """
            let usage = try report(json)
            #expect(usage.summary.totalTokens == 740)
            #expect(usage.summary.inputTokens == 690)
            #expect(usage.summary.outputTokens == 50)
            #expect(usage.summary.requests == 6 && usage.summary.measuredRequests == 6)
            #expect(usage.summary.excludedRequests == 0)
            #expect(usage.summary.unpricedTokens == 0)
            #expect(usage.summary.estimatedCostUsd == 0.25)
            #expect(usage.days.map(\.totalTokens) == [740])
            #expect(usage.models.count == 2)
            #expect(usage.models.filter(\.isFree).map(\.totalTokens) == [100])
            #expect(usage.apps.map(\.key).sorted() == ["codex", "splash"])
            let routed = try report(json, source: .ocx)
            #expect(routed.summary.totalTokens == 640)
            #expect(routed.models.count == 1 && !routed.models[0].isFree)
            #expect(routed.days.map(\.totalTokens) == [640])
            let native = try report(json, source: .splash)
            #expect(native.summary.totalTokens == 100)
            #expect(native.summary.estimatedCostUsd == 0)
            #expect(native.models.map(\.totalTokens) == [100])
        }
    }

    @Test("Ambiguous dates affect only all-time usage, and history never leaks between zones")
    func historyBounds() {
        let older = LocalModelMetrics(requests: 1, inputTokens: 7)
        let dated = LocalModelHistory(days: history.days, timeZone: .gmt, unassigned: older)
        func read(_ range: UsageRange, zone: TimeZone = .gmt) -> OverviewReport {
            OverviewReport.build(ocx: nil, agy: nil, range: range, now: now, timeZone: zone, localHistory: dated)
        }
        #expect(read(.all).summary.totalTokens == 107)
        #expect(read(.all).days.map(\.totalTokens) == [100])
        #expect(read(.all).mayBeTruncated)
        #expect(read(.today).summary.totalTokens == 100)
        #expect(!read(.today).mayBeTruncated)
        #expect(!read(.all, zone: TimeZone(secondsFromGMT: 3600)!).hasUsage)
    }
}
