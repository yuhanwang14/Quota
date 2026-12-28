import Foundation
import QuotaShared

struct ClientContribution {
    private struct ModelDay: Hashable {
        let day: String
        let model: String
    }

    private struct ModelKey: Hashable {
        let source: DataSourceKind
        let model: String
    }

    private(set) var totals: [DataSourceKind: ClientCounts] = [:]
    private(set) var all = ClientCounts()
    private(set) var days: [UsageDayPoint] = []
    private(set) var models: [UsageModelRow] = []
    private(set) var incomplete = false

    init(
        history: ClientUsageHistory?, timeZone: TimeZone, filter: OverviewSourceFilter,
        range: UsageRange, allowedDates: Set<String>, archive: ClaudeArchiveSummary?,
        ocx: UsageReport?, codexDays: [CodexRolloutDayPoint], agyDays: [AgyTokenDayPoint]
    ) {
        guard let history, history.hasUsage, history.timeZone == timeZone,
              filter == .all || filter.sourceKind.map(DataSourceKind.meteredClients.contains) == true
        else { return }
        let cutoff = Self.archiveBoundary(archive)
        var routes: [ModelDay: ClientCounts] = [:]
        let apps = (ocx?.apps ?? []).filter { $0.totalTokens > 0 }
        let clients = Set(apps.compactMap { DataSourceKind.client(named: $0.client) })
        let exclusiveClient = apps.count == 1 && apps.first?.totalTokens == ocx?.summary.totalTokens
        var direct: [DataSourceKind: Set<ModelDay>] = [:]
        if filter == .all {
            for day in ocx?.days ?? [] {
                for model in day.models where model.totalTokens > 0 {
                    let pair = ModelDay(day: day.date, model: ModelCanonicalizer.usageID(for: model))
                    let counts = ClientCounts(input: model.inputTokens, output: model.outputTokens, requests: model.requests)
                    routes[pair, default: ClientCounts()].merge(counts)
                }
            }
            if history.hasUsage(.ccSwitch) {
                for day in codexDays {
                    for model in day.models where model.totalTokens > 0 {
                        direct[.codex, default: []].insert(ModelDay(day: day.date, model: ModelCanonicalizer.canonicalID(model.model)))
                    }
                }
                for day in agyDays {
                    for model in day.models where model.totalTokens > 0 {
                        direct[.agy, default: []].insert(ModelDay(day: day.date, model: ModelCanonicalizer.canonicalID(model.model)))
                    }
                }
            }
        }
        func usesProxy(_ source: DataSourceKind, _ pair: ModelDay, _ counts: ClientCounts) -> Bool {
            guard clients.contains(source), let route = routes[pair], pair.model != ModelCanonicalizer.unclassifiedID else { return false }
            return exclusiveClient || (route.input == counts.input && route.output == counts.output
                && (counts.requests == 0 || route.requests == counts.requests))
        }
        func localRecords(_ ledger: ClientLedger, source: DataSourceKind) -> [ClientUsageKey: ClientCounts] {
            guard source == .claude || source == .claudeDesktop || source == .ccSwitch else {
                return range == .all ? ledger.records : ledger.records.filter { allowedDates.contains($0.key.date) }
            }
            let archivedModels: Set<String> = source == .ccSwitch && filter == .all && cutoff != nil
                ? Set((archive?.models ?? []).map { ModelCanonicalizer.canonicalID($0.model) }) : []
            var daily: [ClientUsageKey: ClientCounts] = [:]
            for (key, value) in ledger.records {
                if Task.isCancelled { return [:] }
                guard range == .all || allowedDates.contains(key.date) else { continue }
                if let cutoff, key.coveredByArchive(through: cutoff) {
                    if source != .ccSwitch { continue }
                    if key.origin == .claude || key.origin == .claudeDesktop, archivedModels.contains(key.model) { continue }
                }
                let localKey = ClientUsageKey(date: key.date, model: key.model, origin: key.origin, archiveDay: nil)
                daily[localKey, default: ClientCounts()].merge(value)
            }
            return daily
        }
        var byModel: [ModelKey: ClientCounts] = [:]
        var byDay: [String: ClientCounts] = [:]
        var dayModels: [String: [UsageModelRow]] = [:]
        let order: [DataSourceKind] = [.claude, .claudeDesktop, .pi, .openCode, .vscode, .ccSwitch]
        for source in order where filter == .all || filter.sourceKind == source {
            guard let ledger = history.ledgers[source] else { continue }
            incomplete = incomplete || ledger.incomplete
            for (key, value) in localRecords(ledger, source: source).sorted(by: Self.sorted) {
                if Task.isCancelled { return }
                let pair = ModelDay(day: key.date, model: key.model)
                if filter == .all {
                    if key.origin == .splash { continue }
                    if key.origin == .ocx && routes[pair] != nil { continue }
                    if usesProxy(source, pair, value) { continue }
                    if source == .ccSwitch, let client = key.origin {
                        if direct[client]?.contains(pair) == true { continue }
                        if usesProxy(client, pair, value) { continue }
                    }
                }
                direct[source, default: []].insert(pair)
                byModel[ModelKey(source: source, model: key.model), default: ClientCounts()].merge(value)
                totals[source, default: ClientCounts()].merge(value)
                byDay[key.date, default: ClientCounts()].merge(value)
                dayModels[key.date, default: []].append(value.row(source: source, model: key.model))
                all.merge(value)
            }
        }
        models = byModel.map { key, counts in counts.row(source: key.source, model: key.model) }
            .sorted { ($0.provider.rawValue, $0.model) < ($1.provider.rawValue, $1.model) }
        days = byDay.keys.sorted().compactMap { day in
            guard let values = byDay[day] else { return nil }
            return UsageDayPoint(
                date: day, requests: values.requests, measuredRequests: values.requests, reportedRequests: values.requests,
                totalTokens: values.total, estimatedCostUsd: values.cost, unpricedTokens: values.unpriced, models: dayModels[day] ?? []
            )
        }
    }

    static func archiveBoundary(_ archive: ClaudeArchiveSummary?) -> String? {
        guard let archive, archive.totalTokensIncludingCache > 0 else { return nil }
        let bounds = [archive.lastComputedDate, archive.tokenSpan?.end, archive.dailyUsage.map(\.date).max()]
        return bounds.compactMap { $0 }.filter { day in
            guard let date = TimestampNormalizer.startOfDay(dateString: day, timeZone: .gmt) else { return false }
            return TimestampNormalizer.utcDayString(from: date) == day
        }.max()
    }

    private static func sorted(
        _ lhs: (key: ClientUsageKey, value: ClientCounts), _ rhs: (key: ClientUsageKey, value: ClientCounts)
    ) -> Bool {
        (lhs.key.date, lhs.key.model, lhs.key.origin?.rawValue ?? "")
            < (rhs.key.date, rhs.key.model, rhs.key.origin?.rawValue ?? "")
    }

    var sources: [DataSourceKind] {
        DataSourceKind.allCases.filter { totals[$0] != nil }
    }

    var providers: [UsageProviderRow] {
        sources.compactMap { source in
            guard let counts = totals[source] else { return nil }
            return UsageProviderRow(
                provider: source.usageProvider, requests: counts.requests, measuredRequests: counts.requests,
                excludedRequests: counts.unpricedRequests, inputTokens: counts.input, outputTokens: counts.output,
                cacheReadInputTokens: counts.read, cacheCreationInputTokens: counts.write,
                cacheObservedInputTokens: counts.observed > 0 ? counts.observed : nil, totalTokens: counts.total,
                shareRatio: 0, estimatedCostUsd: counts.cost, unpricedTokens: counts.unpriced
            )
        }
    }

    var apps: [UsageAppRow] {
        sources.compactMap { source in
            guard source != .claude, let counts = totals[source] else { return nil }
            return UsageAppRow(
                id: "local-\(source.rawValue)", client: source.displayName, requests: counts.requests,
                measuredRequests: counts.requests, excludedRequests: counts.unpricedRequests, totalTokens: counts.total,
                shareRatio: 0, estimatedCostUsd: counts.cost, unpricedTokens: counts.unpriced
            )
        }
    }
}
