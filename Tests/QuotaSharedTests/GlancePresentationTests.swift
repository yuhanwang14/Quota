import Foundation
import QuotaShared
import Testing

@Suite("Glance presentation")
struct GlancePresentationTests {
    private func point(_ date: String, _ total: Int64) -> CompanionDailyPoint {
        CompanionDailyPoint(
            date: date, totalTokens: total, estimatedCostUsd: nil,
            claudeTokens: total, gptTokens: 0, geminiTokens: 0, otherTokens: 0
        )
    }

    private func report(
        _ range: CompanionUsageRange, _ total: Int64, _ points: [CompanionDailyPoint] = []
    ) -> CompanionUsageSummary {
        CompanionUsageSummary(
            range: range, requests: 0, totalTokens: total, inputTokens: total, outputTokens: 0,
            cacheReadTokens: 0, cacheHitRate: nil, estimatedCostUsd: nil, unpricedTokens: 0,
            daily: points, models: []
        )
    }

    private func snapshot(
        _ date: Date, _ usage: [CompanionUsageSummary], zone: String = "Asia/Tokyo"
    ) -> CompanionSnapshot {
        CompanionSnapshot(
            generatedAt: date, timeZoneIdentifier: zone, quotaUpdatedAt: date, usageUpdatedAt: date,
            rings: [], overallAlertLevel: .none, groups: [], usage: usage
        )
    }

    @Test("Source midnight retires both totals and keeps observed history, including a measured zero")
    func midnight() throws {
        let before = try Date("2026-12-22T14:59:00Z", strategy: .iso8601)
        let after = before.addingTimeInterval(120)
        let sample = snapshot(before, [
            report(.today, 84),
            report(.sevenDays, 94, [
                point("2026-12-20", 10), point("2026-12-21", 0), point("2026-12-22", 84),
                point("2026-12-23", 123)
            ])
        ])
        for source in [sample, sample.desktopProjection()] {
            #expect(source.glanceDayEnd == before.addingTimeInterval(60))
            #expect(!source.isGlanceUsageStale(at: before))
            #expect(source.isGlanceUsageStale(at: source.glanceDayEnd))
            #expect(!source.isQuotaStale(now: after))
            #expect(source.glanceDays(at: before).last?.total == 84)
            #expect(source.currentDay(at: after) == nil)
            #expect(source.sevenDaySummary(at: after) == nil)
            let days = source.glanceDays(at: after)
            #expect(days.count == 7)
            #expect(days.map(\.total) == [nil, nil, nil, 10, 0, 84, nil])
            #expect(days[5].families[.claude] == 84)
            #expect(days[6].families.isEmpty)
            #expect(source.glanceDays(at: after.addingTimeInterval(7 * 86400)).allSatisfy { $0.total == nil })
        }
    }

    @Test("Missing summaries stay unknown, an observed day can stand alone, and zero is a reading")
    func sparseReports() throws {
        let date = try Date("2026-12-23T00:01:00Z", strategy: .iso8601)
        #expect(snapshot(date, []).glanceDays(at: date).allSatisfy { $0.total == nil })
        let zero = snapshot(date, [report(.today, 0), report(.sevenDays, 0)])
        #expect(zero.glanceDays(at: date).allSatisfy { $0.total == 0 })
        #expect(zero.currentDay(at: date)?.totalTokens == 0)
        let today = snapshot(date, [report(.today, 12, [point("2026-12-23", 12)])])
        #expect(today.glanceDays(at: date).map(\.total) == [nil, nil, nil, nil, nil, nil, 12])
        #expect(today.glanceDays(at: date).last?.families[.claude] == 12)
        #expect(!today.isGlanceUsageStale(at: date.addingTimeInterval(1799)))
        #expect(today.isGlanceUsageStale(at: date.addingTimeInterval(1800)))
    }

    @Test("A short daylight-saving day ends at local midnight")
    func daylightSaving() throws {
        let date = try Date("2026-03-08T08:00:00Z", strategy: .iso8601)
        let source = snapshot(date, [report(.today, 0)], zone: "America/Los_Angeles")
        #expect(source.glanceDayEnd == date.addingTimeInterval(23 * 3600))
        #expect(source.glanceDays(at: source.glanceDayEnd).map(\.total) == [nil, nil, nil, nil, nil, 0, nil])
    }

    @Test("Desktop summaries preserve incomplete request counts without hiding confirmed zero")
    func requests() throws {
        let date = try Date("2026-12-23T00:01:00Z", strategy: .iso8601)
        let week = CompanionUsageSummary(
            range: .sevenDays, requests: 12, totalTokens: 300, inputTokens: 240, outputTokens: 60,
            cacheReadTokens: 120, cacheHitRate: 0.5, estimatedCostUsd: nil, unpricedTokens: 0,
            daily: [], models: [], requestCountIncomplete: true
        )
        let original = snapshot(date, [report(.today, 0), week])
        let data = try CompanionSnapshotCodec.encode(original.desktopProjection())
        let stored = try CompanionSnapshotCodec.decode(data)
        let weekly = try #require(stored.sevenDaySummary(at: date))
        #expect(weekly.requestCountIncomplete == true)
        #expect(weekly.completeRequests == nil)
        #expect(weekly.cacheHitRate == 0.5)
        #expect(stored.currentDay(at: date)?.completeRequests == 0)
    }

    @Test("An older fetch date affects freshness without discarding today's generated report")
    func delayedSource() throws {
        let date = try Date("2026-12-22T15:01:00Z", strategy: .iso8601)
        let source = CompanionSnapshot(
            generatedAt: date, timeZoneIdentifier: "Asia/Tokyo", quotaUpdatedAt: date,
            usageUpdatedAt: date.addingTimeInterval(-3600), rings: [], overallAlertLevel: .none,
            groups: [], usage: [report(.today, 31), report(.sevenDays, 42, [point("2026-12-22", 11)])]
        )
        #expect(source.isGlanceUsageStale(at: date))
        #expect(!source.isQuotaStale(now: date))
        #expect(source.currentDay(at: date)?.totalTokens == 31)
        #expect(source.glanceDays(at: date).suffix(2).map(\.total) == [11, 31])
    }

    @Test("Invalid dates and missing points cannot turn into readings, duplicate totals saturate")
    func partialWeek() throws {
        let date = try Date("2026-12-23T00:01:00Z", strategy: .iso8601)
        let source = snapshot(date, [
            report(.sevenDays, .max, [
                point("bad", 10), point("2026-12-22", .max), point("2026-12-22", 2),
                point("2026-12-23", 0)
            ])
        ], zone: "Unknown")
        let days = source.glanceDays(at: date)
        #expect(days.map(\.total) == [nil, nil, nil, nil, nil, .max, 0])
        #expect(days[5].families[.claude] == .max)
        #expect(days[6].date == CompanionActivity.calendar.startOfDay(for: date))
        #expect(source.glanceDayEnd == days[6].date.addingTimeInterval(86400))
    }
}
