import QuotaCore
import SwiftUI

struct DetailOcxView: View {
    let store: AppStore
    @Environment(\.locale) private var locale

    var body: some View {
        let range = store.detailOcxRange
        let surface = store.detailOcxSurface
        let state = store.snapshot.usageState(for: range, surface: surface)

        UsageReportTemplateView(
            store: store,
            title: QuotaL10n.resource("sidebar.ocx"),
            sourceFilter: .ocx,
            range: Binding(
                get: { store.detailOcxRange },
                set: { store.selectDetailOcxQuery(range: $0, surface: store.detailOcxSurface) }
            ),
            ocxSurface: Binding(
                get: { store.detailOcxSurface },
                set: { store.selectDetailOcxQuery(range: store.detailOcxRange, surface: $0) }
            ),
            showAllBreakdownTabs: true,
            emptyBehavior: state.value == nil
                ? .placeholder(
                    isRefreshing: state.isRefreshing,
                    error: state.lastError,
                    emptyMessage: QuotaL10n.string("detail.ocx.empty", table: "Detail", locale: locale),
                    onRetry: { store.retrySource(.ocxUsage(range, surface)) }
                )
                : nil,
            refreshHelp: QuotaL10n.string("detail.ocx.refresh_help", table: "Detail", locale: locale),
            onRefresh: {
                store.retrySource(.ocxUsage(range, surface))
            }
        ) {
            if let err = state.lastError, state.value != nil {
                DetailNoticeBanner(
                    message: QuotaL10n.format("detail.common.refresh_failed_cached", table: "Detail", locale: locale, err.displayShortDescription(locale: locale)),
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    reduceTransparency: store.reduceTransparency,
                    actionTitle: QuotaL10n.resource("detail.common.retry", table: "Detail")
                ) {
                    store.retrySource(.ocxUsage(range, surface))
                }
            }
        } belowTemplate: { report in
            if let cb = report?.coverageBreakdown {
                OcxCoverageBreakdownCard(
                    coverageBreakdown: cb,
                    reduceTransparency: store.reduceTransparency
                )
            }
        }
    }
}

private struct OcxCoverageBreakdownCard: View {
    let coverageBreakdown: OverviewCoverageBreakdown
    let reduceTransparency: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        let cb = coverageBreakdown
        let total = max(1, cb.totalRequests)
        let reqKey = cb.totalRequests == 1 ? "detail.common.requests_count.one" : "detail.common.requests_count.other"

        DetailCard(reduceTransparency: reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("detail.ocx.coverage.title", tableName: "Detail", bundle: .module)
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text(verbatim: QuotaL10n.format(reqKey, table: "Detail", locale: locale, MetricFormatters.formatTokensExact(Int64(cb.totalRequests))))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                GeometryReader { proxy in
                    let w = max(0, proxy.size.width)
                    HStack(spacing: 1) {
                        segment(width: w * CGFloat(max(0, cb.reportedRequestsOrNil ?? 0)) / CGFloat(total), color: .green)
                        segment(width: w * CGFloat(max(0, cb.estimatedRequestsOrNil ?? 0)) / CGFloat(total), color: .blue)
                        segment(width: w * CGFloat(max(0, cb.unreportedRequestsOrNil ?? 0)) / CGFloat(total), color: Color.secondary.opacity(0.75))
                        segment(width: w * CGFloat(max(0, cb.unsupportedRequestsOrNil ?? 0)) / CGFloat(total), color: Color.secondary.opacity(0.45))
                        segment(width: w * CGFloat(max(0, cb.unclassifiedRequests)) / CGFloat(total), color: Color.secondary.opacity(0.25))
                    }
                    .clipShape(Capsule(style: .continuous))
                }
                .frame(height: 8)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        legendItem(titleKey: "detail.ocx.coverage.reported", count: cb.reportedRequestsOrNil, color: .green)
                        legendItem(titleKey: "detail.ocx.coverage.estimated", count: cb.estimatedRequestsOrNil, color: .blue)
                        legendItem(titleKey: "detail.ocx.coverage.unreported", count: cb.unreportedRequestsOrNil, color: Color.secondary.opacity(0.75))
                        legendItem(titleKey: "detail.ocx.coverage.unsupported", count: cb.unsupportedRequestsOrNil, color: Color.secondary.opacity(0.45))
                        legendItem(titleKey: "detail.ocx.coverage.unclassified", count: cb.unclassifiedRequests, color: Color.secondary.opacity(0.25))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 16) {
                            legendItem(titleKey: "detail.ocx.coverage.reported", count: cb.reportedRequestsOrNil, color: .green)
                            legendItem(titleKey: "detail.ocx.coverage.estimated", count: cb.estimatedRequestsOrNil, color: .blue)
                            legendItem(titleKey: "detail.ocx.coverage.unreported", count: cb.unreportedRequestsOrNil, color: Color.secondary.opacity(0.75))
                        }
                        HStack(spacing: 16) {
                            legendItem(titleKey: "detail.ocx.coverage.unsupported", count: cb.unsupportedRequestsOrNil, color: Color.secondary.opacity(0.45))
                            legendItem(titleKey: "detail.ocx.coverage.unclassified", count: cb.unclassifiedRequests, color: Color.secondary.opacity(0.25))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func segment(width: CGFloat, color: Color) -> some View {
        if width > 0 {
            Rectangle()
                .fill(color)
                .frame(width: width)
        }
    }

    private func legendItem(titleKey: String, count: Int?, color: Color) -> some View {
        let countText = count.map { MetricFormatters.formatTokensExact(Int64($0)) } ?? "—"
        let title = QuotaL10n.string(titleKey, table: "Detail", locale: locale)
        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(verbatim: "\(title) \(countText)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}
