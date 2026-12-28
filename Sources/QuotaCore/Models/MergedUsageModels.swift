import Foundation

public struct ModelUsageSource: Equatable, Codable, Sendable {
    public let provider: String
    public let rawModel: String
    public let requests: Int
    public let measuredRequests: Int
    public let excludedRequests: Int
    let tableFields: UsageTableFields
    public let tokenSplit: UsageTokenSplit?
    public let outputTokens: Int64
    public let totalTokens: Int64
    public let cacheReadInputTokens: Int64
    public let cacheCreationInputTokens: Int64
    public let cacheObservedInputTokens: Int64?
    public let nonCachedTotalTokens: Int64?
    public let estimatedCostUsd: Double?
    public let supplementedCostUsd: Double
    public let actualSpendUsd: Double?
    public let unpricedTokens: Int64
    public let throughputTokensPerSec: Double?
    public let timedOutputTokens: Int64
    public let timedDurationMs: Int64

    public init(
        provider: String,
        rawModel: String,
        requests: Int,
        measuredRequests: Int = 0,
        excludedRequests: Int = 0,
        tableFields: UsageTableFields? = nil,
        tokenSplit: UsageTokenSplit? = nil,
        outputTokens: Int64 = 0,
        totalTokens: Int64,
        cacheReadInputTokens: Int64 = 0,
        cacheCreationInputTokens: Int64 = 0,
        cacheObservedInputTokens: Int64? = nil,
        nonCachedTotalTokens: Int64? = nil,
        estimatedCostUsd: Double? = nil,
        supplementedCostUsd: Double = 0,
        actualSpendUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        throughputTokensPerSec: Double? = nil,
        timedOutputTokens: Int64 = 0,
        timedDurationMs: Int64 = 0
    ) {
        self.provider = provider
        self.rawModel = rawModel
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.excludedRequests = excludedRequests
        self.tableFields = tableFields ?? .legacy(
            requests: requests, metered: measuredRequests, total: totalTokens,
            read: cacheReadInputTokens, write: cacheCreationInputTokens
        )
        self.tokenSplit = tokenSplit
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.cacheReadInputTokens = cacheReadInputTokens
        self.cacheCreationInputTokens = cacheCreationInputTokens
        self.cacheObservedInputTokens = cacheObservedInputTokens
        self.nonCachedTotalTokens = nonCachedTotalTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.supplementedCostUsd = supplementedCostUsd
        self.actualSpendUsd = actualSpendUsd
        self.unpricedTokens = unpricedTokens
        self.throughputTokensPerSec = throughputTokensPerSec
        self.timedOutputTokens = timedOutputTokens
        self.timedDurationMs = timedDurationMs
    }

    private enum CodingKeys: String, CodingKey {
        case provider
        case rawModel
        case requests
        case measuredRequests
        case excludedRequests
        case tableFields
        case tokenSplit
        case outputTokens
        case totalTokens
        case cacheReadInputTokens
        case cacheCreationInputTokens
        case cacheObservedInputTokens
        case nonCachedTotalTokens
        case estimatedCostUsd
        case supplementedCostUsd
        case actualSpendUsd
        case unpricedTokens
        case throughputTokensPerSec
        case timedOutputTokens
        case timedDurationMs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.provider = try c.decode(String.self, forKey: .provider)
        self.rawModel = try c.decode(String.self, forKey: .rawModel)
        self.requests = try c.decode(Int.self, forKey: .requests)
        self.measuredRequests = try c.decodeIfPresent(Int.self, forKey: .measuredRequests) ?? 0
        self.excludedRequests = try c.decodeIfPresent(Int.self, forKey: .excludedRequests) ?? 0
        self.tokenSplit = try c.decodeIfPresent(UsageTokenSplit.self, forKey: .tokenSplit)
        self.outputTokens = try c.decodeIfPresent(Int64.self, forKey: .outputTokens) ?? 0
        self.totalTokens = try c.decode(Int64.self, forKey: .totalTokens)
        self.cacheReadInputTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheReadInputTokens) ?? 0
        self.cacheCreationInputTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheCreationInputTokens) ?? 0
        self.cacheObservedInputTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheObservedInputTokens)
        self.nonCachedTotalTokens = try c.decodeIfPresent(Int64.self, forKey: .nonCachedTotalTokens)
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.supplementedCostUsd = try c.decodeIfPresent(Double.self, forKey: .supplementedCostUsd) ?? 0
        self.actualSpendUsd = try c.decodeIfPresent(Double.self, forKey: .actualSpendUsd)
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.throughputTokensPerSec = try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec)
        self.timedOutputTokens = try c.decodeIfPresent(Int64.self, forKey: .timedOutputTokens) ?? 0
        self.timedDurationMs = try c.decodeIfPresent(Int64.self, forKey: .timedDurationMs) ?? 0
        self.tableFields = try c.decodeIfPresent(UsageTableFields.self, forKey: .tableFields)
            ?? .legacy(
                requests: requests, metered: measuredRequests, total: totalTokens,
                read: cacheReadInputTokens, write: cacheCreationInputTokens
            )
    }

    public var cacheReadTokens: Int64 { max(0, cacheReadInputTokens) }
    public var cacheWriteTokens: Int64 { max(0, cacheCreationInputTokens) }

    public var cacheHitRate: Double? {
        TokenCacheMath.cacheHitRate(
            cacheReadTokens: cacheReadTokens,
            cacheObservedInputTokens: cacheObservedInputTokens
        )
    }
}

public struct MergedModelUsage: Identifiable, Equatable, Codable, Sendable {
    public var id: String { canonicalID }
    public let canonicalID: String
    public let displayName: String
    public let family: ModelFamily
    public let requests: Int
    public let measuredRequests: Int
    public let excludedRequests: Int
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadInputTokens: Int64
    public let cacheCreationInputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let cacheObservedInputTokens: Int64?
    public let totalTokens: Int64
    public let nonCachedTotalTokens: Int64?
    public let estimatedCostUsd: Double?
    public let supplementedCostUsd: Double
    public let actualSpendUsd: Double?
    public let unpricedTokens: Int64
    public let throughputTokensPerSec: Double?
    public let sources: [ModelUsageSource]

    public init(
        canonicalID: String,
        displayName: String,
        family: ModelFamily,
        requests: Int,
        measuredRequests: Int = 0,
        excludedRequests: Int = 0,
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadInputTokens: Int64,
        cacheCreationInputTokens: Int64,
        cacheReadTokens: Int64? = nil,
        cacheWriteTokens: Int64? = nil,
        cacheObservedInputTokens: Int64? = nil,
        totalTokens: Int64,
        nonCachedTotalTokens: Int64?,
        estimatedCostUsd: Double?,
        supplementedCostUsd: Double = 0,
        actualSpendUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        throughputTokensPerSec: Double? = nil,
        sources: [ModelUsageSource]
    ) {
        self.canonicalID = canonicalID
        self.displayName = displayName
        self.family = family
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.excludedRequests = excludedRequests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadInputTokens = cacheReadInputTokens
        self.cacheCreationInputTokens = cacheCreationInputTokens
        self.cacheReadTokens = cacheReadTokens ?? max(0, cacheReadInputTokens)
        self.cacheWriteTokens = cacheWriteTokens ?? max(0, cacheCreationInputTokens)
        self.cacheObservedInputTokens = cacheObservedInputTokens
        self.totalTokens = totalTokens
        self.nonCachedTotalTokens = nonCachedTotalTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.supplementedCostUsd = supplementedCostUsd
        self.actualSpendUsd = actualSpendUsd
        self.unpricedTokens = unpricedTokens
        self.throughputTokensPerSec = throughputTokensPerSec
        self.sources = sources
    }

    private enum CodingKeys: String, CodingKey {
        case canonicalID
        case displayName
        case family
        case requests
        case measuredRequests
        case excludedRequests
        case inputTokens
        case outputTokens
        case cacheReadInputTokens
        case cacheCreationInputTokens
        case cacheReadTokens
        case cacheWriteTokens
        case cacheObservedInputTokens
        case totalTokens
        case nonCachedTotalTokens
        case estimatedCostUsd
        case supplementedCostUsd
        case actualSpendUsd
        case unpricedTokens
        case throughputTokensPerSec
        case sources
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.canonicalID = try c.decode(String.self, forKey: .canonicalID)
        self.displayName = try c.decode(String.self, forKey: .displayName)
        self.family = try c.decode(ModelFamily.self, forKey: .family)
        self.requests = try c.decode(Int.self, forKey: .requests)
        self.measuredRequests = try c.decodeIfPresent(Int.self, forKey: .measuredRequests) ?? 0
        self.excludedRequests = try c.decodeIfPresent(Int.self, forKey: .excludedRequests) ?? 0
        self.inputTokens = try c.decode(Int64.self, forKey: .inputTokens)
        self.outputTokens = try c.decode(Int64.self, forKey: .outputTokens)
        let decodedCacheRead = try c.decode(Int64.self, forKey: .cacheReadInputTokens)
        let decodedCacheCreation = try c.decode(Int64.self, forKey: .cacheCreationInputTokens)
        self.cacheReadInputTokens = decodedCacheRead
        self.cacheCreationInputTokens = decodedCacheCreation
        self.cacheReadTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheReadTokens) ?? max(0, decodedCacheRead)
        self.cacheWriteTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheWriteTokens) ?? max(0, decodedCacheCreation)
        self.cacheObservedInputTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheObservedInputTokens)
        self.totalTokens = try c.decode(Int64.self, forKey: .totalTokens)
        self.nonCachedTotalTokens = try c.decodeIfPresent(Int64.self, forKey: .nonCachedTotalTokens)
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.supplementedCostUsd = try c.decodeIfPresent(Double.self, forKey: .supplementedCostUsd) ?? 0
        self.actualSpendUsd = try c.decodeIfPresent(Double.self, forKey: .actualSpendUsd)
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.throughputTokensPerSec = try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec)
        self.sources = try c.decode([ModelUsageSource].self, forKey: .sources)
    }

    public var isUnclassified: Bool { canonicalID == ModelCanonicalizer.unclassifiedID }

    public func localizedDisplayName(locale: Locale = .current) -> String {
        ModelCanonicalizer.displayName(forCanonicalID: canonicalID, locale: locale)
    }

    public var cacheHitRate: Double? {
        TokenCacheMath.cacheHitRate(
            cacheReadTokens: cacheReadTokens,
            cacheObservedInputTokens: cacheObservedInputTokens
        )
    }
}

public struct MergedProviderUsage: Identifiable, Equatable, Codable, Sendable {
    public var id: String { key }
    public let key: String
    public let displayName: String
    public let requests: Int
    public let measuredRequests: Int
    public let excludedRequests: Int
    public let totalTokens: Int64
    public let nonCachedTotalTokens: Int64?
    public let shareRatio: Double
    public let estimatedCostUsd: Double?
    public let supplementedCostUsd: Double
    public let actualSpendUsd: Double?
    public let unpricedTokens: Int64
    public let throughputTokensPerSec: Double?
    public let rawProviders: [String]
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let cacheObservedInputTokens: Int64?

    public func localizedDisplayName(locale: Locale = .current) -> String {
        ModelCanonicalizer.providerDisplayName(forKey: key, locale: locale)
    }

    public init(
        key: String,
        displayName: String,
        requests: Int,
        measuredRequests: Int,
        excludedRequests: Int = 0,
        totalTokens: Int64,
        nonCachedTotalTokens: Int64?,
        shareRatio: Double,
        estimatedCostUsd: Double?,
        supplementedCostUsd: Double = 0,
        actualSpendUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        throughputTokensPerSec: Double? = nil,
        rawProviders: [String],
        cacheReadTokens: Int64 = 0,
        cacheWriteTokens: Int64 = 0,
        cacheObservedInputTokens: Int64? = nil
    ) {
        self.key = key
        self.displayName = displayName
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.excludedRequests = excludedRequests
        self.totalTokens = totalTokens
        self.nonCachedTotalTokens = nonCachedTotalTokens
        self.shareRatio = shareRatio
        self.estimatedCostUsd = estimatedCostUsd
        self.supplementedCostUsd = supplementedCostUsd
        self.actualSpendUsd = actualSpendUsd
        self.unpricedTokens = unpricedTokens
        self.throughputTokensPerSec = throughputTokensPerSec
        self.rawProviders = rawProviders
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.cacheObservedInputTokens = cacheObservedInputTokens
    }

    private enum CodingKeys: String, CodingKey {
        case key
        case displayName
        case requests
        case measuredRequests
        case excludedRequests
        case totalTokens
        case nonCachedTotalTokens
        case shareRatio
        case estimatedCostUsd
        case supplementedCostUsd
        case actualSpendUsd
        case unpricedTokens
        case throughputTokensPerSec
        case rawProviders
        case cacheReadTokens
        case cacheWriteTokens
        case cacheObservedInputTokens
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.key = try c.decode(String.self, forKey: .key)
        self.displayName = try c.decode(String.self, forKey: .displayName)
        self.requests = try c.decode(Int.self, forKey: .requests)
        self.measuredRequests = try c.decode(Int.self, forKey: .measuredRequests)
        self.excludedRequests = try c.decodeIfPresent(Int.self, forKey: .excludedRequests) ?? 0
        self.totalTokens = try c.decode(Int64.self, forKey: .totalTokens)
        self.nonCachedTotalTokens = try c.decodeIfPresent(Int64.self, forKey: .nonCachedTotalTokens)
        self.shareRatio = try c.decode(Double.self, forKey: .shareRatio)
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.supplementedCostUsd = try c.decodeIfPresent(Double.self, forKey: .supplementedCostUsd) ?? 0
        self.actualSpendUsd = try c.decodeIfPresent(Double.self, forKey: .actualSpendUsd)
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.throughputTokensPerSec = try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec)
        self.rawProviders = try c.decode([String].self, forKey: .rawProviders)
        self.cacheReadTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheReadTokens) ?? 0
        self.cacheWriteTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheWriteTokens) ?? 0
        self.cacheObservedInputTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheObservedInputTokens)
    }

    public var cacheHitRate: Double? {
        TokenCacheMath.cacheHitRate(
            cacheReadTokens: cacheReadTokens,
            cacheObservedInputTokens: cacheObservedInputTokens
        )
    }
}

public enum UsageMerger {
    public static func mergeModels(_ rows: [UsageModelRow]) -> [MergedModelUsage] {
        let grouped = Dictionary(grouping: rows, by: ModelCanonicalizer.usageID(for:))
        let merged = grouped.map { canonicalID, group in
            let sources = group
                .map {
                    ModelUsageSource(
                        provider: $0.provider.rawValue,
                        rawModel: $0.model,
                        requests: $0.requests,
                        measuredRequests: $0.measuredRequests,
                        excludedRequests: $0.excludedRequests,
                        tableFields: $0.tableFields,
                        tokenSplit: $0.hasTokenBreakdown && $0.tableFields.contains(.split) ? UsageTokenSplit(
                            input: $0.inputTokens, output: $0.outputTokens, total: $0.totalTokens,
                            cacheRead: $0.cacheReadInputTokens, cacheWrite: $0.cacheCreationInputTokens,
                            excludedCacheWrite: $0.excludedCacheCreationTokens
                        ) : nil,
                        outputTokens: $0.outputTokens,
                        totalTokens: $0.totalTokens,
                        cacheReadInputTokens: $0.cacheReadInputTokens,
                        cacheCreationInputTokens: $0.cacheCreationInputTokens,
                        cacheObservedInputTokens: $0.tableFields.contains(.cacheRead) && ($0.cacheObservedInputTokens ?? 0) > 0
                            ? $0.cacheObservedInputTokens : nil,
                        nonCachedTotalTokens: $0.nonCachedTotalTokens,
                        estimatedCostUsd: $0.estimatedCostUsd,
                        supplementedCostUsd: $0.supplementedCostUsd,
                        actualSpendUsd: $0.actualSpendUsd,
                        unpricedTokens: $0.unpricedTokens,
                        throughputTokensPerSec: $0.throughputTokensPerSec,
                        timedOutputTokens: $0.timedOutputTokens,
                        timedDurationMs: $0.timedDurationMs
                    )
                }
                .sorted { ($0.totalTokens, $0.requests) > ($1.totalTokens, $1.requests) }
            let weightedSpeed = weightedThroughput(group.compactMap(\.effectiveThroughputTiming))
            let totalCacheRead = group.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.cacheReadInputTokens)) }
            let totalCacheWrite = group.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.cacheCreationInputTokens)) }
            let cacheSummary = mergeCacheMetrics(
                group.map { ($0.cacheReadInputTokens, $0.tableFields.contains(.cacheRead) ? $0.cacheObservedInputTokens : nil) },
                fallbackCacheRead: totalCacheRead
            )
            return MergedModelUsage(
                canonicalID: canonicalID,
                displayName: ModelCanonicalizer.displayName(forCanonicalID: canonicalID, locale: Locale(identifier: "en")),
                family: ModelCanonicalizer.family(ofCanonicalID: canonicalID),
                requests: group.reduce(0) { SaturatingMath.addInt($0, max(0, $1.requests)) },
                measuredRequests: group.reduce(0) { SaturatingMath.addInt($0, max(0, $1.measuredRequests)) },
                excludedRequests: group.reduce(0) { SaturatingMath.addInt($0, max(0, $1.excludedRequests)) },
                inputTokens: group.reduce(0) { SaturatingMath.add($0, max(0, $1.inputTokens)) },
                outputTokens: group.reduce(0) { SaturatingMath.add($0, max(0, $1.outputTokens)) },
                cacheReadInputTokens: totalCacheRead,
                cacheCreationInputTokens: totalCacheWrite,
                cacheReadTokens: cacheSummary.cacheReadTokens,
                cacheWriteTokens: totalCacheWrite,
                cacheObservedInputTokens: cacheSummary.cacheObservedInputTokens,
                totalTokens: group.reduce(0) { SaturatingMath.add($0, max(0, $1.totalTokens)) },
                nonCachedTotalTokens: sumOfPresentNonCached(group),
                estimatedCostUsd: sumOfPresentCosts(group.map(\.estimatedCostUsd)),
                supplementedCostUsd: group.reduce(0) { $0 + max(0, $1.supplementedCostUsd) },
                actualSpendUsd: sumOfPresentCosts(group.map(\.actualSpendUsd)),
                unpricedTokens: group.reduce(0) { SaturatingMath.add($0, max(0, $1.unpricedTokens)) },
                throughputTokensPerSec: weightedSpeed,
                sources: sources
            )
        }
        return merged.sorted { lhs, rhs in
            if lhs.isUnclassified != rhs.isUnclassified {
                return rhs.isUnclassified
            }
            return (lhs.totalTokens, lhs.requests, rhs.canonicalID) > (rhs.totalTokens, rhs.requests, lhs.canonicalID)
        }
    }

    public static func mergeProviders(_ rows: [UsageProviderRow]) -> [MergedProviderUsage] {
        let grouped = Dictionary(grouping: rows) { ModelCanonicalizer.canonicalProviderKey($0.provider) }
        let grandTotal = rows.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.totalTokens)) }
        let merged = grouped.map { key, group in
            let groupTotal = group.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.totalTokens)) }
            let computedShare: Double
            if grandTotal > 0 {
                computedShare = Double(groupTotal) / Double(grandTotal)
            } else {
                computedShare = group.reduce(0.0) { $0 + $1.shareRatio }
            }
            let weightedSpeed = weightedThroughput(group.compactMap(\.effectiveThroughputTiming))
            let totalCacheRead = group.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.cacheReadInputTokens)) }
            let totalCacheWrite = group.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.cacheCreationInputTokens)) }
            let cacheSummary = mergeCacheMetrics(
                group.map { ($0.cacheReadInputTokens, $0.tableFields.contains(.cacheRead) ? $0.cacheObservedInputTokens : nil) },
                fallbackCacheRead: totalCacheRead
            )
            return MergedProviderUsage(
                key: key,
                displayName: ModelCanonicalizer.providerDisplayName(forKey: key, locale: Locale(identifier: "en")),
                requests: group.reduce(0) { SaturatingMath.addInt($0, max(0, $1.requests)) },
                measuredRequests: group.reduce(0) { SaturatingMath.addInt($0, max(0, $1.measuredRequests)) },
                excludedRequests: group.reduce(0) { SaturatingMath.addInt($0, max(0, $1.excludedRequests)) },
                totalTokens: groupTotal,
                nonCachedTotalTokens: sumOfPresentProviderNonCached(group),
                shareRatio: computedShare,
                estimatedCostUsd: sumOfPresentCosts(group.map(\.estimatedCostUsd)),
                supplementedCostUsd: group.reduce(0) { $0 + max(0, $1.supplementedCostUsd) },
                actualSpendUsd: sumOfPresentCosts(group.map(\.actualSpendUsd)),
                unpricedTokens: group.reduce(0) { SaturatingMath.add($0, max(0, $1.unpricedTokens)) },
                throughputTokensPerSec: weightedSpeed,
                rawProviders: group.map(\.provider.rawValue).sorted(),
                cacheReadTokens: cacheSummary.cacheReadTokens,
                cacheWriteTokens: totalCacheWrite,
                cacheObservedInputTokens: cacheSummary.cacheObservedInputTokens
            )
        }
        return merged.sorted { ($0.totalTokens, $0.requests, $1.key) > ($1.totalTokens, $1.requests, $0.key) }
    }

    static func mergeCacheMetrics(
        _ items: [(cacheRead: Int64, cacheObserved: Int64?)],
        fallbackCacheRead: Int64
    ) -> (cacheReadTokens: Int64, cacheObservedInputTokens: Int64?) {
        var observedReadSum: Int64 = 0
        var observedInputSum: Int64 = 0
        var hasObserved = false
        for item in items {
            guard let observed = item.cacheObserved, observed > 0 else { continue }
            observedInputSum = SaturatingMath.add(observedInputSum, observed)
            observedReadSum = SaturatingMath.add(observedReadSum, max(0, item.cacheRead))
            hasObserved = true
        }
        guard hasObserved else {
            return (fallbackCacheRead, nil)
        }
        return (observedReadSum, observedInputSum)
    }

    static func weightedThroughput(_ timings: [(output: Double, durationSeconds: Double)]) -> Double? {
        var totalOutput = 0.0
        var totalSeconds = 0.0
        for item in timings {
            guard item.output.isFinite, item.durationSeconds.isFinite, item.output > 0, item.durationSeconds > 0 else {
                continue
            }
            totalOutput += item.output
            totalSeconds += item.durationSeconds
        }
        guard totalOutput > 0, totalSeconds > 0 else { return nil }
        return totalOutput / totalSeconds
    }

    private static func sumOfPresentProviderNonCached(_ rows: [UsageProviderRow]) -> Int64? {
        let nonCachedValues: [Int64?] = rows.map { row in
            guard let nonCachedIn = TokenCacheMath.nonCachedInputTokens(
                inputTokens: row.inputTokens,
                outputTokens: row.outputTokens,
                cacheReadInputTokens: row.cacheReadInputTokens,
                cacheCreationInputTokens: row.cacheCreationInputTokens,
                excludedCacheCreationTokens: row.excludedCacheCreationTokens,
                cacheObservedInputTokens: row.cacheObservedInputTokens,
                rawRate: row.rawCacheHitRate,
                totalTokens: row.totalTokens
            ) else {
                return nil
            }
            return SaturatingMath.add(nonCachedIn, max(0, row.outputTokens))
        }
        let observedNonZero = zip(rows, nonCachedValues).filter { $0.0.totalTokens > 0 && $0.1 != nil }
        if !observedNonZero.isEmpty {
            return nonCachedValues.compactMap { $0 }.reduce(0, SaturatingMath.add)
        }
        if zip(rows, nonCachedValues).allSatisfy({ $0.0.totalTokens == 0 && $0.1 != nil }) {
            return 0
        }
        return nil
    }

    public static func tokensByFamily(_ rows: [UsageModelRow]) -> [ModelFamily: Int64] {
        rows.reduce(into: [:]) { totals, row in
            let family = ModelCanonicalizer.family(ofCanonicalID: ModelCanonicalizer.usageID(for: row))
            totals[family] = SaturatingMath.add(totals[family, default: 0], max(0, row.totalTokens))
        }
    }

    private static func sumOfPresentCosts(_ costs: [Double?]) -> Double? {
        let present = costs.compactMap { $0 }.filter { $0.isFinite && $0 >= 0 }
        return present.isEmpty ? nil : present.reduce(0, +)
    }

    private static func sumOfPresentNonCached(_ rows: [UsageModelRow]) -> Int64? {
        let observedNonZero = rows.filter { $0.totalTokens > 0 && $0.nonCachedTotalTokens != nil }
        if !observedNonZero.isEmpty {
            return rows.compactMap(\.nonCachedTotalTokens).reduce(0, SaturatingMath.add)
        }
        if rows.allSatisfy({ $0.totalTokens == 0 && $0.nonCachedTotalTokens != nil }) {
            return 0
        }
        return nil
    }

    public static func agyUsageModelRow(from row: AgyTokenModelRow) -> UsageModelRow {
        let observedInput = row.inputTokensIncludingCache
        return UsageModelRow(
            provider: ProviderID(rawValue: "agy"),
            model: row.model,
            resolvedModel: nil,
            requests: max(0, row.steps),
            measuredRequests: max(0, row.steps),
            excludedRequests: max(0, row.unpricedSteps),
            inputTokens: observedInput,
            outputTokens: max(0, row.outputTokens),
            cacheReadInputTokens: max(0, row.cacheReadTokens),
            cacheCreationInputTokens: max(0, row.cacheWriteTokens),
            excludedCacheCreationTokens: max(0, row.cacheWriteTokens),
            cacheObservedInputTokens: observedInput > 0 ? observedInput : nil,
            totalTokens: row.totalTokens,
            cacheHitRate: nil,
            throughputTokensPerSec: row.throughputTokensPerSec,
            timedOutputTokens: max(0, row.timedOutputTokens),
            timedDurationMs: max(0, row.timedDurationMs),
            estimatedCostUsd: row.estimatedCostUsd,
            supplementedCostUsd: 0,
            actualSpendUsd: nil,
            unpricedTokens: max(0, row.unpricedTokens),
            shareRatio: nil,
            isUnclassified: ModelCanonicalizer.canonicalID(row.model) == ModelCanonicalizer.unclassifiedID
        )
    }

    public static func codexUsageModelRow(from row: CodexRolloutModelRow) -> UsageModelRow {
        let observedInput = row.inputTokensIncludingCache
        return UsageModelRow(
            provider: ProviderID(rawValue: "codex-native"),
            model: row.model,
            resolvedModel: nil,
            requests: max(0, row.requests),
            measuredRequests: max(0, row.requests),
            excludedRequests: max(0, row.unpricedRequests),
            inputTokens: observedInput,
            outputTokens: max(0, row.outputTokens),
            cacheReadInputTokens: max(0, row.cacheReadTokens),
            cacheCreationInputTokens: max(0, row.cacheWriteTokens),
            excludedCacheCreationTokens: max(0, row.cacheWriteTokens),
            cacheObservedInputTokens: observedInput > 0 ? observedInput : nil,
            totalTokens: row.totalTokens,
            cacheHitRate: nil,
            throughputTokensPerSec: row.throughputTokensPerSec,
            timedOutputTokens: 0,
            timedDurationMs: 0,
            estimatedCostUsd: row.estimatedCostUsd,
            supplementedCostUsd: 0,
            actualSpendUsd: nil,
            unpricedTokens: max(0, row.unpricedTokens),
            shareRatio: nil,
            isUnclassified: ModelCanonicalizer.canonicalID(row.model) == ModelCanonicalizer.unclassifiedID
        )
    }

    public static func claudeUsageModelRow(from row: ClaudeModelRow) -> UsageModelRow {
        let observedInput = SaturatingMath.add(
            max(0, row.inputTokens),
            max(0, row.cacheReadInputTokens),
            max(0, row.cacheCreationInputTokens)
        )
        return UsageModelRow(
            provider: ProviderID(rawValue: "claude-code"),
            model: row.model,
            resolvedModel: nil,
            requests: 0,
            measuredRequests: 0,
            tableFields: [.tokens, .split, .cacheRead, .cacheWrite],
            excludedRequests: 0,
            inputTokens: observedInput,
            outputTokens: max(0, row.outputTokens),
            cacheReadInputTokens: max(0, row.cacheReadInputTokens),
            cacheCreationInputTokens: max(0, row.cacheCreationInputTokens),
            excludedCacheCreationTokens: 0,
            cacheObservedInputTokens: observedInput > 0 ? observedInput : nil,
            totalTokens: row.totalTokens,
            cacheHitRate: nil,
            throughputTokensPerSec: nil,
            timedOutputTokens: 0,
            timedDurationMs: 0,
            estimatedCostUsd: row.estimatedCostUsd,
            supplementedCostUsd: 0,
            actualSpendUsd: nil,
            unpricedTokens: max(0, row.unpricedTokens),
            shareRatio: nil,
            isUnclassified: ModelCanonicalizer.canonicalID(row.model) == ModelCanonicalizer.unclassifiedID
        )
    }

    public static func merge(
        ocx: UsageReport?,
        agy: AgyTokenHistorySummary?,
        range: UsageRange,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> UsageReport? {
        let allowedDates: Set<String> = (range == .all) ? [] : allowedDayStrings(for: range, now: now, timeZone: timeZone)

        let agyMatchingDays: [AgyTokenDayPoint]
        if let agy {
            agyMatchingDays = (range == .all)
                ? agy.dailyByDate
                : agy.dailyByDate.filter { allowedDates.contains($0.date) }
        } else {
            agyMatchingDays = []
        }

        let agySteps = agyMatchingDays.reduce(0) { SaturatingMath.addInt($0, max(0, $1.steps)) }
        let agyParticipated = !agyMatchingDays.isEmpty && agySteps > 0

        let effectiveOcx: UsageReport?
        if let ocx {
            if ocx.days.isEmpty {
                let todayDay = TimestampNormalizer.dayString(from: now, timeZone: timeZone)
                let genDay = TimestampNormalizer.dayString(from: ocx.generatedAt, timeZone: timeZone)
                effectiveOcx = (ocx.range == range && genDay == todayDay) ? ocx : nil
            } else if range == .all {
                effectiveOcx = withResidualOtherDays(ocx)
            } else {
                effectiveOcx = filterOcxReport(ocx, range: range, allowedDates: allowedDates, now: now, timeZone: timeZone)
            }
        } else {
            effectiveOcx = nil
        }

        guard agyParticipated else {
            return effectiveOcx
        }

        struct AgyModelAccum {
            var steps: Int = 0
            var nonCachedIn: Int64 = 0
            var out: Int64 = 0
            var cacheRead: Int64 = 0
            var cacheWrite: Int64 = 0
            var thinking: Int64 = 0
            var timedOut: Int64 = 0
            var timedMs: Int64 = 0
            var cost: Double?
            var unpriced: Int64 = 0
            var unpricedSteps: Int = 0
        }
        var agyModelTotals: [String: AgyModelAccum] = [:]
        var agyNonCachedIn: Int64 = 0
        var agyOut: Int64 = 0
        var agyCacheRead: Int64 = 0
        var agyCacheWrite: Int64 = 0
        var agyThinking: Int64 = 0
        var agyTimedOut: Int64 = 0
        var agyTimedMs: Int64 = 0
        var agyTotalCost: Double?
        var agyTotalUnpriced: Int64 = 0
        var agyTotalUnpricedSteps = 0

        for day in agyMatchingDays {
            agyNonCachedIn = SaturatingMath.add(agyNonCachedIn, max(0, day.nonCachedInputTokens))
            agyOut = SaturatingMath.add(agyOut, max(0, day.outputTokens))
            agyCacheRead = SaturatingMath.add(agyCacheRead, max(0, day.cacheReadTokens))
            agyCacheWrite = SaturatingMath.add(agyCacheWrite, max(0, day.cacheWriteTokens))
            agyThinking = SaturatingMath.add(agyThinking, max(0, day.thinkingTokens))
            agyTimedOut = SaturatingMath.add(agyTimedOut, max(0, day.timedOutputTokens))
            agyTimedMs = SaturatingMath.add(agyTimedMs, max(0, day.timedDurationMs))
            if let dayCost = day.estimatedCostUsd, dayCost.isFinite {
                agyTotalCost = (agyTotalCost ?? 0) + max(0, dayCost)
            }
            agyTotalUnpriced = SaturatingMath.add(agyTotalUnpriced, max(0, day.unpricedTokens))
            agyTotalUnpricedSteps = SaturatingMath.addInt(agyTotalUnpricedSteps, max(0, day.unpricedSteps))
            for row in day.models {
                var prev = agyModelTotals[row.model] ?? AgyModelAccum()
                prev.steps = SaturatingMath.addInt(prev.steps, max(0, row.steps))
                prev.nonCachedIn = SaturatingMath.add(prev.nonCachedIn, max(0, row.nonCachedInputTokens))
                prev.out = SaturatingMath.add(prev.out, max(0, row.outputTokens))
                prev.cacheRead = SaturatingMath.add(prev.cacheRead, max(0, row.cacheReadTokens))
                prev.cacheWrite = SaturatingMath.add(prev.cacheWrite, max(0, row.cacheWriteTokens))
                prev.thinking = SaturatingMath.add(prev.thinking, max(0, row.thinkingTokens))
                prev.timedOut = SaturatingMath.add(prev.timedOut, max(0, row.timedOutputTokens))
                prev.timedMs = SaturatingMath.add(prev.timedMs, max(0, row.timedDurationMs))
                if let rc = row.estimatedCostUsd, rc.isFinite {
                    prev.cost = (prev.cost ?? 0) + max(0, rc)
                }
                prev.unpriced = SaturatingMath.add(prev.unpriced, max(0, row.unpricedTokens))
                prev.unpricedSteps = SaturatingMath.addInt(prev.unpricedSteps, max(0, row.unpricedSteps))
                agyModelTotals[row.model] = prev
            }
        }

        let agyObservedIn = SaturatingMath.add(agyNonCachedIn, agyCacheRead)
        let agyTotalTokens = SaturatingMath.add(agyObservedIn, agyOut)
        let agySpeed: Double? = (agyTimedOut > 0 && agyTimedMs > 0)
            ? Double(agyTimedOut) / (Double(agyTimedMs) / 1000.0)
            : nil
        let agyModelRows: [UsageModelRow] = agyModelTotals.keys.sorted().map { model in
            let v = agyModelTotals[model]!
            return agyUsageModelRow(from: AgyTokenModelRow(
                model: model,
                steps: v.steps,
                nonCachedInputTokens: v.nonCachedIn,
                outputTokens: v.out,
                cacheReadTokens: v.cacheRead,
                cacheWriteTokens: v.cacheWrite,
                thinkingTokens: v.thinking,
                timedOutputTokens: v.timedOut,
                timedDurationMs: v.timedMs,
                estimatedCostUsd: v.cost,
                unpricedTokens: v.unpriced,
                unpricedSteps: v.unpricedSteps
            ))
        }

        var dayMap: [String: UsageDayPoint] = [:]
        for day in effectiveOcx?.days ?? [] {
            dayMap[day.date] = day
        }
        for agyDay in agyMatchingDays where agyDay.steps > 0 || agyDay.totalTokens > 0 {
            let dayModels = agyDay.models.map(agyUsageModelRow(from:))
            let agyDaySteps = max(0, agyDay.steps)
            if let existing = dayMap[agyDay.date] {
                let mergedNonCached: Int64? = existing.nonCachedTokens.map {
                    SaturatingMath.add(max(0, $0), agyDay.nonCachedTotalTokens)
                }
                let mergedCost = sumOfPresentCosts([existing.estimatedCostUsd, agyDay.estimatedCostUsd])
                dayMap[agyDay.date] = UsageDayPoint(
                    date: agyDay.date,
                    requests: SaturatingMath.addInt(max(0, existing.requests), agyDaySteps),
                    measuredRequests: SaturatingMath.addInt(max(0, existing.measuredRequests), agyDaySteps),
                    reportedRequests: existing.reportedRequests,
                    totalTokens: SaturatingMath.add(max(0, existing.totalTokens), agyDay.totalTokens),
                    nonCachedTokens: mergedNonCached,
                    estimatedCostUsd: mergedCost,
                    ocxNativeCostUsd: existing.ocxNativeCostUsd,
                    supplementedCostUsd: existing.supplementedCostUsd,
                    actualSpendUsd: existing.actualSpendUsd,
                    unpricedTokens: SaturatingMath.add(max(0, existing.unpricedTokens), max(0, agyDay.unpricedTokens)),
                    models: existing.models + dayModels
                )
            } else {
                dayMap[agyDay.date] = UsageDayPoint(
                    date: agyDay.date,
                    requests: agyDaySteps,
                    measuredRequests: agyDaySteps,
                    reportedRequests: 0,
                    totalTokens: agyDay.totalTokens,
                    nonCachedTokens: agyDay.nonCachedTotalTokens,
                    estimatedCostUsd: agyDay.estimatedCostUsd,
                    ocxNativeCostUsd: nil,
                    supplementedCostUsd: 0,
                    actualSpendUsd: nil,
                    unpricedTokens: max(0, agyDay.unpricedTokens),
                    models: dayModels
                )
            }
        }
        let mergedDays = dayMap.values.sorted { $0.date < $1.date }

        let agyProviderRow = UsageProviderRow(
            provider: ProviderID(rawValue: "agy"),
            requests: agySteps,
            measuredRequests: agySteps,
            excludedRequests: agyTotalUnpricedSteps,
            inputTokens: agyObservedIn,
            outputTokens: agyOut,
            cacheReadInputTokens: agyCacheRead,
            cacheCreationInputTokens: agyCacheWrite,
            excludedCacheCreationTokens: agyCacheWrite,
            cacheObservedInputTokens: agyObservedIn > 0 ? agyObservedIn : nil,
            totalTokens: agyTotalTokens,
            cacheHitRate: nil,
            throughputTokensPerSec: agySpeed,
            timedOutputTokens: agyTimedOut,
            timedDurationMs: agyTimedMs,
            shareRatio: 0,
            estimatedCostUsd: agyTotalCost,
            supplementedCostUsd: 0,
            actualSpendUsd: nil,
            unpricedTokens: agyTotalUnpriced
        )

        guard let ocx = effectiveOcx else {
            let agySummary = UsageSummary(
                requests: agySteps,
                measuredRequests: agySteps,
                reportedRequests: 0,
                estimatedRequests: 0,
                unreportedRequests: 0,
                unsupportedRequests: 0,
                excludedRequests: agyTotalUnpricedSteps,
                inputTokens: agyObservedIn,
                outputTokens: agyOut,
                cachedInputTokens: agyCacheRead,
                cacheCreationInputTokens: agyCacheWrite,
                excludedCacheCreationTokens: agyCacheWrite,
                cacheObservedInputTokens: agyObservedIn > 0 ? agyObservedIn : nil,
                reasoningOutputTokens: agyThinking,
                totalTokens: agyTotalTokens,
                coverageRatio: 1.0,
                estimatedCostUsd: agyTotalCost,
                ocxNativeCostUsd: nil,
                supplementedCostUsd: 0,
                agyEstimatedCostUsd: agyTotalCost,
                actualSpendUsd: nil,
                unpricedTokens: agyTotalUnpriced,
                throughputOutputTokens: agyTimedOut,
                throughputDurationMs: agyTimedMs,
                throughputTokensPerSec: agySpeed,
                rawCacheHitRate: nil
            )
            return UsageReport(
                range: range,
                surface: .all,
                generatedAt: now,
                summary: agySummary,
                truncation: UsageTruncationFlags(),
                days: mergedDays,
                models: agyModelRows,
                providers: [agyProviderRow],
                apps: [],
                accounts: [],
                participatingSources: [.agy]
            )
        }

        let ocxIn = max(Int64(0), ocx.summary.inputTokens)
        let ocxOut = max(Int64(0), ocx.summary.outputTokens)
        let ocxTotal = max(Int64(0), ocx.summary.totalTokens)
        let ocxBaseSum = SaturatingMath.add(ocxIn, ocxOut)
        let ocxCacheSum = SaturatingMath.add(max(0, ocx.summary.cachedInputTokens), max(0, ocx.summary.cacheCreationInputTokens))
        let normalizedOcxInput: Int64
        if ocxCacheSum > 0, ocxTotal > ocxBaseSum, SaturatingMath.clampedSub(ocxTotal, ocxBaseSum) >= SaturatingMath.clampedSub(ocxCacheSum, 1) {
            normalizedOcxInput = SaturatingMath.add(ocxIn, ocxCacheSum)
        } else {
            normalizedOcxInput = ocxIn
        }

        let mergedObserved: Int64?
        if let ocxObserved = ocx.summary.cacheObservedInputTokens,
           ocxObserved > 0,
           agyObservedIn > 0 {
            mergedObserved = SaturatingMath.add(ocxObserved, agyObservedIn)
        } else {
            mergedObserved = nil
        }
        let mergedRawRate: Double? = nil
        let agyTimingTuple: (output: Double, durationSeconds: Double)? = (agyTimedOut > 0 && agyTimedMs > 0)
            ? (Double(agyTimedOut), Double(agyTimedMs) / 1000.0)
            : nil
        let mergedSpeed = weightedThroughput([ocx.summary.effectiveThroughputTiming, agyTimingTuple].compactMap { $0 })
            ?? ocx.summary.throughputTokensPerSec

        let mergedSummary = UsageSummary(
            requests: SaturatingMath.addInt(max(0, ocx.summary.requests), agySteps),
            measuredRequests: SaturatingMath.addInt(max(0, ocx.summary.measuredRequests), agySteps),
            reportedRequests: ocx.summary.reportedRequests,
            estimatedRequests: ocx.summary.estimatedRequests,
            unreportedRequests: max(0, ocx.summary.unreportedRequests),
            unsupportedRequests: ocx.summary.unsupportedRequests,
            hasReportedRequests: ocx.summary.hasReportedRequests,
            hasEstimatedRequests: ocx.summary.hasEstimatedRequests,
            hasUnreportedRequests: ocx.summary.hasUnreportedRequests,
            hasUnsupportedRequests: ocx.summary.hasUnsupportedRequests,
            excludedRequests: SaturatingMath.addInt(max(0, ocx.summary.excludedRequests), agyTotalUnpricedSteps),
            inputTokens: SaturatingMath.add(normalizedOcxInput, agyObservedIn),
            outputTokens: SaturatingMath.add(ocxOut, agyOut),
            cachedInputTokens: SaturatingMath.add(max(0, ocx.summary.cachedInputTokens), agyCacheRead),
            cacheCreationInputTokens: SaturatingMath.add(max(0, ocx.summary.cacheCreationInputTokens), agyCacheWrite),
            excludedCacheCreationTokens: SaturatingMath.add(max(0, ocx.summary.excludedCacheCreationTokens), agyCacheWrite),
            cacheObservedInputTokens: mergedObserved,
            reasoningOutputTokens: SaturatingMath.add(max(0, ocx.summary.reasoningOutputTokens), agyThinking),
            totalTokens: SaturatingMath.add(ocxTotal, agyTotalTokens),
            coverageRatio: ocx.summary.coverageRatio,
            estimatedCostUsd: sumOfPresentCosts([ocx.summary.estimatedCostUsd, agyTotalCost]),
            ocxNativeCostUsd: ocx.summary.ocxNativeCostUsd,
            supplementedCostUsd: ocx.summary.supplementedCostUsd,
            agyEstimatedCostUsd: agyTotalCost,
            actualSpendUsd: ocx.summary.actualSpendUsd,
            unpricedTokens: SaturatingMath.add(max(0, ocx.summary.unpricedTokens), agyTotalUnpriced),
            throughputOutputTokens: SaturatingMath.add(max(0, ocx.summary.throughputOutputTokens), agyTimedOut),
            throughputDurationMs: SaturatingMath.add(max(0, ocx.summary.throughputDurationMs), agyTimedMs),
            throughputTokensPerSec: mergedSpeed,
            rawCacheHitRate: mergedRawRate
        )

        return UsageReport(
            range: ocx.range,
            surface: ocx.surface,
            since: ocx.since,
            until: ocx.until,
            generatedAt: ocx.generatedAt,
            generatedLocalDay: ocx.generatedLocalDay,
            generatedTimeZoneIdentifier: ocx.generatedTimeZoneIdentifier,
            snapshotWindowStart: ocx.snapshotWindowStart,
            snapshotWindowEnd: ocx.snapshotWindowEnd,
            summary: mergedSummary,
            truncation: ocx.truncation,
            days: mergedDays,
            models: ocx.models + agyModelRows,
            providers: ocx.providers + [agyProviderRow],
            apps: ocx.apps,
            accounts: ocx.accounts,
            participatingSources: [.ocx, .agy]
        )
    }

    private static func filterOcxReport(
        _ ocx: UsageReport,
        range: UsageRange,
        allowedDates: Set<String>,
        now: Date,
        timeZone: TimeZone
    ) -> UsageReport? {
        let todayDay = TimestampNormalizer.dayString(from: now, timeZone: timeZone)
        let reportLocalDay = ocx.generatedLocalDay ?? TimestampNormalizer.dayString(from: ocx.generatedAt, timeZone: timeZone)
        let tzMatches: Bool = {
            guard let id = ocx.generatedTimeZoneIdentifier else { return true }
            if id == timeZone.identifier { return true }
            return TimeZone(identifier: id)?.identifier == timeZone.identifier
        }()
        if range != .all && !tzMatches {
            return nil
        }
        let sameRangeAndDateAndTZ = (ocx.range == range) && (reportLocalDay == todayDay) && tzMatches

        if ocx.days.isEmpty {
            guard sameRangeAndDateAndTZ else {
                return nil
            }
            return UsageReport(
                range: ocx.range,
                surface: ocx.surface,
                since: ocx.since,
                until: ocx.until,
                generatedAt: ocx.generatedAt,
                generatedLocalDay: ocx.generatedLocalDay,
                generatedTimeZoneIdentifier: ocx.generatedTimeZoneIdentifier,
                snapshotWindowStart: ocx.snapshotWindowStart,
                snapshotWindowEnd: ocx.snapshotWindowEnd,
                summary: ocx.summary,
                truncation: ocx.truncation,
                days: [],
                models: ocx.models,
                providers: ocx.providers,
                apps: ocx.apps,
                accounts: ocx.accounts,
                participatingSources: [.ocx]
            )
        }

        let matchingDays = ocx.days.filter { allowedDates.contains($0.date) }
        guard !matchingDays.isEmpty else {
            return nil
        }

        if sameRangeAndDateAndTZ && matchingDays.count == ocx.days.count {
            return withResidualOtherDays(ocx)
        }

        return rebuildOcxReport(from: ocx, matchingDays: matchingDays)
    }

    private static func withResidualOtherDays(_ ocx: UsageReport) -> UsageReport {
        let normalizedDays = ocx.resolvingTableModels(in: ocx.days).map(normalizeDayWithResidual)
        return UsageReport(
            range: ocx.range,
            surface: ocx.surface,
            since: ocx.since,
            until: ocx.until,
            generatedAt: ocx.generatedAt,
            generatedLocalDay: ocx.generatedLocalDay,
            generatedTimeZoneIdentifier: ocx.generatedTimeZoneIdentifier,
            snapshotWindowStart: ocx.snapshotWindowStart,
            snapshotWindowEnd: ocx.snapshotWindowEnd,
            summary: ocx.summary,
            truncation: ocx.truncation,
            days: normalizedDays,
            models: ocx.rankedTableModels,
            providers: ocx.providers,
            apps: ocx.apps,
            accounts: ocx.accounts,
            participatingSources: [.ocx]
        )
    }

    private static func normalizeDayWithResidual(_ day: UsageDayPoint) -> UsageDayPoint {
        reconcileDay(day, includeCostOnlyResidual: false, recomputeDayDerivedCosts: false)
    }

    private static func reconcileDayForRebuild(_ day: UsageDayPoint) -> UsageDayPoint {
        reconcileDay(day, includeCostOnlyResidual: true, recomputeDayDerivedCosts: true)
    }

    private static func reconcileDay(
        _ day: UsageDayPoint,
        includeCostOnlyResidual: Bool,
        recomputeDayDerivedCosts: Bool
    ) -> UsageDayPoint {
        let dayTotalTokens = max(Int64(0), day.totalTokens)
        let modelTokenSum = day.models.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.totalTokens)) }
        let residualTokens = SaturatingMath.clampedSub(dayTotalTokens, modelTokenSum)

        let dayRequests = max(0, day.requests)
        let modelReqSum = day.models.reduce(0) { SaturatingMath.addInt($0, max(0, $1.requests)) }
        let residualRequests = SaturatingMath.clampedSubInt(dayRequests, modelReqSum)

        let hasResidualUsage = residualTokens > 0 || (day.models.isEmpty && residualRequests > 0)

        let dayNativeCost: Double? = (!day.hasInvalidCost && day.ocxNativeCostUsd != nil && day.ocxNativeCostUsd!.isFinite && day.ocxNativeCostUsd! >= 0)
            ? day.ocxNativeCostUsd
            : nil
        let anyModelHasValidNative = day.models.contains {
            !$0.hasInvalidCost && $0.ocxNativeCostUsd != nil && $0.ocxNativeCostUsd!.isFinite && $0.ocxNativeCostUsd! >= 0
        }
        let modelNativeSum = day.models.reduce(0.0) { acc, m in
            guard !m.hasInvalidCost, let n = m.ocxNativeCostUsd, n.isFinite, n >= 0 else { return acc }
            return acc + n
        }
        let residualNativeCost: Double?
        let hasPositiveResidualCost: Bool
        if let dayNative = dayNativeCost {
            let diff = dayNative - modelNativeSum
            if diff > 1e-12 {
                residualNativeCost = diff
                hasPositiveResidualCost = true
            } else if !anyModelHasValidNative {
                residualNativeCost = 0.0
                hasPositiveResidualCost = false
            } else {
                residualNativeCost = nil
                hasPositiveResidualCost = false
            }
        } else {
            residualNativeCost = nil
            hasPositiveResidualCost = false
        }

        let shouldAppendResidual = hasResidualUsage
            || (includeCostOnlyResidual && (hasPositiveResidualCost || (!anyModelHasValidNative && dayNativeCost != nil)))
        let reconciledModels: [UsageModelRow]
        if shouldAppendResidual {
            let dayMeasured = max(0, day.measuredRequests)
            let modelMeasuredSum = day.models.reduce(0) { SaturatingMath.addInt($0, max(0, $1.measuredRequests)) }
            let residualMeasured = hasResidualUsage ? SaturatingMath.clampedSubInt(dayMeasured, modelMeasuredSum) : 0
            let residualRow = UsageModelRow(
                provider: .unknown,
                model: ModelCanonicalizer.unclassifiedID,
                resolvedModel: nil,
                requests: hasResidualUsage ? residualRequests : 0,
                measuredRequests: residualMeasured,
                tableFields: residualMeasured > 0 ? [.requests, .metered, .tokens] : [.requests, .tokens],
                inputTokens: 0,
                outputTokens: 0,
                cacheReadInputTokens: 0,
                cacheCreationInputTokens: 0,
                cacheObservedInputTokens: nil,
                totalTokens: hasResidualUsage ? residualTokens : 0,
                cacheHitRate: nil,
                throughputTokensPerSec: nil,
                estimatedCostUsd: residualNativeCost,
                ocxNativeCostUsd: residualNativeCost,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                hasTokenBreakdown: true,
                hasInvalidCost: false,
                unpricedTokens: 0,
                shareRatio: nil,
                isUnclassified: true
            )
            reconciledModels = day.models + [residualRow]
        } else {
            reconciledModels = day.models
        }

        guard recomputeDayDerivedCosts else {
            guard shouldAppendResidual else { return day }
            return day.replacingModels(reconciledModels)
        }

        var modelsNativeSum = 0.0
        var hasModelsNative = false
        var modelsSuppSum = 0.0
        var modelsActualSum = 0.0
        var hasModelsActual = false
        var modelsUnpricedSum: Int64 = 0
        for row in reconciledModels {
            if !row.hasInvalidCost, let n = row.ocxNativeCostUsd, n.isFinite, n >= 0 {
                modelsNativeSum += n
                hasModelsNative = true
            }
            modelsSuppSum += max(0, row.supplementedCostUsd)
            if row.provider == .deepseek, !row.hasInvalidCost {
                let rowValidActual = row.actualSpendUsd.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil }
                    ?? ((row.ocxNativeCostUsd != nil && row.ocxNativeCostUsd!.isFinite && row.ocxNativeCostUsd! >= 0) ? row.ocxNativeCostUsd : nil)
                if let a = rowValidActual {
                    modelsActualSum += a
                    hasModelsActual = true
                }
            }
            modelsUnpricedSum = SaturatingMath.add(modelsUnpricedSum, max(0, row.unpricedTokens))
        }

        let effectiveDaySupp = reconciledModels.isEmpty ? max(0, day.supplementedCostUsd) : modelsSuppSum
        let dayHasValidNative = hasModelsNative || (dayNativeCost != nil && !anyModelHasValidNative)
        let baseDayNative = hasModelsNative ? modelsNativeSum : (dayNativeCost ?? 0)
        let reconciledDayEstimatedCost: Double? = (!dayHasValidNative && effectiveDaySupp == 0)
            ? nil
            : (baseDayNative + effectiveDaySupp)
        let reconciledDayActualSpend: Double? = reconciledDayEstimatedCost.flatMap { total in
            hasModelsActual ? min(total, modelsActualSum) : nil
        }
        let reconciledDayUnpriced: Int64 = day.hasInvalidCost
            ? max(modelsUnpricedSum, max(0, day.totalTokens))
            : (reconciledModels.isEmpty ? max(0, day.unpricedTokens) : modelsUnpricedSum)

        return UsageDayPoint(
            date: day.date,
            requests: day.requests,
            measuredRequests: day.measuredRequests,
            reportedRequests: day.reportedRequests,
            hasReportedRequests: day.hasReportedRequests,
            totalTokens: day.totalTokens,
            nonCachedTokens: day.nonCachedTokens,
            estimatedCostUsd: reconciledDayEstimatedCost,
            ocxNativeCostUsd: day.ocxNativeCostUsd,
            supplementedCostUsd: effectiveDaySupp,
            actualSpendUsd: reconciledDayActualSpend,
            hasInvalidCost: day.hasInvalidCost,
            unpricedTokens: reconciledDayUnpriced,
            models: reconciledModels
        )
    }

    static func rebuildOcxReport(
        from ocx: UsageReport, matchingDays: [UsageDayPoint], incomplete: Bool = false
    ) -> UsageReport {
        let reconciledDays = ocx.resolvingTableModels(in: matchingDays).map(reconcileDayForRebuild)
        var requests = 0
        var measuredRequests = 0
        var reportedRequests = 0
        var totalTokens: Int64 = 0
        var nativeCostSum = 0.0
        var hasNativeCost = false
        var supplementedCostSum = 0.0
        var actualSpendSum = 0.0
        var hasActualSpend = false
        var summaryHasInvalidCost = false
        var unpricedSum: Int64 = 0

        struct ModelKey: Hashable {
            let provider: ProviderID
            let model: String
            let resolvedModel: String?
        }
        struct ModelAccum {
            let key: ModelKey
            var requests: Int = 0
            var measuredRequests: Int = 0
            var tableFields = UsageTableFields.all
            var excludedRequests: Int = 0
            var inputTokens: Int64 = 0
            var outputTokens: Int64 = 0
            var cacheRead: Int64 = 0
            var cacheCreation: Int64 = 0
            var excludedCacheCreation: Int64 = 0
            var cacheObserved: Int64? = 0
            var totalTokens: Int64 = 0
            var nativeCost: Double?
            var supplementedCost: Double = 0
            var actualSpend: Double?
            var hasTokenBreakdown: Bool = true
            var hasInvalidCost: Bool = false
            var unpricedTokens: Int64 = 0
            var isUnclassified: Bool = false
        }
        struct ProviderAccum {
            let provider: ProviderID
            var requests: Int = 0
            var measuredRequests: Int = 0
            var tableFields = UsageTableFields.all
            var excludedRequests: Int = 0
            var inputTokens: Int64 = 0
            var outputTokens: Int64 = 0
            var cacheRead: Int64 = 0
            var cacheCreation: Int64 = 0
            var excludedCacheCreation: Int64 = 0
            var cacheObserved: Int64? = 0
            var totalTokens: Int64 = 0
            var nativeCost: Double?
            var supplementedCost: Double = 0
            var actualSpend: Double?
            var hasInvalidCost: Bool = false
            var unpricedTokens: Int64 = 0
        }

        var modelMap: [ModelKey: ModelAccum] = [:]
        var providerMap: [ProviderID: ProviderAccum] = [:]
        var allInput: Int64 = 0
        var allOutput: Int64 = 0
        var allCacheRead: Int64 = 0
        var allCacheCreation: Int64 = 0
        var allExcludedCacheCreation: Int64 = 0
        var totalObservedInput: Int64? = 0

        for day in reconciledDays {
            requests = SaturatingMath.addInt(requests, max(0, day.requests))
            measuredRequests = SaturatingMath.addInt(measuredRequests, max(0, day.measuredRequests))
            reportedRequests = SaturatingMath.addInt(reportedRequests, max(0, day.reportedRequests))
            totalTokens = SaturatingMath.add(totalTokens, max(0, day.totalTokens))

            supplementedCostSum += max(0, day.supplementedCostUsd)

            if day.hasInvalidCost {
                summaryHasInvalidCost = true
            }

            unpricedSum = SaturatingMath.add(unpricedSum, max(0, day.unpricedTokens))

            if day.models.isEmpty && day.totalTokens > 0 {
                totalObservedInput = nil
            }

            for row in day.models {
                let rowIn = max(Int64(0), row.inputTokens)
                let rowOut = max(Int64(0), row.outputTokens)
                let rowTotal = max(Int64(0), row.totalTokens)
                let normalizedRowInput = TokenCacheMath.inputIncludingCache(
                    input: rowIn, output: rowOut, total: rowTotal, cacheRead: row.cacheReadInputTokens,
                    cacheWrite: row.cacheCreationInputTokens, excludedCacheWrite: row.excludedCacheCreationTokens
                )

                allInput = SaturatingMath.add(allInput, normalizedRowInput)
                allOutput = SaturatingMath.add(allOutput, rowOut)
                allCacheRead = SaturatingMath.add(allCacheRead, max(0, row.cacheReadInputTokens))
                allCacheCreation = SaturatingMath.add(allCacheCreation, max(0, row.cacheCreationInputTokens))
                allExcludedCacheCreation = SaturatingMath.add(allExcludedCacheCreation, max(0, row.excludedCacheCreationTokens))

                if let rowObs = row.cacheObservedInputTokens, rowObs > 0 {
                    if let currentTotalObs = totalObservedInput {
                        totalObservedInput = SaturatingMath.add(currentTotalObs, rowObs)
                    }
                } else if rowTotal > 0 || normalizedRowInput > 0 {
                    totalObservedInput = nil
                }

                let rowValidNative: Double? = (!row.hasInvalidCost && row.ocxNativeCostUsd != nil && row.ocxNativeCostUsd!.isFinite && row.ocxNativeCostUsd! >= 0)
                    ? row.ocxNativeCostUsd
                    : nil
                let rowValidActual: Double? = (row.provider == .deepseek && !row.hasInvalidCost)
                    ? (row.actualSpendUsd.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil } ?? rowValidNative)
                    : nil

                let mKey = ModelKey(provider: row.provider, model: row.model, resolvedModel: row.resolvedModel)
                var mAcc = modelMap[mKey] ?? ModelAccum(key: mKey, isUnclassified: row.isUnclassified)
                mAcc.requests = SaturatingMath.addInt(mAcc.requests, max(0, row.requests))
                mAcc.measuredRequests = SaturatingMath.addInt(mAcc.measuredRequests, max(0, row.measuredRequests))
                mAcc.tableFields.formIntersection(row.tableFields)
                mAcc.excludedRequests = SaturatingMath.addInt(mAcc.excludedRequests, max(0, row.excludedRequests))
                mAcc.inputTokens = SaturatingMath.add(mAcc.inputTokens, normalizedRowInput)
                mAcc.outputTokens = SaturatingMath.add(mAcc.outputTokens, rowOut)
                mAcc.cacheRead = SaturatingMath.add(mAcc.cacheRead, max(0, row.cacheReadInputTokens))
                mAcc.cacheCreation = SaturatingMath.add(mAcc.cacheCreation, max(0, row.cacheCreationInputTokens))
                mAcc.excludedCacheCreation = SaturatingMath.add(mAcc.excludedCacheCreation, max(0, row.excludedCacheCreationTokens))
                mAcc.totalTokens = SaturatingMath.add(mAcc.totalTokens, rowTotal)
                if let rowObs = row.cacheObservedInputTokens, rowObs > 0 {
                    mAcc.cacheObserved = mAcc.cacheObserved.map { SaturatingMath.add($0, rowObs) }
                } else if rowTotal > 0 || normalizedRowInput > 0 {
                    mAcc.cacheObserved = nil
                }
                if let n = rowValidNative {
                    nativeCostSum += n
                    hasNativeCost = true
                    mAcc.nativeCost = (mAcc.nativeCost ?? 0) + n
                }
                mAcc.supplementedCost += max(0, row.supplementedCostUsd)
                if let a = rowValidActual {
                    actualSpendSum += a
                    hasActualSpend = true
                    mAcc.actualSpend = (mAcc.actualSpend ?? 0) + a
                }
                if !row.hasTokenBreakdown {
                    mAcc.hasTokenBreakdown = false
                }
                if row.hasInvalidCost {
                    summaryHasInvalidCost = true
                    mAcc.hasInvalidCost = true
                }
                mAcc.unpricedTokens = SaturatingMath.add(mAcc.unpricedTokens, max(0, row.unpricedTokens))
                modelMap[mKey] = mAcc

                var pAcc = providerMap[row.provider] ?? ProviderAccum(provider: row.provider)
                pAcc.requests = SaturatingMath.addInt(pAcc.requests, max(0, row.requests))
                pAcc.measuredRequests = SaturatingMath.addInt(pAcc.measuredRequests, max(0, row.measuredRequests))
                pAcc.tableFields.formIntersection(row.tableFields)
                pAcc.excludedRequests = SaturatingMath.addInt(pAcc.excludedRequests, max(0, row.excludedRequests))
                pAcc.inputTokens = SaturatingMath.add(pAcc.inputTokens, normalizedRowInput)
                pAcc.outputTokens = SaturatingMath.add(pAcc.outputTokens, rowOut)
                pAcc.cacheRead = SaturatingMath.add(pAcc.cacheRead, max(0, row.cacheReadInputTokens))
                pAcc.cacheCreation = SaturatingMath.add(pAcc.cacheCreation, max(0, row.cacheCreationInputTokens))
                pAcc.excludedCacheCreation = SaturatingMath.add(pAcc.excludedCacheCreation, max(0, row.excludedCacheCreationTokens))
                pAcc.totalTokens = SaturatingMath.add(pAcc.totalTokens, rowTotal)
                if let rowObs = row.cacheObservedInputTokens, rowObs > 0 {
                    pAcc.cacheObserved = pAcc.cacheObserved.map { SaturatingMath.add($0, rowObs) }
                } else if rowTotal > 0 || normalizedRowInput > 0 {
                    pAcc.cacheObserved = nil
                }
                if let n = rowValidNative {
                    pAcc.nativeCost = (pAcc.nativeCost ?? 0) + n
                }
                pAcc.supplementedCost += max(0, row.supplementedCostUsd)
                if let a = rowValidActual {
                    pAcc.actualSpend = (pAcc.actualSpend ?? 0) + a
                }
                if row.hasInvalidCost {
                    pAcc.hasInvalidCost = true
                }
                pAcc.unpricedTokens = SaturatingMath.add(pAcc.unpricedTokens, max(0, row.unpricedTokens))
                providerMap[row.provider] = pAcc
            }
        }

        let models: [UsageModelRow] = modelMap.values.map { m in
            let modelCost: Double? = (m.nativeCost == nil && m.supplementedCost == 0)
                ? nil
                : ((m.nativeCost ?? 0) + m.supplementedCost)
            let modelActual: Double? = (m.key.provider == .deepseek)
                ? modelCost.flatMap { total in m.actualSpend.map { min(total, $0) } }
                : nil
            return UsageModelRow(
                provider: m.key.provider,
                model: m.key.model,
                resolvedModel: m.key.resolvedModel,
                requests: m.requests,
                measuredRequests: m.measuredRequests,
                tableFields: m.tableFields,
                excludedRequests: m.excludedRequests,
                inputTokens: m.inputTokens,
                outputTokens: m.outputTokens,
                cacheReadInputTokens: m.cacheRead,
                cacheCreationInputTokens: m.cacheCreation,
                excludedCacheCreationTokens: m.excludedCacheCreation,
                cacheObservedInputTokens: (m.cacheObserved ?? 0) > 0 ? m.cacheObserved : nil,
                totalTokens: m.totalTokens,
                cacheHitRate: nil,
                estimatedCostUsd: modelCost,
                ocxNativeCostUsd: m.nativeCost,
                supplementedCostUsd: m.supplementedCost,
                actualSpendUsd: modelActual,
                hasTokenBreakdown: m.hasTokenBreakdown,
                hasInvalidCost: m.hasInvalidCost,
                unpricedTokens: m.unpricedTokens,
                shareRatio: totalTokens > 0 ? Double(m.totalTokens) / Double(totalTokens) : nil,
                isUnclassified: m.isUnclassified
            )
        }
        .sorted { ($0.totalTokens, $0.requests) > ($1.totalTokens, $1.requests) }

        let providers: [UsageProviderRow] = providerMap.values.map { p in
            let provCost: Double? = (p.nativeCost == nil && p.supplementedCost == 0)
                ? nil
                : ((p.nativeCost ?? 0) + p.supplementedCost)
            let provActual: Double? = (p.provider == .deepseek)
                ? provCost.flatMap { total in p.actualSpend.map { min(total, $0) } }
                : nil
            return UsageProviderRow(
                provider: p.provider,
                requests: p.requests,
                measuredRequests: p.measuredRequests,
                tableFields: p.tableFields,
                excludedRequests: p.excludedRequests,
                inputTokens: p.inputTokens,
                outputTokens: p.outputTokens,
                cacheReadInputTokens: p.cacheRead,
                cacheCreationInputTokens: p.cacheCreation,
                excludedCacheCreationTokens: p.excludedCacheCreation,
                cacheObservedInputTokens: (p.cacheObserved ?? 0) > 0 ? p.cacheObserved : nil,
                totalTokens: p.totalTokens,
                cacheHitRate: nil,
                shareRatio: totalTokens > 0 ? Double(p.totalTokens) / Double(totalTokens) : 0,
                estimatedCostUsd: provCost,
                ocxNativeCostUsd: p.nativeCost,
                supplementedCostUsd: p.supplementedCost,
                actualSpendUsd: provActual,
                hasInvalidCost: p.hasInvalidCost,
                unpricedTokens: p.unpricedTokens
            )
        }
        .sorted { ($0.totalTokens, $0.requests) > ($1.totalTokens, $1.requests) }

        let coverageRatio = requests > 0 ? Double(measuredRequests) / Double(requests) : 1.0
        let allDaysHaveReported = reconciledDays.allSatisfy { $0.measuredRequests == 0 || $0.hasReportedRequests }
        let hasReported = allDaysHaveReported || reconciledDays.contains { $0.hasReportedRequests && $0.reportedRequests > 0 }
        let hasEstimated = allDaysHaveReported
        let estimatedReqs = allDaysHaveReported
            ? SaturatingMath.clampedSubInt(measuredRequests, min(measuredRequests, reportedRequests))
            : 0
        let canInferZeroUnsupported = ocx.summary.hasUnsupportedRequests && ocx.summary.unsupportedRequests == 0
        let unreportedReqs = canInferZeroUnsupported ? SaturatingMath.clampedSubInt(requests, measuredRequests) : 0
        let summaryCost: Double? = (!hasNativeCost && supplementedCostSum == 0)
            ? nil
            : ((hasNativeCost ? nativeCostSum : 0) + supplementedCostSum)
        let summaryActual: Double? = summaryCost.flatMap { total in
            hasActualSpend ? min(total, actualSpendSum) : nil
        }
        let summary = UsageSummary(
            requests: requests,
            measuredRequests: measuredRequests,
            reportedRequests: reportedRequests,
            estimatedRequests: estimatedReqs,
            unreportedRequests: unreportedReqs,
            unsupportedRequests: 0,
            hasReportedRequests: hasReported,
            hasEstimatedRequests: hasEstimated,
            hasUnreportedRequests: canInferZeroUnsupported,
            hasUnsupportedRequests: canInferZeroUnsupported,
            excludedRequests: SaturatingMath.clampedSubInt(requests, measuredRequests),
            inputTokens: allInput,
            outputTokens: allOutput,
            cachedInputTokens: allCacheRead,
            cacheCreationInputTokens: allCacheCreation,
            excludedCacheCreationTokens: allExcludedCacheCreation,
            cacheObservedInputTokens: (totalObservedInput ?? 0) > 0 ? totalObservedInput : nil,
            reasoningOutputTokens: 0,
            totalTokens: totalTokens,
            coverageRatio: coverageRatio,
            estimatedCostUsd: summaryCost,
            ocxNativeCostUsd: hasNativeCost ? nativeCostSum : nil,
            supplementedCostUsd: supplementedCostSum,
            agyEstimatedCostUsd: nil,
            actualSpendUsd: summaryActual,
            hasInvalidCost: summaryHasInvalidCost,
            unpricedTokens: unpricedSum,
            throughputOutputTokens: 0,
            throughputDurationMs: 0,
            throughputTokensPerSec: nil,
            rawCacheHitRate: nil
        )

        return UsageReport(
            range: ocx.range,
            surface: ocx.surface,
            since: ocx.since,
            until: ocx.until,
            generatedAt: ocx.generatedAt,
            generatedLocalDay: ocx.generatedLocalDay,
            generatedTimeZoneIdentifier: ocx.generatedTimeZoneIdentifier,
            snapshotWindowStart: ocx.snapshotWindowStart,
            snapshotWindowEnd: ocx.snapshotWindowEnd,
            summary: summary,
            truncation: incomplete ? UsageTruncationFlags(
                historyTruncated: ocx.truncation.historyTruncated,
                entriesTruncated: ocx.truncation.entriesTruncated,
                entriesDropped: ocx.truncation.entriesDropped,
                usageIncomplete: true,
                usageIncompleteReason: ocx.truncation.usageIncompleteReason
            ) : ocx.truncation,
            days: reconciledDays,
            models: models,
            providers: providers,
            apps: [],
            accounts: [],
            participatingSources: [.ocx]
        )
    }

    static func allowedDayStrings(for range: UsageRange, now: Date, timeZone: TimeZone) -> Set<String> {
        guard let dayCount = range.dayCount else { return [] }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let startOfToday = calendar.startOfDay(for: now)
        var result: Set<String> = []
        result.reserveCapacity(dayCount)
        for offset in 0..<dayCount {
            if let date = calendar.date(byAdding: .day, value: -offset, to: startOfToday) {
                result.insert(TimestampNormalizer.dayString(from: date, timeZone: timeZone))
            }
        }
        return result
    }

    public struct DailyRequestFamilyBreakdown: Equatable, Sendable {
        public let valuesByFamily: [ModelFamily: Double]
        public let hasModelDiscrepancy: Bool

        public init(valuesByFamily: [ModelFamily: Double], hasModelDiscrepancy: Bool) {
            self.valuesByFamily = valuesByFamily
            self.hasModelDiscrepancy = hasModelDiscrepancy
        }
    }

    public struct MonthlyOcxNonCachedStat: Equatable, Sendable {
        public let monthKey: String
        public let nonCachedTokens: Int64
        public let totalDays: Int
        public let measuredDays: Int
        public let missingDetailDays: Int

        public init(
            monthKey: String,
            nonCachedTokens: Int64,
            totalDays: Int,
            measuredDays: Int,
            missingDetailDays: Int
        ) {
            self.monthKey = monthKey
            self.nonCachedTokens = nonCachedTokens
            self.totalDays = totalDays
            self.measuredDays = measuredDays
            self.missingDetailDays = missingDetailDays
        }
    }

    public static func dailyRequestsByFamily(for day: UsageDayPoint) -> DailyRequestFamilyBreakdown {
        let authoritativeTotal = Double(max(0, day.requests))
        guard authoritativeTotal > 0 else {
            return DailyRequestFamilyBreakdown(valuesByFamily: [:], hasModelDiscrepancy: false)
        }

        var familySums: [ModelFamily: Double] = [:]
        var modelTotal: Double = 0
        for row in day.models {
            let req = Double(max(0, row.requests))
            guard req > 0 else { continue }
            let family = ModelCanonicalizer.family(ofCanonicalID: ModelCanonicalizer.usageID(for: row))
            familySums[family, default: 0] += req
            modelTotal += req
        }

        if modelTotal <= 0 {
            return DailyRequestFamilyBreakdown(
                valuesByFamily: [.other: authoritativeTotal],
                hasModelDiscrepancy: !day.models.isEmpty
            )
        }

        if abs(modelTotal - authoritativeTotal) < 1e-9 {
            return DailyRequestFamilyBreakdown(valuesByFamily: familySums, hasModelDiscrepancy: false)
        }

        if modelTotal < authoritativeTotal {
            familySums[.other, default: 0] += (authoritativeTotal - modelTotal)
            return DailyRequestFamilyBreakdown(valuesByFamily: familySums, hasModelDiscrepancy: true)
        }

        let scale = authoritativeTotal / modelTotal
        var scaled: [ModelFamily: Double] = [:]
        let presentFamilies = ModelFamily.allCases.filter { (familySums[$0] ?? 0) > 0 }
        var runningSum: Double = 0
        for (idx, family) in presentFamilies.enumerated() {
            if idx == presentFamilies.count - 1 {
                scaled[family] = max(0, authoritativeTotal - runningSum)
            } else {
                let value = (familySums[family] ?? 0) * scale
                scaled[family] = value
                runningSum += value
            }
        }
        return DailyRequestFamilyBreakdown(valuesByFamily: scaled, hasModelDiscrepancy: true)
    }

    public static func monthlyOcxNonCachedStats(from days: [UsageDayPoint]) -> [String: MonthlyOcxNonCachedStat] {
        struct Accum {
            var tokens: Int64 = 0
            var totalDays: Int = 0
            var measuredDays: Int = 0
            var missingDetailDays: Int = 0
        }

        var byMonth: [String: Accum] = [:]
        for day in days {
            guard day.date.count >= 7 else { continue }
            let ym = String(day.date.prefix(7))
            var acc = byMonth[ym] ?? Accum()
            acc.totalDays += 1

            let dayTotal = max(Int64(0), day.totalTokens)
            let dayReqs = max(0, day.requests)
            let modelTokenSum = day.models.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.totalTokens)) }
            let hasUnobservedModel = day.models.contains { $0.nonCachedTotalTokens == nil }
            let isMissingDetail = (day.nonCachedTokens == nil)
                || (day.models.isEmpty && (dayReqs > 0 || dayTotal > 0))
                || (dayTotal > modelTokenSum)
                || hasUnobservedModel

            if isMissingDetail {
                acc.missingDetailDays += 1
            } else {
                acc.measuredDays += 1
            }

            if let nonCached = day.nonCachedTokens {
                acc.tokens = SaturatingMath.add(acc.tokens, max(0, nonCached))
            }
            byMonth[ym] = acc
        }

        return byMonth.mapValues { acc in
            MonthlyOcxNonCachedStat(
                monthKey: "",
                nonCachedTokens: acc.tokens,
                totalDays: acc.totalDays,
                measuredDays: acc.measuredDays,
                missingDetailDays: acc.missingDetailDays
            )
        }.map { key, val in
            (key, MonthlyOcxNonCachedStat(
                monthKey: key,
                nonCachedTokens: val.nonCachedTokens,
                totalDays: val.totalDays,
                measuredDays: val.measuredDays,
                missingDetailDays: val.missingDetailDays
            ))
        }.reduce(into: [:]) { $0[$1.0] = $1.1 }
    }
}

extension UsageReport {
    var rankedTableModels: [UsageModelRow] {
        guard models.contains(where: { $0.resolvedModel != nil }) else { return models }
        var ranked = OcxRouteResolution.ranking(in: self)
        let indices = Dictionary(grouping: ranked.indices) { OcxRoute(ranked[$0]) }
        for original in models where original.resolvedModel != nil {
            guard let matches = indices[OcxRoute(original)], matches.count == 1,
                  let index = matches.first, ranked[index].resolvedModel == nil else { continue }
            ranked[index].tableFields = original.tableFields
        }
        return ranked
    }

    fileprivate func resolvingTableModels(in days: [UsageDayPoint]) -> [UsageDayPoint] {
        guard models.contains(where: { $0.resolvedModel != nil }) else { return days }
        let resolved = OcxRouteResolution.resolving(days, in: self)
        return zip(days, resolved).map { original, day in
            var rows = day.models
            var changed = false
            for index in rows.indices where rows[index].resolvedModel != original.models[index].resolvedModel {
                rows[index].tableFields = original.models[index].tableFields
                changed = true
            }
            return changed ? day.replacingModels(rows) : day
        }
    }

    public var mergedModels: [MergedModelUsage] { UsageMerger.mergeModels(models) }
    public var mergedProviders: [MergedProviderUsage] { UsageMerger.mergeProviders(providers) }
}

extension UsageDayPoint {
    public var mergedModels: [MergedModelUsage] { UsageMerger.mergeModels(models) }
    public var tokensByFamily: [ModelFamily: Int64] { UsageMerger.tokensByFamily(models) }
}
