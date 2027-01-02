import AppKit
import Charts
import QuotaCore
import SwiftUI

@MainActor
enum UsageBarLabelLayout {
    typealias Slot = (id: String, date: Date, totalTokens: Int64)

    struct Label: Identifiable {
        let id: String
        let text: String
        let frame: CGRect
    }

    static let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)

    static func placements(
        slots: [Slot],
        movingAverageValues: [Double],
        yUpperBound: Double?,
        plotSize: CGSize,
        barRange: (Date) -> ClosedRange<CGFloat>?,
        yPosition: (Double) -> CGFloat?
    ) -> [Label] {
        guard plotSize.width > 0, plotSize.height > 0 else { return [] }
        let candidates = PanelUsageVisualData.buildBarTopLabels(
            slots: slots,
            movingAverageValues: movingAverageValues,
            yUpperBound: yUpperBound,
            plotHeight: plotSize.height
        ).sorted {
            $0.totalTokens == $1.totalTokens ? $0.date > $1.date : $0.totalTokens > $1.totalTokens
        }
        guard !candidates.isEmpty else { return [] }

        var obstacles: [CGRect] = []
        if candidates.count > 1 {
            var previous: CGPoint?
            for (index, slot) in slots.enumerated() {
                guard let range = barRange(slot.date) else { continue }
                if slot.totalTokens > 0, let y = yPosition(Double(slot.totalTokens)) {
                    obstacles.append(CGRect(
                        x: range.lowerBound, y: y,
                        width: range.upperBound - range.lowerBound, height: plotSize.height - y
                    ))
                }
                if movingAverageValues.indices.contains(index), let y = yPosition(movingAverageValues[index]) {
                    let x = (range.lowerBound + range.upperBound) / 2
                    if let previous {
                        obstacles.append(CGRect(
                            x: min(x, previous.x), y: min(y, previous.y),
                            width: abs(x - previous.x), height: abs(y - previous.y)
                        ))
                    }
                    previous = CGPoint(x: x, y: y)
                }
            }
        }

        var labels: [Label] = []
        for candidate in candidates {
            guard let range = barRange(candidate.date), let y = yPosition(candidate.yAnchor) else { continue }
            let text = MetricFormatters.formatTokens(candidate.totalTokens)
            let size = (text as NSString).size(withAttributes: [.font: font])
            let width = ceil(size.width)
            let height = ceil(size.height)
            guard width + 4 <= plotSize.width, height + 3 <= y, y <= plotSize.height else { continue }
            let center = (range.lowerBound + range.upperBound) / 2
            guard (0...plotSize.width).contains(center) else { continue }
            let frame = CGRect(
                x: min(max(2, center - width / 2), plotSize.width - width - 2),
                y: max(0, y - height - 4), width: width, height: height
            )
            let textClearance = frame.insetBy(dx: -6, dy: -3)
            let markClearance = frame.insetBy(dx: -2, dy: -3)
            guard !labels.contains(where: { $0.frame.intersects(textClearance) }),
                  !obstacles.contains(where: { $0.intersects(markClearance) }) else { continue }
            labels.append(Label(id: candidate.id, text: text, frame: frame))
        }
        return labels
    }
}

extension View {
    func usageBarLabels(
        slots: [UsageBarLabelLayout.Slot],
        movingAverageValues: [Double],
        yUpperBound: Double?,
        timeZone: TimeZone,
        weeklyBarWidth: CGFloat? = nil
    ) -> some View {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return chartBackground { proxy in
            GeometryReader { geometry in
                if let plot = proxy.plotFrame {
                    let frame = geometry[plot]
                    let labels = UsageBarLabelLayout.placements(
                        slots: slots,
                        movingAverageValues: movingAverageValues,
                        yUpperBound: yUpperBound,
                        plotSize: frame.size,
                        barRange: { date in
                            if let weeklyBarWidth {
                                guard let x = proxy.position(forX: date) else { return nil }
                                return (x - weeklyBarWidth / 2)...(x + weeklyBarWidth / 2)
                            }
                            guard let day = calendar.dateInterval(of: .day, for: date),
                                  let start = proxy.position(forX: day.start),
                                  let end = proxy.position(forX: day.end) else { return nil }
                            return min(start, end)...max(start, end)
                        },
                        yPosition: { proxy.position(forY: $0) }
                    )
                    ForEach(labels) { label in
                        Text(verbatim: label.text)
                            .font(Font(UsageBarLabelLayout.font))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                            .position(x: frame.minX + label.frame.midX, y: frame.minY + label.frame.midY)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
