import Foundation
import QuotaDesign
import QuotaShared

struct WidgetAccessibility {
    let locale: Locale

    func stale(_ reading: String, when isStale: Bool) -> String {
        guard isStale else { return reading }
        return AppLocalization.format("widget.usage.accessibility.stale", bundle: .main, locale: locale, reading)
    }

    func missing(_ name: String) -> String {
        AppLocalization.format("widget.accessibility.missing_value", bundle: .main, locale: locale, name)
    }

    func usage(_ count: Int64?, weekly: Bool, isStale: Bool) -> String {
        let reading: String
        if let count {
            let key = weekly
                ? (count == 1 ? "widget.usage.accessibility.weekly.one" : "widget.usage.accessibility.weekly")
                : (count == 1 ? "widget.usage.accessibility.today.one" : "widget.usage.accessibility.today")
            reading = AppLocalization.format(key, bundle: .main, locale: locale, count.formatted(.number.locale(locale)))
        } else {
            let key = weekly ? "widget.usage.tokens_title.weekly" : "widget.usage.tokens_title.today"
            reading = missing(AppLocalization.string(key, bundle: .main, locale: locale))
        }
        return stale(reading, when: isStale)
    }

    func day(_ day: GlanceDay) -> String {
        let date = day.date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: .gmt)
        )
        guard let total = day.total else { return missing(date) }
        return AppLocalization.format(
            total == 1 ? "widget.usage.day_accessibility.one" : "widget.usage.day_accessibility",
            bundle: .main, locale: locale, date, total.formatted(.number.locale(locale))
        )
    }

    func quota(_ family: CompanionModelFamily, fraction: Double?, lowest: Bool = false, isStale: Bool = false) -> String {
        let name = family.displayName(locale: locale)
        guard let fraction else { return stale(missing(name), when: isStale) }
        let label = AppLocalization.format(
            lowest ? "widget.quota.lowest_remaining" : "widget.quota.ring.accessibility",
            bundle: .main, locale: locale, name, MetricFormatters.formatPercent(fraction)
        )
        return stale(label, when: isStale)
    }
}
