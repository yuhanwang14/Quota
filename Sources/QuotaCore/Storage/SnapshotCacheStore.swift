import Darwin
import Foundation
import os

public struct SnapshotCacheStore: Sendable {
    public let fileURL: URL
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches", isDirectory: true)
            self.fileURL = cachesDir
                .appendingPathComponent("com.yuhanwang.quota", isDirectory: true)
                .appendingPathComponent("snapshot.json", isDirectory: false)
        }
    }

    private struct VersionHeader: Decodable {
        let schemaVersion: Int
        let historyGeneration: UUID?
    }

    private struct Manifest: Codable, Sendable {
        let schemaVersion: Int
        let historyGeneration: UUID
        let savedAt: Date
        let ocxAccounts: SourceFetchState<[QuotaAccount]>
        let agyAccounts: SourceFetchState<[QuotaAccount]>
        let agyExtraAccounts: [String: SourceFetchState<[QuotaAccount]>]
    }

    private struct HistoryFile: Codable {
        let generation: UUID
        let snapshot: AppSnapshotCache
    }

    private struct Committed: Sendable {
        let manifest: Manifest
        let history: AppSnapshotCache
        let manifestIdentity: FileIdentity
        let historyIdentity: FileIdentity
    }

    private struct State: Sendable {
        var committed: Committed?
        var historyEncodeCount = 0
    }

    var historyEncodeCount: Int {
        state.withLock { $0.historyEncodeCount }
    }

    private struct FileIdentity: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let mtimeSec: Int
        let mtimeNsec: Int

        init?(_ url: URL) {
            var info = stat()
            guard lstat(url.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            mtimeSec = info.st_mtimespec.tv_sec
            mtimeNsec = info.st_mtimespec.tv_nsec
        }
    }

    private struct LegacySanitizedSnapshot: Decodable {
        let schemaVersion: Int
        let savedAt: Date
        let ocxAccounts: SourceFetchState<[QuotaAccount]>
        let agyAccounts: SourceFetchState<[QuotaAccount]>
        let ocxUsageToday: SourceFetchState<UsageReport>
        let ocxUsage7d: SourceFetchState<UsageReport>?
        let ocxUsage30d: SourceFetchState<UsageReport>?
        let ocxUsageAll: SourceFetchState<UsageReport>?
        let codexHistory: SourceFetchState<CodexLegacySummary>?
        let claudeHistory: SourceFetchState<ClaudeArchiveSummary>?
        let agyHistory: SourceFetchState<AntigravityArchiveSummary>?
        let cursorHistory: SourceFetchState<CursorLocalSummary>?
        let historyFileStamps: [String: HistoryFileStamp]?
    }

    public func load() -> AppSnapshotCache? {
        try? withCacheLock { state -> AppSnapshotCache? in
            state.committed = nil
            guard FileIdentity(fileURL) != nil else {
                if !FileManager.default.fileExists(atPath: fileURL.path) {
                    removeOldHistory(keeping: nil)
                }
                return nil
            }
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let header = try decoder.decode(VersionHeader.self, from: data)
            guard (2...AppSnapshotCache.currentSchemaVersion).contains(header.schemaVersion) else { return nil }
            removeOldHistory(keeping: header.historyGeneration)
            switch header.schemaVersion {
            case AppSnapshotCache.currentSchemaVersion:
                let decoded: AppSnapshotCache
                let manifest: Manifest?
                if let generation = header.historyGeneration {
                    manifest = try decoder.decode(Manifest.self, from: data)
                    let url = historyURL(generation)
                    guard FileIdentity(url) != nil else { return nil }
                    let history = try decoder.decode(HistoryFile.self, from: Data(contentsOf: url))
                    guard history.generation == generation else { return nil }
                    decoded = history.snapshot
                } else {
                    manifest = nil
                    decoded = try decoder.decode(AppSnapshotCache.self, from: data)
                }
                guard decoded.schemaVersion == AppSnapshotCache.currentSchemaVersion else {
                    return nil
                }
                let agyPriceChanged = decoded.agyTokenPriceCatalogVersion != ModelPriceCatalog.version
                let agyReaderChanged = Self.shouldInvalidateAgyCache(decoded)
                let codexPriceChanged = decoded.codexRolloutPriceCatalogVersion != ModelPriceCatalog.version
                let codexReaderChanged = Self.shouldInvalidateCodexRolloutCache(decoded)
                let ocxPriceChanged = decoded.ocxPriceCatalogVersion != ModelPriceCatalog.version
                let ocxAlgorithmChanged = decoded.ocxDerivedCostVersion != OcxUsageMapper.derivedCostAlgorithmVersion
                let claudePriceChanged = decoded.claudePriceCatalogVersion != ModelPriceCatalog.version
                let claudeAlgorithmChanged = decoded.claudeAllocationVersion != ClaudeHistoryReader.allocationAlgorithmVersion
                let missingClaudeRawAllocations = decoded.claudeHistory.value.map {
                    ($0.rawModelAllocations == nil || $0.rawModelAllocations?.isEmpty == true) && !$0.models.isEmpty
                } ?? false
                let anyPriceChanged = agyPriceChanged || codexPriceChanged || ocxPriceChanged || claudePriceChanged
                let ocxReapplyPricing = anyPriceChanged || ocxAlgorithmChanged
                let ocxClearFetchedAt = decoded.ocxDerivedCostVersion == 0
                let claudeClearFetchedAt = claudeAlgorithmChanged || missingClaudeRawAllocations
                let claudeReapplyPricing = anyPriceChanged || claudeClearFetchedAt

                let migratedToday = migratingUsageState(decoded.ocxUsageToday, forceAll: false, reapplyPricing: ocxReapplyPricing, clearFetchedAt: ocxClearFetchedAt)
                let migrated7d = migratingUsageState(decoded.ocxUsage7d, forceAll: false, reapplyPricing: ocxReapplyPricing, clearFetchedAt: ocxClearFetchedAt)
                let migrated30d = migratingUsageState(decoded.ocxUsage30d, forceAll: false, reapplyPricing: ocxReapplyPricing, clearFetchedAt: ocxClearFetchedAt)
                let migratedAll = migratingUsageState(decoded.ocxUsageAll, forceAll: false, reapplyPricing: ocxReapplyPricing, clearFetchedAt: ocxClearFetchedAt)
                let sanitizedOcxAccounts = (manifest?.ocxAccounts ?? decoded.ocxAccounts).mapValue { $0.map { $0.sanitized() } }
                let sanitizedAgyAccounts = (manifest?.agyAccounts ?? decoded.agyAccounts).mapValue { $0.map { $0.sanitized() } }
                let sanitizedAgyExtraAccounts = (manifest?.agyExtraAccounts ?? decoded.agyExtraAccounts)
                    .filter { AgyAccountDiscovery.isValidAccountName($0.key) }
                    .mapValues { $0.mapValue { $0.map { $0.sanitized() } } }
                let sanitizedCodex = decoded.codexHistory.mapValue { $0.sanitized() }
                let sanitizedClaude = claudeReapplyPricing
                    ? migratingClaudeState(decoded.claudeHistory, clearFetchedAt: claudeClearFetchedAt).mapValue { $0.sanitized() }
                    : decoded.claudeHistory.mapValue { $0.sanitized() }
                let sanitizedAgy = decoded.agyHistory.mapValue { $0.sanitized() }
                let sanitizedCursor = decoded.cursorHistory.mapValue { $0 }

                var updatedStamps = decoded.historyFileStamps.mapValues { $0.sanitized() }
                if claudeClearFetchedAt {
                    updatedStamps.removeValue(forKey: "claudeHistory")
                }

                let invalidateAgy = agyReaderChanged || agyPriceChanged
                let invalidateCodexRollout = codexReaderChanged
                let codexCacheTimeZone = decoded.codexRolloutTimeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
                let migratedCodexTokenHistory: SourceFetchState<CodexRolloutHistorySummary>
                if invalidateCodexRollout {
                    migratedCodexTokenHistory = SourceFetchState(staleAfterSeconds: 1800)
                } else if codexPriceChanged {
                    migratedCodexTokenHistory = decoded.codexTokenHistory.mapValue { summary in
                        let sanitized = summary.sanitized()
                        return sanitized.events != nil
                            ? sanitized.reaggregating(cutoffDate: sanitized.cutoffDate, timeZone: codexCacheTimeZone)
                            : sanitized
                    }
                } else {
                    migratedCodexTokenHistory = decoded.codexTokenHistory.mapValue { $0.sanitized() }
                }

                let resolvedCodexTimeZoneIdentifier: String? = invalidateCodexRollout
                    ? nil
                    : (decoded.codexRolloutTimeZoneIdentifier ?? ((codexPriceChanged && decoded.codexTokenHistory.value?.events != nil) ? codexCacheTimeZone.identifier : nil))

                let migrated = AppSnapshotCache(
                    schemaVersion: AppSnapshotCache.currentSchemaVersion,
                    savedAt: manifest?.savedAt ?? decoded.savedAt,
                    ocxAccounts: sanitizedOcxAccounts,
                    agyAccounts: sanitizedAgyAccounts,
                    agyExtraAccounts: sanitizedAgyExtraAccounts,
                    ocxUsageToday: migratedToday,
                    ocxUsage7d: migrated7d,
                    ocxUsage30d: migrated30d,
                    ocxUsageAll: migratedAll,
                    codexHistory: sanitizedCodex,
                    codexTokenHistory: migratedCodexTokenHistory,
                    claudeHistory: sanitizedClaude,
                    agyHistory: sanitizedAgy,
                    agyTokenHistory: invalidateAgy
                        ? SourceFetchState(staleAfterSeconds: 600)
                        : decoded.agyTokenHistory.mapValue { $0.sanitized() },
                    cursorHistory: sanitizedCursor,
                    historyFileStamps: updatedStamps,
                    codexRolloutFileCache: invalidateCodexRollout
                        ? [:]
                        : decoded.codexRolloutFileCache.mapValues { $0.sanitized() },
                    codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
                    codexRolloutCutoffDate: decoded.codexRolloutCutoffDate,
                    codexRolloutTimeZoneIdentifier: resolvedCodexTimeZoneIdentifier,
                    codexRolloutPriceCatalogVersion: ModelPriceCatalog.version,
                    agyTokenFileCache: invalidateAgy
                        ? [:]
                        : decoded.agyTokenFileCache.mapValues { $0.sanitized() },
                    agyTokenReaderVersion: AgyTokenHistoryReader.currentReaderVersion,
                    agyTokenTimeZoneIdentifier: invalidateAgy ? nil : decoded.agyTokenTimeZoneIdentifier,
                    agyTokenPriceCatalogVersion: ModelPriceCatalog.version,
                    ocxDerivedCostVersion: OcxUsageMapper.derivedCostAlgorithmVersion,
                    ocxPriceCatalogVersion: ModelPriceCatalog.version,
                    claudeAllocationVersion: ClaudeHistoryReader.allocationAlgorithmVersion,
                    claudePriceCatalogVersion: ModelPriceCatalog.version
                )
                if let manifest {
                    let history = Self.historyOnly(migrated)
                    if history == decoded {
                        state.committed = committed(manifest: manifest, history: history)
                    }
                }
                return migrated

            case 8:
                let decoded = try decoder.decode(AppSnapshotCache.self, from: data)
                let priceChanged = decoded.agyTokenPriceCatalogVersion != ModelPriceCatalog.version
                let agyReaderChanged = Self.shouldInvalidateAgyCache(decoded)
                let invalidateAgy = agyReaderChanged || priceChanged
                var stamps = decoded.historyFileStamps.mapValues { $0.sanitized() }
                stamps.removeValue(forKey: "claudeHistory")

                return AppSnapshotCache(
                    schemaVersion: AppSnapshotCache.currentSchemaVersion,
                    savedAt: decoded.savedAt,
                    ocxAccounts: decoded.ocxAccounts.mapValue { accounts in accounts.map { $0.sanitized() } },
                    agyAccounts: decoded.agyAccounts.mapValue { accounts in accounts.map { $0.sanitized() } },
                    ocxUsageToday: migratingUsageState(decoded.ocxUsageToday, forceAll: false, reapplyPricing: true, clearFetchedAt: true),
                    ocxUsage7d: migratingUsageState(decoded.ocxUsage7d, forceAll: false, reapplyPricing: true, clearFetchedAt: true),
                    ocxUsage30d: migratingUsageState(decoded.ocxUsage30d, forceAll: false, reapplyPricing: true, clearFetchedAt: true),
                    ocxUsageAll: migratingUsageState(decoded.ocxUsageAll, forceAll: false, reapplyPricing: true, clearFetchedAt: true),
                    codexHistory: decoded.codexHistory.mapValue { $0.sanitized() },
                    codexTokenHistory: SourceFetchState(staleAfterSeconds: 1800),
                    claudeHistory: migratingClaudeState(decoded.claudeHistory, clearFetchedAt: true).mapValue { $0.sanitized() },
                    agyHistory: decoded.agyHistory.mapValue { $0.sanitized() },
                    agyTokenHistory: invalidateAgy
                        ? SourceFetchState(staleAfterSeconds: 600)
                        : decoded.agyTokenHistory.mapValue { $0.sanitized() },
                    cursorHistory: decoded.cursorHistory.mapValue { $0 },
                    historyFileStamps: stamps,
                    codexRolloutFileCache: [:],
                    codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
                    codexRolloutCutoffDate: nil,
                    codexRolloutTimeZoneIdentifier: nil,
                    codexRolloutPriceCatalogVersion: ModelPriceCatalog.version,
                    agyTokenFileCache: invalidateAgy
                        ? [:]
                        : decoded.agyTokenFileCache.mapValues { $0.sanitized() },
                    agyTokenReaderVersion: AgyTokenHistoryReader.currentReaderVersion,
                    agyTokenTimeZoneIdentifier: invalidateAgy ? nil : decoded.agyTokenTimeZoneIdentifier,
                    agyTokenPriceCatalogVersion: ModelPriceCatalog.version
                )

            case 7:
                let decoded = try decoder.decode(AppSnapshotCache.self, from: data)
                let priceChanged = decoded.agyTokenPriceCatalogVersion != ModelPriceCatalog.version
                let readerChanged = Self.shouldInvalidateAgyCache(decoded)
                var stamps = decoded.historyFileStamps.mapValues { $0.sanitized() }
                stamps.removeValue(forKey: "claudeHistory")
                let sanitizedClaude = migratingClaudeState(decoded.claudeHistory, clearFetchedAt: true).mapValue { $0.sanitized() }
                return AppSnapshotCache(
                    schemaVersion: AppSnapshotCache.currentSchemaVersion,
                    savedAt: decoded.savedAt,
                    ocxAccounts: decoded.ocxAccounts.mapValue { accounts in accounts.map { $0.sanitized() } },
                    agyAccounts: decoded.agyAccounts.mapValue { accounts in accounts.map { $0.sanitized() } },
                    ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
                    ocxUsage7d: SourceFetchState(staleAfterSeconds: 600),
                    ocxUsage30d: SourceFetchState(staleAfterSeconds: 600),
                    ocxUsageAll: SourceFetchState(staleAfterSeconds: 1200),
                    codexHistory: decoded.codexHistory.mapValue { $0.sanitized() },
                    codexTokenHistory: SourceFetchState(staleAfterSeconds: 1800),
                    claudeHistory: sanitizedClaude,
                    agyHistory: decoded.agyHistory.mapValue { $0.sanitized() },
                    agyTokenHistory: (readerChanged || priceChanged)
                        ? SourceFetchState(staleAfterSeconds: 600)
                        : decoded.agyTokenHistory.mapValue { $0.sanitized() },
                    cursorHistory: decoded.cursorHistory.mapValue { $0 },
                    historyFileStamps: stamps,
                    codexRolloutFileCache: [:],
                    codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
                    codexRolloutCutoffDate: nil,
                    codexRolloutTimeZoneIdentifier: nil,
                    codexRolloutPriceCatalogVersion: ModelPriceCatalog.version,
                    agyTokenFileCache: (readerChanged || priceChanged)
                        ? [:]
                        : decoded.agyTokenFileCache.mapValues { $0.sanitized() },
                    agyTokenReaderVersion: AgyTokenHistoryReader.currentReaderVersion,
                    agyTokenTimeZoneIdentifier: (readerChanged || priceChanged) ? nil : decoded.agyTokenTimeZoneIdentifier,
                    agyTokenPriceCatalogVersion: ModelPriceCatalog.version
                )

            case 2, 3, 4, 5, 6:
                let legacy = try decoder.decode(LegacySanitizedSnapshot.self, from: data)
                let forceRowIDs = header.schemaVersion <= 4
                let needsOcxFieldRefresh = header.schemaVersion <= 6
                var stamps = (legacy.historyFileStamps ?? [:]).mapValues { $0.sanitized() }
                stamps.removeValue(forKey: "claudeHistory")
                return AppSnapshotCache(
                    schemaVersion: AppSnapshotCache.currentSchemaVersion,
                    savedAt: legacy.savedAt,
                    ocxAccounts: legacy.ocxAccounts.mapValue { accounts in accounts.map { $0.sanitized() } },
                    agyAccounts: legacy.agyAccounts.mapValue { accounts in accounts.map { $0.sanitized() } },
                    ocxUsageToday: migratingUsageState(legacy.ocxUsageToday, forceAll: forceRowIDs, reapplyPricing: true, clearFetchedAt: needsOcxFieldRefresh, restoreLegacyNative: true),
                    ocxUsage7d: migratingUsageState(legacy.ocxUsage7d ?? SourceFetchState(staleAfterSeconds: 600), forceAll: forceRowIDs, reapplyPricing: true, clearFetchedAt: needsOcxFieldRefresh, restoreLegacyNative: true),
                    ocxUsage30d: migratingUsageState(legacy.ocxUsage30d ?? SourceFetchState(staleAfterSeconds: 600), forceAll: forceRowIDs, reapplyPricing: true, clearFetchedAt: needsOcxFieldRefresh, restoreLegacyNative: true),
                    ocxUsageAll: migratingUsageState(legacy.ocxUsageAll ?? SourceFetchState(staleAfterSeconds: 1200), forceAll: forceRowIDs, reapplyPricing: true, clearFetchedAt: needsOcxFieldRefresh, restoreLegacyNative: true),
                    codexHistory: (legacy.codexHistory ?? SourceFetchState(staleAfterSeconds: 1800)).mapValue { $0.sanitized() },
                    codexTokenHistory: SourceFetchState(staleAfterSeconds: 1800),
                    claudeHistory: migratingClaudeState(legacy.claudeHistory ?? SourceFetchState(staleAfterSeconds: 1800), clearFetchedAt: true).mapValue { $0.sanitized() },
                    agyHistory: (legacy.agyHistory ?? SourceFetchState(staleAfterSeconds: 1800)).mapValue { $0.sanitized() },
                    agyTokenHistory: SourceFetchState(staleAfterSeconds: 600),
                    cursorHistory: (legacy.cursorHistory ?? SourceFetchState(staleAfterSeconds: 1800)).mapValue { $0 },
                    historyFileStamps: stamps,
                    codexRolloutFileCache: [:],
                    codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
                    codexRolloutCutoffDate: nil,
                    codexRolloutTimeZoneIdentifier: nil,
                    codexRolloutPriceCatalogVersion: ModelPriceCatalog.version,
                    agyTokenFileCache: [:],
                    agyTokenReaderVersion: AgyTokenHistoryReader.currentReaderVersion,
                    agyTokenTimeZoneIdentifier: nil,
                    agyTokenPriceCatalogVersion: ModelPriceCatalog.version
                )

            default:
                return nil
            }
        }
    }

    private func migratingUsageState(
        _ state: SourceFetchState<UsageReport>,
        forceAll: Bool,
        reapplyPricing: Bool,
        clearFetchedAt: Bool = false,
        restoreLegacyNative: Bool = false
    ) -> SourceFetchState<UsageReport> {
        var copy = state.mapValue { report in
            let sanitized = report.sanitized()
            let withIDs = sanitized.recomputingRowIDs(forceAll: forceAll)
            let normalized = restoreLegacyNative ? withIDs.migratingLegacyNativeCosts() : withIDs
            guard reapplyPricing else { return normalized }
            return OcxUsageMapper.applyingPricing(to: normalized, exchangeRates: ExchangeRateStore.cached())
        }
        if clearFetchedAt {
            copy.fetchedAt = nil
        }
        return copy
    }

    private func migratingClaudeState(
        _ state: SourceFetchState<ClaudeArchiveSummary>,
        clearFetchedAt: Bool = false
    ) -> SourceFetchState<ClaudeArchiveSummary> {
        var copy = state
        if let summary = state.value {
            copy.value = ClaudeHistoryReader.applyingPricing(to: summary)
        }
        if clearFetchedAt {
            copy.fetchedAt = nil
        }
        return copy
    }

    private static func shouldInvalidateAgyCache(_ decoded: AppSnapshotCache) -> Bool {
        if decoded.agyTokenReaderVersion != AgyTokenHistoryReader.currentReaderVersion {
            return true
        }
        return decoded.agyTokenFileCache.values.contains { entry in
            entry.readerVersion != AgyTokenHistoryReader.currentReaderVersion
                || entry.priceCatalogVersion != ModelPriceCatalog.version
        }
    }

    private static func shouldInvalidateCodexRolloutCache(_ decoded: AppSnapshotCache) -> Bool {
        if decoded.codexRolloutReaderVersion != CodexRolloutReader.currentReaderVersion {
            return true
        }
        return decoded.codexRolloutFileCache.values.contains { entry in
            entry.readerVersion != CodexRolloutReader.currentReaderVersion
                || !entry.fingerprint.hasFileIdentity
                || entry.events.contains { $0.timestamp == nil }
        }
    }

    private static func historyOnly(_ snapshot: AppSnapshotCache) -> AppSnapshotCache {
        AppSnapshotCache(
            schemaVersion: snapshot.schemaVersion,
            savedAt: Date(timeIntervalSince1970: 0),
            ocxAccounts: SourceFetchState(),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: snapshot.ocxUsageToday.forStorage,
            ocxUsage7d: snapshot.ocxUsage7d.forStorage,
            ocxUsage30d: snapshot.ocxUsage30d.forStorage,
            ocxUsageAll: snapshot.ocxUsageAll.forStorage,
            codexHistory: snapshot.codexHistory.forStorage,
            codexTokenHistory: snapshot.codexTokenHistory.forStorage,
            claudeHistory: snapshot.claudeHistory.forStorage,
            agyHistory: snapshot.agyHistory.forStorage,
            agyTokenHistory: snapshot.agyTokenHistory.forStorage,
            cursorHistory: snapshot.cursorHistory.forStorage,
            historyFileStamps: snapshot.historyFileStamps.mapValues { $0.sanitized() },
            codexRolloutFileCache: snapshot.codexRolloutFileCache,
            codexRolloutReaderVersion: snapshot.codexRolloutReaderVersion,
            codexRolloutCutoffDate: snapshot.codexRolloutCutoffDate,
            codexRolloutTimeZoneIdentifier: snapshot.codexRolloutTimeZoneIdentifier,
            codexRolloutPriceCatalogVersion: snapshot.codexRolloutPriceCatalogVersion,
            agyTokenFileCache: snapshot.agyTokenFileCache,
            agyTokenReaderVersion: snapshot.agyTokenReaderVersion,
            agyTokenTimeZoneIdentifier: snapshot.agyTokenTimeZoneIdentifier,
            agyTokenPriceCatalogVersion: snapshot.agyTokenPriceCatalogVersion,
            ocxDerivedCostVersion: snapshot.ocxDerivedCostVersion,
            ocxPriceCatalogVersion: snapshot.ocxPriceCatalogVersion,
            claudeAllocationVersion: snapshot.claudeAllocationVersion,
            claudePriceCatalogVersion: snapshot.claudePriceCatalogVersion
        )
    }

    private func withCacheLock<Result: Sendable>(_ body: @Sendable (inout State) throws -> Result) throws -> Result {
        let lockURL = fileURL.appendingPathExtension("lock")
        let fd = Darwin.open(lockURL.path, O_RDONLY | O_CREAT | O_EXLOCK | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { Darwin.close(fd) }
        return try state.withLock { try body(&$0) }
    }

    private func historyURL(_ generation: UUID) -> URL {
        fileURL.appendingPathExtension("history-\(generation.uuidString).json")
    }

    private func removeOldHistory(keeping generation: UUID?) {
        let directory = fileURL.deletingLastPathComponent()
        let prefix = fileURL.lastPathComponent + ".history-"
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasPrefix(prefix) && name.hasSuffix(".json") {
            let token = name.dropFirst(prefix.count).dropLast(5)
            guard let id = UUID(uuidString: String(token)), id != generation,
                  historyURL(id).lastPathComponent == name else { continue }
            _ = Darwin.unlink(historyURL(id).path)
        }
    }

    private func committed(manifest: Manifest, history: AppSnapshotCache) -> Committed? {
        guard let manifestIdentity = FileIdentity(fileURL),
              let historyIdentity = FileIdentity(historyURL(manifest.historyGeneration)) else { return nil }
        return Committed(
            manifest: manifest,
            history: history,
            manifestIdentity: manifestIdentity,
            historyIdentity: historyIdentity
        )
    }

    public func save(_ snapshot: AppSnapshotCache) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try withCacheLock { state in
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard snapshot.schemaVersion == AppSnapshotCache.currentSchemaVersion else {
                try encoder.encode(snapshot).write(to: fileURL, options: .atomic)
                state.committed = nil
                removeOldHistory(keeping: nil)
                return
            }

            let history = Self.historyOnly(snapshot)
            let ocx = snapshot.ocxAccounts.forStorage
            let agy = snapshot.agyAccounts.forStorage
            let extras = snapshot.agyExtraAccounts
                .filter { AgyAccountDiscovery.isValidAccountName($0.key) }
                .mapValues(\.forStorage)
            let reusable: UUID?
            if let previous = state.committed,
               previous.history == history,
               previous.manifestIdentity == FileIdentity(fileURL),
               previous.historyIdentity == FileIdentity(historyURL(previous.manifest.historyGeneration)) {
                if previous.manifest.ocxAccounts == ocx, previous.manifest.agyAccounts == agy,
                   previous.manifest.agyExtraAccounts == extras { return }
                reusable = previous.manifest.historyGeneration
            } else {
                reusable = nil
            }

            let generation = reusable ?? UUID()
            let manifest = Manifest(
                schemaVersion: snapshot.schemaVersion,
                historyGeneration: generation,
                savedAt: snapshot.savedAt,
                ocxAccounts: ocx,
                agyAccounts: agy,
                agyExtraAccounts: extras
            )
            let data = try encoder.encode(manifest)
            if reusable == nil {
                state.historyEncodeCount += 1
                let file = HistoryFile(generation: generation, snapshot: history)
                try encoder.encode(file).write(to: historyURL(generation), options: .atomic)
            }
            do {
                try data.write(to: fileURL, options: .atomic)
            } catch {
                if reusable == nil { _ = Darwin.unlink(historyURL(generation).path) }
                throw error
            }
            state.committed = committed(manifest: manifest, history: history)
            if reusable == nil { removeOldHistory(keeping: generation) }
        }
    }
}

private extension SourceFetchState {
    var forStorage: Self {
        var copy = self
        copy.lastError = lastError?.sanitized()
        if let fetchedAt {
            copy.fetchedAt = Date(timeIntervalSince1970: fetchedAt.timeIntervalSince1970.rounded(.down))
        }
        return copy
    }
}
