import Darwin
import Foundation

public enum RefreshSourceKey: Hashable, Sendable {
    case ocxAccounts
    case agyAccounts
    case ocxUsage(UsageRange, UsageSurface)
    case codexHistory
    case codexTokenHistory
    case claudeHistory
    case agyHistory
    case agyTokenHistory
    case cursorHistory

    public var sourceKind: DataSourceKind {
        switch self {
        case .ocxAccounts, .ocxUsage: return .ocx
        case .agyAccounts, .agyHistory, .agyTokenHistory: return .agy
        case .codexHistory, .codexTokenHistory: return .codex
        case .claudeHistory: return .claude
        case .cursorHistory: return .cursor
        }
    }

    var storageKey: String {
        switch self {
        case .ocxAccounts: return "ocxAccounts"
        case .agyAccounts: return "agyAccounts"
        case .ocxUsage(let range, let surface): return "ocxUsage:\(range.rawValue):\(surface.rawValue)"
        case .codexHistory: return "codexHistory"
        case .codexTokenHistory: return "codexTokenHistory"
        case .claudeHistory: return "claudeHistory"
        case .agyHistory: return "agyHistory"
        case .agyTokenHistory: return "agyTokenHistory"
        case .cursorHistory: return "cursorHistory"
        }
    }
}

public struct UsageQueryKey: Hashable, Codable, Sendable {
    public let range: UsageRange
    public let surface: UsageSurface

    public init(range: UsageRange, surface: UsageSurface) {
        self.range = range
        self.surface = surface
    }
}

public struct SourceRetryInfo: Equatable, Sendable {
    public let lastSuccessAt: Date?
    public let consecutiveFailures: Int
    public let nextAllowedAttemptAt: Date?

    public init(lastSuccessAt: Date?, consecutiveFailures: Int, nextAllowedAttemptAt: Date?) {
        self.lastSuccessAt = lastSuccessAt
        self.consecutiveFailures = consecutiveFailures
        self.nextAllowedAttemptAt = nextAllowedAttemptAt
    }
}

public struct CoordinatorSnapshot: Equatable, Sendable {
    public internal(set) var calendarTimeZoneIdentifier: String?
    public var localModel: LocalModelSnapshot?
    public var clientHistory: ClientUsageHistory?
    public var clientsUpdatedAt: Date?
    public var ocxAccounts: SourceFetchState<[QuotaAccount]>
    public var agyAccounts: SourceFetchState<[QuotaAccount]>
    public var agyExtraAccounts: [String: SourceFetchState<[QuotaAccount]>]
    public var ocxUsageToday: SourceFetchState<UsageReport>
    public var ocxUsage7d: SourceFetchState<UsageReport>
    public var ocxUsage30d: SourceFetchState<UsageReport>
    public var ocxUsageAll: SourceFetchState<UsageReport>
    public var ocxUsageBySurface: [UsageQueryKey: SourceFetchState<UsageReport>]
    public var codexHistory: SourceFetchState<CodexLegacySummary>
    public var codexTokenHistory: SourceFetchState<CodexRolloutHistorySummary>
    public var claudeHistory: SourceFetchState<ClaudeArchiveSummary>
    public var agyHistory: SourceFetchState<AntigravityArchiveSummary>
    public var agyTokenHistory: SourceFetchState<AgyTokenHistorySummary>
    public var cursorHistory: SourceFetchState<CursorLocalSummary>
    public var deepProbeCooldownUntil: Date?
    public var isLowPowerOrAsleep: Bool
    public var lastKnownCodexCutoff: Date?
    public var sourceAvailability: SourceInstallationState
    public var hasProbedSourceAvailability: Bool

    public init(
        ocxAccounts: SourceFetchState<[QuotaAccount]> = SourceFetchState(
            staleAfterSeconds: CoordinatorSnapshot.accountStaleAfter(for: UserPreferences.defaultOcxPollIntervalSeconds)
        ),
        agyAccounts: SourceFetchState<[QuotaAccount]> = SourceFetchState(
            staleAfterSeconds: CoordinatorSnapshot.accountStaleAfter(for: UserPreferences.defaultAgyPollIntervalSeconds)
        ),
        agyExtraAccounts: [String: SourceFetchState<[QuotaAccount]>] = [:],
        ocxUsageToday: SourceFetchState<UsageReport> = SourceFetchState(staleAfterSeconds: 300),
        ocxUsage7d: SourceFetchState<UsageReport> = SourceFetchState(staleAfterSeconds: 600),
        ocxUsage30d: SourceFetchState<UsageReport> = SourceFetchState(staleAfterSeconds: 600),
        ocxUsageAll: SourceFetchState<UsageReport> = SourceFetchState(staleAfterSeconds: 1200),
        ocxUsageBySurface: [UsageQueryKey: SourceFetchState<UsageReport>] = [:],
        codexHistory: SourceFetchState<CodexLegacySummary> = SourceFetchState(staleAfterSeconds: 1800),
        codexTokenHistory: SourceFetchState<CodexRolloutHistorySummary> = SourceFetchState(staleAfterSeconds: 1800),
        claudeHistory: SourceFetchState<ClaudeArchiveSummary> = SourceFetchState(staleAfterSeconds: 1800),
        agyHistory: SourceFetchState<AntigravityArchiveSummary> = SourceFetchState(staleAfterSeconds: 1800),
        agyTokenHistory: SourceFetchState<AgyTokenHistorySummary> = SourceFetchState(staleAfterSeconds: 600),
        cursorHistory: SourceFetchState<CursorLocalSummary> = SourceFetchState(staleAfterSeconds: 1800),
        deepProbeCooldownUntil: Date? = nil,
        isLowPowerOrAsleep: Bool = false,
        lastKnownCodexCutoff: Date? = nil,
        sourceAvailability: SourceInstallationState = SourceInstallationState(),
        hasProbedSourceAvailability: Bool = false
    ) {
        self.ocxAccounts = ocxAccounts
        self.agyAccounts = agyAccounts
        self.agyExtraAccounts = agyExtraAccounts
        self.ocxUsageToday = ocxUsageToday
        self.ocxUsage7d = ocxUsage7d
        self.ocxUsage30d = ocxUsage30d
        self.ocxUsageAll = ocxUsageAll
        self.ocxUsageBySurface = ocxUsageBySurface
        self.codexHistory = codexHistory
        self.codexTokenHistory = codexTokenHistory
        self.claudeHistory = claudeHistory
        self.agyHistory = agyHistory
        self.agyTokenHistory = agyTokenHistory
        self.cursorHistory = cursorHistory
        self.deepProbeCooldownUntil = deepProbeCooldownUntil
        self.isLowPowerOrAsleep = isLowPowerOrAsleep
        self.lastKnownCodexCutoff = lastKnownCodexCutoff
        self.sourceAvailability = sourceAvailability
        self.hasProbedSourceAvailability = hasProbedSourceAvailability
    }

    public static func accountStaleAfter(for interval: TimeInterval) -> TimeInterval {
        guard interval.isFinite else { return 30 }
        return max(30, interval * 3)
    }

    public static func makeSnapshot(
        from cached: AppSnapshotCache?,
        preferences: UserPreferences,
        currentTimeZone: TimeZone = .current,
        codexTimeZone: TimeZone? = nil
    ) -> CoordinatorSnapshot {
        var snapshot = CoordinatorSnapshot()
        snapshot.calendarTimeZoneIdentifier = currentTimeZone.identifier
        snapshot.ocxAccounts.staleAfterSeconds = accountStaleAfter(for: preferences.ocxPollIntervalSeconds)
        snapshot.agyAccounts.staleAfterSeconds = accountStaleAfter(for: preferences.agyPollIntervalSeconds)

        guard let cached else { return snapshot }
        snapshot.ocxAccounts = clearingRefreshing(cached.ocxAccounts, staleAfterSeconds: snapshot.ocxAccounts.staleAfterSeconds)
        snapshot.agyAccounts = clearingRefreshing(cached.agyAccounts, staleAfterSeconds: snapshot.agyAccounts.staleAfterSeconds)
        snapshot.agyExtraAccounts = cached.agyExtraAccounts.mapValues {
            clearingRefreshing($0, staleAfterSeconds: snapshot.agyAccounts.staleAfterSeconds)
        }
        snapshot.ocxUsageToday = clearingRefreshing(cached.ocxUsageToday)
        snapshot.ocxUsage7d = clearingRefreshing(cached.ocxUsage7d)
        snapshot.ocxUsage30d = clearingRefreshing(cached.ocxUsage30d)
        snapshot.ocxUsageAll = clearingRefreshing(cached.ocxUsageAll)
        snapshot.removeIncompatibleUsage(in: currentTimeZone)
        if cached.codexHistory.value?.timeZoneIdentifier == (codexTimeZone ?? currentTimeZone).identifier
            || cached.codexHistory.value == nil {
            snapshot.codexHistory = clearingRefreshing(cached.codexHistory)
        }
        let ocxDisabled = preferences.disabledSources.contains(.ocx)
        snapshot.lastKnownCodexCutoff = ocxDisabled ? nil : cached.codexRolloutCutoffDate
        let resolvedCodexTimeZone = codexTimeZone ?? currentTimeZone
        let resolvedCutoff = OverviewReport.resolveCodexCutoff(
            ocxAll: ocxDisabled ? nil : snapshot.ocxUsageAll.value,
            fallbackWindowStart: ocxDisabled ? nil : snapshot.ocxUsageToday.value?.snapshotWindowStart,
            fallbackCutoff: ocxDisabled ? nil : cached.codexRolloutCutoffDate,
            timeZone: resolvedCodexTimeZone
        )
        if !preferences.disabledSources.contains(.codex),
           isCodexRolloutCacheCompatible(cached, timeZone: resolvedCodexTimeZone) {
            var cachedCodexTokens = clearingRefreshing(cached.codexTokenHistory)
            if let summary = cachedCodexTokens.value {
                if summary.events != nil {
                    let needsReaggregate = summary.cutoffDate != resolvedCutoff
                        || cached.codexRolloutTimeZoneIdentifier != resolvedCodexTimeZone.identifier
                        || cached.codexRolloutPriceCatalogVersion != ModelPriceCatalog.version
                    cachedCodexTokens.value = needsReaggregate
                        ? summary.reaggregating(
                            cutoffDate: resolvedCutoff,
                            timeZone: resolvedCodexTimeZone
                        )
                        : summary
                    snapshot.codexTokenHistory = cachedCodexTokens
                } else if snapshot.ocxUsageAll.value == nil || summary.cutoffDate == resolvedCutoff {
                    snapshot.codexTokenHistory = cachedCodexTokens
                }
            } else {
                snapshot.codexTokenHistory = cachedCodexTokens
            }
        }
        snapshot.claudeHistory = clearingRefreshing(cached.claudeHistory)
        snapshot.agyHistory = clearingRefreshing(cached.agyHistory)
        if !preferences.disabledSources.contains(.agy),
           isAgyTokenCacheCompatible(cached, timeZone: currentTimeZone) {
            snapshot.agyTokenHistory = clearingRefreshing(cached.agyTokenHistory)
        }
        if cached.cursorHistory.value?.timeZoneIdentifier == currentTimeZone.identifier
            || cached.cursorHistory.value == nil {
            snapshot.cursorHistory = clearingRefreshing(cached.cursorHistory)
        }
        snapshot.applyingDisabledSources(preferences.disabledSources)
        return snapshot
    }

    mutating func removeIncompatibleUsage(in timeZone: TimeZone) {
        func rollingMismatch(_ report: UsageReport) -> Bool {
            guard report.range != .all, report.since != nil else { return false }
            return OcxCalendarWindow.needsCorrection(report, timeZone: timeZone)
        }
        let invalidatesHistory = [ocxUsageToday, ocxUsage7d, ocxUsage30d].contains { state in
            state.value.map(rollingMismatch) ?? false
        }
        func isIncompatible(_ state: SourceFetchState<UsageReport>) -> Bool {
            guard let report = state.value else { return false }
            if let zone = report.generatedTimeZoneIdentifier, zone != timeZone.identifier { return true }
            if report.range == .all { return invalidatesHistory && report.until != report.generatedAt }
            return rollingMismatch(report)
        }
        func reset(_ state: inout SourceFetchState<UsageReport>) {
            if isIncompatible(state) {
                state = SourceFetchState(staleAfterSeconds: state.staleAfterSeconds)
            }
            state.isRefreshing = false
        }
        reset(&ocxUsageToday)
        reset(&ocxUsage7d)
        reset(&ocxUsage30d)
        reset(&ocxUsageAll)
        ocxUsageBySurface = ocxUsageBySurface.filter { !isIncompatible($0.value) }.mapValues {
            var state = $0
            state.isRefreshing = false
            return state
        }
    }

    public mutating func prepareCalendarChange(to timeZone: TimeZone) {
        calendarTimeZoneIdentifier = timeZone.identifier
        removeIncompatibleUsage(in: timeZone)
        agyTokenHistory = SourceFetchState(staleAfterSeconds: agyTokenHistory.staleAfterSeconds)
        codexHistory = SourceFetchState(staleAfterSeconds: codexHistory.staleAfterSeconds)
        codexTokenHistory = SourceFetchState(staleAfterSeconds: codexTokenHistory.staleAfterSeconds)
        cursorHistory = SourceFetchState(staleAfterSeconds: cursorHistory.staleAfterSeconds)
        localModel = nil
        clientHistory = nil
        clientsUpdatedAt = nil
    }

    public mutating func applyingDisabledSources(_ disabledSources: Set<DataSourceKind>) {
        for source in DataSourceKind.allCases {
            if disabledSources.contains(source) {
                sourceAvailability.availability[source] = .disabled
                resetSourceState(for: source)
            } else if sourceAvailability.state(for: source) == .disabled {
                sourceAvailability.availability[source] = .installed
                if source == .agy {
                    sourceAvailability.agyQuotaToolInstalled = true
                    sourceAvailability.agyHistoryRootInstalled = true
                }
            }
        }
    }

    public mutating func resetSourceState(for source: DataSourceKind) {
        if DataSourceKind.meteredClients.contains(source) {
            clientHistory = clientHistory?.excluding([source])
        }
        switch source {
        case .ocx:
            ocxAccounts = SourceFetchState(staleAfterSeconds: ocxAccounts.staleAfterSeconds)
            ocxUsageToday = SourceFetchState(staleAfterSeconds: ocxUsageToday.staleAfterSeconds)
            ocxUsage7d = SourceFetchState(staleAfterSeconds: ocxUsage7d.staleAfterSeconds)
            ocxUsage30d = SourceFetchState(staleAfterSeconds: ocxUsage30d.staleAfterSeconds)
            ocxUsageAll = SourceFetchState(staleAfterSeconds: ocxUsageAll.staleAfterSeconds)
            ocxUsageBySurface = [:]
            lastKnownCodexCutoff = nil
        case .agy:
            agyAccounts = SourceFetchState(staleAfterSeconds: agyAccounts.staleAfterSeconds)
            agyExtraAccounts = [:]
            agyHistory = SourceFetchState(staleAfterSeconds: agyHistory.staleAfterSeconds)
            agyTokenHistory = SourceFetchState(staleAfterSeconds: agyTokenHistory.staleAfterSeconds)
            sourceAvailability.agyQuotaToolInstalled = false
            sourceAvailability.agyHistoryRootInstalled = false
        case .codex:
            codexHistory = SourceFetchState(staleAfterSeconds: codexHistory.staleAfterSeconds)
            codexTokenHistory = SourceFetchState(staleAfterSeconds: codexTokenHistory.staleAfterSeconds)
        case .claude:
            claudeHistory = SourceFetchState(staleAfterSeconds: claudeHistory.staleAfterSeconds)
        case .cursor:
            cursorHistory = SourceFetchState(staleAfterSeconds: cursorHistory.staleAfterSeconds)
        case .splash:
            localModel = nil
        case .claudeDesktop, .openCode, .pi, .vscode, .ccSwitch:
            break
        }
    }

    public func isSourceEnabled(_ source: DataSourceKind, preferences: UserPreferences) -> Bool {
        !preferences.disabledSources.contains(source)
    }

    public func isSourceVisible(_ source: DataSourceKind) -> Bool {
        sourceAvailability.isActive(source)
    }

    static func isCodexRolloutCacheCompatible(_ cached: AppSnapshotCache, timeZone _: TimeZone) -> Bool {
        guard cached.codexRolloutReaderVersion == CodexRolloutReader.currentReaderVersion else {
            return false
        }
        if cached.codexRolloutFileCache.values.contains(where: {
            $0.readerVersion != CodexRolloutReader.currentReaderVersion
                || !$0.fingerprint.hasFileIdentity
                || $0.events.contains { $0.timestamp == nil }
        }) {
            return false
        }
        return true
    }

    static func isAgyTokenCacheCompatible(_ cached: AppSnapshotCache, timeZone: TimeZone) -> Bool {
        guard cached.agyTokenReaderVersion == AgyTokenHistoryReader.currentReaderVersion,
              cached.agyTokenPriceCatalogVersion == ModelPriceCatalog.version else {
            return false
        }
        let tzID = timeZone.identifier
        if let cachedTZ = cached.agyTokenTimeZoneIdentifier, cachedTZ != tzID {
            return false
        }
        if cached.agyTokenFileCache.values.contains(where: {
            $0.readerVersion != AgyTokenHistoryReader.currentReaderVersion
                || $0.timeZoneIdentifier != tzID
                || $0.priceCatalogVersion != ModelPriceCatalog.version
        }) {
            return false
        }
        return true
    }

    private static func clearingRefreshing<Value>(
        _ state: SourceFetchState<Value>,
        staleAfterSeconds: TimeInterval? = nil
    ) -> SourceFetchState<Value> {
        var copy = state
        copy.isRefreshing = false
        if let staleAfterSeconds {
            copy.staleAfterSeconds = staleAfterSeconds
        }
        return copy
    }

    public static func defaultStaleAfter(for range: UsageRange) -> TimeInterval {
        switch range {
        case .today: return 300
        case .sevenDays, .thirtyDays: return 600
        case .all: return 1200
        }
    }

    public func usageState(for range: UsageRange, surface: UsageSurface = .all) -> SourceFetchState<UsageReport> {
        if surface == .all {
            switch range {
            case .today: return ocxUsageToday
            case .sevenDays: return ocxUsage7d
            case .thirtyDays: return ocxUsage30d
            case .all: return ocxUsageAll
            }
        }
        return ocxUsageBySurface[UsageQueryKey(range: range, surface: surface)]
            ?? SourceFetchState(staleAfterSeconds: Self.defaultStaleAfter(for: range))
    }

    public func focusStatus(preferences: UserPreferences) -> FocusStatus {
        FocusAggregator.evaluate(
            ocxState: ocxAccounts,
            agyState: mergedAgyAccounts,
            preferences: preferences,
            sourceAvailability: sourceAvailability
        )
    }

    public var agyQuotaStates: [SourceFetchState<[QuotaAccount]>] {
        [agyAccounts] + agyExtraAccounts.sorted { $0.key < $1.key }.map(\.value)
    }

    public var allQuotaAccounts: [QuotaAccount] {
        let ocx = sourceAvailability.isQuotaActive(.ocx) ? (ocxAccounts.value ?? []) : []
        let agy = sourceAvailability.isQuotaActive(.agy) ? agyQuotaStates.flatMap { $0.value ?? [] } : []
        return ocx + agy
    }

    public var mergedAgyAccounts: SourceFetchState<[QuotaAccount]> {
        guard sourceAvailability.isQuotaActive(.agy) else {
            return SourceFetchState(staleAfterSeconds: agyAccounts.staleAfterSeconds)
        }
        let states = agyQuotaStates
        let statesWithAccounts = states.filter { $0.value != nil }
        var merged = agyAccounts
        merged.value = statesWithAccounts.isEmpty ? nil : statesWithAccounts.flatMap { $0.value ?? [] }
        merged.lastError = statesWithAccounts.isEmpty ? agyAccounts.lastError : statesWithAccounts.compactMap(\.lastError).first
        merged.fetchedAt = states.filter { $0.value?.contains(where: \.showsQuotaCard) == true }
            .compactMap(\.fetchedAt).min()
        merged.isRefreshing = states.contains { $0.isRefreshing }
        return merged
    }

    var agyPollingState: SourceFetchState<[QuotaAccount]> {
        var state = agyAccounts
        state.fetchedAt = agyQuotaStates.compactMap(\.fetchedAt).max()
        return state
    }

    public func deepProbeCooldownRemaining(now: Date = Date()) -> TimeInterval {
        guard let deepProbeCooldownUntil else { return 0 }
        return max(0, deepProbeCooldownUntil.timeIntervalSince(now))
    }

    public var lastQuotaUpdatedAt: Date? {
        quotaUpdatedAt(for: FocusAggregator.visibleQuotaAccounts(allQuotaAccounts))
    }

    func quotaUpdatedAt(for accounts: [QuotaAccount]) -> Date? {
        let visible = Set(accounts.map(\.id))
        return ([ocxAccounts] + agyQuotaStates).compactMap { state -> Date? in
            guard state.value?.contains(where: { visible.contains($0.id) }) == true else { return nil }
            return state.fetchedAt
        }.min()
    }
}

public struct DumpUnpricedTokensPayload: Equatable, Codable, Sendable {
    public let codex: Int64
    public let agy: Int64
    public let claudeCode: Int64
    public let ocxToday: Int64
    public let ocxAll: Int64
    public let total: Int64
}

public struct DumpCostSummaryPayload: Equatable, Codable, Sendable {
    public let priceCatalogVersion: String
    public let codexEstimatedCostUsd: Double?
    public let agyEstimatedCostUsd: Double?
    public let agyCostByModelUsd: [String: Double]
    public let claudeCodeEstimatedCostUsd: Double?
    public let ocxTodaySupplementedCostUsd: Double?
    public let ocxAllSupplementedCostUsd: Double?
    public let ocxAllActualSpendUsd: Double?
    public let unpricedTokens: DumpUnpricedTokensPayload
}

public struct DumpHistoryPayload: Equatable, Codable, Sendable {
    public let codexCutoffDate: Date?
    public let codexIncludedEventCount: Int
    public let codexPreOcx: SourceFetchState<CodexLegacySummary>
    public let codexTokens: SourceFetchState<CodexRolloutHistorySummary>
    public let claudeCode: SourceFetchState<ClaudeArchiveSummary>
    public let antigravity: SourceFetchState<AntigravityArchiveSummary>
    public let antigravityTokens: SourceFetchState<AgyTokenHistorySummary>
    public let cursor: SourceFetchState<CursorLocalSummary>
}

public struct DumpOverviewModelDisplayEntry: Equatable, Codable, Sendable {
    public let canonicalID: String
    public let displayName: String

    public init(canonicalID: String, displayName: String) {
        self.canonicalID = canonicalID
        self.displayName = displayName
    }
}

public struct DumpOverviewModelEntry: Equatable, Codable, Sendable {
    public let canonicalID: String
    public let displayName: String
    public let requests: Int
    public let totalTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let cacheObservedInputTokens: Int64?
    public let cacheHitRate: Double?

    public init(from row: OverviewBreakdownRow) {
        self.canonicalID = row.key
        self.displayName = row.displayName
        self.requests = row.requests
        self.totalTokens = row.totalTokens
        self.cacheReadTokens = row.cacheReadTokens
        self.cacheWriteTokens = row.cacheWriteTokens
        self.cacheObservedInputTokens = row.cacheObservedInputTokens
        self.cacheHitRate = row.cacheHitRate
    }
}

public struct DumpOverviewVariantPayload: Equatable, Codable, Sendable {
    public let codexCutoffDate: Date?
    public let span: DateSpan?
    public let dayCount: Int
    public let summary: OverviewSummary
    public let coverageBreakdown: OverviewCoverageBreakdown
    public let modelDisplayNames: [DumpOverviewModelDisplayEntry]
    public let models: [DumpOverviewModelEntry]

    public init(from report: OverviewReport) {
        let first = report.days.first?.date
        let last = report.days.last?.date
        self.codexCutoffDate = report.codexCutoffDate
        self.span = (first != nil && last != nil) ? DateSpan(start: first!, end: last!) : nil
        self.dayCount = report.days.count
        self.summary = report.summary
        self.coverageBreakdown = report.coverageBreakdown
        self.modelDisplayNames = report.models.map {
            DumpOverviewModelDisplayEntry(canonicalID: $0.key, displayName: $0.displayName)
        }
        self.models = report.models.map(DumpOverviewModelEntry.init(from:))
    }
}

public struct DumpOverviewPayload: Equatable, Codable, Sendable {
    public let ocxAll: DumpOverviewVariantPayload
    public let codexAll: DumpOverviewVariantPayload
    public let claudeAll: DumpOverviewVariantPayload
    public let agyAll: DumpOverviewVariantPayload
    public let combinedAll: DumpOverviewVariantPayload
}

public struct DumpSnapshotPayload: Equatable, Codable, Sendable {
    public let schemaVersion: Int
    public let generatedAt: Date
    public let sourceAvailability: SourceInstallationState
    public let ocxAccounts: SourceFetchState<[QuotaAccount]>
    public let agyAccounts: SourceFetchState<[QuotaAccount]>
    public let agyExtraAccounts: [String: SourceFetchState<[QuotaAccount]>]
    public let focusStatus: FocusStatus
    public let ocxUsageToday: SourceFetchState<UsageReport>
    public let costSummary: DumpCostSummaryPayload
    public let overviewAll: DumpOverviewPayload
    public let history: DumpHistoryPayload
}

public actor RefreshCoordinator {
    public static let deepProbeCooldownSeconds: TimeInterval = 60
    public static let maxBackoffSeconds: TimeInterval = 15 * 60
    static let maxConcurrentAgyQuotaQueries = 4

    private struct BackoffRecord: Equatable {
        var consecutiveFailures: Int
        var nextAllowedAttemptAt: Date?
    }

    private enum AgyQuotaTarget: Sendable {
        case primary
        case extra(AgyExtraAccount)

        var accountName: String {
            switch self {
            case .primary: return AgyAccountDiscovery.reservedPrimaryName
            case .extra(let account): return account.name
            }
        }
    }

    private struct AgyQuotaOutcome: Sendable {
        let target: AgyQuotaTarget
        let result: Result<[QuotaAccount], SourceError>
        let durationMs: Int
    }

    private let toolLocator: ToolLocator
    private let commandRunner: CommandRunner
    private let ocxClient: any OcxDataClient
    private let agyClient: any AgyDataClient
    private let agyAccountDiscovery: AgyAccountDiscovery
    private let codexReader: CodexHistoryReader
    private let codexRolloutReader: CodexRolloutReader
    private let claudeReader: ClaudeHistoryReader
    private let agyHistoryReader: AgyHistoryReader
    private let agyTokenReader: AgyTokenHistoryReader
    private let cursorReader: CursorHistoryReader
    private let cacheStore: SnapshotCacheStore
    private let nowProvider: @Sendable () -> Date
    private let usesCLIOcxClient: Bool
    private let usesCLIAgyClient: Bool

    private var preferences: UserPreferences
    private var snapshot = CoordinatorSnapshot()
    private var needsRunnerPathSync: Bool
    private var mockOcxBinaryMissing = false
    private var mockAgyBinaryMissing = false
    private var lastMissingToolProbeAt: [DataSourceKind: Date] = [:]
    private var inFlightTasks: [RefreshSourceKey: Task<Void, Never>] = [:]
    private var inFlightTaskTokens: [RefreshSourceKey: UUID] = [:]
    private var inFlightSourceGenerations: [RefreshSourceKey: UInt64] = [:]
    private var sourceToggleGenerations: [DataSourceKind: UInt64] = [:]
    private var preferencesUpdateEpoch: UInt64 = 0
    private var inFlightDetailGenerations: [RefreshSourceKey: UInt64] = [:]
    private var activeUsageRefreshOwners: [RefreshSourceKey: UUID] = [:]
    private var detailGeneration: UInt64 = 0
    private var detailOcxQuery: UsageQueryKey?
    private var ocxInFlightIsDeepProbe = false
    private var pendingDeepProbeRequested = false

    private var retryRecords: [RefreshSourceKey: BackoffRecord] = [:]
    private var lastHistoryStamps: [RefreshSourceKey: HistoryFileStamp] = [:]
    private var codexRolloutFileCache: [String: CodexRolloutFileCacheEntry] = [:]
    private var codexRolloutTimeZoneIdentifier: String?
    private var codexRolloutCutoffDate: Date?
    private var agyTokenFileCache: [String: AgyTokenFileCacheEntry] = [:]
    private var agyTokenTimeZoneIdentifier: String?
    private var codexLegacyRescanTask: Task<Void, Never>?
    private var codexRolloutRescanTask: Task<Void, Never>?
    private var continuations: [UUID: AsyncStream<CoordinatorSnapshot>.Continuation] = [:]

    private var backgroundLoopTask: Task<Void, Never>?
    private var agyColdScanTask: Task<Void, Never>?
    private var wakeRefreshTask: Task<Void, Never>?
    private var pathSyncTask: Task<Void, Never>?
    private var isLowPower = false
    private var isScreenAsleep = false

    public init(
        preferences: UserPreferences = UserPreferences(),
        toolLocator: ToolLocator = ToolLocator(),
        cacheStore: SnapshotCacheStore = SnapshotCacheStore(),
        initialCache: AppSnapshotCache? = nil,
        codexReader: CodexHistoryReader = CodexHistoryReader(),
        codexRolloutReader: CodexRolloutReader? = nil,
        claudeReader: ClaudeHistoryReader = ClaudeHistoryReader(),
        agyHistoryReader: AgyHistoryReader = AgyHistoryReader(),
        agyTokenReader: AgyTokenHistoryReader = AgyTokenHistoryReader(),
        agyAccountDiscovery: AgyAccountDiscovery = AgyAccountDiscovery(),
        cursorReader: CursorHistoryReader = CursorHistoryReader(),
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        let runner = CommandRunner(
            locator: toolLocator,
            customOcxPath: preferences.customOcxPath,
            customAgyPath: preferences.customAgyPath
        )
        self.toolLocator = toolLocator
        self.commandRunner = runner
        self.ocxClient = OcxCLIClient(runner: runner, exchangeRates: .shared)
        self.agyClient = AgyCLIClient(runner: runner)
        self.agyAccountDiscovery = agyAccountDiscovery
        self.codexReader = codexReader
        self.codexRolloutReader = codexRolloutReader ?? CodexRolloutReader(
            databasePath: codexReader.configuredDatabasePath,
            homeDirectory: codexReader.configuredHomeDirectory,
            timeZone: codexReader.fixedTimeZone,
            toolLocator: toolLocator
        )
        self.claudeReader = claudeReader
        self.agyHistoryReader = agyHistoryReader
        self.agyTokenReader = agyTokenReader
        self.cursorReader = cursorReader
        self.cacheStore = cacheStore
        self.preferences = preferences
        self.nowProvider = nowProvider
        self.usesCLIOcxClient = true
        self.usesCLIAgyClient = true
        self.needsRunnerPathSync = false
        self.snapshot.calendarTimeZoneIdentifier = agyTokenReader.effectiveTimeZone.identifier
        self.snapshot.ocxAccounts.staleAfterSeconds = CoordinatorSnapshot.accountStaleAfter(for: preferences.ocxPollIntervalSeconds)
        self.snapshot.agyAccounts.staleAfterSeconds = CoordinatorSnapshot.accountStaleAfter(for: preferences.agyPollIntervalSeconds)
        if let initialCache {
            Self.populateState(
                from: initialCache,
                preferences: preferences,
                currentTimeZone: agyTokenReader.effectiveTimeZone,
                codexTimeZone: self.codexRolloutReader.effectiveTimeZone,
                snapshot: &self.snapshot,
                lastHistoryStamps: &self.lastHistoryStamps,
                codexRolloutFileCache: &self.codexRolloutFileCache,
                codexRolloutTimeZoneIdentifier: &self.codexRolloutTimeZoneIdentifier,
                codexRolloutCutoffDate: &self.codexRolloutCutoffDate,
                agyTokenFileCache: &self.agyTokenFileCache,
                agyTokenTimeZoneIdentifier: &self.agyTokenTimeZoneIdentifier
            )
        }
        self.snapshot.sourceAvailability = Self.computeSynchronousAvailability(
            preferences: preferences,
            codexReader: self.codexReader,
            codexRolloutReader: self.codexRolloutReader,
            claudeReader: self.claudeReader,
            agyHistoryReader: self.agyHistoryReader,
            agyTokenReader: self.agyTokenReader,
            agyAccountDiscovery: self.agyAccountDiscovery,
            cursorReader: self.cursorReader,
            mockOcxBinaryMissing: false,
            mockAgyBinaryMissing: false
        )
        self.snapshot.applyingDisabledSources(preferences.disabledSources)
    }

    public init(
        preferences: UserPreferences = UserPreferences(),
        commandRunner: CommandRunner = CommandRunner(),
        ocxClient: any OcxDataClient,
        agyClient: any AgyDataClient,
        codexReader: CodexHistoryReader = CodexHistoryReader(),
        codexRolloutReader: CodexRolloutReader? = nil,
        claudeReader: ClaudeHistoryReader = ClaudeHistoryReader(),
        agyHistoryReader: AgyHistoryReader = AgyHistoryReader(),
        agyTokenReader: AgyTokenHistoryReader = AgyTokenHistoryReader(),
        agyAccountDiscovery: AgyAccountDiscovery = AgyAccountDiscovery(),
        cursorReader: CursorHistoryReader = CursorHistoryReader(),
        cacheStore: SnapshotCacheStore = SnapshotCacheStore(),
        initialCache: AppSnapshotCache? = nil,
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.toolLocator = commandRunner.locator
        self.commandRunner = commandRunner
        self.ocxClient = ocxClient
        self.agyClient = agyClient
        self.agyAccountDiscovery = agyAccountDiscovery
        self.codexReader = codexReader
        self.codexRolloutReader = codexRolloutReader ?? CodexRolloutReader(
            databasePath: codexReader.configuredDatabasePath,
            homeDirectory: codexReader.configuredHomeDirectory,
            timeZone: codexReader.fixedTimeZone,
            toolLocator: commandRunner.locator
        )
        self.claudeReader = claudeReader
        self.agyHistoryReader = agyHistoryReader
        self.agyTokenReader = agyTokenReader
        self.cursorReader = cursorReader
        self.cacheStore = cacheStore
        self.preferences = preferences
        self.nowProvider = nowProvider
        self.usesCLIOcxClient = (ocxClient is OcxCLIClient)
        self.usesCLIAgyClient = (agyClient is AgyCLIClient)
        self.needsRunnerPathSync = (preferences.customOcxPath != nil || preferences.customAgyPath != nil)
        self.snapshot.calendarTimeZoneIdentifier = agyTokenReader.effectiveTimeZone.identifier
        self.snapshot.ocxAccounts.staleAfterSeconds = CoordinatorSnapshot.accountStaleAfter(for: preferences.ocxPollIntervalSeconds)
        self.snapshot.agyAccounts.staleAfterSeconds = CoordinatorSnapshot.accountStaleAfter(for: preferences.agyPollIntervalSeconds)
        if let initialCache {
            Self.populateState(
                from: initialCache,
                preferences: preferences,
                currentTimeZone: agyTokenReader.effectiveTimeZone,
                codexTimeZone: self.codexRolloutReader.effectiveTimeZone,
                snapshot: &self.snapshot,
                lastHistoryStamps: &self.lastHistoryStamps,
                codexRolloutFileCache: &self.codexRolloutFileCache,
                codexRolloutTimeZoneIdentifier: &self.codexRolloutTimeZoneIdentifier,
                codexRolloutCutoffDate: &self.codexRolloutCutoffDate,
                agyTokenFileCache: &self.agyTokenFileCache,
                agyTokenTimeZoneIdentifier: &self.agyTokenTimeZoneIdentifier
            )
        }
        self.snapshot.sourceAvailability = Self.computeSynchronousAvailability(
            preferences: preferences,
            codexReader: self.codexReader,
            codexRolloutReader: self.codexRolloutReader,
            claudeReader: self.claudeReader,
            agyHistoryReader: self.agyHistoryReader,
            agyTokenReader: self.agyTokenReader,
            agyAccountDiscovery: self.agyAccountDiscovery,
            cursorReader: self.cursorReader,
            mockOcxBinaryMissing: false,
            mockAgyBinaryMissing: false
        )
        self.snapshot.applyingDisabledSources(preferences.disabledSources)
    }

    public func currentSnapshot() -> CoordinatorSnapshot {
        snapshot
    }

    public func retryInfo(for key: RefreshSourceKey) -> SourceRetryInfo {
        let record = retryRecords[key]
        return SourceRetryInfo(
            lastSuccessAt: lastSuccessAt(for: key),
            consecutiveFailures: record?.consecutiveFailures ?? 0,
            nextAllowedAttemptAt: record?.nextAllowedAttemptAt
        )
    }

    var activeSubscriberCount: Int {
        continuations.count
    }

    public func snapshots() -> AsyncStream<CoordinatorSnapshot> {
        subscribe().stream
    }

    public func subscribe() -> (id: UUID, stream: AsyncStream<CoordinatorSnapshot>) {
        let id = UUID()
        let stream = AsyncStream<CoordinatorSnapshot>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            continuations[id] = continuation
            continuation.yield(snapshot)
            continuation.onTermination = { [weak self] _ in
                Task {
                    await self?.removeContinuation(id)
                }
            }
        }
        return (id, stream)
    }

    public func cancelSubscription(_ id: UUID) {
        let continuation = continuations.removeValue(forKey: id)
        continuation?.finish()
    }

    public func finishAllSubscriptions() {
        let existing = continuations.values
        continuations.removeAll()
        for continuation in existing {
            continuation.finish()
        }
    }

    private func removeContinuation(_ id: UUID) {
        continuations[id] = nil
    }

    private func broadcast() {
        for continuation in continuations.values {
            continuation.yield(snapshot)
        }
    }

    public func updatePreferences(_ newPreferences: UserPreferences) async {
        preferencesUpdateEpoch &+= 1
        let capturedEpoch = preferencesUpdateEpoch
        let ocxPathChanged = self.preferences.customOcxPath != newPreferences.customOcxPath
        let previousDisabled = self.preferences.disabledSources
        self.preferences = newPreferences
        let newlyDisabled = newPreferences.disabledSources.subtracting(previousDisabled)
        let reEnabled = previousDisabled.subtracting(newPreferences.disabledSources)

        snapshot.ocxAccounts.staleAfterSeconds = CoordinatorSnapshot.accountStaleAfter(for: newPreferences.ocxPollIntervalSeconds)
        snapshot.agyAccounts.staleAfterSeconds = CoordinatorSnapshot.accountStaleAfter(for: newPreferences.agyPollIntervalSeconds)

        for source in newlyDisabled {
            advanceSourceGeneration(for: source)
            cancelAndClearDisabledSource(source)
        }
        for source in reEnabled {
            advanceSourceGeneration(for: source)
        }
        let expectedReEnabledGenerations = Dictionary(
            uniqueKeysWithValues: reEnabled.map { ($0, sourceGeneration(for: $0)) }
        )
        if reEnabled.contains(.ocx) {
            mockOcxBinaryMissing = false
            lastMissingToolProbeAt.removeValue(forKey: .ocx)
        }
        if reEnabled.contains(.agy) {
            mockAgyBinaryMissing = false
            lastMissingToolProbeAt.removeValue(forKey: .agy)
        }

        snapshot.sourceAvailability = computeSynchronousAvailability(
            preferences: newPreferences,
            mockOcxBinaryMissing: mockOcxBinaryMissing,
            mockAgyBinaryMissing: mockAgyBinaryMissing
        )
        snapshot.applyingDisabledSources(newPreferences.disabledSources)
        if newlyDisabled.contains(.ocx), !newPreferences.disabledSources.contains(.codex) {
            triggerUnboundedCodexRescanAfterOcxUnavailable(alwaysSchedule: true)
        }
        broadcast()
        persistSnapshot()

        if (newlyDisabled.contains(.ocx) || ocxPathChanged), let cli = ocxClient as? OcxCLIClient {
            await cli.clearCalendarCache()
        }
        if let pathSyncTask {
            await pathSyncTask.value
        }
        await commandRunner.updateCustomPaths(
            ocxPath: self.preferences.customOcxPath,
            agyPath: self.preferences.customAgyPath
        )

        if preferencesUpdateEpoch == capturedEpoch {
            needsRunnerPathSync = false
        }

        let activeReEnabled = reEnabled.filter {
            !self.preferences.disabledSources.contains($0)
                && expectedReEnabledGenerations[$0] == sourceGeneration(for: $0)
        }
        if !activeReEnabled.isEmpty {
            Task { [weak self] in
                await self?.refreshReEnabledSources(activeReEnabled, expectedGenerations: expectedReEnabledGenerations)
            }
        }
    }

    public func setPowerCondition(isLowPower: Bool, isScreenAsleep: Bool) {
        self.isLowPower = isLowPower
        self.isScreenAsleep = isScreenAsleep
        snapshot.isLowPowerOrAsleep = isLowPower || isScreenAsleep
        broadcast()
    }

    public func handleSystemWake() {
        wakeRefreshTask?.cancel()
        wakeRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await self?.performWakeRefresh()
        }
    }

    private func performWakeRefresh() async {
        let now = nowProvider()
        await withTaskGroup(of: Void.self) { group in
            if !preferences.disabledSources.contains(.ocx), !isBackedOff(key: .ocxAccounts, now: now) {
                group.addTask { await self.refreshOcxAccounts(deepProbe: false) }
            }
            if !preferences.disabledSources.contains(.agy), !isBackedOff(key: .agyAccounts, now: now) {
                group.addTask { await self.refreshAgyAccounts() }
            }
        }
    }

    public func handleTimeZoneDidChange(activeRollingOcxQueries: [UsageQueryKey] = []) async {
        NSTimeZone.resetSystemTimeZone()
        let zone = agyTokenReader.effectiveTimeZone
        let moving = snapshot.calendarTimeZoneIdentifier != zone.identifier
        let running = Set(inFlightTasks.keys)
        var queries = Set(activeRollingOcxQueries)
        for range in UsageRange.allCases {
            let state = snapshot.usageState(for: range, surface: .all)
            if state.value != nil || state.isRefreshing {
                queries.insert(UsageQueryKey(range: range, surface: .all))
            }
        }
        queries.formUnion(snapshot.ocxUsageBySurface.keys)
        let hadAgy = !agyTokenFileCache.isEmpty || snapshot.agyTokenHistory.value != nil || running.contains(.agyTokenHistory)
        let hadLegacy = snapshot.codexHistory.value != nil || running.contains(.codexHistory)
        let hadCursor = snapshot.cursorHistory.value != nil || running.contains(.cursorHistory)
        let previous = snapshot.codexTokenHistory
        let hadRollouts = !codexRolloutFileCache.isEmpty || previous.value != nil || running.contains(.codexTokenHistory)

        if moving {
            for key in running {
                switch key {
                case .ocxUsage(let range, let surface):
                    queries.insert(UsageQueryKey(range: range, surface: surface))
                case .agyTokenHistory, .codexHistory, .codexTokenHistory, .cursorHistory:
                    break
                default:
                    continue
                }
                cancelRead(key)
            }
            codexLegacyRescanTask?.cancel()
            codexLegacyRescanTask = nil
            codexRolloutRescanTask?.cancel()
            codexRolloutRescanTask = nil
            snapshot.prepareCalendarChange(to: zone)
            agyTokenFileCache.removeAll()
            agyTokenTimeZoneIdentifier = nil
            let codexZone = codexRolloutReader.effectiveTimeZone
            codexRolloutTimeZoneIdentifier = codexZone.identifier
            if let summary = previous.value, summary.events != nil {
                snapshot.codexTokenHistory = previous
                snapshot.codexTokenHistory.isRefreshing = false
                snapshot.codexTokenHistory.value = summary.reaggregating(
                    cutoffDate: resolveRolloutCutoffDate(), timeZone: codexZone
                )
            }
            broadcast()
            persistSnapshot()
        }

        let refreshRollouts = hadRollouts && (previous.value?.events == nil || previous.lastError != nil
            || running.contains(.codexTokenHistory) || previous.value?.scanUpperBound != resolveRolloutCutoffDate())
        await withTaskGroup(of: Void.self) { group in
            if moving, hadAgy, !preferences.disabledSources.contains(.agy) {
                group.addTask { await self.refreshAgyTokenHistory(force: true) }
            }
            if moving, hadCursor, !preferences.disabledSources.contains(.cursor) {
                group.addTask { await self.refreshCursorHistory(force: true) }
            }
            if moving, !preferences.disabledSources.contains(.codex) {
                if hadLegacy, expectedCodexLegacyCutoffDate() != nil {
                    group.addTask { await self.refreshCodexLegacyHistory(force: true) }
                }
                if refreshRollouts {
                    group.addTask { await self.refreshCodexRolloutHistory(force: true) }
                }
            }
            guard !preferences.disabledSources.contains(.ocx) else { return }
            for query in queries {
                if moving { retryRecords[.ocxUsage(query.range, query.surface)] = nil }
                group.addTask {
                    await self.refreshOcxUsage(range: query.range, surface: query.surface, force: moving)
                }
            }
        }
    }

    public func loadCachedSnapshot() async {
        guard let cached = cacheStore.load() else { return }
        let previousCodexSummary = cached.codexTokenHistory.value
        let previousCodexTimeZoneIdentifier = cached.codexRolloutTimeZoneIdentifier
        Self.populateState(
            from: cached,
            preferences: preferences,
            currentTimeZone: agyTokenReader.effectiveTimeZone,
            codexTimeZone: codexRolloutReader.effectiveTimeZone,
            snapshot: &snapshot,
            lastHistoryStamps: &lastHistoryStamps,
            codexRolloutFileCache: &codexRolloutFileCache,
            codexRolloutTimeZoneIdentifier: &codexRolloutTimeZoneIdentifier,
            codexRolloutCutoffDate: &codexRolloutCutoffDate,
            agyTokenFileCache: &agyTokenFileCache,
            agyTokenTimeZoneIdentifier: &agyTokenTimeZoneIdentifier
        )
        snapshot.sourceAvailability = computeSynchronousAvailability(
            preferences: preferences,
            mockOcxBinaryMissing: mockOcxBinaryMissing,
            mockAgyBinaryMissing: mockAgyBinaryMissing
        )
        snapshot.applyingDisabledSources(preferences.disabledSources)
        codexLegacyRescanTask?.cancel()
        codexLegacyRescanTask = nil
        codexRolloutRescanTask?.cancel()
        codexRolloutRescanTask = nil
        broadcast()
        let codexChanged = snapshot.codexTokenHistory.value?.events != nil
            && (codexRolloutTimeZoneIdentifier != previousCodexTimeZoneIdentifier
                || snapshot.codexTokenHistory.value != previousCodexSummary)
        if codexChanged || !preferences.disabledSources.isEmpty {
            persistSnapshot()
        }
        if let cli = ocxClient as? OcxCLIClient, let all = snapshot.ocxUsageAll.value {
            await cli.restoreCalendarCache(from: all)
        }
    }

    private static func populateState(
        from cached: AppSnapshotCache,
        preferences: UserPreferences,
        currentTimeZone: TimeZone,
        codexTimeZone: TimeZone,
        snapshot: inout CoordinatorSnapshot,
        lastHistoryStamps: inout [RefreshSourceKey: HistoryFileStamp],
        codexRolloutFileCache: inout [String: CodexRolloutFileCacheEntry],
        codexRolloutTimeZoneIdentifier: inout String?,
        codexRolloutCutoffDate: inout Date?,
        agyTokenFileCache: inout [String: AgyTokenFileCacheEntry],
        agyTokenTimeZoneIdentifier: inout String?
    ) {
        let deepProbeCooldown = snapshot.deepProbeCooldownUntil
        let isLowPower = snapshot.isLowPowerOrAsleep
        snapshot = CoordinatorSnapshot.makeSnapshot(
            from: cached,
            preferences: preferences,
            currentTimeZone: currentTimeZone,
            codexTimeZone: codexTimeZone
        )
        snapshot.deepProbeCooldownUntil = deepProbeCooldown
        snapshot.isLowPowerOrAsleep = isLowPower

        let disabled = preferences.disabledSources
        lastHistoryStamps.removeAll()
        for key in [RefreshSourceKey.codexHistory, .codexTokenHistory, .claudeHistory, .agyHistory, .cursorHistory] {
            if !disabled.contains(key.sourceKind),
               let stamp = cached.historyFileStamps[key.storageKey] {
                lastHistoryStamps[key] = stamp.sanitized()
            }
        }
        let ocxDisabled = disabled.contains(.ocx)
        codexRolloutCutoffDate = ocxDisabled ? nil : cached.codexRolloutCutoffDate
        if !ocxDisabled,
           let ocxAll = snapshot.ocxUsageAll.value,
           let computed = CodexHistoryReader.resolveCutoffDate(
               ocxAll: ocxAll,
               fallbackWindowStart: snapshot.ocxUsageToday.value?.snapshotWindowStart,
               fallbackTimeZone: codexTimeZone
           ) {
            codexRolloutCutoffDate = computed
        }
        snapshot.lastKnownCodexCutoff = codexRolloutCutoffDate

        if !disabled.contains(.codex),
           CoordinatorSnapshot.isCodexRolloutCacheCompatible(cached, timeZone: codexTimeZone) {
            codexRolloutFileCache = cached.codexRolloutFileCache
            if let summary = snapshot.codexTokenHistory.value,
               summary.events != nil {
                if summary.cutoffDate != codexRolloutCutoffDate {
                    snapshot.codexTokenHistory.value = summary.reaggregating(
                        cutoffDate: codexRolloutCutoffDate,
                        timeZone: codexTimeZone
                    )
                }
                codexRolloutTimeZoneIdentifier = codexTimeZone.identifier
            } else {
                codexRolloutTimeZoneIdentifier = cached.codexRolloutTimeZoneIdentifier
            }
        } else {
            codexRolloutFileCache = [:]
            codexRolloutTimeZoneIdentifier = nil
            snapshot.codexTokenHistory = SourceFetchState(staleAfterSeconds: snapshot.codexTokenHistory.staleAfterSeconds)
        }
        if !disabled.contains(.agy),
           CoordinatorSnapshot.isAgyTokenCacheCompatible(cached, timeZone: currentTimeZone) {
            agyTokenFileCache = cached.agyTokenFileCache
            agyTokenTimeZoneIdentifier = cached.agyTokenTimeZoneIdentifier
        } else {
            agyTokenFileCache = [:]
            agyTokenTimeZoneIdentifier = nil
            snapshot.agyTokenHistory = SourceFetchState(staleAfterSeconds: snapshot.agyTokenHistory.staleAfterSeconds)
        }
    }

    public func startBackgroundLoop() {
        guard backgroundLoopTask == nil else { return }
        backgroundLoopTask = Task { [weak self] in
            await self?.runBackgroundLoop()
        }
    }

    public func stopBackgroundLoop() {
        backgroundLoopTask?.cancel()
        backgroundLoopTask = nil
        agyColdScanTask?.cancel()
        agyColdScanTask = nil
        wakeRefreshTask?.cancel()
        wakeRefreshTask = nil
        codexLegacyRescanTask?.cancel()
        codexLegacyRescanTask = nil
        codexRolloutRescanTask?.cancel()
        codexRolloutRescanTask = nil
    }

    private func runBackgroundLoop() async {
        await syncRunnerPathsIfNeeded()
        await probeAllSourceAvailability()
        broadcast()

        if !preferences.disabledSources.contains(.ocx) {
            _ = launchOcxAccountsIfIdle(deepProbe: false)
        }
        do {
            try await Task.sleep(for: .milliseconds(500))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        if !preferences.disabledSources.contains(.agy) {
            _ = launchAgyAccountsIfIdle()
        }

        if !preferences.disabledSources.contains(.agy),
           snapshot.agyTokenHistory.value == nil,
           agyColdScanTask == nil {
            agyColdScanTask = Task(priority: .utility) { [weak self] in
                await self?.refreshAgyTokenHistory(force: false)
            }
        }

        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                break
            }
            guard !Task.isCancelled else { break }
            _ = launchDueBackgroundRefreshes()
        }
    }

    private var backgroundPollMultiplier: Double {
        (isLowPower || isScreenAsleep) ? 2.0 : 1.0
    }

    @discardableResult
    func launchDueBackgroundRefreshes() -> [Task<Void, Never>] {
        let now = nowProvider()
        let multiplier = backgroundPollMultiplier
        let ocxInterval = preferences.ocxPollIntervalSeconds * multiplier
        let agyInterval = preferences.agyPollIntervalSeconds * multiplier

        var launched: [Task<Void, Never>] = []
        if !preferences.disabledSources.contains(.ocx),
           inFlightTasks[.ocxAccounts] == nil,
           isDueForBackgroundQuotaPoll(key: .ocxAccounts, source: .ocx, state: snapshot.ocxAccounts, interval: ocxInterval, now: now),
           let task = launchOcxAccountsIfIdle(deepProbe: false) {
            launched.append(task)
        }
        if !preferences.disabledSources.contains(.agy),
           inFlightTasks[.agyAccounts] == nil,
           isDueForBackgroundQuotaPoll(key: .agyAccounts, source: .agy, state: snapshot.agyPollingState, interval: agyInterval, now: now),
           let task = launchAgyAccountsIfIdle() {
            launched.append(task)
        }
        return launched
    }

    func performBackgroundPollTick() async {
        let launched = launchDueBackgroundRefreshes()
        for task in launched {
            await task.value
        }
    }

    public func onPanelOpened(activeTab: PanelTabKind, usageRange: UsageRange, surface: UsageSurface = .all) async {
        let now = nowProvider()
        let needOcx = !preferences.disabledSources.contains(.ocx) && (
            !snapshot.sourceAvailability.isQuotaActive(.ocx)
                || isDue(key: .ocxAccounts, state: snapshot.ocxAccounts, interval: preferences.ocxPollIntervalSeconds, now: now)
        )
        let needAgy = !preferences.disabledSources.contains(.agy) && (
            !snapshot.sourceAvailability.isQuotaActive(.agy)
                || isDue(key: .agyAccounts, state: snapshot.agyPollingState, interval: preferences.agyPollIntervalSeconds, now: now)
        )

        await withTaskGroup(of: Void.self) { group in
            if needOcx {
                group.addTask { await self.refreshOcxAccounts(deepProbe: false) }
            }
            if needAgy {
                group.addTask { await self.refreshAgyAccounts() }
            }
            group.addTask { await self.onTabSelected(activeTab, usageRange: usageRange, surface: surface) }
        }
    }

    public func onTabSelected(_ tab: PanelTabKind, usageRange: UsageRange, surface: UsageSurface = .all) async {
        let now = nowProvider()
        switch tab {
        case .quota:
            await withTaskGroup(of: Void.self) { group in
                if !preferences.disabledSources.contains(.ocx),
                   isDue(key: .ocxUsage(.today, .all), state: snapshot.ocxUsageToday, interval: 60, now: now) {
                    group.addTask { await self.refreshOcxUsage(range: .today, surface: .all) }
                }
                if !preferences.disabledSources.contains(.agy) {
                    group.addTask { await self.refreshAgyTokenHistory(force: false, minIntervalSeconds: 60) }
                }
            }
        case .usage:
            await onUsageRangeSelected(usageRange, surface: surface)
        }
    }

    public func onUsageRangeSelected(
        _ range: UsageRange,
        surface: UsageSurface = .all,
        expectedDetailGeneration: UInt64? = nil
    ) async {
        guard !Task.isCancelled else { return }
        if let expectedDetailGeneration {
            guard expectedDetailGeneration == detailGeneration else { return }
            detailOcxQuery = UsageQueryKey(range: range, surface: surface)
        }
        if surface != .all || expectedDetailGeneration != nil {
            await refreshOcxUsage(
                range: range,
                surface: surface,
                expectedDetailGeneration: expectedDetailGeneration,
                force: false
            )
            return
        }
        if range == .all {
            await refreshHistoryLazily(force: false)
            return
        }
        await refreshMergedUsage(range: range, manual: false)
    }

    private func refreshMergedUsage(range: UsageRange, manual: Bool) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await self.refreshOcxUsage(range: range, force: manual)
                if range == .all {
                    await self.refreshCodexSources(force: false)
                } else {
                    await self.refreshCodexRolloutHistory(force: false, usageRange: range)
                }
            }
            if !preferences.disabledSources.contains(.agy) {
                group.addTask { await self.refreshAgyTokenHistory(force: manual, minIntervalSeconds: 60) }
            }
            if !preferences.disabledSources.contains(.claude) {
                group.addTask { await self.refreshClaudeHistory(force: false) }
            }
        }
    }

    @discardableResult
    public func openDetailSession() -> UInt64 {
        detailGeneration &+= 1
        detailOcxQuery = nil
        return detailGeneration
    }

    public func onDetailWindowOpened() async {
        await refreshHistoryLazily(force: false)
    }

    public func clearDetailSurfaceCaches() {
        detailGeneration &+= 1
        detailOcxQuery = nil

        let surfaceKeys = inFlightTasks.keys.filter { key in
            if case .ocxUsage(_, let surface) = key, surface != .all {
                return true
            }
            return false
        }
        for key in surfaceKeys {
            inFlightTasks.removeValue(forKey: key)?.cancel()
            inFlightTaskTokens.removeValue(forKey: key)
            inFlightDetailGenerations.removeValue(forKey: key)
            activeUsageRefreshOwners.removeValue(forKey: key)
        }
        let ownerKeys = activeUsageRefreshOwners.keys.filter { key in
            if case .ocxUsage(_, let surface) = key, surface != .all {
                return true
            }
            return false
        }
        for key in ownerKeys {
            activeUsageRefreshOwners.removeValue(forKey: key)
        }

        guard !snapshot.ocxUsageBySurface.isEmpty else { return }
        snapshot.ocxUsageBySurface.removeAll()
        broadcast()
    }

    public func redetectTool(_ tool: ManagedTool) async -> ToolDiscoveryInfo {
        let sourceKind: DataSourceKind = switch tool {
        case .ocx: .ocx
        case .agy: .agy
        case .zstd: .codex
        }
        if preferences.disabledSources.contains(sourceKind) {
            return ToolDiscoveryInfo(tool: tool, resolvedPath: nil, method: .notFound)
        }
        await syncRunnerPathsIfNeeded()
        return await commandRunner.redetectTool(tool)
    }

    public func toolDiscoverySnapshot() async -> [ManagedTool: ToolDiscoveryInfo] {
        await syncRunnerPathsIfNeeded()
        let ocxInfo: ToolDiscoveryInfo
        if preferences.disabledSources.contains(.ocx) {
            ocxInfo = ToolDiscoveryInfo(tool: .ocx, resolvedPath: nil, method: .notFound)
        } else {
            ocxInfo = await commandRunner.discoveryInfo(for: .ocx)
        }
        let agyInfo: ToolDiscoveryInfo
        if preferences.disabledSources.contains(.agy) {
            agyInfo = ToolDiscoveryInfo(tool: .agy, resolvedPath: nil, method: .notFound)
        } else {
            agyInfo = await commandRunner.discoveryInfo(for: .agy)
        }
        let zstdInfo: ToolDiscoveryInfo
        if preferences.disabledSources.contains(.codex) {
            zstdInfo = ToolDiscoveryInfo(tool: .zstd, resolvedPath: nil, method: .notFound)
        } else {
            zstdInfo = await toolLocator.resolveWithInfo(.zstd)
        }
        return [.ocx: ocxInfo, .agy: agyInfo, .zstd: zstdInfo]
    }

    public func diagnosticsSnapshot() async -> DiagnosticsSnapshot {
        await syncRunnerPathsIfNeeded()
        await probeAllSourceAvailability()

        let availability = snapshot.sourceAvailability
        let codexState = availability.state(for: .codex)
        let claudeState = availability.state(for: .claude)
        let agyState = availability.state(for: .agy)
        let cursorState = availability.state(for: .cursor)

        let codexPath: String? = (codexState == .installed) ? codexReader.resolveDatabasePath() : nil
        let rolloutDiagItem: LocalFileDiagnosticItem
        if codexState == .installed {
            rolloutDiagItem = codexRolloutReader.diagnosticsFileItem(for: snapshot.codexTokenHistory.value)
        } else {
            rolloutDiagItem = CodexRolloutReader.inactiveDiagnosticsFileItem(availability: codexState)
        }
        let claudePath = claudeReader.resolvedFilePath
        let agyHistoryPath = agyHistoryReader.resolvedDatabasePath
        let agyTokenDirs: [String] = (agyState == .installed && agyTokenReader.isRootInstalled) ? agyTokenReader.resolvedDirectories : []
        let agyHistoryAvailable = agyState == .installed && agyHistoryReader.isRootInstalled
        let agyTokenAvailable = agyState == .installed && agyTokenReader.isRootInstalled
        let cursorStatePath = cursorReader.resolvedStateVscdbPath
        let cursorTrackPath = cursorReader.resolvedAiTrackingDbPath
        let cacheFilePath = cacheStore.fileURL.path

        let localFiles = await Task.detached(priority: .utility) {
            Self.collectLocalFileDiagnostics(
                codexAvailability: codexState,
                codexPath: codexPath,
                codexRolloutItem: rolloutDiagItem,
                claudeAvailability: claudeState,
                claudePath: claudePath,
                agyHistoryAvailability: agyState == .disabled ? .disabled : (agyHistoryAvailable ? .installed : .notInstalled),
                agyHistoryPath: agyHistoryPath,
                agyTokenAvailability: agyState == .disabled ? .disabled : (agyTokenAvailable ? .installed : .notInstalled),
                agyTokenDirs: agyTokenDirs,
                cursorAvailability: cursorState,
                cursorStatePath: cursorStatePath,
                cursorTrackPath: cursorTrackPath,
                cacheFilePath: cacheFilePath
            )
        }.value

        let discovery = await toolDiscoverySnapshot()
        let ocxInfo = discovery[.ocx] ?? ToolDiscoveryInfo(tool: .ocx, resolvedPath: nil, method: .notFound)
        let agyInfo = discovery[.agy] ?? ToolDiscoveryInfo(tool: .agy, resolvedPath: nil, method: .notFound)
        let zstdInfo = discovery[.zstd] ?? ToolDiscoveryInfo(tool: .zstd, resolvedPath: nil, method: .notFound)
        let now = nowProvider()
        let sources = buildSourceDiagnostics(now: now)
        return DiagnosticsSnapshot(
            ocxTool: ocxInfo,
            agyTool: agyInfo,
            zstdTool: zstdInfo,
            localFiles: localFiles,
            sources: sources,
            generatedAt: now
        )
    }

    public func refreshNow(
        deepProbe: Bool = false,
        activeTab: PanelTabKind? = nil,
        visibleUsageRange: UsageRange? = nil,
        visibleUsageSurface: UsageSurface = .all,
        includeHistory: Bool = false
    ) async {
        await probeAllSourceAvailability()
        let range = visibleUsageRange ?? (activeTab == .usage ? UsageRange.today : nil)
        await withTaskGroup(of: Void.self) { group in
            if !preferences.disabledSources.contains(.ocx) {
                group.addTask {
                    await self.refreshOcxAccounts(deepProbe: deepProbe)
                }
            }
            if !preferences.disabledSources.contains(.agy) {
                group.addTask {
                    await self.refreshAgyAccounts()
                }
            }
            if !preferences.disabledSources.contains(.ocx), activeTab != nil, range != .today {
                group.addTask {
                    await self.refreshOcxUsage(range: .today, surface: visibleUsageSurface)
                }
            }
            if includeHistory {
                group.addTask { await self.refreshHistoryLazily(force: true) }
            } else if activeTab == .quota, range == nil, !preferences.disabledSources.contains(.agy) {
                group.addTask { await self.refreshAgyTokenHistory(force: true) }
            }
            if let range {
                if !includeHistory && visibleUsageSurface == .all {
                    group.addTask { await self.refreshMergedUsage(range: range, manual: true) }
                } else if range != .all || visibleUsageSurface != .all {
                    group.addTask { await self.refreshOcxUsage(range: range, surface: visibleUsageSurface) }
                }
            }
        }
    }

    public func refreshSource(_ key: RefreshSourceKey) async {
        guard !preferences.disabledSources.contains(key.sourceKind) else { return }
        await syncRunnerPathsIfNeeded()
        switch key {
        case .ocxAccounts:
            await refreshOcxAccounts(deepProbe: false)
        case .agyAccounts:
            await refreshAgyAccounts()
        case .ocxUsage(let range, let surface):
            await refreshOcxUsage(range: range, surface: surface)
            if range == .all && surface == .all && !preferences.disabledSources.contains(.codex) {
                await refreshCodexSources(force: false)
            }
        case .codexHistory:
            if currentExpectedCodexCutoffDate() == nil, !preferences.disabledSources.contains(.ocx) {
                await refreshOcxUsage(range: .all, surface: .all)
            }
            await refreshCodexLegacyHistory(force: true)
        case .codexTokenHistory:
            await refreshCodexRolloutHistory(force: true)
        case .claudeHistory:
            await refreshClaudeHistory(force: true)
        case .agyHistory:
            await refreshAgyHistory(force: true)
        case .agyTokenHistory:
            await refreshAgyTokenHistory(force: true)
        case .cursorHistory:
            await refreshCursorHistory(force: true)
        }
    }

    public func refreshQuotaSources(deepProbe: Bool = false) async {
        await probeAllSourceAvailability()
        await withTaskGroup(of: Void.self) { group in
            if !preferences.disabledSources.contains(.ocx) {
                group.addTask { await self.refreshOcxAccounts(deepProbe: deepProbe) }
            }
            if !preferences.disabledSources.contains(.agy) {
                group.addTask { await self.refreshAgyAccounts() }
            }
        }
    }

    public func refreshOcxAccounts(deepProbe: Bool = false) async {
        guard !preferences.disabledSources.contains(.ocx) else { return }
        if let existing = inFlightTasks[.ocxAccounts] {
            if deepProbe && !ocxInFlightIsDeepProbe && snapshot.deepProbeCooldownRemaining(now: nowProvider()) <= 0 {
                pendingDeepProbeRequested = true
            }
            await existing.value
            guard !preferences.disabledSources.contains(.ocx) else { return }
            if deepProbe || pendingDeepProbeRequested {
                if pendingDeepProbeRequested && inFlightTasks[.ocxAccounts] == nil {
                    let canRunDeep = snapshot.deepProbeCooldownRemaining(now: nowProvider()) <= 0
                    pendingDeepProbeRequested = false
                    if canRunDeep {
                        await launchAndAwaitOcxAccountsRefresh(deepProbe: true)
                    }
                } else if let followUp = inFlightTasks[.ocxAccounts] {
                    await followUp.value
                }
            }
            return
        }

        let effectiveRefresh = deepProbe && snapshot.deepProbeCooldownRemaining(now: nowProvider()) <= 0
        pendingDeepProbeRequested = false
        await launchAndAwaitOcxAccountsRefresh(deepProbe: effectiveRefresh)
    }

    private func launchAndAwaitOcxAccountsRefresh(deepProbe: Bool) async {
        if let task = launchOcxAccountsIfIdle(deepProbe: deepProbe) {
            await task.value
        }
    }

    private func launchOcxAccountsIfIdle(deepProbe: Bool) -> Task<Void, Never>? {
        guard !preferences.disabledSources.contains(.ocx),
              inFlightTasks[.ocxAccounts] == nil else {
            return nil
        }
        if deepProbe {
            snapshot.deepProbeCooldownUntil = nowProvider().addingTimeInterval(Self.deepProbeCooldownSeconds)
            broadcast()
        }
        let token = UUID()
        ocxInFlightIsDeepProbe = deepProbe
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performOcxAccountsRefresh(deepProbe: deepProbe, token: token)
            await self.finishInFlightOcxAccounts(token: token)
        }
        inFlightTasks[.ocxAccounts] = task
        inFlightTaskTokens[.ocxAccounts] = token
        inFlightSourceGenerations[.ocxAccounts] = sourceGeneration(for: .ocx)
        return task
    }

    private func finishInFlightOcxAccounts(token: UUID) {
        if inFlightTaskTokens[.ocxAccounts] == token {
            inFlightTasks[.ocxAccounts] = nil
            inFlightTaskTokens[.ocxAccounts] = nil
            inFlightSourceGenerations[.ocxAccounts] = nil
            ocxInFlightIsDeepProbe = false
        }
    }

    private func performOcxAccountsRefresh(deepProbe: Bool, token: UUID) async {
        guard isTaskActive(key: .ocxAccounts, token: token) else { return }
        let availability = await probeSourceAvailability(for: .ocx, forRefresh: true)
        guard isTaskActive(key: .ocxAccounts, token: token) else { return }
        guard availability == .installed else {
            broadcast()
            persistSnapshot()
            return
        }
        await syncRunnerPathsIfNeeded()
        guard isTaskActive(key: .ocxAccounts, token: token) else { return }
        snapshot.ocxAccounts.isRefreshing = true
        broadcast()
        let started = DispatchTime.now().uptimeNanoseconds
        do {
            let accounts = try await ocxClient.fetchAccounts(refresh: deepProbe)
            guard isTaskActive(key: .ocxAccounts, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            mockOcxBinaryMissing = false
            snapshot.sourceAvailability.availability[.ocx] = .installed
            snapshot.ocxAccounts.value = accounts
            snapshot.ocxAccounts.fetchedAt = nowProvider()
            snapshot.ocxAccounts.lastError = nil
            snapshot.ocxAccounts.lastDurationMs = durationMs
            recordSuccess(for: .ocxAccounts)
        } catch is CancellationError {
            guard isTaskOwned(key: .ocxAccounts, token: token) else { return }
        } catch let err as SourceError {
            guard isTaskActive(key: .ocxAccounts, token: token) else { return }
            if case .binaryNotFound = err {
                markOcxBinaryNotInstalled()
                snapshot.ocxAccounts.isRefreshing = false
                broadcast()
                persistSnapshot()
                return
            }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.ocxAccounts.lastError = err
            snapshot.ocxAccounts.lastDurationMs = durationMs
            recordFailure(for: .ocxAccounts, baseDelay: preferences.ocxPollIntervalSeconds * backgroundPollMultiplier)
        } catch {
            guard isTaskActive(key: .ocxAccounts, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.ocxAccounts.lastError = .decodeFailed(summary: TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
            snapshot.ocxAccounts.lastDurationMs = durationMs
            recordFailure(for: .ocxAccounts, baseDelay: preferences.ocxPollIntervalSeconds * backgroundPollMultiplier)
        }
        guard isTaskOwned(key: .ocxAccounts, token: token) else { return }
        snapshot.ocxAccounts.isRefreshing = false
        broadcast()
        persistSnapshot()
    }

    public func refreshAgyAccounts() async {
        guard !preferences.disabledSources.contains(.agy) else { return }
        await awaitOrLaunch(key: .agyAccounts) { token in
            await self.performAgyAccountsRefresh(token: token)
        }
    }

    private func launchAgyAccountsIfIdle() -> Task<Void, Never>? {
        guard !preferences.disabledSources.contains(.agy),
              inFlightTasks[.agyAccounts] == nil else {
            return nil
        }
        let token = UUID()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performAgyAccountsRefresh(token: token)
            await self.clearInFlightTask(for: .agyAccounts, token: token)
        }
        inFlightTasks[.agyAccounts] = task
        inFlightTaskTokens[.agyAccounts] = token
        inFlightSourceGenerations[.agyAccounts] = sourceGeneration(for: .agy)
        return task
    }

    private func performAgyAccountsRefresh(token: UUID) async {
        guard isTaskActive(key: .agyAccounts, token: token) else { return }
        _ = await probeSourceAvailability(for: .agy, forRefresh: true)
        guard isTaskActive(key: .agyAccounts, token: token) else { return }
        guard snapshot.sourceAvailability.isQuotaActive(.agy) else {
            broadcast()
            persistSnapshot()
            return
        }
        await syncRunnerPathsIfNeeded()
        guard isTaskActive(key: .agyAccounts, token: token) else { return }
        let extraAccounts = agyAccountDiscovery.extraAccounts()
        var extraStates: [String: SourceFetchState<[QuotaAccount]>] = [:]
        for account in extraAccounts {
            var state = snapshot.agyExtraAccounts[account.name] ?? SourceFetchState()
            state.staleAfterSeconds = snapshot.agyAccounts.staleAfterSeconds
            state.isRefreshing = true
            extraStates[account.name] = state
        }
        snapshot.agyExtraAccounts = extraStates
        snapshot.agyAccounts.isRefreshing = true
        broadcast()

        let client = agyClient
        let targets = [AgyQuotaTarget.primary] + extraAccounts.map(AgyQuotaTarget.extra)
        let discovery = agyAccountDiscovery
        let identities = AgyAccountIdentity.resolve(
            accounts: targets.map(\.accountName),
            planRecord: { accountName in
                discovery.planRecord(forAccount: accountName, discoveredAccounts: extraAccounts)
            }
        )
        var pendingTargets = targets.makeIterator()
        var anyAccountSucceeded = false
        var primaryBinaryMissing = false
        await withTaskGroup(of: AgyQuotaOutcome.self) { group in
            for _ in 0..<Self.maxConcurrentAgyQuotaQueries {
                guard let target = pendingTargets.next() else { break }
                let identity = identities[target.accountName]
                group.addTask { await Self.fetchAgyQuota(for: target, identity: identity, client: client) }
            }
            while let outcome = await group.next() {
                guard isTaskActive(key: .agyAccounts, token: token) else {
                    group.cancelAll()
                    return
                }
                if case .success = outcome.result {
                    anyAccountSucceeded = true
                } else if case .primary = outcome.target,
                          case .failure(let err) = outcome.result,
                          case .binaryNotFound = err {
                    primaryBinaryMissing = true
                }
                applyAgyQuotaOutcome(outcome)
                broadcast()
                if let target = pendingTargets.next() {
                    let identity = identities[target.accountName]
                    group.addTask { await Self.fetchAgyQuota(for: target, identity: identity, client: client) }
                }
            }
        }

        guard isTaskActive(key: .agyAccounts, token: token) else { return }
        if anyAccountSucceeded {
            mockAgyBinaryMissing = false
            snapshot.sourceAvailability.agyQuotaToolInstalled = true
            snapshot.sourceAvailability.availability[.agy] = .installed
            recordSuccess(for: .agyAccounts)
        } else if primaryBinaryMissing {
            markAgyQuotaBinaryNotInstalled()
            broadcast()
        } else {
            recordFailure(for: .agyAccounts, baseDelay: preferences.agyPollIntervalSeconds * backgroundPollMultiplier)
        }
        persistSnapshot()
    }

    private static func fetchAgyQuota(
        for target: AgyQuotaTarget,
        identity: AgyAccountIdentity?,
        client: any AgyDataClient
    ) async -> AgyQuotaOutcome {
        let started = DispatchTime.now().uptimeNanoseconds
        let result: Result<[QuotaAccount], SourceError>
        do {
            let accounts: [QuotaAccount]
            switch target {
            case .primary:
                accounts = try await client.fetchAccounts()
            case .extra(let account):
                accounts = try await client.fetchAccounts(for: account)
            }
            result = .success(identity.map { AgyQuotaMapper.applying($0, to: accounts) } ?? accounts)
        } catch let err as SourceError {
            result = .failure(err)
        } catch {
            result = .failure(.decodeFailed(summary: TextSanitizer.sanitizeErrorSummary(error.localizedDescription)))
        }
        let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
        return AgyQuotaOutcome(target: target, result: result, durationMs: durationMs)
    }

    private func applyAgyQuotaOutcome(_ outcome: AgyQuotaOutcome) {
        switch outcome.target {
        case .primary:
            snapshot.agyAccounts = applying(outcome, to: snapshot.agyAccounts)
        case .extra(let account):
            snapshot.agyExtraAccounts[account.name] = applying(outcome, to: snapshot.agyExtraAccounts[account.name] ?? SourceFetchState())
        }
    }

    private func applying(_ outcome: AgyQuotaOutcome, to state: SourceFetchState<[QuotaAccount]>) -> SourceFetchState<[QuotaAccount]> {
        var updated = state
        switch outcome.result {
        case .success(let accounts):
            updated.value = accounts
            updated.fetchedAt = nowProvider()
            updated.lastError = nil
        case .failure(let error):
            updated.lastError = error
        }
        updated.lastDurationMs = outcome.durationMs
        updated.isRefreshing = false
        return updated
    }

    public func refreshOcxUsage(
        range: UsageRange,
        surface: UsageSurface = .all,
        expectedDetailGeneration: UInt64? = nil,
        force: Bool = true
    ) async {
        guard !preferences.disabledSources.contains(.ocx) else { return }
        let startSourceGen = sourceGeneration(for: .ocx)
        await syncRunnerPathsIfNeeded()
        guard !Task.isCancelled,
              !preferences.disabledSources.contains(.ocx),
              sourceGeneration(for: .ocx) == startSourceGen else {
            return
        }
        if let expectedDetailGeneration {
            guard expectedDetailGeneration == detailGeneration else { return }
            if !force, let detailOcxQuery, detailOcxQuery != UsageQueryKey(range: range, surface: surface) {
                return
            }
        }
        let key = RefreshSourceKey.ocxUsage(range, surface)
        let startDetailGen = expectedDetailGeneration ?? detailGeneration

        if surface != .all,
           let existing = inFlightTasks[key],
           let existingGen = inFlightDetailGenerations[key],
           existingGen != startDetailGen {
            existing.cancel()
            inFlightTasks.removeValue(forKey: key)
            inFlightTaskTokens.removeValue(forKey: key)
            inFlightSourceGenerations.removeValue(forKey: key)
            inFlightDetailGenerations.removeValue(forKey: key)
            activeUsageRefreshOwners.removeValue(forKey: key)
        }

        if let existing = inFlightTasks[key] {
            await existing.value
            return
        }
        if !force {
            let ttl: TimeInterval
            switch range {
            case .today: ttl = 60
            case .sevenDays, .thirtyDays: ttl = 180
            case .all: ttl = 600
            }
            let state = snapshot.usageState(for: range, surface: surface)
            guard isDue(key: key, state: state, interval: ttl, now: nowProvider()) else { return }
        }

        let token = UUID()
        inFlightDetailGenerations[key] = startDetailGen
        let task = Task {
            await self.performOcxUsageRefresh(
                range: range,
                surface: surface,
                startDetailGeneration: startDetailGen,
                ownerToken: token
            )
            self.clearInFlightTask(for: key, token: token)
        }
        inFlightTasks[key] = task
        inFlightTaskTokens[key] = token
        inFlightSourceGenerations[key] = startSourceGen
        await task.value
    }

    private func performOcxUsageRefresh(
        range: UsageRange,
        surface: UsageSurface,
        startDetailGeneration: UInt64,
        ownerToken: UUID
    ) async {
        let key = RefreshSourceKey.ocxUsage(range, surface)
        guard isTaskActive(key: key, token: ownerToken) else { return }
        if surface != .all && detailGeneration != startDetailGeneration {
            return
        }
        let availability = await probeSourceAvailability(for: .ocx, forRefresh: true)
        guard isTaskActive(key: key, token: ownerToken) else { return }
        if surface != .all && detailGeneration != startDetailGeneration {
            return
        }
        guard availability == .installed else {
            broadcast()
            if surface == .all {
                persistSnapshot()
            }
            return
        }
        activeUsageRefreshOwners[key] = ownerToken
        setUsageRefreshing(range: range, surface: surface, refreshing: true)
        broadcast()
        let started = DispatchTime.now().uptimeNanoseconds
        let queryTimeZone = agyTokenReader.effectiveTimeZone
        do {
            let report = try await ocxClient.fetchUsage(range: range, surface: surface, timeZone: queryTimeZone)
            guard isTaskActive(key: key, token: ownerToken) else { return }
            if surface == .all || detailGeneration == startDetailGeneration {
                mockOcxBinaryMissing = false
                snapshot.sourceAvailability.availability[.ocx] = .installed
                let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
                setUsageSuccess(range: range, surface: surface, report: report, queryTimeZone: queryTimeZone, durationMs: durationMs)
                recordSuccess(for: key)
            }
        } catch is CancellationError {
            guard isTaskOwned(key: key, token: ownerToken) else { return }
        } catch let err as SourceError {
            guard isTaskActive(key: key, token: ownerToken) else { return }
            if case .binaryNotFound = err {
                if activeUsageRefreshOwners[key] == ownerToken {
                    activeUsageRefreshOwners[key] = nil
                }
                markOcxBinaryNotInstalled()
                broadcast()
                if surface == .all {
                    persistSnapshot()
                }
                return
            }
            if surface == .all || detailGeneration == startDetailGeneration {
                let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
                setUsageFailure(range: range, surface: surface, error: err, durationMs: durationMs)
                recordFailure(for: key)
            }
        } catch {
            guard isTaskActive(key: key, token: ownerToken) else { return }
            if surface == .all || detailGeneration == startDetailGeneration {
                let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
                setUsageFailure(
                    range: range,
                    surface: surface,
                    error: .decodeFailed(summary: TextSanitizer.sanitizeErrorSummary(error.localizedDescription)),
                    durationMs: durationMs
                )
                recordFailure(for: key)
            }
        }
        guard isTaskOwned(key: key, token: ownerToken) else { return }
        if activeUsageRefreshOwners[key] == ownerToken {
            activeUsageRefreshOwners[key] = nil
            clearUsageRefreshingIfPresent(range: range, surface: surface)
        }
        broadcast()
        if surface == .all {
            persistSnapshot()
        }
    }

    public func refreshHistoryLazily(force: Bool) async {
        await probeAllSourceAvailability()
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await self.refreshOcxUsage(range: .all, force: force)
                await self.refreshCodexSources(force: force)
            }
            if !preferences.disabledSources.contains(.claude) {
                group.addTask { await self.refreshClaudeHistory(force: force) }
            }
            if !preferences.disabledSources.contains(.agy) {
                group.addTask { await self.refreshAgyHistory(force: force) }
                group.addTask { await self.refreshAgyTokenHistory(force: force) }
            }
            if !preferences.disabledSources.contains(.cursor) {
                group.addTask { await self.refreshCursorHistory(force: force) }
            }
        }
    }

    private func refreshCodexSources(force: Bool) async {
        guard !preferences.disabledSources.contains(.codex) else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.refreshCodexLegacyHistory(force: force) }
            group.addTask { await self.refreshCodexRolloutHistory(force: force) }
        }
    }

    private func computeCodexCutoff(ocxAll: UsageReport?, ocxToday: UsageReport?) -> Date? {
        CodexHistoryReader.resolveCutoffDate(
            ocxAll: ocxAll,
            fallbackWindowStart: ocxToday?.snapshotWindowStart,
            fallbackTimeZone: codexReader.effectiveTimeZone
        )
    }

    private func currentExpectedCodexCutoffDate() -> Date? {
        guard !preferences.disabledSources.contains(.ocx),
              snapshot.sourceAvailability.isActive(.ocx) else {
            return nil
        }
        return computeCodexCutoff(ocxAll: snapshot.ocxUsageAll.value, ocxToday: snapshot.ocxUsageToday.value)
            ?? codexRolloutCutoffDate
            ?? snapshot.lastKnownCodexCutoff
    }

    private func resolveRolloutCutoffDate() -> Date? {
        guard !preferences.disabledSources.contains(.ocx),
              snapshot.sourceAvailability.isActive(.ocx) else {
            return nil
        }
        return OverviewReport.resolveCodexCutoff(
            ocxAll: snapshot.ocxUsageAll.value,
            fallbackWindowStart: snapshot.ocxUsageToday.value?.snapshotWindowStart,
            fallbackCutoff: codexRolloutCutoffDate ?? snapshot.lastKnownCodexCutoff,
            timeZone: codexRolloutReader.effectiveTimeZone
        )
    }

    private func expectedCodexLegacyCutoffDate() -> Date? {
        if let expected = currentExpectedCodexCutoffDate() {
            return expected
        }
        if !snapshot.sourceAvailability.isActive(.ocx) || preferences.disabledSources.contains(.ocx) {
            return Date.distantFuture
        }
        return nil
    }

    private func refreshCodexLegacyHistory(force: Bool) async {
        guard !preferences.disabledSources.contains(.codex) else { return }
        guard await probeSourceAvailability(for: .codex, forRefresh: true) == .installed else {
            if !preferences.disabledSources.contains(.codex) {
                broadcast()
            }
            return
        }
        guard !preferences.disabledSources.contains(.codex) else { return }
        let currentStamp = HistoryFileStamp(
            path: codexReader.resolveDatabasePath(),
            modificationDate: codexReader.modificationDate()
        )
        let cutoff = expectedCodexLegacyCutoffDate()

        if !force {
            let now = nowProvider()
            if isBackedOff(key: .codexHistory, now: now) {
                return
            }
            let cutoffChanged = (cutoff != nil && cutoff != snapshot.codexHistory.value?.cutoffDate)
            if !cutoffChanged,
               handleUnchangedLocalHistoryIfEligible(
                   force: false,
                   key: .codexHistory,
                   state: snapshot.codexHistory,
                   currentStamp: currentStamp
               ) {
                return
            }
        }

        await awaitOrLaunch(key: .codexHistory) { token in
            await self.performCodexLegacyHistoryRefresh(currentStamp: currentStamp, token: token)
        }
    }

    private func refreshCodexRolloutHistory(force: Bool, usageRange: UsageRange? = nil) async {
        guard !preferences.disabledSources.contains(.codex) else { return }
        let generation = sourceGeneration(for: .codex)
        guard await probeSourceAvailability(for: .codex, forRefresh: true) == .installed else {
            if !preferences.disabledSources.contains(.codex) {
                broadcast()
            }
            return
        }
        if usageRange != nil, snapshot.sourceAvailability.isActive(.ocx) {
            await refreshOcxUsage(range: .all, force: false)
        }
        guard !Task.isCancelled, sourceGeneration(for: .codex) == generation else { return }
        if let usageRange, let cutoff = resolveRolloutCutoffDate() {
            let timeZone = codexRolloutReader.effectiveTimeZone
            if let day = UsageMerger.allowedDayStrings(for: usageRange, now: nowProvider(), timeZone: timeZone).min(),
               let start = TimestampNormalizer.startOfDay(dateString: day, timeZone: timeZone),
               cutoff <= start {
                return
            }
        }
        await awaitOrLaunch(key: .codexTokenHistory) { token in
            await self.refreshCodexRolloutIfNeeded(force: force, token: token)
        }
    }

    private func refreshCodexRolloutIfNeeded(force: Bool, token: UUID) async {
        guard isTaskActive(key: .codexTokenHistory, token: token) else { return }
        let currentStamp = HistoryFileStamp(
            path: codexReader.resolveDatabasePath(),
            modificationDate: codexReader.modificationDate()
        )

        if !force {
            let cutoff = resolveRolloutCutoffDate()
            let rolloutStatus = await checkCodexRolloutStatus(cutoffDate: cutoff, currentStamp: currentStamp)
            guard isTaskActive(key: .codexTokenHistory, token: token) else { return }
            let latestCutoff = resolveRolloutCutoffDate()
            if case .reload = rolloutStatus {
            } else if latestCutoff == cutoff {
                var didUpdate = false
                if let existing = snapshot.codexTokenHistory.value,
                   existing.events != nil,
                   (existing.cutoffDate != latestCutoff || codexRolloutTimeZoneIdentifier != codexRolloutReader.effectiveTimeZone.identifier) {
                    snapshot.codexTokenHistory.value = existing.reaggregating(
                        cutoffDate: latestCutoff,
                        timeZone: codexRolloutReader.effectiveTimeZone
                    )
                    codexRolloutTimeZoneIdentifier = codexRolloutReader.effectiveTimeZone.identifier
                    didUpdate = true
                }
                if case .unchangedVerified(let verifiedAt) = rolloutStatus {
                    snapshot.codexTokenHistory.fetchedAt = verifiedAt
                    lastHistoryStamps[.codexTokenHistory] = currentStamp
                    didUpdate = true
                }
                if didUpdate {
                    broadcast()
                    persistSnapshot()
                }
                return
            }
        }

        await performCodexRolloutHistoryRefresh(currentStamp: currentStamp, token: token)
    }

    private func checkCodexRolloutStatus(cutoffDate: Date?, currentStamp: HistoryFileStamp) async -> LocalHistoryCheckResult {
        let now = nowProvider()
        if isBackedOff(key: .codexTokenHistory, now: now) {
            return .throttledOrBackedOff
        }
        guard let summary = snapshot.codexTokenHistory.value,
              snapshot.codexTokenHistory.lastError == nil,
              !summary.hasPartialFailure,
              let fetchedAt = snapshot.codexTokenHistory.fetchedAt else {
            return .reload
        }
        if let cutoffDate, let scanUpper = summary.scanUpperBound, cutoffDate != scanUpper {
            return .reload
        }
        if cutoffDate == nil && summary.scanUpperBound != nil {
            return .reload
        }
        if summary.events == nil && summary.cutoffDate != cutoffDate {
            return .reload
        }
        let age = now.timeIntervalSince(fetchedAt)
        guard age > 300 else { return .throttledOrBackedOff }
        if let previousStamp = lastHistoryStamps[.codexTokenHistory], currentStamp != previousStamp {
            return .reload
        }
        let needsRescan = await codexRolloutReader.needsRescan(
            cutoffDate: cutoffDate,
            cachedEntries: codexRolloutFileCache,
            summary: summary
        )
        return needsRescan ? .reload : .unchangedVerified(now: nowProvider())
    }

    private func scheduleCodexLegacyRescan() {
        codexLegacyRescanTask?.cancel()
        codexLegacyRescanTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await self.refreshCodexLegacyHistory(force: false)
        }
    }

    private func scheduleCodexRolloutRescan() {
        codexRolloutRescanTask?.cancel()
        codexRolloutRescanTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await self.refreshCodexRolloutHistory(force: false)
        }
    }

    private func performCodexLegacyHistoryRefresh(currentStamp: HistoryFileStamp, token: UUID) async {
        guard isTaskActive(key: .codexHistory, token: token) else { return }
        let availability = await probeSourceAvailability(for: .codex, forRefresh: true)
        guard isTaskActive(key: .codexHistory, token: token) else { return }
        guard availability == .installed else {
            broadcast()
            return
        }
        snapshot.codexHistory.isRefreshing = true
        broadcast()
        let started = DispatchTime.now().uptimeNanoseconds

        let resolvedCutoff = expectedCodexLegacyCutoffDate()

        guard let cutoff = resolvedCutoff else {
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            let err = snapshot.ocxUsageAll.lastError ?? .decodeFailed(summary: "missing Codex split cutoff")
            snapshot.codexHistory.lastError = err
            snapshot.codexHistory.lastDurationMs = durationMs
            recordFailure(for: .codexHistory)
            snapshot.codexHistory.isRefreshing = false
            broadcast()
            persistSnapshot()
            return
        }

        do {
            let summary = try codexReader.readSummary(cutoffDate: cutoff)
            guard isTaskActive(key: .codexHistory, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.codexHistory.value = summary
            snapshot.codexHistory.fetchedAt = nowProvider()
            snapshot.codexHistory.lastError = nil
            snapshot.codexHistory.lastDurationMs = durationMs
            lastHistoryStamps[.codexHistory] = currentStamp
            recordSuccess(for: .codexHistory)
        } catch is CancellationError {
            guard isTaskOwned(key: .codexHistory, token: token) else { return }
        } catch let err as SourceError {
            guard isTaskActive(key: .codexHistory, token: token) else { return }
            snapshot.codexHistory.lastError = err
            snapshot.codexHistory.lastDurationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            recordFailure(for: .codexHistory)
        } catch {
            guard isTaskActive(key: .codexHistory, token: token) else { return }
            snapshot.codexHistory.lastError = .decodeFailed(summary: TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
            snapshot.codexHistory.lastDurationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            recordFailure(for: .codexHistory)
        }

        guard isTaskOwned(key: .codexHistory, token: token) else { return }
        snapshot.codexHistory.isRefreshing = false
        broadcast()
        persistSnapshot()
    }

    private func performCodexRolloutHistoryRefresh(currentStamp: HistoryFileStamp, token: UUID) async {
        guard isTaskActive(key: .codexTokenHistory, token: token) else { return }
        let availability = await probeSourceAvailability(for: .codex, forRefresh: true)
        guard isTaskActive(key: .codexTokenHistory, token: token) else { return }
        guard availability == .installed else {
            broadcast()
            return
        }
        snapshot.codexTokenHistory.isRefreshing = true
        broadcast()
        let started = DispatchTime.now().uptimeNanoseconds

        let scanCutoff = resolveRolloutCutoffDate()
        let previousCache = codexRolloutFileCache
        enum RolloutStepOutcome {
            case success(CodexRolloutScanResult)
            case sourceError(SourceError)
            case cancelled
        }
        let outcome: RolloutStepOutcome
        do {
            let scanResult = try await codexRolloutReader.scan(
                cutoffDate: scanCutoff,
                cachedEntries: previousCache
            )
            outcome = .success(scanResult)
        } catch let err as SourceError {
            outcome = .sourceError(err)
        } catch is CancellationError {
            outcome = .cancelled
        } catch {
            outcome = .sourceError(.decodeFailed(summary: TextSanitizer.sanitizeErrorSummary(error.localizedDescription)))
        }

        let rolloutDurationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
        switch outcome {
        case .cancelled:
            guard isTaskOwned(key: .codexTokenHistory, token: token) else { return }
            snapshot.codexTokenHistory.lastDurationMs = rolloutDurationMs
            snapshot.codexTokenHistory.isRefreshing = false
            broadcast()
            return

        case .success(let scanResult):
            guard isTaskActive(key: .codexTokenHistory, token: token) else { return }
            let latestCutoff = resolveRolloutCutoffDate()
            let effectiveSummary = scanResult.summary.reaggregating(
                cutoffDate: latestCutoff,
                timeZone: codexRolloutReader.effectiveTimeZone
            )
            codexRolloutFileCache = scanResult.updatedCache
            codexRolloutTimeZoneIdentifier = codexRolloutReader.effectiveTimeZone.identifier
            snapshot.codexTokenHistory.value = effectiveSummary
            snapshot.codexTokenHistory.lastDurationMs = rolloutDurationMs

            if scanResult.summary.hasPartialFailure {
                let otherFailedCount = scanResult.summary.failedFileCount
                    + scanResult.summary.overLimitFileCount
                    + scanResult.summary.timedOutFileCount
                    + scanResult.summary.missingFileCount
                if scanResult.summary.missingZstdFileCount > 0 && otherFailedCount == 0 {
                    snapshot.codexTokenHistory.lastError = .binaryNotFound(tool: "zstd")
                } else {
                    var reasons: [String] = []
                    if scanResult.summary.missingFileCount > 0 {
                        reasons.append("missing \(scanResult.summary.missingFileCount)")
                    }
                    if scanResult.summary.missingZstdFileCount > 0 {
                        reasons.append("missing zstd \(scanResult.summary.missingZstdFileCount)")
                    }
                    if scanResult.summary.overLimitFileCount > 0 {
                        reasons.append("over limit \(scanResult.summary.overLimitFileCount)")
                    }
                    if scanResult.summary.timedOutFileCount > 0 {
                        reasons.append("timed out \(scanResult.summary.timedOutFileCount)")
                    }
                    if scanResult.summary.failedFileCount > 0 {
                        reasons.append("failed \(scanResult.summary.failedFileCount)")
                    }
                    snapshot.codexTokenHistory.lastError = .partialRead(
                        failedDatabases: otherFailedCount + scanResult.summary.missingZstdFileCount,
                        failedDirectories: 0,
                        summary: SourceError.codexFileFailurePrefix + "\(reasons.joined(separator: ", ")))"
                    )
                }
                lastHistoryStamps.removeValue(forKey: .codexTokenHistory)
                recordFailure(for: .codexTokenHistory)
            } else {
                snapshot.codexTokenHistory.fetchedAt = nowProvider()
                snapshot.codexTokenHistory.lastError = nil
                lastHistoryStamps[.codexTokenHistory] = currentStamp
                recordSuccess(for: .codexTokenHistory)
            }

            if let scanUpper = scanResult.summary.scanUpperBound,
               latestCutoff != scanUpper {
                scheduleCodexRolloutRescan()
            }

        case .sourceError(let err):
            guard isTaskActive(key: .codexTokenHistory, token: token) else { return }
            snapshot.codexTokenHistory.lastError = err
            snapshot.codexTokenHistory.lastDurationMs = rolloutDurationMs
            recordFailure(for: .codexTokenHistory)
        }

        guard isTaskOwned(key: .codexTokenHistory, token: token) else { return }
        snapshot.codexTokenHistory.isRefreshing = false
        broadcast()
        persistSnapshot()
    }

    private func refreshClaudeHistory(force: Bool) async {
        guard !preferences.disabledSources.contains(.claude) else { return }
        guard await probeSourceAvailability(for: .claude, forRefresh: true) == .installed else {
            if !preferences.disabledSources.contains(.claude) {
                broadcast()
            }
            return
        }
        guard !preferences.disabledSources.contains(.claude) else { return }
        let currentStamp = HistoryFileStamp(path: nil, modificationDate: claudeReader.modificationDate())
        guard !handleUnchangedLocalHistoryIfEligible(
            force: force,
            key: .claudeHistory,
            state: snapshot.claudeHistory,
            currentStamp: currentStamp
        ) else {
            return
        }
        await awaitOrLaunch(key: .claudeHistory) { token in
            await self.performClaudeHistoryRefresh(currentStamp: currentStamp, token: token)
        }
    }

    private func performClaudeHistoryRefresh(currentStamp: HistoryFileStamp, token: UUID) async {
        guard isTaskActive(key: .claudeHistory, token: token) else { return }
        let availability = await probeSourceAvailability(for: .claude, forRefresh: true)
        guard isTaskActive(key: .claudeHistory, token: token) else { return }
        guard availability == .installed else {
            broadcast()
            return
        }
        snapshot.claudeHistory.isRefreshing = true
        broadcast()
        let started = DispatchTime.now().uptimeNanoseconds
        do {
            let summary = try claudeReader.readSummary()
            guard isTaskActive(key: .claudeHistory, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.claudeHistory.value = summary
            snapshot.claudeHistory.fetchedAt = nowProvider()
            snapshot.claudeHistory.lastError = nil
            snapshot.claudeHistory.lastDurationMs = durationMs
            lastHistoryStamps[.claudeHistory] = currentStamp
            recordSuccess(for: .claudeHistory)
        } catch is CancellationError {
            guard isTaskOwned(key: .claudeHistory, token: token) else { return }
        } catch let err as SourceError {
            guard isTaskActive(key: .claudeHistory, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.claudeHistory.lastError = err
            snapshot.claudeHistory.lastDurationMs = durationMs
            recordFailure(for: .claudeHistory)
        } catch {
            guard isTaskActive(key: .claudeHistory, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.claudeHistory.lastError = .decodeFailed(summary: TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
            snapshot.claudeHistory.lastDurationMs = durationMs
            recordFailure(for: .claudeHistory)
        }
        guard isTaskOwned(key: .claudeHistory, token: token) else { return }
        snapshot.claudeHistory.isRefreshing = false
        broadcast()
        persistSnapshot()
    }

    private func refreshAgyHistory(force: Bool) async {
        guard !preferences.disabledSources.contains(.agy) else { return }
        guard await probeSourceAvailability(for: .agy, forRefresh: true) == .installed,
              agyHistoryReader.isRootInstalled else {
            if !preferences.disabledSources.contains(.agy) {
                broadcast()
            }
            return
        }
        guard !preferences.disabledSources.contains(.agy) else { return }
        let currentStamp = agyHistoryReader.historyFileStamp()
        guard !handleUnchangedLocalHistoryIfEligible(
            force: force,
            key: .agyHistory,
            state: snapshot.agyHistory,
            currentStamp: currentStamp
        ) else {
            return
        }
        await awaitOrLaunch(key: .agyHistory) { token in
            await self.performAgyHistoryRefresh(currentStamp: currentStamp, token: token)
        }
    }

    private func performAgyHistoryRefresh(currentStamp: HistoryFileStamp, token: UUID) async {
        guard isTaskActive(key: .agyHistory, token: token) else { return }
        let availability = await probeSourceAvailability(for: .agy, forRefresh: true)
        guard isTaskActive(key: .agyHistory, token: token) else { return }
        guard availability == .installed, agyHistoryReader.isRootInstalled else {
            broadcast()
            return
        }
        snapshot.agyHistory.isRefreshing = true
        broadcast()
        let started = DispatchTime.now().uptimeNanoseconds
        do {
            let summary = try agyHistoryReader.readSummary()
            guard isTaskActive(key: .agyHistory, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.agyHistory.value = summary
            snapshot.agyHistory.fetchedAt = nowProvider()
            snapshot.agyHistory.lastError = nil
            snapshot.agyHistory.lastDurationMs = durationMs
            lastHistoryStamps[.agyHistory] = currentStamp
            recordSuccess(for: .agyHistory)
        } catch is CancellationError {
            guard isTaskOwned(key: .agyHistory, token: token) else { return }
        } catch let err as SourceError {
            guard isTaskActive(key: .agyHistory, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.agyHistory.lastError = err
            snapshot.agyHistory.lastDurationMs = durationMs
            recordFailure(for: .agyHistory)
        } catch {
            guard isTaskActive(key: .agyHistory, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.agyHistory.lastError = .decodeFailed(summary: TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
            snapshot.agyHistory.lastDurationMs = durationMs
            recordFailure(for: .agyHistory)
        }
        guard isTaskOwned(key: .agyHistory, token: token) else { return }
        snapshot.agyHistory.isRefreshing = false
        broadcast()
        persistSnapshot()
    }

    public func refreshAgyTokenHistory(force: Bool = false, minIntervalSeconds: TimeInterval = 300) async {
        guard !preferences.disabledSources.contains(.agy) else { return }
        guard await probeSourceAvailability(for: .agy, forRefresh: true) == .installed,
              agyTokenReader.isRootInstalled else {
            if !preferences.disabledSources.contains(.agy) {
                broadcast()
            }
            return
        }
        guard !preferences.disabledSources.contains(.agy) else { return }
        let now = nowProvider()
        if !force {
            if isBackedOff(key: .agyTokenHistory, now: now) {
                return
            }
            if snapshot.agyTokenHistory.value != nil,
               let fetchedAt = snapshot.agyTokenHistory.fetchedAt,
               now.timeIntervalSince(fetchedAt) <= minIntervalSeconds {
                return
            }
        }
        await awaitOrLaunch(key: .agyTokenHistory) { token in
            await self.performAgyTokenHistoryRefresh(token: token)
        }
    }

    private func performAgyTokenHistoryRefresh(token: UUID) async {
        guard isTaskActive(key: .agyTokenHistory, token: token) else { return }
        let availability = await probeSourceAvailability(for: .agy, forRefresh: true)
        guard isTaskActive(key: .agyTokenHistory, token: token) else { return }
        guard availability == .installed, agyTokenReader.isRootInstalled else {
            broadcast()
            return
        }
        snapshot.agyTokenHistory.isRefreshing = true
        broadcast()
        let started = DispatchTime.now().uptimeNanoseconds
        let cachedSnapshot = agyTokenFileCache
        let scanTZ = agyTokenReader.effectiveTimeZone.identifier
        do {
            let result = try await agyTokenReader.scan(cachedEntries: cachedSnapshot)
            guard isTaskActive(key: .agyTokenHistory, token: token) else {
                return
            }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.agyTokenHistory.value = result.summary
            snapshot.agyTokenHistory.lastDurationMs = durationMs
            agyTokenFileCache = result.updatedCache
            agyTokenTimeZoneIdentifier = scanTZ

            if result.summary.hasPartialFailure {
                snapshot.agyTokenHistory.lastError = .partialRead(
                    failedDatabases: result.summary.failedDatabaseCount,
                    failedDirectories: result.summary.failedDirectoryCount,
                    summary: "partial DB read failed"
                )
                recordFailure(for: .agyTokenHistory)
            } else {
                snapshot.agyTokenHistory.fetchedAt = nowProvider()
                snapshot.agyTokenHistory.lastError = nil
                recordSuccess(for: .agyTokenHistory)
            }
        } catch is CancellationError {
            if isTaskOwned(key: .agyTokenHistory, token: token) {
                snapshot.agyTokenHistory.lastDurationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
                snapshot.agyTokenHistory.isRefreshing = false
                broadcast()
            }
            return
        } catch let err as SourceError {
            guard isTaskActive(key: .agyTokenHistory, token: token) else {
                return
            }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.agyTokenHistory.lastError = err
            snapshot.agyTokenHistory.lastDurationMs = durationMs
            recordFailure(for: .agyTokenHistory)
        } catch {
            guard isTaskActive(key: .agyTokenHistory, token: token) else {
                return
            }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.agyTokenHistory.lastError = .decodeFailed(summary: TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
            snapshot.agyTokenHistory.lastDurationMs = durationMs
            recordFailure(for: .agyTokenHistory)
        }
        guard isTaskOwned(key: .agyTokenHistory, token: token) else { return }
        snapshot.agyTokenHistory.isRefreshing = false
        broadcast()
        persistSnapshot()
    }

    private func refreshCursorHistory(force: Bool) async {
        guard !preferences.disabledSources.contains(.cursor) else { return }
        guard await probeSourceAvailability(for: .cursor, forRefresh: true) == .installed else {
            if !preferences.disabledSources.contains(.cursor) {
                broadcast()
            }
            return
        }
        guard !preferences.disabledSources.contains(.cursor) else { return }
        let currentStamp = HistoryFileStamp(path: nil, modificationDate: cursorReader.modificationDate())
        guard !handleUnchangedLocalHistoryIfEligible(
            force: force,
            key: .cursorHistory,
            state: snapshot.cursorHistory,
            currentStamp: currentStamp
        ) else {
            return
        }
        await awaitOrLaunch(key: .cursorHistory) { token in
            await self.performCursorHistoryRefresh(currentStamp: currentStamp, token: token)
        }
    }

    private func performCursorHistoryRefresh(currentStamp: HistoryFileStamp, token: UUID) async {
        guard isTaskActive(key: .cursorHistory, token: token) else { return }
        let availability = await probeSourceAvailability(for: .cursor, forRefresh: true)
        guard isTaskActive(key: .cursorHistory, token: token) else { return }
        guard availability == .installed else {
            broadcast()
            return
        }
        snapshot.cursorHistory.isRefreshing = true
        broadcast()
        let started = DispatchTime.now().uptimeNanoseconds
        do {
            let summary = try cursorReader.readSummary(timeZone: agyTokenReader.effectiveTimeZone)
            guard isTaskActive(key: .cursorHistory, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.cursorHistory.value = summary
            snapshot.cursorHistory.fetchedAt = nowProvider()
            snapshot.cursorHistory.lastError = nil
            snapshot.cursorHistory.lastDurationMs = durationMs
            lastHistoryStamps[.cursorHistory] = currentStamp
            recordSuccess(for: .cursorHistory)
        } catch is CancellationError {
            guard isTaskOwned(key: .cursorHistory, token: token) else { return }
        } catch let err as SourceError {
            guard isTaskActive(key: .cursorHistory, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.cursorHistory.lastError = err
            snapshot.cursorHistory.lastDurationMs = durationMs
            recordFailure(for: .cursorHistory)
        } catch {
            guard isTaskActive(key: .cursorHistory, token: token) else { return }
            let durationMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
            snapshot.cursorHistory.lastError = .decodeFailed(summary: TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
            snapshot.cursorHistory.lastDurationMs = durationMs
            recordFailure(for: .cursorHistory)
        }
        guard isTaskOwned(key: .cursorHistory, token: token) else { return }
        snapshot.cursorHistory.isRefreshing = false
        broadcast()
        persistSnapshot()
    }

    public func dumpLiveSnapshot() async -> DumpSnapshotPayload {
        await commandRunner.updateCustomPaths(
            ocxPath: preferences.customOcxPath,
            agyPath: preferences.customAgyPath
        )
        needsRunnerPathSync = false
        await probeAllSourceAvailability()

        await withTaskGroup(of: Void.self) { group in
            if !preferences.disabledSources.contains(.ocx) {
                group.addTask { await self.refreshOcxAccounts(deepProbe: false) }
                group.addTask { await self.refreshOcxUsage(range: .today, surface: .all) }
                group.addTask { await self.refreshOcxUsage(range: .all, surface: .all) }
            }
            if !preferences.disabledSources.contains(.agy) {
                group.addTask { await self.refreshAgyAccounts() }
                group.addTask { await self.refreshAgyHistory(force: true) }
                group.addTask { await self.refreshAgyTokenHistory(force: true) }
            }
            if !preferences.disabledSources.contains(.claude) {
                group.addTask { await self.refreshClaudeHistory(force: true) }
            }
            if !preferences.disabledSources.contains(.cursor) {
                group.addTask { await self.refreshCursorHistory(force: true) }
            }
        }
        if !preferences.disabledSources.contains(.codex) {
            await refreshCodexSources(force: true)
        }

        let ocxAllReport = snapshot.sourceAvailability.isActive(.ocx) ? snapshot.ocxUsageAll.value : nil
        let tz = agyTokenReader.effectiveTimeZone
        let fallbackWindowStart = snapshot.sourceAvailability.isActive(.ocx) ? snapshot.ocxUsageToday.value?.snapshotWindowStart : nil
        let fallbackCodexCutoff = snapshot.sourceAvailability.isActive(.ocx) ? (codexRolloutCutoffDate ?? snapshot.lastKnownCodexCutoff) : nil
        let effectiveCodexCutoff = OverviewReport.resolveCodexCutoff(
            ocxAll: ocxAllReport,
            fallbackWindowStart: fallbackWindowStart,
            fallbackCutoff: fallbackCodexCutoff,
            timeZone: tz
        )
        let codexTokens = snapshot.codexTokenHistory.value?.reaggregating(
            cutoffDate: effectiveCodexCutoff,
            timeZone: tz
        )
        let codexIncludedEventCount = codexTokens?.includedEventCount(before: effectiveCodexCutoff) ?? 0
        var codexTokensState = snapshot.codexTokenHistory
        codexTokensState.value = codexTokens
        let claudeSummary = snapshot.claudeHistory.value
        let agyTokens = snapshot.agyTokenHistory.value
        let agyByModel = (agyTokens?.models ?? []).reduce(into: [String: Double]()) { dict, row in
            if let cost = row.estimatedCostUsd {
                dict[TextSanitizer.sanitize(row.model)] = cost
            }
        }
        let codexUnpriced = codexTokens?.totals.unpricedTokens ?? 0
        let agyUnpriced = agyTokens?.totals.unpricedTokens ?? 0
        let claudeUnpriced = claudeSummary?.unpricedTokens ?? 0
        let ocxTodayReport = snapshot.ocxUsageToday.value
        let ocxTodayUnpriced = ocxTodayReport?.summary.unpricedTokens ?? 0
        let ocxAllUnpriced = ocxAllReport?.summary.unpricedTokens ?? 0
        let now = nowProvider()
        let codexActiveDates = Set(
            (codexTokens?.dailyByDate ?? [])
                .filter {
                    $0.requests > 0
                        || $0.nonCachedInputTokens > 0
                        || $0.outputTokens > 0
                        || $0.cacheReadTokens > 0
                        || $0.cacheWriteTokens > 0
                }
                .map(\.date)
        )
        let ocxTodayOverlapsCodex: Bool = {
            guard let ocxTodayReport else { return false }
            if ocxTodayReport.days.isEmpty {
                let todayString = TimestampNormalizer.dayString(from: now, timeZone: tz)
                return codexActiveDates.contains(todayString)
            }
            return ocxTodayReport.days.contains { codexActiveDates.contains($0.date) }
        }()
        let suppressOcxTodayUnpriced = ocxAllReport == nil
            && effectiveCodexCutoff == nil
            && ocxTodayOverlapsCodex
        let effectiveOcxUnpriced = ocxAllReport != nil
            ? ocxAllUnpriced
            : (suppressOcxTodayUnpriced ? 0 : ocxTodayUnpriced)
        let totalUnpriced = SaturatingMath.add(
            SaturatingMath.add(codexUnpriced, agyUnpriced),
            SaturatingMath.add(claudeUnpriced, effectiveOcxUnpriced)
        )

        let costSummary = DumpCostSummaryPayload(
            priceCatalogVersion: ModelPriceCatalog.version,
            codexEstimatedCostUsd: codexTokens?.totals.estimatedCostUsd,
            agyEstimatedCostUsd: agyTokens?.totals.estimatedCostUsd,
            agyCostByModelUsd: agyByModel,
            claudeCodeEstimatedCostUsd: claudeSummary?.estimatedCostUsd,
            ocxTodaySupplementedCostUsd: snapshot.ocxUsageToday.value?.summary.supplementedCostUsd,
            ocxAllSupplementedCostUsd: ocxAllReport?.summary.supplementedCostUsd,
            ocxAllActualSpendUsd: ocxAllReport?.summary.actualSpendUsd,
            unpricedTokens: DumpUnpricedTokensPayload(
                codex: codexUnpriced,
                agy: agyUnpriced,
                claudeCode: claudeUnpriced,
                ocxToday: ocxTodayUnpriced,
                ocxAll: ocxAllUnpriced,
                total: totalUnpriced
            )
        )

        let overviewOcx = OverviewReport.build(
            ocx: ocxAllReport,
            codex: nil,
            claude: nil,
            agy: nil,
            range: .all,
            sourceFilter: .ocx,
            now: now,
            timeZone: tz,
            ocxFallbackWindowStart: fallbackWindowStart,
            ocxAllReport: ocxAllReport,
            fallbackCodexCutoff: fallbackCodexCutoff
        )
        let overviewCodex = OverviewReport.build(
            ocx: nil,
            codex: codexTokens,
            claude: nil,
            agy: nil,
            range: .all,
            sourceFilter: .codex,
            now: now,
            timeZone: tz,
            ocxFallbackWindowStart: fallbackWindowStart,
            ocxAllReport: ocxAllReport,
            fallbackCodexCutoff: fallbackCodexCutoff
        )
        let overviewClaude = OverviewReport.build(
            ocx: nil,
            codex: nil,
            claude: claudeSummary,
            agy: nil,
            range: .all,
            sourceFilter: .claude,
            now: now,
            timeZone: tz,
            ocxFallbackWindowStart: fallbackWindowStart,
            ocxAllReport: ocxAllReport,
            fallbackCodexCutoff: fallbackCodexCutoff
        )
        let overviewAgy = OverviewReport.build(
            ocx: nil,
            codex: nil,
            claude: nil,
            agy: agyTokens,
            range: .all,
            sourceFilter: .agy,
            now: now,
            timeZone: tz,
            ocxFallbackWindowStart: fallbackWindowStart,
            ocxAllReport: ocxAllReport,
            fallbackCodexCutoff: fallbackCodexCutoff
        )
        let overviewCombined = OverviewReport.build(
            ocx: ocxAllReport,
            codex: codexTokens,
            claude: claudeSummary,
            agy: agyTokens,
            range: .all,
            sourceFilter: .all,
            now: now,
            timeZone: tz,
            ocxFallbackWindowStart: fallbackWindowStart,
            ocxAllReport: ocxAllReport,
            fallbackCodexCutoff: fallbackCodexCutoff
        )

        return DumpSnapshotPayload(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            generatedAt: now,
            sourceAvailability: snapshot.sourceAvailability,
            ocxAccounts: snapshot.ocxAccounts,
            agyAccounts: snapshot.agyAccounts,
            agyExtraAccounts: snapshot.agyExtraAccounts,
            focusStatus: snapshot.focusStatus(preferences: preferences),
            ocxUsageToday: snapshot.ocxUsageToday,
            costSummary: costSummary,
            overviewAll: DumpOverviewPayload(
                ocxAll: DumpOverviewVariantPayload(from: overviewOcx),
                codexAll: DumpOverviewVariantPayload(from: overviewCodex),
                claudeAll: DumpOverviewVariantPayload(from: overviewClaude),
                agyAll: DumpOverviewVariantPayload(from: overviewAgy),
                combinedAll: DumpOverviewVariantPayload(from: overviewCombined)
            ),
            history: DumpHistoryPayload(
                codexCutoffDate: effectiveCodexCutoff,
                codexIncludedEventCount: codexIncludedEventCount,
                codexPreOcx: snapshot.codexHistory,
                codexTokens: codexTokensState,
                claudeCode: snapshot.claudeHistory,
                antigravity: snapshot.agyHistory,
                antigravityTokens: snapshot.agyTokenHistory,
                cursor: snapshot.cursorHistory
            )
        )
    }

    private func syncRunnerPathsIfNeeded() async {
        if let pathSyncTask {
            await pathSyncTask.value
            return
        }
        guard needsRunnerPathSync else { return }
        needsRunnerPathSync = false
        let ocxPath = preferences.customOcxPath
        let agyPath = preferences.customAgyPath
        let task = Task {
            await self.commandRunner.updateCustomPaths(
                ocxPath: ocxPath,
                agyPath: agyPath
            )
        }
        pathSyncTask = task
        await task.value
        pathSyncTask = nil
    }

    private func sourceGeneration(for source: DataSourceKind) -> UInt64 {
        sourceToggleGenerations[source, default: 0]
    }

    private func advanceSourceGeneration(for source: DataSourceKind) {
        sourceToggleGenerations[source, default: 0] &+= 1
    }

    private func awaitOrLaunch(key: RefreshSourceKey, work: @escaping @Sendable (UUID) async -> Void) async {
        if let existing = inFlightTasks[key] {
            await existing.value
            return
        }
        let token = UUID()
        let generation = sourceGeneration(for: key.sourceKind)
        let task = Task {
            await work(token)
            self.clearInFlightTask(for: key, token: token)
        }
        inFlightTasks[key] = task
        inFlightTaskTokens[key] = token
        inFlightSourceGenerations[key] = generation
        await task.value
    }

    private func isTaskActive(key: RefreshSourceKey, token: UUID) -> Bool {
        !Task.isCancelled
            && !preferences.disabledSources.contains(key.sourceKind)
            && inFlightTaskTokens[key] == token
            && inFlightSourceGenerations[key] == sourceGeneration(for: key.sourceKind)
    }

    private func isTaskOwned(key: RefreshSourceKey, token: UUID) -> Bool {
        !preferences.disabledSources.contains(key.sourceKind)
            && inFlightTaskTokens[key] == token
            && inFlightSourceGenerations[key] == sourceGeneration(for: key.sourceKind)
    }

    private func clearInFlightTask(for key: RefreshSourceKey, token: UUID) {
        if inFlightTaskTokens[key] == token {
            inFlightTasks[key] = nil
            inFlightTaskTokens[key] = nil
            inFlightSourceGenerations[key] = nil
            inFlightDetailGenerations[key] = nil
        }
    }

    private func isBackedOff(key: RefreshSourceKey, now: Date) -> Bool {
        if let nextAllowed = retryRecords[key]?.nextAllowedAttemptAt, now < nextAllowed {
            return true
        }
        return false
    }

    private func isRollingOcxReportExpired(_ report: UsageReport, range: UsageRange, now: Date) -> Bool {
        guard range != .all else { return false }
        let tz = agyTokenReader.effectiveTimeZone
        let todayDay = TimestampNormalizer.dayString(from: now, timeZone: tz)
        let reportDay = report.generatedLocalDay ?? TimestampNormalizer.dayString(from: report.generatedAt, timeZone: tz)
        if reportDay != todayDay {
            return true
        }
        if let reportTZ = report.generatedTimeZoneIdentifier,
           reportTZ != tz.identifier,
           TimeZone(identifier: reportTZ)?.identifier != tz.identifier {
            return true
        }
        return false
    }

    private func isDue<Value>(key: RefreshSourceKey, state: SourceFetchState<Value>, interval: TimeInterval, now: Date) -> Bool {
        if isBackedOff(key: key, now: now) {
            return false
        }
        if case .ocxUsage(let range, _) = key,
           let report = state.value as? UsageReport,
           isRollingOcxReportExpired(report, range: range, now: now) {
            return true
        }
        guard let fetchedAt = state.fetchedAt else { return true }
        return now.timeIntervalSince(fetchedAt) >= interval
    }

    private enum LocalHistoryCheckResult {
        case reload
        case throttledOrBackedOff
        case unchangedVerified(now: Date)
    }

    private func checkLocalHistoryStatus<Value>(
        key: RefreshSourceKey,
        state: SourceFetchState<Value>,
        currentStamp: HistoryFileStamp
    ) -> LocalHistoryCheckResult {
        let now = nowProvider()
        if isBackedOff(key: key, now: now) {
            return .throttledOrBackedOff
        }
        guard state.value != nil, let fetchedAt = state.fetchedAt else {
            return .reload
        }
        let age = now.timeIntervalSince(fetchedAt)
        guard age > 300 else { return .throttledOrBackedOff }
        if let previousStamp = lastHistoryStamps[key] {
            if currentStamp != previousStamp {
                return .reload
            }
            return state.lastError == nil ? .unchangedVerified(now: now) : .throttledOrBackedOff
        }
        return .reload
    }

    private func handleUnchangedLocalHistoryIfEligible<Value>(
        force: Bool,
        key: RefreshSourceKey,
        state: SourceFetchState<Value>,
        currentStamp: HistoryFileStamp
    ) -> Bool {
        guard !force else { return false }
        switch checkLocalHistoryStatus(key: key, state: state, currentStamp: currentStamp) {
        case .reload:
            return false
        case .throttledOrBackedOff:
            return true
        case .unchangedVerified(let verifiedAt):
            confirmUnchangedHistory(for: key, at: verifiedAt)
            return true
        }
    }

    private func confirmUnchangedHistory(for key: RefreshSourceKey, at verifiedAt: Date) {
        switch key {
        case .codexHistory: snapshot.codexHistory.fetchedAt = verifiedAt
        case .codexTokenHistory: snapshot.codexTokenHistory.fetchedAt = verifiedAt
        case .claudeHistory: snapshot.claudeHistory.fetchedAt = verifiedAt
        case .agyHistory: snapshot.agyHistory.fetchedAt = verifiedAt
        case .cursorHistory: snapshot.cursorHistory.fetchedAt = verifiedAt
        default: return
        }
        broadcast()
        persistSnapshot()
    }

    private func recordSuccess(for key: RefreshSourceKey) {
        retryRecords[key] = BackoffRecord(consecutiveFailures: 0, nextAllowedAttemptAt: nil)
    }

    private func recordFailure(for key: RefreshSourceKey, baseDelay: TimeInterval = 60) {
        let previous = retryRecords[key]?.consecutiveFailures ?? 0
        let count = previous + 1
        let exponent = min(count - 1, 10)
        let delay = min(Self.maxBackoffSeconds, baseDelay * pow(2.0, Double(exponent)))
        retryRecords[key] = BackoffRecord(
            consecutiveFailures: count,
            nextAllowedAttemptAt: nowProvider().addingTimeInterval(delay)
        )
    }

    private func lastSuccessAt(for key: RefreshSourceKey) -> Date? {
        switch key {
        case .ocxAccounts: return snapshot.ocxAccounts.fetchedAt
        case .agyAccounts: return snapshot.agyAccounts.fetchedAt
        case .ocxUsage(let range, let surface): return snapshot.usageState(for: range, surface: surface).fetchedAt
        case .codexHistory: return snapshot.codexHistory.fetchedAt
        case .codexTokenHistory: return snapshot.codexTokenHistory.fetchedAt
        case .claudeHistory: return snapshot.claudeHistory.fetchedAt
        case .agyHistory: return snapshot.agyHistory.fetchedAt
        case .agyTokenHistory: return snapshot.agyTokenHistory.fetchedAt
        case .cursorHistory: return snapshot.cursorHistory.fetchedAt
        }
    }

    private func clearingRefreshing<Value>(_ state: SourceFetchState<Value>) -> SourceFetchState<Value> {
        var copy = state
        copy.isRefreshing = false
        return copy
    }

    private func clearUsageRefreshingIfPresent(range: UsageRange, surface: UsageSurface) {
        if surface == .all {
            setUsageRefreshing(range: range, surface: .all, refreshing: false)
            return
        }
        let queryKey = UsageQueryKey(range: range, surface: surface)
        guard var state = snapshot.ocxUsageBySurface[queryKey] else { return }
        state.isRefreshing = false
        if state.value == nil && state.fetchedAt == nil && state.lastError == nil && state.lastDurationMs == nil {
            snapshot.ocxUsageBySurface.removeValue(forKey: queryKey)
        } else {
            snapshot.ocxUsageBySurface[queryKey] = state
        }
    }

    private func setUsageRefreshing(range: UsageRange, surface: UsageSurface, refreshing: Bool) {
        if surface == .all {
            switch range {
            case .today: snapshot.ocxUsageToday.isRefreshing = refreshing
            case .sevenDays: snapshot.ocxUsage7d.isRefreshing = refreshing
            case .thirtyDays: snapshot.ocxUsage30d.isRefreshing = refreshing
            case .all: snapshot.ocxUsageAll.isRefreshing = refreshing
            }
            return
        }
        let queryKey = UsageQueryKey(range: range, surface: surface)
        var state = snapshot.ocxUsageBySurface[queryKey]
            ?? SourceFetchState(staleAfterSeconds: CoordinatorSnapshot.defaultStaleAfter(for: range))
        state.isRefreshing = refreshing
        snapshot.ocxUsageBySurface[queryKey] = state
    }

    private func setUsageSuccess(
        range: UsageRange,
        surface: UsageSurface,
        report: UsageReport,
        queryTimeZone: TimeZone,
        durationMs: Int
    ) {
        let fetchedAt = nowProvider()
        let stampedReport: UsageReport
        if report.generatedLocalDay == nil || report.generatedTimeZoneIdentifier == nil {
            let effectiveReportTZ = report.generatedTimeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? queryTimeZone
            let reportDay = report.generatedLocalDay ?? TimestampNormalizer.dayString(from: report.generatedAt, timeZone: effectiveReportTZ)
            let reportTZIdentifier = report.generatedTimeZoneIdentifier ?? effectiveReportTZ.identifier
            stampedReport = report.withGenerationContext(localDay: reportDay, timeZoneIdentifier: reportTZIdentifier)
        } else {
            stampedReport = report
        }
        if surface == .all {
            switch range {
            case .today:
                snapshot.ocxUsageToday.value = stampedReport
                snapshot.ocxUsageToday.fetchedAt = fetchedAt
                snapshot.ocxUsageToday.lastError = nil
                snapshot.ocxUsageToday.lastDurationMs = durationMs
                if let existingAll = snapshot.ocxUsageAll.value,
                   existingAll.snapshotWindowStart == nil {
                    handleCodexCutoffUpdate(
                        fromOcxAll: existingAll,
                        fallbackWindowStart: stampedReport.snapshotWindowStart
                    )
                }
            case .sevenDays:
                snapshot.ocxUsage7d.value = stampedReport
                snapshot.ocxUsage7d.fetchedAt = fetchedAt
                snapshot.ocxUsage7d.lastError = nil
                snapshot.ocxUsage7d.lastDurationMs = durationMs
            case .thirtyDays:
                snapshot.ocxUsage30d.value = stampedReport
                snapshot.ocxUsage30d.fetchedAt = fetchedAt
                snapshot.ocxUsage30d.lastError = nil
                snapshot.ocxUsage30d.lastDurationMs = durationMs
            case .all:
                snapshot.ocxUsageAll.value = stampedReport
                snapshot.ocxUsageAll.fetchedAt = fetchedAt
                snapshot.ocxUsageAll.lastError = nil
                snapshot.ocxUsageAll.lastDurationMs = durationMs
                handleCodexCutoffUpdate(
                    fromOcxAll: stampedReport,
                    fallbackWindowStart: snapshot.ocxUsageToday.value?.snapshotWindowStart
                )
            }
            return
        }
        let queryKey = UsageQueryKey(range: range, surface: surface)
        var state = snapshot.ocxUsageBySurface[queryKey]
            ?? SourceFetchState(staleAfterSeconds: CoordinatorSnapshot.defaultStaleAfter(for: range))
        state.value = stampedReport
        state.fetchedAt = fetchedAt
        state.lastError = nil
        state.lastDurationMs = durationMs
        snapshot.ocxUsageBySurface[queryKey] = state
    }

    private func setUsageFailure(range: UsageRange, surface: UsageSurface, error: SourceError, durationMs: Int) {
        if surface == .all {
            switch range {
            case .today:
                snapshot.ocxUsageToday.lastError = error
                snapshot.ocxUsageToday.lastDurationMs = durationMs
            case .sevenDays:
                snapshot.ocxUsage7d.lastError = error
                snapshot.ocxUsage7d.lastDurationMs = durationMs
            case .thirtyDays:
                snapshot.ocxUsage30d.lastError = error
                snapshot.ocxUsage30d.lastDurationMs = durationMs
            case .all:
                snapshot.ocxUsageAll.lastError = error
                snapshot.ocxUsageAll.lastDurationMs = durationMs
            }
            return
        }
        let queryKey = UsageQueryKey(range: range, surface: surface)
        var state = snapshot.ocxUsageBySurface[queryKey]
            ?? SourceFetchState(staleAfterSeconds: CoordinatorSnapshot.defaultStaleAfter(for: range))
        state.lastError = error
        state.lastDurationMs = durationMs
        snapshot.ocxUsageBySurface[queryKey] = state
    }

    private func handleCodexCutoffUpdate(fromOcxAll ocxAll: UsageReport, fallbackWindowStart: Date?) {
        let rolloutCutoff = CodexHistoryReader.resolveCutoffDate(
            ocxAll: ocxAll,
            fallbackWindowStart: fallbackWindowStart,
            fallbackTimeZone: codexRolloutReader.effectiveTimeZone
        )
        if let rolloutCutoff {
            codexRolloutCutoffDate = rolloutCutoff
            snapshot.lastKnownCodexCutoff = rolloutCutoff
        }

        if let existingRollouts = snapshot.codexTokenHistory.value {
            let needsRescan: Bool
            if let rolloutCutoff, let upper = existingRollouts.scanUpperBound {
                needsRescan = rolloutCutoff != upper
            } else if rolloutCutoff == nil && existingRollouts.scanUpperBound != nil {
                needsRescan = true
            } else {
                needsRescan = existingRollouts.events == nil && existingRollouts.cutoffDate != rolloutCutoff
            }
            if existingRollouts.events != nil && !needsRescan {
                snapshot.codexTokenHistory.value = existingRollouts.reaggregating(
                    cutoffDate: rolloutCutoff,
                    timeZone: codexRolloutReader.effectiveTimeZone
                )
                codexRolloutTimeZoneIdentifier = codexRolloutReader.effectiveTimeZone.identifier
            }
            if needsRescan {
                scheduleCodexRolloutRescan()
            }
        }

        let legacyCutoff = CodexHistoryReader.resolveCutoffDate(
            ocxAll: ocxAll,
            fallbackWindowStart: fallbackWindowStart,
            fallbackTimeZone: codexReader.effectiveTimeZone
        )
        if let legacyCutoff,
           (snapshot.codexHistory.value != nil || snapshot.codexHistory.lastError != nil),
           snapshot.codexHistory.value?.cutoffDate != legacyCutoff {
            scheduleCodexLegacyRescan()
        }
    }

    private func persistSnapshot() {
        let disabled = preferences.disabledSources
        var stampsByKey: [String: HistoryFileStamp] = [:]
        for (key, stamp) in lastHistoryStamps where !disabled.contains(key.sourceKind) {
            stampsByKey[key.storageKey] = stamp.sanitized()
        }

        let ocxDisabled = disabled.contains(.ocx)
        let agyDisabled = disabled.contains(.agy)
        let codexDisabled = disabled.contains(.codex)
        let claudeDisabled = disabled.contains(.claude)
        let cursorDisabled = disabled.contains(.cursor)

        let cache = AppSnapshotCache(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            savedAt: nowProvider(),
            ocxAccounts: ocxDisabled ? SourceFetchState(staleAfterSeconds: snapshot.ocxAccounts.staleAfterSeconds) : clearingRefreshing(snapshot.ocxAccounts),
            agyAccounts: agyDisabled ? SourceFetchState(staleAfterSeconds: snapshot.agyAccounts.staleAfterSeconds) : clearingRefreshing(snapshot.agyAccounts),
            agyExtraAccounts: agyDisabled ? [:] : snapshot.agyExtraAccounts.mapValues { clearingRefreshing($0) },
            ocxUsageToday: ocxDisabled ? SourceFetchState(staleAfterSeconds: snapshot.ocxUsageToday.staleAfterSeconds) : clearingRefreshing(snapshot.ocxUsageToday),
            ocxUsage7d: ocxDisabled ? SourceFetchState(staleAfterSeconds: snapshot.ocxUsage7d.staleAfterSeconds) : clearingRefreshing(snapshot.ocxUsage7d),
            ocxUsage30d: ocxDisabled ? SourceFetchState(staleAfterSeconds: snapshot.ocxUsage30d.staleAfterSeconds) : clearingRefreshing(snapshot.ocxUsage30d),
            ocxUsageAll: ocxDisabled ? SourceFetchState(staleAfterSeconds: snapshot.ocxUsageAll.staleAfterSeconds) : clearingRefreshing(snapshot.ocxUsageAll),
            codexHistory: codexDisabled ? SourceFetchState(staleAfterSeconds: snapshot.codexHistory.staleAfterSeconds) : clearingRefreshing(snapshot.codexHistory),
            codexTokenHistory: codexDisabled ? SourceFetchState(staleAfterSeconds: snapshot.codexTokenHistory.staleAfterSeconds) : clearingRefreshing(snapshot.codexTokenHistory),
            claudeHistory: claudeDisabled ? SourceFetchState(staleAfterSeconds: snapshot.claudeHistory.staleAfterSeconds) : clearingRefreshing(snapshot.claudeHistory),
            agyHistory: agyDisabled ? SourceFetchState(staleAfterSeconds: snapshot.agyHistory.staleAfterSeconds) : clearingRefreshing(snapshot.agyHistory),
            agyTokenHistory: agyDisabled ? SourceFetchState(staleAfterSeconds: snapshot.agyTokenHistory.staleAfterSeconds) : clearingRefreshing(snapshot.agyTokenHistory),
            cursorHistory: cursorDisabled ? SourceFetchState(staleAfterSeconds: snapshot.cursorHistory.staleAfterSeconds) : clearingRefreshing(snapshot.cursorHistory),
            historyFileStamps: stampsByKey,
            codexRolloutFileCache: codexDisabled ? [:] : codexRolloutFileCache,
            codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
            codexRolloutCutoffDate: ocxDisabled ? nil : (codexRolloutCutoffDate ?? snapshot.lastKnownCodexCutoff),
            codexRolloutTimeZoneIdentifier: codexDisabled ? nil : codexRolloutTimeZoneIdentifier,
            codexRolloutPriceCatalogVersion: ModelPriceCatalog.version,
            agyTokenFileCache: agyDisabled ? [:] : agyTokenFileCache,
            agyTokenReaderVersion: AgyTokenHistoryReader.currentReaderVersion,
            agyTokenTimeZoneIdentifier: agyDisabled ? nil : agyTokenTimeZoneIdentifier,
            agyTokenPriceCatalogVersion: ModelPriceCatalog.version,
            ocxDerivedCostVersion: OcxUsageMapper.derivedCostAlgorithmVersion,
            ocxPriceCatalogVersion: ModelPriceCatalog.version,
            claudeAllocationVersion: ClaudeHistoryReader.allocationAlgorithmVersion,
            claudePriceCatalogVersion: ModelPriceCatalog.version
        )
        try? cacheStore.save(cache)
    }

    private func buildSourceDiagnostics(now: Date) -> [SourceDiagnosticEntry] {
        let availability = snapshot.sourceAvailability
        let agyHistoryAvail: DataSourceAvailability = availability.state(for: .agy) == .disabled
            ? .disabled
            : (availability.isActive(.agy) && agyHistoryReader.isRootInstalled ? .installed : .notInstalled)
        let agyTokenAvail: DataSourceAvailability = availability.state(for: .agy) == .disabled
            ? .disabled
            : (availability.isActive(.agy) && agyTokenReader.isRootInstalled ? .installed : .notInstalled)
        let agyQuotaAvail: DataSourceAvailability = availability.state(for: .agy) == .disabled
            ? .disabled
            : (availability.isQuotaActive(.agy) ? .installed : .notInstalled)

        return [
            makeSourceDiagnostic(labelKind: .ocxQuota, key: .ocxAccounts, state: snapshot.ocxAccounts, availability: availability.state(for: .ocx), now: now),
            makeSourceDiagnostic(labelKind: .agyQuota, key: .agyAccounts, state: snapshot.agyAccounts, availability: agyQuotaAvail, now: now),
            makeSourceDiagnostic(labelKind: .ocxToday, key: .ocxUsage(.today, .all), state: snapshot.ocxUsageToday, availability: availability.state(for: .ocx), now: now),
            makeSourceDiagnostic(labelKind: .ocxSevenDays, key: .ocxUsage(.sevenDays, .all), state: snapshot.ocxUsage7d, availability: availability.state(for: .ocx), now: now),
            makeSourceDiagnostic(labelKind: .ocxThirtyDays, key: .ocxUsage(.thirtyDays, .all), state: snapshot.ocxUsage30d, availability: availability.state(for: .ocx), now: now),
            makeSourceDiagnostic(labelKind: .ocxAll, key: .ocxUsage(.all, .all), state: snapshot.ocxUsageAll, availability: availability.state(for: .ocx), now: now),
            makeSourceDiagnostic(labelKind: .codexLegacy, key: .codexHistory, state: snapshot.codexHistory, availability: availability.state(for: .codex), now: now),
            makeSourceDiagnostic(labelKind: .codexRollout, key: .codexTokenHistory, state: snapshot.codexTokenHistory, availability: availability.state(for: .codex), now: now),
            makeSourceDiagnostic(labelKind: .claudeHistory, key: .claudeHistory, state: snapshot.claudeHistory, availability: availability.state(for: .claude), now: now),
            makeSourceDiagnostic(labelKind: .agyHistory, key: .agyHistory, state: snapshot.agyHistory, availability: agyHistoryAvail, now: now),
            makeSourceDiagnostic(labelKind: .agyTokenScan, key: .agyTokenHistory, state: snapshot.agyTokenHistory, availability: agyTokenAvail, now: now),
            makeSourceDiagnostic(labelKind: .cursorHistory, key: .cursorHistory, state: snapshot.cursorHistory, availability: availability.state(for: .cursor), now: now)
        ]
    }

    private func makeSourceDiagnostic<Value>(
        labelKind: SourceDiagnosticKind,
        key: RefreshSourceKey,
        state: SourceFetchState<Value>,
        availability: DataSourceAvailability,
        now: Date
    ) -> SourceDiagnosticEntry {
        let label = labelKind.localizedLabel(locale: Locale(identifier: "en"))
        if availability == .disabled {
            let statusKind: SourceDiagnosticStatusKind = .disabled
            return SourceDiagnosticEntry(
                label: label,
                labelKind: labelKind,
                statusText: statusKind.localizedText(now: now, locale: Locale(identifier: "en")),
                statusKind: statusKind,
                isError: false,
                isStale: false,
                fetchedAt: nil,
                lastDurationMs: nil,
                consecutiveFailures: 0
            )
        }
        if availability == .notInstalled {
            let statusKind: SourceDiagnosticStatusKind = .notInstalled
            return SourceDiagnosticEntry(
                label: label,
                labelKind: labelKind,
                statusText: statusKind.localizedText(now: now, locale: Locale(identifier: "en")),
                statusKind: statusKind,
                isError: false,
                isStale: false,
                fetchedAt: nil,
                lastDurationMs: nil,
                consecutiveFailures: 0
            )
        }
        let failures = retryRecords[key]?.consecutiveFailures ?? 0
        let statusKind: SourceDiagnosticStatusKind
        let isError: Bool
        let isStale: Bool
        if state.isRefreshing {
            statusKind = .refreshing
            isError = false
            isStale = false
        } else {
            switch state.freshness(now: now) {
            case .errorWithCache(let err):
                if case .partialRead = err {
                    statusKind = .partialRead(err)
                } else {
                    statusKind = .errorCached(err)
                }
                isError = true
                isStale = false
            case .errorEmpty(let err):
                if case .partialRead = err {
                    statusKind = .partialRead(err)
                } else {
                    statusKind = .error(err)
                }
                isError = true
                isStale = false
            case .stale:
                statusKind = .expired(fetchedAt: state.fetchedAt)
                isError = false
                isStale = true
            case .fresh:
                if case .ocxUsage(let range, _) = key,
                   let report = state.value as? UsageReport,
                   isRollingOcxReportExpired(report, range: range, now: now) {
                    statusKind = .expired(fetchedAt: state.fetchedAt)
                    isError = false
                    isStale = true
                } else {
                    statusKind = .healthy
                    isError = false
                    isStale = false
                }
            case .empty:
                if state.value != nil {
                    statusKind = .expired(fetchedAt: nil)
                    isError = false
                    isStale = true
                } else {
                    statusKind = .notLoaded
                    isError = false
                    isStale = false
                }
            }
        }

        return SourceDiagnosticEntry(
            label: label,
            labelKind: labelKind,
            statusText: statusKind.localizedText(now: now, locale: Locale(identifier: "en")),
            statusKind: statusKind,
            isError: isError,
            isStale: isStale,
            fetchedAt: state.fetchedAt,
            lastDurationMs: state.lastDurationMs,
            consecutiveFailures: failures
        )
    }

    private static func collectLocalFileDiagnostics(
        codexAvailability: DataSourceAvailability,
        codexPath: String?,
        codexRolloutItem: LocalFileDiagnosticItem,
        claudeAvailability: DataSourceAvailability,
        claudePath: String,
        agyHistoryAvailability: DataSourceAvailability,
        agyHistoryPath: String,
        agyTokenAvailability: DataSourceAvailability,
        agyTokenDirs: [String],
        cursorAvailability: DataSourceAvailability,
        cursorStatePath: String,
        cursorTrackPath: String,
        cacheFilePath: String
    ) -> [LocalFileDiagnosticItem] {
        var items: [LocalFileDiagnosticItem] = []

        if codexAvailability != .installed {
            items.append(LocalFileDiagnosticItem(
                label: LocalFileDiagnosticKind.codexStateDB.localizedLabel(locale: Locale(identifier: "en")),
                labelKind: .codexStateDB,
                displayPath: "~/.codex/state_*.sqlite",
                exists: false,
                byteSize: nil,
                modifiedAt: nil,
                availability: codexAvailability
            ))
        } else if let codexPath {
            items.append(inspectFileDiagnostic(labelKind: .codexStateDB, path: codexPath))
        } else {
            let noteKind: LocalFileNoteKind = .codexStateDBMissing
            items.append(LocalFileDiagnosticItem(
                label: LocalFileDiagnosticKind.codexStateDB.localizedLabel(locale: Locale(identifier: "en")),
                labelKind: .codexStateDB,
                displayPath: "~/.codex/state_*.sqlite",
                exists: false,
                byteSize: nil,
                modifiedAt: nil,
                note: noteKind.localizedText(locale: Locale(identifier: "en")),
                noteKind: noteKind
            ))
        }

        items.append(codexRolloutItem)

        if claudeAvailability != .installed {
            items.append(LocalFileDiagnosticItem(
                label: LocalFileDiagnosticKind.claudeStatsCache.localizedLabel(locale: Locale(identifier: "en")),
                labelKind: .claudeStatsCache,
                displayPath: DiagnosticsFormatter.sanitizePath(claudePath),
                exists: false,
                byteSize: nil,
                modifiedAt: nil,
                availability: claudeAvailability
            ))
        } else {
            items.append(inspectFileDiagnostic(labelKind: .claudeStatsCache, path: claudePath))
        }

        if agyHistoryAvailability != .installed {
            items.append(LocalFileDiagnosticItem(
                label: LocalFileDiagnosticKind.agySummaryDB.localizedLabel(locale: Locale(identifier: "en")),
                labelKind: .agySummaryDB,
                displayPath: DiagnosticsFormatter.sanitizePath(agyHistoryPath),
                exists: false,
                byteSize: nil,
                modifiedAt: nil,
                availability: agyHistoryAvailability
            ))
        } else {
            items.append(inspectFileDiagnostic(labelKind: .agySummaryDB, path: agyHistoryPath))
        }

        if agyTokenAvailability != .installed {
            items.append(LocalFileDiagnosticItem(
                label: LocalFileDiagnosticKind.agyConversationDBs.localizedLabel(locale: Locale(identifier: "en")),
                labelKind: .agyConversationDBs,
                displayPath: "~/.gemini/antigravity-cli/conversations",
                exists: false,
                byteSize: nil,
                modifiedAt: nil,
                availability: agyTokenAvailability
            ))
        } else {
            items.append(inspectAgyTokenDirectoryDiagnostics(dirs: agyTokenDirs))
        }

        if cursorAvailability != .installed {
            items.append(LocalFileDiagnosticItem(
                label: LocalFileDiagnosticKind.cursorStateDB.localizedLabel(locale: Locale(identifier: "en")),
                labelKind: .cursorStateDB,
                displayPath: DiagnosticsFormatter.sanitizePath(cursorStatePath),
                exists: false,
                byteSize: nil,
                modifiedAt: nil,
                availability: cursorAvailability
            ))
            items.append(LocalFileDiagnosticItem(
                label: LocalFileDiagnosticKind.cursorTrackDB.localizedLabel(locale: Locale(identifier: "en")),
                labelKind: .cursorTrackDB,
                displayPath: DiagnosticsFormatter.sanitizePath(cursorTrackPath),
                exists: false,
                byteSize: nil,
                modifiedAt: nil,
                availability: cursorAvailability
            ))
        } else {
            items.append(inspectFileDiagnostic(labelKind: .cursorStateDB, path: cursorStatePath))
            items.append(inspectFileDiagnostic(labelKind: .cursorTrackDB, path: cursorTrackPath))
        }

        items.append(inspectFileDiagnostic(labelKind: .quotaSnapshotCache, path: cacheFilePath))

        return items
    }

    private static func inspectFileDiagnostic(labelKind: LocalFileDiagnosticKind, path: String) -> LocalFileDiagnosticItem {
        var exists = false
        var totalSize: Int64?
        var latestMTime: Date?

        if let st = LocalFileGuard.regularFileStat(atPath: path) {
            exists = true
            totalSize = max(0, Int64(st.st_size))
            latestMTime = LocalFileGuard.modificationDate(from: st)

            let walPath = path + "-wal"
            if let walSt = LocalFileGuard.regularFileStat(atPath: walPath) {
                totalSize = SaturatingMath.add(totalSize ?? 0, max(0, Int64(walSt.st_size)))
                let walDate = LocalFileGuard.modificationDate(from: walSt)
                latestMTime = latestMTime.map { max($0, walDate) } ?? walDate
            }
        }

        return LocalFileDiagnosticItem(
            label: labelKind.localizedLabel(locale: Locale(identifier: "en")),
            labelKind: labelKind,
            displayPath: DiagnosticsFormatter.sanitizePath(path),
            exists: exists,
            byteSize: totalSize,
            modifiedAt: latestMTime
        )
    }

    private static func inspectAgyTokenDirectoryDiagnostics(dirs: [String]) -> LocalFileDiagnosticItem {
        let collected = AgyTokenHistoryReader.collectSafeDatabasePathsForDiagnostics(directories: dirs)
        let existingDirs = collected.existingDirectories
        var totalSize: Int64 = 0
        var latestMTime: Date?
        var fileCount = 0

        for dbPath in collected.databasePaths {
            var dbSt = stat()
            if lstat(dbPath, &dbSt) == 0, (dbSt.st_mode & S_IFMT) == S_IFREG {
                fileCount += 1
                totalSize = SaturatingMath.add(totalSize, Int64(dbSt.st_size))
                let mtime = Date(timeIntervalSince1970: TimeInterval(dbSt.st_mtimespec.tv_sec) + TimeInterval(dbSt.st_mtimespec.tv_nsec) / 1_000_000_000)
                latestMTime = latestMTime.map { max($0, mtime) } ?? mtime
            }
            let walPath = dbPath + "-wal"
            var walSt = stat()
            if lstat(walPath, &walSt) == 0, (walSt.st_mode & S_IFMT) == S_IFREG {
                totalSize = SaturatingMath.add(totalSize, Int64(walSt.st_size))
                let walMTime = Date(timeIntervalSince1970: TimeInterval(walSt.st_mtimespec.tv_sec) + TimeInterval(walSt.st_mtimespec.tv_nsec) / 1_000_000_000)
                latestMTime = latestMTime.map { max($0, walMTime) } ?? walMTime
            }
        }

        let displayPath = existingDirs.first.map { DiagnosticsFormatter.sanitizePath($0) }
            ?? DiagnosticsFormatter.sanitizePath(dirs.first ?? "~/.gemini/antigravity-cli/conversations")
        let extraDirs = max(0, existingDirs.count - 1)
        let noteKind: LocalFileNoteKind? = fileCount > 0 ? .agyConversationDBCount(files: fileCount, extraDirectories: extraDirs) : nil

        return LocalFileDiagnosticItem(
            label: LocalFileDiagnosticKind.agyConversationDBs.localizedLabel(locale: Locale(identifier: "en")),
            labelKind: .agyConversationDBs,
            displayPath: displayPath,
            exists: !existingDirs.isEmpty && fileCount > 0,
            byteSize: fileCount > 0 ? totalSize : nil,
            modifiedAt: latestMTime,
            note: noteKind?.localizedText(locale: Locale(identifier: "en")),
            noteKind: noteKind
        )
    }

    private func computeSynchronousAvailability(
        preferences: UserPreferences,
        mockOcxBinaryMissing: Bool,
        mockAgyBinaryMissing: Bool
    ) -> SourceInstallationState {
        Self.computeSynchronousAvailability(
            preferences: preferences,
            codexReader: codexReader,
            codexRolloutReader: codexRolloutReader,
            claudeReader: claudeReader,
            agyHistoryReader: agyHistoryReader,
            agyTokenReader: agyTokenReader,
            agyAccountDiscovery: agyAccountDiscovery,
            cursorReader: cursorReader,
            mockOcxBinaryMissing: mockOcxBinaryMissing,
            mockAgyBinaryMissing: mockAgyBinaryMissing
        )
    }

    private static func computeSynchronousAvailability(
        preferences: UserPreferences,
        codexReader: CodexHistoryReader,
        codexRolloutReader: CodexRolloutReader,
        claudeReader: ClaudeHistoryReader,
        agyHistoryReader: AgyHistoryReader,
        agyTokenReader: AgyTokenHistoryReader,
        agyAccountDiscovery: AgyAccountDiscovery,
        cursorReader: CursorHistoryReader,
        mockOcxBinaryMissing: Bool,
        mockAgyBinaryMissing: Bool
    ) -> SourceInstallationState {
        var map: [DataSourceKind: DataSourceAvailability] = [:]
        let codexInstalled = !preferences.disabledSources.contains(.codex)
            && (codexReader.isRootInstalled || codexRolloutReader.isRootInstalled)
        let claudeInstalled = !preferences.disabledSources.contains(.claude)
            && claudeReader.isRootInstalled
        let cursorInstalled = !preferences.disabledSources.contains(.cursor)
            && cursorReader.isRootInstalled
        let agyHistoryInstalled = !preferences.disabledSources.contains(.agy)
            && (agyHistoryReader.isRootInstalled || agyTokenReader.isRootInstalled || !agyAccountDiscovery.extraAccounts().isEmpty)
        let agyQuotaInstalled = !preferences.disabledSources.contains(.agy) && !mockAgyBinaryMissing

        map[.ocx] = preferences.disabledSources.contains(.ocx) ? .disabled : (mockOcxBinaryMissing ? .notInstalled : .installed)
        map[.agy] = preferences.disabledSources.contains(.agy) ? .disabled : ((agyQuotaInstalled || agyHistoryInstalled) ? .installed : .notInstalled)
        map[.codex] = preferences.disabledSources.contains(.codex) ? .disabled : (codexInstalled ? .installed : .notInstalled)
        map[.claude] = preferences.disabledSources.contains(.claude) ? .disabled : (claudeInstalled ? .installed : .notInstalled)
        for source in DataSourceKind.localAdditions {
            map[source] = preferences.disabledSources.contains(source) ? .disabled : .notInstalled
        }
        map[.cursor] = preferences.disabledSources.contains(.cursor) ? .disabled : (cursorInstalled ? .installed : .notInstalled)

        return SourceInstallationState(
            availability: map,
            agyQuotaToolInstalled: agyQuotaInstalled,
            agyHistoryRootInstalled: agyHistoryInstalled
        )
    }

    private func probeAllSourceAvailability() async {
        for source in DataSourceKind.allCases {
            _ = await probeSourceAvailability(for: source, forRefresh: false)
        }
        snapshot.hasProbedSourceAvailability = true
    }

    private func probeSourceAvailability(for source: DataSourceKind, forRefresh: Bool) async -> DataSourceAvailability {
        let capturedGeneration = sourceGeneration(for: source)
        func isProbeStillCurrent() -> Bool {
            !Task.isCancelled
                && !preferences.disabledSources.contains(source)
                && sourceGeneration(for: source) == capturedGeneration
        }
        func discardedAvailability() -> DataSourceAvailability {
            if preferences.disabledSources.contains(source) {
                return .disabled
            }
            return snapshot.sourceAvailability.availability[source] ?? .notInstalled
        }

        if preferences.disabledSources.contains(source) {
            if !Task.isCancelled && sourceGeneration(for: source) == capturedGeneration {
                snapshot.sourceAvailability.availability[source] = .disabled
                snapshot.resetSourceState(for: source)
            }
            return .disabled
        }
        guard !Task.isCancelled else {
            return discardedAvailability()
        }

        switch source {
        case .ocx:
            if usesCLIOcxClient {
                await syncRunnerPathsIfNeeded()
                guard isProbeStillCurrent() else {
                    return discardedAvailability()
                }
                let discoveryInfo = await commandRunner.discoveryInfo(for: .ocx)
                guard !Task.isCancelled, sourceGeneration(for: .ocx) == capturedGeneration else {
                    return discardedAvailability()
                }
                if preferences.disabledSources.contains(.ocx) {
                    snapshot.sourceAvailability.availability[.ocx] = .disabled
                    snapshot.resetSourceState(for: .ocx)
                    return .disabled
                }
                if discoveryInfo.resolvedPath == nil && discoveryInfo.method != .notFound {
                    return discardedAvailability()
                }
                let available = discoveryInfo.resolvedPath != nil
                if !available {
                    lastMissingToolProbeAt[.ocx] = nowProvider()
                    markOcxBinaryNotInstalled()
                    return .notInstalled
                }
                lastMissingToolProbeAt.removeValue(forKey: .ocx)
                snapshot.sourceAvailability.availability[.ocx] = .installed
                return .installed
            } else {
                if forRefresh {
                    mockOcxBinaryMissing = false
                }
                let avail: DataSourceAvailability = mockOcxBinaryMissing ? .notInstalled : .installed
                snapshot.sourceAvailability.availability[.ocx] = avail
                return avail
            }

        case .agy:
            let historyInstalled = agyHistoryReader.isRootInstalled
                || agyTokenReader.isRootInstalled
                || !agyAccountDiscovery.extraAccounts().isEmpty
            let quotaInstalled: Bool
            if usesCLIAgyClient {
                await syncRunnerPathsIfNeeded()
                guard isProbeStillCurrent() else {
                    return discardedAvailability()
                }
                let discoveryInfo = await commandRunner.discoveryInfo(for: .agy)
                guard !Task.isCancelled, sourceGeneration(for: .agy) == capturedGeneration else {
                    return discardedAvailability()
                }
                if preferences.disabledSources.contains(.agy) {
                    snapshot.sourceAvailability.availability[.agy] = .disabled
                    snapshot.resetSourceState(for: .agy)
                    return .disabled
                }
                if discoveryInfo.resolvedPath == nil && discoveryInfo.method != .notFound {
                    return discardedAvailability()
                }
                quotaInstalled = discoveryInfo.resolvedPath != nil
                if !quotaInstalled {
                    lastMissingToolProbeAt[.agy] = nowProvider()
                } else {
                    lastMissingToolProbeAt.removeValue(forKey: .agy)
                }
            } else {
                if forRefresh {
                    mockAgyBinaryMissing = false
                }
                quotaInstalled = !mockAgyBinaryMissing
            }
            snapshot.sourceAvailability.agyQuotaToolInstalled = quotaInstalled
            snapshot.sourceAvailability.agyHistoryRootInstalled = historyInstalled
            if !quotaInstalled && !historyInstalled {
                snapshot.sourceAvailability.availability[.agy] = .notInstalled
                snapshot.resetSourceState(for: .agy)
                clearBackoffAndStamps(for: [.agyAccounts, .agyHistory, .agyTokenHistory])
                return .notInstalled
            }
            snapshot.sourceAvailability.availability[.agy] = .installed
            if !quotaInstalled {
                snapshot.agyAccounts = SourceFetchState(staleAfterSeconds: snapshot.agyAccounts.staleAfterSeconds)
                snapshot.agyExtraAccounts = [:]
                clearBackoffAndStamps(for: [.agyAccounts])
            }
            return .installed

        case .codex:
            let installed = codexReader.isRootInstalled || codexRolloutReader.isRootInstalled
            if !installed {
                snapshot.sourceAvailability.availability[.codex] = .notInstalled
                snapshot.resetSourceState(for: .codex)
                clearBackoffAndStamps(for: [.codexHistory, .codexTokenHistory])
                return .notInstalled
            }
            snapshot.sourceAvailability.availability[.codex] = .installed
            return .installed

        case .claude:
            if !claudeReader.isRootInstalled {
                snapshot.sourceAvailability.availability[.claude] = .notInstalled
                snapshot.resetSourceState(for: .claude)
                clearBackoffAndStamps(for: [.claudeHistory])
                return .notInstalled
            }
            snapshot.sourceAvailability.availability[.claude] = .installed
            return .installed

        case .splash, .claudeDesktop, .openCode, .pi, .vscode, .ccSwitch:
            return snapshot.sourceAvailability.state(for: source)
        case .cursor:
            if !cursorReader.isRootInstalled {
                snapshot.sourceAvailability.availability[.cursor] = .notInstalled
                snapshot.resetSourceState(for: .cursor)
                clearBackoffAndStamps(for: [.cursorHistory])
                return .notInstalled
            }
            snapshot.sourceAvailability.availability[.cursor] = .installed
            return .installed
        }
    }

    private func isDueForBackgroundQuotaPoll(
        key: RefreshSourceKey,
        source: DataSourceKind,
        state: SourceFetchState<[QuotaAccount]>,
        interval: TimeInterval,
        now: Date
    ) -> Bool {
        if preferences.disabledSources.contains(source) {
            return false
        }
        if !snapshot.sourceAvailability.isQuotaActive(source) {
            if let lastProbe = lastMissingToolProbeAt[source], now.timeIntervalSince(lastProbe) < interval {
                return false
            }
            return true
        }
        return isDue(key: key, state: state, interval: interval, now: now)
    }

    private func markOcxBinaryNotInstalled() {
        if !usesCLIOcxClient {
            mockOcxBinaryMissing = true
        }
        lastMissingToolProbeAt[.ocx] = nowProvider()
        snapshot.sourceAvailability.availability[.ocx] = .notInstalled
        snapshot.resetSourceState(for: .ocx)
        codexRolloutCutoffDate = nil
        clearOcxBackoffAndStamps()
        if !preferences.disabledSources.contains(.codex) {
            triggerUnboundedCodexRescanAfterOcxUnavailable(alwaysSchedule: false)
        }
    }

    private func triggerUnboundedCodexRescanAfterOcxUnavailable(alwaysSchedule: Bool) {
        codexRolloutCutoffDate = nil
        if let existingRollouts = snapshot.codexTokenHistory.value,
           existingRollouts.events != nil,
           existingRollouts.cutoffDate != nil {
            snapshot.codexTokenHistory.value = existingRollouts.reaggregating(
                cutoffDate: nil,
                timeZone: codexRolloutReader.effectiveTimeZone
            )
            codexRolloutTimeZoneIdentifier = codexRolloutReader.effectiveTimeZone.identifier
        }
        let shouldScanRollout = alwaysSchedule
            || (snapshot.codexTokenHistory.value?.scanUpperBound != nil || snapshot.codexTokenHistory.value?.cutoffDate != nil)
        let shouldScanLegacy = alwaysSchedule
            || (snapshot.codexHistory.value != nil && snapshot.codexHistory.value?.cutoffDate != Date.distantFuture)
        if shouldScanRollout {
            retryRecords.removeValue(forKey: .codexTokenHistory)
            scheduleCodexRolloutRescan()
        }
        if shouldScanLegacy {
            retryRecords.removeValue(forKey: .codexHistory)
            scheduleCodexLegacyRescan()
        }
    }

    private func markAgyQuotaBinaryNotInstalled() {
        if !usesCLIAgyClient {
            mockAgyBinaryMissing = true
        }
        lastMissingToolProbeAt[.agy] = nowProvider()
        let historyInstalled = agyHistoryReader.isRootInstalled
            || agyTokenReader.isRootInstalled
            || !agyAccountDiscovery.extraAccounts().isEmpty
        snapshot.sourceAvailability.agyQuotaToolInstalled = false
        snapshot.sourceAvailability.agyHistoryRootInstalled = historyInstalled
        if !historyInstalled {
            snapshot.sourceAvailability.availability[.agy] = .notInstalled
            snapshot.resetSourceState(for: .agy)
            clearBackoffAndStamps(for: [.agyAccounts, .agyHistory, .agyTokenHistory])
        } else {
            snapshot.sourceAvailability.availability[.agy] = .installed
            snapshot.agyAccounts = SourceFetchState(staleAfterSeconds: snapshot.agyAccounts.staleAfterSeconds)
            snapshot.agyExtraAccounts = [:]
            clearBackoffAndStamps(for: [.agyAccounts])
        }
    }

    private func cancelRead(_ key: RefreshSourceKey) {
        inFlightTasks.removeValue(forKey: key)?.cancel()
        inFlightTaskTokens.removeValue(forKey: key)
        inFlightSourceGenerations.removeValue(forKey: key)
        inFlightDetailGenerations.removeValue(forKey: key)
        activeUsageRefreshOwners.removeValue(forKey: key)
        retryRecords.removeValue(forKey: key)
        lastHistoryStamps.removeValue(forKey: key)
    }

    private func cancelAndClearDisabledSource(_ source: DataSourceKind) {
        let keysToCancel = Array(inFlightTasks.keys).filter { $0.sourceKind == source }
        for key in keysToCancel {
            cancelRead(key)
        }
        for key in Array(retryRecords.keys) where key.sourceKind == source {
            retryRecords.removeValue(forKey: key)
        }
        for key in Array(lastHistoryStamps.keys) where key.sourceKind == source {
            lastHistoryStamps.removeValue(forKey: key)
        }
        if source == .codex {
            codexLegacyRescanTask?.cancel()
            codexLegacyRescanTask = nil
            codexRolloutRescanTask?.cancel()
            codexRolloutRescanTask = nil
            codexRolloutFileCache = [:]
            codexRolloutTimeZoneIdentifier = nil
        } else if source == .agy {
            agyColdScanTask?.cancel()
            agyColdScanTask = nil
            agyTokenFileCache = [:]
            agyTokenTimeZoneIdentifier = nil
        } else if source == .ocx {
            ocxInFlightIsDeepProbe = false
            pendingDeepProbeRequested = false
            codexRolloutCutoffDate = nil
        }
        lastMissingToolProbeAt.removeValue(forKey: source)
    }

    private func refreshReEnabledSources(
        _ sources: Set<DataSourceKind>,
        expectedGenerations: [DataSourceKind: UInt64]
    ) async {
        await probeAllSourceAvailability()
        await withTaskGroup(of: Void.self) { group in
            for source in sources where !preferences.disabledSources.contains(source)
                && expectedGenerations[source] == sourceGeneration(for: source) {
                switch source {
                case .ocx:
                    group.addTask { await self.refreshOcxAccounts(deepProbe: false) }
                    group.addTask { await self.refreshOcxUsage(range: .today, force: false) }
                    group.addTask { await self.refreshOcxUsage(range: .all, force: false) }
                    if let query = detailOcxQuery,
                       query.surface != .all || (query.range != .today && query.range != .all) {
                        let generation = detailGeneration
                        group.addTask {
                            await self.refreshOcxUsage(
                                range: query.range,
                                surface: query.surface,
                                expectedDetailGeneration: generation,
                                force: false
                            )
                        }
                    }
                case .agy:
                    group.addTask { await self.refreshAgyAccounts() }
                    group.addTask { await self.refreshAgyHistory(force: true) }
                    group.addTask { await self.refreshAgyTokenHistory(force: true) }
                case .codex:
                    group.addTask { await self.refreshCodexSources(force: true) }
                case .claude:
                    group.addTask { await self.refreshClaudeHistory(force: true) }
                case .cursor:
                    group.addTask { await self.refreshCursorHistory(force: true) }
                case .splash, .claudeDesktop, .openCode, .pi, .vscode, .ccSwitch:
                    break
                }
            }
        }
    }

    private func clearOcxBackoffAndStamps() {
        for key in Array(retryRecords.keys) where key.sourceKind == .ocx {
            retryRecords.removeValue(forKey: key)
        }
    }

    private func clearBackoffAndStamps(for keys: [RefreshSourceKey]) {
        for key in keys {
            retryRecords.removeValue(forKey: key)
            lastHistoryStamps.removeValue(forKey: key)
        }
    }
}
