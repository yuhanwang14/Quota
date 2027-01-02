import CryptoKit
import Foundation
import QuotaShared

enum UsageRowID {
    static func baseID(from rawLabel: String?, fallback: String = "unknown") -> String {
        let trimmed = rawLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let input = trimmed.isEmpty ? fallback : trimmed
        let digest = SHA256.hash(data: Data(input.utf8))
        let hex = digest.prefix(6).map { String(format: "%02x", $0) }.joined()
        return "id-\(hex)"
    }

    static func makeUniqueIDs<T>(
        for items: [T],
        rawLabel: (T) -> String?,
        fallback: String = "unknown"
    ) -> [String] {
        var seenCounts: [String: Int] = [:]
        var usedIDs: Set<String> = []
        return items.map { item in
            let base = baseID(from: rawLabel(item), fallback: fallback)
            return uniqueCandidate(base: base, seenCounts: &seenCounts, usedIDs: &usedIDs)
        }
    }

    static func isHashedRowID(_ id: String) -> Bool {
        let base = id.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? id
        guard base.hasPrefix("id-") else { return false }
        let hex = base.dropFirst(3)
        guard hex.count == 12 || hex.count == 16 else { return false }
        return hex.allSatisfy { ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") }
    }

    static func disambiguateIDs(_ ids: [String]) -> [String] {
        var seenCounts: [String: Int] = [:]
        var usedIDs: Set<String> = []
        return ids.map { base in
            uniqueCandidate(base: base, seenCounts: &seenCounts, usedIDs: &usedIDs)
        }
    }

    private static func uniqueCandidate(
        base: String,
        seenCounts: inout [String: Int],
        usedIDs: inout Set<String>
    ) -> String {
        var count = (seenCounts[base] ?? 0) + 1
        var candidate = count == 1 ? base : "\(base)#\(count)"
        while !usedIDs.insert(candidate).inserted {
            count += 1
            candidate = "\(base)#\(count)"
        }
        seenCounts[base] = count
        return candidate
    }
}

public enum UsageRange: String, CaseIterable, Codable, Sendable {
    case today = "today"
    case sevenDays = "7d"
    case thirtyDays = "30d"
    case all = "all"

    var dayCount: Int? {
        switch self {
        case .today: 1
        case .sevenDays: 7
        case .thirtyDays: 30
        case .all: nil
        }
    }

    func start(endingAt date: Date, timeZone: TimeZone) -> Date? {
        guard let dayCount else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let day = calendar.date(byAdding: .day, value: 1 - dayCount, to: date) else { return nil }
        return calendar.startOfDay(for: day)
    }

    public var localizedTitle: LocalizedStringResource {
        switch self {
        case .today: return CoreL10n.resource("usage.range.today", defaultValue: "Today")
        case .sevenDays: return CoreL10n.resource("usage.range.seven_days", defaultValue: "7 Days")
        case .thirtyDays: return CoreL10n.resource("usage.range.thirty_days", defaultValue: "30 Days")
        case .all: return CoreL10n.resource("usage.range.all", defaultValue: "All")
        }
    }

    public func displayTitle(locale: Locale) -> String {
        AppLocalization.string(localizedTitle, locale: locale)
    }

    public var displayTitle: String {
        displayTitle(locale: .current)
    }
}

public enum UsageSurface: String, CaseIterable, Codable, Sendable {
    case all
    case codex
    case claude
    case grok
}

enum TokenCacheMath {
    static func inputIncludingCache(
        input: Int64, output: Int64, total: Int64,
        cacheRead: Int64, cacheWrite: Int64, excludedCacheWrite: Int64 = 0
    ) -> Int64 {
        let input = max(0, input)
        let base = SaturatingMath.add(input, max(0, output))
        let writes = SaturatingMath.clampedSub(cacheWrite, excludedCacheWrite)
        let cache = SaturatingMath.add(max(0, cacheRead), writes)
        guard cache > 0, total > base,
              SaturatingMath.clampedSub(total, base) >= SaturatingMath.clampedSub(cache, 1) else { return input }
        return SaturatingMath.add(input, cache)
    }

    static func hasCacheObservation(
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadInputTokens: Int64,
        cacheCreationInputTokens: Int64,
        cacheObservedInputTokens: Int64?,
        rawRate: Double?,
        totalTokens: Int64
    ) -> Bool {
        let inp = max(0, inputTokens)
        let out = max(0, outputTokens)
        let cacheRead = max(0, cacheReadInputTokens)
        let cacheCreate = max(0, cacheCreationInputTokens)
        let tot = max(0, totalTokens)
        if inp == 0,
           out == 0,
           cacheRead == 0,
           cacheCreate == 0,
           tot == 0 {
            return true
        }
        if let observed = cacheObservedInputTokens, observed > 0 {
            return true
        }
        if cacheRead > 0 || cacheCreate > 0 {
            return true
        }
        if let rawRate, rawRate.isFinite {
            return true
        }
        return false
    }

    static func nonCachedInputTokens(
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadInputTokens: Int64,
        cacheCreationInputTokens: Int64,
        excludedCacheCreationTokens: Int64 = 0,
        cacheObservedInputTokens: Int64?,
        rawRate: Double?,
        totalTokens: Int64
    ) -> Int64? {
        guard hasCacheObservation(
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheReadInputTokens: cacheReadInputTokens,
            cacheCreationInputTokens: cacheCreationInputTokens,
            cacheObservedInputTokens: cacheObservedInputTokens,
            rawRate: rawRate,
            totalTokens: totalTokens
        ) else {
            return nil
        }

        let nonNegInput = max(Int64(0), inputTokens)
        let nonNegOutput = max(Int64(0), outputTokens)
        let nonNegTotal = max(Int64(0), totalTokens)
        let effectiveCacheCreation = SaturatingMath.clampedSub(cacheCreationInputTokens, excludedCacheCreationTokens)
        let cacheSum = SaturatingMath.add(max(0, cacheReadInputTokens), effectiveCacheCreation)
        guard cacheSum > 0 else { return nonNegInput }

        let baseSum = SaturatingMath.add(nonNegInput, nonNegOutput)
        if nonNegTotal > baseSum && SaturatingMath.clampedSub(nonNegTotal, baseSum) >= SaturatingMath.clampedSub(cacheSum, 1) {
            return nonNegInput
        }
        if nonNegInput < cacheSum && nonNegTotal >= baseSum {
            return nonNegInput
        }
        return SaturatingMath.clampedSub(nonNegInput, cacheSum)
    }

    static func cacheHitRate(
        rawRate: Double?,
        cacheReadInputTokens: Int64,
        cacheObservedInputTokens: Int64?
    ) -> Double? {
        if let rawRate, rawRate.isFinite {
            return rawRate
        }
        return cacheHitRate(
            cacheReadTokens: cacheReadInputTokens,
            cacheObservedInputTokens: cacheObservedInputTokens
        )
    }

    static func cacheHitRate(
        cacheReadTokens: Int64,
        cacheObservedInputTokens: Int64?
    ) -> Double? {
        guard let observed = cacheObservedInputTokens, observed > 0 else { return nil }
        return min(1.0, max(0.0, Double(max(0, cacheReadTokens)) / Double(observed)))
    }
}

public enum UsageTimingHelper {
    public static let thirtyDaysMs: Double = 30.0 * 86_400.0 * 1000.0
    private static let maxReasonableMsCap: Double = Double(Int64.max).nextDown

    public static func effectiveThroughputTiming(
        timedOutputTokens: Int64,
        timedDurationMs: Int64,
        outputTokens: Int64,
        requests: Int,
        throughputTokensPerSec: Double?
    ) -> (output: Double, durationSeconds: Double)? {
        if timedOutputTokens > 0 && timedDurationMs > 0 {
            return (Double(timedOutputTokens), Double(timedDurationMs) / 1000.0)
        }
        return backcalculatedTiming(
            outputTokens: outputTokens,
            requests: requests,
            throughputTokensPerSec: throughputTokensPerSec
        )
    }

    public static func backcalculatedTiming(
        outputTokens: Int64,
        requests: Int,
        throughputTokensPerSec: Double?
    ) -> (output: Double, durationSeconds: Double)? {
        guard let speed = throughputTokensPerSec,
              speed.isFinite,
              speed > 0,
              outputTokens > 0 else {
            return nil
        }
        let out = Double(outputTokens)
        let durationSeconds = out / speed
        let durationMs = durationSeconds * 1000.0
        let upperMs = min(maxReasonableMsCap, thirtyDaysMs * Double(max(1, requests)))
        guard durationSeconds.isFinite,
              durationSeconds > 0,
              durationMs.isFinite,
              durationMs > 0,
              durationMs <= upperMs else {
            return nil
        }
        return (out, durationSeconds)
    }
}

public struct UsageSummary: Equatable, Codable, Sendable {
    public let requests: Int
    public let measuredRequests: Int
    public let reportedRequests: Int
    public let estimatedRequests: Int
    public let unreportedRequests: Int
    public let unsupportedRequests: Int
    public let hasReportedRequests: Bool
    public let hasEstimatedRequests: Bool
    public let hasUnreportedRequests: Bool
    public let hasUnsupportedRequests: Bool
    public let excludedRequests: Int
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cachedInputTokens: Int64
    public let cacheCreationInputTokens: Int64
    public let excludedCacheCreationTokens: Int64
    public let cacheObservedInputTokens: Int64?
    public let reasoningOutputTokens: Int64
    public let totalTokens: Int64
    public let coverageRatio: Double
    public let estimatedCostUsd: Double?
    public let ocxNativeCostUsd: Double?
    public let supplementedCostUsd: Double
    public let agyEstimatedCostUsd: Double?
    public let actualSpendUsd: Double?
    public let hasInvalidCost: Bool
    public let unpricedTokens: Int64
    public let throughputOutputTokens: Int64
    public let throughputDurationMs: Int64
    public let throughputTokensPerSec: Double?
    public let rawCacheHitRate: Double?

    public init(
        requests: Int,
        measuredRequests: Int,
        reportedRequests: Int = 0,
        estimatedRequests: Int = 0,
        unreportedRequests: Int,
        unsupportedRequests: Int = 0,
        hasReportedRequests: Bool = true,
        hasEstimatedRequests: Bool = true,
        hasUnreportedRequests: Bool = true,
        hasUnsupportedRequests: Bool = true,
        excludedRequests: Int = 0,
        inputTokens: Int64,
        outputTokens: Int64,
        cachedInputTokens: Int64,
        cacheCreationInputTokens: Int64,
        excludedCacheCreationTokens: Int64 = 0,
        cacheObservedInputTokens: Int64? = nil,
        reasoningOutputTokens: Int64,
        totalTokens: Int64,
        coverageRatio: Double,
        estimatedCostUsd: Double? = nil,
        ocxNativeCostUsd: Double? = nil,
        supplementedCostUsd: Double = 0,
        agyEstimatedCostUsd: Double? = nil,
        actualSpendUsd: Double? = nil,
        hasInvalidCost: Bool = false,
        unpricedTokens: Int64 = 0,
        throughputOutputTokens: Int64 = 0,
        throughputDurationMs: Int64 = 0,
        throughputTokensPerSec: Double? = nil,
        rawCacheHitRate: Double? = nil
    ) {
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.reportedRequests = reportedRequests
        self.estimatedRequests = estimatedRequests
        self.unreportedRequests = unreportedRequests
        self.unsupportedRequests = unsupportedRequests
        self.hasReportedRequests = hasReportedRequests
        self.hasEstimatedRequests = hasEstimatedRequests
        self.hasUnreportedRequests = hasUnreportedRequests
        self.hasUnsupportedRequests = hasUnsupportedRequests
        self.excludedRequests = excludedRequests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedInputTokens = cachedInputTokens
        self.cacheCreationInputTokens = cacheCreationInputTokens
        self.excludedCacheCreationTokens = excludedCacheCreationTokens
        self.cacheObservedInputTokens = cacheObservedInputTokens
        self.reasoningOutputTokens = reasoningOutputTokens
        self.totalTokens = totalTokens
        self.coverageRatio = coverageRatio
        self.estimatedCostUsd = estimatedCostUsd
        self.ocxNativeCostUsd = ocxNativeCostUsd
        self.supplementedCostUsd = supplementedCostUsd
        self.agyEstimatedCostUsd = agyEstimatedCostUsd
        self.actualSpendUsd = actualSpendUsd
        self.hasInvalidCost = hasInvalidCost
        self.unpricedTokens = unpricedTokens
        self.throughputOutputTokens = throughputOutputTokens
        self.throughputDurationMs = throughputDurationMs
        self.throughputTokensPerSec = throughputTokensPerSec
        self.rawCacheHitRate = rawCacheHitRate
    }

    private enum CodingKeys: String, CodingKey {
        case requests
        case measuredRequests
        case reportedRequests
        case estimatedRequests
        case unreportedRequests
        case unsupportedRequests
        case hasReportedRequests
        case hasEstimatedRequests
        case hasUnreportedRequests
        case hasUnsupportedRequests
        case excludedRequests
        case inputTokens
        case outputTokens
        case cachedInputTokens
        case cacheCreationInputTokens
        case excludedCacheCreationTokens
        case cacheObservedInputTokens
        case reasoningOutputTokens
        case totalTokens
        case coverageRatio
        case estimatedCostUsd
        case ocxNativeCostUsd
        case supplementedCostUsd
        case agyEstimatedCostUsd
        case actualSpendUsd
        case hasInvalidCost
        case unpricedTokens
        case throughputOutputTokens
        case throughputDurationMs
        case throughputTokensPerSec
        case rawCacheHitRate
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let requests = try c.decode(Int.self, forKey: .requests)
        self.requests = requests
        self.measuredRequests = try c.decode(Int.self, forKey: .measuredRequests)

        let decodedReported = try c.decodeIfPresent(Int.self, forKey: .reportedRequests)
        let decodedEstimated = try c.decodeIfPresent(Int.self, forKey: .estimatedRequests)
        let decodedUnreported = try c.decodeIfPresent(Int.self, forKey: .unreportedRequests)
        let decodedUnsupported = try c.decodeIfPresent(Int.self, forKey: .unsupportedRequests)

        let explicitHasReported = try c.decodeIfPresent(Bool.self, forKey: .hasReportedRequests)
        let explicitHasEstimated = try c.decodeIfPresent(Bool.self, forKey: .hasEstimatedRequests)
        let explicitHasUnreported = try c.decodeIfPresent(Bool.self, forKey: .hasUnreportedRequests)
        let explicitHasUnsupported = try c.decodeIfPresent(Bool.self, forKey: .hasUnsupportedRequests)

        let rep = decodedReported ?? 0
        let est = decodedEstimated ?? 0
        let unrep = decodedUnreported ?? 0
        let unsup = decodedUnsupported ?? 0
        let knownSum = SaturatingMath.addInt(
            SaturatingMath.addInt(max(0, rep), max(0, est)),
            SaturatingMath.addInt(max(0, unrep), max(0, unsup))
        )
        let legacyIncomplete = (explicitHasReported == nil) && requests > 0 && knownSum < requests

        self.reportedRequests = rep
        self.estimatedRequests = est
        self.unreportedRequests = unrep
        self.unsupportedRequests = unsup
        self.hasReportedRequests = explicitHasReported ?? (decodedReported != nil && !(legacyIncomplete && rep == 0))
        self.hasEstimatedRequests = explicitHasEstimated ?? (decodedEstimated != nil && !(legacyIncomplete && est == 0))
        self.hasUnreportedRequests = explicitHasUnreported ?? (decodedUnreported != nil && !(legacyIncomplete && unrep == 0))
        self.hasUnsupportedRequests = explicitHasUnsupported ?? (decodedUnsupported != nil && !(legacyIncomplete && unsup == 0))

        self.excludedRequests = try c.decodeIfPresent(Int.self, forKey: .excludedRequests) ?? 0
        self.inputTokens = try c.decode(Int64.self, forKey: .inputTokens)
        self.outputTokens = try c.decode(Int64.self, forKey: .outputTokens)
        self.cachedInputTokens = try c.decode(Int64.self, forKey: .cachedInputTokens)
        self.cacheCreationInputTokens = try c.decode(Int64.self, forKey: .cacheCreationInputTokens)
        self.excludedCacheCreationTokens = try c.decodeIfPresent(Int64.self, forKey: .excludedCacheCreationTokens) ?? 0
        self.cacheObservedInputTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheObservedInputTokens)
        self.reasoningOutputTokens = try c.decode(Int64.self, forKey: .reasoningOutputTokens)
        self.totalTokens = try c.decode(Int64.self, forKey: .totalTokens)
        self.coverageRatio = try c.decode(Double.self, forKey: .coverageRatio)
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.ocxNativeCostUsd = try c.decodeIfPresent(Double.self, forKey: .ocxNativeCostUsd)
        self.supplementedCostUsd = try c.decodeIfPresent(Double.self, forKey: .supplementedCostUsd) ?? 0
        self.agyEstimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .agyEstimatedCostUsd)
        self.actualSpendUsd = try c.decodeIfPresent(Double.self, forKey: .actualSpendUsd)
        self.hasInvalidCost = try c.decodeIfPresent(Bool.self, forKey: .hasInvalidCost) ?? false
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.throughputOutputTokens = try c.decodeIfPresent(Int64.self, forKey: .throughputOutputTokens) ?? 0
        self.throughputDurationMs = try c.decodeIfPresent(Int64.self, forKey: .throughputDurationMs) ?? 0
        self.throughputTokensPerSec = try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec)
        self.rawCacheHitRate = try c.decodeIfPresent(Double.self, forKey: .rawCacheHitRate)
    }

    public var effectiveThroughputTiming: (output: Double, durationSeconds: Double)? {
        if throughputOutputTokens > 0 && throughputDurationMs > 0 {
            return (Double(throughputOutputTokens), Double(throughputDurationMs) / 1000.0)
        }
        return nil
    }

    public var nonCachedInputTokens: Int64? {
        TokenCacheMath.nonCachedInputTokens(
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheReadInputTokens: cachedInputTokens,
            cacheCreationInputTokens: cacheCreationInputTokens,
            excludedCacheCreationTokens: excludedCacheCreationTokens,
            cacheObservedInputTokens: cacheObservedInputTokens,
            rawRate: rawCacheHitRate,
            totalTokens: totalTokens
        )
    }

    public var nonCachedTotalTokens: Int64? {
        nonCachedInputTokens.map { SaturatingMath.add($0, max(0, outputTokens)) }
    }

    public var cacheHitRate: Double? {
        TokenCacheMath.cacheHitRate(
            rawRate: rawCacheHitRate,
            cacheReadInputTokens: cachedInputTokens,
            cacheObservedInputTokens: cacheObservedInputTokens
        )
    }
}

public struct UsageTruncationFlags: Equatable, Codable, Sendable {
    public let historyTruncated: Bool
    public let entriesTruncated: Bool
    public let entriesDropped: Int
    public let usageIncomplete: Bool
    public let usageIncompleteReason: String?

    public init(
        historyTruncated: Bool = false,
        entriesTruncated: Bool = false,
        entriesDropped: Int = 0,
        usageIncomplete: Bool = false,
        usageIncompleteReason: String? = nil
    ) {
        self.historyTruncated = historyTruncated
        self.entriesTruncated = entriesTruncated
        self.entriesDropped = entriesDropped
        self.usageIncomplete = usageIncomplete
        self.usageIncompleteReason = usageIncompleteReason
    }

    public var isAnyTruncated: Bool {
        historyTruncated || entriesTruncated || entriesDropped > 0 || usageIncomplete
    }
}

public struct UsageDayPoint: Identifiable, Equatable, Codable, Sendable {
    public var id: String { date }
    public let date: String
    public let requests: Int
    public let measuredRequests: Int
    public let reportedRequests: Int
    public let hasReportedRequests: Bool
    public let totalTokens: Int64
    public let nonCachedTokens: Int64?
    public let estimatedCostUsd: Double?
    public let ocxNativeCostUsd: Double?
    public let supplementedCostUsd: Double
    public let actualSpendUsd: Double?
    public let hasInvalidCost: Bool
    public let unpricedTokens: Int64
    public let models: [UsageModelRow]

    public init(
        date: String,
        requests: Int,
        measuredRequests: Int,
        reportedRequests: Int = 0,
        hasReportedRequests: Bool = true,
        totalTokens: Int64,
        nonCachedTokens: Int64? = nil,
        estimatedCostUsd: Double? = nil,
        ocxNativeCostUsd: Double? = nil,
        supplementedCostUsd: Double = 0,
        actualSpendUsd: Double? = nil,
        hasInvalidCost: Bool = false,
        unpricedTokens: Int64 = 0,
        models: [UsageModelRow] = []
    ) {
        self.date = TextSanitizer.sanitize(date)
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.reportedRequests = reportedRequests
        self.hasReportedRequests = hasReportedRequests
        self.totalTokens = totalTokens
        if let nonCachedTokens {
            self.nonCachedTokens = nonCachedTokens
        } else {
            self.nonCachedTokens = Self.deriveNonCachedTokens(totalTokens: totalTokens, requests: requests, models: models)
        }
        self.estimatedCostUsd = estimatedCostUsd
        self.ocxNativeCostUsd = ocxNativeCostUsd
        self.supplementedCostUsd = supplementedCostUsd
        self.actualSpendUsd = actualSpendUsd
        self.hasInvalidCost = hasInvalidCost
        self.unpricedTokens = unpricedTokens
        self.models = models
    }

    private enum CodingKeys: String, CodingKey {
        case date
        case requests
        case measuredRequests
        case reportedRequests
        case hasReportedRequests
        case totalTokens
        case nonCachedTokens
        case estimatedCostUsd
        case ocxNativeCostUsd
        case supplementedCostUsd
        case actualSpendUsd
        case hasInvalidCost
        case unpricedTokens
        case models
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let date = TextSanitizer.sanitize(try c.decode(String.self, forKey: .date))
        let requests = try c.decode(Int.self, forKey: .requests)
        let measuredRequests = try c.decode(Int.self, forKey: .measuredRequests)
        let decodedReported = try c.decodeIfPresent(Int.self, forKey: .reportedRequests)
        let explicitHasReported = try c.decodeIfPresent(Bool.self, forKey: .hasReportedRequests)
        let reportedRequests = decodedReported ?? 0
        let totalTokens = try c.decode(Int64.self, forKey: .totalTokens)
        let decodedModels = try c.decodeIfPresent([UsageModelRow].self, forKey: .models) ?? []
        let decodedNonCached = try c.decodeIfPresent(Int64.self, forKey: .nonCachedTokens)
        self.date = date
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.reportedRequests = reportedRequests
        self.hasReportedRequests = explicitHasReported ?? (decodedReported != nil)
        self.totalTokens = totalTokens
        self.nonCachedTokens = decodedNonCached
            ?? Self.deriveNonCachedTokens(totalTokens: totalTokens, requests: requests, models: decodedModels)
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.ocxNativeCostUsd = try c.decodeIfPresent(Double.self, forKey: .ocxNativeCostUsd)
        self.supplementedCostUsd = try c.decodeIfPresent(Double.self, forKey: .supplementedCostUsd) ?? 0
        self.actualSpendUsd = try c.decodeIfPresent(Double.self, forKey: .actualSpendUsd)
        self.hasInvalidCost = try c.decodeIfPresent(Bool.self, forKey: .hasInvalidCost) ?? false
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.models = decodedModels
    }

    static func deriveNonCachedTokens(totalTokens: Int64, requests: Int, models: [UsageModelRow]) -> Int64? {
        guard !models.isEmpty else {
            return (max(0, totalTokens) == 0 && max(0, requests) == 0) ? 0 : nil
        }
        let observedNonZero = models.filter { $0.totalTokens > 0 && $0.nonCachedTotalTokens != nil }
        if !observedNonZero.isEmpty {
            return models.compactMap(\.nonCachedTotalTokens).reduce(0, SaturatingMath.add)
        }
        if max(0, totalTokens) == 0 && models.allSatisfy({ max(0, $0.totalTokens) == 0 }) {
            return 0
        }
        return nil
    }
}

public struct UsageModelRow: Identifiable, Equatable, Codable, Sendable {
    public var id: String { "\(provider.rawValue):\(model)" }
    public let provider: ProviderID
    public let model: String
    public let resolvedModel: String?
    public let requests: Int
    public let measuredRequests: Int
    var tableFields: UsageTableFields
    public let excludedRequests: Int
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadInputTokens: Int64
    public let cacheCreationInputTokens: Int64
    public let excludedCacheCreationTokens: Int64
    public let cacheObservedInputTokens: Int64?
    public let totalTokens: Int64
    public let hasReportedTotalTokens: Bool
    public let rawCacheHitRate: Double?
    public let throughputTokensPerSec: Double?
    public let timedOutputTokens: Int64
    public let timedDurationMs: Int64
    public let estimatedCostUsd: Double?
    public let ocxNativeCostUsd: Double?
    public let supplementedCostUsd: Double
    public let actualSpendUsd: Double?
    public let hasTokenBreakdown: Bool
    public let hasInvalidCost: Bool
    public let unpricedTokens: Int64
    public let shareRatio: Double?
    public let isUnclassified: Bool

    public init(
        provider: ProviderID,
        model: String,
        resolvedModel: String? = nil,
        requests: Int,
        measuredRequests: Int? = nil,
        tableFields: UsageTableFields? = nil,
        excludedRequests: Int = 0,
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadInputTokens: Int64,
        cacheCreationInputTokens: Int64,
        excludedCacheCreationTokens: Int64 = 0,
        cacheObservedInputTokens: Int64? = nil,
        totalTokens: Int64,
        hasReportedTotalTokens: Bool? = nil,
        cacheHitRate: Double? = nil,
        throughputTokensPerSec: Double? = nil,
        timedOutputTokens: Int64 = 0,
        timedDurationMs: Int64 = 0,
        estimatedCostUsd: Double? = nil,
        ocxNativeCostUsd: Double? = nil,
        supplementedCostUsd: Double = 0,
        actualSpendUsd: Double? = nil,
        hasTokenBreakdown: Bool = true,
        hasInvalidCost: Bool = false,
        unpricedTokens: Int64 = 0,
        shareRatio: Double? = nil,
        isUnclassified: Bool = false
    ) {
        self.provider = provider
        self.model = TextSanitizer.sanitizeField(model)
        self.resolvedModel = resolvedModel.map { TextSanitizer.sanitizeField($0) }
        self.requests = requests
        self.measuredRequests = measuredRequests ?? 0
        self.tableFields = tableFields ?? .derived(
            provider: provider, requests: requests, metered: measuredRequests, total: totalTokens,
            input: inputTokens, output: outputTokens, read: cacheReadInputTokens, write: cacheCreationInputTokens,
            observed: cacheObservedInputTokens
        )
        self.excludedRequests = excludedRequests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadInputTokens = cacheReadInputTokens
        self.cacheCreationInputTokens = cacheCreationInputTokens
        self.excludedCacheCreationTokens = excludedCacheCreationTokens
        self.cacheObservedInputTokens = cacheObservedInputTokens
        self.totalTokens = totalTokens
        self.hasReportedTotalTokens = hasReportedTotalTokens
            ?? (totalTokens > 0 || (inputTokens == 0 && outputTokens == 0 && cacheReadInputTokens == 0 && cacheCreationInputTokens == 0))
        self.rawCacheHitRate = cacheHitRate
        self.throughputTokensPerSec = throughputTokensPerSec
        self.timedOutputTokens = timedOutputTokens
        self.timedDurationMs = timedDurationMs
        self.estimatedCostUsd = estimatedCostUsd
        self.ocxNativeCostUsd = ocxNativeCostUsd
        self.supplementedCostUsd = supplementedCostUsd
        self.actualSpendUsd = actualSpendUsd
        self.hasTokenBreakdown = hasTokenBreakdown
        self.hasInvalidCost = hasInvalidCost
        self.unpricedTokens = unpricedTokens
        self.shareRatio = shareRatio
        self.isUnclassified = isUnclassified
    }

    private enum CodingKeys: String, CodingKey {
        case provider
        case model
        case resolvedModel
        case requests
        case measuredRequests
        case tableFields
        case excludedRequests
        case inputTokens
        case outputTokens
        case cacheReadInputTokens
        case cacheCreationInputTokens
        case excludedCacheCreationTokens
        case cacheObservedInputTokens
        case totalTokens
        case hasReportedTotalTokens
        case rawCacheHitRate
        case throughputTokensPerSec
        case timedOutputTokens
        case timedDurationMs
        case estimatedCostUsd
        case ocxNativeCostUsd
        case supplementedCostUsd
        case actualSpendUsd
        case hasTokenBreakdown
        case hasInvalidCost
        case unpricedTokens
        case shareRatio
        case isUnclassified
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.provider = try c.decode(ProviderID.self, forKey: .provider)
        self.model = TextSanitizer.sanitizeField(try c.decode(String.self, forKey: .model))
        self.resolvedModel = try c.decodeIfPresent(String.self, forKey: .resolvedModel).map { TextSanitizer.sanitizeField($0) }
        self.requests = try c.decode(Int.self, forKey: .requests)
        self.measuredRequests = try c.decode(Int.self, forKey: .measuredRequests)
        self.excludedRequests = try c.decodeIfPresent(Int.self, forKey: .excludedRequests) ?? 0
        self.inputTokens = try c.decode(Int64.self, forKey: .inputTokens)
        self.outputTokens = try c.decode(Int64.self, forKey: .outputTokens)
        self.cacheReadInputTokens = try c.decode(Int64.self, forKey: .cacheReadInputTokens)
        self.cacheCreationInputTokens = try c.decode(Int64.self, forKey: .cacheCreationInputTokens)
        self.excludedCacheCreationTokens = try c.decodeIfPresent(Int64.self, forKey: .excludedCacheCreationTokens) ?? 0
        let decodedTotalTokens = try c.decode(Int64.self, forKey: .totalTokens)
        let decodedHasReportedTotal = try c.decodeIfPresent(Bool.self, forKey: .hasReportedTotalTokens)
        self.cacheObservedInputTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheObservedInputTokens)
        self.totalTokens = decodedTotalTokens
        self.hasReportedTotalTokens = decodedHasReportedTotal
            ?? (decodedTotalTokens > 0 || (self.inputTokens == 0 && self.outputTokens == 0 && self.cacheReadInputTokens == 0 && self.cacheCreationInputTokens == 0))
        self.rawCacheHitRate = try c.decodeIfPresent(Double.self, forKey: .rawCacheHitRate)
        self.throughputTokensPerSec = try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec)
        self.timedOutputTokens = try c.decodeIfPresent(Int64.self, forKey: .timedOutputTokens) ?? 0
        self.timedDurationMs = try c.decodeIfPresent(Int64.self, forKey: .timedDurationMs) ?? 0
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.ocxNativeCostUsd = try c.decodeIfPresent(Double.self, forKey: .ocxNativeCostUsd)
        self.supplementedCostUsd = try c.decodeIfPresent(Double.self, forKey: .supplementedCostUsd) ?? 0
        self.actualSpendUsd = try c.decodeIfPresent(Double.self, forKey: .actualSpendUsd)
        self.hasTokenBreakdown = try c.decodeIfPresent(Bool.self, forKey: .hasTokenBreakdown) ?? true
        self.hasInvalidCost = try c.decodeIfPresent(Bool.self, forKey: .hasInvalidCost) ?? false
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.shareRatio = try c.decodeIfPresent(Double.self, forKey: .shareRatio)
        self.isUnclassified = try c.decode(Bool.self, forKey: .isUnclassified)
        self.tableFields = try c.decodeIfPresent(UsageTableFields.self, forKey: .tableFields)
            ?? .legacy(
                requests: requests, metered: measuredRequests, total: totalTokens,
                input: inputTokens, output: outputTokens, read: cacheReadInputTokens, write: cacheCreationInputTokens
            )
    }

    public var effectiveThroughputTiming: (output: Double, durationSeconds: Double)? {
        UsageTimingHelper.effectiveThroughputTiming(
            timedOutputTokens: timedOutputTokens,
            timedDurationMs: timedDurationMs,
            outputTokens: outputTokens,
            requests: requests,
            throughputTokensPerSec: throughputTokensPerSec
        )
    }

    public var nonCachedInputTokens: Int64? {
        guard hasTokenBreakdown else { return nil }
        return TokenCacheMath.nonCachedInputTokens(
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheReadInputTokens: cacheReadInputTokens,
            cacheCreationInputTokens: cacheCreationInputTokens,
            excludedCacheCreationTokens: excludedCacheCreationTokens,
            cacheObservedInputTokens: cacheObservedInputTokens,
            rawRate: rawCacheHitRate,
            totalTokens: totalTokens
        )
    }

    public var nonCachedTotalTokens: Int64? {
        nonCachedInputTokens.map { SaturatingMath.add($0, max(0, outputTokens)) }
    }

    public var cacheHitRate: Double? {
        TokenCacheMath.cacheHitRate(
            rawRate: rawCacheHitRate,
            cacheReadInputTokens: cacheReadInputTokens,
            cacheObservedInputTokens: cacheObservedInputTokens
        )
    }

    public func sanitized() -> UsageModelRow {
        UsageModelRow(
            provider: ProviderID(rawValue: provider.rawValue),
            model: model,
            resolvedModel: resolvedModel,
            requests: requests,
            measuredRequests: measuredRequests,
            tableFields: tableFields,
            excludedRequests: excludedRequests,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheReadInputTokens: cacheReadInputTokens,
            cacheCreationInputTokens: cacheCreationInputTokens,
            excludedCacheCreationTokens: excludedCacheCreationTokens,
            cacheObservedInputTokens: cacheObservedInputTokens,
            totalTokens: totalTokens,
            hasReportedTotalTokens: hasReportedTotalTokens,
            cacheHitRate: rawCacheHitRate,
            throughputTokensPerSec: throughputTokensPerSec,
            timedOutputTokens: timedOutputTokens,
            timedDurationMs: timedDurationMs,
            estimatedCostUsd: estimatedCostUsd,
            ocxNativeCostUsd: ocxNativeCostUsd,
            supplementedCostUsd: supplementedCostUsd,
            actualSpendUsd: actualSpendUsd,
            hasTokenBreakdown: hasTokenBreakdown,
            hasInvalidCost: hasInvalidCost,
            unpricedTokens: unpricedTokens,
            shareRatio: shareRatio,
            isUnclassified: isUnclassified
        )
    }
}

public struct UsageProviderRow: Identifiable, Equatable, Codable, Sendable {
    public var id: String { provider.rawValue }
    public let provider: ProviderID
    public let requests: Int
    public let measuredRequests: Int
    let tableFields: UsageTableFields
    public let excludedRequests: Int
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadInputTokens: Int64
    public let cacheCreationInputTokens: Int64
    public let excludedCacheCreationTokens: Int64
    public let cacheObservedInputTokens: Int64?
    public let totalTokens: Int64
    public let hasReportedTotalTokens: Bool
    public let rawCacheHitRate: Double?
    public let throughputTokensPerSec: Double?
    public let timedOutputTokens: Int64
    public let timedDurationMs: Int64
    public let shareRatio: Double
    public let estimatedCostUsd: Double?
    public let ocxNativeCostUsd: Double?
    public let supplementedCostUsd: Double
    public let actualSpendUsd: Double?
    public let hasInvalidCost: Bool
    public let unpricedTokens: Int64

    public init(
        provider: ProviderID,
        requests: Int,
        measuredRequests: Int,
        tableFields: UsageTableFields? = nil,
        excludedRequests: Int = 0,
        inputTokens: Int64? = nil,
        outputTokens: Int64? = nil,
        cacheReadInputTokens: Int64? = nil,
        cacheCreationInputTokens: Int64? = nil,
        excludedCacheCreationTokens: Int64 = 0,
        cacheObservedInputTokens: Int64? = nil,
        totalTokens: Int64,
        hasReportedTotalTokens: Bool? = nil,
        cacheHitRate: Double? = nil,
        throughputTokensPerSec: Double? = nil,
        timedOutputTokens: Int64 = 0,
        timedDurationMs: Int64 = 0,
        shareRatio: Double,
        estimatedCostUsd: Double? = nil,
        ocxNativeCostUsd: Double? = nil,
        supplementedCostUsd: Double = 0,
        actualSpendUsd: Double? = nil,
        hasInvalidCost: Bool = false,
        unpricedTokens: Int64 = 0
    ) {
        self.provider = provider
        self.requests = requests
        self.measuredRequests = measuredRequests
        self.tableFields = tableFields ?? .derived(
            provider: provider, requests: requests, metered: measuredRequests, total: totalTokens,
            input: inputTokens, output: outputTokens, read: cacheReadInputTokens, write: cacheCreationInputTokens,
            observed: cacheObservedInputTokens
        )
        self.excludedRequests = excludedRequests
        self.inputTokens = inputTokens ?? 0
        self.outputTokens = outputTokens ?? 0
        self.cacheReadInputTokens = cacheReadInputTokens ?? 0
        self.cacheCreationInputTokens = cacheCreationInputTokens ?? 0
        self.excludedCacheCreationTokens = excludedCacheCreationTokens
        self.cacheObservedInputTokens = cacheObservedInputTokens
        self.totalTokens = totalTokens
        self.hasReportedTotalTokens = hasReportedTotalTokens
            ?? (totalTokens > 0 || (self.inputTokens == 0 && self.outputTokens == 0
                && self.cacheReadInputTokens == 0 && self.cacheCreationInputTokens == 0))
        self.rawCacheHitRate = cacheHitRate
        self.throughputTokensPerSec = throughputTokensPerSec
        self.timedOutputTokens = timedOutputTokens
        self.timedDurationMs = timedDurationMs
        self.shareRatio = shareRatio
        self.estimatedCostUsd = estimatedCostUsd
        self.ocxNativeCostUsd = ocxNativeCostUsd
        self.supplementedCostUsd = supplementedCostUsd
        self.actualSpendUsd = actualSpendUsd
        self.hasInvalidCost = hasInvalidCost
        self.unpricedTokens = unpricedTokens
    }

    private enum CodingKeys: String, CodingKey {
        case provider
        case requests
        case measuredRequests
        case tableFields
        case excludedRequests
        case inputTokens
        case outputTokens
        case cacheReadInputTokens
        case cacheCreationInputTokens
        case excludedCacheCreationTokens
        case cacheObservedInputTokens
        case totalTokens
        case hasReportedTotalTokens
        case rawCacheHitRate
        case throughputTokensPerSec
        case timedOutputTokens
        case timedDurationMs
        case shareRatio
        case estimatedCostUsd
        case ocxNativeCostUsd
        case supplementedCostUsd
        case actualSpendUsd
        case hasInvalidCost
        case unpricedTokens
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.provider = try c.decode(ProviderID.self, forKey: .provider)
        self.requests = try c.decode(Int.self, forKey: .requests)
        self.measuredRequests = try c.decode(Int.self, forKey: .measuredRequests)
        self.excludedRequests = try c.decodeIfPresent(Int.self, forKey: .excludedRequests) ?? 0
        self.inputTokens = try c.decode(Int64.self, forKey: .inputTokens)
        self.outputTokens = try c.decode(Int64.self, forKey: .outputTokens)
        self.cacheReadInputTokens = try c.decode(Int64.self, forKey: .cacheReadInputTokens)
        self.cacheCreationInputTokens = try c.decode(Int64.self, forKey: .cacheCreationInputTokens)
        self.excludedCacheCreationTokens = try c.decodeIfPresent(Int64.self, forKey: .excludedCacheCreationTokens) ?? 0
        let decodedTotalTokens = try c.decode(Int64.self, forKey: .totalTokens)
        let decodedHasReportedTotal = try c.decodeIfPresent(Bool.self, forKey: .hasReportedTotalTokens)
        self.cacheObservedInputTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheObservedInputTokens)
        self.totalTokens = decodedTotalTokens
        self.hasReportedTotalTokens = decodedHasReportedTotal
            ?? (decodedTotalTokens > 0 || (self.inputTokens == 0 && self.outputTokens == 0 && self.cacheReadInputTokens == 0 && self.cacheCreationInputTokens == 0))
        self.rawCacheHitRate = try c.decodeIfPresent(Double.self, forKey: .rawCacheHitRate)
        self.throughputTokensPerSec = try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec)
        self.timedOutputTokens = try c.decodeIfPresent(Int64.self, forKey: .timedOutputTokens) ?? 0
        self.timedDurationMs = try c.decodeIfPresent(Int64.self, forKey: .timedDurationMs) ?? 0
        self.shareRatio = try c.decode(Double.self, forKey: .shareRatio)
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.ocxNativeCostUsd = try c.decodeIfPresent(Double.self, forKey: .ocxNativeCostUsd)
        self.supplementedCostUsd = try c.decodeIfPresent(Double.self, forKey: .supplementedCostUsd) ?? 0
        self.actualSpendUsd = try c.decodeIfPresent(Double.self, forKey: .actualSpendUsd)
        self.hasInvalidCost = try c.decodeIfPresent(Bool.self, forKey: .hasInvalidCost) ?? false
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.tableFields = try c.decodeIfPresent(UsageTableFields.self, forKey: .tableFields)
            ?? .legacy(
                requests: requests, metered: measuredRequests, total: totalTokens,
                input: inputTokens, output: outputTokens, read: cacheReadInputTokens, write: cacheCreationInputTokens
            )
    }

    public var effectiveThroughputTiming: (output: Double, durationSeconds: Double)? {
        UsageTimingHelper.effectiveThroughputTiming(
            timedOutputTokens: timedOutputTokens,
            timedDurationMs: timedDurationMs,
            outputTokens: outputTokens,
            requests: requests,
            throughputTokensPerSec: throughputTokensPerSec
        )
    }

    public var cacheHitRate: Double? {
        TokenCacheMath.cacheHitRate(
            rawRate: rawCacheHitRate,
            cacheReadInputTokens: cacheReadInputTokens,
            cacheObservedInputTokens: cacheObservedInputTokens
        )
    }

    public func sanitized() -> UsageProviderRow {
        UsageProviderRow(
            provider: ProviderID(rawValue: provider.rawValue),
            requests: requests,
            measuredRequests: measuredRequests,
            tableFields: tableFields,
            excludedRequests: excludedRequests,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheReadInputTokens: cacheReadInputTokens,
            cacheCreationInputTokens: cacheCreationInputTokens,
            excludedCacheCreationTokens: excludedCacheCreationTokens,
            cacheObservedInputTokens: cacheObservedInputTokens,
            totalTokens: totalTokens,
            hasReportedTotalTokens: hasReportedTotalTokens,
            cacheHitRate: rawCacheHitRate,
            throughputTokensPerSec: throughputTokensPerSec,
            timedOutputTokens: timedOutputTokens,
            timedDurationMs: timedDurationMs,
            shareRatio: shareRatio,
            estimatedCostUsd: estimatedCostUsd,
            ocxNativeCostUsd: ocxNativeCostUsd,
            supplementedCostUsd: supplementedCostUsd,
            actualSpendUsd: actualSpendUsd,
            hasInvalidCost: hasInvalidCost,
            unpricedTokens: unpricedTokens
        )
    }
}

public struct UsageAppRow: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let client: String
    public let requests: Int
    public let measuredRequests: Int
    let tableFields: UsageTableFields
    public let excludedRequests: Int
    public let totalTokens: Int64
    public let shareRatio: Double
    public let estimatedCostUsd: Double?
    public let ocxNativeCostUsd: Double?
    public let hasInvalidCost: Bool
    public let unpricedTokens: Int64
    public let throughputTokensPerSec: Double?

    public init(
        id: String? = nil,
        client: String,
        requests: Int,
        measuredRequests: Int? = nil,
        tableFields: UsageTableFields? = nil,
        excludedRequests: Int = 0,
        totalTokens: Int64,
        shareRatio: Double,
        estimatedCostUsd: Double? = nil,
        ocxNativeCostUsd: Double? = nil,
        hasInvalidCost: Bool = false,
        unpricedTokens: Int64 = 0,
        throughputTokensPerSec: Double? = nil
    ) {
        self.id = id.map { TextSanitizer.sanitizeField($0) == $0 ? $0 : UsageRowID.baseID(from: $0) }
            ?? UsageRowID.baseID(from: client)
        self.client = TextSanitizer.sanitizeField(client)
        self.requests = requests
        self.measuredRequests = measuredRequests ?? 0
        let tokenOnly = id == "local-\(DataSourceKind.vscode.rawValue)"
        self.tableFields = tableFields ?? UsageTableFields(
            requests: tokenOnly ? nil : requests, metered: tokenOnly ? nil : measuredRequests, total: totalTokens
        )
        self.excludedRequests = excludedRequests
        self.totalTokens = totalTokens
        self.shareRatio = shareRatio
        self.estimatedCostUsd = estimatedCostUsd
        self.ocxNativeCostUsd = ocxNativeCostUsd
        self.hasInvalidCost = hasInvalidCost
        self.unpricedTokens = unpricedTokens
        self.throughputTokensPerSec = throughputTokensPerSec
    }

    func withID(_ newID: String) -> UsageAppRow {
        UsageAppRow(
            id: newID,
            client: client,
            requests: requests,
            measuredRequests: measuredRequests,
            tableFields: tableFields,
            excludedRequests: excludedRequests,
            totalTokens: totalTokens,
            shareRatio: shareRatio,
            estimatedCostUsd: estimatedCostUsd,
            ocxNativeCostUsd: ocxNativeCostUsd,
            hasInvalidCost: hasInvalidCost,
            unpricedTokens: unpricedTokens,
            throughputTokensPerSec: throughputTokensPerSec
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case client
        case requests
        case measuredRequests
        case tableFields
        case excludedRequests
        case totalTokens
        case shareRatio
        case estimatedCostUsd
        case ocxNativeCostUsd
        case hasInvalidCost
        case unpricedTokens
        case throughputTokensPerSec
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedClient = try c.decode(String.self, forKey: .client)
        self.client = TextSanitizer.sanitizeField(decodedClient)
        let decodedID = try c.decodeIfPresent(String.self, forKey: .id)
        if let decodedID, !decodedID.isEmpty {
            self.id = TextSanitizer.sanitizeField(decodedID) == decodedID
                ? decodedID
                : UsageRowID.baseID(from: decodedID)
        } else {
            self.id = UsageRowID.baseID(from: decodedClient)
        }
        self.requests = try c.decode(Int.self, forKey: .requests)
        self.measuredRequests = try c.decode(Int.self, forKey: .measuredRequests)
        self.excludedRequests = try c.decodeIfPresent(Int.self, forKey: .excludedRequests) ?? 0
        self.totalTokens = try c.decode(Int64.self, forKey: .totalTokens)
        self.shareRatio = try c.decode(Double.self, forKey: .shareRatio)
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.ocxNativeCostUsd = try c.decodeIfPresent(Double.self, forKey: .ocxNativeCostUsd)
        self.hasInvalidCost = try c.decodeIfPresent(Bool.self, forKey: .hasInvalidCost) ?? false
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.throughputTokensPerSec = try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec)
        self.tableFields = try c.decodeIfPresent(UsageTableFields.self, forKey: .tableFields)
            ?? .legacy(
                requests: requests, metered: measuredRequests, total: totalTokens
            )
    }
}

public struct UsageAccountRow: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let accountLogLabel: String
    public let isAmbiguous: Bool
    public let requests: Int
    public let measuredAttempts: Int
    let tableFields: UsageTableFields
    public let excludedRequests: Int
    public let inputTokens: Int64?
    public let outputTokens: Int64?
    public let cacheReadInputTokens: Int64?
    public let cacheCreationInputTokens: Int64?
    public let totalTokens: Int64
    public let usageCoverageRatio: Double
    public let estimatedCostUsd: Double?
    public let ocxNativeCostUsd: Double?
    public let hasInvalidCost: Bool
    public let unpricedTokens: Int64
    public let throughputTokensPerSec: Double?

    public init(
        id: String? = nil,
        accountLogLabel: String,
        isAmbiguous: Bool,
        requests: Int,
        measuredAttempts: Int,
        tableFields: UsageTableFields? = nil,
        excludedRequests: Int = 0,
        inputTokens: Int64? = nil,
        outputTokens: Int64? = nil,
        cacheReadInputTokens: Int64? = nil,
        cacheCreationInputTokens: Int64? = nil,
        totalTokens: Int64,
        usageCoverageRatio: Double,
        estimatedCostUsd: Double? = nil,
        ocxNativeCostUsd: Double? = nil,
        hasInvalidCost: Bool = false,
        unpricedTokens: Int64 = 0,
        throughputTokensPerSec: Double? = nil
    ) {
        self.id = id.map { TextSanitizer.sanitizeField($0) == $0 ? $0 : UsageRowID.baseID(from: $0) }
            ?? UsageRowID.baseID(from: accountLogLabel)
        self.accountLogLabel = TextSanitizer.sanitizeField(accountLogLabel)
        self.isAmbiguous = isAmbiguous
        self.requests = requests
        self.measuredAttempts = measuredAttempts
        self.tableFields = tableFields ?? UsageTableFields(
            requests: requests, metered: measuredAttempts, total: totalTokens,
            input: inputTokens, output: outputTokens, read: cacheReadInputTokens, write: cacheCreationInputTokens
        )
        self.excludedRequests = excludedRequests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadInputTokens = cacheReadInputTokens
        self.cacheCreationInputTokens = cacheCreationInputTokens
        self.totalTokens = totalTokens
        self.usageCoverageRatio = usageCoverageRatio
        self.estimatedCostUsd = estimatedCostUsd
        self.ocxNativeCostUsd = ocxNativeCostUsd
        self.hasInvalidCost = hasInvalidCost
        self.unpricedTokens = unpricedTokens
        self.throughputTokensPerSec = throughputTokensPerSec
    }

    func withID(_ newID: String) -> UsageAccountRow {
        UsageAccountRow(
            id: newID,
            accountLogLabel: accountLogLabel,
            isAmbiguous: isAmbiguous,
            requests: requests,
            measuredAttempts: measuredAttempts,
            tableFields: tableFields,
            excludedRequests: excludedRequests,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheReadInputTokens: cacheReadInputTokens,
            cacheCreationInputTokens: cacheCreationInputTokens,
            totalTokens: totalTokens,
            usageCoverageRatio: usageCoverageRatio,
            estimatedCostUsd: estimatedCostUsd,
            ocxNativeCostUsd: ocxNativeCostUsd,
            hasInvalidCost: hasInvalidCost,
            unpricedTokens: unpricedTokens,
            throughputTokensPerSec: throughputTokensPerSec
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case accountLogLabel
        case isAmbiguous
        case requests
        case measuredAttempts
        case tableFields
        case excludedRequests
        case inputTokens
        case outputTokens
        case cacheReadInputTokens
        case cacheCreationInputTokens
        case totalTokens
        case usageCoverageRatio
        case estimatedCostUsd
        case ocxNativeCostUsd
        case hasInvalidCost
        case unpricedTokens
        case throughputTokensPerSec
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedLabel = try c.decode(String.self, forKey: .accountLogLabel)
        self.accountLogLabel = TextSanitizer.sanitizeField(decodedLabel)
        let decodedID = try c.decodeIfPresent(String.self, forKey: .id)
        if let decodedID, !decodedID.isEmpty {
            self.id = TextSanitizer.sanitizeField(decodedID) == decodedID
                ? decodedID
                : UsageRowID.baseID(from: decodedID)
        } else {
            self.id = UsageRowID.baseID(from: decodedLabel)
        }
        self.isAmbiguous = try c.decode(Bool.self, forKey: .isAmbiguous)
        self.requests = try c.decode(Int.self, forKey: .requests)
        self.measuredAttempts = try c.decode(Int.self, forKey: .measuredAttempts)
        self.excludedRequests = try c.decodeIfPresent(Int.self, forKey: .excludedRequests) ?? 0
        self.inputTokens = try c.decodeIfPresent(Int64.self, forKey: .inputTokens)
        self.outputTokens = try c.decodeIfPresent(Int64.self, forKey: .outputTokens)
        self.cacheReadInputTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheReadInputTokens)
        self.cacheCreationInputTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheCreationInputTokens)
        self.totalTokens = try c.decode(Int64.self, forKey: .totalTokens)
        self.usageCoverageRatio = try c.decode(Double.self, forKey: .usageCoverageRatio)
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.ocxNativeCostUsd = try c.decodeIfPresent(Double.self, forKey: .ocxNativeCostUsd)
        self.hasInvalidCost = try c.decodeIfPresent(Bool.self, forKey: .hasInvalidCost) ?? false
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.throughputTokensPerSec = try c.decodeIfPresent(Double.self, forKey: .throughputTokensPerSec)
        self.tableFields = try c.decodeIfPresent(UsageTableFields.self, forKey: .tableFields)
            ?? UsageTableFields(
                requests: requests > 0 ? requests : nil, metered: measuredAttempts > 0 ? measuredAttempts : nil,
                total: totalTokens > 0 ? totalTokens : nil,
                input: inputTokens, output: outputTokens, read: cacheReadInputTokens, write: cacheCreationInputTokens
            )
    }
}

public struct UsageReport: Equatable, Codable, Sendable, VersionContentComparable {
    public let range: UsageRange
    public let surface: UsageSurface
    public let since: Date?
    public let until: Date?
    public let generatedAt: Date
    public let generatedLocalDay: String?
    public let generatedTimeZoneIdentifier: String?
    public let snapshotWindowStart: Date?
    public let snapshotWindowEnd: Date?
    public let summary: UsageSummary
    public let truncation: UsageTruncationFlags
    public let days: [UsageDayPoint]
    public let models: [UsageModelRow]
    public let providers: [UsageProviderRow]
    public let apps: [UsageAppRow]
    public let accounts: [UsageAccountRow]
    public let participatingSources: [DataSourceKind]
    public let exchangeRateReference: ExchangeRateReference?

    public init(
        range: UsageRange,
        surface: UsageSurface,
        since: Date? = nil,
        until: Date? = nil,
        generatedAt: Date,
        generatedLocalDay: String? = nil,
        generatedTimeZoneIdentifier: String? = nil,
        snapshotWindowStart: Date? = nil,
        snapshotWindowEnd: Date? = nil,
        summary: UsageSummary,
        truncation: UsageTruncationFlags,
        days: [UsageDayPoint],
        models: [UsageModelRow],
        providers: [UsageProviderRow],
        apps: [UsageAppRow],
        accounts: [UsageAccountRow],
        participatingSources: [DataSourceKind] = [.ocx],
        exchangeRateReference: ExchangeRateReference? = nil
    ) {
        self.range = range
        self.surface = surface
        self.since = since
        self.until = until
        self.generatedAt = generatedAt
        self.generatedLocalDay = generatedLocalDay
        self.generatedTimeZoneIdentifier = generatedTimeZoneIdentifier
        self.snapshotWindowStart = snapshotWindowStart
        self.snapshotWindowEnd = snapshotWindowEnd
        self.summary = summary
        self.truncation = truncation
        self.days = days
        self.models = models
        self.providers = providers
        self.apps = apps
        self.accounts = accounts
        self.participatingSources = participatingSources
        self.exchangeRateReference = exchangeRateReference
    }

    private enum CodingKeys: String, CodingKey {
        case range
        case surface
        case since
        case until
        case generatedAt
        case generatedLocalDay
        case generatedTimeZoneIdentifier
        case snapshotWindowStart
        case snapshotWindowEnd
        case summary
        case truncation
        case days
        case models
        case providers
        case apps
        case accounts
        case participatingSources
        case exchangeRateReference
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.range = try c.decode(UsageRange.self, forKey: .range)
        self.surface = try c.decode(UsageSurface.self, forKey: .surface)
        self.since = try c.decodeIfPresent(Date.self, forKey: .since)
        self.until = try c.decodeIfPresent(Date.self, forKey: .until)
        self.generatedAt = try c.decode(Date.self, forKey: .generatedAt)
        self.generatedLocalDay = try c.decodeIfPresent(String.self, forKey: .generatedLocalDay)
        self.generatedTimeZoneIdentifier = try c.decodeIfPresent(String.self, forKey: .generatedTimeZoneIdentifier)
        self.snapshotWindowStart = try c.decodeIfPresent(Date.self, forKey: .snapshotWindowStart)
        self.snapshotWindowEnd = try c.decodeIfPresent(Date.self, forKey: .snapshotWindowEnd)
        self.summary = try c.decode(UsageSummary.self, forKey: .summary)
        let decodedTruncation = try c.decode(UsageTruncationFlags.self, forKey: .truncation)
        self.truncation = UsageTruncationFlags(
            historyTruncated: decodedTruncation.historyTruncated,
            entriesTruncated: decodedTruncation.entriesTruncated,
            entriesDropped: decodedTruncation.entriesDropped,
            usageIncomplete: decodedTruncation.usageIncomplete,
            usageIncompleteReason: decodedTruncation.usageIncompleteReason.map { DiagnosticsFormatter.sanitizeDiagnosticText($0) }
        )
        self.days = try c.decode([UsageDayPoint].self, forKey: .days)
        self.models = try c.decode([UsageModelRow].self, forKey: .models)
        self.providers = try c.decode([UsageProviderRow].self, forKey: .providers)
        let decodedApps = try c.decode([UsageAppRow].self, forKey: .apps)
        let uniqueAppIDs = UsageRowID.disambiguateIDs(decodedApps.map(\.id))
        self.apps = zip(decodedApps, uniqueAppIDs).map { $0.withID($1) }

        let decodedAccounts = try c.decode([UsageAccountRow].self, forKey: .accounts)
        let uniqueAccountIDs = UsageRowID.disambiguateIDs(decodedAccounts.map(\.id))
        self.accounts = zip(decodedAccounts, uniqueAccountIDs).map { $0.withID($1) }
        self.participatingSources = try c.decodeIfPresent([DataSourceKind].self, forKey: .participatingSources) ?? [.ocx]
        self.exchangeRateReference = try c.decodeIfPresent(ExchangeRateReference.self, forKey: .exchangeRateReference)
    }

    public func withGenerationContext(localDay: String, timeZoneIdentifier: String) -> UsageReport {
        copying(
            generatedAt: generatedAt,
            localDay: localDay,
            timeZoneIdentifier: timeZoneIdentifier
        )
    }

    public func isVersionContentEqual(to other: UsageReport) -> Bool {
        copying(
            generatedAt: .distantPast,
            localDay: generatedLocalDay,
            timeZoneIdentifier: generatedTimeZoneIdentifier
        ) == other.copying(
            generatedAt: .distantPast,
            localDay: other.generatedLocalDay,
            timeZoneIdentifier: other.generatedTimeZoneIdentifier
        )
    }

    func withCalendarDays(_ days: [UsageDayPoint], flags: UsageTruncationFlags? = nil, start: Date? = nil) -> UsageReport {
        copying(
            generatedAt: generatedAt, localDay: generatedLocalDay,
            timeZoneIdentifier: generatedTimeZoneIdentifier, calendarDays: days, flags: flags, calendarStart: start
        )
    }

    private func copying(
        generatedAt: Date,
        localDay: String?,
        timeZoneIdentifier: String?,
        calendarDays: [UsageDayPoint]? = nil,
        flags: UsageTruncationFlags? = nil,
        calendarStart: Date? = nil
    ) -> UsageReport {
        UsageReport(
            range: range,
            surface: surface,
            since: calendarStart ?? since,
            until: calendarStart == nil ? until : generatedAt,
            generatedAt: generatedAt,
            generatedLocalDay: localDay,
            generatedTimeZoneIdentifier: timeZoneIdentifier,
            snapshotWindowStart: snapshotWindowStart,
            snapshotWindowEnd: snapshotWindowEnd,
            summary: summary,
            truncation: flags ?? truncation,
            days: calendarDays ?? days,
            models: models,
            providers: providers,
            apps: apps,
            accounts: accounts,
            participatingSources: participatingSources,
            exchangeRateReference: exchangeRateReference
        )
    }

    public func sanitized() -> UsageReport {
        let sanitizedDays = days.map { day in
            UsageDayPoint(
                date: TextSanitizer.sanitize(day.date),
                requests: day.requests,
                measuredRequests: day.measuredRequests,
                reportedRequests: day.reportedRequests,
                hasReportedRequests: day.hasReportedRequests,
                totalTokens: day.totalTokens,
                nonCachedTokens: day.nonCachedTokens,
                estimatedCostUsd: day.estimatedCostUsd,
                ocxNativeCostUsd: day.ocxNativeCostUsd,
                supplementedCostUsd: day.supplementedCostUsd,
                actualSpendUsd: day.actualSpendUsd,
                hasInvalidCost: day.hasInvalidCost,
                unpricedTokens: day.unpricedTokens,
                models: day.models.map { $0.sanitized() }
            )
        }
        let sanitizedApps = apps.map { app in
            UsageAppRow(
                id: app.id,
                client: app.client,
                requests: app.requests,
                measuredRequests: app.measuredRequests,
                tableFields: app.tableFields,
                excludedRequests: app.excludedRequests,
                totalTokens: app.totalTokens,
                shareRatio: app.shareRatio,
                estimatedCostUsd: app.estimatedCostUsd,
                ocxNativeCostUsd: app.ocxNativeCostUsd,
                hasInvalidCost: app.hasInvalidCost,
                unpricedTokens: app.unpricedTokens,
                throughputTokensPerSec: app.throughputTokensPerSec
            )
        }
        let sanitizedAccounts = accounts.map { account in
            UsageAccountRow(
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
                estimatedCostUsd: account.estimatedCostUsd,
                ocxNativeCostUsd: account.ocxNativeCostUsd,
                hasInvalidCost: account.hasInvalidCost,
                unpricedTokens: account.unpricedTokens,
                throughputTokensPerSec: account.throughputTokensPerSec
            )
        }
        let sanitizedTruncation = UsageTruncationFlags(
            historyTruncated: truncation.historyTruncated,
            entriesTruncated: truncation.entriesTruncated,
            entriesDropped: truncation.entriesDropped,
            usageIncomplete: truncation.usageIncomplete,
            usageIncompleteReason: truncation.usageIncompleteReason.map { DiagnosticsFormatter.sanitizeDiagnosticText($0) }
        )
        return UsageReport(
            range: range,
            surface: surface,
            since: since,
            until: until,
            generatedAt: generatedAt,
            generatedLocalDay: generatedLocalDay,
            generatedTimeZoneIdentifier: generatedTimeZoneIdentifier,
            snapshotWindowStart: snapshotWindowStart,
            snapshotWindowEnd: snapshotWindowEnd,
            summary: summary,
            truncation: sanitizedTruncation,
            days: sanitizedDays,
            models: models.map { $0.sanitized() },
            providers: providers.map { $0.sanitized() },
            apps: sanitizedApps,
            accounts: sanitizedAccounts,
            participatingSources: participatingSources,
            exchangeRateReference: exchangeRateReference
        )
    }

    public func recomputingRowIDs(forceAll: Bool = false) -> UsageReport {
        let migratedApps: [UsageAppRow] = {
            var seenCounts: [String: Int] = [:]
            var usedIDs: Set<String> = []
            return apps.map { row in
                let rawBase: String
                if !forceAll && UsageRowID.isHashedRowID(row.id) {
                    rawBase = row.id.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? row.id
                } else {
                    rawBase = UsageRowID.baseID(from: row.client)
                }
                var count = (seenCounts[rawBase] ?? 0) + 1
                var candidate = count == 1 ? rawBase : "\(rawBase)#\(count)"
                while !usedIDs.insert(candidate).inserted {
                    count += 1
                    candidate = "\(rawBase)#\(count)"
                }
                seenCounts[rawBase] = count
                return row.withID(candidate)
            }
        }()
        let migratedAccounts: [UsageAccountRow] = {
            var seenCounts: [String: Int] = [:]
            var usedIDs: Set<String> = []
            return accounts.map { row in
                let rawBase: String
                if !forceAll && UsageRowID.isHashedRowID(row.id) {
                    rawBase = row.id.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? row.id
                } else {
                    rawBase = UsageRowID.baseID(from: row.accountLogLabel)
                }
                var count = (seenCounts[rawBase] ?? 0) + 1
                var candidate = count == 1 ? rawBase : "\(rawBase)#\(count)"
                while !usedIDs.insert(candidate).inserted {
                    count += 1
                    candidate = "\(rawBase)#\(count)"
                }
                seenCounts[rawBase] = count
                return row.withID(candidate)
            }
        }()
        return UsageReport(
            range: range,
            surface: surface,
            since: since,
            until: until,
            generatedAt: generatedAt,
            generatedLocalDay: generatedLocalDay,
            generatedTimeZoneIdentifier: generatedTimeZoneIdentifier,
            snapshotWindowStart: snapshotWindowStart,
            snapshotWindowEnd: snapshotWindowEnd,
            summary: summary,
            truncation: truncation,
            days: days,
            models: models,
            providers: providers,
            apps: migratedApps,
            accounts: migratedAccounts,
            participatingSources: participatingSources,
            exchangeRateReference: exchangeRateReference
        )
    }

    func migratingLegacyNativeCosts() -> UsageReport {
        func recoverNative(
            native: Double?,
            estimated: Double?,
            supplemented: Double,
            hasInvalid: Bool
        ) -> (native: Double?, invalid: Bool) {
            if hasInvalid {
                return (nil, true)
            }
            if let native {
                guard native.isFinite, native >= 0 else { return (nil, true) }
                return (native == 0 ? 0.0 : native, false)
            }
            guard let estimated else {
                return (nil, false)
            }
            guard estimated.isFinite, estimated >= 0 else {
                return (nil, true)
            }
            if supplemented > 0 {
                let diff = estimated - supplemented
                return diff > 1e-12 ? (diff, false) : (nil, false)
            }
            return (estimated == 0 ? 0.0 : estimated, false)
        }

        func migrateModel(_ row: UsageModelRow) -> UsageModelRow {
            let (native, invalid) = recoverNative(
                native: row.ocxNativeCostUsd,
                estimated: row.estimatedCostUsd,
                supplemented: row.supplementedCostUsd,
                hasInvalid: row.hasInvalidCost
            )
            return UsageModelRow(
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
                cacheHitRate: row.rawCacheHitRate,
                throughputTokensPerSec: row.throughputTokensPerSec,
                timedOutputTokens: row.timedOutputTokens,
                timedDurationMs: row.timedDurationMs,
                estimatedCostUsd: row.estimatedCostUsd,
                ocxNativeCostUsd: native,
                supplementedCostUsd: row.supplementedCostUsd,
                actualSpendUsd: row.actualSpendUsd,
                hasTokenBreakdown: row.hasTokenBreakdown,
                hasInvalidCost: invalid,
                unpricedTokens: row.unpricedTokens,
                shareRatio: row.shareRatio,
                isUnclassified: row.isUnclassified
            )
        }

        let (sumNative, sumInvalid) = recoverNative(
            native: summary.ocxNativeCostUsd,
            estimated: summary.estimatedCostUsd,
            supplemented: summary.supplementedCostUsd,
            hasInvalid: summary.hasInvalidCost
        )
        let migratedSummary = UsageSummary(
            requests: summary.requests,
            measuredRequests: summary.measuredRequests,
            reportedRequests: summary.reportedRequests,
            estimatedRequests: summary.estimatedRequests,
            unreportedRequests: summary.unreportedRequests,
            unsupportedRequests: summary.unsupportedRequests,
            hasReportedRequests: summary.hasReportedRequests,
            hasEstimatedRequests: summary.hasEstimatedRequests,
            hasUnreportedRequests: summary.hasUnreportedRequests,
            hasUnsupportedRequests: summary.hasUnsupportedRequests,
            excludedRequests: summary.excludedRequests,
            inputTokens: summary.inputTokens,
            outputTokens: summary.outputTokens,
            cachedInputTokens: summary.cachedInputTokens,
            cacheCreationInputTokens: summary.cacheCreationInputTokens,
            excludedCacheCreationTokens: summary.excludedCacheCreationTokens,
            cacheObservedInputTokens: summary.cacheObservedInputTokens,
            reasoningOutputTokens: summary.reasoningOutputTokens,
            totalTokens: summary.totalTokens,
            coverageRatio: summary.coverageRatio,
            estimatedCostUsd: summary.estimatedCostUsd,
            ocxNativeCostUsd: sumNative,
            supplementedCostUsd: summary.supplementedCostUsd,
            agyEstimatedCostUsd: summary.agyEstimatedCostUsd,
            actualSpendUsd: summary.actualSpendUsd,
            hasInvalidCost: sumInvalid,
            unpricedTokens: summary.unpricedTokens,
            throughputOutputTokens: summary.throughputOutputTokens,
            throughputDurationMs: summary.throughputDurationMs,
            throughputTokensPerSec: summary.throughputTokensPerSec,
            rawCacheHitRate: summary.rawCacheHitRate
        )

        let migratedDays = days.map { day in
            let (dayNative, dayInvalid) = recoverNative(
                native: day.ocxNativeCostUsd,
                estimated: day.estimatedCostUsd,
                supplemented: day.supplementedCostUsd,
                hasInvalid: day.hasInvalidCost
            )
            return UsageDayPoint(
                date: day.date,
                requests: day.requests,
                measuredRequests: day.measuredRequests,
                reportedRequests: day.reportedRequests,
                hasReportedRequests: day.hasReportedRequests,
                totalTokens: day.totalTokens,
                nonCachedTokens: day.nonCachedTokens,
                estimatedCostUsd: day.estimatedCostUsd,
                ocxNativeCostUsd: dayNative,
                supplementedCostUsd: day.supplementedCostUsd,
                actualSpendUsd: day.actualSpendUsd,
                hasInvalidCost: dayInvalid,
                unpricedTokens: day.unpricedTokens,
                models: day.models.map(migrateModel)
            )
        }

        let migratedProviders = providers.map { prov in
            let (provNative, provInvalid) = recoverNative(
                native: prov.ocxNativeCostUsd,
                estimated: prov.estimatedCostUsd,
                supplemented: prov.supplementedCostUsd,
                hasInvalid: prov.hasInvalidCost
            )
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
                estimatedCostUsd: prov.estimatedCostUsd,
                ocxNativeCostUsd: provNative,
                supplementedCostUsd: prov.supplementedCostUsd,
                actualSpendUsd: prov.actualSpendUsd,
                hasInvalidCost: provInvalid,
                unpricedTokens: prov.unpricedTokens
            )
        }

        let migratedApps = apps.map { app in
            let (appNative, appInvalid) = recoverNative(
                native: app.ocxNativeCostUsd,
                estimated: app.estimatedCostUsd,
                supplemented: 0,
                hasInvalid: app.hasInvalidCost
            )
            return UsageAppRow(
                id: app.id,
                client: app.client,
                requests: app.requests,
                measuredRequests: app.measuredRequests,
                tableFields: app.tableFields,
                excludedRequests: app.excludedRequests,
                totalTokens: app.totalTokens,
                shareRatio: app.shareRatio,
                estimatedCostUsd: app.estimatedCostUsd,
                ocxNativeCostUsd: appNative,
                hasInvalidCost: appInvalid,
                unpricedTokens: app.unpricedTokens,
                throughputTokensPerSec: app.throughputTokensPerSec
            )
        }

        let migratedAccounts = accounts.map { account in
            let (acctNative, acctInvalid) = recoverNative(
                native: account.ocxNativeCostUsd,
                estimated: account.estimatedCostUsd,
                supplemented: 0,
                hasInvalid: account.hasInvalidCost
            )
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
                estimatedCostUsd: account.estimatedCostUsd,
                ocxNativeCostUsd: acctNative,
                hasInvalidCost: acctInvalid,
                unpricedTokens: account.unpricedTokens,
                throughputTokensPerSec: account.throughputTokensPerSec
            )
        }

        return UsageReport(
            range: range,
            surface: surface,
            since: since,
            until: until,
            generatedAt: generatedAt,
            generatedLocalDay: generatedLocalDay,
            generatedTimeZoneIdentifier: generatedTimeZoneIdentifier,
            snapshotWindowStart: snapshotWindowStart,
            snapshotWindowEnd: snapshotWindowEnd,
            summary: migratedSummary,
            truncation: truncation,
            days: migratedDays,
            models: models.map(migrateModel),
            providers: migratedProviders,
            apps: migratedApps,
            accounts: migratedAccounts,
            participatingSources: participatingSources,
            exchangeRateReference: exchangeRateReference
        )
    }

    public var hasLowCoverage: Bool {
        summary.coverageRatio < 0.99
    }

    public var mayBeTruncated: Bool {
        truncation.isAnyTruncated || days.count >= 366
    }
}
