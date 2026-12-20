import Foundation
import QuotaShared

struct SplashUsage {
    private static let provider = ProviderID(rawValue: "splash-local")
    private static let proxyProvider = ProviderID(rawValue: "qwen-local")
    private static func isProxyCopy(_ row: UsageModelRow) -> Bool {
        row.provider == proxyProvider && row.model == ModelPriceCatalog.managedLocalModel
    }

    let days: [UsageDayPoint]
    let onlyProxyCopies: Bool
    let hasUndatedUsage: Bool
    private let copies: [UsageModelRow]
    let metrics: LocalModelMetrics

    init(
        history: LocalModelHistory?, proxy: UsageReport?, range: UsageRange,
        source: OverviewSourceFilter, now: Date, timeZone: TimeZone
    ) {
        let history = source.includesSplash && history?.timeZone == timeZone ? history : nil
        let nativeDays = history?.selected(range, now: now) ?? [:]
        let undated = range == .all ? history?.unassigned ?? .init() : .init()
        metrics = nativeDays.values.reduce(undated) { $0.adding($1) }
        let aggregate = proxy?.models.filter(Self.isProxyCopy) ?? []
        let proxyDays = proxy?.days ?? []
        let localRows = aggregate.isEmpty ? proxyDays.flatMap { $0.models.filter(Self.isProxyCopy) } : aggregate
        copies = localRows
        let routed = Counts(localRows)
        let exclusive = !localRows.isEmpty && routed.tokens == proxy?.summary.totalTokens && routed.requests == proxy?.summary.requests
        onlyProxyCopies = exclusive
        var result = Self.removingCopies(from: exclusive ? [] : proxyDays, routed: routed)
        hasUndatedUsage = undated.requests > 0 || result.incomplete
        for (date, row) in nativeDays where row.requests > 0 || row.totalTokens > 0 {
            result.days.append(UsageDayPoint(
                date: date, requests: row.requests, measuredRequests: row.requests, reportedRequests: row.requests,
                totalTokens: row.totalTokens, estimatedCostUsd: 0, models: [Self.modelRow(row)]
            ))
        }
        days = result.days
    }

    var hasNative: Bool { metrics.requests > 0 || metrics.totalTokens > 0 }
    var changesTotals: Bool { hasNative || !copies.isEmpty }

    func adjusted(_ total: Int64, removing key: KeyPath<UsageModelRow, Int64>, adding value: Int64) -> Int64 {
        SaturatingMath.add(copies.reduce(total) { SaturatingMath.clampedSub($0, $1[keyPath: key]) }, value)
    }

    func adjustedCount(_ total: Int, removing key: KeyPath<UsageModelRow, Int>, adding value: Int) -> Int {
        SaturatingMath.addInt(copies.reduce(total) { SaturatingMath.clampedSubInt($0, $1[keyPath: key]) }, value)
    }

    func observedInput(_ total: Int64?) -> Int64? {
        if !changesTotals { return total }
        let remaining = copies.reduce(total ?? 0) { SaturatingMath.clampedSub($0, $1.cacheObservedInputTokens ?? 0) }
        let value = SaturatingMath.add(remaining, metrics.inputTokens)
        return value > 0 ? value : nil
    }

    private struct Counts {
        var tokens: Int64
        var requests: Int
        var measured: Int

        init(_ rows: [UsageModelRow]) {
            tokens = rows.reduce(0) { SaturatingMath.add($0, $1.totalTokens) }
            requests = rows.reduce(0) { SaturatingMath.addInt($0, $1.requests) }
            measured = rows.reduce(0) { SaturatingMath.addInt($0, $1.measuredRequests) }
        }

        init(_ day: UsageDayPoint) {
            tokens = day.totalTokens
            requests = day.requests
            measured = day.measuredRequests
        }

        mutating func subtract(_ other: Self) {
            tokens = SaturatingMath.clampedSub(tokens, other.tokens)
            requests = SaturatingMath.clampedSubInt(requests, other.requests)
            measured = min(requests, SaturatingMath.clampedSubInt(measured, other.measured))
        }
    }

    private static func removingCopies(from days: [UsageDayPoint], routed: Counts) -> (days: [UsageDayPoint], incomplete: Bool) {
        guard routed.tokens > 0 || routed.requests > 0 else { return (days, false) }
        var remaining = routed
        var gaps = Set<Int>()
        var result = days
        for (index, day) in days.enumerated() {
            let duplicates = Counts(day.models.filter(isProxyCopy))
            remaining.subtract(duplicates)
            var missing = Counts(day)
            missing.subtract(Counts(day.models))
            if missing.tokens > 0 || missing.requests > 0 { gaps.insert(index) }
            if duplicates.tokens > 0 || duplicates.requests > 0 {
                var kept = Counts(day)
                kept.subtract(duplicates)
                result[index] = cleaned(day, keeping: kept)
            }
        }
        guard remaining.tokens > 0 || remaining.requests > 0 else { return (result, false) }
        for index in gaps {
            let day = result[index]
            var kept = Counts(day)
            if gaps.count == 1 {
                kept.subtract(remaining)
            } else {
                kept = Counts(day.models)
            }
            result[index] = cleaned(day, keeping: kept)
        }
        return (result, gaps.count != 1)
    }

    private static func cleaned(_ day: UsageDayPoint, keeping kept: Counts) -> UsageDayPoint {
        UsageDayPoint(
            date: day.date, requests: kept.requests, measuredRequests: kept.measured,
            totalTokens: kept.tokens, estimatedCostUsd: day.estimatedCostUsd,
            models: day.models.filter { !isProxyCopy($0) }
        )
    }

    private static func modelRow(_ metrics: LocalModelMetrics) -> UsageModelRow {
        UsageModelRow(
            provider: Self.provider, model: ModelPriceCatalog.managedLocalModel,
            requests: metrics.requests, measuredRequests: metrics.requests,
            inputTokens: metrics.inputTokens, outputTokens: metrics.outputTokens,
            cacheReadInputTokens: metrics.cacheReadTokens, cacheCreationInputTokens: 0,
            cacheObservedInputTokens: metrics.inputTokens, totalTokens: metrics.totalTokens,
            throughputTokensPerSec: metrics.throughputTokensPerSec,
            timedOutputTokens: metrics.timedOutputTokens, timedDurationMs: metrics.timedDurationMs,
            estimatedCostUsd: 0
        )
    }

    func models(_ proxy: [UsageModelRow]) -> [UsageModelRow] {
        var rows = copies.isEmpty ? proxy : proxy.filter { !Self.isProxyCopy($0) }
        if hasNative {
            rows.append(Self.modelRow(metrics))
        }
        return rows
    }

    func providers(_ proxy: [UsageProviderRow]) -> [UsageProviderRow] {
        guard changesTotals else { return proxy }
        var rows = proxy.filter { $0.provider != Self.proxyProvider || copies.isEmpty }
        for row in proxy where row.provider == Self.proxyProvider && !copies.isEmpty {
            let count = adjustedCount(row.requests, removing: \.requests, adding: 0)
            let tokens = adjusted(row.totalTokens, removing: \.totalTokens, adding: 0)
            if count > 0 || tokens > 0 {
                rows.append(UsageProviderRow(
                    provider: row.provider, requests: count,
                    measuredRequests: adjustedCount(row.measuredRequests, removing: \.measuredRequests, adding: 0),
                    excludedRequests: adjustedCount(row.excludedRequests, removing: \.excludedRequests, adding: 0),
                    inputTokens: adjusted(row.inputTokens, removing: \.inputTokens, adding: 0),
                    outputTokens: adjusted(row.outputTokens, removing: \.outputTokens, adding: 0),
                    cacheReadInputTokens: adjusted(row.cacheReadInputTokens, removing: \.cacheReadInputTokens, adding: 0),
                    cacheCreationInputTokens: adjusted(row.cacheCreationInputTokens, removing: \.cacheCreationInputTokens, adding: 0),
                    totalTokens: tokens, shareRatio: 0, estimatedCostUsd: row.estimatedCostUsd,
                    unpricedTokens: adjusted(row.unpricedTokens, removing: \.unpricedTokens, adding: 0)
                ))
            }
        }
        if hasNative {
            rows.append(UsageProviderRow(
                provider: Self.provider, requests: metrics.requests, measuredRequests: metrics.requests,
                inputTokens: metrics.inputTokens, outputTokens: metrics.outputTokens,
                cacheReadInputTokens: metrics.cacheReadTokens, cacheObservedInputTokens: metrics.inputTokens,
                totalTokens: metrics.totalTokens, throughputTokensPerSec: metrics.throughputTokensPerSec,
                timedOutputTokens: metrics.timedOutputTokens, timedDurationMs: metrics.timedDurationMs,
                shareRatio: 0, estimatedCostUsd: 0
            ))
        }
        return rows
    }

    func apps(_ proxy: UsageReport?) -> [UsageAppRow] {
        var rows = proxy?.apps ?? []
        if !copies.isEmpty, let source = proxy?.summary {
            let requests = adjustedCount(source.requests, removing: \.requests, adding: 0)
            let tokens = adjusted(source.totalTokens, removing: \.totalTokens, adding: 0)
            let routed = Counts(copies)
            let anonymous = rows.filter {
                ($0.client == "unknown" || $0.client == "unclassified")
                    && $0.requests > 0 && $0.requests <= routed.requests && $0.totalTokens > 0
                    && $0.totalTokens <= routed.tokens && $0.excludedRequests == $0.requests
            }
            if onlyProxyCopies {
                rows = []
            } else if anonymous.reduce(0, { SaturatingMath.add($0, $1.totalTokens) }) == routed.tokens,
                      anonymous.reduce(0, { SaturatingMath.addInt($0, $1.requests) }) == routed.requests {
                let ids = Set(anonymous.map(\.id))
                rows.removeAll { ids.contains($0.id) }
            } else if rows.reduce(0, { SaturatingMath.add($0, $1.totalTokens) }) > tokens {
                rows = [UsageAppRow(
                    client: "ocx", requests: requests,
                    measuredRequests: adjustedCount(source.measuredRequests, removing: \.measuredRequests, adding: 0),
                    excludedRequests: adjustedCount(source.excludedRequests, removing: \.excludedRequests, adding: 0),
                    totalTokens: tokens, shareRatio: 0, estimatedCostUsd: source.estimatedCostUsd,
                    unpricedTokens: adjusted(source.unpricedTokens, removing: \.unpricedTokens, adding: 0)
                )]
            }
        }
        if hasNative {
            rows.append(UsageAppRow(
                client: "Splash", requests: metrics.requests, measuredRequests: metrics.requests,
                totalTokens: metrics.totalTokens, shareRatio: 0, estimatedCostUsd: 0,
                throughputTokensPerSec: metrics.throughputTokensPerSec
            ))
        }
        return rows
    }
}
