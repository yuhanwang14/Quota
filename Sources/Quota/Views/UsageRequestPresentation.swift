import Foundation
import QuotaCore

struct UsageRequestPresentation {
    let report: OverviewReport
    let locale: Locale

    var title: LocalizedStringResource {
        report.requestEvidence == .partial
            ? QuotaL10n.resource("usage.requests.known")
            : QuotaL10n.resource("usage.cost.requests")
    }

    var value: String {
        guard report.requestEvidence != .unavailable else { return "—" }
        return MetricFormatters.formatTokensExact(Int64(report.summary.requests))
    }

    var activeDaysLabel: String {
        let count = report.summary.activeDays
        if count == 1, let day = report.singleHistoryDay { return day }
        let key = count == 1 ? "detail.report.metric.active_days.one" : "detail.report.metric.active_days.other"
        return QuotaL10n.format(key, table: "Detail", locale: locale, Int64(count))
    }

    var tooltip: String {
        let s = report.summary
        let daysKey = s.activeDays == 1 ? "usage.summary.days.one" : "usage.summary.days.other"
        let days = QuotaL10n.format(daysKey, locale: locale, Int64(s.activeDays))
        if report.requestEvidence == .unavailable {
            return QuotaL10n.format("detail.report.metric.requests.unavailable_tooltip", table: "Detail", locale: locale, days)
        }
        var lines = [
            QuotaL10n.format(report.requestEvidence == .partial ? "usage.requests.known_count" : "usage.tooltip.total_requests", locale: locale, value),
            QuotaL10n.format("usage.tooltip.metered_requests", locale: locale, MetricFormatters.formatTokensExact(Int64(s.measuredRequests))),
            QuotaL10n.format("usage.tooltip.active_days", locale: locale, days)
        ]
        if report.requestEvidence == .partial {
            lines.append(QuotaL10n.string("usage.requests.partial_scope", locale: locale))
        }
        return lines.joined(separator: "\n")
    }
}
