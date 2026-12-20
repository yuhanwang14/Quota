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
        return ordered(sums)
    }

    static func ordered(_ counts: [CompanionModelFamily: Int64]) -> [Self] {
        CompanionModelFamily.allCases.compactMap { family in
            guard let tokens = counts[family], tokens > 0 else { return nil }
            return Self(family: family, tokens: tokens)
        }
    }

    static func legacyTotals(_ totals: [Self]?) -> [Self]? {
        guard let totals else { return nil }
        var counts: [CompanionModelFamily: Int64] = [:]
        for item in totals {
            let family = CompanionModelFamily.originalUsageFamilies.contains(item.family) ? item.family : .other
            counts[family] = SaturatingMath.add(counts[family, default: 0], item.tokens)
        }
        return ordered(counts)
    }

    static func restored(_ legacy: [Self]?, extra: AdditionalFamilyTokens?) -> [Self]? {
        guard let legacy else { return nil }
        var counts = Dictionary(legacy.map { ($0.family, $0.tokens) }, uniquingKeysWith: SaturatingMath.add)
        if let extra {
            for (family, tokens) in extra.values {
                counts[family] = tokens
                counts[.other] = SaturatingMath.clampedSub(counts[.other, default: 0], tokens)
            }
        }
        return ordered(counts)
    }

    static func isValid(_ totals: [Self]?) -> Bool {
        guard let totals else { return true }
        let allowed = CompanionModelFamily.originalUsageFamilies
        return totals.count <= allowed.count
            && totals.allSatisfy { $0.tokens > 0 && allowed.contains($0.family) }
            && Set(totals.map(\.family)).count == totals.count
    }
}

struct AdditionalFamilyTokens: Codable, Sendable, Equatable {
    let values: [CompanionModelFamily: Int64]

    init?(_ counts: [CompanionModelFamily: Int64]) {
        let additions = counts.filter {
            $0.value > 0 && !CompanionModelFamily.originalUsageFamilies.contains($0.key)
        }
        guard !additions.isEmpty else { return nil }
        values = additions
    }

    init?(_ totals: [FamilyUsage]?) {
        guard let totals else { return nil }
        self.init(Dictionary(totals.map { ($0.family, $0.tokens) }, uniquingKeysWith: SaturatingMath.add))
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: Int64].self)
        var counts: [CompanionModelFamily: Int64] = [:]
        for (key, count) in raw {
            guard let family = CompanionModelFamily(rawValue: key) else { continue }
            guard count > 0, !CompanionModelFamily.originalUsageFamilies.contains(family) else {
                throw CompanionSnapshotError.invalidContent(field: "extraFamilyTokens")
            }
            counts[family] = count
        }
        values = counts
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) }))
    }

    func fits(_ legacy: [FamilyUsage]?) -> Bool {
        var available = legacy?.first { $0.family == .other }?.tokens ?? 0
        for count in values.values {
            guard count <= available else { return false }
            available -= count
        }
        return true
    }
}

public extension CompanionUsageSummary {
    var familyUsage: [FamilyUsage] {
        FamilyUsage.restored(fullFamilyUsage, extra: extraFamilyTokens) ?? FamilyUsage.totals(
            models: allModels.map { ($0.family, $0.totalTokens) },
            totalTokens: totalTokens, daily: daily.map(\.measuredFamilies)
        )
    }
}
