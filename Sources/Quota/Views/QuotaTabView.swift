import QuotaCore
import QuotaDesign
import QuotaShared
import SwiftUI

struct QuotaTabView: View {
    let store: AppStore

    private struct QuotaSourceFailure: Identifiable {
        let title: String
        let error: SourceError

        var id: String { title }
    }

    @ViewBuilder
    var body: some View {
        if store.isPanelVisible {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let now = context.date
                content(now: now)
                    .onChange(of: now) { _, newDate in
                        store.checkExpiredResetWindows(now: newDate)
                    }
            }
        } else {
            content(now: Date())
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let availability = store.snapshot.sourceAvailability
        let ocxState = availability.isQuotaActive(.ocx) ? store.snapshot.ocxAccounts : SourceFetchState()
        let agyState = availability.isQuotaActive(.agy) ? store.snapshot.agyAccounts : SourceFetchState()
        let mergedAgyState = store.snapshot.mergedAgyAccounts
        let hasVisibleAccounts = store.snapshot.allQuotaAccounts.contains(where: \.showsQuotaCard)

        VStack(alignment: .leading, spacing: PanelMetrics.groupSpacing) {
            sourceBanners(ocxState: ocxState, agyState: agyState, now: now)

            if hasVisibleAccounts {
                let readings = store.menuBarContent().providerReadings
                if !readings.isEmpty {
                    PanelDials(readings: readings, direction: store.preferences.displayDirection)
                }
                providerGroups(ocxState: ocxState, agyState: agyState, now: now)
            } else {
                emptyOrLoadingCard(ocxState: ocxState, agyState: mergedAgyState)
            }
        }
    }

    private var sortedAgyExtraAccounts: [(key: String, value: SourceFetchState<[QuotaAccount]>)] {
        guard store.snapshot.sourceAvailability.isQuotaActive(.agy) else { return [] }
        return store.snapshot.agyExtraAccounts.sorted { $0.key < $1.key }
    }

    @ViewBuilder
    private func sourceBanners(
        ocxState: SourceFetchState<[QuotaAccount]>,
        agyState: SourceFetchState<[QuotaAccount]>,
        now: Date
    ) -> some View {
        if let err = ocxState.lastError,
           let fetchedAt = ocxState.fetchedAt,
           ocxState.value != nil,
           ocxState.isPastStaleLimit(now: now) {
            let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: now, locale: store.locale)
            SourceInlineBanner(
                message: QuotaL10n.format("quota.banner.source_error_age", locale: store.locale, "ocx", err.displayShortDescription(locale: store.locale), age),
                isWarning: true,
                reduceTransparency: store.reduceTransparency,
                onRetry: { store.retrySource(.ocxAccounts) }
            )
        } else if case .stale = ocxState.freshness(now: now), let fetchedAt = ocxState.fetchedAt {
            let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: now, locale: store.locale)
            SourceInlineBanner(
                message: QuotaL10n.format("quota.banner.source_age", locale: store.locale, "ocx", age),
                isWarning: false,
                reduceTransparency: store.reduceTransparency,
                onRetry: { store.retrySource(.ocxAccounts) }
            )
        }

        if let agyStateError = agyState.lastError,
           let fetchedAt = agyState.fetchedAt,
           agyState.value != nil,
           agyState.isPastStaleLimit(now: now) {
            let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: now, locale: store.locale)
            SourceInlineBanner(
                message: QuotaL10n.format("quota.banner.source_error_age", locale: store.locale, "Antigravity", agyStateError.displayShortDescription(locale: store.locale), age),
                isWarning: true,
                reduceTransparency: store.reduceTransparency,
                onRetry: { store.retrySource(.agyAccounts) }
            )
        } else if case .stale = agyState.freshness(now: now), let fetchedAt = agyState.fetchedAt {
            let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: now, locale: store.locale)
            SourceInlineBanner(
                message: QuotaL10n.format("quota.banner.source_age", locale: store.locale, "Antigravity", age),
                isWarning: false,
                reduceTransparency: store.reduceTransparency,
                onRetry: { store.retrySource(.agyAccounts) }
            )
        }

        ForEach(sortedAgyExtraAccounts, id: \.key) { entry in
            if let error = entry.value.lastError,
               let fetchedAt = entry.value.fetchedAt,
               entry.value.value != nil,
               entry.value.isPastStaleLimit(now: now) {
                let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: now, locale: store.locale)
                SourceInlineBanner(
                    message: QuotaL10n.format(
                        "quota.banner.source_error_age",
                        locale: store.locale,
                        AgyExtraAccount.label(forName: entry.key),
                        error.displayShortDescription(locale: store.locale),
                        age
                    ),
                    isWarning: true,
                    reduceTransparency: store.reduceTransparency,
                    onRetry: { store.retrySource(.agyAccounts) }
                )
            }
        }
    }

    @ViewBuilder
    private func emptyOrLoadingCard(
        ocxState: SourceFetchState<[QuotaAccount]>,
        agyState: SourceFetchState<[QuotaAccount]>
    ) -> some View {
        let hasActiveQuota = store.hasAnyActiveQuotaSource()
        TonalCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                if !hasActiveQuota {
                    HStack(spacing: 6) {
                        Image(systemName: "tray")
                            .foregroundStyle(.secondary)
                        Text("quota.empty.no_sources", bundle: .module)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        store.openDetailWindow(selecting: .settings)
                    } label: {
                        Text("quota.empty.open_settings", bundle: .module)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                } else if ocxState.isRefreshing || agyState.isRefreshing {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("quota.empty.loading", bundle: .module)
                            .font(.system(size: 13, weight: .medium))
                    }
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "tray")
                            .foregroundStyle(.secondary)
                        Text("quota.empty.no_data", bundle: .module)
                            .font(.system(size: 13, weight: .medium))
                    }

                    if store.snapshot.sourceAvailability.isQuotaActive(.ocx), let ocxErr = ocxState.lastError {
                        Text(verbatim: QuotaL10n.format("quota.empty.source_error", locale: store.locale, "ocx", ocxErr.displayShortDescription(locale: store.locale)))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    if store.snapshot.sourceAvailability.isQuotaActive(.agy), let agyErr = agyState.lastError {
                        Text(verbatim: QuotaL10n.format("quota.empty.source_error", locale: store.locale, "Antigravity", agyErr.displayShortDescription(locale: store.locale)))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(sortedAgyExtraAccounts, id: \.key) { entry in
                        if let error = entry.value.lastError {
                            Text(verbatim: QuotaL10n.format("quota.empty.source_error", locale: store.locale, AgyExtraAccount.label(forName: entry.key), error.displayShortDescription(locale: store.locale)))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            store.refreshNow(deepProbe: false)
                        } label: {
                            Text("common.retry", bundle: .module)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)

                        if isBinaryMissing(ocxState.lastError) || isBinaryMissing(agyState.lastError) {
                            Button {
                                store.openDetailWindow(selecting: .settings)
                            } label: {
                                Text("quota.empty.set_path", bundle: .module)
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func isBinaryMissing(_ error: SourceError?) -> Bool {
        if case .binaryNotFound = error { return true }
        return false
    }

    @ViewBuilder
    private func providerGroups(
        ocxState: SourceFetchState<[QuotaAccount]>,
        agyState: SourceFetchState<[QuotaAccount]>,
        now: Date
    ) -> some View {
        let sortedGroups = VisualProviderGroup.allCases.sorted()
        let firstDirectionGroup = sortedGroups.first { group in
            guard group != .other else { return false }
            return !store.accounts(for: group).isEmpty
                || !sourceFailures(for: group, ocxState: ocxState, agyState: agyState).isEmpty
        }

        ForEach(sortedGroups, id: \.self) { group in
            let groupAccounts = store.accounts(for: group)
            if group == .other {
                let sections = QuotaService.sections(for: groupAccounts, service: \.quotaProvider.quotaService)
                ForEach(sections, id: \.service) { section in
                    if section.service == .other {
                        otherGroupSection(accounts: section.accounts, now: now)
                    } else {
                        standardGroupSection(
                            group: group,
                            service: section.service,
                            accounts: section.accounts,
                            sourceFailures: [],
                            showDirectionIndicator: firstDirectionGroup == nil && section.service == sections.first?.service,
                            now: now
                        )
                    }
                }
            } else {
                standardGroupSection(
                    group: group,
                    accounts: groupAccounts,
                    sourceFailures: sourceFailures(for: group, ocxState: ocxState, agyState: agyState),
                    showDirectionIndicator: group == firstDirectionGroup,
                    now: now
                )
            }
        }
    }

    private func sourceFailures(
        for group: VisualProviderGroup,
        ocxState: SourceFetchState<[QuotaAccount]>,
        agyState: SourceFetchState<[QuotaAccount]>
    ) -> [QuotaSourceFailure] {
        let groupTitle = group.displayTitle(locale: store.locale)
        guard group == .antigravity else {
            guard store.snapshot.sourceAvailability.isQuotaActive(.ocx) else { return [] }
            return Self.failureWithoutAccounts(title: groupTitle, state: ocxState)
        }
        guard store.snapshot.sourceAvailability.isQuotaActive(.agy) else { return [] }
        let extraAccountFailures = sortedAgyExtraAccounts.flatMap { entry in
            Self.failureWithoutAccounts(title: AgyExtraAccount.label(forName: entry.key), state: entry.value)
        }
        return Self.failureWithoutAccounts(title: groupTitle, state: agyState) + extraAccountFailures
    }

    private static func failureWithoutAccounts(title: String, state: SourceFetchState<[QuotaAccount]>) -> [QuotaSourceFailure] {
        guard state.value == nil, let error = state.lastError else { return [] }
        return [QuotaSourceFailure(title: title, error: error)]
    }

    @ViewBuilder
    private func standardGroupSection(
        group: VisualProviderGroup,
        service: QuotaService? = nil,
        accounts: [QuotaAccount],
        sourceFailures: [QuotaSourceFailure],
        showDirectionIndicator: Bool,
        now: Date
    ) -> some View {
        let showsEveryAccount = group == .codex || service != nil
        let active = showsEveryAccount ? accounts : accounts.filter(\.isActive)
        let backups = showsEveryAccount ? [] : accounts.filter { !$0.isActive }
        let isBackupExpanded = store.expandedBackupGroups.contains(group.rawValue)
        let hasAbnormalBackup = backups.contains(where: \.isAbnormal)

        if !accounts.isEmpty || !sourceFailures.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if let service {
                        QuotaServiceMark(service)
                    } else if let logo = group.logo {
                        SourceLogoView(logo: logo, size: 16)
                    }
                    Text(verbatim: service?.displayName(locale: store.locale) ?? group.displayTitle(locale: store.locale))
                        .font(.system(size: 13, weight: .semibold))

                    if showDirectionIndicator {
                        Text(verbatim: store.preferences.displayDirection.displayTitle(locale: store.locale))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                    }

                    Spacer()

                    if !backups.isEmpty {
                        Button {
                            withAnimation(store.reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 1)) {
                                store.toggleBackupGroup(group.rawValue)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if hasAbnormalBackup {
                                    Circle()
                                        .fill(.orange)
                                        .frame(width: 5, height: 5)
                                }
                                Text(QuotaL10n.resource("quota.group.backup_count", defaultValue: "Backup \(Int64(backups.count))"))
                                    .font(.system(size: 11, weight: .medium))
                                Image(systemName: isBackupExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                            .foregroundStyle(.secondary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)

                ForEach(sourceFailures) { failure in
                    SourceInlineBanner(
                        message: "\(failure.title) \(failure.error.displayShortDescription(locale: store.locale))",
                        isWarning: true,
                        reduceTransparency: store.reduceTransparency,
                        onRetry: {
                            store.retrySource(group == .antigravity ? .agyAccounts : .ocxAccounts)
                        }
                    )
                }

                if !accounts.isEmpty {
                    TonalCard(
                        reduceTransparency: store.reduceTransparency,
                        padding: EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
                    ) {
                        VStack(alignment: .leading, spacing: 8) {
                            if active.isEmpty && !backups.isEmpty && !isBackupExpanded {
                                Text("quota.group.no_active_accounts", bundle: .module)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }

                            ForEach(Array(active.enumerated()), id: \.element.id) { index, account in
                                if index > 0 {
                                    HairlineDivider()
                                }
                                StandardAccountRowView(
                                    account: account, store: store, now: now,
                                    singleServiceAccount: service != nil && accounts.count == 1
                                )
                            }

                            if isBackupExpanded {
                                ForEach(Array(backups.enumerated()), id: \.element.id) { index, account in
                                    if !active.isEmpty || index > 0 {
                                        HairlineDivider()
                                    }
                                    StandardAccountRowView(account: account, store: store, now: now)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func otherGroupSection(accounts: [QuotaAccount], now: Date) -> some View {
        if !accounts.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(verbatim: VisualProviderGroup.other.displayTitle(locale: store.locale))
                        .font(.system(size: 13, weight: .semibold))

                    Spacer()

                    Button {
                        withAnimation(store.reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 1)) {
                            store.toggleOtherGroup()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if store.isOtherGroupExpanded {
                                Text("common.collapse", bundle: .module)
                                    .font(.system(size: 11, weight: .medium))
                            } else {
                                Text(QuotaL10n.resource("quota.other.expand_count", defaultValue: "Show \(Int64(accounts.count))"))
                                    .font(.system(size: 11, weight: .medium))
                            }
                            Image(systemName: store.isOtherGroupExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 2)

                if store.isOtherGroupExpanded {
                    TonalCard(
                        reduceTransparency: store.reduceTransparency,
                        padding: EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
                    ) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                                if index > 0 {
                                    HairlineDivider()
                                }
                                CompactOtherAccountRowView(account: account, store: store, now: now)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct StandardAccountRowView: View {
    let account: QuotaAccount
    let store: AppStore
    let now: Date
    var singleServiceAccount = false

    var body: some View {
        let direction = store.preferences.displayDirection
        let isPinned = store.isPinned(account)
        let planLine = store.planCapacityLine(for: account)

        let compact = singleServiceAccount && !isPinned && !account.isAbnormal
            && account.displayNameKind != .explicit && account.disambiguator == nil
            && account.slotTag == nil && account.slotKind == nil && planLine == nil
        let windows = account.quotaProvider.visualGroup == .other
            ? account.primaryWindows + account.secondaryWindows : account.primaryWindows

        VStack(alignment: .leading, spacing: 4) {
            if !compact {
                HStack(spacing: 5) {
                    if isPinned {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                            .accessibilityLabel(Text("accessibility.starred", bundle: .module))
                    }

                    Text(verbatim: QuotaL10n.sanitizeDisplay(account.localizedDisplayName(locale: store.locale), locale: store.locale))
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)

                    if let badge = PlanBadge(account: account) {
                        PlanBadgeView(
                            badge: badge,
                            reduceTransparency: store.reduceTransparency,
                            differentiateWithoutColor: store.differentiateWithoutColor,
                            increaseContrast: store.increaseContrast
                        )
                    }

                    if let disambig = account.localizedDisambiguator(locale: store.locale), !disambig.isEmpty {
                        Text(verbatim: "· \(QuotaL10n.localizeSanitized(disambig, locale: store.locale))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }

                    if let slotTag = account.localizedSlotTag(locale: store.locale), !slotTag.isEmpty {
                        Text(verbatim: slotTag)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                    }

                    Spacer(minLength: 4)

                    if account.needsReauth {
                        statusTag(QuotaL10n.resource("quota.status.signed_out"), color: .red)
                    } else if account.isPaused {
                        statusTag(QuotaL10n.resource("quota.status.paused"), color: .orange)
                    } else if account.health.isAbnormal || (account.quotaUnavailable && !windows.isEmpty) {
                        statusTag(QuotaL10n.resource("quota.status.issue"), color: .orange)
                    }
                }
            }

            if windows.isEmpty {
                if account.quotaUnavailable {
                    Text("quota.account.no_quota", bundle: .module)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: "—")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(windows) { window in
                    QuotaWindowRowView(
                        account: account,
                        window: window,
                        planLine: planLine,
                        direction: direction,
                        reduceTransparency: store.reduceTransparency,
                        differentiateWithoutColor: store.differentiateWithoutColor,
                        now: now
                    )
                }
            }

            if account.quotaProvider.visualGroup != .other && !account.secondaryWindows.isEmpty {
                HStack(spacing: 6) {
                    ForEach(account.secondaryWindows) { window in
                        secondaryWindowCapsule(window: window, direction: direction, now: now)
                    }
                }
                .padding(.top, 1)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            AccountContextMenuContent(account: account, store: store)
        }
    }

    private func statusTag(_ title: LocalizedStringResource, color: Color) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule(style: .continuous).fill(color.opacity(0.14)))
    }

    private func secondaryWindowCapsule(
        window: QuotaWindow,
        direction: QuotaDisplayDirection,
        now: Date
    ) -> some View {
        let locale = store.locale
        let valueText: String
        switch window.metric {
        case .utilization:
            valueText = MetricFormatters.formatPercent(window.metric.displayFraction(for: direction))
        case .balance(let displayAmount, _, _, _, _):
            valueText = QuotaL10n.sanitizeDisplay(displayAmount, locale: locale)
        case .unlimited:
            valueText = QuotaL10n.string("quota.window.unlimited_short", locale: locale)
        case .disabled:
            valueText = QuotaL10n.string("quota.window.locked", locale: locale)
        case .unavailable:
            valueText = "—"
        }

        let windowLabel = window.localizedLabel(locale: locale)
        var tooltipLines: [String] = ["\(windowLabel) \(valueText)"]
        if window.isDisplayOnly { tooltipLines.append(CompanionWindowValue.referenceText(locale: locale)) }
        if let share = window.weeklyAllowanceFraction {
            tooltipLines.append(QuotaL10n.format("quota.window.weekly_share", locale: locale, MetricFormatters.formatPercent(share)))
        }
        if let resetAt = window.resetAt {
            tooltipLines.append(QuotaL10n.format("quota.window.resets", locale: locale, MetricFormatters.formatCountdown(until: resetAt, now: now, locale: locale)))
        }

        return HStack(spacing: 4) {
            Text(verbatim: windowLabel)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Text(verbatim: valueText)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
        .opacity(window.isDisplayOnly ? 0.76 : 1)
        .hoverCard(tooltipLines.joined(separator: "\n"))
    }
}

private struct CompactOtherAccountRowView: View {
    let account: QuotaAccount
    let store: AppStore
    let now: Date

    var body: some View {
        let direction = store.preferences.displayDirection
        let isPinned = store.isPinned(account)
        let isExpanded = store.expandedOtherAccountIDs.contains(account.id)
        let isExpandable = !account.secondaryWindows.isEmpty || account.primaryWindows.count > 1
        let titleText = resolvedOtherTitle(for: account)
        let planLine = store.planCapacityLine(for: account)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if isPinned {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }

                Text(titleText)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)

                if let badge = PlanBadge(account: account) {
                    PlanBadgeView(
                        badge: badge,
                        reduceTransparency: store.reduceTransparency,
                        differentiateWithoutColor: store.differentiateWithoutColor,
                        increaseContrast: store.increaseContrast
                    )
                }

                if account.isAbnormal {
                    StatusAlertSymbol(
                        alertLevel: MenuBarAlertLevel(remainingFraction: account.bottleneckRemainingFraction),
                        isAbnormal: true,
                        differentiateWithoutColor: true
                    )
                }

                Spacer(minLength: 4)

                compactSummaryContent(direction: direction)

                if isExpandable {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
            .hoverCard(otherRowTooltip(planLine: planLine, now: now))
            .onTapGesture {
                guard isExpandable else { return }
                withAnimation(store.reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 1)) {
                    store.toggleOtherAccountExpanded(account.id)
                }
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(account.primaryWindows) { window in
                        QuotaWindowRowView(
                            account: account,
                            window: window,
                            planLine: planLine,
                            direction: direction,
                            reduceTransparency: store.reduceTransparency,
                            differentiateWithoutColor: store.differentiateWithoutColor,
                            now: now
                        )
                    }
                    ForEach(account.secondaryWindows) { window in
                        QuotaWindowRowView(
                            account: account,
                            window: window,
                            planLine: planLine,
                            direction: direction,
                            reduceTransparency: store.reduceTransparency,
                            differentiateWithoutColor: store.differentiateWithoutColor,
                            now: now
                        )
                    }
                    if let upstream = account.upstreamUpdatedAt {
                        let age = MetricFormatters.formatRelativeAge(since: upstream, now: now, locale: store.locale)
                        Text(QuotaL10n.resource("quota.other.upstream_cached", defaultValue: "Upstream cached \(age)"))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.leading, 12)
                .padding(.top, 2)
            }
        }
        .contextMenu {
            AccountContextMenuContent(account: account, store: store)
        }
    }

    private func resolvedOtherTitle(for account: QuotaAccount) -> String {
        let vendor = QuotaL10n.sanitizeDisplay(account.provider.vendorDisplayName(locale: store.locale), locale: store.locale)
        let safeDisplay = QuotaL10n.sanitizeDisplay(account.localizedDisplayName(locale: store.locale), locale: store.locale)
        if safeDisplay.localizedCaseInsensitiveContains(vendor) {
            return safeDisplay
        }
        if safeDisplay.lowercased().hasPrefix("account") {
            return vendor
        }
        return "\(vendor) · \(safeDisplay)"
    }

    private func otherRowTooltip(planLine: String?, now: Date) -> String {
        let locale = store.locale
        var lines: [String] = []
        let safeDisplay = QuotaL10n.sanitizeDisplay(account.localizedDisplayName(locale: locale), locale: locale)
        if safeDisplay != resolvedOtherTitle(for: account) {
            let vendor = QuotaL10n.sanitizeDisplay(account.provider.vendorDisplayName(locale: locale), locale: locale)
            lines.append("\(vendor) (\(safeDisplay))")
        }
        if let planLine {
            lines.append(planLine)
        }
        if let upstream = account.upstreamUpdatedAt {
            let age = MetricFormatters.formatRelativeAge(since: upstream, now: now, locale: locale)
            lines.append(QuotaL10n.format("quota.window.upstream_updated", locale: locale, age))
        }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder
    private func compactSummaryContent(direction: QuotaDisplayDirection) -> some View {
        let locale = store.locale
        if let first = account.primaryWindows.first {
            switch first.metric {
            case .balance(let displayAmount, _, _, _, _):
                let cleanAmount = QuotaL10n.sanitizeDisplay(displayAmount, locale: locale)
                Text(QuotaL10n.resource("quota.window.balance", defaultValue: "Balance \(cleanAmount)"))
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            case .unlimited:
                Text("quota.window.unlimited", bundle: .module)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            case .disabled:
                Text("quota.window.locked", bundle: .module)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            case .unavailable:
                Text("quota.window.unavailable", bundle: .module)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            case .utilization:
                if account.primaryWindows.count == 1 {
                    let alertLevel = account.alertLevel(for: first)
                    HStack(spacing: 6) {
                        Text(verbatim: first.localizedLabel(locale: locale))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        QuotaProgressBar(
                            metric: first.metric,
                            alertLevel: alertLevel,
                            direction: direction,
                            autoSwitchUsedThreshold: account.autoSwitchUsedThreshold,
                            reduceTransparency: store.reduceTransparency
                        )
                        .frame(width: 62)

                        StatusAlertSymbol(
                            alertLevel: alertLevel,
                            isAbnormal: account.isAbnormal,
                            differentiateWithoutColor: store.differentiateWithoutColor
                        )

                        Text(verbatim: MetricFormatters.formatPercent(first.metric.displayFraction(for: direction)))
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()

                        if let resetAt = first.resetAt {
                            Text(verbatim: MetricFormatters.formatCountdown(until: resetAt, now: now, locale: locale))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } else {
                    HStack(spacing: 4) {
                        let summary = account.primaryWindows.prefix(2).map { window in
                            let pct = MetricFormatters.formatPercent(window.metric.displayFraction(for: direction))
                            return "\(window.localizedLabel(locale: locale)) \(pct)"
                        }.joined(separator: " · ")

                        Text(verbatim: summary)
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)

                        if let nearestReset = account.primaryWindows.compactMap(\.resetAt).min() {
                            Text(verbatim: MetricFormatters.formatCountdown(until: nearestReset, now: now, locale: locale))
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .monospacedDigit()
                        }
                    }
                }
            }
        } else {
            Text(verbatim: "—")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }
}

private struct QuotaWindowRowView: View {
    let account: QuotaAccount
    let window: QuotaWindow
    let planLine: String?
    let direction: QuotaDisplayDirection
    let reduceTransparency: Bool
    let differentiateWithoutColor: Bool
    let now: Date

    @Environment(\.locale) private var locale

    var body: some View {
        let windowLabel = window.localizedLabel(locale: locale)
        let isShortLabel = window.kind == .fiveHour
            || window.kind == .weekly
            || window.kind == .monthly
            || window.kind == .daily
            || windowLabel.count <= 3
        let isChinese = AppLocalization.resolvedLanguageCode(for: locale) == "zh-Hans"
        let shortLabelWidth: CGFloat = isChinese ? 22 : 38

        Group {
            if let value = window.metric.standaloneValue {
                HStack(spacing: PanelMetrics.labelBarSpacing) {
                    Text(verbatim: windowLabel)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text(verbatim: value.displayText(locale: locale, label: window.label))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                    if let reset = window.resetAt {
                        Text(verbatim: window.isExpiry
                            ? CompanionWindowValue.expiryText(reset, now: now, locale: locale)
                            : MetricFormatters.formatCountdown(until: reset, now: now, locale: locale))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            } else if isShortLabel {
                HStack(spacing: PanelMetrics.labelBarSpacing) {
                    Text(verbatim: windowLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(width: shortLabelWidth, alignment: .leading)

                    metricContent
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: windowLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: PanelMetrics.labelBarSpacing) {
                        metricContent
                    }
                }
            }
        }
        .hoverCard(tooltipText)
    }

    @ViewBuilder
    private var metricContent: some View {
        switch window.metric {
        case .utilization:
            let alertLevel = account.alertLevel(for: window)
            QuotaProgressBar(
                metric: window.metric,
                alertLevel: alertLevel,
                direction: direction,
                autoSwitchUsedThreshold: account.autoSwitchUsedThreshold,
                reduceTransparency: reduceTransparency,
                brand: account.quotaProvider.quotaService?.color
                    ?? CompanionSnapshotProjector.ringGroups.first { $0.group == account.quotaProvider.visualGroup }?.family.color
                    ?? .accentColor
            )

            StatusAlertSymbol(
                alertLevel: alertLevel,
                isAbnormal: account.isAbnormal,
                differentiateWithoutColor: differentiateWithoutColor
            )

            Text(verbatim: MetricFormatters.formatPercent(window.metric.displayFraction(for: direction)))
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .frame(minWidth: 36, alignment: .trailing)

            if window.resetAt != nil || account.quotaProvider.visualGroup != .other {
                let countdown = MetricFormatters.formatCountdown(until: window.resetAt, now: now, locale: locale)
                let expiry = window.resetAt.map { CompanionWindowValue.expiryText($0, now: now, locale: locale) }
                Text(verbatim: window.isExpiry ? (expiry ?? countdown) : countdown)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minWidth: 44, alignment: .trailing)
            }

        case .disabled:
            Text("quota.window.locked", bundle: .module)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.08)))

            Spacer()

            if let resetAt = window.resetAt {
                Text(verbatim: MetricFormatters.formatCountdown(until: resetAt, now: now, locale: locale))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

        case .balance(let displayAmount, _, _, _, _):
            let cleanAmount = QuotaL10n.sanitizeDisplay(displayAmount, locale: locale)
            Spacer()
            Text(QuotaL10n.resource("quota.window.balance", defaultValue: "Balance \(cleanAmount)"))
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)

        case .unlimited:
            Spacer()
            Text("quota.window.unlimited", bundle: .module)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

        case .unavailable:
            Spacer()
            Text("quota.window.unavailable", bundle: .module)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var tooltipText: String {
        var lines: [String] = []
        let windowLabel = window.localizedLabel(locale: locale)
        switch window.metric {
        case .utilization:
            if let rawUsed = window.metric.rawUsedFraction {
                let rawPct = MetricFormatters.formatPercent(rawUsed)
                switch direction {
                case .remaining:
                    let remPct = MetricFormatters.formatPercent(window.metric.remainingFraction)
                    if rawUsed > 1.0 {
                        lines.append(QuotaL10n.format("quota.window.tooltip.remaining_raw", locale: locale, windowLabel, remPct, rawPct))
                    } else {
                        lines.append(QuotaL10n.format("quota.window.tooltip.remaining", locale: locale, windowLabel, remPct))
                    }
                case .used:
                    if rawUsed > 1.0 {
                        lines.append(QuotaL10n.format("quota.window.tooltip.used_over", locale: locale, windowLabel, rawPct))
                    } else {
                        lines.append(QuotaL10n.format("quota.window.tooltip.used", locale: locale, windowLabel, rawPct))
                    }
                }
            }
        case .disabled:
            lines.append(QuotaL10n.string("quota.window.tooltip.disabled", locale: locale))
            if account.source == .agy,
               window.kind == .fiveHour,
               let weekly = (account.primaryWindows + account.secondaryWindows).first(where: { $0.kind == .weekly }),
               let weeklyRemaining = account.activeRemainingFraction(for: weekly),
               weeklyRemaining <= PanelMetrics.thresholdEpsilon {
                lines.append(QuotaL10n.string("quota.window.tooltip.weekly_exhausted", locale: locale))
            }
        case .balance(let displayAmount, _, _, _, _):
            let cleanAmount = QuotaL10n.sanitizeDisplay(displayAmount, locale: locale)
            let value = window.metric.standaloneValue?.displayText(locale: locale, label: window.label) ?? cleanAmount
            lines.append("\(windowLabel) · \(value)")
        case .unlimited:
            lines.append(QuotaL10n.string("quota.window.unlimited", locale: locale))
        case .unavailable:
            lines.append(QuotaL10n.string("quota.window.tooltip.unavailable", locale: locale))
        }

        if window.isDisplayOnly {
            lines.append(CompanionWindowValue.referenceText(locale: locale))
        }
        if let planLine {
            lines.append(planLine)
        }

        if let threshold = account.autoSwitchUsedThreshold {
            switch direction {
            case .remaining:
                let remThreshold = MetricFormatters.formatPercent(1.0 - threshold)
                lines.append(QuotaL10n.format("quota.window.tooltip.autoswitch_remaining", locale: locale, remThreshold))
            case .used:
                let usedThreshold = MetricFormatters.formatPercent(threshold)
                lines.append(QuotaL10n.format("quota.window.tooltip.autoswitch_used", locale: locale, usedThreshold))
            }
        }

        if let resetAt = window.resetAt {
            if window.isExpiry {
                lines.append(CompanionWindowValue.expiryText(resetAt, now: now, locale: locale))
            } else {
                lines.append(QuotaL10n.format("quota.window.tooltip.reset_at", locale: locale, DateParsingHelper.formatShortDate(resetAt, locale: locale)))
            }
        }

        if let upstream = account.upstreamUpdatedAt {
            let age = MetricFormatters.formatRelativeAge(since: upstream, now: now, locale: locale)
            lines.append(QuotaL10n.format("quota.window.upstream_updated", locale: locale, age))
        }

        return lines.joined(separator: "\n")
    }
}

private struct AccountContextMenuContent: View {
    let account: QuotaAccount
    let store: AppStore

    var body: some View {
        if !account.isBalanceOrUnlimitedOrDisabledOnly {
            if store.isPinned(account) {
                Button {
                    store.togglePin(accountID: account.id)
                } label: {
                    Text("quota.context.remove_from_menu_bar", bundle: .module)
                }
            } else {
                Button {
                    store.togglePin(accountID: account.id)
                } label: {
                    Text("quota.context.add_to_menu_bar", bundle: .module)
                }
            }
        }
    }
}
