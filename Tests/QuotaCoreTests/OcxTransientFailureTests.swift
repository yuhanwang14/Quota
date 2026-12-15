import Foundation
import Testing
@testable import QuotaCore

@Suite("Ocx transient failure handling")
struct OcxTransientFailureTests {
    private func createTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quota-ocx-transient-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeExecutable(at url: URL, script: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(script.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func fetchError(
        client: OcxCLIClient,
        stderrFile: URL,
        stderrText: String
    ) async throws -> SourceError {
        try Data(stderrText.utf8).write(to: stderrFile, options: .atomic)
        do {
            _ = try await client.fetchAccounts(refresh: false)
            Issue.record("Expected OcxCLIClient to throw for stderr: \(stderrText)")
            throw SourceError.nonZeroExit(code: -1, summary: "expected failure")
        } catch let error as SourceError {
            return error
        }
    }

    @Test("OcxCLIClient classifies transient network errors, daemon offline, and generic failures")
    func ocxCLIClientErrorClassification() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let binDir = tempDir.appendingPathComponent("bin", isDirectory: true)
        let ocxBinary = binDir.appendingPathComponent("ocx")
        let stderrFile = tempDir.appendingPathComponent("stderr.txt")
        let script = """
        #!/bin/sh
        cat "\(stderrFile.path)" >&2
        exit 1
        """
        try writeExecutable(at: ocxBinary, script: script)

        let locator = ToolLocator(
            homeDirectory: tempDir.path,
            extraBinDirectories: [binDir.path],
            shellFallbackRunner: { _ in nil }
        )
        let runner = CommandRunner(locator: locator)
        let client = OcxCLIClient(runner: runner)

        let routeError = try await fetchError(
            client: client,
            stderrFile: stderrFile,
            stderrText: "dial tcp 1.2.3.4:443: connect: no route to host\n"
        )
        #expect(routeError == .networkUnavailable)
        #expect(routeError.shortDescription(locale: Locale(identifier: "zh-Hans")) == "网络不可用")
        #expect(routeError.shortDescription(locale: Locale(identifier: "en")) == "Network Unavailable")
        #expect(routeError.sanitized() == .networkUnavailable)

        let offlineError = try await fetchError(
            client: client,
            stderrFile: stderrFile,
            stderrText: "connection refused\n"
        )
        #expect(offlineError == .daemonOffline(tool: "ocx"))

        let precedenceError = try await fetchError(
            client: client,
            stderrFile: stderrFile,
            stderrText: "dial tcp 127.0.0.1:4242: connect: connection refused: no route to host\n"
        )
        #expect(precedenceError == .daemonOffline(tool: "ocx"))

        let genericError = try await fetchError(
            client: client,
            stderrFile: stderrFile,
            stderrText: "unexpected failure\n"
        )
        #expect(genericError == .nonZeroExit(code: 1, summary: "unexpected failure"))
    }

    @Test("SourceError.isNetworkFailure matches case-insensitively and rejects unrelated text")
    func sourceErrorIsNetworkFailure() {
        let mixedCaseMarkers = [
            "Dial TCP: Connect: No Route To Host",
            "Connect: Network Is Unreachable",
            "ERROR: NETWORK IS DOWN",
            "Read TCP 1.2.3.4:443: I/O Timeout",
            "Post request: Context Deadline Exceeded",
            "Lookup example: No Such Host",
            "Read: Connection Reset By Peer",
            "Net/HTTP: TLS Handshake Timeout",
            "Lookup host: Temporary Failure In Name Resolution",
            "Curl: Could Not Resolve Host"
        ]
        for marker in mixedCaseMarkers {
            #expect(SourceError.isNetworkFailure(marker) == true, "Expected true for \(marker)")
        }

        #expect(SourceError.isNetworkFailure("unexpected failure") == false)
        #expect(SourceError.isNetworkFailure("connection refused") == false)
        #expect(SourceError.isNetworkFailure("") == false)
    }

    private func makeCoordinator(
        tempDir: URL,
        ocxPollIntervalSeconds: TimeInterval,
        ocxClient: FailingOcxMockClient,
        clock: OcxTransientFailureClock
    ) -> RefreshCoordinator {
        RefreshCoordinator(
            preferences: UserPreferences(ocxPollIntervalSeconds: ocxPollIntervalSeconds),
            ocxClient: ocxClient,
            agyClient: DummyAgyMockClient(),
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("missing-codex.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: tempDir.path),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("missing-state.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("missing-ai.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snapshot.json")),
            nowProvider: { clock.now }
        )
    }

    @Test("RefreshCoordinator backs off ocxAccounts using ocxPollIntervalSeconds")
    func ocxAccountsBackoffUsesPollInterval() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = OcxTransientFailureClock(now: now)
        let mockOcx = FailingOcxMockClient()
        let coordinator = makeCoordinator(
            tempDir: tempDir,
            ocxPollIntervalSeconds: 5,
            ocxClient: mockOcx,
            clock: clock
        )

        await coordinator.refreshOcxAccounts(deepProbe: false)
        let firstRetry = await coordinator.retryInfo(for: .ocxAccounts)
        #expect(firstRetry.consecutiveFailures == 1)
        #expect(firstRetry.nextAllowedAttemptAt == now.addingTimeInterval(5))
        #expect(await mockOcx.callCount == 1)

        await coordinator.refreshOcxAccounts(deepProbe: false)
        let secondRetry = await coordinator.retryInfo(for: .ocxAccounts)
        #expect(secondRetry.consecutiveFailures == 2)
        #expect(secondRetry.nextAllowedAttemptAt == now.addingTimeInterval(10))
        #expect(await mockOcx.callCount == 2)

        clock.advance(by: 9.9)
        await coordinator.performBackgroundPollTick()
        #expect(await mockOcx.callCount == 2)

        clock.advance(by: 0.1)
        await coordinator.performBackgroundPollTick()
        let thirdRetry = await coordinator.retryInfo(for: .ocxAccounts)
        #expect(await mockOcx.callCount == 3)
        #expect(thirdRetry.consecutiveFailures == 3)
        #expect(thirdRetry.nextAllowedAttemptAt == clock.now.addingTimeInterval(20))
    }

    @Test("RefreshCoordinator scales ocxAccounts backoff by low-power multiplier")
    func ocxAccountsBackoffScalesWithLowPower() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = OcxTransientFailureClock(now: now)
        let mockOcx = FailingOcxMockClient()
        let coordinator = makeCoordinator(
            tempDir: tempDir,
            ocxPollIntervalSeconds: 5,
            ocxClient: mockOcx,
            clock: clock
        )

        await coordinator.setPowerCondition(isLowPower: true, isScreenAsleep: false)

        await coordinator.refreshOcxAccounts(deepProbe: false)
        let firstRetry = await coordinator.retryInfo(for: .ocxAccounts)
        #expect(firstRetry.consecutiveFailures == 1)
        #expect(firstRetry.nextAllowedAttemptAt == now.addingTimeInterval(10))

        await coordinator.refreshOcxAccounts(deepProbe: false)
        let secondRetry = await coordinator.retryInfo(for: .ocxAccounts)
        #expect(secondRetry.consecutiveFailures == 2)
        #expect(secondRetry.nextAllowedAttemptAt == now.addingTimeInterval(20))
    }

    @Test("RefreshCoordinator backs off ocxAccounts using ocxPollIntervalSeconds on generic errors")
    func ocxAccountsBackoffUsesPollIntervalOnGenericError() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = OcxTransientFailureClock(now: now)
        let mockOcx = FailingOcxMockClient(errorToThrow: MockGenericOcxError.unexpected)
        let coordinator = makeCoordinator(
            tempDir: tempDir,
            ocxPollIntervalSeconds: 5,
            ocxClient: mockOcx,
            clock: clock
        )

        await coordinator.refreshOcxAccounts(deepProbe: false)
        let firstRetry = await coordinator.retryInfo(for: .ocxAccounts)
        let snapshot = await coordinator.currentSnapshot()
        #expect(firstRetry.consecutiveFailures == 1)
        #expect(firstRetry.nextAllowedAttemptAt == now.addingTimeInterval(5))
        if case .decodeFailed = snapshot.ocxAccounts.lastError {
        } else {
            Issue.record("Expected decodeFailed, got \(String(describing: snapshot.ocxAccounts.lastError))")
        }
    }
}

private enum MockGenericOcxError: Error {
    case unexpected
}

private final class OcxTransientFailureClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(now: Date) {
        self.current = now
    }

    var now: Date {
        lock.withLock { current }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { current = current.addingTimeInterval(seconds) }
    }
}

private actor FailingOcxMockClient: OcxDataClient {
    private(set) var callCount = 0
    private let errorToThrow: any Error

    init(errorToThrow: any Error = SourceError.networkUnavailable) {
        self.errorToThrow = errorToThrow
    }

    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        _ = refresh
        callCount += 1
        throw errorToThrow
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        UsageReport(
            range: range,
            surface: surface,
            generatedAt: Date(),
            summary: UsageSummary(
                requests: 0,
                measuredRequests: 0,
                unreportedRequests: 0,
                inputTokens: 0,
                outputTokens: 0,
                cachedInputTokens: 0,
                cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0,
                totalTokens: 0,
                coverageRatio: 0
            ),
            truncation: UsageTruncationFlags(),
            days: [],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
    }
}

private struct DummyAgyMockClient: AgyDataClient {
    func fetchAccounts() async throws -> [QuotaAccount] {
        []
    }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        _ = extraAccount
        return []
    }
}
