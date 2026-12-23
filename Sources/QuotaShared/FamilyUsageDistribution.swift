import Foundation

public struct FamilyUsageDistribution: Equatable, Sendable {
    public struct Entry: Identifiable, Equatable, Sendable {
        public var id: CompanionModelFamily { usage.family }
        public let usage: FamilyUsage
        public let rank: Int
        public let share: Double
        public let sector: Range<Double>

        public var percentage: String {
            if share == 1 { return "100%" }
            if share < 0.0001 { return "<0.01%" }
            if share >= 0.9995 { return ">99.9%" }
            let digits = share < 0.01 ? 2 : 1
            return String(format: "%.*f%%", digits, share * 100)
        }
    }

    public let cards: [FamilyUsage]
    public let ranked: [Entry]

    public init(_ totals: [FamilyUsage]) {
        var counts: [CompanionModelFamily: Int64] = [:]
        for item in totals where item.tokens > 0 {
            counts[item.family] = SaturatingMath.add(counts[item.family, default: 0], item.tokens)
        }
        cards = FamilyUsage.ordered(counts)
        let sorted = cards.sorted { $0.tokens > $1.tokens }
        let weight = sorted.reduce(0.0) { $0 + Double($1.tokens) }
        var prefix = 0.0
        ranked = sorted.enumerated().map { index, item in
            let start = prefix / weight
            prefix += Double(item.tokens)
            let fraction = Double(item.tokens) / weight
            return Entry(
                usage: item,
                rank: index + 1,
                share: sorted.count == 1 ? 1 : min(1.0.nextDown, fraction),
                sector: start..<(prefix / weight)
            )
        }
    }

    public func entry(atTurn turn: Double) -> Entry? {
        ranked.first { $0.sector.contains(turn) }
    }
}
