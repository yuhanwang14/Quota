import Foundation
import QuotaShared

public enum VisualProviderGroup: String, CaseIterable, Codable, Sendable, Comparable {
    case codex
    case claude
    case antigravity
    case other

    public var sortOrder: Int {
        switch self {
        case .codex: return 0
        case .claude: return 1
        case .antigravity: return 2
        case .other: return 3
        }
    }

    public var localizedTitle: LocalizedStringResource {
        switch self {
        case .codex: return LocalizedStringResource(stringLiteral: "Codex")
        case .claude: return LocalizedStringResource(stringLiteral: "Claude")
        case .antigravity: return LocalizedStringResource(stringLiteral: "Antigravity")
        case .other: return CoreL10n.resource("provider.group.other", defaultValue: "Other")
        }
    }

    public func displayTitle(locale: Locale) -> String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude"
        case .antigravity: return "Antigravity"
        case .other: return CoreL10n.string("provider.group.other", locale: locale)
        }
    }

    public var displayTitle: String {
        displayTitle(locale: .current)
    }

    public static func < (lhs: VisualProviderGroup, rhs: VisualProviderGroup) -> Bool {
        lhs.sortOrder < rhs.sortOrder
    }
}

public struct ProviderID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        let sanitized = TextSanitizer.sanitizeField(rawValue.trimmingCharacters(in: .whitespacesAndNewlines))
        self.rawValue = sanitized.lowercased()
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.init(rawValue: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let openai = ProviderID(rawValue: "openai")
    public static let anthropic = ProviderID(rawValue: "anthropic")
    public static let anthropic2 = ProviderID(rawValue: "anthropic2")
    public static let cursor = ProviderID(rawValue: "cursor")
    public static let deepseek = ProviderID(rawValue: "deepseek")
    public static let zai = ProviderID(rawValue: "zai")
    public static let antigravity = ProviderID(rawValue: "antigravity")
    public static let opencodeGo = ProviderID(rawValue: "opencode-go")
    public static let googleAntigravity = ProviderID(rawValue: "google-antigravity")
    public static let xai = ProviderID(rawValue: "xai")
    public static let opencodeFree = ProviderID(rawValue: "opencode-free")
    public static let anthropicNative = ProviderID(rawValue: "anthropic-native")
    public static let unknown = ProviderID(rawValue: "unknown")

    public var quotaService: QuotaService? {
        QuotaService.resolve(rawValue)
    }

    var isUnlistedService: Bool {
        visualGroup == .other && quotaService == nil && self != .unknown
    }

    var modelNamespace: ModelFamily? {
        switch rawValue {
        case "qwen", "qwen-code", "qwen-portal", "dashscope", "bailian", "alibaba-cloud": .qwen
        case "glm", "zai", "z.ai", "z-ai", "zhipu", "zhipuai", "zhipu-ai", "bigmodel", "zai-coding-plan": .glm
        case "kimi", "kimi-code", "kimi-coding", "moonshot", "moonshotai", "moonshot-ai": .kimi
        case "minimax", "minimax-cn", "minimax-portal", "minimax-coding-plan": .minimax
        case "grok", "xai", "x-ai", "x.ai", "grok-build": .grok
        case "deepseek", "deep-seek", "deepseek-ai", "deepseek-api": .deepseek
        case "doubao", "bytedance", "volcengine", "volcengine-ark", "volcengine-coding-plan", "byteplus": .doubao
        case "mimo", "xiaomi", "xiaomi-mimo", "xiaomimimo": .mimo
        case "stepfun", "stepfun-ai", "stepfunai": .stepfun
        case "hunyuan", "tencent-hunyuan", "tencentcloud-hunyuan": .hunyuan
        case "ernie", "wenxin", "baidu", "baidu-qianfan", "qianfan": .ernie
        case "longcat", "meituan-longcat": .longcat
        case "ling", "ant-ling", "inclusionai": .ling
        case "mistral", "mistral-ai", "mistralai", "codestral": .mistral
        case "llama", "meta", "meta-llama": .llama
        case "gemma", "google-gemma": .gemma
        case "sonar", "perplexity", "perplexity-ai": .sonar
        case "cohere", "cohere-ai", "cohereai": .cohere
        case "amazon-nova", "aws-nova": .nova
        case "phi", "microsoft-phi": .phi
        case "nemotron", "nvidia-nemotron": .nemotron
        case "granite", "ibm-granite": .granite
        default: nil
        }
    }

    public var visualGroup: VisualProviderGroup {
        switch rawValue {
        case "openai":
            return .codex
        case "anthropic", "anthropic2":
            return .claude
        case "antigravity":
            return .antigravity
        default:
            return .other
        }
    }

    public var visualGroupKey: String {
        switch rawValue {
        case "anthropic", "anthropic2": return "anthropic"
        case "openai": return "openai"
        case "antigravity": return "antigravity"
        default: return quotaService?.id ?? "other"
        }
    }

    public func vendorDisplayName(locale: Locale) -> String {
        switch rawValue {
        case "openai": return "OpenAI"
        case "anthropic", "anthropic2": return "Claude"
        case "deepseek": return "DeepSeek"
        case "zai": return "Z.ai"
        case "antigravity": return "Antigravity"
        case "google-antigravity": return "Google Antigravity"
        case "opencode-go": return "OpenCode Go"
        case "opencode-free": return "OpenCode Free"
        case "anthropic-native": return "Anthropic"
        case "xai": return "xAI"
        case "unknown", "": return CoreL10n.string("common.unclassified", locale: locale)
        default: return quotaService?.displayName(locale: locale) ?? TextSanitizer.sanitizeField(rawValue).capitalized
        }
    }

    public func apiAccountTitle(locale: Locale) -> String {
        let vendor = vendorDisplayName(locale: locale)
        return vendor.hasSuffix(" API") ? vendor : "\(vendor) API"
    }

    public var vendorDisplayName: String {
        vendorDisplayName(locale: .current)
    }
}

public enum DataSourceKind: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case ocx
    case agy
    case codex
    case claude
    case cursor
    case claudeDesktop
    case splash
    case openCode
    case pi
    case vscode
    case ccSwitch

    public var id: String { rawValue }

    public var localizedDisplayName: LocalizedStringResource {
        switch self {
        case .ocx: return CoreL10n.resource("source.ocx_proxy", defaultValue: "OpenCodex")
        case .agy: return LocalizedStringResource(stringLiteral: "Antigravity")
        case .codex: return CoreL10n.resource("source.codex_native", defaultValue: "Codex")
        case .claude: return LocalizedStringResource(stringLiteral: "Claude Code")
        case .cursor: return CoreL10n.resource("source.cursor", defaultValue: "Cursor")
        case .claudeDesktop: return CoreL10n.resource("source.claude_desktop", defaultValue: "Claude Desktop")
        case .splash: return CoreL10n.resource("source.splash", defaultValue: "Splash")
        case .openCode: return CoreL10n.resource("source.open_code", defaultValue: "OpenCode")
        case .pi: return CoreL10n.resource("source.pi", defaultValue: "Pi")
        case .vscode: return CoreL10n.resource("source.vs_code", defaultValue: "VS Code")
        case .ccSwitch: return CoreL10n.resource("source.cc_switch", defaultValue: "CC Switch")
        }
    }

    public func displayName(locale: Locale) -> String {
        switch self {
        case .ocx: return CoreL10n.string("source.ocx_proxy", locale: locale)
        case .agy: return "Antigravity"
        case .codex: return CoreL10n.string("source.codex_native", locale: locale)
        case .claude: return "Claude Code"
        case .cursor: return CoreL10n.string("source.cursor", locale: locale)
        case .claudeDesktop: return CoreL10n.string("source.claude_desktop", locale: locale)
        case .splash: return CoreL10n.string("source.splash", locale: locale)
        case .openCode: return CoreL10n.string("source.open_code", locale: locale)
        case .pi: return CoreL10n.string("source.pi", locale: locale)
        case .vscode: return CoreL10n.string("source.vs_code", locale: locale)
        case .ccSwitch: return CoreL10n.string("source.cc_switch", locale: locale)
        }
    }

    public var displayName: String {
        displayName(locale: .current)
    }

    public var supportsQuota: Bool {
        switch self {
        case .ocx, .agy: return true
        case .codex, .claude, .cursor, .claudeDesktop, .splash, .openCode, .pi, .vscode, .ccSwitch: return false
        }
    }
}

public enum AccountKind: String, Codable, Sendable {
    case codexNative
    case codexPool
    case oauth
    case apiKey
    case modelGroup
}

public enum AccountHealth: Equatable, Codable, Sendable {
    case healthy
    case degraded(String)
    case error(String)
    case unknown

    public var isHealthy: Bool {
        if case .healthy = self { return true }
        return false
    }

    public var isAbnormal: Bool {
        switch self {
        case .degraded, .error:
            return true
        case .healthy, .unknown:
            return false
        }
    }

    public func sanitized() -> AccountHealth {
        switch self {
        case .healthy, .unknown:
            return self
        case .degraded(let msg):
            return .degraded(TextSanitizer.sanitize(msg))
        case .error(let msg):
            return .error(TextSanitizer.sanitize(msg))
        }
    }
}

public enum QuotaWindowKind: String, Codable, Sendable {
    case fiveHour
    case weekly
    case monthly
    case daily
    case modelScoped
    case custom
    case balance

    public var sortPriority: Int {
        switch self {
        case .fiveHour: return 0
        case .weekly: return 1
        case .monthly: return 2
        case .daily: return 3
        case .modelScoped: return 4
        case .custom: return 5
        case .balance: return 6
        }
    }

    public var localizedTitle: LocalizedStringResource {
        switch self {
        case .fiveHour: return CoreL10n.resource("window.kind.five_hour", defaultValue: "5h")
        case .weekly: return CoreL10n.resource("window.kind.weekly", defaultValue: "Week")
        case .monthly: return CoreL10n.resource("window.kind.monthly", defaultValue: "Month")
        case .daily: return CoreL10n.resource("window.kind.daily", defaultValue: "Day")
        case .modelScoped: return CoreL10n.resource("window.kind.model_scoped", defaultValue: "Model")
        case .custom: return CoreL10n.resource("window.kind.custom", defaultValue: "Custom")
        case .balance: return CoreL10n.resource("window.kind.balance", defaultValue: "Balance")
        }
    }

    public func displayTitle(locale: Locale) -> String {
        AppLocalization.string(localizedTitle, locale: locale)
    }

    public var displayTitle: String {
        displayTitle(locale: .current)
    }
}

public enum QuotaWindowFallbackKind: String, Codable, Sendable {
    case window
    case custom
    case subwindow
}

extension CompanionWindowGeneratedKind {
    public init(_ fallbackKind: QuotaWindowFallbackKind) {
        switch fallbackKind {
        case .window: self = .window
        case .custom: self = .custom
        case .subwindow: self = .subwindow
        }
    }
}

public enum QuotaMetric: Equatable, Codable, Sendable {
    case utilization(usedFraction: Double)
    case balance(displayAmount: String, isZero: Bool, currency: String?, amount: Double?, grantedAmount: Double?)
    case unlimited(label: String)
    case disabled(reason: String?)
    case unavailable

    public var standaloneValue: CompanionWindowValue? {
        switch self {
        case .balance(let display, _, let currency, let amount, _):
            let value: CompanionWindowValue
            if currency == "credits", let amount {
                value = .credits(amount)
            } else {
                value = .money(display)
            }
            return value.isValid ? value : nil
        case .unlimited: return .unlimited
        default: return nil
        }
    }

    public var rawUsedFraction: Double? {
        guard case .utilization(let used) = self, used.isFinite else { return nil }
        return max(0, used)
    }

    public var usedFraction: Double? {
        rawUsedFraction.map { min(max($0, 0), 1) }
    }

    public var remainingFraction: Double? {
        usedFraction.map { min(max(1 - $0, 0), 1) }
    }

    public func displayFraction(for direction: QuotaDisplayDirection) -> Double? {
        switch direction {
        case .remaining:
            return remainingFraction
        case .used:
            return rawUsedFraction
        }
    }

    public func sanitized() -> QuotaMetric {
        switch self {
        case .utilization, .unavailable:
            return self
        case .balance(let displayAmount, let isZero, let currency, let amount, let grantedAmount):
            return .balance(
                displayAmount: TextSanitizer.sanitize(displayAmount),
                isZero: isZero,
                currency: currency,
                amount: amount,
                grantedAmount: grantedAmount
            )
        case .unlimited(let label):
            return .unlimited(label: TextSanitizer.sanitize(label))
        case .disabled(let reason):
            return .disabled(reason: reason.map { TextSanitizer.sanitize($0) })
        }
    }
}

public struct QuotaWindow: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let label: String
    public let kind: QuotaWindowKind
    public let fallbackKind: QuotaWindowFallbackKind?
    public let fallbackIndex: Int?
    public let metric: QuotaMetric
    public let resetAt: Date?
    public let weeklyAllowanceFraction: Double?
    public let humanDescription: String?
    public let isDisplayOnly: Bool
    public let isExpiry: Bool

    public init(
        id: String,
        label: String,
        kind: QuotaWindowKind,
        fallbackKind: QuotaWindowFallbackKind? = nil,
        fallbackIndex: Int? = nil,
        metric: QuotaMetric,
        resetAt: Date? = nil,
        weeklyAllowanceFraction: Double? = nil,
        humanDescription: String? = nil,
        isDisplayOnly: Bool = false,
        isExpiry: Bool = false
    ) {
        self.id = TextSanitizer.sanitizeField(id)
        self.label = TextSanitizer.sanitizeField(label)
        self.kind = kind
        self.fallbackKind = fallbackKind
        self.fallbackIndex = fallbackIndex
        self.metric = metric.sanitized()
        self.resetAt = resetAt
        self.weeklyAllowanceFraction = weeklyAllowanceFraction
        self.humanDescription = humanDescription.map { TextSanitizer.sanitize($0) }
        self.isDisplayOnly = isDisplayOnly
        self.isExpiry = isExpiry
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, kind, fallbackKind, fallbackIndex, metric, resetAt, weeklyAllowanceFraction, humanDescription
        case isDisplayOnly, isExpiry
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            label: try c.decode(String.self, forKey: .label),
            kind: try c.decode(QuotaWindowKind.self, forKey: .kind),
            fallbackKind: try c.decodeIfPresent(QuotaWindowFallbackKind.self, forKey: .fallbackKind),
            fallbackIndex: try c.decodeIfPresent(Int.self, forKey: .fallbackIndex),
            metric: try c.decode(QuotaMetric.self, forKey: .metric),
            resetAt: try c.decodeIfPresent(Date.self, forKey: .resetAt),
            weeklyAllowanceFraction: try c.decodeIfPresent(Double.self, forKey: .weeklyAllowanceFraction),
            humanDescription: try c.decodeIfPresent(String.self, forKey: .humanDescription),
            isDisplayOnly: try c.decodeIfPresent(Bool.self, forKey: .isDisplayOnly) ?? false,
            isExpiry: try c.decodeIfPresent(Bool.self, forKey: .isExpiry) ?? false
        )
    }

    public func sanitized() -> QuotaWindow {
        QuotaWindow(
            id: id,
            label: label,
            kind: kind,
            fallbackKind: fallbackKind,
            fallbackIndex: fallbackIndex,
            metric: metric,
            resetAt: resetAt,
            weeklyAllowanceFraction: weeklyAllowanceFraction,
            humanDescription: humanDescription,
            isDisplayOnly: isDisplayOnly,
            isExpiry: isExpiry
        )
    }

    public func localizedLabel(locale: Locale = .current) -> String {
        switch kind {
        case .fiveHour, .weekly, .monthly, .daily:
            return kind.displayTitle(locale: locale)
        case .modelScoped, .custom, .balance:
            if let fallbackKind, let fallbackIndex {
                return CompanionWindowGeneratedKind(fallbackKind).localizedLabel(index: fallbackIndex, locale: locale)
            }
            let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed == CoreL10n.string("window.kind.daily", locale: Locale(identifier: "zh-Hans")) {
                return QuotaWindowKind.daily.displayTitle(locale: locale)
            }
            if let poolKind = CompanionPoolKind.matchingLegacyLabel(label) {
                return poolKind.localizedLabel(locale: locale)
            }
            return CompanionWindowValue.localizeLabel(label, locale: locale)
        }
    }
}

public enum AccountDisplayNameKind: String, Codable, Sendable {
    case explicit
    case vendor
    case vendorAPIKey
}

public struct QuotaAccount: Identifiable, Equatable, Codable, Sendable, VersionContentComparable {
    public let id: String
    public let source: DataSourceKind
    public let provider: ProviderID
    public let accountKind: AccountKind
    public let displayName: String
    public let displayNameKind: AccountDisplayNameKind?
    public let disambiguator: String?
    public let poolKind: CompanionPoolKind?
    public let slotTag: String?
    public let slotKind: CompanionSlotKind?
    public let plan: String?
    public let isActive: Bool
    public let isPaused: Bool
    public let needsReauth: Bool
    public let health: AccountHealth
    public let priority: Int?
    public let autoSwitchUsedThreshold: Double?
    public let quotaUnavailable: Bool
    public let upstreamUpdatedAt: Date?
    public let primaryWindows: [QuotaWindow]
    public let secondaryWindows: [QuotaWindow]
    public let detailNote: String?

    public init(
        id: String,
        source: DataSourceKind,
        provider: ProviderID,
        accountKind: AccountKind,
        displayName: String,
        displayNameKind: AccountDisplayNameKind? = nil,
        disambiguator: String? = nil,
        poolKind: CompanionPoolKind? = nil,
        slotTag: String? = nil,
        slotKind: CompanionSlotKind? = nil,
        plan: String? = nil,
        isActive: Bool,
        isPaused: Bool = false,
        needsReauth: Bool = false,
        health: AccountHealth = .unknown,
        priority: Int? = nil,
        autoSwitchUsedThreshold: Double? = nil,
        quotaUnavailable: Bool = false,
        upstreamUpdatedAt: Date? = nil,
        primaryWindows: [QuotaWindow],
        secondaryWindows: [QuotaWindow] = [],
        detailNote: String? = nil
    ) {
        self.id = Self.sanitizeAccountID(id)
        self.source = source
        self.provider = provider
        self.accountKind = accountKind
        self.displayName = TextSanitizer.sanitizeField(displayName)
        self.displayNameKind = displayNameKind
        self.disambiguator = disambiguator.map { TextSanitizer.sanitizeField($0) }
        self.poolKind = poolKind
        self.slotTag = slotTag.map { TextSanitizer.sanitizeField($0) }
        self.slotKind = slotKind
        self.plan = plan.map { TextSanitizer.sanitizeField($0) }
        self.isActive = isActive
        self.isPaused = isPaused
        self.needsReauth = needsReauth
        self.health = health.sanitized()
        self.priority = priority
        self.autoSwitchUsedThreshold = autoSwitchUsedThreshold
        self.quotaUnavailable = quotaUnavailable
        self.upstreamUpdatedAt = upstreamUpdatedAt
        self.primaryWindows = primaryWindows.map { $0.sanitized() }
        self.secondaryWindows = secondaryWindows.map { $0.sanitized() }
        self.detailNote = detailNote.map { TextSanitizer.sanitize($0) }
    }

    private enum CodingKeys: String, CodingKey {
        case id, source, provider, accountKind, displayName, displayNameKind, disambiguator, poolKind, slotTag, slotKind, plan
        case isActive, isPaused, needsReauth, health, priority, autoSwitchUsedThreshold
        case quotaUnavailable, upstreamUpdatedAt, primaryWindows, secondaryWindows, detailNote
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            source: try c.decode(DataSourceKind.self, forKey: .source),
            provider: try c.decode(ProviderID.self, forKey: .provider),
            accountKind: try c.decode(AccountKind.self, forKey: .accountKind),
            displayName: try c.decode(String.self, forKey: .displayName),
            displayNameKind: try c.decodeIfPresent(AccountDisplayNameKind.self, forKey: .displayNameKind),
            disambiguator: try c.decodeIfPresent(String.self, forKey: .disambiguator),
            poolKind: try c.decodeIfPresent(CompanionPoolKind.self, forKey: .poolKind),
            slotTag: try c.decodeIfPresent(String.self, forKey: .slotTag),
            slotKind: try c.decodeIfPresent(CompanionSlotKind.self, forKey: .slotKind),
            plan: try c.decodeIfPresent(String.self, forKey: .plan),
            isActive: try c.decode(Bool.self, forKey: .isActive),
            isPaused: try c.decode(Bool.self, forKey: .isPaused),
            needsReauth: try c.decode(Bool.self, forKey: .needsReauth),
            health: try c.decode(AccountHealth.self, forKey: .health),
            priority: try c.decodeIfPresent(Int.self, forKey: .priority),
            autoSwitchUsedThreshold: try c.decodeIfPresent(Double.self, forKey: .autoSwitchUsedThreshold),
            quotaUnavailable: try c.decode(Bool.self, forKey: .quotaUnavailable),
            upstreamUpdatedAt: try c.decodeIfPresent(Date.self, forKey: .upstreamUpdatedAt),
            primaryWindows: try c.decode([QuotaWindow].self, forKey: .primaryWindows),
            secondaryWindows: try c.decode([QuotaWindow].self, forKey: .secondaryWindows),
            detailNote: try c.decodeIfPresent(String.self, forKey: .detailNote)
        )
    }

    public func localizedDisplayName(locale: Locale = .current) -> String {
        switch displayNameKind {
        case .explicit:
            return displayName
        case .vendor:
            return provider.vendorDisplayName(locale: locale)
        case .vendorAPIKey:
            let base = provider.apiAccountTitle(locale: locale)
            if let hashRange = displayName.range(of: " #", options: .backwards) {
                return "\(base)\(displayName[hashRange.lowerBound...])"
            }
            return base
        case nil:
            guard provider == .unknown else { return displayName }
            let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let zhVendor = provider.vendorDisplayName(locale: Locale(identifier: "zh-Hans"))
            let enVendor = provider.vendorDisplayName(locale: Locale(identifier: "en"))
            let localized = provider.vendorDisplayName(locale: locale)
            if trimmed == zhVendor || trimmed.caseInsensitiveCompare(enVendor) == .orderedSame {
                return localized
            }
            for prefix in ["\(zhVendor) API", "\(enVendor) API"] {
                if trimmed.count >= prefix.count,
                   trimmed.prefix(prefix.count).caseInsensitiveCompare(prefix) == .orderedSame {
                    let remainder = trimmed.dropFirst(prefix.count)
                    if remainder.isEmpty || remainder.hasPrefix(" #") {
                        return "\(localized) API\(remainder)"
                    }
                }
            }
            return displayName
        }
    }

    public func localizedSlotTag(locale: Locale = .current) -> String? {
        CompanionAccount.localizedSlotTag(slotKind: slotKind, legacyTag: slotTag, locale: locale)
    }

    public func localizedDisambiguator(locale: Locale = .current) -> String? {
        CompanionAccount.localizedPoolLabel(poolKind: poolKind, legacyLabel: disambiguator, locale: locale)
    }

    public func sanitized() -> QuotaAccount {
        copying(upstreamUpdatedAt: upstreamUpdatedAt)
    }

    public func withoutFetchTimestamp() -> QuotaAccount {
        copying(upstreamUpdatedAt: nil)
    }

    public func isVersionContentEqual(to other: QuotaAccount) -> Bool {
        withoutFetchTimestamp() == other.withoutFetchTimestamp()
    }

    private func copying(upstreamUpdatedAt: Date?) -> QuotaAccount {
        QuotaAccount(
            id: id,
            source: source,
            provider: provider,
            accountKind: accountKind,
            displayName: displayName,
            displayNameKind: displayNameKind,
            disambiguator: disambiguator,
            poolKind: poolKind,
            slotTag: slotTag,
            slotKind: slotKind,
            plan: plan,
            isActive: isActive,
            isPaused: isPaused,
            needsReauth: needsReauth,
            health: health,
            priority: priority,
            autoSwitchUsedThreshold: autoSwitchUsedThreshold,
            quotaUnavailable: quotaUnavailable,
            upstreamUpdatedAt: upstreamUpdatedAt,
            primaryWindows: primaryWindows,
            secondaryWindows: secondaryWindows,
            detailNote: detailNote
        )
    }

    private static func sanitizeAccountID(_ rawID: String) -> String {
        if TextSanitizer.sanitize(rawID) == rawID {
            return rawID
        }
        return TextSanitizer.safeAccountIDComponent(rawID)
    }

    public func activeRemainingFraction(for window: QuotaWindow) -> Double? {
        guard !quotaUnavailable, !window.isDisplayOnly else { return nil }
        return window.metric.remainingFraction
    }

    public func alertLevel(for window: QuotaWindow) -> MenuBarAlertLevel {
        MenuBarAlertLevel(remainingFraction: activeRemainingFraction(for: window))
    }

    public var bottleneckRemainingFraction: Double? {
        primaryWindows.compactMap(activeRemainingFraction(for:)).min()
    }

    public var isNonUtilizationOnly: Bool {
        let allWindows = primaryWindows + secondaryWindows
        guard !allWindows.isEmpty else { return false }
        return allWindows.allSatisfy { metric in
            switch metric.metric {
            case .utilization:
                return false
            case .balance, .unlimited, .disabled, .unavailable:
                return true
            }
        }
    }

    public var isBalanceOrUnlimitedOnly: Bool {
        let allWindows = primaryWindows + secondaryWindows
        guard !allWindows.isEmpty else { return false }
        return allWindows.allSatisfy { window in
            switch window.metric {
            case .balance, .unlimited:
                return true
            case .utilization, .disabled, .unavailable:
                return false
            }
        }
    }

    public var isBalanceOrUnlimitedOrDisabledOnly: Bool {
        let allWindows = primaryWindows + secondaryWindows
        guard !allWindows.isEmpty else { return false }
        return allWindows.allSatisfy { window in
            switch window.metric {
            case .balance, .unlimited, .disabled:
                return true
            case .utilization, .unavailable:
                return false
            }
        }
    }

    public var isAbnormal: Bool {
        needsReauth || isPaused || quotaUnavailable || health.isAbnormal
    }
}
