import QuotaCore
import SwiftUI

struct DetailOverviewDataSourcesSection: View {
    let store: AppStore

    var body: some View {
        let snap = store.snapshot
        let hasAnyVisibleSource = DataSourceKind.allCases.contains { snap.isSourceVisible($0) }

        if hasAnyVisibleSource {
            VStack(alignment: .leading, spacing: 12) {
                Text("数据来源")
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
        let cutoffDisplayText: String? = (snapshot.isSourceVisible(.codex) && snapshot.isSourceVisible(.ocx))
            ? (resolvedCodexCutoff(from: snapshot) ?? snapshot.codexHistory.value?.cutoffDate).map {
                DateParsingHelper.localFullDateString(from: $0)
            }
            : nil
        let cutoffAxisDate = cutoffDisplayText.flatMap { DateParsingHelper.parseYMD($0) }
        let bounds = computeBounds(tracks: tracks, cutoffDate: cutoffAxisDate)
        let span = max(86_400, bounds.end.timeIntervalSince(bounds.start))

        DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("时间覆盖")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if let cutoffDisplayText {
                        Text("Codex / ocx 切分点：\(cutoffDisplayText)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                if tracks.isEmpty {
                    Text("暂无可用时间范围")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ZStack(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(tracks) { track in
                                HStack(spacing: 10) {
                                    Text(track.label)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 82, alignment: .leading)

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

                                    Text(track.spanText)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                        .frame(width: 148, alignment: .trailing)
                                }
                            }
                        }

                        if let cutoffAxisDate, let cutoffDisplayText {
                            let cutoffFrac = max(0, min(1, cutoffAxisDate.timeIntervalSince(bounds.start) / span))
                            GeometryReader { proxy in
                                let leadingOffset: CGFloat = 92
                                let trailingReserve: CGFloat = 158
                                let trackWidth = max(0, proxy.size.width - leadingOffset - trailingReserve)
                                let lineX = leadingOffset + trackWidth * cutoffFrac

                                Rectangle()
                                    .fill(Color.secondary.opacity(0.65))
                                    .frame(width: 1.5, height: proxy.size.height)
                                    .offset(x: lineX)
                                    .hoverCard("Codex / ocx 切分点：\(cutoffDisplayText)")
                            }
                        }
                    }
                    .frame(height: CGFloat(max(1, tracks.count)) * 19)

                    HStack {
                        Text(DetailFormatting.utcYearMonthFormatter.string(from: bounds.start))
                        Spacer()
                        Text(DetailFormatting.utcYearMonthFormatter.string(from: bounds.end))
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .padding(.leading, 92)
                    .padding(.trailing, 158)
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
                    title: "ocx 代理",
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
                    title: "Codex 原生",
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
                    title: "Claude Code",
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
                    title: "Antigravity",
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
                    title: "Grok Build (Cursor)",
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
        title: String,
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
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(spanText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                VStack(alignment: .leading, spacing: 4) {
                    sourceMetricRow(label: "请求", value: requestsText)
                    sourceMetricRow(label: "Token", value: tokensText)
                    sourceMetricRow(label: "API 估算", value: costText)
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

    private func sourceMetricRow(label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value)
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
        var lines = [
            "请求：\(MetricFormatters.formatTokensExact(Int64(s.requests))) 次 · 覆盖 \(MetricFormatters.formatPercent(s.coverageRatio))",
            "总计：\(MetricFormatters.formatTokensTooltip(s.totalTokens))",
            "非缓存：\(s.nonCachedTotalTokens.map { MetricFormatters.formatTokensTooltip($0) } ?? "—")",
            CostDisplayHelper.usageSummaryTooltip(summary: s, includesOcx: true, includesAgy: false)
        ]
        if report.mayBeTruncated {
            lines.append("存在历史截断标志（天数 \(report.days.count)）")
        }
        return lines.joined(separator: "\n")
    }

    private func codexSummaryTooltip(_ rollout: CodexRolloutHistorySummary?, error: SourceError?) -> String {
        if let rollout {
            var lines = [
                "含缓存 \(MetricFormatters.formatTokensTooltip(rollout.totals.totalTokens))",
                "非缓存 \(MetricFormatters.formatTokensTooltip(SaturatingMath.add(rollout.totals.nonCachedInputTokens, rollout.totals.outputTokens)))",
                "请求 \(rollout.totals.requests) 次 · \(rollout.threadCount) 线程"
            ]
            if let cost = rollout.totals.estimatedCostUsd {
                lines.append("API 估算 ~\(MetricFormatters.formatCostUsd(cost)) · 订阅非实付")
            }
            return lines.joined(separator: "\n")
        }
        if case .binaryNotFound(let tool) = error, tool == "zstd" {
            return "未找到 zstd，逐回合数据未进入总览"
        }
        return "逐回合 rollout 统计（切分点之前）"
    }

    private func claudeSummaryTooltip(_ claude: ClaudeArchiveSummary?) -> String? {
        guard let claude else { return nil }
        var lines = [
            "含缓存 \(MetricFormatters.formatTokensTooltip(claude.totalTokensIncludingCache))",
            "非缓存 \(MetricFormatters.formatTokensTooltip(claude.nonCachedTokens))",
            "会话 \(claude.totalSessions) · 消息 \(MetricFormatters.formatTokensExact(Int64(claude.totalMessages)))"
        ]
        if let cost = claude.estimatedCostUsd {
            lines.append("API 估算 ~\(MetricFormatters.formatCostUsd(cost)) · 订阅非实付")
        }
        if claude.unpricedTokens > 0 {
            lines.append("未定价模型 \(MetricFormatters.formatTokensTooltip(claude.unpricedTokens))（未计入）")
        }
        return lines.joined(separator: "\n")
    }

    private func agySummaryTooltip(_ tok: AgyTokenHistorySummary?, meta: AntigravityArchiveSummary?) -> String? {
        guard tok != nil || meta != nil else { return nil }
        var lines: [String] = []
        if let tok {
            lines.append("总 Token \(MetricFormatters.formatTokensTooltip(tok.totals.totalTokens))")
            lines.append("非缓存 \(MetricFormatters.formatTokensTooltip(tok.totals.nonCachedTotalTokens)) · 思考 \(MetricFormatters.formatTokensTooltip(tok.totals.thinkingTokens))")
            if let cost = tok.totals.estimatedCostUsd {
                lines.append("API 估算 ~\(MetricFormatters.formatCostUsd(cost)) · 订阅非实付")
            }
            if tok.totals.unpricedTokens > 0 {
                lines.append("未定价模型 \(MetricFormatters.formatTokensTooltip(tok.totals.unpricedTokens))（未计入）")
            }
        }
        if let meta {
            lines.append("对话 \(meta.totalConversations) · 工作区 \(meta.workspaces.count)")
        }
        return lines.joined(separator: "\n")
    }

    private func cursorSummaryTooltip(_ cursor: CursorLocalSummary?) -> String {
        guard let cursor else { return "暂无本地记录" }
        return "Composer 记录：\(cursor.composerRecordCount)\nAI 代码追踪：\(cursor.trackingRowCount)"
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
            return "\(s) 至今"
        }
        return "\(s) – \(shortMonthDay(span.end))"
    }

    private func shortMonthDay(_ ymd: String) -> String {
        ymd.count == 10 ? String(ymd.dropFirst(5)) : ymd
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
                label: "Codex 原生",
                start: s,
                end: max(s, e),
                spanText: DetailFormatting.formatSpanBadge(codexSpan, isUTC: false),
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
                label: "Claude Code",
                start: s,
                end: max(s, e),
                spanText: DetailFormatting.formatSpanBadge(span, isUTC: false),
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
                label: "ocx 代理",
                start: s,
                end: max(s, e),
                spanText: DetailFormatting.formatSpanBadge(span, isUTC: true),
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
                label: "Antigravity",
                start: s,
                end: max(s, e),
                spanText: DetailFormatting.formatSpanBadge(DateSpan(start: minS, end: maxE), isUTC: false),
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
}

private struct OverviewGanttTrack: Identifiable {
    let id: String
    let label: String
    let start: Date
    let end: Date
    let spanText: String
    let color: Color
}
