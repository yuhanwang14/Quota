import Foundation
import Testing
@testable import QuotaCore

@Suite("Charts across midnight daylight saving transitions")
struct MidnightDSTChartTests {
    private func report(_ range: UsageRange, days: [String], now: Date, zone: TimeZone) -> OverviewReport {
        let metrics = LocalModelMetrics(requests: 1, inputTokens: 90, outputTokens: 10)
        let history = LocalModelHistory(days: Dictionary(uniqueKeysWithValues: days.map { ($0, metrics) }), timeZone: zone)
        return OverviewReport.build(ocx: nil, agy: nil, range: range, now: now, timeZone: zone, localHistory: history)
    }

    @Test(arguments: [UsageRange.sevenDays, .thirtyDays])
    func skippedMidnightDoesNotDropTheLastDay(_ range: UsageRange) throws {
        let zone = try #require(TimeZone(identifier: "America/Santiago"))
        let now = try #require(TimestampNormalizer.date(fromISO8601: "2024-09-09T12:00:00Z"))
        let days = (3...9).map { "2024-09-0\($0)" }
        let usage = report(range, days: days, now: now, zone: zone)
        let charts = OverviewChartData.build(from: usage, now: now, timeZone: zone)
        let trend = charts.trendData
        let count = range == .sevenDays ? 7 : 30
        #expect(trend.dailyBuckets.count == count)
        #expect(trend.dailyBuckets.suffix(7).map(\.id) == days)
        #expect(trend.dailyBuckets.last?.date == trend.dailyDomainEnd)
        #expect(charts.tokenSparkline.map(\.id) == trend.dailyBuckets.map(\.id))
        #expect(charts.tokenSparkline.map(\.value).reduce(0, +) == 700)
        #expect(charts.heatmap.visibleTotalTokens == 700)
        if range == .thirtyDays {
            #expect(trend.sevenDayAveragePoints.last?.averageTokens == 100)
        }
    }

    @Test func sundayWithNoMidnightBelongsToTheSameMonday() throws {
        let zone = try #require(TimeZone(identifier: "America/Santiago"))
        let now = try #require(TimestampNormalizer.date(fromISO8601: "2024-09-09T12:00:00Z"))
        let days = ["2024-09-02", "2024-09-08", "2024-09-09"]
        let usage = report(.all, days: days, now: now, zone: zone)
        let panel = PanelUsageVisualData.build(from: usage, now: now, timeZone: zone)
        #expect(panel.weeklyBuckets.map(\.id) == ["2024-09-02", "2024-09-09"])
        #expect(panel.weeklyBuckets.map(\.totalTokens) == [200, 100])
        #expect(panel.heatmap.visibleTotalTokens == 300)
        let first = try #require(panel.weeklyBuckets.first)
        let last = try #require(panel.weeklyBuckets.last)
        #expect(last.weekStart.timeIntervalSince(first.weekStart) == 167 * 3600)
        #expect(first.weekCenter.timeIntervalSince(first.weekStart) == last.weekStart.timeIntervalSince(first.weekCenter))
    }

    @Test func repeatedMidnightUsesTheFirstInstantOfEachLocalDay() throws {
        let zone = try #require(TimeZone(identifier: "America/Havana"))
        let now = try #require(TimestampNormalizer.date(fromISO8601: "2024-11-04T12:00:00Z"))
        let days = ["2024-11-03", "2024-11-04"]
        let usage = report(.sevenDays, days: days, now: now, zone: zone)
        let panel = PanelUsageVisualData.build(from: usage, now: now, timeZone: zone)
        let active = panel.dailyBuckets.filter { $0.totalTokens > 0 }
        #expect(active.map(\.id) == days)
        let first = try #require(active.first)
        let last = try #require(active.last)
        #expect(last.date.timeIntervalSince(first.date) == 25 * 3600)
    }
}
