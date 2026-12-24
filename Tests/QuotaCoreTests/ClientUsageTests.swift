import Foundation
import Testing
@testable import QuotaCore

@Suite("Local client metering")
struct ClientUsageTests {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private let project = ".claude/projects/example"

    private func home() throws -> URL {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @discardableResult
    private func write(_ root: URL, _ relative: String, _ text: String) throws -> URL {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func assistant(
        _ key: String, day: String = "2026-05-28", entry: String = "sdk-cli",
        output: Int = 6, model: String = "claude-opus-4-7"
    ) -> String {
        """
        {"type":"assistant","entrypoint":"\(entry)","timestamp":"\(day)T00:12:01.625Z","requestId":"req-\(key)","message":{"id":"msg-\(key)","role":"assistant","model":"\(model)","usage":{"input_tokens":5,"output_tokens":\(output),"cache_read_input_tokens":8,"cache_creation_input_tokens":2},"content":"ignored-plaintext"}}
        """
    }

    private func build(
        _ raw: ClientUsageHistory, _ filter: OverviewSourceFilter = .all, _ range: UsageRange = .all,
        archive: ClaudeArchiveSummary? = nil, ocx: UsageReport? = nil
    ) -> OverviewReport {
        OverviewReport.build(
            ocx: ocx, claude: archive, agy: nil, range: range, sourceFilter: filter,
            now: now, timeZone: raw.timeZone, clientHistory: raw
        )
    }

    @Test func claudeMetersSubagentsOnceAndRefreshesAcrossTimeZones() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(root, "\(project)/main.jsonl", [
            assistant("same", output: 1), assistant("same"), "malformed", assistant("neg", output: -1),
            assistant("fake", model: "<synthetic>"), assistant("empty", day: "not-a-date"),
            assistant("desktop", entry: "claude-desktop"), assistant("old", day: "2026-04-12")
        ].joined(separator: "\n"))
        try write(root, "\(project)/main/subagents/agent-sub.jsonl", [
            assistant("same"), assistant("sub", entry: "claude-desktop")
        ].joined(separator: "\n"))
        let reader = ClientUsageReader(homeDirectory: root.path)
        let history = await reader.read(timeZone: .gmt)
        #expect(await reader.read(timeZone: .gmt) == history)
        #expect(build(history).summary.requests == 4)
        let code = build(history, .claude, .thirtyDays)
        #expect(code.days.map(\.date) == ["2026-05-28"])
        #expect(code.requestEvidence == .complete)
        #expect(code.summary.requests == 1)
        let chart = OverviewChartData.build(from: code, now: now, timeZone: .gmt)
        #expect(chart.requestSparkline.count == 30)
        #expect(chart.requestSparkline.map(\.value).reduce(0, +) == 1)
        #expect(code.summary.inputTokens == 15)
        #expect(code.summary.outputTokens == 6)
        #expect(code.summary.totalTokens == 21)
        #expect(code.summary.cacheReadTokens == 8)
        #expect(code.summary.cacheWriteTokens == 2)
        #expect(code.summary.cacheHitRate == 8.0 / 15.0)
        #expect((code.summary.estimatedCostUsd ?? 0) > 0)
        #expect(code.models.first?.requestEvidence == .complete)
        let desktop = build(history, .claudeDesktop)
        #expect(desktop.summary.totalTokens == 42)
        #expect(desktop.apps.first?.displayName == "Claude Desktop")
        #expect(desktop.models.first?.requests == 2)
        let combined = build(history)
        #expect(combined.sourcesForTest == [.claude, .claudeDesktop])
        #expect(combined.models.count == 1)
        #expect(combined.models.first?.sources.count == 2)
        #expect(combined.days.map(\.totalTokens) == [21, 63])
        #expect(combined.models.map(\.totalTokens).reduce(0, +) == 84)
        #expect(combined.providers.map(\.totalTokens).reduce(0, +) == 84)
        #expect(combined.apps.map(\.totalTokens).reduce(0, +) == 84)
        let reloaded = await reader.read(timeZone: try #require(TimeZone(identifier: "America/Los_Angeles")))
        #expect(build(reloaded).days.map(\.date) == ["2026-04-11", "2026-05-27"])
        let onlyDesktop = await reader.read(timeZone: .gmt, disabled: [.claude])
        #expect(!onlyDesktop.hasUsage(.claude))
        #expect(build(onlyDesktop).summary.requests == 2)
        try write(root, "\(project)/main.jsonl", assistant("replacement"))
        let refreshed = await reader.read(timeZone: .gmt)
        #expect(build(refreshed).summary.requests == 3)
        #expect(build(refreshed).days.count == 1)
        let json = String(decoding: try JSONEncoder().encode(combined), as: UTF8.self)
        for value in ["req-same", "msg-same", "ignored-plaintext", root.path, "sdk-cli"] {
            #expect(!json.contains(value))
        }
    }

    @Test func legacyStatsStopAtWatermarkAndRequestCoverageStaysHonest() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(root, "\(project)/history.jsonl", [
            assistant("archived", day: "2026-04-30"), assistant("later"),
            assistant("desktop", day: "2026-04-29", entry: "claude-desktop")
        ].joined(separator: "\n"))
        let history = await ClientUsageReader(homeDirectory: root.path).read(timeZone: .gmt)
        let archive = ClaudeArchiveSummary(
            version: 1, lastComputedDate: "2026-04-30", activitySpan: nil,
            tokenSpan: DateSpan(start: "2026-03-01", end: "2026-04-30"), totalSessions: 0,
            totalMessages: 0, totalTokensIncludingCache: 11, nonCachedTokens: 11, cacheReadTokens: 0,
            cacheCreationTokens: 0, models: [
                ClaudeModelRow(
                    model: "claude-opus-4-7", inputTokens: 9, outputTokens: 2,
                    cacheReadInputTokens: 0, cacheCreationInputTokens: 0
                )
            ], dailyNonCachedTokens: [], dailyActivity: [], hourCounts: [:]
        )
        var snapshot = CoordinatorSnapshot()
        snapshot.claudeHistory = .init(value: archive, fetchedAt: now)
        snapshot.attachLocalUsage(model: nil, history: history, updatedAt: now, disabled: [])
        #expect(snapshot.clientUsageSpan(for: .claude) == DateSpan(start: "2026-03-01", end: "2026-05-28"))
        #expect(snapshot.clientUsageSpan(for: .claudeDesktop) == nil)
        #expect(snapshot.isSourceVisible(.claudeDesktop) == false)
        snapshot.attachLocalUsage(model: nil, history: history, updatedAt: now, disabled: [.claude])
        #expect(snapshot.clientUsageSpan(for: .claudeDesktop)?.end == "2026-04-29")
        let total = build(history, archive: archive)
        #expect(total.summary.totalTokens == 32)
        #expect(total.summary.requests == 1)
        #expect(total.requestEvidence == .partial)
        #expect(total.models.first?.requestEvidence == .partial)
        #expect(total.apps.count == 1)
        #expect(total.sourceTotals?.first?.tokens == 32)
        let recent = build(history, .claude, .sevenDays, archive: archive)
        #expect(recent.requestEvidence == .complete)
        #expect(recent.summary.totalTokens == 21)
        #expect(build(history, .claudeDesktop, .all, archive: archive).summary.totalTokens == 0)
    }

    @Test func onlyMatchingProxyTrafficSuppressesUsageAcrossMultipleApps() throws {
        let payload = """
        {"range":"all","surface":"all","summary":{"requests":2,"totalTokens":32},
        "apps":[{"client":"pi","requests":1,"totalTokens":12},{"client":"codex","requests":1,"totalTokens":20}],
        "days":[{"date":"2026-05-28","requests":2,"totalTokens":32,"models":[
        {"model":"gpt-5","provider":"openai","inputTokens":16,"outputTokens":4,"requests":1,"totalTokens":20},
        {"model":"claude-opus-4-7","provider":"anthropic","inputTokens":10,"outputTokens":2,"requests":1,"totalTokens":12}
        ]}]}
        """
        let proxy = try OcxUsageMapper.map(jsonData: Data(payload.utf8), expectedRange: .all, timeZone: .gmt)
        var history = ClientUsageHistory(timeZone: .gmt)
        var data = ClientLedger()
        data.record(model: "gpt-5", day: "2026-05-28", counts: PricedTokenCounts(uncachedInput: 8, cacheRead: 0, output: 3))
        data.record(model: "claude-opus-4-7", day: "2026-05-28", counts: PricedTokenCounts(uncachedInput: 10, cacheRead: 0, output: 2))
        data.record(model: "gpt-5", day: "2026-05-27", counts: PricedTokenCounts(uncachedInput: 16, cacheRead: 0, output: 4))
        history.ledgers[.pi] = data
        let combined = build(history, ocx: proxy)
        #expect(combined.sourceTotals?.first(where: { $0.source == .pi })?.tokens == 31)
        #expect(combined.summary.totalTokens == 63)
        #expect(combined.summary.requests == 4)
        #expect(build(history, .pi, ocx: proxy).summary.totalTokens == 43)
    }

    @Test func piSkipsManagedLocalCopiesAndDoesNotConfuseCachedTokens() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        func record(_ key: String, model: String) -> String {
            """
            {"type":"message","id":"\(key)","timestamp":"2026-05-28T10:11:13Z","message":{"role":"assistant","model":"\(model)","usage":{"input":15,"output":7,"cacheRead":12,"cacheWrite":6}}}
            """
        }
        try write(root, ".pi/agent/sessions/project/session.jsonl", [
            record("a", model: "gpt-5"), record("a", model: "gpt-5"),
            record("b", model: ModelPriceCatalog.managedLocalModel), record("c", model: "qwen3-coder")
        ].joined(separator: "\n"))
        let raw = await ClientUsageReader(homeDirectory: root.path).read(timeZone: .gmt)
        let report = build(raw)
        #expect(report.summary.requests == 2)
        #expect(report.summary.totalTokens == 80)
        #expect(report.summary.cacheReadTokens == 24)
        #expect(report.summary.cacheWriteTokens == 12)
        #expect(report.days.first?.tokensByFamily[.qwen] == 40)
        #expect(report.sourcesForTest == [.pi])
    }

    @Test func chatLogReplaysReplacementsWithoutCountingLastCallDiagnostics() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = "Library/Application Support/Code/User"
        let files = [
            #"{"kind":0,"v":{"requests":[{"requestId":"r","timestamp":1780000000000,"promptTokens":500,"completionTokens":100}]}}"#,
            #"{"kind":2,"k":["requests"],"v":[{"requestId":"t","timestamp":1780000000000,"modelTotals":[{"model":"gpt-5","inputTokens":16,"cachedTokens":3,"outputTokens":3}]}]}"#,
            #"{"kind":1,"k":["requests",1,"modelTotals"],"v":[{"model":"gpt-5","inputTokens":19,"cachedTokens":7,"outputTokens":5}]}"#,
            #"{"kind":2,"k":["requests"],"v":[{"requestId":"removed","timestamp":1780000000000,"modelTotals":[{"model":"gpt-5","inputTokens":60,"outputTokens":9}]}]}"#,
            #"{"kind":2,"k":["requests"],"i":2}"#
        ]
        try write(root, "\(dir)/workspaceStorage/w/chatSessions/a.jsonl", files.joined(separator: "\n"))
        try write(root, "\(dir)/globalStorage/emptyWindowChatSessions/b.json", #"{"requests":[{"requestId":"other","timestamp":1780000000000,"modelTotals":[{"model":"gpt-5","inputTokens":5,"outputTokens":9}]}]}"#)
        let raw = await ClientUsageReader(homeDirectory: root.path).read(timeZone: .gmt)
        let report = build(raw)
        #expect(report.sourcesForTest == [.vscode])
        #expect(report.summary.totalTokens == 38)
        #expect(report.summary.cacheReadTokens == 7)
        #expect(report.requestEvidence == .unavailable)
        #expect(report.sourceTotals?.first?.requests == nil)
    }

    @Test func unsupportedRootsAndLinkEscapesAreIgnored() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = try write(root, "outside/test.jsonl", assistant("forbidden"))
        let dir = root.appendingPathComponent(project)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("link.jsonl"), withDestinationURL: outside)
        try FileManager.default.linkItem(at: outside, to: dir.appendingPathComponent("hard.jsonl"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent(".claude/projects/linked"), withDestinationURL: outside.deletingLastPathComponent()
        )
        try write(root, "\(project)/trash/subdir.jsonl", assistant("nested"))
        let raw = await ClientUsageReader(homeDirectory: root.path).read(timeZone: .gmt)
        #expect(!raw.hasUsage)
    }

    @Test func mobileProjectionExcludesDisabledClientsAndSharesNoTranscriptContent() async throws {
        let root = try home()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(root, "\(project)/a.jsonl", [assistant("one"), assistant("two", entry: "claude-desktop")].joined(separator: "\n"))
        let history = await ClientUsageReader(homeDirectory: root.path).read(timeZone: .gmt)
        var snap = CoordinatorSnapshot()
        let splash = LocalModelSnapshot(
            history: LocalModelHistory(days: ["2026-05-28": LocalModelMetrics(requests: 1, inputTokens: 80, outputTokens: 4)], timeZone: .gmt),
            updatedAt: now
        )
        snap.attachLocalUsage(model: splash, history: history, updatedAt: now, disabled: [])
        let prefs = UserPreferences(disabledSources: [.claudeDesktop, .splash])
        let projected = CompanionSnapshotProjector.overviewReports(for: snap, preferences: prefs, now: now, timeZone: .gmt)
        #expect(projected[.all]?.summary.totalTokens == 21)
        #expect(projected[.all]?.sourceTotals?.map(\.source) == [.claude])
        #expect(projected[.thirtyDays]?.requestEvidence == .complete)
        for selection in [prefs, UserPreferences(disabledSources: [])] {
            let reports = CompanionSnapshotProjector.overviewReports(for: snap, preferences: selection, now: now, timeZone: .gmt)
            let payload = CompanionSnapshotProjector.project(
                snapshot: snap, preferences: selection, usageReports: reports, now: now, timeZone: .gmt
            )
            let encoded = try CompanionSnapshotCodec.encode(payload)
            let text = String(decoding: encoded, as: UTF8.self)
            for privateField in ["ignored-plaintext", "req-one", "msg-two", ".claude/projects", "clientHistory", "localModel"] {
                #expect(!text.contains(privateField))
            }
            let phone = try CompanionSnapshotCodec.decode(encoded)
            let watch = try #require(WatchSummary.read(try WatchSummary.context(snapshot: phone, isExample: false)))
            let expected: Int64 = selection.disabledSources.isEmpty ? 126 : 21
            for range in CompanionUsageRange.allCases {
                #expect(phone.usage(for: range)?.totalTokens == expected)
            }
            #expect(watch.todayTokens == expected)
            #expect(watch.requests == (selection.disabledSources.isEmpty ? 3 : 1))
        }
        snap.applyingDisabledSources([.claude, .splash])
        #expect(snap.localModel == nil)
        #expect(snap.clientHistory?.hasUsage(.claude) == false)
        #expect(snap.clientHistory?.hasUsage(.claudeDesktop) == true)
    }
}

private extension OverviewReport {
    var sourcesForTest: [OverviewSourceFilter] { sourceTotals?.map(\.source) ?? [] }
}
