import Foundation
import Testing
@testable import QuotaCore

@Suite("Panel trend date boundaries")
struct PanelTrendRangeTests {
    @Test(arguments: [UsageRange.sevenDays, .thirtyDays])
    func expiredDayStaysOutOfAllCharts(_ range: UsageRange) throws {
        let counts = #""requests":1,"measuredRequests":1,"inputTokens":700,"outputTokens":300,"totalTokens":1000"#
        let row = """
        {"provider":"openai","model":"gpt-6-astra",\(counts)}
        """
        let raw = """
        {"generatedAt":"2026-10-10T12:00:00Z","summary":{\(counts)},"models":[\(row)],
         "days":[{"date":"2026-10-10",\(counts),"models":[\(row)]}]}
        """
        let report = try OcxUsageMapper.map(jsonData: Data(raw.utf8), expectedRange: range, timeZone: .gmt)
        let original = OverviewReport.build(ocx: report, agy: nil, range: range, now: report.generatedAt, timeZone: .gmt)
        let days = range == .sevenDays ? 7 : 30
        let expired = report.generatedAt.addingTimeInterval(Double(days * 86_400))
        let valid = PanelUsageVisualData.build(from: original, now: expired.addingTimeInterval(-86_400), timeZone: .gmt)
        #expect(valid.dailyBarPoints.map(\.tokens) == [1_000])
        let direct = PanelUsageVisualData.build(from: original, now: expired, timeZone: .gmt)
        #expect(direct.dailyBarPoints.isEmpty)
        #expect(direct.dailyBuckets.isEmpty)
        let key = OverviewCacheKey(
            ocxDataVersion: 1, agyDataVersion: 0, range: range, sourceFilter: .all,
            localDay: TimestampNormalizer.dayString(from: expired, timeZone: .gmt),
            timeZoneIdentifier: TimeZone.gmt.identifier
        )
        let panel = try #require(PanelOverviewCachedEntry.buildIfNotCancelled(
            key: key, ocx: report, agy: nil, now: expired, timeZone: .gmt
        ))
        let detail = OverviewChartData.build(from: panel.report, now: expired, timeZone: .gmt)
        #expect(panel.visualData.dailyBarPoints.isEmpty)
        #expect(detail.trendData.dailyBarPoints.isEmpty)
    }
}
