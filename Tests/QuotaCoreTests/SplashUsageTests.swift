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

    @Test("All ranges, charts and devices rank native and paid requests together exactly once")
    func unifiedUsage() throws {
        let rows = """
        [{"provider":"openai","model":"gpt-6.3-astra","requests":1,"measuredRequests":1,
          "inputTokens":48,"outputTokens":2,"totalTokens":50,"estimatedCostUsd":0.25}]
        """
        let json = """
        {"summary":{"requests":1,"measuredRequests":1,"totalTokens":50,
         "inputTokens":48,"outputTokens":2,"estimatedCostUsd":0.25},
         "models":\(rows),
         "days":[{"date":"2024-01-01","requests":1,"measuredRequests":1,"totalTokens":50,"models":\(rows)}]}
        """
        let proxy = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .all, timeZone: .gmt)
        let state = SourceFetchState(value: proxy, fetchedAt: now)
        var snapshot = CoordinatorSnapshot(ocxUsageToday: state, ocxUsage7d: state, ocxUsage30d: state, ocxUsageAll: state)
        let preferences = UserPreferences()
        func fingerprint() -> CompanionStateFingerprint {
            CompanionStateFingerprint(snapshot: snapshot, preferences: preferences, now: now, timeZone: .gmt)
        }
        let before = fingerprint()
        snapshot.localModel = LocalModelSnapshot(history: history, updatedAt: now)
        #expect(fingerprint() != before)
        let reports = CompanionSnapshotProjector.overviewReports(for: snapshot, preferences: preferences, now: now, timeZone: .gmt)
        for range in UsageRange.allCases {
            let usage = try #require(reports[range])
            #expect(usage.summary.totalTokens == 150)
            #expect(usage.summary.requests == 3)
            #expect(usage.summary.estimatedCostUsd == 0.25)
            #expect(usage.models.count == 2)
            #expect(usage.days.first?.tokensByFamily[.qwen] == 100)
            #expect(usage.days.first?.tokensByFamily[.gpt] == 50)
            #expect(usage.days.first?.totalTokens == 150)
        }
        let projected = CompanionSnapshotProjector.project(
            snapshot: snapshot, preferences: preferences, usageReports: reports, now: now, timeZone: .gmt
        )
        let data = try CompanionSnapshotCodec.encode(projected)
        let phone = try CompanionSnapshotCodec.decode(data)
        #expect(!String(decoding: data, as: UTF8.self).contains("\"localModel\""))
        #expect(!phone.rings.contains { $0.family == .qwen })
        for range in CompanionUsageRange.allCases {
            let usage = try #require(phone.usage(for: range))
            let ranking = CompanionModelRanking(models: usage.allModels)
            #expect(ranking.top.first?.displayName == "Qwen4 35B")
            #expect(ranking.top.first?.family == .qwen)
            #expect(ranking.top.first?.totalTokens == 100)
            #expect(usage.totalTokens == 150 && usage.inputTokens == 138 && usage.outputTokens == 12)
            #expect(usage.estimatedCostUsd == 0.25 && usage.requests == 3)
            let activity = CompanionActivity(points: usage.daily, range: range, asOf: now, timeZone: .gmt)
            #expect(activity.days.last?.total == 150)
            #expect(activity.weeks.last?.families[.qwen] == 100)
            #expect(activity.weeks.last?.total == 150)
        }
        let watch = try #require(WatchSummary.read(try WatchSummary.context(snapshot: phone, isExample: false)))
        #expect(watch.topModels?.first?.family == .qwen)
        #expect(watch.todayTokens == 150 && watch.requests == 3)
        #expect(watch.estimatedCostUsd == 0.25)
        #expect(!watch.rings.contains { $0.family == .qwen })
    }

    @Test("Discovery puts Qwen in the normal ranking, including the collapsed rows")
    func collapsedQwen() throws {
        let today = try #require(CompanionSnapshot.demo(now: now, includesQwen: true).usage(for: .today))
        let qwen = try #require(today.allModels.first { $0.family == .qwen })
        let others = (1...6).map {
            CompanionModelRow(displayName: "Model \($0)", isUnclassified: false, family: .gpt,
                              requests: 1, totalTokens: qwen.totalTokens + Int64($0), estimatedCostUsd: 1)
        }
        let ranking = CompanionModelRanking(models: [qwen] + others)
        #expect(ranking.top.count == 5)
        #expect(ranking.remaining.last == qwen)
        #expect(today.totalTokens == today.allModels.reduce(0) { $0 + $1.totalTokens })
        #expect(today.requests == today.allModels.reduce(0) { $0 + $1.requests })
        let plain = try #require(CompanionSnapshot.demo(now: now).usage(for: .today))
        #expect(plain.estimatedCostUsd == today.estimatedCostUsd)
        #expect(plain.totalTokens + qwen.totalTokens == today.totalTokens)
        #expect(!plain.allModels.contains { $0.family == .qwen })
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
            let model = try #require(usage.models.first)
            let source = try #require(model.sources.first)
            #expect(model.estimatedCostUsd == 0)
            #expect(MetricFormatters.formatEstimatedCostUsd(model.estimatedCostUsd, unpricedTokens: model.unpricedTokens) == "$0.00")
            #expect(MetricFormatters.formatEstimatedCostUsd(source.estimatedCostUsd, unpricedTokens: source.unpricedTokens) == "$0.00")
            #expect(model.displayName == "Qwen4 35B")
            #expect(usage.providers.first?.displayName == "Splash")
            #expect(usage.apps.first?.totalTokens == 100)
        }
        #expect(try !report(installed: false).hasUsage)
    }

    @Test("A proxy-only copy cannot reintroduce stale usage after uninstall")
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
