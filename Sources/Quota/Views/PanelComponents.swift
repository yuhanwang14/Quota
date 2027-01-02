import AppKit
import QuotaCore
import QuotaDesign
import SwiftUI

enum PanelMetrics {
    static let panelWidth: CGFloat = 360
    static let outerCornerRadius: CGFloat = 20
    static let cardCornerRadius = QuotaStyle.compactRadius
    static let outerPadding: CGFloat = 14
    static let groupSpacing: CGFloat = 14
    static let rowSpacing = QuotaStyle.small
    static let labelBarSpacing: CGFloat = 6
    static let footerHeight: CGFloat = 36
    static let thresholdEpsilon: Double = 1e-9

    static func cardFillOpacity(reduceTransparency: Bool) -> Double {
        reduceTransparency ? 0.08 : 0.045
    }

    static func trackFillOpacity(reduceTransparency: Bool) -> Double {
        reduceTransparency ? 0.18 : 0.10
    }
}

extension OverviewHeatmapModel {
    func day(at location: CGPoint, pitch: CGFloat) -> OverviewDayPoint? {
        guard pitch > 0 else { return nil }
        let rawColumn = floor(Double(location.x) / Double(pitch))
        let rawRow = floor(Double(location.y) / Double(pitch))
        guard rawColumn.isFinite, rawRow.isFinite,
              rawColumn >= 0, rawColumn < Double(weeks.count),
              rawRow >= 0, rawRow < 7 else {
            return nil
        }
        return weeks[Int(rawColumn)].cells[Int(rawRow)].inspectedDay
    }

    func cellPosition(of date: String) -> (column: Int, row: Int)? {
        for (column, week) in weeks.enumerated() {
            if let row = week.cells.firstIndex(where: { $0.inWindow && $0.date == date }) {
                return (column, row)
            }
        }
        return nil
    }
}

struct TonalCard<Content: View>: View {
    let reduceTransparency: Bool
    var padding: EdgeInsets = EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: PanelMetrics.cardCornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(PanelMetrics.cardFillOpacity(reduceTransparency: reduceTransparency)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: PanelMetrics.cardCornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
    }
}

struct HairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 0.5)
    }
}

struct QuotaProgressBar: View {
    let metric: QuotaMetric
    let alertLevel: MenuBarAlertLevel
    let direction: QuotaDisplayDirection
    let autoSwitchUsedThreshold: Double?
    let reduceTransparency: Bool
    var height: CGFloat = 6
    var brand: Color = .accentColor

    var body: some View {
        let displayFrac = min(max(metric.displayFraction(for: direction) ?? 0, 0), 1)

        GeometryReader { proxy in
            let width = max(0, proxy.size.width)
            let fillWidth = displayFrac > 0 ? max(height, width * displayFrac) : 0

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(PanelMetrics.trackFillOpacity(reduceTransparency: reduceTransparency)))
                    .frame(height: height)

                if fillWidth > 0 {
                    Capsule(style: .continuous)
                        .fill(fillColor)
                        .frame(width: min(width, fillWidth), height: height)
                }

                if let threshold = autoSwitchUsedThreshold {
                    let tickFraction = (direction == .remaining)
                        ? min(max(1.0 - threshold, 0), 1)
                        : min(max(threshold, 0), 1)
                    let tickX = min(max(0, width * tickFraction), max(0, width - 1))
                    Rectangle()
                        .fill(Color.primary.opacity(0.65))
                        .frame(width: 1, height: 10)
                        .offset(x: tickX)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: 10)
    }

    var fillColor: Color {
        switch alertLevel {
        case .red: .red
        case .amber: .orange
        case .none: brand
        }
    }
}

struct StatusAlertSymbol: View {
    let alertLevel: MenuBarAlertLevel
    let isAbnormal: Bool
    let differentiateWithoutColor: Bool

    var symbol: (name: String, color: Color, label: LocalizedStringKey)? {
        guard differentiateWithoutColor else { return nil }
        switch alertLevel {
        case .red:
            return ("exclamationmark.octagon.fill", .red, "accessibility.quota_critical")
        case .amber:
            return ("exclamationmark.triangle.fill", .orange, "accessibility.quota_low")
        case .none where isAbnormal:
            return ("exclamationmark.circle.fill", .orange, "accessibility.account_abnormal")
        case .none:
            return nil
        }
    }

    var body: some View {
        if let symbol {
            Image(systemName: symbol.name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(symbol.color)
                .accessibilityLabel(Text(symbol.label, bundle: .module))
        }
    }
}

struct SourceInlineBanner: View {
    let message: String
    let isWarning: Bool
    let reduceTransparency: Bool
    let onRetry: (() -> Void)?

    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "clock.badge.exclamationmark")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isWarning ? .orange : .secondary)

            Text(verbatim: QuotaL10n.localizeSanitized(message, locale: locale))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            if let onRetry {
                Button(action: onRetry) {
                    Text("common.retry", bundle: .module)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(PanelMetrics.cardFillOpacity(reduceTransparency: reduceTransparency)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }
}

enum ModelFamilyStyle {
    static func color(for family: ModelFamily) -> Color {
        family.color
    }
}

struct NSViewAnchorCapture: NSViewRepresentable {
    let onViewReady: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            onViewReady(view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            onViewReady(nsView)
        }
    }
}

enum DateParsingHelper {
    static func parseYMD(_ text: String) -> Date? {
        let parts = text.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = year
        comps.month = month
        comps.day = day
        return comps.date
    }

    static func parseLocalYMD(_ text: String, timeZone: TimeZone? = nil) -> Date? {
        let tz = timeZone ?? (TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current)
        return TimestampNormalizer.startOfDay(dateString: text, timeZone: tz)
    }

    static func formatLocalMonthDay(_ date: Date, timeZone: TimeZone? = nil, locale: Locale = .current) -> String {
        let tz = timeZone ?? (TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current)
        var style = Date.FormatStyle.dateTime.month(.defaultDigits).day(.defaultDigits)
        style.timeZone = tz
        style.locale = locale
        return date.formatted(style)
    }

    static func formatShortDate(_ date: Date, locale: Locale = .current) -> String {
        let tz = TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day().hour().minute()
        style.timeZone = tz
        style.locale = locale
        return date.formatted(style)
    }

    static func formatMonthDay(_ date: Date, locale: Locale = .current) -> String {
        let tz = TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.timeZone = tz
        style.locale = locale
        return date.formatted(style)
    }

    static func localFullDateString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

enum CostDisplayHelper {
    static func isPureActualSpend(totalCost: Double?, actualSpend: Double?, supplementedCost: Double) -> Bool {
        guard let actualSpend, actualSpend.isFinite, actualSpend >= 0, supplementedCost <= 1e-12 else { return false }
        guard let totalCost, totalCost.isFinite else { return false }
        return abs(totalCost - actualSpend) <= 1e-9
    }

    static func isPureSupplemented(totalCost: Double?, supplementedCost: Double, actualSpend: Double?) -> Bool {
        guard supplementedCost > 1e-12, actualSpend == nil else { return false }
        guard let totalCost, totalCost.isFinite else { return false }
        return abs(totalCost - supplementedCost) <= 1e-9
    }

    static func modelCostLabel(totalCost: Double?, actualSpend: Double?, supplementedCost: Double, locale: Locale = .current) -> String {
        if isPureActualSpend(totalCost: totalCost, actualSpend: actualSpend, supplementedCost: supplementedCost) {
            return QuotaL10n.format("usage.cost.actual_amount", locale: locale, MetricFormatters.formatCostUsd(actualSpend))
        }
        return totalCost == 0 ? "$0" : MetricFormatters.formatCostUsd(totalCost)
    }

    static func panelModelCostLabel(totalCost: Double?, actualSpend: Double?, supplementedCost: Double, locale: Locale = .current) -> String {
        if isPureActualSpend(totalCost: totalCost, actualSpend: actualSpend, supplementedCost: supplementedCost) {
            return QuotaL10n.format("usage.cost.actual_amount", locale: locale, MetricFormatters.formatCostUsd(actualSpend))
        }
        guard let totalCost, totalCost.isFinite else { return "—" }
        if totalCost == 0 { return "$0" }
        return MetricFormatters.formatEstimatedCostUsd(totalCost)
    }

    static func isPureActualOverviewSpend(_ summary: OverviewSummary) -> Bool {
        guard let actual = summary.actualSpendUsd,
              actual.isFinite,
              actual >= 0,
              summary.supplementedCostUsd <= 1e-12,
              summary.agyEstimatedCostUsd == nil,
              let total = summary.estimatedCostUsd,
              total.isFinite else {
            return false
        }
        return abs(total - actual) <= 1e-9
    }

    static func dailyAverageCostText(_ summary: OverviewSummary) -> String? {
        guard let total = summary.estimatedCostUsd, total.isFinite, summary.meteredDays > 0 else { return nil }
        return overviewCostText(total / Double(summary.meteredDays), summary: summary)
    }

    static func panelSummaryCostText(_ summary: OverviewSummary) -> String {
        overviewCostText(summary.estimatedCostUsd, summary: summary)
    }

    private static func overviewCostText(_ amount: Double?, summary: OverviewSummary) -> String {
        if amount == 0 && summary.unpricedTokens == 0 { return "$0" }
        if isPureActualOverviewSpend(summary) {
            return MetricFormatters.formatCostUsd(amount)
        }
        return MetricFormatters.formatEstimatedCostUsd(amount, unpricedTokens: summary.unpricedTokens)
    }

    static func clientCostLines(_ sources: [SourceUsageTotal]?, locale: Locale) -> [String] {
        (sources ?? []).compactMap { total in
            guard let kind = total.source.sourceKind, DataSourceKind.localAdditions.contains(kind),
                  kind != .splash, total.tokens > 0, let cost = total.cost else { return nil }
            return kind.displayName(locale: locale) + " · " + MetricFormatters.formatCostUsd(cost)
        }
    }

    static func overviewSummaryTooltip(
        summary: OverviewSummary,
        includesOcx: Bool,
        includesAgy: Bool,
        includesCodex: Bool = false,
        includesClaude: Bool = false,
        sources: [SourceUsageTotal]? = nil,
        locale: Locale = .current
    ) -> String {
        var lines: [String] = [QuotaL10n.string("usage.cost_tooltip.api_estimate_header", locale: locale)]
        if includesOcx {
            lines.append(QuotaL10n.format("usage.cost_tooltip.ocx_included", locale: locale, MetricFormatters.formatCostUsd(summary.ocxNativeCostUsd)))
            lines.append(QuotaL10n.format("usage.cost_tooltip.price_list_estimate", locale: locale, MetricFormatters.formatCostUsd(summary.supplementedCostUsd)))
        }
        if includesCodex {
            lines.append(QuotaL10n.format("usage.cost_tooltip.codex_native", locale: locale, MetricFormatters.formatCostUsd(summary.codexEstimatedCostUsd)))
        }
        if includesClaude {
            lines.append(QuotaL10n.format("usage.cost_tooltip.claude_code", locale: locale, MetricFormatters.formatCostUsd(summary.claudeEstimatedCostUsd)))
        }
        if includesAgy {
            lines.append(QuotaL10n.format("usage.cost_tooltip.antigravity", locale: locale, MetricFormatters.formatCostUsd(summary.agyEstimatedCostUsd)))
        }
        lines += clientCostLines(sources, locale: locale)
        if let actual = summary.actualSpendUsd, actual >= 0 {
            lines.append(QuotaL10n.format("usage.cost_tooltip.including_actual_deepseek", locale: locale, MetricFormatters.formatCostUsd(actual)))
        }
        if summary.excludedRequests > 0 {
            let excludedCount = MetricFormatters.formatTokensExact(Int64(summary.excludedRequests))
            let key = summary.excludedRequests == 1
                ? "usage.cost_tooltip.excluded_requests.one"
                : "usage.cost_tooltip.excluded_requests.other"
            lines.append(QuotaL10n.format(key, locale: locale, excludedCount))
        }
        let unpricedText = summary.unpricedTokens > 0
            ? MetricFormatters.formatTokensTooltip(summary.unpricedTokens)
            : "0"
        lines.append(QuotaL10n.format("usage.cost_tooltip.unpriced_tokens", locale: locale, unpricedText))
        return lines.joined(separator: "\n")
    }

    static func modelCostTooltip(
        totalCost: Double?,
        supplementedCost: Double,
        actualSpend: Double?,
        unpricedTokens: Int64,
        isFree: Bool = false,
        excludedRequests: Int = 0,
        locale: Locale = .current
    ) -> String {
        if isPureActualSpend(totalCost: totalCost, actualSpend: actualSpend, supplementedCost: supplementedCost) {
            var lines = [QuotaL10n.format("usage.cost_tooltip.pay_as_you_go_deepseek", locale: locale, MetricFormatters.formatCostUsd(actualSpend))]
            if excludedRequests > 0 {
                let excludedCount = MetricFormatters.formatTokensExact(Int64(excludedRequests))
                let key = excludedRequests == 1
                    ? "usage.cost_tooltip.excluded_requests.one"
                    : "usage.cost_tooltip.excluded_requests.other"
                lines.append(QuotaL10n.format(key, locale: locale, excludedCount))
            }
            return lines.joined(separator: "\n")
        }
        var lines: [String] = []
        if totalCost != nil {
            lines.append(QuotaL10n.format("usage.cost_tooltip.api_estimate_value", locale: locale, MetricFormatters.formatCostUsd(totalCost)))
        } else if isFree {
            lines.append(QuotaL10n.string("usage.cost_tooltip.free_model", locale: locale))
        } else if unpricedTokens > 0 {
            lines.append(QuotaL10n.format("usage.cost_tooltip.no_public_price", locale: locale, MetricFormatters.formatTokensTooltip(unpricedTokens)))
        } else {
            lines.append(QuotaL10n.string("usage.cost_tooltip.api_estimate_missing", locale: locale))
        }
        if supplementedCost > 0 {
            if isPureSupplemented(totalCost: totalCost, supplementedCost: supplementedCost, actualSpend: actualSpend) {
                lines.append(QuotaL10n.format("usage.cost_tooltip.price_list_estimate", locale: locale, MetricFormatters.formatCostUsd(supplementedCost)))
            } else {
                lines.append(QuotaL10n.format("usage.cost_tooltip.includes_price_list_estimate", locale: locale, MetricFormatters.formatCostUsd(supplementedCost)))
            }
        }
        if let actualSpend, actualSpend >= 0 {
            lines.append(QuotaL10n.format("usage.cost_tooltip.including_actual_deepseek", locale: locale, MetricFormatters.formatCostUsd(actualSpend)))
        }
        if unpricedTokens > 0 && totalCost != nil {
            lines.append(QuotaL10n.format("usage.cost_tooltip.unpriced_tokens", locale: locale, MetricFormatters.formatTokensTooltip(unpricedTokens)))
        }
        if excludedRequests > 0 {
            let excludedCount = MetricFormatters.formatTokensExact(Int64(excludedRequests))
            let key = excludedRequests == 1
                ? "usage.cost_tooltip.excluded_requests.one"
                : "usage.cost_tooltip.excluded_requests.other"
            lines.append(QuotaL10n.format(key, locale: locale, excludedCount))
        }
        return lines.joined(separator: "\n")
    }

    static func usageSummaryTooltip(summary: UsageSummary, includesOcx: Bool, includesAgy: Bool, locale: Locale = .current) -> String {
        var lines: [String] = [QuotaL10n.string("usage.cost_tooltip.api_estimate_header", locale: locale)]
        if includesOcx {
            lines.append(QuotaL10n.format("usage.cost_tooltip.ocx_included", locale: locale, MetricFormatters.formatCostUsd(summary.ocxNativeCostUsd)))
            lines.append(QuotaL10n.format("usage.cost_tooltip.price_list_estimate", locale: locale, MetricFormatters.formatCostUsd(summary.supplementedCostUsd)))
        }
        if includesAgy {
            lines.append(QuotaL10n.format("usage.cost_tooltip.agy", locale: locale, MetricFormatters.formatCostUsd(summary.agyEstimatedCostUsd)))
        }
        if let actual = summary.actualSpendUsd, actual >= 0 {
            lines.append(QuotaL10n.format("usage.cost_tooltip.including_actual_deepseek", locale: locale, MetricFormatters.formatCostUsd(actual)))
        }
        let unpricedText = summary.unpricedTokens > 0
            ? MetricFormatters.formatTokensTooltip(summary.unpricedTokens)
            : "0"
        lines.append(QuotaL10n.format("usage.cost_tooltip.unpriced_tokens", locale: locale, unpricedText))
        return lines.joined(separator: "\n")
    }
}
