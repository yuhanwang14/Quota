import Foundation

public enum MetricFormatters {
    private static let compactUnits: [(divisor: Double, suffix: String)] = [
        (1e3, "K"), (1e6, "M"), (1e9, "B"), (1e12, "T")
    ]

    public static func formatTokens(_ count: Int64) -> String {
        let n = max(0, count)
        if n < 10_000 {
            return formatGroupedInteger(n)
        }
        return formatCompact(Double(n))
    }

    private static func formatCompact(_ value: Double) -> String {
        var unit = compactUnits[0]
        for candidate in compactUnits where value >= candidate.divisor {
            unit = candidate
        }
        var scaled = value / unit.divisor
        var digits = compactFractionDigits(for: scaled)
        let roundingFactor = pow(10, Double(digits))
        if (scaled * roundingFactor).rounded() >= 1000 * roundingFactor,
           let larger = compactUnits.first(where: { $0.divisor > unit.divisor }) {
            unit = larger
            scaled = value / larger.divisor
            digits = compactFractionDigits(for: scaled)
        }
        let roundedAtInitialPrecision = (scaled * pow(10, Double(digits))).rounded() / pow(10, Double(digits))
        digits = min(digits, compactFractionDigits(for: roundedAtInitialPrecision))
        return String(format: "%.\(digits)f", scaled) + unit.suffix
    }

    private static func compactFractionDigits(for scaled: Double) -> Int {
        if scaled < 10 {
            return 2
        }
        return scaled < 100 ? 1 : 0
    }

    public static func formatOptionalTokens(_ count: Int64?) -> String {
        guard let count else { return "—" }
        return formatTokens(count)
    }

    public static func formatTokens(fromDouble value: Double) -> String {
        guard value.isFinite else { return "—" }
        let nonNeg = max(0, value)
        if nonNeg < safeInt64Threshold {
            return formatTokens(SaturatingMath.clampedInt64(from: nonNeg))
        }
        if nonNeg < 1e24 {
            return formatCompact(nonNeg)
        }
        return String(format: "%.2e", nonNeg)
    }

    public static func formatTokensExact(_ count: Int64) -> String {
        formatGroupedInteger(max(0, count))
    }

    public static func formatTokensEnglish(_ count: Int64) -> String {
        formatTokens(count)
    }

    public static func formatTokensTooltip(_ count: Int64) -> String {
        "\(formatTokensExact(count))（\(formatTokensEnglish(count))）"
    }

    public static func formatOptionalTokensTooltip(_ count: Int64?) -> String? {
        guard let count else { return nil }
        return formatTokensTooltip(count)
    }

    public static func formatEstimatedCostUsd(_ amount: Double?, unpricedTokens: Int64 = 0) -> String {
        guard let amount, amount.isFinite, amount >= 0 else { return "—" }
        let prefix = amount == 0 && unpricedTokens == 0 ? "" : "~"
        return prefix + formatCostUsd(amount)
    }

    public static func formatCostUsd(_ amount: Double?) -> String {
        guard let amount, amount.isFinite else { return "—" }
        let value = max(0, amount)
        if value == 0 {
            return "$0.00"
        }
        if value < 0.01 {
            return "<$0.01"
        }
        if value < 10.0 {
            return String(format: "$%.2f", value)
        }
        let rounded = value.rounded()
        return "$\(formatHugeIntegerOrScientific(rounded))"
    }

    public static func formatPercent(_ fraction: Double?) -> String {
        guard let fraction, fraction.isFinite else { return "—" }
        if fraction <= 0 {
            return "0%"
        }
        if fraction < 0.01 {
            return "<1%"
        }
        if fraction < 1.0 {
            if fraction >= 0.99 {
                return "99%"
            }
            let pct = min(99, max(1, Int((fraction * 100.0).rounded())))
            return "\(pct)%"
        }
        let scaled = (fraction * 100.0 + 1e-9).rounded(.towardZero)
        return "\(formatHugeIntegerOrScientific(scaled))%"
    }

    public static func formatCountdown(until resetAt: Date?, now: Date = Date(), locale: Locale = .current) -> String {
        guard let resetAt else { return "—" }
        let interval = resetAt.timeIntervalSince(now)
        guard interval.isFinite else { return "—" }
        if interval <= 0 {
            return AppLocalization.string("metric.countdown.awaiting_refresh", bundle: .module, locale: locale)
        }
        if interval < 60 {
            return AppLocalization.string("metric.countdown.resets_soon", bundle: .module, locale: locale)
        }
        if interval < 3_600 {
            let minutes = Int(interval) / 60
            return "\(minutes)m"
        }
        if interval < 86_400 {
            let totalSeconds = Int(interval)
            let hours = totalSeconds / 3_600
            let minutes = (totalSeconds % 3_600) / 60
            if minutes == 0 {
                return "\(hours)h"
            }
            return "\(hours)h \(minutes)m"
        }
        let dayValue = (interval / 86_400.0).rounded()
        let dayText = formatHugeIntegerOrScientific(max(1, dayValue))
        return AppLocalization.format("metric.countdown.in_days", bundle: .module, locale: locale, dayText)
    }

    public static func formatRelativeAge(since date: Date?, now: Date = Date(), locale: Locale = .current) -> String {
        guard let date else {
            return AppLocalization.string("metric.relative.not_updated", bundle: .module, locale: locale)
        }
        let interval = max(0, now.timeIntervalSince(date))
        guard interval.isFinite else {
            return AppLocalization.string("metric.relative.not_updated", bundle: .module, locale: locale)
        }
        if interval < 60 {
            return AppLocalization.string("metric.relative.just_now", bundle: .module, locale: locale)
        }
        if interval < 3_600 {
            let minutes = Int64(Int(interval) / 60)
            return AppLocalization.format("metric.relative.minutes_ago", bundle: .module, locale: locale, minutes)
        }
        if interval < 86_400 {
            let hours = Int64(Int(interval) / 3_600)
            return AppLocalization.format("metric.relative.hours_ago", bundle: .module, locale: locale, hours)
        }
        let days = (interval / 86_400.0).rounded(.towardZero)
        let dayText = formatHugeIntegerOrScientific(max(1, days))
        return AppLocalization.format("metric.relative.days_ago", bundle: .module, locale: locale, dayText)
    }

    private static let safeInt64Threshold: Double = 9_000_000_000_000_000_000.0

    private static func formatHugeIntegerOrScientific(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        if value > -safeInt64Threshold, value < safeInt64Threshold {
            return formatGroupedInteger(Int64(value))
        }
        if value < 1e24 {
            let digits = String(format: "%.0f", value)
            if digits.allSatisfy({ $0 >= "0" && $0 <= "9" }) {
                return formatGroupedDigits(digits)
            }
        }
        return String(format: "%.2e", value)
    }

    private static func formatGroupedDigits(_ digitString: String) -> String {
        let digits = Array(digitString)
        var out = ""
        out.reserveCapacity(digits.count + digits.count / 3)
        for (idx, ch) in digits.enumerated() {
            if idx > 0 && (digits.count - idx) % 3 == 0 {
                out.append(",")
            }
            out.append(ch)
        }
        return out
    }

    private static func formatGroupedInteger(_ value: Int64) -> String {
        if value == Int64.min {
            return "-9,223,372,036,854,775,808"
        }
        let negative = value < 0
        let grouped = formatGroupedDigits(String(abs(value)))
        return negative ? "-" + grouped : grouped
    }

    private static func formatGroupedDecimal(_ value: Double, fractionDigits: Int) -> String {
        let formatted = String(format: "%.\(fractionDigits)f", value)
        let parts = formatted.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let intPart = String(parts[0])
        if intPart.allSatisfy({ $0 >= "0" && $0 <= "9" }) {
            let groupedInt = formatGroupedDigits(intPart)
            if parts.count == 2 {
                return "\(groupedInt).\(parts[1])"
            }
            return groupedInt
        }
        return formatted
    }
}
