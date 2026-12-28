import Foundation
import Testing
@testable import QuotaCore

@Suite("Usage across calendar changes")
struct UsageCalendarTests {
    private func instant(_ text: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: text))
    }

    @Test("Civil days use distinct midnights during spring, autumn and midnight clock changes")
    func daylightAndDateLine() throws {
        let cases: [(String, String, Int64)] = [
            ("America/Los_Angeles", "2026-03-09T12:00:00Z", 23),
            ("America/Los_Angeles", "2026-11-02T12:00:00Z", 25),
            ("America/Santiago", "2024-09-09T12:00:00Z", 23)
        ]
        for (name, time, hours) in cases {
            let zone = try #require(TimeZone(identifier: name))
            let end = try instant(time)
            let start = try #require(UsageRange.sevenDays.start(endingAt: end, timeZone: zone))
            let days = try OcxCalendarWindow.dailyWindows(from: start, through: end, surface: .codex, timeZone: zone)
            #expect(days.count == 7)
            #expect(Set(days.map(\.day)).count == 7)
            #expect(days[1].until - days[1].since + 1 == hours * 3_600_000)
            for pair in zip(days, days.dropFirst()) {
                #expect(pair.0.since == pair.1.until + 1)
            }
        }
        let now = try instant("2026-12-31T10:15:00Z")
        let west = try #require(TimeZone(identifier: "Pacific/Honolulu"))
        let east = try #require(TimeZone(identifier: "Pacific/Kiritimati"))
        let hawaii = try #require(OcxCalendarWindow(range: .today, surface: .all, end: now, timeZone: west))
        let kiribati = try #require(OcxCalendarWindow(range: .today, surface: .all, end: now, timeZone: east))
        #expect(hawaii.day == "2026-12-31")
        #expect(kiribati.day == "2027-01-01")
        #expect(kiribati != hawaii)
        #expect(kiribati.since == hawaii.since)
    }

    @Test("Empty rolling ranges keep local dates without running a process for each empty day")
    func emptyRange() async throws {
        let date = try instant("2026-03-30T16:00:00Z")
        let local = try #require(TimeZone(identifier: "Europe/London"))
        let source = try CalendarSource(end: date, origin: "America/Los_Angeles", events: [])
        let result = try await source.client().fetchUsage(range: .thirtyDays, timeZone: local)
        #expect(await source.windowCount() == 1)
        #expect(result.days.count == 30)
        #expect(result.days.first?.date == "2026-03-01")
        #expect(result.days.last?.date == "2026-03-30")
        #expect(result.days.allSatisfy { $0.totalTokens == 0 && $0.requests == 0 })
    }

    @Test("History scans share a bounded pool and a failing read releases its slot")
    func concurrentReads() async throws {
        actor Tracker {
            var active = 0
            var highest = 0

            func visit(throwing: Bool) async throws {
                active += 1
                highest = max(highest, active)
                defer { active -= 1 }
                try await Task.sleep(for: .milliseconds(20))
                if throwing { throw SourceError.fileMissing }
            }
        }
        let tracker = Tracker()
        let cache = OcxCalendarCache()
        await withTaskGroup(of: Bool.self) { group in
            for index in 0..<12 {
                group.addTask {
                    do {
                        try await cache.withReadSlot { try await tracker.visit(throwing: index == 0) }
                        return true
                    } catch {
                        return false
                    }
                }
            }
            var successes = 0
            for await success in group where success { successes += 1 }
            #expect(successes == 11)
        }
        #expect(await tracker.highest == 3)
        #expect(await tracker.active == 0)
    }

    @Test("A daemon in yesterday's time zone cannot turn today into a blank overview")
    func midnightOverlap() async throws {
        let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let events = try ["2026-12-27T15:59:59Z", "2026-12-27T16:00:00Z", "2026-12-28T15:30:00Z"].map(instant)
        let source = try CalendarSource(end: instant("2026-12-28T15:55:00Z"), origin: "Asia/Tokyo", events: events)
        let report = try await source.client().fetchUsage(range: .today, surface: .all, timeZone: zone)
        #expect(report.summary.requests == 2)
        #expect(report.days.map(\.date) == ["2026-12-28"])
        #expect(report.days.first?.totalTokens == 100)
        #expect(report.generatedTimeZoneIdentifier == zone.identifier)
        let overview = OverviewReport.build(ocx: report, agy: nil, range: .today, sourceFilter: .all, now: report.generatedAt, timeZone: zone)
        #expect(overview.summary.totalTokens == 100)
        #expect(await source.windowCount() == 1)
    }

    @Test("A named day on the other side of the date line shares a midnight but not a date")
    func dateLineToday() async throws {
        let date = try instant("2026-12-31T10:15:00Z")
        let local = try #require(TimeZone(identifier: "Pacific/Kiritimati"))
        let source = try CalendarSource(end: date, origin: "Pacific/Honolulu", events: [date])
        let report = try await source.client().fetchUsage(range: .today, timeZone: local)
        #expect(report.days.map(\.date) == ["2027-01-01"])
        #expect(report.days.first?.totalTokens == 50)
        let overview = OverviewReport.build(ocx: report, agy: nil, range: .today, sourceFilter: .all, now: date, timeZone: local)
        #expect(overview.summary.totalTokens == 50)
        let legacy = try CalendarSource(end: date, origin: "Pacific/Honolulu", events: [date], mode: .unsupported)
        await #expect(throws: SourceError.self) {
            _ = try await legacy.client().fetchUsage(range: .today, timeZone: local)
        }
        let same = try CalendarSource(end: date, origin: "Pacific/Kiritimati", events: [date], mode: .unsupported)
        #expect(try await same.client().fetchUsage(range: .today, timeZone: local).summary.requests == 1)
    }

    @Test("An empty named cache cannot hide new traffic even when the clocks agree")
    func freshTotals() async throws {
        let date = try instant("2026-12-31T10:15:00Z")
        let source = try CalendarSource(end: date, origin: "UTC", events: [date], mode: .staleNamed)
        for range in [UsageRange.today, .sevenDays, .thirtyDays, .all] {
            let report = try await source.client().fetchUsage(range: range, timeZone: .gmt)
            #expect(report.summary.requests == 1)
            #expect(report.days.last?.totalTokens == 50)
        }
        let empty = try CalendarSource(end: date, origin: "UTC", events: [])
        let emptyAll = try await empty.client().fetchUsage(range: .all, timeZone: .gmt)
        #expect(emptyAll.days.isEmpty)
        #expect(CodexHistoryReader.computeCutoffDate(ocxAll: emptyAll, ocxToday: nil, timeZone: .gmt) == nil)
    }

    @Test("An all-time report without snapshot metadata never treats fallback padding as proxy coverage")
    func paddingBoundary() async throws {
        let event = try instant("2026-12-26T23:30:00Z")
        let end = try instant("2026-12-27T13:30:00Z")
        let source = try CalendarSource(end: end, origin: "Asia/Tokyo", events: [event], mode: .noSnapshot)
        let report = try await source.client().fetchUsage(range: .all, timeZone: .gmt)
        #expect(report.days.map(\.date) == ["2026-12-26", "2026-12-27"])
        let start = try instant("2026-12-26T00:00:00Z")
        #expect(report.since == start)
        #expect(CodexHistoryReader.computeCutoffDate(ocxAll: report, ocxToday: nil, timeZone: .gmt) == start)
    }

    @Test("Closed days with unchanged totals but changed cache read or write usage need fresh data")
    func reconcileCache() async throws {
        let end = try instant("2026-12-28T12:00:00Z")
        for mode in [CalendarSource.Mode.differentCacheRead, .differentCacheWrite] {
            let source = try CalendarSource(end: end, origin: "UTC", events: [end], mode: mode)
            await #expect(throws: SourceError.self) {
                _ = try await source.client().fetchUsage(range: .sevenDays, timeZone: .gmt)
            }
        }
    }

    @Test("London and UTC agree at the start of the week but disagree on Sunday evening")
    func matchingStartIsInsufficient() async throws {
        let zone = try #require(TimeZone(identifier: "Europe/London"))
        let event = try instant("2026-03-29T23:30:00Z")
        let end = try instant("2026-03-30T13:00:00Z")
        let source = try CalendarSource(end: end, origin: "UTC", events: [event])
        #expect(UsageRange.sevenDays.start(endingAt: end, timeZone: zone) == UsageRange.sevenDays.start(endingAt: end, timeZone: .gmt))
        let report = try await source.client().fetchUsage(range: .sevenDays, surface: .claude, timeZone: zone)
        #expect(report.days.count == 7)
        #expect(report.days.last?.date == "2026-03-30")
        #expect(report.days.last?.requests == 1)
        #expect(report.days.dropLast().allSatisfy { $0.requests == 0 })
        #expect(report.summary.totalTokens == 50)
    }

    @Test("Missing boundaries are verified and incorrect acknowledgements fail closed")
    func verifiesBounds() async throws {
        let end = try instant("2026-12-28T12:00:00Z")
        let source = try CalendarSource(end: end, origin: "UTC", events: [end], mode: .missingSince)
        let today = try await source.client().fetchUsage(range: .today, timeZone: .gmt)
        #expect(today.summary.totalTokens == 50)
        #expect(await source.windowCount() == 1)
        let bad = try CalendarSource(end: end, origin: "Asia/Tokyo", events: [end], mode: .wrongAck)
        await #expect(throws: SourceError.self) {
            _ = try await bad.client().fetchUsage(range: .today, timeZone: .gmt)
        }
        let same = try CalendarSource(end: end, origin: "UTC", events: [end])
        _ = try await same.client().fetchUsage(range: .today, timeZone: .gmt)
        #expect(await same.windowCount() == 1)
    }

    @Test("Interleaved month and week reads share closed days, retain truncation and reject changed models")
    func consistency() async throws {
        let end = try instant("2026-12-28T16:45:00Z")
        let source = try CalendarSource(end: end, origin: "Asia/Tokyo", events: [end])
        let client = source.client()
        async let seven = client.fetchUsage(range: .sevenDays, timeZone: .gmt)
        async let thirty = client.fetchUsage(range: .thirtyDays, timeZone: .gmt)
        let reports = try await [seven, thirty]
        #expect(reports.map(\.days.count) == [7, 30])
        #expect(await source.windowCount() == 33)
        let partial = try CalendarSource(end: end, origin: "Asia/Tokyo", events: [end], mode: .truncated)
        let incomplete = try await partial.client().fetchUsage(range: .sevenDays, timeZone: .gmt)
        #expect(incomplete.truncation.usageIncomplete)
        #expect(incomplete.truncation.entriesDropped == 1)
        let divergent = try CalendarSource(end: end, origin: "Asia/Tokyo", events: [end], mode: .differentModel)
        await #expect(throws: SourceError.self) {
            _ = try await divergent.client().fetchUsage(range: .sevenDays, timeZone: .gmt)
        }
    }

    @Test("All-time history reuses only verified closed days on relaunch and always rereads the current day")
    func allAndRelaunch() async throws {
        let end = try instant("2026-12-28T16:45:00Z")
        let events = try ["2026-12-26T23:58:00Z", "2026-12-27T23:59:59Z", "2026-12-28T00:00:00Z"].map(instant)
        let source = try CalendarSource(end: end, origin: "Asia/Tokyo", events: events)
        let all = try await source.client().fetchUsage(range: .all, timeZone: .gmt)
        #expect(all.days.map(\.date) == ["2026-12-26", "2026-12-27", "2026-12-28"])
        #expect(all.days.map(\.totalTokens) == [50, 50, 50])
        #expect(await source.windowCount() == 4)
        let relaunched = source.client()
        let restored = try JSONDecoder().decode(UsageReport.self, from: JSONEncoder().encode(all.sanitized()))
        await relaunched.restoreCalendarCache(from: restored)
        let second = try await relaunched.fetchUsage(range: .all, timeZone: .gmt)
        #expect(second == all)
        #expect(await source.windowCount() == 6)
        await relaunched.clearCalendarCache()
        _ = try await relaunched.fetchUsage(range: .all, timeZone: .gmt)
        #expect(await source.windowCount() == 10)
    }
}

private actor CalendarSource {
    enum Mode { case normal, missingSince, wrongAck, truncated, differentModel
        case unsupported, staleNamed, noSnapshot, differentCacheRead, differentCacheWrite }
    let end: Date
    let origin: TimeZone
    let events: [Date]
    let mode: Mode
    private var count = 0

    init(end: Date, origin: String, events: [Date], mode: Mode = .normal) throws {
        self.end = end
        self.origin = try #require(TimeZone(identifier: origin))
        self.events = events
        self.mode = mode
    }

    nonisolated func client() -> OcxCLIClient {
        OcxCLIClient(clock: { self.end }) { invocation in try await self.execute(invocation) }
    }

    func windowCount() -> Int { count }

    func execute(_ invocation: WhitelistedInvocation) throws -> ProcessOutput {
        let range: UsageRange
        let surface: UsageSurface
        let since: Int64?
        let until: Int64
        let custom: Bool
        func milliseconds(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1_000).rounded()) }
        switch invocation {
        case .ocxCalendarUsage(let window):
            count += 1
            if mode == .unsupported {
                return ProcessOutput(exitCode: 2, stdout: Data(), stderr: Data("unknown option --since".utf8), durationMs: 1)
            }
            range = window.range
            surface = window.surface
            since = window.since
            until = window.until
            custom = true
        case .ocxUsage(let period, let filter):
            range = period
            surface = filter
            since = range.start(endingAt: end, timeZone: origin).map(milliseconds)
            until = milliseconds(end)
            custom = false
        default:
            throw SourceError.fileMissing
        }
        let matching = events.filter { (since ?? 0)...until ~= milliseconds($0) }
        let n = mode == .staleNamed && !custom ? 0 : matching.count
        let totals: [String: Any] = [
            "requests": n, "measuredRequests": n, "inputTokens": n * 40, "outputTokens": n * 10,
            "totalTokens": n * 50, "estimatedCostUsd": Double(n) / 10
        ]
        var model = totals
        model["provider"] = "openai"
        model["model"] = mode == .differentModel && custom && range == .today ? "gpt-6" : "gpt-5"
        if mode == .differentCacheRead { model["cacheReadInputTokens"] = range == .today ? n : 0 }
        if mode == .differentCacheWrite { model["cacheCreationInputTokens"] = range == .today ? n : 0 }
        let truncated = mode == .truncated && custom && range == .today && n > 0
        var payload: [String: Any] = [
            "surface": surface.rawValue, "range": range.rawValue, "customWindow": custom,
            "generatedAt": milliseconds(end), "summary": totals, "models": n > 0 ? [model] : [],
            "days": [["date": TimestampNormalizer.dayString(from: end, timeZone: origin), "requests": n, "totalTokens": n * 50]],
            "usageIncomplete": truncated, "entriesDropped": truncated ? 1 : 0
        ]
        if let since, custom || mode != .missingSince { payload["since"] = since }
        if custom { payload["until"] = mode == .wrongAck ? until - 1 : until }
        if mode != .noSnapshot, let first = events.first { payload["snapshotWindowStart"] = milliseconds(first) }
        return ProcessOutput(exitCode: 0, stdout: try JSONSerialization.data(withJSONObject: payload), stderr: Data(), durationMs: 1)
    }
}
