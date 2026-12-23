import QuotaShared
import SwiftUI

public enum QuotaStyle {
    public static let small: CGFloat = 8
    public static let medium: CGFloat = 12
    public static let inset: CGFloat = 16
    public static let cardRadius: CGFloat = 24
    public static let compactRadius: CGFloat = 16
    public static let transition = Animation.smooth(duration: 0.24)

    public static func number(_ style: Font.TextStyle) -> Font {
        .system(style, design: .rounded, weight: .semibold).monospacedDigit()
    }
}

public struct QuotaDial: View, Animatable {
    private nonisolated static let outerRadiusFactor: CGFloat = 0.49
    private nonisolated static let edgeTickLengthFactor: CGFloat = 0.164
    private nonisolated static let smallOuterRadiusFactor: CGFloat = 0.42
    private nonisolated static let smallOuterLineWidthFactor: CGFloat = 0.145
    private nonisolated static let innerGapFactor: CGFloat = 0.03
    private nonisolated static let innerLineWidthFactor: CGFloat = 0.032

    private var value: Double
    private var innerValue: Double
    private let hasInner: Bool
    private let color: Color
    @Environment(\.colorSchemeContrast) private var contrast

    public init(fraction: Double?, innerFraction: Double? = nil, tint: Color) {
        value = fraction.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil } ?? 0
        hasInner = innerFraction != nil
        innerValue = innerFraction.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil } ?? 0
        color = tint
    }

    public nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(value, innerValue) }
        set {
            value = newValue.first
            innerValue = newValue.second
        }
    }

    public nonisolated static func innerClearDiameter(for diameter: CGFloat) -> CGFloat {
        innerMetrics(for: diameter).clearDiameter
    }

    private nonisolated static func innerMetrics(for d: CGFloat) -> (radius: CGFloat, lineWidth: CGFloat, clearDiameter: CGFloat) {
        guard d > 0 else { return (0, 0, 0) }
        let innerLineWidth = d < 50 ? max(1.5, d * innerLineWidthFactor) : d * innerLineWidthFactor
        let outerInnerEdge = d < 50
            ? d * (smallOuterRadiusFactor - smallOuterLineWidthFactor / 2)
            : d * (outerRadiusFactor - edgeTickLengthFactor)
        let innerRadius = max(1, outerInnerEdge - d * innerGapFactor - innerLineWidth / 2)
        let clearRadius = max(0, innerRadius - innerLineWidth / 2)
        return (innerRadius, innerLineWidth, clearRadius * 2)
    }

    public var body: some View {
        let strong = contrast == .increased
        Canvas { context, size in
            let d = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let track = Color.primary.opacity(strong ? 0.25 : 0.105)
            let start = 135.0
            let span = 270.0
            if hasInner {
                let metrics = Self.innerMetrics(for: d)
                let innerStyle = StrokeStyle(lineWidth: metrics.lineWidth, lineCap: .round)
                func innerArc(_ progress: Double) -> Path {
                    Path { path in
                        path.addArc(
                            center: center,
                            radius: metrics.radius,
                            startAngle: .degrees(start),
                            endAngle: .degrees(start + span * progress),
                            clockwise: false
                        )
                    }
                }
                context.stroke(innerArc(1), with: .color(track), style: innerStyle)
                if innerValue > 0 {
                    context.stroke(innerArc(innerValue), with: .color(color.opacity(strong ? 1 : 0.75)), style: innerStyle)
                }
            }
            if d < 50 {
                let style = StrokeStyle(lineWidth: d * Self.smallOuterLineWidthFactor, lineCap: .round)
                func arc(_ progress: Double) -> Path {
                    Path { path in
                        path.addArc(center: center, radius: d * Self.smallOuterRadiusFactor, startAngle: .degrees(start),
                                    endAngle: .degrees(start + span * progress), clockwise: false)
                    }
                }
                context.stroke(arc(1), with: .color(track), style: style)
                if value > 0 {
                    context.stroke(arc(value), with: .color(color), style: style)
                }
            } else {
                let count = d < 76 ? 20 : 32
                let step = span / Double(count - 1)
                let filled = value <= 0 ? 0 : max(1, Int((value * Double(count)).rounded()))
                let width = d * 1.28 / Double(count)
                context.translateBy(x: center.x, y: center.y)
                context.rotate(by: .degrees(start))
                for i in 0..<count {
                    let active = i < filled
                    let edge = i == filled - 1 && active
                    let length = d * (edge ? Self.edgeTickLengthFactor : 0.121)
                    let rect = CGRect(x: Self.outerRadiusFactor * d - length, y: -width / 2, width: length, height: width)
                    let tint = color.opacity(strong || edge ? 1 : 0.68 + Double(i) / Double(count) * 0.32)
                    context.fill(Path(roundedRect: rect, cornerRadius: width * 0.42), with: .color(active ? tint : track))
                    context.rotate(by: .degrees(step))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

public struct QuotaInstrument: View {
    let family: CompanionModelFamily
    let fraction: Double?
    let fiveHourFraction: Double?
    let weeklyFraction: Double?
    let alert: CompanionAlertLevel
    let compact: Bool
    let direction: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    public init(
        family: CompanionModelFamily,
        fraction: Double?,
        fiveHourFraction: Double? = nil,
        weeklyFraction: Double? = nil,
        alert: CompanionAlertLevel = .none,
        compact: Bool = false,
        direction: String? = nil
    ) {
        self.family = family
        self.fraction = fraction
        self.fiveHourFraction = fiveHourFraction
        self.weeklyFraction = weeklyFraction
        self.alert = alert
        self.compact = compact
        self.direction = direction
    }

    public static func windowLabel(
        fraction: Double?,
        fiveHourFraction: Double?,
        weeklyFraction: Double?,
        locale: Locale
    ) -> String? {
        guard let fraction, let fiveHourFraction, let weeklyFraction else { return nil }
        let matchesFiveHours = abs(fraction - fiveHourFraction) <= 1e-9
        let matchesWeek = abs(fraction - weeklyFraction) <= 1e-9
        switch (matchesFiveHours, matchesWeek) {
        case (true, true):
            return AppLocalization.string("design.instrument.both_windows", bundle: .module, locale: locale)
        case (true, false):
            return CompanionWindowKind.fiveHour.localizedLabel(fallback: "", locale: locale)
        case (false, true):
            return CompanionWindowKind.weekly.localizedLabel(fallback: "", locale: locale)
        case (false, false):
            return nil
        }
    }

    public var body: some View {
        let text = MetricFormatters.formatPercent(fraction)
        let window = Self.windowLabel(
            fraction: fraction, fiveHourFraction: fiveHourFraction, weeklyFraction: weeklyFraction, locale: locale
        )
        let hasDual = fiveHourFraction != nil && weeklyFraction != nil
        let outerFraction = hasDual ? fiveHourFraction : fraction
        let innerFraction = hasDual ? weeklyFraction : nil
        let resolvedDirection = direction ?? AppLocalization.string("design.direction.remaining", bundle: .module, locale: locale)
        let alertSuffix = alert == .none ? "" : AppLocalization.string("design.instrument.low_quota_suffix", bundle: .module, locale: locale)
        let accessibilityText: String = if let fiveHourFraction, let weeklyFraction {
            AppLocalization.format(
                "design.instrument.accessibility.dual",
                bundle: .module,
                locale: locale,
                resolvedDirection,
                MetricFormatters.formatPercent(fiveHourFraction),
                MetricFormatters.formatPercent(weeklyFraction),
                alertSuffix
            )
        } else {
            AppLocalization.format(
                "design.instrument.accessibility.single",
                bundle: .module,
                locale: locale,
                resolvedDirection,
                text,
                alertSuffix
            )
        }
        let familyDisplayName = family.displayName(locale: locale)
        QuotaDial(fraction: outerFraction, innerFraction: innerFraction, tint: family.color)
            .overlay {
                if hasDual {
                    GeometryReader { proxy in
                        let dialDiameter = min(proxy.size.width, proxy.size.height)
                        let clearDiameter = QuotaDial.innerClearDiameter(for: dialDiameter)
                        Text(text)
                            .font(QuotaStyle.number(compact ? .title3 : .title2))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(width: max(0, clearDiameter - 6))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .offset(y: window == nil ? 0 : -dialDiameter * 0.04)
                            .contentTransition(.numericText())
                        if let window {
                            Text(verbatim: window)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(width: clearDiameter * 0.63)
                                .position(x: proxy.size.width / 2, y: proxy.size.height / 2 + dialDiameter * 0.20)
                        }
                    }
                } else {
                    Text(text)
                        .font(QuotaStyle.number(compact ? .title3 : .title2))
                        .lineLimit(1)
                        .minimumScaleFactor(0.66)
                        .padding(.horizontal, compact ? 12 : 17)
                        .contentTransition(.numericText())
                }
            }
            .overlay(alignment: .bottom) {
                HStack(spacing: 3) {
                    if let symbol = alert.symbolName {
                        Image(systemName: symbol).foregroundStyle(alert.color ?? .primary)
                    }
                    Text(familyDisplayName)
                }
                .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .offset(y: compact ? 4 : 6)
            }
            .padding(.bottom, compact ? 4 : 6)
            .animation(reduceMotion ? nil : QuotaStyle.transition, value: [fraction, fiveHourFraction, weeklyFraction])
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(familyDisplayName)
            .accessibilityValue(accessibilityText)
    }
}
