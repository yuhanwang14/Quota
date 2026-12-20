import QuotaCore
import QuotaDesign
import SwiftUI

struct LocalModelCard: View {
    let store: AppStore
    let model: LocalModelSummary
    var overviewRange: UsageRange? = nil

    @Environment(\.locale) private var locale

    private var metrics: LocalModelMetrics? {
        guard let overviewRange else { return model.today }
        return CompanionUsageRange(rawValue: overviewRange.rawValue).flatMap { model.usage(for: $0) }
    }

    private var isTransitioning: Bool {
        store.isChangingLocalModel || model.state == .starting
    }

    var body: some View {
        let usage = metrics
        let fields = breakdown(for: usage)
        let details = usageDetails(usage, fields: fields)

        TonalCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: QuotaStyle.small) {
                HStack(alignment: .top, spacing: 10) {
                    readings(usage, fields: fields)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: LocalModelSummary.displayName))
                        .accessibilityValue(Text(verbatim: details))
                        .hoverCard(id: details) {
                            TooltipCardView(text: "\(LocalModelSummary.displayName)\n\(details)")
                        }

                    Toggle(isOn: Binding(
                        get: { model.state.isEnabled },
                        set: { store.setLocalModelEnabled($0) }
                    )) {
                        Text(verbatim: LocalModelSummary.displayName)
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .fixedSize()
                    .frame(height: 32)
                    .disabled(isTransitioning || model.state == .unavailable)
                }

                if !isTransitioning, let errorMessage {
                    Label {
                        Text(errorMessage)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .font(.subheadline)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder
    private func readings(_ usage: LocalModelMetrics?, fields: [Field]) -> some View {
        if overviewRange != nil, !fields.isEmpty {
            ViewThatFits(in: .horizontal) {
                summary(usage, inline: fields)
                VStack(spacing: QuotaStyle.small) {
                    summary(usage)
                    metricsRow(fields)
                }
            }
        } else {
            summary(usage)
        }
    }

    private func summary(_ usage: LocalModelMetrics?, inline fields: [Field] = []) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: QuotaStyle.small) {
                Group {
                    if isTransitioning {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "cpu")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Color.indigo.mix(with: .primary, by: 0.25))
                    }
                }
                .frame(width: 32, height: 32)
                .background(.indigo.opacity(0.12), in: .rect(cornerRadius: 9))

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: LocalModelSummary.displayName)
                        .font(.headline)
                    Text(verbatim: status)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize()

            if fields.isEmpty {
                Spacer(minLength: 0)
            } else {
                metricsRow(fields)
                    .padding(.horizontal, QuotaStyle.small)
            }

            VStack(alignment: .trailing, spacing: 2) {
                if let usage {
                    let key = usage.totalTokens == 1 ? "quota.today.tokens.one" : "quota.today.tokens.other"
                    Text(verbatim: QuotaL10n.format(key, locale: locale, MetricFormatters.formatTokens(usage.totalTokens)))
                        .font(QuotaStyle.number(.headline))
                    Text(verbatim: QuotaL10n.format("local_model.period_fee", locale: locale, period))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("local_model.fee", bundle: .module)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
    }

    private var period: String {
        (overviewRange ?? .today).displayTitle(locale: locale)
    }

    private var status: String {
        if store.isChangingLocalModel, model.state != .starting {
            return QuotaL10n.string("panel.footer.updating", locale: locale)
        }
        let key = switch model.state {
        case .off: "common.off"
        case .starting: "local_model.starting"
        case .ready: "local_model.ready"
        case .idle: "local_model.idle"
        case .unavailable: "local_model.unavailable"
        }
        return QuotaL10n.format("local_model.status", locale: locale, QuotaL10n.string(key, locale: locale))
    }

    private var errorMessage: LocalizedStringResource? {
        switch store.localModelResult {
        case .busy: QuotaL10n.resource("local_model.error.busy")
        case .expired: QuotaL10n.resource("local_model.error.expired")
        case .offline: QuotaL10n.resource("local_model.error.offline")
        case .unavailable: QuotaL10n.resource("local_model.error.unavailable")
        case .accepted, nil: nil
        }
    }

    private struct Field {
        let title: String
        let value: String
        let exact: String
    }

    private func breakdown(for usage: LocalModelMetrics?) -> [Field] {
        guard let usage else { return [] }
        func count(_ key: String, _ value: Int64) -> Field {
            Field(
                title: QuotaL10n.string(key, locale: locale),
                value: MetricFormatters.formatTokens(value),
                exact: MetricFormatters.formatTokensExact(value)
            )
        }

        var fields = [
            count("usage.cost.requests", Int64(usage.requests)),
            count("local_model.input", usage.inputTokens),
            count("local_model.output", usage.outputTokens),
            count("local_model.cache_read", usage.cacheReadTokens)
        ]
        if let speed = usage.throughputTokensPerSec, speed.isFinite, speed > 0 {
            let value = String(format: speed < 0.1 ? "%.2g" : "%.1f", locale: locale, speed)
            let title = QuotaL10n.string("detail.report.stats.output_speed", table: "Detail", locale: locale)
            fields.append(Field(title: title, value: value, exact: value))
        }
        return fields
    }

    private func metricsRow(_ fields: [Field]) -> some View {
        HStack(spacing: QuotaStyle.medium) {
            ForEach(fields, id: \.title) { field in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: field.value)
                        .font(QuotaStyle.number(.headline))
                    Text(verbatim: field.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(minWidth: 64, maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func usageDetails(_ usage: LocalModelMetrics?, fields: [Field]) -> String {
        var lines = [status]
        if let usage {
            lines.append(QuotaL10n.format("local_model.tokens", locale: locale, period, MetricFormatters.formatTokensExact(usage.totalTokens)))
            lines += fields.map { QuotaL10n.format("local_model.field", locale: locale, $0.title, $0.exact) }
        }
        lines.append(QuotaL10n.string("local_model.fee", locale: locale))
        return lines.joined(separator: "\n")
    }
}
