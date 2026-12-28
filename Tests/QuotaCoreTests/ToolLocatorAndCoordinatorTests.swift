import Darwin
import Foundation
import SQLite3
import Testing
@testable import QuotaCore

@Suite("ToolLocator, CommandRunner, Cache & RefreshCoordinator")
struct ToolLocatorAndCoordinatorTests {
    private func createTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("quota-loc-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func createCanonicalTempDir() throws -> URL {
        let dir = try createTempDir()
        if let resolvedPtr = realpath(dir.path, nil) {
            defer { free(resolvedPtr) }
            return URL(fileURLWithPath: String(cString: resolvedPtr), isDirectory: true)
        }
        return dir
    }

    private func createExecutable(at url: URL, contents: String = "#!/bin/sh\nexit 0\n") throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func createFakeMachOExecutable(at url: URL, magicBytes: [UInt8] = [0xCF, 0xFA, 0xED, 0xFE]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data(magicBytes)
        data.append(contentsOf: [0x00, 0x00, 0x00, 0x00])
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    @Test("ToolLocator semver boundary matching: alias 23 matches v23.* and rejects v2.x and v230")
    func nvmSemverBoundaryMatching() async throws {
        #expect(ToolLocator.matchesSemverSpec(versionName: "v23.11.1", spec: "23") == true)
        #expect(ToolLocator.matchesSemverSpec(versionName: "v23.0.0", spec: "23") == true)
        #expect(ToolLocator.matchesSemverSpec(versionName: "v2.1.0", spec: "23") == false)
        #expect(ToolLocator.matchesSemverSpec(versionName: "v230.0.0", spec: "23") == false)
        #expect(ToolLocator.matchesSemverSpec(versionName: "v23.11.1", spec: "23.11") == true)
        #expect(ToolLocator.matchesSemverSpec(versionName: "v23.1.1", spec: "23.11") == false)

        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }

        let v2 = home.appendingPathComponent(".nvm/versions/node/v2.9.0/bin/ocx")
        let v23Old = home.appendingPathComponent(".nvm/versions/node/v23.4.0/bin/ocx")
        let v23New = home.appendingPathComponent(".nvm/versions/node/v23.11.1/bin/ocx")
        let v230 = home.appendingPathComponent(".nvm/versions/node/v230.0.0/bin/ocx")
        try createExecutable(at: v2)
        try createExecutable(at: v23Old)
        try createExecutable(at: v23New)
        try createExecutable(at: v230)

        let aliasDir = home.appendingPathComponent(".nvm/alias")
        try FileManager.default.createDirectory(at: aliasDir, withIntermediateDirectories: true)
        try "23\n".write(to: aliasDir.appendingPathComponent("default"), atomically: true, encoding: .utf8)

        let locator = ToolLocator(homeDirectory: home.path, extraBinDirectories: [])
        let resolved = await locator.resolve(.ocx)
        #expect(resolved == v23New.path)
    }

    @Test("ToolLocator 3-layer indirect nvm alias and cycle safety")
    func nvmThreeLayerIndirectAlias() async throws {
        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }

        let v23 = home.appendingPathComponent(".nvm/versions/node/v23.11.1/bin/ocx")
        let v230 = home.appendingPathComponent(".nvm/versions/node/v230.0.0/bin/ocx")
        let v2 = home.appendingPathComponent(".nvm/versions/node/v2.1.0/bin/ocx")
        try createExecutable(at: v23)
        try createExecutable(at: v230)
        try createExecutable(at: v2)

        let aliasDir = home.appendingPathComponent(".nvm/alias")
        try FileManager.default.createDirectory(at: aliasDir, withIntermediateDirectories: true)
        try "tier1\n".write(to: aliasDir.appendingPathComponent("default"), atomically: true, encoding: .utf8)
        try "tier2\n".write(to: aliasDir.appendingPathComponent("tier1"), atomically: true, encoding: .utf8)
        try "tier3\n".write(to: aliasDir.appendingPathComponent("tier2"), atomically: true, encoding: .utf8)
        try "23\n".write(to: aliasDir.appendingPathComponent("tier3"), atomically: true, encoding: .utf8)

        let locator = ToolLocator(homeDirectory: home.path, extraBinDirectories: [])
        let resolved = await locator.resolve(.ocx)
        #expect(resolved == v23.path)

        try "tier1\n".write(to: aliasDir.appendingPathComponent("tier3"), atomically: true, encoding: .utf8)
        await locator.invalidate(.ocx)
        let resolvedFallback = await locator.resolve(.ocx)
        #expect(resolvedFallback == v230.path)
    }

    @Test("ToolLocator sentinel-prefixed line parsing strips banners and ANSI escapes")
    func sentinelPrefixedLineParsing() async throws {
        let noisyStdout = """
        \u{001B}[32mWelcome to zsh!\u{001B}[0m
        alias ocx='echo ignore'
        __QUOTA_LOCATE_OCX__=/opt/homebrew/bin/ocx
        __QUOTA_LOCATE_AGY__=/Users/test/.local/bin/agy
        Done!
        """
        #expect(ToolLocator.parseSentinelLineOutput(noisyStdout, tool: .ocx) == "/opt/homebrew/bin/ocx")
        #expect(ToolLocator.parseSentinelLineOutput(noisyStdout, tool: .agy) == "/Users/test/.local/bin/agy")

        let home = try createTempDir()
        defer { try? FileManager.default.removeItem(at: home) }
        let customAgy = home.appendingPathComponent("custom/agy")
        try createFakeMachOExecutable(at: customAgy)

        let locator = ToolLocator(homeDirectory: home.path, extraBinDirectories: []) { tool in
            "Warning: MOTD\n__QUOTA_LOCATE_AGY__=\(customAgy.path)\n"
        }
        let resolved = await locator.resolve(.agy)
        #expect(resolved == customAgy.path)
    }

    @Test("CommandRunner handles >64KB output without pipe deadlock and injects PATH")
    func commandRunnerLargePipeOutput() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mockOcx = tempDir.appendingPathComponent("bin/ocx")
        let script = """
        #!/usr/bin/env python3
        import sys
        sys.stdout.write("A" * 140000)
        sys.stderr.write("E" * 70000)
        sys.stdout.flush()
        sys.stderr.flush()
        """
        try createExecutable(at: mockOcx, contents: script)

        let runner = CommandRunner(locator: ToolLocator(homeDirectory: tempDir.path, extraBinDirectories: []))
        await runner.updateCustomPaths(ocxPath: mockOcx.path, agyPath: nil)

        let output = try await runner.run(.ocxAccountList(refresh: false))
        #expect(output.exitCode == 0)
        #expect(output.stdout.count == 140_000)
        #expect(output.stderr.count == 70_000)

        let env = CommandRunner.buildEnvironment(forExecutablePath: mockOcx.path)
        #expect(env["PATH"]?.hasPrefix(mockOcx.deletingLastPathComponent().path) == true)
    }

    @Test("RefreshCoordinator single-flight, error cache retention, 60s cooldown, and SnapshotCacheStore")
    func refreshCoordinatorAndCacheStore() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cacheURL = tempDir.appendingPathComponent("snapshot.json")
        let cacheStore = SnapshotCacheStore(fileURL: cacheURL)

        let mockOcx = MockOcxClient()
        let mockAgy = MockAgyClient()

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: mockOcx,
            agyClient: mockAgy,
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("missing.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("missing.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("missing2.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("missing3.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("missing4.db").path
            ),
            cacheStore: cacheStore
        )

        let stream = await coordinator.snapshots()
        var iterator = stream.makeAsyncIterator()
        let initialEvent = await iterator.next()
        #expect(initialEvent?.ocxAccounts.value == nil)

        await withTaskGroup(of: Void.self) { group in
            group.addTask { await coordinator.refreshOcxAccounts(deepProbe: false) }
            group.addTask { await coordinator.refreshOcxAccounts(deepProbe: false) }
            group.addTask { await coordinator.refreshOcxAccounts(deepProbe: false) }
        }
        #expect(await mockOcx.accountCallCount == 1)

        var sawPopulated = false
        for _ in 0..<4 {
            if let next = await iterator.next(), next.ocxAccounts.value?.count == 1, !next.ocxAccounts.isRefreshing {
                sawPopulated = true
                break
            }
        }
        #expect(sawPopulated == true)

        let loaded = try #require(cacheStore.load())
        #expect(loaded.schemaVersion == AppSnapshotCache.currentSchemaVersion)
        #expect(loaded.ocxAccounts.value?.count == 1)

        let coldCoordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: mockOcx,
            agyClient: mockAgy,
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cacheStore: cacheStore
        )
        await coldCoordinator.loadCachedSnapshot()
        let coldSnap = await coldCoordinator.currentSnapshot()
        #expect(coldSnap.ocxAccounts.value?.count == 1)

        await mockOcx.setShouldFail(true)
        await coordinator.refreshOcxAccounts(deepProbe: true)
        let afterFail = await coordinator.currentSnapshot()
        #expect(afterFail.ocxAccounts.value?.count == 1)
        #expect(afterFail.ocxAccounts.lastError == .daemonOffline(tool: "ocx"))
        #expect(afterFail.deepProbeCooldownRemaining() > 0)
        #expect(await mockOcx.lastRefreshFlag == true)

        await mockOcx.setShouldFail(false)
        await coordinator.refreshOcxAccounts(deepProbe: true)
        #expect(await mockOcx.lastRefreshFlag == false)
    }

    @Test("ToolLocator rejects nvm alias path traversal, symlinks outside alias dir, and non-regular files")
    func nvmAliasContainment() async throws {
        let root = try createTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let home = root.appendingPathComponent("home")
        let outsideFile = root.appendingPathComponent("outside-secret.txt")
        try "23\n".write(to: outsideFile, atomically: true, encoding: .utf8)

        let v2 = home.appendingPathComponent(".nvm/versions/node/v2.1.0/bin/ocx")
        let v23 = home.appendingPathComponent(".nvm/versions/node/v23.11.1/bin/ocx")
        try createExecutable(at: v2)
        try createExecutable(at: v23)

        let aliasDir = home.appendingPathComponent(".nvm/alias")
        try FileManager.default.createDirectory(at: aliasDir, withIntermediateDirectories: true)
        let locator = ToolLocator(homeDirectory: home.path, extraBinDirectories: [])

        let ltsDir = aliasDir.appendingPathComponent("lts")
        try FileManager.default.createDirectory(at: ltsDir, withIntermediateDirectories: true)
        try "23\n".write(to: ltsDir.appendingPathComponent("iron"), atomically: true, encoding: .utf8)
        let v230 = home.appendingPathComponent(".nvm/versions/node/v230.0.0/bin/ocx")
        try createExecutable(at: v230)

        try "lts/iron\n".write(to: aliasDir.appendingPathComponent("default"), atomically: true, encoding: .utf8)
        #expect(await locator.resolve(.ocx) == v23.path)

        try "../../outside-secret.txt\n".write(to: aliasDir.appendingPathComponent("default"), atomically: true, encoding: .utf8)
        await locator.invalidate(.ocx)
        #expect(await locator.resolve(.ocx) == v230.path)

        try "\(outsideFile.path)\n".write(to: aliasDir.appendingPathComponent("default"), atomically: true, encoding: .utf8)
        await locator.invalidate(.ocx)
        #expect(await locator.resolve(.ocx) == v230.path)

        try "23;rm\n".write(to: aliasDir.appendingPathComponent("default"), atomically: true, encoding: .utf8)
        await locator.invalidate(.ocx)
        #expect(await locator.resolve(.ocx) == v230.path)

        let symlinkAlias = aliasDir.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(at: symlinkAlias, withDestinationURL: outsideFile)
        try "escape\n".write(to: aliasDir.appendingPathComponent("default"), atomically: true, encoding: .utf8)
        await locator.invalidate(.ocx)
        #expect(await locator.resolve(.ocx) == v230.path)

        try "lts\n".write(to: aliasDir.appendingPathComponent("default"), atomically: true, encoding: .utf8)
        await locator.invalidate(.ocx)
        #expect(await locator.resolve(.ocx) == v230.path)

        let defaultFile = aliasDir.appendingPathComponent("default")
        try FileManager.default.removeItem(at: defaultFile)
        try FileManager.default.createSymbolicLink(at: defaultFile, withDestinationURL: outsideFile)
        await locator.invalidate(.ocx)
        #expect(await locator.resolve(.ocx) == v230.path)
    }

    @Test("ProcessExecutor cancellation guarantees single continuation resume before launch, during run, and near exit")
    func processExecutorCancellationRaces() async throws {
        let preCancelledTask = Task {
            try await withTestTimeout(seconds: 3) {
                try await ProcessExecutor.run(
                    executablePath: "/bin/sleep",
                    arguments: ["10"],
                    environment: [:],
                    timeoutSeconds: 10
                )
            }
        }
        preCancelledTask.cancel()
        do {
            _ = try await preCancelledTask.value
            Issue.record("Expected cancellation error")
        } catch {
        }

        let started = ContinuousClock.now
        let midRunTask = Task {
            try await withTestTimeout(seconds: 4) {
                try await ProcessExecutor.run(
                    executablePath: "/bin/sleep",
                    arguments: ["10"],
                    environment: [:],
                    timeoutSeconds: 10
                )
            }
        }
        try await Task.sleep(for: .milliseconds(80))
        midRunTask.cancel()
        do {
            _ = try await midRunTask.value
            Issue.record("Expected cancellation error")
        } catch {
            let elapsed = ContinuousClock.now - started
            #expect(elapsed < .seconds(2))
        }

        for _ in 0..<15 {
            let raceTask = Task {
                try await withTestTimeout(seconds: 4) {
                    try await ProcessExecutor.run(
                        executablePath: "/bin/sh",
                        arguments: ["-c", "sleep 0.02"],
                        environment: [:],
                        timeoutSeconds: 5
                    )
                }
            }
            try await Task.sleep(for: .milliseconds(15))
            raceTask.cancel()
            _ = try? await raceTask.value
        }

        try await waitUntil(timeoutSeconds: 3) {
            ProcessExecutor.activePipeReaderCount == 0
        }
        #expect(ProcessExecutor.activePipeReaderCount == 0)
    }

    @Test("ProcessExecutor terminates entire process group including stdout-holding descendants and closes pipe readers")
    func processExecutorKillsDescendantProcessTree() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let childPidFile = tempDir.appendingPathComponent("child.pid")
        let scriptFile = tempDir.appendingPathComponent("spawn-tree.sh")

        let script = """
        #!/bin/sh
        /bin/sh -c 'trap "" TERM; echo $$ > "$1"; while true; do /bin/sleep 1; done' sh "\(childPidFile.path)" &
        wait
        """
        try createExecutable(at: scriptFile, contents: script)

        let started = ContinuousClock.now
        var timedOut = false
        do {
            _ = try await withTestTimeout(seconds: 5) {
                try await ProcessExecutor.run(
                    executablePath: scriptFile.path,
                    arguments: [],
                    environment: ["PATH": "/usr/bin:/bin"],
                    timeoutSeconds: 1
                )
            }
        } catch let err as ProcessExecutorError {
            if case .timedOut = err {
                timedOut = true
            }
        }

        let elapsed = ContinuousClock.now - started
        #expect(timedOut == true)
        #expect(elapsed < .seconds(2))

        try await waitUntil(timeoutSeconds: 2) {
            FileManager.default.fileExists(atPath: childPidFile.path)
        }
        let childPidText = try String(contentsOf: childPidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let childPid = try #require(pid_t(childPidText))
        defer { _ = kill(childPid, SIGKILL) }

        try await waitUntil(timeoutSeconds: 4) {
            kill(childPid, 0) != 0 && ProcessExecutor.activePipeReaderCount == 0
        }
        #expect(kill(childPid, 0) != 0)
        #expect(ProcessExecutor.activePipeReaderCount == 0)
    }

    @Test("CLI non-zero exit redacts secrets in stderr and caps summary at 120 characters")
    func cliErrorSummaryRedactedAndCapped() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fakeOcx = tempDir.appendingPathComponent("bin/ocx")
        let longNoise = String(repeating: "x", count: 15) + " " + String(repeating: "y", count: 15) + " "
        let script = """
        #!/bin/sh
        echo "Auth failed for alice@example.com key sk-0****0000 tok=ABCDEFGHIJKLMNOPQRSTUVWXYZ1234 \(String(repeating: "tail ", count: 30))" >&2
        exit 2
        """
        try createExecutable(at: fakeOcx, contents: script)

        let runner = CommandRunner(
            locator: ToolLocator(homeDirectory: tempDir.path, extraBinDirectories: []),
            customOcxPath: fakeOcx.path
        )
        let client = OcxCLIClient(runner: runner)

        var capturedError: SourceError?
        do {
            _ = try await client.fetchAccounts(refresh: false)
        } catch let err as SourceError {
            capturedError = err
        }

        let err = try #require(capturedError)
        guard case .nonZeroExit(let code, let summary) = err else {
            Issue.record("Expected nonZeroExit, got \(err)")
            return
        }
        _ = longNoise
        #expect(code == 2)
        #expect(summary.count <= 120)
        #expect(!summary.contains("@"))
        #expect(!summary.contains("sk-"))
        #expect(!summary.contains("****"))
        #expect(!summary.contains("ABCDEFGHIJKLMNOPQRSTUVWXYZ1234"))
    }

    @Test("RefreshCoordinator handles deep-probe coalescing, backoff, cutoff keys, surfaces, cold paths, cache schema, and stream bounds")
    func coordinatorFixesRegressionSuite() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cacheURL = tempDir.appendingPathComponent("snapshot.json")
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "savedAt": "2026-12-06T00:00:00Z",
          "ocxAccounts": { "isRefreshing": false, "staleAfterSeconds": 240 },
          "agyAccounts": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsageToday": { "isRefreshing": false, "staleAfterSeconds": 300 },
          "history": {}
        }
        """
        try legacyJSON.write(to: cacheURL, atomically: true, encoding: .utf8)
        let cacheStore = SnapshotCacheStore(fileURL: cacheURL)
        #expect(cacheStore.load() == nil)

        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let mockOcx = ProgrammableOcxClient()
        let mockAgy = MockAgyClient()

        let dbPath = tempDir.appendingPathComponent("state_5.sqlite").path
        try createCodexSQLite(at: dbPath, threadCreatedAt: 1_784_980_000)

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: mockOcx,
            agyClient: mockAgy,
            codexReader: CodexHistoryReader(databasePath: dbPath, timeZone: TimeZone(secondsFromGMT: 0)!),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("missing.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("missing2.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("missing3.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("missing4.db").path
            ),
            cacheStore: cacheStore,
            nowProvider: { clock.now }
        )

        let enteredLight = AsyncStream<Void>.makeStream()
        await mockOcx.setAccountFetchStartHook {
            enteredLight.continuation.yield()
        }
        await mockOcx.setDelay(milliseconds: 90)
        let lightTask = Task { await coordinator.refreshOcxAccounts(deepProbe: false) }
        var lightIter = enteredLight.stream.makeAsyncIterator()
        _ = await lightIter.next()
        await mockOcx.setAccountFetchStartHook(nil)
        await coordinator.refreshOcxAccounts(deepProbe: true)
        await lightTask.value
        let flagsAfterCoalesce = await mockOcx.refreshFlags
        #expect(flagsAfterCoalesce == [false, true])
        let cooldownAfterCoalesce = await coordinator.currentSnapshot().deepProbeCooldownRemaining(now: clock.now)
        #expect(cooldownAfterCoalesce > 0)

        await mockOcx.setDelay(milliseconds: 50)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await coordinator.refreshOcxUsage(range: .today, surface: .all) }
            group.addTask { await coordinator.refreshOcxUsage(range: .today, surface: .codex) }
        }
        let snapAfterSurfaces = await coordinator.currentSnapshot()
        #expect(snapAfterSurfaces.usageState(for: .today, surface: .all).value?.surface == .all)
        #expect(snapAfterSurfaces.usageState(for: .today, surface: .codex).value?.surface == .codex)

        await mockOcx.setShouldFailUsageAll(true)
        await coordinator.refreshHistoryLazily(force: true)
        let missingCutoffSnap = await coordinator.currentSnapshot()
        #expect(missingCutoffSnap.codexHistory.value == nil)
        #expect(missingCutoffSnap.codexHistory.lastError != nil)

        clock.advance(by: 65)
        await mockOcx.setShouldFailUsageAll(false)
        await mockOcx.setUsageAllFirstDay("2026-07-25")
        await coordinator.refreshHistoryLazily(force: false)
        let firstCodexSnap = await coordinator.currentSnapshot()
        #expect(firstCodexSnap.codexHistory.value?.threadCount == 0)

        clock.advance(by: 10)
        await mockOcx.setUsageAllFirstDay("2026-07-26")
        await coordinator.refreshOcxUsage(range: .all, surface: .all)
        await coordinator.refreshHistoryLazily(force: false)
        let updatedCodexSnap = await coordinator.currentSnapshot()
        #expect(updatedCodexSnap.codexHistory.value?.threadCount == 1)
        let codexFetchedAt = try #require(updatedCodexSnap.codexHistory.fetchedAt)

        clock.advance(by: 1_000)
        await coordinator.refreshOcxAccounts(deepProbe: false)
        let reloadedCoordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: mockOcx,
            agyClient: mockAgy,
            codexReader: CodexHistoryReader(databasePath: dbPath, timeZone: .gmt),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cacheStore: cacheStore,
            nowProvider: { clock.now }
        )
        await reloadedCoordinator.loadCachedSnapshot()
        let reloadedSnap = await reloadedCoordinator.currentSnapshot()
        #expect(reloadedSnap.codexHistory.fetchedAt == codexFetchedAt)
        #expect(reloadedSnap.ocxAccounts.fetchedAt == clock.now)

        await mockOcx.setDelay(milliseconds: 0)
        await mockOcx.setShouldFailAccounts(true)
        let expectedBackoffs: [TimeInterval] = [10, 20, 40, 80, 160, 320, 640, 900, 900]
        for (idx, expectedDelay) in expectedBackoffs.enumerated() {
            clock.advance(by: expectedDelay + 130)
            let callsBefore = await mockOcx.accountCallCount
            await coordinator.performBackgroundPollTick()
            #expect(await mockOcx.accountCallCount == callsBefore + 1)

            let info = await coordinator.retryInfo(for: .ocxAccounts)
            #expect(info.consecutiveFailures == idx + 1)
            #expect(info.nextAllowedAttemptAt == clock.now.addingTimeInterval(expectedDelay))

            clock.advance(by: expectedDelay - 1)
            await coordinator.performBackgroundPollTick()
            #expect(await mockOcx.accountCallCount == callsBefore + 1)
        }

        let callsBeforeManual = await mockOcx.accountCallCount
        await coordinator.refreshNow()
        #expect(await mockOcx.accountCallCount == callsBeforeManual + 1)

        await mockOcx.setShouldFailAccounts(false)
        await coordinator.refreshNow()
        let resetInfo = await coordinator.retryInfo(for: .ocxAccounts)
        #expect(resetInfo.consecutiveFailures == 0)
        #expect(resetInfo.nextAllowedAttemptAt == nil)

        let sub = await coordinator.subscribe()
        #expect(await coordinator.activeSubscriberCount == 1)
        var subIter = sub.stream.makeAsyncIterator()
        _ = await subIter.next()

        await coordinator.setPowerCondition(isLowPower: true, isScreenAsleep: false)
        await coordinator.setPowerCondition(isLowPower: false, isScreenAsleep: true)
        await coordinator.setPowerCondition(isLowPower: false, isScreenAsleep: false)
        let latest = await subIter.next()
        #expect(latest?.isLowPowerOrAsleep == false)

        await coordinator.cancelSubscription(sub.id)
        #expect(await coordinator.activeSubscriberCount == 0)
        #expect(await subIter.next() == nil)
    }

    @Test("Cold init passes custom tool paths immediately and clearing custom path invalidates ToolLocator cache")
    func coldInitCustomPathsAndInvalidation() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let binA = tempDir.appendingPathComponent("customA/ocx")
        let binB = tempDir.appendingPathComponent(".local/bin/ocx")
        try createExecutable(at: binA, contents: """
        #!/bin/sh
        echo '{"accounts":[{"provider":"openai","type":"codex","id":"fromA","label":"FromA","active":true,"quota":{"weeklyPercent":10}}]}'
        """)
        try createExecutable(at: binB, contents: """
        #!/bin/sh
        echo '{"accounts":[{"provider":"openai","type":"codex","id":"fromB","label":"FromB","active":true,"quota":{"weeklyPercent":20}}]}'
        """)

        let locator = ToolLocator(homeDirectory: tempDir.path, extraBinDirectories: [])
        let prefs = UserPreferences(customOcxPath: binA.path)
        let coordinator = RefreshCoordinator(
            preferences: prefs,
            toolLocator: locator,
            cacheStore: SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snap.json")),
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("m1.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("m2.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("m3.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("m4.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("m5.db").path
            )
        )

        await coordinator.refreshOcxAccounts(deepProbe: false)
        let snapA = await coordinator.currentSnapshot()
        #expect(snapA.ocxAccounts.value?.first?.id == "ocx:openai:fromA")

        await coordinator.updatePreferences(UserPreferences(customOcxPath: nil))
        await coordinator.refreshOcxAccounts(deepProbe: false)
        let snapB = await coordinator.currentSnapshot()
        #expect(snapB.ocxAccounts.value?.first?.id == "ocx:openai:fromB")
    }

    @Test("Coordinator initialCache avoids empty replay and refreshSource retries only targeted source")
    func coordinatorInitialCacheAndTargetedRetry() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cacheStore = SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snapshot.json"))

        let claudeFile = tempDir.appendingPathComponent("claude.json")
        let claudeJSON = """
        {
          "version": 3,
          "lastComputedDate": "2026-12-01",
          "modelUsage": {
            "claude-opus-5-5": { "inputTokens": 100, "outputTokens": 50, "cacheReadInputTokens": 200, "cacheCreationInputTokens": 0 }
          },
          "totalSessions": 1,
          "totalMessages": 2
        }
        """
        try claudeJSON.write(to: claudeFile, atomically: true, encoding: .utf8)

        let seededCache = AppSnapshotCache(
            savedAt: Date(timeIntervalSince1970: 1_800_000_000),
            ocxAccounts: SourceFetchState(value: [
                QuotaAccount(
                    id: "ocx:openai:1",
                    source: .ocx,
                    provider: .openai,
                    accountKind: .codexPool,
                    displayName: "CachedDemoPool",
                    isActive: true,
                    primaryWindows: []
                )
            ], fetchedAt: Date(timeIntervalSince1970: 1_800_000_000)),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(),
            claudeHistory: SourceFetchState(lastError: .fileMissing)
        )
        try cacheStore.save(seededCache)
        let loaded = try #require(cacheStore.load())

        let mockOcx = ProgrammableOcxClient()
        let mockAgy = MockAgyClient()
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: mockOcx,
            agyClient: mockAgy,
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("missing-codex.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: claudeFile.path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("missing-state.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("missing-track.db").path
            ),
            cacheStore: cacheStore,
            initialCache: loaded
        )

        let sub = await coordinator.subscribe()
        var iter = sub.stream.makeAsyncIterator()
        let firstYield = await iter.next()
        #expect(firstYield?.ocxAccounts.value?.first?.displayName == "CachedDemoPool")
        await coordinator.cancelSubscription(sub.id)

        let callsBefore = await mockOcx.accountCallCount
        await coordinator.refreshSource(.claudeHistory)
        let afterClaudeRetry = await coordinator.currentSnapshot()
        #expect(afterClaudeRetry.claudeHistory.value?.totalTokensIncludingCache == 350)
        #expect(afterClaudeRetry.claudeHistory.lastError == nil)
        #expect(afterClaudeRetry.codexHistory.lastError == nil)
        #expect(afterClaudeRetry.agyHistory.lastError == nil)
        #expect(await mockOcx.accountCallCount == callsBefore)
    }

    @Test("ToolLocator reports discovery methods and DiagnosticsFormatter redacts home paths and secrets")
    func toolDiscoveryMethodAndSanitizedDiagnostics() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let customOcx = tempDir.appendingPathComponent("custom/ocx")
        try createExecutable(at: customOcx)
        let staticAgy = tempDir.appendingPathComponent(".local/bin/agy")
        try createFakeMachOExecutable(at: staticAgy)

        let locator = ToolLocator(homeDirectory: tempDir.path, extraBinDirectories: [])
        let ocxManual = await locator.resolveWithInfo(.ocx, customPath: customOcx.path)
        #expect(ocxManual.resolvedPath == customOcx.path)
        #expect(ocxManual.method == .manualOverride)

        let agyStatic = await locator.resolveWithInfo(.agy)
        #expect(agyStatic.resolvedPath == staticAgy.path)
        #expect(agyStatic.method == .staticPath)

        let diag = DiagnosticsSnapshot(
            ocxTool: ToolDiscoveryInfo(tool: .ocx, resolvedPath: "/Users/secretuser/.nvm/versions/node/v23.11.1/bin/ocx", method: .nvmDefaultAlias),
            agyTool: agyStatic,
            localFiles: [
                LocalFileDiagnosticItem(
                    label: "Claude Code 统计缓存",
                    displayPath: "/Users/secretuser/.claude/stats-cache.json",
                    exists: true,
                    byteSize: 2048,
                    modifiedAt: Date(timeIntervalSince1970: 1_800_000_000)
                )
            ],
            sources: [
                SourceDiagnosticEntry(
                    label: "ocx 额度",
                    statusText: "错误：alice@example.com sk-1234567890abcdef ABCDEFGHIJKLMNOPQRSTUVWXYZ1234",
                    isError: true,
                    fetchedAt: nil,
                    lastDurationMs: 42,
                    consecutiveFailures: 2
                )
            ],
            generatedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )

        var snap = CoordinatorSnapshot()
        snap.ocxUsageToday.value = UsageReport(
            range: .today,
            surface: .all,
            generatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            summary: UsageSummary(
                requests: 100,
                measuredRequests: 80,
                unreportedRequests: 20,
                inputTokens: 1000,
                outputTokens: 200,
                cachedInputTokens: 500,
                cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0,
                totalTokens: 1200,
                coverageRatio: 0.8
            ),
            truncation: UsageTruncationFlags(historyTruncated: true),
            days: [],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )

        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        let summary = DiagnosticsFormatter.buildSanitizedSummary(
            snapshot: snap,
            diagnostics: diag,
            homeDirectory: "/Users/secretuser",
            locale: zh
        )
        #expect(!summary.contains("secretuser"))
        #expect(!summary.contains("alice@example.com"))
        #expect(!summary.contains("sk-1234567890"))
        #expect(!summary.contains("ABCDEFGHIJKLMNOPQRSTUVWXYZ1234"))
        #expect(summary.contains("~/.nvm/versions/node/v23.11.1/bin/ocx"))
        #expect(summary.contains("静态扫描（nvm default）"))
        #expect(summary.contains("覆盖 80%"))

        let enSummary = DiagnosticsFormatter.buildSanitizedSummary(
            snapshot: snap,
            diagnostics: diag,
            homeDirectory: "/Users/secretuser",
            locale: en
        )
        #expect(enSummary.contains("Static scan (nvm default)"))
        #expect(enSummary.contains("coverage 80%"))
    }

    @Test("P1-1: Diagnostic summary and text sanitizer redact embedded home paths, other absolute paths, and secrets")
    func diagnosticTextSanitizesEmbeddedPathsAndSecrets() throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let diag = DiagnosticsSnapshot(
            ocxTool: ToolDiscoveryInfo(
                tool: .ocx,
                resolvedPath: "/opt/homebrew/Cellar/node/23.11.1/bin/ocx",
                method: .staticPath
            ),
            agyTool: ToolDiscoveryInfo(
                tool: .agy,
                resolvedPath: "/Users/secretuser/.local/bin/agy",
                method: .staticPath
            ),
            localFiles: [
                LocalFileDiagnosticItem(
                    label: "自定义文件",
                    displayPath: "/private/var/folders/ab/cd/T/secret.db",
                    exists: true,
                    byteSize: 512,
                    modifiedAt: Date(timeIntervalSince1970: 1_800_000_000),
                    note: "fallback at /Users/secretuser/Library/Application Support/demo/cache.json"
                )
            ],
            sources: [
                SourceDiagnosticEntry(
                    label: "ocx 额度",
                    statusText: "错误：cannot read /Users/secretuser/sample or /var/db/private/token.json",
                    isError: true,
                    fetchedAt: nil,
                    lastDurationMs: 12,
                    consecutiveFailures: 1
                )
            ],
            generatedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )

        var snap = CoordinatorSnapshot()
        snap.ocxUsageAll.value = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            summary: UsageSummary(
                requests: 10,
                measuredRequests: 8,
                unreportedRequests: 2,
                inputTokens: 100,
                outputTokens: 50,
                cachedInputTokens: 0,
                cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0,
                totalTokens: 150,
                coverageRatio: 0.8
            ),
            truncation: UsageTruncationFlags(
                usageIncomplete: true,
                usageIncompleteReason: "cannot read /Users/secretuser/sample and /opt/homebrew/Cellar/ocx/1.0/bin/ocx for alice@example.com sk-123456 0****0000"
            ),
            days: [],
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )

        let summary = DiagnosticsFormatter.buildSanitizedSummary(
            snapshot: snap,
            diagnostics: diag,
            homeDirectory: "/Users/secretuser"
        )
        let clipboard = DiagnosticsFormatter.finalizeForClipboard(summary, homeDirectory: "/Users/secretuser")

        for text in [summary, clipboard] {
            #expect(!text.contains("/Users/"))
            #expect(!text.contains("secretuser"))
            #expect(!text.contains("homebrew"))
            #expect(!text.contains("Cellar"))
            #expect(!text.contains("/private/var/folders"))
            #expect(!text.contains("alice@example.com"))
            #expect(!text.contains("sk-123456"))
            #expect(!text.contains("0****0000"))
            #expect(text.contains("~/sample"))
            #expect(text.contains("~/.local/bin/agy"))
            #expect(text.contains(".../bin/ocx"))
            #expect(text.contains(".../T/secret.db"))
            #expect(text.contains("a***e"))
            #expect(text.contains("[已隐藏]"))
        }

        let embedded = DiagnosticsFormatter.sanitizeDiagnosticText(
            "cannot read /Users/anotheruser/sample and /custom/home/dir/file.txt",
            homeDirectory: "/custom/home"
        )
        #expect(!embedded.contains("/Users/"))
        #expect(!embedded.contains("anotheruser"))
        #expect(embedded == "cannot read ~/sample and ~/dir/file.txt")
    }

    @Test("B-2: Manual tool path validation enforces strict ocx/opencodex layout and Mach-O agy rules without executing")
    func manualToolPathValidationAndSafety() async throws {
        let root = try createTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let markerFile = root.appendingPathComponent("should-not-run.marker")
        let validOcx = root.appendingPathComponent("bin/ocx")
        let validOpenCodex = root.appendingPathComponent("bin/opencodex")
        let validAgy = root.appendingPathComponent("bin/agy")
        let realMachOAgy = root.appendingPathComponent("store/agy")
        let symlinkValidAgy = root.appendingPathComponent("symlink-valid/agy")
        let scriptAgy = root.appendingPathComponent("script/agy")
        let symlinkScriptAgy = root.appendingPathComponent("sym-script/agy")
        let wrongNameMachO = root.appendingPathComponent("store/other-macho")
        let symlinkWrongTargetNameAgy = root.appendingPathComponent("sym-wrong-name/agy")
        let npmTarget = root.appendingPathComponent("lib/node_modules/@bitkyc08/opencodex/bin/ocx.mjs")
        let npmSymlinkOcx = root.appendingPathComponent("nvm/bin/ocx")
        let aliasToOcx = root.appendingPathComponent("bin/custom-ocx-alias")
        let ocxSymlinkWrongDir = root.appendingPathComponent("bad-dir-link/ocx")
        let ocxWrongDirTarget = root.appendingPathComponent("other/bin/ocx")
        let ocxWrongPrefixTarget = root.appendingPathComponent("pkg/opencodex/bin/evil.mjs")
        let ocxSymlinkWrongPrefix = root.appendingPathComponent("bad-prefix-link/ocx")
        let ocxFakePkgTarget = root.appendingPathComponent("fake-opencodex/bin/ocx.mjs")
        let ocxSymlinkFakePkg = root.appendingPathComponent("bad-pkg-link/ocx")
        let wrongBinary = root.appendingPathComponent("bin/other-tool")
        let nonExecOcx = root.appendingPathComponent("noexec/ocx")
        let dirNamedOcx = root.appendingPathComponent("dir/ocx")
        let brokenSymlinkOcx = root.appendingPathComponent("broken/ocx")

        let probeScript = """
        #!/bin/sh
        touch "\(markerFile.path)"
        exit 0
        """
        try createExecutable(at: validOcx, contents: probeScript)
        try createExecutable(at: validOpenCodex, contents: probeScript)
        try createFakeMachOExecutable(at: validAgy)
        try createFakeMachOExecutable(at: realMachOAgy, magicBytes: [0xCA, 0xFE, 0xBA, 0xBE])
        try createExecutable(at: scriptAgy, contents: probeScript)
        try createFakeMachOExecutable(at: wrongNameMachO)
        try createExecutable(at: npmTarget, contents: probeScript)
        try createExecutable(at: ocxWrongDirTarget, contents: probeScript)
        try createExecutable(at: ocxWrongPrefixTarget, contents: probeScript)
        try createExecutable(at: ocxFakePkgTarget, contents: probeScript)
        try createExecutable(at: wrongBinary, contents: probeScript)

        try FileManager.default.createDirectory(at: npmSymlinkOcx.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: npmSymlinkOcx, withDestinationURL: npmTarget)
        try FileManager.default.createSymbolicLink(at: aliasToOcx, withDestinationURL: validOcx)

        for (link, target) in [
            (symlinkValidAgy, realMachOAgy),
            (symlinkScriptAgy, scriptAgy),
            (symlinkWrongTargetNameAgy, wrongNameMachO),
            (ocxSymlinkWrongDir, ocxWrongDirTarget),
            (ocxSymlinkWrongPrefix, ocxWrongPrefixTarget),
            (ocxSymlinkFakePkg, ocxFakePkgTarget)
        ] {
            try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        }

        try FileManager.default.createDirectory(at: nonExecOcx.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: nonExecOcx, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: nonExecOcx.path)

        try FileManager.default.createDirectory(at: dirNamedOcx, withIntermediateDirectories: true)

        try FileManager.default.createDirectory(at: brokenSymlinkOcx.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: brokenSymlinkOcx,
            withDestinationURL: root.appendingPathComponent("does-not-exist")
        )

        #expect(ToolLocator.validateManualPath(nil, for: .ocx) == .empty)
        #expect(ToolLocator.validateManualPath("   ", for: .agy) == .empty)
        #expect(ToolLocator.validateManualPath(validOcx.path, for: .ocx) == .valid(normalizedPath: validOcx.path))
        #expect(ToolLocator.validateManualPath(validOpenCodex.path, for: .ocx) == .valid(normalizedPath: validOpenCodex.path))
        #expect(ToolLocator.validateManualPath(npmSymlinkOcx.path, for: .ocx) == .valid(normalizedPath: npmSymlinkOcx.path))
        #expect(ToolLocator.validateManualPath(validAgy.path, for: .agy) == .valid(normalizedPath: validAgy.path))
        #expect(ToolLocator.validateManualPath(symlinkValidAgy.path, for: .agy) == .valid(normalizedPath: symlinkValidAgy.path))

        #expect(ToolLocator.validateManualPath(aliasToOcx.path, for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(ocxSymlinkWrongDir.path, for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(ocxSymlinkWrongPrefix.path, for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(ocxSymlinkFakePkg.path, for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(scriptAgy.path, for: .agy) == .invalid(error: ManagedTool.agy.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(symlinkScriptAgy.path, for: .agy) == .invalid(error: ManagedTool.agy.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(symlinkWrongTargetNameAgy.path, for: .agy) == .invalid(error: ManagedTool.agy.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(wrongNameMachO.path, for: .agy) == .invalid(error: ManagedTool.agy.localizedMismatchMessage))

        #expect(ToolLocator.validateManualPath(validAgy.path, for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(validOcx.path, for: .agy) == .invalid(error: ManagedTool.agy.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(wrongBinary.path, for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(wrongBinary.path, for: .agy) == .invalid(error: ManagedTool.agy.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(nonExecOcx.path, for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(dirNamedOcx.path, for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath(brokenSymlinkOcx.path, for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath("ocx", for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(ToolLocator.validateManualPath("./ocx", for: .ocx) == .invalid(error: ManagedTool.ocx.localizedMismatchMessage))
        #expect(CoreL10n.string(ManagedTool.ocx.localizedMismatchMessage, locale: Locale(identifier: "zh-Hans")) == "不是 OpenCodex")
        #expect(CoreL10n.string(ManagedTool.ocx.localizedMismatchMessage, locale: Locale(identifier: "en")) == "Not OpenCodex")

        #expect(!FileManager.default.fileExists(atPath: markerFile.path))

        let home = root.appendingPathComponent("home")
        let autoOcx = home.appendingPathComponent(".local/bin/ocx")
        try createExecutable(at: autoOcx, contents: "#!/bin/sh\necho '{\"accounts\":[]}'\n")
        let locator = ToolLocator(homeDirectory: home.path, extraBinDirectories: [], shellFallbackRunner: { _ in nil })
        let resolvedInfo = await locator.resolveWithInfo(.ocx, customPath: wrongBinary.path)
        #expect(resolvedInfo.resolvedPath == autoOcx.path)
        #expect(resolvedInfo.method == .staticPath)

        let isolatedLocator = ToolLocator(
            homeDirectory: root.appendingPathComponent("empty-home").path,
            extraBinDirectories: [],
            shellFallbackRunner: { _ in nil }
        )
        let runner = CommandRunner(locator: isolatedLocator, customOcxPath: wrongBinary.path)
        do {
            _ = try await runner.run(.ocxAccountList(refresh: false))
            Issue.record("Expected binaryNotFound when custom path is invalid")
        } catch let err as SourceError {
            #expect(err == .binaryNotFound(tool: "ocx"))
        }
        #expect(!FileManager.default.fileExists(atPath: markerFile.path))
    }

    @Test("P2-3: Closing detail window discards in-flight surface queries without repopulating ocxUsageBySurface")
    func closingDetailWindowDiscardsInFlightSurfaceQuery() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cacheStore = SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snap.json"))

        let mockOcx = ProgrammableOcxClient()
        let enteredCodexSurface = AsyncStream<Void>.makeStream()
        await mockOcx.setUsageFetchStartHook { range, surface in
            if range == .all && surface == .codex {
                enteredCodexSurface.continuation.yield()
            }
        }
        await mockOcx.setDelay(milliseconds: 120)

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: mockOcx,
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("m1.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("m2.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("m3.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("m4.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("m5.db").path
            ),
            cacheStore: cacheStore
        )

        await coordinator.refreshOcxUsage(range: .all, surface: .all)
        let detailGen = await coordinator.openDetailSession()
        let codexTask = Task {
            await coordinator.onUsageRangeSelected(.all, surface: .codex, expectedDetailGeneration: detailGen)
        }
        var iter = enteredCodexSurface.stream.makeAsyncIterator()
        _ = await iter.next()

        await coordinator.clearDetailSurfaceCaches()
        await codexTask.value

        let snapAfterClose = await coordinator.currentSnapshot()
        #expect(snapAfterClose.ocxUsageBySurface.isEmpty)
        #expect(snapAfterClose.ocxUsageAll.value != nil)
    }

    @Test("P2-7 & P2-8: Tool discovery snapshot works without DB scan and diagnostics marks stale cache as 已过期")
    func diagnosticsReportsStaleCacheState() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let binOcx = tempDir.appendingPathComponent(".local/bin/ocx")
        let binAgy = tempDir.appendingPathComponent(".local/bin/agy")
        try createExecutable(at: binOcx)
        try createFakeMachOExecutable(at: binAgy)

        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let mockOcx = ProgrammableOcxClient()
        let mockAgy = MockAgyClient()
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            toolLocator: ToolLocator(homeDirectory: tempDir.path, extraBinDirectories: [], shellFallbackRunner: { _ in nil }),
            cacheStore: SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snap.json")),
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("m1.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("m2.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("m3.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("m4.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("m5.db").path
            )
        )
        _ = mockOcx
        _ = mockAgy

        let discovery = await coordinator.toolDiscoverySnapshot()
        #expect(discovery[.ocx]?.resolvedPath == binOcx.path)
        #expect(discovery[.agy]?.resolvedPath == binAgy.path)

        let diagRunner = CommandRunner(
            locator: ToolLocator(homeDirectory: tempDir.path, extraBinDirectories: [], shellFallbackRunner: { _ in nil })
        )
        let diagCoordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            commandRunner: diagRunner,
            ocxClient: ProgrammableOcxClient(),
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("m1.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("m2.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("m3.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("m4.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("m5.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snap2.json")),
            nowProvider: { clock.now }
        )

        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        await diagCoordinator.refreshOcxAccounts(deepProbe: false)
        let freshDiag = await diagCoordinator.diagnosticsSnapshot()
        let freshOcx = try #require(freshDiag.sources.first { $0.labelKind == .ocxQuota })
        #expect(freshOcx.localizedStatusText(now: clock.now, locale: zh) == "正常")
        #expect(freshOcx.localizedStatusText(now: clock.now, locale: en) == "Normal")
        #expect(freshOcx.isStale == false)
        #expect(freshOcx.isError == false)

        clock.advance(by: 600)
        let staleDiag = await diagCoordinator.diagnosticsSnapshot()
        let staleOcx = try #require(staleDiag.sources.first { $0.labelKind == .ocxQuota })
        #expect(staleOcx.localizedStatusText(now: clock.now, locale: zh) == "已过期 · 10 分钟前")
        #expect(staleOcx.localizedStatusText(now: clock.now, locale: en) == "Expired · 10m ago")
        #expect(staleOcx.isStale == true)
        #expect(staleOcx.isError == false)
        #expect(staleOcx.fetchedAt != nil)
        #expect(staleOcx.lastDurationMs != nil)
    }

    @Test("P2-3 & P2-10: SnapshotCacheStore preserves quotas and ocx usage across v2, v3, and v4 upgrades while dropping stale agy token cache")
    func snapshotCacheUpgradesFromV2V3V4() throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let v2URL = tempDir.appendingPathComponent("v2.json")
        let v2JSON = """
        {
          "schemaVersion": 2,
          "savedAt": "2026-12-06T00:00:00Z",
          "ocxAccounts": {
            "value": [{
              "id": "ocx:openai:1",
              "source": "ocx",
              "provider": "openai",
              "accountKind": "codexPool",
              "displayName": "V2DemoPool",
              "isActive": true,
              "isPaused": false,
              "needsReauth": false,
              "health": { "healthy": {} },
              "quotaUnavailable": false,
              "primaryWindows": [],
              "secondaryWindows": []
            }],
            "fetchedAt": "2026-12-06T00:00:00Z",
            "isRefreshing": false,
            "staleAfterSeconds": 240
          },
          "agyAccounts": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsageToday": { "isRefreshing": false, "staleAfterSeconds": 300 },
          "ocxUsage7d": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsage30d": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsageAll": { "isRefreshing": false, "staleAfterSeconds": 1200 },
          "codexHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "claudeHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "agyHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "cursorHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "historyFileStamps": {}
        }
        """
        try v2JSON.write(to: v2URL, atomically: true, encoding: .utf8)
        let loadedV2 = try #require(SnapshotCacheStore(fileURL: v2URL).load())
        #expect(loadedV2.schemaVersion == AppSnapshotCache.currentSchemaVersion)
        #expect(loadedV2.ocxAccounts.value?.first?.displayName == "V2DemoPool")
        #expect(loadedV2.agyTokenHistory.value == nil)
        #expect(loadedV2.agyTokenFileCache.isEmpty)

        let v3URL = tempDir.appendingPathComponent("v3.json")
        let v3JSON = """
        {
          "schemaVersion": 3,
          "savedAt": "2026-12-06T00:00:00Z",
          "ocxAccounts": {
            "value": [{
              "id": "ocx:openai:1",
              "source": "ocx",
              "provider": "openai",
              "accountKind": "codexPool",
              "displayName": "V3DemoPool",
              "isActive": true,
              "isPaused": false,
              "needsReauth": false,
              "health": { "healthy": {} },
              "quotaUnavailable": false,
              "primaryWindows": [],
              "secondaryWindows": []
            }],
            "fetchedAt": "2026-12-06T00:00:00Z",
            "isRefreshing": false,
            "staleAfterSeconds": 240
          },
          "agyAccounts": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsageToday": { "isRefreshing": false, "staleAfterSeconds": 300 },
          "ocxUsage7d": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsage30d": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsageAll": { "isRefreshing": false, "staleAfterSeconds": 1200 },
          "codexHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "claudeHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "agyHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "agyTokenHistory": {
            "value": {
              "totals": { "steps": 999, "nonCachedInputTokens": 1, "outputTokens": 1, "cacheReadTokens": 0, "thinkingTokens": 0 },
              "scannedDatabaseCount": 1,
              "failedDatabaseCount": 0,
              "models": [],
              "dailyByDate": []
            },
            "fetchedAt": "2026-12-06T00:00:00Z",
            "isRefreshing": false,
            "staleAfterSeconds": 600
          },
          "cursorHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "historyFileStamps": {},
          "agyTokenFileCache": {
            "/Users/old/secret.db": {
              "fingerprint": { "path": "/Users/old/secret.db", "fileSize": 100, "mtimeSec": 1, "mtimeNsec": 0 },
              "dailyBuckets": []
            }
          }
        }
        """
        try v3JSON.write(to: v3URL, atomically: true, encoding: .utf8)
        let loadedV3 = try #require(SnapshotCacheStore(fileURL: v3URL).load())
        #expect(loadedV3.ocxAccounts.value?.first?.displayName == "V3DemoPool")
        #expect(loadedV3.agyTokenHistory.value == nil)
        #expect(loadedV3.agyTokenFileCache.isEmpty)

        let v4URL = tempDir.appendingPathComponent("v4.json")
        let v4UsageJSON = """
        {
          "range": "today",
          "surface": "all",
          "generatedAt": "2026-12-06T00:00:00Z",
          "summary": {
            "requests": 2,
            "measuredRequests": 2,
            "unreportedRequests": 0,
            "inputTokens": 200,
            "outputTokens": 20,
            "cachedInputTokens": 0,
            "cacheCreationInputTokens": 0,
            "reasoningOutputTokens": 0,
            "totalTokens": 220,
            "coverageRatio": 1.0
          },
          "truncation": {
            "historyTruncated": false,
            "entriesTruncated": false,
            "entriesDropped": 0,
            "usageIncomplete": false
          },
          "days": [],
          "models": [],
          "providers": [],
          "apps": [
            { "client": "[已隐藏]", "requests": 1, "measuredRequests": 1, "totalTokens": 110, "shareRatio": 0.5 },
            { "client": "[已隐藏]", "requests": 1, "measuredRequests": 1, "totalTokens": 110, "shareRatio": 0.5 }
          ],
          "accounts": [
            { "accountLogLabel": "a***e", "isAmbiguous": false, "requests": 1, "measuredAttempts": 1, "totalTokens": 110, "usageCoverageRatio": 1.0 },
            { "accountLogLabel": "a***e", "isAmbiguous": false, "requests": 1, "measuredAttempts": 1, "totalTokens": 110, "usageCoverageRatio": 1.0 }
          ]
        }
        """
        let v4JSON = v3JSON
            .replacingOccurrences(of: "\"schemaVersion\": 3", with: "\"schemaVersion\": 4")
            .replacingOccurrences(
                of: "\"ocxUsageToday\": { \"isRefreshing\": false, \"staleAfterSeconds\": 300 }",
                with: "\"ocxUsageToday\": { \"value\": \(v4UsageJSON), \"fetchedAt\": \"2026-12-06T00:00:00Z\", \"isRefreshing\": false, \"staleAfterSeconds\": 300 }"
            )
        try v4JSON.write(to: v4URL, atomically: true, encoding: .utf8)
        let loadedV4 = try #require(SnapshotCacheStore(fileURL: v4URL).load())
        #expect(loadedV4.ocxAccounts.value?.first?.displayName == "V3DemoPool")
        #expect(loadedV4.agyTokenHistory.value == nil)
        #expect(loadedV4.agyTokenFileCache.isEmpty)
        let migratedApps = try #require(loadedV4.ocxUsageToday.value?.apps)
        let migratedAccounts = try #require(loadedV4.ocxUsageToday.value?.accounts)
        #expect(Set(migratedApps.map(\.id)).count == 2)
        #expect(Set(migratedAccounts.map(\.id)).count == 2)
        #expect(migratedApps[0].id.hasPrefix("id-"))
        #expect(migratedAccounts[0].id.hasPrefix("id-"))
    }

    @Test("P2-8 & P2-9: Unreadable directory or failing DB retains prior cache and marks partialRead without advancing fetchedAt")
    func agyTokenPartialReadRetainsCacheAndPreservesError() async throws {
        let tempDir = try createCanonicalTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dirA = tempDir.appendingPathComponent("dirA")
        let dirB = tempDir.appendingPathComponent("dirB")
        try FileManager.default.createDirectory(at: dirA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirB, withIntermediateDirectories: true)

        try createMinimalAgyTokenDB(at: dirA.appendingPathComponent("conv-a.db").path, nonCachedInput: 100, output: 10)
        try createMinimalAgyTokenDB(at: dirB.appendingPathComponent("conv-b.db").path, nonCachedInput: 200, output: 20)

        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let cacheStore = SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snap.json"))
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: MockOcxClient(),
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("m1.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("m2.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("m3.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [dirA.path, dirB.path], timeZone: TimeZone(identifier: "UTC")!),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("m4.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("m5.db").path
            ),
            cacheStore: cacheStore,
            nowProvider: { clock.now }
        )

        await coordinator.refreshAgyTokenHistory(force: true)
        let firstSnap = await coordinator.currentSnapshot()
        #expect(firstSnap.agyTokenHistory.value?.totals.nonCachedInputTokens == 300)
        #expect(firstSnap.agyTokenHistory.lastError == nil)
        let firstSuccessAt = try #require(firstSnap.agyTokenHistory.fetchedAt)

        clock.advance(by: 120)
        chmod(dirA.path, 0o000)
        defer { chmod(dirA.path, 0o755) }

        await coordinator.refreshAgyTokenHistory(force: true)
        let partialDirSnap = await coordinator.currentSnapshot()
        #expect(partialDirSnap.agyTokenHistory.value?.totals.nonCachedInputTokens == 300)
        #expect(partialDirSnap.agyTokenHistory.value?.failedDirectoryCount == 1)
        #expect(partialDirSnap.agyTokenHistory.value?.reusedOnErrorDatabaseCount == 1)
        #expect(partialDirSnap.agyTokenHistory.fetchedAt == firstSuccessAt)
        #expect(partialDirSnap.agyTokenHistory.lastError == .partialRead(failedDatabases: 0, failedDirectories: 1, summary: "partial DB read failed"))

        let diag = await coordinator.diagnosticsSnapshot()
        let agyDiag = try #require(diag.sources.first { $0.labelKind == .agyTokenScan })
        #expect(agyDiag.isError == true)
        #expect(agyDiag.localizedStatusText(locale: Locale(identifier: "zh-Hans")).hasPrefix("部分读取"))
        #expect(agyDiag.localizedStatusText(locale: Locale(identifier: "en")).hasPrefix("Partial read:"))

        chmod(dirA.path, 0o755)
        let dbBPath = dirB.appendingPathComponent("conv-b.db").path
        try Data("not-a-sqlite-db".utf8).write(to: URL(fileURLWithPath: dbBPath), options: .atomic)

        clock.advance(by: 120)
        await coordinator.refreshAgyTokenHistory(force: true)
        let partialDBSnap = await coordinator.currentSnapshot()
        #expect(partialDBSnap.agyTokenHistory.value?.totals.nonCachedInputTokens == 300)
        #expect(partialDBSnap.agyTokenHistory.value?.failedDatabaseCount == 1)
        #expect(partialDBSnap.agyTokenHistory.value?.reusedOnErrorDatabaseCount == 1)
        #expect(partialDBSnap.agyTokenHistory.fetchedAt == firstSuccessAt)
        #expect(partialDBSnap.agyTokenHistory.lastError == .partialRead(failedDatabases: 1, failedDirectories: 0, summary: "partial DB read failed"))
        #expect(partialDBSnap.agyTokenHistory.lastError?.shortDescription(locale: Locale(identifier: "zh-Hans")) == "部分库读取失败 1 个")
        #expect(partialDBSnap.agyTokenHistory.lastError?.shortDescription(locale: Locale(identifier: "en")) == "Failed 1 DB")

        let dirC = tempDir.appendingPathComponent("dirC")
        try FileManager.default.createDirectory(at: dirC, withIntermediateDirectories: true)
        let dbCPath = dirC.appendingPathComponent("conv-c.db").path
        try createMinimalAgyTokenDB(at: dbCPath, nonCachedInput: 400, output: 40)

        let dirCClock = MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let dirCCoordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: MockOcxClient(),
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("m1c.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("m2c.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("m3c.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [dirC.path], timeZone: TimeZone(identifier: "UTC")!),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("m4c.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("m5c.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snap-c.json")),
            nowProvider: { dirCClock.now }
        )
        await dirCCoordinator.refreshAgyTokenHistory(force: true)
        let cInitial = await dirCCoordinator.currentSnapshot()
        #expect(cInitial.agyTokenHistory.value?.totals.nonCachedInputTokens == 400)

        chmod(dirC.path, 0o400)
        defer { chmod(dirC.path, 0o755) }
        dirCClock.advance(by: 120)
        await dirCCoordinator.refreshAgyTokenHistory(force: true)
        let cUnobservable = await dirCCoordinator.currentSnapshot()
        #expect(cUnobservable.agyTokenHistory.value?.totals.nonCachedInputTokens == 400)
        #expect(cUnobservable.agyTokenHistory.value?.failedDatabaseCount == 1)
        #expect(cUnobservable.agyTokenHistory.value?.reusedOnErrorDatabaseCount == 1)
        #expect(cUnobservable.agyTokenHistory.lastError?.isPartialRead == true)

        chmod(dirC.path, 0o755)
        try FileManager.default.removeItem(atPath: dbCPath)
        dirCClock.advance(by: 120)
        await dirCCoordinator.refreshAgyTokenHistory(force: true)
        let cDeleted = await dirCCoordinator.currentSnapshot()
        #expect(cDeleted.agyTokenHistory.value?.totals.nonCachedInputTokens == 0)
        #expect(cDeleted.agyTokenHistory.value?.failedDatabaseCount == 0)
        #expect(cDeleted.agyTokenHistory.lastError == nil)
    }

    @Test("P2-4: CoordinatorSnapshot invalidates agyTokenHistory when cached timezone mismatches current timezone")
    func snapshotInvalidatesMismatchedTimeZone() {
        let london = TimeZone(identifier: "Europe/London")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!

        let summary = AgyTokenHistorySummary(
            totals: AgyTokenTotals(steps: 1, nonCachedInputTokens: 100, outputTokens: 10, cacheReadTokens: 0, thinkingTokens: 0),
            span: DateSpan(start: "2026-12-06", end: "2026-12-06"),
            scannedDatabaseCount: 1,
            failedDatabaseCount: 0,
            models: [],
            dailyByDate: []
        )
        let cache = AppSnapshotCache(
            savedAt: Date(timeIntervalSince1970: 1_800_000_000),
            ocxAccounts: SourceFetchState(),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(),
            agyTokenHistory: SourceFetchState(value: summary, fetchedAt: Date(timeIntervalSince1970: 1_800_000_000)),
            agyTokenFileCache: [:],
            agyTokenReaderVersion: AgyTokenHistoryReader.currentReaderVersion,
            agyTokenTimeZoneIdentifier: london.identifier
        )

        let sameTZSnap = CoordinatorSnapshot.makeSnapshot(from: cache, preferences: UserPreferences(), currentTimeZone: london)
        #expect(sameTZSnap.agyTokenHistory.value == summary)

        let changedTZSnap = CoordinatorSnapshot.makeSnapshot(from: cache, preferences: UserPreferences(), currentTimeZone: tokyo)
        #expect(changedTZSnap.agyTokenHistory.value == nil)
    }

    @Test("New P2 #2 & B-3: Reopening detail session clears superseded isRefreshing, and normal selection scopes by generation")
    @MainActor
    func detailSessionReopenAndNormalSelectionGeneration() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mockOcx = ProgrammableOcxClient()
        let enteredCodex = AsyncStream<Void>.makeStream()
        let releaseGate = AsyncGate()
        await mockOcx.setUsageFetchStartHook { range, surface in
            if range == .all && surface == .codex {
                enteredCodex.continuation.yield()
                await releaseGate.wait()
            }
        }

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: mockOcx,
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("m1.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("m2.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("m3.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("m4.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("m5.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snap-reopen.json"))
        )

        let gen1 = await coordinator.openDetailSession()
        let q1 = Task {
            await coordinator.onUsageRangeSelected(.all, surface: .codex, expectedDetailGeneration: gen1)
        }
        var codexIter = enteredCodex.stream.makeAsyncIterator()
        _ = await codexIter.next()

        _ = await coordinator.openDetailSession()
        await releaseGate.open()
        await q1.value

        let snapAfterSuperseded = await coordinator.currentSnapshot()
        let codexState = snapAfterSuperseded.usageState(for: .all, surface: .codex)
        #expect(codexState.value == nil)
        #expect(codexState.isRefreshing == false)

        await releaseGate.reset()
        let enteredCodex2 = AsyncStream<Void>.makeStream()
        await mockOcx.setUsageFetchStartHook { range, surface in
            if range == .sevenDays && surface == .codex {
                enteredCodex2.continuation.yield()
                await releaseGate.wait()
            }
        }

        let detailState = DetailDiagnosticsCoordinator(coordinator: coordinator)
        let openTask = detailState.onDetailWindowOpened()
        await openTask?.value

        let selectTask = detailState.selectDetailOcxQuery(range: .sevenDays, surface: .codex)
        var codexIter2 = enteredCodex2.stream.makeAsyncIterator()
        _ = await codexIter2.next()

        let bringToFrontTask = detailState.onDetailWindowOpened()
        await releaseGate.open()
        await selectTask.value
        await bringToFrontTask?.value

        let snapAfterBringToFront = await coordinator.currentSnapshot()
        let sevenDayCodex = snapAfterBringToFront.usageState(for: .sevenDays, surface: .codex)
        #expect(sevenDayCodex.value != nil)
        #expect(sevenDayCodex.isRefreshing == false)

        await releaseGate.reset()
        let entered30dCodex = AsyncStream<Void>.makeStream()
        await mockOcx.setUsageFetchStartHook { range, surface in
            if range == .thirtyDays && surface == .codex {
                entered30dCodex.continuation.yield()
                await releaseGate.wait()
            }
        }
        let normalCloseTask = detailState.selectDetailOcxQuery(range: .thirtyDays, surface: .codex)
        var codexIter3 = entered30dCodex.stream.makeAsyncIterator()
        _ = await codexIter3.next()

        let clearTask = detailState.onDetailWindowClosed()
        await clearTask.value
        await releaseGate.open()
        await normalCloseTask.value

        let snapAfterNormalClose = await coordinator.currentSnapshot()
        #expect(snapAfterNormalClose.ocxUsageBySurface.isEmpty)
    }

    @Test("New P2 #3: Earlier diagnostics task cannot overwrite newer tool discovery state or clear active diagnostics handle")
    @MainActor
    func diagnosticsForceRefreshAndRedetectRaceProtection() async throws {
        let tempDir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let oldOcx = tempDir.appendingPathComponent("old/ocx")
        let newOcx = tempDir.appendingPathComponent("new/ocx")
        let manualOcx = tempDir.appendingPathComponent("manual/ocx")
        try createExecutable(at: oldOcx)
        try createExecutable(at: newOcx)
        try createExecutable(at: manualOcx)

        let probe1Entered = AsyncStream<Void>.makeStream()
        let probe2Entered = AsyncStream<Void>.makeStream()
        let probe3Entered = AsyncStream<Void>.makeStream()
        let gate1 = AsyncGate()
        let gate2 = AsyncGate()
        let gate3 = AsyncGate()
        let probeCounter = ProbeSequenceCounter()

        let locator = ToolLocator(
            homeDirectory: tempDir.appendingPathComponent("empty-home").path,
            extraBinDirectories: []
        ) { tool in
            guard tool == .ocx else { return nil }
            let seq = await probeCounter.next()
            switch seq {
            case 1:
                probe1Entered.continuation.yield()
                await gate1.wait()
                return "__QUOTA_LOCATE_OCX__=\(oldOcx.path)\n"
            case 2:
                probe2Entered.continuation.yield()
                await gate2.wait()
                return "__QUOTA_LOCATE_OCX__=\(newOcx.path)\n"
            default:
                probe3Entered.continuation.yield()
                await gate3.wait()
                return "__QUOTA_LOCATE_OCX__=\(oldOcx.path)\n"
            }
        }

        @MainActor
        final class PrefsBox {
            var value = UserPreferences()
        }

        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            commandRunner: CommandRunner(locator: locator),
            ocxClient: ProgrammableOcxClient(),
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: tempDir.appendingPathComponent("m1.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: tempDir.appendingPathComponent("m2.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("m3.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: []),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: tempDir.appendingPathComponent("m4.vscdb").path,
                aiTrackingDbPath: tempDir.appendingPathComponent("m5.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snap-diag-race.json")),
            nowProvider: { clock.now }
        )

        let prefsBox = PrefsBox()
        let detailState = DetailDiagnosticsCoordinator(
            coordinator: coordinator,
            preferencesProvider: { prefsBox.value },
            nowProvider: { clock.now }
        )
        let openTask = detailState.onDetailWindowOpened()

        var iter1 = probe1Entered.stream.makeAsyncIterator()
        _ = await iter1.next()
        #expect(detailState.isLoadingDiagnostics == true)
        #expect(detailState.hasActiveDiagnosticsTask == true)

        clock.advance(by: 60)
        let forceTask2 = Task { @MainActor in
            await detailState.refreshDiagnostics(force: true)
        }
        var iter2 = probe2Entered.stream.makeAsyncIterator()
        _ = await iter2.next()
        #expect(detailState.isLoadingDiagnostics == true)
        #expect(detailState.hasActiveDiagnosticsTask == true)

        await gate1.open()
        await openTask?.value
        #expect(detailState.isLoadingDiagnostics == true)
        #expect(detailState.hasActiveDiagnosticsTask == true)
        #expect(detailState.diagnosticsSnapshot == nil)
        #expect(detailState.toolDiscoveryInfos[.ocx] == nil)
        #expect(detailState.lastToolDiscoveryAt == nil)

        await gate2.open()
        await forceTask2.value
        #expect(detailState.isLoadingDiagnostics == false)
        #expect(detailState.hasActiveDiagnosticsTask == false)
        #expect(detailState.diagnosticsSnapshot?.ocxTool.resolvedPath == newOcx.path)
        #expect(detailState.toolDiscoveryInfos[.ocx]?.resolvedPath == newOcx.path)
        #expect(detailState.lastToolDiscoveryAt == clock.now)

        await coordinator.updatePreferences(UserPreferences())
        await locator.invalidate(.ocx)
        let forceTask3 = Task { @MainActor in
            await detailState.refreshDiagnostics(force: true)
        }
        var iter3 = probe3Entered.stream.makeAsyncIterator()
        _ = await iter3.next()

        clock.advance(by: 120)
        prefsBox.value.customOcxPath = manualOcx.path
        let redetectTask = detailState.runToolRedetection(for: .ocx)
        await redetectTask.value
        let expectedTimestamp = detailState.lastToolDiscoveryAt
        #expect(detailState.toolDiscoveryInfos[.ocx]?.resolvedPath == manualOcx.path)
        #expect(detailState.diagnosticsSnapshot?.ocxTool.resolvedPath == manualOcx.path)

        clock.advance(by: 30)
        await gate3.open()
        await forceTask3.value
        #expect(detailState.toolDiscoveryInfos[.ocx]?.resolvedPath == manualOcx.path)
        #expect(detailState.diagnosticsSnapshot?.ocxTool.resolvedPath == manualOcx.path)
        #expect(detailState.lastToolDiscoveryAt == expectedTimestamp)
        #expect(detailState.isLoadingDiagnostics == false)
        #expect(detailState.hasActiveDiagnosticsTask == false)
    }

    @Test("F7 #1 & #3: SnapshotCacheStore redacts paths across legacy caches, and RefreshCoordinator expires rolling caches across days")
    func f7CachePathRedactionAndCrossDayRollingRefetch() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let cacheURL = dir.appendingPathComponent("snapshot.json")
        let legacyJSON = """
        {
          "schemaVersion": 6,
          "savedAt": "2026-12-05T10:00:00Z",
          "ocxAccounts": {
            "isRefreshing": false,
            "staleAfterSeconds": 240,
            "value": [
              {
                "id": "ocx:/Users/demo/private/client:1",
                "source": "ocx",
                "provider": "/Users/demo/private/client",
                "accountKind": "codexPool",
                "displayName": "Pool ~/x/y file:///Users/demo/a",
                "disambiguator": "/Users/demo/private/client",
                "isActive": true,
                "isPaused": false,
                "needsReauth": false,
                "quotaUnavailable": false,
                "health": { "degraded": { "_0": "/Users/demo/private/client" } },
                "primaryWindows": [],
                "secondaryWindows": []
              }
            ]
          },
          "agyAccounts": { "isRefreshing": false, "staleAfterSeconds": 240, "value": [] },
          "ocxUsageToday": {
            "isRefreshing": false,
            "staleAfterSeconds": 300,
            "value": {
              "range": "today",
              "surface": "all",
              "generatedAt": "2026-12-05T10:00:00Z",
              "summary": {
                "requests": 1, "measuredRequests": 1, "unreportedRequests": 0,
                "inputTokens": 100, "outputTokens": 50, "cachedInputTokens": 0,
                "cacheCreationInputTokens": 0, "reasoningOutputTokens": 0,
                "totalTokens": 150, "coverageRatio": 1.0
              },
              "truncation": { "historyTruncated": false, "entriesTruncated": false, "entriesDropped": 0, "usageIncomplete": false },
              "days": [],
              "models": [
                {
                  "provider": "file:///Users/demo/a",
                  "model": "~/x/y",
                  "requests": 1, "measuredRequests": 1,
                  "inputTokens": 100, "outputTokens": 50,
                  "cacheReadInputTokens": 0, "cacheCreationInputTokens": 0,
                  "totalTokens": 150, "isUnclassified": false
                }
              ],
              "providers": [],
              "apps": [
                { "id": "/Users/demo/private/client", "client": "/Users/demo/private/client", "requests": 1, "measuredRequests": 1, "totalTokens": 150, "shareRatio": 1.0 }
              ],
              "accounts": [
                { "id": "~/x/y", "accountLogLabel": "file:///Users/demo/a", "isAmbiguous": false, "requests": 1, "measuredAttempts": 1, "totalTokens": 150, "usageCoverageRatio": 1.0 }
              ]
            }
          }
        }
        """
        try Data(legacyJSON.utf8).write(to: cacheURL)
        let store = SnapshotCacheStore(fileURL: cacheURL)
        let loaded = try #require(store.load())
        let reencoded = JSONEncoder()
        reencoded.dateEncodingStrategy = .iso8601
        let dumpedString = String(data: try reencoded.encode(loaded), encoding: .utf8) ?? ""
        for leaked in ["/Users/demo", "~/x/y", "file:///Users"] {
            #expect(!dumpedString.contains(leaked))
        }
        let todayApp = try #require(loaded.ocxUsageToday.value?.apps.first)
        #expect(todayApp.client == TextSanitizer.pathRedactedPlaceholder)
        #expect(todayApp.id.hasPrefix("id-"))

        let day5Late = Date(timeIntervalSince1970: 1_796_515_170)
        let clock = MutableClock(now: day5Late)
        let ocxClient = RollingMockOcxClient(nowProvider: { clock.now })
        let agyClient = MockAgyClient()
        let emptyDir = dir.appendingPathComponent("empty-agy").path
        try FileManager.default.createDirectory(atPath: emptyDir, withIntermediateDirectories: true)
        let utc = TimeZone(identifier: "UTC")!
        let agyReader = AgyTokenHistoryReader(directories: [emptyDir], timeZone: utc)
        let coord = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: ocxClient,
            agyClient: agyClient,
            codexReader: CodexHistoryReader(databasePath: dir.appendingPathComponent("missing.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing2.db").path),
            agyTokenReader: agyReader,
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing3.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing4.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("coord.json")),
            nowProvider: { clock.now }
        )

        await coord.onUsageRangeSelected(.sevenDays)
        let firstCallCount = await ocxClient.usageCallCount
        #expect(firstCallCount == 1)
        let firstReport = try #require(await coord.currentSnapshot().ocxUsage7d.value)
        #expect(firstReport.generatedLocalDay == "2026-12-05")
        #expect(firstReport.generatedTimeZoneIdentifier == utc.identifier)

        clock.advance(by: 40)
        let diagBeforeRefetch = await coord.diagnosticsSnapshot()
        let sevenDayDiag = try #require(diagBeforeRefetch.sources.first { $0.labelKind == .ocxSevenDays })
        #expect(sevenDayDiag.isStale)

        await coord.onUsageRangeSelected(.sevenDays)
        let secondCallCount = await ocxClient.usageCallCount
        #expect(secondCallCount == 2)
        let secondReport = try #require(await coord.currentSnapshot().ocxUsage7d.value)
        #expect(secondReport.generatedLocalDay == "2026-12-06")

        await ocxClient.setEmitSensitivePaths(true)
        let payload = await coord.dumpLiveSnapshot()
        let payloadData = try reencoded.encode(payload)
        let payloadStr = String(data: payloadData, encoding: .utf8) ?? ""
        for leaked in ["/Users/demo", "~/x/y", "file:///Users"] {
            #expect(!payloadStr.contains(leaked))
        }
    }

    @Test("F8: SnapshotCacheStore invalidates v7 ocx usage and re-prices current schema without losing mixed day supplementation")
    func f8CacheMigrationAndRepricingIdempotency() throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let mixedJSON = """
        {
          "range": "7d",
          "surface": "all",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000 },
          "days": [
            {
              "date": "2026-12-01",
              "requests": 1,
              "totalTokens": 1000000,
              "models": [
                { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 2.0 }
              ]
            },
            {
              "date": "2026-12-02",
              "requests": 1,
              "totalTokens": 1000000,
              "models": [
                { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }
              ]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000 }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000 }
          ]
        }
        """
        let report = try OcxUsageMapper.map(jsonData: Data(mixedJSON.utf8), expectedRange: .sevenDays)

        let cacheURL = dir.appendingPathComponent("snapshot.json")
        let cacheStore = SnapshotCacheStore(fileURL: cacheURL)
        let v7Snapshot = AppSnapshotCache(
            schemaVersion: 7,
            savedAt: Date(),
            ocxAccounts: SourceFetchState(value: [
                QuotaAccount(
                    id: "ocx:openai:1",
                    source: .ocx,
                    provider: .openai,
                    accountKind: .codexPool,
                    displayName: "KeepMe",
                    isActive: true,
                    health: .healthy,
                    primaryWindows: []
                )
            ], fetchedAt: Date()),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(value: report, fetchedAt: Date()),
            ocxUsage7d: SourceFetchState(value: report, fetchedAt: Date()),
            ocxUsage30d: SourceFetchState(value: report, fetchedAt: Date()),
            ocxUsageAll: SourceFetchState(value: report, fetchedAt: Date())
        )
        try cacheStore.save(v7Snapshot)
        let migratedV7 = try #require(cacheStore.load())
        #expect(migratedV7.schemaVersion == AppSnapshotCache.currentSchemaVersion)
        #expect(migratedV7.ocxAccounts.value?.first?.displayName == "KeepMe")
        #expect(migratedV7.ocxUsageToday.value == nil)
        #expect(migratedV7.ocxUsage7d.value == nil)
        #expect(migratedV7.ocxUsage30d.value == nil)
        #expect(migratedV7.ocxUsageAll.value == nil)

        let v8StalePrice = AppSnapshotCache(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            savedAt: Date(),
            ocxAccounts: SourceFetchState(),
            agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(value: report, fetchedAt: Date()),
            agyTokenPriceCatalogVersion: "outdated-version"
        )
        try cacheStore.save(v8StalePrice)
        let reloadedV8 = try #require(cacheStore.load())
        #expect(reloadedV8.ocxUsageToday.value == report)
    }

    @Test("F9: zstd static discovery, lazy .all loading of Claude & Codex, missing-zstd degradation, and v8->v9 cache migration")
    func f9LazyLoadingMissingZstdAndV8Migration() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("f9-coord-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(!ManagedTool.zstd.allowsShellFallback)
        #expect(!ManagedTool.zstd.allowsManualOverride)

        let binDir = tempDir.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        let targetBin = binDir.appendingPathComponent("zstd-real")
        try "#!/bin/sh\necho ok\n".write(to: targetBin, atomically: true, encoding: .utf8)
        #expect(chmod(targetBin.path, 0o755) == 0)
        let zstdSymlink = binDir.appendingPathComponent("zstd")
        try FileManager.default.createSymbolicLink(atPath: zstdSymlink.path, withDestinationPath: targetBin.path)

        let shellShouldNotRun = ProbeSequenceCounter()
        let zstdLocator = ToolLocator(
            zstdDirectories: [binDir.path],
            shellFallbackRunner: { _ in
                _ = await shellShouldNotRun.next()
                return targetBin.path
            }
        )
        let resolvedZstd = await zstdLocator.resolveWithInfo(.zstd, customPath: "/tmp/ignored")
        #expect(resolvedZstd.resolvedPath == zstdSymlink.path)
        #expect(resolvedZstd.method == .staticPath)
        #expect(await shellShouldNotRun.next() == 1)

        let home = tempDir.appendingPathComponent("home", isDirectory: true)
        let codexDir = home.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/02/06", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        let zstFile = sessionsDir.appendingPathComponent("rollout-1.jsonl.zst")
        try Data([0x28, 0xB5, 0x2F, 0xFD, 0x00]).write(to: zstFile)

        var db: OpaquePointer?
        #expect(sqlite3_open(dbPath, &db) == SQLITE_OK)
        if let db {
            defer { sqlite3_close(db) }
            let setup = [
                "CREATE TABLE threads (id TEXT PRIMARY KEY, rollout_path TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, tokens_used INTEGER NOT NULL DEFAULT 0, model TEXT);",
                "INSERT INTO threads VALUES ('t-missing-zstd', '\(sessionsDir.appendingPathComponent("rollout-1.jsonl").path)', 1770372000, 1770372100, 54321, 'gpt-5.6-sol');"
            ]
            for sql in setup {
                #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
            }
        }

        let claudeFile = home.appendingPathComponent("claude-stats.json")
        let claudeFixture = try FixtureLoader.loadData("claude-stats-cache.json")
        try claudeFixture.write(to: claudeFile)

        let noZstdLocator = ToolLocator(zstdDirectories: [tempDir.appendingPathComponent("missing-bin").path])
        let runner = CommandRunner(locator: noZstdLocator)
        let ocxClient = ProgrammableOcxClient()
        let agyClient = MockAgyClient()
        let utc = TimeZone(identifier: "UTC")!
        let coordinator = RefreshCoordinator(
            commandRunner: runner,
            ocxClient: ocxClient,
            agyClient: agyClient,
            codexReader: CodexHistoryReader(databasePath: dbPath, homeDirectory: home.path, timeZone: utc),
            codexRolloutReader: CodexRolloutReader(databasePath: dbPath, homeDirectory: home.path, timeZone: utc, toolLocator: noZstdLocator),
            claudeReader: ClaudeHistoryReader(filePath: claudeFile.path),
            agyHistoryReader: AgyHistoryReader(databasePath: tempDir.appendingPathComponent("none-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [tempDir.appendingPathComponent("none-agy-dir").path], timeZone: utc),
            cursorReader: CursorHistoryReader(stateVscdbPath: tempDir.appendingPathComponent("none-c1.db").path, aiTrackingDbPath: tempDir.appendingPathComponent("none-c2.db").path),
            cacheStore: SnapshotCacheStore(fileURL: tempDir.appendingPathComponent("snapshot.json"))
        )

        await coordinator.onUsageRangeSelected(.all, surface: .all)
        let snap = await coordinator.currentSnapshot()
        #expect(snap.ocxUsageAll.value != nil)
        #expect(snap.claudeHistory.value?.totalTokensIncludingCache == 69_005)
        #expect(snap.codexHistory.value?.cumulativeTokensUsed == 54_321)
        #expect(snap.codexTokenHistory.value == nil)
        #expect(snap.codexTokenHistory.lastError == .binaryNotFound(tool: "zstd"))

        let overview = OverviewReport.build(
            ocx: snap.ocxUsageAll.value,
            codex: snap.codexTokenHistory.value,
            claude: snap.claudeHistory.value,
            agy: snap.agyTokenHistory.value,
            range: .all,
            sourceFilter: .all,
            timeZone: utc
        )
        #expect(!overview.participatingSources.contains(.codex))

        let cacheURL = tempDir.appendingPathComponent("v8-snapshot.json")
        let migrationStore = SnapshotCacheStore(fileURL: cacheURL)
        let claudeSummary = try ClaudeHistoryReader.decode(jsonData: claudeFixture)
        let v8Snapshot = AppSnapshotCache(
            schemaVersion: 8,
            savedAt: Date(timeIntervalSince1970: 1_796_515_200),
            ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
            agyAccounts: SourceFetchState(staleAfterSeconds: 600),
            ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
            claudeHistory: SourceFetchState(
                value: claudeSummary,
                fetchedAt: Date(timeIntervalSince1970: 1_796_515_200),
                staleAfterSeconds: 1800
            ),
            historyFileStamps: ["claudeHistory": HistoryFileStamp(path: nil, modificationDate: Date(timeIntervalSince1970: 1_796_515_200))]
        )
        try migrationStore.save(v8Snapshot)
        let migrated = try #require(migrationStore.load())
        #expect(migrated.schemaVersion == 9)
        #expect(migrated.claudeHistory.fetchedAt == nil)
        #expect(migrated.historyFileStamps["claudeHistory"] == nil)
        #expect(migrated.codexTokenHistory.value == nil)
        #expect(migrated.codexRolloutReaderVersion == CodexRolloutReader.currentReaderVersion)
    }

    @Test("F12 #5: Rolling ocx fetch stamps generatedAt + query timezone (never fetchedAt) and marks cross-day / cross-TZ completion stale")
    func f12RollingOcxFetchCrossDayAndCrossTZMarksStaleAndKeepsQueryContext() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dec6Late = Date(timeIntervalSince1970: 1_796_601_599)
        let clock = MutableClock(now: dec6Late)
        let utc = TimeZone(identifier: "UTC")!
        let tzBox = MutableTimeZoneBox(utc)
        let emptyAgyDir = dir.appendingPathComponent("empty-agy").path
        try FileManager.default.createDirectory(atPath: emptyAgyDir, withIntermediateDirectories: true)

        let clientA = ProgrammableOcxClient()
        await clientA.setCustomUsageGenerator { range, surface, _ in
            UsageReport(
                range: range,
                surface: surface,
                generatedAt: dec6Late,
                summary: UsageSummary(
                    requests: 1, measuredRequests: 1, unreportedRequests: 0,
                    inputTokens: 100, outputTokens: 50, cachedInputTokens: 0,
                    cacheCreationInputTokens: 0, reasoningOutputTokens: 0,
                    totalTokens: 150, coverageRatio: 1.0
                ),
                truncation: UsageTruncationFlags(),
                days: [], models: [], providers: [], apps: [], accounts: []
            )
        }
        await clientA.setUsageFetchStartHook { range, _ in
            if range == .sevenDays {
                clock.advance(by: 2)
            }
        }

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: clientA,
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dir.appendingPathComponent("m-codex.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("m-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("m-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [emptyAgyDir], timeZoneProvider: { tzBox.timeZone }),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("m.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("m-ai.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("cache-cross-day.json")),
            nowProvider: { clock.now }
        )

        await coordinator.onUsageRangeSelected(.sevenDays)
        let stateA = await coordinator.currentSnapshot().ocxUsage7d
        let reportA = try #require(stateA.value)
        #expect(reportA.generatedLocalDay == "2026-12-06")
        #expect(reportA.generatedTimeZoneIdentifier == utc.identifier)
        #expect(stateA.fetchedAt == Date(timeIntervalSince1970: 1_796_601_601))

        let diagA = await coordinator.diagnosticsSnapshot()
        let sevenDayDiag = try #require(diagA.sources.first { $0.labelKind == .ocxSevenDays })
        #expect(sevenDayDiag.isStale)

        let countBefore = await clientA.usageCallCount
        await clientA.setUsageFetchStartHook(nil)
        await coordinator.onUsageRangeSelected(.sevenDays)
        let countAfter = await clientA.usageCallCount
        #expect(countAfter == countBefore + 1)

        let la = TimeZone(identifier: "America/Los_Angeles")!
        let london = TimeZone(identifier: "Europe/London")!
        let sameDayMidClock = MutableClock(now: Date(timeIntervalSince1970: 1_796_580_000))
        let tzBoxB = MutableTimeZoneBox(la)
        let clientB = ProgrammableOcxClient()
        await clientB.setCustomUsageGenerator { range, surface, _ in
            UsageReport(
                range: range,
                surface: surface,
                generatedAt: sameDayMidClock.now,
                summary: UsageSummary(
                    requests: 1, measuredRequests: 1, unreportedRequests: 0,
                    inputTokens: 10, outputTokens: 5, cachedInputTokens: 0,
                    cacheCreationInputTokens: 0, reasoningOutputTokens: 0,
                    totalTokens: 15, coverageRatio: 1.0
                ),
                truncation: UsageTruncationFlags(),
                days: [], models: [], providers: [], apps: [], accounts: []
            )
        }
        await clientB.setUsageFetchStartHook { range, _ in
            if range == .today {
                tzBoxB.set(london)
            }
        }

        let coordinatorB = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: clientB,
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dir.appendingPathComponent("m2-codex.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("m2-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("m2-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [emptyAgyDir], timeZoneProvider: { tzBoxB.timeZone }),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("m2.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("m2-ai.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("cache-cross-tz.json")),
            nowProvider: { sameDayMidClock.now }
        )

        await coordinatorB.onUsageRangeSelected(.today)
        let todayReport = try #require(await coordinatorB.currentSnapshot().ocxUsageToday.value)
        #expect(todayReport.generatedTimeZoneIdentifier == la.identifier)

        let diagB = await coordinatorB.diagnosticsSnapshot()
        let todayDiag = try #require(diagB.sources.first { $0.labelKind == .ocxToday })
        #expect(todayDiag.isStale)
    }

    @Test("F15 A.5, A.4 & B.2: Independent ocxAll publishing, partial failure recovery, candidate file rescan, and incremental cutoff expansion")
    func f15IndependentCodexRolloutLifecyclePartialFailureAndIncrementalRescan() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let utc = TimeZone(identifier: "UTC")!
        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let codexDir = dir.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/07", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)

        let rolloutA = sessionsDir.appendingPathComponent("r-a.jsonl")
        let rolloutB = sessionsDir.appendingPathComponent("r-b.jsonl")
        let rolloutC = sessionsDir.appendingPathComponent("r-c.jsonl")

        let jsonLineA = [
            "{\"timestamp\":\"2026-07-24T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            "{\"timestamp\":\"2026-07-24T10:01:00Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":100,\"cached_input_tokens\":0,\"output_tokens\":20,\"reasoning_output_tokens\":0,\"total_tokens\":120},\"last_token_usage\":{\"input_tokens\":100,\"cached_input_tokens\":0,\"output_tokens\":20,\"reasoning_output_tokens\":0,\"total_tokens\":120}}}}"
        ].joined(separator: "\n")
        let jsonLineB = [
            "{\"timestamp\":\"2026-07-25T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            "{\"timestamp\":\"2026-07-25T10:01:00Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":200,\"cached_input_tokens\":0,\"output_tokens\":40,\"reasoning_output_tokens\":0,\"total_tokens\":240},\"last_token_usage\":{\"input_tokens\":200,\"cached_input_tokens\":0,\"output_tokens\":40,\"reasoning_output_tokens\":0,\"total_tokens\":240}}}}"
        ].joined(separator: "\n")
        let jsonLineC = [
            "{\"timestamp\":\"2026-07-28T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            "{\"timestamp\":\"2026-07-28T10:01:00Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":300,\"cached_input_tokens\":0,\"output_tokens\":60,\"reasoning_output_tokens\":0,\"total_tokens\":360},\"last_token_usage\":{\"input_tokens\":300,\"cached_input_tokens\":0,\"output_tokens\":60,\"reasoning_output_tokens\":0,\"total_tokens\":360}}}}"
        ].joined(separator: "\n")
        try jsonLineA.write(to: rolloutA, atomically: true, encoding: .utf8)
        try jsonLineB.write(to: rolloutB, atomically: true, encoding: .utf8)
        try jsonLineC.write(to: rolloutC, atomically: true, encoding: .utf8)

        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "SQLiteTest", code: 10)
        }
        defer { sqlite3_close(db) }
        for sql in [
            """
            CREATE TABLE threads (
                id TEXT PRIMARY KEY,
                rollout_path TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                tokens_used INTEGER NOT NULL DEFAULT 0,
                model TEXT
            );
            """,
            "INSERT INTO threads VALUES ('ta', '\(rolloutA.path)', 1784887200, 1784887260, 120, 'gpt-5.6-sol');",
            "INSERT INTO threads VALUES ('tb', '\(rolloutB.path)', 1784973600, 1784973660, 240, 'gpt-5.6-sol');",
            "INSERT INTO threads VALUES ('tc', '\(rolloutC.path)', 1785232800, 1785232860, 360, 'gpt-5.6-sol');"
        ] {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                throw NSError(domain: "SQLiteTest", code: 11)
            }
        }

        let ocxClient = ProgrammableOcxClient()
        await ocxClient.setUsageAllFirstDay("2026-07-25")

        let cacheURL = dir.appendingPathComponent("coord-f15.json")
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: ocxClient,
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            codexRolloutReader: CodexRolloutReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("no-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("no-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [dir.appendingPathComponent("no-agy-dir").path], timeZone: utc),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("no-c1.db").path,
                aiTrackingDbPath: dir.appendingPathComponent("no-c2.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: cacheURL),
            nowProvider: { clock.now }
        )

        await coordinator.refreshHistoryLazily(force: false)
        let snap1 = await coordinator.currentSnapshot()
        let cutoffJul25 = TimestampNormalizer.startOfDay(dateString: "2026-07-25", timeZone: utc)!
        #expect(snap1.ocxUsageAll.value?.days.first?.date == "2026-07-25")
        #expect(snap1.lastKnownCodexCutoff == cutoffJul25)
        #expect(snap1.codexTokenHistory.value?.threadCount == 1)
        #expect(snap1.codexTokenHistory.value?.totals.requests == 1)
        #expect(snap1.codexTokenHistory.lastError == nil)

        clock.advance(by: 400)
        try (jsonLineA + "\n").write(to: rolloutA, atomically: true, encoding: .utf8)
        #expect(chmod(rolloutA.path, 0o000) == 0)
        defer { _ = chmod(rolloutA.path, 0o644) }
        await coordinator.refreshSource(.codexTokenHistory)
        let partialSnap = await coordinator.currentSnapshot()
        #expect(partialSnap.codexTokenHistory.value?.hasPartialFailure == true)
        #expect(partialSnap.codexTokenHistory.value?.failedFileCount == 1)
        #expect(partialSnap.codexTokenHistory.fetchedAt == snap1.codexTokenHistory.fetchedAt)
        #expect(partialSnap.codexTokenHistory.lastError?.isPartialRead == true)

        #expect(chmod(rolloutA.path, 0o644) == 0)
        clock.advance(by: 70)
        await coordinator.refreshHistoryLazily(force: false)
        let recoveredSnap = await coordinator.currentSnapshot()
        #expect(recoveredSnap.codexTokenHistory.value?.hasPartialFailure == false)
        #expect(recoveredSnap.codexTokenHistory.value?.totals.requests == 1)
        #expect(recoveredSnap.codexTokenHistory.lastError == nil)
        #expect(recoveredSnap.codexTokenHistory.fetchedAt == clock.now)

        clock.advance(by: 320)
        let extraTurn = jsonLineA + "\n{\"timestamp\":\"2026-07-24T10:02:00Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":150,\"cached_input_tokens\":0,\"output_tokens\":30,\"reasoning_output_tokens\":0,\"total_tokens\":180},\"last_token_usage\":{\"input_tokens\":50,\"cached_input_tokens\":0,\"output_tokens\":10,\"reasoning_output_tokens\":0,\"total_tokens\":60}}}}"
        try extraTurn.write(to: rolloutA, atomically: true, encoding: .utf8)
        await coordinator.refreshHistoryLazily(force: false)
        let appendedSnap = await coordinator.currentSnapshot()
        #expect(appendedSnap.codexTokenHistory.value?.totals.requests == 2)

        clock.advance(by: 700)
        await ocxClient.setUsageAllFirstDay("2026-07-26")
        #expect(chmod(dbPath, 0o000) == 0)
        defer { _ = chmod(dbPath, 0o644) }
        await coordinator.refreshSource(.ocxUsage(.all, .all))
        await coordinator.refreshSource(.codexTokenHistory)
        let nonBlockedSnap = await coordinator.currentSnapshot()
        let cutoffJul26 = TimestampNormalizer.startOfDay(dateString: "2026-07-26", timeZone: utc)!
        #expect(nonBlockedSnap.ocxUsageAll.value?.days.first?.date == "2026-07-26")
        #expect(nonBlockedSnap.lastKnownCodexCutoff == cutoffJul26)
        #expect(nonBlockedSnap.codexTokenHistory.value?.totals.requests == 2)
        #expect(nonBlockedSnap.codexTokenHistory.lastError != nil)

        #expect(chmod(dbPath, 0o644) == 0)
        clock.advance(by: 700)
        await ocxClient.setUsageAllFirstDay("2026-07-29")
        await coordinator.refreshSource(.ocxUsage(.all, .all))
        let expandedSnap = await coordinator.currentSnapshot()
        let cutoffJul29 = TimestampNormalizer.startOfDay(dateString: "2026-07-29", timeZone: utc)!
        #expect(expandedSnap.ocxUsageAll.value?.days.first?.date == "2026-07-29")
        #expect(expandedSnap.lastKnownCodexCutoff == cutoffJul29)
        #expect(expandedSnap.codexTokenHistory.value?.threadCount == 3)
        #expect(expandedSnap.codexTokenHistory.value?.totals.requests == 4)
        #expect(expandedSnap.codexTokenHistory.value?.reusedCachedFileCount == 1)
        #expect(expandedSnap.codexTokenHistory.lastError == nil)

        let dump = await coordinator.dumpLiveSnapshot()
        #expect(dump.history.codexCutoffDate == cutoffJul29)
        #expect(dump.history.codexIncludedEventCount == 4)
        #expect(dump.overviewAll.codexAll.codexCutoffDate == cutoffJul29)
        #expect(dump.overviewAll.combinedAll.codexCutoffDate == cutoffJul29)
    }

    @Test("F18: Coordinator cleans stale post-cutoff cache entries without partialRead and incrementally scans on cutoff advance")
    func f18CoordinatorCleansOldUpperBoundCacheWithoutPartialReadAndRescansOnCutoffAdvance() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let utc = TimeZone(identifier: "UTC")!
        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let codexDir = dir.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/07", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)

        let rolloutA = sessionsDir.appendingPathComponent("f18-a.jsonl")
        let rolloutB = sessionsDir.appendingPathComponent("f18-b.jsonl")
        let rolloutC = sessionsDir.appendingPathComponent("f18-c.jsonl")

        try [
            "{\"timestamp\":\"2026-07-24T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            "{\"timestamp\":\"2026-07-24T10:01:00Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":100,\"cached_input_tokens\":0,\"output_tokens\":20,\"reasoning_output_tokens\":0,\"total_tokens\":120},\"last_token_usage\":{\"input_tokens\":100,\"cached_input_tokens\":0,\"output_tokens\":20,\"reasoning_output_tokens\":0,\"total_tokens\":120}}}}",
            "{\"timestamp\":\"2026-07-25T08:00:00Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":150,\"cached_input_tokens\":0,\"output_tokens\":30,\"reasoning_output_tokens\":0,\"total_tokens\":180},\"last_token_usage\":{\"input_tokens\":50,\"cached_input_tokens\":0,\"output_tokens\":10,\"reasoning_output_tokens\":0,\"total_tokens\":60}}}}"
        ].joined(separator: "\n").write(to: rolloutA, atomically: true, encoding: .utf8)

        try [
            "{\"timestamp\":\"2026-07-25T10:00:00Z\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-5.6-sol\"}}",
            "{\"timestamp\":\"2026-07-25T10:01:00Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":200,\"cached_input_tokens\":0,\"output_tokens\":40,\"reasoning_output_tokens\":0,\"total_tokens\":240},\"last_token_usage\":{\"input_tokens\":200,\"cached_input_tokens\":0,\"output_tokens\":40,\"reasoning_output_tokens\":0,\"total_tokens\":240}}}}"
        ].joined(separator: "\n").write(to: rolloutB, atomically: true, encoding: .utf8)

        let hugePayload = "{\"timestamp\":\"2026-07-26T10:00:00Z\",\"type\":\"response_item\",\"text\":\"" + String(repeating: "x", count: 2048) + "\"}"
        try hugePayload.write(to: rolloutC, atomically: true, encoding: .utf8)

        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "SQLiteTest", code: 30)
        }
        defer { sqlite3_close(db) }
        for sql in [
            """
            CREATE TABLE threads (
                id TEXT PRIMARY KEY,
                rollout_path TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                tokens_used INTEGER NOT NULL DEFAULT 0,
                model TEXT
            );
            """,
            "INSERT INTO threads VALUES ('ta', '\(rolloutA.path)', 1784887200, 1784966400, 180, 'gpt-5.6-sol');",
            "INSERT INTO threads VALUES ('tb', '\(rolloutB.path)', 1784973600, 1784973660, 240, 'gpt-5.6-sol');",
            "INSERT INTO threads VALUES ('tc', '\(rolloutC.path)', 1785060000, 1785060060, 999, 'gpt-5.6-sol');"
        ] {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                throw NSError(domain: "SQLiteTest", code: 31)
            }
        }

        let rolloutReader = CodexRolloutReader(
            databasePath: dbPath,
            homeDirectory: dir.path,
            timeZone: utc,
            maxDecompressedBytesPerFile: 1024
        )
        let cutoffJul25 = TimestampNormalizer.startOfDay(dateString: "2026-07-25", timeZone: utc)!
        let oldUpperBound = cutoffJul25.addingTimeInterval(2 * 86_400)
        let oldScan = try await rolloutReader.scan(cutoffDate: cutoffJul25, scanUpperBound: oldUpperBound)
        #expect(oldScan.summary.overLimitFileCount == 1)
        #expect(oldScan.updatedCache.count == 2)

        let ocxClient = ProgrammableOcxClient()
        await ocxClient.setUsageAllFirstDay("2026-07-25")
        let ocxAllJul25 = try await ocxClient.fetchUsage(range: .all, surface: .all, timeZone: utc)

        let partialCacheURL = dir.appendingPathComponent("f18-partial-cache.json")
        let partialStore = SnapshotCacheStore(fileURL: partialCacheURL)
        try partialStore.save(
            AppSnapshotCache(
                schemaVersion: AppSnapshotCache.currentSchemaVersion,
                savedAt: clock.now,
                ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
                agyAccounts: SourceFetchState(staleAfterSeconds: 600),
                ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
                ocxUsageAll: SourceFetchState(value: ocxAllJul25, fetchedAt: clock.now, staleAfterSeconds: 1200),
                codexTokenHistory: SourceFetchState(
                    value: oldScan.summary,
                    fetchedAt: clock.now,
                    lastError: .partialRead(failedDatabases: 1, failedDirectories: 0, summary: "Codex rollout skipped partial files (over limit 1)"),
                    staleAfterSeconds: 1800
                ),
                codexRolloutFileCache: oldScan.updatedCache,
                codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
                codexRolloutCutoffDate: cutoffJul25,
                codexRolloutTimeZoneIdentifier: utc.identifier
            )
        )

        let coordPartial = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: ocxClient,
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            codexRolloutReader: rolloutReader,
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("no-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("no-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [dir.appendingPathComponent("no-agy-dir").path], timeZone: utc),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("no-c1.db").path,
                aiTrackingDbPath: dir.appendingPathComponent("no-c2.db").path
            ),
            cacheStore: partialStore,
            nowProvider: { clock.now }
        )
        await coordPartial.loadCachedSnapshot()
        await coordPartial.refreshHistoryLazily(force: false)
        let cleanedSnap = await coordPartial.currentSnapshot()
        #expect(cleanedSnap.codexTokenHistory.lastError == nil)
        #expect(cleanedSnap.codexTokenHistory.value?.overLimitFileCount == 0)
        #expect(cleanedSnap.codexTokenHistory.value?.hasPartialFailure == false)
        #expect(cleanedSnap.codexTokenHistory.value?.scanUpperBound == cutoffJul25)
        #expect(cleanedSnap.codexTokenHistory.value?.resolvedFileCount == 1)
        #expect(cleanedSnap.codexTokenHistory.value?.reusedCachedFileCount == 1)
        #expect(cleanedSnap.codexTokenHistory.value?.totals.requests == 1)
        #expect(cleanedSnap.codexTokenHistory.value?.straddlingThreadCount == 1)
        let persistedPartial = try #require(partialStore.load())
        #expect(persistedPartial.codexRolloutFileCache.count == 1)

        let cleanNoErrSummary = CodexRolloutHistorySummary(
            cutoffDate: cutoffJul25,
            scanUpperBound: oldUpperBound,
            totals: oldScan.summary.totals,
            span: oldScan.summary.span,
            threadCount: oldScan.summary.threadCount,
            mainThreadCount: oldScan.summary.mainThreadCount,
            subagentThreadCount: oldScan.summary.subagentThreadCount,
            straddlingThreadCount: oldScan.summary.straddlingThreadCount,
            resolvedFileCount: 2,
            models: oldScan.summary.models,
            dailyByDate: oldScan.summary.dailyByDate,
            events: oldScan.summary.events,
            threads: oldScan.summary.threads
        )
        let cleanCacheURL = dir.appendingPathComponent("f18-clean-oldbound-cache.json")
        let cleanStore = SnapshotCacheStore(fileURL: cleanCacheURL)
        try cleanStore.save(
            AppSnapshotCache(
                schemaVersion: AppSnapshotCache.currentSchemaVersion,
                savedAt: clock.now,
                ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
                agyAccounts: SourceFetchState(staleAfterSeconds: 600),
                ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
                ocxUsageAll: SourceFetchState(value: ocxAllJul25, fetchedAt: clock.now, staleAfterSeconds: 1200),
                codexTokenHistory: SourceFetchState(
                    value: cleanNoErrSummary,
                    fetchedAt: clock.now,
                    staleAfterSeconds: 1800
                ),
                codexRolloutFileCache: oldScan.updatedCache,
                codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
                codexRolloutCutoffDate: cutoffJul25,
                codexRolloutTimeZoneIdentifier: utc.identifier
            )
        )

        let coordClean = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: ocxClient,
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            codexRolloutReader: rolloutReader,
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("no-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("no-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [dir.appendingPathComponent("no-agy-dir").path], timeZone: utc),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("no-c1.db").path,
                aiTrackingDbPath: dir.appendingPathComponent("no-c2.db").path
            ),
            cacheStore: cleanStore,
            nowProvider: { clock.now }
        )
        await coordClean.loadCachedSnapshot()
        await coordClean.refreshHistoryLazily(force: false)
        let afterCleanRescan = await coordClean.currentSnapshot()
        #expect(afterCleanRescan.codexTokenHistory.value?.scanUpperBound == cutoffJul25)
        #expect(afterCleanRescan.codexTokenHistory.value?.resolvedFileCount == 1)
        #expect(afterCleanRescan.codexTokenHistory.value?.reusedCachedFileCount == 1)
        #expect(afterCleanRescan.codexTokenHistory.lastError == nil)
        let persistedClean = try #require(cleanStore.load())
        #expect(persistedClean.codexRolloutFileCache.count == 1)

        await ocxClient.setUsageAllFirstDay("2026-07-26")
        await coordClean.refreshSource(.ocxUsage(.all, .all))
        let cutoffJul26 = TimestampNormalizer.startOfDay(dateString: "2026-07-26", timeZone: utc)!
        let advancedSnap = await coordClean.currentSnapshot()
        #expect(advancedSnap.lastKnownCodexCutoff == cutoffJul26)
        #expect(advancedSnap.codexTokenHistory.value?.scanUpperBound == cutoffJul26)
        #expect(advancedSnap.codexTokenHistory.value?.reusedCachedFileCount == 1)
        #expect(advancedSnap.codexTokenHistory.value?.resolvedFileCount == 2)
        #expect(advancedSnap.codexTokenHistory.value?.totals.requests == 3)
        #expect(advancedSnap.codexTokenHistory.value?.overLimitFileCount == 0)
        #expect(advancedSnap.codexTokenHistory.lastError == nil)
    }

    @Test("F15 B.2 & B.11: CommandRunner closes non-CLOEXEC inherited descriptors via POSIX_SPAWN_CLOEXEC_DEFAULT and leaks no pipe FDs on launch failure")
    func f15CommandRunnerCloexecDefaultAndNoFDLeak() async throws {
        var guardPipe: [Int32] = [-1, -1]
        #expect(Darwin.pipe(&guardPipe) == 0)
        defer {
            if guardPipe[0] >= 0 { Darwin.close(guardPipe[0]) }
            if guardPipe[1] >= 0 { Darwin.close(guardPipe[1]) }
        }
        #expect(Darwin.fcntl(guardPipe[1], F_SETFD, 0) == 0)

        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let probeScript = dir.appendingPathComponent("fd-probe.sh")
        try """
        #!/bin/sh
        if printf leaked >&"$1" 2>/dev/null; then
          echo LEAKED
          exit 1
        fi
        echo CLOSED
        """.write(to: probeScript, atomically: true, encoding: .utf8)
        #expect(chmod(probeScript.path, 0o755) == 0)

        let result = try await ProcessExecutor.run(
            executablePath: probeScript.path,
            arguments: [String(guardPipe[1])],
            environment: ["PATH": "/bin:/usr/bin"],
            timeoutSeconds: 5
        )
        #expect(result.exitCode == 0)
        let stdoutText = String(decoding: result.stdout, as: UTF8.self)
        #expect(stdoutText.trimmingCharacters(in: .whitespacesAndNewlines) == "CLOSED")

        func openFDCount() -> Int {
            (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? -1
        }
        let beforeFDs = openFDCount()
        for _ in 0..<8 {
            do {
                _ = try await ProcessExecutor.run(
                    executablePath: dir.appendingPathComponent("does-not-exist").path,
                    arguments: [],
                    environment: [:],
                    timeoutSeconds: 2
                )
                Issue.record("Expected launchFailed")
            } catch {}
        }
        let afterFDs = openFDCount()
        #expect(afterFDs <= beforeFDs + 2)
    }

    @Test("F15 A.3, A.5 & B.7: Missing zstd preserves cached .zst events without blocking ocxAll, and fallback/unbounded cutoffs work in RefreshCoordinator")
    func f15CoordinatorMissingZstdPreservesCacheFallbackAndUnboundedCutoff() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let utc = TimeZone(identifier: "UTC")!
        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let codexDir = dir.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexDir.appendingPathComponent("sessions/2026/07", isDirectory: true)
        let binDir = dir.appendingPathComponent("fake-zstd-bin", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)

        let fakeZstd = binDir.appendingPathComponent("zstd")
        try "#!/bin/sh\nexec /bin/cat\n".write(to: fakeZstd, atomically: true, encoding: .utf8)
        #expect(chmod(fakeZstd.path, 0o755) == 0)

        let zst1 = sessionsDir.appendingPathComponent("c1.jsonl.zst")
        try """
        {"timestamp":"2026-07-24T10:00:00Z","type":"turn_context","payload":{"model":"gpt-5.6-sol"}}
        {"timestamp":"2026-07-24T10:01:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"cached_input_tokens":0,"output_tokens":20,"reasoning_output_tokens":0,"total_tokens":120},"last_token_usage":{"input_tokens":100,"cached_input_tokens":0,"output_tokens":20,"reasoning_output_tokens":0,"total_tokens":120}}}}
        """.write(to: zst1, atomically: true, encoding: .utf8)

        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "SQLiteTest", code: 20)
        }
        defer { sqlite3_close(db) }
        for sql in [
            """
            CREATE TABLE threads (
                id TEXT PRIMARY KEY,
                rollout_path TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                tokens_used INTEGER NOT NULL DEFAULT 0,
                model TEXT
            );
            """,
            "INSERT INTO threads VALUES ('tz1', '\(zst1.path)', 1784887200, 1784887260, 120, 'gpt-5.6-sol');"
        ] {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                throw NSError(domain: "SQLiteTest", code: 21)
            }
        }

        let ocxClient = ProgrammableOcxClient()
        await ocxClient.setUsageAllFirstDay("2026-07-26")

        let cacheURL = dir.appendingPathComponent("zstd-partial.json")
        await ocxClient.setShouldFailUsageAll(true)
        let unboundedCoord = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: ocxClient,
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            codexRolloutReader: CodexRolloutReader(
                databasePath: dbPath,
                homeDirectory: dir.path,
                timeZone: utc,
                toolLocator: ToolLocator(zstdDirectories: [binDir.path])
            ),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("no-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("no-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [dir.appendingPathComponent("no-agy-dir").path], timeZone: utc),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("no-c1.db").path,
                aiTrackingDbPath: dir.appendingPathComponent("no-c2.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: cacheURL),
            nowProvider: { clock.now }
        )
        await unboundedCoord.refreshSource(.codexTokenHistory)
        let unboundedSnap = await unboundedCoord.currentSnapshot()
        #expect(unboundedSnap.codexTokenHistory.value?.totals.requests == 1)
        #expect(unboundedSnap.codexTokenHistory.lastError == nil)

        await ocxClient.setShouldFailUsageAll(false)
        await unboundedCoord.refreshSource(.ocxUsage(.all, .all))
        await unboundedCoord.refreshSource(.codexTokenHistory)
        let cutoffJul26 = TimestampNormalizer.startOfDay(dateString: "2026-07-26", timeZone: utc)!

        let zst2 = sessionsDir.appendingPathComponent("c2.jsonl.zst")
        try """
        {"timestamp":"2026-07-25T10:00:00Z","type":"turn_context","payload":{"model":"gpt-5.6-sol"}}
        {"timestamp":"2026-07-25T10:01:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":200,"cached_input_tokens":0,"output_tokens":40,"reasoning_output_tokens":0,"total_tokens":240},"last_token_usage":{"input_tokens":200,"cached_input_tokens":0,"output_tokens":40,"reasoning_output_tokens":0,"total_tokens":240}}}}
        """.write(to: zst2, atomically: true, encoding: .utf8)
        guard sqlite3_exec(db, "INSERT INTO threads VALUES ('tz2', '\(zst2.path)', 1784973600, 1784973660, 240, 'gpt-5.6-sol');", nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "SQLiteTest", code: 22)
        }

        let noZstdCoord = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: ocxClient,
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dbPath, homeDirectory: dir.path, timeZone: utc),
            codexRolloutReader: CodexRolloutReader(
                databasePath: dbPath,
                homeDirectory: dir.path,
                timeZone: utc,
                toolLocator: ToolLocator(zstdDirectories: [dir.appendingPathComponent("no-zstd").path])
            ),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("no-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("no-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [dir.appendingPathComponent("no-agy-dir").path], timeZone: utc),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("no-c1.db").path,
                aiTrackingDbPath: dir.appendingPathComponent("no-c2.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: cacheURL),
            nowProvider: { clock.now }
        )
        await noZstdCoord.loadCachedSnapshot()
        clock.advance(by: 400)
        await noZstdCoord.refreshSource(.codexTokenHistory)
        let partialZstdSnap = await noZstdCoord.currentSnapshot()
        #expect(partialZstdSnap.lastKnownCodexCutoff == cutoffJul26)
        #expect(partialZstdSnap.codexTokenHistory.value?.totals.requests == 1)
        #expect(partialZstdSnap.codexTokenHistory.value?.missingZstdFileCount == 1)
        #expect(partialZstdSnap.codexTokenHistory.lastError == .binaryNotFound(tool: "zstd"))

        let b7URL = dir.appendingPathComponent("b7-legacy-rollout.json")
        let b7Store = SnapshotCacheStore(fileURL: b7URL)
        let b7Entry = CodexRolloutFileCacheEntry(
            readerVersion: CodexRolloutReader.currentReaderVersion,
            fingerprint: CodexRolloutFileFingerprint(pathHash: "abc", fileSize: 100, mtimeSec: 1, mtimeNsec: 0, device: nil, inode: nil),
            threadID: "t1",
            forkedFromID: nil,
            totalTuples: [],
            events: [
                CodexCachedTokenEvent(
                    totalTupleIndex: nil,
                    timestamp: 1_784_887_260,
                    day: nil,
                    model: "gpt-5.6-sol",
                    nonCachedInputTokens: 100,
                    cachedInputTokens: 0,
                    cacheWriteTokens: 0,
                    outputTokens: 20,
                    reasoningOutputTokens: 0
                )
            ]
        )
        let b7Cache = AppSnapshotCache(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            savedAt: clock.now,
            ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
            agyAccounts: SourceFetchState(staleAfterSeconds: 600),
            ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
            codexTokenHistory: SourceFetchState(
                value: unboundedSnap.codexTokenHistory.value,
                fetchedAt: clock.now,
                staleAfterSeconds: 1800
            ),
            codexRolloutFileCache: ["abc": b7Entry],
            codexRolloutReaderVersion: CodexRolloutReader.currentReaderVersion,
            codexRolloutCutoffDate: cutoffJul26
        )
        try b7Store.save(b7Cache)
        let b7Migrated = try #require(b7Store.load())
        #expect(b7Migrated.codexRolloutFileCache.isEmpty)
        #expect(b7Migrated.codexTokenHistory.value == nil)
        #expect(b7Migrated.codexRolloutCutoffDate == cutoffJul26)
    }

    @Test("F14 #5: SnapshotCacheStore recomputes ocx derived costs on algorithm/catalog version change and clears fetchedAt on legacy unversioned cache")
    func f14OcxDerivedCostVersioningAndLegacyFetchedAtReset() throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = Date(timeIntervalSince1970: 1_796_522_400)
        let staleReport = UsageReport(
            range: .sevenDays,
            surface: .all,
            generatedAt: now,
            generatedLocalDay: "2026-12-06",
            generatedTimeZoneIdentifier: "GMT",
            summary: UsageSummary(
                requests: 1, measuredRequests: 1, unreportedRequests: 0,
                inputTokens: 1_000_000, outputTokens: 0, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 1_000_000, coverageRatio: 1.0,
                estimatedCostUsd: 999.0, ocxNativeCostUsd: nil, supplementedCostUsd: 999.0
            ),
            truncation: UsageTruncationFlags(),
            days: [
                UsageDayPoint(
                    date: "2026-12-06", requests: 1, measuredRequests: 1, totalTokens: 1_000_000,
                    estimatedCostUsd: 999.0, ocxNativeCostUsd: nil, supplementedCostUsd: 999.0,
                    models: [
                        UsageModelRow(
                            provider: .zai, model: "glm-5.4", requests: 1, measuredRequests: 1,
                            inputTokens: 1_000_000, outputTokens: 0, cacheReadInputTokens: 0, cacheCreationInputTokens: 0,
                            totalTokens: 1_000_000, estimatedCostUsd: 999.0, ocxNativeCostUsd: nil, supplementedCostUsd: 999.0
                        )
                    ]
                )
            ],
            models: [
                UsageModelRow(
                    provider: .zai, model: "glm-5.4", requests: 1, measuredRequests: 1,
                    inputTokens: 1_000_000, outputTokens: 0, cacheReadInputTokens: 0, cacheCreationInputTokens: 0,
                    totalTokens: 1_000_000, estimatedCostUsd: 999.0, ocxNativeCostUsd: nil, supplementedCostUsd: 999.0
                )
            ],
            providers: [],
            apps: [],
            accounts: []
        )

        let store = SnapshotCacheStore(fileURL: dir.appendingPathComponent("ocx-version.json"))

        let v1Cache = AppSnapshotCache(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            savedAt: now,
            ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
            agyAccounts: SourceFetchState(staleAfterSeconds: 600),
            ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
            ocxUsage7d: SourceFetchState(value: staleReport, fetchedAt: now, staleAfterSeconds: 600),
            ocxDerivedCostVersion: 1,
            ocxPriceCatalogVersion: ModelPriceCatalog.version
        )
        try store.save(v1Cache)
        let upgradedV1 = try #require(store.load())
        #expect(upgradedV1.ocxDerivedCostVersion == OcxUsageMapper.derivedCostAlgorithmVersion)
        #expect(upgradedV1.ocxUsage7d.fetchedAt == now)
        let expectedRecomputed = OcxUsageMapper.applyingPricing(to: staleReport)
        #expect(abs((upgradedV1.ocxUsage7d.value?.summary.estimatedCostUsd ?? 0) - (expectedRecomputed.summary.estimatedCostUsd ?? -1)) < 1e-9)
        #expect((upgradedV1.ocxUsage7d.value?.summary.estimatedCostUsd ?? 999) < 10.0)

        let legacyZeroCache = AppSnapshotCache(
            schemaVersion: AppSnapshotCache.currentSchemaVersion,
            savedAt: now,
            ocxAccounts: SourceFetchState(staleAfterSeconds: 240),
            agyAccounts: SourceFetchState(staleAfterSeconds: 600),
            ocxUsageToday: SourceFetchState(staleAfterSeconds: 300),
            ocxUsage7d: SourceFetchState(value: staleReport, fetchedAt: now, staleAfterSeconds: 600),
            ocxDerivedCostVersion: 0,
            ocxPriceCatalogVersion: ""
        )
        try store.save(legacyZeroCache)
        let upgradedZero = try #require(store.load())
        #expect(upgradedZero.ocxDerivedCostVersion == OcxUsageMapper.derivedCostAlgorithmVersion)
        #expect(upgradedZero.ocxPriceCatalogVersion == ModelPriceCatalog.version)
        #expect(upgradedZero.ocxUsage7d.fetchedAt == nil)
        #expect(abs((upgradedZero.ocxUsage7d.value?.summary.estimatedCostUsd ?? 0) - (expectedRecomputed.summary.estimatedCostUsd ?? -1)) < 1e-9)
    }

    @Test("F14 #8: Timezone change rejects stale in-flight reports and refreshes the active surface in the new calendar")
    func f14TimeZoneChangeRefreshesActiveSurfaceAndRejectsOldResults() async throws {
        let dir = try createTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let la = TimeZone(identifier: "America/Los_Angeles")!
        let london = TimeZone(identifier: "Europe/London")!
        let now = Date(timeIntervalSince1970: 1_796_580_000)
        let tzBox = MutableTimeZoneBox(la)
        let emptyAgyDir = dir.appendingPathComponent("empty-agy").path
        try FileManager.default.createDirectory(atPath: emptyAgyDir, withIntermediateDirectories: true)

        let surfaceStartGate = AsyncStream.makeStream(of: Void.self)
        let surfaceReleaseGate = AsyncStream.makeStream(of: Void.self)
        actor CallCounter {
            var codex7dCount = 0
            func inc() -> Int { codex7dCount += 1; return codex7dCount }
        }
        let counter = CallCounter()

        let client = ProgrammableOcxClient()
        await client.setCustomUsageGenerator { range, surface, queryTZ in
            if range == .sevenDays && surface == .codex {
                let n = await counter.inc()
                if n == 1 {
                    surfaceStartGate.continuation.yield()
                    var iter = surfaceReleaseGate.stream.makeAsyncIterator()
                    _ = await iter.next()
                }
            }
            return UsageReport(
                range: range,
                surface: surface,
                generatedAt: now,
                summary: UsageSummary(
                    requests: 1, measuredRequests: 1, unreportedRequests: 0,
                    inputTokens: 100, outputTokens: 20, cachedInputTokens: 0,
                    cacheCreationInputTokens: 0, reasoningOutputTokens: 0,
                    totalTokens: 120, coverageRatio: 1.0
                ),
                truncation: UsageTruncationFlags(),
                days: [UsageDayPoint(date: "2026-12-06", requests: 1, measuredRequests: 1, totalTokens: 120)],
                models: [], providers: [], apps: [], accounts: [],
                participatingSources: [.ocx]
            )
        }

        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: client,
            agyClient: MockAgyClient(),
            codexReader: CodexHistoryReader(databasePath: dir.appendingPathComponent("c-codex.sqlite").path),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("c-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("c-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [emptyAgyDir], timeZoneProvider: { tzBox.timeZone }),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("c.vscdb").path,
                aiTrackingDbPath: dir.appendingPathComponent("c-ai.db").path
            ),
            cacheStore: SnapshotCacheStore(fileURL: dir.appendingPathComponent("tz-surface.json")),
            nowProvider: { now }
        )

        let initialTask = Task {
            await coordinator.onUsageRangeSelected(.sevenDays, surface: .codex)
        }
        var gateIter = surfaceStartGate.stream.makeAsyncIterator()
        _ = await gateIter.next()

        tzBox.set(london)
        actor SnapshotRecorder {
            var sawStaleBroadcast = false
            func record(state: SourceFetchState<UsageReport>) {
                if state.value?.generatedTimeZoneIdentifier == "America/Los_Angeles" {
                    sawStaleBroadcast = true
                }
            }
        }
        let recorder = SnapshotRecorder()
        let sub = await coordinator.subscribe()
        let streamTask = Task {
            for await snap in sub.stream {
                let s = snap.usageState(for: .sevenDays, surface: .codex)
                await recorder.record(state: s)
            }
        }

        let tzTask = Task {
            await coordinator.handleTimeZoneDidChange(
                activeRollingOcxQueries: [UsageQueryKey(range: .sevenDays, surface: .codex)]
            )
        }
        try? await Task.sleep(for: .milliseconds(30))
        surfaceReleaseGate.continuation.yield()
        await initialTask.value
        await tzTask.value
        await coordinator.cancelSubscription(sub.id)
        await streamTask.value

        let finalSnap = await coordinator.currentSnapshot()
        let finalState = finalSnap.usageState(for: .sevenDays, surface: .codex)
        #expect(finalState.value?.generatedTimeZoneIdentifier == london.identifier)
        #expect(finalState.fetchedAt != nil)
        #expect(await counter.codex7dCount == 2)
        #expect(await recorder.sawStaleBroadcast == false)
    }

    @Test("Legacy raw path in historyFileStamps triggers one Codex reload and persists only SHA-256 digest")
    func legacyRawPathHistoryStampReloadsOnceAndOverwritesWithDigest() async throws {
        let dir = try createCanonicalTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let utc = TimeZone(identifier: "UTC")!
        let clock = MutableClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let home = dir.appendingPathComponent("home", isDirectory: true)
        let codexDir = home.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let dbPath = codexDir.appendingPathComponent("state_5.sqlite").path
        try createCodexSQLite(at: dbPath, threadCreatedAt: 1_784_887_200)

        let codexReader = CodexHistoryReader(homeDirectory: home.path, timeZone: utc)
        let modDate = try #require(codexReader.modificationDate())
        let iso = ISO8601DateFormatter()
        let modDateStr = iso.string(from: modDate)
        let staleFetchedAtStr = iso.string(from: clock.now.addingTimeInterval(-600))
        let cutoffDate = Date(timeIntervalSince1970: 1_784_937_600)

        let ocxClient = ProgrammableOcxClient()
        await ocxClient.setUsageAllFirstDay("2026-07-25")
        let ocxAllReport = try await ocxClient.fetchUsage(range: .all, surface: .all, timeZone: utc)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let ocxAllJSON = String(decoding: try encoder.encode(
            SourceFetchState(value: ocxAllReport, fetchedAt: clock.now, staleAfterSeconds: 1200)
        ), as: UTF8.self)
        let staleSummaryJSON = String(decoding: try encoder.encode(
            SourceFetchState(
                value: CodexLegacySummary(
                    cutoffDate: cutoffDate,
                    span: nil,
                    threadCount: 1,
                    mainThreadCount: 1,
                    subagentThreadCount: 0,
                    straddlingThreadCount: 0,
                    cumulativeTokensUsed: 555,
                    modelBreakdown: [],
                    dailyByCreatedDate: []
                ),
                fetchedAt: clock.now.addingTimeInterval(-600),
                staleAfterSeconds: 1800
            )
        ), as: UTF8.self)

        let cacheURL = dir.appendingPathComponent("snapshot.json")
        let legacyRawPath = "/Users/alice/.codex/state_5.sqlite"
        let legacyCacheJSON = """
        {
          "schemaVersion": \(AppSnapshotCache.currentSchemaVersion),
          "savedAt": "\(staleFetchedAtStr)",
          "ocxAccounts": { "isRefreshing": false, "staleAfterSeconds": 240 },
          "agyAccounts": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsageToday": { "isRefreshing": false, "staleAfterSeconds": 300 },
          "ocxUsage7d": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsage30d": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "ocxUsageAll": \(ocxAllJSON),
          "codexHistory": \(staleSummaryJSON),
          "codexTokenHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "claudeHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "agyHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "agyTokenHistory": { "isRefreshing": false, "staleAfterSeconds": 600 },
          "cursorHistory": { "isRefreshing": false, "staleAfterSeconds": 1800 },
          "historyFileStamps": {
            "codexHistory": { "path": "\(legacyRawPath)", "modificationDate": "\(modDateStr)" }
          },
          "agyTokenFileCache": {},
          "agyTokenReaderVersion": \(AgyTokenHistoryReader.currentReaderVersion)
        }
        """
        try Data(legacyCacheJSON.utf8).write(to: cacheURL)

        let cacheStore = SnapshotCacheStore(fileURL: cacheURL)
        let coordinator = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: ocxClient,
            agyClient: MockAgyClient(),
            codexReader: codexReader,
            codexRolloutReader: CodexRolloutReader(homeDirectory: home.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [dir.appendingPathComponent("missing-agy-dir").path], timeZone: utc),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing-c1.db").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-c2.db").path
            ),
            cacheStore: cacheStore,
            nowProvider: { clock.now }
        )
        await coordinator.loadCachedSnapshot()
        await coordinator.refreshHistoryLazily(force: false)

        let snapAfterFirst = await coordinator.currentSnapshot()
        #expect(snapAfterFirst.codexHistory.value?.cumulativeTokensUsed == 1000)
        #expect(snapAfterFirst.codexHistory.fetchedAt == clock.now)

        let persisted = try #require(cacheStore.load())
        let resolvedDBPath = try #require(codexReader.resolveDatabasePath())
        #expect(persisted.historyFileStamps["codexHistory"]?.path == HistoryFileStamp.pathDigest(for: resolvedDBPath))
        let persistedText = String(decoding: try Data(contentsOf: cacheURL), as: UTF8.self)
        #expect(!persistedText.contains("/Users/"))
        #expect(!persistedText.contains("state_5.sqlite"))
        #expect(!persistedText.contains(resolvedDBPath))

        clock.advance(by: 400)
        await coordinator.refreshHistoryLazily(force: false)
        let snapAfterSecond = await coordinator.currentSnapshot()
        #expect(snapAfterSecond.codexHistory.fetchedAt == clock.now)
        #expect(snapAfterSecond.codexHistory.valueVersion == snapAfterFirst.codexHistory.valueVersion)

        let restarted = RefreshCoordinator(
            preferences: UserPreferences(),
            ocxClient: ocxClient,
            agyClient: MockAgyClient(),
            codexReader: codexReader,
            codexRolloutReader: CodexRolloutReader(homeDirectory: home.path, timeZone: utc),
            claudeReader: ClaudeHistoryReader(filePath: dir.appendingPathComponent("missing-claude.json").path),
            agyHistoryReader: AgyHistoryReader(databasePath: dir.appendingPathComponent("missing-agy.db").path),
            agyTokenReader: AgyTokenHistoryReader(directories: [dir.appendingPathComponent("missing-agy-dir").path], timeZone: utc),
            cursorReader: CursorHistoryReader(
                stateVscdbPath: dir.appendingPathComponent("missing-c1.db").path,
                aiTrackingDbPath: dir.appendingPathComponent("missing-c2.db").path
            ),
            cacheStore: cacheStore,
            nowProvider: { clock.now }
        )
        await restarted.loadCachedSnapshot()
        clock.advance(by: 400)
        await restarted.refreshHistoryLazily(force: false)
        let snapAfterRestart = await restarted.currentSnapshot()
        #expect(snapAfterRestart.codexHistory.fetchedAt == clock.now)
        #expect(snapAfterRestart.codexHistory.valueVersion == 1)
    }
}

private actor RollingMockOcxClient: OcxDataClient {
    var usageCallCount = 0
    var emitSensitivePaths = false
    private let nowProvider: @Sendable () -> Date

    init(nowProvider: @escaping @Sendable () -> Date) {
        self.nowProvider = nowProvider
    }

    func setEmitSensitivePaths(_ flag: Bool) {
        emitSensitivePaths = flag
    }

    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        guard emitSensitivePaths else { return [] }
        return [
            QuotaAccount(
                id: "/Users/demo/private/client",
                source: .ocx,
                provider: ProviderID(rawValue: "file:///Users/demo/a"),
                accountKind: .codexPool,
                displayName: "Pool ~/x/y",
                isActive: true,
                health: .healthy,
                primaryWindows: []
            )
        ]
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        usageCallCount += 1
        let models = emitSensitivePaths ? [
            UsageModelRow(
                provider: ProviderID(rawValue: "/Users/demo/private/client"),
                model: "~/x/y",
                requests: 1,
                measuredRequests: 1,
                inputTokens: 10,
                outputTokens: 5,
                cacheReadInputTokens: 0,
                cacheCreationInputTokens: 0,
                totalTokens: 15
            )
        ] : []
        let apps = emitSensitivePaths ? [
            UsageAppRow(client: "file:///Users/demo/a", requests: 1, totalTokens: 15, shareRatio: 1.0)
        ] : []
        let accounts = emitSensitivePaths ? [
            UsageAccountRow(accountLogLabel: "/Users/demo/private/client", isAmbiguous: false, requests: 1, measuredAttempts: 1, totalTokens: 15, usageCoverageRatio: 1.0)
        ] : []
        return UsageReport(
            range: range,
            surface: surface,
            generatedAt: nowProvider(),
            summary: UsageSummary(
                requests: 1, measuredRequests: 1, unreportedRequests: 0,
                inputTokens: 10, outputTokens: 5, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 15, coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: [],
            models: models,
            providers: [],
            apps: apps,
            accounts: accounts
        )
    }
}

private func createCodexSQLite(at path: String, threadCreatedAt: Int64) throws {
    var db: OpaquePointer?
    guard sqlite3_open(path, &db) == SQLITE_OK, let db else {
        throw NSError(domain: "SQLiteTest", code: 1)
    }
    defer { sqlite3_close(db) }
    let stmts = [
        """
        CREATE TABLE threads (
            id TEXT PRIMARY KEY,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            tokens_used INTEGER NOT NULL DEFAULT 0,
            model TEXT
        );
        """,
        "INSERT INTO threads VALUES ('t1', \(threadCreatedAt), \(threadCreatedAt + 10), 1000, 'gpt-6.2-sol');"
    ]
    for sql in stmts {
        if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK {
            throw NSError(domain: "SQLiteTest", code: 2)
        }
    }
}

private func createMinimalAgyTokenDB(at path: String, nonCachedInput: UInt64, output: UInt64) throws {
    var db: OpaquePointer?
    guard sqlite3_open(path, &db) == SQLITE_OK, let db else {
        throw NSError(domain: "SQLiteTest", code: 1)
    }
    defer { sqlite3_close(db) }
    for sql in [
        "CREATE TABLE gen_metadata (idx INTEGER PRIMARY KEY, data BLOB);",
        "CREATE TABLE steps (idx INTEGER PRIMARY KEY, metadata BLOB);"
    ] {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "SQLiteTest", code: 2)
        }
    }

    func varint(_ v: UInt64) -> Data {
        var x = v
        var out = Data()
        while true {
            let b = UInt8(x & 0x7F)
            x >>= 7
            if x == 0 { out.append(b); return out }
            out.append(b | 0x80)
        }
    }
    func fieldVarint(_ f: Int, _ v: UInt64) -> Data {
        varint(UInt64(f << 3)) + varint(v)
    }
    func fieldBytes(_ f: Int, _ payload: Data) -> Data {
        varint(UInt64((f << 3) | 2)) + varint(UInt64(payload.count)) + payload
    }

    let genInner = fieldVarint(3, 1528) + fieldBytes(19, Data("gemini-4-hydrogen".utf8))
    let genBlob = fieldBytes(1, genInner)
    let tsPayload = fieldVarint(1, 1_796_522_400)
    let usagePayload = fieldVarint(1, 1528) + fieldVarint(2, nonCachedInput) + fieldVarint(3, output)
    let stepBlob = fieldBytes(1, tsPayload) + fieldBytes(9, usagePayload)

    for (sql, blob) in [
        ("INSERT INTO gen_metadata (idx, data) VALUES (0, ?)", genBlob),
        ("INSERT INTO steps (idx, metadata) VALUES (0, ?)", stepBlob)
    ] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw NSError(domain: "SQLiteTest", code: 3)
        }
        defer { sqlite3_finalize(stmt) }
        _ = blob.withUnsafeBytes { raw in
            sqlite3_bind_blob(stmt, 1, raw.baseAddress, Int32(blob.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw NSError(domain: "SQLiteTest", code: 4)
        }
    }
}

private func withTestTimeout<T: Sendable>(
    seconds: Double,
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask {
            try await operation()
        }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw NSError(domain: "TestTimeout", code: 1)
        }
        let first = try await group.next()!
        group.cancelAll()
        return first
    }
}

private func waitUntil(timeoutSeconds: Double, condition: @escaping @Sendable () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(timeoutSeconds)
    while ContinuousClock.now < deadline {
        if condition() {
            return
        }
        try await Task.sleep(for: .milliseconds(25))
    }
}

private final class MutableClock: @unchecked Sendable {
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

private actor AsyncGate {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if opened { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func open() {
        opened = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.resume()
        }
    }

    func reset() {
        opened = false
    }
}

private actor ProbeSequenceCounter {
    private var value = 0

    func next() -> Int {
        value += 1
        return value
    }
}

private final class MutableTimeZoneBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: TimeZone

    init(_ timeZone: TimeZone) {
        self.current = timeZone
    }

    var timeZone: TimeZone {
        lock.withLock { current }
    }

    func set(_ timeZone: TimeZone) {
        lock.withLock { current = timeZone }
    }
}

private actor ProgrammableOcxClient: OcxDataClient {
    var accountCallCount = 0
    var usageCallCount = 0
    var refreshFlags: [Bool] = []
    var delayMs = 0
    var shouldFailAccounts = false
    var shouldFailUsageAll = false
    var usageAllFirstDay = "2026-07-25"
    private var accountFetchStartHook: (@Sendable () -> Void)?
    private var usageFetchStartHook: (@Sendable (UsageRange, UsageSurface) async -> Void)?
    private var customUsageGenerator: (@Sendable (UsageRange, UsageSurface, TimeZone) async throws -> UsageReport)?

    func setDelay(milliseconds: Int) { delayMs = milliseconds }
    func setShouldFailAccounts(_ fail: Bool) { shouldFailAccounts = fail }
    func setShouldFailUsageAll(_ fail: Bool) { shouldFailUsageAll = fail }
    func setUsageAllFirstDay(_ day: String) { usageAllFirstDay = day }
    func setAccountFetchStartHook(_ hook: (@Sendable () -> Void)?) { accountFetchStartHook = hook }
    func setUsageFetchStartHook(_ hook: (@Sendable (UsageRange, UsageSurface) async -> Void)?) { usageFetchStartHook = hook }
    func setCustomUsageGenerator(_ generator: (@Sendable (UsageRange, UsageSurface, TimeZone) async throws -> UsageReport)?) {
        customUsageGenerator = generator
    }

    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        accountCallCount += 1
        refreshFlags.append(refresh)
        accountFetchStartHook?()
        if delayMs > 0 {
            try? await Task.sleep(for: .milliseconds(delayMs))
        }
        if shouldFailAccounts {
            throw SourceError.daemonOffline(tool: "ocx")
        }
        return [
            QuotaAccount(
                id: "ocx:openai:1",
                source: .ocx,
                provider: .openai,
                accountKind: .codexPool,
                displayName: "DemoPool",
                isActive: true,
                health: .healthy,
                primaryWindows: [
                    QuotaWindow(id: "weekly", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.1))
                ]
            )
        ]
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        try await fetchUsage(range: range, surface: surface, timeZone: .current)
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface, timeZone: TimeZone) async throws -> UsageReport {
        usageCallCount += 1
        await usageFetchStartHook?(range, surface)
        if delayMs > 0 {
            try? await Task.sleep(for: .milliseconds(delayMs))
        }
        if range == .all && shouldFailUsageAll {
            throw SourceError.daemonOffline(tool: "ocx")
        }
        if let customUsageGenerator {
            return try await customUsageGenerator(range, surface, timeZone)
        }
        let days: [UsageDayPoint] = range == .all
            ? [UsageDayPoint(date: usageAllFirstDay, requests: 1, measuredRequests: 1, totalTokens: 100)]
            : []
        return UsageReport(
            range: range,
            surface: surface,
            generatedAt: Date(),
            summary: UsageSummary(
                requests: 1,
                measuredRequests: 1,
                unreportedRequests: 0,
                inputTokens: 100,
                outputTokens: 50,
                cachedInputTokens: 0,
                cacheCreationInputTokens: 0,
                cacheObservedInputTokens: 100,
                reasoningOutputTokens: 0,
                totalTokens: 150,
                coverageRatio: 1.0
            ),
            truncation: UsageTruncationFlags(),
            days: days,
            models: [],
            providers: [],
            apps: [],
            accounts: []
        )
    }
}

private actor MockOcxClient: OcxDataClient {
    var accountCallCount = 0
    var lastRefreshFlag = false
    var shouldFail = false

    func setShouldFail(_ fail: Bool) {
        shouldFail = fail
    }

    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        accountCallCount += 1
        lastRefreshFlag = refresh
        try? await Task.sleep(for: .milliseconds(80))
        if shouldFail {
            throw SourceError.daemonOffline(tool: "ocx")
        }
        return [
            QuotaAccount(
                id: "ocx:openai:1",
                source: .ocx,
                provider: .openai,
                accountKind: .codexPool,
                displayName: "DemoPool",
                isActive: true,
                health: .healthy,
                primaryWindows: [
                    QuotaWindow(id: "weekly", label: "周", kind: .weekly, metric: .utilization(usedFraction: 0.1))
                ]
            )
        ]
    }

    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport {
        throw SourceError.daemonOffline(tool: "ocx")
    }
}

private actor MockAgyClient: AgyDataClient {
    func fetchAccounts() async throws -> [QuotaAccount] {
        []
    }

    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        throw SourceError.binaryNotFound(tool: "agy")
    }
}
