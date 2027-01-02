import Foundation

public protocol OcxDataClient: Sendable {
    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount]
    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport
    func fetchUsage(range: UsageRange, surface: UsageSurface, timeZone: TimeZone) async throws -> UsageReport
}

public extension OcxDataClient {
    func fetchUsage(range: UsageRange, surface: UsageSurface, timeZone: TimeZone) async throws -> UsageReport {
        _ = timeZone
        return try await fetchUsage(range: range, surface: surface)
    }
}

public struct OcxCLIClient: OcxDataClient {
    private let execute: @Sendable (WhitelistedInvocation) async throws -> ProcessOutput
    private let clock: @Sendable () -> Date
    private let calendarCache = OcxCalendarCache()
    private let exchangeRates: ExchangeRateStore?

    public init(runner: CommandRunner, exchangeRates: ExchangeRateStore? = nil) {
        self.init(exchangeRates: exchangeRates) { try await runner.run($0) }
    }

    init(
        clock: @escaping @Sendable () -> Date = { Date() },
        exchangeRates: ExchangeRateStore? = nil,
        execute: @escaping @Sendable (WhitelistedInvocation) async throws -> ProcessOutput
    ) {
        self.clock = clock
        self.exchangeRates = exchangeRates
        self.execute = execute
    }

    public func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        let output = try await execute(.ocxAccountList(refresh: refresh))
        try validateExit(output, tool: "ocx")
        return try OcxQuotaMapper.map(jsonData: output.stdout)
    }

    public func fetchUsage(range: UsageRange, surface: UsageSurface = .all) async throws -> UsageReport {
        try await fetchUsage(range: range, surface: surface, timeZone: .current)
    }

    public func fetchUsage(range: UsageRange, surface: UsageSurface = .all, timeZone: TimeZone) async throws -> UsageReport {
        for attempt in 0...1 {
            try Task.checkCancellation()
            guard let window = OcxCalendarWindow(range: range, surface: surface, end: clock(), timeZone: timeZone) else {
                throw SourceError.decodeFailed(summary: "Invalid OpenCodex date interval")
            }
            do {
                let report = try await freshReport(window)
                return await priced(report, timeZone: timeZone)
            } catch is UnsupportedWindow {
                let legacy = try await legacyReport(range, surface: surface, timeZone: timeZone)
                return await priced(legacy, timeZone: timeZone)
            } catch let drift as CalendarDrift {
                if attempt == 0 {
                    await calendarCache.discard(drift.windows)
                }
            }
        }
        throw SourceError.decodeFailed(summary: "OpenCodex calendar totals changed during refresh")
    }

    private func priced(_ report: UsageReport, timeZone: TimeZone) async -> UsageReport {
        let current = await exchangeRates?.fresh()
        let result = OcxUsageMapper.applyingPricing(to: report, timeZone: timeZone, exchangeRates: current)
        guard result.exchangeRateReference == .unavailable, let rates = await exchangeRates?.latest() else { return result }
        return OcxUsageMapper.applyingPricing(to: report, timeZone: timeZone, exchangeRates: rates)
    }

    private struct CalendarDrift: Error {
        let windows: [OcxCalendarWindow]
    }

    func restoreCalendarCache(from report: UsageReport) async {
        await calendarCache.restore(from: report)
    }

    func clearCalendarCache() async {
        await calendarCache.clear()
    }

    private func named(_ range: UsageRange, surface: UsageSurface, timeZone: TimeZone) async throws -> UsageReport {
        let output = try await execute(.ocxUsage(range: range, surface: surface))
        try validateExit(output, tool: "ocx")
        let report = try OcxUsageMapper.unpricedReport(
            jsonData: output.stdout, expectedRange: range, expectedSurface: surface, timeZone: timeZone
        )
        guard report.range == range, report.surface == surface else {
            throw SourceError.decodeFailed(summary: "Unexpected OpenCodex usage range or surface")
        }
        return report
    }

    private struct UnsupportedWindow: Error {}

    private func legacyReport(_ range: UsageRange, surface: UsageSurface, timeZone: TimeZone) async throws -> UsageReport {
        let report = try await named(range, surface: surface, timeZone: timeZone)
        let today = range == .today ? report : try await named(.today, surface: surface, timeZone: timeZone)
        guard !OcxCalendarWindow.needsCorrection(today, timeZone: timeZone),
              range == .all || !OcxCalendarWindow.needsCorrection(report, timeZone: timeZone) else {
            throw SourceError.decodeFailed(summary: "Update OpenCodex to support local calendar dates")
        }
        return report
    }

    private func freshReport(_ window: OcxCalendarWindow) async throws -> UsageReport {
        let report = try await read(window)
        if window.range == .today {
            return report.withCalendarDays([window.dayPoint(from: report)])
        }
        let empty = report.summary.requests == 0 && report.summary.totalTokens == 0 && report.models.isEmpty
            && !report.truncation.isAnyTruncated && (report.summary.ocxNativeCostUsd ?? 0) == 0
        if empty {
            if window.range == .all { return report.withCalendarDays([]) }
            let start = Date(timeIntervalSince1970: Double(window.since) / 1_000)
            let windows = try OcxCalendarWindow.dailyWindows(
                from: start, through: window.end, surface: window.surface, timeZone: window.timeZone
            )
            return report.withCalendarDays(windows.reversed().map { $0.dayPoint(from: report) })
        }
        let start: Date
        if window.range == .all {
            let earliest = report.days.compactMap { point -> Date? in
                guard point.requests > 0 || point.totalTokens > 0 else { return nil }
                return TimestampNormalizer.startOfDay(dateString: point.date, timeZone: window.timeZone)
            }.min()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = window.timeZone
            let fallback = earliest.flatMap { calendar.date(byAdding: .day, value: -2, to: $0) }
            guard let first = report.snapshotWindowStart ?? fallback, first <= window.end else {
                throw SourceError.decodeFailed(summary: "Missing OpenCodex history boundary")
            }
            start = first
        } else {
            start = Date(timeIntervalSince1970: Double(window.since) / 1_000)
        }
        if window.day == TimestampNormalizer.dayString(from: start, timeZone: window.timeZone) {
            return report.withCalendarDays([window.dayPoint(from: report)])
        }
        return try await alignDays(in: report, from: start, timeZone: window.timeZone)
    }

    private func read(_ window: OcxCalendarWindow) async throws -> UsageReport {
        try Task.checkCancellation()
        let output = try await calendarCache.withReadSlot { try await execute(.ocxCalendarUsage(window)) }
        if output.exitCode != 0 {
            let message = String(decoding: output.stderr.prefix(1_024), as: UTF8.self).lowercased()
            if (message.contains("--since") || message.contains("--until")) &&
                (message.contains("unknown option") || message.contains("unrecognized option") || message.contains("unknown flag")) {
                throw UnsupportedWindow()
            }
        }
        try validateExit(output, tool: "ocx")
        return try OcxUsageMapper.unpricedReport(
            jsonData: output.stdout, expectedRange: window.range, expectedSurface: window.surface,
            timeZone: window.timeZone, window: window
        )
    }

    private func calendarDay(_ window: OcxCalendarWindow, closed: Bool) async throws -> OcxCalendarDay {
        try Task.checkCancellation()
        let load: @Sendable () async throws -> OcxCalendarDay = {
            let day = try await read(window)
            return OcxCalendarDay(point: window.dayPoint(from: day), flags: day.truncation)
        }
        return closed ? try await calendarCache.day(window, load: load) : try await load()
    }

    private func alignDays(in report: UsageReport, from start: Date, timeZone: TimeZone) async throws -> UsageReport {
        let windows = try OcxCalendarWindow.dailyWindows(
            from: start, through: report.generatedAt, surface: report.surface, timeZone: timeZone
        )
        let days = try await withThrowingTaskGroup(of: OcxCalendarDay.self) { group in
            var completed: [OcxCalendarDay] = []
            var remaining = windows.enumerated().makeIterator()
            for _ in 0..<2 {
                if let (index, window) = remaining.next() {
                    group.addTask { try await calendarDay(window, closed: index > 0) }
                }
            }
            for try await day in group {
                try Task.checkCancellation()
                completed.append(day)
                if let (_, window) = remaining.next() {
                    group.addTask { try await calendarDay(window, closed: true) }
                }
            }
            return completed.sorted { $0.point.date > $1.point.date }
        }
        var points: [UsageDayPoint] = []
        var flags = report.truncation
        for day in days {
            points.append(day.point)
            if day.flags.isAnyTruncated {
                flags = UsageTruncationFlags(
                    historyTruncated: flags.historyTruncated || day.flags.historyTruncated,
                    entriesTruncated: flags.entriesTruncated || day.flags.entriesTruncated,
                    entriesDropped: max(flags.entriesDropped, day.flags.entriesDropped),
                    usageIncomplete: flags.usageIncomplete || day.flags.usageIncomplete,
                    usageIncompleteReason: flags.usageIncompleteReason ?? day.flags.usageIncompleteReason
                )
            }
        }
        try Task.checkCancellation()
        guard OcxCalendarReconciliation.agrees(points, with: report) else {
            throw CalendarDrift(windows: windows)
        }
        if report.range == .all && report.snapshotWindowStart == nil {
            while let point = points.last, point.requests == 0, point.totalTokens == 0, point.models.isEmpty,
                  (point.ocxNativeCostUsd ?? 0) == 0 {
                points.removeLast()
            }
        }
        let bound = points.last.flatMap { TimestampNormalizer.startOfDay(dateString: $0.date, timeZone: timeZone) }
        return report.withCalendarDays(points.reversed(), flags: flags, start: bound)
    }

    private func validateExit(_ output: ProcessOutput, tool: String) throws {
        guard output.exitCode == 0 else {
            let stderrText = String(data: output.stderr, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lower = stderrText.lowercased()
            if lower.contains("econnrefused")
                || lower.contains("connection refused")
                || lower.contains("not running")
                || lower.contains("offline")
                || lower.contains("unable to connect") {
                throw SourceError.daemonOffline(tool: tool)
            }
            if SourceError.isNetworkFailure(stderrText) {
                throw SourceError.networkUnavailable
            }
            let summary = stderrText.isEmpty ? "exit \(output.exitCode)" : TextSanitizer.sanitizeErrorSummary(stderrText)
            throw SourceError.nonZeroExit(code: output.exitCode, summary: summary)
        }
    }
}
