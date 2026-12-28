import Foundation
import QuotaShared

public struct DateSpan: Equatable, Codable, Sendable {
    public let start: String
    public let end: String

    public init(start: String, end: String) {
        self.start = start
        self.end = end
    }
}

public struct CodexLegacySummary: Equatable, Codable, Sendable {
    public let timeZoneIdentifier: String?
    public let cutoffDate: Date
    public let span: DateSpan?
    public let threadCount: Int
    public let mainThreadCount: Int
    public let subagentThreadCount: Int
    public let straddlingThreadCount: Int
    public let cumulativeTokensUsed: Int64
    public let modelBreakdown: [CodexLegacyModelRow]
    public let dailyByCreatedDate: [CodexLegacyDayPoint]

    public init(
        cutoffDate: Date,
        span: DateSpan?,
        threadCount: Int,
        mainThreadCount: Int,
        subagentThreadCount: Int,
        straddlingThreadCount: Int,
        cumulativeTokensUsed: Int64,
        modelBreakdown: [CodexLegacyModelRow],
        dailyByCreatedDate: [CodexLegacyDayPoint],
        timeZoneIdentifier: String? = TimeZone.current.identifier
    ) {
        self.timeZoneIdentifier = timeZoneIdentifier.flatMap { TimeZone(identifier: $0)?.identifier }
        self.cutoffDate = cutoffDate
        self.span = span
        self.threadCount = threadCount
        self.mainThreadCount = mainThreadCount
        self.subagentThreadCount = subagentThreadCount
        self.straddlingThreadCount = straddlingThreadCount
        self.cumulativeTokensUsed = cumulativeTokensUsed
        self.modelBreakdown = modelBreakdown
        self.dailyByCreatedDate = dailyByCreatedDate
    }
}

public struct CodexLegacyModelRow: Identifiable, Equatable, Codable, Sendable {
    public var id: String { model }
    public let model: String
    public let threadCount: Int
    public let cumulativeTokensUsed: Int64

    public init(model: String, threadCount: Int, cumulativeTokensUsed: Int64) {
        self.model = TextSanitizer.sanitizeField(model)
        self.threadCount = threadCount
        self.cumulativeTokensUsed = cumulativeTokensUsed
    }

    private enum CodingKeys: String, CodingKey {
        case model, threadCount, cumulativeTokensUsed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            model: try c.decode(String.self, forKey: .model),
            threadCount: try c.decode(Int.self, forKey: .threadCount),
            cumulativeTokensUsed: try c.decode(Int64.self, forKey: .cumulativeTokensUsed)
        )
    }
}

extension CodexLegacySummary {
    public func sanitized() -> CodexLegacySummary {
        CodexLegacySummary(
            cutoffDate: cutoffDate,
            span: span,
            threadCount: threadCount,
            mainThreadCount: mainThreadCount,
            subagentThreadCount: subagentThreadCount,
            straddlingThreadCount: straddlingThreadCount,
            cumulativeTokensUsed: cumulativeTokensUsed,
            modelBreakdown: modelBreakdown.map {
                CodexLegacyModelRow(model: $0.model, threadCount: $0.threadCount, cumulativeTokensUsed: $0.cumulativeTokensUsed)
            },
            dailyByCreatedDate: dailyByCreatedDate,
            timeZoneIdentifier: timeZoneIdentifier
        )
    }
}

public struct CodexLegacyDayPoint: Identifiable, Equatable, Codable, Sendable {
    public var id: String { date }
    public let date: String
    public let threadCount: Int
    public let cumulativeTokensUsed: Int64

    public init(date: String, threadCount: Int, cumulativeTokensUsed: Int64) {
        self.date = date
        self.threadCount = threadCount
        self.cumulativeTokensUsed = cumulativeTokensUsed
    }
}

public struct ClaudeArchiveSummary: Equatable, Codable, Sendable {
    public let version: Int
    public let lastComputedDate: String?
    public let activitySpan: DateSpan?
    public let tokenSpan: DateSpan?
    public let totalSessions: Int
    public let totalMessages: Int
    public let totalTokensIncludingCache: Int64
    public let nonCachedTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheCreationTokens: Int64
    public let models: [ClaudeModelRow]
    public let dailyNonCachedTokens: [ClaudeDailyTokenPoint]
    public let dailyUsage: [ClaudeDailyUsagePoint]
    public let dailyActivity: [ClaudeDailyActivityPoint]
    public let hourCounts: [Int: Int]
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64
    public let rawModelAllocations: [ClaudeRawModelAllocation]?

    public init(
        version: Int,
        lastComputedDate: String?,
        activitySpan: DateSpan?,
        tokenSpan: DateSpan?,
        totalSessions: Int,
        totalMessages: Int,
        totalTokensIncludingCache: Int64,
        nonCachedTokens: Int64,
        cacheReadTokens: Int64,
        cacheCreationTokens: Int64,
        models: [ClaudeModelRow],
        dailyNonCachedTokens: [ClaudeDailyTokenPoint],
        dailyUsage: [ClaudeDailyUsagePoint] = [],
        dailyActivity: [ClaudeDailyActivityPoint],
        hourCounts: [Int: Int],
        estimatedCostUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        rawModelAllocations: [ClaudeRawModelAllocation]? = nil
    ) {
        self.version = version
        self.lastComputedDate = lastComputedDate
        self.activitySpan = activitySpan
        self.tokenSpan = tokenSpan
        self.totalSessions = totalSessions
        self.totalMessages = totalMessages
        self.totalTokensIncludingCache = totalTokensIncludingCache
        self.nonCachedTokens = nonCachedTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheCreationTokens = cacheCreationTokens
        self.models = models
        self.dailyNonCachedTokens = dailyNonCachedTokens
        self.dailyUsage = dailyUsage
        self.dailyActivity = dailyActivity
        self.hourCounts = hourCounts
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
        self.rawModelAllocations = rawModelAllocations
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case lastComputedDate
        case activitySpan
        case tokenSpan
        case totalSessions
        case totalMessages
        case totalTokensIncludingCache
        case nonCachedTokens
        case cacheReadTokens
        case cacheCreationTokens
        case models
        case dailyNonCachedTokens
        case dailyUsage
        case dailyActivity
        case hourCounts
        case estimatedCostUsd
        case unpricedTokens
        case rawModelAllocations
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try c.decode(Int.self, forKey: .version)
        self.lastComputedDate = try c.decodeIfPresent(String.self, forKey: .lastComputedDate).map { TextSanitizer.sanitize($0) }
        self.activitySpan = try c.decodeIfPresent(DateSpan.self, forKey: .activitySpan)
        self.tokenSpan = try c.decodeIfPresent(DateSpan.self, forKey: .tokenSpan)
        self.totalSessions = try c.decode(Int.self, forKey: .totalSessions)
        self.totalMessages = try c.decode(Int.self, forKey: .totalMessages)
        self.totalTokensIncludingCache = try c.decode(Int64.self, forKey: .totalTokensIncludingCache)
        self.nonCachedTokens = try c.decode(Int64.self, forKey: .nonCachedTokens)
        self.cacheReadTokens = try c.decode(Int64.self, forKey: .cacheReadTokens)
        self.cacheCreationTokens = try c.decode(Int64.self, forKey: .cacheCreationTokens)
        self.models = try c.decode([ClaudeModelRow].self, forKey: .models)
        self.dailyNonCachedTokens = try c.decode([ClaudeDailyTokenPoint].self, forKey: .dailyNonCachedTokens)
        self.dailyUsage = try c.decodeIfPresent([ClaudeDailyUsagePoint].self, forKey: .dailyUsage) ?? []
        self.dailyActivity = try c.decode([ClaudeDailyActivityPoint].self, forKey: .dailyActivity)
        self.hourCounts = try c.decode([Int: Int].self, forKey: .hourCounts)
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.rawModelAllocations = try c.decodeIfPresent([ClaudeRawModelAllocation].self, forKey: .rawModelAllocations)
    }

    public func sanitized() -> ClaudeArchiveSummary {
        ClaudeArchiveSummary(
            version: version,
            lastComputedDate: lastComputedDate.map { TextSanitizer.sanitize($0) },
            activitySpan: activitySpan,
            tokenSpan: tokenSpan,
            totalSessions: totalSessions,
            totalMessages: totalMessages,
            totalTokensIncludingCache: totalTokensIncludingCache,
            nonCachedTokens: nonCachedTokens,
            cacheReadTokens: cacheReadTokens,
            cacheCreationTokens: cacheCreationTokens,
            models: models.map {
                ClaudeModelRow(
                    model: $0.model,
                    inputTokens: $0.inputTokens,
                    outputTokens: $0.outputTokens,
                    cacheReadInputTokens: $0.cacheReadInputTokens,
                    cacheCreationInputTokens: $0.cacheCreationInputTokens,
                    estimatedCostUsd: $0.estimatedCostUsd,
                    unpricedTokens: $0.unpricedTokens
                )
            },
            dailyNonCachedTokens: dailyNonCachedTokens.map {
                ClaudeDailyTokenPoint(date: $0.date, nonCachedTokens: $0.nonCachedTokens, tokensByModel: $0.tokensByModel)
            },
            dailyUsage: dailyUsage.map { $0.sanitized() },
            dailyActivity: dailyActivity,
            hourCounts: hourCounts,
            estimatedCostUsd: estimatedCostUsd,
            unpricedTokens: unpricedTokens,
            rawModelAllocations: rawModelAllocations?.map { $0.sanitized() }
        )
    }

    public var cacheShareRatio: Double? {
        guard totalTokensIncludingCache > 0 else { return nil }
        let cachedTotal = SaturatingMath.add(max(0, cacheReadTokens), max(0, cacheCreationTokens))
        return Double(cachedTotal) / Double(totalTokensIncludingCache)
    }
}

public struct ClaudeDailyModelWeight: Equatable, Codable, Sendable {
    public let date: String
    public let weight: Int64

    public init(date: String, weight: Int64) {
        self.date = TextSanitizer.sanitize(date)
        self.weight = max(0, weight)
    }

    public func sanitized() -> ClaudeDailyModelWeight {
        ClaudeDailyModelWeight(date: date, weight: weight)
    }
}

public struct ClaudeRawModelAllocation: Equatable, Codable, Sendable {
    public let canonicalModel: String
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadInputTokens: Int64
    public let cacheCreationInputTokens: Int64
    public let dailyWeights: [ClaudeDailyModelWeight]

    public init(
        canonicalModel: String,
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadInputTokens: Int64,
        cacheCreationInputTokens: Int64,
        dailyWeights: [ClaudeDailyModelWeight]
    ) {
        self.canonicalModel = TextSanitizer.sanitizeField(canonicalModel)
        self.inputTokens = max(0, inputTokens)
        self.outputTokens = max(0, outputTokens)
        self.cacheReadInputTokens = max(0, cacheReadInputTokens)
        self.cacheCreationInputTokens = max(0, cacheCreationInputTokens)
        self.dailyWeights = dailyWeights.map { $0.sanitized() }
    }

    public func sanitized() -> ClaudeRawModelAllocation {
        ClaudeRawModelAllocation(
            canonicalModel: canonicalModel,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheReadInputTokens: cacheReadInputTokens,
            cacheCreationInputTokens: cacheCreationInputTokens,
            dailyWeights: dailyWeights.map { $0.sanitized() }
        )
    }
}

public struct ClaudeModelRow: Identifiable, Equatable, Codable, Sendable {
    public var id: String { model }
    public let model: String
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadInputTokens: Int64
    public let cacheCreationInputTokens: Int64
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64

    public init(
        model: String,
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadInputTokens: Int64,
        cacheCreationInputTokens: Int64,
        estimatedCostUsd: Double? = nil,
        unpricedTokens: Int64 = 0
    ) {
        self.model = TextSanitizer.sanitizeField(model)
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadInputTokens = cacheReadInputTokens
        self.cacheCreationInputTokens = cacheCreationInputTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
    }

    private enum CodingKeys: String, CodingKey {
        case model
        case inputTokens
        case outputTokens
        case cacheReadInputTokens
        case cacheCreationInputTokens
        case estimatedCostUsd
        case unpricedTokens
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.model = TextSanitizer.sanitizeField(try c.decode(String.self, forKey: .model))
        self.inputTokens = try c.decode(Int64.self, forKey: .inputTokens)
        self.outputTokens = try c.decode(Int64.self, forKey: .outputTokens)
        self.cacheReadInputTokens = try c.decode(Int64.self, forKey: .cacheReadInputTokens)
        self.cacheCreationInputTokens = try c.decode(Int64.self, forKey: .cacheCreationInputTokens)
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
    }

    public var nonCachedTokens: Int64 {
        SaturatingMath.add(max(0, inputTokens), max(0, outputTokens))
    }

    public var totalTokens: Int64 {
        SaturatingMath.add(
            max(0, inputTokens),
            max(0, outputTokens),
            max(0, cacheReadInputTokens),
            max(0, cacheCreationInputTokens)
        )
    }
}

public struct ClaudeDailyTokenPoint: Identifiable, Equatable, Codable, Sendable {
    public var id: String { date }
    public let date: String
    public let nonCachedTokens: Int64
    public let tokensByModel: [String: Int64]

    public init(date: String, nonCachedTokens: Int64, tokensByModel: [String: Int64]) {
        self.date = date
        self.nonCachedTokens = nonCachedTokens
        self.tokensByModel = tokensByModel.reduce(into: [String: Int64]()) { acc, entry in
            let safeKey = TextSanitizer.sanitize(entry.key)
            acc[safeKey] = SaturatingMath.add(acc[safeKey, default: 0], max(0, entry.value))
        }
    }

    private enum CodingKeys: String, CodingKey {
        case date, nonCachedTokens, tokensByModel
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            date: try c.decode(String.self, forKey: .date),
            nonCachedTokens: try c.decode(Int64.self, forKey: .nonCachedTokens),
            tokensByModel: try c.decode([String: Int64].self, forKey: .tokensByModel)
        )
    }
}

public struct ClaudeDailyUsagePoint: Identifiable, Equatable, Codable, Sendable {
    public var id: String { date }
    public let date: String
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadInputTokens: Int64
    public let cacheCreationInputTokens: Int64
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64
    public let models: [ClaudeModelRow]

    public init(
        date: String,
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadInputTokens: Int64,
        cacheCreationInputTokens: Int64,
        estimatedCostUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        models: [ClaudeModelRow]
    ) {
        self.date = TextSanitizer.sanitize(date)
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadInputTokens = cacheReadInputTokens
        self.cacheCreationInputTokens = cacheCreationInputTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
        self.models = models
    }

    private enum CodingKeys: String, CodingKey {
        case date
        case inputTokens
        case outputTokens
        case cacheReadInputTokens
        case cacheCreationInputTokens
        case estimatedCostUsd
        case unpricedTokens
        case models
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            date: try c.decode(String.self, forKey: .date),
            inputTokens: try c.decode(Int64.self, forKey: .inputTokens),
            outputTokens: try c.decode(Int64.self, forKey: .outputTokens),
            cacheReadInputTokens: try c.decode(Int64.self, forKey: .cacheReadInputTokens),
            cacheCreationInputTokens: try c.decode(Int64.self, forKey: .cacheCreationInputTokens),
            estimatedCostUsd: try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd),
            unpricedTokens: try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0,
            models: try c.decode([ClaudeModelRow].self, forKey: .models)
        )
    }

    public var nonCachedTokens: Int64 {
        SaturatingMath.add(max(0, inputTokens), max(0, outputTokens))
    }

    public var inputTokensIncludingCache: Int64 {
        SaturatingMath.add(
            max(0, inputTokens),
            max(0, cacheReadInputTokens),
            max(0, cacheCreationInputTokens)
        )
    }

    public var totalTokens: Int64 {
        SaturatingMath.add(
            max(0, inputTokens),
            max(0, outputTokens),
            max(0, cacheReadInputTokens),
            max(0, cacheCreationInputTokens)
        )
    }

    public func sanitized() -> ClaudeDailyUsagePoint {
        ClaudeDailyUsagePoint(
            date: date,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheReadInputTokens: cacheReadInputTokens,
            cacheCreationInputTokens: cacheCreationInputTokens,
            estimatedCostUsd: estimatedCostUsd,
            unpricedTokens: unpricedTokens,
            models: models.map {
                ClaudeModelRow(
                    model: $0.model,
                    inputTokens: $0.inputTokens,
                    outputTokens: $0.outputTokens,
                    cacheReadInputTokens: $0.cacheReadInputTokens,
                    cacheCreationInputTokens: $0.cacheCreationInputTokens,
                    estimatedCostUsd: $0.estimatedCostUsd,
                    unpricedTokens: $0.unpricedTokens
                )
            }
        )
    }
}

public struct ClaudeDailyActivityPoint: Identifiable, Equatable, Codable, Sendable {
    public var id: String { date }
    public let date: String
    public let messageCount: Int
    public let sessionCount: Int
    public let toolCallCount: Int

    public init(date: String, messageCount: Int, sessionCount: Int, toolCallCount: Int) {
        self.date = date
        self.messageCount = messageCount
        self.sessionCount = sessionCount
        self.toolCallCount = toolCallCount
    }
}

public struct AntigravityWorkspaceRow: Identifiable, Equatable, Codable, Sendable {
    public static let unspecifiedKey = "__unspecified__"

    public var id: String { workspaceName }
    public let workspaceName: String
    public let conversationCount: Int
    public let stepCount: Int

    public init(workspaceName: String, conversationCount: Int, stepCount: Int) {
        self.workspaceName = TextSanitizer.sanitizeField(workspaceName)
        self.conversationCount = conversationCount
        self.stepCount = stepCount
    }

    public func localizedWorkspaceName(locale: Locale = .current) -> String {
        if workspaceName == Self.unspecifiedKey
            || workspaceName == CoreL10n.string("common.unspecified", locale: Locale(identifier: "zh-Hans")) {
            return CoreL10n.string("common.unspecified", locale: locale)
        }
        return workspaceName
    }

    private enum CodingKeys: String, CodingKey {
        case workspaceName, conversationCount, stepCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            workspaceName: try c.decode(String.self, forKey: .workspaceName),
            conversationCount: try c.decode(Int.self, forKey: .conversationCount),
            stepCount: try c.decode(Int.self, forKey: .stepCount)
        )
    }
}

public struct AntigravityArchiveSummary: Equatable, Codable, Sendable {
    public let totalConversations: Int
    public let topLevelConversations: Int
    public let subagentConversations: Int
    public let undatedConversationCount: Int
    public let totalSteps: Int
    public let span: DateSpan?
    public let dailyByModifiedDate: [AntigravityDayPoint]
    public let workspaces: [AntigravityWorkspaceRow]

    public init(
        totalConversations: Int,
        topLevelConversations: Int,
        subagentConversations: Int,
        undatedConversationCount: Int,
        totalSteps: Int,
        span: DateSpan?,
        dailyByModifiedDate: [AntigravityDayPoint],
        workspaces: [AntigravityWorkspaceRow] = []
    ) {
        self.totalConversations = totalConversations
        self.topLevelConversations = topLevelConversations
        self.subagentConversations = subagentConversations
        self.undatedConversationCount = undatedConversationCount
        self.totalSteps = totalSteps
        self.span = span
        self.dailyByModifiedDate = dailyByModifiedDate
        self.workspaces = workspaces
    }

    private enum CodingKeys: String, CodingKey {
        case totalConversations
        case topLevelConversations
        case subagentConversations
        case undatedConversationCount
        case totalSteps
        case span
        case dailyByModifiedDate
        case workspaces
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.totalConversations = try container.decode(Int.self, forKey: .totalConversations)
        self.topLevelConversations = try container.decode(Int.self, forKey: .topLevelConversations)
        self.subagentConversations = try container.decode(Int.self, forKey: .subagentConversations)
        self.undatedConversationCount = try container.decode(Int.self, forKey: .undatedConversationCount)
        self.totalSteps = try container.decode(Int.self, forKey: .totalSteps)
        self.span = try container.decodeIfPresent(DateSpan.self, forKey: .span)
        self.dailyByModifiedDate = try container.decode([AntigravityDayPoint].self, forKey: .dailyByModifiedDate)
        self.workspaces = try container.decodeIfPresent([AntigravityWorkspaceRow].self, forKey: .workspaces) ?? []
    }
}

extension AntigravityArchiveSummary {
    public func sanitized() -> AntigravityArchiveSummary {
        AntigravityArchiveSummary(
            totalConversations: totalConversations,
            topLevelConversations: topLevelConversations,
            subagentConversations: subagentConversations,
            undatedConversationCount: undatedConversationCount,
            totalSteps: totalSteps,
            span: span,
            dailyByModifiedDate: dailyByModifiedDate,
            workspaces: workspaces.map {
                AntigravityWorkspaceRow(workspaceName: $0.workspaceName, conversationCount: $0.conversationCount, stepCount: $0.stepCount)
            }
        )
    }
}

public struct AntigravityDayPoint: Identifiable, Equatable, Codable, Sendable {
    public var id: String { date }
    public let date: String
    public let conversationCount: Int
    public let stepCount: Int

    public init(date: String, conversationCount: Int, stepCount: Int) {
        self.date = date
        self.conversationCount = conversationCount
        self.stepCount = stepCount
    }
}

public struct CursorLocalSummary: Equatable, Codable, Sendable {
    public let timeZoneIdentifier: String?
    public let composerRecordCount: Int
    public let trackingRowCount: Int
    public let hasLocalDatabase: Bool

    public let composerCreations: [String: Int]?

    public init(
        composerRecordCount: Int, trackingRowCount: Int, hasLocalDatabase: Bool,
        composerCreations: [String: Int]? = nil,
        timeZoneIdentifier: String = TimeZone.current.identifier
    ) {
        self.timeZoneIdentifier = TimeZone(identifier: timeZoneIdentifier)?.identifier
        self.composerCreations = composerCreations
        self.composerRecordCount = composerRecordCount
        self.trackingRowCount = trackingRowCount
        self.hasLocalDatabase = hasLocalDatabase
    }
}

public struct AgyTokenTotals: Equatable, Codable, Sendable {
    public let steps: Int
    public let nonCachedInputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let thinkingTokens: Int64
    public let timedOutputTokens: Int64
    public let timedDurationMs: Int64
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64
    public let unpricedSteps: Int

    public init(
        steps: Int = 0,
        nonCachedInputTokens: Int64 = 0,
        outputTokens: Int64 = 0,
        cacheReadTokens: Int64 = 0,
        cacheWriteTokens: Int64 = 0,
        thinkingTokens: Int64 = 0,
        timedOutputTokens: Int64 = 0,
        timedDurationMs: Int64 = 0,
        estimatedCostUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        unpricedSteps: Int = 0
    ) {
        self.steps = steps
        self.nonCachedInputTokens = nonCachedInputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.thinkingTokens = thinkingTokens
        self.timedOutputTokens = timedOutputTokens
        self.timedDurationMs = timedDurationMs
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
        self.unpricedSteps = unpricedSteps
    }

    private enum CodingKeys: String, CodingKey {
        case steps
        case nonCachedInputTokens
        case outputTokens
        case cacheReadTokens
        case cacheWriteTokens
        case thinkingTokens
        case timedOutputTokens
        case timedDurationMs
        case estimatedCostUsd
        case unpricedTokens
        case unpricedSteps
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.steps = try c.decode(Int.self, forKey: .steps)
        self.nonCachedInputTokens = try c.decode(Int64.self, forKey: .nonCachedInputTokens)
        self.outputTokens = try c.decode(Int64.self, forKey: .outputTokens)
        self.cacheReadTokens = try c.decode(Int64.self, forKey: .cacheReadTokens)
        self.cacheWriteTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheWriteTokens) ?? 0
        self.thinkingTokens = try c.decode(Int64.self, forKey: .thinkingTokens)
        self.timedOutputTokens = try c.decodeIfPresent(Int64.self, forKey: .timedOutputTokens) ?? 0
        self.timedDurationMs = try c.decodeIfPresent(Int64.self, forKey: .timedDurationMs) ?? 0
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.unpricedSteps = try c.decodeIfPresent(Int.self, forKey: .unpricedSteps) ?? 0
    }

    public var totalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens), max(0, outputTokens))
    }

    public var nonCachedTotalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, outputTokens))
    }

    public var inputTokensIncludingCache: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens))
    }

    public var cacheHitRate: Double? {
        let obs = inputTokensIncludingCache
        guard obs > 0 else { return nil }
        return min(1.0, Double(max(0, cacheReadTokens)) / Double(obs))
    }

    public var throughputTokensPerSec: Double? {
        guard timedOutputTokens > 0, timedDurationMs > 0 else { return nil }
        return Double(timedOutputTokens) / (Double(timedDurationMs) / 1000.0)
    }
}

public struct AgyTokenModelRow: Identifiable, Equatable, Codable, Sendable {
    public var id: String { model }
    public let model: String
    public let steps: Int
    public let nonCachedInputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let thinkingTokens: Int64
    public let timedOutputTokens: Int64
    public let timedDurationMs: Int64
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64
    public let unpricedSteps: Int

    public init(
        model: String,
        steps: Int,
        nonCachedInputTokens: Int64,
        outputTokens: Int64,
        cacheReadTokens: Int64,
        cacheWriteTokens: Int64 = 0,
        thinkingTokens: Int64,
        timedOutputTokens: Int64 = 0,
        timedDurationMs: Int64 = 0,
        estimatedCostUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        unpricedSteps: Int = 0
    ) {
        self.model = TextSanitizer.sanitizeField(model)
        self.steps = steps
        self.nonCachedInputTokens = nonCachedInputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.thinkingTokens = thinkingTokens
        self.timedOutputTokens = timedOutputTokens
        self.timedDurationMs = timedDurationMs
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
        self.unpricedSteps = unpricedSteps
    }

    private enum CodingKeys: String, CodingKey {
        case model
        case steps
        case nonCachedInputTokens
        case outputTokens
        case cacheReadTokens
        case cacheWriteTokens
        case thinkingTokens
        case timedOutputTokens
        case timedDurationMs
        case estimatedCostUsd
        case unpricedTokens
        case unpricedSteps
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.model = TextSanitizer.sanitizeField(try c.decode(String.self, forKey: .model))
        self.steps = try c.decode(Int.self, forKey: .steps)
        self.nonCachedInputTokens = try c.decode(Int64.self, forKey: .nonCachedInputTokens)
        self.outputTokens = try c.decode(Int64.self, forKey: .outputTokens)
        self.cacheReadTokens = try c.decode(Int64.self, forKey: .cacheReadTokens)
        self.cacheWriteTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheWriteTokens) ?? 0
        self.thinkingTokens = try c.decode(Int64.self, forKey: .thinkingTokens)
        self.timedOutputTokens = try c.decodeIfPresent(Int64.self, forKey: .timedOutputTokens) ?? 0
        self.timedDurationMs = try c.decodeIfPresent(Int64.self, forKey: .timedDurationMs) ?? 0
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.unpricedSteps = try c.decodeIfPresent(Int.self, forKey: .unpricedSteps) ?? 0
    }

    public var totalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens), max(0, outputTokens))
    }

    public var nonCachedTotalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, outputTokens))
    }

    public var inputTokensIncludingCache: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens))
    }

    public var throughputTokensPerSec: Double? {
        guard timedOutputTokens > 0, timedDurationMs > 0 else { return nil }
        return Double(timedOutputTokens) / (Double(timedDurationMs) / 1000.0)
    }

    public func sanitized() -> AgyTokenModelRow {
        AgyTokenModelRow(
            model: model,
            steps: steps,
            nonCachedInputTokens: nonCachedInputTokens,
            outputTokens: outputTokens,
            cacheReadTokens: cacheReadTokens,
            cacheWriteTokens: cacheWriteTokens,
            thinkingTokens: thinkingTokens,
            timedOutputTokens: timedOutputTokens,
            timedDurationMs: timedDurationMs,
            estimatedCostUsd: estimatedCostUsd,
            unpricedTokens: unpricedTokens,
            unpricedSteps: unpricedSteps
        )
    }
}

public struct AgyTokenDayPoint: Identifiable, Equatable, Codable, Sendable {
    public var id: String { date }
    public let date: String
    public let steps: Int
    public let nonCachedInputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let thinkingTokens: Int64
    public let timedOutputTokens: Int64
    public let timedDurationMs: Int64
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64
    public let unpricedSteps: Int
    public let models: [AgyTokenModelRow]

    public init(
        date: String,
        steps: Int,
        nonCachedInputTokens: Int64,
        outputTokens: Int64,
        cacheReadTokens: Int64,
        cacheWriteTokens: Int64 = 0,
        thinkingTokens: Int64,
        timedOutputTokens: Int64 = 0,
        timedDurationMs: Int64 = 0,
        estimatedCostUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        unpricedSteps: Int = 0,
        models: [AgyTokenModelRow]
    ) {
        self.date = date
        self.steps = steps
        self.nonCachedInputTokens = nonCachedInputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.thinkingTokens = thinkingTokens
        self.timedOutputTokens = timedOutputTokens
        self.timedDurationMs = timedDurationMs
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
        self.unpricedSteps = unpricedSteps
        self.models = models
    }

    private enum CodingKeys: String, CodingKey {
        case date
        case steps
        case nonCachedInputTokens
        case outputTokens
        case cacheReadTokens
        case cacheWriteTokens
        case thinkingTokens
        case timedOutputTokens
        case timedDurationMs
        case estimatedCostUsd
        case unpricedTokens
        case unpricedSteps
        case models
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.date = try c.decode(String.self, forKey: .date)
        self.steps = try c.decode(Int.self, forKey: .steps)
        self.nonCachedInputTokens = try c.decode(Int64.self, forKey: .nonCachedInputTokens)
        self.outputTokens = try c.decode(Int64.self, forKey: .outputTokens)
        self.cacheReadTokens = try c.decode(Int64.self, forKey: .cacheReadTokens)
        self.cacheWriteTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheWriteTokens) ?? 0
        self.thinkingTokens = try c.decode(Int64.self, forKey: .thinkingTokens)
        self.timedOutputTokens = try c.decodeIfPresent(Int64.self, forKey: .timedOutputTokens) ?? 0
        self.timedDurationMs = try c.decodeIfPresent(Int64.self, forKey: .timedDurationMs) ?? 0
        self.estimatedCostUsd = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)
        self.unpricedTokens = try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0
        self.unpricedSteps = try c.decodeIfPresent(Int.self, forKey: .unpricedSteps) ?? 0
        self.models = try c.decode([AgyTokenModelRow].self, forKey: .models)
    }

    public var totalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens), max(0, outputTokens))
    }

    public var nonCachedTotalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, outputTokens))
    }

    public var throughputTokensPerSec: Double? {
        guard timedOutputTokens > 0, timedDurationMs > 0 else { return nil }
        return Double(timedOutputTokens) / (Double(timedDurationMs) / 1000.0)
    }

    public func sanitized() -> AgyTokenDayPoint {
        AgyTokenDayPoint(
            date: TextSanitizer.sanitize(date),
            steps: steps,
            nonCachedInputTokens: nonCachedInputTokens,
            outputTokens: outputTokens,
            cacheReadTokens: cacheReadTokens,
            cacheWriteTokens: cacheWriteTokens,
            thinkingTokens: thinkingTokens,
            timedOutputTokens: timedOutputTokens,
            timedDurationMs: timedDurationMs,
            estimatedCostUsd: estimatedCostUsd,
            unpricedTokens: unpricedTokens,
            unpricedSteps: unpricedSteps,
            models: models.map { row in
                AgyTokenModelRow(
                    model: row.model,
                    steps: row.steps,
                    nonCachedInputTokens: row.nonCachedInputTokens,
                    outputTokens: row.outputTokens,
                    cacheReadTokens: row.cacheReadTokens,
                    cacheWriteTokens: row.cacheWriteTokens,
                    thinkingTokens: row.thinkingTokens,
                    timedOutputTokens: row.timedOutputTokens,
                    timedDurationMs: row.timedDurationMs,
                    estimatedCostUsd: row.estimatedCostUsd,
                    unpricedTokens: row.unpricedTokens,
                    unpricedSteps: row.unpricedSteps
                )
            }
        )
    }
}

public struct AgyTokenDBFingerprint: Equatable, Codable, Sendable {
    public let rootIndex: Int
    public let fileHash: String
    public let fileSize: Int64
    public let mtimeSec: Int64
    public let mtimeNsec: Int64
    public let walSize: Int64?
    public let walMtimeSec: Int64?
    public let walMtimeNsec: Int64?

    public init(
        rootIndex: Int,
        fileHash: String,
        fileSize: Int64,
        mtimeSec: Int64,
        mtimeNsec: Int64,
        walSize: Int64?,
        walMtimeSec: Int64?,
        walMtimeNsec: Int64?
    ) {
        self.rootIndex = rootIndex
        self.fileHash = fileHash
        self.fileSize = fileSize
        self.mtimeSec = mtimeSec
        self.mtimeNsec = mtimeNsec
        self.walSize = walSize
        self.walMtimeSec = walMtimeSec
        self.walMtimeNsec = walMtimeNsec
    }
}

public struct AgyTokenFileCacheEntry: Equatable, Codable, Sendable {
    public let readerVersion: Int
    public let timeZoneIdentifier: String
    public let priceCatalogVersion: String
    public let fingerprint: AgyTokenDBFingerprint
    public let dailyBuckets: [AgyTokenDayPoint]
    public let undatedModels: [AgyTokenModelRow]
    public let skippedStepRows: Int

    public init(
        readerVersion: Int,
        timeZoneIdentifier: String,
        priceCatalogVersion: String = ModelPriceCatalog.version,
        fingerprint: AgyTokenDBFingerprint,
        dailyBuckets: [AgyTokenDayPoint],
        undatedModels: [AgyTokenModelRow] = [],
        skippedStepRows: Int = 0
    ) {
        self.readerVersion = readerVersion
        self.timeZoneIdentifier = timeZoneIdentifier
        self.priceCatalogVersion = priceCatalogVersion
        self.fingerprint = fingerprint
        self.dailyBuckets = dailyBuckets
        self.undatedModels = undatedModels
        self.skippedStepRows = skippedStepRows
    }

    private enum CodingKeys: String, CodingKey {
        case readerVersion
        case timeZoneIdentifier
        case priceCatalogVersion
        case fingerprint
        case dailyBuckets
        case undatedModels
        case skippedStepRows
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.readerVersion = try c.decodeIfPresent(Int.self, forKey: .readerVersion) ?? 1
        self.timeZoneIdentifier = try c.decodeIfPresent(String.self, forKey: .timeZoneIdentifier) ?? ""
        self.priceCatalogVersion = try c.decodeIfPresent(String.self, forKey: .priceCatalogVersion) ?? ""
        self.fingerprint = try c.decode(AgyTokenDBFingerprint.self, forKey: .fingerprint)
        self.dailyBuckets = try c.decode([AgyTokenDayPoint].self, forKey: .dailyBuckets)
        self.undatedModels = try c.decodeIfPresent([AgyTokenModelRow].self, forKey: .undatedModels) ?? []
        self.skippedStepRows = try c.decodeIfPresent(Int.self, forKey: .skippedStepRows) ?? 0
    }

    public func sanitized() -> AgyTokenFileCacheEntry {
        AgyTokenFileCacheEntry(
            readerVersion: readerVersion,
            timeZoneIdentifier: timeZoneIdentifier,
            priceCatalogVersion: priceCatalogVersion,
            fingerprint: fingerprint,
            dailyBuckets: dailyBuckets.map { $0.sanitized() },
            undatedModels: undatedModels.map { row in
                AgyTokenModelRow(
                    model: row.model,
                    steps: row.steps,
                    nonCachedInputTokens: row.nonCachedInputTokens,
                    outputTokens: row.outputTokens,
                    cacheReadTokens: row.cacheReadTokens,
                    cacheWriteTokens: row.cacheWriteTokens,
                    thinkingTokens: row.thinkingTokens,
                    timedOutputTokens: row.timedOutputTokens,
                    timedDurationMs: row.timedDurationMs,
                    estimatedCostUsd: row.estimatedCostUsd,
                    unpricedTokens: row.unpricedTokens,
                    unpricedSteps: row.unpricedSteps
                )
            },
            skippedStepRows: skippedStepRows
        )
    }
}

public struct AgyTokenHistorySummary: Equatable, Codable, Sendable {
    public let totals: AgyTokenTotals
    public let span: DateSpan?
    public let scannedDatabaseCount: Int
    public let reusedCachedDatabaseCount: Int
    public let failedDatabaseCount: Int
    public let failedDirectoryCount: Int
    public let reusedOnErrorDatabaseCount: Int
    public let skippedStepRows: Int
    public let models: [AgyTokenModelRow]
    public let dailyByDate: [AgyTokenDayPoint]

    public var hasPartialFailure: Bool {
        failedDatabaseCount > 0 || failedDirectoryCount > 0
    }

    public init(
        totals: AgyTokenTotals,
        span: DateSpan?,
        scannedDatabaseCount: Int,
        reusedCachedDatabaseCount: Int = 0,
        failedDatabaseCount: Int,
        failedDirectoryCount: Int = 0,
        reusedOnErrorDatabaseCount: Int = 0,
        skippedStepRows: Int = 0,
        models: [AgyTokenModelRow],
        dailyByDate: [AgyTokenDayPoint]
    ) {
        self.totals = totals
        self.span = span
        self.scannedDatabaseCount = scannedDatabaseCount
        self.reusedCachedDatabaseCount = reusedCachedDatabaseCount
        self.failedDatabaseCount = failedDatabaseCount
        self.failedDirectoryCount = failedDirectoryCount
        self.reusedOnErrorDatabaseCount = reusedOnErrorDatabaseCount
        self.skippedStepRows = skippedStepRows
        self.models = models
        self.dailyByDate = dailyByDate
    }

    private enum CodingKeys: String, CodingKey {
        case totals
        case span
        case scannedDatabaseCount
        case reusedCachedDatabaseCount
        case failedDatabaseCount
        case failedDirectoryCount
        case reusedOnErrorDatabaseCount
        case skippedStepRows
        case models
        case dailyByDate
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.totals = try c.decode(AgyTokenTotals.self, forKey: .totals)
        self.span = try c.decodeIfPresent(DateSpan.self, forKey: .span)
        self.scannedDatabaseCount = try c.decode(Int.self, forKey: .scannedDatabaseCount)
        self.reusedCachedDatabaseCount = try c.decodeIfPresent(Int.self, forKey: .reusedCachedDatabaseCount) ?? 0
        self.failedDatabaseCount = try c.decode(Int.self, forKey: .failedDatabaseCount)
        self.failedDirectoryCount = try c.decodeIfPresent(Int.self, forKey: .failedDirectoryCount) ?? 0
        self.reusedOnErrorDatabaseCount = try c.decodeIfPresent(Int.self, forKey: .reusedOnErrorDatabaseCount) ?? 0
        self.skippedStepRows = try c.decodeIfPresent(Int.self, forKey: .skippedStepRows) ?? 0
        self.models = try c.decode([AgyTokenModelRow].self, forKey: .models)
        self.dailyByDate = try c.decode([AgyTokenDayPoint].self, forKey: .dailyByDate)
    }

    public func sanitized() -> AgyTokenHistorySummary {
        AgyTokenHistorySummary(
            totals: totals,
            span: span,
            scannedDatabaseCount: scannedDatabaseCount,
            reusedCachedDatabaseCount: reusedCachedDatabaseCount,
            failedDatabaseCount: failedDatabaseCount,
            failedDirectoryCount: failedDirectoryCount,
            reusedOnErrorDatabaseCount: reusedOnErrorDatabaseCount,
            skippedStepRows: skippedStepRows,
            models: models.map { row in
                AgyTokenModelRow(
                    model: row.model,
                    steps: row.steps,
                    nonCachedInputTokens: row.nonCachedInputTokens,
                    outputTokens: row.outputTokens,
                    cacheReadTokens: row.cacheReadTokens,
                    cacheWriteTokens: row.cacheWriteTokens,
                    thinkingTokens: row.thinkingTokens,
                    timedOutputTokens: row.timedOutputTokens,
                    timedDurationMs: row.timedDurationMs,
                    estimatedCostUsd: row.estimatedCostUsd,
                    unpricedTokens: row.unpricedTokens,
                    unpricedSteps: row.unpricedSteps
                )
            },
            dailyByDate: dailyByDate.map { $0.sanitized() }
        )
    }
}

public struct AgyTokenConversationCheck: Equatable, Codable, Sendable {
    public let conversationID: String
    public let steps: Int
    public let nonCachedInputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let thinkingTokens: Int64

    public init(
        conversationID: String,
        steps: Int,
        nonCachedInputTokens: Int64,
        outputTokens: Int64,
        cacheReadTokens: Int64,
        cacheWriteTokens: Int64 = 0,
        thinkingTokens: Int64
    ) {
        self.conversationID = conversationID
        self.steps = steps
        self.nonCachedInputTokens = nonCachedInputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.thinkingTokens = thinkingTokens
    }

    private enum CodingKeys: String, CodingKey {
        case conversationID
        case steps
        case nonCachedInputTokens
        case outputTokens
        case cacheReadTokens
        case cacheWriteTokens
        case thinkingTokens
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.conversationID = try c.decode(String.self, forKey: .conversationID)
        self.steps = try c.decode(Int.self, forKey: .steps)
        self.nonCachedInputTokens = try c.decode(Int64.self, forKey: .nonCachedInputTokens)
        self.outputTokens = try c.decode(Int64.self, forKey: .outputTokens)
        self.cacheReadTokens = try c.decode(Int64.self, forKey: .cacheReadTokens)
        self.cacheWriteTokens = try c.decodeIfPresent(Int64.self, forKey: .cacheWriteTokens) ?? 0
        self.thinkingTokens = try c.decode(Int64.self, forKey: .thinkingTokens)
    }

    public var totalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens), max(0, outputTokens))
    }

    public var nonCachedTotalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, outputTokens))
    }
}

public struct CodexRolloutTotals: Equatable, Codable, Sendable {
    public let requests: Int
    public let nonCachedInputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let reasoningTokens: Int64
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64
    public let unpricedRequests: Int

    public init(
        requests: Int = 0,
        nonCachedInputTokens: Int64 = 0,
        outputTokens: Int64 = 0,
        cacheReadTokens: Int64 = 0,
        cacheWriteTokens: Int64 = 0,
        reasoningTokens: Int64 = 0,
        estimatedCostUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        unpricedRequests: Int = 0
    ) {
        self.requests = requests
        self.nonCachedInputTokens = nonCachedInputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.reasoningTokens = reasoningTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
        self.unpricedRequests = unpricedRequests
    }

    public var totalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens), max(0, outputTokens))
    }

    public var nonCachedTotalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, outputTokens))
    }

    public var inputTokensIncludingCache: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens))
    }

    public var cacheHitRate: Double? {
        let obs = inputTokensIncludingCache
        guard obs > 0 else { return nil }
        return min(1.0, Double(max(0, cacheReadTokens)) / Double(obs))
    }

    public var throughputTokensPerSec: Double? { nil }
}

public struct CodexRolloutModelRow: Identifiable, Equatable, Codable, Sendable {
    public var id: String { model }
    public let model: String
    public let requests: Int
    public let nonCachedInputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let reasoningTokens: Int64
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64
    public let unpricedRequests: Int

    public init(
        model: String,
        requests: Int,
        nonCachedInputTokens: Int64,
        outputTokens: Int64,
        cacheReadTokens: Int64,
        cacheWriteTokens: Int64 = 0,
        reasoningTokens: Int64,
        estimatedCostUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        unpricedRequests: Int = 0
    ) {
        self.model = TextSanitizer.sanitizeField(model)
        self.requests = requests
        self.nonCachedInputTokens = nonCachedInputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.reasoningTokens = reasoningTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
        self.unpricedRequests = unpricedRequests
    }

    private enum CodingKeys: String, CodingKey {
        case model
        case requests
        case nonCachedInputTokens
        case outputTokens
        case cacheReadTokens
        case cacheWriteTokens
        case reasoningTokens
        case estimatedCostUsd
        case unpricedTokens
        case unpricedRequests
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            model: try c.decode(String.self, forKey: .model),
            requests: try c.decode(Int.self, forKey: .requests),
            nonCachedInputTokens: try c.decode(Int64.self, forKey: .nonCachedInputTokens),
            outputTokens: try c.decode(Int64.self, forKey: .outputTokens),
            cacheReadTokens: try c.decode(Int64.self, forKey: .cacheReadTokens),
            cacheWriteTokens: try c.decodeIfPresent(Int64.self, forKey: .cacheWriteTokens) ?? 0,
            reasoningTokens: try c.decode(Int64.self, forKey: .reasoningTokens),
            estimatedCostUsd: try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd),
            unpricedTokens: try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0,
            unpricedRequests: try c.decodeIfPresent(Int.self, forKey: .unpricedRequests) ?? 0
        )
    }

    public var totalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens), max(0, outputTokens))
    }

    public var nonCachedTotalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, outputTokens))
    }

    public var inputTokensIncludingCache: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens))
    }

    public var throughputTokensPerSec: Double? { nil }

    public func sanitized() -> CodexRolloutModelRow {
        CodexRolloutModelRow(
            model: model,
            requests: requests,
            nonCachedInputTokens: nonCachedInputTokens,
            outputTokens: outputTokens,
            cacheReadTokens: cacheReadTokens,
            cacheWriteTokens: cacheWriteTokens,
            reasoningTokens: reasoningTokens,
            estimatedCostUsd: estimatedCostUsd,
            unpricedTokens: unpricedTokens,
            unpricedRequests: unpricedRequests
        )
    }
}

public struct CodexRolloutDayPoint: Identifiable, Equatable, Codable, Sendable {
    public var id: String { date }
    public let date: String
    public let requests: Int
    public let nonCachedInputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let reasoningTokens: Int64
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64
    public let unpricedRequests: Int
    public let models: [CodexRolloutModelRow]

    public init(
        date: String,
        requests: Int,
        nonCachedInputTokens: Int64,
        outputTokens: Int64,
        cacheReadTokens: Int64,
        cacheWriteTokens: Int64 = 0,
        reasoningTokens: Int64,
        estimatedCostUsd: Double? = nil,
        unpricedTokens: Int64 = 0,
        unpricedRequests: Int = 0,
        models: [CodexRolloutModelRow]
    ) {
        self.date = TextSanitizer.sanitize(date)
        self.requests = requests
        self.nonCachedInputTokens = nonCachedInputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.reasoningTokens = reasoningTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
        self.unpricedRequests = unpricedRequests
        self.models = models
    }

    private enum CodingKeys: String, CodingKey {
        case date
        case requests
        case nonCachedInputTokens
        case outputTokens
        case cacheReadTokens
        case cacheWriteTokens
        case reasoningTokens
        case estimatedCostUsd
        case unpricedTokens
        case unpricedRequests
        case models
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            date: try c.decode(String.self, forKey: .date),
            requests: try c.decode(Int.self, forKey: .requests),
            nonCachedInputTokens: try c.decode(Int64.self, forKey: .nonCachedInputTokens),
            outputTokens: try c.decode(Int64.self, forKey: .outputTokens),
            cacheReadTokens: try c.decode(Int64.self, forKey: .cacheReadTokens),
            cacheWriteTokens: try c.decodeIfPresent(Int64.self, forKey: .cacheWriteTokens) ?? 0,
            reasoningTokens: try c.decode(Int64.self, forKey: .reasoningTokens),
            estimatedCostUsd: try c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd),
            unpricedTokens: try c.decodeIfPresent(Int64.self, forKey: .unpricedTokens) ?? 0,
            unpricedRequests: try c.decodeIfPresent(Int.self, forKey: .unpricedRequests) ?? 0,
            models: try c.decode([CodexRolloutModelRow].self, forKey: .models)
        )
    }

    public var totalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens), max(0, outputTokens))
    }

    public var nonCachedTotalTokens: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, outputTokens))
    }

    public var inputTokensIncludingCache: Int64 {
        SaturatingMath.add(max(0, nonCachedInputTokens), max(0, cacheReadTokens))
    }

    public var throughputTokensPerSec: Double? { nil }

    public func sanitized() -> CodexRolloutDayPoint {
        CodexRolloutDayPoint(
            date: date,
            requests: requests,
            nonCachedInputTokens: nonCachedInputTokens,
            outputTokens: outputTokens,
            cacheReadTokens: cacheReadTokens,
            cacheWriteTokens: cacheWriteTokens,
            reasoningTokens: reasoningTokens,
            estimatedCostUsd: estimatedCostUsd,
            unpricedTokens: unpricedTokens,
            unpricedRequests: unpricedRequests,
            models: models.map { $0.sanitized() }
        )
    }
}

public struct CodexRolloutFileFingerprint: Equatable, Codable, Sendable {
    public let pathHash: String
    public let fileSize: Int64
    public let mtimeSec: Int64
    public let mtimeNsec: Int64
    public let device: UInt64?
    public let inode: UInt64?

    public init(
        pathHash: String,
        fileSize: Int64,
        mtimeSec: Int64,
        mtimeNsec: Int64,
        device: UInt64? = nil,
        inode: UInt64? = nil
    ) {
        self.pathHash = pathHash
        self.fileSize = fileSize
        self.mtimeSec = mtimeSec
        self.mtimeNsec = mtimeNsec
        self.device = device
        self.inode = inode
    }

    public var hasFileIdentity: Bool {
        device != nil && inode != nil
    }

    private enum CodingKeys: String, CodingKey {
        case pathHash
        case fileSize
        case mtimeSec
        case mtimeNsec
        case device
        case inode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.pathHash = try c.decode(String.self, forKey: .pathHash)
        self.fileSize = try c.decode(Int64.self, forKey: .fileSize)
        self.mtimeSec = try c.decode(Int64.self, forKey: .mtimeSec)
        self.mtimeNsec = try c.decode(Int64.self, forKey: .mtimeNsec)
        self.device = try c.decodeIfPresent(UInt64.self, forKey: .device)
        self.inode = try c.decodeIfPresent(UInt64.self, forKey: .inode)
    }
}

public struct CodexTotalUsageTuple: Hashable, Equatable, Codable, Sendable {
    public let inputTokens: Int64
    public let cachedInputTokens: Int64
    public let outputTokens: Int64
    public let reasoningOutputTokens: Int64
    public let totalTokens: Int64

    public init(
        inputTokens: Int64,
        cachedInputTokens: Int64,
        outputTokens: Int64,
        reasoningOutputTokens: Int64,
        totalTokens: Int64
    ) {
        self.inputTokens = inputTokens
        self.cachedInputTokens = cachedInputTokens
        self.outputTokens = outputTokens
        self.reasoningOutputTokens = reasoningOutputTokens
        self.totalTokens = totalTokens
    }
}

public struct CodexCachedTokenEvent: Equatable, Codable, Sendable {
    public let totalTupleIndex: Int?
    public let timestamp: TimeInterval?
    public let day: String?
    public let model: String
    public let nonCachedInputTokens: Int64
    public let cachedInputTokens: Int64
    public let cacheWriteTokens: Int64
    public let outputTokens: Int64
    public let reasoningOutputTokens: Int64

    public init(
        totalTupleIndex: Int?,
        timestamp: TimeInterval? = nil,
        day: String? = nil,
        model: String,
        nonCachedInputTokens: Int64,
        cachedInputTokens: Int64,
        cacheWriteTokens: Int64,
        outputTokens: Int64,
        reasoningOutputTokens: Int64
    ) {
        self.totalTupleIndex = totalTupleIndex
        self.timestamp = timestamp
        self.day = day.map { TextSanitizer.sanitize($0) }
        self.model = TextSanitizer.sanitize(model)
        self.nonCachedInputTokens = nonCachedInputTokens
        self.cachedInputTokens = cachedInputTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.outputTokens = outputTokens
        self.reasoningOutputTokens = reasoningOutputTokens
    }

    private enum CodingKeys: String, CodingKey {
        case totalTupleIndex
        case timestamp
        case day
        case model
        case nonCachedInputTokens
        case cachedInputTokens
        case cacheWriteTokens
        case outputTokens
        case reasoningOutputTokens
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            totalTupleIndex: try c.decodeIfPresent(Int.self, forKey: .totalTupleIndex),
            timestamp: try c.decodeIfPresent(TimeInterval.self, forKey: .timestamp),
            day: try c.decodeIfPresent(String.self, forKey: .day),
            model: try c.decode(String.self, forKey: .model),
            nonCachedInputTokens: try c.decode(Int64.self, forKey: .nonCachedInputTokens),
            cachedInputTokens: try c.decode(Int64.self, forKey: .cachedInputTokens),
            cacheWriteTokens: try c.decode(Int64.self, forKey: .cacheWriteTokens),
            outputTokens: try c.decode(Int64.self, forKey: .outputTokens),
            reasoningOutputTokens: try c.decode(Int64.self, forKey: .reasoningOutputTokens)
        )
    }

    public func sanitized() -> CodexCachedTokenEvent {
        CodexCachedTokenEvent(
            totalTupleIndex: totalTupleIndex,
            timestamp: timestamp,
            day: day,
            model: model,
            nonCachedInputTokens: nonCachedInputTokens,
            cachedInputTokens: cachedInputTokens,
            cacheWriteTokens: cacheWriteTokens,
            outputTokens: outputTokens,
            reasoningOutputTokens: reasoningOutputTokens
        )
    }
}

public struct CodexRolloutFileCacheEntry: Equatable, Codable, Sendable {
    public let readerVersion: Int
    public let cutoffTimestamp: TimeInterval?
    public let timeZoneIdentifier: String?
    public let priceCatalogVersion: String?
    public let fingerprint: CodexRolloutFileFingerprint
    public let threadID: String
    public let forkedFromID: String?
    public let totalTuples: [CodexTotalUsageTuple]
    public let events: [CodexCachedTokenEvent]
    public let skippedLineCount: Int

    public init(
        readerVersion: Int,
        cutoffTimestamp: TimeInterval? = nil,
        timeZoneIdentifier: String? = nil,
        priceCatalogVersion: String? = nil,
        fingerprint: CodexRolloutFileFingerprint,
        threadID: String,
        forkedFromID: String?,
        totalTuples: [CodexTotalUsageTuple],
        events: [CodexCachedTokenEvent],
        skippedLineCount: Int = 0
    ) {
        self.readerVersion = readerVersion
        self.cutoffTimestamp = cutoffTimestamp
        self.timeZoneIdentifier = timeZoneIdentifier
        self.priceCatalogVersion = priceCatalogVersion
        self.fingerprint = fingerprint
        self.threadID = TextSanitizer.sanitize(threadID)
        self.forkedFromID = forkedFromID.map { TextSanitizer.sanitize($0) }
        self.totalTuples = totalTuples
        self.events = events
        self.skippedLineCount = skippedLineCount
    }

    private enum CodingKeys: String, CodingKey {
        case readerVersion
        case cutoffTimestamp
        case timeZoneIdentifier
        case priceCatalogVersion
        case fingerprint
        case threadID
        case forkedFromID
        case totalTuples
        case events
        case skippedLineCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            readerVersion: try c.decodeIfPresent(Int.self, forKey: .readerVersion) ?? 1,
            cutoffTimestamp: try c.decodeIfPresent(TimeInterval.self, forKey: .cutoffTimestamp),
            timeZoneIdentifier: try c.decodeIfPresent(String.self, forKey: .timeZoneIdentifier),
            priceCatalogVersion: try c.decodeIfPresent(String.self, forKey: .priceCatalogVersion),
            fingerprint: try c.decode(CodexRolloutFileFingerprint.self, forKey: .fingerprint),
            threadID: try c.decode(String.self, forKey: .threadID),
            forkedFromID: try c.decodeIfPresent(String.self, forKey: .forkedFromID),
            totalTuples: try c.decode([CodexTotalUsageTuple].self, forKey: .totalTuples),
            events: try c.decode([CodexCachedTokenEvent].self, forKey: .events),
            skippedLineCount: try c.decodeIfPresent(Int.self, forKey: .skippedLineCount) ?? 0
        )
    }

    public func sanitized() -> CodexRolloutFileCacheEntry {
        CodexRolloutFileCacheEntry(
            readerVersion: readerVersion,
            cutoffTimestamp: cutoffTimestamp,
            timeZoneIdentifier: timeZoneIdentifier,
            priceCatalogVersion: priceCatalogVersion,
            fingerprint: fingerprint,
            threadID: threadID,
            forkedFromID: forkedFromID,
            totalTuples: totalTuples,
            events: events.map { $0.sanitized() },
            skippedLineCount: skippedLineCount
        )
    }
}

public struct CodexRolloutEvent: Equatable, Codable, Sendable {
    public let timestamp: TimeInterval
    public let model: String
    public let nonCachedInputTokens: Int64
    public let cachedInputTokens: Int64
    public let cacheWriteTokens: Int64
    public let outputTokens: Int64
    public let reasoningOutputTokens: Int64

    public init(
        timestamp: TimeInterval,
        model: String,
        nonCachedInputTokens: Int64,
        cachedInputTokens: Int64,
        cacheWriteTokens: Int64,
        outputTokens: Int64,
        reasoningOutputTokens: Int64
    ) {
        self.timestamp = timestamp
        self.model = TextSanitizer.sanitizeField(model)
        self.nonCachedInputTokens = nonCachedInputTokens
        self.cachedInputTokens = cachedInputTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.outputTokens = outputTokens
        self.reasoningOutputTokens = reasoningOutputTokens
    }

    public func sanitized() -> CodexRolloutEvent {
        CodexRolloutEvent(
            timestamp: timestamp,
            model: model,
            nonCachedInputTokens: nonCachedInputTokens,
            cachedInputTokens: cachedInputTokens,
            cacheWriteTokens: cacheWriteTokens,
            outputTokens: outputTokens,
            reasoningOutputTokens: reasoningOutputTokens
        )
    }
}

public struct CodexRolloutThreadMeta: Equatable, Codable, Sendable {
    public let createdAt: TimeInterval
    public let updatedAt: TimeInterval
    public let isSubagent: Bool

    public init(createdAt: TimeInterval, updatedAt: TimeInterval, isSubagent: Bool) {
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isSubagent = isSubagent
    }
}

public struct CodexRolloutHistorySummary: Equatable, Codable, Sendable {
    public let cutoffDate: Date?
    public let scanUpperBound: Date?
    public let totals: CodexRolloutTotals
    public let span: DateSpan?
    public let threadCount: Int
    public let mainThreadCount: Int
    public let subagentThreadCount: Int
    public let straddlingThreadCount: Int
    public let resolvedFileCount: Int
    public let missingFileCount: Int
    public let missingZstdFileCount: Int
    public let reusedCachedFileCount: Int
    public let failedFileCount: Int
    public let overLimitFileCount: Int
    public let timedOutFileCount: Int
    public let skippedLineCount: Int
    public let models: [CodexRolloutModelRow]
    public let dailyByDate: [CodexRolloutDayPoint]
    public let events: [CodexRolloutEvent]?
    public let threads: [CodexRolloutThreadMeta]?

    public var hasPartialFailure: Bool {
        missingFileCount > 0 || missingZstdFileCount > 0 || failedFileCount > 0 || overLimitFileCount > 0 || timedOutFileCount > 0
    }

    public init(
        cutoffDate: Date?,
        scanUpperBound: Date? = nil,
        totals: CodexRolloutTotals,
        span: DateSpan?,
        threadCount: Int,
        mainThreadCount: Int,
        subagentThreadCount: Int,
        straddlingThreadCount: Int,
        resolvedFileCount: Int,
        missingFileCount: Int = 0,
        missingZstdFileCount: Int = 0,
        reusedCachedFileCount: Int = 0,
        failedFileCount: Int = 0,
        overLimitFileCount: Int = 0,
        timedOutFileCount: Int = 0,
        skippedLineCount: Int = 0,
        models: [CodexRolloutModelRow],
        dailyByDate: [CodexRolloutDayPoint],
        events: [CodexRolloutEvent]? = nil,
        threads: [CodexRolloutThreadMeta]? = nil
    ) {
        self.cutoffDate = cutoffDate
        self.scanUpperBound = scanUpperBound
        self.totals = totals
        self.span = span
        self.threadCount = threadCount
        self.mainThreadCount = mainThreadCount
        self.subagentThreadCount = subagentThreadCount
        self.straddlingThreadCount = straddlingThreadCount
        self.resolvedFileCount = resolvedFileCount
        self.missingFileCount = missingFileCount
        self.missingZstdFileCount = missingZstdFileCount
        self.reusedCachedFileCount = reusedCachedFileCount
        self.failedFileCount = failedFileCount
        self.overLimitFileCount = overLimitFileCount
        self.timedOutFileCount = timedOutFileCount
        self.skippedLineCount = skippedLineCount
        self.models = models
        self.dailyByDate = dailyByDate
        self.events = events
        self.threads = threads
    }

    private enum CodingKeys: String, CodingKey {
        case cutoffDate
        case scanUpperBound
        case totals
        case span
        case threadCount
        case mainThreadCount
        case subagentThreadCount
        case straddlingThreadCount
        case resolvedFileCount
        case missingFileCount
        case missingZstdFileCount
        case reusedCachedFileCount
        case failedFileCount
        case overLimitFileCount
        case timedOutFileCount
        case skippedLineCount
        case models
        case dailyByDate
        case events
        case threads
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            cutoffDate: try c.decodeIfPresent(Date.self, forKey: .cutoffDate),
            scanUpperBound: try c.decodeIfPresent(Date.self, forKey: .scanUpperBound),
            totals: try c.decode(CodexRolloutTotals.self, forKey: .totals),
            span: try c.decodeIfPresent(DateSpan.self, forKey: .span),
            threadCount: try c.decode(Int.self, forKey: .threadCount),
            mainThreadCount: try c.decode(Int.self, forKey: .mainThreadCount),
            subagentThreadCount: try c.decode(Int.self, forKey: .subagentThreadCount),
            straddlingThreadCount: try c.decode(Int.self, forKey: .straddlingThreadCount),
            resolvedFileCount: try c.decode(Int.self, forKey: .resolvedFileCount),
            missingFileCount: try c.decodeIfPresent(Int.self, forKey: .missingFileCount) ?? 0,
            missingZstdFileCount: try c.decodeIfPresent(Int.self, forKey: .missingZstdFileCount) ?? 0,
            reusedCachedFileCount: try c.decodeIfPresent(Int.self, forKey: .reusedCachedFileCount) ?? 0,
            failedFileCount: try c.decodeIfPresent(Int.self, forKey: .failedFileCount) ?? 0,
            overLimitFileCount: try c.decodeIfPresent(Int.self, forKey: .overLimitFileCount) ?? 0,
            timedOutFileCount: try c.decodeIfPresent(Int.self, forKey: .timedOutFileCount) ?? 0,
            skippedLineCount: try c.decodeIfPresent(Int.self, forKey: .skippedLineCount) ?? 0,
            models: try c.decode([CodexRolloutModelRow].self, forKey: .models),
            dailyByDate: try c.decode([CodexRolloutDayPoint].self, forKey: .dailyByDate),
            events: try c.decodeIfPresent([CodexRolloutEvent].self, forKey: .events),
            threads: try c.decodeIfPresent([CodexRolloutThreadMeta].self, forKey: .threads)
        )
    }

    public func sanitized() -> CodexRolloutHistorySummary {
        CodexRolloutHistorySummary(
            cutoffDate: cutoffDate,
            scanUpperBound: scanUpperBound,
            totals: totals,
            span: span,
            threadCount: threadCount,
            mainThreadCount: mainThreadCount,
            subagentThreadCount: subagentThreadCount,
            straddlingThreadCount: straddlingThreadCount,
            resolvedFileCount: resolvedFileCount,
            missingFileCount: missingFileCount,
            missingZstdFileCount: missingZstdFileCount,
            reusedCachedFileCount: reusedCachedFileCount,
            failedFileCount: failedFileCount,
            overLimitFileCount: overLimitFileCount,
            timedOutFileCount: timedOutFileCount,
            skippedLineCount: skippedLineCount,
            models: models.map { $0.sanitized() },
            dailyByDate: dailyByDate.map { $0.sanitized() },
            events: events?.map { $0.sanitized() },
            threads: threads
        )
    }

    public func includedEventCount(before cutoffDate: Date?) -> Int {
        guard let events else {
            return totals.requests
        }
        guard let cutoffSec = cutoffDate?.timeIntervalSince1970 else {
            return events.count
        }
        var count = 0
        for event in events where event.timestamp < cutoffSec {
            count += 1
        }
        return count
    }

    public func reaggregating(
        cutoffDate: Date?,
        timeZone: TimeZone
    ) -> CodexRolloutHistorySummary {
        guard let events else {
            return self
        }
        let aggregated = CodexRolloutSummaryBuilder.aggregateEvents(
            events,
            cutoffDate: cutoffDate,
            timeZone: timeZone
        )
        let threadStats: CodexRolloutSummaryBuilder.ThreadStats
        if let threads {
            threadStats = CodexRolloutSummaryBuilder.computeThreadStats(threads, cutoffDate: cutoffDate)
        } else {
            threadStats = CodexRolloutSummaryBuilder.ThreadStats(
                threadCount: threadCount,
                mainThreadCount: mainThreadCount,
                subagentThreadCount: subagentThreadCount,
                straddlingThreadCount: straddlingThreadCount
            )
        }
        return CodexRolloutHistorySummary(
            cutoffDate: cutoffDate,
            scanUpperBound: scanUpperBound,
            totals: aggregated.totals,
            span: aggregated.span,
            threadCount: threadStats.threadCount,
            mainThreadCount: threadStats.mainThreadCount,
            subagentThreadCount: threadStats.subagentThreadCount,
            straddlingThreadCount: threadStats.straddlingThreadCount,
            resolvedFileCount: resolvedFileCount,
            missingFileCount: missingFileCount,
            missingZstdFileCount: missingZstdFileCount,
            reusedCachedFileCount: reusedCachedFileCount,
            failedFileCount: failedFileCount,
            overLimitFileCount: overLimitFileCount,
            timedOutFileCount: timedOutFileCount,
            skippedLineCount: skippedLineCount,
            models: aggregated.models,
            dailyByDate: aggregated.dailyByDate,
            events: events,
            threads: threads
        )
    }
}

public enum CodexRolloutSummaryBuilder {
    public struct AggregatedResult: Sendable {
        public let totals: CodexRolloutTotals
        public let span: DateSpan?
        public let models: [CodexRolloutModelRow]
        public let dailyByDate: [CodexRolloutDayPoint]
        public let includedEventCount: Int
    }

    public struct ThreadStats: Sendable {
        public let threadCount: Int
        public let mainThreadCount: Int
        public let subagentThreadCount: Int
        public let straddlingThreadCount: Int

        public init(threadCount: Int, mainThreadCount: Int, subagentThreadCount: Int, straddlingThreadCount: Int) {
            self.threadCount = threadCount
            self.mainThreadCount = mainThreadCount
            self.subagentThreadCount = subagentThreadCount
            self.straddlingThreadCount = straddlingThreadCount
        }
    }

    private struct TokenAccum {
        var requests: Int = 0
        var nonCachedInput: Int64 = 0
        var output: Int64 = 0
        var cacheRead: Int64 = 0
        var cacheWrite: Int64 = 0
        var reasoning: Int64 = 0
        var estimatedCostUsd: Double = 0
        var hasPricedCost = false
        var unpricedTokens: Int64 = 0
        var unpricedRequests: Int = 0

        mutating func add(
            nonCachedInput: Int64,
            output: Int64,
            cacheRead: Int64,
            cacheWrite: Int64,
            reasoning: Int64,
            estimatedCostUsd: Double?,
            unpricedTokens: Int64,
            unpricedRequests: Int
        ) {
            self.requests = SaturatingMath.addInt(self.requests, 1)
            self.nonCachedInput = SaturatingMath.add(self.nonCachedInput, max(0, nonCachedInput))
            self.output = SaturatingMath.add(self.output, max(0, output))
            self.cacheRead = SaturatingMath.add(self.cacheRead, max(0, cacheRead))
            self.cacheWrite = SaturatingMath.add(self.cacheWrite, max(0, cacheWrite))
            self.reasoning = SaturatingMath.add(self.reasoning, max(0, reasoning))
            if let cost = estimatedCostUsd {
                self.estimatedCostUsd += cost
                self.hasPricedCost = true
            }
            self.unpricedTokens = SaturatingMath.add(self.unpricedTokens, max(0, unpricedTokens))
            self.unpricedRequests = SaturatingMath.addInt(self.unpricedRequests, max(0, unpricedRequests))
        }
    }

    public static func computeThreadStats(
        _ threads: [CodexRolloutThreadMeta],
        cutoffDate: Date?
    ) -> ThreadStats {
        let cutoffSec = cutoffDate?.timeIntervalSince1970
        var threadCount = 0
        var mainThreadCount = 0
        var subagentThreadCount = 0
        var straddlingThreadCount = 0

        for thread in threads {
            if let cutoffSec, thread.createdAt >= cutoffSec {
                continue
            }
            threadCount = SaturatingMath.addInt(threadCount, 1)
            if let cutoffSec, thread.updatedAt >= cutoffSec {
                straddlingThreadCount = SaturatingMath.addInt(straddlingThreadCount, 1)
            }
            if thread.isSubagent {
                subagentThreadCount = SaturatingMath.addInt(subagentThreadCount, 1)
            } else {
                mainThreadCount = SaturatingMath.addInt(mainThreadCount, 1)
            }
        }

        return ThreadStats(
            threadCount: threadCount,
            mainThreadCount: mainThreadCount,
            subagentThreadCount: subagentThreadCount,
            straddlingThreadCount: straddlingThreadCount
        )
    }

    public static func aggregateEvents(
        _ events: [CodexRolloutEvent],
        cutoffDate: Date?,
        allowedDates: Set<String>? = nil,
        timeZone: TimeZone
    ) -> AggregatedResult {
        let cutoffSec = cutoffDate?.timeIntervalSince1970
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        var overallAccum = TokenAccum()
        var modelAccum: [String: TokenAccum] = [:]
        var dailyAccum: [String: [String: TokenAccum]] = [:]

        for event in events {
            if let cutoffSec, event.timestamp >= cutoffSec {
                continue
            }
            let date = Date(timeIntervalSince1970: event.timestamp)
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            let day = String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
            if let allowedDates, !allowedDates.contains(day) {
                continue
            }

            let resolvedModel = event.model.isEmpty ? ModelCanonicalizer.unclassifiedID : event.model
            let eventTotal = SaturatingMath.add(
                max(0, event.nonCachedInputTokens),
                max(0, event.cachedInputTokens),
                max(0, event.outputTokens)
            )

            let eventCost: Double?
            let eventUnpriced: Int64
            let eventUnpricedReq: Int
            if let price = ModelPriceCatalog.price(for: resolvedModel, provider: "openai", onDay: day) {
                let counts = PricedTokenCounts(
                    uncachedInput: event.nonCachedInputTokens,
                    cacheRead: event.cachedInputTokens,
                    cacheWrite: event.cacheWriteTokens,
                    output: event.outputTokens
                )
                eventCost = ModelPriceCatalog.cost(of: counts, at: price, longContextAware: true)
                eventUnpriced = 0
                eventUnpricedReq = 0
            } else {
                eventCost = nil
                eventUnpriced = eventTotal
                eventUnpricedReq = 1
            }

            overallAccum.add(
                nonCachedInput: event.nonCachedInputTokens,
                output: event.outputTokens,
                cacheRead: event.cachedInputTokens,
                cacheWrite: event.cacheWriteTokens,
                reasoning: event.reasoningOutputTokens,
                estimatedCostUsd: eventCost,
                unpricedTokens: eventUnpriced,
                unpricedRequests: eventUnpricedReq
            )

            var mAccum = modelAccum[resolvedModel] ?? TokenAccum()
            mAccum.add(
                nonCachedInput: event.nonCachedInputTokens,
                output: event.outputTokens,
                cacheRead: event.cachedInputTokens,
                cacheWrite: event.cacheWriteTokens,
                reasoning: event.reasoningOutputTokens,
                estimatedCostUsd: eventCost,
                unpricedTokens: eventUnpriced,
                unpricedRequests: eventUnpricedReq
            )
            modelAccum[resolvedModel] = mAccum

            var dayModels = dailyAccum[day] ?? [:]
            var dmAccum = dayModels[resolvedModel] ?? TokenAccum()
            dmAccum.add(
                nonCachedInput: event.nonCachedInputTokens,
                output: event.outputTokens,
                cacheRead: event.cachedInputTokens,
                cacheWrite: event.cacheWriteTokens,
                reasoning: event.reasoningOutputTokens,
                estimatedCostUsd: eventCost,
                unpricedTokens: eventUnpriced,
                unpricedRequests: eventUnpricedReq
            )
            dayModels[resolvedModel] = dmAccum
            dailyAccum[day] = dayModels
        }

        let totals = CodexRolloutTotals(
            requests: overallAccum.requests,
            nonCachedInputTokens: overallAccum.nonCachedInput,
            outputTokens: overallAccum.output,
            cacheReadTokens: overallAccum.cacheRead,
            cacheWriteTokens: overallAccum.cacheWrite,
            reasoningTokens: overallAccum.reasoning,
            estimatedCostUsd: overallAccum.hasPricedCost ? overallAccum.estimatedCostUsd : nil,
            unpricedTokens: overallAccum.unpricedTokens,
            unpricedRequests: overallAccum.unpricedRequests
        )

        let modelRows = buildModelRows(from: modelAccum)
        let dailyPoints: [CodexRolloutDayPoint] = dailyAccum.map { day, modelsMap in
            var dayTotals = TokenAccum()
            for acc in modelsMap.values {
                dayTotals.requests = SaturatingMath.addInt(dayTotals.requests, acc.requests)
                dayTotals.nonCachedInput = SaturatingMath.add(dayTotals.nonCachedInput, acc.nonCachedInput)
                dayTotals.output = SaturatingMath.add(dayTotals.output, acc.output)
                dayTotals.cacheRead = SaturatingMath.add(dayTotals.cacheRead, acc.cacheRead)
                dayTotals.cacheWrite = SaturatingMath.add(dayTotals.cacheWrite, acc.cacheWrite)
                dayTotals.reasoning = SaturatingMath.add(dayTotals.reasoning, acc.reasoning)
                if acc.hasPricedCost {
                    dayTotals.estimatedCostUsd += acc.estimatedCostUsd
                    dayTotals.hasPricedCost = true
                }
                dayTotals.unpricedTokens = SaturatingMath.add(dayTotals.unpricedTokens, acc.unpricedTokens)
                dayTotals.unpricedRequests = SaturatingMath.addInt(dayTotals.unpricedRequests, acc.unpricedRequests)
            }
            return CodexRolloutDayPoint(
                date: day,
                requests: dayTotals.requests,
                nonCachedInputTokens: dayTotals.nonCachedInput,
                outputTokens: dayTotals.output,
                cacheReadTokens: dayTotals.cacheRead,
                cacheWriteTokens: dayTotals.cacheWrite,
                reasoningTokens: dayTotals.reasoning,
                estimatedCostUsd: dayTotals.hasPricedCost ? dayTotals.estimatedCostUsd : nil,
                unpricedTokens: dayTotals.unpricedTokens,
                unpricedRequests: dayTotals.unpricedRequests,
                models: buildModelRows(from: modelsMap)
            )
        }
        .sorted { $0.date < $1.date }

        let span: DateSpan?
        if let first = dailyPoints.first?.date, let last = dailyPoints.last?.date {
            span = DateSpan(start: first, end: last)
        } else {
            span = nil
        }

        return AggregatedResult(
            totals: totals,
            span: span,
            models: modelRows,
            dailyByDate: dailyPoints,
            includedEventCount: overallAccum.requests
        )
    }

    private static func buildModelRows(from map: [String: TokenAccum]) -> [CodexRolloutModelRow] {
        map.map { model, acc in
            CodexRolloutModelRow(
                model: model,
                requests: acc.requests,
                nonCachedInputTokens: acc.nonCachedInput,
                outputTokens: acc.output,
                cacheReadTokens: acc.cacheRead,
                cacheWriteTokens: acc.cacheWrite,
                reasoningTokens: acc.reasoning,
                estimatedCostUsd: acc.hasPricedCost ? acc.estimatedCostUsd : nil,
                unpricedTokens: acc.unpricedTokens,
                unpricedRequests: acc.unpricedRequests
            )
        }
        .sorted {
            if $0.totalTokens != $1.totalTokens {
                return $0.totalTokens > $1.totalTokens
            }
            return $0.model < $1.model
        }
    }
}

public struct HistoryArchiveSnapshot: Equatable, Codable, Sendable {
    public let ocxAll: UsageReport?
    public let codexPreOcx: CodexLegacySummary?
    public let codexRollouts: CodexRolloutHistorySummary?
    public let claudeCode: ClaudeArchiveSummary?
    public let antigravity: AntigravityArchiveSummary?
    public let antigravityTokens: AgyTokenHistorySummary?
    public let cursor: CursorLocalSummary?

    public init(
        ocxAll: UsageReport? = nil,
        codexPreOcx: CodexLegacySummary? = nil,
        codexRollouts: CodexRolloutHistorySummary? = nil,
        claudeCode: ClaudeArchiveSummary? = nil,
        antigravity: AntigravityArchiveSummary? = nil,
        antigravityTokens: AgyTokenHistorySummary? = nil,
        cursor: CursorLocalSummary? = nil
    ) {
        self.ocxAll = ocxAll
        self.codexPreOcx = codexPreOcx
        self.codexRollouts = codexRollouts
        self.claudeCode = claudeCode
        self.antigravity = antigravity
        self.antigravityTokens = antigravityTokens
        self.cursor = cursor
    }
}
