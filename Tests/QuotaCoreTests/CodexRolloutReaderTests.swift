import Darwin
import Foundation
import SQLite3
import Testing
@testable import QuotaCore

@Suite("Codex Rollout Reader")
struct CodexRolloutReaderTests {
    private func createTempCodexHome() throws -> (home: URL, sessions: URL, archived: URL, dbPath: String) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("codex-rollout-test-\(UUID().uuidString)", isDirectory: true)
        let codexDir = base.appendingPathComponent(".codex", isDirectory: true)
        let sessions = codexDir.appendingPathComponent("sessions/2026/02/06", isDirectory: true)
        let archived = codexDir.appendingPathComponent("archived_sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archived, withIntermediateDirectories: true)
        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        return (base, sessions, archived, dbPath)
    }

    private struct ThreadRowInput {
        let id: String
        let rolloutPath: String
        let createdAt: Int64
        let updatedAt: Int64
        let model: String?
        let agentRole: String? = nil
        let threadSource: String? = "user"
    }

    private func writeThreadsDB(at dbPath: String, rows: [ThreadRowInput]) throws {
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "SQLiteTest", code: 1)
        }
        defer { sqlite3_close(db) }

        let createSQL = """
        CREATE TABLE threads (
            id TEXT PRIMARY KEY,
            rollout_path TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            tokens_used INTEGER NOT NULL DEFAULT 0,
            model TEXT,
            agent_role TEXT,
            thread_source TEXT
        );
        """
        guard sqlite3_exec(db, createSQL, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "SQLiteTest", code: 2)
        }

        let insertSQL = """
        INSERT INTO threads (id, rollout_path, created_at, updated_at, tokens_used, model, agent_role, thread_source)
        VALUES (?, ?, ?, ?, 999, ?, ?, ?);
        """
        for row in rows {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw NSError(domain: "SQLiteTest", code: 3)
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, row.id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            sqlite3_bind_text(stmt, 2, row.rolloutPath, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            sqlite3_bind_int64(stmt, 3, row.createdAt)
            sqlite3_bind_int64(stmt, 4, row.updatedAt)
            if let model = row.model {
                sqlite3_bind_text(stmt, 5, model, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 5)
            }
            if let role = row.agentRole {
                sqlite3_bind_text(stmt, 6, role, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 6)
            }
            if let ts = row.threadSource {
                sqlite3_bind_text(stmt, 7, ts, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 7)
            }
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw NSError(domain: "SQLiteTest", code: 4)
            }
        }
    }

    private func tokenLine(
        ts: String,
        total: (Int64, Int64, Int64, Int64, Int64)?,
        last: (Int64, Int64, Int64, Int64, Int64)
    ) -> String {
        let totalJSON: String
        if let t = total {
            totalJSON = "\"total_token_usage\":{\"input_tokens\":\(t.0),\"cached_input_tokens\":\(t.1),\"output_tokens\":\(t.2),\"reasoning_output_tokens\":\(t.3),\"total_tokens\":\(t.4)},"
        } else {
            totalJSON = ""
        }
        let lastJSON = "\"last_token_usage\":{\"input_tokens\":\(last.0),\"cached_input_tokens\":\(last.1),\"output_tokens\":\(last.2),\"reasoning_output_tokens\":\(last.3),\"total_tokens\":\(last.4)}"
        return "{\"timestamp\":\"\(ts)\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\(totalJSON)\(lastJSON)}}}"
    }

    @Test("Per-file 5-tuple dedup, compaction drop, nil/decreasing totals, model fallback, and straddling cutoff")
    func perFileDedupCompactionFallbackAndCutoff() async throws {
        let env = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: env.home) }

        let utc = TimeZone(identifier: "UTC")!
        let cutoff = ISO8601DateFormatter().date(from: "2026-07-25T00:00:00Z")!

        let rolloutURL = env.sessions.appendingPathComponent("rollout-a.jsonl")
        let lines = [
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"t-a\",\"forked_from_id\":null}}",
            "{\"timestamp\":\"2026-02-06T10:00:01Z\",\"type\":\"response_item\",\"payload\":{\"type\":\"message\",\"text\":\"contains \\\"token_count\\\" string\"}}",
            "{not-valid-json \"token_count\"",
            "{\"timestamp\":\"2026-02-06T10:00:02Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":null}}",
            tokenLine(ts: "2026-02-06T10:01:00Z", total: (100, 40, 20, 5, 120), last: (100, 40, 20, 5, 120)),
            tokenLine(ts: "2026-02-06T10:01:01Z", total: (100, 40, 20, 5, 120), last: (100, 40, 20, 5, 120)),
            tokenLine(ts: "2026-02-06T10:02:00Z", total: (200, 80, 30, 5, 230), last: (0, 0, 0, 0, 0)),
            tokenLine(ts: "2026-02-06T10:02:01Z", total: (200, 80, 30, 5, 230), last: (50, 10, 10, 0, 60)),
            "{\"timestamp\":\"2026-02-06T10:03:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.3-codex\"}}",
            tokenLine(ts: "2026-02-06T10:03:10Z", total: (90, 30, 10, 2, 100), last: (30, 10, 10, 2, 40)),
            tokenLine(ts: "2026-02-06T10:03:20Z", total: (100, 40, 20, 5, 120), last: (100, 40, 20, 5, 120)),
            tokenLine(ts: "2026-02-06T10:04:00Z", total: nil, last: (40, 15, 8, 1, 48)),
            tokenLine(ts: "2026-02-06T10:04:05Z", total: nil, last: (0, 0, 0, 0, 0)),
            tokenLine(ts: "2026-07-25T00:00:00Z", total: (999, 0, 999, 0, 1998), last: (999, 0, 999, 0, 1998))
        ]
        try lines.joined(separator: "\n").write(to: rolloutURL, atomically: true, encoding: .utf8)

        let unclassifiedURL = env.sessions.appendingPathComponent("rollout-unclassified.jsonl")
        let uLines = [
            "{\"timestamp\":\"2026-02-07T01:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"t-u\"}}",
            tokenLine(ts: "2026-02-07T01:01:00Z", total: (20, 5, 5, 0, 25), last: (20, 5, 5, 0, 25))
        ]
        try uLines.joined(separator: "\n").write(to: unclassifiedURL, atomically: true, encoding: .utf8)

        let postThreadURL = env.sessions.appendingPathComponent("rollout-post.jsonl")
        try tokenLine(ts: "2026-07-25T01:00:00Z", total: (500, 0, 500, 0, 1000), last: (500, 0, 500, 0, 1000))
            .write(to: postThreadURL, atomically: true, encoding: .utf8)

        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t-a", rolloutPath: rolloutURL.path, createdAt: 1_770_372_000, updatedAt: Int64(cutoff.timeIntervalSince1970) + 60, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-u", rolloutPath: unclassifiedURL.path, createdAt: 1_770_426_000, updatedAt: 1_770_426_100, model: nil),
            ThreadRowInput(id: "t-post", rolloutPath: postThreadURL.path, createdAt: Int64(cutoff.timeIntervalSince1970), updatedAt: Int64(cutoff.timeIntervalSince1970) + 10, model: "gpt-5.6-sol")
        ])

        let reader = CodexRolloutReader(
            homeDirectory: env.home.path,
            timeZone: utc,
            toolLocator: ToolLocator(zstdDirectories: [env.home.appendingPathComponent("empty-bin").path])
        )
        let res = try await reader.scan(cutoffDate: cutoff)
        let s = res.summary

        #expect(s.threadCount == 2)
        #expect(s.straddlingThreadCount == 1)
        #expect(s.skippedLineCount == 1)
        #expect(s.totals.requests == 4)
        #expect(s.totals.nonCachedInputTokens == 120)
        #expect(s.totals.cacheReadTokens == 70)
        #expect(s.totals.outputTokens == 43)
        #expect(s.totals.reasoningTokens == 8)

        let byModel = Dictionary(uniqueKeysWithValues: s.models.map { ($0.model, $0) })
        #expect(byModel["gpt-5.6-sol"]?.requests == 1)
        #expect(byModel["gpt-5.3-codex"]?.requests == 2)
        #expect(byModel[ModelCanonicalizer.unclassifiedID]?.requests == 1)
    }

    @Test("Cross-file ancestor forked_from_id chain dedup A->B->C and cycle guard")
    func ancestorForkChainDedup() async throws {
        let env = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: env.home) }

        let cutoff = ISO8601DateFormatter().date(from: "2026-07-25T00:00:00Z")!
        let urlA = env.sessions.appendingPathComponent("a.jsonl")
        let urlB = env.sessions.appendingPathComponent("b.jsonl")
        let urlC = env.sessions.appendingPathComponent("c.jsonl")

        let t1 = (Int64(100), Int64(20), Int64(10), Int64(2), Int64(110))
        let t2 = (Int64(200), Int64(50), Int64(20), Int64(3), Int64(220))
        let t3 = (Int64(300), Int64(80), Int64(30), Int64(4), Int64(330))
        let t4 = (Int64(400), Int64(100), Int64(40), Int64(5), Int64(440))

        try [
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"thread-A\"}}",
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-02-06T10:01:00Z", total: t1, last: (100, 20, 10, 2, 110)),
            tokenLine(ts: "2026-02-06T10:02:00Z", total: t2, last: (100, 30, 10, 1, 110))
        ].joined(separator: "\n").write(to: urlA, atomically: true, encoding: .utf8)

        try [
            "{\"timestamp\":\"2026-02-06T11:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"thread-B\",\"forked_from_id\":\"thread-A\"}}",
            "{\"timestamp\":\"2026-02-06T11:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-02-06T11:00:10Z", total: t1, last: (100, 20, 10, 2, 110)),
            tokenLine(ts: "2026-02-06T11:00:20Z", total: t2, last: (100, 30, 10, 1, 110)),
            tokenLine(ts: "2026-02-06T11:01:00Z", total: t3, last: (100, 30, 10, 1, 110))
        ].joined(separator: "\n").write(to: urlB, atomically: true, encoding: .utf8)

        try [
            "{\"timestamp\":\"2026-02-06T12:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"thread-C\",\"forked_from_id\":\"thread-B\"}}",
            "{\"timestamp\":\"2026-02-06T12:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-02-06T12:00:10Z", total: t1, last: (100, 20, 10, 2, 110)),
            tokenLine(ts: "2026-02-06T12:00:20Z", total: t3, last: (100, 30, 10, 1, 110)),
            tokenLine(ts: "2026-02-06T12:01:00Z", total: t4, last: (100, 20, 10, 1, 110))
        ].joined(separator: "\n").write(to: urlC, atomically: true, encoding: .utf8)

        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "thread-A", rolloutPath: urlA.path, createdAt: 1_770_372_000, updatedAt: 1_770_372_120, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "thread-B", rolloutPath: urlB.path, createdAt: 1_770_375_600, updatedAt: 1_770_375_720, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "thread-C", rolloutPath: urlC.path, createdAt: 1_770_379_200, updatedAt: 1_770_379_320, model: "gpt-5.6-sol")
        ])

        let reader = CodexRolloutReader(homeDirectory: env.home.path, timeZone: TimeZone(identifier: "UTC")!)
        let first = try await reader.scan(cutoffDate: cutoff)
        #expect(first.summary.totals.requests == 4)
        #expect(first.summary.totals.nonCachedInputTokens == (80 + 70 + 70 + 80))
        #expect(first.summary.totals.cacheReadTokens == (20 + 30 + 30 + 20))
        #expect(first.summary.totals.outputTokens == 40)

        #expect(chmod(urlB.path, 0) == 0)
        #expect(chmod(urlC.path, 0) == 0)
        defer {
            _ = chmod(urlB.path, 0o644)
            _ = chmod(urlC.path, 0o644)
        }
        let cached = try await reader.scan(cutoffDate: cutoff, cachedEntries: first.updatedCache)
        #expect(cached.summary.reusedCachedFileCount == 3)
        #expect(cached.summary.totals == first.summary.totals)
        #expect(chmod(urlB.path, 0o644) == 0)
        #expect(chmod(urlC.path, 0o644) == 0)

        let appendedLine = "\n" + tokenLine(ts: "2026-02-06T12:05:00Z", total: (450, 110, 50, 6, 500), last: (50, 10, 10, 1, 60))
        let existingC = try String(contentsOf: urlC, encoding: .utf8)
        try (existingC + appendedLine).write(to: urlC, atomically: true, encoding: .utf8)

        let afterResize = try await reader.scan(cutoffDate: cutoff, cachedEntries: first.updatedCache)
        #expect(afterResize.summary.reusedCachedFileCount == 2)
        #expect(afterResize.summary.totals.requests == 5)

        let shiftedCutoff = cutoff.addingTimeInterval(3600)
        let afterCutoff = try await reader.scan(cutoffDate: shiftedCutoff, cachedEntries: afterResize.updatedCache)
        #expect(afterCutoff.summary.reusedCachedFileCount == 3)

        let tokyoReader = CodexRolloutReader(homeDirectory: env.home.path, timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        let afterTZ = try await tokyoReader.scan(cutoffDate: cutoff, cachedEntries: afterResize.updatedCache)
        #expect(afterTZ.summary.reusedCachedFileCount == 3)

        let cycleEnv = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: cycleEnv.home) }
        let xURL = cycleEnv.sessions.appendingPathComponent("x.jsonl")
        let yURL = cycleEnv.sessions.appendingPathComponent("y.jsonl")
        try [
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"cx\",\"forked_from_id\":\"cy\"}}",
            tokenLine(ts: "2026-02-06T10:01:00Z", total: (50, 0, 10, 0, 60), last: (50, 0, 10, 0, 60))
        ].joined(separator: "\n").write(to: xURL, atomically: true, encoding: .utf8)
        try [
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"cy\",\"forked_from_id\":\"cx\"}}",
            tokenLine(ts: "2026-02-06T10:02:00Z", total: (70, 0, 10, 0, 80), last: (70, 0, 10, 0, 80))
        ].joined(separator: "\n").write(to: yURL, atomically: true, encoding: .utf8)
        try writeThreadsDB(at: cycleEnv.dbPath, rows: [
            ThreadRowInput(id: "cx", rolloutPath: xURL.path, createdAt: 1_770_372_000, updatedAt: 1_770_372_100, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "cy", rolloutPath: yURL.path, createdAt: 1_770_372_000, updatedAt: 1_770_372_200, model: "gpt-5.6-sol")
        ])
        let cycleRes = try await CodexRolloutReader(homeDirectory: cycleEnv.home.path, timeZone: TimeZone(identifier: "UTC")!).scan(cutoffDate: cutoff)
        #expect(cycleRes.summary.totals.requests == 2)
    }

    @Test("Path candidate order, archived fallback, symlink/traversal rejection, limits, timeout, and zstd probing")
    func securityLimitsTimeoutAndZstd() async throws {
        let env = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: env.home) }
        let utc = TimeZone(identifier: "UTC")!
        let cutoff = ISO8601DateFormatter().date(from: "2026-07-25T00:00:00Z")!

        let outsideFile = env.home.appendingPathComponent("secret-outside.jsonl")
        let validPayload = [
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"t-bad\"}}",
            tokenLine(ts: "2026-02-06T10:01:00Z", total: (9999, 0, 9999, 0, 19998), last: (9999, 0, 9999, 0, 19998))
        ].joined(separator: "\n")
        try validPayload.write(to: outsideFile, atomically: true, encoding: .utf8)

        let symlinkInSessions = env.sessions.appendingPathComponent("evil-link.jsonl")
        try FileManager.default.createSymbolicLink(atPath: symlinkInSessions.path, withDestinationPath: outsideFile.path)

        let archivedURL = env.archived.appendingPathComponent("moved.jsonl")
        try [
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"t-arch\"}}",
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-02-06T10:01:00Z", total: (60, 10, 5, 0, 65), last: (60, 10, 5, 0, 65))
        ].joined(separator: "\n").write(to: archivedURL, atomically: true, encoding: .utf8)

        let bigFile = env.sessions.appendingPathComponent("too-big.jsonl")
        let hugeLine = "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"response_item\",\"text\":\"" + String(repeating: "a", count: 4096) + "\"}"
        try hugeLine.write(to: bigFile, atomically: true, encoding: .utf8)

        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t-outside", rolloutPath: outsideFile.path, createdAt: 1_770_372_000, updatedAt: 1_770_372_100, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-symlink", rolloutPath: symlinkInSessions.path, createdAt: 1_770_372_000, updatedAt: 1_770_372_100, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-dotdot", rolloutPath: env.sessions.path + "/../../secret-outside.jsonl", createdAt: 1_770_372_000, updatedAt: 1_770_372_100, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-big", rolloutPath: bigFile.path, createdAt: 1_770_372_000, updatedAt: 1_770_372_100, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-arch", rolloutPath: env.sessions.appendingPathComponent("moved.jsonl").path, createdAt: 1_770_372_000, updatedAt: 1_770_372_100, model: "gpt-5.6-sol")
        ])

        let reader = CodexRolloutReader(
            homeDirectory: env.home.path,
            timeZone: utc,
            maxDecompressedBytesPerFile: 2048
        )
        let res = try await reader.scan(cutoffDate: cutoff)
        #expect(res.summary.totals.requests == 1)
        #expect(res.summary.totals.nonCachedInputTokens == 50)
        #expect(res.summary.overLimitFileCount == 1)
        #expect(res.summary.failedFileCount == 3)
        #expect(res.summary.hasPartialFailure)

        let zstHome = env.home.appendingPathComponent("zst-case", isDirectory: true)
        let zstSessions = zstHome.appendingPathComponent(".codex/sessions/2026/02/06", isDirectory: true)
        try FileManager.default.createDirectory(at: zstSessions, withIntermediateDirectories: true)
        let zstFile = zstSessions.appendingPathComponent("rollout-z.jsonl.zst")
        try Data([0x28, 0xB5, 0x2F, 0xFD, 0x00]).write(to: zstFile)
        let zstDB = zstHome.appendingPathComponent(".codex/state_5.sqlite").path
        try writeThreadsDB(at: zstDB, rows: [
            ThreadRowInput(id: "t-z", rolloutPath: zstSessions.appendingPathComponent("rollout-z.jsonl").path, createdAt: 1_770_372_000, updatedAt: 1_770_372_100, model: "gpt-5.6-sol")
        ])

        let noZstdReader = CodexRolloutReader(
            homeDirectory: zstHome.path,
            timeZone: utc,
            toolLocator: ToolLocator(zstdDirectories: [env.home.appendingPathComponent("no-such-bin").path])
        )
        var gotMissingZstd = false
        do {
            _ = try await noZstdReader.scan(cutoffDate: cutoff)
        } catch let err as SourceError {
            gotMissingZstd = (err == .binaryNotFound(tool: "zstd"))
        }
        #expect(gotMissingZstd)

        let binDir = env.home.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        let slowTarget = binDir.appendingPathComponent("zstd-slow")
        try "#!/bin/sh\nsleep 5\n".write(to: slowTarget, atomically: true, encoding: .utf8)
        #expect(chmod(slowTarget.path, 0o755) == 0)
        let zstdSymlink = binDir.appendingPathComponent("zstd")
        try FileManager.default.createSymbolicLink(atPath: zstdSymlink.path, withDestinationPath: slowTarget.path)

        let zstdLocator = ToolLocator(zstdDirectories: [binDir.path])
        let probeInfo = await zstdLocator.resolveWithInfo(.zstd)
        #expect(probeInfo.resolvedPath == zstdSymlink.path)
        #expect(probeInfo.method == .staticPath)

        let timeoutReader = CodexRolloutReader(
            homeDirectory: zstHome.path,
            timeZone: utc,
            toolLocator: zstdLocator,
            fileTimeoutSeconds: 0.15
        )
        let timeoutRes = try await timeoutReader.scan(cutoffDate: cutoff)
        #expect(timeoutRes.summary.timedOutFileCount == 1)
        #expect(timeoutRes.summary.totals.requests == 0)
        #expect(timeoutRes.summary.hasPartialFailure)

        let realZstd = "/opt/homebrew/bin/zstd"
        if FileManager.default.isExecutableFile(atPath: realZstd) {
            let realBinDir = env.home.appendingPathComponent("realbin", isDirectory: true)
            try FileManager.default.createDirectory(at: realBinDir, withIntermediateDirectories: true)
            let realSymlink = realBinDir.appendingPathComponent("zstd")
            try FileManager.default.createSymbolicLink(atPath: realSymlink.path, withDestinationPath: realZstd)

            let rawPlain = zstSessions.appendingPathComponent("raw-plain.jsonl")
            try [
                "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"t-z\"}}",
                "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
                tokenLine(ts: "2026-02-06T10:01:00Z", total: (80, 30, 12, 3, 92), last: (80, 30, 12, 3, 92))
            ].joined(separator: "\n").write(to: rawPlain, atomically: true, encoding: .utf8)

            let proc = Foundation.Process()
            proc.executableURL = URL(fileURLWithPath: realZstd)
            proc.arguments = ["-fq", rawPlain.path, "-o", zstFile.path]
            try proc.run()
            proc.waitUntilExit()
            #expect(proc.terminationStatus == 0)
            try FileManager.default.removeItem(at: rawPlain)

            let realReader = CodexRolloutReader(
                homeDirectory: zstHome.path,
                timeZone: utc,
                toolLocator: ToolLocator(zstdDirectories: [realBinDir.path])
            )
            let realRes = try await realReader.scan(cutoffDate: cutoff)
            #expect(realRes.summary.totals.requests == 1)
            #expect(realRes.summary.totals.nonCachedInputTokens == 50)
            #expect(realRes.summary.totals.cacheReadTokens == 30)
            #expect(realRes.summary.totals.outputTokens == 12)
            #expect(realRes.summary.totals.reasoningTokens == 3)
        }
    }

    @Test("F13 #1 & #5: Verified fd opening rejects symlinks, turn_context resets currentModel to nil, and cache stays independent of threads.model")
    func f13VerifiedDescriptorAndTurnContextResetAndCacheModelIndependence() async throws {
        let env = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: env.home) }

        let utc = TimeZone(identifier: "UTC")!
        let cutoff = ISO8601DateFormatter().date(from: "2026-07-25T00:00:00Z")!

        let targetOutside = env.home.appendingPathComponent("outside.jsonl")
        try "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"t-sym\"}}\n"
            .write(to: targetOutside, atomically: true, encoding: .utf8)
        let symRollout = env.sessions.appendingPathComponent("sym.jsonl")
        try FileManager.default.createSymbolicLink(atPath: symRollout.path, withDestinationPath: targetOutside.path)

        let validRollout = env.sessions.appendingPathComponent("valid-turn-reset.jsonl")
        let lines = [
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"session_meta\",\"payload\":{\"id\":\"t-reset\"}}",
            "{\"timestamp\":\"2026-02-06T10:00:01Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"claude-opus-4-6\"}}",
            tokenLine(ts: "2026-02-06T10:00:02Z", total: (100, 0, 10, 0, 110), last: (100, 0, 10, 0, 110)),
            "{\"timestamp\":\"2026-02-06T10:00:03Z\",\"type\":\"turn_context\",\"payload\":{}}",
            tokenLine(ts: "2026-02-06T10:00:04Z", total: (200, 0, 20, 0, 220), last: (100, 0, 10, 0, 110))
        ]
        try lines.joined(separator: "\n").write(to: validRollout, atomically: true, encoding: .utf8)

        let createdTs: Int64 = 1_770_372_000
        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t-sym", rolloutPath: symRollout.path, createdAt: createdTs, updatedAt: createdTs + 5, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-reset", rolloutPath: validRollout.path, createdAt: createdTs, updatedAt: createdTs + 10, model: "gpt-5.6-sol")
        ])

        let reader = CodexRolloutReader(homeDirectory: env.home.path, timeZone: utc)
        let firstScan = try await reader.scan(cutoffDate: cutoff)
        #expect(CodexRolloutReader.currentReaderVersion == 3)
        #expect(firstScan.summary.resolvedFileCount == 1)
        let firstModels = Dictionary(uniqueKeysWithValues: firstScan.summary.models.map { ($0.model, $0.requests) })
        #expect(firstModels["claude-opus-4-6"] == 1)
        #expect(firstModels["gpt-5.6-sol"] == 1)

        try FileManager.default.removeItem(atPath: env.dbPath)
        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t-reset", rolloutPath: validRollout.path, createdAt: createdTs, updatedAt: createdTs + 10, model: "gpt-5.7-nova")
        ])
        let secondScan = try await reader.scan(cutoffDate: cutoff, cachedEntries: firstScan.updatedCache)
        #expect(secondScan.summary.reusedCachedFileCount == 1)
        let secondModels = Dictionary(uniqueKeysWithValues: secondScan.summary.models.map { ($0.model, $0.requests) })
        #expect(secondModels["claude-opus-4-6"] == 1)
        #expect(secondModels["gpt-5.7-nova"] == 1)
        #expect(secondModels["gpt-5.6-sol"] == nil)

        try lines.dropLast().joined(separator: "\n").write(to: validRollout, atomically: true, encoding: .utf8)
        let rescanNeeded = await reader.needsRescan(
            cutoffDate: cutoff,
            cachedEntries: secondScan.updatedCache,
            summary: secondScan.summary
        )
        #expect(rescanNeeded)
    }

    @Test("F13 #8 & #9: Streaming line cap discards oversized line without aborting file, diagnostics shows skippedLineCount, and process-group timeout cleans grandchildren")
    func f13LineBufferCapAndProcessGroupTimeoutCleanup() async throws {
        let env = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: env.home) }

        let utc = TimeZone(identifier: "UTC")!
        let cutoff = ISO8601DateFormatter().date(from: "2026-07-25T00:00:00Z")!

        let bigRollout = env.sessions.appendingPathComponent("bigline.jsonl")
        let hugeText = String(repeating: "x", count: 600)
        let lines = [
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            "{\"timestamp\":\"2026-02-06T10:00:01Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"noise\":\"\(hugeText)\"}}",
            tokenLine(ts: "2026-02-06T10:00:02Z", total: (90, 10, 15, 0, 105), last: (90, 10, 15, 0, 105))
        ]
        try lines.joined(separator: "\n").write(to: bigRollout, atomically: true, encoding: .utf8)

        let createdTs: Int64 = 1_770_372_000
        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t-big", rolloutPath: bigRollout.path, createdAt: createdTs, updatedAt: createdTs + 10, model: "gpt-5.6-sol")
        ])

        let smallCapReader = CodexRolloutReader(
            homeDirectory: env.home.path,
            timeZone: utc,
            maxLineBytes: 512
        )
        let capRes = try await smallCapReader.scan(cutoffDate: cutoff)
        #expect(capRes.summary.skippedLineCount == 1)
        #expect(capRes.summary.totals.requests == 1)
        #expect(capRes.summary.totals.nonCachedInputTokens == 80)
        #expect(capRes.summary.totals.outputTokens == 15)
        let diagItem = smallCapReader.diagnosticsFileItem(for: capRes.summary)
        #expect(diagItem.localizedNote(locale: Locale(identifier: "zh-Hans"))?.contains("跳过 1 行") == true)
        #expect(diagItem.localizedNote(locale: Locale(identifier: "en"))?.contains("Skipped 1 line") == true)

        let zstFile = env.sessions.appendingPathComponent("group-timeout.jsonl.zst")
        try Data("fake".utf8).write(to: zstFile)
        let binDir = env.home.appendingPathComponent("zbin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        let fakeZstd = binDir.appendingPathComponent("zstd")
        let markerPidFile = env.home.appendingPathComponent("grandchild.pid")
        try """
        #!/bin/sh
        (trap '' TERM; sleep 10) >/dev/null 2>&1 &
        echo $! > '\(markerPidFile.path)'
        wait
        """.write(to: fakeZstd, atomically: true, encoding: .utf8)
        #expect(chmod(fakeZstd.path, 0o755) == 0)

        try FileManager.default.removeItem(atPath: env.dbPath)
        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t-ztimeout", rolloutPath: zstFile.path, createdAt: createdTs, updatedAt: createdTs + 10, model: "gpt-5.6-sol")
        ])

        let timeoutReader = CodexRolloutReader(
            homeDirectory: env.home.path,
            timeZone: utc,
            toolLocator: ToolLocator(zstdDirectories: [binDir.path]),
            fileTimeoutSeconds: 0.12
        )
        let timeoutRes = try await timeoutReader.scan(cutoffDate: cutoff)
        #expect(timeoutRes.summary.timedOutFileCount == 1)
        #expect(timeoutRes.summary.hasPartialFailure)

        if let pidStr = try? String(contentsOf: markerPidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           let gcPid = pid_t(pidStr) {
            usleep(100_000)
            #expect(kill(gcPid, 0) != 0 && errno == ESRCH)
        }
    }

    @Test("F15 & F18: Scan upper bound equals cutoff, caches exact Unix timestamps, reuses across TZ shifts, and incrementally rescans when cutoff advances")
    func f15ScanUpperBoundExactTimestampsAndTimezoneReaggregation() async throws {
        let env = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: env.home) }

        let utc = TimeZone(identifier: "UTC")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let iso = ISO8601DateFormatter()
        let cutoff1 = iso.date(from: "2026-07-26T00:00:00Z")!

        let url1 = env.sessions.appendingPathComponent("t1.jsonl")
        try [
            "{\"timestamp\":\"2026-07-24T22:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-07-24T22:30:00Z", total: (100, 0, 20, 0, 120), last: (100, 0, 20, 0, 120)),
            tokenLine(ts: "2026-07-26T01:00:00Z", total: (150, 0, 30, 0, 180), last: (50, 0, 10, 0, 60))
        ].joined(separator: "\n").write(to: url1, atomically: true, encoding: .utf8)

        let url2 = env.sessions.appendingPathComponent("t2.jsonl")
        try [
            "{\"timestamp\":\"2026-07-27T01:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-07-27T01:05:00Z", total: (200, 0, 40, 0, 240), last: (200, 0, 40, 0, 240))
        ].joined(separator: "\n").write(to: url2, atomically: true, encoding: .utf8)

        let url3 = env.sessions.appendingPathComponent("t3.jsonl")
        try [
            "{\"timestamp\":\"2026-07-29T00:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-07-29T00:05:00Z", total: (300, 0, 50, 0, 350), last: (300, 0, 50, 0, 350))
        ].joined(separator: "\n").write(to: url3, atomically: true, encoding: .utf8)

        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t1", rolloutPath: url1.path, createdAt: Int64(iso.date(from: "2026-07-24T22:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-26T02:00:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t2", rolloutPath: url2.path, createdAt: Int64(iso.date(from: "2026-07-27T01:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-27T01:10:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t3", rolloutPath: url3.path, createdAt: Int64(iso.date(from: "2026-07-29T00:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-29T00:10:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol")
        ])

        let readerUTC = CodexRolloutReader(homeDirectory: env.home.path, timeZone: utc)
        let scan1 = try await readerUTC.scan(cutoffDate: cutoff1)
        #expect(scan1.summary.scanUpperBound == cutoff1)
        #expect(scan1.updatedCache.count == 1)
        #expect(scan1.updatedCache.values.allSatisfy { $0.fingerprint.hasFileIdentity && $0.events.allSatisfy { $0.timestamp != nil && $0.day == nil } })
        #expect(scan1.summary.totals.requests == 1)
        #expect(scan1.summary.threadCount == 1)
        #expect(scan1.summary.straddlingThreadCount == 1)
        #expect(scan1.summary.dailyByDate.map(\.date) == ["2026-07-24"])
        #expect(scan1.summary.events?.count == 2)

        let reaggTokyo = scan1.summary.reaggregating(cutoffDate: cutoff1, timeZone: tokyo)
        #expect(reaggTokyo.dailyByDate.map(\.date) == ["2026-07-25"])

        let cutoff2 = iso.date(from: "2026-07-27T12:00:00Z")!
        let needRescanAtCutoff2 = await readerUTC.needsRescan(
            cutoffDate: cutoff2,
            cachedEntries: scan1.updatedCache,
            summary: scan1.summary
        )
        #expect(needRescanAtCutoff2)

        let scan2 = try await readerUTC.scan(cutoffDate: cutoff2, cachedEntries: scan1.updatedCache)
        #expect(scan2.summary.scanUpperBound == cutoff2)
        #expect(scan2.summary.reusedCachedFileCount == 1)
        #expect(scan2.summary.resolvedFileCount == 2)
        #expect(scan2.summary.totals.requests == 3)
        #expect(scan2.summary.threadCount == 2)
        #expect(scan2.summary.dailyByDate.map(\.date) == ["2026-07-24", "2026-07-26", "2026-07-27"])

        let cutoff3 = iso.date(from: "2026-07-29T12:00:00Z")!
        let needRescanPastUpper = await readerUTC.needsRescan(
            cutoffDate: cutoff3,
            cachedEntries: scan2.updatedCache,
            summary: scan2.summary
        )
        #expect(needRescanPastUpper)

        let scan3 = try await readerUTC.scan(cutoffDate: cutoff3, cachedEntries: scan2.updatedCache)
        #expect(scan3.summary.scanUpperBound == cutoff3)
        #expect(scan3.summary.reusedCachedFileCount == 2)
        #expect(scan3.summary.resolvedFileCount == 3)
        #expect(scan3.summary.totals.requests == 4)
        #expect(scan3.summary.threadCount == 3)
    }

    @Test("F18: Scan upper bound equals cutoff, post-cutoff files stay unopened, old-bound cache is dropped without errors, and nil cutoff scans all")
    func f18UpperBoundEqualsCutoffSkipsPostCutoffAndCleansOldCache() async throws {
        let env = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: env.home) }

        let utc = TimeZone(identifier: "UTC")!
        let iso = ISO8601DateFormatter()
        let cutoff = iso.date(from: "2026-07-26T00:00:00Z")!

        let preURL = env.sessions.appendingPathComponent("pre-straddle.jsonl")
        try [
            "{\"timestamp\":\"2026-07-25T20:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-07-25T21:00:00Z", total: (100, 0, 20, 0, 120), last: (100, 0, 20, 0, 120)),
            tokenLine(ts: "2026-07-26T02:00:00Z", total: (160, 0, 30, 0, 190), last: (60, 0, 10, 0, 70))
        ].joined(separator: "\n").write(to: preURL, atomically: true, encoding: .utf8)

        let postSmallURL = env.sessions.appendingPathComponent("post-small.jsonl")
        let postSmallPayload = [
            "{\"timestamp\":\"2026-07-27T01:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-07-27T01:05:00Z", total: (200, 0, 40, 0, 240), last: (200, 0, 40, 0, 240))
        ].joined(separator: "\n")
        try postSmallPayload.write(to: postSmallURL, atomically: true, encoding: .utf8)

        let postExactOverLimitURL = env.sessions.appendingPathComponent("post-exact-huge.jsonl")
        let hugeLine = "{\"timestamp\":\"2026-07-26T00:00:00Z\",\"type\":\"response_item\",\"text\":\"" + String(repeating: "z", count: 2048) + "\"}"
        try hugeLine.write(to: postExactOverLimitURL, atomically: true, encoding: .utf8)

        let postHugeURL = env.sessions.appendingPathComponent("post-huge.jsonl")
        try hugeLine.write(to: postHugeURL, atomically: true, encoding: .utf8)

        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t-pre", rolloutPath: preURL.path, createdAt: Int64(iso.date(from: "2026-07-25T20:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-26T02:00:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-post-exact", rolloutPath: postExactOverLimitURL.path, createdAt: Int64(cutoff.timeIntervalSince1970), updatedAt: Int64(cutoff.timeIntervalSince1970) + 60, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-post-small", rolloutPath: postSmallURL.path, createdAt: Int64(iso.date(from: "2026-07-27T01:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-27T01:10:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-post-huge", rolloutPath: postHugeURL.path, createdAt: Int64(iso.date(from: "2026-07-27T10:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-27T10:10:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol")
        ])

        let reader = CodexRolloutReader(
            homeDirectory: env.home.path,
            timeZone: utc,
            maxDecompressedBytesPerFile: 1024
        )

        let boundaryScan = try await reader.scan(cutoffDate: cutoff)
        #expect(boundaryScan.summary.scanUpperBound == cutoff)
        #expect(boundaryScan.summary.resolvedFileCount == 1)
        #expect(boundaryScan.summary.overLimitFileCount == 0)
        #expect(!boundaryScan.summary.hasPartialFailure)

        try FileManager.default.removeItem(atPath: env.dbPath)
        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t-pre", rolloutPath: preURL.path, createdAt: Int64(iso.date(from: "2026-07-25T20:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-26T02:00:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-post-small", rolloutPath: postSmallURL.path, createdAt: Int64(iso.date(from: "2026-07-27T01:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-27T01:10:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol"),
            ThreadRowInput(id: "t-post-huge", rolloutPath: postHugeURL.path, createdAt: Int64(iso.date(from: "2026-07-27T10:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-27T10:10:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol")
        ])

        let oldScan = try await reader.scan(
            cutoffDate: cutoff,
            scanUpperBound: cutoff.addingTimeInterval(2 * 86_400)
        )
        #expect(oldScan.summary.overLimitFileCount == 1)
        #expect(oldScan.summary.hasPartialFailure)
        #expect(oldScan.updatedCache.count == 2)

        let cleanNeed = await reader.needsRescan(
            cutoffDate: cutoff,
            cachedEntries: oldScan.updatedCache,
            summary: CodexRolloutHistorySummary(
                cutoffDate: cutoff,
                scanUpperBound: cutoff.addingTimeInterval(2 * 86_400),
                totals: oldScan.summary.totals,
                span: oldScan.summary.span,
                threadCount: oldScan.summary.threadCount,
                mainThreadCount: oldScan.summary.mainThreadCount,
                subagentThreadCount: oldScan.summary.subagentThreadCount,
                straddlingThreadCount: oldScan.summary.straddlingThreadCount,
                resolvedFileCount: 2,
                models: oldScan.summary.models,
                dailyByDate: oldScan.summary.dailyByDate,
                events: oldScan.summary.events,
                threads: oldScan.summary.threads
            )
        )
        #expect(cleanNeed)

        try FileManager.default.removeItem(at: postSmallURL)

        let newScan = try await reader.scan(cutoffDate: cutoff, cachedEntries: oldScan.updatedCache)
        #expect(newScan.summary.scanUpperBound == cutoff)
        #expect(newScan.summary.resolvedFileCount == 1)
        #expect(newScan.summary.reusedCachedFileCount == 1)
        #expect(newScan.summary.overLimitFileCount == 0)
        #expect(newScan.summary.missingFileCount == 0)
        #expect(newScan.summary.failedFileCount == 0)
        #expect(!newScan.summary.hasPartialFailure)
        #expect(newScan.summary.threadCount == 1)
        #expect(newScan.summary.straddlingThreadCount == 1)
        #expect(newScan.summary.totals.requests == 1)
        #expect(newScan.summary.events?.count == 2)
        #expect(newScan.updatedCache.count == 1)

        try postSmallPayload.write(to: postSmallURL, atomically: true, encoding: .utf8)
        let advancedCutoff = iso.date(from: "2026-07-27T06:00:00Z")!
        let needAdvance = await reader.needsRescan(
            cutoffDate: advancedCutoff,
            cachedEntries: newScan.updatedCache,
            summary: newScan.summary
        )
        #expect(needAdvance)

        let advancedScan = try await reader.scan(cutoffDate: advancedCutoff, cachedEntries: newScan.updatedCache)
        #expect(advancedScan.summary.scanUpperBound == advancedCutoff)
        #expect(advancedScan.summary.reusedCachedFileCount == 1)
        #expect(advancedScan.summary.resolvedFileCount == 2)
        #expect(advancedScan.summary.overLimitFileCount == 0)
        #expect(!advancedScan.summary.hasPartialFailure)
        #expect(advancedScan.summary.totals.requests == 3)
        #expect(advancedScan.summary.threadCount == 2)
        #expect(advancedScan.updatedCache.count == 2)

        let fullEnv = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: fullEnv.home) }
        let fullPre = fullEnv.sessions.appendingPathComponent("full-pre.jsonl")
        let fullPost = fullEnv.sessions.appendingPathComponent("full-post.jsonl")
        try [
            "{\"timestamp\":\"2026-07-25T20:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-07-25T21:00:00Z", total: (50, 0, 10, 0, 60), last: (50, 0, 10, 0, 60))
        ].joined(separator: "\n").write(to: fullPre, atomically: true, encoding: .utf8)
        try postSmallPayload.write(to: fullPost, atomically: true, encoding: .utf8)
        try writeThreadsDB(at: fullEnv.dbPath, rows: [
            ThreadRowInput(id: "fp1", rolloutPath: fullPre.path, createdAt: Int64(iso.date(from: "2026-07-25T20:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-25T21:05:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol"),
            ThreadRowInput(id: "fp2", rolloutPath: fullPost.path, createdAt: Int64(iso.date(from: "2026-07-27T01:00:00Z")!.timeIntervalSince1970), updatedAt: Int64(iso.date(from: "2026-07-27T01:10:00Z")!.timeIntervalSince1970), model: "gpt-5.6-sol")
        ])
        let fullReader = CodexRolloutReader(homeDirectory: fullEnv.home.path, timeZone: utc)
        let fullScan = try await fullReader.scan(cutoffDate: nil)
        #expect(fullScan.summary.scanUpperBound == nil)
        #expect(fullScan.summary.resolvedFileCount == 2)
        #expect(fullScan.summary.totals.requests == 2)
    }

    @Test("F15 B.7: Device and inode fingerprint invalidates legacy identityless entries once and catches rename swaps with identical size and mtime")
    func f15DeviceInodeIdentityLegacyInvalidationAndRenameSwap() async throws {
        let env = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: env.home) }

        let utc = TimeZone(identifier: "UTC")!
        let cutoff = ISO8601DateFormatter().date(from: "2026-07-25T00:00:00Z")!
        let rolloutURL = env.sessions.appendingPathComponent("inode-check.jsonl")
        let initialPayload = [
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-02-06T10:01:00Z", total: (100, 0, 20, 0, 120), last: (100, 0, 20, 0, 120))
        ].joined(separator: "\n")
        try initialPayload.write(to: rolloutURL, atomically: true, encoding: .utf8)

        let createdTs: Int64 = 1_770_372_000
        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t-ino", rolloutPath: rolloutURL.path, createdAt: createdTs, updatedAt: createdTs + 10, model: "gpt-5.6-sol")
        ])

        let reader = CodexRolloutReader(homeDirectory: env.home.path, timeZone: utc)
        let freshScan = try await reader.scan(cutoffDate: cutoff)
        #expect(freshScan.updatedCache.count == 1)
        let (pathHash, freshEntry) = try #require(freshScan.updatedCache.first)
        #expect(freshEntry.fingerprint.hasFileIdentity)

        let legacyFingerprint = CodexRolloutFileFingerprint(
            pathHash: freshEntry.fingerprint.pathHash,
            fileSize: freshEntry.fingerprint.fileSize,
            mtimeSec: freshEntry.fingerprint.mtimeSec,
            mtimeNsec: freshEntry.fingerprint.mtimeNsec,
            device: nil,
            inode: nil
        )
        let legacyEntry = CodexRolloutFileCacheEntry(
            readerVersion: CodexRolloutReader.currentReaderVersion,
            fingerprint: legacyFingerprint,
            threadID: freshEntry.threadID,
            forkedFromID: freshEntry.forkedFromID,
            totalTuples: freshEntry.totalTuples,
            events: freshEntry.events,
            skippedLineCount: freshEntry.skippedLineCount
        )
        let legacyNeeds = await reader.needsRescan(
            cutoffDate: cutoff,
            cachedEntries: [pathHash: legacyEntry],
            summary: freshScan.summary
        )
        #expect(legacyNeeds)
        let afterLegacyScan = try await reader.scan(cutoffDate: cutoff, cachedEntries: [pathHash: legacyEntry])
        #expect(afterLegacyScan.summary.reusedCachedFileCount == 0)

        let replacementPayload = [
            "{\"timestamp\":\"2026-02-06T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            tokenLine(ts: "2026-02-06T10:01:00Z", total: (300, 0, 20, 0, 320), last: (300, 0, 20, 0, 320))
        ].joined(separator: "\n")
        #expect(replacementPayload.utf8.count == initialPayload.utf8.count)

        var origStat = stat()
        #expect(lstat(rolloutURL.path, &origStat) == 0)
        let tempSwap = env.sessions.appendingPathComponent("inode-swap.tmp")
        try replacementPayload.write(to: tempSwap, atomically: true, encoding: .utf8)
        let times: [timespec] = [origStat.st_atimespec, origStat.st_mtimespec]
        let utimesRC = tempSwap.withUnsafeFileSystemRepresentation { ptr -> Int32 in
            guard let ptr else { return -1 }
            return times.withUnsafeBufferPointer { buf in
                utimensat(AT_FDCWD, ptr, buf.baseAddress, AT_SYMLINK_NOFOLLOW)
            }
        }
        #expect(utimesRC == 0)
        let renameRC = tempSwap.withUnsafeFileSystemRepresentation { srcPtr in
            rolloutURL.withUnsafeFileSystemRepresentation { dstPtr in
                guard let srcPtr, let dstPtr else { return Int32(-1) }
                return rename(srcPtr, dstPtr)
            }
        }
        #expect(renameRC == 0)

        var swappedStat = stat()
        #expect(lstat(rolloutURL.path, &swappedStat) == 0)
        #expect(swappedStat.st_ino != origStat.st_ino)
        #expect(swappedStat.st_size == origStat.st_size)

        let swapNeeds = await reader.needsRescan(
            cutoffDate: cutoff,
            cachedEntries: afterLegacyScan.updatedCache,
            summary: afterLegacyScan.summary
        )
        #expect(swapNeeds)
        let afterSwapScan = try await reader.scan(cutoffDate: cutoff, cachedEntries: afterLegacyScan.updatedCache)
        #expect(afterSwapScan.summary.reusedCachedFileCount == 0)
        #expect(afterSwapScan.summary.totals.nonCachedInputTokens == 300)
    }

    @Test("F15 B.1 & B.8: Pinned root FDs reject symlinked sessions dir and O_NONBLOCK leaf open rejects FIFOs without hanging")
    func f15NonBlockingLeafOpenRejectsFIFOAndSymlinkRoot() async throws {
        let env = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: env.home) }

        let utc = TimeZone(identifier: "UTC")!
        let cutoff = ISO8601DateFormatter().date(from: "2026-07-25T00:00:00Z")!

        let fifoURL = env.sessions.appendingPathComponent("evil-pipe.jsonl")
        let mkfifoRC = fifoURL.withUnsafeFileSystemRepresentation { ptr in
            ptr.map { mkfifo($0, 0o600) } ?? -1
        }
        #expect(mkfifoRC == 0)

        let createdTs: Int64 = 1_770_372_000
        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "t-fifo", rolloutPath: fifoURL.path, createdAt: createdTs, updatedAt: createdTs + 5, model: "gpt-5.6-sol")
        ])

        let reader = CodexRolloutReader(homeDirectory: env.home.path, timeZone: utc)
        let fifoScan = try await reader.scan(cutoffDate: cutoff)
        #expect(fifoScan.summary.failedFileCount == 1)
        #expect(fifoScan.summary.resolvedFileCount == 0)

        let dirFD = env.sessions.withUnsafeFileSystemRepresentation { ptr in
            ptr.map { Darwin.open($0, O_RDONLY | O_DIRECTORY | O_CLOEXEC) } ?? -1
        }
        #expect(dirFD >= 0)
        defer { if dirFD >= 0 { Darwin.close(dirFD) } }
        let leafOutcome = CodexRolloutReader.openVerifiedRegularLeaf(
            parentFD: dirFD,
            leafComponent: "evil-pipe.jsonl",
            expectedDevice: nil,
            expectedInode: nil,
            expectedPath: nil,
            matchedPrefix: nil
        )
        if case .rejected = leafOutcome {
            #expect(true)
        } else {
            Issue.record("Expected openVerifiedRegularLeaf to reject FIFO via O_NONBLOCK + fstat")
        }

        let symEnv = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: symEnv.home) }
        let realOutside = symEnv.home.appendingPathComponent("real-outside-sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: realOutside, withIntermediateDirectories: true)
        let outsideRollout = realOutside.appendingPathComponent("stolen.jsonl")
        try tokenLine(ts: "2026-02-06T10:00:00Z", total: (50, 0, 10, 0, 60), last: (50, 0, 10, 0, 60))
            .write(to: outsideRollout, atomically: true, encoding: .utf8)
        let sessionsRoot = symEnv.home.appendingPathComponent(".codex/sessions", isDirectory: true)
        try FileManager.default.removeItem(at: sessionsRoot)
        try FileManager.default.createSymbolicLink(atPath: sessionsRoot.path, withDestinationPath: realOutside.path)

        try writeThreadsDB(at: symEnv.dbPath, rows: [
            ThreadRowInput(id: "t-root-sym", rolloutPath: sessionsRoot.appendingPathComponent("stolen.jsonl").path, createdAt: createdTs, updatedAt: createdTs + 5, model: "gpt-5.6-sol")
        ])
        let symReader = CodexRolloutReader(homeDirectory: symEnv.home.path, timeZone: utc)
        let symScan = try await symReader.scan(cutoffDate: cutoff)
        #expect(symScan.summary.resolvedFileCount == 0)
        #expect(symScan.summary.totals.requests == 0)
    }

    @Test("F15 A.5, B.2 & B.11: Missing zstd preserves cached .zst events, and spawnZstdDecompress closes extra non-CLOEXEC fds")
    func f15MissingZstdPreservesCacheAndZstdSpawnClosesExtraFD() async throws {
        let env = try createTempCodexHome()
        defer { try? FileManager.default.removeItem(at: env.home) }

        let utc = TimeZone(identifier: "UTC")!
        let cutoff = ISO8601DateFormatter().date(from: "2026-07-25T00:00:00Z")!

        var guardPipe: [Int32] = [-1, -1]
        #expect(Darwin.pipe(&guardPipe) == 0)
        defer {
            if guardPipe[0] >= 0 { Darwin.close(guardPipe[0]) }
            if guardPipe[1] >= 0 { Darwin.close(guardPipe[1]) }
        }
        #expect(Darwin.fcntl(guardPipe[1], F_SETFD, 0) == 0)
        let pipeFlags = Darwin.fcntl(guardPipe[0], F_GETFL, 0)
        _ = Darwin.fcntl(guardPipe[0], F_SETFL, pipeFlags | O_NONBLOCK)

        let zst1 = env.sessions.appendingPathComponent("cached-one.jsonl.zst")
        try """
        {"timestamp":"2026-02-06T10:00:00Z","type":"turn_context","payload":{"model":"gpt-5.6-sol"}}
        \(tokenLine(ts: "2026-02-06T10:01:00Z", total: (120, 0, 20, 0, 140), last: (120, 0, 20, 0, 140)))
        """.write(to: zst1, atomically: true, encoding: .utf8)

        let binDir = env.home.appendingPathComponent("fake-bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        let fakeZstd = binDir.appendingPathComponent("zstd")
        let leakedFD = guardPipe[1]
        try """
        #!/bin/sh
        if printf leaked >&\(leakedFD) 2>/dev/null; then
          exit 42
        fi
        exec /bin/cat
        """.write(to: fakeZstd, atomically: true, encoding: .utf8)
        #expect(chmod(fakeZstd.path, 0o755) == 0)

        let createdTs: Int64 = 1_770_372_000
        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "tz1", rolloutPath: zst1.path, createdAt: createdTs, updatedAt: createdTs + 10, model: "gpt-5.6-sol")
        ])

        let workingReader = CodexRolloutReader(
            homeDirectory: env.home.path,
            timeZone: utc,
            toolLocator: ToolLocator(zstdDirectories: [binDir.path])
        )
        let first = try await workingReader.scan(cutoffDate: cutoff)
        #expect(first.summary.totals.requests == 1)
        #expect(first.summary.totals.nonCachedInputTokens == 120)

        Darwin.close(guardPipe[1])
        guardPipe[1] = -1
        var probeByte: UInt8 = 0
        var readCount = Darwin.read(guardPipe[0], &probeByte, 1)
        let eofDeadline = Date().addingTimeInterval(5)
        while readCount == -1, errno == EAGAIN, Date() < eofDeadline {
            try await Task.sleep(nanoseconds: 20_000_000)
            readCount = Darwin.read(guardPipe[0], &probeByte, 1)
        }
        #expect(readCount == 0)

        let zst2 = env.sessions.appendingPathComponent("uncached-two.jsonl.zst")
        try tokenLine(ts: "2026-02-06T11:00:00Z", total: (80, 0, 10, 0, 90), last: (80, 0, 10, 0, 90))
            .write(to: zst2, atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(atPath: env.dbPath)
        try writeThreadsDB(at: env.dbPath, rows: [
            ThreadRowInput(id: "tz1", rolloutPath: zst1.path, createdAt: createdTs, updatedAt: createdTs + 10, model: "gpt-5.6-sol"),
            ThreadRowInput(id: "tz2", rolloutPath: zst2.path, createdAt: createdTs + 20, updatedAt: createdTs + 30, model: "gpt-5.6-sol")
        ])

        let noZstdReader = CodexRolloutReader(
            homeDirectory: env.home.path,
            timeZone: utc,
            toolLocator: ToolLocator(zstdDirectories: [env.home.appendingPathComponent("no-zstd").path])
        )
        let degraded = try await noZstdReader.scan(cutoffDate: cutoff, cachedEntries: first.updatedCache)
        #expect(degraded.summary.reusedCachedFileCount == 1)
        #expect(degraded.summary.missingZstdFileCount == 1)
        #expect(degraded.summary.hasPartialFailure)
        #expect(degraded.summary.totals.requests == 1)
        #expect(degraded.summary.totals.nonCachedInputTokens == 120)
        let noZstdItem = noZstdReader.diagnosticsFileItem(for: degraded.summary)
        #expect(noZstdItem.localizedNote(locale: Locale(identifier: "zh-Hans"))?.contains("缺 zstd 跳过 1 个") == true)
        #expect(noZstdItem.localizedNote(locale: Locale(identifier: "en"))?.contains("Skipped 1 (no zstd)") == true)
    }
}
