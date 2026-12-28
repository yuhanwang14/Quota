import Foundation
import QuotaShared

struct SplashUsage {
    private static let provider = ProviderID(rawValue: "splash-local")
    private static let proxyProvider = ProviderID(rawValue: "qwen-local")
    static func isProxyCopy(_ row: UsageModelRow) -> Bool {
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
        let undated = history?.undated(in: range, now: now) ?? .init()
        metrics = nativeDays.values.reduce(undated) { $0.adding($1) }
        let aggregate = proxy?.models.filter(Self.isProxyCopy) ?? []
        let proxyDays = proxy?.days ?? []
        let localRows = aggregate.isEmpty ? proxyDays.flatMap { $0.models.filter(Self.isProxyCopy) } : aggregate
        copies = localRows
        let routed = Counts(localRows)
        let exclusive = !localRows.isEmpty && proxy.map { routed.covers($0.summary) } == true
        onlyProxyCopies = exclusive
        var result = Self.removingCopies(from: exclusive ? nil : proxy, routed: routed)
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

        var hasUsage: Bool { tokens > 0 || requests > 0 }

        func covers(_ summary: UsageSummary) -> Bool {
            tokens == summary.totalTokens && requests == summary.requests
        }

        mutating func subtract(_ other: Self) {
            tokens = SaturatingMath.clampedSub(tokens, other.tokens)
            requests = SaturatingMath.clampedSubInt(requests, other.requests)
            measured = min(requests, SaturatingMath.clampedSubInt(measured, other.measured))
        }
    }

    private static func daysCoverSummary(_ report: UsageReport) -> Bool {
        report.days.reduce(Int64.zero) { SaturatingMath.add($0, $1.totalTokens) } == report.summary.totalTokens
            && report.days.reduce(0) { SaturatingMath.addInt($0, $1.requests) } == report.summary.requests
    }

    static func rebuildProxyReport(_ report: UsageReport, matchingDays: [UsageDayPoint]) -> UsageReport? {
        let aggregate = report.models.filter(isProxyCopy)
        guard !aggregate.isEmpty else {
            return UsageMerger.rebuildOcxReport(from: report, matchingDays: matchingDays)
        }
        if matchingDays.count == report.days.count, daysCoverSummary(report) {
            return report
        }
        let routed = Counts(aggregate)
        if routed.covers(report.summary) { return nil }
        let result = removingCopies(from: report, routed: routed)
        let dates = Set(matchingDays.map(\.date))
        let kept = result.days.filter {
            dates.contains($0.date) && ($0.requests > 0 || $0.totalTokens > 0 || !$0.models.isEmpty || ($0.ocxNativeCostUsd ?? 0) > 0)
        }
        guard !kept.isEmpty || result.incomplete else { return nil }
        return UsageMerger.rebuildOcxReport(from: report, matchingDays: kept, incomplete: result.incomplete)
    }

    private static func removingCopies(from report: UsageReport?, routed: Counts) -> (days: [UsageDayPoint], incomplete: Bool) {
        guard let report else { return ([], false) }
        let days = report.days
        guard routed.hasUsage else { return (days, false) }
        var remaining = routed
        var gaps: [Int] = []
        var missingTokens: Int64 = 0
        var missingRequests = 0
        var result = days
        for (index, day) in days.enumerated() {
            let duplicates = Counts(day.models.filter(isProxyCopy))
            remaining.subtract(duplicates)
            var missing = Counts(day)
            missing.subtract(Counts(day.models))
            if missing.hasUsage {
                gaps.append(index)
                missingTokens = SaturatingMath.add(missingTokens, missing.tokens)
                missingRequests = SaturatingMath.addInt(missingRequests, missing.requests)
            }
            if duplicates.hasUsage {
                var kept = Counts(day)
                kept.subtract(duplicates)
                result[index] = cleaned(day, keeping: kept)
            }
        }
        guard remaining.hasUsage || gaps.count == 1 else { return (result, false) }
        let fits = daysCoverSummary(report) && remaining.tokens <= missingTokens && remaining.requests <= missingRequests
        if fits, gaps.count == 1, let index = gaps.first {
            let day = result[index]
            var kept = Counts(day)
            kept.subtract(remaining)
            var gap = kept
            gap.subtract(Counts(day.models))
            let restored = gap.hasUsage ? missingModels(in: report, matching: gap) : []
            result[index] = cleaned(day, keeping: kept, restoring: restored)
            return (result, gap.hasUsage && restored.isEmpty)
        }
        guard remaining.hasUsage else { return (result, false) }
        let allMissingAreCopies = fits && remaining.tokens == missingTokens && remaining.requests == missingRequests
        for index in gaps {
            let day = result[index]
            result[index] = cleaned(day, keeping: Counts(day.models))
        }
        return (result, !allMissingAreCopies)
    }

    private static func missingModels(in report: UsageReport, matching gap: Counts) -> [UsageModelRow] {
        guard Counts(report.models).covers(report.summary) else { return [] }
        let hosted = report.days.flatMap(\.models).filter { !isProxyCopy($0) }
        let daily = Dictionary(grouping: hosted, by: OcxRoute.init)
        let range = Dictionary(grouping: report.models, by: OcxRoute.init)
        for (route, rows) in daily {
            guard let aggregate = range[route] else { return [] }
            let expected = Counts(aggregate)
            let actual = Counts(rows)
            guard actual.tokens == expected.tokens, actual.requests == expected.requests else { return [] }
        }
        let missing = report.models.filter { !isProxyCopy($0) && daily[OcxRoute($0)] == nil }
        let counts = Counts(missing)
        guard counts.tokens == gap.tokens, counts.requests == gap.requests,
              missing.allSatisfy({
                  OcxRoute($0).isIdentifiable && !$0.isUnclassified && $0.resolvedModel == nil
                      && $0.supplementedCostUsd == 0 && !$0.hasInvalidCost
              })
        else { return [] }
        return missing
    }

    private static func cleaned(
        _ day: UsageDayPoint, keeping kept: Counts, restoring restored: [UsageModelRow] = []
    ) -> UsageDayPoint {
        UsageDayPoint(
            date: day.date, requests: kept.requests, measuredRequests: kept.measured,
            reportedRequests: min(day.reportedRequests, kept.measured), hasReportedRequests: day.hasReportedRequests,
            totalTokens: kept.tokens, estimatedCostUsd: day.estimatedCostUsd,
            ocxNativeCostUsd: day.ocxNativeCostUsd, supplementedCostUsd: day.supplementedCostUsd,
            actualSpendUsd: day.actualSpendUsd, hasInvalidCost: day.hasInvalidCost,
            unpricedTokens: min(day.unpricedTokens, kept.tokens),
            models: day.models.filter { !isProxyCopy($0) } + restored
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

    func accounts(_ proxy: UsageReport?) -> [UsageAccountRow] {
        guard let proxy, !onlyProxyCopies else { return [] }
        guard !copies.isEmpty else { return proxy.accounts }
        guard proxy.accounts.count == 1, let account = proxy.accounts.first, !account.isAmbiguous,
              account.requests == proxy.summary.requests, account.totalTokens == proxy.summary.totalTokens
        else { return [] }

        let requests = adjustedCount(account.requests, removing: \.requests, adding: 0)
        let measured = min(requests, adjustedCount(account.measuredAttempts, removing: \.measuredRequests, adding: 0))
        let tokens = adjusted(account.totalTokens, removing: \.totalTokens, adding: 0)
        return [UsageAccountRow(
            id: account.id, accountLogLabel: account.accountLogLabel, isAmbiguous: false,
            requests: requests, measuredAttempts: measured,
            excludedRequests: min(requests, adjustedCount(account.excludedRequests, removing: \.excludedRequests, adding: 0)),
            inputTokens: account.inputTokens.map { adjusted($0, removing: \.inputTokens, adding: 0) },
            outputTokens: account.outputTokens.map { adjusted($0, removing: \.outputTokens, adding: 0) },
            cacheReadInputTokens: account.cacheReadInputTokens.map { adjusted($0, removing: \.cacheReadInputTokens, adding: 0) },
            cacheCreationInputTokens: account.cacheCreationInputTokens.map { adjusted($0, removing: \.cacheCreationInputTokens, adding: 0) },
            totalTokens: tokens, usageCoverageRatio: requests > 0 ? Double(measured) / Double(requests) : 0,
            estimatedCostUsd: account.estimatedCostUsd, ocxNativeCostUsd: account.ocxNativeCostUsd,
            hasInvalidCost: account.hasInvalidCost, unpricedTokens: min(tokens, account.unpricedTokens)
        )]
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
