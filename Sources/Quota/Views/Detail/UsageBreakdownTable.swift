import QuotaCore
import QuotaDesign
import QuotaShared
import SwiftUI

struct UsageBreakdownTable: View {
    let rows: [OverviewTableItem]
    let tab: OverviewBreakdownTab
    let width: CGFloat
    let available: BreakdownColumnVisibility
    let showLogos: Bool
    let filtered: Bool
    @Binding var sortOrder: [KeyPathComparator<OverviewTableItem>]
    let canExpand: (OverviewTableItem) -> Bool
    let expanded: (OverviewTableItem) -> Bool
    let toggle: (OverviewTableItem) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hoverAnchor = HoverCardAnchorBox()

    private var metrics: UsageTableMetrics { UsageTableMetrics(locale: locale) }
    private var compact: Bool { width < 900 }
    private var inset: CGFloat { compact ? 5 : 12 }
    private var rowHeight: CGFloat { compact ? 52 : 60 }
    private var headerHeight: CGFloat { compact ? 31 : 36 }
    private var primarySize: CGFloat { compact ? 11.5 : 13 }
    private var secondarySize: CGFloat { compact ? 10 : 11.5 }
    private var separator: Color { Color.primary.opacity(contrast == .increased ? 0.25 : 0.1) }

    private var columns: [UsageTableColumn] {
        UsageTableColumn.allCases.filter { column in
            if tab == .models { return true }
            switch column {
            case .name, .tokens, .price: return true
            case .requests:
                return available.showRequests || available.showMeasuredRequests
                    || rows.contains { $0.requestEvidence != .unavailable || $0.meteredCount != nil }
            case .split: return rows.contains { $0.tokenSplit != nil }
            case .speed: return available.showThroughput
            case .cache:
                return available.showCacheHitRate || rows.contains { $0.cacheReadTokens != nil || $0.cacheWriteTokens != nil }
            }
        }
    }

    var body: some View {
        let layout = UsageTableLayout(width: width, columns: columns)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(layout.columns, id: \.self) { column in
                    header(column, width: layout.width(for: column))
                }
                if layout.moreWidth > 0 {
                    overflowSortMenu(layout.overflow)
                        .frame(width: layout.moreWidth, height: headerHeight)
                }
            }
            .overlay(alignment: .bottom) { separator.frame(height: 1) }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                    cells(for: row, layout: layout)
                        .frame(height: rowHeight)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(Text(verbatim: row.sortName))
                        .modifier(UsageRowHighlight(isChild: row.isChild))
                        .overlay(alignment: .bottom) { separator.frame(height: 0.75) }
                }
            }
            .frame(height: rowHeight * CGFloat(rows.count), alignment: .top)
        }
        .hoverCardAnchor(hoverAnchor)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cells(for row: OverviewTableItem, layout: UsageTableLayout) -> some View {
        HStack(spacing: 0) {
            ForEach(layout.columns, id: \.self) { column in
                let size = layout.width(for: column)
                cell(row, column: column, anchor: hoverAnchor)
                    .padding(.horizontal, inset)
                    .frame(width: size, height: rowHeight, alignment: column == .name ? .leading : .trailing)
                    .overlay(alignment: .trailing) {
                        if column == .name { separator.frame(width: 1) }
                    }
            }
            if layout.moreWidth > 0 {
                UsageMetricsButton(name: row.fullName) {
                    metricDetails(row, columns: layout.overflow)
                }
                .frame(width: layout.moreWidth, height: rowHeight)
            }
        }
    }

    private func metricDetails(_ row: OverviewTableItem, columns: [UsageTableColumn]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: row.fullName)
                .font(.headline)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            ForEach(columns, id: \.self) { column in
                HStack(spacing: 12) {
                    Text(verbatim: metricLabel(row, column: column))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .accessibilityHidden(true)
                    cell(row, column: column)
                }
            }
        }
        .font(.callout)
        .frame(width: 284)
        .padding(16)
    }

    private func title(_ column: UsageTableColumn) -> String {
        let key: String
        switch column {
        case .name:
            switch tab {
            case .models, .families: key = "detail.usage.model"
            case .providers: key = "detail.usage.provider"
            case .accounts: key = "detail.usage.account"
            case .apps: key = "detail.usage.app"
            }
        case .tokens: key = "detail.report.table.col.tokens"
        case .price: key = "detail.usage.price"
        case .requests: key = "detail.report.table.col.requests"
        case .split: key = "detail.usage.split"
        case .speed: key = "detail.report.table.col.output_speed"
        case .cache: key = "detail.report.table.col.hit_rate"
        }
        return localized(key)
    }

    private func localized(_ key: String) -> String {
        QuotaL10n.string(key, table: "Detail", locale: locale)
    }

    private typealias Sorter = KeyPathComparator<OverviewTableItem>

    private struct SortChoice {
        let label: String
        let sorter: Sorter

        init(_ label: String, _ sorter: Sorter) {
            self.label = label
            self.sorter = sorter
        }
    }

    private func sortChoices(_ column: UsageTableColumn) -> [SortChoice] {
        let label = title(column)
        let descending = NilLastOptionalDoubleComparator(order: .reverse)
        switch column {
        case .name: return [SortChoice(label, Sorter(\.sortName))]
        case .tokens: return [SortChoice(label, Sorter(\.totalTokens, order: .reverse))]
        case .price: return [SortChoice(label, Sorter(\.price.sortValue, comparator: descending))]
        case .requests:
            let total = SortChoice(label, Sorter(\.sortableRequests, comparator: descending))
            let metered = SortChoice(localized("detail.report.table.col.metered"), Sorter(\.sortableMetered, comparator: descending))
            let hasMetered = available.showMeasuredRequests || rows.contains { $0.meteredCount != nil }
            return hasMetered || isSorted(metered) ? [total, metered] : [total]
        case .split:
            return [
                SortChoice(localized("detail.usage.input"), Sorter(\.sortableInput, comparator: descending)),
                SortChoice(localized("detail.usage.output"), Sorter(\.sortableOutput, comparator: descending))
            ]
        case .speed: return [SortChoice(label, Sorter(\.throughputTokensPerSec, comparator: descending))]
        case .cache: return [SortChoice(label, Sorter(\.cacheHitRate, comparator: descending))]
        }
    }

    private func isSorted(_ choice: SortChoice) -> Bool {
        sortOrder.first?.keyPath == choice.sorter.keyPath
    }

    private func sort(_ choice: SortChoice) {
        var next = choice.sorter
        if isSorted(choice) {
            next.order = sortOrder.first?.order == .reverse ? .forward : .reverse
        }
        sortOrder = [next]
    }

    private var direction: String {
        localized(sortOrder.first?.order == .reverse ? "detail.usage.descending" : "detail.usage.ascending")
    }

    private func sortLabel(_ choice: SortChoice) -> String {
        QuotaL10n.format("detail.usage.sort", table: "Detail", locale: locale, choice.label)
    }

    private func header(_ column: UsageTableColumn, width: CGFloat) -> some View {
        let options = sortChoices(column)
        let active = options.first { isSorted($0) }
        let choice = active ?? options[0]
        let descending = sortOrder.first?.order == .reverse
        let metered = choice.sorter.keyPath == \OverviewTableItem.sortableMetered
        return Button { sort(choice) } label: {
            VStack(alignment: .trailing, spacing: 0) {
                HStack(spacing: 3) {
                    if active != nil, column != .name, !metered { sortIndicator(descending: descending) }
                    if column == .split, active != nil {
                        Text(verbatim: options[0].label).underline(isSorted(options[0]))
                        Text(verbatim: "/")
                        Text(verbatim: options[1].label).underline(isSorted(options[1]))
                    } else {
                        Text(verbatim: title(column))
                    }
                    if active != nil, column == .name { sortIndicator(descending: descending) }
                }
                .font(.system(size: compact ? 11 : 12, weight: .medium))
                .minimumScaleFactor(0.84)
                if metered {
                    HStack(spacing: 3) {
                        sortIndicator(descending: descending)
                        secondary(choice.label)
                    }
                } else if column == .tokens, filtered {
                    secondary(localized("detail.report.table.col.of_total"))
                }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, inset)
            .frame(width: width, height: headerHeight, alignment: column == .name ? .leading : .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: sortLabel(choice)))
        .accessibilityValue(Text(verbatim: active != nil ? direction : ""))
        .contextMenu {
            if options.count > 1 { sortButtons(options) }
        }
        .accessibilityActions {
            sortButtons(options.filter { $0.sorter.keyPath != choice.sorter.keyPath })
        }
    }

    private func sortButtons(_ options: [SortChoice]) -> some View {
        ForEach(options, id: \.label) { option in
            Button { sort(option) } label: {
                if isSorted(option) {
                    Label {
                        Text(verbatim: sortLabel(option))
                    } icon: {
                        Image(systemName: sortOrder.first?.order == .reverse ? "arrow.down" : "arrow.up")
                    }
                } else {
                    Text(verbatim: sortLabel(option))
                }
            }
        }
    }

    private func overflowSortMenu(_ columns: [UsageTableColumn]) -> some View {
        let options = columns.flatMap { sortChoices($0) }
        let active = options.first { isSorted($0) }
        let label = localized("detail.usage.sort_more")
        let value = active.map { $0.label + ", " + direction } ?? ""
        return Menu {
            sortButtons(options)
        } label: {
            Image(systemName: active == nil ? "arrow.up.arrow.down" : (sortOrder.first?.order == .reverse ? "arrow.down" : "arrow.up"))
                .foregroundStyle(active == nil ? Color.secondary : Color.primary)
                .frame(width: 26, height: 24)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: value))
        .hoverCard(value.isEmpty ? label : value, anchor: hoverAnchor)
    }

    private func sortIndicator(descending: Bool) -> some View {
        Image(systemName: descending ? "chevron.down" : "chevron.up")
            .font(.system(size: 8, weight: .semibold))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func cell(_ row: OverviewTableItem, column: UsageTableColumn, anchor: HoverCardAnchorBox? = nil) -> some View {
        if column == .name {
            if canExpand(row) {
                Button { toggle(row) } label: { nameCell(row, anchor: anchor) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: row.fullName))
                    .accessibilityValue(Text(verbatim: localized(
                        expanded(row) ? "detail.usage.expanded" : "detail.usage.collapsed"
                    )))
                    .accessibilityHint(Text(verbatim: localized(
                        expanded(row) ? "detail.usage.collapse" : "detail.usage.expand"
                    )))
            } else {
                nameCell(row, anchor: anchor)
            }
        } else {
            metricCell(row, column: column, anchor: anchor)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func nameCell(_ row: OverviewTableItem, anchor: HoverCardAnchorBox?) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: row.sortName)
                    .font(.system(size: primarySize, weight: .medium, design: row.modelIdentifier != nil && !row.isChild ? .monospaced : .default))
                    .lineLimit(compact ? 2 : 1)
                    .multilineTextAlignment(.leading)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.87)
                if let caption = row.caption {
                    HStack(spacing: 4) {
                        brand(row)
                        if row.children.count > 1 {
                            ViewThatFits(in: .horizontal) {
                                Text(verbatim: caption).fixedSize()
                                Text(QuotaL10n.resource(
                                    "usage.models.source_count", defaultValue: "\(Int64(row.children.count)) sources"
                                ))
                            }
                        } else {
                            Text(verbatim: caption)
                        }
                    }
                    .font(.system(size: secondarySize))
                    .foregroundStyle(.secondary)
                    .truncationMode(.middle)
                }
            }
            if canExpand(row) {
                Spacer(minLength: 0)
                Image(systemName: expanded(row) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, row.isChild ? 10 : 0)
        .frame(maxWidth: .infinity, minHeight: rowHeight - 4, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: row.fullName))
        .hoverCard(breakdownNameTooltip(for: row), anchor: anchor)
    }

    @ViewBuilder
    private func brand(_ row: OverviewTableItem) -> some View {
        if let service = row.service {
            QuotaServiceMark(service, size: 12)
        } else if showLogos, let logo = SourceLogo.from(logoKey: row.logoKey) {
            SourceLogoView(logo: logo, size: 12)
        } else if let family = row.family {
            ModelBrandMark(family, size: 12)
        }
    }

    private struct Reading {
        let value: String
        var caption: String?
        var spoken: String?
        var tooltip: String?
    }

    private func metricLabel(_ row: OverviewTableItem, column: UsageTableColumn) -> String {
        column == .price && row.isActualSpend
            ? QuotaL10n.string("usage.cost.actual_spend", locale: locale) : title(column)
    }

    @ViewBuilder
    private func metricCell(_ row: OverviewTableItem, column: UsageTableColumn, anchor: HoverCardAnchorBox?) -> some View {
        let reading = reading(row, column: column)
        let value = reading.value == "—" ? localized("detail.usage.unavailable") : reading.value
        let spoken = reading.spoken ?? [value, reading.caption].compactMap { $0 }.joined(separator: ", ")
        let content = VStack(alignment: .trailing, spacing: 3) {
            number(reading.value)
            if let caption = reading.caption {
                if column == .tokens {
                    HStack(spacing: compact ? 4 : 9) {
                        shareBar(row.shareRatio)
                        secondary(caption).fixedSize()
                    }
                } else {
                    secondary(caption)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: metricLabel(row, column: column)))
        .accessibilityValue(Text(verbatim: spoken))
        if let tooltip = reading.tooltip {
            content.hoverCard(tooltip, anchor: anchor)
        } else {
            content
        }
    }

    private func reading(_ row: OverviewTableItem, column: UsageTableColumn) -> Reading {
        switch column {
        case .name:
            return Reading(value: row.fullName)
        case .tokens:
            guard row.tableFields.contains(.tokens) else { return Reading(value: "—") }
            let share = metrics.share(row.shareRatio)
            let context = QuotaL10n.format("detail.usage.share_of_total", table: "Detail", locale: locale, share)
            let exact = MetricFormatters.formatTokensExact(row.totalTokens)
            return Reading(
                value: metrics.tokens(row.totalTokens), caption: share, spoken: exact + ", " + context,
                tooltip: row.tokenTooltip + "\n" + context
            )
        case .price:
            return costReading(row)
        case .requests:
            let known: String
            switch row.requestEvidence {
            case .unavailable: known = localized("detail.usage.unavailable")
            case .partial: known = QuotaL10n.format("usage.requests.known_count", locale: locale, String(row.requests))
            case .complete: known = String(row.requests)
            }
            let metered = QuotaL10n.format(
                "detail.usage.metered", table: "Detail", locale: locale, row.meteredCount.map { String($0) } ?? "—"
            )
            return Reading(value: requests(row.requests, row), caption: metered, spoken: known + ", " + metered)
        case .split:
            guard let split = row.tokenSplit else { return Reading(value: "—") }
            let detail = QuotaL10n.format(
                "detail.usage.split_help", table: "Detail", locale: locale,
                MetricFormatters.formatTokensExact(split.input), MetricFormatters.formatTokensExact(split.output)
            )
            return Reading(
                value: metrics.tokens(split.input) + " / " + metrics.tokens(split.output), spoken: detail, tooltip: detail
            )
        case .speed:
            return Reading(value: metrics.speed(row.throughputTokensPerSec), tooltip: localized("detail.report.stats.includes_ttft"))
        case .cache:
            let hasCounts = row.cacheReadTokens != nil || row.cacheWriteTokens != nil
            let caption = hasCounts ? QuotaL10n.format(
                compact ? "detail.usage.cache_short" : "detail.usage.cache", table: "Detail", locale: locale,
                row.cacheReadTokens.map(metrics.tokens) ?? "—", row.cacheWriteTokens.map(metrics.tokens) ?? "—"
            ) : nil
            return Reading(
                value: MetricFormatters.formatPercent(row.cacheHitRate), caption: caption,
                tooltip: Self.cacheHitRateTooltip(for: row, locale: locale)
            )
        }
    }

    private func number(_ value: String) -> some View {
        Text(verbatim: value)
            .font(.system(size: primarySize, design: .monospaced))
            .foregroundStyle(value == "—" ? .tertiary : .primary)
            .minimumScaleFactor(0.78)
    }

    private func secondary(_ value: String) -> some View {
        Text(verbatim: value)
            .font(.system(size: secondarySize))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .minimumScaleFactor(0.8)
    }

    private func requests(_ count: Int, _ row: OverviewTableItem) -> String {
        guard row.requestEvidence != .unavailable else { return "—" }
        return (row.requestEvidence == .partial ? "≥" : "") + String(count)
    }

    private func shareBar(_ ratio: Double) -> some View {
        let clamped = ratio.isFinite ? min(max(ratio, 0), 1) : 0
        return GeometryReader { proxy in
            Capsule()
                .fill(Color.primary.opacity(0.07))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.72))
                        .frame(width: clamped == 0 ? 0 : min(proxy.size.width, max(2, proxy.size.width * clamped)))
                }
        }
        .frame(maxWidth: 68, minHeight: 5, maxHeight: 5)
        .accessibilityHidden(true)
    }

    private func costReading(_ row: OverviewTableItem) -> Reading {
        if row.price == .free {
            return Reading(
                value: QuotaL10n.string("usage.cost.free", locale: locale),
                tooltip: QuotaL10n.string("usage.cost_tooltip.free_model", locale: locale)
            )
        }
        let actual = row.isActualSpend
        let amount = metrics.price(row.estimatedCostUsd, exact: actual || row.isFree)
        let value = actual ? QuotaL10n.format("usage.cost.actual_amount", locale: locale, amount) : amount
        let caption: String?
        if row.excludedRequests > 0 {
            if compact {
                caption = QuotaL10n.format(
                    "detail.usage.excluded_short", table: "Detail", locale: locale, String(row.excludedRequests)
                )
            } else {
                let excluded = QuotaL10n.resource(
                    "detail.usage.excluded", defaultValue: "(\(Int64(row.excludedRequests)) requests excluded)", table: "Detail"
                )
                caption = AppLocalization.string(excluded, locale: locale)
            }
        } else if row.unpricedTokens > 0 {
            caption = QuotaL10n.format("detail.usage.unpriced", table: "Detail", locale: locale, metrics.tokens(row.unpricedTokens))
        } else {
            caption = nil
        }
        let tooltip = CostDisplayHelper.modelCostTooltip(
            totalCost: row.estimatedCostUsd, supplementedCost: row.supplementedCostUsd,
            actualSpend: row.actualSpendUsd, unpricedTokens: row.unpricedTokens,
            isFree: row.isFree, excludedRequests: row.excludedRequests, locale: locale
        )
        let spoken = actual ? [amount, caption].compactMap { $0 }.joined(separator: ", ") : nil
        return Reading(value: value, caption: caption, spoken: spoken, tooltip: tooltip)
    }

    private func breakdownNameTooltip(for row: OverviewTableItem) -> String {
        var lines: [String] = [row.displayName]
        if let subtitle = row.subtitle, !subtitle.isEmpty, subtitle != row.displayName {
            lines.append(QuotaL10n.format("detail.report.breakdown.tooltip.identifier", table: "Detail", locale: locale, subtitle))
        }
        if row.isAmbiguous {
            lines.append(QuotaL10n.string("detail.report.breakdown.tooltip.ambiguous", table: "Detail", locale: locale))
        }
        if row.requestEvidence == .partial {
            lines.append(QuotaL10n.format("usage.requests.known_count", locale: locale, MetricFormatters.formatTokensExact(Int64(row.requests))))
            lines.append(QuotaL10n.format("usage.tooltip.total_tokens", locale: locale, row.tokenTooltip))
        } else if row.requestEvidence == .unavailable {
            lines.append(QuotaL10n.format("detail.report.breakdown.tooltip.tokens_only", table: "Detail", locale: locale, row.tokenTooltip))
        } else {
            let key = row.requests == 1 ? "detail.report.breakdown.tooltip.req_tokens.one" : "detail.report.breakdown.tooltip.req_tokens.other"
            lines.append(QuotaL10n.format(key, table: "Detail", locale: locale, MetricFormatters.formatTokensExact(Int64(row.requests)), row.tokenTooltip))
        }
        if !row.isChild && !row.children.isEmpty {
            lines.append(QuotaL10n.string("detail.report.breakdown.tooltip.sources_header", table: "Detail", locale: locale))
            for src in row.children {
                if src.requestEvidence == .unavailable {
                    lines.append("• " + QuotaL10n.format("detail.report.breakdown.tooltip.src_tokens", table: "Detail", locale: locale, src.displayName, src.tokenTooltip))
                } else {
                    let key = src.requests == 1 ? "detail.report.breakdown.tooltip.src_req_tokens.one" : "detail.report.breakdown.tooltip.src_req_tokens.other"
                    lines.append("• " + QuotaL10n.format(key, table: "Detail", locale: locale, src.displayName, MetricFormatters.formatTokensExact(Int64(src.requests)), src.tokenTooltip))
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func cacheHitRateTooltip(for row: OverviewTableItem, locale: Locale) -> String {
        let reads = row.cacheReadTokens.map(MetricFormatters.formatTokensTooltip) ?? "—"
        let writes = row.cacheWriteTokens.map(MetricFormatters.formatTokensTooltip) ?? "—"
        let observedText = row.cacheObservedInputTokens
            .flatMap { $0 > 0 ? MetricFormatters.formatTokensTooltip($0) : nil }
            ?? "—"
        var lines = [
            QuotaL10n.format("detail.report.breakdown.tooltip.cache_read", table: "Detail", locale: locale, reads),
            QuotaL10n.format("usage.tooltip.cache_write", locale: locale, writes),
            QuotaL10n.format("detail.report.breakdown.tooltip.observed_input", table: "Detail", locale: locale, observedText)
        ]
        if let observed = row.cacheObservedInputTokens, observed > 0, row.cacheReadTokens != row.observedCacheReadTokens {
            let numerator = MetricFormatters.formatTokensExact(row.observedCacheReadTokens)
            let denominator = MetricFormatters.formatTokensExact(observed)
            lines.append(QuotaL10n.format(
                "detail.report.metric.cache_hit_line", table: "Detail", locale: locale, numerator + " / " + denominator
            ))
        }
        return lines.joined(separator: "\n")
    }
}

private struct UsageRowHighlight: ViewModifier {
    let isChild: Bool
    @State private var hovered = false

    private var opacity: Double {
        if hovered { return 0.045 }
        return isChild ? 0.024 : 0
    }

    func body(content: Content) -> some View {
        content
            .background(Color.primary.opacity(opacity))
            .onHover { inside in hovered = inside }
            .onDisappear { hovered = false }
    }
}

private struct UsageMetricsButton<Details: View>: View {
    let name: String
    let details: () -> Details
    @State private var presented = false

    var body: some View {
        Button { presented.toggle() } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(QuotaL10n.resource(
            "detail.report.metrics_for", defaultValue: "Metrics for \(name)", table: "Detail"
        )))
        .popover(isPresented: $presented) { details() }
    }
}

struct OverviewTableItem: Identifiable {
    let id: String
    let displayName: String
    let subtitle: String?
    let modelIdentifier: String?
    let providerLabel: String?
    let tokenSplit: UsageTokenSplit?
    let family: ModelFamily?
    let service: QuotaService?
    let logoKey: String?
    let isAmbiguous: Bool
    let isFree: Bool
    let shareRatio: Double
    let totalTokens: Int64
    let tableFields: UsageTableFields
    let cacheReadTokens: Int64?
    let cacheWriteTokens: Int64?
    let observedCacheReadTokens: Int64
    let cacheObservedInputTokens: Int64?
    let cacheHitRate: Double?
    let estimatedCostUsd: Double?
    let supplementedCostUsd: Double
    let actualSpendUsd: Double?
    let unpricedTokens: Int64
    let excludedRequests: Int
    let requests: Int
    let meteredCount: Int?
    let throughputTokensPerSec: Double?
    let isChild: Bool
    let children: [OverviewTableItem]

    var sortName: String { isChild ? providerLabel ?? displayName : modelIdentifier ?? displayName }
    var caption: String? {
        let text = isChild ? modelIdentifier : providerLabel ?? subtitle
        guard let text, !text.isEmpty, text != sortName else { return nil }
        return text
    }
    var fullName: String { caption.map { sortName + " · " + $0 } ?? sortName }
    var sortableInput: Double? { tokenSplit.map { Double($0.input) } }
    var sortableOutput: Double? { tokenSplit.map { Double($0.output) } }
    var sortableRequests: Double? { requestEvidence == .unavailable ? nil : Double(requests) }
    var requestEvidence: RequestEvidence { tableFields.requestEvidence(for: requests) }
    var tokenTooltip: String {
        tableFields.contains(.tokens) ? MetricFormatters.formatTokensTooltip(totalTokens) : "—"
    }
    var price: UsageTablePrice { UsageTablePrice(dollars: estimatedCostUsd, isFree: isFree) }
    var sortableMetered: Double? { meteredCount.map { Double($0) } }
    var isActualSpend: Bool {
        CostDisplayHelper.isPureActualSpend(
            totalCost: estimatedCostUsd, actualSpend: actualSpendUsd, supplementedCost: supplementedCostUsd
        )
    }

    func matchesSelf(query: String) -> Bool {
        displayName.localizedCaseInsensitiveContains(query)
            || (subtitle?.localizedCaseInsensitiveContains(query) ?? false)
            || (modelIdentifier?.localizedCaseInsensitiveContains(query) ?? false)
            || (providerLabel?.localizedCaseInsensitiveContains(query) ?? false)
    }

    func matchingChildren(query: String) -> [OverviewTableItem] {
        children.filter { $0.matchesSelf(query: query) }
    }

    static func make(
        from row: OverviewBreakdownRow,
        sortOrder: [KeyPathComparator<OverviewTableItem>],
        locale: Locale
    ) -> OverviewTableItem {
        let childItems = row.sources.map { src in
            OverviewTableItem(
                id: src.id,
                displayName: QuotaL10n.sanitizeDisplay(src.localizedDisplayName(locale: locale), locale: locale),
                subtitle: nil,
                modelIdentifier: QuotaL10n.sanitizeDisplay(src.localizedCanonicalModel(locale: locale), locale: locale),
                providerLabel: QuotaL10n.sanitizeDisplay(src.localizedProviderTitle(locale: locale), locale: locale),
                tokenSplit: src.tokenSplit,
                family: row.family,
                service: QuotaService.resolve(src.providerKey),
                logoKey: nil,
                isAmbiguous: false,
                isFree: src.isFree,
                shareRatio: src.shareRatio,
                totalTokens: src.totalTokens,
                tableFields: src.tableFields,
                cacheReadTokens: src.tableFields.contains(.cacheRead) ? src.totalCacheReadTokens : nil,
                cacheWriteTokens: src.tableFields.contains(.cacheWrite) ? src.cacheWriteTokens : nil,
                observedCacheReadTokens: src.cacheReadTokens,
                cacheObservedInputTokens: src.cacheObservedInputTokens,
                cacheHitRate: src.cacheHitRate,
                estimatedCostUsd: src.estimatedCostUsd,
                supplementedCostUsd: src.supplementedCostUsd,
                actualSpendUsd: src.actualSpendUsd,
                unpricedTokens: src.unpricedTokens,
                excludedRequests: src.excludedRequests,
                requests: src.requests,
                meteredCount: src.tableFields.contains(.metered) ? src.measuredRequests : nil,
                throughputTokensPerSec: src.throughputTokensPerSec,
                isChild: true,
                children: []
            )
        }
        .sorted(using: sortOrder)

        var seenProviders = Set<String>()
        let providers = row.sources.compactMap { source -> String? in
            let title = QuotaL10n.sanitizeDisplay(source.localizedProviderTitle(locale: locale), locale: locale)
            return seenProviders.insert(title).inserted ? title : nil
        }.joined(separator: " · ")
        return OverviewTableItem(
            id: row.id,
            displayName: QuotaL10n.sanitizeDisplay(row.localizedDisplayName(locale: locale), locale: locale),
            subtitle: row.localizedSubtitle(locale: locale).map { QuotaL10n.sanitizeDisplay($0, locale: locale) },
            modelIdentifier: row.id.hasPrefix("model:") && !row.isUnclassified
                ? QuotaL10n.sanitizeDisplay(row.key, locale: locale) : nil,
            providerLabel: row.id.hasPrefix("model:") ? providers : nil,
            tokenSplit: row.tokenSplit,
            family: row.family,
            service: row.id.hasPrefix("provider:") ? QuotaService.resolve(row.key) : nil,
            logoKey: row.logoKey,
            isAmbiguous: row.isAmbiguous,
            isFree: row.isFree,
            shareRatio: row.shareRatio,
            totalTokens: row.totalTokens,
            tableFields: row.tableFields,
            cacheReadTokens: row.tableFields.contains(.cacheRead) ? row.totalCacheReadTokens : nil,
            cacheWriteTokens: row.tableFields.contains(.cacheWrite) ? row.cacheWriteTokens : nil,
            observedCacheReadTokens: row.cacheReadTokens,
            cacheObservedInputTokens: row.cacheObservedInputTokens,
            cacheHitRate: row.cacheHitRate,
            estimatedCostUsd: row.estimatedCostUsd,
            supplementedCostUsd: row.supplementedCostUsd,
            actualSpendUsd: row.actualSpendUsd,
            unpricedTokens: row.unpricedTokens,
            excludedRequests: row.excludedRequests,
            requests: row.requests,
            meteredCount: row.tableFields.contains(.metered) ? row.measuredRequests : nil,
            throughputTokensPerSec: row.throughputTokensPerSec,
            isChild: false,
            children: childItems
        )
    }
}
