import Foundation
import Testing
@testable import QuotaCore

@Suite("Agy transient failure handling")
struct AgyTransientFailureTests {
    private func createTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quota-agy-transient-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeStderrMachOExecutable(at url: URL, stderrFile: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let cSource = """
        #include <stdio.h>
        int main(void) {
            FILE *f = fopen("\(stderrFile.path)", "rb");
            if (!f) { return 1; }
            char buf[4096];
            size_t n;
            while ((n = fread(buf, 1, sizeof(buf), f)) > 0) {
                fwrite(buf, 1, n, stderr);
            }
            fclose(f);
            return 1;
        }
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/clang")
        proc.arguments = ["-x", "c", "-", "-o", url.path]
        let inputPipe = Pipe()
        proc.standardInput = inputPipe
        try proc.run()
        inputPipe.fileHandleForWriting.write(Data(cSource.utf8))
        inputPipe.fileHandleForWriting.closeFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw SourceError.nonZeroExit(code: proc.terminationStatus, summary: "clang failed")
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func fetchError(
        client: AgyCLIClient,
        stderrFile: URL,
        stderrText: String
    ) async throws -> SourceError {
        try Data(stderrText.utf8).write(to: stderrFile, options: .atomic)
        do {
            _ = try await client.fetchAccounts()
            Issue.record("Expected AgyCLIClient to throw for stderr: \(stderrText)")
            throw SourceError.nonZeroExit(code: -1, summary: "expected failure")
        } catch let error as SourceError {
            return error
        }
    }

    @Test("AgyCLIClient classifies transient network errors, daemon offline, and generic failures")
    func agyCLIClientErrorClassification() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let binDir = tempDir.appendingPathComponent("bin", isDirectory: true)
        let agyBinary = binDir.appendingPathComponent("agy")
        let stderrFile = tempDir.appendingPathComponent("stderr.txt")
        try writeStderrMachOExecutable(at: agyBinary, stderrFile: stderrFile)

        let locator = ToolLocator(
            homeDirectory: tempDir.path,
            extraBinDirectories: [binDir.path],
            shellFallbackRunner: { _ in nil }
        )
        let runner = CommandRunner(locator: locator)
        let client = AgyCLIClient(runner: runner)

        let routeError = try await fetchError(
            client: client,
            stderrFile: stderrFile,
            stderrText: "Post \"https://play.googleapis.com/log\": dial tcp 172.217.118.4:443: connect: no route to host\n"
        )
        #expect(routeError == .networkUnavailable)
        #expect(routeError.shortDescription(locale: Locale(identifier: "zh-Hans")) == "网络不可用")
        #expect(routeError.shortDescription(locale: Locale(identifier: "en")) == "Network Unavailable")
        #expect(routeError.sanitized() == .networkUnavailable)

        let markers = [
            "No Route To Host",
            "connect: network is unreachable",
            "connect: network is down",
            "read tcp: i/o timeout",
            "Post \"https://play.googleapis.com/log\": context deadline exceeded",
            "dial tcp: lookup play.googleapis.com: no such host",
            "read: connection reset by peer",
            "net/http: TLS handshake timeout",
            "lookup play.googleapis.com: Temporary failure in name resolution",
            "curl: (6) Could not resolve host: play.googleapis.com"
        ]
        for marker in markers {
            let err = try await fetchError(client: client, stderrFile: stderrFile, stderrText: marker)
            #expect(err == .networkUnavailable, "Expected .networkUnavailable for \(marker)")
        }

        let genericError = try await fetchError(
            client: client,
            stderrFile: stderrFile,
            stderrText: "unexpected failure\n"
        )
        #expect(genericError == .nonZeroExit(code: 1, summary: "unexpected failure"))

        let offlineError = try await fetchError(
            client: client,
            stderrFile: stderrFile,
            stderrText: "dial tcp 127.0.0.1:4242: connect: connection refused\n"
        )
        #expect(offlineError == .daemonOffline(tool: "agy"))
    }

    private func makeCoordinator(
        tempDir: URL,
        agyPollIntervalSeconds: TimeInterval,
        agyClient: FailingAgyMockClient,
        clock: TransientFailureClock
    ) -> RefreshCoordinator {
        RefreshCoordinator(
            preferences: UserPreferences(agyPollIntervalSeconds: agyPollIntervalSeconds),
            ocxClient: DummyOcxMockClient(),
            agyClient: agyClient,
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

    @Test("RefreshCoordinator backs off agyAccounts using agyPollIntervalSeconds when all accounts fail")
    func agyAccountsBackoffUsesPollInterval() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = TransientFailureClock(now: now)
        let mockAgy = FailingAgyMockClient()
        let coordinator = makeCoordinator(
            tempDir: tempDir,
            agyPollIntervalSeconds: 10,
            agyClient: mockAgy,
            clock: clock
        )

        await coordinator.refreshAgyAccounts()
        let firstRetry = await coordinator.retryInfo(for: .agyAccounts)
        #expect(firstRetry.consecutiveFailures == 1)
        #expect(firstRetry.nextAllowedAttemptAt == now.addingTimeInterval(10))
        #expect(await mockAgy.callCount == 1)

        await coordinator.refreshAgyAccounts()
        let secondRetry = await coordinator.retryInfo(for: .agyAccounts)
        #expect(secondRetry.consecutiveFailures == 2)
        #expect(secondRetry.nextAllowedAttemptAt == now.addingTimeInterval(20))
        #expect(await mockAgy.callCount == 2)

        clock.advance(by: 19.9)
        await coordinator.performBackgroundPollTick()
        #expect(await mockAgy.callCount == 2)

        clock.advance(by: 0.1)
        await coordinator.performBackgroundPollTick()
        let thirdRetry = await coordinator.retryInfo(for: .agyAccounts)
        #expect(await mockAgy.callCount == 3)
        #expect(thirdRetry.consecutiveFailures == 3)
        #expect(thirdRetry.nextAllowedAttemptAt == clock.now.addingTimeInterval(40))
    }

    @Test("RefreshCoordinator scales agyAccounts backoff by low-power multiplier")
    func agyAccountsBackoffScalesWithLowPower() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = TransientFailureClock(now: now)
        let mockAgy = FailingAgyMockClient()
        let coordinator = makeCoordinator(
            tempDir: tempDir,
            agyPollIntervalSeconds: 5,
            agyClient: mockAgy,
            clock: clock
        )

        await coordinator.setPowerCondition(isLowPower: true, isScreenAsleep: false)

        await coordinator.refreshAgyAccounts()
        let firstRetry = await coordinator.retryInfo(for: .agyAccounts)
        #expect(firstRetry.consecutiveFailures == 1)
        #expect(firstRetry.nextAllowedAttemptAt == now.addingTimeInterval(10))

        await coordinator.refreshAgyAccounts()
        let secondRetry = await coordinator.retryInfo(for: .agyAccounts)
        #expect(secondRetry.consecutiveFailures == 2)
        #expect(secondRetry.nextAllowedAttemptAt == now.addingTimeInterval(20))
    }

    @Test("SourceFetchState.isPastStaleLimit checks fetchedAt presence and strict threshold")
    func sourceFetchStateIsPastStaleLimit() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let missingFetchedAt = SourceFetchState<[QuotaAccount]>(
            value: [],
            fetchedAt: nil,
            lastError: .networkUnavailable,
            staleAfterSeconds: 30
        )
        #expect(missingFetchedAt.isPastStaleLimit(now: now) == false)

        let equalToThreshold = SourceFetchState<[QuotaAccount]>(
            value: [],
            fetchedAt: now.addingTimeInterval(-30),
            lastError: .networkUnavailable,
            staleAfterSeconds: 30
        )
        #expect(equalToThreshold.isPastStaleLimit(now: now) == false)

        let pastThreshold = SourceFetchState<[QuotaAccount]>(
            value: [],
            fetchedAt: now.addingTimeInterval(-31),
            lastError: .networkUnavailable,
            staleAfterSeconds: 30
        )
        #expect(pastThreshold.isPastStaleLimit(now: now) == true)

        let slightlyPastThreshold = SourceFetchState<[QuotaAccount]>(
            value: [],
            fetchedAt: now.addingTimeInterval(-30.1),
            lastError: .networkUnavailable,
            staleAfterSeconds: 30
        )
        #expect(slightlyPastThreshold.isPastStaleLimit(now: now) == true)
    }
}

private final class TransientFailureClock: @unchecked Sendable {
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

private actor FailingAgyMockClient: AgyDataClient {
    private(set) var callCount = 0

    func fetchAccounts() async throws -> [QuotaAccount] {
        callCount += 1
        throw SourceError.networkUnavailable
    }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        throw SourceError.binaryNotFound(tool: "agy")
    }
}

private struct DummyOcxMockClient: OcxDataClient {
    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        []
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
