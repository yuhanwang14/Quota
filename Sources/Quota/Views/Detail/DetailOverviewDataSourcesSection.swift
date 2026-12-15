import QuotaCore
import SwiftUI

struct DetailOverviewDataSourcesSection: View {
    let store: AppStore
    @Environment(\.locale) private var locale

    var body: some View {
        let snap = store.snapshot
        let hasAnyVisibleSource = DataSourceKind.allCases.contains { snap.isSourceVisible($0) }

        if hasAnyVisibleSource {
            VStack(alignment: .leading, spacing: 12) {
                Text("detail.overview.sources.section", tableName: "Detail", bundle: .module)
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.top, 4)

                ganttTimelineCard(snapshot: snap)
                sourceSummaryGrid(snapshot: snap)
            }
        }
    }

    private func resolvedCodexCutoff(from snapshot: CoordinatorSnapshot) -> Date? {
        guard snapshot.isSourceVisible(.ocx) else { return nil }
        let tz = TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current
        return OverviewReport.resolveCodexCutoff(
            ocxAll: snapshot.ocxUsageAll.value,
            fallbackWindowStart: snapshot.ocxUsageToday.value?.snapshotWindowStart,
            fallbackCutoff: snapshot.lastKnownCodexCutoff,
            timeZone: tz
        )
    }

    private func displayCodexRollout(from snapshot: CoordinatorSnapshot) -> CodexRolloutHistorySummary? {
        guard snapshot.isSourceVisible(.codex) else { return nil }
        return store.displayCodexRollout(cutoff: resolvedCodexCutoff(from: snapshot))
    }

    @ViewBuilder
    private func ganttTimelineCard(snapshot: CoordinatorSnapshot) -> some View {
        let tracks = buildTracks(from: snapshot)
        let cutoffDateValue: Date? = (snapshot.isSourceVisible(.codex) && snapshot.isSourceVisible(.ocx))
            ? (resolvedCodexCutoff(from: snapshot) ?? snapshot.codexHistory.value?.cutoffDate)
            : nil
        let cutoffDisplayText: String? = cutoffDateValue.map {
            DetailFormatting.formatShortFullDate($0, locale: locale)
        }
        let cutoffAxisDate = cutoffDateValue.flatMap {
            DateParsingHelper.parseYMD(DateParsingHelper.localFullDateString(from: $0))
        }
        let bounds = computeBounds(tracks: tracks, cutoffDate: cutoffAxisDate)
        let span = max(86_400, bounds.end.timeIntervalSince(bounds.start))

        DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("detail.overview.gantt.title", tableName: "Detail", bundle: .module)
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if let cutoffDisplayText {
                        Text(verbatim: QuotaL10n.format("detail.overview.gantt.cutoff", table: "Detail", locale: locale, cutoffDisplayText))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                if tracks.isEmpty {
                    Text("detail.overview.gantt.empty", tableName: "Detail", bundle: .module)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ZStack(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(tracks) { track in
                                HStack(spacing: 10) {
                                    Text(verbatim: track.label)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                        .frame(width: 96, alignment: .leading)

                                    GeometryReader { proxy in
                                        let w = max(0, proxy.size.width)
                                        let startFrac = max(0, min(1, track.start.timeIntervalSince(bounds.start) / span))
                                        let endFrac = max(startFrac, min(1, track.end.timeIntervalSince(bounds.start) / span))
                                        let barX = w * startFrac
                                        let barW = max(6, w * (endFrac - startFrac))

                                        ZStack(alignment: .leading) {
                                            Capsule(style: .continuous)
                                                .fill(Color.primary.opacity(0.06))
                                                .frame(height: 7)

                                            Capsule(style: .continuous)
                                                .fill(track.color)
                                                .frame(width: min(w - barX, barW), height: 7)
                                                .offset(x: barX)
                                        }
                                        .frame(maxHeight: .infinity)
                                    }
                                    .frame(height: 13)

                                    Text(verbatim: track.spanText)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                        .frame(width: 176, alignment: .trailing)
                                }
                            }
                        }

                        if let cutoffAxisDate, let cutoffDisplayText {
                            let cutoffFrac = max(0, min(1, cutoffAxisDate.timeIntervalSince(bounds.start) / span))
                            GeometryReader { proxy in
                                let leadingOffset: CGFloat = 106
                                let trailingReserve: CGFloat = 186
                                let trackWidth = max(0, proxy.size.width - leadingOffset - trailingReserve)
                                let lineX = leadingOffset + trackWidth * cutoffFrac

                                Rectangle()
                                    .fill(Color.secondary.opacity(0.65))
                                    .frame(width: 1.5, height: proxy.size.height)
                                    .offset(x: lineX)
                                    .hoverCard(QuotaL10n.format("detail.overview.gantt.cutoff", table: "Detail", locale: locale, cutoffDisplayText))
                            }
                        }
                    }
                    .frame(height: CGFloat(max(1, tracks.count)) * 19)

                    HStack {
                        Text(verbatim: DetailFormatting.formatUTCYearMonth(bounds.start, locale: locale))
                        Spacer()
                        Text(verbatim: DetailFormatting.formatUTCYearMonth(bounds.end, locale: locale))
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .padding(.leading, 106)
                    .padding(.trailing, 186)
                }
            }
        }
    }

    private func sourceSummaryGrid(snapshot: CoordinatorSnapshot) -> some View {
        let columns = [GridItem(.adaptive(minimum: 185, maximum: 260), spacing: 10)]

        let ocxReport = snapshot.ocxUsageAll.value
        let ocxReqText = ocxReport.map { MetricFormatters.formatTokens(Int64($0.summary.requests)) } ?? "—"
        let ocxTokText = ocxReport.map { MetricFormatters.formatTokens($0.summary.totalTokens) } ?? "—"
        let ocxCostText = ocxReport.map { summaryCostText(
            estimatedCost: $0.summary.estimatedCostUsd,
            actualSpend: $0.summary.actualSpendUsd,
            supplementedCost: $0.summary.supplementedCostUsd
        ) } ?? "—"

        let codexRollout = displayCodexRollout(from: snapshot)
        let codexReqText = codexRollout.map { MetricFormatters.formatTokens(Int64($0.totals.requests)) } ?? "—"
        let codexTokText = codexRollout.map { MetricFormatters.formatTokens($0.totals.totalTokens) } ?? "—"
        let codexCostText = codexRollout?.totals.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"

        let claude = snapshot.claudeHistory.value
        let claudeTokText = claude.map { MetricFormatters.formatTokens($0.totalTokensIncludingCache) } ?? "—"
        let claudeCostText = claude?.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"

        let agyTokens = snapshot.agyTokenHistory.value
        let agyReqText = agyTokens.map { MetricFormatters.formatTokens(Int64($0.totals.steps)) } ?? "—"
        let agyTokText = agyTokens.map { MetricFormatters.formatTokens($0.totals.totalTokens) } ?? "—"
        let agyCostText = agyTokens?.totals.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"

        return LazyVGrid(columns: columns, spacing: 10) {
            if snapshot.isSourceVisible(.ocx) {
                overviewSummaryCard(
                    titleResource: DetailSidebarItem.ocx.localizedTitle,
                    spanText: shortOcxSpan(ocxReport),
                    target: .ocx,
                    requestsText: ocxReqText,
                    tokensText: ocxTokText,
                    costText: ocxCostText,
                    tooltip: ocxSummaryTooltip(ocxReport)
                )
            }

            if snapshot.isSourceVisible(.codex) {
                overviewSummaryCard(
                    titleResource: DetailSidebarItem.codex.localizedTitle,
                    spanText: shortSpanText(
                        codexRollout?.span ?? snapshot.codexHistory.value?.span,
                        isUTC: false
                    ),
                    target: .codex,
                    requestsText: codexReqText,
                    tokensText: codexTokText,
                    costText: codexCostText,
                    tooltip: codexSummaryTooltip(codexRollout, error: snapshot.codexTokenHistory.lastError)
                )
            }

            if snapshot.isSourceVisible(.claude) {
                overviewSummaryCard(
                    titleResource: DetailSidebarItem.claude.localizedTitle,
                    spanText: shortSpanText(claude?.tokenSpan ?? claude?.activitySpan, isUTC: false),
                    target: .claude,
                    requestsText: "—",
                    tokensText: claudeTokText,
                    costText: claudeCostText,
                    tooltip: claudeSummaryTooltip(claude)
                )
            }

            if snapshot.isSourceVisible(.agy) {
                overviewSummaryCard(
                    titleResource: DetailSidebarItem.antigravity.localizedTitle,
                    spanText: shortSpanText(
                        agyTokens?.span ?? snapshot.agyHistory.value?.span,
                        isUTC: false
                    ),
                    target: .antigravity,
                    requestsText: agyReqText,
                    tokensText: agyTokText,
                    costText: agyCostText,
                    tooltip: agySummaryTooltip(agyTokens, meta: snapshot.agyHistory.value)
                )
            }

            if snapshot.isSourceVisible(.cursor) {
                overviewSummaryCard(
                    titleResource: DetailSidebarItem.cursor.localizedTitle,
                    spanText: "—",
                    target: .cursor,
                    requestsText: "—",
                    tokensText: "—",
                    costText: "—",
                    tooltip: cursorSummaryTooltip(snapshot.cursorHistory.value)
                )
            }
        }
    }

    private func overviewSummaryCard(
        titleResource: LocalizedStringResource,
        spanText: String,
        target: DetailSidebarItem,
        requestsText: String,
        tokensText: String,
        costText: String,
        tooltip: String? = nil
    ) -> some View {
        Button {
            store.selectedDetailSidebar = target
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    if let logo = target.logo {
                        SourceLogoView(logo: logo, size: 15)
                    }
                    Text(titleResource)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(verbatim: spanText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                VStack(alignment: .leading, spacing: 4) {
                    sourceMetricRow(label: QuotaL10n.resource("usage.cost.requests"), value: requestsText)
                    sourceMetricRow(label: QuotaL10n.resource("detail.overview.card.token", table: "Detail"), value: tokensText)
                    sourceMetricRow(label: QuotaL10n.resource("usage.cost.api_estimate"), value: costText)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(PanelMetrics.cardFillOpacity(reduceTransparency: store.reduceTransparency)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverCard(tooltip ?? "")
    }

    private func sourceMetricRow(label: LocalizedStringResource, value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(verbatim: value)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    private func summaryCostText(estimatedCost: Double?, actualSpend: Double?, supplementedCost: Double) -> String {
        guard let estimatedCost, estimatedCost.isFinite else { return "—" }
        if CostDisplayHelper.isPureActualSpend(totalCost: estimatedCost, actualSpend: actualSpend, supplementedCost: supplementedCost) {
            return MetricFormatters.formatCostUsd(estimatedCost)
        }
        return "~\(MetricFormatters.formatCostUsd(estimatedCost))"
    }

    private func ocxSummaryTooltip(_ report: UsageReport?) -> String? {
        guard let report else { return nil }
        let s = report.summary
        let reqKey = s.requests == 1 ? "detail.overview.tooltip.ocx_req_cov.one" : "detail.overview.tooltip.ocx_req_cov.other"
        var lines = [
            QuotaL10n.format(reqKey, table: "Detail", locale: locale, MetricFormatters.formatTokensExact(Int64(s.requests)), MetricFormatters.formatPercent(s.coverageRatio)),
            QuotaL10n.format("usage.tooltip.total_tokens", locale: locale, MetricFormatters.formatTokensTooltip(s.totalTokens)),
            QuotaL10n.format("detail.overview.tooltip.non_cached", table: "Detail", locale: locale, s.nonCachedTotalTokens.map { MetricFormatters.formatTokensTooltip($0) } ?? "—"),
            CostDisplayHelper.usageSummaryTooltip(summary: s, includesOcx: true, includesAgy: false, locale: locale)
        ]
        if report.mayBeTruncated {
            let truncKey = report.days.count == 1 ? "detail.overview.tooltip.truncated.one" : "detail.overview.tooltip.truncated.other"
            lines.append(QuotaL10n.format(truncKey, table: "Detail", locale: locale, Int64(report.days.count)))
        }
        return lines.joined(separator: "\n")
    }

    private func codexSummaryTooltip(_ rollout: CodexRolloutHistorySummary?, error: SourceError?) -> String {
        if let rollout {
            let nonCached = SaturatingMath.add(rollout.totals.nonCachedInputTokens, rollout.totals.outputTokens)
            let statsKey = codexStatsKey(requests: rollout.totals.requests, threads: rollout.threadCount)
            var lines = [
                QuotaL10n.format("detail.overview.tooltip.with_cache", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(rollout.totals.totalTokens)),
                QuotaL10n.format("detail.overview.tooltip.without_cache", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(nonCached)),
                QuotaL10n.format(statsKey, table: "Detail", locale: locale, Int64(rollout.totals.requests), Int64(rollout.threadCount))
            ]
            if let cost = rollout.totals.estimatedCostUsd {
                lines.append(QuotaL10n.format("detail.overview.tooltip.api_estimate_line", table: "Detail", locale: locale, MetricFormatters.formatCostUsd(cost)))
            }
            return lines.joined(separator: "\n")
        }
        if case .binaryNotFound(let tool) = error, tool == "zstd" {
            return QuotaL10n.string("detail.overview.tooltip.codex_no_zstd", table: "Detail", locale: locale)
        }
        return QuotaL10n.string("detail.overview.tooltip.codex_rollout_note", table: "Detail", locale: locale)
    }

    private func claudeSummaryTooltip(_ claude: ClaudeArchiveSummary?) -> String? {
        guard let claude else { return nil }
        var lines = [
            QuotaL10n.format("detail.overview.tooltip.with_cache", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(claude.totalTokensIncludingCache)),
            QuotaL10n.format("detail.overview.tooltip.without_cache", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(claude.nonCachedTokens)),
            QuotaL10n.format("detail.overview.tooltip.claude_sessions_messages", table: "Detail", locale: locale, Int64(claude.totalSessions), MetricFormatters.formatTokensExact(Int64(claude.totalMessages)))
        ]
        if let cost = claude.estimatedCostUsd {
            lines.append(QuotaL10n.format("detail.overview.tooltip.api_estimate_line", table: "Detail", locale: locale, MetricFormatters.formatCostUsd(cost)))
        }
        if claude.unpricedTokens > 0 {
            lines.append(QuotaL10n.format("detail.overview.tooltip.unpriced_excluded", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(claude.unpricedTokens)))
        }
        return lines.joined(separator: "\n")
    }

    private func agySummaryTooltip(_ tok: AgyTokenHistorySummary?, meta: AntigravityArchiveSummary?) -> String? {
        guard tok != nil || meta != nil else { return nil }
        var lines: [String] = []
        if let tok {
            lines.append(QuotaL10n.format("detail.overview.tooltip.agy_total", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(tok.totals.totalTokens)))
            lines.append(QuotaL10n.format("detail.overview.tooltip.agy_non_cached_thinking", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(tok.totals.nonCachedTotalTokens), MetricFormatters.formatTokensTooltip(tok.totals.thinkingTokens)))
            if let cost = tok.totals.estimatedCostUsd {
                lines.append(QuotaL10n.format("detail.overview.tooltip.api_estimate_line", table: "Detail", locale: locale, MetricFormatters.formatCostUsd(cost)))
            }
            if tok.totals.unpricedTokens > 0 {
                lines.append(QuotaL10n.format("detail.overview.tooltip.unpriced_excluded", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(tok.totals.unpricedTokens)))
            }
        }
        if let meta {
            lines.append(QuotaL10n.format("detail.overview.tooltip.agy_meta", table: "Detail", locale: locale, Int64(meta.totalConversations), Int64(meta.workspaces.count)))
        }
        return lines.joined(separator: "\n")
    }

    private func cursorSummaryTooltip(_ cursor: CursorLocalSummary?) -> String {
        guard let cursor else {
            return QuotaL10n.string("detail.overview.tooltip.cursor_empty", table: "Detail", locale: locale)
        }
        return QuotaL10n.format("detail.overview.tooltip.cursor_counts", table: "Detail", locale: locale, Int64(cursor.composerRecordCount), Int64(cursor.trackingRowCount))
    }

    private func shortOcxSpan(_ report: UsageReport?) -> String {
        guard let report else { return "—" }
        return shortSpanText(ocxSpan(from: report), isUTC: true)
    }

    private func shortSpanText(_ span: DateSpan?, isUTC: Bool) -> String {
        guard let span else { return "—" }
        let today = isUTC
            ? DetailFormatting.utcFullDateFormatter.string(from: Date())
            : DateParsingHelper.localFullDateString(from: Date())
        let s = shortMonthDay(span.start)
        if span.end == today {
            return QuotaL10n.format("detail.common.span_to_present", table: "Detail", locale: locale, s)
        }
        return QuotaL10n.format("detail.common.span_range", table: "Detail", locale: locale, s, shortMonthDay(span.end))
    }

    private func shortMonthDay(_ ymd: String) -> String {
        guard let date = DateParsingHelper.parseYMD(ymd) else { return ymd }
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.calendar = Calendar(identifier: .gregorian)
        style.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        style.locale = locale
        return date.formatted(style)
    }

    private func buildTracks(from snapshot: CoordinatorSnapshot) -> [OverviewGanttTrack] {
        var tracks: [OverviewGanttTrack] = []

        let displayCodex = displayCodexRollout(from: snapshot)
        if snapshot.isSourceVisible(.codex),
           let codexSpan = displayCodex?.span ?? snapshot.codexHistory.value?.span,
           let s = DateParsingHelper.parseYMD(codexSpan.start),
           let e = DateParsingHelper.parseYMD(codexSpan.end) {
            tracks.append(OverviewGanttTrack(
                id: "codex",
                label: DetailSidebarItem.codex.displayTitle(locale: locale),
                start: s,
                end: max(s, e),
                spanText: DetailFormatting.formatSpanBadge(codexSpan, isUTC: false, locale: locale),
                color: .blue
            ))
        }

        if snapshot.isSourceVisible(.claude),
           let claude = snapshot.claudeHistory.value,
           let span = claude.tokenSpan ?? claude.activitySpan,
           let s = DateParsingHelper.parseYMD(span.start),
           let e = DateParsingHelper.parseYMD(span.end) {
            tracks.append(OverviewGanttTrack(
                id: "claude",
                label: DetailSidebarItem.claude.displayTitle(locale: locale),
                start: s,
                end: max(s, e),
                spanText: DetailFormatting.formatSpanBadge(span, isUTC: false, locale: locale),
                color: .orange
            ))
        }

        if snapshot.isSourceVisible(.ocx),
           let ocxAll = snapshot.ocxUsageAll.value,
           let span = ocxSpan(from: ocxAll),
           let s = DateParsingHelper.parseYMD(span.start),
           let e = DateParsingHelper.parseYMD(span.end) {
            tracks.append(OverviewGanttTrack(
                id: "ocx",
                label: DetailSidebarItem.ocx.displayTitle(locale: locale),
                start: s,
                end: max(s, e),
                spanText: DetailFormatting.formatSpanBadge(span, isUTC: true, locale: locale),
                color: .accentColor
            ))
        }

        let agySpans = snapshot.isSourceVisible(.agy)
            ? [snapshot.agyHistory.value?.span, snapshot.agyTokenHistory.value?.span].compactMap { $0 }
            : []
        if let minS = agySpans.map(\.start).min(),
           let maxE = agySpans.map(\.end).max(),
           let s = DateParsingHelper.parseYMD(minS),
           let e = DateParsingHelper.parseYMD(maxE) {
            tracks.append(OverviewGanttTrack(
                id: "agy",
                label: DetailSidebarItem.antigravity.displayTitle(locale: locale),
                start: s,
                end: max(s, e),
                spanText: DetailFormatting.formatSpanBadge(DateSpan(start: minS, end: maxE), isUTC: false, locale: locale),
                color: .purple
            ))
        }

        return tracks
    }

    private func computeBounds(tracks: [OverviewGanttTrack], cutoffDate: Date?) -> (start: Date, end: Date) {
        let feb2026 = DateParsingHelper.parseYMD("2026-02-01") ?? Date()
        let todayUTC = DateParsingHelper.parseYMD(DetailFormatting.utcFullDateFormatter.string(from: Date())) ?? Date()
        var dates: [Date] = [feb2026, todayUTC]
        for track in tracks {
            dates.append(track.start)
            dates.append(track.end)
        }
        if let cutoffDate {
            dates.append(cutoffDate)
        }
        return (dates.min() ?? feb2026, dates.max() ?? todayUTC)
    }

    private func ocxSpan(from report: UsageReport) -> DateSpan? {
        let start = report.days.first?.date
            ?? (report.snapshotWindowStart ?? report.since).map { DetailFormatting.utcFullDateFormatter.string(from: $0) }
        guard let start else { return nil }
        let fallbackEnd = report.snapshotWindowEnd ?? report.until ?? report.generatedAt
        let end = report.days.last?.date ?? DetailFormatting.utcFullDateFormatter.string(from: fallbackEnd)
        return DateSpan(start: start, end: max(start, end))
    }

    private func codexStatsKey(requests: Int, threads: Int) -> String {
        switch (requests == 1, threads == 1) {
        case (true, true): return "detail.overview.tooltip.codex_stats.one_one"
        case (true, false): return "detail.overview.tooltip.codex_stats.one_other"
        case (false, true): return "detail.overview.tooltip.codex_stats.other_one"
        case (false, false): return "detail.overview.tooltip.codex_stats.other_other"
        }
    }
}

private struct OverviewGanttTrack: Identifiable {
    let id: String
    let label: String
    let start: Date
    let end: Date
    let spanText: String
    let color: Color
}
