import Foundation
import QuotaShared

struct LocalModelWindow: Codable, Hashable, Sendable {
    let start: Date
    let end: Date
    let metrics: LocalModelMetrics
    let startsWithLaunch: Bool

    init(start: Date, end: Date, metrics: LocalModelMetrics, startsWithLaunch: Bool = false) {
        self.start = start
        self.end = end
        self.metrics = metrics
        self.startsWithLaunch = startsWithLaunch
    }

    func belongs(to days: Set<String>, timeZone: TimeZone) -> Bool {
        start <= end && days.contains(TimestampNormalizer.dayString(from: start, timeZone: timeZone))
            && days.contains(TimestampNormalizer.dayString(from: end, timeZone: timeZone))
    }
}

public struct LocalModelHistory: Hashable, Sendable {
    public let days: [String: LocalModelMetrics]
    public let timeZone: TimeZone

    public let unassigned: LocalModelMetrics
    private let windows: [LocalModelWindow]

    public init(days: [String: LocalModelMetrics], timeZone: TimeZone, unassigned: LocalModelMetrics = .init()) {
        self.unassigned = unassigned
        self.days = days
        self.timeZone = timeZone
        windows = []
    }

    public init(log: LocalModelLog, timeZone: TimeZone) {
        self.days = log.days
        self.timeZone = timeZone
        unassigned = log.unassigned
        windows = log.windows
    }

    private init(days: [String: LocalModelMetrics], windows: [LocalModelWindow], timeZone: TimeZone) {
        self.days = days
        self.windows = windows
        self.unassigned = windows.reduce(LocalModelMetrics()) { $0.adding($1.metrics) }
        self.timeZone = timeZone
    }

    func dated(using reports: [UsageReport?]) -> Self {
        guard !windows.isEmpty, windows.reduce(LocalModelMetrics(), { $0.adding($1.metrics) }) == unassigned else {
            return self
        }
        let evidence = SplashDateEvidence(reports: reports, timeZone: timeZone)
        let assignments = evidence.match(windows, excluding: Set(days.keys), timeZone: timeZone)
        guard !assignments.isEmpty else { return self }
        var verified = days
        var remaining: [LocalModelWindow] = []
        for (index, item) in windows.enumerated() {
            if let date = assignments[index] {
                verified[date] = item.metrics
            } else {
                remaining.append(item)
            }
        }
        return Self(days: verified, windows: remaining, timeZone: timeZone)
    }

    func undated(in range: UsageRange, now: Date) -> LocalModelMetrics {
        guard range != .all else { return unassigned }
        guard !windows.isEmpty else { return .init() }
        let allowed = UsageMerger.allowedDayStrings(for: range, now: now, timeZone: timeZone)
        return windows.reduce(LocalModelMetrics()) { total, batch in
            batch.belongs(to: allowed, timeZone: timeZone) ? total.adding(batch.metrics) : total
        }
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
