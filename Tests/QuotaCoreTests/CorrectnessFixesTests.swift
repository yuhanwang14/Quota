import Foundation
import SQLite3
import Testing
@testable import QuotaCore

@Suite("Correctness fixes")
struct CorrectnessFixesTests {
    private func createTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quota-correct-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func createExecutable(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\nexit 0\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func tokenLines(timestamp: String, input: Int64, output: Int64, model: String = "gpt-5.6-sol") -> String {
        [
            "{\"timestamp\":\"\(timestamp)\",\"type\":\"turn_context\",\"payload\":{\"model\":\"\(model)\"}}",
            "{\"timestamp\":\"\(timestamp)\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":\(input),\"cached_input_tokens\":0,\"output_tokens\":\(output),\"reasoning_output_tokens\":0,\"total_tokens\":\(input + output)},\"last_token_usage\":{\"input_tokens\":\(input),\"cached_input_tokens\":0,\"output_tokens\":\(output),\"reasoning_output_tokens\":0,\"total_tokens\":\(input + output)}}}}"
        ].joined(separator: "\n")
    }

    private func writeThreadsDB(
        at dbPath: String,
        rows: [(id: String, rolloutPath: String, createdAt: Int64, updatedAt: Int64, tokensUsed: Int64, model: String)]
    ) throws {
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "SQLiteTest", code: 1)
        }
        defer { sqlite3_close(db) }

        let createSQL = """
        CREATE TABLE IF NOT EXISTS threads (
            id TEXT PRIMARY KEY,
            rollout_path TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            source TEXT NOT NULL DEFAULT '',
            tokens_used INTEGER NOT NULL DEFAULT 0,
            model TEXT,
            agent_role TEXT,
            thread_source TEXT
        );
        DELETE FROM threads;
        """
        guard sqlite3_exec(db, createSQL, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "SQLiteTest", code: 2)
        }

        let insertSQL = """
        INSERT INTO threads (id, rollout_path, created_at, updated_at, source, tokens_used, model, agent_role, thread_source)
        VALUES (?, ?, ?, ?, 'cli', ?, ?, NULL, 'user');
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw NSError(domain: "SQLiteTest", code: 3)
        }
        defer { sqlite3_finalize(stmt) }

        for row in rows {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            _ = row.id.withCString { sqlite3_bind_text(stmt, 1, $0, -1, sqliteTransient) }
            _ = row.rolloutPath.withCString { sqlite3_bind_text(stmt, 2, $0, -1, sqliteTransient) }
            sqlite3_bind_int64(stmt, 3, row.createdAt)
            sqlite3_bind_int64(stmt, 4, row.updatedAt)
            sqlite3_bind_int64(stmt, 5, row.tokensUsed)
            _ = row.model.withCString { sqlite3_bind_text(stmt, 6, $0, -1, sqliteTransient) }
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw NSError(domain: "SQLiteTest", code: 4)
            }
        }
    }

    private func waitUntil(
        timeoutSeconds: TimeInterval = 5,
        _ condition: @escaping @Sendable () async -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if await condition() {
                return true
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return await condition()
    }

    @Test("OcxUsageMapper.applyingPricing allocates day supplement, unpriced tokens, and deepseek actualSpend once across duplicate model rows")
    func ocxUsageMapperDeduplicatesDuplicateModelRows() throws {
        let duplicateSupplementJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 4, "inputTokens": 4000000, "outputTokens": 0, "totalTokens": 4000000 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 1000000,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }]
            },
            {
              "date": "2026-12-02", "requests": 3, "totalTokens": 3000000,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 3, "inputTokens": 3000000, "outputTokens": 0, "totalTokens": 3000000 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 },
            { "provider": "zai", "model": "glm-5.4", "requests": 3, "inputTokens": 3000000, "outputTokens": 0, "totalTokens": 3000000 }
          ],
          "providers": [
            { "provider": "zai", "requests": 4, "inputTokens": 4000000, "outputTokens": 0, "totalTokens": 4000000 }
          ]
        }
        """
        let suppReport = try OcxUsageMapper.map(jsonData: Data(duplicateSupplementJSON.utf8), expectedRange: .sevenDays)
        #expect(suppReport.models.count == 2)
        let modelSuppSum = suppReport.models.reduce(0.0) { $0 + $1.supplementedCostUsd }
        let modelCostSum = suppReport.models.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        #expect(abs(modelSuppSum - 5.60) < 1e-9)
        #expect(abs(modelCostSum - 5.60) < 1e-9)
        #expect(abs(suppReport.models[0].supplementedCostUsd - 1.40) < 1e-9)
        #expect(abs(suppReport.models[1].supplementedCostUsd - 4.20) < 1e-9)
        #expect(abs((suppReport.summary.estimatedCostUsd ?? 0) - 5.60) < 1e-9)
        #expect(abs(suppReport.summary.supplementedCostUsd - 5.60) < 1e-9)
        #expect(abs((suppReport.providers[0].estimatedCostUsd ?? 0) - 5.60) < 1e-9)
        let mergedSupp = UsageMerger.mergeModels(suppReport.models)
        #expect(mergedSupp.count == 1)
        #expect(abs((mergedSupp[0].estimatedCostUsd ?? 0) - 5.60) < 1e-9)
        #expect(abs(mergedSupp[0].supplementedCostUsd - 5.60) < 1e-9)
        #expect(OcxUsageMapper.applyingPricing(to: suppReport) == suppReport)

        let duplicateUnpricedJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 500, "outputTokens": 0, "totalTokens": 500 },
          "days": [
            {
              "date": "2026-12-01", "requests": 2, "totalTokens": 500,
              "models": [{ "provider": "openai", "model": "unpriced-dup-model", "requests": 2, "inputTokens": 500, "outputTokens": 0, "totalTokens": 500 }]
            }
          ],
          "models": [
            { "provider": "openai", "model": "unpriced-dup-model", "requests": 1, "inputTokens": 200, "outputTokens": 0, "totalTokens": 200 },
            { "provider": "openai", "model": "unpriced-dup-model", "requests": 1, "inputTokens": 300, "outputTokens": 0, "totalTokens": 300 }
          ],
          "providers": [
            { "provider": "openai", "requests": 2, "inputTokens": 500, "outputTokens": 0, "totalTokens": 500 }
          ]
        }
        """
        let unpricedReport = try OcxUsageMapper.map(jsonData: Data(duplicateUnpricedJSON.utf8), expectedRange: .sevenDays)
        #expect(unpricedReport.models.count == 2)
        #expect(unpricedReport.models.reduce(Int64(0)) { $0 + $1.unpricedTokens } == 500)
        #expect(unpricedReport.models[0].unpricedTokens == 200)
        #expect(unpricedReport.models[1].unpricedTokens == 300)
        #expect(unpricedReport.providers[0].unpricedTokens == 500)
        #expect(unpricedReport.summary.unpricedTokens == 500)
        let mergedUnpriced = UsageMerger.mergeModels(unpricedReport.models)
        #expect(mergedUnpriced.count == 1)
        #expect(mergedUnpriced[0].unpricedTokens == 500)
        #expect(OcxUsageMapper.applyingPricing(to: unpricedReport) == unpricedReport)

        let duplicateDeepseekJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 },
          "days": [
            {
              "date": "2026-12-01", "requests": 2, "totalTokens": 1000000,
              "models": [{ "provider": "deepseek", "model": "deepseek-chat", "requests": 2, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 0.75 }]
            }
          ],
          "models": [
            { "provider": "deepseek", "model": "deepseek-chat", "requests": 1, "inputTokens": 400000, "outputTokens": 0, "totalTokens": 400000 },
            { "provider": "deepseek", "model": "deepseek-chat", "requests": 1, "inputTokens": 600000, "outputTokens": 0, "totalTokens": 600000 }
          ],
          "providers": [
            { "provider": "deepseek", "requests": 2, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }
          ]
        }
        """
        let dupUncoveredJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 4, "inputTokens": 4000000, "outputTokens": 0, "totalTokens": 4000000 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 500000,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 500000, "outputTokens": 0, "totalTokens": 500000 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 },
            { "provider": "zai", "model": "glm-5.4", "requests": 3, "inputTokens": 3000000, "outputTokens": 0, "totalTokens": 3000000 }
          ],
          "providers": [
            { "provider": "zai", "requests": 4, "inputTokens": 4000000, "outputTokens": 0, "totalTokens": 4000000 }
          ]
        }
        """
        let dupUncovered = try OcxUsageMapper.map(jsonData: Data(dupUncoveredJSON.utf8), expectedRange: .sevenDays)
        #expect(abs((dupUncovered.summary.estimatedCostUsd ?? 0) - 5.60) < 1e-9)
        #expect(abs(dupUncovered.summary.supplementedCostUsd - 5.60) < 1e-9)
        #expect(abs((dupUncovered.models[0].estimatedCostUsd ?? 0) - 1.40) < 1e-9)
        #expect(abs((dupUncovered.models[1].estimatedCostUsd ?? 0) - 4.20) < 1e-9)
        #expect(abs((dupUncovered.providers[0].estimatedCostUsd ?? 0) - 5.60) < 1e-9)
        #expect(OcxUsageMapper.applyingPricing(to: dupUncovered) == dupUncovered)

        let mixedNativeAndMissingJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 4, "inputTokens": 4000000, "outputTokens": 0, "totalTokens": 4000000, "estimatedCostUsd": 1.40 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 1000000, "estimatedCostUsd": 1.40,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 1.40 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 1.40 },
            { "provider": "zai", "model": "glm-5.4", "requests": 3, "inputTokens": 3000000, "outputTokens": 0, "totalTokens": 3000000 }
          ],
          "providers": [
            { "provider": "zai", "requests": 4, "inputTokens": 4000000, "outputTokens": 0, "totalTokens": 4000000, "estimatedCostUsd": 1.40 }
          ]
        }
        """
        let mixedNativeMissing = try OcxUsageMapper.map(jsonData: Data(mixedNativeAndMissingJSON.utf8), expectedRange: .sevenDays)
        #expect(abs((mixedNativeMissing.models[0].estimatedCostUsd ?? 0) - 1.40) < 1e-9)
        #expect(abs((mixedNativeMissing.models[1].estimatedCostUsd ?? 0) - 4.20) < 1e-9)
        #expect(abs(mixedNativeMissing.models[1].supplementedCostUsd - 4.20) < 1e-9)
        #expect(abs((mixedNativeMissing.summary.estimatedCostUsd ?? 0) - 5.60) < 1e-9)
        #expect(OcxUsageMapper.applyingPricing(to: mixedNativeMissing) == mixedNativeMissing)

        let dsReport = try OcxUsageMapper.map(jsonData: Data(duplicateDeepseekJSON.utf8), expectedRange: .sevenDays)
        let dsModelActual = dsReport.models.reduce(0.0) { $0 + ($1.actualSpendUsd ?? 0) }
        #expect(dsModelActual <= 0.75 + 1e-9)
        #expect((dsReport.summary.actualSpendUsd ?? 0) <= 0.75 + 1e-9)
        #expect(OcxUsageMapper.applyingPricing(to: dsReport) == dsReport)

        let mixedDeepseekJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 0.40 },
          "days": [
            {
              "date": "2026-12-01", "requests": 2, "totalTokens": 1000000, "estimatedCostUsd": 1.00,
              "models": [{ "provider": "deepseek", "model": "deepseek-chat", "requests": 2, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 1.00 }]
            }
          ],
          "models": [
            { "provider": "deepseek", "model": "deepseek-chat", "requests": 1, "inputTokens": 400000, "outputTokens": 0, "totalTokens": 400000, "estimatedCostUsd": 0.40 },
            { "provider": "deepseek", "model": "deepseek-chat", "requests": 1, "inputTokens": 600000, "outputTokens": 0, "totalTokens": 600000 }
          ],
          "providers": [
            { "provider": "deepseek", "requests": 2, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 0.40 }
          ]
        }
        """
        let mixedDs = try OcxUsageMapper.map(jsonData: Data(mixedDeepseekJSON.utf8), expectedRange: .sevenDays)
        #expect(abs((mixedDs.models[0].actualSpendUsd ?? 0) - 0.40) < 1e-9)
        #expect(mixedDs.models[1].actualSpendUsd == nil)
        #expect(abs(mixedDs.models.reduce(0.0) { $0 + ($1.actualSpendUsd ?? 0) } - 0.40) < 1e-9)
        #expect(abs((mixedDs.providers[0].actualSpendUsd ?? 0) - 0.40) < 1e-9)
        #expect(abs((mixedDs.summary.actualSpendUsd ?? 0) - 0.40) < 1e-9)
        #expect(OcxUsageMapper.applyingPricing(to: mixedDs) == mixedDs)

        #expect(OcxUsageMapper.derivedCostAlgorithmVersion == 5)
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SnapshotCacheStore(fileURL: dir.appendingPathComponent("ocx-v2-upgrade.json"))
        let staleV2Cache = AppSnapshotCache(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            savedAt: Date(timeIntervalSince1970: 1_800_000_000),
            ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
            agyAccounts: SourceFetchState(staleAfterSeconds: 600),
            ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
            ocxUsage7d: SourceFetchState(value: dupUncovered, fetchedAt: Date(timeIntervalSince1970: 1_800_000_000), staleAfterSeconds: 600),
            ocxDerivedCostVersion: 2,
            ocxPriceCatalogVersion: ModelPriceCatalog.version
        )
        try store.save(staleV2Cache)
        let upgradedV2 = try #require(store.load())
        #expect(upgradedV2.ocxDerivedCostVersion == OcxUsageMapper.derivedCostAlgorithmVersion)

        let exactHundredJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 200, "outputTokens": 0, "totalTokens": 200, "estimatedCostUsd": 0.14 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 100,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100, "estimatedCostUsd": 0.14 },
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100 }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": 200, "outputTokens": 0, "totalTokens": 200, "estimatedCostUsd": 0.14 }
          ]
        }
        """
        let exactHundred = try OcxUsageMapper.map(jsonData: Data(exactHundredJSON.utf8), expectedRange: .sevenDays)
        let singleDayHundredCost = exactHundred.days[0].supplementedCostUsd
        #expect(abs(singleDayHundredCost - 0.00014) < 1e-12)
        #expect(abs(exactHundred.summary.supplementedCostUsd - singleDayHundredCost) < 1e-12)
        #expect(abs((exactHundred.summary.estimatedCostUsd ?? 0) - (0.14 + singleDayHundredCost)) < 1e-12)
        #expect(abs((exactHundred.providers[0].estimatedCostUsd ?? 0) - (0.14 + singleDayHundredCost)) < 1e-12)
        #expect(OcxUsageMapper.applyingPricing(to: exactHundred) == exactHundred)

        let unpricedMixedHundredJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 200, "outputTokens": 0, "totalTokens": 200, "estimatedCostUsd": 0.14 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 100,
              "models": [{ "provider": "openai", "model": "unpriced-mixed-model", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100 }]
            }
          ],
          "models": [
            { "provider": "openai", "model": "unpriced-mixed-model", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100, "estimatedCostUsd": 0.14 },
            { "provider": "openai", "model": "unpriced-mixed-model", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100 }
          ],
          "providers": [
            { "provider": "openai", "requests": 2, "inputTokens": 200, "outputTokens": 0, "totalTokens": 200, "estimatedCostUsd": 0.14 }
          ]
        }
        """
        let unpricedMixed = try OcxUsageMapper.map(jsonData: Data(unpricedMixedHundredJSON.utf8), expectedRange: .sevenDays)
        #expect(unpricedMixed.models.reduce(Int64(0)) { $0 + $1.unpricedTokens } == 100)
        #expect(unpricedMixed.summary.unpricedTokens == 100)
        #expect(OcxUsageMapper.applyingPricing(to: unpricedMixed) == unpricedMixed)

        let fiveMaxRowsJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 5, "inputTokens": 9223372036854775807, "outputTokens": 9223372036854775807, "totalTokens": 9223372036854775807 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 1,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "totalTokens": 1 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 9223372036854775807, "outputTokens": 9223372036854775807, "totalTokens": 9223372036854775807 },
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 9223372036854775807, "outputTokens": 9223372036854775807, "totalTokens": 9223372036854775807 },
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 9223372036854775807, "outputTokens": 9223372036854775807, "totalTokens": 9223372036854775807 },
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 9223372036854775807, "outputTokens": 9223372036854775807, "totalTokens": 9223372036854775807 },
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 9223372036854775807, "outputTokens": 9223372036854775807, "totalTokens": 9223372036854775807 }
          ],
          "providers": [
            { "provider": "zai", "requests": 5, "inputTokens": 9223372036854775807, "outputTokens": 9223372036854775807, "totalTokens": 9223372036854775807 }
          ]
        }
        """
        let fiveMax = try OcxUsageMapper.map(jsonData: Data(fiveMaxRowsJSON.utf8), expectedRange: .sevenDays)
        #expect(fiveMax.models.count == 5)
        #expect((fiveMax.summary.estimatedCostUsd ?? 0).isFinite)

        let pricedMissingBreakdownJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 100, "outputTokens": 0, "totalTokens": 200, "estimatedCostUsd": 0.14 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 100, "estimatedCostUsd": 0.14,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "totalTokens": 100, "estimatedCostUsd": 0.14 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "totalTokens": 100, "estimatedCostUsd": 0.14 },
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100 }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": 100, "outputTokens": 0, "totalTokens": 200, "estimatedCostUsd": 0.14 }
          ]
        }
        """
        let pricedMissingBreakdown = try OcxUsageMapper.map(jsonData: Data(pricedMissingBreakdownJSON.utf8), expectedRange: .sevenDays)
        #expect(abs(pricedMissingBreakdown.summary.supplementedCostUsd - singleDayHundredCost) < 1e-12)
        #expect(abs((pricedMissingBreakdown.summary.estimatedCostUsd ?? 0) - (0.14 + singleDayHundredCost)) < 1e-12)
        #expect(abs(pricedMissingBreakdown.models[1].supplementedCostUsd - singleDayHundredCost) < 1e-12)
        #expect(pricedMissingBreakdown.summary.unpricedTokens == 0)
        #expect(OcxUsageMapper.applyingPricing(to: pricedMissingBreakdown) == pricedMissingBreakdown)

        let pricedMissingBreakdownConstrainedJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 100, "outputTokens": 0, "totalTokens": 200, "estimatedCostUsd": 0.14 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 150, "estimatedCostUsd": 0.14,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "totalTokens": 150, "estimatedCostUsd": 0.14 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "totalTokens": 100, "estimatedCostUsd": 0.14 },
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100 }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": 100, "outputTokens": 0, "totalTokens": 200, "estimatedCostUsd": 0.14 }
          ]
        }
        """
        let constrainedMissingBreakdown = try OcxUsageMapper.map(jsonData: Data(pricedMissingBreakdownConstrainedJSON.utf8), expectedRange: .sevenDays)
        #expect(abs(constrainedMissingBreakdown.summary.supplementedCostUsd - (singleDayHundredCost * 0.5)) < 1e-12)
        #expect(abs((constrainedMissingBreakdown.summary.estimatedCostUsd ?? 0) - (0.14 + singleDayHundredCost * 0.5)) < 1e-12)
        #expect(OcxUsageMapper.applyingPricing(to: constrainedMissingBreakdown) == constrainedMissingBreakdown)

        let pricedMissingBreakdownAlreadyCoveredJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 100, "outputTokens": 0, "totalTokens": 200, "estimatedCostUsd": 0.14 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 100, "estimatedCostUsd": 0.14,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "totalTokens": 100, "estimatedCostUsd": 0.14 }]
            },
            {
              "date": "2026-12-02", "requests": 1, "totalTokens": 100,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "totalTokens": 100, "estimatedCostUsd": 0.14 },
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100 }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": 100, "outputTokens": 0, "totalTokens": 200, "estimatedCostUsd": 0.14 }
          ]
        }
        """
        let alreadyCoveredMissingBreakdown = try OcxUsageMapper.map(jsonData: Data(pricedMissingBreakdownAlreadyCoveredJSON.utf8), expectedRange: .sevenDays)
        #expect(abs(alreadyCoveredMissingBreakdown.summary.supplementedCostUsd - singleDayHundredCost) < 1e-12)
        #expect(abs((alreadyCoveredMissingBreakdown.summary.estimatedCostUsd ?? 0) - (0.14 + singleDayHundredCost)) < 1e-12)
        #expect(OcxUsageMapper.applyingPricing(to: alreadyCoveredMissingBreakdown) == alreadyCoveredMissingBreakdown)

        let splitIORangeMissingDayBreakdownJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 100, "outputTokens": 100, "totalTokens": 200, "estimatedCostUsd": 0.14 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 100, "estimatedCostUsd": 0.14,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "totalTokens": 100, "estimatedCostUsd": 0.14 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 0, "outputTokens": 100, "totalTokens": 100, "estimatedCostUsd": 0.14 },
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100 }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": 100, "outputTokens": 100, "totalTokens": 200, "estimatedCostUsd": 0.14 }
          ]
        }
        """
        let splitIORangeMissingDay = try OcxUsageMapper.map(jsonData: Data(splitIORangeMissingDayBreakdownJSON.utf8), expectedRange: .sevenDays)
        #expect(abs(splitIORangeMissingDay.summary.supplementedCostUsd - singleDayHundredCost) < 1e-12)
        #expect(abs((splitIORangeMissingDay.summary.estimatedCostUsd ?? 0) - (0.14 + singleDayHundredCost)) < 1e-12)
        #expect(splitIORangeMissingDay.summary.unpricedTokens == 0)
        #expect(OcxUsageMapper.applyingPricing(to: splitIORangeMissingDay) == splitIORangeMissingDay)

        let splitIORangeConstrainedDayJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 100, "outputTokens": 100, "totalTokens": 200, "estimatedCostUsd": 0.14 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 150, "estimatedCostUsd": 0.14,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "totalTokens": 150, "estimatedCostUsd": 0.14 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 0, "outputTokens": 100, "totalTokens": 100, "estimatedCostUsd": 0.14 },
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 100, "outputTokens": 0, "totalTokens": 100 }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": 100, "outputTokens": 100, "totalTokens": 200, "estimatedCostUsd": 0.14 }
          ]
        }
        """
        let splitIORangeConstrainedDay = try OcxUsageMapper.map(jsonData: Data(splitIORangeConstrainedDayJSON.utf8), expectedRange: .sevenDays)
        #expect(abs(splitIORangeConstrainedDay.summary.supplementedCostUsd - (singleDayHundredCost * 0.5)) < 1e-12)
        #expect(abs((splitIORangeConstrainedDay.summary.estimatedCostUsd ?? 0) - (0.14 + singleDayHundredCost * 0.5)) < 1e-12)
        #expect(OcxUsageMapper.applyingPricing(to: splitIORangeConstrainedDay) == splitIORangeConstrainedDay)
    }

    @Test("CodexRolloutReader requires full fingerprint match and rejects cache on shrunk, replaced, or unverifiable files")
    func codexRolloutReaderRequiresFullFingerprintOnFailure() async throws {
        let dir = try createTempDir()
        let codexDir = dir.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/07", isDirectory: true)
        let lockedSubdir = codexDir.appendingPathComponent("sessions/2026/08", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lockedSubdir, withIntermediateDirectories: true)

        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedSubdir.path)
            try? FileManager.default.removeItem(at: dir)
        }

        let utc = try #require(TimeZone(identifier: "UTC"))
        let smallFile = sessionsDir.appendingPathComponent("small.jsonl")
        let replacedFile = lockedSubdir.appendingPathComponent("replaced.jsonl")
        try tokenLines(timestamp: "2026-07-24T10:00:00Z", input: 100, output: 20).write(to: smallFile, atomically: true, encoding: .utf8)
        let initialReplacedBody = tokenLines(timestamp: "2026-07-24T10:02:00Z", input: 200, output: 40)
        try initialReplacedBody.write(to: replacedFile, atomically: true, encoding: .utf8)

        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        try writeThreadsDB(
            at: dbPath,
            rows: [
                ("t1", smallFile.path, 1_784_887_200, 1_784_887_260, 120, "gpt-5.6-sol"),
                ("t2", replacedFile.path, 1_784_887_200, 1_784_887_320, 240, "gpt-5.6-sol")
            ]
        )

        let limitedReader = CodexRolloutReader(
            databasePath: dbPath,
            homeDirectory: dir.path,
            timeZone: utc,
            maxDecompressedBytesPerFile: 700
        )
        let first = try await limitedReader.scan(cutoffDate: nil)
        #expect(first.summary.hasPartialFailure == false)
        #expect(first.summary.totals.nonCachedInputTokens == 300)
        #expect(first.summary.totals.outputTokens == 60)
        #expect(first.updatedCache.count == 2)

        try tokenLines(timestamp: "2026-07-24T10:00:00Z", input: 150, output: 30).write(to: smallFile, atomically: true, encoding: .utf8)
        let padding = String(repeating: " ", count: 900)
        let oversizedReplacement = "{\"timestamp\":\"2026-07-24T10:03:00Z\",\"type\":\"session_meta\",\"payload\":{\"note\":\"\(padding)\"}}\n"
            + tokenLines(timestamp: "2026-07-24T10:04:00Z", input: 50, output: 10)
        try oversizedReplacement.write(to: replacedFile, atomically: true, encoding: .utf8)

        let afterReplaceFail = try await limitedReader.scan(cutoffDate: nil, cachedEntries: first.updatedCache)
        #expect(afterReplaceFail.summary.overLimitFileCount == 1)
        #expect(afterReplaceFail.summary.hasPartialFailure == true)
        #expect(afterReplaceFail.summary.totals.nonCachedInputTokens == 150)
        #expect(afterReplaceFail.summary.totals.outputTokens == 30)
        #expect(afterReplaceFail.summary.totals.requests == 1)
        #expect(afterReplaceFail.updatedCache.count == 1)

        try initialReplacedBody.write(to: replacedFile, atomically: true, encoding: .utf8)
        let secondValid = try await limitedReader.scan(cutoffDate: nil)
        #expect(secondValid.summary.totals.nonCachedInputTokens == 350)

        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: lockedSubdir.path)
        let unverifiable = try await limitedReader.scan(cutoffDate: nil, cachedEntries: secondValid.updatedCache)
        #expect(unverifiable.summary.failedFileCount == 1)
        #expect(unverifiable.summary.hasPartialFailure == true)
        #expect(unverifiable.summary.totals.nonCachedInputTokens == 150)
        #expect(unverifiable.updatedCache.count == 1)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedSubdir.path)
        let recovered = try await limitedReader.scan(cutoffDate: nil, cachedEntries: unverifiable.updatedCache)
        #expect(recovered.summary.hasPartialFailure == false)
        #expect(recovered.summary.totals.nonCachedInputTokens == 350)
        #expect(recovered.summary.totals.outputTokens == 70)
    }

    @Test("Disabling ocx clears codex cutoff, runs unbounded incremental rescan, and re-enabling restores cutoff")
    func disablingOcxClearsCutoffAndRescansCodex() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let utc = try #require(TimeZone(identifier: "UTC"))
        let clock = MutableDateBox(Date(timeIntervalSince1970: 1_785_369_600))
        let binDir = dir.appendingPathComponent("bin", isDirectory: true)
        try createExecutable(at: binDir.appendingPathComponent("ocx"))

        let codexDir = dir.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/07", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)

        let preFile = sessionsDir.appendingPathComponent("pre.jsonl")
        let postFile = sessionsDir.appendingPathComponent("post.jsonl")
        try tokenLines(timestamp: "2026-07-24T10:00:00Z", input: 100, output: 20).write(to: preFile, atomically: true, encoding: .utf8)
        try tokenLines(timestamp: "2026-07-28T10:00:00Z", input: 300, output: 60).write(to: postFile, atomically: true, encoding: .utf8)

        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        let preSec: Int64 = 1_784_887_200
        let postSec: Int64 = 1_785_232_800
        try writeThreadsDB(
            at: dbPath,
            rows: [
                ("pre", preFile.path, preSec, preSec + 60, 120, "gpt-5.6-sol"),
                ("post", postFile.path, postSec, postSec + 60, 360, "gpt-5.6-sol")
            ]
        )

        let emptyAgyDir = dir.appendingPathComponent("empty-agy").path
        try FileManager.default.createDirectory(atPath: emptyAgyDir, withIntermediateDirectories: true)

        let locator = ToolLocator(
            homeDirectory: dir.path,
            extraBinDirectories: [binDir.path],
            zstdDirectories: [binDir.path],
            shellFallbackRunner: { _ in nil }
        )
        let ocxClient = ControlledOcxClient(fixedAllFirstDay: "2026-07-26", fixedTimeZoneID: "UTC", clock: clock)
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            commandRunner: CommandRunner(locator: locator),
            ocxClient: ocxClient,
            agyClient: ControlledAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dbPath),
            codexRolloutReader: CodexRolloutReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [emptyAgyDir]),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-ai.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("cache.json")),
            nowProvider: { clock.value }
        )

        let cutoff26 = try #require(TimestampNormalizer.startOfDay(dateString: "2026-07-26", timeZone: utc))
        await coordinator.refreshOcxUsage(range: .all)
        await coordinator.refreshHistoryLazily(force: true)

        let readyPre = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return !s.codexTokenHistory.isRefreshing
                && !s.codexHistory.isRefreshing
                && s.codexTokenHistory.value?.cutoffDate == cutoff26
        }
        #expect(readyPre)

        let snapEnabled = await coordinator.currentSnapshot()
        #expect(snapEnabled.lastKnownCodexCutoff == cutoff26)
        #expect(snapEnabled.codexTokenHistory.value?.scanUpperBound == cutoff26)
        #expect(snapEnabled.codexTokenHistory.value?.threadCount == 1)
        #expect(snapEnabled.codexTokenHistory.value?.totals.nonCachedInputTokens == 100)
        #expect(snapEnabled.codexHistory.value?.cutoffDate == cutoff26)
        #expect(snapEnabled.codexHistory.value?.threadCount == 1)

        await coordinator.updatePreferences(UserPreferences(disabledSources: [.ocx]))
        let readyUnbounded = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return !s.codexTokenHistory.isRefreshing
                && !s.codexHistory.isRefreshing
                && s.codexTokenHistory.value?.scanUpperBound == nil
                && s.codexTokenHistory.value?.threadCount == 2
                && s.codexHistory.value?.threadCount == 2
        }
        #expect(readyUnbounded)

        let snapDisabled = await coordinator.currentSnapshot()
        #expect(snapDisabled.lastKnownCodexCutoff == nil)
        #expect(snapDisabled.codexTokenHistory.value?.cutoffDate == nil)
        #expect(snapDisabled.codexTokenHistory.value?.totals.nonCachedInputTokens == 400)
        #expect(snapDisabled.codexTokenHistory.value?.totals.outputTokens == 80)
        #expect((snapDisabled.codexTokenHistory.value?.reusedCachedFileCount ?? 0) >= 1)
        #expect(snapDisabled.codexHistory.value?.cutoffDate == .distantFuture)
        #expect(snapDisabled.codexHistory.value?.threadCount == 2)

        await coordinator.updatePreferences(UserPreferences(disabledSources: []))
        let readyRestored = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return !s.codexTokenHistory.isRefreshing
                && !s.codexHistory.isRefreshing
                && s.ocxUsageAll.value != nil
                && s.codexTokenHistory.value?.cutoffDate == cutoff26
                && s.codexTokenHistory.value?.threadCount == 1
        }
        #expect(readyRestored)

        let snapRestored = await coordinator.currentSnapshot()
        #expect(snapRestored.lastKnownCodexCutoff == cutoff26)
        #expect(snapRestored.codexTokenHistory.value?.cutoffDate == cutoff26)
        #expect(snapRestored.codexTokenHistory.value?.totals.nonCachedInputTokens == 100)
        #expect(snapRestored.codexTokenHistory.value?.totals.outputTokens == 20)
        #expect(snapRestored.codexHistory.value?.cutoffDate == cutoff26)
        #expect(snapRestored.codexHistory.value?.threadCount == 1)
    }

    @Test("Disabled source discards in-flight commits and superseded token writes across sources")
    func disabledSourceDiscardsInFlightWrites() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let utc = try #require(TimeZone(identifier: "UTC"))
        let clock = MutableDateBox(Date(timeIntervalSince1970: 1_785_369_600))
        let binDir = dir.appendingPathComponent("bin", isDirectory: true)
        try createExecutable(at: binDir.appendingPathComponent("ocx"))
        try createExecutable(at: binDir.appendingPathComponent("agy"))

        let codexDir = dir.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/07", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
        let rolloutFile = sessionsDir.appendingPathComponent("r1.jsonl")
        try tokenLines(timestamp: "2026-07-24T10:00:00Z", input: 100, output: 20).write(to: rolloutFile, atomically: true, encoding: .utf8)
        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        try writeThreadsDB(
            at: dbPath,
            rows: [("t1", rolloutFile.path, 1_784_887_200, 1_784_887_260, 120, "gpt-5.6-sol")]
        )

        let emptyAgyDir = dir.appendingPathComponent("empty-agy").path
        try FileManager.default.createDirectory(atPath: emptyAgyDir, withIntermediateDirectories: true)

        let locator = ToolLocator(
            homeDirectory: dir.path,
            extraBinDirectories: [binDir.path],
            zstdDirectories: [binDir.path],
            shellFallbackRunner: { _ in nil }
        )
        let ocxClient = ControlledOcxClient(fixedAllFirstDay: "2026-07-26", fixedTimeZoneID: "UTC", clock: clock)
        let agyClient = ControlledAgyClient()
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            commandRunner: CommandRunner(locator: locator),
            ocxClient: ocxClient,
            agyClient: agyClient,
            codexReader: CodexHistoryReader(databasePath: dbPath),
            codexRolloutReader: CodexRolloutReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [emptyAgyDir]),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-ai.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("cache-inflight.json")),
            nowProvider: { clock.value }
        )

        await ocxClient.suspendNextAccountFetch()
        await ocxClient.suspendNextUsageFetch()
        await agyClient.suspendNextFetch()

        let inFlightTask = Task {
            await coordinator.refreshNow(
                activeTab: .usage,
                visibleUsageRange: .today,
                visibleUsageSurface: .all,
                includeHistory: false
            )
        }

        let pausedBoth = await waitUntil {
            let ocxSuspended = await ocxClient.suspendedCount
            let agySuspended = await agyClient.suspendedCount
            return ocxSuspended == 2 && agySuspended == 1
        }
        #expect(pausedBoth)

        await coordinator.updatePreferences(UserPreferences(disabledSources: [.ocx, .agy]))
        await ocxClient.releaseAll()
        await agyClient.releaseAll()
        await inFlightTask.value

        let snapAfterDisable = await coordinator.currentSnapshot()
        #expect(snapAfterDisable.sourceAvailability.availability[.ocx] == .disabled)
        #expect(snapAfterDisable.sourceAvailability.availability[.agy] == .disabled)
        #expect(snapAfterDisable.ocxAccounts.value == nil)
        #expect(snapAfterDisable.ocxAccounts.lastError == nil)
        #expect(snapAfterDisable.ocxAccounts.isRefreshing == false)
        #expect(snapAfterDisable.ocxUsageToday.value == nil)
        #expect(snapAfterDisable.ocxUsageToday.isRefreshing == false)
        #expect(snapAfterDisable.ocxUsageAll.value == nil)
        #expect(snapAfterDisable.ocxUsageAll.isRefreshing == false)
        #expect(snapAfterDisable.agyAccounts.value == nil)
        #expect(snapAfterDisable.agyAccounts.lastError == nil)
        #expect(snapAfterDisable.agyAccounts.isRefreshing == false)

        await coordinator.updatePreferences(UserPreferences(disabledSources: []))
        let settledBeforeRace = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return !s.ocxAccounts.isRefreshing && !s.ocxUsageAll.isRefreshing
        }
        #expect(settledBeforeRace)

        await ocxClient.setAccountDisplayName("stale-ocx-account")
        await ocxClient.suspendNextAccountFetch()
        let staleAccountTask = Task {
            await coordinator.refreshOcxAccounts(deepProbe: false)
        }
        let staleEntered = await waitUntil {
            await ocxClient.suspendedCount == 1
        }
        #expect(staleEntered)

        await coordinator.updatePreferences(UserPreferences(disabledSources: [.ocx]))
        await ocxClient.setAccountDisplayName("fresh-ocx-account")
        await coordinator.updatePreferences(UserPreferences(disabledSources: []))

        let freshCommitted = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return s.ocxAccounts.value?.first?.displayName == "fresh-ocx-account" && !s.ocxAccounts.isRefreshing
        }
        #expect(freshCommitted)

        await ocxClient.releaseAll()
        await staleAccountTask.value

        let snapAfterStaleResume = await coordinator.currentSnapshot()
        #expect(snapAfterStaleResume.ocxAccounts.value?.first?.displayName == "fresh-ocx-account")
        #expect(snapAfterStaleResume.ocxAccounts.lastError == nil)

        await coordinator.updatePreferences(UserPreferences(disabledSources: []))
        let historyTask = Task {
            await coordinator.refreshHistoryLazily(force: true)
        }
        await coordinator.updatePreferences(UserPreferences(disabledSources: [.codex, .claude, .agy, .cursor]))
        await historyTask.value

        let snapHistoryDisabled = await coordinator.currentSnapshot()
        #expect(snapHistoryDisabled.codexHistory.value == nil)
        #expect(snapHistoryDisabled.codexHistory.isRefreshing == false)
        #expect(snapHistoryDisabled.codexTokenHistory.value == nil)
        #expect(snapHistoryDisabled.codexTokenHistory.isRefreshing == false)
        #expect(snapHistoryDisabled.claudeHistory.value == nil)
        #expect(snapHistoryDisabled.agyHistory.value == nil)
        #expect(snapHistoryDisabled.agyTokenHistory.value == nil)
        #expect(snapHistoryDisabled.cursorHistory.value == nil)
    }

    @Test("RefreshCoordinator aggregates partial codex rollout failures per file without batch rollback or resurrecting deleted threads")
    func coordinatorPerFilePartialFailureDoesNotRollbackOrResurrect() async throws {
        let dir = try createTempDir()
        let codexDir = dir.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/07", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)

        let r1 = sessionsDir.appendingPathComponent("r1.jsonl")
        let r2 = sessionsDir.appendingPathComponent("r2.jsonl")
        let r3 = sessionsDir.appendingPathComponent("r3.jsonl")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: r2.path)
            try? FileManager.default.removeItem(at: dir)
        }

        try tokenLines(timestamp: "2026-07-24T10:00:00Z", input: 100, output: 20).write(to: r1, atomically: true, encoding: .utf8)
        try tokenLines(timestamp: "2026-07-24T11:00:00Z", input: 200, output: 40).write(to: r2, atomically: true, encoding: .utf8)
        try tokenLines(timestamp: "2026-07-24T12:00:00Z", input: 400, output: 80).write(to: r3, atomically: true, encoding: .utf8)

        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        try writeThreadsDB(
            at: dbPath,
            rows: [
                ("t1", r1.path, 1_784_887_200, 1_784_887_260, 120, "gpt-5.6-sol"),
                ("t2", r2.path, 1_784_890_800, 1_784_890_860, 240, "gpt-5.6-sol"),
                ("t3", r3.path, 1_784_894_400, 1_784_894_460, 480, "gpt-5.6-sol")
            ]
        )

        let emptyAgyDir = dir.appendingPathComponent("empty-agy").path
        try FileManager.default.createDirectory(atPath: emptyAgyDir, withIntermediateDirectories: true)
        let utc = try #require(TimeZone(identifier: "UTC"))
        let clock = MutableDateBox(Date(timeIntervalSince1970: 1_785_369_600))
        let locator = ToolLocator(
            homeDirectory: dir.path,
            extraBinDirectories: [],
            zstdDirectories: [],
            shellFallbackRunner: { _ in nil }
        )

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(disabledSources: [.ocx]),
            commandRunner: CommandRunner(locator: locator),
            ocxClient: ControlledOcxClient(fixedAllFirstDay: "2026-07-26", fixedTimeZoneID: "UTC", clock: clock),
            agyClient: ControlledAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dbPath),
            codexRolloutReader: CodexRolloutReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [emptyAgyDir]),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-ai.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("cache-perfile.json")),
            nowProvider: { clock.value }
        )

        await coordinator.refreshHistoryLazily(force: true)
        let firstReady = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return !s.codexTokenHistory.isRefreshing && s.codexTokenHistory.value != nil
        }
        #expect(firstReady)

        let firstSnap = await coordinator.currentSnapshot()
        #expect(firstSnap.codexTokenHistory.value?.hasPartialFailure == false)
        #expect(firstSnap.codexTokenHistory.value?.totals.nonCachedInputTokens == 700)
        #expect(firstSnap.codexTokenHistory.value?.totals.outputTokens == 140)
        #expect(firstSnap.codexTokenHistory.value?.totals.requests == 3)

        try tokenLines(timestamp: "2026-07-24T10:05:00Z", input: 150, output: 30).write(to: r1, atomically: true, encoding: .utf8)
        let r2Replacement = tokenLines(timestamp: "2026-07-24T11:05:00Z", input: 500, output: 100)
        try r2Replacement.write(to: r2, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: r2.path)
        try FileManager.default.removeItem(at: r3)
        try writeThreadsDB(
            at: dbPath,
            rows: [
                ("t1", r1.path, 1_784_887_200, 1_784_887_500, 180, "gpt-5.6-sol"),
                ("t2", r2.path, 1_784_890_800, 1_784_891_100, 600, "gpt-5.6-sol")
            ]
        )
        let bumpedDBTime = Date(timeIntervalSince1970: 1_785_370_000)
        try FileManager.default.setAttributes([.modificationDate: bumpedDBTime], ofItemAtPath: dbPath)
        clock.advance(by: 600)

        await coordinator.refreshHistoryLazily(force: true)
        let partialReady = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return !s.codexTokenHistory.isRefreshing && s.codexTokenHistory.value?.hasPartialFailure == true
        }
        #expect(partialReady)

        let partialSnap = await coordinator.currentSnapshot()
        #expect(partialSnap.codexTokenHistory.value?.failedFileCount == 1)
        #expect(partialSnap.codexTokenHistory.value?.totals.nonCachedInputTokens == 150)
        #expect(partialSnap.codexTokenHistory.value?.totals.outputTokens == 30)
        #expect(partialSnap.codexTokenHistory.value?.totals.requests == 1)
        #expect(partialSnap.codexTokenHistory.value?.threadCount == 2)

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: r2.path)
        clock.advance(by: 600)
        await coordinator.refreshHistoryLazily(force: true)
        let recoveredReady = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return !s.codexTokenHistory.isRefreshing
                && s.codexTokenHistory.value?.hasPartialFailure == false
                && s.codexTokenHistory.value?.totals.nonCachedInputTokens == 650
        }
        #expect(recoveredReady)

        let recoveredSnap = await coordinator.currentSnapshot()
        #expect(recoveredSnap.codexTokenHistory.value?.totals.outputTokens == 130)
        #expect(recoveredSnap.codexTokenHistory.value?.totals.requests == 2)
    }

    @Test("Re-enabling ocx does not double count when ocx today arrives early or ocx all fails until cutoff recovers")
    func reEnablingOcxPreventsOverlapUntilCutoffRecovers() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let utc = try #require(TimeZone(identifier: "UTC"))
        let now28 = Date(timeIntervalSince1970: 1_785_240_000)
        let clock = MutableDateBox(now28)
        let binDir = dir.appendingPathComponent("bin", isDirectory: true)
        try createExecutable(at: binDir.appendingPathComponent("ocx"))

        let codexDir = dir.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/07", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)

        let preFile = sessionsDir.appendingPathComponent("pre.jsonl")
        let todayFile = sessionsDir.appendingPathComponent("today.jsonl")
        try tokenLines(timestamp: "2026-07-24T10:00:00Z", input: 100, output: 20).write(to: preFile, atomically: true, encoding: .utf8)
        try tokenLines(timestamp: "2026-07-28T10:00:00Z", input: 300, output: 60).write(to: todayFile, atomically: true, encoding: .utf8)

        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        let preSec: Int64 = 1_784_887_200
        let postSec: Int64 = 1_785_232_800
        try writeThreadsDB(
            at: dbPath,
            rows: [
                ("pre", preFile.path, preSec, preSec + 60, 120, "gpt-5.6-sol"),
                ("today", todayFile.path, postSec, postSec + 60, 360, "gpt-5.6-sol")
            ]
        )

        let emptyAgyDir = dir.appendingPathComponent("empty-agy").path
        try FileManager.default.createDirectory(atPath: emptyAgyDir, withIntermediateDirectories: true)

        let locator = ToolLocator(
            homeDirectory: dir.path,
            extraBinDirectories: [binDir.path],
            zstdDirectories: [binDir.path],
            shellFallbackRunner: { _ in nil }
        )
        let ocxClient = ControlledOcxClient(fixedAllFirstDay: "2026-07-26", fixedTimeZoneID: "UTC", clock: clock)
        await ocxClient.setTodayReportTokens(input: 300, output: 60, unpriced: 360, windowStart: Date(timeIntervalSince1970: 1_785_196_800))
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(disabledSources: [.ocx]),
            commandRunner: CommandRunner(locator: locator),
            ocxClient: ocxClient,
            agyClient: ControlledAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dbPath),
            codexRolloutReader: CodexRolloutReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [emptyAgyDir]),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-ai.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("cache-reenable-overlap.json")),
            nowProvider: { clock.value }
        )

        await coordinator.refreshHistoryLazily(force: true)
        let unboundedReady = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return !s.codexTokenHistory.isRefreshing && s.codexTokenHistory.value?.totals.nonCachedInputTokens == 400
        }
        #expect(unboundedReady)

        await ocxClient.setFailAllUsage(true)
        await coordinator.updatePreferences(UserPreferences(disabledSources: []))

        let todayArrivedAllFailed = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return s.ocxUsageToday.value != nil && s.ocxUsageAll.lastError != nil && !s.ocxUsageAll.isRefreshing
        }
        #expect(todayArrivedAllFailed)

        let intermediateSnap = await coordinator.currentSnapshot()
        #expect(intermediateSnap.lastKnownCodexCutoff == nil)
        #expect(intermediateSnap.ocxUsageAll.value == nil)

        let combinedTodayBeforeCutoff = OverviewReport.build(
            ocx: intermediateSnap.ocxUsageToday.value,
            codex: intermediateSnap.codexTokenHistory.value,
            claude: nil,
            agy: nil,
            range: .today,
            sourceFilter: .all,
            now: now28,
            timeZone: utc,
            ocxFallbackWindowStart: intermediateSnap.ocxUsageToday.value?.snapshotWindowStart,
            ocxAllReport: intermediateSnap.ocxUsageAll.value,
            fallbackCodexCutoff: intermediateSnap.lastKnownCodexCutoff
        )
        #expect(combinedTodayBeforeCutoff.summary.totalTokens == 360)
        #expect(!combinedTodayBeforeCutoff.participatingSources.contains(.ocx))
        #expect(combinedTodayBeforeCutoff.participatingSources.contains(.codex))

        let ocxOnlyTab = OverviewReport.build(
            ocx: intermediateSnap.ocxUsageToday.value,
            codex: intermediateSnap.codexTokenHistory.value,
            claude: nil,
            agy: nil,
            range: .today,
            sourceFilter: .ocx,
            now: now28,
            timeZone: utc,
            ocxFallbackWindowStart: intermediateSnap.ocxUsageToday.value?.snapshotWindowStart,
            ocxAllReport: intermediateSnap.ocxUsageAll.value,
            fallbackCodexCutoff: intermediateSnap.lastKnownCodexCutoff
        )
        #expect(ocxOnlyTab.summary.totalTokens == 360)

        let companionIntermediate = CompanionSnapshotProjector.project(
            snapshot: intermediateSnap,
            preferences: UserPreferences(),
            now: now28,
            timeZone: utc
        )
        #expect(companionIntermediate.usage(for: .today)?.totalTokens == 360)
        #expect(companionIntermediate.usage(for: .all)?.totalTokens == 480)

        let firstCoveredDay = try #require(TimestampNormalizer.startOfDay(dateString: "2026-07-28", timeZone: utc))
        await ocxClient.setFailAllUsage(false)
        await coordinator.refreshOcxUsage(range: .all)

        let recoveredSnap = await coordinator.currentSnapshot()
        #expect(recoveredSnap.lastKnownCodexCutoff == firstCoveredDay)
        #expect(recoveredSnap.ocxUsageAll.value != nil)

        let combinedTodayAfterCutoff = OverviewReport.build(
            ocx: recoveredSnap.ocxUsageToday.value,
            codex: recoveredSnap.codexTokenHistory.value,
            claude: nil,
            agy: nil,
            range: .today,
            sourceFilter: .all,
            now: now28,
            timeZone: utc,
            ocxFallbackWindowStart: recoveredSnap.ocxUsageToday.value?.snapshotWindowStart,
            ocxAllReport: recoveredSnap.ocxUsageAll.value,
            fallbackCodexCutoff: recoveredSnap.lastKnownCodexCutoff
        )
        #expect(combinedTodayAfterCutoff.summary.totalTokens == 360)
        #expect(combinedTodayAfterCutoff.participatingSources == [.ocx])

        let combinedAllAfterCutoff = OverviewReport.build(
            ocx: recoveredSnap.ocxUsageAll.value,
            codex: recoveredSnap.codexTokenHistory.value,
            claude: nil,
            agy: nil,
            range: .all,
            sourceFilter: .all,
            now: now28,
            timeZone: utc,
            ocxFallbackWindowStart: recoveredSnap.ocxUsageToday.value?.snapshotWindowStart,
            ocxAllReport: recoveredSnap.ocxUsageAll.value,
            fallbackCodexCutoff: recoveredSnap.lastKnownCodexCutoff
        )
        #expect(combinedAllAfterCutoff.summary.totalTokens == 480)
    }

    @Test("Rapid disable and re-enable discards stale availability probes via per-source generation")
    func rapidToggleDiscardsStaleAvailabilityProbes() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let binDir = dir.appendingPathComponent("scripts", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        let fakeOcx = binDir.appendingPathComponent("ocx")
        let fakeAgy = binDir.appendingPathComponent("agy")

        try """
        #!/bin/sh
        if [ "$1" = "account" ]; then
          printf '{"accounts":[{"id":"cli-1","provider":"openai","type":"codexPool","label":"FreshCLIAccount","active":true}]}\n'
        else
          printf '{"range":"today","summary":{"requests":1,"totalTokens":10},"days":[]}\n'
        fi
        """.write(to: fakeOcx, atomically: true, encoding: .utf8)
        let fakeAgyData = Data([0xCF, 0xFA, 0xED, 0xFE, 0x00, 0x00, 0x00, 0x00])
        try fakeAgyData.write(to: fakeAgy, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeOcx.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeAgy.path)

        let ocxGate = ProbeGateActor()
        let agyGate = ProbeGateActor()
        let emptyAgyDir = dir.appendingPathComponent("empty-agy").path
        try FileManager.default.createDirectory(atPath: emptyAgyDir, withIntermediateDirectories: true)

        let locator = ToolLocator(
            homeDirectory: dir.appendingPathComponent("empty-home").path,
            extraBinDirectories: [],
            zstdDirectories: [],
            shellFallbackRunner: { tool in
                switch tool {
                case .ocx:
                    let count = await ocxGate.enter()
                    if count == 1 {
                        await ocxGate.waitRelease()
                        return nil
                    }
                    return "__QUOTA_LOCATE_OCX__=\(fakeOcx.path)\n"
                case .agy:
                    let count = await agyGate.enter()
                    if count == 1 {
                        await agyGate.waitRelease()
                        return nil
                    }
                    return "__QUOTA_LOCATE_AGY__=\(fakeAgy.path)\n"
                case .zstd:
                    return nil
                }
            }
        )

        let clock = MutableDateBox(Date(timeIntervalSince1970: 1_785_369_600))
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(disabledSources: [.codex, .claude, .cursor]),
            toolLocator: locator,
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("cache-probe-gen.json")),
            codexReader: CodexHistoryReader(databasePath: dir.appendingPathComponent("missing-codex.sqlite").path),
            codexRolloutReader: CodexRolloutReader(databasePath: dir.appendingPathComponent("missing-codex.sqlite").path, homeDirectory: dir.path),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [emptyAgyDir]),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: dir.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-ai.db").path
            ),
            nowProvider: { clock.value }
        )

        let staleOcxProbeTask = Task {
            await coordinator.refreshOcxAccounts(deepProbe: false)
        }
        let ocxPaused = await waitUntil {
            await ocxGate.enteredCount >= 1
        }
        #expect(ocxPaused)

        await coordinator.updatePreferences(UserPreferences(disabledSources: [.ocx, .agy, .codex, .claude, .cursor]))
        await coordinator.updatePreferences(UserPreferences(disabledSources: [.agy, .codex, .claude, .cursor]))

        let ocxFreshReady = await waitUntil {
            let s = await coordinator.currentSnapshot()
            return s.sourceAvailability.availability[.ocx] == .installed
                && s.ocxAccounts.value?.isEmpty == false
        }
        #expect(ocxFreshReady)

        await ocxGate.releaseAll()
        await staleOcxProbeTask.value

        let snapAfterStaleOcx = await coordinator.currentSnapshot()
        #expect(snapAfterStaleOcx.sourceAvailability.availability[.ocx] == .installed)
        #expect(snapAfterStaleOcx.ocxAccounts.value?.isEmpty == false)

        let staleAgyCoordinator = RefreshCoordinator(
            preferences: UserPreferences(disabledSources: [.ocx, .codex, .claude, .cursor]),
            toolLocator: locator,
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("cache-probe-gen-agy.json")),
            codexReader: CodexHistoryReader(databasePath: dir.appendingPathComponent("missing-codex.sqlite").path),
            codexRolloutReader: CodexRolloutReader(databasePath: dir.appendingPathComponent("missing-codex.sqlite").path, homeDirectory: dir.path),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [emptyAgyDir]),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: dir.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-ai.db").path
            ),
            nowProvider: { clock.value }
        )
        let staleAgyProbeTask = Task {
            await staleAgyCoordinator.refreshAgyAccounts()
        }
        let agyPaused = await waitUntil {
            await agyGate.enteredCount >= 1
        }
        #expect(agyPaused)

        await staleAgyCoordinator.updatePreferences(UserPreferences(disabledSources: [.ocx, .agy, .codex, .claude, .cursor]))
        await staleAgyCoordinator.updatePreferences(UserPreferences(disabledSources: [.ocx, .codex, .claude, .cursor]))

        let agyFreshReady = await waitUntil {
            let s = await staleAgyCoordinator.currentSnapshot()
            return s.sourceAvailability.availability[.agy] == .installed
                && s.sourceAvailability.agyQuotaToolInstalled == true
                && !s.agyAccounts.isRefreshing
                && s.agyAccounts.lastError != nil
        }
        #expect(agyFreshReady)

        await agyGate.releaseAll()
        await staleAgyProbeTask.value

        let snapAfterStaleAgy = await staleAgyCoordinator.currentSnapshot()
        #expect(snapAfterStaleAgy.sourceAvailability.availability[.agy] == .installed)
        #expect(snapAfterStaleAgy.sourceAvailability.agyQuotaToolInstalled == true)
        #expect(snapAfterStaleAgy.agyAccounts.lastError != nil)
    }

    @Test("Unsplit ocx and codex deduplicates only overlapping dates within selected range and keeps distinct dates")
    func unsplitOcxAndCodexDeduplicatesOnlyOverlappingDatesPerRange() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let now28 = Date(timeIntervalSince1970: 1_785_240_000)

        let codexYesterdayEvent = CodexRolloutEvent(
            timestamp: 1_785_153_600,
            model: "gpt-5.6-sol",
            nonCachedInputTokens: 100,
            cachedInputTokens: 0,
            cacheWriteTokens: 0,
            outputTokens: 20,
            reasoningOutputTokens: 0
        )
        let codexYesterdayOnly = CodexRolloutHistorySummary(
            cutoffDate: nil,
            scanUpperBound: nil,
            totals: CodexRolloutTotals(requests: 1, nonCachedInputTokens: 100, outputTokens: 20, estimatedCostUsd: 0.2),
            span: DateSpan(start: "2026-07-27", end: "2026-07-27"),
            threadCount: 1, mainThreadCount: 1, subagentThreadCount: 0, straddlingThreadCount: 0, resolvedFileCount: 1,
            models: [CodexRolloutModelRow(model: "gpt-5.6-sol", requests: 1, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 0, reasoningTokens: 0, estimatedCostUsd: 0.2)],
            dailyByDate: [
                CodexRolloutDayPoint(
                    date: "2026-07-27", requests: 1, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 0, reasoningTokens: 0, estimatedCostUsd: 0.2,
                    models: [CodexRolloutModelRow(model: "gpt-5.6-sol", requests: 1, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 0, reasoningTokens: 0, estimatedCostUsd: 0.2)]
                )
            ],
            events: [codexYesterdayEvent]
        )

        let ocxToday28 = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: now28,
            generatedLocalDay: "2026-07-28",
            generatedTimeZoneIdentifier: "UTC",
            summary: UsageSummary(
                requests: 1, measuredRequests: 1, unreportedRequests: 0,
                inputTokens: 300, outputTokens: 60, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 360, coverageRatio: 1.0, estimatedCostUsd: 0.5
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(
                    date: "2026-07-28", requests: 1, measuredRequests: 1, totalTokens: 360, estimatedCostUsd: 0.5,
                    models: [UsageModelRow(provider: .openai, model: "gpt-5.6-sol", requests: 1, measuredRequests: 1, inputTokens: 300, outputTokens: 60, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, totalTokens: 360, estimatedCostUsd: 0.5)]
                )
            ],
            models: [UsageModelRow(provider: .openai, model: "gpt-5.6-sol", requests: 1, measuredRequests: 1, inputTokens: 300, outputTokens: 60, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, totalTokens: 360, estimatedCostUsd: 0.5)],
            providers: [UsageProviderRow(provider: .openai, requests: 1, measuredRequests: 1, inputTokens: 300, outputTokens: 60, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, totalTokens: 360, shareRatio: 1.0, estimatedCostUsd: 0.5)],
            apps: [],
            accounts: []
        )

        let todayWithYesterdayCodex = OverviewReport.build(
            ocx: ocxToday28,
            codex: codexYesterdayOnly,
            claude: nil,
            agy: nil,
            range: .today,
            sourceFilter: .all,
            now: now28,
            timeZone: utc
        )
        #expect(todayWithYesterdayCodex.summary.totalTokens == 360)
        #expect(todayWithYesterdayCodex.participatingSources == [.ocx])

        let sevenDaysDisjoint = OverviewReport.build(
            ocx: ocxToday28,
            codex: codexYesterdayOnly,
            claude: nil,
            agy: nil,
            range: .sevenDays,
            sourceFilter: .all,
            now: now28,
            timeZone: utc
        )
        #expect(sevenDaysDisjoint.summary.totalTokens == 480)
        #expect(Set(sevenDaysDisjoint.participatingSources) == [.ocx, .codex])

        let now29 = Date(timeIntervalSince1970: 1_785_326_400)
        let codexDay28Event = CodexRolloutEvent(
            timestamp: 1_785_232_800,
            model: "gpt-5.6-sol",
            nonCachedInputTokens: 300,
            cachedInputTokens: 0,
            cacheWriteTokens: 0,
            outputTokens: 60,
            reasoningOutputTokens: 0
        )
        let codex27And28 = CodexRolloutHistorySummary(
            cutoffDate: nil,
            scanUpperBound: nil,
            totals: CodexRolloutTotals(requests: 2, nonCachedInputTokens: 400, outputTokens: 80, estimatedCostUsd: 0.7),
            span: DateSpan(start: "2026-07-27", end: "2026-07-28"),
            threadCount: 2, mainThreadCount: 2, subagentThreadCount: 0, straddlingThreadCount: 0, resolvedFileCount: 2,
            models: [CodexRolloutModelRow(model: "gpt-5.6-sol", requests: 2, nonCachedInputTokens: 400, outputTokens: 80, cacheReadTokens: 0, reasoningTokens: 0, estimatedCostUsd: 0.7)],
            dailyByDate: [
                codexYesterdayOnly.dailyByDate[0],
                CodexRolloutDayPoint(
                    date: "2026-07-28", requests: 1, nonCachedInputTokens: 300, outputTokens: 60, cacheReadTokens: 0, reasoningTokens: 0, estimatedCostUsd: 0.5,
                    models: [CodexRolloutModelRow(model: "gpt-5.6-sol", requests: 1, nonCachedInputTokens: 300, outputTokens: 60, cacheReadTokens: 0, reasoningTokens: 0, estimatedCostUsd: 0.5)]
                )
            ],
            events: [codexYesterdayEvent, codexDay28Event]
        )
        let ocx7dPartialOverlap = UsageReport(
            range: .sevenDays,
            surface: .all,
            generatedAt: now29,
            generatedLocalDay: "2026-07-29",
            generatedTimeZoneIdentifier: "UTC",
            summary: UsageSummary(
                requests: 2, measuredRequests: 2, unreportedRequests: 0,
                inputTokens: 450, outputTokens: 110, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 560, coverageRatio: 1.0, estimatedCostUsd: 0.9
            ),
            truncation: UsageTruncationFlags(),
            days: [
                ocxToday28.days[0],
                UsageDayPoint(
                    date: "2026-07-29", requests: 1, measuredRequests: 1, totalTokens: 200, estimatedCostUsd: 0.4,
                    models: [UsageModelRow(provider: .openai, model: "gpt-5.6-sol", requests: 1, measuredRequests: 1, inputTokens: 150, outputTokens: 50, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, totalTokens: 200, estimatedCostUsd: 0.4)]
                )
            ],
            models: [UsageModelRow(provider: .openai, model: "gpt-5.6-sol", requests: 2, measuredRequests: 2, inputTokens: 450, outputTokens: 110, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, totalTokens: 560, estimatedCostUsd: 0.9)],
            providers: [UsageProviderRow(provider: .openai, requests: 2, measuredRequests: 2, inputTokens: 450, outputTokens: 110, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, totalTokens: 560, shareRatio: 1.0, estimatedCostUsd: 0.9)],
            apps: [],
            accounts: []
        )

        let partialOverlap7d = OverviewReport.build(
            ocx: ocx7dPartialOverlap,
            codex: codex27And28,
            claude: nil,
            agy: nil,
            range: .sevenDays,
            sourceFilter: .all,
            now: now29,
            timeZone: utc
        )
        #expect(partialOverlap7d.summary.totalTokens == 680)
        #expect(partialOverlap7d.summary.requests == 3)
        #expect(partialOverlap7d.days.map(\.date) == ["2026-07-27", "2026-07-28", "2026-07-29"])

        let ocxAllWithoutDates = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: now29,
            generatedLocalDay: "2026-07-29",
            generatedTimeZoneIdentifier: "UTC",
            summary: UsageSummary(
                requests: 1, measuredRequests: 1, unreportedRequests: 0,
                inputTokens: 150, outputTokens: 50, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 200, coverageRatio: 1.0, estimatedCostUsd: 0.4
            ),
            truncation: UsageTruncationFlags(),
            days: [],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let staleCutoff = try #require(TimestampNormalizer.startOfDay(dateString: "2026-07-26", timeZone: utc))
        let codexWithStaleBounds = CodexRolloutHistorySummary(
            cutoffDate: staleCutoff,
            scanUpperBound: staleCutoff,
            totals: codex27And28.totals,
            span: codex27And28.span,
            threadCount: 2, mainThreadCount: 2, subagentThreadCount: 0, straddlingThreadCount: 0, resolvedFileCount: 2,
            models: codex27And28.models,
            dailyByDate: codex27And28.dailyByDate,
            events: codex27And28.events
        )
        let dedupWithStaleBounds = OverviewReport.build(
            ocx: ocx7dPartialOverlap,
            codex: codexWithStaleBounds,
            claude: nil,
            agy: nil,
            range: .sevenDays,
            sourceFilter: .all,
            now: now29,
            timeZone: utc,
            ocxAllReport: ocxAllWithoutDates
        )
        #expect(dedupWithStaleBounds.codexCutoffDate == nil)
        #expect(dedupWithStaleBounds.summary.totalTokens == 680)
        #expect(dedupWithStaleBounds.summary.requests == 3)

        let ocxSummaryOnlyWithEmptyDayCounts = UsageReport(
            range: .sevenDays,
            surface: .all,
            generatedAt: now28,
            generatedLocalDay: "2026-07-28",
            generatedTimeZoneIdentifier: "UTC",
            summary: UsageSummary(
                requests: 2, measuredRequests: 2, unreportedRequests: 0,
                inputTokens: 400, outputTokens: 100, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 500, coverageRatio: 1.0, estimatedCostUsd: 0.9
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(
                    date: "2026-07-28", requests: 0, measuredRequests: 0, totalTokens: 0, estimatedCostUsd: 0.9,
                    models: []
                )
            ],
            models: [UsageModelRow(provider: .openai, model: "gpt-5.6-sol", requests: 2, measuredRequests: 2, inputTokens: 400, outputTokens: 100, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, totalTokens: 500, estimatedCostUsd: 0.9)],
            providers: [UsageProviderRow(provider: .openai, requests: 2, measuredRequests: 2, inputTokens: 400, outputTokens: 100, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, totalTokens: 500, shareRatio: 1.0, estimatedCostUsd: 0.9)],
            apps: [],
            accounts: []
        )
        let disjointEmptyDayCounts = OverviewReport.build(
            ocx: ocxSummaryOnlyWithEmptyDayCounts,
            codex: codexYesterdayOnly,
            claude: nil,
            agy: nil,
            range: .sevenDays,
            sourceFilter: .all,
            now: now28,
            timeZone: utc
        )
        #expect(Set(disjointEmptyDayCounts.participatingSources) == [.ocx, .codex])
        #expect(disjointEmptyDayCounts.summary.totalTokens == 620)
        #expect(disjointEmptyDayCounts.summary.requests == 3)
    }

    @Test("ToolLocator ignores stale shell probe cache writes when superseded or cancelled")
    func toolLocatorRejectsStaleProbeOverwrite() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let binDir = dir.appendingPathComponent("bin", isDirectory: true)
        let validOcx = binDir.appendingPathComponent("ocx")
        try createExecutable(at: validOcx)

        let gate = ProbeGateActor()
        let locator = ToolLocator(
            homeDirectory: dir.appendingPathComponent("empty-home").path,
            extraBinDirectories: [],
            zstdDirectories: [],
            shellFallbackRunner: { tool in
                guard tool == .ocx else { return nil }
                let call = await gate.enter()
                if call == 1 {
                    await gate.waitRelease()
                    return nil
                }
                if call == 2 {
                    await gate.waitRelease()
                    return "__QUOTA_LOCATE_OCX__=\(validOcx.path)\n"
                }
                return "__QUOTA_LOCATE_OCX__=\(validOcx.path)\n"
            }
        )

        let staleProbe = Task {
            await locator.resolveWithInfo(.ocx)
        }
        let entered1 = await waitUntil { await gate.enteredCount >= 1 }
        #expect(entered1)

        let redetected = await locator.redetect(.ocx, customPath: validOcx.path)
        #expect(redetected.resolvedPath == validOcx.path)
        #expect(redetected.method == .manualOverride)

        await gate.releaseAll()
        _ = await staleProbe.value

        #expect(await locator.currentInfo(.ocx)?.resolvedPath == validOcx.path)
        let resolvedAfterStale = await locator.resolveWithInfo(.ocx, customPath: validOcx.path)
        #expect(resolvedAfterStale.resolvedPath == validOcx.path)

        await locator.invalidate(.ocx)
        let cancelledProbe = Task {
            await locator.resolveWithInfo(.ocx)
        }
        let entered2 = await waitUntil { await gate.enteredCount >= 2 }
        #expect(entered2)
        cancelledProbe.cancel()
        await gate.releaseAll()
        _ = await cancelledProbe.value

        #expect(await locator.currentInfo(.ocx) == nil)
    }

    @Test("ToolLocator coalesces concurrent probes and never reports .notFound for superseded probes")
    func toolLocatorCoalescesConcurrentAndSupersededProbes() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let binDir = dir.appendingPathComponent("bin", isDirectory: true)
        let validOcx = binDir.appendingPathComponent("ocx")
        try createExecutable(at: validOcx)

        let coalesceGate = ProbeGateActor()
        let coalescingLocator = ToolLocator(
            homeDirectory: dir.appendingPathComponent("empty-home-coalesce").path,
            extraBinDirectories: [],
            zstdDirectories: [],
            shellFallbackRunner: { tool in
                guard tool == .ocx else { return nil }
                let call = await coalesceGate.enter()
                await coalesceGate.waitRelease(for: call)
                return "__QUOTA_LOCATE_OCX__=\(validOcx.path)\n"
            }
        )

        let p1 = Task { await coalescingLocator.resolveWithInfo(.ocx) }
        let p2 = Task { await coalescingLocator.resolveWithInfo(.ocx) }
        #expect(await waitUntil { await coalesceGate.enteredCount >= 1 })
        try? await Task.sleep(for: .milliseconds(25))
        #expect(await coalesceGate.enteredCount == 1)

        await coalesceGate.release(call: 1)
        let r1 = await p1.value
        let r2 = await p2.value
        #expect(r1.resolvedPath == validOcx.path)
        #expect(r2.resolvedPath == validOcx.path)
        #expect(r1.method == .zshFallback)
        #expect(r2.method == .zshFallback)
        #expect(await coalescingLocator.currentInfo(.ocx)?.resolvedPath == validOcx.path)

        let supersedeGate = ProbeGateActor()
        let supersedingLocator = ToolLocator(
            homeDirectory: dir.appendingPathComponent("empty-home-supersede").path,
            extraBinDirectories: [],
            zstdDirectories: [],
            shellFallbackRunner: { tool in
                guard tool == .ocx else { return nil }
                let call = await supersedeGate.enter()
                await supersedeGate.waitRelease(for: call)
                if call == 1 {
                    return nil
                }
                return "__QUOTA_LOCATE_OCX__=\(validOcx.path)\n"
            }
        )

        let firstProbe = Task { await supersedingLocator.resolveWithInfo(.ocx) }
        #expect(await waitUntil { await supersedeGate.isWaiting(call: 1) })

        let redetectTask = Task { await supersedingLocator.redetect(.ocx) }
        #expect(await waitUntil { await supersedeGate.isWaiting(call: 2) })

        await supersedeGate.release(call: 1)
        try? await Task.sleep(for: .milliseconds(25))
        #expect(await supersedingLocator.currentInfo(.ocx) == nil)

        await supersedeGate.release(call: 2)
        let firstResult = await firstProbe.value
        let redetectResult = await redetectTask.value
        #expect(firstResult.resolvedPath == validOcx.path)
        #expect(firstResult.method == .zshFallback)
        #expect(redetectResult.resolvedPath == validOcx.path)
        #expect(redetectResult.method == .zshFallback)
        #expect(await supersedingLocator.currentInfo(.ocx)?.resolvedPath == validOcx.path)
    }

    @Test("ToolLocator waiter cancellation creates a fresh probe instead of joining a cancelled token, and retry exhaustion returns indeterminate without clearing snapshot")
    func toolLocatorAtomicWaiterAndIndeterminateFallback() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let binDir = dir.appendingPathComponent("bin", isDirectory: true)
        let validOcx = binDir.appendingPathComponent("ocx")
        try createExecutable(at: validOcx)

        let cancelRaceGate = ProbeGateActor()
        let raceLocator = ToolLocator(
            homeDirectory: dir.appendingPathComponent("empty-home-cancel-race").path,
            extraBinDirectories: [],
            zstdDirectories: [],
            shellFallbackRunner: { tool in
                guard tool == .ocx else { return nil }
                let call = await cancelRaceGate.enter()
                if call == 1 {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(5))
                    }
                    return nil
                }
                return "__QUOTA_LOCATE_OCX__=\(validOcx.path)\n"
            }
        )

        let firstWaiter = Task { await raceLocator.resolveWithInfo(.ocx) }
        #expect(await waitUntil { await cancelRaceGate.enteredCount >= 1 })
        firstWaiter.cancel()
        let secondWaiter = Task { await raceLocator.resolveWithInfo(.ocx) }

        let firstRaceResult = await firstWaiter.value
        let secondRaceResult = await secondWaiter.value
        #expect(firstRaceResult.method != .notFound)
        #expect(secondRaceResult.resolvedPath == validOcx.path)
        #expect(secondRaceResult.method == .zshFallback)
        #expect(await cancelRaceGate.enteredCount >= 2)

        final class LocatorHolder: @unchecked Sendable {
            var locator: ToolLocator?
        }
        let holder = LocatorHolder()
        let exhaustCounter = ProbeGateActor()
        let exhaustLocator = ToolLocator(
            homeDirectory: dir.appendingPathComponent("empty-home-exhaust").path,
            extraBinDirectories: [],
            zstdDirectories: [],
            shellFallbackRunner: { tool in
                _ = await exhaustCounter.enter()
                if let loc = holder.locator {
                    await loc.invalidate(tool)
                }
                return nil
            }
        )
        holder.locator = exhaustLocator

        let exhaustedResult = await exhaustLocator.resolveWithInfo(.ocx)
        #expect(exhaustedResult.resolvedPath == nil)
        #expect(exhaustedResult.method == .indeterminate)
        #expect(await exhaustCounter.enteredCount == 16)

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cachedAccount = QuotaAccount(
            id: "ocx:openai:cached",
            source: .ocx,
            provider: .openai,
            accountKind: .codexPool,
            displayName: "CachedPool",
            isActive: true,
            primaryWindows: []
        )
        let cacheStore = SnapshotCacheStore(fileURL: dir.appendingPathComponent("indeterminate-cache.json"))
        let seededCache = AppSnapshotCache(
            savedAt: now,
            ocxAccounts: SourceFetchState(value: [cachedAccount], fetchedAt: now),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState()
        )
        try cacheStore.save(seededCache)

        let runner = CommandRunner(locator: exhaustLocator)
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            commandRunner: runner,
            ocxClient: OcxCLIClient(runner: runner),
            agyClient: ControlledAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dir.appendingPathComponent("missing-codex.sqlite").path),
            codexRolloutReader: CodexRolloutReader(databasePath: dir.appendingPathComponent("missing-codex.sqlite").path, homeDirectory: dir.path),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: dir.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing-state.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-tracking.db").path
            ),
            cacheStore: cacheStore,
            nowProvider: { now }
        )
        await coordinator.loadCachedSnapshot()
        _ = await coordinator.diagnosticsSnapshot()

        let preserved = await coordinator.currentSnapshot()
        #expect(preserved.sourceAvailability.availability[.ocx] == .installed)
        #expect(preserved.ocxAccounts.value?.first?.displayName == "CachedPool")
    }

    @Test("Disabling source synchronously clears snapshot state and cutoff before updatePreferences awaits")
    func concurrentEnableWhileDisableAwaitsSynchronouslyClearsSnapshotAndCutoff() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let utc = try #require(TimeZone(identifier: "UTC"))
        let clock = MutableDateBox(Date(timeIntervalSince1970: 1_785_369_600))
        let binDir = dir.appendingPathComponent("bin", isDirectory: true)
        let fakeOcx = binDir.appendingPathComponent("ocx")
        try createExecutable(at: fakeOcx)

        let codexDir = dir.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/07", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
        let preFile = sessionsDir.appendingPathComponent("pre.jsonl")
        try tokenLines(timestamp: "2026-07-24T10:00:00Z", input: 100, output: 20).write(to: preFile, atomically: true, encoding: .utf8)
        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        try writeThreadsDB(
            at: dbPath,
            rows: [("pre", preFile.path, 1_784_887_200, 1_784_887_260, 120, "gpt-5.6-sol")]
        )

        let emptyAgyDir = dir.appendingPathComponent("empty-agy").path
        try FileManager.default.createDirectory(atPath: emptyAgyDir, withIntermediateDirectories: true)

        let locator = ToolLocator(
            homeDirectory: dir.path,
            extraBinDirectories: [binDir.path],
            zstdDirectories: [binDir.path],
            shellFallbackRunner: { _ in nil }
        )
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            commandRunner: CommandRunner(locator: locator),
            ocxClient: ControlledOcxClient(fixedAllFirstDay: "2026-07-26", fixedTimeZoneID: "UTC", clock: clock),
            agyClient: ControlledAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dbPath),
            codexRolloutReader: CodexRolloutReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [emptyAgyDir]),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-ai.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("cache-sync-clear.json")),
            nowProvider: { clock.value }
        )

        let cutoff26 = try #require(TimestampNormalizer.startOfDay(dateString: "2026-07-26", timeZone: utc))
        await coordinator.refreshOcxAccounts(deepProbe: false)
        await coordinator.refreshOcxUsage(range: .all)
        let initial = await coordinator.currentSnapshot()
        #expect(initial.lastKnownCodexCutoff == cutoff26)
        #expect(initial.ocxAccounts.value?.isEmpty == false)

        actor SnapshotLog {
            var items: [CoordinatorSnapshot] = []
            func append(_ s: CoordinatorSnapshot) { items.append(s) }
            func all() -> [CoordinatorSnapshot] { items }
        }
        let log = SnapshotLog()
        let stream = await coordinator.snapshots()
        let collector = Task {
            for await snap in stream {
                await log.append(snap)
            }
        }
        try? await Task.sleep(for: .milliseconds(20))

        let disableTask = Task {
            await coordinator.updatePreferences(UserPreferences(customOcxPath: fakeOcx.path, disabledSources: [.ocx]))
        }
        let enableTask = Task {
            await coordinator.updatePreferences(UserPreferences(disabledSources: []))
        }
        await disableTask.value
        await enableTask.value
        try? await Task.sleep(for: .milliseconds(30))
        collector.cancel()

        let emitted = await log.all()
        let sawCleanDisabledSnapshot = emitted.contains { snap in
            snap.sourceAvailability.availability[.ocx] == .disabled
                && snap.lastKnownCodexCutoff == nil
                && snap.ocxAccounts.value == nil
                && snap.ocxUsageAll.value == nil
        }
        #expect(sawCleanDisabledSnapshot)
    }
}

private final class MutableDateBox: @unchecked Sendable {
    var value: Date

    init(_ initial: Date) {
        self.value = initial
    }

    func advance(by seconds: TimeInterval) {
        value = value.addingTimeInterval(seconds)
    }
}

private actor ControlledOcxClient: OcxDataClient {
    private let fixedAllFirstDay: String
    private let fixedTimeZoneID: String
    private let clock: MutableDateBox
    private var accountDisplayName = "DemoOcxPool"
    private var suspendAccount = false
    private var suspendUsage = false
    private var failAllUsage = false
    private var todayInputTokens: Int64 = 100
    private var todayOutputTokens: Int64 = 50
    private var todayUnpricedTotal: Int64 = 150
    private var todayWindowStart: Date?
    private var continuations: [CheckedContinuation<Void, Never>] = []

    var suspendedCount: Int { continuations.count }

    init(fixedAllFirstDay: String, fixedTimeZoneID: String, clock: MutableDateBox) {
        self.fixedAllFirstDay = fixedAllFirstDay
        self.fixedTimeZoneID = fixedTimeZoneID
        self.clock = clock
    }

    func setAccountDisplayName(_ name: String) {
        accountDisplayName = name
    }

    func setFailAllUsage(_ fail: Bool) {
        failAllUsage = fail
    }

    func setTodayReportTokens(input: Int64, output: Int64, unpriced: Int64, windowStart: Date?) {
        todayInputTokens = input
        todayOutputTokens = output
        todayUnpricedTotal = unpriced
        todayWindowStart = windowStart
    }

    func suspendNextAccountFetch() {
        suspendAccount = true
    }

    func suspendNextUsageFetch() {
        suspendUsage = true
    }

    func releaseAll() {
        let pending = continuations
        continuations.removeAll()
        for continuation in pending {
            continuation.resume()
        }
    }

    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        _ = refresh
        if suspendAccount {
            suspendAccount = false
            await withCheckedContinuation { continuation in
                continuations.append(continuation)
            }
        }
        return [
            QuotaAccount(
                id: "ocx:openai:1",
                source: .ocx,
                provider: .openai,
                accountKind: .codexPool,
                displayName: accountDisplayName,
                isActive: true,
                health: .healthy,
                primaryWindows: [
                    QuotaWindow(id: "weekly", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.2))
                ]
            )
        ]
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        try await fetchUsage(range: range, surface: surface, timeZone: TimeZone(identifier: fixedTimeZoneID) ?? .gmt)
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface, timeZone: TimeZone) async throws -> UsageReport {
        _ = timeZone
        if suspendUsage {
            suspendUsage = false
            await withCheckedContinuation { continuation in
                continuations.append(continuation)
            }
        }
        if range == .all && failAllUsage {
            throw SourceError.daemonOffline(tool: "ocx")
        }
        let tz = TimeZone(identifier: fixedTimeZoneID) ?? .gmt
        let todayString = TimestampNormalizer.dayString(from: clock.value, timeZone: tz)
        let days: [UsageDayPoint]
        let inputToks: Int64
        let outputToks: Int64
        let totalToks: Int64
        let windowStart: Date?
        if range == .all {
            inputToks = todayInputTokens
            outputToks = todayOutputTokens
            totalToks = todayUnpricedTotal
            windowStart = todayWindowStart
            days = [
                UsageDayPoint(date: fixedAllFirstDay, requests: 0, measuredRequests: 0, totalTokens: 0),
                UsageDayPoint(date: todayString, requests: 1, measuredRequests: 1, totalTokens: totalToks, unpricedTokens: totalToks)
            ]
        } else {
            inputToks = todayInputTokens
            outputToks = todayOutputTokens
            totalToks = todayUnpricedTotal
            windowStart = todayWindowStart
            days = [
                UsageDayPoint(date: todayString, requests: 1, measuredRequests: 1, totalTokens: totalToks, unpricedTokens: totalToks)
            ]
        }
        return UsageReport(
            range: range,
            surface: surface,
            generatedAt: clock.value,
            generatedLocalDay: todayString,
            generatedTimeZoneIdentifier: fixedTimeZoneID,
            snapshotWindowStart: windowStart,
            summary: UsageSummary(
                requests: 1,
                measuredRequests: 1,
                unreportedRequests: 0,
                inputTokens: inputToks,
                outputTokens: outputToks,
                cachedInputTokens: 0,
                cacheCreationInputTokens: 0,
                cacheObservedInputTokens: inputToks,
                reasoningOutputTokens: 0,
                totalTokens: totalToks,
                coverageRatio: 1.0,
                unpricedTokens: totalToks
            ),
            truncation: UsageTruncationFlags(),
            days: days,
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
    }
}

private actor ProbeGateActor {
    private(set) var enteredCount = 0
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var keyedContinuations: [Int: [CheckedContinuation<Void, Never>]] = [:]

    func enter() -> Int {
        enteredCount += 1
        return enteredCount
    }

    func waitRelease() async {
        await withCheckedContinuation { continuation in
            continuations.append(continuation)
        }
    }

    func waitRelease(for call: Int) async {
        await withCheckedContinuation { continuation in
            keyedContinuations[call, default: []].append(continuation)
        }
    }

    func isWaiting(call: Int) -> Bool {
        !(keyedContinuations[call]?.isEmpty ?? true)
    }

    func release(call: Int) {
        guard let pending = keyedContinuations.removeValue(forKey: call) else { return }
        for continuation in pending {
            continuation.resume()
        }
    }

    func releaseAll() {
        let pending = continuations
        continuations.removeAll()
        for continuation in pending {
            continuation.resume()
        }
        let keyed = keyedContinuations.values.flatMap { $0 }
        keyedContinuations.removeAll()
        for continuation in keyed {
            continuation.resume()
        }
    }
}

private actor ControlledAgyClient: AgyDataClient {
    private var shouldSuspend = false
    private var continuations: [CheckedContinuation<Void, Never>] = []

    var suspendedCount: Int { continuations.count }

    func suspendNextFetch() {
        shouldSuspend = true
    }

    func releaseAll() {
        let pending = continuations
        continuations.removeAll()
        for continuation in pending {
            continuation.resume()
        }
    }

    func fetchAccounts() async throws -> [QuotaAccount] {
        if shouldSuspend {
            shouldSuspend = false
            await withCheckedContinuation { continuation in
                continuations.append(continuation)
            }
        }
        return [
            QuotaAccount(
                id: "agy:antigravity:1",
                source: .agy,
                provider: .antigravity,
                accountKind: .modelGroup,
                displayName: "DemoAgyAccount",
                isActive: true,
                health: .healthy,
                primaryWindows: []
            )
        ]
    }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        _ = extraAccount
        return []
    }
}
