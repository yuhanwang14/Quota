import QuotaDesign
import QuotaShared
import SwiftUI

extension CompanionSnapshot {
    func localModelUsage(for range: CompanionUsageRange, at date: Date) -> LocalModelMetrics? {
        guard range != .today || Self.isSameMacDay(generatedAt, as: date, timeZoneIdentifier: timeZoneIdentifier) else {
            return nil
        }
        return localModel?.usage(for: range)
    }
}

struct LocalModelCard: View {
    let store: CompanionStore
    let model: LocalModelSummary
    let today: LocalModelMetrics?
    let stale: Bool
    @State private var requestedEnabled: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: QuotaStyle.medium) {
            if model.remoteControlEnabled {
                Toggle(isOn: Binding(get: { model.state.isEnabled }, set: { request($0) })) {
                    identity
                }
                .toggleStyle(.switch)
                .tint(.indigo)
                .disabled(!canChange)
                .id(changing)
            } else {
                identity
            }
            if stale {
                HStack {
                    Label("phone.local_model.stale", systemImage: "clock.badge.exclamationmark")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("phone.sync.action.sync_now", systemImage: "arrow.clockwise") {
                        Task { await store.refresh() }
                    }
                    .disabled(store.isSyncing)
                }
                .font(.subheadline)
            } else if canChange, let requestedEnabled, requestedEnabled != model.state.isEnabled, let error {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("phone.local_model.retry", systemImage: "arrow.clockwise") {
                        request(requestedEnabled)
                    }
                }
                .font(.subheadline)
            }
            Divider()
            LocalModelFigures {
                LocalModelFigure("phone.local_model.today_tokens", tokens: today?.totalTokens)
                LocalModelFigure("phone.usage.metric.requests", value: today.map { MetricFormatters.formatTokensExact(Int64($0.requests)) })
                LocalModelFigure("phone.local_model.api_fee", value: String(localized: "phone.local_model.fee_value"))
            }
        }
        .buttonStyle(.bordered)
        .cardSurface()
        .onChange(of: model.state.isEnabled) { _, enabled in
            if requestedEnabled == enabled { requestedEnabled = nil }
        }
        .onChange(of: model.remoteControlEnabled) { _, _ in requestedEnabled = nil }
    }

    private var identity: some View {
        HStack(spacing: QuotaStyle.medium) {
            LocalModelIcon()
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: LocalModelSummary.displayName).font(.headline)
                HStack(spacing: 5) {
                    if changing || model.state == .starting {
                        ProgressView().controlSize(.mini).accessibilityHidden(true)
                    }
                    Text(status).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var changing: Bool { model.remoteControlEnabled && store.isChangingLocalModel }

    private var canChange: Bool {
        model.remoteControlEnabled && !changing && model.state != .starting && model.state != .unavailable && !stale
    }

    private var status: LocalizedStringKey {
        if changing { return "phone.sync.status.nothing_synced" }
        switch model.state {
        case .off: return "phone.local_model.off"
        case .starting: return "phone.local_model.starting"
        case .ready: return "phone.local_model.ready"
        case .idle: return "phone.local_model.idle"
        case .unavailable: return "phone.local_model.unavailable"
        }
    }

    private var error: LocalizedStringKey? {
        switch store.localModelResult {
        case .busy: "phone.local_model.busy"
        case .offline: "phone.local_model.offline"
        case .expired: "phone.local_model.expired"
        case .unavailable: "phone.local_model.failed"
        case .accepted, nil: nil
        }
    }

    private func request(_ enabled: Bool) {
        guard canChange, model.state.isEnabled != enabled else { return }
        Task {
            guard !store.isChangingLocalModel, let latest = store.snapshot?.localModel,
                  latest.revision == model.revision, latest.remoteControlEnabled,
                  latest.state == model.state else { return }
            requestedEnabled = enabled
            await store.setLocalModelEnabled(enabled)
        }
    }
}

struct LocalModelUsageCard: View {
    let metrics: LocalModelMetrics
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let stacked = size >= .xxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: QuotaStyle.small))
            : AnyLayout(HStackLayout(spacing: QuotaStyle.small))
        VStack(alignment: .leading, spacing: QuotaStyle.medium) {
            layout {
                HStack(spacing: QuotaStyle.small) {
                    LocalModelIcon()
                    Text(verbatim: LocalModelSummary.displayName)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                }
                if let speed = metrics.throughputTokensPerSec {
                    if !stacked { Spacer(minLength: 0) }
                    let value = speed.formatted(.number.precision(.fractionLength(1)).locale(locale))
                    Text(LocalizedStringResource("phone.local_model.speed", defaultValue: "\(value) tok/s"))
                        .font(QuotaStyle.number(.subheadline))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(AppLocalization.format(
                            "phone.local_model.speed_accessibility", bundle: .main, locale: locale, value
                        ))
                }
            }
            LocalModelFigures {
                LocalModelFigure("phone.usage.tokens_unit", tokens: metrics.totalTokens)
                LocalModelFigure("phone.usage.metric.requests", value: MetricFormatters.formatTokensExact(Int64(metrics.requests)))
                LocalModelFigure("phone.local_model.api_fee", value: String(localized: "phone.local_model.fee_value"))
            }
            Divider()
            LocalModelFigures {
                LocalModelFigure("phone.local_model.input", tokens: metrics.inputTokens)
                LocalModelFigure("phone.local_model.output", tokens: metrics.outputTokens)
                LocalModelFigure("phone.local_model.cache_read", tokens: metrics.cacheReadTokens)
            }
        }
        .cardSurface()
    }
}

private struct LocalModelIcon: View {
    var body: some View {
        Image(systemName: "cpu")
            .font(.title3)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(.indigo)
            .padding(7)
            .background(.indigo.opacity(0.12), in: .rect(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

private struct LocalModelFigures<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: QuotaStyle.small))
            : AnyLayout(HStackLayout(alignment: .top, spacing: QuotaStyle.small))
        layout { content }
    }
}

private struct LocalModelFigure: View {
    let label: LocalizedStringKey
    let value: String?
    let tokens: Int64?

    init(_ label: LocalizedStringKey, value: String?) {
        self.label = label
        self.value = value
        tokens = nil
    }

    init(_ label: LocalizedStringKey, tokens: Int64?) {
        self.label = label
        self.tokens = tokens
        value = tokens.map(MetricFormatters.formatTokens)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.footnote).foregroundStyle(.secondary)
            Text(verbatim: value ?? "—")
                .font(QuotaStyle.number(.headline))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(spokenValue)
    }

    private var spokenValue: Text {
        if let tokens {
            return Text(LocalizedStringResource("phone.usage.model.tokens", defaultValue: "\(tokens) tokens"))
        }
        return value.map { Text(verbatim: $0) } ?? Text("phone.local_model.no_data")
    }
}
