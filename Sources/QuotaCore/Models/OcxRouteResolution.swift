import Foundation

struct OcxRoute: Hashable, Sendable {
    let provider: ProviderID
    let model: String

    init(_ row: UsageModelRow) {
        provider = row.provider
        model = row.model
    }

    var isIdentifiable: Bool {
        provider != .unknown && [provider.rawValue, model].allSatisfy {
            !$0.isEmpty && !$0.contains(TextSanitizer.redactedPlaceholder)
                && !$0.contains(TextSanitizer.pathRedactedPlaceholder)
        }
    }
}

enum OcxRouteResolution {
    static func ranking(in report: UsageReport) -> [UsageModelRow] {
        guard report.models.contains(where: { $0.resolvedModel != nil }),
              report.days.contains(where: { $0.models.contains { $0.resolvedModel != nil } })
        else { return report.models }
        let range = Dictionary(grouping: report.models, by: OcxRoute.init)
        let daily = Dictionary(grouping: report.days.flatMap(\.models), by: OcxRoute.init)
        return report.models.flatMap { row -> [UsageModelRow] in
            let route = OcxRoute(row)
            guard row.resolvedModel != nil, range[route]?.count == 1, let rows = daily[route] else { return [row] }
            let requested = ModelCanonicalizer.canonicalID(row.model, provider: row.provider)
            let reported = ModelCanonicalizer.usageID(for: row)
            guard reported != requested, rows.contains(where: { day in
                let resolved = ModelCanonicalizer.usageID(for: day)
                return resolved != requested && resolved != reported
            }) else { return [row] }
            guard route.isIdentifiable, !row.isUnclassified, reconciles(rows, with: row) else {
                return [row.resolving(to: nil)]
            }
            return rows
        }
    }

    private static func reconciles(_ rows: [UsageModelRow], with range: UsageModelRow) -> Bool {
        guard !range.hasInvalidCost, !rows.contains(where: \.hasInvalidCost),
              rows.reduce(0, { SaturatingMath.addInt($0, $1.requests) }) == range.requests,
              rows.reduce(0.0, { $0 + $1.supplementedCostUsd }) == range.supplementedCostUsd
        else { return false }
        let tokenKeys: [KeyPath<UsageModelRow, Int64>] = [
            \.totalTokens, \.inputTokens, \.outputTokens, \.cacheReadInputTokens, \.cacheCreationInputTokens, \.unpricedTokens
        ]
        for key in tokenKeys {
            let total = rows.reduce(Int64.zero) { SaturatingMath.add($0, $1[keyPath: key]) }
            if total != range[keyPath: key] { return false }
        }
        let costKeys: [KeyPath<UsageModelRow, Double?>] = [\.ocxNativeCostUsd, \.estimatedCostUsd, \.actualSpendUsd]
        for key in costKeys {
            let costs = rows.compactMap { $0[keyPath: key] }
            let total: Double? = costs.isEmpty ? nil : costs.reduce(0, +)
            if total != range[keyPath: key] { return false }
        }
        return true
    }

    static func resolving(_ days: [UsageDayPoint], in report: UsageReport) -> [UsageDayPoint] {
        guard report.models.contains(where: { $0.resolvedModel != nil }) else { return days }
        let groups = Dictionary(grouping: report.models, by: OcxRoute.init)
        var candidates = groups.compactMapValues { rows -> UsageModelRow? in
            guard rows.count == 1, let row = rows.first, row.requests == 1,
                  row.resolvedModel != nil, row.totalTokens > 0, row.hasReportedTotalTokens,
                  OcxRoute(row).isIdentifiable, !row.isUnclassified,
                  ModelCanonicalizer.usageID(for: row) != ModelCanonicalizer.canonicalID(row.model, provider: row.provider)
            else { return nil }
            return row
        }
        guard !candidates.isEmpty else { return days }
        var seen = Set<OcxRoute>()
        for day in report.days {
            for row in day.models {
                let route = OcxRoute(row)
                guard let range = candidates[route] else { continue }
                if !seen.insert(route).inserted || !matches(row, range) {
                    candidates.removeValue(forKey: route)
                }
            }
        }
        guard !candidates.isEmpty else { return days }
        return days.map { day in
            var models = day.models
            var changed = false
            for (index, row) in day.models.enumerated() {
                let route = OcxRoute(row)
                if seen.contains(route), let resolved = candidates[route]?.resolvedModel {
                    models[index] = row.resolving(to: resolved)
                    changed = true
                }
            }
            return changed ? day.replacingModels(models) : day
        }
    }

    private static func matches(_ day: UsageModelRow, _ range: UsageModelRow) -> Bool {
        guard day.resolvedModel == nil, day.requests == range.requests,
              day.hasReportedTotalTokens, day.totalTokens == range.totalTokens else { return false }
        guard day.hasTokenBreakdown && range.hasTokenBreakdown else { return true }
        return day.inputTokens == range.inputTokens && day.outputTokens == range.outputTokens
            && day.cacheReadInputTokens == range.cacheReadInputTokens
            && day.cacheCreationInputTokens == range.cacheCreationInputTokens
    }
}

private extension UsageModelRow {
    func resolving(to resolved: String?) -> UsageModelRow {
        UsageModelRow(
            provider: provider, model: model, resolvedModel: resolved,
            requests: requests, measuredRequests: measuredRequests, excludedRequests: excludedRequests,
            inputTokens: inputTokens, outputTokens: outputTokens, cacheReadInputTokens: cacheReadInputTokens,
            cacheCreationInputTokens: cacheCreationInputTokens, excludedCacheCreationTokens: excludedCacheCreationTokens,
            cacheObservedInputTokens: cacheObservedInputTokens, totalTokens: totalTokens,
            hasReportedTotalTokens: hasReportedTotalTokens, cacheHitRate: rawCacheHitRate,
            throughputTokensPerSec: throughputTokensPerSec, timedOutputTokens: timedOutputTokens,
            timedDurationMs: timedDurationMs, estimatedCostUsd: estimatedCostUsd, ocxNativeCostUsd: ocxNativeCostUsd,
            supplementedCostUsd: supplementedCostUsd, actualSpendUsd: actualSpendUsd,
            hasTokenBreakdown: hasTokenBreakdown, hasInvalidCost: hasInvalidCost,
            unpricedTokens: unpricedTokens, shareRatio: shareRatio, isUnclassified: isUnclassified
        )
    }
}

extension UsageDayPoint {
    func replacingModels(_ models: [UsageModelRow]) -> UsageDayPoint {
        UsageDayPoint(
            date: date, requests: requests, measuredRequests: measuredRequests,
            reportedRequests: reportedRequests, hasReportedRequests: hasReportedRequests,
            totalTokens: totalTokens, nonCachedTokens: nonCachedTokens, estimatedCostUsd: estimatedCostUsd,
            ocxNativeCostUsd: ocxNativeCostUsd, supplementedCostUsd: supplementedCostUsd,
            actualSpendUsd: actualSpendUsd, hasInvalidCost: hasInvalidCost, unpricedTokens: unpricedTokens,
            models: models
        )
    }
}
