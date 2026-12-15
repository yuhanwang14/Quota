import QuotaCore
import SwiftUI

struct PlanBadgeView: View {
    let badge: PlanBadge
    let reduceTransparency: Bool
    let differentiateWithoutColor: Bool
    let increaseContrast: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 2) {
            if differentiateWithoutColor, let levelSymbol {
                Image(systemName: levelSymbol)
                    .font(.system(size: 7, weight: .heavy))
            }
            Text(badge.title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundStyle(textStyle)
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .background(Capsule(style: .continuous).fill(fillStyle))
        .overlay(Capsule(style: .continuous).strokeBorder(strokeStyle, lineWidth: increaseContrast ? 1 : 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(QuotaL10n.resource("accessibility.plan_badge", defaultValue: "Plan \(badge.title)")))
    }

    private var levelSymbol: String? {
        switch badge.level {
        case .entry: return nil
        case .middle: return "chevron.up"
        case .top: return "chevron.up.2"
        }
    }

    private var tintColors: [Color] {
        switch badge.level {
        case .entry: return [.primary]
        case .middle: return [.blue]
        case .top: return [.indigo, .purple]
        }
    }

    private var fillOpacity: Double {
        let base: Double
        switch badge.level {
        case .entry:
            base = 0.035
        case .middle, .top:
            base = colorScheme == .dark ? 0.2 : 0.12
        }
        return reduceTransparency ? base * 2 : base
    }

    private var strokeOpacity: Double {
        if increaseContrast {
            return 0.7
        }
        return badge.level == .entry ? 0.2 : 0.28
    }

    private var textStyle: AnyShapeStyle {
        switch badge.level {
        case .entry:
            return increaseContrast ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)
        case .middle, .top:
            return gradient(opacity: 1)
        }
    }

    private var fillStyle: AnyShapeStyle {
        gradient(opacity: fillOpacity)
    }

    private var strokeStyle: AnyShapeStyle {
        gradient(opacity: strokeOpacity)
    }

    private func gradient(opacity: Double) -> AnyShapeStyle {
        AnyShapeStyle(LinearGradient(
            colors: tintColors.map { $0.opacity(opacity) },
            startPoint: .leading,
            endPoint: .trailing
        ))
    }
}
