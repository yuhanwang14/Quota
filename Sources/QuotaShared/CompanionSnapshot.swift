import Foundation

public enum CompanionProviderGroup: String, Codable, Sendable, CaseIterable {
    case codex
    case claude
    case antigravity
    case other
}

public enum CompanionModelFamily: String, Codable, Sendable, CaseIterable {
    case claude
    case gpt
    case gemini
    case other
}

public enum CompanionAlertLevel: Int, Codable, Sendable, Comparable {
    case none = 0
    case amber = 1
    case red = 2

    public static func < (lhs: CompanionAlertLevel, rhs: CompanionAlertLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum CompanionPlanLevel: String, Codable, Sendable {
    case entry
    case middle
    case top
}

public enum CompanionAccountStatus: String, Codable, Sendable {
    case normal
    case needsReauth
    case paused
    case abnormal
}

public enum CompanionUsageRange: String, Codable, Sendable, CaseIterable {
    case today
    case sevenDays = "7d"
    case thirtyDays = "30d"
    case all
}

public struct CompanionRing: Codable, Sendable, Equatable {
    public let family: CompanionModelFamily
    public let remainingFraction: Double
    public let alertLevel: CompanionAlertLevel
    public let fiveHourRemaining: Double?
    public let weeklyRemaining: Double?

    public init(
        family: CompanionModelFamily,
        remainingFraction: Double,
        alertLevel: CompanionAlertLevel,
        fiveHourRemaining: Double? = nil,
        weeklyRemaining: Double? = nil
    ) {
        self.family = family
        self.remainingFraction = remainingFraction
        self.alertLevel = alertLevel
        self.fiveHourRemaining = fiveHourRemaining
        self.weeklyRemaining = weeklyRemaining
    }

    public var dualLayerRemaining: (fiveHour: Double, weekly: Double)? {
        guard let fiveHourRemaining, let weeklyRemaining else { return nil }
        return (fiveHourRemaining, weeklyRemaining)
    }
}

public struct CompanionWindow: Codable, Sendable, Equatable {
    public let label: String
    public let remainingFraction: Double?
    public let resetsAt: Date?
    public let isDisabled: Bool
    public let alertLevel: CompanionAlertLevel

    public init(label: String, remainingFraction: Double?, resetsAt: Date?, isDisabled: Bool, alertLevel: CompanionAlertLevel) {
        self.label = label
        self.remainingFraction = remainingFraction
        self.resetsAt = resetsAt
        self.isDisabled = isDisabled
        self.alertLevel = alertLevel
    }
}

public struct CompanionAccount: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let poolLabel: String?
    public let slotTag: String?
    public let planTitle: String?
    public let planLevel: CompanionPlanLevel?
    public let isStarred: Bool
    public let status: CompanionAccountStatus
    public let windows: [CompanionWindow]

    public init(
        id: String,
        name: String,
        poolLabel: String?,
        slotTag: String?,
        planTitle: String?,
        planLevel: CompanionPlanLevel?,
        isStarred: Bool,
        status: CompanionAccountStatus,
        windows: [CompanionWindow]
    ) {
        self.id = id
        self.name = name
        self.poolLabel = poolLabel
        self.slotTag = slotTag
        self.planTitle = planTitle
        self.planLevel = planLevel
        self.isStarred = isStarred
        self.status = status
        self.windows = windows
    }
}

public struct CompanionAccountGroup: Codable, Sendable, Equatable {
    public let group: CompanionProviderGroup
    public let accounts: [CompanionAccount]

    public init(group: CompanionProviderGroup, accounts: [CompanionAccount]) {
        self.group = group
        self.accounts = accounts
    }
}

public struct CompanionDailyPoint: Codable, Sendable, Equatable {
    public let date: String
    public let totalTokens: Int64
    public let estimatedCostUsd: Double?
    public let claudeTokens: Int64
    public let gptTokens: Int64
    public let geminiTokens: Int64
    public let otherTokens: Int64

    public init(
        date: String,
        totalTokens: Int64,
        estimatedCostUsd: Double?,
        claudeTokens: Int64,
        gptTokens: Int64,
        geminiTokens: Int64,
        otherTokens: Int64
    ) {
        self.date = date
        self.totalTokens = totalTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.claudeTokens = claudeTokens
        self.gptTokens = gptTokens
        self.geminiTokens = geminiTokens
        self.otherTokens = otherTokens
    }
}

public struct CompanionModelRow: Codable, Sendable, Equatable {
    public let displayName: String
    public let family: CompanionModelFamily
    public let requests: Int
    public let totalTokens: Int64
    public let estimatedCostUsd: Double?

    public init(displayName: String, family: CompanionModelFamily, requests: Int, totalTokens: Int64, estimatedCostUsd: Double?) {
        self.displayName = displayName
        self.family = family
        self.requests = requests
        self.totalTokens = totalTokens
        self.estimatedCostUsd = estimatedCostUsd
    }
}

public struct CompanionUsageSummary: Codable, Sendable, Equatable {
    public let range: CompanionUsageRange
    public let requests: Int
    public let totalTokens: Int64
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheHitRate: Double?
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64
    public let daily: [CompanionDailyPoint]
    public let models: [CompanionModelRow]

    public init(
        range: CompanionUsageRange,
        requests: Int,
        totalTokens: Int64,
        inputTokens: Int64,
        outputTokens: Int64,
        cacheReadTokens: Int64,
        cacheHitRate: Double?,
        estimatedCostUsd: Double?,
        unpricedTokens: Int64,
        daily: [CompanionDailyPoint],
        models: [CompanionModelRow]
    ) {
        self.range = range
        self.requests = requests
        self.totalTokens = totalTokens
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheHitRate = cacheHitRate
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
        self.daily = daily
        self.models = models
    }
}

public struct CompanionSnapshot: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let generatedAt: Date
    public let timeZoneIdentifier: String
    public let quotaUpdatedAt: Date?
    public let usageUpdatedAt: Date?
    public let rings: [CompanionRing]
    public let overallAlertLevel: CompanionAlertLevel
    public let groups: [CompanionAccountGroup]
    public let usage: [CompanionUsageSummary]

    public init(
        schemaVersion: Int = CompanionSnapshot.currentSchemaVersion,
        generatedAt: Date,
        timeZoneIdentifier: String,
        quotaUpdatedAt: Date?,
        usageUpdatedAt: Date?,
        rings: [CompanionRing],
        overallAlertLevel: CompanionAlertLevel,
        groups: [CompanionAccountGroup],
        usage: [CompanionUsageSummary]
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.timeZoneIdentifier = timeZoneIdentifier
        self.quotaUpdatedAt = quotaUpdatedAt
        self.usageUpdatedAt = usageUpdatedAt
        self.rings = rings
        self.overallAlertLevel = overallAlertLevel
        self.groups = groups
        self.usage = usage
    }

    public func usage(for range: CompanionUsageRange) -> CompanionUsageSummary? {
        usage.first { $0.range == range }
    }
}

public extension CompanionSnapshot {
    static let staleAge: TimeInterval = 30 * 60

    var quotaFreshnessDate: Date {
        quotaUpdatedAt ?? generatedAt
    }

    var usageFreshnessDate: Date {
        usageUpdatedAt ?? generatedAt
    }

    var quotaStaleAt: Date {
        quotaFreshnessDate.addingTimeInterval(Self.staleAge)
    }

    var usageStaleAt: Date {
        usageFreshnessDate.addingTimeInterval(Self.staleAge)
    }

    func isQuotaStale(now: Date) -> Bool {
        now >= quotaStaleAt
    }

    func isUsageStale(now: Date) -> Bool {
        now >= usageStaleAt
    }

    func quotaFreshnessText(now: Date) -> String {
        Self.freshnessText(since: quotaFreshnessDate, now: now)
    }

    func usageFreshnessText(now: Date) -> String {
        Self.freshnessText(since: usageFreshnessDate, now: now)
    }

    private static func freshnessText(since date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 {
            return "刚刚更新"
        }
        return "更新于 \(MetricFormatters.formatRelativeAge(since: date, now: now))"
    }
}
