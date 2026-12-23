import Foundation
import Testing
@testable import QuotaShared

@Suite("Paired watch summary")
struct WatchSummaryTests {
    @Test("The watch receives daily metrics and five safe model rows without accounts or history")
    func compactProjection() throws {
        let snapshot = CompanionSnapshot.demo()
        let context = try WatchSummary.context(snapshot: snapshot, isExample: false)
        let payload = try #require(context[WatchSummary.contextKey])
        #expect(payload.count < 2048)
        let fields = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        #expect(Set(fields.keys) == [
            "generatedAt", "quotaUpdatedAt", "usageUpdatedAt", "timeZoneIdentifier",
            "rings", "todayTokens", "requests", "requestCountIncomplete", "cacheHitRate", "isExample",
            "inputTokens", "outputTokens", "estimatedCostUsd", "topModels",
            "remainingModelCount", "remainingModelTokens", "families"
        ])
        let value = try #require(WatchSummary.read(context))
        let families = try #require(fields["families"] as? [[String: Any]])
        #expect(families.allSatisfy { Set($0.keys) == ["family", "tokens"] })
        #expect(value.families == snapshot.usage(for: .today)?.familyUsage)
        #expect(value.rings == snapshot.rings)
        #expect(value.rings.first { $0.family == .claude }?.dualLayerRemaining != nil)
        #expect(value.rings.first { $0.family == .gpt }?.dualLayerRemaining != nil)
        #expect(value.rings.first { $0.family == .gemini }?.dualLayerRemaining == nil)
        #expect(value.requests == snapshot.usage(for: .today)?.requests)
        #expect(value.todayTokens == snapshot.usage(for: .today)?.totalTokens)
        let today = try #require(snapshot.usage(for: .today))
        let models = try #require(fields["topModels"] as? [[String: Any]])
        #expect(models.count == 5)
        for row in models {
            #expect(Set(row.keys) == ["displayName", "family", "totalTokens", "requests", "requestCountIncomplete"])
        }
        #expect(value.remainingModelCount == today.allModels.count - 5)
        #expect(value.inputTokens == today.inputTokens)
        #expect(value.outputTokens == today.outputTokens)
        #expect(value.estimatedCostUsd == today.estimatedCostUsd)
        #expect(!value.isExample)
    }

    @Test("Upgrading a paired watch discards an old example without blocking a real reading")
    func rejectsLegacyExamples() throws {
        let snapshot = CompanionSnapshot.demo()
        let example = try WatchSummary.context(snapshot: snapshot, isExample: true, languageCode: "zh-Hans")
        #expect(WatchSummary.read(example) == nil)
        let reading = try WatchSummary.context(snapshot: snapshot, isExample: false, languageCode: "zh-Hans")
        #expect(WatchSummary.read(reading)?.rings == snapshot.rings)
    }

    @Test("The watch rejects unsafe or oversized model lists from a paired phone")
    func invalidModels() throws {
        let context = try WatchSummary.context(snapshot: .demo(), isExample: false)
        let payload = try #require(context[WatchSummary.contextKey])
        var fields = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        let models = try #require(fields["topModels"] as? [[String: Any]])
        var row = try #require(models.first)
        fields["topModels"] = models + [row]
        let tooMany = try JSONSerialization.data(withJSONObject: fields)
        #expect(WatchSummary.read([WatchSummary.contextKey: tooMany]) == nil)
        for name in ["private@example.invalid", String(repeating: "👩🏽‍💻", count: 64), ""] {
            row["displayName"] = name
            fields["topModels"] = [row]
            let invalid = try JSONSerialization.data(withJSONObject: fields)
            #expect(WatchSummary.read([WatchSummary.contextKey: invalid]) == nil)
        }
    }

    @Test("An account reset overwrites the last context and invalid payloads stay empty")
    func invalidation() throws {
        let clear = try WatchSummary.context(snapshot: nil, isExample: false)
        #expect(clear[WatchSummary.contextKey] == Data())
        #expect(WatchSummary.read(clear) == nil)
        #expect(WatchSummary.read(["quota.watch.v2": Data()]) == nil)
        #expect(WatchSummary.read([WatchSummary.contextKey: Data([1])]) == nil)
        #expect(WatchSummary.read([WatchSummary.contextKey: Data(count: 8193)]) == nil)
    }

    @Test("Midnight on the source Mac invalidates today's label based on generatedAt and ignores stale usageUpdatedAt")
    func midnight() {
        let date = Date(timeIntervalSince1970: 57_590)
        let nextDay = date.addingTimeInterval(20)
        let snapshot = CompanionSnapshot(
            generatedAt: date, timeZoneIdentifier: "Asia/Taipei", quotaUpdatedAt: nil,
            usageUpdatedAt: date, rings: [], overallAlertLevel: .none, groups: [], usage: []
        )
        let summary = WatchSummary(snapshot: snapshot, isExample: false)
        #expect(summary.isToday(at: date))
        #expect(!summary.isToday(at: nextDay))
        #expect(summary.todayTokens == nil)
        #expect(summary.cacheHitRate == nil)
        #expect(summary.rings.isEmpty)

        let laterToday = date.addingTimeInterval(35 * 60)
        let crossDayUsage = CompanionSnapshot(
            generatedAt: laterToday, timeZoneIdentifier: "Asia/Taipei", quotaUpdatedAt: laterToday,
            usageUpdatedAt: date, rings: [], overallAlertLevel: .none, groups: [], usage: []
        )
        let freshSummary = WatchSummary(snapshot: crossDayUsage, isExample: false)
        #expect(freshSummary.isToday(at: laterToday))
        #expect(freshSummary.languageCode == nil)
    }

    @Test("WatchSummary preserves optional languageCode and decodes legacy payloads without languageCode")
    func languageCodeCompatibility() throws {
        let snapshot = CompanionSnapshot.demo()
        let legacyJSON = """
        {
          "generatedAt": 0,
          "timeZoneIdentifier": "UTC",
          "rings": [],
          "isExample": false
        }
        """
        let decodedLegacy = try JSONDecoder().decode(WatchSummary.self, from: Data(legacyJSON.utf8))
        #expect(decodedLegacy.languageCode == nil)
        #expect(decodedLegacy.topModels == nil)
        #expect(decodedLegacy.remainingModelCount == nil)
        #expect(decodedLegacy.estimatedCostUsd == nil)
        #expect(decodedLegacy.inputTokens == nil)
        #expect(decodedLegacy.outputTokens == nil)

        let enContext = try WatchSummary.context(snapshot: snapshot, isExample: false, languageCode: "en")
        let readEn = try #require(WatchSummary.read(enContext))
        #expect(readEn.languageCode == "en")

        let zhContext = try WatchSummary.context(snapshot: snapshot, isExample: false, languageCode: "zh-Hans")
        let readZh = try #require(WatchSummary.read(zhContext))
        #expect(readZh.languageCode == "zh-Hans")
    }
}
