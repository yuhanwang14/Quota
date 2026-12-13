import Foundation
import Testing
@testable import QuotaShared

@Suite("Widget surfaces")
struct GlanceTests {
    @Test("Desktop storage omits accounts, model rows, cost and long history")
    func desktop() throws {
        let initial = CompanionSnapshot.demo(now: Date(timeIntervalSince1970: 1_768_000_000))
        let snapshot = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(initial.desktopProjection()))
        #expect(snapshot.groups.isEmpty)
        #expect(snapshot.rings == initial.rings)
        #expect(snapshot.usage.map(\.range) == [.today, .sevenDays])
        for report in snapshot.usage {
            #expect(report.totalTokens == initial.usage(for: report.range)?.totalTokens)
            #expect(report.inputTokens == initial.usage(for: report.range)?.inputTokens)
            #expect(report.outputTokens == initial.usage(for: report.range)?.outputTokens)
            #expect(report.cacheHitRate == initial.usage(for: report.range)?.cacheHitRate)
            #expect(report.daily.count <= 7)
            #expect(report.models.isEmpty)
            #expect(report.estimatedCostUsd == nil)
            #expect(report.daily.allSatisfy { $0.estimatedCostUsd == nil })
        }
    }

    @Test("Today expires at midnight in the Mac time zone even if the phone is abroad")
    func rollover() {
        let before = Date(timeIntervalSince1970: 57_590)
        let after = before.addingTimeInterval(20)
        let initial = CompanionSnapshot.demo(now: before)
        func snapshot(_ generated: Date) -> CompanionSnapshot {
            CompanionSnapshot(
                generatedAt: generated, timeZoneIdentifier: "Asia/Taipei", quotaUpdatedAt: nil,
                usageUpdatedAt: before, rings: [], overallAlertLevel: .none, groups: [], usage: initial.usage
            )
        }
        #expect(snapshot(before).currentDay(at: before) != nil)
        #expect(snapshot(before).currentDay(at: after) == nil)
        #expect(snapshot(after).currentDay(at: after) == nil)
    }

    @Test("Widget links can only navigate to the three configured destinations")
    func navigation() throws {
        for destination in [GlanceDestination.quota, .usage, .week] {
            #expect(GlanceDestination(url: destination.url) == destination)
        }
        for path in ["https://usage", "yuhan-quota://settings", "yuhan-quota://week?x=1", "yuhan-quota://quota/delete"] {
            let url = try #require(URL(string: path))
            #expect(GlanceDestination(url: url) == nil)
        }
    }
}
