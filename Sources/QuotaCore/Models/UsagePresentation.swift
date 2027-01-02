import Foundation

public enum UsageSourceAccess: Equatable, Sendable {
    case checking
    case unavailable(disabled: Bool)
    case quotaOnly
    case activityOnly
    case ready
}

public enum EmptyUsageState: Equatable, Sendable {
    case loading
    case reportedFailure
    case noActivity
}

extension CoordinatorSnapshot {
    public func codexErrorAffects(
        _ range: UsageRange, filter: OverviewSourceFilter, now: Date = Date(), timeZone: TimeZone = .current
    ) -> Bool {
        guard filter.includesCodex, let error = codexTokenHistory.lastError, error != .fileMissing else { return false }
        guard error.isPartialRead, filter.includesOcx, sourceAvailability.isActive(.ocx),
              let upperBound = codexTokenHistory.value?.scanUpperBound,
              let all = ocxUsageAll.value,
              let cutoff = CodexHistoryReader.resolveCutoffDate(
                  ocxAll: all, fallbackWindowStart: ocxUsageToday.value?.snapshotWindowStart, fallbackTimeZone: timeZone
              ),
              let start = range.start(endingAt: now, timeZone: timeZone) else { return true }
        return upperBound > start || cutoff > start
    }

    public func emptyUsageState(for range: UsageRange, filter: OverviewSourceFilter) -> EmptyUsageState {
        var loading = false
        var failure = false
        func include<V>(_ state: SourceFetchState<V>, source: DataSourceKind) {
            guard sourceAvailability.isActive(source) else { return }
            if state.isRefreshing, state.value == nil { loading = true }
            if let error = state.lastError, source == .ocx || error != .fileMissing { failure = true }
        }
        if filter.includesOcx { include(usageState(for: range), source: .ocx) }
        if filter.includesCodex, codexTokenHistory.lastError == nil || codexErrorAffects(range, filter: filter) {
            include(codexTokenHistory, source: .codex)
        }
        if filter.includesClaude { include(claudeHistory, source: .claude) }
        if filter.includesAgy, sourceAvailability.agyHistoryRootInstalled { include(agyTokenHistory, source: .agy) }
        if failure { return .reportedFailure }
        return loading ? .loading : .noActivity
    }

    public var usageSourceAccess: UsageSourceAccess {
        if localModel != nil || clientHistory?.hasUsage == true { return .ready }
        guard hasProbedSourceAvailability else {
            if ocxUsageToday.value != nil || ocxUsage7d.value != nil || ocxUsage30d.value != nil
                || ocxUsageAll.value != nil || codexTokenHistory.value != nil
                || claudeHistory.value != nil || agyTokenHistory.value != nil {
                return .ready
            }
            return .checking
        }
        let sources = sourceAvailability
        if sources.isActive(.ocx) || sources.isActive(.codex) || sources.isActive(.claude)
            || (sources.isActive(.agy) && sources.agyHistoryRootInstalled) { return .ready }
        if sources.isActive(.cursor) { return .activityOnly }
        if sources.isQuotaActive(.agy) { return .quotaOnly }
        return .unavailable(disabled: sources.availability.values.contains(.disabled))
    }

    public var preferredPanelTab: PanelTabKind {
        guard hasProbedSourceAvailability, !sourceAvailability.isQuotaActive(.ocx),
              !sourceAvailability.isQuotaActive(.agy) else { return .quota }
        return usageSourceAccess == .ready || usageSourceAccess == .activityOnly ? .usage : .quota
    }
}

public enum RequestEvidence: Equatable, Sendable {
    case complete
    case partial
    case unavailable
}

extension OverviewReport {
    public var singleHistoryDay: String? {
        range == .all && days.count == 1 && summary.meteredDays == 1 ? days.first?.date : nil
    }

    public var requestEvidence: RequestEvidence {
        let missing = sourceTotals?.contains { $0.requests == nil && $0.tokens > 0 }
            ?? (sourceFilter == .claude || participatingSources.contains(.claude))
        guard missing else { return .complete }
        return summary.requests > 0 ? .partial : .unavailable
    }
}

extension OverviewBreakdownRow {
    public var requestEvidence: RequestEvidence {
        if requests == 0, totalTokens > 0 { return .unavailable }
        if sources.contains(where: { $0.requests == 0 && $0.totalTokens > 0 })
            || rawProviderKeys?.contains("claude-code") == true { return .partial }
        return .complete
    }
}

public struct SourceUsageTotal: Codable, Equatable, Sendable, Identifiable {
    public let source: OverviewSourceFilter
    public let requests: Int?
    public let tokens: Int64
    public let cost: Double?
    public let actualSpend: Double?
    public let supplement: Double

    public var id: OverviewSourceFilter { source }

    init(
        _ source: OverviewSourceFilter, requests: Int?, tokens: Int64, cost: Double?,
        actualSpend: Double? = nil, supplement: Double = 0
    ) {
        self.source = source
        self.requests = requests
        self.tokens = tokens
        self.cost = cost
        self.actualSpend = actualSpend
        self.supplement = supplement
    }
}

public enum ActivitySelection {
    public static func adjacent<Item: Identifiable>(in items: [Item], selected: Item.ID?, step: Int) -> Item? {
        guard !items.isEmpty else { return nil }
        guard let selected, let index = items.firstIndex(where: { $0.id == selected }) else {
            return step < 0 ? items.last : items.first
        }
        let target = min(items.count - 1, max(0, index + step.signum()))
        return items[target]
    }
}

extension OverviewHeatmapCell {
    public var inspectedDay: OverviewDayPoint? {
        guard inWindow else { return nil }
        return dayPoint ?? OverviewDayPoint(
            date: date, requests: 0, measuredRequests: 0, totalTokens: 0,
            estimatedCostUsd: nil, tokensByFamily: [:]
        )
    }
}

extension OverviewHeatmapModel {
    public func adjacentDay(to date: String?, step: Int) -> OverviewDayPoint? {
        ActivitySelection.adjacent(
            in: weeks.flatMap { $0.cells.compactMap(\.inspectedDay) }, selected: date, step: step
        )
    }
}
