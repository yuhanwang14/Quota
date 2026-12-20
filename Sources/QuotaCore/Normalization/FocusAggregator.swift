import Foundation
import QuotaShared

public enum MenuBarAlertLevel: Int, Comparable, Codable, Sendable {
    case none = 0
    case amber = 1
    case red = 2

    private static let redRemainingThreshold: Double = 0.05
    private static let amberRemainingThreshold: Double = 0.20
    private static let thresholdEpsilon: Double = 1e-9

    public init(remainingFraction: Double?) {
        guard let remainingFraction else {
            self = .none
            return
        }
        if remainingFraction <= Self.redRemainingThreshold + Self.thresholdEpsilon {
            self = .red
        } else if remainingFraction <= Self.amberRemainingThreshold + Self.thresholdEpsilon {
            self = .amber
        } else {
            self = .none
        }
    }

    public static func < (lhs: MenuBarAlertLevel, rhs: MenuBarAlertLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct FocusBackupHint: Equatable, Codable, Sendable {
    public let accountName: String
    public let disambiguator: String?
    public let poolKind: CompanionPoolKind?
    public let accountProvider: ProviderID?
    public let accountDisplayNameKind: AccountDisplayNameKind?
    public let remainingFraction: Double

    public init(
        accountName: String,
        disambiguator: String? = nil,
        poolKind: CompanionPoolKind? = nil,
        accountProvider: ProviderID? = nil,
        accountDisplayNameKind: AccountDisplayNameKind? = nil,
        remainingFraction: Double
    ) {
        self.accountName = accountName
        self.disambiguator = disambiguator
        self.poolKind = poolKind
        self.accountProvider = accountProvider
        self.accountDisplayNameKind = accountDisplayNameKind
        self.remainingFraction = remainingFraction
    }

    public func localizedText(locale: Locale = .current) -> String {
        let resolvedName: String
        if let accountProvider, let accountDisplayNameKind {
            switch accountDisplayNameKind {
            case .explicit:
                resolvedName = accountName
            case .vendor:
                resolvedName = accountProvider.vendorDisplayName(locale: locale)
            case .vendorAPIKey:
                let base = accountProvider.apiAccountTitle(locale: locale)
                if let hashRange = accountName.range(of: " #", options: .backwards) {
                    resolvedName = "\(base)\(accountName[hashRange.lowerBound...])"
                } else {
                    resolvedName = base
                }
            }
        } else {
            resolvedName = accountName
        }
        let resolvedDisambig = CompanionAccount.localizedPoolLabel(
            poolKind: poolKind,
            legacyLabel: disambiguator,
            locale: locale
        )
        let backupName = resolvedDisambig.map { "\(resolvedName) (\($0))" } ?? resolvedName
        let pct = MetricFormatters.formatPercent(remainingFraction)
        return CoreL10n.format("focus.backup_available", locale: locale, backupName, pct)
    }
}

public struct TrackFocusStatus: Equatable, Codable, Sendable {
    public let remainingFraction: Double?
    public let usedFraction: Double?
    public let bottleneckAccountID: String?
    public let bottleneckLabel: String?
    public let bottleneckGroup: VisualProviderGroup?
    public let alertLevel: MenuBarAlertLevel
    public let isOffline: Bool
    public let backupHints: [FocusBackupHint]

    public init(
        remainingFraction: Double?,
        usedFraction: Double?,
        bottleneckAccountID: String?,
        bottleneckLabel: String?,
        bottleneckGroup: VisualProviderGroup? = nil,
        alertLevel: MenuBarAlertLevel,
        isOffline: Bool,
        backupHints: [FocusBackupHint]
    ) {
        self.remainingFraction = remainingFraction
        self.usedFraction = usedFraction
        self.bottleneckAccountID = bottleneckAccountID
        self.bottleneckLabel = bottleneckLabel
        self.bottleneckGroup = bottleneckGroup
        self.alertLevel = alertLevel
        self.isOffline = isOffline
        self.backupHints = backupHints
    }

    public func displayFraction(for direction: QuotaDisplayDirection) -> Double? {
        switch direction {
        case .remaining: return remainingFraction
        case .used: return usedFraction
        }
    }

    public func localizedBottleneckLabel(locale: Locale = .current) -> String? {
        if let bottleneckGroup {
            return bottleneckGroup.displayTitle(locale: locale)
        }
        return bottleneckLabel
    }
}

public struct FocusStatus: Equatable, Codable, Sendable {
    public let resolvedPinnedIDs: Set<String>
    public let ocxTrack: TrackFocusStatus
    public let agyTrack: TrackFocusStatus
    public let overallRemainingFraction: Double?
    public let overallUsedFraction: Double?
    public let overallBottleneckLabel: String?
    public let overallBottleneckGroup: VisualProviderGroup?
    public let alertLevel: MenuBarAlertLevel
    public let backupHints: [FocusBackupHint]

    public init(
        resolvedPinnedIDs: Set<String>,
        ocxTrack: TrackFocusStatus,
        agyTrack: TrackFocusStatus,
        overallRemainingFraction: Double?,
        overallUsedFraction: Double?,
        overallBottleneckLabel: String?,
        overallBottleneckGroup: VisualProviderGroup? = nil,
        alertLevel: MenuBarAlertLevel,
        backupHints: [FocusBackupHint]
    ) {
        self.resolvedPinnedIDs = resolvedPinnedIDs
        self.ocxTrack = ocxTrack
        self.agyTrack = agyTrack
        self.overallRemainingFraction = overallRemainingFraction
        self.overallUsedFraction = overallUsedFraction
        self.overallBottleneckLabel = overallBottleneckLabel
        self.overallBottleneckGroup = overallBottleneckGroup
        self.alertLevel = alertLevel
        self.backupHints = backupHints
    }

    public func overallDisplayFraction(for direction: QuotaDisplayDirection) -> Double? {
        switch direction {
        case .remaining: return overallRemainingFraction
        case .used: return overallUsedFraction
        }
    }

    public func localizedBackupHints(locale: Locale = .current) -> [String] {
        backupHints.map { $0.localizedText(locale: locale) }
    }

    public func summaryText(
        direction: QuotaDisplayDirection,
        updatedAt: Date? = nil,
        now: Date = Date(),
        locale: Locale = .current
    ) -> String {
        var segments: [String] = []

        if let ocxVal = ocxTrack.displayFraction(for: direction) {
            let pct = MetricFormatters.formatPercent(ocxVal)
            let dirWord = direction == .remaining
                ? CoreL10n.string("focus.direction.min_remaining", locale: locale)
                : CoreL10n.string("focus.direction.max_used", locale: locale)
            let sourceSuffix = ocxTrack.localizedBottleneckLabel(locale: locale)
                .map { CoreL10n.format("focus.source_suffix", locale: locale, $0) } ?? ""
            let offlineSuffix = ocxTrack.isOffline
                ? CoreL10n.string("focus.cached_suffix", locale: locale)
                : ""
            segments.append(
                CoreL10n.format("focus.pool_summary", locale: locale, dirWord, pct, sourceSuffix, offlineSuffix)
            )
        } else if ocxTrack.isOffline {
            segments.append(CoreL10n.string("focus.pool_offline", locale: locale))
        }

        if let agyVal = agyTrack.displayFraction(for: direction) {
            let pct = MetricFormatters.formatPercent(agyVal)
            let dirWord = direction == .remaining
                ? CoreL10n.string("focus.direction.remaining", locale: locale)
                : CoreL10n.string("focus.direction.used", locale: locale)
            let offlineSuffix = agyTrack.isOffline
                ? CoreL10n.string("focus.cached_suffix", locale: locale)
                : ""
            segments.append(
                CoreL10n.format("focus.agy_summary", locale: locale, dirWord, pct, offlineSuffix)
            )
        } else if agyTrack.isOffline {
            segments.append(CoreL10n.string("focus.agy_offline", locale: locale))
        }

        var lines: [String] = []
        if segments.isEmpty {
            lines.append(CoreL10n.string("focus.no_data", locale: locale))
        } else {
            let separator = CoreL10n.string("focus.separator", locale: locale)
            lines.append(CoreL10n.format("focus.header", locale: locale, segments.joined(separator: separator)))
        }

        for hint in localizedBackupHints(locale: locale) {
            lines.append(hint)
        }

        if let updatedAt {
            let age = MetricFormatters.formatRelativeAge(since: updatedAt, now: now, locale: locale)
            lines.append(CoreL10n.format("focus.updated_at", locale: locale, age))
        }

        return lines.joined(separator: "\n")
    }
}

public struct GroupQuotaReading: Equatable, Sendable {
    public let bottleneck: Double
    public let fiveHour: Double?
    public let weekly: Double?
    public let bottleneckKind: QuotaWindowKind

    public init(
        bottleneck: Double,
        fiveHour: Double?,
        weekly: Double?,
        bottleneckKind: QuotaWindowKind
    ) {
        self.bottleneck = bottleneck
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.bottleneckKind = bottleneckKind
    }

    public var showsDualLayer: Bool {
        guard let fiveHour, let weekly else { return false }
        return abs(bottleneck - min(fiveHour, weekly)) <= 1e-9
    }
}

public enum FocusAggregator {
    private static let defaultOcxFocusProviders: Set<ProviderID> = [.openai, .anthropic, .anthropic2]
    private static let thresholdEpsilon: Double = 1e-9

    public static func evaluate(
        ocxState: SourceFetchState<[QuotaAccount]>,
        agyState: SourceFetchState<[QuotaAccount]>,
        preferences: UserPreferences,
        sourceAvailability: SourceInstallationState = SourceInstallationState()
    ) -> FocusStatus {
        let ocxActive = !preferences.disabledSources.contains(.ocx) && sourceAvailability.isQuotaActive(.ocx)
        let agyActive = !preferences.disabledSources.contains(.agy) && sourceAvailability.isQuotaActive(.agy)
        let ocxAccounts = ocxActive ? visibleQuotaAccounts(ocxState.value ?? []) : []
        let agyAccounts = agyActive ? deduplicateByID(agyState.value ?? []) : []
        let allAccounts = deduplicateByID(ocxAccounts + agyAccounts)

        let eligibleIDs = Set(
            allAccounts
                .filter { !$0.isBalanceOrUnlimitedOrDisabledOnly }
                .map(\.id)
        )

        let resolvedFocusIDs: Set<String>
        if preferences.hasCustomizedPins {
            let validCustom = preferences.pinnedAccountIDs.filter { eligibleIDs.contains($0) }
            if !validCustom.isEmpty {
                resolvedFocusIDs = validCustom
            } else {
                resolvedFocusIDs = defaultFocusIDs(ocxAccounts: ocxAccounts, agyAccounts: agyAccounts)
            }
        } else {
            resolvedFocusIDs = defaultFocusIDs(ocxAccounts: ocxAccounts, agyAccounts: agyAccounts)
        }

        let ocxTrack = evaluateOcxTrack(
            allOcxAccounts: ocxAccounts,
            focusedIDs: resolvedFocusIDs,
            isOffline: ocxActive && ocxState.lastError != nil
        )
        let agyTrack = evaluateAgyTrack(
            allAgyAccounts: agyAccounts,
            focusedIDs: resolvedFocusIDs,
            isOffline: agyActive && agyState.lastError != nil
        )

        var overallRemaining: Double?
        var overallLabel: String?
        var overallGroup: VisualProviderGroup?
        if let ocxRem = ocxTrack.remainingFraction, let agyRem = agyTrack.remainingFraction {
            if ocxRem <= agyRem {
                overallRemaining = ocxRem
                overallLabel = ocxTrack.bottleneckLabel
                overallGroup = ocxTrack.bottleneckGroup
            } else {
                overallRemaining = agyRem
                overallLabel = agyTrack.bottleneckLabel
                overallGroup = agyTrack.bottleneckGroup
            }
        } else if let ocxRem = ocxTrack.remainingFraction {
            overallRemaining = ocxRem
            overallLabel = ocxTrack.bottleneckLabel
            overallGroup = ocxTrack.bottleneckGroup
        } else if let agyRem = agyTrack.remainingFraction {
            overallRemaining = agyRem
            overallLabel = agyTrack.bottleneckLabel
            overallGroup = agyTrack.bottleneckGroup
        }

        let overallUsed = overallRemaining.map { min(max(1.0 - $0, 0), 1) }
        let combinedAlert = max(ocxTrack.alertLevel, agyTrack.alertLevel)
        let combinedHints = ocxTrack.backupHints + agyTrack.backupHints

        return FocusStatus(
            resolvedPinnedIDs: resolvedFocusIDs,
            ocxTrack: ocxTrack,
            agyTrack: agyTrack,
            overallRemainingFraction: overallRemaining,
            overallUsedFraction: overallUsed,
            overallBottleneckLabel: overallLabel,
            overallBottleneckGroup: overallGroup,
            alertLevel: combinedAlert,
            backupHints: combinedHints
        )
    }

    public static func defaultFocusIDs(
        ocxAccounts: [QuotaAccount],
        agyAccounts: [QuotaAccount]
    ) -> Set<String> {
        var ids: Set<String> = []
        for account in ocxAccounts where defaultOcxFocusProviders.contains(account.provider) {
            if account.isActive && !account.isBalanceOrUnlimitedOrDisabledOnly {
                ids.insert(account.id)
            }
        }
        for account in agyAccounts where !account.isBalanceOrUnlimitedOrDisabledOnly {
            if AgyQuotaMapper.isGeminiPool(account) {
                ids.insert(account.id)
            }
        }
        return ids
    }

    private struct WindowPoolAccumulator {
        let kind: QuotaWindowKind
        var remaining: Double
        var capacity: Double

        var weightedRemaining: Double {
            remaining / capacity
        }
    }

    public static func visibleQuotaAccounts(_ accounts: [QuotaAccount]) -> [QuotaAccount] {
        deduplicateByID(accounts.filter(\.showsQuotaCard))
    }

    public static func capacityWeightedReadingsByGroup(
        accounts: [QuotaAccount],
        focusedIDs: Set<String>,
        capacityMultiplier: (QuotaAccount) -> Double
    ) -> [VisualProviderGroup: GroupQuotaReading] {
        var poolsByGroup: [VisualProviderGroup: [String: WindowPoolAccumulator]] = [:]
        for account in visibleQuotaAccounts(accounts) where focusedIDs.contains(account.id) && !account.isBalanceOrUnlimitedOrDisabledOnly {
            guard !account.quotaUnavailable else { continue }
            if account.source == .agy && account.provider.visualGroup == .antigravity
                && account.poolKind != .gemini && !AgyQuotaMapper.isGeminiPool(account) {
                continue
            }
            let capacity = capacityMultiplier(account)
            guard capacity.isFinite, capacity > 0 else { continue }
            for window in account.primaryWindows where !window.isDisplayOnly {
                guard let remaining = window.metric.remainingFraction else { continue }
                let windowKey: String
                switch window.kind {
                case .fiveHour, .weekly, .monthly, .daily:
                    windowKey = window.kind.rawValue
                case .modelScoped, .custom, .balance:
                    windowKey = "\(window.kind.rawValue):\(window.label)"
                }
                var pool = poolsByGroup[account.provider.visualGroup, default: [:]][windowKey]
                    ?? WindowPoolAccumulator(kind: window.kind, remaining: 0, capacity: 0)
                pool.remaining += remaining * capacity
                pool.capacity += capacity
                poolsByGroup[account.provider.visualGroup, default: [:]][windowKey] = pool
            }
        }
        return poolsByGroup.compactMapValues { pools in
            let sorted = pools
                .map { (key: $0.key, kind: $0.value.kind, value: $0.value.weightedRemaining) }
                .sorted { lhs, rhs in
                    if lhs.value != rhs.value { return lhs.value < rhs.value }
                    if lhs.kind.sortPriority != rhs.kind.sortPriority { return lhs.kind.sortPriority < rhs.kind.sortPriority }
                    return lhs.key < rhs.key
                }
            guard let tightest = sorted.first else { return nil }
            let fiveHour = sorted.filter { $0.kind == .fiveHour }.map(\.value).min()
            let weekly = sorted.filter { $0.kind == .weekly }.map(\.value).min()
            return GroupQuotaReading(
                bottleneck: tightest.value,
                fiveHour: fiveHour,
                weekly: weekly,
                bottleneckKind: tightest.kind
            )
        }
    }

    public static func capacityWeightedRemainingFractionByGroup(
        accounts: [QuotaAccount],
        focusedIDs: Set<String>,
        capacityMultiplier: (QuotaAccount) -> Double
    ) -> [VisualProviderGroup: Double] {
        capacityWeightedReadingsByGroup(
            accounts: accounts,
            focusedIDs: focusedIDs,
            capacityMultiplier: capacityMultiplier
        ).mapValues(\.bottleneck)
    }

    private static func deduplicateByID(_ accounts: [QuotaAccount]) -> [QuotaAccount] {
        var seen: Set<String> = []
        var result: [QuotaAccount] = []
        result.reserveCapacity(accounts.count)
        for account in accounts where seen.insert(account.id).inserted {
            result.append(account)
        }
        return result
    }

    private static func evaluateOcxTrack(
        allOcxAccounts: [QuotaAccount],
        focusedIDs: Set<String>,
        isOffline: Bool
    ) -> TrackFocusStatus {
        let focused = allOcxAccounts.filter {
            focusedIDs.contains($0.id) && !$0.isBalanceOrUnlimitedOrDisabledOnly
        }
        let alertAccounts = deduplicateByID(
            allOcxAccounts.filter { account in
                guard account.isActive && !account.isBalanceOrUnlimitedOrDisabledOnly else {
                    return false
                }
                return defaultOcxFocusProviders.contains(account.provider) || focusedIDs.contains(account.id)
            }
        )

        var minRemaining: Double?
        var minAccount: QuotaAccount?
        for account in focused {
            if let rem = account.bottleneckRemainingFraction {
                if minRemaining == nil || rem < minRemaining! {
                    minRemaining = rem
                    minAccount = account
                }
            }
        }

        var trackAlert: MenuBarAlertLevel = .none
        var backupHints: [FocusBackupHint] = []
        for account in alertAccounts {
            let rem = account.bottleneckRemainingFraction
            let remainingLevel = MenuBarAlertLevel(remainingFraction: rem)
            let isCritical = account.isAbnormal || remainingLevel == .red
            if isCritical {
                if let backup = bestEligibleBackup(for: account, among: allOcxAccounts),
                   let backupRem = backup.bottleneckRemainingFraction {
                    trackAlert = max(trackAlert, .amber)
                    let isDynamicUnknown = backup.provider == .unknown && backup.displayNameKind != .explicit
                    backupHints.append(FocusBackupHint(
                        accountName: backup.localizedDisplayName(locale: Locale(identifier: "en")),
                        disambiguator: backup.disambiguator,
                        poolKind: backup.poolKind,
                        accountProvider: isDynamicUnknown ? backup.provider : nil,
                        accountDisplayNameKind: isDynamicUnknown ? (backup.displayNameKind ?? .vendor) : nil,
                        remainingFraction: backupRem
                    ))
                } else {
                    trackAlert = max(trackAlert, .red)
                }
            } else if remainingLevel == .amber {
                trackAlert = max(trackAlert, .amber)
            }
        }

        let used = minRemaining.map { min(max(1.0 - $0, 0), 1) }
        return TrackFocusStatus(
            remainingFraction: minRemaining,
            usedFraction: used,
            bottleneckAccountID: minAccount?.id,
            bottleneckLabel: minAccount?.provider.visualGroup.displayTitle(locale: Locale(identifier: "en")),
            bottleneckGroup: minAccount?.provider.visualGroup,
            alertLevel: trackAlert,
            isOffline: isOffline,
            backupHints: backupHints
        )
    }

    private static func evaluateAgyTrack(
        allAgyAccounts: [QuotaAccount],
        focusedIDs: Set<String>,
        isOffline: Bool
    ) -> TrackFocusStatus {
        let focused = allAgyAccounts.filter {
            focusedIDs.contains($0.id) && !$0.isBalanceOrUnlimitedOrDisabledOnly
        }
        guard !focused.isEmpty else {
            return TrackFocusStatus(
                remainingFraction: nil,
                usedFraction: nil,
                bottleneckAccountID: nil,
                bottleneckLabel: nil,
                alertLevel: .none,
                isOffline: isOffline,
                backupHints: []
            )
        }

        var minRemaining: Double?
        var minAccount: QuotaAccount?
        var trackAlert: MenuBarAlertLevel = .none

        for account in focused {
            let rem = account.bottleneckRemainingFraction
            if let rem {
                if minRemaining == nil || rem < minRemaining! {
                    minRemaining = rem
                    minAccount = account
                }
            }

            guard account.isActive else { continue }
            let remainingLevel = account.isAbnormal ? .red : MenuBarAlertLevel(remainingFraction: rem)
            trackAlert = max(trackAlert, remainingLevel)
        }

        let used = minRemaining.map { min(max(1.0 - $0, 0), 1) }
        return TrackFocusStatus(
            remainingFraction: minRemaining,
            usedFraction: used,
            bottleneckAccountID: minAccount?.id,
            bottleneckLabel: minAccount?.localizedDisplayName(locale: Locale(identifier: "en")) ?? "Antigravity",
            bottleneckGroup: nil,
            alertLevel: trackAlert,
            isOffline: isOffline,
            backupHints: []
        )
    }

    private static func bestEligibleBackup(for target: QuotaAccount, among candidates: [QuotaAccount]) -> QuotaAccount? {
        candidates
            .filter { candidate in
                candidate.id != target.id
                    && !candidate.isActive
                    && candidate.provider == target.provider
                    && candidate.health == .healthy
                    && !candidate.isPaused
                    && !candidate.needsReauth
                    && !candidate.quotaUnavailable
                    && (candidate.bottleneckRemainingFraction ?? 0) > 0.05 + thresholdEpsilon
            }
            .max { lhs, rhs in
                (lhs.bottleneckRemainingFraction ?? 0) < (rhs.bottleneckRemainingFraction ?? 0)
            }
    }
}
