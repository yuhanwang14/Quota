import Foundation

public struct FamilyUsage: Identifiable, Codable, Sendable, Equatable {
    public var id: CompanionModelFamily { family }
    public let family: CompanionModelFamily
    public let tokens: Int64

    public static func totals(
        models: [(family: CompanionModelFamily, tokens: Int64)],
        totalTokens: Int64,
        daily: @autoclosure () -> [[CompanionModelFamily: Int64]]
    ) -> [Self] {
        var sums: [CompanionModelFamily: Int64] = [:]
        for entry in models where entry.tokens > 0 {
            sums[entry.family] = SaturatingMath.add(sums[entry.family, default: 0], entry.tokens)
        }
        let covered = sums.values.reduce(Int64(0), SaturatingMath.add)
        let gap = SaturatingMath.clampedSub(totalTokens, covered)
        if gap > 0 {
            var days: [CompanionModelFamily: Int64] = [:]
            for day in daily() {
                for (family, tokens) in day where family != .other && tokens > 0 {
                    days[family] = SaturatingMath.add(days[family, default: 0], tokens)
                }
            }
            let uncovered = days.reduce(Int64(0)) { result, entry in
                SaturatingMath.add(result, SaturatingMath.clampedSub(entry.value, sums[entry.key, default: 0]))
            }
            if uncovered <= gap {
                sums.merge(days, uniquingKeysWith: max)
                sums[.other] = SaturatingMath.add(sums[.other, default: 0], gap - uncovered)
            } else {
                sums[.other] = SaturatingMath.add(sums[.other, default: 0], gap)
            }
        }
        return CompanionModelFamily.allCases.compactMap { family in
            guard let tokens = sums[family], tokens > 0 else { return nil }
            return Self(family: family, tokens: tokens)
        }
    }

    static func isValid(_ totals: [Self]?) -> Bool {
        guard let totals else { return true }
        return totals.count <= CompanionModelFamily.allCases.count
            && totals.allSatisfy { $0.tokens > 0 }
            && Set(totals.map(\.family)).count == totals.count
    }
}

public extension CompanionUsageSummary {
    var familyUsage: [FamilyUsage] {
        fullFamilyUsage ?? FamilyUsage.totals(
            models: allModels.map { ($0.family, $0.totalTokens) },
            totalTokens: totalTokens, daily: daily.map(\.measuredFamilies)
        )
    }
}
