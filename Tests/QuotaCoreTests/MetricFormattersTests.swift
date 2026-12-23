import Foundation
import Testing
@testable import QuotaCore

@Suite("Metric Formatters")
struct MetricFormattersTests {
    @Test("Token formatting with K / M / B / T units and three significant digits")
    func tokenBoundaries() {
        #expect(MetricFormatters.formatTokens(0) == "0")
        #expect(MetricFormatters.formatTokens(999) == "999")
        #expect(MetricFormatters.formatTokens(1_000) == "1,000")
        #expect(MetricFormatters.formatTokens(9_999) == "9,999")
        #expect(MetricFormatters.formatTokens(10_000) == "10.0K")
        #expect(MetricFormatters.formatTokens(43_060) == "43.1K")
        #expect(MetricFormatters.formatTokens(100_000) == "100K")
        #expect(MetricFormatters.formatTokens(999_400) == "999K")
        #expect(MetricFormatters.formatTokens(99_999) == "100K")
        #expect(MetricFormatters.formatTokens(9_999_999) == "10.0M")
        #expect(MetricFormatters.formatTokens(999_950) == "1.00M")
        #expect(MetricFormatters.formatTokens(1_000_000) == "1.00M")
        #expect(MetricFormatters.formatTokens(62_400_123) == "62.4M")
        #expect(MetricFormatters.formatTokens(131_234_567) == "131M")
        #expect(MetricFormatters.formatTokens(1_000_000_000) == "1.00B")
        #expect(MetricFormatters.formatTokens(10_500_123_456) == "10.5B")
        #expect(MetricFormatters.formatTokens(61_700_123_456) == "61.7B")
        #expect(MetricFormatters.formatTokens(307_640_000_000) == "308B")
        #expect(MetricFormatters.formatTokens(1_234_000_000_000) == "1.23T")

        #expect(MetricFormatters.formatTokensExact(61_700_123_456) == "61,700,123,456")
        #expect(MetricFormatters.formatTokensTooltip(80_060_000) == "80,060,000（80.1M）")
        #expect(MetricFormatters.formatTokensTooltip(10_500_123_456) == "10,500,123,456（10.5B）")
        #expect(MetricFormatters.formatOptionalTokensTooltip(nil) == nil)
    }

    @Test("Currency formatting for nil, <0.01, <10, and >=10")
    func costFormatting() {
        #expect(MetricFormatters.formatCostUsd(nil) == "—")
        #expect(MetricFormatters.formatCostUsd(0) == "$0.00")
        #expect(MetricFormatters.formatCostUsd(0.0043579) == "<$0.01")
        #expect(MetricFormatters.formatCostUsd(0.01) == "$0.01")
        #expect(MetricFormatters.formatCostUsd(9.99) == "$9.99")
        #expect(MetricFormatters.formatCostUsd(10.0) == "$10")
        #expect(MetricFormatters.formatCostUsd(112.35) == "$112")
        #expect(MetricFormatters.formatCostUsd(42_272.42) == "$42,272")
    }

    @Test("Only a complete zero loses the estimate prefix")
    func estimatedCostFormatting() {
        #expect(MetricFormatters.formatEstimatedCostUsd(0) == "$0.00")
        #expect(MetricFormatters.formatEstimatedCostUsd(0, unpricedTokens: 1) == "~$0.00")
        #expect(MetricFormatters.formatEstimatedCostUsd(0.001) == "~<$0.01")
        #expect(MetricFormatters.formatEstimatedCostUsd(1.5) == "~$1.50")
        for invalid: Double? in [nil, -1, .nan, .infinity] {
            #expect(MetricFormatters.formatEstimatedCostUsd(invalid) == "—")
        }
    }

    @Test("Percentage formatting obeys <1% and 99% non-saturation rules")
    func percentFormatting() {
        #expect(MetricFormatters.formatPercent(nil) == "—")
        #expect(MetricFormatters.formatPercent(0.0) == "0%")
        #expect(MetricFormatters.formatPercent(0.001) == "<1%")
        #expect(MetricFormatters.formatPercent(0.009) == "<1%")
        #expect(MetricFormatters.formatPercent(0.01) == "1%")
        #expect(MetricFormatters.formatPercent(0.69) == "69%")
        #expect(MetricFormatters.formatPercent(0.99) == "99%")
        #expect(MetricFormatters.formatPercent(0.996) == "99%")
        #expect(MetricFormatters.formatPercent(0.9999) == "99%")
        #expect(MetricFormatters.formatPercent(1.0) == "100%")
        #expect(MetricFormatters.formatPercent(1.05) == "105%")
    }

    @Test("Countdown formatting covers all 6 states in zh-Hans and en")
    func countdownFormatting() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")

        #expect(MetricFormatters.formatCountdown(until: nil, now: now, locale: zh) == "—")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(-10), now: now, locale: zh) == "等待刷新")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(45), now: now, locale: zh) == "即将重置")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(42 * 60), now: now, locale: zh) == "42m")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(4 * 3600 + 21 * 60), now: now, locale: zh) == "4h 21m")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(12 * 3600), now: now, locale: zh) == "12h")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(3 * 86400 + 3600), now: now, locale: zh) == "3 天后")

        #expect(MetricFormatters.formatCountdown(until: nil, now: now, locale: en) == "—")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(-10), now: now, locale: en) == "Awaiting refresh")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(45), now: now, locale: en) == "Resets soon")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(42 * 60), now: now, locale: en) == "42m")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(4 * 3600 + 21 * 60), now: now, locale: en) == "4h 21m")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(12 * 3600), now: now, locale: en) == "12h")
        #expect(MetricFormatters.formatCountdown(until: now.addingTimeInterval(3 * 86400 + 3600), now: now, locale: en) == "in 3d")
    }

    @Test("Relative age formatting covers all ranges in zh-Hans and en")
    func relativeAgeFormatting() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")

        #expect(MetricFormatters.formatRelativeAge(since: nil, now: now, locale: zh) == "未更新")
        #expect(MetricFormatters.formatRelativeAge(since: now.addingTimeInterval(-30), now: now, locale: zh) == "刚刚")
        #expect(MetricFormatters.formatRelativeAge(since: now.addingTimeInterval(-5 * 60), now: now, locale: zh) == "5 分钟前")
        #expect(MetricFormatters.formatRelativeAge(since: now.addingTimeInterval(-2 * 3600), now: now, locale: zh) == "2 小时前")
        #expect(MetricFormatters.formatRelativeAge(since: now.addingTimeInterval(-3 * 86400 - 10), now: now, locale: zh) == "3 天前")

        #expect(MetricFormatters.formatRelativeAge(since: nil, now: now, locale: en) == "Not Updated")
        #expect(MetricFormatters.formatRelativeAge(since: now.addingTimeInterval(-30), now: now, locale: en) == "Just now")
        #expect(MetricFormatters.formatRelativeAge(since: now.addingTimeInterval(-5 * 60), now: now, locale: en) == "5m ago")
        #expect(MetricFormatters.formatRelativeAge(since: now.addingTimeInterval(-2 * 3600), now: now, locale: en) == "2h ago")
        #expect(MetricFormatters.formatRelativeAge(since: now.addingTimeInterval(-3 * 86400 - 10), now: now, locale: en) == "3d ago")
    }

    @Test("Huge finite doubles and dates format safely without integer overflow traps")
    func hugeFiniteValuesAndOptionalTokens() {
        #expect(MetricFormatters.formatOptionalTokens(nil) == "—")
        #expect(MetricFormatters.formatOptionalTokens(43_060) == "43.1K")

        let hugeCost = MetricFormatters.formatCostUsd(1e20)
        #expect(hugeCost.hasPrefix("$"))
        #expect(hugeCost != "—")

        let extremeCost = MetricFormatters.formatCostUsd(Double.greatestFiniteMagnitude)
        #expect(extremeCost.hasPrefix("$"))

        let hugePct = MetricFormatters.formatPercent(1e20)
        #expect(hugePct.hasSuffix("%"))

        let extremeDate = Date(timeIntervalSince1970: 1e20)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        #expect(MetricFormatters.formatCountdown(until: extremeDate, now: now, locale: zh).hasSuffix("天后"))
        #expect(MetricFormatters.formatRelativeAge(since: now, now: extremeDate, locale: zh).hasSuffix("天前"))
        #expect(MetricFormatters.formatCountdown(until: extremeDate, now: now, locale: en).hasPrefix("in "))
        #expect(MetricFormatters.formatCountdown(until: extremeDate, now: now, locale: en).hasSuffix("d"))
        #expect(MetricFormatters.formatRelativeAge(since: now, now: extremeDate, locale: en).hasSuffix("d ago"))
    }

    @Test("A3-1 & P1: Double-to-integer chart axis formatting and saturating subtraction handle extreme inputs without trapping")
    func doubleChartTicksAndSaturatingMathSafety() {
        #expect(MetricFormatters.formatTokens(fromDouble: Double(Int64.max)) == "9223372T")
        #expect(MetricFormatters.formatTokens(fromDouble: 1e30) == "1.00e+30")
        #expect(MetricFormatters.formatTokens(fromDouble: -500) == "0")
        #expect(MetricFormatters.formatTokens(fromDouble: .nan) == "—")
        #expect(MetricFormatters.formatTokens(fromDouble: .infinity) == "—")
        #expect(MetricFormatters.formatTokens(fromDouble: -.infinity) == "—")

        #expect(SaturatingMath.clampedInt64(from: Double(Int64.max)) == Int64.max)
        #expect(SaturatingMath.clampedInt64(from: Double(Int64.min)) == Int64.min)
        #expect(SaturatingMath.clampedInt64(from: 1e30) == Int64.max)
        #expect(SaturatingMath.clampedInt64(from: -1e30) == Int64.min)
        #expect(SaturatingMath.clampedInt64(from: .nan) == 0)

        #expect(SaturatingMath.sub(Int64.min, 100) == Int64.min)
        #expect(SaturatingMath.sub(Int64.max, -100) == Int64.max)
        #expect(SaturatingMath.clampedSub(Int64.min, Int64.max) == 0)
        #expect(SaturatingMath.clampedSub(Int64.max, -5) == Int64.max)
        #expect(SaturatingMath.clampedSubInt(Int.min, Int.max) == 0)
        #expect(SaturatingMath.clampedSubInt(Int.max, -5) == Int.max)
    }
}
