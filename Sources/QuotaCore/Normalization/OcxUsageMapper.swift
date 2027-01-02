import Foundation

public enum OcxUsageMapper {
    public static let derivedCostAlgorithmVersion: Int = 5

    private struct RawReport: Decodable {
        let range: String?
        let surface: String?
        let since: FlexibleTimestamp?
        let until: FlexibleTimestamp?
        let generatedAt: FlexibleTimestamp?
        let snapshotWindowStart: FlexibleTimestamp?
        let snapshotWindowEnd: FlexibleTimestamp?
        let summary: RawSummary?
        let days: LossyDecodableArray<RawDay>?
        let models: LossyDecodableArray<RawModel>?
        let providers: LossyDecodableArray<RawProvider>?
        let apps: LossyDecodableArray<RawApp>?
        let accounts: LossyDecodableArray<RawAccount>?
        let historyTruncated: Bool?
        let entriesTruncated: Bool?
        let entriesDropped: Int?
        let usageIncomplete: Bool?
        let usageIncompleteReason: String?
    }

    private struct RawSummary: Decodable {
        let requests: Int?
        let measuredRequests: Int?
        let reportedRequests: Int?
        let estimatedRequests: Int?
        let unreportedRequests: Int?
        let unsupportedRequests: Int?
        let pricedRequests: Int?
        let unpricedRequests: Int?
        let unmeteredRequests: Int?
        let inputTokens: Int64?
        let outputTokens: Int64?
        let cachedInputTokens: Int64?
        let cacheReadInputTokens: Int64?
        let cacheCreationInputTokens: Int64?
        let cacheObservedInputTokens: Int64?
        let reasoningOutputTokens: Int64?
        let totalTokens: Int64?
        let coverageRatio: Double?
        let estimatedCostUsd: FlexibleCostField?
        let throughputOutputTokens: Int64?
        let throughputDurationMs: Int64?
        let throughputTokensPerSec: Double?
        let cacheHitRate: Double?
    }

    private struct RawDay: Decodable {
        let date: String?
        let requests: Int?
        let measuredRequests: Int?
        let reportedRequests: Int?
        let totalTokens: Int64?
        let estimatedCostUsd: FlexibleCostField?
        let models: LossyDecodableArray<RawModel>?
    }

    private struct RawModel: Decodable {
        let provider: String?
        let model: String?
        let resolvedModel: String?
        let requests: Int?
        let measuredRequests: Int?
        let pricedRequests: Int?
        let unpricedRequests: Int?
        let inputTokens: Int64?
        let outputTokens: Int64?
        let cachedInputTokens: Int64?
        let cacheReadInputTokens: Int64?
        let cacheCreationInputTokens: Int64?
        let cacheObservedInputTokens: Int64?
        let totalTokens: Int64?
        let cacheHitRate: Double?
        let throughputTokensPerSec: Double?
        let estimatedCostUsd: FlexibleCostField?
        let shareRatio: Double?
    }

    private struct RawProvider: Decodable {
        let provider: String?
        let requests: Int?
        let measuredRequests: Int?
        let pricedRequests: Int?
        let unpricedRequests: Int?
        let inputTokens: Int64?
        let outputTokens: Int64?
        let cachedInputTokens: Int64?
        let cacheReadInputTokens: Int64?
        let cacheCreationInputTokens: Int64?
        let cacheObservedInputTokens: Int64?
        let totalTokens: Int64?
        let cacheHitRate: Double?
        let throughputTokensPerSec: Double?
        let shareRatio: Double?
        let estimatedCostUsd: FlexibleCostField?
    }

    private struct RawApp: Decodable {
        let client: String?
        let requests: Int?
        let measuredRequests: Int?
        let pricedRequests: Int?
        let unpricedRequests: Int?
        let totalTokens: Int64?
        let shareRatio: Double?
        let estimatedCostUsd: FlexibleCostField?
    }

    private struct RawAccount: Decodable {
        let accountLogLabel: String?
        let ambiguous: Bool?
        let requests: Int?
        let measuredAttempts: Int?
        let pricedAttempts: Int?
        let unpricedAttempts: Int?
        let unmeteredAttempts: Int?
        let inputTokens: Int64?
        let outputTokens: Int64?
        let cachedInputTokens: Int64?
        let cacheReadInputTokens: Int64?
        let cacheCreationInputTokens: Int64?
        let totalTokens: Int64?
        let usageCoverageRatio: Double?
        let estimatedCostUsd: FlexibleCostField?
    }

    private enum FlexibleCostField: Decodable, Sendable {
        case missing
        case finite(Double)
        case invalid

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                self = .missing
                return
            }
            if (try? container.decode(Bool.self)) != nil {
                self = .invalid
                return
            }
            if let value = try? container.decode(Double.self) {
                self = value.isFinite ? .finite(value) : .invalid
                return
            }
            if let intValue = try? container.decode(Int64.self) {
                let value = Double(intValue)
                self = value.isFinite ? .finite(value) : .invalid
                return
            }
            self = .invalid
        }
    }

    public static func map(
        jsonData: Data,
        expectedRange: UsageRange = .today,
        expectedSurface: UsageSurface = .all,
        timeZone: TimeZone = .current
    ) throws -> UsageReport {
        let report = try unpricedReport(
            jsonData: jsonData, expectedRange: expectedRange, expectedSurface: expectedSurface, timeZone: timeZone
        )
        return applyingPricing(to: report, timeZone: timeZone)
    }

    static func unpricedReport(
        jsonData: Data, expectedRange: UsageRange, expectedSurface: UsageSurface,
        timeZone: TimeZone, window: OcxCalendarWindow? = nil
    ) throws -> UsageReport {
        let raw: RawReport
        do {
            raw = try JSONDecoder().decode(RawReport.self, from: jsonData)
        } catch {
            throw SourceError.decodeFailed(summary: TextSanitizer.sanitizeErrorSummary("ocx usage decode failed: \(error.localizedDescription)"))
        }

        let range = raw.range.flatMap(UsageRange.init(rawValue:)) ?? expectedRange
        let surface = raw.surface.flatMap(UsageSurface.init(rawValue:)) ?? expectedSurface
        if let window {
            guard window.acknowledged(by: jsonData), raw.summary != nil else {
                throw SourceError.decodeFailed(summary: "OpenCodex did not confirm the local date interval")
            }
        }
        let generatedAt = window?.end ?? raw.generatedAt?.date ?? Date()

        let rawSummary = raw.summary
        let (summaryNative, summaryInvalid) = parseNativeCost(rawSummary?.estimatedCostUsd)
        let summaryCacheRead = max(0, rawSummary?.cacheReadInputTokens ?? rawSummary?.cachedInputTokens ?? 0)
        let summaryRequests = max(0, rawSummary?.requests ?? 0)
        let summaryExcluded: Int = {
            if rawSummary?.unpricedRequests != nil || rawSummary?.unmeteredRequests != nil {
                return SaturatingMath.addInt(max(0, rawSummary?.unpricedRequests ?? 0), max(0, rawSummary?.unmeteredRequests ?? 0))
            }
            if let priced = rawSummary?.pricedRequests {
                return SaturatingMath.clampedSubInt(summaryRequests, max(0, priced))
            }
            return 0
        }()
        let summary = UsageSummary(
            requests: summaryRequests,
            measuredRequests: max(0, rawSummary?.measuredRequests ?? 0),
            reportedRequests: max(0, rawSummary?.reportedRequests ?? 0),
            estimatedRequests: max(0, rawSummary?.estimatedRequests ?? 0),
            unreportedRequests: max(0, rawSummary?.unreportedRequests ?? 0),
            unsupportedRequests: max(0, rawSummary?.unsupportedRequests ?? 0),
            hasReportedRequests: rawSummary?.reportedRequests != nil,
            hasEstimatedRequests: rawSummary?.estimatedRequests != nil,
            hasUnreportedRequests: rawSummary?.unreportedRequests != nil,
            hasUnsupportedRequests: rawSummary?.unsupportedRequests != nil,
            excludedRequests: summaryExcluded,
            inputTokens: max(0, rawSummary?.inputTokens ?? 0),
            outputTokens: max(0, rawSummary?.outputTokens ?? 0),
            cachedInputTokens: summaryCacheRead,
            cacheCreationInputTokens: max(0, rawSummary?.cacheCreationInputTokens ?? 0),
            cacheObservedInputTokens: rawSummary?.cacheObservedInputTokens.map { max(0, $0) },
            reasoningOutputTokens: max(0, rawSummary?.reasoningOutputTokens ?? 0),
            totalTokens: max(0, rawSummary?.totalTokens ?? 0),
            coverageRatio: rawSummary?.coverageRatio ?? 0,
            estimatedCostUsd: nil,
            ocxNativeCostUsd: summaryNative,
            hasInvalidCost: summaryInvalid,
            throughputOutputTokens: max(0, rawSummary?.throughputOutputTokens ?? 0),
            throughputDurationMs: max(0, rawSummary?.throughputDurationMs ?? 0),
            throughputTokensPerSec: rawSummary?.throughputTokensPerSec,
            rawCacheHitRate: rawSummary?.cacheHitRate
        )

        let truncation = UsageTruncationFlags(
            historyTruncated: raw.historyTruncated ?? false,
            entriesTruncated: raw.entriesTruncated ?? false,
            entriesDropped: max(0, raw.entriesDropped ?? 0),
            usageIncomplete: raw.usageIncomplete ?? false,
            usageIncompleteReason: raw.usageIncompleteReason.map { DiagnosticsFormatter.sanitizeDiagnosticText($0) }
        )

        let models = (raw.models?.elements ?? []).map(mapModel)
        let days: [UsageDayPoint] = (raw.days?.elements ?? []).compactMap { day in
            guard let date = day.date, !date.isEmpty else { return nil }
            let (dayNative, dayInvalid) = parseNativeCost(day.estimatedCostUsd)
            let dayModels = (day.models?.elements ?? []).map(mapModel)
            let dayTotalTokens = max(Int64(0), day.totalTokens ?? 0)
            let dayRequests = max(0, day.requests ?? 0)
            let dayMeasuredRequests = max(0, day.measuredRequests ?? 0)
            let dayReportedRequests = max(0, day.reportedRequests ?? 0)
            let dayNonCached = UsageDayPoint.deriveNonCachedTokens(
                totalTokens: dayTotalTokens,
                requests: dayRequests,
                models: dayModels
            )
            return UsageDayPoint(
                date: TextSanitizer.sanitize(date),
                requests: dayRequests,
                measuredRequests: dayMeasuredRequests,
                reportedRequests: dayReportedRequests,
                hasReportedRequests: day.reportedRequests != nil,
                totalTokens: dayTotalTokens,
                nonCachedTokens: dayNonCached,
                estimatedCostUsd: nil,
                ocxNativeCostUsd: dayNative,
                hasInvalidCost: dayInvalid,
                models: dayModels
            )
        }

        let providers: [UsageProviderRow] = (raw.providers?.elements ?? []).map { row in
            let (provNative, provInvalid) = parseNativeCost(row.estimatedCostUsd)
            let provider = ProviderID(rawValue: TextSanitizer.sanitizeField(row.provider ?? "unknown"))
            let cacheRead = max(0, row.cacheReadInputTokens ?? row.cachedInputTokens ?? 0)
            let reqs = max(0, row.requests ?? 0)
            let excluded = row.unpricedRequests.map { max(0, $0) }
                ?? (row.pricedRequests.map { SaturatingMath.clampedSubInt(reqs, max(0, $0)) } ?? 0)
            return UsageProviderRow(
                provider: provider,
                requests: reqs,
                measuredRequests: max(0, row.measuredRequests ?? 0),
                tableFields: UsageTableFields(
                    requests: row.requests, metered: row.measuredRequests, total: row.totalTokens,
                    input: row.inputTokens, output: row.outputTokens,
                    read: row.cacheReadInputTokens ?? row.cachedInputTokens, write: row.cacheCreationInputTokens
                ),
                excludedRequests: excluded,
                inputTokens: max(0, row.inputTokens ?? 0),
                outputTokens: max(0, row.outputTokens ?? 0),
                cacheReadInputTokens: cacheRead,
                cacheCreationInputTokens: max(0, row.cacheCreationInputTokens ?? 0),
                cacheObservedInputTokens: row.cacheObservedInputTokens.map { max(0, $0) },
                totalTokens: max(0, row.totalTokens ?? 0),
                cacheHitRate: row.cacheHitRate,
                throughputTokensPerSec: row.throughputTokensPerSec,
                shareRatio: row.shareRatio ?? 0,
                estimatedCostUsd: nil,
                ocxNativeCostUsd: provNative,
                hasInvalidCost: provInvalid
            )
        }

        let rawApps = raw.apps?.elements ?? []
        let appIDs = UsageRowID.makeUniqueIDs(for: rawApps, rawLabel: \.client)
        let apps: [UsageAppRow] = zip(rawApps, appIDs).map { row, stableID in
            let (appNative, appInvalid) = parseNativeCost(row.estimatedCostUsd)
            let rawClient = row.client?.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeClient = rawClient.flatMap { $0.isEmpty ? nil : TextSanitizer.sanitizeField($0) } ?? "unknown"
            let reqs = max(0, row.requests ?? 0)
            let excluded = row.unpricedRequests.map { max(0, $0) }
                ?? (row.pricedRequests.map { SaturatingMath.clampedSubInt(reqs, max(0, $0)) } ?? 0)
            return UsageAppRow(
                id: stableID,
                client: safeClient,
                requests: reqs,
                measuredRequests: max(0, row.measuredRequests ?? 0),
                tableFields: UsageTableFields(
                    requests: row.requests, metered: row.measuredRequests, total: row.totalTokens
                ),
                excludedRequests: excluded,
                totalTokens: max(0, row.totalTokens ?? 0),
                shareRatio: row.shareRatio ?? 0,
                estimatedCostUsd: nil,
                ocxNativeCostUsd: appNative,
                hasInvalidCost: appInvalid
            )
        }

        let rawAccounts = raw.accounts?.elements ?? []
        let accountIDs = UsageRowID.makeUniqueIDs(for: rawAccounts, rawLabel: \.accountLogLabel)
        let accounts: [UsageAccountRow] = zip(rawAccounts, accountIDs).map { row, stableID in
            let (acctNative, acctInvalid) = parseNativeCost(row.estimatedCostUsd)
            let rawLabel = row.accountLogLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeLabel = rawLabel.flatMap { $0.isEmpty ? nil : TextSanitizer.sanitizeField($0) } ?? "unknown"
            let reqs = max(0, row.requests ?? 0)
            let excluded: Int = {
                if row.unpricedAttempts != nil || row.unmeteredAttempts != nil {
                    return SaturatingMath.addInt(max(0, row.unpricedAttempts ?? 0), max(0, row.unmeteredAttempts ?? 0))
                }
                if let priced = row.pricedAttempts {
                    return SaturatingMath.clampedSubInt(reqs, max(0, priced))
                }
                return 0
            }()
            return UsageAccountRow(
                id: stableID,
                accountLogLabel: safeLabel,
                isAmbiguous: row.ambiguous ?? false,
                requests: reqs,
                measuredAttempts: max(0, row.measuredAttempts ?? 0),
                tableFields: UsageTableFields(
                    requests: row.requests, metered: row.measuredAttempts, total: row.totalTokens,
                    input: row.inputTokens, output: row.outputTokens,
                    read: row.cacheReadInputTokens ?? row.cachedInputTokens, write: row.cacheCreationInputTokens
                ),
                excludedRequests: excluded,
                inputTokens: row.inputTokens.map { max(0, $0) },
                outputTokens: row.outputTokens.map { max(0, $0) },
                cacheReadInputTokens: (row.cacheReadInputTokens ?? row.cachedInputTokens).map { max(0, $0) },
                cacheCreationInputTokens: row.cacheCreationInputTokens.map { max(0, $0) },
                totalTokens: max(0, row.totalTokens ?? 0),
                usageCoverageRatio: row.usageCoverageRatio ?? 0,
                estimatedCostUsd: nil,
                ocxNativeCostUsd: acctNative,
                hasInvalidCost: acctInvalid
            )
        }

        let generatedLocalDay = TimestampNormalizer.dayString(from: generatedAt, timeZone: timeZone)
        return UsageReport(
            range: range,
            surface: surface,
            since: raw.since?.date,
            until: raw.until?.date,
            generatedAt: generatedAt,
            generatedLocalDay: generatedLocalDay,
            generatedTimeZoneIdentifier: timeZone.identifier,
            snapshotWindowStart: raw.snapshotWindowStart?.date,
            snapshotWindowEnd: raw.snapshotWindowEnd?.date,
            summary: summary,
            truncation: truncation,
            days: days,
            models: models,
            providers: providers,
            apps: apps,
            accounts: accounts,
            participatingSources: [.ocx]
        )

    }

    private struct ModelKey: Hashable {
        let provider: ProviderID
        let model: String

        init(_ row: UsageModelRow) {
            provider = row.provider
            model = row.model
        }

        var route: String {
            guard let separator = model.lastIndex(where: { $0 == "/" || $0 == ":" }) else { return "" }
            return String(model[...separator]).lowercased()
        }

        var isPoolRoute: Bool {
            route.wholeMatch(of: #/(?:main|p[0-9a-f]{6})[/]/#) != nil
        }
    }

    private struct PricingScope: Hashable {
        let provider: ProviderID
        let modelID: String

        init?(_ key: ModelKey) {
            guard !ModelPriceCatalog.isFreeOcxUsage(provider: key.provider, model: key.model) else { return nil }
            let id = ModelCanonicalizer.canonicalID(key.model)
            guard ModelPriceCatalog.entries.contains(where: {
                $0.modelID == id && $0.applies(toProvider: key.provider.rawValue)
            }) else { return nil }
            provider = key.provider
            modelID = id
        }
    }

    private struct CoverageAliases {
        var matched: [ModelKey: ModelKey] = [:]
        var ambiguous: Set<ModelKey> = []
        var ambiguousDays: Set<ModelKey> = []

        func unpricedRows(range: [UsageModelRow], days: [UsageModelRow]) -> [UsageModelRow] {
            guard !ambiguous.isEmpty else { return range }
            let candidates = range.filter { ambiguous.contains(ModelKey($0)) }
            let covered = days.filter {
                let key = ModelKey($0)
                return ambiguousDays.contains(key) || ambiguous.contains(matched[key] ?? key)
            }
            let byRange = Dictionary(grouping: candidates, by: { PricingScope(ModelKey($0)) })
            let byDay = Dictionary(grouping: covered, by: { PricingScope(ModelKey($0)) })
            var rows = range.filter { !ambiguous.contains(ModelKey($0)) }
            for (scope, totals) in byRange {
                let daily = byDay[scope] ?? []
                let complete = totals.allSatisfy { !$0.hasInvalidCost && $0.ocxNativeCostUsd == nil }
                    && totals.reduce(0, { SaturatingMath.add($0, $1.totalTokens) }) == daily.reduce(0, { SaturatingMath.add($0, $1.totalTokens) })
                    && totals.reduce(0, { SaturatingMath.addInt($0, $1.requests) }) == daily.reduce(0, { SaturatingMath.addInt($0, $1.requests) })
                rows.append(contentsOf: complete ? daily : totals)
            }
            return rows
        }
    }

    private static func coverageAliases(rangeKeys: Set<ModelKey>, dayKeys: Set<ModelKey>) -> CoverageAliases {
        let unmatched = dayKeys.subtracting(rangeKeys)
        var aliases = CoverageAliases()
        guard !unmatched.isEmpty else { return aliases }
        var byScope: [PricingScope: [ModelKey]] = [:]
        for key in rangeKeys {
            guard let scope = PricingScope(key) else { continue }
            byScope[scope, default: []].append(key)
        }
        for day in unmatched {
            guard let scope = PricingScope(day), let candidates = byScope[scope] else { continue }
            let sameRoute = candidates.filter { $0.route == day.route }
            let possible = sameRoute.isEmpty ? candidates.filter {
                (day.route.isEmpty && $0.isPoolRoute) || (day.isPoolRoute && $0.route.isEmpty)
            } : sameRoute
            if possible.count == 1 {
                aliases.matched[day] = possible.first
            } else if !possible.isEmpty {
                aliases.ambiguous.formUnion(possible)
                aliases.ambiguousDays.insert(day)
            }
        }
        return aliases
    }

    private struct PriceLookup {
        let rates: ExchangeRates?
        var reference: ExchangeRateReference?

        mutating func price(for row: UsageModelRow, on day: String) -> ModelPrice? {
            guard let price = ModelPriceCatalog.listPrice(
                for: row.model, provider: row.provider.rawValue, onDay: day
            ) else { return nil }
            let converted = price.inUSD(using: rates)
            if price.currency != "USD" {
                if converted == nil { reference = .unavailable }
                else if reference == nil { reference = ExchangeRateReference(rates) }
            }
            return converted
        }
    }

    public static func applyingPricing(
        to report: UsageReport, timeZone: TimeZone = .current, exchangeRates: ExchangeRates? = nil
    ) -> UsageReport {
        _ = timeZone
        var prices = PriceLookup(rates: exchangeRates)
        let lastDayEntry = report.days.enumerated().max { $0.element.date < $1.element.date }
        let lastDayIndex = lastDayEntry?.offset
        let lastDayDate = lastDayEntry?.element.date

        var dayModelsMatrix: [[UsageModelRow]] = report.days.map { day in
            day.models.map { priceDayModelRow($0, onDay: day.date, prices: &prices) }
        }

        var orderedModelKeys: [ModelKey] = []
        var modelIndicesByKey: [ModelKey: [Int]] = [:]
        for (index, row) in report.models.enumerated() {
            let key = ModelKey(row)
            if modelIndicesByKey[key] == nil {
                orderedModelKeys.append(key)
            }
            modelIndicesByKey[key, default: []].append(index)
        }

        let aliases = coverageAliases(
            rangeKeys: Set(orderedModelKeys),
            dayKeys: Set(dayModelsMatrix.joined().lazy.map(ModelKey.init))
        )
        func coverageKey(_ row: UsageModelRow) -> ModelKey {
            let key = ModelKey(row)
            return aliases.matched[key] ?? key
        }
        let dayRowsByKey = Dictionary(grouping: dayModelsMatrix.joined(), by: coverageKey)
        var pricedExtraByKey: [ModelKey: Int64] = [:]
        var diffSuppByKey: [ModelKey: Double] = [:]
        if let lastDayIndex, let lastDayDate {
            for key in orderedModelKeys {
                guard !aliases.ambiguous.contains(key), let indices = modelIndicesByKey[key] else { continue }
                let rows = indices.map { report.models[$0] }
                guard let firstRow = rows.first else { continue }
                let eligibleRows = rows.filter { row in
                    row.ocxNativeCostUsd == nil
                        && !row.hasInvalidCost
                        && hasTokens(row)
                        && hasUsableTokenBreakdown(row)
                }
                guard !eligibleRows.isEmpty,
                      !ModelPriceCatalog.isFreeOcxUsage(provider: firstRow.provider, model: firstRow.model) else {
                    continue
                }

                let matchingDayRows = dayRowsByKey[key] ?? []
                let diffCounts: PricedTokenCounts?
                if eligibleRows.count == rows.count {
                    diffCounts = uncoveredRangeTokenCounts(for: eligibleRows, minus: matchingDayRows)
                } else {
                    let allNonInvalidUsable = rows.allSatisfy { !$0.hasInvalidCost && (!hasTokens($0) || hasUsableTokenBreakdown($0)) }
                    let allDayBreakdownsUsable = matchingDayRows.allSatisfy { !hasTokens($0) || hasUsableTokenBreakdown($0) }
                    let allValidRows = rows.filter { hasTokens($0) }
                    let unpricedDayRows = matchingDayRows.filter { $0.ocxNativeCostUsd == nil && !$0.hasInvalidCost }
                    if allNonInvalidUsable, allDayBreakdownsUsable, !allValidRows.isEmpty {
                        if let combinedDiff = uncoveredRangeTokenCounts(for: allValidRows, minus: matchingDayRows),
                           let eligibleCap = uncoveredRangeTokenCounts(for: eligibleRows, minus: unpricedDayRows) {
                            let capped = PricedTokenCounts(
                                uncachedInput: min(combinedDiff.uncachedInput, eligibleCap.uncachedInput),
                                cacheRead: min(combinedDiff.cacheRead, eligibleCap.cacheRead),
                                cacheWrite: min(combinedDiff.cacheWrite, eligibleCap.cacheWrite),
                                output: min(combinedDiff.output, eligibleCap.output)
                            )
                            let cappedSum = SaturatingMath.add(
                                SaturatingMath.add(capped.uncachedInput, capped.output),
                                SaturatingMath.add(capped.cacheRead, capped.cacheWrite)
                            )
                            diffCounts = cappedSum > 0 ? capped : nil
                        } else {
                            diffCounts = nil
                        }
                    } else if !allValidRows.isEmpty,
                              let eligibleCap = uncoveredRangeTokenCounts(for: eligibleRows, minus: unpricedDayRows) {
                        diffCounts = constrainCounts(
                            eligibleCap,
                            byMaxTotal: remainingGroupTokens(for: allValidRows, minus: matchingDayRows)
                        )
                    } else {
                        diffCounts = nil
                    }
                }
                guard let diffCounts, let price = prices.price(for: firstRow, on: lastDayDate) else {
                    continue
                }
                let diffSupp = ModelPriceCatalog.cost(of: diffCounts, at: price, longContextAware: false)
                guard diffSupp > 0 else { continue }

                let pricedExtraTokens = SaturatingMath.add(
                    SaturatingMath.add(diffCounts.uncachedInput, diffCounts.output),
                    SaturatingMath.add(diffCounts.cacheRead, diffCounts.cacheWrite)
                )
                pricedExtraByKey[key] = pricedExtraTokens
                diffSuppByKey[key] = diffSupp

                if let existingIdx = dayModelsMatrix[lastDayIndex].firstIndex(where: { coverageKey($0) == key }) {
                    let existing = dayModelsMatrix[lastDayIndex][existingIdx]
                    let newSupp = existing.supplementedCostUsd + diffSupp
                    let native = validNativeCost(existing.ocxNativeCostUsd, hasInvalid: existing.hasInvalidCost)
                    let newEst: Double? = (native == nil && newSupp == 0) ? nil : ((native ?? 0) + newSupp)
                    dayModelsMatrix[lastDayIndex][existingIdx] = rebuiltModelRow(
                        existing,
                        estimatedCostUsd: newEst,
                        supplementedCostUsd: newSupp,
                        actualSpendUsd: existing.actualSpendUsd,
                        unpricedTokens: existing.unpricedTokens
                    )
                } else {
                    let residualRow = UsageModelRow(
                        provider: firstRow.provider,
                        model: firstRow.model,
                        resolvedModel: firstRow.resolvedModel,
                        requests: 0,
                        measuredRequests: 0,
                        tableFields: [],
                        excludedRequests: 0,
                        inputTokens: 0,
                        outputTokens: 0,
                        cacheReadInputTokens: 0,
                        cacheCreationInputTokens: 0,
                        excludedCacheCreationTokens: 0,
                        cacheObservedInputTokens: nil,
                        totalTokens: 0,
                        cacheHitRate: nil,
                        throughputTokensPerSec: nil,
                        timedOutputTokens: 0,
                        timedDurationMs: 0,
                        estimatedCostUsd: diffSupp,
                        ocxNativeCostUsd: nil,
                        supplementedCostUsd: diffSupp,
                        actualSpendUsd: nil,
                        hasTokenBreakdown: true,
                        hasInvalidCost: false,
                        unpricedTokens: 0,
                        shareRatio: nil,
                        isUnclassified: firstRow.isUnclassified
                    )
                    dayModelsMatrix[lastDayIndex].append(residualRow)
                }
            }
        }

        let pricedDays: [UsageDayPoint] = report.days.enumerated().map { dayIndex, day in
            finalizeDayPoint(day, pricedDayModels: dayModelsMatrix[dayIndex])
        }

        var rangeNativeByKey: [ModelKey: Double] = [:]
        var rangeInvalidByKey: Set<ModelKey> = []
        for row in report.models {
            let key = ModelKey(row)
            if row.hasInvalidCost {
                rangeInvalidByKey.insert(key)
            } else if let n = validNativeCost(row.ocxNativeCostUsd, hasInvalid: false) {
                rangeNativeByKey[key] = (rangeNativeByKey[key] ?? 0) + n
            }
        }
        var dayNativeByKey: [ModelKey: Double] = [:]
        for (key, dRows) in dayRowsByKey {
            var sum = 0.0
            var hasValid = false
            for dRow in dRows {
                if let dn = validNativeCost(dRow.ocxNativeCostUsd, hasInvalid: dRow.hasInvalidCost) {
                    sum += dn
                    hasValid = true
                }
            }
            if hasValid {
                dayNativeByKey[key] = sum
            }
        }
        var resolvedDeepseekActualByKey: [ModelKey: Double] = [:]
        let allDeepseekKeys = Set(orderedModelKeys)
            .union(dayRowsByKey.keys)
            .filter { $0.provider == .deepseek }
        for key in allDeepseekKeys {
            if aliases.ambiguousDays.contains(key),
               aliases.ambiguous.contains(where: { PricingScope($0) == PricingScope(key) && rangeNativeByKey[$0] != nil }) {
                continue
            }
            if let rangeVal = rangeNativeByKey[key] {
                resolvedDeepseekActualByKey[key] = rangeVal
            } else if !rangeInvalidByKey.contains(key), let dayVal = dayNativeByKey[key] {
                resolvedDeepseekActualByKey[key] = dayVal
            }
        }

        var supplementByRow = Array(repeating: 0.0, count: report.models.count)
        var unpricedByRow = Array(repeating: Int64(0), count: report.models.count)
        var rawActualByRow: [Double?] = Array(repeating: nil, count: report.models.count)

        func distributeAmount(_ total: Double, across indices: [Int], weights: [Double]) -> [Double] {
            guard total.isFinite, total > 0, !indices.isEmpty else {
                return Array(repeating: 0.0, count: indices.count)
            }
            if indices.count == 1 {
                return [total]
            }
            let totalWeight = weights.reduce(0.0) { $0 + max(0.0, $1) }
            guard totalWeight.isFinite, totalWeight > 0,
                  let lastPositiveOffset = weights.lastIndex(where: { $0 > 0 })
            else {
                var result = Array(repeating: 0.0, count: indices.count)
                result[0] = total
                return result
            }
            var result = Array(repeating: 0.0, count: indices.count)
            var allocated = 0.0
            for offset in indices.indices {
                let w = weights[offset]
                if w <= 0 { continue }
                if offset == lastPositiveOffset {
                    result[offset] = max(0.0, total - allocated)
                } else {
                    let rawShare = total * (w / totalWeight)
                    let clampedShare = min(max(0.0, rawShare), max(0.0, total - allocated))
                    result[offset] = clampedShare
                    allocated += clampedShare
                }
            }
            return result
        }

        func distributeTokens(_ total: Int64, across indices: [Int], weights: [Int64]) -> [Int64] {
            guard total > 0, !indices.isEmpty else {
                return Array(repeating: Int64(0), count: indices.count)
            }
            if indices.count == 1 {
                return [total]
            }
            let totalWeight = weights.reduce(Int64(0)) { SaturatingMath.add($0, max(Int64(0), $1)) }
            guard totalWeight > 0,
                  let lastPositiveOffset = weights.lastIndex(where: { $0 > 0 })
            else {
                var result = Array(repeating: Int64(0), count: indices.count)
                result[0] = total
                return result
            }
            var result = Array(repeating: Int64(0), count: indices.count)
            var allocated: Int64 = 0
            for offset in indices.indices {
                let w = weights[offset]
                if w <= 0 { continue }
                if offset == lastPositiveOffset {
                    result[offset] = SaturatingMath.clampedSub(total, allocated)
                } else {
                    let remaining = SaturatingMath.clampedSub(total, allocated)
                    let ratio = Double(w) / Double(totalWeight)
                    let approx = (Double(total) * ratio).rounded(.down)
                    let clampedShare = approx >= Double(remaining) ? remaining : Int64(max(0.0, approx))
                    result[offset] = clampedShare
                    allocated = SaturatingMath.add(allocated, clampedShare)
                }
            }
            return result
        }

        for key in orderedModelKeys {
            guard let indices = modelIndicesByKey[key] else { continue }
            let matchingDays = dayRowsByKey[key] ?? []
            let dayBaseSupp = matchingDays.reduce(0.0) { $0 + max(0, $1.supplementedCostUsd) }
            if dayBaseSupp > 0 {
                let weights = indices.map { Double(max(Int64(0), tokenWeight(for: report.models[$0]))) }
                let allocatedBase = distributeAmount(dayBaseSupp, across: indices, weights: weights)
                for (offset, rowIndex) in indices.enumerated() {
                    supplementByRow[rowIndex] += allocatedBase[offset]
                }
            }
            if let diffSupp = diffSuppByKey[key] {
                let eligibleIndices = indices.filter { rowIndex in
                    let row = report.models[rowIndex]
                    return row.ocxNativeCostUsd == nil
                        && !row.hasInvalidCost
                        && hasTokens(row)
                        && hasUsableTokenBreakdown(row)
                }
                let targetIndices = eligibleIndices.isEmpty ? indices : eligibleIndices
                let weights = targetIndices.map { Double(max(Int64(0), tokenWeight(for: report.models[$0]))) }
                let allocatedDiff = distributeAmount(diffSupp, across: targetIndices, weights: weights)
                for (offset, rowIndex) in targetIndices.enumerated() {
                    supplementByRow[rowIndex] += allocatedDiff[offset]
                }
            }

            let dayUnpricedSum = matchingDays.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.unpricedTokens)) }
            if indices.count == 1 {
                let rowIndex = indices[0]
                let row = report.models[rowIndex]
                let native = validNativeCost(row.ocxNativeCostUsd, hasInvalid: row.hasInvalidCost)
                if row.hasInvalidCost {
                    unpricedByRow[rowIndex] = max(dayUnpricedSum, hasTokens(row) ? fallbackUnpricedTokens(row) : 0)
                } else if native != nil || !hasTokens(row) || ModelPriceCatalog.isFreeOcxUsage(provider: row.provider, model: row.model) {
                    unpricedByRow[rowIndex] = 0
                } else {
                    let rangeToks = fallbackUnpricedTokens(row)
                    let dayToks = matchingDays.reduce(Int64(0)) { SaturatingMath.add($0, hasTokens($1) ? fallbackUnpricedTokens($1) : 0) }
                    let extraToks = SaturatingMath.clampedSub(rangeToks, dayToks)
                    let pricedExtraToks = pricedExtraByKey[key] ?? 0
                    let extraUnpriced = SaturatingMath.clampedSub(extraToks, pricedExtraToks)
                    unpricedByRow[rowIndex] = SaturatingMath.add(dayUnpricedSum, extraUnpriced)
                }
            } else {
                let uncoveredIndices = indices.filter { rowIndex in
                    let row = report.models[rowIndex]
                    let native = validNativeCost(row.ocxNativeCostUsd, hasInvalid: row.hasInvalidCost)
                    return row.hasInvalidCost || (native == nil && hasTokens(row) && !ModelPriceCatalog.isFreeOcxUsage(provider: row.provider, model: row.model))
                }
                if !uncoveredIndices.isEmpty {
                    let invalidIndices = uncoveredIndices.filter { report.models[$0].hasInvalidCost }
                    let normalIndices = uncoveredIndices.filter { !report.models[$0].hasInvalidCost }
                    let normalToks = normalIndices.reduce(Int64(0)) { SaturatingMath.add($0, fallbackUnpricedTokens(report.models[$1])) }
                    let allValidToks = indices
                        .filter { !report.models[$0].hasInvalidCost && hasTokens(report.models[$0]) }
                        .reduce(Int64(0)) { SaturatingMath.add($0, fallbackUnpricedTokens(report.models[$1])) }
                    let dayToks = matchingDays.reduce(Int64(0)) { SaturatingMath.add($0, hasTokens($1) ? fallbackUnpricedTokens($1) : 0) }
                    let unpricedDayToks = matchingDays
                        .filter { $0.ocxNativeCostUsd == nil && !$0.hasInvalidCost }
                        .reduce(Int64(0)) { SaturatingMath.add($0, hasTokens($1) ? fallbackUnpricedTokens($1) : 0) }
                    let extraToks = min(
                        SaturatingMath.clampedSub(normalToks, unpricedDayToks),
                        SaturatingMath.clampedSub(allValidToks, dayToks)
                    )
                    let pricedExtraToks = pricedExtraByKey[key] ?? 0
                    let extraUnpriced = SaturatingMath.clampedSub(extraToks, pricedExtraToks)
                    let baseUnpriced = SaturatingMath.add(dayUnpricedSum, extraUnpriced)
                    let totalGroupUnpriced: Int64
                    if invalidIndices.isEmpty {
                        totalGroupUnpriced = baseUnpriced
                    } else {
                        let invalidToks = invalidIndices.reduce(Int64(0)) {
                            let row = report.models[$1]
                            return SaturatingMath.add($0, hasTokens(row) ? fallbackUnpricedTokens(row) : 0)
                        }
                        totalGroupUnpriced = max(baseUnpriced, SaturatingMath.add(invalidToks, extraUnpriced))
                    }
                    let tokenWeights = uncoveredIndices.map { max(Int64(0), fallbackUnpricedTokens(report.models[$0])) }
                    let allocatedUnpriced = distributeTokens(totalGroupUnpriced, across: uncoveredIndices, weights: tokenWeights)
                    for (offset, rowIndex) in uncoveredIndices.enumerated() {
                        unpricedByRow[rowIndex] = allocatedUnpriced[offset]
                    }
                }
            }

            if indices.contains(where: { report.models[$0].provider == .deepseek }) {
                if rangeNativeByKey[key] != nil {
                    for rowIndex in indices {
                        let row = report.models[rowIndex]
                        guard row.provider == .deepseek else { continue }
                        if let native = validNativeCost(row.ocxNativeCostUsd, hasInvalid: row.hasInvalidCost) {
                            rawActualByRow[rowIndex] = native
                        }
                    }
                } else if !rangeInvalidByKey.contains(key), let dayNative = dayNativeByKey[key] {
                    let deepseekIndices = indices.filter { report.models[$0].provider == .deepseek && !report.models[$0].hasInvalidCost }
                    if !deepseekIndices.isEmpty {
                        let costWeights = deepseekIndices.map { rowIndex -> Double in
                            let row = report.models[rowIndex]
                            let supp = supplementByRow[rowIndex]
                            return supp > 0 ? supp : Double(max(Int64(0), tokenWeight(for: row)))
                        }
                        let allocatedActuals = distributeAmount(dayNative, across: deepseekIndices, weights: costWeights)
                        for (offset, rowIndex) in deepseekIndices.enumerated() {
                            rawActualByRow[rowIndex] = allocatedActuals[offset]
                        }
                    }
                }
            }
        }

        let pricedModels: [UsageModelRow] = report.models.enumerated().map { index, row in
            let modelSupp = supplementByRow[index]
            let native = validNativeCost(row.ocxNativeCostUsd, hasInvalid: row.hasInvalidCost)
            let totalCost: Double? = (native == nil && modelSupp == 0) ? nil : ((native ?? 0) + modelSupp)
            let actual: Double? = totalCost.flatMap { total in
                rawActualByRow[index].map { min(total, $0) }
            }
            return rebuiltModelRow(
                row,
                estimatedCostUsd: totalCost,
                supplementedCostUsd: modelSupp,
                actualSpendUsd: actual,
                unpricedTokens: unpricedByRow[index]
            )
        }

        let allDayModels = pricedDays.flatMap(\.models)
        let uncoveredDayModelRows = allDayModels.filter { dayModel in
            modelIndicesByKey[coverageKey(dayModel)] == nil && !aliases.ambiguousDays.contains(ModelKey(dayModel))
        }
        let effectiveModelRows = aliases.unpricedRows(range: pricedModels, days: allDayModels) + uncoveredDayModelRows

        let dayRowsByProvider = Dictionary(grouping: allDayModels, by: \.provider)
        let unpricedByProvider = Dictionary(grouping: effectiveModelRows, by: \.provider)

        let deepseekModelActualSum: Double? = resolvedDeepseekActualByKey.isEmpty
            ? nil
            : resolvedDeepseekActualByKey.values.reduce(0, +)

        let pricedProviders: [UsageProviderRow] = report.providers.map { prov in
            let provSupp = (dayRowsByProvider[prov.provider] ?? []).reduce(0.0) { $0 + max(0, $1.supplementedCostUsd) }
            let provNative = validNativeCost(prov.ocxNativeCostUsd, hasInvalid: prov.hasInvalidCost)
            let provTotal: Double? = (provNative == nil && provSupp == 0) ? nil : ((provNative ?? 0) + provSupp)
            let rawProvActual: Double? = (prov.provider == .deepseek)
                ? (provNative ?? (!prov.hasInvalidCost ? deepseekModelActualSum : nil))
                : nil
            let provActual: Double? = provTotal.flatMap { total in
                rawProvActual.map { min(total, $0) }
            }
            let matchingUnpriced = (unpricedByProvider[prov.provider] ?? []).reduce(Int64(0)) {
                SaturatingMath.add($0, max(0, $1.unpricedTokens))
            }
            let provUnpriced = prov.hasInvalidCost ? max(matchingUnpriced, max(0, prov.totalTokens)) : matchingUnpriced

            return UsageProviderRow(
                provider: prov.provider,
                requests: prov.requests,
                measuredRequests: prov.measuredRequests,
                tableFields: prov.tableFields,
                excludedRequests: prov.excludedRequests,
                inputTokens: prov.inputTokens,
                outputTokens: prov.outputTokens,
                cacheReadInputTokens: prov.cacheReadInputTokens,
                cacheCreationInputTokens: prov.cacheCreationInputTokens,
                excludedCacheCreationTokens: prov.excludedCacheCreationTokens,
                cacheObservedInputTokens: prov.cacheObservedInputTokens,
                totalTokens: prov.totalTokens,
                cacheHitRate: prov.rawCacheHitRate,
                throughputTokensPerSec: prov.throughputTokensPerSec,
                timedOutputTokens: prov.timedOutputTokens,
                timedDurationMs: prov.timedDurationMs,
                shareRatio: prov.shareRatio,
                estimatedCostUsd: provTotal,
                ocxNativeCostUsd: prov.ocxNativeCostUsd,
                supplementedCostUsd: provSupp,
                actualSpendUsd: provActual,
                hasInvalidCost: prov.hasInvalidCost,
                unpricedTokens: provUnpriced
            )
        }

        let pricedApps: [UsageAppRow] = report.apps.map { app in
            let native = validNativeCost(app.ocxNativeCostUsd, hasInvalid: app.hasInvalidCost)
            let unpriced = app.hasInvalidCost ? max(0, app.totalTokens) : 0
            return UsageAppRow(
                id: app.id,
                client: app.client,
                requests: app.requests,
                measuredRequests: app.measuredRequests,
                tableFields: app.tableFields,
                excludedRequests: app.excludedRequests,
                totalTokens: app.totalTokens,
                shareRatio: app.shareRatio,
                estimatedCostUsd: native,
                ocxNativeCostUsd: app.ocxNativeCostUsd,
                hasInvalidCost: app.hasInvalidCost,
                unpricedTokens: unpriced,
                throughputTokensPerSec: app.throughputTokensPerSec
            )
        }

        let pricedAccounts: [UsageAccountRow] = report.accounts.map { account in
            let native = validNativeCost(account.ocxNativeCostUsd, hasInvalid: account.hasInvalidCost)
            let unpriced = account.hasInvalidCost ? max(0, account.totalTokens) : 0
            return UsageAccountRow(
                id: account.id,
                accountLogLabel: account.accountLogLabel,
                isAmbiguous: account.isAmbiguous,
                requests: account.requests,
                measuredAttempts: account.measuredAttempts,
                tableFields: account.tableFields,
                excludedRequests: account.excludedRequests,
                inputTokens: account.inputTokens,
                outputTokens: account.outputTokens,
                cacheReadInputTokens: account.cacheReadInputTokens,
                cacheCreationInputTokens: account.cacheCreationInputTokens,
                totalTokens: account.totalTokens,
                usageCoverageRatio: account.usageCoverageRatio,
                estimatedCostUsd: native,
                ocxNativeCostUsd: account.ocxNativeCostUsd,
                hasInvalidCost: account.hasInvalidCost,
                unpricedTokens: unpriced,
                throughputTokensPerSec: account.throughputTokensPerSec
            )
        }

        let summarySupp = allDayModels.reduce(0.0) { $0 + max(0, $1.supplementedCostUsd) }
        let summaryNative = validNativeCost(report.summary.ocxNativeCostUsd, hasInvalid: report.summary.hasInvalidCost)
        let summaryTotal: Double? = (summaryNative == nil && summarySupp == 0) ? nil : ((summaryNative ?? 0) + summarySupp)

        let summaryActual: Double? = summaryTotal.flatMap { total in
            deepseekModelActualSum.map { min(total, $0) }
        }

        let baseSummaryUnpriced = effectiveModelRows.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.unpricedTokens)) }
        let summaryUnpriced = report.summary.hasInvalidCost
            ? max(baseSummaryUnpriced, max(0, report.summary.totalTokens))
            : baseSummaryUnpriced

        let pricedSummary = UsageSummary(
            requests: report.summary.requests,
            measuredRequests: report.summary.measuredRequests,
            reportedRequests: report.summary.reportedRequests,
            estimatedRequests: report.summary.estimatedRequests,
            unreportedRequests: report.summary.unreportedRequests,
            unsupportedRequests: report.summary.unsupportedRequests,
            hasReportedRequests: report.summary.hasReportedRequests,
            hasEstimatedRequests: report.summary.hasEstimatedRequests,
            hasUnreportedRequests: report.summary.hasUnreportedRequests,
            hasUnsupportedRequests: report.summary.hasUnsupportedRequests,
            excludedRequests: report.summary.excludedRequests,
            inputTokens: report.summary.inputTokens,
            outputTokens: report.summary.outputTokens,
            cachedInputTokens: report.summary.cachedInputTokens,
            cacheCreationInputTokens: report.summary.cacheCreationInputTokens,
            excludedCacheCreationTokens: report.summary.excludedCacheCreationTokens,
            cacheObservedInputTokens: report.summary.cacheObservedInputTokens,
            reasoningOutputTokens: report.summary.reasoningOutputTokens,
            totalTokens: report.summary.totalTokens,
            coverageRatio: report.summary.coverageRatio,
            estimatedCostUsd: summaryTotal,
            ocxNativeCostUsd: report.summary.ocxNativeCostUsd,
            supplementedCostUsd: summarySupp,
            agyEstimatedCostUsd: report.summary.agyEstimatedCostUsd,
            actualSpendUsd: summaryActual,
            hasInvalidCost: report.summary.hasInvalidCost,
            unpricedTokens: summaryUnpriced,
            throughputOutputTokens: report.summary.throughputOutputTokens,
            throughputDurationMs: report.summary.throughputDurationMs,
            throughputTokensPerSec: report.summary.throughputTokensPerSec,
            rawCacheHitRate: report.summary.rawCacheHitRate
        )

        return UsageReport(
            range: report.range,
            surface: report.surface,
            since: report.since,
            until: report.until,
            generatedAt: report.generatedAt,
            generatedLocalDay: report.generatedLocalDay,
            generatedTimeZoneIdentifier: report.generatedTimeZoneIdentifier,
            snapshotWindowStart: report.snapshotWindowStart,
            snapshotWindowEnd: report.snapshotWindowEnd,
            summary: pricedSummary,
            truncation: report.truncation,
            days: pricedDays,
            models: pricedModels,
            providers: pricedProviders,
            apps: pricedApps,
            accounts: pricedAccounts,
            participatingSources: report.participatingSources,
            exchangeRateReference: prices.reference
        )
    }

    private static func priceDayModelRow(_ row: UsageModelRow, onDay day: String, prices: inout PriceLookup) -> UsageModelRow {
        let rowHasTokens = hasTokens(row)
        let fallbackUnpriced = rowHasTokens ? fallbackUnpricedTokens(row) : 0

        if row.hasInvalidCost {
            return rebuiltModelRow(
                row,
                estimatedCostUsd: nil,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: fallbackUnpriced
            )
        }

        if let native = validNativeCost(row.ocxNativeCostUsd, hasInvalid: row.hasInvalidCost) {
            return rebuiltModelRow(
                row,
                estimatedCostUsd: native,
                supplementedCostUsd: 0,
                actualSpendUsd: (row.provider == .deepseek) ? native : nil,
                unpricedTokens: 0
            )
        }

        if !rowHasTokens || ModelPriceCatalog.isFreeOcxUsage(provider: row.provider, model: row.model) {
            return rebuiltModelRow(
                row,
                estimatedCostUsd: nil,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: 0
            )
        }

        guard hasUsableTokenBreakdown(row),
              let uncached = resolvedPricedInputTokens(for: row),
              let price = prices.price(for: row, on: day) else {
            return rebuiltModelRow(
                row,
                estimatedCostUsd: nil,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: fallbackUnpriced
            )
        }

        let effCacheWrite = SaturatingMath.clampedSub(
            max(0, row.cacheCreationInputTokens),
            max(0, row.excludedCacheCreationTokens)
        )
        let counts = PricedTokenCounts(
            uncachedInput: uncached,
            cacheRead: max(0, row.cacheReadInputTokens),
            cacheWrite: effCacheWrite,
            output: max(0, row.outputTokens)
        )
        let computed = ModelPriceCatalog.cost(of: counts, at: price, longContextAware: false)
        return rebuiltModelRow(
            row,
            estimatedCostUsd: computed > 0 ? computed : nil,
            supplementedCostUsd: computed,
            actualSpendUsd: nil,
            unpricedTokens: 0
        )
    }

    private static func finalizeDayPoint(
        _ day: UsageDayPoint,
        pricedDayModels: [UsageModelRow]
    ) -> UsageDayPoint {
        let daySupplemented = pricedDayModels.reduce(0.0) { $0 + max(0, $1.supplementedCostUsd) }
        let dayNative = validNativeCost(day.ocxNativeCostUsd, hasInvalid: day.hasInvalidCost)
        let dayTotalCost: Double? = (dayNative == nil && daySupplemented == 0) ? nil : ((dayNative ?? 0) + daySupplemented)

        let modelActuals = pricedDayModels.compactMap(\.actualSpendUsd)
        let dayActualSpend: Double? = dayTotalCost.flatMap { total in
            modelActuals.isEmpty ? nil : min(total, modelActuals.reduce(0, +))
        }

        let modelsUnpriced = pricedDayModels.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.unpricedTokens)) }
        let dayUnpriced = day.hasInvalidCost
            ? max(modelsUnpriced, max(0, day.totalTokens))
            : modelsUnpriced

        return UsageDayPoint(
            date: day.date,
            requests: day.requests,
            measuredRequests: day.measuredRequests,
            reportedRequests: day.reportedRequests,
            hasReportedRequests: day.hasReportedRequests,
            totalTokens: day.totalTokens,
            nonCachedTokens: day.nonCachedTokens,
            estimatedCostUsd: dayTotalCost,
            ocxNativeCostUsd: day.ocxNativeCostUsd,
            supplementedCostUsd: daySupplemented,
            actualSpendUsd: dayActualSpend,
            hasInvalidCost: day.hasInvalidCost,
            unpricedTokens: dayUnpriced,
            models: pricedDayModels
        )
    }

    private static func remainingGroupTokens(
        for rangeRows: [UsageModelRow],
        minus dayRows: [UsageModelRow]
    ) -> UInt128 {
        let rangeTotal128 = rangeRows.reduce(UInt128(0)) {
            $0 + UInt128(max(Int64(0), hasTokens($1) ? fallbackUnpricedTokens($1) : 0))
        }
        let dayTotal128 = dayRows.reduce(UInt128(0)) {
            $0 + UInt128(max(Int64(0), hasTokens($1) ? fallbackUnpricedTokens($1) : 0))
        }
        return rangeTotal128 > dayTotal128 ? (rangeTotal128 - dayTotal128) : 0
    }

    private static func constrainCounts(
        _ counts: PricedTokenCounts,
        byMaxTotal maxTotal128: UInt128
    ) -> PricedTokenCounts? {
        guard maxTotal128 > 0 else { return nil }
        let capSum128 = UInt128(counts.uncachedInput) + UInt128(counts.cacheRead)
            + UInt128(counts.cacheWrite) + UInt128(counts.output)
        guard capSum128 > 0 else { return nil }
        if capSum128 <= maxTotal128 {
            return counts
        }
        let budget = maxTotal128 > UInt128(Int64.max) ? Int64.max : Int64(maxTotal128)
        let scaled = allocateProportionally(
            uncached: UInt128(counts.uncachedInput),
            cacheRead: UInt128(counts.cacheRead),
            cacheWrite: UInt128(counts.cacheWrite),
            output: UInt128(counts.output),
            budget: budget,
            denominator: capSum128
        )
        let scaledSum = UInt128(scaled.uncachedInput) + UInt128(scaled.cacheRead)
            + UInt128(scaled.cacheWrite) + UInt128(scaled.output)
        return scaledSum > 0 ? scaled : nil
    }

    private static func uncoveredRangeTokenCounts(
        for rangeRows: [UsageModelRow],
        minus dayRows: [UsageModelRow]
    ) -> PricedTokenCounts? {
        guard !rangeRows.isEmpty else { return nil }
        var rangeTotal128: UInt128 = 0
        var rangeUncached128: UInt128 = 0
        var rangeRead128: UInt128 = 0
        var rangeWrite128: UInt128 = 0
        var rangeOutput128: UInt128 = 0
        var explicitWeight128: UInt128 = 0

        for rangeRow in rangeRows {
            guard hasUsableTokenBreakdown(rangeRow), let rangeUncached = resolvedPricedInputTokens(for: rangeRow) else {
                return nil
            }
            rangeTotal128 += UInt128(max(Int64(0), hasTokens(rangeRow) ? fallbackUnpricedTokens(rangeRow) : 0))
            rangeUncached128 += UInt128(max(Int64(0), rangeUncached))
            rangeRead128 += UInt128(max(Int64(0), rangeRow.cacheReadInputTokens))
            rangeWrite128 += UInt128(
                max(
                    Int64(0),
                    SaturatingMath.clampedSub(
                        max(0, rangeRow.cacheCreationInputTokens),
                        max(0, rangeRow.excludedCacheCreationTokens)
                    )
                )
            )
            rangeOutput128 += UInt128(max(Int64(0), rangeRow.outputTokens))
            explicitWeight128 += UInt128(max(Int64(0), tokenWeight(for: rangeRow)))
        }

        if dayRows.contains(where: { hasTokens($0) && resolvedPricedInputTokens(for: $0) == nil }) {
            return nil
        }

        let dayTotal128 = dayRows.reduce(UInt128(0)) {
            $0 + UInt128(max(Int64(0), hasTokens($1) ? fallbackUnpricedTokens($1) : 0))
        }
        guard rangeTotal128 > dayTotal128 else {
            return nil
        }
        let totalDelta128 = rangeTotal128 - dayTotal128
        let totalDelta: Int64 = totalDelta128 > UInt128(Int64.max) ? Int64.max : Int64(totalDelta128)
        guard totalDelta > 0 else {
            return nil
        }

        let counts: PricedTokenCounts
        if dayRows.allSatisfy({ hasUsableTokenBreakdown($0) }) {
            let dayUncached = dayRows.reduce(UInt128(0)) {
                $0 + UInt128(max(Int64(0), resolvedPricedInputTokens(for: $1) ?? max(0, $1.inputTokens)))
            }
            let dayRead = dayRows.reduce(UInt128(0)) {
                $0 + UInt128(max(Int64(0), $1.cacheReadInputTokens))
            }
            let dayWrite = dayRows.reduce(UInt128(0)) {
                let ew = SaturatingMath.clampedSub(
                    max(0, $1.cacheCreationInputTokens),
                    max(0, $1.excludedCacheCreationTokens)
                )
                return $0 + UInt128(max(Int64(0), ew))
            }
            let dayOutput = dayRows.reduce(UInt128(0)) {
                $0 + UInt128(max(Int64(0), $1.outputTokens))
            }

            let u128 = rangeUncached128 > dayUncached ? rangeUncached128 - dayUncached : 0
            let r128 = rangeRead128 > dayRead ? rangeRead128 - dayRead : 0
            let w128 = rangeWrite128 > dayWrite ? rangeWrite128 - dayWrite : 0
            let o128 = rangeOutput128 > dayOutput ? rangeOutput128 - dayOutput : 0

            let positiveSum128 = u128 + r128 + w128 + o128
            guard positiveSum128 > 0 else {
                return nil
            }
            if positiveSum128 <= UInt128(totalDelta) {
                counts = PricedTokenCounts(
                    uncachedInput: Int64(u128),
                    cacheRead: Int64(r128),
                    cacheWrite: Int64(w128),
                    output: Int64(o128)
                )
            } else {
                counts = allocateProportionally(
                    uncached: u128,
                    cacheRead: r128,
                    cacheWrite: w128,
                    output: o128,
                    budget: totalDelta,
                    denominator: positiveSum128
                )
            }
        } else {
            let componentSum128 = rangeUncached128 + rangeRead128 + rangeWrite128 + rangeOutput128
            let rangeWeight128 = max(explicitWeight128, componentSum128)
            guard rangeWeight128 > 0 else { return nil }
            counts = allocateProportionally(
                uncached: rangeUncached128,
                cacheRead: rangeRead128,
                cacheWrite: rangeWrite128,
                output: rangeOutput128,
                budget: totalDelta,
                denominator: rangeWeight128
            )
        }

        let finalSum = UInt128(counts.uncachedInput) + UInt128(counts.cacheRead)
            + UInt128(counts.cacheWrite) + UInt128(counts.output)
        guard finalSum > 0, finalSum <= UInt128(totalDelta) else {
            return nil
        }
        return counts
    }

    private static func allocateProportionally(
        uncached: UInt128,
        cacheRead: UInt128,
        cacheWrite: UInt128,
        output: UInt128,
        budget: Int64,
        denominator: UInt128
    ) -> PricedTokenCounts {
        guard budget > 0, denominator > 0 else {
            return PricedTokenCounts(uncachedInput: 0, cacheRead: 0, cacheWrite: 0, output: 0)
        }
        var remaining = budget
        let alloc = { (value: UInt128) -> Int64 in
            guard value > 0, remaining > 0 else { return 0 }
            let product = value.multipliedFullWidth(by: UInt128(budget))
            let capped: Int64
            if product.high >= denominator {
                capped = remaining
            } else {
                let (quotient, _) = denominator.dividingFullWidth(product)
                capped = quotient > UInt128(remaining) ? remaining : Int64(quotient)
            }
            remaining -= capped
            return capped
        }
        return PricedTokenCounts(
            uncachedInput: alloc(uncached),
            cacheRead: alloc(cacheRead),
            cacheWrite: alloc(cacheWrite),
            output: alloc(output)
        )
    }

    private static func resolvedPricedInputTokens(for row: UsageModelRow) -> Int64? {
        let nonNegInput = max(Int64(0), row.inputTokens)
        let nonNegOutput = max(Int64(0), row.outputTokens)
        let nonNegTotal = max(Int64(0), row.totalTokens)
        let effCacheWrite = SaturatingMath.clampedSub(
            max(0, row.cacheCreationInputTokens),
            max(0, row.excludedCacheCreationTokens)
        )
        let cacheSum = SaturatingMath.add(max(0, row.cacheReadInputTokens), effCacheWrite)
        if cacheSum == 0 {
            return nonNegInput
        }
        if nonNegTotal > 0 {
            let baseSum = SaturatingMath.add(nonNegInput, nonNegOutput)
            if nonNegTotal > baseSum && SaturatingMath.clampedSub(nonNegTotal, baseSum) >= SaturatingMath.clampedSub(cacheSum, 1) {
                return nonNegInput
            }
            if nonNegInput < cacheSum && nonNegTotal >= baseSum {
                return nonNegInput
            }
            return SaturatingMath.clampedSub(nonNegInput, cacheSum)
        }
        if nonNegInput < cacheSum {
            return nil
        }
        return SaturatingMath.clampedSub(nonNegInput, cacheSum)
    }

    private static func parseNativeCost(_ rawCost: FlexibleCostField?) -> (native: Double?, isInvalid: Bool) {
        guard let rawCost else {
            return (nil, false)
        }
        switch rawCost {
        case .missing:
            return (nil, false)
        case .finite(let value):
            guard value.isFinite, value >= 0 else {
                return (nil, true)
            }
            return (value == 0 ? 0.0 : value, false)
        case .invalid:
            return (nil, true)
        }
    }

    private static func validNativeCost(_ native: Double?, hasInvalid: Bool) -> Double? {
        guard !hasInvalid, let native, native.isFinite, native >= 0 else {
            return nil
        }
        return native == 0 ? 0.0 : native
    }

    private static func hasTokens(_ row: UsageModelRow) -> Bool {
        row.totalTokens > 0
            || row.inputTokens > 0
            || row.outputTokens > 0
            || row.cacheReadInputTokens > 0
            || row.cacheCreationInputTokens > 0
    }

    private static func hasUsableTokenBreakdown(_ row: UsageModelRow) -> Bool {
        guard row.hasTokenBreakdown, resolvedPricedInputTokens(for: row) != nil else { return false }
        if row.totalTokens > 0
            && row.inputTokens <= 0
            && row.outputTokens <= 0
            && row.cacheReadInputTokens <= 0
            && row.cacheCreationInputTokens <= 0 {
            return false
        }
        return true
    }

    private static func fallbackUnpricedTokens(_ row: UsageModelRow) -> Int64 {
        if row.totalTokens > 0 {
            return row.totalTokens
        }
        let nonNegInput = max(Int64(0), row.inputTokens)
        let nonNegOutput = max(Int64(0), row.outputTokens)
        let cacheRead = max(Int64(0), row.cacheReadInputTokens)
        let effCacheWrite = SaturatingMath.clampedSub(
            max(0, row.cacheCreationInputTokens),
            max(0, row.excludedCacheCreationTokens)
        )
        let cacheSum = SaturatingMath.add(cacheRead, effCacheWrite)
        if row.hasReportedTotalTokens && nonNegInput == 0 && nonNegOutput == 0 && cacheSum == 0 {
            return 0
        }
        if let uncached = resolvedPricedInputTokens(for: row) {
            return SaturatingMath.add(SaturatingMath.add(uncached, nonNegOutput), cacheSum)
        }
        return SaturatingMath.add(SaturatingMath.add(nonNegInput, nonNegOutput), cacheSum)
    }

    private static func tokenWeight(for row: UsageModelRow) -> Int64 {
        if row.totalTokens > 0 { return row.totalTokens }
        if let uncached = resolvedPricedInputTokens(for: row) {
            let effCacheWrite = SaturatingMath.clampedSub(
                max(0, row.cacheCreationInputTokens),
                max(0, row.excludedCacheCreationTokens)
            )
            return SaturatingMath.add(
                SaturatingMath.add(uncached, max(0, row.outputTokens)),
                SaturatingMath.add(max(0, row.cacheReadInputTokens), effCacheWrite)
            )
        }
        let io = SaturatingMath.add(max(0, row.inputTokens), max(0, row.outputTokens))
        if io > 0 { return io }
        return SaturatingMath.add(max(0, row.cacheReadInputTokens), max(0, row.cacheCreationInputTokens))
    }

    private static func rebuiltModelRow(
        _ row: UsageModelRow,
        estimatedCostUsd: Double?,
        supplementedCostUsd: Double,
        actualSpendUsd: Double?,
        unpricedTokens: Int64
    ) -> UsageModelRow {
        UsageModelRow(
            provider: row.provider,
            model: row.model,
            resolvedModel: row.resolvedModel,
            requests: row.requests,
            measuredRequests: row.measuredRequests,
            tableFields: row.tableFields,
            excludedRequests: row.excludedRequests,
            inputTokens: row.inputTokens,
            outputTokens: row.outputTokens,
            cacheReadInputTokens: row.cacheReadInputTokens,
            cacheCreationInputTokens: row.cacheCreationInputTokens,
            excludedCacheCreationTokens: row.excludedCacheCreationTokens,
            cacheObservedInputTokens: row.cacheObservedInputTokens,
            totalTokens: row.totalTokens,
            hasReportedTotalTokens: row.hasReportedTotalTokens,
            cacheHitRate: row.rawCacheHitRate,
            throughputTokensPerSec: row.throughputTokensPerSec,
            timedOutputTokens: row.timedOutputTokens,
            timedDurationMs: row.timedDurationMs,
            estimatedCostUsd: estimatedCostUsd,
            ocxNativeCostUsd: row.ocxNativeCostUsd,
            supplementedCostUsd: supplementedCostUsd,
            actualSpendUsd: actualSpendUsd,
            hasTokenBreakdown: row.hasTokenBreakdown,
            hasInvalidCost: row.hasInvalidCost,
            unpricedTokens: unpricedTokens,
            shareRatio: row.shareRatio,
            isUnclassified: row.isUnclassified
        )
    }

    private static func mapModel(_ row: RawModel) -> UsageModelRow {
        let (modelNative, modelInvalid) = parseNativeCost(row.estimatedCostUsd)
        let provider = ProviderID(rawValue: TextSanitizer.sanitizeField(row.provider ?? "unknown"))
        let rawModel = (row.model?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "unknown"
        let modelName = TextSanitizer.sanitizeField(rawModel)
        let resolvedModel = row.resolvedModel.map { TextSanitizer.sanitizeField($0) }
        let cacheRead = max(0, row.cacheReadInputTokens ?? row.cachedInputTokens ?? 0)
        let isUnclassified = ModelCanonicalizer.canonicalID(modelName) == ModelCanonicalizer.unclassifiedID
        let reqs = max(0, row.requests ?? 0)
        let excluded = row.unpricedRequests.map { max(0, $0) }
            ?? (row.pricedRequests.map { SaturatingMath.clampedSubInt(reqs, max(0, $0)) } ?? 0)
        let inp = max(Int64(0), row.inputTokens ?? 0)
        let out = max(Int64(0), row.outputTokens ?? 0)
        let cacheWrite = max(Int64(0), row.cacheCreationInputTokens ?? 0)
        let tot = max(Int64(0), row.totalTokens ?? 0)
        let hasReportedTotal = row.totalTokens != nil
        let cacheSum = SaturatingMath.add(cacheRead, cacheWrite)
        let hasTokenBreakdown: Bool = {
            if tot == 0 && inp == 0 && out == 0 && cacheRead == 0 && cacheWrite == 0 {
                return true
            }
            guard row.inputTokens != nil || row.outputTokens != nil else {
                return false
            }
            if tot == 0 && cacheSum > 0 && inp < cacheSum {
                return false
            }
            let accounted = SaturatingMath.add(SaturatingMath.add(inp, out), cacheSum)
            if accounted == 0 && tot > 0 {
                return false
            }
            if (row.inputTokens == nil || row.outputTokens == nil) && tot > accounted {
                return false
            }
            return true
        }()

        return UsageModelRow(
            provider: provider,
            model: modelName,
            resolvedModel: resolvedModel,
            requests: reqs,
            measuredRequests: max(0, row.measuredRequests ?? 0),
            tableFields: UsageTableFields(
                requests: row.requests, metered: row.measuredRequests, total: row.totalTokens,
                input: row.inputTokens, output: row.outputTokens,
                read: row.cacheReadInputTokens ?? row.cachedInputTokens, write: row.cacheCreationInputTokens
            ),
            excludedRequests: excluded,
            inputTokens: inp,
            outputTokens: out,
            cacheReadInputTokens: cacheRead,
            cacheCreationInputTokens: cacheWrite,
            cacheObservedInputTokens: row.cacheObservedInputTokens.map { max(0, $0) },
            totalTokens: tot,
            hasReportedTotalTokens: hasReportedTotal,
            cacheHitRate: row.cacheHitRate,
            throughputTokensPerSec: row.throughputTokensPerSec,
            estimatedCostUsd: nil,
            ocxNativeCostUsd: modelNative,
            hasTokenBreakdown: hasTokenBreakdown,
            hasInvalidCost: modelInvalid,
            shareRatio: row.shareRatio,
            isUnclassified: isUnclassified
        )
    }
}
