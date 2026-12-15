import QuotaCore
import SwiftUI

struct PanelModelCardView: View {
    let model: OverviewBreakdownRow
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Circle()
                    .fill(ModelFamilyStyle.color(for: model.family ?? .other))
                    .frame(width: 8, height: 8)
                Text(verbatim: QuotaL10n.sanitizeDisplay(model.localizedDisplayName(locale: locale), locale: locale))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }

            HStack(alignment: .top, spacing: 20) {
                metric(
                    value: MetricFormatters.formatTokens(model.totalTokens),
                    label: QuotaL10n.format(
                        model.totalTokens == 1 ? "usage.model_card.tokens_exact.one" : "usage.model_card.tokens_exact.other",
                        locale: locale,
                        MetricFormatters.formatTokensExact(model.totalTokens)
                    )
                )
                metric(value: costValue, label: costLabel)
                if model.requests > 0 {
                    metric(
                        value: MetricFormatters.formatTokensExact(Int64(model.requests)),
                        label: QuotaL10n.string(
                            model.requests == 1 ? "usage.model_card.requests_unit.one" : "usage.model_card.requests_unit.other",
                            locale: locale
                        )
                    )
                }
            }

            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(notes, id: \.self) { note in
                        Text(verbatim: note)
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
                            Text(verbatim: source.requests > 0
                                ? QuotaL10n.format(
                                    source.requests == 1 ? "usage.unit.requests_inline.one" : "usage.unit.requests_inline.other",
                                    locale: locale,
                                    MetricFormatters.formatTokensExact(Int64(source.requests))
                                )
                                : "")
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                            Text(verbatim: MetricFormatters.formatTokens(source.totalTokens))
                                .gridColumnAlignment(.trailing)
                            Text(verbatim: sourceCostText(source))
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
            Text(verbatim: value)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
            Text(verbatim: label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    private func sourceName(_ source: OverviewBreakdownSource) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: QuotaL10n.localizeSanitized(source.localizedProviderTitle(locale: locale), locale: locale))
                .lineLimit(1)
            Text(verbatim: QuotaL10n.sanitizeDisplay(source.localizedCanonicalModel(locale: locale), locale: locale))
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
            return QuotaL10n.string("usage.cost.free", locale: locale)
        }
        guard model.estimatedCostUsd != nil else { return "—" }
        return "~\(MetricFormatters.formatCostUsd(model.estimatedCostUsd))"
    }

    private var costLabel: String {
        if isPureActualSpend {
            return QuotaL10n.string("usage.cost.actual_spend", locale: locale)
        }
        if model.estimatedCostUsd == nil && model.unpricedTokens > 0 {
            return QuotaL10n.string("usage.cost.no_public_price", locale: locale)
        }
        return QuotaL10n.string("usage.cost.api_estimate", locale: locale)
    }

    private var notes: [String] {
        var lines: [String] = []
        if !isPureActualSpend && model.supplementedCostUsd > 0 {
            let isPureSupplemented = CostDisplayHelper.isPureSupplemented(
                totalCost: model.estimatedCostUsd,
                supplementedCost: model.supplementedCostUsd,
                actualSpend: model.actualSpendUsd
            )
            let key = isPureSupplemented
                ? "usage.model_card.note.price_list"
                : "usage.model_card.note.includes_price_list"
            lines.append(QuotaL10n.format(key, locale: locale, MetricFormatters.formatCostUsd(model.supplementedCostUsd)))
        }
        if !isPureActualSpend, let actual = model.actualSpendUsd, actual >= 0 {
            lines.append(QuotaL10n.format("usage.model_card.note.deepseek_actual", locale: locale, MetricFormatters.formatCostUsd(actual)))
        }
        if model.unpricedTokens > 0 && model.estimatedCostUsd != nil {
            lines.append(QuotaL10n.format("usage.model_card.note.unpriced", locale: locale, MetricFormatters.formatTokens(model.unpricedTokens)))
        }
        return lines
    }

    private func sourceCostText(_ source: OverviewBreakdownSource) -> String {
        if CostDisplayHelper.isPureActualSpend(
            totalCost: source.estimatedCostUsd,
            actualSpend: source.actualSpendUsd,
            supplementedCost: source.supplementedCostUsd
        ) {
            return QuotaL10n.format("usage.cost.actual_suffix", locale: locale, MetricFormatters.formatCostUsd(source.actualSpendUsd))
        }
        if source.isFree && source.estimatedCostUsd == nil {
            return QuotaL10n.string("usage.cost.free", locale: locale)
        }
        guard source.estimatedCostUsd != nil else {
            return QuotaL10n.string("usage.cost.unpriced", locale: locale)
        }
        let isPureSupplemented = source.supplementedCostUsd > 0
            && abs((source.estimatedCostUsd ?? 0) - source.supplementedCostUsd) < 1e-9
        let formatted = MetricFormatters.formatCostUsd(source.estimatedCostUsd)
        if isPureSupplemented {
            return QuotaL10n.format("usage.model_card.source.price_list_suffix", locale: locale, formatted)
        }
        return "~\(formatted)"
    }
}
