import QuotaCore
import SwiftUI

struct DetailOcxView: View {
    let store: AppStore

    var body: some View {
        let range = store.detailOcxRange
        let surface = store.detailOcxSurface
        let state = store.snapshot.usageState(for: range, surface: surface)

        UsageReportTemplateView(
            store: store,
            title: "ocx 代理",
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
                    emptyMessage: "暂无 ocx 代理数据",
                    onRetry: { store.retrySource(.ocxUsage(range, surface)) }
                )
                : nil,
            refreshHelp: "刷新当前查询",
            onRefresh: {
                store.retrySource(.ocxUsage(range, surface))
            }
        ) {
            if let err = state.lastError, state.value != nil {
                DetailNoticeBanner(
                    message: "刷新失败（\(err.shortDescription(locale: store.locale))），当前显示缓存",
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    reduceTransparency: store.reduceTransparency,
                    actionTitle: "重试"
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

    var body: some View {
        let cb = coverageBreakdown
        let total = max(1, cb.totalRequests)

        DetailCard(reduceTransparency: reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("覆盖率明细")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("\(MetricFormatters.formatTokensExact(Int64(cb.totalRequests))) 次")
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
                        legendItem(title: "提供方上报", count: cb.reportedRequestsOrNil, color: .green)
                        legendItem(title: "估算", count: cb.estimatedRequestsOrNil, color: .blue)
                        legendItem(title: "未上报", count: cb.unreportedRequestsOrNil, color: Color.secondary.opacity(0.75))
                        legendItem(title: "不支持", count: cb.unsupportedRequestsOrNil, color: Color.secondary.opacity(0.45))
                        legendItem(title: "未分类", count: cb.unclassifiedRequests, color: Color.secondary.opacity(0.25))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 16) {
                            legendItem(title: "提供方上报", count: cb.reportedRequestsOrNil, color: .green)
                            legendItem(title: "估算", count: cb.estimatedRequestsOrNil, color: .blue)
                            legendItem(title: "未上报", count: cb.unreportedRequestsOrNil, color: Color.secondary.opacity(0.75))
                        }
                        HStack(spacing: 16) {
                            legendItem(title: "不支持", count: cb.unsupportedRequestsOrNil, color: Color.secondary.opacity(0.45))
                            legendItem(title: "未分类", count: cb.unclassifiedRequests, color: Color.secondary.opacity(0.25))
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

    private func legendItem(title: String, count: Int?, color: Color) -> some View {
        let countText = count.map { MetricFormatters.formatTokensExact(Int64($0)) } ?? "—"
        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text("\(title) \(countText)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}
