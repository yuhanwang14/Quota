import Foundation
import Testing
@testable import Quota
@testable import QuotaCore

@Suite("Local client observation")
@MainActor
struct ClientHistoryControllerTests {
    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }

    @Test func moreActiveDaysKeepTheSameSingleDayChartAndCostAverage() throws {
        let locale = Locale(identifier: "en")
        let now = Date(timeIntervalSince1970: 1_704_240_000)
        let record = ClientUsageKey(date: "2024-01-01", model: "claude-sonnet-4-5", origin: nil)
        var history = ClientUsageHistory(timeZone: .gmt)
        history.ledgers[.claude] = ClientLedger(records: [record: ClientCounts(input: 10, requests: 1, cost: 12)])
        func report(_ h: ClientUsageHistory) -> OverviewReport {
            OverviewReport.build(
                ocx: nil, agy: nil, range: .all, sourceFilter: .claude,
                now: now, timeZone: .gmt, clientHistory: h
            )
        }
        let baseline = report(history)
        #expect(UsageRequestPresentation(report: baseline, locale: locale).activeDaysLabel == "2024-01-01")
        history.claudeActivityDates = ["2024-01-01", "2024-01-02", "2024-01-03"]
        let combined = report(history)
        #expect(combined.singleHistoryDay == baseline.singleHistoryDay)
        #expect(UsageRequestPresentation(report: combined, locale: locale).activeDaysLabel == "3 active days")
        let average = try #require(CostDisplayHelper.dailyAverageCostText(baseline.summary))
        #expect(CostDisplayHelper.dailyAverageCostText(combined.summary) == average)
        history.ledgers = [:]
        #expect(CostDisplayHelper.dailyAverageCostText(report(history).summary) == nil)
    }

    @Test func respectsDisabledSourcesWhileAsleepAndResetsOnZoneChange() async throws {
        let controller = ClientHistoryController { zone, _ in
            var data = ClientUsageHistory(timeZone: zone)
            let key = ClientUsageKey(date: "2026-05-28", model: "gpt-5", origin: nil)
            for source in [DataSourceKind.vscode, .openCode] {
                data.ledgers[source] = ClientLedger(records: [key: ClientCounts(input: 4)])
            }
            return data
        }
        controller.start(timeZone: .gmt, disabled: [.vscode])
        defer { controller.stop() }
        try await waitFor { controller.history?.hasUsage(.openCode) == true }
        #expect(controller.history?.hasUsage(.vscode) == false)
        let retrieved = try #require(controller.updatedAt)
        controller.refresh(ifOlderThan: 60)
        controller.setAsleep(true)
        controller.refresh(disabled: [.openCode])
        #expect(controller.history?.hasUsage == false)
        #expect(controller.updatedAt == retrieved)
        let nextZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        controller.refresh(timeZone: nextZone)
        #expect(controller.history == nil)
        #expect(controller.updatedAt == nil)
        controller.setAsleep(false)
        try await waitFor { controller.history?.hasUsage(.vscode) == true }
        #expect(controller.history?.timeZone == nextZone)
        #expect(controller.history?.hasUsage(.openCode) == false)
        controller.stop()
        controller.refresh()
        #expect(controller.history == nil)
        #expect(controller.updatedAt == nil)
    }
}
