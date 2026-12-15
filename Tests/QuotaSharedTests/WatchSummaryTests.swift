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

    @Test("Midnight on the source Mac invalidates today's label and missing readings stay absent")
    func midnight() {
        let date = Date(timeIntervalSince1970: 57_590)
        let snapshot = CompanionSnapshot(
            generatedAt: date, timeZoneIdentifier: "Asia/Taipei", quotaUpdatedAt: nil,
            usageUpdatedAt: date, rings: [], overallAlertLevel: .none, groups: [], usage: []
        )
        let summary = WatchSummary(snapshot: snapshot, isExample: false)
        #expect(summary.isToday(at: date))
        #expect(!summary.isToday(at: date.addingTimeInterval(20)))
        #expect(summary.todayTokens == nil)
        #expect(summary.cacheHitRate == nil)
        #expect(summary.rings.isEmpty)
    }
}
