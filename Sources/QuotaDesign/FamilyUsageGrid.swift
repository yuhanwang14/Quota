import QuotaShared
import SwiftUI

public struct FamilyUsageGrid: View {
    let totals: [FamilyUsage]
    let selection: CompanionModelFamily?
    let open: (FamilyUsage) -> Void

    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 93

    public init(
        totals: [FamilyUsage],
        selection: CompanionModelFamily? = nil,
        open: @escaping (FamilyUsage) -> Void
    ) {
        self.totals = totals
        self.selection = selection
        self.open = open
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            if totals.count > 2 {
                grid(columns: 3).frame(minWidth: 3 * width + 12)
            }
            if totals.count > 1 {
                grid(columns: 2).frame(minWidth: 2 * width + 6)
            }
            grid(columns: 1)
        }
    }

    private func grid(columns count: Int) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .leading), count: count)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            ForEach(totals) { total in
                let family = total.family
                let selected = selection == family
                Button {
                    open(total)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            ModelBrandMark(family, size: min(23, width * 0.16))
                            Text(verbatim: family.displayName(locale: locale))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                        }
                        HStack(spacing: 5) {
                            Capsule().fill(family.color).frame(width: 4, height: 11)
                            Text(verbatim: MetricFormatters.formatTokens(total.tokens))
                                .font(.system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit())
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.vertical, 3)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                        shape.fill(selected ? family.color.opacity(0.13) : Color.primary.opacity(0.04))
                        if selected { shape.strokeBorder(family.color, lineWidth: 1.25) }
                    }
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
