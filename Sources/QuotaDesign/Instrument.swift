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
    private var value: Double
    private let color: Color
    @Environment(\.colorSchemeContrast) private var contrast

    public init(fraction: Double?, tint: Color) {
        value = fraction.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil } ?? 0
        color = tint
    }

    public nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    public var body: some View {
        let strong = contrast == .increased
        Canvas { context, size in
            let d = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let track = Color.primary.opacity(strong ? 0.25 : 0.105)
            let start = 135.0
            let span = 270.0
            if d < 50 {
                let style = StrokeStyle(lineWidth: d * 0.145, lineCap: .round)
                func arc(_ progress: Double) -> Path {
                    Path { path in
                        path.addArc(center: center, radius: d * 0.42, startAngle: .degrees(start),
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
                    let length = d * (edge ? 0.164 : 0.121)
                    let rect = CGRect(x: 0.49 * d - length, y: -width / 2, width: length, height: width)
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
    let alert: CompanionAlertLevel
    let compact: Bool
    let direction: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(family: CompanionModelFamily, fraction: Double?, alert: CompanionAlertLevel = .none,
                compact: Bool = false, direction: String = "剩余") {
        self.family = family
        self.fraction = fraction
        self.alert = alert
        self.compact = compact
        self.direction = direction
    }

    public var body: some View {
        let text = MetricFormatters.formatPercent(fraction)
        QuotaDial(fraction: fraction, tint: family.color)
            .overlay {
                Text(text)
                    .font(QuotaStyle.number(compact ? .title3 : .title2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.66)
                    .padding(.horizontal, compact ? 12 : 17)
                    .contentTransition(.numericText())
            }
            .overlay(alignment: .bottom) {
                HStack(spacing: 3) {
                    if let symbol = alert.symbolName {
                        Image(systemName: symbol).foregroundStyle(alert.color ?? .primary)
                    }
                    Text(family.displayName)
                }
                .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .offset(y: compact ? 4 : 6)
            }
            .padding(.bottom, compact ? 4 : 6)
            .animation(reduceMotion ? nil : QuotaStyle.transition, value: fraction)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(family.displayName)
            .accessibilityValue("\(direction) \(text)\(alert == .none ? "" : "，额度不足")")
    }
}
