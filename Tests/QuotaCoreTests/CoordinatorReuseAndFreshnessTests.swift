import Foundation
import os
import SQLite3
import Testing
@testable import QuotaCore

@Suite("Coordinator cache reuse and freshness")
struct CoordinatorReuseAndFreshnessTests {
    private static func createCanonicalTempDir(_ name: String) throws -> URL {
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        return URL(fileURLWithPath: (raw.path as NSString).resolvingSymlinksInPath, isDirectory: true)
    }

    private static func createCodexSQLite(at path: String, createdAt: TimeInterval, rolloutPath: String) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK, let db else {
            throw NSError(domain: "SQLiteTest", code: 1)
        }
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE threads (
            id TEXT PRIMARY KEY,
            rollout_path TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            tokens_used INTEGER NOT NULL,
            model TEXT
        );
        INSERT INTO threads (id, rollout_path, created_at, updated_at, tokens_used, model)
        VALUES ('t1', '\(rolloutPath)', \(createdAt), \(createdAt + 60), 150, 'gpt-5.3-codex');
        """
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "SQLiteTest", code: 2)
        }
    }

    @Test("Unchanged local history updates fetchedAt after throttle window without bumping valueVersion")
    func unchangedHistoryRefreshesFetchedAtWithoutVersionBump() async throws {
        let root = try Self.createCanonicalTempDir("quota-history-freshness")
        defer { try? FileManager.default.removeItem(at: root) }

        let claudeDir = root.appendingPathComponent(".claude", isDirectory: true)
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        let claudeStatsData = try FixtureLoader.loadData("claude-stats-cache.json")
        try claudeStatsData.write(to: claudeDir.appendingPathComponent("stats-cache.json"))

        let codexDir = root.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/07", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
        let rolloutFile = sessionsDir.appendingPathComponent("rollout.jsonl")
        let rolloutLines = """
        {"timestamp":"2026-07-24T10:00:00Z","type":"turn_context","payload":{"model":"gpt-5.3-codex"}}
        {"timestamp":"2026-07-24T10:01:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"cached_input_tokens":0,"output_tokens":50,"reasoning_output_tokens":0,"total_tokens":150},"last_token_usage":{"input_tokens":100,"cached_input_tokens":0,"output_tokens":50,"reasoning_output_tokens":0,"total_tokens":150}}}}
        """
        try Data(rolloutLines.utf8).write(to: rolloutFile)
        let codexDB = codexDir.appendingPathComponent("state_5.sqlite").path
        try Self.createCodexSQLite(at: codexDB, createdAt: 1_784_887_200, rolloutPath: rolloutFile.path)

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = TestMutableClock(now: t0)
        let utc = try #require(TimeZone(identifier: "UTC"))

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(disabledSources: [.ocx, .agy, .cursor]),
            ocxClient: StubOfflineOcx(),
            agyClient: StubOfflineAgy(),
            codexReader: CodexHistoryReader(homeDirectory: root.path, timeZone: utc),
            codexRolloutReader: CodexRolloutReader(homeDirectory: root.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(homeDirectory: root.path),
            agyHistoryReader: AgyHistoryReader(databasePath: root.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: root.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: root.appendingPathComponent("missing-state.vscdb").path,
                aiTrackingDbPath: root.appendingPathComponent("missing-tracking.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: root.appendingPathComponent("snapshot.json")),
            nowProvider: { clock.current }
        )

        await coordinator.refreshHistoryLazily(force: true)
        let initial = await coordinator.currentSnapshot()
        #expect(initial.claudeHistory.fetchedAt == t0)
        #expect(initial.claudeHistory.valueVersion == 1)
        #expect(initial.codexTokenHistory.fetchedAt == t0)
        #expect(initial.codexTokenHistory.valueVersion == 1)

        clock.advance(by: 120)
        await coordinator.refreshHistoryLazily(force: false)
        let throttled = await coordinator.currentSnapshot()
        #expect(throttled.claudeHistory.fetchedAt == t0)
        #expect(throttled.codexTokenHistory.fetchedAt == t0)

        clock.advance(by: 300)
        let tVerified = t0.addingTimeInterval(420)
        await coordinator.refreshHistoryLazily(force: false)
        let verified = await coordinator.currentSnapshot()
        #expect(verified.claudeHistory.fetchedAt == tVerified)
        #expect(verified.claudeHistory.valueVersion == 1)
        #expect(verified.claudeHistory.value == initial.claudeHistory.value)
        #expect(verified.codexTokenHistory.fetchedAt == tVerified)
        #expect(verified.codexTokenHistory.valueVersion == 1)
        #expect(verified.codexTokenHistory.value == initial.codexTokenHistory.value)
    }

    @Test("Startup cache load reuses compatible Codex rollout summary without redundant reaggregation")
    func startupReusesCompatibleCodexRolloutSummary() async throws {
        let root = try Self.createCanonicalTempDir("quota-codex-single-reagg")
        defer { try? FileManager.default.removeItem(at: root) }

        let utc = try #require(TimeZone(identifier: "UTC"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cutoff = try #require(TimestampNormalizer.startOfDay(dateString: "2026-07-26", timeZone: utc))
        let sentinelSummary = CodexRolloutHistorySummary(
            cutoffDate: cutoff,
            totals: CodexRolloutTotals(
                requests: 1,
                nonCachedInputTokens: 100,
                outputTokens: 50,
                cacheReadTokens: 0,
                cacheWriteTokens: 0,
                reasoningTokens: 0,
                estimatedCostUsd: 123.45
            ),
            span: DateSpan(start: "2026-07-24", end: "2026-07-24"),
            threadCount: 1,
            mainThreadCount: 1,
            subagentThreadCount: 0,
            straddlingThreadCount: 0,
            resolvedFileCount: 1,
            models: [],
            dailyByDate: [],
            events: [
                CodexRolloutEvent(
                    timestamp: 1_784_887_260,
                    model: "gpt-5.3-codex",
                    nonCachedInputTokens: 100,
                    cachedInputTokens: 0,
                    cacheWriteTokens: 0,
                    outputTokens: 50,
                    reasoningOutputTokens: 0
                )
            ]
        )

        let store = SnapshotCacheStore(fileURL: root.appendingPathComponent("snapshot.json"))
        let matchingCache = AppSnapshotCache(
            savedAt: now,
            ocxAccounts: SourceFetchState(),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(),
            codexTokenHistory: SourceFetchState(value: sentinelSummary, fetchedAt: now),
            codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
            codexRolloutCutoffDate: cutoff,
            codexRolloutTimeZoneIdentifier: utc.identifier,
            codexRolloutPriceCatalogVersion: ModelPriceCatalog.version
        )
        try store.save(matchingCache)

        let loaded = try #require(store.load())
        #expect(loaded.codexTokenHistory.value?.totals.estimatedCostUsd == 123.45)

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: StubOfflineOcx(),
            agyClient: StubOfflineAgy(),
            codexReader: CodexHistoryReader(homeDirectory: root.path, timeZone: utc),
            codexRolloutReader: CodexRolloutReader(homeDirectory: root.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(filePath: root.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: root.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: root.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: root.appendingPathComponent("missing-state.vscdb").path,
                aiTrackingDbPath: root.appendingPathComponent("missing-tracking.db").path
            ),
            cacheStore: store,
            nowProvider: { now }
        )
        await coordinator.loadCachedSnapshot()
        let restored = await coordinator.currentSnapshot()
        #expect(restored.codexTokenHistory.value?.totals.estimatedCostUsd == 123.45)

        let staleCatalogCache = AppSnapshotCache(
            savedAt: now,
            ocxAccounts: SourceFetchState(),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(),
            codexTokenHistory: SourceFetchState(value: sentinelSummary, fetchedAt: now),
            codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
            codexRolloutCutoffDate: cutoff,
            codexRolloutTimeZoneIdentifier: utc.identifier,
            codexRolloutPriceCatalogVersion: "outdated-catalog"
        )
        try store.save(staleCatalogCache)
        let upgraded = try #require(store.load())
        let recomputedCost = try #require(upgraded.codexTokenHistory.value?.totals.estimatedCostUsd)
        #expect(recomputedCost < 1.0)
        #expect(upgraded.codexRolloutTimeZoneIdentifier == utc.identifier)

        await coordinator.loadCachedSnapshot()
        let afterUpgrade = await coordinator.currentSnapshot()
        #expect(afterUpgrade.codexTokenHistory.value?.totals.estimatedCostUsd == recomputedCost)
    }

    @Test("Cross-timezone launch persists updated Codex rollout timezone and avoids reaggregation on second launch")
    func crossTimezoneLaunchPersistsCodexTimeZoneAndSkipsSecondReaggregate() async throws {
        let root = try Self.createCanonicalTempDir("quota-codex-tz-persist")
        defer { try? FileManager.default.removeItem(at: root) }

        let london = try #require(TimeZone(identifier: "Europe/London"))
        let taipei = try #require(TimeZone(identifier: "Asia/Taipei"))
        let eventDate = try Date("2026-07-23T20:00:00Z", strategy: .iso8601)
        let now = eventDate.addingTimeInterval(3600)

        let londonSummary = CodexRolloutHistorySummary(
            cutoffDate: nil,
            scanUpperBound: nil,
            totals: CodexRolloutTotals(
                requests: 1,
                nonCachedInputTokens: 100,
                outputTokens: 50,
                cacheReadTokens: 0,
                cacheWriteTokens: 0,
                reasoningTokens: 0,
                estimatedCostUsd: 123.45
            ),
            span: DateSpan(start: "2026-07-23", end: "2026-07-23"),
            threadCount: 1,
            mainThreadCount: 1,
            subagentThreadCount: 0,
            straddlingThreadCount: 0,
            resolvedFileCount: 1,
            models: [],
            dailyByDate: [
                CodexRolloutDayPoint(
                    date: "2026-07-23",
                    requests: 1,
                    nonCachedInputTokens: 100,
                    outputTokens: 50,
                    cacheReadTokens: 0,
                    cacheWriteTokens: 0,
                    reasoningTokens: 0,
                    estimatedCostUsd: 123.45,
                    models: []
                )
            ],
            events: [
                CodexRolloutEvent(
                    timestamp: eventDate.timeIntervalSince1970,
                    model: "gpt-5.3-codex",
                    nonCachedInputTokens: 100,
                    cachedInputTokens: 0,
                    cacheWriteTokens: 0,
                    outputTokens: 50,
                    reasoningOutputTokens: 0
                )
            ]
        )

        let store = SnapshotCacheStore(fileURL: root.appendingPathComponent("snapshot.json"))
        let londonCache = AppSnapshotCache(
            savedAt: now,
            ocxAccounts: SourceFetchState(),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(),
            codexTokenHistory: SourceFetchState(value: londonSummary, fetchedAt: now),
            codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
            codexRolloutCutoffDate: nil,
            codexRolloutTimeZoneIdentifier: london.identifier,
            codexRolloutPriceCatalogVersion: ModelPriceCatalog.version
        )
        try store.save(londonCache)

        func makeTaipeiCoordinator() -> RefreshCoordinator {
            RefreshCoordinator(
                preferences: UserPreferences(),
                ocxClient: StubOfflineOcx(),
                agyClient: StubOfflineAgy(),
                codexReader: CodexHistoryReader(homeDirectory: root.path, timeZone: taipei),
                codexRolloutReader: CodexRolloutReader(homeDirectory: root.path, timeZone: taipei),
                claudeReader: ClaudeHistoryReader(filePath: root.appendingPathComponent("missing-claude.json").path),
                agyHistoryReader: AgyHistoryReader(databasePath: root.appendingPathComponent("missing-agy.db").path),
                agyTokenReader: AgyTokenHistoryReader(directories: [], timeZone: taipei),
                agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: root.path),
                cursorReader: CursorHistoryReader(
                    stateVscdbPath: root.appendingPathComponent("missing-state.vscdb").path,
                    aiTrackingDbPath: root.appendingPathComponent("missing-tracking.db").path
                ),
                cacheStore: store,
                nowProvider: { now }
            )
        }

        let firstLaunch = makeTaipeiCoordinator()
        await firstLaunch.loadCachedSnapshot()
        let firstSnapshot = await firstLaunch.currentSnapshot()
        let reaggregatedSummary = try #require(firstSnapshot.codexTokenHistory.value)
        #expect(reaggregatedSummary.dailyByDate.map(\.date) == ["2026-07-24"])
        #expect(reaggregatedSummary.totals.estimatedCostUsd != 123.45)

        let persistedAfterLaunch = try #require(store.load())
        #expect(persistedAfterLaunch.codexRolloutTimeZoneIdentifier == taipei.identifier)
        #expect(persistedAfterLaunch.codexTokenHistory.value?.dailyByDate.map(\.date) == ["2026-07-24"])

        await firstLaunch.refreshOcxAccounts(deepProbe: false)
        let persistedAfterRefresh = try #require(store.load())
        #expect(persistedAfterRefresh.codexRolloutTimeZoneIdentifier == taipei.identifier)

        let sentinelTotals = CodexRolloutTotals(
            requests: reaggregatedSummary.totals.requests,
            nonCachedInputTokens: reaggregatedSummary.totals.nonCachedInputTokens,
            outputTokens: reaggregatedSummary.totals.outputTokens,
            cacheReadTokens: reaggregatedSummary.totals.cacheReadTokens,
            cacheWriteTokens: reaggregatedSummary.totals.cacheWriteTokens,
            reasoningTokens: reaggregatedSummary.totals.reasoningTokens,
            estimatedCostUsd: 99.99
        )
        let sentinelSummary = CodexRolloutHistorySummary(
            cutoffDate: reaggregatedSummary.cutoffDate,
            scanUpperBound: reaggregatedSummary.scanUpperBound,
            totals: sentinelTotals,
            span: reaggregatedSummary.span,
            threadCount: reaggregatedSummary.threadCount,
            mainThreadCount: reaggregatedSummary.mainThreadCount,
            subagentThreadCount: reaggregatedSummary.subagentThreadCount,
            straddlingThreadCount: reaggregatedSummary.straddlingThreadCount,
            resolvedFileCount: reaggregatedSummary.resolvedFileCount,
            models: reaggregatedSummary.models,
            dailyByDate: reaggregatedSummary.dailyByDate,
            events: reaggregatedSummary.events,
            threads: reaggregatedSummary.threads
        )
        let sentinelCache = AppSnapshotCache(
            schemaVersion: persistedAfterRefresh.schemaVersion,
            savedAt: persistedAfterRefresh.savedAt,
            ocxAccounts: persistedAfterRefresh.ocxAccounts,
            agyAccounts: persistedAfterRefresh.agyAccounts,
            ocxUsageToday: persistedAfterRefresh.ocxUsageToday,
            codexTokenHistory: SourceFetchState(value: sentinelSummary, fetchedAt: now),
            codexRolloutReaderVersion: persistedAfterRefresh.codexRolloutReaderVersion,
            codexRolloutCutoffDate: persistedAfterRefresh.codexRolloutCutoffDate,
            codexRolloutTimeZoneIdentifier: persistedAfterRefresh.codexRolloutTimeZoneIdentifier,
            codexRolloutPriceCatalogVersion: persistedAfterRefresh.codexRolloutPriceCatalogVersion
        )
        try store.save(sentinelCache)

        let secondLaunch = makeTaipeiCoordinator()
        await secondLaunch.loadCachedSnapshot()
        let secondSnapshot = await secondLaunch.currentSnapshot()
        #expect(secondSnapshot.codexTokenHistory.value?.totals.estimatedCostUsd == 99.99)
        #expect(secondSnapshot.codexTokenHistory.value?.dailyByDate.map(\.date) == ["2026-07-24"])
    }

    @Test("Agy account refresh resolves primary and extra account identities using pre-discovered list")
    func agyAccountRefreshResolvesPlanIdentities() async throws {
        let home = try Self.createCanonicalTempDir("quota-agy-plan-reuse")
        defer { try? FileManager.default.removeItem(at: home) }

        let extraDir = home.appendingPathComponent(".agy-accounts/accounts/work/home/.gemini/antigravity-cli", isDirectory: true)
        let plansDir = home.appendingPathComponent(".agy-accounts/state/plans", isDirectory: true)
        try FileManager.default.createDirectory(at: extraDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: plansDir, withIntermediateDirectories: true)
        try FixtureLoader.loadData("agy-plan-main.json").write(to: plansDir.appendingPathComponent("main.json"))
        try FixtureLoader.loadData("agy-plan-work.json").write(to: plansDir.appendingPathComponent("work.json"))

        let agyJSON = try FixtureLoader.loadData("agy-usage.json")
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(disabledSources: [.ocx, .codex, .claude, .cursor]),
            ocxClient: StubOfflineOcx(),
            agyClient: StubPlanAgyClient(agyJSON: agyJSON),
            codexReader: CodexHistoryReader(databasePath: home.appendingPathComponent("missing.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: home.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: home.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: home.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: home.appendingPathComponent("missing-state.vscdb").path,
                aiTrackingDbPath: home.appendingPathComponent("missing-tracking.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: home.appendingPathComponent("snapshot.json"))
        )

        await coordinator.refreshAgyAccounts()
        let snapshot = await coordinator.currentSnapshot()
        let primary = try #require(snapshot.agyAccounts.value)
        let work = try #require(snapshot.agyExtraAccounts["work"]?.value)
        #expect(primary.first?.displayName == "q***z")
        #expect(primary.first?.plan == "Google AI Ultra")
        #expect(work.first?.displayName == "w***k")
        #expect(work.first?.plan == "Google AI Pro")
    }
}

private final class TestMutableClock: @unchecked Sendable {
    private let lock: OSAllocatedUnfairLock<Date>

    init(now: Date) {
        self.lock = OSAllocatedUnfairLock(initialState: now)
    }

    var current: Date {
        lock.withLock { $0 }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

private struct StubOfflineOcx: OcxDataClient {
    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        throw SourceError.daemonOffline(tool: "ocx")
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        throw SourceError.daemonOffline(tool: "ocx")
    }
}

private struct StubOfflineAgy: AgyDataClient {
    func fetchAccounts() async throws -> [QuotaAccount] {
        throw SourceError.daemonOffline(tool: "agy")
    }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        throw SourceError.daemonOffline(tool: "agy")
    }
}

private struct StubPlanAgyClient: AgyDataClient {
    let agyJSON: Data

    func fetchAccounts() async throws -> [QuotaAccount] {
        try AgyQuotaMapper.map(jsonData: agyJSON)
    }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        try AgyQuotaMapper.map(jsonData: agyJSON, extraAccount: extraAccount)
    }
}
