import Foundation
import SQLite3
import Testing
@testable import QuotaCore

@Suite("Claude Code activity dates without metering")
struct ClaudeActivityTests {
    private let epoch: Int64 = 1_704_067_200_000
    private let day: Int64 = 86_400_000
    private let history = ".claude/history.jsonl"
    private let memory = ".claude-mem/claude-mem.db"

    private func home() throws -> URL {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        for path in [".claude/projects/demo", ".claude-mem"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        return root
    }

    private func write(_ text: String, to root: URL, file: String? = nil) throws {
        try Data(text.utf8).write(to: root.appendingPathComponent(file ?? history))
    }

    private func database(_ root: URL) throws -> OpaquePointer {
        var db: OpaquePointer?
        let status = sqlite3_open(root.appendingPathComponent(memory).path, &db)
        try #require(status == SQLITE_OK)
        let handle = try #require(db)
        try sql(handle, "CREATE TABLE user_prompts(created_at_epoch, prompt_text TEXT DEFAULT 'ignored')")
        return handle
    }

    private func sql(_ db: OpaquePointer, _ query: String) throws {
        let status = sqlite3_exec(db, query, nil, nil, nil)
        try #require(status == SQLITE_OK)
    }

    private func bundle(
        _ history: ClientUsageHistory, range: UsageRange = .all, filter: OverviewSourceFilter = .claude,
        nowDay: Int64 = 9, archive: ClaudeArchiveSummary? = nil
    ) -> OverviewCachedBundle {
        let now = Date(timeIntervalSince1970: Double(epoch + nowDay * day) / 1000)
        let key = OverviewCacheKey(
            ocxDataVersion: 0, clientHistory: history.filtered(to: filter), agyDataVersion: 0,
            range: range, sourceFilter: filter, localDay: TimestampNormalizer.dayString(from: now, timeZone: history.timeZone),
            timeZoneIdentifier: history.timeZone.identifier
        )
        return OverviewCachedBundle.build(
            key: key, ocx: nil, claude: archive, agy: nil, now: now, timeZone: history.timeZone
        )
    }

    @Test func activityIncreasesOnlyTheClaudeDayCountWithoutChangingCalendarOrUsage() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("""
        {"timestamp":\(epoch),"display":"ignored","project":"ignored"}
        {"timestamp":\(epoch + 4),"requestId":"not-a-request"}
        {"timestamp":\(epoch + day)}
        """, to: root)
        let db = try database(root)
        defer { sqlite3_close(db) }
        try sql(db, "INSERT INTO user_prompts(created_at_epoch) VALUES (\(epoch)),(\(epoch + day)),(\(epoch + day * 4))")
        try write("""
        {"type":"assistant","entrypoint":"sdk-cli","timestamp":"2024-01-02T06:00:00Z","requestId":"fake","message":{"id":"alpha","role":"assistant","model":"claude-sonnet-4-5","usage":{"input_tokens":8,"output_tokens":15}}}
        """, to: root, file: ".claude/projects/demo/main.jsonl")
        let raw = await ClientUsageReader(homeDirectory: root.path).read(timeZone: .gmt)
        let combined = bundle(raw)
        let baseline = bundle(raw.meteringOnly)
        #expect(combined.report.days == baseline.report.days)
        #expect(combined.report.models == baseline.report.models)
        #expect(combined.report.sourceTotals == baseline.report.sourceTotals)
        #expect(combined.familyUsage == baseline.familyUsage)
        #expect(combined.chartData == baseline.chartData)
        #expect(combined.report.summary.activeDays == 3)
        #expect(combined.report.summary.meteredDays == 1)
        #expect(combined.report.summary.estimatedCostUsd == baseline.report.summary.estimatedCostUsd)
        #expect(combined.report.summary.requests == 1)
        #expect(combined.report.summary.totalTokens == 23)
        #expect(combined.report.summary.meteredDays == baseline.report.summary.activeDays)
        #expect(combined.chartData.heatmap.visibleTotalTokens == 23)
        #expect(raw.claudeActivityDates == ["2024-01-01", "2024-01-02", "2024-01-05"])
        #expect(bundle(raw, filter: .all) == bundle(raw.meteringOnly, filter: .all))
        #expect(bundle(raw, filter: .claudeDesktop) == bundle(raw.meteringOnly, filter: .claudeDesktop))
        let payload = try JSONEncoder().encode(combined.report.summary)
        let restored = try JSONDecoder().decode(OverviewSummary.self, from: payload)
        #expect(restored == combined.report.summary)
        let original = try JSONEncoder().encode(baseline.report.summary)
        #expect(!String(decoding: original, as: UTF8.self).contains("activityOnlyDays"))
        let legacy = try JSONDecoder().decode(OverviewSummary.self, from: original)
        #expect(legacy.meteredDays == 1)
    }

    @Test func datesFollowTheReportingTimeZoneAcrossCacheHitsAndDaylightSaving() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("""
        {"timestamp":\(epoch)}
        {"timestamp":1710061200000}
        {"timestamp":1710068400000}
        """, to: root)
        let db = try database(root)
        defer { sqlite3_close(db) }
        try sql(db, "INSERT INTO user_prompts(created_at_epoch) VALUES (\(epoch))")
        let reader = ClientUsageReader(homeDirectory: root.path)
        let east = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let west = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let tokyo = await reader.read(timeZone: east)
        #expect(tokyo.claudeActivityDates == ["2024-01-01", "2024-03-10"])
        let pacific = await reader.read(timeZone: west)
        #expect(pacific.claudeActivityDates == ["2023-12-31", "2024-03-10"])
        let mismatched = OverviewReport.build(
            ocx: nil, agy: nil, range: .all, sourceFilter: .claude, timeZone: east, clientHistory: pacific
        )
        #expect(mismatched.summary.activeDays == 0)
        #expect(await reader.read(timeZone: east) == tokyo)
    }

    @Test func evidenceAloneIsVisibleLocallyAndDisabledWithClaudeCode() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("{\"timestamp\":\(epoch)}", to: root)
        let reader = ClientUsageReader(homeDirectory: root.path)
        let h = await reader.read(timeZone: .gmt)
        #expect(!h.hasUsage)
        #expect(h.hasClaudeHistory)
        #expect(!bundle(h).report.hasUsage)
        #expect(bundle(h).report.summary.activeDays == 1)
        var snap = CoordinatorSnapshot()
        snap.sourceAvailability.availability[.claude] = .notInstalled
        snap.claudeHistory.lastError = .fileMissing
        snap.attachLocalUsage(model: nil, history: h, updatedAt: Date(), disabled: [])
        #expect(snap.sourceAvailability.isActive(.claude))
        #expect(snap.claudeHistory.lastError == nil)
        #expect(snap.clientsUpdatedAt == nil)
        #expect(snap.clientUsageSpan(for: .claude) == nil)
        #expect(snap.companionClients(disabled: [])?.claudeActivityDates.isEmpty == true)
        snap.resetSourceState(for: .claudeDesktop)
        #expect(snap.clientHistory?.hasClaudeHistory == true)
        snap.applyingDisabledSources([.claude])
        #expect(snap.clientHistory?.hasClaudeHistory == false)
        #expect(!h.excluding([.claude]).hasClaudeHistory)
        #expect(await reader.read(timeZone: .gmt, disabled: [.claude]).claudeActivityDates.isEmpty)
        #expect(await reader.read(timeZone: .gmt, disabled: [.claudeDesktop]).hasClaudeHistory)
        snap.attachLocalUsage(model: nil, history: h, updatedAt: Date(), disabled: [.claude])
        #expect(snap.clientHistory?.hasClaudeHistory == false)
    }

    @Test func rangesExcludeFutureDatesAndRespectRollingBoundaries() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        try write([0, 1, 23, 24, 30, 31].map { "{\"timestamp\":\(epoch + day * Int64($0))}" }.joined(separator: "\n"), to: root)
        let h = await ClientUsageReader(homeDirectory: root.path).read(timeZone: .gmt)
        for (range, count) in [(UsageRange.today, 1), (.sevenDays, 2), (.thirtyDays, 4), (.all, 5)] {
            let output = bundle(h, range: range, nowDay: 30)
            let model = output.chartData.heatmap
            #expect(model.visibleTotalTokens == 0)
            #expect(output.report.summary.activeDays == count)
            #expect(output.report.summary.meteredDays == 0)
            #expect(output.report.summary.requests == 0)
            #expect(output.report.models.isEmpty)
            let cancellable = OverviewCachedBundle.buildIfNotCancelled(
                key: output.key, ocx: nil, agy: nil, now: Date(timeIntervalSince1970: Double(epoch + day * 30) / 1000),
                timeZone: .gmt
            )
            #expect(cancellable == output)
        }
    }

    @Test func onlyValidPositiveArchiveDaysJoinTheSameLocalDaySet() throws {
        let archive = ClaudeArchiveSummary(
            version: 1, lastComputedDate: nil, activitySpan: nil, tokenSpan: nil,
            totalSessions: 1, totalMessages: 2, totalTokensIncludingCache: 0, nonCachedTokens: 0,
            cacheReadTokens: 0, cacheCreationTokens: 0, models: [], dailyNonCachedTokens: [],
            dailyActivity: [
                .init(date: "2024-01-01", messageCount: 1, sessionCount: 0, toolCallCount: 0),
                .init(date: "2024-01-02", messageCount: 0, sessionCount: 1, toolCallCount: 0),
                .init(date: "2024-01-04", messageCount: 0, sessionCount: 0, toolCallCount: 1),
                .init(date: "2024-01-05", messageCount: 0, sessionCount: 0, toolCallCount: 0),
                .init(date: "2023-02-29", messageCount: 1, sessionCount: 0, toolCallCount: 0),
                .init(date: "2024-01-11", messageCount: 1, sessionCount: 0, toolCallCount: 0)
            ], hourCounts: [:]
        )
        var history = ClientUsageHistory(timeZone: .gmt)
        history.claudeActivityDates = ["2024-01-02", "2024-01-07"]
        let all = bundle(history, archive: archive)
        #expect(all.report.summary.activeDays == 4)
        #expect(all.report.summary.meteredDays == 0)
        #expect(!all.report.hasUsage)
        #expect(bundle(history, range: .sevenDays, archive: archive).report.summary.activeDays == 2)
        #expect(bundle(history, filter: .all, archive: archive).report.summary.activeDays == 0)
        let otherZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let report = OverviewReport.build(
            ocx: nil, claude: archive, agy: nil, range: .all, sourceFilter: .claude,
            now: Date(timeIntervalSince1970: Double(epoch + day * 9) / 1000), timeZone: otherZone,
            clientHistory: history
        )
        #expect(report.summary.activeDays == 3)
    }

    @Test func independentCachesRefreshWhenHistoryOrWalChangesOrDisappears() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        let reader = ClientUsageReader(homeDirectory: root.path)
        #expect(await reader.read(timeZone: .gmt).claudeActivityDates.isEmpty)
        try write("{\"timestamp\":\(epoch)}", to: root)
        let db = try database(root)
        defer { sqlite3_close(db) }
        try sql(db, "PRAGMA journal_mode=WAL")
        try sql(db, "INSERT INTO user_prompts(created_at_epoch) VALUES (\(epoch))")
        let first = await reader.read(timeZone: .gmt)
        #expect(first.claudeActivityDates == ["2024-01-01"])
        try sql(db, "INSERT INTO user_prompts(created_at_epoch) VALUES (\(epoch + day))")
        let second = await reader.read(timeZone: .gmt)
        #expect(second.claudeActivityDates == ["2024-01-01", "2024-01-02"])
        try write("{\"timestamp\":\(epoch + day * 2)}", to: root)
        let third = await reader.read(timeZone: .gmt)
        #expect(third.claudeActivityDates == ["2024-01-01", "2024-01-02", "2024-01-03"])
        try FileManager.default.removeItem(at: root.appendingPathComponent(history))
        let last = await reader.read(timeZone: .gmt)
        #expect(last.claudeActivityDates == ["2024-01-01", "2024-01-02"])
    }

    @Test func ignoresInvalidDatesUnrelatedFieldsAndUnreadableInputs() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("""
        malformed
        {"timestamp":0}
        {"timestamp":\(epoch / 1000)}
        {"timestamp":"\(epoch)"}
        {"timestamp":9223372036854775807}
        {"display":{"timestamp":\(epoch)}}
        {"timestamp":\(epoch),"unrelated":{"timestamp":\(epoch + day)}}
        {"timestamp":
        """, to: root)
        let db = try database(root)
        defer { sqlite3_close(db) }
        try sql(db, "INSERT INTO user_prompts(created_at_epoch) VALUES (NULL),(-1),('bad'),('\(epoch)'),(\(epoch + day))")
        let reader = ClientUsageReader(homeDirectory: root.path)
        let h = await reader.read(timeZone: .gmt)
        #expect(h.claudeActivityDates == ["2024-01-01", "2024-01-02"])
        try sql(db, "DROP TABLE user_prompts")
        try sql(db, "CREATE VIEW user_prompts AS SELECT \(epoch) AS created_at_epoch")
        let invalid = await reader.read(timeZone: .gmt)
        #expect(invalid.claudeActivityDates == ["2024-01-01"])
    }

    @Test func linksAreRejectedAndCannotReuseCachedResults() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = FileManager.default
        try write("{\"timestamp\":\(epoch)}", to: root)
        let db = try database(root)
        try sql(db, "INSERT INTO user_prompts(created_at_epoch) VALUES (\(epoch))")
        sqlite3_close(db)
        let reader = ClientUsageReader(homeDirectory: root.path)
        #expect(await reader.read(timeZone: .gmt).hasClaudeHistory)
        for name in [history, memory] {
            let path = root.appendingPathComponent(name)
            let other = path.appendingPathExtension("real")
            try manager.moveItem(at: path, to: other)
            try manager.createSymbolicLink(at: path, withDestinationURL: other)
        }
        #expect(await reader.read(timeZone: .gmt).claudeActivityDates.isEmpty)
        for name in [history, memory] {
            let path = root.appendingPathComponent(name)
            try manager.removeItem(at: path)
            try manager.linkItem(at: path.appendingPathExtension("real"), to: path)
        }
        #expect(await reader.read(timeZone: .gmt).claudeActivityDates.isEmpty)
    }
}
