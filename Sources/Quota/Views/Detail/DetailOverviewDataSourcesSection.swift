import QuotaCore
import SwiftUI

struct DetailOverviewDataSourcesSection: View {
    let store: AppStore
    let report: OverviewReport
    @Environment(\.locale) private var locale

    var body: some View {
        let snapshot = store.snapshot
        let contributions = report.sourceTotals ?? []
        let tracks = buildTracks(from: snapshot)

        if !contributions.isEmpty, store.visibleOverviewSourceFilters().count > 2 {
            DetailCard(reduceTransparency: store.reduceTransparency) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("detail.overview.sources.section", tableName: "Detail", bundle: .module)
                            .font(.headline)
                        Spacer()
                        Text(report.range.localizedTitle).foregroundStyle(.secondary)
                    }
                    .padding(.bottom, 6)
                    ForEach(contributions) { item in
                        if item.id != contributions.first?.id { Divider() }
                        sourceRow(item)
                    }
                }
            }
        }

        if !tracks.isEmpty || snapshot.isSourceVisible(.cursor) {
            DisclosureGroup {
                if !tracks.isEmpty {
                    ganttTimelineCard(snapshot: snapshot, tracks: tracks)
                }
                if snapshot.isSourceVisible(.cursor) {
                    cursorActivity(snapshot)
                }
            } label: {
                Text("detail.overview.coverage.all_time", tableName: "Detail", bundle: .module)
                    .font(.headline)
            }
        }
    }

    private func sourceRow(_ item: SourceUsageTotal) -> some View {
        let target = DetailSidebarItem.target(for: item.source)
        let price = summaryCostText(estimatedCost: item.cost, actualSpend: item.actualSpend, supplementedCost: item.supplement)
        return Button {
            switch item.source {
            case .ocx: store.selectDetailOcxQuery(range: report.range, surface: .all)
            case .codex: store.detailCodexRange = report.range
            case .claude: store.detailClaudeRange = report.range
            case .agy: store.detailAgyRange = report.range
            case .all: store.detailOverviewSourceFilter = .all
            case .claudeDesktop, .splash, .openCode, .pi, .vscode, .ccSwitch: store.detailClientRange = report.range
            }
            store.selectedDetailSidebar = target
        } label: {
            HStack(spacing: 10) {
                if let logo = target.logo {
                    SourceLogoView(logo: logo, size: 16)
                } else {
                    Image(systemName: "desktopcomputer").frame(width: 16)
                }
                Text(item.source.localizedTitle)
                    .font(.body.weight(.medium))
                Spacer(minLength: 4)
                if let requests = item.requests, requests > 0 {
                    let key = requests == 1 ? "detail.common.requests_count.one" : "detail.common.requests_count.other"
                    Text(verbatim: QuotaL10n.format(key, table: "Detail", locale: locale, MetricFormatters.formatTokens(Int64(requests))))
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                Text(verbatim: MetricFormatters.formatTokens(item.tokens))
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 64, alignment: .trailing)
                Group {
                    if item.source == .splash {
                        Text("detail.overview.local", tableName: "Detail", bundle: .module)
                    } else {
                        Text(verbatim: price)
                    }
                }
                .frame(minWidth: 76, alignment: .trailing)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .monospacedDigit()
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverCard(QuotaL10n.format("usage.tooltip.total_tokens", locale: locale, MetricFormatters.formatTokensTooltip(item.tokens)))
    }

    private func cursorActivity(_ snapshot: CoordinatorSnapshot) -> some View {
        let cursor = snapshot.cursorHistory.value
        let offersQuota = store.accounts(for: .other).contains { $0.provider == .cursor }
        return DetailCard(reduceTransparency: store.reduceTransparency) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(DetailSidebarItem.cursor.localizedTitle).font(.headline)
                    if let cursor {
                        Text(verbatim: cursorSummaryTooltip(cursor))
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    store.selectedDetailSidebar = .cursor
                } label: {
                    Text(QuotaL10n.resource(offersQuota ? "detail.overview.view_quota" : "detail.overview.view_activity", table: "Detail"))
                }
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
    private func ganttTimelineCard(snapshot: CoordinatorSnapshot, tracks: [OverviewGanttTrack]) -> some View {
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
                            .accessibilityElement(children: .combine)
                            .hoverCard(historyTooltip(track: track, snapshot: snapshot))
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

    private func historyTooltip(track: OverviewGanttTrack, snapshot: CoordinatorSnapshot) -> String {
        switch track.id {
        case "ocx": ocxSummaryTooltip(snapshot.ocxUsageAll.value) ?? track.spanText
        case "codex": codexSummaryTooltip(displayCodexRollout(from: snapshot), error: snapshot.codexTokenHistory.lastError)
        case "claude" where snapshot.clientHistory?.hasUsage(.claude) != true: claudeSummaryTooltip(snapshot.claudeHistory.value) ?? track.spanText
        case "agy": agySummaryTooltip(snapshot.agyTokenHistory.value, meta: snapshot.agyHistory.value) ?? track.spanText
        default: track.spanText
        }
    }

    private func summaryCostText(estimatedCost: Double?, actualSpend: Double?, supplementedCost: Double) -> String {
        guard let estimatedCost, estimatedCost.isFinite else { return "—" }
        if CostDisplayHelper.isPureActualSpend(totalCost: estimatedCost, actualSpend: actualSpend, supplementedCost: supplementedCost) {
            return MetricFormatters.formatCostUsd(estimatedCost)
        }
        return MetricFormatters.formatEstimatedCostUsd(estimatedCost)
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

        let clients: [(DataSourceKind, Color)] = [
            (.claude, .orange), (.claudeDesktop, .brown), (.openCode, .gray), (.pi, .teal),
            (.vscode, .cyan), (.ccSwitch, .mint)
        ]
        for (kind, color) in clients where snapshot.isSourceVisible(kind) {
            guard let span = snapshot.clientUsageSpan(for: kind),
                  let start = DateParsingHelper.parseYMD(span.start),
                  let end = DateParsingHelper.parseYMD(span.end) else { continue }
            tracks.append(OverviewGanttTrack(
                id: kind.rawValue, label: kind.displayName(locale: locale),
                start: start, end: max(start, end),
                spanText: DetailFormatting.formatSpanBadge(span, isUTC: false, locale: locale),
                color: color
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

        if let days = snapshot.reconciledLocalHistory?.days.keys,
           let first = days.min(), let last = days.max(),
           let start = DateParsingHelper.parseYMD(first), let end = DateParsingHelper.parseYMD(last) {
            tracks.append(OverviewGanttTrack(
                id: "splash", label: "Splash", start: start, end: end,
                spanText: DetailFormatting.formatSpanBadge(DateSpan(start: first, end: last), isUTC: false, locale: locale),
                color: .indigo
            ))
        }
        return tracks
    }

    private func computeBounds(tracks: [OverviewGanttTrack], cutoffDate: Date?) -> (start: Date, end: Date) {
        let todayUTC = DateParsingHelper.parseYMD(DetailFormatting.utcFullDateFormatter.string(from: Date())) ?? Date()
        var dates: [Date] = [todayUTC]
        for track in tracks {
            dates.append(track.start)
            dates.append(track.end)
        }
        if let cutoffDate {
            dates.append(cutoffDate)
        }
        return (dates.min() ?? todayUTC, dates.max() ?? todayUTC)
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
