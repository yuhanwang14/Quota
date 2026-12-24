import Foundation
import Testing
@testable import QuotaCore

@Suite("Local model usage history")
struct LocalModelUsageReaderTests {
    private let done = "10:00:00 Done · request 1 · input 100 · cached 20 · output 10"
    private let one = LocalModelMetrics(requests: 1, inputTokens: 100, outputTokens: 10, cacheReadTokens: 20)
    private let january = Date(timeIntervalSince1970: 1_704_067_200)

    private struct Fixture {
        let home: URL
        let file: URL
        let cache: URL
        var root: URL { file.deletingLastPathComponent().deletingLastPathComponent() }
        var selection: URL { root.appendingPathComponent("bin/selected.json") }
        var weights: URL { root.appendingPathComponent("models/unbound", isDirectory: true) }

        init() throws {
            home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            let logs = home.appendingPathComponent("Library/Application Support/Qwen4-Local/logs", isDirectory: true)
            file = logs.appendingPathComponent("api-service.log")
            cache = home.appendingPathComponent("cache", isDirectory: true)
            try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: selection.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: weights, withIntermediateDirectories: true)
            try Data(#"{"api_model":"local/Qwen4-35B-A3B-Unbound","port":18435}"#.utf8).write(to: selection)
            let binary = root.appendingPathComponent("bin/splash")
            try Data([0]).write(to: binary)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
            for name in LocalModelUsageReader.shards {
                try Data([1]).write(to: weights.appendingPathComponent(name))
            }
        }

        func remove() {
            try? FileManager.default.removeItem(at: home)
        }

        func reader() -> LocalModelUsageReader {
            LocalModelUsageReader(home: home, cacheDirectory: cache)
        }

        func write(_ text: String, created: Date, modified: Date) throws {
            try Data(text.utf8).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.creationDate: created], ofItemAtPath: file.path)
            try setModified(modified)
        }

        func setModified(_ date: Date) throws {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        }

        func append(_ text: String, modified: Date) throws {
            let writer = try FileHandle(forWritingTo: file)
            defer { try? writer.close() }
            try writer.seekToEnd()
            try writer.write(contentsOf: Data(text.utf8))
            try setModified(modified)
        }
    }

    @Test("A cached log alone cannot activate usage for another model or an uninstalled runtime")
    func installation() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write(done + "\n", created: january, modified: january.addingTimeInterval(43_200))
        let reader = fixture.reader()
        let log = await reader.read(timeZone: .gmt)
        #expect(log?.days["2024-01-01"] == one)
        let original = try Data(contentsOf: fixture.selection)
        try Data(#"{"api_model":"a-different-model"}"#.utf8).write(to: fixture.selection)
        #expect(await reader.read(timeZone: .gmt) == nil)
        try original.write(to: fixture.selection)
        let shard = fixture.weights.appendingPathComponent(LocalModelUsageReader.shards[0])
        try FileManager.default.removeItem(at: shard)
        #expect(await reader.read(timeZone: .gmt) == nil)
        try FileManager.default.createSymbolicLink(at: shard, withDestinationURL: fixture.file)
        #expect(await reader.read(timeZone: .gmt) == nil)
    }

    @Test("Completed requests keep cache reads within input and weight speed by timed output")
    func completed() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let records = [
            "09:00:00 Done · request 8,642 · input 1,240 · cached 201 · deduplicated 140 · output 36 · tools 5·abcde987 · TTFT 8.6s · 36.2 tok/s · 3.9 tok/cycle · strict thinking",
            done,
            "10:01:00 Done · request 1 · input 100 · cached 97 · deduplicated 30 · output 1,000 · 20.0 tok/s · thinking open at length",
            "10:02:00 Done · request 2 · input 0 · cached 0 · output 0 · tools 1· · TTFT 0.0s · 0.0 tok/s"
        ]
        let end = january.addingTimeInterval(40_000)
        try fixture.write(records.joined(separator: "\r\n") + "\r\n", created: january, modified: end)
        let reader = fixture.reader()
        let result = await reader.read(timeZone: .gmt)
        let log = try #require(result)
        #expect(log.startedAt == january)
        #expect(log.updatedAt == end)
        #expect(log.days == ["2024-01-01": LocalModelMetrics(
            requests: 4, inputTokens: 1_440, outputTokens: 1_046, cacheReadTokens: 461,
            timedOutputTokens: 1_036, timedDurationMs: 50_994
        )])
        #expect(await reader.read(timeZone: .gmt) == log)
        let files = try FileManager.default.contentsOfDirectory(at: fixture.cache, includingPropertiesForKeys: nil)
        #expect(files.count == 1)
        let checkpoint = try #require(files.first)
        let persisted = try String(contentsOf: checkpoint, encoding: .utf8)
        for marker in ["abcde987", "8,642", "Done", "request 1", "strict thinking", fixture.home.path] {
            #expect(!persisted.contains(marker))
        }
    }

    @Test("Noise, other outcomes, malformed metadata and appended text are ignored")
    func strictParsing() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let invalid = [
            "Started", "Cancelled", "Error", "Retry"
        ].map { done.replacingOccurrences(of: "Done", with: $0) } + [
            "prefix \(done)", done + " extra", done + " · strict thinking · extra",
            done + " · tools 1·abc bad", done + " · NaN tok/s", done + " · -1 tok/s",
            done.replacingOccurrences(of: "10:00:00", with: "24:60:90"),
            done.replacingOccurrences(of: "request 1", with: "request x"),
            done.replacingOccurrences(of: "100", with: "1,00"),
            done.replacingOccurrences(of: "cached 20", with: "cached -20"),
            done.replacingOccurrences(of: "output 10", with: "output 1.5")
        ]
        try fixture.write((invalid + [done]).joined(separator: "\n") + "\n",
                          created: january, modified: january.addingTimeInterval(40_000))
        let result = await fixture.reader().read(timeZone: .gmt)
        #expect(result?.days == ["2024-01-01": one])
    }

    @Test("Token sums, cache sums and millisecond conversion saturate")
    func saturation() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let large = "09:00:00 Done · request 1 · input \(Int64.max) · cached \(Int64.max) · deduplicated 2 · output \(Int64.max) · 0.1 tok/s"
        try fixture.write(large + "\n" + done + "\n", created: january, modified: january.addingTimeInterval(40_000))
        let result = await fixture.reader().read(timeZone: .gmt)
        #expect(result?.days["2024-01-01"] == LocalModelMetrics(
            requests: 2, inputTokens: .max, outputTokens: .max, cacheReadTokens: .max,
            timedOutputTokens: .max, timedDurationMs: .max
        ))
    }

    @Test("Newest completion is bounded by the last write with local midnight rollovers")
    func midnight() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let records = ["23:59:59", "00:00:00", "00:02:00"].map {
            done.replacingOccurrences(of: "10:00:00", with: $0)
        }
        try fixture.write(records.joined(separator: "\n") + "\n", created: january.addingTimeInterval(79_200),
                          modified: january.addingTimeInterval(2 * 86_400 - 7_200 + 900))
        let reader = fixture.reader()
        let east = try #require(TimeZone(secondsFromGMT: 7_200))
        let local = await reader.read(timeZone: east)
        #expect(local?.days == ["2024-01-02": one, "2024-01-03": one.adding(one)])
        let utc = await reader.read(timeZone: .gmt)
        #expect(utc?.days == ["2024-01-01": one, "2024-01-02": one.adding(one)])
        try fixture.write(records[0] + "\n00:01:00 unrelated\n", created: january,
                          modified: january.addingTimeInterval(86_460))
        let beforeMidnight = await reader.read(timeZone: .gmt)
        #expect(beforeMidnight?.days == ["2024-01-01": one])
    }

    @Test("A future file timestamp cannot move usage beyond today")
    func futureTimestamp() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write(done + "\n", created: january, modified: Date().addingTimeInterval(7 * 86_400))
        let result = await fixture.reader().read(timeZone: .gmt)
        let log = try #require(result)
        let now = Date()
        let today = TimestampNormalizer.utcDayString(from: now)
        #expect(log.updatedAt <= now)
        #expect(log.days.isEmpty)
        #expect(log.unassigned == one)
        #expect(log.days.keys.allSatisfy { $0 <= today })
    }

    @Test("Cold reads keep ambiguous sparse days in all-time usage without inventing activity today")
    func ambiguousDates() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let next = january.addingTimeInterval(86_400 * 5 + 40_000)
        try fixture.write(done + "\n" + done.replacingOccurrences(of: "10:00", with: "11:00") + "\n",
                          created: january, modified: next)
        let initial = try #require(await fixture.reader().read(timeZone: .gmt))
        #expect(initial.days.isEmpty)
        #expect(initial.unassigned == one.adding(one))
        try fixture.append(done.replacingOccurrences(of: "10:00", with: "12:00") + "\n",
                           modified: next.addingTimeInterval(3_200))
        let log = try #require(await fixture.reader().read(timeZone: .gmt))
        let history = LocalModelHistory(days: log.days, timeZone: .gmt, unassigned: log.unassigned)
        for (range, expected) in [(UsageRange.all, 3), (.today, 1), (.sevenDays, 1)] {
            let report = OverviewReport.build(
                ocx: nil, agy: nil, range: range, now: log.updatedAt, timeZone: .gmt, localHistory: history
            )
            #expect(report.summary.requests == expected)
        }
    }

    @Test("Sparse completions count once inside a fully enclosing period without a fabricated daily peak")
    func boundedHistory() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let last = january.addingTimeInterval(5 * 86_400 + 40_000)
        try fixture.write(done + "\n" + done + "\n", created: january, modified: last)
        let initial = try #require(await fixture.reader().read(timeZone: .gmt))
        let restored = try #require(await fixture.reader().read(timeZone: .gmt))
        #expect(initial == restored)
        let history = LocalModelHistory(log: restored, timeZone: .gmt)
        func report(_ range: UsageRange, _ daysLater: Double = 0) -> OverviewReport {
            OverviewReport.build(
                ocx: nil, agy: nil, range: range, now: last.addingTimeInterval(daysLater * 86_400),
                timeZone: .gmt, localHistory: history
            )
        }
        #expect(report(.today).summary.requests == 0)
        #expect(report(.sevenDays).summary.requests == 2)
        #expect(report(.sevenDays, 2).summary.requests == 0)
        #expect(report(.thirtyDays, 2).summary.totalTokens == 220)
        #expect(report(.thirtyDays, 25).summary.totalTokens == 0)
        #expect(report(.all, 40).summary.totalTokens == 220)
        #expect(report(.thirtyDays).days.isEmpty)
        #expect(report(.thirtyDays).models.first?.family == .qwen)
        #expect(report(.thirtyDays).summary.estimatedCostUsd == 0)
        try fixture.append("unrelated\n", modified: last.addingTimeInterval(86_400 * 10))
        let appended = try #require(await fixture.reader().read(timeZone: .gmt))
        #expect(appended.windows == restored.windows)
    }

    @Test("Clock markers and unique OpenCodex daily volumes anchor native groups across idle days")
    func verifySparseDays() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let lines = [
            "09:59:01 Loading weights", done, done,
            "23:00:00 Thermal state", "01:00:00 Thermal state",
            "12:00:00 Done · request 3 · input 1234 · cached 35 · output 56",
            "12:00:30 Done · request 4 · input 100 · cached 20 · output 10",
            "01:00:00 Stopping server"
        ]
        try fixture.write(lines.joined(separator: "\n") + "\n", created: january.addingTimeInterval(35_940),
                          modified: january.addingTimeInterval(4 * 86_400 + 4_000))
        let initial = try #require(await fixture.reader().read(timeZone: .gmt))
        #expect(initial.unassigned.requests == 4)
        #expect(initial.windows.map(\.metrics.requests) == [2, 2])
        let checkpoint = fixture.cache.appendingPathComponent("local-model-history-v1.json")
        var oldCache = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: checkpoint)) as? [String: Any])
        oldCache.removeValue(forKey: "windows")
        try JSONSerialization.data(withJSONObject: oldCache).write(to: checkpoint)
        let log = try #require(await fixture.reader().read(timeZone: .gmt))
        #expect(log == initial)
        let history = LocalModelHistory(log: log, timeZone: .gmt)
        func evidence(_ date: String, input: Int, output: Int, count: Int, provider: String = "qwen-local") -> String {
            let model = """
            {"model":"local/Qwen4-35B-A3B-Unbound","provider":"\(provider)","inputTokens":\(input),"outputTokens":\(output),"requests":\(count),"totalTokens":\(input + output)}
            """
            return """
            {"date":"\(date)","requests":\(count),"totalTokens":\(input + output),"models":[\(model)]}
            """
        }
        func proxy(_ points: [String], timeZone: TimeZone = .gmt) throws -> UsageReport {
            let json = """
            {"range":"all","surface":"all","summary":{},"days":[\(points.joined(separator: ","))]}
            """
            return try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .all, timeZone: timeZone)
        }

        let first = evidence("2024-01-01", input: 19, output: 2, count: 2)
        let exact = evidence("2024-01-03", input: 1334, output: 66, count: 1)
        let report = try proxy([first, exact])
        let confirmed = history.dated(using: [report, report])
        #expect(confirmed.unassigned.requests == 0)
        #expect(confirmed.days["2024-01-01"] == one.adding(one))
        #expect(confirmed.days["2024-01-03"]?.totalTokens == 1400)
        #expect(confirmed.days["2024-01-03"]?.requests == 2)
        #expect(confirmed.dated(using: [report]) == confirmed)
        #expect(confirmed.selected(.today, now: log.updatedAt).isEmpty)
        #expect(history.dated(using: []).days.isEmpty)
        var snapshot = CoordinatorSnapshot()
        snapshot.ocxUsageAll = SourceFetchState(value: report, fetchedAt: log.updatedAt)
        snapshot.attachLocalUsage(
            model: LocalModelSnapshot(history: history, updatedAt: log.updatedAt),
            history: nil, updatedAt: nil, disabled: []
        )
        #expect(snapshot.companionLocalHistory(disabled: []) == confirmed)
        #expect(snapshot.companionLocalHistory(disabled: [.ocx]) == history)
        #expect(snapshot.companionLocalHistory(disabled: [.splash]) == nil)
        let unrelated = evidence("2024-01-03", input: 1334, output: 66, count: 1, provider: "hosted")
        let changed = evidence("2024-01-03", input: 1333, output: 67, count: 2)
        let duplicate = evidence("2024-01-02", input: 1334, output: 66, count: 1)
        let outside = evidence("2023-12-31", input: 1334, output: 66, count: 1)
        for rows in [[exact, duplicate], [unrelated], [changed], [outside], [exact, exact]] {
            let unmatched = try proxy(rows)
            #expect(history.dated(using: [unmatched]) == history)
        }
        let shifted = try proxy([exact], timeZone: TimeZone(secondsFromGMT: 3600)!)
        #expect(history.dated(using: [shifted]) == history)
    }

    @Test("A checkpoint preserves sparse days through noise, restarts and unfinished lines")
    func sparseDays() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let first = january.addingTimeInterval(36_000)
        try fixture.write(done + "\n", created: january, modified: first)
        let initial = await fixture.reader().read(timeZone: .gmt)
        #expect(initial?.days == ["2024-01-01": one])

        let reader = fixture.reader()
        let next = first.addingTimeInterval(5 * 86_400)
        try fixture.append("noise\n" + done, modified: next)
        let partial = await reader.read(timeZone: .gmt)
        #expect(partial?.days == initial?.days)
        #expect(partial?.updatedAt == next)
        try fixture.append("\n", modified: next)
        let completed = await reader.read(timeZone: .gmt)
        #expect(completed?.days == ["2024-01-01": one, "2024-01-06": one])
        #expect(await reader.read(timeZone: .gmt) == completed)

        try fixture.append(done + "\n", modified: first.addingTimeInterval(11 * 86_400))
        let resumed = await fixture.reader().read(timeZone: .gmt)
        #expect(resumed?.days == ["2024-01-01": one, "2024-01-06": one, "2024-01-12": one])
        #expect(resumed?.startedAt == january)
    }

    @Test("Chunk boundaries and oversized unfinished lines cannot manufacture a completion")
    func lineBounds() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let end = january.addingTimeInterval(40_000)
        let prefix = String(repeating: "x", count: 65_500) + "\n"
        let partial = String(repeating: "x", count: 2_000)
        try fixture.write(prefix + done + "\n" + partial, created: january, modified: end)
        let reader = fixture.reader()
        let before = await reader.read(timeZone: .gmt)
        #expect(before?.days == ["2024-01-01": one])
        try fixture.append(done + "\n" + done + "\n", modified: end)
        let after = await reader.read(timeZone: .gmt)
        #expect(after?.days == ["2024-01-01": one.adding(one)])
    }

    @Test("Truncation, a larger in-place rewrite and atomic replacement invalidate old counts")
    func changedLog() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let reader = fixture.reader()
        let end = january.addingTimeInterval(40_000)
        try fixture.write(done + "\n" + done + "\n", created: january, modified: end)
        let initial = await reader.read(timeZone: .gmt)
        #expect(initial?.days == ["2024-01-01": one.adding(one)])

        let writer = try FileHandle(forWritingTo: fixture.file)
        defer { try? writer.close() }
        try writer.truncate(atOffset: UInt64(done.utf8.count + 1))
        try fixture.setModified(end)
        let shortened = await reader.read(timeZone: .gmt)
        #expect(shortened?.days == ["2024-01-01": one])

        try writer.seek(toOffset: 0)
        let changed = done.replacingOccurrences(of: "100", with: "999")
        try writer.write(contentsOf: Data((changed + "\n" + done + "\n").utf8))
        try fixture.setModified(end)
        let rewritten = await reader.read(timeZone: .gmt)
        #expect(rewritten?.days["2024-01-01"]?.inputTokens == 1_099)

        try fixture.write("no completions\n", created: january.addingTimeInterval(5), modified: end)
        let replaced = await reader.read(timeZone: .gmt)
        #expect(replaced?.startedAt == january.addingTimeInterval(5))
        #expect(replaced?.days.isEmpty == true)
    }

    @Test("Missing, linked, writable by others and oversized managed logs fail closed")
    func unsafeLog() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let manager = FileManager.default
        let reader = fixture.reader()
        #expect(await reader.read(timeZone: .gmt) == nil)
        let other = fixture.home.appendingPathComponent("other")
        try Data((done + "\n").utf8).write(to: other)
        try manager.createSymbolicLink(at: fixture.file, withDestinationURL: other)
        #expect(await reader.read(timeZone: .gmt) == nil)
        try manager.removeItem(at: fixture.file)
        try manager.linkItem(at: other, to: fixture.file)
        #expect(await reader.read(timeZone: .gmt) == nil)
        try manager.removeItem(at: other)
        try manager.setAttributes([.posixPermissions: 0o666], ofItemAtPath: fixture.file.path)
        #expect(await reader.read(timeZone: .gmt) == nil)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fixture.file.path)
        let writer = try FileHandle(forWritingTo: fixture.file)
        try writer.truncate(atOffset: 64 * 1024 * 1024 + 1)
        try writer.close()
        #expect(await reader.read(timeZone: .gmt) == nil)
        try Data((done + "\n").utf8).write(to: fixture.file)
        let logs = fixture.file.deletingLastPathComponent()
        try manager.moveItem(at: logs, to: other)
        try manager.createSymbolicLink(at: logs, withDestinationURL: other)
        #expect(await reader.read(timeZone: .gmt) == nil)
        #expect(!manager.fileExists(atPath: fixture.cache.path))
    }

    @Test("Cache directory links are ignored and a malformed checkpoint is rebuilt")
    func cacheSafety() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let manager = FileManager.default
        try fixture.write(done + "\n", created: january, modified: january.addingTimeInterval(40_000))
        let other = fixture.home.appendingPathComponent("other", isDirectory: true)
        try manager.createDirectory(at: other, withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: fixture.cache, withDestinationURL: other)
        let withoutCache = await fixture.reader().read(timeZone: .gmt)
        #expect(withoutCache?.days == ["2024-01-01": one])
        #expect(try manager.contentsOfDirectory(atPath: other.path).isEmpty)
        try manager.removeItem(at: fixture.cache)
        #expect(await fixture.reader().read(timeZone: .gmt) == withoutCache)
        let files = try manager.contentsOfDirectory(at: fixture.cache, includingPropertiesForKeys: nil)
        let checkpoint = try #require(files.first)
        try Data("invalid".utf8).write(to: checkpoint)
        #expect(await fixture.reader().read(timeZone: .gmt) == withoutCache)
    }
}
