import Foundation
import Testing
@testable import QuotaShared

@Suite("Paired watch summary")
struct WatchSummaryTests {
    @Test("Only the three gauges, totals and freshness travel to the watch")
    func compactProjection() throws {
        let snapshot = CompanionSnapshot.demo()
        let context = try WatchSummary.context(snapshot: snapshot, isExample: true)
        let payload = try #require(context[WatchSummary.contextKey])
        #expect(payload.count < 1024)
        let fields = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        #expect(Set(fields.keys) == [
            "generatedAt", "quotaUpdatedAt", "usageUpdatedAt", "timeZoneIdentifier",
            "rings", "todayTokens", "requests", "cacheHitRate", "isExample"
        ])
        let value = try #require(WatchSummary.read(context))
        #expect(value.rings == snapshot.rings)
        #expect(value.rings.first { $0.family == .claude }?.dualLayerRemaining != nil)
        #expect(value.rings.first { $0.family == .gpt }?.dualLayerRemaining != nil)
        #expect(value.rings.first { $0.family == .gemini }?.dualLayerRemaining == nil)
        #expect(value.requests == snapshot.usage(for: .today)?.requests)
        #expect(value.todayTokens == snapshot.usage(for: .today)?.totalTokens)
        #expect(value.isExample)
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

        let enContext = try WatchSummary.context(snapshot: snapshot, isExample: false, languageCode: "en")
        let readEn = try #require(WatchSummary.read(enContext))
        #expect(readEn.languageCode == "en")

        let zhContext = try WatchSummary.context(snapshot: snapshot, isExample: true, languageCode: "zh-Hans")
        let readZh = try #require(WatchSummary.read(zhContext))
        #expect(readZh.languageCode == "zh-Hans")
    }
}
