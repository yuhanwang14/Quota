import Foundation
import QuotaShared
import Testing

@Suite("Companion account isolation and trends")
struct CompanionActivityTests {
    private func snapshot(at now: Date, zone: String) -> CompanionSnapshot {
        CompanionSnapshot(
            generatedAt: now, timeZoneIdentifier: zone, quotaUpdatedAt: nil,
            usageUpdatedAt: nil, rings: [], overallAlertLevel: .none, groups: [], usage: []
        )
    }

    @Test("An account-bound cache rejects another account and an unverified launch")
    func accountCache() throws {
        let original = snapshot(at: Date(timeIntervalSince1970: 100), zone: "UTC")
        let entry = CompanionCacheEntry(userHash: "alpha", payload: try CompanionSnapshotCodec.encode(original))
        let stored = try PropertyListEncoder().encode(entry)
        let restored = try PropertyListDecoder().decode(CompanionCacheEntry.self, from: stored)
        #expect(restored.snapshot(for: "alpha") == original)
        #expect(restored.snapshot(for: "beta") == nil)
        #expect(restored.snapshot(for: nil) == nil)
        #expect(CompanionCacheEntry(userHash: "", payload: Data()).snapshot(for: "") == nil)
    }

    @Test("Same-second snapshots have a stable winner until its record is deleted")
    func sameSecond() throws {
        let now = Date(timeIntervalSince1970: 100)
        let a = snapshot(at: now, zone: "UTC")
        let b = snapshot(at: now, zone: "Asia/Taipei")
        func select(_ names: [String]) throws -> CompanionSnapshotSelection {
            var selection = CompanionSnapshotSelection()
            for name in names {
                let payload = try CompanionSnapshotCodec.encode(name == "a" ? a : b)
                selection.consider(recordName: name, generatedAt: now, payload: payload)
            }
            return selection
        }
        let winner = try select(["a", "b"])
        #expect(winner.snapshot == b)
        #expect(try select(["b", "a"]).snapshot == b)
        #expect(try select(["a"]).snapshot == a)
        #expect(try select([]).state == .empty)
        var withBadRecord = winner
        withBadRecord.consider(recordName: "c", generatedAt: now.addingTimeInterval(1), payload: nil)
        #expect(withBadRecord.snapshot == b)
        #expect(withBadRecord.state == .unreadable)
    }

    private func point(_ day: String, _ value: Int64) -> CompanionDailyPoint {
        CompanionDailyPoint(date: day, totalTokens: value, estimatedCostUsd: nil, claudeTokens: 0,
                            gptTokens: value / 2, geminiTokens: 0, otherTokens: 0)
    }

    @Test("Monday boundaries and missing weeks count in a four-week mean")
    func weekBuckets() throws {
        let time = try Date("2026-12-13T17:00:00Z", strategy: .iso8601)
        let zone = try #require(TimeZone(identifier: "Asia/Taipei"))
        let points = [point("2026-12-14", 16), point("2026-12-13", 8),
                      point("2026-11-16", 32), point("2026-11-23", 4), point("bad", 1)]
        let activity = CompanionActivity(points: points, range: .all, asOf: time, timeZone: zone)
        #expect(activity.weeks.map(\.total) == [32, 4, 0, 8, 16])
        #expect(activity.weeks.last?.average == 7)
        #expect(activity.days.last?.families[.other] == 8)
        #expect(activity.days.count == 29)
    }

    @Test("Daily rolling mean fills gaps, excludes future dates and uses the Mac date")
    func dailyBuckets() throws {
        let time = try Date("2026-12-13T17:00:00Z", strategy: .iso8601)
        let points = [point("2026-12-07", 7), point("2026-12-13", 14), point("2026-12-14", 30)]
        let trend = CompanionActivity(points: points, range: .thirtyDays, asOf: time, timeZone: .gmt)
        #expect(trend.days.count == 30)
        #expect(trend.days.last?.average == 3)
        #expect(trend.days.last?.total == 14)
        let short = CompanionActivity(points: points, range: .sevenDays, asOf: time, timeZone: .gmt)
        #expect(short.days.count == 7)
        #expect(short.days.allSatisfy { $0.average == nil })
    }
}
