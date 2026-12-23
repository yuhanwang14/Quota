import Foundation

public enum CompanionProviderGroup: String, Codable, Sendable, CaseIterable {
    case codex
    case claude
    case antigravity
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

public enum CompanionWindowKind: String, Codable, Sendable, Equatable, Hashable {
    case fiveHour
    case weekly
    case monthly
    case daily
    case other

    public func localizedLabel(fallback: String, locale: Locale = .current) -> String {
        switch self {
        case .fiveHour:
            AppLocalization.string("window.five_hour.short", bundle: .module, locale: locale)
        case .weekly:
            AppLocalization.string("window.weekly.short", bundle: .module, locale: locale)
        case .monthly:
            AppLocalization.string("window.monthly.short", bundle: .module, locale: locale)
        case .daily:
            AppLocalization.string("window.daily.short", bundle: .module, locale: locale)
        case .other:
            fallback
        }
    }
}

public enum CompanionSlotKind: Codable, Sendable, Equatable, Hashable {
    case native
    case pool
    case slot(Int)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "native":
            self = .native
        case "pool":
            self = .pool
        default:
            let suffix: Substring? = if raw.hasPrefix("slot:") {
                raw.dropFirst("slot:".count)
            } else if raw.hasPrefix("slot") {
                raw.dropFirst("slot".count)
            } else {
                nil
            }
            if let suffix, let number = Int(suffix), number > 0 {
                self = .slot(number)
            } else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Unknown CompanionSlotKind value"
                )
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .native:
            try container.encode("native")
        case .pool:
            try container.encode("pool")
        case .slot(let number):
            try container.encode("slot:\(number)")
        }
    }

    public func localizedLabel(locale: Locale = .current) -> String {
        switch self {
        case .native:
            AppLocalization.string("slot.native", bundle: .module, locale: locale)
        case .pool:
            AppLocalization.string("slot.pool", bundle: .module, locale: locale)
        case .slot(let number):
            AppLocalization.format("slot.numbered", bundle: .module, locale: locale, number)
        }
    }
}

public enum CompanionPoolKind: String, Codable, Sendable, Equatable, Hashable {
    case gemini
    case claudeAndGPT

    public func localizedLabel(locale: Locale = .current) -> String {
        switch self {
        case .gemini:
            AppLocalization.string("pool.gemini", bundle: .module, locale: locale)
        case .claudeAndGPT:
            AppLocalization.string("pool.claude_and_gpt", bundle: .module, locale: locale)
        }
    }

    public static func matchingLegacyLabel(_ rawLabel: String) -> CompanionPoolKind? {
        let trimmed = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "Claude 与 GPT" {
            return .claudeAndGPT
        }
        switch trimmed.lowercased() {
        case "gemini", "gemini models":
            return .gemini
        case "claude & gpt", "claude and gpt models":
            return .claudeAndGPT
        default:
            return nil
        }
    }
}

public enum CompanionWindowGeneratedKind: String, Codable, Sendable, Equatable, Hashable {
    case window
    case custom
    case subwindow

    public func localizedLabel(index: Int, locale: Locale = .current) -> String {
        switch self {
        case .window:
            AppLocalization.format("window.fallback.window", bundle: .module, locale: locale, index)
        case .custom:
            AppLocalization.format("window.fallback.custom", bundle: .module, locale: locale, index)
        case .subwindow:
            AppLocalization.format("window.fallback.subwindow", bundle: .module, locale: locale, index)
        }
    }
}

public struct CompanionWindow: Codable, Sendable, Equatable {
    public let label: String
    public let kind: CompanionWindowKind?
    public let generatedKind: CompanionWindowGeneratedKind?
    public let generatedIndex: Int?
    public let value: CompanionWindowValue?
    public let isDisplayOnly: Bool?
    public let isExpiry: Bool?
    public let remainingFraction: Double?
    public let resetsAt: Date?
    public let isDisabled: Bool
    public let alertLevel: CompanionAlertLevel

    public init(
        label: String,
        kind: CompanionWindowKind? = nil,
        generatedKind: CompanionWindowGeneratedKind? = nil,
        generatedIndex: Int? = nil,
        value: CompanionWindowValue? = nil,
        isDisplayOnly: Bool? = nil,
        isExpiry: Bool? = nil,
        remainingFraction: Double?,
        resetsAt: Date?,
        isDisabled: Bool,
        alertLevel: CompanionAlertLevel
    ) {
        self.label = label
        self.kind = kind
        self.generatedKind = generatedKind
        self.generatedIndex = generatedIndex
        self.value = value
        self.isDisplayOnly = isDisplayOnly
        self.isExpiry = isExpiry
        self.remainingFraction = remainingFraction
        self.resetsAt = resetsAt
        self.isDisabled = isDisabled
        self.alertLevel = alertLevel
    }

    public func localizedLabel(locale: Locale = .current) -> String {
        if let kind, kind != .other {
            return kind.localizedLabel(fallback: label, locale: locale)
        }
        if let generatedKind, let generatedIndex, generatedIndex > 0 {
            return generatedKind.localizedLabel(index: generatedIndex, locale: locale)
        }
        return Self.localizedLegacyOrCustomLabel(label, locale: locale)
    }

    private static func localizedLegacyOrCustomLabel(_ rawLabel: String, locale: Locale) -> String {
        let trimmed = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "5h":
            return CompanionWindowKind.fiveHour.localizedLabel(fallback: rawLabel, locale: locale)
        case "周":
            return CompanionWindowKind.weekly.localizedLabel(fallback: rawLabel, locale: locale)
        case "月":
            return CompanionWindowKind.monthly.localizedLabel(fallback: rawLabel, locale: locale)
        case "日":
            return CompanionWindowKind.daily.localizedLabel(fallback: rawLabel, locale: locale)
        default:
            if let index = numberedSuffix(in: trimmed, prefix: "自定义") {
                return CompanionWindowGeneratedKind.custom.localizedLabel(index: index, locale: locale)
            }
            if let index = numberedSuffix(in: trimmed, prefix: "子窗口") {
                return CompanionWindowGeneratedKind.subwindow.localizedLabel(index: index, locale: locale)
            }
            if let index = numberedSuffix(in: trimmed, prefix: "窗口") {
                return CompanionWindowGeneratedKind.window.localizedLabel(index: index, locale: locale)
            }
            if let poolKind = CompanionPoolKind.matchingLegacyLabel(rawLabel) {
                return poolKind.localizedLabel(locale: locale)
            }
            return CompanionWindowValue.localizeLabel(rawLabel, locale: locale)
        }
    }

    private static func numberedSuffix(in text: String, prefix: String) -> Int? {
        guard text.hasPrefix(prefix) else { return nil }
        let remainder = text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        guard let index = Int(remainder), index > 0 else { return nil }
        return index
    }
}

public struct CompanionAccount: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let providerBrand: CompanionModelFamily?
    public let quotaService: QuotaService?

    public var displayedService: QuotaService? {
        quotaService ?? QuotaService.legacy(brand: providerBrand, name: name)
    }

    public let isUnclassifiedName: Bool?
    public let poolLabel: String?
    public let isUnclassifiedPoolLabel: Bool?
    public let poolKind: CompanionPoolKind?
    public let slotTag: String?
    public let slotKind: CompanionSlotKind?
    public let planTitle: String?
    public let planLevel: CompanionPlanLevel?
    public let isStarred: Bool
    public let status: CompanionAccountStatus
    public let windows: [CompanionWindow]

    public init(
        id: String,
        name: String,
        providerBrand: CompanionModelFamily? = nil,
        quotaService: QuotaService? = nil,
        isUnclassifiedName: Bool? = nil,
        poolLabel: String?,
        isUnclassifiedPoolLabel: Bool? = nil,
        poolKind: CompanionPoolKind? = nil,
        slotTag: String?,
        slotKind: CompanionSlotKind? = nil,
        planTitle: String?,
        planLevel: CompanionPlanLevel?,
        isStarred: Bool,
        status: CompanionAccountStatus,
        windows: [CompanionWindow]
    ) {
        self.id = id
        self.name = name
        self.quotaService = quotaService
        let legacy = quotaService == nil ? providerBrand : quotaService?.legacyBrand
        self.providerBrand = legacy.flatMap { CompanionModelFamily.additionalFamilies.contains($0) ? $0 : nil }
        self.isUnclassifiedName = isUnclassifiedName
        self.poolLabel = poolLabel
        self.isUnclassifiedPoolLabel = isUnclassifiedPoolLabel
        self.poolKind = poolKind
        self.slotTag = slotTag
        self.slotKind = slotKind
        self.planTitle = planTitle
        self.planLevel = planLevel
        self.isStarred = isStarred
        self.status = status
        self.windows = windows
    }

    public func localizedName(locale: Locale = .current) -> String {
        Self.localizedUnclassifiedText(name, isUnclassified: isUnclassifiedName, locale: locale)
    }

    public func localizedSlotTag(locale: Locale = .current) -> String? {
        Self.localizedSlotTag(slotKind: slotKind, legacyTag: slotTag, locale: locale)
    }

    public func localizedPoolLabel(locale: Locale = .current) -> String? {
        Self.localizedPoolLabel(
            poolKind: poolKind,
            legacyLabel: poolLabel,
            isUnclassifiedPoolLabel: isUnclassifiedPoolLabel,
            locale: locale
        )
    }

    public static func localizedSlotTag(
        slotKind: CompanionSlotKind?,
        legacyTag: String?,
        locale: Locale = .current
    ) -> String? {
        if let slotKind {
            return slotKind.localizedLabel(locale: locale)
        }
        guard let legacyTag else { return nil }
        switch legacyTag {
        case "原生":
            return CompanionSlotKind.native.localizedLabel(locale: locale)
        case "池":
            return CompanionSlotKind.pool.localizedLabel(locale: locale)
        default:
            if legacyTag.hasPrefix("槽"), let number = Int(legacyTag.dropFirst("槽".count)), number > 0 {
                return CompanionSlotKind.slot(number).localizedLabel(locale: locale)
            }
            return legacyTag
        }
    }

    public static func localizedPoolLabel(
        poolKind: CompanionPoolKind?,
        legacyLabel: String?,
        isUnclassifiedPoolLabel: Bool? = nil,
        locale: Locale = .current
    ) -> String? {
        if let poolKind {
            return poolKind.localizedLabel(locale: locale)
        }
        guard let legacyLabel else { return nil }
        if let matched = CompanionPoolKind.matchingLegacyLabel(legacyLabel) {
            return matched.localizedLabel(locale: locale)
        }
        return localizedUnclassifiedText(legacyLabel, isUnclassified: isUnclassifiedPoolLabel, locale: locale)
    }

    private static func localizedUnclassifiedText(
        _ rawText: String,
        isUnclassified: Bool?,
        locale: Locale
    ) -> String {
        if isUnclassified == false {
            return rawText
        }
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let zhUnclassified = AppLocalization.string("common.unclassified", bundle: .module, languageCode: "zh-Hans")
        let localized = AppLocalization.string("common.unclassified", bundle: .module, locale: locale)
        if trimmed == zhUnclassified || trimmed.caseInsensitiveCompare("Unclassified") == .orderedSame {
            return localized
        }
        for prefix in ["\(zhUnclassified) API", "Unclassified API"] {
            if trimmed.count >= prefix.count,
               trimmed.prefix(prefix.count).caseInsensitiveCompare(prefix) == .orderedSame {
                let remainder = trimmed.dropFirst(prefix.count)
                if remainder.isEmpty || remainder.hasPrefix(" #") || remainder.hasPrefix(" · ") {
                    return "\(localized) API\(remainder)"
                }
            }
        }
        for prefix in [zhUnclassified, "Unclassified"] {
            if trimmed.count >= prefix.count,
               trimmed.prefix(prefix.count).caseInsensitiveCompare(prefix) == .orderedSame {
                let remainder = trimmed.dropFirst(prefix.count)
                if remainder.hasPrefix(" · ") {
                    return "\(localized)\(remainder)"
                }
            }
        }
        return rawText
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
    public let qwenTokens: Int64?
    public let glmTokens: Int64?
    public let kimiTokens: Int64?
    public let minimaxTokens: Int64?
    public let grokTokens: Int64?
    let extraFamilyTokens: AdditionalFamilyTokens?
    public let otherTokens: Int64

    public init(
        date: String,
        totalTokens: Int64,
        estimatedCostUsd: Double?,
        claudeTokens: Int64,
        gptTokens: Int64,
        geminiTokens: Int64,
        qwenTokens: Int64? = nil,
        glmTokens: Int64? = nil,
        kimiTokens: Int64? = nil,
        minimaxTokens: Int64? = nil,
        grokTokens: Int64? = nil,
        additionalTokens: [CompanionModelFamily: Int64] = [:],
        otherTokens: Int64
    ) {
        self.date = date
        self.totalTokens = totalTokens
        self.estimatedCostUsd = estimatedCostUsd
        self.claudeTokens = claudeTokens
        self.gptTokens = gptTokens
        self.geminiTokens = geminiTokens
        self.qwenTokens = qwenTokens
        self.glmTokens = glmTokens
        self.kimiTokens = kimiTokens
        self.minimaxTokens = minimaxTokens
        self.grokTokens = grokTokens
        self.extraFamilyTokens = AdditionalFamilyTokens(additionalTokens)
        self.otherTokens = otherTokens
    }

    var measuredFamilies: [CompanionModelFamily: Int64] {
        var counts: [CompanionModelFamily: Int64] = [
            .claude: max(0, claudeTokens), .gpt: max(0, gptTokens),
            .gemini: max(0, geminiTokens), .qwen: max(0, qwenTokens ?? 0),
            .glm: max(0, glmTokens ?? 0), .kimi: max(0, kimiTokens ?? 0),
            .minimax: max(0, minimaxTokens ?? 0), .grok: max(0, grokTokens ?? 0)
        ]
        if let extraFamilyTokens { counts.merge(extraFamilyTokens.values, uniquingKeysWith: max) }
        return counts
    }
}

public struct CompanionModelRow: Codable, Sendable, Equatable {
    public let displayName: String
    public let isUnclassified: Bool?
    private let legacyFamily: CompanionModelFamily
    private let usageFamily: CompanionModelFamily?
    private let usageBrand: CompanionModelFamily?
    public var family: CompanionModelFamily { usageBrand ?? usageFamily ?? legacyFamily }
    public let requests: Int
    public let requestCountIncomplete: Bool?
    public var completeRequests: Int? { requestCountIncomplete == false ? requests : nil }
    public let totalTokens: Int64
    public let estimatedCostUsd: Double?

    private enum CodingKeys: String, CodingKey {
        case displayName, isUnclassified, usageFamily, usageBrand, requests, requestCountIncomplete, totalTokens, estimatedCostUsd
        case legacyFamily = "family"
    }

    public init(
        displayName: String,
        isUnclassified: Bool? = nil,
        family: CompanionModelFamily,
        requests: Int,
        totalTokens: Int64,
        estimatedCostUsd: Double?,
        requestCountIncomplete: Bool? = nil
    ) {
        self.displayName = displayName
        self.isUnclassified = isUnclassified
        self.legacyFamily = family.legacyFamily
        self.usageBrand = family.usageBrand
        self.usageFamily = family == .qwen ? family : nil
        self.requests = requests
        self.requestCountIncomplete = requestCountIncomplete ?? (requests == 0 && totalTokens > 0)
        self.totalTokens = totalTokens
        self.estimatedCostUsd = estimatedCostUsd
    }

    var representsUnclassified: Bool {
        if let isUnclassified { return isUnclassified }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let zhUnclassified = AppLocalization.string("common.unclassified", bundle: .module, languageCode: "zh-Hans")
        return trimmed == zhUnclassified || trimmed.caseInsensitiveCompare("Unclassified") == .orderedSame
    }

    public func localizedDisplayName(locale: Locale = .current) -> String {
        representsUnclassified
            ? AppLocalization.string("common.unclassified", bundle: .module, locale: locale)
            : displayName
    }
}

public struct CompanionUsageSummary: Codable, Sendable, Equatable {
    public let range: CompanionUsageRange
    public let requests: Int
    public let requestCountIncomplete: Bool?
    public let totalTokens: Int64
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheHitRate: Double?
    public let estimatedCostUsd: Double?
    public let unpricedTokens: Int64
    public let daily: [CompanionDailyPoint]
    public let models: [CompanionModelRow]
    let additionalModels: [CompanionModelRow]?
    let fullFamilyUsage: [FamilyUsage]?
    let extraFamilyTokens: AdditionalFamilyTokens?

    public var observedRequests: Int? {
        requests > 0 || requestCountIncomplete == false ? requests : nil
    }

    public var completeRequests: Int? {
        requestCountIncomplete == false ? requests : nil
    }

    public var allModels: [CompanionModelRow] {
        guard let additionalModels else { return models }
        return models + additionalModels
    }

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
        models: [CompanionModelRow],
        fullFamilyUsage: [FamilyUsage]? = nil,
        requestCountIncomplete: Bool? = nil
    ) {
        self.range = range
        self.requestCountIncomplete = requestCountIncomplete ?? (requests == 0 && totalTokens > 0)
        self.requests = requests
        self.totalTokens = totalTokens
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheHitRate = cacheHitRate
        self.estimatedCostUsd = estimatedCostUsd
        self.unpricedTokens = unpricedTokens
        self.daily = daily
        self.fullFamilyUsage = FamilyUsage.legacyTotals(fullFamilyUsage)
        self.extraFamilyTokens = AdditionalFamilyTokens(fullFamilyUsage)
        let legacyLimit = CompanionSnapshotCodec.legacyModelRows
        self.models = Array(models.prefix(legacyLimit))
        additionalModels = models.count > legacyLimit ? Array(models.dropFirst(legacyLimit)) : nil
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

    func quotaFreshnessText(now: Date, locale: Locale = .current) -> String {
        Self.freshnessText(since: quotaFreshnessDate, now: now, locale: locale)
    }

    func usageFreshnessText(now: Date, locale: Locale = .current) -> String {
        Self.freshnessText(since: usageFreshnessDate, now: now, locale: locale)
    }

    func quotaWidgetFreshnessText(now: Date, locale: Locale = .current) -> String? {
        Self.staleWidgetAgeText(since: quotaFreshnessDate, isStale: isQuotaStale(now: now), now: now, locale: locale)
    }

    func usageWidgetFreshnessText(now: Date, locale: Locale = .current) -> String? {
        Self.staleWidgetAgeText(since: usageFreshnessDate, isStale: isUsageStale(now: now), now: now, locale: locale)
    }

    private static func staleWidgetAgeText(since date: Date, isStale: Bool, now: Date, locale: Locale) -> String? {
        guard isStale else { return nil }
        return MetricFormatters.formatRelativeAge(since: date, now: now, locale: locale)
    }

    private static func freshnessText(since date: Date, now: Date, locale: Locale) -> String {
        if now.timeIntervalSince(date) < 60 {
            return AppLocalization.string("snapshot.freshness.just_updated", bundle: .module, locale: locale)
        }
        return AppLocalization.format(
            "snapshot.freshness.updated_ago",
            bundle: .module,
            locale: locale,
            MetricFormatters.formatRelativeAge(since: date, now: now, locale: locale)
        )
    }
}
