import Darwin
import Foundation

public struct ClaudeHistoryReader: Sendable {
    public static let allocationAlgorithmVersion: Int = 2
    private static let maxStatsFileBytes = 256 * 1024 * 1024

    private let filePath: String
    private let homeDirectory: String
    private let usesDefaultHomeRoot: Bool

    public init(
        filePath: String? = nil,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) {
        self.homeDirectory = homeDirectory
        if let filePath {
            self.filePath = filePath
            self.usesDefaultHomeRoot = false
        } else {
            self.filePath = URL(fileURLWithPath: homeDirectory)
                .appendingPathComponent(".claude/stats-cache.json")
                .path
            self.usesDefaultHomeRoot = true
        }
    }

    public var isRootInstalled: Bool {
        if usesDefaultHomeRoot {
            let claudeDir = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".claude", isDirectory: true).path
            return SourceRootCheck.directoryExists(atPath: claudeDir)
        }
        return SourceRootCheck.isCustomDatabaseInstalled(path: filePath, expectedParentName: ".claude")
    }

    public func modificationDate() -> Date? {
        let dirFD: Int32
        let fileName: String
        if usesDefaultHomeRoot {
            let claudeRoot = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".claude", isDirectory: true).path
            guard case .success(let dir) = LocalFileGuard.openVerifiedTrustedRoot(
                rootPath: claudeRoot,
                relativeComponents: []
            ) else {
                return nil
            }
            dirFD = dir.fd
            fileName = "stats-cache.json"
        } else {
            guard case .success(let dir) = LocalFileGuard.openVerifiedParentDirectory(forFilePath: filePath) else {
                return nil
            }
            dirFD = dir.fd
            fileName = dir.fileName
        }
        defer { Darwin.close(dirFD) }
        return LocalFileGuard.regularFileModificationDate(inDirectoryFD: dirFD, fileName: fileName)
    }

    public var resolvedFilePath: String {
        filePath
    }

    private struct RawStatsCache: Decodable {
        let version: Int?
        let lastComputedDate: String?
        let dailyActivity: LossyDecodableArray<RawActivity>?
        let dailyModelTokens: LossyDecodableArray<RawDailyModelTokens>?
        let modelUsage: [String: RawModelUsage]?
        let totalSessions: Int?
        let totalMessages: Int?
        let hourCounts: [String: Int]?
    }

    private struct RawActivity: Decodable {
        let date: String?
        let messageCount: Int?
        let sessionCount: Int?
        let toolCallCount: Int?
    }

    private struct RawDailyModelTokens: Decodable {
        let date: String?
        let tokensByModel: [String: Int64]?
    }

    private struct RawModelUsage: Decodable {
        let inputTokens: Int64?
        let outputTokens: Int64?
        let cacheReadInputTokens: Int64?
        let cacheCreationInputTokens: Int64?
    }

    public func readSummary() throws -> ClaudeArchiveSummary {
        let dirFD: Int32
        let canonicalDir: String
        let fileName: String
        if usesDefaultHomeRoot {
            let claudeRoot = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".claude", isDirectory: true).path
            switch LocalFileGuard.openVerifiedTrustedRoot(rootPath: claudeRoot, relativeComponents: []) {
            case .success(let dir):
                dirFD = dir.fd
                canonicalDir = dir.canonicalPath
                fileName = "stats-cache.json"
            case .failure(.missing):
                throw SourceError.fileMissing
            case .failure(.rejected(let reason)), .failure(.failed(let reason)):
                throw SourceError.decodeFailed(summary: TextSanitizer.sanitizeErrorSummary("claude stats read failed: \(reason)"))
            }
        } else {
            switch LocalFileGuard.openVerifiedParentDirectory(forFilePath: filePath) {
            case .success(let dir):
                dirFD = dir.fd
                canonicalDir = dir.canonicalDir
                fileName = dir.fileName
            case .failure(.missing):
                throw SourceError.fileMissing
            case .failure(.rejected(let reason)), .failure(.failed(let reason)):
                throw SourceError.decodeFailed(summary: TextSanitizer.sanitizeErrorSummary("claude stats read failed: \(reason)"))
            }
        }
        defer { Darwin.close(dirFD) }

        let data: Data
        switch LocalFileGuard.readVerifiedRegularFile(
            inDirectoryFD: dirFD,
            canonicalDirectory: canonicalDir,
            fileName: fileName,
            maxBytes: Self.maxStatsFileBytes
        ) {
        case .success(let bytes):
            data = bytes
        case .failure(.missing):
            throw SourceError.fileMissing
        case .failure(.rejected(let reason)), .failure(.failed(let reason)):
            throw SourceError.decodeFailed(summary: TextSanitizer.sanitizeErrorSummary("claude stats read failed: \(reason)"))
        }
        return try Self.decode(jsonData: data)
    }

    public static func decode(jsonData: Data) throws -> ClaudeArchiveSummary {
        let raw: RawStatsCache
        do {
            raw = try JSONDecoder().decode(RawStatsCache.self, from: jsonData)
        } catch {
            throw SourceError.decodeFailed(summary: TextSanitizer.sanitizeErrorSummary("claude stats decode failed: \(error.localizedDescription)"))
        }

        let version = raw.version ?? 0
        guard version >= 3 else {
            throw SourceError.decodeFailed(summary: "unsupported claude stats version \(version)")
        }

        let dailyTokens: [ClaudeDailyTokenPoint] = (raw.dailyModelTokens?.elements ?? []).compactMap { day in
            guard let date = day.date, !date.isEmpty else { return nil }
            let map = (day.tokensByModel ?? [:]).reduce(into: [String: Int64]()) { merged, entry in
                let key = ModelCanonicalizer.canonicalID(TextSanitizer.sanitize(entry.key))
                merged[key] = SaturatingMath.add(merged[key, default: 0], max(0, entry.value))
            }
            let sum = map.values.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1)) }
            return ClaudeDailyTokenPoint(date: date, nonCachedTokens: sum, tokensByModel: map)
        }
        .sorted { $0.date < $1.date }

        let dailyActivity: [ClaudeDailyActivityPoint] = (raw.dailyActivity?.elements ?? []).compactMap { day in
            guard let date = day.date, !date.isEmpty else { return nil }
            return ClaudeDailyActivityPoint(
                date: date,
                messageCount: max(0, day.messageCount ?? 0),
                sessionCount: max(0, day.sessionCount ?? 0),
                toolCallCount: max(0, day.toolCallCount ?? 0)
            )
        }
        .sorted { $0.date < $1.date }

        let activitySpan: DateSpan?
        if let first = dailyActivity.first?.date, let last = dailyActivity.last?.date {
            activitySpan = DateSpan(start: first, end: last)
        } else {
            activitySpan = nil
        }

        let tokenSpan: DateSpan?
        if let first = dailyTokens.first?.date, let last = dailyTokens.last?.date {
            tokenSpan = DateSpan(start: first, end: last)
        } else {
            tokenSpan = nil
        }

        let sanitizedLastComputed = raw.lastComputedDate.map { TextSanitizer.sanitize($0) }
        let pricingDay = tokenSpan?.end
            ?? activitySpan?.end
            ?? sanitizedLastComputed
            ?? TimestampNormalizer.dayString(from: Date())

        var dailyRawWeightsByModel: [String: [String: Int64]] = [:]
        for day in raw.dailyModelTokens?.elements ?? [] {
            guard let date = day.date, !date.isEmpty else { continue }
            let cleanDate = TextSanitizer.sanitize(date)
            for (rawModelKey, value) in day.tokensByModel ?? [:] {
                let weight = max(0, value)
                guard weight > 0 else { continue }
                var byDate = dailyRawWeightsByModel[rawModelKey] ?? [:]
                byDate[cleanDate] = SaturatingMath.add(byDate[cleanDate, default: 0], weight)
                dailyRawWeightsByModel[rawModelKey] = byDate
            }
        }

        var rawAllocations: [ClaudeRawModelAllocation] = []
        let fallbackDay = [tokenSpan?.end, activitySpan?.end, sanitizedLastComputed]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }

        for rawModelKey in (raw.modelUsage ?? [:]).keys.sorted() {
            guard let usage = raw.modelUsage?[rawModelKey] else { continue }
            let inp = max(0, usage.inputTokens ?? 0)
            let out = max(0, usage.outputTokens ?? 0)
            let cacheRead = max(0, usage.cacheReadInputTokens ?? 0)
            let cacheCreation = max(0, usage.cacheCreationInputTokens ?? 0)
            let totalModelTokens = SaturatingMath.add(inp, out, cacheRead, cacheCreation)
            let weights = (dailyRawWeightsByModel[rawModelKey] ?? [:])
                .map { ClaudeDailyModelWeight(date: $0.key, weight: $0.value) }
                .sorted { $0.date < $1.date }
            guard !weights.isEmpty || totalModelTokens > 0 || raw.modelUsage?[rawModelKey] != nil else { continue }
            let canonicalModel = ModelCanonicalizer.canonicalID(TextSanitizer.sanitize(rawModelKey))
            rawAllocations.append(
                ClaudeRawModelAllocation(
                    canonicalModel: canonicalModel,
                    inputTokens: inp,
                    outputTokens: out,
                    cacheReadInputTokens: cacheRead,
                    cacheCreationInputTokens: cacheCreation,
                    dailyWeights: weights
                )
            )
        }

        let built = buildModelsAndDailyUsage(
            rawAllocations: rawAllocations,
            fallbackDay: fallbackDay,
            pricingDay: pricingDay
        )

        var hourCounts: [Int: Int] = [:]
        for (key, value) in raw.hourCounts ?? [:] {
            if let hour = Int(key), (0...23).contains(hour) {
                hourCounts[hour] = max(0, value)
            }
        }

        return ClaudeArchiveSummary(
            version: version,
            lastComputedDate: sanitizedLastComputed,
            activitySpan: activitySpan,
            tokenSpan: tokenSpan,
            totalSessions: max(0, raw.totalSessions ?? 0),
            totalMessages: max(0, raw.totalMessages ?? 0),
            totalTokensIncludingCache: built.totalTokensIncludingCache,
            nonCachedTokens: built.nonCachedTokens,
            cacheReadTokens: built.cacheReadTokens,
            cacheCreationTokens: built.cacheCreationTokens,
            models: built.models,
            dailyNonCachedTokens: dailyTokens,
            dailyUsage: built.dailyUsage,
            dailyActivity: dailyActivity,
            hourCounts: hourCounts,
            estimatedCostUsd: built.estimatedCostUsd,
            unpricedTokens: built.unpricedTokens,
            rawModelAllocations: rawAllocations
        )
    }

    public static func applyingPricing(to summary: ClaudeArchiveSummary) -> ClaudeArchiveSummary {
        let pricingDay = summary.tokenSpan?.end
            ?? summary.activitySpan?.end
            ?? summary.lastComputedDate
            ?? TimestampNormalizer.dayString(from: Date())
        let fallbackDay = [summary.tokenSpan?.end, summary.activitySpan?.end, summary.lastComputedDate]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }

        if let rawAllocations = summary.rawModelAllocations, !rawAllocations.isEmpty {
            let built = buildModelsAndDailyUsage(
                rawAllocations: rawAllocations,
                fallbackDay: fallbackDay,
                pricingDay: pricingDay
            )
            return ClaudeArchiveSummary(
                version: summary.version,
                lastComputedDate: summary.lastComputedDate,
                activitySpan: summary.activitySpan,
                tokenSpan: summary.tokenSpan,
                totalSessions: summary.totalSessions,
                totalMessages: summary.totalMessages,
                totalTokensIncludingCache: summary.totalTokensIncludingCache,
                nonCachedTokens: summary.nonCachedTokens,
                cacheReadTokens: summary.cacheReadTokens,
                cacheCreationTokens: summary.cacheCreationTokens,
                models: built.models,
                dailyNonCachedTokens: summary.dailyNonCachedTokens,
                dailyUsage: built.dailyUsage,
                dailyActivity: summary.dailyActivity,
                hourCounts: summary.hourCounts,
                estimatedCostUsd: built.estimatedCostUsd,
                unpricedTokens: built.unpricedTokens,
                rawModelAllocations: rawAllocations
            )
        }

        if summary.dailyUsage.isEmpty {
            let priced = priceModels(summary.models, onDay: pricingDay)
            return ClaudeArchiveSummary(
                version: summary.version,
                lastComputedDate: summary.lastComputedDate,
                activitySpan: summary.activitySpan,
                tokenSpan: summary.tokenSpan,
                totalSessions: summary.totalSessions,
                totalMessages: summary.totalMessages,
                totalTokensIncludingCache: summary.totalTokensIncludingCache,
                nonCachedTokens: summary.nonCachedTokens,
                cacheReadTokens: summary.cacheReadTokens,
                cacheCreationTokens: summary.cacheCreationTokens,
                models: priced.models,
                dailyNonCachedTokens: summary.dailyNonCachedTokens,
                dailyUsage: [],
                dailyActivity: summary.dailyActivity,
                hourCounts: summary.hourCounts,
                estimatedCostUsd: priced.totalCostUsd,
                unpricedTokens: priced.unpricedTokens
            )
        }

        var weightsByModelAndDate: [String: [String: Int64]] = [:]
        for point in summary.dailyNonCachedTokens {
            for (model, weight) in point.tokensByModel where weight > 0 {
                let canonical = ModelCanonicalizer.canonicalID(TextSanitizer.sanitize(model))
                var byDate = weightsByModelAndDate[canonical] ?? [:]
                byDate[point.date] = SaturatingMath.add(byDate[point.date, default: 0], weight)
                weightsByModelAndDate[canonical] = byDate
            }
        }

        let sortedDays = summary.dailyUsage.sorted { $0.date < $1.date }
        var dayModelLookup: [String: [String: ClaudeModelRow]] = [:]
        for day in sortedDays {
            for row in day.models {
                dayModelLookup[row.model, default: [:]][day.date] = row
            }
        }

        struct AllocatedDayPricing {
            let cost: Double?
            let unpricedTokens: Int64
        }
        var allocatedByModelAndDate: [String: [String: AllocatedDayPricing]] = [:]
        var updatedModels: [ClaudeModelRow] = []
        updatedModels.reserveCapacity(summary.models.count)

        for orig in summary.models {
            let dayRows = (dayModelLookup[orig.model] ?? [:]).sorted { $0.key < $1.key }
            let rawWeights = dayRows.map { entry -> (date: String, weight: Int64) in
                let nonCachedWeight = weightsByModelAndDate[orig.model]?[entry.key] ?? 0
                return (date: entry.key, weight: nonCachedWeight)
            }
            let effectiveWeights: [(date: String, weight: Int64)]
            if rawWeights.contains(where: { $0.weight > 0 }) {
                effectiveWeights = rawWeights
            } else {
                effectiveWeights = dayRows.map { (date: $0.key, weight: max(0, $0.value.totalTokens)) }
            }

            let candidateDates = Array(effectiveWeights.reversed().map(\.date)) + [pricingDay]
            let baseline = resolveBaselineCost(
                model: orig.model,
                inputTokens: orig.inputTokens,
                outputTokens: orig.outputTokens,
                cacheReadInputTokens: orig.cacheReadInputTokens,
                cacheCreationInputTokens: orig.cacheCreationInputTokens,
                candidateDates: candidateDates
            )

            if !dayRows.isEmpty {
                if let totalCost = baseline.cost {
                    let dailyCosts = allocateDailyCosts(totalCost: totalCost, weights: effectiveWeights)
                    var map: [String: AllocatedDayPricing] = [:]
                    for (idx, entry) in dayRows.enumerated() {
                        map[entry.key] = AllocatedDayPricing(cost: dailyCosts[idx], unpricedTokens: 0)
                    }
                    allocatedByModelAndDate[orig.model] = map
                } else {
                    var map: [String: AllocatedDayPricing] = [:]
                    for entry in dayRows {
                        map[entry.key] = AllocatedDayPricing(cost: nil, unpricedTokens: max(0, entry.value.totalTokens))
                    }
                    allocatedByModelAndDate[orig.model] = map
                }
            }

            updatedModels.append(
                ClaudeModelRow(
                    model: orig.model,
                    inputTokens: orig.inputTokens,
                    outputTokens: orig.outputTokens,
                    cacheReadInputTokens: orig.cacheReadInputTokens,
                    cacheCreationInputTokens: orig.cacheCreationInputTokens,
                    estimatedCostUsd: baseline.cost,
                    unpricedTokens: baseline.unpricedTokens
                )
            )
        }

        let repricedDays: [ClaudeDailyUsagePoint] = summary.dailyUsage.map { day in
            var dayCost = 0.0
            var dayHasCost = false
            var dayUnpriced: Int64 = 0

            let dayModels: [ClaudeModelRow] = day.models.map { row in
                if let alloc = allocatedByModelAndDate[row.model]?[day.date] {
                    if let c = alloc.cost {
                        dayCost += c
                        dayHasCost = true
                    }
                    dayUnpriced = SaturatingMath.add(dayUnpriced, alloc.unpricedTokens)
                    return ClaudeModelRow(
                        model: row.model,
                        inputTokens: row.inputTokens,
                        outputTokens: row.outputTokens,
                        cacheReadInputTokens: row.cacheReadInputTokens,
                        cacheCreationInputTokens: row.cacheCreationInputTokens,
                        estimatedCostUsd: alloc.cost,
                        unpricedTokens: alloc.unpricedTokens
                    )
                }
                let fallback = resolveBaselineCost(
                    model: row.model,
                    inputTokens: row.inputTokens,
                    outputTokens: row.outputTokens,
                    cacheReadInputTokens: row.cacheReadInputTokens,
                    cacheCreationInputTokens: row.cacheCreationInputTokens,
                    candidateDates: [day.date, pricingDay]
                )
                if let c = fallback.cost {
                    dayCost += c
                    dayHasCost = true
                }
                dayUnpriced = SaturatingMath.add(dayUnpriced, fallback.unpricedTokens)
                return ClaudeModelRow(
                    model: row.model,
                    inputTokens: row.inputTokens,
                    outputTokens: row.outputTokens,
                    cacheReadInputTokens: row.cacheReadInputTokens,
                    cacheCreationInputTokens: row.cacheCreationInputTokens,
                    estimatedCostUsd: fallback.cost,
                    unpricedTokens: fallback.unpricedTokens
                )
            }

            return ClaudeDailyUsagePoint(
                date: day.date,
                inputTokens: day.inputTokens,
                outputTokens: day.outputTokens,
                cacheReadInputTokens: day.cacheReadInputTokens,
                cacheCreationInputTokens: day.cacheCreationInputTokens,
                estimatedCostUsd: dayHasCost ? dayCost : nil,
                unpricedTokens: dayUnpriced,
                models: dayModels
            )
        }

        let totalCostSum = updatedModels.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        let hasAnyCost = updatedModels.contains { $0.estimatedCostUsd != nil }
        let totalUnpriced = updatedModels.reduce(Int64(0)) { SaturatingMath.add($0, $1.unpricedTokens) }

        return ClaudeArchiveSummary(
            version: summary.version,
            lastComputedDate: summary.lastComputedDate,
            activitySpan: summary.activitySpan,
            tokenSpan: summary.tokenSpan,
            totalSessions: summary.totalSessions,
            totalMessages: summary.totalMessages,
            totalTokensIncludingCache: summary.totalTokensIncludingCache,
            nonCachedTokens: summary.nonCachedTokens,
            cacheReadTokens: summary.cacheReadTokens,
            cacheCreationTokens: summary.cacheCreationTokens,
            models: updatedModels,
            dailyNonCachedTokens: summary.dailyNonCachedTokens,
            dailyUsage: repricedDays,
            dailyActivity: summary.dailyActivity,
            hourCounts: summary.hourCounts,
            estimatedCostUsd: hasAnyCost ? totalCostSum : nil,
            unpricedTokens: totalUnpriced
        )
    }

    private struct BuiltPricingResult {
        let models: [ClaudeModelRow]
        let dailyUsage: [ClaudeDailyUsagePoint]
        let estimatedCostUsd: Double?
        let unpricedTokens: Int64
        let totalTokensIncludingCache: Int64
        let nonCachedTokens: Int64
        let cacheReadTokens: Int64
        let cacheCreationTokens: Int64
    }

    private static func buildModelsAndDailyUsage(
        rawAllocations: [ClaudeRawModelAllocation],
        fallbackDay: String?,
        pricingDay: String
    ) -> BuiltPricingResult {
        struct MutableSlice {
            var input: Int64 = 0
            var output: Int64 = 0
            var cacheRead: Int64 = 0
            var cacheCreation: Int64 = 0
            var costSum: Double = 0
            var hasCost: Bool = false
            var unpricedTokens: Int64 = 0
        }

        var dailySlices: [String: [String: MutableSlice]] = [:]
        var unallocatedByCanonical: [String: MutableSlice] = [:]

        for entry in rawAllocations {
            let weights = entry.dailyWeights
                .map { (date: $0.date, weight: $0.weight) }
                .sorted { $0.date < $1.date }
            let candidateDates = weights.isEmpty
                ? [fallbackDay, pricingDay].compactMap { $0 }
                : Array(weights.reversed().map(\.date)) + [fallbackDay, pricingDay].compactMap { $0 }

            let baseline = resolveBaselineCost(
                model: entry.canonicalModel,
                inputTokens: entry.inputTokens,
                outputTokens: entry.outputTokens,
                cacheReadInputTokens: entry.cacheReadInputTokens,
                cacheCreationInputTokens: entry.cacheCreationInputTokens,
                candidateDates: candidateDates
            )

            if weights.isEmpty {
                if let fallbackDay {
                    var dayMap = dailySlices[fallbackDay] ?? [:]
                    var cur = dayMap[entry.canonicalModel] ?? MutableSlice()
                    cur.input = SaturatingMath.add(cur.input, entry.inputTokens)
                    cur.output = SaturatingMath.add(cur.output, entry.outputTokens)
                    cur.cacheRead = SaturatingMath.add(cur.cacheRead, entry.cacheReadInputTokens)
                    cur.cacheCreation = SaturatingMath.add(cur.cacheCreation, entry.cacheCreationInputTokens)
                    if let c = baseline.cost {
                        cur.costSum += c
                        cur.hasCost = true
                    }
                    cur.unpricedTokens = SaturatingMath.add(cur.unpricedTokens, baseline.unpricedTokens)
                    dayMap[entry.canonicalModel] = cur
                    dailySlices[fallbackDay] = dayMap
                } else {
                    var cur = unallocatedByCanonical[entry.canonicalModel] ?? MutableSlice()
                    cur.input = SaturatingMath.add(cur.input, entry.inputTokens)
                    cur.output = SaturatingMath.add(cur.output, entry.outputTokens)
                    cur.cacheRead = SaturatingMath.add(cur.cacheRead, entry.cacheReadInputTokens)
                    cur.cacheCreation = SaturatingMath.add(cur.cacheCreation, entry.cacheCreationInputTokens)
                    if let c = baseline.cost {
                        cur.costSum += c
                        cur.hasCost = true
                    }
                    cur.unpricedTokens = SaturatingMath.add(cur.unpricedTokens, baseline.unpricedTokens)
                    unallocatedByCanonical[entry.canonicalModel] = cur
                }
                continue
            }

            let allocInp = allocateLargestRemainder(total: entry.inputTokens, weights: weights)
            let allocOut = allocateLargestRemainder(total: entry.outputTokens, weights: weights)
            let allocCacheRead = allocateLargestRemainder(total: entry.cacheReadInputTokens, weights: weights)
            let allocCacheCreation = allocateLargestRemainder(total: entry.cacheCreationInputTokens, weights: weights)
            let allocCosts: [Double]? = baseline.cost.map { allocateDailyCosts(totalCost: $0, weights: weights) }

            for index in weights.indices {
                let date = weights[index].date
                var dayMap = dailySlices[date] ?? [:]
                var cur = dayMap[entry.canonicalModel] ?? MutableSlice()
                cur.input = SaturatingMath.add(cur.input, allocInp[index])
                cur.output = SaturatingMath.add(cur.output, allocOut[index])
                cur.cacheRead = SaturatingMath.add(cur.cacheRead, allocCacheRead[index])
                cur.cacheCreation = SaturatingMath.add(cur.cacheCreation, allocCacheCreation[index])
                if let allocCosts {
                    cur.costSum += allocCosts[index]
                    cur.hasCost = true
                } else {
                    let sliceTokens = SaturatingMath.add(
                        allocInp[index],
                        allocOut[index],
                        allocCacheRead[index],
                        allocCacheCreation[index]
                    )
                    cur.unpricedTokens = SaturatingMath.add(cur.unpricedTokens, sliceTokens)
                }
                dayMap[entry.canonicalModel] = cur
                dailySlices[date] = dayMap
            }
        }

        var mergedByModel: [String: MutableSlice] = [:]
        var dailyUsagePoints: [ClaudeDailyUsagePoint] = []
        dailyUsagePoints.reserveCapacity(dailySlices.count)

        for date in dailySlices.keys.sorted() {
            let modelMap = dailySlices[date] ?? [:]
            let dayModels: [ClaudeModelRow] = modelMap.map { model, s in
                ClaudeModelRow(
                    model: model,
                    inputTokens: s.input,
                    outputTokens: s.output,
                    cacheReadInputTokens: s.cacheRead,
                    cacheCreationInputTokens: s.cacheCreation,
                    estimatedCostUsd: s.hasCost ? s.costSum : nil,
                    unpricedTokens: s.hasCost ? 0 : s.unpricedTokens
                )
            }
            .sorted {
                if $0.totalTokens != $1.totalTokens {
                    return $0.totalTokens > $1.totalTokens
                }
                return $0.model < $1.model
            }

            var dayInp: Int64 = 0
            var dayOut: Int64 = 0
            var dayCacheR: Int64 = 0
            var dayCacheW: Int64 = 0
            var dayCost = 0.0
            var dayHasCost = false
            var dayUnpriced: Int64 = 0
            for row in dayModels {
                dayInp = SaturatingMath.add(dayInp, row.inputTokens)
                dayOut = SaturatingMath.add(dayOut, row.outputTokens)
                dayCacheR = SaturatingMath.add(dayCacheR, row.cacheReadInputTokens)
                dayCacheW = SaturatingMath.add(dayCacheW, row.cacheCreationInputTokens)
                if let cost = row.estimatedCostUsd {
                    dayCost += cost
                    dayHasCost = true
                }
                dayUnpriced = SaturatingMath.add(dayUnpriced, row.unpricedTokens)

                var m = mergedByModel[row.model] ?? MutableSlice()
                m.input = SaturatingMath.add(m.input, row.inputTokens)
                m.output = SaturatingMath.add(m.output, row.outputTokens)
                m.cacheRead = SaturatingMath.add(m.cacheRead, row.cacheReadInputTokens)
                m.cacheCreation = SaturatingMath.add(m.cacheCreation, row.cacheCreationInputTokens)
                if let cost = row.estimatedCostUsd {
                    m.costSum += cost
                    m.hasCost = true
                }
                m.unpricedTokens = SaturatingMath.add(m.unpricedTokens, row.unpricedTokens)
                mergedByModel[row.model] = m
            }

            dailyUsagePoints.append(
                ClaudeDailyUsagePoint(
                    date: date,
                    inputTokens: dayInp,
                    outputTokens: dayOut,
                    cacheReadInputTokens: dayCacheR,
                    cacheCreationInputTokens: dayCacheW,
                    estimatedCostUsd: dayHasCost ? dayCost : nil,
                    unpricedTokens: dayUnpriced,
                    models: dayModels
                )
            )
        }

        for (model, extra) in unallocatedByCanonical {
            var m = mergedByModel[model] ?? MutableSlice()
            m.input = SaturatingMath.add(m.input, extra.input)
            m.output = SaturatingMath.add(m.output, extra.output)
            m.cacheRead = SaturatingMath.add(m.cacheRead, extra.cacheRead)
            m.cacheCreation = SaturatingMath.add(m.cacheCreation, extra.cacheCreation)
            if extra.hasCost {
                m.costSum += extra.costSum
                m.hasCost = true
            }
            m.unpricedTokens = SaturatingMath.add(m.unpricedTokens, extra.unpricedTokens)
            mergedByModel[model] = m
        }

        let models: [ClaudeModelRow] = mergedByModel.map { model, s in
            ClaudeModelRow(
                model: model,
                inputTokens: s.input,
                outputTokens: s.output,
                cacheReadInputTokens: s.cacheRead,
                cacheCreationInputTokens: s.cacheCreation,
                estimatedCostUsd: s.hasCost ? s.costSum : nil,
                unpricedTokens: s.hasCost ? 0 : s.unpricedTokens
            )
        }
        .sorted {
            if $0.totalTokens != $1.totalTokens {
                return $0.totalTokens > $1.totalTokens
            }
            return $0.model < $1.model
        }

        let totalCostSum = models.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        let hasAnyCost = models.contains { $0.estimatedCostUsd != nil }
        let totalUnpriced = models.reduce(Int64(0)) { SaturatingMath.add($0, $1.unpricedTokens) }

        let nonCached = models.reduce(Int64(0)) { SaturatingMath.add($0, $1.nonCachedTokens) }
        let cacheRead = models.reduce(Int64(0)) { SaturatingMath.add($0, $1.cacheReadInputTokens) }
        let cacheCreation = models.reduce(Int64(0)) { SaturatingMath.add($0, $1.cacheCreationInputTokens) }
        let totalIncludingCache = SaturatingMath.add(nonCached, cacheRead, cacheCreation)

        return BuiltPricingResult(
            models: models,
            dailyUsage: dailyUsagePoints,
            estimatedCostUsd: hasAnyCost ? totalCostSum : nil,
            unpricedTokens: totalUnpriced,
            totalTokensIncludingCache: totalIncludingCache,
            nonCachedTokens: nonCached,
            cacheReadTokens: cacheRead,
            cacheCreationTokens: cacheCreation
        )
    }

    private static func resolveBaselineCost(
        model: String,
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadInputTokens: Int64,
        cacheCreationInputTokens: Int64,
        candidateDates: [String]
    ) -> (cost: Double?, unpricedTokens: Int64) {
        let totalTokens = SaturatingMath.add(
            max(0, inputTokens),
            max(0, outputTokens),
            max(0, cacheReadInputTokens),
            max(0, cacheCreationInputTokens)
        )
        var seen = Set<String>()
        for day in candidateDates where seen.insert(day).inserted {
            if let price = ModelPriceCatalog.price(for: model, onDay: day) {
                let tokens = PricedTokenCounts(
                    uncachedInput: max(0, inputTokens),
                    cacheRead: max(0, cacheReadInputTokens),
                    cacheWrite: max(0, cacheCreationInputTokens),
                    output: max(0, outputTokens)
                )
                return (
                    cost: ModelPriceCatalog.cost(of: tokens, at: price, longContextAware: false),
                    unpricedTokens: 0
                )
            }
        }
        return (cost: nil, unpricedTokens: totalTokens)
    }

    private static func allocateDailyCosts(
        totalCost: Double,
        weights: [(date: String, weight: Int64)]
    ) -> [Double] {
        guard !weights.isEmpty else { return [] }
        let safeTotal = max(0.0, totalCost)
        let totalWeight = weights.reduce(0.0) { $0 + Double(max(0, $1.weight)) }
        guard totalWeight > 0 else {
            var fallback = Array(repeating: 0.0, count: weights.count)
            fallback[weights.count - 1] = safeTotal
            return fallback
        }

        let lastActiveIndex = weights.lastIndex(where: { $0.weight > 0 }) ?? (weights.count - 1)
        var result = Array(repeating: 0.0, count: weights.count)
        var runningSum = 0.0
        for index in weights.indices {
            if index == lastActiveIndex {
                result[index] = max(0.0, safeTotal - runningSum)
            } else {
                let weight = max(0, weights[index].weight)
                guard weight > 0 else { continue }
                let rawShare = safeTotal * (Double(weight) / totalWeight)
                let bounded = min(rawShare, max(0.0, safeTotal - runningSum))
                result[index] = bounded
                runningSum += bounded
            }
        }
        return result
    }

    private static func allocateLargestRemainder(
        total: Int64,
        weights: [(date: String, weight: Int64)]
    ) -> [Int64] {
        guard !weights.isEmpty else { return [] }
        let safeTotal = max(0, total)
        guard safeTotal > 0 else {
            return Array(repeating: 0, count: weights.count)
        }
        if weights.count == 1 {
            return [safeTotal]
        }

        let totalWeight = weights.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1.weight)) }
        guard totalWeight > 0 else {
            return Array(repeating: 0, count: weights.count)
        }

        let denom = UInt64(totalWeight)
        let target = UInt64(safeTotal)
        var base = [Int64](repeating: 0, count: weights.count)
        var remainders = [UInt64](repeating: 0, count: weights.count)
        var allocatedSum: Int64 = 0

        for idx in weights.indices {
            let w = UInt64(max(0, weights[idx].weight))
            if w == 0 {
                continue
            }
            if w == denom {
                base[idx] = safeTotal
                remainders[idx] = 0
                allocatedSum = SaturatingMath.add(allocatedSum, safeTotal)
            } else {
                let prod = target.multipliedFullWidth(by: w)
                let (q, r) = denom.dividingFullWidth(prod)
                let part = Int64(q)
                base[idx] = part
                remainders[idx] = r
                allocatedSum = SaturatingMath.add(allocatedSum, part)
            }
        }

        let deficit = Int(safeTotal - allocatedSum)
        if deficit > 0 {
            let ranked = weights.indices.sorted { lhs, rhs in
                if remainders[lhs] != remainders[rhs] {
                    return remainders[lhs] > remainders[rhs]
                }
                if weights[lhs].weight != weights[rhs].weight {
                    return weights[lhs].weight > weights[rhs].weight
                }
                return weights[lhs].date < weights[rhs].date
            }
            for i in 0..<min(deficit, ranked.count) {
                base[ranked[i]] += 1
            }
        }

        return base
    }

    private static func priceModels(
        _ rows: [ClaudeModelRow],
        onDay pricingDay: String
    ) -> (models: [ClaudeModelRow], totalCostUsd: Double?, unpricedTokens: Int64) {
        var totalCostSum = 0.0
        var hasAnyCost = false
        var totalUnpriced: Int64 = 0

        let pricedRows: [ClaudeModelRow] = rows.map { row in
            let modelTotal = row.totalTokens
            if let price = ModelPriceCatalog.price(for: row.model, onDay: pricingDay) {
                let tokens = PricedTokenCounts(
                    uncachedInput: row.inputTokens,
                    cacheRead: row.cacheReadInputTokens,
                    cacheWrite: row.cacheCreationInputTokens,
                    output: row.outputTokens
                )
                let cost = ModelPriceCatalog.cost(of: tokens, at: price, longContextAware: false)
                totalCostSum += cost
                hasAnyCost = true
                return ClaudeModelRow(
                    model: row.model,
                    inputTokens: row.inputTokens,
                    outputTokens: row.outputTokens,
                    cacheReadInputTokens: row.cacheReadInputTokens,
                    cacheCreationInputTokens: row.cacheCreationInputTokens,
                    estimatedCostUsd: cost,
                    unpricedTokens: 0
                )
            } else {
                let unpriced = max(0, modelTotal)
                totalUnpriced = SaturatingMath.add(totalUnpriced, unpriced)
                return ClaudeModelRow(
                    model: row.model,
                    inputTokens: row.inputTokens,
                    outputTokens: row.outputTokens,
                    cacheReadInputTokens: row.cacheReadInputTokens,
                    cacheCreationInputTokens: row.cacheCreationInputTokens,
                    estimatedCostUsd: nil,
                    unpricedTokens: unpriced
                )
            }
        }

        return (pricedRows, hasAnyCost ? totalCostSum : nil, totalUnpriced)
    }
}
