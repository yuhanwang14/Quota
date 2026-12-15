import QuotaCore
import QuotaDesign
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
        let bothEmpty = (ocxState.value == nil) && (mergedAgyState.value == nil)

        VStack(alignment: .leading, spacing: PanelMetrics.groupSpacing) {
            sourceBanners(ocxState: ocxState, agyState: agyState, now: now)

            if bothEmpty {
                emptyOrLoadingCard(ocxState: ocxState, agyState: mergedAgyState)
            } else {
                VStack(spacing: QuotaStyle.small) {
                    let readings = store.menuBarContent().providerReadings
                    if !readings.isEmpty {
                        PanelDials(readings: readings, direction: store.preferences.displayDirection)
                    }
                    todaySummaryStrip(now: now)
                }
                providerGroups(ocxState: ocxState, agyState: agyState, now: now)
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
            let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: now)
            SourceInlineBanner(
                message: "ocx \(err.shortDescription(locale: store.locale)) · \(age)",
                isWarning: true,
                reduceTransparency: store.reduceTransparency,
                onRetry: { store.retrySource(.ocxAccounts) }
            )
        } else if case .stale = ocxState.freshness(now: now), let fetchedAt = ocxState.fetchedAt {
            let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: now)
            SourceInlineBanner(
                message: "ocx \(age)",
                isWarning: false,
                reduceTransparency: store.reduceTransparency,
                onRetry: { store.retrySource(.ocxAccounts) }
            )
        }

        if let agyStateError = agyState.lastError,
           let fetchedAt = agyState.fetchedAt,
           agyState.value != nil,
           agyState.isPastStaleLimit(now: now) {
            let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: now)
            SourceInlineBanner(
                message: "Antigravity \(agyStateError.shortDescription(locale: store.locale)) · \(age)",
                isWarning: true,
                reduceTransparency: store.reduceTransparency,
                onRetry: { store.retrySource(.agyAccounts) }
            )
        } else if case .stale = agyState.freshness(now: now), let fetchedAt = agyState.fetchedAt {
            let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: now)
            SourceInlineBanner(
                message: "Antigravity \(age)",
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
                let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: now)
                SourceInlineBanner(
                    message: "\(AgyExtraAccount.label(forName: entry.key)) \(error.shortDescription(locale: store.locale)) · \(age)",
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
                        Text("暂无可用的额度数据源")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Button("打开设置") {
                        store.openDetailWindow(selecting: .settings)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                } else if ocxState.isRefreshing || agyState.isRefreshing {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在读取额度数据…")
                            .font(.system(size: 13, weight: .medium))
                    }
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("暂无可用额度数据")
                            .font(.system(size: 13, weight: .medium))
                    }

                    if store.snapshot.sourceAvailability.isQuotaActive(.ocx), let ocxErr = ocxState.lastError {
                        Text("ocx：\(ocxErr.shortDescription(locale: store.locale))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    if store.snapshot.sourceAvailability.isQuotaActive(.agy), let agyErr = agyState.lastError {
                        Text("Antigravity：\(agyErr.shortDescription(locale: store.locale))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(sortedAgyExtraAccounts, id: \.key) { entry in
                        if let error = entry.value.lastError {
                            Text("\(AgyExtraAccount.label(forName: entry.key))：\(error.shortDescription(locale: store.locale))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 8) {
                        Button("重试") {
                            store.refreshNow(deepProbe: false)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)

                        if isBinaryMissing(ocxState.lastError) || isBinaryMissing(agyState.lastError) {
                            Button("设置路径…") {
                                store.openDetailWindow(selecting: .settings)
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

    private func todaySummaryStrip(now: Date) -> some View {
        let ocxState = store.snapshot.ocxUsageToday
        let agyState = store.snapshot.agyTokenHistory
        let targetKey = store.panelOverviewCacheKey(for: .today, now: now)
        let cachedEntry = store.panelOverviewEntry(for: .today, expectedKey: targetKey)
        let activeReport: OverviewReport? = {
            guard let report = cachedEntry?.report, !report.participatingSources.isEmpty else {
                return nil
            }
            return report
        }()
        let isComputing = store.isComputingPanelOverview(for: .today, expectedKey: targetKey)
        let secondaryStatus = todaySummarySecondaryStatus(report: activeReport, ocxState: ocxState, agyState: agyState, now: now)
        let accessibilitySummary = todaySummaryAccessibilityText(
            report: activeReport,
            ocxState: ocxState,
            isComputing: isComputing,
            secondaryLine: secondaryStatus?.accessibilityText
        )

        return Button {
            store.selectTab(.usage)
        } label: {
            TonalCard(
                reduceTransparency: store.reduceTransparency,
                padding: EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
            ) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("今日")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)

                            if let report = activeReport {
                                let reqText = MetricFormatters.formatTokens(Int64(report.summary.requests))
                                let tokText = MetricFormatters.formatTokens(report.summary.totalTokens)
                                let costText = CostDisplayHelper.panelSummaryCostText(report.summary)
                                Text("\(tokText) Token")
                                    .font(QuotaStyle.number(.headline))
                                Spacer(minLength: 0)
                                Text("\(reqText) 次 · \(costText)")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            } else if isComputing || ocxState.isRefreshing || agyState.isRefreshing {
                                Text("正在读取今日用量…")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            } else if let err = ocxState.lastError {
                                Text("今日用量暂不可用（\(err.shortDescription(locale: store.locale))）")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else {
                                Text("暂无今日用量")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let secondaryStatus {
                            HStack(spacing: 4) {
                                Image(systemName: secondaryStatus.icon)
                                    .font(.system(size: 9))
                                    .foregroundStyle(secondaryStatus.isWarning ? Color.orange : Color.secondary)
                                Text(secondaryStatus.text)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .lineLimit(2)
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onAppear {
            store.ensurePanelOverviewCurrent(for: .today, now: now)
        }
        .onChange(of: targetKey) { _, _ in
            store.ensurePanelOverviewCurrent(for: .today, now: now)
        }
        .hoverCard(todaySummaryTooltip(report: activeReport, ocxState: ocxState, agyState: agyState, now: now))
        .accessibilityLabel("今日用量摘要")
        .accessibilityValue(accessibilitySummary)
        .accessibilityHint("点击查看用量详情")
    }

    private struct TodaySecondaryStatus {
        let icon: String
        let isWarning: Bool
        let text: String

        var accessibilityText: String { text }
    }

    private func todaySummarySecondaryStatus(
        report: OverviewReport?,
        ocxState: SourceFetchState<UsageReport>,
        agyState: SourceFetchState<AgyTokenHistorySummary>,
        now: Date
    ) -> TodaySecondaryStatus? {
        guard let report else { return nil }
        var parts: [String] = []
        var icon = "clock"
        var isWarning = false
        let tz = store.currentTimeZone()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz

        if store.isSourceVisible(.ocx), report.participatingSources.contains(.ocx), ocxState.value != nil {
            if let err = ocxState.lastError, let fetchedAt = ocxState.fetchedAt {
                isWarning = true
                icon = "exclamationmark.triangle.fill"
                if !cal.isDate(fetchedAt, inSameDayAs: now) {
                    parts.append("ocx \(DateParsingHelper.formatMonthDay(fetchedAt))")
                } else {
                    parts.append("ocx \(err.shortDescription(locale: store.locale))")
                }
            } else if case .stale = ocxState.freshness(now: now), let fetchedAt = ocxState.fetchedAt {
                if !cal.isDate(fetchedAt, inSameDayAs: now) {
                    parts.append("ocx \(DateParsingHelper.formatMonthDay(fetchedAt))")
                } else {
                    parts.append("ocx \(MetricFormatters.formatRelativeAge(since: fetchedAt, now: now))")
                }
            } else if ocxState.fetchedAt == nil {
                parts.append("ocx 已过期")
            }
        } else if store.isSourceVisible(.ocx), let err = ocxState.lastError {
            isWarning = true
            icon = "exclamationmark.triangle.fill"
            parts.append("ocx \(err.shortDescription(locale: store.locale))")
        } else if store.isSourceVisible(.ocx), let fetchedAt = ocxState.fetchedAt, ocxState.value != nil, !cal.isDate(fetchedAt, inSameDayAs: now) {
            parts.append("ocx \(DateParsingHelper.formatMonthDay(fetchedAt))")
        }

        if store.isSourceVisible(.agy), let agyErr = agyState.lastError, agyErr != .fileMissing {
            isWarning = true
            icon = "exclamationmark.triangle.fill"
            parts.append("agy \(agyErr.shortDescription(locale: store.locale))")
        }
        guard !parts.isEmpty else { return nil }
        return TodaySecondaryStatus(icon: icon, isWarning: isWarning, text: parts.joined(separator: " · "))
    }

    private func todaySummaryTooltip(
        report: OverviewReport?,
        ocxState: SourceFetchState<UsageReport>,
        agyState: SourceFetchState<AgyTokenHistorySummary>,
        now: Date
    ) -> String {
        guard let report else {
            if let fetchedAt = ocxState.fetchedAt, ocxState.value != nil {
                return "ocx 仅含 \(DateParsingHelper.formatMonthDay(fetchedAt)) 数据，今日暂无记录\n点击查看用量详情"
            }
            return "点击查看用量详情"
        }
        let costText = CostDisplayHelper.panelSummaryCostText(report.summary)
        var lines: [String] = [
            "今日总计：\(MetricFormatters.formatTokensExact(Int64(report.summary.requests))) 次 · \(MetricFormatters.formatTokensExact(report.summary.totalTokens))（\(MetricFormatters.formatTokensEnglish(report.summary.totalTokens))）",
            "API 估算 \(costText) · 订阅非实付"
        ]
        let hasOcx = report.participatingSources.contains(.ocx)
        let hasAgy = report.participatingSources.contains(.agy)
        if hasOcx || hasAgy {
            var costParts: [String] = []
            if hasOcx {
                let ocxCost: Double? = (report.summary.ocxNativeCostUsd != nil || report.summary.supplementedCostUsd > 0)
                    ? (report.summary.ocxNativeCostUsd ?? 0) + report.summary.supplementedCostUsd
                    : nil
                costParts.append("ocx \(MetricFormatters.formatCostUsd(ocxCost))")
            }
            if hasAgy {
                costParts.append("agy \(MetricFormatters.formatCostUsd(report.summary.agyEstimatedCostUsd))")
            }
            lines.append("分项：\(costParts.joined(separator: " · "))")
        }
        if report.summary.supplementedCostUsd > 0 {
            lines.append("含价目表补算：\(MetricFormatters.formatCostUsd(report.summary.supplementedCostUsd))")
        }
        if let actual = report.summary.actualSpendUsd, actual >= 0 {
            lines.append("其中实付（DeepSeek）：\(MetricFormatters.formatCostUsd(actual))")
        }
        if report.summary.unpricedTokens > 0 {
            lines.append("未定价 token：\(MetricFormatters.formatTokensTooltip(report.summary.unpricedTokens))")
        }
        if store.isSourceVisible(.ocx), report.participatingSources.contains(.ocx), ocxState.value != nil {
            if report.hasLowCoverage {
                lines.append("ocx 覆盖率 \(MetricFormatters.formatPercent(report.summary.coverageRatio))，\(report.coverageBreakdown.unreportedRequests) 次未上报")
            }
            if let fetchedAt = ocxState.fetchedAt {
                lines.append("ocx 更新于 \(DateParsingHelper.formatShortDate(fetchedAt))")
            }
        } else if store.isSourceVisible(.ocx), let err = ocxState.lastError {
            lines.append("ocx 今日读取失败：\(err.shortDescription(locale: store.locale))")
        } else if store.isSourceVisible(.ocx), let fetchedAt = ocxState.fetchedAt, ocxState.value != nil {
            lines.append("ocx 缓存来自 \(DateParsingHelper.formatShortDate(fetchedAt))，未计入今日")
        }
        if store.isSourceVisible(.agy), let agyErr = agyState.lastError, agyErr != .fileMissing {
            lines.append("agy 扫描异常：\(agyErr.shortDescription(locale: store.locale))")
        }
        if let agyVal = agyState.value, agyVal.skippedStepRows > 0 {
            lines.append("agy 已跳过损坏记录 \(agyVal.skippedStepRows) 条")
        }
        return lines.joined(separator: "\n")
    }

    private func todaySummaryAccessibilityText(
        report: OverviewReport?,
        ocxState: SourceFetchState<UsageReport>,
        isComputing: Bool,
        secondaryLine: String?
    ) -> String {
        if let report {
            let req = MetricFormatters.formatTokens(Int64(report.summary.requests))
            let tok = MetricFormatters.formatTokens(report.summary.totalTokens)
            let cost = CostDisplayHelper.panelSummaryCostText(report.summary)
            var base = "\(req) 次，\(tok)，API 估算 \(cost)"
            if let secondaryLine {
                base += "，\(secondaryLine)"
            }
            return base
        }
        if isComputing || ocxState.isRefreshing {
            return "正在读取今日用量"
        }
        if let err = ocxState.lastError {
            return "今日用量暂不可用（\(err.shortDescription(locale: store.locale))）"
        }
        return "暂无今日用量"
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
                otherGroupSection(accounts: groupAccounts, now: now)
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
        guard group == .antigravity else {
            guard store.snapshot.sourceAvailability.isQuotaActive(.ocx) else { return [] }
            return Self.failureWithoutAccounts(title: group.displayTitle, state: ocxState)
        }
        guard store.snapshot.sourceAvailability.isQuotaActive(.agy) else { return [] }
        let extraAccountFailures = sortedAgyExtraAccounts.flatMap { entry in
            Self.failureWithoutAccounts(title: AgyExtraAccount.label(forName: entry.key), state: entry.value)
        }
        return Self.failureWithoutAccounts(title: group.displayTitle, state: agyState) + extraAccountFailures
    }

    private static func failureWithoutAccounts(title: String, state: SourceFetchState<[QuotaAccount]>) -> [QuotaSourceFailure] {
        guard state.value == nil, let error = state.lastError else { return [] }
        return [QuotaSourceFailure(title: title, error: error)]
    }

    @ViewBuilder
    private func standardGroupSection(
        group: VisualProviderGroup,
        accounts: [QuotaAccount],
        sourceFailures: [QuotaSourceFailure],
        showDirectionIndicator: Bool,
        now: Date
    ) -> some View {
        let showsEveryAccount = group == .codex
        let active = showsEveryAccount ? accounts : accounts.filter(\.isActive)
        let backups = showsEveryAccount ? [] : accounts.filter { !$0.isActive }
        let isBackupExpanded = store.expandedBackupGroups.contains(group.rawValue)
        let hasAbnormalBackup = backups.contains(where: \.isAbnormal)

        if !accounts.isEmpty || !sourceFailures.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if let logo = group.logo {
                        SourceLogoView(logo: logo, size: 16)
                    }
                    Text(group.displayTitle)
                        .font(.system(size: 13, weight: .semibold))

                    if showDirectionIndicator {
                        Text(store.preferences.displayDirection.displayTitle)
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
                                Text("备用 \(backups.count)")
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
                        message: "\(failure.title) \(failure.error.shortDescription(locale: store.locale))",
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
                                Text("暂无在用账号")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }

                            ForEach(Array(active.enumerated()), id: \.element.id) { index, account in
                                if index > 0 {
                                    HairlineDivider()
                                }
                                StandardAccountRowView(account: account, store: store, now: now)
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
                    Text(VisualProviderGroup.other.displayTitle)
                        .font(.system(size: 13, weight: .semibold))

                    Spacer()

                    Button {
                        withAnimation(store.reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 1)) {
                            store.toggleOtherGroup()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(store.isOtherGroupExpanded ? "收起" : "展开 \(accounts.count)")
                                .font(.system(size: 11, weight: .medium))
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

    var body: some View {
        let direction = store.preferences.displayDirection
        let isPinned = store.isPinned(account)
        let planLine = store.planCapacityLine(for: account)

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if isPinned {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .accessibilityLabel("已关注")
                }

                Text(account.displayName)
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
                    Text("· \(disambig)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let slotTag = account.localizedSlotTag(locale: store.locale), !slotTag.isEmpty {
                    Text(slotTag)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }

                Spacer(minLength: 4)

                if account.needsReauth {
                    statusTag("需重登", color: .red)
                } else if account.isPaused {
                    statusTag("已暂停", color: .orange)
                } else if account.health.isAbnormal {
                    statusTag("异常", color: .orange)
                }
            }

            if account.primaryWindows.isEmpty {
                Text(account.quotaUnavailable ? "暂无额度数据" : "—")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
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
            }

            if !account.secondaryWindows.isEmpty {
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

    private func statusTag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule(style: .continuous).fill(color.opacity(0.14)))
    }

    private func secondaryWindowCapsule(
        window: QuotaWindow,
        direction: QuotaDisplayDirection,
        now: Date
    ) -> some View {
        let valueText: String
        switch window.metric {
        case .utilization:
            valueText = MetricFormatters.formatPercent(window.metric.displayFraction(for: direction))
        case .balance(let displayAmount, _, _, _, _):
            valueText = displayAmount
        case .unlimited:
            valueText = "无限"
        case .disabled:
            valueText = "已锁定"
        case .unavailable:
            valueText = "—"
        }

        let windowLabel = window.localizedLabel(locale: store.locale)
        var tooltipLines: [String] = ["\(windowLabel) \(valueText)"]
        if let share = window.weeklyAllowanceFraction {
            tooltipLines.append("占周额度 \(MetricFormatters.formatPercent(share))")
        }
        if let resetAt = window.resetAt {
            tooltipLines.append("重置：\(MetricFormatters.formatCountdown(until: resetAt, now: now))")
        }

        return HStack(spacing: 4) {
            Text(windowLabel)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Text(valueText)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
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
                        remainingFraction: account.bottleneckRemainingFraction,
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
                        Text("上游缓存于 \(MetricFormatters.formatRelativeAge(since: upstream, now: now))")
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
        let vendor = TextSanitizer.sanitize(account.provider.vendorDisplayName)
        let safeDisplay = TextSanitizer.sanitize(account.displayName)
        if safeDisplay.localizedCaseInsensitiveContains(vendor) {
            return safeDisplay
        }
        if safeDisplay.lowercased().hasPrefix("account") {
            return vendor
        }
        return "\(vendor) · \(safeDisplay)"
    }

    private func otherRowTooltip(planLine: String?, now: Date) -> String {
        var lines: [String] = []
        let safeDisplay = TextSanitizer.sanitize(account.displayName)
        if safeDisplay != resolvedOtherTitle(for: account) {
            lines.append("\(TextSanitizer.sanitize(account.provider.vendorDisplayName))（\(safeDisplay)）")
        }
        if let planLine {
            lines.append(planLine)
        }
        if let upstream = account.upstreamUpdatedAt {
            lines.append("上游更新：\(MetricFormatters.formatRelativeAge(since: upstream, now: now))")
        }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder
    private func compactSummaryContent(direction: QuotaDisplayDirection) -> some View {
        if let first = account.primaryWindows.first {
            switch first.metric {
            case .balance(let displayAmount, _, _, _, _):
                Text("余额 \(displayAmount)")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            case .unlimited:
                Text("无限额度")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            case .disabled:
                Text("已锁定")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            case .unavailable:
                Text("暂无数据")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            case .utilization:
                if account.primaryWindows.count == 1 {
                    HStack(spacing: 6) {
                        Text(first.localizedLabel(locale: store.locale))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        QuotaProgressBar(
                            metric: first.metric,
                            direction: direction,
                            autoSwitchUsedThreshold: account.autoSwitchUsedThreshold,
                            reduceTransparency: store.reduceTransparency,
                            differentiateWithoutColor: store.differentiateWithoutColor
                        )
                        .frame(width: 62)

                        StatusAlertSymbol(
                            remainingFraction: first.metric.remainingFraction,
                            isAbnormal: account.isAbnormal,
                            differentiateWithoutColor: store.differentiateWithoutColor
                        )

                        Text(MetricFormatters.formatPercent(first.metric.displayFraction(for: direction)))
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()

                        if let resetAt = first.resetAt {
                            Text(MetricFormatters.formatCountdown(until: resetAt, now: now))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } else {
                    HStack(spacing: 4) {
                        let summary = account.primaryWindows.prefix(2).map { window in
                            let pct = MetricFormatters.formatPercent(window.metric.displayFraction(for: direction))
                            return "\(window.localizedLabel(locale: store.locale)) \(pct)"
                        }.joined(separator: " · ")

                        Text(summary)
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)

                        if let nearestReset = account.primaryWindows.compactMap(\.resetAt).min() {
                            Text(MetricFormatters.formatCountdown(until: nearestReset, now: now))
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .monospacedDigit()
                        }
                    }
                }
            }
        } else {
            Text("—")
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
        let isShortLabel = windowLabel.count <= 3

        Group {
            if isShortLabel {
                HStack(spacing: PanelMetrics.labelBarSpacing) {
                    Text(windowLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, alignment: .leading)

                    metricContent
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(windowLabel)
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
            QuotaProgressBar(
                metric: window.metric,
                direction: direction,
                autoSwitchUsedThreshold: account.autoSwitchUsedThreshold,
                reduceTransparency: reduceTransparency,
                differentiateWithoutColor: differentiateWithoutColor,
                brand: CompanionSnapshotProjector.ringGroups.first { $0.group == account.provider.visualGroup }?.family.color ?? .accentColor
            )

            StatusAlertSymbol(
                remainingFraction: window.metric.remainingFraction,
                isAbnormal: account.isAbnormal,
                differentiateWithoutColor: differentiateWithoutColor
            )

            Text(MetricFormatters.formatPercent(window.metric.displayFraction(for: direction)))
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .frame(minWidth: 36, alignment: .trailing)

            Text(MetricFormatters.formatCountdown(until: window.resetAt, now: now))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(minWidth: 44, alignment: .trailing)

        case .disabled:
            Text("已锁定")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.08)))

            Spacer()

            if let resetAt = window.resetAt {
                Text(MetricFormatters.formatCountdown(until: resetAt, now: now))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

        case .balance(let displayAmount, _, _, _, _):
            Spacer()
            Text("余额 \(displayAmount)")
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
                        lines.append("\(windowLabel) · 剩余 \(remPct)（原始已用 \(rawPct)）")
                    } else {
                        lines.append("\(windowLabel) · 剩余 \(remPct)")
                    }
                case .used:
                    if rawUsed > 1.0 {
                        lines.append("\(windowLabel) · 已用 \(rawPct)（已超额）")
                    } else {
                        lines.append("\(windowLabel) · 已用 \(rawPct)")
                    }
                }
            }
        case .disabled:
            lines.append("此窗口已锁定")
            if account.source == .agy,
               window.kind == .fiveHour,
               let weekly = (account.primaryWindows + account.secondaryWindows).first(where: { $0.kind == .weekly }),
               let weeklyRemaining = weekly.metric.remainingFraction,
               weeklyRemaining <= PanelMetrics.thresholdEpsilon {
                lines.append("周额度已用完")
            }
        case .balance(let displayAmount, _, _, _, _):
            lines.append("当前余额 \(TextSanitizer.sanitize(displayAmount))")
        case .unlimited(let label):
            lines.append(TextSanitizer.sanitize(label))
        case .unavailable:
            lines.append("暂无可用读数")
        }

        if let planLine {
            lines.append(planLine)
        }

        if let threshold = account.autoSwitchUsedThreshold {
            switch direction {
            case .remaining:
                let remThreshold = MetricFormatters.formatPercent(1.0 - threshold)
                lines.append("自动切号阈值：剩余 \(remThreshold)")
            case .used:
                let usedThreshold = MetricFormatters.formatPercent(threshold)
                lines.append("自动切号阈值：已用 \(usedThreshold)")
            }
        }

        if let resetAt = window.resetAt {
            lines.append("重置时间：\(DateParsingHelper.formatShortDate(resetAt))")
        }

        if let upstream = account.upstreamUpdatedAt {
            lines.append("上游更新：\(MetricFormatters.formatRelativeAge(since: upstream, now: now))")
        }

        return lines.joined(separator: "\n")
    }
}

private struct AccountContextMenuContent: View {
    let account: QuotaAccount
    let store: AppStore

    var body: some View {
        if !account.isBalanceOrUnlimitedOnly {
            if store.isPinned(account) {
                Button("移出菜单栏关注") {
                    store.togglePin(accountID: account.id)
                }
            } else {
                Button("加入菜单栏关注") {
                    store.togglePin(accountID: account.id)
                }
            }
        }
    }
}
