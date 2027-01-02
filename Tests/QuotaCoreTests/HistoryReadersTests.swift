import Darwin
import Foundation
import SQLite3
import Testing
@testable import QuotaCore

@Suite("History Readers & ReadOnlySQLite")
struct HistoryReadersTests {
    private func createTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("quota-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let resolvedPtr = realpath(dir.path, nil) {
            defer { free(resolvedPtr) }
            return URL(fileURLWithPath: String(cString: resolvedPtr), isDirectory: true)
        }
        return dir
    }

    private func executeSQL(_ path: String, statements: [String]) throws {
        var db: OpaquePointer?
        guard sqlite3_open(path, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "SQLiteTest", code: 1)
        }
        defer { sqlite3_close(db) }
        for sql in statements {
            var errMsg: UnsafeMutablePointer<CChar>?
            if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
                let msg = errMsg.map { String(cString: $0) } ?? "exec failed"
                sqlite3_free(errMsg)
                throw NSError(domain: "SQLiteTest", code: 2, userInfo: [NSLocalizedDescriptionKey: msg])
            }
        }
    }

    @Test("Codex legacy threads cutoff min(localStartOfDay, snapshotWindowStart), straddling, and subagents")
    func codexHistoryReader() throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dbPath = tempDir.appendingPathComponent("state_5.sqlite").path

        let utc = TimeZone(secondsFromGMT: 0)!
        let allReport = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: Date(),
            snapshotWindowStart: Date(timeIntervalSince1970: 1_785_000_000),
            summary: UsageSummary(requests: 1, measuredRequests: 1, unreportedRequests: 0, inputTokens: 0, outputTokens: 0, cachedInputTokens: 0, cacheCreationInputTokens: 0, reasoningOutputTokens: 0, totalTokens: 0, coverageRatio: 1),
            truncation: UsageTruncationFlags(),
            days: [UsageDayPoint(date: "2026-07-25", requests: 1, measuredRequests: 1, totalTokens: 0)],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let cutoff = try #require(CodexHistoryReader.computeCutoffDate(ocxAll: allReport, ocxToday: nil, timeZone: utc))
        #expect(cutoff == Date(timeIntervalSince1970: 1_784_937_600))

        let cutoffSec = Int64(cutoff.timeIntervalSince1970)
        try executeSQL(dbPath, statements: [
            """
            CREATE TABLE threads (
                id TEXT PRIMARY KEY,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                source TEXT NOT NULL DEFAULT '',
                tokens_used INTEGER NOT NULL DEFAULT 0,
                model TEXT,
                agent_role TEXT,
                thread_source TEXT
            );
            """,
            "INSERT INTO threads VALUES ('t1', \(cutoffSec - 86400), \(cutoffSec - 3600), 'cli', 1000, 'gpt-5', NULL, NULL);",
            "INSERT INTO threads VALUES ('t2', \(cutoffSec - 7200), \(cutoffSec - 1800), 'vscode', 2000, 'gpt-5', NULL, 'user');",
            "INSERT INTO threads VALUES ('t3', \(cutoffSec - 5000), \(cutoffSec - 1000), 'vscode', 300, 'gpt-5', 'worker', NULL);",
            "INSERT INTO threads VALUES ('t4', \(cutoffSec - 4000), \(cutoffSec - 500), 'vscode', 400, 'gpt-5', NULL, 'subagent');",
            "INSERT INTO threads VALUES ('t5', \(cutoffSec - 600), \(cutoffSec + 600), 'vscode', 99999, 'gpt-5', NULL, 'user');",
            "INSERT INTO threads VALUES ('t6', \(cutoffSec + 100), \(cutoffSec + 200), 'vscode', 88888, 'gpt-5', NULL, 'user');"
        ])

        let reader = CodexHistoryReader(databasePath: dbPath, timeZone: utc)
        let summary = try reader.readSummary(cutoffDate: cutoff)

        #expect(summary.threadCount == 4)
        #expect(summary.mainThreadCount == 2)
        #expect(summary.subagentThreadCount == 2)
        #expect(summary.straddlingThreadCount == 1)
        #expect(summary.cumulativeTokensUsed == 3700)
        #expect(summary.span == DateSpan(start: "2026-07-24", end: "2026-07-24"))
    }

    @Test("Claude Code stats-cache v3 exact token sums and v4 compatibility")
    func claudeHistoryReader() throws {
        let data = try FixtureLoader.loadData("claude-stats-cache.json")
        let summary = try ClaudeHistoryReader.decode(jsonData: data)

        #expect(summary.version == 3)
        #expect(summary.nonCachedTokens == 12_500)
        #expect(summary.totalTokensIncludingCache == 69_005)
        #expect(summary.dailyNonCachedTokens.reduce(0) { $0 + $1.nonCachedTokens } == 12_500)
        #expect(summary.totalSessions == 5)
        #expect(summary.totalMessages == 30)
        #expect(summary.activitySpan == DateSpan(start: "2026-03-02", end: "2026-03-03"))
        #expect(summary.tokenSpan == DateSpan(start: "2026-03-01", end: "2026-03-03"))
        #expect(summary.hourCounts[23] == 3)

        let v4Json = """
        {
          "version": 4,
          "lastComputedDate": "2026-06-01",
          "futureNewField": { "nested": true },
          "dailyActivity": [{ "date": "2026-06-01", "messageCount": 10, "sessionCount": 2, "toolCallCount": 5 }],
          "dailyModelTokens": [{ "date": "2026-06-01", "tokensByModel": { "claude-opus-5": 300 } }],
          "modelUsage": {
            "claude-opus-5": {
              "inputTokens": 100,
              "outputTokens": 200,
              "cacheReadInputTokens": 5000,
              "cacheCreationInputTokens": 400
            }
          },
          "totalSessions": 2,
          "totalMessages": 10,
          "hourCounts": { "9": 2 }
        }
        """
        let v4Summary = try ClaudeHistoryReader.decode(jsonData: Data(v4Json.utf8))
        #expect(v4Summary.version == 4)
        #expect(v4Summary.nonCachedTokens == 300)
        #expect(v4Summary.totalTokensIncludingCache == 5700)
    }

    @Test("agy conversation_summaries filters Go zero-value time, tracks subagents, and handles clean-closed WAL")
    func agyHistoryReaderAndWALFallback() throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dbPath = tempDir.appendingPathComponent("conversation_summaries.db").path

        try executeSQL(dbPath, statements: [
            "PRAGMA journal_mode=WAL;",
            """
            CREATE TABLE conversation_summaries (
                conversation_id TEXT PRIMARY KEY,
                step_count INTEGER NOT NULL DEFAULT 0,
                last_modified_time TEXT NOT NULL,
                parent_conversation_id TEXT NOT NULL DEFAULT ''
            );
            """,
            "INSERT INTO conversation_summaries VALUES ('c1', 12, '2026-11-23 18:02:38.273148+00:00', '');",
            "INSERT INTO conversation_summaries VALUES ('c2', 8, '2026-11-24T10:00:00Z', 'c1');",
            "INSERT INTO conversation_summaries VALUES ('c3', 5, '0001-01-01 00:00:00+00:00', '');"
        ])
        try? FileManager.default.removeItem(atPath: dbPath + "-wal")
        try? FileManager.default.removeItem(atPath: dbPath + "-shm")

        let reader = AgyHistoryReader(databasePath: dbPath)
        let summary = try reader.readSummary()

        #expect(summary.totalConversations == 3)
        #expect(summary.topLevelConversations == 2)
        #expect(summary.subagentConversations == 1)
        #expect(summary.undatedConversationCount == 1)
        #expect(summary.totalSteps == 25)
        #expect(summary.span == DateSpan(start: "2026-11-23", end: "2026-11-24"))
        #expect(summary.dailyByModifiedDate.count == 2)

        let wsDbPath = tempDir.appendingPathComponent("conversation_summaries_ws.db").path
        try executeSQL(wsDbPath, statements: [
            """
            CREATE TABLE conversation_summaries (
                conversation_id TEXT PRIMARY KEY,
                step_count INTEGER NOT NULL DEFAULT 0,
                last_modified_time TEXT NOT NULL,
                parent_conversation_id TEXT NOT NULL DEFAULT '',
                workspace_uris TEXT NOT NULL DEFAULT '[]'
            );
            """,
            "INSERT INTO conversation_summaries VALUES ('c1', 10, '2026-11-23T10:00:00Z', '', '[\"file:///Users/demo/work/Quota\",\"file:///Users/demo/work/Quota/\"]');",
            "INSERT INTO conversation_summaries VALUES ('c2', 5, '2026-11-24T10:00:00Z', '', '[\"file:///Users/demo/work/Quota\",\"file:///tmp/scratch\"]');",
            "INSERT INTO conversation_summaries VALUES ('c3', 3, '0001-01-01 00:00:00+00:00', '', '[]');"
        ])
        let wsSummary = try AgyHistoryReader(databasePath: wsDbPath).readSummary()
        #expect(wsSummary.workspaces.count == 3)
        let quotaWS = try #require(wsSummary.workspaces.first { $0.workspaceName == "Quota" })
        #expect(quotaWS.conversationCount == 2)
        #expect(quotaWS.stepCount == 15)
        let scratchWS = try #require(wsSummary.workspaces.first { $0.workspaceName == "scratch" })
        #expect(scratchWS.conversationCount == 1)
        let unsetWS = try #require(wsSummary.workspaces.first { $0.workspaceName == AntigravityWorkspaceRow.unspecifiedKey })
        #expect(unsetWS.conversationCount == 1)
        #expect(unsetWS.localizedWorkspaceName(locale: Locale(identifier: "zh-Hans")) == "未指定")
        #expect(unsetWS.localizedWorkspaceName(locale: Locale(identifier: "en")) == "Unspecified")
    }

    @Test("Cursor history reader queries only composerData:% in cursorDiskKV")
    func cursorHistoryReader() throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let statePath = tempDir.appendingPathComponent("state.vscdb").path
        let trackingPath = tempDir.appendingPathComponent("ai-code-tracking.db").path

        try executeSQL(statePath, statements: [
            "CREATE TABLE cursorDiskKV (key TEXT UNIQUE, value BLOB);",
            "CREATE TABLE ItemTable (key TEXT UNIQUE, value BLOB);",
            "INSERT INTO cursorDiskKV VALUES ('composerData:abc', X'01');",
            "INSERT INTO cursorDiskKV VALUES ('composerData:def', X'02');",
            "INSERT INTO cursorDiskKV VALUES ('otherKey:xyz', X'03');"
        ])
        try executeSQL(trackingPath, statements: [
            "CREATE TABLE ai_code_hashes (hash TEXT PRIMARY KEY);",
            "CREATE TABLE tracking_state (key TEXT PRIMARY KEY, value TEXT);"
        ])

        let reader = CursorHistoryReader(stateVscdbPath: statePath, aiTrackingDbPath: trackingPath)
        let summary = try reader.readSummary()
        #expect(summary.hasLocalDatabase == true)
        #expect(summary.composerRecordCount == 2)
        #expect(summary.trackingRowCount == 0)
    }

    @Test("ReadOnlySQLite handles active WAL -shm, clean-closed immutable=1, mid-read mutation busy, and SQL schema error")
    func readOnlySQLiteWALModesAndGuards() throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dbPath = tempDir.appendingPathComponent("wal-cases.sqlite").path

        var writerDB: OpaquePointer?
        guard sqlite3_open(dbPath, &writerDB) == SQLITE_OK, let writer = writerDB else {
            throw NSError(domain: "SQLiteTest", code: 1)
        }
        let setupStmts = [
            "PRAGMA journal_mode=WAL;",
            "CREATE TABLE items (id INTEGER PRIMARY KEY, val TEXT);",
            "INSERT INTO items VALUES (1, 'initial');"
        ]
        for sql in setupStmts {
            #expect(sqlite3_exec(writer, sql, nil, nil, nil) == SQLITE_OK)
        }
        #expect(FileManager.default.fileExists(atPath: dbPath + "-shm") == true)

        let activeRows = try ReadOnlySQLite.withConnection(atPath: dbPath) { db in
            try db.queryRows("SELECT val FROM items ORDER BY id") { $0.text(at: 0) ?? "" }
        }
        #expect(activeRows == ["initial"])

        #expect(sqlite3_exec(writer, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(writer)
        writerDB = nil
        try? FileManager.default.removeItem(atPath: dbPath + "-wal")
        try? FileManager.default.removeItem(atPath: dbPath + "-shm")

        let dirBeforeImmutable = Set(try FileManager.default.contentsOfDirectory(atPath: tempDir.path))
        let immutableRows = try ReadOnlySQLite.withConnection(atPath: dbPath) { db in
            try db.queryRows("SELECT val FROM items ORDER BY id") { $0.text(at: 0) ?? "" }
        }
        #expect(immutableRows == ["initial"])
        let dirAfterImmutable = Set(try FileManager.default.contentsOfDirectory(atPath: tempDir.path))
        #expect(dirBeforeImmutable == dirAfterImmutable)
        #expect(!FileManager.default.fileExists(atPath: dbPath + "-wal"))
        #expect(!FileManager.default.fileExists(atPath: dbPath + "-shm"))

        var gotOpenFailed = false
        do {
            _ = try ReadOnlySQLite.withConnection(atPath: dbPath) { db in
                try db.queryRows("SELECT * FROM missing_table") { $0.int64(at: 0) ?? 0 }
            }
        } catch let err as SourceError {
            if case .databaseOpenFailed = err {
                gotOpenFailed = true
            }
        }
        #expect(gotOpenFailed == true)

        var gotBusyOnMainChange = false
        do {
            let _: [String] = try ReadOnlySQLite.withConnection(atPath: dbPath) { db in
                let rows = try db.queryRows("SELECT val FROM items") { $0.text(at: 0) ?? "" }
                let handle = try FileHandle(forUpdatingAtPath: dbPath) ?? { throw NSError(domain: "Test", code: 3) }()
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(repeating: 0, count: 16))
                try handle.close()
                return rows
            }
        } catch let err as SourceError {
            gotBusyOnMainChange = (err == .databaseBusy)
        }
        #expect(gotBusyOnMainChange == true)

        let dbPathWalRace = tempDir.appendingPathComponent("wal-race.sqlite").path
        try executeSQL(dbPathWalRace, statements: [
            "PRAGMA journal_mode=WAL;",
            "CREATE TABLE t (x INTEGER);",
            "INSERT INTO t VALUES (42);"
        ])
        try? FileManager.default.removeItem(atPath: dbPathWalRace + "-wal")
        try? FileManager.default.removeItem(atPath: dbPathWalRace + "-shm")

        var gotBusyOnWalAppear = false
        do {
            let _: Int64? = try ReadOnlySQLite.withConnection(atPath: dbPathWalRace) { db in
                let val = try db.queryScalarInt64("SELECT x FROM t LIMIT 1")
                FileManager.default.createFile(atPath: dbPathWalRace + "-wal", contents: Data([1, 2, 3, 4]))
                return val
            }
        } catch let err as SourceError {
            gotBusyOnWalAppear = (err == .databaseBusy)
        }
        #expect(gotBusyOnWalAppear == true)
    }

    @Test("ClaudeHistoryReader computes official list-price cost on claude-stats-cache and tracks unpriced models")
    func claudeHistoryCostEstimation() throws {
        let data = try FixtureLoader.loadData("claude-stats-cache.json")
        let summary = try ClaudeHistoryReader.decode(jsonData: data)

        #expect(abs((summary.estimatedCostUsd ?? 0) - 0.22599205) < 1e-9)
        #expect(summary.unpricedTokens == 0)

        let byModel = Dictionary(uniqueKeysWithValues: summary.models.map { ($0.model, $0) })
        #expect(abs((byModel["claude-opus-4-7"]?.estimatedCostUsd ?? 0) - 0.153763) < 1e-9)
        #expect(abs((byModel["claude-sonnet-4-5"]?.estimatedCostUsd ?? 0) - 0.06337905) < 1e-9)
        #expect(abs((byModel["claude-haiku-4-5"]?.estimatedCostUsd ?? 0) - 0.00885) < 1e-9)

        let mixedJson = """
        {
          "version": 3,
          "lastComputedDate": "2026-12-01",
          "dailyActivity": [],
          "dailyModelTokens": [{ "date": "2026-12-01", "tokensByModel": { "claude-haiku-5-5": 150000, "unknown-claude-99": 4000 } }],
          "modelUsage": {
            "claude-haiku-5-5": {
              "inputTokens": 100000,
              "outputTokens": 50000,
              "cacheReadInputTokens": 200000,
              "cacheCreationInputTokens": 40000
            },
            "unknown-claude-99": {
              "inputTokens": 3000,
              "outputTokens": 1000,
              "cacheReadInputTokens": 5000,
              "cacheCreationInputTokens": 1000
            }
          },
          "totalSessions": 1,
          "totalMessages": 2,
          "hourCounts": {}
        }
        """
        let mixedSummary = try ClaudeHistoryReader.decode(jsonData: Data(mixedJson.utf8))
        let haikuPrice = try #require(ModelPriceCatalog.price(for: "claude-haiku-5-5", onDay: "2026-12-01"))
        let expectedHaikuCost = ModelPriceCatalog.cost(
            of: PricedTokenCounts(uncachedInput: 100_000, cacheRead: 200_000, cacheWrite: 40_000, output: 50_000),
            at: haikuPrice,
            longContextAware: false
        )
        let mixedByModel = Dictionary(uniqueKeysWithValues: mixedSummary.models.map { ($0.model, $0) })
        #expect(abs((mixedByModel["claude-haiku-5-5"]?.estimatedCostUsd ?? 0) - expectedHaikuCost) < 1e-9)
        #expect(mixedByModel["claude-haiku-5-5"]?.unpricedTokens == 0)
        #expect(mixedByModel["unknown-claude-99"]?.estimatedCostUsd == nil)
        #expect(mixedByModel["unknown-claude-99"]?.unpricedTokens == 10_000)
        #expect(abs((mixedSummary.estimatedCostUsd ?? 0) - expectedHaikuCost) < 1e-9)
        #expect(mixedSummary.unpricedTokens == 10_000)

        let daySumTotal = summary.dailyUsage.reduce(Int64(0)) { SaturatingMath.add($0, $1.totalTokens) }
        let daySumNonCached = summary.dailyUsage.reduce(Int64(0)) { SaturatingMath.add($0, $1.nonCachedTokens) }
        let daySumCacheRead = summary.dailyUsage.reduce(Int64(0)) { SaturatingMath.add($0, $1.cacheReadInputTokens) }
        let daySumCacheWrite = summary.dailyUsage.reduce(Int64(0)) { SaturatingMath.add($0, $1.cacheCreationInputTokens) }
        let daySumCost = summary.dailyUsage.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        #expect(daySumTotal == 69_005)
        #expect(daySumTotal == summary.totalTokensIncludingCache)
        #expect(daySumNonCached == summary.nonCachedTokens)
        #expect(daySumCacheRead == summary.cacheReadTokens)
        #expect(daySumCacheWrite == summary.cacheCreationTokens)
        #expect(abs(daySumCost - (summary.estimatedCostUsd ?? 0)) < 1e-9)
        #expect(summary.dailyUsage.count == 3)

        let preMergeJson = """
        {
          "version": 3,
          "lastComputedDate": "2026-06-02",
          "dailyActivity": [],
          "dailyModelTokens": [
            { "date": "2026-06-01", "tokensByModel": { "claude-sonnet-4-5": 100 } },
            { "date": "2026-06-02", "tokensByModel": { "claude-sonnet-4-5-20250929": 100 } }
          ],
          "modelUsage": {
            "claude-sonnet-4-5": {
              "inputTokens": 70,
              "outputTokens": 30,
              "cacheReadInputTokens": 1000,
              "cacheCreationInputTokens": 0
            },
            "claude-sonnet-4-5-20250929": {
              "inputTokens": 40,
              "outputTokens": 60,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 500
            }
          },
          "totalSessions": 2,
          "totalMessages": 4,
          "hourCounts": {}
        }
        """
        let preMergeSummary = try ClaudeHistoryReader.decode(jsonData: Data(preMergeJson.utf8))
        #expect(preMergeSummary.dailyUsage.count == 2)
        #expect(preMergeSummary.dailyUsage[0].date == "2026-06-01")
        #expect(preMergeSummary.dailyUsage[0].cacheReadInputTokens == 1000)
        #expect(preMergeSummary.dailyUsage[0].cacheCreationInputTokens == 0)
        #expect(preMergeSummary.dailyUsage[1].date == "2026-06-02")
        #expect(preMergeSummary.dailyUsage[1].cacheReadInputTokens == 0)
        #expect(preMergeSummary.dailyUsage[1].cacheCreationInputTokens == 500)
        #expect(preMergeSummary.models.count == 1)
        #expect(preMergeSummary.models.first?.model == "claude-sonnet-4-5")
        #expect(preMergeSummary.models.first?.totalTokens == 1700)
    }

    @Test("F13 #6: Claude computes baseline total cost per raw model key first, allocates across days without effectiveTo drop/drift, and applyingPricing reproduces it")
    func f13ClaudeBaselinePricingDailyAllocationAndRepricing() throws {
        let json = """
        {
          "version": 3,
          "lastComputedDate": "2026-12-05",
          "dailyActivity": [],
          "dailyModelTokens": [
            { "date": "2026-11-28", "tokensByModel": { "claude-sonnet-4-5-20250929": 100 } },
            { "date": "2026-11-30", "tokensByModel": { "claude-sonnet-4-5-20250929": 200 } },
            { "date": "2026-12-02", "tokensByModel": { "claude-sonnet-4-5-20250929": 300 } },
            { "date": "2026-12-05", "tokensByModel": { "claude-opus-4-6": 1000 } }
          ],
          "modelUsage": {
            "claude-sonnet-4-5-20250929": {
              "inputTokens": 123456,
              "outputTokens": 78901,
              "cacheReadInputTokens": 4567890,
              "cacheCreationInputTokens": 234567
            },
            "claude-opus-4-6": {
              "inputTokens": 500000,
              "outputTokens": 100000,
              "cacheReadInputTokens": 2000000,
              "cacheCreationInputTokens": 500000
            }
          },
          "totalSessions": 5,
          "totalMessages": 20,
          "hourCounts": {}
        }
        """

        let decoded = try ClaudeHistoryReader.decode(jsonData: Data(json.utf8))
        let sonnetPrice = try #require(ModelPriceCatalog.price(for: "claude-sonnet-4-5", onDay: "2026-11-30"))
        let expectedSonnetCost = ModelPriceCatalog.cost(
            of: PricedTokenCounts(uncachedInput: 123_456, cacheRead: 4_567_890, cacheWrite: 234_567, output: 78_901),
            at: sonnetPrice,
            longContextAware: false
        )
        let opusPrice = try #require(ModelPriceCatalog.price(for: "claude-opus-4-6", onDay: "2026-12-05"))
        let expectedOpusCost = ModelPriceCatalog.cost(
            of: PricedTokenCounts(uncachedInput: 500_000, cacheRead: 2_000_000, cacheWrite: 500_000, output: 100_000),
            at: opusPrice,
            longContextAware: false
        )

        let decodedSonnet = try #require(decoded.models.first { $0.model == "claude-sonnet-4-5" })
        let decodedOpus = try #require(decoded.models.first { $0.model == "claude-opus-4-6" })
        #expect(abs((decodedSonnet.estimatedCostUsd ?? 0) - expectedSonnetCost) < 1e-12)
        #expect(abs((decodedOpus.estimatedCostUsd ?? 0) - expectedOpusCost) < 1e-12)
        #expect(decoded.unpricedTokens == 0)

        let dailyCostSum = decoded.dailyUsage.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        #expect(abs(dailyCostSum - (decoded.estimatedCostUsd ?? 0)) < 1e-12)
        let dec02Day = try #require(decoded.dailyUsage.first { $0.date == "2026-12-02" })
        #expect((dec02Day.models.first { $0.model == "claude-sonnet-4-5" }?.estimatedCostUsd ?? 0) > 0)

        let repricedWithRaw = ClaudeHistoryReader.applyingPricing(to: decoded)
        #expect(abs((repricedWithRaw.estimatedCostUsd ?? 0) - (decoded.estimatedCostUsd ?? 0)) < 1e-12)
        #expect(repricedWithRaw.dailyUsage == decoded.dailyUsage)

        let legacySummary = ClaudeArchiveSummary(
            version: decoded.version,
            lastComputedDate: decoded.lastComputedDate,
            activitySpan: decoded.activitySpan,
            tokenSpan: decoded.tokenSpan,
            totalSessions: decoded.totalSessions,
            totalMessages: decoded.totalMessages,
            totalTokensIncludingCache: decoded.totalTokensIncludingCache,
            nonCachedTokens: decoded.nonCachedTokens,
            cacheReadTokens: decoded.cacheReadTokens,
            cacheCreationTokens: decoded.cacheCreationTokens,
            models: decoded.models.map {
                ClaudeModelRow(
                    model: $0.model,
                    inputTokens: $0.inputTokens,
                    outputTokens: $0.outputTokens,
                    cacheReadInputTokens: $0.cacheReadInputTokens,
                    cacheCreationInputTokens: $0.cacheCreationInputTokens
                )
            },
            dailyNonCachedTokens: decoded.dailyNonCachedTokens,
            dailyUsage: decoded.dailyUsage,
            dailyActivity: decoded.dailyActivity,
            hourCounts: decoded.hourCounts,
            rawModelAllocations: nil
        )
        let repricedLegacy = ClaudeHistoryReader.applyingPricing(to: legacySummary)
        #expect(abs((repricedLegacy.estimatedCostUsd ?? 0) - (decoded.estimatedCostUsd ?? 0)) < 1e-12)
        let legacyDayCostSum = repricedLegacy.dailyUsage.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        #expect(abs(legacyDayCostSum - (repricedLegacy.estimatedCostUsd ?? 0)) < 1e-12)
    }

    @Test("F15 C: Claude allocationAlgorithmVersion mismatch or missing rawModelAllocations recomputes and clears fetchedAt + stamp in SnapshotCacheStore")
    func f15ClaudeAllocationVersionAndRawAllocationsCacheMigration() throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        #expect(ClaudeHistoryReader.allocationAlgorithmVersion >= 2)

        let jsonData = try FixtureLoader.loadData("claude-stats-cache.json")
        let decoded = try ClaudeHistoryReader.decode(jsonData: jsonData)
        let staleTime = Date(timeIntervalSince1970: 1_796_515_200)

        let staleVersionStore = SnapshotCacheStore(fileURL: dir.appendingPathComponent("claude-ver.json"))
        let staleClaudeSummary = ClaudeArchiveSummary(
            version: decoded.version,
            lastComputedDate: decoded.lastComputedDate,
            activitySpan: decoded.activitySpan,
            tokenSpan: decoded.tokenSpan,
            totalSessions: decoded.totalSessions,
            totalMessages: decoded.totalMessages,
            totalTokensIncludingCache: decoded.totalTokensIncludingCache,
            nonCachedTokens: decoded.nonCachedTokens,
            cacheReadTokens: decoded.cacheReadTokens,
            cacheCreationTokens: decoded.cacheCreationTokens,
            models: decoded.models,
            dailyNonCachedTokens: decoded.dailyNonCachedTokens,
            dailyUsage: decoded.dailyUsage,
            dailyActivity: decoded.dailyActivity,
            hourCounts: decoded.hourCounts,
            estimatedCostUsd: 1.0,
            unpricedTokens: 999,
            rawModelAllocations: decoded.rawModelAllocations
        )
        let cacheV1 = AppSnapshotCache(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            savedAt: staleTime,
            ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
            agyAccounts: SourceFetchState(staleAfterSeconds: 600),
            ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
            claudeHistory: SourceFetchState(value: staleClaudeSummary, fetchedAt: staleTime, staleAfterSeconds: 1800),
            historyFileStamps: ["claudeHistory": HistoryFileStamp(path: nil, modificationDate: staleTime)],
            claudeAllocationVersion: 1,
            claudePriceCatalogVersion: ModelPriceCatalog.version
        )
        try staleVersionStore.save(cacheV1)
        let migrated1 = try #require(staleVersionStore.load())
        #expect(migrated1.claudeAllocationVersion == ClaudeHistoryReader.allocationAlgorithmVersion)
        #expect(migrated1.claudePriceCatalogVersion == ModelPriceCatalog.version)
        #expect(migrated1.claudeHistory.fetchedAt == nil)
        #expect(migrated1.historyFileStamps["claudeHistory"] == nil)
        #expect(abs((migrated1.claudeHistory.value?.estimatedCostUsd ?? 0) - (decoded.estimatedCostUsd ?? 0)) < 1e-6)
        #expect(migrated1.claudeHistory.value?.unpricedTokens == 0)

        let missingRawStore = SnapshotCacheStore(fileURL: dir.appendingPathComponent("claude-noraw.json"))
        let missingRawSummary = ClaudeArchiveSummary(
            version: decoded.version,
            lastComputedDate: decoded.lastComputedDate,
            activitySpan: decoded.activitySpan,
            tokenSpan: decoded.tokenSpan,
            totalSessions: decoded.totalSessions,
            totalMessages: decoded.totalMessages,
            totalTokensIncludingCache: decoded.totalTokensIncludingCache,
            nonCachedTokens: decoded.nonCachedTokens,
            cacheReadTokens: decoded.cacheReadTokens,
            cacheCreationTokens: decoded.cacheCreationTokens,
            models: decoded.models,
            dailyNonCachedTokens: decoded.dailyNonCachedTokens,
            dailyUsage: decoded.dailyUsage,
            dailyActivity: decoded.dailyActivity,
            hourCounts: decoded.hourCounts,
            estimatedCostUsd: 2.0,
            rawModelAllocations: nil
        )
        let cacheNoRaw = AppSnapshotCache(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            savedAt: staleTime,
            ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
            agyAccounts: SourceFetchState(staleAfterSeconds: 600),
            ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
            claudeHistory: SourceFetchState(value: missingRawSummary, fetchedAt: staleTime, staleAfterSeconds: 1800),
            historyFileStamps: ["claudeHistory": HistoryFileStamp(path: nil, modificationDate: staleTime)],
            claudeAllocationVersion: ClaudeHistoryReader.allocationAlgorithmVersion,
            claudePriceCatalogVersion: ModelPriceCatalog.version
        )
        try missingRawStore.save(cacheNoRaw)
        let migrated2 = try #require(missingRawStore.load())
        #expect(migrated2.claudeHistory.fetchedAt == nil)
        #expect(migrated2.historyFileStamps["claudeHistory"] == nil)
        #expect(abs((migrated2.claudeHistory.value?.estimatedCostUsd ?? 0) - (decoded.estimatedCostUsd ?? 0)) < 1e-6)
    }

    @Test("agy conversation summaries merge extra accounts and count a shared conversation id once")
    func agyHistoryMergesExtraAccounts() throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }
        let schema = """
        CREATE TABLE conversation_summaries (
            conversation_id TEXT PRIMARY KEY,
            step_count INTEGER NOT NULL DEFAULT 0,
            last_modified_time TEXT NOT NULL,
            parent_conversation_id TEXT NOT NULL DEFAULT '',
            workspace_uris TEXT NOT NULL DEFAULT '[]'
        );
        """

        let primaryDir = home.appendingPathComponent(".gemini/antigravity-cli")
        try FileManager.default.createDirectory(at: primaryDir, withIntermediateDirectories: true)
        let primaryDB = primaryDir.appendingPathComponent("conversation_summaries.db").path
        try executeSQL(primaryDB, statements: [
            schema,
            "INSERT INTO conversation_summaries VALUES ('p1', 10, '2026-11-23T10:00:00Z', '', '[\"file:///Users/demo/Quota\"]');",
            "INSERT INTO conversation_summaries VALUES ('shared', 5, '2026-11-24T10:00:00Z', '', '[\"file:///Users/demo/Quota\"]');"
        ])

        let accountsDir = home.appendingPathComponent(".agy-accounts/accounts")
        let workDir = accountsDir.appendingPathComponent("work/home/.gemini/antigravity-cli")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        try executeSQL(workDir.appendingPathComponent("conversation_summaries.db").path, statements: [
            schema,
            "INSERT INTO conversation_summaries VALUES ('w1', 7, '2026-11-25T10:00:00Z', '', '[\"file:///Users/demo/Side\"]');",
            "INSERT INTO conversation_summaries VALUES ('w2', 2, '2026-11-25T11:00:00Z', 'w1', '[]');",
            "INSERT INTO conversation_summaries VALUES ('shared', 5, '2026-11-24T10:00:00Z', '', '[\"file:///Users/demo/Quota\"]');"
        ])
        try FileManager.default.createDirectory(
            at: accountsDir.appendingPathComponent("empty/home/.gemini/antigravity-cli"),
            withIntermediateDirectories: true
        )

        let reader = AgyHistoryReader(homeDirectory: home.path)
        #expect(reader.resolvedDatabasePaths.count == 3)
        let summary = try reader.readSummary()
        #expect(summary.totalConversations == 4)
        #expect(summary.topLevelConversations == 3)
        #expect(summary.subagentConversations == 1)
        #expect(summary.totalSteps == 24)
        #expect(summary.span == DateSpan(start: "2026-11-23", end: "2026-11-25"))
        let quotaWorkspace = try #require(summary.workspaces.first { $0.workspaceName == "Quota" })
        #expect(quotaWorkspace.conversationCount == 2)
        #expect(summary.workspaces.contains { $0.workspaceName == "Side" })

        let stamp = reader.historyFileStamp()
        #expect(stamp.path == HistoryFileStamp.pathDigest(for: "empty,work"))
        #expect(stamp.path != "empty,work")
        #expect(stamp.modificationDate != nil)

        let primaryOnly = try AgyHistoryReader(databasePath: primaryDB).readSummary()
        #expect(primaryOnly.totalConversations == 2)
        #expect(AgyHistoryReader(databasePath: primaryDB).historyFileStamp().path == nil)

        try FileManager.default.removeItem(atPath: primaryDB)
        let extraOnly = try reader.readSummary()
        #expect(extraOnly.totalConversations == 3)

        try FileManager.default.removeItem(at: accountsDir)
        #expect(throws: SourceError.fileMissing) {
            _ = try reader.readSummary()
        }
    }

    @Test("agy summary databases symlinked outside antigravity-cli are rejected before SQLite opens them")
    func agySummarySymlinksAreRejected() throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }
        let outsideDir = home.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        let outsideDB = outsideDir.appendingPathComponent("conversation_summaries.db")
        try executeSQL(outsideDB.path, statements: [
            """
            CREATE TABLE conversation_summaries (
                conversation_id TEXT PRIMARY KEY,
                step_count INTEGER NOT NULL DEFAULT 0,
                last_modified_time TEXT NOT NULL,
                parent_conversation_id TEXT NOT NULL DEFAULT ''
            );
            """,
            "INSERT INTO conversation_summaries VALUES ('outside', 9, '2026-11-23T10:00:00Z', '');"
        ])
        let reader = AgyHistoryReader(homeDirectory: home.path)

        let workDir = home.appendingPathComponent(".agy-accounts/accounts/work/home/.gemini/antigravity-cli")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        let workLink = workDir.appendingPathComponent("conversation_summaries.db")
        try FileManager.default.createSymbolicLink(at: workLink, withDestinationURL: outsideDB)
        #expect(throws: SourceError.databaseOpenFailed(summary: "symlink or non-regular file rejected")) {
            _ = try reader.readSummary()
        }
        try FileManager.default.removeItem(at: workLink)

        let primaryDir = home.appendingPathComponent(".gemini/antigravity-cli")
        try FileManager.default.createDirectory(at: primaryDir, withIntermediateDirectories: true)
        let primaryDB = primaryDir.appendingPathComponent("conversation_summaries.db")
        try FileManager.default.createSymbolicLink(at: primaryDB, withDestinationURL: outsideDB)
        #expect(throws: SourceError.databaseOpenFailed(summary: "symlink or non-regular file rejected")) {
            _ = try reader.readSummary()
        }
        try FileManager.default.removeItem(at: primaryDB)

        try FileManager.default.copyItem(at: outsideDB, to: primaryDB)
        #expect(try reader.readSummary().totalConversations == 1)
        try FileManager.default.createSymbolicLink(
            at: primaryDir.appendingPathComponent("conversation_summaries.db-wal"),
            withDestinationURL: outsideDir.appendingPathComponent("outside.db-wal")
        )
        #expect(throws: SourceError.databaseOpenFailed(summary: "symlink sidecar rejected")) {
            _ = try reader.readSummary()
        }
    }

    @Test("HistoryFileStamp hashes raw paths and strips legacy raw paths on cache load")
    func historyFileStampHashesPaths() throws {
        let rawPath = "/Users/alice/.codex/state_5.sqlite"
        let modDate = Date(timeIntervalSince1970: 1_796_515_200)
        let stamp1 = HistoryFileStamp(path: rawPath, modificationDate: modDate)
        let stamp2 = HistoryFileStamp(path: rawPath, modificationDate: modDate)
        let otherStamp = HistoryFileStamp(path: "/Users/alice/.codex/state_6.sqlite", modificationDate: modDate)

        #expect(stamp1 == stamp2)
        #expect(stamp1 != otherStamp)
        #expect(stamp1.path == HistoryFileStamp.pathDigest(for: rawPath))

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encodedText = String(decoding: try encoder.encode(stamp1), as: UTF8.self)
        #expect(!encodedText.contains("/Users/"))
        #expect(!encodedText.contains("alice"))
        #expect(!encodedText.contains("state_5.sqlite"))
        #expect(!encodedText.contains(rawPath))

        let legacyJSON = #"{"path":"/Users/alice/.codex/state_5.sqlite","modificationDate":"2026-12-06T00:00:00Z"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let legacyDecoded = try decoder.decode(HistoryFileStamp.self, from: Data(legacyJSON.utf8))
        #expect(legacyDecoded != stamp1)

        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cacheURL = dir.appendingPathComponent("legacy-stamp-snapshot.json")
        let cachePayload = """
        {
          "schemaVersion": \(AppSnapshotCache.currentSchemaVersion),
          "savedAt": "2026-12-06T00:00:00Z",
          "ocxAccounts": { "isRefreshing": false, "staleAfterSeconds": 240 },
          "agyAccounts": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsageToday": { "isRefreshing": false, "staleAfterSeconds": 300 },
          "ocxUsage7d": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsage30d": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsageAll": { "isRefreshing": false, "staleAfterSeconds": 1200 },
          "codexHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "codexTokenHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "claudeHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "agyHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "agyTokenHistory": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "cursorHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "historyFileStamps": {
            "codexHistory": { "path": "\(rawPath)", "modificationDate": "2026-12-06T00:00:00Z" }
          },
          "agyTokenFileCache": {},
          "agyTokenReaderVersion": \(AgyTokenHistoryReader.currentReaderVersion)
        }
        """
        try Data(cachePayload.utf8).write(to: cacheURL)
        let store = SnapshotCacheStore(fileURL: cacheURL)
        let loaded = try #require(store.load())
        #expect(loaded.historyFileStamps["codexHistory"]?.path == nil)
        #expect(loaded.historyFileStamps["codexHistory"] != stamp1)

        let subSecondDate = Date(timeIntervalSince1970: 1_796_515_200.345678)
        let subSecondStamp = HistoryFileStamp(path: rawPath, modificationDate: subSecondDate)
        let subSecondCacheURL = dir.appendingPathComponent("subsecond-stamp.json")
        let subSecondStore = SnapshotCacheStore(fileURL: subSecondCacheURL)
        try subSecondStore.save(
            AppSnapshotCache(
                savedAt: Date(),
                ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
                agyAccounts: SourceFetchState(staleAfterSeconds: 600),
                ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
                historyFileStamps: ["codexHistory": subSecondStamp]
            )
        )
        let reloadedSubSecond = try #require(subSecondStore.load())
        #expect(reloadedSubSecond.historyFileStamps["codexHistory"] == subSecondStamp)
        #expect(reloadedSubSecond.historyFileStamps["codexHistory"]?.modificationDate == subSecondDate)
    }

    @Test("ReadOnlySQLite rejects symlink, FIFO, and directory sidecars across -wal, -shm, and -journal and keeps nested read locks")
    func readOnlySQLiteSidecarTypesAndNestedReads() throws {
        let root = try createTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let outsideDir = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        let outsideTarget = outsideDir.appendingPathComponent("sidecar.bin")
        try Data([1, 2, 3]).write(to: outsideTarget)

        let dbDir = root.appendingPathComponent("db", isDirectory: true)
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let dbPath = dbDir.appendingPathComponent("main.sqlite").path
        try executeSQL(dbPath, statements: [
            "CREATE TABLE items (id INTEGER PRIMARY KEY, val TEXT);",
            "INSERT INTO items VALUES (1, 'ok');"
        ])

        let nestedValues = try ReadOnlySQLite.withConnection(atPath: dbPath, expectedContainmentDirectory: dbDir.path) { outerDB in
            let outerRows = try outerDB.queryRows("SELECT val FROM items") { $0.text(at: 0) ?? "" }
            let innerRows = try ReadOnlySQLite.withConnection(atPath: dbPath, expectedContainmentDirectory: dbDir.path) { innerDB in
                try innerDB.queryRows("SELECT val FROM items") { $0.text(at: 0) ?? "" }
            }
            let afterInnerRows = try outerDB.queryRows("SELECT val FROM items") { $0.text(at: 0) ?? "" }
            return outerRows + innerRows + afterInnerRows
        }
        #expect(nestedValues == ["ok", "ok", "ok"])

        let replacementDir = root.appendingPathComponent("db-replacement", isDirectory: true)
        try FileManager.default.createDirectory(at: replacementDir, withIntermediateDirectories: true)
        let replacementDBPath = replacementDir.appendingPathComponent("main.sqlite").path
        try executeSQL(replacementDBPath, statements: [
            "CREATE TABLE items (id INTEGER PRIMARY KEY, val TEXT);",
            "INSERT INTO items VALUES (1, 'swapped');"
        ])
        let oldDir = root.appendingPathComponent("db-old", isDirectory: true)
        #expect(throws: SourceError.databaseOpenFailed(summary: "database swapped during open")) {
            _ = try ReadOnlySQLite.withConnection(atPath: dbPath, expectedContainmentDirectory: dbDir.path) { db in
                let val = try db.queryRows("SELECT val FROM items") { $0.text(at: 0) ?? "" }
                try FileManager.default.moveItem(at: dbDir, to: oldDir)
                try FileManager.default.moveItem(at: replacementDir, to: dbDir)
                return val
            }
        }
        try? FileManager.default.removeItem(at: dbDir)
        try FileManager.default.moveItem(at: oldDir, to: dbDir)

        for suffix in ["-wal", "-shm", "-journal"] {
            let sidecarURL = URL(fileURLWithPath: dbPath + suffix)
            try FileManager.default.createSymbolicLink(at: sidecarURL, withDestinationURL: outsideTarget)
            #expect(throws: SourceError.databaseOpenFailed(summary: "symlink sidecar rejected")) {
                _ = try ReadOnlySQLite.withConnection(atPath: dbPath, expectedContainmentDirectory: dbDir.path) { db in
                    try db.queryScalarInt64("SELECT COUNT(*) FROM items")
                }
            }
            try FileManager.default.removeItem(at: sidecarURL)

            let fifoRC = sidecarURL.withUnsafeFileSystemRepresentation { ptr in
                ptr.map { mkfifo($0, 0o600) } ?? -1
            }
            #expect(fifoRC == 0)
            #expect(throws: SourceError.databaseOpenFailed(summary: "non-regular sidecar rejected")) {
                _ = try ReadOnlySQLite.withConnection(atPath: dbPath, expectedContainmentDirectory: dbDir.path) { db in
                    try db.queryScalarInt64("SELECT COUNT(*) FROM items")
                }
            }
            try FileManager.default.removeItem(at: sidecarURL)

            try FileManager.default.createDirectory(at: sidecarURL, withIntermediateDirectories: true)
            #expect(throws: SourceError.databaseOpenFailed(summary: "non-regular sidecar rejected")) {
                _ = try ReadOnlySQLite.withConnection(atPath: dbPath, expectedContainmentDirectory: dbDir.path) { db in
                    try db.queryScalarInt64("SELECT COUNT(*) FROM items")
                }
            }
            try FileManager.default.removeItem(at: sidecarURL)
        }
    }

    @Test("ClaudeHistoryReader supports symlinked trusted root while rejecting symlinks and non-regular files underneath")
    func claudeHistoryRejectsSymlinksAndNonRegularFiles() throws {
        let root = try createTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let outsideDir = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        let outsideFile = outsideDir.appendingPathComponent("stats-cache.json")
        let validData = try FixtureLoader.loadData("claude-stats-cache.json")
        try validData.write(to: outsideFile)

        let dotfilesClaude = root.appendingPathComponent("dotfiles/claude", isDirectory: true)
        try FileManager.default.createDirectory(at: dotfilesClaude, withIntermediateDirectories: true)
        let dotfilesStats = dotfilesClaude.appendingPathComponent("stats-cache.json")
        try validData.write(to: dotfilesStats)

        let home = root.appendingPathComponent("home", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let claudeDir = home.appendingPathComponent(".claude", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: claudeDir, withDestinationURL: dotfilesClaude)

        let homeReader = ClaudeHistoryReader(homeDirectory: home.path)
        #expect(homeReader.modificationDate() != nil)
        let symlinkRootSummary = try homeReader.readSummary()
        #expect(symlinkRootSummary.totalSessions == 5)
        #expect(symlinkRootSummary.nonCachedTokens == 12_500)

        try FileManager.default.removeItem(at: dotfilesStats)
        try FileManager.default.createSymbolicLink(at: dotfilesStats, withDestinationURL: outsideFile)
        #expect(homeReader.modificationDate() == nil)
        #expect(throws: SourceError.self) {
            _ = try homeReader.readSummary()
        }
        #expect(throws: SourceError.self) {
            _ = try ClaudeHistoryReader(filePath: claudeDir.appendingPathComponent("stats-cache.json").path).readSummary()
        }

        try FileManager.default.removeItem(at: dotfilesStats)
        let fifoRC = dotfilesStats.withUnsafeFileSystemRepresentation { ptr in
            ptr.map { mkfifo($0, 0o600) } ?? -1
        }
        #expect(fifoRC == 0)
        #expect(homeReader.modificationDate() == nil)
        #expect(throws: SourceError.self) {
            _ = try homeReader.readSummary()
        }
        try FileManager.default.removeItem(at: dotfilesStats)

        try FileManager.default.removeItem(at: claudeDir)
        try FileManager.default.createSymbolicLink(at: claudeDir, withDestinationURL: outsideFile)
        #expect(homeReader.modificationDate() == nil)
        #expect(throws: SourceError.self) {
            _ = try homeReader.readSummary()
        }
    }

    @Test("CodexHistoryReader, CodexRolloutReader, and ReadOnlySQLite support symlinked .codex root and reject symlinks or non-regular files underneath")
    func codexAndSQLiteRejectSymlinksAndNonRegularFiles() async throws {
        let root = try createTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let outsideDir = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        let outsideDB = outsideDir.appendingPathComponent("state_5.sqlite")
        try executeSQL(outsideDB.path, statements: [
            "CREATE TABLE threads (id TEXT PRIMARY KEY, rollout_path TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, tokens_used INTEGER NOT NULL DEFAULT 0, model TEXT);",
            "INSERT INTO threads VALUES ('t1', '', 1700000000, 1700000100, 1234, 'gpt-5');"
        ])
        let outsideRollout = outsideDir.appendingPathComponent("secret.jsonl")
        try """
        {"timestamp":"2026-02-06T10:00:00Z","type":"turn_context","payload":{"model":"gpt-5.6-sol"}}
        {"timestamp":"2026-02-06T10:01:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":50,"cached_input_tokens":0,"output_tokens":10,"reasoning_output_tokens":0,"total_tokens":60},"last_token_usage":{"input_tokens":50,"cached_input_tokens":0,"output_tokens":10,"reasoning_output_tokens":0,"total_tokens":60}}}}
        """.write(to: outsideRollout, atomically: true, encoding: .utf8)

        let dotfilesCodex = root.appendingPathComponent("dotfiles/codex", isDirectory: true)
        let dotfilesSessions = dotfilesCodex.appendingPathComponent("sessions/2026/02/06", isDirectory: true)
        try FileManager.default.createDirectory(at: dotfilesSessions, withIntermediateDirectories: true)
        let dotfilesRollout = dotfilesSessions.appendingPathComponent("r1.jsonl")
        try FileManager.default.copyItem(at: outsideRollout, to: dotfilesRollout)

        let home = root.appendingPathComponent("home", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let codexDir = home.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: codexDir, withDestinationURL: dotfilesCodex)

        let dotfilesDB = dotfilesCodex.appendingPathComponent("state_5.sqlite")
        try executeSQL(dotfilesDB.path, statements: [
            "CREATE TABLE threads (id TEXT PRIMARY KEY, rollout_path TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, tokens_used INTEGER NOT NULL DEFAULT 0, model TEXT);",
            "INSERT INTO threads VALUES ('t1', '\(codexDir.appendingPathComponent("sessions/2026/02/06/r1.jsonl").path)', 1700000000, 1700000100, 1234, 'gpt-5.6-sol');"
        ])

        let cutoff = Date(timeIntervalSince1970: 1_800_000_000)
        let codexReader = CodexHistoryReader(homeDirectory: home.path, timeZone: TimeZone(secondsFromGMT: 0)!)
        let rolloutReader = CodexRolloutReader(homeDirectory: home.path, timeZone: TimeZone(secondsFromGMT: 0)!)

        #expect(codexReader.modificationDate() != nil)
        let dotfileSummary = try codexReader.readSummary(cutoffDate: cutoff)
        #expect(dotfileSummary.threadCount == 1)
        #expect(dotfileSummary.cumulativeTokensUsed == 1234)
        let dotfileRollout = try await rolloutReader.scan(cutoffDate: cutoff)
        #expect(dotfileRollout.summary.resolvedFileCount == 1)
        #expect(dotfileRollout.summary.totals.requests == 1)

        try FileManager.default.removeItem(at: dotfilesRollout)
        try FileManager.default.createSymbolicLink(at: dotfilesRollout, withDestinationURL: outsideRollout)
        let symlinkRolloutScan = try await rolloutReader.scan(cutoffDate: cutoff)
        #expect(symlinkRolloutScan.summary.resolvedFileCount == 0)
        #expect(symlinkRolloutScan.summary.totals.requests == 0)

        let subdirSessions = dotfilesCodex.appendingPathComponent("sessions")
        try FileManager.default.removeItem(at: subdirSessions)
        try FileManager.default.createSymbolicLink(at: subdirSessions, withDestinationURL: outsideDir)
        let symlinkSubdirScan = try await rolloutReader.scan(cutoffDate: cutoff)
        #expect(symlinkSubdirScan.summary.resolvedFileCount == 0)
        #expect(symlinkSubdirScan.summary.totals.requests == 0)

        try FileManager.default.removeItem(at: dotfilesDB)
        try FileManager.default.createSymbolicLink(at: dotfilesDB, withDestinationURL: outsideDB)
        #expect(codexReader.modificationDate() == nil)
        #expect(throws: SourceError.self) {
            _ = try codexReader.readSummary(cutoffDate: cutoff)
        }
        await #expect(throws: SourceError.self) {
            _ = try await rolloutReader.scan(cutoffDate: cutoff)
        }
        #expect(throws: SourceError.self) {
            _ = try ReadOnlySQLite.withConnection(atPath: dotfilesDB.path) { db in
                try db.tableExists("threads")
            }
        }
        #expect(throws: SourceError.self) {
            _ = try CodexHistoryReader(databasePath: dotfilesDB.path).readSummary(cutoffDate: cutoff)
        }

        try FileManager.default.removeItem(at: dotfilesDB)
        let fifoRC = dotfilesDB.withUnsafeFileSystemRepresentation { ptr in
            ptr.map { mkfifo($0, 0o600) } ?? -1
        }
        #expect(fifoRC == 0)
        #expect(throws: SourceError.self) {
            _ = try codexReader.readSummary(cutoffDate: cutoff)
        }
    }

    @Test("CursorHistoryReader supports symlinked trusted roots while rejecting symlinks and non-regular files underneath")
    func cursorHistoryRejectsSymlinksAndNonRegularFiles() throws {
        let root = try createTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let outsideDir = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        let outsideState = outsideDir.appendingPathComponent("state.vscdb")
        let outsideTracking = outsideDir.appendingPathComponent("ai-code-tracking.db")
        try executeSQL(outsideState.path, statements: [
            "CREATE TABLE cursorDiskKV (key TEXT UNIQUE, value BLOB);",
            "INSERT INTO cursorDiskKV VALUES ('composerData:1', X'01');"
        ])
        try executeSQL(outsideTracking.path, statements: [
            "CREATE TABLE ai_code_hashes (hash TEXT PRIMARY KEY);",
            "INSERT INTO ai_code_hashes VALUES ('h1');"
        ])

        let dotfilesCursorSupport = root.appendingPathComponent("dotfiles/cursor-support", isDirectory: true)
        let dotfilesGlobalStorage = dotfilesCursorSupport.appendingPathComponent("User/globalStorage", isDirectory: true)
        try FileManager.default.createDirectory(at: dotfilesGlobalStorage, withIntermediateDirectories: true)
        let dotfilesState = dotfilesGlobalStorage.appendingPathComponent("state.vscdb")
        try FileManager.default.copyItem(at: outsideState, to: dotfilesState)

        let dotfilesDotCursor = root.appendingPathComponent("dotfiles/dot-cursor", isDirectory: true)
        let dotfilesTrackingDir = dotfilesDotCursor.appendingPathComponent("ai-tracking", isDirectory: true)
        try FileManager.default.createDirectory(at: dotfilesTrackingDir, withIntermediateDirectories: true)
        let dotfilesTracking = dotfilesTrackingDir.appendingPathComponent("ai-code-tracking.db")
        try FileManager.default.copyItem(at: outsideTracking, to: dotfilesTracking)

        let home = root.appendingPathComponent("home", isDirectory: true)
        let appSupport = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: appSupport.appendingPathComponent("Cursor"),
            withDestinationURL: dotfilesCursorSupport
        )
        try FileManager.default.createSymbolicLink(
            at: home.appendingPathComponent(".cursor"),
            withDestinationURL: dotfilesDotCursor
        )

        let reader = CursorHistoryReader(homeDirectory: home.path)
        let symlinkRootSummary = try reader.readSummary()
        #expect(symlinkRootSummary.hasLocalDatabase == true)
        #expect(symlinkRootSummary.composerRecordCount == 1)
        #expect(symlinkRootSummary.trackingRowCount == 1)

        try FileManager.default.removeItem(at: dotfilesState)
        try FileManager.default.createSymbolicLink(at: dotfilesState, withDestinationURL: outsideState)
        #expect(throws: SourceError.self) {
            _ = try reader.readSummary()
        }
        try FileManager.default.removeItem(at: dotfilesState)
        try FileManager.default.copyItem(at: outsideState, to: dotfilesState)

        try FileManager.default.removeItem(at: dotfilesTracking)
        try FileManager.default.createSymbolicLink(at: dotfilesTracking, withDestinationURL: outsideTracking)
        #expect(throws: SourceError.self) {
            _ = try reader.readSummary()
        }
        try FileManager.default.removeItem(at: dotfilesTracking)

        let fifoRC = dotfilesTracking.withUnsafeFileSystemRepresentation { ptr in
            ptr.map { mkfifo($0, 0o600) } ?? -1
        }
        #expect(fifoRC == 0)
        #expect(throws: SourceError.self) {
            _ = try reader.readSummary()
        }
        try FileManager.default.removeItem(at: dotfilesTracking)

        try FileManager.default.removeItem(at: dotfilesTrackingDir)
        try FileManager.default.createSymbolicLink(at: dotfilesTrackingDir, withDestinationURL: outsideDir)
        #expect(throws: SourceError.self) {
            _ = try reader.readSummary()
        }
    }

    @Test("CodexHistoryReader.computeCutoffDate picks earliest valid date when days are unsorted or lead with invalid entry")
    func codexCutoffUsesEarliestValidDay() throws {
        let utc = TimeZone(identifier: "UTC")!
        let emptySummary = UsageSummary(
            requests: 0,
            measuredRequests: 0,
            unreportedRequests: 0,
            inputTokens: 0,
            outputTokens: 0,
            cachedInputTokens: 0,
            cacheCreationInputTokens: 0,
            reasoningOutputTokens: 0,
            totalTokens: 0,
            coverageRatio: 0
        )
        let generatedAt = Date(timeIntervalSince1970: 1_800_000_000)

        let unsortedReport = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: generatedAt,
            snapshotWindowStart: Date(timeIntervalSince1970: 1_780_963_200),
            summary: emptySummary,
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "not-a-date", requests: 1, measuredRequests: 1, totalTokens: 10),
                UsageDayPoint(date: "2026-06-15", requests: 1, measuredRequests: 1, totalTokens: 10),
                UsageDayPoint(date: "2026-06-05", requests: 1, measuredRequests: 1, totalTokens: 10),
                UsageDayPoint(date: "2026-06-10", requests: 1, measuredRequests: 1, totalTokens: 10)
            ],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let expectedJune5 = try #require(TimestampNormalizer.startOfDay(dateString: "2026-06-05", timeZone: utc))
        let computed = CodexHistoryReader.computeCutoffDate(
            ocxAll: unsortedReport,
            fallbackWindowStart: nil,
            timeZone: utc
        )
        #expect(computed == expectedJune5)

        let windowFallback = Date(timeIntervalSince1970: 1_779_000_000)
        let invalidDaysOnly = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: generatedAt,
            snapshotWindowStart: windowFallback,
            summary: emptySummary,
            truncation: UsageTruncationFlags(),
            days: [UsageDayPoint(date: "bad-date", requests: 1, measuredRequests: 1, totalTokens: 10)],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        #expect(
            CodexHistoryReader.computeCutoffDate(
                ocxAll: invalidDaysOnly,
                fallbackWindowStart: nil,
                timeZone: utc
            ) == windowFallback
        )
    }
}

extension HistoryReadersTests {
    @Test func legacyAgySummariesAreSupplementalAndDeduplicated() throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }
        func create(_ folder: String, _ rows: [String]) throws {
            let dir = home.appendingPathComponent(".gemini/\(folder)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try executeSQL(dir.appendingPathComponent("conversation_summaries.db").path, statements: [
                "CREATE TABLE conversation_summaries(conversation_id TEXT PRIMARY KEY, step_count INTEGER, last_modified_time TEXT)"
            ] + rows.map { "INSERT INTO conversation_summaries VALUES (\($0), '2026-06-03T12:00:00Z')" })
        }
        try create("antigravity", ["'shared', 11", "'old', 5"])
        let reader = AgyHistoryReader(homeDirectory: home.path)
        #expect(reader.isRootInstalled)
        #expect(try reader.readSummary().totalSteps == 16)
        let old = reader.historyFileStamp()
        try create("antigravity-cli", ["'shared', 12", "'new', 9"])
        #expect(reader.historyFileStamp() != old)
        let combined = try reader.readSummary()
        #expect(combined.totalSteps == 26)
        #expect(combined.totalConversations == 3)
        #expect(combined.topLevelConversations == 3)
        let bad = home.appendingPathComponent(".gemini/antigravity-backup")
        try FileManager.default.createDirectory(at: bad, withIntermediateDirectories: true)
        try Data("invalid".utf8).write(to: bad.appendingPathComponent("conversation_summaries.db"))
        #expect(try reader.readSummary().totalSteps == 26)
    }

    @Test func cursorOnlyCountsComposerDates() throws {
        let root = try createTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let db = root.appendingPathComponent("state.vscdb").path
        try executeSQL(db, statements: [
            "CREATE TABLE cursorDiskKV (key TEXT UNIQUE, value BLOB)",
            #"INSERT INTO cursorDiskKV VALUES ('composerData:1','{"createdAt":1780000000000,"title":"discard"}')"#,
            #"INSERT INTO cursorDiskKV VALUES ('composerData:2','{"createdAt":1780000000000}')"#,
            #"INSERT INTO cursorDiskKV VALUES ('composerData:3','{"createdAt":1}')"#,
            #"INSERT INTO cursorDiskKV VALUES ('composerData:4','bad')"#,
            #"INSERT INTO cursorDiskKV VALUES ('other:1','{"createdAt":1780000000000}')"#
        ])
        let reader = CursorHistoryReader(stateVscdbPath: db, aiTrackingDbPath: root.appendingPathComponent("none").path)
        let archive = try reader.readSummary()
        #expect(archive.composerRecordCount == 4)
        #expect(archive.composerCreations == [TimestampNormalizer.dayString(from: Date(timeIntervalSince1970: 1_780_000_000)): 2])
        let text = String(decoding: try JSONEncoder().encode(archive), as: UTF8.self)
        #expect(!text.contains("discard"))
    }

    @Test func localAndHostedQwenCallsKeepOneModelAndOnlyHostedCost() async throws {
        let root = try createTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let open = root.appendingPathComponent(".local/share/opencode")
        let pi = root.appendingPathComponent(".pi/agent/sessions/project")
        for path in [open, pi] { try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true) }
        let providers = ["ollama", "alibaba", "opencode-free", "mimo-free"]
        try executeSQL(open.appendingPathComponent("opencode.db").path, statements: [
            "CREATE TABLE message(time_created INTEGER, data TEXT)"
        ] + providers.map { provider in
            """
            INSERT INTO message VALUES (1797940800000, '{"role":"assistant","modelID":"qwen4-35b-a3b","providerID":"\(provider)","tokens":{"input":1000000,"output":0}}')
            """
        })
        let messages = providers.map { provider in
            """
            {"type":"message","id":"\(provider)","timestamp":"2026-12-22T12:00:00Z","message":{"role":"assistant","model":"qwen4-35b-a3b","provider":"\(provider)","usage":{"input":1000000,"output":0}}}
            """
        }
        try Data(messages.joined(separator: "\n").utf8).write(to: pi.appendingPathComponent("session.jsonl"))
        let history = await ClientUsageReader(homeDirectory: root.path).read(timeZone: .gmt)
        for source in [DataSourceKind.openCode, .pi] {
            let ledger = try #require(history.ledgers[source])
            #expect(ledger.records.count == 1)
            let row = try #require(ledger.records.first)
            #expect(row.key.model == "qwen4-35b-a3b")
            #expect(row.value.requests == 4 && row.value.total == 4_000_000)
            #expect(row.value.cost == 0.06 && row.value.unpriced == 1_000_000)
        }
    }

    @Test func openCodeAndCCSwitchReadMeteringOnlyAndNormalizeCaches() async throws {
        let root = try createTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let open = root.appendingPathComponent(".local/share/opencode")
        let cc = root.appendingPathComponent(".cc-switch")
        for path in [open, cc] { try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true) }
        try executeSQL(open.appendingPathComponent("opencode.db").path, statements: [
            "CREATE TABLE message(time_created INTEGER, data TEXT)",
            #"INSERT INTO message VALUES (1780000000000, '{"role":"assistant","modelID":"gpt-5","providerID":"openai","tokens":{"input":8,"output":3,"cache":{"read":5,"write":1}}}')"#,
            #"INSERT INTO message VALUES (1780000000000, '{"role":"user","modelID":"other","tokens":{"input":9,"output":9}}')"#,
            "INSERT INTO message VALUES (1780000000000,'corrupt')"
        ])
        try executeSQL(cc.appendingPathComponent("cc-switch.db").path, statements: [
            """
            CREATE TABLE proxy_request_logs (
              created_at INTEGER, model TEXT, input_tokens INTEGER, output_tokens INTEGER, cache_read_tokens INTEGER,
              cache_creation_tokens INTEGER, app_type TEXT, status_code INTEGER, data_source TEXT, input_token_semantics INTEGER
            )
            """,
            "INSERT INTO proxy_request_logs VALUES (1780000000,'gpt-5',10,2,4,2,'codex',200,'proxy',1)",
            "INSERT INTO proxy_request_logs VALUES (1780000000,'gpt-5',10,2,4,2,'codex',200,'proxy',2)",
            "INSERT INTO proxy_request_logs VALUES (1780000000,'gpt-5',10,2,4,2,'codex',200,'proxy',0)",
            "INSERT INTO proxy_request_logs VALUES (1780000000,'gpt-5',10,2,4,2,'opencode',200,'proxy',2)",
            "INSERT INTO proxy_request_logs VALUES (1780000000,'gpt-5',10,2,4,2,'codex',200,'session',1)",
            "INSERT INTO proxy_request_logs VALUES (1780000000,'gpt-5',10,2,4,2,'codex',500,'proxy',1)"
        ])
        let reader = ClientUsageReader(homeDirectory: root.path)
        let history = await reader.read(timeZone: .gmt)
        func report(_ filter: OverviewSourceFilter) -> OverviewReport {
            OverviewReport.build(ocx: nil, agy: nil, range: .all, sourceFilter: filter, timeZone: .gmt, clientHistory: history)
        }
        #expect(report(.openCode).summary.totalTokens == 17)
        #expect(report(.ccSwitch).summary.totalTokens == 62)
        #expect(report(.ccSwitch).summary.requests == 4)
        #expect(report(.all).summary.totalTokens == 61)
        #expect(report(.all).summary.requests == 4)
        #expect(report(.all).summary.cacheReadTokens == 17)
        #expect(report(.all).summary.cacheWriteTokens == 7)
        #expect(report(.all).summary.outputTokens == 9)
        #expect(report(.all).days.count == 1)
        let disabled = await reader.read(timeZone: .gmt, disabled: [.openCode, .ccSwitch])
        #expect(!disabled.hasUsage)
    }
}
