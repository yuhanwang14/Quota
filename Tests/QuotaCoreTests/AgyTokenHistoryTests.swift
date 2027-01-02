import Darwin
import Foundation
import SQLite3
import Testing
@testable import QuotaCore

@Suite("Agy Token History & Protobuf Wire Decoder")
struct AgyTokenHistoryTests {
    private struct ProtoWriter {
        private(set) var data = Data()

        mutating func writeVarint(_ value: UInt64) {
            var v = value
            while true {
                let byte = UInt8(v & 0x7F)
                v >>= 7
                if v == 0 {
                    data.append(byte)
                    return
                }
                data.append(byte | 0x80)
            }
        }

        mutating func writeTag(field: Int, wireType: UInt8) {
            writeVarint(UInt64((field << 3) | Int(wireType)))
        }

        mutating func writeVarintField(_ field: Int, value: UInt64) {
            writeTag(field: field, wireType: 0)
            writeVarint(value)
        }

        mutating func writeSignedVarintField(_ field: Int, value: Int64) {
            writeTag(field: field, wireType: 0)
            writeVarint(UInt64(bitPattern: value))
        }

        mutating func writeBytesField(_ field: Int, payload: Data) {
            writeTag(field: field, wireType: 2)
            writeVarint(UInt64(payload.count))
            data.append(payload)
        }

        mutating func writeStringField(_ field: Int, value: String) {
            writeBytesField(field, payload: Data(value.utf8))
        }

        mutating func writeFixed64Field(_ field: Int, value: UInt64) {
            writeTag(field: field, wireType: 1)
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        mutating func writeFixed32Field(_ field: Int, value: UInt32) {
            writeTag(field: field, wireType: 5)
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
    }

    private func encodeGenMetadata(enumID: UInt64, modelID: String, displayName: String? = nil) -> Data {
        var inner = ProtoWriter()
        inner.writeVarintField(3, value: enumID)
        inner.writeStringField(19, value: modelID)
        if let displayName {
            inner.writeStringField(21, value: displayName)
        }
        var outer = ProtoWriter()
        outer.writeBytesField(1, payload: inner.data)
        return outer.data
    }

    private func encodeStepMetadata(
        timestampSeconds: Int64?,
        timestampNanos: Int64 = 0,
        finishedSeconds: Int64? = nil,
        finishedNanos: Int64 = 0,
        modelEnum: UInt64? = nil,
        nonCachedInput: UInt64? = nil,
        output: UInt64? = nil,
        cacheWrite: UInt64? = nil,
        cacheRead: UInt64? = nil,
        thinking: UInt64? = nil,
        visibleOutput: UInt64? = nil,
        responseID: String? = nil,
        includeField9: Bool = true
    ) -> Data {
        var outer = ProtoWriter()
        if let ts = timestampSeconds {
            var tsMsg = ProtoWriter()
            tsMsg.writeSignedVarintField(1, value: ts)
            if timestampNanos != 0 {
                tsMsg.writeSignedVarintField(2, value: timestampNanos)
            }
            outer.writeBytesField(1, payload: tsMsg.data)
        }
        if let fts = finishedSeconds {
            var ftsMsg = ProtoWriter()
            ftsMsg.writeSignedVarintField(1, value: fts)
            if finishedNanos != 0 {
                ftsMsg.writeSignedVarintField(2, value: finishedNanos)
            }
            outer.writeBytesField(7, payload: ftsMsg.data)
        }
        if includeField9 {
            var usage = ProtoWriter()
            if let modelEnum { usage.writeVarintField(1, value: modelEnum) }
            if let nonCachedInput { usage.writeVarintField(2, value: nonCachedInput) }
            if let output { usage.writeVarintField(3, value: output) }
            if let cacheWrite { usage.writeVarintField(4, value: cacheWrite) }
            if let cacheRead { usage.writeVarintField(5, value: cacheRead) }
            if let thinking { usage.writeVarintField(9, value: thinking) }
            if let visibleOutput { usage.writeVarintField(10, value: visibleOutput) }
            if let responseID { usage.writeStringField(11, value: responseID) }
            outer.writeBytesField(9, payload: usage.data)
        }
        return outer.data
    }

    private func createTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("quota-agy-tok-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let resolvedPtr = realpath(dir.path, nil) {
            defer { free(resolvedPtr) }
            return URL(fileURLWithPath: String(cString: resolvedPtr), isDirectory: true)
        }
        return dir
    }

    private func writeConversationDB(
        at path: String,
        genBlobs: [Data],
        stepBlobs: [Data],
        cleanCloseWAL: Bool = false
    ) throws {
        var db: OpaquePointer?
        guard sqlite3_open(path, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "SQLiteTest", code: 1)
        }
        defer { sqlite3_close(db) }

        let schema = [
            "PRAGMA journal_mode=WAL;",
            "CREATE TABLE gen_metadata (idx INTEGER PRIMARY KEY, data BLOB, size INTEGER NOT NULL DEFAULT 0);",
            "CREATE TABLE steps (idx INTEGER PRIMARY KEY, metadata BLOB);"
        ]
        for sql in schema {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                throw NSError(domain: "SQLiteTest", code: 2)
            }
        }

        for (idx, blob) in genBlobs.enumerated() {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "INSERT INTO gen_metadata (idx, data, size) VALUES (?, ?, ?)", -1, &stmt, nil) == SQLITE_OK,
                  let stmt else {
                throw NSError(domain: "SQLiteTest", code: 3)
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(idx))
            _ = blob.withUnsafeBytes { raw in
                sqlite3_bind_blob(stmt, 2, raw.baseAddress, Int32(blob.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            sqlite3_bind_int(stmt, 3, Int32(blob.count))
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw NSError(domain: "SQLiteTest", code: 4)
            }
        }

        for (idx, blob) in stepBlobs.enumerated() {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "INSERT INTO steps (idx, metadata) VALUES (?, ?)", -1, &stmt, nil) == SQLITE_OK,
                  let stmt else {
                throw NSError(domain: "SQLiteTest", code: 5)
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(idx))
            _ = blob.withUnsafeBytes { raw in
                sqlite3_bind_blob(stmt, 2, raw.baseAddress, Int32(blob.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw NSError(domain: "SQLiteTest", code: 6)
            }
        }

        if cleanCloseWAL {
            sqlite3_exec(db, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)
        }
    }

    @Test("ProtobufWireDecoder decodes wire types 0, 1, 2, 5 and enforces depth <= 8 and strict bounds")
    func protobufWireDecoderBoundsAndDepth() throws {
        var writer = ProtoWriter()
        writer.writeVarintField(1, value: 42)
        writer.writeFixed64Field(2, value: 0x0102_0304_0506_0708)
        writer.writeStringField(3, value: "gemini-4-hydrogen")
        writer.writeFixed32Field(4, value: 0xAABB_CCDD)

        var seen: [Int] = []
        try ProtobufWireDecoder.decodeFields(writer.data) { field, val in
            seen.append(field)
            switch field {
            case 1: #expect(val.varintValue == 42)
            case 2:
                guard case .fixed64(let v) = val else { Issue.record("Expected fixed64"); return }
                #expect(v == 0x0102_0304_0506_0708)
            case 3: #expect(val.stringValue == "gemini-4-hydrogen")
            case 4:
                guard case .fixed32(let v) = val else { Issue.record("Expected fixed32"); return }
                #expect(v == 0xAABB_CCDD)
            default: break
            }
        }
        #expect(seen == [1, 2, 3, 4])

        func nestedMessage(levels: Int) -> Data {
            var cur = ProtoWriter()
            cur.writeVarintField(1, value: 7)
            for _ in 0..<levels {
                var outer = ProtoWriter()
                outer.writeBytesField(1, payload: cur.data)
                cur = outer
            }
            return cur.data
        }
        func walkDepth(_ data: Data, depth: Int) throws {
            try ProtobufWireDecoder.decodeFields(data, depth: depth) { _, val in
                if case .lengthDelimited = val {
                    try ProtobufWireDecoder.decodeSubmessage(val, currentDepth: depth) { _, inner in
                        _ = inner
                    }
                    if let sub = val.dataValue {
                        try walkDepth(sub, depth: depth + 1)
                    }
                }
            }
        }
        try walkDepth(nestedMessage(levels: 8), depth: 0)
        #expect(throws: ProtobufWireError.maxDepthExceeded) {
            try walkDepth(nestedMessage(levels: 9), depth: 0)
        }

        let truncatedLengthDelimited = Data([0x12, 0x10, 0x41, 0x42])
        #expect(throws: ProtobufWireError.lengthOutOfBounds) {
            try ProtobufWireDecoder.decodeFields(truncatedLengthDelimited) { _, _ in }
        }

        let wireType3 = Data([0x0B])
        #expect(throws: ProtobufWireError.unsupportedWireType(3)) {
            try ProtobufWireDecoder.decodeFields(wireType3) { _, _ in }
        }
    }

    @Test("AgyTokenHistoryReader maps enums, sums 4 token types without double-counting thinking, buckets local day, skips bad blobs, and caches incrementally")
    func agyTokenHistoryReaderFullAndIncremental() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cliDir = tempDir.appendingPathComponent("cli")
        let ideDir = tempDir.appendingPathComponent("ide")
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: ideDir, withIntermediateDirectories: true)

        let tsDec6UtcEvening: Int64 = 1_796_580_000
        let tsDec6UtcMorning: Int64 = 1_796_522_400

        let db1Path = cliDir.appendingPathComponent("conv-1.db").path
        try writeConversationDB(
            at: db1Path,
            genBlobs: [
                encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen", displayName: "Gemini 4 Hydrogen (XHigh)"),
                encodeGenMetadata(enumID: 2001, modelID: "claude-opus-5-5-high")
            ],
            stepBlobs: [
                encodeStepMetadata(
                    timestampSeconds: tsDec6UtcMorning,
                    modelEnum: 1528,
                    nonCachedInput: 1_000,
                    output: 150,
                    cacheRead: 5_000,
                    thinking: 50,
                    visibleOutput: 100
                ),
                encodeStepMetadata(
                    timestampSeconds: tsDec6UtcEvening,
                    modelEnum: 2001,
                    nonCachedInput: 2_000,
                    output: 300,
                    cacheRead: 4_000,
                    thinking: 0
                ),
                encodeStepMetadata(
                    timestampSeconds: tsDec6UtcMorning,
                    modelEnum: 999,
                    nonCachedInput: 100,
                    output: 20,
                    cacheRead: 0,
                    thinking: 5
                ),
                encodeStepMetadata(
                    timestampSeconds: tsDec6UtcMorning,
                    modelEnum: 1528,
                    nonCachedInput: nil,
                    output: 999,
                    cacheRead: 999,
                    thinking: 999
                ),
                encodeStepMetadata(
                    timestampSeconds: tsDec6UtcMorning,
                    includeField9: false
                ),
                Data([0xFF, 0xFF, 0xFF, 0x0B])
            ],
            cleanCloseWAL: true
        )
        try? FileManager.default.removeItem(atPath: db1Path + "-wal")
        try? FileManager.default.removeItem(atPath: db1Path + "-shm")

        let db2Path = ideDir.appendingPathComponent("conv-2.db").path
        try writeConversationDB(
            at: db2Path,
            genBlobs: [
                encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")
            ],
            stepBlobs: [
                encodeStepMetadata(
                    timestampSeconds: tsDec6UtcMorning,
                    modelEnum: 1528,
                    nonCachedInput: 500,
                    output: 50,
                    cacheRead: 1_000,
                    thinking: 10
                )
            ]
        )

        let shanghai = TimeZone(identifier: "Asia/Shanghai")!
        let reader = AgyTokenHistoryReader(directories: [cliDir.path, ideDir.path], timeZone: shanghai)

        let res1 = try await reader.scan()
        let s1 = res1.summary
        #expect(s1.scannedDatabaseCount == 2)
        #expect(s1.reusedCachedDatabaseCount == 0)
        #expect(s1.failedDatabaseCount == 0)
        #expect(s1.skippedStepRows == 1)
        #expect(s1.totals.steps == 4)
        #expect(s1.totals.nonCachedInputTokens == 3_600)
        #expect(s1.totals.outputTokens == 520)
        #expect(s1.totals.cacheReadTokens == 10_000)
        #expect(s1.totals.thinkingTokens == 65)
        #expect(s1.totals.totalTokens == 14_120)
        #expect(s1.totals.nonCachedTotalTokens == 4_120)
        #expect(s1.span == DateSpan(start: "2026-12-06", end: "2026-12-07"))

        let gem = try #require(s1.models.first { $0.model == "gemini-4-hydrogen" })
        #expect(gem.steps == 2)
        #expect(gem.nonCachedInputTokens == 1_500)
        #expect(gem.outputTokens == 200)
        #expect(gem.cacheReadTokens == 6_000)
        #expect(gem.thinkingTokens == 60)

        let claude = try #require(s1.models.first { $0.model == "claude-opus-5-5" })
        #expect(claude.steps == 1)

        let fallback = try #require(s1.models.first { $0.model == "agy-model-999" })
        #expect(fallback.steps == 1)
        #expect(ModelCanonicalizer.family(ofCanonicalID: fallback.model) == .other)

        let check = try #require(reader.readConversationCheck(conversationID: "conv-1"))
        #expect(check.steps == 3)
        #expect(check.nonCachedInputTokens == 3_100)
        #expect(check.outputTokens == 470)
        #expect(check.cacheReadTokens == 9_000)
        #expect(check.thinkingTokens == 55)

        chmod(db1Path, 0o000)
        defer { chmod(db1Path, 0o644) }

        let res2 = try await reader.scan(cachedEntries: res1.updatedCache)
        #expect(res2.summary.scannedDatabaseCount == 2)
        #expect(res2.summary.reusedCachedDatabaseCount == 2)
        #expect(res2.summary.failedDatabaseCount == 0)
        #expect(res2.summary.totals == s1.totals)

        try? FileManager.default.removeItem(atPath: db2Path)
        try? FileManager.default.removeItem(atPath: db2Path + "-wal")
        try? FileManager.default.removeItem(atPath: db2Path + "-shm")
        try writeConversationDB(
            at: db2Path,
            genBlobs: [encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")],
            stepBlobs: [
                encodeStepMetadata(timestampSeconds: tsDec6UtcMorning, modelEnum: 1528, nonCachedInput: 500, output: 50, cacheRead: 1_000, thinking: 10),
                encodeStepMetadata(timestampSeconds: tsDec6UtcMorning, modelEnum: 1528, nonCachedInput: 400, output: 50, cacheRead: 1_000, thinking: 10)
            ]
        )
        let res3 = try await reader.scan(cachedEntries: res2.updatedCache)
        #expect(res3.summary.reusedCachedDatabaseCount == 1)
        #expect(res3.summary.failedDatabaseCount == 0)
        #expect(res3.summary.totals.steps == 5)
        #expect(res3.summary.totals.nonCachedInputTokens == 4_000)
    }

    @Test("UsageMerger combines ocx and agy reports, stacks Gemini family, keeps ocx-only cost and coverage")
    func usageMergerCombinesOcxAndAgy() throws {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_522_400)
        let ocxToday = try OcxUsageMapper.map(jsonData: FixtureLoader.loadData("ocx-usage-today.json"), expectedRange: .today, timeZone: utc)

        let agySummary = AgyTokenHistorySummary(
            totals: AgyTokenTotals(
                steps: 10,
                nonCachedInputTokens: 1_000,
                outputTokens: 300,
                cacheReadTokens: 8_700,
                thinkingTokens: 120
            ),
            span: DateSpan(start: "2026-12-06", end: "2026-12-06"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [
                AgyTokenModelRow(
                    model: "gemini-4-hydrogen",
                    steps: 6,
                    nonCachedInputTokens: 600,
                    outputTokens: 200,
                    cacheReadTokens: 5_200,
                    thinkingTokens: 120
                ),
                AgyTokenModelRow(
                    model: "claude-opus-5-5",
                    steps: 4,
                    nonCachedInputTokens: 400,
                    outputTokens: 100,
                    cacheReadTokens: 3_500,
                    thinkingTokens: 0
                )
            ],
            dailyByDate: [
                AgyTokenDayPoint(
                    date: "2026-12-06",
                    steps: 10,
                    nonCachedInputTokens: 1_000,
                    outputTokens: 300,
                    cacheReadTokens: 8_700,
                    thinkingTokens: 120,
                    models: [
                        AgyTokenModelRow(
                            model: "gemini-4-hydrogen",
                            steps: 6,
                            nonCachedInputTokens: 600,
                            outputTokens: 200,
                            cacheReadTokens: 5_200,
                            thinkingTokens: 120
                        ),
                        AgyTokenModelRow(
                            model: "claude-opus-5-5",
                            steps: 4,
                            nonCachedInputTokens: 400,
                            outputTokens: 100,
                            cacheReadTokens: 3_500,
                            thinkingTokens: 0
                        )
                    ]
                )
            ]
        )

        let merged = try #require(UsageMerger.merge(
            ocx: ocxToday,
            agy: agySummary,
            range: .today,
            now: now,
            timeZone: utc
        ))

        #expect(merged.summary.requests == ocxToday.summary.requests + 10)
        #expect(merged.summary.totalTokens == ocxToday.summary.totalTokens + 10_000)
        #expect(merged.summary.reasoningOutputTokens == ocxToday.summary.reasoningOutputTokens + 120)
        #expect(merged.summary.estimatedCostUsd == ocxToday.summary.estimatedCostUsd)
        #expect(merged.summary.coverageRatio == ocxToday.summary.coverageRatio)

        let expectedHitRate = Double(ocxToday.summary.cachedInputTokens + 8_700)
            / Double((ocxToday.summary.cacheObservedInputTokens ?? 0) + 9_700)
        #expect(abs((merged.summary.cacheHitRate ?? 0) - expectedHitRate) < 1e-9)

        let mergedModels = merged.mergedModels
        let gemini = try #require(mergedModels.first { $0.canonicalID == "gemini-4-hydrogen" })
        #expect(gemini.family == .gemini)
        #expect(gemini.estimatedCostUsd == nil)
        #expect(gemini.sources.map(\.provider) == ["agy"])
        #expect(gemini.nonCachedTotalTokens == 800)

        let opus = try #require(mergedModels.first { $0.canonicalID == "claude-opus-5-5" })
        #expect(opus.sources.contains { $0.provider == "agy" && $0.requests == 4 })

        let dayPoint = try #require(merged.days.first { $0.date == "2026-12-06" })
        #expect((dayPoint.tokensByFamily[.gemini] ?? 0) == 6_000)
    }

    @Test("Repeated response ids count once and a conversation in two roots counts once")
    func agyTokenHistoryDeduplicates() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cliDir = tempDir.appendingPathComponent("cli")
        let backupDir = tempDir.appendingPathComponent("backup")
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)

        let timestamp: Int64 = 1_796_522_400
        let generations = [encodeGenMetadata(enumID: 1535, modelID: "gemini-4-neon")]
        let steps = [
            encodeStepMetadata(timestampSeconds: timestamp, modelEnum: 1535, nonCachedInput: 100, output: 10, cacheRead: 1_000, thinking: 4, responseID: "resp-a"),
            encodeStepMetadata(timestampSeconds: timestamp, modelEnum: 1535, nonCachedInput: 100, output: 10, cacheRead: 1_000, thinking: 4, responseID: "resp-a"),
            encodeStepMetadata(timestampSeconds: timestamp, modelEnum: 1535, nonCachedInput: 200, output: 20, cacheRead: 2_000, thinking: 8, responseID: "resp-b"),
            encodeStepMetadata(timestampSeconds: timestamp, modelEnum: 1535, nonCachedInput: 300, output: 30, cacheRead: 0, thinking: 0)
        ]
        try writeConversationDB(at: cliDir.appendingPathComponent("conv-x.db").path, genBlobs: generations, stepBlobs: steps)
        try writeConversationDB(at: backupDir.appendingPathComponent("conv-x.db").path, genBlobs: generations, stepBlobs: steps)

        let reader = AgyTokenHistoryReader(directories: [cliDir.path, backupDir.path], timeZone: TimeZone(identifier: "UTC")!)
        let result = try await reader.scan()
        let totals = result.summary.totals

        #expect(result.summary.scannedDatabaseCount == 1)
        #expect(totals.steps == 3)
        #expect(totals.nonCachedInputTokens == 600)
        #expect(totals.outputTokens == 60)
        #expect(totals.cacheReadTokens == 3_000)
        #expect(totals.thinkingTokens == 12)
        #expect(result.summary.models.first?.model == "gemini-4-neon")
    }

    @Test func heliumEffortsShareOnePricedAntigravityRow() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let generations = [
            encodeGenMetadata(enumID: 801, modelID: "gemini-4-helium"),
            encodeGenMetadata(enumID: 802, modelID: "gemini-helium-low")
        ]
        let steps = [UInt64(801), 802].map { model in
            encodeStepMetadata(
                timestampSeconds: 1_797_940_800, modelEnum: model, nonCachedInput: 100_000,
                output: 10_000, cacheRead: 200_000, thinking: 100
            )
        }
        try writeConversationDB(at: dir.appendingPathComponent("conversation.db").path, genBlobs: generations, stepBlobs: steps)
        let result = try await AgyTokenHistoryReader(directories: [dir.path], timeZone: .gmt).scan()
        #expect(result.summary.models.map(\.model) == ["gemini-helium"])
        #expect(result.summary.totals.steps == 2)
        #expect(abs((result.summary.totals.estimatedCostUsd ?? 0) - 0.48) < 1e-9)
    }

    @Test("Identical response IDs in distinct conversations stay separate on a cached scan")
    func responseIdentityIsScopedToTheConversation() async throws {
        let root = try createTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let step = encodeStepMetadata(
            timestampSeconds: 1_796_522_400, modelEnum: 1535,
            nonCachedInput: 100, output: 10, cacheRead: 20, thinking: 0, responseID: "same"
        )
        let first = root.appendingPathComponent("conv-one.db")
        try writeConversationDB(
            at: first.path, genBlobs: [encodeGenMetadata(enumID: 1535, modelID: "gemini-4-neon")],
            stepBlobs: [step, step], cleanCloseWAL: true
        )
        try FileManager.default.copyItem(at: first, to: root.appendingPathComponent("conv-two.db"))
        let reader = AgyTokenHistoryReader(directories: [root.path], timeZone: .gmt)
        let fresh = try await reader.scan()
        let cached = try await reader.scan(cachedEntries: fresh.updatedCache)
        for result in [fresh, cached] {
            #expect(result.summary.scannedDatabaseCount == 2)
            #expect(result.summary.totals.steps == 2)
            #expect(result.summary.totals.nonCachedInputTokens == 200)
            #expect(result.summary.totals.outputTokens == 20)
        }
    }

    @Test("P1-1: Saturating arithmetic clamps huge token sums to Int64.max across rows, databases, and UsageMerger")
    func saturatingTokenAdditionPreventsOverflow() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cliDir = tempDir.appendingPathComponent("cli")
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)

        let timestamp: Int64 = 1_796_522_400
        let hugeInput = UInt64.max
        let halfMaxPlus: UInt64 = UInt64(Int64.max / 2) + 500
        let generations = [encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")]

        try writeConversationDB(
            at: cliDir.appendingPathComponent("conv-overflow-1.db").path,
            genBlobs: generations,
            stepBlobs: [
                encodeStepMetadata(
                    timestampSeconds: timestamp,
                    modelEnum: 1528,
                    nonCachedInput: hugeInput,
                    output: 100,
                    cacheWrite: halfMaxPlus,
                    cacheRead: halfMaxPlus,
                    thinking: halfMaxPlus
                ),
                encodeStepMetadata(
                    timestampSeconds: timestamp,
                    modelEnum: 1528,
                    nonCachedInput: halfMaxPlus,
                    output: halfMaxPlus,
                    cacheWrite: halfMaxPlus,
                    cacheRead: halfMaxPlus,
                    thinking: halfMaxPlus
                )
            ]
        )
        try writeConversationDB(
            at: cliDir.appendingPathComponent("conv-overflow-2.db").path,
            genBlobs: generations,
            stepBlobs: [
                encodeStepMetadata(
                    timestampSeconds: timestamp,
                    modelEnum: 1528,
                    nonCachedInput: halfMaxPlus,
                    output: halfMaxPlus,
                    cacheWrite: halfMaxPlus,
                    cacheRead: halfMaxPlus,
                    thinking: halfMaxPlus
                )
            ]
        )

        let utc = TimeZone(identifier: "UTC")!
        let reader = AgyTokenHistoryReader(directories: [cliDir.path], timeZone: utc)
        let result = try await reader.scan()
        let totals = result.summary.totals

        #expect(totals.steps == 3)
        #expect(totals.nonCachedInputTokens == Int64.max)
        #expect(totals.outputTokens == Int64.max)
        #expect(totals.cacheReadTokens == Int64.max)
        #expect(totals.cacheWriteTokens == Int64.max)
        #expect(totals.thinkingTokens == Int64.max)
        #expect(totals.totalTokens == Int64.max)
        #expect(totals.nonCachedTotalTokens == Int64.max)
        #expect(totals.inputTokensIncludingCache == Int64.max)

        let now = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let ocxHuge = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: now,
            summary: UsageSummary(
                requests: 5,
                measuredRequests: 5,
                unreportedRequests: 0,
                inputTokens: Int64.max - 10,
                outputTokens: 50,
                cachedInputTokens: 20,
                cacheCreationInputTokens: 10,
                cacheObservedInputTokens: Int64.max - 10,
                reasoningOutputTokens: 50,
                totalTokens: Int64.max - 1,
                coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(
                    date: "2026-12-06",
                    requests: 5,
                    measuredRequests: 5,
                    totalTokens: Int64.max - 1,
                    nonCachedTokens: Int64.max - 5,
                    models: [
                        UsageModelRow(
                            provider: .openai,
                            model: "gpt-6.2-sol",
                            requests: 5,
                            inputTokens: Int64.max - 10,
                            outputTokens: 9,
                            cacheReadInputTokens: 0,
                            cacheCreationInputTokens: 0,
                            cacheObservedInputTokens: Int64.max - 10,
                            totalTokens: Int64.max - 1
                        )
                    ]
                )
            ],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )

        let merged = try #require(UsageMerger.merge(
            ocx: ocxHuge,
            agy: result.summary,
            range: .today,
            now: now,
            timeZone: utc
        ))
        #expect(merged.summary.totalTokens == Int64.max)
        #expect(merged.summary.inputTokens == Int64.max)
        #expect(merged.summary.outputTokens == Int64.max)
        #expect(merged.summary.cachedInputTokens == Int64.max)
        #expect(merged.summary.cacheCreationInputTokens == Int64.max)
        #expect(merged.summary.reasoningOutputTokens == Int64.max)
        #expect(merged.days.first?.totalTokens == Int64.max)
        #expect(merged.days.first?.nonCachedTokens == Int64.max)
    }

    @Test("P1-2: Symlink database files and symlink root directories are skipped and blocked from SQLite open")
    func symlinkDatabasesAndRootsAreRejected() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cliDir = tempDir.appendingPathComponent("cli")
        let outsideDir = tempDir.appendingPathComponent("outside")
        let symlinkRoot = tempDir.appendingPathComponent("symlink-root")
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)

        let outsideDB = outsideDir.appendingPathComponent("secret-outside.db")
        try writeConversationDB(
            at: outsideDB.path,
            genBlobs: [encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")],
            stepBlobs: [
                encodeStepMetadata(timestampSeconds: 1_796_522_400, modelEnum: 1528, nonCachedInput: 999, output: 111)
            ]
        )

        let escapeLink = cliDir.appendingPathComponent("escape.db")
        try FileManager.default.createSymbolicLink(at: escapeLink, withDestinationURL: outsideDB)

        try FileManager.default.createSymbolicLink(at: symlinkRoot, withDestinationURL: outsideDir)

        let readerWithRealAndSymlinkRoot = AgyTokenHistoryReader(
            directories: [cliDir.path, symlinkRoot.path],
            timeZone: TimeZone(identifier: "UTC")!
        )
        let res = try await readerWithRealAndSymlinkRoot.scan()
        #expect(res.summary.scannedDatabaseCount == 0)
        #expect(res.summary.totals.steps == 0)
        #expect(readerWithRealAndSymlinkRoot.readConversationCheck(conversationID: "escape") == nil)
        #expect(readerWithRealAndSymlinkRoot.readConversationCheck(conversationID: "../outside/secret-outside") == nil)

        let readerOnlySymlinkRoot = AgyTokenHistoryReader(
            directories: [symlinkRoot.path],
            timeZone: TimeZone(identifier: "UTC")!
        )
        await #expect(throws: SourceError.fileMissing) {
            _ = try await readerOnlySymlinkRoot.scan()
        }

        let canonicalCli = String(cString: realpath(cliDir.path, nil)!)
        #expect(throws: SourceError.self) {
            _ = try ReadOnlySQLite.withConnection(atPath: escapeLink.path, expectedContainmentDirectory: canonicalCli) { db in
                try db.tableExists("steps")
            }
        }

        let outsideConv = outsideDir.appendingPathComponent("conversations")
        try FileManager.default.createDirectory(at: outsideConv, withIntermediateDirectories: true)
        try writeConversationDB(
            at: outsideConv.appendingPathComponent("hidden.db").path,
            genBlobs: [encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")],
            stepBlobs: [encodeStepMetadata(timestampSeconds: 1_796_522_400, modelEnum: 1528, nonCachedInput: 777, output: 11)]
        )
        let midLink = tempDir.appendingPathComponent("mid-link")
        try FileManager.default.createSymbolicLink(at: midLink, withDestinationURL: outsideDir)
        let intermediateSymlinkRoot = midLink.appendingPathComponent("conversations")

        let readerWithIntermediateLink = AgyTokenHistoryReader(
            directories: [intermediateSymlinkRoot.path],
            timeZone: TimeZone(identifier: "UTC")!
        )
        await #expect(throws: SourceError.fileMissing) {
            _ = try await readerWithIntermediateLink.scan()
        }

        let fakeHome = tempDir.appendingPathComponent("fake-home")
        try FileManager.default.createDirectory(at: fakeHome, withIntermediateDirectories: true)
        let outsideGemini = outsideDir.appendingPathComponent("gemini-store")
        let outsideCliConv = outsideGemini.appendingPathComponent("antigravity-cli/conversations")
        try FileManager.default.createDirectory(at: outsideCliConv, withIntermediateDirectories: true)
        try writeConversationDB(
            at: outsideCliConv.appendingPathComponent("escaped.db").path,
            genBlobs: [encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")],
            stepBlobs: [encodeStepMetadata(timestampSeconds: 1_796_522_400, modelEnum: 1528, nonCachedInput: 888, output: 22)]
        )
        try FileManager.default.createSymbolicLink(
            at: fakeHome.appendingPathComponent(".gemini"),
            withDestinationURL: outsideGemini
        )
        let readerWithSymlinkHome = AgyTokenHistoryReader(homeDirectory: fakeHome.path, timeZone: TimeZone(identifier: "UTC")!)
        await #expect(throws: SourceError.fileMissing) {
            _ = try await readerWithSymlinkHome.scan()
        }

        if cliDir.path.hasPrefix("/private/var/") {
            let varAliasPath = String(cliDir.path.dropFirst("/private".count))
            let varRealDB = cliDir.appendingPathComponent("real.db")
            try writeConversationDB(
                at: varRealDB.path,
                genBlobs: [encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")],
                stepBlobs: [encodeStepMetadata(timestampSeconds: 1_796_522_400, modelEnum: 1528, nonCachedInput: 100, output: 10)]
            )
            let varReader = AgyTokenHistoryReader(directories: [varAliasPath], timeZone: TimeZone(identifier: "UTC")!)
            await #expect(throws: SourceError.fileMissing) {
                _ = try await varReader.scan()
            }
        }
    }

    @Test("P2-3, P2-4 & P2-13: Reader version or timezone change triggers rescan, and cache keys/fingerprints omit paths")
    func readerVersionTimeZoneInvalidationAndRedactedKeys() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cliDir = tempDir.appendingPathComponent("cli")
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)

        let lateUTC: Int64 = 1_796_599_800
        let dbFile = cliDir.appendingPathComponent("alice@example.com.db")
        try writeConversationDB(
            at: dbFile.path,
            genBlobs: [encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")],
            stepBlobs: [
                encodeStepMetadata(
                    timestampSeconds: lateUTC,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 20,
                    cacheWrite: 300,
                    cacheRead: 400,
                    thinking: 5,
                    responseID: "dup-1"
                ),
                encodeStepMetadata(
                    timestampSeconds: lateUTC,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 20,
                    cacheWrite: 300,
                    cacheRead: 400,
                    thinking: 5,
                    responseID: "dup-1"
                )
            ]
        )

        let london = TimeZone(identifier: "Europe/London")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!

        let londonReader = AgyTokenHistoryReader(directories: [cliDir.path], timeZone: london)
        let londonRes = try await londonReader.scan()
        #expect(londonRes.summary.span == DateSpan(start: "2026-12-06", end: "2026-12-06"))
        #expect(londonRes.summary.totals.steps == 1)
        #expect(londonRes.summary.totals.cacheWriteTokens == 300)
        #expect(londonRes.summary.totals.totalTokens == 520)
        #expect(londonRes.summary.totals.nonCachedTotalTokens == 120)

        let snapshotCache = AppSnapshotCache(
            savedAt: Date(timeIntervalSince1970: 1_800_000_000),
            ocxAccounts: SourceFetchState(),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(),
            agyTokenHistory: SourceFetchState(value: londonRes.summary),
            agyTokenFileCache: londonRes.updatedCache,
            agyTokenTimeZoneIdentifier: london.identifier
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let jsonText = String(data: try encoder.encode(snapshotCache), encoding: .utf8) ?? ""
        #expect(!jsonText.contains("alice@example.com"))
        #expect(!jsonText.contains("@"))
        #expect(!jsonText.contains(".db"))
        #expect(!jsonText.contains(tempDir.path))
        #expect(!jsonText.contains("/Users/"))
        let onlyKey = try #require(londonRes.updatedCache.keys.first)
        #expect(onlyKey.hasPrefix("0:"))
        #expect(onlyKey.count == 2 + 16)

        let tokyoReader = AgyTokenHistoryReader(directories: [cliDir.path], timeZone: tokyo)
        let tokyoRes = try await tokyoReader.scan(cachedEntries: londonRes.updatedCache)
        #expect(tokyoRes.summary.reusedCachedDatabaseCount == 0)
        #expect(tokyoRes.summary.span == DateSpan(start: "2026-12-07", end: "2026-12-07"))

        let entry = try #require(londonRes.updatedCache[onlyKey])
        let staleVersionEntry = AgyTokenFileCacheEntry(
            readerVersion: 1,
            timeZoneIdentifier: london.identifier,
            fingerprint: entry.fingerprint,
            dailyBuckets: [
                AgyTokenDayPoint(
                    date: "2026-12-06",
                    steps: 99,
                    nonCachedInputTokens: 9999,
                    outputTokens: 999,
                    cacheReadTokens: 0,
                    thinkingTokens: 0,
                    models: [
                        AgyTokenModelRow(
                            model: "gemini-4-hydrogen",
                            steps: 99,
                            nonCachedInputTokens: 9999,
                            outputTokens: 999,
                            cacheReadTokens: 0,
                            thinkingTokens: 0
                        )
                    ]
                )
            ]
        )
        let upgradedRes = try await londonReader.scan(cachedEntries: [onlyKey: staleVersionEntry])
        #expect(upgradedRes.summary.reusedCachedDatabaseCount == 0)
        #expect(upgradedRes.summary.totals.steps == 1)
    }

    @Test("P2-5, P2-6, P2-7, P2-11, P2-14: UsageMerger aligns local calendar days, preserves ocx-only .other residual, handles cache denominator & 9.4")
    func usageMergerAlignmentResidualCacheAndWriteTokens() throws {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let dec7 = TimestampNormalizer.startOfDay(dateString: "2026-12-07", timeZone: tokyo)!.addingTimeInterval(10 * 3600)

        let agyOnlyDec7 = AgyTokenHistorySummary(
            totals: AgyTokenTotals(steps: 2, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 800, cacheWriteTokens: 500, thinkingTokens: 5),
            span: DateSpan(start: "2026-12-07", end: "2026-12-07"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [
                AgyTokenModelRow(model: "gemini-4-hydrogen", steps: 2, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 800, cacheWriteTokens: 500, thinkingTokens: 5)
            ],
            dailyByDate: [
                AgyTokenDayPoint(
                    date: "2026-12-07",
                    steps: 2,
                    nonCachedInputTokens: 100,
                    outputTokens: 20,
                    cacheReadTokens: 800,
                    cacheWriteTokens: 500,
                    thinkingTokens: 5,
                    models: [
                        AgyTokenModelRow(model: "gemini-4-hydrogen", steps: 2, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 800, cacheWriteTokens: 500, thinkingTokens: 5)
                    ]
                )
            ]
        )

        let staleOcxToday = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: dec7.addingTimeInterval(-12 * 3600),
            summary: UsageSummary(
                requests: 100,
                measuredRequests: 100,
                unreportedRequests: 0,
                inputTokens: 10_000,
                outputTokens: 1_000,
                cachedInputTokens: 0,
                cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0,
                totalTokens: 11_000,
                coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "2026-12-06", requests: 100, measuredRequests: 100, totalTokens: 11_000)
            ],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )

        let todayOnlyAgy = try #require(UsageMerger.merge(
            ocx: staleOcxToday,
            agy: agyOnlyDec7,
            range: .today,
            now: dec7,
            timeZone: tokyo
        ))
        #expect(todayOnlyAgy.summary.requests == 2)
        #expect(todayOnlyAgy.summary.totalTokens == 920)
        #expect(todayOnlyAgy.summary.cacheCreationInputTokens == 500)
        #expect(todayOnlyAgy.summary.nonCachedTotalTokens == 120)
        #expect(todayOnlyAgy.participatingSources == [.agy])

        let emptyToday = UsageMerger.merge(ocx: staleOcxToday, agy: nil, range: .today, now: dec7, timeZone: tokyo)
        #expect(emptyToday == nil)

        let staleOcx7d = UsageReport(
            range: .sevenDays,
            surface: .all,
            generatedAt: dec7.addingTimeInterval(-12 * 3600),
            summary: UsageSummary(
                requests: 15,
                measuredRequests: 15,
                unreportedRequests: 0,
                inputTokens: 1500,
                outputTokens: 150,
                cachedInputTokens: 0,
                cacheCreationInputTokens: 0,
                cacheObservedInputTokens: 1500,
                reasoningOutputTokens: 0,
                totalTokens: 1650,
                coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "2026-11-30", requests: 10, measuredRequests: 10, totalTokens: 1100, models: [
                    UsageModelRow(provider: .openai, model: "gpt-6.2-sol", requests: 10, measuredRequests: 10, inputTokens: 1000, outputTokens: 100, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, cacheObservedInputTokens: 1000, totalTokens: 1100)
                ]),
                UsageDayPoint(date: "2026-12-01", requests: 5, measuredRequests: 5, totalTokens: 550, models: [
                    UsageModelRow(provider: .openai, model: "gpt-6.2-sol", requests: 5, measuredRequests: 5, inputTokens: 500, outputTokens: 50, cacheReadInputTokens: 0, cacheCreationInputTokens: 0, cacheObservedInputTokens: 500, totalTokens: 550)
                ])
            ],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let merged7d = try #require(UsageMerger.merge(ocx: staleOcx7d, agy: agyOnlyDec7, range: .sevenDays, now: dec7, timeZone: tokyo))
        #expect(merged7d.summary.requests == 7)
        #expect(merged7d.days.map(\.date) == ["2026-12-01", "2026-12-07"])
        #expect(merged7d.participatingSources == [.ocx, .agy])

        let dec6 = TimestampNormalizer.startOfDay(dateString: "2026-12-06", timeZone: tokyo)!.addingTimeInterval(10 * 3600)
        let ocxDec6NoModelsNoObs = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: dec6,
            summary: UsageSummary(
                requests: 4,
                measuredRequests: 4,
                unreportedRequests: 0,
                inputTokens: 90,
                outputTokens: 10,
                cachedInputTokens: 9,
                cacheCreationInputTokens: 0,
                cacheObservedInputTokens: nil,
                reasoningOutputTokens: 0,
                totalTokens: 100,
                coverageRatio: 1.0,
                rawCacheHitRate: 0.10
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(date: "2026-12-06", requests: 4, measuredRequests: 4, totalTokens: 100, models: [])
            ],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let agyDec6 = AgyTokenHistorySummary(
            totals: AgyTokenTotals(steps: 1, nonCachedInputTokens: 15, outputTokens: 5, cacheReadTokens: 0, cacheWriteTokens: 0, thinkingTokens: 0),
            span: DateSpan(start: "2026-12-06", end: "2026-12-06"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [AgyTokenModelRow(model: "gemini-4-hydrogen", steps: 1, nonCachedInputTokens: 15, outputTokens: 5, cacheReadTokens: 0, thinkingTokens: 0)],
            dailyByDate: [
                AgyTokenDayPoint(date: "2026-12-06", steps: 1, nonCachedInputTokens: 15, outputTokens: 5, cacheReadTokens: 0, thinkingTokens: 0, models: [
                    AgyTokenModelRow(model: "gemini-4-hydrogen", steps: 1, nonCachedInputTokens: 15, outputTokens: 5, cacheReadTokens: 0, thinkingTokens: 0)
                ])
            ]
        )

        let mergedDec6 = try #require(UsageMerger.merge(ocx: ocxDec6NoModelsNoObs, agy: agyDec6, range: .today, now: dec6, timeZone: tokyo))
        #expect(mergedDec6.summary.cacheHitRate == nil)
        let dayDec6 = try #require(mergedDec6.days.first)
        #expect(dayDec6.totalTokens == 120)
        #expect(dayDec6.tokensByFamily[.other] == 100)
        #expect(dayDec6.tokensByFamily[.gemini] == 20)

        let ocxDec7 = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: dec7,
            summary: ocxDec6NoModelsNoObs.summary,
            truncation: UsageTruncationFlags(),
            days: [UsageDayPoint(date: "2026-12-07", requests: 4, measuredRequests: 4, totalTokens: 100)],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let mergedOnlyOcxDec7 = try #require(UsageMerger.merge(ocx: ocxDec7, agy: agyDec6, range: .today, now: dec7, timeZone: tokyo))
        #expect(mergedOnlyOcxDec7.participatingSources == [.ocx])
    }

    @Test("P3-18: ProtobufWireDecoder rejects field numbers > 2^29-1 and gen_metadata bad rows do not leak partial mappings")
    func protobufFieldNumberUpperBoundAndAtomicGenMetadata() async throws {
        var badWriter = ProtoWriter()
        badWriter.writeVarintField(1 << 29, value: 1)
        #expect(throws: ProtobufWireError.invalidFieldNumber) {
            try ProtobufWireDecoder.decodeFields(badWriter.data) { _, _ in }
        }

        var maxValidWriter = ProtoWriter()
        maxValidWriter.writeVarintField(Int(ProtobufWireDecoder.maxFieldNumber), value: 7)
        var observedField = 0
        try ProtobufWireDecoder.decodeFields(maxValidWriter.data) { field, val in
            observedField = field
            #expect(val.varintValue == 7)
        }
        #expect(observedField == Int(ProtobufWireDecoder.maxFieldNumber))

        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cliDir = tempDir.appendingPathComponent("cli")
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)

        var badGenBlob = encodeGenMetadata(enumID: 777, modelID: "should-not-apply")
        badGenBlob.append(contentsOf: [0x12, 0x10, 0x41])

        try writeConversationDB(
            at: cliDir.appendingPathComponent("atomic-gen.db").path,
            genBlobs: [badGenBlob],
            stepBlobs: [
                encodeStepMetadata(timestampSeconds: 1_796_522_400, modelEnum: 777, nonCachedInput: 50, output: 10)
            ]
        )

        let reader = AgyTokenHistoryReader(directories: [cliDir.path], timeZone: TimeZone(identifier: "UTC")!)
        let res = try await reader.scan()
        #expect(res.summary.skippedStepRows == 1)
        #expect(res.summary.models.first?.model == "agy-model-777")
    }

    @Test("New P1 & A3-11: Negative, Int64.min, and Int64.max day/model counts saturate safely in UsageModels and UsageMerger")
    func negativeAndExtremeCountsDoNotUnderflow() throws {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_522_400)

        let badSummary = UsageSummary(
            requests: Int.min,
            measuredRequests: Int.min,
            unreportedRequests: Int.min,
            inputTokens: Int64.min,
            outputTokens: Int64.min,
            cachedInputTokens: Int64.max,
            cacheCreationInputTokens: Int64.max,
            excludedCacheCreationTokens: -5,
            cacheObservedInputTokens: Int64.min,
            reasoningOutputTokens: Int64.min,
            totalTokens: Int64.min,
            coverageRatio: 1.0
        )
        #expect(badSummary.nonCachedInputTokens == 0)
        #expect(badSummary.nonCachedTotalTokens == 0)

        let negativeDayHugeModels = UsageDayPoint(
            date: "2026-12-06",
            requests: Int.min,
            measuredRequests: -10,
            totalTokens: Int64.min,
            models: [
                UsageModelRow(
                    provider: .openai,
                    model: "gpt-6.2-sol",
                    requests: Int.max,
                    measuredRequests: Int.max,
                    inputTokens: Int64.max,
                    outputTokens: 100,
                    cacheReadInputTokens: Int64.max,
                    cacheCreationInputTokens: 0,
                    cacheObservedInputTokens: Int64.max,
                    totalTokens: Int64.max
                ),
                UsageModelRow(
                    provider: .anthropic,
                    model: "claude-opus-5-5",
                    requests: Int.max,
                    measuredRequests: Int.max,
                    inputTokens: Int64.max,
                    outputTokens: 100,
                    cacheReadInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    cacheObservedInputTokens: Int64.max,
                    totalTokens: Int64.max
                )
            ]
        )
        let negativeDayReport = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: now,
            summary: badSummary,
            truncation: UsageTruncationFlags(),
            days: [negativeDayHugeModels],
            models: negativeDayHugeModels.models,
            providers: [],
            apps: [],
            accounts: []
        )

        let ocxOnlyMerged = try #require(UsageMerger.merge(ocx: negativeDayReport, agy: nil, range: .today, now: now, timeZone: utc))
        #expect(ocxOnlyMerged.days.first?.totalTokens == Int64.min)

        let agyToday = AgyTokenHistorySummary(
            totals: AgyTokenTotals(steps: 2, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 0, thinkingTokens: 0),
            span: DateSpan(start: "2026-12-06", end: "2026-12-06"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [AgyTokenModelRow(model: "gemini-4-hydrogen", steps: 2, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 0, thinkingTokens: 0)],
            dailyByDate: [
                AgyTokenDayPoint(date: "2026-12-06", steps: 2, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 0, thinkingTokens: 0, models: [
                    AgyTokenModelRow(model: "gemini-4-hydrogen", steps: 2, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 0, thinkingTokens: 0)
                ])
            ]
        )
        let combined = try #require(UsageMerger.merge(ocx: negativeDayReport, agy: agyToday, range: .today, now: now, timeZone: utc))
        #expect(combined.summary.totalTokens == 120)
        #expect(combined.summary.requests == 2)
    }

    @Test("A3-5 & A3-6: Empty-days ocx requires today+matching range, and combined cache hit rate requires both denominators > 0")
    func emptyDaysOcxAndStrictDualCacheDenominators() throws {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let dec7 = TimestampNormalizer.startOfDay(dateString: "2026-12-07", timeZone: tokyo)!.addingTimeInterval(10 * 3600)
        let dec6 = TimestampNormalizer.startOfDay(dateString: "2026-12-06", timeZone: tokyo)!.addingTimeInterval(10 * 3600)

        let agyDec7 = AgyTokenHistorySummary(
            totals: AgyTokenTotals(steps: 1, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 400, thinkingTokens: 0),
            span: DateSpan(start: "2026-12-07", end: "2026-12-07"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [AgyTokenModelRow(model: "gemini-4-hydrogen", steps: 1, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 400, thinkingTokens: 0)],
            dailyByDate: [
                AgyTokenDayPoint(date: "2026-12-07", steps: 1, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 400, thinkingTokens: 0, models: [
                    AgyTokenModelRow(model: "gemini-4-hydrogen", steps: 1, nonCachedInputTokens: 100, outputTokens: 20, cacheReadTokens: 400, thinkingTokens: 0)
                ])
            ]
        )

        let summaryWithObs = UsageSummary(
            requests: 10,
            measuredRequests: 10,
            unreportedRequests: 0,
            inputTokens: 1_000,
            outputTokens: 100,
            cachedInputTokens: 500,
            cacheCreationInputTokens: 0,
            cacheObservedInputTokens: 1_000,
            reasoningOutputTokens: 0,
            totalTokens: 1_100,
            coverageRatio: 1.0
        )

        let yesterdayEmpty7d = UsageReport(
            range: .sevenDays,
            surface: .all,
            generatedAt: dec6,
            summary: summaryWithObs,
            truncation: UsageTruncationFlags(),
            days: [],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        #expect(UsageMerger.merge(ocx: yesterdayEmpty7d, agy: nil, range: .sevenDays, now: dec7, timeZone: tokyo) == nil)
        let onlyAgyFromYesterday7d = try #require(UsageMerger.merge(ocx: yesterdayEmpty7d, agy: agyDec7, range: .sevenDays, now: dec7, timeZone: tokyo))
        #expect(onlyAgyFromYesterday7d.participatingSources == [.agy])

        let todayEmptyToday = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: dec7,
            summary: summaryWithObs,
            truncation: UsageTruncationFlags(),
            days: [],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        #expect(UsageMerger.merge(ocx: todayEmptyToday, agy: nil, range: .sevenDays, now: dec7, timeZone: tokyo) == nil)

        let todayEmpty7d = UsageReport(
            range: .sevenDays,
            surface: .all,
            generatedAt: dec7,
            summary: summaryWithObs,
            truncation: UsageTruncationFlags(),
            days: [],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let accepted7d = try #require(UsageMerger.merge(ocx: todayEmpty7d, agy: agyDec7, range: .sevenDays, now: dec7, timeZone: tokyo))
        #expect(accepted7d.participatingSources == [.ocx, .agy])

        let agyZeroInput = AgyTokenHistorySummary(
            totals: AgyTokenTotals(steps: 1, nonCachedInputTokens: 0, outputTokens: 50, cacheReadTokens: 0, thinkingTokens: 0),
            span: DateSpan(start: "2026-12-07", end: "2026-12-07"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [AgyTokenModelRow(model: "gemini-4-hydrogen", steps: 1, nonCachedInputTokens: 0, outputTokens: 50, cacheReadTokens: 0, thinkingTokens: 0)],
            dailyByDate: [
                AgyTokenDayPoint(date: "2026-12-07", steps: 1, nonCachedInputTokens: 0, outputTokens: 50, cacheReadTokens: 0, thinkingTokens: 0, models: [
                    AgyTokenModelRow(model: "gemini-4-hydrogen", steps: 1, nonCachedInputTokens: 0, outputTokens: 50, cacheReadTokens: 0, thinkingTokens: 0)
                ])
            ]
        )
        let mergedZeroAgyIn = try #require(UsageMerger.merge(ocx: todayEmptyToday, agy: agyZeroInput, range: .today, now: dec7, timeZone: tokyo))
        #expect(mergedZeroAgyIn.participatingSources == [.ocx, .agy])
        #expect(mergedZeroAgyIn.summary.cacheHitRate == nil)

        let ocxAllZero = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: dec7,
            summary: UsageSummary(
                requests: 0,
                measuredRequests: 0,
                unreportedRequests: 0,
                inputTokens: 0,
                outputTokens: 0,
                cachedInputTokens: 0,
                cacheCreationInputTokens: 0,
                cacheObservedInputTokens: nil,
                reasoningOutputTokens: 0,
                totalTokens: 0,
                coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: [UsageDayPoint(date: "2026-12-07", requests: 0, measuredRequests: 0, totalTokens: 0)],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let mergedZeroOcx = try #require(UsageMerger.merge(ocx: ocxAllZero, agy: agyDec7, range: .today, now: dec7, timeZone: tokyo))
        #expect(mergedZeroOcx.participatingSources == [.ocx, .agy])
        #expect(mergedZeroOcx.summary.cacheHitRate == nil)

        let mergedBoth = try #require(UsageMerger.merge(ocx: todayEmptyToday, agy: agyDec7, range: .today, now: dec7, timeZone: tokyo))
        #expect(abs((mergedBoth.summary.cacheHitRate ?? 0) - 0.6) < 1e-9)
    }

    @Test("AgyTokenHistoryReader prices steps by date and prompt threshold, tracks unpriced tokens, invalidates on catalog version change, and conserves cost through UsageMerger")
    func agyStepByStepPricingLongContextAndVersionInvalidation() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cliDir = tempDir.appendingPathComponent("cli_db", isDirectory: true)
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)

        let utc = TimeZone(secondsFromGMT: 0)!
        let nov30Day = try #require(TimestampNormalizer.startOfDay(dateString: "2026-11-30", timeZone: utc))
        let dec01Day = try #require(TimestampNormalizer.startOfDay(dateString: "2026-12-01", timeZone: utc))
        let tsNov30 = Int64(nov30Day.timeIntervalSince1970) + 3600
        let tsDec01 = Int64(dec01Day.timeIntervalSince1970) + 3600

        let dbPath = cliDir.appendingPathComponent("pricing-test.db").path
        try writeConversationDB(
            at: dbPath,
            genBlobs: [
                encodeGenMetadata(enumID: 101, modelID: "gemini-4-carbon"),
                encodeGenMetadata(enumID: 102, modelID: "claude-haiku-5-5"),
                encodeGenMetadata(enumID: 103, modelID: "unpriced-mystery-model")
            ],
            stepBlobs: [
                encodeStepMetadata(
                    timestampSeconds: tsNov30,
                    modelEnum: 101,
                    nonCachedInput: 1_000_000,
                    output: 500_000,
                    cacheWrite: 0,
                    cacheRead: 2_000_000,
                    responseID: "p-1"
                ),
                encodeStepMetadata(
                    timestampSeconds: tsDec01,
                    modelEnum: 101,
                    nonCachedInput: 1_000_000,
                    output: 500_000,
                    cacheWrite: 0,
                    cacheRead: 2_000_000,
                    responseID: "p-2"
                ),
                encodeStepMetadata(
                    timestampSeconds: tsDec01 + 10,
                    modelEnum: 102,
                    nonCachedInput: 50_000,
                    output: 10_000,
                    cacheWrite: 0,
                    cacheRead: 30_000,
                    responseID: "p-3"
                ),
                encodeStepMetadata(
                    timestampSeconds: tsDec01 + 20,
                    modelEnum: 102,
                    nonCachedInput: 60_000,
                    output: 20_000,
                    cacheWrite: 0,
                    cacheRead: 50_000,
                    responseID: "p-4"
                ),
                encodeStepMetadata(
                    timestampSeconds: tsDec01 + 30,
                    modelEnum: 103,
                    nonCachedInput: 1_000,
                    output: 500,
                    cacheWrite: 3_000,
                    cacheRead: 2_000,
                    responseID: "p-5"
                )
            ],
            cleanCloseWAL: true
        )

        let readerV1 = AgyTokenHistoryReader(
            directories: [cliDir.path],
            timeZone: utc,
            priceCatalogVersion: ModelPriceCatalog.version
        )
        let res1 = try await readerV1.scan()
        #expect(res1.summary.reusedCachedDatabaseCount == 0)
        #expect(abs((res1.summary.totals.estimatedCostUsd ?? 0) - 21.6928) < 1e-6)
        #expect(res1.summary.totals.unpricedTokens == 3_500)

        let carbonRow = try #require(res1.summary.models.first { $0.model == "gemini-4-carbon" })
        #expect(abs((carbonRow.estimatedCostUsd ?? 0) - 21.60) < 1e-6)
        #expect(carbonRow.unpricedTokens == 0)

        let haikuRow = try #require(res1.summary.models.first { $0.model == "claude-haiku-5-5" })
        #expect(abs((haikuRow.estimatedCostUsd ?? 0) - 0.0928) < 1e-6)
        #expect(haikuRow.unpricedTokens == 0)

        let unpricedRow = try #require(res1.summary.models.first { $0.model == "unpriced-mystery-model" })
        #expect(unpricedRow.estimatedCostUsd == nil)
        #expect(unpricedRow.unpricedTokens == 3_500)

        let dayNov30 = try #require(res1.summary.dailyByDate.first { $0.date == "2026-11-30" })
        let dayDec01 = try #require(res1.summary.dailyByDate.first { $0.date == "2026-12-01" })
        #expect(abs((dayNov30.estimatedCostUsd ?? 0) - 7.20) < 1e-6)
        #expect(abs((dayDec01.estimatedCostUsd ?? 0) - 14.4928) < 1e-6)
        #expect(dayDec01.unpricedTokens == 3_500)

        let resCached = try await readerV1.scan(cachedEntries: res1.updatedCache)
        #expect(resCached.summary.reusedCachedDatabaseCount == 1)
        #expect(abs((resCached.summary.totals.estimatedCostUsd ?? 0) - 21.6928) < 1e-6)

        let readerV2 = AgyTokenHistoryReader(
            directories: [cliDir.path],
            timeZone: utc,
            priceCatalogVersion: "2099-01-01.1"
        )
        let resV2 = try await readerV2.scan(cachedEntries: res1.updatedCache)
        #expect(resV2.summary.reusedCachedDatabaseCount == 0)
        #expect(resV2.updatedCache.values.first?.priceCatalogVersion == "2099-01-01.1")

        let emptyOcxSummary = UsageSummary(
            requests: 0,
            measuredRequests: 0,
            unreportedRequests: 0,
            inputTokens: 0,
            outputTokens: 0,
            cachedInputTokens: 0,
            cacheCreationInputTokens: 0,
            cacheObservedInputTokens: nil,
            reasoningOutputTokens: 0,
            totalTokens: 0,
            coverageRatio: 1.0
        )
        let dec01Now = Date(timeIntervalSince1970: Double(tsDec01) + 7200)
        let emptyOcx = UsageReport(
            range: .sevenDays,
            surface: .all,
            generatedAt: dec01Now,
            summary: emptyOcxSummary,
            truncation: UsageTruncationFlags(),
            days: [],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
        let merged = try #require(UsageMerger.merge(ocx: emptyOcx, agy: res1.summary, range: .sevenDays, now: dec01Now, timeZone: utc))
        #expect(abs((merged.summary.agyEstimatedCostUsd ?? 0) - 21.6928) < 1e-6)
        #expect(abs((merged.summary.estimatedCostUsd ?? 0) - 21.6928) < 1e-6)
        #expect(merged.summary.ocxNativeCostUsd == nil)
        #expect(merged.summary.unpricedTokens == 3_500)
    }

    @Test("F5: AgyTokenHistoryReader computes step duration from fields 1 & 7 within 0.05s..30m and bumps readerVersion to 4")
    func agyStepTimingBoundsAndThroughput() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cliDir = tempDir.appendingPathComponent("cli")
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)

        #expect(AgyTokenHistoryReader.currentReaderVersion == 5)

        let baseTs: Int64 = 1_796_522_400
        let dbPath = cliDir.appendingPathComponent("conv-speed.db").path
        try writeConversationDB(
            at: dbPath,
            genBlobs: [
                encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen"),
                encodeGenMetadata(enumID: 2001, modelID: "claude-opus-5-5")
            ],
            stepBlobs: [
                encodeStepMetadata(
                    timestampSeconds: baseTs,
                    timestampNanos: 100_000_000,
                    finishedSeconds: baseTs + 2,
                    finishedNanos: 600_000_000,
                    modelEnum: 1528,
                    nonCachedInput: 1_000,
                    output: 250,
                    cacheRead: 500
                ),
                encodeStepMetadata(
                    timestampSeconds: baseTs + 10,
                    timestampNanos: 0,
                    finishedSeconds: baseTs + 10,
                    finishedNanos: 50_000_000,
                    modelEnum: 1528,
                    nonCachedInput: 200,
                    output: 10,
                    cacheRead: 0
                ),
                encodeStepMetadata(
                    timestampSeconds: baseTs + 100,
                    timestampNanos: 0,
                    finishedSeconds: baseTs + 1900,
                    finishedNanos: 0,
                    modelEnum: 2001,
                    nonCachedInput: 500,
                    output: 1_800,
                    cacheRead: 0
                ),
                encodeStepMetadata(
                    timestampSeconds: baseTs + 20,
                    timestampNanos: 0,
                    finishedSeconds: baseTs + 20,
                    finishedNanos: 49_000_000,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 500,
                    cacheRead: 0
                ),
                encodeStepMetadata(
                    timestampSeconds: baseTs + 200,
                    timestampNanos: 0,
                    finishedSeconds: baseTs + 2000,
                    finishedNanos: 1_000_000,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 999,
                    cacheRead: 0
                ),
                encodeStepMetadata(
                    timestampSeconds: baseTs + 300,
                    timestampNanos: 0,
                    finishedSeconds: baseTs + 302,
                    finishedNanos: 0,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 0,
                    cacheRead: 0
                )
            ],
            cleanCloseWAL: true
        )

        let reader = AgyTokenHistoryReader(directories: [cliDir.path], timeZone: TimeZone(identifier: "UTC")!)
        let result = try await reader.scan()
        let totals = result.summary.totals

        #expect(totals.steps == 6)
        #expect(totals.timedOutputTokens == 2_060)
        #expect(totals.timedDurationMs == 1_802_550)
        let expectedTotalSpeed = 2060.0 / 1802.550
        #expect(abs((totals.throughputTokensPerSec ?? 0) - expectedTotalSpeed) < 1e-6)

        let gem = try #require(result.summary.models.first { $0.model == "gemini-4-hydrogen" })
        #expect(gem.timedOutputTokens == 260)
        #expect(gem.timedDurationMs == 2_550)
        #expect(abs((gem.throughputTokensPerSec ?? 0) - (260.0 / 2.55)) < 1e-6)

        let claude = try #require(result.summary.models.first { $0.model == "claude-opus-5-5" })
        #expect(claude.timedOutputTokens == 1_800)
        #expect(claude.timedDurationMs == 1_800_000)
        #expect(abs((claude.throughputTokensPerSec ?? 0) - 1.0) < 1e-6)

        let v3Entry = AgyTokenFileCacheEntry(
            readerVersion: 3,
            timeZoneIdentifier: "UTC",
            priceCatalogVersion: ModelPriceCatalog.version,
            fingerprint: try #require(result.updatedCache.values.first?.fingerprint),
            dailyBuckets: []
        )
        let cacheKey = try #require(result.updatedCache.keys.first)
        let resAfterV3 = try await reader.scan(cachedEntries: [cacheKey: v3Entry])
        #expect(resAfterV3.summary.reusedCachedDatabaseCount == 0)
        #expect(resAfterV3.summary.totals.timedOutputTokens == 2_060)
    }

    @Test("F7 #6: Out-of-range nanos skip speed only, and integer nanosecond diff enforces closed [50ms, 30m] bounds")
    func f7StepTimingNanosValidationAndExactBounds() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cliDir = tempDir.appendingPathComponent("cli")
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)

        let baseTs: Int64 = 1_796_522_400
        let generations = [encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")]

        try writeConversationDB(
            at: cliDir.appendingPathComponent("conv-f7-timing.db").path,
            genBlobs: generations,
            stepBlobs: [
                encodeStepMetadata(
                    timestampSeconds: baseTs,
                    timestampNanos: 999_999_999,
                    finishedSeconds: baseTs + 1,
                    finishedNanos: 49_999_999,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 10,
                    cacheRead: 0
                ),
                encodeStepMetadata(
                    timestampSeconds: baseTs + 10,
                    timestampNanos: 999_999_999,
                    finishedSeconds: baseTs + 11,
                    finishedNanos: 49_999_998,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 200,
                    cacheRead: 0
                ),
                encodeStepMetadata(
                    timestampSeconds: baseTs + 20,
                    timestampNanos: -1,
                    finishedSeconds: baseTs + 25,
                    finishedNanos: 0,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 300,
                    cacheRead: 0
                ),
                encodeStepMetadata(
                    timestampSeconds: baseTs + 30,
                    timestampNanos: 0,
                    finishedSeconds: baseTs + 35,
                    finishedNanos: 1_000_000_000,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 400,
                    cacheRead: 0
                ),
                encodeStepMetadata(
                    timestampSeconds: baseTs + 100,
                    timestampNanos: 500_000_000,
                    finishedSeconds: baseTs + 1_900,
                    finishedNanos: 500_000_000,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 1_800,
                    cacheRead: 0
                ),
                encodeStepMetadata(
                    timestampSeconds: baseTs + 2_000,
                    timestampNanos: 500_000_000,
                    finishedSeconds: baseTs + 3_800,
                    finishedNanos: 500_000_001,
                    modelEnum: 1528,
                    nonCachedInput: 100,
                    output: 500,
                    cacheRead: 0
                )
            ],
            cleanCloseWAL: true
        )

        let reader = AgyTokenHistoryReader(directories: [cliDir.path], timeZone: TimeZone(identifier: "UTC")!)
        let result = try await reader.scan()
        let totals = result.summary.totals

        #expect(totals.steps == 6)
        #expect(totals.nonCachedInputTokens == 600)
        #expect(totals.outputTokens == 3_210)
        #expect(totals.timedOutputTokens == 1_810)
        #expect(totals.timedDurationMs == 1_800_050)
    }

    @Test("F12 #7: Reader version bump to 5 invalidates cached v4 agy summaries and file entries so unchanged DBs recompute strict nanosecond timing")
    func f12ReaderVersionBumpInvalidatesV4ClampedNanosCacheThroughStoreAndCoordinator() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cliDir = tempDir.appendingPathComponent("cli")
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)

        let baseTs: Int64 = 1_796_522_400
        let dbPath = cliDir.appendingPathComponent("conv-v4-clamped.db").path
        try writeConversationDB(
            at: dbPath,
            genBlobs: [encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")],
            stepBlobs: [
                encodeStepMetadata(
                    timestampSeconds: baseTs,
                    timestampNanos: 1_200_000_000,
                    finishedSeconds: baseTs + 2,
                    finishedNanos: 0,
                    modelEnum: 1528,
                    nonCachedInput: 1_000,
                    output: 500,
                    cacheRead: 0
                )
            ],
            cleanCloseWAL: true
        )

        let utc = TimeZone(identifier: "UTC")!
        let reader = AgyTokenHistoryReader(directories: [cliDir.path], timeZone: utc)
        let currentScan = try await reader.scan()
        let entryV5 = try #require(currentScan.updatedCache.values.first)

        let legacyEntryV4 = AgyTokenFileCacheEntry(
            readerVersion: 4,
            timeZoneIdentifier: utc.identifier,
            priceCatalogVersion: ModelPriceCatalog.version,
            fingerprint: entryV5.fingerprint,
            dailyBuckets: entryV5.dailyBuckets,
            undatedModels: entryV5.undatedModels,
            skippedStepRows: 0
        )
        let staleSummaryV4 = AgyTokenHistorySummary(
            totals: AgyTokenTotals(
                steps: 1,
                nonCachedInputTokens: 1_000,
                outputTokens: 500,
                cacheReadTokens: 0,
                thinkingTokens: 0,
                timedOutputTokens: 500,
                timedDurationMs: 1_001
            ),
            span: DateSpan(start: "2026-12-06", end: "2026-12-06"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [],
            dailyByDate: []
        )
        let cacheURL = tempDir.appendingPathComponent("snapshot-v4.json")
        let store = SnapshotCacheStore(fileURL: cacheURL)
        let now = Date(timeIntervalSince1970: 1_796_558_400)
        try store.save(AppSnapshotCache(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            savedAt: now,
            ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
            agyAccounts: SourceFetchState(staleAfterSeconds: 600),
            ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
            agyTokenHistory: SourceFetchState(value: staleSummaryV4, fetchedAt: now, staleAfterSeconds: 600),
            agyTokenFileCache: Dictionary(uniqueKeysWithValues: currentScan.updatedCache.keys.map { ($0, legacyEntryV4) }),
            agyTokenReaderVersion: 4,
            agyTokenTimeZoneIdentifier: utc.identifier,
            agyTokenPriceCatalogVersion: ModelPriceCatalog.version
        ))

        let loaded = try #require(store.load())
        #expect(loaded.agyTokenHistory.value == nil)
        #expect(loaded.agyTokenFileCache.isEmpty)
        #expect(loaded.agyTokenReaderVersion == 5)

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: StaticDummyOcxClient(),
            agyClient: StaticDummyAgyClient(),
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("missing-codex.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: reader,
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("missing.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("missing-ai.db").path
            ),
            cacheStore: store,
            nowProvider: { now }
        )
        await coordinator.loadCachedSnapshot()
        await coordinator.refreshAgyTokenHistory(force: false)

        let liveSummary = try #require(await coordinator.currentSnapshot().agyTokenHistory.value)
        #expect(liveSummary.totals.nonCachedInputTokens == 1_000)
        #expect(liveSummary.totals.outputTokens == 500)
        #expect(liveSummary.totals.timedOutputTokens == 0)
        #expect(liveSummary.totals.throughputTokensPerSec == nil)
    }

    @Test("Token scan reads extra account conversations after the primary and counts a shared conversation once")
    func extraAccountConversationsMergeWithDeduplication() async throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }
        let utc = TimeZone(identifier: "UTC")!
        let gen = [encodeGenMetadata(enumID: 1528, modelID: "gemini-4-hydrogen")]

        let primaryDir = home.appendingPathComponent(".gemini/antigravity-cli/conversations")
        try FileManager.default.createDirectory(at: primaryDir, withIntermediateDirectories: true)
        try writeConversationDB(
            at: primaryDir.appendingPathComponent("primary-only.db").path,
            genBlobs: gen,
            stepBlobs: [encodeStepMetadata(timestampSeconds: 1_796_522_400, modelEnum: 1528, nonCachedInput: 100, output: 10)]
        )
        try writeConversationDB(
            at: primaryDir.appendingPathComponent("shared.db").path,
            genBlobs: gen,
            stepBlobs: [encodeStepMetadata(timestampSeconds: 1_796_522_400, modelEnum: 1528, nonCachedInput: 50, output: 5)]
        )

        let workDir = home.appendingPathComponent(".agy-accounts/accounts/work/home/.gemini/antigravity-cli/conversations")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        try writeConversationDB(
            at: workDir.appendingPathComponent("work-only.db").path,
            genBlobs: gen,
            stepBlobs: [encodeStepMetadata(timestampSeconds: 1_796_608_800, modelEnum: 1528, nonCachedInput: 30, output: 3)]
        )
        try writeConversationDB(
            at: workDir.appendingPathComponent("shared.db").path,
            genBlobs: gen,
            stepBlobs: [encodeStepMetadata(timestampSeconds: 1_796_522_400, modelEnum: 1528, nonCachedInput: 9_999, output: 999)]
        )

        let reader = AgyTokenHistoryReader(homeDirectory: home.path, timeZone: utc)
        #expect(reader.resolvedDirectories.count == 6)
        #expect(reader.resolvedDirectories.last == workDir.path)

        let result = try await reader.scan()
        #expect(result.summary.scannedDatabaseCount == 3)
        #expect(result.summary.failedDatabaseCount == 0)
        #expect(result.summary.totals.steps == 3)
        #expect(result.summary.totals.nonCachedInputTokens == 180)
        #expect(result.summary.totals.outputTokens == 18)
        #expect(result.summary.dailyByDate.map(\.date) == ["2026-12-06", "2026-12-07"])

        let primaryOnly = try await AgyTokenHistoryReader(directories: [primaryDir.path], timeZone: utc).scan()
        #expect(primaryOnly.summary.totals.nonCachedInputTokens == 150)

        let cachedRescan = try await reader.scan(cachedEntries: result.updatedCache)
        #expect(cachedRescan.summary.reusedCachedDatabaseCount == 3)
        #expect(cachedRescan.summary.totals.steps == 3)
        #expect(cachedRescan.summary.totals.nonCachedInputTokens == 180)
        #expect(cachedRescan.summary.totals.outputTokens == 18)
    }
}

private actor StaticDummyOcxClient: OcxDataClient {
    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] { [] }
    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        UsageReport(
            range: range, surface: surface, generatedAt: Date(),
            summary: UsageSummary(
                requests: 0, measuredRequests: 0, unreportedRequests: 0,
                inputTokens: 0, outputTokens: 0, cachedInputTokens: 0,
                cacheCreationInputTokens: 0, reasoningOutputTokens: 0,
                totalTokens: 0, coverageRatio: 0
            ),
            truncation: UsageTruncationFlags(), days: [], models: [], providers: [], apps: [], accounts: []
        )
    }
}

private actor StaticDummyAgyClient: AgyDataClient {
    func fetchAccounts() async throws -> [QuotaAccount] { [] }
    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        throw SourceError.binaryNotFound(tool: "agy")
    }
}
