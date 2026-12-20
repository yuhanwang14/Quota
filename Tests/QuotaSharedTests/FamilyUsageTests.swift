import Foundation
import Testing
@testable import QuotaShared

@Suite("Cross-device brand presentation")
struct FamilyUsageTests {
    private let now = Date(timeIntervalSince1970: 1_768_000_000)

    @Test("Both widget projections preserve daily colours, including native Qwen, without carrying models")
    func glance() throws {
        let snapshot = CompanionSnapshot.demo(now: now, includesBrands: true)
        let desktop = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(snapshot.desktopProjection()))
        for usage in desktop.usage {
            let source = try #require(snapshot.usage(for: usage.range))
            #expect(usage.familyUsage == source.familyUsage)
            #expect(usage.models.isEmpty && usage.estimatedCostUsd == nil)
            #expect(usage.daily.map(\.measuredFamilies) == source.daily.map(\.measuredFamilies))
            #expect(usage.familyUsage.map(\.family) == [.claude, .gpt, .gemini, .grok, .deepseek, .qwen, .glm, .kimi, .minimax])
            #expect(usage.familyUsage.reduce(Int64(0)) { $0 + $1.tokens } == source.totalTokens)
        }
    }

    @Test("Daily evidence fills missing model rows without double counting overlapping evidence")
    func coverage() {
        let partial = FamilyUsage.totals(
            models: [(.glm, 50), (.qwen, 120)], totalTokens: 250,
            daily: [[.glm: 80, .qwen: 90], [.kimi: 25, .other: 30]]
        )
        #expect(Dictionary(uniqueKeysWithValues: partial.map { ($0.family, $0.tokens) }) == [
            .glm: 80, .qwen: 120, .kimi: 25, .other: 25
        ])
        let missing = FamilyUsage.totals(models: [], totalTokens: 100, daily: [[.glm: 100]])
        #expect(missing.map(\.family) == [.glm])
        #expect(missing.first?.tokens == 100)
        let inconsistent = FamilyUsage.totals(models: [(.glm, 80)], totalTokens: 100, daily: [[.kimi: 70]])
        #expect(inconsistent.reduce(Int64(0)) { $0 + $1.tokens } == 100)
        #expect(inconsistent.last?.family == .other)
        let saturated = FamilyUsage.totals(models: [(.grok, Int64.max), (.grok, 20)], totalTokens: Int64.max, daily: [])
        #expect(saturated.first?.tokens == Int64.max)
    }

    @Test("Extended families travel beside original wire fields and never create watch rings")
    func wireFormat() throws {
        let snapshot = CompanionSnapshot.demo(now: now, includesBrands: true)
        let today = try #require(snapshot.currentDay(at: now))
        for row in today.allModels {
            let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
            #expect(object["family"] as? String == row.family.legacyFamily.rawValue)
            #expect(object["usageFamily"] as? String == (row.family == .qwen ? "qwen" : nil))
            #expect(object["usageBrand"] as? String == row.family.usageBrand?.rawValue)
        }
        let phone = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(snapshot))
        let context = try WatchSummary.context(snapshot: phone, isExample: false)
        let watch = try #require(WatchSummary.read(context))
        #expect(watch.rings.map(\.family) == [.claude, .gpt, .gemini])
        #expect(watch.families == today.familyUsage)
        #expect(watch.topModels?.count == 5)
        #expect(watch.families?.count == 9)
        #expect(watch.families?.contains { $0.family == .grok } == true)
        #expect(watch.topModels?.contains { $0.family == .grok } == false)
        #expect(CompanionSnapshot.demo(now: now).usage(for: .today)?.familyUsage.count == 2)
    }

    @Test("Sparse family grids omit inactive brands and compact in a stable order")
    func sparseUsage() {
        let mixed: [CompanionModelFamily: Int64] = [
            .deepseek: 12, .llama: 6, .qwen: 0, .glm: -1, .grok: 2, .gemini: 1, .other: 4
        ]
        #expect(FamilyUsage.ordered(mixed).map(\.family) == [.gemini, .grok, .deepseek, .llama, .other])
        #expect(FamilyUsage.ordered([.deepseek: 0, .grok: 0]).isEmpty)
        #expect(CompanionModelFamily.ringFamilies == [.claude, .gpt, .gemini])
    }

    @Test("The whole catalogue round-trips without overcounting on the phone, widget or watch")
    func expandedCatalogue() throws {
        let counts = Dictionary(uniqueKeysWithValues: CompanionModelFamily.allCases.enumerated().map {
            ($0.element, Int64($0.offset + 1))
        })
        let total = counts.values.reduce(0, +)
        let ordered = FamilyUsage.ordered(counts)
        let date = Date(timeIntervalSince1970: 1_704_110_400)
        let day = CompanionDailyPoint(
            date: "2024-01-01", totalTokens: total, estimatedCostUsd: nil,
            claudeTokens: 1, gptTokens: 2, geminiTokens: 3,
            qwenTokens: counts[.qwen], glmTokens: counts[.glm], kimiTokens: counts[.kimi],
            minimaxTokens: counts[.minimax], grokTokens: counts[.grok],
            additionalTokens: counts, otherTokens: counts[.other] ?? 0
        )
        let usage = CompanionUsageSummary(
            range: .today, requests: counts.count, totalTokens: total, inputTokens: total, outputTokens: 0,
            cacheReadTokens: 0, cacheHitRate: nil, estimatedCostUsd: nil, unpricedTokens: 0,
            daily: [day], models: [], fullFamilyUsage: ordered
        )
        let snapshot = CompanionSnapshot(
            generatedAt: date, timeZoneIdentifier: "GMT", quotaUpdatedAt: nil, usageUpdatedAt: date,
            rings: [], overallAlertLevel: .none, groups: [], usage: [usage]
        )
        let phone = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(snapshot))
        let summary = try #require(phone.currentDay(at: date))
        let legacy = try #require(summary.fullFamilyUsage)
        #expect(legacy.count == 9)
        #expect(legacy.reduce(Int64(0)) { $0 + $1.tokens } == total)
        #expect(legacy.allSatisfy { CompanionModelFamily.originalUsageFamilies.contains($0.family) })
        #expect(summary.familyUsage == ordered)
        #expect(phone.desktopProjection().currentDay(at: date)?.familyUsage == ordered)
        let activity = CompanionActivity(points: summary.daily, range: .today, asOf: date, timeZone: .gmt)
        #expect(activity.days.first?.families == counts)
        #expect(activity.weeks.first?.total == total)
        let context = try WatchSummary.context(snapshot: phone, isExample: false)
        let data = try #require(context[WatchSummary.contextKey])
        #expect(data.count < 8192)
        #expect(WatchSummary.read(context)?.families == ordered)
        let wire = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let brands = try #require(wire["extraFamilyTokens"] as? [String: Int64])
        #expect(brands.count == counts.count - legacy.count)
        #expect(brands["deepseek"] == counts[.deepseek])
        #expect(brands["grok"] == nil)
    }

    @Test("New watch fields can only split Other and leave unknown future keys there")
    func wireValidation() throws {
        let context = try WatchSummary.context(snapshot: .demo(now: now), isExample: false)
        let data = try #require(context[WatchSummary.contextKey])
        var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields["families"] = [["family": "other", "tokens": 10]]
        func read(_ extra: [String: Int64]) throws -> [FamilyUsage]? {
            fields["extraFamilyTokens"] = extra
            let encoded = try JSONSerialization.data(withJSONObject: fields)
            return WatchSummary.read([WatchSummary.contextKey: encoded])?.families
        }
        #expect(try read(["deepseek": 8, "new-family": 2]) == FamilyUsage.ordered([.deepseek: 8, .other: 2]))
        #expect(try read(["deepseek": 10]) == FamilyUsage.ordered([.deepseek: 10]))
        #expect(try read(["deepseek": -1]) == nil)
        #expect(try read(["gpt": 5]) == nil)
        #expect(try read(["other": 5]) == nil)
        #expect(try read(["deepseek": 8, "llama": 5]) == nil)
        fields["families"] = [["family": "other", "tokens": Int64.max]]
        #expect(try read(["deepseek": Int64.max, "llama": 1]) == nil)
    }

    @Test("Unknown future strings become Other and malformed brand totals cannot enter a watch context")
    func unexpectedValues() throws {
        let raw = Data(#""new-family""#.utf8)
        #expect(try JSONDecoder().decode(CompanionModelFamily.self, from: raw) == .other)
        let context = try WatchSummary.context(snapshot: .demo(now: now), isExample: false)
        let data = try #require(context[WatchSummary.contextKey])
        var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields["families"] = [["family": "qwen", "tokens": -2]]
        #expect(try WatchSummary.read([WatchSummary.contextKey: JSONSerialization.data(withJSONObject: fields)]) == nil)
        fields["families"] = Array(repeating: ["family": "qwen", "tokens": 1], count: 2)
        #expect(try WatchSummary.read([WatchSummary.contextKey: JSONSerialization.data(withJSONObject: fields)]) == nil)
    }
}
