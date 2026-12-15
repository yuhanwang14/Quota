import Foundation

public struct SnapshotCacheStore: Sendable {
    public let fileURL: URL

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
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let header = try decoder.decode(VersionHeader.self, from: data)
            switch header.schemaVersion {
            case AppSnapshotCache.currentSchemaVersion:
                let decoded = try decoder.decode(AppSnapshotCache.self, from: data)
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
                let sanitizedOcxAccounts = decoded.ocxAccounts.mapValue { accounts in accounts.map { $0.sanitized() } }
                let sanitizedAgyAccounts = decoded.agyAccounts.mapValue { accounts in accounts.map { $0.sanitized() } }
                let sanitizedAgyExtraAccounts = decoded.agyExtraAccounts.mapValues { state in
                    state.mapValue { accounts in accounts.map { $0.sanitized() } }
                }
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

                return AppSnapshotCache(
                    schemaVersion: AppSnapshotCache.currentSchemaVersion,
                    savedAt: decoded.savedAt,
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
        } catch {
            return nil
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
            return reapplyPricing ? OcxUsageMapper.applyingPricing(to: normalized) : normalized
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

    public func save(_ snapshot: AppSnapshotCache) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: [.atomic])
    }
}
