import Foundation
import os
import SQLite3
import Testing
@testable import QuotaCore

@Suite("Usage refresh scheduling")
struct UsageRefreshSchedulingTests {
    @Test("Claude contributes on the first short range", arguments: [UsageRange.today, .sevenDays, .thirtyDays], [false, true])
    func coldClaude(range: UsageRange, manual: Bool) async throws {
        let fixture = try Fixture(enabled: [.claude])
        defer { fixture.cleanUp() }
        try fixture.writeClaudeStats()
        await fixture.load(range, manual: manual)

        let first = await fixture.coordinator.currentSnapshot()
        #expect(fixture.tokens(first, range: range) == 1_000)
        fixture.clock.withLock { $0.addTimeInterval(120) }
        await fixture.load(range, manual: !manual)
        let again = await fixture.coordinator.currentSnapshot()
        #expect(again.claudeHistory.fetchedAt == first.claudeHistory.fetchedAt)
        let queries = await fixture.client.queries
        #expect(queries.isEmpty)
    }

    @Test("Native Codex contributes without ocx or a prior All visit", arguments: [UsageRange.today, .sevenDays, .thirtyDays], [false, true])
    func coldCodex(range: UsageRange, manual: Bool) async throws {
        let fixture = try Fixture(enabled: [.codex])
        defer { fixture.cleanUp() }
        try fixture.writeCodexHistory()
        await fixture.load(range, manual: manual)

        let first = await fixture.coordinator.currentSnapshot()
        #expect(fixture.tokens(first, range: range) == 150)
        #expect(first.codexHistory.value == nil)
        #expect(first.codexTokenHistory.lastError == nil)
        fixture.clock.withLock { $0.addTimeInterval(120) }
        await fixture.load(.sevenDays, manual: !manual)
        let again = await fixture.coordinator.currentSnapshot()
        #expect(again.codexTokenHistory.fetchedAt == first.codexTokenHistory.fetchedAt)
        let queries = await fixture.client.queries
        #expect(queries.isEmpty)
    }

    @Test("Only installed Codex needs a split and only overlapping ranges scan rollouts")
    func codexCutoff() async throws {
        let fixture = try Fixture(enabled: [.ocx, .codex])
        defer { fixture.cleanUp() }
        let coordinator = fixture.coordinator
        await coordinator.onUsageRangeSelected(.today)
        let initialQueries = await fixture.client.queries
        #expect(initialQueries == [UsageQueryKey(range: .today, surface: .all)])

        try fixture.writeCodexHistory(day: "2026-05-23")
        await coordinator.onUsageRangeSelected(.today)
        let today = await coordinator.currentSnapshot()
        #expect(today.lastKnownCodexCutoff == Fixture.midnight)
        #expect(today.codexTokenHistory.fetchedAt == nil)
        #expect(today.codexTokenHistory.lastError == nil)

        await coordinator.onUsageRangeSelected(.sevenDays)
        let week = await coordinator.currentSnapshot()
        #expect(week.codexTokenHistory.value?.scanUpperBound == Fixture.midnight)
        #expect(week.codexTokenHistory.value?.totals.totalTokens == 150)
        let queries = await fixture.client.queries
        #expect(queries.map(\.range) == [.today, .all, .sevenDays])
    }

    @Test("A filtered ocx query skips native history")
    func filteredOcxOnly() async throws {
        let fixture = try Fixture(enabled: [.ocx, .claude, .codex])
        defer { fixture.cleanUp() }
        try fixture.writeClaudeStats()
        try fixture.writeCodexHistory()
        let generation = await fixture.coordinator.openDetailSession()
        await fixture.coordinator.onUsageRangeSelected(.sevenDays, surface: .claude, expectedDetailGeneration: generation)
        let state = await fixture.coordinator.currentSnapshot()
        #expect(state.claudeHistory.value == nil)
        #expect(state.codexTokenHistory.value == nil)
        #expect(state.ocxUsageAll.value == nil)
    }

    @Test("Concurrent short ranges reuse unchanged local history after the throttle expires")
    func concurrentHistoryVerification() async throws {
        let fixture = try Fixture(enabled: [.claude, .codex])
        defer { fixture.cleanUp() }
        try fixture.writeClaudeStats()
        try fixture.writeCodexHistory()
        let coordinator = fixture.coordinator
        await coordinator.onUsageRangeSelected(.today)
        let first = await coordinator.currentSnapshot()
        #expect(fixture.tokens(first, range: .today) == 1_150)
        fixture.clock.withLock { $0.addTimeInterval(301) }
        async let week: Void = coordinator.onUsageRangeSelected(.sevenDays)
        async let month: Void = coordinator.onUsageRangeSelected(.thirtyDays)
        _ = await (week, month)
        let verified = await coordinator.currentSnapshot()
        let expectedTime = Fixture.noon.addingTimeInterval(301)
        #expect(verified.claudeHistory.fetchedAt == expectedTime)
        #expect(verified.codexTokenHistory.fetchedAt == expectedTime)
        #expect(verified.claudeHistory.valueVersion == first.claudeHistory.valueVersion)
        #expect(verified.codexTokenHistory.value?.reusedCachedFileCount == 0)
        #expect(verified.codexTokenHistory.value == first.codexTokenHistory.value)
    }

    @Test("Re-enabling ocx restores only the current detail selection once", arguments: [false, true])
    func restoreFilteredQuery(returnImmediately: Bool) async throws {
        let fixture = try Fixture(enabled: [.ocx])
        defer { fixture.cleanUp() }
        let coordinator = fixture.coordinator
        let generation = await coordinator.openDetailSession()
        let query = UsageQueryKey(range: .thirtyDays, surface: .claude)
        await coordinator.onUsageRangeSelected(.sevenDays, surface: .grok, expectedDetailGeneration: generation)
        await coordinator.onUsageRangeSelected(query.range, surface: query.surface, expectedDetailGeneration: generation)
        let before = await coordinator.currentSnapshot()
        #expect(before.ocxUsageBySurface[query]?.value?.summary.totalTokens == 1_234)

        var disabled = fixture.preferences
        disabled.disabledSources.insert(.ocx)
        await coordinator.updatePreferences(disabled)
        await coordinator.refreshNow(activeTab: .usage, visibleUsageRange: query.range, visibleUsageSurface: query.surface)
        await coordinator.onUsageRangeSelected(.today)
        let off = await coordinator.currentSnapshot()
        #expect(off.ocxUsageBySurface.isEmpty)
        let offQueries = await fixture.client.queries
        let offAccountCalls = await fixture.client.accountCalls
        #expect(offQueries.count == 2)
        #expect(offAccountCalls == 0)

        await coordinator.updatePreferences(fixture.preferences)
        if returnImmediately {
            await coordinator.onUsageRangeSelected(query.range, surface: query.surface, expectedDetailGeneration: generation)
        }
        let restored = try await fixture.waitForOcx(query)
        #expect(restored.ocxUsageBySurface[query]?.value?.summary.totalTokens == 1_234)
        await coordinator.onUsageRangeSelected(query.range, surface: query.surface, expectedDetailGeneration: generation)
        let queries = await fixture.client.queries
        #expect(queries.filter { $0.surface != .all } == [UsageQueryKey(range: .sevenDays, surface: .grok), query, query])
        #expect(queries.count == 5)
    }

    @Test("Closing the session prevents a disabled source from replaying a stale filter")
    func closedDetailSession() async throws {
        let fixture = try Fixture(enabled: [.ocx])
        defer { fixture.cleanUp() }
        let coordinator = fixture.coordinator
        let generation = await coordinator.openDetailSession()
        await coordinator.onUsageRangeSelected(.all, surface: .codex, expectedDetailGeneration: generation)
        var disabled = fixture.preferences
        disabled.disabledSources.insert(.ocx)
        await coordinator.updatePreferences(disabled)
        await coordinator.clearDetailSurfaceCaches()
        await coordinator.onUsageRangeSelected(.today, surface: .grok, expectedDetailGeneration: generation)
        await coordinator.updatePreferences(fixture.preferences)
        let restored = try await fixture.waitForOcx()
        #expect(restored.ocxUsageBySurface.isEmpty)
        let queries = await fixture.client.queries
        #expect(queries.filter { $0.surface != .all } == [UsageQueryKey(range: .all, surface: .codex)])
    }
}

private struct Fixture {
    static let noon = Date(timeIntervalSince1970: 1_779_624_000)
    static let midnight = noon.addingTimeInterval(-43_200)

    let home: URL
    let clock: OSAllocatedUnfairLock<Date>
    let preferences: UserPreferences
    let coordinator: RefreshCoordinator
    let client = UsageClient()

    init(enabled: Set<DataSourceKind>) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        home = directory.resolvingSymlinksInPath()
        let clock = OSAllocatedUnfairLock(initialState: Self.noon)
        self.clock = clock
        preferences = UserPreferences(
            disabledSources: Set(DataSourceKind.allCases).subtracting(enabled),
            companionSyncEnabled: false
        )
        let locator = ToolLocator(homeDirectory: home.path, extraBinDirectories: [], zstdDirectories: [], shellFallbackRunner: { _ in nil })
        coordinator = RefreshCoordinator(
            preferences: preferences,
            commandRunner: CommandRunner(locator: locator),
            ocxClient: client,
            agyClient: client,
            codexReader: CodexHistoryReader(homeDirectory: home.path, timeZone: .gmt),
            claudeReader: ClaudeHistoryReader(homeDirectory: home.path),
            agyHistoryReader: AgyHistoryReader(homeDirectory: home.path),
            agyTokenReader: AgyTokenHistoryReader(homeDirectory: home.path, timeZone: .gmt),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: home.path),
            cursorReader: CursorHistoryReader(homeDirectory: home.path),
            cacheStore: SnapshotCacheStore(fileURL: home.appendingPathComponent("snapshot.json")),
            nowProvider: { clock.withLock { $0 } }
        )
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: home)
    }

    func load(_ range: UsageRange, manual: Bool) async {
        if manual {
            await coordinator.refreshNow(activeTab: .usage, visibleUsageRange: range, includeHistory: false)
        } else {
            await coordinator.onTabSelected(.usage, usageRange: range)
        }
    }

    func tokens(_ snapshot: CoordinatorSnapshot, range: UsageRange) -> Int64 {
        OverviewReport.build(
            ocx: nil, codex: snapshot.codexTokenHistory.value, claude: snapshot.claudeHistory.value,
            agy: nil, range: range, now: Self.noon, timeZone: .gmt
        ).summary.totalTokens
    }

    func waitForOcx(_ query: UsageQueryKey? = nil) async throws -> CoordinatorSnapshot {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            let state = await coordinator.currentSnapshot()
            if state.ocxAccounts.value != nil, state.ocxUsageToday.value != nil, state.ocxUsageAll.value != nil,
               query.map({ state.ocxUsageBySurface[$0]?.value != nil }) ?? true {
                return state
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Timed out waiting for ocx recovery")
        return await coordinator.currentSnapshot()
    }

    func writeClaudeStats() throws {
        let directory = home.appendingPathComponent(".claude", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = """
        {"version":3,"lastComputedDate":"2026-05-24","dailyActivity":[],"totalSessions":5,"totalMessages":20,
         "dailyModelTokens":[{"date":"2026-05-24","tokensByModel":{"claude-sonnet-4-5":1000}}],
         "modelUsage":{"claude-sonnet-4-5":{"inputTokens":700,"outputTokens":300,
         "cacheReadInputTokens":0,"cacheCreationInputTokens":0}},"hourCounts":{}}
        """
        try Data(json.utf8).write(to: directory.appendingPathComponent("stats-cache.json"))
    }

    func writeCodexHistory(day: String = "2026-05-24") throws {
        let directory = home.appendingPathComponent(".codex", isDirectory: true)
        let sessions = directory.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let rollout = sessions.appendingPathComponent("rollout.jsonl")
        let created = try #require(TimestampNormalizer.date(fromISO8601: "\(day)T10:00:00Z")).timeIntervalSince1970
        let tokens = #"{"input_tokens":100,"cached_input_tokens":0,"output_tokens":50,"reasoning_output_tokens":0,"total_tokens":150}"#
        let lines = """
        {"timestamp":"\(day)T10:00:00Z","type":"turn_context","payload":{"model":"gpt-5.3-codex"}}
        {"timestamp":"\(day)T10:01:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":\(tokens),"last_token_usage":\(tokens)}}}
        """
        try Data(lines.utf8).write(to: rollout)
        let path = directory.appendingPathComponent("state_5.sqlite").path
        var handle: OpaquePointer?
        let result = sqlite3_open(path, &handle)
        defer { sqlite3_close(handle) }
        try #require(result == SQLITE_OK)
        let sql = """
        CREATE TABLE threads (id TEXT PRIMARY KEY, rollout_path TEXT, created_at INTEGER, updated_at INTEGER, tokens_used INTEGER, model TEXT);
        INSERT INTO threads VALUES ('t1', '\(rollout.path)', \(created), \(created + 60), 150, 'gpt-5.3-codex');
        """
        let status = sqlite3_exec(handle, sql, nil, nil, nil)
        try #require(status == SQLITE_OK)
    }
}

private actor UsageClient: OcxDataClient, AgyDataClient {
    private(set) var queries: [UsageQueryKey] = []
    private(set) var accountCalls = 0

    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        accountCalls += 1
        return []
    }

    func fetchAccounts() async throws -> [QuotaAccount] { [] }
    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] { [] }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        queries.append(UsageQueryKey(range: range, surface: surface))
        return UsageReport(
            range: range, surface: surface, generatedAt: Fixture.noon, snapshotWindowStart: Fixture.midnight,
            summary: UsageSummary(
                requests: 1, measuredRequests: 1, unreportedRequests: 0, inputTokens: 1_234, outputTokens: 0,
                cachedInputTokens: 0, cacheCreationInputTokens: 0, reasoningOutputTokens: 0, totalTokens: 1_234, coverageRatio: 1
            ),
            truncation: UsageTruncationFlags(), days: [], models: [], providers: [], apps: [], accounts: []
        )
    }
}
