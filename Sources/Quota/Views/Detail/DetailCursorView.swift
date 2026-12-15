import QuotaCore
import SwiftUI

struct DetailCursorView: View {
    let store: AppStore

    var body: some View {
        let state = store.snapshot.cursorHistory
        let cursorQuotaAccounts = (store.snapshot.ocxAccounts.value ?? []).filter { $0.provider == .cursor }

        UsageReportTemplateView(
            store: store,
            title: "Grok Build (Cursor)",
            sourceFilter: .ocx,
            range: Binding(
                get: { store.detailCursorRange },
                set: { store.detailCursorRange = $0 }
            ),
            isNoTokenSource: true,
            refreshHelp: "重新读取 Cursor 本地数据库",
            onRefresh: {
                store.retrySource(.cursorHistory)
            }
        ) {
            if let err = state.lastError, state.value != nil {
                DetailNoticeBanner(
                    message: "重读失败（\(err.shortDescription(locale: store.locale))），当前显示缓存",
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    reduceTransparency: store.reduceTransparency,
                    actionTitle: "重试"
                ) {
                    store.retrySource(.cursorHistory)
                }
            }
        } belowTemplate: { _ in
            if let cursor = state.value {
                HStack(spacing: 12) {
                    DetailStatCard(
                        title: "Composer 记录",
                        value: MetricFormatters.formatTokensExact(Int64(cursor.composerRecordCount)),
                        reduceTransparency: store.reduceTransparency
                    )
                    DetailStatCard(
                        title: "AI 代码追踪",
                        value: MetricFormatters.formatTokensExact(Int64(cursor.trackingRowCount)),
                        reduceTransparency: store.reduceTransparency
                    )
                }
            } else {
                DetailSourcePlaceholder(
                    isRefreshing: state.isRefreshing,
                    error: state.lastError,
                    emptyMessage: "未检测到 Cursor 本地数据库",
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
                            Text("当前月额度")
                                .font(.system(size: 14, weight: .semibold))
                            Text(direction.displayTitle)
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
                                    Text(account.displayName)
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
                                        Text("上游更新于 \(MetricFormatters.formatRelativeAge(since: upstream))")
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
            Text(window.localizedLabel(locale: store.locale))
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

                Text(MetricFormatters.formatPercent(window.metric.displayFraction(for: direction)))
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)

                Text(MetricFormatters.formatCountdown(until: window.resetAt))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(width: 60, alignment: .trailing)

            case .disabled:
                Text("已锁定")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.08)))

                Spacer()

                if let resetAt = window.resetAt {
                    Text(MetricFormatters.formatCountdown(until: resetAt))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

            case .balance(let displayAmount, _, _, _, _):
                Spacer()
                Text("余额 \(TextSanitizer.sanitize(displayAmount))")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

            case .unlimited:
                Spacer()
                Text("无限额度")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

            case .unavailable:
                Spacer()
                Text("暂无数据")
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
        let windowLabel = window.localizedLabel(locale: store.locale)
        switch window.metric {
        case .utilization:
            if let rawUsed = window.metric.rawUsedFraction {
                let rawPct = MetricFormatters.formatPercent(rawUsed)
                switch direction {
                case .remaining:
                    let remPct = MetricFormatters.formatPercent(window.metric.remainingFraction)
                    lines.append(rawUsed > 1.0
                        ? "\(windowLabel) · 剩余 \(remPct)（原始已用 \(rawPct)）"
                        : "\(windowLabel) · 剩余 \(remPct)")
                case .used:
                    lines.append(rawUsed > 1.0
                        ? "\(windowLabel) · 已用 \(rawPct)（已超额）"
                        : "\(windowLabel) · 已用 \(rawPct)")
                }
            }
        case .disabled:
            lines.append("此窗口已锁定")
        case .balance(let displayAmount, _, _, _, _):
            lines.append("当前余额 \(TextSanitizer.sanitize(displayAmount))")
        case .unlimited(let label):
            lines.append(TextSanitizer.sanitize(label))
        case .unavailable:
            lines.append("暂无可用读数")
        }

        if let planLine = store.planCapacityLine(for: account) {
            lines.append(planLine)
        }
        if let resetAt = window.resetAt {
            lines.append("重置时间：\(DateParsingHelper.formatShortDate(resetAt))")
        }
        if let upstream = account.upstreamUpdatedAt {
            lines.append("上游更新：\(MetricFormatters.formatRelativeAge(since: upstream))")
        }
        return lines.joined(separator: "\n")
    }
}
