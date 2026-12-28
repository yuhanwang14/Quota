import Foundation
import Testing
@testable import QuotaCore

@Suite("Historical Codex warnings and day boundaries")
struct CodexOverviewRecoveryTests {
    private func date(_ text: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: text))
    }

    private func report(first: Date, previousRequests: Int = 0) throws -> UsageReport {
        let raw: [String: Any] = [
            "range": "all", "surface": "all", "generatedAt": 1_796_407_200_000,
            "summary": ["totalTokens": 900, "requests": previousRequests + 1],
            "snapshotWindowStart": Int64(first.timeIntervalSince1970 * 1_000),
            "days": [
                ["date": "2026-07-26", "requests": previousRequests, "totalTokens": 0],
                ["date": "2026-07-27", "requests": 1, "totalTokens": 900]
            ]
        ]
        return try OcxUsageMapper.map(
            jsonData: JSONSerialization.data(withJSONObject: raw), expectedRange: .all,
            timeZone: try #require(TimeZone(identifier: "Asia/Shanghai"))
        )
    }

    @Test("A padding day may be skipped only when the history boundary confirms it is empty")
    func cutoffUsesActualCoverage() throws {
        let first = try date("2026-07-26T16:13:36Z")
        let start = try date("2026-07-26T16:00:00Z")
        let previous = try date("2026-07-25T16:00:00Z")
        let padded = try report(first: first)
        let active = try report(first: first, previousRequests: 1)
        #expect(CodexHistoryReader.resolveCutoffDate(ocxAll: padded, fallbackWindowStart: nil, fallbackTimeZone: .gmt) == start)
        #expect(CodexHistoryReader.resolveCutoffDate(ocxAll: active, fallbackWindowStart: nil, fallbackTimeZone: .gmt) == previous)
    }

    @Test("Only sessions spanning the split get the higher default decompression limit")
    func largeSessionLimits() throws {
        let split = try date("2026-07-26T16:00:00Z")
        let before = split.addingTimeInterval(-10)
        let after = split.addingTimeInterval(10)
        let regular = CodexRolloutReader.defaultMaxDecompressedBytesPerFile
        #expect(CodexRolloutReader.defaultByteLimit(createdAt: before, updatedAt: split, upperBound: split) == regular * 2)
        #expect(CodexRolloutReader.defaultByteLimit(createdAt: split, updatedAt: after, upperBound: split) == regular)
        #expect(CodexRolloutReader.defaultByteLimit(createdAt: before, updatedAt: before, upperBound: split) == regular)
        #expect(CodexRolloutReader.defaultByteLimit(createdAt: before, updatedAt: after, upperBound: nil) == regular)
    }

    @Test("Historical errors stay visible for affected periods and do not replace an unrelated current report")
    func scopedWarning() throws {
        let cutoff = try date("2026-07-26T16:00:00Z")
        let now = try date("2026-12-18T10:00:00Z")
        var state = CoordinatorSnapshot()
        state.ocxUsageAll.value = try report(first: cutoff)
        state.codexTokenHistory.value = CodexRolloutHistorySummary(
            cutoffDate: cutoff, scanUpperBound: cutoff, totals: CodexRolloutTotals(), span: nil,
            threadCount: 1, mainThreadCount: 1, subagentThreadCount: 0, straddlingThreadCount: 1,
            resolvedFileCount: 1, overLimitFileCount: 1, models: [], dailyByDate: []
        )
        state.codexTokenHistory.lastError = .partialRead(
            failedDatabases: 1, failedDirectories: 0, summary: SourceError.codexFileFailurePrefix + "over limit 1)"
        )
        #expect(!state.codexErrorAffects(.today, filter: .all, now: now, timeZone: .gmt))
        #expect(!state.codexErrorAffects(.thirtyDays, filter: .all, now: now, timeZone: .gmt))
        #expect(state.codexErrorAffects(.today, filter: .all, now: cutoff, timeZone: .gmt))
        #expect(state.codexErrorAffects(.today, filter: .codex, now: now, timeZone: .gmt))
        #expect(state.codexErrorAffects(.all, filter: .all, now: now, timeZone: .gmt))
        #expect(state.emptyUsageState(for: .all, filter: .all) == .reportedFailure)
        state.ocxUsageAll.value = nil
        #expect(state.codexErrorAffects(.today, filter: .all, now: now, timeZone: .gmt))
        state.codexTokenHistory.lastError = nil
        state.ocxUsageToday.isRefreshing = true
        #expect(state.emptyUsageState(for: .today, filter: .all) == .loading)
        state.ocxUsageToday.isRefreshing = false
        #expect(state.emptyUsageState(for: .today, filter: .all) == .noActivity)
    }

    @Test("A warm restart rejects day summaries from the old zone even for unchanged local databases")
    func startupInvalidatesOldCalendar() throws {
        let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let cutoff = try date("2026-07-26T16:00:00Z")
        let all = try report(first: cutoff)
        let codex = CodexLegacySummary(
            cutoffDate: cutoff, span: nil, threadCount: 1, mainThreadCount: 1, subagentThreadCount: 0,
            straddlingThreadCount: 0, cumulativeTokensUsed: 234, modelBreakdown: [],
            dailyByCreatedDate: [], timeZoneIdentifier: zone.identifier
        )
        let cursor = CursorLocalSummary(
            composerRecordCount: 1, trackingRowCount: 1, hasLocalDatabase: true,
            composerCreations: ["2026-07-27": 1], timeZoneIdentifier: zone.identifier
        )
        let cache = AppSnapshotCache(
            savedAt: cutoff, ocxAccounts: SourceFetchState(), agyAccounts: SourceFetchState(), ocxUsageToday: SourceFetchState(),
            ocxUsageAll: SourceFetchState(value: all, fetchedAt: cutoff),
            codexHistory: SourceFetchState(value: codex, fetchedAt: cutoff),
            cursorHistory: SourceFetchState(value: cursor, fetchedAt: cutoff)
        )
        let home = CoordinatorSnapshot.makeSnapshot(from: cache, preferences: UserPreferences(), currentTimeZone: zone)
        let away = CoordinatorSnapshot.makeSnapshot(from: cache, preferences: UserPreferences(), currentTimeZone: .gmt)
        #expect(home.codexHistory.value == codex)
        #expect(home.cursorHistory.value == cursor)
        #expect(home.ocxUsageAll.value == all)
        #expect(away.codexHistory.value == nil)
        #expect(away.cursorHistory.value == nil)
        #expect(away.ocxUsageAll.value == nil)
        #expect(away.calendarTimeZoneIdentifier == TimeZone.gmt.identifier)
    }
}
