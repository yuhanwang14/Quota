import QuotaCore
import SwiftUI

struct OverviewActivityHeatmap: View {
    let model: OverviewHeatmapModel
    let range: UsageRange
    let reduceTransparency: Bool
    var hideRequestCounts: Bool = false
    @Binding var hoveredDay: OverviewDayPoint?

    private static let minCellSize: CGFloat = 10
    private static let maxCellSize: CGFloat = 18
    private static let cellSpacing: CGFloat = 2
    private static let monthLabelHeight: CGFloat = 14
    private static let trailingLabelReserve: CGFloat = 22
    private static let weekdayLabelKeys: [(row: Int, key: String)] = [
        (0, "detail.report.heatmap.weekday.mon"),
        (2, "detail.report.heatmap.weekday.wed"),
        (4, "detail.report.heatmap.weekday.fri")
    ]

    @State private var containerWidth: CGFloat = 680
    @Environment(\.locale) private var locale

    var body: some View {
        let isChinese = AppLocalization.resolvedLanguageCode(for: locale) == "zh-Hans"
        let weekdayLabelWidth: CGFloat = isChinese ? 14 : 24
        let weekdaySpacing: CGFloat = 6
        let weekCount = max(1, model.weeks.count)
        let scrollViewportWidth = max(0, containerWidth - weekdayLabelWidth - weekdaySpacing)
        let availableGridWidth = max(0, scrollViewportWidth - Self.trailingLabelReserve)
        let cellSize = PanelUsageVisualData.heatmapCellSize(
            weekCount: weekCount,
            availableWidth: availableGridWidth,
            spacing: Self.cellSpacing,
            minSize: Self.minCellSize,
            maxSize: Self.maxCellSize
        )
        let pitch = cellSize + Self.cellSpacing
        let cornerRadius = max(2, min(3.5, cellSize * 0.2))
        let contentWidth = CGFloat(weekCount) * pitch - Self.cellSpacing + Self.trailingLabelReserve
        let needsHorizontalScroll = contentWidth > scrollViewportWidth + 0.5

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: weekdaySpacing) {
                VStack(alignment: .trailing, spacing: 4) {
                    Color.clear
                        .frame(width: weekdayLabelWidth, height: Self.monthLabelHeight)

                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .frame(width: weekdayLabelWidth, height: 7 * pitch - Self.cellSpacing)
                        ForEach(Self.weekdayLabelKeys, id: \.row) { entry in
                            Text(verbatim: QuotaL10n.string(entry.key, table: "Detail", locale: locale))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(width: weekdayLabelWidth, height: cellSize, alignment: .trailing)
                                .offset(y: CGFloat(entry.row) * pitch)
                        }
                    }
                }

                Group {
                    if needsHorizontalScroll {
                        ScrollView(.horizontal, showsIndicators: false) {
                            heatmapGridContent(
                                cellSize: cellSize,
                                pitch: pitch,
                                cornerRadius: cornerRadius,
                                contentWidth: contentWidth
                            )
                        }
                        .defaultScrollAnchor(range == .all ? .trailing : .leading)
                    } else {
                        heatmapGridContent(
                            cellSize: cellSize,
                            pitch: pitch,
                            cornerRadius: cornerRadius,
                            contentWidth: contentWidth
                        )
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                let clamped = max(0, newWidth)
                if abs(clamped - containerWidth) > 0.5 {
                    containerWidth = clamped
                }
            }

            HStack {
                Spacer()
                HStack(spacing: 4) {
                    Text("detail.report.heatmap.less", tableName: "Detail", bundle: .module)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    HStack(spacing: Self.cellSpacing) {
                        ForEach(0..<5, id: \.self) { level in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(cellColor(level: level))
                                .frame(width: 10, height: 10)
                        }
                    }
                    Text("detail.report.heatmap.more", tableName: "Detail", bundle: .module)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func heatmapGridContent(
        cellSize: CGFloat,
        pitch: CGFloat,
        cornerRadius: CGFloat,
        contentWidth: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .leading) {
                Color.clear
                    .frame(width: contentWidth, height: Self.monthLabelHeight)
                ForEach(model.monthLabels) { item in
                    Text(verbatim: item.title(locale: locale))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .fixedSize()
                        .offset(x: CGFloat(item.columnIndex) * pitch)
                }
            }

            Canvas { context, _ in
                for (column, week) in model.weeks.enumerated() {
                    for (row, cell) in week.cells.enumerated() where cell.inWindow {
                        let cellRect = CGRect(
                            x: CGFloat(column) * pitch,
                            y: CGFloat(row) * pitch,
                            width: cellSize,
                            height: cellSize
                        )
                        context.fill(
                            Path(roundedRect: cellRect, cornerRadius: cornerRadius, style: .continuous),
                            with: .color(cellColor(level: cell.level))
                        )
                    }
                }
            }
            .frame(
                width: max(0, CGFloat(model.weeks.count) * pitch - Self.cellSpacing),
                height: 7 * pitch - Self.cellSpacing
            )
            .overlay(alignment: .topLeading) {
                if let position = hoveredCellPosition {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.6), lineWidth: 1)
                        .frame(width: cellSize, height: cellSize)
                        .offset(x: CGFloat(position.column) * pitch, y: CGFloat(position.row) * pitch)
                        .allowsHitTesting(false)
                }
            }
            .padding(.trailing, Self.trailingLabelReserve)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    let day = model.day(at: location, pitch: pitch)
                    if day?.date != hoveredDay?.date {
                        hoveredDay = day
                    }
                case .ended:
                    hoveredDay = nil
                }
            }
            .hoverCard(hoveredTooltipText)
        }
    }

    private var hoveredCellPosition: (column: Int, row: Int)? {
        hoveredDay.flatMap { model.cellPosition(of: $0.date) }
    }

    private var hoveredTooltipText: String {
        guard let day = hoveredDay else { return "" }
        let tokText = MetricFormatters.formatTokensTooltip(day.totalTokens)
        let costText = day.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"
        if hideRequestCounts {
            return QuotaL10n.format("detail.report.heatmap.tooltip_no_requests", table: "Detail", locale: locale, day.date, tokText, costText)
        }
        let reqText = MetricFormatters.formatTokensExact(Int64(day.requests))
        return QuotaL10n.format("detail.report.heatmap.tooltip", table: "Detail", locale: locale, day.date, tokText, reqText, costText)
    }

    private func cellColor(level: Int) -> Color {
        switch level {
        case 1: return Color.accentColor.opacity(0.26)
        case 2: return Color.accentColor.opacity(0.48)
        case 3: return Color.accentColor.opacity(0.74)
        case 4: return Color.accentColor
        default: return Color.primary.opacity(reduceTransparency ? 0.10 : 0.06)
        }
    }
}
