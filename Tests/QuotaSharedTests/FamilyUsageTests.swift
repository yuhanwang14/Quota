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
            #expect(usage.familyUsage.count == 8)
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
        #expect(watch.families?.count == 8)
        #expect(watch.families?.contains { $0.family == .grok } == true)
        #expect(watch.topModels?.contains { $0.family == .grok } == false)
        #expect(CompanionSnapshot.demo(now: now).usage(for: .today)?.familyUsage.count == 2)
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
