import Foundation
import SQLite3
import Testing
@testable import QuotaCore

@Suite("Claude archive boundaries during travel")
struct ClaudeArchiveTimeZoneTests {
    private let model = "claude-opus-4-7"
    private let before = "2026-12-01T23:59:59Z"
    private let after = "2026-12-02T00:00:00Z"

    @Test func keysWithoutArchiveDayUseTheirRecordedDate() {
        let key = ClientUsageKey(date: "2026-12-01", model: model, origin: nil)
        #expect(key == ClientUsageKey(date: "2026-12-01", model: model, origin: nil, archiveDay: nil))
        #expect(key.coveredByArchive(through: "2026-12-01"))
        #expect(!key.coveredByArchive(through: "2026-11-30"))
    }

    private var archive: ClaudeArchiveSummary {
        ClaudeArchiveSummary(
            version: 1, lastComputedDate: "2026-12-01", activitySpan: nil, tokenSpan: nil,
            totalSessions: 0, totalMessages: 0, totalTokensIncludingCache: 11, nonCachedTokens: 11,
            cacheReadTokens: 0, cacheCreationTokens: 0,
            models: [ClaudeModelRow(
                model: model, inputTokens: 9, outputTokens: 2, cacheReadInputTokens: 0, cacheCreationInputTokens: 0
            )], dailyNonCachedTokens: [], dailyActivity: [], hourCounts: [:]
        )
    }

    private func assistant(_ id: String, _ timestamp: String, output: Int, desktop: Bool = false) -> String {
        let entry = desktop ? "claude-desktop" : "sdk-cli"
        return """
        {"type":"assistant","entrypoint":"\(entry)","timestamp":"\(timestamp)","requestId":"\(id)","message":{"model":"\(model)","usage":{"input_tokens":7,"output_tokens":\(output)}}}
        """
    }

    @Test func cutoffSurvivesRebucketingBothEntryPointsAndProjection() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appendingPathComponent(".claude/projects/example")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let lines = [
            assistant("old", before, output: 3),
            assistant("new", after, output: 2),
            assistant("desktop-old", before, output: 5, desktop: true),
            assistant("desktop-new", "2026-12-02T09:00:00+09:00", output: 4, desktop: true)
        ]
        try Data(lines.joined(separator: "\n").utf8).write(to: project.appendingPathComponent("session.jsonl"))
        let reader = ClientUsageReader(homeDirectory: root.path)
        let now = try #require(TimestampNormalizer.date(fromISO8601: after))
        for (identifier, localDay) in [
            ("GMT", "2026-12-02"), ("America/Los_Angeles", "2026-12-01"), ("Asia/Tokyo", "2026-12-02")
        ] {
            let zone = try #require(TimeZone(identifier: identifier))
            let history = await reader.read(timeZone: zone)
            let combined = OverviewReport.build(
                ocx: nil, claude: archive, agy: nil, range: .all, now: now, timeZone: zone, clientHistory: history
            )
            #expect(combined.summary.totalTokens == 31)
            #expect(combined.summary.requests == 2)
            let desktop = OverviewReport.build(
                ocx: nil, claude: archive, agy: nil, range: .today, sourceFilter: .claudeDesktop,
                now: now, timeZone: zone, clientHistory: history
            )
            #expect(desktop.summary.totalTokens == 11)
            #expect(desktop.days.map(\.date) == [localDay])

            var snapshot = CoordinatorSnapshot()
            snapshot.claudeHistory = .init(value: archive, fetchedAt: now)
            snapshot.attachLocalUsage(model: nil, history: history, updatedAt: now, disabled: [])
            #expect(snapshot.clientUsageSpan(for: .claudeDesktop) == DateSpan(start: localDay, end: localDay))
            let projected = CompanionSnapshotProjector.overviewReports(
                for: snapshot, preferences: UserPreferences(), now: now, timeZone: zone, ranges: [.all]
            )
            #expect(projected[.all]?.summary.totalTokens == 31)
            if identifier != "GMT" {
                let unfiltered = ClientContribution(
                    history: history, timeZone: zone, filter: .claude, range: .all, allowedDates: [],
                    archive: nil, ocx: nil, codexDays: [], agyDays: []
                )
                #expect(unfiltered.days.count == 1)
                #expect(unfiltered.days.first?.models.count == 1)
                #expect(unfiltered.days.first?.totalTokens == 19)
            }
        }
    }

    @Test func proxyUsesTheSameCutoffOnlyForCombinedUsage() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent(".cc-switch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try writeProxyHistory(folder.appendingPathComponent("cc-switch.db"))
        let reader = ClientUsageReader(homeDirectory: root.path)
        for identifier in ["America/Los_Angeles", "Asia/Tokyo"] {
            let zone = try #require(TimeZone(identifier: identifier))
            let history = await reader.read(timeZone: zone)
            func total(_ filter: OverviewSourceFilter) -> Int64 {
                OverviewReport.build(
                    ocx: nil, claude: archive, agy: nil, range: .all, sourceFilter: filter,
                    timeZone: zone, clientHistory: history
                ).summary.totalTokens
            }
            #expect(total(.all) == 20)
            #expect(total(.ccSwitch) == 21)
        }
    }

    private func writeProxyHistory(_ file: URL) throws {
        var connection: OpaquePointer?
        let status = sqlite3_open(file.path, &connection)
        defer { sqlite3_close(connection) }
        try #require(status == SQLITE_OK)
        let sql = """
        CREATE TABLE proxy_request_logs (
            created_at INTEGER, model TEXT, input_tokens INTEGER, output_tokens INTEGER, cache_read_tokens INTEGER,
            cache_creation_tokens INTEGER, app_type TEXT, status_code INTEGER, data_source TEXT
        );
        INSERT INTO proxy_request_logs VALUES (unixepoch('\(before)'),'\(model)',10,2,0,0,'claude',200,'proxy');
        INSERT INTO proxy_request_logs VALUES (unixepoch('\(after)') * 1000,'\(model)',7,2,0,0,'claude',200,'proxy');
        """
        let result = sqlite3_exec(connection, sql, nil, nil, nil)
        try #require(result == SQLITE_OK)
    }
}
