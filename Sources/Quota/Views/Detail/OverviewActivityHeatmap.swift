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
    private static let weekdayLabelWidth: CGFloat = 14
    private static let weekdaySpacing: CGFloat = 6
    private static let monthLabelHeight: CGFloat = 14
    private static let trailingLabelReserve: CGFloat = 22
    private static let weekdayLabels: [(row: Int, label: String)] = [
        (0, "一"),
        (2, "三"),
        (4, "五")
    ]

    @State private var containerWidth: CGFloat = 680

    var body: some View {
        let weekCount = max(1, model.weeks.count)
        let scrollViewportWidth = max(0, containerWidth - Self.weekdayLabelWidth - Self.weekdaySpacing)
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
            HStack(alignment: .top, spacing: Self.weekdaySpacing) {
                VStack(alignment: .trailing, spacing: 4) {
                    Color.clear
                        .frame(width: Self.weekdayLabelWidth, height: Self.monthLabelHeight)

                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .frame(width: Self.weekdayLabelWidth, height: 7 * pitch - Self.cellSpacing)
                        ForEach(Self.weekdayLabels, id: \.row) { entry in
                            Text(entry.label)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .frame(width: Self.weekdayLabelWidth, height: cellSize, alignment: .trailing)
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
                    Text("少")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    HStack(spacing: Self.cellSpacing) {
                        ForEach(0..<5, id: \.self) { level in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(cellColor(level: level))
                                .frame(width: 10, height: 10)
                        }
                    }
                    Text("多")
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
                    Text(item.title)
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
            return "\(day.date)\nToken：\(tokText)\nAPI 估算：\(costText)"
        }
        let reqText = MetricFormatters.formatTokensExact(Int64(day.requests))
        return "\(day.date)\nToken：\(tokText)\n请求：\(reqText)\nAPI 估算：\(costText)"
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
