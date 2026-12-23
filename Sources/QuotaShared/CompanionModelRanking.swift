import Foundation

public struct CompanionModelRanking: Sendable {
    public static let visibleCount = 5
    public let top: [CompanionModelRow]
    public let remaining: [CompanionModelRow]
    public let unclassified: [CompanionModelRow]

    public init(models: [CompanionModelRow]) {
        var ranked: [CompanionModelRow] = []
        var unknown: [CompanionModelRow] = []
        for model in models {
            if model.representsUnclassified {
                unknown.append(model)
            } else {
                ranked.append(model)
            }
        }
        ranked.sort { ($0.totalTokens, $0.requests) > ($1.totalTokens, $1.requests) }
        top = Array(ranked.prefix(Self.visibleCount))
        remaining = Array(ranked.dropFirst(Self.visibleCount))
        unclassified = unknown
    }

    public var remainingTokens: Int64 {
        remaining.reduce(0) { SaturatingMath.add($0, $1.totalTokens) }
    }

    public var remainingRequests: Int {
        remaining.reduce(0) { SaturatingMath.addInt($0, $1.requests) }
    }

    public var completeRemainingRequests: Int? {
        remaining.allSatisfy { $0.completeRequests != nil } ? remainingRequests : nil
    }

    public var remainingCostUsd: Double? {
        var total: Double?
        for model in remaining {
            guard let amount = model.estimatedCostUsd, amount.isFinite, amount >= 0 else { continue }
            let sum = (total ?? 0) + amount
            guard sum.isFinite else { return nil }
            total = sum
        }
        return total
    }
}
