import Foundation
import QuotaShared

public enum OverviewSourceFilter: String, CaseIterable, Codable, Sendable, Identifiable {
    case all
    case ocx
    case codex
    case claude
    case agy
    case splash
    case claudeDesktop
    case openCode
    case pi
    case vscode
    case ccSwitch

    public var id: String { rawValue }

    public var localizedTitle: LocalizedStringResource {
        sourceKind?.localizedDisplayName ?? CoreL10n.resource("overview.filter.all", defaultValue: "All Sources")
    }

    public func displayTitle(locale: Locale) -> String {
        sourceKind?.displayName(locale: locale) ?? CoreL10n.string("overview.filter.all", locale: locale)
    }
    public var displayTitle: String {
        displayTitle(locale: .current)
    }

    public var includesSplash: Bool { self == .all || self == .splash }
    public var includesOcx: Bool { self == .all || self == .ocx }
    public var includesCodex: Bool { self == .all || self == .codex }
    public var includesClaude: Bool { self == .all || self == .claude }
    public var includesAgy: Bool { self == .all || self == .agy }

    public var sourceKind: DataSourceKind? {
        DataSourceKind(rawValue: rawValue)
    }
}

public struct OverviewSummary: Equatable, Codable, Sendable {
    public let requests: Int
    public let measuredRequests: Int
    public let excludedRequests: Int
    public let activeDays: Int
    private let activityOnlyDays: Int?
    public var meteredDays: Int { activeDays - (activityOnlyDays ?? 0) }
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let totalTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let coverageRatio: Double
    public let cacheObservedInputTokens: Int64?
    public let cacheHitRate: Double?
    public let estimatedCostUsd: Double?
    public let ocxNativeCostUsd: Double?
    public let supplementedCostUsd: Double
    public let codexEstimatedCostUsd: Double?
    public let claudeEstimatedCostUsd: Double?
    public let agyEstimatedCostUsd: Double?
    public let actualSpendUsd: Double?
    public let unpricedTokens: Int64
    public let timedOutputTokens: Int64
    public let timedDurationMs: Int64
    public let throughputTokensPerSec: Double?

    public init(
        requests: Int,
        measuredRequests: Int,
        excludedRequests: Int,
        activeDays: Int,
        activityOnlyDays: Int = 0,
        inputTokens: Int64,
        outputTokens: Int64,
        totalTokens: Int64,
        cacheReadTokens: Int64,
        cacheWriteTokens: Int64,
        coverageRatio: Double,
        cacheObservedInputTokens: Int64? = nil,
        cacheHitRate: Double? = nil,
        estimatedCostUsd: Double?,
        ocxNativeCostUsd: Double?,
        supplementedCostUsd: Double,
        codexEstimatedCostUsd: Double? = nil,
        claudeEstimatedCostUsd: Double? = nil,
        agyEstimatedCostUsd: Double?,
        actualSpendUsd: Double?,
        unpricedTokens: Int64,
        timedOutputTokens: Int64,
        timedDurationMs: Int64,
        throughputTokensPerSec: Double?
    ) {
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.excludedRequests = excludedRequests
        self.activeDays = activeDays
        self.activityOnlyDays = activityOnlyDays > 0 ? min(max(0, activeDays), activityOnlyDays) : nil
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.coverageRatio = coverageRatio
        self.cacheObservedInputTokens = cacheObservedInputTokens
        self.cacheHitRate = cacheHitRate
        self.estimatedCostUsd = estimatedCostUsd
        self.ocxNativeCostUsd = ocxNativeCostUsd
        self.supplementedCostUsd = supplementedCostUsd
        self.codexEstimatedCostUsd = codexEstimatedCostUsd
        self.claudeEstimatedCostUsd = claudeEstimatedCostUsd
        self.agyEstimatedCostUsd = agyEstimatedCostUsd
        self.actualSpendUsd = actualSpendUsd
        self.unpricedTokens = unpricedTokens
        self.timedOutputTokens = timedOutputTokens
        self.timedDurationMs = timedDurationMs
        self.throughputTokensPerSec = throughputTokensPerSec
    }

    private enum CodingKeys: String, CodingKey {
        case requests
        case measuredRequests
        case excludedRequests
        case activeDays
        case activityOnlyDays
        case inputTokens
        case outputTokens
        case totalTokens
        case cacheReadTokens
        case cacheWriteTokens
        case coverageRatio
        case cacheObservedInputTokens
        case cacheHitRate
        case estimatedCostUsd
        case ocxNativeCostUsd
        case supplementedCostUsd
        case codexEstimatedCostUsd
        case claudeEstimatedCostUsd
        case agyEstimatedCostUsd
        case actualSpendUsd
        case unpricedTokens
        case timedOutputTokens
        case timedDurationMs
        case throughputTokensPerSec
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            requests: try c.decode(Int.self, forKey: .requests),
            measuredRequests: try c.decode(Int.self, forKey: .measuredRequests),
            excludedRequests: try c.decode(Int.self, forKey: .excludedRequests),
            activeDays: try c.decode(Int.self, forKey: .activeDays),
            activityOnlyDays: try c.decodeIfPresent(Int.self, forKey: .activityOnlyDays) ?? 0,
            inputTokens: try c.decode(Int64.self, forKey: .inputTokens),
            outputTokens: try c.decode(Int64.self, forKey: .outputTokens),
            totalTokens: try c.decode(Int64.self, forKey: .totalTokens),
            cacheReadTokens: try c.decode(Int64.self, forKey: .cacheReadTokens),
            cacheWriteTokens: try c.decode(Int64.self, forKey: .cacheWriteTokens),
            coverageRatio: try c.decode(Double.self, forKey: .coverageRatio),
            cacheObservedInputTokens: try c.decodeIfPresent(Int64.self, forKey: .cacheObservedInputTokens),
            cacheHitRate: try c.decodeIfPresent(Double.self, forKey: .cacheHitRate),
            estimatedCostUsd: try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd),
            ocxNativeCostUsd: try c.decodeIfPresent(Double.self, forKey: .ocxNativeCostUsd),
            supplementedCostUsd: try c.decode(Double.self, forKey: .supplementedCostUsd),
            codexEstimatedCostUsd: try c.decodeIfPresent(Double.self, forKey: .codexEstimatedCostUsd),
            claudeEstimatedCostUsd: try c.decodeIfPresent(Double.self, forKey: .claudeEstimatedCostUsd),
            agyEstimatedCostUsd: try c.decodeIfPresent(Double.self, forKey: .agyEstimatedCostUsd),
            actualSpendUsd: try c.decodeIfPresent(Double.self, forKey: .actualSpendUsd),
            unpricedTokens: try c.decode(Int64.self, forKey: .unpricedTokens),
            timedOutputTokens: try c.decode(Int64.self, forKey: .timedOutputTokens),
            timedDurationMs: try c.decode(Int64.self, forKey: .timedDurationMs),
            throughputTokensPerSec: try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec)
        )
    }
}

public struct OverviewCoverageBreakdown: Equatable, Codable, Sendable {
    public let reportedRequests: Int
    public let estimatedRequests: Int
    public let unreportedRequests: Int
    public let unsupportedRequests: Int
    public let codexMeasuredRequests: Int
    public let agyMeasuredSteps: Int
    public let unclassifiedRequests: Int
    public let totalRequests: Int
    public let hasReportedRequests: Bool
    public let hasEstimatedRequests: Bool
    public let hasUnreportedRequests: Bool
    public let hasUnsupportedRequests: Bool

    public init(
        reportedRequests: Int,
        estimatedRequests: Int,
        unreportedRequests: Int,
        unsupportedRequests: Int,
        codexMeasuredRequests: Int = 0,
        agyMeasuredSteps: Int,
        unclassifiedRequests: Int = 0,
        totalRequests: Int? = nil,
        hasReportedRequests: Bool = true,
        hasEstimatedRequests: Bool = true,
        hasUnreportedRequests: Bool = true,
        hasUnsupportedRequests: Bool = true
    ) {
        let reported = hasReportedRequests ? max(0, reportedRequests) : 0
        let estimated = hasEstimatedRequests ? max(0, estimatedRequests) : 0
        let unreported = hasUnreportedRequests ? max(0, unreportedRequests) : 0
        let unsupported = hasUnsupportedRequests ? max(0, unsupportedRequests) : 0
        let codex = max(0, codexMeasuredRequests)
        let agy = max(0, agyMeasuredSteps)
        let unclassified = max(0, unclassifiedRequests)
        let knownOcx = SaturatingMath.addInt(
            SaturatingMath.addInt(reported, estimated),
            SaturatingMath.addInt(unreported, unsupported)
        )
        let knownTotal = SaturatingMath.addInt(knownOcx, SaturatingMath.addInt(codex, agy))
        let minTotal = SaturatingMath.addInt(knownTotal, unclassified)

        self.reportedRequests = reported
        self.estimatedRequests = estimated
        self.unreportedRequests = unreported
        self.unsupportedRequests = unsupported
        self.codexMeasuredRequests = codex
        self.agyMeasuredSteps = agy
        self.unclassifiedRequests = unclassified
        self.totalRequests = max(minTotal, totalRequests ?? minTotal)
        self.hasReportedRequests = hasReportedRequests
        self.hasEstimatedRequests = hasEstimatedRequests
        self.hasUnreportedRequests = hasUnreportedRequests
        self.hasUnsupportedRequests = hasUnsupportedRequests
    }

    private enum CodingKeys: String, CodingKey {
        case reportedRequests
        case estimatedRequests
        case unreportedRequests
        case unsupportedRequests
        case codexMeasuredRequests
        case agyMeasuredSteps
        case unclassifiedRequests
        case totalRequests
        case hasReportedRequests
        case hasEstimatedRequests
        case hasUnreportedRequests
        case hasUnsupportedRequests
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let reported = max(0, try c.decodeIfPresent(Int.self, forKey: .reportedRequests) ?? 0)
        let estimated = max(0, try c.decodeIfPresent(Int.self, forKey: .estimatedRequests) ?? 0)
        let unreported = max(0, try c.decodeIfPresent(Int.self, forKey: .unreportedRequests) ?? 0)
        let unsupported = max(0, try c.decodeIfPresent(Int.self, forKey: .unsupportedRequests) ?? 0)
        let codex = max(0, try c.decodeIfPresent(Int.self, forKey: .codexMeasuredRequests) ?? 0)
        let agy = max(0, try c.decodeIfPresent(Int.self, forKey: .agyMeasuredSteps) ?? 0)
        let explicitTotal = try c.decodeIfPresent(Int.self, forKey: .totalRequests)
        let explicitUnclassified = try c.decodeIfPresent(Int.self, forKey: .unclassifiedRequests)
        let explicitHasReported = try c.decodeIfPresent(Bool.self, forKey: .hasReportedRequests)
        let explicitHasEstimated = try c.decodeIfPresent(Bool.self, forKey: .hasEstimatedRequests)
        let explicitHasUnreported = try c.decodeIfPresent(Bool.self, forKey: .hasUnreportedRequests)
        let explicitHasUnsupported = try c.decodeIfPresent(Bool.self, forKey: .hasUnsupportedRequests)
        let knownOcx = SaturatingMath.addInt(
            SaturatingMath.addInt(reported, estimated),
            SaturatingMath.addInt(unreported, unsupported)
        )
        let knownTotal = SaturatingMath.addInt(knownOcx, SaturatingMath.addInt(codex, agy))
        let total = max(knownTotal, explicitTotal ?? knownTotal)
        let unclassified = max(0, explicitUnclassified ?? SaturatingMath.clampedSubInt(total, knownTotal))

        self.reportedRequests = reported
        self.estimatedRequests = estimated
        self.unreportedRequests = unreported
        self.unsupportedRequests = unsupported
        self.codexMeasuredRequests = codex
        self.agyMeasuredSteps = agy
        self.unclassifiedRequests = unclassified
        self.totalRequests = max(SaturatingMath.addInt(knownTotal, unclassified), total)
        self.hasReportedRequests = explicitHasReported ?? (reported > 0)
        self.hasEstimatedRequests = explicitHasEstimated ?? (estimated > 0)
        self.hasUnreportedRequests = explicitHasUnreported ?? (unreported > 0)
        self.hasUnsupportedRequests = explicitHasUnsupported ?? (unsupported > 0)
    }

    public var reportedRequestsOrNil: Int? { hasReportedRequests ? reportedRequests : nil }
    public var estimatedRequestsOrNil: Int? { hasEstimatedRequests ? estimatedRequests : nil }
    public var unreportedRequestsOrNil: Int? { hasUnreportedRequests ? unreportedRequests : nil }
    public var unsupportedRequestsOrNil: Int? { hasUnsupportedRequests ? unsupportedRequests : nil }
    public var hasMissingCategories: Bool {
        !hasReportedRequests || !hasEstimatedRequests || !hasUnreportedRequests || !hasUnsupportedRequests
    }
}

public struct OverviewDayPoint: Identifiable, Equatable, Codable, Sendable {
    public var id: String { date }
    public let date: String
    public let requests: Int
    public let measuredRequests: Int
    public let totalTokens: Int64
    public let estimatedCostUsd: Double?
    public let tokensByFamily: [ModelFamily: Int64]

    public init(
        date: String,
        requests: Int,
        measuredRequests: Int,
        totalTokens: Int64,
        estimatedCostUsd: Double?,
        tokensByFamily: [ModelFamily: Int64]
    ) {
        self.date = date
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.totalTokens = totalTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.tokensByFamily = tokensByFamily
    }
}

public struct OverviewBreakdownSource: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let providerKey: String
    public let rawProviderKey: String?
    public let displayName: String
    public let canonicalModel: String
    public let requests: Int
    public let measuredRequests: Int
    public let excludedRequests: Int
    public let totalTokens: Int64
    public let tokenSplit: UsageTokenSplit?
    public let tableFields: UsageTableFields
    public let totalCacheReadTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let cacheObservedInputTokens: Int64?
    public let shareRatio: Double
    public let estimatedCostUsd: Double?
    public let supplementedCostUsd: Double
    public let actualSpendUsd: Double?
    public let unpricedTokens: Int64
    public let throughputTokensPerSec: Double?
    public let isFree: Bool

    public init(
        id: String,
        providerKey: String,
        rawProviderKey: String? = nil,
        displayName: String,
        canonicalModel: String,
        requests: Int,
        measuredRequests: Int,
        excludedRequests: Int,
        totalTokens: Int64,
        tokenSplit: UsageTokenSplit? = nil,
        tableFields: UsageTableFields? = nil,
        totalCacheReadTokens: Int64? = nil,
        cacheReadTokens: Int64 = 0,
        cacheWriteTokens: Int64 = 0,
        cacheObservedInputTokens: Int64? = nil,
        shareRatio: Double,
        estimatedCostUsd: Double?,
        supplementedCostUsd: Double,
        actualSpendUsd: Double?,
        unpricedTokens: Int64,
        throughputTokensPerSec: Double?,
        isFree: Bool
    ) {
        self.id = id
        self.providerKey = providerKey
        self.rawProviderKey = rawProviderKey
        self.displayName = displayName
        self.canonicalModel = canonicalModel
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.excludedRequests = excludedRequests
        self.totalTokens = totalTokens
        self.tokenSplit = tokenSplit
        self.tableFields = tableFields ?? .legacy(
            requests: requests, metered: measuredRequests, total: totalTokens,
            read: totalCacheReadTokens ?? cacheReadTokens, write: cacheWriteTokens
        )
        self.totalCacheReadTokens = totalCacheReadTokens ?? cacheReadTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.cacheObservedInputTokens = cacheObservedInputTokens
        self.shareRatio = shareRatio
        self.estimatedCostUsd = estimatedCostUsd
        self.supplementedCostUsd = supplementedCostUsd
        self.actualSpendUsd = actualSpendUsd
        self.unpricedTokens = unpricedTokens
        self.throughputTokensPerSec = throughputTokensPerSec
        self.isFree = isFree
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case providerKey
        case rawProviderKey
        case displayName
        case canonicalModel
        case requests
        case measuredRequests
        case excludedRequests
        case totalTokens
        case tokenSplit
        case tableFields
        case totalCacheReadTokens
        case cacheReadTokens
        case cacheWriteTokens
        case cacheObservedInputTokens
        case shareRatio
        case estimatedCostUsd
        case supplementedCostUsd
        case actualSpendUsd
        case unpricedTokens
        case throughputTokensPerSec
        case isFree
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            providerKey: try c.decode(String.self, forKey: .providerKey),
            rawProviderKey: try c.decodeIfPresent(String.self, forKey: .rawProviderKey),
            displayName: try c.decode(String.self, forKey: .displayName),
            canonicalModel: try c.decode(String.self, forKey: .canonicalModel),
            requests: try c.decode(Int.self, forKey: .requests),
            measuredRequests: try c.decode(Int.self, forKey: .measuredRequests),
            excludedRequests: try c.decode(Int.self, forKey: .excludedRequests),
            totalTokens: try c.decode(Int64.self, forKey: .totalTokens),
            tokenSplit: try c.decodeIfPresent(UsageTokenSplit.self, forKey: .tokenSplit),
            tableFields: try c.decodeIfPresent(UsageTableFields.self, forKey: .tableFields),
            totalCacheReadTokens: try c.decodeIfPresent(Int64.self, forKey: .totalCacheReadTokens),
            cacheReadTokens: try c.decodeIfPresent(Int64.self, forKey: .cacheReadTokens) ?? 0,
            cacheWriteTokens: try c.decodeIfPresent(Int64.self, forKey: .cacheWriteTokens) ?? 0,
            cacheObservedInputTokens: try c.decodeIfPresent(Int64.self, forKey: .cacheObservedInputTokens),
            shareRatio: try c.decode(Double.self, forKey: .shareRatio),
            estimatedCostUsd: try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd),
            supplementedCostUsd: try c.decode(Double.self, forKey: .supplementedCostUsd),
            actualSpendUsd: try c.decodeIfPresent(Double.self, forKey: .actualSpendUsd),
            unpricedTokens: try c.decode(Int64.self, forKey: .unpricedTokens),
            throughputTokensPerSec: try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec),
            isFree: try c.decode(Bool.self, forKey: .isFree)
        )
    }

    public func localizedCanonicalModel(locale: Locale = .current) -> String {
        if canonicalModel == ModelCanonicalizer.unclassifiedID {
            return CoreL10n.string("common.unclassified", locale: locale)
        }
        return canonicalModel
    }

    public func localizedProviderTitle(locale: Locale = .current) -> String {
        if let rawProviderKey {
            return TextSanitizer.sanitize(ModelCanonicalizer.providerDisplayName(forKey: rawProviderKey, locale: locale))
        }
        let suffix = " · \(canonicalModel)"
        if displayName.hasSuffix(suffix) {
            return TextSanitizer.sanitize(String(displayName.dropLast(suffix.count)))
        }
        return TextSanitizer.sanitize(ModelCanonicalizer.providerDisplayName(forKey: providerKey, locale: locale))
    }

    public func localizedDisplayName(locale: Locale = .current) -> String {
        "\(localizedProviderTitle(locale: locale)) · \(localizedCanonicalModel(locale: locale))"
    }

    public var cacheHitRate: Double? {
        TokenCacheMath.cacheHitRate(
            cacheReadTokens: cacheReadTokens,
            cacheObservedInputTokens: cacheObservedInputTokens
        )
    }
}

public struct OverviewBreakdownRow: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let key: String
    public let displayName: String
    public let subtitle: String?
    public let rawProviderKeys: [String]?
    public let family: ModelFamily?
    public let logoKey: String?
    public let isAmbiguous: Bool
    public let isUnclassified: Bool
    public let isFree: Bool
    public let shareRatio: Double
    public let totalTokens: Int64
    public let tokenSplit: UsageTokenSplit?
    public let tableFields: UsageTableFields
    public let totalCacheReadTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let cacheObservedInputTokens: Int64?
    public let estimatedCostUsd: Double?
    public let supplementedCostUsd: Double
    public let actualSpendUsd: Double?
    public let unpricedTokens: Int64
    public let excludedRequests: Int
    public let requests: Int
    public let measuredRequests: Int
    public let throughputTokensPerSec: Double?
    public let sources: [OverviewBreakdownSource]

    public init(
        id: String,
        key: String,
        displayName: String,
        subtitle: String? = nil,
        rawProviderKeys: [String]? = nil,
        family: ModelFamily? = nil,
        logoKey: String? = nil,
        isAmbiguous: Bool = false,
        isUnclassified: Bool = false,
        isFree: Bool = false,
        shareRatio: Double,
        totalTokens: Int64,
        tokenSplit: UsageTokenSplit? = nil,
        tableFields: UsageTableFields? = nil,
        totalCacheReadTokens: Int64? = nil,
        cacheReadTokens: Int64 = 0,
        cacheWriteTokens: Int64 = 0,
        cacheObservedInputTokens: Int64? = nil,
        estimatedCostUsd: Double?,
        supplementedCostUsd: Double = 0,
        actualSpendUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        excludedRequests: Int,
        requests: Int,
        measuredRequests: Int,
        throughputTokensPerSec: Double? = nil,
        sources: [OverviewBreakdownSource] = []
    ) {
        self.id = id
        self.key = key
        self.displayName = displayName
        self.subtitle = subtitle
        self.rawProviderKeys = rawProviderKeys
        self.family = family
        self.logoKey = logoKey
        self.isAmbiguous = isAmbiguous
        self.isUnclassified = isUnclassified
        self.isFree = isFree
        self.shareRatio = shareRatio
        self.totalTokens = totalTokens
        self.tokenSplit = tokenSplit
        let reads = totalCacheReadTokens ?? (sources.isEmpty ? cacheReadTokens : sources.reduce(Int64.zero) {
            SaturatingMath.add($0, $1.totalCacheReadTokens)
        })
        self.tableFields = tableFields ?? .legacy(
            requests: requests, metered: measuredRequests, total: totalTokens, read: reads, write: cacheWriteTokens
        )
        self.totalCacheReadTokens = reads
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.cacheObservedInputTokens = cacheObservedInputTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.supplementedCostUsd = supplementedCostUsd
        self.actualSpendUsd = actualSpendUsd
        self.unpricedTokens = unpricedTokens
        self.excludedRequests = excludedRequests
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.throughputTokensPerSec = throughputTokensPerSec
        self.sources = sources
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case key
        case displayName
        case subtitle
        case rawProviderKeys
        case family
        case logoKey
        case isAmbiguous
        case isUnclassified
        case isFree
        case shareRatio
        case totalTokens
        case tokenSplit
        case tableFields
        case totalCacheReadTokens
        case cacheReadTokens
        case cacheWriteTokens
        case cacheObservedInputTokens
        case estimatedCostUsd
        case supplementedCostUsd
        case actualSpendUsd
        case unpricedTokens
        case excludedRequests
        case requests
        case measuredRequests
        case throughputTokensPerSec
        case sources
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let key = try c.decode(String.self, forKey: .key)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            key: key,
            displayName: try c.decode(String.self, forKey: .displayName),
            subtitle: try c.decodeIfPresent(String.self, forKey: .subtitle),
            rawProviderKeys: try c.decodeIfPresent([String].self, forKey: .rawProviderKeys),
            family: try c.decodeIfPresent(ModelFamily.self, forKey: .family),
            logoKey: try c.decodeIfPresent(String.self, forKey: .logoKey),
            isAmbiguous: try c.decode(Bool.self, forKey: .isAmbiguous),
            isUnclassified: try c.decodeIfPresent(Bool.self, forKey: .isUnclassified) ?? (key == ModelCanonicalizer.unclassifiedID),
            isFree: try c.decode(Bool.self, forKey: .isFree),
            shareRatio: try c.decode(Double.self, forKey: .shareRatio),
            totalTokens: try c.decode(Int64.self, forKey: .totalTokens),
            tokenSplit: try c.decodeIfPresent(UsageTokenSplit.self, forKey: .tokenSplit),
            tableFields: try c.decodeIfPresent(UsageTableFields.self, forKey: .tableFields),
            totalCacheReadTokens: try c.decodeIfPresent(Int64.self, forKey: .totalCacheReadTokens),
            cacheReadTokens: try c.decodeIfPresent(Int64.self, forKey: .cacheReadTokens) ?? 0,
            cacheWriteTokens: try c.decodeIfPresent(Int64.self, forKey: .cacheWriteTokens) ?? 0,
            cacheObservedInputTokens: try c.decodeIfPresent(Int64.self, forKey: .cacheObservedInputTokens),
            estimatedCostUsd: try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd),
            supplementedCostUsd: try c.decode(Double.self, forKey: .supplementedCostUsd),
            actualSpendUsd: try c.decodeIfPresent(Double.self, forKey: .actualSpendUsd),
            unpricedTokens: try c.decode(Int64.self, forKey: .unpricedTokens),
            excludedRequests: try c.decode(Int.self, forKey: .excludedRequests),
            requests: try c.decode(Int.self, forKey: .requests),
            measuredRequests: try c.decode(Int.self, forKey: .measuredRequests),
            throughputTokensPerSec: try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec),
            sources: try c.decodeIfPresent([OverviewBreakdownSource].self, forKey: .sources) ?? []
        )
    }

    public func localizedDisplayName(locale: Locale = .current) -> String {
        if id.hasPrefix("provider:") {
            return TextSanitizer.sanitize(ModelCanonicalizer.providerDisplayName(forKey: key, locale: locale))
        }
        if key == "codex-native" {
            return DataSourceKind.codex.displayName(locale: locale)
        }
        if id.hasPrefix("app:") && (key == "unknown" || key.isEmpty) {
            return CoreL10n.string("common.unknown", locale: locale)
        }
        if isUnclassified || key == ModelCanonicalizer.unclassifiedID || displayName == ModelCanonicalizer.unclassifiedID {
            return CoreL10n.string("common.unclassified", locale: locale)
        }
        return displayName
    }

    public func localizedSubtitle(locale: Locale = .current) -> String? {
        if let rawProviderKeys, !rawProviderKeys.isEmpty {
            let detail = TextSanitizer.sanitize(
                rawProviderKeys.map { ModelCanonicalizer.providerDisplayName(forKey: $0, locale: locale) }.joined(separator: " + ")
            )
            let name = localizedDisplayName(locale: locale)
            return detail != name ? detail : nil
        }
        return subtitle
    }

    public var cacheHitRate: Double? {
        TokenCacheMath.cacheHitRate(
            cacheReadTokens: cacheReadTokens,
            cacheObservedInputTokens: cacheObservedInputTokens
        )
    }
}

public struct OverviewReport: Equatable, Codable, Sendable {
    public let range: UsageRange
    public let sourceFilter: OverviewSourceFilter
    public let summary: OverviewSummary
    public let coverageBreakdown: OverviewCoverageBreakdown
    public let days: [OverviewDayPoint]
    public let models: [OverviewBreakdownRow]
    public let providers: [OverviewBreakdownRow]
    public let accounts: [OverviewBreakdownRow]
    public let apps: [OverviewBreakdownRow]
    public let hasLowCoverage: Bool
    public let mayBeTruncated: Bool
    public let participatingSources: [DataSourceKind]
    public let sourceTotals: [SourceUsageTotal]?
    public let codexCutoffDate: Date?

    public var familyUsage: [FamilyUsage] {
        FamilyUsage.totals(
            models: models.map { ($0.family ?? .other, $0.totalTokens) },
            totalTokens: summary.totalTokens, daily: days.map(\.tokensByFamily)
        )
    }

    public var hasUsage: Bool { !participatingSources.isEmpty || summary.requests > 0 || summary.totalTokens > 0 }

    public init(
        range: UsageRange,
        sourceFilter: OverviewSourceFilter,
        summary: OverviewSummary,
        coverageBreakdown: OverviewCoverageBreakdown,
        days: [OverviewDayPoint],
        models: [OverviewBreakdownRow],
        providers: [OverviewBreakdownRow],
        accounts: [OverviewBreakdownRow],
        apps: [OverviewBreakdownRow],
        hasLowCoverage: Bool,
        mayBeTruncated: Bool,
        participatingSources: [DataSourceKind],
        sourceTotals: [SourceUsageTotal]? = nil,
        codexCutoffDate: Date? = nil
    ) {
        self.range = range
        self.sourceFilter = sourceFilter
        self.summary = summary
        self.coverageBreakdown = coverageBreakdown
        self.days = days
        self.models = models
        self.providers = providers
        self.accounts = accounts
        self.apps = apps
        self.hasLowCoverage = hasLowCoverage
        self.mayBeTruncated = mayBeTruncated
        self.participatingSources = participatingSources
        self.sourceTotals = sourceTotals
        self.codexCutoffDate = codexCutoffDate
    }

    public static func resolveCodexCutoff(
        ocxAll: UsageReport?,
        fallbackWindowStart: Date?,
        fallbackCutoff: Date?,
        timeZone: TimeZone
    ) -> Date? {
        if let ocxAll {
            return CodexHistoryReader.resolveCutoffDate(
                ocxAll: ocxAll,
                fallbackWindowStart: fallbackWindowStart,
                fallbackTimeZone: timeZone
            )
        }
        return fallbackCutoff
    }

    public static func build(
        ocx: UsageReport?,
        codex: CodexRolloutHistorySummary? = nil,
        claude: ClaudeArchiveSummary? = nil,
        agy: AgyTokenHistorySummary?,
        range: UsageRange,
        sourceFilter: OverviewSourceFilter = .all,
        now: Date = Date(),
        timeZone: TimeZone = .current,
        ocxFallbackWindowStart: Date? = nil,
        ocxAllReport: UsageReport? = nil,
        fallbackCodexCutoff: Date? = nil,
        localHistory: LocalModelHistory? = nil,
        clientHistory: ClientUsageHistory? = nil
    ) -> OverviewReport {
        let includeOcx = sourceFilter.includesOcx
        let includeCodex = sourceFilter.includesCodex
        let includeClaude = sourceFilter.includesClaude
        let includeAgy = sourceFilter.includesAgy
        let allowedDates: Set<String> = (range == .all) ? [] : UsageMerger.allowedDayStrings(for: range, now: now, timeZone: timeZone)

        let resolvedOcx: UsageReport? = includeOcx
            ? resolveOcxReport(ocx, range: range, allowedDates: allowedDates, now: now, timeZone: timeZone)
            : nil
        let activeOcxAll: UsageReport? = (ocx?.range == .all) ? ocx : ocxAllReport
        let resolvedCutoff = resolveCodexCutoff(
            ocxAll: activeOcxAll,
            fallbackWindowStart: ocxFallbackWindowStart,
            fallbackCutoff: fallbackCodexCutoff,
            timeZone: timeZone
        )
        let reportedCutoff: Date?
        if resolvedCutoff != nil || activeOcxAll != nil || fallbackCodexCutoff != nil || codex?.events != nil {
            reportedCutoff = resolvedCutoff
        } else {
            reportedCutoff = codex?.cutoffDate
        }
        let resolvedCodex: CodexRolloutHistorySummary? = includeCodex ? codex : nil
        let codexAgg = resolvedCodex != nil
            ? aggregateCodex(
                resolvedCodex,
                cutoffDate: resolvedCutoff,
                range: range,
                allowedDates: allowedDates,
                timeZone: timeZone
            )
            : CodexAggregate()
        let needsOverlapDeduplication = includeOcx
            && includeCodex
            && resolvedCutoff == nil
            && resolvedCodex != nil
        let effectiveOcx: UsageReport?
        if needsOverlapDeduplication, let ocxCandidate = resolvedOcx {
            let codexActiveDates = Set(
                codexAgg.matchingDays
                    .filter {
                        $0.requests > 0
                            || $0.nonCachedInputTokens > 0
                            || $0.outputTokens > 0
                            || $0.cacheReadTokens > 0
                            || $0.cacheWriteTokens > 0
                    }
                    .map(\.date)
            )
            if ocxCandidate.days.isEmpty {
                let hasCodexInRange = !codexActiveDates.isEmpty || codexAgg.requests > 0 || codexAgg.totalTokens > 0
                effectiveOcx = hasCodexInRange ? nil : ocxCandidate
            } else {
                let nonOverlappingDays = ocxCandidate.days.filter { !codexActiveDates.contains($0.date) }
                if nonOverlappingDays.count == ocxCandidate.days.count {
                    effectiveOcx = ocxCandidate
                } else if nonOverlappingDays.allSatisfy({ $0.requests <= 0 && $0.totalTokens <= 0 }) {
                    effectiveOcx = nil
                } else {
                    effectiveOcx = SplashUsage.rebuildProxyReport(ocxCandidate, matchingDays: nonOverlappingDays)
                }
            }
        } else {
            effectiveOcx = resolvedOcx
        }
        let claudeAgg = includeClaude
            ? aggregateClaude(claude, range: range, allowedDates: allowedDates)
            : ClaudeAggregate()
        let agyAgg = includeAgy
            ? aggregateAgy(agy, range: range, allowedDates: allowedDates)
            : AgyAggregate()

        var participating: [DataSourceKind] = []
        if codexAgg.requests > 0 || codexAgg.totalTokens > 0 { participating.append(.codex) }
        if claudeAgg.totalTokens > 0 { participating.append(.claude) }
        if agyAgg.steps > 0 || agyAgg.totalTokens > 0 { participating.append(.agy) }

        let splash = SplashUsage(
            history: localHistory?.dated(using: [ocx, ocxAllReport]),
            proxy: effectiveOcx, range: range, source: sourceFilter, now: now, timeZone: timeZone
        )
        let ocxSummary = splash.onlyProxyCopies ? nil : effectiveOcx?.summary
        if effectiveOcx != nil && !splash.onlyProxyCopies { participating.insert(.ocx, at: 0) }
        let clients = ClientContribution(
            history: clientHistory, timeZone: timeZone, filter: sourceFilter,
            range: range, allowedDates: allowedDates, archive: claude, ocx: effectiveOcx,
            codexDays: codexAgg.matchingDays, agyDays: agyAgg.matchingDays
        )
        for source in clients.sources where !participating.contains(source) { participating.append(source) }
        let localClaude = clients.totals[.claude] ?? ClientCounts()
        let native = splash.metrics
        let reportedLocal = SaturatingMath.addInt(native.requests, clients.all.requests)
        let ocxRequests = splash.adjustedCount(max(0, ocxSummary?.requests ?? 0), removing: \.requests, adding: reportedLocal)
        let ocxMeasured = min(ocxRequests, splash.adjustedCount(max(0, ocxSummary?.measuredRequests ?? 0), removing: \.measuredRequests, adding: reportedLocal))
        let ocxExcluded = splash.adjustedCount(max(0, ocxSummary?.excludedRequests ?? 0), removing: \.excludedRequests, adding: clients.all.unpricedRequests)
        let codexRequests = max(0, codexAgg.requests)
        let codexExcluded = max(0, codexAgg.unpricedRequests)
        let agySteps = max(0, agyAgg.steps)
        let agyExcluded = max(0, agyAgg.unpricedSteps)

        let totalRequests = SaturatingMath.addInt(ocxRequests, SaturatingMath.addInt(codexRequests, agySteps))
        let totalMeasured = SaturatingMath.addInt(ocxMeasured, SaturatingMath.addInt(codexRequests, agySteps))
        let totalExcluded = SaturatingMath.addInt(ocxExcluded, SaturatingMath.addInt(codexExcluded, agyExcluded))
        let coverageRatio = totalRequests > 0 ? Double(totalMeasured) / Double(totalRequests) : 0.0

        let normalizedOcxInput = splash.adjusted(normalizeOcxInputTokens(ocxSummary), removing: \.inputTokens, adding: SaturatingMath.add(native.inputTokens, clients.all.input))
        let ocxOutput = splash.adjusted(max(0, ocxSummary?.outputTokens ?? 0), removing: \.outputTokens, adding: SaturatingMath.add(native.outputTokens, clients.all.output))
        let ocxTotal = splash.adjusted(max(0, ocxSummary?.totalTokens ?? 0), removing: \.totalTokens, adding: SaturatingMath.add(native.totalTokens, clients.all.total))
        let ocxCacheRead = splash.adjusted(max(0, ocxSummary?.cachedInputTokens ?? 0), removing: \.cacheReadInputTokens, adding: SaturatingMath.add(native.cacheReadTokens, clients.all.read))
        let ocxCacheWrite = splash.adjusted(max(Int64(0), ocxSummary?.cacheCreationInputTokens ?? 0), removing: \.cacheCreationInputTokens, adding: clients.all.write)

        let totalInput = SaturatingMath.add(
            SaturatingMath.add(normalizedOcxInput, codexAgg.inputTokensIncludingCache),
            SaturatingMath.add(claudeAgg.inputTokensIncludingCache, agyAgg.inputTokensIncludingCache)
        )
        let totalOutput = SaturatingMath.add(
            SaturatingMath.add(ocxOutput, codexAgg.outputTokens),
            SaturatingMath.add(claudeAgg.outputTokens, agyAgg.outputTokens)
        )
        let grandTotalTokens = SaturatingMath.add(
            SaturatingMath.add(ocxTotal, codexAgg.totalTokens),
            SaturatingMath.add(claudeAgg.totalTokens, agyAgg.totalTokens)
        )
        let totalCacheRead = SaturatingMath.add(
            SaturatingMath.add(ocxCacheRead, codexAgg.cacheReadTokens),
            SaturatingMath.add(claudeAgg.cacheReadTokens, agyAgg.cacheReadTokens)
        )
        let totalCacheWrite = SaturatingMath.add(
            SaturatingMath.add(ocxCacheWrite, codexAgg.cacheWriteTokens),
            SaturatingMath.add(claudeAgg.cacheWriteTokens, agyAgg.cacheWriteTokens)
        )

        var observedInputSum = clients.all.observed
        var observedReadSum = clients.all.read
        var hasObservedDenominator = observedInputSum > 0
        if let ocxObserved = splash.observedInput(ocxSummary?.cacheObservedInputTokens), ocxObserved > 0 {
            observedInputSum = SaturatingMath.add(observedInputSum, ocxObserved)
            observedReadSum = ocxCacheRead
            hasObservedDenominator = true
        }
        let codexObserved = codexAgg.inputTokensIncludingCache
        if codexObserved > 0 {
            observedInputSum = SaturatingMath.add(observedInputSum, codexObserved)
            observedReadSum = SaturatingMath.add(observedReadSum, max(0, codexAgg.cacheReadTokens))
            hasObservedDenominator = true
        }
        let claudeObserved = claudeAgg.inputTokensIncludingCache
        if claudeObserved > 0 {
            observedInputSum = SaturatingMath.add(observedInputSum, claudeObserved)
            observedReadSum = SaturatingMath.add(observedReadSum, max(0, claudeAgg.cacheReadTokens))
            hasObservedDenominator = true
        }
        let agyObserved = agyAgg.inputTokensIncludingCache
        if agyObserved > 0 {
            observedInputSum = SaturatingMath.add(observedInputSum, agyObserved)
            observedReadSum = SaturatingMath.add(observedReadSum, max(0, agyAgg.cacheReadTokens))
            hasObservedDenominator = true
        }

        let summaryObservedInput: Int64? = hasObservedDenominator ? observedInputSum : nil
        let summaryCacheHitRate: Double?
        if participating == [.ocx], let ocxSummary, !splash.changesTotals {
            summaryCacheHitRate = ocxSummary.cacheHitRate
        } else if hasObservedDenominator && observedInputSum > 0 {
            summaryCacheHitRate = min(1.0, max(0.0, Double(max(0, observedReadSum)) / Double(observedInputSum)))
        } else {
            summaryCacheHitRate = nil
        }

        let ocxTimed = resolveOcxSummaryTiming(ocxSummary)
        let combinedTimedOutput = SaturatingMath.add(
            splash.adjusted(ocxTimed.output, removing: \.timedOutputTokens, adding: native.timedOutputTokens),
            agyAgg.timedOutputTokens
        )
        let combinedTimedMs = SaturatingMath.add(
            splash.adjusted(ocxTimed.durationMs, removing: \.timedDurationMs, adding: native.timedDurationMs),
            agyAgg.timedDurationMs
        )
        let combinedSpeed: Double? = (combinedTimedOutput > 0 && combinedTimedMs > 0)
            ? Double(combinedTimedOutput) / (Double(combinedTimedMs) / 1000.0)
            : nil

        let totalCost = sumOfCosts([
            splash.onlyProxyCopies ? nil : ocxSummary?.estimatedCostUsd,
            splash.hasNative ? 0 : nil,
            clients.all.cost,
            codexAgg.estimatedCostUsd,
            claudeAgg.estimatedCostUsd,
            agyAgg.estimatedCostUsd
        ])
        let totalUnpriced = SaturatingMath.add(
            SaturatingMath.add(splash.adjusted(max(0, ocxSummary?.unpricedTokens ?? 0), removing: \.unpricedTokens, adding: clients.all.unpriced), codexAgg.unpricedTokens),
            SaturatingMath.add(claudeAgg.unpricedTokens, agyAgg.unpricedTokens)
        )

        let days = buildDailySeries(
            ocxDays: (effectiveOcx.map { OcxRouteResolution.resolving(splash.days, in: $0) } ?? splash.days) + clients.days,
            codexDays: codexAgg.matchingDays,
            claudeDays: claudeAgg.matchingDays,
            agyDays: agyAgg.matchingDays
        )
        let meteredDays = days.lazy.filter { $0.requests > 0 || $0.totalTokens > 0 }
        let meteredCount = meteredDays.count
        let extraDays = sourceFilter == .claude
            ? claudeActivityDates(
                archive: claude, clients: clientHistory, allowedDates: range == .all ? nil : allowedDates,
                now: now, timeZone: timeZone
            ).subtracting(meteredDays.map(\.date)).count
            : 0

        let summary = OverviewSummary(
            requests: totalRequests,
            measuredRequests: totalMeasured,
            excludedRequests: totalExcluded,
            activeDays: meteredCount + extraDays,
            activityOnlyDays: extraDays,
            inputTokens: totalInput,
            outputTokens: totalOutput,
            totalTokens: grandTotalTokens,
            cacheReadTokens: totalCacheRead,
            cacheWriteTokens: totalCacheWrite,
            coverageRatio: coverageRatio,
            cacheObservedInputTokens: summaryObservedInput,
            cacheHitRate: summaryCacheHitRate,
            estimatedCostUsd: totalCost,
            ocxNativeCostUsd: ocxSummary?.ocxNativeCostUsd,
            supplementedCostUsd: ocxSummary?.supplementedCostUsd ?? 0,
            codexEstimatedCostUsd: codexAgg.estimatedCostUsd,
            claudeEstimatedCostUsd: sumOfCosts([claudeAgg.estimatedCostUsd, localClaude.cost]),
            agyEstimatedCostUsd: agyAgg.estimatedCostUsd,
            actualSpendUsd: ocxSummary?.actualSpendUsd,
            unpricedTokens: totalUnpriced,
            timedOutputTokens: combinedTimedOutput,
            timedDurationMs: combinedTimedMs,
            throughputTokensPerSec: combinedSpeed
        )

        let coverageBreakdown: OverviewCoverageBreakdown = {
            if let ocxSummary {
                let hasReported = ocxSummary.hasReportedRequests || reportedLocal > 0
                let hasEstimated = ocxSummary.hasEstimatedRequests
                let hasUnreported = ocxSummary.hasUnreportedRequests
                let hasUnsupported = ocxSummary.hasUnsupportedRequests
                let reported = splash.adjustedCount(ocxSummary.hasReportedRequests ? max(0, ocxSummary.reportedRequests) : 0, removing: \.measuredRequests, adding: reportedLocal)
                let estimated = hasEstimated ? max(0, ocxSummary.estimatedRequests) : 0
                let unreported = hasUnreported ? max(0, ocxSummary.unreportedRequests) : 0
                let unsupported = hasUnsupported ? max(0, ocxSummary.unsupportedRequests) : 0
                let knownOcx = SaturatingMath.addInt(
                    SaturatingMath.addInt(reported, estimated),
                    SaturatingMath.addInt(unreported, unsupported)
                )
                let knownTotal = SaturatingMath.addInt(knownOcx, SaturatingMath.addInt(codexRequests, agySteps))
                let unclassified = SaturatingMath.clampedSubInt(totalRequests, knownTotal)
                return OverviewCoverageBreakdown(
                    reportedRequests: reported,
                    estimatedRequests: estimated,
                    unreportedRequests: unreported,
                    unsupportedRequests: unsupported,
                    codexMeasuredRequests: codexRequests,
                    agyMeasuredSteps: agySteps,
                    unclassifiedRequests: unclassified,
                    totalRequests: max(totalRequests, knownTotal),
                    hasReportedRequests: hasReported,
                    hasEstimatedRequests: hasEstimated,
                    hasUnreportedRequests: hasUnreported,
                    hasUnsupportedRequests: hasUnsupported
                )
            } else {
                return OverviewCoverageBreakdown(
                    reportedRequests: reportedLocal,
                    estimatedRequests: 0,
                    unreportedRequests: 0,
                    unsupportedRequests: 0,
                    codexMeasuredRequests: codexRequests,
                    agyMeasuredSteps: agySteps,
                    unclassifiedRequests: 0,
                    totalRequests: totalRequests,
                    hasReportedRequests: true,
                    hasEstimatedRequests: true,
                    hasUnreportedRequests: true,
                    hasUnsupportedRequests: true
                )
            }
        }()

        let modelRows = buildModelBreakdownRows(
            ocxModels: splash.models(effectiveOcx?.rankedTableModels ?? []) + clients.models,
            codexModels: codexAgg.models,
            claudeModels: claudeAgg.models,
            agyModels: agyAgg.models,
            grandTotalTokens: grandTotalTokens
        )
        let providerRows = buildProviderBreakdownRows(
            ocxProviders: splash.providers(effectiveOcx?.providers ?? []) + clients.providers,
            codexAgg: codexAgg,
            claudeAgg: claudeAgg,
            agyAgg: agyAgg,
            grandTotalTokens: grandTotalTokens
        )
        let accountRows = buildAccountBreakdownRows(
            ocxAccounts: splash.accounts(effectiveOcx),
            grandTotalTokens: grandTotalTokens
        )
        let appRows = buildAppBreakdownRows(
            ocxApps: splash.apps(effectiveOcx) + clients.apps,
            localClaude: localClaude,
            codexAgg: codexAgg,
            claudeAgg: claudeAgg,
            agyAgg: agyAgg,
            grandTotalTokens: grandTotalTokens
        )

        var sourceTotals: [SourceUsageTotal] = []
        if let ocxSummary {
            sourceTotals.append(SourceUsageTotal(
                .ocx,
                requests: splash.adjustedCount(max(0, ocxSummary.requests), removing: \.requests, adding: 0),
                tokens: splash.adjusted(max(0, ocxSummary.totalTokens), removing: \.totalTokens, adding: 0),
                cost: ocxSummary.estimatedCostUsd,
                actualSpend: ocxSummary.actualSpendUsd,
                supplement: ocxSummary.supplementedCostUsd
            ))
        }
        if participating.contains(.codex) {
            sourceTotals.append(SourceUsageTotal(
                .codex, requests: codexRequests, tokens: codexAgg.totalTokens, cost: codexAgg.estimatedCostUsd
            ))
        }
        if participating.contains(.claude) {
            sourceTotals.append(SourceUsageTotal(
                .claude, requests: claudeAgg.totalTokens > 0 ? nil : localClaude.requests,
                tokens: SaturatingMath.add(claudeAgg.totalTokens, localClaude.total),
                cost: sumOfCosts([claudeAgg.estimatedCostUsd, localClaude.cost])
            ))
        }
        if participating.contains(.agy) {
            sourceTotals.append(SourceUsageTotal(
                .agy, requests: agySteps, tokens: agyAgg.totalTokens, cost: agyAgg.estimatedCostUsd
            ))
        }
        if splash.hasNative {
            sourceTotals.append(SourceUsageTotal(
                .splash, requests: native.requests, tokens: native.totalTokens, cost: 0
            ))
        }

        for source in clients.sources where source != .claude {
            guard let item = clients.totals[source], let filter = OverviewSourceFilter(rawValue: source.rawValue) else { continue }
            sourceTotals.append(SourceUsageTotal(
                filter, requests: source == .vscode ? nil : item.requests, tokens: item.total, cost: item.cost
            ))
        }
        return OverviewReport(
            range: range,
            sourceFilter: sourceFilter,
            summary: summary,
            coverageBreakdown: coverageBreakdown,
            days: days,
            models: modelRows,
            providers: providerRows,
            accounts: accountRows,
            apps: appRows,
            hasLowCoverage: !splash.onlyProxyCopies && (effectiveOcx?.hasLowCoverage ?? false),
            mayBeTruncated: (effectiveOcx?.mayBeTruncated ?? false) || splash.hasUndatedUsage || clients.incomplete,
            participatingSources: participating,
            sourceTotals: sourceTotals,
            codexCutoffDate: reportedCutoff
        )
    }

    private struct CodexAggregate {
        var requests: Int = 0
        var nonCachedInput: Int64 = 0
        var outputTokens: Int64 = 0
        var cacheReadTokens: Int64 = 0
        var cacheWriteTokens: Int64 = 0
        var estimatedCostUsd: Double?
        var unpricedTokens: Int64 = 0
        var unpricedRequests: Int = 0
        var models: [CodexRolloutModelRow] = []
        var matchingDays: [CodexRolloutDayPoint] = []

        var inputTokensIncludingCache: Int64 {
            SaturatingMath.add(max(0, nonCachedInput), max(0, cacheReadTokens))
        }

        var totalTokens: Int64 {
            SaturatingMath.add(inputTokensIncludingCache, max(0, outputTokens))
        }
    }

    private struct ClaudeAggregate {
        var inputTokens: Int64 = 0
        var outputTokens: Int64 = 0
        var cacheReadTokens: Int64 = 0
        var cacheWriteTokens: Int64 = 0
        var estimatedCostUsd: Double?
        var unpricedTokens: Int64 = 0
        var models: [ClaudeModelRow] = []
        var matchingDays: [ClaudeDailyUsagePoint] = []

        var inputTokensIncludingCache: Int64 {
            SaturatingMath.add(max(0, inputTokens), max(0, cacheReadTokens), max(0, cacheWriteTokens))
        }

        var totalTokens: Int64 {
            SaturatingMath.add(inputTokensIncludingCache, max(0, outputTokens))
        }
    }

    private struct AgyAggregate {
        var steps: Int = 0
        var nonCachedInput: Int64 = 0
        var outputTokens: Int64 = 0
        var cacheReadTokens: Int64 = 0
        var cacheWriteTokens: Int64 = 0
        var timedOutputTokens: Int64 = 0
        var timedDurationMs: Int64 = 0
        var estimatedCostUsd: Double?
        var unpricedTokens: Int64 = 0
        var unpricedSteps: Int = 0
        var models: [AgyTokenModelRow] = []
        var matchingDays: [AgyTokenDayPoint] = []

        var inputTokensIncludingCache: Int64 {
            SaturatingMath.add(max(0, nonCachedInput), max(0, cacheReadTokens))
        }

        var totalTokens: Int64 {
            SaturatingMath.add(inputTokensIncludingCache, max(0, outputTokens))
        }

        var throughputTokensPerSec: Double? {
            guard timedOutputTokens > 0, timedDurationMs > 0 else { return nil }
            return Double(timedOutputTokens) / (Double(timedDurationMs) / 1000.0)
        }
    }

    private static func resolveOcxReport(
        _ ocx: UsageReport?,
        range: UsageRange,
        allowedDates: Set<String>,
        now: Date,
        timeZone: TimeZone
    ) -> UsageReport? {
        guard let ocx else { return nil }
        if range == .all {
            return ocx
        }
        let todayDay = TimestampNormalizer.dayString(from: now, timeZone: timeZone)
        let reportLocalDay = ocx.generatedLocalDay ?? TimestampNormalizer.dayString(from: ocx.generatedAt, timeZone: timeZone)
        let tzMatches = timeZonesMatch(ocx.generatedTimeZoneIdentifier, timeZone)
        guard tzMatches else {
            return nil
        }
        let sameRangeAndDateAndTZ = (ocx.range == range) && (reportLocalDay == todayDay) && tzMatches

        if ocx.days.isEmpty {
            return sameRangeAndDateAndTZ ? ocx : nil
        }
        let matchingDays = ocx.days.filter { allowedDates.contains($0.date) }
        guard !matchingDays.isEmpty else { return nil }
        if sameRangeAndDateAndTZ && matchingDays.count == ocx.days.count {
            return ocx
        }
        return SplashUsage.rebuildProxyReport(ocx, matchingDays: matchingDays)
    }

    private static func timeZonesMatch(_ reportIdentifier: String?, _ target: TimeZone) -> Bool {
        guard let reportIdentifier else { return true }
        if reportIdentifier == target.identifier { return true }
        return TimeZone(identifier: reportIdentifier)?.identifier == target.identifier
    }

    private static func aggregateAgy(
        _ agy: AgyTokenHistorySummary?,
        range: UsageRange,
        allowedDates: Set<String>
    ) -> AgyAggregate {
        guard let agy else { return AgyAggregate() }
        if range == .all {
            return AgyAggregate(
                steps: agy.totals.steps,
                nonCachedInput: agy.totals.nonCachedInputTokens,
                outputTokens: agy.totals.outputTokens,
                cacheReadTokens: agy.totals.cacheReadTokens,
                cacheWriteTokens: agy.totals.cacheWriteTokens,
                timedOutputTokens: agy.totals.timedOutputTokens,
                timedDurationMs: agy.totals.timedDurationMs,
                estimatedCostUsd: agy.totals.estimatedCostUsd,
                unpricedTokens: agy.totals.unpricedTokens,
                unpricedSteps: agy.totals.unpricedSteps,
                models: agy.models,
                matchingDays: agy.dailyByDate
            )
        }

        let matchingDays = agy.dailyByDate.filter { allowedDates.contains($0.date) }
        guard !matchingDays.isEmpty else { return AgyAggregate() }

        struct ModelAcc {
            var steps: Int = 0
            var nonCachedIn: Int64 = 0
            var output: Int64 = 0
            var cacheRead: Int64 = 0
            var cacheWrite: Int64 = 0
            var thinking: Int64 = 0
            var timedOut: Int64 = 0
            var timedMs: Int64 = 0
            var cost: Double?
            var unpricedTokens: Int64 = 0
            var unpricedSteps: Int = 0
        }

        var agg = AgyAggregate(matchingDays: matchingDays)
        var byModel: [String: ModelAcc] = [:]

        for day in matchingDays {
            agg.steps = SaturatingMath.addInt(agg.steps, max(0, day.steps))
            agg.nonCachedInput = SaturatingMath.add(agg.nonCachedInput, max(0, day.nonCachedInputTokens))
            agg.outputTokens = SaturatingMath.add(agg.outputTokens, max(0, day.outputTokens))
            agg.cacheReadTokens = SaturatingMath.add(agg.cacheReadTokens, max(0, day.cacheReadTokens))
            agg.cacheWriteTokens = SaturatingMath.add(agg.cacheWriteTokens, max(0, day.cacheWriteTokens))
            agg.timedOutputTokens = SaturatingMath.add(agg.timedOutputTokens, max(0, day.timedOutputTokens))
            agg.timedDurationMs = SaturatingMath.add(agg.timedDurationMs, max(0, day.timedDurationMs))
            if let cost = day.estimatedCostUsd, cost.isFinite {
                agg.estimatedCostUsd = (agg.estimatedCostUsd ?? 0) + max(0, cost)
            }
            agg.unpricedTokens = SaturatingMath.add(agg.unpricedTokens, max(0, day.unpricedTokens))
            agg.unpricedSteps = SaturatingMath.addInt(agg.unpricedSteps, max(0, day.unpricedSteps))

            for row in day.models {
                var acc = byModel[row.model] ?? ModelAcc()
                acc.steps = SaturatingMath.addInt(acc.steps, max(0, row.steps))
                acc.nonCachedIn = SaturatingMath.add(acc.nonCachedIn, max(0, row.nonCachedInputTokens))
                acc.output = SaturatingMath.add(acc.output, max(0, row.outputTokens))
                acc.cacheRead = SaturatingMath.add(acc.cacheRead, max(0, row.cacheReadTokens))
                acc.cacheWrite = SaturatingMath.add(acc.cacheWrite, max(0, row.cacheWriteTokens))
                acc.thinking = SaturatingMath.add(acc.thinking, max(0, row.thinkingTokens))
                acc.timedOut = SaturatingMath.add(acc.timedOut, max(0, row.timedOutputTokens))
                acc.timedMs = SaturatingMath.add(acc.timedMs, max(0, row.timedDurationMs))
                if let rc = row.estimatedCostUsd, rc.isFinite {
                    acc.cost = (acc.cost ?? 0) + max(0, rc)
                }
                acc.unpricedTokens = SaturatingMath.add(acc.unpricedTokens, max(0, row.unpricedTokens))
                acc.unpricedSteps = SaturatingMath.addInt(acc.unpricedSteps, max(0, row.unpricedSteps))
                byModel[row.model] = acc
            }
        }

        agg.models = byModel.map { model, acc in
            AgyTokenModelRow(
                model: model,
                steps: acc.steps,
                nonCachedInputTokens: acc.nonCachedIn,
                outputTokens: acc.output,
                cacheReadTokens: acc.cacheRead,
                cacheWriteTokens: acc.cacheWrite,
                thinkingTokens: acc.thinking,
                timedOutputTokens: acc.timedOut,
                timedDurationMs: acc.timedMs,
                estimatedCostUsd: acc.cost,
                unpricedTokens: acc.unpricedTokens,
                unpricedSteps: acc.unpricedSteps
            )
        }
        return agg
    }

    private static func aggregateCodex(
        _ codex: CodexRolloutHistorySummary?,
        cutoffDate: Date?,
        range: UsageRange,
        allowedDates: Set<String>,
        timeZone: TimeZone
    ) -> CodexAggregate {
        guard let codex else { return CodexAggregate() }
        if let events = codex.events {
            let aggregated = CodexRolloutSummaryBuilder.aggregateEvents(
                events,
                cutoffDate: cutoffDate,
                allowedDates: range == .all ? nil : allowedDates,
                timeZone: timeZone
            )
            return CodexAggregate(
                requests: aggregated.totals.requests,
                nonCachedInput: aggregated.totals.nonCachedInputTokens,
                outputTokens: aggregated.totals.outputTokens,
                cacheReadTokens: aggregated.totals.cacheReadTokens,
                cacheWriteTokens: aggregated.totals.cacheWriteTokens,
                estimatedCostUsd: aggregated.totals.estimatedCostUsd,
                unpricedTokens: aggregated.totals.unpricedTokens,
                unpricedRequests: aggregated.totals.unpricedRequests,
                models: aggregated.models,
                matchingDays: aggregated.dailyByDate
            )
        }
        if range == .all {
            return CodexAggregate(
                requests: codex.totals.requests,
                nonCachedInput: codex.totals.nonCachedInputTokens,
                outputTokens: codex.totals.outputTokens,
                cacheReadTokens: codex.totals.cacheReadTokens,
                cacheWriteTokens: codex.totals.cacheWriteTokens,
                estimatedCostUsd: codex.totals.estimatedCostUsd,
                unpricedTokens: codex.totals.unpricedTokens,
                unpricedRequests: codex.totals.unpricedRequests,
                models: codex.models,
                matchingDays: codex.dailyByDate
            )
        }

        let matchingDays = codex.dailyByDate.filter { allowedDates.contains($0.date) }
        guard !matchingDays.isEmpty else { return CodexAggregate() }

        struct ModelAcc {
            var requests: Int = 0
            var nonCachedIn: Int64 = 0
            var output: Int64 = 0
            var cacheRead: Int64 = 0
            var cacheWrite: Int64 = 0
            var reasoning: Int64 = 0
            var cost: Double?
            var unpricedTokens: Int64 = 0
            var unpricedRequests: Int = 0
        }

        var agg = CodexAggregate(matchingDays: matchingDays)
        var byModel: [String: ModelAcc] = [:]

        for day in matchingDays {
            agg.requests = SaturatingMath.addInt(agg.requests, max(0, day.requests))
            agg.nonCachedInput = SaturatingMath.add(agg.nonCachedInput, max(0, day.nonCachedInputTokens))
            agg.outputTokens = SaturatingMath.add(agg.outputTokens, max(0, day.outputTokens))
            agg.cacheReadTokens = SaturatingMath.add(agg.cacheReadTokens, max(0, day.cacheReadTokens))
            agg.cacheWriteTokens = SaturatingMath.add(agg.cacheWriteTokens, max(0, day.cacheWriteTokens))
            if let cost = day.estimatedCostUsd, cost.isFinite {
                agg.estimatedCostUsd = (agg.estimatedCostUsd ?? 0) + max(0, cost)
            }
            agg.unpricedTokens = SaturatingMath.add(agg.unpricedTokens, max(0, day.unpricedTokens))
            agg.unpricedRequests = SaturatingMath.addInt(agg.unpricedRequests, max(0, day.unpricedRequests))

            for row in day.models {
                var acc = byModel[row.model] ?? ModelAcc()
                acc.requests = SaturatingMath.addInt(acc.requests, max(0, row.requests))
                acc.nonCachedIn = SaturatingMath.add(acc.nonCachedIn, max(0, row.nonCachedInputTokens))
                acc.output = SaturatingMath.add(acc.output, max(0, row.outputTokens))
                acc.cacheRead = SaturatingMath.add(acc.cacheRead, max(0, row.cacheReadTokens))
                acc.cacheWrite = SaturatingMath.add(acc.cacheWrite, max(0, row.cacheWriteTokens))
                acc.reasoning = SaturatingMath.add(acc.reasoning, max(0, row.reasoningTokens))
                if let rc = row.estimatedCostUsd, rc.isFinite {
                    acc.cost = (acc.cost ?? 0) + max(0, rc)
                }
                acc.unpricedTokens = SaturatingMath.add(acc.unpricedTokens, max(0, row.unpricedTokens))
                acc.unpricedRequests = SaturatingMath.addInt(acc.unpricedRequests, max(0, row.unpricedRequests))
                byModel[row.model] = acc
            }
        }

        agg.models = byModel.map { model, acc in
            CodexRolloutModelRow(
                model: model,
                requests: acc.requests,
                nonCachedInputTokens: acc.nonCachedIn,
                outputTokens: acc.output,
                cacheReadTokens: acc.cacheRead,
                cacheWriteTokens: acc.cacheWrite,
                reasoningTokens: acc.reasoning,
                estimatedCostUsd: acc.cost,
                unpricedTokens: acc.unpricedTokens,
                unpricedRequests: acc.unpricedRequests
            )
        }
        return agg
    }

    private static func claudeActivityDates(
        archive: ClaudeArchiveSummary?, clients: ClientUsageHistory?, allowedDates: Set<String>?,
        now: Date, timeZone: TimeZone
    ) -> Set<String> {
        var dates = Set<String>()
        if let clients, clients.timeZone == timeZone { dates = clients.claudeActivityDates }
        for day in archive?.dailyActivity ?? [] {
            guard day.messageCount > 0 || day.sessionCount > 0 || day.toolCallCount > 0,
                  day.date.utf8.count == 10,
                  let date = TimestampNormalizer.startOfDay(dateString: day.date, timeZone: .gmt),
                  TimestampNormalizer.utcDayString(from: date) == day.date else { continue }
            dates.insert(day.date)
        }
        if let allowedDates { return dates.intersection(allowedDates) }
        let today = TimestampNormalizer.dayString(from: now, timeZone: timeZone)
        return dates.filter { $0 <= today }
    }

    private static func aggregateClaude(
        _ claude: ClaudeArchiveSummary?,
        range: UsageRange,
        allowedDates: Set<String>
    ) -> ClaudeAggregate {
        guard let claude else { return ClaudeAggregate() }
        if range == .all {
            let sumIn = claude.models.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.inputTokens)) }
            let sumOut = claude.models.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.outputTokens)) }
            return ClaudeAggregate(
                inputTokens: sumIn,
                outputTokens: sumOut,
                cacheReadTokens: claude.cacheReadTokens,
                cacheWriteTokens: claude.cacheCreationTokens,
                estimatedCostUsd: claude.estimatedCostUsd,
                unpricedTokens: claude.unpricedTokens,
                models: claude.models,
                matchingDays: claude.dailyUsage
            )
        }

        let matchingDays = claude.dailyUsage.filter { allowedDates.contains($0.date) }
        guard !matchingDays.isEmpty else { return ClaudeAggregate() }

        struct ModelAcc {
            var input: Int64 = 0
            var output: Int64 = 0
            var cacheRead: Int64 = 0
            var cacheCreation: Int64 = 0
            var cost: Double?
            var unpricedTokens: Int64 = 0
        }

        var agg = ClaudeAggregate(matchingDays: matchingDays)
        var byModel: [String: ModelAcc] = [:]

        for day in matchingDays {
            agg.inputTokens = SaturatingMath.add(agg.inputTokens, max(0, day.inputTokens))
            agg.outputTokens = SaturatingMath.add(agg.outputTokens, max(0, day.outputTokens))
            agg.cacheReadTokens = SaturatingMath.add(agg.cacheReadTokens, max(0, day.cacheReadInputTokens))
            agg.cacheWriteTokens = SaturatingMath.add(agg.cacheWriteTokens, max(0, day.cacheCreationInputTokens))
            if let cost = day.estimatedCostUsd, cost.isFinite {
                agg.estimatedCostUsd = (agg.estimatedCostUsd ?? 0) + max(0, cost)
            }
            agg.unpricedTokens = SaturatingMath.add(agg.unpricedTokens, max(0, day.unpricedTokens))

            for row in day.models {
                var acc = byModel[row.model] ?? ModelAcc()
                acc.input = SaturatingMath.add(acc.input, max(0, row.inputTokens))
                acc.output = SaturatingMath.add(acc.output, max(0, row.outputTokens))
                acc.cacheRead = SaturatingMath.add(acc.cacheRead, max(0, row.cacheReadInputTokens))
                acc.cacheCreation = SaturatingMath.add(acc.cacheCreation, max(0, row.cacheCreationInputTokens))
                if let rc = row.estimatedCostUsd, rc.isFinite {
                    acc.cost = (acc.cost ?? 0) + max(0, rc)
                }
                acc.unpricedTokens = SaturatingMath.add(acc.unpricedTokens, max(0, row.unpricedTokens))
                byModel[row.model] = acc
            }
        }

        agg.models = byModel.map { model, acc in
            ClaudeModelRow(
                model: model,
                inputTokens: acc.input,
                outputTokens: acc.output,
                cacheReadInputTokens: acc.cacheRead,
                cacheCreationInputTokens: acc.cacheCreation,
                estimatedCostUsd: acc.cost,
                unpricedTokens: acc.unpricedTokens
            )
        }
        return agg
    }

    private static func normalizeOcxInputTokens(_ summary: UsageSummary?) -> Int64 {
        guard let summary else { return 0 }
        return TokenCacheMath.inputIncludingCache(
            input: summary.inputTokens, output: summary.outputTokens, total: summary.totalTokens,
            cacheRead: summary.cachedInputTokens, cacheWrite: summary.cacheCreationInputTokens
        )
    }

    private static func resolveOcxSummaryTiming(_ summary: UsageSummary?) -> (output: Int64, durationMs: Int64) {
        guard let summary,
              summary.throughputOutputTokens > 0,
              summary.throughputDurationMs > 0 else {
            return (0, 0)
        }
        return (summary.throughputOutputTokens, summary.throughputDurationMs)
    }

    private static func buildDailySeries(
        ocxDays: [UsageDayPoint],
        codexDays: [CodexRolloutDayPoint],
        claudeDays: [ClaudeDailyUsagePoint],
        agyDays: [AgyTokenDayPoint]
    ) -> [OverviewDayPoint] {
        struct DayAccum {
            var requests: Int = 0
            var measuredRequests: Int = 0
            var totalTokens: Int64 = 0
            var estimatedCostUsd: Double?
            var tokensByFamily: [ModelFamily: Int64] = [:]
        }

        var map: [String: DayAccum] = [:]

        for day in ocxDays {
            if Task.isCancelled { return [] }
            var acc = map[day.date] ?? DayAccum()
            acc.requests = SaturatingMath.addInt(acc.requests, max(0, day.requests))
            acc.measuredRequests = SaturatingMath.addInt(acc.measuredRequests, max(0, day.measuredRequests))
            let dayTotal = max(Int64(0), day.totalTokens)
            acc.totalTokens = SaturatingMath.add(acc.totalTokens, dayTotal)
            if let cost = day.estimatedCostUsd, cost.isFinite {
                acc.estimatedCostUsd = (acc.estimatedCostUsd ?? 0) + max(0, cost)
            }
            var ocxFamilyMap = day.tokensByFamily
            let modelSum = ocxFamilyMap.values.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1)) }
            if dayTotal > modelSum {
                ocxFamilyMap[.other] = SaturatingMath.add(ocxFamilyMap[.other] ?? 0, SaturatingMath.clampedSub(dayTotal, modelSum))
            }
            for (family, tok) in ocxFamilyMap where tok > 0 {
                acc.tokensByFamily[family] = SaturatingMath.add(acc.tokensByFamily[family] ?? 0, tok)
            }
            map[day.date] = acc
        }

        for day in codexDays where day.requests > 0 || day.totalTokens > 0 {
            if Task.isCancelled { return [] }
            var acc = map[day.date] ?? DayAccum()
            let req = max(0, day.requests)
            acc.requests = SaturatingMath.addInt(acc.requests, req)
            acc.measuredRequests = SaturatingMath.addInt(acc.measuredRequests, req)
            acc.totalTokens = SaturatingMath.add(acc.totalTokens, day.totalTokens)
            if let cost = day.estimatedCostUsd, cost.isFinite {
                acc.estimatedCostUsd = (acc.estimatedCostUsd ?? 0) + max(0, cost)
            }
            var familySum: Int64 = 0
            for row in day.models {
                let tok = max(0, row.totalTokens)
                guard tok > 0 else { continue }
                let family = ModelCanonicalizer.family(ofCanonicalID: ModelCanonicalizer.canonicalID(row.model))
                acc.tokensByFamily[family] = SaturatingMath.add(acc.tokensByFamily[family] ?? 0, tok)
                familySum = SaturatingMath.add(familySum, tok)
            }
            if day.totalTokens > familySum {
                acc.tokensByFamily[.other] = SaturatingMath.add(
                    acc.tokensByFamily[.other] ?? 0,
                    SaturatingMath.clampedSub(day.totalTokens, familySum)
                )
            }
            map[day.date] = acc
        }

        for day in claudeDays where day.totalTokens > 0 {
            if Task.isCancelled { return [] }
            var acc = map[day.date] ?? DayAccum()
            acc.totalTokens = SaturatingMath.add(acc.totalTokens, day.totalTokens)
            if let cost = day.estimatedCostUsd, cost.isFinite {
                acc.estimatedCostUsd = (acc.estimatedCostUsd ?? 0) + max(0, cost)
            }
            var familySum: Int64 = 0
            for row in day.models {
                let tok = max(0, row.totalTokens)
                guard tok > 0 else { continue }
                let family = ModelCanonicalizer.family(ofCanonicalID: ModelCanonicalizer.canonicalID(row.model))
                acc.tokensByFamily[family] = SaturatingMath.add(acc.tokensByFamily[family] ?? 0, tok)
                familySum = SaturatingMath.add(familySum, tok)
            }
            if day.totalTokens > familySum {
                acc.tokensByFamily[.other] = SaturatingMath.add(
                    acc.tokensByFamily[.other] ?? 0,
                    SaturatingMath.clampedSub(day.totalTokens, familySum)
                )
            }
            map[day.date] = acc
        }

        for day in agyDays where day.steps > 0 || day.totalTokens > 0 {
            if Task.isCancelled { return [] }
            var acc = map[day.date] ?? DayAccum()
            let steps = max(0, day.steps)
            acc.requests = SaturatingMath.addInt(acc.requests, steps)
            acc.measuredRequests = SaturatingMath.addInt(acc.measuredRequests, steps)
            acc.totalTokens = SaturatingMath.add(acc.totalTokens, day.totalTokens)
            if let cost = day.estimatedCostUsd, cost.isFinite {
                acc.estimatedCostUsd = (acc.estimatedCostUsd ?? 0) + max(0, cost)
            }
            var agyFamilySum: Int64 = 0
            for row in day.models {
                let tok = max(0, row.totalTokens)
                guard tok > 0 else { continue }
                let family = ModelCanonicalizer.family(ofCanonicalID: ModelCanonicalizer.canonicalID(row.model))
                acc.tokensByFamily[family] = SaturatingMath.add(acc.tokensByFamily[family] ?? 0, tok)
                agyFamilySum = SaturatingMath.add(agyFamilySum, tok)
            }
            if day.totalTokens > agyFamilySum {
                acc.tokensByFamily[.other] = SaturatingMath.add(
                    acc.tokensByFamily[.other] ?? 0,
                    SaturatingMath.clampedSub(day.totalTokens, agyFamilySum)
                )
            }
            map[day.date] = acc
        }

        return map.keys.sorted().map { date in
            let acc = map[date]!
            return OverviewDayPoint(
                date: date,
                requests: acc.requests,
                measuredRequests: acc.measuredRequests,
                totalTokens: acc.totalTokens,
                estimatedCostUsd: acc.estimatedCostUsd,
                tokensByFamily: acc.tokensByFamily
            )
        }
    }

    private static func buildModelBreakdownRows(
        ocxModels: [UsageModelRow],
        codexModels: [CodexRolloutModelRow],
        claudeModels: [ClaudeModelRow],
        agyModels: [AgyTokenModelRow],
        grandTotalTokens: Int64
    ) -> [OverviewBreakdownRow] {
        let codexRows = codexModels.map(UsageMerger.codexUsageModelRow(from:))
        let claudeRows = claudeModels.map(UsageMerger.claudeUsageModelRow(from:))
        let agyRows = agyModels.map(UsageMerger.agyUsageModelRow(from:))
        let merged = UsageMerger.mergeModels(ocxModels + codexRows + claudeRows + agyRows)
        if Task.isCancelled { return [] }

        var rows: [OverviewBreakdownRow] = []
        rows.reserveCapacity(merged.count)
        for item in merged {
            if Task.isCancelled { return [] }
            let share = grandTotalTokens > 0 ? Double(item.totalTokens) / Double(grandTotalTokens) : 0.0
            let isFree = !item.sources.isEmpty && item.sources.allSatisfy { src in
                isFreeUsageSource(provider: src.provider, rawModel: src.rawModel)
            }
            let sources = buildModelSources(item.sources, grandTotalTokens: grandTotalTokens, fallbackCanonicalID: item.canonicalID)
            rows.append(OverviewBreakdownRow(
                id: "model:\(item.canonicalID)",
                key: item.canonicalID,
                displayName: TextSanitizer.sanitize(item.displayName),
                subtitle: TextSanitizer.sanitize(item.canonicalID),
                family: item.family,
                logoKey: nil,
                isAmbiguous: false,
                isUnclassified: item.isUnclassified,
                isFree: isFree,
                shareRatio: share,
                totalTokens: item.totalTokens,
                tokenSplit: UsageTokenSplit.sum(sources.map(\.tokenSplit)),
                tableFields: sources.reduce(UsageTableFields.all) { $0.intersection($1.tableFields) },
                totalCacheReadTokens: item.cacheReadInputTokens,
                cacheReadTokens: item.cacheReadTokens,
                cacheWriteTokens: item.cacheWriteTokens,
                cacheObservedInputTokens: item.cacheObservedInputTokens,
                estimatedCostUsd: item.estimatedCostUsd,
                supplementedCostUsd: item.supplementedCostUsd,
                actualSpendUsd: item.actualSpendUsd,
                unpricedTokens: item.unpricedTokens,
                excludedRequests: item.excludedRequests,
                requests: item.requests,
                measuredRequests: item.measuredRequests,
                throughputTokensPerSec: item.throughputTokensPerSec,
                sources: sources
            ))
        }
        return rows.sorted {
            ($0.totalTokens, $0.requests, $1.id) > ($1.totalTokens, $1.requests, $0.id)
        }
    }

    private static func isFreeUsageSource(provider: String, rawModel: String) -> Bool {
        let clean = provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard clean != "codex-native", clean != "claude-code", clean != "agy" else {
            return false
        }
        let providerID = ProviderID(rawValue: provider)
        return ModelPriceCatalog.isManagedLocalModel(provider: providerID, model: rawModel)
            || ModelPriceCatalog.isFreeOcxUsage(provider: providerID, model: rawModel)
    }

    private static func buildModelSources(
        _ rawSources: [ModelUsageSource],
        grandTotalTokens: Int64,
        fallbackCanonicalID: String
    ) -> [OverviewBreakdownSource] {
        struct Acc {
            let providerKey: String
            let rawProviderKey: String
            let providerTitle: String
            let canonicalModel: String
            var requests: Int = 0
            var measuredRequests: Int = 0
            var excludedRequests: Int = 0
            var totalTokens: Int64 = 0
            var splits: [UsageTokenSplit?] = []
            var tableFields = UsageTableFields.all
            var totalCacheRead: Int64 = 0
            var cacheWriteTokens: Int64 = 0
            var cachePairs: [(cacheRead: Int64, cacheObserved: Int64?)] = []
            var estimatedCostUsd: Double?
            var supplementedCostUsd: Double = 0
            var actualSpendUsd: Double?
            var unpricedTokens: Int64 = 0
            var timings: [(output: Double, durationSeconds: Double)] = []
            var isFree: Bool = true
        }

        var order: [String] = []
        var map: [String: Acc] = [:]

        for src in rawSources {
            if Task.isCancelled { return [] }
            let sanitizedProviderRaw = TextSanitizer.sanitize(src.provider)
            let providerKey = TextSanitizer.sanitize(ModelCanonicalizer.canonicalProviderKey(ProviderID(rawValue: sanitizedProviderRaw)))
            let providerTitle = TextSanitizer.sanitize(ModelCanonicalizer.providerDisplayName(forKey: sanitizedProviderRaw, locale: Locale(identifier: "en")))
            let canonical = ModelCanonicalizer.canonicalID(src.rawModel, provider: ProviderID(rawValue: sanitizedProviderRaw))
            let safeCanonical = TextSanitizer.sanitize(canonical)
            let safeFallback = TextSanitizer.sanitize(fallbackCanonicalID)
            let finalCanonical = safeCanonical.isEmpty ? safeFallback : safeCanonical
            let key = "\(sanitizedProviderRaw)|\(finalCanonical)"
            let srcFree = isFreeUsageSource(provider: sanitizedProviderRaw, rawModel: src.rawModel)

            var acc = map[key] ?? {
                order.append(key)
                return Acc(
                    providerKey: providerKey,
                    rawProviderKey: sanitizedProviderRaw,
                    providerTitle: providerTitle,
                    canonicalModel: finalCanonical
                )
            }()

            acc.requests = SaturatingMath.addInt(acc.requests, max(0, src.requests))
            acc.measuredRequests = SaturatingMath.addInt(acc.measuredRequests, max(0, src.measuredRequests))
            acc.excludedRequests = SaturatingMath.addInt(acc.excludedRequests, max(0, src.excludedRequests))
            acc.totalTokens = SaturatingMath.add(acc.totalTokens, max(0, src.totalTokens))
            acc.splits.append(src.tokenSplit)
            acc.tableFields.formIntersection(src.tableFields)
            acc.totalCacheRead = SaturatingMath.add(acc.totalCacheRead, src.cacheReadTokens)
            acc.cacheWriteTokens = SaturatingMath.add(acc.cacheWriteTokens, src.cacheWriteTokens)
            acc.cachePairs.append((src.cacheReadTokens, src.cacheObservedInputTokens))
            if let cost = src.estimatedCostUsd, cost.isFinite, cost >= 0 {
                acc.estimatedCostUsd = (acc.estimatedCostUsd ?? 0) + cost
            }
            acc.supplementedCostUsd += max(0, src.supplementedCostUsd)
            if let actual = src.actualSpendUsd, actual.isFinite, actual >= 0 {
                acc.actualSpendUsd = (acc.actualSpendUsd ?? 0) + actual
            }
            acc.unpricedTokens = SaturatingMath.add(acc.unpricedTokens, max(0, src.unpricedTokens))
            acc.isFree = acc.isFree && srcFree

            if let timing = UsageTimingHelper.effectiveThroughputTiming(
                timedOutputTokens: src.timedOutputTokens,
                timedDurationMs: src.timedDurationMs,
                outputTokens: src.outputTokens,
                requests: src.requests,
                throughputTokensPerSec: src.throughputTokensPerSec
            ) {
                acc.timings.append(timing)
            }
            map[key] = acc
        }

        return order.compactMap { map[$0] }.map { acc in
            let safeFallback = TextSanitizer.sanitize(fallbackCanonicalID)
            let cacheSummary = UsageMerger.mergeCacheMetrics(
                acc.cachePairs,
                fallbackCacheRead: acc.totalCacheRead
            )
            return OverviewBreakdownSource(
                id: "src:\(safeFallback):\(acc.rawProviderKey):\(acc.canonicalModel)",
                providerKey: acc.providerKey,
                rawProviderKey: acc.rawProviderKey,
                displayName: "\(acc.providerTitle) · \(acc.canonicalModel)",
                canonicalModel: acc.canonicalModel,
                requests: acc.requests,
                measuredRequests: acc.measuredRequests,
                excludedRequests: acc.excludedRequests,
                totalTokens: acc.totalTokens,
                tokenSplit: UsageTokenSplit.sum(acc.splits),
                tableFields: acc.tableFields,
                totalCacheReadTokens: acc.totalCacheRead,
                cacheReadTokens: cacheSummary.cacheReadTokens,
                cacheWriteTokens: acc.cacheWriteTokens,
                cacheObservedInputTokens: cacheSummary.cacheObservedInputTokens,
                shareRatio: grandTotalTokens > 0 ? Double(acc.totalTokens) / Double(grandTotalTokens) : 0.0,
                estimatedCostUsd: acc.estimatedCostUsd,
                supplementedCostUsd: acc.supplementedCostUsd,
                actualSpendUsd: acc.actualSpendUsd,
                unpricedTokens: acc.unpricedTokens,
                throughputTokensPerSec: UsageMerger.weightedThroughput(acc.timings),
                isFree: acc.isFree
            )
        }
        .sorted { ($0.totalTokens, $0.requests) > ($1.totalTokens, $1.requests) }
    }

    private static func buildProviderBreakdownRows(
        ocxProviders: [UsageProviderRow],
        codexAgg: CodexAggregate,
        claudeAgg: ClaudeAggregate,
        agyAgg: AgyAggregate,
        grandTotalTokens: Int64
    ) -> [OverviewBreakdownRow] {
        var allProviders = ocxProviders
        if codexAgg.requests > 0 || codexAgg.totalTokens > 0 {
            allProviders.append(UsageProviderRow(
                provider: ProviderID(rawValue: "codex-native"),
                requests: codexAgg.requests,
                measuredRequests: codexAgg.requests,
                excludedRequests: codexAgg.unpricedRequests,
                inputTokens: codexAgg.inputTokensIncludingCache,
                outputTokens: codexAgg.outputTokens,
                cacheReadInputTokens: codexAgg.cacheReadTokens,
                cacheCreationInputTokens: codexAgg.cacheWriteTokens,
                excludedCacheCreationTokens: codexAgg.cacheWriteTokens,
                cacheObservedInputTokens: codexAgg.inputTokensIncludingCache > 0 ? codexAgg.inputTokensIncludingCache : nil,
                totalTokens: codexAgg.totalTokens,
                cacheHitRate: nil,
                throughputTokensPerSec: nil,
                timedOutputTokens: 0,
                timedDurationMs: 0,
                shareRatio: 0,
                estimatedCostUsd: codexAgg.estimatedCostUsd,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: codexAgg.unpricedTokens
            ))
        }
        if claudeAgg.totalTokens > 0 {
            allProviders.append(UsageProviderRow(
                provider: ProviderID(rawValue: "claude-code"),
                requests: 0,
                measuredRequests: 0,
                tableFields: [.tokens, .split, .cacheRead, .cacheWrite],
                excludedRequests: 0,
                inputTokens: claudeAgg.inputTokensIncludingCache,
                outputTokens: claudeAgg.outputTokens,
                cacheReadInputTokens: claudeAgg.cacheReadTokens,
                cacheCreationInputTokens: claudeAgg.cacheWriteTokens,
                excludedCacheCreationTokens: 0,
                cacheObservedInputTokens: claudeAgg.inputTokensIncludingCache > 0 ? claudeAgg.inputTokensIncludingCache : nil,
                totalTokens: claudeAgg.totalTokens,
                cacheHitRate: nil,
                throughputTokensPerSec: nil,
                timedOutputTokens: 0,
                timedDurationMs: 0,
                shareRatio: 0,
                estimatedCostUsd: claudeAgg.estimatedCostUsd,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: claudeAgg.unpricedTokens
            ))
        }
        if agyAgg.steps > 0 || agyAgg.totalTokens > 0 {
            allProviders.append(UsageProviderRow(
                provider: ProviderID(rawValue: "agy"),
                requests: agyAgg.steps,
                measuredRequests: agyAgg.steps,
                excludedRequests: agyAgg.unpricedSteps,
                inputTokens: agyAgg.inputTokensIncludingCache,
                outputTokens: agyAgg.outputTokens,
                cacheReadInputTokens: agyAgg.cacheReadTokens,
                cacheCreationInputTokens: agyAgg.cacheWriteTokens,
                excludedCacheCreationTokens: agyAgg.cacheWriteTokens,
                cacheObservedInputTokens: agyAgg.inputTokensIncludingCache > 0 ? agyAgg.inputTokensIncludingCache : nil,
                totalTokens: agyAgg.totalTokens,
                cacheHitRate: nil,
                throughputTokensPerSec: agyAgg.throughputTokensPerSec,
                timedOutputTokens: agyAgg.timedOutputTokens,
                timedDurationMs: agyAgg.timedDurationMs,
                shareRatio: 0,
                estimatedCostUsd: agyAgg.estimatedCostUsd,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: agyAgg.unpricedTokens
            ))
        }

        if Task.isCancelled { return [] }
        let providerSplits = Dictionary(grouping: allProviders) { ModelCanonicalizer.canonicalProviderKey($0.provider) }
        let merged = UsageMerger.mergeProviders(allProviders)
        if Task.isCancelled { return [] }
        return merged.map { prov in
            let providerRows = providerSplits[prov.key] ?? []
            let safeKey = TextSanitizer.sanitize(prov.key)
            let safeDisplay = TextSanitizer.sanitize(prov.displayName)
            let rawKeys = Set(prov.rawProviders.map { $0.lowercased() })
            let rawDetail = TextSanitizer.sanitize(
                prov.rawProviders.map {
                    ModelCanonicalizer.providerDisplayName(forKey: $0, locale: Locale(identifier: "en"))
                }.joined(separator: " + ")
            )
            return OverviewBreakdownRow(
                id: "provider:\(safeKey)",
                key: safeKey,
                displayName: safeDisplay,
                subtitle: rawDetail != safeDisplay ? rawDetail : nil,
                rawProviderKeys: prov.rawProviders,
                family: prov.key == "splash-local" ? .qwen : nil,
                logoKey: logoKey(forProviderKey: prov.key),
                isAmbiguous: false,
                isUnclassified: prov.key == "unknown" || prov.key.isEmpty,
                isFree: !rawKeys.isEmpty && rawKeys.allSatisfy { $0 == "opencode-free" || $0 == "splash-local" },
                shareRatio: grandTotalTokens > 0 ? Double(prov.totalTokens) / Double(grandTotalTokens) : 0.0,
                totalTokens: prov.totalTokens,
                tokenSplit: UsageTokenSplit.sum(providerRows.map { row in
                    guard row.tableFields.contains(.split) else { return nil }
                    return UsageTokenSplit(
                        input: row.inputTokens, output: row.outputTokens, total: row.totalTokens,
                        cacheRead: row.cacheReadInputTokens, cacheWrite: row.cacheCreationInputTokens,
                        excludedCacheWrite: row.excludedCacheCreationTokens
                    )
                }),
                tableFields: providerRows.reduce(UsageTableFields.all) { $0.intersection($1.tableFields) },
                totalCacheReadTokens: providerRows.reduce(0) { SaturatingMath.add($0, max(0, $1.cacheReadInputTokens)) },
                cacheReadTokens: prov.cacheReadTokens,
                cacheWriteTokens: prov.cacheWriteTokens,
                cacheObservedInputTokens: prov.cacheObservedInputTokens,
                estimatedCostUsd: prov.estimatedCostUsd,
                supplementedCostUsd: prov.supplementedCostUsd,
                actualSpendUsd: prov.actualSpendUsd,
                unpricedTokens: prov.unpricedTokens,
                excludedRequests: prov.excludedRequests,
                requests: prov.requests,
                measuredRequests: prov.measuredRequests,
                throughputTokensPerSec: prov.throughputTokensPerSec
            )
        }
        .sorted {
            ($0.totalTokens, $0.requests, $1.id) > ($1.totalTokens, $1.requests, $0.id)
        }
    }

    private static func buildAccountBreakdownRows(
        ocxAccounts: [UsageAccountRow],
        grandTotalTokens: Int64
    ) -> [OverviewBreakdownRow] {
        ocxAccounts.map { acct in
            let safeLabel = TextSanitizer.sanitize(acct.accountLogLabel)
            let cacheRead = max(0, acct.cacheReadInputTokens ?? 0)
            let cacheWrite = max(0, acct.cacheCreationInputTokens ?? 0)
            let split = acct.tableFields.contains(.split) ? UsageTokenSplit(
                input: acct.inputTokens, output: acct.outputTokens, total: acct.totalTokens,
                cacheRead: cacheRead, cacheWrite: cacheWrite
            ) : nil
            let observedInput: Int64? = {
                guard let inputTokens = split?.input ?? acct.inputTokens, inputTokens > 0, acct.tableFields.contains(.cacheRead) else {
                    return nil
                }
                return inputTokens
            }()
            return OverviewBreakdownRow(
                id: "account:\(acct.id)",
                key: acct.id,
                displayName: safeLabel,
                subtitle: nil,
                family: nil,
                logoKey: nil,
                isAmbiguous: acct.isAmbiguous,
                isUnclassified: false,
                isFree: false,
                shareRatio: grandTotalTokens > 0 ? Double(acct.totalTokens) / Double(grandTotalTokens) : 0.0,
                totalTokens: acct.totalTokens,
                tokenSplit: split,
                tableFields: acct.tableFields,
                cacheReadTokens: cacheRead,
                cacheWriteTokens: cacheWrite,
                cacheObservedInputTokens: observedInput,
                estimatedCostUsd: acct.estimatedCostUsd,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: acct.unpricedTokens,
                excludedRequests: acct.excludedRequests,
                requests: acct.requests,
                measuredRequests: acct.measuredAttempts,
                throughputTokensPerSec: acct.throughputTokensPerSec
            )
        }
        .sorted {
            ($0.totalTokens, $0.requests, $1.id) > ($1.totalTokens, $1.requests, $0.id)
        }
    }

    private static func buildAppBreakdownRows(
        ocxApps: [UsageAppRow],
        localClaude: ClientCounts,
        codexAgg: CodexAggregate,
        claudeAgg: ClaudeAggregate,
        agyAgg: AgyAggregate,
        grandTotalTokens: Int64
    ) -> [OverviewBreakdownRow] {
        var rows: [OverviewBreakdownRow] = ocxApps.map { app in
            let normalizedClient = TextSanitizer.sanitize(app.client.trimmingCharacters(in: .whitespacesAndNewlines)).lowercased()
            return OverviewBreakdownRow(
                id: "app:\(app.id)",
                key: normalizedClient,
                displayName: displayName(forAppClient: app.client),
                subtitle: nil,
                family: nil,
                logoKey: logoKey(forAppClient: normalizedClient),
                isAmbiguous: false,
                isUnclassified: normalizedClient == "unclassified" || normalizedClient == "unknown",
                isFree: app.client == "Splash" && app.estimatedCostUsd == 0,
                shareRatio: grandTotalTokens > 0 ? Double(app.totalTokens) / Double(grandTotalTokens) : 0.0,
                totalTokens: app.totalTokens,
                tableFields: app.tableFields,
                cacheReadTokens: 0,
                cacheWriteTokens: 0,
                cacheObservedInputTokens: nil,
                estimatedCostUsd: app.estimatedCostUsd,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: app.unpricedTokens,
                excludedRequests: app.excludedRequests,
                requests: app.requests,
                measuredRequests: app.measuredRequests,
                throughputTokensPerSec: app.throughputTokensPerSec
            )
        }

        if codexAgg.requests > 0 || codexAgg.totalTokens > 0 {
            rows.append(OverviewBreakdownRow(
                id: "app:codex-native",
                key: "codex-native",
                displayName: "Codex",
                subtitle: nil,
                family: nil,
                logoKey: "codex",
                isAmbiguous: false,
                isUnclassified: false,
                isFree: false,
                shareRatio: grandTotalTokens > 0 ? Double(codexAgg.totalTokens) / Double(grandTotalTokens) : 0.0,
                totalTokens: codexAgg.totalTokens,
                tableFields: [.requests, .metered, .tokens, .cacheRead, .cacheWrite],
                cacheReadTokens: max(0, codexAgg.cacheReadTokens),
                cacheWriteTokens: max(0, codexAgg.cacheWriteTokens),
                cacheObservedInputTokens: codexAgg.inputTokensIncludingCache > 0 ? codexAgg.inputTokensIncludingCache : nil,
                estimatedCostUsd: codexAgg.estimatedCostUsd,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: codexAgg.unpricedTokens,
                excludedRequests: codexAgg.unpricedRequests,
                requests: codexAgg.requests,
                measuredRequests: codexAgg.requests,
                throughputTokensPerSec: nil
            ))
        }

        let claudeTotal = SaturatingMath.add(claudeAgg.totalTokens, localClaude.total)
        if claudeTotal > 0 {
            let observed = SaturatingMath.add(claudeAgg.inputTokensIncludingCache, localClaude.observed)
            rows.append(OverviewBreakdownRow(
                id: "app:claude-code-local",
                key: "claude-code",
                displayName: "Claude Code",
                subtitle: nil,
                family: nil,
                logoKey: "claude",
                isAmbiguous: false,
                isUnclassified: false,
                isFree: false,
                shareRatio: grandTotalTokens > 0 ? Double(claudeTotal) / Double(grandTotalTokens) : 0.0,
                totalTokens: claudeTotal,
                tableFields: claudeAgg.totalTokens > 0 ? [.tokens, .cacheRead, .cacheWrite]
                    : [.requests, .metered, .tokens, .cacheRead, .cacheWrite],
                cacheReadTokens: SaturatingMath.add(claudeAgg.cacheReadTokens, localClaude.read),
                cacheWriteTokens: SaturatingMath.add(claudeAgg.cacheWriteTokens, localClaude.write),
                cacheObservedInputTokens: observed > 0 ? observed : nil,
                estimatedCostUsd: sumOfCosts([claudeAgg.estimatedCostUsd, localClaude.cost]),
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: SaturatingMath.add(claudeAgg.unpricedTokens, localClaude.unpriced),
                excludedRequests: localClaude.unpricedRequests,
                requests: localClaude.requests,
                measuredRequests: localClaude.requests,
                throughputTokensPerSec: nil
            ))
        }

        if agyAgg.steps > 0 || agyAgg.totalTokens > 0 {
            rows.append(OverviewBreakdownRow(
                id: "app:agy",
                key: "agy",
                displayName: "agy",
                subtitle: nil,
                family: nil,
                logoKey: "antigravity",
                isAmbiguous: false,
                isUnclassified: false,
                isFree: false,
                shareRatio: grandTotalTokens > 0 ? Double(agyAgg.totalTokens) / Double(grandTotalTokens) : 0.0,
                totalTokens: agyAgg.totalTokens,
                tableFields: [.requests, .metered, .tokens, .cacheRead, .cacheWrite],
                cacheReadTokens: max(0, agyAgg.cacheReadTokens),
                cacheWriteTokens: max(0, agyAgg.cacheWriteTokens),
                cacheObservedInputTokens: agyAgg.inputTokensIncludingCache > 0 ? agyAgg.inputTokensIncludingCache : nil,
                estimatedCostUsd: agyAgg.estimatedCostUsd,
                supplementedCostUsd: 0,
                actualSpendUsd: nil,
                unpricedTokens: agyAgg.unpricedTokens,
                excludedRequests: agyAgg.unpricedSteps,
                requests: agyAgg.steps,
                measuredRequests: agyAgg.steps,
                throughputTokensPerSec: agyAgg.throughputTokensPerSec
            ))
        }

        return rows.sorted {
            ($0.totalTokens, $0.requests, $1.id) > ($1.totalTokens, $1.requests, $0.id)
        }
    }

    private static func sumOfCosts(_ costs: [Double?]) -> Double? {
        let present = costs.compactMap { $0 }.filter { $0.isFinite && $0 >= 0 }
        return present.isEmpty ? nil : present.reduce(0, +)
    }

    private static func displayName(forAppClient client: String) -> String {
        let trimmed = TextSanitizer.sanitize(client.trimmingCharacters(in: .whitespacesAndNewlines))
        switch trimmed.lowercased() {
        case "unclassified": return ModelCanonicalizer.unclassifiedID
        case "unknown", "": return "unknown"
        case "codex": return "Codex"
        case "claude", "claude-code", "claude_code": return "Claude Code"
        case "cursor": return "Cursor"
        case "agy": return "agy"
        case "ocx": return "OpenCodex"
        default: return trimmed
        }
    }

    private static func logoKey(forProviderKey key: String) -> String? {
        switch key.lowercased() {
        case "anthropic", "anthropic2", "anthropic-native", "claude-project", "claude-desktop": return "claude"
        case "splash-local", "open-code", "pi-agent", "cc-switch", "vs-code": return key
        case "openai": return "codex"
        case "google-antigravity", "antigravity", "agy": return "antigravity"
        case "cursor": return "grokBuild"
        default: return nil
        }
    }

    private static func logoKey(forAppClient client: String) -> String? {
        switch client.lowercased() {
        case "codex": return "codex"
        case "claude", "claude-code", "claude_code", "claude desktop": return "claude"
        case "splash": return "splash"
        case "opencode": return "open-code"
        case "pi": return "pi-agent"
        case "cc switch": return "cc-switch"
        case "vs code": return "vs-code"
        case "agy", "antigravity": return "antigravity"
        case "cursor": return "grokBuild"
        case "ocx": return "ocx"
        default: return nil
        }
    }
}
