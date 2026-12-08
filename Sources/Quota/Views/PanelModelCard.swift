import QuotaCore
import SwiftUI

struct PanelModelCardView: View {
    let model: OverviewBreakdownRow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Circle()
                    .fill(ModelFamilyStyle.color(for: model.family ?? .other))
                    .frame(width: 8, height: 8)
                Text(TextSanitizer.sanitize(model.displayName))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }

            HStack(alignment: .top, spacing: 20) {
                metric(
                    value: MetricFormatters.formatTokens(model.totalTokens),
                    label: "\(MetricFormatters.formatTokensExact(model.totalTokens)) token"
                )
                metric(value: costValue, label: costLabel)
                if model.requests > 0 {
                    metric(value: MetricFormatters.formatTokensExact(Int64(model.requests)), label: "次请求")
                }
            }

            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(notes, id: \.self) { note in
                        Text(note)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }

            if !model.sources.isEmpty {
                Divider()

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(model.sources) { source in
                        GridRow(alignment: .firstTextBaseline) {
                            sourceName(source)
                            Text(source.requests > 0 ? "\(MetricFormatters.formatTokensExact(Int64(source.requests))) 次" : "")
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                            Text(MetricFormatters.formatTokens(source.totalTokens))
                                .gridColumnAlignment(.trailing)
                            Text(sourceCostText(source))
                                .fontWeight(.medium)
                                .gridColumnAlignment(.trailing)
                        }
                    }
                }
                .font(.system(size: 11))
                .monospacedDigit()
            }
        }
        .padding(14)
        .frame(width: 360, alignment: .leading)
    }

    private func metric(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    private func sourceName(_ source: OverviewBreakdownSource) -> some View {
        let modelSuffix = " · \(source.canonicalModel)"
        let providerTitle = source.displayName.hasSuffix(modelSuffix)
            ? String(source.displayName.dropLast(modelSuffix.count))
            : source.displayName
        return VStack(alignment: .leading, spacing: 1) {
            Text(TextSanitizer.sanitize(providerTitle))
                .lineLimit(1)
            Text(TextSanitizer.sanitize(source.canonicalModel))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isPureActualSpend: Bool {
        CostDisplayHelper.isPureActualSpend(
            totalCost: model.estimatedCostUsd,
            actualSpend: model.actualSpendUsd,
            supplementedCost: model.supplementedCostUsd
        )
    }

    private var costValue: String {
        if isPureActualSpend {
            return MetricFormatters.formatCostUsd(model.estimatedCostUsd)
        }
        if model.isFree && model.estimatedCostUsd == nil {
            return "免费"
        }
        guard model.estimatedCostUsd != nil else { return "—" }
        return "~\(MetricFormatters.formatCostUsd(model.estimatedCostUsd))"
    }

    private var costLabel: String {
        if isPureActualSpend {
            return "实付"
        }
        if model.estimatedCostUsd == nil && model.unpricedTokens > 0 {
            return "无公开标价"
        }
        return "API 估算"
    }

    private var notes: [String] {
        var lines: [String] = []
        if !isPureActualSpend && model.supplementedCostUsd > 0 {
            let isPureSupplemented = CostDisplayHelper.isPureSupplemented(
                totalCost: model.estimatedCostUsd,
                supplementedCost: model.supplementedCostUsd,
                actualSpend: model.actualSpendUsd
            )
            let prefix = isPureSupplemented ? "价目表补算" : "含价目表补算"
            lines.append("\(prefix) \(MetricFormatters.formatCostUsd(model.supplementedCostUsd))")
        }
        if !isPureActualSpend, let actual = model.actualSpendUsd, actual >= 0 {
            lines.append("其中 DeepSeek 实付 \(MetricFormatters.formatCostUsd(actual))")
        }
        if model.unpricedTokens > 0 && model.estimatedCostUsd != nil {
            lines.append("未定价 \(MetricFormatters.formatTokens(model.unpricedTokens))")
        }
        return lines
    }

    private func sourceCostText(_ source: OverviewBreakdownSource) -> String {
        if CostDisplayHelper.isPureActualSpend(
            totalCost: source.estimatedCostUsd,
            actualSpend: source.actualSpendUsd,
            supplementedCost: source.supplementedCostUsd
        ) {
            return "\(MetricFormatters.formatCostUsd(source.actualSpendUsd)) 实付"
        }
        if source.isFree && source.estimatedCostUsd == nil {
            return "免费"
        }
        guard source.estimatedCostUsd != nil else { return "未定价" }
        let isPureSupplemented = source.supplementedCostUsd > 0
            && abs((source.estimatedCostUsd ?? 0) - source.supplementedCostUsd) < 1e-9
        let suffix = isPureSupplemented ? " 补算" : ""
        return "~\(MetricFormatters.formatCostUsd(source.estimatedCostUsd))\(suffix)"
    }
}
