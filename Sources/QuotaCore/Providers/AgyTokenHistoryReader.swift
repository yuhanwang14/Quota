import CryptoKit
import Darwin
import Foundation

public struct AgyTokenScanResult: Equatable, Sendable {
    public let summary: AgyTokenHistorySummary
    public let updatedCache: [String: AgyTokenFileCacheEntry]

    public init(summary: AgyTokenHistorySummary, updatedCache: [String: AgyTokenFileCacheEntry]) {
        self.summary = summary
        self.updatedCache = updatedCache
    }
}

public struct AgyTokenHistoryReader: Sendable {
    public static let currentReaderVersion = 5

    private let directories: [String]
    private let homeDirectory: String
    private let usesDefaultHomeRoot: Bool
    private let accountDiscovery: AgyAccountDiscovery?
    private let fixedTimeZone: TimeZone?
    private let timeZoneProvider: (@Sendable () -> TimeZone)?
    private let priceCatalogVersion: String

    public init(
        directories: [String]? = nil,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        timeZone: TimeZone? = nil,
        timeZoneProvider: (@Sendable () -> TimeZone)? = nil,
        priceCatalogVersion: String = ModelPriceCatalog.version
    ) {
        self.homeDirectory = homeDirectory
        if let directories {
            self.directories = directories
            self.usesDefaultHomeRoot = false
            self.accountDiscovery = nil
        } else {
            let home = URL(fileURLWithPath: homeDirectory)
            self.directories = ["antigravity-cli", "antigravity", "antigravity-ide", "antigravity-backup", "antigravity-acp"].map {
                home.appendingPathComponent(".gemini/\($0)/conversations", isDirectory: true).path
            }
            self.usesDefaultHomeRoot = true
            self.accountDiscovery = AgyAccountDiscovery(homeDirectory: homeDirectory)
        }
        self.fixedTimeZone = timeZone
        self.timeZoneProvider = timeZoneProvider
        self.priceCatalogVersion = priceCatalogVersion
    }

    public var isRootInstalled: Bool {
        if usesDefaultHomeRoot {
            let geminiRoot = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".gemini", isDirectory: true)
            let rootNames = ["antigravity-cli", "antigravity", "antigravity-ide", "antigravity-backup", "antigravity-acp"]
            for name in rootNames {
                if SourceRootCheck.directoryExists(atPath: geminiRoot.appendingPathComponent(name, isDirectory: true).path) {
                    return true
                }
            }
            return !(accountDiscovery?.extraAccounts().isEmpty ?? true)
        }
        return directories.contains { SourceRootCheck.directoryExists(atPath: $0) }
    }

    public var resolvedDirectories: [String] {
        directories + (accountDiscovery?.extraAccounts().map(\.conversationsDirectory) ?? [])
    }

    public var effectiveTimeZone: TimeZone {
        timeZoneProvider?() ?? fixedTimeZone ?? (TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current)
    }

    public func scan(cachedEntries: [String: AgyTokenFileCacheEntry] = [:]) async throws -> AgyTokenScanResult {
        let dirs = resolvedDirectories
        let tz = effectiveTimeZone
        let catalogVer = priceCatalogVersion
        return try await Task.detached(priority: .utility) {
            try Self.performScan(directories: dirs, timeZone: tz, priceCatalogVersion: catalogVer, cachedEntries: cachedEntries)
        }.value
    }

    public func readConversationCheck(conversationID: String) -> AgyTokenConversationCheck? {
        guard Self.isSafeSingleFilenameComponent(conversationID) else {
            return nil
        }
        let tz = effectiveTimeZone
        let targetName = "\(conversationID).db"
        guard Self.isSafeSingleFilenameComponent(targetName) else {
            return nil
        }

        for dir in resolvedDirectories {
            let dirCheck = Self.validateDirectory(atPath: dir)
            guard let canonicalRoot = dirCheck.canonicalPath else { continue }
            let dbPath = URL(fileURLWithPath: canonicalRoot).appendingPathComponent(targetName).path
            guard case .safe(let realDBPath) = Self.validateDatabaseFile(atPath: dbPath, withinCanonicalRoot: canonicalRoot) else {
                continue
            }
            guard let parsed = try? Self.readSingleDatabase(atPath: realDBPath, canonicalRoot: canonicalRoot, timeZone: tz) else {
                continue
            }
            var steps = 0
            var inp: Int64 = 0
            var out: Int64 = 0
            var cache: Int64 = 0
            var cacheWrite: Int64 = 0
            var think: Int64 = 0
            for day in parsed.dailyBuckets {
                steps = SaturatingMath.addInt(steps, day.steps)
                inp = SaturatingMath.add(inp, day.nonCachedInputTokens)
                out = SaturatingMath.add(out, day.outputTokens)
                cache = SaturatingMath.add(cache, day.cacheReadTokens)
                cacheWrite = SaturatingMath.add(cacheWrite, day.cacheWriteTokens)
                think = SaturatingMath.add(think, day.thinkingTokens)
            }
            for model in parsed.undatedModels {
                steps = SaturatingMath.addInt(steps, model.steps)
                inp = SaturatingMath.add(inp, model.nonCachedInputTokens)
                out = SaturatingMath.add(out, model.outputTokens)
                cache = SaturatingMath.add(cache, model.cacheReadTokens)
                cacheWrite = SaturatingMath.add(cacheWrite, model.cacheWriteTokens)
                think = SaturatingMath.add(think, model.thinkingTokens)
            }
            return AgyTokenConversationCheck(
                conversationID: conversationID,
                steps: steps,
                nonCachedInputTokens: inp,
                outputTokens: out,
                cacheReadTokens: cache,
                cacheWriteTokens: cacheWrite,
                thinkingTokens: think
            )
        }
        return nil
    }

    public static func collectSafeDatabasePathsForDiagnostics(directories: [String]) -> (
        existingDirectories: [String],
        databasePaths: [String]
    ) {
        let fm = FileManager.default
        var existingDirs: [String] = []
        var dbPaths: [String] = []
        var seenHashes = Set<String>()

        for dir in directories {
            let check = validateDirectory(atPath: dir)
            guard let canonicalRoot = check.canonicalPath else { continue }
            existingDirs.append(canonicalRoot)
            guard let names = try? fm.contentsOfDirectory(atPath: canonicalRoot) else { continue }
            for name in names.sorted() where name.hasSuffix(".db") && isSafeSingleFilenameComponent(name) {
                let fullPath = URL(fileURLWithPath: canonicalRoot).appendingPathComponent(name).path
                guard case .safe(let realDBPath) = validateDatabaseFile(atPath: fullPath, withinCanonicalRoot: canonicalRoot) else {
                    continue
                }
                let fileHash = sha256HexPrefix(name, length: 16)
                if seenHashes.insert(fileHash).inserted {
                    dbPaths.append(realDBPath)
                }
            }
        }
        return (existingDirs, dbPaths)
    }

    private struct TokenAccum {
        var steps: Int = 0
        var nonCachedInput: Int64 = 0
        var output: Int64 = 0
        var cacheRead: Int64 = 0
        var cacheWrite: Int64 = 0
        var thinking: Int64 = 0
        var timedOutputTokens: Int64 = 0
        var timedDurationMs: Int64 = 0
        var estimatedCostUsd: Double?
        var unpricedTokens: Int64 = 0
        var unpricedSteps: Int = 0

        mutating func add(
            steps: Int = 1,
            nonCachedInput: Int64,
            output: Int64,
            cacheRead: Int64,
            cacheWrite: Int64,
            thinking: Int64,
            timedOutputTokens: Int64 = 0,
            timedDurationMs: Int64 = 0,
            estimatedCostUsd: Double? = nil,
            unpricedTokens: Int64 = 0,
            unpricedSteps: Int = 0
        ) {
            self.steps = SaturatingMath.addInt(self.steps, steps)
            self.nonCachedInput = SaturatingMath.add(self.nonCachedInput, max(0, nonCachedInput))
            self.output = SaturatingMath.add(self.output, max(0, output))
            self.cacheRead = SaturatingMath.add(self.cacheRead, max(0, cacheRead))
            self.cacheWrite = SaturatingMath.add(self.cacheWrite, max(0, cacheWrite))
            self.thinking = SaturatingMath.add(self.thinking, max(0, thinking))
            self.timedOutputTokens = SaturatingMath.add(self.timedOutputTokens, max(0, timedOutputTokens))
            self.timedDurationMs = SaturatingMath.add(self.timedDurationMs, max(0, timedDurationMs))
            if let estimatedCostUsd, estimatedCostUsd.isFinite {
                self.estimatedCostUsd = (self.estimatedCostUsd ?? 0) + max(0, estimatedCostUsd)
            }
            self.unpricedTokens = SaturatingMath.add(self.unpricedTokens, max(0, unpricedTokens))
            self.unpricedSteps = SaturatingMath.addInt(self.unpricedSteps, max(0, unpricedSteps))
        }
    }

    private struct SingleDatabaseParse {
        let dailyBuckets: [AgyTokenDayPoint]
        let undatedModels: [AgyTokenModelRow]
        let skippedStepRows: Int
    }

    private struct DirectoryCheckResult {
        let exists: Bool
        let canonicalPath: String?
        let error: SourceError?
    }

    private enum DatabaseFileValidation {
        case safe(realPath: String)
        case missing
        case policyRejected
        case unobservable(SourceError)
    }

    private struct DiscoveredDatabase {
        let rootIndex: Int
        let canonicalRoot: String
        let path: String
        let fileHash: String
        let cacheKey: String
    }

    private static func performScan(
        directories: [String],
        timeZone: TimeZone,
        priceCatalogVersion: String,
        cachedEntries: [String: AgyTokenFileCacheEntry]
    ) throws -> AgyTokenScanResult {
        let tzIdentifier = timeZone.identifier
        let invalidateAllCache = cachedEntries.values.contains {
            $0.readerVersion != currentReaderVersion
                || $0.timeZoneIdentifier != tzIdentifier
                || $0.priceCatalogVersion != priceCatalogVersion
        }
        let trustedCache: [String: AgyTokenFileCacheEntry] = invalidateAllCache ? [:] : cachedEntries

        var existingDirCount = 0
        var failedDirectoryCount = 0
        var unobservableDatabaseCount = 0
        var failedDatabaseCount = 0
        var discovered: [DiscoveredDatabase] = []
        var seenFileHashes = Set<String>()
        var nextCache: [String: AgyTokenFileCacheEntry] = [:]
        var reusedOnErrorCount = 0
        var skippedRowsTotal = 0
        var lastError: Error?

        for (rootIndex, dir) in directories.enumerated() {
            let dirCheck = validateDirectory(atPath: dir)
            if let dirError = dirCheck.error {
                failedDirectoryCount += 1
                lastError = dirError
                retainTrustedCacheForRoot(
                    rootIndex: rootIndex,
                    from: trustedCache,
                    into: &nextCache,
                    seenFileHashes: &seenFileHashes,
                    reusedOnErrorCount: &reusedOnErrorCount,
                    skippedRowsTotal: &skippedRowsTotal
                )
                continue
            }
            guard dirCheck.exists, let canonicalRoot = dirCheck.canonicalPath else {
                continue
            }
            existingDirCount += 1

            let listing = listDirectoryEntries(atPath: canonicalRoot)
            if let listError = listing.error {
                failedDirectoryCount += 1
                lastError = listError
                retainTrustedCacheForRoot(
                    rootIndex: rootIndex,
                    from: trustedCache,
                    into: &nextCache,
                    seenFileHashes: &seenFileHashes,
                    reusedOnErrorCount: &reusedOnErrorCount,
                    skippedRowsTotal: &skippedRowsTotal
                )
                continue
            }
            guard !listing.isMissing, let names = listing.names else {
                continue
            }

            for name in names.sorted() where name.hasSuffix(".db") && isSafeSingleFilenameComponent(name) {
                let fullPath = URL(fileURLWithPath: canonicalRoot).appendingPathComponent(name).path
                let fileHash = sha256HexPrefix(name, length: 16)
                let cacheKey = "\(rootIndex):\(fileHash)"

                switch validateDatabaseFile(atPath: fullPath, withinCanonicalRoot: canonicalRoot) {
                case .safe(let realDBPath):
                    if seenFileHashes.insert(fileHash).inserted {
                        discovered.append(DiscoveredDatabase(
                            rootIndex: rootIndex,
                            canonicalRoot: canonicalRoot,
                            path: realDBPath,
                            fileHash: fileHash,
                            cacheKey: cacheKey
                        ))
                    }
                case .missing:
                    continue
                case .policyRejected:
                    continue
                case .unobservable(let err):
                    if seenFileHashes.insert(fileHash).inserted {
                        unobservableDatabaseCount += 1
                        failedDatabaseCount += 1
                        lastError = err
                        if let prior = trustedCache[cacheKey] {
                            nextCache[cacheKey] = prior
                            reusedOnErrorCount += 1
                            skippedRowsTotal = SaturatingMath.addInt(skippedRowsTotal, prior.skippedStepRows)
                        }
                    }
                }
            }
        }

        guard existingDirCount > 0 || failedDirectoryCount > 0 else {
            throw SourceError.fileMissing
        }

        nextCache.reserveCapacity(nextCache.count + discovered.count)

        var reusedCount = 0

        for item in discovered {
            try Task.checkCancellation()

            let fingerprintResult = makeFingerprint(atPath: item.path, rootIndex: item.rootIndex, fileHash: item.fileHash)
            guard let fingerprint = fingerprintResult.fingerprint else {
                if !fingerprintResult.wasMissing {
                    failedDatabaseCount += 1
                    lastError = fingerprintResult.error
                    if let prior = trustedCache[item.cacheKey] {
                        nextCache[item.cacheKey] = prior
                        reusedOnErrorCount += 1
                        skippedRowsTotal = SaturatingMath.addInt(skippedRowsTotal, prior.skippedStepRows)
                    }
                }
                continue
            }

            if let cached = trustedCache[item.cacheKey], cached.fingerprint == fingerprint {
                nextCache[item.cacheKey] = cached
                reusedCount += 1
                skippedRowsTotal = SaturatingMath.addInt(skippedRowsTotal, cached.skippedStepRows)
                continue
            }

            do {
                let parsed = try readSingleDatabase(
                    atPath: item.path,
                    canonicalRoot: item.canonicalRoot,
                    timeZone: timeZone
                )
                let entry = AgyTokenFileCacheEntry(
                    readerVersion: currentReaderVersion,
                    timeZoneIdentifier: tzIdentifier,
                    priceCatalogVersion: priceCatalogVersion,
                    fingerprint: fingerprint,
                    dailyBuckets: parsed.dailyBuckets,
                    undatedModels: parsed.undatedModels,
                    skippedStepRows: parsed.skippedStepRows
                )
                nextCache[item.cacheKey] = entry
                skippedRowsTotal = SaturatingMath.addInt(skippedRowsTotal, parsed.skippedStepRows)
            } catch {
                failedDatabaseCount += 1
                lastError = error
                if let prior = trustedCache[item.cacheKey] {
                    nextCache[item.cacheKey] = prior
                    reusedOnErrorCount += 1
                    skippedRowsTotal = SaturatingMath.addInt(skippedRowsTotal, prior.skippedStepRows)
                }
            }
        }

        if nextCache.isEmpty && (failedDirectoryCount > 0 || failedDatabaseCount > 0) {
            if let sourceError = lastError as? SourceError {
                throw sourceError
            }
            throw SourceError.databaseOpenFailed(
                summary: TextSanitizer.sanitizeErrorSummary(lastError?.localizedDescription ?? "agy token db scan failed")
            )
        }

        let summary = aggregateEntries(
            Array(nextCache.values),
            scannedDatabaseCount: discovered.count + unobservableDatabaseCount,
            reusedCachedDatabaseCount: reusedCount,
            failedDatabaseCount: failedDatabaseCount,
            failedDirectoryCount: failedDirectoryCount,
            reusedOnErrorDatabaseCount: reusedOnErrorCount,
            skippedStepRows: skippedRowsTotal
        )
        return AgyTokenScanResult(summary: summary, updatedCache: nextCache)
    }

    private static func retainTrustedCacheForRoot(
        rootIndex: Int,
        from trustedCache: [String: AgyTokenFileCacheEntry],
        into nextCache: inout [String: AgyTokenFileCacheEntry],
        seenFileHashes: inout Set<String>,
        reusedOnErrorCount: inout Int,
        skippedRowsTotal: inout Int
    ) {
        for (key, entry) in trustedCache where entry.fingerprint.rootIndex == rootIndex {
            if seenFileHashes.insert(entry.fingerprint.fileHash).inserted {
                nextCache[key] = entry
                reusedOnErrorCount += 1
                skippedRowsTotal = SaturatingMath.addInt(skippedRowsTotal, entry.skippedStepRows)
            }
        }
    }

    private static func readSingleDatabase(
        atPath path: String,
        canonicalRoot: String,
        timeZone: TimeZone
    ) throws -> SingleDatabaseParse {
        let antigravityDirectory = (canonicalRoot as NSString).deletingLastPathComponent
        return try ReadOnlySQLite.withConnection(atPath: path, expectedContainmentDirectory: antigravityDirectory) { db in
            var enumToModel: [UInt64: String] = [:]
            var skippedRows = 0

            if try db.tableExists("gen_metadata") {
                try db.forEachRow("SELECT data FROM gen_metadata WHERE data IS NOT NULL") { row in
                    row.withBlobBytes(at: 0) { buffer in
                        guard !buffer.isEmpty else { return }
                        var pendingMappings: [(UInt64, String)] = []
                        do {
                            try ProtobufWireDecoder.decodeFields(buffer, depth: 0) { fieldNumber, value in
                                guard fieldNumber == 1 else { return }
                                var modelEnum: UInt64?
                                var rawModelID: String?
                                try ProtobufWireDecoder.decodeSubmessage(value, currentDepth: 0) { subField, subValue in
                                    switch subField {
                                    case 3:
                                        modelEnum = subValue.varintValue
                                    case 19:
                                        rawModelID = subValue.stringValue
                                    default:
                                        break
                                    }
                                }
                                if let modelEnum,
                                   let rawID = rawModelID?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !rawID.isEmpty {
                                    pendingMappings.append((modelEnum, TextSanitizer.sanitize(rawID)))
                                }
                            }
                            for (modelEnum, sanitizedID) in pendingMappings {
                                enumToModel[modelEnum] = sanitizedID
                            }
                        } catch {
                            skippedRows = SaturatingMath.addInt(skippedRows, 1)
                        }
                    }
                }
            }

            var dailyAccum: [String: [String: TokenAccum]] = [:]
            var undatedAccum: [String: TokenAccum] = [:]
            var countedResponseIDs = Set<String>()

            if try db.tableExists("steps") {
                try db.forEachRow("SELECT metadata FROM steps WHERE metadata IS NOT NULL") { row in
                    row.withBlobBytes(at: 0) { buffer in
                        guard !buffer.isEmpty else { return }
                        do {
                            var tsSeconds: Int64?
                            var tsNanos: Int64 = 0
                            var finishedSeconds: Int64?
                            var finishedNanos: Int64 = 0
                            var hasUsage = false
                            var modelEnum: UInt64 = 0
                            var hasNonCachedInput = false
                            var nonCachedInput: Int64 = 0
                            var output: Int64 = 0
                            var cacheRead: Int64 = 0
                            var cacheWrite: Int64 = 0
                            var thinking: Int64 = 0
                            var responseID: String?

                            try ProtobufWireDecoder.decodeFields(buffer, depth: 0) { fieldNumber, value in
                                switch fieldNumber {
                                case 1:
                                    (tsSeconds, tsNanos) = try decodeTimestampMessage(value)
                                case 7:
                                    (finishedSeconds, finishedNanos) = try decodeTimestampMessage(value)
                                case 9:
                                    guard case .lengthDelimited = value else {
                                        throw ProtobufWireError.unsupportedWireType(0)
                                    }
                                    hasUsage = true
                                    try ProtobufWireDecoder.decodeSubmessage(value, currentDepth: 0) { subField, subValue in
                                        switch subField {
                                        case 1:
                                            if let raw = subValue.varintValue {
                                                modelEnum = raw
                                            }
                                        case 2:
                                            if let raw = subValue.varintValue {
                                                hasNonCachedInput = true
                                                nonCachedInput = clampedTokenCount(raw)
                                            }
                                        case 3:
                                            if let raw = subValue.varintValue {
                                                output = clampedTokenCount(raw)
                                            }
                                        case 4:
                                            if let raw = subValue.varintValue {
                                                cacheWrite = clampedTokenCount(raw)
                                            }
                                        case 5:
                                            if let raw = subValue.varintValue {
                                                cacheRead = clampedTokenCount(raw)
                                            }
                                        case 9:
                                            if let raw = subValue.varintValue {
                                                thinking = clampedTokenCount(raw)
                                            }
                                        case 11:
                                            responseID = subValue.stringValue
                                        default:
                                            break
                                        }
                                    }
                                default:
                                    break
                                }
                            }

                            guard hasUsage, hasNonCachedInput else { return }
                            if let responseID, !responseID.isEmpty {
                                guard countedResponseIDs.insert(responseID).inserted else { return }
                            }

                            let rawModel = enumToModel[modelEnum] ?? "agy-model-\(modelEnum)"
                            let canonicalModel = ModelCanonicalizer.canonicalID(rawModel)
                            let stepTotalTokens = SaturatingMath.add(max(0, nonCachedInput), max(0, cacheRead), max(0, output))

                            let (stepTimedOutput, stepTimedDurationMs) = computeStepTiming(
                                createdSec: tsSeconds,
                                createdNanos: tsNanos,
                                finishedSec: finishedSeconds,
                                finishedNanos: finishedNanos,
                                outputTokens: output
                            )

                            if let tsSeconds, tsSeconds > 0 {
                                let clampedNanos = max(0, min(tsNanos, 999_999_999))
                                let date = Date(timeIntervalSince1970: Double(tsSeconds) + Double(clampedNanos) / 1_000_000_000.0)
                                let dayStr = TimestampNormalizer.dayString(from: date, timeZone: timeZone)

                                let stepCost: Double?
                                let stepUnpriced: Int64
                                let stepUnpricedCount: Int
                                if let price = ModelPriceCatalog.price(for: canonicalModel, onDay: dayStr) {
                                    let tokens = PricedTokenCounts(
                                        uncachedInput: nonCachedInput,
                                        cacheRead: cacheRead,
                                        cacheWrite: cacheWrite,
                                        output: output
                                    )
                                    stepCost = ModelPriceCatalog.cost(of: tokens, at: price, longContextAware: true)
                                    stepUnpriced = 0
                                    stepUnpricedCount = 0
                                } else {
                                    stepCost = nil
                                    stepUnpriced = stepTotalTokens
                                    stepUnpricedCount = 1
                                }

                                var modelsForDay = dailyAccum[dayStr] ?? [:]
                                var cur = modelsForDay[canonicalModel] ?? TokenAccum()
                                cur.add(
                                    nonCachedInput: nonCachedInput,
                                    output: output,
                                    cacheRead: cacheRead,
                                    cacheWrite: cacheWrite,
                                    thinking: thinking,
                                    timedOutputTokens: stepTimedOutput,
                                    timedDurationMs: stepTimedDurationMs,
                                    estimatedCostUsd: stepCost,
                                    unpricedTokens: stepUnpriced,
                                    unpricedSteps: stepUnpricedCount
                                )
                                modelsForDay[canonicalModel] = cur
                                dailyAccum[dayStr] = modelsForDay
                            } else {
                                var cur = undatedAccum[canonicalModel] ?? TokenAccum()
                                cur.add(
                                    nonCachedInput: nonCachedInput,
                                    output: output,
                                    cacheRead: cacheRead,
                                    cacheWrite: cacheWrite,
                                    thinking: thinking,
                                    timedOutputTokens: stepTimedOutput,
                                    timedDurationMs: stepTimedDurationMs,
                                    estimatedCostUsd: nil,
                                    unpricedTokens: stepTotalTokens,
                                    unpricedSteps: 1
                                )
                                undatedAccum[canonicalModel] = cur
                            }
                        } catch {
                            skippedRows = SaturatingMath.addInt(skippedRows, 1)
                        }
                    }
                }
            }

            let dailyBuckets = buildDayPoints(from: dailyAccum)
            let undatedModels = buildModelRows(from: undatedAccum)
            return SingleDatabaseParse(
                dailyBuckets: dailyBuckets,
                undatedModels: undatedModels,
                skippedStepRows: skippedRows
            )
        }
    }

    private static func aggregateEntries(
        _ entries: [AgyTokenFileCacheEntry],
        scannedDatabaseCount: Int,
        reusedCachedDatabaseCount: Int,
        failedDatabaseCount: Int,
        failedDirectoryCount: Int,
        reusedOnErrorDatabaseCount: Int,
        skippedStepRows: Int
    ) -> AgyTokenHistorySummary {
        var dailyAccum: [String: [String: TokenAccum]] = [:]
        var modelAccum: [String: TokenAccum] = [:]
        var totalAccum = TokenAccum()

        for entry in entries {
            for day in entry.dailyBuckets {
                var dayMap = dailyAccum[day.date] ?? [:]
                for row in day.models {
                    var dayModel = dayMap[row.model] ?? TokenAccum()
                    dayModel.add(
                        steps: row.steps,
                        nonCachedInput: row.nonCachedInputTokens,
                        output: row.outputTokens,
                        cacheRead: row.cacheReadTokens,
                        cacheWrite: row.cacheWriteTokens,
                        thinking: row.thinkingTokens,
                        timedOutputTokens: row.timedOutputTokens,
                        timedDurationMs: row.timedDurationMs,
                        estimatedCostUsd: row.estimatedCostUsd,
                        unpricedTokens: row.unpricedTokens,
                        unpricedSteps: row.unpricedSteps
                    )
                    dayMap[row.model] = dayModel

                    var allModel = modelAccum[row.model] ?? TokenAccum()
                    allModel.add(
                        steps: row.steps,
                        nonCachedInput: row.nonCachedInputTokens,
                        output: row.outputTokens,
                        cacheRead: row.cacheReadTokens,
                        cacheWrite: row.cacheWriteTokens,
                        thinking: row.thinkingTokens,
                        timedOutputTokens: row.timedOutputTokens,
                        timedDurationMs: row.timedDurationMs,
                        estimatedCostUsd: row.estimatedCostUsd,
                        unpricedTokens: row.unpricedTokens,
                        unpricedSteps: row.unpricedSteps
                    )
                    modelAccum[row.model] = allModel

                    totalAccum.add(
                        steps: row.steps,
                        nonCachedInput: row.nonCachedInputTokens,
                        output: row.outputTokens,
                        cacheRead: row.cacheReadTokens,
                        cacheWrite: row.cacheWriteTokens,
                        thinking: row.thinkingTokens,
                        timedOutputTokens: row.timedOutputTokens,
                        timedDurationMs: row.timedDurationMs,
                        estimatedCostUsd: row.estimatedCostUsd,
                        unpricedTokens: row.unpricedTokens,
                        unpricedSteps: row.unpricedSteps
                    )
                }
                dailyAccum[day.date] = dayMap
            }

            for row in entry.undatedModels {
                var allModel = modelAccum[row.model] ?? TokenAccum()
                allModel.add(
                    steps: row.steps,
                    nonCachedInput: row.nonCachedInputTokens,
                    output: row.outputTokens,
                    cacheRead: row.cacheReadTokens,
                    cacheWrite: row.cacheWriteTokens,
                    thinking: row.thinkingTokens,
                    timedOutputTokens: row.timedOutputTokens,
                    timedDurationMs: row.timedDurationMs,
                    estimatedCostUsd: row.estimatedCostUsd,
                    unpricedTokens: row.unpricedTokens,
                    unpricedSteps: row.unpricedSteps
                )
                modelAccum[row.model] = allModel

                totalAccum.add(
                    steps: row.steps,
                    nonCachedInput: row.nonCachedInputTokens,
                    output: row.outputTokens,
                    cacheRead: row.cacheReadTokens,
                    cacheWrite: row.cacheWriteTokens,
                    thinking: row.thinkingTokens,
                    timedOutputTokens: row.timedOutputTokens,
                    timedDurationMs: row.timedDurationMs,
                    estimatedCostUsd: row.estimatedCostUsd,
                    unpricedTokens: row.unpricedTokens,
                    unpricedSteps: row.unpricedSteps
                )
            }
        }

        let dailyByDate = buildDayPoints(from: dailyAccum)
        let models = buildModelRows(from: modelAccum)
        let span: DateSpan?
        if let first = dailyByDate.first?.date, let last = dailyByDate.last?.date {
            span = DateSpan(start: first, end: last)
        } else {
            span = nil
        }

        let totals = AgyTokenTotals(
            steps: totalAccum.steps,
            nonCachedInputTokens: totalAccum.nonCachedInput,
            outputTokens: totalAccum.output,
            cacheReadTokens: totalAccum.cacheRead,
            cacheWriteTokens: totalAccum.cacheWrite,
            thinkingTokens: totalAccum.thinking,
            timedOutputTokens: totalAccum.timedOutputTokens,
            timedDurationMs: totalAccum.timedDurationMs,
            estimatedCostUsd: totalAccum.estimatedCostUsd,
            unpricedTokens: totalAccum.unpricedTokens,
            unpricedSteps: totalAccum.unpricedSteps
        )

        return AgyTokenHistorySummary(
            totals: totals,
            span: span,
            scannedDatabaseCount: scannedDatabaseCount,
            reusedCachedDatabaseCount: reusedCachedDatabaseCount,
            failedDatabaseCount: failedDatabaseCount,
            failedDirectoryCount: failedDirectoryCount,
            reusedOnErrorDatabaseCount: reusedOnErrorDatabaseCount,
            skippedStepRows: skippedStepRows,
            models: models,
            dailyByDate: dailyByDate
        )
    }

    private static func buildDayPoints(from dailyAccum: [String: [String: TokenAccum]]) -> [AgyTokenDayPoint] {
        dailyAccum.keys.sorted().map { date in
            let modelsMap = dailyAccum[date] ?? [:]
            let modelRows = buildModelRows(from: modelsMap)
            var dayAccum = TokenAccum()
            for row in modelRows {
                dayAccum.add(
                    steps: row.steps,
                    nonCachedInput: row.nonCachedInputTokens,
                    output: row.outputTokens,
                    cacheRead: row.cacheReadTokens,
                    cacheWrite: row.cacheWriteTokens,
                    thinking: row.thinkingTokens,
                    timedOutputTokens: row.timedOutputTokens,
                    timedDurationMs: row.timedDurationMs,
                    estimatedCostUsd: row.estimatedCostUsd,
                    unpricedTokens: row.unpricedTokens,
                    unpricedSteps: row.unpricedSteps
                )
            }
            return AgyTokenDayPoint(
                date: date,
                steps: dayAccum.steps,
                nonCachedInputTokens: dayAccum.nonCachedInput,
                outputTokens: dayAccum.output,
                cacheReadTokens: dayAccum.cacheRead,
                cacheWriteTokens: dayAccum.cacheWrite,
                thinkingTokens: dayAccum.thinking,
                timedOutputTokens: dayAccum.timedOutputTokens,
                timedDurationMs: dayAccum.timedDurationMs,
                estimatedCostUsd: dayAccum.estimatedCostUsd,
                unpricedTokens: dayAccum.unpricedTokens,
                unpricedSteps: dayAccum.unpricedSteps,
                models: modelRows
            )
        }
    }

    private static func buildModelRows(from map: [String: TokenAccum]) -> [AgyTokenModelRow] {
        map.map { model, accum in
            AgyTokenModelRow(
                model: model,
                steps: accum.steps,
                nonCachedInputTokens: accum.nonCachedInput,
                outputTokens: accum.output,
                cacheReadTokens: accum.cacheRead,
                cacheWriteTokens: accum.cacheWrite,
                thinkingTokens: accum.thinking,
                timedOutputTokens: accum.timedOutputTokens,
                timedDurationMs: accum.timedDurationMs,
                estimatedCostUsd: accum.estimatedCostUsd,
                unpricedTokens: accum.unpricedTokens,
                unpricedSteps: accum.unpricedSteps
            )
        }
        .sorted { lhs, rhs in
            if lhs.totalTokens != rhs.totalTokens {
                return lhs.totalTokens > rhs.totalTokens
            }
            if lhs.steps != rhs.steps {
                return lhs.steps > rhs.steps
            }
            return lhs.model < rhs.model
        }
    }

    private static func makeFingerprint(
        atPath path: String,
        rootIndex: Int,
        fileHash: String
    ) -> (fingerprint: AgyTokenDBFingerprint?, wasMissing: Bool, error: SourceError?) {
        var st = stat()
        if lstat(path, &st) != 0 {
            let err = errno
            let missing = (err == ENOENT)
            return (nil, missing, missing ? .fileMissing : .databaseOpenFailed(summary: "lstat failed (\(err))"))
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            return (nil, false, .databaseOpenFailed(summary: "symlink or non-regular file rejected"))
        }

        var walSt = stat()
        let walPath = path + "-wal"
        let walLstatRC = lstat(walPath, &walSt)
        if walLstatRC == 0 {
            guard (walSt.st_mode & S_IFMT) == S_IFREG else {
                return (nil, false, .databaseOpenFailed(summary: "symlink wal rejected"))
            }
        } else {
            let err = errno
            if err != ENOENT {
                return (nil, false, .databaseOpenFailed(summary: "wal lstat failed (\(err))"))
            }
        }
        let walExists = (walLstatRC == 0)

        let fp = AgyTokenDBFingerprint(
            rootIndex: rootIndex,
            fileHash: fileHash,
            fileSize: Int64(st.st_size),
            mtimeSec: Int64(st.st_mtimespec.tv_sec),
            mtimeNsec: Int64(st.st_mtimespec.tv_nsec),
            walSize: walExists ? Int64(walSt.st_size) : nil,
            walMtimeSec: walExists ? Int64(walSt.st_mtimespec.tv_sec) : nil,
            walMtimeNsec: walExists ? Int64(walSt.st_mtimespec.tv_nsec) : nil
        )
        return (fp, false, nil)
    }

    private static func validateDirectory(atPath dir: String) -> DirectoryCheckResult {
        guard !dir.isEmpty else {
            return DirectoryCheckResult(exists: false, canonicalPath: nil, error: nil)
        }
        let configured = (dir.count > 1 && dir.hasSuffix("/")) ? String(dir.dropLast()) : dir

        var st = stat()
        if lstat(configured, &st) != 0 {
            let err = errno
            if err == ENOENT {
                return DirectoryCheckResult(exists: false, canonicalPath: nil, error: nil)
            }
            return DirectoryCheckResult(
                exists: true,
                canonicalPath: nil,
                error: .databaseOpenFailed(summary: "dir lstat failed (\(err))")
            )
        }
        let kind = st.st_mode & S_IFMT
        if kind == S_IFLNK || kind != S_IFDIR {
            return DirectoryCheckResult(exists: false, canonicalPath: nil, error: nil)
        }

        let (canonicalOpt, realpathErr) = resolveRealPathWithErrno(configured)
        guard let canonical = canonicalOpt else {
            if realpathErr == ENOENT {
                return DirectoryCheckResult(exists: false, canonicalPath: nil, error: nil)
            }
            return DirectoryCheckResult(
                exists: true,
                canonicalPath: nil,
                error: .databaseOpenFailed(summary: "dir realpath failed (\(realpathErr))")
            )
        }

        guard canonical == configured else {
            return DirectoryCheckResult(exists: false, canonicalPath: nil, error: nil)
        }

        var canonSt = stat()
        if lstat(canonical, &canonSt) != 0 {
            let err = errno
            if err == ENOENT {
                return DirectoryCheckResult(exists: false, canonicalPath: nil, error: nil)
            }
            return DirectoryCheckResult(
                exists: true,
                canonicalPath: nil,
                error: .databaseOpenFailed(summary: "dir canonical lstat failed (\(err))")
            )
        }
        guard (canonSt.st_mode & S_IFMT) == S_IFDIR else {
            return DirectoryCheckResult(exists: false, canonicalPath: nil, error: nil)
        }
        return DirectoryCheckResult(exists: true, canonicalPath: canonical, error: nil)
    }

    private static func validateDatabaseFile(atPath path: String, withinCanonicalRoot canonicalRoot: String) -> DatabaseFileValidation {
        var st = stat()
        if lstat(path, &st) != 0 {
            let err = errno
            if err == ENOENT {
                return .missing
            }
            return .unobservable(.databaseOpenFailed(summary: "lstat failed (\(err))"))
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            return .policyRejected
        }

        let (resolvedOpt, realpathErr) = resolveRealPathWithErrno(path)
        guard let resolved = resolvedOpt else {
            if realpathErr == ENOENT {
                return .missing
            }
            return .unobservable(.databaseOpenFailed(summary: "realpath failed (\(realpathErr))"))
        }

        let cleanRoot = canonicalRoot.count > 1 && canonicalRoot.hasSuffix("/")
            ? String(canonicalRoot.dropLast())
            : canonicalRoot
        let requiredPrefix = cleanRoot == "/" ? "/" : cleanRoot + "/"
        guard resolved.hasPrefix(requiredPrefix),
              (resolved as NSString).deletingLastPathComponent == cleanRoot,
              (resolved as NSString).lastPathComponent == (path as NSString).lastPathComponent else {
            return .policyRejected
        }

        for suffix in ["-wal", "-shm"] {
            var sidecarSt = stat()
            if lstat(resolved + suffix, &sidecarSt) == 0 {
                if (sidecarSt.st_mode & S_IFMT) == S_IFLNK {
                    return .policyRejected
                }
            } else {
                let err = errno
                if err != ENOENT {
                    return .unobservable(.databaseOpenFailed(summary: "sidecar lstat failed (\(err))"))
                }
            }
        }
        return .safe(realPath: resolved)
    }

    private static func resolveRealPathWithErrno(_ path: String) -> (path: String?, err: Int32) {
        errno = 0
        guard let ptr = realpath(path, nil) else {
            return (nil, errno)
        }
        defer { free(ptr) }
        return (String(cString: ptr), 0)
    }

    private static func listDirectoryEntries(atPath path: String) -> (names: [String]?, isMissing: Bool, error: SourceError?) {
        errno = 0
        guard let dirPtr = opendir(path) else {
            let err = errno
            if err == ENOENT {
                return (nil, true, nil)
            }
            return (nil, false, .databaseOpenFailed(summary: "opendir failed (\(err))"))
        }
        defer { closedir(dirPtr) }

        var names: [String] = []
        while true {
            errno = 0
            guard let entryPtr = readdir(dirPtr) else {
                let err = errno
                if err == 0 {
                    return (names, false, nil)
                }
                if err == ENOENT {
                    return (nil, true, nil)
                }
                return (nil, false, .databaseOpenFailed(summary: "readdir failed (\(err))"))
            }
            let name = withUnsafePointer(to: entryPtr.pointee.d_name) { ptr in
                ptr.withMemoryRebound(
                    to: CChar.self,
                    capacity: MemoryLayout.size(ofValue: entryPtr.pointee.d_name)
                ) { cStr in
                    String(cString: cStr)
                }
            }
            if name != ".", name != ".." {
                names.append(name)
            }
        }
    }

    private static func isSafeSingleFilenameComponent(_ name: String) -> Bool {
        guard !name.isEmpty,
              name != ".",
              name != "..",
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains("\0") else {
            return false
        }
        return (name as NSString).lastPathComponent == name
    }

    private static func sha256HexPrefix(_ input: String, length: Int) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(length))
    }

    private static func clampedTokenCount(_ raw: UInt64) -> Int64 {
        raw <= UInt64(Int64.max) ? Int64(raw) : Int64.max
    }

    private static func decodeTimestampMessage(_ value: ProtobufWireValue) throws -> (seconds: Int64?, nanos: Int64) {
        var seconds: Int64?
        var nanos: Int64 = 0
        try ProtobufWireDecoder.decodeSubmessage(value, currentDepth: 0) { subField, subValue in
            switch subField {
            case 1:
                if let raw = subValue.varintValue {
                    seconds = Int64(bitPattern: raw)
                }
            case 2:
                if let raw = subValue.varintValue {
                    nanos = Int64(bitPattern: raw)
                }
            default:
                break
            }
        }
        return (seconds, nanos)
    }

    private static func computeStepTiming(
        createdSec: Int64?,
        createdNanos: Int64,
        finishedSec: Int64?,
        finishedNanos: Int64,
        outputTokens: Int64
    ) -> (timedOutput: Int64, timedDurationMs: Int64) {
        guard outputTokens > 0,
              let createdSec, createdSec > 0,
              let finishedSec, finishedSec > 0,
              finishedSec >= createdSec,
              (0...999_999_999).contains(createdNanos),
              (0...999_999_999).contains(finishedNanos) else {
            return (0, 0)
        }
        let secDiff = finishedSec - createdSec
        guard secDiff <= 1_801 else {
            return (0, 0)
        }
        let totalNanos = secDiff * 1_000_000_000 + (finishedNanos - createdNanos)
        guard totalNanos >= 50_000_000, totalNanos <= 1_800_000_000_000 else {
            return (0, 0)
        }
        let durationMs = (totalNanos + 500_000) / 1_000_000
        return (outputTokens, durationMs)
    }
}
