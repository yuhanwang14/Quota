import Foundation

public struct OcxCalendarWindow: Hashable, Sendable {
    let range: UsageRange
    let surface: UsageSurface
    let since: Int64
    let until: Int64
    let timeZone: TimeZone

    var end: Date { Date(timeIntervalSince1970: Double(until) / 1_000) }
    var day: String { TimestampNormalizer.dayString(from: end, timeZone: timeZone) }

    static func needsCorrection(_ report: UsageReport, timeZone: TimeZone) -> Bool {
        guard let expectedStart = report.range.start(endingAt: report.generatedAt, timeZone: timeZone),
              let reportedStart = report.since, abs(reportedStart.timeIntervalSince(expectedStart)) < 0.001
        else { return true }
        let last = TimestampNormalizer.dayString(from: report.generatedAt, timeZone: timeZone)
        let first = TimestampNormalizer.dayString(from: expectedStart, timeZone: timeZone)
        guard report.days.allSatisfy({ $0.date >= first && $0.date <= last }),
              report.summary.requests == 0 && report.summary.totalTokens == 0 || !report.days.isEmpty else { return true }
        return report.range != .today && report.until != report.generatedAt
            && containsClockChange(from: expectedStart, to: report.generatedAt, in: timeZone)
    }

    static func containsClockChange(from start: Date, to end: Date, in timeZone: TimeZone) -> Bool {
        if timeZone.secondsFromGMT(for: start) != timeZone.secondsFromGMT(for: end) { return true }
        return timeZone.nextDaylightSavingTimeTransition(after: start).map { $0 <= end } ?? false
    }

    init?(range: UsageRange, surface: UsageSurface, end: Date, timeZone: TimeZone) {
        let first = range == .all ? Date(timeIntervalSince1970: 0) : range.start(endingAt: end, timeZone: timeZone)
        guard let start = first,
              let since = Int64(exactly: (start.timeIntervalSince1970 * 1_000).rounded()),
              let until = Int64(exactly: (end.timeIntervalSince1970 * 1_000).rounded()),
              since >= 0, until >= since, until <= 253_402_300_799_999 else { return nil }
        self.range = range
        self.surface = surface
        self.since = since
        self.until = until
        self.timeZone = timeZone
    }

    static func dailyWindows(from start: Date, through end: Date, surface: UsageSurface, timeZone: TimeZone) throws -> [Self] {
        var windows: [Self] = []
        var lastMillisecond = end
        while lastMillisecond >= start {
            guard windows.count < 3_660,
                  let window = Self(range: .today, surface: surface, end: lastMillisecond, timeZone: timeZone) else {
                throw SourceError.decodeFailed(summary: "Invalid OpenCodex date interval")
            }
            windows.append(window)
            lastMillisecond = Date(timeIntervalSince1970: Double(window.since - 1) / 1_000)
        }
        return windows
    }

    func acknowledged(by data: Data) -> Bool {
        struct Reply: Decodable {
            let customWindow: Bool
            let range: UsageRange
            let surface: UsageSurface
            let since: Int64
            let until: Int64
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return false }
        return reply.customWindow && reply.since == since && reply.until == until
            && reply.range == range && reply.surface == surface
    }

    func dayPoint(from report: UsageReport) -> UsageDayPoint {
        let summary = report.summary
        return UsageDayPoint(
            date: day, requests: summary.requests, measuredRequests: summary.measuredRequests,
            reportedRequests: summary.reportedRequests, hasReportedRequests: summary.hasReportedRequests,
            totalTokens: summary.totalTokens, ocxNativeCostUsd: summary.ocxNativeCostUsd,
            hasInvalidCost: summary.hasInvalidCost, models: report.models
        )
    }
}

struct OcxCalendarDay: Sendable {
    let point: UsageDayPoint
    let flags: UsageTruncationFlags
}

actor OcxCalendarCache {
    private struct Pending {
        let id = UUID()
        let task: Task<OcxCalendarDay, Error>
    }

    private var days: [OcxCalendarWindow: OcxCalendarDay] = [:]
    private var pending: [OcxCalendarWindow: Pending] = [:]
    private var activeReads = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func withReadSlot<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        if activeReads < 3 {
            activeReads += 1
        } else {
            await withCheckedContinuation { waiters.append($0) }
        }
        defer {
            if waiters.isEmpty {
                activeReads -= 1
            } else {
                waiters.removeFirst().resume()
            }
        }
        try Task.checkCancellation()
        return try await operation()
    }

    func day(_ window: OcxCalendarWindow, load: @escaping @Sendable () async throws -> OcxCalendarDay) async throws -> OcxCalendarDay {
        if let day = days[window] { return day }
        if let read = pending[window] { return try await read.task.value }
        let read = Pending(task: Task { try await load() })
        pending[window] = read
        defer {
            if pending[window]?.id == read.id { pending[window] = nil }
        }
        let day = try await read.task.value
        guard pending[window]?.id == read.id else { throw CancellationError() }
        if !day.flags.isAnyTruncated {
            if days.count >= 1_024 {
                days = days.filter { $0.key.timeZone == window.timeZone && $0.key.surface == window.surface }
                if days.count >= 1_024 { days.removeAll(keepingCapacity: true) }
            }
            days[window] = day
        }
        return day
    }

    func restore(from report: UsageReport) {
        guard report.days.count > 1, !report.truncation.isAnyTruncated, let start = report.since,
              report.until == report.generatedAt, let zoneID = report.generatedTimeZoneIdentifier,
              let zone = TimeZone(identifier: zoneID),
              let windows = try? OcxCalendarWindow.dailyWindows(
                from: start, through: report.generatedAt, surface: report.surface, timeZone: zone
              ), windows.count == report.days.count else { return }
        for (window, point) in zip(windows.dropFirst(), report.days.reversed().dropFirst()) {
            guard point.date == window.day, days.count < 1_024 else { return }
            days[window] = OcxCalendarDay(point: point, flags: report.truncation)
        }
    }

    func clear() {
        for value in pending.values { value.task.cancel() }
        pending.removeAll()
        days.removeAll()
    }

    func discard(_ windows: [OcxCalendarWindow]) {
        for window in windows { days[window] = nil }
    }
}

enum OcxCalendarReconciliation {
    private struct Model: Hashable {
        let provider: ProviderID
        let name: String
    }

    private struct Totals {
        var tokens: Int64 = 0
        var input: Int64 = 0
        var output: Int64 = 0
        var cacheRead: Int64 = 0
        var cacheWrite: Int64 = 0
        var requests: Int = 0
        var cost: Double = 0

        mutating func add(_ row: UsageModelRow) {
            tokens = SaturatingMath.add(tokens, row.totalTokens)
            input = SaturatingMath.add(input, row.inputTokens)
            output = SaturatingMath.add(output, row.outputTokens)
            cacheRead = SaturatingMath.add(cacheRead, row.cacheReadInputTokens)
            cacheWrite = SaturatingMath.add(cacheWrite, row.cacheCreationInputTokens)
            requests = SaturatingMath.addInt(requests, row.requests)
            cost += row.ocxNativeCostUsd ?? 0
        }

        func agrees(with other: Self) -> Bool {
            tokens == other.tokens && input == other.input && output == other.output && requests == other.requests
                && cacheRead == other.cacheRead && cacheWrite == other.cacheWrite
                && abs(cost - other.cost) <= max(0.000001, abs(cost) * 1e-9)
        }
    }

    private static func counts(_ rows: [UsageModelRow]) -> [Model: Totals] {
        var totals: [Model: Totals] = [:]
        for row in rows {
            let key = Model(provider: row.provider, name: row.model)
            totals[key, default: Totals()].add(row)
        }
        return totals
    }

    static func agrees(_ points: [UsageDayPoint], with report: UsageReport) -> Bool {
        guard points.reduce(Int64(0), { SaturatingMath.add($0, $1.totalTokens) }) == report.summary.totalTokens,
              points.reduce(0, { SaturatingMath.addInt($0, $1.requests) }) == report.summary.requests else { return false }
        let expected = counts(report.models)
        let actual = counts(points.flatMap(\.models))
        return actual.count == expected.count && expected.allSatisfy { key, totals in
            actual[key]?.agrees(with: totals) == true
        }
    }
}
