import CryptoKit
import Foundation
import QuotaShared

public enum CompanionSnapshotProjector {
    public static let ringGroups: [(group: VisualProviderGroup, family: CompanionModelFamily)] = [
        (.claude, .claude),
        (.codex, .gpt),
        (.antigravity, .gemini)
    ]

    private static let fallbackTimeZoneIdentifier = "GMT"
    private static let nameSuffixLength = 4
    private static let nameSeparator = " · "

    public static func project(
        snapshot: CoordinatorSnapshot,
        preferences: UserPreferences,
        now: Date,
        timeZone: TimeZone
    ) -> CompanionSnapshot {
        project(
            snapshot: snapshot,
            preferences: preferences,
            usageReports: overviewReports(for: snapshot, preferences: preferences, now: now, timeZone: timeZone),
            now: now,
            timeZone: timeZone
        )
    }

    public static func project(
        snapshot: CoordinatorSnapshot,
        preferences: UserPreferences,
        usageReports: [UsageRange: OverviewReport],
        now: Date,
        timeZone: TimeZone
    ) -> CompanionSnapshot {
        let focus = snapshot.focusStatus(preferences: preferences)
        let accounts = activeQuotaAccounts(in: snapshot, preferences: preferences)
        return CompanionSnapshot(
            generatedAt: wholeSeconds(now),
            timeZoneIdentifier: allowedText(timeZone.identifier) ?? fallbackTimeZoneIdentifier,
            quotaUpdatedAt: snapshot.quotaUpdatedAt(for: accounts).map(wholeSeconds),
            usageUpdatedAt: usageUpdatedAt(in: snapshot, preferences: preferences, usageReports: usageReports).map(wholeSeconds),
            rings: rings(accounts: accounts, focusedIDs: focus.resolvedPinnedIDs, preferences: preferences),
            overallAlertLevel: CompanionAlertLevel(focus.alertLevel),
            groups: accountGroups(accounts: accounts, starredIDs: preferences.visiblePinnedIDs(focus: focus)),
            usage: UsageRange.allCases.compactMap { range in
                usageReports[range].flatMap { usageSummary(from: $0, range: range) }
            }
        )
    }

    public static func overviewReports(
        for snapshot: CoordinatorSnapshot,
        preferences: UserPreferences,
        now: Date,
        timeZone: TimeZone,
        ranges: [UsageRange] = UsageRange.allCases
    ) -> [UsageRange: OverviewReport] {
        let ocxActive = isUsageSourceActive(.ocx, in: snapshot, preferences: preferences)
        let codex = isUsageSourceActive(.codex, in: snapshot, preferences: preferences) ? snapshot.codexTokenHistory.value : nil
        let claude = isUsageSourceActive(.claude, in: snapshot, preferences: preferences) ? snapshot.claudeHistory.value : nil
        let agy = isUsageSourceActive(.agy, in: snapshot, preferences: preferences) ? snapshot.agyTokenHistory.value : nil
        let reports = ranges.map { range in
            let report = OverviewReport.build(
                ocx: ocxActive ? snapshot.usageState(for: range).value : nil,
                codex: codex,
                claude: claude,
                agy: agy,
                range: range,
                sourceFilter: .all,
                now: now,
                timeZone: timeZone,
                ocxFallbackWindowStart: ocxActive ? snapshot.ocxUsageToday.value?.snapshotWindowStart : nil,
                ocxAllReport: ocxActive ? snapshot.ocxUsageAll.value : nil,
                fallbackCodexCutoff: ocxActive ? snapshot.lastKnownCodexCutoff : nil,
                localHistory: snapshot.companionLocalHistory(disabled: preferences.disabledSources),
                clientHistory: snapshot.companionClients(disabled: preferences.disabledSources)
            )
            return (range, report)
        }
        return Dictionary(uniqueKeysWithValues: reports)
    }

    public static func allowedText(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, passesCodecTextRules(text) else { return nil }
        return text
    }

    static func activeQuotaAccounts(in snapshot: CoordinatorSnapshot, preferences: UserPreferences) -> [QuotaAccount] {
        FocusAggregator.visibleQuotaAccounts(snapshot.allQuotaAccounts.filter {
            !preferences.disabledSources.contains($0.source)
        })
    }

    private static func isUsageSourceActive(
        _ source: DataSourceKind,
        in snapshot: CoordinatorSnapshot,
        preferences: UserPreferences
    ) -> Bool {
        snapshot.sourceAvailability.isActive(source) && !preferences.disabledSources.contains(source)
    }

    private static func usageUpdatedAt(
        in snapshot: CoordinatorSnapshot,
        preferences: UserPreferences,
        usageReports: [UsageRange: OverviewReport]
    ) -> Date? {
        var dates: [Date] = []
        for range in UsageRange.allCases {
            guard let report = usageReports[range], report.hasUsage else {
                continue
            }
            if report.participatingSources.contains(.ocx),
               isUsageSourceActive(.ocx, in: snapshot, preferences: preferences),
               let fetchedAt = snapshot.usageState(for: range).fetchedAt {
                dates.append(fetchedAt)
            }
            if report.participatingSources.contains(.codex),
               isUsageSourceActive(.codex, in: snapshot, preferences: preferences),
               let fetchedAt = snapshot.codexTokenHistory.fetchedAt {
                dates.append(fetchedAt)
            }
            if report.participatingSources.contains(.claude),
               isUsageSourceActive(.claude, in: snapshot, preferences: preferences),
               let fetchedAt = snapshot.claudeHistory.fetchedAt {
                dates.append(fetchedAt)
            }
            if report.participatingSources.contains(.agy),
               isUsageSourceActive(.agy, in: snapshot, preferences: preferences),
               let fetchedAt = snapshot.agyTokenHistory.fetchedAt {
                dates.append(fetchedAt)
            }
        }
        if let date = snapshot.clientsUpdatedAt, usageReports.values.contains(where: { report in
            report.participatingSources.contains {
                snapshot.clientHistory?.hasUsage($0) == true && isUsageSourceActive($0, in: snapshot, preferences: preferences)
            }
        }) { dates.append(date) }
        return dates.min() ?? (isUsageSourceActive(.splash, in: snapshot, preferences: preferences) ? snapshot.localModel?.updatedAt : nil)
    }

    private static func rings(
        accounts: [QuotaAccount],
        focusedIDs: Set<String>,
        preferences: UserPreferences
    ) -> [CompanionRing] {
        let readings = FocusAggregator.capacityWeightedReadingsByGroup(
            accounts: accounts,
            focusedIDs: focusedIDs,
            capacityMultiplier: { account in
                PlanCapacity.effectiveMultiplier(for: account, overrides: preferences.capacityMultiplierOverrides)
            }
        )
        return ringGroups.compactMap { entry in
            guard let reading = readings[entry.group], let fraction = finite(reading.bottleneck) else { return nil }
            let remaining = min(max(fraction, 0), 1)
            let fiveHour: Double?
            let weekly: Double?
            if reading.showsDualLayer,
               let rawFiveHour = finite(reading.fiveHour),
               let rawWeekly = finite(reading.weekly) {
                fiveHour = min(max(rawFiveHour, 0), 1)
                weekly = min(max(rawWeekly, 0), 1)
            } else {
                fiveHour = nil
                weekly = nil
            }
            return CompanionRing(
                family: entry.family,
                remainingFraction: remaining,
                alertLevel: CompanionAlertLevel(MenuBarAlertLevel(remainingFraction: remaining)),
                fiveHourRemaining: fiveHour,
                weeklyRemaining: weekly
            )
        }
    }

    private static func accountGroups(accounts: [QuotaAccount], starredIDs: Set<String>) -> [CompanionAccountGroup] {
        var remainingBudget = CompanionSnapshotCodec.maximumAccounts
        var groups: [CompanionAccountGroup] = []
        for group in VisualProviderGroup.allCases.sorted() {
            let members = accounts
                .filter { $0.quotaProvider.visualGroup == group }
                .prefix(remainingBudget)
                .map { companionAccount(from: $0, isStarred: starredIDs.contains($0.id)) }
            remainingBudget -= members.count
            if !members.isEmpty {
                groups.append(CompanionAccountGroup(group: CompanionProviderGroup(group), accounts: members))
            }
        }
        return groups
    }

    private static func companionAccount(from account: QuotaAccount, isStarred: Bool) -> CompanionAccount {
        let suffix = nameSuffix(for: account)
        let badge = PlanBadge(account: account).flatMap { badge in
            allowedText(badge.title).map { (title: $0, level: CompanionPlanLevel(badge.level)) }
        }
        let legacyLocale = Locale(identifier: "zh-Hans")
        let label = companionLabel(for: account, planTitle: badge?.title, suffix: suffix)
        let slotTag = account.localizedSlotTag(locale: legacyLocale).flatMap(allowedText)
        let resolvedName = accountName(account, label: label, suffix: suffix, legacyLocale: legacyLocale)
        let isUnclassifiedName = isSystemUnclassifiedName(resolvedName, for: account, legacyLocale: legacyLocale)
        let resolvedPoolLabel = poolLabel(account, label: label)
        let isUnclassifiedPoolLabel = resolvedPoolLabel.map {
            isSystemUnclassifiedPoolLabel($0, for: account, hasPlanBadge: badge != nil, legacyLocale: legacyLocale)
        }
        return CompanionAccount(
            id: opaqueAccountID(account.id),
            name: resolvedName,
            quotaService: account.quotaProvider.quotaService,
            isUnclassifiedName: isUnclassifiedName,
            poolLabel: resolvedPoolLabel,
            isUnclassifiedPoolLabel: isUnclassifiedPoolLabel,
            poolKind: account.poolKind,
            slotTag: slotTag,
            slotKind: account.slotKind,
            planTitle: badge?.title,
            planLevel: badge?.level,
            isStarred: isStarred,
            status: accountStatus(account),
            windows: windows(account)
        )
    }

    private static func isSystemUnclassifiedName(
        _ resolvedName: String,
        for account: QuotaAccount,
        legacyLocale: Locale
    ) -> Bool {
        let unclassified = CoreL10n.string("common.unclassified", locale: legacyLocale)
        guard account.displayNameKind != .explicit,
              !AgyPlanRecord.isValidMaskedEmail(resolvedName),
              account.provider.vendorDisplayName(locale: legacyLocale) == unclassified
        else {
            return false
        }
        return matchesSystemUnclassifiedText(resolvedName, unclassified: unclassified)
    }

    private static func isSystemUnclassifiedPoolLabel(
        _ resolvedPoolLabel: String,
        for account: QuotaAccount,
        hasPlanBadge: Bool,
        legacyLocale: Locale
    ) -> Bool {
        let unclassified = CoreL10n.string("common.unclassified", locale: legacyLocale)
        guard !hasPlanBadge,
              account.source != .agy,
              account.provider.vendorDisplayName(locale: legacyLocale) == unclassified
        else {
            return false
        }
        return matchesSystemUnclassifiedText(resolvedPoolLabel, unclassified: unclassified)
    }

    private static func matchesSystemUnclassifiedText(_ text: String, unclassified: String) -> Bool {
        text == unclassified
            || text == "\(unclassified) API"
            || text.hasPrefix("\(unclassified)\(nameSeparator)")
            || text.hasPrefix("\(unclassified) API\(nameSeparator)")
    }

    private static func nameSuffix(for account: QuotaAccount) -> String {
        let owner = account.source == .agy ? String(account.id.prefix { $0 != ":" }) : account.id
        return String(opaqueAccountID(owner).prefix(nameSuffixLength))
    }

    private static func accountName(_ account: QuotaAccount, label: String, suffix: String, legacyLocale: Locale) -> String {
        let name = account.localizedDisplayName(locale: legacyLocale)
        if account.provider.isUnlistedService { return label }
        if isIdentifierFreeName(name, for: account), let allowed = allowedText(name) {
            return allowed
        }
        if let maskedEmail = name.components(separatedBy: nameSeparator).first,
           AgyPlanRecord.isValidMaskedEmail(maskedEmail) {
            return maskedEmail + nameSeparator + suffix
        }
        return label
    }

    private static func isIdentifierFreeName(_ name: String, for account: QuotaAccount) -> Bool {
        if AgyPlanRecord.isValidMaskedEmail(name) {
            return true
        }
        let vendors = [
            account.provider.vendorDisplayName(locale: Locale(identifier: "en")),
            account.provider.vendorDisplayName(locale: Locale(identifier: "zh-Hans")),
        ]
        return vendors.contains { name == $0 || name == "\($0) API" }
    }

    private static func poolLabel(_ account: QuotaAccount, label: String) -> String? {
        switch account.source {
        case .agy:
            return account.localizedDisambiguator(locale: Locale(identifier: "zh-Hans")).flatMap(allowedText)
        case .ocx, .codex, .claude, .cursor, .claudeDesktop, .splash, .vscode, .openCode, .pi, .ccSwitch:
            guard account.disambiguator != nil else { return nil }
            return label
        }
    }

    private static func companionLabel(for account: QuotaAccount, planTitle: String?, suffix: String) -> String {
        let legacyLocale = Locale(identifier: "zh-Hans")
        if account.provider.isUnlistedService {
            return account.provider.visualGroup.displayTitle(locale: Locale(identifier: "en")) + nameSeparator + suffix
        }
        let vendor = account.provider.vendorDisplayName(locale: legacyLocale)
        let providerName = account.accountKind == .apiKey ? account.provider.apiAccountTitle(locale: legacyLocale) : vendor
        let base = planTitle ?? providerName
        return allowedText(base + nameSeparator + suffix)
            ?? account.provider.visualGroup.displayTitle(locale: legacyLocale) + nameSeparator + suffix
    }

    private static func accountStatus(_ account: QuotaAccount) -> CompanionAccountStatus {
        if account.needsReauth {
            return .needsReauth
        }
        if account.isPaused {
            return .paused
        }
        if account.health.isAbnormal || (account.quotaUnavailable && (!account.primaryWindows.isEmpty || !account.secondaryWindows.isEmpty)) {
            return .abnormal
        }
        return .normal
    }

    private static func windows(_ account: QuotaAccount) -> [CompanionWindow] {
        let legacyLocale = Locale(identifier: "zh-Hans")
        let windows = (account.primaryWindows + account.secondaryWindows).compactMap { window -> CompanionWindow? in
            let projectedLabel = account.quotaProvider.visualGroup == .other && window.fallbackKind == nil
                ? window.label : window.localizedLabel(locale: legacyLocale)
            guard let label = allowedText(projectedLabel) else { return nil }
            let remaining = finite(window.metric.remainingFraction)
            let kind = CompanionWindowKind(window)
            let generatedKind: CompanionWindowGeneratedKind? = kind == .other ? window.fallbackKind.map(CompanionWindowGeneratedKind.init) : nil
            let generatedIndex: Int? = generatedKind != nil ? window.fallbackIndex : nil
            return CompanionWindow(
                label: label,
                kind: kind,
                generatedKind: generatedKind,
                generatedIndex: generatedIndex,
                value: window.metric.standaloneValue,
                isDisplayOnly: window.isDisplayOnly ? true : nil,
                isExpiry: window.isExpiry ? true : nil,
                remainingFraction: remaining,
                resetsAt: window.resetAt.map(wholeMinutes),
                isDisabled: isDisabled(window.metric),
                alertLevel: CompanionAlertLevel(account.alertLevel(for: window))
            )
        }
        return Array(windows.prefix(CompanionSnapshotCodec.maximumWindowsPerAccount))
    }

    private static func isDisabled(_ metric: QuotaMetric) -> Bool {
        if case .disabled = metric {
            return true
        }
        return false
    }

    private static func usageSummary(from report: OverviewReport, range: UsageRange) -> CompanionUsageSummary? {
        guard report.hasUsage else { return nil }
        let summary = report.summary
        let models = modelRows(report.models)
        let trimmed = models.count < report.models.count || report.days.count > CompanionSnapshotCodec.maximumDailyPoints
        return CompanionUsageSummary(
            range: CompanionUsageRange(range),
            requests: max(0, summary.requests),
            totalTokens: max(0, summary.totalTokens),
            inputTokens: max(0, summary.inputTokens),
            outputTokens: max(0, summary.outputTokens),
            cacheReadTokens: max(0, summary.cacheReadTokens),
            cacheHitRate: finite(summary.cacheHitRate),
            estimatedCostUsd: finite(summary.estimatedCostUsd),
            unpricedTokens: max(0, summary.unpricedTokens),
            daily: dailyPoints(report.days),
            models: models,
            fullFamilyUsage: trimmed ? report.familyUsage : nil,
            requestCountIncomplete: report.requestEvidence != .complete
        )
    }

    private static func dailyPoints(_ days: [OverviewDayPoint]) -> [CompanionDailyPoint] {
        days.suffix(CompanionSnapshotCodec.maximumDailyPoints).compactMap { day in
            guard let date = allowedText(day.date) else { return nil }
            return CompanionDailyPoint(
                date: date,
                totalTokens: max(0, day.totalTokens),
                estimatedCostUsd: finite(day.estimatedCostUsd),
                claudeTokens: max(0, day.tokensByFamily[.claude] ?? 0),
                gptTokens: max(0, day.tokensByFamily[.gpt] ?? 0),
                geminiTokens: max(0, day.tokensByFamily[.gemini] ?? 0),
                qwenTokens: day.tokensByFamily[.qwen],
                glmTokens: day.tokensByFamily[.glm],
                kimiTokens: day.tokensByFamily[.kimi],
                minimaxTokens: day.tokensByFamily[.minimax],
                grokTokens: day.tokensByFamily[.grok],
                additionalTokens: day.tokensByFamily,
                otherTokens: max(0, day.tokensByFamily[.other] ?? 0)
            )
        }
    }

    private static func modelRows(_ rows: [OverviewBreakdownRow]) -> [CompanionModelRow] {
        let legacyLocale = Locale(identifier: "zh-Hans")
        let projected = rows.compactMap { row -> CompanionModelRow? in
            let rawName = row.isUnclassified ? row.localizedDisplayName(locale: legacyLocale) : row.displayName
            guard let name = truncatedAllowedText(rawName) else { return nil }
            return CompanionModelRow(
                displayName: name,
                isUnclassified: row.isUnclassified,
                family: row.family ?? .other,
                requests: max(0, row.requests),
                totalTokens: max(0, row.totalTokens),
                estimatedCostUsd: finite(row.estimatedCostUsd),
                requestCountIncomplete: row.requestEvidence != .complete
            )
        }
        return Array(projected.prefix(CompanionSnapshotCodec.maximumModelRows))
    }

    private static func truncatedAllowedText(_ raw: String) -> String? {
        allowedText(raw) ?? allowedText(String(raw.prefix(CompanionSnapshotCodec.maximumTextLength)))
    }

    private static func passesCodecTextRules(_ text: String) -> Bool {
        let probeAccount = CompanionAccount(
            id: "probe",
            name: text,
            poolLabel: nil,
            slotTag: nil,
            planTitle: nil,
            planLevel: nil,
            isStarred: false,
            status: .normal,
            windows: []
        )
        let probe = CompanionSnapshot(
            generatedAt: Date(timeIntervalSince1970: 0),
            timeZoneIdentifier: fallbackTimeZoneIdentifier,
            quotaUpdatedAt: nil,
            usageUpdatedAt: nil,
            rings: [],
            overallAlertLevel: .none,
            groups: [CompanionAccountGroup(group: .other, accounts: [probeAccount])],
            usage: []
        )
        return (try? CompanionSnapshotCodec.validate(probe)) != nil
    }

    private static func opaqueAccountID(_ accountID: String) -> String {
        SHA256.hash(data: Data(accountID.utf8))
            .prefix(8)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func finite(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return value
    }

    private static func wholeSeconds(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    private static func wholeMinutes(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded() * 60)
    }
}

extension CompanionAlertLevel {
    public init(_ level: MenuBarAlertLevel) {
        switch level {
        case .none: self = .none
        case .amber: self = .amber
        case .red: self = .red
        }
    }
}

extension CompanionProviderGroup {
    init(_ group: VisualProviderGroup) {
        switch group {
        case .codex: self = .codex
        case .claude: self = .claude
        case .antigravity: self = .antigravity
        case .other: self = .other
        }
    }
}

extension CompanionPlanLevel {
    init(_ level: PlanBadgeLevel) {
        switch level {
        case .entry: self = .entry
        case .middle: self = .middle
        case .top: self = .top
        }
    }
}

extension CompanionUsageRange {
    init(_ range: UsageRange) {
        switch range {
        case .today: self = .today
        case .sevenDays: self = .sevenDays
        case .thirtyDays: self = .thirtyDays
        case .all: self = .all
        }
    }
}

extension CompanionWindowKind {
    init(_ window: QuotaWindow) {
        switch window.kind {
        case .fiveHour:
            self = .fiveHour
        case .weekly:
            self = .weekly
        case .monthly:
            self = .monthly
        case .daily:
            self = .daily
        case .modelScoped, .custom, .balance:
            if window.fallbackKind == nil {
                let normalized = window.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let zhDaily = CoreL10n.string("window.kind.daily", locale: Locale(identifier: "zh-Hans"))
                if normalized == "day" || normalized == "daily" || normalized == "1d" || normalized == "24h" || normalized == zhDaily {
                    self = .daily
                    return
                }
            }
            self = .other
        }
    }
}
