import QuotaCore
import SwiftUI

struct DetailCursorView: View {
    let store: AppStore
    @Environment(\.locale) private var locale

    var body: some View {
        let state = store.snapshot.cursorHistory
        let cursorQuotaAccounts = (store.snapshot.ocxAccounts.value ?? []).filter { $0.provider == .cursor }

        UsageReportTemplateView(
            store: store,
            title: QuotaL10n.resource("sidebar.cursor"),
            sourceFilter: .ocx,
            range: Binding(
                get: { store.detailCursorRange },
                set: { store.detailCursorRange = $0 }
            ),
            isNoTokenSource: true,
            refreshHelp: QuotaL10n.string("detail.cursor.refresh_help", table: "Detail", locale: locale),
            onRefresh: {
                store.retrySource(.cursorHistory)
            }
        ) {
            if let err = state.lastError, state.value != nil {
                DetailNoticeBanner(
                    message: QuotaL10n.format("detail.cursor.notice.reload_failed_cached", table: "Detail", locale: locale, err.displayShortDescription(locale: locale)),
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    reduceTransparency: store.reduceTransparency,
                    actionTitle: QuotaL10n.resource("detail.common.retry", table: "Detail")
                ) {
                    store.retrySource(.cursorHistory)
                }
            }
        } belowTemplate: { _ in
            if let cursor = state.value {
                HStack(spacing: 12) {
                    DetailStatCard(
                        title: QuotaL10n.string("detail.cursor.card.composer_records", table: "Detail", locale: locale),
                        value: MetricFormatters.formatTokensExact(Int64(cursor.composerRecordCount)),
                        reduceTransparency: store.reduceTransparency
                    )
                    DetailStatCard(
                        title: QuotaL10n.string("detail.cursor.card.ai_tracking", table: "Detail", locale: locale),
                        value: MetricFormatters.formatTokensExact(Int64(cursor.trackingRowCount)),
                        reduceTransparency: store.reduceTransparency
                    )
                }
            } else {
                DetailSourcePlaceholder(
                    isRefreshing: state.isRefreshing,
                    error: state.lastError,
                    emptyMessage: QuotaL10n.string("detail.cursor.empty", table: "Detail", locale: locale),
                    reduceTransparency: store.reduceTransparency
                ) {
                    store.retrySource(.cursorHistory)
                }
            }

            if !cursorQuotaAccounts.isEmpty {
                let direction = store.preferences.displayDirection
                DetailCard(reduceTransparency: store.reduceTransparency) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Text("detail.cursor.monthly_quota", tableName: "Detail", bundle: .module)
                                .font(.system(size: 14, weight: .semibold))
                            Text(direction.localizedTitle)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(Color.primary.opacity(0.06))
                                )
                        }

                        ForEach(cursorQuotaAccounts) { account in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Text(verbatim: QuotaL10n.sanitizeDisplay(account.localizedDisplayName(locale: locale), locale: locale))
                                        .font(.system(size: 13, weight: .medium))
                                    if let badge = PlanBadge(account: account) {
                                        PlanBadgeView(
                                            badge: badge,
                                            reduceTransparency: store.reduceTransparency,
                                            differentiateWithoutColor: store.differentiateWithoutColor,
                                            increaseContrast: store.increaseContrast
                                        )
                                    }
                                    Spacer()
                                    if let upstream = account.upstreamUpdatedAt {
                                        let age = MetricFormatters.formatRelativeAge(since: upstream, locale: locale)
                                        Text(QuotaL10n.resource("detail.cursor.upstream_updated_age", defaultValue: "Upstream updated \(age)", table: "Detail"))
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                    }
                                }

                                ForEach(account.primaryWindows + account.secondaryWindows) { window in
                                    cursorWindowRow(account: account, window: window, direction: direction)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func cursorWindowRow(
        account: QuotaAccount,
        window: QuotaWindow,
        direction: QuotaDisplayDirection
    ) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: window.localizedLabel(locale: locale))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 96, alignment: .leading)

            switch window.metric {
            case .utilization:
                QuotaProgressBar(
                    metric: window.metric,
                    direction: direction,
                    autoSwitchUsedThreshold: account.autoSwitchUsedThreshold,
                    reduceTransparency: store.reduceTransparency,
                    differentiateWithoutColor: store.differentiateWithoutColor
                )

                StatusAlertSymbol(
                    remainingFraction: window.metric.remainingFraction,
                    isAbnormal: account.isAbnormal,
                    differentiateWithoutColor: store.differentiateWithoutColor
                )

                Text(verbatim: MetricFormatters.formatPercent(window.metric.displayFraction(for: direction)))
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)

                Text(verbatim: MetricFormatters.formatCountdown(until: window.resetAt, locale: locale))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(minWidth: 60, alignment: .trailing)

            case .disabled:
                Text("quota.window.locked", bundle: .module)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.08)))

                Spacer()

                if let resetAt = window.resetAt {
                    Text(verbatim: MetricFormatters.formatCountdown(until: resetAt, locale: locale))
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
        .hoverCard(cursorWindowTooltip(account: account, window: window, direction: direction))
    }

    private func cursorWindowTooltip(
        account: QuotaAccount,
        window: QuotaWindow,
        direction: QuotaDisplayDirection
    ) -> String {
        var lines: [String] = []
        let windowLabel = window.localizedLabel(locale: locale)
        switch window.metric {
        case .utilization:
            if let rawUsed = window.metric.rawUsedFraction {
                let rawPct = MetricFormatters.formatPercent(rawUsed)
                switch direction {
                case .remaining:
                    let remPct = MetricFormatters.formatPercent(window.metric.remainingFraction)
                    lines.append(rawUsed > 1.0
                        ? QuotaL10n.format("quota.window.tooltip.remaining_raw", locale: locale, windowLabel, remPct, rawPct)
                        : QuotaL10n.format("quota.window.tooltip.remaining", locale: locale, windowLabel, remPct))
                case .used:
                    lines.append(rawUsed > 1.0
                        ? QuotaL10n.format("quota.window.tooltip.used_over", locale: locale, windowLabel, rawPct)
                        : QuotaL10n.format("quota.window.tooltip.used", locale: locale, windowLabel, rawPct))
                }
            }
        case .disabled:
            lines.append(QuotaL10n.string("quota.window.tooltip.disabled", locale: locale))
        case .balance(let displayAmount, _, _, _, _):
            let cleanAmount = QuotaL10n.sanitizeDisplay(displayAmount, locale: locale)
            lines.append(QuotaL10n.format("quota.window.tooltip.balance", locale: locale, cleanAmount))
        case .unlimited(let label):
            lines.append(QuotaL10n.sanitizeDisplay(label, locale: locale))
        case .unavailable:
            lines.append(QuotaL10n.string("quota.window.tooltip.unavailable", locale: locale))
        }

        if let planLine = store.planCapacityLine(for: account) {
            lines.append(planLine)
        }
        if let resetAt = window.resetAt {
            lines.append(QuotaL10n.format("quota.window.tooltip.reset_at", locale: locale, DateParsingHelper.formatShortDate(resetAt, locale: locale)))
        }
        if let upstream = account.upstreamUpdatedAt {
            let age = MetricFormatters.formatRelativeAge(since: upstream, locale: locale)
            lines.append(QuotaL10n.format("quota.window.upstream_updated", locale: locale, age))
        }
        return lines.joined(separator: "\n")
    }
}
