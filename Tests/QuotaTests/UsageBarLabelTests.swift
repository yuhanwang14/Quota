import Foundation
import QuotaCore
import Testing

@testable import Quota

@MainActor
struct UsageBarLabelTests {
    private func labels(
        _ millions: [Int64],
        width: CGFloat,
        height: CGFloat = 142,
        window: Int? = nil,
        barWidth: CGFloat = 8,
        padding: (leading: CGFloat, trailing: CGFloat) = (0, 0)
    ) -> [UsageBarLabelLayout.Label] {
        let slots: [UsageBarLabelLayout.Slot] = millions.enumerated().map { index, value in
            (String(index), Date(timeIntervalSinceReferenceDate: Double(index)), value * 1_000_000)
        }
        let averages: [Double] = window.map { count in
            slots.indices.map { index in
                let samples = slots[max(0, index - count + 1)...index]
                return samples.reduce(0.0) { $0 + Double($1.totalTokens) } / Double(samples.count)
            }
        } ?? []
        let upper = PanelUsageVisualData.barChartYUpperBound(
            barTotals: slots.map(\.totalTokens), movingAverageValues: averages
        )
        return UsageBarLabelLayout.placements(
            slots: slots, movingAverageValues: averages, yUpperBound: upper,
            plotSize: CGSize(width: width, height: height),
            barRange: { date in
                let step = (width - padding.leading - padding.trailing) / CGFloat(slots.count)
                let x = padding.leading + (date.timeIntervalSinceReferenceDate + 0.5) * step
                return (x - barWidth / 2)...(x + barWidth / 2)
            },
            yPosition: { value in upper.map { height * (1 - value / $0) } }
        )
    }

    @Test func sparseClustersKeepPeakAndIsolatedValuesAcrossResizes() {
        let values: [Int64] = [155, 195, 45, 0, 0, 0, 0, 1400, 1380, 425, 515, 7000]
            + Array(repeating: 0, count: 26) + [3, 0, 0, 8]
        for width in stride(from: CGFloat(240), through: 1400, by: 20) {
            let height: CGFloat = width < 340 ? 102 : 152
            let visible = labels(
                values, width: width, height: height, window: 4,
                padding: width < 340 ? (10, 18) : (12, 20)
            )
            #expect(visible.first?.id == "11")
            #expect(visible.contains { $0.id == "1" })
            if width >= 300 {
                #expect(visible.contains { $0.id == "7" })
            }
            #expect(visible.contains { $0.id == "41" })
            for (index, label) in visible.enumerated() {
                #expect(CGRect(x: 0, y: 0, width: width, height: height).contains(label.frame))
                for other in visible.dropFirst(index + 1) {
                    #expect(!label.frame.insetBy(dx: -5, dy: -2).intersects(other.frame))
                }
            }
        }
        let wide = labels(values, width: 680, window: 4)
        #expect(wide.contains { $0.id == "38" })
        #expect(!wide.contains { $0.id == "10" })
    }

    @Test func equalNeighborsFavorMostRecentAndReappearWhenSpaceAllows() {
        let week = Array(repeating: Int64(1250), count: 7)
        let narrow = labels(week, width: 224)
        #expect(narrow.first?.id == "6")
        #expect(narrow.count < week.count)
        #expect(labels(week, width: 540).count == week.count)
        #expect(labels(Array(repeating: 1250, count: 30), width: 900, window: 7).map(\.id) == ["29"])
    }

    @Test func edgeLabelsStayInBoundsWithoutLosingTheirBars() {
        let values: [Int64] = [1234] + Array(repeating: 0, count: 65) + [3001]
        let visible = labels(values, width: 280, height: 100, window: 4)
        #expect(visible.map(\.id) == ["66", "0"])
        for label in visible {
            #expect(label.frame.minX >= 0)
            #expect(label.frame.maxX <= 280)
            #expect(label.frame.minY >= 0)
        }
    }

    @Test func skipsTextOnTallerNeighborOrSteepMovingAverage() {
        let values: [Int64] = [0, 0, 0, 100, 1000, 0, 0, 0]
        #expect(labels(values, width: 128, barWidth: 12).map(\.id) == ["4"])
        #expect(labels(values, width: 272).count == 2)
        #expect(labels(values, width: 272, window: 4).map(\.id) == ["4"])
    }

    @Test func emptyOrUnusablePlotsHaveNoLabels() {
        #expect(labels([], width: 300).isEmpty)
        #expect(labels([0, 0, 0], width: 300, window: 4).isEmpty)
        #expect(labels([100], width: 0).isEmpty)
        #expect(labels([100], width: 12).isEmpty)
        #expect(labels([100], width: 300, height: 8).isEmpty)
    }
}
