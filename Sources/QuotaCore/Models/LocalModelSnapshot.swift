import Foundation
import QuotaShared

public struct LocalModelHistory: Hashable, Sendable {
    public let days: [String: LocalModelMetrics]
    public let timeZone: TimeZone

    public let unassigned: LocalModelMetrics

    public init(days: [String: LocalModelMetrics], timeZone: TimeZone, unassigned: LocalModelMetrics = .init()) {
        self.unassigned = unassigned
        self.days = days
        self.timeZone = timeZone
    }

    func selected(_ range: UsageRange, now: Date) -> [String: LocalModelMetrics] {
        if range == .all { return days }
        let allowed = UsageMerger.allowedDayStrings(for: range, now: now, timeZone: timeZone)
        return days.filter { allowed.contains($0.key) }
    }
}

public struct LocalModelSnapshot: Equatable, Sendable {
    public let history: LocalModelHistory
    public let updatedAt: Date

    public init(history: LocalModelHistory, updatedAt: Date) {
        self.history = history
        self.updatedAt = updatedAt
    }
}
