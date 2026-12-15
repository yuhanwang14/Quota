import Foundation
import Testing
@testable import QuotaShared

@Suite("Companion usage midnight handling")
struct MidnightUsageTests {
    @Test("usage(for:at:) clears today after Mac midnight while preserving longer ranges")
    func usageAtDateAcrossMidnight() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo

        let beforeMidnight = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 8, day: 10, hour: 23, minute: 50))
        )
        let afterMidnight = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 8, day: 11, hour: 0, minute: 2))
        )

        let todaySummary = CompanionUsageSummary(
            range: .today,
            requests: 12,
            totalTokens: 120_000,
            inputTokens: 100_000,
            outputTokens: 20_000,
            cacheReadTokens: 0,
            cacheHitRate: nil,
            estimatedCostUsd: 1.5,
            unpricedTokens: 0,
            daily: [],
            models: []
        )
        let sevenDaySummary = CompanionUsageSummary(
            range: .sevenDays,
            requests: 80,
            totalTokens: 800_000,
            inputTokens: 650_000,
            outputTokens: 150_000,
            cacheReadTokens: 0,
            cacheHitRate: nil,
            estimatedCostUsd: 8.5,
            unpricedTokens: 0,
            daily: [],
            models: []
        )
        let thirtyDaySummary = CompanionUsageSummary(
            range: .thirtyDays,
            requests: 200,
            totalTokens: 2_000_000,
            inputTokens: 1_600_000,
            outputTokens: 400_000,
            cacheReadTokens: 0,
            cacheHitRate: nil,
            estimatedCostUsd: 21.0,
            unpricedTokens: 0,
            daily: [],
            models: []
        )
        let allSummary = CompanionUsageSummary(
            range: .all,
            requests: 400,
            totalTokens: 4_000_000,
            inputTokens: 3_200_000,
            outputTokens: 800_000,
            cacheReadTokens: 0,
            cacheHitRate: nil,
            estimatedCostUsd: 42.0,
            unpricedTokens: 0,
            daily: [],
            models: []
        )

        let snapshot = CompanionSnapshot(
            generatedAt: beforeMidnight,
            timeZoneIdentifier: tokyo.identifier,
            quotaUpdatedAt: beforeMidnight,
            usageUpdatedAt: beforeMidnight,
            rings: [],
            overallAlertLevel: .none,
            groups: [],
            usage: [todaySummary, sevenDaySummary, thirtyDaySummary, allSummary]
        )

        #expect(snapshot.usage(for: .today, at: beforeMidnight) == todaySummary)
        #expect(snapshot.usage(for: .today, at: afterMidnight) == nil)
        #expect(snapshot.usage(for: .sevenDays, at: afterMidnight) == sevenDaySummary)
        #expect(snapshot.usage(for: .thirtyDays, at: afterMidnight) == thirtyDaySummary)
        #expect(snapshot.usage(for: .all, at: afterMidnight) == allSummary)
    }
}
